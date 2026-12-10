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
	local NAME, ROLE, ABILITIES, ENTRANCES, ITEMS = 40, 220, 300, 3, 24

	-- From the game files and from the first kills' logs and loot reports (December 2026). Tactics are
	-- the guides' and the developers' so far; the officers can rewrite them.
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
			e = { { z = "Winterspring", x = 51.0, y = 47.0, n = "Ruins of Kel'Theril" }, { z = "Azshara", x = 38.7, y = 33.4, n = "Through Blackmaw Hold" },
				{ z = "Mount Hyjal", x = 70.0, y = 62.0, n = "Hyjal foothills" } },
			b = Bosses("barrow", {
				{ "Chillhowl", 259867, { 279493, 278555, 278611, 278657, 277172 },
					"Rime Slam: stacks Bitter Cold on the tank. Stalagmite Upheaval: hits a player and all within 5 yards. Frigid Squall: pulls players in under a Blizzard. Furious Smash: when he lands, hits all within 20 yards. Snowlder Toss: a snowball hits a player's spot, 2968 Frost within 5 yards.",
					"Swap tanks on every leap or every third Rime Slam. Each slam stacks Bitter Cold: 2% more damage per stack, and the stacks never drop.",
					"Top everyone up before he lands from Frigid Squall: Furious Smash hits all within 20 yards. Stalagmite Upheaval and Blizzard do most of the damage.",
					"Stand 5 yards apart so Stalagmite Upheaval hits only you. When the snowball (Snowlder Toss) comes at you, step off your spot. Move out of Blizzard and Snowdrift patches." },
				{ "Elder Tangleclaw", 259904, { 278668, 278669, 278958, 278960, 278962, 278963, 277175 },
					"He puts down 2 of 4 totems. Earth totem: brings Earthen Rumblers. Fire totem: Flame Nova, 20% stronger each cast. Water totem: Crushing Waters traps a player in a bubble. Wind totem: stacks his attack speed. Chain Lightning: hits up to 5 players. Totemic Resurgence: brings the totems back.",
					"Melee hits are most of your damage taken. The Wind totem stacks his attack speed until it dies. Killing it resets the stacks.",
					"Bring curse and poison removal. Flame Nova grows each cast while the Fire totem stands. A player in a Crushing Waters bubble takes damage until it breaks.",
					"Kill the most dangerous totem first, all on the same one. Break Crushing Waters bubbles. Spread out for Chain Lightning. Bring a slow for the Rumblers." },
				{ "Khalith the Dreadspinner", 259902, { 278664, 278934, 278936, 278938, 278939, 278942, 277174 },
					"Life Mate: Khalith and Broodweaver Arrax share one health pool. Arrax is tanked and spits poison. Khalith cannot be tanked: it picks a player, follows them and cocoons them at the ceiling. Ruinous Blight: hits the raid. Webs on the floor slow you.",
					"Tank Arrax, the big spider. Its Dreadful Pierce hits hard. Khalith, the small spider, cannot be tanked.",
					"Remove poison. Ruinous Blight is most of the damage: a hit to the raid, then 15 seconds of damage over time. Plan who heals the tank if a healer is cocooned.",
					"Break cocoons at once. Stay out of the webs: they slow you and make the room smaller. Damage to either spider counts." },
				{ "Well of Sorrow", 259866, { 278932, 277178 },
					"Power Overwhelming: a buff on a player, +3% haste and no mana cost, but every 3 seconds it deals Frost damage to you and everyone within 8 yards. Merciless Flood: hits the raid. Hydraulic Press: hits the tank. The boss summons Corrupted Tears.",
					"Hydraulic Press hits you for Frost damage.",
					"Expect constant Frost damage to the raid. Power Overwhelming and Merciless Flood do most of it.",
					"Spread out when you have Power Overwhelming: it hurts everyone within 8 yards of you." },
				{ "Amethrax", 259907, { 278914, 278918, 278920, 278921, 277179 },
					"Crystal Breaker: a cone in front of him that knocks back and leaves Jagged Wounds, so the next one hits 50% harder. Geode Pulse: hits the raid, then burns for 5 seconds. Unstable Amethyst. He changes phase three times: Amethyst Attunement, Empowerment and Expulsion.",
					"Swap tanks after Crystal Breaker. It leaves Jagged Wounds: for 20 seconds, the next one hits you 50% harder.",
					"Geode Pulse is over half the damage: 40 Arcane to everyone, then 5 per second for 5 seconds.",
					"Stay out of the Crystal Breaker cone in front of him." },
				{ "Del'lynar Songwood", 259911, nil,
					"Not killed yet, from the game files. Behind the Vord'anaar Prison door (Brooch of the Wardens). Time Stop: stuns the raid for 12 seconds. Runic Tempest: stand 5 yards apart. Arcane Orb: take turns absorbing it. Arcane Images: cannot be hurt. Overflowing Mana: leaves pools." },
				{ "Ravus and Darlissa", 259905, nil,
					"Not killed yet, from the game files. Behind the door. Eternal Bondage: they share health. Primal Attraction: pulls players to a boss. Love Crazed: charms them. Each boss grows stronger for every charmed player and enrages at 7.",
					nil, nil,
					"Do not let players get charmed: 7 charmed players means enrage. Damage to either boss counts." },
				{ "Sonya Darkhallow", 259912, nil,
					"The Iron Raven, last boss, behind the door. Not killed yet, from the game files. Enveloping Shadows: Shadow damage to the raid, then knives at one spot. Fan of Knives. Shadowstep. Shadow Barrage: leaves Shadow Pools. Shadow Wave: knocks back.",
					nil,
					"Enveloping Shadows hurts the whole raid every second. Fan of Knives adds damage over time to players near her.",
					"When the knives come, move off your spot. Stay out of Shadow Pools." },
			}, { 1, 5, 2, 6, 3, 7, 4, 8 }) },
		{ id = "hyjal", n = "Hyjal Summit", s = 20, o = 2, mi = 2981,
			e = { { z = "Mount Hyjal", x = 89, y = 32, n = "Nordrassil" } },
			b = Bosses("hyjal", {
				{ "Bandalar", 249790, { 278496, 278202, 278203, 278204, 278205, 278206, 278207, 278208, 278209, 278210, 278211, 278212, 278509, 278519, 278215 },
					"Summit Guardian. Wild Slash: a big cone in front of him. Force of Nature: Treants appear about 20 seconds in, then about every minute. Entangling Roots and Heaven's Wrath: about every minute each. Thorns Aura: hurts melee.",
					"Hold him at the edge, facing out. Be in place before Roots land. Second tank: pick up every Treant and bring it to the boss, so the raid's area attacks hit them too.",
					"Dispel Entangling Roots. Heal the main tank through Wild Slash, Roots and Heaven's Wrath. Heal the Treant tank while Treants are up.",
					"Never stand in front of him. Once the Treants are tanked, hit them with area attacks. Treants left alive vanish when he dies. A kill takes 3 to 4 minutes." },
				{ "Ancient of Decay", 250076, { 278251, 279485, 278240 },
					"Rotting Breath: a 15 yard cone in front of him that cuts healing taken by 25%. Mycosis: Nature damage over time, most of the damage. Spore-Scarred: 20% more Nature damage taken. Putrid Strike, Spore Explosion, Marked for Detonation.",
					"Turn Rotting Breath away from the raid. Only you stand in front of him.",
					"Rotting Breath cuts healing taken by 25%, so the tank needs more healing. Mycosis and Spore-Scarred make Nature damage climb.",
					"Do not stand in front of him." },
				{ "Time-Lost Battalion", 250080, { 278264, 278266, 278267, 278269, 278526 },
					"Several enemies at once, among them Basaltus, Vaelorian and Ala'ro. Time-Lost Arrow: about 500 physical damage to a player within 50 yards. Also Phasic Rend, Chaotic Attack, Boulder Toss, Avalanche Wave, Fel Fire, Prismatic Aegis, Arcane Bloom.",
					"Several enemies need a tank at the same time. Give each tank their own enemy.",
					"Time-Lost Arrow hits players at range. The fight is long, 4 to 7 minutes, so spend your mana with care.",
					"Agree on one kill order and keep to it." },
				{ "Sylvestris Dusksong", 257638, { 278278 },
					"Elune's Grace: she takes 99% less damage. Fought with Stormwraith; they share health (Everlasting Bond). Stormcharged stacks to 3. Storm Leap, Ricochet, Charged Shot, Lightning Aura, Rupture.",
					"Tank both Sylvestris and Stormwraith.", nil,
					"Stop all damage while Elune's Grace is up. They share health, so hitting both does not count twice." },
				{ "Old Gloomlurker", 250070, { 278419, 278514, 278226, 278227, 278413, 278414, 278416, 278417, 278418, 278420, 278421, 278422, 278424, 278425, 278426 },
					"Starts hidden in the water. Renewing Fog: heals him 10% a second. Beseech the Mists: brings a Mist-Forgotten Horror that channels Writhing Agony on the raid. Unnerving Mist hides players and enemies far away. He knocks the tank back. A Foglurker, an extra enemy, hits hard.",
					"Stay out of the water until ready. Main tank: pull him and stand so the knockback keeps him in sight. Second tank: hold the Foglurker.",
					"Bring about 5 healers. Gruesome Wail and Writhing Agony hit the raid hard. Give the Foglurker tank their own healer.",
					"Pull him out of Renewing Fog. Find and kill each Mist-Forgotten Horror fast. Leave the Foglurker alone." },
				{ "Gharalis the Abyssal", 250075, { 278504, 278228, 278428, 278430, 278431, 278432, 278433, 278434, 278435, 278436, 278438, 278439, 278440, 278442, 279491 },
					"Boiling Scream: most of the damage. Rotting Spit: 3 bolts, each leaves an acid pool for 40 seconds. Unstable Possession: per stack he deals 5% more damage and takes 20% more. Also Reeking Miasma, Vicious Bite, Piercing Wail.",
					"Damage rises over the fight. Save your cooldowns for the end.",
					"Boiling Scream hits the raid most. Damage grows as the fight goes on. Nature resistance helps against the acid.",
					"Stay out of acid pools. Push damage while Unstable Possession makes him take more." },
				{ "Kathris the Haunted", 250077, { 278449, 278450, 278463, 279028, 279029, 279030 },
					"Soul Tether: calls Fragmented Souls to him. Each one that arrives puts Malady on everyone within 100 yards: 20 Shadow damage a second, stacking up to 10 times. Aura of Fear: 3 second fear within 50 yards. Haunt, Shadow Vent, Tortured Mind. Drops the tier shoulder tokens.",
					"Use Fear Ward, Tremor Totem or Berserker Rage against Aura of Fear.",
					"Haunt is most of the damage, then Fractured Soul and Shadow Vent. Malady stacks hurt the whole raid, so keep group heals ready. Healers need fear protection too.",
					"Stop the Fragmented Souls before they reach him." },
				{ "Anara Chillwind", 249787, { 278500, 278221, 278299, 278301, 278302, 278303, 278304, 278305, 278306, 278309 },
					"Singularity: pulls players in for 15 seconds and kills. Lunar and Umbral Marks: on 3 players. A Lunar Mark ends in a slowing Collapsing Star. An Umbral Mark leaves a void that pulls in within 20 yards and kills on touch. Starfall: 155 Arcane within 3 yards. Lunar Cascade: knocks the raid back.",
					nil,
					"Plan who dispels each mark and where. Heal everyone to full before Lunar Cascade. Players land scattered after it.",
					"Run out of Singularity: it kills the most. Take your mark away from the group. Never touch a void. Stand 3 yards apart for Starfall." },
				{ "Elder Minderel", 253861, { 278312, 278480 },
					"Moonfire: the deadliest spell in the first kill. Crystallize: he is frozen 10 seconds and takes 25% more Fire damage. Also Glaive, Bloom, Lucent Beam, Debilitate.",
					nil,
					"Watch Moonfire targets: it was the deadliest spell in the first kill. The fight is long, about 6 minutes. Pace your mana.",
					"Fire users: save your cooldowns for Crystallize. He takes 25% more Fire damage then." },
				{ "Tracker Stillwind", 250074, { 278224, 278451, 279040, 279041, 279042 },
					"Freezing Trap: freezes players and killed the most in the first kill. Freezing Arrow: also freezes players. Serrated Barb: most of the damage. Also Biting Chill, Burning Blade, Chilling Blade, Multi-Shot. Drops the tier boot tokens.",
					nil,
					"Serrated Barb does most of the damage taken.",
					"Watch for Freezing Trap. It killed the most in the first kill." },
				{ "Council of Thorns", 250082, nil,
					"Elder Sendariel and four druids. Hurricane: the deadliest spell in the kill. Melee hits killed the most in wipes. Also Mass Insect Swarm, Arcane Wrath, Starsurge, Sunfire, Maul.",
					"Plan your cooldowns. Melee hits killed the most in wipes.",
					"Heal the tank first. Melee damage killed the most in wipes.",
					"Move out of Hurricane. Plan who interrupts each druid." },
				{ "Nythus the Dreambound", 250078, nil,
					"Crushing Brambles: kills the most. Rootbound Agony: most of the damage. Dreamless Waking: he is stunned 10 seconds and takes 100% more damage. Unstable Dream: players get far more mana regeneration and 15% haste, but take 15% more damage. Emerald Stasis: players use it to subdue him.",
					nil,
					"During Unstable Dream, spend mana freely. You also take 15% more damage while it lasts.",
					"Save cooldowns for Dreamless Waking: he takes double damage. Choose who uses Emerald Stasis." },
				{ "The Wild King", 250079, { 268967 },
					"Valdrus Blackthorne, last boss. Dire Laceration: a bleed, and 50% less healing taken. Convoke the Spirits: spirits keep coming, close in and explode. Assimilation: pools that heal him. Dreadful Screech: fear. Kingly Conviction: he is immune. Royal Defiance: he does 20% more damage.",
					"When Dire Laceration stacks, swap or use a cooldown. It halves your healing taken and killed the most.",
					"The longest fight, 6.5 to 9 minutes. Dreamfall does most of the damage: plan raid healing around it. Give fear protection for Dreadful Screech. Save cooldowns for Royal Defiance.",
					"Leave Assimilation pools at once. Ranged: kill the spirits before they reach the raid. Do not use cooldowns during Kingly Conviction: he is immune." },
			}) },
		{ id = "onyxia", n = "Onyxia's Lair", s = 40, o = 3,
			e = { { z = "Dustwallow Marsh", x = 52.3, y = 76.1, n = "Wyrmbog" } },
			b = { { id = "onyxia/1", r = "onyxia", o = 1, n = "Onyxia", npc = 10184,
				tk = "She cannot be taunted. Build threat early, and again after phase 2. Hold her on the back wall, facing away: Knock Away cuts threat. Tanks get fire resistance first. Use Fear Ward or Tremor Totem in phase 3.",
				hl = "Fireballs do most of the damage and kill the most: spread out. Top everyone up before each Bellowing Roar. Greater Fire Protection Potion lasts 2 minutes: drink one in phase 2 and one in phase 3.",
				dp = "Let the tank build threat first. Stand at her sides, never in front or behind. Step sideways out of Deep Breath. Use area damage on the whelps. Forever's bosses are said to have no immunities, so fire should work.",
				ab = "Before her are 4 Onyxian Warders: pull them one at a time. Phase 1: she fights on the ground. Phase 2, from 65%: she flies, with Fireballs, Deep Breath and whelps. Phase 3, from 40%: she lands. Bellowing Roar fears the raid. Lava Eruption kills. Kills take 8 to 10 minutes. World buffs end on entry.",
				it = { 278548, 278549, 278550, 278551, 278552, 278553, 279031, 279032, 279033, 17966, 18423, 18422, 18705, 15410 } } } },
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

	function Guide.Raid(id)
		for _, raid in ipairs(Guide.Raids()) do
			if raid.id == id then return raid end
		end
	end

	-- "Barrow Deeps (10 man, 8 bosses)"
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
		id = id or ("r" .. ns.Now())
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
		id = id or (raidId .. "/b" .. ns.Now())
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
