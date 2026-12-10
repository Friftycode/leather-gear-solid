local _, ns = ...

local Comm, Store = ns.Comm, ns.Store
local Logs = {}
ns.Logs = Logs

-- Forever gives addons no combat log events, only the game's own damage meter, and only once a fight is
-- over: until the server closes a fight every number in it is secret.
local DAY = 86400
local KEEP_DAYS, CATCH_DAYS, MAX_FIGHTS = 14, 7, 300
local TOP_SPELLS, TOP_AVOIDED, TOP_TAKEN, TOP_ENEMIES, RECAP_HITS, MAX_PLAYERS = 5, 3, 12, 6, 5, 48
-- How long a fight's numbers are waited for once the game lets addons read, and how long its death
-- recaps may hold it up
local READ_FOR, RECAP_FOR = 300, 45
-- Copies of one boss pull start and end this close together; copies of one visit's trash start within
-- ten minutes or were last changed within two
local SAME_PULL, SAME_VISIT = 45, 600
-- The first version that records and shares logs: an older addon is never picked to share
ns.LOGS_SINCE = "2026.12.11.31"

local T = Enum and Enum.DamageMeterType or {}
local DEATHS, ENEMIES = T.Deaths or 9, T.EnemyDamageTaken or 10
local TAKEN, AVOIDABLE = T.DamageTaken or 7, T.AvoidableDamageTaken or 8
-- Each player's totals, by the key a record keeps them under. spells: the key of the per-spell lists.
local KINDS = {
	{ key = "d", type = T.DamageDone or 0, spells = "sd", top = TOP_SPELLS },
	{ key = "h", type = T.HealingDone or 2, spells = "sh", top = TOP_SPELLS },
	{ key = "b", type = T.Absorbs or 4 },
	{ key = "i", type = T.Interrupts or 5 },
	{ key = "x", type = T.Dispels or 6 },
	{ key = "t", type = TAKEN },
	{ key = "v", type = AVOIDABLE, spells = "sv", top = TOP_AVOIDED },
}
Logs.KINDS = KINDS

local CLASS = { WARRIOR = "W", PALADIN = "P", HUNTER = "H", ROGUE = "R", PRIEST = "I", SHAMAN = "S", MAGE = "M", WARLOCK = "L", DRUID = "D" }
local CLASS_OF = {}
for file, code in pairs(CLASS) do CLASS_OF[code] = file end
Logs.CLASS_OF = CLASS_OF

