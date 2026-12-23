-- The loot system the officers pick: wishlists, soft reserve with SR+, an open roll or the loot council.
-- Run alone (luajit test/lootsystems.lua) or from test/run.lua.
ROOT = ROOT or (arg and arg[0] and arg[0]:match("^(.*)test/[^/]+$")) or "./"
dofile(ROOT .. "test/mock.lua")
math.randomseed(SEED or 7)

local function check(what, ok, got)
	print((ok and "PASS  " or "FAIL  ") .. what .. ((not ok and got ~= nil) and ("   [" .. tostring(got) .. "]") or ""))
	if not ok then FAILS = (FAILS or 0) + 1 end
end

clients, timers = {}, {}
local GUILD = "Loot Guild"
local NAMES = { "Guild Master", "Officer", "Member", "Raider", "Initiate" }
local roster = {
	{ "Gro Holm", 0, "Paladin" }, { "Oda Lund", 1, "Warrior" }, { "Rut Berg", 3, "Priest" }, { "Mats Ek", 2, "Mage" },
	{ "Tove Dal", 3, "Druid" },
}
local function boot(c)
	c.rankNames = NAMES
	Event(c, "ADDON_LOADED", "LeatherGearSolid")
	Event(c, "PLAYER_LOGIN")
	Event(c, "PLAYER_ENTERING_WORLD")
	Event(c, "GUILD_ROSTER_UPDATE")
	return c
end
local function Click(b) b.handlers.OnClick(b, "LeftButton") Run(1) end
local function Count(t)
	local n = 0
	for _ in pairs(type(t) == "table" and t or {}) do n = n + 1 end
	return n
end

local Gm = boot(NewClient("Gro", "Holm", GUILD, 0, roster))
local Of = boot(NewClient("Oda", "Lund", GUILD, 1, roster))
local Ra = boot(NewClient("Rut", "Berg", GUILD, 3, roster))
local Me = boot(NewClient("Mats", "Ek", GUILD, 2, roster))
local To = boot(NewClient("Tove", "Dal", GUILD, 3, roster))
Run(40)
local SO, SR, SM = Of.ns.Store, Ra.ns.Store, Me.ns.Store
local RO, RR, RT = Of.ns.Reserve, Ra.ns.Reserve, To.ns.Reserve
local BLADE, RING, AXE = 17068, 18813, 17075

check("loot: by itself the guild uses wishlists, one reserve each and no SR+", SR.System() == "wish" and SO.System() == "wish"
	and select(1, SO.SoftRules()) == 1 and select(2, SO.SoftRules()) == 0 and SR.UsesWishlists())
check("loot: a member cannot pick the loot system", SM.SetOpt("ls", "sr") == false and SR.SetOpt("ls", "sr") == false and SO.System() == "wish")
check("loot: reserves cannot be made while the guild uses wishlists", RR.Add(BLADE) == false)

-- The officer picks soft reserve on Officers, Settings
Of.ns.UI.Open("officerset") Run(1)
local pick = Of.ns.lootSystem
check("loot: the settings page has the loot system and the soft reserve numbers", pick ~= nil and pick.soft.n ~= nil and pick.soft.plus ~= nil and pick.soft.cap ~= nil)
pick.choose("sr") Run(15)
check("loot: soft reserve reaches every addon, the member's too", SR.System() == "sr" and Gm.ns.Store.System() == "sr" and SM.System() == "sr" and To.ns.Store.System() == "sr")
check("loot: and the settings page says what it is", pick.note.text:find("reserves a few items", 1, true) ~= nil, pick.note.text)
check("loot: a reserve needs this version, so everyone older is asked to update", Of.ns.VersionDay(Of.ns.VERSION) == nil or SR.Opt("mv") == Of.ns.VERSION)

-- Pages: My reserves in place of My wishlist, Soft reserves in place of the guild's wishlists
Ra.ns.UI.Open("wish") Run(1)
check("loot: My wishlist is not shown under soft reserve: My reserves opens in its place", Ra.ns.db.ui.page == "reserve", Ra.ns.db.ui.page)
Of.ns.UI.Open("guildwish") Run(1)
check("loot: an officer opening Guild wishlists gets Soft reserves", Of.ns.db.ui.page == "reserves", Of.ns.db.ui.page)

