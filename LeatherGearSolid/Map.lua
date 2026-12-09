local _, ns = ...

local Comm = ns.Comm
local Map = {}
ns.Map = Map

-- Guildmates on the world map: a class icon where each one is who shares their place. Nothing is stored;
-- a place not renewed for a few minutes is dropped. The game gives no position inside instances.

local SEND_EVERY, RESEND, STALE = 30, 120, 330
local ICONS = "Interface\\TargetingFrame\\UI-Classes-Circles"
local PIN_SIZE = 18

local places, pins, used = {}, {}, 0
local lastSent, lastAt, gone = nil, 0, true

function Map.Enabled()
	return ns.db ~= nil and ns.db.ui.map ~= false
end

-- Where this character is: map, x and y in ten-thousandths, or nothing inside an instance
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

-- A place on another map moved onto the one shown, through the game's world coordinates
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
						-- The same size on screen at any zoom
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
		-- Offline by a guild list read after the place was told: a list read before that is the older word
		if now - place.t > STALE or (ns.rosterReady and (not m or not m.online) and place.t < (ns.rosterAt or 0)) then
			places[name] = nil
			dropped = true
		end
	end
	Tell(false)
	if dropped or (WorldMapFrame and WorldMapFrame:IsShown()) then Map.Draw() end
end)

