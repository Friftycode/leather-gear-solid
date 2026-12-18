local _, ns = ...

local Store = {}
ns.Store = Store
local Comm = ns.Comm

-- Small batches: a batch once begun is sent whole, so an award made meanwhile waits behind it
local BATCH, CATALOG_BATCH = 8, 12
local heardWish, heardWishAt = {}, {}
local KeepOwn, GreetLists, ReplayAsks, TellNumbers, GreetNumbers

-- Last stamp heard per record on the guild channel, and when. An answer skips only what a guildmate said
-- since the question, so a short answer never silences a longer one.
local heard = {}

-- Whether to answer a guildmate's hello or question, and up to which stamp. What was sent to the same
-- guildmate in the last few minutes is sent again only now and then, for one who missed it, or one changed
-- addon asking over and over would keep the whole guild sending. since: given for a list of records; asked
-- from further back, only the records older than those already sent go out.
local AGAIN = 300
local answered = {}
local function Again(sender, key, since)
	local REFILL, SPARE = 60, 3
	if since ~= nil then REFILL, SPARE = 300, 1 end
	-- A record confirmed for the whole guild: once in five minutes whoever asks ("xr"), and once in half
	-- an hour to the same asker ("xo"), as askers wait ten minutes and more between asks
	local window = AGAIN
	if key:sub(1, 2) == "xo" then window, SPARE = 1800, 0 elseif key:sub(1, 2) == "xr" then SPARE = 0 end
	since = tonumber(since) or 0
	local id, now = sender .. "\0" .. key, GetTime()
	local last = answered[id]
	if not last or now - last.at >= window then
		answered[id] = { at = now, filled = now, spare = SPARE, low = since }
		return true
	end
	if since < last.low then
		local upto = last.low
		last.low = since
		return true, upto
	end
	local spare = math.min(SPARE, last.spare + (now - last.filled) / REFILL)
	last.filled = now
	if spare < 1 then
		last.spare = spare
		return false
	end
	last.spare, last.at = spare - 1, now
	return true
end
Store.Again = Again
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

-- Officer data is trusted only from an officer sender: the game names the sender, which a changed addon
-- cannot fake, while a name written inside a message can be anyone's.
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

-- Wishlists

-- A wishlist is private until an officer locks the lists; before that the guild sees only a salted hash.
-- The lock seals the hashes, and a list shown afterwards counts only if it gives its sealed hash.
local function Seal(g)
	g.seal = g.seal or { t = 0 }
	return g.seal
end

-- Characters of this account that have been in this guild; a list any of them wrote is our own
local function Mine(g)
	if type(g.mine) ~= "table" then g.mine = {} end
	g.mine[ns.Me()] = true
	return g.mine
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

-- The salt must be unguessable or a hash could be brute-forced back to its list. math.random alone is
-- not unguessable on every client, so clocks and memory use are mixed in. 22 characters hold 88 bits.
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

-- New salt on every change, so the same list never gives the same hash twice
local checked = setmetatable({}, { __mode = "k" })
local function Rehash(w, name)
	checked[w] = nil
	-- A changed list is no longer the one an officer confirmed
	w.got = nil
	w.salt = NewSalt()
	w.h = HashOf(name, w.items, w.salt)
	w.c = #w.items
end

-- Lists shown under the seal, held on officers' computers only, apart from what the guild is told.
-- They are dropped when a new seal is made.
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

-- Our own list, plus for an officer the ones shown under the seal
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

