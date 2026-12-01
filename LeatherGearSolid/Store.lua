local _, ns = ...

local Store = {}
ns.Store = Store
local Comm = ns.Comm

local BATCH = 25
local heardWish, heardWishAt, heardAt = {}, {}, {}
local gotIndex

local function Touch(record)
	record.t = math.max(ns.Now(), (record.t or 0) + 1)
end

local function SameList(a, b)
	if #a ~= #b then return false end
	for i = 1, #a do
		if a[i] ~= b[i] then return false end
	end
	return true
end

-- Wishlists ----------------------------------------------------------------

function Store.List(name)
	local g = ns.G()
	local w = g and g.wish[name]
	return w and w.items or {}
end

local function Mine(g)
	local me = ns.Me()
	g.wish[me] = g.wish[me] or { t = 0, items = {} }
	return g.wish[me]
end

local function SendWish(g, name)
	local w = g.wish[name]
	if not w then return end
	heardWish[name], heardWishAt[name] = w.t, GetTime()
	Comm.Send({ k = "W", n = name, t = w.t, i = w.items })
end

local function Changed(g)
	local w = Mine(g)
	Touch(w)
	ns.Fire("WISH")
	ns.Debounce("wish", 2, function() SendWish(g, ns.Me()) end)
end

function Store.Locked()
	local g = ns.G()
	return g ~= nil and g.settings.lock == true
end

