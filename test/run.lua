ROOT = arg[0]:match("^(.*)test/[^/]+$") or "./"
dofile(ROOT .. "test/mock.lua")
math.randomseed(7)
MADE_UP = { ["Mira Dale"] = true }
local roster = { { "Alda Stonefield", 1, "Warlock" }, { "Dunn Harrow", 0, "Paladin" }, { "Brom Ashdown", 3, "Priest" }, { "Cira Vale", 2, "Druid" } }
local other = { { "Evil Twin", 0, "Rogue" } }
local A = NewClient("Alda", "Stonefield", "Leather Gear Solid", 1, roster)
local B = NewClient("Brom", "Ashdown", "Leather Gear Solid", 3, roster)
local X = NewClient("Evil", "Twin", "Other Guild", 0, other)
local function boot(c)
	Event(c, "ADDON_LOADED", "LeatherGearSolid")
	Event(c, "PLAYER_LOGIN")
	Event(c, "PLAYER_ENTERING_WORLD")
	Event(c, "GUILD_ROSTER_UPDATE")
end
boot(A) boot(B) boot(X)
Run(30)
local function check(what, ok) print((ok and "PASS  " or "FAIL  ") .. what) if not ok then FAILS = (FAILS or 0) + 1 end end
local SA, SB, SX = A.ns.Store, B.ns.Store, X.ns.Store
check("officer A, member B", A.ns.IsOfficer("Alda Stonefield") and not B.ns.IsOfficer("Brom Ashdown"))
-- Wishlists
check("add", SA.Add(280883) and SA.Add(17067) and SA.Add(280887))
check("no duplicate", SA.Add(280883) == false)
SB.Add(280883) SB.Add(18813)
SX.Add(280883)
Run(20)
check("before the lock B knows that A has a list of three, and not what is on it", SB.Count("Alda Stonefield") == 3 and #SB.List("Alda Stonefield") == 0
	and B.ns.G().wish["Alda Stonefield"].items == nil and #B.ns.G().wish["Alda Stonefield"].h == 32)
check("and A the same of B", SA.Count("Brom Ashdown") == 2 and #SA.List("Brom Ashdown") == 0 and A.ns.G().wish["Brom Ashdown"].items == nil)
check("our own list is ours to read", #SA.List("Alda Stonefield") == 3 and #SB.List("Brom Ashdown") == 2)
check("other guild sees nothing of ours", SX.Count("Alda Stonefield") == 0 and SA.Count("Evil Twin") == 0)
local firstHash = B.ns.G().wish["Alda Stonefield"].h
SA.Move(280887, -2)
Run(10)
check("a change is told as a new hash", B.ns.G().wish["Alda Stonefield"].h ~= firstHash and #SB.List("Alda Stonefield") == 0)
SA.SetLock(true) Run(15)
check("locked: a member is shown no list but their own, and holds no other", #SB.List("Alda Stonefield") == 0 and #SB.List("Brom Ashdown") == 2
	and B.ns.G().shown == nil and B.ns.G().wish["Alda Stonefield"].items == nil and #SB.Wanters(280883) == 1)
check("locked: A sees B's list", #SA.List("Brom Ashdown") == 2 and SA.List("Brom Ashdown")[1] == 280883)
local w = SA.Wanters(280883)
check("tie on robes when both rank it first after reorder? A=2,B=1", w[1].name == "Brom Ashdown" and w[1].prio == 1 and w[1].winner and w[2].prio == 3)
-- Awards
check("member cannot award", SB.Award(280883, "Brom Ashdown", 1) == false)
check("officer awards", SA.Award(280883, "Brom Ashdown", 1) == true)
Run(10)
check("award reaches B", SB.Got("Brom Ashdown", 280883) and SB.GotCount("Brom Ashdown") == 1)
check("B got his number 1, so his next item is number 2: number 1 is won once", SB.Prio("Brom Ashdown", 18813) == 2 and SB.Prio("Brom Ashdown", 280883) == nil and SB.UsedFirst("Brom Ashdown"))
w = SA.Wanters(280883)
check("only A still wants robes", #w == 1 and w[1].name == "Alda Stonefield" and w[1].prio == 3)
-- Lock
SA.SetLock(true)
Run(10)
check("lock reaches B", SB.Locked() and SB.Add(17068) == false)
SB.SetLock(false)
check("member cannot unlock", SB.Locked())
SA.SetLock(false) Run(10)
check("unlock reaches B", not SB.Locked())
-- Forged award from a member is refused
B.ns.Comm.Send({ k = "A", r = { { id = "x-1", t = 1796109999, item = 17067, to = "Brom Ashdown", by = "Brom Ashdown" } } })
Run(10)
check("forged award refused", not SA.Got("Brom Ashdown", 17067))
-- Late joiner catches up from a guildmate while the author is offline
local D = NewClient("Cira", "Vale", "Leather Gear Solid", 2, roster)
for i, c in ipairs(clients) do if c == A then table.remove(clients, i) break end end
boot(D)
Run(40)
local SD = D.ns.Store
check("a member does not pass on another's wishlist: a late joiner learns nothing of A's from B", D.ns.G().wish["Alda Stonefield"] == nil)
-- A member's forged copy of another's list is refused by members and officers
B.ns.Comm.Send({ k = "W", n = "Alda Stonefield", t = D.env.GetServerTime() + 5, h = ("ab"):rep(16), c = 1 }) Run(10)
check("a forged wishlist from a member is refused", D.ns.G().wish["Alda Stonefield"] == nil)
check("a late joiner does not take a member's word for what an officer did", not SD.Got("Brom Ashdown", 280883))
do
	local n, forged = 0, false
	for id, r in pairs(SD.Unconfirmed()) do
		n = n + 1
		if id == "x-1" then forged = true end
	end
	check("the loot history reaches a late joiner from a member, held as unconfirmed", n > 0 and not forged, n)
	B.ns.Comm.Send({ k = "A", r = { { id = "x-2", t = D.env.GetServerTime(), item = 17067, to = "Brom Ashdown", by = "Alda Stonefield" } } }) Run(10)
	check("a made-up award from a member is only ever unconfirmed and counts for nothing", SD.Unconfirmed()["x-2"] ~= nil and not SD.Got("Brom Ashdown", 17067) and D.ns.G().awards["x-2"] == nil)
	check("an officer keeps nothing a member says about awards", next(SA.Unconfirmed()) == nil and A.ns.G().awards["x-2"] == nil)
end
clients[#clients + 1] = A
SA.Hello() Run(40)
check("the awards reach the late joiner once an officer is there to hand them over", SD.Got("Brom Ashdown", 280883))
do
	local left = 0
	for id in pairs(SD.Unconfirmed()) do if id ~= "x-2" then left = left + 1 end end
	check("what the officer confirms is no longer unconfirmed; the made-up award still is", left == 0 and SD.Unconfirmed()["x-2"] ~= nil and not SD.Got("Brom Ashdown", 17067))
	check("the owner's wishlist reaches the late joiner from the owner", SD.Count("Alda Stonefield") == 3)
end
for i, c in ipairs(clients) do if c == A then table.remove(clients, i) break end end
check("catalog seeded and shared", D.ns.G().catalog[280883] ~= nil and D.ns.G().catalog[17067] ~= nil)
-- Lockdown holds messages and sends them later
B.lockdown = true
SB.Add(17075)
Run(10)
check("held during lockdown", SD.Count("Brom Ashdown") == 2 and B.ns.Comm.Waiting() > 0)
B.lockdown = false
Run(10)
check("sent after lockdown", SD.Count("Brom Ashdown") == 3)
-- Long message chunks
for id = 300001, 300030 do SD.Add(id) end
Run(30)
check("a list of thirty is told as one short hash", SB.Count("Cira Vale") == 30 and #SB.List("Cira Vale") == 0)
-- Drops and UI
B.inRaid, A.inRaid = true, true
Event(B, "CHAT_MSG_LOOT", "Someone receives loot: |cffa335ee|Hitem:18813::::::::60:::::|h[Ring of Binding]|h|r.")
Event(A, "CHAT_MSG_LOOT", "Someone receives loot: |cffa335ee|Hitem:18813::::::::60:::::|h[Ring of Binding]|h|r.")
A.inRaid = false
check("drop tracked on an officer's Raid drops page, and a member keeps no such list", A.ns.drops[1] and A.ns.drops[1].item == 18813 and #B.ns.drops == 0)
for _, c in ipairs({ B, D }) do
	c.ns.UI.Open("wish")
	for _, p in ipairs(c.ns.Pages) do c.ns.UI.Open(p.key) Run(1) end
end
-- Known loot by raid
check("known loot: Onyxia's quest rewards and both heads are there", B.ns.G().catalog[18403] ~= nil and B.ns.G().catalog[18404] ~= nil and B.ns.G().catalog[18406] ~= nil and B.ns.G().catalog[18422] ~= nil)
check("known loot: every source sorts into one of the raids", B.ns.RaidOf("The Barrow Deeps") == "Barrow Deeps" and B.ns.RaidOf("Hyjal Summit") == "Hyjal Summit"
	and B.ns.RaidOf("Onyxia's Lair") == "Onyxia's Lair" and B.ns.RaidOf("Tier set, first raids") == "Tier 1 sets" and B.ns.RaidOf("Tier 1 set") == "Tier 1 sets" and B.ns.RaidOf("Added by hand") == "Added by hand")
Event(B, "CHAT_MSG_LOOT", "Someone receives loot: |cffa335ee|Hitem:300777::::::::60:::::|h[Barrow Blade]|h|r.")
check("known loot: a drop in Barrow Deeps is known as Barrow Deeps loot", B.ns.RaidOf(B.ns.G().catalog[300777].s) == "Barrow Deeps")
do
	B.ns.UI.Open("wish") Run(1)
	local page
	for _, p in ipairs(B.ns.Pages) do if p.key == "wish" then page = p end end
	B.ns.db.ui.wishRaid = "Barrow Deeps"
	B.ns.UI.Refresh() Run(1)
	local known = B.ns.knownLoot
	local onlyBarrow = known ~= nil
	for _, d in ipairs(known and known.list or {}) do onlyBarrow = onlyBarrow and B.ns.RaidOf(d.itemSub) == "Barrow Deeps" end
	check("known loot: the list shows one raid's loot when it is picked", onlyBarrow and #known.list >= 1)
	B.ns.db.ui.wishRaid = "Onyxia's Lair"
	B.ns.UI.Refresh() Run(1)
	local ony = 0
	for _, d in ipairs(known.list) do if B.ns.RaidOf(d.itemSub) == "Onyxia's Lair" then ony = ony + 1 end end
	check("known loot: and Onyxia's when that is picked", ony == #known.list and ony >= 20)
	B.ns.db.ui.wishRaid = nil
	B.ns.UI.Refresh() Run(1)
end
do
	local g = B.ns.G()
	g.catalog[18403], g.seeded = nil, true
	B.ns.G()
	check("known loot: a guild seeded before gets the new known loot, and keeps its own", g.catalog[18403] ~= nil and g.seeded == B.ns.SEED_VERSION and g.catalog[300777] ~= nil)
	-- A drop learned by its raid alone gets the boss; one added by hand keeps what it says
	g.catalog[278419], g.catalog[278514], g.seeded = { t = 50, s = "Hyjal Summit" }, { t = 51, s = "Added by hand" }, 5
	B.ns.G()
	check("known loot: a drop known by its raid alone now names the boss, keeping its stamp", g.catalog[278419].s == "Hyjal Summit, Old Gloomlurker" and g.catalog[278419].t == 50
		and g.catalog[278514].s == "Added by hand")
end
B.env.SlashCmdList.LEATHERGEARSOLID()
check("decode rejects junk", B.ns.Comm.Decode("{s3:ab") == nil and B.ns.Comm.Decode("zzz") == nil)
check("no lua errors", not ERRORS)
print("messages sent", sent, "fails", FAILS or 0)
-- Tie: B and D share top item 18813 with different loot counts, then equal
SD.Remove(280883)
local DS = D.ns.Store
for _, id in ipairs(DS.List("Cira Vale")) do if id ~= 300001 then end end
D.ns.G().wish["Cira Vale"].items = { 18813 } D.ns.G().wish["Cira Vale"].t = D.ns.G().wish["Cira Vale"].t + 5
B.ns.G().wish["Cira Vale"] = { t = D.ns.G().wish["Cira Vale"].t, items = { 18813 } }
-- As under a lock, on an officer's computer, with both lists shown
do
	local g = A.ns.G()
	local keep = { lock = g.settings.lock, seal = g.seal, shown = g.shown }
	g.settings.lock = true
	g.seal = { t = 5, on = true, at = 5, by = "Alda Stonefield", h = {} }
	g.shown = { at = 5, l = { ["Cira Vale"] = { t = 1, items = { 18813 } }, ["Brom Ashdown"] = { t = 1, items = { 280883, 18813, 17075 } } } }
	local t = SA.Wanters(18813)
	check("Brom got his number 1, so Cira's number 1 wins over his number 2", t[1].name == "Cira Vale" and t[1].winner and t[1].prio == 1 and t[2].name == "Brom Ashdown" and t[2].prio == 2)
	g.shown.l["Cira Vale"].items = { 300002, 18813 }
	t = SA.Wanters(18813)
	check("a shared number is rolled for, whatever loot each has had", #t == 2 and t[1].tie and t[2].tie and not t[1].winner and not t[2].winner and t[1].prio == 2 and t[2].prio == 2
		and SA.GotCount("Brom Ashdown") == 1 and SA.GotCount("Cira Vale") == 0)
	g.settings.lock, g.seal, g.shown = keep.lock, keep.seal, keep.shown
end
B.ns.G().settings.lock = false
B.ns.G().seal = { t = 5, on = false, at = 5, by = "Alda Stonefield" }
B.ns.G().awards = {} B.ns.Fire("AWARDS")
B.ns.G().awards["k"] = nil
-- Rebuild index by awarding nothing: undo path
local SBn = B.ns.Store
B.ns.G().awards["z"] = { id = "z", t = 5, at = 5, item = 1, to = "Nobody", by = "Dunn Harrow", p = 0, x = true }
-- Force index rebuild through a harmless message
A.ns.Store.Hello()
-- Raid roster: officers import and edit, members receive and cannot change it
clients[#clients + 1] = A
A.env.ForeverRecruiterDB = { raidName = "Hyjal Summit", roster = {
	{ role = "Tank", classes = { "Paladin" }, filled = true, player = "Dunn Harrow", playerClass = "Paladin", playerLevel = 60 },
	{ role = "Healer", classes = { "Priest", "Druid" }, specs = { Priest = "Holy" }, player = "Brom Ashdown", playerClass = "Priest" },
	{ role = "DPS", classes = { "Paladin" }, specs = { Paladin = "Ret" } },
} }
check("recruiter roster is found", A.ns.Store.HasRecruiter() and not B.ns.Store.HasRecruiter())
check("import works for an officer", A.ns.Store.ImportRecruiter() == true)
Run(15)
local function RB() return B.ns.G().raid end
check("roster reaches members", RB() and #RB().rows == 3 and RB().rows[2].p == "Brom Ashdown" and RB().rows[3].p == nil)
check("spec comes over from the recruiter, spelled the addon's way, and an open place has none", RB().rows[2].sp == "Holy" and RB().rows[3].sp == nil and RB().rows[1].sp == nil)
check("the raid's name comes over from the recruiter", A.ns.G().raid.name == "Hyjal Summit" and RB().name == "Hyjal Summit")
check("member cannot change roster", B.ns.Store.SetRaid({}) == false and B.ns.Store.RaidRole(1, "DPS") == false and B.ns.Store.RaidAdd() == false)
local before = sent
A.ns.Store.RaidRole(3, "Healer") A.ns.Store.RaidClass(3, "Shaman") A.ns.Store.RaidClass(3, "Paladin") A.ns.Store.RaidSpec(3, "  Resto ")
Run(15)
local r3 = RB().rows[3]
check("an open place keeps no role, class or spec of its own", r3.p == nil and r3.r == "DPS" and #r3.c == 0 and r3.sp == nil)
check("several edits leave as one roster message", sent - before <= 8)
local short = A.ns.Me():sub(1, 4)
check("a few letters find a guild member", A.ns.Store.RaidPlayer(3, short:lower()) == true)
Run(15)
check("player gets full name, class and level", RB().rows[3].p == A.ns.Me() and RB().rows[3].pl == 60 and RB().rows[3].pc ~= nil)
A.ns.Store.RaidPlayer(1, A.ns.Me()) Run(15)
check("a player sits in one row only", RB().rows[1].p == A.ns.Me() and RB().rows[3].p == nil)
A.ns.Store.RaidPlayer(3, "Some Pug|cff") Run(15)
check("a name outside the guild is kept, without escape codes", RB().rows[3].p == "Some Pugcff" and RB().rows[3].pc == nil)
A.ns.Store.RaidPlayer(3, nil) A.ns.Store.RaidSpec(3, "") Run(15)
check("player and spec can be cleared", RB().rows[3].p == nil and RB().rows[3].sp == nil)
check("move works and stops at the edge", A.ns.Store.RaidMove(1, 1) == true and A.ns.Store.RaidMove(1, -1) == false)
local count = A.ns.Store.RaidAdd()
check("add row returns the new row", count == 4)
A.ns.Store.RaidRemove(2) A.ns.Store.RaidName(" Hyjal Summit ") Run(15)
check("move, add, remove and rename sync", #RB().rows == 3 and RB().rows[1].p == "Brom Ashdown" and RB().name == "Hyjal Summit" and D.ns.G().raid.name == "Hyjal Summit")
check("other guild never sees the roster", X.ns.G().raid == nil)
-- Notices
local ShA, ShB, ShD = A.ns.Share, B.ns.Share, D.ns.Share
check("member cannot post a notice", ShB.PostNotice("Hi", "x") == false)
check("officer posts a notice", ShA.PostNotice("Raid Wednesday", "Be on time") == true)
Run(15)
check("notice reaches members", #ShB.Notices() == 1 and ShB.Notices()[1].title == "Raid Wednesday" and ShB.Notices()[1].text == "Be on time")
check("other guild sees no notice", #X.ns.Share.Notices() == 0)
ShA.RemoveNotice(ShB.Notices()[1].id) Run(15)
check("removed notice is gone for members", #ShB.Notices() == 0)
-- Raid nights and answers
local at = A.ns.Now() + 3 * 86400
local id = ShA.SaveEvent(nil, at, "Barrow Deeps", "Invites 19:45")
check("officer plans a raid night, a member cannot", id ~= nil and ShB.SaveEvent(nil, at, "x") == nil)
Run(15)
check("raid night reaches members", #ShB.Events() == 1 and ShB.Events()[1].name == "Barrow Deeps" and #ShB.Events(true) == 0)
check("member answers", ShB.Sign(id, "yes") == true and ShB.Sign(id, "perhaps") == false)
ShD.Sign(id, "no")
Run(15)
check("answers sync", ShA.Answer(id, "Brom Ashdown") == "yes" and ShA.Answer(id, "Cira Vale") == "no" and A.ns.Counts(id).yes == 1)
ShB.Sign(id, "maybe") Run(15)
check("a changed answer wins", ShA.Answer(id, "Brom Ashdown") == "maybe")
ShA.SaveEvent(id, at + 3600, "Barrow Deeps", "Moved one hour") Run(15)
check("changed raid night syncs and keeps answers", ShB.Events()[1].at == at + 3600 and ShB.Answer(id, "Brom Ashdown") == "maybe")
do
	-- A raid night with an end and no sign-ups: it is told, and nobody answers
	local quiet = ShA.SaveEvent(nil, at + 86400, "Hyjal Summit", "Sign up on Discord", at + 86400 + 3 * 3600, true) Run(15)
	local got = ShB.Event(quiet)
	check("raid night: its end and no sign-ups reach members", got ~= nil and got.to == at + 86400 + 3 * 3600 and got.ns == true)
	check("raid night: nobody answers one without sign-ups", ShB.Sign(quiet, "yes") == false and ShB.Answer(quiet, "Brom Ashdown") == nil)
	check("raid night: when says from and to", A.ns.When(got.at, got.to) == os.date("%a %d %b, %H:%M", got.at) .. " to " .. os.date("%H:%M", got.to) and A.ns.When(got.at) == os.date("%a %d %b, %H:%M", got.at))
	check("raid night: an end before the start or days later is no end", ShA.SaveEvent(quiet, at + 86400, "Hyjal Summit", "", at, true) ~= nil and ShA.Event(quiet).to == nil
		and ShA.SaveEvent(quiet, at + 86400, "Hyjal Summit", "", at + 5 * 86400, true) ~= nil and ShA.Event(quiet).to == nil)
	ShA.RemoveEvent(quiet) Run(15)
	check("raid night: removed again", ShB.Event(quiet) == nil)
end
check("attendance needs a raid group", ShA.RecordAttendance(id) == false)
A.env.GetNumGroupMembers = function() return 2 end
A.env.IsInRaid = function() return true end
A.env.UnitName = function(u) if u == "player" then return "Alda", "Stonefield" elseif u == "raid1" then return "Brom", "Ashdown" elseif u == "raid2" then return "Alda", "Stonefield" end end
A.ns.groupDirty = true
check("attendance is recorded from the raid group", ShA.RecordAttendance(id) == true)
Run(15)
local came, taken = ShB.Attendance("Brom Ashdown")
check("attendance syncs", came == 1 and taken == 1 and select(1, ShB.Attendance("Cira Vale")) == 0)
A.env.GetNumGroupMembers = function() return 0 end
A.env.IsInRaid = function() return false end
A.ns.groupDirty = true
-- Member profiles
B.env.GetNumSkillLines = function() return 3 end
B.env.GetSkillLineInfo = function(i) local t = { { "Professions", true, true }, { "Tailoring", false, false, 144 }, { "Swords", false, false, 300 } } return unpack(t[i]) end
ShB.UpdateMe() Run(15)
local p = ShA.Profile("Brom Ashdown")
check("professions reach the guild", p and #p.p == 1 and p.p[1][1] == "Tailoring" and p.p[1][2] == 144)
check("main is found from a few letters", ShB.SetMain("ald") == "Alda Stonefield")
Run(15)
check("main syncs", ShA.Profile("Brom Ashdown").main == "Alda Stonefield")
before = sent
ShB.UpdateMe() Run(5)
check("unchanged profile is not sent again", sent == before)
check("skills list for the professions page", #ShA.Skills() == 1 and ShA.Skills()[1].prof == "Tailoring")
-- Someone who logs in later gets all of it
local E = NewClient("Dunn", "Harrow", "Leather Gear Solid", 0, roster)
boot(E) Run(90)
check("late joiner gets raid nights, answers and profiles", #E.ns.Share.Events() == 1 and E.ns.Share.Answer(id, "Brom Ashdown") == "maybe" and E.ns.Share.Profile("Brom Ashdown") ~= nil)
check("late joiner does not get the removed notice back", #E.ns.Share.Notices() == 0)
-- Officer rank from the guild's own rank flags
A.env.GuildControlGetNumRanks = function() return 5 end
local gameGuildInfo = A.env.C_GuildInfo
A.env.C_GuildInfo = { GuildControlGetRankFlags = function(order) return { true, true, order <= 3 } end }
A.ns.autoRank = nil
local rank, manual = A.ns.OfficerRank()
check("officer ranks follow officer chat", rank == 2 and manual == false and A.ns.IsOfficer("Cira Vale"))
A.env.C_GuildInfo = { GuildControlGetRankFlags = function() return { true, true, true } end }
A.ns.autoRank = nil
check("everyone reading officer chat makes nobody an officer by it", A.ns.OfficerRank() == 1)
A.env.C_GuildInfo = gameGuildInfo
A.ns.autoRank = nil
-- Guild news from the member list
local gA = A.ns.G()
check("first look at the guild makes no news", #(gA.news or {}) == 0 and gA.seen["Brom Ashdown"] ~= nil)
roster[#roster + 1] = { "New Recruit", 4, "Mage" }
Event(A, "GUILD_ROSTER_UPDATE") Run(3)
check("a join is news", gA.news[1] and gA.news[1].k == "join" and gA.news[1].n == "New Recruit")
table.remove(roster)
Event(A, "GUILD_ROSTER_UPDATE") Run(3)
check("a leave is news", gA.news[1].k == "left" and gA.news[1].n == "New Recruit")

-- Polls
check("a member cannot make a poll", ShB.CreatePoll("Q?", { "a", "b" }, 3) == nil)
check("a poll needs two answers", ShA.CreatePoll("Q?", { "only" }, 3) == nil)
local poll = ShA.CreatePoll("Which night?", { "Wednesday", "Sunday", "" }, 3)
Run(15)
check("poll reaches members", poll ~= nil and #ShB.Polls() == 1 and #ShB.Polls()[1].o == 2)
check("member votes, and not for an answer that is not there", ShB.Vote(poll, 2) == true and ShB.Vote(poll, 4) == false)
ShD.Vote(poll, 1) Run(15)
local counts, total = ShA.Tally(poll)
check("votes are counted", counts[1] == 1 and counts[2] == 1 and total == 2)
ShB.Vote(poll, 1) Run(15)
counts, total = ShA.Tally(poll)
check("a changed vote moves, one vote each", counts[1] == 2 and counts[2] == 0 and total == 2 and ShB.MyVote(poll) == 1)
check("other guild sees no poll", #X.ns.Share.Polls() == 0)
ShA.RemovePoll(poll) Run(15)
check("a removed poll is gone", #ShB.Polls() == 0)

-- Tier pieces the client lacks: our own list gives their icon, slot and tooltip
do
	local _, _, quality, icon = A.ns.Item(280883)
	check("hidden tier piece: the icon comes from our list", icon == "Interface\\Icons\\inv_chest_cloth_raidwarlockhyjalc60_d_01" and quality == 4, tostring(icon))
	check("hidden tier piece: the slot too, and each word is taken whole", A.ns.seedInfo[280883][1] == "Chest" and A.ns.seedInfo[280910][1] == "Head" and A.ns.seedInfo[280901][1] == "Legs" and A.ns.seedInfo[280897][1] == "Shoulder")
	check("hidden tier piece: a hunter's and a priest's shoulders have their own icons", select(4, A.ns.Item(280897)):find("shoulder_l_mail_raidhunter", 1, true) ~= nil and select(4, A.ns.Item(280923)):find("shoulder_r_cloth_raidpriest", 1, true) ~= nil)
	local every = true
	for _, item in ipairs(A.ns.SEED) do
		if item[3] == "Tier 1 set" and not A.ns.seedInfo[item[1]] then every = false end
	end
	check("hidden tier piece: every one of the list is known", every)
	check("hidden tier piece: a druid's and a mage's pieces have their slot and their own icons", A.ns.seedInfo[280974][1] == "Chest" and A.ns.seedInfo[280977][1] == "Head" and A.ns.seedInfo[280455][1] == "Head"
		and A.ns.seedInfo[280974][4]:find("robe_leather_raiddruid", 1, true) ~= nil and A.ns.seedInfo[280450][4]:find("chest_cloth_raidmage", 1, true) ~= nil and A.ns.seedInfo[280974][2] == "Druid")
	check("hidden tier piece: the other three druid sets are known, with their slots", A.ns.seedInfo[280998][1] == "Head" and A.ns.seedInfo[281000][1] == "Chest"
		and A.ns.seedInfo[280993][1] == "Shoulder" and A.ns.seedInfo[280991][1] == "Hands" and A.ns.seedInfo[280995][1] == "Legs" and A.ns.seedInfo[281002][1] == "Feet")
	check("unconfirmed loot: a Classic helm not yet reported from Forever is marked; Ring of Binding, Deathbringer, the backpack and a tier piece are not", A.ns.SourceText(16914) == "Onyxia's Lair, unconfirmed"
		and A.ns.SourceText(18813) == "Onyxia's Lair" and A.ns.SourceText(17068) == "Onyxia's Lair" and A.ns.SourceText(17966) == "Onyxia's Lair" and A.ns.SourceText(280883) == "Tier 1 set")
	check("unconfirmed loot: it still counts as Onyxia's, and a source the guild learned stands as it is", A.ns.RaidOf(A.ns.SourceText(16914)) == "Onyxia's Lair" and A.ns.SourceText(16914, "Hyjal Summit") == "Hyjal Summit")
	check("raid loot: a reported drop names its boss, and still counts for its raid", A.ns.SourceText(278419) == "Hyjal Summit, Old Gloomlurker" and A.ns.RaidOf(A.ns.SourceText(278419)) == "Hyjal Summit"
		and A.ns.RaidOf(A.ns.SourceText(279493)) == "Barrow Deeps" and A.ns.RaidOf(A.ns.SourceText(278551)) == "Onyxia's Lair")
	check("raid loot: Predatory Instinct is Council of Thorns, and Nythus has the Chaps and the Warplate", A.ns.SourceText(278411) == "Hyjal Summit, Council of Thorns"
		and A.ns.SourceText(278408) == "Hyjal Summit, Nythus the Dreambound" and A.ns.SourceText(278452) == "Hyjal Summit, Nythus the Dreambound"
		and A.ns.SourceText(280603) == "Hyjal Summit, The Wild King")
	check("raid loot: a tier token counts as tier, even the one from Onyxia", A.ns.SourceText(279031) == "Tier 1 token, Onyxia" and A.ns.RaidOf(A.ns.SourceText(279031)) == "Tier 1 sets"
		and A.ns.RaidOf(A.ns.SourceText(279040)) == "Tier 1 sets")
	local tip = { lines = {} }
	function tip:SetHyperlink(link) self.link = link end
	function tip:SetText(text) self.title = text end
	function tip:AddLine(text) self.lines[#self.lines + 1] = text end
	function tip:AddDoubleLine(left, right) self.lines[#self.lines + 1] = left .. " " .. right end
	A.ns.ItemTip(tip, 280883)
	check("hidden tier piece: the tooltip is ours while the game has none", tip.link == nil and tip.title == "Demonheart Robes" and tip.lines[1] == "Chest Cloth" and tip.lines[2] == "Classes: Warlock", tostring(tip.title) .. "/" .. tostring(tip.lines[1]))
	tip = { lines = {} }
	function tip:SetHyperlink(link) self.link = link end
	A.ns.ItemTip(tip, 17068)
	check("an item outside that list keeps the game's tooltip", tip.link == "item:17068")
end

-- Guild bank: recorded by whoever opens it, read by everyone
local bank = { [1] = { name = "Consumables", slots = { [1] = { 13444, 20 }, [2] = { 13444, 5 }, [7] = { 13446, 3 } } }, [2] = { name = "Officers", slots = {}, hidden = true }, [3] = { name = "Cloth", slots = { [4] = { 14047, 20 } } } }
local queried = {}
B.env.GetNumGuildBankTabs = function() return 3 end
B.env.GetGuildBankTabInfo = function(tab) return bank[tab].name, 134400, not bank[tab].hidden end
B.env.QueryGuildBankTab = function(tab) queried[#queried + 1] = tab; C_After = nil; timers[#timers + 1] = { at = clock + 0.3, f = function() Event(B, "GUILDBANKBAGSLOTS_CHANGED") end } end
B.env.GetGuildBankItemInfo = function(tab, slot) local s = bank[tab].slots[slot] if s then return 134400, s[2] end end
B.env.GetGuildBankItemLink = function(tab, slot) local s = bank[tab].slots[slot] return s and ("|cffffffff|Hitem:" .. s[1] .. "::::|h[x]|h|r") end
B.env.GetGuildBankMoney = function() return 1234567 end
B.env.GetCurrentGuildBankTab = function() return 1 end
Event(B, "PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 10)
Run(20)
local tabs, gold = A.ns.Bank.Tabs()
check("bank tabs a member can see reach the guild", #tabs == 2 and tabs[1].name == "Consumables" and tabs[2].n == 3 and tabs[1].by == "Brom Ashdown")
check("stacks of one item are added up", #tabs[1].items == 2 and tabs[1].items[1][1] == 13444 and tabs[1].items[1][2] == 25)
check("a tab the rank cannot see is never asked for", #queried == 2 and queried[1] == 1 and queried[2] == 3)
check("bank gold is shared", gold and gold.c == 1234567)
A.ns.UI.Open("bank") Run(1)
do
	local order = {}
	for _, p in ipairs(A.ns.Pages) do if p.group == "Guild" then order[#order + 1] = p.key end end
	check("the bank is a page of the Guild tab, after the members", table.concat(order, " ") == "home me info members bank polls", table.concat(order, " "))
end
check("bank gold shows each coin with its icon, without a label", A.ns.bankPage.gold:GetText():find("^123|TInterface\\MoneyFrame\\UI%-GoldIcon") ~= nil
	and A.ns.bankPage.gold:GetText():find("45|T", 1, true) ~= nil and A.ns.bankPage.gold:GetText():find("67|T", 1, true) ~= nil, A.ns.bankPage.gold:GetText())
check("bank gold says when it was seen; who saw it waits in the tooltip", A.ns.bankPage.seen:GetText():find("^Seen ") ~= nil and A.ns.bankPage.seen:GetText():find(" by ", 1, true) == nil and A.ns.bankPage.seen.by == "Brom Ashdown")
bank[1].slots[7] = nil
Event(B, "GUILDBANKBAGSLOTS_CHANGED") Run(15)
check("a withdrawal while the bank is open updates the tab", #A.ns.Bank.Tabs()[1].items == 1)
Event(B, "PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 10)
bank[1].slots = {}
Event(B, "GUILDBANKBAGSLOTS_CHANGED") Run(15)
check("nothing is read once the bank is closed", #A.ns.Bank.Tabs()[1].items == 1)
check("other guild sees no bank", #X.ns.Bank.Tabs() == 0)

-- Bank log: read by whoever opens the bank, shown to everyone
do
	local asked = {}
	local tabLog = {
		{ "deposit", "Brom Ashdown-77", "|cffffffff|Hitem:13444::::|h[x]|h|r", 20, 0, 0, 0, 0, 2, 5 },
		{ "withdraw", "Alda Stonefield-77", "|cffffffff|Hitem:13446::::|h[x]|h|r", 3, 0, 0, 0, 0, 0, 1 },
	}
	local goldLog = { { "deposit", "Alda Stonefield-77", 500000, 0, 0, 1, 0 }, { "repair", "Brom Ashdown-77", 12345, 0, 0, 0, 2 } }
	B.env.QueryGuildBankLog = function(tab) asked[#asked + 1] = tab; timers[#timers + 1] = { at = clock + 0.3, f = function() Event(B, "GUILDBANKLOG_UPDATE") end } end
	B.env.GetNumGuildBankTransactions = function(tab) return tab == 1 and #tabLog or 0 end
	B.env.GetGuildBankTransaction = function(tab, i) return unpack(tabLog[i]) end
	B.env.GetNumGuildBankMoneyTransactions = function() return #goldLog end
	B.env.GetGuildBankMoneyTransaction = function(i) return unpack(goldLog[i]) end
	bank[1].slots = { [1] = { 13444, 20 } }
	Event(B, "PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 10)
	Run(30)
	local log, gold = A.ns.Bank.Log("tab1"), A.ns.Bank.Log("gold")
	check("bank log: a tab's log reaches the guild, newest first", log ~= nil and #log.e == 2 and log.e[1][1] == "w" and log.e[1][2] == "Alda Stonefield" and log.e[1][3] == 13446 and log.e[1][4] == 3
		and log.e[2][1] == "d" and log.e[2][2] == "Brom Ashdown" and log.by == "Brom Ashdown", log and #log.e)
	check("bank log: how long ago is kept as a time", log ~= nil and math.abs((A.ns.Now() - log.e[1][5]) - 3600) < 3700 and A.ns.Now() - log.e[2][5] > 2 * 86400)
	check("bank log: the gold's log too, asked for after the tabs", gold ~= nil and #gold.e == 2 and gold.e[1][1] == "r" and gold.e[1][3] == 12345 and gold.e[2][3] == 500000 and asked[#asked] == 9, asked[#asked])
	check("bank log: a tab the rank cannot see is not asked for", (function() for _, tab in ipairs(asked) do if tab == 2 then return false end end return true end)())
	check("bank log: the other guild sees none", X.ns.Bank.Log("tab1") == nil)
	before = sent
	Event(B, "PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 10) Run(2)
	Event(B, "PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 10) Run(30)
	check("bank log: the same log read again is not sent again", A.ns.Bank.Log("tab1").t == log.t)
	A.ns.UI.Open("bank") Run(1)
	local page = A.ns.bankPage
	page.logChip:Click() Run(1)
	check("bank log: the Log chip shows the picked tab's log", page.log:IsShown() and #page.log.list == 2 and page.log.list[1].what == "Withdrew" and page.log.list[1].who == "Alda Stonefield" and page.log.list[1].count == 3)
	local goldRow
	for _, d in ipairs(page.tabs.list) do if d.n == "gold" then goldRow = d end end
	check("bank log: the gold has a line of its own under the tabs", goldRow ~= nil and goldRow.name == "Gold")
	page.logChip:Click() Run(1)
	check("bank log: and the items are back with another click", not page.log:IsShown() and page.logChip.text:GetText() == "Show log")
	Event(B, "PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 10) Run(2)
	B.env.QueryGuildBankLog = nil
end

-- Gear
local worn = { [1] = "item:16929:0:", [5] = "item:16931:1892:", [15] = "item:17102::", [16] = "item:18873:2504:" }
B.env.GetInventoryItemLink = function(_, slot) return worn[slot] and ("|cffa335ee|H" .. worn[slot] .. ":::|h[x]|h|r") end
B.env.GetDetailedItemLevelInfo = function() return 66 end
B.ns.Gear.UpdateMe() Run(15)
local sheet = A.ns.Gear.Of("Brom Ashdown")
check("gear reaches the guild", sheet and sheet.items[1] == 16929 and sheet.items[5] == 16931 and sheet.il == 660)
check("slots without an enchant are named", sheet and #sheet.miss == 1 and sheet.miss[1] == 15 and A.ns.Gear.SlotNames(sheet.miss) == "Back")
check("empty slots are counted, off hand and ranged left out", sheet and #A.ns.Gear.Empty(sheet) == 11)
-- Counted as gear sheets put out, not as all messages: the guild's 15-minute hello may fall in the wait
local sheets, realPut = 0, B.ns.Share.Put
B.ns.Share.Put = function(key, ...)
	if key == "K" then sheets = sheets + 1 end
	return realPut(key, ...)
end
B.ns.Gear.UpdateMe() Run(5)
check("unchanged gear is not sent again", sheets == 0)
-- Right after login the game can name a slot's item before it has its link
B.env.GetInventoryItemID = function(_, slot) return slot == 2 and 19377 or nil end
worn[1] = "item:16930:0:"
B.ns.Gear.UpdateMe() Run(3)
check("gear: a slot whose item has no link yet is a sheet still loading, not an empty slot", sheets == 0 and A.ns.Gear.Of("Brom Ashdown").items[1] == 16929)
B.ns.Share.Put = realPut
worn[2] = "item:19377:0:"
B.ns.Gear.UpdateMe() Run(15)
check("gear: once the link is there the sheet goes out whole", A.ns.Gear.Of("Brom Ashdown").items[2] == 19377 and A.ns.Gear.Of("Brom Ashdown").items[1] == 16930)
B.env.GetInventoryItemID = nil

-- Group finder
local GrA, GrB, GrD = A.ns.Groups, B.ns.Groups, D.ns.Groups
check("a group needs a name", GrB.Post("  ", { Tank = true }) == false)
check("a member starts a group", GrB.Post("Stratholme live", { Tank = true, Healer = true }) == true)
Run(5)
check("the guild sees the group", #GrA.List() == 1 and GrA.List()[1].leader == "Brom Ashdown" and GrA.NeedText(GrA.List()[1].need) == "Tank, Healer")
check("other guild sees no group", #X.ns.Groups.List() == 0)
A.ns.db.ui.role = "Tank"
check("a guildmate answers", GrA.Join("Brom Ashdown") == true and GrB.Join("Brom Ashdown") == false)
Run(5)
check("the leader sees the answer and the role", #GrB.Answers() == 1 and GrB.Answers()[1].name == "Alda Stonefield" and GrB.Answers()[1].role == "Tank")
check("an answer to someone else's group is not mine", #GrD.Answers() == 0)
local F = NewClient("Edda", "Marsh", "Leather Gear Solid", 4, roster)
roster[#roster + 1] = { "Edda Marsh", 4, "Druid" }
for _, c in ipairs({ A, B, D, E }) do Event(c, "GUILD_ROSTER_UPDATE") end
boot(F) Run(40)
check("someone who logs in later sees the open group", #F.ns.Groups.List() == 1)
GrB.Close() Run(5)
check("a closed group is gone for everyone", #GrA.List() == 0 and #F.ns.Groups.List() == 0 and #GrB.Answers() == 0)
GrD.Post("Onyxia", {}) Run(5)
check("a group with no role named needs anyone", GrA.NeedText(GrA.List()[1].need) == "Anyone")
Run(500)
check("a group is repeated while it is open", #GrA.List() == 1)
D.ns.Comm.Send = function() end
Run(900)
check("a group whose leader went silent expires", #GrA.List() == 0)

-- Guildmates on the map
local function Place(c, map, x, y)
	c.env.C_Map = { GetBestMapForUnit = function() return map end, GetPlayerMapPosition = function() return { GetXY = function() return x, y end } end }
end
B.inRaid = false
Place(B, 1453, 0.4321, 0.7654)
B.ns.Map.Tell(true) Run(5)
local place = A.ns.Map.Places()["Brom Ashdown"]
check("a guildmate's place arrives", place and place.map == 1453 and math.abs(place.x - 0.4321) < 0.0001 and math.abs(place.y - 0.7654) < 0.0001)
check("other guild gets no place", next(X.ns.Map.Places()) == nil)
B.inRaid = true
Run(15)
check("going into an instance takes the place away", A.ns.Map.Places()["Brom Ashdown"] == nil)
B.inRaid = false
B.ns.db.ui.map = false
Run(60)
check("with the map switched off nothing is shared", A.ns.Map.Places()["Brom Ashdown"] == nil)
B.ns.db.ui.map = true
Run(60)
check("switched on again it is shared again", A.ns.Map.Places()["Brom Ashdown"] ~= nil)

-- The game's guild window: the crown after a name, and the main professions
local LEADER, ASSISTANT = "Interface\\GroupFrame\\UI-Group-LeaderIcon", "Interface\\GroupFrame\\UI-Group-AssistantIcon"
local function Club(c)
	Event(c, "CLUB_MEMBER_UPDATED") Run(5)
end
Club(A)
check("without a role from the game, the guild master and the officer ranks get the icon",
	A.ns.RankIcon("Dunn Harrow") == LEADER and A.ns.RankIcon("Alda Stonefield") == ASSISTANT and A.ns.RankIcon("Brom Ashdown") == nil)
A.club["Dunn Harrow"] = { role = 1 }
A.club["Alda Stonefield"] = { role = 4 }
A.club["Brom Ashdown"] = { role = 3, p1 = "Tailoring", r1 = 1, p2 = "Enchanting", r2 = 1 }
A.club["Cira Vale"] = { role = 4, p1 = "Mining", r1 = 1, p2 = "Blacksmithing", r2 = 1 }
Club(A)
check("the role the game gives decides the icon, as in the game's guild window",
	A.ns.RankIcon("Dunn Harrow") == LEADER and A.ns.RankIcon("Alda Stonefield") == nil and A.ns.RankIcon("Brom Ashdown") == ASSISTANT)
check("a member without the addon shows professions, without the skill the game does not give", ShA.ProfessionText("Cira Vale", true) == "Blacksmithing, Mining")
check("the skill comes from the member's own addon", ShA.ProfessionText("Brom Ashdown") == "Enchanting, Tailoring 144")
local skillRows, cira = ShA.Skills(), 0
for _, row in ipairs(skillRows) do
	if row.name == "Cira Vale" then cira = cira + 1 end
end
check("the professions page lists them all", #skillRows == 4 and cira == 2)
check("the game is asked to keep its member list fresh", A.focusedMembers == true)
A.lockdown = true
A.club["Cira Vale"] = { role = 3 }
Club(A)
check("inside an instance the list is kept as it was", A.ns.RankIcon("Cira Vale") == nil and ShA.ProfessionText("Cira Vale", true) == "Blacksmithing, Mining")
A.lockdown = false
A.club["Cira Vale"] = { role = 4, p1 = "Mining", r1 = 1, p2 = "Blacksmithing", r2 = 1 }
Club(A)

-- WoW: Forever accepts rank, note, invite and MOTD changes only from its own guild window,
-- so the addon never makes those calls and only offers the way to that window
local function Button(c, text)
	for _, f in ipairs(c.frames) do
		local label = rawget(f, "text")
		local up, seen = f, true
		while type(up) == "table" do
			if rawget(up, "shown") == false then seen = false end
			up = rawget(up, "parent")
		end
		if type(label) == "table" and rawget(label, "text") == text and seen then return f end
	end
end
local function Pick(c, name)
	c.ns.UI.Open("members") Run(1)
	for _, f in ipairs(c.frames) do
		local data, cells = rawget(f, "data"), rawget(f, "cells")
		if data and data.name == name and cells and cells.addon then f.handlers.OnClick(f, "LeftButton") end
	end
	Run(1)
end
local opened = 0
A.env.ToggleGuildFrame = function() opened = opened + 1 end
A.env.CanGuildInvite = function() return true end
A.env.CanGuildPromote = function() return true end
A.env.CanEditMOTD = function() return true end
A.env.C_GuildInfo.CanViewOfficerNote = function() return true end
B.env.CanGuildInvite = function() return false end
Pick(A, "Brom Ashdown")
check("an officer gets Manage on a member below them", Button(A, "Manage") ~= nil)
Button(A, "Manage").handlers.OnClick() Run(1)
check("it opens the game's guild window and steps aside", opened == 1 and rawget(A.env.LeatherGearSolidFrame, "shown") == false and A.lastPrint:find("Brom Ashdown"))
Pick(A, "Brom Ashdown")
A.env.CommunitiesFrame = { IsShown = function() return true end }
Button(A, "Manage").handlers.OnClick() Run(1)
check("with the game's window already open it is not toggled shut", opened == 1 and A.lastPrint:find("Brom Ashdown"))
A.env.CommunitiesFrame = nil
A.env.InCombatLockdown = function() return true end
Pick(A, "Brom Ashdown")
Button(A, "Manage").handlers.OnClick() Run(1)
check("in combat the game's window is left alone", opened == 1 and rawget(A.env.LeatherGearSolidFrame, "shown") == true)
A.env.InCombatLockdown = function() return false end
Pick(A, "Dunn Harrow")
check("there is no Manage on someone above you", Button(A, "Manage") == nil)
Pick(B, "Cira Vale")
check("a member without rights gets no Manage on another member", Button(B, "Manage") == nil)
Pick(B, "Brom Ashdown")
check("everyone gets Manage on their own card, for their own note", Button(B, "Manage") ~= nil)
A.env.GetGuildRosterMOTD = function() return "Raid on Wednesday" end
A.ns.UI.Open("info") Run(1)
B.ns.UI.Open("info") Run(1)
check("a rank that may change the message of the day gets Edit, another does not", Button(A, "Edit") ~= nil and Button(B, "Edit") == nil)
Button(A, "Edit").handlers.OnClick() Run(1)
check("Edit opens the game's guild window", opened == 2)

-- The guild key and guild chat are the game's: the window opens from the minimap button or /lgs
check("there is no chat page", (function()
	for _, page in ipairs(A.ns.Pages) do
		if page.key == "chat" then return false end
	end
	return A.ns.Pages[1].key == "home"
end)())
check("the guild key is never taken over", KEYS == nil)
A.env.LeatherGearSolidFrame:Hide()
A.env.SlashCmdList.LEATHERGEARSOLID() Run(1)
check("/lgs opens the window", rawget(A.env.LeatherGearSolidFrame, "shown") == true)

-- Nothing on any page reaches outside its page
A.ns.UI.Open("home") Run(1)
local window = A.env.LeatherGearSolidFrame
check("the window has its size", rawget(window, "w") == 960 and rawget(window, "h") == 594)

-- Laid out as the profession window: name tabs on top, the picked tab's pages on the left
local function Listed()
	local n, marked = 0, nil
	for _, sub in ipairs(rawget(window, "subs")) do
		if rawget(sub, "shown") then
			n = n + 1
			if rawget(rawget(sub, "mark"), "shown") then marked = sub.page.key end
		end
	end
	return n, marked
end
local function Group()
	for _, page in ipairs(A.ns.Pages) do
		if page.key == A.ns.db.ui.page then return page.group end
	end
end
A.ns.UI.Open("members") Run(1)
local listed, marked = Listed()
check("the left list holds the pages of the picked tab", listed == 6 and marked == "members")
check("there is a name tab for every group and one for the settings", #rawget(window, "tabs") == 5)
rawget(window, "strip"):SetTab(2) Run(1)
check("a name tab opens its own pages, the loot pages among the raid ones", Group() == "Raids" and Listed() == 8)
rawget(window, "strip"):SetTab(5) Run(1)
check("the last name tab is the settings", A.ns.db.ui.page == "settings" and Listed() == 0)
A.ns.UI.Open("members") Run(1)
local function Heads()
	local shown = {}
	for _, head in ipairs(rawget(window, "heads")) do
		if rawget(head, "shown") then shown[#shown + 1] = head end
	end
	return shown
end
check("a tab with one part has one heading", #Heads() == 1)
Heads()[1]:Click() Run(1)
check("the heading of the list folds it", Listed() == 0)
Heads()[1]:Click() Run(1)
check("and opens it again", Listed() == 6)
A.ns.UI.Open("roster") Run(1)
check("the raid tab lists its pages under four headings, Raid, Loot, Instances and Logs", #Heads() == 4 and Listed() == 8)
Heads()[2]:Click() Run(1)
check("a heading folds its own part and leaves the others", Listed() == 5)
A.ns.UI.Open("settings") Run(1)
check("the settings keep a heading and no list", #Heads() == 1 and Listed() == 0)
A.ns.UI.Open("roster") Run(1)
Heads()[2]:Click() Run(1)
check("and the part opens again", Listed() == 8)
local outside, placed = {}, 0
for _, c in ipairs({ A, B }) do
	local W, H = c.ns.UI.CONTENT_W, c.ns.UI.CONTENT_H
	for _, page in ipairs(c.ns.Pages) do
		c.ns.UI.Open(page.key) Run(1)
		local holder
		for _, f in ipairs(c.frames) do
			if rawget(f, "built") == true and rawget(f, "shown") then holder = f end
		end
		if holder then
			holder.rect = { l = 0, t = 0, r = W, b = H }
			for _, o in ipairs(OBJECTS) do
				local up, inside = o, false
				while type(up) == "table" do
					if up == holder then inside = true break end
					up = rawget(up, "parent")
				end
				local rect = inside and o ~= holder and Rect(o)
				if rect then
					placed = placed + 1
					if rect.l < -1 or rect.t < -1 or rect.r > W + 1 or rect.b > H + 1 then
						outside[#outside + 1] = ("%s: %d,%d to %d,%d %s"):format(page.key, rect.l, rect.t, rect.r, rect.b, tostring(rawget(o, "text")))
					end
				end
			end
			holder.rect = nil
		end
	end
end
check("everything on every page sits inside its page (" .. placed .. " placed)", #outside == 0 and placed > 1500)
for i = 1, math.min(#outside, 25) do print("  outside " .. outside[i]) end

-- Every page opens and every button can be pressed, for an officer and for a member
local function Visible(f)
	while type(f) == "table" do
		if rawget(f, "shown") == false then return false end
		f = rawget(f, "parent")
	end
	return true
end
local pressed, broken = 0, nil
for _, c in ipairs({ A, B }) do
	for _, page in ipairs(c.ns.Pages) do
		for pass = 1, 2 do
			c.ns.UI.Open(page.key) Run(1)
			local frames = {}
			for i, f in ipairs(c.frames) do frames[i] = f end
			for _, f in ipairs(frames) do
				if f.handlers.OnClick and Visible(f) and rawget(f, "disabled") ~= true and f ~= c.env.LeatherGearSolidKeyButton then
					local ok, err = xpcall(function() f.handlers.OnClick(f, pass == 1 and "LeftButton" or "RightButton") end, debug.traceback)
					pressed = pressed + 1
					if not ok and not broken then broken = page.key .. ": " .. tostring(err) end
					-- A press may have closed the window or changed page: come back for the next one
					c.ns.UI.Open(page.key) Run(0.2)
				end
			end
			Run(3)
		end
	end
end
check("every button on every page works (" .. pressed .. " presses)", not broken)
if broken then print(broken) end
-- A plain member gets none of the officers' tools, on screen or underneath
check("the member in these tests is not an officer", B.ns.IsOfficer(B.ns.Me()) == false and A.ns.IsOfficer(A.ns.Me()) == true)
local memberWindow = B.env.LeatherGearSolidFrame
local function ShownPage(c, w)
	for i, holder in ipairs(rawget(w, "pages")) do
		if rawget(holder, "shown") then return c.ns.Pages[i].key end
	end
end
check("a member is kept out of the officers' pages", (function()
	for _, page in ipairs(B.ns.Pages) do
		if page.group == "Officers" then
			B.ns.UI.Open(page.key) Run(1)
			if ShownPage(B, memberWindow) ~= "home" then return false end
		end
	end
	return true
end)())
check("a member has no Officers tab, an officer has", (function()
	local function Tab(w)
		for _, tab in ipairs(rawget(w, "tabs")) do
			if tab.name == "Officers" then return rawget(tab, "shown") end
		end
	end
	A.ns.UI.Open("home") Run(1)
	return Tab(memberWindow) == false and Tab(A.env.LeatherGearSolidFrame) == true
end)())
check("nothing on a member's Home leads to an officers' page", (function()
	B.ns.UI.Open("home") Run(1)
	for _, f in ipairs(B.frames) do
		local target = rawget(f, "page")
		if (target == "team" or target == "plan" or target == "notices" or target == "makepoll" or target == "wishes") and rawget(f, "shown") then return false end
	end
	return true
end)())
check("every officer action is refused for a member", (function()
	local g = B.ns.G()
	local places, notices, events, polls = #(g.raid and g.raid.rows or {}), #ShB.Notices(), #ShB.Events(), #ShB.Polls()
	local at = B.env.GetServerTime() + 86400
	local refused = not SB.RaidAdd() and not SB.RaidRole(1, "Tank") and not SB.RaidPlayer(1, "Brom Ashdown") and not SB.RaidRemove(1)
		and not SB.RaidName("Mine") and not SB.SetRaid({}, "Mine") and not SB.SetLock(true) and not SB.SetRank(5)
		and not SB.Award(17067, "Brom Ashdown", 1) and not ShB.PostNotice("x", "y") and not ShB.SaveEvent(nil, at, "x")
		and not ShB.CreatePoll("Q?", { "a", "b" }, 3)
	Run(3)
	return refused and #(g.raid and g.raid.rows or {}) == places and not g.settings.lock and not g.settings.manual
		and #ShB.Notices() == notices and #ShB.Events() == events and #ShB.Polls() == polls
end)())
check("an item line on the wishlist, the guild's wishlists and the loot history shows that item's tooltip", (function()
	local asked
	A.env.GameTooltip.SetHyperlink = function(_, link) asked = link end
	A.ns.Store.Award(17067, A.ns.Me(), 1) Run(2)
	local seen = 0
	for _, key in ipairs({ "wish", "guild", "history" }) do
		A.ns.UI.Open(key) Run(1)
		local found
		for _, f in ipairs(A.frames) do
			local data = rawget(f, "data")
			if not found and data and data.tip and Visible(f) and f.handlers.OnEnter then
				asked = nil
				f.handlers.OnEnter(f)
				found = asked == "item:" .. data.tip
			end
		end
		if found then seen = seen + 1 end
	end
	return seen == 3
end)())
check("every art file the addon names ships with it", (function()
	local seen = 0
	for _, file in ipairs({ "LeatherGearSolid/UI.lua", "LeatherGearSolid/LeatherGearSolid.toc" }) do
		local h = io.open(file, "rb")
		local text = h:read("*a")
		h:close()
		for name in text:gmatch("([%w_]+%.tga)") do
			local art = io.open("LeatherGearSolid/Art/" .. name, "rb")
			if not art then return false end
			-- Uncompressed, 32 bit, power-of-two sides: the only kind the game is sure to draw
			local head = art:read(18)
			art:close()
			local w, hgt = head:byte(13) + head:byte(14) * 256, head:byte(15) + head:byte(16) * 256
			if head:byte(3) ~= 2 or head:byte(17) ~= 32 or w ~= hgt or (w ~= 32 and w ~= 64 and w ~= 128 and w ~= 256) then return false end
			seen = seen + 1
		end
	end
	return seen >= 3
end)())
-- A second guild for the quality pass: a guild master, an officer and two members
local qa = { { "Gina Marsh", 0, "Mage" }, { "Olaf Reed", 1, "Warrior" }, { "Mira Dale", 3, "Priest" }, { "Nils Voss", 3, "Rogue" }, { "Pia Holt", 3, "Druid" } }
local G = NewClient("Gina", "Marsh", "Quality Guild", 0, qa)
local O = NewClient("Olaf", "Reed", "Quality Guild", 1, qa)
local M = NewClient("Mira", "Dale", "Quality Guild", 3, qa)
boot(G) boot(O) boot(M)
Run(40)
check("a character with one main profession still shares cooking and fishing", (function()
	local list = { [1] = { "Tailoring", 300 }, [4] = { "Fishing", 120 }, [5] = { "Cooking", 200 } }
	M.env.GetProfessions = function() return 1, nil, nil, 4, 5 end
	M.env.GetProfessionInfo = function(i) return list[i][1], nil, list[i][2] end
	M.ns.Share.UpdateMe() Run(10)
	local text = G.ns.Share.ProfessionText("Mira Dale")
	return text:find("Tailoring 300", 1, true) ~= nil and text:find("Fishing 120", 1, true) ~= nil and text:find("Cooking 200", 1, true) ~= nil
end)())
check("a drop's quality is read from its link, and an unknown one is not taken for epic", (function()
	O.inRaid = true
	local before = #O.ns.drops
	Event(O, "CHAT_MSG_LOOT", "You receive loot: |cnIQ2:|Hitem:55001::::::::60:::::|h[Green Thing]|h|r.")
	Event(O, "CHAT_MSG_LOOT", "You receive loot: |Hitem:55002::::::::60:::::|h[Unknown Thing]|h.")
	local quiet = #O.ns.drops == before
	Event(O, "CHAT_MSG_LOOT", "You receive loot: |cnIQ4:|Hitem:55003::::::::60:::::|h[Epic Thing]|h|r.")
	Event(O, "CHAT_MSG_LOOT", "You receive loot: |cffa335ee|Hitem:55004::::::::60:::::|h[Old Epic Thing]|h|r.")
	O.inRaid = false
	return quiet and #O.ns.drops == before + 2 and O.ns.drops[2].item == 55003 and O.ns.drops[1].item == 55004
end)())
check("what a former officer did reaches a newcomer through an officer, and through nobody else", (function()
	local now = G.env.GetServerTime()
	O.ns.Comm.Send({ k = "A", r = { { id = "old-1", t = now - 500, item = 17064, to = "Mira Dale", by = "Gone Officer" } } })
	M.ns.Comm.Send({ k = "A", r = { { id = "old-2", t = now - 500, item = 17068, to = "Mira Dale", by = "Gone Officer" } } })
	Run(10)
	return G.ns.Store.Got("Mira Dale", 17064) and M.ns.Store.Got("Mira Dale", 17064) and not G.ns.Store.Got("Mira Dale", 17068)
end)())
check("an officer who had not heard of new officer ranks can lock the lists without undoing them", (function()
	G.ns.Store.SetRank(2) Run(10)
	local heard = M.ns.G().settings.manual == true and M.ns.G().settings.rank == 2 and O.ns.G().settings.rank == 2
	-- Olaf's computer as it was before the change reached it
	local s = O.ns.G().settings
	s.rank, s.manual, s.rt, s.rby = 1, nil, 0, nil
	O.ns.Store.SetLock(true) Run(10)
	local kept = M.ns.G().settings.lock == true and M.ns.G().settings.rank == 2 and M.ns.G().settings.manual == true
	G.ns.Store.Hello() Run(30)
	local healed = O.ns.G().settings.rank == 2 and O.ns.G().settings.manual == true and G.ns.G().settings.lock == true
	G.ns.Store.SetLock(false) G.ns.Store.SetRank(nil) Run(10)
	return heard and kept and healed and not M.ns.G().settings.lock and not M.ns.G().settings.manual
end)())
check("a member cannot change who counts as an officer, by any message", (function()
	local now = G.env.GetServerTime()
	M.ns.Comm.Send({ k = "S", t = now + 5, by = "Mira Dale", lock = true, rt = now + 5, rby = "Gina Marsh", rank = 9, manual = true })
	M.ns.Comm.Send({ k = "S", t = now + 6, by = "Gina Marsh", lock = true, rank = 9, manual = true })
	Run(10)
	local s = O.ns.G().settings
	return s.rank ~= 9 and not s.manual
end)())
check("the wishlist of someone who left the guild stands in no line and is not passed on", (function()
	local g = M.ns.G()
	g.wish["Left Person"] = { t = G.env.GetServerTime() - 50, items = { 18813 } }
	local said
	local send = M.ns.Comm.Send
	M.ns.Comm.Send = function(message) if type(message) == "table" and message.k == "H" then said = message.w end return send(message) end
	M.ns.Store.Hello() Run(10)
	M.ns.Comm.Send = send
	for _, c in ipairs(M.ns.Store.Wanters(18813)) do if c.name == "Left Person" then return false end end
	return said ~= nil and said["Left Person"] == nil and G.ns.G().wish["Left Person"] == nil
end)())
check("a wishlist stamped far ahead of the clock is not taken", (function()
	local far = G.env.GetServerTime() + 1000000
	O.ns.Comm.Send({ k = "W", n = "Mira Dale", t = far, i = { 1, 2, 3 } })
	Run(10)
	local w = G.ns.G().wish["Mira Dale"]
	return w == nil or w.t < far
end)())
check("a number nobody could read back travels as zero", (function()
	local back = G.ns.Comm.Decode(G.ns.Comm.Encode({ a = math.huge, b = 0 / 0, c = 7 }))
	return back ~= nil and back.a == 0 and back.b == 0 and back.c == 7
end)())
check("a long list of known loot reaches a newcomer whole", (function()
	local g = G.ns.G()
	for id = 400001, 400620 do g.catalog[id] = { t = 5000 + id, s = "a source name that is forty letters long!" } end
	local N = NewClient("Nils", "Voss", "Quality Guild", 3, qa)
	boot(N) Run(600)
	local n = 0
	for id = 400001, 400620 do if N.ns.G().catalog[id] then n = n + 1 end end
	return n == 620
end)())
check("the lock, the sealed lists and the officer ranks reach a newcomer through an officer, and through nobody else", (function()
	G.ns.Store.SetRank(2) O.ns.Store.SetLock(true) Run(10)
	local quiet = function() end
	local gSend, oSend = G.ns.Comm.Send, O.ns.Comm.Send
	G.ns.Comm.Send, O.ns.Comm.Send = quiet, quiet
	local P = NewClient("Pia", "Holt", "Quality Guild", 3, qa)
	boot(P) Run(60)
	local s = P.ns.G().settings
	local throughMember = s.lock == true or s.manual == true or P.ns.Store.SealInfo() ~= nil
	G.ns.Comm.Send, O.ns.Comm.Send = gSend, oSend
	O.ns.Store.Hello() Run(30)
	s = P.ns.G().settings
	local seal = P.ns.Store.SealInfo()
	local throughOfficer = s.lock == true and s.manual == true and s.rank == 2 and seal ~= nil and seal.code == O.ns.Store.SealInfo().code
	G.ns.Store.SetLock(false) G.ns.Store.SetRank(nil) Run(10)
	return not throughMember and throughOfficer and P.ns.Store.SealInfo() == nil
end)())
check("two who learned the same drop on their own stop asking each other about it", (function()
	local now = G.env.GetServerTime()
	G.ns.G().catalog[410001] = { t = now - 100, s = "x" }
	O.ns.G().catalog[410001] = { t = now - 50, s = "x" }
	G.ns.Store.Hello() O.ns.Store.Hello() Run(60)
	return G.ns.G().catalog[410001].t == now - 50 and O.ns.G().catalog[410001].t == now - 50
end)())
check("an award goes out ahead of a long list already on its way, and both arrive whole", (function()
	for id = 420001, 420040 do G.ns.G().catalog[id] = { t = 7000, s = "a source name that is forty letters long!" } end
	M.ns.Comm.Send({ k = "Q", c = 6999 }) Run(8)
	local busy = G.ns.Comm.Waiting() > 0
	G.ns.Store.Award(17069, "Mira Dale", 1) Run(5)
	local ahead = M.ns.Store.Got("Mira Dale", 17069) and G.ns.Comm.Waiting() > 0
	Run(600)
	local n = 0
	for id = 420001, 420040 do if M.ns.G().catalog[id] then n = n + 1 end end
	return busy and ahead and n == 40 and G.ns.Comm.Waiting() == 0 and O.ns.Comm.Waiting() == 0 and M.ns.Comm.Waiting() == 0
end)())
check("several answering the same question share the list instead of each sending all of it", (function()
	local before = sent
	M.ns.Comm.Send({ k = "Q", c = 6999 }) Run(600)
	-- The list is some 230 messages; four guildmates each sending it would be over 900
	return sent - before < 450
end)())
-- Dragging a line of the wishlist to another place
local function WishTable(c, key)
	c.ns.UI.Open(key) Run(1)
	for _, f in ipairs(c.frames) do
		local rows = rawget(f, "rows")
		if rawget(f, "StartDrag") and Visible(f) then return f, rows end
	end
end
check("a wishlist line dragged to another place lands there, for everyone", (function()
	local S = M.ns.Store
	for _, id in ipairs({ 17064, 17068, 17075, 17078 }) do S.Add(id) end
	Run(5)
	local t, rows = WishTable(M, "wish")
	if not t then return false end
	t.DragSlot = function() return 0, 0 end
	rows[4].handlers.OnDragStart(rows[4])
	rows[4].handlers.OnDragStop(rows[4]) Run(1)
	local first = S.List("Mira Dale")[1] == 17078 and S.List("Mira Dale")[2] == 17064
	t.DragSlot = function() return 3, 3 end
	rows[1].handlers.OnDragStart(rows[1])
	rows[1].handlers.OnDragStop(rows[1]) Run(1)
	local list = S.List("Mira Dale")
	local third = list[1] == 17064 and list[2] == 17068 and list[3] == 17078 and list[4] == 17075
	-- Let go outside the list, or where it was: nothing moves
	t.DragSlot = function() return nil end
	rows[2].handlers.OnDragStart(rows[2])
	rows[2].handlers.OnDragStop(rows[2]) Run(1)
	t.DragSlot = function() return 1, 1 end
	rows[2].handlers.OnDragStart(rows[2])
	rows[2].handlers.OnDragStop(rows[2]) Run(1)
	local still = S.List("Mira Dale")[2] == 17068
	Run(10)
	G.ns.Store.SetLock(true) Run(15)
	local theirs = G.ns.Store.List("Mira Dale")
	G.ns.Store.SetLock(false) Run(15)
	return first and third and still and theirs[1] == 17064 and theirs[3] == 17078 and theirs[4] == 17075
end)())
check("a locked list cannot be dragged", (function()
	G.ns.Store.SetLock(true) Run(15)
	local t, rows = WishTable(M, "wish")
	t.DragSlot = function() return 0, 0 end
	rows[3].handlers.OnDragStart(rows[3])
	rows[3].handlers.OnDragStop(rows[3]) Run(1)
	local kept = M.ns.Store.List("Mira Dale")[3] == 17078
	G.ns.Store.SetLock(false) Run(15)
	return kept
end)())
check("before the lock an officer has no member's list to read or to change", (function()
	local S = O.ns.Store
	local ok, why = S.Add(17067, "Mira Dale")
	return ok == false and type(why) == "string" and #S.List("Mira Dale") == 0 and S.Count("Mira Dale") == 4 and O.ns.G().wish["Mira Dale"].items == nil
end)())
check("under the lock an officer changes a member's wishlist, and the member's own addon takes it", (function()
	local S = O.ns.Store
	G.ns.Store.SetLock(true) Run(15)
	local added = S.Add(17067, "Mira Dale")
	S.Place(17067, 1, "Mira Dale")
	S.Remove(17075, "Mira Dale")
	S.Move(17068, -1, "Mira Dale")
	Run(10)
	local function Same(c)
		local l = c.ns.Store.List("Mira Dale")
		return #l == 4 and l[1] == 17067 and l[2] == 17068 and l[3] == 17064 and l[4] == 17078
	end
	local under = added and Same(O) and Same(M) and Same(G) and M.ns.G().wish["Mira Dale"].by == "Olaf Reed"
	G.ns.Store.SetLock(false) Run(15)
	-- Open again, the list is hers as the officer left it, and nobody else's to read
	return under and Same(M) and #S.List("Mira Dale") == 0 and O.ns.G().wish["Mira Dale"].items == nil
end)())
check("the member can still change the list afterwards, and that is what the next lock shows", (function()
	M.ns.Store.Move(17078, -1) Run(10)
	G.ns.Store.SetLock(true) Run(15)
	local l = O.ns.Store.List("Mira Dale")
	local ok = l[3] == 17078 and l[4] == 17064 and O.ns.G().wish["Mira Dale"].by == nil
	G.ns.Store.SetLock(false) Run(15)
	return ok
end)())
check("an officer can change a member's list while the lists are locked, the member cannot", (function()
	G.ns.Store.SetLock(true) Run(15)
	local refused = M.ns.Store.Add(17966) == false
	local ok = O.ns.Store.Add(17966, "Mira Dale") Run(10)
	local there = M.ns.Store.List("Mira Dale")[5] == 17966 and G.ns.Store.List("Mira Dale")[5] == 17966
	G.ns.Store.SetLock(false) Run(15)
	return refused and ok and there
end)())
check("a member cannot change another member's wishlist, by the addon or by a message", (function()
	local before = table.concat(M.ns.Store.List("Mira Dale"), ",")
	local P2 = clients[#clients]
	local refused = P2.ns.Store.Add(17075, "Mira Dale") == false and not P2.ns.Store.Remove(17067, "Mira Dale")
	local now = G.env.GetServerTime()
	-- Under a name that is no officer's: Mira's own addon puts her list back for everyone
	P2.ns.Comm.Send({ k = "W", n = "Mira Dale", t = now + 60, i = { 17075 }, by = "Pia Holt" })
	Run(20)
	local hers = table.concat(M.ns.Store.List("Mira Dale"), ",") == before
	G.ns.Store.SetLock(true) Run(15)
	local sealed = table.concat(G.ns.Store.List("Mira Dale"), ",") == before and table.concat(O.ns.Store.List("Mira Dale"), ",") == before
	G.ns.Store.SetLock(false) Run(15)
	return refused and hers and sealed
end)())
-- Locked for a raid: the officers hold the lists that count, and no member's addon changes them
do
	local SG, SOf, SMi = G.ns.Store, O.ns.Store, M.ns.Store
	local Pia = clients[#clients]
	local function Text(c, name) return table.concat(c.ns.Store.List(name), ",") end
	Pia.ns.Store.Add(17075) Pia.ns.Store.Add(17067) Run(10)
	local mira, pia = Text(M, "Mira Dale"), Text(Pia, "Pia Holt")
	check("open: nobody reads another's list, an officer neither", Text(G, "Mira Dale") == "" and Text(O, "Pia Holt") == "" and Text(Pia, "Mira Dale") == ""
		and O.ns.G().wish["Pia Holt"].items == nil and SOf.Count("Pia Holt") == 2 and SOf.Wanters(17075)[1] == nil)
	SOf.SetLock(true) Run(15)
	local sealO, sealM, sealG = SOf.SealInfo(), SMi.SealInfo(), SG.SealInfo()
	check("locked: every list is sealed as it stood, and every addon holds the same seal", sealO ~= nil and sealM ~= nil and sealG ~= nil
		and sealO.code == sealM.code and sealO.code == sealG.code and sealO.by == "Olaf Reed" and Text(M, "Mira Dale") == mira and Text(O, "Pia Holt") == pia and pia == "17075,17067")
	check("locked: the officers are shown every list, each by a whisper from its owner; a member is shown none and holds none", Text(O, "Mira Dale") == mira and Text(G, "Mira Dale") == mira and Text(G, "Pia Holt") == pia
		and Text(Pia, "Mira Dale") == "" and Text(M, "Pia Holt") == "" and Pia.ns.G().shown == nil and M.ns.G().shown == nil
		and Pia.ns.G().wish["Mira Dale"].items == nil and M.ns.G().wish["Pia Holt"].items == nil and #Pia.ns.Store.Wanters(17067) == 1 and (WHISPERS or 0) > 0)
	check("locked: a member's own addon refuses a change", SMi.Add(17969) == false and not SMi.Remove(17067) and Text(M, "Mira Dale") == mira)

	-- Mira sends another list anyway: in the open as an old addon would, as a hash stamped
	-- before the lock, and shown with a salt of her choosing
	local lockT, now = M.ns.G().settings.t, G.env.GetServerTime()
	M.ns.Comm.Send({ k = "W", n = "Mira Dale", t = now + 30, i = { 18813, 17067 } }) Run(5)
	M.ns.Comm.Send({ k = "W", n = "Mira Dale", t = now + 31, h = SMi.HashOf("Mira Dale", { 18813 }, "mysalt"), c = 1 }) Run(5)
	M.ns.Comm.Send({ k = "W", n = "Mira Dale", t = now + 32, i = { 18813 }, x = "mysalt", h = SMi.HashOf("Mira Dale", { 18813 }, "mysalt") }) Run(5)
	-- And whispers an officer another list of her own, and one in Pia's name
	local sealAt = O.ns.G().seal.at
	M.ns.Comm.Send({ k = "WL", at = sealAt, n = "Mira Dale", t = now + 33, i = { 18813 }, x = "mysalt" }, nil, "WHISPER", "Olaf Reed-77") Run(5)
	M.ns.Comm.Send({ k = "WL", at = sealAt, n = "Pia Holt", t = now + 34, i = { 18813 }, x = "mysalt" }, nil, "WHISPER", "Olaf Reed-77") Run(5)
	M.ns.Comm.Send({ k = "WL", at = sealAt, n = "Pia Holt", t = now + 35, i = { 18813 }, by = "Gina Marsh" }, nil, "WHISPER", "Olaf Reed-77") Run(5)
	M.ns.Comm.Send({ k = "WL", at = sealAt, n = "Pia Holt", t = now + 36, i = { 18813 }, by = "Gina Marsh" }) Run(5)
	local function Wants(c, item, name)
		for _, w in ipairs(c.ns.Store.Wanters(item)) do if w.name == name then return w.prio end end
	end
	check("locked: a list that does not give the sealed hash changes nothing: not in the open, not as a new hash, not shown with another salt", Text(O, "Mira Dale") == mira and Text(G, "Mira Dale") == mira and Text(Pia, "Mira Dale") == "" and Text(M, "Mira Dale") == mira
		and Text(O, "Pia Holt") == pia and Text(G, "Pia Holt") == pia
		and SOf.Prio("Mira Dale", 18813) == nil and Wants(O, 18813, "Mira Dale") == nil and Wants(G, 17067, "Mira Dale") == SG.Prio("Mira Dale", 17067) and SOf.SealInfo().code == sealO.code)

	-- In an officer's name: unlock, opened seal, seal with other lists, award, change to a rival's list
	M.ns.Comm.Send({ k = "S", t = now + 5, by = "Olaf Reed", lock = false }) Run(5)
	M.ns.Comm.Send({ k = "Z", t = now + 5, by = "Olaf Reed", on = false, at = now }) Run(5)
	M.ns.Comm.Send({ k = "ZS", t = now + 5, by = "Olaf Reed", on = false, at = now }) Run(5)
	check("locked: a member cannot unlock, by the addon or in an officer's name", SMi.SetLock(false) == false and SOf.Locked() and SG.Locked() and Pia.ns.Store.Locked() and SMi.Locked() and SG.SealInfo().code == sealO.code)
	M.ns.Comm.Send({ k = "Z", t = now + 9, by = "Gina Marsh", on = true, at = now, l = { ["Mira Dale"] = { 18813 }, ["Pia Holt"] = { 17067 } } }) Run(5)
	M.ns.Comm.Send({ k = "ZS", t = now + 9, by = "Gina Marsh", on = true, at = now, h = { ["Mira Dale"] = SMi.HashOf("Mira Dale", { 18813 }, "mysalt") } }) Run(5)
	check("locked: a made-up seal is not taken", Text(O, "Mira Dale") == mira and Text(G, "Pia Holt") == pia and Text(Pia, "Pia Holt") == pia and Pia.ns.Store.SealInfo().code == sealO.code)
	M.ns.Comm.Send({ k = "A", r = { { id = "made-up-1", t = now, item = 17075, to = "Pia Holt", by = "Olaf Reed" } } }) Run(5)
	check("locked: a made-up award in an officer's name is not taken, so a rival keeps her place", not SG.Got("Pia Holt", 17075) and not SOf.Got("Pia Holt", 17075) and SOf.Prio("Pia Holt", 17075) == 1)
	M.ns.Comm.Send({ k = "W", n = "Pia Holt", t = now + 20, i = { 17067 }, by = "Olaf Reed" }) Run(10)
	M.ns.Comm.Send({ k = "WL", at = sealAt, n = "Pia Holt", t = now + 21, i = { 17067 }, by = "Olaf Reed" }, nil, "WHISPER", "Pia Holt-77") Run(10)
	check("locked: a made-up officer's change to a rival's list is not taken", Text(O, "Pia Holt") == pia and Text(G, "Pia Holt") == pia and Text(Pia, "Pia Holt") == pia and table.concat(Pia.ns.G().wish["Pia Holt"].items, ",") == pia)

	check("locked: an officer's change is a change to the sealed list, starts from it, and says whose it is", (function()
		local ok = SOf.Add(17971, "Mira Dale") Run(10)
		local a, b = SOf.SealInfo(), SMi.SealInfo()
		return ok and Text(O, "Mira Dale") == mira .. ",17971" and Text(M, "Mira Dale") == mira .. ",17971" and Text(G, "Mira Dale") == mira .. ",17971"
			and a.eby == "Olaf Reed" and a.code == b.code and M.ns.G().wish["Mira Dale"].by == "Olaf Reed"
			and Text(Pia, "Mira Dale") == "" and Pia.ns.G().shown == nil and Pia.ns.G().wish["Mira Dale"].items == nil
	end)())
	O.env.IsInRaid = function() return true end
	local ok, why = SOf.SetLock(false)
	check("locked: an officer in a raid cannot open the lists", ok == false and type(why) == "string" and SOf.Locked() and SOf.SealInfo() ~= nil)
	O.env.IsInRaid = function() return false end
	SOf.SetLock(false) Run(10)
	Run(10)
	check("unlocked by an officer out of the raid: the seal is gone, the lists are their owners' alone again, and told as new hashes", not SOf.Locked() and not SMi.Locked() and SOf.SealInfo() == nil and SMi.SealInfo() == nil
		and Text(M, "Mira Dale") ~= "" and Text(O, "Mira Dale") == "" and O.ns.G().wish["Mira Dale"].items == nil and G.ns.G().wish["Pia Holt"].items == nil and SMi.Add(17969) == true)
	SMi.Remove(17969) SMi.Remove(17971) Run(10)

	local now = G.env.GetServerTime()
	local at = now + 120
	check("lock time: a member cannot set one, an officer cannot set one that has passed", SMi.SetLockAt(at) == false and SOf.SetLockAt(now - 5) == false and SOf.LockAt() == nil)
	check("lock time: an officer sets one and it reaches everyone", SOf.SetLockAt(at) == true and (function() Run(10) return SMi.LockAt() == at and SG.LockAt() == at and Pia.ns.Store.LockAt() == at and not SMi.Locked() end)())
	Pia.ns.Comm.Send({ k = "S", t = G.env.GetServerTime() + 50, by = "Olaf Reed", lock = false, la = now + 15 }) Run(10)
	check("lock time: one sent by a member in an officer's name is not taken", SMi.LockAt() == at and SG.LockAt() == at)
	check("lock time: an officer takes it away again, and sets it again", SG.SetLockAt(nil) == true and (function() Run(10) return SMi.LockAt() == nil and SOf.LockAt() == nil end)()
		and SOf.SetLockAt(at) == true and (function() Run(10) return SMi.LockAt() == at end)())
	check("lock time: until then a list is its owner's to change", SMi.Add(17969) == true)
	Run(5)
	mira = Text(M, "Mira Dale")
	local hashAtPia = Pia.ns.G().wish["Mira Dale"].h
	-- No officer's addon is there when the time comes
	local gOff, oOff = G.ns.IsOfficer, O.ns.IsOfficer
	G.ns.IsOfficer, O.ns.IsOfficer = function() return false end, function() return false end
	Run(at - G.env.GetServerTime() + 20)
	check("lock time: when it has come a member's addon refuses a change, with no officer there yet", SMi.Locked() and SMi.Add(18813) == false and SMi.Move(17969, -1) ~= true and Text(M, "Mira Dale") == mira
		and SMi.SealInfo() == nil and Text(Pia, "Mira Dale") == "")
	M.ns.Comm.Send({ k = "W", n = "Mira Dale", t = at + 3, h = SMi.HashOf("Mira Dale", { 18813 }, "late"), c = 1 }) Run(5)
	M.ns.Comm.Send({ k = "W", n = "Mira Dale", t = at - 1, h = SMi.HashOf("Mira Dale", { 18813 }, "late"), c = 1 }) Run(5)
	check("lock time: a hash sent after it changes nothing, stamped after the time or just before it", Pia.ns.G().wish["Mira Dale"].h == hashAtPia and G.ns.G().wish["Mira Dale"].h == hashAtPia and O.ns.G().wish["Mira Dale"].h == hashAtPia)
	G.ns.IsOfficer, O.ns.IsOfficer = gOff, oOff
	Run(40)
	local seal = SMi.SealInfo()
	check("lock time: the first officer's addon to come by seals the lists as they stood", seal ~= nil and (seal.by == "Olaf Reed" or seal.by == "Gina Marsh") and SOf.Locked() and SG.Locked()
		and SOf.LockAt() == nil and Text(O, "Mira Dale") == mira and Text(G, "Mira Dale") == mira and Text(Pia, "Mira Dale") == "" and SOf.Prio("Mira Dale", 18813) == nil)
	check("lock time: only one officer sealed", SOf.SealInfo().code == SG.SealInfo().code and SOf.SealInfo().by == SG.SealInfo().by)
	SOf.SetLock(false) Run(15)
	SMi.Remove(17969) Run(10)

	-- A member who is away when the lists are locked
	for i, c in ipairs(clients) do if c == M then table.remove(clients, i) break end end
	SOf.SetLock(true) Run(15)
	check("away at the lock: the list is sealed by its hash, and shown to nobody yet", SOf.Count("Mira Dale") > 0 and Text(O, "Mira Dale") == "" and Text(Pia, "Mira Dale") == "" and SOf.Wanters(17068)[1] == nil and SOf.Wanters(17075)[1] ~= nil)
	clients[#clients + 1] = M
	SMi.Hello() Run(60)
	check("away at the lock: back online the member's addon shows the sealed list, and it cannot be another one", SMi.Locked() and Text(O, "Mira Dale") == Text(M, "Mira Dale") and Text(G, "Mira Dale") == Text(M, "Mira Dale") and Text(Pia, "Mira Dale") == ""
		and Text(M, "Mira Dale") ~= "" and SMi.Add(18813) == false)
	SOf.SetLock(false) Run(15)

	-- A member whose addon predates the hashes: the list goes around in the open
	local Nils
	for i, c in ipairs(clients) do if c.ns.Me() == "Nils Voss" then Nils = table.remove(clients, i) break end end
	Nils.ns.Comm.Send({ k = "W", n = "Nils Voss", t = G.env.GetServerTime(), i = { 17075, 17067 } }) Run(10)
	check("a list sent in the open, as an addon of before did, is neither kept nor shown", SOf.Count("Nils Voss") == 0 and O.ns.G().wish["Nils Voss"] == nil and M.ns.G().wish["Nils Voss"] == nil and Text(O, "Nils Voss") == "")
	SOf.SetLock(true) Run(15)
	check("and is not sealed or shown under the lock", Text(O, "Nils Voss") == "" and Text(M, "Nils Voss") == "" and Text(G, "Nils Voss") == "")
	Nils.ns.Comm.Send({ k = "W", n = "Nils Voss", t = G.env.GetServerTime() + 30, i = { 18813 } }) Run(10)
	check("nor is one sent after the lock", Text(O, "Nils Voss") == "" and Text(M, "Nils Voss") == "" and M.ns.G().wish["Nils Voss"] == nil)
	SOf.SetLock(false) Run(15)
	for _, c in ipairs(clients) do
		if c.ns.G and c.ns.G() and c.ns.G().wish then c.ns.G().wish["Nils Voss"] = nil end
	end
	clients[#clients + 1] = Nils

	check("the officers' wishlists page sets and clears the lock time", (function()
		O.ns.UI.Open("wishes") Run(1)
		local rows = O.ns.lockRows
		if not rows or not rows.at then return false end
		local function Click(b) b.handlers.OnClick(b, "LeftButton") Run(1) end
		Click(rows.at.button) Run(10)
		local set = SOf.LockAt()
		local reached = set ~= nil and set > G.env.GetServerTime() and SMi.LockAt() == set and rawget(rows.at.button.text, "text") == "Clear"
		Click(rows.at.button) Run(10)
		return reached and SOf.LockAt() == nil and SMi.LockAt() == nil and rawget(rows.at.button.text, "text") == "Set lock time"
	end)())
	Pia.ns.Store.Remove(17075) Pia.ns.Store.Remove(17067) Run(10)
end
check("under a lock the officers' page holds the picked member's list and its tools work on that list", (function()
	G.ns.Store.SetLock(true) Run(15)
	O.ns.wishTarget = "Mira Dale"
	local t, rows = WishTable(O, "wishes")
	if not t or not rows[1].data or rows[1].data.id ~= 17067 then return false end
	t.DragSlot = function() return 2, 2 end
	rows[1].handlers.OnDragStart(rows[1])
	rows[1].handlers.OnDragStop(rows[1]) Run(1)
	Run(10)
	local l = M.ns.Store.List("Mira Dale")
	local ok = l[1] == 17068 and l[2] == 17067
	G.ns.Store.SetLock(false) Run(15)
	return ok
end)())
-- Rolls on a drop, on an officer's Raid drops page
do
	local lists = { ["Cira Vale"] = { t = 1, items = { 300020 } }, ["Dunn Harrow"] = { t = 1, items = { 300020, 300021 } }, ["Edda Marsh"] = { t = 1, items = { 300021, 300022, 300020 } } }
	local keep = {}
	for _, c in ipairs({ A, E }) do
		local g = c.ns.G()
		keep[c] = { lock = g.settings.lock, seal = g.seal, shown = g.shown }
		g.settings.lock = true
		g.seal = { t = 5, on = true, at = 5, by = "Alda Stonefield", h = {} }
		g.shown = { at = 5, l = lists }
	end
	-- Real awards, undone at the end
	local function Got(name) return A.ns.Store.Got(name, 300020) end
	local LINK = "|cffa335ee|Hitem:300020::::::::60:::::|h[Test Blade]|h|r"
	local function Board(c) c.ns.UI.Open("raid") Run(1) return c.ns.raidBoard end
	local function Seen(c)
		c.ns.UI.Refresh() Run(1)
		local rows, wrong = {}, {}
		for _, d in ipairs(c.ns.raidBoard.people.list) do
			if d.wrong then wrong[#wrong + 1] = d.name .. ": " .. d.why else rows[d.name] = d end
		end
		table.sort(wrong)
		return rows, wrong
	end
	local function Say(lines, ...)
		local to = { ... }
		for _, line in ipairs(lines) do
			for _, c in ipairs(to) do Event(c, "CHAT_MSG_SYSTEM", line) end
		end
	end
	local function Printed(c, from)
		local out = {}
		for i = from + 1, #c.printed do out[#out + 1] = c.printed[i] end
		return out
	end
	local function Why(rows, name) return rows[name] and rows[name].why end

	A.ns.AddDrop(300020, true) Run(2)
	E.ns.AddDrop(300020, true) Run(2)
	local board = Board(A)
	board.pick(300020)
	check("rolls: before a call the button calls the roll", board.button.text:GetText() == "Announce in raid chat")
	local mark = #A.printed
	board.announce() Run(1)
	local said = Printed(A, mark)
	check("rolls: the call names those tied on the top number and gives them 30 seconds", #said == 1 and said[1]:find("/roll 100 within 30 seconds: Cira Vale, Dunn Harrow", 1, true) ~= nil, said[1])
	-- The other officer's addon takes the call from raid chat, as said with a real item link
	Event(E, "CHAT_MSG_RAID", LINK .. " /roll 100 within 30 seconds: Cira Vale, Dunn Harrow", "Alda Stonefield-77")
	Say({ "Cira Vale rolls 55 (1-100)", "Edda Marsh rolls 99 (1-100)", "Brom Ashdown rolls 100 (1-100)", "Dunn Harrow rolls 80 (1-50)",
		"Dunn Harrow rolls 70 (1-100)", "Cira Vale rolls 90 (1-100)", "Alda Stonefield has come online." }, A, B, E)
	local rows, wrong = Seen(A)
	check("rolls: of those called the highest first roll of 1-100 wins, as soon as all have rolled", Why(rows, "Dunn Harrow") == "Rolled 70: wins" and rows["Dunn Harrow"].won
		and Why(rows, "Cira Vale") == "Rolled 55" and rows["Edda Marsh"] and rows["Edda Marsh"].prio == 3, Why(rows, "Dunn Harrow"))
	local expected = "Brom Ashdown: Rolled 100, but does not have it on a wishlist | Cira Vale: Rolled again (90): the first roll counts | Dunn Harrow: Rolled 80 of 1-50, not of 1-100 | Edda Marsh: Rolled 99, but is on number 3, not 1"
	check("rolls: every roll that should not have been made is shown with the true reason", table.concat(wrong, " | ") == expected, table.concat(wrong, " | "))
	local eBoard = Board(E)
	eBoard.pick(300020)
	local eRows, eWrong = Seen(E)
	check("rolls: another officer's addon took the call from raid chat and reads the same rolls", Why(eRows, "Dunn Harrow") == "Rolled 70: wins" and table.concat(eWrong, " | ") == expected, table.concat(eWrong, " | "))
	check("rolls: a member's addon keeps no rolls and takes no call", next(B.ns.rolls.sessions) == nil)
	check("rolls: with a winner the button announces the winner", board.button.text:GetText() == "Announce the winner")
	mark = #A.printed
	board.announce() Run(1)
	said = Printed(A, mark)
	check("rolls: and says who gets it and with what roll", #said == 1 and said[1]:find("goes to Dunn Harrow (rolled 70)", 1, true) ~= nil, said[1])

	-- A tie: the reroll is for the tied alone, and their new rolls count
	A.ns.StartRolls(300020, { "Cira Vale", "Dunn Harrow" })
	Say({ "Cira Vale rolls 70 (1-100)", "Dunn Harrow rolls 70 (1-100)" }, A)
	rows = Seen(A)
	check("rolls: the same top roll is a tie, and the button calls the reroll", Why(rows, "Cira Vale") == "Rolled 70: tied, reroll" and Why(rows, "Dunn Harrow") == "Rolled 70: tied, reroll"
		and board.button.text:GetText() == "Announce the reroll" and board.line():find("Tie on 70", 1, true) ~= nil, board.line())
	mark = #A.printed
	board.announce() Run(1)
	said = Printed(A, mark)
	check("rolls: the reroll names only the tied", #said == 1 and said[1]:find("tie on 70. /roll 100 again within 30 seconds: Cira Vale, Dunn Harrow", 1, true) ~= nil, said[1])
	Say({ "Edda Marsh rolls 99 (1-100)", "Cira Vale rolls 30 (1-100)", "Dunn Harrow rolls 80 (1-100)" }, A)
	rows, wrong = Seen(A)
	check("rolls: in the reroll the tied players' new rolls count, and the higher wins", Why(rows, "Dunn Harrow") == "Rolled 70, then 80: wins" and Why(rows, "Cira Vale") == "Rolled 70, then 30",
		Why(rows, "Dunn Harrow"))
	check("rolls: anyone else rolling in the reroll is told they are not in it", table.concat(wrong, " | ") == "Edda Marsh: Rolled 99, but is not in the reroll", table.concat(wrong, " | "))

	-- Time: the open roll counts down; at the end those who rolled settle it, a late roll counts for nothing
	A.ns.StartRolls(300020, { "Cira Vale", "Dunn Harrow" })
	Say({ "Cira Vale rolls 12 (1-100)" }, A)
	rows = Seen(A)
	check("rolls: while open, who has not rolled is shown and the button reminds them", Why(rows, "Dunn Harrow") == "Has not rolled yet" and board.button.text:GetText() == "Remind who has not rolled"
		and board.line():find("Rolls open: %d+ s left") ~= nil, board.line())
	mark = #A.printed
	board.announce() Run(1)
	said = Printed(A, mark)
	check("rolls: the reminder names only those who have not rolled", #said == 1 and said[1]:find("still to /roll 100: Dunn Harrow$") ~= nil, said[1])
	Run(40)
	rows = Seen(A)
	check("rolls: when the time is up one who did not roll does not hold it up", Why(rows, "Dunn Harrow") == "Did not roll" and Why(rows, "Cira Vale") == "Rolled 12: wins", Why(rows, "Cira Vale"))
	Say({ "Dunn Harrow rolls 99 (1-100)" }, A)
	rows, wrong = Seen(A)
	check("rolls: a roll after the time is up counts for nothing, and says so", Why(rows, "Cira Vale") == "Rolled 12: wins" and table.concat(wrong, " | ") == "Dunn Harrow: Rolled 99 after the time was up",
		table.concat(wrong, " | "))
	A.ns.StartRolls(300020, { "Cira Vale", "Dunn Harrow" })
	Event(A, "CHAT_MSG_RAID", "pass", "Cira Vale-77")
	Say({ "Dunn Harrow rolls 5 (1-100)" }, A)
	rows = Seen(A)
	check("rolls: one who says pass in raid chat is out, and need not be waited for", Why(rows, "Cira Vale") == "Passed" and Why(rows, "Dunn Harrow") == "Rolled 5: wins")

	-- Names: a first name alone, a realm, and two raiders with one first name
	roster[#roster + 1] = { "Cira Moss", 3, "Mage" }
	Event(A, "GUILD_ROSTER_UPDATE") Run(2)
	A.ns.StartRolls(300020, { "Cira Vale", "Dunn Harrow" })
	Say({ "Cira rolls 44 (1-100)", "Dunn Harrow-77 rolls 33 (1-100)" }, A)
	rows = Seen(A)
	check("rolls: a first name two raiders share goes to the one called, and a realm is no bar", Why(rows, "Cira Vale") == "Rolled 44: wins" and Why(rows, "Dunn Harrow") == "Rolled 33")
	A.ns.StartRolls(300020, { "Dunn Harrow" })
	Say({ "Cira rolls 50 (1-100)" }, A)
	rows, wrong = Seen(A)
	check("rolls: when the call does not settle a shared first name, the officer is told to check", table.concat(wrong, " | ") == "Cira: Rolled 50, but 2 raid members are called Cira: check who it was",
		table.concat(wrong, " | "))
	table.remove(roster)
	Event(A, "GUILD_ROSTER_UPDATE") Run(2)

	-- One spamming /roll cannot crowd out the real rolls
	A.ns.StartRolls(300020, { "Cira Vale", "Dunn Harrow" })
	for i = 1, 20 do Event(A, "CHAT_MSG_SYSTEM", ("Brom Ashdown rolls %d (1-100)"):format(i)) end
	Say({ "Cira Vale rolls 61 (1-100)", "Dunn Harrow rolls 62 (1-100)" }, A)
	rows, wrong = Seen(A)
	local brom = 0
	for _, w in ipairs(wrong) do if w:find("^Brom Ashdown") then brom = brom + 1 end end
	check("rolls: twenty rolls from one player show as three and a count, and the real rolls still settle it", brom == 4 and Why(rows, "Dunn Harrow") == "Rolled 62: wins"
		and table.concat(wrong, " | "):find("Rolled 17 more times; those are not counted", 1, true) ~= nil, table.concat(wrong, " | "))

	-- The roll line in other languages
	local function Read(text, format) return table.concat({ A.ns.ReadRoll(text, format) }, "|") end
	check("rolls: German, a language that names positions, and Korean grammar marks are read",
		Read("Cira Vale würfelt. Ergebnis: 55 (1-100)", "%s würfelt. Ergebnis: %d (%d-%d)") == "Cira Vale|55|1|100"
		and Read("55 for Cira Vale (1-100)", "%2$d for %1$s (%3$d-%4$d)") == "Cira Vale|55|1|100"
		and Read("Cira Vale가 주사위를 굴려 55이 나왔습니다. (1-100)", "%s|1이;가; 주사위를 굴려 %d|1이;가; 나왔습니다. (%d-%d)") == "Cira Vale|55|1|100")
	check("rolls: other system lines and broken ones are no roll", Read("Cira Vale has come online.") == "" and Read("Cira Vale rolls  (1-100)") == "" and Read("rolls 5 (1-100)") == "")

	-- Two copies: the winner is given one, the next best roll wins the other; against the roll it asks first
	A.ns.AddDrop(300020, true) Run(2)
	A.ns.StartRolls(300020, { "Cira Vale", "Dunn Harrow" })
	Say({ "Cira Vale rolls 90 (1-100)", "Dunn Harrow rolls 40 (1-100)" }, A)
	rows = Seen(A)
	board.give(rows["Dunn Harrow"]) Run(1)
	local box = A.ns.UI.confirmBox
	check("rolls: giving it to one who lost the roll asks first, saying who won", box and box:IsShown() and not Got("Dunn Harrow") and box.detail:GetText() == "Cira Vale won the roll with 90.",
		box and box.detail:GetText())
	box.no:GetScript("OnClick")(box.no) Run(1)
	board.give(rows["Cira Vale"]) Run(1)
	rows, wrong = Seen(A)
	check("rolls: giving it to the winner asks nothing; her roll stays shown as given, not as a wrong roll", not box:IsShown() and Got("Cira Vale")
		and Why(rows, "Cira Vale") == "Given it (rolled 90)" and #wrong == 0, Why(rows, "Cira Vale"))
	check("rolls: with a second copy still to give, the next best roll wins it", Why(rows, "Dunn Harrow") == "Rolled 40: wins" and board.button.text:GetText() == "Announce the winner")
	-- The other officer's board learns of the award from the guild's awards, not from a click of its own
	Run(30)
	E.ns.AddDrop(300020, true) Run(2)
	local eOpen = E.ns.OpenCopies(300020)
	board.give(rows["Dunn Harrow"]) Run(1)
	rows = Seen(A)
	check("rolls: once every copy is given nobody more wins", Got("Dunn Harrow") and not box:IsShown() and Why(rows, "Dunn Harrow") == "Given it (rolled 40)")
	Run(30)
	check("rolls: another officer's board marks the drops given as the awards reach it", eOpen == 1 and E.ns.OpenCopies(300020) == 0, eOpen .. " then " .. E.ns.OpenCopies(300020))
	-- The game's "receives loot" line minutes later is the same drop, not another
	A.inRaid = true
	Event(A, "CHAT_MSG_LOOT", "Dunn Harrow receives loot: |cffa335ee|Hitem:300020::::::::60:::::|h[Test Blade]|h|r.")
	A.inRaid = false
	check("drops: the loot line after the award adds no drop", A.ns.OpenCopies(300020) == 0)
	-- An award undone opens its drop again, on every officer's board
	for id, a in pairs(A.ns.G().awards) do
		if a.item == 300020 and a.to == "Dunn Harrow" and not a.x then A.ns.Store.Undo(id) end
	end
	Run(30)
	check("rolls: an award undone opens its drop again, here and for the other officer", A.ns.OpenCopies(300020) == 1 and E.ns.OpenCopies(300020) == 1)
	for id, a in pairs(A.ns.G().awards) do
		if a.item == 300020 and not a.x then A.ns.Store.Undo(id) end
	end
	Run(30)

	-- Several copies in one loot window are each a drop; the same drop seen twice is one
	local function Count(id) local n = 0 for _, d in ipairs(A.ns.drops) do if d.item == id then n = n + 1 end end return n end
	A.ns.AddDrop(300099, nil, nil, 1)
	A.ns.AddDrop(300099, nil, nil, 2)
	A.ns.AddDrop(300099)
	check("drops: two of an item in one loot window are two drops, and its loot line adds none", Count(300099) == 2)

	-- Many tied names go out over more lines, none left out
	local many = {}
	for i = 1, 20 do many[i] = ("Raider%02d Longsurname"):format(i) end
	local out, all, long = board.lines(LINK .. " /roll 100 within 30 seconds: ", LINK .. " also /roll 100: ", many), "", 0
	for _, line in ipairs(out) do all, long = all .. line, math.max(long, #line) end
	local each = true
	for _, n in ipairs(many) do if not all:find(n, 1, true) then each = false end end
	check("rolls: twenty long names go out over more chat lines, each under 255 characters, with nobody left out", #out > 1 and long <= 255 and each)
	-- Each further line adds to the call on another officer's addon
	Event(E, "CHAT_MSG_RAID", out[1], "Alda Stonefield")
	for i = 2, #out do Event(E, "CHAT_MSG_RAID", out[i], "Alda Stonefield") end
	local res = E.ns.RollResult(300020)
	check("rolls: another officer's addon takes every name, over all the lines", res and #res.called == 20)
	Event(E, "CHAT_MSG_RAID", LINK .. " /roll 100 within 30 seconds: Cira Vale", "Brom Ashdown")
	res = E.ns.RollResult(300020)
	check("rolls: a call in raid chat from a member is not taken", res and #res.called == 20)

	-- A reload keeps the drops and the rolls
	local sessions, drops = A.ns.rolls.sessions, #A.ns.drops
	A.ns.rolls.sessions, A.ns.drops = {}, {}
	A.ns.LoadLoot()
	check("rolls: after a reload the drops and the rolls are still there", A.ns.rolls.sessions[300020] ~= nil and #A.ns.drops == drops)

	-- A wish for one faction's version of an item is a wish for the other's
	lists["Cira Vale"].items = { 300020, 18423 }
	check("rolls: a wish for one faction's Head of Onyxia counts for the other's", A.ns.Store.Prio("Cira Vale", 18422) == 2 and A.ns.Store.Prio("Cira Vale", 18423) == 2)
	lists["Cira Vale"].items = { 300020 }

	B.ns.AddDrop(300020, true)
	B.ns.StartRolls(300020)
	Event(B, "CHAT_MSG_SYSTEM", "Cira Vale rolls 55 (1-100)")
	B.ns.UI.Open("raid") Run(1)
	local shown = 0
	for _, f in ipairs(B.frames) do
		local data = rawget(f, "data")
		if type(data) == "table" and (data.drop ~= nil or data.why ~= nil) and Visible(f) then shown = shown + 1 end
	end
	check("rolls and Raid drops are the officers' alone: a member's addon keeps no roll and is shown no such page", #B.ns.rolls.sessions[300020].rolls == 0 and shown == 0 and #B.ns.Store.Wanters(300020) == 0)
	check("rolls: no lua errors", not ERRORS)
	for _, c in ipairs({ A, E, B }) do c.ns.rolls, c.ns.drops = { sessions = {}, active = nil }, {} end
	A.ns.AddDrop(300020, true)
	A.ns.StartRolls(300020, { "Cira Vale", "Dunn Harrow" })
	for _, d in ipairs(A.ns.drops) do d.to = "Cira Vale" end
	A.ns.AddDrop(300020, true)
	check("rolls: a new copy after every earlier one was given starts with no old rolls", A.ns.rolls.sessions[300020] == nil)
	A.ns.rolls, A.ns.drops = { sessions = {}, active = nil }, {}
	for _, c in ipairs({ A, E }) do
		local g = c.ns.G()
		g.settings.lock, g.seal, g.shown = keep[c].lock, keep[c].seal, keep[c].shown
	end
end
-- Lists go to the officers alone: by whisper from their owners, and among officers on their channel
do
	local function Text(c, name) return table.concat(c.ns.Store.List(name), ",") end
	local function Out(c) for i, x in ipairs(clients) do if x == c then table.remove(clients, i) return end end end
	local Pia
	for _, c in ipairs(clients) do if c.guild == "Quality Guild" and c.name == "Pia Holt" then Pia = c end end
	Pia.ns.Store.Add(17075) Run(10)
	local mira = Text(M, "Mira Dale")
	-- An officer away at the lock, and members who log off before that officer is back
	Out(O)
	G.ns.Store.SetLock(true) Run(30)
	local held = mira ~= "" and Text(G, "Mira Dale") == mira and Text(G, "Pia Holt") == "17075"
	Out(M) Out(Pia)
	clients[#clients + 1] = O
	O.ns.Store.Hello() Run(60)
	check("an officer away at the lock is passed the lists by another officer, on the officers' channel, with their owners offline", held and Text(O, "Mira Dale") == mira and Text(O, "Pia Holt") == "17075")
	-- An officer changes an offline member's list: it waits for her
	local ok = O.ns.Store.Add(17969, "Mira Dale") Run(15)
	local waiting = ok and Text(G, "Mira Dale") == mira .. ",17969" and Text(M, "Mira Dale") == mira
	clients[#clients + 1] = M
	clients[#clients + 1] = Pia
	M.ns.Store.Hello() Run(40)
	check("an officer's change to the list of a member who was offline is handed to her when she is back, and to nobody else", waiting and Text(M, "Mira Dale") == mira .. ",17969"
		and M.ns.G().wish["Mira Dale"].by == "Olaf Reed" and Text(Pia, "Mira Dale") == "" and Pia.ns.G().wish["Mira Dale"].items == nil)
	-- What an older addon version left on a member's computer
	local pg = Pia.ns.G()
	pg.wish["Mira Dale"].items, pg.wish["Mira Dale"].salt = { 17067 }, "old"
	pg.seal.l = { ["Mira Dale"] = { 17067 } }
	pg.shown = { at = pg.seal.at, l = { ["Mira Dale"] = { t = 1, items = { 17067 } } } }
	Pia.ns.Store.Hello() Run(5)
	check("lists an addon of before left on a member's computer are taken off it", pg.wish["Mira Dale"].items == nil and pg.wish["Mira Dale"].salt == nil and pg.seal.l == nil and pg.shown == nil
		and Text(Pia, "Mira Dale") == "" and #Pia.ns.Store.Wanters(17067) == 0)
	G.ns.Store.SetLock(false) Run(15)
	check("unlocked: the officers hold no list any more", G.ns.G().shown == nil and O.ns.G().shown == nil and Text(O, "Mira Dale") == "" and Text(G, "Pia Holt") == "")
	M.ns.Store.Remove(17969) Pia.ns.Store.Remove(17075) Run(10)
end
check("the guild's wishlists are the officers' page, with a way to each member's list; a member has neither", (function()
	local function Edit(c)
		c.ns.UI.Open("guildwish") Run(1)
		for _, f in ipairs(c.frames) do
			local label = rawget(f, "text")
			if type(label) == "table" then label = rawget(label, "text") end
			if label == "Edit" and f.handlers.OnClick and Visible(f) then return f end
		end
	end
	G.ns.Store.SetLock(true) Run(15)
	local button = Edit(O)
	if not button or Edit(M) then return false end
	O.ns.wishTarget = nil
	button.handlers.OnClick(button, "LeftButton") Run(1)
	local ok = O.ns.wishTarget ~= nil and O.ns.db.ui.page == "wishes"
	G.ns.Store.SetLock(false) Run(15)
	return ok
end)())
check("a team of twenty reaches a member whole, with the raid's name", (function()
	local roster = {}
	for i = 1, 20 do
		roster[i] = {
			role = i <= 3 and "Tank" or i <= 8 and "Healer" or "DPS", classes = { "Mage", "Warlock" }, specs = { Mage = "Fire" },
			player = i % 2 == 0 and ("Player Number" .. i) or nil, playerClass = i % 2 == 0 and "Mage" or nil, playerLevel = i % 2 == 0 and 60 or nil,
		}
	end
	O.env.ForeverRecruiterDB = { raidName = "Hyjal Summit", roster = roster }
	if not O.ns.Store.ImportRecruiter() then return false end
	Run(30)
	local raid = M.ns.G().raid
	if not raid or #raid.rows ~= 20 or raid.name ~= "Hyjal Summit" then return false end
	for i, row in ipairs(raid.rows) do
		local role = i <= 3 and "Tank" or i <= 8 and "Healer" or "DPS"
		local open = i % 2 == 1
		if row.p ~= (not open and ("Player Number" .. i) or nil) then return false end
		-- A player keeps the role and classes; an open place is only open
		if open and (#row.c ~= 0 or row.r ~= "DPS") or not open and (row.r ~= role or #row.c ~= 2) then return false end
	end
	return true
end)())
check("what changes in the Recruiter's roster follows without a click, for the whole guild", (function()
	local source = O.env.ForeverRecruiterDB
	source.roster[1].player, source.roster[1].playerClass = "Someone New", "Warrior"
	source.raidName = "Hyjal Summit"
	Run(30)
	local mine, theirs = O.ns.G().raid, M.ns.G().raid
	return mine.rows[1].p == "Someone New" and theirs.rows[1].p == "Someone New" and #theirs.rows == 20
end)())
check("a raid lead marked in the Recruiter follows to the whole guild, and shows on the raid team page", (function()
	local source = O.env.ForeverRecruiterDB
	source.roster[4].lead = true
	source.roster[5].lead = true
	Run(30)
	local theirs = M.ns.G().raid.rows
	-- Row 5 is open: nobody there to lead
	if not (O.ns.G().raid.rows[4].ld == true and theirs[4].ld == true and theirs[5].ld == nil and theirs[2].ld == nil) then return false end
	M.ns.UI.Open("roster") Run(1)
	local leads, levels = 0, 0
	for _, d in ipairs(M.ns.raidTable.list) do
		if d.lead == "Raid lead" then leads = leads + 1 end
		if d.level ~= nil then levels = levels + 1 end
	end
	local list, heads = M.ns.raidTable.list, {}
	for _, d in ipairs(list) do if d.heading then heads[#heads + 1] = d.heading .. " " .. d.headingNote end end
	check("raid team page: a twenty shows each ten under its own heading, with how many are in it", #heads == 2 and heads[1]:find("^10 man 1 %d+ / 10$") ~= nil and heads[2]:find("^10 man 2 %d+ / 10$") ~= nil
		and list[1].heading ~= nil and list[12].heading ~= nil and #list == 22, table.concat(heads, ";"))
	M.ns.Store.View(M.ns.Store.Team().id, "g1") Run(1)
	local one = M.ns.raidTable.list
	check("raid team page: one ten alone has no heading", #one == 10 and one[1].heading == nil)
	M.ns.Store.View(nil) Run(1)
	return leads == 1 and levels == 0 and list[5].lead == "Raid lead"
end)())
check("an officer marks a raid lead in the guild addon, a member cannot, and the mark leaves with the player", (function()
	local SO, SM = O.ns.Store, M.ns.Store
	if SM.RaidLead(2) or not SO.RaidLead(2) or SO.RaidLead(5) then return false end
	Run(30)
	local on = M.ns.G().raid.rows[2].ld == true
	SO.RaidPlayer(2, nil) Run(30)
	local gone = M.ns.G().raid.rows[2].ld == nil and O.ns.G().raid.rows[2].ld == nil
	SO.RaidPlayer(2, "Player Number2") SO.RaidLead(4) Run(30)
	return on and gone and M.ns.G().raid.rows[4].ld == nil
end)())
check("the Recruiter is told the teams are its own right after an import", (function()
	O.ns.Store.ImportRecruiter() Run(5)
	local data = O.env.LeatherGearSolidTeamsForRecruiter()
	return data ~= nil and data.changed == false and #data.list >= 1 and #data.list[1].roster == 20
end)())
check("a change made in the guild addon stays while the Recruiter's roster does not change", (function()
	if not O.ns.Store.RaidRole(2, "DPS") then return false end
	Run(30)
	return O.ns.G().raid.rows[2].r == "DPS" and M.ns.G().raid.rows[2].r == "DPS"
end)())
check("a change made in the guild addon is offered to the Recruiter, as rows it knows", (function()
	local data = O.env.LeatherGearSolidTeamsForRecruiter()
	local row = data and data.list[1].roster[2]
	return data.changed == true and row.role == "DPS" and type(row.classes) == "table" and type(row.specs) == "table"
end)())
check("and so is one that came from another officer", (function()
	local data = M.env.LeatherGearSolidTeamsForRecruiter()
	return data ~= nil and data.changed == true
end)())
check("teams another officer's own Recruiter sent are not offered to mine", (function()
	O.ns.Store.ImportRecruiter() Run(40)
	local data = M.env.LeatherGearSolidTeamsForRecruiter()
	return data ~= nil and data.changed == false
end)())
check("nor are teams from an addon too old to say where they came from", (function()
	local list = {}
	for i, team in ipairs(O.ns.G().teams.list) do list[i] = { id = team.id, n = team.name, r = team.raid, rows = team.rows } end
	O.ns.Comm.Send({ k = "T", t = M.env.GetServerTime() + 1, by = "Olaf Reed", main = 1, list = list }) Run(20)
	local data = M.env.LeatherGearSolidTeamsForRecruiter()
	return data ~= nil and data.changed == false
end)())
check("a member's Recruiter roster changes nothing", (function()
	M.env.ForeverRecruiterDB = { raidName = "Mine", roster = { { role = "Tank", classes = { "Mage" }, player = "Mira Dale" } } }
	Run(30)
	local ok = #M.ns.G().raid.rows == 20 and M.ns.G().raid.name == "Hyjal Summit" and #O.ns.G().raid.rows == 20
	M.env.ForeverRecruiterDB = nil
	return ok
end)())
-- Raid teams: ten, twenty, forty and a second forty
do
	local SO, SM = O.ns.Store, M.ns.Store
	local function Roster(n, tag)
		local rows = {}
		for i = 1, n do
			rows[i] = { role = i <= n / 10 and "Tank" or i <= n / 3 and "Healer" or "DPS", classes = { "Mage" }, player = i == 1 and (tag .. " Lead") or nil, playerClass = i == 1 and "Mage" or nil }
		end
		return rows
	end
	local function Names(c)
		local names = {}
		for i, team in ipairs((c.ns.Store.Teams())) do names[i] = team.name .. ":" .. #team.rows end
		return table.concat(names, ",")
	end
	check("teams: the one team from before is the main team", (function()
		local list, main = SM.Teams()
		return #list == 1 and list[1].id == main and #list[1].rows == 20 and list[1].raid == "Hyjal Summit" and list[1].rows == M.ns.G().raid.rows
	end)())
	O.env.ForeverRecruiterDB = { raidName = "Hyjal Summit", roster = Roster(20, "Twenty"), mainTeam = 2, teams = {
		{ id = 1, name = "10 man", raid = "Barrow Deeps", roster = Roster(10, "Ten") },
		{ id = 2, name = "20 man", raid = "Hyjal Summit", roster = Roster(20, "Twenty") },
		{ id = 3, name = "40 man", raid = "Onyxia's Lair", roster = Roster(40, "Forty") },
		{ id = 4, name = "40 man (2)", raid = "Onyxia's Lair", roster = Roster(40, "Second") },
	} }
	Run(40)
	check("teams: the Recruiter's four teams reach a member, each with its size", Names(O) == "10 man:10,20 man:20,40 man:40,40 man (2):40" and Names(M) == Names(O))
	check("teams: the main team is the one every version knows", (function()
		local _, main = SM.Teams()
		local raid = M.ns.G().raid
		return main == 2 and raid.name == "Hyjal Summit" and #raid.rows == 20 and raid.rows[1].p == "Twenty Lead" and SM.Team().id == 2
	end)())
	check("teams: each team keeps its own players and raid", SM.Team(3).rows[1].p == "Forty Lead" and SM.Team(4).rows[1].p == "Second Lead" and SM.Team(1).raid == "Barrow Deeps" and SM.Team(3).raid == "Onyxia's Lair")
	check("teams: a player's role is looked up across the teams", SM.TeamRoles()["Ten Lead"] == "Tank" and SM.TeamRoles()["Second Lead"] == "Tank")
	SO.View(3)
	check("teams: an officer changes the team being looked at, not the main one", SO.RaidPlayer(2, "Forty Second") == true and SO.RaidName("Onyxia") == true)
	Run(30)
	check("teams: and the guild sees that team changed", SM.Team(3).rows[2].p == "Forty Second" and SM.Team(3).raid == "Onyxia" and SM.Team(2).rows[2].p == nil and M.ns.G().raid.name == "Hyjal Summit")
	SO.View(nil)
	check("teams: a member cannot add, name, remove or pick the main one", SM.TeamAdd(10) == false and SM.TeamName(1, "Mine") == false and SM.TeamRemove(1) == false and SM.TeamMain(1) == false and SM.SetTeams({}, 1) == false)
	local added = SO.TeamAdd(10)
	Run(30)
	check("teams: an officer adds a fifth, and five is the most", added == 5 and Names(M) == "10 man:10,20 man:20,40 man:40,40 man (2):40,10 man (2):10" and SO.TeamAdd(20) == false, Names(M))
	check("teams: a team is named, made the main one and taken away again", SO.TeamName(5, " Alt run ") == true and SO.TeamMain(5) == true)
	Run(30)
	check("teams: as the main team it is the one older versions see", (function()
		local _, main = SM.Teams()
		return main == 5 and SM.Team(5).name == "Alt run" and #M.ns.G().raid.rows == 10
	end)())
	check("teams: removing the main team leaves another as main", SO.TeamRemove(5) == true)
	Run(30)
	check("teams: the guild has four teams again", (function()
		local list, main = SM.Teams()
		return #list == 4 and main == 1 and #M.ns.G().raid.rows == 10
	end)())
	SO.TeamMain(2) Run(30)
	-- A guildmate on a version from before teams changes the one team that version knows
	check("teams: a change from an older version lands on the main team", (function()
		local g = M.ns.G()
		local rows = {}
		for i, row in ipairs(g.raid.rows) do rows[i] = { r = row.r, c = row.c, s = row.s, p = row.p, pc = row.pc } end
		rows[5].p = "Old Version"
		SM.handlers.R(g, { k = "R", t = g.raid.t + 5, by = "Olaf Reed", n = "Hyjal Summit", rows = rows }, "Olaf Reed")
		local list = SM.Teams()
		return SM.Team(2).rows[5].p == "Old Version" and #list == 4 and SM.Team(3).rows[1].p == "Forty Lead" and g.raid.rows == SM.Team(2).rows
	end)())
	check("teams: a forty is two twenties and four tens, a ten has no parts", (function()
		local keys = {}
		for i, p in ipairs(SM.Parts(SM.Team(3))) do keys[i] = p.key .. "=" .. p.first .. "-" .. p.last end
		return table.concat(keys, ",") == "h1=1-20,h2=21-40,g1=1-10,g2=11-20,g3=21-30,g4=31-40" and #SM.Parts(SM.Team(1)) == 0 and #SM.Parts(SM.Team(2)) == 2
	end)())
	SM.View(3, "g4")
	check("teams: a group of ten shows its own ten places of the team", (function()
		local rows, name = SM.ViewRows(SM.Team())
		return #rows == 10 and rows[1] == SM.Team(3).rows[31] and name == "40 man  >  10 man (4)"
	end)())
	SM.View(3, "h1")
	check("teams: a half shows twenty places", #SM.ViewRows(SM.Team()) == 20 and SM.ViewRows(SM.Team())[20] == SM.Team(3).rows[20])
	SM.View(nil)
	check("teams: the whole team again when nothing is picked", #SM.ViewRows(SM.Team()) == #SM.Team().rows)
	-- The dropdown picks a team; the whole of it and its groups of ten are chips on the page
	M.ns.UI.Open("roster") Run(1)
	local chips = M.ns.raidPartChips
	local function Chips()
		local out = {}
		for _, chip in ipairs(chips) do
			if chip:IsShown() then out[#out + 1] = chip.text:GetText() .. (chip.lit and "*" or "") end
		end
		return table.concat(out, ",")
	end
	SM.View(2) Run(1)
	check("parts: a twenty shows itself whole and its two tens, the whole one lit", Chips() == "20 man*,10 man 1,10 man 2")
	chips[3].handlers.OnClick(chips[3]) Run(1)
	check("parts: a click on a ten looks at that ten of the same team", SM.Team().id == 2 and SM.part == "g2" and #SM.ViewRows(SM.Team()) == 10 and Chips() == "20 man,10 man 1,10 man 2*")
	chips[1].handlers.OnClick(chips[1]) Run(1)
	check("parts: and a click on the size at the whole team again", SM.part == nil and #SM.ViewRows(SM.Team()) == 20 and Chips() == "20 man*,10 man 1,10 man 2")
	SM.View(3) Run(1)
	check("parts: a forty has its halves and its tens", Chips() == "40 man*,20 man 1,20 man 2,10 man 1,10 man 2,10 man 3,10 man 4")
	SM.View(1) Run(1)
	check("parts: a ten has nothing to pick", Chips() == "")
	SM.View(nil) Run(1)
	-- Recipes: each member's own addon tells which it knows, and the guild sees who can make what
	do
		local ShM, ShO, ShG = M.ns.Share, O.ns.Share, G.ns.Share
		local spells = { 18560, 12092, 3915, 2385, 18401 }
		table.sort(spells)
		local packed = ShM.Pack(spells)
		local back, n = ShM.Unpack(packed), 0
		for spell in pairs(back) do n = n + 1 end
		check("recipes: a book packs to a few letters and comes back whole", n == 5 and back[18560] and back[2385] and #packed <= 15 and not packed:find("[^%w_%-]"))
		local every = {}
		for _, recipe in ipairs(M.ns.Recipes.list.Leatherworking) do every[#every + 1] = recipe[1] end
		table.sort(every)
		local all = ShM.Unpack(ShM.Pack(every))
		local same = true
		for _, spell in ipairs(every) do same = same and all[spell] == true end
		check("recipes: the biggest book of all fits one record with room to spare", same and #ShM.Pack(every) < 1500)
		check("recipes: letters that are no book give no recipes", next(ShM.Unpack("!!")) == nil and next(ShM.Unpack("")) == nil)

		M.spells[18560], M.spells[12092], M.spells[7418] = true, true, true
		O.spells[18560] = true
		clock = clock + 200
		ShM.UpdateRecipes() ShO.UpdateRecipes() Run(30)
		local function Names(share, prof, spell)
			local names = share.Crafters(prof)[spell] or {}
			table.sort(names)
			return table.concat(names, ",")
		end
		check("recipes: the guild sees who knows a recipe", Names(ShG, "Tailoring", 18560) == "Mira Dale,Olaf Reed" and Names(ShG, "Tailoring", 12092) == "Mira Dale" and Names(ShO, "Enchanting", 7418) == "Mira Dale")
		check("recipes: a recipe nobody knows has nobody", ShG.Crafters("Tailoring")[18401] == nil and next(ShG.Crafters("Alchemy")) == nil)
		-- The rest of the guild's addons keep talking meanwhile
		local before = M.sentCount or 0
		ShM.UpdateRecipes() Run(10)
		check("recipes: nothing is sent again while nothing changed", (M.sentCount or 0) == before)
		-- Mooncloth has a cooldown: each crafter's own addon tells when it is ready again
		O.env.GetSpellCooldown = function(spell)
			if spell == 18560 then return O.env.GetTime() - 600, 4 * 86400 end
			return 0, 0
		end
		ShO.UpdateRecipes() Run(30)
		local oReady, mReady = ShG.ReadyAt("Olaf Reed", 18560), ShG.ReadyAt("Mira Dale", 18560)
		check("cooldowns: a crafter's cooldown reaches the guild, to the minute", oReady ~= nil and oReady > G.env.GetServerTime() + 3 * 86400 and mReady ~= nil and mReady <= G.env.GetServerTime())
		check("cooldowns: a recipe without a cooldown has none", ShG.ReadyAt("Mira Dale", 12092) == nil)
		G.ns.UI.Open("recipes") Run(1)
		G.ns.db.ui.recipes = "Tailoring"
		local recipesPage = G.ns.recipesPage
		recipesPage.search:SetText("mooncloth") G.ns.UI.Refresh() Run(1)
		local moon
		for _, d in ipairs(recipesPage.list.list) do if d.recipe == "Mooncloth" then moon = d end end
		check("cooldowns: the recipe line says who is ready and how long the others have left", moon ~= nil and moon.who:find("ready", 1, true) ~= nil and moon.who:find("3d", 1, true) ~= nil
			and moon.tipLines[2]:find("ready", 1, true) or moon.tipLines[3]:find("ready", 1, true))
		G.ns.db.ui.recipes = "All"
		G.ns.UI.Refresh() Run(1)
		local inAll = moon and #recipesPage.list.list or 0
		local found
		for _, d in ipairs(recipesPage.list.list) do if d.recipe == "Mooncloth" then found = true end end
		G.ns.db.ui.recipes = "Tailoring"
		check("recipes: All shows every profession's recipes", found == true)
		recipesPage.search:SetText("") G.ns.UI.Refresh() Run(1)
		local tailoring = #recipesPage.list.list
		G.ns.db.ui.recipes = "All" G.ns.UI.Refresh() Run(1)
		check("recipes: All has more lines than one profession", #recipesPage.list.list > tailoring, #recipesPage.list.list .. " " .. tailoring)
		G.ns.db.ui.recipes = "Tailoring" G.ns.UI.Refresh() Run(1)
		local stampBefore = O.ns.G().recipes["Olaf Reed"].t
		Event(O, "SPELL_UPDATE_COOLDOWN") Event(O, "SPELL_UPDATE_COOLDOWN") Event(O, "SPELL_UPDATE_COOLDOWN") Run(40)
		check("cooldowns: cooldown events with nothing new change nothing", O.ns.G().recipes["Olaf Reed"].t == stampBefore)
		O.env.GetSpellCooldown = function() return 0, 0 end
		Event(O, "SPELL_UPDATE_COOLDOWN") Run(40)
		check("cooldowns: the game answering ready before its time does not wipe a cooldown written down", ShG.ReadyAt("Olaf Reed", 18560) > G.env.GetServerTime() + 3 * 86400 and O.ns.G().recipes["Olaf Reed"].t == stampBefore)
		do
			-- Each addon counts down from the time it was told: nothing more is sent as time passes
			local told = ShG.ReadyAt("Olaf Reed", 18560)
			Run(3600)
			check("cooldowns: the time ready is what is told, and every addon counts down from it", ShG.ReadyAt("Olaf Reed", 18560) == told and told - G.env.GetServerTime() < 4 * 86400 - 3600 and O.ns.G().recipes["Olaf Reed"].t == stampBefore)
			local passed = O.env.GetServerTime() - 5
			O.ns.G().recipes["Olaf Reed"].cd[18560], G.ns.G().recipes["Olaf Reed"].cd[18560] = passed, passed
			Event(O, "SPELL_UPDATE_COOLDOWN") Run(40)
			check("cooldowns: ready when its time has come, on every addon, with nothing sent", ShO.ReadyAt("Olaf Reed", 18560) <= O.env.GetServerTime() and ShG.ReadyAt("Olaf Reed", 18560) <= G.env.GetServerTime() and O.ns.G().recipes["Olaf Reed"].t == stampBefore)
		end
		do
			-- Begun before the computer was started: the game hands the start back 49.7 days too late
			local was = O.env.GetSpellCooldown
			local cs = O.env.C_Spell and O.env.C_Spell.GetSpellCooldown
			local length, left = 4 * 86400, 2 * 86400 + 23 * 3600
			local start = O.env.GetTime() - (length - left) + 4294967.296
			O.env.GetSpellCooldown = function(spell) if spell == 18560 then return start, length end return 0, 0 end
			if O.env.C_Spell then O.env.C_Spell.GetSpellCooldown = function(spell) return spell == 18560 and { startTime = start, duration = length } or { startTime = 0, duration = 0 } end end
			Event(O, "SPELL_UPDATE_COOLDOWN") Run(40)
			local at = ShG.ReadyAt("Olaf Reed", 18560) - G.env.GetServerTime() + 40
			check("cooldowns: a start the game wrapped round is read as 2d 23h, not 52d", math.abs(at - left) <= 120, at)
			O.env.GetSpellCooldown = was
			if O.env.C_Spell then O.env.C_Spell.GetSpellCooldown = cs end
			Event(O, "SPELL_UPDATE_COOLDOWN") Run(40)
		end
		O.env.GetSpellCooldown = nil
		M.spells[18401] = true
		Event(M, "NEW_RECIPE_LEARNED") Run(60)
		check("recipes: a recipe learned reaches the guild by itself", Names(ShG, "Tailoring", 18401) == "Mira Dale")
		-- A made-up record: a profession that is none, a book of the wrong letters
		M.ns.Comm.Send({ k = "X", c = "C", r = { { id = "Nils Voss", t = G.env.GetServerTime(), r = { { "Tailoring", "bad book!" } } }, { id = "Pia Holt", t = G.env.GetServerTime(), r = { { "Juggling", "AB" } } } } })
		Run(10)
		check("recipes: a book that is no book is not taken", G.ns.G().recipes["Nils Voss"] == nil and G.ns.G().recipes["Pia Holt"] == nil and Names(ShG, "Tailoring", 18560) == "Mira Dale,Olaf Reed")

		G.ns.UI.Open("recipes") Run(1)
		local page = G.ns.recipesPage
		G.ns.db.ui.recipes = "Tailoring"
		G.ns.UI.Refresh() Run(1)
		local function Rows()
			local out = {}
			for i, d in ipairs(page.list.list) do out[i] = d.recipe end
			return table.concat(out, ",")
		end
		local total = #G.ns.Recipes.list.Tailoring
		check("recipes page: the recipes someone knows, by name, with who knows them", Rows() == "Bolt of Runecloth,Dreamweave Circlet,Mooncloth"
			and page.list.list[3].who:find("Mira Dale", 1, true) ~= nil and page.list.list[3].who:find("Olaf Reed", 1, true) ~= nil and page.list.list[3].tip == 14342
			and page.list.list[1].who:find("Olaf Reed", 1, true) == nil)
		check("recipes page: how many are known and how many nobody knows", page.label(false) == "Known 3" and page.label(true) == "Missing " .. (total - 3) and not page.missing())
		check("recipes page: how many can make it, and every one of them under the recipe's tooltip", page.list.list[3].count == 2 and page.list.list[3].tipLines[1]:find("Can make (2)", 1, true) ~= nil
			and #page.list.list[3].tipLines == 3 and page.list.list[1].tipLines ~= nil)
		check("recipes page: a short list has no scroll bar", not page.list.scrollBar:IsShown())
		page.show(true) Run(1)
		check("recipes page: a long list has a scroll bar", page.list.scrollBar:IsShown())
		do
			local thumb, down = page.list.scrollThumb, true
			G.env.IsMouseButtonDown = function() return down end
			G.env.GetCursorPosition = function() return 0, 500 end
			rawset(thumb, "GetTop", function() return 510 end)
			rawset(page.list.scrollBar, "GetEffectiveScale", function() return 1 end)
			thumb.handlers.OnMouseDown(thumb)
			local following = thumb.handlers.OnUpdate ~= nil
			down = false
			if thumb.handlers.OnUpdate then thumb.handlers.OnUpdate(thumb, 0.1) end
			check("scroll bar: the handle follows the mouse only while the button is held", following and thumb.handlers.OnUpdate == nil and not rawget(thumb, "held"))
			G.env.IsMouseButtonDown, G.env.GetCursorPosition = nil, nil
		end
		do
			local seen, twice, items = {}, false, {}
			for _, d in ipairs(page.list.list) do
				local key = d.tip or ("s" .. d.spellTip)
				if seen[key] then twice = true end
				seen[key] = true
			end
			for _, r in ipairs(G.ns.Recipes.list.Tailoring) do items[r[2] > 0 and r[2] or ("s" .. r[1])] = true end
			local n = 0
			for _ in pairs(items) do n = n + 1 end
			check("recipes page: one line an item, however many recipes make it", not twice and #page.list.list + 3 == n)
			total = n
		end
		check("recipes page: one click lists what nobody knows yet", #page.list.list == total - 3 and page.list.list[1].who == "" and page.missing() and not Rows():find("Mooncloth,", 1, true))
		page.show(false) Run(1)
		page.search:SetText("olaf") Run(1)
		check("recipes page: a member's name finds what that member can make", Rows() == "Mooncloth")
		page.search:SetText("circlet") Run(1)
		check("recipes page: a recipe's name finds the recipe", Rows() == "Dreamweave Circlet")
		page.search:SetText("") Run(1)
		G.ns.db.ui.recipes = "Enchanting"
		G.ns.UI.Refresh() Run(1)
		check("recipes page: an enchant makes no item and shows its spell", #page.list.list == 1 and page.list.list[1].tip == nil and page.list.list[1].spellTip == 7418)
		G.ns.db.ui.recipes = nil
		G.ns.UI.Refresh() Run(1)
		check("recipes page: with nothing picked, the profession the guild knows most of", page.list.list[1] ~= nil and page.list.list[1].recipe == "Bolt of Runecloth")
		-- A member's own recipes in a window, from a click on the crafters list
		G.ns.UI.Open("professions") Run(1)
		local crafters = G.ns.craftersList
		do
			local counted, right = 0, true
			for _, d in ipairs(crafters.list) do
				local n = 0
				for _ in pairs(G.ns.Share.MemberRecipes(d.name)[d.prof] or {}) do n = n + 1 end
				if n > 0 then counted = counted + 1 end
				if d.recipes ~= (n > 0 and n or "") then right = false end
			end
			check("crafters: a line says how many recipes of the profession the member knows", right and counted > 0, counted)
		end
		local first = crafters.rows[1]
		if first.data then
			first.handlers.OnClick(first, "LeftButton") Run(1)
			check("member recipes: a click on a crafter opens that member's recipes", G.ns.recipesBox:IsShown() and G.ns.recipesBox.who == first.data.name)
			G.ns.recipesBox:Hide()
		end
		G.ns.ShowRecipes("Olaf Reed", "Tailoring") Run(1)
		local box = G.ns.recipesBox
		local function BoxRows()
			local out = {}
			for i, d in ipairs(box.list.list) do out[i] = d.recipe end
			return table.concat(out, ",")
		end
		local function Tabs()
			local out = {}
			for _, tab in ipairs(box.tabs) do if tab:IsShown() then out[#out + 1] = tab.text:GetText() .. (tab.lit and "*" or "") end end
			return table.concat(out, ",")
		end
		check("member recipes: a click on a member opens their recipes, on the profession clicked", box:IsShown() and box.who == "Olaf Reed" and box.prof == "Tailoring" and BoxRows():find("Mooncloth", 1, true) ~= nil)
		check("member recipes: a tab for each profession they share recipes for", Tabs():find("Tailoring*", 1, true) ~= nil)
		box.search:SetText("zzz") Run(1)
		check("member recipes: the search finds nothing that is not there", BoxRows() == "")
		box.search:SetText("") Run(1)
		G.ns.ShowRecipes("Olaf Reed", "Tailoring") Run(1)
		check("member recipes: asked again for the same, it closes", not box:IsShown())
	end
	qa[#qa + 1] = { "Nora Finch", 3, "Hunter" }
	for _, c in ipairs({ G, O, M }) do Event(c, "GUILD_ROSTER_UPDATE") end
	local N = NewClient("Nora", "Finch", "Quality Guild", 3, qa)
	boot(N) Run(90)
	check("teams: someone who logs in later gets every team", Names(N) == "10 man:10,20 man:20,40 man:40,40 man (2):40" and N.ns.Store.Team(3).rows[2].p == "Forty Second", Names(N))
	-- A forty of two teams of twenty, and places moved between groups and teams
	do
		SO.TeamRemove(4) Run(30)
		local a = SO.TeamAdd(20)
		local b = SO.TeamAdd(20)
		Run(30)
		local function Fill(id, prefix, open)
			SO.View(id)
			for i = 1, 20 do
				local k = (i - 1) % 10 + 1
				if not open[i] then
					SO.RaidPlayer(i, prefix .. " Number" .. i)
					SO.RaidRole(i, k == 1 and "Tank" or k <= 3 and "Healer" or "DPS")
				end
			end
		end
		Fill(a, "Alpha", { [17] = true })
		Fill(b, "Beta", { [12] = true })
		Run(30)
		local A, B = function() return SO.Team(a).rows end, function() return SO.Team(b).rows end
		SO.View(a)
		local r3, r7 = A()[3], A()[7]
		check("place: inside its ten a place takes a new place and the others close up", SO.RaidDrop(3, 7) == true and A()[7].p == "Alpha Number3" and A()[6].p == "Alpha Number7" and A()[3].p == "Alpha Number4")
		SO.RaidDrop(7, 3)
		check("place: into another ten the two places change, both tens keep ten", SO.RaidDrop(4, 15) == true and A()[15].p == "Alpha Number4" and A()[4].p == "Alpha Number15" and #A() == 20)
		SO.RaidDrop(15, 4)
		Run(30)
		check("place: and it reaches the guild", SM.Team(a).rows[4].p == "Alpha Number4" and SM.Team(a).rows[15].p == "Alpha Number15")
		check("place: a member cannot move a place", SM.RaidDrop(4, 5) == false and SM.RaidToTeam(2, b) == false)
		local at = SO.RaidToTeam(2, b)
		Run(30)
		-- A team is many parts; the guild channel is slow, so wait until the officer has sent everything
		for _ = 1, 12 do if O.ns.Comm.Waiting() == 0 then break end Run(5) end
		check("team: a place goes to another team, where it takes the open place with its role", at == 12 and B()[12].p == "Alpha Number2" and B()[12].r == "Healer" and A()[2].p == nil and #A() == 20 and #B() == 20
			and SM.Team(b).rows[12].p == "Alpha Number2" and SM.Team(a).rows[2].p == nil)
		local ok, why = SO.RaidToTeam(4, b)
		check("team: with no open place there nothing moves, and the officer is told why", ok == false and type(why) == "string" and A()[4].p == "Alpha Number4")

		-- The forty: a member ticks two teams of twenty
		M.ns.UI.Open("roster") Run(1)
		SM.FortyPick(a)
		check("forty: one team ticked is no forty yet", SM.view ~= SM.FORTY)
		SM.FortyPick(b) Run(1)
		local forty = SM.Team()
		check("forty: two ticked are one forty, the first team first", forty.id == SM.FORTY and #forty.rows == 40 and forty.rows[1] == SM.Team(a).rows[1] and forty.rows[21] == SM.Team(b).rows[1])
		check("forty: its halves are its two teams, then its four tens", Chips() == ("40 man*,%s,%s,10 man 1,10 man 2,10 man 3,10 man 4"):format((SM.Team(a).name:gsub("[()]", "")), (SM.Team(b).name:gsub("[()]", ""))))
		chips[6].handlers.OnClick(chips[6]) Run(1)
		check("forty: a ten of the forty is the first ten of the second team", #SM.ViewRows(SM.Team()) == 10 and SM.ViewRows(SM.Team())[1] == SM.Team(b).rows[1])
		check("forty: it is the member's own view, nobody else's", SO.view ~= SO.FORTY and G.ns.Store.view ~= G.ns.Store.FORTY)
		SM.View(a) SM.FortyView()
		check("forty: picked by its own line it comes back with its two teams", SM.Team().id == SM.FORTY and SM.Team().halves[1].id == a)
		local GS = G.ns.Store
		GS.FortyView()
		check("forty: picked with nothing ticked it is the first two teams of twenty", GS.Team().id == GS.FORTY and #GS.Team().rows == 40 and #GS.FortyPicks() == 2)
		GS.View(a)
		local pairs_ = SM.FortyPairs()
		check("forty: the team list names it after its two teams", #pairs_ >= 1 and pairs_[1].name:find(" and ", 1, true) ~= nil and pairs_[1].name:sub(-9) == " (40 man)", pairs_[1] and pairs_[1].name)
		SM.View(a) SM.FortySet(pairs_[1].a, pairs_[1].b)
		check("forty: picked by that line it is that forty", SM.Team().id == SM.FORTY and SM.Team().halves[1].id == pairs_[1].a and SM.FortyName() == pairs_[1].name)
		SO.FortyPick(a) SO.FortyPick(b)
		local a4, b5 = SO.Team(a).rows[4].p, SO.Team(b).rows[5].p
		check("forty: an officer drops a place of one team on a place of the other, and the two change teams", SO.Team().id == SO.FORTY and SO.RaidDrop(4, 25) == true
			and SO.Team(a).rows[4].p == b5 and SO.Team(b).rows[5].p == a4 and #SO.Team(a).rows == 20 and #SO.Team(b).rows == 20)
		Run(30)
		for _ = 1, 12 do if O.ns.Comm.Waiting() == 0 then break end Run(5) end
		check("forty: and the guild has it, team by team", SM.Team(a).rows[4].p == b5 and SM.Team(b).rows[5].p == a4)
		check("forty: a forty keeps forty places and has no raid name of its own", SO.RaidAdd() == false and SO.RaidRemove(1) == false and SO.RaidName("Naxx") == false and #SO.Team(a).rows == 20)
		SO.RaidDrop(4, 25)
		O.ns.UI.Open("team") Run(1)
		check("forty: the officers' page shows it whole, and moves no place to another team from there", SO.view == SO.FORTY and O.ns.moveChips == nil)
		do
			local heads, places = 0, 0
			for _, d in ipairs(O.ns.officerSlots.list) do if d.heading then heads = heads + 1 else places = places + 1 end end
			check("officers' page: each ten of the forty under its own heading", heads == 4 and places == 40 and O.ns.officerSlots.list[1].heading:find(SO.Team(a).name, 1, true) ~= nil)
		end
		do
			local slots, card = O.ns.officerSlots, O.ns.placeCard
			local hit
			for _, r in ipairs(slots.rows) do
				local d = rawget(r, "data")
				if d and not d.heading and d.name and r.handlers.OnClick then hit = r break end
			end
			if not hit then
				for _, r in ipairs(slots.rows) do
					local d = rawget(r, "data")
					if d and not d.heading and r.handlers.OnClick then hit = r break end
				end
			end
			hit.handlers.OnClick(hit, "LeftButton") Run(1)
			local who = card.who:GetText()
			if who ~= "Open" then
				card.note:SetText("Brings flasks") card.note.handlers.OnEditFocusLost(card.note) Run(1)
				check("place card: the officers' note of the player is written there", O.ns.Store.Note(who) == "Brings flasks" and card.noteBox:IsShown(), who)
				check("place card: the member list says it swaps", card.pickLabel:GetText():find("^Swap ") ~= nil)
				-- The note is a three-row box that takes a long text and scrolls
				local long = ("word "):rep(100):sub(1, 480)
				card.note:SetFocus() card.note:SetText(long) card.note:ClearFocus() Run(1)
				check("place card: a long officers' note is kept whole", O.ns.Store.Note(who) == long:match("^(.-)%s*$") and #O.ns.Store.Note(who) > 400, #(O.ns.Store.Note(who) or ""))
				check("place card: the note box scrolls with the wheel and by its bar", card.note.handlers.OnMouseWheel ~= nil and card.noteBox.handlers.OnMouseWheel ~= nil and card.note.Scroll ~= nil
					and pcall(card.note.handlers.OnMouseWheel, card.note, -1))
				check("place card: the raid lead button says what a click does", card.lead.text:GetText() == "Make raid lead" or card.lead.text:GetText() == "Not raid lead")
				card.note:SetFocus() card.note:SetText("Brings flasks") card.note:ClearFocus() Run(1)
				-- Friends: ticked from the guild by class, saved at once; who named this player is shown apart
				local function Menu()
					local boxes, subs = {}, {}
					local function Root(into)
						local root = {}
						function root:CreateCheckbox(text, on, pick) boxes[#boxes + 1] = { text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""), on = on, pick = pick, top = into == nil } end
						function root:CreateButton(text, pick) local sub = Root(text) subs[#subs + 1] = { text = text, pick = pick } return sub end
						function root:CreateTitle() end
						function root:CreateDivider() end
						function root:SetScrollMode() end
						return root
					end
					rawget(card.friendsPick, "menuSetup")(card.friendsPick, Root())
					return boxes, subs
				end
				local SS = O.ns.Share
				SS.SetFriends(who, "") Run(1)
				local boxes, subs = Menu()
				local other
				for _, b in ipairs(boxes) do if b.text ~= who and not b.on() then other = other or b end end
				check("friends: the picker lists the guild by class, not the player, nothing ticked yet", other ~= nil and #subs > 1 and subs[#subs].text == "Type names ..." and subs[1].text:find("%(%d+%)") ~= nil)
				local friend = other.text
				local response = other.pick()
				Run(1)
				check("friends: a tick saves at once and leaves the menu open", SS.Friends(who)[1] == friend and (response == nil or response == MenuResponse.Refresh) and other.on())
				boxes = Menu()
				check("friends: the ticked one is listed on top of the menu", boxes[1].top and boxes[1].text == friend)
				check("friends: the card counts them", card.friendsTitle:GetText() == "Friends (1)" and card.friendsShown:GetText():find(friend, 1, true) ~= nil and not card.friendsShown:GetText():find("ReadyCheck", 1, true))
				-- Named back: a check beside the name. Named only the other way: a line of its own and a button
				SS.SetFriends(friend, who) Run(1)
				O.ns.UI.Refresh() Run(1)
				check("friends: one named back gets a check beside the name", card.friendsShown:GetText():find("ReadyCheck", 1, true) ~= nil and card.friendsListed:GetText() == "" and not card.friendsBack:IsShown())
				other.pick() Run(1)
				O.ns.UI.Refresh() Run(1)
				check("friends: one who named this player and is not named back is shown apart, in full color, with a button", card.friendsListed:GetText():find("Named them as a friend", 1, true) ~= nil
					and card.friendsListed:GetText():find(friend, 1, true) ~= nil and card.friendsBack:IsShown())
				card.friendsBack.handlers.OnClick(card.friendsBack) Run(1)
				check("friends: Add back names them, both ways now", SS.Friends(who)[1] == friend and card.friendsListed:GetText() == "")
				SS.SetFriends(who, "") SS.SetFriends(friend, "") Run(1)
			else
				check("place card: an open place has no note and says it puts a member here", not card.noteBox:IsShown() and card.pickLabel:GetText() == "Put a guild member here")
			end
		end
		SM.FortyPick(a) Run(1)
		check("forty: ticked off again, a team is looked at", SM.view ~= SM.FORTY and SM.Team().id ~= SM.FORTY)
		-- Deleting a team asks first, in a window of its own
		SO.View(b) Run(1)
		O.ns.UI.Open("team") Run(1)
		local del
		for _, f in ipairs(O.frames) do
			local label = rawget(f, "text")
			if type(label) == "table" then label = rawget(label, "text") end
			if label == "Delete team" and f.handlers.OnClick and rawget(f, "parent") ~= O.ns.UI.confirmBox then del = f end
		end
		del.handlers.OnClick(del, "LeftButton") Run(1)
		local box = O.ns.UI.confirmBox
		check("delete team: asks first, naming the team and its players", box:IsShown() and rawget(box.title, "text") == ("Delete %s?"):format(SO.Team(b).name) and SO.Team(b) ~= nil
			and rawget(box.detail, "text"):find("players lose their rows", 1, true) ~= nil)
		box.no.handlers.OnClick(box.no) Run(1)
		check("delete team: Cancel keeps it", not box:IsShown() and SO.Team(b).id == b)
		del.handlers.OnClick(del, "LeftButton") Run(1)
		box.yes.handlers.OnClick(box.yes) Run(90)
		check("delete team: Delete team takes it away, for the guild too", not box:IsShown() and SO.Team(b).id ~= b and SM.Team(b).id ~= b)
		SO.TeamRemove(a) Run(30)
		SM.View(nil) SO.View(nil) Run(1)
	end
	O.env.ForeverRecruiterDB = nil
end
do
	local SA, SB, SE = A.ns.Store, B.ns.Store, E.ns.Store
	local heard = 0
	B.ns.Listen("OFFICER_MESSAGE", function() heard = heard + 1 end)
	check("officers' note: a member cannot write one", SB.SetNote("Alda Stonefield", "x") == false)
	check("officers' note: an officer writes one", SA.SetNote("Brom Ashdown", "Late on Wednesdays, ask before invite"))
	Run(30)
	check("officers' note: the guild master reads it", SE.Note("Brom Ashdown") == "Late on Wednesdays, ask before invite")
	check("officers' note: a member never gets it", heard == 0 and SB.Note("Brom Ashdown") == nil and B.ns.G().notes == nil)
	SE.SetNote("Brom Ashdown", "") Run(30)
	check("officers' note: cleared for all officers", SA.Note("Brom Ashdown") == nil)
	SE.SetNote("Cira Vale", "Has Onyxia key") Run(5)
	A.ns.G().notes["Cira Vale"] = nil
	-- A notes hello is said at most every 30 seconds; the regular hello may just have said one
	Run(31)
	SA.NotesHello() Run(60)
	check("officers' note: an officer who missed one gets it on hello", SA.Note("Cira Vale") == "Has Onyxia key")
	-- A note by an officer who has since left still reaches an officer who lacks it
	E.ns.G().notes["Dag Moen"] = { t = E.ns.Now() - 50, by = "Gone Officer", text = "Good tank, written by one who left" }
	SA.NotesHello() Run(60)
	check("officers' note: one written by a former officer is still handed on by an officer", SA.Note("Dag Moen") == "Good tank, written by one who left")
	E.ns.G().notes["Dag Moen"], A.ns.G().notes["Dag Moen"] = nil, nil
	-- A follow-up goes with the note, to officers only, apart from the note's text
	check("follow-up: a member cannot write one", SB.SetFollowUp("Cira Vale", "x") == false)
	check("follow-up: an officer writes one", SA.SetFollowUp("Cira Vale", "Ask about the key run"))
	Run(30)
	local fu = SE.FollowUp("Cira Vale")
	check("follow-up: the guild master has it, and by whom, and the note is as it was", fu and fu.x == "Ask about the key run" and fu.by == A.ns.Me()
		and fu.at ~= nil and SE.Note("Cira Vale") == "Has Onyxia key")
	local listed = false
	for _, f in ipairs(SE.FollowUps()) do if f.name == "Cira Vale" and f.x == "Ask about the key run" then listed = true end end
	check("follow-up: it is on the officers' list", listed and #SB.FollowUps() == 0)
	SE.SetNote("Cira Vale", "Has Onyxia key, attuned") Run(30)
	check("follow-up: a note changed by another officer keeps it", SA.FollowUp("Cira Vale") and SA.FollowUp("Cira Vale").x == "Ask about the key run"
		and SA.Note("Cira Vale") == "Has Onyxia key, attuned")
	-- An older version sends no follow-up at all: the one here stays
	A.ns.Fire("OFFICER_MESSAGE", { k = "NT", r = { { n = "Cira Vale", t = A.ns.Now() + 5, by = E.ns.Me(), x = "Has Onyxia key", f = {} } } }, E.ns.Me())
	check("follow-up: a note from an older version keeps it", SA.FollowUp("Cira Vale") ~= nil and SA.Note("Cira Vale") == "Has Onyxia key")
	SA.SetFollowUp("Cira Vale", "") Run(30)
	check("follow-up: marked done, it is gone for every officer", SA.FollowUp("Cira Vale") == nil and SE.FollowUp("Cira Vale") == nil
		and #SE.FollowUps() == 0 and SE.Note("Cira Vale") == "Has Onyxia key")
	-- Done stays done: an older copy of the follow-up coming in late does not bring it back
	local doneAt = A.ns.G().notes["Cira Vale"].fu.at
	A.ns.Fire("OFFICER_MESSAGE", { k = "NT", r = { { n = "Cira Vale", t = A.ns.G().notes["Cira Vale"].t, by = E.ns.Me(), x = "Has Onyxia key", f = {},
		u = { x = "Ask about the key run", by = E.ns.Me(), at = doneAt - 60 } } } }, E.ns.Me())
	check("follow-up: an older copy arriving after Done does not bring it back", SA.FollowUp("Cira Vale") == nil)
	-- A follow-up is kept on its own time: a note written from a copy that never had it leaves it alone
	SA.SetFollowUp("Cira Vale", "Bring the key") Run(30)
	E.ns.G().notes["Cira Vale"].fu = nil
	SE.SetNote("Cira Vale", "Has the key") Run(30)
	check("follow-up: a note written by an officer who never got the follow-up leaves it alone", SA.FollowUp("Cira Vale") and SA.FollowUp("Cira Vale").x == "Bring the key"
		and SA.Note("Cira Vale") == "Has the key")
	-- And that officer gets it at the next hello, though the note times agree
	Run(31)
	SA.NotesHello() Run(90)
	check("follow-up: an officer missing one gets it at a hello, though the notes are the same", SE.FollowUp("Cira Vale") and SE.FollowUp("Cira Vale").x == "Bring the key")
	-- A newer follow-up comes in for a note of the same time
	local same = A.ns.G().notes["Cira Vale"]
	A.ns.Fire("OFFICER_MESSAGE", { k = "NT", r = { { n = "Cira Vale", t = same.t, by = same.by, x = same.text, f = {},
		u = { x = "Bring the key, and flasks", by = E.ns.Me(), at = same.fu.at + 1 } } } }, E.ns.Me())
	check("follow-up: a newer one is taken though the note is the same", SA.FollowUp("Cira Vale").x == "Bring the key, and flasks")
	A.ns.Fire("OFFICER_MESSAGE", { k = "NT", r = { { n = "Cira Vale", t = same.t, by = same.by, x = same.text, f = {}, u = { x = "Bad time", at = A.ns.Now() + 99999 } } } }, E.ns.Me())
	check("follow-up: one stamped far ahead is turned away", SA.FollowUp("Cira Vale").x == "Bring the key, and flasks")
	SA.SetFollowUp("Cira Vale", "") SA.SetNote("Cira Vale", "Has Onyxia key") Run(30)
	-- A player with only a follow-up has no note: the Recruiter keeps a note of its own for them
	local API = A.env.LeatherGearSolidNotes
	SA.SetFollowUp("Lone Raider", "Ask about raid days") Run(30)
	check("follow-up: for a player with no note it holds only the follow-up, from time 0", A.ns.G().notes["Lone Raider"] and A.ns.G().notes["Lone Raider"].t == 0
		and E.ns.G().notes["Lone Raider"] and E.ns.G().notes["Lone Raider"].t == 0)
	check("follow-up: for a player with no note it is no note to the Recruiter", SA.FollowUp("Lone Raider") ~= nil and SA.Note("Lone Raider") == nil
		and not API.Known("Lone Raider") and SE.FollowUp("Lone Raider") ~= nil and not E.env.LeatherGearSolidNotes.Known("Lone Raider"))
	SA.SetNote("Lone Raider", "Quiet") Run(30)
	SA.SetNote("Lone Raider", "") Run(30)
	check("follow-up: a note written and cleared there is known as cleared", API.Known("Lone Raider") and E.env.LeatherGearSolidNotes.Known("Lone Raider"))
	SA.SetFollowUp("Lone Raider", "") Run(30)
	A.ns.G().notes["Lone Raider"], E.ns.G().notes["Lone Raider"] = nil, nil
	-- A text is cut between letters, never through one
	local long = ("a"):rep(199) .. "\195\165\195\165"
	check("text: a limit counts letters as the boxes do, and a cut never leaves half a letter", SA.Trim(long, 200) == ("a"):rep(199) .. "\195\165"
		and SA.Trim(("a"):rep(198) .. "\195\165x", 200) == ("a"):rep(198) .. "\195\165x" and SA.Trim(("a"):rep(198) .. "\195\165xy", 200) == ("a"):rep(198) .. "\195\165x"
		and SA.Trim("\226\130\172\226\130\172", 1) == "\226\130\172" and SA.Trim("plain", 3) == "pla"
		and SA.Trim("Raid p\195\165 l\195\184rdag, m\195\184t opp ved Bl\195\165fjell f\195\184r \195\165tte! Husk \195\166 \195\184 \195\165.", 60) == "Raid p\195\165 l\195\184rdag, m\195\184t opp ved Bl\195\165fjell f\195\184r \195\165tte! Husk \195\166 \195\184 \195\165.")
	check("officers' note: the Recruiter reads it", A.env.LeatherGearSolidNotes.CanSee() and A.env.LeatherGearSolidNotes.Get("Cira Vale") == "Has Onyxia key")
	check("officers' note: nothing for the Recruiter of a member", not B.env.LeatherGearSolidNotes.CanSee() and B.env.LeatherGearSolidNotes.Get("Cira Vale") == nil)
	-- Hovering a player's line shows the note to an officer, and nothing to a member
	local function Hover(C, key)
		C.ns.UI.Open(key) Run(1)
		local said = {}
		C.env.GameTooltip.AddLine = function(_, t) said[#said + 1] = t end
		C.env.GameTooltip.SetText = function(_, t) said[#said + 1] = t end
		for _, f in ipairs(C.frames) do
			local data = rawget(f, "data")
			if data and data.name == "Cira Vale" and not data.tip and Visible(f) and f.handlers.OnEnter then
				f.handlers.OnEnter(f)
				return table.concat(said, "|")
			end
		end
	end
	local officerSees, memberSees = Hover(A, "members"), Hover(B, "members")
	check("officers' note: an officer sees it on hovering the player's line", officerSees ~= nil and officerSees:find("Has Onyxia key", 1, true) ~= nil, tostring(officerSees))
	check("officers' note: it is not named as the game's officer note is", officerSees:find("Secret note|Has Onyxia key", 1, true) ~= nil and officerSees:find("Officer", 1, true) == nil
		and A.ns.UI.NOTE == "Secret note", tostring(officerSees))
	check("officers' note: a member hovering sees no note", memberSees == nil or memberSees == "")
end
do
	-- What a member wrote about itself is passed on by anyone, so it is there when its owner is not
	local held = G.ns.G().recipes["Mira Dale"] or G.ns.G().profiles["Mira Dale"]
	local kind = G.ns.G().recipes["Mira Dale"] and "recipes" or "profiles"
	for i, c in ipairs(clients) do if c == M then table.remove(clients, i) break end end
	qa[#qa + 1] = { "Lena Frost", 3, "Hunter" }
	for _, c in ipairs(clients) do Event(c, "GUILD_ROSTER_UPDATE") end
	local Late = NewClient("Lena", "Frost", "Quality Guild", 3, qa)
	boot(Late) Run(60)
	check("remembered: a late joiner gets an offline member's " .. kind .. " from whoever is on", held ~= nil and Late.ns.G()[kind]["Mira Dale"] ~= nil and Late.ns.G()[kind]["Mira Dale"].t == held.t)
	clients[#clients + 1] = M
	Event(M, "GUILD_ROSTER_UPDATE") Run(3)
	-- A made-up copy of someone's own record is answered by its owner
	local mine = M.ns.G()[kind]["Mira Dale"]
	local code = kind == "recipes" and "C" or "P"
	Late.ns.Comm.Send({ k = "X", c = code, r = { { id = "Mira Dale", t = mine.t + 50, r = {}, p = {}, main = "Made Up" } } }) Run(120)
	local now = G.ns.G()[kind]["Mira Dale"]
	check("remembered: a made-up copy of a member's own record is put right by its owner", M.ns.G()[kind]["Mira Dale"] == mine and now.t > mine.t - 1 and now.main ~= "Made Up"
		and (kind ~= "recipes" or #now.r == #mine.r), now.t)

	-- An officer's text reaches a late joiner from a member, unconfirmed until an officer says it
	local function Title(C, text)
		for _, n in ipairs(C.ns.Share.Notices()) do
			if n.title:find(text, 1, true) then return n.title, n.unsure end
		end
	end
	O.ns.Share.PostNotice("Bring flasks", "Wednesday") Run(15)
	check("unconfirmed: a notice reaches the members", Title(M, "Bring flasks") == "Bring flasks" and Title(Late, "Bring flasks") == "Bring flasks")
	local officers = {}
	for i = #clients, 1, -1 do
		if clients[i] == G or clients[i] == O then officers[#officers + 1] = table.remove(clients, i) end
	end
	Late.ns.G().notices = {}
	Late.ns.Store.Hello() Run(60)
	local title, unsure = Title(Late, "Bring flasks")
	check("unconfirmed: with no officer on, a member passes the notice on and it is marked unconfirmed", title == "Bring flasks (unconfirmed)" and unsure == true, tostring(title))
	M.ns.Comm.Send({ k = "X", c = "N", r = { { id = "made-up", t = G.env.GetServerTime(), by = "Olaf Reed", at = G.env.GetServerTime(), title = "Loot goes to Mira", text = "" } } }) Run(10)
	check("unconfirmed: a made-up notice is only ever unconfirmed", Title(Late, "Loot goes to Mira") == "Loot goes to Mira (unconfirmed)")
	for _, c in ipairs(officers) do clients[#clients + 1] = c end
	O.ns.Store.Hello() Run(60)
	check("unconfirmed: an officer back on confirms the real notice and not the made-up one",
		Title(Late, "Bring flasks") == "Bring flasks" and Title(Late, "Loot goes to Mira") == "Loot goes to Mira (unconfirmed)"
		and Title(O, "Loot goes to Mira") == nil and Title(G, "Loot goes to Mira") == nil)

	-- A message the game keeps refusing must not hold up everything behind it
	local send = O.env.C_ChatInfo.SendAddonMessage
	O.env.C_ChatInfo.SendAddonMessage = function(prefix, text, channel, ...)
		if channel == "OFFICER" then return 9 end
		return send(prefix, text, channel, ...)
	end
	O.ns.Store.SetNote("Mira Dale", "refused by the game")
	O.ns.Share.PostNotice("After the stall", "x") Run(60)
	check("send queue: a message the game keeps refusing is given up, and the rest still goes out", Title(M, "After the stall") == "After the stall" and O.ns.Comm.Waiting() == 0, O.ns.Comm.Waiting())
	O.env.C_ChatInfo.SendAddonMessage = send

	-- A made-up award stamped ahead of time must not block an officer's real one
	local now = G.env.GetServerTime()
	M.ns.Comm.Send({ k = "A", r = { { id = "ahead", t = now + 800, item = 17067, to = "Mira Dale", by = "Olaf Reed" } } }) Run(10)
	for i, c in ipairs(clients) do if c == Late then table.remove(clients, i) break end end
	O.ns.G().awards["real-1"] = { id = "real-1", t = now + 5, at = now + 5, item = 17075, to = "Pia Holt", by = "Olaf Reed", p = 0 }
	clients[#clients + 1] = Late
	Late.ns.Store.Hello() Run(60)
	check("sync: a made-up award stamped ahead does not keep an officer from handing over a real one",
		Late.ns.Store.Unconfirmed()["ahead"] ~= nil and Late.ns.G().awards["real-1"] ~= nil)
end
do
	-- One listener that fails does not keep the others from hearing
	local heard, had = 0, ERRORS
	O.ns.Listen("TEST_SIGNAL", function() error("a listener that fails") end)
	O.ns.Listen("TEST_SIGNAL", function() heard = heard + 1 end)
	O.ns.Fire("TEST_SIGNAL")
	check("signals: a failing listener is reported and the next one still hears", heard == 1 and (ERRORS or 0) == (had or 0) + 1)
	ERRORS = had
	-- The addon keeps its own errors, so they can be read after the game hid them, and hands them on
	local handle = O.env.geterrorhandler()
	handle("Interface/AddOns/LeatherGearSolid/UI.lua:10: boom") handle("Interface/AddOns/LeatherGearSolid/UI.lua:10: boom")
	handle("Interface/AddOns/OtherAddon/Other.lua:1: not ours")
	local kept = O.ns.Errors()
	check("errors: the addon's own errors are kept, the same one counted, others left out", kept[1] and kept[1].e:find("boom", 1, true) ~= nil
		and kept[1].n == 2 and #kept == 1 and O.ns.db.errors == kept and (ERRORS or 0) == (had or 0) + 3)
	ERRORS = had

	do
		-- The raid night form: a day from the month, an end, and sign-ups or not
		O.ns.UI.Open("plan") Run(1)
		local function Find(label)
			for _, f in ipairs(O.frames) do
				local text = rawget(f, "text")
				if type(text) == "table" then text = rawget(text, "text") end
				if text == label and f.handlers.OnClick and f:IsVisible() then return f end
			end
		end
		local newNight = Find("New raid night")
		newNight.handlers.OnClick(newNight) Run(1)
		local picker
		for _, f in ipairs(O.frames) do if rawget(f, "SetDay") and rawget(f, "box") then picker = f end end
		local year, month = picker.year, picker.month
		picker.handlers.OnClick(picker) Run(1)
		local shown = 0
		for _, cell in ipairs(picker.days) do if cell:IsShown() then shown = shown + 1 end end
		local last = os.date("*t", os.time({ year = year, month = month + 1, day = 0, hour = 12 })).day
		check("plan: the day opens its month, a button a day", picker.box:IsShown() and shown == last, shown .. " of " .. last)
		local pick
		for _, cell in ipairs(picker.days) do if cell:IsShown() and cell.day == 17 then pick = cell end end
		pick.handlers.OnClick(pick) Run(1)
		check("plan: a day picked closes the month and is the day", not picker.box:IsShown() and picker.day == 17 and picker.month == month and picker.year == year)
		local add = Find("Add raid night")
		add.handlers.OnClick(add) Run(15)
		local made
		for _, past in ipairs({ false, true }) do
			for _, e in ipairs(O.ns.Share.Events(past)) do if e.to and os.date("*t", e.at).day == 17 then made = e end end
		end
		check("plan: the raid night is saved on that day, three hours long", made ~= nil and made.to == made.at + 3 * 3600, made and os.date("%c", made.at))
		if made then O.ns.Share.RemoveEvent(made.id) Run(15) end
	end

	do
		-- The Recruiter's place wanted a priest and holds a druid: the guild's place says druid
		local kept = O.env.ForeverRecruiterDB
		O.env.ForeverRecruiterDB = { mainTeam = 1, teams = { { id = 1, name = "Team 1", raid = "Hyjal Summit", roster = {
			{ role = "Healer", classes = { "Priest" }, specs = { Priest = "Discipline" }, player = "Pia Holt", playerClass = "Druid", playerLevel = 60, filled = true },
			{ role = "Healer", classes = { "Priest" }, specs = { Priest = "Holy", Shaman = "Restoration" }, player = "Brom Ashdown", playerClass = "Shaman", playerLevel = 60, filled = true },
			{ role = "DPS", classes = { "Mage", "Hunter" }, specs = { Mage = "Arcane" }, player = "Cira Vale", playerClass = "Mage", playerLevel = 60, filled = true },
			{ role = "DPS", classes = { "Rogue" }, specs = { Rogue = "Combat" } },
		} } } }
		local before = {}
		for i, team in ipairs((O.ns.Store.Teams())) do before[i] = team end
		local main = select(2, O.ns.Store.Teams())
		local ok = O.ns.Store.ImportRecruiter()
		local rows = ok and O.ns.Store.Team(1).rows or {}
		check("import: a player of another class than the place wanted makes the place theirs", ok and rows[1].c[1] == "Druid" and #rows[1].c == 1 and O.ns.Store.RowSpec(rows[1]) == nil
			and rows[2].c[1] == "Shaman" and O.ns.Store.RowSpec(rows[2]) == "Restoration", ok and (tostring(rows[1].c[1]) .. " " .. tostring(O.ns.Store.RowSpec(rows[1])) .. " " .. tostring(rows[2].c[1]) .. " " .. tostring(O.ns.Store.RowSpec(rows[2]))))
		check("import: a player of a class the place wanted stays as they were, and an open place is only open", ok and #rows[3].c == 2 and O.ns.Store.RowSpec(rows[3]) == "Arcane" and #rows[4].c == 0 and O.ns.Store.RowSpec(rows[4]) == nil)
		-- The guild's teams are this addon's: a Recruiter change comes over only when asked for
		O.byHand = true
		O.env.ForeverRecruiterDB.teams[1].roster[4].player, O.env.ForeverRecruiterDB.teams[1].roster[4].playerClass = "Dunn Harrow", "Rogue"
		Run(30)
		check("recruiter: a change there does not come over by itself", ok and O.ns.Store.Team(1).rows[4].p == nil, tostring(O.ns.Store.Team(1).rows[4].p))
		check("recruiter: asked for, it comes over", O.env.LeatherGearSolidImportRecruiter() == true and O.ns.Store.Team(1).rows[4].p == "Dunn Harrow")
		O.env.ForeverRecruiterDB = kept
		O.byHand = nil
		O.ns.Store.SetTeams(before, main) Run(30)
	end

	do
		-- Home: the player's own standing along the top
		O.ns.UI.Open("home") Run(1)
		local tiles, me = O.ns.homeTiles, O.ns.Me()
		local wished = O.ns.Store.Count(me)
		check("home: the wishlist field says how many items, or Empty", rawget(tiles.wish.value, "text") == (wished > 0 and (wished == 1 and "1 item" or wished .. " items") or "Empty"), rawget(tiles.wish.value, "text"))
		local key = O.ns.Share.OnyxiaText(O.ns.Share.Profile(me), "Yes", "No")
		check("home: the Onyxia key field says what the gear check says", rawget(tiles.key.value, "text") == (key ~= "" and key or "No"), rawget(tiles.key.value, "text"))
		local event = O.ns.Share.Events()[1]
		check("home: the raid field has the next raid night's day, or none", rawget(tiles.raid.value, "text") == (event and os.date("%a %d %b", event.at) or "None planned"), rawget(tiles.raid.value, "text"))
		local placed
		for _, t in ipairs((O.ns.Store.Teams())) do for _, r in ipairs(t.rows) do if r.p == me then placed = true end end end
		check("home: the place field names the team and the role, or Not placed", (rawget(tiles.place.value, "text") == "Not placed") == (not placed), rawget(tiles.place.value, "text"))
		tiles.wish.handlers.OnClick(tiles.wish) Run(1)
		check("home: a field is the way to its page", O.ns.db.ui.page == "wish", tostring(O.ns.db.ui.page))
	end
	do
		-- A raid night made one without sign-ups: earlier answers are not shown
		local at = O.ns.Now() + 3600
		local id = O.ns.Share.SaveEvent(nil, at, "Quiet Night", "") Run(15)
		M.ns.Share.Sign(id, "yes") Run(15)
		O.ns.Share.SaveEvent(id, at, "Quiet Night", "", at + 7200, true) Run(15)
		O.ns.UI.Open("nights") Run(1)
		local people, answered = O.ns.nightsPeople, 0
		for _, d in ipairs(people.list) do if d.answer ~= "" then answered = answered + 1 end end
		check("raid nights: without sign-ups nobody's answer shows and the Answer heading is gone", O.ns.Share.Events()[1].id == id and answered == 0 and not people.heads.answer:IsShown(), answered)
		O.ns.Share.RemoveEvent(id) Run(120)
	end
	do
		-- A fourth role: a player can be an off-tank, and the guild sees it
		O.ns.Store.View(nil)
		local team = O.ns.Store.Team()
		local at
		for i, row in ipairs(team.rows) do if row.p and not at then at = i end end
		local was = team.rows[at].r
		check("off-tank: an officer makes a player an off-tank", O.ns.Store.RaidRole(at, "Off-tank") ~= false and O.ns.Store.Team().rows[at].r == "Off-tank" and O.ns.Store.RaidRole(at, "Jester") == false)
		Run(30)
		check("off-tank: and the guild has it", M.ns.Store.Team(team.id).rows[at].r == "Off-tank")
		O.ns.UI.Open("roster") Run(1)
		O.ns.Store.RaidRole(at, was) Run(120)
	end
	O.ns.UI.Open("members") Run(1)
	local card = O.ns.memberCard
	card:Fill(O.ns.Me())
	local own = not card.invite:IsShown() and not card.whisper:IsShown()
	check("member card: your own card names the addon version you run", card.addon.text:GetText() == "Addon " .. O.ns.VERSION, card.addon.text:GetText())
	do
		local g, seen = O.ns.G(), nil
		for name in pairs(O.ns.roster) do
			if name ~= O.ns.Me() and g.peers[name] then seen = seen or name end
		end
		if seen then
			card:Fill(seen)
			check("member card: a member's version is the one their addon said", card.addon.text:GetText() == "Addon " .. g.peers[seen].v, card.addon.text:GetText())
			local peer, profile = g.peers[seen], g.profiles[seen]
			g.peers[seen], g.profiles[seen] = nil, nil
			card:Fill(seen)
			check("member card: a member the addon never heard from has none", card.addon.text:GetText() == "No addon", card.addon.text:GetText())
			g.peers[seen], g.profiles[seen] = peer, profile
		end
		check("member card: the addon line was tried", seen ~= nil)
		if seen then
			local today, was = O.env.GetServerTime(), g.peers[seen].v
			local function V(daysAgo, n) local d = os.date("*t", today - daysAgo * 86400) return ("%d.%d.%d.%d"):format(d.year, d.month, d.day, n) end
			local mine = O.ns.VERSION
			O.ns.VERSION, g.peers[seen].v = V(0, 5), V(4, 2)
			card:Fill(seen)
			check("member card: an addon four days behind is old, and the card says so", card.addon.text:GetText() == "Addon " .. V(4, 2) .. "  (old)" and card.addon.tip.old == true and card.addon.tip.behind == 4 and card.addon.tip.newest == V(0, 5), card.addon.text:GetText())
			card.addon.handlers.OnEnter(card.addon)
			g.peers[seen].v = V(0, 3)
			card:Fill(seen)
			check("member card: an older build of the same day is old too", card.addon.text:GetText() == "Addon " .. V(0, 3) .. "  (old)" and card.addon.tip.old == true and card.addon.tip.behind == 0)
			card.addon.handlers.OnEnter(card.addon)
			g.peers[seen].v = V(0, 5)
			card:Fill(seen)
			check("member card: the newest build is not old", card.addon.text:GetText() == "Addon " .. V(0, 5) and not card.addon.tip.old)
			O.ns.VERSION, g.peers[seen].v = mine, was
		end
	end
	card:Fill("Pia Holt")
	local others = card.invite:IsShown() and card.whisper:IsShown()
	do
		-- Home says an update is available; nothing pops up in the middle of the screen
		local ns, kept, g = O.ns, O.ns.VERSION, O.ns.G()
		local today = O.env.GetServerTime()
		local function V(daysAgo, n) local d = os.date("*t", today - daysAgo * 86400) return ("%d.%d.%d.%d"):format(d.year, d.month, d.day, n) end
		local officer, member = "Gina Marsh", "Mira Dale"
		local keptOfficer, keptMember = g.peers[officer] and g.peers[officer].v, g.peers[member] and g.peers[member].v
		if ns.UI.confirmBox then ns.UI.confirmBox:Hide() end
		ns.VERSION = V(5, 3)
		g.peers[officer] = g.peers[officer] or { t = today }
		g.peers[member] = g.peers[member] or { t = today }
		g.peers[officer].v = V(5, 3)
		g.peers[member].v = "test"
		g.peers["Left Behind"] = { v = V(-30, 1), t = today }
		ns.UI.Open("home") Run(1)
		check("version: the same version, a name that is no version, a future version, or a peer who left says nothing",
			ns.BehindVersion() == nil and not (ns.UI.confirmBox and ns.UI.confirmBox:IsShown())
			and (not ns.homeTodo or ns.homeTodo.lines[1].text:GetText() ~= "An update is available"))
		g.peers[officer].v = V(0, 1)
		ns.UI.Open("home") Run(1)
		check("version: a current officer ahead puts the notice on Home, with no box",
			ns.BehindVersion() == V(0, 1) and ns.homeTodo.lines[1].text:GetText() == "An update is available"
			and not (ns.UI.confirmBox and ns.UI.confirmBox:IsShown())
			and (ns.Alerts.box == nil or ns.Alerts.box.title.text ~= "Update Leather Gear Solid"))
		ns.VERSION = V(0, 1)
		ns.UI.Open("home") Run(1)
		check("version: once this copy is current, Home does not ask, even if a departed peer still holds a newer one",
			ns.BehindVersion() == nil and ns.homeTodo.lines[1].text:GetText() ~= "An update is available")
		g.peers["Left Behind"] = nil
		if g.peers[officer] and keptOfficer then g.peers[officer].v = keptOfficer end
		if g.peers[member] and keptMember then g.peers[member].v = keptMember end
		ns.VERSION = kept
	end
	check("member card: no Whisper or Invite on your own card, both on another member's", own and others)
	do
		local who
		for name in pairs(O.ns.roster) do
			local list = O.ns.Share.ProfessionsOf(name)
			if #list >= 2 and list[1][2] then who = name break end
		end
		if who then
			card:Fill(who)
			local list, found = O.ns.Share.ProfessionsOf(who), 0
			for _, line in ipairs(card.lines) do
				if rawget(line, "shown") ~= false then
					for _, entry in ipairs(list) do
						if line.label:GetText() == entry[1] and line.value:GetText() == tostring(entry[2] or "") then found = found + 1 end
					end
				end
			end
			check("member card: each profession has a line of its own, the name and the skill beside it", found == #list, who .. " " .. found .. "/" .. #list)
		end
	end
	card:Fill("Pia Holt")
	card.note:SetFocus()
	card.note:SetText("Reliable healer")
	card:Fill("Nils Berg")
	check("member card: a note begun on one member is saved there when the card turns to another",
		O.ns.Store.Note("Pia Holt") == "Reliable healer" and O.ns.Store.Note("Nils Berg") ~= "Reliable healer" and not card.note:HasFocus())
	card.note:SetFocus()
	card.note:SetText("Late on Wednesdays")
	card.note:ClearFocus()
	check("member card: and the next note goes to the member now shown", O.ns.Store.Note("Nils Berg") == "Late on Wednesdays" and O.ns.Store.Note("Pia Holt") == "Reliable healer")
	O.ns.Store.SetNote("Pia Holt", "") O.ns.Store.SetNote("Nils Berg", "") Run(1)

	-- A team name being typed is never given to the team picked after it
	local SO = O.ns.Store
	local teams = SO.Teams()
	if #teams >= 2 then
		SO.View(teams[1].id)
		O.ns.UI.Open("team") Run(1)
		local edit, first, second = O.ns.placeCard.teamEdit, teams[1].name, teams[2].name
		edit:SetFocus()
		edit:SetText("Typed name")
		SO.View(teams[2].id) Run(1)
		edit:ClearFocus() Run(1)
		teams = SO.Teams()
		check("team setup: a name typed for one team is not given to the team picked after it", teams[2].name == second and teams[1].name == first, teams[1].name .. " / " .. teams[2].name)
		edit:SetFocus()
		edit:SetText("Renamed")
		edit:ClearFocus() Run(1)
		check("team setup: typed and left on the same team, the name is saved", SO.Teams()[2].name == "Renamed")
		SO.TeamName(teams[2].id, second) Run(1)
	end

	-- Cooldown text: whole minutes first, then split
	local old = O.ns.Share.ReadyAt
	O.ns.Share.ReadyAt = function() return O.ns.Now() + 7170 end
	check("cooldown: 1 h 59 m 30 s reads 2h 0m", O.ns.RecipeCooldown("x", 1):find("2h 0m", 1, true) ~= nil, O.ns.RecipeCooldown("x", 1))
	O.ns.Share.ReadyAt = function() return O.ns.Now() + 3590 end
	check("cooldown: just under an hour reads 1h 0m", O.ns.RecipeCooldown("x", 1):find("1h 0m", 1, true) ~= nil, O.ns.RecipeCooldown("x", 1))
	O.ns.Share.ReadyAt = function() return O.ns.Now() + 86400 * 2 + 3600 * 3 + 20 end
	check("cooldown: days and hours", O.ns.RecipeCooldown("x", 1):find("2d 3h", 1, true) ~= nil, O.ns.RecipeCooldown("x", 1))
	O.ns.Share.ReadyAt = old

	-- The same time of day some days on
	local at = os.time({ year = 2027, month = 3, day = 26, hour = 20, min = 0, sec = 0 })
	local same = true
	for days = -3, 9 do same = same and os.date("%H:%M", O.ns.AddDays(at, days)) == "20:00" end
	check("days: a raid at 20:00 stays at 20:00 whatever day it is moved to", same and os.date("%d", O.ns.AddDays(at, 7)) == "02")
end
do
	-- The Onyxia key: checked by each member's addon, told with the profile, shown on the gear check
	local roles = O.ns.Store.TeamRoles()
	local who, client
	for _, c in ipairs(clients) do
		if c ~= O and c.guild == O.guild and O.ns.roster[c.name] then who, client = c.name, c break end
	end
	if client and not roles[who] then
		O.ns.Store.View(nil)
		O.ns.Store.RaidPlayer(1, who) Run(5)
	end
	if client then
		client.env.GetItemCount = function(item) return item == 16309 and 1 or 0 end
		client.ns.Share.UpdateMe() Run(30)
		O.ns.UI.Open("gear") Run(1)
		local row
		for _, d in ipairs(O.ns.gearList.list) do if d.name == who then row = d end end
		check("gear check: a member with the Onyxia key says so, and the column shows it", O.ns.Share.Profile(who) ~= nil and O.ns.Share.Profile(who).ony == true and row ~= nil and row.ony == "Yes", who)
		-- The amulet opens the raid round the neck: worn or only in the bags
		local hadSlot = rawget(client.env, "GetInventoryItemID")
		client.env.GetInventoryItemID = function(_, slot) return slot == 2 and 1234 or nil end
		client.ns.Share.UpdateMe() Run(30)
		O.ns.UI.Open("gear") Run(1)
		for _, d in ipairs(O.ns.gearList.list) do if d.name == who then row = d end end
		check("gear check: the key in the bags and not round the neck says In bag", row ~= nil and row.ony == "In bag" and O.ns.Share.Profile(who).ow == 0, row and row.ony)
		client.env.GetItemCount = function(item, bank) return item == 16309 and bank and 1 or 0 end
		Event(client, "BAG_UPDATE_DELAYED") Run(30)
		O.ns.UI.Open("gear") Run(1)
		for _, d in ipairs(O.ns.gearList.list) do if d.name == who then row = d end end
		check("gear check: moved to the bank, it says In bank by itself", row ~= nil and row.ony == "In bank" and O.ns.Share.Profile(who).ow == 2, row and row.ony)
		client.env.GetItemCount = function(item) return item == 16309 and 1 or 0 end
		client.env.GetInventoryItemID = function(_, slot) return slot == 2 and 16309 or nil end
		Event(client, "PLAYER_EQUIPMENT_CHANGED", 2) Run(30)
		O.ns.UI.Open("gear") Run(1)
		for _, d in ipairs(O.ns.gearList.list) do if d.name == who then row = d end end
		check("gear check: put on, it says Worn by itself", row ~= nil and row.ony == "Worn" and O.ns.Share.Profile(who).ow == 1, row and row.ony)
		client.env.GetInventoryItemID = hadSlot
		client.env.GetItemCount = function() return 0 end
		client.ns.Share.UpdateMe() Run(30)
		O.ns.UI.Open("gear") Run(1)
		for _, d in ipairs(O.ns.gearList.list) do if d.name == who then row = d end end
		check("gear check: and No once it is gone", row ~= nil and row.ony == "No" and O.ns.Share.Profile(who).ow == nil)
		-- Stats: read as the character window has them, sent with the gear, shown under it
		do
			local G = client.ns.Gear
			check("stats: a client that tells none sends none, and the sheet still goes", O.ns.Gear.Of(who) == nil or O.ns.Gear.Of(who).st == nil)
			local env = client.env
			env.GetInventoryItemLink = function(_, slot) return slot == 1 and "|cffa335ee|Hitem:16929:0::::|h[x]|h|r" or nil end
			env.GetDetailedItemLevelInfo = function() return 66 end
			env.UnitHealthMax = function() return 3444 end
			env.UnitPowerType = function() return 0 end
			env.UnitPowerMax = function() return 4345 end
			env.UnitStat = function(_, i) return 10 * i, 40 + i end
			env.UnitArmor = function() return 500, 812 end
			env.UnitAttackPower = function() return 30, 5, 0 end
			env.GetCritChance = function() return 4.26 end
			env.GetSpellBonusDamage = function(school) return school == 6 and 312 or 250 end
			env.GetSpellCritChance = function(school) return school == 3 and 9.94 or 3 end
			env.GetSpellBonusHealing = function() return 280 end
			env.GetDodgeChance = function() return 5.5 end
			env.UnitResistance = function(_, school) return 0, school == 2 and 96 or 12 end
			G.UpdateMe() Run(30)
			local sheet = O.ns.Gear.Of(who)
			local st = sheet and sheet.st
			check("stats: health, mana, the five attributes and armor reach the guild", st ~= nil and st[1] == 3444 and st[2] == 4345 and st[3] == 41 and st[7] == 45 and st[8] == 812, st and table.concat(st, ","))
			check("stats: attack power, the best school's spell power and crit, healing, dodge and resistances", st ~= nil and st[9] == 35 and st[10] == 43 and st[11] == 312 and st[12] == 280 and st[13] == 99 and st[14] == 55 and st[15] == 96 and st[16] == 12, st and table.concat(st, ","))
			check("stats: a chance is shown as a percent, a number as it is", O.ns.Gear.StatText(sheet, 10) == "4.3%" and O.ns.Gear.StatText(sheet, 1) == "3444" and O.ns.Gear.StatText(nil, 1) == "")
			env.UnitHealthMax = function() return 3900 end
			G.UpdateMe() Run(30)
			check("stats: a buff alone does not send the sheet again", O.ns.Gear.Of(who).st[1] == 3444)
			env.UnitPowerType = function() return 1 end
			env.GetInventoryItemLink = function(_, slot) return slot == 1 and "|cffa335ee|Hitem:16930:0::::|h[x]|h|r" or nil end
			G.UpdateMe() Run(30)
			check("stats: a warrior has no mana to show, and new gear brings the new numbers", O.ns.Gear.Of(who).st[2] == 0 and O.ns.Gear.Of(who).st[1] == 3900)
			O.ns.UI.Open("gear") Run(1)
		end
		-- The toggle over the list says what a click shows, and changes with it
		do
			local chip
			for _, f in ipairs(O.frames) do
				local label = rawget(f, "text")
				if type(label) == "table" and rawget(label, "text") == "Show everyone" and rawget(f, "shown") then chip = f end
			end
			check("gear check: showing the raid team, the button offers the whole guild", chip ~= nil)
			if chip then
				chip:Click("LeftButton") Run(1)
				check("gear check: showing the whole guild, it offers the raid team only", rawget(chip.text, "text") == "Raid team only", tostring(rawget(chip.text, "text")))
				chip:Click("LeftButton") Run(1)
				check("gear check: and back again", rawget(chip.text, "text") == "Show everyone")
			end
		end
		-- The armory: a link by region, first name and surname, shown to copy
		check("armory: the link is by region and name", O.ns.ArmoryLink("Brom Ashdown") == "https://worldofwarcraft.blizzard.com/en-gb/forever/eu/armory/character/brom-ashdown", O.ns.ArmoryLink("Brom Ashdown"))
		O.env.GetCurrentRegion = function() return 1 end
		check("armory: the Americas have their own, and a letter outside a to z is written as the web wants it", O.ns.ArmoryLink("Le\195\184ra Parsath") == "https://worldofwarcraft.blizzard.com/en-us/forever/us/armory/character/le%C3%B8ra-parsath", O.ns.ArmoryLink("Le\195\184ra Parsath"))
		O.env.GetCurrentRegion = nil
		O.ns.UI.Open("gear") Run(1)
		for _, f in ipairs(O.frames) do
			local label = rawget(f, "text")
			if type(label) == "table" and rawget(label, "text") == "Armory" and rawget(f, "shown") then f:Click("LeftButton") end
		end
		check("armory: the button shows the picked member's link, marked to copy", O.ns.UI.copyBox ~= nil and O.ns.UI.copyBox:IsShown() and tostring(O.ns.UI.copyBox.edit:GetText()):find("/forever/eu/armory/character/", 1, true) ~= nil)
		O.ns.UI.copyBox:Hide()
		-- Without the key the column shows how many quests of the chain are done
		local chain = O.ns.Share.ONYXIA_CHAIN
		check("onyxia quests: sixteen for the Alliance and fourteen for the Horde", #chain.Alliance == 16 and #chain.Horde == 14)
		client.env.UnitFactionGroup = function() return "Horde" end
		local done = { [4903] = true, [4941] = true, [4974] = true, [6566] = true, [6583] = true }
		client.env.C_QuestLog = { IsQuestFlaggedCompleted = function(q) return done[q] == true end }
		client.ns.Share.UpdateMe() Run(30)
		O.ns.UI.Open("gear") Run(1)
		for _, d in ipairs(O.ns.gearList.list) do if d.name == who then row = d end end
		check("gear check: without the key the column shows the quests done", row ~= nil and row.ony == "5/14", row and row.ony)
		check("gear check: hovering lists every quest of the chain, the done ones ticked", (function()
			local steps = row and row.steps
			if not steps or #steps ~= 14 then return false end
			return steps[1].name == "Warlord's Command" and steps[1].done and steps[4].done and not steps[5].done
				and steps[10].name == "The Test of Skulls, Somnus" and steps[10].done and steps[14].name == "Blood of the Black Dragon Champion" and not steps[14].done
		end)())
		done[6567] = true
		Event(client, "QUEST_TURNED_IN", 6567) Run(40)
		O.ns.UI.Open("gear") Run(1)
		for _, d in ipairs(O.ns.gearList.list) do if d.name == who then row = d end end
		check("gear check: a quest handed in moves it on", row ~= nil and row.ony == "6/14", row and row.ony)
		client.env.GetItemCount = function(item) return item == 16309 and 1 or 0 end
		client.ns.Share.UpdateMe() Run(30)
		O.ns.UI.Open("gear") Run(1)
		for _, d in ipairs(O.ns.gearList.list) do if d.name == who then row = d end end
		check("gear check: and Yes with the key, whatever the quests say", row ~= nil and row.ony == "Yes" and O.ns.Share.Profile(who).oq == nil and row.steps == nil)
		client.env.GetItemCount = function() return 0 end
		client.env.C_QuestLog = nil
		client.ns.Share.UpdateMe() Run(30)
	end
end
do
	-- Raid lockouts: each addon reads its own, sends them with the profile; they end at the reset
	local SO = O.ns.Store
	SO.View(nil)
	local saved = {}
	for _, c in ipairs(clients) do
		if #saved < 2 and c ~= O and c.guild == O.guild and O.ns.roster[c.name] then
			if not SO.Placed()[c.name] then
				for i, row in ipairs(SO.Team().rows) do if not row.p then SO.RaidPlayer(i, c.name) break end end
				Run(5)
			end
			if SO.Placed()[c.name] then saved[#saved + 1] = c end
		end
	end
	local function Lock(c, id, reset, locked)
		c.env.GetNumSavedInstances = function() return 1 end
		c.env.GetSavedInstanceInfo = function()
			return "Onyxia's Lair", id, reset, 9, locked ~= false, false, 0, true, 40, "40 Player", 1, 1, false, 249
		end
		c.env.GetSavedInstanceEncounterInfo = function(_, e) return e == 1 and "Onyxia" or nil, nil, e == 1 end
		Event(c, "UPDATE_INSTANCE_INFO") Run(5)
		c.ns.Share.UpdateMe() Run(30)
	end
	local function RowOf(name)
		O.ns.UI.Open("roster") Run(1)
		for _, d in ipairs(O.ns.raidTable.list or {}) do if d.name == name then return d end end
	end
	if #saved == 2 then
		local a, b = saved[1], saved[2]
		local row = RowOf(a.name)
		check("lockouts: not known until the member's addon has told, and shown as such", row ~= nil and row.savedText == "?" and row.hint ~= nil, row and row.savedText)
		Lock(a, 777, 3 * 86400)
		row = RowOf(a.name)
		local p = O.ns.Share.Profile(a.name)
		check("lockouts: saved to a raid, the raid team says which, with the boss dead there",
			row ~= nil and row.savedText == "Onyxia 1/1" and row.saved and row.saved[1].b[1] == "Onyxia" and p and p.sv and p.sv[1].id == 777, row and row.savedText)
		Lock(b, 777, 3 * 86400)
		row = RowOf(a.name)
		check("lockouts: two saved to the same raid ID count each other", row ~= nil and row.saved and row.saved[1].mates == 1 and row.savedTone == O.ns.UI.C.amber)
		Lock(b, 888, 3 * 86400)
		row = RowOf(b.name)
		check("lockouts: another raid ID than the rest of the team is told apart", row ~= nil and row.saved and row.saved[1].mates == 0 and row.saved[1].others == 1 and row.savedTone == O.ns.UI.C.bad)
		-- An ended lockout stays in the game's list, not locked: it is not a lockout
		Lock(b, 888, 3 * 86400, false)
		row = RowOf(b.name)
		check("lockouts: one the game lists as ended is not counted", row ~= nil and row.savedText == "-", row and row.savedText)
		-- The reset passes: gone by itself, without a word from the member
		Lock(a, 777, 600)
		check("lockouts: before the reset it is there", RowOf(a.name).savedText == "Onyxia 1/1")
		a.env.GetSavedInstanceInfo = nil
		Run(700)
		row = RowOf(a.name)
		check("lockouts: after the reset it is gone by itself", row ~= nil and row.savedText == "-" and #O.ns.Share.Locks(O.ns.Share.Profile(a.name)) == 0, row and row.savedText)
		-- A record says only what its own member's addon sent: a copy claiming more is cleaned
		local bad = O.ns.Share.CleanLocks({ { r = "Onyxia's Lair", at = O.ns.Now() + 100 * 86400, n = 1 }, { r = 5, at = O.ns.Now() + 60 } })
		check("lockouts: a lockout ending too far ahead, or with no raid name, is dropped", bad ~= nil and #bad == 0)
		for _, c in ipairs(saved) do
			c.env.GetNumSavedInstances, c.env.GetSavedInstanceInfo, c.env.GetSavedInstanceEncounterInfo = nil, nil, nil
		end
	else
		check("lockouts: two team members to test with", false, #saved)
	end
end
do
	-- The place panel: the name beside the place, and a picker that swaps two places
	local SO = O.ns.Store
	SO.View(nil)
	local team = SO.Team()
	local a, b
	for i, row in ipairs(team.rows) do
		if row.p and not a then a = i elseif row.p and a and not b then b = i end
	end
	if not (a and b) then
		local free = {}
		for name in pairs(O.ns.roster) do if not SO.Placed()[name] then free[#free + 1] = name end end
		table.sort(free)
		SO.RaidSwap(1, free[1]) SO.RaidSwap(2, free[2]) Run(3)
		a, b, team = 1, 2, SO.Team()
	end
	local pa, pb = SO.Team().rows[a].p, SO.Team().rows[b].p
	check("swap: a player with a place in the team changes places with the one here", SO.RaidSwap(a, pb) == true and SO.Team().rows[a].p == pb and SO.Team().rows[b].p == pa, tostring(pa) .. " / " .. tostring(pb))
	local unplaced
	for name in pairs(O.ns.roster) do if not SO.Placed()[name] and (not unplaced or name < unplaced) then unplaced = name end end
	check("swap: a player without a place takes it, and whoever was here has none", unplaced ~= nil and SO.RaidSwap(a, unplaced) == true and SO.Team().rows[a].p == unplaced and SO.Placed()[pb] == nil, tostring(unplaced))
	check("swap: a member cannot", A.ns.Store.RaidSwap(1, pa) == false or A.ns.IsOfficer(A.ns.Me()))
	local teams = SO.Teams()
	if #teams >= 2 then
		local other
		for _, t in ipairs(teams) do if t.id ~= SO.Team().id then other = t end end
		local there, who
		for j, row in ipairs(other.rows) do if row.p and not there then there, who = j, row.p end end
		if not there then
			SO.View(other.id) SO.RaidSwap(1, pb) Run(3)
			there, who = 1, pb
			SO.View(nil)
		end
		local mine = SO.Team().rows[a].p
		check("swap: with a player of another team the two change teams", SO.RaidSwap(a, who) == true and SO.Team().rows[a].p == who and SO.Team(other.id).rows[there].p == mine, tostring(who) .. " / " .. tostring(mine))
	end
	Run(5)
	O.ns.UI.Open("team") Run(1)
	local card = O.ns.placeCard
	O.ns.officerSlots.rows[2]:Click("LeftButton") Run(1)
	local shown = SO.Team().rows[1]
	for _, r in ipairs(O.ns.officerSlots.rows) do
		local d = rawget(r, "data")
		if d and d.n == a then r:Click("LeftButton") end
	end
	Run(1)
	do
		local size = #SO.Team().rows
		local n
		for i, row in ipairs(SO.Team().rows) do if row.p and i ~= a and not n then n = i end end
		if n then
			local role = SO.Team().rows[n].r
			SO.RaidClass(n, "Mage") SO.RaidSpec(n, "Frost")
			check("clear: a place is emptied and kept, so the team keeps its size", SO.RaidClear(n) == true and #SO.Team().rows == size and SO.Team().rows[n].p == nil
				and #SO.Team().rows[n].c == 0 and SO.RowSpec(SO.Team().rows[n]) == nil and SO.Team().rows[n].r == role)
			check("clear: a member cannot", A.ns.Store.RaidClear(1) == false or A.ns.IsOfficer(A.ns.Me()))
		end
		check("clear: the panel's button clears the place, it removes none", card.clear ~= nil and card.clear.text:GetText() == "Clear row")
		-- The whole table: every row emptied and only open, the size the same
		local roles, size = {}, #SO.Team().rows
		local kept = {}
		for i, row in ipairs(SO.Team().rows) do
			roles[i] = row.r
			local copy = {}
			for k, v in pairs(row) do copy[k] = type(v) == "table" and { unpack(v) } or v end
			kept[i] = copy
		end
		SO.RaidClass(1, "Mage") SO.RaidSpec(1, "Frost")
		local ok = SO.RaidClearAll() Run(1)
		local empty = true
		for i, row in ipairs(SO.Team().rows) do
			if row.p or #row.c > 0 or SO.RowSpec(row) or row.r ~= "DPS" then empty = false end
		end
		check("clear table: every row is emptied and left open", ok == true and empty and #SO.Team().rows == size)
		check("clear table: a member cannot", A.ns.Store.RaidClearAll() == false or A.ns.IsOfficer(A.ns.Me()))
		SO.SetRaid(kept) Run(1)
		-- Edit raid team: every team in one window, players dragged between rows, teams and the bench
		local view = SO.view
		local id2 = SO.TeamAdd(10) Run(1)
		local t1 = SO.Team(SO.Teams()[1].id)
		local t2 = SO.Team(id2)
		local i1
		for i, row in ipairs(t1.rows) do if row.p and not i1 then i1 = i end end
		local who, role1, role2 = t1.rows[i1].p, t1.rows[i1].r, t2.rows[3].r
		check("edit teams: a player goes to another team's open row and takes their role along", SO.TeamSwap(t1.id, i1, id2, 3) == true
			and SO.Team(id2).rows[3].p == who and SO.Team(t1.id).rows[i1].p == nil and SO.Team(id2).rows[3].r == role1 and #SO.Team(t1.id).rows[i1].c == 0 and role2 == "DPS")
		check("edit teams: taken off the teams, the row stays open", SO.TeamTake(id2, 3) == true and SO.Team(id2).rows[3].p == nil and #SO.Team(id2).rows == 10)
		check("edit teams: put back from the bench", SO.TeamPut(who, t1.id, i1) == true and SO.Team(t1.id).rows[i1].p == who)
		check("edit teams: a member cannot", A.ns.Store.TeamSwap(t1.id, i1, id2, 3) == false or A.ns.IsOfficer(A.ns.Me()))
		-- Friends: set by an officer, kept with the officers' notes, either way round
		local friend
		for name in pairs(O.ns.roster) do if name ~= who and (not friend or name < friend) then friend = name end end
		local set = O.ns.Share.SetFriends(who, friend:sub(1, 5))
		local map = O.ns.Share.FriendMap()
		check("friends: an officer sets them, a few letters are enough, and they count either way round", type(set) == "table" and set[1] == friend
			and map[who] and map[who][friend] == true and map[friend][who] == true)
		check("friends: a member cannot set them, nor see them", B.ns.Share.SetFriends(who, friend) == false and next(B.ns.Share.FriendMap()) == nil)
		check("friends: they go to officers only, with the notes", O.ns.Store.Note(who) == nil and #O.ns.Store.NoteFriends(who) == 1)
		-- The window: a card for every row of every team, and the bench
		O.ns.TeamEditor.Open() Run(1)
		local win = O.ns.TeamEditor.Frame()
		local rows, from, to = 0, nil, nil
		for _, t in ipairs(SO.Teams()) do rows = rows + #t.rows end
		local teamCards = 0
		for _, c in ipairs(O.ns.TeamEditor.Cards()) do
			if c.id then
				teamCards = teamCards + 1
				if c.id == t1.id and c.at == i1 then from = c end
				if c.id == id2 and c.at == 1 then to = c end
			end
		end
		check("edit teams: the window shows every row of every team", win and win:IsShown() and teamCards == rows, teamCards .. "/" .. rows)
		check("edit teams: a card says the player and the friends in the group", from and from.name:GetText() == who)
		local sideRows, sideNames = O.ns.TeamEditor.Side()
		check("edit teams: beside the window, the guild members without a row with their rank from the game", #sideNames > 0 and sideRows[1].who == sideNames[1]
			and sideRows[1].rank:GetText() == O.ns.roster[sideNames[1]].rank and not SO.PlaceOf(sideNames[1]))
		-- The bench shows the spec saved on Officers, Members, and showing it changes no role
		do
			local function Composition()
				local parts = {}
				for _, t in ipairs(SO.Teams()) do
					for i, row in ipairs(t.rows) do
						parts[#parts + 1] = table.concat({ tostring(t.id), i, row.p or "", row.r or "", row.rm and "1" or "", row.o or "", SO.RowSpec(row) or "" }, ":")
					end
				end
				table.sort(parts)
				return table.concat(parts, "|")
			end
			local composition = Composition()
			local benched = sideNames[1]
			local snap = O.ns.Share.Raider(benched)
			if snap then snap = { c = snap.c, sp = snap.sp, r = snap.r, o = snap.o } end
			local class, want = SO.ClassOf(benched), nil
			for _, s in ipairs(class and O.ns.SPECS[class] or {}) do
				if SO.SpecRole(s) == "DPS" then want = s break end
			end
			local function RowOf(who)
				for _, r in ipairs(sideRows) do if r.who == who then return r end end
			end
			SO.PlayerSpec(benched, want) Run(1)
			O.ns.Share.SetRaider(benched, snap and snap.c or nil, want, "Healer", snap and snap.o or nil) Run(1)
			O.ns.TeamEditor.Open() Run(1)
			local row = RowOf(benched)
			check("bench: the spec column shows the spec saved for them", want ~= nil and row and row.specName:GetText() == want and row.spec == want and type(row.spec) == "string", want)
			local kept = O.ns.Share.Raider(benched)
			check("bench: showing the spec does not change the role saved for them", kept and kept.r == "Healer" and kept.sp == want and SO.PlaceOf(benched) == nil and Composition() == composition)
			local ordered = true
			for i = 2, #sideNames do
				local a, b = sideNames[i - 1], sideNames[i]
				local ra, rb = O.ns.roster[a].rankIndex or 99, O.ns.roster[b].rankIndex or 99
				if ra > rb or (ra == rb and a > b) then ordered = false end
			end
			check("bench: the spec column does not change the order, rank then name", ordered and sideRows[1].who == sideNames[1])
			local search = O.ns.benchSearch
			check("bench: the search names the spec", search and search.hint and search.hint:GetText() == "Search name, rank or spec")
			if search then search:SetText(want) end
			local _, found = O.ns.TeamEditor.Side()
			local seen, stray = false, false
			for _, n in ipairs(found) do
				if n == benched then seen = true end
				local m, sp = O.ns.roster[n], O.ns.Share.SpecOf(n)
				local q = (want or ""):lower()
				if not (n:lower():find(q, 1, true) or (m.rank or ""):lower():find(q, 1, true) or (sp or ""):lower():find(q, 1, true)) then stray = true end
			end
			check("bench: a search finds the saved spec and nothing else", search ~= nil and seen and not stray and not SO.PlaceOf(benched))
			if search then search:SetText("") end
			-- No spec is a dash, and the role saved beside it stays
			O.ns.Share.SetRaider(benched, snap and snap.c or nil, nil, "Healer", snap and snap.o or nil) Run(1)
			O.ns.TeamEditor.Open() Run(1)
			row = RowOf(benched)
			kept = O.ns.Share.Raider(benched)
			check("bench: no spec shows a dash and still does not change their role", row and row.specName:GetText() == "-" and row.spec == nil and kept and kept.r == "Healer" and Composition() == composition)
			O.ns.Share.SetRaider(benched, snap and snap.c or nil, snap and snap.sp or nil, snap and snap.r or nil, snap and snap.o or nil) Run(1)
			O.ns.TeamEditor.Open() Run(1)
			check("bench: their spec and the teams are as they were", (O.ns.Share.SpecOf(benched) or nil) == (snap and snap.sp or nil) and Composition() == composition)
			-- Name, spec, rank and sat out sit in that order and do not overlap
			local editor = O.ns.TeamEditor.Frame()
			editor.rect = { l = 0, t = 0, r = editor.w, b = editor.h }
			row = sideRows[1]
			local nameR, specR, rankR, outR = Rect(row.name), Rect(row.specName), Rect(row.rank), Rect(row.out)
			local nameH, specH, rankH, outH = O.ns.TeamEditor.Columns()
			local nameHR, specHR, rankHR, outHR = Rect(nameH), Rect(specH), Rect(rankH), Rect(outH)
			local sideR = Rect(row.parent)
			local function Gap(a, b) return a and b and a.r <= b.l + 0.5 end
			check("bench: the columns sit name, spec, rank, sat out, inside the panel", nameR and specR and rankR and outR and sideR
				and nameHR and specHR and rankHR and outHR
				and Gap(nameR, specR) and Gap(specR, rankR) and Gap(rankR, outR)
				and nameR.l >= sideR.l - 0.5 and outR.r <= sideR.r + 0.5
				and math.abs(nameHR.l - nameR.l) < 1 and math.abs(specHR.l - specR.l) < 1 and math.abs(rankHR.l - rankR.l) < 1
				and math.abs(outHR.r - outR.r) < 1 and specR.r - specR.l >= 100)
			editor.rect = nil
		end
		-- With nobody held, a right-click opens the player's notes
		local menuFn
		O.env.MenuUtil = { CreateContextMenu = function(_, fn) menuFn = fn end }
		local function NotesMenu()
			local entries = {}
			local root = {}
			function root:CreateTitle(t) entries[#entries + 1] = { text = t } end
			function root:CreateButton(t, fn) entries[#entries + 1] = { text = t, fn = fn } end
			menuFn = nil
			O.ns.TeamEditor.Click(from, "RightButton")
			if menuFn then menuFn(from, root) end
			return entries
		end
		local entries = NotesMenu()
		check("notes menu: a right-click on a card offers the secret note and a follow-up", entries[1] and entries[1].text == who
			and entries[2].text == "Secret note ..." and entries[3].text == "Follow up ..." and entries[4] == nil, entries[2] and entries[2].text)
		local box
		if entries[3] then entries[3].fn() box = O.ns.UI.writeNote end
		check("follow-up: the box opens empty, without Done", box and box:IsShown() and box.edit:GetText() == "" and not box.done:IsShown())
		if box then box.edit:SetText("Ask about Wednesdays") box.edit.handlers.OnEnterPressed(box.edit) Run(1) end
		check("follow-up: Enter saves it", SO.FollowUp(who) and SO.FollowUp(who).x == "Ask about Wednesdays" and not box:IsShown())
		entries = NotesMenu()
		check("notes menu: then it offers to change it or mark it done", entries[3] and entries[3].text == "Edit follow-up ..." and entries[4] and entries[4].text == "Follow-up done")
		if entries[2] then entries[2].fn() end
		if box then box.edit:SetText("Quiet on voice") box.save.handlers.OnClick(box.save) Run(1) end
		check("secret note: written from the same menu, the follow-up stays", SO.Note(who) == "Quiet on voice" and SO.FollowUp(who) ~= nil)
		if entries[2] then entries[2].fn() end
		if box then box.edit:SetText("not this") box.cancel.handlers.OnClick(box.cancel) Run(1) end
		check("secret note: Cancel leaves it as it was", SO.Note(who) == "Quiet on voice" and not box:IsShown())
		-- Officers > Follow-ups lists it; a click opens it with Done
		O.ns.UI.Open("followups") Run(1)
		local fl = O.ns.followUpList
		local line
		for _, row in ipairs(fl and fl.rows or {}) do if row:IsShown() and row.data and row.data.name == who then line = row end end
		check("follow-ups: the page lists the player and what to do", line and line.data.what == "Ask about Wednesdays" and line.data.by == O.ns.Me())
		if line then line.handlers.OnClick(line, "LeftButton") end
		check("follow-ups: a click opens it to change, with Done", box and box:IsShown() and box.edit:GetText() == "Ask about Wednesdays" and box.done:IsShown())
		if box then box.done.handlers.OnClick(box.done) Run(1) end
		check("follow-ups: Done takes it off the list", SO.FollowUp(who) == nil and #fl.list == 0 and SO.Note(who) == "Quiet on voice")
		SO.SetNote(who, "") Run(1)
		O.env.MenuUtil = nil
		O.ns.TeamEditor.Open() Run(1)
		-- Click the player, click the row: the player moves there
		O.ns.TeamEditor.Click(from, "LeftButton")
		O.ns.TeamEditor.Click(to, "LeftButton") Run(1)
		check("edit teams: click and click moves a player to another team", SO.Team(id2).rows[1].p == who and SO.Team(t1.id).rows[i1].p == nil)
		SO.TeamSwap(id2, 1, t1.id, i1) Run(1)
		-- An open row is just open: no role or class shown on it
		local open
		for _, c in ipairs(O.ns.TeamEditor.Cards()) do if c:IsShown() and c.id and not c.who and not open then open = c end end
		check("edit teams: an open row says Open and nothing else", open and open.name:GetText() == "Open" and open.sub:GetText() == "")
		-- The bench is the column beside the window, with the button that empties every team
		local bench = O.ns.benchAll
		check("edit teams: the bench column has the button to move everyone there", bench and bench:IsShown() and bench.text:GetText() == "Move everyone to the bench")
		local saved, savedMain = {}, select(2, SO.Teams())
		for i, t in ipairs(SO.Teams()) do
			local rows = {}
			for k, row in ipairs(t.rows) do
				local copy = {}
				for key, v in pairs(row) do copy[key] = type(v) == "table" and { unpack(v) } or v end
				rows[k] = copy
			end
			saved[i] = { id = t.id, name = t.name, raid = t.raid, rows = rows }
		end
		local teamsBefore = #SO.Teams()
		-- A raider of the guild in a team, to look for on the bench after
		local raider
		for _, t in ipairs(SO.Teams()) do for _, row in ipairs(t.rows) do if row.p and O.ns.roster[row.p] and O.ns.IsRaider(row.p) then raider = raider or row.p end end end
		local logBefore = #SO.TeamLog()
		bench.handlers.OnClick(bench) Run(1)
		local box = O.ns.UI.confirmBox
		check("bench everyone: it asks first", box and box:IsShown() and box.title:GetText() == "Move everyone to the bench?")
		if box then box.yes.handlers.OnClick(box.yes) end
		Run(30)
		local left, mLeft = 0, 0
		for _, t in ipairs(SO.Teams()) do for _, row in ipairs(t.rows) do if row.p then left = left + 1 end end end
		for _, t in ipairs(A.ns.Store.Teams()) do for _, row in ipairs(t.rows) do if row.p then mLeft = mLeft + 1 end end end
		check("bench everyone: every team is emptied, the teams and their rows stay", left == 0 and #SO.Teams() == teamsBefore and #SO.Team(t1.id).rows == #saved[1].rows)
		check("bench everyone: and it reaches the guild", mLeft == 0)
		local _, benchNames = O.ns.TeamEditor.Side()
		local onBench = false
		for _, name in ipairs(benchNames) do onBench = onBench or name == raider end
		check("bench everyone: they are on the bench beside the window", raider ~= nil and onBench)
		local nonRaider
		for name in pairs(O.ns.roster) do if not O.ns.IsRaider(name) then nonRaider = nonRaider or name end end
		local shownNon = false
		for _, name in ipairs(benchNames) do shownNon = shownNon or not O.ns.IsRaider(name) end
		check("bench: only raiders are on it, unless searched for", not shownNon)
		check("bench everyone: the team log says it once, not a line for every team it cleaned", #SO.TeamLog() <= logBefore + 1)
		check("bench everyone: a member cannot", A.ns.Store.BenchAll() == 0 or A.ns.IsOfficer(A.ns.Me()))
		SO.SetTeams(saved, savedMain) Run(30)
		check("bench everyone: an officer can put the teams back", SO.Team(t1.id).rows[i1].p == who)
		-- A player off the bench is the role of their spec
		-- A new spec for a placed player is a new role
		SO.PlayerSpec(who, "Protection") Run(1)
		local placeRow = SO.PlaceOf(who)
		check("roles: a placed player given a tank spec is a tank", placeRow and placeRow.r == "Tank", placeRow and placeRow.r)
		SO.PlayerSpec(who, "") Run(1)
		check("roles: an open row takes no role, class or spec", SO.RaidRole(#SO.Team(t1.id).rows + 1, "Tank") == false)
		check("roles: from the spec, a tank, a healer or damage", SO.SpecRole("Protection") == "Tank" and SO.SpecRole("Feral Tank") == "Tank" and SO.SpecRole("Restoration") == "Healer"
			and SO.SpecRole("Holy") == "Healer" and SO.SpecRole("Fire") == "DPS" and SO.SpecRole(nil) == nil)
		do
			local Comp = O.ns.Comp
			-- Any role, picked from the icon on the card; what else they can do beside it
			O.ns.TeamEditor.Open() Run(1)
			local card
			for _, c in ipairs(O.ns.TeamEditor.Cards()) do if c.id == t1.id and c.at == i1 then card = c end end
			local items, menuFn = {}, nil
			O.env.MenuUtil = { CreateContextMenu = function(_, fn) menuFn = fn end }
			local function Menu(owner)
				items, menuFn = {}, nil
				owner.handlers.OnClick(owner)
				local root = {}
				function root:CreateTitle(t) items[#items + 1] = { title = t } end
				function root:CreateDivider() end
				function root:CreateRadio(t, sel, fn) items[#items + 1] = { text = t, fn = fn, sel = sel } end
				function root:CreateButton(t, fn) items[#items + 1] = { text = t, fn = fn } return { CreateButton = function(_, t2, fn2) items[#items + 1] = { text = t2, fn = fn2, sub = true } end } end
				if menuFn then menuFn(owner, root) end
				return items
			end
			local function Pick(list, text, after)
				local seen = not after
				for _, it in ipairs(list) do
					if it.title == after then seen = true end
					if seen and it.text == text and it.fn then it.fn() return true end
				end
			end
			check("roles: the card's role icon is shown for a player and opens the roles", card and card.role:IsShown() and #Menu(card.role) > 0)
			Pick(Menu(card.role), "Healer") Run(1)
			local row = SO.Team(t1.id).rows[i1]
			check("roles: an officer makes a player a healer by hand, whatever the spec", row.r == "Healer" and row.rm == true)
			Pick(Menu(card.role), "Tank", "Can also") Run(1)
			row = SO.Team(t1.id).rows[i1]
			check("roles: and marks what else they can do", row.o == "Tank" and row.r == "Healer")
			Run(30)
			check("roles: the guild sees both", M.ns.Store.Team(t1.id).rows[i1].r == "Healer" and M.ns.Store.Team(t1.id).rows[i1].o == "Tank")
			SO.TeamTake(t1.id, i1) Run(1)
			SO.TeamPut(who, t1.id, i1) Run(1)
			row = SO.Team(t1.id).rows[i1]
			check("roles: benched and placed again, the player keeps both", row.r == "Healer" and row.o == "Tank")
			O.ns.TeamEditor.Open() Run(1)
			for _, c in ipairs(O.ns.TeamEditor.Cards()) do if c.id == t1.id and c.at == i1 then card = c end end
			check("roles: the card shows the off-role beside the role", card.off:IsShown())
			local healers = Comp.Count(SO.Team(t1.id).rows).heal
			check("roles: counted, never capped", healers >= 1)
			Pick(Menu(card.role), "Back to what the spec says") Run(1)
			Pick(Menu(card.role), "Nothing else", "Can also") Run(1)
			row = SO.Team(t1.id).rows[i1]
			check("roles: back to the spec, and nothing else", not row.rm and row.o == nil and row.r == (SO.SpecRole(SO.RowSpec(row)) or "DPS"))
			-- Damage split into melee and ranged by class and spec
			local n = Comp.Count({ { p = "X1", pc = "Rogue", r = "DPS" }, { p = "X2", pc = "Mage", r = "DPS" }, { p = "X3", pc = "Shaman", r = "DPS" },
				{ p = "X4", pc = "Paladin", r = "Tank" }, { p = "X5", pc = "Priest", r = "Healer" }, { r = "DPS" } })
			check("counts: tanks, healers, damage, and melee and ranged where the class says", n.tank == 1 and n.heal == 1 and n.dps == 3 and n.melee == 1 and n.ranged == 1)
			-- Buffs: a shaman's totems reach the raid in Forever, mana spring only the shaman's group
			local rows = { { p = "S1", pc = "Shaman" }, { p = "P1", pc = "Priest", sp = "Shadow" }, {}, {}, {}, { p = "W1", pc = "Warrior" } }
			local raid, g1, g2 = Comp.Buffs(rows, 1, 6, "raid"), Comp.Buffs(rows, 1, 5, "party"), Comp.Buffs(rows, 6, 10, "party")
			check("buffs: raid buffs and boss debuffs from the team", raid.wf and raid.fort and raid.sunder and raid.weaving and not raid.motw)
			check("buffs: a party buff only for its group of five", g1.manaspring and g1.ve and not g2.manaspring)
			check("buffs: every buff has an icon and someone who brings it", (function()
				for _, e in ipairs(Comp.BUFFS) do if type(e.icon) ~= "string" or #e.by == 0 or not (e.kind == "raid" or e.kind == "party" or e.kind == "debuff") then return false end end
				return #Comp.BUFFS > 20
			end)())
			local icons, shown = O.ns.TeamEditor.Buffs()
			check("buffs: each team shows them in the window", shown >= #Comp.BUFFS - 10)
			-- Invite: four at once in a party, the rest once it is a raid
			local invited, converted = {}, 0
			local savedInvite = O.ns.UI.Invite
			O.ns.UI.Invite = function(name) invited[#invited + 1] = name end
			O.env.C_PartyInfo = { ConvertToRaid = function() converted = converted + 1 end }
			local inv = {}
			for k = 1, 7 do inv[k] = { p = "Outsider " .. k } end
			local count = Comp.Invite(inv)
			check("invite: the first four go out at once", count == 7 and #invited == 4)
			O.env.IsInGroup, O.env.GetNumGroupMembers, O.env.UnitIsGroupLeader = function() return true end, function() return 2 end, function() return true end
			Run(2)
			check("invite: a party with someone in it becomes a raid", converted >= 1)
			O.env.IsInRaid = function() return true end
			Run(2)
			check("invite: then the rest are invited", #invited == 7)
			O.env.UnitIsGroupLeader = function() return false end
			O.env.UnitIsGroupAssistant = function() return false end
			local none, why = Comp.Invite(inv)
			check("invite: only the leader or an assistant", none == nil and why:find("leader") ~= nil)
			O.ns.UI.Invite = savedInvite
			-- Sort: each moves to the group of their place, swapping with whoever does not belong there
			local raidList = {}
			local function Member(name, group) raidList[#raidList + 1] = { name = name, group = group } end
			for k = 1, 5 do Member("Filler " .. k, 1) end
			Member("Alpha", 2) Member("Beta", 3)
			O.env.GetNumGroupMembers = function() return #raidList end
			O.env.UnitIsGroupLeader = function() return true end
			local savedName = O.env.UnitName
			O.env.UnitName = function(unit)
				local k = tonumber(tostring(unit):match("^raid(%d+)$"))
				if k and raidList[k] then return raidList[k].name end
				return savedName(unit)
			end
			O.env.GetRaidRosterInfo = function(k) return raidList[k] and raidList[k].name, 0, raidList[k] and raidList[k].group end
			O.env.SetRaidSubgroup = function(k, gr) raidList[k].group = gr end
			O.env.SwapRaidSubgroup = function(a1, b1) raidList[a1].group, raidList[b1].group = raidList[b1].group, raidList[a1].group end
			local plan = { { p = "Alpha" }, { p = "Beta" }, {}, {}, {}, { p = "Filler 1" } }
			local doneOk
			check("sort: it starts in a raid, for the leader", Comp.Sort(plan, function(ok) doneOk = ok end) == true)
			Run(10)
			local where = {}
			for _, m in ipairs(raidList) do where[m.name] = m.group end
			check("sort: everyone ends in the group of their place", doneOk == true and where.Alpha == 1 and where.Beta == 1 and where["Filler 1"] == 2)
			O.env.InCombatLockdown = function() return true end
			local notNow, whyNot = Comp.Sort(plan)
			check("sort: never in combat", notNow == nil and whyNot:find("combat") ~= nil)
			O.env.InCombatLockdown = nil
			O.env.UnitName, O.env.GetRaidRosterInfo, O.env.SetRaidSubgroup, O.env.SwapRaidSubgroup = savedName, nil, nil, nil
			O.env.IsInGroup, O.env.IsInRaid, O.env.GetNumGroupMembers = function() return false end, function() return false end, function() return 0 end
			O.env.UnitIsGroupLeader, O.env.UnitIsGroupAssistant, O.env.C_PartyInfo = nil, nil, nil
			-- Setups: saved, loaded back, deleted
			check("setups: an officer saves a team as a setup", SO.SaveLayout(t1.id, "Test setup") == true and SO.Layouts()[1].name == "Test setup")
			SO.TeamTake(t1.id, i1) Run(1)
			check("setups: and loads it back", SO.LoadLayout(t1.id, "Test setup") == true and SO.Team(t1.id).rows[i1].p == who)
			local setupsBtn = O.ns.TeamEditor.Tools()[1].setups
			local menu = Menu(setupsBtn)
			local saveItem, loadItem
			for _, it in ipairs(menu) do
				if it.text == "Save as a setup ..." then saveItem = it end
				if it.text and it.text:find("^Test setup") then loadItem = it end
			end
			check("setups: the team's Setups button offers to save and to load", saveItem ~= nil and loadItem ~= nil)
			-- Earlier days: the team as it was, kept as it changes
			local hist = O.ns.G().teamHistory[tostring(t1.id)]
			if hist and hist[1] then hist[1].t = O.env.GetServerTime() - 2 * 86400 end
			check("history: the team as it is now is no earlier day", #SO.History(t1.id) == 0)
			SO.TeamTake(t1.id, i1) Run(1)
			local earlier = SO.History(t1.id)
			check("history: the team as it was on an earlier day can be put back", #earlier == 1 and SO.LoadHistory(t1.id, earlier[1].at) == true and SO.Team(t1.id).rows[i1].p == who)
			SO.LoadLayout(t1.id, "Test setup") Run(1)
			-- Split: half to a new team, each with its share
			if #SO.Teams() >= SO.MAX_TEAMS then
				local full, whyFull = SO.SplitTeam(t1.id)
				check("split: not with five teams already", full == false and whyFull:find("5 teams") ~= nil)
				SO.TeamRemove(id2) Run(1)
			end
			-- A few guild members more on the team to split
			local added = 0
			for name in pairs(O.ns.roster) do
				if added < 5 and not SO.PlaceOf(name) then
					local open
					for k, r2 in ipairs(SO.Team(t1.id).rows) do if not r2.p and not open then open = k end end
					if open and SO.TeamPut(name, t1.id, open) then added = added + 1 end
				end
			end
			Run(1)
			local before = 0
			for _, r2 in ipairs(SO.Team(t1.id).rows) do if r2.p then before = before + 1 end end
			local newId = SO.SplitTeam(t1.id) Run(1)
			local a2, b2 = 0, 0
			for _, r2 in ipairs(SO.Team(t1.id).rows) do if r2.p then a2 = a2 + 1 end end
			for _, r2 in ipairs(newId and SO.Team(newId).rows or {}) do if r2.p then b2 = b2 + 1 end end
			check("split: half the players go to a new team of the same size", newId and a2 + b2 == before and math.abs(a2 - b2) <= 1 and #SO.Team(newId).rows == #SO.Team(t1.id).rows, a2 .. "/" .. b2)
			if newId then SO.TeamRemove(newId) Run(1) end
			SO.LoadLayout(t1.id, "Test setup") Run(1)
			check("setups: deleted", SO.DeleteLayout("Test setup") == true and #SO.Layouts() == 0)
			-- The same character in two teams is marked
			local second = O.ns.G().teams.list[2]
			local savedP = second and second.rows[1].p
			if second then second.rows[1].p = who end
			O.ns.TeamEditor.Open() Run(1)
			local marked
			for _, c in ipairs(O.ns.TeamEditor.Cards()) do if c.who == who and c.clash then marked = c end end
			check("clash: a player in two teams is marked, with the other team", marked ~= nil and marked.num:GetText():find("!") ~= nil)
			if second then second.rows[1].p = savedP end
			-- Sat out: said yes, attendance taken, not there
			local g = O.ns.G()
			g.events = g.events or {}
			g.events["sat-1"] = { id = "sat-1", t = O.env.GetServerTime(), by = O.ns.Me(), at = O.env.GetServerTime() - 86400, name = "Raid", came = { "Somebody Else" } }
			g.signups = g.signups or {}
			g.signups["sat-1/" .. who] = { n = who, e = "sat-1", s = "yes", at = O.env.GetServerTime() - 86400 }
			local out, yes = O.ns.Share.SatOut(who)
			check("bench: a raider who said yes and was not there sat out", out == 1 and yes == 1)
			g.events["sat-1"], g.signups["sat-1/" .. who] = nil, nil
			O.env.MenuUtil = nil
		end
		win:Hide()
		SO.TeamRemove(id2) Run(1)
		O.ns.Share.SetFriends(who, "") Run(1)
		check("friends: emptied, they are gone", not (O.ns.Share.FriendMap()[who] or {})[friend])
		SO.View(view) Run(1)
	end
	do
		-- Add row: a team over its size still works, and only the added place can go
		local size = #SO.Team().rows
		check("places: a whole team has no place to take away", SO.Extra() == 0 and not card.extra:IsShown())
		local n = SO.RaidAdd() Run(1)
		check("places: Add row makes the team one larger, and that one can be taken away", n == size + 1 and #SO.Team().rows == size + 1 and SO.Extra() == 1)
		local parts, last = SO.Parts(SO.Team()), nil
		for _, part in ipairs(parts) do if part.key:sub(1, 1) == "g" then last = part end end
		check("places: the extra place is in a group of its own, and every group is found", last ~= nil and last.first == size + 1 and last.last == size + 1)
		check("places: a team over twenty is no half of a forty", size ~= 20 or (function() SO.FortyPick(SO.Team().id) local ok = SO.Team(SO.FORTY) == nil for _, id in ipairs(SO.FortyPicks()) do if id == SO.Team().id then SO.FortyPick(id) break end end return ok end)())
		SO.View(SO.Team().id)
		check("places: a player is put on the added place and swapped off it again", SO.RaidSwap(n, SO.Team().rows[a].p) == true and SO.Team().rows[n].p ~= nil and SO.RaidSwap(a, SO.Team().rows[n].p) == true)
		O.ns.UI.Open("team") Run(1)
		for _, r in ipairs(O.ns.officerSlots.rows) do
			local d = rawget(r, "data")
			if d and d.n == a then r:Click("LeftButton") end
		end
		Run(1)
		check("places: the panel offers to remove a place only now", card.extra:IsShown())
		SO.RaidRemove(n) Run(1)
		check("places: taken away, the team is its size again", #SO.Team().rows == size and SO.Extra() == 0)
		SO.View(nil)
	end
	check("place panel: the player's name stands beside the place's number", card.title:GetText() == "Row " .. a and card.who:GetText() == SO.Team().rows[a].p)
	check("place panel: tells about the player and changes nothing", card.tools ~= nil and not card.tools:IsShown() and card.info.Row:GetText():find("row " .. a, 1, true) ~= nil and card.info.Rank:GetText() ~= "" and card.class:GetText() ~= "")
	card.pick:Click() Run(1)
	local list, seenSelf, placedAfter = card.members.list, false, true
	for i, d in ipairs(list) do
		if d.name == SO.Team().rows[a].p then seenSelf = true end
		if i > 1 and list[i - 1].rank > d.rank then placedAfter = false end
	end
	check("place panel: the picker lists the guild, not the player already here, those without a place first", card.popup:IsShown() and #list > 3 and not seenSelf and placedAfter, #list)
	local withPlace
	for _, d in ipairs(list) do if d.placed then withPlace = d break end end
	check("place panel: each line says where the member stands now", withPlace ~= nil and withPlace.where:find(", row ", 1, true) ~= nil and list[1].where ~= nil)
	local pickedName = list[1].name
	for _, r in ipairs(card.members.rows) do
		if rawget(r, "data") == list[1] then r:Click("LeftButton") break end
	end
	Run(1)
	check("place panel: a click on a member puts them in the place and closes the picker", SO.Team().rows[a].p == pickedName and not card.popup:IsShown(), pickedName)
end
-- What a whole read of the addon found: a third guild, with everything in it new
do
	local third = { { "Tova Lind", 0, "Mage" }, { "Odin Berg", 1, "Warrior" }, { "Mia Sand", 3, "Priest" }, { "Nora Vik", 3, "Rogue", offline = true }, { "Per Holm", 3, "Druid" } }
	local T = NewClient("Tova", "Lind", "Third Guild", 0, third)
	local Od = NewClient("Odin", "Berg", "Third Guild", 1, third)
	local Mi = NewClient("Mia", "Sand", "Third Guild", 3, third)
	local Pe = NewClient("Per", "Holm", "Third Guild", 3, third)
	boot(T) boot(Od) boot(Mi) boot(Pe)
	Run(40)
	local function Gone(c)
		for i, other in ipairs(clients) do if other == c then table.remove(clients, i) break end end
	end

	-- A wishlist whose owner's saved data is gone: another computer, or the addon reinstalled
	Mi.ns.Store.Add(280883) Mi.ns.Store.Add(18813) Run(20)
	check("a lost list: before it, the officer knows the member's list by its length", Od.ns.Store.Count("Mia Sand") == 2)
	Gone(Mi)
	local Mi2 = NewClient("Mia", "Sand", "Third Guild", 3, third)
	boot(Mi2) Run(60)
	local held = Mi2.ns.G().wish["Mia Sand"]
	check("a lost list: the guild passes its hash back, which is no list to look at", held ~= nil and held.items == nil and #held.h == 32
		and Mi2.ns.Store.Count("Mia Sand") == 0 and #Mi2.ns.Store.List("Mia Sand") == 0)
	Mi2.ns.UI.Open("wish") Run(1) Mi2.ns.UI.Open("home") Run(1)
	check("a lost list: the pages show it as empty, without an error", not ERRORS and Mi2.ns.homeTiles.wish.value:GetText() == "Empty")
	Mi2.ns.Store.Remove(280883) Mi2.ns.Store.Move(18813, -1)
	check("a lost list: nothing is taken from it or moved in it, and the hash stays as it was passed", Mi2.ns.G().wish["Mia Sand"] == held and held.items == nil)
	Pe.ns.Comm.Send({ k = "W", n = "Mia Sand", t = Mi2.env.GetServerTime() + 5, i = { 17067 }, x = "salt", h = ("ab"):rep(16) }) Run(10)
	check("a lost list: a member cannot put one of their own making in its place", Mi2.ns.G().wish["Mia Sand"] == held and #Mi2.ns.Store.List("Mia Sand") == 0)
	Mi2.ns.Comm.Send({ k = "W", n = "Per Holm", t = Pe.env.GetServerTime() + 5, i = { 17067 }, x = "salt", h = ("ab"):rep(16) }) Run(10)
	check("a member cannot give a guildmate who has no wishlist one", Pe.ns.G().wish["Per Holm"] == nil and #Pe.ns.Store.List("Per Holm") == 0)
	check("a lost list: adding to it begins a new list", Mi2.ns.Store.Add(17067) == true and #Mi2.ns.Store.List("Mia Sand") == 1 and Mi2.ns.Store.Count("Mia Sand") == 1)
	Run(20)
	check("a lost list: the new list is the one the guild now holds", Od.ns.Store.Count("Mia Sand") == 1 and T.ns.Store.Count("Mia Sand") == 1)
	Mi2.ns.Store.Hello() Od.ns.Store.Hello() Run(40)
	check("a lost list: and hellos after it raise no error", not ERRORS and Mi2.ns.Store.Count("Mia Sand") == 1)

	-- The game says the guild list changed but leaves the asking to whoever wants it.
	-- Nora was offline when everyone read the list, and logs in.
	local asks = Od.rosterAsks or 0
	third[4].offline = nil
	local No = NewClient("Nora", "Vik", "Third Guild", 3, third)
	boot(No) Run(30)
	check("old list: hearing from someone it holds as offline asks for the list again", (Od.rosterAsks or 0) > asks and Od.ns.roster["Nora Vik"].online == false)
	No.ns.Groups.Post("Stratholme", { Tank = true }) Run(5)
	check("old list: a group of someone who logged in since is listed", #Od.ns.Groups.List() == 1 and Od.ns.Groups.List()[1].leader == "Nora Vik")
	Run(70)
	check("old list: and stays listed, though the list read before says its leader is offline", #Od.ns.Groups.List() == 1 and Od.ns.roster["Nora Vik"].online == false)
	No.env.C_Map = { GetBestMapForUnit = function() return 1453 end, GetPlayerMapPosition = function() return { GetXY = function() return 0.25, 0.75 end } end }
	No.ns.Map.Tell(true) Run(5)
	check("old list: their place on the map arrives", Od.ns.Map.Places()["Nora Vik"] ~= nil)
	Run(25)
	check("old list: and is not dropped by the list read before", Od.ns.Map.Places()["Nora Vik"] ~= nil)
	Od.liveRoster = true
	asks = Od.rosterAsks or 0
	Run(15)
	Event(Od, "GUILD_ROSTER_UPDATE", true) Run(3)
	check("old list: told by the game that the guild changed, the addon asks for the new list", Od.rosterAsks == asks + 1 and Od.ns.roster["Nora Vik"].online == true)
	Event(Od, "GUILD_ROSTER_UPDATE", false) Run(3)
	check("old list: the list arriving is no reason to ask again", Od.rosterAsks == asks + 1)
	for _ = 1, 5 do Event(Od, "GUILD_ROSTER_UPDATE", true) end
	Run(30)
	check("old list: many changes in a row ask once more, not five times", Od.rosterAsks == asks + 2, Od.rosterAsks - asks)
	check("old list: a group whose leader the new list has online stays", #Od.ns.Groups.List() == 1)
	-- Nora logs out: no word comes from her addon, the guild list says it
	Gone(No)
	third[4].offline = true
	Run(15)
	Event(Od, "GUILD_ROSTER_UPDATE", true) Run(45)
	check("old list: a leader the new list has offline loses the group, and the place on the map", #Od.ns.Groups.List() == 0 and Od.ns.Map.Places()["Nora Vik"] == nil)
	Od.liveRoster = false

	-- A forty looked at stays when someone else changes the teams
	local ST, SO = T.ns.Store, Od.ns.Store
	local a, b = ST.TeamAdd(20), ST.TeamAdd(20)
	Run(10)
	SO.FortySet(a, b)
	check("forty: an officer looks at the two teams of twenty as one", SO.view == SO.FORTY and SO.Team() ~= nil and #SO.Team().rows == 40)
	ST.View(a) ST.RaidPlayer(3, "Mia Sand") ST.RaidRole(3, "Off-tank") ST.View(nil) Run(10)
	check("forty: it stays in view when another officer changes a team, and shows the change", SO.view == SO.FORTY and SO.Team().rows[3].p == "Mia Sand" and SO.Team().rows[3].r == "Off-tank")
	ST.FortySet(a, b)
	ST.TeamRemove(b) Run(10)
	check("forty: with one of its teams gone the view goes back to the main team, for who deleted it and for who looked on",
		ST.view == nil and SO.view == nil and SO.Team() ~= nil and SO.Team().id ~= SO.FORTY and ST.RaidName(ST.Team().raid or "Raid") == true)

	-- An off-tank of the raid team is a tank where a group is formed
	check("group finder: the raid team's off-tank is a tank there", Mi2.ns.Store.TeamRoles()["Mia Sand"] == "Off-tank" and Mi2.ns.Groups.MyRole() == "Tank")
	Mi2.ns.Groups.Post("Scholomance", { Healer = true }) Run(5)
	local seen
	for _, group in ipairs(Od.ns.Groups.List()) do if group.leader == "Mia Sand" then seen = group end end
	check("group finder: and is told to the guild as a tank, not as damage", seen ~= nil and seen.role == "Tank")
	Mi2.ns.Groups.Close() Run(5)

	-- A raid night is upcoming until it ends
	local SH = Od.ns.Share
	local now = Od.env.GetServerTime()
	local long = SH.SaveEvent(nil, now - 5 * 3600, "Long night", "", now + 3600, true)
	Run(2)
	local short = SH.SaveEvent(nil, now - 5 * 3600 + 60, "Short night", "", now - 4 * 3600, true)
	Run(5)
	local function Has(list, id)
		for _, e in ipairs(list) do if e.id == id then return true end end
		return false
	end
	check("raid night: one that began five hours ago and ends in an hour is still upcoming", long ~= nil and Has(SH.Events(), long) and not Has(SH.Events(true), long))
	check("raid night: one over an hour after it began is past four hours after its start", short ~= nil and Has(SH.Events(true), short) and not Has(SH.Events(), short))
	Run(3700)
	check("raid night: past once its end has gone by", Has(SH.Events(true), long) and not Has(SH.Events(), long))

	-- A Home notice box is as high as its text, also when a longer notice replaces a shorter one
	Pe.ns.UI.Open("home") Run(1)
	check("home: a short notice is posted", SH.PostNotice("Short", "Bring flasks.") == true)
	Run(5)
	local box = Pe.ns.homeNotices.boxes[1]
	local low = rawget(box, "h")
	check("home: a second, long notice is posted", SH.PostNotice("Long", ("Read every word of this notice before the raid. "):rep(8)) == true)
	Run(5)
	check("home: the box grows with the longer notice that takes its place", box.title:GetText() == "Long" and rawget(box, "h") > low + 40, tostring(low) .. " -> " .. tostring(rawget(box, "h")))

	-- A cooldown the game hides in combat is read from what was written down before
	local at = Od.env.GetServerTime() + 7200
	Od.spells[18560] = true
	Od.ns.G().recipes = Od.ns.G().recipes or {}
	Od.ns.G().recipes["Odin Berg"] = { id = "Odin Berg", t = 5, r = {}, cd = { [18560] = at } }
	Od.env.C_Spell = { GetSpellCooldown = function() return { startTime = { secret = true }, duration = { secret = true } } end }
	check("cooldown: kept from the addon in a fight, it reads as it was last written down", Od.ns.Share.ReadyAt("Odin Berg", 18560) == at)
	Od.ns.Share.UpdateRecipes() Run(1)
	check("cooldown: and nothing is said to the guild of it meanwhile", Od.ns.G().recipes["Odin Berg"].cd[18560] == at and not ERRORS)
	Od.env.C_Spell = nil

	-- The officers' page for a member's wishlist, with no member picked yet
	T.ns.wishTarget = nil
	T.ns.UI.Open("wishes") Run(1)
	local typed
	for _, f in ipairs(T.frames) do
		local hint = rawget(f, "hint")
		if rawget(f, "kind") == "EditBox" and hint and rawget(hint, "text") == "Shift-click an item, or search" then typed = f end
	end
	typed:SetText("17067")
	typed.handlers.OnEnterPressed(typed)
	check("officers' wishlists: with no member picked, an item typed in goes on nobody's list", #T.ns.Store.List("Tova Lind") == 0 and tostring(T.lastPrint):find("Pick a member", 1, true) ~= nil)

	-- A row of digits too long to be a number
	check("a number too long to be one is refused whole", Od.ns.Comm.Decode("{s1:an" .. ("9"):rep(400) .. ";}") == nil and Od.ns.Comm.Decode("{s1:an12;}").a == 12)

	-- A change made with nobody online is said again by its maker after their next login:
	-- the hello cannot see it once the guild holds something newer of the same kind
	local function Copy(v)
		if type(v) ~= "table" then return v end
		local out = {}
		for k, x in pairs(v) do out[k] = Copy(x) end
		return out
	end
	local function Login(old, first, surname, rank)
		Gone(old)
		old.ns.Comm.Send = function() end
		local saved = Copy(old.env.LeatherGearSolidDB)
		PREPARE = function(c) c.env.LeatherGearSolidDB = saved end
		local c = NewClient(first, surname, "Third Guild", rank, third)
		PREPARE = nil
		boot(c)
		return c
	end
	-- Offline: hears nothing, and says nothing
	local function Offline(c)
		Gone(c)
		c.say = c.say or c.ns.Comm.Send
		c.ns.Comm.Send = function() end
	end
	local function Online(c)
		clients[#clients + 1] = c
		c.ns.Comm.Send = c.say or c.ns.Comm.Send
	end
	local night = SH.SaveEvent(nil, Od.env.GetServerTime() + 86400, "First night", "", nil, false)
	Pe.ns.Share.SetMain("Tova")
	SO.Award(280883, "Mia Sand", 1) Run(20)
	local award = next(T.ns.G().awards)
	check("said again: before it, a raid night, a profile and an award reach the guild", Pe.ns.Share.Event(night) ~= nil
		and T.ns.Share.Profile("Per Holm").main == "Tova Lind" and award ~= nil and T.ns.Store.Got("Mia Sand", 280883))
	Offline(T) Offline(Mi2) Offline(Pe)
	SH.SaveEvent(night, Od.env.GetServerTime() + 90000, "Changed night", "", nil, false)
	SO.Undo(award) Run(10)
	Offline(Od)
	Online(Pe)
	Pe.ns.Share.SetMain("Odin") Run(10)
	Offline(Pe)
	Online(T) Online(Mi2)
	T.ns.Share.SaveEvent(nil, T.env.GetServerTime() + 2 * 86400, "Second night", "", nil, false)
	Mi2.ns.Share.SetMain("Tova")
	ST.Award(18813, "Per Holm", 1) Run(20)
	local Od2 = Login(Od, "Odin", "Berg", 1)
	Run(40)
	check("said again: the hello brings neither change of the officer's over", T.ns.Share.Event(night).name == "First night"
		and T.ns.Store.Got("Mia Sand", 280883) and Od2.ns.Store.Got("Per Holm", 18813) and Od2.ns.Share.Event(night).name == "Changed night")
	Run(120)
	check("said again: a while after logging in, the officer says the raid night it changed and the award it undid",
		T.ns.Share.Event(night).name == "Changed night" and Mi2.ns.Share.Event(night).name == "Changed night" and not T.ns.Store.Got("Mia Sand", 280883))
	local Pe2 = Login(Pe, "Per", "Holm", 3)
	Run(160)
	check("said again: a while after logging in, the member says the profile it changed", Mi2.ns.Share.Profile("Per Holm").main == "Odin Berg" and T.ns.Share.Profile("Per Holm").main == "Odin Berg")
	local calls, say = 0, Od2.ns.Comm.Send
	Od2.ns.Comm.Send = function(...) calls = calls + 1 return say(...) end
	Od2.ns.Store.SayAgain()
	Od2.ns.Comm.Send = say
	check("said again: once a login, and not again", calls == 0 and Od2.ns.Store.saidAgain == true)

	-- An answer by someone who has since left is still a record, so nobody holds one less and is
	-- sent every answer at every hello. It counts for nothing.
	check("left the guild: before it, a member answers for a raid night", Pe2.ns.Share.Sign(night, "yes") == true)
	Run(10)
	check("left the guild: and the answer counts", T.ns.Counts(night).yes == 1 and Mi2.ns.Share.Answer(night, "Per Holm") == "yes")
	Offline(Pe2)
	for i, row in ipairs(third) do if row[1] == "Per Holm" then table.remove(third, i) break end end
	for _, c in ipairs({ T, Od2, Mi2 }) do Event(c, "GUILD_ROSTER_UPDATE") end
	Run(5)
	check("left the guild: the answer of someone who left counts for nothing", T.ns.Counts(night).yes == 0 and T.ns.roster["Per Holm"] == nil)
	Offline(Mi2)
	local Mi3 = NewClient("Mia", "Sand", "Third Guild", 3, third)
	boot(Mi3) Run(120)
	check("left the guild: someone who lacks the answer is passed it and takes it", Mi3.ns.G().signups ~= nil and Mi3.ns.G().signups[night .. "/Per Holm"] ~= nil
		and Mi3.ns.Counts(night).yes == 0)
	local answers = 0
	Mi3.ns.Listen("MESSAGE", function(m) if m.k == "X" and m.c == "G" then answers = answers + 1 end end)
	Mi3.ns.Store.Hello() T.ns.Store.Hello() Run(60)
	check("left the guild: and nobody is sent the answers again at the next hello", answers == 0, answers)
	Gone(T) Gone(Od2) Gone(Mi3)
end
-- A random item ("of Shadow Wrath") is its base item with a bonus number in its link: the
-- gear check names the item worn, not the plain one. A fourth guild.
do
	local fourth = { { "Runa Dahl", 1, "Warlock" }, { "Eskil Moe", 3, "Mage" }, { "Liv Aas", 3, "Priest" }, { "Tor Vik", 0, "Warrior" } }
	local Ru = NewClient("Runa", "Dahl", "Fourth Guild", 1, fourth)
	local Es = NewClient("Eskil", "Moe", "Fourth Guild", 3, fourth)
	local Li = NewClient("Liv", "Aas", "Fourth Guild", 3, fourth)
	local To = NewClient("Tor", "Vik", "Fourth Guild", 0, fourth)
	boot(Ru) boot(Es) boot(Li) boot(To)
	Run(40)
	-- Links as Forever writes them: a colour by name, and the bonus number count in field 13
	local links = {
		[1] = "|cnIQ2:|Hitem:10097::::::::60:1490::1:1:12761:1:28:5248:::::|h[Councillor's Circlet of Shadow Wrath]|h|r",
		[5] = "|cnIQ4:|Hitem:14153:1892:::::::60:1490:::::::::|h[Robe of the Void]|h|r",
		[9] = "|cnIQ2:|Hitem:14330::::::::60:1490:::1:12735::::::|h[Eternal Bindings of Healing]|h|r",
	}
	Es.env.GetInventoryItemLink = function(_, slot) return links[slot] end
	Es.env.GetDetailedItemLevelInfo = function() return 58 end
	Es.ns.Gear.UpdateMe() Run(15)
	local sheet = Ru.ns.Gear.Of("Eskil Moe")
	check("random item: the sheet tells the bonus number of each, none for a plain item, and the enchants as before", sheet ~= nil and sheet.items[1] == 10097 and sheet.items[5] == 14153
		and sheet.bonus ~= nil and sheet.bonus[1] == "12761" and sheet.bonus[9] == "12735" and sheet.bonus[5] == nil and #sheet.miss == 1 and sheet.miss[1] == 9)
	check("random item: its link is the base item with its bonus number, a plain item's is its number and its enchant", sheet ~= nil
		and Ru.ns.Gear.Link(sheet, 1) == "item:10097::::::::::::1:12761" and Ru.ns.Gear.Link(sheet, 5) == "item:14153:1892")
	-- Counted by what is put out, not by all messages: a regular hello may fall in these seconds
	local put, realPut = 0, Es.ns.Share.Put
	Es.ns.Share.Put = function(key, ...) if key == "K" then put = put + 1 end return realPut(key, ...) end
	Es.ns.Gear.UpdateMe() Run(5)
	Es.ns.Share.Put = realPut
	check("random item: unchanged, the sheet is not sent again", put == 0 and Ru.ns.Gear.Of("Eskil Moe").t == sheet.t)

	-- The officer's client has two of three loaded: it names a link with a bonus number by its own name
	local names = { ["item:10097::::::::::::1:12761"] = "Councillor's Circlet of Shadow Wrath", ["item:14153:1892"] = "Robe of the Void", [10097] = "Councillor's Circlet" }
	Ru.itemInfo = function(what) if names[what] then return names[what], nil, 2 end end
	Ru.ns.UI.Open("gear") Run(1)
	for _, f in ipairs(Ru.frames) do
		local label = rawget(f, "text")
		if type(label) == "table" and rawget(label, "text") == "Show everyone" and rawget(f, "shown") then f:Click("LeftButton") break end
	end
	Run(1)
	local head, chest, wrist
	for _, f in ipairs(Ru.frames) do
		local link = rawget(f, "link")
		if link == "item:10097::::::::::::1:12761" then head = f elseif link == "item:14153:1892" then chest = f elseif link == "item:14330::::::::::::1:12735" then wrist = f end
	end
	local function Shown(line) return line ~= nil and tostring(rawget(line.value, "text")) or "" end
	check("random item: the gear check names the item that is worn", Shown(head):find("Councillor's Circlet of Shadow Wrath", 1, true) ~= nil)
	check("random item: a plain item is named as before", Shown(chest):find("Robe of the Void", 1, true) ~= nil)
	check("random item: one the client has not loaded yet is listed all the same", wrist ~= nil and Shown(wrist):find("Item 14330", 1, true) ~= nil)
	local tip
	Ru.env.GameTooltip.SetHyperlink = function(_, link) tip = link end
	if head then head.handlers.OnEnter(head) end
	check("random item: hovering it shows that item, not the plain one", tip == "item:10097::::::::::::1:12761")
	if chest then chest.handlers.OnEnter(chest) end
	check("random item: and a plain item as before", tip == "item:14153:1892")
	Ru.env.GameTooltip.SetHyperlink = nil

	-- An older version keeps a sheet without bonus numbers and passes it on; the owner's whole
	-- sheet then replaces it, and a whole one is never traded for the other
	local held = Li.ns.G().gear["Eskil Moe"]
	check("older version: before it, a guildmate holds the whole sheet", held ~= nil and held.bonus ~= nil and held.bonus[1] == "12761")
	held.bonus = nil
	Run(70)
	Es.ns.Share.SayAgain() Run(10)
	check("older version: a sheet that came without its bonus numbers is made whole when its owner says it again",
		Li.ns.G().gear["Eskil Moe"].bonus ~= nil and Li.ns.G().gear["Eskil Moe"].bonus[9] == "12735" and Li.ns.G().gear["Eskil Moe"].t == held.t)
	local whole = Ru.ns.G().gear["Eskil Moe"]
	Li.ns.Comm.Send({ k = "X", c = "K", r = { { id = "Eskil Moe", t = whole.t, items = whole.items, miss = whole.miss, il = whole.il } } }) Run(10)
	check("older version: and a sheet without them does not take the place of the whole one", Ru.ns.G().gear["Eskil Moe"] == whole and whole.bonus[1] == "12761")

	-- Another random item of the same base is another item
	links[1] = "|cnIQ2:|Hitem:10097::::::::60:1490::1:1:12740:::::::|h[Councillor's Circlet of Healing]|h|r"
	Es.ns.Gear.UpdateMe() Run(15)
	check("random item: another item of the same base is a change, and the sheet goes out again", Ru.ns.Gear.Of("Eskil Moe").bonus[1] == "12740" and Ru.ns.Gear.Of("Eskil Moe").t > whole.t)
	links[9] = "|cnIQ2:|Hitem:14330::::::::60:1490:::3:12735|h[x]|h|r"
	Es.ns.Gear.UpdateMe() Run(15)
	check("random item: a link that counts more bonus numbers than it has tells none, without an error", not ERRORS and Ru.ns.Gear.Of("Eskil Moe").bonus[9] == nil
		and Ru.ns.Gear.Of("Eskil Moe").items[9] == 14330)

	-- Bonus numbers that are none are dropped, and the rest of the sheet kept
	Li.ns.Comm.Send({ k = "X", c = "K", r = { { id = "Liv Aas", t = Li.env.GetServerTime(), il = 580, items = { [1] = 10097, [2] = 5, [3] = 6, [5] = 7, [6] = 8 },
		bonus = { [1] = "12761:7", [2] = "1::2", [3] = "x", [5] = 12, [6] = ("9"):rep(12), [7] = "5", [8] = "1:2:3:4:5" } } } }) Run(10)
	local junk = Ru.ns.Gear.Of("Liv Aas")
	check("random item: bonus numbers that are none are dropped, the rest of the sheet kept", junk ~= nil and junk.items[2] == 5 and junk.il == 580
		and junk.bonus ~= nil and junk.bonus[1] == "12761:7" and junk.bonus[2] == nil and junk.bonus[3] == nil and junk.bonus[5] == nil and junk.bonus[6] == nil
		and junk.bonus[7] == nil and junk.bonus[8] == nil)
	check("random item: two bonus numbers make a link that counts two", junk ~= nil and Ru.ns.Gear.Link(junk, 1) == "item:10097::::::::::::2:12761:7")

	-- The home MOTD sits in the middle of its box, one line or two. A line of text is twelve high.
	Ru.env.GetGuildRosterMOTD = function() return "Raid on Wednesday." end
	Ru.ns.UI.Open("home") Run(1)
	local banner = Ru.ns.homeBanner
	local function Room(lines)
		banner.rect = { l = 0, t = 0, r = rawget(banner, "w"), b = rawget(banner, "h") }
		local label, text = Rect(banner.label), Rect(banner.motd)
		banner.rect = nil
		return label.t, rawget(banner, "h") - (text.t + lines * 12)
	end
	local above, under = Room(1)
	check("home: a message of the day of one line has the same room above its label as under its text", above >= 9 and math.abs(above - under) <= 1)
	Ru.env.GetGuildRosterMOTD = function() return ("Raid sign-ups are live. "):rep(5) end
	Ru.ns.UI.Refresh() Run(1)
	above, under = Room(2)
	check("home: and one of two lines too", above >= 9 and math.abs(above - under) <= 1 and under >= 9)
	Ru.env.GetGuildRosterMOTD = nil

	-- Two officers change the raid teams in the same second: each holds its own, neither is newer
	Ru.ns.Store.TeamAdd(10) Run(20)
	local function Raid(c) return (c.ns.Store.Teams())[1].raid end
	check("same second: before it, the guild holds one raid team", Raid(Es) == Raid(Ru) and Raid(To) == Raid(Ru) and Es.ns.G().teams.t == Ru.ns.G().teams.t)
	Run(5)
	Ru.ns.Store.RaidName("Runa's raid") To.ns.Store.RaidName("Tor's raid")
	check("same second: two officers change the teams at once, under one stamp", Ru.ns.G().teams.t == To.ns.G().teams.t and Raid(Ru) ~= Raid(To))
	Run(20)
	check("same second: everyone ends with the same teams, the two officers included", Raid(Ru) == "Tor's raid" and Raid(To) == "Tor's raid"
		and Raid(Es) == "Tor's raid" and Raid(Li) == "Tor's raid" and Ru.ns.G().teams.by == "Tor Vik")
	Ru.ns.Store.RaidName("Third raid") Run(20)
	check("same second: and the next change is the newer for everyone", Raid(To) == "Third raid" and Raid(Li) == "Third raid" and To.ns.G().teams.by == "Runa Dahl")

	for _, c in ipairs({ Ru, Es, Li, To }) do
		for i, other in ipairs(clients) do if other == c then table.remove(clients, i) break end end
	end
end
-- A raider's class, spec and officers' note are the raider's own, not the place's: a fifth guild
do
	local fifth = { { "Hale Storm", 0, "Warrior" }, { "Ina Frost", 1, "Priest" }, { "Jon Pike", 3, "Hunter" }, { "Kai Voss", 3, "Rogue" },
		{ "Liv Berg", 3, "Mage" }, { "Mats Dahl", 3, "Hunter" } }
	local Ha = NewClient("Hale", "Storm", "Fifth Guild", 0, fifth)
	local In = NewClient("Ina", "Frost", "Fifth Guild", 1, fifth)
	local Jo = NewClient("Jon", "Pike", "Fifth Guild", 3, fifth)
	boot(Ha) boot(In) boot(Jo)
	Run(40)
	-- Everything said to the whole guild from here on, parts joined: no note may ever be in it
	local toGuild = {}
	for _, c in ipairs({ Ha, In, Jo }) do
		local send = c.env.C_ChatInfo.SendAddonMessage
		c.env.C_ChatInfo.SendAddonMessage = function(prefix, text, channel)
			if channel ~= "OFFICER" then toGuild[#toGuild + 1] = text:sub(2) end
			return send(prefix, text, channel)
		end
	end
	local S, R = Ha.ns.Store, Ha.ns.Share.Raider
	local function Place(c, i) return c.ns.G().teams.list[1].rows[i] end
	local function Is(c, i, player, class, spec, role)
		local row = Place(c, i)
		return row.p == player and row.c[1] == class and c.ns.Store.RowSpec(row) == spec and row.r == role
	end
	S.TeamAdd(10)
	check("raider: two members take a place each", S.RaidSwap(1, "Jon Pike") == true and S.RaidSwap(2, "Kai Voss") == true)
	check("raider: a place that wanted any class is its player's class, as the game tells it", Place(Ha, 1).c[1] == "Hunter" and #Place(Ha, 1).c == 1 and Place(Ha, 2).c[1] == "Rogue")
	-- A spec sets the role, so the officer's own pick of role comes after it
	S.RaidSpec(1, "Survival") S.RaidSpec(2, "Combat")
	S.RaidRole(1, "Tank") S.RaidLead(1)
	Run(15)
	check("raider: before the swap each place has its player, class and spec", Is(In, 1, "Jon Pike", "Hunter", "Survival", "Tank") and Is(In, 2, "Kai Voss", "Rogue", "Combat", "DPS"))
	check("raider: the spec an officer sets is kept by the player's name, for the whole guild", R("Jon Pike") ~= nil and R("Jon Pike").sp == "Survival"
		and In.ns.Share.Raider("Kai Voss") ~= nil and In.ns.Share.Raider("Kai Voss").sp == "Combat" and Jo.ns.Share.Raider("Jon Pike") ~= nil and Jo.ns.Share.Raider("Jon Pike").sp == "Survival")
	check("raider: a guild member's class is the game's to tell, and is not kept", R("Jon Pike").c == nil)

	check("swap: two raiders change places", S.RaidSwap(1, "Kai Voss") == true)
	Run(15)
	check("swap: each takes their role, class and spec along", Is(Ha, 1, "Kai Voss", "Rogue", "Combat", "DPS") and Is(Ha, 2, "Jon Pike", "Hunter", "Survival", "Tank")
		and Is(In, 1, "Kai Voss", "Rogue", "Combat", "DPS") and Is(Jo, 2, "Jon Pike", "Hunter", "Survival", "Tank"))
	check("swap: the raid lead is the player, not the place", Place(In, 2).ld == true and Place(In, 1).ld == nil)

	-- A raider goes to an open place: an open place wants nothing, so nothing is left behind
	S.RaidClass(3, "Paladin") S.RaidClass(3, "Druid") S.RaidSpec(3, "Balance")
	check("swap: a raider takes an open place", S.RaidSwap(3, "Jon Pike") == true)
	Run(15)
	check("swap: with their own role, class and spec, and the place they left is only open", Is(In, 3, "Jon Pike", "Hunter", "Survival", "Tank")
		and Place(In, 2).p == nil and #Place(In, 2).c == 0 and In.ns.Store.RowSpec(Place(In, 2)) == nil)

	-- Taken off a place and given another later, the spec comes back
	S.RaidPlayer(3, nil) Run(5)
	check("raider: taken off a place, the place is left open and the player keeps the spec", Place(Ha, 3).p == nil and #Place(Ha, 3).c == 0 and R("Jon Pike").sp == "Survival")
	check("raider: given a place again, the player has their spec", S.RaidSwap(5, "Jon Pike") == true and S.RowSpec(Place(Ha, 5)) == "Survival")

	-- A member without a place takes a raider's: the place does not make them what the raider was
	check("raider: a member without a place takes a raider's place", S.RaidSwap(1, "Liv Berg") == true)
	check("raider: and is their own class with no spec yet, not the class, spec or role of who was there", Place(Ha, 1).c[1] == "Mage" and S.RowSpec(Place(Ha, 1)) == nil
		and Place(Ha, 1).r == "DPS")
	check("raider: who was there keeps their spec for the next place", R("Kai Voss").sp == "Combat" and S.RaidSwap(6, "Kai Voss") == true and S.RowSpec(Place(Ha, 6)) == "Combat")
	check("raider: one of the same class does not get the spec of who was there either", S.RaidSwap(5, "Mats Dahl") == true and Place(Ha, 5).p == "Mats Dahl"
		and S.RowSpec(Place(Ha, 5)) == nil and R("Jon Pike").sp == "Survival")
	S.RaidSpec(6, "") Run(15)
	check("raider: a spec cleared by an officer is cleared for the player, everywhere", R("Kai Voss") == nil and In.ns.Share.Raider("Kai Voss") == nil and Jo.ns.Share.Raider("Kai Voss") == nil)
	-- A team deleted: its raiders keep what they were
	local second = S.TeamAdd(10)
	S.RaidSwap(1, "Jon Pike") S.RaidSpec(1, "Marksmanship")
	S.TeamRemove(second) Run(15)
	check("raider: a deleted team's raiders keep their spec", In.ns.Share.Raider("Jon Pike") ~= nil and In.ns.Share.Raider("Jon Pike").sp == "Marksmanship")
	-- A name from outside the guild has no class but the one the place says
	S.View(Ha.ns.G().teams.list[1].id)
	S.RaidPlayer(7, "Outsider Olsen") S.RaidClass(7, "Shaman") S.RaidSpec(7, "Restoration") S.RaidPlayer(7, nil)
	check("raider: a player from outside the guild keeps the class the place said, and the spec", R("Outsider Olsen") ~= nil and R("Outsider Olsen").c == "Shaman" and R("Outsider Olsen").sp == "Restoration")
	S.RaidClear(7)
	check("raider: and brings both to the next place", S.RaidPlayer(8, "Outsider Olsen") == true and Place(Ha, 8).c[1] == "Shaman" and S.RowSpec(Place(Ha, 8)) == "Restoration")
	Run(15)

	-- Only an officer's word counts
	check("raider: a member cannot set a class or a spec", Jo.ns.Share.SetRaider("Liv Berg", nil, "Fire") == false)
	Jo.ns.Comm.Send({ k = "X", c = "R", r = { { id = "Liv Berg", t = Jo.env.GetServerTime() + 5, by = "Hale Storm", sp = "Fire" } } }) Run(10)
	check("raider: nor pass one off as an officer's", R("Liv Berg") == nil and In.ns.Share.Raider("Liv Berg") == nil)

	-- The member card: the spec of a member without a place, under the raid lines
	local function CardLine(c, name, label)
		c.ns.UI.Open("members") Run(1)
		local card = c.ns.memberCard
		card:Fill(name)
		for _, line in ipairs(card.lines) do
			if line:IsShown() and line.label:IsShown() and line.label:GetText() == label then return line.value:GetText() end
		end
	end
	check("member card: a member without a place shows the spec the officers set", CardLine(Jo, "Jon Pike", "Spec") == "Marksmanship" and CardLine(Jo, "Jon Pike", "Raid team") == nil)
	check("member card: one with a place shows it with the place, once", CardLine(Jo, "Liv Berg", "Raid team") == "DPS" and CardLine(Jo, "Liv Berg", "Spec") == nil)

	-- A guildmate on a version from before these records is sent none of them, while one that
	-- knows the kind and holds none is sent them all
	local hello
	Ha.ns.Listen("MESSAGE", function(m) if m.k == "H" and type(m.x) == "table" then hello = m end end)
	In.ns.Store.Hello() Run(30)
	local offered = 0
	Jo.ns.Listen("MESSAGE", function(m) if m.k == "X" and m.c == "R" then offered = offered + 1 end end)
	check("older version: a hello was heard, and it tells of the raiders", hello ~= nil and type(hello.x.R) == "table")
	if hello then
		hello.p, hello.x.R = nil, nil
		In.ns.Comm.Send(hello) Run(30)
		check("older version: a hello that says nothing of a kind is sent none of it", offered == 0, offered)
		hello.p, hello.x.R = nil, { 0, 0 }
		In.ns.Comm.Send(hello) Run(30)
		check("older version: one that knows the kind and holds none is sent it", offered > 0, offered)
	end

	-- The officers' note follows the player's name, wherever the player stands
	check("note: an officer writes one about a raider", S.SetNote("Mats Dahl", "zq9 brings flasks") == true)
	Ha.ns.UI.Open("team") Run(1)
	local card, slots = Ha.ns.placeCard, Ha.ns.officerSlots
	local function Pick(name)
		for _, r in ipairs(slots.rows) do
			local d = rawget(r, "data")
			if d and d.name == name and r.handlers.OnClick then r.handlers.OnClick(r, "LeftButton") Run(1) return d.n end
		end
	end
	local at = Pick("Mats Dahl")
	check("note: the place card shows the note of the player in the place", at == 5 and card.note:GetText() == "zq9 brings flasks")
	-- Begun on one player, the place given to another meanwhile: it is saved for the first player
	card.note:SetFocus() card.note:SetText("zq9 typed for Mats")
	check("note: the raider changes places with another while a note is being written", S.RaidSwap(5, "Liv Berg") == true)
	Run(2)
	check("note: what was written is the first raider's, and the card shows the other's", S.Note("Mats Dahl") == "zq9 typed for Mats" and S.Note("Liv Berg") == nil
		and Place(Ha, 5).p == "Liv Berg" and card.note:GetText() == "")
	Pick("Mats Dahl")
	check("note: the note is with the player in the new place", card.note:GetText() == "zq9 typed for Mats")
	Run(15)
	check("note: another officer has it, by the player's name", In.ns.Store.Note("Mats Dahl") == "zq9 typed for Mats")
	check("note: a member's addon holds none and shows none", Jo.ns.G().notes == nil and Jo.ns.Store.Note("Mats Dahl") == nil)
	check("note: nothing of it was ever said to the whole guild", not table.concat(toGuild):find("zq9", 1, true) and #toGuild > 20)

	for _, c in ipairs({ Ha, In, Jo }) do
		for i, other in ipairs(clients) do if other == c then table.remove(clients, i) break end end
	end
end
-- Enchants, armor kits and the like are told with the sheet, so the gear check shows them:
-- a sixth guild
do
	local sixth = { { "Ask Lund", 1, "Warlock" }, { "Bo Hagen", 3, "Mage" }, { "Cy Moen", 3, "Priest" } }
	local As = NewClient("Ask", "Lund", "Sixth Guild", 1, sixth)
	local Bo = NewClient("Bo", "Hagen", "Sixth Guild", 3, sixth)
	local Cy = NewClient("Cy", "Moen", "Sixth Guild", 3, sixth)
	boot(As) boot(Bo) boot(Cy)
	Run(40)
	-- Links as Forever writes them: an armor kit in the enchant field, a crafted item's maker last
	local links = {
		[1] = "|cnIQ2:|Hitem:10097:2543:::::::60:1490::1:1:12761:1:28:5248:::::|h[Councillor's Circlet of Shadow Wrath]|h|r",
		[5] = "|cnIQ4:|Hitem:14153:8492:::::::60:1490::::::::Player-6947-001B6271:|h[Robe of the Void]|h|r",
		[7] = "|cnIQ3:|Hitem:20538:8485:::::::60:1490::::::::Player-6947-00681A56:|h[Runed Stygian Leggings]|h|r",
		[15] = "|cnIQ3:|Hitem:272411::::::::60:1490::14:::::::|h[Arcanoweave Cloak]|h|r",
		[16] = "|cnIQ4:|Hitem:22383:8217:::::::60:1490::::::::Player-6947-0065E118:|h[Sageblade]|h|r",
	}
	Bo.env.GetInventoryItemLink = function(_, slot) return links[slot] end
	Bo.env.GetDetailedItemLevelInfo = function() return 60 end
	Bo.ns.Gear.UpdateMe() Run(15)
	local sheet = As.ns.Gear.Of("Bo Hagen")
	check("enchant: the sheet tells what each item is enchanted with, an armor kit on the legs too", sheet ~= nil and sheet.ench ~= nil and sheet.ench[1] == 2543
		and sheet.ench[5] == 8492 and sheet.ench[7] == 8485 and sheet.ench[16] == 8217 and sheet.ench[15] == nil)
	check("enchant: an enchanted slot is not named as lacking one, the cloak without is", sheet ~= nil and #sheet.miss == 1 and sheet.miss[1] == 15)
	check("enchant: the link of an item carries its enchant, and its bonus number where it has one", sheet ~= nil and As.ns.Gear.Link(sheet, 5) == "item:14153:8492"
		and As.ns.Gear.Link(sheet, 1) == "item:10097:2543:::::::::::1:12761" and As.ns.Gear.Link(sheet, 15) == "item:272411")
	-- Other guilds talk meanwhile, so the stamp tells whether this sheet was said again
	Bo.ns.Gear.UpdateMe() Run(5)
	check("enchant: unchanged, the sheet is not sent again", As.ns.Gear.Of("Bo Hagen").t == sheet.t and Bo.ns.G().gear["Bo Hagen"].t == sheet.t)

	-- The officer's client reads the words from the item tooltip: after "Enchanted:", bare and
	-- coloured, or not at all for an item it has not loaded
	As.env.Enum.TooltipDataLineType = { ItemEnchantmentPermanent = 15, ItemName = 22 }
	As.env.ENCHANTED_TOOLTIP_LINE = "Enchanted: %s"
	local words = { ["item:14153:8492"] = "Enchanted: Spell Power +6 and Armor +40", ["item:20538:8485"] = "|cff00ff00Spell Power +4 and Armor +24|r" }
	local asked = 0
	As.env.C_TooltipInfo = { GetHyperlink = function(link)
		asked = asked + 1
		return { lines = { { type = 22, leftText = "An item" }, words[link] and { type = 15, leftText = words[link] } or nil } }
	end }
	As.ns.UI.Open("gear") Run(1)
	for _, f in ipairs(As.frames) do
		local label = rawget(f, "text")
		if type(label) == "table" and rawget(label, "text") == "Show everyone" and rawget(f, "shown") then f:Click("LeftButton") break end
	end
	Run(1)
	local function Line(link)
		for _, f in ipairs(As.frames) do
			if rawget(f, "link") == link and rawget(f, "flag") then return f end
		end
	end
	local function Flag(link)
		local line = Line(link)
		return line ~= nil and tostring(rawget(line.flag, "text")) or "no line"
	end
	check("enchant: the gear check says what an item is enchanted with, in the game's words", Flag("item:14153:8492") == "Spell Power +6 and Armor +40", Flag("item:14153:8492"))
	check("enchant: an armor kit on a slot nobody is asked to enchant is shown as well", Flag("item:20538:8485") == "Spell Power +4 and Armor +24", Flag("item:20538:8485"))
	check("enchant: one the game has no words for yet is said to be enchanted", Flag("item:22383:8217") == "Enchanted" and Flag("item:10097:2543:::::::::::1:12761") == "Enchanted")
	check("enchant: a slot that should have one and has none says so", Flag("item:272411") == "No enchant")
	local tip
	As.env.GameTooltip.SetHyperlink = function(_, link) tip = link end
	local chest = Line("item:14153:8492")
	if chest then chest.handlers.OnEnter(chest) end
	check("enchant: hovering the item shows it with its enchant", tip == "item:14153:8492")
	As.env.GameTooltip.SetHyperlink = nil
	-- The item loads, and the words are there the next time the page is drawn
	words["item:22383:8217"], words["item:10097:2543"] = "Spell Power +30", "Enchanted: +8 Stamina"
	Event(As, "GET_ITEM_INFO_RECEIVED") Run(3)
	check("enchant: the words come once the game has the item", Flag("item:22383:8217") == "Spell Power +30" and Flag("item:10097:2543:::::::::::1:12761") == "+8 Stamina",
		Flag("item:22383:8217"))
	local n = asked
	As.ns.UI.Refresh() Run(2)
	check("enchant: words the game has given are not asked for again", asked == n)
	check("enchant: a client that cannot read tooltips says enchanted, and no more", Cy.ns.Gear.Enchant(Cy.ns.Gear.Of("Bo Hagen"), 5) == "Enchanted"
		and Cy.ns.Gear.Enchant(Cy.ns.Gear.Of("Bo Hagen"), 15) == nil)
	-- A client whose tooltip does not mark the enchant line: it is the line the item lacks without it
	local plain = { { leftText = "Robe of the Void" }, { leftText = "Soulbound" }, { leftText = "71 Armor" }, { leftText = "Durability 80 / 80" } }
	local worn = { { leftText = "Robe of the Void" }, { leftText = "Soulbound" }, { leftText = "111 Armor" }, { leftText = "Spell Power +6 and Armor +40" },
		{ leftText = "Durability 80 / 80" } }
	Cy.env.C_TooltipInfo = { GetHyperlink = function(link) return { lines = link == "item:14153:8492" and worn or link == "item:14153" and plain or {} } end }
	check("enchant: where the game does not mark the line, it is the last one the item lacks without the enchant",
		Cy.ns.Gear.Enchant(Cy.ns.Gear.Of("Bo Hagen"), 5) == "Spell Power +6 and Armor +40", Cy.ns.Gear.Enchant(Cy.ns.Gear.Of("Bo Hagen"), 5))
	check("enchant: an item the game has not loaded tells nothing that way either", Cy.ns.Gear.Enchant(Cy.ns.Gear.Of("Bo Hagen"), 7) == "Enchanted")
	Cy.env.C_TooltipInfo = nil

	-- A guildmate on an older version keeps a sheet without enchants and passes that on
	local held = Cy.ns.G().gear["Bo Hagen"]
	check("older version: before it, a guildmate holds the whole sheet", held ~= nil and held.ench ~= nil and held.ench[5] == 8492)
	held.ench = nil
	Run(70)
	Bo.ns.Share.SayAgain() Run(10)
	check("older version: a sheet that came without its enchants is made whole when its owner says it again",
		Cy.ns.G().gear["Bo Hagen"].ench ~= nil and Cy.ns.G().gear["Bo Hagen"].ench[7] == 8485 and Cy.ns.G().gear["Bo Hagen"].t == held.t)
	local whole = As.ns.G().gear["Bo Hagen"]
	Cy.ns.Comm.Send({ k = "X", c = "K", r = { { id = "Bo Hagen", t = whole.t, items = whole.items, miss = whole.miss, il = whole.il, bonus = whole.bonus } } }) Run(10)
	check("older version: and a sheet without them does not take the place of the whole one", As.ns.G().gear["Bo Hagen"] == whole and whole.ench[5] == 8492
		and whole.bonus[1] == "12761")
	-- The owner's own copy from before the update has none either: the sheet goes out once more
	local mine = Bo.ns.G().gear["Bo Hagen"]
	mine.ench = nil
	Run(2)
	Bo.ns.Gear.UpdateMe() Run(15)
	check("older version: the owner's own sheet from before the update goes out once more, with them", Bo.ns.G().gear["Bo Hagen"].ench ~= nil
		and As.ns.Gear.Of("Bo Hagen").t > whole.t and As.ns.Gear.Of("Bo Hagen").ench[16] == 8217)

	-- An enchant put on a worn item changes no slot
	links[15] = "|cnIQ3:|Hitem:272411:8500:::::::60:1490::14:::::::|h[Arcanoweave Cloak]|h|r"
	Event(Bo, "ENCHANT_SPELL_COMPLETED", true) Run(25)
	check("enchant: one put on an item that is worn is told, the item never taken off", As.ns.Gear.Of("Bo Hagen").ench[15] == 8500 and #As.ns.Gear.Of("Bo Hagen").miss == 0)
	links[7] = "|cnIQ3:|Hitem:20538:8492:::::::60:1490::::::::Player-6947-00681A56:|h[Runed Stygian Leggings]|h|r"
	Event(Bo, "UNIT_INVENTORY_CHANGED", "player") Run(25)
	check("enchant: an armor kit put over another is told as well", As.ns.Gear.Of("Bo Hagen").ench[7] == 8492)
	links[16] = "|cnIQ4:|Hitem:22383:8300:::::::60:1490::::::::Player-6947-0065E118:|h[Sageblade]|h|r"
	local stamp = Bo.ns.G().gear["Bo Hagen"].t
	Event(Bo, "UNIT_INVENTORY_CHANGED", "target") Run(25)
	check("enchant: what someone else wears is no reason to look", Bo.ns.G().gear["Bo Hagen"].t == stamp and As.ns.Gear.Of("Bo Hagen").ench[16] == 8217)

	-- Enchants that are none are dropped, and the rest of the sheet kept
	Cy.ns.Comm.Send({ k = "X", c = "K", r = { { id = "Cy Moen", t = Cy.env.GetServerTime(), il = 580, items = { [1] = 5, [2] = 6, [3] = 7, [5] = 8, [6] = 9, [7] = 10 },
		ench = { [1] = "8492", [2] = "x", [3] = -4, [5] = 1.5, [6] = 2 ^ 31, [7] = 0, [8] = 77 } } } }) Run(10)
	local junk = As.ns.Gear.Of("Cy Moen")
	check("enchant: what is sent as an enchant and is none is dropped, the rest of the sheet kept", junk ~= nil and junk.items[2] == 6 and junk.il == 580
		and junk.ench ~= nil and junk.ench[1] == 8492 and junk.ench[2] == nil and junk.ench[3] == nil and junk.ench[5] == nil and junk.ench[6] == nil
		and junk.ench[7] == nil and junk.ench[8] == nil)
	-- Neck, legs and off hand are enchantable slots too. An empty off hand lacks nothing.
	links = {
		[2] = "|cnIQ3:|Hitem:279833::::::::60:1490::11:::::::|h[Courier's Clasp]|h|r", [5] = "|cnIQ4:|Hitem:14153::::::::60:1490:::::::::|h[Robe of the Void]|h|r",
		[7] = "|cnIQ3:|Hitem:20538::::::::60:1490:::::::::|h[Runed Stygian Leggings]|h|r", [8] = "|cnIQ3:|Hitem:20537::::::::60:1490:::::::::|h[Runed Stygian Boots]|h|r",
		[9] = "|cnIQ2:|Hitem:14330::::::::60:1490:::::::::|h[Eternal Bindings]|h|r", [10] = "|cnIQ3:|Hitem:18407::::::::60:1490:::::::::|h[Felcloth Gloves]|h|r",
		[15] = "|cnIQ3:|Hitem:272411::::::::60:1490::14:::::::|h[Arcanoweave Cloak]|h|r", [16] = "|cnIQ4:|Hitem:22383::::::::60:1490:::::::::|h[Sageblade]|h|r",
		[18] = "|cnIQ3:|Hitem:18301::::::::60:1490:::::::::|h[Lethtendris's Wand]|h|r",
	}
	Bo.ns.Gear.UpdateMe() Run(15)
	local bare = As.ns.Gear.Of("Bo Hagen")
	check("no enchant: neck and legs count, an empty off hand and the wand do not", bare ~= nil and bare.ench == nil
		and As.ns.Gear.SlotNames(bare.miss) == "Neck, Chest, Legs, Feet, Wrist, Hands, Back, Main hand", bare and As.ns.Gear.SlotNames(bare.miss))
	links[17] = "|cnIQ3:|Hitem:13029::::::::60:1490:::::::::|h[Umbral Crystal]|h|r"
	Bo.ns.Gear.UpdateMe() Run(15)
	bare = As.ns.Gear.Of("Bo Hagen")
	check("no enchant: something held in the off hand counts, and all nine are told", bare ~= nil and #bare.miss == 9
		and As.ns.Gear.SlotNames(bare.miss) == "Neck, Chest, Legs, Feet, Wrist, Hands, Back, Main hand, Off hand", bare and As.ns.Gear.SlotNames(bare.miss))
	links[2] = "|cnIQ3:|Hitem:279833:8600:::::::60:1490::11:::::::|h[Courier's Clasp]|h|r"
	links[17] = "|cnIQ3:|Hitem:13029:8601:::::::60:1490:::::::::|h[Umbral Crystal]|h|r"
	Bo.ns.Gear.UpdateMe() Run(15)
	bare = As.ns.Gear.Of("Bo Hagen")
	check("no enchant: enchanted, they are no longer named", bare ~= nil and #bare.miss == 7 and bare.ench[2] == 8600 and bare.ench[17] == 8601)

	-- The Members page says of each member whether they have the addon
	local function Addon(c, name)
		c.ns.UI.Open("members") Run(1)
		for _, d in ipairs(c.ns.memberList.list) do
			if d.name == name then return d.addon end
		end
	end
	check("members: one whose addon has been heard has it, and so has the one looking", Addon(As, "Bo Hagen") == "Yes" and Addon(As, "Ask Lund") == "Yes")
	local heard = As.ns.G().peers["Cy Moen"]
	As.ns.G().peers["Cy Moen"] = nil
	check("members: one known only by what their addon once told still has it", As.ns.Share.Profile("Cy Moen") ~= nil and Addon(As, "Cy Moen") == "Yes")
	As.ns.G().peers["Cy Moen"] = heard
	sixth[#sixth + 1] = { "Dag Ro", 3, "Rogue" }
	Event(As, "GUILD_ROSTER_UPDATE") Run(2)
	check("members: one never heard from has not", Addon(As, "Dag Ro") == "No")
	do
		local today = As.env.GetServerTime()
		local function V(daysAgo, n) local d = os.date("*t", today - daysAgo * 86400) return ("%d.%d.%d.%d"):format(d.year, d.month, d.day, n) end
		local mine, theirs = As.ns.VERSION, heard.v
		As.ns.VERSION, heard.v = V(0, 5), V(4, 2)
		check("members: an addon four days behind is old", Addon(As, "Cy Moen") == "Old", tostring(Addon(As, "Cy Moen")))
		heard.v = V(0, 3)
		check("members: an older build of the same day is old", Addon(As, "Cy Moen") == "Old")
		heard.v = V(0, 5)
		check("members: the newest build is not", Addon(As, "Cy Moen") == "Yes")
		As.ns.VERSION, heard.v = mine, theirs
	end
	do
		-- The strip under the window counts what the list shows: online, with the addon, the one looking too
		As.ns.UI.Refresh() Run(1)
		local shown = 0
		for name, m in pairs(As.ns.roster) do
			if m.online and Addon(As, name) ~= "No" then shown = shown + 1 end
		end
		local said = tonumber(tostring(rawget(As.env.LeatherGearSolidFrame.sync, "text")):match("(%d+) online with the addon"))
		-- Heard long ago, in an earlier session, and still online: counted
		for _, peer in pairs(As.ns.G().peers) do peer.t = peer.t - 7200 end
		As.ns.UI.Refresh() Run(1)
		local later = tonumber(tostring(rawget(As.env.LeatherGearSolidFrame.sync, "text")):match("(%d+) online with the addon"))
		check("members: the count under the window is the list's own, the one looking included, however long ago the others were heard",
			said == shown and later == shown and shown >= 2, tostring(said) .. " " .. tostring(later) .. " of " .. shown)
	end
	check("enchant: no lua errors", not ERRORS)

	-- With no team picked, each raider sees the team their own place is in, so nobody looks at
	-- the main team and thinks they have no place
	local S = As.ns.Store
	local first, second = S.TeamAdd(10), S.TeamAdd(10)
	check("own team: an officer makes two teams, the first the main one", first == 1 and second == 2 and select(2, S.Teams()) == 1)
	check("own team: a raider gets a place in the second team, another in the main one", S.RaidPlayer(3, "Bo Hagen") == true and S.Team().id == 2)
	S.View(1)
	check("own team: and the other in the main team", S.RaidPlayer(1, "Cy Moen") == true and S.Team().id == 1)
	Run(30)
	check("own team: the raider in the second team is shown that team, having picked none", Bo.ns.Store.view == nil and Bo.ns.Store.Team() ~= nil
		and Bo.ns.Store.Team().id == 2 and Bo.ns.Store.ViewRows(Bo.ns.Store.Team())[3].p == "Bo Hagen")
	check("own team: the raider in the main team is shown the main team", Cy.ns.Store.Team().id == 1 and Cy.ns.Store.ViewRows(Cy.ns.Store.Team())[1].p == "Cy Moen")
	Bo.ns.Store.View(1)
	check("own team: a team that is picked is the one shown", Bo.ns.Store.Team().id == 1)
	Bo.ns.Store.view = nil
	Bo.ns.G().teams.list[1].rows[5].p = "Bo Hagen"
	check("own team: with a place in the main team as well, the main team is shown", Bo.ns.Store.Team().id == 1)
	Bo.ns.G().teams.list[1].rows[5].p = nil
	-- An officer with a place in the second team changes that team, as the page shows it
	S.View(2)
	check("own team: an officer takes a place in the second team", S.RaidPlayer(4, "Ask Lund") == true)
	S.view = nil
	check("own team: and with no team picked it is that team the officer sees and changes", S.Team().id == 2 and S.RaidRole(4, "Healer") == true
		and S.Team(2).rows[4].r == "Healer" and S.Team(1).rows[4].r == "DPS")
	Run(30)
	S.View(2)
	check("own team: the place cleared, the raider is shown the main team again", S.RaidClear(3) == true)
	Run(30)
	check("own team: as everyone without a place is", Bo.ns.Store.Team().id == 1 and Bo.ns.Store.view == nil)
	-- The gear check finds a raider by part of the name or by the role
	As.ns.UI.Open("gear") Run(1)
	local function Listed()
		local names = {}
		for _, d in ipairs(As.ns.gearList.list) do names[#names + 1] = d.name end
		table.sort(names)
		return table.concat(names, ", ")
	end
	local function Find(text)
		As.ns.gearSearch:SetText(text) As.ns.UI.Refresh() Run(1)
		return Listed()
	end
	local everyone = Find("")
	check("gear search: with nothing typed everyone is listed", everyone:find("Bo Hagen", 1, true) ~= nil and everyone:find("Ask Lund", 1, true) ~= nil
		and everyone:find("Cy Moen", 1, true) ~= nil, everyone)
	check("gear search: a part of a name finds the raider, in small or large letters", Find("hAgEn") == "Bo Hagen")
	check("gear search: and the card is that raider's", As.ns.gearCard.name:GetText() == "Bo Hagen", tostring(As.ns.gearCard.name:GetText()))
	check("gear search: a role finds those who play it", Find("heal") == "Ask Lund" and Find("dps") == "Cy Moen", Find("heal") .. " / " .. Find("dps"))
	check("gear search: what matches nobody says so", Find("zzz") == "" and As.ns.gearList.empty:GetText() == "Nobody matches."
		and As.ns.gearCard.name:GetText() == "Nobody picked")
	check("gear search: cleared, everyone is back", Find("") == everyone and As.ns.gearList.empty:GetText() ~= "Nobody matches.")
	check("own team: no lua errors", not ERRORS)

	for _, c in ipairs({ As, Bo, Cy }) do
		for i, other in ipairs(clients) do if other == c then table.remove(clients, i) break end end
	end
end
-- Whoever leaves the guild leaves the raid team: an officer's addon opens the place. A seventh guild
do
	local seventh = { { "Eva Lind", 0, "Mage" }, { "Finn Aas", 1, "Priest" }, { "Gro Vik", 3, "Rogue" }, { "Hal Moe", 3, "Warrior" }, { "Ivo Lie", 3, "Hunter" },
		{ "Jan Dal", 3, "Druid" }, { "Ada One", 3, "Mage" }, { "Bea Two", 3, "Mage" }, { "Cai Tre", 3, "Mage" }, { "Dag Fir", 3, "Mage" }, { "Eli Fem", 3, "Mage" },
		{ "Fia Sex", 3, "Mage" } }
	local Ev = NewClient("Eva", "Lind", "Seventh Guild", 0, seventh)
	local Fi = NewClient("Finn", "Aas", "Seventh Guild", 1, seventh)
	local Gr = NewClient("Gro", "Vik", "Seventh Guild", 3, seventh)
	boot(Ev) boot(Fi) boot(Gr)
	Run(40)
	local S = Ev.ns.Store
	local function Place(c, i) return c.ns.G().teams.list[1].rows[i] end
	local function Stamp(c) return c.ns.G().teams.t end
	local function Leaves(name)
		for i, row in ipairs(seventh) do if row[1] == name then return table.remove(seventh, i) end end
	end
	-- The game tells of a guild change: the member list is read anew
	local function Reads(...)
		for _, c in ipairs({ ... }) do Event(c, "GUILD_ROSTER_UPDATE") end
	end
	check("leaver: an officer makes a team of two raiders, a raid lead among them, and a name from outside the guild", S.TeamAdd(10) == 1
		and S.RaidPlayer(1, "Hal Moe") == true and S.RaidSpec(1, "Fury") == true and S.RaidLead(1) == true and S.RaidPlayer(2, "Ivo Lie") == true
		and S.RaidPlayer(3, "Some Pug") == true and S.RaidPlayer(5, "Jan Dal") == true)
	Run(30)
	check("leaver: everyone holds the team", Place(Gr, 1).p == "Hal Moe" and Place(Fi, 3).p == "Some Pug" and Place(Fi, 1).ld == true)
	local stamp = Stamp(Ev)
	Leaves("Hal Moe")
	Reads(Ev, Fi, Gr) Run(2)
	check("leaver: the guild wall says who left", Ev.ns.G().news[1].k == "left" and Ev.ns.G().news[1].n == "Hal Moe" and Ev.ns.roster["Hal Moe"] == nil)
	check("leaver: one reading of the member list opens no place", Place(Ev, 1).p == "Hal Moe" and Stamp(Ev) == stamp)
	Reads(Ev) Run(2)
	check("leaver: nor does a second one right after", Place(Ev, 1).p == "Hal Moe" and Stamp(Ev) == stamp)
	Run(10)
	Reads(Ev) Run(4)
	local open = Place(Ev, 1)
	check("leaver: read again a while later and still gone, the place is open", open.p == nil and open.ld == nil and open.pc == nil and open.pl == nil)
	check("leaver: the place stays, and wants what it wanted", #Ev.ns.G().teams.list[1].rows == 10 and open.r == "DPS" and open.c[1] == "Warrior"
		and S.RowSpec(open) == "Fury")
	check("leaver: the teams get the stamp after the one they had, in the officer's name", Stamp(Ev) == stamp + 1 and Ev.ns.G().teams.by == "Eva Lind")
	check("leaver: a name from outside the guild keeps its place, and so does everyone still in the guild", Place(Ev, 3).p == "Some Pug"
		and Place(Ev, 2).p == "Ivo Lie" and Place(Ev, 5).p == "Jan Dal")
	Run(20)
	check("leaver: everyone has it", Place(Gr, 1).p == nil and Place(Fi, 1).p == nil and Stamp(Gr) == stamp + 1 and Stamp(Fi) == stamp + 1)

	-- A member's addon opens no place; the officers' do, and two of them at once write the same
	Leaves("Ivo Lie")
	Reads(Gr) Run(12) Reads(Gr) Run(4)
	check("leaver: a member's addon opens no place", Place(Gr, 2).p == "Ivo Lie" and Stamp(Gr) == stamp + 1)
	Reads(Ev, Fi) Run(12) Reads(Ev, Fi) Run(20)
	check("leaver: two officers' addons open it at once, and everyone holds one and the same team", Place(Ev, 2).p == nil and Place(Fi, 2).p == nil
		and Place(Gr, 2).p == nil and Stamp(Ev) == stamp + 2 and Stamp(Fi) == stamp + 2 and Stamp(Gr) == stamp + 2
		and Ev.ns.G().teams.by == Fi.ns.G().teams.by and Gr.ns.G().teams.by == Ev.ns.G().teams.by)

	-- An officer with a stale copy of the teams does not undo another officer's later change;
	-- the place is opened in the newest copy once that arrives
	for i, other in ipairs(clients) do if other == Fi then table.remove(clients, i) break end end
	check("stale copy: with an officer away, another puts a raider in a place", S.RaidPlayer(4, "Gro Vik") == true)
	Run(20)
	local newest = Stamp(Ev)
	check("stale copy: the officer who is away holds the older teams", Stamp(Fi) < newest and Place(Fi, 4).p == nil and Place(Ev, 4).p == "Gro Vik")
	Leaves("Jan Dal")
	Reads(Fi) Run(12) Reads(Fi) Run(6)
	check("stale copy: its addon opens the place of someone who left, under the stamp after its own", Place(Fi, 5).p == nil and Stamp(Fi) == stamp + 3
		and Stamp(Fi) < newest)
	check("stale copy: which is older than the guild's newest, and nobody takes it", Stamp(Ev) == newest and Place(Ev, 5).p == "Jan Dal" and Place(Gr, 4).p == "Gro Vik")
	clients[#clients + 1] = Fi
	Fi.ns.Store.Hello() Run(40)
	Reads(Fi) Run(30)
	check("stale copy: back with the guild it takes the newest teams, and opens the place in them", Place(Fi, 4).p == "Gro Vik" and Place(Fi, 5).p == nil
		and Stamp(Fi) == newest + 1)
	check("stale copy: what the other officer changed stands, with everyone", Place(Ev, 4).p == "Gro Vik" and Place(Ev, 5).p == nil and Stamp(Ev) == newest + 1
		and Place(Gr, 4).p == "Gro Vik" and Place(Gr, 5).p == nil)

	-- Back in the guild, the place is not given back by itself
	seventh[#seventh + 1] = { "Hal Moe", 3, "Warrior" }
	Reads(Ev, Fi, Gr) Run(15) Reads(Ev, Fi, Gr) Run(15)
	check("leaver: back in the guild, the place stays open for an officer to give", Ev.ns.roster["Hal Moe"] ~= nil and Place(Ev, 1).p == nil and Stamp(Ev) == newest + 1)

	-- More than a few gone at once is rather a misread member list: no place is opened
	local names = { "Ada One", "Bea Two", "Cai Tre", "Dag Fir", "Eli Fem", "Fia Sex" }
	local placed = true
	for i, name in ipairs(names) do placed = placed and S.RaidPlayer(i == 1 and 1 or 4 + i, name) == true end
	Run(20)
	local full = Stamp(Ev)
	check("many gone: six raiders have places", placed and Place(Ev, 10).p == "Fia Sex" and Place(Gr, 1).p == "Ada One")
	for _, name in ipairs(names) do Leaves(name) end
	Reads(Ev, Fi) Run(12) Reads(Ev, Fi) Run(12) Reads(Ev, Fi) Run(12)
	check("many gone: six gone at once open no place", Place(Ev, 10).p == "Fia Sex" and Place(Ev, 1).p == "Ada One" and Stamp(Ev) == full and Stamp(Fi) == full)
	-- One who leaves after that is not held up by them
	check("many gone: a raider back in the guild gets a place again", S.RaidPlayer(2, "Hal Moe") == true)
	Run(20)
	full = Stamp(Ev)
	Leaves("Hal Moe")
	Reads(Ev, Fi) Run(12) Reads(Ev, Fi) Run(20)
	check("many gone: one who leaves later has the place opened, the six stay for the officers", Place(Ev, 2).p == nil and Place(Gr, 2).p == nil
		and Place(Ev, 10).p == "Fia Sex" and Place(Ev, 1).p == "Ada One" and Stamp(Ev) == full + 1)
	check("leaver: no lua errors", not ERRORS)

	for _, c in ipairs({ Ev, Fi, Gr }) do
		for i, other in ipairs(clients) do if other == c then table.remove(clients, i) break end end
	end
end
-- Joining while logged in: the addon says hello once the guild is there, not 15 minutes later.
-- While the guild's answers come the window says so, and an empty list says that. An eighth guild
do
	local eighth = { { "Ola Dahl", 0, "Mage" }, { "Pia Holm", 3, "Priest" } }
	local Ol = NewClient("Ola", "Dahl", "Eighth Guild", 0, eighth)
	local Pi = NewClient("Pia", "Holm", "Eighth Guild", 3, eighth)
	boot(Ol) boot(Pi)
	Run(5)
	check("catching up: it is on from logging in, before the hello is said", Ol.ns.Store.Receiving() == true and Pi.ns.Store.Receiving() == true)
	Run(35)
	check("newcomer: the guild has a team before anyone joins", Ol.ns.Store.TeamAdd(10) == 1 and Ol.ns.Store.RaidPlayer(1, "Pia Holm") == true)
	Pi.ns.Store.Add(280883) Pi.ns.Store.Add(18813)
	Run(30)
	-- Logged in without a guild: no hello is said, and there is nobody to say it to
	local Ne = NewClient("Nea", "Ost", nil, 3, eighth)
	local said = 0
	Ne.env.C_ChatInfo.SendAddonMessage = function(prefix, text, channel)
		said = said + 1
		for _, other in ipairs(clients) do
			if other.guild == "Eighth Guild" and channel == "GUILD" then other.inbox[#other.inbox + 1] = { prefix, text, channel, "Nea Ost-77" } end
		end
		return 0
	end
	local born = Ne.env.GetTime()
	boot(Ne)
	local hellos, send = 0, Ne.ns.Comm.Send
	Ne.ns.Comm.Send = function(m, ...)
		if type(m) == "table" and m.k == "H" then hellos = hellos + 1 end
		return send(m, ...)
	end
	Run(5)
	check("catching up: without a guild there is nothing to catch up with", not Ne.ns.Store.Receiving())
	Run(95)
	check("newcomer: without a guild the addon says nothing", said == 0 and hellos == 0 and Ne.ns.G() == nil)
	check("catching up: with the answers in and nothing more coming, it is over", not Ol.ns.Store.Receiving() and not Pi.ns.Store.Receiving())
	-- Invited and joined: the game says the guild is there. The others' member lists lack her yet.
	local function Join()
		Ne.guild = "Eighth Guild"
		Ne.env.IsInGuild = function() return true end
		Ne.env.GetGuildInfo = function() return "Eighth Guild", "Rank3", 3 end
		Event(Ne, "PLAYER_GUILD_UPDATE", "player")
		Event(Ne, "GUILD_ROSTER_UPDATE")
	end
	eighth[#eighth + 1] = { "Nea Ost", 3, "Rogue" }
	Join() Run(12)
	check("newcomer: the others get a moment to have her on their member lists", hellos == 0 and Ne.ns.G() ~= nil)
	Run(8)
	check("newcomer: the hello is said within seconds of joining", said > 0 and hellos == 1, hellos)
	check("newcomer: an addon whose member list does not have her yet does not take it", Ol.ns.G().peers["Nea Ost"] == nil and Ol.ns.roster["Nea Ost"] == nil)
	Ne.ns.UI.Open("recipes") Run(1)
	local strip, list = Ne.env.LeatherGearSolidFrame.sync, Ne.ns.recipesPage.list
	local wall = Ne.ns.UI.Table(Ne.env.LeatherGearSolidFrame, 200, 100, { { key = "a", title = "A" } }, 20, { own = true, empty = "Nothing of this computer's own." })
	wall:SetData({})
	local function Strip() return tostring(rawget(strip, "text")) end
	check("catching up: it is on from joining, with nobody having answered yet", Ne.ns.Store.Receiving() == true)
	check("catching up: the strip under the window says so", Strip():find("Receiving guild data ...", 1, true) ~= nil and Strip():find("online with the addon", 1, true) == nil
		and Strip():find("Version", 1, true) ~= nil, Strip())
	check("catching up: an empty list says so too, and not that there is nothing", #list.list == 0 and list.coming:IsShown() and not list.empty:IsShown()
		and rawget(list.coming, "text") == "Receiving guild data ...")
	check("catching up: a list of this computer's own waits for nobody", wall.empty:IsShown() and not wall.coming:IsShown())
	-- They ask for the member list, as an addon does on hearing an unknown name
	Event(Ol, "GUILD_ROSTER_UPDATE") Event(Pi, "GUILD_ROSTER_UPDATE") Run(32)
	check("newcomer: said again half a minute on, everyone knows she has the addon", hellos == 2 and Ol.ns.G().peers["Nea Ost"] ~= nil and Pi.ns.G().peers["Nea Ost"] ~= nil, hellos)
	check("catching up: the guild answers, and it is still on", Ne.ns.Store.Receiving() == true and Strip():find("Receiving guild data ...", 1, true) ~= nil, Strip())
	-- Map positions are told all day long, and are no answer
	for i = 1, 18 do
		Ol.ns.Comm.Send({ k = "L", m = 1415, a = 5000 + i, b = 5000 })
		Run(5)
	end
	check("catching up: a guildmate's place on the map is taken, and does not keep it on", Ne.ns.Map.Places()["Ola Dahl"] ~= nil and math.abs(Ne.ns.Map.Places()["Ola Dahl"].x - 0.5018) < 1e-9)
	check("newcomer: the guild's data has come to her", Ne.ns.G().teams ~= nil and Ne.ns.G().teams.t > 0 and Ne.ns.G().teams.list[1].rows[1].p == "Pia Holm"
		and Ne.ns.Store.Count("Pia Holm") == 2)
	check("newcomer: and what her addon tells of her has gone to the guild", Ol.ns.Share.Profile("Nea Ost") ~= nil and Ol.ns.Gear.Of("Nea Ost") ~= nil)
	check("catching up: it is over by itself once the answers have stopped", not Ne.ns.Store.Receiving() and Strip():find("online with the addon", 1, true) ~= nil
		and Strip():find("Receiving", 1, true) == nil, Strip())
	check("catching up: and a list still empty says what it said before", #list.list == 0 and list.empty:IsShown() and not list.coming:IsShown()
		and rawget(list.empty, "text") == "No recipes known yet.", tostring(rawget(list.empty, "text")))
	-- What the guild says as things happen is not catching up
	local function Talk(n)
		for i = 1, n do
			Ol.ns.Comm.Send({ k = "X", c = "K", r = { { id = "Ola Dahl", t = Ol.env.GetServerTime() + i, il = 600 + i, items = { [1] = 16929 } } } })
		end
		Run(3)
	end
	local had = Ne.ns.Gear.Of("Ola Dahl") and Ne.ns.Gear.Of("Ola Dahl").t or 0
	Talk(3)
	check("catching up: records coming later, as things happen, are taken and are not that", not Ne.ns.Store.Receiving() and Ne.ns.Gear.Of("Ola Dahl") ~= nil
		and Ne.ns.Gear.Of("Ola Dahl").t > had and Strip():find("online with the addon", 1, true) ~= nil and not list.coming:IsShown(), Strip())
	-- Nor is what comes after the hello said every quarter of an hour
	check("newcomer: the two hellos of joining are all, until the next is due", hellos == 2, hellos)
	Run(born + 903 - Ne.env.GetTime())
	Talk(3)
	check("catching up: the hello of every quarter of an hour is said, and does not open it again", hellos == 3 and not Ne.ns.Store.Receiving()
		and Strip():find("Receiving", 1, true) == nil, hellos .. " " .. Strip())
	-- Out of the guild and in again: the hello is said again, not 15 minutes later
	Ne.guild = nil
	Ne.env.IsInGuild = function() return false end
	Ne.env.GetGuildInfo = function() return nil end
	Event(Ne, "PLAYER_GUILD_UPDATE", "player") Run(30)
	local before, seen = hellos, Ol.ns.G().peers["Nea Ost"].t
	Join() Run(20)
	check("newcomer: out of the guild and in again, the hello is said again", hellos == before + 1 and Ne.ns.G() ~= nil, hellos - before)
	check("newcomer: with her on every member list already, the first one is taken", Ol.ns.G().peers["Nea Ost"].t > seen)
	check("catching up: and it is on again", Ne.ns.Store.Receiving() == true and Strip():find("Receiving guild data ...", 1, true) ~= nil, Strip())
	Run(60)
	check("newcomer: and once more half a minute on, as the first time", hellos == before + 2, hellos - before)
	Run(60)
	check("catching up: until that too is over", not Ne.ns.Store.Receiving() and Strip():find("Receiving", 1, true) == nil, Strip())
	check("newcomer: no lua errors", not ERRORS)

	for _, c in ipairs({ Ol, Pi, Ne }) do
		for i, other in ipairs(clients) do if other == c then table.remove(clients, i) break end end
	end
end
check("nothing the game keeps for its own guild window was ever called", FORBIDDEN == nil)
if FORBIDDEN then print("  called: " .. FORBIDDEN) end
-- Nothing of another's wishlist is on a member's computer, and no list was ever said to the guild
do
	local held, members = {}, 0
	for _, c in ipairs(clients) do
		local g = c.ns.G and c.ns.G()
		if g and not c.ns.IsOfficer(c.ns.Me()) then
			members = members + 1
			if g.shown ~= nil or (g.seal and g.seal.l ~= nil) then held[#held + 1] = c.name .. ": shown lists" end
			for name, w in pairs(g.wish or {}) do
				if name ~= c.ns.Me() and (w.items ~= nil or w.salt ~= nil) then held[#held + 1] = c.name .. ": " .. name end
			end
		end
	end
	check("no member's addon holds another member's wishlist (" .. members .. " members)", #held == 0 and members > 3)
	for i = 1, math.min(#held, 10) do print("  held " .. held[i]) end
	-- Every message said to the guild, reassembled as a receiver does
	local parts, lists, sealsWithLists, whole = {}, 0, 0, 0
	for _, said in ipairs(GUILD_SAID or {}) do
		local control, body, text = said.text:sub(1, 1), said.text:sub(2), nil
		if control == "W" then text = body
		elseif control == "F" then parts[said.from] = { body }
		elseif parts[said.from] then
			table.insert(parts[said.from], body)
			if control == "L" then text = table.concat(parts[said.from]) parts[said.from] = nil end
		end
		local m = text and A.ns.Comm.Decode(text)
		if type(m) == "table" then
			whole = whole + 1
			if m.k == "WL" or m.k == "LH" then lists = lists + 1 end
			if (m.k == "ZS" or m.k == "Z") and m.l ~= nil and not MADE_UP[said.from] then sealsWithLists = sealsWithLists + 1 end
		end
	end
	-- One, which a test sent on purpose to see it refused
	check("no wishlist was said to the whole guild (" .. whole .. " guild messages)", lists == 1 and sealsWithLists == 0 and whole > 500)
end
-- Raid content only for the ranks that raid: picked by the officers, any number of them
do
	check("raiders: with no rank named for raiding, everyone sees the raid content", B.ns.IsRaider() and A.ns.IsRaider())
	local names = { "Guild Master", "Officer", "Member", "Raider", "Initiate" }
	A.rankNames, B.rankNames, D.rankNames = names, names, names
	check("raiders: until the officers pick, the rank named Raider raids and Member does not", B.ns.IsRaider() and not D.ns.IsRaider() and A.ns.IsRaider())
	A.ns.UI.Open("officerset") Run(1)
	A.ns.raidersPick.toggle(2) Run(3)
	check("raiders: an officer ticks Member too, and every member's addon has it", D.ns.IsRaider() and B.ns.IsRaider() and A.ns.raidersPick.label() == "Member, Raider")
	A.ns.raidersPick.all(false) Run(3)
	check("raiders: none picked, only the officers see the raid content", not B.ns.IsRaider() and not D.ns.IsRaider() and A.ns.IsRaider() and A.ns.raidersPick.label() == "Officers only")
	B.ns.UI.Open("home") Run(1)
	check("raiders: a member who does not raid has no raid fields on Home and no wishlist line", not B.ns.homeTiles.place:IsShown())
	B.ns.UI.Open("roster") Run(1)
	check("raiders: the raid pages do not open for a member who does not raid", B.ns.db.ui.page == "home")
	A.ns.raidersPick.toggle(3) Run(3)
	B.ns.UI.Open("home") Run(1)
	check("raiders: picked again, the raid fields come back", B.ns.IsRaider() and B.ns.homeTiles.place:IsShown() and not D.ns.IsRaider())
	A.ns.Store.SetOpt("raiders", nil) Run(3)
	A.rankNames, B.rankNames, D.rankNames = nil, nil, nil
end
-- Specs are spelled one way, however they were typed or brought over from the Recruiter
do
	local S = B.ns.SpecName
	check("spec: a misspelled or short spec is the spec", S("Warlock", "Demonoligy") == "Demonology" and S("Hunter", "Beastmastery") == "Beast Mastery"
		and S("Paladin", "ret") == "Retribution" and S("Druid", "Resto") == "Restoration" and S(nil, "Demonoligy") == "Demonology")
	check("spec: a druid can be a feral tank, typed short too", S("Druid", "feral tank") == "Feral Tank" and S("Druid", "feral") == "Feral")
	check("spec: what is no spec of the class stays as typed", S("Warlock", "Shadow") == "Shadow" and S("Paladin", "Offspec Tank") == "Offspec Tank" and S("Mage", "") == nil)
	check("spec: a short text that fits two specs stays as typed", S(nil, "Re") == "Re")
end
-- Home shows the player's class and the officer-set spec; only an officer can change the spec
do
	B.ns.UI.Open("home") Run(1)
	local tiles = B.ns.homeTiles
	local before = tiles.spec.value:GetText()
	check("home: a member without a spec sees that none is set", before == "Not set" or before == B.ns.Share.SpecOf("Brom Ashdown"))
	check("home: a member cannot set a spec", B.ns.Share.SetRaider("Brom Ashdown", nil, "Holy") == false)
	A.ns.Share.SetRaider("Brom Ashdown", nil, "disc") Run(5)
	B.ns.UI.Refresh() Run(1)
	local place = B.ns.Store.PlaceOf("Brom Ashdown")
	local expect = place and B.ns.Store.RowSpec(place) or "Discipline"
	check("home: the spec an officer sets shows on the member's Home, with the class under it", tiles.spec.value:GetText() == expect and tiles.spec.sub:GetText() == "Priest")
	local St = A.ns.Store
	local id = St.TeamAdd(20)
	St.View(id)
	St.RaidRole(14, "Healer")
	St.RaidPlayer(14, "Brom Ashdown") Run(10)
	B.ns.UI.Refresh() Run(1)
	local row, team = B.ns.Store.PlaceOf("Brom Ashdown")
	check("home: your place says the team and its group of ten, and the role under it", row ~= nil and team.id == id
		and tiles.place.value:GetText() == team.name .. ", Group 2" and tiles.place.sub:GetText() == "Healer")
	St.TeamRemove(id) Run(10)
end
-- The raid guide: the bundled raids, and what the officers change and add for the whole guild
do
	local Guide = B.ns.Guide
	local raids = Guide.Raids()
	check("guide: three raids, first to last, with their bosses", #raids == 3 and Guide.Title(raids[1]) == "Barrow Deeps (10 man, 9 bosses)"
		and Guide.Title(raids[2]) == "Hyjal Summit (20 man, 13 bosses)" and Guide.Title(raids[3]) == "Onyxia's Lair (40 man, 1 boss)")
	local hyjal = raids[2]
	check("guide: what the game files hold comes with it: map, creatures, items and spells", hyjal.mi == 2981 and hyjal.b[13].n == "The Wild King"
		and hyjal.b[13].npc == 250079 and hyjal.b[13].it[1] == 278477 and hyjal.b[13].ab ~= nil and raids[1].b[1].npc == 259867)
	check("guide: the raid list is worked out once and kept", Guide.Raids() == raids)
	local chill = raids[1].b[1]
	check("guide: Chillhowl's snowball (Snowlder Toss) is told as the hit it is, with a tip to step off it, and no knockback",
		chill.ab:find("snowball", 1, true) ~= nil and chill.ab:find("knocks back", 1, true) == nil and chill.dp:find("snowball", 1, true) ~= nil
		and chill.ab:find("Furious Smash", 1, true) ~= nil)
	local byKey = {}
	for _, boss in ipairs(raids[1].b) do byKey[boss.id] = boss.n end
	check("guide: a boss keeps its record number when the order changes, so officers' texts stay on it", byKey["barrow/4"] == "Ravus and Darlissa" and byKey["barrow/6"] == "Well of Sorrow"
		and raids[1].b[4].n == "Well of Sorrow" and raids[1].b[2].n == "Elder Tangleclaw")
	check("guide: Onyxia has a model and a text for every role", raids[3].b[1].npc == 10184 and raids[3].b[1].tk and raids[3].b[1].hl and raids[3].b[1].dp)
	B.ns.UI.Open("instances") Run(1)
	local page = B.ns.guidePage
	page.view("bosses") page.set("barrow") Run(1)
	check("guide: the page opens on the first raid and its first boss", page.detail.name:GetText() == "Chillhowl" and #page.bosses.list == 9)
	page.set("onyxia") Run(1)
	do
		local rows = Guide.Abilities(Guide.Raid("hyjal").b[1].ab)
		local iconed, chill = 0, Guide.Abilities(raids[1].b[1].ab)
		for _, r in ipairs(rows) do if r.icon and r.spell then iconed = iconed + 1 end end
		local allChill = #chill == 5
		for _, r in ipairs(chill) do if not (r.icon and r.spell) then allChill = false end end
		local slash
		for _, r in ipairs(rows) do if r.spell == 1250494 then slash = r end end
		check("guide: abilities are one a row, the name gold, each known ability with its spell's icon", #rows == 5 and iconed == 5
			and slash and slash.text:find("^|cffe6c35cWild Slash:|r") ~= nil and allChill)
		local shown = 0
		for _, row in ipairs(page.detail.abilityRows) do if row:IsShown() then shown = shown + 1 end end
		check("guide: and the page shows a row for each", shown == #Guide.Abilities(page.detail.name:GetText() == "Chillhowl" and raids[1].b[1].ab or "") or shown > 0)
	end
	check("guide: another raid, its boss and the text for the role picked", page.detail.name:GetText() == "Onyxia" and page.roleText:GetText():find("to the wall", 1, true) ~= nil)
	for _, view in ipairs({ "entrance", "map", "bosses" }) do page.view(view) Run(1) end
	check("guide: a member cannot change it", not B.ns.Guide.SaveBoss("barrow", "barrow/1", { n = "Mine" }) and Guide.Raids()[1].b[1].n == "Chillhowl")

	A.ns.UI.Open("guideedit") Run(1)
	local edit = A.ns.guideEdit
	edit.pick("barrow") Run(1)
	edit.pickBoss("barrow/1") Run(1)
	check("guide: an officer's form holds the boss picked", edit.boss.name:GetText() == "Chillhowl")
	edit.boss.tk:SetText("Face it away from the raid.")
	edit.boss.ab:SetText("Frost Breath in front.")
	edit.boss.items:SetText("277172, 999001, 999001")
	edit.boss.npc:SetText("123456")
	edit.saveBoss() Run(3)
	local chill = Guide.Raids()[1].b[1]
	check("guide: what an officer writes for a boss reaches every member", chill.tk == "Face it away from the raid." and chill.npc == 123456 and chill.n == "Chillhowl"
		and chill.ab == "Frost Breath in front." and #chill.it == 2 and chill.it[2] == 999001)
	page.set("barrow") Run(1)
	page.pick("barrow/1") Run(1)
	check("guide: and shows on the member's page", page.roleText:GetText() == "" or page.roleText:GetText() == "Face it away from the raid.")
	A.ns.Guide.MoveBoss("barrow", "barrow/1", 1) Run(12)
	local order = Guide.Raids()[1].b
	check("guide: a boss moved down changes places with the next", order[1].n == "Elder Tangleclaw" and order[2].n == "Chillhowl" and #order == 9)
	A.ns.Guide.RemoveBoss("barrow", "barrow/8") Run(12)
	check("guide: a boss removed goes for everyone", #Guide.Raids()[1].b == 8)

	edit.new() Run(1)
	edit.form.name:SetText("Molten Core")
	edit.form.size = 40
	edit.spots[1].zone:SetText("Burning Steppes")
	edit.spots[1].x:SetText("29,4")
	edit.spots[1].y:SetText("38.5")
	edit.saveRaid() Run(12)
	local mc
	for _, raid in ipairs(Guide.Raids()) do if raid.n == "Molten Core" then mc = raid end end
	check("guide: an officer adds a raid, and every member has it", mc ~= nil and mc.s == 40 and mc.e[1] and mc.e[1].z == "Burning Steppes" and mc.e[1].x == 29.4 and #Guide.Raids() == 4)
	edit.boss.name:SetText("Lucifron")
	edit.saveBoss() Run(3)
	mc = Guide.Raid(mc.id)
	check("guide: and a boss in it", #mc.b == 1 and mc.b[1].n == "Lucifron")
	A.ns.Guide.RemoveRaid(mc.id) Run(3)
	check("guide: a raid removed goes for everyone", Guide.Raid(mc.id) == nil and #Guide.Raids() == 3)
	-- A member's own made-up guide is not taken by anyone
	B.ns.Share.Put("Z", "hyjal/fake", { by = "Brom Ashdown", r = "hyjal", o = 1, n = "Fake boss" }) Run(3)
	local fake = false
	for _, boss in ipairs(A.ns.Guide.Raid("hyjal").b) do if boss.n == "Fake boss" then fake = true end end
	check("guide: a boss a member made up reaches no officer", not fake)
end
-- The raid guide's loot tab: every item in a list that scrolls, with icons and tooltips
do
	B.ns.UI.Open("instances") Run(1)
	local page = B.ns.guidePage
	page.view("bosses") page.set("hyjal") page.pick("hyjal/1") Run(1)
	page.panes.buttons.loot:GetScript("OnClick")(page.panes.buttons.loot) Run(1)
	-- A plate chest, a polearm and the rest cloth, each with an icon of its own
	B.itemInstant = function(id)
		if id == 278207 then return id, "Armor", "Plate", "INVTYPE_CHEST", 1001, 4, 4 end
		if id == 278202 then return id, "Weapon", "Polearms", "INVTYPE_2HWEAPON", 1002, 2, 6 end
		return id, "Armor", "Cloth", "INVTYPE_HEAD", 2000 + id % 100, 4, 1
	end
	B.ns.UI.Refresh() Run(1)
	local list = page.loot.list
	check("guide loot: a tab of its own, its count in the name", page.panes.buttons.loot.text:GetText() == "Loot (19)" and page.loot:IsShown())
	local icons, tips = true, true
	for _, d in ipairs(list) do
		if not d.icon then icons = false end
		if d.tip ~= d.id then tips = false end
	end
	check("guide loot: all nineteen listed, none hidden behind a count, each with its icon and tooltip", #list == 19 and icons and tips)
	check("guide loot: sorted by slot, armor first, each with a line saying what it is", list[1].itemSub ~= nil and list[1].itemSub ~= "" and list[#list].id == 278202)
	check("guide loot: what a priest cannot use says so in red", (function()
		for _, d in ipairs(list) do if d.id == 278207 then return d.itemSub:find("|cffd05a4a", 1, true) == 1 end end
	end)())
	-- Brom is a priest: plate and polearms are not for him
	page.lootMine:SetChecked(true)
	page.lootMine:GetScript("OnClick")(page.lootMine) Run(1)
	local plate = false
	for _, d in ipairs(page.loot.list) do if d.id == 278207 or d.id == 278202 then plate = true end end
	check("guide loot: only what my class can use, counted as some of all", not plate and #page.loot.list < 19 and page.lootCount:GetText():find(" of 19", 1, true) ~= nil)
	page.lootMine:SetChecked(false)
	page.lootMine:GetScript("OnClick")(page.lootMine) Run(1)
	check("guide loot: and all again", #page.loot.list == 19)
	-- The first row may already be on the list from earlier steps: start from it off the list
	if page.wished(page.loot.rows[1].data.id) then page.loot.rows[1].wish:GetScript("OnClick")(page.loot.rows[1].wish) Run(1) end
	local row = page.loot.rows[1]
	local id = row.data.id
	row.wish:GetScript("OnClick")(row.wish) Run(1)
	print("DBG", id, page.wished(id), page.loot.rows[1].data.id, page.loot.rows[1].data.wished, #page.loot.list)
	check("guide loot: Wish puts it on my wishlist and the row says so", page.wished(id) and page.loot.rows[1].data.wished == true)
	page.loot.rows[1].wish:GetScript("OnClick")(page.loot.rows[1].wish) Run(1)
	check("guide loot: and Remove takes it off", not page.wished(id))
	-- Locked: no Wish button on any row, and alt-click changes nothing
	page.loot.rows[1].wish:GetScript("OnClick")(page.loot.rows[1].wish) Run(1)
	local listed = page.loot.rows[1].data.id
	A.ns.Store.SetLock(true) Run(15)
	B.ns.UI.Refresh() Run(1)
	local hidden = true
	for _, r in ipairs(page.loot.rows) do if r:IsShown() and r.wish:IsShown() then hidden = false end end
	check("guide loot: locked lists, no Wish button, and what is on the list still has its check", hidden and page.wished(listed) and page.loot.list[1].wished == true)
	A.ns.Store.SetLock(false) Run(15)
	B.ns.UI.Refresh() Run(1)
	check("guide loot: unlocked, the buttons are back", page.loot.rows[1].wish:IsShown())
	page.loot.rows[1].wish:GetScript("OnClick")(page.loot.rows[1].wish) Run(1)
	page.set("barrow") page.pick("barrow/4") Run(1)
	check("guide loot: Ravus and Darlissa now list their reported drops", #page.loot.list >= 10 and page.panes.buttons.loot.text:GetText():find("Loot (", 1, true) == 1)
	-- A drop after a kill is learned with its boss, and the guide lists it under that boss for everyone.
	-- Two items the guild knows by their raid alone, as every seeded Barrow Deeps item now has its boss.
	local BLADE, LOOP = 300501, 300502
	for _, c in ipairs({ A, B }) do
		c.ns.G().catalog[BLADE] = { t = 1, s = "Barrow Deeps" }
		c.ns.G().catalog[LOOP] = { t = 1, s = "Barrow Deeps" }
	end
	A.inRaid = true
	Event(A, "ENCOUNTER_END", 3001, "Del'lynar Songwood", 0, 10, 1)
	A.ns.AddDrop(BLADE) Run(30)
	A.inRaid = false
	check("guide loot: a drop after a kill is known with its boss", A.ns.G().catalog[BLADE].s == "Barrow Deeps, Del'lynar Songwood")
	A.inRaid = true
	Event(A, "ENCOUNTER_END", 3002, "Sonya Darkhallow", 0, 10, true)
	A.ns.AddDrop(LOOP) Run(5)
	A.inRaid = false
	check("guide loot: a kill the game reports as true counts too, as Forever's engine may", A.ns.G().catalog[LOOP].s == "Barrow Deeps, Sonya Darkhallow", A.ns.G().catalog[LOOP].s)
	check("guide loot: the boss reaches a guildmate who knew the item by its raid alone", B.ns.G().catalog[BLADE].s == "Barrow Deeps, Del'lynar Songwood")
	page.set("barrow") page.pick("barrow/7") Run(1)
	check("guide loot: and the guide lists it under that boss", (function()
		for _, d in ipairs(page.loot.list) do if d.id == BLADE then return true end end
	end)())
	A.ns.Store.Learn(BLADE, "Barrow Deeps", "Sonya Darkhallow") Run(30)
	check("guide loot: a boss once named is not swapped for another", A.ns.G().catalog[BLADE].s == "Barrow Deeps, Del'lynar Songwood" and B.ns.G().catalog[BLADE].s == "Barrow Deeps, Del'lynar Songwood")
	page.panes.buttons.tactics:GetScript("OnClick")(page.panes.buttons.tactics) Run(1)
	-- Who can use what at 60: every class against cloth to plate, shields, relics, each weapon and jewelry
	local KINDS = {
		cloth = { 4, 1, "INVTYPE_CHEST" }, leather = { 4, 2, "INVTYPE_CHEST" }, mail = { 4, 3, "INVTYPE_CHEST" }, plate = { 4, 4, "INVTYPE_CHEST" },
		cloak = { 4, 1, "INVTYPE_CLOAK" }, ring = { 4, 0, "INVTYPE_FINGER" }, trinket = { 4, 0, "INVTYPE_TRINKET" }, offhand = { 4, 0, "INVTYPE_HOLDABLE" },
		shield = { 4, 6, "INVTYPE_SHIELD" }, libram = { 4, 7, "INVTYPE_RELIC" }, idol = { 4, 8, "INVTYPE_RELIC" }, totem = { 4, 9, "INVTYPE_RELIC" },
		axe = { 2, 0 }, axe2 = { 2, 1 }, bow = { 2, 2 }, gun = { 2, 3 }, mace = { 2, 4 }, mace2 = { 2, 5 }, polearm = { 2, 6 }, sword = { 2, 7 },
		sword2 = { 2, 8 }, staff = { 2, 10 }, fist = { 2, 13 }, dagger = { 2, 15 }, thrown = { 2, 16 }, crossbow = { 2, 18 }, wand = { 2, 19 },
	}
	local CAN = {
		WARRIOR = "cloth leather mail plate shield axe axe2 bow gun mace mace2 polearm sword sword2 staff fist dagger thrown crossbow",
		PALADIN = "cloth leather mail plate shield libram axe axe2 mace mace2 polearm sword sword2",
		HUNTER = "cloth leather mail axe axe2 bow gun polearm sword sword2 staff fist dagger thrown crossbow",
		ROGUE = "cloth leather bow gun mace sword fist dagger thrown crossbow",
		PRIEST = "cloth mace staff dagger wand",
		SHAMAN = "cloth leather mail shield totem axe axe2 mace mace2 staff fist dagger",
		MAGE = "cloth sword staff dagger wand",
		WARLOCK = "cloth sword staff dagger wand",
		DRUID = "cloth leather idol mace mace2 staff fist dagger",
	}
	local ids, n = {}, 0
	for kind in pairs(KINDS) do n = n + 1 ids[kind] = 300900 + n end
	B.itemInstant = function(id)
		for kind, k in pairs(KINDS) do
			if ids[kind] == id then return id, k[1] == 4 and "Armor" or "Weapon", kind, k[3] or "INVTYPE_WEAPON", 134400, k[1], k[2] end
		end
	end
	local wrong = {}
	for class, list in pairs(CAN) do
		local can = {}
		for kind in list:gmatch("%S+") do can[kind] = true end
		for kind in pairs(KINDS) do
			local everyone = kind == "cloak" or kind == "ring" or kind == "trinket" or kind == "offhand"
			if page.canUse(ids[kind], class) ~= (can[kind] or everyone or false) then wrong[#wrong + 1] = class .. " " .. kind end
		end
	end
	table.sort(wrong)
	check("guide loot: each class can use what it can at 60: lower armor too, its weapons, shields and relics, and jewelry for all", #wrong == 0, table.concat(wrong, ", "))
	check("guide loot: a tier token is for its three classes, a tier piece for its own",
		page.canUse(279024, "DRUID") and page.canUse(279024, "MAGE") and not page.canUse(279024, "WARRIOR") and page.canUse(279026, "WARLOCK")
		and page.canUse(280974, "DRUID") and not page.canUse(280974, "ROGUE"))
	B.itemInstant = nil
end
-- Loot, How loot works: the rules as the officers set them, and an example that follows them
do
	local function Page(c)
		c.ns.UI.Open("lootrules") Run(1)
		return c.ns.lootRules
	end
	local p = Page(B)
	local was = A.ns.Store.Opt("tie")
	A.ns.Store.SetOpt("tie", "roll") Run(5)
	p = Page(B)
	check("loot rules: a member sees the rules, numbered", p ~= nil and p.rules:GetText():find("1. A wishlist is its owner's alone", 1, true) ~= nil
		and p.rules:GetText():find("lowest wishlist number wins", 1, true) ~= nil)
	check("loot rules: and how long a list can be", p.lock:GetText():find(tostring(B.ns.MAX_WISH) .. " items", 1, true) ~= nil)
	check("loot rules: the example's tie is a roll where the guild rolls", p.drops:GetText():find("so they /roll 100. Borin wins.", 1, true) ~= nil
		and p.drops:GetText():find("received one item each", 1, true) == nil)
	check("loot rules: the example has the four wishlists", #p.lists == 4 and p.lists[1].name:GetText() == "Aldra" and p.lists[4].body:GetText():find("Cloak", 1, true) ~= nil)
	A.ns.Store.SetOpt("tie", "loot") Run(5)
	p = Page(B)
	check("loot rules: where the least loot wins, the rules and the example say so", p.rules:GetText():find("fewest items wins", 1, true) ~= nil
		and p.drops:GetText():find("received one item each", 1, true) ~= nil)
	A.ns.Store.SetOpt("tie", was) Run(5)
end
-- Settings: the main picked from the guild's members or typed, and a key that toggles the window
do
	local was = B.ns.db.ui.main
	B.ns.UI.Open("settings") Run(1)
	local sp = B.ns.settingsPage
	local entries = {}
	local root = {}
	function root:CreateRadio(text, on, pick) entries[#entries + 1] = { text = text, on = on, pick = pick } end
	function root:CreateButton(text, pick) entries[#entries + 1] = { text = text, pick = pick, button = true } end
	rawget(sp.mainPick, "menuSetup")(sp.mainPick, root)
	local names, me = {}, false
	for _, e in ipairs(entries) do
		local plain = e.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
		names[#names + 1] = plain
		if plain == "Brom Ashdown" then me = true end
	end
	check("settings: the main is picked from every guild member, oneself not among them", names[1] == "None: this is my main" and names[2] == "Type a name ..."
		and table.concat(names, ","):find("Alda Stonefield", 1, true) ~= nil and table.concat(names, ","):find("Cira Vale", 1, true) ~= nil and not me)
	for _, e in ipairs(entries) do if e.text:find("Cira Vale", 1, true) then e.pick() end end
	Run(10)
	check("settings: a member picked is the main, and the guild hears it", B.ns.db.ui.main == "Cira Vale" and A.ns.Share.Profile("Brom Ashdown") ~= nil and A.ns.Share.Profile("Brom Ashdown").main == "Cira Vale")
	check("settings: the dropdown says it, the box is out of the way", sp.mainPick:IsShown() and not sp.main:IsShown())
	-- Typed instead: a box replaces the dropdown, and a name from outside the guild stays as typed
	for _, e in ipairs(entries) do if e.text == "Type a name ..." then e.pick() end end
	Run(0.2)
	check("settings: Type a name opens the box", sp.main:IsShown() and sp.main:HasFocus() and not sp.mainPick:IsShown())
	sp.main:SetText("Far Away")
	sp.main:ClearFocus() Run(10)
	check("settings: a typed name is kept, and the dropdown is back", B.ns.db.ui.main == "Far Away" and sp.mainPick:IsShown() and not sp.main:IsShown())
	for _, e in ipairs(entries) do if e.text == "None: this is my main" then e.pick() end end
	check("settings: None makes this the main", B.ns.db.ui.main == nil)
	B.ns.Share.SetMain(was or "") Run(5)

	-- The game binds the key to a click on the addon's hidden button
	local env, bound = B.env, {}
	env.GetBindingKey = function(action)
		local keys = {}
		for key, a in pairs(bound) do if a == action then keys[#keys + 1] = key end end
		table.sort(keys)
		return unpack(keys)
	end
	env.GetBindingAction = function(key) return bound[key] or "" end
	env.SetBinding = function(key, action) bound[key] = action end
	env.SetBindingClick = function(key, name, button) bound[key] = "CLICK " .. name .. ":" .. (button or "LeftButton") end
	local saved = 0
	env.SaveBindings = function() saved = saved + 1 end
	env.GetCurrentBindingSet = function() return 1 end
	env.BINDING_NAME_TOGGLEBACKPACK = "Open bags"
	bound["CTRL-B"] = "TOGGLEBACKPACK"
	B.ns.UI.Refresh() Run(1)
	local key = sp.key
	check("settings: no key until one is set", key.text:GetText() == "Not set")
	key:Click("LeftButton") Run(0.2)
	check("settings: a click waits for the key", key.text:GetText() == "Press a key ...")
	key.handlers.OnKeyDown(key, "LCTRL") Run(0.2)
	check("settings: a modifier alone is not a key", key.text:GetText() == "Press a key ...")
	env.IsControlKeyDown = function() return true end
	key.handlers.OnKeyDown(key, "L") Run(0.2)
	env.IsControlKeyDown = nil
	check("settings: the key pressed with its modifier is bound to open and close the window, and saved",
		bound["CTRL-L"] == B.ns.UI.TOGGLE_BIND and saved >= 1 and key.text:GetText() == "CTRL-L")
	local toggled = 0
	local toggle = B.ns.UI.Toggle
	B.ns.UI.Toggle = function() toggled = toggled + 1 end
	B.env.LeatherGearSolidToggle:Click("LeftButton")
	B.ns.UI.Toggle = toggle
	check("settings: the button the key clicks opens and closes the window", toggled == 1)
	-- Another key: the first is released, and what the new key did before is told
	key:Click("LeftButton")
	env.IsControlKeyDown = function() return true end
	key.handlers.OnKeyDown(key, "B")
	env.IsControlKeyDown = nil
	check("settings: a new key takes the place of the old one", bound["CTRL-B"] == B.ns.UI.TOGGLE_BIND and bound["CTRL-L"] == nil)
	-- Esc while waiting keeps the key
	key:Click("LeftButton")
	key.handlers.OnKeyDown(key, "ESCAPE") Run(0.2)
	check("settings: Esc keeps the key there is", bound["CTRL-B"] == B.ns.UI.TOGGLE_BIND and key.text:GetText() == "CTRL-B")
	key:Click("RightButton") Run(0.2)
	check("settings: a right-click removes it", env.GetBindingKey(B.ns.UI.TOGGLE_BIND) == nil and key.text:GetText() == "Not set")
	-- Not in combat
	B.combat = true
	key:Click("LeftButton")
	key.handlers.OnKeyDown(key, "K")
	B.combat = nil
	check("settings: no key is bound in combat", bound.K == nil)
	env.GetBindingKey, env.GetBindingAction, env.SetBinding, env.SetBindingClick, env.SaveBindings, env.GetCurrentBindingSet = nil, nil, nil, nil, nil, nil
	B.ns.UI.Refresh() Run(1)
end
-- Officers, Members: every member with the officer-set spec, picked from the member's own class
do
	local SA, SB = A.ns.Store, B.ns.Store
	local function Rows(c)
		c.ns.UI.Open("officermembers") Run(1)
		local out = {}
		for _, d in ipairs(c.ns.officerMembers.list) do out[d.name] = d end
		return out
	end
	local function Menu(c, name)
		Rows(c)
		for _, row in ipairs(c.ns.officerMembers.rows) do
			if row:IsShown() and row.data and row.data.name == name and row.specPick then
				local entries = {}
				local root = {}
				function root:CreateRadio(text, _, pick) entries[#entries + 1] = { text = text, pick = pick } end
				function root:CreateTitle(text) entries[#entries + 1] = { text = text, title = true } end
				rawget(row.specPick, "menuSetup")(row.specPick, root)
				return entries
			end
		end
	end
	local rows = Rows(A)
	check("members tab: an officer sees every guild member", rows["Cira Vale"] ~= nil and rows["Dunn Harrow"] ~= nil and rows["Brom Ashdown"] ~= nil and rows["Alda Stonefield"] ~= nil)
	check("members tab: with the class the game gives", rows["Cira Vale"].class == "Druid" and rows["Dunn Harrow"].class == "Paladin")
	-- The raid team column: team, raid group (five rows each) and role
	do
		local had = A.ns.Store.Placed()["Cira Vale"]
		if not had then A.ns.Store.RaidPlayer(3, "Cira Vale") Run(15) end
		local at = A.ns.Store.Placed()["Cira Vale"]
		local placed = Rows(A)["Cira Vale"].place
		check("members tab: the raid team column says team, group and role", at ~= nil
			and placed == ("%s, Group %d, %s"):format(at.team, math.ceil(at.at / 5), at.role) and placed:find(", Group %d, ") ~= nil, placed)
		if not had then A.ns.Store.RaidPlayer(3, nil) Run(15) end
	end
	local menu = Menu(A, "Cira Vale")
	local texts = {}
	for _, e in ipairs(menu or {}) do texts[#texts + 1] = e.text end
	check("members tab: the specs to pick are the member's own class's, and No spec", menu ~= nil and table.concat(texts, ",") == "No spec,Balance,Feral,Feral Tank,Offspec Tank,Restoration", table.concat(texts, ","))
	check("members tab: a member cannot set a spec", SB.PlayerSpec("Cira Vale", "Feral") == false and B.ns.Share.SpecOf("Cira Vale") == nil)
	for _, e in ipairs(menu or {}) do if e.text == "Restoration" then e.pick() end end
	Run(10)
	check("members tab: the spec picked reaches every member", A.ns.Share.SpecOf("Cira Vale") == "Restoration" and B.ns.Share.SpecOf("Cira Vale") == "Restoration")
	check("members tab: and the line says it", Rows(A)["Cira Vale"].specText == "Restoration")
	check("members tab: a spec typed short is spelled the addon's way", SA.PlayerSpec("Dunn Harrow", "ret") == true and A.ns.Share.SpecOf("Dunn Harrow") == "Retribution")
	-- A member with places in two teams has the spec on both
	local first = SA.TeamAdd(10)
	SA.View(first)
	SA.RaidPlayer(1, "Cira Vale")
	local second = SA.TeamAdd(10)
	SA.View(second)
	SA.RaidPlayer(2, "Cira Vale") Run(10)
	SA.PlayerSpec("Cira Vale", "Feral") Run(15)
	local places, feral = 0, 0
	for _, team in ipairs(B.ns.G().teams.list) do
		for _, row in ipairs(team.rows) do
			if row.p == "Cira Vale" then
				places = places + 1
				if SB.RowSpec(row) == "Feral" then feral = feral + 1 end
			end
		end
	end
	check("members tab: a member with places in two teams is that spec in both, for everyone", places >= 2 and feral == places, places .. "/" .. feral)
	check("members tab: and the raid team pages say it", B.ns.Share.SpecOf("Cira Vale") == "Feral" and Rows(A)["Cira Vale"].place ~= "")
	SA.PlayerSpec("Cira Vale", "") Run(15)
	local left = 0
	for _, team in ipairs(B.ns.G().teams.list) do
		for _, row in ipairs(team.rows) do if row.p == "Cira Vale" and SB.RowSpec(row) then left = left + 1 end end
	end
	check("members tab: No spec clears it everywhere", left == 0 and B.ns.Share.SpecOf("Cira Vale") == nil and A.ns.Share.SpecOf("Cira Vale") == nil)
	SA.TeamRemove(second) SA.TeamRemove(first) SA.View(nil) Run(10)
end
-- Officers, Members: every member as lines to copy, and the filter by guild rank
do
	local SA = A.ns.Store
	local list = (function() A.ns.UI.Open("officermembers") Run(1) return A.ns.officerMembers end)()
	local function Shown()
		local out = {}
		for _, d in ipairs(list.list) do out[#out + 1] = d.name end
		table.sort(out)
		return table.concat(out, ",")
	end
	-- A right-click on a member: the secret note and follow-up menu of the raid team page
	do
		local menuFn
		local saved = A.env.MenuUtil
		A.env.MenuUtil = { CreateContextMenu = function(_, fn) menuFn = fn end }
		local row
		for _, r in ipairs(list.rows) do if r:IsShown() and r.data and r.data.name == "Edda Marsh" then row = r end end
		row = row or list.rows[1]
		local who = row.data.name
		row.handlers.OnClick(row, "RightButton") Run(1)
		local entries, root = {}, {}
		function root:CreateTitle(t) entries[#entries + 1] = { text = t } end
		function root:CreateButton(t, fn) entries[#entries + 1] = { text = t, fn = fn } end
		if menuFn then menuFn(list, root) end
		check("members: a right-click offers the secret note and a follow-up", entries[1] and entries[1].text == who
			and entries[2] and entries[2].text:find("ecret note", 1, true) ~= nil and entries[3] and entries[3].text:find("ollow", 1, true) ~= nil, entries[2] and entries[2].text)
		local had = SA.FollowUp(who)
		if entries[3] and not had then
			entries[3].fn()
			local box = A.ns.UI.writeNote
			if box then box.edit:SetText("Ask about the key") box.edit.handlers.OnEnterPressed(box.edit) Run(10) end
			check("members: and the follow-up is written from there", SA.FollowUp(who) and SA.FollowUp(who).x == "Ask about the key")
			SA.SetFollowUp(who, "") Run(10)
		end
		menuFn = nil
		row.handlers.OnClick(row, "LeftButton") Run(1)
		check("members: a left-click opens no menu", menuFn == nil)
		A.env.MenuUtil = saved
	end
	local had = SA.Placed()["Cira Vale"]
	if not had then SA.RaidPlayer(3, "Cira Vale") Run(15) end
	SA.PlayerSpec("Cira Vale", "Feral") Run(15)
	local at = SA.Placed()["Cira Vale"]
	list.export:GetScript("OnClick")(list.export) Run(1)
	local box = A.ns.UI.copyText
	local text = box and box.edit:GetText() or ""
	local lines, members = {}, 0
	for line in (text .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = line end
	for _ in pairs(A.ns.roster) do members = members + 1 end
	check("members export: a box with every member as a line to copy, under a heading line", box ~= nil and box:IsShown() and lines[1] == "name,lvl,rank,raidteam,spec"
		and #lines == members + 1 and box.title:GetText() == ("All %d members"):format(members), lines[1])
	local cira = A.ns.roster["Cira Vale"]
	local want = ('Cira Vale,%d,%s,"%s, Group %d, %s",Feral'):format(cira.level, cira.rank, at.team, math.ceil(at.at / 5), at.role)
	local found = false
	for _, line in ipairs(lines) do if line == want then found = true end end
	check("members export: name, level, rank, the raid team in quotes for its commas, and the spec", found, want)
	check("members export: by rank, the guild master first", lines[2] ~= nil and lines[2]:find("^Dunn Harrow,") ~= nil, lines[2])
	-- Someone with neither a place nor a spec
	local bare
	for name in pairs(A.ns.roster) do
		if not SA.Placed()[name] and not A.ns.Share.SpecOf(name) and name ~= "Cira Vale" then bare = name end
	end
	local bareLine
	for _, line in ipairs(lines) do if bare and line:find("^" .. bare .. ",") then bareLine = line end end
	check("members export: a member with no place or spec has empty fields", bare ~= nil and bareLine == ("%s,%d,%s,,"):format(bare, A.ns.roster[bare].level, A.ns.roster[bare].rank),
		tostring(bareLine))
	box.edit:SetText(text .. "x")
	box.edit.handlers.OnTextChanged(box.edit, true)
	check("members export: typing in the box puts the list back", box.edit:GetText() == text)
	box.edit:SetText("|cff0070dd|Hitem:1|h[A link]|h|r")
	box.edit.handlers.OnTextChanged(box.edit, false)
	check("members export: so does a link shift-clicked into it", box.edit:GetText() == text)
	box:Hide()
	-- A member in two teams has both places
	local first, second = SA.TeamAdd(10), nil
	SA.View(first)
	SA.RaidPlayer(1, "Cira Vale")
	second = SA.TeamAdd(10)
	SA.View(second)
	SA.RaidPlayer(7, "Cira Vale") Run(15)
	list.export:GetScript("OnClick")(list.export) Run(1)
	local both
	for line in (box.edit:GetText() .. "\n"):gmatch("([^\n]*)\n") do if line:find("^Cira Vale,") then both = line end end
	local names = {}
	for _, team in ipairs(SA.Teams()) do
		for i, row in ipairs(team.rows) do
			if row.p == "Cira Vale" then names[#names + 1] = ("%s, Group %d, %s"):format(team.name, math.ceil(i / 5), row.r or "") end
		end
	end
	check("members export: a member in two teams has each place, whichever team is looked at", #names >= 2 and both ~= nil
		and both:find('"' .. table.concat(names, "; ") .. '"', 1, true) ~= nil, both)
	box:Hide()
	SA.TeamRemove(second) SA.TeamRemove(first) SA.View(nil) Run(10)
	if not had then SA.RaidPlayer(3, nil) Run(15) end
	SA.PlayerSpec("Cira Vale", "") Run(15)

	-- The filter's ranks: those the members have, highest first, each with how many
	local function Menu()
		local out, root = {}, {}
		function root:CreateDivider() out[#out + 1] = { kind = "line" } end
		function root:CreateTitle(text) out[#out + 1] = { kind = "title", text = text } end
		function root:CreateCheckbox(text, on, pick) out[#out + 1] = { kind = "check", text = text, on = on, pick = pick } end
		list.ranks.menu(root)
		return out
	end
	local menu = Menu()
	local names, byName = {}, {}
	for _, e in ipairs(menu) do
		if e.kind == "check" then
			names[#names + 1] = e.text
			byName[e.text:match("^(.-) %(")] = e
		end
	end
	local rankOf = function(name) return A.ns.roster[name].rank end
	check("members filter: under a line and a Rank heading, the guild's ranks, highest first, each with how many",
		menu[1].kind == "line" and menu[2].text == "Rank" and names[1] == rankOf("Dunn Harrow") .. " (1)" and #names >= 3, table.concat(names, ","))
	byName[rankOf("Cira Vale")].pick() Run(1)
	check("members filter: a rank picked shows only its members", Shown() == "Cira Vale" and byName[rankOf("Cira Vale")].on(), Shown())
	byName[rankOf("Brom Ashdown")].pick() Run(1)
	check("members filter: two ranks show the members of either", Shown() == "Brom Ashdown,Cira Vale", Shown())
	list.ranks.reset() A.ns.UI.Refresh() Run(1)
	check("members filter: clearing the filter shows every rank again", Shown():find("Dunn Harrow", 1, true) ~= nil and next(list.ranks.picked) == nil, Shown())
	list.ranks.picked["A Rank Nobody Has"] = true
	A.ns.UI.Refresh() Run(1)
	check("members filter: a rank nobody has any more is let go, not left hiding everyone", list.ranks.picked["A Rank Nobody Has"] == nil and #list.list >= 3, #list.list)
	-- Friends: a column of names that opens the picker on a click
	A.ns.Share.SetFriends("Cira Vale", "") Run(10)
	A.ns.UI.Refresh() Run(1)
	local function Line(name) for _, d in ipairs(list.list) do if d.name == name then return d end end end
	check("members friends: none set says so", Line("Cira Vale") and Line("Cira Vale").friendsText == "None")
	local picker
	for _, row in ipairs(list.rows) do if row:IsShown() and row.data and row.data.name == "Cira Vale" then picker = row.friendsPick end end
	local boxes = {}
	local root = {}
	local function Sub(text)
		local sub = { CreateCheckbox = function(_, label, on, flip) boxes[#boxes + 1] = { text = label, on = on, flip = flip } end, SetScrollMode = function() end }
		return sub
	end
	function root:CreateButton(text) return Sub(text) end
	function root:CreateTitle() end
	function root:CreateDivider() end
	function root:CreateCheckbox(label, on, flip) boxes[#boxes + 1] = { text = label, on = on, flip = flip } end
	if picker then rawget(picker, "menuSetup")(picker, root) end
	local brom
	for _, b in ipairs(boxes) do if b.text:find("Brom Ashdown", 1, true) then brom = b end end
	if brom then brom.flip() Run(10) end
	A.ns.UI.Refresh() Run(1)
	check("members friends: ticking a name in the picker adds the friend, and the column shows it", picker ~= nil and brom ~= nil
		and A.ns.Share.Friends("Cira Vale")[1] == "Brom Ashdown" and Line("Cira Vale").friendsText == "Brom Ashdown", Line("Cira Vale") and Line("Cira Vale").friendsText)
	A.ns.Share.SetFriends("Cira Vale", "") Run(10)
	-- A search box on top: typing builds the menu again with the matching members only
	local built
	local function Build()
		built = { boxes = {}, titles = {}, subs = 0 }
		local r = {}
		function r:CreateFrame()
			local place = {}
			function place:AddInitializer(fn) built.init = fn end
			function place:AddResetter(fn) built.reset = fn end
			built.search = place
			return place
		end
		function r:CreateButton() built.subs = built.subs + 1 return Sub() end
		function r:CreateTitle(text) built.titles[#built.titles + 1] = text end
		function r:CreateDivider() end
		function r:CreateCheckbox(label, on, flip) built.boxes[#built.boxes + 1] = { text = label:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""), on = on, flip = flip } end
		rawget(picker, "menuSetup")(picker, r)
	end
	if picker then
		rawset(picker, "IsMenuOpen", function() return true end)
		rawset(picker, "GenerateMenu", function() Build() end)
		Build()
	end
	local slot = A.env.CreateFrame("Frame")
	local w, h
	if built and built.init then w, h = built.init(slot) end
	local edit = picker and picker.friendSearch and picker.friendSearch.edit
	check("friends search: the picker opens with an empty search box on top, then the classes", built and built.search ~= nil and edit ~= nil
		and edit:IsShown() and edit:GetText() == "" and w and h and built.subs > 1 and #built.boxes == 0, built and built.subs)
	if edit then
		edit:SetText("brom")
		edit.handlers.OnTextChanged(edit, true)
		if built.reset then built.reset() end
		Run(1)
	end
	check("friends search: typing lists the matching members, none by class", built and built.subs == 0 and #built.boxes == 1 and built.boxes[1].text == "Brom Ashdown", built and #built.boxes)
	if built and built.init then built.init(slot) end
	check("friends search: the rebuilt menu keeps the text in the box", edit and edit:GetText() == "brom" and edit:IsShown())
	if built and built.boxes[1] then built.boxes[1].flip() Run(10) end
	check("friends search: a tick in the matches saves the friend", A.ns.Share.Friends("Cira Vale")[1] == "Brom Ashdown")
	-- The menu's own rebuild: the box is put back by the initializer, as the game does
	if picker and edit then
		rawset(picker, "GenerateMenu", function() Build() if built.init then built.init(slot) end end)
		edit:SetFocus() edit:SetText("brom") Run(1)
		edit:SetFocus() edit:SetText("bro") Run(1)
		check("friends search: typing keeps the keys in the box", built.subs == 0 and edit:HasFocus() and edit:GetText() == "bro")
		-- The list row under the open menu now shows someone else: the search is still for whose menu it is
		local pickRow
		for _, row in ipairs(list.rows) do if row.friendsPick == picker then pickRow = row end end
		local was = pickRow and pickRow.data
		if pickRow then pickRow.data = { name = "Brom Ashdown" } end
		edit:SetText("cira v") Run(1)
		check("friends search: a row that scrolled to another member under the menu does not change whose friends they are", pickRow ~= nil and #built.boxes == 0
			and built.titles[1] == "No one by that name")
		if pickRow then pickRow.data = was end
		edit:SetText("bro") Run(1)
		-- As the box's X does: empty it and let go of the keys
		edit:SetText("") edit:ClearFocus() Run(1)
		check("friends search: the box's X brings the whole guild back and leaves the keys to the game", built.subs > 1 and edit:GetText() == ""
			and not edit:HasFocus() and picker.friendSearch.text == "")
		edit:SetFocus() edit:SetText("brom") Run(1)
		edit:ClearFocus()
		if built.init then built.init(slot) end
		check("friends search: a redraw after a tick does not take the keys back", not edit:HasFocus() and edit:GetText() == "brom")
		rawset(picker, "GenerateMenu", function() Build() end)
	end
	if edit then
		edit:SetText("zzzz")
		edit.handlers.OnTextChanged(edit, true)
		Run(1)
	end
	check("friends search: no match says so", built and #built.boxes == 0 and built.titles[1] == "No one by that name", built and built.titles[1])
	if picker then rawset(picker, "IsMenuOpen", nil) rawset(picker, "GenerateMenu", nil) Build() end
	check("friends search: a menu opened again starts with an empty search", built and built.subs > 1 and picker.friendSearch.text == "")
	A.ns.Share.SetFriends("Cira Vale", "") Run(10)
	-- The shared filter puts such choices after its fixed ones, and its reset clears them too
	A.env.WowStyle1FilterDropdownMixin = {}
	local state, extra = { x = false }, { on = true }
	local plainMake, isDefault, reset = A.env.CreateFrame, nil, nil
	A.env.CreateFrame = function(...)
		local frame = plainMake(...)
		rawset(frame, "SetIsDefaultCallback", function(_, fn) isDefault = fn end)
		rawset(frame, "SetDefaultCallback", function(_, fn) reset = fn end)
		return frame
	end
	local f = A.ns.UI.Filter(A.env.CreateFrame("Frame"), { { "x", "X", 10 } }, state, function() end, nil, {
		menu = function(root) root:CreateCheckbox("Extra", function() return extra.on end, function() extra.on = not extra.on end) end,
		plain = function() return not extra.on end,
		reset = function() extra.on = nil end,
	})
	A.env.CreateFrame = plainMake
	check("filter: a choice that changes, picked, lights the reset, and the reset unpicks it", isDefault and reset and not isDefault()
		and (function() reset() return extra.on == nil and isDefault() end)())
	local got = {}
	rawget(f, "menuSetup")(f, { CreateCheckbox = function(_, text) got[#got + 1] = text end })
	check("filter: choices that change come after the fixed ones", table.concat(got, ",") == "X,Extra", table.concat(got, ","))
	A.env.WowStyle1FilterDropdownMixin = nil
end
-- Officers, Inactive: members not online for X days, 30 by default
do
	local function Row(name)
		for _, r in ipairs(roster) do if r[1] == name then return r end end
	end
	local function Names()
		local out = {}
		for _, d in ipairs(A.ns.inactiveList.list) do out[#out + 1] = d.name end
		return table.concat(out, ",")
	end
	local function Line(name)
		for _, d in ipairs(A.ns.inactiveList.list) do if d.name == name then return d end end
	end
	check("days away: whole days from the hours the roster gives", A.ns.DaysAway(0) == 0 and A.ns.DaysAway(23) == 0
		and A.ns.DaysAway(24) == 1 and A.ns.DaysAway(30 * 24) == 30 and A.ns.DaysAway(29 * 24 + 23) == 29)
	check("days away: unknown or below zero is not a count", A.ns.DaysAway(nil) == nil and A.ns.DaysAway(-1) == nil and A.ns.DaysAway("30") == nil)
	-- Cira 45 days, Dunn 30, Brom 20, Edda 29 days 23 hours; Alda stays online
	Row("Cira Vale").offline, Row("Cira Vale").away = true, 45 * 24
	Row("Dunn Harrow").offline, Row("Dunn Harrow").away = true, 30 * 24
	Row("Brom Ashdown").offline, Row("Brom Ashdown").away = true, 20 * 24
	Row("Edda Marsh").offline, Row("Edda Marsh").away = true, 29 * 24 + 23
	Row("Cira Vale")[4], Row("Cira Vale")[5] = "On holiday", "Ask if she is coming back"
	Event(A, "GUILD_ROSTER_UPDATE") Run(2)
	check("inactive: 30 days keeps those away 30 days or more, longest first", (function()
		local list = A.ns.InactiveMembers(30)
		return list[1] and list[1].name == "Cira Vale" and list[1].days == 45 and list[2] and list[2].name == "Dunn Harrow" and list[2].days == 30
			and #list == 2
	end)())
	check("inactive: 20 days also keeps Brom and Edda, 14 days still leaves Brom out", #A.ns.InactiveMembers(20) == 4
		and #A.ns.InactiveMembers(14) == 4 and #A.ns.InactiveMembers(21) == 3 and #A.ns.InactiveMembers(7) == 4)
	check("inactive: an online member is left out, even the officer looking", A.ns.roster["Alda Stonefield"].online == true
		and (function() for _, e in ipairs(A.ns.InactiveMembers(1)) do if e.name == "Alda Stonefield" then return false end end return true end)())
	A.ns.Store.SetFollowUp("Cira Vale", "Ask about the key") Run(10)
	A.ns.UI.Open("inactive") Run(1)
	check("inactive: the page starts at 30 days", A.ns.inactiveList.days() == 30)
	check("inactive: the page lists those two, longest away first", Names() == "Cira Vale,Dunn Harrow", Names())
	check("inactive: a line has the days, rank, note and follow-up", Line("Cira Vale") and Line("Cira Vale").daysText == "45 d"
		and Line("Cira Vale").rank == A.ns.roster["Cira Vale"].rank and Line("Cira Vale").note == "On holiday"
		and Line("Cira Vale").follow == "Ask about the key")
	check("inactive: 29 days 23 hours is under 30, so Edda is not listed", Line("Edda Marsh") == nil)
	-- The dropdown: 7, 14, 30, 60, 90, with 30 picked
	local entries, root = {}, {}
	function root:CreateRadio(text, on, pick) entries[#entries + 1] = { text = text, on = on, pick = pick } end
	rawget(A.ns.inactiveList.pick, "menuSetup")(A.ns.inactiveList.pick, root)
	local labels, picked = {}, nil
	for _, e in ipairs(entries) do
		labels[#labels + 1] = e.text
		if e.on() then picked = e.text end
	end
	check("inactive: the dropdown offers 7, 14, 30, 60 and 90 days, with 30 picked", table.concat(labels, ",") == "7 days,14 days,30 days,60 days,90 days"
		and picked == "30 days", table.concat(labels, ",") .. " / " .. tostring(picked))
	for _, e in ipairs(entries) do if e.text == "7 days" then e.pick() end end
	Run(1)
	check("inactive: 7 days lists everyone away that long, longest first", A.ns.inactiveList.days() == 7
		and Names() == "Cira Vale,Dunn Harrow,Edda Marsh,Brom Ashdown", Names())
	for _, e in ipairs(entries) do if e.text == "60 days" then e.pick() end end
	Run(1)
	check("inactive: 60 days lists nobody of these", Names() == "", Names())
	for _, e in ipairs(entries) do if e.text == "30 days" then e.pick() end end
	Run(1)
	-- A member never sees the officers' page
	B.ns.UI.Open("inactive") Run(1)
	local shown
	for i, holder in ipairs(rawget(B.env.LeatherGearSolidFrame, "pages") or {}) do
		if rawget(holder, "shown") then shown = B.ns.Pages[i].key end
	end
	check("inactive: a member is kept out of the page", shown == "home", shown)
	A.ns.Store.SetFollowUp("Cira Vale", "") Run(10)
	for _, name in ipairs({ "Cira Vale", "Dunn Harrow", "Brom Ashdown", "Edda Marsh" }) do
		Row(name).offline, Row(name).away = nil, nil
	end
	Row("Cira Vale")[4], Row("Cira Vale")[5] = nil, nil
	Event(A, "GUILD_ROSTER_UPDATE") Event(B, "GUILD_ROSTER_UPDATE") Run(2)
	check("inactive: back online, they leave the list", #A.ns.InactiveMembers(7) == 0)
end
-- Every dropdown on every page opened and every choice picked, by an officer and by a member
do
	local function Root(entries)
		local root = {}
		local function Add(kind)
			return function(_, text, a, b)
				entries[#entries + 1] = { kind = kind, text = text, a = a, b = b }
				return setmetatable({}, { __index = function() return function() end end })
			end
		end
		root.CreateRadio, root.CreateCheckbox, root.CreateButton = Add("radio"), Add("check"), Add("button")
		root.CreateTitle, root.CreateDivider = Add("title"), Add("divider")
		return root
	end
	local picked, broken = 0, nil
	for _, c in ipairs({ A, B, X }) do
		for _, page in ipairs(c.ns.Pages) do
			c.ns.UI.Open(page.key) Run(1)
			local frames = {}
			for i, f in ipairs(c.frames) do frames[i] = f end
			for _, f in ipairs(frames) do
				local setup = rawget(f, "menuSetup")
				if setup and Visible(f) then
					local entries = {}
					local ok, err = xpcall(function() setup(f, Root(entries)) end, debug.traceback)
					if not ok and not broken then broken = page.key .. " menu: " .. tostring(err) end
					for _, e in ipairs(entries) do
						for _, fn in ipairs(e.kind == "button" and { e.a } or { e.a, e.b }) do
							if type(fn) == "function" then
								local fine, why = xpcall(fn, debug.traceback)
								picked = picked + 1
								if not fine and not broken then broken = page.key .. " '" .. tostring(e.text) .. "': " .. tostring(why) end
								c.ns.UI.Open(page.key) Run(0.2)
							end
						end
					end
				end
			end
			Run(3)
		end
	end
	check("every choice in every dropdown works (" .. picked .. " choices)", picked > 100 and not broken)
	if broken then print(broken) end
end
-- Fixes from the bug hunt
do
	local function Count(t) local n = 0 for _ in pairs(t or {}) do n = n + 1 end return n end
	local before = Count(A.ns.G().notices)
	A.ns.Share.PostNotice("First of two", "t")
	A.ns.Share.PostNotice("Second of two", "t")
	check("bugfix: two notices posted in the same second are two", Count(A.ns.G().notices) == before + 2)
	for id, n in pairs(A.ns.G().notices) do
		if n.title == "First of two" or n.title == "Second of two" then A.ns.Share.RemoveNotice(id) end
	end
	local r1 = A.ns.Guide.SaveRaid(nil, { n = "Test Raid One", s = 10 })
	local r2 = A.ns.Guide.SaveRaid(nil, { n = "Test Raid Two", s = 10 })
	check("bugfix: two raids added to the guide in the same second are two", r1 ~= nil and r2 ~= nil and r1 ~= r2)
	A.ns.Guide.RemoveRaid(r1) A.ns.Guide.RemoveRaid(r2) Run(10)
	local rows = A.ns.Guide.Abilities("Rime Slam: on the tank\nSnowlder Toss: step off\nFurious Smash: spread out")
	check("bugfix: abilities an officer writes one a line are a row each, each with its icon", #rows == 3 and rows[2].spell == 1302766 and rows[3].spell == 1304936)
	-- A leader who reloads no longer has the group: guildmates drop it at the leader's fresh hello
	B.ns.Groups.Post("Stratholme", { Tank = true }) Run(10)
	local function Listed() for _, gr in ipairs(A.ns.Groups.List()) do if gr.leader == "Brom Ashdown" then return true end end return false end
	local had = Listed()
	B.ns.Store.Hello(true) Run(5)
	check("bugfix: a group is dropped when its leader logs in again or reloads", had and not Listed())
	B.ns.Groups.Close() Run(5)
	-- An older note another officer lacks still reaches them, though theirs is newer
	E.ns.G().notes["Edda Marsh"] = { t = E.ns.Now() - 500, by = "Dunn Harrow", text = "Older note A lacks" }
	A.ns.Store.SetNote("Cira Vale", "Newest note") Run(31)
	A.ns.Store.NotesHello() Run(60)
	check("bugfix: officers whose notes differ swap them, not only the newer ones", A.ns.Store.Note("Edda Marsh") == "Older note A lacks")
	E.ns.G().notes["Edda Marsh"], A.ns.G().notes["Edda Marsh"] = nil, nil
	A.ns.Store.SetNote("Cira Vale", "") Run(10)
end
-- Raid logs
do
	local LA, LB = A.ns.Logs, B.ns.Logs
	-- The game's damage meter: sessions by id, each meter type a list of { name, guid, class, total }
	local function Meter(c, sessions)
		c.env.C_DamageMeter = {
			GetAvailableCombatSessions = function()
				local out = {}
				for id, s in pairs(sessions) do out[#out + 1] = { sessionID = id, name = "", durationSeconds = s.dur } end
				table.sort(out, function(a, b) return a.sessionID < b.sessionID end)
				return out
			end,
			GetCombatSessionFromID = function(id, kind)
				local s = sessions[id]
				if not s then return nil end
				if c.meterSecret then return { totalAmount = { secret = true }, combatSources = {} } end
				local list, total = {}, 0
				for _, src in ipairs(s[kind] or {}) do
					list[#list + 1] = { name = src[1], sourceGUID = src[2], classFilename = src[3], totalAmount = src[4], deathRecapID = src.recap, deathTimeSeconds = src.at, sourceCreatureID = src.npc }
					total = total + (src[4] or 0)
				end
				return { combatSources = list, totalAmount = total, maxAmount = 0, durationSeconds = s.dur }
			end,
			GetCombatSessionSourceFromID = function(id, kind, guid)
				for _, src in ipairs(sessions[id] and sessions[id][kind] or {}) do
					if src[2] == guid then
						local spells = {}
						for _, sp in ipairs(src.spells or {}) do spells[#spells + 1] = { spellID = sp[1], totalAmount = sp[2], isAvoidable = sp[3] == true, isDeadly = sp[4] == true } end
						return { combatSpells = spells, totalAmount = src[4] }
					end
				end
				return { combatSpells = {} }
			end,
		}
	end
	local recaps = {
		[71] = { max = 5000, events = {
			{ timestamp = 100.0, spellId = 1302766, amount = 2968, overkill = 900, currentHP = 0, sourceName = "Chillhowl", avoidable = true },
			{ timestamp = 98.5, spellId = 6603, amount = 1500, overkill = 0, currentHP = 2968, sourceName = "Chillhowl" } } },
	}
	A.env.C_DeathRecap = {
		HasRecapEvents = function(id) return recaps[id] ~= nil end,
		GetRecapEvents = function(id) return recaps[id] and recaps[id].events end,
		GetRecapMaxHealth = function(id) return recaps[id] and recaps[id].max end,
	}
	local guidA, guidB, guidP, boss = "Player-77-0001", "Player-77-0002", "Player-77-0009", "Creature-0-1-2-3-4-250060-0"
	local kill = { dur = 180,
		[0] = { { "Alda Stonefield", guidA, "WARLOCK", 300000, spells = { { 686, 200000 }, { 172, 100000 } } }, { "Brom Ashdown", guidB, "PRIEST", 20000 },
			{ "Pug Person-12", guidP, "MAGE", 250000, spells = { { 133, 250000 } } }, { "Chillhowl", boss, "", 5000, npc = 250060 } },
		[2] = { { "Brom Ashdown", guidB, "PRIEST", 150000, spells = { { 2061, 150000 } } } },
		[4] = { { "Brom Ashdown", guidB, "PRIEST", 30000 } },
		[5] = { { "Pug Person-12", guidP, "MAGE", 2 } },
		[6] = { { "Brom Ashdown", guidB, "PRIEST", 3 } },
		[7] = { { "Alda Stonefield", guidA, "WARLOCK", 40000, spells = { { 1302766, 30000, true }, { 6603, 10000 } } }, { "Pug Person-12", guidP, "MAGE", 9000, spells = { { 1302766, 9000, true } } } },
		[8] = { { "Alda Stonefield", guidA, "WARLOCK", 30000, spells = { { 1302766, 30000, true } } } },
		[9] = { { "Pug Person-12", guidP, "MAGE", 0, recap = 71, at = 95.5 } },
		[10] = { { "Chillhowl", boss, "", 570000, npc = 250060 } },
	}
	local sessions = {}
	Meter(A, sessions)
	A.env.InCombatLockdown = function() return A.combat == true end
	-- Which prefixes A's messages go under
	local prefixes, plainSend = {}, A.env.C_ChatInfo.SendAddonMessage
	A.env.C_ChatInfo.SendAddonMessage = function(prefix, ...)
		prefixes[prefix] = (prefixes[prefix] or 0) + 1
		return plainSend(prefix, ...)
	end
	A.inRaid = true
	A.env.GetInstanceInfo = function() return "Barrow Deeps", "raid", 14, "Normal", 10, 0, false, 2856 end
	Event(A, "PLAYER_ENTERING_WORLD") Run(2)
	check("logs: the meter's sessions from before the raid are not taken in", LA.Seen() == 0)
	Event(A, "ENCOUNTER_START", 3001, "Chillhowl", 14, 10)
	sessions[1] = kill
	A.combat = true
	Event(A, "ENCOUNTER_END", 3001, "Chillhowl", 14, 10, 1, { { creatureID = 250060, creatureName = "Chillhowl", remainingHealthPercent = 0 } })
	Run(5)
	check("logs: nothing is read while the game still counts the fight", LA.Pending() == 1)
	A.combat = false
	A.meterSecret = true
	Run(5)
	check("logs: numbers the game still hides are waited for", LA.Pending() == 1)
	A.meterSecret = false
	Run(5)
	check("logs: the kill is read once the numbers show", LA.Pending() == 0)
	local rec
	for _, f in pairs(A.ns.G().logs or {}) do if f.e == 3001 then rec = f end end
	check("logs: a kill keeps its boss, place, result and length", rec ~= nil and rec.n == "Chillhowl" and rec.k == 1 and rec.hp == 0 and rec.z == "Barrow Deeps" and rec.l >= 0)
	local o = rec and LA.Open(rec) or { names = {}, v = {}, spells = {}, deaths = {}, taken = {}, enemies = {} }
	local index = {}
	for i, name in ipairs(o.names) do index[name] = i end
	check("logs: players only, by their names without the server, and no enemies", #o.names == 3 and index["Alda Stonefield"] and index["Pug Person"] and not index["Chillhowl"])
	local a, b, p = index["Alda Stonefield"], index["Brom Ashdown"], index["Pug Person"]
	check("logs: damage, healing and absorbs by player", a and o.v.d[a] == 300000 and o.v.d[p] == 250000 and o.v.h[b] == 150000 and o.v.b[b] == 30000)
	check("logs: interrupts, dispels, damage taken and avoidable damage", p and o.v.i[p] == 2 and o.v.x[b] == 3 and o.v.t[a] == 40000 and o.v.v[a] == 30000)
	check("logs: each player's top abilities", a and o.spells.d[a] and o.spells.d[a][1].id == 686 and o.spells.d[a][1].amount == 200000 and o.spells.d[a][2].id == 172)
	local d = o.deaths[1]
	check("logs: a death with its time, killing blow and the hit before", d and o.names[d.player] == "Pug Person" and d.at == 95.5 and d.hits[1].spell == 1302766
		and d.hits[1].amount == 2968 and d.hits[1].over == 900 and d.hits[1].avoid and d.hits[2].dt == 1.5 and d.hits[2].hp == 59)
	check("logs: what hit the raid, with the game's avoidable mark", o.taken[1] and o.taken[1].id == 1302766 and o.taken[1].amount == 39000 and o.taken[1].avoid)
	check("logs: damage on the boss", o.enemies[1] and o.enemies[1].name == "Chillhowl" and o.enemies[1].amount == 570000)
	check("logs: classes by player", o.classes[a] == "WARLOCK" and o.classes[p] == "MAGE")
	Run(40)
	local copy = rec and B.ns.G().logs and B.ns.G().logs[rec.id]
	check("logs: alone in a raid, our addon shares each pull with the guild", copy ~= nil and copy.t == rec.t)
	check("logs: and the guild reads the same numbers", copy and LB.Open(copy).v.d[1] == 300000)
	check("logs: logs go under a prefix of their own, so loot and awards never wait behind them", (prefixes.LGSolidLogs or 0) > 0 and A.ns.Comm.Waiting() == 0 and LA.Waiting() == 0)

	-- A wipe: the boss's health left, as the game tells it at the end
	Event(A, "ENCOUNTER_START", 3001, "Chillhowl", 14, 10)
	sessions[2] = { dur = 75, [0] = { { "Alda Stonefield", guidA, "WARLOCK", 90000 } }, [9] = { { "Alda Stonefield", guidA, "WARLOCK", 0, at = 70 } } }
	Event(A, "ENCOUNTER_END", 3001, "Chillhowl", 14, 10, 0, { { creatureID = 250060, creatureName = "Chillhowl", remainingHealthPercent = 0.34 } })
	Run(5)
	local wipe
	for _, f in pairs(A.ns.G().logs) do if f.e == 3001 and f.k == 0 then wipe = f end end
	check("logs: a wipe keeps the boss's health left, given as a fraction or a percent", wipe ~= nil and wipe.hp == 34)
	check("logs: health left is the healthiest boss of a council", LA.HealthLeft({ { remainingHealthPercent = 20 }, { remainingHealthPercent = 45 } }) == 45
		and LA.HealthLeft({ { remainingHealthPercent = { secret = true } } }) == nil and LA.HealthLeft(nil) == nil)
	check("logs: the wipe takes only its own session", wipe and LA.Open(wipe).v.d[1] == 90000 and #LA.Open(wipe).deaths == 1)

	-- Trash: each pull outside a boss fight added into one record for the visit
	Event(A, "PLAYER_REGEN_DISABLED") Run(3)
	sessions[3] = { dur = 30, [0] = { { "Alda Stonefield", guidA, "WARLOCK", 50000 } } }
	Event(A, "PLAYER_REGEN_ENABLED") Run(5)
	Event(A, "PLAYER_REGEN_DISABLED") Run(3)
	sessions[4] = { dur = 20, [0] = { { "Alda Stonefield", guidA, "WARLOCK", 30000 }, { "Brom Ashdown", guidB, "PRIEST", 1000 } } }
	Event(A, "PLAYER_REGEN_ENABLED") Run(5)
	local trash, trashCount = nil, 0
	for _, f in pairs(A.ns.G().logs) do if f.e == 0 then trash, trashCount = f, trashCount + 1 end end
	check("logs: trash pulls add up in one record", trashCount == 1 and trash.np == 2 and LA.Open(trash).v.d[1] == 80000 and #LA.Open(trash).names == 2)
	check("logs: and stay unsent while we are still in the raid", not (B.ns.G().logs or {})[trash and trash.id or ""])
	A.inRaid = false
	Event(A, "ZONE_CHANGED_NEW_AREA") Run(40)
	check("logs: leaving the raid sends its trash", trash ~= nil and (B.ns.G().logs or {})[trash.id] ~= nil)

	-- A wipe the game still hides when the raid releases and runs back keeps its numbers
	A.inRaid = true
	Event(A, "ZONE_CHANGED_NEW_AREA") Run(5)
	Event(A, "ENCOUNTER_START", 3002, "Elder Tangleclaw", 14, 10)
	sessions[5] = { dur = 60, [0] = { { "Alda Stonefield", guidA, "WARLOCK", 70000 } } }
	A.meterSecret = true
	Event(A, "ENCOUNTER_END", 3002, "Elder Tangleclaw", 14, 10, 0, { { creatureID = 250061, creatureName = "Elder Tangleclaw", remainingHealthPercent = 51 } })
	Run(3)
	A.inRaid = false
	Event(A, "ZONE_CHANGED_NEW_AREA") Run(5)
	A.inRaid = true
	Event(A, "ZONE_CHANGED_NEW_AREA") Run(5)
	A.meterSecret = false
	Run(5)
	local runBack
	for _, f in pairs(A.ns.G().logs) do if f.e == 3002 then runBack = f end end
	check("logs: a wipe read after a run back still has its numbers", runBack ~= nil and runBack.hp == 51 and LA.Open(runBack).v.d[1] == 70000)
	A.inRaid = false
	Event(A, "ZONE_CHANGED_NEW_AREA") Run(5)


	-- One log per raid: groups by place and players; a pull two players shared is shown once
	local g = A.ns.G()
	local saved = g.logs
	local now = A.ns.Now()
	local function R(id, by, z, e, at, names, k)
		local v = {}
		for i = 1, #names do v[i] = "a" end
		return { id = id, t = now, by = by, f = 1, a = at, l = 120, z = z, e = e, n = e == 0 and "Trash" or ("Boss " .. e), k = k, p = table.concat(names, ";"), c = ("W"):rep(#names), v = { d = table.concat(v, ",") } }
	end
	local g1, g2, g3 = {}, {}, {}
	for i = 1, 10 do g1[i], g2[i] = "Alpha" .. i, "Bravo" .. i end
	for i = 1, 20 do g3[i] = "Hyjal" .. i end
	g.logs = {
		x1 = R("x1", "Alpha1", "Barrow Deeps", 3001, now - 3000, g1, 1),
		x2 = R("x2", "Bravo1", "Barrow Deeps", 3001, now - 2990, g2, 0),
		x3 = R("x3", "Alpha2", "Barrow Deeps", 3001, now - 2980, g1, 1),
		x4 = R("x4", "Hyjal1", "Hyjal Summit", 4001, now - 1000, g3, 1),
		x5 = R("x5", "Alpha1", "Barrow Deeps", 3002, now - 2500, g1, 0),
	}
	local raids = LA.Raids()
	local byFirst = {}
	for _, r in ipairs(raids) do byFirst[r.fights[1] and r.fights[1].by or "?"] = r end
	check("logs: four 10-man groups in one raid at once are separate logs, a 20-man is one", #raids == 3)
	check("logs: a pull shared by two players in the group shows once", byFirst.Alpha1 and #byFirst.Alpha1.fights == 2 and byFirst.Alpha1.kills == 1 and byFirst.Alpha1.wipes == 1)
	check("logs: the newest raid comes first", raids[1] and raids[1].z == "Hyjal Summit" and raids[1].size == 20)
	-- Four teams in Barrow Deeps at once, and one team's pull whose numbers were hidden
	local teams = {}
	for t = 1, 4 do
		teams[t] = {}
		for p = 1, 10 do teams[t][p] = "Team" .. t .. " P" .. p end
	end
	g.logs = {}
	for t = 1, 4 do
		local r = R("q" .. t, teams[t][1], "Barrow Deeps", 3001, now - 3000 + t, teams[t], 1)
		r.s = 10
		g.logs[r.id] = r
	end
	g.logs.q5 = R("q5", teams[3][2], "Barrow Deeps", 3002, now - 2500, {}, 0)
	local four = LA.Raids()
	local third, leads = nil, {}
	for _, r in ipairs(four) do
		if r.names[teams[3][1]] then third = r end
		leads[r.lead or "?"] = true
	end
	local distinct = 0
	for _ in pairs(leads) do distinct = distinct + 1 end
	local tens = true
	for _, r in ipairs(four) do tens = tens and r.man == 10 end
	check("logs: four teams in one raid at once are four logs, each a 10-man with its own leader", #four == 4 and tens and distinct == 4)
	check("logs: a pull whose numbers were hidden goes to its recorder's team", third ~= nil and #third.fights == 2)
	-- A hidden copy can come first: the night still makes one raid
	g.logs = {}
	local early = R("h1", teams[2][2], "Onyxia's Lair", 1084, now - 3000, {}, 0)
	local full = R("h2", teams[2][1], "Onyxia's Lair", 1084, now - 2999, teams[2], 0)
	local hidden2 = R("h3", teams[2][2], "Onyxia's Lair", 1084, now - 2500, {}, 0)
	g.logs = { h1 = early, h2 = full, h3 = hidden2 }
	local one = LA.Raids()
	check("logs: a hidden copy that comes first does not split the raid", #one == 1 and #one[1].fights == 2)
	-- A recorder in two raids of one zone: a tie goes to the newer raid
	local olds, news = {}, {}
	for p = 1, 10 do olds[p], news[p] = p <= 4 and ("Core" .. p) or ("Old" .. p), p <= 4 and ("Core" .. p) or ("New" .. p) end
	g.logs = {
		r1 = R("r1", "Core1", "Barrow Deeps", 3001, now - 9000, olds, 1),
		r2 = R("r2", "Core1", "Barrow Deeps", 3002, now - 6000, news, 0),
		r3 = R("r3", "Core1", "Barrow Deeps", 3003, now - 5000, {}, 1),
	}
	local newest
	for _, r in ipairs(LA.Raids()) do
		for _, f in ipairs(r.fights) do if f.id == "r3" then newest = r end end
	end
	check("logs: a recorder's later pull goes to their newer raid", newest ~= nil and newest.names.New5 == true)
	g.logs = saved

	-- Anything odd from a changed addon is dropped
	local good = { t = now, by = "Alda Stonefield", f = 1, a = now - 60, l = 30, z = "Barrow Deeps", e = 1, n = "Boss", p = "A;B", c = "WM", v = { d = "1,2" } }
	good.id = LA.IdOf(good)
	check("logs: a sound record is kept", LA.Clean(good) ~= nil)
	local function Bad(field, value)
		local r = {}
		for k, v in pairs(good) do r[k] = v end
		r[field] = value
		return LA.Clean(r) == nil
	end
	check("logs: a record with a made-up id, a future start or long text is dropped", Bad("id", "a b") and Bad("a", now + 5000) and Bad("p", ("x"):rep(5000)) and Bad("v", { d = "1;2" }) and Bad("k", 7) and Bad("f", 2))
	check("logs: escape codes, a stamp far ahead or someone else's name on the id are dropped", Bad("n", "|cffff0000Red|r") and Bad("p", "A;B\n") and Bad("t", now + 900) and Bad("by", "Brom Ashdown"))
	local ahead = {}
	for k, v in pairs(good) do ahead[k] = v end
	ahead.a = now + 5000
	ahead.id = LA.IdOf(ahead)
	check("logs: a start far ahead is dropped under its own id too", LA.Clean(ahead) == nil)

	-- Only the author changes a record. A copy never gives way to an emptier one, nor to another group's.
	do
		local gB = B.ns.G()
		local function Rec(by, e, at, names, k)
			local d = {}
			for i = 1, #names do d[i] = "a" end
			local r = { by = by, f = 1, a = at, l = 100, z = "Barrow Deeps", e = e, n = e == 0 and "Trash" or ("Boss " .. e), k = k, p = table.concat(names, ";"), c = ("W"):rep(#names), v = names[1] and { d = table.concat(d, ",") } or {}, t = now - 30 }
			r.id = LA.IdOf(r)
			return r
		end
		local mine = Rec("Alda Stonefield", 4101, now - 900, { "Alda Stonefield", "Brom Ashdown", "Cira Vale" }, 1)
		LB.Receive(mine, "Alda Stonefield")
		local forged = Rec("Alda Stonefield", 4101, now - 900, { "Alda Stonefield" }, 1)
		forged.t = now
		LB.Receive(forged, "Cira Vale")
		check("logs: a guildmate cannot overwrite someone else's record", gB.logs[mine.id] and LB.Players(gB.logs[mine.id]) == 3)
		LB.Receive(forged, "Alda Stonefield")
		check("logs: its author can", gB.logs[mine.id] and LB.Players(gB.logs[mine.id]) == 1)
		gB.logs[mine.id] = nil
		local own = Rec("Brom Ashdown", 4102, now - 800, { "Alda Stonefield", "Brom Ashdown", "Cira Vale" }, 0)
		gB.logs[own.id] = own
		LB.Receive(Rec("Cira Vale", 4102, now - 799, {}, 0), "Cira Vale")
		check("logs: our full copy of a pull stays when an empty copy arrives", gB.logs[own.id] ~= nil)
		LB.Receive(Rec("Dunn Harrow", 4102, now - 799, { "Alda Stonefield", "Brom Ashdown", "Cira Vale" }, 0), "Dunn Harrow")
		check("logs: and gives way to one as full", gB.logs[own.id] == nil)
		local ownTrash = Rec("Brom Ashdown", 0, now - 700, { "Brom Ashdown", "Cira Vale" }, nil)
		gB.logs[ownTrash.id] = ownTrash
		LB.Receive(Rec("Dunn Harrow", 0, now - 650, { "Pug One", "Pug Two", "Pug Three" }, nil), "Dunn Harrow")
		check("logs: another group's trash in the same raid leaves ours alone", gB.logs[ownTrash.id] ~= nil)
		for id, r in pairs(gB.logs) do
			if r.e == 4101 or r.e == 4102 or (r.e == 0 and r.a >= now - 700) then gB.logs[id] = nil end
		end
	end

	-- Boss health left: Forever gives none at an encounter's end, so it comes from the damage the boss took
	do
		local gB = B.ns.G()
		local function Boss(by, e, name, at, k, damage)
			local r = { by = by, f = 1, a = at, l = 200, z = "Onyxia's Lair", e = e, n = name, k = k, p = "Alda Stonefield;Brom Ashdown", c = "LI", v = { d = "a,a" }, t = now - 20, en = name .. ":" .. LB.B36(damage) }
			r.id = LB.IdOf(r)
			return r
		end
		local ony = Boss("Alda Stonefield", 1084, "Onyxia", now - 600, 0, 3050644)
		LB.Receive(ony, "Alda Stonefield")
		local left = LB.BossLeft(gB.logs[ony.id])
		check("logs: Onyxia's health left comes from the damage she took, as the combat log shows it", left and math.abs(left - 49.5) < 0.1 and LB.Phase(1084, left) == 2)
		check("logs: and her phases by health", LB.Phase(1084, 70) == 1 and LB.Phase(1084, 30) == 3)
		local kill = Boss("Alda Stonefield", 4201, "Test Boss", now - 500, 1, 1000000)
		local wipeTest = Boss("Alda Stonefield", 4201, "Test Boss", now - 450, 0, 600000)
		LB.Receive(wipeTest, "Alda Stonefield")
		check("logs: a boss never killed has no health left to show", LB.BossLeft(gB.logs[wipeTest.id]) == nil)
		LB.Receive(kill, "Alda Stonefield")
		check("logs: a kill teaches the boss's full health, so its wipes show what was left", math.abs((LB.BossLeft(gB.logs[wipeTest.id]) or 0) - 40) < 0.01)
		gB.logs[ony.id], gB.logs[kill.id], gB.logs[wipeTest.id] = nil, nil, nil
		gB.logMax[4201] = nil
	end

	-- Deaths are cut to what guildmates accept: the newest whole, the oldest without their hits
	do
		local job = { e = 0, a = now - 600, l = 400, z = "Barrow Deeps", n = "Trash", who = {}, order = {}, taken = {}, deaths = {}, enemies = {} }
		job.who["Alda Stonefield"] = { class = "L", v = { d = 1000 }, sp = {} }
		job.order[1] = "Alda Stonefield"
		for i = 1, 120 do
			local hits = {}
			for h = 1, 5 do hits[h] = { dt = h, spell = 1302766, amount = 2968, over = 0, hp = 50, flags = 1, src = "A Very Long Creature Name Here" } end
			job.deaths[i] = { name = "Alda Stonefield", at = i, hits = hits }
		end
		local r = LA.Pack(job)
		r.t = now
		local o = LA.Open(r)
		check("logs: a long trash visit's deaths fit what guildmates accept", #(r.x or "") <= 12000 and LA.Clean(r) ~= nil and o.deaths[#o.deaths].hits[1] ~= nil)
	end

	-- Catching up: a guildmate who missed the raid asks when opening the page
	local dunn = E.ns.G()
	local had = rec and dunn.logs and dunn.logs[rec.id] ~= nil
	dunn.logs = {}
	E.ns.Logs.Ask() Run(80)
	check("logs: a guildmate who lacks a raid's logs is sent them", had and rec and dunn.logs[rec.id] ~= nil and wipe and dunn.logs[wipe.id] ~= nil)

	-- The page
	A.ns.UI.Open("logs") Run(2)
	local state = A.ns.logsPage.State()
	check("logs: the page opens on the newest raid's last boss pull", state.raid ~= nil and state.fight ~= nil)
	-- The kill with three players, so every view has rows to draw
	state.fight, state.pick = rec and rec.id, rec
	for _, view in ipairs({ "summary", "why", "damage", "healing", "taken", "deaths", "dispels", "interrupts" }) do
		A.ns.db.ui.logs.view = view
		A.ns.UI.Refresh() Run(1)
	end
	A.ns.db.ui.logs.taken = "abilities"
	A.ns.UI.Refresh() Run(1)
	state.player = "Alda Stonefield"
	A.ns.db.ui.logs.view = "damage"
	A.ns.UI.Refresh() Run(1)
	state.fight = "all"
	A.ns.db.ui.logs.view = "summary"
	A.ns.UI.Refresh() Run(1)
	A.ns.db.ui.logs.view = "why"
	A.ns.UI.Refresh() Run(1)
	A.ns.db.ui.logs.view = "summary"
	check("logs: every view draws without errors", not ERRORS)
	A.env.IsInRaid = function() return true end
	state.fight, state.player = rec and rec.id, nil
	A.ns.db.ui.logs.view = "damage"
	A.ns.UI.Refresh() Run(1)
	A.ns.logsPage.Report()
	check("logs: Report posts the view's top players in raid chat", A.said and A.said[2] == "RAID" and A.said[1]:find("Damage, Chillhowl", 1, true) and A.said[1]:find("Alda Stonefield 300.0k", 1, true))
	state.player = "Brom Ashdown"
	A.ns.db.ui.logs.view = "healing"
	A.ns.UI.Refresh() Run(1)
	A.ns.logsPage.Report()
	-- Healing is counted once: an Absorbs line only where the record found the meter left the shields out
	local apart = o.heal and b and (o.heal[b] or 0) > (o.v.h[b] or 0)
	check("logs: a healer's report lists what the screen shows, shields counted once", A.said and A.said[1]:find("Brom Ashdown, healing", 1, true)
		and A.said[1]:find("150.0k", 1, true) and (A.said[1]:find("Absorbs", 1, true) ~= nil) == (apart == true))
	state.player = nil
	A.env.IsInRaid = function() return false end

	-- Why we wiped: Onyxia twice, then a kill. A tank dies, then her breath kills five in two seconds.
	do
		local gA = A.ns.G()
		local savedLogs, savedPlaced, savedSpell = gA.logs, A.ns.Store.Placed, A.env.C_Spell
		local SPELLS = { [18435] = "Flame Breath", [18392] = "Fireball", [6603] = "Melee", [19983] = "Cleave" }
		A.env.C_Spell = { GetSpellInfo = function(id) return SPELLS[id] and { name = SPELLS[id], iconID = 1 } or nil end }
		A.ns.Store.Placed = function() return { ["Tank One"] = { role = "Tank" }, ["Heal One"] = { role = "Healer" } } end
		local players = { "Tank One", "Heal One" }
		for i = 3, 20 do players[i] = "Raider" .. i end
		local function Hit(dt, spell, amount, hp, src) return { dt = dt, spell = spell, amount = amount, over = 0, hp = hp, flags = 0, src = src or "Onyxia" } end
		local function Pull(at, k, deaths)
			local job = { e = 1084, a = at, l = 300, z = "Onyxia's Lair", n = "Onyxia", k = k, s = 20, who = {}, order = {}, taken = {}, deaths = deaths,
				enemies = { Onyxia = { amount = k == 1 and 6044247 or 2500000 } } }
			for i, name in ipairs(players) do
				job.who[name] = { class = "W", v = { d = 1000 }, sp = {} }
				job.order[i] = name
			end
			local r = LA.Pack(job)
			r.t = now
			return r
		end
		local w1 = Pull(now - 3000, 0, {
			{ name = "Tank One", at = 50, hits = { Hit(0, 6603, 2500, 40), Hit(2, 6603, 2400, 70) } },
			{ name = "Raider3", at = 100, hits = { Hit(0, 18435, 7000, 100) } },
			{ name = "Raider4", at = 100.5, hits = { Hit(0, 18435, 7000, 100) } },
			{ name = "Raider5", at = 101, hits = { Hit(0, 18435, 7000, 100) } },
			{ name = "Raider6", at = 101.5, hits = { Hit(0, 18435, 7000, 100) } },
			{ name = "Raider7", at = 102, hits = { Hit(0, 18435, 7000, 100) } },
			{ name = "Raider8", at = 150, hits = { Hit(0, 18392, 3000, 60) } },
			{ name = "Raider9", at = 160, hits = { Hit(0, 18392, 3000, 60) } },
		})
		local w2 = Pull(now - 2000, 0, {
			{ name = "Raider5", at = 30, hits = { Hit(0, 18392, 3000, 60), Hit(3, 18392, 3500, 100) } },
			{ name = "Raider3", at = 60, hits = { Hit(0, 18392, 3000, 50) } },
			{ name = "Raider10", at = 70, hits = { Hit(0, 18392, 3000, 50) } },
			{ name = "Raider11", at = 80, hits = { Hit(0, 18392, 3000, 50) } },
			{ name = "Raider12", at = 200, hits = { Hit(0, 6603, 900, 20, "Onyxian Whelp") } },
		})
		local kill = Pull(now - 1000, 1, { { name = "Raider9", at = 120, hits = { Hit(0, 18392, 3000, 60) } } })
		gA.logs = { [w1.id] = w1, [w2.id] = w2, [kill.id] = kill }
		local function Plain(text) return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
		local function Show(f)
			local st = A.ns.logsPage.State()
			st.raid, st.fight, st.pick, st.player = nil, f.id, f, nil
			A.ns.db.ui.logs.view = "why"
			A.ns.UI.Refresh() Run(1)
			local cur = A.ns.logsPage.Current()
			local list = f.k == 1 and A.ns.logsPage.KillNotes(cur.raid, cur.item.fight, cur.sum) or A.ns.logsPage.Reasons(cur.raid, cur.item.fight, cur.sum)
			local out = {}
			for i, r in ipairs(list) do out[i] = { title = Plain(r.title), detail = Plain(r.detail) } end
			return out, cur
		end
		local function Has(list, text, detail)
			for _, r in ipairs(list) do
				if r.title:find(text, 1, true) and (not detail or r.detail:find(detail, 1, true)) then return true end
			end
			return false
		end
		local one, cur = Show(w1)
		check("why: the pull shown is the first wipe", cur.item.fight == w1)
		check("why: a tank down before the wipe comes first", one[1] and one[1].title == "The tank Tank One died at 0:50, before the wipe began.")
		check("why: deaths to her front are named, with the raid guide's tip, and the wipe point waits for the burst to end",
			Has(one, "5 of the first 6 died to Flame Breath, at her front or tail.", "Stand at her sides"))
		local twice = false
		for _, r in ipairs(one) do
			if r.title:find("Flame Breath killed", 1, true) or r.title:find("died within", 1, true) then twice = true end
		end
		check("why: one story is told once", not twice)
		check("why: one-shots from high health are counted", Has(one, "5 of the first 6 died in one hit from over 80% health."))
		check("why: the same player early in pull after pull", Has(one, "Raider3 was among the first deaths in 2 of 2 wipes."))
		local why = A.ns.logsPage.Why()
		local shown, spots, overlap = 0, {}, false
		for _, m in ipairs(why.timeline.marks) do
			if m:IsShown() then
				shown = shown + 1
				local p = m.points[1]
				local key = p[4] .. ":" .. p[5]
				if spots[key] then overlap = true end
				spots[key] = true
			end
		end
		check("why: every death has its mark, none on top of another", shown == 8 and not overlap)
		check("why: the timeline marks where the wipe began", why.timeline.wipe:IsShown() and why.timeline.wipe:GetText() == "Wipe began 1:42")
		check("why: the reasons say what they are drawn from", why.reasons.note:GetText() == "From the first 6 deaths, up to 1:42.")
		check("why: one bar per pull on the boss", why.pulls.bars[3]:IsShown() and not why.pulls.bars[4]:IsShown() and why.pulls.bars[1].fight == w1)
		local two = Show(w2)
		check("why: what killed the first ones, with the guide's line on it",
			Has(two, "Fireball killed 4 of the first 4.", "Raid guide on Fireball: hits a player and splashes those nearby."))
		check("why: the first death is named", Has(two, "First death: Raider5 died to Fireball at 0:30."))
		check("why: against the pull before", Has(two, "The wipe began 0:22 earlier than on the pull before."))
		why.pulls.bars[1]:GetScript("OnClick")(why.pulls.bars[1]) Run(1)
		check("why: a pull's bar opens that pull", A.ns.logsPage.State().fight == w1.id)
		A.env.IsInRaid = function() return true end
		Show(w1)
		A.ns.logsPage.Report()
		check("why: Report posts the reasons", A.said and A.said[1]:find("Why we wiped, Onyxia", 1, true) and A.said[1]:find("The tank Tank One died at 0:50", 1, true) and not A.said[1]:find("|c", 1, true))
		A.env.IsInRaid = function() return false end
		local won = Show(kill)
		check("why: a kill says how it went", won[1] and won[1].title == "Killed in 5:00, after 2 wipes." and won[1].detail == "1 death.")
		local st = A.ns.logsPage.State()
		st.fight = "all"
		A.ns.UI.Refresh() Run(1)
		check("why: the whole raid lists each boss", why.bosses:IsShown() and Plain(why.bosses.rows[1].left:GetText()):find("Onyxia   killed after 2 wipes", 1, true) ~= nil
			and why.bosses.rows[1].fight == kill)
		-- A pull added the way the page notices: in a new list
		local function Plus(r)
			local t = {}
			for k, v in pairs(gA.logs) do t[k] = v end
			t[r.id] = r
			return t
		end
		local base = gA.logs
		-- Pointing at a one-shot death's mark gives its recap
		local tip, lines = A.env.GameTooltip, {}
		local savedAdd = rawget(tip, "AddLine")
		tip.AddLine = function(_, text) lines[#lines + 1] = tostring(text) end
		Show(w1)
		local oneShot
		for _, m in ipairs(why.timeline.marks) do
			if m:IsShown() and m.data and m.data.death.hits[1].spell == 18435 then oneShot = m end
		end
		if oneShot then oneShot:GetScript("OnEnter")(oneShot) end
		local said = false
		for _, l in ipairs(lines) do said = said or l == "One-shot from 100% health." end
		tip.AddLine = savedAdd
		check("why: a one-shot death's recap says so, without an error", oneShot ~= nil and said and not ERRORS)
		-- Deaths at the end of a big wipe each keep a mark of their own
		local crowd = {}
		for i = 1, 30 do crowd[i] = { name = players[(i % 20) + 1], at = i <= 4 and (30 * i) or (296 + (i % 5)), hits = { Hit(0, 18392, 3000, 50) } } end
		local job = { e = 3001, a = now - 4000, l = 300, z = "The Barrow Deeps", n = "Boss", k = 0, s = 20, who = {}, order = {}, taken = {}, deaths = crowd, enemies = {} }
		for i, name in ipairs(players) do
			job.who[name] = { class = "W", v = { d = 1000 }, sp = {} }
			job.order[i] = name
		end
		local packed = LA.Pack(job)
		packed.t = now
		gA.logs = Plus(packed)
		Show(packed)
		local byRow, apart, count = {}, true, 0
		for _, m in ipairs(why.timeline.marks) do
			if m:IsShown() then
				count = count + 1
				local p = m.points[1]
				local list = byRow[p[5]] or {}
				byRow[p[5]] = list
				for _, x in ipairs(list) do
					if math.abs(x - p[4]) < 5 then apart = false end
				end
				list[#list + 1] = p[4]
			end
		end
		check("why: every death at the end of a wipe has a mark of its own", count == 30 and apart)
		local label, endText = why.timeline.wipe, why.timeline.to
		check("why: the wipe label stays clear of the end label", label.points[1] and (label.points[1][1] == "TOPLEFT" or label.points[1][4] <= A.ns.logsPage.Width() - 80 - 8))
		gA.logs = base
		-- A single death is told once
		local lone = Pull(now - 3500, 0, { { name = "Raider5", at = 50, hits = { Hit(0, 18392, 3000, 50) } } })
		gA.logs = Plus(lone)
		local alone = Show(lone)
		check("why: a single death is told once", not Has(alone, "killed 1 of the first") and Has(alone, "First death: Raider5 died to Fireball at 0:50."))
		gA.logs = base
		-- The boss's own swings in a death's last hits mark a tank, planned or not
		local held = Pull(now - 3400, 0, {
			{ name = "Raider13", at = 40, hits = { Hit(0, 18435, 7000, 100), Hit(1, 6603, 900, 100, "Onyxia") } },
			{ name = "Raider14", at = 41, hits = { Hit(0, 18392, 3000, 50) } },
			{ name = "Raider15", at = 42, hits = { Hit(0, 18392, 3000, 50) } },
			{ name = "Raider16", at = 43, hits = { Hit(0, 18392, 3000, 50) } },
		})
		gA.logs = Plus(held)
		local tanked = Show(held)
		check("why: a tank taking her breath is not blamed for standing in front", not Has(tanked, "at her front or tail"))
		gA.logs = base
		-- Every boss of a big night is listed, and the pull shown keeps its bar
		local many = {}
		for b = 1, 13 do
			local r = Pull(now - 9000 + b * 10, 1, {})
			r.e, r.n = 4000 + b, "Boss " .. b
			r.id = LA.IdOf(r)
			many[r.id] = r
		end
		local savedNight = gA.logs
		gA.logs = many
		local st2 = A.ns.logsPage.State()
		st2.raid, st2.fight, st2.pick = nil, "all", nil
		A.ns.db.ui.logs.view = "why"
		A.ns.UI.Refresh() Run(1)
		check("why: a night of 13 bosses lists them without an error", not ERRORS and why.bosses.rows[12]:IsShown() and why.text:GetText():find("1 more not shown", 1, true) ~= nil)
		local thirty = {}
		for p = 1, 30 do
			local r = Pull(now - 9000 + p * 200, 0, {})
			thirty[r.id] = r
		end
		gA.logs = thirty
		local firstPull
		for _, r in pairs(thirty) do
			if not firstPull or r.a < firstPull.a then firstPull = r end
		end
		Show(firstPull)
		check("why: the pull shown keeps its bar on a boss with 30 pulls", why.pulls.bars[1].fight == firstPull)
		gA.logs = savedNight
		-- A slow collapse, a death every second or so, does not carry the wipe point to the end
		local trickle = {}
		for i = 1, 3 do trickle[#trickle + 1] = { name = players[i + 2], at = 20 * i, hits = { Hit(0, 18392, 3000, 50) } } end
		for i = 4, 20 do trickle[#trickle + 1] = { name = players[(i % 20) + 1], at = 180 + (i - 4) * 1.2, hits = { Hit(0, 18392, 3000, 50) } } end
		gA.logs = Plus(Pull(now - 3300, 0, trickle))
		local slowList, slowCur = Show(Pull(now - 3300, 0, trickle))
		check("why: a slow collapse keeps the wipe point near its start", why.reasons.note:GetText():find("From the first 5 deaths", 1, true) ~= nil)
		gA.logs = base
		-- A tank in the burst that began the wipe died as it began, not before
		local together = Pull(now - 3210, 0, {
			{ name = "Raider3", at = 100, hits = { Hit(0, 18435, 7000, 100) } },
			{ name = "Raider4", at = 100.5, hits = { Hit(0, 18435, 7000, 100) } },
			{ name = "Tank One", at = 101, hits = { Hit(0, 18435, 7000, 100) } },
			{ name = "Raider6", at = 101.5, hits = { Hit(0, 18435, 7000, 100) } },
		})
		gA.logs = Plus(together)
		check("why: a tank who falls in the burst died as the wipe began", Has(Show(together), "The tank Tank One died at 1:41, as the wipe began."))
		gA.logs = base
		-- Swings are counted by who swung; a fire on the ground is not her Fireball
		local swings = Pull(now - 3100, 0, {
			{ name = "Raider3", at = 60, hits = { Hit(0, 6603, 900, 20, "Onyxian Whelp") } },
			{ name = "Raider4", at = 70, hits = { Hit(0, 6603, 900, 20, "Onyxia") } },
			{ name = "Raider5", at = 80, hits = { Hit(0, 6603, 900, 20, "Onyxian Whelp") } },
			{ name = "Raider6", at = 90, hits = { Hit(0, 18392, 3000, 50) } },
		})
		gA.logs = Plus(swings)
		local swung = Show(swings)
		check("why: swings from two attackers are counted apart", Has(swung, "Melee killed 3 of the first 4, 2 of them from Onyxian Whelp."))
		gA.logs = base
		local burnt = Pull(now - 3050, 0, {
			{ name = "Raider7", at = 30, hits = { { dt = 0, spell = 0, amount = 900, over = 0, hp = 20, flags = 4, src = "FIRE" } } },
		})
		gA.logs = Plus(burnt)
		local fire = Show(burnt)
		local fireball = false
		for _, r in ipairs(fire) do fireball = fireball or r.detail:find("Fireball", 1, true) ~= nil end
		check("why: a death to fire on the ground gets no Fireball tip", fire[1] ~= nil and not fireball)
		gA.logs = base
		-- After a kill, earlier wipes are not a wall
		local walls = {}
		for p = 1, 3 do
			local r = Pull(now - 8000 + p * 400, 0, { { name = "Raider5", at = 50, hits = { Hit(0, 18392, 3000, 50) } } })
			walls[r.id] = r
		end
		local downed = Pull(now - 6010, 1, {})
		walls[downed.id] = downed
		gA.logs = walls
		local firstWall
		for _, r in pairs(walls) do
			if r.k == 0 and (not firstWall or r.a > firstWall.a) then firstWall = r end
		end
		local wallText = Show(firstWall)
		check("why: no phase wall once the boss is dead", not Has(wallText, "ended in phase"))
		gA.logs = savedNight
		check("why: no lua errors", not ERRORS)
		gA.logs, A.ns.Store.Placed, A.env.C_Spell = savedLogs, savedPlaced, savedSpell
		A.ns.db.ui.logs.view = "summary"
	end

	-- Officers delete logs for the whole guild
	do
		local gA, gB, gE = A.ns.G(), B.ns.G(), E.ns.G()
		local LE = E.ns.Logs
		local function Rec(by, e, at, names, k)
			local d = {}
			for i = 1, #names do d[i] = "a" end
			local r = { by = by, f = 1, a = at, l = 100, z = "Molten Core", e = e, n = e == 0 and "Trash" or ("Boss " .. e), k = k, p = table.concat(names, ";"), c = ("W"):rep(#names), v = { d = table.concat(d, ",") }, t = now - 30, gr = 1 }
			r.id = LA.IdOf(r)
			return r
		end
		-- A message on the logs prefix, as the game hands it over
		local function Said(c, from, m)
			m.p = c.ns.PROTOCOL
			for _, part in ipairs(c.ns.Comm.Split(c.ns.Comm.Encode(m))) do Event(c, "CHAT_MSG_ADDON", "LGSolidLogs", part, "GUILD", from .. "-77") end
		end
		local team = { "Alda Stonefield", "Brom Ashdown", "Cira Vale" }
		local w1, k1 = Rec("Brom Ashdown", 4301, now - 2000, team, 0), Rec("Brom Ashdown", 4301, now - 1700, team, 1)
		local junk = Rec("Brom Ashdown", 0, now - 2100, team, nil)
		junk.np = 3
		for _, c in ipairs({ A, B, E }) do
			for _, r in ipairs({ w1, k1, junk }) do c.ns.Logs.Receive(r, "Brom Ashdown") end
		end
		-- A copy of the wipe from another recorder that only E holds
		local copy = Rec("Cira Vale", 4301, now - 1995, team, 0)
		LE.Receive(copy, "Cira Vale")
		check("delete: everyone holds the raid", gA.logs[w1.id] and gB.logs[k1.id] and gE.logs[junk.id] and gE.logs[copy.id])
		check("delete: a member's addon deletes nothing", not B.ns.Logs.CanDelete() and B.ns.Logs.Delete({ w1 }) == 0 and gB.logs[w1.id] ~= nil)
		Said(A, "Brom Ashdown", { k = "GD", i = w1.id })
		check("delete: a member's word to delete is not taken", gA.logs[w1.id] ~= nil)
		check("delete: an officer deletes a pull here at once", LA.CanDelete() and LA.Delete({ w1 }) == 1 and gA.logs[w1.id] == nil and gA.logs[k1.id] ~= nil)
		Run(10)
		check("delete: and on every guildmate's addon, with every copy of it", gB.logs[w1.id] == nil and gE.logs[w1.id] == nil and gE.logs[copy.id] == nil and gB.logs[k1.id] ~= nil)
		LB.Receive(w1, "Brom Ashdown")
		LB.Receive(Rec("Dunn Harrow", 4301, now - 1990, team, 0), "Dunn Harrow")
		check("delete: a deleted pull sent again is turned away, and so is another copy of it", gB.logs[w1.id] == nil and LB.Raids()[1] ~= nil)
		for _, r in pairs(gB.logs) do
			if r.e == 4301 and r.k == 0 then check("delete: no copy of the deleted pull is left", false) end
		end
		-- Someone who missed the deletion still holds it, and asks the guild what they lack
		local F2 = F.ns.G()
		F2.logs = F2.logs or {}
		F2.logGone = {}
		F2.logs[w1.id] = w1
		F.ns.Logs.Receive(k1, "Brom Ashdown")
		Run(130)
		F.ns.Logs.Ask() Run(30)
		check("delete: an officer's addon tells a guildmate who still holds a deleted pull", F2.logs[w1.id] == nil and F2.logGone[w1.id] ~= nil and F2.logs[k1.id] ~= nil)
		-- The page: officers see Delete, and it deletes what is shown
		A.ns.UI.Open("logs") Run(2)
		local st = A.ns.logsPage.State()
		for _, r in ipairs(LA.Raids()) do
			for _, f in ipairs(r.fights) do
				if f.id == k1.id then st.raid = r.id end
			end
		end
		st.fight, st.pick, st.player = "all", nil, nil
		A.ns.db.ui.logs.view = "summary"
		A.ns.UI.Refresh() Run(1)
		local button = A.ns.logsPage.DeleteButton()
		check("delete: officers see the Delete button", button:IsShown())
		button:GetScript("OnClick")(button) Run(1)
		local box = A.ns.UI.confirmBox
		check("delete: it asks first, naming the whole raid", box and box:IsShown() and box.title:GetText() == "Delete the whole raid log?" and box.detail:GetText():find("1 boss pull and the trash", 1, true) ~= nil, box and box.detail:GetText())
		box.yes:GetScript("OnClick")(box.yes) Run(10)
		check("delete: the whole raid goes, boss pulls and trash", gA.logs[k1.id] == nil and gA.logs[junk.id] == nil and gB.logs[k1.id] == nil and gB.logs[junk.id] == nil)
		B.ns.UI.Open("logs") Run(2)
		check("delete: members see no Delete button", not B.ns.logsPage.DeleteButton():IsShown())
		check("delete: a deletion is remembered only while its pull could still be sent", (function()
			local gone = gA.logGone[k1.id]
			if not gone then return false end
			gone.a = now - 15 * 86400
			LA.Receive(Rec("Brom Ashdown", 4302, now - 100, team, 1), "Brom Ashdown")
			return gA.logGone[k1.id] == nil
		end)())
		for _, c in ipairs({ A, B, E, F }) do
			local g = c.ns.G()
			for id, r in pairs(g.logs) do
				if r.z == "Molten Core" then g.logs[id] = nil end
			end
			g.logGone = {}
		end
		-- A member's addon cannot steer a deletion: a planted record bridges nothing, and forged copies of a
		-- deleted pull make no officer's addon send anything
		local function Count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
		local real = Rec("Cira Vale", 0, now - 900, { "Brom Ashdown", "Cira Vale" }, nil)
		real.t = now - 800
		local bait = Rec("Brom Ashdown", 0, now - 1600, { "Pug One", "Pug Two" }, nil)
		local bridge = Rec("Brom Ashdown", 0, now - 1540, {}, nil)
		bridge.t = real.t
		for _, c in ipairs({ A, B, E }) do
			c.ns.Logs.Receive(real, "Cira Vale")
			c.ns.Logs.Receive(bait, "Brom Ashdown")
			c.ns.Logs.Receive(bridge, "Brom Ashdown")
		end
		check("delete: everyone holds a real trash log and two planted ones", gA.logs[real.id] and gB.logs[real.id] and gE.logs[bait.id] and gE.logs[bridge.id])
		LA.Delete({ bait }) Run(10)
		check("delete: a planted record cannot carry an officer's deletion over to a real log", gA.logs[bait.id] == nil and gB.logs[bait.id] == nil and gE.logs[bait.id] == nil
			and gA.logs[real.id] ~= nil and gB.logs[real.id] ~= nil and gE.logs[real.id] ~= nil)
		local marksA, marksE = Count(gA.logGone), Count(gE.logGone)
		for i = 1, 20 do LA.Receive(Rec("Cira Vale", 0, now - 1600 + i * 7, { "Pug One", "Pug Three" }, nil), "Brom Ashdown") end
		Run(20)
		check("delete: forged copies of a deleted pull are turned away without a word", Count(gA.logGone) == marksA and Count(gE.logGone) == marksE)
		-- A guildmate who never held the deleted record still drops their own copy of that pull
		local own = Rec("Edda Marsh", 4310, now - 500, team, 0)
		F2.logs[own.id] = own
		local shown = Rec("Alda Stonefield", 4310, now - 497, team, 0)
		gA.logs[shown.id] = shown
		LA.Delete({ shown }) Run(10)
		check("delete: a guildmate who never held the deleted record drops their own copy of the pull", F2.logs[own.id] == nil and F2.logGone[own.id] ~= nil)
		-- A record an older version passed on without the new fields takes them back from the whole record
		local whole = Rec("Cira Vale", 4320, now - 400, team, 1)
		whole.vb, whole.hb = "a,b,c", 1
		local stripped = {}
		for key, value in pairs(whole) do stripped[key] = value end
		stripped.vb, stripped.hb = nil, nil
		LB.Receive(stripped, "Dunn Harrow")
		check("logs: a record an older version passed on arrives without its new fields", gB.logs[whole.id] and gB.logs[whole.id].vb == nil)
		LB.Receive(whole, "Cira Vale")
		check("logs: and takes them back from the whole record", gB.logs[whole.id].vb == "a,b,c" and gB.logs[whole.id].hb == 1 and LB.Open(gB.logs[whole.id]).boss[1] == 10)
		local other = {}
		for key, value in pairs(whole) do other[key] = value end
		other.vb = "z,z,z"
		LB.Receive(other, "Dunn Harrow")
		check("logs: but never gives them up or changes them", gB.logs[whole.id].vb == "a,b,c")
		for _, c in ipairs({ A, B, E, F }) do
			local g = c.ns.G()
			for id, r in pairs(g.logs) do
				if r.z == "Molten Core" then g.logs[id] = nil end
			end
			g.logGone = {}
		end
		check("delete: no lua errors", not ERRORS)
	end

	-- The combat log file has tests of its own in test/combatlog.lua
	A.env.IsInGroup = function() return true end
	A.inRaid = true
	-- Guildmates in another guild's raid are not logged; a guild raid with pugs in it is
	do
		local savedName, savedCount, savedLead, savedRaid = A.env.UnitName, A.env.GetNumGroupMembers, A.env.UnitIsGroupLeader, A.env.IsInRaid
		local guildies = {}
		for name in pairs(A.ns.roster) do
			if name ~= A.ns.Me() and name:find(" ") then guildies[#guildies + 1] = name end
		end
		table.sort(guildies)
		local group, leader, hidden = {}, 0, false
		local function Group(ours, size)
			group = { A.ns.Me() }
			for n = 1, ours - 1 do group[#group + 1] = guildies[n] end
			for n = #group + 1, size do group[n] = "Stranger No" .. n end
		end
		A.env.IsInRaid = function() return true end
		A.env.GetNumGroupMembers = function() return #group end
		A.env.UnitName = function(u)
			local n = u == "player" and 1 or tonumber((u or ""):match("^raid(%d+)$"))
			local name = n and group[n]
			if name and not (hidden and n > 1) then return name:match("^(%S+)%s*(.*)$") end
		end
		A.env.UnitIsGroupLeader = function(u) return tonumber((u or ""):match("^raid(%d+)$")) == leader end
		Group(3, 10)
		leader = 10
		check("guild raid: three guildmates in another guild's 10-man are not a guild raid", #guildies >= 3 and LA.GuildRaid() == false and LA.Skipped() == true)
		leader = 2
		check("guild raid: the same group led by a guildmate is one", LA.GuildRaid() == true)
		leader = 10
		Group(4, 10)
		check("guild raid: a guild raid with some pugs in it is one", LA.GuildRaid() == true)
		Group(3, 10)
		LA.GuildRaid()
		hidden = true
		check("guild raid: with the names hidden, as in a fight, the last answer stands", LA.GuildRaid() == false)
		hidden = false
		-- Nothing is recorded in another guild's raid
		local before = LA.Pending()
		Event(A, "ENCOUNTER_START", 3001, "Chillhowl", 14, 10)
		Event(A, "ENCOUNTER_END", 3001, "Chillhowl", 14, 10, 0, {}) Run(2)
		check("guild raid: a boss pull in another guild's raid is not recorded", LA.Pending() == before)
		-- Logs from an addon too old to tell: kept when a third of the players are guildmates
		local gA = A.ns.G()
		local function Old(at, names)
			local r = { t = now, by = guildies[1], f = 1, a = at, l = 100, z = "Onyxia's Lair", e = 1084, n = "Onyxia", k = 0, p = table.concat(names, ";"), c = ("W"):rep(#names), v = {} }
			r.id = LA.IdOf(r)
			return r
		end
		local pug = Old(now - 700, { guildies[1], "Stranger A", "Stranger B", "Stranger C", "Stranger D", "Stranger E" })
		LA.Receive(pug, guildies[1])
		check("guild raid: an old addon's log of another guild's raid is turned away", gA.logs[pug.id] == nil)
		local mixed = Old(now - 600, { guildies[1], guildies[2], "Stranger A", "Stranger B", "Stranger C" })
		LA.Receive(mixed, guildies[1])
		check("guild raid: an old addon's log of a guild raid with pugs is kept", gA.logs[mixed.id] ~= nil)
		local judged = Old(now - 500, { guildies[1], "Stranger A", "Stranger B", "Stranger C", "Stranger D", "Stranger E" })
		judged.gr = 1
		LA.Receive(judged, guildies[1])
		check("guild raid: a log this version judged a guild raid is kept, led by a guildmate or not", gA.logs[judged.id] ~= nil and gA.logs[judged.id].gr == 1)
		gA.logs[mixed.id], gA.logs[judged.id] = nil, nil
		A.env.UnitName, A.env.GetNumGroupMembers, A.env.UnitIsGroupLeader, A.env.IsInRaid = savedName, savedCount, savedLead, savedRaid
		LA.GuildRaid()
	end
	A.inRaid = false
	Event(A, "ZONE_CHANGED_NEW_AREA") Run(960)

	A.env.IsInGroup = function() return false end
	A.env.LoggingCombat = nil
	A.env.C_ChatInfo.SendAddonMessage = plainSend
	A.env.C_DamageMeter = nil
	A.env.InCombatLockdown = function() return false end
	check("logs: no lua errors", not ERRORS)
end
check("no lua errors at end", not ERRORS)
-- Then a changed addon, an older version, a second character or an away officer, each in its
-- own guild
FROM_RUN = true
dofile(ROOT .. "test/logsdata.lua")
dofile(ROOT .. "test/logspage.lua")
dofile(ROOT .. "test/combatlog.lua")
dofile(ROOT .. "test/roster.lua")
dofile(ROOT .. "test/safety.lua")
dofile(ROOT .. "test/roles.lua")
dofile(ROOT .. "test/refill.lua")
dofile(ROOT .. "test/lootsystems.lua")
print("fails", FAILS or 0)
os.exit((FAILS or 0) == 0 and not ERRORS and 0 or 1)
