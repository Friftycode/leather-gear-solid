local _, ns = ...

-- The Groups page is gone (2026.12.11.46): the guild had no use for it. Groups still pass between
-- guildmates, so versions that show them keep working, but nothing here shows or prints them.

local Comm = ns.Comm
local Groups = {}
ns.Groups = Groups

-- Guild group finder: post a group and its missing roles, guildmates answer, the leader invites.
-- Nothing is saved: a group lives only while its leader keeps announcing it.

local REPEAT, EXPIRE, MAX_AGE = 120, 400, 2 * 3600
local ROLES = { Tank = "T", Healer = "H", DPS = "D" }
local LETTER = { T = "Tank", H = "Healer", D = "DPS" }
Groups.ROLES = { "Tank", "Healer", "DPS" }

local list, answers, noticed, noticedAt = {}, {}, {}, {}
-- At most one chat notice per guildmate per minute
local NOTICE_EVERY = 60
local mine

function Groups.MyRole()
	local role = ns.db and ns.db.ui.role
	if ROLES[role] then return role end
	role = ns.G() and ns.Store.TeamRoles()[ns.Me()]
	-- Groups only know Tank, Healer and DPS, so a raid off-tank counts as Tank
	if role == "Off-tank" then role = "Tank" end
	return ROLES[role] and role or "DPS"
end