-- The item count is all anyone may know of another's list before the lock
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
	-- Our own count comes from the items held here, not from a hash a guildmate passed us
	if name == ns.Me() then return w and w.items and #w.items or 0 end
	return w and (w.items and #w.items or w.c) or 0
end

function Store.Wishers()
	local g, out = ns.G(), {}
	for name, w in pairs(g and g.wish or {}) do
		if Listed(name) then out[name] = w end
	end
	return out
end

-- The guild is told a list's hash and length, never its items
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

function Store.LockAt()
	local g = ns.G()
	return g and not g.settings.lock and g.settings.lockAt or nil
end

-- When the lock began, for what was changed after it; nil while open
function Store.LockedSince()
	local g = ns.G()
	if not g or not Closed(g) then return nil end
	return g.settings.lock == true and g.settings.t or g.settings.lockAt
end

-- What is locked: the wishlists, or under soft reserve the reserves
function Store.ListWord(capital)
	local word = Store.System() == "sr" and "reserves" or "wishlists"
	return capital and (word:sub(1, 1):upper() .. word:sub(2)) or word
end

-- Our own list while the lists are open; an officer may change any member's after the lock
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
		-- An officer's change to a locked list goes to the officers and to its owner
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

-- Under a lock the list the officers hold, else our own
local function Editable(g, name)
	if SealOn(g) then
		local lists = ShownLists(g)
		if not lists[name] then
			-- Start from our own list, or the one that member handed over late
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
	local twin = ns.TWIN and ns.TWIN[id]
	for _, have in ipairs(w.items) do
		if have == id or have == twin then return false, mine and "Already on your wishlist." or "Already on that wishlist." end
	end
	if #w.items >= ns.MAX_WISH then return false, ("%s wishlist is full (%d items)."):format(mine and "Your" or "That", ns.MAX_WISH) end
	w.items[#w.items + 1] = id
	-- Not told to the guild as loot it now knows of: that would say who wants it
	Changed(g, name)
	return true
end

-- Returns g, name, list and index, only when the list may be changed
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

function Store.Place(id, to, name)
	local g, who, w, i = Find(id, name)
	if not g then return end
	to = math.max(1, math.min(#w.items, math.floor(tonumber(to) or i)))
	if to == i then return end
	table.remove(w.items, i)
	table.insert(w.items, to, id)
	Changed(g, who)
end

-- Awards

-- Awards are an officer's word. Members relay them so history reaches those who log in without an officer
-- on, but a member's copy is kept apart as unconfirmed and counts for nothing until an officer agrees.
local UNSURE_MAX, UNSURE_DAYS, UNSURE_ASKS = 400, 14, 5

local function Unsure(g)
	g.unsure = g.unsure or {}
	return g.unsure
end

-- An officer relays its own awards; a member also the unconfirmed ones it was passed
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

-- The wishlist number an award was made on is private to officers and the winner, so it is kept off the
-- award. Officers hold prio[id] = { t, p }; the winner holds won[id] = p.
local function Prios(g)
	if type(g.prio) ~= "table" then g.prio = {} end
	return g.prio
end

local function Won(g)
	if type(g.won) ~= "table" then g.won = {} end
	return g.won
end

-- Older officer addons send the number with the award to everyone; keep it only where it may be known
local function KeepNumber(g, a, p)
	p = tonumber(p)
	if not p or p < 1 or p > ns.MAX_WISH + 1 then return end
	p = math.floor(p)
	if ns.IsOfficer(ns.Me()) and not Prios(g)[a.id] then Prios(g)[a.id] = { t = a.at or a.t, p = p } end
	if Mine(g)[a.to] then Won(g)[a.id] = p end
end

-- Officers know every award's number; others only those of awards to their own characters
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
	gotIndex = { g = g, has = {}, count = {}, first = {}, at = {} }
	for _, a in pairs(g.awards) do
		if not a.x then
			local key = a.to .. "\031" .. a.item
			gotIndex.has[key] = true
			gotIndex.at[key] = math.max(gotIndex.at[key] or 0, tonumber(a.at) or tonumber(a.t) or 0)
			gotIndex.count[a.to] = (gotIndex.count[a.to] or 0) + 1
			if Number(g, a) == 1 then gotIndex.first[a.to] = true end
		end
	end
end

function Store.Got(name, item)
	local g = ns.G()
	if not g then return false end
	if not gotIndex or gotIndex.g ~= g then BuildGot(g) end
	local twin = ns.TWIN and ns.TWIN[item]
	return gotIndex.has[name .. "\031" .. item] == true or (twin ~= nil and gotIndex.has[name .. "\031" .. twin] == true)
end

-- When the player was last given the item, or its twin; nil if never
function Store.GotAt(name, item)
	local g = ns.G()
	if not g then return nil end
	if not gotIndex or gotIndex.g ~= g then BuildGot(g) end
	local twin = ns.TWIN and ns.TWIN[item]
	local a, b = gotIndex.at[name .. "\031" .. item], twin and gotIndex.at[name .. "\031" .. twin]
	if a and b then return math.max(a, b) end
	return a or b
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

-- An item's number is its place on the list. A received item leaves its number empty and nothing moves
-- up, so each number is won once.
function Store.Prio(name, item)
	local twin = ns.TWIN and ns.TWIN[item]
	for position, id in ipairs(Store.List(name)) do
		if id == item or id == twin then return not Store.Got(name, id) and position or nil end
	end
end

-- Best claim first: those in the raid, then the lowest number. Raid members tied on the best number roll.
-- Under soft reserve the reservers instead; with an open roll nobody has a claim, and under the loot
-- council the wishlists are shown with no winner, as the officers decide.
function Store.Wanters(item)
	local g = ns.G()
	local list = {}
	if not g then return list end
	local system = Store.System()
	if system == "sr" then return ns.Reserve and ns.Reserve.Wanters(item) or list end
	if system == "roll" then return list end
	local group, grouped = ns.Group()
	for name in pairs(Store.Lists()) do
		local prio = Store.Prio(name, item)
		if prio then
			list[#list + 1] = { name = name, prio = prio, got = Store.GotCount(name), here = (not grouped) or group[name] == true }
		end
	end
	-- With the "loot" tie option a tied number goes to whoever has had the least loot
	local byLoot = Store.Opt("tie") == "loot"
	table.sort(list, function(a, b)
		if a.here ~= b.here then return a.here end
		if a.prio ~= b.prio then return a.prio < b.prio end
		if byLoot and a.got ~= b.got then return a.got < b.got end
		return a.name < b.name
	end)
	local first, second = list[1], list[2]
	if first and first.here and system ~= "council" then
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
	-- The name is part of the award id; an overlong one would exceed what a guildmate's addon accepts
	if type(item) ~= "number" or type(to) ~= "string" or to == "" or #to > 48 then return false, "That is no player to award it to." end
	local t = ns.Now()
	-- The guild is told who got what, never the wishlist number: that goes to officers and the winner only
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
	return true, record.id
end

function Store.Undo(id)
	local g, me = ns.G(), ns.Me()
	local record = g and g.awards[id]
	if not record or not ns.IsOfficer(me) then return end
	record.x, record.by = true, me
	Touch(record)
	gotIndex = nil
	if ns.Reserve then ns.Reserve.Undone(id) end
	SendAwards({ record })
	ns.Fire("AWARDS")
end

-- Catalog and settings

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

-- A source known by its raid alone may gain the boss, once: "Hyjal Summit" to "Hyjal Summit, Bandalar".
-- Never another boss, so two guildmates who name different ones cannot swap it back and forth.
local function Bossless(s)
	return type(s) == "string" and s ~= "" and s ~= "Added by hand" and not s:find(", ", 1, true)
end
Store.Bossless = Bossless

function Store.Learn(item, source, boss)
	local g = ns.G()
	if not g or not ns.IsRaider(ns.Me()) then return end
	local have = g.catalog[item]
	if have then
		if not boss or not Bossless(have.s) then return end
		local s = Store.Trim(ns.FixSource and ns.FixSource(have.s .. ", " .. boss) or (have.s .. ", " .. boss), 40)
		if not s or s == have.s then return end
		-- Newer, so the guild's catalogs ask for it and take the boss
		have.s, have.t = s, math.max(ns.Now(), have.t + 1)
	else
		g.catalog[item] = { t = ns.Now(), s = Store.Trim(ns.FixSource and ns.FixSource(boss and (source .. ", " .. boss) or source) or boss and (source .. ", " .. boss) or source, 40) or "" }
	end
	newCatalog[#newCatalog + 1] = { i = item, t = g.catalog[item].t, s = g.catalog[item].s }
	ns.Debounce("catalog", 5, function()
		SendCatalog(newCatalog)
		newCatalog = {}
	end)
	ns.Fire("CATALOG")
end

-- The lock and the officer ranks have separate stamps, so locking without having heard of new ranks
-- cannot undo them
local function SettingsMessage(g)
	local s = g.settings
	Heard("S", "lock", s.t)
	if ns.IsOfficer(ns.Me()) then Heard("S", "rank", s.rt or 0) end
	-- The guild master vouches for the ranks, whoever set them before
	local rby = ns.IsGM(ns.Me()) and ns.Me() or s.rby
	-- The lock time is sent as lt, not la: older addons would lock by themselves at that time and then
	-- show their members' lists to the whole guild. The lock itself still reaches them.
	return { k = "S", t = s.t, by = s.by, lock = s.lock, lt = s.lockAt, rt = s.rt, rby = rby, rank = s.rank, manual = s.manual }
end

local function SendSettings(g)
	Comm.Send(SettingsMessage(g))
end

local function SealMessage(g)
	local seal = Seal(g)
	Heard("Z", "seal", seal.t)
	-- A kind of its own, so older addons, which showed lists to the whole guild, never hear of it
	return { k = "ZS", t = seal.t, by = seal.by, on = seal.on, at = seal.at, h = seal.on and seal.h or nil }
end

function SendSeal(g)
	if Seal(g).t > 0 then Comm.Send(SealMessage(g)) end
end

local AskLists, CarryOver

-- Under the seal our list waits for an officer to ask; an officer's own counts as shown at once.
-- On unlock it gets a new hash, since its salt has been shown.
local function Reveal(g)
	local me, seal = ns.Me(), Seal(g)
	local w = g.wish[me]
	if not w or not w.items then
		-- Our list is sealed but not held here (written elsewhere, or saved data lost): ask the officers
		-- to hand it back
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

-- A lock holds for the raid: an officer in a raid group cannot open the lists
function Store.SetLock(lock)
	local g, me = ns.G(), ns.Me()
	if not g or not ns.IsOfficer(me) then return false end
	lock = lock and true or false
	if not lock and g.settings.lock and IsInRaid and IsInRaid() then return false, ("The %s stay locked while you are in a raid."):format(Store.ListWord()) end
	-- A newer lock is on its way from an officer; locking now would seal the lists anew over it
	if Store.LockIsOld() then return false, "Another officer has changed the lock since you were last on. It reaches you in a moment: try again then." end
	local seal = Seal(g)
	-- Resealing: lists shown under the old seal are checked again under the new one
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
	seal.by, seal.eby, seal.at, seal.part = me, nil, ns.Now(), nil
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

-- nil clears the time. The first officer's addon online at or after it does the locking.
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

-- A guildmate's hello told of a newer lock or seal than ours: ours is stale until an officer sends it
local newer = { s = 0, ss = 0 }
local function Behind(g)
	return newer.g == g and (newer.s > g.settings.t or newer.ss > Seal(g).t)
end

-- Blocks an officer's click only for ten minutes; a newer lock no officer sends by then is not waited for
function Store.LockIsOld()
	local g = ns.G()
	return g ~= nil and Behind(g) and GetTime() - (newer.at or -1000) < 600
end

-- Our place by name among online officers with the addon: the first locks, the others wait and find it done
local function Turn(g)
	local me, before = ns.Me(), 0
	for name, m in pairs(ns.roster) do
		if name < me and m.online and g.peers[name] and ns.IsOfficer(name) then before = before + 1 end
	end
	return before
end

-- Seconds. SETTLE: after lockAt, for last-second changes. SYNCED: after our first hello. HOLD: wait for
-- a newer lock a guildmate told of. UNSEALED: a lock with no seal before we seal it. TURN: per officer.
local SETTLE, SYNCED, HOLD, UNSEALED, TURN = 20, 45, 86400, 120, 30
local lockDue, unsealedAt = false, nil

local function LockDue(g)
	local s = g.settings
	if s.lock == true and not Seal(g).on then
		-- Locked by an older addon that seals nothing: seal here so the lists can be shown
		unsealedAt = unsealedAt or GetTime()
		if GetTime() - unsealedAt < UNSEALED then return false end
		return not Behind(g) or GetTime() - unsealedAt > 5 * UNSEALED
	end
	unsealedAt = nil
	if s.lock or not s.lockAt or ns.Now() < s.lockAt + SETTLE then return false end
	-- Only an officer's word, or word that the lists were locked at the lock time, holds the lock back for
	-- long: an officer who was away would otherwise seal again over the guild's seal
	local lockedElsewhere = math.max(newer.s, newer.ss) >= s.lockAt
	return not Behind(g) or (not newer.officer and not lockedElsewhere and not Store.LockIsOld()) or ns.Now() >= s.lockAt + HOLD
end

-- Waits for the guild's answer to our first hello: an officer who was away still holds the lists as
-- open, and locking would reseal over the guild's seal. Also waits out a newer lock; one officer at a time.
function Store.AutoLock()
	local g = ns.G()
	if not g or lockDue or not ns.IsOfficer(ns.Me()) or not LockDue(g) then return end
	-- Waits for the guild's data, but not for ever: a changed addon could keep sending
	if not Store.helloAt or GetTime() - Store.helloAt < SYNCED or (Store.Receiving() and GetTime() - Store.helloAt < 300) then return end
	lockDue = true
	ns.After(Turn(g) * TURN + math.random() * 5, function()
		lockDue = false
		if ns.G() == g and ns.IsOfficer(ns.Me()) and LockDue(g) then Store.SetLock(true) end
	end)
end

-- The code is a checksum of the seal, equal on every addon holding it, so people can compare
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
	-- For an officer: sealed lists held here, and late lists waiting to be taken or left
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

-- Locked by an older addon, which seals nothing; an officer's addon seals it soon after (Store.AutoLock)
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

-- Where our own list stands under the lock, and the officer who has it; nil when not locked.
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

-- Raid roster
-- Officers set the raid team; the whole guild sees it. The newest change wins.

local ROLES = { Tank = true, ["Off-tank"] = true, Healer = true, DPS = true }

-- Cut to a number of letters, as the edit boxes count them; never through a letter's bytes
local function Cut(text, limit)
	if #text <= limit then return text end
	local letters, at = 0, 1
	while at <= #text do
		local first = text:byte(at)
		local size = first >= 240 and 4 or first >= 224 and 3 or first >= 192 and 2 or 1
		if letters == limit or at + size - 1 > #text then break end
		letters, at = letters + 1, at + size
	end
	return text:sub(1, at - 1)
end

-- Strips "|" escape codes and control characters: a line break in a guildmate's text could pass for a
-- line of its own in chat. lines: keeps line breaks, for what only officers write.
local function Trim(text, limit, lines)
	if type(text) ~= "string" then return nil end
	text = text:gsub("|", ""):gsub("\r\n?", "\n"):gsub("%c", function(c) return (lines and c == "\n") and c or " " end)
	-- Trim again after the cut, so the receiver, trimming the same way, holds the same text
	text = Cut(text:match("^%s*(.-)%s*$"), limit):match("^(.-)%s*$")
	return text ~= "" and text or nil
end

-- Strips "|" escape codes, which would draw icons, colors or links, and control characters
local function Name(text)
	if type(text) ~= "string" then return nil end
	return Cut((text:gsub("[|%c]", "")), 48)
end
Store.Name = Name

-- Recruiter rosters keep a spec per wanted class, spelled their way ("Demonoligy"); a row here has one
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
				local class = Trim(row.c[j], 20)
				if not class then break end
				classes[j] = class
			end
		end
		if type(row.s) == "table" then
			for class, spec in pairs(row.s) do
				class, spec = Trim(class, 20), Trim(spec, 16)
				if class and spec then specs[class] = spec end
			end
		end
		local pc = Trim(row.pc, 20)
		local p = Trim(row.p, 48)
		-- An open row is only open: no role, class or spec of its own (2026.12.11.50). The role belongs
		-- to the player and moves with them.
		if not p then classes, specs = {}, {} end
		local sp = p and Trim(Store.RowSpec({ pc = pc, c = classes, s = specs, sp = Trim(row.sp, 16) }), 16) or nil
		-- DPS is also what an open row said before, so a player an older version put on one is the role of
		-- their spec. A role an officer set by hand (rm) stays, DPS too, and so does a tank or healer role.
		local rm = p and row.rm == true and ROLES[row.r] and true or nil
		out[i] = {
			r = p and (rm and row.r or ROLES[row.r] and row.r ~= "DPS" and row.r or Store.SpecRole(sp)) or "DPS", rm = rm, c = classes, s = specs,
			p = p, pc = p and pc or nil, sp = sp,
			-- What else the player can do, such as a feral who can tank: shown, never counted
			o = p and ROLES[row.o] and row.o or nil,
			pl = p and type(row.pl) == "number" and row.pl or nil,
			ld = row.ld == true and p ~= nil or nil,
		}
	end
	return out
end

-- g.raid mirrors the main team as a record of its own, for older addons that know only one team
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

-- With nothing picked, show the team we have a place in, so nobody thinks they were left out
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

-- Returns row, team and index, preferring the main team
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

-- A forty is two teams of twenty, picked locally: nothing is sent or changed by it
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

-- Keep the viewed team or forty across changes while it still exists
local function KeepView(g)
	if Store.view == nil then return end
	local there
	if Store.view == FORTY then there = Forty(g) ~= nil else there = TeamOf(g.teams, Store.view) ~= nil end
	if not there then Store.view, Store.part = nil, nil end
end

-- Toggles a team in the forty; a third pick replaces the first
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
		local order = {}
		for i, team in ipairs(g.teams.list) do order[team.id] = i end
		table.sort(picks, function(a, b) return (order[a] or 99) < (order[b] or 99) end)
		if Forty(g) then return Store.View(FORTY) end
	end
	ns.Fire("RAID")
end

-- Uses the two ticked teams, else the first two teams of twenty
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

-- The picked team, else the looker's own, else the main one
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

-- Places 1-10 are group 1, 11-20 group 2 and so on; a forty also has two halves of twenty.
-- Store.part picks one for the Raid team page; nil is the whole team.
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

function Store.ViewRows(team)
	local part = Store.Part(team, Store.part)
	if not team then return {}, "" end
	if not part then return team.rows, team.name end
	local rows = {}
	for i = part.first, part.last do rows[#rows + 1] = team.rows[i] end
	return rows, team.name .. "  >  " .. part.name
end

-- For a player in several teams the main team's role wins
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

-- Who changed the teams, as this addon saw each change arrive: kept on this computer alone, so officers
-- can see who added, removed or renamed a team. Place changes by one officer close together are one line.
do
	local LOG_MAX, SAME = 40, 600
	local function Shape(teams)
		local out = {}
		for _, team in ipairs(teams.list) do
			local rows = {}
			-- An open row is "=": its role says nothing since 2026.12.11.50
			for i, row in ipairs(team.rows or {}) do rows[i] = row.p and (tostring(row.r) .. "=" .. tostring(row.p)) or "=" end
			out[#out + 1] = { id = team.id, n = team.name, r = table.concat(rows, ";") }
		end
		return { main = teams.main, list = out }
	end

	function Store.NoteTeams(g)
		local teams = g and g.teams
		if not teams then return end
		Store.KeepHistory(g)
		local now, was = Shape(teams), g.teamSeen
		g.teamSeen = now
		if type(was) ~= "table" or type(was.list) ~= "table" then return end
		local old, names, what = {}, {}, {}
		for _, t in ipairs(was.list) do old[t.id] = t end
		local placesOnly = true
		for _, t in ipairs(now.list) do
			names[t.id] = t.n
			local o = old[t.id]
			if not o then
				what[#what + 1], placesOnly = "added " .. t.n, false
			else
				if o.n ~= t.n then what[#what + 1], placesOnly = ("renamed %s to %s"):format(o.n, t.n), false end
				-- Shapes saved before then gave open rows a role
				local parts = {}
				for seg in ((o.r or "") .. ";"):gmatch("([^;]*);") do parts[#parts + 1] = seg:find("=$") and "=" or seg end
				if table.concat(parts, ";") ~= t.r then what[#what + 1] = "changed places in " .. t.n end
				old[t.id] = nil
			end
		end
		local gone = {}
		for _, o in pairs(old) do gone[#gone + 1] = o.n end
		table.sort(gone)
		for _, n in ipairs(gone) do what[#what + 1], placesOnly = "removed " .. n, false end
		if was.main ~= now.main and names[now.main] then what[#what + 1], placesOnly = "made " .. names[now.main] .. " the main team", false end
		if #what == 0 then return end
		g.teamLog = type(g.teamLog) == "table" and g.teamLog or {}
		local line, top = table.concat(what, ", "), g.teamLog[1]
		if placesOnly and top and top.by == teams.by and top.w == line and (teams.t or 0) - (top.t or 0) < SAME then
			top.t = teams.t
		else
			table.insert(g.teamLog, 1, { t = teams.t, by = teams.by, w = line })
			while #g.teamLog > LOG_MAX do table.remove(g.teamLog) end
		end
	end

	function Store.TeamLog()
		local g = ns.G()
		return g and type(g.teamLog) == "table" and g.teamLog or {}
	end
end

-- Debounced so several clicks leave as one message. The teams and g.raid share one stamp.
local function Commit(g)
	local teams = g.teams
	-- Set by our pages; a Recruiter import overrides it right after
	teams.ui = true
	teams.by = ns.Me()
	-- Every change leaves open rows only open, those saved before 2026.12.11.50 too
	for _, team in ipairs(teams.list) do team.rows = CleanRows(team.rows) end
	teams.t = math.max(teams.t, g.raid and g.raid.t or 0)
	Touch(teams)
	g.raid = nil
	Reconcile(g)
	Store.NoteTeams(g)
	ns.Debounce("raid", 1.5, function() SendRaid(g) end)
	ns.Fire("RAID")
end

-- Class and spec belong to the player: kept by name when set or when the player leaves a place,
-- and restored with the next place
local function Remember(row, set)
	if not row or not row.p then return end
	local m, known = ns.roster[row.p], ns.Share.Raider(row.p)
	-- A member's class comes from the game; for an outsider the place is all we know
	local class = not (m and m.class) and (#row.c == 1 and row.c[1] or known and known.c) or nil
	local spec = Store.RowSpec(row)
	-- Leaving a place with no spec keeps the known one; only an officer clearing it forgets it
	if not spec and not set then spec = known and known.sp or nil end
	-- A role is kept only when an officer set it otherwise than the spec says
	local role = (row.rm or row.r ~= (Store.SpecRole(spec) or "DPS")) and row.r or nil
	ns.Share.SetRaider(row.p, class, spec, role, row.o)
end

local function Bring(row, held)
	local m, known = ns.roster[row.p], ns.Share.Raider(row.p)
	-- classFile is the same in every client language
	local class = m and (m.classFile and (m.classFile:sub(1, 1) .. m.classFile:sub(2):lower()) or m.class) or (known and known.c) or nil
	if class then
		local wanted = false
		for _, c in ipairs(row.c) do wanted = wanted or c == class end
		if not wanted then
			-- Specs wanted for another class say nothing of this player
			if #row.c > 0 then row.s, row.sp = {}, nil end
			row.c = { class }
		end
	end
	-- Nor does the previous holder's spec
	if held then row.s, row.sp = {}, nil end
	if known and known.sp then row.sp, row.s = known.sp, {} end
	-- Rows have no role of their own: a player coming off the bench is the role an officer gave them,
	-- else that of their spec
	row.r = known and known.r or Store.SpecRole(Store.RowSpec(row)) or "DPS"
	row.rm = known and known.r and true or nil
	row.o = known and known.o or nil
end

-- Tank, Healer or DPS for a spec as this addon spells it; nil for none
Store.SPEC_ROLE = { Protection = "Tank", ["Feral Tank"] = "Tank", ["Offspec Tank"] = "Off-tank", Holy = "Healer", Discipline = "Healer", Restoration = "Healer" }
function Store.SpecRole(spec)
	if type(spec) ~= "string" then return nil end
	return Store.SPEC_ROLE[spec] or "DPS"
end

-- Sets the rows and raid name of the viewed team
function Store.SetRaid(rows, name)
	local g, me = ns.G(), ns.Me()
	if not g or not ns.IsOfficer(me) then return false end
	Reconcile(g)
	-- A forty writes places 1-20 to its first team and 21-40 to the second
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

-- Every team at once, in the Recruiter's format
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
	-- Also drops a viewed forty this team was half of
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

-- A unique prefix finds a guild member; any other name is kept as typed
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

function Store.RaidLead(i)
	return Edit(function(rows)
		local row = rows[i]
		if not row or not row.p then return false end
		row.ld = not row.ld or nil
	end)
end

function Store.RaidSpec(i, text)
	return Edit(function(rows)
		-- An open row has no spec of its own
		if not rows[i] or not rows[i].p then return false end
		local row = rows[i]
		local spec = Trim(text, 16)
		row.sp, row.s = spec and ns.SpecName(row.pc or (#row.c == 1 and row.c[1]) or nil, spec), {}
		row.r = Store.SpecRole(row.sp) or row.r
		row.rm = nil
		Remember(row, true)
	end)
end

-- The class as specs are keyed, the same in every client language
function Store.ClassOf(name)
	local m = ns.roster[name]
	if m and m.classFile then return m.classFile:sub(1, 1) .. m.classFile:sub(2):lower() end
	if m and m.class then return m.class end
	local known = ns.Share.Raider(name)
	return known and known.c or nil
end

-- Set from Officers, Members: put on every place the player has in every team, so they are the same spec
-- wherever they raid. "" clears it.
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
				-- A new spec is a new role: Fury to Protection is a tank now
				row.sp, row.s, row.r, row.rm = spec, {}, Store.SpecRole(spec) or row.r, nil
				changed = true
			end
		end
	end
	if changed then Commit(g) end
	-- A member's class comes from the game; an outsider keeps the one stored
	local m, known = ns.roster[name], ns.Share.Raider(name)
	-- A new spec is a new role, so a role set by hand before goes; the same spec typed again keeps it,
	-- and what else they can do stays
	local same = known and known.sp ~= nil and known.sp == spec
	ns.Share.SetRaider(name, not (m and m.class) and known and known.c or nil, spec, same and known.r or nil, known and known.o or nil)
	return true
end

function Store.RaidRole(i, role)
	return Edit(function(rows)
		if not rows[i] or not rows[i].p or not ROLES[role] then return false end
		rows[i].r, rows[i].rm = role, true
	end)
end

function Store.RaidClass(i, class)
	return Edit(function(rows)
		local row = rows[i]
		if not row or not row.p or type(class) ~= "string" then return false end
		local at
		for j, have in ipairs(row.c) do
			if have == class then at = j end
		end
		if at then table.remove(row.c, at) else row.c[#row.c + 1] = class end
		Remember(row, true)
	end)
end

-- Within a group of ten the places between shift; across groups the two swap, so groups keep their size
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

-- The first open place: places have no role of their own
local function OpenPlace(rows)
	for j, r in ipairs(rows) do
		if not r.p then return j end
	end
end

-- Swaps the place with the first open place in the other team
function Store.RaidToTeam(i, id)
	local g = ns.G()
	if not g or not ns.IsOfficer(ns.Me()) or Store.view == FORTY then return false end
	Reconcile(g)
	local here = Viewed(g.teams)
	local there = TeamOf(g.teams, id)
	if not here or not there or here == there or not here.rows[i] then return false end
	local row = here.rows[i]
	local at = OpenPlace(there.rows)
	if not at or not row.p then return false, ("%s has no open place."):format(there.name) end
	here.rows, there.rows = CleanRows(here.rows), CleanRows(there.rows)
	here.rows[i], there.rows[at] = there.rows[at], here.rows[i]
	Commit(g)
	return at
end

-- For a player in several teams the viewed team wins, else the first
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

-- Maps a viewed place to its real team and index; a forty's places belong to its two teams
local function PlaceOf(g, i)
	if Store.view == FORTY then
		local forty = Forty(g)
		local half = forty and forty.halves[math.ceil(i / 20)]
		return half, half and ((i - 1) % 20 + 1)
	end
	return Viewed(g.teams), i
end

-- A player who already has a place swaps with whoever is here, so nobody loses theirs; otherwise the
-- player takes this place and its holder is left without one.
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
		-- Players take their role, classes and spec along
		for _, key in ipairs({ "p", "pc", "pl", "ld", "c", "s", "sp", "r", "rm", "o" }) do here[key], row[key] = row[key], here[key] end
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

-- What moves with a player between rows, the role too: a row is only a place. The Edit raid team window
-- names rows by team id and index, whatever team the pages show.
local CARRIED = { "p", "pc", "pl", "ld", "c", "s", "sp", "r", "rm", "o" }

-- Swaps two rows' players, in one team or two; onto an open row it is a move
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
	if a ~= b then
		for team, row in pairs({ [a] = x, [b] = y }) do
			for k, other in ipairs(team.rows) do
				if other ~= row and row.p and other.p == row.p then
					for _, key in ipairs(CARRIED) do other[key] = nil end
					team.rows[k] = other
				end
			end
		end
	end
	Commit(g)
	return true
end

-- A player who already has a row swaps rows; otherwise the row's holder is left without one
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

-- The row stays, open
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

-- Places over a whole ten or twenty, added by Add row. Only those can be removed, so a team never falls
-- short of its size.
function Store.Extra()
	if Store.view == FORTY then return 0 end
	local team = Store.Team()
	local n = team and #team.rows or 0
	if n > 20 and n < 40 then return n - 20 end
	if n > 10 and n < 20 then return n - 10 end
	return 0
end

-- Empties the place but keeps it, so the team keeps its size
function Store.RaidClear(i)
	return Edit(function(rows)
		local row = rows[i]
		if not row then return false end
		Remember(row)
		row.p, row.pc, row.pl, row.ld, row.sp, row.c, row.s = nil, nil, nil, nil, nil, {}, {}
	end)
end

-- Clear row for every place; the rows stay
function Store.RaidClearAll()
	return Edit(function(rows)
		if #rows == 0 then return false end
		for _, row in ipairs(rows) do
			Remember(row)
			row.p, row.pc, row.pl, row.ld, row.sp, row.c, row.s = nil, nil, nil, nil, nil, {}, {}
		end
	end)
end

-- Everyone in every team goes to the bench, so officers can place the teams again from the start.
-- The teams and their rows stay. Returns how many were benched.
function Store.BenchAll()
	local g = ns.G()
	if not g or not ns.IsOfficer(ns.Me()) then return 0 end
	Reconcile(g)
	local n = 0
	for _, team in ipairs(g.teams.list) do
		for _, row in ipairs(team.rows) do
			if row.p then
				Remember(row)
				row.p, row.ld = nil, nil
				n = n + 1
			end
		end
	end
	if n > 0 then Commit(g) end
	return n
end

-- Team tools: roles, saved setups, earlier days and an even split. In a block of its own, as the file is
-- at the most locals Lua allows.
do
	-- A player's role and what else they can do, set from Edit raid teams; kept by name for their next place.
	-- role nil keeps it; off false clears it.
	function Store.SetRole(id, j, role, off)
		local g = ns.G()
		if not g or not ns.IsOfficer(ns.Me()) then return false end
		Reconcile(g)
		local team = TeamOf(g.teams, id)
		local row = team and team.rows[j]
		if not row or not row.p or (role ~= nil and role ~= "spec" and not ROLES[role]) or (off and not ROLES[off]) then return false end
		team.rows = CleanRows(team.rows)
		row = team.rows[j]
		-- "spec": back to the role the spec says
		if role == "spec" then
			row.r, row.rm = Store.SpecRole(Store.RowSpec(row)) or "DPS", nil
		elseif role then
			row.r, row.rm = role, true
		end
		if off ~= nil then row.o = off or nil end
		if row.o == row.r then row.o = nil end
		Remember(row, true)
		Commit(g)
		return true
	end

	-- Setups an officer saved by name, kept on this computer: the rows of one team with their players
	local LAYOUT_MAX, LAYOUT_KEYS = 20, { "p", "pc", "pl", "ld", "c", "s", "sp", "r", "rm", "o" }
	local function CopyRows(rows)
		local out = {}
		for i, row in ipairs(rows or {}) do
			local copy = {}
			for _, key in ipairs(LAYOUT_KEYS) do
				local v = row[key]
				if type(v) == "table" then
					local t = {}
					for k, x in pairs(v) do t[k] = x end
					v = t
				end
				copy[key] = v
			end
			out[i] = copy
		end
		return out
	end
	Store.CopyRows = CopyRows

	function Store.Layouts()
		local g = ns.G()
		local list = {}
		for name, l in pairs(g and type(g.layouts) == "table" and g.layouts or {}) do
			if type(l) == "table" and type(l.rows) == "table" then list[#list + 1] = { name = name, t = l.t or 0, size = #l.rows, team = l.team } end
		end
		table.sort(list, function(a, b) return a.t > b.t end)
		return list
	end

	function Store.SaveLayout(id, name)
		local g = ns.G()
		name = Trim(name, 32)
		if not g or not name or not ns.IsOfficer(ns.Me()) then return false end
		Reconcile(g)
		local team = TeamOf(g.teams, id)
		if not team then return false end
		g.layouts = type(g.layouts) == "table" and g.layouts or {}
		g.layouts[name] = { t = ns.Now(), team = team.name, rows = CopyRows(team.rows) }
		local list = Store.Layouts()
		for i = LAYOUT_MAX + 1, #list do g.layouts[list[i].name] = nil end
		return true
	end

	function Store.DeleteLayout(name)
		local g = ns.G()
		if not g or type(g.layouts) ~= "table" or not g.layouts[name] then return false end
		g.layouts[name] = nil
		return true
	end

	-- Puts saved rows into a team: the team takes their size, and a player placed in another team leaves it
	local function PutRows(g, team, rows)
		rows = CleanRows(CopyRows(rows))
		if #rows == 0 then return false end
		local coming = {}
		for _, row in ipairs(rows) do if row.p then coming[row.p] = true end end
		for _, row in ipairs(team.rows) do
			if row.p and not coming[row.p] then Remember(row) end
		end
		for _, other in ipairs(g.teams.list) do
			if other ~= team then
				other.rows = CleanRows(other.rows)
				for _, row in ipairs(other.rows) do
					if row.p and coming[row.p] then row.p = nil end
				end
			end
		end
		team.rows = rows
		-- A forty one of whose teams changed size is no forty any more
		KeepView(g)
		Commit(g)
		return true
	end

	function Store.LoadLayout(id, name)
		local g = ns.G()
		if not g or not ns.IsOfficer(ns.Me()) or type(g.layouts) ~= "table" or not g.layouts[name] then return false end
		Reconcile(g)
		local team = TeamOf(g.teams, id)
		if not team then return false end
		return PutRows(g, team, g.layouts[name].rows)
	end

	-- Each team as it was on earlier days, newest first: kept whenever this addon sees a change, one a day
	local HISTORY_DAYS = 10
	function Store.KeepHistory(g)
		local teams = g and g.teams
		if not teams or (teams.t or 0) == 0 then return end
		g.teamHistory = type(g.teamHistory) == "table" and g.teamHistory or {}
		for _, team in ipairs(teams.list) do
			local key = tostring(team.id)
			local list = type(g.teamHistory[key]) == "table" and g.teamHistory[key] or {}
			g.teamHistory[key] = list
			local any = false
			for _, row in ipairs(team.rows) do any = any or row.p ~= nil end
			if any then
				-- One a calendar day: the day's last
				local entry = { t = teams.t, name = team.name, rows = CopyRows(team.rows) }
				if list[1] and date("%Y-%m-%d", list[1].t or 0) == date("%Y-%m-%d", teams.t) then list[1] = entry else table.insert(list, 1, entry) end
				while #list > HISTORY_DAYS do table.remove(list) end
			end
		end
	end

	local function Shape(rows)
		local out = {}
		for i, row in ipairs(rows or {}) do out[i] = (row.p or "") .. "/" .. tostring(row.r) end
		return table.concat(out, ";")
	end

	-- Earlier days only, and none that is the team as it is now. at: the entry's stamp, to load it by.
	function Store.History(id)
		local g = ns.G()
		local list = g and type(g.teamHistory) == "table" and g.teamHistory[tostring(id)] or {}
		local team = g and g.teams and TeamOf(g.teams, id)
		local now, today = team and Shape(team.rows), date("%Y-%m-%d", ns.Now())
		local out = {}
		for _, e in ipairs(list) do
			if type(e) == "table" and type(e.rows) == "table" and date("%Y-%m-%d", e.t or 0) ~= today and Shape(e.rows) ~= now then
				out[#out + 1] = { at = e.t, t = e.t, name = e.name, size = #e.rows }
			end
		end
		return out
	end

	function Store.LoadHistory(id, at)
		local g = ns.G()
		if not g or not ns.IsOfficer(ns.Me()) or type(g.teamHistory) ~= "table" then return false end
		Reconcile(g)
		local team = TeamOf(g.teams, id)
		local entry
		for _, e in ipairs(team and g.teamHistory[tostring(id)] or {}) do
			if e.t == at then entry = e end
		end
		if not entry then return false end
		return PutRows(g, team, entry.rows)
	end

	-- Damage players by where they stand, for counts and an even split
	local MELEE = { Warrior = true, Rogue = true, ["Paladin:Retribution"] = true, ["Shaman:Enhancement"] = true, ["Druid:Feral"] = true }
	local RANGED = { Mage = true, Warlock = true, Hunter = true, ["Priest:Shadow"] = true, ["Shaman:Elemental"] = true, ["Druid:Balance"] = true }
	-- "melee", "ranged" or nil when the spec does not say
	function Store.Reach(class, spec)
		if not class then return nil end
		if MELEE[class] or (spec and MELEE[class .. ":" .. spec]) then return "melee" end
		if RANGED[class] or (spec and RANGED[class .. ":" .. spec]) then return "ranged" end
		return nil
	end

	-- A team split in two of the same size, each with its share of tanks, healers, melee and ranged and of
	-- each class: the second is a new team. Returns its id.
	function Store.SplitTeam(id)
		local g = ns.G()
		if not g or not ns.IsOfficer(ns.Me()) then return false end
		Reconcile(g)
		local team = TeamOf(g.teams, id)
		if not team then return false end
		if #g.teams.list >= MAX_TEAMS then return false, "There are already " .. MAX_TEAMS .. " teams." end
		local players = {}
		for _, row in ipairs(CleanRows(team.rows)) do if row.p then players[#players + 1] = row end end
		if #players < 2 then return false, team.name .. " has fewer than two players." end
		local ORDER = { Tank = 1, ["Off-tank"] = 2, Healer = 3 }
		local function Rank(row)
			local class = Store.ClassOf(row.p) or row.pc or ""
			local reach = Store.Reach(class, Store.RowSpec(row))
			return ORDER[row.r] or (reach == "melee" and 4 or reach == "ranged" and 5 or 6), class
		end
		table.sort(players, function(a, b)
			local ra, ca = Rank(a)
			local rb, cb = Rank(b)
			if ra ~= rb then return ra < rb end
			if ca ~= cb then return ca < cb end
			return a.p < b.p
		end)
		-- Dealt A B B A, so neither side always gets the first of each kind
		local sides = { {}, {} }
		for k, row in ipairs(players) do
			local side = ((k - 1) % 4 == 0 or (k - 1) % 4 == 3) and 1 or 2
			table.insert(sides[side], row)
		end
		local size = #team.rows
		local newId = Store.TeamAdd(size)
		if not newId then return false end
		local other = TeamOf(g.teams, newId)
		other.name = Cut(team.name, 12) .. " B"
		local function Fill(t, list)
			local rows = {}
			for i = 1, size do rows[i] = list[i] or { r = "DPS", c = {}, s = {} } end
			t.rows = CleanRows(rows)
		end
		Fill(team, sides[1])
		Fill(other, sides[2])
		Store.view = id
		Commit(g)
		return newId
	end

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
			-- A player in a place that wanted another class: the place now shows the player's class and spec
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

-- A fingerprint of the Recruiter's teams, to see when they change. Levels are left out: they change
-- by themselves.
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

function Store.ImportRecruiter()
	local list, main = RecruiterTeams()
	if not list or not Store.SetTeams(list, main) then return false end
	local g = ns.G()
	g.recruiter = RecruiterMark()
	-- Marks the teams as they stand as the Recruiter's own
	g.teams.fromRecruiter, g.teams.ui = g.teams.t, nil
	return true
end

-- Read by the Recruiter addon, which takes the teams when they were changed on our pages since its last
-- import
_G.LeatherGearSolidTeamsForRecruiter = function()
	local g = ns.G()
	if not g or not ns.IsRaider(ns.Me()) or not g.teams or (g.teams.t or 0) == 0 then return nil end
	local teams, list = g.teams, {}
	-- Teams saved by older versions, without fromRecruiter, count as the Recruiter's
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
	-- Offered only when changed on our pages, not when sent by a Recruiter or by an addon too old to say
	return { t = teams.t, by = teams.by, changed = teams.ui == true and teams.t ~= teams.fromRecruiter, main = teams.main, list = list }
end

-- Called from the Recruiter addon: its teams come over only when an officer asks
_G.LeatherGearSolidImportRecruiter = function()
	return Store.ImportRecruiter()
end

-- Options
-- Guild-wide settings officers change without a new addon version; one record, newest wins. Unknown keys
-- are kept and passed on, so a newer version's keys reach everyone through those not yet updated.
--   first  true: number 1 is won once. false: after it the next item is number 1 again.
--   tie    "roll": a tied number is rolled for. "loot": the least loot wins, then a roll.
--   mv     the lowest version the officers ask everyone to run
--   ls     the loot system: "wish", "sr" (soft reserve), "roll" (open roll) or "council" (loot council)
--   srn    soft reserves per player, 1 to 4
--   srp    SR+: points a reserver gains each time the item goes to someone else; 0 is plain SR
--   srx    the most SR+ points one reserve can hold; 0 is no cap
local OPT_KEYS, OPT_TEXT = 24, 160
local OPT_DEFAULT = { first = true, tie = "roll", ls = "wish", srn = 1, srp = 0, srx = 50 }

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

-- nil restores the default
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

-- The loot system and its rules. In a block: the file is at Lua's limit of top-level locals.
do
-- An option a newer or changed addon set to something this version cannot use reads as its default
local SYSTEMS = { wish = true, sr = true, roll = true, council = true }
Store.SYSTEMS = {
	{ "wish", "Wishlists", "Each member ranks the items they want. The lowest number in the raid wins." },
	{ "sr", "Soft reserve", "Each member reserves a few items. Those who reserved a drop roll for it; the rest is an open roll." },
	{ "roll", "Open roll", "No lists. Everyone in the raid who needs a drop rolls, main spec first." },
	{ "council", "Loot council", "The officers decide who gets each drop. Wishlists show them who wants what." },
}

function Store.System()
	local v = Store.Opt("ls")
	return SYSTEMS[v] and v or "wish"
end

local function Whole(v, low, high, default)
	v = tonumber(v)
	if not v or v ~= v or v ~= math.floor(v) or v < low or v > high then return default end
	return v
end

-- Reserves per player, SR+ points per lost roll and their cap
function Store.SoftRules()
	return Whole(Store.Opt("srn"), 1, 4, 1), Whole(Store.Opt("srp"), 0, 100, 0), Whole(Store.Opt("srx"), 0, 1000, 50)
end

-- Wishlists are made and kept while wishlists or the loot council hand out the loot
function Store.UsesWishlists()
	local s = Store.System()
	return s == "wish" or s == "council"
end

local function WishRules()
	return {
		"A wishlist is its owner's alone. Once the lists are locked, the officers see them too.",
		"Among the players in the raid, the lowest wishlist number wins the item.",
		Store.Opt("tie") == "loot" and "On the same number, whoever has received the fewest items wins. Level in that too, those players /roll 100."
			or "On the same number, those players /roll 100 and the highest roll wins.",
		"An item you receive leaves its number empty. The rest keep their numbers: nothing moves up.",
		"A number is won once. Empty numbers are filled again when the officers unlock the lists for a new wishlist.",
	}
end

function Store.Rules()
	local system = Store.System()
	if system == "sr" then
		local n, plus, cap = Store.SoftRules()
		local lines = {
			("Before the raid each member reserves up to %s. Everyone in the raid ranks sees who reserved what."):format(n == 1 and "1 item" or (n .. " items")),
			"When a reserved item drops, only reservers in the raid may roll for it. A lone reserver gets it without a roll.",
			"Several reservers /roll 100 and the highest roll wins. A tie rolls again.",
			"A drop nobody in the raid reserved is an open roll: main spec first, then off spec.",
			"The officers lock the reserves before the raid, and only they can unlock them. A reserve you win is used up.",
		}
		if plus > 0 then
			lines[#lines + 1] = ("SR+: each time an item you reserved goes to someone else while you are in the raid, you gain +%d on it, added to your next roll on it%s. Win it and the points go. Reserve something else and they wait."):format(plus,
				cap > 0 and (" (up to +" .. cap .. ")") or "")
		end
		return lines
	elseif system == "roll" then
		return {
			"There are no wishlists or reserves. Every drop is rolled for in the raid.",
			"When a drop is called, everyone in the raid who needs it for their main spec does /roll 100. The highest roll wins.",
			"On the same roll, those players roll again.",
			"If nobody needs it for main spec, the officers call an off spec roll.",
		}
	elseif system == "council" then
		return {
			"The officers decide who gets each drop: they are the loot council.",
			"Keep your wishlist up to date: it is how the council sees what you want and how much. A wishlist is its owner's alone until the lists are locked, then the officers see it.",
			"The council weighs the wishlists, attendance, the raid team and the loot each player has received.",
			"Ask an officer if you think a call was wrong. Each award is in the loot history.",
		}
	end
	return WishRules()
end
end

-- Sync
-- Everything goes over the guild addon channel, so only guildmates with the addon see it.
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

-- Catching up lasts from the login or join hello until the guild's answers stop; meanwhile an empty list
-- says it is still loading. Only record kinds count, not live news like map positions.
-- QUIET: one guildmate answering alone can leave over 20 s between messages. ANSWER: wait for the first.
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

-- Stays on at least this long while a hello or its answer is pending
local function CatchUp(seconds)
	catching, openUntil = true, math.max(openUntil, GetTime() + seconds)
	if not watching then
		watching = true
		Watch()
	end
end

-- The guild the last hello was said to
local saidTo

-- fresh: the login or join hello, which the guild answers with all we lack
function Store.Hello(fresh)
	local g = ns.G()
	if not g then return end
	saidTo = g
	if fresh == true then
		CatchUp(ANSWER)
		Store.helloAt = Store.helloAt or GetTime()
	end
	-- A lock time sent the old way (la) is sent again as lt, which older addons ignore
	local s = g.settings
	if s.lockAt and not s.lock and not s.lt and ns.IsOfficer(ns.Me()) then
		Touch(s)
		s.lt = true
		Comm.Send(SettingsMessage(g))
	end
	-- A list saved before hashes existed gets one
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
	local message = { k = "H", v = ns.VERSION, w = w, an = an, at = at, cn = cn, ct = ct, s = g.settings.t, sr = g.settings.rt or 0, r = g.raid and g.raid.t or 0, tm = Teams(g).t, ss = Seal(g).t, o = Opts(g).t,
		f = fresh == true and 1 or nil }
	-- Members also count unconfirmed awards, to compare among themselves. Officers compare confirmed ones
	-- only, so made-up awards cannot keep an officer from handing over.
	if not ns.IsOfficer(ns.Me()) then message.hn, message.ht = Digest(AwardsHeld(g)) end
	-- A non-raider holds no raid data. Raiders on this version leave its hello out of those compares; older
	-- ones are given back what a raider last said, or they would send everything at each hello. Kept with
	-- the guild, as the login hello goes out before any raider's.
	if not ns.IsRaider(ns.Me()) then
		local said = type(g.raidSaid) == "table" and g.raidSaid or {}
		w = {}
		for name, t in pairs(type(said.w) == "table" and said.w or {}) do w[name] = t end
		local own = g.wish[ns.Me()]
		if own and own.t > 0 then w[ns.Me()] = own.t end
		message.w, message.an, message.at, message.cn, message.ct, message.r, message.tm = w, said.an, said.at, said.cn, said.ct, said.r, nil
		message.hn, message.ht = said.hn, said.ht
	end
	-- A seal held here in part, from while we did not raid, is asked for whole
	if ns.IsRaider(ns.Me()) and g.seal and g.seal.part then message.ss = 0 end
	if SealOn(g) then
		-- la: an officer confirmed it holds our list under this seal.
		-- nl: our list is sealed but not held here.
		local seal = Seal(g)
		if own and own.got and own.got.at == seal.at then message.la = seal.at end
		if seal.h and seal.h[ns.Me()] and not (own and own.items) then message.nl = true end
	end
	-- ap: how many numbers of this character's own awards are held here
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

-- Once per login an officer resends its awards and undos of the last two weeks: a lost undo shows in no
-- hello once anyone holds a newer award. Share.lua resends the rest.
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

-- Each batch is built only when its turn to send comes, skipping what a guildmate said since the question.
-- The list is shuffled so several guildmates answering at once share the work.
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

-- Only officers pass on records signed by an officer. Nobody would believe a member's copy, and it would
-- keep the officers from answering.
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

local function Since(records, since, shape, upto)
	local list = {}
	for key, r in pairs(records) do
		if r.t > since and (not upto or r.t <= upto) then list[#list + 1] = shape(key, r) end
	end
	return list
end

local function CatalogShape(item, r) return { i = item, t = r.t, s = r.s } end
local function AwardShape(_, r) return r end

-- A member hands on all it holds; listeners keep it as unconfirmed
local function OfferAwards(g, since, upto)
	Offer("A", function() return Since(AwardsHeld(g), since, AwardShape, upto) end, function(batch) return { k = "A", r = batch } end, BATCH, 2)
end

local function OfferCatalog(g, since, upto)
	Offer("C", function() return Since(g.catalog, since, CatalogShape, upto) end, function(batch) return { k = "C", r = batch } end, CATALOG_BATCH, 3)
end

-- The lock and the ranks are believed only from an officer, so only an officer offers them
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
		if Seal(g).t == 0 or g.seal.part or not ns.IsOfficer(ns.Me()) then return {} end
		return { { id = "seal", t = g.seal.t } }
	end, function() return g.seal.t > 0 and SealMessage(g) end, 1)
end

-- Options are believed only from an officer, so only an officer offers them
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
		if not g.teams or g.teams.t == 0 or not Store.Trusted(g.teams.by, ns.Me()) then return {} end
		return { { id = "teams", t = g.teams.t } }
	end, function() return g.teams and g.teams.t > 0 and TeamsMessage(g) end, 1)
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
	ns.HeardVersion(g.peers[sender].v, sender)
	local theirs = type(m.w) == "table" and m.w or {}
	-- Raid data goes only between raiders: wishlists, awards, the catalog and the teams
	local raider, fromRaider = ns.IsRaider(ns.Me()), ns.IsRaider(sender)
	local both = raider and fromRaider
	if fromRaider and raider == false then
		g.raidSaid = { w = theirs, an = m.an, at = m.at, hn = m.hn, ht = m.ht, cn = m.cn, ct = m.ct, r = m.r }
	end
	local want = {}
	for name, t in pairs(theirs) do
		local mine = g.wish[name]
		if type(name) == "string" and type(t) == "number" and Listed(name) and (not mine or mine.t < t) and (both or (raider and name == sender)) then want[#want + 1] = name end
	end
	for name, w in pairs(both and Store.Wishers() or {}) do
		if w.t > 0 and (tonumber(theirs[name]) or 0) < w.t and Store.MaySayWish(g, name) and Again(sender, "w" .. name) then OfferWish(g, name) end
	end
	local ask = { k = "Q" }
	if #want > 0 then ask.w = want end
	local officer, fromOfficer = ns.IsOfficer(ns.Me()), ns.IsOfficer(sender)
	local needAwards, giveAwards
	if not both then
		needAwards, giveAwards = nil, nil
	elseif officer or fromOfficer then
		needAwards, giveAwards = Compare(m.an, m.at, g.awards)
		-- Officers take no awards from members
		if officer and not fromOfficer then needAwards = nil end
		if fromOfficer and not officer then giveAwards = nil end
	elseif m.hn ~= nil then
		-- Member to member: compare all held, unconfirmed included
		needAwards, giveAwards = Compare(m.hn, m.ht, AwardsHeld(g))
	end
	-- An officer is here: ask again, a few times at most, to get unconfirmed awards confirmed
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
	if not both then needAwards = nil end
	ask.a = needAwards
	if giveAwards then
		local ok, upto = Again(sender, "a", giveAwards)
		if ok then OfferAwards(g, giveAwards, upto) end
	end
	local needCatalog, giveCatalog
	if both then needCatalog, giveCatalog = Compare(m.cn, m.ct, g.catalog) end
	ask.c = needCatalog
	if giveCatalog then
		local ok, upto = Again(sender, "c", giveCatalog)
		if ok then OfferCatalog(g, giveCatalog, upto) end
	end
	-- Older versions send no sr
	local lock, ranks, rt = tonumber(m.s) or 0, tonumber(m.sr), g.settings.rt or 0
	-- Remember a newer lock or seal, so the lists are not locked here on stale data
	if newer.g ~= g then newer.g, newer.s, newer.ss, newer.at, newer.officer = g, 0, 0, nil, nil end
	-- A member's word starts the wait once; only an officer's starts it again, or a member could keep the
	-- officers from locking for as long as he kept saying it
	local fromOfficer = ns.IsOfficer(sender)
	local function Newer() newer.at, newer.officer = (fromOfficer or not newer.at) and GetTime() or newer.at, newer.officer or fromOfficer end
	if Sane(lock) and lock > g.settings.t and lock > newer.s then
		newer.s = lock
		Newer()
	end
	if lock > g.settings.t or (ranks and ranks > rt and ns.IsOfficer(sender)) then ask.s = true end
	if (lock < g.settings.t or (ranks and ranks < rt and ns.IsOfficer(ns.Me()))) and Again(sender, "s") then OfferSettings(g) end
	local r, mine = tonumber(m.r) or 0, g.raid and g.raid.t or 0
	if not both then
		r = mine
	elseif r > mine then ask.r = true elseif r < mine and Again(sender, "r") then OfferRaid(g) end
	-- Versions from before teams send no tm
	local tm, teams = both and tonumber(m.tm) or nil, Teams(g)
	if tm and tm > teams.t then ask.tm = true elseif tm and tm < teams.t and Again(sender, "tm") then OfferTeams(g) end
	-- Versions from before the seal send no ss
	local sl = tonumber(m.ss)
	if sl and Sane(sl) and sl > Seal(g).t and sl > newer.ss then
		newer.ss = sl
		Newer()
	end
	if sl and sl > Seal(g).t then ask.ss = true elseif sl and sl < Seal(g).t and Again(sender, "ss") then OfferSeal(g) end
	-- Versions from before options send no o
	local o = tonumber(m.o)
	if o and o > Opts(g).t then ask.o = true elseif o and o < Opts(g).t and Again(sender, "o") then OfferOpts(g) end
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

local function OnQuery(g, m, sender)
	-- Raid data is asked for and answered only between raiders
	if not (ns.IsRaider(ns.Me()) and ns.IsRaider(sender)) then
		local own
		for _, name in pairs(ns.IsRaider(sender) and type(m.w) == "table" and m.w or {}) do
			if name == ns.Me() then own = { name } end
		end
		m = { w = own, s = m.s, ss = m.ss, o = m.o, x = m.x, xo = m.xo }
	end
	if type(m.w) == "table" then
		for _, name in pairs(m.w) do
			if type(name) == "string" and g.wish[name] and Listed(name) and Store.MaySayWish(g, name) and Again(sender, "w" .. name) then OfferWish(g, name) end
		end
	end
	if type(m.a) == "number" then
		local ok, upto = Again(sender, "a", m.a)
		if ok then OfferAwards(g, m.a, upto) end
	end
	if type(m.c) == "number" then
		local ok, upto = Again(sender, "c", m.c)
		if ok then OfferCatalog(g, m.c, upto) end
	end
	if m.s and Again(sender, "s") then OfferSettings(g) end
	if m.r and Again(sender, "r") then OfferRaid(g) end
	if m.tm and Again(sender, "tm") then OfferTeams(g) end
	if m.ss and Again(sender, "ss") then OfferSeal(g) end
	if m.o and Again(sender, "o") then OfferOpts(g) end
	for _, handler in ipairs(Store.queryHandlers) do handler(g, m, sender) end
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
	-- Others' lists are raid data
	if name ~= ns.Me() and not ns.IsRaider(ns.Me()) then return end
	if ns.rosterReady and not ns.roster[name] then return end
	-- Only a hash is taken; a plain list, as older addons sent it, is neither read nor kept
	local h = type(m.h) == "string" and #m.h == 32 and not m.h:find("%X") and m.h or nil
	if not h then return end
	local mine = g.wish[name]
	-- Our own list as held here is the truth. One not held here is believed, like anyone's, from its owner
	-- or an officer.
	local own = name == ns.Me() and mine ~= nil and mine.t > 0 and mine.items ~= nil
	-- Even about our own list a member is ignored, or any member could make us resend it endlessly
	if sender ~= name and not ns.IsOfficer(sender) then return end
	heardWish[name], heardWishAt[name] = math.max(heardWish[name] or 0, t), GetTime()
	if own then
		-- Answer a wrong copy of our own hash with a newer stamp
		if t >= mine.t and h ~= mine.h then
			mine.t = t + 1
			SendWish(g, name)
		elseif t > mine.t then
			mine.t = t
		end
		return
	end
	-- A list another character of this account wrote here is held whole; a hash does not replace it
	if mine and mine.items then return end
	if mine and mine.t >= t then return end
	-- Past the lock time a list counts as it stood before it; one we were online to hear cannot turn up late
	local at = g.settings.lockAt
	-- nor be brought by its member after it: her addon could stamp a list changed later as from before
	if at and not g.settings.lock and ns.Now() >= at and (t >= at or (ns.Now() > at + LATE and (sender == name or (mine and t >= online)))) then return end
	local count = type(m.i) == "table" and #m.i or tonumber(m.c) or 0
	g.wish[name] = { t = t, h = h, c = math.max(0, math.min(ns.MAX_WISH, math.floor(count))) }
	-- Under the seal a list that is not the sealed one is asked for by an officer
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
	if type(m.r) ~= "table" or not ns.IsRaider(ns.Me()) then return end
	local changed
	for _, r in pairs(m.r) do
		if type(r) == "table" and type(r.id) == "string" and Sane(r.t) and type(r.item) == "number"
			and type(r.to) == "string" and type(r.by) == "string" then
			local id = r.id:sub(1, 80)
			local have = g.awards[id]
			local at = tonumber(r.at)
			local record = { id = id, t = r.t, at = Sane(at) and at or r.t, item = r.item, to = Name(r.to), by = Name(r.by), x = r.x == true or nil }
			if Store.Trusted(r.by, sender) then
				Heard("A", id, r.t)
				if not have or have.t < r.t then
					g.awards[id] = record
					changed = true
				end
				-- Older officer addons send the wishlist number with the award; it is not kept on the award
				if r.p ~= nil then KeepNumber(g, record, r.p) end
				local maybe = Unsure(g)[id]
				if maybe and maybe.t <= g.awards[id].t then
					g.unsure[id] = nil
					changed = true
				end
			elseif not ns.IsOfficer(ns.Me()) then
				-- Marked heard so the next member need not repeat it; an officer still answers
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

-- Room for many raids' loot, and a ceiling against a made-up list meant to fill memory. A member's
-- made-up list can fill it only to the first ceiling: past it only an officer's drops are taken, so real
-- loot still reaches everyone.
local CATALOG_MAX, CATALOG_OFFICERS = 1500, 3000

local function OnCatalog(g, m, sender)
	if type(m.r) ~= "table" or not ns.IsRaider(ns.Me()) then return end
	local n, changed = Digest(g.catalog), false
	local room = ns.IsOfficer(sender) and CATALOG_OFFICERS or CATALOG_MAX
	for _, r in pairs(m.r) do
		if type(r) == "table" and type(r.i) == "number" and r.i == math.floor(r.i) and r.i > 0 and r.i < 2147483648 and Sane(r.t) then
			Heard("C", r.i, r.t)
			local have = g.catalog[r.i]
			if have then
				-- Two who learned the same drop on their own settle on one stamp, or they would ask
				-- each other forever
				if r.t > have.t then
					have.t = r.t
					local s = Trim(ns.FixSource and ns.FixSource(r.s) or r.s, 40)
					if Bossless(have.s) and s and s:sub(1, #have.s + 2) == have.s .. ", " then
						have.s, changed = s, true
					end
				end
			elseif n < room then
				g.catalog[r.i] = { t = r.t, s = Trim(ns.FixSource and ns.FixSource(r.s) or r.s, 40) or "" }
				n, changed = n + 1, true
			end
		end
	end
	if changed then ns.Fire("CATALOG") end
end

local function OnSettings(g, m, sender)
	local s, changed = g.settings, false
	-- Officer ranks are the guild master's, believed from the GM or an officer relaying them; otherwise any
	-- member could make everyone an officer. Older messages carry the ranks under the lock's stamp.
	local rt, rby = tonumber(m.rt), m.rby
	if rt == nil then rt, rby = m.t, m.by end
	local rank = math.max(0, math.min(9, math.floor(tonumber(m.rank) or s.rank or 1)))
	-- Relayed, the name of the guild master is only written in the message: an officer may pass on fewer
	-- officers, never more
	local current = ns.OfficerRank()
	local auto, state = ns.AutoOfficerRank()
	local widens
	if m.manual == true then widens = rank > current else widens = auto > current or (state ~= "ok" and state ~= "none") end
	if Sane(rt) and type(rby) == "string" and (ns.IsGM(sender) or (ns.IsGM(rby) and ns.IsOfficer(sender) and not widens and not ns.IsGM(ns.Me()))) then
		-- The guild master answers for the ranks even after an officer did, as a relay cannot widen them
		if ns.IsGM(sender) or not ns.IsGM(ns.Me()) then Heard("S", "rank", rt) end
		if rt > (s.rt or 0) then
			s.rt, s.rby, s.rank, s.manual = rt, Name(rby), rank, m.manual == true or nil
			changed = true
		end
	end
	-- Any officer may lock and unlock
	if Sane(m.t) and m.t > 0 and Store.Trusted(m.by, sender) then
		Heard("S", "lock", m.t)
		local by = Name(m.by)
		-- Same-second tie between officers: the name sorting last wins everywhere
		if m.t > s.t or (m.t == s.t and by > (s.by or "")) then
			-- lt from this version, la from older ones
			local at = tonumber(m.lt) or tonumber(m.la)
			s.t, s.by, s.lock, s.lockAt = m.t, by, m.lock == true, at and at > 0 and math.floor(at) or nil
			-- A lock time sent as la is resent as lt by an officer here (see Store.Hello)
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

-- The seal is taken from an officer only
local function OnSeal(g, m, sender)
	if not Sane(m.t) or m.t <= 0 or not Store.Trusted(m.by, sender) then return end
	Heard("Z", "seal", m.t)
	local seal, by = Seal(g), Name(m.by)
	-- Same-second tie between officers: the name sorting last wins everywhere. A seal held in part is taken
	-- whole at the same stamp.
	local whole = seal.part and m.t == seal.t and by >= (seal.by or "") and ns.IsRaider(ns.Me())
	if not whole and (m.t < seal.t or (m.t == seal.t and by <= (seal.by or ""))) then return end
	local on = m.on == true
	-- Saved per account: a member alt of a raider takes the whole seal
	local hashes, mine, part = {}, Mine(g), Store.AccountRole(g) == 0 or nil
	if on then
		for name, h in pairs(type(m.h) == "table" and m.h or {}) do
			-- Others' hashes are raid data
			if type(name) == "string" and #name <= 48 and type(h) == "string" and #h == 32 and not h:find("%X") and (not part or mine[name]) then hashes[name] = h end
		end
	end
	-- Resealing: lists shown under the old seal are checked again under the new one
	local before = on and SealOn(g) and g.shown or nil
	g.seal = { t = m.t, by = by, on = on, at = tonumber(m.at) or m.t, h = on and hashes or nil, part = part }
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
	-- Same-second tie between officers: the name sorting last wins everywhere
	if m.t < o.t or (m.t == o.t and by <= (o.by or "")) then return end
	g.opts = { t = m.t, by = by, v = CleanOpts(m.v) }
	gotIndex = nil
	ns.Fire("SETTINGS")
	ns.Fire("WISH")
	ns.Fire("OPTIONS")
end

local function OnRaid(g, m, sender)
	if not Sane(m.t) or not Store.Trusted(m.by, sender) or not ns.IsRaider(ns.Me()) then return end
	Heard("R", "raid", m.t)
	if m.t <= (g.raid and g.raid.t or 0) then return end
	g.raid = { t = m.t, by = Name(m.by), name = Trim(m.n, 40) or "Raid", rows = CleanRows(m.rows) }
	Reconcile(g)
	ns.Fire("RAID")
end

local function OnTeams(g, m, sender)
	if not Sane(m.t) or not Store.Trusted(m.by, sender) or not ns.IsRaider(ns.Me()) then return end
	Heard("T", "teams", m.t)
	local teams = Teams(g)
	-- Same-second tie between officers: the name sorting last wins everywhere, theirs included
	if m.t < teams.t or m.t == 0 or (m.t == teams.t and Name(m.by) <= (teams.by or "")) then return end
	local list = {}
	for i, team in ipairs(type(m.list) == "table" and m.list or {}) do
		if type(team) == "table" then list[#list + 1] = { id = team.id, name = team.n, raid = team.r, rows = team.rows } end
	end
	list = CleanTeams(list)
	if #list == 0 then return end
	-- From the guild, so never the Recruiter's own
	g.teams = { t = m.t, by = Name(m.by), main = m.main, list = list, fromRecruiter = false, ui = m.ui == true or nil }
	if not TeamOf(g.teams, g.teams.main) then g.teams.main = list[1].id end
	KeepView(g)
	Reconcile(g)
	Store.NoteTeams(g)
	ns.Fire("RAID")
end

-- An officer's addon opens the places of players its guild news saw leave, so outsiders put in by hand
-- stay. Two full roster reads at least APART apart must lack the name; over MANY_GONE at once is likely
-- a bad read.
-- The new stamp is the old one + 1, not the clock, so a stale copy undoes nothing newer.
local missed, held = {}, {}
local MANY_GONE, APART = 5, 8
local function Leavers()
	local g = ns.G()
	if not g or not g.news or not ns.rosterWhole or not ns.IsOfficer(ns.Me()) then return end
	Reconcile(g)
	local left = {}
	for _, n in ipairs(g.news) do
		if n.k == "left" and type(n.n) == "string" and not ns.roster[n.n] then left[n.n] = true end
		-- A renamed member's old name is gone from the list as a leaver's is
		if n.k == "rename" and type(n.d) == "string" and not ns.roster[n.d] then left[n.d] = true end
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
	Store.NoteTeams(g)
	ns.Debounce("raid", 1.5, function() SendRaid(g) end)
	ns.Fire("RAID")
end
ns.Listen("ROSTER", Leavers)
-- Also fixes an incoming copy that still holds a leaver
ns.Listen("RAID", Leavers)

-- Lists under the seal
-- A list never goes to the guild. Owners whisper theirs to the asking officer, and officers share them
-- among themselves. A member's addon is sent no list but its own, so none can be read there.
local heardList = {}

local function ListMessage(g, name, s)
	return { k = "WL", at = Seal(g).at, n = name, t = s.t, i = s.items, x = s.salt, by = s.by }
end

-- Whispers need the name with its realm, as the roster has it
local function WhisperName(name)
	local m = ns.roster[name]
	return m and type(m.full) == "string" and m.full or nil
end

local function Whisper(message, name, line)
	local to = WhisperName(name)
	if to then Comm.Send(message, line or 2, "WHISPER", to) end
end

-- Other online officers; one without the addon never sees addon whispers
local function OfficersOn()
	local out, me = {}, ns.Me()
	for name, m in pairs(ns.roster) do
		if name ~= me and m.online and ns.IsOfficer(name) then out[#out + 1] = name end
	end
	table.sort(out)
	return out
end

-- Officer-only data uses the officer channel only when the game keeps it to officers; otherwise it is
-- whispered to each officer online
local function ToOfficers(g, message, line)
	if ns.OfficerChannelPrivate() then return Comm.Send(message, line, "OFFICER") end
	for _, name in ipairs(OfficersOn()) do Whisper(message, name, line) end
end
Store.ToOfficers = ToOfficers

-- Lists that do not match the seal (changed just before the lock), waiting on an officer's computer to be
-- taken or left. no[name]: the stamp of a list an officer left.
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
	-- And those known to have a list other than the sealed one
	for name, w in pairs(g.wish) do
		if (w.c or 0) > 0 and w.h and sealed[name] ~= w.h then Want(name) end
	end
	if #names == 0 then return end
	table.sort(names)
	Comm.Send(#names > 12 and { k = "LQ", at = Seal(g).at, all = true } or { k = "LQ", at = Seal(g).at, n = names })
end

-- A list matching the sealed hash is shown as such; any other goes as late, for an officer to take or
-- leave. A list an officer changed under this lock is with the officers already.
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

-- An ask can arrive before its seal does, for whoever was away at the lock; it waits a while for it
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

-- An officer's change, whispered to the owner. back: their computer said it does not hold the list.
local function GiveEdit(g, name, back)
	local s = SealOn(g) and ns.IsOfficer(ns.Me()) and ShownLists(g)[name]
	local m = ns.roster[name]
	if not s or not s.by or name == ns.Me() or not m or not m.online then return end
	local message = ListMessage(g, name, s)
	message.back = back or nil
	Whisper(message, name)
end

-- The sealed list, back to an owner whose computer does not hold it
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

-- A member whose computer does not hold their list asks for it back
local function OnListBack(g, m, sender)
	if not SealOn(g) or m.at ~= Seal(g).at or not ns.IsOfficer(ns.Me()) then return end
	local s = ShownLists(g)[sender]
	if not s or not Again(sender, "LB" .. Seal(g).at) then return end
	local at = Seal(g).at
	ns.After(2 + math.random() * 6, function()
		if not SealOn(g) or Seal(g).at ~= at then return end
		if s.by then GiveEdit(g, sender, true) else GiveBack(g, sender) end
	end)
end

-- Tells the owner an officer has the list. late: not part of the lock, it waits for an officer.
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

-- From its owner, from an officer who changed it, or relayed by an officer. Only the game's word on the
-- sender and channel is believed.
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
			-- An officer changed our list under the lock: it becomes ours. A computer without the list takes
			-- it whatever its stamp.
			if not mine or mine.t < t or not mine.items then
				g.wish[me] = { t = t, items = items, by = by, byAt = seal.at, under = true }
				Rehash(g.wish[me], me)
				ns.Fire("WISH")
				ns.Debounce("wish" .. me, 2, function() SendWish(g, me) end)
			end
		elseif not by and m.back == true and (not mine or not mine.items) and salt and sealed and HashOf(me, items, salt) == sealed then
			-- Our sealed list handed back; it gives the sealed hash, so it is that list and no other
			g.wish[me] = { t = t, items = items, salt = salt, h = sealed, c = #items, under = true, got = { at = seal.at, by = sender } }
			ns.Fire("WISH")
		end
	end
	if not ns.IsOfficer(me) then return end
	-- Taken from the owner, or from an officer relaying it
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
		-- Not the sealed list: from its owner only, and only if no list counts for them yet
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

-- Takes a late list into the lock, as an officer's change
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

-- The member then has no list under this lock and is not asked for that one again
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

-- On resealing, lists from the old seal that match the new hashes, or that an officer changed, stay.
-- Two officers who locked without hearing each other thus lose nothing.
function CarryOver(g, before)
	if type(before) ~= "table" or type(before.l) ~= "table" or not SealOn(g) or not ns.IsOfficer(ns.Me()) then return end
	local seal, lists = Seal(g), ShownLists(g)
	for name, s in pairs(before.l) do
		local h = seal.h and seal.h[name]
		if not lists[name] and type(s.items) == "table" and (s.by or (h and s.salt and HashOf(name, s.items, s.salt) == h)) then lists[name] = s end
	end
end

-- Officers tell each other which lists they hold, so each passes on what the other lacks. to: whisper
-- to one officer.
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
	-- They hold lists we lack: tell them ours so they send the rest, at most every 20 seconds
	for name, t in pairs(theirs) do
		if type(name) == "string" and type(t) == "number" and (not mine[name] or mine[name].t < t) then behind = true end
	end
	if behind and GetTime() - (heardList.said or -100) > 20 then
		heardList.said = GetTime()
		ns.After(2 + math.random() * 3, function() SayLists(g, not ns.OfficerChannelPrivate() and sender or nil) end)
	end
	if #rest == 0 or not Again(sender, "LH" .. Seal(g).at) then return end
	local seal = Seal(g).at
	ns.After(1.5 + math.random() * 4, function()
		Comm.Send(function()
			-- On the officer channel every officer hears it, so skip what another sent since the question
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

-- On a member's hello an officer sends a change they lack, hands back a list their computer lacks,
-- confirms it holds their list, or asks for it
function GreetLists(g, sender, stamp, m)
	if not SealOn(g) or not ns.IsOfficer(ns.Me()) then return end
	m = type(m) == "table" and m or {}
	local seal, late = Seal(g), LateLists(g)
	local s = ShownLists(g)[sender]
	local function Soon(fn) ns.After(2 + math.random() * 6, function() if SealOn(g) and Seal(g).at == seal.at then fn() end end) end
	-- An officer's hello: swap list stamps so each sends what the other lacks
	if ns.IsOfficer(sender) then ns.Debounce("listshello" .. sender, 4 + math.random() * 4, function() SayLists(g, not ns.OfficerChannelPrivate() and sender or nil) end) end
	if s and s.by and s.by ~= sender and ((tonumber(stamp) or 0) < s.t or m.nl == true) then
		Soon(function() if Again(sender, "LB" .. seal.at) then GiveEdit(g, sender, m.nl == true) end end)
	elseif s and m.nl == true then
		Soon(function() if Again(sender, "LB" .. seal.at) then GiveBack(g, sender) end end)
	elseif s or late.l[sender] then
		if m.la ~= seal.at then Soon(function() if Again(sender, "LA" .. seal.at) then Ack(g, sender, ShownLists(g)[sender] == nil) end end) end
	elseif ((seal.h and seal.h[sender]) or (g.wish[sender] and (g.wish[sender].c or 0) > 0)) and not late.no[sender] then
		ns.Debounce("asklists", 3, function() AskLists(g) end)
	end
end

-- Only this player's own lists are kept, and no shown lists where no officer sits. Any other list found
-- here was left by an older addon and is dropped.
function KeepOwn(g)
	local me, mine = ns.Me(), Mine(g)
	-- Data from before Mine: a salted list in a never-sealed guild was written here, as nobody
	-- learns another's salt before a lock. So was the list of our main, or of a character naming us
	-- as its main.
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
	-- Older addons left the wishlist number on the award; move it where it may be known
	for _, a in pairs(g.awards) do
		if a.p ~= nil then
			KeepNumber(g, a, a.p)
			a.p = nil
		end
	end
	for _, a in pairs(g.unsure or {}) do a.p = nil end
	if not SealOn(g) then g.shown, g.late = nil, nil end
	Store.CheckRoles()
end
Store.KeepOwn = KeepOwn

-- What a role saw is dropped when the account no longer holds it: officer data with the last officer,
-- raid data with the last raider. Settled only on a full roster and known ranks, as a guess right after
-- login would throw away an officer's data. Per account, as the saved data is: a member alt of an
-- officer keeps it, but says and takes no officer or raid data itself.
do
	-- 2 officer, 1 raider, 0 neither; nil while not known
	function Store.AccountRole(g)
		if not ns.rosterWhole or not ns.RankKnown() then return nil end
		local best = 0
		for name in pairs(Mine(g)) do
			if ns.roster[name] then
				if ns.IsOfficer(name) then return 2 end
				if ns.IsRaider(name) then best = 1 end
			end
		end
		return best
	end

	local function Empty(t)
		return type(t) ~= "table" or next(t) == nil
	end

	-- g may be a guild this account has left
	-- prev: the account's role before this check, as last noted; nil if never noted
	function Store.Forget(g, role, prev)
		local mine = type(g.mine) == "table" and g.mine or {}
		local changed = false
		if role < 2 then
			if not Empty(g.notes) or not Empty(g.prio) or g.shown or g.late or g.recruiter or (g.seal and g.seal.eby) then
				g.notes, g.prio, g.shown, g.late, g.recruiter = nil, nil, nil, nil, nil
				if g.seal then g.seal.eby = nil end
				changed = true
			end
		end
		if role < 1 then
			if not Empty(g.awards) or not Empty(g.unsure) or g.raid or (g.teams and (g.teams.t or 0) > 0) then
				g.awards, g.unsure, g.raid, g.teams = {}, nil, nil, nil
				gotIndex = nil
				changed = true
			end
			-- The seed shipped with the addon stays; what the guild learned goes. A seed item the guild added a
			-- boss to goes too, so the seed is laid again.
			for item, r in pairs(g.catalog or {}) do
				if r.t ~= 1 then
					g.catalog[item] = nil
					g.seeded = 0
					changed = true
				end
			end
			if g.seal and g.seal.h then
				for name in pairs(g.seal.h) do
					if not mine[name] then
						g.seal.h[name] = nil
						g.seal.part = true
						changed = true
					end
				end
			end
			for name in pairs(g.wish or {}) do
				if not mine[name] then
					g.wish[name] = nil
					changed = true
				end
			end
		end
		ns.Fire("FORGET", g, role, prev)
		if changed and g == ns.G() then
			for _, signal in ipairs({ "NOTES", "PROFILES", "WISH", "AWARDS", "CATALOG", "RAID", "SETTINGS" }) do ns.Fire(signal) end
		end
	end

	-- Characters that left a guild leave its data; the last one out takes the roles' data with it.
	-- A character with no role noted yet keeps the data, as it may hold a role there.
	local function Left(me, keep)
		for _, other in pairs(ns.db and ns.db.guilds or {}) do
			if other ~= keep and type(other) == "table" and type(other.mine) == "table" and other.mine[me] then
				local best, known, prev = 0, true, nil
				for name in pairs(other.mine) do
					local role = type(other.roles) == "table" and other.roles[name] or nil
					if type(role) == "number" and (not prev or role > prev) then prev = role end
					if name ~= me then
						if role == nil then known = false else best = math.max(best, role) end
					end
				end
				-- Forgotten while still ours, so our own list and records stay
				if known then Store.Forget(other, best, prev) end
				other.mine[me] = nil
				if type(other.roles) == "table" then other.roles[me] = nil end
				if next(other.mine) == nil then other.raidSaid = nil end
			end
		end
	end

	function Store.CheckRoles()
		local g = ns.G()
		if not g then return end
		local role = Store.AccountRole(g)
		if role == nil then return end
		g.roles = type(g.roles) == "table" and g.roles or {}
		local prev
		for name in pairs(Mine(g)) do
			local was = g.roles[name]
			if type(was) == "number" and (not prev or was > prev) then prev = was end
		end
		for name in pairs(Mine(g)) do
			local m = ns.roster[name]
			g.roles[name] = m and (ns.IsOfficer(name) and 2 or ns.IsRaider(name) and 1 or 0) or nil
		end
		Store.Forget(g, role, prev)
		Left(ns.Me(), g)
	end

	-- Out of any guild: checked twice, apart, as the game can say so for a moment while loading
	function Store.CheckGuildless()
		if not ns.db or IsInGuild() then return end
		ns.After(10, function()
			if not IsInGuild() then Left(ns.Me(), nil) end
		end)
	end

	for _, signal in ipairs({ "ROSTER", "SETTINGS", "OPTIONS" }) do
		ns.Listen(signal, function() ns.Debounce("checkroles", 3, Store.CheckRoles) end)
	end
end

-- Wishlist numbers of awards
-- An award's number never goes to the guild: officers share it among themselves like the lists, and
-- whisper each winner their own, also when the winner comes back online.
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

-- Award ids are time-item-player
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
			-- The number of an award to one of our characters is ours to know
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
	local ok, upto
	if give then ok, upto = Again(sender, "PH", give) end
	if ok then
		local ids = {}
		for id, e in pairs(Prios(g)) do
			if e.t > give and (not upto or e.t <= upto) then ids[#ids + 1] = id end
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
	-- They hold numbers we lack: tell them ours so they send the rest, at most every 20 seconds
	if ask and GetTime() - saidNumbers > 20 then
		saidNumbers = GetTime()
		ns.After(2 + math.random() * 3, function() SayNumbers(g, not ns.OfficerChannelPrivate() and sender or nil) end)
	end
end

-- Officers get our count; a player missing numbers of their own awards gets them, if their version
-- knows of them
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
	if #ids == 0 or #ids <= (tonumber(m.ap) or 0) or not Again(sender, "PN") then return end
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

-- A guildmate the roster shows offline, or lacks, has spoken: the roster is stale. Refresh at most once a
-- minute per sender.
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

-- Officers' notes
-- Only officers and the GM read them: they go on the officer channel only while the game keeps it to
-- officers, else by whisper to each officer, and only officers' addons keep them.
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

local function NotesPrint(g)
	local keys = {}
	-- Not the ones that only hold a follow-up: older versions never get those
	for name, n in pairs(Notes(g)) do
		if n.t > 0 then keys[#keys + 1] = name .. "\031" .. n.t end
	end
	table.sort(keys)
	return ns.Hash(table.concat(keys, "\030"))
end

-- A follow-up for the officers: what still has to be done about a player. It travels with the note but
-- keeps its own time, so a note written from an old copy, or relayed by an older version that drops it,
-- never takes it away or brings it back. Done leaves an empty one behind with its time, for the same reason.
local Follow = {}
function Follow.Clean(u)
	if type(u) ~= "table" or type(u.x) ~= "string" or not Sane(u.at) then return nil end
	return { x = Trim(u.x, NOTE_MAX, true) or "", by = type(u.by) == "string" and u.by ~= "" and Name(u.by) or nil, at = u.at }
end

-- The later of two; the same time is settled by the text, so every officer ends up with the same one
function Follow.Newer(a, b)
	if not b then return a end
	if not a then return b end
	if a.at ~= b.at then return b.at > a.at and b or a end
	if a.x ~= b.x then return b.x > a.x and b or a end
	return a
end

function Follow.Out(fu)
	return fu and { x = fu.x, by = fu.by, at = fu.at } or nil
end

function Follow.Print(g)
	local keys = {}
	for name, n in pairs(Notes(g)) do
		if n.fu then keys[#keys + 1] = name .. "\031" .. n.fu.at .. "\031" .. n.fu.x end
	end
	table.sort(keys)
	return ns.Hash(table.concat(keys, "\030"))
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
	text = Trim(text, NOTE_MAX, true) or ""
	local notes = Notes(g)
	local have = notes[name]
	if (have and have.text or "") == text then return true end
	local t = math.max(ns.Now(), (have and have.t or 0) + 1)
	notes[name] = { t = t, by = me, text = text, fr = have and have.fr or nil, fu = have and have.fu or nil }
	ToOfficers(g, { k = "NT", r = { { n = name, t = t, by = me, x = text, f = have and (notes[name].fr or {}) or nil, u = Follow.Out(notes[name].fu) } } })
	ns.Fire("NOTES")
	return true
end

-- Friends set by officers travel with the note, to officers only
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
	notes[name] = { t = t, by = me, text = have and have.text or "", fr = list, fu = have and have.fu or nil }
	ToOfficers(g, { k = "NT", r = { { n = name, t = t, by = me, x = notes[name].text, f = list or {}, u = Follow.Out(notes[name].fu) } } })
	ns.Fire("NOTES")
	ns.Fire("PROFILES")
	return true
end

function Store.FollowUp(name)
	local g = ns.G()
	if not g or not ns.IsOfficer(ns.Me()) or type(name) ~= "string" then return nil end
	local n = Notes(g)[name]
	return n and n.fu and n.fu.x ~= "" and n.fu or nil
end

-- Every open follow-up: name, x (what to do), by, at
function Store.FollowUps()
	local g, out = ns.G(), {}
	if not g or not ns.IsOfficer(ns.Me()) then return out end
	for name, n in pairs(Notes(g)) do
		if n.fu and n.fu.x ~= "" then out[#out + 1] = { name = name, x = n.fu.x, by = n.fu.by, at = n.fu.at } end
	end
	table.sort(out, function(a, b) return (a.at or 0) > (b.at or 0) or ((a.at or 0) == (b.at or 0) and a.name < b.name) end)
	return out
end

-- An empty text marks it done. The note itself is left as it is: a player with no note gets one from
-- time 0 that only holds the follow-up, which any real note replaces. It is sent with no text, which an
-- older version takes for no note at all, and so never mistakes for one.
function Store.SetFollowUp(name, text)
	local g, me = ns.G(), ns.Me()
	if not g or not ns.IsOfficer(me) or type(name) ~= "string" or #name > 48 then return false end
	text = Trim(text, NOTE_MAX, true) or ""
	local notes = Notes(g)
	local open = Store.FollowUp(name)
	if (open and open.x or "") == text then return true end
	local n = notes[name] or { t = 0, by = me, text = "" }
	notes[name] = n
	n.fu = { x = text, by = me, at = math.max(ns.Now(), (n.fu and n.fu.at or 0) + 1) }
	ToOfficers(g, { k = "NT", r = { { n = name, t = n.t, by = n.by, x = n.t > 0 and n.text or nil, f = n.fr or {}, u = Follow.Out(n.fu) } } })
	ns.Fire("NOTES")
	return true
end

-- to: the officer who asked, answered by whisper when others read the officers' channel
local function SendNotes(g, since, to)
	if not ns.IsOfficer(ns.Me()) or (to and not ns.IsOfficer(to)) then return end
	local list = {}
	for name, n in pairs(Notes(g)) do
		if since == 0 or n.t > since then list[#list + 1] = { n = name, t = n.t, by = n.by, x = n.t > 0 and n.text or nil, f = n.fr or {}, u = Follow.Out(n.fu) } end
	end
	for i = 1, #list, NOTE_BATCH do
		local batch = {}
		for j = i, math.min(i + NOTE_BATCH - 1, #list) do batch[#batch + 1] = list[j] end
		if ns.OfficerChannelPrivate() then Comm.Send({ k = "NT", r = batch }, 2, "OFFICER") else Whisper({ k = "NT", r = batch }, to, 2) end
	end
end

-- Our newest note, so an officer with newer ones sends them; one who is behind answers with theirs
local lastNotesHello = -1000
function Store.NotesHello()
	local g = ns.G()
	if not g or not ns.IsOfficer(ns.Me()) or GetTime() - lastNotesHello < 30 then return end
	lastNotesHello = GetTime()
	ToOfficers(g, { k = "NH", t = NotesNewest(g), h = NotesPrint(g), u = Follow.Print(g) })
end

-- Notes go to an officer at most this often, however often they ask
local NOTES_AGAIN = 20
local notesFor = {}

local function OnNotes(m, sender)
	local g = ns.G()
	-- Only an officer's addon keeps notes, and only an officer's word goes into them
	if not g or not ns.IsOfficer(ns.Me()) or not ns.IsOfficer(sender) then return end
	if m.k == "NH" and type(m.t) == "number" then
		local mine = NotesNewest(g)
		-- Follow-ups change without the note's time: an older version sends no print of them
		local follow = type(m.u) == "string" and m.u ~= Follow.Print(g)
		local differ = follow or (type(m.h) == "string" and m.h ~= NotesPrint(g))
		if (mine > m.t or differ) and GetTime() - (notesFor[sender] or -100) >= NOTES_AGAIN then
			notesFor[sender] = GetTime()
			-- Notes differ though neither is newer: one lacks an older note, so all go
			local since = mine > m.t and not differ and m.t or 0
			ns.After(1 + math.random() * 4, function() SendNotes(g, since, sender) end)
		end
		if m.t > mine or follow then ns.After(1 + math.random() * 4, Store.NotesHello) end
	elseif m.k == "NT" and type(m.r) == "table" then
		local notes, changed = Notes(g), false
		for _, r in pairs(m.r) do
			-- Trust the relaying officer, not the author: an author who has since left or stepped down would
			-- otherwise have their notes withheld from later officers and resent at every hello
			if type(r) == "table" and type(r.n) == "string" and #r.n <= 48 and type(r.t) == "number" and r.t < ns.Now() + 900
				and type(r.by) == "string" and (type(r.x) == "string" or (r.x == nil and r.t == 0)) then
				local have = notes[r.n]
				local fu = Follow.Clean(r.u)
				if not have or have.t < r.t then
					-- Friends always come with a note, empty when none; no list at all means an older version,
					-- so keep the friends already set
					local fr = CleanFriends(r.f)
					if r.f == nil and have then fr = have.fr end
					local text = Trim(r.x or "", NOTE_MAX, true) or ""
					notes[r.n] = { t = r.t, by = Name(r.by), text = text, fr = fr, fu = Follow.Newer(have and have.fu, fu) }
					changed = true
				elseif fu then
					local best = Follow.Newer(have.fu, fu)
					if best ~= have.fu then
						have.fu = best
						changed = true
					end
				end
			end
		end
		if changed then
			ns.Fire("NOTES")
			ns.Fire("PROFILES")
		end
	end
end
ns.Listen("OFFICER_MESSAGE", OnNotes)
ns.Listen("WHISPER_MESSAGE", OnNotes)

-- For the Recruiter: officers read and write the same notes there
_G.LeatherGearSolidNotes = {
	CanSee = function() return ns.G() ~= nil and ns.IsOfficer(ns.Me()) end,
	Get = function(name) return (Store.Note(name)) end,
	-- Whether a note was ever written for the player, also one since cleared. One that only holds a
	-- follow-up is no note: the Recruiter would drop a note of its own for it.
	Known = function(name)
		local n = select(2, Store.Note(name))
		return n ~= nil and n.t > 0
	end,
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
	ns.After(60, Store.CheckGuildless)
end)

-- A character that had no guild at its first hello, or changed guild, would wait 15 minutes for the next.
-- Say hello ~15 s after joining, once others' rosters list us (messages from unknown names are dropped),
-- and again at 45 s for those whose roster was late.
local joining
local function Joined()
	if not IsInGuild() then
		saidTo, joining = nil, nil
		Store.CheckGuildless()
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
-- The guild name can arrive a moment after PLAYER_GUILD_UPDATE
ns.On("PLAYER_GUILD_UPDATE", function(unit)
	if not Store.due or (unit ~= nil and unit ~= "player") then return end
	Joined()
	ns.After(2, ns.RosterStale)
	ns.After(8, Joined)
	ns.After(20, Joined)
end)
