local _, ns = ...

local Store = ns.Store
local Roster = {}
ns.Roster = Roster

-- Who joined and left the guild, for the officers. An officer's addon notes what its character sees: the
-- game's line in chat as it happens, the member list changing, which also shows what happened while
-- logged off, and the game's own guild log (its last hundred events, to the hour). Officers' addons tell
-- each other what they noted. The log keeps its own reading of the member list, taken only while an
-- officer is logged in: the saved data are the account's, and an alt's login must not use the changes up.
local DAY = 86400
local KEEP_DAYS, MAX_ENTRIES, MAX_PLACES = 180, 300, 3
-- The chat line and the member list tell of one change this close together
local SAME = 1800
-- Taken out of a team this long before leaving: benched, not taken out for leaving
local BENCHED = 1800
-- A change in the member list seen this long after the list was last read happened in between
local LATE = 300
-- Teams watched this long in a session before a leaver missing from all of them is said to have had none
local WATCHED = 120
-- The officers' pages count raid groups of five rows
local GROUP = 5
local KINDS = { join = true, left = true, kick = true, rename = true }

-- Until the ranks are read, the officer check falls back to a guess, which must not note or pass on any of this
local function Officer()
	if ns.G() == nil or not ns.IsOfficer(ns.Me()) then return false end
	-- Every rank reading officer chat is settled too: the officers are then the default ranks
	local _, state = ns.AutoOfficerRank()
	return ns.RankKnown() or state == "all"
end

local function Log(g)
	if type(g.rosterLog) ~= "table" then g.rosterLog = {} end
	return g.rosterLog
end

local function Places(g)
	if type(g.rosterPlaces) ~= "table" then g.rosterPlaces = {} end
	return g.rosterPlaces
end

