local _, ns = ...

local Store = {}
ns.Store = Store
local Comm = ns.Comm

-- Short messages: one that has begun is sent whole, and an award made meanwhile waits for it
local BATCH, CATALOG_BATCH = 8, 12
local heardWish, heardWishAt = {}, {}

-- What went by on the guild channel: for each record its stamp and when. An answer leaves out what a guildmate
-- has said since the question and nothing else, so a short answer never silences a longer one.
local heard = {}
local function Heard(kind, id, t)
	local h = heard[kind]
	if not h then
		h = {}
		heard[kind] = h
	end
	local e = h[id]
	if not e then
		h[id] = { t = t, at = GetTime() }
	elseif t >= e.t then
		e.t, e.at = t, GetTime()
	end
end
local gotIndex

local function Touch(record)
	record.t = math.max(ns.Now(), (record.t or 0) + 1)
end

-- A stamp from far ahead could never be replaced again
local function Sane(t)
	return type(t) == "number" and t == t and t >= 0 and t < ns.Now() + 900
end

-- A wishlist counts while its owner is in the guild
local function Listed(name)
	return not ns.rosterReady or ns.roster[name] ~= nil
end

-- What an officer did is believed only when an officer hands it over. The game itself says who sent a message,
-- and that is the one thing a changed addon cannot make up: the name written inside a message can be anyone's.
function Store.Trusted(by, sender)
	return type(by) == "string" and sender ~= nil and ns.IsOfficer(sender)
end

local function SameList(a, b)
	if #a ~= #b then return false end
	for i = 1, #a do
		if a[i] ~= b[i] then return false end
	end
	return true
end

-- Wishlists ----------------------------------------------------------------

-- While the lists are locked, what counts is the copy an officer sealed when locking them: every list as it
-- stood at that moment, kept by the officers and handed out by them alone. What a member's own addon says
-- about a list after that changes nothing until the lists are open again.
local function Seal(g)
	g.seal = g.seal or { t = 0 }
	return g.seal
end

local function Sealed(g)
	local seal = Seal(g)
	return g.settings.lock and seal.on and seal.lists or nil
end

local function CopyItems(items)
	local out = {}
	for i, id in ipairs(items) do out[i] = id end
	return out
end

function Store.List(name)
	local g = ns.G()
	if not g then return {} end
	local sealed = Sealed(g)
	if sealed then return sealed[name] or {} end
	local w = g.wish[name]
	return w and w.items or {}
end

-- Every list that counts now, by name: the sealed ones while locked, else the members' own
function Store.Lists()
	local g, out = ns.G(), {}
	if not g then return out end
	local sealed = Sealed(g)
	if sealed then
		for name, items in pairs(sealed) do
			if Listed(name) then out[name] = items end
		end
	else
		for name, w in pairs(g.wish) do
			if Listed(name) then out[name] = w.items end
		end
	end
	return out
end

-- The wishlists of those in the guild now, by name
function Store.Wishers()
	local g, out = ns.G(), {}
	for name, w in pairs(g and g.wish or {}) do
		if Listed(name) then out[name] = w end
	end
	return out
end

local function SendWish(g, name)
	local w = g.wish[name]
	if not w then return end
	heardWish[name], heardWishAt[name] = w.t, GetTime()
	Comm.Send({ k = "W", n = name, t = w.t, i = w.items, by = w.by })
end

function Store.Locked()
	local g = ns.G()
	return g ~= nil and g.settings.lock == true
end

-- Whether the list of this member (ours when no name is given) may be changed here: our own while the lists
-- are open, any member's by an officer, lock or no lock
function Store.CanEdit(name)
	local g, me = ns.G(), ns.Me()
	name = name or me
	if not g then return false, "You are not in a guild." end
	if name == me then
		if g.settings.lock then return false, "Wishlists are locked by an officer." end
		return true
	end
	if not ns.IsOfficer(me) then return false, "Only officers can change another member's wishlist." end
	if not Listed(name) then return false, name .. " is not in the guild." end
	return true
end

local SendSeal

local function Changed(g, name)
	local me = ns.Me()
	local w = g.wish[name]
	Touch(w)
	-- Said with the list, so the owner's own addon takes an officer's change instead of putting its copy back
	w.by = name ~= me and me or nil
	-- An officer's change to a locked list is a change to the sealed copy, and is named as theirs
	local sealed = Sealed(g)
	if sealed then
		sealed[name] = #w.items > 0 and CopyItems(w.items) or nil
		g.seal.eby = me
		Touch(g.seal)
		ns.Debounce("seal", 2, function() SendSeal(g) end)
	end
	ns.Fire("WISH")
	ns.Debounce("wish" .. name, 2, function() SendWish(g, name) end)
end

-- The list an officer changes: under a lock it starts from the sealed copy, whatever the member's own says
local function Editable(g, name)
	g.wish[name] = g.wish[name] or { t = 0, items = {} }
	local w, sealed = g.wish[name], Sealed(g)
	if sealed and not SameList(w.items, sealed[name] or {}) then w.items = CopyItems(sealed[name] or {}) end
	return w
end

