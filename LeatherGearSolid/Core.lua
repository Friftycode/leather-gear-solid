local ADDON, ns = ...

local GetMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
ns.ADDON = ADDON
ns.VERSION = GetMeta and GetMeta(ADDON, "Version") or "dev"
ns.PREFIX = "LGSolid"
ns.PROTOCOL = 1
ns.MAX_WISH = 40
-- Oldest version that keeps wishlists officer-only; anything older has to update.
ns.PRIVATE_SINCE = "2026.12.8.98"
ns.LEVEL_CAP = 60

local frame = CreateFrame("Frame")
local events, signals = {}, {}

function ns.On(event, fn)
	if not events[event] then
		-- RegisterEvent errors on an event this client does not have
		if not pcall(frame.RegisterEvent, frame, event) then return end
		events[event] = {}
	end
	table.insert(events[event], fn)
end

-- Keep the last few addon errors: the game hides them unless script errors are on. Each still goes
-- to the previous handler, so the game's window and error addons see it; repeats only count up.
local MAX_ERRORS, pending = 20, {}
local function Keep(message)
	if type(message) ~= "string" then return end
	local list = ns.db and ns.db.errors or pending
	for _, e in ipairs(list) do
		if e.e == message then
			e.n, e.t = (e.n or 1) + 1, time()
			return
		end
	end
	local stack = debugstack and debugstack(4, 6, 0) or nil
	table.insert(list, 1, { e = message:sub(1, 400), t = time(), v = ns.VERSION, n = 1, s = type(stack) == "string" and stack:sub(1, 600) or nil })
	while #list > MAX_ERRORS do table.remove(list) end
end
if seterrorhandler and geterrorhandler then
	local before = geterrorhandler()
	pcall(seterrorhandler, function(message, ...)
		if type(message) == "string" and message:find("LeatherGearSolid", 1, true) then pcall(Keep, message) end
		if before then return before(message, ...) end
	end)
end
function ns.Errors()
	return ns.db and ns.db.errors or pending
end
-- Errors from before the saved data loaded move into it once it does
local function KeepPending()
	if not ns.db then return end
	ns.db.errors = type(ns.db.errors) == "table" and ns.db.errors or {}
	for i = #pending, 1, -1 do table.insert(ns.db.errors, 1, pending[i]) end
	while #ns.db.errors > MAX_ERRORS do table.remove(ns.db.errors) end
	wipe(pending)
end

-- A failing listener must not stop the others from hearing the event.
-- WoW's xpcall passes extra arguments on; plain Lua 5.1 does not.
local passes = select(2, xpcall(function(a) return a end, function() end, true)) == true
local function Call(fn, ...)
	if passes then return xpcall(fn, geterrorhandler(), ...) end
	local ok, err = pcall(fn, ...)
	if not ok then geterrorhandler()(err) end
end

frame:SetScript("OnEvent", function(_, event, ...)
	for _, fn in ipairs(events[event]) do Call(fn, ...) end
end)

function ns.Listen(signal, fn)
	signals[signal] = signals[signal] or {}
	table.insert(signals[signal], fn)
end

function ns.Fire(signal, ...)
	local list = signals[signal]
	if not list then return end
	for _, fn in ipairs(list) do Call(fn, ...) end
end

-- A value the game will not let addons read now: secret, or not accessible
ns.IsSecret = function(value)
	if issecretvalue and issecretvalue(value) then return true end
	if canaccessvalue and not canaccessvalue(value) then return true end
	return false
end

function ns.Now()
	return GetServerTime and GetServerTime() or time()
end

-- Forever names are "First Surname-ServerID"; players see the part before the dash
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

-- Versions are year.month.day.build (2026.12.6.75). Returns the date in days, or nil
local function VersionDay(version)
	local y, m, d = tostring(version or ""):match("^(%d%d%d%d)%.(%d%d?)%.(%d%d?)%.%d+$")
	if not y then return nil end
	return math.floor(time({ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12 }) / 86400)
end

ns.VersionDay = VersionDay

