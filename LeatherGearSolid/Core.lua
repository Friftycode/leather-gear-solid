local ADDON, ns = ...

local GetMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
ns.ADDON = ADDON
ns.VERSION = GetMeta and GetMeta(ADDON, "Version") or "dev"
ns.PREFIX = "LGSolid"
ns.PROTOCOL = 1
ns.MAX_WISH = 40
ns.LEVEL_CAP = 60

-- Game events and the addon's own signals share one small dispatcher
local frame = CreateFrame("Frame")
local events, signals = {}, {}

function ns.On(event, fn)
	if not events[event] then
		-- An event this client does not know makes RegisterEvent error
		if not pcall(frame.RegisterEvent, frame, event) then return end
		events[event] = {}
	end
	table.insert(events[event], fn)
end

frame:SetScript("OnEvent", function(_, event, ...)
	for _, fn in ipairs(events[event]) do fn(...) end
end)

function ns.Listen(signal, fn)
	signals[signal] = signals[signal] or {}
	table.insert(signals[signal], fn)
end

function ns.Fire(signal, ...)
	local list = signals[signal]
	if not list then return end
	for _, fn in ipairs(list) do fn(...) end
end

ns.IsSecret = issecretvalue or function() return false end

function ns.Now()
	return GetServerTime and GetServerTime() or time()
end

-- Forever names are "First Surname-ServerID"; the part before the dash is what players see
function ns.Short(name)
	return name and name:match("^([^%-]+)") or name
end

function ns.Me()
	if not ns.me then
		local first, surname = UnitName("player")
		ns.me = (surname and surname ~= "") and (first .. " " .. surname) or first
	end
	return ns.me
end

function ns.Print(text)
	DEFAULT_CHAT_FRAME:AddMessage("|cff4fd1b5Leather Gear Solid:|r " .. text)
end

function ns.After(delay, fn)
	C_Timer.After(delay, fn)
end

-- One call per burst of changes: the last request inside the window wins
local debounced = {}
function ns.Debounce(key, delay, fn)
	debounced[key] = (debounced[key] or 0) + 1
	local mine = debounced[key]
	C_Timer.After(delay, function()
		if debounced[key] == mine then fn() end
	end)
end

local GetItemInfoFn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GetItemInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
ns.seedName, ns.seedSource, ns.asked = {}, {}, {}

function ns.ItemID(text)
	if type(text) == "number" then return text end
	if type(text) ~= "string" or ns.IsSecret(text) then return nil end
	local id = text:match("item:(%d+)") or text:match("^%s*(%d+)%s*$")
	return id and tonumber(id) or nil
end

-- name, link, quality and icon; the name falls back to our own list until the client has the item cached
function ns.Item(id)
	local name, link, quality, icon
	if GetItemInfoFn then
		local ok, n, l, q = pcall(GetItemInfoFn, id)
		if ok then name, link, quality = n, l, q end
	end
	if GetItemInstant then
		local ok, _, _, _, slot, tex = pcall(GetItemInstant, id)
		if ok then icon = tex end
		if ok and slot and slot ~= "" then ns.slotOf = ns.slotOf or {} ns.slotOf[id] = _G[slot] end
	end
	-- Ask once: an item the client cannot load answers "failed" every time, and asking again would loop
	if not name and not ns.asked[id] and C_Item and C_Item.RequestLoadItemDataByID then
		ns.asked[id] = true
		pcall(C_Item.RequestLoadItemDataByID, id)
	end
	return name or ns.seedName[id] or ("Item " .. id), link, quality or 4, icon
end

function ns.ItemText(id)
	local name, _, quality = ns.Item(id)
	local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
	return (color and color.hex or "|cffb990f5") .. name .. "|r"
end

function ns.Slot(id)
	return ns.slotOf and ns.slotOf[id] or ""
end

-- Guild roster, by short name
ns.roster = {}

function ns.RequestRoster()
	if not IsInGuild() then return end
	if C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster() elseif GuildRoster then GuildRoster() end
end

-- Hours since an offline member was last on, as the guild window counts it
local function HoursAway(i)
	if not GetGuildRosterLastOnline then return nil end
	local years, months, days, hours = GetGuildRosterLastOnline(i)
	if not years then return nil end
	return ((years * 365 + months * 30 + days) * 24) + hours
end

-- The guild wall: what changed in the member list since this computer last looked
local function Diff(g, complete)
	local first = g.seen == nil
	g.seen, g.news = g.seen or {}, g.news or {}
	local function Add(kind, name, detail)
		if first then return end
		table.insert(g.news, 1, { t = ns.Now(), k = kind, n = name, d = detail })
		g.news[41] = nil
	end
	for name, m in pairs(ns.roster) do
		local old = g.seen[name]
		if not old then
			Add("join", name)
		else
			if m.rankIndex < old.r then Add("up", name, m.rank) elseif m.rankIndex > old.r then Add("down", name, m.rank) end
			if m.level >= ns.LEVEL_CAP and old.l < ns.LEVEL_CAP then Add("cap", name) end
		end
		g.seen[name] = { r = m.rankIndex, l = m.level }
	end
	-- A list read only in part would make everyone it lacks look like they left
	if not complete then return end
	for name in pairs(g.seen) do
		if not ns.roster[name] then
			Add("left", name)
			g.seen[name] = nil
		end
	end
end

