local _, ns = ...

local Comm = ns.Comm
local Groups = {}
ns.Groups = Groups

-- The guild's own group finder. A member says what they are forming and which roles are missing; guildmates
-- answer with one click and the leader invites them. Nothing is kept: a group lives while its leader says so.

local REPEAT, EXPIRE, MAX_AGE = 120, 400, 2 * 3600
local ROLES = { Tank = "T", Healer = "H", DPS = "D" }
local LETTER = { T = "Tank", H = "Healer", D = "DPS" }
Groups.ROLES = { "Tank", "Healer", "DPS" }

local list, answers, noticed, noticedAt = {}, {}, {}, {}
-- A chat line for a guildmate's new group, and not another for that guildmate within the minute
local NOTICE_EVERY = 60
local mine

function Groups.MyRole()
	local role = ns.db and ns.db.ui.role
	if ROLES[role] then return role end
	role = ns.G() and ns.Store.TeamRoles()[ns.Me()]
	-- A group is formed of tanks, healers and damage: the raid team's off-tank is a tank here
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
	if not what or not ns.G() then return false end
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

-- Tell a leader you will come; they see it at once and can invite you
function Groups.Join(leader)
	if not list[leader] or leader == ns.Me() then return false end
	list[leader].asked = GetTime()
	Comm.Send({ k = "J", to = leader, r = ROLES[Groups.MyRole()] })
	ns.Fire("GROUPS")
	return true
end

-- Open groups, my own first, then the newest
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
	list[sender] = { what = what, need = need, role = LETTER[m.r] or "DPS", t = GetTime(), at = old and old.what == what and old.at or GetTime(), asked = old and old.asked }
	-- Said once per group, not at every repeat
	if noticed[sender] ~= what and ns.db and ns.db.ui.groupNotice ~= false and GetTime() - (noticedAt[sender] or -NOTICE_EVERY) >= NOTICE_EVERY then
		noticed[sender], noticedAt[sender] = what, GetTime()
		ns.Print(("%s is forming a group: %s. Needs: %s. Open Guild, Groups to answer."):format(sender, what, Groups.NeedText(need)))
	end
	ns.Fire("GROUPS")
end

ns.Store.handlers.J = function(_, m, sender)
	if not mine or m.to ~= ns.Me() then return end
	local first = answers[sender] == nil
	answers[sender] = { role = LETTER[m.r] or "DPS", t = GetTime() }
	if first then ns.Print(("%s wants to join your group as %s. Open Guild, Groups to invite."):format(sender, answers[sender].role)) end
	ns.Fire("GROUPS")
end

-- Someone who just logged in hears about an open group without waiting for the next repeat
ns.Listen("HELLO", function()
	if mine then ns.Debounce("groupHello", 3 + math.random() * 3, Announce) end
end)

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
	for leader, group in pairs(list) do
		local m = ns.roster[leader]
		-- Gone offline, by a guild list read after the leader last said the group stands: a list read before
		-- that is the older word, and would take away the group of whoever logged in since
		local away = ns.rosterReady and (not m or not m.online) and leader ~= ns.Me() and group.t < (ns.rosterAt or 0)
		if now - group.t > EXPIRE or away then
			list[leader], noticed[leader] = nil, nil
			changed = true
		end
	end
	if changed then ns.Fire("GROUPS") end
end)
