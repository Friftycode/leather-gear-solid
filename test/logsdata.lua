-- Raid logs: what each pull's record keeps. Run alone (lua test/logsdata.lua) or from test/run.lua.
ROOT = ROOT or (arg and arg[0] and arg[0]:match("^(.*)test/[^/]+$")) or "./"
dofile(ROOT .. "test/mock.lua")
math.randomseed(SEED or 7)

local function check(what, ok, got)
	print((ok and "PASS  " or "FAIL  ") .. what .. ((not ok and got ~= nil) and ("   [" .. tostring(got) .. "]") or ""))
	if not ok then FAILS = (FAILS or 0) + 1 end
end

clients, timers = {}, {}
local GUILD = "Meter Guild"
local roster = { { "Olga Strand", 1, "Warrior" }, { "Mia Berg", 3, "Priest" }, { "Tor Vik", 3, "Mage" }, { "Ulla Ek", 3, "Rogue" } }
local function boot(c)
	Event(c, "ADDON_LOADED", "LeatherGearSolid")
	Event(c, "PLAYER_LOGIN")
	Event(c, "PLAYER_ENTERING_WORLD")
	Event(c, "GUILD_ROSTER_UPDATE")
	return c
end
local A = boot(NewClient("Olga", "Strand", GUILD, 1, roster))
local B = boot(NewClient("Mia", "Berg", GUILD, 3, roster))
Run(40)
local LA, LB = A.ns.Logs, B.ns.Logs

