local _, ns = ...

local Comm = ns.Comm
local Map = {}
ns.Map = Map

-- Guildmates on the world map as class icons. Nothing is stored; a place not renewed for a few
-- minutes is dropped. The game gives no position inside instances.

local SEND_EVERY, RESEND, STALE = 30, 120, 330
local ICONS = "Interface\\TargetingFrame\\UI-Classes-Circles"
local PIN_SIZE = 18

local places, pins, used = {}, {}, 0
local lastSent, lastAt, gone = nil, 0, true

function Map.Enabled()
	return ns.db ~= nil and ns.db.ui.map ~= false
end

-- Map, x and y in ten-thousandths, or nil inside an instance
local function Where()
	local inside = IsInInstance and IsInInstance()
	if ns.IsSecret(inside) or inside then return nil end
	local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
	if type(map) ~= "number" or ns.IsSecret(map) then return nil end
	local ok, pos = pcall(C_Map.GetPlayerMapPosition, map, "player")
	if not (ok and pos and pos.GetXY) then return nil end
	local x, y = pos:GetXY()
	if type(x) ~= "number" or type(y) ~= "number" or ns.IsSecret(x) or x <= 0 or y <= 0 or x > 1 or y > 1 then return nil end
	return map, math.floor(x * 10000 + 0.5), math.floor(y * 10000 + 0.5)
end

local function Tell(force)
	if not ns.G() then return end
	local map, x, y
	if Map.Enabled() then map, x, y = Where() end
	if not map then
		if not gone then
			gone, lastSent = true, nil
			Comm.Send({ k = "L", x = true })
		end
		return
	end
	local key = map .. ":" .. x .. ":" .. y
	local now = GetTime()
	if not force and ((key == lastSent and now - lastAt < RESEND) or now - lastAt < SEND_EVERY) then return end
	lastSent, lastAt, gone = key, now, false
	Comm.Send({ k = "L", m = map, a = x, b = y })
end
Map.Tell = Tell

function Map.Places()
	return places
end

ns.Store.handlers.L = function(_, m, sender)
	-- With the map turned off nobody's place is kept, nor what was heard before
	if not Map.Enabled() then
		if next(places) then
			wipe(places)
			Map.Draw()
		end
		return
	end
	if m.x then
		places[sender] = nil
	elseif type(m.m) == "number" and type(m.a) == "number" and type(m.b) == "number" and m.a >= 0 and m.a <= 10000 and m.b >= 0 and m.b <= 10000 then
		places[sender] = { map = m.m, x = m.a / 10000, y = m.b / 10000, t = GetTime() }
	end
	Map.Draw()
end

-- A newcomer sees everyone within seconds, those standing still too
ns.Listen("HELLO", function()
	ns.Debounce("mapHello", 2 + math.random() * 4, function() Tell(true) end)
end)

-- Projects a place on another map onto the shown one through world coordinates
local function Onto(place, shown)
	if place.map == shown then return place.x, place.y end
	if not (C_Map.GetWorldPosFromMapPos and C_Map.GetMapPosFromWorldPos and CreateVector2D) then return nil end
	local ok, continent, world = pcall(C_Map.GetWorldPosFromMapPos, place.map, CreateVector2D(place.x, place.y))
	if not (ok and continent and world) or ns.IsSecret(continent) then return nil end
	local ok2, _, pos = pcall(C_Map.GetMapPosFromWorldPos, continent, world, shown)
	if not (ok2 and pos and pos.GetXY) then return nil end
	local x, y = pos:GetXY()
	if type(x) ~= "number" or type(y) ~= "number" or x < 0 or y < 0 or x > 1 or y > 1 then return nil end
	return x, y
end

local function Tooltip(pin)
	GameTooltip:SetOwner(pin, "ANCHOR_RIGHT")
	local m = ns.roster[pin.name]
	local r, g, b = ns.ClassColor(pin.name)
	GameTooltip:SetText(pin.name, r, g, b)
	if m then GameTooltip:AddLine(("Level %d %s"):format(m.level, m.class or ""), 1, 1, 1) end
	if m and m.zone ~= "" then GameTooltip:AddLine(m.zone, 0.8, 0.76, 0.69) end
	GameTooltip:AddLine("Leather Gear Solid", 1, 0.82, 0)
	GameTooltip:Show()
end

local function NewPin(canvas)
	local pin = CreateFrame("Frame", nil, canvas)
	pin:SetSize(PIN_SIZE, PIN_SIZE)
	-- The hover is ours for the tooltip; the clicks stay the map's
	pin:EnableMouse(true)
	if pin.SetMouseClickEnabled then
		pin:SetMouseClickEnabled(false)
		pin:SetMouseMotionEnabled(true)
	end
	pin.icon = pin:CreateTexture(nil, "OVERLAY")
	pin.icon:SetAllPoints()
	pin:SetScript("OnEnter", Tooltip)
	pin:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return pin
end

local function Level(map, canvas)
	local ok, manager = pcall(function() return map.GetPinFrameLevelsManager and map:GetPinFrameLevelsManager() end)
	if ok and type(manager) == "table" and manager.GetValidFrameLevel then
		local ok2, level = pcall(manager.GetValidFrameLevel, manager, "PIN_FRAME_LEVEL_GROUP_MEMBER")
		if ok2 and type(level) == "number" and level > 0 then return level + 1 end
	end
	return (canvas:GetFrameLevel() or 0) + 200
end

function Map.Draw()
	local map = WorldMapFrame
	local count = 0
	if map and map:IsShown() and map.GetCanvas and map.GetMapID and Map.Enabled() then
		local canvas, shown = map:GetCanvas(), map:GetMapID()
		if canvas and shown then
			local w, h = canvas:GetWidth(), canvas:GetHeight()
			local scale = map.GetCanvasScale and map:GetCanvasScale() or 1
			if not scale or scale <= 0 then scale = 1 end
			local level, group = Level(map, canvas), ns.Group()
			for name, place in pairs(places) do
				local m = ns.roster[name]
				-- The game already shows your own party and raid
				if m and name ~= ns.Me() and not group[name] then
					local x, y = Onto(place, shown)
					if x then
						count = count + 1
						local pin = pins[count]
						if not pin then
							pin = NewPin(canvas)
							pins[count] = pin
						end
						if pin:GetParent() ~= canvas then pin:SetParent(canvas) end
						-- Undo the canvas scale so pins keep their size at any zoom
						local s = 1 / scale
						pin:SetScale(s)
						pin:SetFrameLevel(level)
						pin:ClearAllPoints()
						pin:SetPoint("CENTER", canvas, "TOPLEFT", x * w / s, -y * h / s)
						local coords = CLASS_ICON_TCOORDS and m.classFile and CLASS_ICON_TCOORDS[m.classFile]
						if coords then
							pin.icon:SetTexture(ICONS)
							pin.icon:SetTexCoord(unpack(coords))
						else
							pin.icon:SetTexture("Interface\\Minimap\\PartyRaidBlips")
							pin.icon:SetTexCoord(0, 0.125, 0, 0.5)
						end
						pin.name = name
						pin:Show()
					end
				end
			end
		end
	end
	for i = count + 1, used do pins[i]:Hide() end
	used = count
end

local hooked
local function Hook()
	local map = WorldMapFrame
	if hooked or not map then return end
	hooked = true
	if map.HookScript then
		map:HookScript("OnShow", function() Map.Draw() end)
		map:HookScript("OnHide", function() Map.Draw() end)
	end
	if map.OnMapChanged then hooksecurefunc(map, "OnMapChanged", function() Map.Draw() end) end
	if map.OnCanvasScaleChanged then hooksecurefunc(map, "OnCanvasScaleChanged", function() Map.Draw() end) end
end

C_Timer.NewTicker(10, function()
	Hook()
	local now, dropped = GetTime(), false
	for name, place in pairs(places) do
		local m = ns.roster[name]
		-- Offline only counts if the guild list was read after the place arrived
		if now - place.t > STALE or (ns.rosterReady and (not m or not m.online) and place.t < (ns.rosterAt or 0)) then
			places[name] = nil
			dropped = true
		end
	end
	Tell(false)
	if dropped or (WorldMapFrame and WorldMapFrame:IsShown()) then Map.Draw() end
end)

