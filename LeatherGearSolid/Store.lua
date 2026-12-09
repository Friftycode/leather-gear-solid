local _, ns = ...

local Store = {}
ns.Store = Store
local Comm = ns.Comm

-- Short messages: one that has begun is sent whole, and an award made meanwhile waits for it
local BATCH, CATALOG_BATCH = 8, 12
local heardWish, heardWishAt = {}, {}
local KeepOwn, GreetLists, ReplayAsks, TellNumbers, GreetNumbers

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

-- The characters of this account that have been in this guild. A list one of them wrote is this player's own,
-- whichever of them is logged in.
local function Mine(g)
	if type(g.mine) ~= "table" then g.mine = {} end
	g.mine[ns.Me()] = true
	return g.mine
end

-- Whether an officer sits at this computer: this character, or another of the account's
local function OfficerHere(g)
	for name in pairs(Mine(g)) do
		if ns.IsOfficer(name) then return true end
	end
	return false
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

-- The salt keeps a hash from being worked back into the list it was made of, so it has to be something
-- nobody can guess. The game's dice alone are not that everywhere: the clocks, the memory in use and the salt
-- before it go in with them, and the hash of it all is the salt. 22 of its letters are 88 bits.
local saltSeed = ""
local function NewSalt()
	local parts = { saltSeed, tostring(math.random()), tostring(math.random(2147483647)), tostring(GetTime()), tostring(ns.Now()), ns.Me() or "" }
	if type(debugprofilestop) == "function" then parts[#parts + 1] = tostring(debugprofilestop()) end
	if type(collectgarbage) == "function" then
		local ok, used = pcall(collectgarbage, "count")
		if ok then parts[#parts + 1] = tostring(used) end
	end
	saltSeed = ns.Hash(table.concat(parts, "|"))
	return saltSeed:sub(1, 22)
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
	-- A changed list is no longer the one an officer said it has
	w.got = nil
	w.salt = NewSalt()
	w.h = HashOf(name, w.items, w.salt)
	w.c = #w.items
end

-- The lists under the seal, on an officer's computer alone: the one its owner showed that gives the sealed
-- hash, or the one an officer changed since. They are kept apart from what the guild is told, and go with
-- the seal they were shown under.
local function ShownLists(g)
	local seal = Seal(g)
	if type(g.shown) ~= "table" or g.shown.at ~= seal.at then g.shown = { at = seal.at, l = {} } end
	return g.shown.l
end

-- A list under the seal. Only an officer holds another's: a member's addon is sent none and keeps none.
local function Shown(g, name)
	if not SealOn(g) or not ns.IsOfficer(ns.Me()) then return nil end
	local s = ShownLists(g)[name]
	return s and s.items or nil
end

function Store.List(name)
	local g = ns.G()
	if not g then return {} end
	local own = name == ns.Me() and g.wish[name] and g.wish[name].items or nil
	return Shown(g, name) or own or {}
end

-- Every list that can be read here, by name: our own, and for an officer the ones shown under the seal
function Store.Lists()
	local g, out = ns.G(), {}
	if not g then return out end
	local me = ns.Me()
	if SealOn(g) and ns.IsOfficer(me) then
		for name, s in pairs(ShownLists(g)) do
			if Listed(name) then out[name] = s.items end
		end
	end
	if not out[me] and g.wish[me] and g.wish[me].items then out[me] = g.wish[me].items end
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

-- What the guild is told about a list: its hash and how long it is, never the list. Our own as we hold it,
-- another's as it was told to us.
local function WishMessage(g, name)
	local w = g.wish[name]
	if not w then return nil end
	if name == ns.Me() and w.items and not w.h then Rehash(w, name) end
	if not w.h then return nil end
	return { k = "W", n = name, t = w.t, h = w.h, c = (name == ns.Me() and w.items and #w.items) or w.c or 0 }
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
local SendEdit
local LateLists

local function Changed(g, name)
	local me = ns.Me()
	Mine(g)
	if SealOn(g) then
		-- An officer's change to a locked list: the officers hold it, and its owner is handed it
		local s = ShownLists(g)[name]
		Touch(s)
		s.by, s.salt = me, nil
		Seal(g).eby = me
		if name == me then
			local w = g.wish[me] or { t = 0 }
			g.wish[me] = w
			w.items, w.t, w.by = CopyItems(s.items), s.t, nil
			Rehash(w, me)
			ns.Debounce("wish" .. name, 2, function() SendWish(g, name) end)
		end
		ns.Fire("WISH")
		ns.Debounce("list" .. name, 2, function() SendEdit(g, name) end)
		return
	end
	local w = g.wish[name]
	Touch(w)
	Rehash(w, name)
	w.by = nil
	ns.Fire("WISH")
	ns.Debounce("wish" .. name, 2, function() SendWish(g, name) end)
end

-- The list that is changed: under a lock the one the officers hold, else our own
local function Editable(g, name)
	if SealOn(g) then
		local lists = ShownLists(g)
		if not lists[name] then
			-- Begun from what there is: our own list, or the one that member handed over late
			local own = name == ns.Me() and g.wish[name] and g.wish[name].items
			local late = LateLists(g)
			local waits = late.l[name]
			lists[name] = { t = waits and waits.t or 0, items = CopyItems(own or (waits and waits.items) or {}) }
			late.l[name] = nil
		end
		return lists[name]
	end
	local w = g.wish[name]
	if not w or not w.items then
		-- Our own list on a computer that holds only its hash: what is added here begins a new list
		w = { t = w and w.t or 0, items = {} }
		g.wish[name] = w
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
	-- Not told to the guild as loot it now knows of: that would say who wants it
	Changed(g, name)
	return true
end

-- The list and where the item stands on it, when it may be changed
local function Find(id, name)
	if not Store.CanEdit(name) then return end
	local g = ns.G()
	name = name or ns.Me()
	local w
	if SealOn(g) then w = ShownLists(g)[name] else w = g.wish[name] end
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

-- The wishlist number an item was handed out on is the officers' to know, and the player's own: it tells
-- where the item stood on that player's wishlist. So it is kept apart from the award, which the whole guild
-- holds. With the officers, for every award: prio[id] = { t, p }. With the player, for their own: won[id] = p.
-- The award itself says nothing of it.
local function Prios(g)
	if type(g.prio) ~= "table" then g.prio = {} end
	return g.prio
end

local function Won(g)
	if type(g.won) ~= "table" then g.won = {} end
	return g.won
end

-- A number that came with an award, as an officer's addon of before says it to the whole guild: put where
-- it may be known, and nowhere else
local function KeepNumber(g, a, p)
	p = tonumber(p)
	if not p or p < 1 or p > ns.MAX_WISH + 1 then return end
	p = math.floor(p)
	if ns.IsOfficer(ns.Me()) and not Prios(g)[a.id] then Prios(g)[a.id] = { t = a.at or a.t, p = p } end
	if Mine(g)[a.to] then Won(g)[a.id] = p end
end

-- The number an award was made on, where this computer may know it: any award's for an officer, and for
-- everyone that of an award to a character of their own
local function Number(g, a)
	local held = type(g.prio) == "table" and g.prio[a.id]
	if held and ns.IsOfficer(ns.Me()) then return held.p end
	return type(g.won) == "table" and g.won[a.id] or nil
end

function Store.AwardNumber(a)
	local g = ns.G()
	return g and a and Number(g, a) or nil
end

local function BuildGot(g)
	gotIndex = { g = g, has = {}, count = {}, first = {} }
	for _, a in pairs(g.awards) do
		if not a.x then
			gotIndex.has[a.to .. "\031" .. a.item] = true
			gotIndex.count[a.to] = (gotIndex.count[a.to] or 0) + 1
			if Number(g, a) == 1 then gotIndex.first[a.to] = true end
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

-- Whether the player has been given an item as their number 1
function Store.UsedFirst(name)
	local g = ns.G()
	if not g then return false end
	if not gotIndex or gotIndex.g ~= g then BuildGot(g) end
	return gotIndex.first[name] == true
end

-- The number an item has on the player's list: the place it was put in, for as long as the list stands. What
-- is received leaves its number empty and nothing moves up, so a number is won once.
function Store.Prio(name, item)
	for position, id in ipairs(Store.List(name)) do
		if id == item then return not Store.Got(name, id) and position or nil end
	end
end

-- Everyone who still wants the item, best claim first: in the raid, lowest number. Those in the raid on the
-- same best number roll for it.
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
	-- Where the officers have set it so, the same number goes to whoever has had the least loot, and only those
	-- level in that too roll
	local byLoot = Store.Opt("tie") == "loot"
	table.sort(list, function(a, b)
		if a.here ~= b.here then return a.here end
		if a.prio ~= b.prio then return a.prio < b.prio end
		if byLoot and a.got ~= b.got then return a.got < b.got end
		return a.name < b.name
	end)
	local first, second = list[1], list[2]
	if first and first.here then
		local function Level(c) return c.here and c.prio == first.prio and (not byLoot or c.got == first.got) end
		first.tie = second ~= nil and Level(second)
		first.winner = not first.tie
		for i = 2, #list do list[i].tie = first.tie and Level(list[i]) end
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
	-- The guild is told who got what, and not on which wishlist number: that goes to the officers and to
	-- the player alone
	local record = { id = ("%d-%d-%s"):format(t, item, to), t = t, at = t, item = item, to = to, by = me }
	g.awards[record.id] = record
	prio = tonumber(prio)
	if prio and prio >= 1 then
		Prios(g)[record.id] = { t = t, p = math.floor(prio) }
		if Mine(g)[to] then Won(g)[record.id] = math.floor(prio) end
	end
	gotIndex = nil
	SendAwards({ record })
	if Prios(g)[record.id] then TellNumbers(g, { record.id }) end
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
	-- The lock time goes under a name an addon of before does not read (lt, where it was la). One of those
	-- would lock the lists by itself at that time, in its own way, and its members' addons would then show
	-- their lists to the whole guild. Without the time it locks nothing; the lock itself still reaches it.
	return { k = "S", t = s.t, by = s.by, lock = s.lock, lt = s.lockAt, rt = s.rt, rby = rby, rank = s.rank, manual = s.manual }
end

local function SendSettings(g)
	Comm.Send(SettingsMessage(g))
end

local function SealMessage(g)
	local seal = Seal(g)
	Heard("Z", "seal", seal.t)
	-- Under a name of its own: an addon of before, which showed its list to the whole guild, never hears of it
	return { k = "ZS", t = seal.t, by = seal.by, on = seal.on, at = seal.at, h = seal.on and seal.h or nil }
end

function SendSeal(g)
	if Seal(g).t > 0 then Comm.Send(SealMessage(g)) end
end

local AskLists, CarryOver

-- Under the seal our own list waits to be asked for by an officer; an officer's own is among the shown ones
-- from the start. When the lists are open again it is told as a new hash: its salt has been shown.
local function Reveal(g)
	local me, seal = ns.Me(), Seal(g)
	local w = g.wish[me]
	if not w or not w.items then
		-- A list of ours is sealed and this computer does not hold it: written on another one, or the saved
		-- data were lost. The officers are asked to hand it back.
		if SealOn(g) and seal.h and seal.h[me] then
			local at = seal.at
			ns.Debounce("listback", 6 + math.random() * 4, function()
				local own = g.wish[me]
				if SealOn(g) and Seal(g).at == at and not (own and own.items) then Comm.Send({ k = "LB", at = at }) end
			end)
		end
		return
	end
	if SealOn(g) then
		if seal.h and seal.h[me] then w.under = true end
		if w.h and seal.h and seal.h[me] == w.h and ns.IsOfficer(me) then
			local lists = ShownLists(g)
			if not lists[me] then lists[me] = { t = w.t, items = CopyItems(w.items), salt = w.salt } end
		end
	elseif w.under or w.shown then
		w.under, w.shown = nil, nil
		Touch(w)
		Rehash(w, me)
		ns.After(math.random() * 3, function() SendWish(g, me) end)
	end
end

-- Locking seals every list as it stands; unlocking opens them. A lock set for a raid holds for the raid:
-- an officer in a raid group cannot open the lists.
function Store.SetLock(lock)
	local g, me = ns.G(), ns.Me()
	if not g or not ns.IsOfficer(me) then return false end
	lock = lock and true or false
	if not lock and g.settings.lock and IsInRaid and IsInRaid() then return false, "The wishlists stay locked while you are in a raid." end
	-- A guildmate has just told of a newer lock than the one held here: it is on its way from an officer, and
	-- locking now would seal the lists anew over it
	if Store.LockIsOld() then return false, "Another officer has changed the lock since you were last on. It reaches you in a moment: try again then." end
	local seal = Seal(g)
	-- Sealed over a seal that stood: what was shown under that one is looked at again under the new one
	local before = SealOn(g) and g.shown or nil
	if lock then
		local hashes = {}
		for name, w in pairs(g.wish) do
			if Listed(name) and w.h and (w.c or (w.items and #w.items) or 0) > 0 then hashes[name] = w.h end
		end
		seal.on, seal.h, seal.l = true, hashes, nil
	else
		seal.on, seal.h, seal.l = false, nil, nil
	end
	seal.by, seal.eby, seal.at = me, nil, ns.Now()
	Touch(seal)
	g.settings.lock, g.settings.by, g.settings.lockAt, g.settings.lt = lock, me, nil, true
	Touch(g.settings)
	g.shown, g.late = nil, nil
	if lock then CarryOver(g, before) end
	SendSettings(g)
	SendSeal(g)
	Reveal(g)
	if lock then ns.After(6, function() AskLists(g) end) end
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
	g.settings.lockAt, g.settings.by, g.settings.lt = at and math.floor(at) or nil, me, true
	Touch(g.settings)
	SendSettings(g)
	ns.Fire("SETTINGS")
	return true
end

-- A guildmate's hello told of a newer lock or seal than the one held here: until an officer hands it over,
-- what is held here is not how the guild's lists stand
local newer = { s = 0, ss = 0 }
local function Behind(g)
	return newer.g == g and (newer.s > g.settings.t or newer.ss > Seal(g).t)
end

-- For an officer's own click: only while that newer lock is still fresh news. One that no officer has handed
-- over within ten minutes is not waited for by hand.
function Store.LockIsOld()
	local g = ns.G()
	return g ~= nil and Behind(g) and GetTime() - (newer.at or -1000) < 600
end

-- Our place among the officers who are online with the addon, by name: the first one locks, the others each
-- stand by a while longer and find it done
local function Turn(g)
	local me, before = ns.Me(), 0
	for name, m in pairs(ns.roster) do
		if name < me and m.online and g.peers[name] and ns.IsOfficer(name) then before = before + 1 end
	end
	return before
end

-- SETTLE: after the lock time, for a list changed in its last second to arrive. SYNCED: after this addon's
-- first hello, for the guild's answer to it. HOLD: how long a newer lock a guildmate told of is waited for.
-- UNSEALED: how long a lock may stand with no seal before one is made here. TURN: between two officers.
local SETTLE, SYNCED, HOLD, UNSEALED, TURN = 20, 45, 86400, 120, 30
local lockDue, unsealedAt = false, nil

local function LockDue(g)
	local s = g.settings
	if s.lock == true and not Seal(g).on then
		-- Locked by an addon that seals nothing, one of before: sealed here, so that the lists can be shown
		unsealedAt = unsealedAt or GetTime()
		if GetTime() - unsealedAt < UNSEALED then return false end
		return not Behind(g) or GetTime() - unsealedAt > 5 * UNSEALED
	end
	unsealedAt = nil
	if s.lock or not s.lockAt or ns.Now() < s.lockAt + SETTLE then return false end
	return not Behind(g) or ns.Now() >= s.lockAt + HOLD
end

-- The lists lock by themselves at the time an officer set, and an officer's addon is what does it. Not before
-- the guild has answered this addon's first hello: an officer who was away when the lists were locked still
-- holds them as open, and locking them again would seal them anew over the seal the guild has. Nor while a
-- guildmate says there is a newer lock than ours. And one officer at a time.
function Store.AutoLock()
	local g = ns.G()
	if not g or lockDue or not ns.IsOfficer(ns.Me()) or not LockDue(g) then return end
	if not Store.helloAt or GetTime() - Store.helloAt < SYNCED or Store.Receiving() then return end
	lockDue = true
	ns.After(Turn(g) * TURN + math.random() * 5, function()
		lockDue = false
		if ns.G() == g and ns.IsOfficer(ns.Me()) and LockDue(g) then Store.SetLock(true) end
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
	-- For an officer: how many of the sealed lists are here, and how many others wait to be taken in or left
	local held, late = 0, 0
	if ns.IsOfficer(ns.Me()) then
		local lists = ShownLists(g)
		for _, name in ipairs(names) do
			if lists[name] or name == ns.Me() then held = held + 1 end
		end
		for _ in pairs(LateLists(g).l) do late = late + 1 end
	end
	return { by = seal.by, eby = seal.eby, at = seal.at, code = ("%04X-%04X"):format(a, b), lists = #names, held = held, late = late }
end

-- Locked, and nothing sealed: the lock came from an addon of before, which seals nothing this one can use.
-- An officer's addon of this version seals the lists by itself a little later (Store.AutoLock).
function Store.Unsealed()
	local g = ns.G()
	return g ~= nil and g.settings.lock == true and not SealOn(g)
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

-- Where our own list stands under the lock, for a page to say, and the officer it is with where one said so.
-- nil where nothing is locked.
--   "empty"    there was nothing on it
--   "held"     the list that was sealed, and an officer has it
--   "waiting"  the list that was sealed, not with an officer yet
--   "changed"  an officer changed it, or took it into the lock
--   "late"     not the list that was sealed; an officer has it and has yet to take it or leave it
--   "unsent"   not the list that was sealed, and not with an officer yet
--   "away"     a list is sealed, and this computer does not hold it
function Store.Delivery()
	local g = ns.G()
	if not g or not SealOn(g) then return nil end
	local me, seal = ns.Me(), Seal(g)
	local w = g.wish[me]
	if ns.IsOfficer(me) and ShownLists(g)[me] then return ShownLists(g)[me].by and "changed" or "held", ShownLists(g)[me].by or me end
	if not w or not w.items then return (seal.h and seal.h[me]) and "away" or "empty" end
	if #w.items == 0 then return "empty" end
	if w.by and w.byAt == seal.at then return "changed", w.by end
	local got = w.got and w.got.at == seal.at and w.got or nil
	if w.salt and seal.h and seal.h[me] == w.h then return got and "held" or "waiting", got and got.by or nil end
	return (got and got.late) and "late" or "unsent", got and got.by or nil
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

-- A name out of a message, as it is kept and shown: without the game's escape codes, which would draw an icon,
-- a color or a link where the name stands, without line breaks, and no longer than a name is
local function Name(text)
	if type(text) ~= "string" then return nil end
	return Cut((text:gsub("[|%c]", "")), 48)
end
Store.Name = Name

-- Rosters from the Recruiter keep a spec per wanted class; a row here has one spec
-- The spec of a place, spelled the way this addon spells it: a team brought over from the Recruiter may say
-- "Demonoligy" or "Beastmastery"
function Store.RowSpec(row)
	local specs, classes = type(row.s) == "table" and row.s or {}, type(row.c) == "table" and row.c or {}
	local class = row.pc or (#classes == 1 and classes[1]) or nil
	if type(row.sp) == "string" and row.sp ~= "" then return ns.SpecName(class, row.sp) end
	local spec = (row.pc and specs[row.pc]) or (#classes == 1 and specs[classes[1]]) or nil
	return type(spec) == "string" and ns.SpecName(class, spec) or nil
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

-- A player's place: in the main team when the player has one there, else in another team. The row, the team
-- and where in the team the place is.
function Store.PlaceOf(name)
	local list, main = Store.Teams()
	local row, team, at
	for _, t in ipairs(list) do
		for i, r in ipairs(t.rows) do
			if r.p == name and (not row or t.id == main) then row, team, at = r, t, i end
		end
	end
	return row, team, at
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
		local row = rows[i]
		local spec = Trim(text, 16)
		row.sp, row.s = spec and ns.SpecName(row.pc or (#row.c == 1 and row.c[1]) or nil, spec), {}
		Remember(row, true)
	end)
end

-- A guild member's class as the specs are listed by it, whatever the client's language
function Store.ClassOf(name)
	local m = ns.roster[name]
	if m and m.classFile then return m.classFile:sub(1, 1) .. m.classFile:sub(2):lower() end
	if m and m.class then return m.class end
	local known = ns.Share.Raider(name)
	return known and known.c or nil
end

-- The spec officers set for a player, from Officers, Members: kept by the player's name and put on every
-- place the player has, in every team, so the player is the same spec wherever they raid. "" clears it.
function Store.PlayerSpec(name, text)
	local g = ns.G()
	if not g or not ns.IsOfficer(ns.Me()) or type(name) ~= "string" or name == "" then return false end
	Reconcile(g)
	local spec = Trim(text, 16)
	spec = spec and ns.SpecName(Store.ClassOf(name), spec)
	local changed = false
	for _, team in ipairs(g.teams.list) do
		for _, row in ipairs(team.rows) do
			if row.p == name and Store.RowSpec(row) ~= spec then
				row.sp, row.s = spec, {}
				changed = true
			end
		end
	end
	if changed then Commit(g) end
	-- A guild member's class is the game's to tell; of a name from outside the guild the one kept stays
	local m, known = ns.roster[name], ns.Share.Raider(name)
	ns.Share.SetRaider(name, not (m and m.class) and known and known.c or nil, spec)
	return true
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

-- The window that edits every team at once names a row by its team and its number there, whatever team the
-- pages look at. What is the player's goes with the player: the classes, the spec and the raid lead. The role
-- is the row's and stays.
local CARRIED = { "p", "pc", "pl", "ld", "c", "s", "sp" }

-- A player dropped on another row: the two change rows, in one team or two. On an open row the player moves
-- there and the row left is open.
function Store.TeamSwap(fromId, i, toId, j)
	local g = ns.G()
	if not g or not ns.IsOfficer(ns.Me()) then return false end
	Reconcile(g)
	local a, b = TeamOf(g.teams, fromId), TeamOf(g.teams, toId)
	if not a or not b or not a.rows[i] or not b.rows[j] or (a == b and i == j) then return false end
	if not a.rows[i].p and not b.rows[j].p then return false end
	a.rows = CleanRows(a.rows)
	if b ~= a then b.rows = CleanRows(b.rows) end
	local x, y = a.rows[i], b.rows[j]
	for _, key in ipairs(CARRIED) do x[key], y[key] = y[key], x[key] end
	Commit(g)
	return true
end

-- A guild member without a row put on one. One who has a row already changes rows, as above; whoever was on
-- the row is without one.
function Store.TeamPut(name, id, j)
	local g = ns.G()
	if not g or not ns.IsOfficer(ns.Me()) or type(name) ~= "string" then return false end
	Reconcile(g)
	local team = TeamOf(g.teams, id)
	if not team or not team.rows[j] or team.rows[j].p == name then return false end
	for _, t in ipairs(g.teams.list) do
		for k, row in ipairs(t.rows) do
			if row.p == name then return Store.TeamSwap(t.id, k, id, j) end
		end
	end
	team.rows = CleanRows(team.rows)
	local here = team.rows[j]
	local held = here.p ~= nil
	Remember(here)
	local m = ns.roster[name]
	here.p, here.pc, here.pl, here.ld = name, m and m.class or nil, m and m.level or nil, nil
	Bring(here, held)
	Commit(g)
	return true
end

-- A player taken off the teams: the row stays, open
function Store.TeamTake(id, j)
	local g = ns.G()
	if not g or not ns.IsOfficer(ns.Me()) then return false end
	Reconcile(g)
	local team = TeamOf(g.teams, id)
	if not team or not team.rows[j] or not team.rows[j].p then return false end
	team.rows = CleanRows(team.rows)
	local row = team.rows[j]
	Remember(row)
	row.p, row.pc, row.pl, row.ld = nil, nil, nil, nil
	Commit(g)
	return true
end

-- How many places the team being looked at has over a whole ten, twenty or forty: the ones Add row put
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

-- Every place of the team emptied and kept, as Clear row does one at a time: the roles and the rows stay
function Store.RaidClearAll()
	return Edit(function(rows)
		if #rows == 0 then return false end
		for _, row in ipairs(rows) do
			Remember(row)
			row.p, row.pc, row.pl, row.ld, row.sp, row.c, row.s = nil, nil, nil, nil, nil, {}, {}
		end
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
			for class, spec in pairs(row.s or {}) do specs[class] = ns.SpecName(class, spec) end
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
-- Recruiter's teams come over only when an officer asks for them, through this call.
_G.LeatherGearSolidImportRecruiter = function()
	return Store.ImportRecruiter()
end

-- Options ------------------------------------------------------------------
-- What the officers can change for the whole guild without a new version of the addon: one record, the newest
-- wins. A key this version does not know is kept and passed on as it came, so a later version can add one and
-- have it reach everyone, also through those who have not updated yet.
--   first  true: number 1 is won once. false: after it the next item is number 1 again.
--   tie    "roll": the same number is rolled for. "loot": whoever has had the least loot wins it, and only
--          those level in that too roll.
--   mv     the version the officers ask everyone to run at least
local OPT_KEYS, OPT_TEXT = 24, 160
local OPT_DEFAULT = { first = true, tie = "roll" }

local function Opts(g)
	if type(g.opts) ~= "table" or type(g.opts.v) ~= "table" then g.opts = { t = 0, by = "", v = {} } end
	return g.opts
end

local function CleanOpts(values)
	local out, keys = {}, {}
	if type(values) ~= "table" then return out end
	for key in pairs(values) do
		if type(key) == "string" and #key >= 1 and #key <= 12 and not key:find("[^%w_]") then keys[#keys + 1] = key end
	end
	table.sort(keys)
	for i = 1, math.min(#keys, OPT_KEYS) do
		local v = values[keys[i]]
		if type(v) == "string" then v = Trim(v, OPT_TEXT) end
		if type(v) == "boolean" or type(v) == "number" or type(v) == "string" then out[keys[i]] = v end
	end
	return out
end

-- An option as the officers set it, or as the addon has it by itself
function Store.Opt(key)
	local g = ns.G()
	local v = g and Opts(g).v[key]
	if v == nil then return OPT_DEFAULT[key] end
	return v
end

local function OptsMessage(g)
	local o = Opts(g)
	Heard("O", "opts", o.t)
	return { k = "O", t = o.t, by = o.by, v = o.v }
end

-- nil takes the option away: it is as the addon has it by itself again
function Store.SetOpt(key, value)
	local g, me = ns.G(), ns.Me()
	if not g or not ns.IsOfficer(me) or type(key) ~= "string" then return false end
	local o = Opts(g)
	if o.v[key] == value then return true end
	o.v[key] = value
	o.v, o.by = CleanOpts(o.v), me
	Touch(o)
	gotIndex = nil
	Comm.Send(OptsMessage(g))
	ns.Fire("SETTINGS")
	ns.Fire("WISH")
	ns.Fire("OPTIONS")
	return true
end

-- How loot is handed out, as the options have it now: one line a rule
function Store.Rules()
	local lines = {
		"A wishlist is its owner's alone. Once the lists are locked, the officers see them too.",
		"Among the players in the raid, the lowest wishlist number wins the item.",
		Store.Opt("tie") == "loot" and "On the same number, whoever has received the fewest items wins. Level in that too, those players /roll 100."
			or "On the same number, those players /roll 100 and the highest roll wins.",
		"An item you receive leaves its number empty. The rest keep their numbers: nothing moves up.",
		"A number is won once. Empty numbers are filled again when the officers unlock the lists for a new wishlist.",
	}
	return lines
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
local RECORDS = { W = true, A = true, C = true, S = true, R = true, T = true, ZS = true, X = true, O = true }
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
	if fresh == true then
		CatchUp(ANSWER)
		Store.helloAt = Store.helloAt or GetTime()
	end
	-- A lock time that came the way an addon of before reads it is said again the way it does not
	local s = g.settings
	if s.lockAt and not s.lock and not s.lt and ns.IsOfficer(ns.Me()) then
		Touch(s)
		s.lt = true
		Comm.Send(SettingsMessage(g))
	end
	-- A list kept from before the hashes is told as one from now on
	local own = g.wish[ns.Me()]
	if own and own.items and not own.h then
		Touch(own)
		Rehash(own, ns.Me())
	end
	KeepOwn(g)
	Reveal(g)
	Store.AutoLock()
	TidyUnsure(g)
	local w = {}
	for name, list in pairs(Store.Wishers()) do w[name] = list.t end
	local an, at = Digest(g.awards)
	local cn, ct = Digest(g.catalog)
	local message = { k = "H", v = ns.VERSION, w = w, an = an, at = at, cn = cn, ct = ct, s = g.settings.t, sr = g.settings.rt or 0, r = g.raid and g.raid.t or 0, tm = Teams(g).t, ss = Seal(g).t, o = Opts(g).t }
	-- A member also says what it holds with the unconfirmed counted in, for other members to compare with.
	-- Officers compare with the confirmed alone, so nothing made up can keep an officer from handing over.
	if not ns.IsOfficer(ns.Me()) then message.hn, message.ht = Digest(AwardsHeld(g)) end
	if SealOn(g) then
		-- la: an officer has said it holds our list under this seal. nl: a list of ours is sealed and this
		-- computer does not hold it.
		local seal = Seal(g)
		if own and own.got and own.got.at == seal.at then message.la = seal.at end
		if seal.h and seal.h[ns.Me()] and not (own and own.items) then message.nl = true end
	end
	-- ap: how many of the numbers of this character's own awards are held here
	local me, ap = ns.Me(), 0
	for id in pairs(type(g.won) == "table" and g.won or {}) do
		if id:match("%-([^%-]+)$") == me then ap = ap + 1 end
	end
	message.ap = ap
	for _, part in ipairs(Store.helloParts) do part(g, message) end
	Comm.Send(message)
	if fresh == true then ns.After(8, Comm.Probe) end
	Store.ListsHello()
	Store.NumbersHello()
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

-- Whose hash we may say: our own, and any as an officer
function Store.MaySayWish(g, name)
	local w = g.wish[name]
	return w ~= nil and (name == ns.Me() or (w.h ~= nil and ns.IsOfficer(ns.Me())))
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

-- The options are an officer's word, so only an officer says them
local function OfferOpts(g)
	Offer("O", function()
		if Opts(g).t == 0 or not ns.IsOfficer(ns.Me()) then return {} end
		return { { id = "opts", t = g.opts.t } }
	end, function() return g.opts.t > 0 and OptsMessage(g) end, 1)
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
	g.peers[sender] = { v = (tostring(m.v or "?"):gsub("[^%w%.%-]", "")):sub(1, 16), t = ns.Now() }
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
	-- A newer lock or seal than ours is out there: remembered, so the lists are not locked here on old news
	if newer.g ~= g then newer.g, newer.s, newer.ss, newer.at = g, 0, 0, nil end
	if Sane(lock) and lock > g.settings.t and lock > newer.s then newer.s, newer.at = lock, GetTime() end
	if lock > g.settings.t or (ranks and ranks > rt and ns.IsOfficer(sender)) then ask.s = true end
	if lock < g.settings.t or (ranks and ranks < rt and ns.IsOfficer(ns.Me())) then OfferSettings(g) end
	local r, mine = tonumber(m.r) or 0, g.raid and g.raid.t or 0
	if r > mine then ask.r = true elseif r < mine then OfferRaid(g) end
	-- A guildmate on a version from before there were teams says nothing about them
	local tm, teams = tonumber(m.tm), Teams(g)
	if tm and tm > teams.t then ask.tm = true elseif tm and tm < teams.t then OfferTeams(g) end
	-- A guildmate on a version from before the lists were sealed says nothing about the seal
	local sl = tonumber(m.ss)
	if sl and Sane(sl) and sl > Seal(g).t and sl > newer.ss then newer.ss, newer.at = sl, GetTime() end
	if sl and sl > Seal(g).t then ask.ss = true elseif sl and sl < Seal(g).t then OfferSeal(g) end
	-- A guildmate on a version from before the options says nothing about them
	local o = tonumber(m.o)
	if o and o > Opts(g).t then ask.o = true elseif o and o < Opts(g).t then OfferOpts(g) end
	GreetLists(g, sender, theirs[sender], m)
	GreetNumbers(g, sender, m)
	for _, handler in ipairs(Store.helloHandlers) do handler(g, m, ask, sender) end
	if ask.w or ask.a or ask.c or ask.s or ask.r or ask.tm or ask.ss or ask.x or ask.o then
		ns.After(0.5 + math.random() * 2, function()
			if ask.w then
				-- Drop what arrived while we waited
				local still = {}
				for _, name in ipairs(ask.w) do
					if not g.wish[name] or g.wish[name].t < theirs[name] then still[#still + 1] = name end
				end
				ask.w = #still > 0 and still or nil
			end
			if ask.w or ask.a or ask.c or ask.s or ask.r or ask.tm or ask.ss or ask.x or ask.o then Comm.Send(ask) end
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
	if m.ss then OfferSeal(g) end
	if m.o then OfferOpts(g) end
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
	-- Only a hash is taken here. A list in the open, as an addon of before sent it, is neither read nor kept.
	local h = type(m.h) == "string" and #m.h == 32 and not m.h:find("%X") and m.h or nil
	if not h then return end
	local mine = g.wish[name]
	-- Our own list as we hold it is the truth, whoever says otherwise. Where it is not held here, what is said
	-- of it is believed as of anyone's list: from its owner or from an officer.
	local own = name == ns.Me() and mine ~= nil and mine.t > 0 and mine.items ~= nil
	-- Of our own list too: a member's word about it is not answered, or any member could have us say it again
	-- and again under a stamp of their choosing
	if sender ~= name and not ns.IsOfficer(sender) then return end
	heardWish[name], heardWishAt[name] = math.max(heardWish[name] or 0, t), GetTime()
	if own then
		-- Someone passed on a copy of our own hash. Ours is the truth, so answer a wrong copy with a newer stamp
		if t >= mine.t and h ~= mine.h then
			mine.t = t + 1
			SendWish(g, name)
		elseif t > mine.t then
			mine.t = t
		end
		return
	end
	-- A list another character of this account wrote here: it is held whole, and what the guild is told of it
	-- does not take its place
	if mine and mine.items then return end
	if mine and mine.t >= t then return end
	-- Past the lock time a list counts as it stood before it. One we were online to hear at its own time
	-- does not turn up later.
	local at = g.settings.lockAt
	if at and not g.settings.lock and ns.Now() >= at and (t >= at or (mine and t >= online and ns.Now() > at + LATE)) then return end
	local count = type(m.i) == "table" and #m.i or tonumber(m.c) or 0
	g.wish[name] = { t = t, h = h, c = math.max(0, math.min(ns.MAX_WISH, math.floor(count))) }
	-- Under the seal, news of a list that is not the sealed one: an officer asks its owner for it
	if SealOn(g) and ns.IsOfficer(ns.Me()) and not (Seal(g).h and Seal(g).h[name] == h) then
		ns.Debounce("asklists", 3, function() AskLists(g) end)
	end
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
			local record = { id = id, t = r.t, at = tonumber(r.at) or r.t, item = r.item, to = Name(r.to), by = Name(r.by), x = r.x == true or nil }
			if Store.Trusted(r.by, sender) then
				Heard("A", id, r.t)
				if not have or have.t < r.t then
					g.awards[id] = record
					changed = true
				end
				-- An officer's addon of before says the wishlist number with the award, to the whole guild: it is
				-- not kept with the award here
				if r.p ~= nil then KeepNumber(g, record, r.p) end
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
		-- An item is a whole number, as the game numbers them
		if type(r) == "table" and type(r.i) == "number" and r.i == math.floor(r.i) and r.i > 0 and r.i < 2147483648 and Sane(r.t) then
			Heard("C", r.i, r.t)
			local have = g.catalog[r.i]
			if have then
				-- Two who learned the same drop on their own settle on one stamp, or they would ask each other forever
				if r.t > have.t then have.t = r.t end
			-- Room for the loot of many raids to come, and a ceiling against a list made up to fill memory
			elseif n < 1500 then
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
			s.rt, s.rby, s.rank, s.manual = rt, Name(rby), rank, m.manual == true or nil
			changed = true
		end
	end
	-- Any officer may lock and unlock
	if Sane(m.t) and m.t > 0 and Store.Trusted(m.by, sender) then
		Heard("S", "lock", m.t)
		local by = Name(m.by)
		-- Two officers in the same second each hold their own, and neither is the newer: the one whose name
		-- sorts last is taken by everyone
		if m.t > s.t or (m.t == s.t and by > (s.by or "")) then
			-- The lock time as this version says it, or as one of before does
			local at = tonumber(m.lt) or tonumber(m.la)
			s.t, s.by, s.lock, s.lockAt = m.t, by, m.lock == true, at and at > 0 and math.floor(at) or nil
			-- Said the way an addon of before reads: an officer here says it again in a way it does not
			s.lt = (m.la == nil or s.lockAt == nil) or nil
			changed = true
		end
	end
	if changed then
		Reveal(g)
		ReplayAsks(g)
		ns.Fire("SETTINGS")
	end
end

-- The seal is an officer's word and is taken from an officer only
local function OnSeal(g, m, sender)
	if not Sane(m.t) or m.t <= 0 or not Store.Trusted(m.by, sender) then return end
	Heard("Z", "seal", m.t)
	local seal, by = Seal(g), Name(m.by)
	-- Two officers who sealed in the same second: the one whose name sorts last is taken by everyone
	if m.t < seal.t or (m.t == seal.t and by <= (seal.by or "")) then return end
	local on = m.on == true
	local hashes = {}
	if on then
		for name, h in pairs(type(m.h) == "table" and m.h or {}) do
			if type(name) == "string" and #name <= 48 and type(h) == "string" and #h == 32 and not h:find("%X") then hashes[name] = h end
		end
	end
	-- A seal over a seal that stood: what was shown under that one is looked at again under this one
	local before = on and SealOn(g) and g.shown or nil
	g.seal = { t = m.t, by = by, on = on, at = tonumber(m.at) or m.t, h = on and hashes or nil }
	g.shown, g.late = nil, nil
	if on then CarryOver(g, before) end
	Reveal(g)
	if on then
		ReplayAsks(g)
		ns.After(2 + math.random() * 4, function() AskLists(g) end)
		ns.After(20 + math.random() * 10, Store.ListsHello)
	end
	ns.Fire("WISH")
	ns.Fire("SETTINGS")
end

local function OnOpts(g, m, sender)
	if not Sane(m.t) or m.t <= 0 or not Store.Trusted(m.by, sender) then return end
	Heard("O", "opts", m.t)
	local o, by = Opts(g), Name(m.by)
	-- Two officers in the same second: the one whose name sorts last is taken by everyone
	if m.t < o.t or (m.t == o.t and by <= (o.by or "")) then return end
	g.opts = { t = m.t, by = by, v = CleanOpts(m.v) }
	gotIndex = nil
	ns.Fire("SETTINGS")
	ns.Fire("WISH")
	ns.Fire("OPTIONS")
end

local function OnRaid(g, m, sender)
	if not Sane(m.t) or not Store.Trusted(m.by, sender) then return end
	Heard("R", "raid", m.t)
	if m.t <= (g.raid and g.raid.t or 0) then return end
	g.raid = { t = m.t, by = Name(m.by), name = type(m.n) == "string" and m.n:sub(1, 40) or "Raid", rows = CleanRows(m.rows) }
	Reconcile(g)
	ns.Fire("RAID")
end

local function OnTeams(g, m, sender)
	if not Sane(m.t) or not Store.Trusted(m.by, sender) then return end
	Heard("T", "teams", m.t)
	local teams = Teams(g)
	-- Two officers who changed the teams in the same second each hold their own, and neither is the newer:
	-- the one whose name sorts last is taken by everyone, the two of them included
	if m.t < teams.t or m.t == 0 or (m.t == teams.t and Name(m.by) <= (teams.by or "")) then return end
	local list = {}
	for i, team in ipairs(type(m.list) == "table" and m.list or {}) do
		if type(team) == "table" then list[#list + 1] = { id = team.id, name = team.n, raid = team.r, rows = team.rows } end
	end
	list = CleanTeams(list)
	if #list == 0 then return end
	-- From the guild, so not the Recruiter's own: false, never the stamp of an import
	g.teams = { t = m.t, by = Name(m.by), main = m.main, list = list, fromRecruiter = false, ui = m.ui == true or nil }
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

-- Lists under the seal ------------------------------------------------------------
-- A list itself never goes to the guild. Under the seal an officer asks for the lists it lacks, each owner
-- whispers their own to the officer who asked, and officers pass them on among themselves: on the officers'
-- channel where the game keeps that to the officers, by whisper where it does not. An officer's change to a
-- list is whispered to its owner. So a member's addon is sent no list but its own, and keeps none: what is
-- not on a computer cannot be read there.
local heardList = {}

local function ListMessage(g, name, s)
	return { k = "WL", at = Seal(g).at, n = name, t = s.t, i = s.items, x = s.salt, by = s.by }
end

-- Who a whisper for a guildmate goes to: the name with its server, as the member list has it
local function WhisperName(name)
	local m = ns.roster[name]
	return m and type(m.full) == "string" and m.full or nil
end

local function Whisper(message, name, line)
	local to = WhisperName(name)
	if to then Comm.Send(message, line or 2, "WHISPER", to) end
end

-- The other officers who are online. One without the addon hears nothing of a whisper between addons.
local function OfficersOn()
	local out, me = {}, ns.Me()
	for name, m in pairs(ns.roster) do
		if name ~= me and m.online and ns.IsOfficer(name) then out[#out + 1] = name end
	end
	table.sort(out)
	return out
end

-- What only the officers may hear. On their own channel where the game keeps that to them. Where officer chat
-- is read further down the ranks, or the game does not say by whom, it is whispered to each officer who is on.
local function ToOfficers(g, message, line)
	if ns.OfficerChannelPrivate() then return Comm.Send(message, line, "OFFICER") end
	for _, name in ipairs(OfficersOn()) do Whisper(message, name, line) end
end

-- Lists that are not the ones sealed: changed before the lock at a time the officer who locked had not heard
-- of, or never heard of at all. They wait here, on an officer's computer, for an officer to take or to leave.
-- no: the ones an officer left, by the stamp of the list that was left.
function LateLists(g)
	if type(g.late) ~= "table" or g.late.at ~= Seal(g).at then g.late = { at = Seal(g).at, l = {}, no = {} } end
	return g.late
end

-- An officer asks for the lists it lacks: by name while they are few, else everyone's
function AskLists(g)
	local me = ns.Me()
	if not SealOn(g) or not ns.IsOfficer(me) then return end
	local lists, late, sealed, names, seen = ShownLists(g), LateLists(g), Seal(g).h or {}, {}, {}
	local function Want(name)
		if name ~= me and not seen[name] and not lists[name] and not late.l[name] and not late.no[name] and ns.roster[name] then
			seen[name] = true
			names[#names + 1] = name
		end
	end
	for name in pairs(sealed) do Want(name) end
	-- And those the guild knows to have a list that is not the one sealed
	for name, w in pairs(g.wish) do
		if (w.c or 0) > 0 and w.h and sealed[name] ~= w.h then Want(name) end
	end
	if #names == 0 then return end
	table.sort(names)
	Comm.Send(#names > 12 and { k = "LQ", at = Seal(g).at, all = true } or { k = "LQ", at = Seal(g).at, n = names })
end

-- Our own list to the officer who asked. The one that gives the sealed hash is shown as that. Any other is
-- handed over as late: changed before the lock at a time the officer who locked had not heard of, or never
-- heard of at all. It is an officer's to take into the lock or to leave. A list an officer changed under
-- this lock is with the officers already.
local function ShowTo(g, officer, wait)
	local me, at = ns.Me(), Seal(g).at
	ns.After(1 + math.random() * wait, function()
		local w, seal = g.wish[me], Seal(g)
		if not SealOn(g) or seal.at ~= at or not w or not w.items or not ns.IsOfficer(officer) then return end
		if w.salt and seal.h and seal.h[me] == w.h then
			Whisper({ k = "WL", at = at, n = me, t = w.t, i = w.items, x = w.salt }, officer)
		elseif #w.items > 0 and not (w.by and w.byAt == at) then
			Whisper({ k = "WL", at = at, n = me, t = w.t, i = w.items, late = true }, officer)
		end
	end)
end

-- A question about a seal that has not reached us yet waits for it a while: whoever was away when the
-- lists were locked is asked for their list before they have heard of the lock
local askedEarly = {}

local function OnListAsk(g, m, sender)
	if not ns.IsOfficer(sender) then return end
	if not SealOn(g) or m.at ~= Seal(g).at then
		askedEarly[sender] = { m = m, till = GetTime() + 90 }
		return
	end
	local me, mine = ns.Me(), m.all == true
	for _, name in pairs(type(m.n) == "table" and m.n or {}) do
		if name == me then mine = true end
	end
	if mine then ShowTo(g, sender, m.all == true and 15 or 4) end
end

function ReplayAsks(g)
	if not SealOn(g) then return end
	local early = askedEarly
	askedEarly = {}
	for sender, e in pairs(early) do
		if GetTime() < e.till and e.m.at == Seal(g).at then OnListAsk(g, e.m, sender) end
	end
end

-- An officer's change to a list, whispered to its owner. back: to a computer that says it does not hold the list
local function GiveEdit(g, name, back)
	local s = SealOn(g) and ns.IsOfficer(ns.Me()) and ShownLists(g)[name]
	local m = ns.roster[name]
	if not s or not s.by or name == ns.Me() or not m or not m.online then return end
	local message = ListMessage(g, name, s)
	message.back = back or nil
	Whisper(message, name)
end

-- The list as it was sealed, back to its owner on a computer that does not hold it
local function GiveBack(g, name)
	local s = SealOn(g) and ns.IsOfficer(ns.Me()) and ShownLists(g)[name]
	if not s or s.by or not s.salt or name == ns.Me() then return end
	local message = ListMessage(g, name, s)
	message.back = true
	Whisper(message, name)
end

function SendEdit(g, name)
	local s = SealOn(g) and ns.IsOfficer(ns.Me()) and ShownLists(g)[name]
	if not s or not s.by then return end
	heardList[name] = { t = s.t, at = GetTime() }
	ToOfficers(g, ListMessage(g, name, s))
	GiveEdit(g, name)
end

-- A member asks for their own list back: their computer does not hold it
local function OnListBack(g, m, sender)
	if not SealOn(g) or m.at ~= Seal(g).at or not ns.IsOfficer(ns.Me()) then return end
	local s = ShownLists(g)[sender]
	if not s then return end
	local at = Seal(g).at
	ns.After(2 + math.random() * 6, function()
		if not SealOn(g) or Seal(g).at ~= at then return end
		if s.by then GiveEdit(g, sender, true) else GiveBack(g, sender) end
	end)
end

-- The owner is told that an officer has the list. late: not as part of the lock, it waits for an officer.
local function Ack(g, name, late)
	if name == ns.Me() then return end
	Whisper({ k = "LA", at = Seal(g).at, late = late or nil }, name)
end

local function OnAck(g, m, sender)
	if not SealOn(g) or m.at ~= Seal(g).at or not ns.IsOfficer(sender) then return end
	local w = g.wish[ns.Me()]
	if not w or not w.items then return end
	w.got = { at = Seal(g).at, by = sender, late = m.late == true or nil }
	ns.Fire("WISH")
end

-- A list arrives: whispered by its owner, whispered to its owner by an officer who changed it, or passed
-- on by an officer. The game says who sent it and how; nothing else is believed.
local function OnList(g, m, sender, officers)
	local name, t, me = m.n, m.t, ns.Me()
	if type(name) ~= "string" or #name > 48 or not Sane(t) or type(m.i) ~= "table" then return end
	if not SealOn(g) or m.at ~= Seal(g).at then return end
	local seal, items = Seal(g), CleanItems(m.i)
	local by = type(m.by) == "string" and Store.Trusted(m.by, sender) and Name(m.by) or nil
	local salt = type(m.x) == "string" and #m.x <= 24 and m.x or nil
	local sealed = seal.h and seal.h[name]
	if name == me and ns.IsOfficer(sender) then
		local mine = g.wish[me]
		if by and by ~= me then
			-- Our own list as an officer changed it under the lock: it is ours from now on. A computer that does
			-- not hold the list takes it whatever its stamp.
			if not mine or mine.t < t or not mine.items then
				g.wish[me] = { t = t, items = items, by = by, byAt = seal.at, under = true }
				Rehash(g.wish[me], me)
				ns.Fire("WISH")
				ns.Debounce("wish" .. me, 2, function() SendWish(g, me) end)
			end
		elseif not by and m.back == true and (not mine or not mine.items) and salt and sealed and HashOf(me, items, salt) == sealed then
			-- Our own list as it was sealed, handed back to a computer that does not hold it: it gives the sealed
			-- hash, so it is that list and no other
			g.wish[me] = { t = t, items = items, salt = salt, h = sealed, c = #items, under = true, got = { at = seal.at, by = sender } }
			ns.Fire("WISH")
		end
	end
	if not ns.IsOfficer(me) then return end
	-- Taken from the list's owner, or from an officer passing it on
	local fromOfficer = ns.IsOfficer(sender)
	if officers then
		if not fromOfficer then return end
		local e = heardList[name]
		if not e or t >= e.t then heardList[name] = { t = t, at = GetTime() } end
	elseif sender ~= name and not fromOfficer then
		return
	end
	if ns.rosterReady and not ns.roster[name] then return end
	local lists = ShownLists(g)
	local have = lists[name]
	if by then
		if have and have.t >= t then return end
		lists[name] = { t = t, items = items, by = by }
		seal.eby = by
		LateLists(g).l[name] = nil
	elseif m.late == true then
		-- Not the sealed list: from its owner alone, and only where no list counts for that member yet
		local late = LateLists(g)
		if sender ~= name or have or #items == 0 or late.no[name] == t then return end
		local had = late.l[name]
		Ack(g, name, true)
		if had and had.t >= t then return end
		late.l[name] = { t = t, items = items, got = ns.Now() }
	else
		if not salt or not sealed or HashOf(name, items, salt) ~= sealed then return end
		if sender == name then Ack(g, name) end
		if have then return end
		lists[name] = { t = t, items = items, salt = salt }
		LateLists(g).l[name] = nil
	end
	ns.Fire("WISH")
end

-- The lists that wait for an officer, by name: { t, items, got }
function Store.Late()
	local g = ns.G()
	if not g or not SealOn(g) or not ns.IsOfficer(ns.Me()) then return {} end
	return LateLists(g).l
end

-- An officer takes a late list into the lock: from then on it is that member's list, as an officer's change
function Store.TakeLate(name)
	local g = ns.G()
	if not g or not SealOn(g) or not ns.IsOfficer(ns.Me()) then return false end
	local late = LateLists(g)
	local l = late.l[name]
	if not l or ShownLists(g)[name] then return false end
	ShownLists(g)[name] = { t = l.t, items = CopyItems(l.items) }
	late.l[name] = nil
	Changed(g, name)
	return true
end

-- Or leaves it: that member has no list under this lock, and is not asked for that one again
function Store.LeaveLate(name)
	local g = ns.G()
	if not g or not SealOn(g) or not ns.IsOfficer(ns.Me()) then return false end
	local late = LateLists(g)
	local l = late.l[name]
	if not l then return false end
	late.no[name], late.l[name] = l.t, nil
	ns.Fire("WISH")
	return true
end

-- A new seal over one that stood: the lists shown under the old one that give the new one's hashes are still
-- the lists, and so is what an officer changed. Two officers who each locked the lists while they could not
-- hear each other end up with one seal, and nothing shown under the other is thrown away for it.
function CarryOver(g, before)
	if type(before) ~= "table" or type(before.l) ~= "table" or not SealOn(g) or not ns.IsOfficer(ns.Me()) then return end
	local seal, lists = Seal(g), ShownLists(g)
	for name, s in pairs(before.l) do
		local h = seal.h and seal.h[name]
		if not lists[name] and type(s.items) == "table" and (s.by or (h and s.salt and HashOf(name, s.items, s.salt) == h)) then lists[name] = s end
	end
end

-- Officers tell each other which lists they hold, and pass on what the other lacks. to: one officer alone,
-- by whisper.
local function SayLists(g, to)
	if not SealOn(g) or not ns.IsOfficer(ns.Me()) then return end
	local n = {}
	for name, s in pairs(ShownLists(g)) do n[name] = s.t end
	local message = { k = "LH", at = Seal(g).at, n = n }
	if to then Whisper(message, to) else ToOfficers(g, message, 2) end
end

function Store.ListsHello()
	local g = ns.G()
	if not g or not SealOn(g) or not ns.IsOfficer(ns.Me()) then return end
	SayLists(g)
	ns.After(3 + math.random() * 4, function() AskLists(g) end)
end

local function OnListsHello(g, m, sender)
	if not SealOn(g) or m.at ~= Seal(g).at or not ns.IsOfficer(ns.Me()) or not ns.IsOfficer(sender) then return end
	local theirs, rest, asked, at = type(m.n) == "table" and m.n or {}, {}, GetTime(), 1
	local mine, behind = ShownLists(g), false
	for name, s in pairs(mine) do
		if s.t > (tonumber(theirs[name]) or -1) then rest[#rest + 1] = name end
	end
	-- They hold what is lacking here: told what is held here, they pass it on. Once in a while at most.
	for name, t in pairs(theirs) do
		if type(name) == "string" and type(t) == "number" and (not mine[name] or mine[name].t < t) then behind = true end
	end
	if behind and GetTime() - (heardList.said or -100) > 20 then
		heardList.said = GetTime()
		ns.After(2 + math.random() * 3, function() SayLists(g, not ns.OfficerChannelPrivate() and sender or nil) end)
	end
	if #rest == 0 then return end
	local seal = Seal(g).at
	ns.After(1.5 + math.random() * 4, function()
		Comm.Send(function()
			-- On the officers' channel every officer hears it, and what one has said since the question the next
			-- leaves out. A whisper is heard by the one who asked alone.
			local open = ns.OfficerChannelPrivate()
			while rest[at] do
				local name = rest[at]
				at = at + 1
				local s = SealOn(g) and Seal(g).at == seal and ShownLists(g)[name]
				local e = open and heardList[name]
				if s and not (e and e.at >= asked and e.t >= s.t) then
					if open then
						heardList[name] = { t = s.t, at = GetTime() }
						return ListMessage(g, name, s), "OFFICER"
					end
					local to = WhisperName(sender)
					if not to then return nil end
					return ListMessage(g, name, s), "WHISPER", to
				end
			end
			return nil
		end, 2)
	end)
end

-- A member says hello: an officer hands over a change to that member's list they have not got, hands the list
-- back to a computer that does not hold it, says that the list is here, or asks for the list it still lacks
function GreetLists(g, sender, stamp, m)
	if not SealOn(g) or not ns.IsOfficer(ns.Me()) then return end
	m = type(m) == "table" and m or {}
	local seal, late = Seal(g), LateLists(g)
	local s = ShownLists(g)[sender]
	local function Soon(fn) ns.After(2 + math.random() * 6, function() if SealOn(g) and Seal(g).at == seal.at then fn() end end) end
	-- An officer says hello: told what is held here, they pass on what is lacking here and are passed the rest
	if ns.IsOfficer(sender) then ns.Debounce("listshello" .. sender, 4 + math.random() * 4, function() SayLists(g, not ns.OfficerChannelPrivate() and sender or nil) end) end
	if s and s.by and s.by ~= sender and ((tonumber(stamp) or 0) < s.t or m.nl == true) then
		Soon(function() GiveEdit(g, sender, m.nl == true) end)
	elseif s and m.nl == true then
		Soon(function() GiveBack(g, sender) end)
	elseif s or late.l[sender] then
		if m.la ~= seal.at then Soon(function() Ack(g, sender, ShownLists(g)[sender] == nil) end) end
	elseif ((seal.h and seal.h[sender]) or (g.wish[sender] and (g.wish[sender].c or 0) > 0)) and not late.no[sender] then
		ns.Debounce("asklists", 3, function() AskLists(g) end)
	end
end

-- No list but this player's own is kept, and none of the shown ones where no officer sits. A list is written
-- here only by the character it belongs to, and every character that has logged in here is known (Mine). What
-- else is found with a list in it is what an addon of before left of another member's, and goes.
function KeepOwn(g)
	local me, mine = ns.Me(), Mine(g)
	-- From before the characters were known: a list with its salt, in a guild whose lists were never shown, was
	-- written here, since nobody is told another's salt before a lock. So was the list of a character this
	-- one names as its main, or that names this one.
	local never = Seal(g).t == 0
	local main = ns.db and ns.db.ui and ns.db.ui.main
	for name, w in pairs(g.wish) do
		if name ~= me and (w.items or w.salt) then
			local profile = g.profiles and g.profiles[name]
			if mine[name] or (never and w.items and w.salt) or name == main or (profile and profile.main == me) then
				mine[name] = true
			else
				w.c = w.c or (w.items and #w.items) or 0
				w.items, w.salt, w.by, w.shown, w.under = nil, nil, nil, nil, nil
				if not w.h then g.wish[name] = nil end
			end
		end
	end
	if g.seal then g.seal.l = nil end
	-- The wishlist number an addon of before left with an award goes where it may be known, and off the award
	for _, a in pairs(g.awards) do
		if a.p ~= nil then
			KeepNumber(g, a, a.p)
			a.p = nil
		end
	end
	for _, a in pairs(g.unsure or {}) do a.p = nil end
	-- The shown lists go with their seal, and from a computer where no officer sits, as do the numbers the
	-- officers hold. That is acted on only once it is certain: the whole member list read, and the game having
	-- said who the officers are. A guess made in the first seconds after logging in would throw away what an
	-- officer holds.
	local none = ns.rosterWhole and ns.RankKnown() and not OfficerHere(g)
	if not SealOn(g) or none then g.shown, g.late = nil, nil end
	if none then g.prio = nil end
end
Store.KeepOwn = KeepOwn

-- Wishlist numbers of awards ---------------------------------------------------------
-- The number an award was made on never goes to the guild. The officer who made the award tells the other
-- officers, the way the lists go between them, and whispers the player their own. Officers say to each other
-- how many they hold and the newest, and whoever holds more passes them on. A player who was away is told
-- their own when they are back.
local NUMBER_BATCH = 12
local saidNumbers = -100

local function NumberMessage(g, ids)
	local r = {}
	for _, id in ipairs(ids) do
		local e = g.prio and g.prio[id]
		if e then r[#r + 1] = { id = id, t = e.t, p = e.p } end
	end
	return { k = "PT", r = r }
end

-- The player an award went to, as its name ends: time, item, player
local function AwardTo(id)
	return id:match("%-([^%-]+)$")
end

function TellNumbers(g, ids)
	if not ns.IsOfficer(ns.Me()) then return end
	ToOfficers(g, NumberMessage(g, ids))
	for _, id in ipairs(ids) do
		local to = AwardTo(id)
		local m = to and ns.roster[to]
		if m and m.online and to ~= ns.Me() and g.prio[id] then Whisper(NumberMessage(g, { id }), to) end
	end
end

local function OnNumbers(g, m, sender)
	if not ns.IsOfficer(sender) or type(m.r) ~= "table" then return end
	local officer, mine, changed = ns.IsOfficer(ns.Me()), Mine(g), false
	for _, r in pairs(m.r) do
		if type(r) == "table" and type(r.id) == "string" and #r.id <= 80 and Sane(r.t) and type(r.p) == "number" and r.p >= 1 and r.p <= ns.MAX_WISH + 1 then
			local p = math.floor(r.p)
			if officer and not Prios(g)[r.id] then
				Prios(g)[r.id] = { t = r.t, p = p }
				changed = true
			end
			-- An award to a character of this account: its number is this player's own to know
			local to = AwardTo(r.id)
			if to and mine[to] and Won(g)[r.id] ~= p then
				Won(g)[r.id] = p
				changed = true
			end
		end
	end
	if changed then
		gotIndex = nil
		ns.Fire("AWARDS")
		ns.Fire("WISH")
	end
end

local function SayNumbers(g, to)
	if not ns.IsOfficer(ns.Me()) then return end
	local n, newest = 0, 0
	for _, e in pairs(Prios(g)) do
		n = n + 1
		if e.t > newest then newest = e.t end
	end
	local message = { k = "PH", n = n, t = newest }
	if to then Whisper(message, to) else ToOfficers(g, message, 2) end
end

function Store.NumbersHello()
	local g = ns.G()
	if g and ns.IsOfficer(ns.Me()) then SayNumbers(g) end
end

local function OnNumbersHello(g, m, sender)
	if not ns.IsOfficer(ns.Me()) or not ns.IsOfficer(sender) then return end
	local ask, give = Store.Compare(m.n, m.t, Prios(g))
	if give then
		local ids = {}
		for id, e in pairs(Prios(g)) do
			if e.t > give then ids[#ids + 1] = id end
		end
		table.sort(ids)
		ns.After(1.5 + math.random() * 4, function()
			for i = 1, #ids, NUMBER_BATCH do
				local batch = {}
				for j = i, math.min(i + NUMBER_BATCH - 1, #ids) do batch[#batch + 1] = ids[j] end
				local message = NumberMessage(g, batch)
				if ns.OfficerChannelPrivate() then Comm.Send(message, 2, "OFFICER") else Whisper(message, sender) end
			end
		end)
	end
	-- They hold what is lacking here: told what is held here, they pass it on. Once in a while at most.
	if ask and GetTime() - saidNumbers > 20 then
		saidNumbers = GetTime()
		ns.After(2 + math.random() * 3, function() SayNumbers(g, not ns.OfficerChannelPrivate() and sender or nil) end)
	end
end

-- A guildmate says hello. An officer: told what is held here. A player with awards whose numbers they have
-- not got, on a version that knows of them: told their own.
function GreetNumbers(g, sender, m)
	if not ns.IsOfficer(ns.Me()) or type(g.prio) ~= "table" then return end
	if ns.IsOfficer(sender) then
		ns.Debounce("numbers" .. sender, 5 + math.random() * 4, function() SayNumbers(g, not ns.OfficerChannelPrivate() and sender or nil) end)
	end
	local peer = g.peers[sender]
	if not peer or ns.VersionOlder(peer.v, ns.PRIVATE_SINCE) then return end
	local ids = {}
	for id in pairs(g.prio) do
		if AwardTo(id) == sender then ids[#ids + 1] = id end
	end
	if #ids == 0 or #ids <= (tonumber(m.ap) or 0) then return end
	table.sort(ids)
	ns.After(2 + math.random() * 6, function()
		for i = 1, #ids, NUMBER_BATCH do
			local batch = {}
			for j = i, math.min(i + NUMBER_BATCH - 1, #ids) do batch[#batch + 1] = ids[j] end
			Whisper(NumberMessage(g, batch), sender)
		end
	end)
end

ns.Listen("WHISPER_MESSAGE", function(m, sender)
	local g = ns.G()
	if not g or (ns.rosterReady and not ns.roster[sender]) then return end
	if m.k == "WL" then OnList(g, m, sender, false)
	elseif m.k == "LA" then OnAck(g, m, sender)
	elseif m.k == "LH" then OnListsHello(g, m, sender)
	elseif m.k == "PT" then OnNumbers(g, m, sender)
	elseif m.k == "PH" then OnNumbersHello(g, m, sender) end
end)
ns.Listen("OFFICER_MESSAGE", function(m, sender)
	local g = ns.G()
	if not g or (ns.rosterReady and not ns.roster[sender]) then return end
	if m.k == "WL" then OnList(g, m, sender, true)
	elseif m.k == "LH" then OnListsHello(g, m, sender)
	elseif m.k == "PT" then OnNumbers(g, m, sender)
	elseif m.k == "PH" then OnNumbersHello(g, m, sender) end
end)

local HANDLERS = { H = OnHello, Q = OnQuery, W = OnWish, A = OnAwards, C = OnCatalog, S = OnSettings, R = OnRaid, T = OnTeams, ZS = OnSeal, LQ = OnListAsk, LB = OnListBack, O = OnOpts }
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
	notes[name] = { t = t, by = me, text = text, fr = have and have.fr or nil }
	Comm.Send({ k = "NT", r = { { n = name, t = t, by = me, x = text, f = have and (notes[name].fr or {}) or nil } } }, nil, "OFFICER")
	ns.Fire("NOTES")
	return true
end

-- The friends the officers set for a player go with the player's note, to officers alone
local function CleanFriends(list)
	if type(list) ~= "table" then return nil end
	local out = {}
	for i = 1, 20 do
		local name = list[i]
		if type(name) ~= "string" then break end
		if name ~= "" and #name <= 48 then out[#out + 1] = Name(name) end
	end
	return #out > 0 and out or nil
end

function Store.NoteFriends(name)
	local g = ns.G()
	if not g or not ns.IsOfficer(ns.Me()) or type(name) ~= "string" then return {} end
	local n = Notes(g)[name]
	return n and n.fr or {}
end

function Store.AllNoteFriends()
	local g, out = ns.G(), {}
	if not g or not ns.IsOfficer(ns.Me()) then return out end
	for name, n in pairs(Notes(g)) do
		if n.fr then out[name] = n.fr end
	end
	return out
end

function Store.SetNoteFriends(name, list)
	local g, me = ns.G(), ns.Me()
	if not g or not ns.IsOfficer(me) or type(name) ~= "string" or #name > 48 then return false end
	list = CleanFriends(list)
	local notes = Notes(g)
	local have = notes[name]
	if table.concat(have and have.fr or {}, ",") == table.concat(list or {}, ",") then return true end
	local t = math.max(ns.Now(), (have and have.t or 0) + 1)
	notes[name] = { t = t, by = me, text = have and have.text or "", fr = list }
	Comm.Send({ k = "NT", r = { { n = name, t = t, by = me, x = notes[name].text, f = list or {} } } }, nil, "OFFICER")
	ns.Fire("NOTES")
	ns.Fire("PROFILES")
	return true
end

local function SendNotes(g, since)
	local list = {}
	for name, n in pairs(Notes(g)) do
		if n.t > since then list[#list + 1] = { n = name, t = n.t, by = n.by, x = n.text, f = n.fr or {} } end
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
					-- Friends always go with a note, an empty list when there are none. A note with no list at all
					-- comes from an older version that does not know them: it keeps the friends already set.
					local fr = CleanFriends(r.f)
					if r.f == nil and have then fr = have.fr end
					notes[r.n] = { t = r.t, by = Name(r.by), text = Trim(r.x, NOTE_MAX) or "", fr = fr }
					changed = true
				end
			end
		end
		if changed then
			ns.Fire("NOTES")
			ns.Fire("PROFILES")
		end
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
