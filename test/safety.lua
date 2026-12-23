-- What a changed addon, an older version, a second character or an absent officer can do to the
-- guild's data. Run alone (lua test/safety.lua) or at the end of test/run.lua.
ROOT = ROOT or (arg and arg[0] and arg[0]:match("^(.*)test/[^/]+$")) or "./"
dofile(ROOT .. "test/mock.lua")
math.randomseed(SEED or 7)
GUILD_SAID, OFFICER_SAID, WHISPERED = nil, nil, nil

local GUILD = "Leather Gear Solid"
local function check(what, ok, got)
	print((ok and "PASS  " or "FAIL  ") .. what .. ((not ok and got ~= nil) and ("   [" .. tostring(got) .. "]") or ""))
	if not ok then FAILS = (FAILS or 0) + 1 end
end
local function boot(c)
	Event(c, "ADDON_LOADED", "LeatherGearSolid")
	Event(c, "PLAYER_LOGIN")
	Event(c, "PLAYER_ENTERING_WORLD")
	Event(c, "GUILD_ROSTER_UPDATE")
	return c
end
-- The game closed: the character neither hears nor runs anything
local function quit(c)
	c.gone = true
	for i, other in ipairs(clients) do if other == c then table.remove(clients, i) break end end
end
local function G(c) return c.ns.G() end
local function now(c) return c.env.GetServerTime() end
local function count(t) local n = 0 for _ in pairs(t or {}) do n = n + 1 end return n end
local function copy(v)
	if type(v) ~= "table" then return v end
	local out = {}
	for k, x in pairs(v) do out[k] = copy(x) end
	return out
end
local function printed(c, text) local n = 0 for _, line in ipairs(c.printed) do if line:find(text, 1, true) then n = n + 1 end end return n end

-- A fresh guild for each part, so no part depends on what another left behind.
-- setup: what the game tells each client before the addon loads (ranks, whispers)
local function Guild(setup)
	clients, timers = {}, {}
	GUILD_SAID, OFFICER_SAID, WHISPERED, WHISPERS = nil, nil, nil, 0
	local roster = {
		{ "Gina Marsh", 0, "Paladin" }, { "Olan Pike", 1, "Warlock" }, { "Odda Rune", 1, "Mage" }, { "Rook Tarn", 2, "Rogue" },
		{ "Mira Dale", 3, "Priest" }, { "Pell Voss", 3, "Druid" }, { "Mira Alt", 4, "Hunter" }, { "Olan Alt", 4, "Shaman" },
	}
	local function Rank(name)
		for _, r in ipairs(roster) do if r[1] == name then return r[2] end end
	end
	local function Join(name, db)
		local first, surname = name:match("^(%S+) (.+)$")
		local c = NewClient(first, surname, GUILD, Rank(name), roster, db)
		if setup then setup(c, Rank(name)) end
		return boot(c)
	end
	return Join, roster
end