-- Raid guide
-- Lives here, not in a new file: WoW only loads new addon files at game start, so a member who
-- updates and only reloads would be without it.
do
	local Share, Store = ns.Share, ns.Store
	local Guide = {}
	ns.Guide = Guide

	-- Officer records override the seeded raids. A raid and each boss are separate records so a long
	-- text never makes a message too big.

	Guide.SIZES = { 10, 20, 40 }
	Guide.ROLES = { { "tk", "Tank" }, { "hl", "Healer" }, { "dp", "DPS" } }
	local NAME, ROLE, ABILITIES, ENTRANCES, ITEMS = 40, 220, 300, 3, 32

	-- From the game files and from kill logs and loot reports through 1 January 2027, including the
	-- locked Barrow Deeps bosses and the hidden Umbrinoth fight. Tactics are the guides' so far; the officers can rewrite them.
	-- Boss: name, creature id, item ids, abilities, tank, healer, DPS. keys: each boss's record number,
	-- kept when the order changes, as an officer's saved text for a boss goes by it.
	local function Bosses(id, list, keys)
		local out = {}
		for i, b in ipairs(list) do
			out[i] = { id = id .. "/" .. (keys and keys[i] or i), r = id, o = i, n = b[1], npc = b[2], it = b[3], ab = b[4], tk = b[5], hl = b[6], dp = b[7] }
		end
		return out
	end

	local SEED = {
		{ id = "barrow", n = "Barrow Deeps", s = 10, o = 1,
			e = { { z = "Winterspring", x = 49.7, y = 47.2, n = "Ruins of Kel'Theril" }, { z = "Azshara", x = 38.7, y = 33.4, n = "Through Blackmaw Hold" },
				{ z = "Mount Hyjal", x = 70.0, y = 62.0, n = "Hyjal foothills" } },
			b = Bosses("barrow", {
				{ "Chillhowl", 259867, { 279493, 278555, 278611, 278657, 277172, 278607, 278615, 278616, 278656, 278666, 18204 },
					"Stalagmite Upheaval: 1562 Frost to a player and all within 5 yards, once per cast. Furious Smash: 2499 Frost within 20 yards. Rime Slam: adds Bitter Cold to the tank, +2% damage per stack. Frigid Squall: pulls you in for 10 sec, every 51 sec. Snowlder Toss: a snowball, 2968 Frost within 5 yards.",
					"Swap tanks when your Bitter Cold stacks get high. Each stack makes Rime Slam hit you 2% harder. Save defensives for big stacks. Melee and Rime Slam were over a quarter of the raid's damage before the 25% melee cut.",
					"Keep everyone topped up. Since the 10 December hotfix Stalagmite Upheaval hits only once per cast and Blizzard does 10% less. Top the raid up before Furious Smash, it lands 11 sec after Frigid Squall starts.",
					"Stand 5 yards apart so Stalagmite Upheaval hits only you. Walk out against Frigid Squall, it comes every 51 sec. Step off your spot when the snowball (Snowlder Toss) comes. Leave Blizzard and Snowdrift at once." },
				{ "Elder Tangleclaw", 259904, { 278668, 278669, 278958, 278960, 278962, 278963, 277175, 278947, 278959, 278961, 279497 },
					"Chain Lightning: about 2000 Nature, up to 5 players. Crushing Waters: traps a player, 625 Nature every 1.5 sec. Furious Assault: Wind totem, +10% attack speed per hit. Flame Nova: hits all, +20% each cast. Call of the Earth: Rumblers keep coming. Totemic Resurgence: at 0% restores and heals totems.",
					"Use your cooldowns, his melee was 57% of all damage before the 25% melee cut. Call for the Wind totem to die fast, each of his hits adds 10% attack speed. Pick up the Earthen Rumblers.",
					"Most healing goes to the tank. Chain Lightning hits up to 5 players for about 2000 every 12 to 16 sec. Flame Nova pulses every 3 sec and grows 20% each cast while the Fire totem lives. Heal bubbled players until freed.",
					"All kill the most dangerous totem first, then switch together. He calls 2 or 3 totems every 43 to 52 sec. Break Crushing Waters bubbles at once. Spread for Chain Lightning. At 0% he restores and heals his totems." },
				{ "Khalith the Dreadspinner", 259902, { 278664, 278934, 278936, 278938, 278939, 278942, 277174, 278659, 278660, 278935, 279496 },
					"Ruinous Blight: about 2100 Nature to all, then 375 every 3 sec. Dreadful Pierce: 9372 Physical to the tank. Fixate: Khalith chases a player. Coiled Gallows: a web that traps anyone who touches it. Paralyzing Venom: 10 sec stun within 8 yards. Binding Webs: slows you 30%. Life Mate: shared health.",
					"Tank Arrax, the big spider, away from the fixated player's path. Use a cooldown when Dreadful Pierce casts, it hits for 9372 every 13 to 17 sec. Paralyzing Venom can stun you for 10 sec.",
					"Heal the raid after Ruinous Blight, every 25 to 28 sec. Its first hit is 10% lower now, its ticks every 3 sec are not. Remove poison. Watch the tank for Dreadful Pierce. Heal webbed players until freed.",
					"Free webbed players at once. Do not touch web traps or stand in Binding Webs. Damage to either spider counts. If fixated, keep running for the full 20 sec. Feign Death, Ice Block and Divine Shield do not drop it." },
				{ "Well of Sorrow", 259866, { 278932, 277178, 278661, 278667, 278927, 278928, 278929, 278930, 278931, 278933, 279495 },
					"Power Overwhelming: free spells, 3% haste, but hurts you and all in 8 yards, more every 3 sec, and spreads within 10 yards. Merciless Flood: about 1500 Frost to all. Hydraulic Press: 2812 Frost to the tank. Fel Drenched: no Power Overwhelming for 30 sec. Violent Swell: hits all if none are in melee.",
					"Pick up and hold the Corrupted Tears, 3 come every 40 sec. Someone must stay in melee at all times, or Violent Swell hits the raid. Plan cooldowns for its melee, not Hydraulic Press. It enrages at 4 min.",
					"Top up the raid during the 2 sec Merciless Flood cast, every 23 to 32 sec. Watch Power Overwhelming holders and players near them, it grows every 3 sec but each stack does 20% less now. Split dispels between healers.",
					"With Power Overwhelming, move away from everyone, it spreads within 10 yards. Never run into a holder. Ranged, switch to priority targets when Corrupted Tears spawn. Stand in their death puddles to reset your stacks." },
				{ "Amethrax", 259907, { 278914, 278918, 278920, 278921, 277179, 278614, 278658, 278662, 278663, 278919, 279494 },
					"Geode Pulse: about 36 Arcane to all, then 5 per second for 5 sec. Crystal Breaker: a cone that knocks back and leaves Jagged Wounds, so the next one hits 50% harder. Unstable Amethyst: 10 Arcane per second. Amethyst Attunement: he draws power from nearby crystals. Amethyst Expulsion: he releases it.",
					"Swap after every Crystal Breaker, it resets your threat, so the other tank taunts at once. Jagged Wounds makes the next one hit you 50% harder for 20 sec. Point him away from the raid. Use cooldowns for his melee.",
					"Top the raid up after each Geode Pulse. Two come 12 sec apart in each 61 sec cycle, and they hit 10% softer now. Keep a HoT on Unstable Amethyst targets. Get ahead on the tank with Jagged Wounds.",
					"Never stand in front of him, Crystal Breaker knocks you back. Use cooldowns on the pull, kills take 2.5 to 4 minutes. Move clockwise with the raid after each Unstable Amethyst, running out of room is the enrage." },
				{ "Del'lynar Songwood", 259911, { 279499, 278665, 278671, 278937, 278940, 278941, 278943, 278945, 278971, 278975 },
					"Arcane Orb: a cast at the tank, then a burst on the raid for each charge left. Arcane Cascade: images blast everyone within 8 yards. Inexorable Advance: he teleports and a line of blasts crosses the room, leaving Overflowing Mana. Runic Tempest: a rune on one player. Time Stop: at about 9% he stuns the raid and leaves, which counts as the kill.",
					"Two tanks. When the Orb is cast on you, run through your group so three players soak it, then the other tank taunts: the soaked tank takes six times the next Orb. After he teleports, pick him up at the far wall.",
					"Top the raid after every Orb. The burst still hits everyone, and the soakers take more. Keep 8 yards from any image. The fight ends at Time Stop, so spend mana through the pull.",
					"Three soakers in front of every Orb, never the same three twice inside 30 seconds. Do not attack the images. Run to the far wall when he teleports and wait for the mana pools to fade." },
				{ "Ravus and Darlissa", 259905, { 279498, 278966, 278916, 278965, 278556, 278969, 278964, 278967, 278670, 278968, 279034, 279035, 279036 },
					"Love Crazed: if the two stand near each other, both gain attack speed. Ravish: a hard hit on each tank. Passion Nova: Shadow damage within 30 yards. Out With a Bang: after 6 seconds a player drops Wicked Discharge. Primal Attraction: the furthest player walks to a boss and dies on reaching it, unless brought to half health.",
					"Each tank takes one boss and keeps them at opposite ends of the room. Use a defensive for Ravish. Do not let the bosses meet.",
					"Top the raid before Passion Nova. Heal tanks through Ravish. After a charm breaks, clear slows and damage over time.",
					"A melee on the far side of each boss baits Primal Attraction. Free the charmed player by damage or crowd control. Drop Out With a Bang at the walls. Damage to either boss counts." },
				{ "Sonya Darkhallow", 259912, { 279503, 278944, 278976, 278977, 278978, 278979, 278980, 278981, 269027, 278957, 278987, 279037, 279038, 279039 },
					"Forceful Kick knocks the tank back, then Shadow Strike cuts armor by 95%. Fan of Knives: she blinks to a player and bleeds those nearby. Intermissions at 75%, 50% and 25%: Enveloping Shadows, Trap of Night roots, Shadow Barrage leaves a pool. Mark of the Raven from 75%. At 25% an Avatar of Vengeance must die first.",
					"Tank with your back to a wall. After Shadow Strike the other tank taunts at once. In the last phase one tank holds Sonya and one holds the Avatar.",
					"Spot heal Fan of Knives. Heal the Mark of the Raven target. In the last phase heal Shadow Sphere targets until the Avatar dies.",
					"Spread for Fan of Knives. In each intermission move when she blinks, avoid the traps, and leave the Shadow Pools. Kite Mark of the Raven without running it through others. Kill the Avatar first." },
				{ "Umbrinoth", 259913, { 278913, 278946, 278922, 278925, 278613, 278915, 278917, 278608, 278956, 278973, 278923, 278924, 278655, 278988, 278986, 278951, 278926, 278989, 278970, 278990, 280573, 278678, 278985, 278685, 278972, 278948, 278974 },
					"Infernal Slash: Fire damage split among those in front. Rain of Chaos: 422 Fire every 0.5 sec for 6 sec. Marks of the Legion: Mark of Doom kills unless dispelled; Mark of Chaos drops flames or an Infernal. Nether Tear: adds at 80%, 60%, 40% and 20%. Cave In: stuns 2 sec.",
					"Stay closest to take Mark of Doom, then step aside to be decursed. Keep moving with Mark of Chaos. Pick up Fel Imps. Soak Infernal Slash with the raid. Use a defensive before Cave In.",
					"Top the raid before Infernal Slash, Rain of Chaos and Cave In. Decurse Mark of Doom away from others. Save healing cooldowns for 20%.",
					"Soak Infernal Slash. Interrupt Fel Imp Phase Explosion. Kite the Enraged Felguard. Stun Felhunters to break Fel Infusion. Burn the boss from 20%." },
			}, { 1, 5, 2, 6, 3, 7, 4, 8, 9 }) },
		{ id = "hyjal", n = "Hyjal Summit", s = 20, o = 2, mi = 2981,
			e = { { z = "Mount Hyjal", x = 89, y = 32, n = "Nordrassil" } },
			b = Bosses("hyjal", {
				{ "Bandalar", 249790, { 278496, 278202, 278203, 278204, 278205, 278206, 278207, 278208, 278209, 278210, 278211, 278212, 278509, 278519, 278215, 278213, 278214, 278513, 18202 },
					"Force of Nature: 7 Treants, first at 20 seconds, then about every 61 seconds. Entangling Roots: roots players for 9 seconds, 26 seconds after each Treant wave. Heaven's Wrath: 29 seconds after the Roots, 3 marked players explode after 6 seconds and hit all within 10 yards. Wild Slash: a 15 yard cone in front of him, every 18 to 22 seconds. Thorns Aura: hurts anyone who hits him in melee.",
					"Hold him at the edge, facing away from the raid. Roots land 26 seconds after each Treant wave, so be in place by then. Second tank: pick up each wave and bring it to the boss, so area attacks hit them too.",
					"Heal the melee all fight: Thorns Aura hits them on every swing. Dispel Entangling Roots. Top up the 3 Heaven's Wrath targets in the 6 seconds before they explode. Heal the Treant tank while Treants are up.",
					"Never stand in front of him. With Heaven's Wrath, run 10 yards from everyone. Ranged do most boss damage, as melee hits cost health. Hit stacked Treants with area attacks. He and his Treants have 20% less health since the 10 December hotfix." },
				{ "Ancient of Decay", 250076, { 278251, 279485, 278240, 278216, 278217, 278236, 278237, 278238, 278239, 278247, 278248, 278250, 278253, 278270, 278271, 278497, 278511, 279484, 279486, 272403 },
					"Mycosis: a Disease dealing about 412 Nature a second until dispelled. Rotting Breath: a 15 yard cone in front of him that cuts healing taken by 25%. Spore Explosion: floor fungi cast it for 5 seconds, then hit nearby. Putrid Strike: a hard hit on the tank. Spore-Scarred: 20% more Nature damage taken.",
					"Face him away from the raid, so only you take Rotting Breath. Use a cooldown when Putrid Strike lands while Breath is on you. Move him off fungi that start casting Spore Explosion.",
					"Dispel Mycosis at once, it still kills if left on you. Priests, paladins and shamans can, druids cannot. Set a dispel order. Heal the tank harder while Rotting Breath is up.",
					"Do not stand in front of him. Walk away from a fungus casting Spore Explosion. If you can cure disease, help dispel Mycosis. He has 20% less health now, so kills are shorter." },
				{ "Time-Lost Battalion", 250080, { 278264, 278266, 278267, 278269, 278526, 278218, 278254, 278255, 278256, 278257, 278258, 278259, 278260, 278263, 278268, 278520, 278539, 279489, 278498 },
					"Phasic Rend: Astraea's Arcane damage to the whole raid. Chaotic Attack: Vaelorian hits a 10 yard circle. Avalanche Wave: Basaltus hits everyone and knocks them up. Fel Kindling: Fire damage over time, dispel it. Chaos Brand: you leave fel fire behind you. Time-Lost Arrow: archers shoot players.",
					"One tank on the active commander, the others on the troops. Use a cooldown for Vaelorian's Metamorphosis. Watch your threat each time a new commander comes in.",
					"Dispel Fel Kindling and Arcane Bloom, a missed one can kill. Cure the dryads' poison. Top up before Avalanche Wave. Kills take 5 to 7 minutes, so plan your mana.",
					"The order is fixed: Vaelorian, Basaltus, Astraea, each to a third, then all again. Hit only the active one. Spread for Chaotic Attack. Save cooldowns for the second round." },
				{ "Sylvestris Dusksong", 257638, { 278278, 278219, 278220, 278272, 278273, 278274, 278275, 278277, 278280, 278294, 278295, 278296, 278297, 278298, 278537, 278546, 278547, 278499, 18203 },
					"Elune's Grace: from 80%, Sylvestris takes 99% less damage until Stormwraith is at 60%. Everlasting Bond: they share health. Storm Leap: about 2,300 Nature and a 30% slow within 10 yards. Ricochet: bounces between up to 20 players, about 2,000 each. Charged Shot: a 4 second cast on the tank. Rupture: a 10 yard bleed. Ruination: a curse, 8,000 to 10,000 Shadow after 10 seconds unless removed. Rain of Arrows: 20 seconds of hits on one player.",
					"Sylvestris and Stormwraith each need a tank. Have a cooldown ready for Charged Shot, about 7,800 damage. Keep Lightning Aura and Rupture away from the melee.",
					"Storm Leap and Ricochet hit the whole group. Decurse Ruination at once. Heal the Rain of Arrows target. Watch the tank during Charged Shot. The fight takes about 4 minutes, so pace your mana.",
					"Hit whichever one has no Elune's Grace. Health is shared, so damage on either counts. Phases change at 80% and 60%. Spread 10 yards for Storm Leap and Ricochet. Melee: stay out of Lightning Aura and Rupture." },
				{ "Old Gloomlurker", 250070, { 278419, 278514, 278226, 278227, 278413, 278414, 278416, 278417, 278418, 278420, 278421, 278422, 278424, 278425, 278426, 278503, 278508, 278510 },
					"Gruesome Wail: hits everyone within 30 yards, every 16 to 36 seconds. Beseech the Mists: a 3 second cast that brings a Mist-Forgotten Horror, first at 30 seconds, then every 43 seconds. Writhing Agony: the Horror's Nature damage on the raid until it dies. Mournful Blow: about every 35 seconds, knocks the tank back and drops threat. Renewing Fog: heals its carrier near him.",
					"Only you enter the water first, and leaving it after the pull resets him. Mournful Blow comes about every 35 seconds, knocks you back and drops threat, so another tank taunts at once. One more tank holds the Foglurker.",
					"Gruesome Wail and Writhing Agony are most of the damage. Bring about 5 healers. Give the Foglurker tank a healer of their own.",
					"Switch to each Horror at once and kill it away from the boss, Renewing Fog heals it near him. Horrors have 25% less health now. Ranged: stand over 30 yards out to dodge Gruesome Wail. Wait a moment after tank swaps." },
				{ "Gharalis the Abyssal", 250075, { 278504, 278228, 278428, 278430, 278431, 278432, 278433, 278434, 278435, 278436, 278438, 278439, 278440, 278442, 279491, 278545, 279492, 280206 },
					"Boiling Scream: a 2 second cast, hits everyone within 60 yards, then bleeds. Vicious Bite: a big tank hit plus a bleed. Reeking Miasma: on 3 players, about 340 Nature every 1.5 seconds to them and anyone near. Boiling Water: hits hard in the water. Piercing Wail: stuns the raid 8 seconds. Rotting Spit: leaves acid pools. Unstable Possession: at about 1% Kathris leaves him, and killing her revives him at full health.",
					"Taunt swap after each Vicious Bite, it bleeds hard for 20 seconds. Second tank: pick up Kathris when she leaves the body, at about 1% of his health. She hits hard.",
					"Boiling Scream hurts less since the 10 December hotfix, but plan raid cooldowns for it, about 5 a kill. Heal the bleeding tank after Vicious Bite. Top everyone up before Piercing Wail.",
					"Burn the husk to about 1%, switch to Kathris while she is out, then burn the husk again from full health. Save cooldowns for the second husk. Move away with Reeking Miasma. Leave bubbling water and acid." },
				{ "Kathris the Haunted", 250077, { 278449, 278450, 278463, 279028, 279029, 279030, 278229, 278445, 278453, 278474, 278505 },
					"Haunt: the biggest damage, hits everyone within 100 yards. Soul Rip: after 5 seconds you are stunned and leave a Fragmented Soul. Soul Tether: pulls the souls to him for 30 seconds. Malady: each soul that arrives hits everyone for 5 seconds. Aura of Fear: 3 second fear within 50 yards. Shriek: a 2 second cast, raid Shadow damage and a 6 second silence. Tortured Mind: a curse on 7 players, mind control after 12 seconds unless removed.",
					"Bring Fear Ward, Berserker Rage or a Tremor Totem for Aura of Fear. Each Shrouding Bolt makes the next one do double damage for 25 seconds, so taunt swap after every cast.",
					"Dispel Soul Rip only if assigned, it hurts you and sends him a Phantasm. Decurse Tortured Mind within 12 seconds or they are mind controlled. Keep group heals for Haunt and Malady. You need fear protection too.",
					"Interrupt every Shriek. Soul Tether at about 32%, 21% and 10%: kill the 5, then 8, then 10 Fragmented Souls before they reach him. Each that arrives makes him stronger. Stuns work, slows do not. With Soul Rip, move away from the group." },
				{ "Anara Chillwind", 249787, { 278500, 278221, 278299, 278301, 278302, 278303, 278304, 278305, 278306, 278309, 278300, 278307, 278308, 278310, 278311, 278524, 278538, 279487 },
					"Singularity: pulls everyone in for 15 seconds and kills on touch. Umbral Mark: on 3 players, leaves a void that kills on touch when removed. Lunar Mark: on 5 players, leaves a slowing Collapsing Star when removed. Lunar Cascade: 3 knockbacks on the raid. Starfall: lands on marked spots where players stood as the cast ends. Astral Bulwark: absorbs damage, drains mana. Singularity and Starfall damage can now be resisted.",
					"When you get Lunar Fire or Umbral Fire, the other tank taunts. Run away from the raid until it ends. Its ticks and final blast hit everyone within 20 yards. Taunt back when the other tank gets it. Lunar Fire now comes 2 seconds sooner.",
					"Top everyone off before Lunar Cascade and Starfall. Dispel marks only at the edge of the room, after the player moves out. Marks tick until removed. Lunar Mark now hits 5 players, less often. After Cascade, look for low players far away.",
					"Run from the center during Singularity. Take your mark to the edge. Never touch a void. Stop hitting her while a Bulwark is up. Spread 3 yards for Starfall and step off its marked spot before it lands." },
				{ "Elder Minderel", 253861, { 278312, 278480, 278222, 278313, 278314, 278315, 278316, 278317, 278318, 278319, 278320, 278321, 278322, 278323, 278501, 278541, 278542, 278544 },
					"Ala'ro: in phase 1 the raid heals him to full, which breaks Elder Minderel's shield. Moonfire: hits 7 players, then ticks for 12 seconds, cannot be dispelled. Crystallize: Ala'ro freezes him and his adds 10 seconds, they take 25% more Fire damage. Bloom: a poison on 4 players, dispel it. Glaive: bounces to nearby players. Lucent Beam: stay out of the beams. Debilitate: his adds channel it on Ala'ro to hurt him.",
					"Use your cooldowns in turn. His melee was 35% of all damage before the 25% melee cut. Keep him still in one place so the raid can burn during Crystallize.",
					"In phase 1, heal Ala'ro to full. Heal Moonfire targets first. It caused every death in the first kill. Keep one healer on the tank. Kills took 5 to 6 minutes before the health cuts, so pace your mana.",
					"Fire users: save cooldowns and trinkets for Crystallize. He is frozen 10 seconds and takes 25% more Fire damage. If Moonfire leaves you low, use a defensive or a healthstone." },
				{ "Tracker Stillwind", 250074, { 278224, 278451, 279040, 279041, 279042, 278389, 278390, 278393, 278410, 278412, 278502, 16665 },
					"Freezing Trap: arms after 3 seconds, freezes 6 seconds, leaves a slowing ice patch. Serrated Barb: the most damage. Biting Chill: second most, each stack adds 25% to the next. Multi-Shot: a cone in front of him. Burning Blade: a big Fire hit. Drops the tier boot tokens.",
					"Face him away from the raid, Multi-Shot hits a cone in front of him. Use a cooldown or Fire resistance for Burning Blade. Chilling Blade slows you and adds Frost damage.",
					"Heal Serrated Barb targets first, it does the most damage. Biting Chill stacks, so group heals help. Top up frozen players: they cannot move out of anything.",
					"Walk off a Freezing Trap before it arms after 3 seconds. Stay out of its ice patch. Never stand in front of him. The kill is short, about 4 minutes, so use cooldowns early." },
				{ "Council of Thorns", 250082, { 278447, 278454, 278411, 278457, 279488, 278407, 278409, 278443, 278456, 278455, 278446, 278458, 278392, 278522, 278459, 278506, 278460, 279490 },
					"Hurricane: 30 seconds of damage and a 50% slow, both deaths in the kill. Mass Insect Swarm: big Nature damage over time, 25% less hit chance, killed 9 in one wipe. Maul: a tank hit on top of melee. The council is Elder Sendariel, Lady Starsong, Baelin Ashleaf and Mave Whisperwind, all at once.",
					"Use cooldowns early and keep them rolling. Melee was 43% of the damage and killed the most in wipes, before the 25% melee cut. Mass Insect Swarm makes you miss more, so threat builds slower. Move out of Hurricane.",
					"Keep the tanks topped first. Heal Mass Insect Swarm targets, it killed 9 in one wipe. Heal anyone in Hurricane and tell them to move.",
					"Leave Hurricane at once. Both deaths in the first kill were Hurricane. Give the tanks a moment before you open up. The best wipe got them to 10%, so never give up a pull late." },
				{ "Nythus the Dreambound", 250078, { 278405, 278429, 278394, 278475, 278473, 278464, 278395, 278461, 278441, 278444, 278448, 278408, 278452, 278476, 278507, 266152, 266151 },
					"Crushing Brambles: kills the most. Rootbound Agony: Nature damage on everyone all fight. Emerald Lightning: jumps to up to 20 players. Breath of Decay: 60% more Nature damage taken. Dreamless Waking: stunned 10 seconds, double damage taken. Unstable Dream: mana, haste, but more damage taken.",
					"Save a cooldown for Crushing Brambles, it killed the most. Watch for its 3 second cast. Your melee damage taken is small here. Nature resistance helps.",
					"Keep the raid high, Rootbound Agony is half of all damage. During Unstable Dream spend mana freely, but everyone takes 15% more damage. Heal hard after Breath of Decay.",
					"Spread out so Emerald Lightning jumps less. Save cooldowns for Dreamless Waking: he takes double damage. Choose who uses Emerald Stasis before the pull." },
				{ "The Wild King", 250079, { 278477, 278427, 278487, 291869, 280213, 278481, 279482, 280207, 279024, 279025, 279026, 278488, 278495, 278478, 278486, 280205, 280208, 280209, 280210, 280211, 280212, 280603 },
					"Dire Laceration: a tank bleed, 50% less healing taken. Dreamfall: most of the raid damage, cut on 10, 15 and 16 December. Convoke the Spirits: spirits close in and Detonate. Assimilation: pools that heal him. Dreadful Screech: fears within 30 yards. Kingly Conviction: he is immune. Royal Defiance: 20% more damage, 10% haste.",
					"Swap or use a cooldown when Dire Laceration is on you. It halves your healing and killed the most. Face him away from the raid. Drag him out of Assimilation pools. Save a cooldown for Royal Defiance.",
					"Plan raid healing around Dreamfall, the most raid damage. A fixed bug used to skip some Dreamfall and Convoke casts, so expect every one now. Use big heals on the Dire Laceration target. Stay over 30 yards away for Dreadful Screech.",
					"Leave Assimilation pools at once. Kill or avoid the spirits. Spread for Chain Lightning. Stop damage during Kingly Conviction. Late on, Crown of the Heavens keeps Convoke, Assimilation and Dreamfall on, so burn him then." },
			}) },
		{ id = "onyxia", n = "Onyxia's Lair", s = 40, o = 3,
			e = { { z = "Dustwallow Marsh", x = 52.3, y = 76.1, n = "Wyrmbog" } },
			b = { { id = "onyxia/1", r = "onyxia", o = 1, n = "Onyxia", npc = 10184,
				tk = "Pull the 4 Warders one at a time. She cannot be taunted, so build threat early and again when she lands at 40%. Hold her back to the wall, head away. Knock Away cuts your threat by 25%. Have fear protection for phase 3.",
				hl = "Spread 10 yards apart in phase 2. Fireball does the most damage and kills the most. Save mana for phase 2 and her landing. Top everyone up before each Bellowing Roar. Drink fire potions when the fire is heavy.",
				dp = "Wait for the tank at the pull and after she lands. Stand at her sides, never in front or behind. Phase 2: ranged hit Onyxia, melee kill whelps. Step sideways out of Deep Breath. Fire works, she has no immunities.",
				ab = "Fireball: hits a player and splashes those nearby. Deep Breath: from 65% she flies over and burns a line. Blast Nova: has killed players in the logs. Eruption: from 40% lava bursts from cracks when she roars. Bellowing Roar: fears the raid. Flame Breath: burns her front. Tail Sweep: hits behind.",
				it = { 278548, 278549, 278550, 278551, 278552, 278553, 279031, 279032, 279033, 17966, 18423, 18422, 18705, 15410, 228162, 228165, 228166, 17068, 17075, 18813, 17064, 17078, 18205, 279047 } } } },
	}
	Guide.SEED = SEED

	local function Number(v, low, high)
		v = tonumber(v)
		if not v or v ~= v or v < low or v > high then return nil end
		return v
	end

	local function Id(id)
		return type(id) == "string" and #id >= 1 and #id <= 24 and not id:find("[^%w_]")
	end

	-- Item numbers as a list, from a list or from text such as "277172, 277174"; nil when there are none
	function Guide.Items(value)
		local out, seen = {}, {}
		local function Add(v)
			v = Number(v, 1, 9999999)
			if v and #out < ITEMS and not seen[v] then
				v = math.floor(v)
				seen[v] = true
				out[#out + 1] = v
			end
		end
		if type(value) == "table" then
			for i = 1, math.min(#value, ITEMS) do Add(value[i]) end
		elseif type(value) == "string" then
			for n in value:gmatch("%d+") do Add(n) end
		end
		return #out > 0 and out or nil
	end

	-- A raid: n name, s size, o order, e entrances, m map name, mi map id
	Share.Define({
		key = "U", field = "guideRaids", signal = "GUIDE", officer = true,
		clean = function(_, r, sender)
			if not Share.Named(r.by) or not Share.Said(r.by, sender) or not Id(r.id) then return nil end
			if r.x == true then return { by = Store.Name(r.by), x = true } end
			local entrances = {}
			if type(r.e) == "table" then
				for i = 1, ENTRANCES do
					local e = r.e[i]
					if type(e) ~= "table" then break end
					local zone, x, y = Share.Text(e.z, 40), Number(e.x, 0, 100), Number(e.y, 0, 100)
					if zone and x and y then entrances[#entrances + 1] = { z = zone, x = x, y = y, n = Share.Text(e.n, 30) } end
				end
			end
			local size = Number(r.s, 1, 40)
			return { by = Store.Name(r.by), n = Share.Text(r.n, NAME) or "Raid", s = size and math.floor(size) or 10, o = math.floor(Number(r.o, 0, 999) or 99),
				e = entrances, m = Share.Text(r.m, 60), mi = Number(r.mi, 1, 99999) and math.floor(r.mi) or nil }
		end,
	})

	-- A boss: r raid id, o order, npc creature, d display id, tk/hl/dp role texts
	Share.Define({
		key = "Z", field = "guideBosses", signal = "GUIDE", officer = true,
		clean = function(_, r, sender)
			if not Share.Named(r.by) or not Share.Said(r.by, sender) or type(r.id) ~= "string" or #r.id > 48 or not Id(r.r) then return nil end
			if r.id:sub(1, #r.r + 1) ~= r.r .. "/" or not Id(r.id:sub(#r.r + 2)) then return nil end
			if r.x == true then return { by = Store.Name(r.by), r = r.r, x = true } end
			local npc, display = Number(r.npc, 1, 9999999), Number(r.d, 1, 9999999)
			return { by = Store.Name(r.by), r = r.r, o = math.floor(Number(r.o, 0, 999) or 99), n = Share.Text(r.n, NAME) or "Boss",
				npc = npc and math.floor(npc) or nil, d = display and math.floor(display) or nil, it = Guide.Items(r.it),
				tk = Share.Text(r.tk, ROLE, true), hl = Share.Text(r.hl, ROLE, true), dp = Share.Text(r.dp, ROLE, true), ab = Share.Text(r.ab, ABILITIES, true) }
		end,
	})

	local function Copy(t)
		local out = {}
		for k, v in pairs(t) do out[k] = v end
		return out
	end

	-- Seed overlaid by officer records, sorted. Cached because pages ask many times a refresh;
	-- callers must not change it.
	local cache, cachedFor
	ns.Listen("GUIDE", function() cache = nil end)
	function Guide.Forget()
		cache = nil
	end

	local function Build()
		local g = ns.G()
		local raids, byId = {}, {}
		local records = g and g.guideRaids or {}
		local bossRecords = g and g.guideBosses or {}
		for _, seed in ipairs(SEED) do
			local raid = Copy(seed)
			raid.b, raid.seed = {}, true
			for _, boss in ipairs(seed.b) do raid.b[#raid.b + 1] = Copy(boss) end
			byId[raid.id] = raid
		end
		for id, r in pairs(records) do
			if r.x then
				byId[id] = nil
			else
				local raid = Copy(r)
				raid.id, raid.b = id, byId[id] and byId[id].b or {}
				raid.seed = byId[id] ~= nil and byId[id].seed or nil
				byId[id] = raid
			end
		end
		for id, r in pairs(bossRecords) do
			local raid = byId[r.r]
			if raid then
				local at
				for i, boss in ipairs(raid.b) do
					if boss.id == id then at = i end
				end
				if r.x then
					if at then table.remove(raid.b, at) end
				else
					local boss = Copy(r)
					boss.id = id
					if at then raid.b[at] = boss else raid.b[#raid.b + 1] = boss end
				end
			end
		end
		for _, raid in pairs(byId) do
			table.sort(raid.b, function(a, b)
				if a.o ~= b.o then return a.o < b.o end
				return a.id < b.id
			end)
			raids[#raids + 1] = raid
		end
		table.sort(raids, function(a, b)
			if a.o ~= b.o then return a.o < b.o end
			return a.n < b.n
		end)
		return raids
	end

	function Guide.Raids()
		local g = ns.G()
		if not cache or cachedFor ~= g then cache, cachedFor = Build(), g end
		return cache
	end

	-- The bosses' spells, for the icon beside each ability and its tooltip: spell id and the icon's
	-- file, used when the game has no texture for the spell. A text names an ability at its start.
	local SPELLS = {
		["Rime Slam"] = { 1302623, "spell_frost_iceclaw" }, ["Stalagmite Upheaval"] = { 1302987, "spell_frost_iceshard" },
		["Frigid Squall"] = { 1302882, "spell_shadow_soulleech_2" }, ["Furious Smash"] = { 1304936, "ability_deathknight_pillaroffrost" },
		["Snowlder Toss"] = { 1302766, "inv_ammo_snowball" }, ["Snowdrift"] = { 1305338, "spell_frost_chillingblast" },
		["Earth totem"] = { 1299020, "spell_nature_earthelemental_totem" }, ["Fire totem"] = { 1298920, "spell_shaman_improvedfirenova" },
		["Water totem"] = { 1301177, "inv_elemental_primal_water" }, ["Wind totem"] = { 1299004, "ability_skyreach_four_wind" },
		["Chain Lightning"] = { 1302131, "spell_nature_chainlightning" }, ["Totemic Resurgence"] = { 1302496, "ability_shaman_totemrelocation" },
		["Flame Nova"] = { 1298920, "spell_shaman_improvedfirenova" }, ["Crushing Waters"] = { 1301177, "inv_elemental_primal_water" },
		["Life Mate"] = { 1308290, "inv_minespider2_blood" }, ["Ruinous Blight"] = { 1292328, "inv_ability_poison_orb" },
		["Dreadful Pierce"] = { 1292327, "inv_minespider2_blood" }, ["Arrax is tanked"] = { 1292327, "inv_minespider2_blood" },
		["Khalith cannot be tanked"] = { 1292267, "inv_misc_web_01" }, ["Coiled Gallows"] = { 1292267, "inv_misc_web_01" },
		["Paralyzing Venom"] = { 1308190, "inv_ability_poison_missile" }, ["Webs on the floor"] = { 1310530, "inv_misc_web_01" },
		["Power Overwhelming"] = { 1293537, "inv_artifact_powerofthedarkside" }, ["Merciless Flood"] = { 1293569, "shaman_pvp_ripplingwaters" },
		["Hydraulic Press"] = { 1293599, "shaman_pvp_ripplingwaters" }, ["The boss summons Corrupted Tears"] = { 1293401, "inv_maldraxxusslime_green" },
		["Crystal Breaker"] = { 1322304, "inv_weapon_hand_08" }, ["Geode Pulse"] = { 1305867, "inv_datacrystal07" },
		["Unstable Amethyst"] = { 1306262, "inv_ability_spellslingermage_splinterspurple" }, ["He changes phase"] = { 1304518, "inv_jewelcrafting_nightseye_02" },
		["Time Stop"] = { 1297966, "spell_mage_altertime_active" }, ["Runic Tempest"] = { 1295651, "spell_mage_nethertempest" },
		["Arcane Orb"] = { 1295764, "spell_mage_arcaneorb" }, ["Arcane Images"] = { 1297871, "spell_arcane_arcaneresilience" },
		["Overflowing Mana"] = { 1297904, "ability_mage_netherwindpresence" },
		["Eternal Bondage"] = { 1292353, "ability_warlock_randomizesuccubusincubus" }, ["Primal Attraction"] = { 1292375, "inv_valentinescardtornleft" },
		["Love Crazed"] = { 1292383, "spell_brokenheart" },
		["Enveloping Shadows"] = { 1292989, "spell_shadow_auraofdarkness" }, ["Fan of Knives"] = { 1292396, "ability_rogue_fanofknives" },
		["Shadowstep"] = { 1293181, "ability_rogue_masterofsubtlety" }, ["Shadow Barrage"] = { 1305053, "spell_holy_circleofrenewal_shadow" },
		["Shadow Wave"] = { 1293251, "spell_holy_circleofrenewal_shadow" },
		["Wild Slash"] = { 1250494, "inv_sword_1h_nature_d_01" }, ["Force of Nature"] = { 1250316, "spell_nature_naturesblessing" },
		["Entangling Roots"] = { 1250381, "spell_nature_stranglevines" }, ["Heaven's Wrath"] = { 1250387, "ability_vehicle_electrocharge" },
		["Thorns Aura"] = { 1330887, "spell_nature_thorns" }, ["Marked for Detonation"] = { 1258041, "ability_hunter_markedfordeath" },
		["Time-Lost Arrow"] = { 1294122, "ability_searingarrow" },
		["Elune's Grace"] = { 1272794, "spell_holy_elunesgrace" }, ["Fought with Stormwraith"] = { 1272446, "achievement_character_nightelf_female" },
		["Everlasting Bond"] = { 1272446, "achievement_character_nightelf_female" }, ["Stormcharged"] = { 1299303, "spell_shaman_thunderstorm" },
		["Renewing Fog"] = { 1289927, "ability_monk_renewingmists" },
		["Rotting Spit"] = { 1263738, "spell_yorsahj_bloodboil_purple" }, ["Unstable Possession"] = { 1287664, "ui_darkshore_warfront_horde_banshee" },
		["Soul Tether"] = { 1270498, "inv_shadowflame_orb" }, ["Aura of Fear"] = { 1294620, "spell_shadow_possession" },
		["Singularity"] = { 1293989, "ability_priest_cascade_shadow" }, ["Lunar and Umbral Marks"] = { 1271351, "spell_nature_moonglow" },
		["A Lunar Mark"] = { 1271351, "spell_nature_moonglow" }, ["An Umbral Mark"] = { 1271352, "artifactability_balancedruid_newmoon" },
		["Starfall"] = { 1286114, "ability_druid_starfall" }, ["Lunar Cascade"] = { 1288388, "spell_arcane_starfire" },
		["Crystallize"] = { 1293889, "spell_frost_ice-shards" },
		["Unstable Dream"] = { 1270810, "spell_fire_burnoutgreen" }, ["Dreamless Waking"] = { 1270648, "inv_legion_faction_dreamweavers" },
		["Emerald Stasis"] = { 1319611, "ability_druid_cyclone" },
		["Dire Laceration"] = { 1269603, "ability_ironmaidens_corruptedblood" }, ["Convoke the Spirits"] = { 1269047, "spell_nature_wispsplode" },
		["Assimilation"] = { 1269532, "spell_fire_moltenbloodgreen" }, ["Dreadful Screech"] = { 1269585, "spell_nzinsanity_fearofdeath" },
		["Kingly Conviction"] = { 1294510, "spell_nature_giftofthewild" }, ["Royal Defiance"] = { 1298874, "inv_helm_crown_c_01_silver" },
		["Wild Form"] = { 1269150, "achievement_dungeon_unboundabomination" },
		["Fireball"] = { 18392, "spell_fire_flamebolt" }, ["Deep Breath"] = { 17086, "spell_fire_fire" }, ["Flame Breath"] = { 18435, "spell_fire_fire" },
		["Knock Away"] = { 19633, "inv_gauntlets_05" }, ["Wing Buffet"] = { 18500, "inv_misc_monsterscales_14" }, ["Lava Eruption"] = { 17731, "spell_fire_fire" },
		["Flame Lash"] = { 18958, "spell_fire_fireball" },
		["Bitter Cold"] = { 1302609, "ability_mage_freeze" }, ["Kindling Flame"] = { 1298921, "spell_shaman_improvedfirenova" },
		["Call of the Earth"] = { 1299020, "spell_nature_earthelemental_totem" }, ["Furious Assault"] = { 1299004, "ability_skyreach_four_wind" },
		["Fixate"] = { 1308207, "ability_fixated_state_red" }, ["Fel Drenched"] = { 1293383, "spell_fel_elementaldevastation" },
		["Violent Swell"] = { 1293604, "ability_shawaterelemental_split" }, ["Corrupted Tears"] = { 1293401, "inv_maldraxxusslime_green" },
		["Amethyst Empowerment"] = { 1304522, "spell_shadow_summonvoidwalker" }, ["Amethyst Expulsion"] = { 1305127, "inv_ore_eternium" },
		["Amethyst Attunement"] = { 1304518, "inv_jewelcrafting_nightseye_02" }, ["Amethyst Cleave"] = { 1303669, "inv_weapon_hand_08" },
		["Inexorable Advance"] = { 1297898, "ability_mage_massinvisibility" }, ["Open Portal"] = { 1297971, "spell_arcane_blast" },
		["Arcane Cascade"] = { 1295641, "spell_shadow_teleport" }, ["Astral Presence"] = { 1297871, "spell_arcane_arcaneresilience" },
		["Heartbreak"] = { 1308991, "spell_brokenheart" }, ["Love Overwhelming"] = { 1293084, "spell_nature_shamanrage" },
		["Passion Nova"] = { 1293180, "inv_misc_greateressence" }, ["Subjects"] = { 1293030, "achievement_character_human_female" },
		["Shadow Pool"] = { 1305327, "ability_racial_shadowmeld" }, ["Spirits of Vengeance"] = { 1292587, "achievement_character_nightelf_female" },
		["Avatar of Vengeance"] = { 1295565, "trade_engineering" }, ["Shadow Strike"] = { 1292387, "ability_rogue_shadowstrike" },
		["Shadow Trap"] = { 1295569, "spell_shadow_gathershadows" },
		["Infernal Slash"] = { 1295903, "spell_fire_felhellfire" }, ["Marks of the Legion"] = { 1296016, "ability_demonhunter_empowerwards" },
		["Rain of Chaos"] = { 1295719, "spell_fire_felrainoffire" }, ["Nether Tear"] = { 1295984, "spell_warlock_demonicportal_green" },
		["Cave In"] = { 1295983, "spell_nature_earthquake" }, ["Mark of Doom"] = { 1295704, "ability_warlock_shadowfurytga" },
		["Mark of Chaos"] = { 1295767, "spell_fel_incinerate" },
		["Mycosis"] = { 1258971, "inv_mushroom_09" }, ["Rotting Breath"] = { 1258572, "spell_deathknight_necroticplague" },
		["Spore-Scarred"] = { 1258753, "ability_creature_disease_03" }, ["Putrid Strike"] = { 1258277, "ability_smash" },
		["Spore Explosion"] = { 1315458, "inv_helm_armor_fungarian_d_01_red" },
		["Phasic Rend"] = { 1291146, "inv_jewelcrafting_90_reagent_purple" }, ["Boulder Toss"] = { 1291088, "inv_stone_14" },
		["Chaotic Attack"] = { 1294592, "creatureportrait_infernal_ball_02" }, ["Avalanche Wave"] = { 1291138, "spell_shaman_earthquake" },
		["Fel Fire"] = { 1313148, "spell_fire_felfire" }, ["Fel Kindling"] = { 1290729, "spell_fire_felimmolation" },
		["Prismatic Aegis"] = { 1291152, "spell_arcane_arcanetorrent" }, ["Arcane Bloom"] = { 1291383, "spell_arcane_invocation" },
		["Chaos Brand"] = { 1290793, "ability_demonhunter_fierybrand" }, ["Poison Spear"] = { 1294189, "ability_throw" },
		["Storm Leap"] = { 1272962, "ability_thunderking_thunderstruck" }, ["Ricochet"] = { 1272758, "inv_ability_darkrangerhunter_blackarrow" },
		["Charged Shot"] = { 1272771, "ability_hunter_zenarchery" }, ["Lightning Aura"] = { 1307008, "spell_nature_lightning" },
		["Rupture"] = { 1272982, "ability_druid_ravage" },
		["Beseech the Mists"] = { 1271853, "ability_vanish" }, ["Unnerving Mist"] = { 1271816, "ability_argus_deathfog" },
		["Writhing Agony"] = { 1271867, "spell_warlock_soulburn" }, ["Gruesome Wail"] = { 1271848, "spell_shadow_deathscream" },
		["Mournful Blow"] = { 1306438, "ability_kick" }, ["Revolting Strike"] = { 1271844, "spell_shadow_deathcoil" },
		["Boiling Scream"] = { 1263086, "ability_ironmaidens_corruptedblood" }, ["Vicious Bite"] = { 1263129, "ability_racial_cannibalize" },
		["Reeking Miasma"] = { 1298627, "ability_creature_poison_01" }, ["Piercing Wail"] = { 1287735, "spell_shadow_psychicscream" },
		["Shrouding Bolt"] = { 1269404, "spell_shadow_shadowbolt" }, ["Malady"] = { 1270427, "ability_rogue_envelopingshadows" },
		["Haunt"] = { 1269872, "ability_warlock_haunt" }, ["Soul Rip"] = { 1269555, "spell_shadow_haunting" },
		["Fractured Soul"] = { 1269557, "inv_shadowflame_debuff" }, ["Soul Vigor"] = { 1270187, "inv_shadowflame_nova" },
		["Collapsing Star"] = { 1271357, "spell_nature_moonglow" }, ["Umbral Collapse"] = { 1271567, "inv_artifact_powerofthedarkside" },
		["Lunar Mark"] = { 1271351, "spell_nature_moonglow" }, ["Umbral Mark"] = { 1271352, "artifactability_balancedruid_newmoon" },
		["Lunar Fire"] = { 1270650, "spell_nature_starfall" }, ["Umbral Fire"] = { 1270651, "spell_nature_starfall" },
		["Lunar Expulsion"] = { 1270830, "spell_mage_arcaneorb_nightborne" }, ["Umbral Expulsion"] = { 1271008, "spell_shadow_seedofdestruction" },
		["Lunar Venting"] = { 1271100, "spell_nature_wispsplode" }, ["Umbral Venting"] = { 1271047, "ability_warlock_shadowfurytga" },
		["Astral Bulwark"] = { 1271632, "spell_arcane_arcaneresilience" }, ["Umbral Bulwark"] = { 1271632, "spell_arcane_arcaneresilience" },
		["Debilitate"] = { 1293874, "spell_shadow_lifedrain02" }, ["Glaive"] = { 1288471, "ability_upgrademoonglaive" },
		["Freezing Trap"] = { 1294444, "spell_frost_frostnova" }, ["Biting Chill"] = { 1294498, "spell_frost_frostshock" },
		["Burning Blade"] = { 1294269, "spell_fire_flametounge" }, ["Chilling Blade"] = { 1294273, "spell_frost_frostbrand" },
		["Multi-Shot"] = { 1293958, "inv_111_hunter_ability_doubleknock" },
		["Hurricane"] = { 1289129, "spell_nature_cyclone" }, ["Mass Insect Swarm"] = { 1289133, "spell_nature_insectswarm" },
		["Maul"] = { 1289144, "ability_druid_maul" }, ["Arcane Wrath"] = { 1280471, "spell_arcane_arcane03" },
		["Starsurge"] = { 1280472, "spell_arcane_invocation" }, ["Sunfire"] = { 1280669, "inv_ability_holyfire_missile" },
		["Crushing Brambles"] = { 1270998, "spell_nature_stranglevines" }, ["Rootbound Agony"] = { 1270260, "inv_misc_root_02" },
		["Emerald Lightning"] = { 1270262, "ability_deathwing_grasping_tendrilsgreen" }, ["Breath of Decay"] = { 1315237, "spell_deathknight_necroticplague" },
		["Anguished Outburst"] = { 1271091, "spell_nature_corrosivebreath" },
		["Dreamfall"] = { 1269045, "spell_druid_sunfall" }, ["Detonate"] = { 1269508, "spell_nature_wispsplode" },
		["Malignancy"] = { 1269624, "ability_creature_poison_06" }, ["Cosmic Wrath"] = { 1270178, "spell_nature_lightning" },
		["Spider Form"] = { 1268815, "inv_minespider2_wetlands" }, ["Crown of the Heavens"] = { 1269934, "ability_druid_manatree" },
		["Tail Sweep"] = { 15847, "inv_misc_monsterscales_05" }, ["Engulfing Flames"] = { 20019, "spell_fire_incinerate" },
		["Bellowing Roar"] = { 22686, "spell_shadow_charm" }, ["Cleave"] = { 19983, "ability_warrior_cleave" },
		["Fire Nova"] = { 20203, "spell_fire_sealoffire" }, ["Eruption"] = { 17731, "spell_fire_fire" },
		["Summon Corrupted Tear"] = { 1293401, "inv_maldraxxusslime_green" },
	}
	-- Longest first, so "Lunar and Umbral Marks" is found before a shorter name it starts with
	local SPELL_NAMES = {}
	for name in pairs(SPELLS) do SPELL_NAMES[#SPELL_NAMES + 1] = name end
	table.sort(SPELL_NAMES, function(a, b) return #a > #b end)
	Guide.SPELLS = SPELLS

	local function SpellIcon(id, file)
		local get = (C_Spell and C_Spell.GetSpellTexture) or GetSpellTexture
		if get then
			local ok, tex = pcall(get, id)
			if ok and tex then return tex end
		end
		return "Interface\\Icons\\" .. file
	end

	-- An abilities text as rows, one sentence each: { text, icon, spell }. The part before a colon is
	-- the ability's name, shown gold.
	function Guide.Abilities(text)
		local out = {}
		if type(text) ~= "string" then return out end
		local rest = text:match("^%s*(.-)%s*$")
		while rest and rest ~= "" do
			local stop, size = rest:find("%.[ \t]+%u"), 1
			local nl = rest:find("\n", 1, true)
			if nl and (not stop or nl < stop) then stop, size = nl, 0 end
			local line = stop and rest:sub(1, stop - 1 + size) or rest
			rest = stop and rest:sub(stop + 1):match("^%s*(.*)$") or nil
			line = line:match("^%s*(.-)%s*$")
			local row = { text = line }
			for _, name in ipairs(SPELL_NAMES) do
				if line:sub(1, #name) == name then
					local spell = SPELLS[name]
					row.spell, row.icon = spell[1], SpellIcon(spell[1], spell[2])
					break
				end
			end
			local head, tail = line:match("^([^:]+):(.*)$")
			if head and #head <= 40 then row.text = "|cffe6c35c" .. head .. ":|r" .. tail end
			if line ~= "" then out[#out + 1] = row end
		end
		return out
	end

	-- A boss's loot: the guide's list, then drops the guild has seen from that boss
	function Guide.Loot(raid, boss)
		local out, seen = {}, {}
		for _, id in ipairs(boss.it or {}) do
			if not seen[id] then seen[id], out[#out + 1] = true, id end
		end
		local g = ns.G()
		local tail, place = ", " .. boss.n, raid.n:lower()
		local learned = {}
		for id, entry in pairs(g and g.catalog or {}) do
			local s = entry.s or ""
			if not seen[id] and not ns.SEED_GONE[id] and s:sub(-#tail) == tail and (s:find("Tier 1 token", 1, true) == 1 or s:lower():find(place, 1, true)) then
				learned[#learned + 1] = id
			end
		end
		table.sort(learned)
		for _, id in ipairs(learned) do out[#out + 1] = id end
		return out
	end

	-- The game's encounter ids, and the names it gives four Hyjal fights that are not the boss's
	-- (DBM-Raids-Forever and the wowaudit list, December 2026)
	local ENCOUNTERS = {
		[3491] = "Chillhowl", [3486] = "Elder Tangleclaw", [3489] = "Khalith the Dreadspinner", [3483] = "Well of Sorrow", [3484] = "Amethrax",
		[3485] = "Ravus and Darlissa", [3487] = "Del'lynar Songwood", [3490] = "Sonya Darkhallow", [3488] = "Umbrinoth",
		[3337] = "Bandalar", [3338] = "Old Gloomlurker", [3339] = "Time-Lost Battalion", [3340] = "Sylvestris Dusksong", [3341] = "Anara Chillwind",
		[3342] = "Elder Minderel", [3343] = "Tracker Stillwind", [3344] = "Ancient of Decay", [3345] = "Gharalis the Abyssal", [3346] = "Kathris the Haunted",
		[3347] = "Council of Thorns", [3348] = "Nythus the Dreambound", [3349] = "The Wild King", [1084] = "Onyxia",
	}
	local ALIASES = {
		["Bandalar, Summit Guardian"] = "Bandalar", ["Sylvestris and Stormwraith"] = "Sylvestris Dusksong",
		["Priestess of the Eclipse"] = "Anara Chillwind", ["The Restoration of Ala'ro"] = "Elder Minderel",
	}

	-- The guide's name for a fight, from the game's encounter id or name
	function Guide.BossName(encounter, name)
		return ENCOUNTERS[tonumber(encounter) or 0] or (type(name) == "string" and ALIASES[name]) or name
	end

	function Guide.Raid(id)
		for _, raid in ipairs(Guide.Raids()) do
			if raid.id == id then return raid end
		end
	end

	-- "Barrow Deeps (10 man, 9 bosses)"
	function Guide.Title(raid)
		local n = #raid.b
		return ("%s (%d man, %d %s)"):format(raid.n, raid.s, n, n == 1 and "boss" or "bosses")
	end

	local function Officer()
		return ns.G() ~= nil and ns.IsOfficer(ns.Me())
	end

	-- Fields: n, s, o, e, m, mi. A new raid gets an id of its own.
	function Guide.SaveRaid(id, fields)
		if not Officer() or not Share.Text(fields.n, NAME) then return nil end
		if not id then
			local g, n = ns.G(), 1
			id = "r" .. ns.Now()
			while (g and g.guideRaids and g.guideRaids[id]) or Guide.Raid(id) do
				n = n + 1
				id = "r" .. ns.Now() .. "_" .. n
			end
		end
		local entrances = {}
		for i, e in ipairs(fields.e or {}) do
			if i > ENTRANCES then break end
			entrances[i] = { z = Share.Text(e.z, 40) or "", x = e.x, y = e.y, n = Share.Text(e.n, 30) }
		end
		local record = { by = ns.Me(), n = Share.Text(fields.n, NAME) or "Raid", s = fields.s or 10, o = fields.o or 99, e = entrances, m = Share.Text(fields.m, 60), mi = fields.mi }
		return Share.Put("U", id, record) and id or nil
	end

	function Guide.RemoveRaid(id)
		if not Officer() or not Id(id) then return false end
		local raid = Guide.Raid(id)
		for _, boss in ipairs(raid and raid.b or {}) do Share.Put("Z", boss.id, { by = ns.Me(), r = id, x = true }) end
		return Share.Put("U", id, { by = ns.Me(), x = true }) ~= nil
	end

	-- Fields: o, n, npc, d, tk, hl, dp. A new boss gets an id of its own in its raid.
	function Guide.SaveBoss(raidId, id, fields)
		if not Officer() or not Id(raidId) or not Share.Text(fields.n, NAME) then return nil end
		if not id then
			local g, n, base = ns.G(), 1, raidId .. "/b" .. ns.Now()
			id = base
			while g and g.guideBosses and g.guideBosses[id] do
				n = n + 1
				id = base .. "_" .. n
			end
		end
		local record = { by = ns.Me(), r = raidId, o = fields.o or 99, n = Share.Text(fields.n, NAME) or "Boss", npc = fields.npc, d = fields.d,
			it = Guide.Items(fields.it), tk = Share.Text(fields.tk, ROLE, true), hl = Share.Text(fields.hl, ROLE, true), dp = Share.Text(fields.dp, ROLE, true),
			ab = Share.Text(fields.ab, ABILITIES, true) }
		return Share.Put("Z", id, record) and id or nil
	end

	function Guide.RemoveBoss(raidId, id)
		if not Officer() then return false end
		return Share.Put("Z", id, { by = ns.Me(), r = raidId, x = true }) ~= nil
	end

	-- Two bosses change places, and every boss of the raid gets the place it then has
	function Guide.MoveBoss(raidId, id, step)
		local raid = Officer() and Guide.Raid(raidId)
		if not raid then return false end
		local list, at = {}, nil
		for i, boss in ipairs(raid.b) do
			list[i] = Copy(boss)
			if boss.id == id then at = i end
		end
		local to = at and at + step
		if not to or to < 1 or to > #list then return false end
		list[at], list[to] = list[to], list[at]
		for i, boss in ipairs(list) do
			if boss.o ~= i then
				boss.o = i
				Guide.SaveBoss(raidId, boss.id, boss)
			end
		end
		return true
	end

	Guide.ROLE_MAX, Guide.NAME_MAX, Guide.ABILITIES_MAX = ROLE, NAME, ABILITIES

	-- Maps
	-- Found by name, so a raid needs no map number; an officer can still set one.
	local byName
	local function Index()
		if byName then return byName end
		byName = {}
		if not (C_Map and C_Map.GetMapChildrenInfo) then return byName end
		local roots = { 946 }
		if C_Map.GetFallbackWorldMapID then
			local ok, id = pcall(C_Map.GetFallbackWorldMapID)
			if ok and type(id) == "number" then roots[#roots + 1] = id end
		end
		for _, root in ipairs(roots) do
			local ok, list = pcall(C_Map.GetMapChildrenInfo, root, nil, true)
			for _, info in ipairs(ok and type(list) == "table" and list or {}) do
				if type(info.mapID) == "number" and type(info.name) == "string" and info.name ~= "" and not ns.IsSecret(info.name) then
					local key = info.name:lower()
					byName[key] = byName[key] or {}
					table.insert(byName[key], { id = info.mapID, kind = info.mapType })
				end
			end
		end
		return byName
	end

	-- A zone by name: the one the world map shows as a zone first
	function Guide.ZoneMap(name)
		if type(name) ~= "string" then return nil end
		local list = Index()[name:lower()]
		if not list then return nil end
		for _, kind in ipairs({ 3, 4, 5 }) do
			for _, m in ipairs(list) do
				if m.kind == kind then return m.id end
			end
		end
		return list[1].id
	end

	-- A raid's floors: the map number an officer set, else the map named like the raid
	local floorCache = {}
	function Guide.Floors(raid)
		local key = tostring(raid.mi or raid.m or raid.n)
		if not floorCache[key] then floorCache[key] = Guide.FindFloors(raid) end
		return floorCache[key]
	end

	function Guide.FindFloors(raid)
		local map = raid.mi
		if not map then
			local list = Index()[(raid.m or raid.n):lower()]
			for _, m in ipairs(list or {}) do
				if m.kind == 4 or m.kind == 6 then map = m.id break end
			end
			map = map or (list and list[1] and list[1].id)
		end
		if not map then return {} end
		if not C_Map then return { { id = map, name = "" } } end
		local floors = {}
		local group = C_Map.GetMapGroupID and select(2, pcall(C_Map.GetMapGroupID, map))
		if type(group) == "number" and C_Map.GetMapGroupMembersInfo then
			local ok, members = pcall(C_Map.GetMapGroupMembersInfo, group)
			if ok and type(members) == "table" then
				for _, f in ipairs(members) do
					if type(f.mapID) == "number" then floors[#floors + 1] = { id = f.mapID, name = f.name or "", h = f.relativeHeightIndex or 0 } end
				end
				table.sort(floors, function(a, b) return a.h < b.h end)
			end
		end
		if #floors == 0 then floors[1] = { id = map, name = "" } end
		return floors
	end

	function Guide.HasArt(map)
		if not (map and C_Map and C_Map.GetMapArtLayers) then return false end
		local ok, layers = pcall(C_Map.GetMapArtLayers, map)
		return ok and type(layers) == "table" and type(layers[1]) == "table" and (layers[1].layerWidth or 0) > 0
	end

	-- The world map at a place, with the game's own waypoint on it
	function Guide.ShowOnWorldMap(map, x, y)
		if not map then return false end
		if x and y and C_Map and C_Map.CanSetUserWaypointOnMap and UiMapPoint and UiMapPoint.CreateFromCoordinates then
			local ok, can = pcall(C_Map.CanSetUserWaypointOnMap, map)
			if ok and can then
				pcall(C_Map.SetUserWaypoint, UiMapPoint.CreateFromCoordinates(map, x / 100, y / 100))
				if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true) end
			end
		end
		if OpenWorldMap then
			pcall(OpenWorldMap, map)
		elseif WorldMapFrame then
			if not WorldMapFrame:IsShown() and ToggleWorldMap then pcall(ToggleWorldMap) end
			if WorldMapFrame.SetMapID then pcall(WorldMapFrame.SetMapID, WorldMapFrame, map) end
		end
		return true
	end

	-- Creature id and name of the target, for a boss's model
	function Guide.TargetNpc()
		local guid = UnitGUID and UnitGUID("target")
		if type(guid) ~= "string" or ns.IsSecret(guid) then return nil end
		local kind, _, _, _, _, npc = strsplit("-", guid)
		if kind ~= "Creature" and kind ~= "Vehicle" then return nil end
		local name = UnitName("target")
		return tonumber(npc), type(name) == "string" and not ns.IsSecret(name) and name or nil
	end
end
