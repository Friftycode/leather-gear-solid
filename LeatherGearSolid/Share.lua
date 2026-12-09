local _, ns = ...

local Store, Comm = ns.Store, ns.Comm
local Share = {}
ns.Share = Share

-- Notices, raid nights, signups and member profiles are all the same thing on the wire: a record with an id
-- and a time, where the newest copy wins. One kind is described once and synced like the rest.

local DAY = 86400
local kinds, order = {}, {}

local function Define(def)
	kinds[def.key] = def
	order[#order + 1] = def
end

local function Records(g, def)
	g[def.field] = g[def.field] or {}
	return g[def.field]
end

-- Old records drop out of the compare on every client at once, so nobody keeps asking for them
local function Live(g, def)
	local records = Records(g, def)
	if not def.live then return records end
	local out = {}
	for id, r in pairs(records) do
		if def.live(g, r) then out[id] = r end
	end
	return out
end

-- What an officer wrote is an officer's word. A member may pass it on so it reaches whoever logs in while no
-- officer is on, but a member's copy proves nothing: it is kept apart, marked unconfirmed, and never stands in
-- for what an officer said. It goes when an officer says the same, or after two weeks.
local UNSURE_MAX, UNSURE_DAYS, UNSURE_ASKS = 60, 14, 5
local passing = false

local function Said(by, sender)
	return type(by) == "string" and (passing or Store.Trusted(by, sender))
end

-- A member's own answer to a raid night and a member's own vote are theirs alone to give. The game says who
-- sent a message and not who wrote the record in it, so a copy counts only when it came from that member's
-- own character, or from an officer's addon that says it counts there (v). Any other copy, passed on by a
-- guildmate, is kept apart as unconfirmed by everyone, officers too: shown as that, counted for nothing, and
-- never put in the place of one that counts. It goes when one that counts and is as new arrives, or with its
-- raid night or poll. Such a kind is marked vouch.
--
-- Everyone holds the same copies either way, so that two sides who compare what they hold find it equal; only
-- what each of them counts differs. A copy that does not count is passed on marked as that (u), by its own
-- member too: said plainly from the character it names, it would count.
local VOUCH_MAX = 300
-- Asking those who can say it to say it: so many at a time, and not while a guildmate has just asked the same.
-- For one copy three times with ten minutes between, and after that every six hours: what nobody can say,
-- a made-up one, is not asked for all day long.
local CONFIRM_IDS, CONFIRM_ASKS, CONFIRM_QUIET, CONFIRM_SOON, CONFIRM_LATER = 12, 3, 45, 600, 6 * 3600

local function Kept(def)
	return def.officer or def.vouch
end

-- Whether what was only passed on is kept here: of what officers wrote by a member, of answers and votes by all
local function Keeps(def)
	return def.vouch or (def.officer and not ns.IsOfficer(ns.Me())) or false
end

-- An answer or a vote is held under its raid night or poll and the name it is for, and under nothing else:
-- one for each. Under an id of its own choosing, a made-up one would stand beside the real one, or in its place.
local function Under(id, r)
	return type(r.e) == "string" and type(r.n) == "string" and id == r.e .. "/" .. r.n
end
local function Fits(r)
	return Under(r.id, r)
end

local function Vouched(def, raw, sender)
	if not def.vouch then return true end
	if raw.u == true then return false end
	return sender == def.owner(raw) or (raw.v == true and ns.IsOfficer(sender))
end

-- As it goes on the wire: what counts here is said to count by an officer's addon, and what does not is said
-- not to by everyone's
local function Wire(def, r)
	if not def.vouch then return r end
	local g = ns.G()
	local counts = g ~= nil and Records(g, def)[r.id] == r
	if counts and not ns.IsOfficer(ns.Me()) then return r end
	local copy = {}
	for k, v in pairs(r) do copy[k] = v end
	copy.got, copy.asks, copy.asked = nil, nil, nil
	if counts then copy.v = true else copy.u = true end
	return copy
end

local function Unsure(g, def)
	g.maybe = g.maybe or {}
	g.maybe[def.key] = g.maybe[def.key] or {}
	return g.maybe[def.key]
end

local function Tidy(g, def)
	if not Kept(def) then return end
	local unsure, records, now, keeps = Unsure(g, def), Records(g, def), ns.Now(), Keeps(def)
	for id, r in pairs(unsure) do
		local have = records[id]
		-- An answer or a vote goes with its raid night or poll, on every computer at once. When each of us got
		-- its copy differs, and so would what each of us holds.
		if not keeps or (have and have.t >= r.t) or (def.live and not def.live(g, r))
			or (not def.vouch and (r.got or 0) < now - UNSURE_DAYS * DAY) then unsure[id] = nil end
	end
end

-- What we tell and hand on: also what we were only passed
local function Held(g, def)
	local live = Live(g, def)
	if not Keeps(def) then return live end
	local out = {}
	for id, r in pairs(Unsure(g, def)) do out[id] = r end
	for id, r in pairs(live) do
		if not out[id] or out[id].t <= r.t then out[id] = r end
	end
	return out
end

-- What a page lists: the confirmed, and the unconfirmed marked as such
local function Listed(g, def, mark)
	local out = {}
	for id, r in pairs(Live(g, def)) do out[id] = r end
	if def.officer and not ns.IsOfficer(ns.Me()) then
		for id, r in pairs(Unsure(g, def)) do
			if not Records(g, def)[id] then
				local copy = {}
				for k, v in pairs(r) do copy[k] = v end
				copy.unsure = true
				copy[mark] = (copy[mark] or "") .. " (unconfirmed)"
				out[id] = copy
			end
		end
	end
	return out
end

local BATCH = 4

local function Send(def, list, line)
	for i = 1, #list, BATCH do
		local batch = {}
		for j = i, math.min(i + BATCH - 1, #list) do
			batch[#batch + 1] = Wire(def, list[j])
			Store.Heard("X" .. def.key, list[j].id, list[j].t)
		end
		Comm.Send({ k = "X", c = def.key, r = batch }, line)
	end
end

local function Newer(g, def, since)
	local list = {}
	for _, r in pairs(Held(g, def)) do
		if r.t > since then list[#list + 1] = r end
	end
	return list
end

local function Digest(records)
	local n, newest = 0, 0
	for _, r in pairs(records) do
		n = n + 1
		if r.t > newest then newest = r.t end
	end
	return n, newest
end

local function Pack(def)
	return function(batch)
		local out = {}
		for i, r in ipairs(batch) do out[i] = Wire(def, r) end
		return { k = "X", c = def.key, r = out }
	end
end

local function Offer(g, def, since)
	Store.Offer("X" .. def.key, function() return Newer(g, def, since) end, Pack(def), BATCH, 2)
end

-- Online, on a version that answers when asked to say what counts with it
local function CanSay(g, name)
	local m, peer = ns.roster[name], g.peers and g.peers[name]
	return name ~= ns.Me() and m ~= nil and m.online and peer ~= nil and not ns.VersionOlder(peer.v, ns.PRIVATE_SINCE)
end

-- An answer or a vote we were only passed is asked of those who can say it so that it counts: the member
-- whose it is, and any officer. Asked by name of the record, a moment after it came, so the answer is that
-- record and no more; one of us asks and the rest hear the answer.
local asked, askedN = {}, 0
-- Noted for as long as it keeps us from asking, and no longer: a changed addon could ask for ids without end
local function Asked(key, now)
	if not asked[key] then
		askedN = askedN + 1
		if askedN > 400 then
			askedN = 0
			for k, at in pairs(asked) do
				if at < now - CONFIRM_QUIET then asked[k] = nil else askedN = askedN + 1 end
			end
			askedN = askedN + 1
		end
	end
	asked[key] = now
end
local function Confirm(def)
	ns.Debounce("xo" .. def.key, 8 + math.random() * 8, function()
		local g = ns.G()
		if not g then return end
		local officerOn = false
		for name in pairs(g.peers or {}) do
			if ns.IsOfficer(name) and CanSay(g, name) then
				officerOn = true
				break
			end
		end
		local list, now, wall = {}, GetTime(), ns.Now()
		for id, r in pairs(Unsure(g, def)) do
			local last = asked[def.key .. id]
			local wait = (r.asks or 0) < CONFIRM_ASKS and CONFIRM_SOON or CONFIRM_LATER
			-- One in our own name is ours only if this computer lost what it held: an officer may hold it
			if not (last and last > now - CONFIRM_QUIET) and not (r.asked and wall - r.asked < wait)
				and (not def.live or def.live(g, r)) and (officerOn or CanSay(g, def.owner(r))) then
				list[#list + 1] = r
			end
		end
		if #list == 0 then return end
		table.sort(list, function(a, b)
			if (a.asks or 0) ~= (b.asks or 0) then return (a.asks or 0) < (b.asks or 0) end
			if a.t ~= b.t then return a.t > b.t end
			return a.id < b.id
		end)
		local ids = {}
		for i = 1, math.min(#list, CONFIRM_IDS) do
			list[i].asks, list[i].asked = (list[i].asks or 0) + 1, wall
			Asked(def.key .. list[i].id, now)
			ids[i] = list[i].id
		end
		Comm.Send({ k = "Q", xo = { [def.key] = ids } }, 2)
		-- The rest in a moment
		if #list > CONFIRM_IDS then Confirm(def) end
	end)
end

Store.helloParts[#Store.helloParts + 1] = function(g, message)
	message.x = {}
	for _, def in ipairs(order) do
		Tidy(g, def)
		if def.vouch then
			-- Answers and votes: all that is held, counting or not. That is what a version from before the two
			-- were kept apart holds and says, and holding the same it sends nothing. xc: what counts of it.
			message.x[def.key] = { Digest(Held(g, def)) }
			message.xc = message.xc or {}
			message.xc[def.key] = { Digest(Live(g, def)) }
			-- What we were passed while away may be said by someone who is on now
			if next(Unsure(g, def)) then ns.After(20, function() Confirm(def) end) end
		else
			local n, newest = Digest(Live(g, def))
			message.x[def.key] = { n, newest }
			-- A member also says what it holds with the unconfirmed counted in, for other members
			if Keeps(def) then
				message.xh = message.xh or {}
				message.xh[def.key] = { Digest(Held(g, def)) }
			end
		end
	end
end

Store.helloHandlers[#Store.helloHandlers + 1] = function(g, m, ask, sender)
	-- A guildmate on an older version knows none of these kinds
	if type(m.x) ~= "table" then return end
	local officer, fromOfficer = ns.IsOfficer(ns.Me()), ns.IsOfficer(sender)
	for _, def in ipairs(order) do
		-- A version from before a kind was added says nothing of it, and would be sent every record of it at
		-- every hello: there is nothing to ask it for and nothing it could take
		local theirs = type(m.x[def.key]) == "table" and m.x[def.key]
		local held = theirs and type(m.xh) == "table" and type(m.xh[def.key]) == "table" and m.xh[def.key]
		local need, give
		if theirs and def.vouch then
			-- Answers and votes: what each side holds, counting or not
			need, give = Store.Compare(theirs[1], theirs[2], Held(g, def))
			-- An officer's addon also gives what is newer than all that counts with the other side: that side
			-- counts none of it yet. What is older and does not count there is asked for by name, by the side
			-- that holds it, where being one short would otherwise bring it every answer and vote at each hello.
			-- A version of before counts all it holds.
			if officer then
				local counted = type(m.xc) == "table" and type(m.xc[def.key]) == "table" and m.xc[def.key] or theirs
				local _, more = Store.Compare(counted[1], counted[2], Live(g, def))
				if more and more > 0 and (not give or more < give) then give = more end
			end
			-- Here is an officer, who may count what we were only passed, or the member whose it is
			for _, r in pairs(Unsure(g, def)) do
				if fromOfficer or def.owner(r) == sender then
					Confirm(def)
					break
				end
			end
		elseif theirs and (not def.officer or officer or fromOfficer) then
			need, give = Store.Compare(theirs[1], theirs[2], Live(g, def))
		elseif held then
			-- Member to member, both able to pass on: what each holds, unconfirmed and all
			need, give = Store.Compare(held[1], held[2], Held(g, def))
		end
		if theirs and def.officer then
			-- An officer takes none of these from a member: it asks none, and a member offers it none
			if officer and not fromOfficer then need = nil end
			if fromOfficer and not officer then give = nil end
			-- An officer is here: ask again for what a member passed us, a few times, to have it confirmed or not
			if fromOfficer and not officer then
				local oldest
				for _, r in pairs(Unsure(g, def)) do
					if (r.asks or 0) < UNSURE_ASKS then
						r.asks = (r.asks or 0) + 1
						if not oldest or r.t < oldest then oldest = r.t end
					end
				end
				if oldest and (not need or oldest - 1 < need) then need = oldest - 1 end
			end
		end
		if need then
			ask.x = ask.x or {}
			ask.x[def.key] = need
		end
		if give then Offer(g, def, give) end
	end
end

Store.queryHandlers[#Store.queryHandlers + 1] = function(g, m)
	for key, since in pairs(type(m.x) == "table" and m.x or {}) do
		local def = kinds[key]
		if def and type(since) == "number" then
			Offer(g, def, since)
		end
	end
	-- Asked to say an answer or a vote so that it counts: the member whose it is says it, and an officer
	if type(m.xo) ~= "table" then return end
	local me, officer, now = ns.Me(), ns.IsOfficer(ns.Me()), GetTime()
	for key, ids in pairs(m.xo) do
		local def = kinds[key]
		if def and def.vouch and type(ids) == "table" then
			local records, unsure, list, n = Records(g, def), Unsure(g, def), {}, 0
			for _, id in pairs(ids) do
				n = n + 1
				if n > CONFIRM_IDS then break end
				if type(id) == "string" and #id <= 90 then
					-- A guildmate asked: we need not ask the same, and it is one time asked for us too
					Asked(key .. id, now)
					if unsure[id] then unsure[id].asks, unsure[id].asked = (unsure[id].asks or 0) + 1, ns.Now() end
					local r = records[id]
					if r and (officer or def.owner(r) == me) and (not def.live or def.live(g, r)) then list[#list + 1] = r end
				end
			end
			if #list > 0 then Store.Offer("X" .. key, function() return list end, Pack(def), BATCH, 2) end
		end
	end
end

Store.handlers.X = function(g, m, sender)
	local def = kinds[m.c]
	if not def or type(m.r) ~= "table" then return end
	local records, changed = Records(g, def), false
	for _, raw in pairs(m.r) do
		-- A time far ahead of ours could never be replaced again
		if type(raw) == "table" and type(raw.id) == "string" and #raw.id <= 90 and type(raw.t) == "number" and raw.t < ns.Now() + 900 then
			local have = records[raw.id]
			local vouched = Vouched(def, raw, sender)
			local said = have ~= nil and (type(have.by) ~= "string" or Store.Trusted(have.by, sender))
			if def.vouch and not Fits(raw) then
				-- Not under its own raid night or poll and name: taken by nobody
				said = false
			-- What we wrote about ourselves is ours to say. A newer copy from someone else is not ours: it is
			-- answered with our own under a newer stamp, so a made-up one does not outlive our next login.
			elseif have and def.owner and def.owner(raw) == ns.Me() and raw.t > have.t then
				have.t = raw.t + 1
				Send(def, { have })
			elseif not have or have.t < raw.t then
				local record = vouched and def.clean(g, raw, sender) or nil
				said = record ~= nil
				if record then
					record.id, record.t = raw.id, raw.t
					records[raw.id] = record
					changed = true
				elseif Keeps(def) then
					-- Passed on by a guildmate: kept as unconfirmed. Said, so the next one need not say it too.
					local unsure = Unsure(g, def)
					local maybe, n = unsure[raw.id], 0
					for _ in pairs(unsure) do n = n + 1 end
					passing = true
					record = (not maybe or maybe.t < raw.t) and (maybe or n < (def.vouch and VOUCH_MAX or UNSURE_MAX)) and def.clean(g, raw, sender) or nil
					passing = false
					if record then
						-- A newer answer or vote is a new thing to have said by its member; what an officer wrote
						-- is asked for no more often for having changed
						record.id, record.t, record.got, record.asks = raw.id, raw.t, ns.Now(), not def.vouch and maybe and maybe.asks or nil
						unsure[raw.id] = record
						changed = true
						if def.vouch then Confirm(def) end
					end
					said = record ~= nil or maybe ~= nil
				end
			elseif def.fuller and have.t == raw.t then
				-- The same record, whole: an older version passes on only the fields it knows
				local record = def.clean(g, raw, sender)
				if record and def.fuller(have, record) then
					record.id, record.t = raw.id, raw.t
					records[raw.id] = record
					changed = true
				end
			end
			-- An officer said it, or the member whose record it is: the unconfirmed copy has done its work
			if Kept(def) and g.maybe and g.maybe[def.key] and g.maybe[def.key][raw.id] and records[raw.id] and records[raw.id].t >= g.maybe[def.key][raw.id].t then
				g.maybe[def.key][raw.id] = nil
				changed = true
			end
			-- A copy that does not count is no stand-in for one that does: an officer who holds one that counts,
			-- and the member whose record it is, still say theirs
			if said and def.vouch and not vouched and records[raw.id] and (ns.IsOfficer(ns.Me()) or def.owner(raw) == ns.Me()) then said = false end
			if said then Store.Heard("X" .. def.key, raw.id, raw.t) end
		end
	end
	if changed then ns.Fire(def.signal) end
end

local function Put(key, id, record)
	local g, def = ns.G(), kinds[key]
	if not g then return nil end
	local records = Records(g, def)
	record.id, record.t = id, records[id] and records[id].t or 0
	-- What a guildmate passed on in our name goes when we say our own, which is the newer of the two
	local passed = def.vouch and g.maybe and g.maybe[key] and g.maybe[key][id]
	if passed then
		record.t = math.max(record.t, passed.t)
		g.maybe[key][id] = nil
	end
	Store.Touch(record)
	records[id] = record
	ns.Debounce("x" .. key .. id, 1.5, function()
		if records[id] then Send(def, { records[id] }) end
	end)
	ns.Fire(def.signal)
	return record
end

-- Said again once after logging in: what this character itself wrote. A hello tells how many records each
-- side holds and the newest stamp among them, so a change to a record shows only while it is the newest thing
-- either side has. One made with nobody online, or held back by the game until logging out, is passed by as
-- soon as a guildmate holds anything newer, and nobody but its writer can know it is missing.
local AGAIN_DAYS = 14
function Share.SayAgain()
	local g, me = ns.G(), ns.Me()
	if not g then return end
	local now, officer = ns.Now(), ns.IsOfficer(me)
	for _, def in ipairs(order) do
		local list = {}
		for _, r in pairs(Live(g, def)) do
			local mine
			if def.officer then
				mine = officer and r.by == me and r.t > now - AGAIN_DAYS * DAY
			elseif def.owner then
				mine = def.owner(r) == me and (def.own or r.t > now - AGAIN_DAYS * DAY)
			else
				mine = def.own and r.id == me
			end
			-- What was written a moment ago is on its way already
			if mine and r.t < now - 60 then list[#list + 1] = r end
		end
		if #list > 0 then Send(def, list, 2) end
	end
end

local function Text(value, limit)
	return Store.Trim(value, limit)
end

local function Member(name)
	return type(name) == "string" and #name <= 48 and (not ns.rosterReady or ns.roster[name] ~= nil)
end

-- A name as names are, of someone in the guild or not. An answer, a vote or a look at the bank by someone who
-- has left since is still what it was: it is taken, so that everyone holds the same records. Refused, those
-- who lack it would hold one record less than the rest for ever, and be sent every record at every hello.
local function Named(name)
	return type(name) == "string" and name ~= "" and #name <= 48
end

Share.Define, Share.Put, Share.Text, Share.Member, Share.Named, Share.Said = Define, Put, Text, Member, Named, Said

-- Notices ------------------------------------------------------------------

-- al: posted as an alert. Every member's addon then shows it once, in a box, where a plain notice waits on
-- the Home page to be read.
Define({
	key = "N", field = "notices", signal = "NOTICES", officer = true,
	live = function(_, r) return (r.at or 0) > ns.Now() - 60 * DAY end,
	-- A guildmate on a version from before the alerts passes a notice on without that it is one
	fuller = function(have, record) return have.al == nil and record.al ~= nil end,
	clean = function(_, r, sender)
		if not Said(r.by, sender) or type(r.at) ~= "number" then return nil end
		return { by = Store.Name(r.by), at = r.at, title = Text(r.title, 60) or "Notice", text = Text(r.text, 400) or "", x = r.x == true or nil, al = r.al == true or nil }
	end,
})

function Share.Notices()
	local g, list = ns.G(), {}
	if g then
		for _, r in pairs(Listed(g, kinds.N, "title")) do
			if not r.x then list[#list + 1] = r end
		end
	end
	table.sort(list, function(a, b) return a.at > b.at end)
	return list
end

-- alert: every member's addon shows it once in a box, with a sound
function Share.PostNotice(title, text, alert)
	local me = ns.Me()
	title, text = Text(title, 60), Text(text, 400)
	if not ns.IsOfficer(me) or not title then return false end
	local at = ns.Now()
	return Put("N", at .. "-" .. me, { by = me, at = at, title = title, text = text or "", al = alert == true or nil }) ~= nil
end

function Share.RemoveNotice(id)
	local g, me = ns.G(), ns.Me()
	local r = g and g.notices and g.notices[id]
	if not r or not ns.IsOfficer(me) then return false end
	return Put("N", id, { by = me, at = r.at, title = r.title, text = "", x = true }) ~= nil
end

-- Raiders --------------------------------------------------------------------
-- The class and the spec the officers set for a player in a raid team are the player's own. They are kept
-- here by the player's name, so they stay when a place is emptied and go into the next place, in any team.
-- A guild member's class is the game's to tell: one is kept only for a name from outside the guild.

Define({
	key = "R", field = "raiders", signal = "RAID", officer = true,
	live = function(_, r) return r.t > ns.Now() - 180 * DAY end,
	clean = function(_, r, sender)
		if not Said(r.by, sender) or not Named(r.id) then return nil end
		return { by = Store.Name(r.by), c = Text(r.c, 20), sp = Text(r.sp, 16) }
	end,
})

function Share.Raider(name)
	local g = ns.G()
	local r = g and g.raiders and g.raiders[name]
	if r and (r.c or r.sp) and kinds.R.live(g, r) then return r end
end

-- The spec the officers set for a player: the one of the player's place in a raid team, else the one kept by
-- the player's name. Only an officer can change it.
function Share.SpecOf(name)
	local row = ns.Store.PlaceOf and ns.Store.PlaceOf(name)
	local spec = row and ns.Store.RowSpec(row)
	if spec then return spec end
	local known = Share.Raider(name)
	local m = ns.roster[name]
	return known and known.sp and ns.SpecName((m and m.class) or known.c, known.sp) or nil
end

-- Written only when it says something new of the player
function Share.SetRaider(name, class, spec)
	local g, me = ns.G(), ns.Me()
	if not g or not ns.IsOfficer(me) or not Named(name) then return false end
	class, spec = Text(class, 20), Text(spec, 16)
	spec = spec and ns.SpecName(class or (ns.roster[name] and ns.roster[name].class), spec)
	local have = Records(g, kinds.R)[name]
	if (have and have.c or nil) == class and (have and have.sp or nil) == spec then return true end
	Put("R", name, { by = me, c = class, sp = spec })
	return true
end

-- Raid nights and signups --------------------------------------------------

local STATUS = { yes = true, maybe = true, no = true }

local function CleanNames(list)
	local out = {}
	if type(list) ~= "table" then return nil end
	for i = 1, 40 do
		if type(list[i]) ~= "string" then break end
		out[i] = Store.Name(list[i])
	end
	return out
end

Define({
	key = "E", field = "events", signal = "EVENTS", officer = true,
	live = function(_, r) return (r.at or 0) > ns.Now() - 30 * DAY end,
	clean = function(_, r, sender)
		if not Said(r.by, sender) or type(r.at) ~= "number" then return nil end
		-- to: when it ends, on the same night. ns: no sign-ups, the guild signs up somewhere else
		local to = type(r.to) == "number" and r.to > r.at and r.to <= r.at + 12 * 3600 and r.to or nil
		return { by = Store.Name(r.by), at = r.at, to = to, ns = r.ns == true or nil, name = Text(r.name, 40) or "Raid", note = Text(r.note, 200), came = CleanNames(r.came), x = r.x == true or nil }
	end,
})

Define({
	key = "G", field = "signups", signal = "EVENTS", owner = function(r) return r.n end, vouch = true, own = true,
	says = function(r) return r.s end,
	live = function(_, r) return (r.at or 0) > ns.Now() - 30 * DAY end,
	clean = function(_, r)
		if not Named(r.n) or type(r.e) ~= "string" or #r.e > 60 or not STATUS[r.s] or type(r.at) ~= "number" then return nil end
		return { n = Store.Name(r.n), e = r.e, s = r.s, at = r.at }
	end,
})

-- Upcoming raid nights first to last, or the past ones newest first
function Share.Events(past)
	local g, list, now = ns.G(), {}, ns.Now()
	if g then
		for _, r in pairs(Listed(g, kinds.E, "name")) do
			-- A raid night stays "upcoming" for four hours after it starts, and until it ends when it ends later
			local over = math.max(r.at + 4 * 3600, r.to or 0)
			if not r.x and (over < now) == (past == true) then list[#list + 1] = r end
		end
	end
	table.sort(list, function(a, b)
		if past then return a.at > b.at end
		return a.at < b.at
	end)
	return list
end

function Share.Event(id)
	local g = ns.G()
	local r = g and g.events and g.events[id]
	return r and not r.x and r or nil
end

function Share.SaveEvent(id, at, name, note, to, noSignups)
	local g, me = ns.G(), ns.Me()
	if not g or not ns.IsOfficer(me) or type(at) ~= "number" then return nil end
	local old = id and g.events and g.events[id]
	id = id or (ns.Now() .. "-" .. me)
	if type(to) ~= "number" or to <= at or to > at + 12 * 3600 then to = nil end
	local record = Put("E", id, { by = me, at = at, to = to, ns = noSignups == true or nil, name = Text(name, 40) or "Raid", note = Text(note, 200), came = old and old.came or nil })
	return record and id or nil
end

function Share.RemoveEvent(id)
	local g, me = ns.G(), ns.Me()
	local r = g and g.events and g.events[id]
	if not r or not ns.IsOfficer(me) then return false end
	return Put("E", id, { by = me, at = r.at, name = r.name, x = true }) ~= nil
end

-- Who is in the raid group right now counts as having been there
function Share.RecordAttendance(id)
	local g, me = ns.G(), ns.Me()
	local r = g and g.events and g.events[id]
	local group, grouped = ns.Group()
	if not r or r.x or not ns.IsOfficer(me) or not grouped then return false end
	local names = {}
	for name in pairs(group) do
		if #names < 40 then names[#names + 1] = name end
	end
	table.sort(names)
	return Put("E", id, { by = me, at = r.at, to = r.to, ns = r.ns, name = r.name, note = r.note, came = names }) ~= nil
end

function Share.Sign(id, status)
	local event = Share.Event(id)
	if not event or event.ns or not STATUS[status] then return false end
	return Put("G", id .. "/" .. ns.Me(), { n = ns.Me(), e = id, s = status, at = event.at }) ~= nil
end

function Share.Answer(id, name)
	local g = ns.G()
	local r = g and g.signups and g.signups[id .. "/" .. name]
	return r and r.s or nil
end

-- Raid nights a member was at, out of those where attendance was taken
function Share.Attendance(name)
	local g, came, taken = ns.G(), 0, 0
	if g then
		for _, r in pairs(Live(g, kinds.E)) do
			if not r.x and r.came then
				taken = taken + 1
				for _, who in ipairs(r.came) do
					if who == name then came = came + 1 end
				end
			end
		end
	end
	return came, taken
end

-- Polls ----------------------------------------------------------------------
-- Officers ask, every member has one vote and may change it until the poll ends.

Define({
	key = "V", field = "polls", signal = "POLLS", officer = true,
	live = function(_, r) return (r.at or 0) > ns.Now() - 60 * DAY end,
	clean = function(_, r, sender)
		if not Said(r.by, sender) or type(r.at) ~= "number" or type(r.ends) ~= "number" then return nil end
		local options = {}
		if type(r.o) == "table" then
			for i = 1, 5 do
				local option = Text(r.o[i], 40)
				if not option then break end
				options[i] = option
			end
		end
		if #options < 2 and not r.x then return nil end
		return { by = Store.Name(r.by), at = r.at, ends = r.ends, q = Text(r.q, 120) or "Poll", o = options, x = r.x == true or nil }
	end,
})

Define({
	key = "Y", field = "votes", signal = "POLLS", owner = function(r) return r.n end, vouch = true, own = true,
	says = function(r) return r.c end,
	live = function(_, r) return (r.at or 0) > ns.Now() - 60 * DAY end,
	clean = function(_, r)
		local choice = tonumber(r.c)
		if not Named(r.n) or type(r.e) ~= "string" or #r.e > 60 or not choice or choice < 1 or choice > 5 or type(r.at) ~= "number" then return nil end
		return { n = Store.Name(r.n), e = r.e, c = math.floor(choice), at = r.at }
	end,
})

-- Open polls first, the one ending soonest on top; then the closed ones, newest first
function Share.Polls()
	local g, list, now = ns.G(), {}, ns.Now()
	if g then
		for _, r in pairs(Listed(g, kinds.V, "q")) do
			if not r.x then list[#list + 1] = r end
		end
	end
	table.sort(list, function(a, b)
		local openA, openB = a.ends > now, b.ends > now
		if openA ~= openB then return openA end
		if openA then return a.ends < b.ends end
		return a.at > b.at
	end)
	return list
end

function Share.Poll(id)
	local g = ns.G()
	local r = g and g.polls and g.polls[id]
	return r and not r.x and r or nil
end

function Share.CreatePoll(question, options, days)
	local me, clean = ns.Me(), {}
	for _, option in ipairs(options or {}) do
		option = Text(option, 40)
		if option and #clean < 5 then clean[#clean + 1] = option end
	end
	question = Text(question, 120)
	if not ns.IsOfficer(me) or not question or #clean < 2 then return nil end
	local at = ns.Now()
	local id = at .. "-" .. me
	days = math.max(1, math.min(30, math.floor(tonumber(days) or 3)))
	return Put("V", id, { by = me, at = at, ends = at + days * DAY, q = question, o = clean }) and id or nil
end

function Share.RemovePoll(id)
	local g, me = ns.G(), ns.Me()
	local r = g and g.polls and g.polls[id]
	if not r or not ns.IsOfficer(me) then return false end
	return Put("V", id, { by = me, at = r.at, ends = r.ends, q = r.q, o = {}, x = true }) ~= nil
end

function Share.Vote(id, choice)
	local poll = Share.Poll(id)
	if not poll or poll.ends <= ns.Now() or not poll.o[choice] then return false end
	return Put("Y", id .. "/" .. ns.Me(), { n = ns.Me(), e = id, c = choice, at = poll.at }) ~= nil
end

function Share.MyVote(id)
	local g = ns.G()
	local r = g and g.votes and g.votes[id .. "/" .. ns.Me()]
	return r and r.c or nil
end

-- The answers ("G") or the votes ("Y") that count: one for each member of the guild and raid night or poll.
-- One in the name of someone who is not in the guild counts for nothing, and neither does one held under
-- anything but its own raid night or poll and name.
function Share.Counted(key)
	local g, def, out = ns.G(), kinds[key], {}
	if not g or not def then return out end
	for id, r in pairs(Records(g, def)) do
		if Under(id, r) and (not ns.rosterReady or ns.roster[r.n]) then out[id] = r end
	end
	return out
end

-- The answers or the votes held as unconfirmed: passed on by a guildmate, and not said by the member whose
-- they are or by an officer. Those of members in the guild that say something else than the one that counts,
-- or where none counts.
function Share.Unconfirmed(key)
	local g, def, out = ns.G(), kinds[key], {}
	if not g or not def or not def.vouch then return out end
	local records = Records(g, def)
	for id, r in pairs(Unsure(g, def)) do
		local have = records[id]
		if Under(id, r) and (not have or (have.t < r.t and def.says(have) ~= def.says(r)))
			and (not def.live or def.live(g, r)) and (not ns.rosterReady or ns.roster[r.n]) then out[id] = r end
	end
	return out
end

-- Votes per option, how many voted, and how many more are held as unconfirmed
function Share.Tally(id)
	local counts, total = { 0, 0, 0, 0, 0 }, 0
	for _, r in pairs(Share.Counted("Y")) do
		if r.e == id and counts[r.c] then
			counts[r.c] = counts[r.c] + 1
			total = total + 1
		end
	end
	local unsure = 0
	for _, r in pairs(Share.Unconfirmed("Y")) do
		if r.e == id then unsure = unsure + 1 end
	end
	return counts, total, unsure
end

-- Member profiles ----------------------------------------------------------
-- What a member's own addon tells the guild: professions, a main character and the Onyxia key.

local PROFESSIONS = {
	"Alchemy", "Blacksmithing", "Enchanting", "Engineering", "Herbalism", "Leatherworking", "Mining", "Skinning", "Tailoring",
	"Cooking", "First Aid", "Fishing",
}
Share.PROFESSIONS = PROFESSIONS
local isProfession = {}
for _, name in ipairs(PROFESSIONS) do isProfession[name] = true end
local DRAKEFIRE_AMULET = 16309
-- The quests that end in the amulet, for each side. The four Tests of Skulls can be done in any order, so
-- how far a member has come is how many of the chain are done, not which one is next. A place with two
-- numbers counts as done when either is: Forever gave The Great Masquerade a number of its own (99435).
local ONYXIA_CHAIN = {
	Alliance = { 4182, 4183, 4184, 4185, 4186, 4223, 4224, 4241, 4242, 4264, 4282, 4322, 6402, { 99435, 6403 }, 6501, 6502 },
	Horde = { 4903, 4941, 4974, 6566, 6567, 6568, 6569, 6570, 6582, 6583, 6584, 6585, 6601, 6602 },
}
Share.ONYXIA_CHAIN = ONYXIA_CHAIN
-- The same quests by name, in the same order. The side is known from how long the chain is.
local ONYXIA_NAMES = {
	[16] = {
		"Dragonkin Menace", "The True Masters (1/6)", "The True Masters (2/6)", "The True Masters (3/6)",
		"The True Masters (4/6)", "The True Masters (5/6)", "The True Masters (6/6)", "Marshal Windsor",
		"Abandoned Hope", "A Crumpled Up Note", "A Shred of Hope", "Jail Break!", "Stormwind Rendezvous",
		"The Great Masquerade", "The Dragon's Eye", "Drakefire Amulet",
	},
	[14] = {
		"Warlord's Command", "Eitrigg's Wisdom", "For The Horde!", "What the Wind Carries",
		"The Champion of the Horde", "The Testament of Rexxar", "Oculus Illusions", "Emberstrife",
		"The Test of Skulls, Scryer", "The Test of Skulls, Somnus", "The Test of Skulls, Chronalis",
		"The Test of Skulls, Axtroz", "Ascension", "Blood of the Black Dragon Champion",
	},
}

Define({
	key = "P", field = "profiles", signal = "PROFILES", owner = function(r) return r.id end, own = true,
	live = function(_, r) return not ns.rosterReady or ns.roster[r.id] ~= nil end,
	clean = function(_, r)
		if not Member(r.id) then return nil end
		local skills = {}
		if type(r.p) == "table" then
			for i = 1, 12 do
				local entry = r.p[i]
				if type(entry) ~= "table" or not isProfession[entry[1]] then break end
				skills[i] = { entry[1], math.max(0, math.min(999, math.floor(tonumber(entry[2]) or 0))) }
			end
		end
		local total = math.floor(tonumber(r.ot) or 0)
		local done = math.floor(tonumber(r.oq) or -1)
		if total < 1 or total > 40 or done < 0 or done > total then done, total = nil, nil end
		-- Which of the quests are done, one letter each: 1 done, 0 not yet
		local mask = type(r.om) == "string" and total and #r.om == total and not r.om:find("[^01]") and r.om or nil
		-- ow: where the key is. 1 worn, 0 in a bag, 2 in the bank
		local worn = r.ony == true and (r.ow == 1 or r.ow == 0 or r.ow == 2) and r.ow or nil
		return { p = skills, main = Text(r.main, 48), ony = r.ony == true or nil, ow = worn, oq = done, ot = total, om = mask, sv = Share.CleanLocks(r.sv) }
	end,
	-- An older version passes the profile on without the raids the member is saved to
	fuller = function(have, rec) return have.sv == nil and rec.sv ~= nil end,
})

-- Classic lists professions as skill lines; a folded header hides them, so it is opened and folded again
local function OwnSkills()
	local out, seen = {}, {}
	local function Add(name, rank)
		if isProfession[name] and not seen[name] then
			seen[name] = true
			out[#out + 1] = { name, tonumber(rank) or 0 }
		end
	end
	if GetProfessions and GetProfessionInfo then
		-- One place per profession, empty for one not learned: walked as a list it would end at the first gap,
		-- and a character with one main profession would lose cooking, fishing and first aid
		local places = { GetProfessions() }
		for place = 1, 6 do
			local index = places[place]
			if index then
				local name, _, rank, _, _, _, _, _, _, _, line = GetProfessionInfo(index)
				if isProfession[name] then Add(name, rank) elseif isProfession[line] then Add(line, rank) end
			end
		end
	end
	if GetNumSkillLines and GetSkillLineInfo then
		local closed = {}
		for i = GetNumSkillLines(), 1, -1 do
			local name, header, expanded = GetSkillLineInfo(i)
			if header and not expanded and ExpandSkillHeader then
				closed[name] = true
				ExpandSkillHeader(i)
			end
		end
		for i = 1, GetNumSkillLines() do
			local name, header, _, rank = GetSkillLineInfo(i)
			if not header and name then Add(name, rank) end
		end
		if next(closed) and CollapseSkillHeader then
			for i = GetNumSkillLines(), 1, -1 do
				local name, header = GetSkillLineInfo(i)
				if header and closed[name] then CollapseSkillHeader(i) end
			end
		end
	end
	table.sort(out, function(a, b) return a[1] < b[1] end)
	return out
end

local function HasOnyxiaKey()
	local count = (C_Item and C_Item.GetItemCount) or GetItemCount
	local ok, have = pcall(count, DRAKEFIRE_AMULET, true)
	return ok and type(have) == "number" and have > 0
end

-- The raid is entered with the amulet round the neck. Where it is: 1 worn, 0 in a bag, 2 in the bank
local function WearsOnyxiaKey()
	if type(GetInventoryItemID) ~= "function" then return nil end
	local ok, id = pcall(GetInventoryItemID, "player", 2)
	if not ok then return nil end
	if id == DRAKEFIRE_AMULET then return 1 end
	local count = (C_Item and C_Item.GetItemCount) or GetItemCount
	local counted, carried = pcall(count, DRAKEFIRE_AMULET, false)
	if not counted or type(carried) ~= "number" then return nil end
	return carried > 0 and 0 or 2
end

-- How many quests of the chain to the amulet are done, and how many there are. Nothing where the game
-- does not tell which quests are done, or the side is unknown.
local function OnyxiaQuests()
	local side = UnitFactionGroup and UnitFactionGroup("player")
	local chain = type(side) == "string" and ONYXIA_CHAIN[side]
	local flagged = (C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted) or IsQuestFlaggedCompleted
	if not chain or type(flagged) ~= "function" then return nil end
	local done, mask = 0, {}
	for i, quest in ipairs(chain) do
		local is = false
		for _, id in ipairs(type(quest) == "table" and quest or { quest }) do
			local ok, yes = pcall(flagged, id)
			if not ok then return nil end
			is = is or yes == true
		end
		if is then done = done + 1 end
		mask[i] = is and "1" or "0"
	end
	return done, #chain, table.concat(mask)
end

local function Signature(skills, main, ony, oq, ot, om, ow, sv)
	local parts = {}
	for i, entry in ipairs(skills) do parts[i] = entry[1] .. entry[2] end
	local saved = {}
	for i, lock in ipairs(sv or {}) do saved[i] = lock.r .. ":" .. (lock.id or "") .. ":" .. lock.at .. ":" .. lock.c end
	return table.concat(parts, ",") .. "|" .. (main or "") .. "|" .. (ony and "1" or "0") .. (ow or "") .. "|" .. (oq or "") .. "/" .. (ot or "") .. "|" .. (om or "")
		.. "|" .. (sv and table.concat(saved, ",") or "?")
end

-- Sent only when something in it changed
function Share.UpdateMe()
	local g, me = ns.G(), ns.Me()
	if not g or not ns.db then return end
	-- Opening a folded skill header fires the same event that asks for this, so those are ignored for a moment
	Share.reading = true
	local skills, main, ony = OwnSkills(), Text(ns.db.ui.main, 48), HasOnyxiaKey() or nil
	-- The main is kept for the whole account: on the main itself it says nothing
	if main == me then main = nil end
	ns.After(2, function() Share.reading = false end)
	Share.hadKey = ony == true
	-- With the key in the bags the way to it no longer matters
	local oq, ot, om, ow
	if ony then ow = WearsOnyxiaKey() else oq, ot, om = OnyxiaQuests() end
	Share.keyAt = ow
	local have = g.profiles and g.profiles[me]
	-- Until the game has said which raids this character is saved to, what was sent before stands
	local sv = Share.CleanLocks(Share.ownLocks) or (have and Share.CleanLocks(have.sv))
	if have and Signature(have.p or {}, have.main, have.ony, have.oq, have.ot, have.om, have.ow, Share.CleanLocks(have.sv)) == Signature(skills, main, ony, oq, ot, om, ow, sv) then return end
	Put("P", me, { p = skills, main = main, ony = ony, ow = ow, oq = oq, ot = ot, om = om, sv = sv })
end

-- Friends ---------------------------------------------------------------------
-- Who is friends with whom, as the officers set it. Kept with the officers' notes, so only officers' addons
-- hold it and only officers see it. Either way round counts: a friend of A is a friend of B too.

function Share.Friends(name)
	return Store.NoteFriends(name)
end

-- Names typed with a comma between them. A few letters are enough for a guild member, as when a player is
-- put on a row; any other name is kept as typed.
function Share.SetFriends(name, text)
	if not ns.IsOfficer(ns.Me()) or not Named(name) then return false end
	local list, seen = {}, {}
	for part in tostring(text or ""):gmatch("[^,]+") do
		part = part:gsub("^%s+", ""):gsub("%s+$", "")
		if part ~= "" and #list < 20 then
			local lower, found, count = part:lower(), nil, 0
			for member in pairs(ns.roster) do
				local l = member:lower()
				if l == lower then found, count = member, 1 break end
				if l:sub(1, #lower) == lower then found, count = member, count + 1 end
			end
			local friend = count == 1 and found or part
			if friend ~= name and not seen[friend] then
				seen[friend] = true
				list[#list + 1] = friend
			end
		end
	end
	if not Store.SetNoteFriends(name, list) then return false end
	return list
end

-- name -> { friend = true }, both ways round
function Share.FriendMap()
	local out = {}
	local function Link(a, b)
		if a == b then return end
		out[a] = out[a] or {}
		out[b] = out[b] or {}
		out[a][b], out[b][a] = true, true
	end
	for name, list in pairs(Store.AllNoteFriends()) do
		for _, friend in ipairs(list) do Link(name, friend) end
	end
	return out
end

function Share.Profile(name)
	local g = ns.G()
	return g and g.profiles and g.profiles[name] or nil
end

-- A few typed letters are enough to name a guild member as your main
function Share.SetMain(text)
	if not ns.db then return end
	text = Text(text, 48)
	if text then
		local lower, found, count = text:lower(), nil, 0
		for name in pairs(ns.roster) do
			local l = name:lower()
			if l == lower then found, count = name, 1 break end
			if l:sub(1, #lower) == lower then found, count = name, count + 1 end
		end
		text = count == 1 and found or text
		if text == ns.Me() then text = nil end
	end
	ns.db.ui.main = text
	Share.UpdateMe()
	return text
end

-- A member's professions, the two main ones first. The game knows the main ones of every member but not
-- their skill; the member's own addon adds the skill, and cooking, first aid and fishing.
local SECONDARY = { Cooking = true, ["First Aid"] = true, Fishing = true }
function Share.ProfessionsOf(name)
	local out, at = {}, {}
	local function Add(entry)
		local i = at[entry[1]]
		if i then
			out[i][2] = entry[2] or out[i][2]
		else
			out[#out + 1] = { entry[1], entry[2] }
			at[entry[1]] = #out
		end
	end
	for _, entry in ipairs(ns.club[name] and ns.club[name].p or {}) do Add(entry) end
	local profile = Share.Profile(name)
	for _, entry in ipairs(profile and profile.p or {}) do Add(entry) end
	table.sort(out, function(a, b)
		if (SECONDARY[a[1]] or false) ~= (SECONDARY[b[1]] or false) then return not SECONDARY[a[1]] end
		return a[1] < b[1]
	end)
	return out
end

-- "Tailoring 295, Enchanting"; the skill where it is known. Main only leaves out cooking, first aid and fishing
function Share.ProfessionText(name, mainOnly, separator)
	local parts = {}
	for _, entry in ipairs(Share.ProfessionsOf(name)) do
		if not (mainOnly and SECONDARY[entry[1]]) then parts[#parts + 1] = entry[2] and (entry[1] .. " " .. entry[2]) or entry[1] end
	end
	return table.concat(parts, separator or ", ")
end

-- Every profession known in the guild, as rows for a list
function Share.Skills()
	local g, rows, names = ns.G(), {}, {}
	for name in pairs(ns.club) do names[name] = true end
	for name in pairs(g and g.profiles or {}) do names[name] = true end
	for name in pairs(names) do
		if not ns.rosterReady or ns.roster[name] then
			for _, entry in ipairs(Share.ProfessionsOf(name)) do
				rows[#rows + 1] = { name = name, prof = entry[1], skill = entry[2] }
			end
		end
	end
	return rows
end

-- Recipes -------------------------------------------------------------------
-- What a member's own addon tells the guild about each of its professions: the recipes that character knows.
-- A book is sent as the steps from one spell to the next, so a tailor's whole book is a few hundred letters.

local DIGITS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
local digitOf = {}
for i = 1, #DIGITS do digitOf[DIGITS:byte(i)] = i - 1 end

-- Spells in rising order. Five bits a letter; a letter in the upper half says the number goes on.
function Share.Pack(spells)
	local out, last = {}, 0
	for _, spell in ipairs(spells) do
		local step = spell - last
		last = spell
		repeat
			local low = step % 32
			step = (step - low) / 32
			local digit = low + (step > 0 and 32 or 0)
			out[#out + 1] = DIGITS:sub(digit + 1, digit + 1)
		until step == 0
	end
	return table.concat(out)
end

function Share.Unpack(text)
	local set, spell, step, scale = {}, 0, 0, 1
	for i = 1, #text do
		local digit = digitOf[text:byte(i)]
		if not digit or scale > 33554432 then return set end
		step = step + (digit % 32) * scale
		if digit >= 32 then
			scale = scale * 32
		else
			spell = spell + step
			set[spell] = true
			step, scale = 0, 1
		end
	end
	return set
end

local hasRecipes = {}
for _, name in ipairs(ns.Recipes.order) do hasRecipes[name] = true end

Define({
	key = "C", field = "recipes", signal = "RECIPES", owner = function(r) return r.id end, own = true,
	live = function(_, r) return not ns.rosterReady or ns.roster[r.id] ~= nil end,
	clean = function(_, r)
		if not Member(r.id) or type(r.r) ~= "table" then return nil end
		local books = {}
		for i = 1, #ns.Recipes.order do
			local entry = r.r[i]
			if type(entry) ~= "table" or not hasRecipes[entry[1]] or type(entry[2]) ~= "string" or #entry[2] > 3000 or entry[2]:find("[^%w_%-]") then break end
			books[i] = { entry[1], entry[2] }
		end
		-- When each cooldown recipe is ready again, as server time
		local cd = {}
		for spell, at in pairs(type(r.cd) == "table" and r.cd or {}) do
			-- 0 is ready; a time no further away than the longest cooldown, a few days
			if Share.COOLDOWNS[tonumber(spell)] and type(at) == "number" and at >= 0 and at < ns.Now() + 8 * 86400 then cd[tonumber(spell)] = math.floor(at) end
		end
		return { r = books, cd = next(cd) and cd or nil }
	end,
})

-- Recipes with a cooldown of their own, and the camp's: Faction Banner, Spinning Wheel and Loom share one hour
Share.COOLDOWNS = {
	[18560] = true, -- Mooncloth
	[17187] = true, [17559] = true, [17560] = true, [17561] = true, [17562] = true, [17563] = true, [17564] = true,
	[17565] = true, [17566] = true, [25146] = true, [11479] = true, [11480] = true, [1317279] = true, -- transmutes
	[1229504] = "camp", [1263425] = "camp", [1263032] = "camp", [1263080] = "camp",
}
-- What is placed at camp, to read the shared cooldown from
local CAMP_ITEMS = { 279972, 279973, 279943, 279959 }

-- When a spell, or the camp, can be used again: now when it can
local function ReadyAt(spell)
	local start, duration
	if Share.COOLDOWNS[spell] == "camp" then
		local read = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
		for _, item in ipairs(CAMP_ITEMS) do
			local ok, a, b = pcall(read, item)
			if ok and (ns.IsSecret(a) or ns.IsSecret(b)) then return nil end
			if ok and type(a) == "number" and type(b) == "number" and b > 1.5 and (not duration or a + b > start + duration) then start, duration = a, b end
		end
	elseif C_Spell and C_Spell.GetSpellCooldown then
		local ok, info = pcall(C_Spell.GetSpellCooldown, spell)
		if ok and type(info) == "table" then start, duration = info.startTime, info.duration end
	elseif GetSpellCooldown then
		local ok, a, b = pcall(GetSpellCooldown, spell)
		if ok then start, duration = a, b end
	end
	-- In a fight the game keeps cooldowns to itself: nothing can be told then, and nothing is compared
	if ns.IsSecret(start) or ns.IsSecret(duration) then return nil end
	if type(start) ~= "number" or type(duration) ~= "number" or start <= 0 or duration <= 1.5 then return ns.Now() end
	-- The game counts a cooldown's start in milliseconds in 32 bits. One that began before this computer was
	-- started comes back wrapped round, 2^32 ms (49.7 days) too late: a start in the future is that.
	local WRAP = 4294967.296
	if start > GetTime() + 1 then start = start - WRAP end
	local left = start + duration - GetTime()
	-- No cooldown is longer than its own length
	if left > duration then left = left - WRAP end
	return ns.Now() + math.max(0, math.floor(left))
end

local function Knows(spell)
	if C_SpellBook and C_SpellBook.IsSpellKnown then
		local ok, known = pcall(C_SpellBook.IsSpellKnown, spell)
		if ok and known then return true end
	end
	if IsPlayerSpell then
		local ok, known = pcall(IsPlayerSpell, spell)
		if ok and known then return true end
	end
	return false
end

local function OwnBooks()
	local books = {}
	for _, prof in ipairs(ns.Recipes.order) do
		local known = {}
		for _, recipe in ipairs(ns.Recipes.list[prof]) do
			if Knows(recipe[1]) then known[#known + 1] = recipe[1] end
		end
		if #known > 0 then
			table.sort(known)
			books[#books + 1] = { prof, Share.Pack(known) }
		end
	end
	return books
end

local function BookSignature(books)
	local parts = {}
	for i, book in ipairs(books or {}) do parts[i] = book[1] .. ":" .. book[2] end
	return table.concat(parts, "|")
end

-- When each cooldown recipe we know is ready, to the minute: a few seconds either way is not news
local function OwnCooldowns()
	local cd, now = {}, ns.Now()
	for spell in pairs(Share.COOLDOWNS) do
		if Knows(spell) then
			local at = ReadyAt(spell)
			-- Not told now: nothing is said of any of them until the game tells again
			if not at then return nil end
			cd[spell] = at <= now + 60 and 0 or math.floor(at / 60) * 60
		end
	end
	return cd
end

-- The same cooldowns: the same recipes, each ready, or ready within a few minutes of the other
local function SameCooldowns(a, b)
	a, b = a or {}, b or {}
	local now = ns.Now()
	for _, pair in ipairs({ { a, b }, { b, a } }) do
		for spell, at in pairs(pair[1]) do
			local other = pair[2][spell]
			if other == nil then return false end
			local readyA, readyB = at <= now, other <= now
			if readyA ~= readyB or (not readyA and math.abs(at - other) > 300) then return false end
		end
	end
	return true
end

-- Sent only when something in it changed
function Share.UpdateRecipes()
	local g, me = ns.G(), ns.Me()
	if not g then return end
	local books, cd = OwnBooks(), OwnCooldowns()
	-- The game keeps cooldowns to itself in a fight: looked at again when it is over
	if not cd then return ns.Debounce("recipes", 30, Share.UpdateRecipes) end
	local have = g.recipes and g.recipes[me]
	-- A cooldown once written down runs until its time. The game answering "ready" before that time, as it
	-- does right after logging in when it has not loaded the spells yet, does not wipe it. Each addon counts
	-- down from the time written, so what is said is the time, never what is left.
	local now = ns.Now()
	for spell, at in pairs(cd) do
		local kept = have and have.cd and have.cd[spell]
		if at == 0 and kept and kept > now and kept <= now + 8 * DAY then cd[spell] = kept end
	end
	if BookSignature(have and have.r) == BookSignature(books) and SameCooldowns(have and have.cd, cd) then return end
	-- Right after logging in the game may not have the spells yet: an empty answer then is not news
	if #books == 0 and GetTime() < (Share.recipesFrom or 0) + 120 then return end
	Put("C", me, { r = books, cd = next(cd) and cd or nil })
end

-- When a member can make a cooldown recipe again: nil when it has none or nobody told, else server time
function Share.ReadyAt(name, spell)
	if not Share.COOLDOWNS[spell] then return nil end
	-- Our own from the game itself; where it will not tell, from what was last written down, as anyone's
	local own = name == ns.Me() and ReadyAt(spell)
	if own then return own end
	local g = ns.G()
	local record = g and g.recipes and g.recipes[name]
	local at = record and record.cd and record.cd[spell]
	if at == nil then return nil end
	return at
end

-- Who can make what: per profession, spell to the names that know it. Members who left are not counted.
local crafters
local function Crafters()
	if crafters then return crafters end
	crafters = {}
	local g, valid = ns.G(), {}
	for _, prof in ipairs(ns.Recipes.order) do
		crafters[prof], valid[prof] = {}, {}
		for _, recipe in ipairs(ns.Recipes.list[prof]) do valid[prof][recipe[1]] = true end
	end
	for name, record in pairs(g and g.recipes or {}) do
		if not ns.rosterReady or ns.roster[name] then
			for _, book in ipairs(record.r or {}) do
				local of = crafters[book[1]]
				for spell in pairs(of and Share.Unpack(book[2]) or {}) do
					if valid[book[1]][spell] then
						of[spell] = of[spell] or {}
						table.insert(of[spell], name)
					end
				end
			end
		end
	end
	return crafters
end

function Share.Crafters(prof)
	return Crafters()[prof] or {}
end

-- One member's recipes, profession by profession: { [profession] = { [spell] = true } }
function Share.MemberRecipes(name)
	local g, out = ns.G(), {}
	local record = g and g.recipes and g.recipes[name]
	for _, book in ipairs(record and record.r or {}) do
		if ns.Recipes.list[book[1]] then out[book[1]] = Share.Unpack(book[2]) end
	end
	return out
end

for _, signal in ipairs({ "RECIPES", "ROSTER" }) do
	ns.Listen(signal, function() crafters = nil end)
end

ns.On("PLAYER_ENTERING_WORLD", function()
	if Share.started then return end
	Share.started = true
	Share.recipesFrom = GetTime()
	ns.After(25, Share.UpdateMe)
	ns.After(40, Share.UpdateRecipes)
end)
-- Cooldowns change with every cast: looked at once within half a minute, however many come
local cooldownSoon = false
for _, event in ipairs({ "SPELL_UPDATE_COOLDOWN", "BAG_UPDATE_COOLDOWN" }) do
	ns.On(event, function()
		if not Share.started or cooldownSoon then return end
		cooldownSoon = true
		ns.After(30, function()
			cooldownSoon = false
			Share.UpdateRecipes()
		end)
	end)
end
for _, event in ipairs({ "NEW_RECIPE_LEARNED", "LEARNED_SPELL_IN_SKILL_LINE", "SPELLS_CHANGED", "TRADE_SKILL_LIST_UPDATE" }) do
	ns.On(event, function()
		if Share.started then ns.Debounce("recipes", 30, Share.UpdateRecipes) end
	end)
end
for _, event in ipairs({ "SKILL_LINES_CHANGED", "CHAT_MSG_SKILL" }) do
	ns.On(event, function()
		if Share.started and not Share.reading then ns.Debounce("profile", 20, Share.UpdateMe) end
	end)
end
-- A quest handed in may be one of the chain to the Onyxia key
ns.On("QUEST_TURNED_IN", function()
	if Share.started and not Share.hadKey then ns.Debounce("profile", 10, Share.UpdateMe) end
end)
-- The Onyxia key as a column or a line shows it: Yes, how far along the quests are, or No
-- Every quest of the chain with whether it is done, for a tooltip. Nothing with the key in the bags, or when
-- the member's addon has not told which ones are done.
function Share.OnyxiaSteps(profile)
	local names = profile and profile.ot and ONYXIA_NAMES[profile.ot]
	if not names or profile.ony or not profile.om then return nil end
	local out = {}
	for i, name in ipairs(names) do out[i] = { name = name, done = profile.om:sub(i, i) == "1" } end
	return out
end

function Share.OnyxiaText(profile, yes, no)
	if not profile then return "" end
	if profile.ony then return profile.ow == 1 and "Worn" or profile.ow == 0 and "In bag" or profile.ow == 2 and "In bank" or yes end
	if profile.oq and profile.ot then return profile.oq .. "/" .. profile.ot end
	return no
end
-- The amulet put on or taken off
ns.On("PLAYER_EQUIPMENT_CHANGED", function(slot)
	if Share.started and Share.hadKey and (slot == nil or slot == 2) then ns.Debounce("profile", 5, Share.UpdateMe) end
end)
ns.On("BAG_UPDATE_DELAYED", function()
	if not Share.started then return end
	local has = HasOnyxiaKey()
	-- Got or lost, or moved between a bag and the bank
	if has ~= (Share.hadKey == true) or (has and WearsOnyxiaKey() ~= Share.keyAt) then ns.Debounce("profile", 5, Share.UpdateMe) end
end)

-- Raid lockouts ----------------------------------------------------------------
-- Which raids the member is saved to, and which bosses are dead there. Only the member's own game can tell, so
-- each addon reads its own and sends it with the profile. A lockout keeps the time it ends, so it is gone at
-- the reset by itself, whether the member logs in again or not, whatever day the reset falls on.
-- sv nil: not known (no addon, or an older one). sv {}: known, and saved to nothing.

local LOCKS_MAX, BOSSES_MAX = 8, 20

-- One lockout as it may be kept: the raid's name, its raid ID, when it ends, how many bosses and which are dead
local function CleanLock(l, now)
	if type(l) ~= "table" then return nil end
	local name, at = Text(l.r, 40), math.floor(tonumber(l.at) or 0)
	if not name or at <= now or at > now + 40 * DAY then return nil end
	local total = math.max(0, math.min(BOSSES_MAX, math.floor(tonumber(l.n) or 0)))
	local bosses = {}
	if type(l.b) == "table" then
		for i = 1, BOSSES_MAX do
			local boss = Text(l.b[i], 40)
			if not boss then break end
			bosses[i] = boss
		end
	end
	local id = tonumber(l.id)
	local dead = math.max(#bosses, math.min(total, math.floor(tonumber(l.c) or 0)))
	return { r = name, id = id and id > 0 and id < 2 ^ 53 and math.floor(id) or nil, at = at, n = math.max(total, dead), c = dead, b = bosses }
end

-- The lockouts still running, sorted by raid; nil when the list is not one
function Share.CleanLocks(list)
	if type(list) ~= "table" then return nil end
	local out, now = {}, ns.Now()
	for i = 1, LOCKS_MAX do
		if list[i] == nil then break end
		out[#out + 1] = CleanLock(list[i], now)
	end
	-- In one order whatever order they came in, so the same lockouts are never taken for a change
	table.sort(out, function(a, b)
		if a.r ~= b.r then return a.r < b.r end
		if (a.id or 0) ~= (b.id or 0) then return (a.id or 0) < (b.id or 0) end
		return a.at < b.at
	end)
	return out
end

-- What the game says this character is saved to. nil while the game cannot tell.
local function ReadLocks()
	if type(GetNumSavedInstances) ~= "function" or type(GetSavedInstanceInfo) ~= "function" then return nil end
	local secret = type(issecretvalue) == "function" and issecretvalue
	local ok, out = pcall(function()
		local list, now = {}, ns.Now()
		for i = 1, math.min(40, tonumber(GetNumSavedInstances()) or 0) do
			local name, id, reset, _, locked, extended, _, isRaid, _, _, total, killed = GetSavedInstanceInfo(i)
			if secret and (secret(name) or secret(id) or secret(reset) or secret(total) or secret(killed)) then error("secret") end
			reset = tonumber(reset) or 0
			-- An ended lockout stays in the game's list until the next login, marked as not locked
			if type(name) == "string" and isRaid and (locked or extended) and reset > 0 and #list < LOCKS_MAX then
				local bosses = {}
				total = math.floor(tonumber(total) or 0)
				if type(GetSavedInstanceEncounterInfo) == "function" then
					for e = 1, math.min(total, BOSSES_MAX) do
						local boss, _, dead = GetSavedInstanceEncounterInfo(i, e)
						if dead and type(boss) == "string" and boss ~= "" then bosses[#bosses + 1] = boss end
					end
				end
				-- To the minute: the same lockout read twice is the same lockout, and is not sent again
				list[#list + 1] = { r = name, id = tonumber(id), at = math.floor((now + reset) / 60 + 0.5) * 60, n = total, c = math.max(#bosses, tonumber(killed) or 0), b = bosses }
			end
		end
		return list
	end)
	return ok and out or nil
end

-- Asked of the server, answered by UPDATE_INSTANCE_INFO
local function AskLocks()
	if type(RequestRaidInfo) == "function" then pcall(RequestRaidInfo) end
end
-- At login, and after each loading screen: leaving a raid is one
ns.On("PLAYER_ENTERING_WORLD", function() ns.After(8, AskLocks) end)
-- A boss killed saves the whole group to the raid; the game knows a moment later
for _, event in ipairs({ "BOSS_KILL", "ENCOUNTER_END" }) do
	ns.On(event, function() ns.Debounce("locks", 6, AskLocks) end)
end
ns.On("UPDATE_INSTANCE_INFO", function()
	local read = ReadLocks()
	if not read then return end
	Share.ownLocks = read
	if Share.started then ns.Debounce("profile", 3, Share.UpdateMe) end
end)

-- The lockouts of a member: nil when not known, else those not yet reset
function Share.Locks(profile)
	return profile and Share.CleanLocks(profile.sv) or nil
end

-- How many of a team are saved to each raid and to each raid ID. The whole team, each player once, even
-- where the page shows a part of it or the player has a place in both teams of a forty.
function Share.LockCounts(rows)
	local ids, seen = {}, {}
	for _, row in ipairs(rows or {}) do
		if row.p and not seen[row.p] then
			seen[row.p] = true
			for _, lock in ipairs(Share.Locks(Share.Profile(row.p)) or {}) do
				local key = lock.r .. ":" .. tostring(lock.id)
				ids[key] = (ids[key] or 0) + 1
				ids[lock.r] = (ids[lock.r] or 0) + 1
			end
		end
	end
	return ids
end

-- A player's lockouts, each with how many more of the team share its raid ID and how many are saved to the
-- raid on another ID. true as the second value when this player is on an ID none of the rest has.
function Share.TeamLocks(name, ids)
	local locks = name and Share.Locks(Share.Profile(name))
	local alone = false
	for _, lock in ipairs(locks or {}) do
		local same = ids[lock.r .. ":" .. tostring(lock.id)] or 1
		lock.mates, lock.others = same - 1, (ids[lock.r] or same) - same
		if lock.mates == 0 and lock.others > 0 then alone = true end
	end
	return locks, alone
end

-- A raid's name short enough for a column
function Share.RaidShort(name)
	local lower = tostring(name or ""):lower()
	if lower:find("onyxia", 1, true) then return "Onyxia" end
	if lower:find("barrow", 1, true) then return "Barrow" end
	if lower:find("hyjal", 1, true) then return "Hyjal" end
	return (tostring(name or ""):match("^(%S+)")) or ""
end

-- One raid with how many bosses are dead, more than one by name only. "" when saved to nothing.
function Share.LocksText(locks)
	if not locks or #locks == 0 then return "" end
	if #locks == 1 then return ("%s %d/%d"):format(Share.RaidShort(locks[1].r), locks[1].c, locks[1].n) end
	local parts = {}
	for i, lock in ipairs(locks) do parts[i] = Share.RaidShort(lock.r) end
	return table.concat(parts, ", ")
end
