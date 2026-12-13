-- The combat log file: when the addon turns it on and off, and how it works alongside a raid leader who logs
-- by hand or live, and alongside other addons. Run alone (lua test/combatlog.lua) or from test/run.lua.
ROOT = ROOT or (arg and arg[0] and arg[0]:match("^(.*)test/[^/]+$")) or "./"
dofile(ROOT .. "test/mock.lua")
math.randomseed(SEED or 7)

local function check(what, ok, got)
	print((ok and "PASS  " or "FAIL  ") .. what .. ((not ok and got ~= nil) and ("   [" .. tostring(got) .. "]") or ""))
	if not ok then FAILS = (FAILS or 0) + 1 end
end

clients, timers = {}, {}
local roster = { { "Alda Stonefield", 1, "Warlock" }, { "Brom Ashdown", 3, "Priest" }, { "Cira Vale", 3, "Druid" }, { "Dunn Harrow", 0, "Paladin" }, { "Edda Marsh", 3, "Mage" } }
local A = NewClient("Alda", "Stonefield", "Log Guild", 1, roster)
local LS = A.ns.Logs

-- hooksecurefunc as the game has it: the hook runs after the call, with the call's arguments
A.env.hooksecurefunc = function(t, name, fn)
	if type(t) == "string" then t, name, fn = A.env, t, name end
	local plain = t[name]
	t[name] = function(...)
		local r = { plain(...) }
		fn(...)
		return unpack(r)
	end
end

-- Forever's combat log: one switch; five calls in ten seconds for everyone, questions included, and a refused
-- call answers nil; a start is ignored for a while after a loading screen, yet answers yes; readings come
-- three seconds late, and the event one second after a real change.
local CL = { on = false, shown = false, calls = {}, own = 0, queries = 0, ignoreUntil = 0, refuse = 0 }
local function Settle(on)
	A.env.C_Timer.After(3, function() CL.shown = CL.on end)
	A.env.C_Timer.After(1, function() Event(A, "CHAT_LOGGING_CHANGED", 1, on) end)
