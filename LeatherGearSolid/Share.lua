local _, ns = ...

local Store, Comm = ns.Store, ns.Comm
local Share = {}
ns.Share = Share

-- Notices, raid nights, signups and profiles are all one kind of record on the wire: an id and a
-- time, and the newest copy wins.

local DAY = 86400

-- A time the game can write as a date: far off, date() gives nothing and the page that shows it breaks
local function When(at)
	return type(at) == "number" and at == at and math.abs(at - ns.Now()) < 400 * DAY
end
local kinds, order = {}, {}

local function Define(def)
	kinds[def.key] = def
	order[#order + 1] = def
end

-- Raid data, which only raiders see: raid nights and signups, specs set for raiders, gear and the raid
-- guide, soft reserves and their SR+ points, and who looted what in guild raids. It goes only between
-- raiders, and a profile reaches anyone else without its raid fields.
local RAID = { E = true, G = true, R = true, K = true, U = true, Z = true, D = true, F = true, L = true }
local RAID_FIELDS = { "ony", "ow", "oq", "ot", "om", "sv" }

local function Sees(def, name)
	return not RAID[def.key] or ns.IsRaider(name)
end

local function NoRaidFields(r)
	for _, field in ipairs(RAID_FIELDS) do r[field] = nil end
end

local function HasRaid(r)
	for _, field in ipairs(RAID_FIELDS) do
		if r[field] ~= nil then return true end
	end
	return false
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

-- Officer records count only when an officer sends them. A member may pass one on, but that copy is
-- kept apart as unconfirmed and dropped when an officer sends the same, or after two weeks.
local UNSURE_MAX, UNSURE_DAYS, UNSURE_ASKS = 60, 14, 5
local passing = false

local function Said(by, sender)
	return type(by) == "string" and (passing or Store.Trusted(by, sender))
end

-- Signups, votes, profiles, recipes and gear (vouch kinds) count only when sent by the member's own character, or by an
-- officer's addon that marks them counted (v). Any other copy is kept as unconfirmed by everyone and
-- never replaces a counted one. All clients hold the same copies so digests match; only what counts
-- differs. An uncounted copy goes out marked u, or it would count when its own member passes it on.
local VOUCH_MAX = 300
-- Confirm requests: ids per message, fast asks, quiet time after a guildmate asked, and the fast and
-- slow retry gaps. Retries slow down so a made-up copy nobody can confirm is not asked all day.
local CONFIRM_IDS, CONFIRM_ASKS, CONFIRM_QUIET, CONFIRM_SOON, CONFIRM_LATER = 12, 3, 45, 600, 6 * 3600

local function Kept(def)
	return def.officer or def.vouch
end

-- Whether unconfirmed copies are kept: officer records by members, signups and votes by everyone
local function Keeps(def)
	return def.vouch or (def.officer and not ns.IsOfficer(ns.Me())) or false
end

-- A signup or vote is valid only under the id "event/name", one per member. Under any other id a
-- made-up copy could sit beside the real one or replace it.
local function Under(id, r)
	return type(r.e) == "string" and type(r.n) == "string" and id == r.e .. "/" .. r.n
end
local function Fits(def, r)
	if def.fits then return def.fits(r) end
	return Under(r.id, r)
end

local function Vouched(def, raw, sender)
	if not def.vouch then return true end
	if raw.u == true then return false end
	return sender == def.owner(raw) or (raw.v == true and ns.IsOfficer(sender))
end

-- Officers mark counted copies v; everyone marks uncounted copies u
local function Wire(def, r)
	if not def.vouch then return r end
	local g = ns.G()
	local counts = g ~= nil and Records(g, def)[r.id] == r
	local bare = def.key == "P" and def.owner(r) ~= ns.Me() and not ns.IsRaider(ns.Me())
	if counts and not ns.IsOfficer(ns.Me()) and not bare then return r end
	local copy = {}
	for k, v in pairs(r) do copy[k] = v end
	copy.got, copy.asks, copy.asked = nil, nil, nil
	if bare then NoRaidFields(copy) end
	if counts and ns.IsOfficer(ns.Me()) then copy.v = true elseif not counts then copy.u = true end
	-- wh: an officer's profile held whole, with any raid fields it has
	if counts and def.key == "P" and ns.IsOfficer(ns.Me()) and not (type(g.bare) == "table" and g.bare[r.id]) then copy.wh = true end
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
		-- Signups and votes expire only with their raid night or poll, not by arrival time, so every
		-- client drops them at once and holdings stay equal.
		if not keeps or (have and have.t >= r.t) or (def.live and not def.live(g, r))
			or ((not def.vouch or not def.live) and (r.got or 0) < now - UNSURE_DAYS * DAY) then unsure[id] = nil end
	end
	-- Answers waiting for a night or poll that never came are dropped after two days
	if def.waits then
		for id, r in pairs(records) do
			if r.t < now - 2 * DAY and not def.live(g, r) then records[id] = nil end
		end
	-- Past their time nobody sees them, so nobody keeps them
	elseif def.expires then
		for id, r in pairs(records) do
			if not def.live(g, r) then records[id] = nil end
		end
	end
	-- Removed ones saved by older versions still carry what they said
	if def.tomb then
		for _, r in pairs(records) do
			if r.x then def.tomb(r) end
		end
	end
end

-- Records we report and pass on, unconfirmed copies included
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

-- What a page lists: confirmed records, plus unconfirmed ones marked as such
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

-- Profiles, recipes, gear and the bank are only shown: where no counted copy is held, the one a
-- guildmate passed on is shown, marked unsure, rather than nothing. A main named in it is not shown,
-- as that would join two players.
local function Unconfirmed(def, r)
	local copy = {}
	for k, v in pairs(r) do copy[k] = v end
	copy.unsure, copy.main, copy.got, copy.asks, copy.asked = true, nil, nil, nil, nil
	-- The bank pages say who saw it
	if type(copy.by) == "string" then copy.by = copy.by .. " (unconfirmed)" end
	return copy
end

function Share.ShownOne(key, id)
	local g, def = ns.G(), kinds[key]
	if not g or not def then return nil end
	local r = Records(g, def)[id]
	if r then return r end
	local maybe = g.maybe and g.maybe[key] and g.maybe[key][id]
	return maybe and (not def.live or def.live(g, maybe)) and Unconfirmed(def, maybe) or nil
end

function Share.Shown(key)
	local g, def, out = ns.G(), kinds[key], {}
	if not g or not def then return out end
	for id, r in pairs(g.maybe and g.maybe[key] or {}) do
		if not def.live or def.live(g, r) then out[id] = Unconfirmed(def, r) end
	end
	for id, r in pairs(Records(g, def)) do out[id] = r end
	return out
end

local BATCH = 4

-- Answers and votes held for a raid night or poll not here yet: a few per member, as one could make up
-- endless nights
local WAITING = 10
local function Waiting(g, def, owner, except)
	local n = 0
	for id, r in pairs(Records(g, def)) do
		if id ~= except and def.owner(r) == owner and not def.live(g, r) then n = n + 1 end
	end
	return n
end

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

local function Newer(g, def, since, upto)
	local list = {}
	for _, r in pairs(Held(g, def)) do
		if r.t > since and (not upto or r.t <= upto) then list[#list + 1] = r end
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

local function Offer(g, def, since, upto)
	Store.Offer("X" .. def.key, function() return Newer(g, def, since, upto) end, Pack(def), BATCH, 2)
end

-- Online and on a version that answers confirm requests
local function CanSay(g, name)
	local m, peer = ns.roster[name], g.peers and g.peers[name]
	return name ~= ns.Me() and m ~= nil and m.online and peer ~= nil and not ns.VersionOlder(peer.v, ns.PRIVATE_SINCE)
end

-- Unconfirmed signups and votes are asked by id of their member and any officer. One client asks,
-- the rest hear the answer.
local asked, askedN = {}, 0
-- Pruned, so a modified addon sending endless ids cannot grow this table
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
			-- Our own record is unconfirmed here only if this computer lost it; an officer may still hold it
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
		if #list > CONFIRM_IDS then Confirm(def) end
	end)
end

-- Profiles kept without their raid fields while the account had no raider. A hello compares only counts
-- and stamps, which still match, so once the account raids again each is asked by id of its member or
-- an officer. Asked again past the half hour a guildmate waits before answering the same asker twice,
-- and given up after a while: the mark stays, asked no more, so the same copy does not mark it again.
local REFILL_SINCE, REFILL_SOON, REFILL_ASKS, REFILL_MAX = "2026.12.11.41", 1900, 3, 8
local function Bare(g)
	g.bare = type(g.bare) == "table" and g.bare or {}
	return g.bare
end
local refilling = false
local function Refill(wait)
	if refilling then return end
	refilling = true
	ns.After(wait or 8 + math.random() * 8, function()
		refilling = false
		local g, def = ns.G(), kinds.P
		if not g or type(g.bare) ~= "table" or not next(g.bare) or not ns.IsRaider(ns.Me()) or (Store.AccountRole(g) or 0) < 1 then return end
		local officerOn = false
		for name in pairs(g.peers or {}) do
			if ns.IsOfficer(name) and CanSay(g, name) then
				officerOn = true
				break
			end
		end
		local records, list, now, wall = Records(g, def), {}, GetTime(), ns.Now()
		for id, e in pairs(g.bare) do
			local r = records[id]
			if type(e) ~= "table" or not r then
				g.bare[id] = nil
			elseif (e.asks or 0) < REFILL_MAX then
				local last = asked["P" .. id]
				local gap = (e.asks or 0) < REFILL_ASKS and REFILL_SOON or CONFIRM_LATER
				if not (last and last > now - CONFIRM_QUIET) and not (e.asked and wall - e.asked < gap)
					and def.live(g, r) and (officerOn or CanSay(g, id)) then
					list[#list + 1] = id
				end
			end
		end
		if #list == 0 then return end
		table.sort(list, function(a, b)
			local x, y = g.bare[a].asks or 0, g.bare[b].asks or 0
			if x ~= y then return x < y end
			return a < b
		end)
		local ids = {}
		for i = 1, math.min(#list, CONFIRM_IDS) do
			local e = g.bare[list[i]]
			e.asks, e.asked = (e.asks or 0) + 1, wall
			Asked("P" .. list[i], now)
			ids[i] = list[i]
		end
		Comm.Send({ k = "Q", xo = { P = ids } }, 2)
		-- Spaced out, as each guildmate answers one asker only so many a minute
		if #list > CONFIRM_IDS then Refill(25 + math.random() * 10) end
	end)
end

Store.helloParts[#Store.helloParts + 1] = function(g, message)
	message.x = {}
	local me = ns.Me()
	for _, def in ipairs(order) do
		-- Left out, as an older version leaves out a kind it does not know: nobody sends it any
		if not Sees(def, me) then
		elseif def.vouch then
			Tidy(g, def)
			-- x: digest of all held copies, which is what older versions compare, so they send nothing
			-- when it matches. xc: digest of the counted ones.
			message.x[def.key] = { Digest(Held(g, def)) }
			message.xc = message.xc or {}
			message.xc[def.key] = { Digest(Live(g, def)) }
			-- Someone online now may confirm what we were passed while away
			if next(Unsure(g, def)) then ns.After(20, function() Confirm(def) end) end
		else
			Tidy(g, def)
			local n, newest = Digest(Live(g, def))
			message.x[def.key] = { n, newest }
			-- xh: members also send a digest with unconfirmed copies, for other members
			if Keeps(def) then
				message.xh = message.xh or {}
				message.xh[def.key] = { Digest(Held(g, def)) }
			end
		end
	end
end

Store.helloHandlers[#Store.helloHandlers + 1] = function(g, m, ask, sender)
	-- Older versions send no x
	if type(m.x) ~= "table" then return end
	local officer, fromOfficer = ns.IsOfficer(ns.Me()), ns.IsOfficer(sender)
	if type(g.bare) == "table" and next(g.bare) and (fromOfficer or g.bare[sender]) then
		-- Its member is on and always answers: one more ask, if given up, at the slow pace
		local e = g.bare[sender]
		if type(e) == "table" and (e.asks or 0) >= REFILL_MAX then e.asks = REFILL_MAX - 1 end
		Refill()
	end
	for _, def in ipairs(order) do
		-- A version older than this kind says nothing of it. Skipped, or it would be sent every record
		-- of it at every hello. So is raid data where either side is no raider.
		local theirs = Sees(def, ns.Me()) and Sees(def, sender) and type(m.x[def.key]) == "table" and m.x[def.key]
		local held = theirs and type(m.xh) == "table" and type(m.xh[def.key]) == "table" and m.xh[def.key] or nil
		local need, give
		if theirs and def.vouch then
			-- Compare all held copies, counted or not
			need, give = Store.Compare(theirs[1], theirs[2], Held(g, def))
			-- Officers also offer what is newer than all the other side counts. Older uncounted copies are
			-- asked for by id instead, or being one short would resend every vote at each hello. Older
			-- versions count all they hold.
			if officer then
				local counted = type(m.xc) == "table" and type(m.xc[def.key]) == "table" and m.xc[def.key] or theirs
				local _, more = Store.Compare(counted[1], counted[2], Live(g, def))
				if more and more > 0 and (not give or more < give) then give = more end
			end
			-- An officer or the record's own member is here and can confirm
			for _, r in pairs(Unsure(g, def)) do
				if fromOfficer or def.owner(r) == sender then
					Confirm(def)
					break
				end
			end
		elseif theirs and (not def.officer or officer or fromOfficer) then
			need, give = Store.Compare(theirs[1], theirs[2], Live(g, def))
		elseif held then
			-- Member to member: compare with unconfirmed copies included
			need, give = Store.Compare(held[1], held[2], Held(g, def))
		end
		if theirs and def.officer then
			-- Officers take officer records only from officers
			if officer and not fromOfficer then need = nil end
			if fromOfficer and not officer then give = nil end
			-- An officer is on: ask again, a few times, for what a member passed us, to get it confirmed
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
		if give then
			local ok, upto = Store.Again(sender, "x" .. def.key, give)
			if ok then Offer(g, def, give, upto) end
		end
	end
end

-- Records answered per guildmate's confirm asks in the last minute: three asks' worth. Each record goes
-- out once in five minutes whoever asks, as the whole guild hears it; askers wait ten.
local confirmFor = {}

Store.queryHandlers[#Store.queryHandlers + 1] = function(g, m, sender)
	local me = ns.Me()
	for key, since in pairs(type(m.x) == "table" and m.x or {}) do
		local def = kinds[key]
		local ok, upto
		if def and type(since) == "number" and Sees(def, me) and Sees(def, sender) then ok, upto = Store.Again(sender, "x" .. key, since) end
		if ok then
			Offer(g, def, since, upto)
		end
	end
	-- Confirm request: the record's own member answers, and any officer
	if type(m.xo) ~= "table" then return end
	local me, officer, now = ns.Me(), ns.IsOfficer(ns.Me()), GetTime()
	local budget = confirmFor[sender]
	if not budget or now - budget.at >= 60 then
		budget = { at = now, n = 0 }
		confirmFor[sender] = budget
	end
	for key, ids in pairs(m.xo) do
		local def = kinds[key]
		if def and def.vouch and type(ids) == "table" and Sees(def, me) and Sees(def, sender) then
			local records, unsure, list, n = Records(g, def), Unsure(g, def), {}, 0
			for _, id in pairs(ids) do
				n = n + 1
				if n > CONFIRM_IDS then break end
				if type(id) == "string" and #id <= 90 then
					-- A guildmate asked: we need not ask too for a while. It does not use up our own asks, or a
					-- member asking over and over could leave us waiting hours to ask.
					Asked(key .. id, now)
					if unsure[id] then unsure[id].asked = ns.Now() end
					local r = records[id]
					-- Not with a profile we hold without its raid fields: it would pass for the whole one
					local bare = key == "P" and type(g.bare) == "table" and g.bare[id]
					if r and not bare and (officer or def.owner(r) == me) and (not def.live or def.live(g, r)) and budget.n < 3 * CONFIRM_IDS
						and Store.Again("*", "xr" .. key .. id, 0) and Store.Again(sender, "xo" .. key .. id, 0) then
						budget.n = budget.n + 1
						list[#list + 1] = r
					end
				end
			end
			if #list > 0 then Store.Offer("X" .. key, function() return list end, Pack(def), BATCH, 2) end
		end
	end
end

Store.handlers.X = function(g, m, sender)
	local def = kinds[m.c]
	if not def or type(m.r) ~= "table" or not Sees(def, ns.Me()) then return end
	local records, changed = Records(g, def), false
	-- Saved per account: a member alt of a raider keeps the fields, but passes none on (Wire)
	local strip = def.key == "P" and Store.AccountRole(g) == 0
	for _, raw in pairs(m.r) do
		-- A time far in the future could never be replaced
		if type(raw) == "table" and type(raw.id) == "string" and #raw.id <= 90 and type(raw.t) == "number" and raw.t < ns.Now() + 900 then
			local have = records[raw.id]
			local vouched = Vouched(def, raw, sender)
			local said = have ~= nil and (type(have.by) ~= "string" or Store.Trusted(have.by, sender))
			if def.vouch and not Fits(def, raw) then
				-- Not under its own event/name id: refused
				said = false
			-- Our own records are ours to say. A newer copy from someone else is answered with ours under a
			-- newer stamp, so a made-up one does not outlive our next login.
			-- A kind the member types in (adopt) takes a newer copy of its own that counts: it was written on
			-- another computer, and this one's saved copy is the older.
			elseif have and def.owner and def.owner(raw) == ns.Me() and def.owner(have) == ns.Me() and raw.t > have.t and not (def.adopt and vouched) then
				-- Capped, or the answer would be too far ahead for anyone to take
				have.t = math.max(raw.t, math.min(raw.t + 1, ns.Now() + 899))
				-- Not at every made-up copy, or one member could keep ours going out; the next hello carries it
				if Store.Again("*", "xr" .. def.key .. raw.id, 0) and Store.Again(sender, "xo" .. def.key .. raw.id, 0) then Send(def, { have }) end
			elseif not have or have.t < raw.t then
				local record = vouched and def.clean(g, raw, sender) or nil
				if record and strip and def.owner(raw) ~= ns.Me() then
					local peer = g.peers and g.peers[sender]
					if HasRaid(record) then
						Bare(g)[raw.id] = {}
					elseif sender == def.owner(raw) or raw.wh == true then
						if type(g.bare) == "table" then g.bare[raw.id] = nil end
					elseif peer and peer.v ~= "?" and not ns.VersionOlder(peer.v, REFILL_SINCE) then
						-- From an officer holding it without the fields: may have had some
						Bare(g)[raw.id] = {}
					end
					NoRaidFields(record)
				end
				if record and def.waits and not def.live(g, raw) and Waiting(g, def, def.owner(raw), raw.id) >= WAITING then record = nil end
				said = record ~= nil
				if record then
					record.id, record.t = raw.id, raw.t
					records[raw.id] = record
					changed = true
					-- A newer profile is asked for afresh, unless it is whole (below)
					if def.key == "P" and not strip and type(g.bare) == "table" and g.bare[raw.id] then g.bare[raw.id] = {} end
				elseif Keeps(def) then
					-- From a guildmate: kept as unconfirmed, and marked heard so the next one need not send it
					local unsure = Unsure(g, def)
					local maybe, n = unsure[raw.id], 0
					for _ in pairs(unsure) do n = n + 1 end
					passing = true
					record = (not maybe or maybe.t < raw.t) and (maybe or n < (def.vouch and VOUCH_MAX or UNSURE_MAX)) and def.clean(g, raw, sender) or nil
					passing = false
					if record and strip then NoRaidFields(record) end
					if record then
						-- A changed signup or vote needs confirming afresh; a changed officer record keeps its
						-- ask count
						record.id, record.t, record.got, record.asks = raw.id, raw.t, ns.Now(), not def.vouch and maybe and maybe.asks or nil
						unsure[raw.id] = record
						changed = true
						if def.vouch then Confirm(def) end
					end
					said = record ~= nil or maybe ~= nil
				end
			elseif def.fuller and have.t == raw.t and vouched and not strip then
				-- Same record, but an older version dropped the fields it does not know
				local record = def.clean(g, raw, sender)
				if record and def.fuller(have, record) then
					record.id, record.t = raw.id, raw.t
					records[raw.id] = record
					changed = true
				elseif record and def.fuller(record, have) then
					-- Ours is fuller: not heard, so ours still goes out to whoever asked
					said = false
				end
			end
			-- Confirmed: the unconfirmed copy is no longer needed
			if Kept(def) and g.maybe and g.maybe[def.key] and g.maybe[def.key][raw.id] and records[raw.id] and records[raw.id].t >= g.maybe[def.key][raw.id].t then
				g.maybe[def.key][raw.id] = nil
				changed = true
			end
			-- An uncounted copy is not marked heard by officers holding a counted one or by its member, so
			-- they still send the counted one
			if said and def.vouch and not vouched and records[raw.id] and (ns.IsOfficer(ns.Me()) or def.owner(raw) == ns.Me()) then said = false end
			if said and def.key == "P" and ns.IsRaider(ns.Me()) and not ns.IsRaider(sender) then said = false end
			-- Whole: from its member, from an officer that says it holds it whole, or with raid fields. A
			-- copy from an officer on this version that does not say so may lack them, and is asked for.
			local held = records[raw.id]
			if def.key == "P" and not strip and vouched and held and held.t == raw.t and def.owner(raw) ~= ns.Me() then
				local peer = g.peers and g.peers[sender]
				if sender == def.owner(raw) or raw.wh == true or HasRaid(held) then
					if type(g.bare) == "table" then g.bare[raw.id] = nil end
				elseif peer and peer.v ~= "?" and not ns.VersionOlder(peer.v, REFILL_SINCE) and not (type(g.bare) == "table" and g.bare[raw.id]) then
					Bare(g)[raw.id] = {}
				end
			end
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
	-- A copy passed on in our name is replaced by our own, stamped at least as new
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

-- A hello compares only record counts and newest stamps, so a change that is not the newest thing
-- either side holds goes unseen. Resending our own records after login covers that.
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
			-- Written under a minute ago: already on its way
			if mine and r.t < now - 60 then list[#list + 1] = r end
		end
		if #list > 0 then Send(def, list, 2) end
	end
end

local function Text(value, limit, lines)
	return Store.Trim(value, limit, lines)
end

local function Member(name)
	return type(name) == "string" and #name <= 48 and (not ns.rosterReady or ns.roster[name] ~= nil)
end

-- Any name, even of someone who has left: refusing such records would leave some clients one short
-- forever, and they would be sent every record at every hello.
local function Named(name)
	return type(name) == "string" and name ~= "" and #name <= 48
end

-- Profiles, recipes and gear are filed under their member's name, so that name is the owner
local function Mine(r)
	return Named(r.id)
end

ns.Listen("FORGET", function(g, role, prev)
	local mine = type(g.mine) == "table" and g.mine or {}
	-- 2026.12.11.40 stripped profiles while the account had no raider, and marked none. It is the version
	-- that began noting roles, so where roles were noted the first run after it marks every profile
	-- without raid fields; a whole answer clears those that never had any.
	if not g.bareDone then
		g.bareDone = true
		if prev ~= nil then
			for id, r in pairs(type(g.profiles) == "table" and g.profiles or {}) do
				if not mine[id] and type(r) == "table" and not HasRaid(r) then Bare(g)[id] = Bare(g)[id] or {} end
			end
		end
	end
	if role >= 1 then
		if g == ns.G() and type(g.bare) == "table" and next(g.bare) then Refill() end
		return
	end
	for _, def in ipairs(order) do
		local field = g[def.field]
		local changed = false
		if RAID[def.key] then
			for id, r in pairs(type(field) == "table" and field or {}) do
				if not (def.owner and mine[def.owner(r)]) then
					field[id] = nil
					changed = true
				end
			end
			if g.maybe and g.maybe[def.key] and next(g.maybe[def.key]) then
				g.maybe[def.key] = nil
				changed = true
			end
		elseif def.key == "P" then
			-- Unconfirmed copies need no mark: they are asked for whole anyway
			for which, list in ipairs({ type(field) == "table" and field or {}, g.maybe and g.maybe.P or {} }) do
				for id, r in pairs(list) do
					if not mine[id] then
						for _, name in ipairs(RAID_FIELDS) do
							if r[name] ~= nil then
								r[name] = nil
								changed = true
								if which == 1 then Bare(g)[id] = {} end
							end
						end
					end
				end
			end
		end
		if changed and g == ns.G() then ns.Fire(def.signal) end
	end
end)

Share.Define, Share.Put, Share.Text, Share.Member, Share.Named, Share.Said, Share.Mine = Define, Put, Text, Member, Named, Said, Mine

-- Notices

-- al: an alert, which every member's addon shows once in a box
Define({
	key = "N", field = "notices", signal = "NOTICES", officer = true, expires = true,
	tomb = function(r) r.title, r.text, r.al = "Notice", "", nil end,
	live = function(_, r) return (r.at or 0) > ns.Now() - 60 * DAY end,
	-- Older versions pass a notice on without al
	fuller = function(have, record) return have.al == nil and record.al ~= nil end,
	clean = function(_, r, sender)
		if not Said(r.by, sender) or not When(r.at) then return nil end
		-- Removed: nobody sees it, so it keeps nothing it said
		if r.x == true then return { by = Store.Name(r.by), at = r.at, title = "Notice", text = "", x = true } end
		return { by = Store.Name(r.by), at = r.at, title = Text(r.title, 60) or "Notice", text = Text(r.text, 400, true) or "", x = r.x == true or nil, al = r.al == true or nil }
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

-- An id not yet taken in that list: two made in the same second get -2, -3 ...
function Share.NewId(field, base)
	local g = ns.G()
	local list = g and g[field] or {}
	local id, n = base, 1
	while list[id] do
		n = n + 1
		id = base .. "-" .. n
	end
	return id
end

-- alert: shown once in a box, with a sound
function Share.PostNotice(title, text, alert)
	local me = ns.Me()
	title, text = Text(title, 60), Text(text, 400, true)
	if not ns.IsOfficer(me) or not title then return false end
	local at = ns.Now()
	return Put("N", Share.NewId("notices", at .. "-" .. me), { by = me, at = at, title = title, text = text or "", al = alert == true or nil }) ~= nil
end

function Share.RemoveNotice(id)
	local g, me = ns.G(), ns.Me()
	local r = g and g.notices and g.notices[id]
	if not r or not ns.IsOfficer(me) then return false end
	return Put("N", id, { by = me, at = r.at, title = "Notice", text = "", x = true }) ~= nil
end

-- Raiders
-- Class and spec officers set for a player, kept by name so they follow the player to any place.
-- Class is kept only for names outside the guild; the game knows guild members' classes. r: a role an
-- officer gave other than the spec's; o: what else the player can do (both since 2026.12.11.51).

Share.ROLE_OK = { Tank = true, ["Off-tank"] = true, Healer = true, DPS = true }
Define({
	key = "R", field = "raiders", signal = "RAID", officer = true, expires = true,
	live = function(_, r) return r.t > ns.Now() - 180 * DAY end,
	-- An older officer's copy of the same record lacks the role fields: ours, with them, is fuller
	fuller = function(have, rec) return (have.r == nil and rec.r ~= nil) or (have.o == nil and rec.o ~= nil) end,
	clean = function(_, r, sender)
		if not Said(r.by, sender) or not Named(r.id) then return nil end
		return { by = Store.Name(r.by), c = Text(r.c, 20), sp = Text(r.sp, 16),
			r = Share.ROLE_OK[r.r] and r.r or nil, o = Share.ROLE_OK[r.o] and r.o or nil }
	end,
})

function Share.Raider(name)
	local g = ns.G()
	local r = g and g.raiders and g.raiders[name]
	if r and (r.c or r.sp or r.r or r.o) and kinds.R.live(g, r) then return r end
end

-- The spec officers set: from the player's raid team place, else the one kept by name
function Share.SpecOf(name)
	local row = ns.Store.PlaceOf and ns.Store.PlaceOf(name)
	local spec = row and ns.Store.RowSpec(row)
	if spec then return spec end
	local known = Share.Raider(name)
	local m = ns.roster[name]
	return known and known.sp and ns.SpecName((m and m.class) or known.c, known.sp) or nil
end

-- Written only when it changes something
function Share.SetRaider(name, class, spec, role, off)
	local g, me = ns.G(), ns.Me()
	if not g or not ns.IsOfficer(me) or not Named(name) then return false end
	class, spec = Text(class, 20), Text(spec, 16)
	spec = spec and ns.SpecName(class or (ns.roster[name] and ns.roster[name].class), spec)
	role, off = Share.ROLE_OK[role] and role or nil, Share.ROLE_OK[off] and off or nil
	local have = Records(g, kinds.R)[name]
	if (have and have.c or nil) == class and (have and have.sp or nil) == spec and (have and have.r or nil) == role and (have and have.o or nil) == off then return true end
	Put("R", name, { by = me, c = class, sp = spec, r = role, o = off })
	return true
end

-- Raid nights a raider said yes to and sat out: attendance was taken and they were not in it. For the
-- officers, so the bench is shared fairly. Returns sat out, and of how many nights they said yes to.
function Share.SatOut(name)
	local g, out, yes = ns.G(), 0, 0
	if not g then return 0, 0 end
	for id, r in pairs(Live(g, kinds.E)) do
		if not r.x and r.came and Share.Answer(id, name) == "yes" then
			yes = yes + 1
			local there = false
			for _, who in ipairs(r.came) do there = there or who == name end
			if not there then out = out + 1 end
		end
	end
	return out, yes
end

-- Raid nights and signups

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
	key = "E", field = "events", signal = "EVENTS", officer = true, expires = true,
	tomb = function(r) r.name, r.note, r.came, r.to, r.ns = "Raid", nil, nil, nil, nil end,
	live = function(_, r) return (r.at or 0) > ns.Now() - 30 * DAY end,
	clean = function(_, r, sender)
		if not Said(r.by, sender) or not When(r.at) then return nil end
		if r.x == true then return { by = Store.Name(r.by), at = r.at, name = "Raid", x = true } end
		-- to: when it ends, the same night. ns: no sign-ups, the guild signs up elsewhere
		local to = type(r.to) == "number" and r.to > r.at and r.to <= r.at + 12 * 3600 and r.to or nil
		return { by = Store.Name(r.by), at = r.at, to = to, ns = r.ns == true or nil, name = Text(r.name, 40) or "Raid", note = Text(r.note, 200), came = CleanNames(r.came), x = r.x == true or nil }
	end,
})

Define({
	key = "G", field = "signups", signal = "EVENTS", owner = function(r) return r.n end, vouch = true, own = true,
	says = function(r) return r.s end,
	-- Counted only for a raid night held here, and timed by it: made-up nights would let one member fill
	-- every guildmate's saved data with answers that never expire. One that comes before its night waits.
	live = function(g, r)
		local event = Held(g, kinds.E)[r.e]
		return event ~= nil and (event.at or 0) > ns.Now() - 30 * DAY
	end,
	waits = true,
	clean = function(_, r)
		if not Named(r.n) or type(r.e) ~= "string" or #r.e > 60 or not STATUS[r.s] or type(r.at) ~= "number" then return nil end
		return { n = Store.Name(r.n), e = r.e, s = r.s, at = r.at }
	end,
})

-- Upcoming raid nights soonest first, or past ones newest first
function Share.Events(past)
	local g, list, now = ns.G(), {}, ns.Now()
	if g then
		for _, r in pairs(Listed(g, kinds.E, "name")) do
			-- Upcoming until four hours after the start, or until its end if later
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
	return Put("E", id, { by = me, at = r.at, name = "Raid", x = true }) ~= nil
end

-- Everyone in the raid group now counts as attending
function Share.RecordAttendance(id)
	local g, me = ns.G(), ns.Me()
	local r = g and g.events and g.events[id]
	local group, grouped = ns.Group()
	if not r or r.x or not ns.IsOfficer(me) or not grouped then return false end
	local names, seen = {}, {}
	for _, name in ipairs(type(r.came) == "table" and r.came or {}) do
		if not seen[name] and #names < 80 then seen[name], names[#names + 1] = true, name end
	end
	for name in pairs(group) do
		if not seen[name] and #names < 80 then seen[name], names[#names + 1] = true, name end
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

-- Raid nights a member attended, out of those where attendance was taken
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

-- Polls
-- Officers ask; each member has one vote, changeable until the poll ends.

Define({
	key = "V", field = "polls", signal = "POLLS", officer = true, expires = true,
	tomb = function(r) r.q, r.o = "Poll", {} end,
	live = function(_, r) return (r.at or 0) > ns.Now() - 60 * DAY end,
	clean = function(_, r, sender)
		if not Said(r.by, sender) or not When(r.at) or not When(r.ends) then return nil end
		if r.x == true then return { by = Store.Name(r.by), at = r.at, ends = r.ends, q = "Poll", o = {}, x = true } end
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
	-- Counted only for a poll held here, like answers to raid nights
	live = function(g, r)
		local poll = Held(g, kinds.V)[r.e]
		return poll ~= nil and (poll.at or 0) > ns.Now() - 60 * DAY
	end,
	waits = true,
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
	local id = Share.NewId("polls", at .. "-" .. me)
	days = math.max(1, math.min(30, math.floor(tonumber(days) or 3)))
	return Put("V", id, { by = me, at = at, ends = at + days * DAY, q = question, o = clean }) and id or nil
end

function Share.RemovePoll(id)
	local g, me = ns.G(), ns.Me()
	local r = g and g.polls and g.polls[id]
	if not r or not ns.IsOfficer(me) then return false end
	return Put("V", id, { by = me, at = r.at, ends = r.ends, q = "Poll", o = {}, x = true }) ~= nil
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

-- Counted signups ("G") or votes ("Y"): guild members only, and only under their own event/name id
function Share.Counted(key)
	local g, def, out = ns.G(), kinds[key], {}
	if not g or not def then return out end
	for id, r in pairs(Records(g, def)) do
		if Under(id, r) and (not ns.rosterReady or ns.roster[r.n]) and def.live(g, r) then out[id] = r end
	end
	return out
end

-- Unconfirmed signups or votes of guild members, where none counts or the counted one differs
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

-- Member profiles
-- Sent by each member's own addon: professions, main character and the Onyxia key.

local PROFESSIONS = {
	"Alchemy", "Blacksmithing", "Enchanting", "Engineering", "Herbalism", "Leatherworking", "Mining", "Skinning", "Tailoring",
	"Cooking", "First Aid", "Fishing",
}
Share.PROFESSIONS = PROFESSIONS
local isProfession = {}
for _, name in ipairs(PROFESSIONS) do isProfession[name] = true end
local DRAKEFIRE_AMULET = 16309
-- Quests leading to the amulet, per faction. Progress is a count, as the Tests of Skulls go in any
-- order. A pair is done if either id is: Forever renumbered The Great Masquerade (99435).
local ONYXIA_CHAIN = {
	Alliance = { 4182, 4183, 4184, 4185, 4186, 4223, 4224, 4241, 4242, 4264, 4282, 4322, 6402, { 99435, 6403 }, 6501, 6502 },
	Horde = { 4903, 4941, 4974, 6566, 6567, 6568, 6569, 6570, 6582, 6583, 6584, 6585, 6601, 6602 },
}
Share.ONYXIA_CHAIN = ONYXIA_CHAIN
-- Quest names in the same order; the faction is told by chain length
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
	key = "P", field = "profiles", signal = "PROFILES", owner = function(r) return r.id end, own = true, vouch = true, fits = Share.Mine,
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
		-- om: one letter per quest, 1 done, 0 not yet
		local mask = type(r.om) == "string" and total and #r.om == total and not r.om:find("[^01]") and r.om or nil
		-- ow: where the key is. 1 worn, 0 in a bag, 2 in the bank
		local worn = r.ony == true and (r.ow == 1 or r.ow == 0 or r.ow == 2) and r.ow or nil
		return { p = skills, main = Text(r.main, 48), ony = r.ony == true or nil, ow = worn, oq = done, ot = total, om = mask, sv = Share.CleanLocks(r.sv) }
	end,
	-- Older versions pass the profile on without sv; a non-raider kept it without any raid field
	fuller = function(have, rec)
		for _, field in ipairs(RAID_FIELDS) do
			if have[field] == nil and rec[field] ~= nil then return true end
		end
		return false
	end,
})

-- Classic lists professions as skill lines; folded headers are opened to read them, then folded again
local function OwnSkills()
	local out, seen = {}, {}
	local function Add(name, rank)
		if isProfession[name] and not seen[name] then
			seen[name] = true
			out[#out + 1] = { name, tonumber(rank) or 0 }
		end
	end
	if GetProfessions and GetProfessionInfo then
		-- GetProfessions leaves gaps for unlearned slots; walked as a list it would stop at the first gap
		-- and lose cooking, fishing and first aid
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

-- The raid needs the amulet worn. 1 worn, 0 in a bag, 2 in the bank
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

-- Quests of the amulet chain done, and the chain length. nil when the game cannot tell which quests
-- are done, or the faction is unknown.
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
	-- Opening a folded skill header fires the event that calls this, so those are ignored for a moment
	Share.reading = true
	local skills, main, ony = OwnSkills(), Text(ns.db.ui.main, 48), HasOnyxiaKey() or nil
	-- The main is account-wide; on the main itself it is left empty
	if main == me then main = nil end
	ns.After(2, function() Share.reading = false end)
	Share.hadKey = ony == true
	-- With the key, quest progress no longer matters
	local oq, ot, om, ow
	if ony then ow = WearsOnyxiaKey() else oq, ot, om = OnyxiaQuests() end
	Share.keyAt = ow
	local have = g.profiles and g.profiles[me]
	-- Until the game says which raids this character is saved to, the last sent list stands
	local sv = Share.CleanLocks(Share.ownLocks) or (have and Share.CleanLocks(have.sv))
	if have and Signature(have.p or {}, have.main, have.ony, have.oq, have.ot, have.om, have.ow, Share.CleanLocks(have.sv)) == Signature(skills, main, ony, oq, ot, om, ow, sv) then return end
	Put("P", me, { p = skills, main = main, ony = ony, ow = ow, oq = oq, ot = ot, om = om, sv = sv })
end

-- Friends
-- Set by officers and kept in the officer notes, so only officers see them. Either way round counts.

function Share.Friends(name)
	return Store.NoteFriends(name)
end

-- Comma-separated names. A unique prefix picks a guild member; other names are kept as typed.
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

-- Ticked or unticked in the picker: added at the end, or taken out
function Share.ToggleFriend(name, friend)
	if not ns.IsOfficer(ns.Me()) or not Named(name) or not Named(friend) or friend == name then return false end
	local list, found = {}, false
	for _, have in ipairs(Store.NoteFriends(name)) do
		if have == friend then found = true else list[#list + 1] = have end
	end
	if not found then
		if #list >= 20 then return false end
		list[#list + 1] = friend
	end
	return Store.SetNoteFriends(name, list)
end

-- Those who named this player and are not named back, added as friends of this player
function Share.AddFriendsBack(name, names)
	if not ns.IsOfficer(ns.Me()) or not Named(name) then return false end
	local list, seen = {}, {}
	for _, have in ipairs(Store.NoteFriends(name)) do
		list[#list + 1], seen[have] = have, true
	end
	for _, friend in ipairs(names) do
		if Named(friend) and friend ~= name and not seen[friend] and #list < 20 then
			list[#list + 1], seen[friend] = friend, true
		end
	end
	return Store.SetNoteFriends(name, list)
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
	return Share.ShownOne("P", name)
end

-- A unique prefix is enough to name a guild member as your main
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

-- Main professions first. The game knows every member's main professions but not their skill; the
-- member's own addon adds the skill and the secondary professions.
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

-- "Tailoring 295, Enchanting", with the skill where known. mainOnly leaves out secondary professions
function Share.ProfessionText(name, mainOnly, separator)
	local parts = {}
	for _, entry in ipairs(Share.ProfessionsOf(name)) do
		if not (mainOnly and SECONDARY[entry[1]]) then parts[#parts + 1] = entry[2] and (entry[1] .. " " .. entry[2]) or entry[1] end
	end
	return table.concat(parts, separator or ", ")
end

-- Every profession known in the guild, as list rows
function Share.Skills()
	local g, rows, names = ns.G(), {}, {}
	for name in pairs(ns.club) do names[name] = true end
	for name in pairs(g and Share.Shown("P") or {}) do names[name] = true end
	for name in pairs(names) do
		if not ns.rosterReady or ns.roster[name] then
			for _, entry in ipairs(Share.ProfessionsOf(name)) do
				rows[#rows + 1] = { name = name, prof = entry[1], skill = entry[2] }
			end
		end
	end
	return rows
end

-- Recipes
-- Each member's known recipes per profession, sent as steps between spell ids so a book stays short.

local DIGITS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
local digitOf = {}
for i = 1, #DIGITS do digitOf[DIGITS:byte(i)] = i - 1 end

-- Spells in rising order, as steps. Five bits a letter; a letter in the upper half means more follow.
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
	key = "C", field = "recipes", signal = "RECIPES", owner = function(r) return r.id end, own = true, vouch = true, fits = Share.Mine,
	live = function(_, r) return not ns.rosterReady or ns.roster[r.id] ~= nil end,
	clean = function(_, r)
		if not Member(r.id) or type(r.r) ~= "table" then return nil end
		local books = {}
		for i = 1, #ns.Recipes.order do
			local entry = r.r[i]
			if type(entry) ~= "table" or not hasRecipes[entry[1]] or type(entry[2]) ~= "string" or #entry[2] > 3000 or entry[2]:find("[^%w_%-]") then break end
			books[i] = { entry[1], entry[2] }
		end
		-- cd: when each cooldown recipe is ready again, server time
		local cd = {}
		for spell, at in pairs(type(r.cd) == "table" and r.cd or {}) do
			-- 0 is ready; no further away than the longest cooldown
			if Share.COOLDOWNS[tonumber(spell)] and type(at) == "number" and at >= 0 and at < ns.Now() + 8 * 86400 then cd[tonumber(spell)] = math.floor(at) end
		end
		return { r = books, cd = next(cd) and cd or nil }
	end,
})

-- Recipes with their own cooldown, and the camp's: Faction Banner, Spinning Wheel and Loom share one hour
Share.COOLDOWNS = {
	[18560] = true, -- Mooncloth
	[17187] = true, [17559] = true, [17560] = true, [17561] = true, [17562] = true, [17563] = true, [17564] = true,
	[17565] = true, [17566] = true, [25146] = true, [11479] = true, [11480] = true, [1317279] = true, -- transmutes
	[1229504] = "camp", [1263425] = "camp", [1263032] = "camp", [1263080] = "camp",
}
-- Camp items, to read the shared camp cooldown from
local CAMP_ITEMS = { 279972, 279973, 279943, 279959 }

-- When a spell, or the camp, can be used again; now when it can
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
	-- In combat cooldowns are secret values: nothing can be read or compared
	if ns.IsSecret(start) or ns.IsSecret(duration) then return nil end
	if type(start) ~= "number" or type(duration) ~= "number" or start <= 0 or duration <= 1.5 then return ns.Now() end
	-- The game keeps a cooldown start in 32-bit milliseconds. One that began before this computer booted
	-- comes back wrapped, 2^32 ms (49.7 days) late: a start in the future means that.
	local WRAP = 4294967.296
	if start > GetTime() + 1 then start = start - WRAP end
	local left = start + duration - GetTime()
	-- Time left longer than the cooldown also means it wrapped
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

-- When each known cooldown recipe is ready, to the minute: a few seconds either way is not news
local function OwnCooldowns()
	local cd, now = {}, ns.Now()
	for spell in pairs(Share.COOLDOWNS) do
		if Knows(spell) then
			local at = ReadyAt(spell)
			-- Unreadable now: report none until the game tells again
			if not at then return nil end
			cd[spell] = at <= now + 60 and 0 or math.floor(at / 60) * 60
		end
	end
	return cd
end

-- Same recipes, each ready, or ready within five minutes of the other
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

-- Sent only when something changed
function Share.UpdateRecipes()
	local g, me = ns.G(), ns.Me()
	if not g then return end
	local books, cd = OwnBooks(), OwnCooldowns()
	-- Cooldowns are secret in combat: try again later
	if not cd then return ns.Debounce("recipes", 30, Share.UpdateRecipes) end
	local have = g.recipes and g.recipes[me]
	-- Right after login the game says "ready" before the spells load, so a written cooldown stands
	-- until its time. The ready time is sent, never the time left.
	local now = ns.Now()
	for spell, at in pairs(cd) do
		local kept = have and have.cd and have.cd[spell]
		if at == 0 and kept and kept > now and kept <= now + 8 * DAY then cd[spell] = kept end
	end
	if BookSignature(have and have.r) == BookSignature(books) and SameCooldowns(have and have.cd, cd) then return end
	-- Right after login the game may not have the spells yet: an empty list then is not news
	if #books == 0 and GetTime() < (Share.recipesFrom or 0) + 120 then return end
	Put("C", me, { r = books, cd = next(cd) and cd or nil })
end

-- When a member can make a cooldown recipe again: nil when none or not known, else server time
function Share.ReadyAt(name, spell)
	if not Share.COOLDOWNS[spell] then return nil end
	-- Our own from the game; where it will not tell, from what was last sent
	local own = name == ns.Me() and ReadyAt(spell)
	if own then return own end
	local record = Share.ShownOne("C", name)
	local at = record and record.cd and record.cd[spell]
	if at == nil then return nil end
	return at
end

-- Per profession, spell to the names that know it. Members who left are not counted.
local crafters
local function Crafters()
	if crafters then return crafters end
	crafters = {}
	local g, valid = ns.G(), {}
	for _, prof in ipairs(ns.Recipes.order) do
		crafters[prof], valid[prof] = {}, {}
		for _, recipe in ipairs(ns.Recipes.list[prof]) do valid[prof][recipe[1]] = true end
	end
	for name, record in pairs(g and Share.Shown("C") or {}) do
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

-- { [profession] = { [spell] = true } }
function Share.MemberRecipes(name)
	local out = {}
	local record = Share.ShownOne("C", name)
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
-- Cooldowns change with every cast: read once within half a minute, however many come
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
-- A quest turned in may be one of the Onyxia key chain
ns.On("QUEST_TURNED_IN", function()
	if Share.started and not Share.hadKey then ns.Debounce("profile", 10, Share.UpdateMe) end
end)
-- Every quest of the chain with whether it is done, for a tooltip. nil with the key, or when the
-- member's addon has not told which are done.
function Share.OnyxiaSteps(profile)
	local names = profile and profile.ot and ONYXIA_NAMES[profile.ot]
	if not names or profile.ony or not profile.om then return nil end
	local out = {}
	for i, name in ipairs(names) do out[i] = { name = name, done = profile.om:sub(i, i) == "1" } end
	return out
end

-- The Onyxia key column: where the key is, quest progress, or no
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

-- Raid lockouts
-- Read by each member's own addon and sent with the profile. Each lockout keeps its end time, so it
-- expires at the reset by itself. sv nil: not known (no or older addon). sv {}: saved to nothing.

local LOCKS_MAX, BOSSES_MAX = 8, 20

-- r: raid name, id: raid ID, at: when it ends, n: bosses, c: how many dead, b: dead bosses by name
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

-- The lockouts still running, sorted by raid; nil when the list is not a table
function Share.CleanLocks(list)
	if type(list) ~= "table" then return nil end
	local out, now = {}, ns.Now()
	for i = 1, LOCKS_MAX do
		if list[i] == nil then break end
		out[#out + 1] = CleanLock(list[i], now)
	end
	-- Sorted so the same lockouts in another order are not taken for a change
	table.sort(out, function(a, b)
		if a.r ~= b.r then return a.r < b.r end
		if (a.id or 0) ~= (b.id or 0) then return (a.id or 0) < (b.id or 0) end
		return a.at < b.at
	end)
	return out
end

-- What the game says this character is saved to; nil while it cannot tell
local function ReadLocks()
	if type(GetNumSavedInstances) ~= "function" or type(GetSavedInstanceInfo) ~= "function" then return nil end
	local secret = type(issecretvalue) == "function" and issecretvalue
	local ok, out = pcall(function()
		local list, now = {}, ns.Now()
		for i = 1, math.min(40, tonumber(GetNumSavedInstances()) or 0) do
			local name, id, reset, _, locked, extended, _, isRaid, _, _, total, killed = GetSavedInstanceInfo(i)
			if secret and (secret(name) or secret(id) or secret(reset) or secret(total) or secret(killed)) then error("secret") end
			reset = tonumber(reset) or 0
			-- An ended lockout stays in the list, not locked, until the next login
			if type(name) == "string" and isRaid and (locked or extended) and reset > 0 and #list < LOCKS_MAX then
				local bosses = {}
				total = math.floor(tonumber(total) or 0)
				if type(GetSavedInstanceEncounterInfo) == "function" then
					for e = 1, math.min(total, BOSSES_MAX) do
						local boss, _, dead = GetSavedInstanceEncounterInfo(i, e)
						if dead and type(boss) == "string" and boss ~= "" then bosses[#bosses + 1] = boss end
					end
				end
				-- To the minute, so the same lockout read twice is not sent again
				list[#list + 1] = { r = name, id = tonumber(id), at = math.floor((now + reset) / 60 + 0.5) * 60, n = total, c = math.max(#bosses, tonumber(killed) or 0), b = bosses }
			end
		end
		return list
	end)
	return ok and out or nil
end

-- Answered by UPDATE_INSTANCE_INFO
local function AskLocks()
	if type(RequestRaidInfo) == "function" then pcall(RequestRaidInfo) end
end
-- At login and after each loading screen, as leaving a raid is one
ns.On("PLAYER_ENTERING_WORLD", function() ns.After(8, AskLocks) end)
-- A boss kill saves the whole group; the game knows a moment later
for _, event in ipairs({ "BOSS_KILL", "ENCOUNTER_END" }) do
	ns.On(event, function() ns.Debounce("locks", 6, AskLocks) end)
end
ns.On("UPDATE_INSTANCE_INFO", function()
	local read = ReadLocks()
	if not read then return end
	Share.ownLocks = read
	if Share.started then ns.Debounce("profile", 3, Share.UpdateMe) end
end)

-- nil when not known, else the lockouts not yet reset
function Share.Locks(profile)
	return profile and Share.CleanLocks(profile.sv) or nil
end

-- How many of a team are saved to each raid and each raid ID: each player once, even when only part
-- of the team is shown or a player has a place in both teams of a forty.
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

-- A player's lockouts, each with how many teammates share its raid ID and how many are saved to the
-- raid on another ID. Second value true when this player is on an ID none of the rest has.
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
