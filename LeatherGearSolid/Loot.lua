local _, ns = ...

local Store = ns.Store
-- The loot window, the roll and the "receives loot" line after the award are one drop: an award can
-- come many minutes after the boss died
local MIN_QUALITY, SAME_DROP = 4, 900

ns.drops = {}

-- Quality comes from the link: a number on this client ("|cnIQ4:"), a color on older ones.
-- Unknown quality stays nil, or every such drop would count as epic.
local HEX = { ["9d9d9d"] = 0, ffffff = 1, ["1eff00"] = 2, ["0070dd"] = 3, a335ee = 4, ff8000 = 5, e6cc80 = 6 }
local function Quality(id, link)
	if link then
		local q = link:match("|cnIQ(%d+):")
		if q then return tonumber(q) end
		local hex = link:match("|c%x%x(%x%x%x%x%x%x)|Hitem:")
		if hex and HEX[hex:lower()] then return HEX[hex:lower()] end
	end
	if C_Item and C_Item.GetItemQualityByID then
		local ok, q = pcall(C_Item.GetItemQualityByID, id)
		if ok and type(q) == "number" then return q end
	end
	local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	if info then
		local ok, _, _, q = pcall(info, id)
		if ok and type(q) == "number" then return q end
	end
	return nil
end

local function InRaidInstance()
	local inside, kind = IsInInstance()
	return inside and kind == "raid"
end

-- A guild raid, as against guildmates who join another guild's raid: a guild member leads it, or at
-- least a third of the group is from the guild. A guild raid with pugs in it is still one.
local GUILD_SHARE = 1 / 3
local guildRaid = true
local function UnitFull(unit)
	local first, surname = UnitName(unit)
	if type(first) ~= "string" or first == "" or ns.IsSecret(first) or ns.IsSecret(surname) then return nil end
	return (type(surname) == "string" and surname ~= "") and (first .. " " .. surname) or first
