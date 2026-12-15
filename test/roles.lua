-- What each role sees is all its addon holds: officers' notes go only between officers, raid data only
-- between raiders, and a role lost takes its data with it. Run alone (lua test/roles.lua) or from test/run.lua.
ROOT = ROOT or (arg and arg[0] and arg[0]:match("^(.*)test/[^/]+$")) or "./"
dofile(ROOT .. "test/mock.lua")
math.randomseed(SEED or 7)

local function check(what, ok, got)
	print((ok and "PASS  " or "FAIL  ") .. what .. ((not ok and got ~= nil) and ("   [" .. tostring(got) .. "]") or ""))
	if not ok then FAILS = (FAILS or 0) + 1 end
end

clients, timers = {}, {}
local GUILD = "Roles Guild"
local NAMES = { "Guild Master", "Officer", "Member", "Raider", "Initiate" }
local roster = {
	{ "Gro Holm", 0, "Paladin" }, { "Oda Lund", 1, "Warrior" }, { "Rut Berg", 3, "Priest" }, { "Mats Ek", 2, "Mage" },
	{ "Gry Holm", 2, "Rogue" }, { "Tove Dal", 3, "Druid" },
}
local function boot(c)
	c.rankNames = NAMES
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
-- The guild master moves a character to another rank; every addon reads the member list again
local function Rank(name, index)
	for _, r in ipairs(roster) do if r[1] == name then r[2] = index end end
	for _, c in ipairs(clients) do Event(c, "GUILD_ROSTER_UPDATE") end
	Run(10)
end
local function Count(t)
	local n = 0
	for _ in pairs(type(t) == "table" and t or {}) do n = n + 1 end
	return n
end

local Gm = boot(NewClient("Gro", "Holm", GUILD, 0, roster))
local Of = boot(NewClient("Oda", "Lund", GUILD, 1, roster))
local Ra = boot(NewClient("Rut", "Berg", GUILD, 3, roster))
local Me = boot(NewClient("Mats", "Ek", GUILD, 2, roster))
Run(40)
local function G(c) return c.ns.G() end

check("roles: the guild master and officer are officers, the Raider rank raids, the Member rank does not",
	Of.ns.IsOfficer("Oda Lund") and Gm.ns.IsOfficer("Gro Holm") and Ra.ns.IsRaider("Rut Berg") and not Ra.ns.IsOfficer("Rut Berg") and not Me.ns.IsRaider("Mats Ek"))

-- Officers' notes, follow-ups and raid friends
check("roles: an officer writes a secret note, a follow-up and raid friends", Of.ns.Store.SetNote("Tove Dal", "Quiet on voice")
	and Of.ns.Store.SetFollowUp("Tove Dal", "Ask about the key") and Of.ns.Store.SetNoteFriends("Tove Dal", { "Rut Berg" }))
Run(30)
local gmNote = G(Gm).notes and G(Gm).notes["Tove Dal"]
check("roles: the guild master has all three", gmNote ~= nil and gmNote.text == "Quiet on voice" and gmNote.fu and gmNote.fu.x == "Ask about the key" and gmNote.fr and gmNote.fr[1] == "Rut Berg")
check("roles: no raider's or member's addon holds any of it", Count(G(Ra).notes) == 0 and Count(G(Me).notes) == 0)

-- Raid data: a raid night, a spec set for a player, an award and the raid team
local night = Of.ns.Share.SaveEvent(nil, Of.env.GetServerTime() + 86400, "Molten Core", "Bring resists")
Of.ns.Share.SetRaider("Tove Dal", nil, "Balance")
Of.ns.Store.Award(18813, "Rut Berg")
Of.ns.Store.TeamAdd(10)
Of.ns.Store.RaidPlayer(1, "Rut Berg")
Run(30)
check("roles: a raider has the raid night, the spec, the award and the team", night ~= nil and G(Ra).events and G(Ra).events[night] ~= nil
	and G(Ra).raiders and G(Ra).raiders["Tove Dal"] ~= nil and Count(G(Ra).awards) == 1 and G(Ra).teams and (G(Ra).teams.t or 0) > 0)
check("roles: a member who does not raid holds none of it", Count(G(Me).events) == 0 and Count(G(Me).raiders) == 0 and Count(G(Me).awards) == 0
	and not (G(Me).teams and (G(Me).teams.t or 0) > 0) and G(Me).raid == nil)