-- Raid guide -----------------------------------------------------------------------
-- The data of the raid guide and the maps it draws. In this file and not one of its own: the game only finds
-- a new file of an addon when it starts, so a member who updates while the game runs and reloads would be
-- without it.
do
	local Share, Store = ns.Share, ns.Store
	local Guide = {}
	ns.Guide = Guide

	-- The raid guide: the guild's raids, each with where its entrances are, its map and its bosses, and for each
	-- boss a model and a few lines for tanks, healers and damage dealers. The addon comes with the raids it knows
	-- of; what the officers change, and the raids they add, reach the whole guild and stand over what came with it.
	-- A raid is one record and every boss one more, so a long text never makes a message too big.

	Guide.SIZES = { 10, 20, 40 }
	Guide.ROLES = { { "tk", "Tank" }, { "hl", "Healer" }, { "dp", "DPS" } }
	local NAME, ROLE, ABILITIES, ENTRANCES, ITEMS = 40, 220, 300, 3, 12

	-- What the addon comes with, from the game files: boss names as the raid challenges list them, in their order
	-- until the guild has been inside, the creature numbers for the models, the items the files tie to a boss and
	-- the spells the files give it. Nobody has fought these bosses yet: tactics come when the officers write them.
	-- Boss: name, creature, items, abilities
	local function Bosses(id, list)
		local out = {}
		for i, b in ipairs(list) do out[i] = { id = id .. "/" .. i, r = id, o = i, n = b[1], npc = b[2], it = b[3], ab = b[4] } end
		return out
	end

	local SEED = {
		{ id = "barrow", n = "Barrow Deeps", s = 10, o = 1,
			e = { { z = "Winterspring", x = 52.8, y = 40.4, n = "The Watchers" }, { z = "Azshara", x = 38.7, y = 33.4, n = "Blackmaw Hold" } },
			b = Bosses("barrow", {
				{ "Chillhowl", 259867, { 277172 } },
				{ "Khalith the Dreadspinner", 259902, { 277174 } },
				{ "Amethrax", 259907, { 277179 } },
				{ "Ravus and Darlissa", 259905 },
				{ "Elder Tangleclaw", 259904, { 277175 } },
				{ "Well of Sorrow", 259866, { 277178 } },
				{ "Del'lynar Songwood", 259911 },
				{ "Sonya Darkhallow", 259912, { 286300 } },
			}) },
		{ id = "hyjal", n = "Hyjal Summit", s = 20, o = 2, mi = 2981,
			e = { { z = "Mount Hyjal", x = 89, y = 32, n = "Nordrassil" } },
			b = Bosses("hyjal", {
				{ "Bandalar" },
				{ "Ancient of Decay" },
				{ "Time-Lost Battalion", nil, nil, "A group, not one boss. Time-Lost Arrow: 462-538 physical at one player within 50 yards." },
				{ "Sylvestris Dusksong", 257638, nil, "Shares health with Stormwraith. Elune's Grace: 99% less damage taken. Stormcharged: up to 3 stacks." },
				{ "Old Gloomlurker", 250070, nil, "Renewing Fog: heals 10% of max health per second within 30 yards." },
				{ "Gharalis the Abyssal", 250075, nil, "Rotting Spit: 3 bolts, each leaves an acid pool for 40 s. Unstable Possession: +5% damage dealt and +20% damage taken per stack." },
				{ "Kathris the Haunted", 250077, nil, "Soul Tether: each soul that reaches Kathris gives everyone within 100 yards Malady, 20 Shadow per second, up to 10 stacks. Aura of Fear: 3 s fear within 50 yards. Players ride something in this fight." },
				{ "Anara Chillwind", 249787, nil, "Lunar Mark and Umbral Mark on 3 players. A removed Umbral Mark leaves a void that kills on contact. Singularity pulls players in and kills. Starfall. Lunar Cascade knocks back." },
				{ "Elder Minderel", 253861, nil, "Crystallize: stunned for 10 s and takes 25% more Fire damage." },
				{ "Tracker Stillwind", nil, { 254679 } },
				{ "Council of Thorns" },
				{ "Nythus the Dreambound", 250078, nil, "Unstable Dream: players get far more mana regeneration and haste but take 15% more damage. Dreamless Waking: stunned for 10 s and takes 100% more damage. Emerald Stasis is used by players." },
				{ "The Wild King", 250079, { 268967, 278488 }, "Convoke the Spirits: a spirit every 8 s closes in and explodes. Dreadful Screech: fear within 30 yards. Dire Laceration: bleed and 50% less healing. Wild Form: 15 s cast. Crown of the Heavens keeps his spells going for the rest of the fight." },
			}) },
		{ id = "onyxia", n = "Onyxia's Lair", s = 40, o = 3,
			e = { { z = "Dustwallow Marsh", x = 52.3, y = 76.1, n = "Wyrmbog" } },
			b = { { id = "onyxia/1", r = "onyxia", o = 1, n = "Onyxia", npc = 10184,
				tk = "Phase 1: hold her sideways to the raid, her back to the wall. Phase 2: off-tanks pick up the whelps and the elite Lair Guards. Phase 3: pick her up at once where she lands. Fear Ward or Berserker Rage for her fear.",
				hl = "Fire damage all fight: fire resistance helps. Phase 2: spread out, heal through her Fireballs and never stand in front of her. Phase 3: she fears the raid, so keep clear of the lava.",
				dp = "Stand at her sides, never in front of or behind her. Phase 2: ranged on Onyxia, melee on whelps and Lair Guards, and leave her path before Deep Breath. Fire spells work on her in Forever.",
				ab = "Three phases. Summon Lair Guard brings an elite dragonkin into the fight.", it = { 17966, 18423, 18422 } } } },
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

	-- A raid -------------------------------------------------------------------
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

	-- A boss: its raid, its place in the raid, its name, its model and the three texts --------------------------
	Share.Define({
		key = "Z", field = "guideBosses", signal = "GUIDE", officer = true,
		clean = function(_, r, sender)
			if not Share.Named(r.by) or not Share.Said(r.by, sender) or type(r.id) ~= "string" or #r.id > 48 or not Id(r.r) then return nil end
			if r.id:sub(1, #r.r + 1) ~= r.r .. "/" or not Id(r.id:sub(#r.r + 2)) then return nil end
			if r.x == true then return { by = Store.Name(r.by), r = r.r, x = true } end
			local npc, display = Number(r.npc, 1, 9999999), Number(r.d, 1, 9999999)
			return { by = Store.Name(r.by), r = r.r, o = math.floor(Number(r.o, 0, 999) or 99), n = Share.Text(r.n, NAME) or "Boss",
				npc = npc and math.floor(npc) or nil, d = display and math.floor(display) or nil, it = Guide.Items(r.it),
				tk = Share.Text(r.tk, ROLE), hl = Share.Text(r.hl, ROLE), dp = Share.Text(r.dp, ROLE), ab = Share.Text(r.ab, ABILITIES) }
		end,
	})

	local function Copy(t)
		local out = {}
		for k, v in pairs(t) do out[k] = v end
		return out
	end

	-- Every raid, first to last, each with its bosses first to last: what came with the addon under what the
	-- officers wrote. Worked out once and kept until a raid or a boss changes, or the guild does: a page asks for
	-- it many times a refresh. What it gives is to be read, never changed.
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

	-- fields: n, s, o, e, m, mi. A new raid gets an id of its own.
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

	-- fields: o, n, npc, d, tk, hl, dp. A new boss gets an id of its own in its raid.
	function Guide.SaveBoss(raidId, id, fields)
		if not Officer() or not Id(raidId) or not Share.Text(fields.n, NAME) then return nil end
		id = id or (raidId .. "/b" .. ns.Now())
		local record = { by = ns.Me(), r = raidId, o = fields.o or 99, n = Share.Text(fields.n, NAME) or "Boss", npc = fields.npc, d = fields.d,
			it = Guide.Items(fields.it), tk = Share.Text(fields.tk, ROLE), hl = Share.Text(fields.hl, ROLE), dp = Share.Text(fields.dp, ROLE),
			ab = Share.Text(fields.ab, ABILITIES) }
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

	-- Maps ---------------------------------------------------------------------
	-- The game's maps are found by name, so a raid needs no map number to be set; an officer can still set one.
	-- Every map under the world in one call to the game, read the first time a map is asked for and kept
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

	-- The raid's own map, as a list of its floors: the map number an officer set, else the map named as the raid
	-- or as the officers wrote it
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

	-- Whether the game has art for a map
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

	-- The creature the player has targeted: its number, as an officer takes it for a boss's model
	function Guide.TargetNpc()
		local guid = UnitGUID and UnitGUID("target")
		if type(guid) ~= "string" or ns.IsSecret(guid) then return nil end
		local kind, _, _, _, _, npc = strsplit("-", guid)
		if kind ~= "Creature" and kind ~= "Vehicle" then return nil end
		local name = UnitName("target")
		return tonumber(npc), type(name) == "string" and not ns.IsSecret(name) and name or nil
	end
end