-- Reserving
check("loot: a raider reserves an item", RR.Add(BLADE) == true)
local ok, why = RR.Add(RING)
check("loot: one reserve each, as the officers set", ok == false and why:find("You can reserve 1 item", 1, true) ~= nil, why)
local soft = pick.soft
Of.ns.UI.Open("officerset") Run(1)
Click(soft.n.step.next) Run(10)
check("loot: the officer gives two reserves each with the stepper", select(1, SR.SoftRules()) == 2 and soft.n.step.text.text == "2 items", soft.n.step.text.text)
check("loot: now the second reserve is taken, a reserve twice is not", RR.Add(RING) == true and RR.Add(BLADE) == false)
check("loot: another raider reserves the same blade", RT.Add(BLADE) == true)
Run(20)
local w = SO.Wanters(BLADE)
check("loot: the officer sees both reservers of the blade, to roll", #w == 2 and w[1].tie and w[2].tie and w[1].prio == "SR" and w[1].sr)
check("loot: the only reserver of the ring gets it without a roll", #SO.Wanters(RING) == 1 and SO.Wanters(RING)[1].winner and SO.Wanters(RING)[1].name == "Rut Berg")
check("loot: raiders see each other's reserves", RT.All()["Rut Berg"] ~= nil and #RT.All()["Rut Berg"] == 2 and RR.All()["Tove Dal"] ~= nil)
check("loot: a member who does not raid holds no reserve", Count(Me.ns.G().reserves) == 0 and Count(Me.ns.G().maybe and Me.ns.G().maybe.D) == 0)

-- My reserves page
Ra.ns.UI.Open("reserve") Run(1)
local page = Ra.ns.reservePage
check("loot: My reserves lists one's own, and says who else reserved them", #page.mine.list == 2 and page.mine.list[1].state == "1 other reserved it", page.mine.list[1] and page.mine.list[1].state)
check("loot: and the guild's reserves, the most wanted first", #page.all.list == 2 and page.all.list[1].id == BLADE and page.all.list[1].who:find("Rut Berg", 1, true) ~= nil and page.all.list[1].who:find("Tove Dal", 1, true) ~= nil)
check("loot: the foot says how many and that they are open", Ra.ns.reserveFoot.text:find("2 of 2 reserves", 1, true) ~= nil, Ra.ns.reserveFoot.text)

-- Forged reserves and points
Me.ns.Comm.Send({ k = "X", c = "D", r = { { id = "Rut Berg", t = Me.env.GetServerTime() + 5, i = { AXE } } } }) Run(10)
check("loot: a reserve another sends in a raider's name counts for nothing", #SO.Wanters(AXE) == 0 and #SO.Wanters(BLADE) == 2)
Ra.ns.Comm.Send({ k = "X", c = "F", r = { { id = "Rut Berg/" .. BLADE, t = Ra.env.GetServerTime(), by = "Rut Berg", n = "Rut Berg", i = BLADE, p = 90 } } }) Run(10)
Ra.ns.Comm.Send({ k = "X", c = "F", r = { { id = "Rut Berg/" .. BLADE, t = Ra.env.GetServerTime() + 1, by = "Oda Lund", n = "Rut Berg", i = BLADE, p = 90 } } }) Run(10)
check("loot: a raider cannot give himself SR+ points, in his own name or an officer's", (Of.ns.G().plus or {})["Rut Berg/" .. BLADE] == nil
	and (Gm.ns.G().plus or {})["Rut Berg/" .. BLADE] == nil)

-- SR+
Of.ns.UI.Open("officerset") Run(1)
Click(soft.plus.step.next) Click(soft.plus.step.next) Run(10)
check("loot: the officer turns SR+ on at +10, capped at +50", select(2, SR.SoftRules()) == 10 and select(3, SR.SoftRules()) == 50 and soft.plus.step.text.text == "+10", soft.plus.step.text.text)
check("loot: the rules tell of SR+", table.concat(SR.Rules(), " "):find("you gain +10 on it", 1, true) ~= nil)
-- Points go only to reservers truly in the raid: out of a group nobody gains any
local function Raid(c, first, surname, names)
	c.env.GetNumGroupMembers = function() return #names end
	c.env.IsInRaid = function() return #names > 0 end
	c.env.UnitName = function(u)
		if u == "player" then return first, surname end
		local i = tonumber(u:match("^raid(%d+)$"))
		if i and names[i] then return names[i]:match("^(%S+) (%S+)$") end
	end
	c.ns.groupDirty = true
end
do
	local before = SO.Wanters(BLADE)
	local given, award = SO.Award(BLADE, "Tove Dal", 0)
	RO.Awarded(BLADE, "Tove Dal", award, before) Run(15)
	check("loot: an award made out of a group gives no SR+ points", given and RO.Points("Rut Berg", BLADE) == 0 and (Of.ns.G().plus or {})["Rut Berg/" .. BLADE] == nil)
	SO.Undo(award) Run(15)
end
Raid(Of, "Oda", "Lund", { "Oda Lund", "Rut Berg", "Tove Dal" })
local before = SO.Wanters(BLADE)
local given, award = SO.Award(BLADE, "Tove Dal", 0)
RO.Awarded(BLADE, "Tove Dal", award, before) Run(15)
check("loot: the blade goes to Tove: Rut, who reserved it and was there, gains +10 on it", given and RO.Points("Rut Berg", BLADE) == 10 and RR.Points("Rut Berg", BLADE) == 10
	and Gm.ns.Reserve.Points("Rut Berg", BLADE) == 10, RO.Points("Rut Berg", BLADE))
check("loot: Tove's reserve is used up, so Rut alone is left for the next blade, with his points", RT.Of("Tove Dal")[1].used and #SO.Wanters(BLADE) == 1
	and SO.Wanters(BLADE)[1].name == "Rut Berg" and SO.Wanters(BLADE)[1].prio == "+10" and SO.Wanters(BLADE)[1].winner)
check("loot: the points stay with the item for no member's addon but the raiders'", Count(Me.ns.G().plus) == 0)
SO.Undo(award) Run(15)
check("loot: undoing the award takes the points back and Tove's reserve counts again", RO.Points("Rut Berg", BLADE) == 0 and RR.Points("Rut Berg", BLADE) == 0 and #SO.Wanters(BLADE) == 2)
check("loot: an officer sets points by hand on the Soft reserves page", (function()
	Of.ns.UI.Open("reserves") Run(1)
	local rows = Of.ns.reserveRows
	local row
	for _, d in ipairs(rows.list.list) do
		if d.owner == "Rut Berg" and d.id == BLADE then row = d end
	end
	if not row then return false end
	rows.step(row, 1) Run(10)
	return RO.Points("Rut Berg", BLADE) == 10 and RR.Points("Rut Berg", BLADE) == 10
end)())
check("loot: a member cannot set points", RR.SetPoints("Rut Berg", BLADE, 40) == false and RO.Points("Rut Berg", BLADE) == 10)

-- Rolls with points, on the Raid drops board
do
	local names = { "Oda Lund", "Rut Berg", "Tove Dal" }
	Of.env.GetNumGroupMembers = function() return 3 end
	Of.env.IsInRaid = function() return true end
	Of.env.UnitName = function(u)
		if u == "player" then return "Oda", "Lund" end
		local i = tonumber(u:match("^raid(%d+)$"))
		if i and names[i] then return names[i]:match("^(%S+) (%S+)$") end
	end
	Of.ns.groupDirty = true
	Of.ns.AddDrop(BLADE, true) Run(2)
	Of.ns.UI.Open("raid") Run(1)
	local board = Of.ns.raidBoard
	board.pick(BLADE)
	board.announce() Run(1)
	local said = Of.said and Of.said[1] or ""
	check("loot: the call says it is a reserve and who has points", said:find("reserved, /roll 100 within 30 seconds: Rut Berg (+10), Tove Dal", 1, true) ~= nil, said)
	Event(Of, "CHAT_MSG_SYSTEM", "Tove Dal rolls 55 (1-100)")
	Event(Of, "CHAT_MSG_SYSTEM", "Rut Berg rolls 50 (1-100)")
	Of.ns.UI.Refresh() Run(1)
	local rows = {}
	for _, d in ipairs(board.people.list) do rows[d.name] = d end
	check("loot: Rut's 50 with +10 beats Tove's 55", rows["Rut Berg"] and rows["Rut Berg"].why == "Rolled 50 +10 = 60: wins" and rows["Tove Dal"].why == "Rolled 55",
		rows["Rut Berg"] and rows["Rut Berg"].why)
	board.announce() Run(1)
	said = Of.said and Of.said[1] or ""
	check("loot: and the winner is announced with the sum", said:find("goes to Rut Berg (rolled 50 +10 = 60)", 1, true) ~= nil, said)
	-- Given from the board: the award keeps no wishlist number, though the column says +10
	local row
	for _, d in ipairs(board.people.list) do if d.name == "Rut Berg" then row = d end end
	board.give(row) Run(10)
	local a
	for _, rec in pairs(Of.ns.G().awards) do if rec.to == "Rut Berg" and rec.item == BLADE and not rec.x then a = rec end end
	check("loot: an award from the board under soft reserve carries no wishlist number", a ~= nil and SO.AwardNumber(a) == nil, a and SO.AwardNumber(a))
	check("loot: and Tove, who lost, gains +10 on the blade", RO.Points("Tove Dal", BLADE) == 10, RO.Points("Tove Dal", BLADE))
	SO.Undo(a.id) Run(10)
	check("loot: undone, Tove's points go back", RO.Points("Tove Dal", BLADE) == 0)
	Of.ns.rolls.sessions[BLADE] = nil

	-- Another officer's addon takes the call with the points from raid chat
	Gm.env.GetNumGroupMembers, Gm.env.IsInRaid = Of.env.GetNumGroupMembers, Of.env.IsInRaid
	Gm.env.UnitName = function(u)
		if u == "player" then return "Gro", "Holm" end
		return Of.env.UnitName(u)
	end
	Gm.ns.groupDirty = true
	Event(Gm, "CHAT_MSG_RAID", "|cffa335ee|Hitem:" .. BLADE .. "::::::::60:::::|h[Deathbringer]|h|r reserved, /roll 100 within 30 seconds: Rut Berg (+10), Tove Dal", "Oda Lund-77")
	local s = Gm.ns.rolls.sessions[BLADE]
	check("loot: another officer's addon reads the names without the points", s ~= nil and s.rounds[1].called["Rut Berg"] and s.rounds[1].called["Tove Dal"])

	-- Nobody here reserved the axe: an open roll for the whole raid
	Of.ns.AddDrop(AXE, true) Run(2)
	board.pick(AXE)
	Of.ns.UI.Refresh() Run(1)
	check("loot: a drop nobody reserved says it is an open roll", board.line():find("Nobody reserved this: open roll", 1, true) ~= nil, board.line())
	board.announce() Run(1)
	said = Of.said and Of.said[1] or ""
	local called = Of.ns.rolls.sessions[AXE] and Of.ns.rolls.sessions[AXE].rounds[1].called or {}
	check("loot: the open roll calls everyone in the raid", said:find("is an open roll: /roll 100", 1, true) ~= nil and called["Rut Berg"] and called["Tove Dal"] and called["Oda Lund"], said)
	Event(Gm, "CHAT_MSG_RAID", "|cffa335ee|Hitem:" .. AXE .. "::::::::60:::::|h[Vis'kag]|h|r is an open roll: /roll 100 within 30 seconds if you need it for your main spec.", "Oda Lund-77")
	local gs = Gm.ns.rolls.sessions[AXE]
	check("loot: and another officer's addon calls the same raid", gs ~= nil and gs.rounds[1].called["Rut Berg"] and gs.rounds[1].called["Gro Holm"] and gs.open == "ms")
	Of.ns.UI.Refresh() Run(1)
	check("loot: while an open roll runs there is nobody to remind, and nobody is listed who has not rolled", board.button.text.text == "Rolls open" and #board.people.list == 0, board.button.text.text)
	Run(40) Of.ns.UI.Refresh() Run(1)
	check("loot: nobody needed it for main spec: the button calls off spec", board.button.text.text == "Call an off spec roll", board.button.text.text)
	board.announce() Run(1)
	said = Of.said and Of.said[1] or ""
	check("loot: the off spec call goes to the raid", said:find("is an open roll for off spec: /roll 100", 1, true) ~= nil and Of.ns.rolls.sessions[AXE].open == "os", said)
	Event(Of, "CHAT_MSG_SYSTEM", "Tove Dal rolls 12 (1-100)")
	Of.ns.UI.Refresh() Run(1)
	check("loot: and the one who rolled shows, alone", #board.people.list == 1 and board.people.list[1].name == "Tove Dal")
	Of.env.GetNumGroupMembers, Of.env.IsInRaid = function() return 0 end, function() return false end
	Gm.env.GetNumGroupMembers, Gm.env.IsInRaid = Of.env.GetNumGroupMembers, Of.env.IsInRaid
	Of.ns.groupDirty, Gm.ns.groupDirty = true, true
end

-- The lock
SO.SetLock(true) Run(15)
local locked, lockWhy = RR.Add(AXE)
check("loot: once locked a raider cannot change his reserves", locked == false and lockWhy == "Reserves are locked by an officer." and SR.Locked(), lockWhy)
Of.ns.UI.Open("reserves") Run(1)
check("loot: the lock line says reserves", Of.ns.reserveRows.lock.lock.button.text.text == "Unlock reserves", Of.ns.reserveRows.lock.lock.button.text.text)
-- A guildmate passes on a made-up newer copy: Rut's own addon answers with his own, stamped anew
local stampBefore = Ra.ns.G().reserves["Rut Berg"].t
To.ns.Comm.Send({ k = "X", c = "D", r = { { id = "Rut Berg", t = To.env.GetServerTime() + 30, i = { AXE } } } }) Run(20)
w = SO.Wanters(RING)
check("loot: a made-up copy after the lock does not take away a raider's reserves, though his own addon stamped them anew",
	Ra.ns.G().reserves["Rut Berg"].t > stampBefore and #w == 1 and w[1].name == "Rut Berg" and #SO.Wanters(AXE) == 0, #w)
-- A changed addon writes a new reserve after the lock and stamps it as made an hour before
Ra.ns.Share.Put("D", "Rut Berg", { i = { AXE }, s = { Ra.env.GetServerTime() - 3600 } }) Run(10)
check("loot: a reserve changed after the lock by a changed addon does not count", #SO.Wanters(AXE) == 0 and RO.Of("Rut Berg")[1].after == true)
SO.SetLock(false) Run(15)
check("loot: unlocked, it counts", #SO.Wanters(AXE) == 1)
RR.Remove(AXE) RR.Add(BLADE) Run(10)

-- This computer's saved copy of one's own reserves is older than one an officer holds: it takes that one
do
	local rec = Gm.ns.G().reserves["Rut Berg"]
	Ra.ns.G().reserves["Rut Berg"] = { id = "Rut Berg", t = rec.t - 100, i = { AXE }, s = { rec.t - 200 } }
	Gm.ns.Comm.Send({ k = "X", c = "D", r = { { id = "Rut Berg", t = rec.t, i = rec.i, s = rec.s, v = true } } }) Run(10)
	local mine = Ra.ns.G().reserves["Rut Berg"]
	check("loot: a newer copy of one's own reserves that counts replaces an older saved one", mine.t == rec.t and mine.i[1] == rec.i[1] and mine.i[1] ~= AXE)
end

-- How loot works follows the system
local function Rules(c)
	c.ns.UI.Open("lootrules") Run(1)
	return c.ns.lootRules
end
local p = Rules(Ra)
check("loot: How loot works tells soft reserve, with the guild's numbers", p.rules:GetText():find("reserves up to 2 items", 1, true) ~= nil
	and p.drops:GetText():find("Aldra gets it without a roll", 1, true) ~= nil and p.drops:GetText():find("each gain +10", 1, true) ~= nil
	and p.lists[1].body:GetText():find("SR", 1, true) ~= nil)

-- Open roll and loot council
pick.choose("roll") Run(15)
check("loot: under an open roll nobody has a claim and nobody keeps a list", SO.System() == "roll" and #SO.Wanters(BLADE) == 0 and not SR.UsesWishlists())
p = Rules(Ra)
check("loot: How loot works tells the open roll, without the lists", p.rules:GetText():find("no wishlists or reserves", 1, true) ~= nil and not p.lists[1].card:IsShown())
Ra.ns.UI.Open("reserve") Run(1)
check("loot: neither My wishlist nor My reserves is open under an open roll", Ra.ns.db.ui.page ~= "reserve" and Ra.ns.db.ui.page ~= "wish", Ra.ns.db.ui.page)

pick.choose("council") Run(15)
SR.Add(AXE) Run(10)
SO.SetLock(true) Run(30)
w = SO.Wanters(AXE)
check("loot: under the loot council the officers see the wishlists, with no winner", SO.System() == "council" and #w == 1 and w[1].name == "Rut Berg" and not w[1].winner and not w[1].tie)
SO.SetLock(false) Run(15)
p = Rules(Ra)
check("loot: How loot works tells the council", p.rules:GetText():find("The officers decide", 1, true) ~= nil and p.lists[1].card:IsShown())
Ra.ns.UI.Open("wish") Run(1)
check("loot: My wishlist is back under the loot council", Ra.ns.db.ui.page == "wish", Ra.ns.db.ui.page)

-- A value this version does not know
SO.SetOpt("ls", "dkp") Run(15)
check("loot: a system this version does not know reads as wishlists, and is kept to pass on", SR.System() == "wish" and SR.Opt("ls") == "dkp")
pick.choose("wish") Run(15)
check("loot: back to wishlists, the option goes", SR.Opt("ls") == "wish" and SR.System() == "wish")

-- Four Hyjal fights are named otherwise than their boss: their drops still go under the guide's boss
do
	local Guide = Of.ns.Guide
	check("guide: the game's encounter ids and fight names lead to the guide's bosses", Guide.BossName(3341, "Priestess of the Eclipse") == "Anara Chillwind"
		and Guide.BossName(nil, "Bandalar, Summit Guardian") == "Bandalar" and Guide.BossName(3491, "Chillhowl") == "Chillhowl"
		and Guide.BossName(nil, "Somebody Else") == "Somebody Else" and Guide.BossName(9999, "Ravus and Darlissa") == "Ravus and Darlissa"
		and Guide.BossName(3488, "Umbrinoth") == "Umbrinoth")
	local DROP = 300777
	Of.env.GetInstanceInfo = function() return "Hyjal Summit" end
	Event(Of, "ENCOUNTER_END", 3341, "Priestess of the Eclipse", 0, 20, 1) Run(1)
	Of.ns.AddDrop(DROP, nil) Run(2)
	local entry = Of.ns.G().catalog[DROP]
	check("guide: a drop after Priestess of the Eclipse is Anara Chillwind's", entry ~= nil and entry.s == "Hyjal Summit, Anara Chillwind", entry and entry.s)
	Of.env.GetInstanceInfo = function() return "Barrow Deeps" end
end

-- Drops filed under the raid the guide puts their boss in, whatever the client's language or the raid
-- the last kill was in
do
	local Fix = Of.ns.FixSource
	check("drops: a boss named under another raid goes under its own", Fix("Hyjal Summit, Chillhowl") == "Barrow Deeps, Chillhowl"
		and Fix("Onyxias Hort, Onyxia") == "Onyxia's Lair, Onyxia" and Fix("Tier 1 token, Onyxia") == "Tier 1 token, Onyxia"
		and Fix("Hyjal Summit, trash") == "Hyjal Summit, trash" and Fix("Hyjal Summit") == "Hyjal Summit" and Fix("Somewhere, Nobody") == "Somewhere, Nobody")
	-- A German client in Onyxia's Lair: the game names the place in German, its id is the same
	Of.env.GetInstanceInfo = function() return "Onyxias Hort", "raid", 9, "", 40, 0, false, 249 end
	Event(Of, "ENCOUNTER_END", 1084, "Onyxia", 9, 40, 1) Run(1)
	Of.ns.AddDrop(300888) Run(2)
	check("drops: a drop in Onyxias Hort is Onyxia's Lair's", Of.ns.G().catalog[300888].s == "Onyxia's Lair, Onyxia", Of.ns.G().catalog[300888].s)
	-- Chillhowl dies, and minutes later the raid is in Hyjal Summit
	Of.env.GetInstanceInfo = function() return "Barrow Deeps", "raid", 1, "", 10, 0, false, 3052 end
	Event(Of, "ENCOUNTER_END", 3491, "Chillhowl", 1, 10, 1) Run(1)
	Of.env.GetInstanceInfo = function() return "Hyjal Summit", "raid", 1, "", 20, 0, false, 2981 end
	Of.ns.AddDrop(300889) Run(2)
	check("drops: a kill in another raid names no boss for a drop", Of.ns.G().catalog[300889].s == "Hyjal Summit", Of.ns.G().catalog[300889].s)
	-- Learned wrong by an older version: mended at login, its stamp kept
	Of.ns.G().catalog[300890] = { t = 5, s = "Hyjal Summit, Chillhowl" }
	Of.ns.Fire("READY")
	check("drops: one learned wrong before is mended at login, its stamp kept", Of.ns.G().catalog[300890].s == "Barrow Deeps, Chillhowl" and Of.ns.G().catalog[300890].t == 5)
	Of.env.GetInstanceInfo = function() return "Barrow Deeps" end
end

-- Loot the game hands out in a guild raid goes in the history, whoever gave it
do
	local LINK = "|cnIQ4:|Hitem:17075::::::::60:::::|h[Vis'kag the Bloodletter]|h|r"
	local GREEN = "|cnIQ2:|Hitem:2589::::::::60:::::|h[Linen Cloth]|h|r"
	for _, c in ipairs({ Ra, To }) do
		c.env.LOOT_ITEM, c.env.LOOT_ITEM_SELF = "%s receives loot: %s.", "You receive loot: %s."
		c.env.LOOT_ITEM_MULTIPLE, c.env.LOOT_ITEM_SELF_MULTIPLE = "%s receives loot: %sx%d.", "You receive loot: %sx%d."
		c.inRaid = true
		c.ns.Logs.GuildRaid = function() return true end
	end
	-- Two raiders see the same line: one record
	Event(Ra, "CHAT_MSG_LOOT", "Tove Dal receives loot: " .. LINK .. ".")
	Event(To, "CHAT_MSG_LOOT", "You receive loot: " .. LINK .. ".")
	Event(Ra, "CHAT_MSG_LOOT", "Tove Dal receives loot: " .. GREEN .. ".")
	Run(20)
	local list = Of.ns.RaidLoot.List()
	check("raid loot: an epic looted in a guild raid reaches the officers once, with who got it", #list == 1 and list[1].to == "Tove Dal" and list[1].item == 17075, #list)
	check("raid loot: and every raider", #Gm.ns.RaidLoot.List() == 1 and #Ra.ns.RaidLoot.List() == 1)
	check("raid loot: a member who does not raid holds none", Count(Me.ns.G().raidLoot) == 0)
	Of.ns.UI.Open("history") Run(1)
	local row
	for _, d in ipairs(Of.ns.lootHistory().list) do if d.raid and d.to == "Tove Dal" then row = d end end
	check("raid loot: the loot history lists it, with no Undo", row ~= nil and row.tip == 17075)
	-- Outside a guild raid nothing is written
	Ra.ns.Logs.GuildRaid = function() return false end
	Event(Ra, "CHAT_MSG_LOOT", "Mats Ek receives loot: " .. LINK .. ".") Run(10)
	check("raid loot: outside a guild raid nothing is written", #Of.ns.RaidLoot.List() == 1)
	for _, c in ipairs({ Ra, To }) do c.inRaid = false end
end

-- A boss's full health is the newest kill's: hotfixes change it, and kills arrive in no set order
do
	local Logs, g = Of.ns.Logs, Of.ns.G()
	local function Kill(at, damage) return { e = 4999, n = "Test Boss", k = 1, a = at, en = "Test Boss:" .. Logs.B36(damage) } end
	Logs.Learn(g, Kill(2000, 900)) Logs.Learn(g, Kill(1000, 1200))
	check("logs: an older kill read later does not bring back the health the boss had before a hotfix", Logs.BossHealth(4999) == 900, Logs.BossHealth(4999))
	Logs.Learn(g, Kill(3000, 800))
	check("logs: a newer kill does", Logs.BossHealth(4999) == 800, Logs.BossHealth(4999))
	g.logMax[4999], g.logMaxAt[4999] = nil, nil
end

-- Who changed the raid teams: each addon keeps the changes it saw, with the officer who made them
do
	local SG, SOf = Gm.ns.Store, Of.ns.Store
	if #SG.Teams() == 0 then SG.TeamAdd(20) Run(10) end
	SG.Teams() SOf.Teams()
	local id = SOf.TeamAdd(20) Run(10)
	local log = SG.TeamLog()
	check("teams: another officer's addon notes who added a team", log[1] and log[1].by == "Oda Lund" and log[1].w:find("^added ") ~= nil, log[1] and log[1].w)
	SOf.TeamName(id, "Alt run") Run(10)
	check("teams: and who renamed it", SG.TeamLog()[1].w:find("renamed .* to Alt run") ~= nil, SG.TeamLog()[1].w)
	SOf.TeamMain(id) Run(10)
	check("teams: and who made it the main team", SG.TeamLog()[1].w == "made Alt run the main team", SG.TeamLog()[1].w)
	local first = SOf.Teams()[1].id ~= id and SOf.Teams()[1].id or SOf.Teams()[2].id
	SOf.TeamMain(first) Run(5)
	SOf.TeamRemove(id) Run(10)
	check("teams: and who removed it", SG.TeamLog()[1].by == "Oda Lund" and SG.TeamLog()[1].w:find("removed Alt run", 1, true) ~= nil, SG.TeamLog()[1].w)
	Gm.ns.UI.Open("team") Run(1)
	check("teams: the raid team page names the last change", Gm.ns.teamChanges:IsShown() and Gm.ns.teamChanges.text.text:find("Oda Lund removed Alt run", 1, true) ~= nil, Gm.ns.teamChanges.text.text)
end

-- About you: your gear against the season's best in slot list, and your place on the team
do
	Of.ns.Store.PlayerSpec("Rut Berg", "Shadow") Run(10)
	Ra.ns.roster["Rut Berg"].classFile = "PRIEST"
	-- Wears the BiS head piece, a ring off the list, and nothing on the hands
	Ra.env.GetInventoryItemID = function(_, slot) return slot == 1 and 280924 or slot == 11 and 2246 or nil end
	Ra.ns.UI.Open("me") Run(1)
	local page = Ra.ns.aboutYou
	local rows = {}
	for _, d in ipairs(page.gear.list) do rows[d.slot] = d end
	check("about you: the list follows the spec the officers set, Shadow", page.current().key == "PRIEST_SHADOW", page.current().key)
	check("about you: a row for every slot, two each for rings and trinkets", #page.gear.list == 17 and rows["Ring 1"] and rows["Trinket 2"], #page.gear.list)
	check("about you: the best head piece worn says so", rows.Head.status == "BiS" and rows.Head.bis == "You have the best one", rows.Head.status)
	check("about you: a ring off the list is an upgrade, with the best ring and where it drops", rows["Ring 1"].status == "Upgrade" and rows["Ring 1"].want ~= nil and rows["Ring 1"].bisSub ~= "")
	check("about you: an empty slot says so", rows.Hands.status == "Empty")
	check("about you: the note names the spec and the stats", page.note:GetText():find("Shadow, Tier 1 raids", 1, true) ~= nil and page.note:GetText():find("Stats:", 1, true) ~= nil, page.note:GetText())
	page.phase.buttons.pre:Click() Run(1)
	check("about you: the pre-raid list on the second tab", page.note:GetText():find("before raiding", 1, true) ~= nil)
	page.phase.buttons.raid:Click() Run(1)
	local said = {}
	for _, l in ipairs(page.card.lines) do if not l.head then said[l[1]] = l[2] end end
	check("about you: the card tells your class, raid spec and rank, a label and a value a line", said.Class == "Priest" and said.Spec == "Shadow" and said.Rank ~= nil, said.Spec)
	-- Fun facts from two pulls the guild logged: a kill with Rut's damage and a death to Arrax's melee,
	-- then a short wipe
	local B = Ra.ns.Logs.B36
	local now = Ra.env.GetServerTime()
	local keptLogs = Ra.ns.G().logs
	Ra.ns.G().logs = {
		["fun-1"] = { id = "fun-1", by = "Tove Dal", a = now - 600, t = now - 500, e = 3489, n = "Khalith the Dreadspinner", k = 1, l = 120, m = 3052, s = 10, z = "Barrow Deeps",
			p = "Rut Berg;Tove Dal", c = "ID", v = { d = B(182340) .. "," .. B(90000), h = B(60000) .. "," .. B(5000), i = B(3) .. ",0" }, x = "1," .. B(300) .. "/0,0," .. B(4000) .. ",0," .. B(50) .. ",0,Broodweaver Arrax" },
		["fun-2"] = { id = "fun-2", by = "Tove Dal", a = now - 300, t = now - 200, e = 3489, n = "Khalith the Dreadspinner", k = 0, l = 10, m = 3052, s = 10, z = "Barrow Deeps",
			p = "Rut Berg;Tove Dal", c = "ID", v = { d = B(50000) .. "," .. B(20000) } },
	}
	local facts = table.concat(page.facts("Rut Berg"), " | ")
	check("about you: fun facts count boss pulls and wipes", facts:find("2 boss pulls with the guild, 1 of them a wipe.", 1, true) ~= nil, facts)
	check("about you: the biggest pull, and the way out", facts:find("182,340 damage on Khalith the Dreadspinner", 1, true) ~= nil and facts:find("Your most common way out: Broodweaver Arrax.", 1, true) ~= nil, facts)
	-- 182,340 in 120 seconds; the 10-second wipe is too short to count
	check("about you: a Shadow priest's best fight is told in DPS", facts:find("Your best damage on a boss: 1,520 DPS on Khalith the Dreadspinner.", 1, true) ~= nil, facts)
	check("about you: the facts taken out stay out", facts:find("raid night", 1, true) == nil and facts:find("interrupted", 1, true) == nil and facts:find("spirit healer", 1, true) == nil
		and facts:find("after midnight", 1, true) == nil and facts:find("item level", 1, true) == nil and facts:find("You have faced", 1, true) == nil, facts)
	-- A healer's is told in HPS, and nobody's without a spec from the officers
	Of.ns.Store.PlayerSpec("Rut Berg", "Holy") Run(10)
	facts = table.concat(page.facts("Rut Berg"), " | ")
	check("about you: a healer's best fight is told in HPS", facts:find("Your best healing on a boss: 500 HPS on Khalith the Dreadspinner.", 1, true) ~= nil and facts:find("DPS on", 1, true) == nil, facts)
	Of.ns.Store.PlayerSpec("Rut Berg", "Shadow") Run(10)
	-- Who you group with: minutes in a party with each guildmate
	local G = Ra.ns.G()
	G.mates = { ["Rut Berg"] = { ["Tove Dal"] = 90, ["Mats Ek"] = 45, ["Oda Lund"] = 45, ["Gro Holm"] = 40 } }
	check("about you: the three you group with most, when they stand out", facts and Ra.ns.Groups.Mates("Rut Berg")[3] == "Oda Lund"
		and table.concat(page.facts("Rut Berg"), " | "):find("You group with Tove Dal, Mats Ek and Oda Lund more than anyone else in the guild.", 1, true) ~= nil, table.concat(Ra.ns.Groups.Mates("Rut Berg"), ","))
	G.mates["Rut Berg"]["Gro Holm"] = 45
	check("about you: only those ahead of the rest", table.concat(Ra.ns.Groups.Mates("Rut Berg"), ",") == "Tove Dal", table.concat(Ra.ns.Groups.Mates("Rut Berg"), ","))
	G.mates["Rut Berg"] = { ["Tove Dal"] = 45, ["Mats Ek"] = 45, ["Oda Lund"] = 45, ["Gro Holm"] = 45 }
	check("about you: nobody when four are tied", Ra.ns.Groups.Mates("Rut Berg")[1] == nil and table.concat(page.facts("Rut Berg"), " | "):find("You group with", 1, true) == nil)
	G.mates["Rut Berg"] = { ["Tove Dal"] = 20 }
	check("about you: nor after a few minutes together", Ra.ns.Groups.Mates("Rut Berg")[1] == nil)
	-- The minutes come from time in a party, never a raid
	G.mates = nil
	local saved = { Ra.env.IsInGroup, Ra.env.IsInRaid, Ra.env.GetNumGroupMembers, Ra.env.UnitName }
	Ra.env.IsInGroup, Ra.env.IsInRaid, Ra.env.GetNumGroupMembers = function() return true end, function() return false end, function() return 2 end
	Ra.env.UnitName = function(unit) if unit == "party1" then return "Tove", "Dal" end return saved[4](unit) end
	Ra.ns.groupDirty = true
	Run(130)
	check("about you: a party with a guildmate counts their minutes", G.mates and G.mates["Rut Berg"] and (G.mates["Rut Berg"]["Tove Dal"] or 0) >= 2, G.mates and G.mates["Rut Berg"] and G.mates["Rut Berg"]["Tove Dal"])
	local before = G.mates["Rut Berg"]["Tove Dal"]
	Ra.env.IsInRaid = function() return true end
	Run(130)
	check("about you: a raid does not", G.mates["Rut Berg"]["Tove Dal"] == before)
	-- A full list still takes in someone new, and drops those who left the guild
	Ra.env.IsInRaid = function() return false end
	G.mates["Rut Berg"] = { ["Gone Away"] = 500 }
	for i = 1, 100 do
		Ra.ns.roster["Mate " .. i] = { name = "Mate " .. i }
		G.mates["Rut Berg"]["Mate " .. i] = 50
	end
	Run(70)
	local kept = 0
	for _ in pairs(G.mates["Rut Berg"]) do kept = kept + 1 end
	check("about you: a full list keeps someone new", G.mates["Rut Berg"]["Tove Dal"] == 1 and kept == 100, kept)
	check("about you: and drops those who left the guild", G.mates["Rut Berg"]["Gone Away"] == nil)
	for i = 1, 100 do Ra.ns.roster["Mate " .. i] = nil end
	Ra.env.IsInGroup, Ra.env.IsInRaid, Ra.env.GetNumGroupMembers, Ra.env.UnitName = saved[1], saved[2], saved[3], saved[4]
	Ra.ns.groupDirty = true
	G.mates = nil
	Ra.ns.UI.Refresh() Run(1)
	local heads = {}
	for _, l in ipairs(page.card.lines) do if l.head then heads[#heads + 1] = l.head end end
	check("about you: under their own heading on the card", table.concat(heads, ",") == "Character,Raid,Fun facts", table.concat(heads, ","))
	Ra.ns.G().logs = keptLogs
	Ra.env.GetInventoryItemID = nil
end

check("loot: no lua errors", not ERRORS)
if not FROM_RUN then
	print("lootsystems fails", FAILS or 0)
	os.exit((FAILS or 0) == 0 and not ERRORS and 0 or 1)
end
print("lootsystems fails", FAILS or 0)