-- Each player's places in the raid teams, the main team first
local function Placed()
	local out = {}
	local list, main = Store.Teams()
	for _, team in ipairs(list or {}) do
		for i, row in ipairs(team.rows or {}) do
			local name = row.p
			if type(name) == "string" then
				local places = out[name] or {}
				out[name] = places
				local place = { tm = team.name, gp = math.ceil(i / GROUP), ro = row.r, sp = Store.RowSpec(row) }
				if team.id == main then table.insert(places, 1, place) else places[#places + 1] = place end
				places[MAX_PLACES + 1] = nil
			end
		end
	end
	return out
end

-- The last places this computer saw each member in, kept as the teams change, so a leaver's places are
-- known after another officer's addon took them out. A member this session saw placed and then not is
-- noted as benched from then on; one it never saw placed is noted nothing about.
local seenPlaced, watching = {}, nil
local function Remember()
	local g = ns.G()
	if not g or not ns.rosterReady or not Officer() then return end
	local places, now = Places(g), ns.Now()
	watching = watching or now
	local placed = Placed()
	for name, list in pairs(placed) do
		if ns.roster[name] then
			places[name] = { t = now, at = list }
			seenPlaced[name] = true
		end
	end
	for name, p in pairs(places) do
		if type(p) ~= "table" or (p.t or 0) < now - KEEP_DAYS * DAY then
			places[name] = nil
		elseif not placed[name] and ns.roster[name] and seenPlaced[name] and not p.off then
			p.off = now
		end
	end
end

-- A leaver's places at time at: the places, since when they had none, whether they had none at all, and
-- how sure that is (2 seen as they left, 1 the last places this computer saw); nil when not known
local function PlacesOf(g, name, at, live, from)
	local p = Places(g)[name]
	if type(p) ~= "table" or type(p.at) ~= "table" then p = nil end
	if live then
		local now = Placed()[name]
		if now then return now, nil, nil, 2 end
		if p and p.off then
			if p.off >= at - BENCHED then return p.at, nil, nil, 2 end
			return nil, p.off, nil, 2
		end
		if p and seenPlaced[name] then return p.at, nil, nil, 2 end
		if not p and watching and watching <= at - WATCHED then return nil, nil, true, 2 end
		return nil
	end
	-- Noticed later: the last places seen, if this computer saw them placed until about then
	if p and not p.off and (p.t or 0) >= (from or at) - SAME then return p.at, nil, nil, 1 end
	return nil
end

local function Leaving(kind)
	return kind == "left" or kind == "kick"
end

local function Side(kind)
	return Leaving(kind) and "out" or kind
end

-- How sure a time is: told as it happened, to the hour by the game's log, or only between two readings
local function Rank(e)
	if e.from then return 0 end
	if e.about then return 1 end
	return 2
end

-- The stretch of time an entry may have happened in
local function Span(e)
	if e.from then return e.from - 60, e.t + 60 end
	if e.about then return e.t - 3600, e.t + 3600 end
	return e.t - SAME, e.t + SAME
end

-- The entry x tells of again: the same name, the same way, at about the same time, with nothing the
-- other way between them (a leave, a rejoin and a second leave are three entries)
local function Find(log, x)
	local a1, b1 = Span(x)
	for _, e in ipairs(log) do
		if e.n == x.n and Side(e.k) == Side(x.k) then
			local a2, b2 = Span(e)
			if a1 <= b2 and a2 <= b1 then
				local apart = false
				for _, o in ipairs(log) do
					if o.n == x.n and Side(o.k) ~= Side(x.k) and o.k ~= "rename" and o.t > math.min(e.t, x.t) and o.t < math.max(e.t, x.t) then apart = true end
				end
				if not apart then return e end
			end
		end
	end
end

local function Sort(log)
	table.sort(log, function(a, b)
		if (a.t or 0) ~= (b.t or 0) then return (a.t or 0) > (b.t or 0) end
		return tostring(a.n) < tostring(b.n)
	end)
end

local function Prune(log)
	local now = ns.Now()
	for i = #log, 1, -1 do
		if type(log[i]) ~= "table" or (log[i].t or 0) < now - KEEP_DAYS * DAY then table.remove(log, i) end
	end
	while #log > MAX_ENTRIES do table.remove(log) end
end

-- Adds what x knows to e. Returns true when e learned something, and whether x knew less than e does.
local function Merge(e, x)
	local changed = false
	if Rank(x) > Rank(e) then
		e.t, e.from, e.about, changed = x.t, x.from, x.about, true
	elseif e.from and x.from and (x.from > e.from or x.t < e.t) then
		-- Two readings narrow it down
		e.from, e.t, changed = math.max(e.from, x.from), math.min(e.t, x.t), true
	end
	if x.k == "kick" and e.k ~= "kick" then e.k, changed = "kick", true end
	for _, key in ipairs({ "by", "was", "c", "lv", "rk" }) do
		if e[key] == nil and x[key] ~= nil then e[key], changed = x[key], true end
	end
	-- What is known of the leaver's places goes as one, the surer kind first
	if Leaving(e.k) and (x.pl or 0) > (e.pl or 0) and (x.at or x.off or x.none) then
		e.at, e.off, e.none, e.pl, changed = x.at, x.off, x.none, x.pl, true
	end
	local less = Rank(x) < Rank(e) or (Leaving(e.k) and (x.pl or 0) < (e.pl or 0))
	return changed, less
end

-- What changed goes to the other officers a moment later, together
local outbox = {}
local Flush

-- x: an entry as noted here or heard. place: read the leaver's places here when x has none. heard: told
-- by another officer, who told the others too: passed on only if this computer knows it better.
local function Note(x, place, heard)
	local g = ns.G()
	if not g or not Officer() or type(x.n) ~= "string" or x.n == "" or x.n == ns.Me() or not KINDS[x.k] then return end
	if (x.t or 0) < ns.Now() - KEEP_DAYS * DAY then return end
	local log = Log(g)
	local e = Find(log, x)
	local changed, less
	if not e then
		e = { k = x.k, n = x.n, t = x.t, from = x.from, about = x.about }
		log[#log + 1] = e
		Merge(e, x)
		changed = true
	else
		changed, less = Merge(e, x)
	end
	if place and Leaving(e.k) and not e.pl then
		local live = not x.from and not x.about and math.abs(ns.Now() - x.t) <= SAME
		local at, off, none, pl = PlacesOf(g, e.n, e.t, live, e.from)
		if pl then e.at, e.off, e.none, e.pl, changed = at, off, none, pl, true end
	end
	Sort(log)
	Prune(log)
	if changed or less then
		if (not heard and changed) or (heard and less) then
			outbox[#outbox + 1] = e
			ns.Debounce("rosterlogsend", 2, Flush)
		end
		if changed then ns.Fire("ROSTERLOG") end
	end
	return e
end

-- The game's guild log: asked now and then, read once its answer has settled
local logAsked, firstAsk = -1000, false
local function Busy()
	if type(InCombatLockdown) == "function" and InCombatLockdown() then return true end
	return type(IsEncounterInProgress) == "function" and IsEncounterInProgress() == true
end

local function AskLog(delay)
	if type(QueryGuildEventLog) ~= "function" then return end
	ns.Debounce("rosterlogask", delay or 5, function()
		if not Officer() then return end
		if Busy() or GetTime() - logAsked < 60 then return AskLog(30) end
		logAsked = GetTime()
		pcall(QueryGuildEventLog)
	end)
end

local function Clean(text)
	if type(text) ~= "string" or ns.IsSecret(text) then return nil end
	text = ns.Short(text:gsub("|H.-|h(.-)|h", "%1"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("[%[%]|%c]", ""):match("^%s*(.-)%s*$"))
	return text ~= "" and #text <= 48 and text or nil
end

function Roster.ReadLog()
	if not Officer() or type(GetNumGuildEvents) ~= "function" or type(GetGuildEventInfo) ~= "function" then return end
	local ok, n = pcall(GetNumGuildEvents)
	if not ok or type(n) ~= "number" or ns.IsSecret(n) then return end
	local now, events, invites = ns.Now(), {}, {}
	for i = 1, math.min(n, 200) do
		local okE, kind, p1, p2, _, years, months, days, hours = pcall(GetGuildEventInfo, i)
		if okE and type(kind) == "string" and not ns.IsSecret(kind) then
			local ago = (((tonumber(years) or 0) * 365 + (tonumber(months) or 0) * 30 + (tonumber(days) or 0)) * 24 + (tonumber(hours) or 0)) * 3600
			-- "3 hours" is three hours and some minutes ago
			local t = now - ago - 1800
			local a, b = Clean(p1), Clean(p2)
			if t >= now - KEEP_DAYS * DAY then
				if kind == "invite" and a and b then
					invites[b] = invites[b] or {}
					table.insert(invites[b], { by = a, t = t })
				elseif kind == "join" and a then
					events[#events + 1] = { k = "join", n = a, t = t, about = true }
				elseif kind == "quit" and a then
					events[#events + 1] = { k = "left", n = a, t = t, about = true }
				elseif kind == "remove" and a and b then
					events[#events + 1] = { k = "kick", n = b, by = a, t = t, about = true }
				end
			end
		end
	end
	for _, x in ipairs(events) do
		if x.k == "join" then
			-- Invited by whoever asked them last before they came
			local best
			for _, inv in ipairs(invites[x.n] or {}) do
				if inv.t <= x.t + 3600 and (not best or inv.t > best.t) then best = inv end
			end
			x.by = best and best.by or nil
		end
		Note(x, true)
	end
end

ns.On("GUILD_EVENT_LOG_UPDATE", function()
	-- Several come at once, the names filled in only by the last
	ns.Debounce("rosterlogread", 3, Roster.ReadLog)
end)

-- The log's own reading of the member list, by name: { g = game id, c = class, l = level, k = rank }. A
-- change is noted as it happened when the list was read a moment before, else as between the two readings.
local function Scan(g)
	local now, seen = ns.Now(), g.rosterSeen
	local function Entry(m)
		return { g = m.guid, c = m.classFile, l = m.level, k = m.rank ~= "" and m.rank or nil }
	end
	if type(seen) ~= "table" then
		-- The first reading in an officer's session ever: nothing to compare with, and the game's guild log
		-- tells what came before
		seen = {}
		for name, m in pairs(ns.roster) do seen[name] = Entry(m) end
		g.rosterSeen = seen
		if ns.rosterWhole then g.rosterScan = now end
		return
	end
	local last = tonumber(g.rosterScan)
	local from = last and now - last > LATE and last or nil
	local gone, any = {}, false
	if ns.rosterWhole then
		for name, old in pairs(seen) do
			if not ns.roster[name] then gone[name], any = old, true end
		end
	end
	local byGuid = {}
	for name, old in pairs(gone) do
		if type(old.g) == "string" then byGuid[old.g] = name end
	end
	local places = Places(g)
	for name, m in pairs(ns.roster) do
		if not seen[name] then
			local before = m.guid and byGuid[m.guid]
			if before then
				-- The same character under a new name
				gone[before], byGuid[m.guid] = nil, nil
				seen[before] = nil
				places[name], places[before] = places[before], nil
				seenPlaced[name] = seenPlaced[before]
				Note({ k = "rename", n = name, was = before, t = now, from = from, c = m.classFile, lv = m.level })
			else
				places[name], seenPlaced[name] = nil, nil
				Note({ k = "join", n = name, t = now, from = from, c = m.classFile, lv = m.level, rk = m.rank ~= "" and m.rank or nil })
			end
			any = true
		end
		seen[name] = Entry(m)
	end
	for name, old in pairs(gone) do
		seen[name] = nil
		Note({ k = "left", n = name, t = now, from = from, c = old.c, lv = old.l, rk = old.k }, true)
	end
	if ns.rosterWhole then g.rosterScan = now end
	if any then AskLog(5) end
end

-- The last reading before this session: what happened after it, this computer missed
local since
ns.Listen("ROSTER", function()
	local g = ns.G()
	if not g or not ns.rosterReady or not Officer() then return end
	if since == nil then since = tonumber(g.rosterScan) or false end
	Scan(g)
	if ns.rosterWhole and not firstAsk then
		firstAsk = true
		AskLog(20)
		ns.After(45 + math.random() * 15, function() Roster.Ask() end)
	end
	ns.Debounce("rosterplaces", 2, Remember)
end)
ns.Listen("RAID", function()
	ns.Debounce("rosterplaces", 2, Remember)
end)

-- The game's own lines: "%s has joined the guild." and the like, in the client's language
local function Pattern(format)
	if type(format) ~= "string" or format == "" then return nil end
	local parts, order, pos, n = { "^" }, {}, 1, 0
	while true do
		local a, b, index = format:find("%%(%d*)%$?s", pos)
		if not a then break end
		parts[#parts + 1] = (format:sub(pos, a - 1):gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
		parts[#parts + 1] = "(.+)"
		n = n + 1
		order[n] = tonumber(index) or n
		pos = b + 1
	end
	if n == 0 then return nil end
	parts[#parts + 1] = (format:sub(pos):gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
	parts[#parts + 1] = "$"
	return table.concat(parts), order
end

local LINES
local function Lines()
	if LINES then return LINES end
	LINES = {}
	for _, def in ipairs({
		{ "join", ERR_GUILD_JOIN_S or "%s has joined the guild." },
		{ "left", ERR_GUILD_LEAVE_S or "%s has left the guild." },
		{ "kick", ERR_GUILD_REMOVE_SS or "%s has been kicked out of the guild by %s." },
	}) do
		local pattern, order = Pattern(def[2])
		if pattern then LINES[#LINES + 1] = { kind = def[1], pattern = pattern, order = order } end
	end
	return LINES
end

-- kind, name and who removed them, from one of those lines
function Roster.Read(text)
	if type(text) ~= "string" or ns.IsSecret(text) then return nil end
	for _, line in ipairs(Lines()) do
		local found = { text:match(line.pattern) }
		if found[1] then
			local v = {}
			for i, at in ipairs(line.order) do v[at] = found[i] end
			local who = Clean(v[1])
			if who then return line.kind, who, Clean(v[2]) end
		end
	end
end

ns.On("CHAT_MSG_SYSTEM", function(text)
	local kind, who, by = Roster.Read(text)
	local g = ns.G()
	if not kind or not g then return end
	local was = Leaving(kind) and type(g.rosterSeen) == "table" and g.rosterSeen[who] or nil
	local x = { k = kind, n = who, t = ns.Now(), by = by }
	if type(was) == "table" then x.c, x.lv, x.rk = was.c, tonumber(was.l), was.k end
	if kind == "join" and Officer() then Places(g)[who], seenPlaced[who] = nil, nil end
	Note(x, true)
	-- The member list is old now: ask for it, so the rest of the addon hears of the change too
	ns.RosterStale()
end)

-- Between officers. An entry goes packed in a table; what comes in is checked, since only an officer's
-- own addon is believed and a changed one could send anything.
local function Text(v, limit)
	if type(v) ~= "string" or ns.IsSecret(v) or #v > limit or v:find("[|%c]") then return nil end
	return v
end

local function Pack(e)
	local p
	if type(e.at) == "table" and e.at[1] then
		p = {}
		for i, place in ipairs(e.at) do
			if i > MAX_PLACES then break end
			p[i] = { place.tm, place.gp, place.ro, place.sp }
		end
	end
	return { e.k, e.n, e.t, e.from, e.about and 1 or nil, e.by, e.was, e.c, e.lv, e.rk, p, e.off, e.none and 1 or nil, e.pl }
end

local function Unpack(v)
	if type(v) ~= "table" then return nil end
	local now = ns.Now()
	local k, n, t = v[1], Text(v[2], 48), tonumber(v[3])
	if not KINDS[k] or not n or not t or t > now + 900 or t < now - KEEP_DAYS * DAY then return nil end
	local from = tonumber(v[4])
	if from and (from > t or from < t - KEEP_DAYS * DAY) then from = nil end
	local x = { k = k, n = n, t = t, from = from, about = v[5] == 1 or nil, by = Text(v[6], 48), was = Text(v[7], 48),
		c = Text(v[8], 16), lv = tonumber(v[9]), rk = Text(v[10], 48), off = tonumber(v[12]), none = v[13] == 1 or nil }
	-- Benched before the leave, and within the time an entry is kept
	if x.off and (x.off > t + 900 or x.off < t - KEEP_DAYS * DAY) then x.off = nil end
	if x.lv and (x.lv < 0 or x.lv > 200) then x.lv = nil end
	if type(v[11]) == "table" then
		local at = {}
		for i = 1, math.min(#v[11], MAX_PLACES) do
			local place = v[11][i]
			if type(place) == "table" and Text(place[1], 60) then
				at[#at + 1] = { tm = place[1], gp = math.max(1, math.min(8, math.floor(tonumber(place[2]) or 1))), ro = Text(place[3], 16), sp = Text(place[4], 32) }
			end
		end
		x.at = at[1] and at or nil
	end
	local pl = tonumber(v[14])
	if (x.at or x.off or x.none) and (pl == 1 or pl == 2) then x.pl = pl else x.at, x.off, x.none = nil, nil, nil end
	return x
end

local PER_MESSAGE = 12
local function Send(list)
	local g = ns.G()
	if not g or not Officer() or not Store.ToOfficers then return end
	for i = 1, #list, PER_MESSAGE do
		local part = {}
		for j = i, math.min(#list, i + PER_MESSAGE - 1) do part[#part + 1] = Pack(list[j]) end
		Store.ToOfficers(g, { k = "RL", e = part }, 2)
	end
end

Flush = function()
	local list, seen = {}, {}
	for _, e in ipairs(outbox) do
		if not seen[e] then
			seen[e] = true
			list[#list + 1] = e
		end
	end
	outbox = {}
	if list[1] then Send(list) end
end

-- After logging in, an officer asks the others for what it missed since its last reading of the list; an
-- officer asked asks back once, so the logs meet whoever logged in first
function Roster.Ask(from, back)
	local g = ns.G()
	if not g or not Officer() or not Store.ToOfficers then return end
	Store.ToOfficers(g, { k = "RQ", s = (from or since or (ns.Now() - 30 * DAY)) - 3600, back = back and 1 or nil }, 2)
end

local asked, askedBack = {}, {}
local function Heard(m, sender)
	if type(m) ~= "table" or (m.k ~= "RL" and m.k ~= "RQ") or not Officer() or not ns.IsOfficer(sender) then return end
	if m.k == "RL" then
		if type(m.e) ~= "table" then return end
		for i = 1, math.min(#m.e, 40) do
			local x = Unpack(m.e[i])
			if x then Note(x, false, true) end
		end
	else
		local from = tonumber(m.s)
		if not from or (asked[sender] and GetTime() - asked[sender] < 120) then return end
		asked[sender] = GetTime()
		local list = {}
		for _, e in ipairs(Log(ns.G())) do
			if (e.t or 0) >= from and #list < 60 then list[#list + 1] = e end
		end
		if list[1] then ns.After(1 + math.random() * 4, function() Send(list) end) end
		if m.back ~= 1 and not askedBack[sender] then
			askedBack[sender] = true
			ns.After(5 + math.random() * 5, function() Roster.Ask(from + 3600, true) end)
		end
	end
end
ns.Listen("OFFICER_MESSAGE", Heard)
ns.Listen("WHISPER_MESSAGE", Heard)

-- For the page: newest first
function Roster.List()
	local g = ns.G()
	if not g then return {} end
	return Log(g)
end

-- A client that is no longer an officer's keeps none of the log, nor what it was noting it from
ns.Listen("FORGET", function(g, role)
	if type(g) ~= "table" or (role ~= 0 and role ~= 1) then return end
	local held = g.rosterLog ~= nil or g.rosterPlaces ~= nil or g.rosterSeen ~= nil or g.rosterScan ~= nil
	g.rosterLog, g.rosterPlaces, g.rosterSeen, g.rosterScan = nil, nil, nil, nil
	if g == ns.G() then
		seenPlaced, watching, since, firstAsk, outbox = {}, nil, nil, false, {}
	end
	if held then ns.Fire("ROSTERLOG") end
end)

-- Tests reach these
Roster.Pattern, Roster.Remember, Roster.Placed, Roster.Note = Pattern, Remember, Placed, Note