-- False when either version is not written that way
function ns.VersionOlder(version, than)
	local a, b = VersionDay(version), VersionDay(than)
	if not a or not b then return false end
	if a ~= b then return a < b end
	return (tonumber(tostring(version):match("%.(%d+)$")) or 0) < (tonumber(tostring(than):match("%.(%d+)$")) or 0)
end

-- A peer who has left the guild keeps the last version we heard. That copy is not a guildmate any more.
local function CurrentPeer(name)
	if not ns.rosterReady then return true end
	return ns.roster[name] ~= nil
end

local function PlausibleVersion(version)
	local day = VersionDay(version)
	return day ~= nil and day <= math.floor(time() / 86400) + 1
end

function ns.NewestVersion()
	local best, day, build = ns.VERSION, VersionDay(ns.VERSION) or 0, tonumber(ns.VERSION:match("%.(%d+)$")) or 0
	local g, today = ns.G and ns.G(), math.floor(time() / 86400)
	for name, peer in pairs(g and g.peers or {}) do
		if CurrentPeer(name) then
			local d, n = VersionDay(peer.v), tonumber(tostring(peer.v):match("%.(%d+)$")) or 0
			if d and d <= today + 1 and (d > day or (d == day and n > build)) then best, day, build = peer.v, d, n end
		end
	end
	return best
end

-- Whether a member has the addon: ourselves, a hello heard from them, or a profile their addon sent
function ns.HasAddon(name)
	if name == ns.Me() then return true end
	local g = ns.G and ns.G()
	if g and g.peers[name] then return true end
	return ns.Share ~= nil and ns.Share.Profile(name) ~= nil
end

-- Online members with the addon, ourselves included: the members list's own count. A hello every
-- fifteen minutes is not waited for, as one who was online before us is heard only at their next.
function ns.AddonOnline()
	local n = 0
	for name, m in pairs(ns.roster) do
		if m.online and ns.HasAddon(name) then n = n + 1 end
	end
	return n
end

-- The newer version this copy should update to, or nil when it is current. Home reads this.
-- An officer's version is enough; otherwise two current members must be ahead, so one changed
-- addon cannot tell the guild to update. A peer who left, or a version from the future, is ignored.
function ns.BehindVersion()
	local best
	local function Consider(version)
		if PlausibleVersion(version) and ns.VersionOlder(ns.VERSION, version) and (not best or ns.VersionOlder(best, version)) then
			best = version
		end
	end
	local wanted = ns.Store and ns.Store.Opt and ns.Store.Opt("mv")
	-- The officers' asked-for version is their word, even when its date is ahead of this computer's clock
	if type(wanted) == "string" and ns.VersionOlder(ns.VERSION, wanted) then best = wanted end
	local g = ns.G and ns.G()
	if g then
		local members, memberBest = 0, nil
		for name, peer in pairs(g.peers or {}) do
			if CurrentPeer(name) and type(peer) == "table" and PlausibleVersion(peer.v) and ns.VersionOlder(ns.VERSION, peer.v) then
				if ns.IsOfficer(name) then
					Consider(peer.v)
				else
					members = members + 1
					if not memberBest or ns.VersionOlder(memberBest, peer.v) then memberBest = peer.v end
				end
			end
		end
		if members >= 2 then Consider(memberBest) end
	end
	return best
end

-- A hello may change whether Home should say an update is available. The notice stays on that page.
function ns.HeardVersion()
	if ns.UI and ns.UI.Refresh then ns.UI.Refresh() end
end

-- The last call within the window wins
local debounced = {}
function ns.Debounce(key, delay, fn)
	debounced[key] = (debounced[key] or 0) + 1
	local mine = debounced[key]
	C_Timer.After(delay, function()
		if debounced[key] == mine then fn() end
	end)
end

