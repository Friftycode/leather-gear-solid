-- The officers' log of who joined and left the guild. Run alone (lua test/roster.lua) or from test/run.lua.
ROOT = ROOT or (arg and arg[0] and arg[0]:match("^(.*)test/[^/]+$")) or "./"
dofile(ROOT .. "test/mock.lua")
math.randomseed(SEED or 7)

local function check(what, ok, got)
	print((ok and "PASS  " or "FAIL  ") .. what .. ((not ok and got ~= nil) and ("   [" .. tostring(got) .. "]") or ""))
	if not ok then FAILS = (FAILS or 0) + 1 end
end

clients, timers = {}, {}
local GUILD = "Roster Guild"
local roster = {
	{ "Olga Strand", 1, "Warrior" }, { "Gus Holm", 0, "Paladin" }, { "Mia Berg", 3, "Priest" }, { "Tor Vik", 3, "Mage" },
	{ "Ulla Ek", 3, "Rogue" }, { "Pia Dal", 3, "Druid" }, { "Ivar Lo", 3, "Hunter" },
}
-- The game's ids stay with the character, whatever their place in the list or their name
local function Ids(c)
	local plain = c.env.GetGuildRosterInfo
	c.env.GetGuildRosterInfo = function(i)
		local r = { plain(i) }
		r[17] = roster[i].guid or ("Player-77-" .. roster[i][1]:gsub(" ", ""))
		return unpack(r, 1, 17)
	end
	return c
end
local function boot(c)
	Ids(c)
	Event(c, "ADDON_LOADED", "LeatherGearSolid")
	Event(c, "PLAYER_LOGIN")
	Event(c, "PLAYER_ENTERING_WORLD")
	Event(c, "GUILD_ROSTER_UPDATE")
	return c
end
local function quit(c)
	c.gone = true
	for i, other in ipairs(clients) do if other == c then table.remove(clients, i) break end end
end
local function Drop(name)
	for i, r in ipairs(roster) do
		if r[1] == name then return table.remove(roster, i) end
	end
end
local function List(c) return c.ns.Roster.List() end
local function Entry(c, name, kind)
	for _, e in ipairs(List(c)) do
		if e.n == name and (not kind or e.k == kind) then return e end
	end
end
local function Count(c, name)
	local n = 0
	for _, e in ipairs(List(c)) do if e.n == name then n = n + 1 end end
	return n
end
-- Two full readings of the member list a while apart, as the game gives them
local function Read(c)
	Event(c, "GUILD_ROSTER_UPDATE") Run(12)
	Event(c, "GUILD_ROSTER_UPDATE") Run(12)
end