function Groups.NeedText(need)
	local parts = {}
	for letter in (need or ""):gmatch("[THD]") do parts[#parts + 1] = LETTER[letter] end
	return #parts > 0 and table.concat(parts, ", ") or "Anyone"
end

local function Announce()
	if not mine then return end
	Comm.Send({ k = "F", w = mine.what, n = mine.need, r = ROLES[Groups.MyRole()] })
end

-- need: the roles still missing, as a set { Tank = true, ... }
function Groups.Post(what, need)
	what = ns.Share.Text(what, 40)
	if not ns.G() then return false, "You are not in a guild." end
	if not what then return false, "Say what you are forming first." end
	local letters = ""
	for _, role in ipairs(Groups.ROLES) do
		if need and need[role] then letters = letters .. ROLES[role] end
	end
	mine = { what = what, need = letters, at = GetTime(), sent = GetTime() }
	list[ns.Me()] = { what = what, need = letters, role = Groups.MyRole(), t = GetTime(), at = GetTime() }
	Announce()
	ns.Fire("GROUPS")
	return true
end

function Groups.Close()
	if not mine then return end
	mine, list[ns.Me()] = nil, nil
	wipe(answers)
	Comm.Send({ k = "F", x = true })
	ns.Fire("GROUPS")
end

function Groups.Mine()
	return mine
end

function Groups.RoleChanged()
	if not mine then return end
	local own = list[ns.Me()]
	if own then own.role = Groups.MyRole() end
	Announce()
	ns.Fire("GROUPS")
end

function Groups.Join(leader)
	if not list[leader] or leader == ns.Me() then return false end
	list[leader].asked = GetTime()
	Comm.Send({ k = "J", to = leader, r = ROLES[Groups.MyRole()] })
	ns.Fire("GROUPS")
	return true
end

function Groups.List()
	local out = {}
	for leader, group in pairs(list) do
		out[#out + 1] = { leader = leader, what = group.what, need = group.need, role = group.role, at = group.at, asked = group.asked, mine = leader == ns.Me() }
	end
	table.sort(out, function(a, b)
		if a.mine ~= b.mine then return a.mine end
		return a.at > b.at
	end)
	return out
end

function Groups.Answers()
	local out = {}
	for name, answer in pairs(answers) do out[#out + 1] = { name = name, role = answer.role, t = answer.t } end
	table.sort(out, function(a, b) return a.t < b.t end)
	return out
end

ns.Store.handlers.F = function(_, m, sender)
	if m.x then
		if list[sender] then
			list[sender] = nil
			ns.Fire("GROUPS")
		end
		return
	end
	local what = ns.Share.Text(m.w, 40)
	if not what then return end
	local need = type(m.n) == "string" and m.n:gsub("[^THD]", ""):sub(1, 3) or ""
	local old = list[sender]
	local same = old and old.what == what
	list[sender] = { what = what, need = need, role = LETTER[m.r] or "DPS", t = GetTime(), at = same and old.at or GetTime(), asked = same and old.asked or nil }
	ns.Fire("GROUPS")
end

ns.Store.handlers.J = function(_, m, sender)
	if not mine or m.to ~= ns.Me() then return end
	answers[sender] = { role = LETTER[m.r] or "DPS", t = GetTime() }
	ns.Fire("GROUPS")
end

-- Tell someone who just logged in without waiting for the next repeat
ns.Listen("HELLO", function()
	if mine then ns.Debounce("groupHello", 3 + math.random() * 3, Announce) end
end)

-- A leader who logged in again or reloaded no longer has the group: it was kept in memory only
ns.Listen("MESSAGE", function(m, sender)
	if type(m) == "table" and m.k == "H" and m.f and sender ~= ns.Me() and list[sender] then
		list[sender] = nil
		ns.Fire("GROUPS")
	end
end)

-- Who you group with: minutes in a party with each guildmate, kept by character, for About you.
-- Raids are left out, as everyone in one is grouped with everyone.
local MATES_KEEP, MATES_MIN = 100, 30
C_Timer.NewTicker(60, function()
	local g, me = ns.G(), ns.Me()
	if not g or not me or not (IsInGroup and IsInGroup()) or (IsInRaid and IsInRaid()) then return end
	local mine, here, n = nil, {}, 0
	for name in pairs(ns.Group()) do
		if name ~= me and ns.roster[name] then
			g.mates = g.mates or {}
			mine = mine or g.mates[me] or {}
			g.mates[me] = mine
			mine[name] = (mine[name] or 0) + 1
			here[name] = true
			n = n + 1
		end
	end
	if not mine then return end
	-- Those who left the guild go; when the list is full, the least time goes, never someone here
	-- now, so a new friend can catch up
	local names = {}
	for name in pairs(mine) do
		if ns.rosterReady and not ns.roster[name] then
			mine[name] = nil
		elseif not here[name] then
			names[#names + 1] = name
		end
	end
	if #names + n <= MATES_KEEP then return end
	table.sort(names, function(a, b)
		if mine[a] ~= mine[b] then return mine[a] > mine[b] end
		return a < b
	end)
	for i = math.max(0, MATES_KEEP - n) + 1, #names do mine[names[i]] = nil end
end)

-- Up to three guildmates you group with more than with anyone else, most first. None when nobody
-- stands out: three or more tied at the top say nothing.
function Groups.Mates(me)
	local g = ns.G()
	local mine = g and g.mates and g.mates[me] or {}
	local list = {}
	for name, minutes in pairs(mine) do
		if ns.roster[name] and minutes >= MATES_MIN then list[#list + 1] = { name = name, n = minutes } end
	end
	table.sort(list, function(a, b)
		if a.n ~= b.n then return a.n > b.n end
		return a.name < b.name
	end)
	for k = math.min(3, #list), 1, -1 do
		if not list[k + 1] or list[k].n > list[k + 1].n then
			local out = {}
			for i = 1, k do out[i] = list[i].name end
			return out
		end
	end
	return {}
end

C_Timer.NewTicker(30, function()
	local now, changed = GetTime(), false
	if mine then
		if now - mine.at > MAX_AGE then
			Groups.Close()
		elseif now - (mine.sent or 0) >= REPEAT then
			mine.sent = now
			local own = list[ns.Me()]
			if own then own.t = now end
			Announce()
		end
	end
	for name in pairs(answers) do
		local m = ns.roster[name]
		if ns.rosterReady and m and not m.online then
			answers[name] = nil
			changed = true
		end
	end
	for leader, group in pairs(list) do
		local m = ns.roster[leader]
		-- Offline only by a roster read after the leader's last announce; an older read would drop
		-- the group of a leader who logged in since
		local away = ns.rosterReady and (not m or not m.online) and leader ~= ns.Me() and group.t < (ns.rosterAt or 0)
		if now - group.t > EXPIRE or away then
			list[leader], noticed[leader] = nil, nil
			changed = true
		end
	end
	if changed then ns.Fire("GROUPS") end
end)