end
local function Plain(...)
	local n, arg = select("#", ...), ...
	local used = 0
	for _, t in ipairs(CL.calls) do if clock - t < 10 then used = used + 1 end end
	CL.calls[#CL.calls + 1] = clock
	if not CL.stack then
		if n == 0 then CL.queries = CL.queries + 1 else CL.own = CL.own + 1 end
	end
	if used >= 5 then return nil end
	if n > 0 and not CL.stack and CL.refuse > 0 then
		CL.refuse = CL.refuse - 1
		return nil
	end
	if n == 0 then return CL.shown end
	local on = arg == true or arg == 1
	if not CL.stack and on and CL.on then CL.doubleStart = true end
	if not CL.stack and not on and CL.askedBy == "other" then CL.badStop = true end
	if on and clock < CL.ignoreUntil then return true end
	if on then CL.askedBy = CL.stack and "other" or "addon" end
	if on ~= CL.on then
		CL.on = on
		Settle(on)
	end
	return on
end
A.env.LoggingCombat, A.env.LoggingChat = Plain, function() end
A.env.C_ChatInfo.IsLoggingCombat = function() return CL.shown, true end
A.env.debugstack = function() return CL.stack or "stack" end
A.env.GetCVar = function() return A.cvar and A.cvar[2] or "0" end
A.env.SetCVar = function(k, v) A.cvar = { k, v } end
A.env.IsInGroup = function() return A.group == true end
A.env.IsInRaid = function() return A.group == true end
A.zone, A.map = "Barrow Deeps", 2856
A.env.GetInstanceInfo = function() return A.zone, "raid", 14, "Normal", 10, 0, false, A.map end
local plainInstance = A.env.IsInInstance

Event(A, "ADDON_LOADED", "LeatherGearSolid")
Event(A, "PLAYER_LOGIN")
Event(A, "PLAYER_ENTERING_WORLD", true, false)
Event(A, "GUILD_ROSTER_UPDATE")
Run(60)

local SLASH = "Interface/AddOns/Blizzard_ChatFrameBase/Shared/SlashCommands.lua:858: in function <...>"
-- /combatlog: a question, then the other way
local function Typed()
	CL.stack = SLASH
	if A.env.LoggingCombat() then A.env.LoggingCombat(false) else A.env.LoggingCombat(true) end
	CL.stack = nil
end
local function ByAddon(name, ...)
	CL.stack = "Interface/AddOns/" .. name .. "/Core.lua:40: in function <...>"
	A.env.LoggingCombat(...)
	CL.stack = nil
end
local function Enter(seconds, ignore)
	A.inRaid = true
	CL.ignoreUntil = clock + (ignore or 10)
	Event(A, "PLAYER_ENTERING_WORLD")
	Run(seconds or 30)
end
local function Leave(seconds)
	A.inRaid = false
	Event(A, "ZONE_CHANGED_NEW_AREA")
	Run(seconds or 960)
end
local function Reset(on)
	CL.on, CL.shown, CL.askedBy = on, on, on and "other" or nil
	A.ns.db.logState = nil
end
local function Owner()
	local s = A.ns.db.logState
	return s and s.owner
end
local function Files() return #(A.ns.db.logFiles or {}) end
local function Said(from, text)
	for i = from + 1, #A.printed do
		if A.printed[i]:find(text, 1, true) then return true end
	end
	return false
end

-- The hook goes on as soon as the addon looks
LS.UpdateFile()
check("combat log: the addon hooks the game's function", A.env.LoggingCombat ~= Plain)

-- 1. Entering a guild raid turns the log on, once, with the advanced log, after the loading screen's window
do
	Reset(false)
	local files, own, said = Files(), CL.own, #A.printed
	Enter(5)
	check("combat log: no call in the first seconds after a loading screen", CL.own == own)
	Run(25)
	check("combat log: entering a guild raid turns the log on, as the addon's own", CL.on and CL.own == own + 1 and Owner() == "own" and Files() == files + 1)
	check("combat log: the advanced log is set first", A.cvar and A.cvar[1] == "advancedCombatLogging" and A.cvar[2] == "1")
	check("combat log: only the free question is asked", CL.queries == 0)
	check("combat log: the game's word that it is on is noted", A.ns.db.logState and A.ns.db.logState.sure == true)
	check("combat log: the player is told, and that /combatlog would turn it off", Said(said, "Combat log on for Barrow Deeps") and Said(said, "No need for /combatlog"))
	-- A run back from the graveyard keeps it
	Leave(120)
	Enter(30)
	check("combat log: a run back keeps the same log and file", CL.on and CL.own == own + 1 and Files() == files + 1)
	-- Out of the raid but still in its raid group, the visit goes on
	A.group = true
	Leave(1800)
	check("combat log: a long break outside, still in the raid group, keeps the log on", CL.on and CL.own == own + 1)
	A.group = false
	said = #A.printed
	Run(960)
	check("combat log: a while after leaving the raid group the addon turns its own log off", not CL.on and CL.own == own + 2 and A.ns.db.logState == nil and Said(said, "Combat log off"))
end

-- 2. A log already on as the raid is entered is left alone, and never turned off by the addon
do
	Reset(true)
	local files, own, said = Files(), CL.own, #A.printed
	Enter()
	check("combat log: a log already on is left as it is: no call, no new file", CL.on and CL.own == own and Owner() == "theirs" and Files() == files)
	check("combat log: the player is told it is left to them", Said(said, "already on"))
	Leave()
	check("combat log: after the raid a log the addon did not start is still on", CL.on and CL.own == own and A.ns.db.logState == nil)
end

-- 3. The leader types /combatlog after the addon turned it on: it goes off and stays off in that raid
do
	Reset(false)
	Enter()
	check("combat log: the addon's own log is on", CL.on and Owner() == "own")
	local own, said = CL.own, #A.printed
	Typed()
	Run(30)
	check("combat log: turned off with /combatlog, it is off for that raid, and the player is told how to turn it on", not CL.on and Owner() == "off" and Said(said, "leaves it off in this raid") and Said(said, "with /combatlog"))
	check("combat log: the page says so", LS.FileState() == "off")
	Run(300)
	Leave(120)
	Enter(60)
	check("combat log: the addon does not turn it on again in that raid, a run back included", not CL.on and CL.own == own)
	Typed()
	Run(30)
	check("combat log: turned on again with /combatlog, it is the player's", CL.on and Owner() == "theirs")
	Leave()
	check("combat log: and the addon never turns it off", CL.on)
end

-- 4. A /combatlog the game ignores just after a loading screen: the addon makes the start for the player
do
	Reset(false)
	local own, said = CL.own, #A.printed
	A.inRaid = true
	CL.ignoreUntil = clock + 10
	Event(A, "PLAYER_ENTERING_WORLD") Run(3)
	Typed()
	Run(45)
	check("combat log: a /combatlog the game ignored is made again for the player, as theirs", CL.on and Owner() == "theirs" and CL.own == own + 1 and Said(said, "ignored /combatlog"))
	Leave()
	check("combat log: and is not turned off by the addon", CL.on)
end

-- 5. A /combatlog stop refused at the limit: the log is still the addon's, and the player is told
do
	Reset(false)
	Enter()
	local said = #A.printed
	for _ = 1, 4 do ByAddon("Busy") end
	Typed()
	Run(30)
	check("combat log: a stop the game refused leaves the log on and the addon's, and says so", CL.on and Owner() == "own" and Said(said, "did not take"))
	Leave()
end

-- 6. No call right after someone else's, nor while the limit is nearly used up
do
	Reset(false)
	local own = CL.own
	A.inRaid = true
	CL.ignoreUntil = clock + 10
	Event(A, "PLAYER_ENTERING_WORLD") Run(11)
	for _ = 1, 3 do ByAddon("Busy") end
	Run(3)
	check("combat log: no call while three calls in ten seconds are already seen", CL.own == own)
	Run(15)
	check("combat log: the call comes once there is room for a /combatlog after it", CL.own == own + 1 and CL.on)
	Leave()
end

-- 7. An addon that keeps its own copy of the function: the game's event shows its change
do
	Reset(false)
	Enter()
	local stack = CL.stack
	CL.stack = "Interface/AddOns/Details/core/parser.lua:10: in function <...>"
	Plain(false)
	CL.stack = stack
	Run(30)
	check("combat log: a stop made without the game's function is seen through its event", not CL.on and Owner() == "off")
	Event(A, "CHAT_LOGGING_CHANGED", 0, true)
	check("combat log: another log's change counts for nothing", Owner() == "off")
	Leave()
end

-- 8. The chat log switched at the moment the addon starts does not teach the wrong number
do
	Reset(false)
	A.ns.db.logWhich = nil
	A.inRaid = true
	CL.ignoreUntil = clock + 10
	Event(A, "PLAYER_ENTERING_WORLD") Run(12)
	A.env.LoggingChat(true)
	Run(1.5)
	Event(A, "CHAT_LOGGING_CHANGED", 0, true)
	check("combat log: a chat log change at the same moment is not taken for the combat log's", (A.ns.db.logWhich or 1) == 1)
	Leave()
end

-- 9. Our own log from one raid carries into the next: the same file, both raids named
do
	Reset(false)
	Enter()
	local own, files, said = CL.own, Files(), #A.printed
	Leave(120)
	A.zone, A.map = "Onyxia's Lair", 249
	Enter(30)
	local row = A.ns.db.logFiles[#A.ns.db.logFiles]
	check("combat log: the next raid goes in the same file, with no stop and no start", CL.on and CL.own == own and Files() == files and row.z == "Barrow Deeps, Onyxia's Lair" and Said(said, "same file"))
	A.zone, A.map = "Barrow Deeps", 2856
	Leave()
end

-- 10. The setting turned off lets go of the addon's log, rather than cut it
do
	Reset(false)
	Enter()
	local own, said = CL.own, #A.printed
	LS.SetFileOn(false) Run(3)
	check("combat log: turned off in the settings, the addon's log is left on and let go", CL.on and CL.own == own and Owner() == "theirs" and Said(said, "/combatlog turns it off"))
	Leave()
	check("combat log: and stays on after the raid", CL.on)
	LS.SetFileOn(true) Run(3)
	-- Someone else's log, setting off: forgotten, never touched
	Reset(true)
	Enter()
	own = CL.own
	LS.SetFileOn(false) Run(3)
	check("combat log: with someone else's log, the setting off makes no call and forgets it", CL.on and CL.own == own and A.ns.db.logState == nil)
	LS.SetFileOn(true) Run(3)
	Leave()
	-- Quick clicks on the setting make no call at all
	Reset(false)
	Enter()
	own = CL.own
	for _ = 1, 4 do
		LS.SetFileOn(not LS.FileOn())
		Run(0.5)
	end
	Run(3)
	check("combat log: quick clicks on the setting make no call", CL.own == own and LS.FileOn() and Owner() == "own")
	Leave()
end

-- 11. A reload and a fresh login
do
	Reset(false)
	Enter()
	local own, files = CL.own, Files()
	-- The game's reading of off is stale for a while after a reload
	CL.shown = false
	Event(A, "PLAYER_ENTERING_WORLD", false, true) Run(30)
	check("combat log: after a reload a stale reading of off makes no call", CL.on and CL.own == own and Owner() == "own")
	CL.shown = true
	-- The game ends every log at logout
	CL.on, CL.shown = false, false
	Event(A, "PLAYER_ENTERING_WORLD", true, false) Run(60)
	check("combat log: after a fresh login in the raid the log starts again, in a new file", CL.on and Owner() == "own" and Files() == files + 1)
	Typed()
	Run(30)
	check("combat log: turned off by hand", Owner() == "off")
	Event(A, "PLAYER_ENTERING_WORLD", true, false) Run(60)
	check("combat log: a raid turned off by hand stays off after a fresh login", not CL.on and Owner() == "off")
	A.ns.db.logState.seen = A.ns.Now() - 7 * 86400
	Event(A, "PLAYER_ENTERING_WORLD", true, false) Run(60)
	check("combat log: the same raid a week later is a new visit, and the log starts", CL.on and Owner() == "own")
	Leave()
end

-- 12. A start the game drops is made once more; one it keeps dropping is given up with a word
do
	Reset(false)
	local own, files = CL.own, Files()
	Enter(70, 15)
	check("combat log: a dropped start is made once more, in the same file row", CL.on and CL.own == own + 2 and Files() == files + 1 and A.ns.db.logState.sure == true)
	Leave()
	Reset(false)
	local said = #A.printed
	Enter(120, 300)
	check("combat log: a start the game keeps dropping is given up, and the player told", not CL.on and Owner() == "off" and Said(said, "would not turn"))
	CL.ignoreUntil = 0
	Leave()
	Reset(false)
	own = CL.own
	CL.refuse = 2
	Enter(70)
	check("combat log: a refused start is tried again", CL.on and CL.own == own + 3)
	Leave()
end

-- 13. Stopped only out in the world, never in a dungeon or a fight
do
	Reset(false)
	Enter()
	A.inRaid = false
	A.env.IsInInstance = function() return true, "party" end
	Event(A, "ZONE_CHANGED_NEW_AREA") Run(960)
	check("combat log: the addon's log is not stopped inside another instance", CL.on)
	A.env.IsInInstance = plainInstance
	Event(A, "ZONE_CHANGED_NEW_AREA") Run(5)
	check("combat log: and is stopped once out in the world", not CL.on)
	Reset(false)
	local own = CL.own
	A.combat = true
	Enter(40)
	check("combat log: no start in a fight", CL.own == own)
	A.combat = false
	Run(12)
	check("combat log: the start comes once the fight is over", CL.own == own + 1 and CL.on)
	Leave()
end

-- 14. Another logging addon, another addon's stop, and the slash command through another addon
do
	A.env.C_AddOns = { IsAddOnLoaded = function(name) return name == "!ArchonLogger" end }
	Reset(false)
	local own, said = CL.own, #A.printed
	Enter(150)
	check("combat log: with Archon Logger loaded the log is left to it", CL.own == own and Owner() == "other" and Said(said, "Archon Logger is loaded"))
	check("combat log: and the player is told if it has not turned the log on", Said(said, "has not turned the combat log on"))
	Leave()
	A.env.C_AddOns = nil
	Reset(false)
	Enter()
	said = #A.printed
	ByAddon("BigWigs_Plugins", false)
	Run(30)
	check("combat log: another addon's stop is the player's to undo, and names it", not CL.on and Owner() == "off" and Said(said, "by BigWigs_Plugins"))
	own = CL.own
	Run(600)
	check("combat log: the addon does not fight it", CL.own == own)
	Leave()
	Reset(false)
	Enter()
	said = #A.printed
	CL.stack = "Interface/AddOns/RaiderIO/libs/LibCombatLogging.lua:30: in function <...>\nInterface/AddOns/Blizzard_ChatFrameBase/Shared/ChatFrameEditBox.lua:270: in function <...>"
	A.env.LoggingCombat(false)
	CL.stack = nil
	Run(30)
	check("combat log: a /combatlog that another addon replaced is still the player's own", Said(said, "with /combatlog"))
	Leave()
end

-- 15. A client without the free question asks the game's function, sparingly
do
	local free = A.env.C_ChatInfo.IsLoggingCombat
	A.env.C_ChatInfo.IsLoggingCombat = nil
	Reset(false)
	local queries = CL.queries
	Enter(40)
	check("combat log: without the free question the log still comes on, with few questions", CL.on and CL.queries - queries <= 2)
	Leave()
	A.env.C_ChatInfo.IsLoggingCombat = free
end

-- 16. Not a guild raid: guildmates in another guild's raid are not logged
do
	Reset(false)
	local savedName, savedCount, savedLead = A.env.UnitName, A.env.GetNumGroupMembers, A.env.UnitIsGroupLeader
	local group = { "Alda Stonefield", "Brom Ashdown", "Cira Vale", "Stranger Four", "Stranger Five", "Stranger Six", "Stranger Seven", "Stranger Eight", "Stranger Nine", "Stranger Ten" }
	A.group = true
	A.env.GetNumGroupMembers = function() return #group end
	A.env.UnitName = function(u)
		local n = u == "player" and 1 or tonumber((u or ""):match("^raid(%d+)$"))
		local name = n and group[n]
		if name then return name:match("^(%S+)%s*(.*)$") end
	end
	A.env.UnitIsGroupLeader = function(u) return u == "raid10" end
	local files, own = Files(), CL.own
	Enter()
	check("combat log: off in another guild's raid", not CL.on and CL.own == own and Files() == files)
	group[4] = "Dunn Harrow"
	A.env.UnitIsGroupLeader = function(u) return u == "raid4" end
	Event(A, "ZONE_CHANGED_NEW_AREA") Run(30)
	check("combat log: and on in a guild raid", CL.on and Files() == files + 1)
	A.env.UnitName, A.env.GetNumGroupMembers, A.env.UnitIsGroupLeader = savedName, savedCount, savedLead
	A.group = false
	Leave()
end

-- 17. Another addon stopping a log that is off already does not shut the raid out
do
	Reset(false)
	local own = CL.own
	A.inRaid = true
	CL.ignoreUntil = clock + 10
	Event(A, "PLAYER_ENTERING_WORLD") Run(2)
	ByAddon("Blind", false)
	Run(60)
	check("combat log: another addon's stop of a log already off changes nothing, and the raid is logged", CL.on and Owner() == "own" and CL.own == own + 1)
	Leave()
end

-- 18. A stop made with an addon's own copy of the function, at the loading screen of a run back
do
	Reset(false)
	Enter()
	check("combat log: the addon's log is on before the run back", CL.on and Owner() == "own")
	local said = #A.printed
	A.inRaid = false
	Event(A, "PLAYER_ENTERING_WORLD")
	local stack = CL.stack
	CL.stack = "Interface/AddOns/Mover/Core.lua:1: in function <...>"
	Plain(false)
	CL.stack = stack
	Run(5)
	A.inRaid = true
	Event(A, "PLAYER_ENTERING_WORLD") Run(60)
	check("combat log: a stop just after a loading screen, seen only through the game's event, still counts", not CL.on and Owner() == "off" and Said(said, "leaves it off in this raid"))
	Leave()
end

-- 19. An addon that turns the log off and on at once, the start ignored after the loading screen of a reload
do
	Reset(false)
	Enter()
	local said = #A.printed
	A.inRaid = true
	CL.ignoreUntil = clock + 10
	Event(A, "PLAYER_ENTERING_WORLD", false, true) Run(1)
	ByAddon("Details", false)
	ByAddon("Details", true)
	Run(70)
	check("combat log: a stop followed by a start the game ignored is a stop", not CL.on and Owner() == "off" and Said(said, "by Details"))
	Leave()
end

-- 20. The addon's own give-up is forgotten at a fresh login, so it tries again
do
	Reset(false)
	Enter(120, 300)
	check("combat log: the addon gave up on a start the game kept dropping", not CL.on and Owner() == "off")
	CL.ignoreUntil = 0
	Event(A, "PLAYER_ENTERING_WORLD", true, false) Run(60)
	check("combat log: after a fresh login it tries again", CL.on and Owner() == "own")
	Leave()
end

-- 21. After a refused call the next one waits, so a /combatlog in between still fits
do
	Reset(false)
	local own = CL.own
	CL.refuse = 1
	A.inRaid = true
	CL.ignoreUntil = clock + 10
	Event(A, "PLAYER_ENTERING_WORLD") Run(14)
	check("combat log: the addon's start is refused", CL.own == own + 1 and not CL.on)
	Run(9)
	check("combat log: and it waits before trying again", CL.own == own + 1)
	Run(10)
	check("combat log: then tries again", CL.own == own + 2 and CL.on)
	Leave()
end

-- 22. A reload: a new start of the addon's, not yet confirmed, and the game reading off for a while
do
	Reset(false)
	A.inRaid = true
	CL.ignoreUntil = clock + 10
	Event(A, "PLAYER_ENTERING_WORLD") Run(14)
	check("combat log: the addon's start is made", CL.on and Owner() == "own")
	local own, db = CL.own, A.env.LeatherGearSolidDB
	-- The reload: the same saved data, a new client, the game's reading stale off for forty seconds
	A.gone = true
	for i, c in ipairs(clients) do if c == A then table.remove(clients, i) break end end
	local B = NewClient("Alda", "Stonefield", "Log Guild", 1, roster, db)
	for _, key in ipairs({ "hooksecurefunc", "LoggingCombat", "LoggingChat", "debugstack", "GetCVar", "SetCVar", "IsInGroup", "IsInRaid", "GetInstanceInfo" }) do B.env[key] = A.env[key] end
	B.env.C_ChatInfo.IsLoggingCombat = A.env.C_ChatInfo.IsLoggingCombat
	B.inRaid = true
	CL.shown = false
	A.env.C_Timer.After(40, function() CL.shown = CL.on end)
	Event(B, "ADDON_LOADED", "LeatherGearSolid")
	Event(B, "PLAYER_LOGIN")
	Event(B, "PLAYER_ENTERING_WORLD", false, true)
	Event(B, "GUILD_ROSTER_UPDATE")
	Run(90)
	local state = B.ns.db.logState
	check("combat log: after a reload a stale reading of off makes no second start", CL.on and CL.own == own and state and state.owner == "own" and state.sure == true)
	B.gone = true
	for i, c in ipairs(clients) do if c == B then table.remove(clients, i) break end end
end

check("combat log: the addon never turned on a log that was already on", not CL.doubleStart)
check("combat log: the addon never turned off a log someone else started", not CL.badStop)
check("combat log: no lua errors", not ERRORS)

print("combatlog fails", FAILS or 0)
if not FROM_RUN then os.exit((FAILS or 0) == 0 and not ERRORS and 0 or 1) end