-- Specs per class as the game names them, plus the guild's own
ns.CLASSES = { "Warrior", "Paladin", "Hunter", "Rogue", "Priest", "Shaman", "Mage", "Warlock", "Druid" }
ns.SPECS = {
	Warrior = { "Arms", "Fury", "Protection", "Offspec Tank" },
	Paladin = { "Holy", "Protection", "Retribution", "Offspec Tank" },
	Hunter = { "Beast Mastery", "Marksmanship", "Survival" },
	Rogue = { "Assassination", "Combat", "Subtlety" },
	Priest = { "Discipline", "Holy", "Shadow" },
	Shaman = { "Elemental", "Enhancement", "Restoration" },
	Mage = { "Arcane", "Fire", "Frost" },
	Warlock = { "Affliction", "Demonology", "Destruction" },
	Druid = { "Balance", "Feral", "Feral Tank", "Offspec Tank", "Restoration" },
}

local function Letters(text)
	return (text:lower():gsub("[^%a]", ""))
end

local function Distance(a, b)
	local la, lb = #a, #b
	if math.abs(la - lb) > 2 then return 3 end
	local row = {}
	for j = 0, lb do row[j] = j end
	for i = 1, la do
		local prev, ca = row[0], a:byte(i)
		row[0] = i
		for j = 1, lb do
			local here = row[j]
			row[j] = math.min(here + 1, row[j - 1] + 1, prev + (ca == b:byte(j) and 0 or 1))
			prev = here
		end
	end
	return row[lb]
end