check("roles: a learned drop stays off a member's catalog", (function()
	Me.ns.Store.Learn(99001, "Molten Core", "Lucifron")
	Ra.ns.Store.Learn(99002, "Molten Core", "Lucifron")
	Run(10)
	return G(Me).catalog[99001] == nil and G(Me).catalog[99002] == nil and G(Ra).catalog[99002] ~= nil and G(Of).catalog[99002] ~= nil
end)())

-- The lock: every list's sealed hash is raid data, so a member keeps only its own
Ra.ns.Store.Add(18813)
Of.ns.Store.Add(17076)
Run(10)
Of.ns.Store.SetLock(true)
Run(30)
check("roles: under the lock a raider holds every sealed hash", G(Ra).seal.h and G(Ra).seal.h["Rut Berg"] ~= nil and G(Ra).seal.h["Oda Lund"] ~= nil)
check("roles: a member holds the seal but none of the hashes", G(Me).seal.t == G(Ra).seal.t and next(G(Me).seal.h or {}) == nil and G(Me).seal.part == true)

-- A profile reaches a member without its raid fields: the Onyxia key
Ra.ns.Share.Put("P", "Rut Berg", { p = { { "Tailoring", 300 } }, ony = true, ow = 1 })
Run(20)
local seen = G(Me).profiles and G(Me).profiles["Rut Berg"]
check("roles: a member has a raider's professions but not their Onyxia key", seen ~= nil and seen.p[1][1] == "Tailoring" and seen.ony == nil and seen.ow == nil)
check("roles: an officer has the key", G(Of).profiles["Rut Berg"] and G(Of).profiles["Rut Berg"].ony == true)

-- Hellos from a member never bring it raid data, however many
Run(1900)
check("roles: after hours of hellos the member still holds no raid data", Count(G(Me).events) == 0 and Count(G(Me).awards) == 0 and Count(G(Me).raiders) == 0)
check("roles: it keeps what a raider last said, for its next login's hello", type(G(Me).raidSaid) == "table" and G(Me).raidSaid.an ~= nil)
check("roles: and its own hello gives older raiders those digests back", (function()
	local sent, plain = nil, Me.ns.Comm.Send
	Me.ns.Comm.Send = function(m, ...) if type(m) == "table" and m.k == "H" then sent = m end return plain(m, ...) end
	Me.ns.Store.Hello()
	Me.ns.Comm.Send = plain
	Run(5)
	return sent ~= nil and sent.an ~= nil and sent.cn ~= nil
end)())
local function CardLine(c, name, label)
	c.ns.UI.Open("members") Run(1)
	local card = c.ns.memberCard
	card:Fill(name)
	for _, line in ipairs(card.lines) do
		if line:IsShown() and line.label:IsShown() and line.label:GetText() == label then return line.value:GetText() end
	end
end
check("roles: a member's card of a guildmate has no raid lines, a raider's has", CardLine(Me, "Rut Berg", "Loot received") == nil
	and CardLine(Me, "Rut Berg", "Wishlist") == nil and CardLine(Ra, "Rut Berg", "Loot received") == "1")

