local _, ns = ...

local Comm = {}
ns.Comm = Comm

local MAX_DEPTH, MAX_SIZE, PART = 10, 60000, 250
local WHOLE, FIRST, MIDDLE, LAST = "W", "F", "M", "L"

-- Plain data only: strings carry their length, so nothing needs escaping and decoding never runs code
local function encode(v, out, depth)
	local t = type(v)
	if t == "string" then
		v = v:gsub("%z", "")
		out[#out + 1] = "s" .. #v .. ":" .. v
	elseif t == "number" then
		-- Not a number, or endless: nothing the other side could read back
		if v ~= v or v == math.huge or v == -math.huge then v = 0 end
		out[#out + 1] = (v == math.floor(v)) and ("n%.0f;"):format(v) or ("n%.4f;"):format(v)
	elseif t == "boolean" then
		out[#out + 1] = v and "T" or "F"
	elseif t == "table" then
		out[#out + 1] = "{"
		if depth < MAX_DEPTH then
			for k, x in pairs(v) do
				local kt, xt = type(k), type(x)
				if (kt == "string" or kt == "number") and (xt == "string" or xt == "number" or xt == "boolean" or xt == "table") then
					encode(k, out, depth + 1)
					encode(x, out, depth + 1)
				end
			end
		end
		out[#out + 1] = "}"
	end
end

local function decode(s, pos, depth)
	local tag = s:sub(pos, pos)
	if tag == "s" then
		local len, start = s:match("^(%d+):()", pos + 1)
		len = tonumber(len)
		if not len or start + len - 1 > #s then error("string") end
		return s:sub(start, start + len - 1), start + len
	elseif tag == "n" then
		local num, after = s:match("^(%-?[%d%.]+);()", pos + 1)
		num = tonumber(num)
		-- A row of digits long enough reads as endless: no time, count or item is that, and nothing after
		-- it could be compared with it
		if not num or num == math.huge or num == -math.huge or num ~= num then error("number") end
		return num, after
	elseif tag == "T" then
		return true, pos + 1
	elseif tag == "F" then
		return false, pos + 1
	elseif tag == "{" and depth < MAX_DEPTH then
		local t = {}
		pos = pos + 1
		while s:sub(pos, pos) ~= "}" do
			if pos > #s then error("table") end
			local k, v
			k, pos = decode(s, pos, depth + 1)
			v, pos = decode(s, pos, depth + 1)
			if type(k) ~= "string" and type(k) ~= "number" then error("key") end
			t[k] = v
		end
		return t, pos + 1
	end
	error("tag")
end

function Comm.Encode(value)
	local out = {}
	encode(value, out, 0)
	return table.concat(out)
end

function Comm.Decode(text)
	local ok, value = pcall(decode, text, 1, 0)
	return ok and value or nil
end

function Comm.Split(data)
	if #data <= PART then return { WHOLE .. data } end
	local parts = {}
	for pos = 1, #data, PART do
		local last = pos + PART > #data
		parts[#parts + 1] = ((pos == 1) and FIRST or last and LAST or MIDDLE) .. data:sub(pos, pos + PART - 1)
	end
	return parts
end

-- The server allows a burst of ten messages per prefix and then one a second; more than that is dropped silently
local BURST, RETRY = 10, { [3] = true, [8] = true, [9] = true, [11] = true }
local tokens, lastFill, ticker, failures, holdUntil = BURST, 0, nil, 0, 0
local GIVE_UP = 3

-- Whether the game carries a whisper between addons at all: found out by whispering ourselves once after
-- logging in, and by every whisper a guildmate's addon gets through to us. state: true it does, false it does
-- not, nil not known yet. code: what the game answered the last whisper it would not take.
local probe = { tries = 0 }

-- Three lines: what was just done, answers to a guildmate's question, and the long list of known loot. A
-- loot award must not wait minutes behind a list a newcomer asked for. A message is sent whole before the
-- next is chosen: the receiver joins parts by sender, and a second message begun in between would ruin both.
local LINES, LIMIT = 3, 400
local lines, waiting, current = { {}, {}, {} }, { 0, 0, 0 }, nil

local function Parts(message, line, channel, target)
	message.p = ns.PROTOCOL
	local parts = Comm.Split(Comm.Encode(message))
	parts.line, parts.channel, parts.target = line, channel, target
	waiting[line] = waiting[line] + #parts
	return parts
end

-- A long answer waits as a function and is asked for its next message only when its turn has come, so that
-- it can leave out what a guildmate sent in the meantime. It is done when it returns nothing.
local function Next()
	for line = 1, LINES do
		local queue = lines[line]
		while queue[1] do
			if type(queue[1]) ~= "function" then return table.remove(queue, 1) end
			-- Where it goes is the answer's own to say: nothing said is the guild
			local ok, message, channel, target = pcall(queue[1])
			if ok and type(message) == "table" then return Parts(message, line, channel, target) end
			table.remove(queue, 1)
			waiting[line] = waiting[line] - 1
			if not ok then geterrorhandler()(message) end
		end
	end
end

local function Pump()
	local lockdown = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
	local now = GetTime()
	if now < holdUntil or (lockdown and lockdown()) then return end
	tokens = math.min(BURST, tokens + (now - lastFill))
	lastFill = now
	while tokens >= 1 do
		current = current or Next()
		if not current then break end
		local ok, result = pcall(C_ChatInfo.SendAddonMessage, ns.PREFIX, current[1], current.channel or "GUILD", current.target)
		if not ok or RETRY[result] then
			-- Held back by the game (throttle, boss fight, inside an instance): keep it and wait longer each time.
			-- The record is saved either way, so the next hello carries it if we log out first.
			failures = math.min(failures + 1, 30)
			-- A throttle, a boss fight or an instance passes, and a guild message waits for that as long as it
			-- takes. The officers' channel is different: where the game will not let us speak there the refusal
			-- never passes, and everything behind that message would wait for ever. It is given up after a few
			-- tries, and the notes go round again with the next hello.
			local refused = ok and type(result) == "number" and result ~= 3 and result ~= 8 and result ~= 11
			current.tries = (current.channel and refused) and (current.tries or 0) + 1 or 0
			if current.tries >= GIVE_UP then
				if current.channel == "WHISPER" then probe.code = result end
				waiting[current.line] = waiting[current.line] - #current
				current, failures = nil, 0
				return
			end
			holdUntil = now + failures
			tokens = 0
			return
		end
		failures = 0
		current.tries = 0
		-- Taken off our hands and still not sent: the game says why with a number of its own
		if current.channel == "WHISPER" and type(result) == "number" and result ~= 0 then probe.code = result end
		table.remove(current, 1)
		waiting[current.line] = waiting[current.line] - 1
		if not current[1] then current = nil end
		tokens = tokens - 1
	end
	if not current and waiting[1] + waiting[2] + waiting[3] == 0 and ticker then
		ticker:Cancel()
		ticker = nil
	end
end

-- line: nil or 1 for something just done, 2 for an answer, 3 for the list of known loot. channel: nil for the
-- guild, "OFFICER" for what only those who read officer chat may see; the game itself keeps it from the rest,
-- "WHISPER" with a target for what one guildmate alone may see.
function Comm.Send(message, line, channel, target)
	if channel == "WHISPER" and (type(target) ~= "string" or target == "") then return end
	if not IsInGuild() or not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
	line = line or 1
	if waiting[line] > LIMIT then return end
	if type(message) == "function" then
		lines[line][#lines[line] + 1] = message
		waiting[line] = waiting[line] + 1
	else
		lines[line][#lines[line] + 1] = Parts(message, line, channel, target)
	end
	if not ticker then ticker = C_Timer.NewTicker(0.5, Pump) end
	Pump()
end

function Comm.Waiting()
	return waiting[1] + waiting[2] + waiting[3]
end

-- A whisper to ourselves: it comes back if the game carries whispers between addons. Tried three times, a
-- while apart, before it is taken that it does not.
local PROBE_WAIT, PROBE_TRIES = 25, 3
function Comm.Probe()
	local m = ns.roster[ns.Me()]
	if probe.state ~= nil or probe.pending or not m or type(m.full) ~= "string" or not IsInGuild() then return end
	probe.tries = probe.tries + 1
	probe.pending, probe.nonce = true, ("%d-%d"):format(math.random(1000000000), probe.tries)
	Comm.Send({ k = "PING", x = probe.nonce }, 2, "WHISPER", m.full)
	ns.After(PROBE_WAIT, function()
		probe.pending = nil
		if probe.state ~= nil then return end
		if probe.tries >= PROBE_TRIES then
			probe.state = false
			ns.Fire("WHISPERS")
		else
			Comm.Probe()
		end
	end)
end

-- true: the game carries whispers between addons. false: it does not. nil: not known yet. With it the number
-- the game gave for the last whisper it refused, if it gave one.
function Comm.Whispers()
	return probe.state, probe.code
end

local function Carried()
	if probe.state == true then return end
	probe.state = true
	ns.Fire("WHISPERS")
end

-- The same character: the same name, and the same server where both name one
local function SameName(a, b)
	if a == b then return true end
	local an, as = a:match("^([^%-]+)%-?(.*)$")
	local bn, bs = b:match("^([^%-]+)%-?(.*)$")
	return an ~= nil and an == bn and (as == "" or bs == "" or as == bs)
end

local partial = {}

local function Receive(prefix, text, channel, sender)
	if prefix ~= ns.PREFIX or (channel ~= "GUILD" and channel ~= "OFFICER" and channel ~= "WHISPER") or ns.IsSecret(text) or ns.IsSecret(sender) then return end
	local name = ns.Short(sender)
	local own = name == ns.Me()
	if own and channel ~= "WHISPER" then return end
	if channel == "WHISPER" then
		-- Anyone in the game can whisper anyone. Only a guild member's whisper is read, and only under the very
		-- name the member list has: the same first name and surname on another server is somebody else.
		local m = ns.roster[name]
		if not m or type(m.full) ~= "string" or type(sender) ~= "string" or not SameName(m.full, sender) then return end
	end
	-- Parts of an officers' message and a guild message are joined apart
	if channel == "OFFICER" then name = name .. "\0" elseif channel == "WHISPER" then name = name .. "\1" end
	local control, body = text:sub(1, 1), text:sub(2)
	local whole
	if control == WHOLE then
		whole = body
	elseif control == FIRST then
		partial[name] = { body, size = #body }
	elseif partial[name] then
		local p = partial[name]
		p[#p + 1] = body
		p.size = p.size + #body
		if p.size > MAX_SIZE then
			partial[name] = nil
		elseif control == LAST then
			whole = table.concat(p)
			partial[name] = nil
		end
	end
	if not whole then return end
	local message = Comm.Decode(whole)
	if type(message) == "table" and message.p == ns.PROTOCOL and type(message.k) == "string" then
		if own then
			-- Our own whisper come back: the game carries them
			if message.k == "PING" and message.x == probe.nonce then Carried() end
			return
		end
		if channel == "WHISPER" then Carried() end
		if channel == "OFFICER" then
			ns.Fire("OFFICER_MESSAGE", message, ns.Short(sender))
		elseif channel == "WHISPER" then
			ns.Fire("WHISPER_MESSAGE", message, ns.Short(sender))
		else
			ns.Fire("MESSAGE", message, name)
		end
	end
end

ns.On("CHAT_MSG_ADDON", Receive)
ns.Listen("READY", function()
	if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(ns.PREFIX) end
end)