function Store.Add(id)
	local g = ns.G()
	if not g then return false, "You are not in a guild." end
	if g.settings.lock then return false, "Wishlists are locked by an officer." end
	local w = Mine(g)
	for _, have in ipairs(w.items) do
		if have == id then return false, "Already on your wishlist." end
	end
	if #w.items >= ns.MAX_WISH then return false, ("Your wishlist is full (%d items)."):format(ns.MAX_WISH) end
	w.items[#w.items + 1] = id
	Store.Learn(id, ns.seedSource[id] or "Added by hand")
	Changed(g)
	return true
end

function Store.Remove(id)
	local g = ns.G()
	if not g or g.settings.lock then return end
	local w = Mine(g)
	for i, have in ipairs(w.items) do
		if have == id then
			table.remove(w.items, i)
			Changed(g)
			return
		end
	end
end

function Store.Move(id, delta)
	local g = ns.G()
	if not g or g.settings.lock then return end
	local w = Mine(g)
	for i, have in ipairs(w.items) do
		local to = i + delta
		if have == id and to >= 1 and to <= #w.items then
			w.items[i], w.items[to] = w.items[to], w.items[i]
			Changed(g)
			return
		end
	end
end

-- Awards -------------------------------------------------------------------

local function BuildGot(g)
	gotIndex = { has = {}, count = {} }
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
	if not gotIndex then BuildGot(g) end
	return gotIndex.has[name .. "\031" .. item] == true
end

function Store.GotCount(name)
	local g = ns.G()
	if not g then return 0 end
	if not gotIndex then BuildGot(g) end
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
	for name in pairs(g.wish) do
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
		for j = i, math.min(i + BATCH - 1, #list) do batch[#batch + 1] = list[j] end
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

function Store.Learn(item, source)
	local g = ns.G()
	if not g or g.catalog[item] then return end
	g.catalog[item] = { t = ns.Now(), s = (source or ""):sub(1, 40) }
	newCatalog[#newCatalog + 1] = { i = item, t = g.catalog[item].t, s = g.catalog[item].s }
	ns.Debounce("catalog", 5, function()
		Comm.Send({ k = "C", r = newCatalog })
		newCatalog = {}
	end)
	ns.Fire("CATALOG")
end

local function SendSettings(g)
	local s = g.settings
	heardAt.S = GetTime()
	Comm.Send({ k = "S", t = s.t, by = s.by, lock = s.lock, rank = s.rank, manual = s.manual })
end

function Store.SetLock(lock)
	local g, me = ns.G(), ns.Me()
	if not g or not ns.IsOfficer(me) then return end
	g.settings.lock, g.settings.by = lock and true or false, me
	Touch(g.settings)
	SendSettings(g)
	ns.Fire("SETTINGS")
end

-- A number sets the officer ranks by hand; nil goes back to what the guild's own rank setup says
function Store.SetRank(rank)
	local g, me = ns.G(), ns.Me()
	if not g or not ns.IsGM(me) then return end
	g.settings.manual, g.settings.rank, g.settings.by = rank ~= nil or nil, rank or g.settings.rank, me
	Touch(g.settings)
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

local function SendRaid(g)
	if not g.raid then return end
	heardAt.R = GetTime()
	Comm.Send({ k = "R", t = g.raid.t, by = g.raid.by, n = g.raid.name, rows = g.raid.rows })
end

-- Several clicks in a row leave as one message
function Store.SetRaid(rows, name)
	local g, me = ns.G(), ns.Me()
	if not g or not ns.IsOfficer(me) then return false end
	g.raid = { t = g.raid and g.raid.t or 0, by = me, name = Trim(name, 40) or (g.raid and g.raid.name) or "Barrow Deeps", rows = CleanRows(rows) }
	Touch(g.raid)
	ns.Debounce("raid", 1.5, function() SendRaid(g) end)
	ns.Fire("RAID")
	return true
end

local function Edit(change)
	local g = ns.G()
	if not g or not ns.IsOfficer(ns.Me()) then return false end
	local rows = CleanRows(g.raid and g.raid.rows)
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
	local g = ns.G()
	if not Trim(name, 40) then return false end
	return Store.SetRaid(g and g.raid and g.raid.rows or {}, name)
end

local function RecruiterRows()
	local source = _G.LeatherGearSolidRecruiterDB or _G.ForeverRecruiterDB
	if type(source) ~= "table" or type(source.roster) ~= "table" then return nil end
	local rows = {}
	for i, row in ipairs(source.roster) do
		rows[i] = { r = row.role, c = row.classes, s = row.specs, p = row.player, pc = row.playerClass, pl = row.playerLevel }
	end
	return rows
end

function Store.HasRecruiter()
	return RecruiterRows() ~= nil
end

function Store.ImportRecruiter()
	local rows = RecruiterRows()
	return rows ~= nil and Store.SetRaid(rows)
end

-- Only when the guild has no team at all, and late enough that another officer's team has arrived first
local function SeedRaid()
	local g = ns.G()
	if g and not g.raid then Store.ImportRecruiter() end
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
	for name, list in pairs(g.wish) do w[name] = list.t end
	local an, at = Digest(g.awards)
	local cn, ct = Digest(g.catalog)
	local message = { k = "H", v = ns.VERSION, w = w, an = an, at = at, cn = cn, ct = ct, s = g.settings.t, r = g.raid and g.raid.t or 0 }
	for _, part in ipairs(Store.helloParts) do part(g, message) end
	Comm.Send(message)
end

-- Wait a random moment before answering, and stay quiet if a guildmate answered first
local function Offer(key, fn)
	local delay = 1.5 + math.random() * 4
	ns.After(delay, function()
		if heardAt[key] and GetTime() - heardAt[key] < delay then return end
		fn()
	end)
end

local function OfferWish(g, name)
	local w, asked = g.wish[name], GetTime()
	ns.After(1.5 + math.random() * 4, function()
		local answered = (heardWishAt[name] or -1) >= asked and (heardWish[name] or -1) >= w.t
		if g.wish[name] == w and not answered then SendWish(g, name) end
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
		if type(name) == "string" and type(t) == "number" and (not mine or mine.t < t) then want[#want + 1] = name end
	end
	for name, w in pairs(g.wish) do
		if w.t > 0 and (tonumber(theirs[name]) or 0) < w.t then OfferWish(g, name) end
	end
	local ask = { k = "Q" }
	if #want > 0 then ask.w = want end
	local needAwards, giveAwards = Compare(m.an, m.at, g.awards)
	ask.a = needAwards
	if giveAwards then Offer("A", function() SendAwards(Since(g.awards, giveAwards, AwardShape)) end) end
	local needCatalog, giveCatalog = Compare(m.cn, m.ct, g.catalog)
	ask.c = needCatalog
	if giveCatalog then
		Offer("C", function()
			local list = Since(g.catalog, giveCatalog, CatalogShape)
			for i = 1, #list, 40 do
				local batch = {}
				for j = i, math.min(i + 39, #list) do batch[#batch + 1] = list[j] end
				Comm.Send({ k = "C", r = batch })
			end
		end)
	end
	local s = tonumber(m.s) or 0
	if s > g.settings.t then ask.s = true elseif s < g.settings.t then Offer("S", function() SendSettings(g) end) end
	local r, mine = tonumber(m.r) or 0, g.raid and g.raid.t or 0
	if r > mine then ask.r = true elseif r < mine then Offer("R", function() SendRaid(g) end) end
	for _, handler in ipairs(Store.helloHandlers) do handler(g, m, ask) end
	if ask.w or ask.a or ask.c or ask.s or ask.r or ask.x then
		ns.After(0.5 + math.random() * 2, function()
			if ask.w then
				-- Drop what arrived while we waited
				local still = {}
				for _, name in ipairs(ask.w) do
					if not g.wish[name] or g.wish[name].t < theirs[name] then still[#still + 1] = name end
				end
				ask.w = #still > 0 and still or nil
			end
			if ask.w or ask.a or ask.c or ask.s or ask.r or ask.x then Comm.Send(ask) end
		end)
	end
	ns.Fire("PEERS")
	ns.Fire("HELLO", sender)
end

local function OnQuery(g, m)
	if type(m.w) == "table" then
		for _, name in pairs(m.w) do
			if type(name) == "string" and g.wish[name] then OfferWish(g, name) end
		end
	end
	if type(m.a) == "number" then Offer("A", function() SendAwards(Since(g.awards, m.a, AwardShape)) end) end
	if type(m.c) == "number" then Offer("C", function() Comm.Send({ k = "C", r = Since(g.catalog, m.c, CatalogShape) }) end) end
	if m.s then Offer("S", function() SendSettings(g) end) end
	if m.r then Offer("R", function() SendRaid(g) end) end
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

local function OnWish(g, m)
	local name, t = m.n, m.t
	if type(name) ~= "string" or type(t) ~= "number" or #name > 48 then return end
	if ns.rosterReady and not ns.roster[name] then return end
	heardWish[name], heardWishAt[name] = math.max(heardWish[name] or 0, t), GetTime()
	local items = CleanItems(m.i)
	local mine = g.wish[name]
	if name == ns.Me() and mine and mine.t > 0 then
		-- Someone passed on a copy of our own list. Ours is the truth, so answer a wrong copy with a newer stamp
		if t >= mine.t and not SameList(items, mine.items) then
			mine.t = t + 1
			SendWish(g, name)
		elseif t > mine.t then
			mine.t = t
		end
		return
	end
	if mine and mine.t >= t then return end
	-- A list changed after the lock waits; it comes through again once lists are open
	if g.settings.lock and mine and t > g.settings.t and not SameList(items, mine.items) then return end
	g.wish[name] = { t = t, items = items }
	ns.Fire("WISH")
end

local function OnAwards(g, m)
	if type(m.r) ~= "table" then return end
	heardAt.A = GetTime()
	local changed
	for _, r in pairs(m.r) do
		if type(r) == "table" and type(r.id) == "string" and type(r.t) == "number" and type(r.item) == "number"
			and type(r.to) == "string" and type(r.by) == "string" and ns.IsOfficer(r.by) then
			local have = g.awards[r.id]
			if not have or have.t < r.t then
				g.awards[r.id] = { id = r.id:sub(1, 80), t = r.t, at = tonumber(r.at) or r.t, item = r.item, to = r.to:sub(1, 48), by = r.by:sub(1, 48), p = tonumber(r.p) or 0, x = r.x == true or nil }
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
	heardAt.C = GetTime()
	local n, changed = Digest(g.catalog), false
	for _, r in pairs(m.r) do
		if type(r) == "table" and type(r.i) == "number" and type(r.t) == "number" and not g.catalog[r.i] and n < 800 then
			g.catalog[r.i] = { t = r.t, s = type(r.s) == "string" and r.s:sub(1, 40) or "" }
			n, changed = n + 1, true
		end
	end
	if changed then ns.Fire("CATALOG") end
end

local function OnSettings(g, m)
	heardAt.S = GetTime()
	if type(m.t) ~= "number" or type(m.by) ~= "string" or m.t <= g.settings.t then return end
	local rank, manual = tonumber(m.rank) or g.settings.rank or 1, m.manual == true or nil
	-- Officers may lock and unlock; only the guild master may change who counts as an officer
	local ranksChanged = rank ~= g.settings.rank or manual ~= g.settings.manual
	if not ns.IsOfficer(m.by) or (ranksChanged and not ns.IsGM(m.by)) then return end
	g.settings = { t = m.t, by = m.by, lock = m.lock == true, rank = math.max(0, math.min(9, math.floor(rank))), manual = manual }
	ns.Fire("SETTINGS")
end

local function OnRaid(g, m)
	heardAt.R = GetTime()
	if type(m.t) ~= "number" or type(m.by) ~= "string" or m.t <= (g.raid and g.raid.t or 0) or not ns.IsOfficer(m.by) then return end
	g.raid = { t = m.t, by = m.by:sub(1, 48), name = type(m.n) == "string" and m.n:sub(1, 40) or "Raid", rows = CleanRows(m.rows) }
	ns.Fire("RAID")
end

local HANDLERS = { H = OnHello, Q = OnQuery, W = OnWish, A = OnAwards, C = OnCatalog, S = OnSettings, R = OnRaid }
Store.handlers, Store.Offer, Store.Compare, Store.Touch, Store.Trim, Store.heardAt = HANDLERS, Offer, Compare, Touch, Trim, heardAt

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
	ns.After(60, SeedRaid)
	C_Timer.NewTicker(900, Store.Hello)
end)