local function ScanRoster()
	wipe(ns.roster)
	local total, read = 0, 0
	if IsInGuild() then
		total = GetNumGuildMembers() or 0
		for i = 1, total do
			local name, rank, rankIndex, level, class, zone, note, _, online, _, classFile = GetGuildRosterInfo(i)
			if name and not ns.IsSecret(name) then
				read = read + 1
				ns.roster[ns.Short(name)] = {
					rank = rank, rankIndex = rankIndex or 99, level = tonumber(level) or 0, class = class, classFile = classFile,
					online = online and true or false, zone = type(zone) == "string" and zone or "", note = type(note) == "string" and note or "",
					away = not online and HoursAway(i) or nil,
				}
			end
		end
	end
	ns.rosterReady = next(ns.roster) ~= nil
	ns.autoRank = nil
	local g = ns.G()
	if g and ns.rosterReady then Diff(g, total > 0 and read == total) end
	ns.Fire("ROSTER")
end

local function RankIndex(name)
	local m = ns.roster[name]
	if m then return m.rankIndex end
	if name == ns.Me() and IsInGuild() then
		local _, _, index = GetGuildInfo("player")
		return index
	end
end

function ns.IsGM(name)
	return RankIndex(name) == 0
end

-- The guild's own setup says who the officers are: every rank from the top down that may read officer chat.
-- Nothing is assumed when every rank may, or when the game will not say.
local function AutoRank()
	if not (C_GuildInfo and C_GuildInfo.GuildControlGetRankFlags and GuildControlGetNumRanks) then return nil end
	local ranks = math.min(GuildControlGetNumRanks() or 0, 10)
	local best
	for index = 0, ranks - 1 do
		local ok, flags = pcall(C_GuildInfo.GuildControlGetRankFlags, index + 1)
		if not ok or type(flags) ~= "table" or flags[3] == nil then return nil end
		if not flags[3] then break end
		best = index
	end
	if best and best >= ranks - 1 then return nil end
	return best
end

-- The lowest rank that still counts as an officer, and whether the guild master set it by hand
function ns.OfficerRank()
	local g = ns.G()
	if not g then return 1, false end
	if g.settings.manual then return g.settings.rank or 1, true end
	if ns.autoRank == nil then ns.autoRank = AutoRank() or false end
	return ns.autoRank or 1, false
end

function ns.IsOfficer(name)
	local g, index = ns.G(), RankIndex(name)
	return g ~= nil and index ~= nil and index <= ns.OfficerRank()
end

function ns.MOTD()
	local text = C_GuildInfo and C_GuildInfo.GetMOTD and C_GuildInfo.GetMOTD() or (GetGuildRosterMOTD and GetGuildRosterMOTD())
	return type(text) == "string" and not ns.IsSecret(text) and text or ""
end

function ns.ClassColor(name)
	local m = ns.roster[name]
	local c = m and m.classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[m.classFile]
	if c then return c.r, c.g, c.b end
	return 0.90, 0.93, 0.94
end

-- Everything shared is kept per guild name, so another guild's data never mixes with ours
function ns.G()
	if not ns.db or not IsInGuild() then return nil end
	local guild = GetGuildInfo("player")
	if not guild or ns.IsSecret(guild) then return nil end
	local g = ns.db.guilds[guild]
	if not g then
		g = { wish = {}, awards = {}, catalog = {}, peers = {}, settings = { t = 0, rank = 1, lock = false } }
		ns.db.guilds[guild] = g
	end
	if not g.seeded then
		for _, item in ipairs(ns.SEED) do
			g.catalog[item[1]] = g.catalog[item[1]] or { t = 1, s = item[3] }
		end
		g.seeded = true
	end
	return g
end

-- Who is in our raid or party right now, by short name
local group, groupStamp = {}, -1
function ns.Group()
	local stamp = GetNumGroupMembers and GetNumGroupMembers() or 0
	if ns.groupDirty or stamp ~= groupStamp then
		wipe(group)
		groupStamp, ns.groupDirty = stamp, false
		local prefix = IsInRaid() and "raid" or "party"
		for i = 1, stamp do
			local first, surname = UnitName(prefix .. i)
			if first and not ns.IsSecret(first) then
				group[(surname and surname ~= "") and (first .. " " .. surname) or first] = true
			end
		end
		if stamp > 0 then group[ns.Me()] = true end
	end
	return group, stamp > 0
end

ns.On("ADDON_LOADED", function(name)
	if name ~= ADDON then return end
	LeatherGearSolidDB = LeatherGearSolidDB or {}
	ns.db = LeatherGearSolidDB
	ns.db.guilds = ns.db.guilds or {}
	ns.db.ui = ns.db.ui or {}
	if ns.db.ui.alert == nil then ns.db.ui.alert = true end
	for _, item in ipairs(ns.SEED) do
		ns.seedName[item[1]], ns.seedSource[item[1]] = item[2], item[3]
	end
	ns.Fire("READY")
end)

ns.On("PLAYER_ENTERING_WORLD", function()
	ns.RequestRoster()
end)
ns.On("GUILD_ROSTER_UPDATE", function()
	ns.Debounce("roster", 1, ScanRoster)
end)
ns.On("GUILD_RANKS_UPDATE", function()
	ns.autoRank = nil
	ns.Fire("SETTINGS")
end)
ns.On("GUILD_MOTD", function() ns.Fire("ROSTER") end)
ns.On("GROUP_ROSTER_UPDATE", function()
	ns.groupDirty = true
	ns.Fire("GROUP")
end)
ns.On("GET_ITEM_INFO_RECEIVED", function()
	ns.Debounce("items", 0.5, function() ns.Fire("ITEMS") end)
end)
