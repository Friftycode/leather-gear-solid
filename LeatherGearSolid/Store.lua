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

-- A wishlist is its owner's alone until the lists are locked. Until then the guild is told only a hash of it:
-- enough to hold the owner to that list later, not enough to read it. Locking is an officer's: the hashes
-- as they stand are sealed, each member's addon then shows its list, and a list counts when it gives the
-- hash that was sealed. So nobody sees another's list before the lock, and nobody changes their own after it.
local function Seal(g)
	g.seal = g.seal or { t = 0 }
	return g.seal
end

-- Locked by an officer, or past the time an officer set for it
local function Closed(g)
	local at = g.settings.lockAt
	return g.settings.lock == true or (at ~= nil and ns.Now() >= at)
end

local function SealOn(g)
	return g.settings.lock == true and Seal(g).on == true
end

local function CopyItems(items)
	local out = {}
	for i, id in ipairs(items) do out[i] = id end
	return out
end

local SALT = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"
local function NewSalt()
	local out = {}
	for i = 1, 16 do
		local at = math.random(#SALT)
		out[i] = SALT:sub(at, at)
	end
	return table.concat(out)
end

local function HashOf(name, items, salt)
	return ns.Hash(name .. "\n" .. salt .. "\n" .. table.concat(items, ",")):sub(1, 32)
end
Store.HashOf = HashOf

-- Our own list gets a new hash with every change: the same list is never told the same way twice.
-- What a copy was checked to give is forgotten with it.
local checked = setmetatable({}, { __mode = "k" })
local function Rehash(w, name)
	checked[w] = nil
	w.salt = NewSalt()
	w.h = HashOf(name, w.items, w.salt)
	w.c = #w.items
end

-- A list under the seal: the one an officer wrote in by hand, or the one its owner showed that gives the
-- sealed hash. Checked once per copy.
local function Shown(g, name)
	local seal = g.seal
	if seal.l and seal.l[name] then return seal.l[name] end
	local h, w = seal.h and seal.h[name], g.wish[name]
	if not h or not w or not w.items or not w.salt then return nil end
	if checked[w] == nil then checked[w] = HashOf(name, w.items, w.salt) end
	return checked[w] == h and w.items or nil
end

function Store.List(name)
	local g = ns.G()
	if not g then return {} end
	if SealOn(g) then return Shown(g, name) or {} end
	local w = name == ns.Me() and g.wish[name]
	return w and w.items or {}
end

-- Every list that can be read now, by name: the sealed ones while locked, else only our own
function Store.Lists()
	local g, out = ns.G(), {}
	if not g then return out end
	if SealOn(g) then
		for _, names in ipairs({ g.seal.h or {}, g.seal.l or {} }) do
			for name in pairs(names) do
				if Listed(name) and not out[name] then out[name] = Shown(g, name) end
			end
		end
	else
		local me = ns.Me()
		if g.wish[me] then out[me] = g.wish[me].items end
	end
	return out
end

-- How many items a member has listed, which is all anyone may know of another's list before the lock
function Store.Count(name)
	local g = ns.G()
	if not g then return 0 end
	local w = g.wish[name]
	if SealOn(g) then
		local shown = Shown(g, name)
		if shown then return #shown end
		if name == ns.Me() and not (w and w.items) then return 0 end
		return g.seal.h and g.seal.h[name] and w and w.c or 0
	end
	-- Our own list is what this computer holds of it: a hash a guildmate passed us is no list to look at
	if name == ns.Me() then return w and w.items and #w.items or 0 end
	return w and (w.items and #w.items or w.c) or 0
end

-- The wishlists of those in the guild now, by name
function Store.Wishers()
	local g, out = ns.G(), {}
	for name, w in pairs(g and g.wish or {}) do
		if Listed(name) then out[name] = w end
	end
	return out
end

-- What is said about a list. Our own: the hash, and the list itself once that hash is sealed. Another's is
-- passed on as we hold it: the hash, or the list its owner showed under a lock.
local function WishMessage(g, name)
	local w = g.wish[name]
	if not w then return nil end
	local me = ns.Me()
	-- Our own list is said as its owner says it only where the list itself is held. On a computer it was not
	-- written on there is only what a guildmate passed us of it, and that is passed on like anyone else's.
	if name == me and w.items then
		if not w.h then Rehash(w, name) end
		if SealOn(g) and g.seal.h and g.seal.h[name] == w.h then
			return { k = "W", n = name, t = w.t, i = w.items, x = w.salt, h = w.h, by = w.by }
		end
		return { k = "W", n = name, t = w.t, h = w.h, c = #w.items, by = w.by }
	end
	if w.h and not (w.items and (SealOn(g) or w.by)) then return { k = "W", n = name, t = w.t, h = w.h, c = w.c or (w.items and #w.items) or 0 } end
	return { k = "W", n = name, t = w.t, i = w.items, x = w.salt, h = w.h, by = w.by }
end

local function SendWish(g, name)
	local message = WishMessage(g, name)
	if not message then return end
	heardWish[name], heardWishAt[name] = message.t, GetTime()
	Comm.Send(message)
end

function Store.Locked()
	local g = ns.G()
	return g ~= nil and Closed(g)
end

-- When the lists lock by themselves, if an officer set a time
function Store.LockAt()
	local g = ns.G()
	return g and not g.settings.lock and g.settings.lockAt or nil
end

-- Whether the list of this member (ours when no name is given) may be changed here: our own while the lists
-- are open, any member's by an officer, lock or no lock
function Store.CanEdit(name)
	local g, me = ns.G(), ns.Me()
	name = name or me
	if not g then return false, "You are not in a guild." end
	if name == me then
		if Closed(g) then return false, "Wishlists are locked by an officer." end
		return true
	end
	if not ns.IsOfficer(me) then return false, "Only officers can change another member's wishlist." end
	if not Listed(name) then return false, name .. " is not in the guild." end
	-- Before the lock nobody has the list to change
	if not SealOn(g) then return false, "A member's wishlist can be changed once the wishlists are locked." end
	return true
end

local SendSeal

local function Changed(g, name)
	local me = ns.Me()
	local w = g.wish[name]
	Touch(w)
	Rehash(w, name)
	-- Said with the list, so the owner's own addon takes an officer's change instead of putting its copy back
	w.by = name ~= me and me or nil
	-- An officer's change to a locked list is written into the seal, and is named as theirs
	if SealOn(g) then
		g.seal.l = g.seal.l or {}
		g.seal.l[name] = CopyItems(w.items)
		g.seal.eby = me
		Touch(g.seal)
		ns.Debounce("seal", 2, function() SendSeal(g) end)
	end
	ns.Fire("WISH")
	ns.Debounce("wish" .. name, 2, function() SendWish(g, name) end)
end

-- The list an officer changes under a lock starts from what the seal shows, whatever else is held
local function Editable(g, name)
	g.wish[name] = g.wish[name] or { t = 0, items = {} }
	local w = g.wish[name]
	if name ~= ns.Me() or SealOn(g) then
		local shown = SealOn(g) and Shown(g, name) or {}
		if not w.items or not SameList(w.items, shown) then
			g.wish[name] = { t = w.t, items = CopyItems(shown), by = w.by }
			w = g.wish[name]
		end
	elseif not w.items then
		-- Our own list on a computer that holds only its hash: what is added here begins a new list
		g.wish[name] = { t = w.t, items = {} }
		w = g.wish[name]
	end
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
	local held = g.wish[name]
	-- Nothing of our own list is held here to take from or to move
	if name == ns.Me() and not SealOn(g) and not (held and held.items) then return end
	local w = (held or SealOn(g)) and Editable(g, name)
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

-- An award is an officer's word. A member may pass on what it holds so the history reaches whoever logs in
-- while no officer is on, but a member's copy proves nothing: it is kept apart, shown as unconfirmed and
-- counted for nothing until an officer says the same. It never stands in for what an officer said.
local UNSURE_MAX, UNSURE_DAYS, UNSURE_ASKS = 400, 14, 5

local function Unsure(g)
	g.unsure = g.unsure or {}
	return g.unsure
end

-- What we tell and hand on: an officer its own, a member also what it was only passed
local function AwardsHeld(g)
	if ns.IsOfficer(ns.Me()) then return g.awards end
	local out = {}
	for id, a in pairs(Unsure(g)) do out[id] = a end
	for id, a in pairs(g.awards) do
		if not out[id] or out[id].t <= a.t then out[id] = a end
	end
	return out
end

local function TidyUnsure(g)
	local unsure, now, officer = Unsure(g), ns.Now(), ns.IsOfficer(ns.Me())
	for id, a in pairs(unsure) do
		local have = g.awards[id]
		if officer or (have and have.t >= a.t) or (a.got or 0) < now - UNSURE_DAYS * 86400 then unsure[id] = nil end
	end
end

function Store.Unconfirmed()
	local g = ns.G()
	return g and Unsure(g) or {}
end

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

local function SendAwards(list, line)
	for i = 1, #list, BATCH do
		local batch = {}
		for j = i, math.min(i + BATCH - 1, #list) do
			batch[#batch + 1] = list[j]
			Heard("A", list[j].id, list[j].t)
		end
		Comm.Send({ k = "A", r = batch }, line)
	end
end

function Store.Award(item, to, prio)
	local g, me = ns.G(), ns.Me()
	if not g or not ns.IsOfficer(me) then return false, "Only officers can award loot." end
	-- The award is known by the time, the item and the player: a name longer than a name is would make it
	-- longer than a guildmate's addon takes
	if type(item) ~= "number" or type(to) ~= "string" or to == "" or #to > 48 then return false, "That is no player to award it to." end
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
	return { k = "S", t = s.t, by = s.by, lock = s.lock, la = s.lockAt, rt = s.rt, rby = rby, rank = s.rank, manual = s.manual }
end

local function SendSettings(g)
	Comm.Send(SettingsMessage(g))
end

local function SealMessage(g)
	local seal = Seal(g)
	Heard("Z", "seal", seal.t)
	return { k = "Z", t = seal.t, by = seal.by, eby = seal.eby, on = seal.on, at = seal.at, h = seal.on and seal.h or nil, l = seal.on and seal.l or nil }
end

function SendSeal(g)
	if Seal(g).t > 0 then Comm.Send(SealMessage(g)) end
end

-- Our own list is shown once its hash is sealed, and told as a new hash when the lists are open again
local function Reveal(g)
	local me, seal = ns.Me(), Seal(g)
	local w = g.wish[me]
	if not w or not w.items then return end
	if SealOn(g) then
		if (seal.h and seal.h[me]) or (seal.l and seal.l[me]) then w.under = true end
		if not w.h or not seal.h or seal.h[me] ~= w.h or w.shown == seal.t then return end
		w.shown = seal.t
		Touch(w)
	elseif w.under or w.shown then
		w.under, w.shown = nil, nil
		Touch(w)
		Rehash(w, me)
	else
		return
	end
	ns.After(math.random() * 3, function() SendWish(g, me) end)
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
		local hashes, lists = {}, {}
		for name, w in pairs(g.wish) do
			if Listed(name) then
				if w.h and (w.c or (w.items and #w.items) or 0) > 0 then
					hashes[name] = w.h
				elseif w.items and #w.items > 0 then
					-- From an addon of before the hashes: held in the open, and sealed as it is held
					lists[name] = CopyItems(w.items)
				end
			end
		end
		seal.on, seal.h, seal.l = true, hashes, lists
	else
		seal.on, seal.h, seal.l = false, nil, nil
	end
	seal.by, seal.eby, seal.at = me, nil, ns.Now()
	Touch(seal)
	g.settings.lock, g.settings.by, g.settings.lockAt = lock, me, nil
	Touch(g.settings)
	SendSettings(g)
	SendSeal(g)
	Reveal(g)
	ns.Fire("SETTINGS")
	ns.Fire("WISH")
	return true
end

-- A time for the lists to lock by themselves; nil takes it away. The lock itself is an officer's addon's
-- doing: the first one that is online at that time, or after it.
function Store.SetLockAt(at)
	local g, me = ns.G(), ns.Me()
	if not g or not ns.IsOfficer(me) or g.settings.lock then return false end
	at = tonumber(at)
	if at and at <= ns.Now() then return false, "That time has passed." end
	g.settings.lockAt, g.settings.by = at and math.floor(at) or nil, me
	Touch(g.settings)
	SendSettings(g)
	ns.Fire("SETTINGS")
	return true
end

function Store.AutoLock()
	local g = ns.G()
	if not g or g.settings.lock or not g.settings.lockAt or ns.Now() < g.settings.lockAt or not ns.IsOfficer(ns.Me()) then return end
	-- Two officers online do not both seal: the second sees the first one's lock
	ns.After(math.random() * 6, function()
		if not g.settings.lock and g.settings.lockAt and ns.Now() >= g.settings.lockAt then Store.SetLock(true) end
	end)
end

-- Who sealed the lists and when, and a short code of what was sealed: the same on every addon that holds the
-- same seal, so a member and an officer can see they are looking at the same thing
function Store.SealInfo()
	local g = ns.G()
	if not g or not SealOn(g) then return nil end
	local seal, names, seen = g.seal, {}, {}
	for _, of in ipairs({ seal.h or {}, seal.l or {} }) do
		for name in pairs(of) do
			if not seen[name] then
				seen[name] = true
				names[#names + 1] = name
			end
		end
	end
	table.sort(names)
	local a, b = 1, 0
	local function Feed(text)
		for i = 1, #text do
			a = (a + text:byte(i)) % 65521
			b = (b + a) % 65521
		end
	end
	Feed(tostring(seal.at))
	for _, name in ipairs(names) do
		local list = seal.l and seal.l[name]
		Feed(name .. ":" .. (list and table.concat(list, ",") or seal.h[name]) .. ";")
	end
	return { by = seal.by, eby = seal.eby, at = seal.at, code = ("%04X-%04X"):format(a, b), lists = #names }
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

local ROLES = { Tank = true, ["Off-tank"] = true, Healer = true, DPS = true }

-- The first bytes of a text, never ending in half a letter: a letter outside the plain ones (an "å", an "é")
-- is two to four bytes, and one cut through shows as a broken sign on every addon it is sent to
local function Cut(text, limit)
	if #text <= limit then return text end
	text = text:sub(1, limit)
	local tail = text:match("[\192-\255][\128-\191]*$")
	if tail then
		local first = tail:byte(1)
		if #tail < (first >= 240 and 4 or first >= 224 and 3 or 2) then text = text:sub(1, #text - #tail) end
	end
	return text
end

local function Trim(text, limit)
	if type(text) ~= "string" then return nil end
	-- Cut where a word ended, the space after it goes too: whoever is sent the text trims it the same way,
	-- and both then hold the same text
	text = Cut(text:gsub("|", ""):match("^%s*(.-)%s*$"), limit):match("^(.-)%s*$")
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
			ld = row.ld == true and Trim(row.p, 48) ~= nil or nil,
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

-- The team being looked at: the one picked. Nobody having picked, a raider looks at the team their own place
-- is in, so nobody opens the addon on a team they are not in and takes it they have no place.
local function Viewed(teams)
	local picked, main = TeamOf(teams, Store.view), MainTeam(teams)
	if picked or Store.view ~= nil then return picked or main end
	local me, mine = ns.Me(), nil
	for _, team in ipairs(teams.list) do
		for _, row in ipairs(team.rows) do
			if row.p == me and (not mine or team == main) then mine = team end
		end
	end
	return mine or main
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

-- A forty looked at as two of the teams of twenty, picked by whoever looks: nothing is sent or changed by it
local FORTY = "40"
Store.FORTY = FORTY

function Store.FortyPicks()
	local ui = ns.db and ns.db.ui
	if not ui then return {} end
	if type(ui.forty) ~= "table" then ui.forty = {} end
	return ui.forty
end

local function Forty(g)
	local picks, a, b = Store.FortyPicks(), nil, nil
	for _, team in ipairs(g.teams.list) do
		if team.id == picks[1] then a = team elseif team.id == picks[2] then b = team end
	end
	if not a or not b or #a.rows ~= 20 or #b.rows ~= 20 then return nil end
	local rows = {}
	for i = 1, 20 do rows[i], rows[20 + i] = a.rows[i], b.rows[i] end
	return { id = FORTY, name = "40 man", raid = a.raid, rows = rows, halves = { a, b } }
end

-- When the teams change, whoever looks at a team or at a forty goes on looking at it while it is still there
local function KeepView(g)
	if Store.view == nil then return end
	local there
	if Store.view == FORTY then there = Forty(g) ~= nil else there = TeamOf(g.teams, Store.view) ~= nil end
	if not there then Store.view, Store.part = nil, nil end
end

-- A team of twenty in or out of the forty; two make it, and a third takes the place of the first
function Store.FortyPick(id)
	local picks = Store.FortyPicks()
	for i, have in ipairs(picks) do
		if have == id then
			table.remove(picks, i)
			if Store.view == FORTY then Store.view, Store.part = nil, nil end
			ns.Fire("RAID")
			return
		end
	end
	picks[#picks + 1] = id
	if #picks > 2 then table.remove(picks, 1) end
	local g = ns.G()
	if g and #picks == 2 then
		-- In the order the teams stand in
		local order = {}
		for i, team in ipairs(g.teams.list) do order[team.id] = i end
		table.sort(picks, function(a, b) return (order[a] or 99) < (order[b] or 99) end)
		if Forty(g) then return Store.View(FORTY) end
	end
	ns.Fire("RAID")
end

-- The forty itself picked: the two ticked teams, or the first two teams of twenty where two are not ticked
function Store.FortyView()
	local g = ns.G()
	if not g then return end
	if not Forty(g) then
		local picks = Store.FortyPicks()
		for i = #picks, 1, -1 do picks[i] = nil end
		for _, team in ipairs(g.teams.list) do
			if #team.rows == 20 and #picks < 2 then picks[#picks + 1] = team.id end
		end
		if not Forty(g) then return ns.Fire("RAID") end
	end
	Store.View(FORTY)
end

-- Every forty there can be: each two teams of twenty, named after the two
function Store.FortyPairs()
	local g, twenties, pairs_ = ns.G(), {}, {}
	if not g then return pairs_ end
	for _, team in ipairs(g.teams.list) do
		if #team.rows == 20 then twenties[#twenties + 1] = team end
	end
	for i = 1, #twenties do
		for j = i + 1, #twenties do
			local a, b = twenties[i], twenties[j]
			local head, tail = a.name:match("^(.-)%s*(%d+)$")
			local other = b.name:match("^" .. (head or "\0"):gsub("%p", "%%%0") .. "%s*(%d+)$")
			local both = (head and head ~= "" and other) and ("%s %s and %s"):format(head, tail, other) or ("%s and %s"):format(a.name, b.name)
			pairs_[#pairs_ + 1] = { a = a.id, b = b.id, name = both .. " (40 man)" }
		end
	end
	return pairs_
end

-- The name of the forty being looked at, as the team list has it
function Store.FortyName()
	local picks = Store.FortyPicks()
	for _, pair in ipairs(Store.FortyPairs()) do
		if pair.a == picks[1] and pair.b == picks[2] then return pair.name end
	end
	return "40 man"
end

function Store.FortySet(a, b)
	local picks = Store.FortyPicks()
	picks[1], picks[2], picks[3] = a, b, nil
	Store.FortyView()
end

-- The team the pages show and the officers change: the one picked, else the looker's own, else the main one
function Store.Team(id)
	local g = ns.G()
	if not g then return nil end
	Reconcile(g)
	if (id or Store.view) == FORTY then
		local forty = Forty(g)
		if forty then return forty end
		if id == FORTY then return nil end
	end
	if id then return TeamOf(g.teams, id) or MainTeam(g.teams) end
	return Viewed(g.teams)
end

-- A forty is two twenties and four tens, a twenty two tens: places 1-10 are group 1, 11-20 group 2 and so on.
-- Store.part says which of them the Raid team page looks at; nil is the whole team.
function Store.Parts(team)
	local n, out = team and #team.rows or 0, {}
	if n > 20 then
		for h = 1, math.ceil(n / 20) do
			local of = team.halves and team.halves[h]
			out[#out + 1] = { key = "h" .. h, first = (h - 1) * 20 + 1, last = math.min(n, h * 20), name = of and of.name or ("20 man (%d)"):format(h) }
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
	return { k = "T", t = teams.t, by = teams.by, main = teams.main, list = list, ui = teams.ui }
end

local function SendRaid(g)
	if g.raid then Comm.Send(RaidMessage(g)) end
	if g.teams and g.teams.t > 0 then Comm.Send(TeamsMessage(g)) end
end

-- Several clicks in a row leave as one message. The teams and the main team's own record carry one stamp.
local function Commit(g)
	local teams = g.teams
	-- Changed on a page of this addon; an import from a Recruiter says otherwise right after
	teams.ui = true
	teams.by = ns.Me()
	teams.t = math.max(teams.t, g.raid and g.raid.t or 0)
	Touch(teams)
	g.raid = nil
	Reconcile(g)
	ns.Debounce("raid", 1.5, function() SendRaid(g) end)
	ns.Fire("RAID")
end

-- What a place says of the player in it is the player's own: the class and the spec are kept by the player's
-- name when an officer sets them and when the player leaves the place, and come back with the next place.
local function Remember(row, set)
	if not row or not row.p then return end
	local m, known = ns.roster[row.p], ns.Share.Raider(row.p)
	-- A guild member's class is the game's to tell; of a name from outside the guild the place is all there is
	local class = not (m and m.class) and (#row.c == 1 and row.c[1] or known and known.c) or nil
	local spec = Store.RowSpec(row)
	-- Leaving a place that says no spec forgets none: only an officer clearing the spec does
	if not spec and not set then spec = known and known.sp or nil end
	ns.Share.SetRaider(row.p, class, spec)
end

local function Bring(row, held)
	local m, known = ns.roster[row.p], ns.Share.Raider(row.p)
	-- The class as the place lists them, whatever the client's language
	local class = m and (m.classFile and (m.classFile:sub(1, 1) .. m.classFile:sub(2):lower()) or m.class) or (known and known.c) or nil
	if class then
		local wanted = false
		for _, c in ipairs(row.c) do wanted = wanted or c == class end
		if not wanted then
			-- What the place wanted of another class says nothing of this player
			if #row.c > 0 then row.s, row.sp = {}, nil end
			row.c = { class }
		end
	end
	-- Nor does the spec of whoever had the place before
	if held then row.s, row.sp = {}, nil end
	if known and known.sp then row.sp, row.s = known.sp, {} end
end

-- Sets the rows, and the raid's name, of the team being looked at
function Store.SetRaid(rows, name)
	local g, me = ns.G(), ns.Me()
	if not g or not ns.IsOfficer(me) then return false end
	Reconcile(g)
	-- A forty writes its first twenty places to its first team and the rest to the second; it keeps forty
	if Store.view == FORTY then
		local forty = Forty(g)
		rows = CleanRows(rows)
		if not forty or #rows ~= 40 or name then return false end
		local a, b = {}, {}
		for i = 1, 20 do a[i], b[i] = rows[i], rows[20 + i] end
		forty.halves[1].rows, forty.halves[2].rows = a, b
		Commit(g)
		return true
	end
	local teams = g.teams
	local team = Viewed(teams)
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
	KeepView(g)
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
	for _, row in ipairs(CleanRows(team.rows)) do Remember(row) end
	table.remove(teams.list, at)
	if teams.main == id then teams.main = teams.list[1].id end
	-- Also a forty this team was half of is no longer there to look at
	KeepView(g)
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
	if result == false or not Store.SetRaid(rows) then return false end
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
		local same = row.p == name
		for _, other in ipairs(rows) do
			if name and other.p == name then
				if other ~= row then Remember(other) end
				other.p, other.pc, other.pl, other.ld = nil, nil, nil, nil
			end
		end
		local held = row.p ~= nil and not same
		if not same then Remember(row) end
		local m = name and ns.roster[name]
		row.p, row.pc, row.pl, row.ld = name, m and m.class or nil, m and m.level or nil, nil
		if name and not same then Bring(row, held) end
	end)
end

-- The player in a place leads the raid, or no longer does
function Store.RaidLead(i)
	return Edit(function(rows)
		local row = rows[i]
		if not row or not row.p then return false end
		row.ld = not row.ld or nil
	end)
end

function Store.RaidSpec(i, text)
	return Edit(function(rows)
		if not rows[i] then return false end
		rows[i].sp, rows[i].s = Trim(text, 16), {}
		Remember(rows[i], true)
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
		local at
		for j, have in ipairs(row.c) do
			if have == class then at = j end
		end
		if at then table.remove(row.c, at) else row.c[#row.c + 1] = class end
		Remember(row, true)
	end)
end

-- A place goes to another place of its team. Inside its group of ten the places between close up; into
-- another group the two places change, so every group keeps its size.
function Store.RaidDrop(from, to)
	return Edit(function(rows)
		if not rows[from] or not rows[to] or from == to then return false end
		if math.ceil(from / 10) == math.ceil(to / 10) then
			table.insert(rows, to, table.remove(rows, from))
		else
			rows[from], rows[to] = rows[to], rows[from]
		end
	end)
end

-- The open place of a role that suits a player best: one that wants their class, else the first
local function OpenPlace(rows, row)
	local class = row.p and row.pc or row.c[1]
	local any
	for j, r in ipairs(rows) do
		if not r.p and r.r == row.r then
			for _, c in ipairs(r.c) do
				if c == class then return j end
			end
			any = any or j
		end
	end
	return any
end

-- A place goes whole to another team, where it changes places with an open place of its role
function Store.RaidToTeam(i, id)
	local g = ns.G()
	if not g or not ns.IsOfficer(ns.Me()) or Store.view == FORTY then return false end
	Reconcile(g)
	local here = Viewed(g.teams)
	local there = TeamOf(g.teams, id)
	if not here or not there or here == there or not here.rows[i] then return false end
	local row = here.rows[i]
	local at = OpenPlace(there.rows, row)
	if not at then return false, ("%s has no open %s place."):format(there.name, row.r) end
	here.rows, there.rows = CleanRows(here.rows), CleanRows(there.rows)
	here.rows[i], there.rows[at] = there.rows[at], here.rows[i]
	Commit(g)
	return at
end

-- Where every player with a place stands: the team, its name and the place. A player with places in more
-- than one team is told by the one in the team being looked at, else the first.
function Store.Placed()
	local g, out = ns.G(), {}
	if not g then return out end
	Reconcile(g)
	local viewed = Store.view ~= FORTY and Viewed(g.teams) or nil
	for _, team in ipairs(g.teams.list) do
		for i, row in ipairs(team.rows) do
			if row.p and (not out[row.p] or team == viewed) then
				out[row.p] = { id = team.id, team = team.name, at = i, spec = Store.RowSpec(row), role = row.r }
			end
		end
	end
	return out
end

-- The team and the place behind a place of the team being looked at: a forty's places are its two teams'
local function PlaceOf(g, i)
	if Store.view == FORTY then
		local forty = Forty(g)
		local half = forty and forty.halves[math.ceil(i / 20)]
		return half, half and ((i - 1) % 20 + 1)
	end
	return Viewed(g.teams), i
end

-- A guild member goes into a place. One who has a place already changes places with whoever is here, in this
-- team or another, so nobody loses theirs by it; one without a place takes this one, and whoever was here
-- is without a place.
function Store.RaidSwap(i, text)
	local g = ns.G()
	if not g or not ns.IsOfficer(ns.Me()) then return false end
	Reconcile(g)
	local name = FindMember(text)
	local team, at = PlaceOf(g, i)
	if not name or not team or not team.rows[at] then return false end
	if team.rows[at].p == name then return false end
	local other, there
	for j, row in ipairs(team.rows) do
		if row.p == name then other, there = team, j break end
	end
	if not other then
		for _, t in ipairs(g.teams.list) do
			for j, row in ipairs(t.rows) do
				if row.p == name and not other then other, there = t, j end
			end
		end
	end
	team.rows = CleanRows(team.rows)
	local here = team.rows[at]
	if other then
		if other ~= team then other.rows = CleanRows(other.rows) end
		local row = other.rows[there]
		-- The two change places with what is theirs, the classes and the spec too; the role is the place's
		for _, key in ipairs({ "p", "pc", "pl", "ld", "c", "s", "sp" }) do here[key], row[key] = row[key], here[key] end
	else
		local held = here.p ~= nil
		Remember(here)
		local m = ns.roster[name]
		here.p, here.pc, here.pl, here.ld = name, m and m.class or nil, m and m.level or nil, nil
		Bring(here, held)
	end
	Commit(g)
	return true
end

-- How many places the team being looked at has over a whole ten, twenty or forty: the ones Add a place put
-- there. Only those can be taken away again, so a team is never left short of its size.
function Store.Extra()
	if Store.view == FORTY then return 0 end
	local team = Store.Team()
	local n = team and #team.rows or 0
	if n > 20 and n < 40 then return n - 20 end
	if n > 10 and n < 20 then return n - 10 end
	return 0
end

-- A place emptied and kept: the player, the raid lead, the classes wanted and the spec go, the role stays. The
-- team keeps its size: a ten is ten places and a twenty is twenty.
function Store.RaidClear(i)
	return Edit(function(rows)
		local row = rows[i]
		if not row then return false end
		Remember(row)
		row.p, row.pc, row.pl, row.ld, row.sp, row.c, row.s = nil, nil, nil, nil, nil, {}, {}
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
		Remember(rows[i])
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
			local classes, specs = row.classes, row.specs
			-- A player in a place that wanted another class: the place is theirs now, so it says their
			-- class and the spec written for it, not the class and spec it was looking for
			local own = type(row.player) == "string" and type(row.playerClass) == "string"
			for _, class in ipairs(own and type(classes) == "table" and classes or {}) do
				if class == row.playerClass then own = false end
			end
			if own then
				local spec = type(specs) == "table" and specs[row.playerClass] or nil
				classes, specs = { row.playerClass }, { [row.playerClass] = spec }
			end
			rows[i] = { r = row.role, c = classes, s = specs, p = row.player, pc = row.playerClass, pl = row.playerLevel, ld = row.lead == true or nil }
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
			parts[#parts + 1] = tostring(row.r) .. ":" .. table.concat(classes, "/") .. ":" .. table.concat(specs, ",") .. ":" .. tostring(row.p or "") .. (row.ld and ":lead" or "")
		end
	end
	return table.concat(parts, ";")
end

-- The Recruiter's teams come with their names, their raids and which one is the main team
function Store.ImportRecruiter()
	local list, main = RecruiterTeams()
	if not list or not Store.SetTeams(list, main) then return false end
	local g = ns.G()
	g.recruiter = RecruiterMark()
	-- The teams as they stand now are the Recruiter's own
	g.teams.fromRecruiter, g.teams.ui = g.teams.t, nil
	return true
end

-- The other way: the Recruiter reads the guild's teams when an officer or the guild master changed them on a
-- page of this addon, here or in the guild, after its last import. Whatever it then takes in comes back here by the import above.
_G.LeatherGearSolidTeamsForRecruiter = function()
	local g = ns.G()
	if not g or not g.teams or (g.teams.t or 0) == 0 then return nil end
	local teams, list = g.teams, {}
	-- Teams kept from before this was known are taken to be the Recruiter's as they stand
	if teams.fromRecruiter == nil then teams.fromRecruiter = teams.t end
	for i, team in ipairs(teams.list) do
		local rows = {}
		for j, row in ipairs(team.rows) do
			local specs = {}
			for class, spec in pairs(row.s or {}) do specs[class] = spec end
			local spec = Store.RowSpec(row)
			local class = row.pc or row.c[1]
			if spec and class and not specs[class] then specs[class] = spec end
			local classes = {}
			for k, c in ipairs(row.c) do classes[k] = c end
			rows[j] = { role = row.r, classes = classes, specs = specs, player = row.p, playerClass = row.pc, playerLevel = row.pl, lead = row.ld == true or nil }
		end
		list[i] = { id = team.id, name = team.name, raid = team.raid, roster = rows }
	end
	-- Only a change made on a page of this addon is offered: teams an officer's own Recruiter sent, or that
	-- came from an addon too old to say, are not
	return { t = teams.t, by = teams.by, changed = teams.ui == true and teams.t ~= teams.fromRecruiter, main = teams.main, list = list }
end

-- The guild's teams are what this addon holds: what an officer changes here is how they stand. The
-- Recruiter's teams come over only when an officer asks for them, with Import Recruiter or by this call.
_G.LeatherGearSolidImportRecruiter = function()
	return Store.ImportRecruiter()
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

-- Catching up with the guild: from logging in or joining, through the hello said then, for as long as the
-- guild's answers keep coming. The window says so, and an empty list says that instead of that there is
-- nothing. Once the answers have stopped it is over: records that come later, as things happen, are not that,
-- nor is what tells no record at all, like where a guildmate is on the map.
-- QUIET: one guildmate alone, answering with all a guild knows, leaves over twenty seconds between two
-- messages. ANSWER: how long the first one can be in coming after the hello.
local QUIET, ANSWER = 40, 12
local RECORDS = { W = true, A = true, C = true, S = true, R = true, T = true, Z = true, X = true }
local openUntil, cameAt, catching, watching, shown = -1000, -1000, false, false, false

function Store.Receiving()
	if not catching or not IsInGuild() then return false end
	local now = GetTime()
	return now < openUntil or now - cameAt < QUIET
end

local function Watch()
	local on = Store.Receiving()
	if on ~= shown then
		shown = on
		ns.Fire("INFLOW")
	end
	if on or (catching and GetTime() < openUntil) then return ns.After(2, Watch) end
	watching = false
end

-- On for so many seconds at least: a hello is still to be said, or its answer still to come
local function CatchUp(seconds)
	catching, openUntil = true, math.max(openUntil, GetTime() + seconds)
	if not watching then
		watching = true
		Watch()
	end
end

-- The guild the last hello was said to
local saidTo

-- fresh: the hello of logging in or of joining, which the guild answers with all that is missing here
function Store.Hello(fresh)
	local g = ns.G()
	if not g then return end
	saidTo = g
	if fresh == true then CatchUp(ANSWER) end
	-- A list kept from before the hashes is told as one from now on
	local own = g.wish[ns.Me()]
	if own and own.items and not own.h then
		Touch(own)
		Rehash(own, ns.Me())
	end
	Reveal(g)
	Store.AutoLock()
	TidyUnsure(g)
	local w = {}
	for name, list in pairs(Store.Wishers()) do w[name] = list.t end
	local an, at = Digest(g.awards)
	local cn, ct = Digest(g.catalog)
	local message = { k = "H", v = ns.VERSION, w = w, an = an, at = at, cn = cn, ct = ct, s = g.settings.t, sr = g.settings.rt or 0, r = g.raid and g.raid.t or 0, tm = Teams(g).t, sl = Seal(g).t }
	-- A member also says what it holds with the unconfirmed counted in, for other members to compare with.
	-- Officers compare with the confirmed alone, so nothing made up can keep an officer from handing over.
	if not ns.IsOfficer(ns.Me()) then message.hn, message.ht = Digest(AwardsHeld(g)) end
	for _, part in ipairs(Store.helloParts) do part(g, message) end
	Comm.Send(message)
	if Store.NotesHello then Store.NotesHello() end
	if not Store.saidAgain then ns.After(45 + math.random() * 30, Store.SayAgain) end
end

-- Once after logging in, a while after the first hello: what this character wrote is said again. An officer
-- says the awards it made or undid in the last two weeks: an undo is a change to an award everyone holds,
-- and one that did not get out shows in no hello once anyone holds a newer award. Share.lua says the rest.
function Store.SayAgain()
	local g, me = ns.G(), ns.Me()
	if not g or Store.saidAgain then return end
	Store.saidAgain = true
	if ns.IsOfficer(me) then
		local list, now = {}, ns.Now()
		for _, a in pairs(g.awards) do
			if a.by == me and a.t > now - 14 * 86400 and a.t < now - 60 then list[#list + 1] = a end
		end
		SendAwards(list, 2)
	end
	if ns.Share and ns.Share.SayAgain then ns.Share.SayAgain() end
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

-- Whose list we may say: our own, any as an officer, and under the seal one that gives the sealed hash
function Store.MaySayWish(g, name)
	if name == ns.Me() or ns.IsOfficer(ns.Me()) then return true end
	local w = g.wish[name]
	return SealOn(g) and w ~= nil and w.items ~= nil and w.salt ~= nil and g.seal.h ~= nil and g.seal.h[name] ~= nil
		and HashOf(name, w.items, w.salt) == g.seal.h[name]
end

local function OfferWish(g, name)
	local w, asked, done = g.wish[name], GetTime(), false
	ns.After(1.5 + math.random() * 4, function()
		Comm.Send(function()
			local answered = (heardWishAt[name] or -1) >= asked and (heardWish[name] or -1) >= w.t
			if done or answered or g.wish[name] ~= w then return nil end
			done = true
			heardWish[name], heardWishAt[name] = w.t, GetTime()
			return WishMessage(g, name)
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

-- A member hands on the whole history it holds; what it says is kept as unconfirmed by whoever hears it
local function OfferAwards(g, since)
	Offer("A", function() return Since(AwardsHeld(g), since, AwardShape) end, function(batch) return { k = "A", r = batch } end, BATCH, 2)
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
	g.peers[sender] = { v = tostring(m.v or "?"):sub(1, 16), t = ns.Now() }
	ns.HeardVersion(g.peers[sender].v)
	local theirs = type(m.w) == "table" and m.w or {}
	local want = {}
	for name, t in pairs(theirs) do
		local mine = g.wish[name]
		if type(name) == "string" and type(t) == "number" and Listed(name) and (not mine or mine.t < t) then want[#want + 1] = name end
	end
	for name, w in pairs(Store.Wishers()) do
		if w.t > 0 and (tonumber(theirs[name]) or 0) < w.t and Store.MaySayWish(g, name) then OfferWish(g, name) end
	end
	local ask = { k = "Q" }
	if #want > 0 then ask.w = want end
	local officer, fromOfficer = ns.IsOfficer(ns.Me()), ns.IsOfficer(sender)
	local needAwards, giveAwards
	if officer or fromOfficer then
		needAwards, giveAwards = Compare(m.an, m.at, g.awards)
		-- An officer takes no award from a member: it asks none, and a member offers it none
		if officer and not fromOfficer then needAwards = nil end
		if fromOfficer and not officer then giveAwards = nil end
	elseif m.hn ~= nil then
		-- Member to member, both able to pass on: what each holds, unconfirmed and all
		needAwards, giveAwards = Compare(m.hn, m.ht, AwardsHeld(g))
	end
	-- An officer is here: ask again for what a member passed us, a few times, to have it confirmed or not
	if fromOfficer and not officer then
		local oldest
		for _, a in pairs(Unsure(g)) do
			if (a.asks or 0) < UNSURE_ASKS then
				a.asks = (a.asks or 0) + 1
				if not oldest or a.t < oldest then oldest = a.t end
			end
		end
		if oldest and (not needAwards or oldest - 1 < needAwards) then needAwards = oldest - 1 end
	end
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
	for _, handler in ipairs(Store.helloHandlers) do handler(g, m, ask, sender) end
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
			if type(name) == "string" and g.wish[name] and Listed(name) and Store.MaySayWish(g, name) then OfferWish(g, name) end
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

local online, LATE = ns.Now(), 10

local function OnWish(g, m, sender)
	local name, t = m.n, m.t
	if type(name) ~= "string" or not Sane(t) or #name > 48 then return end
	if ns.rosterReady and not ns.roster[name] then return end
	-- A hash alone, or a list: with its salt when its owner shows it, without from an addon of before the hashes
	local items = m.i ~= nil and CleanItems(m.i) or nil
	local h = type(m.h) == "string" and #m.h == 32 and not m.h:find("%X") and m.h or nil
	local salt = type(m.x) == "string" and #m.x <= 24 and m.x or nil
	if not items and not h then return end
	-- A list is believed from its owner or from an officer. From anyone else only the list that gives the hash
	-- an officer sealed: a member passing on another's list could otherwise put one of its own making in its place.
	local sealed = SealOn(g) and items ~= nil and salt ~= nil and g.seal.h ~= nil and g.seal.h[name] ~= nil and HashOf(name, items, salt) == g.seal.h[name]
	local mine = g.wish[name]
	-- Our own list as we hold it is the truth, whoever says otherwise. Where it is not held here, what is said
	-- of it is believed as of anyone's list: from an officer, or the list that gives the sealed hash.
	local own = name == ns.Me() and mine ~= nil and mine.t > 0 and mine.items ~= nil
	if not own and sender ~= name and not ns.IsOfficer(sender) and not sealed then return end
	heardWish[name], heardWishAt[name] = math.max(heardWish[name] or 0, t), GetTime()
	-- Set when an officer was the last to change the list
	local by = type(m.by) == "string" and m.by ~= name and Store.Trusted(m.by, sender) and m.by:sub(1, 48) or nil
	if own then
		local same = (h ~= nil and h == mine.h) or (items ~= nil and mine.items ~= nil and SameList(items, mine.items))
		if by and items and t > mine.t then
			mine.t, mine.items, mine.by, mine.shown = t, items, by, nil
			Rehash(mine, name)
			ns.Fire("WISH")
		-- Someone passed on a copy of our own list. Ours is the truth, so answer a wrong copy with a newer stamp
		elseif t >= mine.t and not same then
			mine.t = t + 1
			SendWish(g, name)
		elseif t > mine.t then
			mine.t = t
		end
		return
	end
	if mine and mine.t >= t then return end
	-- Past the lock time a list counts as it stood before it. One we were online to hear at its own time
	-- does not turn up later.
	local at = g.settings.lockAt
	if at and not g.settings.lock and not by and ns.Now() >= at and (t >= at or (mine and t >= online and ns.Now() > at + LATE)) then return end
	local record = { t = t, items = items, salt = items and salt or nil, h = h, c = items and #items or math.max(0, math.min(ns.MAX_WISH, math.floor(tonumber(m.c) or 0))), by = by }
	if SealOn(g) then
		-- Under the seal a list that counts is not put aside for one that does not
		local had = Shown(g, name) ~= nil and not (g.seal.l and g.seal.l[name])
		if had and not (items and salt and HashOf(name, items, salt) == (g.seal.h or {})[name]) then return end
	elseif g.settings.lock and not by and mine and mine.items and items and t > g.settings.t and not SameList(items, mine.items) then
		-- Locked by an addon that seals nothing: a list its owner changed after the lock waits
		return
	end
	g.wish[name] = record
	ns.Fire("WISH")
end

local function unsureCount(unsure)
	local n = 0
	for _ in pairs(unsure) do n = n + 1 end
	return n
end

local function OnAwards(g, m, sender)
	if type(m.r) ~= "table" then return end
	local changed
	for _, r in pairs(m.r) do
		if type(r) == "table" and type(r.id) == "string" and Sane(r.t) and type(r.item) == "number"
			and type(r.to) == "string" and type(r.by) == "string" then
			local id = r.id:sub(1, 80)
			local have = g.awards[id]
			local record = { id = id, t = r.t, at = tonumber(r.at) or r.t, item = r.item, to = r.to:sub(1, 48), by = r.by:sub(1, 48), p = tonumber(r.p) or 0, x = r.x == true or nil }
			if Store.Trusted(r.by, sender) then
				Heard("A", id, r.t)
				if not have or have.t < r.t then
					g.awards[id] = record
					changed = true
				end
				local maybe = Unsure(g)[id]
				if maybe and maybe.t <= g.awards[id].t then
					g.unsure[id] = nil
					changed = true
				end
			elseif not ns.IsOfficer(ns.Me()) then
				-- From a member: said, so the next member need not say it too. An officer still does.
				Heard("A", id, r.t)
				local unsure = Unsure(g)
				local maybe = unsure[id]
				if not (have and have.t >= r.t) and not (maybe and maybe.t >= r.t) and (maybe or unsureCount(unsure) < UNSURE_MAX) then
					record.got, record.asks = ns.Now(), maybe and maybe.asks or nil
					unsure[id] = record
					changed = true
				end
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
			local at = tonumber(m.la)
			s.t, s.by, s.lock, s.lockAt = m.t, m.by:sub(1, 48), m.lock == true, at and at > 0 and math.floor(at) or nil
			changed = true
		end
	end
	if changed then
		Reveal(g)
		ns.Fire("SETTINGS")
	end
end

-- The seal is an officer's word and is taken from an officer only
local function OnSeal(g, m, sender)
	if not Sane(m.t) or not Store.Trusted(m.by, sender) then return end
	Heard("Z", "seal", m.t)
	local seal = Seal(g)
	if m.t <= seal.t then return end
	local on = m.on == true
	local hashes, lists = {}, {}
	if on then
		for name, h in pairs(type(m.h) == "table" and m.h or {}) do
			if type(name) == "string" and #name <= 48 and type(h) == "string" and #h == 32 and not h:find("%X") then hashes[name] = h end
		end
		for name, items in pairs(type(m.l) == "table" and m.l or {}) do
			if type(name) == "string" and #name <= 48 then lists[name] = CleanItems(items) end
		end
	end
	g.seal = { t = m.t, by = m.by:sub(1, 48), eby = type(m.eby) == "string" and m.eby:sub(1, 48) or nil, on = on, at = tonumber(m.at) or m.t, h = on and hashes or nil, l = on and lists or nil }
	Reveal(g)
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
	-- Two officers who changed the teams in the same second each hold their own, and neither is the newer:
	-- the one whose name sorts last is taken by everyone, the two of them included
	if m.t < teams.t or m.t == 0 or (m.t == teams.t and m.by:sub(1, 48) <= (teams.by or "")) then return end
	local list = {}
	for i, team in ipairs(type(m.list) == "table" and m.list or {}) do
		if type(team) == "table" then list[#list + 1] = { id = team.id, name = team.n, raid = team.r, rows = team.rows } end
	end
	list = CleanTeams(list)
	if #list == 0 then return end
	-- From the guild, so not the Recruiter's own: false, never the stamp of an import
	g.teams = { t = m.t, by = m.by:sub(1, 48), main = m.main, list = list, fromRecruiter = false, ui = m.ui == true or nil }
	if not TeamOf(g.teams, g.teams.main) then g.teams.main = list[1].id end
	KeepView(g)
	Reconcile(g)
	ns.Fire("RAID")
end

-- Whoever leaves the guild leaves the raid team: the place stays, with what it wants, and is open again. An
-- officer's addon does it, for those its own guild wall saw leave, so a name from outside the guild that an
-- officer puts in a place stays there. Two whole readings of the member list, a while apart, have to lack
-- the name. More than a few gone at once is rather a list read wrong: those are left to the officers.
-- The teams get the stamp after the one they had, not the time of day. A copy that was not the guild's newest
-- stays the older one that way, and undoes nothing another officer has changed since.
local missed, held = {}, {}
local MANY_GONE, APART = 5, 8
local function Leavers()
	local g = ns.G()
	if not g or not g.news or not ns.rosterWhole or not ns.IsOfficer(ns.Me()) then return end
	Reconcile(g)
	local left = {}
	for _, n in ipairs(g.news) do
		if n.k == "left" and type(n.n) == "string" and not ns.roster[n.n] then left[n.n] = true end
	end
	for name in pairs(missed) do
		if not left[name] then missed[name], held[name] = nil, nil end
	end
	local at, due, count, waits = ns.rosterAt, {}, 0, false
	for _, team in ipairs(g.teams.list) do
		for _, row in ipairs(team.rows) do
			local name = row.p
			if name and left[name] and not held[name] and not due[name] then
				missed[name] = missed[name] or at
				if at >= missed[name] + APART then due[name], count = true, count + 1 else waits = true end
			end
		end
	end
	if waits then ns.RosterStale() end
	if count > MANY_GONE then
		for name in pairs(due) do held[name] = true end
		return
	end
	if count == 0 then return end
	local teams = g.teams
	for _, team in ipairs(teams.list) do
		team.rows = CleanRows(team.rows)
		for _, row in ipairs(team.rows) do
			if row.p and due[row.p] then row.p, row.pc, row.pl, row.ld = nil, nil, nil, nil end
		end
	end
	teams.ui, teams.by = true, ns.Me()
	teams.t = math.max(teams.t, g.raid and g.raid.t or 0) + 1
	g.raid = nil
	Reconcile(g)
	ns.Debounce("raid", 1.5, function() SendRaid(g) end)
	ns.Fire("RAID")
end
ns.Listen("ROSTER", Leavers)
-- A copy that comes in with someone in it who has left is put right as well
ns.Listen("RAID", Leavers)

local HANDLERS = { H = OnHello, Q = OnQuery, W = OnWish, A = OnAwards, C = OnCatalog, S = OnSettings, R = OnRaid, T = OnTeams, Z = OnSeal }
Store.handlers, Store.Offer, Store.Vouched, Store.Heard, Store.Compare, Store.Touch, Store.Trim = HANDLERS, Offer, Vouched, Heard, Compare, Touch, Trim

-- A guildmate the list holds as offline, or does not hold, has just spoken: the list is old. It is asked for
-- again, once a minute at most for the same one.
local staleFor = {}
local function Spoke(sender)
	local m = ns.roster[sender]
	if (not m or not m.online) and GetTime() - (staleFor[sender] or -100) > 60 then
		staleFor[sender] = GetTime()
		ns.RosterStale()
	end
	return m ~= nil
end

ns.Listen("MESSAGE", function(message, sender)
	local g = ns.G()
	local handler = HANDLERS[message.k]
	if not g or not handler then return end
	if ns.rosterReady and not Spoke(sender) then return end
	if g.peers[sender] then g.peers[sender].t = ns.Now() end
	handler(g, message, sender)
	if catching and RECORDS[message.k] then
		if Store.Receiving() then cameAt = GetTime() else catching = false end
	end
end)

-- Officers' notes ------------------------------------------------------------------
-- A note on any player that only officers and the guild master read: it goes only on the officers' channel,
-- which the game delivers only to those who read officer chat, and is kept only by their addons.
local NOTE_MAX, NOTE_BATCH = 600, 6
Store.NOTE_MAX = NOTE_MAX

local function Notes(g)
	g.notes = g.notes or {}
	return g.notes
end

local function NotesNewest(g)
	local newest = 0
	for _, n in pairs(Notes(g)) do newest = math.max(newest, n.t) end
	return newest
end

function Store.Note(name)
	local g = ns.G()
	if not g or not ns.IsOfficer(ns.Me()) or type(name) ~= "string" then return nil end
	local n = Notes(g)[name]
	return n and n.text ~= "" and n.text or nil, n
end

function Store.SetNote(name, text)
	local g, me = ns.G(), ns.Me()
	if not g or not ns.IsOfficer(me) or type(name) ~= "string" or #name > 48 then return false end
	text = Trim(text, NOTE_MAX) or ""
	local notes = Notes(g)
	local have = notes[name]
	if (have and have.text or "") == text then return true end
	local t = math.max(ns.Now(), (have and have.t or 0) + 1)
	notes[name] = { t = t, by = me, text = text }
	Comm.Send({ k = "NT", r = { { n = name, t = t, by = me, x = text } } }, nil, "OFFICER")
	ns.Fire("NOTES")
	return true
end

local function SendNotes(g, since)
	local list = {}
	for name, n in pairs(Notes(g)) do
		if n.t > since then list[#list + 1] = { n = name, t = n.t, by = n.by, x = n.text } end
	end
	for i = 1, #list, NOTE_BATCH do
		local batch = {}
		for j = i, math.min(i + NOTE_BATCH - 1, #list) do batch[#batch + 1] = list[j] end
		Comm.Send({ k = "NT", r = batch }, 2, "OFFICER")
	end
end

-- Our newest note, so an officer with newer ones sends them; one who is behind answers with theirs
local lastNotesHello = -1000
function Store.NotesHello()
	local g = ns.G()
	if not g or not ns.IsOfficer(ns.Me()) or GetTime() - lastNotesHello < 30 then return end
	lastNotesHello = GetTime()
	Comm.Send({ k = "NH", t = NotesNewest(g) }, nil, "OFFICER")
end

ns.Listen("OFFICER_MESSAGE", function(m, sender)
	local g = ns.G()
	-- Only an officer's addon keeps notes, and only an officer's word goes into them
	if not g or not ns.IsOfficer(ns.Me()) or not ns.IsOfficer(sender) then return end
	if m.k == "NH" and type(m.t) == "number" then
		local mine = NotesNewest(g)
		if mine > m.t then ns.After(1 + math.random() * 4, function() SendNotes(g, m.t) end) end
		if m.t > mine then ns.After(1 + math.random() * 4, Store.NotesHello) end
	elseif m.k == "NT" and type(m.r) == "table" then
		local notes, changed = Notes(g), false
		for _, r in pairs(m.r) do
			-- The officer handing it over answers for it. Who wrote it may have left the guild or stepped down
			-- since: asking that they still be an officer would keep their notes from every officer after them,
			-- and have them offered again at every hello.
			if type(r) == "table" and type(r.n) == "string" and #r.n <= 48 and type(r.t) == "number" and r.t < ns.Now() + 900
				and type(r.by) == "string" and type(r.x) == "string" then
				local have = notes[r.n]
				if not have or have.t < r.t then
					notes[r.n] = { t = r.t, by = r.by:sub(1, 48), text = Trim(r.x, NOTE_MAX) or "" }
					changed = true
				end
			end
		end
		if changed then ns.Fire("NOTES") end
	end
end)

-- For the Recruiter: officers read and write the same notes there
_G.LeatherGearSolidNotes = {
	CanSee = function() return ns.G() ~= nil and ns.IsOfficer(ns.Me()) end,
	Get = function(name) return (Store.Note(name)) end,
	-- Whether a note was ever written for the player, also one since cleared
	Known = function(name) return select(2, Store.Note(name)) ~= nil end,
	-- Every note there is, by player, for an officer
	All = function()
		local g, out = ns.G(), {}
		if g and ns.IsOfficer(ns.Me()) then
			for name, n in pairs(Notes(g)) do
				if n.text ~= "" then out[name] = n.text end
			end
		end
		return out
	end,
	Set = function(name, text) return Store.SetNote(name, text) end,
}

ns.On("PLAYER_ENTERING_WORLD", function()
	if Store.started then return end
	Store.started = true
	CatchUp(18 + ANSWER)
	ns.After(12 + math.random() * 6, function()
		Store.due = true
		Store.Hello(true)
	end)
	C_Timer.NewTicker(900, function() Store.Hello() end)
	C_Timer.NewTicker(15, Store.AutoLock)
end)

-- A character with no guild when the first hello was due has said none, and one who changes guild has said
-- none to the new one: the next would be a quarter of an hour away, with nobody seeing the addon and none of
-- the guild's data coming meanwhile. It is said once the guild is there, a quarter of a minute on: a message
-- from a name the member list does not hold is not taken, and by then the others have the list with the
-- newcomer on it. An addon whose list did not have her took nothing, asked for the list, and takes the hello
-- said once more half a minute later. What the character shares of itself goes out between the two.
local joining
local function Joined()
	if not IsInGuild() then
		saidTo, joining = nil, nil
		return
	end
	local g = ns.G()
	if not g or not Store.due or saidTo == g or joining == g then return end
	joining = g
	CatchUp(45 + ANSWER)
	local function Say()
		if ns.G() == g then Store.Hello(true) end
	end
	ns.After(14 + math.random() * 4, Say)
	ns.After(45, Say)
	ns.After(25, function()
		if ns.G() ~= g then return end
		ns.Share.UpdateMe()
		ns.Share.UpdateRecipes()
		ns.Gear.UpdateMe()
	end)
end
ns.Listen("ROSTER", Joined)
-- The game says the character's guild changed. Its name can be a moment in coming
ns.On("PLAYER_GUILD_UPDATE", function(unit)
	if not Store.due or (unit ~= nil and unit ~= "player") then return end
	Joined()
	ns.After(2, ns.RosterStale)
	ns.After(8, Joined)
	ns.After(20, Joined)
end)