end
local function GuildGroup()
	if not (IsInGroup and IsInGroup()) or not ns.rosterReady then return true end
	local units, n = { "player" }, type(GetNumGroupMembers) == "function" and GetNumGroupMembers() or 0
	if IsInRaid and IsInRaid() then
		for i = 1, n do units[#units + 1] = "raid" .. i end
	else
		for i = 1, n - 1 do units[#units + 1] = "party" .. i end
	end
	local seen, total, ours, lead = {}, 0, 0, false
	for _, unit in ipairs(units) do
		local name = UnitFull(unit)
		if name and not seen[name] then
			seen[name] = true
			total = total + 1
			if name == ns.Me() or ns.roster[name] then
				ours = ours + 1
				local leads = type(UnitIsGroupLeader) == "function" and UnitIsGroupLeader(unit)
				if not ns.IsSecret(leads) and leads == true then lead = true end
			end
		end
	end
	-- Most names hidden, as in a fight: the last answer stands
	local size = type(GetNumGroupMembers) == "function" and GetNumGroupMembers() or total
	if total * 2 < size then return nil end
	return lead or ours >= total * GUILD_SHARE
end
function ns.GuildRaid()
	local now = GuildGroup()
	if now ~= nil then guildRaid = now end
	return guildRaid
end

-- The boss a drop came from: the creature looted, else the boss killed in the last few minutes.
-- Named as the raid guide names it, so the guide can list the drop under that boss.
local BOSS_LOOT = 600
local lastKill

local function GuideName(npc, name)
	for _, raid in ipairs(ns.Guide and ns.Guide.Raids() or {}) do
		for _, boss in ipairs(raid.b) do
			if (npc and boss.npc == npc) or (name and boss.n == name) then return boss.n end
		end
	end
	return name
end

-- The raids by the game's instance id, under the names the guide and the loot lists use: a German
-- client calls Onyxia's Lair "Onyxias Hort"
local RAIDS = { [3052] = "Barrow Deeps", [2981] = "Hyjal Summit", [249] = "Onyxia's Lair" }
local function Place()
	if type(GetInstanceInfo) ~= "function" then return "", nil end
	local name, _, _, _, _, _, _, map = GetInstanceInfo()
	map = not ns.IsSecret(map) and tonumber(map) or nil
	if type(name) ~= "string" or ns.IsSecret(name) then name = "" end
	return map and RAIDS[map] or name, map
end

-- A source as the guild keeps it, "Raid, Boss", with the raid the guide puts that boss in. Mends drops
-- filed under a raid's name in another language, or under a boss killed in another raid minutes before.
function ns.FixSource(s)
	if type(s) ~= "string" then return s end
	local raidName, boss = s:match("^(.-), (.+)$")
	if not raidName or raidName == "Tier 1 token" or raidName == "Added by hand" or boss == "trash" then return s end
	for _, raid in ipairs(ns.Guide and ns.Guide.Raids() or {}) do
		for _, b in ipairs(raid.b) do
			if b.n == boss then return raid.n == raidName and s or (raid.n .. ", " .. boss) end
		end
	end
	return s
end

for _, event in ipairs({ "ENCOUNTER_END", "BOSS_KILL" }) do
	ns.On(event, function(encounter, name, _, _, success)
		-- Forever's engine may say true where older clients say 1
		if event == "ENCOUNTER_END" and success ~= 1 and success ~= true then return end
		if ns.IsSecret(encounter) then encounter = nil end
		if type(name) == "string" and name ~= "" and not ns.IsSecret(name) then
			-- Four Hyjal fights are named otherwise than their boss ("Priestess of the Eclipse")
			lastKill = { n = GuideName(nil, ns.Guide and ns.Guide.BossName(encounter, name) or name), t = ns.Now(), at = (Place()) }
		end
	end)
end

local function SourceNpc(slot)
	if type(GetLootSourceInfo) ~= "function" then return nil end
	local ok, guid = pcall(GetLootSourceInfo, slot)
	if not ok or type(guid) ~= "string" or ns.IsSecret(guid) then return nil end
	local kind, _, _, _, _, npc = strsplit("-", guid)
	return (kind == "Creature" or kind == "Vehicle") and tonumber(npc) or nil
end

-- The Raid drops list is the officers'; a raider's client only needs to tell one drop from the next, and
-- keeps that in memory alone
local heard = {}

function ns.AddDrop(id, byHand, npc, copies)
	local officer = ns.IsOfficer(ns.Me())
	if not officer and not ns.IsRaider(ns.Me()) then return end
	local list = officer and ns.drops or heard
	local now = ns.Now()
	-- The same drop is seen in the loot window, its roll and the loot line: counted once, unless the
	-- window holds more than one of it. One added by hand is always another.
	if not byHand then
		local recent = 0
		for _, d in ipairs(list) do
			if d.item == id and now - d.t < SAME_DROP then recent = recent + 1 end
		end
		if recent >= (copies or 1) then return end
	end
	-- A new copy of an item whose earlier copies are all given is rolled for anew
	if officer and ns.OpenCopies(id) == 0 and ns.rolls.sessions[id] then
		ns.rolls.sessions[id] = nil
		if ns.rolls.active == id then ns.rolls.active = nil end
	end
	local place = Place()
	table.insert(list, 1, { item = id, t = now })
	if #list > 60 then table.remove(list) end
	local boss = npc and GuideName(npc)
	-- The last kill counts only in the raid it was in
	if not boss and lastKill and now - lastKill.t < BOSS_LOOT and lastKill.at == place then boss = lastKill.n end
	if byHand or place == "" then
		Store.Learn(id, "Added by hand")
	else
		Store.Learn(id, place, type(boss) == "string" and boss or nil)
	end
	if ns.SaveLoot then ns.SaveLoot() end
	ns.Fire("DROP", id)
end

local function Seen(link, npc, copies)
	if not link or ns.IsSecret(link) or not InRaidInstance() then return end
	local id = ns.ItemID(link)
	if id and (Quality(id, link) or 0) >= MIN_QUALITY then
		if copies then copies[id] = (copies[id] or 0) + 1 end
		ns.AddDrop(id, nil, npc, copies and copies[id])
	end
end

ns.On("LOOT_READY", function()
	local copies = {}
	for slot = 1, GetNumLootItems() do
		local ok, link = pcall(GetLootSlotLink, slot)
		if ok then Seen(link, SourceNpc(slot), copies) end
	end
end)
ns.On("START_LOOT_ROLL", function(rollID)
	local ok, link = pcall(GetLootRollItemLink, rollID)
	if ok then Seen(link) end
end)
ns.On("CHAT_MSG_LOOT", function(text)
	if ns.IsSecret(text) or type(text) ~= "string" then return end
	-- Keep the color prefix: the quality is read from it
	Seen(text:match("|c[^|]*|Hitem:.-|h.-|h") or text:match("|Hitem:.-|h.-|h"))
end)

-- Rolls
-- Each officer's addon reads them from the game's own roll lines; none of it is sent. One roll is open
-- at a time: a call names who may roll and ends after ROLL_TIME, so a late roll, a reroll after a tie and
-- a roll for the next item can be told apart. Every officer's addon takes the call from the raid chat
-- line of the officer who made it, and so sees the same rolls.
local ROLL_TIME, LEEWAY, PER_ROUND, MAX_ROLLS, KEEP_ITEMS, KEEP_HOURS = 30, 2, 3, 300, 40, 3
ns.ROLL_TIME = ROLL_TIME
ns.rolls = { sessions = {}, active = nil }

-- Copies of an item dropped and not yet given
function ns.OpenCopies(item)
	local n = 0
	for _, d in ipairs(ns.drops) do
		if d.item == item and not d.to then n = n + 1 end
	end
	return n
end

-- Drops follow the guild's awards, whoever gave them: an award marks the oldest open copy of its item
-- that dropped before it as given, and one undone opens it again. So every officer's Raid drops agree.
function ns.SyncDrops()
	local g = ns.G()
	if not g or not ns.drops[1] then return end
	local used, changed = {}, false
	for _, d in ipairs(ns.drops) do
		local a = d.award and g.awards[d.award]
		if d.award and (not a or a.x) then
			local s = ns.rolls.sessions[d.item]
			if s and d.to then s.given[d.to] = nil end
			d.to, d.award, changed = nil, nil, true
		elseif d.award then
			used[d.award] = true
		end
	end
	local list = {}
	for id, a in pairs(g.awards) do
		if not a.x and not used[id] then list[#list + 1] = a end
	end
	table.sort(list, function(a, b) return (a.at or a.t) < (b.at or b.t) end)
	for _, a in ipairs(list) do
		for i = #ns.drops, 1, -1 do
			local d = ns.drops[i]
			if d.item == a.item and not d.to and (a.at or a.t) >= d.t - 60 then
				d.to, d.award, changed = a.to, a.id, true
				local s = ns.rolls.sessions[d.item]
				if s then s.given[a.to] = true end
				break
			end
		end
	end
	if changed and ns.SaveLoot then ns.SaveLoot() end
end
ns.Listen("AWARDS", function() ns.SyncDrops() end)

local function Escape(text)
	return (text:gsub("[%(%)%.%%%+%-%*%?%[%]%^%$]", "%%%0"))
end

-- The game's roll line as a pattern, in any language: positions (%2$d) and Korean grammar choices
-- (|1이;가;) are allowed for
local rollPattern, rollOrder, rollMarks
local function Build(text)
	-- The game shows one of the two; the name then ends with it
	local marks = {}
	text = text:gsub("|1([^;]*);([^;]*);", function(a, b)
		marks[#marks + 1], marks[#marks + 2] = a, b
		return "\001"
	end)
	local parts, order, at = {}, {}, 1
	while true do
		local s, e, pos, kind = text:find("%%(%d*)%$?([sd])", at)
		if not s then break end
		parts[#parts + 1] = Escape(text:sub(at, s - 1))
		order[#order + 1] = tonumber(pos) or (#order + 1)
		parts[#parts + 1] = kind == "s" and "(.+)" or "(%d+)"
		at = e + 1
	end
	parts[#parts + 1] = Escape(text:sub(at))
	local seen = {}
	for _, n in ipairs(order) do seen[n] = true end
	if #order ~= 4 or not (seen[1] and seen[2] and seen[3] and seen[4]) then return false, nil end
	return (("^" .. table.concat(parts) .. "$"):gsub("\001", ".-")), order, marks
end

local function RollPattern()
	if rollPattern == nil then
		rollPattern, rollOrder, rollMarks = Build(type(RANDOM_ROLL_RESULT) == "string" and RANDOM_ROLL_RESULT or "%s rolls %d (%d-%d)")
	end
	return rollPattern, rollOrder, rollMarks
end

-- name, roll, low, high, or nil. format: another language's roll line, for the tests
function ns.ReadRoll(text, format)
	local pattern, order, marks
	if format then pattern, order, marks = Build(format) else pattern, order, marks = RollPattern() end
	if not pattern then return nil end
	local found = { pcall(string.match, text, pattern) }
	if not found[1] or found[2] == nil then return nil end
	local v = {}
	for i, n in ipairs(order) do v[n] = found[i + 1] end
	local roll, low, high = tonumber(v[2]), tonumber(v[3]), tonumber(v[4])
	if not roll or not low or not high or v[1] == "" then return nil end
	for _, mark in ipairs(marks or {}) do
		if mark ~= "" and #v[1] > #mark and v[1]:sub(-#mark) == mark then
			v[1] = v[1]:sub(1, -#mark - 1)
			break
		end
	end
	return v[1], roll, low, high
end

-- The roll line may give a first name alone, or carry a realm. Returns the full name, or the name as
-- given and the list of those it could be when it fits more than one and the call does not settle it.
local function Roller(name, called)
	name = ns.Short(name)
	local group = ns.Group()
	if ns.roster[name] or group[name] or (called and called[name]) then return name end
	local function Matches(names)
		local list = {}
		for full in pairs(names) do
			if full:match("^(%S+)") == name then list[#list + 1] = full end
		end
		return list
	end
	local list = Matches(group)
	if #list == 0 then list = Matches(ns.roster) end
	if #list == 1 then return list[1] end
	if #list > 1 then
		local only
		for _, full in ipairs(list) do
			if called and called[full] then
				if only then only = false break end
				only = full
			end
		end
		if only then return only end
		table.sort(list)
		return name, list
	end
	return name
end
ns.Roller = Roller

local function Changed()
	if ns.SaveLoot then ns.SaveLoot() end
	if ns.UI and ns.UI.Refresh then ns.UI.Refresh() end
end

-- Those tied on the best wishlist number in the raid, the ones a call names
local function Tied(item)
	local names = {}
	for _, c in ipairs(Store.Wanters(item)) do
		if c.tie then names[#names + 1] = c.name end
	end
	return names
end

local function Prune()
	local items = {}
	for item, s in pairs(ns.rolls.sessions) do items[#items + 1] = { item = item, at = s.rounds[1] and s.rounds[1].at or 0 } end
	if #items <= KEEP_ITEMS then return end
	table.sort(items, function(a, b) return a.at < b.at end)
	for i = 1, #items - KEEP_ITEMS do
		if items[i].item ~= ns.rolls.active then ns.rolls.sessions[items[i].item] = nil end
	end
end

-- A new round on an item: those called, in the order said. The first round starts the item's rolls
-- over; a later one, after a tie, is for the tied alone.
function ns.CallRolls(item, called, by, again)
	local s = ns.rolls.sessions[item]
	if not again or not s then
		s = { item = item, by = by or ns.Me(), rounds = {}, rolls = {}, passed = {}, given = {}, extra = {} }
		ns.rolls.sessions[item] = s
	end
	local set, names = {}, {}
	for _, n in ipairs(called or Tied(item)) do
		if type(n) == "string" and n ~= "" and not set[n] then set[n], names[#names + 1] = true, n end
	end
	local now = ns.Now()
	s.rounds[#s.rounds + 1] = { called = set, names = names, at = now, ends = now + ROLL_TIME }
	ns.rolls.active = item
	Prune()
	Changed()
	return s
end

function ns.StartRolls(item, called, by)
	return ns.CallRolls(item, called, by, false)
end

-- More names for the round, from an officer's next chat line, or more time: a reminder
function ns.AddToRolls(item, names)
	local s = ns.rolls.sessions[item]
	local round = s and s.rounds[#s.rounds]
	if not round then return end
	for _, n in ipairs(names or {}) do
		if not round.called[n] then round.called[n], round.names[#round.names + 1] = true, n end
	end
	Changed()
end

function ns.ExtendRolls(item)
	local s = ns.rolls.sessions[item]
	local round = s and s.rounds[#s.rounds]
	if not round then return end
	round.ends = ns.Now() + ROLL_TIME
	ns.rolls.active = item
	Changed()
end

-- An award settles the roll for that player; another copy goes to the next best roll
function ns.RollsGiven(item, name)
	local s = ns.rolls.sessions[item]
	if not s then return end
	s.given[name] = true
	Changed()
end

ns.On("CHAT_MSG_SYSTEM", function(text)
	local item = ns.rolls.active
	local s = item and ns.rolls.sessions[item]
	if not s or not ns.G() or not ns.IsOfficer(ns.Me()) then return end
	-- Chat is unreadable during some boss fights: say so rather than show nobody rolling
	if ns.IsSecret(text) then
		s.unread = true
		return Changed()
	end
	if type(text) ~= "string" then return end
	local name, roll, low, high = ns.ReadRoll(text)
	if not name then return end
	local n, round = #s.rounds, s.rounds[#s.rounds]
	local now = ns.Now()
	-- Long after the end nothing is open: a roll then is for something else
	if not round or now > round.ends + 300 then return end
	local who, maybe = Roller(name, round.called)
	local mine = 0
	for _, r in ipairs(s.rolls) do
		if r.name == who and r.round == n then mine = mine + 1 end
	end
	-- One spamming /roll cannot fill the list: past a few, rolls are only counted
	if mine >= PER_ROUND or #s.rolls >= MAX_ROLLS then
		s.extra[who] = (s.extra[who] or 0) + 1
		return Changed()
	end
	s.rolls[#s.rolls + 1] = { name = who, roll = roll, low = low, high = high, t = now, round = n, late = now > round.ends + LEEWAY or nil, maybe = maybe }
	Changed()
end)

-- "pass" in raid chat or a whisper from one called to roll: they are out of the round
local PASS = { pass = true, p = true, ["-1"] = true }
-- Another officer's call: "<item> /roll 100 within 30 seconds: A, B", "<item> also /roll 100: C",
-- "<item> tie on 70. /roll 100 again within 30 seconds: A, B", "<item> still to /roll 100: A"
local function HeardCall(text, sender)
	if not ns.IsOfficer(sender) or sender == ns.Me() or not ns.IsOfficer(ns.Me()) then return end
	local id = tonumber(text:match("|Hitem:(%d+)"))
	local rest = text:match("|h|r(.*)$") or text:match("|h(.*)$")
	if not id or not rest or not rest:find("/roll 100", 1, true) then return end
	local names = {}
	for part in (rest:match(":%s*(.-)%s*$") or ""):gmatch("[^,]+") do
		-- A reserver's SR+ points follow the name: "Alda Stonefield (+20)"
		part = part:match("^%s*(.-)%s*$"):gsub("%s*%(%+%d+%)$", "")
		if part ~= "" then names[#names + 1] = part end
	end
	local s = ns.rolls.sessions[id]
	-- An open roll names nobody: everyone in the raid may roll
	if rest:find("is an open roll", 1, true) then
		names = {}
		for name in pairs(ns.Group()) do names[#names + 1] = name end
		table.sort(names)
		ns.CallRolls(id, names, sender, false).open = rest:find("off spec", 1, true) and "os" or "ms"
	elseif rest:find(" again", 1, true) and s then
		ns.CallRolls(id, names, sender, true)
	elseif rest:find("^%s*also ") and s then
		ns.AddToRolls(id, names)
	elseif rest:find("^%s*still ") and s then
		ns.ExtendRolls(id)
	else
		ns.CallRolls(id, names, sender, false)
	end
end

local function Said(text, sender, raid)
	if type(text) ~= "string" or type(sender) ~= "string" or ns.IsSecret(text) or ns.IsSecret(sender) or not ns.G() or not ns.IsOfficer(ns.Me()) then return end
	sender = ns.Short(sender)
	if raid then HeardCall(text, sender) end
	local item = ns.rolls.active
	local s = item and ns.rolls.sessions[item]
	local round = s and s.rounds[#s.rounds]
	if not round or not PASS[text:lower():match("^%s*(.-)%s*$")] or ns.Now() > round.ends + LEEWAY then return end
	local who = Roller(sender, round.called)
	if round.called[who] and not s.passed[who] then
		s.passed[who] = #s.rounds
		Changed()
	end
end
for _, event in ipairs({ "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER", "CHAT_MSG_RAID_WARNING" }) do
	ns.On(event, function(text, sender) Said(text, sender, true) end)
end
for _, event in ipairs({ "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_WHISPER" }) do
	ns.On(event, function(text, sender) Said(text, sender, false) end)
end

-- What an item's rolls come to. reason(name, round) says why one who was not called may not roll.
-- copies: how many of it are still to give; at 0 nobody more wins. Returns nil before any call, else
-- { wrong = { { name, why } }, rows = { [name] = { text, won, tie, waiting } }, winner, tie = { names },
-- top, open, left (seconds), none, round, called = { names }, unread, extra }
-- bonus: optional, a player's SR+ points, added to each of their rolls
function ns.RollResult(item, reason, copies, bonus)
	local s = ns.rolls.sessions[item]
	if not s or #s.rounds == 0 then return nil end
	local function Plus(n)
		local p = bonus and bonus(n) or 0
		return type(p) == "number" and p > 0 and p or 0
	end
	-- "57", or with points "57 +20 = 77"
	local function Said(n, raw)
		local p = Plus(n)
		return p > 0 and ("%s +%d = %d"):format(raw, p, raw + p) or tostring(raw)
	end
	local now, last = ns.Now(), #s.rounds
	local out = { wrong = {}, rows = {}, round = last, unread = s.unread, extra = s.extra, given = s.given, by = s.by, plus = bonus ~= nil or nil, openRoll = s.open }
	local history = {}
	for k, round in ipairs(s.rounds) do
		local first, raw = {}, {}
		for _, r in ipairs(s.rolls) do
			if r.round == k then
				local why
				if r.maybe then
					why = ("Rolled %d, but %d raid members are called %s: check who it was"):format(r.roll, #r.maybe, r.name)
				elseif not round.called[r.name] then
					why = ("Rolled %d, but %s"):format(r.roll, reason and reason(r.name, k) or "was not called to roll")
				elseif not (r.low == 1 and r.high == 100) then
					why = ("Rolled %d of %d-%d, not of 1-100"):format(r.roll, r.low, r.high)
				elseif s.passed[r.name] and s.passed[r.name] <= k then
					why = ("Rolled %d after passing"):format(r.roll)
				elseif first[r.name] then
					why = ("Rolled again (%d): the first roll counts"):format(r.roll)
				elseif r.late then
					why = ("Rolled %d after the time was up"):format(r.roll)
				else
					first[r.name], raw[r.name] = r.roll + Plus(r.name), r.roll
					history[r.name] = history[r.name] and (history[r.name] .. ", then " .. Said(r.name, r.roll)) or Said(r.name, r.roll)
				end
				if why then out.wrong[#out.wrong + 1] = { name = r.name, why = why } end
			end
		end
		if k == last then
			local top, tops, waiting = nil, {}, 0
			for _, n in ipairs(round.names) do
				local v = first[n]
				if s.given[n] or (s.passed[n] and s.passed[n] <= k) then
					-- out of it
				elseif v then
					if not top or v > top then top, tops = v, { n } elseif v == top then tops[#tops + 1] = n end
				else
					waiting = waiting + 1
				end
			end
			local closed = now > round.ends + LEEWAY or waiting == 0
			out.called, out.open, out.left, out.top = round.names, not closed, math.max(0, round.ends - now), top
			if closed and copies ~= 0 then
				if #tops == 1 then out.winner, out.said = tops[1], Said(tops[1], raw[tops[1]]) elseif #tops > 1 then out.tie = tops end
				out.none = top == nil
			end
			for _, n in ipairs(round.names) do
				local row = { history = history[n] }
				local v = first[n]
				if s.given[n] then
					row.text = history[n] and ("Given it (rolled %s)"):format(history[n]) or "Given it"
				elseif s.passed[n] and s.passed[n] <= k then
					row.text = "Passed"
				elseif not v then
					row.text, row.waiting = closed and "Did not roll" or "Has not rolled yet", not closed
				elseif out.winner == n then
					row.text, row.won = ("Rolled %s: wins"):format(history[n]), true
				elseif out.tie and v == top then
					row.text, row.tie = ("Rolled %s: tied, reroll"):format(history[n]), true
				else
					row.text = ("Rolled %s"):format(history[n])
				end
				out.rows[n] = row
			end
		else
			for n in pairs(round.called) do
				if not s.rounds[last].called[n] then
					out.rows[n] = { text = s.given[n] and "Given it" or history[n] and ("Rolled %s"):format(history[n]) or (s.passed[n] and "Passed" or "Did not roll"), history = history[n] }
				end
			end
		end
	end
	for name, n in pairs(s.extra) do
		out.wrong[#out.wrong + 1] = { name = name, why = ("Rolled %d more times; those are not counted"):format(n) }
	end
	return out
end

-- Kept through a reload or a disconnect, for a few hours
local function Owner()
	local guild = IsInGuild and IsInGuild() and GetGuildInfo and GetGuildInfo("player")
	return ns.Me() .. "\031" .. (type(guild) == "string" and not ns.IsSecret(guild) and guild or "")
end

function ns.SaveLoot()
	if not ns.db or not ns.IsOfficer(ns.Me()) then return end
	ns.db.loot = { at = ns.Now(), who = Owner(), drops = ns.drops, sessions = ns.rolls.sessions, active = ns.rolls.active }
end

function ns.LoadLoot()
	local saved = ns.db and ns.db.loot
	-- Another character's raid, or another guild's, is not this one's
	if type(saved) == "table" and type(saved.at) == "number" and ns.Now() - saved.at < KEEP_HOURS * 3600 and saved.who == Owner() then
		if type(saved.drops) == "table" then ns.drops = saved.drops end
		if type(saved.sessions) == "table" then ns.rolls.sessions, ns.rolls.active = saved.sessions, saved.active end
	end
end
ns.Listen("READY", ns.LoadLoot)

-- Drops learned before the fix above, as every guildmate's addon mends them the same way. The stamp is
-- left as it is, so nothing is sent again for it.
ns.Listen("READY", function()
	local g = ns.G()
	for _, entry in pairs(g and g.catalog or {}) do
		local fixed = ns.FixSource(entry.s)
		if fixed ~= entry.s then entry.s = fixed end
	end
end)

-- A client that is no longer an officer's keeps no drops or rolls, here or saved for this guild
ns.Listen("FORGET", function(g, role)
	if (role ~= 0 and role ~= 1) or type(g) ~= "table" then return end
	local saved = ns.db and ns.db.loot
	if type(saved) == "table" then
		local mine = false
		for name, other in pairs(ns.db.guilds or {}) do
			if other == g and type(saved.who) == "string" and saved.who:sub(-#name - 1) == "\031" .. name then mine = true end
		end
		if mine then ns.db.loot = nil end
	end
	if role == 0 and g == ns.G() then wipe(heard) end
	if g ~= ns.G() or (not ns.drops[1] and not next(ns.rolls.sessions) and ns.rolls.active == nil) then return end
	wipe(ns.drops)
	wipe(ns.rolls.sessions)
	ns.rolls.active = nil
	if ns.UI and ns.UI.Refresh then ns.UI.Refresh() end
end)

-- While a roll is open the page counts down and shows the end the moment it comes
if C_Timer and C_Timer.NewTicker then
	local wasOpen = false
	C_Timer.NewTicker(1, function()
		local item = ns.rolls.active
		local s = item and ns.rolls.sessions[item]
		local round = s and s.rounds[#s.rounds]
		local open = round ~= nil and ns.Now() <= round.ends + LEEWAY
		if (open or wasOpen) and ns.UI and ns.UI.Refresh and ns.IsOfficer(ns.Me()) then ns.UI.Refresh() end
		wasOpen = open
	end)
end

-- Wishlist drop notice

local toast

local function ShowToast(title, line)
	local UI = ns.UI
	if not toast then
		toast = CreateFrame("Button", nil, UIParent)
		toast:SetSize(360, 56)
		toast:SetPoint("TOP", 0, -140)
		toast:SetFrameStrata("DIALOG")
		UI.Box(toast, UI.C.card, UI.C.accent)
		toast.title = UI.Text(toast, "bold", UI.C.accent)
		toast.title:SetPoint("TOPLEFT", 14, -10)
		toast.line = UI.Text(toast, "body", UI.C.text)
		toast.line:SetPoint("TOPLEFT", 14, -30)
		toast.line:SetPoint("RIGHT", -14, 0)
		toast.line:SetWordWrap(false)
		toast:SetScript("OnClick", function(self)
			self:Hide()
			ns.UI.Open(ns.IsOfficer(ns.Me()) and "raid" or "wish")
		end)
	end
	toast.title:SetText(title)
	toast.line:SetText(line)
	toast:Show()
	PlaySound(SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959)
	ns.Debounce("toast", 12, function() toast:Hide() end)
end

ns.Listen("DROP", function(id)
	if not ns.db.ui.alert or not ns.UI or not ns.IsRaider(ns.Me()) then return end
	local system = Store.System()
	if system == "sr" then
		for _, c in ipairs(ns.Reserve.Wanters(id)) do
			if c.name == ns.Me() then
				return ShowToast("You reserved this", ns.ItemText(id) .. (c.plus > 0 and ("  |cfff2b35e+" .. c.plus .. "|r") or ""))
			end
		end
	end
	local mine = Store.UsesWishlists() and Store.Prio(ns.Me(), id)
	if mine then
		ShowToast("On your wishlist", ("%s  |cfff2b35enumber %d|r"):format(ns.ItemText(id), mine))
	elseif ns.IsOfficer(ns.Me()) then
		local wanters = Store.Wanters(id)
		if #wanters > 0 then
			ShowToast(("Wanted by %d"):format(#wanters), ("%s  first: %s"):format(ns.ItemText(id), wanters[1].name))
		end
	end
end)

-- Soft reserves
-- Under the soft reserve system each member reserves a few items. The reserves are the member's own
-- record, sent by their own addon as the gear sheet is, and go to the raiding ranks: as on the usual
-- soft reserve sites, everyone may see who reserved what. SR+ points are the officers' records, made by
-- the awarding officer's addon, so a member's addon cannot give itself any.
do
	local Share = ns.Share
	local Reserve = {}
	ns.Reserve = Reserve
	local MAX, MAX_POINTS = 4, 1000

	local function ItemId(v)
		v = tonumber(v)
		if not v or v ~= v or v < 1 or v > 2147483647 or v ~= math.floor(v) then return nil end
		return v
	end

	-- i: the items in the order reserved; s: when each was reserved, for what was won since
	Share.Define({
		key = "D", field = "reserves", signal = "RESERVES", owner = function(r) return r.id end, own = true, vouch = true, adopt = true, fits = Share.Mine,
		live = function(_, r) return not ns.rosterReady or ns.roster[r.id] ~= nil end,
		clean = function(_, r)
			if not Share.Member(r.id) or type(r.i) ~= "table" then return nil end
			local items, since, seen = {}, {}, {}
			local t = tonumber(r.t) or 0
			for k = 1, MAX do
				local id = ItemId(r.i[k])
				if not id then break end
				if not seen[id] then
					seen[id] = true
					items[#items + 1] = id
					local at = type(r.s) == "table" and tonumber(r.s[k]) or nil
					since[#items] = (at and at == at and at > 0) and math.min(math.floor(at), t) or t
				end
			end
			return { i = items, s = since }
		end,
	})

	-- SR+ points of one member on one item, under "Name/item". a: the award that set them, pv: the
	-- points before it, so undoing the award puts them back.
	Share.Define({
		key = "F", field = "plus", signal = "RESERVES", officer = true,
		live = function(_, r) return not ns.rosterReady or ns.roster[r.n] ~= nil end,
		clean = function(_, r, sender)
			if not Share.Named(r.by) or not Share.Said(r.by, sender) or not Share.Named(r.n) then return nil end
			local item, p = ItemId(r.i), tonumber(r.p)
			if not item or r.id ~= r.n .. "/" .. item or not p or p ~= p then return nil end
			local pv = tonumber(r.pv)
			return { by = Store.Name(r.by), n = Store.Name(r.n), i = item, p = math.max(0, math.min(MAX_POINTS, math.floor(p))),
				a = type(r.a) == "string" and #r.a <= 90 and r.a or nil, pv = pv and pv == pv and math.max(0, math.min(MAX_POINTS, math.floor(pv))) or nil }
		end,
	})

	local function Listed(name)
		return not ns.rosterReady or ns.roster[name] ~= nil
	end

	-- A member's reserves as their own addon said them, and whether that copy is only passed on
	function Reserve.Record(name)
		return Share.ShownOne("D", name)
	end

	-- Under the lock each addon keeps every member's reserves as they stood when the lock began, and goes
	-- by those: a record stamped later counts for nothing. Kept rather than judged by stamps alone, as a
	-- member's own addon stamps its record anew whenever a guildmate passes on a made-up copy, and a changed
	-- addon could stamp a new reserve as made before the lock. A timed lock that an officer's addon then
	-- sets is the same lock, so it keeps its first start.
	local LOCK_GAP = 86400
	local function Frozen(g)
		local since = Store.LockedSince()
		if not since or not ns.IsRaider(ns.Me()) then
			g.srFrozen = nil
			return nil, since
		end
		local f = g.srFrozen
		if type(f) ~= "table" or not (f.since == since or (f.since < since and since - f.since < LOCK_GAP)) then
			f = { since = since, r = {} }
			g.srFrozen = f
		end
		for name, r in pairs(g.reserves or {}) do
			if not f.r[name] and r.t <= f.since then f.r[name] = { i = r.i, s = r.s, t = r.t } end
		end
		return f.r, f.since
	end
	ns.Listen("RESERVES", function() local g = ns.G() if g then Frozen(g) end end)
	ns.Listen("SETTINGS", function() local g = ns.G() if g then Frozen(g) end end)
	-- A timed lock begins with no message: look for it
	ns.On("PLAYER_LOGIN", function()
		C_Timer.NewTicker(15, function() local g = ns.G() if g then Frozen(g) end end)
	end)

	local function Stamp(r, k)
		return r.s and r.s[k] or r.t
	end

	-- What counts of a member's reserves: the first ones up to the guild's number, and under the lock
	-- only those held from before it
	local function Counting(r, name)
		local g = ns.G()
		local n = Store.SoftRules()
		if not r or r.unsure or not g then return {} end
		local frozen, since = Frozen(g)
		if since then
			r = frozen and frozen[name]
			if not r then return {} end
		end
		local out = {}
		for k = 1, math.min(n, #r.i) do out[k] = { id = r.i[k], at = Stamp(r, k) } end
		return out
	end

	-- What a member reserved, with what stops each one counting: { id, at, used, over, after }
	function Reserve.Of(name)
		local r, out = Reserve.Record(name), {}
		if not r then return out end
		local n = Store.SoftRules()
		local g = ns.G()
		local frozen, since = Frozen(g)
		local held = frozen and frozen[name]
		for k, id in ipairs(r.i) do
			local at = Stamp(r, k)
			local got = Store.GotAt(name, id)
			-- Under the lock: changed after it, unless this very reserve was held from before
			local after
			if since and not r.unsure then
				after = true
				for j, kept in ipairs(held and held.i or {}) do
					if kept == id and j <= n then after = nil end
				end
			end
			out[k] = { id = id, at = at, used = got ~= nil and got >= at or nil, over = k > n or nil, after = after, unsure = r.unsure }
		end
		return out
	end

	function Reserve.Mine()
		local out = {}
		for k, entry in ipairs(Reserve.Of(ns.Me())) do out[k] = entry.id end
		return out
	end

	function Reserve.Points(name, item)
		local g = ns.G()
		local r = g and g.plus and g.plus[name .. "/" .. item]
		local twin = ns.TWIN and ns.TWIN[item]
		if (not r or r.p == 0) and twin then r = g and g.plus and g.plus[name .. "/" .. twin] end
		local _, plus, cap = Store.SoftRules()
		if not r or plus == 0 then return 0 end
		return cap > 0 and math.min(cap, r.p) or r.p
	end

	-- Who may roll for the item: the reservers in the raid, the most SR+ points first. One gets it;
	-- several roll, each with their points added.
	function Reserve.Wanters(item)
		local g, list = ns.G(), {}
		if not g then return list end
		local group, grouped = ns.Group()
		local twin = ns.TWIN and ns.TWIN[item]
		for name, r in pairs(g.reserves or {}) do
			if Listed(name) then
				for _, entry in ipairs(Counting(r, name)) do
					if entry.id == item or (twin and entry.id == twin) then
						local got = Store.GotAt(name, entry.id)
						if not (got and got >= entry.at) then
							local plus = Reserve.Points(name, entry.id)
							list[#list + 1] = { name = name, prio = plus > 0 and ("+" .. plus) or "SR", plus = plus, sr = true,
								got = Store.GotCount(name), here = (not grouped) or group[name] == true }
						end
						break
					end
				end
			end
		end
		table.sort(list, function(a, b)
			if a.here ~= b.here then return a.here end
			if a.plus ~= b.plus then return a.plus > b.plus end
			return a.name < b.name
		end)
		local here = 0
		for _, c in ipairs(list) do
			if c.here then here = here + 1 end
		end
		for _, c in ipairs(list) do
			if c.here then
				c.winner = here == 1 or nil
				c.tie = here > 1 or nil
			end
		end
		return list
	end

	-- Every member's reserves that the page may show: { name = { entries } }
	function Reserve.All()
		local out = {}
		for name in pairs(Share.Shown("D")) do
			if Listed(name) then
				local entries = Reserve.Of(name)
				if #entries > 0 then out[name] = entries end
			end
		end
		return out
	end

	function Reserve.CanEdit()
		local g = ns.G()
		if not g then return false, "You are not in a guild." end
		if Store.System() ~= "sr" then return false, "The guild does not use soft reserves." end
		if Store.Locked() then return false, "Reserves are locked by an officer." end
		return true
	end

	local function Save(items, since)
		local me = ns.Me()
		return Share.Put("D", me, { i = items, s = since }) ~= nil
	end

	function Reserve.Add(id)
		local ok, why = Reserve.CanEdit()
		if not ok then return false, why end
		id = ItemId(id)
		if not id then return false, "That is no item." end
		local n = Store.SoftRules()
		local r = Reserve.Record(ns.Me())
		local items, since = {}, {}
		for k, have in ipairs(r and r.i or {}) do
			if have == id or (ns.TWIN and ns.TWIN[id] == have) then return false, "You have reserved that already." end
			items[k], since[k] = have, r.s and r.s[k] or r.t
		end
		if #items >= n then return false, ("You can reserve %d item%s. Remove one first."):format(n, n == 1 and "" or "s") end
		items[#items + 1], since[#items + 1] = id, ns.Now()
		return Save(items, since)
	end

	function Reserve.Remove(id)
		local ok, why = Reserve.CanEdit()
		if not ok then return false, why end
		local r = Reserve.Record(ns.Me())
		if not r then return false end
		local items, since, found = {}, {}, false
		for k, have in ipairs(r.i) do
			if have == id then
				found = true
			else
				items[#items + 1], since[#items + 1] = have, r.s and r.s[k] or r.t
			end
		end
		return found and Save(items, since)
	end

	-- After an award of a reserved item: SR+ points for each reserver in the raid who did not get it,
	-- and none left for the one who did. Only the awarding officer's addon writes them.
	function Reserve.Awarded(item, to, awardId, wanters)
		local g, me = ns.G(), ns.Me()
		local _, plus, cap = Store.SoftRules()
		if not g or not ns.IsOfficer(me) or Store.System() ~= "sr" or plus == 0 then return end
		-- Only those truly in the raid: out of a group every reserver reads as here
		local group, grouped = ns.Group()
		if not grouped then return end
		for _, c in ipairs(wanters or {}) do
			if c.sr and group[c.name] then
				local id = c.name .. "/" .. item
				local have = g.plus and g.plus[id]
				local was = have and have.p or 0
				local p = c.name == to and 0 or (cap > 0 and math.min(cap, was + plus) or math.min(MAX_POINTS, was + plus))
				if p ~= was then Share.Put("F", id, { by = me, n = c.name, i = item, p = p, a = awardId, pv = was }) end
			end
		end
	end

	-- An award undone: the points it changed go back to what they were
	function Reserve.Undone(awardId)
		local g, me = ns.G(), ns.Me()
		if not g or not ns.IsOfficer(me) then return end
		for id, r in pairs(g.plus or {}) do
			if r.a == awardId and r.pv then Share.Put("F", id, { by = me, n = r.n, i = r.i, p = r.pv }) end
		end
	end

	-- Reserves that count now, for the pages that show a number
	function Reserve.Count(name)
		local n = 0
		for _, e in ipairs(Reserve.Of(name)) do
			if not (e.over or e.after or e.unsure) then n = n + 1 end
		end
		return n
	end

	-- A member's loot list under the guild's system, as a page shows it: label and count. nil under an
	-- open roll, where nobody keeps one.
	function ns.LootList(name)
		local system = Store.System()
		if system == "roll" then return nil end
		if system == "sr" then return "Reserves", Reserve.Count(name) end
		return "Wishlist", Store.Count(name)
	end

	-- An officer's own change to one member's points on one item
	function Reserve.SetPoints(name, item, p)
		local g, me = ns.G(), ns.Me()
		item, p = ItemId(item), tonumber(p)
		if not g or not ns.IsOfficer(me) or not item or not p or type(name) ~= "string" then return false end
		p = math.max(0, math.min(MAX_POINTS, math.floor(p)))
		local id = name .. "/" .. item
		local have = g.plus and g.plus[id]
		if (have and have.p or 0) == p then return true end
		return Share.Put("F", id, { by = me, n = name, i = item, p = p }) ~= nil
	end
end

-- Loot in guild raids
-- Who received each epic in a guild raid. The game's "receives loot" line names whoever first got the
-- item: under Master Loot that is the master looter, who then assigns or trades it. The addon follows
-- the method the group is on, the roll winner, a master-loot assignment, and a later trade of a
-- soulbound drop, and marks a record uncertain when the real recipient is not yet known. Each raider's
-- addon that sees it writes it down, under one id for the same player, item and hour, so many seeing
-- it make one record. It counts from the guildmate who saw it, or an officer, and goes only to raiders.
do
	local Share = ns.Share
	local RaidLoot = {}
	ns.RaidLoot = RaidLoot
	local KEEP_DAYS, HOUR, TRADE_WINDOW = 60, 3600, 2 * 3600
	local pending, rolls, trade = {}, {}, nil

	Share.Define({
		key = "L", field = "raidLoot", signal = "AWARDS", owner = function(r) return r.by end, vouch = true,
		fits = function(r) return Share.Named(r.by) end,
		live = function(_, r) return (r.at or 0) > ns.Now() - KEEP_DAYS * 86400 end,
		clean = function(_, r)
			local item, at = tonumber(r.i), tonumber(r.at)
			if not Share.Named(r.by) or not Share.Named(r.to) or not item or item < 1 or item ~= math.floor(item) or not at then return nil end
			if r.id ~= ("%s/%d/%d"):format(r.to, item, math.floor(at / HOUR)) then return nil end
			local method = type(r.m) == "string" and r.m:match("^[%a]+$") and #r.m <= 16 and r.m or nil
			return { by = Store.Name(r.by), to = Store.Name(r.to), i = item, at = math.floor(at), s = Share.Text(r.s, 40),
				m = method, q = r.q == true or r.q == 1 or nil, f = Share.Named(r.f) and Store.Name(r.f) or nil }
		end,
	})

	-- "%s receives loot: %s." as a pattern that gives the name and the link
	local function Pattern(format)
		if type(format) ~= "string" or format == "" then return nil end
		-- order: which of the format's strings each capture is, as a language may put the item first
		local parts, order, pos, n = { "^" }, {}, 1, 0
		while true do
			local first, last, index, kind = format:find("%%(%d*)%$?([sd])", pos)
			if not first then break end
			parts[#parts + 1] = (format:sub(pos, first - 1):gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
			if kind == "s" then
				n = n + 1
				order[n] = tonumber(index) or n
				parts[#parts + 1] = "(.+)"
			else
				parts[#parts + 1] = "%d+"
			end
			pos = last + 1
		end
		if n == 0 then return nil end
		parts[#parts + 1] = (format:sub(pos):gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
		parts[#parts + 1] = "$"
		return table.concat(parts), order
	end

	local patterns
	local function Read(text)
		if not patterns then
			patterns = {}
			for _, def in ipairs({
				{ "LOOT_ITEM", false }, { "LOOT_ITEM_MULTIPLE", false },
				{ "LOOT_ITEM_SELF", true }, { "LOOT_ITEM_SELF_MULTIPLE", true },
				{ "LOOT_ITEM_PUSHED", false }, { "LOOT_ITEM_PUSHED_SELF", true },
			}) do
				local p, order = Pattern(_G[def[1]])
				if p then patterns[#patterns + 1] = { p, def[2], order } end
			end
		end
		for _, p in ipairs(patterns) do
			local got = { text:match(p[1]) }
			if got[1] then
				local by = {}
				for k, index in ipairs(p[3]) do by[index] = got[k] end
				if p[2] then return ns.Me(), by[1] end
				return by[1], by[2]
			end
		end
	end

	-- Winner of a group roll. Forever writes "|HlootHistory:1|h[Loot]|h: Name won: [Item]".
	local wonPatterns
	local function ReadWon(text)
		if not wonPatterns then
			wonPatterns = {}
			for _, def in ipairs({
				{ "LOOT_ROLL_YOU_WON", true }, { "LOOT_ROLL_YOU_WON_NO_SPAM_NEED", true },
				{ "LOOT_ROLL_YOU_WON_NO_SPAM_GREED", true }, { "LOOT_ROLL_WON", false },
				{ "LOOT_ROLL_WON_NO_SPAM_NEED", false }, { "LOOT_ROLL_WON_NO_SPAM_GREED", false },
			}) do
				local p, order = Pattern(_G[def[1]])
				if p then wonPatterns[#wonPatterns + 1] = { p, def[2], order } end
			end
		end
		for _, p in ipairs(wonPatterns) do
			local got = { text:match(p[1]) }
			if got[1] then
				local by = {}
				for k, index in ipairs(p[3]) do by[index] = got[k] end
				if p[2] then return ns.Me(), by[1] end
				return by[1], by[2]
			end
		end
		-- Older clients, and the tests, write the winner with no loot-history link
		local link = text:match("(|c[^|]*|Hitem:.-|h.-|h)") or text:match("(|Hitem:.-|h.-|h)")
		if text:match("^You won:") and link then return ns.Me(), link end
		local winner = text:match("^([^|]+) won:")
		if winner and link then return winner, link end
	end

	local METHOD = {
		[0] = "freeforall", [1] = "roundrobin", [2] = "master", [3] = "group", [4] = "needbeforegreed", [5] = "personal",
		freeforall = "freeforall", roundrobin = "roundrobin", master = "master", group = "group",
		needbeforegreed = "needbeforegreed", personal = "personal", personalloot = "personal",
	}
	local function LootState()
		local method, party, raid
		if C_PartyInfo and C_PartyInfo.GetLootMethod then
			local ok, m, p, r = pcall(C_PartyInfo.GetLootMethod)
			if ok then method, party, raid = m, p, r end
		end
		if method == nil and type(GetLootMethod) == "function" then
			local ok, m, p, r = pcall(GetLootMethod)
			if ok then method, party, raid = m, p, r end
		end
		method = METHOD[method] or METHOD[tonumber(method)] or nil
		local master
		if method == "master" then
			-- GetLootMethod's raid id is the raidX unit. UnitName gives first name and surname, which is
			-- the name the loot line uses. GetRaidRosterInfo is only a fallback.
			if party == 0 or (raid and type(UnitIsUnit) == "function" and UnitIsUnit("raid" .. raid, "player")) then
				master = ns.Me()
			elseif raid then
				master = UnitFull("raid" .. raid)
				master = master and ns.Short(master)
			elseif type(party) == "number" and party > 0 then
				master = UnitFull("party" .. party)
				master = master and ns.Short(master)
			end
			if not master and raid and type(GetRaidRosterInfo) == "function" then
				local ok, name = pcall(GetRaidRosterInfo, raid)
				if ok and type(name) == "string" and not ns.IsSecret(name) then master = ns.Short(name) end
			end
		end
		local threshold = 2
		if type(GetLootThreshold) == "function" then
			local ok, t = pcall(GetLootThreshold)
			if ok and type(t) == "number" and not ns.IsSecret(t) then threshold = t end
		end
		return method, master, threshold
	end

	local function SourceOf(item)
		local entry = ns.G() and ns.G().catalog[item]
		return entry and entry.s or (Place())
	end

	-- What a raider's addon saw: the same player and item within the hour is the record already made
	function RaidLoot.Saw(to, item, source, method, uncertain, from)
		local g = ns.G()
		if not g or not ns.IsRaider(ns.Me()) or type(to) ~= "string" or not item then return nil end
		local now = ns.Now()
		for id, r in pairs(Share.Shown("L")) do
			if r.to == to and r.i == item and math.abs((r.at or 0) - now) < HOUR then
				if uncertain ~= true and r.q then
					Share.Put("L", id, { by = ns.Me(), to = to, i = item, at = r.at, s = source or r.s, m = method or r.m, f = from or r.f })
				end
				return id
			end
		end
		local id = ("%s/%d/%d"):format(to, item, math.floor(now / HOUR))
		return Share.Put("L", id, { by = ns.Me(), to = to, i = item, at = now, s = source, m = method, q = uncertain or nil, f = from }) and id or nil
	end

	local function Held(item)
		for i = #pending, 1, -1 do
			if pending[i].item == item then return pending[i], i end
		end
	end

	local function Record(to, item, method, uncertain, source, from)
		return RaidLoot.Saw(to, item, source or SourceOf(item), method, uncertain, from)
	end

	local function KeepPending()
		if ns.db then ns.db.raidPending = pending end
	end

	-- Master loot still in the master looter's hands after the trade window: write it down as uncertain
	function RaidLoot.Settle(now)
		now = now or ns.Now()
		local changed = false
		for i = #pending, 1, -1 do
			local p = pending[i]
			if now - (p.at or 0) >= TRADE_WINDOW then
				Record(p.ml, p.item, "master", true, p.s)
				table.remove(pending, i)
				changed = true
			end
		end
		if changed then KeepPending() end
	end

	local function TakePending(item, to, method)
		local p, i = Held(item)
		if not p then return false end
		table.remove(pending, i)
		KeepPending()
		Record(to, item, method or "master", false, p.s, method == "trade" and p.ml or nil)
		return true
	end

	local function OnReceive(who, link)
		local id = link and ns.ItemID(link)
		if not who or not id or (Quality(id, link) or 0) < MIN_QUALITY then return end
		who = ns.Short(who)
		RaidLoot.Settle()
		local method, master, threshold = LootState()
		local quality = Quality(id, link) or 0
		-- Under master loot the master looter first takes every item at or above the threshold. That
		-- pickup is not the award: wait for the assignment, the trade, or the end of the trade window.
		if method == "master" and master and who == master and quality >= threshold then
			pending[#pending + 1] = { item = id, ml = master, at = ns.Now(), s = SourceOf(id) }
			KeepPending()
			return
		end
		if Held(id) and who ~= (Held(id) and Held(id).ml) then
			TakePending(id, who, method == "master" and "master" or method)
			return
		end
		-- A roll that already named a winner, and this line names someone else: keep the roll, mark unsure
		local roll = rolls[id]
		if roll and roll.winner and roll.winner ~= who then
			Record(roll.winner, id, method or "group", true)
			rolls[id] = nil
			return
		end
		Record(who, id, method, false)
		rolls[id] = nil
	end

	ns.On("START_LOOT_ROLL", function(rollID)
		local ok, link = pcall(GetLootRollItemLink, rollID)
		if not ok or type(link) ~= "string" or ns.IsSecret(link) then return end
		local id = ns.ItemID(link)
		if id then rolls[id] = rolls[id] or { at = ns.Now() } end
	end)

	ns.On("LOOT_ITEM_ROLL_WON", function(link)
		if type(link) ~= "string" or ns.IsSecret(link) then return end
		local id = ns.ItemID(link)
		if id then
			rolls[id] = rolls[id] or { at = ns.Now() }
			rolls[id].winner = ns.Me()
		end
	end)

	ns.On("CHAT_MSG_LOOT", function(text)
		if ns.IsSecret(text) or type(text) ~= "string" or not InRaidInstance() then return end
		if not ns.GuildRaid() then return end
		local who, link = Read(text)
		if who and link then OnReceive(who, link) return end
		-- Forever's winner lines start with a loot-history link, not with the name
		local winner, link = ReadWon(text)
		if winner and link then
			local id = ns.ItemID(link)
			if id and not winner:find("|", 1, true) then
				rolls[id] = rolls[id] or { at = ns.Now() }
				rolls[id].winner = ns.Short(winner)
			end
		end
	end)

	-- Soulbound raid drops can be traded for two hours to players who were at the kill
	local function TradeLinks(mine)
		local out = {}
		local read = mine and GetTradePlayerItemLink or GetTradeTargetItemLink
		if type(read) ~= "function" then return out end
		for slot = 1, 6 do
			local ok, link = pcall(read, slot)
			if ok and type(link) == "string" and not ns.IsSecret(link) then
				local id = ns.ItemID(link)
				if id and (Quality(id, link) or 0) >= MIN_QUALITY then out[#out + 1] = id end
			end
		end
		return out
	end

	ns.On("TRADE_SHOW", function()
		local name = UnitFull("NPC") or (UnitName and select(1, UnitName("NPC")))
		trade = { partner = name and ns.Short(name), mine = {}, theirs = {}, accepted = false }
	end)
	ns.On("TRADE_PLAYER_ITEM_CHANGED", function()
		if trade then trade.mine = TradeLinks(true) end
	end)
	ns.On("TRADE_TARGET_ITEM_CHANGED", function()
		if trade then trade.theirs = TradeLinks(false) end
	end)
	ns.On("TRADE_ACCEPT_UPDATE", function(playerAccepted, targetAccepted)
		if not trade then return end
		trade.mine, trade.theirs = TradeLinks(true), TradeLinks(false)
		trade.accepted = (playerAccepted == 1 or playerAccepted == true) and (targetAccepted == 1 or targetAccepted == true)
	end)
	ns.On("TRADE_CLOSED", function()
		local t = trade
		trade = nil
		if not t or not t.accepted or not t.partner or not InRaidInstance() or not ns.GuildRaid() then return end
		RaidLoot.Settle()
		local now = ns.Now()
		for _, item in ipairs(t.mine) do
			if TakePending(item, t.partner, "trade") then
				-- the master looter handed it on
			else
				for id, r in pairs(Share.Shown("L")) do
					if r.i == item and r.to == ns.Me() and now - (r.at or 0) <= TRADE_WINDOW then
						Record(t.partner, item, "trade", false, r.s, ns.Me())
						break
					end
				end
			end
		end
		for _, item in ipairs(t.theirs) do
			if TakePending(item, ns.Me(), "trade") then
			else
				for id, r in pairs(Share.Shown("L")) do
					if r.i == item and r.to == t.partner and now - (r.at or 0) <= TRADE_WINDOW then
						Record(ns.Me(), item, "trade", false, r.s, t.partner)
						break
					end
				end
			end
		end
	end)

	-- Newest first: { id, to, item, at, s, by, unsure, method }
	function RaidLoot.List()
		RaidLoot.Settle()
		local rows, latest = {}, {}
		for id, r in pairs(Share.Shown("L")) do
			if not r.x then
				rows[#rows + 1] = { id = id, to = r.to, item = r.i, at = r.at, s = r.s, by = r.by,
					unsure = r.unsure or r.q, method = r.m, q = r.q, from = r.f }
			end
		end
		table.sort(rows, function(a, b) return a.at > b.at end)
		-- A drop traded on, or an uncertain master-loot hold later settled, shows once as the last holder
		local out = {}
		for i, r in ipairs(rows) do
			local hide = false
			for j = 1, i - 1 do
				local newer = rows[j]
				if newer.item == r.item and math.abs(newer.at - r.at) <= TRADE_WINDOW
					and ((newer.method == "trade" and newer.from == r.to) or (r.q and not newer.q and newer.to ~= r.to)) then
					hide = true
					break
				end
			end
			if not hide then out[#out + 1] = r end
		end
		return out
	end

	function RaidLoot.Pending()
		return pending
	end

	ns.On("PLAYER_LOGIN", function()
		if ns.db and type(ns.db.raidPending) == "table" then
			pending = ns.db.raidPending
			RaidLoot.Settle()
		end
		if C_Timer and C_Timer.NewTicker then
			C_Timer.NewTicker(60, function() RaidLoot.Settle() end)
		end
	end)
end

-- Wishlist and reserve lines on item tooltips

local function AddLines(tooltip, id)
	if not id or not ns.G() or not ns.IsRaider(ns.Me()) then return end
	if Store.System() == "sr" then
		-- Reserves are open to every raider, as on the soft reserve sites
		local wanters = ns.Reserve.Wanters(id)
		if #wanters == 0 then return end
		tooltip:AddLine(" ")
		tooltip:AddLine("Leather Gear Solid soft reserves", 0.31, 0.82, 0.71)
		for i = 1, math.min(#wanters, 6) do
			local c = wanters[i]
			local r, g, b = ns.ClassColor(c.name)
			tooltip:AddDoubleLine(c.name, c.plus > 0 and ("reserved, +" .. c.plus) or "reserved", r, g, b, 0.95, 0.70, 0.37)
		end
		if #wanters > 6 then tooltip:AddLine(("and %d more"):format(#wanters - 6), 0.55, 0.60, 0.64) end
		tooltip:Show()
		return
	end
	if Store.System() == "roll" then return end
	-- Privacy: officers see every wanter; a member sees only their own entry
	local wanters = Store.Wanters(id)
	if not ns.IsOfficer(ns.Me()) then
		local mine = {}
		for _, c in ipairs(wanters) do if c.name == ns.Me() then mine[1] = c end end
		wanters = mine
	end
	if #wanters == 0 then return end
	tooltip:AddLine(" ")
	tooltip:AddLine("Leather Gear Solid wishlists", 0.31, 0.82, 0.71)
	for i = 1, math.min(#wanters, 6) do
		local c = wanters[i]
		local r, g, b = ns.ClassColor(c.name)
		tooltip:AddDoubleLine(c.name, "number " .. c.prio, r, g, b, 0.95, 0.70, 0.37)
	end
	if #wanters > 6 then tooltip:AddLine(("and %d more"):format(#wanters - 6), 0.55, 0.60, 0.64) end
	tooltip:Show()
end

ns.Listen("READY", function()
	if TooltipDataProcessor and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item then
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
			if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
			local id = data and data.id
			if id and not ns.IsSecret(id) then pcall(AddLines, tooltip, id) end
		end)
	else
		for _, tooltip in ipairs({ GameTooltip, ItemRefTooltip }) do
			tooltip:HookScript("OnTooltipSetItem", function(self)
				local _, link = self:GetItem()
				local id = link and ns.ItemID(link)
				if id then pcall(AddLines, self, id) end
			end)
		end
	end
end)
