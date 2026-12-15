-- A raider back in the raid ranks gets the raid fields of others' profiles again, asked by id, as a hello
-- sees no difference. Run alone (lua test/refill.lua) or from test/run.lua.
ROOT = ROOT or (arg and arg[0] and arg[0]:match("^(.*)test/[^/]+$")) or "./"
dofile(ROOT .. "test/mock.lua")
math.randomseed(SEED or 7)

local function check(what, ok, got)
	print((ok and "PASS  " or "FAIL  ") .. what .. ((not ok and got ~= nil) and ("   [" .. tostring(got) .. "]") or ""))
	if not ok then FAILS = (FAILS or 0) + 1 end
end

local GUILD = "Refill Guild"
local NAMES = { "Guild Master", "Officer", "Member", "Raider", "Initiate" }
local roster
local function boot(c)
	c.rankNames = NAMES
	Event(c, "ADDON_LOADED", "LeatherGearSolid")
	Event(c, "PLAYER_LOGIN")
	Event(c, "PLAYER_ENTERING_WORLD")
	Event(c, "GUILD_ROSTER_UPDATE")
	return c
end
local function Row(name)
	for _, r in ipairs(roster) do if r[1] == name then return r end end
end
local function Roster()
	for _, c in ipairs(clients) do Event(c, "GUILD_ROSTER_UPDATE") end
end
local function Rank(name, index)
	Row(name)[2] = index
	Roster()
	Run(10)
end
-- Logged off and back on, without the login: only being away is tested
local function Off(c)
	c.gone, Row(c.name).offline = true, true
	for i, other in ipairs(clients) do if other == c then table.remove(clients, i) break end end
	Roster()