-- The game's damage meter. A session lists sources by meter type: { name, guid, class, total }, with
-- spells = { { id, amount } } and npc = creature id. An enemy's rows = { { who, amount, spell } } are the
-- spells that hit it and who cast them, one combatSpellDetails table a row; bare: that amount is only in
-- combatSpellDetails. detail: the test's own answer for that source's detail.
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
			local list, total = {}, 0
			for _, src in ipairs(s[kind] or {}) do
				list[#list + 1] = { name = src[1], sourceGUID = src[2], classFilename = src[3], totalAmount = src[4], sourceCreatureID = src.npc, deathRecapID = src.recap, deathTimeSeconds = src.at }
				total = total + (src[4] or 0)
			end
			return { combatSources = list, totalAmount = total, maxAmount = 0, durationSeconds = s.dur }
		end,
		GetCombatSessionSourceFromID = function(id, kind, guid, npc)
			for _, src in ipairs(sessions[id] and sessions[id][kind] or {}) do
				if (guid ~= nil and src[2] == guid) or (guid == nil and npc ~= nil and src.npc == npc) then
					if src.detail then return src.detail() end
					local spells = {}
					for _, sp in ipairs(src.spells or {}) do spells[#spells + 1] = { spellID = sp[1], totalAmount = sp[2] } end
					for _, r in ipairs(src.rows or {}) do
						spells[#spells + 1] = { spellID = r[3] or 6603, totalAmount = not r.bare and r[2] or nil,
							combatSpellDetails = { unitName = r[1], isPet = r.pet == true, isMob = false, amount = r[2] } }
					end
					return { combatSpells = spells, totalAmount = src[4] }
				end
			end
			return { combatSpells = {} }
		end,
	}
end

local NAMES = {
	[11567] = "Heroic Strike", [20569] = "Cleave", [11601] = "Revenge", [11581] = "Thunder Clap", [23894] = "Bloodthirst", [20662] = "Execute",
	[6603] = "Auto Attack", [12809] = "Concussion Blow", [1680] = "Whirlwind", [7373] = "Hamstring",
	[10151] = "Fireball", [25306] = "Fireball", [133] = "Fireball", [10181] = "Frostbolt",
	[10917] = "Flash Heal", [10901] = "Power Word: Shield", [6064] = "Heal",
}
A.env.C_Spell = { GetSpellName = function(id) return NAMES[id] end }
local events = {}
for i = 1, 10 do
	events[i] = { timestamp = 100 - (i - 1) * 0.5, spellId = 1302766, amount = 300 + i, overkill = i == 1 and 200 or 0, currentHP = 400 * i, sourceName = "Chillhowl" }
end
A.env.C_DeathRecap = {
	HasRecapEvents = function(id) return id == 81 end,
	GetRecapEvents = function(id) return id == 81 and events or nil end,
	GetRecapMaxHealth = function() return 5000 end,
}

local sessions, last = {}, 0
Meter(A, sessions)
A.inRaid = true
A.env.GetInstanceInfo = function() return "Barrow Deeps", "raid", 14, "Normal", 10, 0, false, 2856 end
Event(A, "PLAYER_ENTERING_WORLD") Run(2)

local function Pull(c, e)
	for _, f in pairs(c.ns.G().logs or {}) do
		if f.e == e then return f end
	end
end
local function Fight(e, name, session, status, wait)
	Event(A, "ENCOUNTER_START", e, name, 14, 10)
	last = last + 1
	sessions[last] = session
	Event(A, "ENCOUNTER_END", e, name, 14, 10, session.kill and 1 or 0, status)
	Run(wait or 5)
	return Pull(A, e)
end
local function Index(o)
	local at = {}
	for i, name in ipairs(o.names) do at[name] = i end
	return at
end
local BLANK = { names = {}, classes = {}, v = { d = {}, h = {}, b = {} }, spells = { d = {}, h = {} }, deaths = {}, boss = {}, heal = {} }

local OLGA, MIA, TOR, ULLA, PUG = "Player-77-0001", "Player-77-0002", "Player-77-0003", "Player-77-0004", "Player-12-0009"
local function Creature(npc) return "Creature-0-1-2-3-4-" .. npc .. "-0" end

-- A kill: ten spells for the warrior, two ranks of Fireball for the mage, two spells nobody can name
-- for the rogue, and the priest's shield in her healing. Two pets and a stranger hit the boss too.
local kill = { dur = 200, kill = true,
	[0] = {
		{ "Olga Strand", OLGA, "WARRIOR", 450000, spells = { { 11567, 90000 }, { 20569, 70000 }, { 11601, 60000 }, { 11581, 50000 }, { 23894, 45000 },
			{ 20662, 40000 }, { 6603, 35000 }, { 12809, 30000 }, { 1680, 20000 }, { 7373, 10000 } } },
		{ "Tor Vik", TOR, "MAGE", 260000, spells = { { 10151, 150000 }, { 25306, 50000 }, { 10181, 60000 } } },
		{ "Pug Person-12", PUG, "MAGE", 100000, spells = { { 133, 100000 } } },
		{ "Ulla Ek", ULLA, "ROGUE", 50000, spells = { { 99001, 30000 }, { 99002, 20000 } } },
	},
	[2] = { { "Mia Berg", MIA, "PRIEST", 150000, spells = { { 10917, 100000 }, { 10901, 30000 }, { 6064, 20000 } } } },
	[4] = { { "Mia Berg", MIA, "PRIEST", 30000, spells = { { 10901, 30000 } } } },
	[9] = { { "Ulla Ek", ULLA, "ROGUE", 0, recap = 81, at = 120 } },
	[10] = {
		{ "Chillhowl", Creature(250060), "", 700000, npc = 250060, rows = { { "Olga Strand", 300000, 11567 }, { "Olga Strand", 50000, 6603 },
			{ "Tor Vik", 195000, 10151 }, { "Tor Vik", 5000, 25306, bare = true }, { "Pug Person-12", 100000, 133 },
			{ "Wolf", 30000, 17253, pet = true }, { "Tor Vik", 15000, 31707, pet = true }, { "Stranger Danger", 20000, 6603 } } },
		{ "Chillhowl Add", Creature(250099), "", 100000, npc = 250099, rows = { { "Olga Strand", 70000, 6603 }, { "Ulla Ek", 30000, 99001 } } },
	},
}
local rec = Fight(3001, "Chillhowl", kill, { { creatureID = 250060, creatureName = "Chillhowl", remainingHealthPercent = 0 } })
local o = rec and LA.Open(rec) or BLANK
local at = Index(o)
local olga, tor, pug, ulla, mia = at["Olga Strand"], at["Tor Vik"], at["Pug Person"], at["Ulla Ek"], at["Mia Berg"]
check("logs data: a kill is recorded with all five players", rec ~= nil and #o.names == 5 and olga and tor and pug and ulla and mia)
check("logs data: damage on the boss by player, from the spells that hit it", olga and o.boss[olga] == 350000 and o.boss[tor] == 200000 and o.boss[pug] == 100000,
	olga and o.boss[olga])
check("logs data: an amount the game gives only in the row's detail counts", tor and o.boss[tor] == 200000)
check("logs data: damage on an add is left out", olga and o.boss[olga] == 350000 and o.boss[ulla] == 0)
local onBoss = 0
for _, amount in pairs(o.boss) do onBoss = onBoss + amount end
check("logs data: a pet's row, whatever name it carries, and a name the record does not hold are skipped", onBoss == 650000 and #o.names == 5, onBoss)
check("logs data: it is kept as one base-36 number a player, in the players' order", rec and type(rec.vb) == "string" and not rec.vb:find("[^0-9a-z,]")
	and select(2, rec.vb:gsub(",", "")) + 1 == #o.names, rec and rec.vb)
check("logs data: the shield's spell in the healing list marks healing as counting absorbs", rec and rec.hb == 1 and mia and o.heal[mia] == 150000 and o.v.b[mia] == 30000)
local own = olga and o.spells.d[olga] or {}
check("logs data: each player's top 6 damage spells are kept, biggest first", #own == 6 and own[1].id == 11567 and own[6].id == 20662 and own[6].amount == 40000, #own)
local fire = tor and o.spells.d[tor] or {}
check("logs data: two ranks of one spell are one row, the amounts added, under the rank that did most", #fire == 2 and fire[1].id == 10151 and fire[1].amount == 200000
	and fire[2].id == 10181, fire[1] and fire[1].id)
check("logs data: spells whose names cannot be read stay apart", ulla and o.spells.d[ulla] and #o.spells.d[ulla] == 2 and o.spells.d[pug][1].id == 133)
check("logs data: healing spells are kept by name too", mia and o.spells.h[mia] and #o.spells.h[mia] == 3)
local death = o.deaths[1]
check("logs data: a death keeps its last 6 hits", death and #death.hits == 6 and death.hits[1].over == 200 and death.hits[6].dt == 2.5, death and #death.hits)
Run(5)
local copy = rec and (B.ns.G().logs or {})[rec.id]
check("logs data: a guildmate gets the damage on the boss and the healing mark with the pull", copy ~= nil and copy.vb == rec.vb and copy.hb == 1
	and LB.Open(copy).boss[olga] == 350000)

-- A wipe the game ended with no list of boss units: the enemy named like the encounter is the boss.
-- The shield is not in the healing list here.
local wipe = { dur = 90,
	[0] = { { "Olga Strand", OLGA, "WARRIOR", 100000, spells = { { 11567, 100000 } } } },
	[2] = { { "Mia Berg", MIA, "PRIEST", 100000, spells = { { 10917, 100000 } } } },
	[4] = { { "Mia Berg", MIA, "PRIEST", 40000, spells = { { 10901, 40000 } } } },
	[10] = {
		{ "Elder Tangleclaw", Creature(250061), "", 90000, npc = 250061, rows = { { "Olga Strand", 90000, 11567 } } },
		{ "Tangleclaw Sapling", Creature(250062), "", 10000, npc = 250062, rows = { { "Olga Strand", 10000, 11567 } } },
	},
}
local named = Fight(3002, "Elder Tangleclaw", wipe, nil)
local n = named and LA.Open(named) or BLANK
local nat = Index(n)
check("logs data: with no boss list from the game, the enemy named like the encounter is the boss", nat["Olga Strand"] and n.boss[nat["Olga Strand"]] == 90000)
check("logs data: shields that are not in the healing list mark healing as leaving absorbs out", named and named.hb == 0)
check("logs data: healing is counted once, absorbs added only where healing leaves them out", nat["Mia Berg"] and n.heal[nat["Mia Berg"]] == 140000
	and n.v.h[nat["Mia Berg"]] == 100000 and mia and o.heal[mia] == 150000)
local sum = LA.Sum({ rec or {}, named or {} })
local sat = Index(sum)
check("logs data: several pulls add up damage on the boss and healing by player", sat["Olga Strand"] and sum.boss[sat["Olga Strand"]] == 440000
	and sum.heal[sat["Mia Berg"]] == 290000 and sum.hasBoss == true)
check("logs data: and keep the meter's own healing and absorbs as they were", sat["Mia Berg"] and sum.v.h[sat["Mia Berg"]] == 250000 and sum.v.b[sat["Mia Berg"]] == 70000
	and sum.v.d[sat["Olga Strand"]] == 550000)

-- A council: two bosses named otherwise than the encounter, one of them listed twice by the meter
local council = { dur = 120,
	[0] = { { "Olga Strand", OLGA, "WARRIOR", 80000, spells = { { 11567, 80000 } } }, { "Tor Vik", TOR, "MAGE", 20000, spells = { { 10151, 20000 } } } },
	[10] = {
		{ "Warden Ash", Creature(250070), "", 40000, npc = 250070, rows = { { "Olga Strand", 40000, 11567 } } },
		{ "Warden Elm", Creature(250071), "", 50000, npc = 250071, rows = { { "Olga Strand", 30000, 11567 }, { "Tor Vik", 20000, 10151 } } },
		{ "Warden Ash", Creature(250070) .. "b", "", 0, npc = 250070 },
		{ "Warden Sapling", Creature(250072), "", 10000, npc = 250072, rows = { { "Olga Strand", 10000, 11567 } } },
	},
}
local wardens = Fight(3005, "The Twin Wardens", council, { { creatureID = 250070, remainingHealthPercent = 0 }, { creatureID = 250071, remainingHealthPercent = 0 } })
local w = wardens and LA.Open(wardens) or BLANK
check("logs data: every boss of a council counts, by the game's list of boss units, each once", w.boss[1] == 70000 and w.boss[2] == 20000, w.boss[1])

-- The boss's detail failing in each way the game might: the pull is kept without the damage on the boss
local function Broken(detail)
	return { dur = 60,
		[0] = { { "Olga Strand", OLGA, "WARRIOR", 80000, spells = { { 11567, 80000 } } } },
		[10] = { { "Gorefang", Creature(250063), "", 80000, npc = 250063, detail = detail } },
	}
end
local GOREFANG = { { creatureID = 250063, creatureName = "Gorefang", remainingHealthPercent = 40 } }
local failed = Fight(3003, "Gorefang", Broken(function() error("the detail call failed") end), GOREFANG)
check("logs data: a detail call that errors leaves the damage on the boss out and keeps the pull", failed ~= nil and failed.vb == nil and failed.hp == 40
	and LA.Open(failed).v.d[1] == 80000 and LA.Pending() == 0 and not ERRORS)
check("logs data: a pull without shields has no healing mark", failed ~= nil and failed.hb == nil)
local junk, kept = { function() return "junk" end, function() return nil end, function() return { combatSpells = "rows" } end, function() return { combatSpells = { 5, 6 } } end }, 0
for i, answer in ipairs(junk) do
	local f = Fight(3010 + i, "Gorefang", Broken(answer), GOREFANG)
	if f and f.vb == nil and LA.Open(f).v.d[1] == 80000 then kept = kept + 1 end
end
check("logs data: a detail call that returns junk does the same", kept == #junk and not ERRORS, kept)

-- The absorbs list failing leaves only the healing mark out
local shieldless = { dur = 60,
	[0] = { { "Olga Strand", OLGA, "WARRIOR", 80000, spells = { { 11567, 80000 } } } },
	[2] = { { "Mia Berg", MIA, "PRIEST", 50000, spells = { { 10901, 50000 } } } },
	[4] = { { "Mia Berg", MIA, "PRIEST", 50000, detail = function() error("the absorbs list failed") end } },
	[10] = { { "Gorefang", Creature(250063), "", 80000, npc = 250063, rows = { { "Olga Strand", 80000, 11567 } } } },
}
local unmarked = Fight(3020, "Gorefang", shieldless, GOREFANG)
check("logs data: an absorbs list that errors leaves the healing mark out and keeps the rest", unmarked ~= nil and unmarked.hb == nil and unmarked.vb ~= nil
	and LA.Open(unmarked).heal[2] == 50000 and LA.Open(unmarked).boss[1] == 80000 and not ERRORS)

-- A boss detail the game keeps hidden holds the pull up only as long as death recaps may
local held = Fight(3030, "Gorefang", Broken(function() return { combatSpells = { secret = true } } end), GOREFANG, 10)
check("logs data: a boss detail the game still hides holds the pull up for a while", held == nil and LA.Pending() == 1)
Run(50)
held = Pull(A, 3030)
check("logs data: then the pull is kept without the damage on the boss", held ~= nil and held.vb == nil and LA.Open(held).v.d[1] == 80000 and LA.Pending() == 0)

-- The meter spells a player otherwise than the guild does: the detail still finds her
A.env.UnitGUID = function(unit) if unit == "player" then return OLGA end end
local spelled = { dur = 60,
	[0] = { { "Olga", OLGA, "WARRIOR", 80000, spells = { { 11567, 80000 } } } },
	[10] = { { "Gorefang", Creature(250063), "", 80000, npc = 250063, rows = { { "Olga", 80000, 11567 } } } },
}
local alias = Fight(3040, "Gorefang", spelled, GOREFANG)
A.env.UnitGUID = nil
local ao = alias and LA.Open(alias) or BLANK
check("logs data: a player the meter spells its own way still gets the damage on the boss", ao.names[1] == "Olga Strand" and ao.boss[1] == 80000)

-- The meter's list shortens her name but the detail gives it whole: still hers
A.env.UnitGUID = function(unit) if unit == "player" then return OLGA end end
local whole = { dur = 60,
	[0] = { { "Olga", OLGA, "WARRIOR", 80000, spells = { { 11567, 80000 } } } },
	[10] = { { "Gorefang", Creature(250063), "", 80000, npc = 250063, rows = { { "Olga Strand-77", 80000, 11567 } } } },
}
local named = Fight(3070, "Gorefang", whole, GOREFANG)
A.env.UnitGUID = nil
local no = named and LA.Open(named) or BLANK
check("logs data: a player named in full in the detail, though the meter shortened her, gets the damage on the boss", no.names[1] == "Olga Strand" and no.boss[1] == 80000)
local shape = A.ns.db.meterShape
check("logs data: how the game names players in an enemy's detail is noted, by field names only", shape ~= nil and shape.matched == 1
	and (shape.detail or ""):find("unitName=string", 1, true) ~= nil and not (shape.detail or ""):find("Olga", 1, true))

-- Trash: no boss, so neither of the new fields
Event(A, "PLAYER_REGEN_DISABLED") Run(1)
last = last + 1
sessions[last] = { dur = 20,
	[0] = { { "Olga Strand", OLGA, "WARRIOR", 30000, spells = { { 11567, 30000 } } } },
	[2] = { { "Mia Berg", MIA, "PRIEST", 5000, spells = { { 10901, 5000 } } } },
	[4] = { { "Mia Berg", MIA, "PRIEST", 5000, spells = { { 10901, 5000 } } } },
	[10] = { { "Gorefang", Creature(250063), "", 30000, npc = 250063, rows = { { "Olga Strand", 30000, 11567 } } } },
}
Event(A, "PLAYER_REGEN_ENABLED") Run(5)
local trash = Pull(A, 0)
check("logs data: trash keeps no damage on the boss and no healing mark", trash ~= nil and trash.vb == nil and trash.hb == nil and LA.Open(trash).heal[2] == 5000)

-- Records put together by hand
local now = A.ns.Now()
local function Job(e, who)
	local job = { e = e, a = now - 900, l = 120, z = "Barrow Deeps", n = "Boss", who = {}, order = {}, taken = {}, deaths = {}, enemies = {} }
	for i, w in ipairs(who) do
		job.who[w[1]] = { class = "M", v = { d = 1000 }, sp = w.sp or {} }
		job.order[i] = w[1]
	end
	return job
end
local function Spells(t)
	local r = LA.Pack(Job(3050, { { "Tor Vik", sp = { d = { [10151] = 30, [25306] = 20, [99001] = 5 } } } }))
	r.t = t
	return LA.Open(r).spells.d[1] or {}
end
local saved = A.env.C_Spell
A.env.C_Spell = { GetSpellInfo = function(id) return NAMES[id] and { name = NAMES[id], iconID = 1 } or nil end }
local byInfo = Spells(now - 1)
A.env.C_Spell, A.env.GetSpellInfo = nil, function(id) return NAMES[id], nil, 1 end
local byOld = Spells(now - 2)
A.env.C_Spell, A.env.GetSpellInfo = saved, nil
check("logs data: ranks are found by C_Spell.GetSpellInfo or the older GetSpellInfo too", #byInfo == 2 and byInfo[1].id == 10151 and byInfo[1].amount == 50
	and #byOld == 2 and byOld[1].amount == 50 and byOld[2].id == 99001)

local crowd = Job(3060, { { "Ulla Ek" } })
for i = 1, 30 do
	local hits = {}
	for h = 1, 8 do hits[h] = { dt = h, spell = 1302766, amount = 2968, over = 0, hp = 50, flags = 1, src = "A Creature Name Forty Letters Long Here" } end
	crowd.deaths[i] = { name = "Ulla Ek", at = i, hits = hits }
end
local packed = LA.Pack(crowd)
packed.t = now - 3
local deaths = LA.Open(packed).deaths
local least = 99
for _, d in ipairs(deaths) do least = math.min(least, #d.hits) end
check("logs data: deaths too many to send whole lose their hits past the fifth first, the oldest first", #deaths == 30 and least == 5
	and #deaths[1].hits == 5 and #deaths[30].hits == 8 and #(packed.x or "") <= 12000 and LA.Clean(packed) ~= nil, #(packed.x or ""))

-- What a guildmate's addon takes
local good = { t = now, by = "Olga Strand", f = 1, a = now - 300, l = 30, z = "Barrow Deeps", e = 1, n = "Boss", p = "Olga Strand;Mia Berg", c = "WI",
	v = { d = "1,2", h = "0,a", b = "0,5" }, vb = "1,0", hb = 0 }
good.id = LA.IdOf(good)
local clean = LA.Clean(good)
check("logs data: a sound record keeps its damage on the boss and its healing mark", clean ~= nil and clean.vb == "1,0" and clean.hb == 0)
local function With(field, value)
	local r = {}
	for k, v in pairs(good) do r[k] = v end
	r[field] = value
	return LA.Clean(r)
end
local fine = true
for _, bad in ipairs({ "1;2", "A,B", "1, 2", "", ("1,"):rep(900), 12, {} }) do
	local r = With("vb", bad)
	fine = fine and r ~= nil and r.vb == nil and r.v.d == "1,2" and r.hb == 0
end
check("logs data: damage on the boss in any other form is dropped, the record kept", fine)
fine = true
for _, bad in ipairs({ 2, -1, 0.5, "1", true }) do
	local r = With("hb", bad)
	fine = fine and r ~= nil and r.hb == nil and r.vb == "1,0"
end
check("logs data: a healing mark other than 0 or 1 is dropped, the record kept", fine)
local old = { t = now, by = "Olga Strand", f = 1, a = now - 400, l = 30, z = "Barrow Deeps", e = 2, n = "Boss", p = "Olga Strand;Mia Berg", c = "WI",
	v = { d = "1,2", h = "a,0", b = "5,0" } }
old.id = LA.IdOf(old)
local before = LA.Open(LA.Clean(old))
local same = next(before.boss) == nil and #before.v.h == 2
for i = 1, 2 do same = same and before.heal[i] == before.v.h[i] end
local alone = LA.Sum({ LA.Clean(old) })
check("logs data: a record from before opens as it did: no damage on the boss, healing as the meter gave it", same and before.heal[1] == 10
	and alone.hasBoss == nil and next(alone.boss) == nil and alone.heal[1] == 10)
-- The same pull from a guildmate who plays in French: one raid, one pull, named in this client's language
local en = { t = now, by = "Olga Strand", f = 1, a = now - 1300, l = 200, z = "Barrow Deeps", m = 2856, e = 3489, n = "Khalith the Dreadspinner", k = 1,
	p = "Olga Strand;Mia Berg", c = "WI", v = { d = "a,b" }, gr = 1 }
en.id = LA.IdOf(en)
local fr = {}
for k, v in pairs(en) do fr[k] = v end
fr.by, fr.z, fr.n, fr.a = "Mia Berg", "Profondeurs de Barrow", "Khalith la Tisseffroi", en.a + 3
fr.id = LA.IdOf(fr)
check("logs data: a pull recorded in two languages is the same pull", LA.SamePull(en, fr))
LA.Receive(fr, "Mia Berg")
LA.Receive(en, "Olga Strand")
local both
for _, r in ipairs(LA.Raids()) do
	for _, f in ipairs(r.fights) do
		if f.e == 3489 then both = both or { raid = r, n = 0 } both.n = both.n + 1 end
	end
end
check("logs data: and shows once, in one raid named in this client's language", both ~= nil and both.n == 1 and both.raid.name == "Barrow Deeps", both and both.raid.name)
check("logs data: a boss is named as this client knows it once it has fought it", LA.BossName({ e = 3001, n = "Chillhow" }) == "Chillhowl" and LA.BossName(fr) == "Khalith la Tisseffroi")

-- Pulls that kept different ranks of one spell, and an older record that kept every rank apart, add up to one row
local function Fired(at, list)
	local parts = {}
	for _, s in ipairs(list) do parts[#parts + 1] = LA.B36(s[1]) .. ":" .. LA.B36(s[2]) end
	local r = { t = now, by = "Olga Strand", f = 1, a = at, l = 30, z = "Barrow Deeps", e = 4, n = "Boss", p = "Tor Vik", c = "M", v = { d = LA.B36(1450) }, sd = "1=" .. table.concat(parts, ",") }
	r.id = LA.IdOf(r)
	return LA.Clean(r)
end
local summed = LA.Sum({ Fired(now - 700, { { 10151, 600 } }), Fired(now - 600, { { 25306, 700 } }), Fired(now - 500, { { 10151, 100 }, { 133, 50 } }) })
local fireRows = summed.spells.d[1] or {}
check("logs data: ranks of one spell from several pulls add up to one row in a sum", #fireRows == 1 and fireRows[1].amount == 1450 and fireRows[1].id == 25306, #fireRows)
-- The page's reading row is for the raid this client is in now
do
	local was = A.inRaid
	A.inRaid = true
	check("logs data: the raid you are in is the one here, by its map where known", A.ns.Logs.Here({ z = "Barrow Deeps", m = 2856 }) and not A.ns.Logs.Here({ z = "Barrow Deeps", m = 2857 })
		and A.ns.Logs.Here({ z = "Barrow Deeps" }) and not A.ns.Logs.Here({ z = "Grim Hold" }))
	A.inRaid = false
	check("logs data: and none is, out of a raid", not A.ns.Logs.Here({ z = "Barrow Deeps", m = 2856 }))
	A.inRaid = was
end
check("logs data: no lua errors", not ERRORS)

print("logsdata fails", FAILS or 0)
if not FROM_RUN then os.exit((FAILS or 0) == 0 and not ERRORS and 0 or 1) end