function Store.Add(id, name)
	local ok, why = Store.CanEdit(name)
	if not ok then return false, why end
	local g, mine = ns.G(), name == nil or name == ns.Me()
	name = name or ns.Me()
	local w = Editable(g, name)
	for _, have in ipairs(w.items) do
		if have == id then return false, mine and "Already on your wishlist." or "Already on that wishlist." end
	end
	if #w.items >= ns.MAX_WISH then return false, ("%s wishlist is full (%d items)."):format(mine and "Your" or "That", ns.MAX_WISH) end
	w.items[#w.items + 1] = id
	Store.Learn(id, ns.seedSource[id] or "Added by hand")
	Changed(g, name)
	return true
end

-- The list and where the item stands on it, when it may be changed
local function Find(id, name)
	if not Store.CanEdit(name) then return end
	local g = ns.G()
	name = name or ns.Me()
	local w = g.wish[name] and Editable(g, name)
	for i, have in ipairs(w and w.items or {}) do
		if have == id then return g, name, w, i end
	end
end

function Store.Remove(id, name)
	local g, who, w, i = Find(id, name)
	if not g then return end
	table.remove(w.items, i)
	Changed(g, who)
end

function Store.Move(id, delta, name)
	local g, who, w, i = Find(id, name)
	local to = g and i + delta
	if not g or to < 1 or to > #w.items then return end
	w.items[i], w.items[to] = w.items[to], w.items[i]
	Changed(g, who)
end

-- To a place of its own choosing, the others closing up behind it
function Store.Place(id, to, name)
	local g, who, w, i = Find(id, name)
	if not g then return end
	to = math.max(1, math.min(#w.items, math.floor(tonumber(to) or i)))
	if to == i then return end
	table.remove(w.items, i)
	table.insert(w.items, to, id)
	Changed(g, who)
end

-- Awards -------------------------------------------------------------------

local function BuildGot(g)
	gotIndex = { g = g, has = {}, count = {} }
	for _, a in pairs(g.awards) do
		if not a.x then
			gotIndex.has[a.to .. "\031" .. a.item] = true
			gotIndex.count[a.to] = (gotIndex.count[a.to] or 0) + 1
		end
	end
end

function Store.Got(name, item)
	local g = ns.G()
	if not g then return false end
	if not gotIndex or gotIndex.g ~= g then BuildGot(g) end
	return gotIndex.has[name .. "\031" .. item] == true
end

function Store.GotCount(name)
	local g = ns.G()
	if not g then return 0 end
	if not gotIndex or gotIndex.g ~= g then BuildGot(g) end
	return gotIndex.count[name] or 0
end

-- The place an item has among what the player still wants: getting your number 1 makes your number 2 the new 1
function Store.Prio(name, item)
	local position = 0
	for _, id in ipairs(Store.List(name)) do
		if not Store.Got(name, id) then
			position = position + 1
			if id == item then return position end
		end
	end
end

-- Everyone who still wants the item, best claim first: in the raid, lowest number, least loot so far
function Store.Wanters(item)
	local g = ns.G()
	local list = {}
	if not g then return list end
	local group, grouped = ns.Group()
	for name in pairs(Store.Lists()) do
		local prio = Store.Prio(name, item)
		if prio then
			list[#list + 1] = { name = name, prio = prio, got = Store.GotCount(name), here = (not grouped) or group[name] == true }
		end
	end
	table.sort(list, function(a, b)
		if a.here ~= b.here then return a.here end
		if a.prio ~= b.prio then return a.prio < b.prio end
		if a.got ~= b.got then return a.got < b.got end
		return a.name < b.name
	end)
	local first, second = list[1], list[2]
	if first and first.here then
		first.tie = second ~= nil and second.here and second.prio == first.prio and second.got == first.got
		first.winner = not first.tie
		for i = 2, #list do
			local c = list[i]
			c.tie = first.tie and c.here and c.prio == first.prio and c.got == first.got
		end
	end
	return list
end

local function SendAwards(list)
	for i = 1, #list, BATCH do
		local batch = {}
		for j = i, math.min(i + BATCH - 1, #list) do
			batch[#batch + 1] = list[j]
			Heard("A", list[j].id, list[j].t)
		end
		Comm.Send({ k = "A", r = batch })
	end
end

function Store.Award(item, to, prio)
	local g, me = ns.G(), ns.Me()
	if not g or not ns.IsOfficer(me) then return false, "Only officers can award loot." end
	local t = ns.Now()
	local record = { id = ("%d-%d-%s"):format(t, item, to), t = t, at = t, item = item, to = to, by = me, p = prio or 0 }
	g.awards[record.id] = record
	gotIndex = nil
	SendAwards({ record })
	ns.Fire("AWARDS")
	return true
end

function Store.Undo(id)
	local g, me = ns.G(), ns.Me()
	local record = g and g.awards[id]
	if not record or not ns.IsOfficer(me) then return end
	record.x, record.by = true, me
	Touch(record)
	gotIndex = nil
	SendAwards({ record })
	ns.Fire("AWARDS")
end

-- Catalog and settings -----------------------------------------------------

local newCatalog = {}

local function SendCatalog(list)
	for i = 1, #list, CATALOG_BATCH do
		local batch = {}
		for j = i, math.min(i + CATALOG_BATCH - 1, #list) do
			batch[#batch + 1] = list[j]
			Heard("C", list[j].i, list[j].t)
		end
		Comm.Send({ k = "C", r = batch }, 3)
	end
end

function Store.Learn(item, source)
	local g = ns.G()
	if not g or g.catalog[item] then return end
	g.catalog[item] = { t = ns.Now(), s = (source or ""):sub(1, 40) }
	newCatalog[#newCatalog + 1] = { i = item, t = g.catalog[item].t, s = g.catalog[item].s }
	ns.Debounce("catalog", 5, function()
		SendCatalog(newCatalog)
		newCatalog = {}
	end)
	ns.Fire("CATALOG")
end

-- The lock and the officer ranks each carry their own stamp, so an officer who locks the lists without having
-- heard of new ranks cannot undo them.
local function SettingsMessage(g)
	local s = g.settings
	Heard("S", "lock", s.t)
	if ns.IsOfficer(ns.Me()) then Heard("S", "rank", s.rt or 0) end
	-- The guild master answers for the ranks in person, whoever set them before
	local rby = ns.IsGM(ns.Me()) and ns.Me() or s.rby
	return { k = "S", t = s.t, by = s.by, lock = s.lock, rt = s.rt, rby = rby, rank = s.rank, manual = s.manual }
end

local function SendSettings(g)
	Comm.Send(SettingsMessage(g))
end

local function SealMessage(g)
	local seal = Seal(g)
	Heard("Z", "seal", seal.t)
	return { k = "Z", t = seal.t, by = seal.by, eby = seal.eby, on = seal.on, at = seal.at, l = seal.on and seal.lists or nil }
end

function SendSeal(g)
	if Seal(g).t > 0 then Comm.Send(SealMessage(g)) end
end

-- Locking seals every list as it stands; unlocking opens them. A lock set for a raid holds for the raid:
-- an officer in a raid group cannot open the lists.
function Store.SetLock(lock)
	local g, me = ns.G(), ns.Me()
	if not g or not ns.IsOfficer(me) then return false end
	lock = lock and true or false
	if not lock and g.settings.lock and IsInRaid and IsInRaid() then return false, "The wishlists stay locked while you are in a raid." end
	local seal = Seal(g)
	if lock then
		local lists = {}
		for name, w in pairs(g.wish) do
			if Listed(name) and #w.items > 0 then lists[name] = CopyItems(w.items) end
		end
		seal.on, seal.lists = true, lists
	else
		seal.on, seal.lists = false, nil
	end
	seal.by, seal.eby, seal.at = me, nil, ns.Now()
	Touch(seal)
	g.settings.lock, g.settings.by = lock, me
	Touch(g.settings)
	SendSettings(g)
	SendSeal(g)
	ns.Fire("SETTINGS")
	ns.Fire("WISH")
	return true
end

-- Who sealed the lists and when, and a short code of what was sealed: the same on every addon that holds the
-- same sealed lists, so a member and an officer can see they are looking at the same thing
function Store.SealInfo()
	local g = ns.G()
	local sealed = g and Sealed(g)
	if not sealed then return nil end
	local names = {}
	for name in pairs(sealed) do names[#names + 1] = name end
	table.sort(names)
	local a, b = 1, 0
	local function Feed(text)
		for i = 1, #text do
			a = (a + text:byte(i)) % 65521
			b = (b + a) % 65521
		end
	end
	Feed(tostring(g.seal.at))
	for _, name in ipairs(names) do Feed(name .. ":" .. table.concat(sealed[name], ",") .. ";") end
	return { by = g.seal.by, eby = g.seal.eby, at = g.seal.at, code = ("%04X-%04X"):format(a, b), lists = #names }
end

-- A number sets the officer ranks by hand; nil goes back to what the guild's own rank setup says
function Store.SetRank(rank)
	local g, me = ns.G(), ns.Me()
	if not g or not ns.IsGM(me) then return end
	local s = g.settings
	s.manual, s.rank, s.rby = rank ~= nil or nil, rank or s.rank, me
	s.rt = math.max(ns.Now(), (s.rt or 0) + 1)
	SendSettings(g)
	ns.Fire("SETTINGS")
end

-- Raid roster --------------------------------------------------------------
-- Officers set the raid team here; everyone in the guild sees it. The newest change wins.

local ROLES = { Tank = true, Healer = true, DPS = true }

local function Trim(text, limit)
	if type(text) ~= "string" then return nil end
	text = text:gsub("|", ""):match("^%s*(.-)%s*$"):sub(1, limit)
	return text ~= "" and text or nil
end

-- Rosters from the Recruiter keep a spec per wanted class; a row here has one spec
function Store.RowSpec(row)
	if type(row.sp) == "string" and row.sp ~= "" then return row.sp end
	local specs, classes = type(row.s) == "table" and row.s or {}, type(row.c) == "table" and row.c or {}
	local spec = (row.pc and specs[row.pc]) or (#classes == 1 and specs[classes[1]]) or nil
	return type(spec) == "string" and spec or nil
end

local function CleanRows(rows)
	local out = {}
	if type(rows) ~= "table" then return out end
	for i = 1, 40 do
		local row = rows[i]
		if type(row) ~= "table" then break end
		local classes, specs = {}, {}
		if type(row.c) == "table" then
			for j = 1, 9 do
				if type(row.c[j]) ~= "string" then break end
				classes[j] = row.c[j]:sub(1, 20)
			end
		end
		if type(row.s) == "table" then
			for class, spec in pairs(row.s) do
				if type(class) == "string" and type(spec) == "string" then specs[class:sub(1, 20)] = spec:sub(1, 16) end
			end
		end
		out[i] = {
			r = ROLES[row.r] and row.r or "DPS", c = classes, s = specs,
			p = Trim(row.p, 48), pc = Trim(row.pc, 20), sp = Trim(Store.RowSpec(row), 16),
			pl = type(row.pl) == "number" and row.pl or nil,
		}
	end
	return out
end

-- The guild raids in more than one size, so there is a team for each: ten, twenty, forty. One of them is the
-- main team. g.raid is always the main team, as a record of its own: guildmates on a version from before
-- there were teams know only that one, and whoever changes it there changes the main team here.
local MAX_TEAMS = 5
Store.MAX_TEAMS = MAX_TEAMS

local function SizeName(n)
	return (n <= 10 and 10 or n <= 20 and 20 or 40) .. " man"
end

local function CleanTeams(list)
	local out, seen = {}, {}
	if type(list) ~= "table" then return out end
	for i = 1, MAX_TEAMS do
		local team = list[i]
		if type(team) ~= "table" then break end
		local id = type(team.id) == "number" and team.id or i
		if not seen[id] then
			seen[id] = true
			local rows = CleanRows(team.rows)
			out[#out + 1] = { id = id, name = Trim(team.name, 16) or SizeName(#rows), raid = Trim(team.raid, 40) or "Raid", rows = rows }
		end
	end
	return out
end

local function Teams(g)
	if not g.teams then
		g.teams = { t = 0, by = "", main = 1, list = {} }
		if g.raid then g.teams.list[1] = { id = 1, name = SizeName(#g.raid.rows), raid = g.raid.name, rows = g.raid.rows } end
	end
	return g.teams
end

local function TeamOf(teams, id)
	for i, team in ipairs(teams.list) do
		if team.id == id then return team, i end
	end
end

local function MainTeam(teams)
	return TeamOf(teams, teams.main) or teams.list[1]
end

-- The main team and g.raid say the same; where they differ the newer stamp is right
local function Reconcile(g)
	local teams = Teams(g)
	local main = MainTeam(teams)
	if g.raid and g.raid.t > teams.t then
		if not main then
			main = { id = 1, name = SizeName(#g.raid.rows) }
			teams.list[1], teams.main = main, 1
		end
		main.rows, main.raid = g.raid.rows, g.raid.name
	elseif main then
		g.raid = { t = teams.t, by = teams.by, name = main.raid, rows = main.rows }
	end
end

function Store.Teams()
	local g = ns.G()
	if not g then return {}, nil end
	Reconcile(g)
	local teams = g.teams
	local main = MainTeam(teams)
	return teams.list, main and main.id, teams
end

-- The team the pages show and the officers change: the one picked, or the main one
function Store.Team(id)
	local g = ns.G()
	if not g then return nil end
	Reconcile(g)
	return TeamOf(g.teams, id or Store.view) or MainTeam(g.teams)
end

-- A forty is two twenties and four tens, a twenty two tens: places 1-10 are group 1, 11-20 group 2 and so on.
-- Store.part says which of them the Raid team page looks at; nil is the whole team.
function Store.Parts(team)
	local n, out = team and #team.rows or 0, {}
	if n > 20 then
		for h = 1, math.ceil(n / 20) do
			out[#out + 1] = { key = "h" .. h, first = (h - 1) * 20 + 1, last = math.min(n, h * 20), name = ("20 man (%d)"):format(h) }
		end
	end
	if n > 10 then
		for g = 1, math.ceil(n / 10) do
			out[#out + 1] = { key = "g" .. g, first = (g - 1) * 10 + 1, last = math.min(n, g * 10), name = ("10 man (%d)"):format(g) }
		end
	end
	return out
end

function Store.Part(team, key)
	if not key then return nil end
	for _, part in ipairs(Store.Parts(team)) do
		if part.key == key then return part end
	end
end

function Store.View(id, part)
	Store.view, Store.part = id, part
	ns.Fire("RAID")
end

-- The places of the team being looked at, or of the half or group of ten picked in it, and that view's name
function Store.ViewRows(team)
	local part = Store.Part(team, Store.part)
	if not team then return {}, "" end
	if not part then return team.rows, team.name end
	local rows = {}
	for i = part.first, part.last do rows[#rows + 1] = team.rows[i] end
	return rows, team.name .. "  >  " .. part.name
end

-- Everyone with a place in a team and their role: the main team's first, then any other's
function Store.TeamRoles()
	local list, main = Store.Teams()
	local roles = {}
	for _, team in ipairs(list) do
		for _, row in ipairs(team.rows) do
			if row.p and (not roles[row.p] or team.id == main) then roles[row.p] = row.r end
		end
	end
	return roles
end

local function RaidMessage(g)
	Heard("R", "raid", g.raid.t)
	return { k = "R", t = g.raid.t, by = g.raid.by, n = g.raid.name, rows = g.raid.rows }
end

local function TeamsMessage(g)
	local teams = g.teams
	Heard("T", "teams", teams.t)
	local list = {}
	for i, team in ipairs(teams.list) do list[i] = { id = team.id, n = team.name, r = team.raid, rows = team.rows } end
	return { k = "T", t = teams.t, by = teams.by, main = teams.main, list = list }
end

local function SendRaid(g)
	if g.raid then Comm.Send(RaidMessage(g)) end
	if g.teams and g.teams.t > 0 then Comm.Send(TeamsMessage(g)) end
end

-- Several clicks in a row leave as one message. The teams and the main team's own record carry one stamp.
local function Commit(g)
	local teams = g.teams
	teams.by = ns.Me()
	teams.t = math.max(teams.t, g.raid and g.raid.t or 0)
	Touch(teams)
	g.raid = nil
	Reconcile(g)
	ns.Debounce("raid", 1.5, function() SendRaid(g) end)
	ns.Fire("RAID")
end

-- Sets the rows, and the raid's name, of the team being looked at
function Store.SetRaid(rows, name)
	local g, me = ns.G(), ns.Me()
	if not g or not ns.IsOfficer(me) then return false end
	Reconcile(g)
	local teams = g.teams
	local team = TeamOf(teams, Store.view) or MainTeam(teams)
	rows = CleanRows(rows)
	if not team then
		team = { id = 1, name = SizeName(#rows), raid = "Barrow Deeps" }
		teams.list[1], teams.main = team, 1
	end
	team.rows, team.raid = rows, Trim(name, 40) or team.raid
	Commit(g)
	return true
end

-- Every team at once, as the Recruiter keeps them
function Store.SetTeams(list, main)
	local g = ns.G()
	if not g or not ns.IsOfficer(ns.Me()) then return false end
	Reconcile(g)
	local teams = g.teams
	list = CleanTeams(list)
	if #list == 0 then return false end
	teams.list = list
	teams.main = TeamOf(teams, main) and main or list[1].id
	if not TeamOf(teams, Store.view) then Store.view, Store.part = nil, nil end
	Commit(g)
	return true
end

function Store.TeamAdd(size)
	local g = ns.G()
	if not g or not ns.IsOfficer(ns.Me()) then return false end
	Reconcile(g)
	local teams = g.teams
	if #teams.list >= MAX_TEAMS then return false end
	local id, taken = 0, {}
	for _, team in ipairs(teams.list) do
		id = math.max(id, team.id)
		taken[team.name] = true
	end
	local base = SizeName(size)
	local name, n = base, 1
	while taken[name] do
		n = n + 1
		name = base .. " (" .. n .. ")"
	end
	local rows = {}
	for i = 1, size <= 10 and 10 or size <= 20 and 20 or 40 do rows[i] = { r = "DPS", c = {}, s = {} } end
	teams.list[#teams.list + 1] = { id = id + 1, name = name, raid = "Raid", rows = rows }
	Store.view, Store.part = id + 1, nil
	Commit(g)
	return id + 1
end

function Store.TeamRemove(id)
	local g = ns.G()
	if not g or not ns.IsOfficer(ns.Me()) then return false end
	Reconcile(g)
	local teams = g.teams
	local team, at = TeamOf(teams, id)
	if not team or #teams.list <= 1 then return false end
	table.remove(teams.list, at)
	if teams.main == id then teams.main = teams.list[1].id end
	if Store.view == id then Store.view, Store.part = nil, nil end
	Commit(g)
	return true
end

function Store.TeamName(id, name)
	local g = ns.G()
	name = Trim(name, 16)
	if not g or not name or not ns.IsOfficer(ns.Me()) then return false end
	Reconcile(g)
	local team = TeamOf(g.teams, id)
	if not team then return false end
	team.name = name
	Commit(g)
	return true
end

function Store.TeamMain(id)
	local g = ns.G()
	if not g or not ns.IsOfficer(ns.Me()) then return false end
	Reconcile(g)
	if not TeamOf(g.teams, id) then return false end
	g.teams.main = id
	Commit(g)
	return true
end

local function Edit(change)
	local g = ns.G()
	if not g or not ns.IsOfficer(ns.Me()) then return false end
	local team = Store.Team()
	local rows = CleanRows(team and team.rows)
	local result = change(rows)
	if result == false then return false end
	Store.SetRaid(rows)
	return result or true
end

-- A few typed letters are enough for a guild member; any other name is kept as typed
local function FindMember(text)
	text = Trim(text, 48)
	if not text then return nil end
	local lower, found, count = text:lower(), nil, 0
	for name in pairs(ns.roster) do
		local l = name:lower()
		if l == lower then return name end
		if l:sub(1, #lower) == lower then found, count = name, count + 1 end
	end
	return count == 1 and found or text
end

function Store.RaidPlayer(i, text)
	local name = FindMember(text)
	return Edit(function(rows)
		local row = rows[i]
		if not row then return false end
		for _, other in ipairs(rows) do
			if name and other.p == name then other.p, other.pc, other.pl = nil, nil, nil end
		end
		local m = name and ns.roster[name]
		row.p, row.pc, row.pl = name, m and m.class or nil, m and m.level or nil
	end)
end

function Store.RaidSpec(i, text)
	return Edit(function(rows)
		if not rows[i] then return false end
		rows[i].sp, rows[i].s = Trim(text, 16), {}
	end)
end

function Store.RaidRole(i, role)
	return Edit(function(rows)
		if not rows[i] or not ROLES[role] then return false end
		rows[i].r = role
	end)
end

function Store.RaidClass(i, class)
	return Edit(function(rows)
		local row = rows[i]
		if not row or type(class) ~= "string" then return false end
		for j, have in ipairs(row.c) do
			if have == class then
				table.remove(row.c, j)
				return
			end
		end
		row.c[#row.c + 1] = class
	end)
end

function Store.RaidMove(i, delta)
	return Edit(function(rows)
		local j = i and i + delta
		if not rows[i] or not rows[j] then return false end
		rows[i], rows[j] = rows[j], rows[i]
	end)
end

function Store.RaidAdd()
	return Edit(function(rows)
		if #rows >= 40 then return false end
		rows[#rows + 1] = { r = "DPS", c = {}, s = {} }
		return #rows
	end)
end

function Store.RaidRemove(i)
	return Edit(function(rows)
		if not rows[i] then return false end
		table.remove(rows, i)
	end)
end

function Store.RaidName(name)
	local team = Store.Team()
	if not Trim(name, 40) then return false end
	return Store.SetRaid(team and team.rows or {}, name)
end

local function RecruiterTeams()
	local source = _G.LeatherGearSolidRecruiterDB or _G.ForeverRecruiterDB
	if type(source) ~= "table" then return nil end
	local function Rows(roster)
		local rows = {}
		for i, row in ipairs(type(roster) == "table" and roster or {}) do
			rows[i] = { r = row.role, c = row.classes, s = row.specs, p = row.player, pc = row.playerClass, pl = row.playerLevel }
		end
		return rows
	end
	if type(source.teams) == "table" and #source.teams > 0 then
		local list = {}
		for i, team in ipairs(source.teams) do
			if type(team) == "table" then list[#list + 1] = { id = team.id, name = team.name, raid = team.raid, rows = Rows(team.roster) } end
		end
		return list, source.mainTeam
	end
	if type(source.roster) ~= "table" then return nil end
	return { { id = 1, name = SizeName(#source.roster), raid = source.raidName, rows = Rows(source.roster) } }, 1
end

function Store.HasRecruiter()
	return RecruiterTeams() ~= nil
end

-- The Recruiter's teams as one string, to see when they have changed. Levels are left out: they change by themselves
local function RecruiterMark()
	local list, main = RecruiterTeams()
	if not list then return nil end
	local parts = { tostring(main or "") }
	for _, team in ipairs(list) do
		parts[#parts + 1] = "#" .. tostring(team.id) .. "=" .. tostring(team.name or "") .. "=" .. tostring(team.raid or "")
		for _, row in ipairs(team.rows) do
			local specs = {}
			for class, spec in pairs(type(row.s) == "table" and row.s or {}) do specs[#specs + 1] = tostring(class) .. "=" .. tostring(spec) end
			table.sort(specs)
			local classes = {}
			for i, class in ipairs(type(row.c) == "table" and row.c or {}) do classes[i] = tostring(class) end
			parts[#parts + 1] = tostring(row.r) .. ":" .. table.concat(classes, "/") .. ":" .. table.concat(specs, ",") .. ":" .. tostring(row.p or "")
		end
	end
	return table.concat(parts, ";")
end

-- The Recruiter's teams come with their names, their raids and which one is the main team
function Store.ImportRecruiter()
	local list, main = RecruiterTeams()
	if not list or not Store.SetTeams(list, main) then return false end
	ns.G().recruiter = RecruiterMark()
	return true
end

-- An officer who keeps the teams in the Recruiter changes them there, and the guild's teams follow by themselves.
-- What is changed here stays until the Recruiter's teams next change.
local function FollowRecruiter()
	local g = ns.G()
	if not g or not ns.IsOfficer(ns.Me()) then return end
	local mark = RecruiterMark()
	if mark and mark ~= g.recruiter then Store.ImportRecruiter() end
end

-- Sync ---------------------------------------------------------------------
-- Everything travels on the guild's own addon channel, so only guildmates with the addon ever see it.
-- H says what we hold, Q asks for what we lack, W A C S carry the records. Newest record wins.

local function Digest(records)
	local n, newest = 0, 0
	for _, r in pairs(records) do
		n = n + 1
		if r.t > newest then newest = r.t end
	end
	return n, newest
end

-- Share.lua adds its own record kinds to the same hello, ask and answer
Store.helloParts, Store.helloHandlers, Store.queryHandlers = {}, {}, {}

function Store.Hello()
	local g = ns.G()
	if not g then return end
	local w = {}
	for name, list in pairs(Store.Wishers()) do w[name] = list.t end
	local an, at = Digest(g.awards)
	local cn, ct = Digest(g.catalog)
	local message = { k = "H", v = ns.VERSION, w = w, an = an, at = at, cn = cn, ct = ct, s = g.settings.t, sr = g.settings.rt or 0, r = g.raid and g.raid.t or 0, tm = Teams(g).t, sl = Seal(g).t }
	for _, part in ipairs(Store.helloParts) do part(g, message) end
	Comm.Send(message)
end

-- Wait a random moment before answering. The answer then leaves a few records at a time, each message put
-- together only when its turn to be sent has come, without what a guildmate has said since the question. Each
-- of us goes through the list in an order of our own, so several answering at once share the work.
local function Offer(kind, list, pack, size, line)
	local asked = GetTime()
	ns.After(1.5 + math.random() * 4, function()
		local rest, at = list(), 1
		for i = #rest, 2, -1 do
			local j = math.random(i)
			rest[i], rest[j] = rest[j], rest[i]
		end
		Comm.Send(function()
			local h, batch = heard[kind], {}
			while rest[at] and #batch < size do
				local r = rest[at]
				local id = r.id or r.i
				local e = h and h[id]
				if not (e and e.at >= asked and e.t >= r.t) then
					batch[#batch + 1] = r
					Heard(kind, id, r.t)
					h = heard[kind]
				end
				at = at + 1
			end
			return batch[1] and pack(batch) or nil
		end, line)
	end)
end

-- What an officer once did is believed from an officer only, once that officer has left or stepped down. A
-- member passing it on would be talking to nobody, and would keep the officers quiet.
local function Vouched(list)
	local me, out = ns.Me(), {}
	for _, r in ipairs(list) do
		if type(r.by) ~= "string" or Store.Trusted(r.by, me) then out[#out + 1] = r end
	end
	return out
end

local function OfferWish(g, name)
	local w, asked, done = g.wish[name], GetTime(), false
	ns.After(1.5 + math.random() * 4, function()
		Comm.Send(function()
			local answered = (heardWishAt[name] or -1) >= asked and (heardWish[name] or -1) >= w.t
			if done or answered or g.wish[name] ~= w then return nil end
			done = true
			heardWish[name], heardWishAt[name] = w.t, GetTime()
			return { k = "W", n = name, t = w.t, i = w.items, by = w.by }
		end, 2)
	end)
end

local function Since(records, since, shape)
	local list = {}
	for key, r in pairs(records) do
		if r.t > since then list[#list + 1] = shape(key, r) end
	end
	return list
end

local function CatalogShape(item, r) return { i = item, t = r.t, s = r.s } end
local function AwardShape(_, r) return r end

local function OfferAwards(g, since)
	Offer("A", function() return Vouched(Since(g.awards, since, AwardShape)) end, function(batch) return { k = "A", r = batch } end, BATCH, 2)
end

local function OfferCatalog(g, since)
	Offer("C", function() return Since(g.catalog, since, CatalogShape) end, function(batch) return { k = "C", r = batch } end, CATALOG_BATCH, 3)
end

-- The lock and who the officers are: both are only believed from an officer, so only an officer says them
local function OfferSettings(g)
	Offer("S", function()
		local s, parts = g.settings, {}
		if not ns.IsOfficer(ns.Me()) then return parts end
		if s.t > 0 then parts[#parts + 1] = { id = "lock", t = s.t } end
		if (s.rt or 0) > 0 then parts[#parts + 1] = { id = "rank", t = s.rt } end
		return parts
	end, function() return SettingsMessage(g) end, 2)
end

local function OfferSeal(g)
	Offer("Z", function()
		if Seal(g).t == 0 or not ns.IsOfficer(ns.Me()) then return {} end
		return { { id = "seal", t = g.seal.t } }
	end, function() return g.seal.t > 0 and SealMessage(g) end, 1)
end

local function OfferRaid(g)
	Offer("R", function()
		if not g.raid or not Store.Trusted(g.raid.by, ns.Me()) then return {} end
		return { { id = "raid", t = g.raid.t } }
	end, function() return g.raid and RaidMessage(g) end, 1)
end

local function OfferTeams(g)
	Offer("T", function()
		if g.teams.t == 0 or not Store.Trusted(g.teams.by, ns.Me()) then return {} end
		return { { id = "teams", t = g.teams.t } }
	end, function() return g.teams.t > 0 and TeamsMessage(g) end, 1)
end

local function Compare(theirN, theirT, records)
	local n, newest = Digest(records)
	theirN, theirT = tonumber(theirN) or 0, tonumber(theirT) or 0
	local ask, give
	if theirT > newest then ask = newest elseif theirN > n then ask = 0 end
	if newest > theirT then give = theirT elseif n > theirN then give = 0 end
	return ask, give
end

local function OnHello(g, m, sender)
	g.peers[sender] = { v = tostring(m.v or "?"):sub(1, 12), t = ns.Now() }
	local theirs = type(m.w) == "table" and m.w or {}
	local want = {}
	for name, t in pairs(theirs) do
		local mine = g.wish[name]
		if type(name) == "string" and type(t) == "number" and Listed(name) and (not mine or mine.t < t) then want[#want + 1] = name end
	end
	for name, w in pairs(Store.Wishers()) do
		if w.t > 0 and (tonumber(theirs[name]) or 0) < w.t then OfferWish(g, name) end
	end
	local ask = { k = "Q" }
	if #want > 0 then ask.w = want end
	local needAwards, giveAwards = Compare(m.an, m.at, g.awards)
	ask.a = needAwards
	if giveAwards then OfferAwards(g, giveAwards) end
	local needCatalog, giveCatalog = Compare(m.cn, m.ct, g.catalog)
	ask.c = needCatalog
	if giveCatalog then OfferCatalog(g, giveCatalog) end
	-- A guildmate on an older version says nothing about the ranks' stamp
	local lock, ranks, rt = tonumber(m.s) or 0, tonumber(m.sr), g.settings.rt or 0
	if lock > g.settings.t or (ranks and ranks > rt and ns.IsOfficer(sender)) then ask.s = true end
	if lock < g.settings.t or (ranks and ranks < rt and ns.IsOfficer(ns.Me())) then OfferSettings(g) end
	local r, mine = tonumber(m.r) or 0, g.raid and g.raid.t or 0
	if r > mine then ask.r = true elseif r < mine then OfferRaid(g) end
	-- A guildmate on a version from before there were teams says nothing about them
	local tm, teams = tonumber(m.tm), Teams(g)
	if tm and tm > teams.t then ask.tm = true elseif tm and tm < teams.t then OfferTeams(g) end
	-- A guildmate on a version from before the lists were sealed says nothing about the seal
	local sl = tonumber(m.sl)
	if sl and sl > Seal(g).t then ask.sl = true elseif sl and sl < Seal(g).t then OfferSeal(g) end
	for _, handler in ipairs(Store.helloHandlers) do handler(g, m, ask) end
	if ask.w or ask.a or ask.c or ask.s or ask.r or ask.tm or ask.sl or ask.x then
		ns.After(0.5 + math.random() * 2, function()
			if ask.w then
				-- Drop what arrived while we waited
				local still = {}
				for _, name in ipairs(ask.w) do
					if not g.wish[name] or g.wish[name].t < theirs[name] then still[#still + 1] = name end
				end
				ask.w = #still > 0 and still or nil
			end
			if ask.w or ask.a or ask.c or ask.s or ask.r or ask.tm or ask.sl or ask.x then Comm.Send(ask) end
		end)
	end
	ns.Fire("PEERS")
	ns.Fire("HELLO", sender)
end

local function OnQuery(g, m)
	if type(m.w) == "table" then
		for _, name in pairs(m.w) do
			if type(name) == "string" and g.wish[name] and Listed(name) then OfferWish(g, name) end
		end
	end
	if type(m.a) == "number" then OfferAwards(g, m.a) end
	if type(m.c) == "number" then OfferCatalog(g, m.c) end
	if m.s then OfferSettings(g) end
	if m.r then OfferRaid(g) end
	if m.tm then OfferTeams(g) end
	if m.sl then OfferSeal(g) end
	for _, handler in ipairs(Store.queryHandlers) do handler(g, m) end
end

local function CleanItems(list)
	local items, seen = {}, {}
	if type(list) ~= "table" then return items end
	for i = 1, ns.MAX_WISH do
		local id = list[i]
		if type(id) ~= "number" then break end
		id = math.floor(id)
		if id > 0 and not seen[id] then
			seen[id] = true
			items[#items + 1] = id
		end
	end
	return items
end

local function OnWish(g, m, sender)
	local name, t = m.n, m.t
	if type(name) ~= "string" or not Sane(t) or #name > 48 then return end
	if ns.rosterReady and not ns.roster[name] then return end
	heardWish[name], heardWishAt[name] = math.max(heardWish[name] or 0, t), GetTime()
	local items = CleanItems(m.i)
	local mine = g.wish[name]
	-- Set when an officer was the last to change the list
	local by = type(m.by) == "string" and m.by ~= name and Store.Trusted(m.by, sender) and m.by:sub(1, 48) or nil
	if name == ns.Me() and mine and mine.t > 0 then
		if by and t > mine.t then
			mine.t, mine.items, mine.by = t, items, by
			ns.Fire("WISH")
		-- Someone passed on a copy of our own list. Ours is the truth, so answer a wrong copy with a newer stamp
		elseif t >= mine.t and not SameList(items, mine.items) then
			mine.t = t + 1
			SendWish(g, name)
		elseif t > mine.t then
			mine.t = t
		end
		return
	end
	if mine and mine.t >= t then return end
	-- A list its owner changed after the lock waits; it comes through again once lists are open
	if g.settings.lock and not by and mine and t > g.settings.t and not SameList(items, mine.items) then return end
	g.wish[name] = { t = t, items = items, by = by }
	ns.Fire("WISH")
end

local function OnAwards(g, m, sender)
	if type(m.r) ~= "table" then return end
	local changed
	for _, r in pairs(m.r) do
		if type(r) == "table" and type(r.id) == "string" and Sane(r.t) and type(r.item) == "number"
			and type(r.to) == "string" and Store.Trusted(r.by, sender) then
			local id = r.id:sub(1, 80)
			local have = g.awards[id]
			Heard("A", id, r.t)
			if not have or have.t < r.t then
				g.awards[id] = { id = id, t = r.t, at = tonumber(r.at) or r.t, item = r.item, to = r.to:sub(1, 48), by = r.by:sub(1, 48), p = tonumber(r.p) or 0, x = r.x == true or nil }
				changed = true
			end
		end
	end
	if changed then
		gotIndex = nil
		ns.Fire("AWARDS")
	end
end

local function OnCatalog(g, m)
	if type(m.r) ~= "table" then return end
	local n, changed = Digest(g.catalog), false
	for _, r in pairs(m.r) do
		if type(r) == "table" and type(r.i) == "number" and Sane(r.t) then
			Heard("C", r.i, r.t)
			local have = g.catalog[r.i]
			if have then
				-- Two who learned the same drop on their own settle on one stamp, or they would ask each other forever
				if r.t > have.t then have.t = r.t end
			elseif n < 800 then
				g.catalog[r.i] = { t = r.t, s = type(r.s) == "string" and r.s:sub(1, 40) or "" }
				n, changed = n + 1, true
			end
		end
	end
	if changed then ns.Fire("CATALOG") end
end

local function OnSettings(g, m, sender)
	local s, changed = g.settings, false
	-- Who counts as an officer is the guild master's alone, and is believed from the guild master or from an
	-- officer passing it on: a member's word for it would let any member make everyone an officer. A message
	-- from before the ranks had their own stamp carries them under the one it has.
	local rt, rby = tonumber(m.rt), m.rby
	if rt == nil then rt, rby = m.t, m.by end
	if Sane(rt) and type(rby) == "string" and (ns.IsGM(sender) or (ns.IsGM(rby) and ns.IsOfficer(sender))) then
		Heard("S", "rank", rt)
		if rt > (s.rt or 0) then
			local rank = math.max(0, math.min(9, math.floor(tonumber(m.rank) or s.rank or 1)))
			s.rt, s.rby, s.rank, s.manual = rt, rby:sub(1, 48), rank, m.manual == true or nil
			changed = true
		end
	end
	-- Any officer may lock and unlock
	if Sane(m.t) and Store.Trusted(m.by, sender) then
		Heard("S", "lock", m.t)
		if m.t > s.t then
			s.t, s.by, s.lock = m.t, m.by:sub(1, 48), m.lock == true
			changed = true
		end
	end
	if changed then ns.Fire("SETTINGS") end
end

-- The sealed lists are an officer's word and are taken from an officer only
local function OnSeal(g, m, sender)
	if not Sane(m.t) or not Store.Trusted(m.by, sender) then return end
	Heard("Z", "seal", m.t)
	local seal = Seal(g)
	if m.t <= seal.t then return end
	local lists
	if m.on == true and type(m.l) == "table" then
		lists = {}
		for name, items in pairs(m.l) do
			if type(name) == "string" and #name <= 48 then
				local clean = CleanItems(items)
				if #clean > 0 then lists[name] = clean end
			end
		end
	end
	g.seal = { t = m.t, by = m.by:sub(1, 48), eby = type(m.eby) == "string" and m.eby:sub(1, 48) or nil, on = lists ~= nil, at = tonumber(m.at) or m.t, lists = lists }
	ns.Fire("WISH")
	ns.Fire("SETTINGS")
end

local function OnRaid(g, m, sender)
	if not Sane(m.t) or not Store.Trusted(m.by, sender) then return end
	Heard("R", "raid", m.t)
	if m.t <= (g.raid and g.raid.t or 0) then return end
	g.raid = { t = m.t, by = m.by:sub(1, 48), name = type(m.n) == "string" and m.n:sub(1, 40) or "Raid", rows = CleanRows(m.rows) }
	Reconcile(g)
	ns.Fire("RAID")
end

local function OnTeams(g, m, sender)
	if not Sane(m.t) or not Store.Trusted(m.by, sender) then return end
	Heard("T", "teams", m.t)
	local teams = Teams(g)
	if m.t <= teams.t then return end
	local list = {}
	for i, team in ipairs(type(m.list) == "table" and m.list or {}) do
		if type(team) == "table" then list[#list + 1] = { id = team.id, name = team.n, raid = team.r, rows = team.rows } end
	end
	list = CleanTeams(list)
	if #list == 0 then return end
	g.teams = { t = m.t, by = m.by:sub(1, 48), main = m.main, list = list }
	if not TeamOf(g.teams, g.teams.main) then g.teams.main = list[1].id end
	if not TeamOf(g.teams, Store.view) then Store.view = nil end
	Reconcile(g)
	ns.Fire("RAID")
end

local HANDLERS = { H = OnHello, Q = OnQuery, W = OnWish, A = OnAwards, C = OnCatalog, S = OnSettings, R = OnRaid, T = OnTeams, Z = OnSeal }
Store.handlers, Store.Offer, Store.Vouched, Store.Heard, Store.Compare, Store.Touch, Store.Trim = HANDLERS, Offer, Vouched, Heard, Compare, Touch, Trim

ns.Listen("MESSAGE", function(message, sender)
	local g = ns.G()
	local handler = HANDLERS[message.k]
	if not g or not handler then return end
	if ns.rosterReady and not ns.roster[sender] then return end
	if g.peers[sender] then g.peers[sender].t = ns.Now() end
	handler(g, message, sender)
end)

ns.On("PLAYER_ENTERING_WORLD", function()
	if Store.started then return end
	Store.started = true
	ns.After(12 + math.random() * 6, Store.Hello)
	C_Timer.NewTicker(4, FollowRecruiter)
	C_Timer.NewTicker(900, Store.Hello)
end)