end
local function On(c)
	c.gone, Row(c.name).offline = false, nil
	clients[#clients + 1] = c
	Roster()
end
local function G(c) return c.ns.G() end
local function Fresh()
	clients, timers = {}, {}
	roster = {
		{ "Gro Holm", 0, "Paladin" }, { "Oda Lund", 1, "Warrior" }, { "Rut Berg", 3, "Priest" }, { "Mats Ek", 2, "Mage" },
	}
	local Gm = boot(NewClient("Gro", "Holm", GUILD, 0, roster))
	local Of = boot(NewClient("Oda", "Lund", GUILD, 1, roster))
	local Ra = boot(NewClient("Rut", "Berg", GUILD, 3, roster))
	local Me = boot(NewClient("Mats", "Ek", GUILD, 2, roster))
	Run(40)
	Of.ns.Share.Put("P", "Oda Lund", { p = { { "Mining", 250 } }, ony = true, ow = 0 })
	Run(20)
	return Gm, Of, Ra, Me
end
local function Asks(c)
	local n = { 0 }
	local plain = c.ns.Comm.Send
	c.ns.Comm.Send = function(m, ...)
		if type(m) == "table" and m.k == "Q" and type(m.xo) == "table" and m.xo.P then n[1] = n[1] + 1 end
		return plain(m, ...)
	end
	return n
end

-- A member promoted to officer holds profiles without their raid fields, and must not hand those out
-- as whole ones to a raider asking for them
do
	local Gm, Of, Ra, Me = Fresh()
	Rank("Rut Berg", 2)
	check("refill: a raider moved to Member keeps the profile, marked, without the key", G(Ra).profiles["Oda Lund"].ony == nil and G(Ra).bare["Oda Lund"] ~= nil)
	Off(Gm)
	Off(Of)
	Run(10)
	-- One short, so the next hello has the new officer send it every profile, Oda's among them
	G(Ra).profiles["Oda Lund"] = nil
	Row("Mats Ek")[2] = 1
	Rank("Rut Berg", 3)
	Run(1000)
	check("refill: a new officer holding the profile without the key does not answer for it", Me.ns.IsOfficer("Mats Ek")
		and G(Me).bare["Oda Lund"] ~= nil and G(Me).profiles["Oda Lund"].ony == nil)
	check("refill: what it sends in a hello is taken as maybe lacking the key, and marked", G(Ra).profiles["Oda Lund"] ~= nil
		and G(Ra).profiles["Oda Lund"].ony == nil and G(Ra).bare["Oda Lund"] ~= nil)
	On(Of)
	Run(2400)
	check("refill: once its member is back, both get the key", G(Ra).profiles["Oda Lund"].ony == true and G(Me).profiles["Oda Lund"].ony == true)
	check("refill: and neither has anything left to ask", next(G(Ra).bare) == nil and next(G(Me).bare) == nil)
	for _, c in ipairs({ Gm, Of, Ra, Me }) do c.gone = true end
end

-- An answer missed in a loading screen is asked for again once guildmates answer the same asker again
do
	local Gm, Of, Ra, Me = Fresh()
	Rank("Rut Berg", 2)
	local asks = Asks(Ra)
	local handle = Ra.eventFrame.handlers.OnEvent
	Ra.eventFrame.handlers.OnEvent = function(f, e, ...)
		if Ra.deaf and e == "CHAT_MSG_ADDON" then return end
		return handle(f, e, ...)
	end
	local plain = Ra.ns.Comm.Send
	Ra.ns.Comm.Send = function(m, ...)
		local r = plain(m, ...)
		if asks[1] == 1 and not Ra.wasDeaf then
			Ra.deaf, Ra.wasDeaf = true, true
			timers[#timers + 1] = { at = clock + 20, f = function() Ra.deaf = false end }
		end
		return r
	end
	Rank("Rut Berg", 3)
	Run(60)
	check("refill: an answer missed leaves the key missing", asks[1] == 1 and G(Ra).profiles["Oda Lund"].ony == nil)
	Run(2900)
	check("refill: the next ask, past the half hour, brings it", asks[1] >= 2 and G(Ra).profiles["Oda Lund"].ony == true and next(G(Ra).bare) == nil)
	for _, c in ipairs({ Gm, Of, Ra, Me }) do c.gone = true end
end

-- 2026.12.11.40 stripped profiles without marking them: the first run after it marks them
do
	local Gm, Of, Ra, Me = Fresh()
	Ra.ns.Share.Put("P", "Rut Berg", { p = { { "Tailoring", 300 } } })
	Run(20)
	local seen = G(Me).profiles["Oda Lund"]
	G(Me).bare, G(Me).bareDone = nil, nil
	check("refill: a member's addon from before holds the profile without the key and no marks", seen.ony == nil and G(Me).bare == nil)
	Roster()
	Run(10)
	check("refill: the first run marks every profile without raid fields", G(Me).bare["Oda Lund"] ~= nil and G(Me).bare["Rut Berg"] ~= nil
		and G(Me).bare["Mats Ek"] == nil)
	local asks = Asks(Me)
	Rank("Mats Ek", 3)
	Run(60)
	check("refill: made a raider, it asks and gets the key", asks[1] >= 1 and G(Me).profiles["Oda Lund"].ony == true)
	check("refill: and a profile that never had raid fields is cleared by its member's answer", next(G(Me).bare) == nil)
	Run(4000)
	check("refill: then it asks no more", asks[1] == 1)
	for _, c in ipairs({ Gm, Of, Ra, Me }) do c.gone = true end
end

-- The same, but made a raider before this version first ran
do
	local Gm, Of, Ra, Me = Fresh()
	G(Me).bare, G(Me).bareDone = nil, nil
	check("refill: a member's addon from before noted its role", G(Me).roles and G(Me).roles["Mats Ek"] == 0)
	local asks = Asks(Me)
	Rank("Mats Ek", 3)
	Run(60)
	check("refill: made a raider at once, it still marks, asks and gets the key", asks[1] >= 1 and G(Me).profiles["Oda Lund"].ony == true
		and next(G(Me).bare) == nil and G(Me).bareDone == true)
	for _, c in ipairs({ Gm, Of, Ra, Me }) do c.gone = true end
end

-- Or made a raider while still on that version, which then noted the new role
do
	local Gm, Of, Ra, Me = Fresh()
	G(Me).bare, G(Me).bareDone = nil, nil
	Row("Mats Ek")[2] = 3
	G(Me).roles["Mats Ek"] = 1
	local asks = Asks(Me)
	Roster()
	Run(60)
	check("refill: made a raider under the version before, it still marks, asks and gets the key", asks[1] >= 1
		and G(Me).profiles["Oda Lund"].ony == true and next(G(Me).bare) == nil)
	for _, c in ipairs({ Gm, Of, Ra, Me }) do c.gone = true end
end

-- An account that never ran that version had nothing stripped, and marks nothing
do
	local Gm, Of, Ra, Me = Fresh()
	G(Ra).bare, G(Ra).bareDone, G(Ra).roles = nil, nil, nil
	Roster()
	Run(10)
	check("refill: an addon from before roles were noted marks nothing", G(Ra).bareDone == true and next(G(Ra).bare or {}) == nil)
	for _, c in ipairs({ Gm, Of, Ra, Me }) do c.gone = true end
end

-- A member's mark stays when a newer copy without raid fields comes from an officer holding it bare
do
	local Gm, Of, Ra, Me = Fresh()
	Rank("Rut Berg", 2)
	Off(Me)
	Run(10)
	Of.ns.Share.Put("P", "Oda Lund", { p = { { "Mining", 260 } }, ony = true, ow = 0 })
	Run(20)
	Off(Gm)
	Off(Of)
	Rank("Rut Berg", 1)
	Run(30)
	On(Me)
	Me.ns.Store.Hello()
	Run(600)
	check("refill: a member given a newer copy by an officer holding it bare keeps its mark", G(Me).profiles["Oda Lund"].p[1][2] == 260
		and G(Me).profiles["Oda Lund"].ony == nil and G(Me).bare["Oda Lund"] ~= nil)
	for _, c in ipairs({ Gm, Of, Ra, Me }) do c.gone = true end
end

-- The first run after that version on an alt that left the guild leaves the guild's marking to come
do
	local Gm, Of, Ra, Me = Fresh()
	Off(Of)
	local g = G(Me)
	g.bare, g.bareDone = nil, nil
	g.mine["Mia Ek"], g.roles["Mia Ek"] = true, 0
	local db = Me.env.LeatherGearSolidDB
	Off(Me)
	local Alt = boot(NewClient("Mia", "Ek", "Other Guild", 2, { { "Mia Ek", 2, "Mage" }, { "Ulf Berg", 0, "Mage" } }, db))
	Run(30)
	check("refill: an alt that left marks the guild it left", g.bareDone == true and g.bare and g.bare["Oda Lund"] ~= nil)
	Alt.gone = true
	for i, other in ipairs(clients) do if other == Alt then table.remove(clients, i) break end end
	Row("Mats Ek")[2], Row("Mats Ek").offline = 3, nil
	local Back = boot(NewClient("Mats", "Ek", GUILD, 3, roster, db))
	Run(120)
	check("refill: back in that guild as a raider, it gets the key", G(Back).profiles["Oda Lund"].ony == true and next(G(Back).bare) == nil)
	for _, c in ipairs({ Gm, Of, Ra, Back }) do c.gone = true end
end

-- Given up after so many asks: the mark stays, and the same copy coming again does not start it over
do
	local Gm, Of, Ra, Me = Fresh()
	Rank("Rut Berg", 2)
	Off(Gm)
	Off(Of)
	Row("Mats Ek")[2] = 1
	Rank("Rut Berg", 3)
	G(Ra).profiles["Gro Holm"] = nil
	G(Ra).bare["Oda Lund"].asks = 8
	local asks = Asks(Ra)
	Run(3000)
	check("refill: a mark given up on is asked no more, even when an officer sends the profile again",
		asks[1] == 0 and G(Ra).bare["Oda Lund"] ~= nil and G(Ra).bare["Oda Lund"].asks == 8 and G(Ra).profiles["Gro Holm"] ~= nil)
	On(Of)
	Run(1000)
	check("refill: until its member is on again, asked once more at most", asks[1] <= 1 and G(Ra).profiles["Oda Lund"].ony == true and G(Ra).bare["Oda Lund"] == nil)
	for _, c in ipairs({ Gm, Of, Ra, Me }) do c.gone = true end
end

check("refill: no lua errors", not ERRORS)
print("refill fails", FAILS or 0)
if not FROM_RUN then os.exit((FAILS or 0) == 0 and not ERRORS and 0 or 1) end