local O = boot(NewClient("Olga", "Strand", GUILD, 1, roster))
local M = boot(NewClient("Ulla", "Ek", GUILD, 3, roster))
Run(40)
local SO = O.ns.Store
check("roster log: an officer starts with an empty log", #List(O) == 0)

-- Mia and Pia get places in a team: Mia heals in its second group
local id = SO.TeamAdd(10)
SO.RaidRole(7, "Healer")
local team = SO.Team(id)
SO.TeamPut("Mia Berg", team.id, 7)
SO.TeamPut("Pia Dal", team.id, 3)
Run(5)
local miaRole, piaRole = SO.Team(team.id).rows[7].r, SO.Team(team.id).rows[3].r
check("roster log: the test team holds its two players", SO.Team(team.id).rows[7].p == "Mia Berg" and SO.Team(team.id).rows[3].p == "Pia Dal" and miaRole ~= nil)

-- Mia leaves while the officer is online: the game says so in chat, then the member list shows it
Drop("Mia Berg")
Event(O, "CHAT_MSG_SYSTEM", "Mia Berg has left the guild.")
Event(M, "CHAT_MSG_SYSTEM", "Mia Berg has left the guild.")
local e = Entry(O, "Mia Berg", "left")
check("roster log: a leaver is noted at once, with the time it happened", e ~= nil and not e.from and not e.about and math.abs(e.t - O.ns.Now()) <= 1)
check("roster log: with the team, group and role she left from", e and e.at and e.at[1].tm == team.name and e.at[1].gp == 2 and e.at[1].ro == miaRole, e and e.at and e.at[1] and (tostring(e.at[1].tm) .. "/" .. tostring(e.at[1].gp) .. "/" .. tostring(e.at[1].ro)))
check("roster log: her rank and class are noted", e and e.c == "PRIEST" and e.rk == "Rank3")
Read(O) Read(O)
check("roster log: the member list showing it later is the same change, not a second one", Count(O, "Mia Berg") == 1)
check("roster log: the officer's addon took her out of the team, and the log keeps her place", SO.Team(team.id).rows[7].p == nil and Entry(O, "Mia Berg").at[1].gp == 2)
check("roster log: a member's addon keeps no such log", #List(M) == 0)

-- Tor is removed by an officer; Nils joins. The officer has watched the teams long enough by then to say
-- Tor had no place.
Run(120)
Drop("Tor Vik")
Event(O, "CHAT_MSG_SYSTEM", "Tor Vik has been kicked out of the guild by Olga Strand.")
roster[#roster + 1] = { "Nils Ahl", 4, "Hunter" }
Event(O, "CHAT_MSG_SYSTEM", "Nils Ahl has joined the guild.")
Read(O)
local kick, join = Entry(O, "Tor Vik"), Entry(O, "Nils Ahl")
check("roster log: a removal names who removed them", kick and kick.k == "kick" and kick.by == "Olga Strand")
check("roster log: one without a raid team place says so", kick and not kick.at and kick.none == true)
check("roster log: a newcomer is noted once, as joined", join and join.k == "join" and Count(O, "Nils Ahl") == 1)
check("roster log: a line in another form is not taken for a join or a leave", O.ns.Roster.Read("Nils Ahl has come online.") == nil and O.ns.Roster.Read("Nils Ahl rolls 5 (1-100)") == nil)
local kind, who, by = O.ns.Roster.Read("|Hplayer:Kari Moe-77|h[Kari Moe]|h has joined the guild.")
check("roster log: a name in a link is read without it", kind == "join" and who == "Kari Moe" and by == nil)
local pattern, order = O.ns.Roster.Pattern("%2$s hat %1$s aus der Gilde geworfen.")
local a, b = ("Olga Strand hat Tor Vik aus der Gilde geworfen."):match(pattern)
check("roster log: a line with its names the other way round is read by their numbers", order[1] == 2 and order[2] == 1 and a == "Olga Strand" and b == "Tor Vik")

-- Nils changes his name: the same character, not a leave and a join
for _, r in ipairs(roster) do
	if r[1] == "Nils Ahl" then r.guid, r[1] = "Player-77-NilsAhl", "Nils Ahlberg" end
end
Read(O)
local renamed = Entry(O, "Nils Ahlberg")
check("roster log: a new name on the same character is a rename", renamed and renamed.k == "rename" and renamed.was == "Nils Ahl" and not Entry(O, "Nils Ahl", "left"))
local news = O.ns.G().news[1]
check("roster log: the guild news says so too", news and news.k == "rename" and news.n == "Nils Ahlberg" and news.d == "Nils Ahl")

-- A second officer hears what the first noted
local Gus = boot(NewClient("Gus", "Holm", GUILD, 0, roster))
Run(120)
local heard = Entry(Gus, "Mia Berg", "left")
check("roster log: an officer who logs in later is told what the others noted, places included", heard ~= nil and heard.at and heard.at[1].tm == team.name and Entry(Gus, "Tor Vik", "kick") ~= nil, #List(Gus))
-- A member's addon cannot add to it
M.ns.Comm.Send({ k = "RL", e = { { "left", "Ivar Lo", O.ns.Now(), nil, nil, nil, nil, "HUNTER" } } }, 2, "WHISPER", "Olga Strand-77")
Run(10)
check("roster log: what a member's addon says is not taken", Entry(O, "Ivar Lo") == nil)

-- The officer logs off; Pia leaves while nobody is online to see it
Run(60)
local odb = O.env.LeatherGearSolidDB
quit(O)
quit(Gus)
Drop("Pia Dal")
Run(1800)
local O2 = NewClient("Olga", "Strand", GUILD, 1, roster, odb)
-- The game's guild log: Kai joined and left in between, and Pia's leave to the hour
local events = {
	{ "invite", "Gus Holm", "Kai Rud", "", 0, 0, 0, 3 },
	{ "join", "Kai Rud", nil, "", 0, 0, 0, 3 },
	{ "quit", "Kai Rud", nil, "", 0, 0, 0, 1 },
	{ "quit", "Pia Dal", nil, "", 0, 0, 0, 0 },
}
O2.env.QueryGuildEventLog = function()
	O2.logAsked = (O2.logAsked or 0) + 1
	timers[#timers + 1] = { at = clock + 0.5, c = O2, f = function() Event(O2, "GUILD_EVENT_LOG_UPDATE") end }
end
O2.env.GetNumGuildEvents = function() return #events end
O2.env.GetGuildEventInfo = function(i) return unpack(events[i], 1, 8) end
boot(O2)
Run(5)
local pia = Entry(O2, "Pia Dal", "left")
check("roster log: a leave while logged off is noted at the next login, between the last reading and now", pia ~= nil and pia.from ~= nil and pia.from < pia.t)
check("roster log: with the place she had", pia and pia.at and pia.at[1].tm == team.name and pia.at[1].gp == 1 and pia.at[1].ro == piaRole)
Run(40)
check("roster log: the game's guild log is read after logging in", (O2.logAsked or 0) >= 1)
pia = Entry(O2, "Pia Dal", "left")
check("roster log: and tells the hour she left", pia and pia.about == true and pia.from == nil and Count(O2, "Pia Dal") == 1)
local kaiIn, kaiOut = Entry(O2, "Kai Rud", "join"), Entry(O2, "Kai Rud", "left")
check("roster log: someone who joined and left while nobody looked is noted from the game's log", kaiIn and kaiOut and kaiIn.about and kaiOut.about and kaiIn.t < kaiOut.t)
check("roster log: with who invited them", kaiIn and kaiIn.by == "Gus Holm")
check("roster log: the newest first", List(O2)[1] ~= nil and List(O2)[1].t >= List(O2)[#List(O2)].t)

-- The officers' page
O2.ns.UI.Open("joinsleaves") Run(1)
local rows = O2.ns.rosterLogList and O2.ns.rosterLogList.list or {}
local byName = {}
for _, r in ipairs(rows) do byName[r.name] = byName[r.name] or r end
check("roster log: the page lists every entry", #rows == #List(O2), #rows)
check("roster log: a leaver's line says the team, group and role", byName["Mia Berg"] and byName["Mia Berg"].place:find(team.name .. ", Group 2, " .. miaRole, 1, true) == 1, byName["Mia Berg"] and byName["Mia Berg"].place)
check("roster log: a removal says by whom, a join by whom they were invited", byName["Tor Vik"] and byName["Tor Vik"].what == "Removed by Olga Strand" and byName["Kai Rud"] ~= nil)
check("roster log: a leave known only to the hour is shown with a ~", byName["Pia Dal"] and byName["Pia Dal"].when:find("~", 1, true) ~= nil)
-- Kai comes back: a join of its own, not the old one again
roster[#roster + 1] = { "Kai Rud", 3, "Rogue" }
Read(O2)
check("roster log: someone who comes back after leaving gets a new join", Count(O2, "Kai Rud") == 3, Count(O2, "Kai Rud"))
-- The game's log reaches back further than the log keeps
events[#events + 1] = { "quit", "Old Timer", nil, "", 1, 0, 0, 0 }
O2.ns.Roster.ReadLog()
check("roster log: an event older than the log keeps is left out", Entry(O2, "Old Timer") == nil)

-- Gus knew of a leave Olga missed. When he logs in he asks her for what he missed, and she asks back.
table.insert(Gus.ns.G().rosterLog, { k = "left", n = "Bo Nygren", t = O2.ns.Now() - 600, c = "HUNTER" })
local Gus2 = boot(NewClient("Gus", "Holm", GUILD, 0, roster, Gus.env.LeatherGearSolidDB))
Run(120)
check("roster log: an officer asked for what another missed asks back, and learns what that one knew", Entry(O2, "Bo Nygren", "left") ~= nil)
check("roster log: and the one who logged in hears of the comeback", Count(Gus2, "Kai Rud") >= 2, Count(Gus2, "Kai Rud"))
-- A changed addon cannot give a leaver a made-up date for losing their place
Gus2.ns.Comm.Send({ k = "RL", e = { { "left", "Lars Ek", O2.ns.Now() - 60, nil, nil, nil, nil, "WARRIOR", nil, nil, nil, O2.ns.Now() + 9e9, nil, 1 } } }, 2, "WHISPER", "Olga Strand-77")
Run(10)
local lars = Entry(O2, "Lars Ek", "left")
check("roster log: an officer's leave is taken without a date for being benched that cannot be", lars ~= nil and lars.off == nil and lars.pl == nil, lars and tostring(lars.off))
check("roster log: no lua errors", not ERRORS)

print("roster fails", FAILS or 0)
if not FROM_RUN then os.exit((FAILS or 0) == 0 and not ERRORS and 0 or 1) end