-- Every whole message sent on a channel, reassembled as a receiver does: { from, to, m }
local function Said(log, decode)
	local parts, out = {}, {}
	for _, said in ipairs(log or {}) do
		local key = said.from .. ">" .. (said.to or "")
		local control, body, text = said.text:sub(1, 1), said.text:sub(2), nil
		if control == "W" then text = body
		elseif control == "F" then parts[key] = { body }
		elseif parts[key] then
			table.insert(parts[key], body)
			if control == "L" then text = table.concat(parts[key]) parts[key] = nil end
		end
		local m = text and decode(text)
		if type(m) == "table" then out[#out + 1] = { from = said.from, to = said.to, m = m } end
	end
	return out
end
local function Kinds(log, decode)
	local n = {}
	for _, said in ipairs(Said(log, decode)) do n[said.m.k] = (n[said.m.k] or 0) + 1 end
	return n
end
local function Text(c, name) return table.concat(c.ns.Store.List(name), ",") end

-- 1. A second character of the same account
do
	local Join = Guild()
	local O = Join("Olan Pike")
	local M = Join("Mira Dale")
	Run(30)
	M.ns.Store.Add(101) M.ns.Store.Add(102) M.ns.Store.Add(103)
	Run(10)
	local db = M.env.LeatherGearSolidDB
	quit(M)
	local alt = Join("Mira Alt", db)
	Run(40)
	local kept = db.guilds[GUILD].wish["Mira Dale"]
	check("alt: logging in on another character of the account leaves the first one's wishlist alone", kept ~= nil and kept.items ~= nil and #kept.items == 3 and kept.salt ~= nil)
	alt.ns.Store.Add(201)
	Run(10)
	-- An officer passes on the first character's list as a hash, as for anyone
	O.ns.Comm.Send({ k = "W", n = "Mira Dale", t = now(O) + 5, h = ("ab"):rep(16), c = 3 })
	Run(10)
	kept = db.guilds[GUILD].wish["Mira Dale"]
	check("alt: nor does what the guild says of it take the list away", kept ~= nil and kept.items ~= nil and #kept.items == 3)
	quit(alt)
	local back = Join("Mira Dale", db)
	Run(40)
	check("alt: back on the first character the list is there to read and to change", #back.ns.Store.List("Mira Dale") == 3 and back.ns.Store.Add(104) == true)
	check("alt: and the second character's own list is kept as well", #(db.guilds[GUILD].wish["Mira Alt"].items or {}) == 1)
end

-- 2. A member with a changed addon
do
	local Join = Guild()
	local O, M, P = Join("Olan Pike"), Join("Mira Dale"), Join("Pell Voss")
	Run(30)
	M.ns.Store.Add(101) M.ns.Store.Add(102)
	Run(10)
	local before = G(M).wish["Mira Dale"].t
	P.ns.Comm.Send({ k = "W", n = "Mira Dale", t = now(P) + 800, h = ("cd"):rep(16), c = 9 })
	Run(10)
	check("changed addon: a member's word about another member's list moves nothing on that member's own computer", G(M).wish["Mira Dale"].t == before, G(M).wish["Mira Dale"].t - before)

	-- A poll, and votes in the names of people who do not exist
	local poll = O.ns.Share.CreatePoll("Raid on Sunday?", { "Yes", "No" }, 3)
	Run(15)
	for i = 1, 5 do
		P.ns.Comm.Send({ k = "X", c = "Y", r = { { id = poll .. "/Nobody " .. i, t = now(P), n = "Nobody " .. i, e = poll, c = 2, at = now(P) } } })
	end
	M.ns.Share.Vote(poll, 1)
	Run(15)
	local counts, total = O.ns.Share.Tally(poll)
	check("changed addon: votes in the names of people who are not in the guild count for nothing", total == 1 and counts[1] == 1 and counts[2] == 0, total)

	-- Escape codes in a name: an icon, a color or a link drawn where a name should be
	O.ns.Comm.Send({ k = "A", r = { { id = "bad-1", t = now(O), item = 101, to = "Mira|TInterface\\Icons\\x:64|t Dale", by = "Olan|cffff0000 Pike" } } })
	P.ns.Comm.Send({ k = "X", c = "Y", r = { { id = poll .. "/Pell|cff00ff00 Voss", t = now(P), n = "Pell|cff00ff00 Voss", e = poll, c = 1, at = now(P) } } })
	Run(10)
	local award, vote = G(M).awards["bad-1"], G(M).maybe.Y[poll .. "/Pell|cff00ff00 Voss"]
	check("changed addon: a name is kept without the game's escape codes", award ~= nil and not award.to:find("|", 1, true) and not award.by:find("|", 1, true)
		and vote ~= nil and not vote.n:find("|", 1, true))

	-- The group finder as a way to fill everyone's chat
	local lines = printed(M, "is forming a group")
	for i = 1, 6 do P.ns.Comm.Send({ k = "F", w = "Spam number " .. i, n = "T", r = "D" }) end
	Run(10)
	check("changed addon: groups, made up or not, put nothing in chat now that the Groups page is gone", printed(M, "is forming a group") - lines == 0, printed(M, "is forming a group") - lines)
end

-- 3. Someone outside the guild with an officer's name
do
	local Join = Guild()
	local O, M = Join("Olan Pike"), Join("Mira Dale")
	Run(30)
	M.ns.Store.Add(101) M.ns.Store.Add(102)
	Run(10)
	O.ns.Store.SetLock(true)
	Run(30)
	check("impostor: the lists are locked and the officer holds the member's", #O.ns.Store.List("Mira Dale") == 2)
	-- Same name on another server: the game lets anyone whisper anyone
	local X = boot(NewClient("Olan", "Pike", "Other Guild", 0, { { "Olan Pike", 0, "Rogue" } }))
	X.realm = "99"
	Run(30)
	X.ns.Comm.Send({ k = "WL", at = G(M).seal.at, n = "Mira Dale", t = now(X) + 60, i = { 999 }, by = "Olan Pike" }, 1, "WHISPER", "Mira Dale-77")
	Run(10)
	local mine = M.ns.Store.List("Mira Dale")
	check("impostor: a whisper from outside the guild under an officer's name changes no list", #mine == 2 and mine[1] == 101, #mine)
end

-- 4. An officer who was away when the lists were locked
do
	local Join = Guild()
	local O, M = Join("Olan Pike"), Join("Mira Dale")
	local late = Join("Odda Rune")
	Run(30)
	M.ns.Store.Add(101) M.ns.Store.Add(102)
	Run(10)
	check("away officer: a lock time is set", O.ns.Store.SetLockAt(now(O) + 120) == true)
	Run(20)
	-- She logs off holding the lists as open, with the lock time still ahead
	local stale = copy(late.env.LeatherGearSolidDB)
	quit(late)
	Run(200)
	check("away officer: the lists locked by themselves and the officer who was on holds the member's list", O.ns.Store.Locked() and #O.ns.Store.List("Mira Dale") == 2)
	local sealed = G(O).seal.at
	-- The member logs off: only an officer holds her list now
	quit(M)
	-- Six times over, each time knowing only what she knew when she left
	for round = 1, 6 do
		late = Join("Odda Rune", copy(stale))
		Run(150)
		if round < 6 then
			quit(late)
			Run(5)
		end
	end
	check("away officer: logging in after the lock does not lock the lists again over the seal the guild has", G(O).seal.at == sealed, G(O).seal.at - sealed)
	check("away officer: and the list the first officer was shown is still there", #O.ns.Store.List("Mira Dale") == 2)
	check("away officer: she is handed the same seal and the list", G(late).seal.at == sealed and #late.ns.Store.List("Mira Dale") == 2)
end

-- 5. A list changed while no officer could hear of it
do
	local Join = Guild()
	local O, M, P = Join("Olan Pike"), Join("Mira Dale"), Join("Pell Voss")
	Run(30)
	M.ns.Store.Add(101) M.ns.Store.Add(102) P.ns.Store.Add(301)
	Run(10)
	local odb, mdb = O.env.LeatherGearSolidDB, M.env.LeatherGearSolidDB
	quit(O)
	M.ns.Store.Add(103)
	Run(10)
	quit(M)
	O = Join("Olan Pike", odb)
	Run(70)
	O.ns.Store.SetLock(true)
	Run(40)
	check("late list: the lists are locked with the member away, and what was sealed for her is the list the officer last heard of",
		Text(O, "Pell Voss") == "301" and G(O).seal.h["Mira Dale"] ~= nil and P.ns.Store.Delivery() == "held")
	M = Join("Mira Dale", mdb)
	Run(70)
	local waits = O.ns.Store.Late()["Mira Dale"]
	check("late list: her list, changed before the lock, is not the sealed one: it waits with the officer and counts for nothing yet",
		Text(O, "Mira Dale") == "" and waits ~= nil and table.concat(waits.items, ",") == "101,102,103" and #O.ns.Store.Wanters(103) == 0)
	check("late list: she is told that it waits for an officer", (M.ns.Store.Delivery()) == "late", (M.ns.Store.Delivery()))
	check("late list: a member cannot take a list into the lock", M.ns.Store.TakeLate("Mira Dale") == false and P.ns.Store.TakeLate("Mira Dale") == false)
	check("late list: an officer takes it", O.ns.Store.TakeLate("Mira Dale") == true)
	Run(20)
	check("late list: from then on it is her list, on the officer's computer and on her own", Text(O, "Mira Dale") == "101,102,103" and Text(M, "Mira Dale") == "101,102,103"
		and (M.ns.Store.Delivery()) == "changed" and next(O.ns.Store.Late()) == nil and #O.ns.Store.Wanters(103) == 1)
	check("late list: and no other member holds it", G(P).wish["Mira Dale"].items == nil and G(P).shown == nil and G(P).late == nil)
	local D = Join("Odda Rune")
	Run(90)
	check("late list: an officer who logs in later is passed the list as it was taken", Text(D, "Mira Dale") == "101,102,103" and Text(D, "Pell Voss") == "301")
	local guild = Kinds(GUILD_SAID, O.ns.Comm.Decode)
	check("late list: none of it was said to the guild", (guild.WL or 0) == 0 and (guild.LH or 0) == 0 and (guild.LA or 0) == 0 and (guild.LQ or 0) > 0, guild.WL)
end

do
	-- A list the officer who locked never heard of at all: written while no officer was on
	local Join = Guild()
	local O, M = Join("Olan Pike"), Join("Mira Dale")
	Run(30)
	local odb = O.env.LeatherGearSolidDB
	quit(O)
	M.ns.Store.Add(101) M.ns.Store.Add(102)
	Run(10)
	local mdb = M.env.LeatherGearSolidDB
	quit(M)
	O = Join("Olan Pike", odb)
	Run(70)
	O.ns.Store.SetLock(true)
	Run(40)
	check("unheard list: nothing of hers was sealed", G(O).seal.h["Mira Dale"] == nil and O.ns.Store.Count("Mira Dale") == 0)
	M = Join("Mira Dale", mdb)
	Run(45)
	local waits = O.ns.Store.Late()["Mira Dale"]
	check("unheard list: within the minute of her logging in it waits with the officer as a late list", waits ~= nil and table.concat(waits.items, ",") == "101,102"
		and (M.ns.Store.Delivery()) == "late", (M.ns.Store.Delivery()))
	check("unheard list: taken in, it is her list", O.ns.Store.TakeLate("Mira Dale") == true)
	Run(15)
	check("unheard list: on both computers", Text(O, "Mira Dale") == "101,102" and Text(M, "Mira Dale") == "101,102" and (M.ns.Store.Delivery()) == "changed")
end

-- 6. A list left by an officer, and a member who lost their saved data
do
	local Join = Guild()
	local O, M, P = Join("Olan Pike"), Join("Mira Dale"), Join("Pell Voss")
	Run(30)
	M.ns.Store.Add(101) M.ns.Store.Add(102) P.ns.Store.Add(301)
	Run(10)
	check("delivery: nothing to say while the lists are open", M.ns.Store.Delivery() == nil)
	local odb, mdb = O.env.LeatherGearSolidDB, M.env.LeatherGearSolidDB
	quit(O)
	P.ns.Store.Add(302)
	Run(10)
	O = Join("Olan Pike", odb)
	quit(P)
	Run(70)
	O.ns.Store.SetLock(true)
	Run(40)
	check("delivery: the member whose list was sealed is told an officer has it", (M.ns.Store.Delivery()) == "held" and select(2, M.ns.Store.Delivery()) == "Olan Pike")
	P = Join("Pell Voss", P.env.LeatherGearSolidDB)
	Run(70)
	check("left list: a late list is left by the officer", O.ns.Store.Late()["Pell Voss"] ~= nil and O.ns.Store.LeaveLate("Pell Voss") == true and Text(O, "Pell Voss") == "")
	local asked = (Kinds(GUILD_SAID, O.ns.Comm.Decode).LQ or 0)
	P.ns.Store.Hello() O.ns.Store.Hello()
	Run(60)
	check("left list: and it is not asked for again", O.ns.Store.Late()["Pell Voss"] == nil and (Kinds(GUILD_SAID, O.ns.Comm.Decode).LQ or 0) == asked)
	-- Her saved data are gone (new computer or reinstall)
	quit(M)
	M = Join("Mira Dale")
	Run(120)
	check("lost data: the member's own list comes back to her from an officer, under the lock", Text(M, "Mira Dale") == "101,102" and (M.ns.Store.Delivery()) == "held", Text(M, "Mira Dale"))
	check("lost data: and it is the list that was sealed, hash and all", G(M).wish["Mira Dale"].h == G(M).seal.h["Mira Dale"])
	-- A list handed back that is not the sealed one is not taken
	quit(M)
	M = Join("Mira Dale")
	Run(20)
	O.ns.Comm.Send({ k = "WL", at = G(O).seal.at, n = "Mira Dale", t = now(O), i = { 999 }, x = "notthesalt", back = true }, 1, "WHISPER", "Mira Dale-77")
	Run(8)
	check("lost data: what is handed back has to give the sealed hash", Text(M, "Mira Dale") ~= "999")
end

-- 7. Two officers who each locked the lists
do
	local Join = Guild()
	local O, D, M, P = Join("Olan Pike"), Join("Odda Rune"), Join("Mira Dale"), Join("Pell Voss")
	Run(30)
	M.ns.Store.Add(101) M.ns.Store.Add(102) P.ns.Store.Add(301)
	Run(10)
	local ddb = copy(D.env.LeatherGearSolidDB)
	quit(D)
	O.ns.Store.SetLock(true)
	Run(40)
	check("two seals: the first officer locks and is shown both lists", Text(O, "Mira Dale") == "101,102" and Text(O, "Pell Voss") == "301")
	check("two seals: an officer changes a locked list", O.ns.Store.Add(303, "Pell Voss") == true)
	Run(20)
	local first = G(O).seal.at
	local odb = O.env.LeatherGearSolidDB
	quit(O) quit(M) quit(P)
	-- The second officer was away throughout, meets nobody who can tell her, and locks the lists
	-- herself
	D = Join("Odda Rune", ddb)
	Run(70)
	D.ns.Store.SetLock(true)
	Run(30)
	check("two seals: the second officer seals on her own and is shown nothing, with the members away", G(D).seal.at ~= first and Text(D, "Mira Dale") == "")
	O = Join("Olan Pike", odb)
	Run(120)
	check("two seals: the two end up under one seal, the newer one", G(O).seal.at == G(D).seal.at and G(O).seal.at ~= first)
	check("two seals: what the first officer was shown is kept under it, and what he changed", Text(O, "Mira Dale") == "101,102" and Text(O, "Pell Voss") == "301,303", Text(O, "Pell Voss"))
	check("two seals: and is passed on to the second officer, with the members still away", Text(D, "Mira Dale") == "101,102" and Text(D, "Pell Voss") == "301,303")
end

-- 8. Officer chat read further down the ranks than the officers
do
	-- Rank 3 reads officer chat without being an officer, so it hears the officers' channel
	local Join = Guild(function(c, rank)
		c.readsOfficerChat = function(index) return index <= 1 or index == 3 end
		c.officerChat = rank <= 1 or rank == 3
	end)
	local O, M, P = Join("Olan Pike"), Join("Mira Dale"), Join("Pell Voss")
	Run(30)
	check("wide officer chat: the officers are still the first two ranks, and their channel is not theirs alone",
		O.ns.IsOfficer("Olan Pike") and not O.ns.IsOfficer("Pell Voss") and O.ns.OfficerChannelPrivate() == false and P.ns.OfficerChannelPrivate() == false)
	M.ns.Store.Add(101) M.ns.Store.Add(102) P.ns.Store.Add(301)
	Run(10)
	O.ns.Store.SetLock(true)
	Run(40)
	quit(M)
	local D = Join("Odda Rune")
	Run(120)
	check("wide officer chat: a second officer is still passed the lists, with their owner away", Text(D, "Mira Dale") == "101,102" and Text(D, "Pell Voss") == "301")
	check("wide officer chat: an officer's change reaches the other officer", O.ns.Store.Add(999, "Mira Dale") == true)
	Run(20)
	check("wide officer chat: as it was made", Text(D, "Mira Dale") == "101,102,999")
	local officers, guild = Kinds(OFFICER_SAID, O.ns.Comm.Decode), Kinds(GUILD_SAID, O.ns.Comm.Decode)
	check("wide officer chat: no list and no word of who holds which was said on the officers' channel or to the guild",
		(officers.WL or 0) == 0 and (officers.LH or 0) == 0 and (guild.WL or 0) == 0 and (guild.LH or 0) == 0, officers.WL)
	check("wide officer chat: the member who reads officer chat holds no list but his own", G(P).shown == nil and G(P).late == nil and G(P).wish["Mira Dale"].items == nil)
	local whispered = 0
	for _, said in ipairs(Said(WHISPERED, O.ns.Comm.Decode)) do
		if said.m.k == "WL" or said.m.k == "LH" then
			whispered = whispered + 1
			local to = said.to:match("^([^%-]+)")
			check("wide officer chat: a whispered " .. said.m.k .. " goes to an officer or to the list's own member (" .. said.from .. " to " .. to .. ")",
				O.ns.IsOfficer(to) or (said.m.k == "WL" and said.m.n == to))
		end
	end
	check("wide officer chat: the lists went by whisper", whispered > 0, whispered)
end

-- 9. Where the officers' channel is theirs alone, it is used
do
	local Join = Guild()
	local O, M = Join("Olan Pike"), Join("Mira Dale")
	Run(30)
	M.ns.Store.Add(101)
	Run(10)
	O.ns.Store.SetLock(true)
	Run(40)
	quit(M)
	local D = Join("Odda Rune")
	Run(120)
	local officers = Kinds(OFFICER_SAID, O.ns.Comm.Decode)
	check("officers' channel: private by the guild's ranks, it carries the lists between officers", O.ns.OfficerChannelPrivate() == true and Text(D, "Mira Dale") == "101" and (officers.WL or 0) > 0)
end

-- 10. Whether the game carries whispers between addons
do
	local Join = Guild()
	local O = Join("Olan Pike")
	check("whisper test: not known right after logging in", O.ns.Comm.Whispers() == nil)
	Run(60)
	check("whisper test: a whisper to ourselves came back, so the game carries them", O.ns.Comm.Whispers() == true)
	O.ns.UI.Open("wishes") Run(1)
	check("whisper test: the officers' page says so before anything is locked", O.ns.lockRows.lock.note.text:find("Whispers between addons work here", 1, true) ~= nil, O.ns.lockRows.lock.note.text)
	Join = Guild(function(c) c.whisperCode = 9 end)
	local R = Join("Olan Pike")
	Run(200)
	local state, code = R.ns.Comm.Whispers()
	check("whisper test: refused by the game, it is known not to work, with the number the game gave", state == false and code == 9, tostring(state) .. " " .. tostring(code))
	R.ns.UI.Open("wishes") Run(1)
	check("whisper test: and the page says that, with the game's answer", R.ns.lockRows.lock.note.text:find("carries no whispers between addons here (answer 9)", 1, true) ~= nil, R.ns.lockRows.lock.note.text)
	Join = Guild(function(c) c.whispersLost = true end)
	local L = Join("Olan Pike")
	Run(200)
	check("whisper test: taken by the game and never delivered, it is known not to work", L.ns.Comm.Whispers() == false)
	check("whisper test: three tries and no more", WHISPERS == 3, WHISPERS)
end

-- 11. The options the officers set for the guild
do
	local Join = Guild()
	local O, M, P = Join("Olan Pike"), Join("Mira Dale"), Join("Pell Voss")
	local D = Join("Odda Rune")
	Run(30)
	check("options: as the addon has them by itself", M.ns.Store.Opt("first") == true and M.ns.Store.Opt("tie") == "roll" and M.ns.Store.Opt("mv") == nil and #M.ns.Store.Rules() == 5)
	check("options: a member cannot set one", M.ns.Store.SetOpt("first", false) == false and M.ns.Store.Opt("first") == true)
	M.ns.Comm.Send({ k = "O", t = now(M) + 5, by = "Olan Pike", v = { first = false } })
	Run(10)
	check("options: nor pass one on under an officer's name", P.ns.Store.Opt("first") == true and O.ns.Store.Opt("first") == true)
	check("options: an officer sets one", O.ns.Store.SetOpt("first", false) == true)
	Run(10)
	check("options: it reaches the members", M.ns.Store.Opt("first") == false and P.ns.Store.Opt("first") == false and #M.ns.Store.Rules() == 5)
	-- A key from a later version: kept and passed on as it came
	O.ns.Comm.Send({ k = "O", t = now(O) + 2, by = "Olan Pike", v = { first = false, later = "x|cffff0000y", size = 25, ["bad key!"] = 1, deep = { 1 } } })
	Run(10)
	local v = G(M).opts.v
	check("options: a key this version does not know is kept as it came, without what cannot be shown", v.later == "xcffff0000y" and v.size == 25 and v["bad key!"] == nil and v.deep == nil and v.first == false)
	check("options: an officer holds it the same way", G(D).opts.v.size == 25 and G(D).opts.v.later == "xcffff0000y")
	local late = Join("Gina Marsh")
	Run(90)
	check("options: an officer who logs in later is handed them by an officer, the unknown key too", late.ns.Store.Opt("first") == false and G(late).opts.v.size == 25 and G(O).opts.v.size == 25)
	quit(O) quit(D) quit(late)
	local N = Join("Mira Alt")
	Run(90)
	check("options: a member does not hand them on: they are an officer's word", N.ns.Store.Opt("first") == true and G(N).opts.t == 0)

end
do
	local Join = Guild()
	local O, M, P = Join("Olan Pike"), Join("Mira Dale"), Join("Pell Voss")
	Run(30)
	M.ns.Store.Add(101) M.ns.Store.Add(102) P.ns.Store.Add(201) P.ns.Store.Add(102)
	Run(10)
	O.ns.Store.SetLock(true)
	Run(40)
	local S = O.ns.Store
	S.Award(101, "Mira Dale", 1)
	Run(5)
	local w = S.Wanters(102)
	check("rules: her number 1 is used up and nothing moves up, so her number 2 ties with his number 2", S.Prio("Mira Dale", 102) == 2 and S.Prio("Pell Voss", 102) == 2 and w[1].tie and w[2].tie)
	S.SetOpt("tie", "loot")
	w = S.Wanters(102)
	check("rules: with the least loot first, the one who has had nothing wins the same number", w[1].name == "Pell Voss" and w[1].winner and not w[1].tie and not w[2].tie)
	S.SetOpt("first", false)
	w = S.Wanters(102)
	check("rules: a number stays with its item whatever an older option says", S.Prio("Mira Dale", 102) == 2 and S.Prio("Mira Dale", 101) == nil and w[1].name == "Pell Voss")
	Run(10)
	check("rules: a member's own addon counts her own list the same way", M.ns.Store.Prio("Mira Dale", 102) == 2)
	S.SetOpt("tie", nil) S.SetOpt("first", nil)
	Run(10)
	check("rules: taken away again, they are as the addon has them", M.ns.Store.Opt("first") == true and M.ns.Store.Opt("tie") == "roll" and M.ns.Store.Prio("Mira Dale", 102) == 2)
end

-- 12. The lock time and an older addon
do
	local Join = Guild()
	local O, D, M = Join("Olan Pike"), Join("Odda Rune"), Join("Mira Dale")
	Run(30)
	M.ns.Store.Add(101)
	Run(10)
	local at = now(O) + 3600
	O.ns.Store.SetLockAt(at)
	Run(10)
	local old, new = 0, 0
	for _, said in ipairs(Said(GUILD_SAID, O.ns.Comm.Decode)) do
		if said.m.k == "S" then
			if said.m.la ~= nil then old = old + 1 end
			if said.m.lt == at then new = new + 1 end
		end
	end
	check("lock time: said under a name an addon of before does not read, so that it cannot lock the lists its own way", old == 0 and new > 0 and M.ns.Store.LockAt() == at)
	-- An officer on an older addon sets one: taken, and restated the new way by an officer here
	local later = at + 1800
	D.ns.Comm.Send({ k = "S", t = now(D) + 1, by = "Odda Rune", lock = false, la = later })
	Run(10)
	check("lock time: one set by an officer's addon of before is taken", M.ns.Store.LockAt() == later and O.ns.Store.LockAt() == later)
	O.ns.Store.Hello()
	Run(20)
	local last
	for _, said in ipairs(Said(GUILD_SAID, O.ns.Comm.Decode)) do
		if said.m.k == "S" then last = said.m end
	end
	check("lock time: and is said again the new way by the next officer's hello", last ~= nil and last.lt == later and last.la == nil and M.ns.Store.LockAt() == later)

	-- An officer on an older addon locks the lists: a lock and no seal
	D.ns.Comm.Send({ k = "S", t = now(D) + 2, by = "Odda Rune", lock = true })
	Run(30)
	check("old lock: locked by an addon of before, the lists are locked and nothing is sealed", M.ns.Store.Locked() and O.ns.Store.SealInfo() == nil and Text(O, "Mira Dale") == "")
	Run(400)
	check("old lock: an officer's addon here seals them, and the lists are shown to the officers", O.ns.Store.SealInfo() ~= nil and Text(O, "Mira Dale") == "101" and Text(D, "Mira Dale") == "101", Text(O, "Mira Dale"))
end

-- 13. Who keeps the shown lists
do
	local Join, roster = Guild()
	local O, M = Join("Olan Pike"), Join("Mira Dale")
	Run(30)
	M.ns.Store.Add(101)
	Run(10)
	O.ns.Store.SetLock(true)
	Run(40)
	local odb = O.env.LeatherGearSolidDB
	quit(O)
	local alt = Join("Olan Alt", odb)
	Run(60)
	local g = odb.guilds[GUILD]
	check("officer's alt: the lists an officer holds stay on the account when another character of it logs in", g.shown ~= nil and g.shown.l["Mira Dale"] ~= nil)
	check("officer's alt: and are not shown to that character, who is no officer", Text(alt, "Mira Dale") == "" and #alt.ns.Store.Wanters(101) == 0)
	quit(alt)
	O = Join("Olan Pike", odb)
	Run(60)
	check("officer's alt: back on the officer they are there, with the member away or not", Text(O, "Mira Dale") == "101")
	-- Stepped down: nothing of the lists stays
	quit(O)
	for _, r in ipairs(roster) do if r[1] == "Olan Pike" then r[2] = 3 end end
	alt = Join("Olan Alt", odb)
	Run(60)
	check("stepped down: once no character of the account is an officer, the lists are gone from it", g.shown == nil and g.late == nil)
end
do
	-- The first three ranks are officers here, and the game is slow to say so
	local slow = true
	local Join = Guild(function(c, rank)
		c.officerRanks = 2
		c.officerChat = rank <= 2
		if rank == 2 then c.ranksUnread = slow end
	end)
	local O, M = Join("Olan Pike"), Join("Mira Dale")
	local R = Join("Rook Tarn")
	R.ranksUnread = false
	R.ns.autoRank = nil
	Run(30)
	M.ns.Store.Add(101)
	Run(10)
	O.ns.Store.SetLock(true)
	Run(60)
	check("slow ranks: an officer of the third rank holds the lists", R.ns.IsOfficer("Rook Tarn") and Text(R, "Mira Dale") == "101")
	local rdb = R.env.LeatherGearSolidDB
	quit(R) quit(O) quit(M)
	R = Join("Rook Tarn", rdb)
	Run(60)
	check("slow ranks: logging in before the game has said who the officers are throws nothing away", not R.ns.RankKnown() and rdb.guilds[GUILD].shown ~= nil and rdb.guilds[GUILD].shown.l["Mira Dale"] ~= nil)
	R.ranksUnread = false
	Event(R, "GUILD_RANKS_UPDATE")
	R.ns.Store.Hello()
	Run(10)
	check("slow ranks: and once it has, the officer reads them again", R.ns.RankKnown() and Text(R, "Mira Dale") == "101")
end

-- 14. The lists locking by themselves
do
	local Join = Guild()
	local G1, O, D, M = Join("Gina Marsh"), Join("Olan Pike"), Join("Odda Rune"), Join("Mira Dale")
	Run(60)
	M.ns.Store.Add(101)
	Run(10)
	local at = now(O) + 100
	O.ns.Store.SetLockAt(at)
	Run(99)
	-- Changed in the last second before the lock time: it is the list that counts
	M.ns.Store.Add(102)
	Run(200)
	local seals = {}
	for _, said in ipairs(Said(GUILD_SAID, O.ns.Comm.Decode)) do
		if said.m.k == "ZS" and said.m.on then seals[said.m.at] = said.m.by end
	end
	check("auto lock: with three officers online the lists are sealed once, by one of them", count(seals) == 1 and O.ns.Store.Locked() and G(O).seal.at >= at + 20, count(seals))
	check("auto lock: a list changed in the last second before the lock time is the one sealed and shown", Text(O, "Mira Dale") == "101,102" and Text(D, "Mira Dale") == "101,102" and (M.ns.Store.Delivery()) == "held")
	check("auto lock: after the lock time the member can change nothing", M.ns.Store.Add(103) == false)
end
do
	-- Nobody online at the lock time: the first officer to log in later locks, once the guild answered
	local Join = Guild()
	local O, M = Join("Olan Pike"), Join("Mira Dale")
	Run(60)
	M.ns.Store.Add(101)
	Run(10)
	O.ns.Store.SetLockAt(now(O) + 100)
	Run(20)
	local odb = O.env.LeatherGearSolidDB
	quit(O)
	Run(3600)
	check("auto lock: with no officer on, the lists are closed at the lock time and not sealed yet", M.ns.Store.Locked() and M.ns.Store.Add(103) == false and M.ns.Store.SealInfo() == nil)
	O = Join("Olan Pike", odb)
	Run(40)
	check("auto lock: an officer who logs in does not lock in the first half minute, before the guild has answered", O.ns.Store.SealInfo() == nil)
	Run(140)
	check("auto lock: and then does, and is shown the list", O.ns.Store.SealInfo() ~= nil and Text(O, "Mira Dale") == "101")
end
do
	-- A guildmate says there is a newer lock than the officer's own
	local Join = Guild()
	local O, M, P = Join("Olan Pike"), Join("Mira Dale"), Join("Pell Voss")
	Run(60)
	M.ns.Store.Add(101)
	Run(10)
	O.ns.Store.SetLockAt(now(O) + 100)
	Run(20)
	local hello = { k = "H", v = "test", w = {}, an = 0, at = 0, cn = 0, ct = 0, s = now(P) + 30, sr = 0, r = 0, tm = 0, ss = now(P) + 30 }
	P.ns.Comm.Send(hello)
	Run(300)
	check("newer lock: told of a newer lock that no officer hands over, the officer's addon does not lock on its own news", not G(O).settings.lock and O.ns.Store.SealInfo() == nil)
	local ok, why = O.ns.Store.SetLock(true)
	check("newer lock: nor does the officer's own click, for the first ten minutes", ok == false and type(why) == "string" and not G(O).settings.lock)
	Run(600)
	check("newer lock: after that the click locks", O.ns.Store.SetLock(true) == true and O.ns.Store.SealInfo() ~= nil)
	O.ns.Store.SetLock(false)
	Run(20)
	O.ns.Store.SetLockAt(now(O) + 60)
	Run(20)
	-- Only an officer's word holds it back for long: another officer's addon says it, then logs off
	local D = Join("Odda Rune")
	Run(5)
	hello.s, hello.ss = now(D) + 500, now(D) + 500
	D.ns.Comm.Send(hello)
	Run(2)
	quit(D)
	Run(3600)
	check("newer lock: told by an officer, it holds the lock time back for a day at most", not G(O).settings.lock)
	Run(86400)
	check("newer lock: and then the lists lock", G(O).settings.lock == true and O.ns.Store.SealInfo() ~= nil)
end

-- 15. Alerts
do
	local Join = Guild()
	local O, M, P = Join("Olan Pike"), Join("Mira Dale"), Join("Pell Voss")
	Run(60)
	check("alert: an officer posts a notice as an alert, a member cannot", O.ns.Share.PostNotice("Raid moved", "Thursday 20:00 instead of Wednesday.", true) == true
		and M.ns.Share.PostNotice("Mine", "x", true) == false)
	Run(15)
	local n, showing = M.ns.Alerts.Waiting()
	local box = M.ns.Alerts.box
	check("alert: every member's addon shows it in a box", n == 1 and showing ~= nil and showing.title == "Raid moved" and box ~= nil and box.shown and box.title.text == "Raid moved"
		and box.text.text == "Thursday 20:00 instead of Wednesday." and box.kind.text == "From the officers: Olan Pike", n)
	check("alert: and says it in chat, where it stays", printed(M, "Raid moved: Thursday 20:00 instead of Wednesday.") == 1)
	check("alert: the officer who posted it is not told his own news", O.ns.Alerts.Waiting() == 0)
	check("alert: it is still a notice on the Home page, for everyone", #P.ns.Share.Notices() == 1 and P.ns.Share.Notices()[1].al == true)
	box.ok:Click()
	Run(2)
	check("alert: read, it is closed", M.ns.Alerts.Waiting() == 0 and not box.shown)
	local mdb = M.env.LeatherGearSolidDB
	quit(M)
	M = Join("Mira Dale", mdb)
	Run(120)
	check("alert: and is not shown again at the next login", M.ns.Alerts.Waiting() == 0 and printed(M, "Raid moved") == 0)
	quit(M)
	local alt = Join("Mira Alt", mdb)
	Run(120)
	check("alert: nor on another character of the same account", alt.ns.Alerts.Waiting() == 0)
	-- A member with a changed addon passes on an alert under an officer's name
	P.ns.Alerts.box.ok:Click()
	P.ns.Comm.Send({ k = "X", c = "N", r = { { id = "9-Olan Pike", t = now(P), by = "Olan Pike", at = now(P), title = "Fake", text = "Send me your gold", al = true } } })
	Run(15)
	local listed = false
	for _, notice in ipairs(alt.ns.Share.Notices()) do if notice.title:find("Fake", 1, true) then listed = notice.unsure == true end end
	check("alert: an alert a member passes on is no alert: it is listed as unconfirmed and shown to nobody", alt.ns.Alerts.Waiting() == 0 and listed and printed(alt, "Fake") == 0)
	check("alert: a plain notice is no alert", O.ns.Share.PostNotice("Plain", "Read it on the Home page.") == true)
	Run(15)
	check("alert: and gives no box", alt.ns.Alerts.Waiting() == 0 and #alt.ns.Share.Notices() >= 2)
	alt.ns.db.ui.alerts = false
	O.ns.Share.PostNotice("Second", "x", true)
	Run(15)
	check("alert: with alerts turned off nothing is shown", alt.ns.Alerts.Waiting() == 0 and printed(alt, "Second") == 0)
	alt.ns.db.ui.alerts = nil
	alt.ns.Alerts.Check()
	check("alert: turned on again, what was missed is shown", alt.ns.Alerts.Waiting() == 1 and alt.ns.Alerts.box.title.text == "Second")
	-- Removed by the officer before a member logs in: nothing to show
	local id
	for _, notice in ipairs(O.ns.Share.Notices()) do if notice.title == "Second" then id = notice.id end end
	O.ns.Share.RemoveNotice(id)
	local N = Join("Pell Voss")
	Run(120)
	check("alert: one the officer removed is not shown to whoever logs in after", N.ns.Alerts.Waiting() == 1 and N.ns.Alerts.box.title.text == "Raid moved")
	-- In combat the box waits
	local F = Join("Rook Tarn")
	F.combat = true
	Run(120)
	check("alert: in a fight nothing is put on the screen", F.ns.Alerts.box == nil or not F.ns.Alerts.box.shown)
	F.combat = false
	Run(10)
	check("alert: after it the box comes", F.ns.Alerts.box ~= nil and F.ns.Alerts.box.shown and F.ns.Alerts.box.title.text == "Raid moved")
end
do
	-- The version the officers ask for
	local Join = Guild()
	local O, M, P = Join("Olan Pike"), Join("Mira Dale"), Join("Pell Voss")
	M.ns.VERSION, P.ns.VERSION, O.ns.VERSION = "2026.12.8.98", "2026.12.11.99", "2026.12.11.99"
	Run(60)
	O.ns.Store.SetOpt("mv", "2026.12.11.99")
	Run(15)
	M.ns.UI.Open("home") P.ns.UI.Open("home") Run(1)
	check("version: a member on an older version than the officers ask for sees it on Home, with no box",
		M.ns.BehindVersion() == "2026.12.11.99" and M.ns.homeTodo.lines[1].text.text == "An update is available"
		and not (M.ns.UI.confirmBox and M.ns.UI.confirmBox:IsShown())
		and (M.ns.Alerts.box == nil or M.ns.Alerts.box.title.text ~= "Update Leather Gear Solid"),
		tostring(M.ns.BehindVersion()) .. " / " .. tostring(M.ns.homeTodo and M.ns.homeTodo.lines[1].text.text))
	check("version: a member on that version is not", P.ns.BehindVersion() == nil and P.ns.homeTodo.lines[1].text.text ~= "An update is available"
		and (P.ns.Alerts.box == nil or P.ns.Alerts.box.title.text ~= "Update Leather Gear Solid")
		and (O.ns.Alerts.box == nil or O.ns.Alerts.box.title.text ~= "Update Leather Gear Solid"))
	check("version: older and newer are told apart by day and by number", O.ns.VersionOlder("2026.12.8.97", "2026.12.8.98") and O.ns.VersionOlder("2026.12.8.98", "2026.12.11.1")
		and not O.ns.VersionOlder("2026.12.11.1", "2026.12.8.98") and not O.ns.VersionOlder("2026.12.8.98", "2026.12.8.98") and not O.ns.VersionOlder("dev", "2026.12.8.98"))
	O.ns.UI.Open("notices") Run(1)
	local form = O.ns.noticeForm.version
	check("version: the officers' page says who is asked and that it can be stopped", form.button.text.text == "Stop asking" and form.note.text:find("Asking for 2026.12.11.99 or newer", 1, true) ~= nil, form.note.text)
	form.button:Click()
	Run(10)
	check("version: stopped, the officers are no longer asking", M.ns.Store.Opt("mv") == nil and form.button.text.text == "Ask to update")
	M.ns.VERSION = "2026.12.11.99"
	M.ns.UI.Open("home") Run(1)
	check("version: after updating, Home does not keep asking from a stored peer", M.ns.BehindVersion() == nil
		and M.ns.homeTodo.lines[1].text.text ~= "An update is available")
end
do
	-- The lock is coming
	local Join = Guild()
	local O, M, P = Join("Olan Pike"), Join("Mira Dale"), Join("Pell Voss")
	local R = Join("Rook Tarn")
	Run(60)
	O.ns.Store.SetRaid({ { r = "DPS", c = {}, s = {}, p = "Mira Dale" }, { r = "DPS", c = {}, s = {}, p = "Rook Tarn" } }, "Raid")
	R.ns.Store.Add(101) P.ns.Store.Add(201)
	Run(15)
	O.ns.Store.SetLockAt(now(O) + 3 * 86400)
	Run(15)
	check("lock coming: three days ahead nobody is told yet", M.ns.Alerts.Waiting() == 0 and printed(R, "The wishlists lock on") == 0)
	O.ns.Store.SetLockAt(now(O) + 86400)
	Run(15)
	check("lock coming: a raider with an empty wishlist is told in a box", M.ns.Alerts.Waiting() == 1 and M.ns.Alerts.box.title.text == "Your wishlist is empty")
	check("lock coming: a raider with a wishlist gets a line in chat", R.ns.Alerts.Waiting() == 0 and printed(R, "The wishlists lock on") == 1)
	check("lock coming: so does a member with a wishlist and no place on a team", P.ns.Alerts.Waiting() == 0 and printed(P, "The wishlists lock on") == 1)
	check("lock coming: the officer with no place and no list is left alone", O.ns.Alerts.Waiting() == 0)
	Run(3600)
	check("lock coming: once a day, not every half hour", printed(R, "The wishlists lock on") == 1)
end
do
	-- A game that does not carry whispers between addons
	local Join = Guild(function(c, rank) if rank >= 3 then c.whispersLost = true end end)
	local O, M = Join("Olan Pike"), Join("Mira Dale")
	Run(30)
	M.ns.Store.Add(101)
	Run(10)
	O.ns.Store.SetLock(true)
	Run(200)
	check("no whispers: the member is told the list cannot reach the officers", (M.ns.Store.Delivery()) == "waiting" and M.ns.Alerts.Waiting() == 1
		and M.ns.Alerts.box.title.text == "Your wishlist cannot reach the officers")
	M.ns.UI.Open("wish") Run(1)
	check("no whispers: and so does the member's own wishlist page", M.ns.wishFoot.text:find("it cannot be sent", 1, true) ~= nil, M.ns.wishFoot.text)
	O.ns.UI.Open("guildwish") Run(1)
	local row
	for _, d in ipairs(O.ns.guildWish.list) do if d.name == "Mira Dale" then row = d end end
	check("no whispers: the officers' page says the list has not come", row ~= nil and row.hidden and row.why == "Not received yet: sent when this member is online", row and row.why)
	-- Refused for everyone: nothing reaches the officer either
	Join = Guild(function(c) c.whisperCode = 9 end)
	O, M = Join("Olan Pike"), Join("Mira Dale")
	Run(30)
	M.ns.Store.Add(101)
	Run(10)
	O.ns.Store.SetLock(true)
	Run(200)
	check("no whispers: an officer is told that no list can reach him", Text(O, "Mira Dale") == "" and O.ns.Alerts.Waiting() == 1 and O.ns.Alerts.box.title.text == "Members' wishlists cannot reach you")
	O.ns.UI.Open("wishes") Run(1)
	check("no whispers: and the lock line on the officers' page says so", O.ns.lockRows.lock.note.text:find("No list can arrive", 1, true) ~= nil, O.ns.lockRows.lock.note.text)
end

-- 16. The pages
do
	local Join = Guild()
	local O, M, P = Join("Olan Pike"), Join("Mira Dale"), Join("Pell Voss")
	Run(30)
	M.ns.Store.Add(101) M.ns.Store.Add(102) P.ns.Store.Add(301)
	Run(10)
	-- Pell's addon is an old one, by its last hello
	local hello = { k = "H", v = "2026.12.7.90", w = {}, an = 0, at = 0, cn = 0, ct = 0, s = 0, sr = 0, r = 0, tm = 0 }
	P.ns.Comm.Send(hello)
	Run(5)
	local odb, mdb = O.env.LeatherGearSolidDB, M.env.LeatherGearSolidDB
	quit(O)
	M.ns.Store.Add(103)
	Run(10)
	quit(M) quit(P)
	O = Join("Olan Pike", odb)
	Run(70)
	O.ns.Store.SetLock(true)
	Run(40)
	M = Join("Mira Dale", mdb)
	Run(70)
	O.ns.UI.Open("guildwish") Run(1)
	local rows = {}
	for _, d in ipairs(O.ns.guildWish.list) do if d.name then rows[d.name] = d end end
	check("pages: a late list is shown as it is, to be taken or left", rows["Mira Dale"] ~= nil and rows["Mira Dale"].waits ~= nil and #rows["Mira Dale"].items == 3
		and rows["Mira Dale"].items[1].late == true and rows["Mira Dale"].n == "Late" and not rows["Mira Dale"].after)
	check("pages: a member on an old version is named as that", rows["Pell Voss"] ~= nil and rows["Pell Voss"].hidden
		and rows["Pell Voss"].why == "Old addon (2026.12.7.90): has to update before it can be sent", rows["Pell Voss"] and rows["Pell Voss"].why)
	check("pages: the officer is told in chat that a list waits", printed(O, "1 wishlist waits for an officer") == 1)
	O.ns.UI.Open("wishes") Run(1)
	local note = O.ns.lockRows.lock.note.text
	check("pages: the lock line counts what was sealed, what is here and what waits", note:find("2 lists sealed, 0 here, 1 to take in", 1, true) ~= nil and note:find("Seal ", 1, true) ~= nil, note)
	check("pages: the rules are written from the options", O.ns.lockRules().text:find("5. A number is won once", 1, true) ~= nil and O.ns.lockRules().text:find("nothing moves up", 1, true) ~= nil and O.ns.lockRows.tie.text.text == "Same number: /roll 100")
	O.ns.lockRows.tie:Click()
	Run(10)
	check("pages: a click changes a rule for the whole guild", M.ns.Store.Opt("tie") == "loot"
		and O.ns.lockRows.tie.text.text == "Same number: least loot" and O.ns.lockRules().text:find("fewest items", 1, true) ~= nil)
	M.ns.UI.Open("wish") Run(1)
	check("pages: the member's own page says where her list stands", M.ns.wishFoot.text == "3 of 40 items. Locked: not part of the lock yet. An officer has to take it in.", M.ns.wishFoot.text)
	O.ns.Store.TakeLate("Mira Dale")
	Run(20)
	M.ns.UI.Refresh() Run(1)
	check("pages: and that an officer took it in", M.ns.wishFoot.text == "3 of 40 items. Locked: changed by Olan Pike.", M.ns.wishFoot.text)
	for _, c in ipairs({ O, M }) do
		for _, page in ipairs(c.ns.Pages) do c.ns.UI.Open(page.key) Run(1) end
	end
	check("pages: every page opens for an officer and for a member", not ERRORS)
	-- The crafters page: any number of professions, all or none with one click
	M.ns.UI.Open("professions") Run(1)
	local all = #M.ns.craftersList.list
	M.ns.craftersPick.none() Run(1)
	local none = #M.ns.craftersList.list
	M.ns.craftersPick.toggle("Cooking") M.ns.craftersPick.toggle("Mining") Run(1)
	local two, only = #M.ns.craftersList.list, true
	for _, d in ipairs(M.ns.craftersList.list) do if d.prof ~= "Cooking" and d.prof ~= "Mining" then only = false end end
	M.ns.craftersPick.all() Run(1)
	check("pages: the crafters page shows all professions, none, or the ones picked", none == 0 and only and two <= all and #M.ns.craftersList.list == all
		and M.ns.craftersPick.label() == "All professions", none .. " " .. two .. " " .. all)
	local settings
	for _, page in ipairs(M.ns.Pages) do if page.key == "settings" then settings = page end end
	check("pages: alerts can be turned off under Settings", settings ~= nil and M.ns.Alerts.On() == true)
end

-- 17. The wishlist number an item was handed out on
do
	local Join = Guild()
	local O, D, M, P = Join("Olan Pike"), Join("Odda Rune"), Join("Mira Dale"), Join("Pell Voss")
	Run(30)
	M.ns.Store.Add(101) M.ns.Store.Add(102) P.ns.Store.Add(101) P.ns.Store.Add(201)
	Run(10)
	O.ns.Store.SetLock(true)
	Run(40)
	check("award number: an officer hands out a number 1", O.ns.Store.Award(101, "Mira Dale", 1) == true)
	Run(10)
	local id
	for key in pairs(G(O).awards) do id = key end
	local carried, numbers = 0, 0
	for _, said in ipairs(Said(GUILD_SAID, O.ns.Comm.Decode)) do
		if said.m.k == "A" then
			for _, r in pairs(said.m.r) do if r.p ~= nil then carried = carried + 1 end end
		end
		if said.m.k == "PT" or said.m.k == "PH" then numbers = numbers + 1 end
	end
	check("award number: the guild is told who got what, and not on which number", G(P).awards[id] ~= nil and G(P).awards[id].to == "Mira Dale" and carried == 0 and numbers == 0, carried)
	check("award number: it is not on another member's computer", G(P).awards[id].p == nil and G(P).prio == nil and (G(P).won == nil or G(P).won[id] == nil) and P.ns.Store.AwardNumber(G(P).awards[id]) == nil)
	check("award number: the player herself is told her own", G(M).won ~= nil and G(M).won[id] == 1 and G(M).prio == nil and G(M).awards[id].p == nil)
	check("award number: so her own page counts her number 1 as won: her next item is number 2", M.ns.Store.UsedFirst("Mira Dale") and M.ns.Store.Prio("Mira Dale", 102) == 2)
	check("award number: the other officer holds it and counts the same", G(D).prio ~= nil and G(D).prio[id] ~= nil and G(D).prio[id].p == 1 and D.ns.Store.UsedFirst("Mira Dale")
		and D.ns.Store.Prio("Mira Dale", 102) == 2 and D.ns.Store.AwardNumber(G(D).awards[id]) == 1)
	check("award number: a member counts nothing of another's from it", not P.ns.Store.UsedFirst("Mira Dale"))
	O.ns.UI.Open("history") Run(1)
	M.ns.UI.Open("history") Run(1)
	local officerRow, memberRow = O.ns.lootHistory().list[1], M.ns.lootHistory().list[1]
	check("award number: the loot history has no Prio column, for an officer or a member", officerRow ~= nil and officerRow.prio == nil and memberRow ~= nil and memberRow.prio == nil
		and O.ns.lootHistory().heads.prio == nil and M.ns.lootHistory().heads.prio == nil)
	-- An officer who logs in later, with the player away
	quit(M)
	local late = Join("Gina Marsh")
	Run(120)
	check("award number: an officer who logs in later is passed it by an officer", G(late).prio ~= nil and G(late).prio[id] ~= nil and G(late).prio[id].p == 1 and late.ns.Store.UsedFirst("Mira Dale"))
	-- An award made while the player is away: she is told when she is back
	check("award number: an award to a player who is away", O.ns.Store.Award(201, "Pell Voss", 2) == true)
	local pdb = P.env.LeatherGearSolidDB
	local second
	for key, a in pairs(G(O).awards) do if a.to == "Pell Voss" then second = key end end
	quit(P)
	check("award number: a second one", O.ns.Store.Award(101, "Pell Voss", 1) == true)
	Run(20)
	P = Join("Pell Voss", pdb)
	Run(60)
	local won = 0
	for _ in pairs(G(P).won or {}) do won = won + 1 end
	check("award number: she is told both of her own when she is back", won == 2 and P.ns.Store.UsedFirst("Pell Voss"), won)
	-- An officer on an older addon announces the number with the award, to everyone
	local now1 = now(D)
	D.ns.Comm.Send({ k = "A", r = { { id = now1 .. "-102-Mira Dale", t = now1, at = now1, item = 102, to = "Mira Dale", by = "Odda Rune", p = 2 } } })
	Run(10)
	local old = now1 .. "-102-Mira Dale"
	check("award number: said to the whole guild by an officer's addon of before, it is taken off the award on a member's computer", G(P).awards[old] ~= nil and G(P).awards[old].p == nil
		and (G(P).won or {})[old] == nil and G(P).prio == nil)
	check("award number: and kept by the officers, apart from the award", G(O).awards[old].p == nil and G(O).prio[old] ~= nil and G(O).prio[old].p == 2)
	-- What an older addon left in the saved data
	local g = G(P)
	g.awards[old].p = 2
	g.awards["1-5-Pell Voss"] = { id = "1-5-Pell Voss", t = 1, at = 1, item = 5, to = "Pell Voss", by = "Olan Pike", p = 3 }
	P.ns.Store.Hello()
	Run(5)
	check("award number: one an addon of before left with an award is taken off it, and kept only where it is the player's own", g.awards[old].p == nil and g.awards["1-5-Pell Voss"].p == nil
		and g.won["1-5-Pell Voss"] == 3 and g.won[old] == nil and g.prio == nil)
end
do
	-- Officer chat read lower down the ranks: the numbers go by whisper, as the lists do
	local Join = Guild(function(c, rank)
		c.readsOfficerChat = function(index) return index <= 1 or index == 3 end
		c.officerChat = rank <= 1 or rank == 3
	end)
	local O, D, M, P = Join("Olan Pike"), Join("Odda Rune"), Join("Mira Dale"), Join("Pell Voss")
	Run(30)
	M.ns.Store.Add(101)
	Run(10)
	O.ns.Store.SetLock(true)
	Run(40)
	O.ns.Store.Award(101, "Mira Dale", 1)
	Run(20)
	local id
	for key in pairs(G(O).awards) do id = key end
	local officers = Kinds(OFFICER_SAID, O.ns.Comm.Decode)
	check("award number: where officer chat is read by more than the officers, nothing of it is said there", (officers.PT or 0) == 0 and (officers.PH or 0) == 0 and G(D).prio ~= nil and G(D).prio[id] ~= nil
		and G(P).prio == nil and (G(P).won or {})[id] == nil and G(M).won[id] == 1)
end
do
	-- An officer's account keeps the numbers on an alt, and a member's never holds them
	local Join, roster = Guild()
	local O, M = Join("Olan Pike"), Join("Mira Dale")
	Run(30)
	M.ns.Store.Add(101)
	Run(10)
	O.ns.Store.SetLock(true)
	Run(40)
	O.ns.Store.Award(101, "Mira Dale", 1)
	Run(10)
	local odb = O.env.LeatherGearSolidDB
	quit(O)
	local alt = Join("Olan Alt", odb)
	Run(60)
	check("award number: the officers' numbers stay on the officer's account, and his other character counts nothing by them", odb.guilds[GUILD].prio ~= nil and not alt.ns.Store.UsedFirst("Mira Dale"))
	quit(alt)
	for _, r in ipairs(roster) do if r[1] == "Olan Pike" then r[2] = 3 end end
	alt = Join("Olan Alt", odb)
	Run(60)
	check("award number: stepped down, they are gone from it", odb.guilds[GUILD].prio == nil)
end

-- 18. Votes and answers in another member's name
-- The X records of a kind sent on the guild channel after the first `from` messages: { from, r }
local function Records(c, kind, from)
	local out, n = {}, 0
	for _, said in ipairs(GUILD_SAID or {}) do
		n = n + 1
	end
	local log = {}
	for i = (from or 0) + 1, n do log[#log + 1] = GUILD_SAID[i] end
	for _, said in ipairs(Said(log, c.ns.Comm.Decode)) do
		if said.m.k == "X" and said.m.c == kind then
			for _, r in pairs(said.m.r) do out[#out + 1] = { from = said.from, r = r } end
		end
	end
	return out
end
local function Asks(c, from)
	local log, n = {}, 0
	for i = (from or 0) + 1, #(GUILD_SAID or {}) do log[#log + 1] = GUILD_SAID[i] end
	for _, said in ipairs(Said(log, c.ns.Comm.Decode)) do
		if said.m.k == "Q" and type(said.m.xo) == "table" and (said.m.xo.Y or said.m.xo.G) then n = n + 1 end
	end
	return n
end
do
	local Join = Guild()
	local O, M, P, N = Join("Olan Pike"), Join("Mira Dale"), Join("Pell Voss"), Join("Mira Alt")
	Run(60)
	local poll = O.ns.Share.CreatePoll("Raid on Sunday?", { "Yes", "No" }, 3)
	local night = O.ns.Share.SaveEvent(nil, now(O) + 2 * 86400, "Barrow Deeps", "Invites 19:45")
	Run(15)
	M.ns.Share.Vote(poll, 1) M.ns.Share.Sign(night, "yes")
	Run(15)
	-- Pell's changed addon: a vote and an answer for Rook, who does not run the addon, and for
	-- Mira, contradicting her own
	local t, asked, planned = now(P) + 5, G(P).polls[poll].at, G(P).events[night].at
	P.ns.Comm.Send({ k = "X", c = "Y", r = { { id = poll .. "/Rook Tarn", t = t, n = "Rook Tarn", e = poll, c = 2, at = asked }, { id = poll .. "/Mira Dale", t = t, n = "Mira Dale", e = poll, c = 2, at = asked } } })
	P.ns.Comm.Send({ k = "X", c = "G", r = { { id = night .. "/Rook Tarn", t = t, n = "Rook Tarn", e = night, s = "no", at = planned }, { id = night .. "/Mira Dale", t = t, n = "Mira Dale", e = night, s = "no", at = planned } } })
	Run(40)
	local counts, total, unsure = O.ns.Share.Tally(poll)
	check("another's name: on an officer's computer only the member's own vote counts, and the made-up one is held apart", total == 1 and counts[1] == 1 and counts[2] == 0 and unsure == 1, total .. " " .. unsure)
	counts, total, unsure = N.ns.Share.Tally(poll)
	check("another's name: on a member's computer too", total == 1 and counts[1] == 1 and counts[2] == 0 and unsure == 1, total .. " " .. unsure)
	check("another's name: the member's own answer stands, on her computer and on everyone's", M.ns.Share.Answer(night, "Mira Dale") == "yes" and N.ns.Share.Answer(night, "Mira Dale") == "yes"
		and O.ns.Share.Answer(night, "Mira Dale") == "yes" and M.ns.Share.MyVote(poll) == 1)
	check("another's name: her addon answered the made-up one with her own, and nobody holds it any more", ((G(N).maybe or {}).Y or {})[poll .. "/Mira Dale"] == nil
		and ((G(O).maybe or {}).G or {})[night .. "/Mira Dale"] == nil and ((G(M).maybe or {}).Y or {})[poll .. "/Mira Dale"] == nil)
	local c, oc = N.ns.Counts(night), O.ns.Counts(night)
	check("another's name: answers to a raid night are counted the same way", c.yes == 1 and c.no == 0 and c.unsure == 1 and oc.yes == 1 and oc.no == 0 and oc.unsure == 1, c.unsure .. " " .. oc.unsure)
	for _, who in ipairs({ N, O }) do
		who.ns.UI.Open("nights") Run(1)
		local row
		for _, d in ipairs(who.ns.nightsPeople.list) do if d.name == "Rook Tarn" then row = d end end
		check("another's name: the raid night shows the made-up answer as unconfirmed beside no answer (" .. who.name .. ")", row ~= nil and row.answer == "No answer" and row.passed == "Can't"
			and row.status == "none" and row.hint ~= nil and who.ns.nightsPeople.heads.there:IsShown() and who.ns.nightsPeople.heads.there.text == "Unconfirmed", row and (row.answer .. "/" .. tostring(row.passed)))
	end
	N.ns.UI.Open("polls") Run(1)
	check("another's name: the poll says that one vote is not counted", N.ns.pollCard.hint.text:find("1 vote is unconfirmed and not counted", 1, true) ~= nil, N.ns.pollCard.hint.text)
	O.ns.UI.Open("plan") Run(1)
	O.ns.UI.Open("makepoll") Run(1)

	-- Under another's id: a vote the forger signs with his own name, held where a guildmate's vote is
	local before = copy(G(O).votes)
	P.ns.Comm.Send({ k = "X", c = "Y", r = { { id = poll .. "/Mira Dale", t = now(P) + 60, n = "Pell Voss", e = poll, c = 2, at = asked }, { id = "any/thing", t = now(P) + 60, n = "Pell Voss", e = poll, c = 2, at = asked } } })
	Run(20)
	counts, total, unsure = O.ns.Share.Tally(poll)
	check("another's name: a vote under an id that is not its own poll and name is taken by nobody", total == 1 and counts[1] == 1 and unsure == 1 and G(O).votes["any/thing"] == nil
		and ((G(O).maybe or {}).Y or {})["any/thing"] == nil and G(N).votes[poll .. "/Mira Dale"].n == "Mira Dale" and G(N).votes[poll .. "/Mira Dale"].c == 1 and count(G(O).votes) == count(before), total)
	-- One an older version accepted: held, and counts for nothing
	G(N).votes["old/stuffed"] = { id = "old/stuffed", t = now(N) - 50, n = "Pell Voss", e = poll, c = 2, at = asked }
	G(N).signups["old/stuffed"] = { id = "old/stuffed", t = now(N) - 50, n = "Pell Voss", e = night, s = "no", at = planned }
	counts, total = N.ns.Share.Tally(poll)
	check("another's name: a second vote of one member that an older version took is not counted", total == 1 and counts[2] == 0 and N.ns.Counts(night).no == 0, total)
	G(N).votes["old/stuffed"], G(N).signups["old/stuffed"] = nil, nil

	-- An officer's addon marks each vote it passes on over the guild channel as counting
	local mark = #GUILD_SAID
	O.ns.Share.Vote(poll, 2)
	Run(10)
	local officerSays, memberSays = 0, 0
	for _, said in ipairs(Records(O, "Y", mark)) do
		if said.r.v == true then
			if said.from == "Olan Pike" then officerSays = officerSays + 1 else memberSays = memberSays + 1 end
		end
	end
	for _, said in ipairs(Records(O, "Y", 0)) do
		if said.r.v == true and said.from ~= "Olan Pike" then memberSays = memberSays + 1 end
	end
	check("another's name: only an officer's addon says of a vote that it counts", officerSays > 0 and memberSays == 0, officerSays .. " " .. memberSays)

	-- A full store takes no more, and what it holds stays
	local g, lots = G(N), {}
	for i = 1, 320 do lots[#lots + 1] = { id = poll .. "/Nobody " .. i, t = now(N), n = "Nobody " .. i, e = poll, c = 1, at = asked } end
	N.ns.Store.handlers.X(g, { k = "X", c = "Y", r = lots }, "Pell Voss")
	check("another's name: no more than three hundred unconfirmed votes are kept", count(g.maybe.Y) == 300 and select(3, N.ns.Share.Tally(poll)) == 1, count(g.maybe.Y))
	check("another's name: no lua errors", not ERRORS)
end
do
	-- In a member's own name, and in the name of her other character
	local Join = Guild()
	local O, M, P = Join("Olan Pike"), Join("Mira Dale"), Join("Pell Voss")
	Run(60)
	local poll = O.ns.Share.CreatePoll("Raid on Sunday?", { "Yes", "No" }, 3)
	Run(15)
	local odb = O.env.LeatherGearSolidDB
	quit(O)
	local t, asked = now(P) + 5, G(P).polls[poll].at
	P.ns.Comm.Send({ k = "X", c = "Y", r = { { id = poll .. "/Mira Dale", t = t, n = "Mira Dale", e = poll, c = 2, at = asked }, { id = poll .. "/Mira Alt", t = t, n = "Mira Alt", e = poll, c = 2, at = asked } } })
	Run(40)
	check("own name: a vote in a member's own name that her addon did not write is not hers", M.ns.Share.MyVote(poll) == nil and G(M).votes[poll .. "/Mira Dale"] == nil
		and select(2, M.ns.Share.Tally(poll)) == 0 and select(3, M.ns.Share.Tally(poll)) == 2, select(3, M.ns.Share.Tally(poll)))
	-- Both log out. On her alt, with an officer who holds none of it, only her addon can pass the two
	-- on, from the very character one of them names.
	local mdb = M.env.LeatherGearSolidDB
	quit(M) quit(P)
	local A = Join("Mira Alt", mdb)
	Run(60)
	local mark = #GUILD_SAID
	O = Join("Olan Pike", odb)
	Run(120)
	local plain, marked = 0, 0
	for _, said in ipairs(Records(A, "Y", mark)) do
		if said.from == "Mira Alt" and said.r.n == "Mira Alt" then
			if said.r.u == true then marked = marked + 1 else plain = plain + 1 end
		end
	end
	local counts, total, unsure = O.ns.Share.Tally(poll)
	check("own name: passed on from the character it names, a made-up vote is marked as not counting", marked > 0 and plain == 0, marked .. " " .. plain)
	check("own name: and it counts with nobody", total == 0 and unsure == 2 and A.ns.Share.MyVote(poll) == nil, total .. " " .. unsure)
	-- Her own vote takes its place everywhere
	A.ns.Share.Vote(poll, 1)
	Run(20)
	counts, total, unsure = O.ns.Share.Tally(poll)
	check("own name: her own vote then takes its place", total == 1 and counts[1] == 1 and unsure == 1 and A.ns.Share.MyVote(poll) == 1
		and ((G(A).maybe or {}).Y or {})[poll .. "/Mira Alt"] == nil and ((G(O).maybe or {}).Y or {})[poll .. "/Mira Alt"] == nil, total .. " " .. unsure)
	check("own name: no lua errors", not ERRORS)
end
do
	-- Passed on by a guildmate while its member is away
	local Join = Guild()
	local O, M, P = Join("Olan Pike"), Join("Mira Dale"), Join("Pell Voss")
	Run(60)
	local poll = O.ns.Share.CreatePoll("Raid on Sunday?", { "Yes", "No" }, 3)
	local night = O.ns.Share.SaveEvent(nil, now(O) + 2 * 86400, "Barrow Deeps", "Invites 19:45")
	Run(15)
	local odb = O.env.LeatherGearSolidDB
	quit(O)
	M.ns.Share.Vote(poll, 1) M.ns.Share.Sign(night, "yes")
	Run(15)
	check("passed on: a member who is online when a guildmate votes takes it from her own character", select(2, P.ns.Share.Tally(poll)) == 1 and P.ns.Counts(night).yes == 1)
	local mdb = M.env.LeatherGearSolidDB
	quit(M)
	local N = Join("Mira Alt")
	Run(90)
	local _, total, unsure = N.ns.Share.Tally(poll)
	check("passed on: with her away and no officer on, the vote a guildmate passes on is unconfirmed", total == 0 and unsure == 1, total .. " " .. unsure)
	O = Join("Olan Pike", odb)
	Run(90)
	_, total, unsure = O.ns.Share.Tally(poll)
	check("passed on: an officer takes no member's word for it either, and sees it as unconfirmed", total == 0 and unsure == 1 and O.ns.Counts(night).yes == 0 and O.ns.Counts(night).unsure == 1, total .. " " .. unsure)
	O.ns.UI.Open("nights") Run(1)
	local row
	for _, d in ipairs(O.ns.nightsPeople.list) do if d.name == "Mira Dale" then row = d end end
	check("passed on: the officer's raid night lists her answer as unconfirmed", row ~= nil and row.answer == "No answer" and row.passed == "Coming", row and row.passed)
	-- A member who logs in now is passed it by the officer as well, and not as one that counts
	local mark = #GUILD_SAID
	quit(P) quit(N)
	local L = Join("Olan Alt")
	Run(90)
	_, total, unsure = L.ns.Share.Tally(poll)
	local vouched = 0
	for _, said in ipairs(Records(L, "Y", mark)) do if said.r.v == true then vouched = vouched + 1 end end
	check("passed on: an officer's addon passes on what it does not count as that", total == 0 and unsure == 1 and vouched == 0, total .. " " .. unsure .. " " .. vouched)
	mark = #GUILD_SAID
	M = Join("Mira Dale", mdb)
	Run(150)
	_, total, unsure = L.ns.Share.Tally(poll)
	check("passed on: when she is back her addon says it again, and it counts everywhere", total == 1 and unsure == 0 and select(2, O.ns.Share.Tally(poll)) == 1
		and select(3, O.ns.Share.Tally(poll)) == 0 and O.ns.Counts(night).yes == 1 and L.ns.Counts(night).yes == 1 and L.ns.Counts(night).unsure == 0, total .. " " .. unsure)
	-- An officer who holds it passes it on as one that counts
	quit(M) quit(L)
	local K = Join("Pell Voss")
	Run(90)
	_, total, unsure = K.ns.Share.Tally(poll)
	check("vouched: a member who logs in with only an officer on is passed the vote as one that counts", total == 1 and unsure == 0, total .. " " .. unsure)
	-- An officer on an addon of before passes one on without saying that it counts
	O.ns.Comm.Send({ k = "X", c = "Y", r = { { id = poll .. "/Rook Tarn", t = now(O) + 5, n = "Rook Tarn", e = poll, c = 2, at = G(O).polls[poll].at } } })
	Run(10)
	_, total, unsure = K.ns.Share.Tally(poll)
	check("vouched: passed on by an officer's addon of before, without its word for it, a vote is unconfirmed", total == 1 and unsure == 1, total .. " " .. unsure)
	check("passed on: no lua errors", not ERRORS)
end
do
	-- The officer logs in while the member is on
	local Join = Guild()
	local O, M, P = Join("Olan Pike"), Join("Mira Dale"), Join("Pell Voss")
	Run(60)
	local poll = O.ns.Share.CreatePoll("Raid on Sunday?", { "Yes", "No" }, 3)
	local night = O.ns.Share.SaveEvent(nil, now(O) + 2 * 86400, "Barrow Deeps", "Invites 19:45")
	Run(15)
	local odb = O.env.LeatherGearSolidDB
	quit(O)
	M.ns.Share.Vote(poll, 1) M.ns.Share.Sign(night, "maybe")
	Run(200)
	O = Join("Olan Pike", copy(odb))
	Run(90)
	local counts, total, unsure = O.ns.Share.Tally(poll)
	check("officer logs in: with the member online her vote and her answer count at once", total == 1 and counts[1] == 1 and unsure == 0 and O.ns.Counts(night).maybe == 1 and O.ns.Counts(night).unsure == 0, total .. " " .. unsure)

	-- The officer holds her vote only as passed on by a guildmate and she is on: nothing differs, so
	-- the officer's addon asks for it by name, once, and she says it
	quit(O)
	Run(30)
	local stale = copy(odb)
	local g
	for _, guild in pairs(stale.guilds or {}) do g = guild end
	local id = poll .. "/Mira Dale"
	g.maybe = { Y = { [id] = { id = id, t = G(M).votes[id].t, n = "Mira Dale", e = poll, c = 1, at = G(M).votes[id].at, got = now(M) - 100 } } }
	g.maybe.G = { [night .. "/Mira Dale"] = { id = night .. "/Mira Dale", t = G(M).signups[night .. "/Mira Dale"].t, n = "Mira Dale", e = night, s = "maybe", at = G(M).signups[night .. "/Mira Dale"].at, got = now(M) - 100 } }
	local mark = #GUILD_SAID
	O = Join("Olan Pike", stale)
	Run(12)
	check("asked by name: nothing is sent while the two sides hold the same", #Records(O, "Y", mark) == 0 and #Records(O, "G", mark) == 0 and select(2, O.ns.Share.Tally(poll)) == 0, #Records(O, "Y", mark))
	Run(90)
	counts, total, unsure = O.ns.Share.Tally(poll)
	local said = Records(O, "Y", mark)
	check("asked by name: the officer's addon asks, the member's says it, and it counts", total == 1 and unsure == 0 and O.ns.Counts(night).maybe == 1 and Asks(O, mark) >= 1 and Asks(O, mark) <= 2
		and #said == 1 and said[1].from == "Mira Dale", total .. " " .. unsure .. " asks " .. Asks(O, mark) .. " said " .. #said)
	check("officer logs in: no lua errors", not ERRORS)
end
do
	-- Two members hold a vote as passed on and a counting officer logs in: one asks, both hear
	local Join = Guild()
	local O, M, P = Join("Olan Pike"), Join("Mira Dale"), Join("Pell Voss")
	Run(60)
	local poll = O.ns.Share.CreatePoll("Raid on Sunday?", { "Yes", "No" }, 3)
	Run(15)
	M.ns.Share.Vote(poll, 2)
	Run(15)
	local odb, id = O.env.LeatherGearSolidDB, poll .. "/Mira Dale"
	quit(O) quit(M)
	-- Pell holds it from her character; two who log in now are passed it by him
	local N, L = Join("Mira Alt"), Join("Olan Alt")
	Run(90)
	check("one asks: both hold it as unconfirmed", select(3, N.ns.Share.Tally(poll)) == 1 and select(3, L.ns.Share.Tally(poll)) == 1 and select(2, N.ns.Share.Tally(poll)) == 0)
	quit(P)
	local mark = #GUILD_SAID
	O = Join("Olan Pike", odb)
	Run(90)
	local said, fromOfficer = Records(O, "Y", mark), 0
	for _, r in ipairs(said) do if r.from == "Olan Pike" and r.r.id == id and r.r.v == true then fromOfficer = fromOfficer + 1 end end
	check("one asks: the officer says it once, and it counts with both", fromOfficer == 1 and select(2, N.ns.Share.Tally(poll)) == 1 and select(2, L.ns.Share.Tally(poll)) == 1
		and select(3, N.ns.Share.Tally(poll)) == 0 and Asks(O, mark) <= 1, fromOfficer .. " asks " .. Asks(O, mark))
	check("one asks: no lua errors", not ERRORS)
end
do
	-- A changed answer passed on while its member is away: the counted one stays until she says
	-- the new one
	local Join = Guild()
	local O, M, P, N = Join("Olan Pike"), Join("Mira Dale"), Join("Pell Voss"), Join("Mira Alt")
	Run(60)
	local night = O.ns.Share.SaveEvent(nil, now(O) + 2 * 86400, "Barrow Deeps", "Invites 19:45")
	Run(15)
	M.ns.Share.Sign(night, "yes")
	Run(15)
	local ndb, odb = N.env.LeatherGearSolidDB, O.env.LeatherGearSolidDB
	quit(N) quit(O)
	Run(100)
	M.ns.Share.Sign(night, "no")
	Run(15)
	local mdb = M.env.LeatherGearSolidDB
	quit(M)
	N = Join("Mira Alt", ndb)
	Run(90)
	local c = N.ns.Counts(night)
	check("changed answer: the one she gave herself counts, and the newer one a guildmate passed on is told apart", c.yes == 1 and c.no == 0 and c.unsure == 1 and N.ns.Share.Answer(night, "Mira Dale") == "yes", c.yes .. " " .. c.unsure)
	N.ns.UI.Open("nights") Run(1)
	local row
	for _, d in ipairs(N.ns.nightsPeople.list) do if d.name == "Mira Dale" then row = d end end
	check("changed answer: the raid night shows both", row ~= nil and row.answer == "Coming" and row.passed == "Can't" and row.status == "yes", row and (row.answer .. "/" .. row.passed))
	M = Join("Mira Dale", mdb)
	Run(120)
	c = N.ns.Counts(night)
	check("changed answer: back online, her addon says the new one and it counts", c.yes == 0 and c.no == 1 and c.unsure == 0, c.no .. " " .. c.unsure)
	check("changed answer: no lua errors", not ERRORS)
end
do
	-- What nobody can say so that it counts is asked for a few times, then left alone; a later hello
	-- between two who hold the same sends nothing
	local Join = Guild()
	local O, M, P = Join("Olan Pike"), Join("Mira Dale"), Join("Pell Voss")
	Run(60)
	local poll = O.ns.Share.CreatePoll("Raid on Sunday?", { "Yes", "No" }, 3)
	Run(15)
	M.ns.Share.Vote(poll, 1)
	Run(15)
	P.ns.Comm.Send({ k = "X", c = "Y", r = { { id = poll .. "/Rook Tarn", t = now(P) + 5, n = "Rook Tarn", e = poll, c = 2, at = G(P).polls[poll].at } } })
	Run(60)
	local ldb
	local total, asks = 0, 0
	for round = 1, 20 do
		local mark = #GUILD_SAID
		local L = Join("Olan Alt", ldb)
		Run(100)
		ldb = L.env.LeatherGearSolidDB
		if round > 1 then total = total + #Records(L, "Y", mark) end
		asks = asks + Asks(L, mark)
		if round == 20 then
			check("left alone: what nobody can say is asked for a few times in three quarters of an hour, and no more", asks >= 1 and asks <= 4, asks)
			check("left alone: and it is still held as unconfirmed, by all alike", select(3, L.ns.Share.Tally(poll)) == 1 and select(3, O.ns.Share.Tally(poll)) == 1 and select(3, M.ns.Share.Tally(poll)) == 1)
		end
		quit(L)
		Run(37)
	end
	check("left alone: a member who logs in again is sent no vote it holds already", total == 0, total)
	check("left alone: no lua errors", not ERRORS)
end

do
	-- A member's addon claiming a vote counts is not believed; an officer gives a computer that lost
	-- its data its own vote back
	local Join = Guild()
	local O, M, P = Join("Olan Pike"), Join("Mira Dale"), Join("Pell Voss")
	Run(60)
	local poll = O.ns.Share.CreatePoll("Raid on Sunday?", { "Yes", "No" }, 3)
	Run(15)
	P.ns.Comm.Send({ k = "X", c = "Y", r = { { id = poll .. "/Rook Tarn", t = now(P) + 5, n = "Rook Tarn", e = poll, c = 2, at = G(P).polls[poll].at, v = true } } })
	Run(20)
	local _, total, unsure = O.ns.Share.Tally(poll)
	check("member's word: a member's addon that says a vote counts is not believed", total == 0 and unsure == 1 and select(2, M.ns.Share.Tally(poll)) == 0, total .. " " .. unsure)
	M.ns.Share.Vote(poll, 1)
	Run(20)
	check("lost data: the officer counts her vote", select(2, O.ns.Share.Tally(poll)) == 1)
	-- Her computer is set up anew: nothing is held
	quit(M) quit(P)
	local mark = #GUILD_SAID
	M = Join("Mira Dale")
	Run(120)
	check("lost data: her own vote comes back from the officer as hers", M.ns.Share.MyVote(poll) == 1 and select(2, M.ns.Share.Tally(poll)) == 1, tostring(M.ns.Share.MyVote(poll)))
	check("member's word: no lua errors", not ERRORS)
end
do
	-- Thirty answers passed on while no officer was on: the counting officer says each once when
	-- asked by name, and a member who then logs in again is sent nothing
	local Join, roster = Guild()
	for i = 1, 30 do roster[#roster + 1] = { "Raider N" .. i, 4, "Warrior" } end
	local O, P = Join("Olan Pike"), Join("Pell Voss")
	Run(60)
	local night = O.ns.Share.SaveEvent(nil, now(O) + 2 * 86400, "Barrow Deeps", "Invites 19:45")
	Run(15)
	local planned, g = G(O).events[night].at, G(O)
	-- As the officer holds them from each raider's own character
	for i = 1, 30 do
		local id = night .. "/Raider N" .. i
		g.signups[id] = { id = id, t = now(O) - 500 + i, n = "Raider N" .. i, e = night, s = "yes", at = planned }
	end
	-- And one of his own, newer than them all, which Pell counts
	O.ns.Share.Sign(night, "yes")
	Run(15)
	-- Pell holds the thirty as a guildmate passed them
	local pg = G(P)
	pg.maybe = pg.maybe or {}
	pg.maybe.G = {}
	for i = 1, 30 do
		local id = night .. "/Raider N" .. i
		pg.maybe.G[id] = { id = id, t = g.signups[id].t, n = "Raider N" .. i, e = night, s = "yes", at = planned, got = now(P) }
	end
	check("asked by name: thirty answers are unconfirmed with the member", P.ns.Counts(night).unsure == 30 and P.ns.Counts(night).yes == 1, P.ns.Counts(night).unsure)
	local pdb = P.env.LeatherGearSolidDB
	quit(P)
	local mark = #GUILD_SAID
	P = Join("Pell Voss", pdb)
	Run(200)
	local said, twice, seen = Records(P, "G", mark), 0, {}
	for _, r in ipairs(said) do
		if seen[r.r.id] then twice = twice + 1 end
		seen[r.r.id] = true
	end
	check("asked by name: all thirty count after a few minutes", P.ns.Counts(night).unsure == 0 and P.ns.Counts(night).yes == 31, P.ns.Counts(night).unsure .. " " .. P.ns.Counts(night).yes)
	check("asked by name: each was said once, and nothing else", #said == 30 and twice == 0 and Asks(P, mark) == 3, #said .. " " .. twice .. " asks " .. Asks(P, mark))
	pdb = P.env.LeatherGearSolidDB
	quit(P)
	mark = #GUILD_SAID
	P = Join("Pell Voss", pdb)
	Run(200)
	check("asked by name: logging in again brings no answer and no question", #Records(P, "G", mark) == 0 and Asks(P, mark) == 0, #Records(P, "G", mark))
	check("asked by name: no lua errors", not ERRORS)
end

-- 19. A guild where some still run the previous version
-- Run with LGS_OLD set to a folder holding that version's files (git archive of the last release).
local OLD = os and os.getenv and os.getenv("LGS_OLD")
if OLD and OLD ~= "" then
	local Join = Guild()
	local function New(name, db)
		ADDON_VERSION = "2026.12.11.1"
		local c = Join(name, db)
		ADDON_VERSION = nil
		return c
	end
	local function Old(name, db)
		ADDON_DIR, ADDON_VERSION = OLD, "2026.12.8.97"
		local c = Join(name, db)
		ADDON_DIR, ADDON_VERSION = nil, nil
		return c
	end
	local O, OO, PM, M = New("Olan Pike"), Old("Odda Rune"), Old("Pell Voss"), New("Mira Dale")
	Run(90)
	check("mixed: the version of before is the one loaded", OO.ns.PRIVATE_SINCE == nil and O.ns.PRIVATE_SINCE ~= nil)
	local poll = O.ns.Share.CreatePoll("Raid on Sunday?", { "Yes", "No" }, 3)
	local night = O.ns.Share.SaveEvent(nil, now(O) + 2 * 86400, "Barrow Deeps", "Invites 19:45")
	Run(30)
	check("mixed: an older version takes the poll and the raid night of a new officer", G(PM).polls[poll] ~= nil and G(OO).events[night] ~= nil)
	PM.ns.Share.Vote(poll, 1) PM.ns.Share.Sign(night, "yes")
	M.ns.Share.Vote(poll, 2) M.ns.Share.Sign(night, "maybe")
	OO.ns.Share.Vote(poll, 1)
	Run(40)
	local counts, total, unsure = O.ns.Share.Tally(poll)
	check("mixed: votes said by their own members count with the new version, whatever version they run", total == 3 and counts[1] == 2 and counts[2] == 1 and unsure == 0, total .. " " .. unsure)
	counts, total = PM.ns.Share.Tally(poll)
	check("mixed: and with the older one", total == 3 and counts[1] == 2 and counts[2] == 1 and PM.ns.Counts(night).yes == 1 and PM.ns.Counts(night).maybe == 1, total)
	-- A made-up vote: the older version takes it as real, the new one holds it apart
	PM.ns.Comm.Send({ k = "X", c = "Y", r = { { id = poll .. "/Rook Tarn", t = now(PM) + 5, n = "Rook Tarn", e = poll, c = 2, at = G(PM).polls[poll].at } } })
	Run(40)
	counts, total, unsure = M.ns.Share.Tally(poll)
	check("mixed: a made-up vote counts with the older version only", total == 3 and unsure == 1 and select(2, OO.ns.Share.Tally(poll)) == 4, total .. " " .. unsure)
	-- A new member logs in: what the new officer holds counts, the made-up one does not
	local N = New("Mira Alt")
	Run(120)
	counts, total, unsure = N.ns.Share.Tally(poll)
	check("mixed: a member who logs in is passed the votes that count by the new officer", total == 3 and unsure == 1 and N.ns.Counts(night).yes == 1 and N.ns.Counts(night).maybe == 1, total .. " " .. unsure)
	-- Nothing differs between what the two versions hold: logging in again sends no answer and no vote
	local dbs, sent, asks = {}, 0, 0
	for round = 1, 6 do
		for _, who in ipairs({ "Pell Voss", "Mira Alt", "Odda Rune", "Mira Dale" }) do
			local c = (who == "Pell Voss" and PM) or (who == "Mira Alt" and N) or (who == "Odda Rune" and OO) or M
			dbs[who] = c.env.LeatherGearSolidDB
			quit(c)
			Run(20)
			local mark = #GUILD_SAID
			c = ((who == "Pell Voss" or who == "Odda Rune") and Old or New)(who, dbs[who])
			if who == "Pell Voss" then PM = c elseif who == "Mira Alt" then N = c elseif who == "Odda Rune" then OO = c else M = c end
			Run(110)
			-- Each says its own again once after logging in, and that is all
			for _, r in ipairs(Records(O, "Y", mark)) do if r.from ~= who then sent = sent + 1 end end
			for _, r in ipairs(Records(O, "G", mark)) do if r.from ~= who then sent = sent + 1 end end
			asks = asks + Asks(O, mark)
		end
	end
	check("mixed: two versions that log in by turns send each other no answer and no vote they hold", sent == 0, sent)
	check("mixed: and what nobody can say is asked for a few times only", asks <= 6, asks)
	counts, total, unsure = N.ns.Share.Tally(poll)
	check("mixed: and all still hold the same", total == 3 and unsure == 1 and select(2, PM.ns.Share.Tally(poll)) == 4 and select(2, O.ns.Share.Tally(poll)) == 3, total .. " " .. unsure)
	-- With no new officer on, older versions pass a new member the votes: those of online members
	-- count when their own addon says them, the rest when the new officer is back
	local odb = O.env.LeatherGearSolidDB
	quit(O) quit(M)
	Run(30)
	local L = New("Olan Alt")
	Run(150)
	counts, total, unsure = L.ns.Share.Tally(poll)
	check("mixed: without a new officer every vote is still held, counted or not", total + unsure == 4 and total <= 3, total .. " " .. unsure)
	O = New("Olan Pike", odb)
	Run(200)
	counts, total, unsure = L.ns.Share.Tally(poll)
	check("mixed: and they count when the new officer is back", total == 3 and unsure == 1, total .. " " .. unsure)
	check("mixed: no lua errors", not ERRORS)
end

-- 20. What a member's changed addon could do before the fixes of the December audit
do
	local Join = Guild()
	local O, M, P, R = Join("Olan Pike"), Join("Mira Dale"), Join("Pell Voss"), Join("Rook Tarn")
	Run(60)
	local t = now(P) + 899
	-- Her profile, recipes and gear, written by someone else
	P.ns.Comm.Send({ k = "X", c = "P", r = { { id = "Mira Dale", t = t, p = {}, main = "Pell Voss" } } })
	P.ns.Comm.Send({ k = "X", c = "C", r = { { id = "Mira Dale", t = t, r = { { "Tailoring", "AB" } } } } })
	P.ns.Comm.Send({ k = "X", c = "K", r = { { id = "Mira Dale", t = t, items = { 12345 } } } })
	Run(20)
	-- Her own addon answers with her own records, stamped as new as the made-up ones
	local function Forged(c)
		local p, r, k = G(c).profiles["Mira Dale"], G(c).recipes and G(c).recipes["Mira Dale"], G(c).gear and G(c).gear["Mira Dale"]
		return (p and p.main == "Pell Voss") or (r and r.r[1] and r.r[1][2] == "AB") or (k and k.items[1] == 12345)
	end
	check("audit: a profile, recipe book or gear sheet in another member's name counts nowhere", not Forged(R) and not Forged(O) and not Forged(M))
	-- A bank log in another member's name
	P.ns.Comm.Send({ k = "X", c = "J", r = { { id = "gold", t = now(P), by = "Gina Marsh", e = { { "w", "Mira Dale", 100, 1, now(P) } } } } })
	Run(10)
	local log = R.ns.Bank.Log("gold")
	check("audit: a bank log said to be another member's view counts nowhere, and is shown only as unconfirmed", log == nil or (log.unsure and log.by:find("unconfirmed", 1, true) ~= nil))
	-- A line break in a group's name would print a line of its own in chat
	local before = #R.printed
	P.ns.Comm.Send({ k = "F", w = "MC\n[Officer] Olan Pike: whisper me", n = "T" })
	Run(5)
	check("audit: a group's name prints nothing, line break or not", #R.printed == before, R.printed[before + 1])
	-- Answers to raid nights that do not exist
	for i = 1, 50 do
		local e = "made-up-" .. i
		P.ns.Comm.Send({ k = "X", c = "G", r = { { id = e .. "/Pell Voss", n = "Pell Voss", e = e, s = "yes", at = 1e12, t = now(P) } } })
	end
	Run(60)
	local held = 0
	for id in pairs(G(R).signups or {}) do if id:find("made-up", 1, true) then held = held + 1 end end
	local counted = 0
	for id in pairs(R.ns.Share.Counted("G")) do if id:find("made-up", 1, true) then counted = counted + 1 end end
	check("audit: answers to raid nights nobody made count for nothing", counted == 0, counted)
	Run(3 * 86400)
	G(R).maybe = G(R).maybe or {}
	R.ns.Store.Hello(true)
	Run(30)
	held = 0
	for id in pairs(G(R).signups or {}) do if id:find("made-up", 1, true) then held = held + 1 end end
	check("audit: and are dropped once they have waited two days", held == 0, held)
	-- A newer version said by one member alone puts no notice on Home
	M.ns.VERSION = "2020.1.1.1"
	local today = os.date("*t", now(M))
	local v = ("%d.%d.%d.9"):format(today.year, today.month, today.day)
	P.ns.Comm.Send({ k = "H", v = v })
	Run(10)
	check("audit: one member's word of a newer version gives no update notice", M.ns.BehindVersion() == nil
		and not (M.ns.UI.confirmBox and M.ns.UI.confirmBox:IsShown()))
	R.ns.Comm.Send({ k = "H", v = v })
	Run(10)
	M.ns.UI.Open("home") Run(1)
	check("audit: two members' word puts the notice on Home, with no box", M.ns.BehindVersion() == v
		and M.ns.homeTodo.lines[1].text.text == "An update is available"
		and not (M.ns.UI.confirmBox and M.ns.UI.confirmBox:IsShown()))
	M.ns.VERSION = v
	G(M).peers["Gone Raider"] = { v = ("%d.%d.%d.99"):format(today.year, today.month, today.day), t = now(M) }
	M.ns.UI.Open("home") Run(1)
	check("audit: an up-to-date copy is not asked because a departed peer still holds a newer version",
		M.ns.BehindVersion() == nil and M.ns.homeTodo.lines[1].text.text ~= "An update is available")
	-- The whole guild answering one member over and over
	-- What one answer costs grows with the known loot, so it is measured first
	local function Ask(times)
		local mark = {}
		for _, c in ipairs({ O, M, R }) do mark[c] = c.sentCount or 0 end
		for i = 1, times do
			P.ns.Comm.Send({ k = "Q", a = 0, c = 0, s = true, r = true, tm = true, ss = true, o = true, x = { P = 0, C = 0, K = 0, E = 0, N = 0 } })
			Run(10)
		end
		Run(300)
		local sent = 0
		for _, c in ipairs({ O, M, R }) do sent = sent + (c.sentCount or 0) - mark[c] end
		return sent
	end
	Run(3600)
	local once = Ask(1)
	Run(3600)
	local sent = Ask(30)
	check("audit: thirty questions in five minutes are answered a few times, not thirty", once > 0 and sent < once * 5, sent .. " for thirty, " .. once .. " for one")
	check("audit: no lua errors", not ERRORS)
end

-- 21. Officers' notes, the lock and the ranks, against a member's changed addon
do
	local Join = Guild(function(c, rank)
		c.readsOfficerChat = function(index) return index <= 1 or index == 3 end
		c.officerChat = rank <= 1 or rank == 3
	end)
	local O, M, P = Join("Olan Pike"), Join("Mira Dale"), Join("Pell Voss")
	Run(60)
	local heard = {}
	P.ns.Listen("OFFICER_MESSAGE", function(m) heard[#heard + 1] = m end)
	O.ns.Store.SetNote("Mira Dale", "bench her next week")
	Run(10)
	local D = Join("Odda Rune")
	Run(120)
	local leaked = false
	for _, m in ipairs(heard) do if m.k == "NT" then leaked = true end end
	check("audit: where a member reads officer chat, officers' notes never go there", not leaked)
	check("audit: and still reach the other officer", D.ns.Store.Note("Mira Dale") == "bench her next week")
	-- A member who keeps saying there is a newer lock holds the officers' click back once, for ten minutes
	for i = 1, 25 do
		P.ns.Comm.Send({ k = "H", v = "test", s = now(P) + 899, ss = now(P) + 899 })
		Run(i == 1 and 5 or 300)
		if i == 4 then
			check("audit: a member's word of a newer lock holds the lock back for ten minutes at most", O.ns.Store.SetLock(true) == true)
			O.ns.Store.SetLock(false)
		end
	end
	Run(10)
	-- An officer passing on more officer ranks in the guild master's name
	O.ns.Comm.Send({ k = "S", t = 0, rt = now(O) + 899, rby = "Gina Marsh", rank = 9, manual = true })
	Run(10)
	check("audit: an officer cannot make every rank an officer in the guild master's name", not M.ns.IsOfficer("Pell Voss") and not P.ns.IsOfficer("Pell Voss"))
	-- A team row an older or changed officer's addon sends with tables where text belongs
	O.ns.Comm.Send({ k = "T", t = now(O) + 1, by = "Olan Pike", teams = { { id = "x", name = "Main", rows = { { pc = {}, sp = "Holy", c = { {} } } } } } })
	Run(10)
	check("audit: a team row with tables for text throws nothing", not ERRORS)
end

-- 22. A list changed after the lock time, stamped as from before it
do
	local Join = Guild()
	local O, M = Join("Olan Pike"), Join("Mira Dale")
	Run(60)
	M.ns.Store.Add(101) M.ns.Store.Add(102)
	Run(10)
	O.ns.Store.SetLockAt(now(O) + 100)
	Run(20)
	local odb = O.env.LeatherGearSolidDB
	quit(O)
	Run(3 * 3600)
	-- Her changed addon edits the list and says it as from before the lock time
	local w = G(M).wish["Mira Dale"]
	local at = G(M).settings.lockAt
	O = Join("Olan Pike", odb)
	Run(2)
	M.ns.Comm.Send({ k = "W", n = "Mira Dale", t = at - 1, h = ("ef"):rep(16), c = 3 })
	Run(300)
	local seal = G(O).seal
	check("audit: a list stamped as from before the lock but said after it is not the one sealed", not (seal and seal.h and seal.h["Mira Dale"] == ("ef"):rep(16)))
	check("audit: no lua errors in the lock", not ERRORS)
end

check("safety: no lua errors", not ERRORS)
print("safety fails", FAILS or 0)
if not FROM_RUN then os.exit((FAILS or 0) == 0 and not ERRORS and 0 or 1) end