-- Numbers go as base 36 inside packed text, far shorter on the wire than a table of numbers
local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"
local function B36(n)
	n = tonumber(n) or 0
	if n ~= n or n < 0.5 then return "0" end
	n = math.floor(math.min(n, 1e15) + 0.5)
	local out = {}
	while n > 0 do
		local d = n % 36
		out[#out + 1] = DIGITS:sub(d + 1, d + 1)
		n = (n - d) / 36
	end
	return string.reverse(table.concat(out))
end
local function N(s)
	return tonumber(s or "", 36) or 0
end
Logs.B36, Logs.N = B36, N

local function Tag(text)
	local h = 5381
	for i = 1, #text do h = (h * 33 + text:byte(i)) % 1679616 end
	return B36(h)
end

-- A record's id: its start and its recorder, so nobody else can send one under it
local function IdOf(f)
	return (f.e == 0 and "t" or "") .. B36(f.a) .. "-" .. Tag(f.by)
end

-- Packed lists use ; , / : and = between fields, so names and words lose them
local function Plain(text, limit)
	if type(text) ~= "string" or ns.IsSecret(text) then return "" end
	text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("[;,/:=|%c]", " "):match("^%s*(.-)%s*$")
	if #text > (limit or 48) then text = text:sub(1, limit or 48):gsub("[\192-\255][\128-\191]*$", "") end
	return text
end

local NOT_READY = "not ready"
local function Check(v)
	if ns.IsSecret(v) or (type(v) == "table" and issecrettable and issecrettable(v)) then error(NOT_READY, 0) end
	return v
end
local function Num(v)
	v = tonumber(Check(v)) or 0
	if v ~= v or v < 0 or v == math.huge then return 0 end
	return v
end

local function Meter()
	local M = C_DamageMeter
	if type(M) == "table" and type(M.GetAvailableCombatSessions) == "function" and type(M.GetCombatSessionFromID) == "function" then return M end
end
function Logs.Available()
	return Meter() ~= nil
end

local function Zone()
	if type(GetInstanceInfo) ~= "function" then return nil end
	local name, _, difficulty, _, size, _, _, map = GetInstanceInfo()
	if type(name) ~= "string" or ns.IsSecret(name) then return nil end
	return name, tonumber(difficulty), tonumber(size), tonumber(map)
end

local function InRaidZone()
	if type(IsInInstance) ~= "function" then return false end
	local inside, kind = IsInInstance()
	return inside == true and kind == "raid"
end

local function RaidKey()
	if not InRaidZone() then return nil end
	local zone, _, _, map = Zone()
	return (zone or "?") .. ":" .. (map or 0)
end

-- The meter's numbers stay secret while the game counts the fight as going on
local function Locked()
	if type(InCombatLockdown) == "function" and InCombatLockdown() then return true end
	if type(IsEncounterInProgress) == "function" and IsEncounterInProgress() then return true end
	local R, E = C_RestrictedActions, Enum and Enum.AddOnRestrictionType
	if type(R) == "table" and type(R.GetAddOnRestrictionState) == "function" and E and E.Combat then
		local ok, state = pcall(R.GetAddOnRestrictionState, E.Combat)
		if ok and type(state) == "number" and not ns.IsSecret(state) and state > 0 then return true end
	end
	return false
end

local function Units()
	local out, n = { "player" }, type(GetNumGroupMembers) == "function" and GetNumGroupMembers() or 0
	if IsInRaid and IsInRaid() then
		for i = 1, n do out[#out + 1] = "raid" .. i end
	else
		for i = 1, n - 1 do out[#out + 1] = "party" .. i end
	end
	return out
end

local function UnitFull(unit)
	local first, surname = UnitName(unit)
	if type(first) ~= "string" or first == "" or ns.IsSecret(first) or ns.IsSecret(surname) then return nil end
	return (type(surname) == "string" and surname ~= "") and (first .. " " .. surname) or first
end

-- The group by game id, so the meter's names match the guild's
local function Members(into)
	into = into or {}
	if type(UnitGUID) ~= "function" then return into end
	for _, unit in ipairs(Units()) do
		local guid, name = UnitGUID(unit), UnitFull(unit)
		if type(guid) == "string" and not ns.IsSecret(guid) and name then
			local _, file = UnitClass(unit)
			into[guid] = { name = name, class = type(file) == "string" and not ns.IsSecret(file) and CLASS[file] or nil }
		end
	end
	return into
end

-- Group members whose addon records and shares logs, ourselves included
local function Records(name)
	if name == ns.Me() then return true end
	local m, g = ns.roster[name], ns.G()
	local peer = g and g.peers and g.peers[name]
	return m ~= nil and m.online == true and peer ~= nil and ns.VersionDay(peer.v) ~= nil and not ns.VersionOlder(peer.v, ns.LOGS_SINCE)
end

local function Recorders()
	local out = {}
	for _, unit in ipairs(Units()) do
		local name = UnitFull(unit)
		if name and Records(name) then out[name] = unit end
	end
	return out
end

-- A guild raid, as against guildmates who join another guild's raid: a guild member leads it, or at
-- least a third of the group is from the guild. A guild raid with pugs in it is still one.
local GUILD_SHARE = 1 / 3
local guildRaid = true
local function GuildGroup()
	if not (IsInGroup and IsInGroup()) or not ns.rosterReady then return true end
	local seen, total, ours, lead = {}, 0, 0, false
	for _, unit in ipairs(Units()) do
		local name = UnitFull(unit)
		if name and not seen[name] then
			seen[name] = true
			total = total + 1
			if name == ns.Me() or ns.roster[name] then
				ours = ours + 1
				local leads = type(UnitIsGroupLeader) == "function" and UnitIsGroupLeader(unit)
				if not ns.IsSecret(leads) and leads == true then lead = true end
			end
		end
	end
	-- Most names hidden, as in a fight: the last answer stands
	local size = type(GetNumGroupMembers) == "function" and GetNumGroupMembers() or total
	if total * 2 < size then return nil end
	return lead or ours >= total * GUILD_SHARE
end
function Logs.GuildRaid()
	local now = GuildGroup()
	if now ~= nil then guildRaid = now end
	return guildRaid
end

-- How many in the group run the addon at all, for the page
local function WithAddon()
	local names, n = {}, 0
	for _, unit in ipairs(Units()) do
		local name = UnitFull(unit)
		local m = name and ns.roster[name]
		if name and not names[name] and (name == ns.Me() or (m and m.online and ns.HasAddon(name))) then
			names[name] = true
			n = n + 1
		end
	end
	return math.max(1, n)
end

local function G()
	local g = ns.G()
	if g then
		g.logs = g.logs or {}
		g.logShared = g.logShared or {}
	end
	return g
end

-- What the meter holds, oldest first, and whether every id could be read
local function Sessions()
	local M = Meter()
	local out = {}
	if not M then return out, false end
	local ok, list = pcall(M.GetAvailableCombatSessions)
	if not ok or type(list) ~= "table" or ns.IsSecret(list) then return out, false end
	local readable = true
	for _, s in ipairs(list) do
		local id = type(s) == "table" and s.sessionID
		if type(id) == "number" and not ns.IsSecret(id) then
			out[#out + 1] = { id = id, dur = not ns.IsSecret(s.durationSeconds) and tonumber(s.durationSeconds) or nil }
		else
			readable = false
		end
	end
	table.sort(out, function(a, b) return a.id < b.id end)
	return out, readable
end

local function Newest()
	local list, readable = Sessions()
	return list[#list] and list[#list].id or nil, readable
end

local function Empty(job)
	job.who, job.order, job.taken, job.deaths, job.enemies = {}, {}, {}, {}, {}
	return job
end

-- A player in the meter, under their guild name. A name the game hides is left out.
local function Player(job, src)
	local guid = src.sourceGUID
	if ns.IsSecret(guid) or type(guid) ~= "string" or not guid:find("^Player") then return nil end
	local known = job.guids and job.guids[guid]
	local name = known and known.name or Plain(ns.Short(src.name), 48)
	if name == "" then return nil end
	local p = job.who[name]
	if not p then
		if #job.order >= MAX_PLAYERS then return nil end
		local file = src.classFilename
		p = { v = {}, sp = {}, class = (known and known.class) or (type(file) == "string" and not ns.IsSecret(file) and CLASS[file]) or "?" }
		job.who[name] = p
		job.order[#job.order + 1] = name
	end
	return p, name
end

local function SourceSpells(M, sid, kind, src)
	if type(M.GetCombatSessionSourceFromID) ~= "function" then return {} end
	local detail = Check(M.GetCombatSessionSourceFromID(sid, kind, src.sourceGUID, src.sourceCreatureID))
	if type(detail) ~= "table" then return {} end
	local spells = Check(detail.combatSpells)
	return type(spells) == "table" and spells or {}
end

-- Up to RECAP_HITS hits before a death, newest first, as the game's death recap gives them
local function Recap(id)
	local R = C_DeathRecap
	id = tonumber(Check(id))
	if not id or id <= 0 or type(R) ~= "table" or type(R.GetRecapEvents) ~= "function" then return nil end
	if type(R.HasRecapEvents) == "function" and not Check(R.HasRecapEvents(id)) then return nil end
	local events = Check(R.GetRecapEvents(id))
	if type(events) ~= "table" or not events[1] then return nil end
	local max = type(R.GetRecapMaxHealth) == "function" and Num(R.GetRecapMaxHealth(id)) or 0
	local last = Num(Check(events[1]).timestamp)
	local hits = {}
	for i = 1, math.min(#events, RECAP_HITS) do
		local e = Check(events[i])
		local hp = max > 0 and math.floor(math.min(Num(e.currentHP) / max, 1) * 100 + 0.5) or nil
		local flags = (Check(e.avoidable) == true and 1 or 0) + (Check(e.deadly) == true and 2 or 0)
		local spell, src = Num(e.spellId), Plain(Check(e.sourceName), 40)
		local world = Check(e.environmentalType)
		if spell == 0 and type(world) == "string" and world ~= "" then
			src, flags = Plain(world, 40), flags + 4
		elseif spell == 0 then
			spell = 6603
		end
		hits[i] = { dt = math.max(0, last - Num(e.timestamp)), spell = spell, amount = Num(e.amount), over = Num(e.overkill), hp = hp, flags = flags, src = src }
	end
	return hits
end

-- Adds one meter session to a fight. at: seconds into the fight the session started. recaps: whether a
-- death recap the game still hides holds up the whole read.
local function ReadSession(job, sid, at, recaps)
	local M = Meter()
	local spells = job.e ~= 0
	for _, kind in ipairs(KINDS) do
		local s = Check(M.GetCombatSessionFromID(sid, kind.type))
		if type(s) == "table" then Num(s.totalAmount) end
		for _, src in ipairs(type(s) == "table" and Check(s.combatSources) or {}) do
			src = Check(src)
			local p = Player(job, src)
			if p then
				local amount = Num(src.totalAmount)
				p.v[kind.key] = (p.v[kind.key] or 0) + amount
				if kind.spells and amount > 0 and spells then
					local list = p.sp[kind.key] or {}
					p.sp[kind.key] = list
					for _, sp in ipairs(SourceSpells(M, sid, kind.type, src)) do
						sp = Check(sp)
						local id = Num(sp.spellID)
						list[id] = (list[id] or 0) + Num(sp.totalAmount)
					end
				end
				if kind.type == TAKEN and amount > 0 and spells then
					for _, sp in ipairs(SourceSpells(M, sid, TAKEN, src)) do
						sp = Check(sp)
						local id = Num(sp.spellID)
						local t = job.taken[id] or { amount = 0 }
						job.taken[id] = t
						t.amount = t.amount + Num(sp.totalAmount)
						if Check(sp.isAvoidable) == true then t.avoid = true end
						if Check(sp.isDeadly) == true then t.deadly = true end
					end
				end
			end
		end
	end
	local deaths = Check(M.GetCombatSessionFromID(sid, DEATHS))
	for _, src in ipairs(type(deaths) == "table" and Check(deaths.combatSources) or {}) do
		src = Check(src)
		local p, name = Player(job, src)
		if p then
			local hits
			if recaps then
				hits = Recap(src.deathRecapID)
			else
				local ok, got = pcall(Recap, src.deathRecapID)
				hits = ok and got or nil
			end
			job.deaths[#job.deaths + 1] = { name = name, at = at + Num(src.deathTimeSeconds), hits = hits }
		end
	end
	local enemies = Check(M.GetCombatSessionFromID(sid, ENEMIES))
	for _, src in ipairs(type(enemies) == "table" and Check(enemies.combatSources) or {}) do
		src = Check(src)
		local name = Plain(Check(src.name), 40)
		if name ~= "" then
			local e = job.enemies[name] or { amount = 0 }
			job.enemies[name] = e
			e.amount = e.amount + Num(src.totalAmount)
		end
	end
end

local function Top(map, n)
	local list = {}
	for id, amount in pairs(map) do
		if amount > 0 then list[#list + 1] = { id, amount } end
	end
	table.sort(list, function(a, b)
		if a[2] ~= b[2] then return a[2] > b[2] end
		return tostring(a[1]) < tostring(b[1])
	end)
	for i = #list, n + 1, -1 do list[i] = nil end
	return list
end

-- What a guildmate's addon accepts: the recorder keeps to it too, so nothing it sends is refused
local LIMITS = { p = 2400, c = 80, sd = 9000, sh = 9000, sv = 3000, ta = 1200, x = 12000, en = 600 }

-- Deaths with their last hits, newest kept whole: the oldest lose their hits first, then go
local function PackDeaths(job, index)
	table.sort(job.deaths, function(a, b) return a.at < b.at end)
	local entries = {}
	for _, d in ipairs(job.deaths) do
		if index[d.name] then
			local head = index[d.name] .. "," .. B36(d.at * 10)
			local parts = { head }
			for _, h in ipairs(d.hits or {}) do
				parts[#parts + 1] = table.concat({ B36(h.dt * 10), B36(h.spell), B36(h.amount), B36(h.over), h.hp and B36(h.hp) or "", B36(h.flags), h.src or "" }, ",")
			end
			entries[#entries + 1] = { head = head, full = table.concat(parts, "/") }
		end
	end
	local function Size()
		local n = 0
		for _, e in ipairs(entries) do n = n + #(e.cut and e.head or e.full) + 1 end
		return n
	end
	local room = LIMITS.x - 400
	local i = 1
	while Size() > room and entries[i] do
		entries[i].cut = true
		i = i + 1
	end
	while Size() > room and entries[1] do table.remove(entries, 1) end
	local x = {}
	for _, e in ipairs(entries) do x[#x + 1] = e.cut and e.head or e.full end
	return x[1] and table.concat(x, ";") or nil
end

-- The record a fight is kept and sent as: plain fields, and packed text for the lists
local function Pack(job)
	local names, classes = {}, {}
	for i, name in ipairs(job.order) do
		names[i], classes[i] = name, job.who[name].class
	end
	local v, packed = {}, {}
	for _, kind in ipairs(KINDS) do
		local list, any = {}, false
		for i, name in ipairs(job.order) do
			local amount = job.who[name].v[kind.key] or 0
			list[i] = B36(amount)
			if amount > 0 then any = true end
		end
		if any then v[kind.key] = table.concat(list, ",") end
		if kind.spells then
			local entries = {}
			for i, name in ipairs(job.order) do
				local sp = job.who[name].sp[kind.key]
				if sp then
					local parts = {}
					for _, s in ipairs(Top(sp, kind.top)) do parts[#parts + 1] = B36(s[1]) .. ":" .. B36(s[2]) end
					if parts[1] then entries[#entries + 1] = i .. "=" .. table.concat(parts, ",") end
				end
			end
			if entries[1] then packed[kind.spells] = table.concat(entries, ";") end
		end
	end
	local taken = {}
	for id, t in pairs(job.taken) do taken[id] = t.amount end
	local ta = {}
	for _, s in ipairs(Top(taken, TOP_TAKEN)) do
		local t = job.taken[s[1]]
		ta[#ta + 1] = B36(s[1]) .. ":" .. B36(s[2]) .. ":" .. ((t.avoid and 1 or 0) + (t.deadly and 2 or 0))
	end
	local index = {}
	for i, name in ipairs(job.order) do index[name] = i end
	local amounts = {}
	for name, e in pairs(job.enemies) do amounts[name] = e.amount end
	local en = {}
	for _, e in ipairs(Top(amounts, TOP_ENEMIES)) do en[#en + 1] = e[1] .. ":" .. B36(e[2]) end
	local record = {
		by = ns.Me(), f = 1, gr = 1,
		a = job.a, l = math.floor((job.l or 0) + 0.5), z = job.z or "?", m = job.m, e = job.e, n = job.n, dd = job.d, s = job.s,
		k = job.k, hp = job.hp, np = job.np, w = job.w,
		p = table.concat(names, ";"), c = table.concat(classes), v = v,
		sd = packed.sd, sh = packed.sh, sv = packed.sv,
		ta = ta[1] and table.concat(ta, ";") or nil,
		x = PackDeaths(job, index),
		en = en[1] and table.concat(en, ";") or nil,
	}
	record.id = IdOf(record)
	return record
end

-- Logs check what they hold, so a changed addon cannot fill everyone's saved data with junk or draw
-- with the game's escape codes
local function Clean(raw)
	if type(raw) ~= "table" or raw.f ~= 1 then return nil end
	local now = ns.Now()
	local ok = type(raw.by) == "string" and #raw.by <= 48
		and type(raw.t) == "number" and raw.t < now + 60
		and type(raw.a) == "number" and raw.a > now - KEEP_DAYS * DAY and raw.a < now + 60
		and type(raw.l) == "number" and raw.l >= 0 and raw.l < DAY
		and type(raw.z) == "string" and #raw.z <= 60
		and type(raw.e) == "number" and raw.e >= 0 and raw.e < 1e9 and raw.e == math.floor(raw.e)
		and type(raw.n) == "string" and #raw.n <= 80
		and (raw.k == nil or raw.k == 0 or raw.k == 1)
		and (raw.hp == nil or (type(raw.hp) == "number" and raw.hp >= 0 and raw.hp <= 100))
		and type(raw.p) == "string" and type(raw.c) == "string"
		and (raw.v == nil or type(raw.v) == "table")
		and raw.id == IdOf(raw)
	if not ok then return nil end
	for key, limit in pairs(LIMITS) do
		if raw[key] ~= nil and (type(raw[key]) ~= "string" or #raw[key] > limit) then return nil end
	end
	for _, key in ipairs({ "by", "z", "n", "p", "x", "en" }) do
		if raw[key] and raw[key]:find("[|%c]") then return nil end
	end
	local v = {}
	for _, kind in ipairs(KINDS) do
		local s = raw.v and raw.v[kind.key]
		if s ~= nil then
			if type(s) ~= "string" or #s > 1600 or s:find("[^%w,]") then return nil end
			v[kind.key] = s
		end
	end
	local function Count(x) return type(x) == "number" and x == x and x >= 0 and x < 1e9 and x or nil end
	return {
		id = raw.id, t = raw.t, by = raw.by, f = 1, a = raw.a, l = raw.l, z = raw.z, m = Count(raw.m), e = raw.e, n = raw.n,
		dd = Count(raw.dd), s = Count(raw.s), k = raw.k, hp = raw.hp, np = Count(raw.np), w = Count(raw.w),
		p = raw.p, c = raw.c, v = v, sd = raw.sd, sh = raw.sh, sv = raw.sv, ta = raw.ta, x = raw.x, en = raw.en,
		gr = raw.gr == 1 and 1 or nil,
	}
end
Logs.Clean = Clean

local nameSets = setmetatable({}, { __mode = "k" })
local function NameSet(f)
	local s = nameSets[f]
	if s then return s end
	s = {}
	for name in (f.p or ""):gmatch("[^;]+") do s[name] = true end
	nameSets[f] = s
	return s
end

-- At least half of the smaller group in both: the same raid group
local function Overlap(a, b)
	local both, na, nb = 0, 0, 0
	for _ in pairs(a) do na = na + 1 end
	for name in pairs(b) do
		nb = nb + 1
		if a[name] then both = both + 1 end
	end
	local small = math.min(na, nb)
	return small == 0 or both * 2 >= small
end

local function Players(f)
	local n = 0
	for _ in (f.p or ""):gmatch("[^;]+") do n = n + 1 end
	return n
end

local function Total(f)
	local sum = 0
	for n in ((f.v and f.v.d) or ""):gmatch("[^,]+") do sum = sum + N(n) end
	return sum
end

-- Two copies of one pull: the same boss and result, in the same place, for the same group, started and
-- ended together. Trash: the same visit.
local function SamePull(a, b)
	if a.z ~= b.z or (a.e == 0) ~= (b.e == 0) or not Overlap(NameSet(a), NameSet(b)) then return false end
	if a.e == 0 then return math.abs(a.a - b.a) < SAME_VISIT or math.abs((a.t or 0) - (b.t or 0)) < 120 end
	return a.e == b.e and a.k == b.k and math.abs(a.a - b.a) <= SAME_PULL
		and math.abs((a.a + (a.l or 0)) - (b.a + (b.l or 0))) <= SAME_PULL
end

local version = 0
local function Prune(g)
	local now, list, removed = ns.Now(), {}, false
	for id, f in pairs(g.logs) do
		if type(f) ~= "table" or type(f.a) ~= "number" or f.a < now - KEEP_DAYS * DAY then
			g.logs[id], removed = nil, true
		else
			list[#list + 1] = f
		end
	end
	if #list > MAX_FIGHTS then
		table.sort(list, function(a, b) return a.a < b.a end)
		for i = 1, #list - MAX_FIGHTS do g.logs[list[i].id] = nil end
		removed = true
	end
	for id in pairs(g.logShared) do
		if not g.logs[id] then g.logShared[id] = nil end
	end
	if removed then version = version + 1 end
end

-- A boss's full health, until a kill shows it: Onyxia's is from the combat log's own health figures
local BOSS_HEALTH = { [1084] = 6044247 }
-- Where a boss's phases change, by health left
local PHASES = { [1084] = { 65, 40 } }

local function BossDamage(f)
	for entry in (f.en or ""):gmatch("[^;]+") do
		local name, amount = entry:match("^(.-):(%w+)$")
		if name and name == f.n then return N(amount) end
	end
end

-- A kill's damage on the boss is its full health, for the wipes before and after it
local function Learn(g, record)
	if record.k ~= 1 or record.e == 0 then return end
	local damage = BossDamage(record)
	if not damage or damage <= 0 then return end
	g.logMax = g.logMax or {}
	g.logMax[record.e] = math.floor(damage)
end

function Logs.BossHealth(e)
	local g = ns.G()
	return g and g.logMax and g.logMax[e] or BOSS_HEALTH[e]
end

-- Health left at the end of a pull, as a percent: what the game gave, else full health less the damage
-- the boss took. nil when neither is known.
function Logs.BossLeft(f)
	if not f or f.e == 0 then return nil end
	if f.k == 1 then return 0 end
	if f.hp then return f.hp end
	local max, damage = Logs.BossHealth(f.e), BossDamage(f)
	if not max or max <= 0 or not damage then return nil end
	return math.max(0, math.min(100, (1 - damage / max) * 100))
end

function Logs.Phases(e)
	return PHASES[e]
end

function Logs.Phase(e, left)
	local marks = PHASES[e]
	if not marks or not left then return nil end
	local phase = 1
	for _, mark in ipairs(marks) do
		if left < mark then phase = phase + 1 end
	end
	return phase
end

local function Keep(g, record)
	g.logs[record.id] = record
	Learn(g, record)
	Prune(g)
	version = version + 1
	ns.Fire("LOGS")
end

-- Another recorder's copy of this pull that has at least as many players
local function Fuller(g, record)
	for _, f in pairs(g.logs) do
		if f ~= record and f.by ~= record.by and SamePull(f, record) and Players(f) >= Players(record) then return f end
	end
end

-- Sending. Logs go under a prefix of their own: the server counts messages per prefix, so a log being
-- sent never holds up loot or awards. New pulls go before answers to a guildmate catching up.
local PREFIX, BURST, MAX_SIZE = "LGSolidLogs", 10, 60000
local RETRY = { [3] = true, [8] = true, [9] = true, [11] = true }
local queues = { {}, {} }
local sending, tokens, lastFill, holdUntil, failures, pump = nil, BURST, 0, 0, 0, nil
local heardAt = {}

local function Message(m)
	m.p = ns.PROTOCOL
	return Comm.Split(Comm.Encode(m))
end

local function Next()
	for _, q in ipairs(queues) do
		while q[1] do
			local item = q[1]
			if type(item) == "table" then return table.remove(q, 1) end
			local ok, parts = pcall(item)
			if ok and type(parts) == "table" and parts[1] then return parts end
			table.remove(q, 1)
			if not ok then geterrorhandler()(parts) end
		end
	end
end

local function Pump()
	local lock = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
	local now = GetTime()
	if now < holdUntil or (lock and lock()) then return end
	tokens = math.min(BURST, tokens + (now - lastFill))
	lastFill = now
	while tokens >= 1 do
		sending = sending or Next()
		if not sending then break end
		local ok, result = pcall(C_ChatInfo.SendAddonMessage, PREFIX, sending[1], "GUILD")
		if not ok or RETRY[result] then
			-- Throttled, or a boss fight: keep it and wait longer each time
			failures = math.min(failures + 1, 30)
			holdUntil, tokens = now + failures, 0
			return
		end
		failures = 0
		table.remove(sending, 1)
		tokens = tokens - 1
		if not sending[1] then sending = nil end
	end
	if not sending and not queues[1][1] and not queues[2][1] and pump then
		pump:Cancel()
		pump = nil
	end
end

local function Queue(line, item)
	if not IsInGuild() or not (C_ChatInfo and C_ChatInfo.SendAddonMessage) or #queues[line] > 200 then return false end
	queues[line][#queues[line] + 1] = item
	if not pump then pump = C_Timer.NewTicker(0.5, Pump) end
	Pump()
	return true
end

function Logs.Waiting()
	local n = sending and #sending or 0
	for _, q in ipairs(queues) do n = n + #q end
	return n
end

local function Send(g, record)
	if not Queue(1, Message({ k = "GF", f = record })) then return end
	g.logShared[record.id] = true
	heardAt[record.id] = GetTime()
end

-- Sharing. Everyone in the group records; the raid leader's addon, or else the first name in order,
-- sends each pull, so it goes out once. Who that is gets settled while the group is still together.
function Logs.Sharer()
	local me = ns.Me()
	if not (IsInGroup and IsInGroup()) then return me end
	local list = {}
	for name, unit in pairs(Recorders()) do
		if type(UnitIsGroupLeader) == "function" and UnitIsGroupLeader(unit) then return name end
		list[#list + 1] = name
	end
	table.sort(list)
	return list[1] or me
end

-- Our place in line to send in the sharer's stead, so backups do not all go at once
local function Rank(sharer)
	local list = {}
	for name in pairs(Recorders()) do
		if name ~= sharer then list[#list + 1] = name end
	end
	table.sort(list)
	for i, name in ipairs(list) do
		if name == ns.Me() then return i - 1 end
	end
	return 0
end

-- Ours to send if we are the sharer. Otherwise we wait our turn and send only if no copy at least as
-- full has reached us: the sharer may have left, reloaded or missed the pull.
local BACKUP_AFTER, BACKUP_STEP = 150, 75
local function Blocked()
	local lock = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
	return (lock and lock()) or (type(IsEncounterInProgress) == "function" and IsEncounterInProgress()) or false
end
local function Offer(g, record, sharer, rank)
	if (sharer or Logs.Sharer()) == ns.Me() then return Send(g, record) end
	local function Check()
		local now = G()
		local mine = now and now.logs[record.id]
		if not mine or now.logShared[mine.id] or Fuller(now, mine) then return end
		-- The sharer's copy may be waiting out a boss fight too: look again once it is over
		if Blocked() then return ns.After(30 + math.random() * 10, Check) end
		Send(now, mine)
	end
	ns.After(BACKUP_AFTER + (rank or 0) * BACKUP_STEP + math.random() * 20, Check)
end

-- Recording
local fight -- the boss fight going on
local trash -- this visit's trash, all its pulls in one record
local seen, rebase = 0, false -- the newest meter session taken in; rebase: where it stands was never read
local jobs = {} -- fights waiting for their numbers
local ticker
-- false until the first look after loading, so a login outside a raid still sends the last visit's trash
local visit = false

local function Unseen(upto)
	local list = Sessions()
	-- The meter was reset: its numbering starts again
	if list[#list] and list[#list].id < seen then seen = 0 end
	local out = {}
	for _, s in ipairs(list) do
		if s.id > seen and (not upto or s.id <= upto) then out[#out + 1] = s end
	end
	return out
end

local function Finish(job)
	local g = G()
	if not g then return end
	local record = Pack(job)
	record.t = ns.Now()
	-- Never kept in a form guildmates would refuse
	if not Clean(record) then record.x, record.sd, record.sh, record.sv, record.ta, record.en = nil, nil, nil, nil, nil, nil end
	if not Clean(record) then return end
	-- A copy at least as full from someone else came first
	if job.sharer ~= ns.Me() and Fuller(g, record) then return end
	Keep(g, record)
	-- Our meter lost part of the pull, as when another addon reset it: wait for a fuller copy
	local partial = job.reset or ((job.size or 0) >= 5 and #job.order < job.size * 0.75)
	Offer(g, record, partial and "" or job.sharer, job.rank)
end

-- The open visit's trash ids are saved, so a logout, a reload or a crash in the raid still sends them
local function SaveVisit()
	if not visit or not trash or not trash.id then return end
	local v = ns.db.logVisit
	if type(v) ~= "table" or v.key ~= visit then
		v = { key = visit, ids = {} }
		ns.db.logVisit = v
	end
	v.sharer, v.rank = trash.sharer, trash.rank
	for _, id in ipairs(v.ids) do
		if id == trash.id then return end
	end
	v.ids[#v.ids + 1] = trash.id
end

local function AddTrash(job)
	if not trash then return end
	trash.np = (trash.np or 0) + 1
	for _, name in ipairs(job.order) do
		local from, into = job.who[name], trash.who[name]
		if not into and #trash.order < MAX_PLAYERS then
			into = { v = {}, sp = {}, class = from.class }
			trash.who[name] = into
			trash.order[#trash.order + 1] = name
		end
		if into then
			for k, amount in pairs(from.v) do into.v[k] = (into.v[k] or 0) + amount end
		end
	end
	for _, d in ipairs(job.deaths) do
		d.at = (job.a - trash.a) + d.at
		trash.deaths[#trash.deaths + 1] = d
	end
	for name, e in pairs(job.enemies) do
		local into = trash.enemies[name] or { amount = 0 }
		trash.enemies[name] = into
		into.amount = into.amount + e.amount
	end
	trash.l = (trash.l or 0) + (job.l or 0)
	local g = G()
	if not g then return end
	local record = Pack(trash)
	record.t = ns.Now()
	if not Clean(record) then record.x = nil end
	if not Clean(record) then return end
	Keep(g, record)
	trash.id = record.id
	SaveVisit()
end

-- Reads the oldest waiting fight once the game lets addons read it
local function Work()
	local job = jobs[1]
	if not job then
		if ticker then ticker:Cancel() ticker = nil end
		return
	end
	local meter = Meter()
	if meter and Locked() then return end
	local now = GetTime()
	job.tried = job.tried or now
	local sessions = meter and Unseen(job.last) or {}
	if rebase and sessions[1] then
		-- Where the meter stood was never read: only the newest session is this fight's
		sessions = { sessions[#sessions] }
	elseif not job.last and sessions[2] then
		-- The bound could not be read: sessions from the oldest until they cover the fight
		local keep, sum = {}, 0
		for _, s in ipairs(sessions) do
			keep[#keep + 1] = s
			sum = sum + (s.dur or 0)
			if not job.boss or sum >= (job.l or 0) - 5 then break end
		end
		sessions = keep
	end
	Empty(job)
	local ok, err = pcall(function()
		local at = 0
		for _, s in ipairs(sessions) do
			ReadSession(job, s.id, at, now - job.tried < RECAP_FOR)
			at = at + (s.dur or 0)
		end
	end)
	if not ok and err == NOT_READY and now - job.tried < READ_FOR then return end
	table.remove(jobs, 1)
	if sessions[1] then rebase = false end
	if not ok then
		if err ~= NOT_READY then geterrorhandler()(err) end
		Empty(job)
	end
	if sessions[1] then seen = math.max(seen, sessions[#sessions].id) end
	if job.boss then
		Finish(job)
	elseif ok and sessions[1] then
		AddTrash(job)
	end
	return Work()
end

local function Push(job)
	jobs[#jobs + 1] = job
	if not ticker then ticker = C_Timer.NewTicker(2, Work) end
	ns.After(1, Work)
end

-- The boss's health left: the healthiest boss unit the encounter listed at its end. The game gives it
-- as a percent; a value under one with a fraction is read as a fraction of one.
local function HealthLeft(status)
	if type(status) ~= "table" or ns.IsSecret(status) then return nil end
	local left
	for _, unit in ipairs(status) do
		local p = type(unit) == "table" and unit.remainingHealthPercent
		if type(p) == "number" and not ns.IsSecret(p) and p == p and p >= 0 then
			if p > 0 and p < 1 and p ~= math.floor(p) then p = p * 100 end
			p = math.min(100, p)
			if not left or p > left then left = p end
		end
	end
	return left and math.floor(left + 0.5) or nil
end
Logs.HealthLeft = HealthLeft

ns.On("ENCOUNTER_START", function(id, name, difficulty, size)
	if not InRaidZone() or ns.IsSecret(id) or ns.IsSecret(name) or not Logs.GuildRaid() then return end
	local zone, _, _, map = Zone()
	local sharer = Logs.Sharer()
	local guids = Members()
	local size = 0
	for _ in pairs(guids) do size = size + 1 end
	fight = Empty({ boss = true, e = tonumber(id) or 0, n = Plain(name, 80), d = tonumber(difficulty), s = tonumber(size), a = ns.Now(), started = GetTime(),
		z = zone or "?", m = map, w = WithAddon(), guids = guids, size = size, sharer = sharer, rank = Rank(sharer) })
end)

-- What the game handed over at the last encounter's end, to check how it gives the boss's health
local function Shape(status, extra)
	local shape = { t = type(status), secret = ns.IsSecret(status) or nil, extra = extra }
	if type(status) == "table" and not shape.secret then
		shape.n = #status
		local first = status[1]
		if type(first) == "table" and not ns.IsSecret(first) then
			shape.fields = {}
			for k, v in pairs(first) do
				shape.fields[#shape.fields + 1] = tostring(k) .. "=" .. (ns.IsSecret(v) and "secret" or tostring(v))
			end
		end
	end
	return shape
end

ns.On("ENCOUNTER_END", function(id, _, _, _, success, status, ...)
	local ok, shape = pcall(Shape, status, select("#", ...))
	if ok and ns.db then ns.db.encounterEnd = shape end
	if not fight or ns.IsSecret(id) or fight.e ~= (tonumber(id) or -1) then return end
	local job = fight
	fight = nil
	job.k = (success == 1 or success == true) and 1 or 0
	job.l = GetTime() - job.started
	job.hp = job.k == 1 and 0 or HealthLeft(status)
	job.guids = Members(job.guids)
	job.last = Newest()
	Push(job)
end)

-- Trash: pulls outside a boss fight, added into one record per visit
local pullAt
ns.On("PLAYER_REGEN_DISABLED", function()
	if fight or not InRaidZone() or not Logs.GuildRaid() then return end
	if not trash then
		local zone, _, _, map = Zone()
		trash = Empty({ e = 0, n = "Trash", a = ns.Now(), z = zone or "?", m = map, l = 0, np = 0 })
	end
	-- Settled while the group is together, so leaving at the end still sends one copy
	if IsInGroup and IsInGroup() then
		trash.sharer = Logs.Sharer()
		trash.rank = Rank(trash.sharer)
	else
		trash.sharer, trash.rank = trash.sharer or ns.Me(), trash.rank or 0
	end
	pullAt = GetTime()
end)
ns.On("PLAYER_REGEN_ENABLED", function()
	if ns.db and ns.db.logState then Logs.Advanced() end
	if fight or not trash or not pullAt or not InRaidZone() then return end
	local length = GetTime() - pullAt
	pullAt = nil
	Push(Empty({ e = 0, a = ns.Now() - math.floor(length + 0.5), l = length, guids = Members(), last = Newest() }))
end)

-- A visit starts where the meter is now. Leaving it sends the visit's trash, as does the first login
-- after a visit that ended with a logout.
local function Visit()
	local key = RaidKey()
	if key == visit then return end
	visit, trash, fight, pullAt = key, nil, nil, nil
	local saved = ns.db.logVisit
	if type(saved) == "table" and saved.key ~= key then
		ns.db.logVisit = nil
		local g = G()
		for _, id in ipairs(type(saved.ids) == "table" and saved.ids or {}) do
			local record = g and g.logs[id]
			if record and not g.logShared[id] then Offer(g, record, saved.sharer, saved.rank) end
		end
	end
	if key and #jobs == 0 then
		-- Fights still waiting for their numbers keep their sessions, as after a release and run back
		local newest, readable = Newest()
		if readable then seen, rebase = newest or 0, false else rebase = true end
	end
end

ns.On("DAMAGE_METER_RESET", function()
	seen = 0
	if fight then fight.reset = true end
end)

-- The combat log file. The game names each file by the time logging started, so turning it on as a raid
-- is entered and off once it has been left a while gives each raid a file of its own. Running back
-- after a wipe keeps the same file.
-- Forever ignores a start for about ten seconds after a loading screen, tells the new state some
-- seconds late, and allows every addon together five calls in ten seconds, a question included.
local FOLDER = "World of Warcraft\\_forever_\\Logs"
local GRACE, AFTER_LOADING, SETTLE = 900, 12, 30
Logs.FOLDER, Logs.UPLOAD, Logs.GRACE = FOLDER, "https://forever.warcraftlogs.com", GRACE

-- true, false, or nil when the game would not say
local function Logging()
	local C = C_ChatInfo
	if type(C) == "table" and type(C.IsLoggingCombat) == "function" then
		local ok, on = pcall(C.IsLoggingCombat)
		if ok and type(on) == "boolean" then return on end
	end
	if type(LoggingCombat) ~= "function" then return nil end
	local ok, on = pcall(LoggingCombat)
	if ok and type(on) == "boolean" then return on end
	return nil
end
Logs.Logging = Logging

function Logs.FileOn()
	return ns.db.ui.combatLog ~= false
end

-- Warcraft Logs needs the advanced log, which is off until a player turns it on
function Logs.Advanced()
	local get = C_CVar and C_CVar.GetCVar or GetCVar
	local set = C_CVar and C_CVar.SetCVar or SetCVar
	if type(get) ~= "function" or type(set) ~= "function" or (InCombatLockdown and InCombatLockdown()) then return end
	local ok, value = pcall(get, "advancedCombatLogging")
	if ok and value == "0" then pcall(set, "advancedCombatLogging", "1") end
end

local function Files()
	ns.db.logFiles = type(ns.db.logFiles) == "table" and ns.db.logFiles or {}
	return ns.db.logFiles
end

function Logs.Files()
	local out, files = {}, Files()
	for i = #files, 1, -1 do out[#out + 1] = files[i] end
	return out
end

local readyAt, restarting = 0, nil
local startedHere = {}
local UpdateFile
-- One waiting check at most, however many retries and clicks ask for one
local function Later(delay)
	ns.Debounce("logfile", delay, function() UpdateFile() end)
end

-- redo: the game dropped a start made a moment ago, so its listed file is the same one
local function Start(key, restart, redo)
	Logs.Advanced()
	if restart then
		local ok, result = pcall(LoggingCombat, false)
		if not ok or result == nil then return Later(15) end
		-- The stop and the start a moment apart, so the game takes both. Not saved: a reload in between
		-- must not leave the log off for good.
		restarting = key
		return ns.After(3, function()
			if restarting ~= key then return end
			restarting = nil
			if Logs.FileOn() and RaidKey() == key and GetTime() >= readyAt then Start(key, false) else UpdateFile() end
		end)
	end
	local ok, result = pcall(LoggingCombat, true)
	if not ok or result == nil then return Later(15) end
	local again = redo and startedHere[key]
	startedHere[key] = true
	ns.db.logState = { key = key, at = ns.Now(), started = ns.Now(), who = ns.Me() }
	local zone = Zone()
	local files = Files()
	-- The game names the file by the second it starts; the minute is what can be told for sure
	local entry = { z = zone or "?", at = ns.Now(), file = ("WoWCombatLog-%s"):format(date("%m%d%y_%H%M")), by = ns.Me() }
	if again and files[#files] and files[#files].by == ns.Me() and files[#files].z == entry.z then
		files[#files] = entry
	else
		files[#files + 1] = entry
		ns.Print(("Combat log on for %s. The file is in %s."):format(zone or "this raid", FOLDER))
	end
	while #files > 30 do table.remove(files, 1) end
	ns.Fire("LOGS")
	-- A start the game dropped is noticed half a minute later and made again
	Later(SETTLE + 1)
end

local function Stop()
	local ok, result = pcall(LoggingCombat, false)
	if not ok or result == nil then return Later(15) end
	ns.db.logState = nil
	ns.Print("Combat log off. Upload the file with the Warcraft Logs uploader.")
	ns.Fire("LOGS")
end

UpdateFile = function()
	if type(LoggingCombat) ~= "function" or not ns.db then return end
	if restarting then return end
	if GetTime() < readyAt then return Later(readyAt - GetTime() + 0.5) end
	local key, state = RaidKey(), ns.db.logState
	if type(state) ~= "table" then state = nil end
	if state and state.pending then state.pending = nil end
	if key and Logs.FileOn() and Logs.GuildRaid() then
		if state and state.key == key and (state.who or ns.Me()) == ns.Me() then
			state.at = ns.Now()
			-- Started a while ago but the game says it is off: dropped, or a new session after logging out
			if ns.Now() - (state.started or 0) > SETTLE and Logging() == false then Start(key, false, true) end
			return
		end
		-- On already, for another raid or by hand: stopped first, so this raid gets a file of its own
		Start(key, state ~= nil or Logging() == true)
	elseif state then
		if not Logs.FileOn() then
			Stop()
		elseif ns.Now() - (state.at or 0) >= GRACE then
			-- Left over from a session that ended: nothing to stop or say if the game logs nothing
			if Logging() == false then
				ns.db.logState = nil
				ns.Fire("LOGS")
			else
				Stop()
			end
		else
			-- Out of the group, the next raid is another group's instance and needs a file of its own
			if state.key and not (IsInGroup and IsInGroup()) then state.key = nil end
			if ns.Now() - (state.started or 0) > SETTLE and Logging() == false then
				ns.db.logState = nil
				ns.Fire("LOGS")
			end
		end
	end
end
Logs.UpdateFile = UpdateFile

function Logs.SetFileOn(on)
	if on then ns.db.ui.combatLog = nil else ns.db.ui.combatLog = false end
	-- Quick clicks make one call to the game, not one each
	Later(2)
	ns.Fire("LOGS")
end

local function Loaded()
	readyAt = GetTime() + AFTER_LOADING
	Later(AFTER_LOADING + 1)
end
ns.On("PLAYER_ENTERING_WORLD", function()
	ns.After(1, Visit)
	Loaded()
end)
ns.On("LOADING_SCREEN_DISABLED", Loaded)
-- Who is in the group is read while names show, for the fights where they do not
ns.On("GROUP_ROSTER_UPDATE", function()
	if not Locked() then Logs.GuildRaid() end
end)
function Logs.Skipped()
	return InRaidZone() and IsInGroup ~= nil and IsInGroup() and not Logs.GuildRaid()
end
ns.On("ZONE_CHANGED_NEW_AREA", function()
	ns.After(1, function()
		Visit()
		Later(1)
	end)
end)
ns.Listen("READY", function()
	if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(PREFIX) end
	C_Timer.NewTicker(60, function() UpdateFile() end)
	ns.After(20, function()
		local g = G()
		if g then Prune(g) end
	end)
end)

-- Catching up on what the guild recorded while we were away, asked when the logs page opens
local ASK_EVERY, ANSWER_MAX, ASKED_AGAIN = 600, 8, 120
local askedAt
function Logs.Ask()
	local g = G()
	if not g or (askedAt and GetTime() - askedAt < ASK_EVERY) then return end
	askedAt = GetTime()
	Prune(g)
	local ids, now = {}, ns.Now()
	for id, f in pairs(g.logs) do
		if f.a > now - CATCH_DAYS * DAY then ids[#ids + 1] = id end
	end
	table.sort(ids)
	Queue(1, Message({ k = "GQ", h = table.concat(ids, ";") }))
end

-- Answered with a few pulls the asker lacks: one copy of each, only what the guild has heard or someone
-- else recorded, each at most once in a while. Several guildmates answering go one after another and
-- skip what they hear meanwhile.
local lastAsk = {}
local function Answer(g, m, sender)
	if type(m.h) ~= "string" or #m.h > 20000 then return end
	local now = GetTime()
	if lastAsk[sender] and now - lastAsk[sender] < ASKED_AGAIN then return end
	lastAsk[sender] = now
	local theirs, held = {}, {}
	for id in m.h:gmatch("[^;]+") do
		theirs[id] = true
		if g.logs[id] then held[#held + 1] = g.logs[id] end
	end
	-- One recorder's trash records are visits of their own, never copies of each other
	local function Copies(a, b)
		return SamePull(a, b) and not (a.e == 0 and a.by == b.by)
	end
	local wall, list = ns.Now(), {}
	for id, f in pairs(g.logs) do
		if not theirs[id] and f.a > wall - CATCH_DAYS * DAY and (f.by ~= ns.Me() or g.logShared[id])
			and not (ns.rosterReady and not ns.roster[f.by]) then
			local skip = false
			for _, h in ipairs(held) do
				if Copies(h, f) and Players(h) >= Players(f) then
					skip = true
					break
				end
			end
			if not skip then
				for i, other in ipairs(list) do
					if Copies(other, f) then
						if Players(f) > Players(other) then list[i] = f end
						skip = true
						break
					end
				end
			end
			if not skip then list[#list + 1] = f end
		end
	end
	table.sort(list, function(a, b) return a.a > b.a end)
	local picked = {}
	for _, f in ipairs(list) do
		if #picked >= ANSWER_MAX then break end
		if Store.Again("*", "xrGF" .. f.id, 0) and Store.Again(sender, "xoGF" .. f.id, 0) then picked[#picked + 1] = f end
	end
	if not picked[1] then return end
	ns.After(1 + N(Tag(sender .. ns.Me())) % 9 + math.random(), function()
		local i, claimed = 0, nil
		Queue(2, function()
			if claimed then
				local f = claimed
				claimed = nil
				return Message({ k = "GF", f = f })
			end
			while true do
				i = i + 1
				local f = picked[i]
				if not f then return nil end
				local heard = heardAt[f.id]
				local have = G()
				if not (heard and heard >= now) and have and have.logs[f.id] then
					heardAt[f.id] = GetTime()
					claimed = f
					return Message({ k = "GC", i = f.id })
				end
			end
		end)
	end)
end

-- A new record, or the author's newer copy of one: nobody else can change it. Each guildmate adds only so
-- many a day, so a changed addon cannot push the guild's real logs out.
local accepted = {}
local NEW_A_DAY, ONE_RECORDER = 150, 60
-- A pull from an addon too old to tell a guild raid from guildmates in another guild's: kept when a third
-- of its players are from the guild
local function GuildShare(f)
	local n, ours = 0, 0
	for name in pairs(NameSet(f)) do
		n = n + 1
		if name == ns.Me() or ns.roster[name] then ours = ours + 1 end
	end
	return n == 0 or ours >= n * GUILD_SHARE
end

local function Receive(g, raw, sender)
	local f = Clean(raw)
	if not f or (ns.rosterReady and not ns.roster[f.by]) then return end
	if f.gr ~= 1 and ns.rosterReady and not GuildShare(f) then return end
	heardAt[f.id] = GetTime()
	local have = g.logs[f.id]
	if have then
		if not (sender == f.by and have.by == f.by and f.t > have.t) then return end
	else
		local day = math.floor(ns.Now() / DAY)
		local count = accepted[sender]
		if not count or count.day ~= day then
			count = { day = day, n = 0 }
			accepted[sender] = count
		end
		if count.n >= NEW_A_DAY then return end
		local recent = 0
		for _, r in pairs(g.logs) do
			if r.by == f.by and math.abs(r.a - f.a) < DAY then recent = recent + 1 end
		end
		if recent >= ONE_RECORDER then return end
		count.n = count.n + 1
	end
	-- Our own unsent copy of the same pull gives way to one at least as full
	for id, mine in pairs(g.logs) do
		if mine.by == ns.Me() and not g.logShared[id] and id ~= f.id and SamePull(mine, f) and Players(f) >= Players(mine) then g.logs[id] = nil end
	end
	Keep(g, f)
end

local partial = {}
ns.On("CHAT_MSG_ADDON", function(prefix, text, channel, sender)
	if prefix ~= PREFIX or channel ~= "GUILD" or ns.IsSecret(text) or ns.IsSecret(sender) or type(text) ~= "string" or type(sender) ~= "string" then return end
	local name = ns.Short(sender)
	if name == ns.Me() then return end
	local control, body = text:sub(1, 1), text:sub(2)
	local whole
	if control == "W" then
		whole = body
	elseif control == "F" then
		partial[name] = { body, size = #body }
	elseif partial[name] then
		local p = partial[name]
		p[#p + 1] = body
		p.size = p.size + #body
		if p.size > MAX_SIZE then
			partial[name] = nil
		elseif control == "L" then
			whole = table.concat(p)
			partial[name] = nil
		end
	end
	if not whole then return end
	local g = G()
	if not g or (ns.rosterReady and not ns.roster[name]) then return end
	local m = Comm.Decode(whole)
	if type(m) ~= "table" or m.p ~= ns.PROTOCOL then return end
	if m.k == "GF" then
		Receive(g, m.f, name)
	elseif m.k == "GC" then
		if type(m.i) == "string" and #m.i <= 40 then heardAt[m.i] = GetTime() end
	elseif m.k == "GQ" then
		Answer(g, m, name)
	end
end)

-- Reading records for the page

local opened, openedN = {}, 0
-- A record unpacked: names, classes and numbers by player, spells, abilities, deaths and enemies
function Logs.Open(f)
	local key = f.id .. ":" .. tostring(f.t)
	if opened[key] then return opened[key] end
	-- Kept for the page, not forever: trash changes after every pull
	if openedN > 200 then opened, openedN = {}, 0 end
	openedN = openedN + 1
	local o = { names = {}, classes = {}, v = {}, spells = {}, taken = {}, deaths = {}, enemies = {} }
	for name in (f.p or ""):gmatch("[^;]+") do o.names[#o.names + 1] = name end
	for i = 1, #o.names do o.classes[i] = CLASS_OF[(f.c or ""):sub(i, i)] end
	for _, kind in ipairs(KINDS) do
		local list, i = {}, 0
		for n in ((f.v and f.v[kind.key]) or ""):gmatch("[^,]+") do
			i = i + 1
			if i <= #o.names then list[i] = N(n) end
		end
		o.v[kind.key] = list
		if kind.spells then
			local by = {}
			for entry in (f[kind.spells] or ""):gmatch("[^;]+") do
				local index, rest = entry:match("^(%d+)=(.*)$")
				index = tonumber(index)
				if index and index <= #o.names then
					local spells = {}
					for id, amount in rest:gmatch("(%w+):(%w+)") do spells[#spells + 1] = { id = N(id), amount = N(amount) } end
					by[index] = spells
				end
			end
			o.spells[kind.key] = by
		end
	end
	for entry in (f.ta or ""):gmatch("[^;]+") do
		local id, amount, flags = entry:match("^(%w+):(%w+):(%d)$")
		if id then
			flags = tonumber(flags) or 0
			o.taken[#o.taken + 1] = { id = N(id), amount = N(amount), avoid = flags % 2 == 1, deadly = flags >= 2 }
		end
	end
	for entry in (f.x or ""):gmatch("[^;]+") do
		local d
		for part in (entry .. "/"):gmatch("([^/]*)/") do
			if not d then
				local index, at = part:match("^(%d+),(%w+)$")
				index = tonumber(index)
				if not index or index > #o.names then break end
				d = { player = index, at = N(at) / 10, hits = {} }
			else
				local dt, spell, amount, over, hp, flags, src = part:match("^(%w*),(%w*),(%w*),(%w*),(%w*),(%w*),(.*)$")
				if dt then
					flags = N(flags)
					spell = N(spell)
					-- Recorded before swings were named: a hit with an attacker and no spell is melee
					if spell == 0 and src ~= "" and flags < 4 then spell = 6603 end
					d.hits[#d.hits + 1] = { dt = N(dt) / 10, spell = spell, amount = N(amount), over = N(over), hp = hp ~= "" and N(hp) or nil,
						avoid = flags % 2 == 1, deadly = flags % 4 >= 2, world = flags >= 4 and src or nil, src = src }
				end
			end
		end
		if d then o.deaths[#o.deaths + 1] = d end
	end
	for entry in (f.en or ""):gmatch("[^;]+") do
		local name, amount = entry:match("^(.-):(%w+)$")
		if name then o.enemies[#o.enemies + 1] = { name = name, amount = N(amount) } end
	end
	opened[key] = o
	return o
end

local raidsCache
-- The guild's fights as raids, one per instance and group: four groups in a 10-man at once are four
-- raids. A pull recorded twice is shown once.
function Logs.Raids()
	local g = G()
	if not g then return {} end
	if raidsCache and raidsCache.version == version and raidsCache.logs == g.logs then return raidsCache.raids end
	local list = {}
	for _, f in pairs(g.logs) do list[#list + 1] = f end
	table.sort(list, function(a, b)
		if a.a ~= b.a then return a.a < b.a end
		return a.id < b.id
	end)
	local raids = {}
	for _, f in ipairs(list) do
		local names = NameSet(f)
		local n = 0
		for _ in pairs(names) do n = n + 1 end
		-- Teams in the same raid at once are told apart by who was in them: the record goes to the team
		-- most of its players were in. One with no players, its numbers hidden, goes by who recorded it,
		-- and so does a team whose only records so far are hidden ones. A tie goes to the newest raid.
		local home, best = nil, 0
		for _, r in ipairs(raids) do
			if r.z == f.z and f.a - r.last < 4 * 3600 then
				local score
				if n > 0 and r.count > 0 then
					local both = 0
					for name in pairs(names) do
						if r.names[name] then both = both + 1 end
					end
					local small = math.min(n, r.count)
					if both * 2 >= small then score = both / small end
				elseif r.names[f.by] or r.by[f.by] then
					score = 0.5
				elseif n > 0 then
					for who in pairs(r.by) do
						if names[who] then score = 0.5 break end
					end
				end
				if score and (score > best or (score == best and home and r.last > home.last)) then home, best = r, score end
			end
		end
		if not home then
			home = { z = f.z, a = f.a, last = f.a, first = f.id, names = {}, count = 0, fights = {}, trash = {}, by = {} }
			raids[#raids + 1] = home
		end
		for name in pairs(names) do
			if not home.names[name] then
				home.names[name] = true
				home.count = home.count + 1
			end
		end
		home.by[f.by] = (home.by[f.by] or 0) + 1
		if f.s and f.s > 0 and f.e ~= 0 then home.man = math.max(home.man or 0, f.s) end
		home.last = math.max(home.last, f.a + (f.l or 0))
		if f.e == 0 then home.trash[#home.trash + 1] = f else home.fights[#home.fights + 1] = f end
	end
	-- Of several copies of one pull or one visit, the one with the most players, then the most damage.
	-- One recorder's trash records are each a visit of their own.
	local function Fewer(a, b)
		local pa, pb = Players(a), Players(b)
		if pa ~= pb then return pa < pb end
		return Total(a) < Total(b)
	end
	for _, r in ipairs(raids) do
		local kept = {}
		for _, f in ipairs(r.fights) do
			local same
			for i, k in ipairs(kept) do
				if SamePull(k, f) then
					same = i
					break
				end
			end
			if not same then
				kept[#kept + 1] = f
			elseif Fewer(kept[same], f) then
				kept[same] = f
			end
		end
		r.fights = kept
		local visits = {}
		for _, f in ipairs(r.trash) do
			local same
			for i, v in ipairs(visits) do
				if v.by ~= f.by and SamePull(v, f) then
					same = i
					break
				end
			end
			if not same then
				visits[#visits + 1] = f
			elseif Fewer(visits[same], f) then
				visits[same] = f
			end
		end
		r.trash = visits
		local n, kills, wipes = 0, 0, 0
		for _ in pairs(r.names) do n = n + 1 end
		for _, f in ipairs(r.fights) do
			if f.k == 1 then kills = kills + 1 else wipes = wipes + 1 end
		end
		r.size, r.kills, r.wipes = n, kills, wipes
		-- Who shared most of it: the team's leader, as a rule
		local lead, most = nil, 0
		for who, count in pairs(r.by) do
			if count > most or (count == most and lead and who < lead) then lead, most = who, count end
		end
		r.lead = lead
		-- Two groups that started in the same second still get ids of their own
		r.id = r.z .. "@" .. r.a .. "@" .. r.first
	end
	table.sort(raids, function(a, b) return a.a > b.a end)
	raidsCache = { version = version, logs = g.logs, raids = raids }
	return raids
end

-- Several records as one: players added up by name, deaths in time order
function Logs.Sum(records)
	local out = { names = {}, classes = {}, v = {}, spells = {}, taken = {}, deaths = {}, enemies = {} }
	local index, spellMaps, taken, enemies = {}, {}, {}, {}
	for _, kind in ipairs(KINDS) do
		out.v[kind.key] = {}
		if kind.spells then out.spells[kind.key], spellMaps[kind.key] = {}, {} end
	end
	for _, f in ipairs(records) do
		local o = Logs.Open(f)
		local map = {}
		for i, name in ipairs(o.names) do
			if not index[name] then
				out.names[#out.names + 1] = name
				index[name] = #out.names
				out.classes[#out.names] = o.classes[i]
			end
			map[i] = index[name]
		end
		for _, kind in ipairs(KINDS) do
			for i, amount in pairs(o.v[kind.key]) do
				local j = map[i]
				if j then out.v[kind.key][j] = (out.v[kind.key][j] or 0) + amount end
			end
			if kind.spells then
				for i, list in pairs(o.spells[kind.key]) do
					local j = map[i]
					if j then
						local into = spellMaps[kind.key][j] or {}
						spellMaps[kind.key][j] = into
						for _, s in ipairs(list) do into[s.id] = (into[s.id] or 0) + s.amount end
					end
				end
			end
		end
		for _, t in ipairs(o.taken) do
			local have = taken[t.id] or { id = t.id, amount = 0 }
			taken[t.id] = have
			have.amount = have.amount + t.amount
			have.avoid, have.deadly = have.avoid or t.avoid, have.deadly or t.deadly
		end
		for _, d in ipairs(o.deaths) do
			out.deaths[#out.deaths + 1] = { player = map[d.player], at = d.at, hits = d.hits, fight = f, clock = f.a + d.at }
		end
		for _, e in ipairs(o.enemies) do enemies[e.name] = (enemies[e.name] or 0) + e.amount end
	end
	for key, by in pairs(spellMaps) do
		for j, map in pairs(by) do
			local list = {}
			for id, amount in pairs(map) do list[#list + 1] = { id = id, amount = amount } end
			table.sort(list, function(a, b) return a.amount > b.amount end)
			out.spells[key][j] = list
		end
	end
	for _, t in pairs(taken) do out.taken[#out.taken + 1] = t end
	table.sort(out.taken, function(a, b) return a.amount > b.amount end)
	for name, amount in pairs(enemies) do out.enemies[#out.enemies + 1] = { name = name, amount = amount } end
	table.sort(out.enemies, function(a, b) return a.amount > b.amount end)
	table.sort(out.deaths, function(a, b) return a.clock < b.clock end)
	return out
end

-- Tests and the page reach these
Logs.Pack, Logs.SamePull, Logs.Players, Logs.IdOf = Pack, SamePull, Players, IdOf
function Logs.Pending() return #jobs end
function Logs.Receive(raw, sender)
	local g = G()
	if g then Receive(g, raw, sender) end
end
function Logs.Seen() return seen end