-- Normalizes a typed spec ("demo", "Demonoligy") to this addon's spelling; text that is no spec
-- of the class stays as typed. Cached per text.
local specNames = {}
function ns.SpecName(class, text)
	if type(text) ~= "string" or text == "" then return nil end
	if type(class) ~= "string" then class = nil end
	local key = (class or "") .. "\031" .. text
	local known = specNames[key]
	if known then return known end
	local want, best, bestScore, tied = Letters(text), nil, 99, false
	local lists = {}
	if type(class) == "string" and ns.SPECS[class] then
		lists[1] = ns.SPECS[class]
	else
		for _, name in ipairs(ns.CLASSES) do lists[#lists + 1] = ns.SPECS[name] end
	end
	for _, list in ipairs(lists) do
		for _, spec in ipairs(list) do
			local have = Letters(spec)
			local score = have == want and 0 or (#want >= 3 and have:sub(1, #want) == want) and 1
				or Distance(want, have) <= (#have >= 6 and 2 or 1) and 1 + Distance(want, have) or 99
			if score < bestScore then
				best, bestScore, tied = spec, score, false
			elseif score == bestScore and spec ~= best then
				tied = true
			end
		end
	end
	local name = (best and not tied) and best or text
	specNames[key] = name
	return name
end

local GetItemInfoFn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GetItemInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
ns.seedName, ns.seedSource, ns.asked = {}, {}, {}
-- Items the client has not cached, from our list: { slot, class, armor, icon }
ns.seedInfo = {}
-- Loot from our list not yet confirmed on Forever
ns.seedUnsure = {}

function ns.SourceText(id, source)
	source = source or ns.seedSource[id] or ""
	if ns.seedUnsure[id] and source == ns.seedSource[id] then return source .. ", unconfirmed" end
	return source
end
local QUESTION_MARK = 134400

local function TierInfo(name)
	for _, set in ipairs(ns.TIER_SETS or {}) do
		if name:find(set[1], 1, true) then
			for _, slot in ipairs(ns.TIER_SLOTS) do
				for _, word in ipairs(slot[3]) do
					-- Whole words only: Greathelm is not Helm, Legplates are not Plate
					if (" " .. name .. " "):find(" " .. word .. " ", 1, true) then
						local part = slot[2]
						if part == true then part = set[4] elseif part == false then part = set[5] end
						return { slot[1], set[2], set[3],
							("Interface\\Icons\\inv_%s_%s_raid%shyjalc60_d_01"):format(part, set[3]:lower(), set[2]:lower()) }
					end
				end
			end
		end
	end
end

function ns.ItemID(text)
	if type(text) == "number" then return text end
	if type(text) ~= "string" or ns.IsSecret(text) then return nil end
	local id = text:match("item:(%d+)") or text:match("^%s*(%d+)%s*$")
	return id and tonumber(id) or nil
end

-- Returns name, link, quality, icon; the name falls back to our list until the client caches it
function ns.Item(id)
	local name, link, quality, icon
	if GetItemInfoFn then
		local ok, n, l, q = pcall(GetItemInfoFn, id)
		if ok then name, link, quality = n, l, q end
	end
	if GetItemInstant then
		local ok, _, _, _, slot, tex = pcall(GetItemInstant, id)
		if ok and tex ~= QUESTION_MARK then icon = tex end
		if ok and slot and slot ~= "" then ns.slotOf = ns.slotOf or {} ns.slotOf[id] = _G[slot] end
	end
	-- Ask once: an item that cannot load fails every time, and asking again would loop
	if not name and not ns.asked[id] and C_Item and C_Item.RequestLoadItemDataByID then
		ns.asked[id] = true
		pcall(C_Item.RequestLoadItemDataByID, id)
	end
	local known = ns.seedInfo[id]
	return name or ns.seedName[id] or ("Item " .. id), link, quality or 4, icon or (known and known[4]) or nil
end

function ns.ItemLoaded(id)
	if not GetItemInfoFn then return true end
	local ok, name = pcall(GetItemInfoFn, id)
	return not ok or name ~= nil
end

function ns.ItemTip(tooltip, id)
	local known = ns.seedInfo[id]
	if ns.ItemLoaded(id) or not known then
		tooltip:SetHyperlink("item:" .. id)
		return
	end
	local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[4]
	tooltip:SetText(ns.seedName[id] or ("Item " .. id), color and color.r or 0.64, color and color.g or 0.21, color and color.b or 0.93)
	tooltip:AddDoubleLine(known[1], known[3], 1, 1, 1, 1, 1, 1)
	tooltip:AddLine("Classes: " .. known[2], 1, 1, 1)
	tooltip:AddLine(ns.seedSource[id] or "", 0.58, 0.54, 0.47)
end

function ns.ItemText(id, link)
	local name, _, quality = ns.Item(id)
	if link and GetItemInfoFn then
		-- A random item has a name of its own ("of Shadow Wrath"), which only its link tells
		local ok, own, _, q = pcall(GetItemInfoFn, link)
		if ok and type(own) == "string" then name, quality = own, type(q) == "number" and q or quality end
	end
	local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
	return (color and color.hex or "|cffb990f5") .. name .. "|r"
end

function ns.ItemSub(id)
	local slot = ns.Slot(id)
	if slot == "" then return ns.SourceText(id) end
	return ns.seedUnsure[id] and (slot .. ", unconfirmed") or slot
end

function ns.Slot(id)
	return ns.slotOf and ns.slotOf[id] or (ns.seedInfo[id] and ns.seedInfo[id][1]) or ""
end

-- Keyed by short name
ns.roster = {}

local rosterAsked, rosterWaits = -100, false

function ns.RequestRoster()
	if not IsInGuild() then return end
	rosterAsked = GetTime()
	-- Without this the roster lists only online members, and everyone else would look like they left
	if SetGuildRosterShowOffline then pcall(SetGuildRosterShowOffline, true) end
	if C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster() elseif GuildRoster then GuildRoster() end
end

-- The game flags a stale roster but only its own guild window asks again, and only while open.
-- Ask at most once per ten seconds, as often as the game answers.
function ns.RosterStale()
	if rosterWaits or not IsInGuild() then return end
	local wait = rosterAsked + 10 - GetTime()
	if wait <= 0 then return ns.RequestRoster() end
	rosterWaits = true
	ns.After(wait, function()
		rosterWaits = false
		ns.RequestRoster()
	end)
end

local function HoursAway(i)
	if not GetGuildRosterLastOnline then return nil end
	local years, months, days, hours = GetGuildRosterLastOnline(i)
	if years == nil or ns.IsSecret(years) or ns.IsSecret(months) or ns.IsSecret(days) or ns.IsSecret(hours) then return nil end
	years, months, days, hours = tonumber(years), tonumber(months) or 0, tonumber(days) or 0, tonumber(hours) or 0
	if not years then return nil end
	return ((years * 365 + months * 30 + days) * 24) + hours
end

-- Whole days a member has been offline, from the hours the guild roster gives. nil when that is not known.
function ns.DaysAway(hours)
	if type(hours) ~= "number" or ns.IsSecret(hours) or hours < 0 then return nil end
	return math.floor(hours / 24)
end

-- Members not online for at least `days` days, longest away first. Online members and those whose last
-- online time the roster does not give are left out.
function ns.InactiveMembers(days)
	days = math.max(1, math.floor(tonumber(days) or 30))
	local out = {}
	for name, m in pairs(ns.roster) do
		if not m.online then
			local away = ns.DaysAway(m.away)
			if away and away >= days then
				out[#out + 1] = { name = name, days = away, hours = m.away, member = m }
			end
		end
	end
	table.sort(out, function(a, b)
		if a.hours ~= b.hours then return a.hours > b.hours end
		return a.name < b.name
	end)
	return out
end

-- Guild wall: member list changes since this computer last looked
local function Diff(g, complete)
	local first = g.seen == nil or g.seenWhole == false
	g.seen, g.news = g.seen or {}, g.news or {}
	if complete then g.seenWhole = nil elseif first then g.seenWhole = false end
	local now = ns.Now()
	local function Add(kind, name, detail)
		if first then return end
		table.insert(g.news, 1, { t = now, k = kind, n = name, d = detail })
		g.news[41] = nil
	end
	-- A new name under a game id the list held for a name now gone is the same member, renamed
	local byGuid = {}
	for name, old in pairs(g.seen) do
		if type(old.g) == "string" and not ns.roster[name] then byGuid[old.g] = name end
	end
	for name, m in pairs(ns.roster) do
		local old = g.seen[name]
		local seen = { r = m.rankIndex, l = m.level, g = m.guid }
		local before = not old and m.guid and byGuid[m.guid]
		if before then
			old = g.seen[before]
			g.seen[before], byGuid[m.guid] = nil, nil
			Add("rename", name, before)
		elseif not old then
			Add("join", name)
		end
		if old then
			if m.rankIndex < old.r then Add("up", name, m.rank) elseif m.rankIndex > old.r then Add("down", name, m.rank) end
			if m.level >= ns.LEVEL_CAP and old.l < ns.LEVEL_CAP then Add("cap", name) end
		end
		g.seen[name] = seen
	end
	-- A list read only in part would make everyone it lacks look like they left
	if not complete then return end
	for name in pairs(g.seen) do
		if not ns.roster[name] then
			g.seen[name] = nil
			Add("left", name)
		end
	end
end

local ScanClub

local function ScanRoster()
	wipe(ns.roster)
	local total, read = 0, 0
	if IsInGuild() then
		total = GetNumGuildMembers() or 0
		for i = 1, total do
			local name, rank, rankIndex, level, class, zone, note, officerNote, online, _, classFile, _, _, _, _, _, guid = GetGuildRosterInfo(i)
			if name and not ns.IsSecret(name) then
				read = read + 1
				ns.roster[ns.Short(name)] = {
					rank = type(rank) == "string" and rank or "", rankIndex = tonumber(rankIndex) or 99, level = tonumber(level) or 0,
					class = type(class) == "string" and class or nil, classFile = type(classFile) == "string" and classFile or nil,
					online = online and true or false, zone = type(zone) == "string" and zone or "", note = type(note) == "string" and note or "",
					onote = type(officerNote) == "string" and not ns.IsSecret(officerNote) and officerNote or "",
					guid = type(guid) == "string" and not ns.IsSecret(guid) and guid or nil, full = name,
					away = not online and HoursAway(i) or nil,
				}
			end
		end
	end
	ns.rosterReady = next(ns.roster) ~= nil
	-- Only a complete read can tell who left the guild
	ns.rosterWhole = total > 0 and read == total
	-- Anyone heard from after this time may be online, whatever the roster says
	ns.rosterAt = GetTime()
	ns.autoRank = nil
	ScanClub()
	local g = ns.G()
	if g and ns.rosterReady then Diff(g, ns.rosterWhole) end
	ns.Fire("ROSTER")
end

-- Per short name: guild role and the two main professions. The profession skill the game gives
-- is always 1 on WoW: Forever, so skill comes from the member's own addon.
ns.club = {}
local ROLE = Enum and Enum.ClubRoleIdentifier or { Owner = 1, Leader = 2, Moderator = 3 }
local clubAt, clubFocused = -100, nil

local function Plain(value, kind)
	return not ns.IsSecret(value) and type(value) == kind
end

local function ReadClub()
	local clubId = C_Club.GetGuildClubId()
	if not clubId or ns.IsSecret(clubId) then return end
	if clubFocused ~= clubId and C_Club.FocusMembers then
		clubFocused = clubId
		C_Club.FocusMembers(clubId)
	end
	if C_Club.AreMembersReady and C_Club.AreMembersReady(clubId) ~= true then return end
	local ids = C_Club.GetClubMembers(clubId)
	if not Plain(ids, "table") then return end
	local found = {}
	for _, id in ipairs(ids) do
		local info = C_Club.GetMemberInfo(clubId, id)
		if Plain(info, "table") and Plain(info.name, "string") then
			local skills = {}
			for i = 1, 2 do
				local id, name = info["profession" .. i .. "ID"], info["profession" .. i .. "Name"]
				if Plain(id, "number") and id > 0 and Plain(name, "string") and name ~= "" then
					skills[#skills + 1] = { name }
				end
			end
			found[ns.Short(info.name)] = { role = Plain(info.role, "number") and info.role or nil, p = skills }
		end
	end
	return next(found) and found or nil
end

-- Inside an instance the game withholds this list; keep what was read before
function ScanClub(force)
	if not (C_Club and C_Club.GetGuildClubId and C_Club.GetClubMembers and C_Club.GetMemberInfo) or not IsInGuild() then return end
	if not force and GetTime() - clubAt < 30 then return end
	clubAt = GetTime()
	local ok, found = pcall(ReadClub)
	if ok and found then ns.club = found end
end

for _, event in ipairs({ "CLUB_MEMBER_UPDATED", "CLUB_MEMBER_ROLE_UPDATED", "CLUB_MEMBERS_UPDATED" }) do
	ns.On(event, function()
		ns.Debounce("club", 2, function()
			ScanClub(true)
			ns.Fire("ROSTER")
		end)
	end)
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

-- Officers are the ranks from the top down that may read officer chat. Also returns how far down it
-- is read at all, and a state: "none" game never tells, "wait" not yet told, "all" every rank reads it.
local function AutoRank()
	if not (C_GuildInfo and C_GuildInfo.GuildControlGetRankFlags and GuildControlGetNumRanks) then return nil, nil, "none" end
	local ranks = math.min(GuildControlGetNumRanks() or 0, 10)
	if ranks < 1 then return nil, nil, "wait" end
	local best, reach, unbroken = nil, nil, true
	for index = 0, ranks - 1 do
		local ok, flags = pcall(C_GuildInfo.GuildControlGetRankFlags, index + 1)
		if not ok or type(flags) ~= "table" or flags[3] == nil then return nil, nil, "wait" end
		if flags[3] then
			reach = index
			if unbroken then best = index end
		else
			unbroken = false
		end
	end
	if not best then return nil, reach, "wait" end
	if best >= ranks - 1 then return nil, reach, "all" end
	return best, reach, "ok"
end

-- Cached until the member list or the ranks change
local function Ranks()
	if ns.autoRank == nil then
		local best, reach, state = AutoRank()
		ns.autoRank, ns.rankReach, ns.rankState = best or false, reach, state
	end
end

-- The officer rank the game's ranks give, read fresh, and the state of that reading
function ns.AutoOfficerRank()
	Ranks()
	return ns.autoRank or 1, ns.rankState
end

-- Returns the rank and whether the guild master set it by hand
function ns.OfficerRank()
	local g = ns.G()
	if not g then return 1, false end
	if g.settings.manual then return g.settings.rank or 1, true end
	Ranks()
	return ns.autoRank or 1, false
end

-- Settled when set by hand, read from the ranks, or defaulted where the game never tells.
-- Non-officer data is thrown away only when this is true.
function ns.RankKnown()
	local g = ns.G()
	if not g then return false end
	if g.settings.manual then return true end
	Ranks()
	return ns.rankState == "ok" or ns.rankState == "none"
end

-- A wishlist is never sent on officer chat if a rank below the officers can read it, or the game
-- does not say how far down it is read
function ns.OfficerChannelPrivate()
	if not ns.G() then return false end
	Ranks()
	if ns.rankReach == nil or ns.rankState == "wait" or ns.rankState == "none" then return false end
	return ns.rankReach <= (ns.OfficerRank())
end

function ns.IsOfficer(name)
	local g, index = ns.G(), RankIndex(name)
	return g ~= nil and index ~= nil and index <= ns.OfficerRank()
end

-- { index, name } from the top down; index 0 is the guild master
function ns.GuildRanks()
	local out = {}
	if not (GuildControlGetNumRanks and GuildControlGetRankName) then return out end
	for i = 1, math.min(GuildControlGetNumRanks() or 0, 10) do
		local ok, name = pcall(GuildControlGetRankName, i)
		if ok and type(name) == "string" and name ~= "" and not ns.IsSecret(name) then out[#out + 1] = { i - 1, name } end
	end
	return out
end

-- A set of rank indexes, and whether the officers picked it. Default: ranks named for raiding;
-- nil if there are none, meaning everyone.
function ns.RaiderRanks()
	local text = ns.Store and ns.Store.Opt("raiders")
	if type(text) == "string" then
		local set = {}
		for n in text:gmatch("%d+") do set[tonumber(n)] = true end
		return set, true
	end
	local set, any = {}, false
	for _, rank in ipairs(ns.GuildRanks()) do
		if rank[2]:lower():find("raid", 1, true) then set[rank[1]], any = true, true end
	end
	return any and set or nil, false
end

-- Raid content: the Raids tab, raid fields on Home and wishlist reminders. Officers always see it;
-- an unknown rank takes nothing away.
function ns.IsRaider(name)
	name = name or ns.Me()
	if not ns.G() or ns.IsOfficer(name) then return true end
	local set, index = ns.RaiderRanks(), RankIndex(name)
	if not set or index == nil then return true end
	return set[index] == true
end

-- The game's role icon; where the game gives no role, the guild master and officer ranks get it
local LEADER, ASSISTANT = "Interface\\GroupFrame\\UI-Group-LeaderIcon", "Interface\\GroupFrame\\UI-Group-AssistantIcon"
function ns.RankIcon(name)
	local role = ns.club[name] and ns.club[name].role
	if role then
		if role == ROLE.Owner or role == ROLE.Leader then return LEADER end
		return role == ROLE.Moderator and ASSISTANT or nil
	end
	if ns.IsGM(name) then return LEADER end
	return ns.IsOfficer(name) and ASSISTANT or nil
end

function ns.MOTD()
	local text = C_GuildInfo and C_GuildInfo.GetMOTD and C_GuildInfo.GetMOTD() or (GetGuildRosterMOTD and GetGuildRosterMOTD())
	return type(text) == "string" and not ns.IsSecret(text) and text or ""
end

function ns.GuildInfoText()
	local read = C_GuildInfo and C_GuildInfo.GetInfoText or GetGuildInfoText
	local text = read and read()
	return type(text) == "string" and not ns.IsSecret(text) and text or ""
end

function ns.ClassColor(name)
	local m = ns.roster[name]
	local c = m and m.classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[m.classFile]
	if c then return c.r, c.g, c.b end
	return 0.90, 0.93, 0.94
end

-- Forever has no realms: the armory page is found by region, first name and surname
local ARMORY = { [1] = { "en-us", "us" }, [2] = { "ko-kr", "kr" }, [3] = { "en-gb", "eu" }, [4] = { "zh-tw", "tw" } }
function ns.ArmoryLink(name)
	if type(name) ~= "string" or name == "" then return nil end
	local ok, region = pcall(GetCurrentRegion or function() return 3 end)
	local place = ARMORY[ok and region or 3] or ARMORY[3]
	local slug = name:lower():gsub("%s+", "-"):gsub("[^%w%-]", function(c) return ("%%%02X"):format(c:byte()) end)
	return ("https://worldofwarcraft.blizzard.com/%s/forever/%s/armory/character/%s"):format(place[1], place[2], slug)
end

-- Shared data is kept per guild name so guilds never mix
function ns.G()
	if not ns.db or not IsInGuild() then return nil end
	local guild = GetGuildInfo("player")
	if not guild or ns.IsSecret(guild) then return nil end
	local g = ns.db.guilds[guild]
	if not g then
		g = { wish = {}, awards = {}, catalog = {}, peers = {}, settings = { t = 0, rt = 0, rank = 1, lock = false } }
		ns.db.guilds[guild] = g
	end
	-- Data from older versions: officer ranks had no stamp of their own
	if g.settings.rt == nil then
		g.settings.rt = g.settings.manual and g.settings.t or 0
		g.settings.rby = g.settings.manual and g.settings.by or nil
	end
	-- New seed loot is added to what the guild knows, never over it
	local seeded = g.seeded == true and 1 or tonumber(g.seeded) or 0
	if seeded < ns.SEED_VERSION then
		for _, item in ipairs(ns.SEED) do
			local have = g.catalog[item[1]]
			if not have then
				g.catalog[item[1]] = { t = 1, s = item[3] }
			elseif item[3]:find(", ", 1, true) and (have.s == "" or item[3]:sub(1, #have.s + 2) == have.s .. ", ") then
				-- Known by its raid only: now with the boss
				have.s = item[3]
			elseif have.t == 1 and have.s ~= item[3] then
				-- Still the seeded source: take a corrected raid or boss
				have.s = item[3]
			end
		end

		g.seeded = ns.SEED_VERSION
	end
	return g
end

-- Our raid or party members right now, by short name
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
	-- Raid logs are gone: drop what older versions saved, so a login does not keep or trip on them
	ns.db.logVisit, ns.db.logFiles, ns.db.logState = nil, nil, nil
	ns.db.ui.combatLog, ns.db.ui.logs = nil, nil
	-- The raid logs page is gone: a window left on it opens the loot history instead
	if ns.db.ui.page == "logs" then ns.db.ui.page = "history" end
	if type(ns.db.ui.sub) == "table" and ns.db.ui.sub.Raids == "logs" then ns.db.ui.sub.Raids = "history" end
	for _, g in pairs(ns.db.guilds) do
		if type(g) == "table" then
			g.logs, g.logShared, g.logGone, g.logMax, g.logMaxAt = nil, nil, nil, nil, nil
		end
	end
	KeepPending()
	for _, item in ipairs(ns.SEED) do
		ns.seedName[item[1]], ns.seedSource[item[1]] = item[2], item[3]
		ns.seedInfo[item[1]] = item[3] == "Tier 1 set" and TierInfo(item[2]) or nil
		ns.seedUnsure[item[1]] = item[4] == true or nil
	end
	ns.Fire("READY")
end)

ns.On("PLAYER_ENTERING_WORLD", function()
	ns.RequestRoster()
end)
ns.On("GUILD_ROSTER_UPDATE", function(canRequest)
	-- true: the roster changed and is stale. Right after our own request it is the answer itself,
	-- never a reason to ask again.
	if canRequest == true and GetTime() - rosterAsked > 5 then ns.RosterStale() end
	ns.Debounce("roster", 1, ScanRoster)
end)
ns.On("GUILD_RANKS_UPDATE", function()
	ns.autoRank = nil
	ns.Fire("SETTINGS")
end)
-- Guild info comes with the roster, so a change in the guild window asks for it again
ns.On("GUILD_MOTD", function()
	ns.RequestRoster()
	ns.Fire("ROSTER")
end)
ns.On("GROUP_ROSTER_UPDATE", function()
	ns.groupDirty = true
	ns.Fire("GROUP")
end)
ns.On("GET_ITEM_INFO_RECEIVED", function()
	ns.Debounce("items", 0.5, function() ns.Fire("ITEMS") end)
end)