-- Stepping down: the officer becomes a raider and keeps raid data, but not the officers'
G(Of).rosterLog = { { k = "join", n = "Tove Dal", at = Of.env.GetServerTime() } }
Of.ns.drops[#Of.ns.drops + 1] = { item = 18813, at = Of.env.GetServerTime() }
Rank("Oda Lund", 3)
check("roles: a demoted officer's addon drops the notes, follow-ups and raid friends", G(Of).notes == nil)
check("roles: and the joins and leaves and the Raid drops list", G(Of).rosterLog == nil and #Of.ns.drops == 0)
check("roles: but keeps the raid data, still a raider", G(Of).events[night] ~= nil and Count(G(Of).awards) == 1)
Gm.ns.Store.SetNote("Rut Berg", "Ready for tanking")
Run(30)
check("roles: a new note never reaches the former officer", G(Of).notes == nil or G(Of).notes["Rut Berg"] == nil)
check("roles: the guild master still has every note", G(Gm).notes["Tove Dal"] ~= nil and G(Gm).notes["Rut Berg"] ~= nil)

-- Leaving the raid ranks: raid data goes, our own stays
Of.ns.Share.Put("P", "Oda Lund", { p = { { "Mining", 250 } }, ony = true, ow = 0 })
Me.ns.Share.Put("P", "Mats Ek", { p = { { "Herbalism", 120 } } })
Run(20)
check("roles: a raider has another raider's key on their profile", G(Ra).profiles["Oda Lund"] and G(Ra).profiles["Oda Lund"].ony == true
	and G(Ra).profiles["Mats Ek"] ~= nil)
check("roles: a member keeps note of a profile it got without raid fields", G(Me).bare and G(Me).bare["Oda Lund"] ~= nil and G(Me).bare["Mats Ek"] == nil)
G(Ra).logs = { ["x1"] = { id = "x1", a = 1 } }
Rank("Rut Berg", 2)
check("roles: a raider moved to Member drops raid nights, specs, awards and teams", Count(G(Ra).events) == 0 and Count(G(Ra).raiders) == 0
	and Count(G(Ra).awards) == 0 and not (G(Ra).teams and (G(Ra).teams.t or 0) > 0))
check("roles: and the raid logs and what the guild learned of loot", next(G(Ra).logs or {}) == nil and G(Ra).catalog[99002] == nil)
check("roles: and others' profiles lose their raid fields, while its own keeps the key", G(Ra).profiles["Rut Berg"].ony == true
	and G(Ra).profiles["Oda Lund"].ony == nil and G(Ra).profiles["Oda Lund"].p[1][1] == "Mining")
check("roles: only profiles that lost a field are noted", G(Ra).bare and G(Ra).bare["Oda Lund"] ~= nil and G(Ra).bare["Mats Ek"] == nil
	and G(Ra).bare["Rut Berg"] == nil)
local asks = 0
do
	local plain = Ra.ns.Comm.Send
	Ra.ns.Comm.Send = function(m, ...)
		if type(m) == "table" and m.k == "Q" and type(m.xo) == "table" and m.xo.P then asks = asks + 1 end
		return plain(m, ...)
	end
end
Run(300)
check("roles: while a member it asks nobody for them", asks == 0 and G(Ra).profiles["Oda Lund"].ony == nil)
check("roles: and others' sealed hashes, while its own list and hash stay", G(Ra).seal.h["Oda Lund"] == nil and G(Ra).seal.h["Rut Berg"] ~= nil
	and G(Ra).seal.part == true and #G(Ra).wish["Rut Berg"].items == 1)
Rank("Rut Berg", 3)
Run(40)
check("roles: back in the raid ranks, the key on others' profiles is asked for and comes back", asks >= 1 and G(Ra).profiles["Oda Lund"].ony == true
	and G(Ra).profiles["Oda Lund"].ow == 0 and G(Ra).profiles["Oda Lund"].p[1][1] == "Mining")
check("roles: with nothing left to ask", next(G(Ra).bare or {}) == nil)
local asked = asks
Run(920)
check("roles: and it asks no more", asks == asked)
check("roles: a member still holds the profile without the key", G(Me).profiles["Oda Lund"].ony == nil)
check("roles: back in the raid ranks, the raid data comes back at the next hello", G(Ra).events[night] ~= nil and Count(G(Ra).awards) == 1)
check("roles: and the seal comes back whole", G(Ra).seal.h["Oda Lund"] ~= nil and not G(Ra).seal.part)

-- An account with an officer and a member alt: the alt keeps the account's officer data but takes no more
local gmDb = Gm.env.LeatherGearSolidDB
quit(Gm)
local Alt = boot(NewClient("Gry", "Holm", GUILD, 2, roster, gmDb))
Run(40)
check("roles: the guild master's member alt leaves the account's notes in place", G(Alt).notes and G(Alt).notes["Tove Dal"] ~= nil)
check("roles: the alt is no officer and cannot write a note", not Alt.ns.IsOfficer(Alt.ns.Me()) and Alt.ns.Store.SetNote("Mats Ek", "x") == false)

-- Out of the guild: the officer's character logs in guildless and the old guild's data goes with it
local ofDb = Of.env.LeatherGearSolidDB
local old = ofDb.guilds[GUILD]
quit(Of)
local Out = boot(NewClient("Oda", "Lund", nil, 3, {}, ofDb))
Run(90)
check("roles: a character that left the guild drops what only members of it saw", Count(old.events) == 0 and Count(old.awards) == 0
	and old.notes == nil and (old.mine == nil or old.mine["Oda Lund"] == nil))
check("roles: but keeps its own wishlist, which nobody else holds", old.wish["Oda Lund"] and old.wish["Oda Lund"].items and old.wish["Oda Lund"].items[1] == 17076)
quit(Out)

check("roles: no lua errors", not ERRORS)
print("roles fails", FAILS or 0)
if not FROM_RUN then os.exit((FAILS or 0) == 0 and not ERRORS and 0 or 1) end
