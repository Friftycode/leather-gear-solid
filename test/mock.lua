local DIR = ROOT .. "LeatherGearSolid/"
-- The files as the addon's own list has them, in its order
local function Files(dir)
	local out = {}
	for line in io.lines(dir .. "LeatherGearSolid.toc") do
		local file = line:match("^%s*([%w_]+%.lua)%s*$")
		if file then out[#out + 1] = file end
	end
	return out
end
clock, timers, clients, sent = 1000, {}, {}, 0
OBJECTS = {}
local BASE = 1796100000

-- Every frame, texture and text remembers its size and anchors, so a test can work out where it sits
local function Stub(parent)
	local o = { handlers = {}, shown = true, text = "", parent = parent, points = {} }
	local fixed = {
		SetSize = function(self, w, h) self.w, self.h = w, h end,
		SetWidth = function(self, w) self.w = w end, SetHeight = function(self, h) self.h = h end,
		ClearAllPoints = function(self) self.points, self.all = {}, nil end,
		SetAllPoints = function(self, other) self.all = type(other) == "table" and other or true end,
		SetPoint = function(self, point, a, b2, c2, d)
			local rel, relPoint, x, y
			if type(a) == "number" then x, y = a, b2 elseif type(a) == "table" then rel, relPoint, x, y = a, b2, c2, d end
			self.points[#self.points + 1] = { point, rel, type(relPoint) == "string" and relPoint or point, x or 0, y or 0 }
		end,
		SetScript = function(self, k, f) self.handlers[k] = f end,
		HookScript = function(self, k, f) local old = self.handlers[k]; self.handlers[k] = function(...) if old then old(...) end f(...) end end,
		GetScript = function(self, k) return self.handlers[k] end,
		CreateTexture = function(self, _, layer) local t = Stub(self) if RECORD then t.isTex, t.p_layer = true, layer end return t end,
		CreateFontString = function(self, _, layer, font) local fs = Stub(self) fs.isText = true if RECORD then fs.p_layer, fs.p_font = layer, font end return fs end,
		SetText = function(self, t) self.text = t; if self.handlers.OnTextChanged then self.handlers.OnTextChanged(self, false) end end,
		GetText = function(self) return self.text end,
		Show = function(self) self:SetShown(true) end, Hide = function(self) self:SetShown(false) end,
		SetShown = function(self, v)
			local was = self.shown
			self.shown = v and true or false
			if was and not self.shown and self.handlers.OnHide then self.handlers.OnHide(self) end
		end,
		SetEnabled = function(self, v) self.disabled = not v end,
		GetFontString = function(self) local fs = rawget(self, "fontString") if not fs then fs = Stub() fs.text = rawget(self, "text") rawset(self, "fontString", fs) end return fs end,
		IsShown = function(self) return self.shown end, IsVisible = function(self) return self.shown end,
		-- As the game does it: a text put into a height it does not fit is cut there, and then says the height
		-- it was cut to. A text with no height set says nothing, as a client without the question.
		GetStringHeight = function(self)
			local h = rawget(self, "h")
			if not rawget(self, "isText") or not h or h <= 0 then return nil end
			-- About six wide a letter, so a wide text holds more of them in a line than a narrow one
			local per = math.max(10, math.floor((rawget(self, "w") or 360) / 6))
			local lines = math.max(1, math.ceil(#tostring(rawget(self, "text") or "") / per))
			return math.min(lines * 14, math.max(14, math.floor(h / 14) * 14))
		end,
		GetStringWidth = function(self)
			-- For the preview pictures: about as wide as the game would draw it
			if RECORD then
				local text = tostring(rawget(self, "text") or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "xx")
				return #text * ((rawget(self, "p_font") or ""):find("Small") and 5.0 or (rawget(self, "p_font") or ""):find("Large") and 8.0 or 5.9)
			end
			return 80
		end, GetWidth = function(self) return rawget(self, "w") or 140 end,
		GetFont = function() return "font", 12, "" end, HasFocus = function(self) return rawget(self, "focus") == true end,
		SetFocus = function(self) self.focus = true if self.handlers.OnEditFocusGained then self.handlers.OnEditFocusGained(self) end end,
		ClearFocus = function(self) local had = self.focus self.focus = false if had and self.handlers.OnEditFocusLost then self.handlers.OnEditFocusLost(self) end end, GetCenter = function() return 0, 0 end,
		GetEffectiveScale = function() return 1 end, RegisterEvent = function(self, e) if e == "NOPE_EVENT" then error("x") end end,
		Click = function(self, ...) if self.handlers.OnClick then self.handlers.OnClick(self, ...) end end,
		-- The game's dropdown keeps what fills its menu: a test can open it and pick every choice
		SetupMenu = function(self, fn) rawset(self, "menuSetup", fn) end,
	}
	OBJECTS[#OBJECTS + 1] = o
	-- For the preview pictures every other call is kept with what it was given, so a page can be drawn from it
	return setmetatable(o, { __index = function(_, k)
		if fixed[k] then return fixed[k] end
		if RECORD then
			-- As in the game: a method answers, a field never set is nil
			if type(k) == "string" and k:find("^[A-Z]") then
				return function(self, ...) if type(self) == "table" then rawset(self, "c_" .. k, { ... }) end end
			end
			return nil
		end
		-- As in the game here too: a method answers, a field never set is nil
		if not (type(k) == "string" and k:find("^[A-Z]")) then return nil end
		return function() end
	end })
end

-- Where something sits, in the coordinates of whichever ancestor has a rect set by hand: left, top, right
-- and bottom, with y growing downward. nil when its anchors do not say.
function Rect(f, depth)
	depth = depth or 0
	if type(f) ~= "table" or depth > 40 then return nil end
	local known = rawget(f, "rect")
	if known then return known end
	local all = rawget(f, "all")
	if all then return Rect(all == true and rawget(f, "parent") or all, depth + 1) end
	local l, t, r, b, cx, cy
	for _, p in ipairs(rawget(f, "points") or {}) do
		local ref = Rect(p[2] or rawget(f, "parent"), depth + 1)
		if not ref then return nil end
		local rp = p[3]
		local ax = rp:find("LEFT") and ref.l or rp:find("RIGHT") and ref.r or (ref.l + ref.r) / 2
		local ay = rp:find("TOP") and ref.t or rp:find("BOTTOM") and ref.b or (ref.t + ref.b) / 2
		ax, ay = ax + p[4], ay - p[5]
		if p[1]:find("LEFT") then l = ax elseif p[1]:find("RIGHT") then r = ax else cx = ax end
		if p[1]:find("TOP") then t = ay elseif p[1]:find("BOTTOM") then b = ay else cy = ay end
	end
	local w, h = rawget(f, "w"), rawget(f, "h")
	if rawget(f, "isText") then w, h = w or 0, h or 12 end
	if not l and r and w then l = r - w elseif not l and cx and w then l = cx - w / 2 end
	if not r and l and w then r = l + w end
	if not t and b and h then t = b - h elseif not t and cy and h then t = cy - h / 2 end
	if not b and t and h then b = t + h end
	if l and t and r and b then return { l = l, t = t, r = r, b = b } end
end

-- db: the saved data of an account that has played before, as another character of it left them
function NewClient(first, surname, guild, rankIndex, roster, db)
	local env = setmetatable({}, { __index = _G })
	local full = first .. " " .. surname
	-- Rank 0 and 1 read officer chat, as the game's default ranks do
	local c = { env = env, name = full, guild = guild, inbox = {}, officerChat = rankIndex <= 1 }
	env._G = env
	c.frames = {}
	env.CreateFrame = function(kind, name, parent, template) local f = Stub(parent); if name then env[name] = f end; f.kind = kind; if RECORD then f.p_template = template end; c.eventFrame = c.eventFrame or f; c.frames[#c.frames + 1] = f; return f end
	env.CreateFont = function() return Stub() end
	env.UIParent, env.Minimap, env.GameTooltip, env.ItemRefTooltip = Stub(), Stub(), Stub(), Stub()
	c.printed = {}
	env.GameFontHighlight, env.DEFAULT_CHAT_FRAME = Stub(), { AddMessage = function(_, t) c.lastPrint = t; c.printed[#c.printed + 1] = t; if VERBOSE then print("[" .. first .. "] " .. t) end end }
	env.LeatherGearSolidDB = db
	env.UISpecialFrames, env.SlashCmdList = {}, {}
	env.CLASS_ICON_TCOORDS = setmetatable({}, { __index = function() return { 0, 0.25, 0, 0.25 } end })
	env.tinsert, env.wipe = table.insert, function(t) for k in pairs(t) do t[k] = nil end return t end
	env.hooksecurefunc = function() end
	env.GetTime = function() return clock end
	env.GetServerTime = function() return BASE + math.floor(clock) end
	env.time, env.date = function(t) if type(t) == "table" then return os.time(t) end return env.GetServerTime() end, os.date
	env.UnitName = function(u) if u == "player" then return first, surname end end
	env.IsInGuild = function() return guild ~= nil end
	env.GetGuildInfo = function() return guild, "Rank" .. rankIndex, rankIndex end
	env.GetNumGuildMembers = function() return #roster end
	env.GetGuildRosterInfo = function(i) local r = roster[i]; return r[1] .. "-77", "Rank" .. r[2], r[2], 60, r[3], "", r[4] or "", r[5] or "", r.offline ~= true, 0, r[3]:upper(), 0, 0, false, false, 0, "Player-77-" .. i end
	env.GetNumGroupMembers = function() return 0 end
	env.IsInRaid, env.IsInGroup = function() return false end, function() return false end
	env.IsInInstance = function() return c.inRaid, c.inRaid and "raid" or "none" end
	env.GetInstanceInfo = function() return "Barrow Deeps" end
	env.GetNumLootItems = function() return 0 end
	env.PlaySound = function() end
	-- nothing is loaded, unless a test says what the client knows
	env.GetItemInfo = function(id) if c.itemInfo then return c.itemInfo(id) end return nil end
	-- the recipes this character knows, by spell
	c.spells = {}
	env.IsPlayerSpell = function(id) return c.spells[id] == true end
	env.GetItemInfoInstant = function(id) return id, "Armor", "Cloth", "INVTYPE_HEAD", 134400 end
	env.INVTYPE_HEAD = "Head"
	local version = ADDON_VERSION or "test"
	env.GetAddOnMetadata = function() return version end
	-- The game's error handler, which an addon may wrap with its own
	local handler = function(e) print("LUA ERROR", e) ERRORS = (ERRORS or 0) + 1 end
	env.geterrorhandler = function() return handler end
	env.seterrorhandler = function(fn) handler = fn end
	env.debugstack = function() return "stack" end
	env.C_Timer = {
		After = function(d, f) timers[#timers + 1] = { at = clock + d, f = f, c = c } end,
		NewTicker = function(d, f) local t = { cancelled = false }; local function tick() if t.cancelled then return end f(t) timers[#timers + 1] = { at = clock + d, f = tick, c = c } end; timers[#timers + 1] = { at = clock + d, f = tick, c = c }; t.Cancel = function() t.cancelled = true end; return t end,
	}
	env.C_ChatInfo = {
		RegisterAddonMessagePrefix = function() end,
		InChatMessagingLockdown = function() return c.lockdown end,
		SendAddonMessage = function(prefix, text, channel, target)
			assert(#text <= 255, "too long") assert(#prefix <= 16) assert(not text:find("%z"))
			-- c.gone: the game was closed. Nothing of that character runs or is heard any more.
			if c.gone then return 0 end
			sent = sent + 1
			-- And by this client alone, for a test of what one member sends while others go on talking
			c.sentCount = (c.sentCount or 0) + 1
			-- Everything said to the whole guild is kept, for the test that no wishlist is ever among it
			if channel == "GUILD" then
				GUILD_SAID = GUILD_SAID or {}
				GUILD_SAID[#GUILD_SAID + 1] = { from = full, text = text }
			end
			-- Names carry the server after a dash: 77 for everyone, unless a test puts a character elsewhere
			local from = full .. "-" .. (c.realm or "77")
			if channel == "WHISPER" then
				-- One player alone, and only one who is online: the game delivers it to nobody else. A whisper to
				-- oneself comes back, as in the game. c.whisperCode: the game refuses whispers and says so.
				-- c.whispersLost: it takes them and delivers none.
				assert(type(target) == "string" and target ~= "", "a whisper names who it is for")
				if c.whisperCode then return c.whisperCode end
				WHISPERS = (WHISPERS or 0) + 1
				WHISPERED = WHISPERED or {}
				WHISPERED[#WHISPERED + 1] = { from = full, to = target, text = text }
				if c.whispersLost then return 0 end
				for _, other in ipairs(clients) do
					if other.name .. "-" .. (other.realm or "77") == target then other.inbox[#other.inbox + 1] = { prefix, text, channel, from } end
				end
				return 0
			end
			if channel == "OFFICER" then
				-- Everything said on the officers' channel is kept, for the tests of who it reaches
				OFFICER_SAID = OFFICER_SAID or {}
				OFFICER_SAID[#OFFICER_SAID + 1] = { from = full, text = text }
			end
			for _, other in ipairs(clients) do
				if other.guild == guild and (channel == "GUILD" or (channel == "OFFICER" and other.officerChat and c.officerChat)) then other.inbox[#other.inbox + 1] = { prefix, text, channel, from } end
			end
			return 0
		end,
	}
	-- The game's own member list: a role and two professions for some members, as the guild window has them
	c.club = {}
	env.Enum = { ClubRoleIdentifier = { Owner = 1, Leader = 2, Moderator = 3, Member = 4 }, ClubStreamType = { Guild = 1, Officer = 2 } }
	env.issecretvalue = function(v) return type(v) == "table" and rawget(v, "secret") == true end
	env.C_Club = {
		GetGuildClubId = function() return guild and 7 or nil end,
		FocusMembers = function() c.focusedMembers = true end,
		GetClubMembers = function()
			if c.lockdown then return { secret = true } end
			local ids = {}
			for i in ipairs(roster) do ids[i] = i end
			return ids
		end,
		GetMemberInfo = function(_, id)
			local r = roster[id]
			local extra = c.club[r[1]] or {}
			return { name = r[1] .. "-77", role = extra.role, profession1ID = extra.p1 and 164 or 0, profession1Name = extra.p1, profession1Rank = extra.r1,
				profession2ID = extra.p2 and 165 or 0, profession2Name = extra.p2, profession2Rank = extra.r2 }
		end,
	}
	-- What WoW: Forever refuses an addon. A call to any of them is a bug: the test notes it.
	local function Forbidden(name) return function() FORBIDDEN = name end end
	env.C_GuildInfo = {}
	for _, name in ipairs({ "SetNote", "SetGuildRankOrder", "SetMOTD", "SetInfoText", "Invite", "Promote", "Demote", "Uninvite", "RemoveFromGuild" }) do
		env.C_GuildInfo[name] = Forbidden("C_GuildInfo." .. name)
	end
	-- Asking for the guild list is counted; with c.liveRoster the game answers it, as the game does
	env.C_GuildInfo.GuildRoster = function()
		c.rosterAsks = (c.rosterAsks or 0) + 1
		if c.liveRoster then timers[#timers + 1] = { at = clock + 0.3, f = function() Event(c, "GUILD_ROSTER_UPDATE", false) end } end
	end
	-- The guild's ranks as the game sets a new guild up: five of them, the first two read and speak in officer
	-- chat. c.officerRanks moves that line; c.officerChat is who the game then lets hear the officers' channel.
	env.GuildControlGetNumRanks = function() return c.ranks or 5 end
	env.GuildControlGetRankName = function(order) return c.rankNames and c.rankNames[order] or ("Rank" .. (order - 1)) end
	env.C_GuildInfo.GuildControlGetRankFlags = function(order)
		if c.ranksUnread then return nil end
		local reads = c.readsOfficerChat and c.readsOfficerChat(order - 1)
		if reads == nil then reads = order - 1 <= (c.officerRanks or 1) end
		return { true, true, reads, reads }
	end
	env.InCombatLockdown = function() return c.combat == true end
	env.C_Club.SendMessage = Forbidden("C_Club.SendMessage")
	env.StaticPopup_Show = Forbidden("StaticPopup_Show")
	env.SendChatMessage = function(text, kind) c.said = { text, kind } end
	env.SetOverrideBindingClick = function() KEYS = true end
	env.SetOverrideBinding = env.SetOverrideBindingClick
	-- The preview pictures give the game more to say before the addon loads
	if PREPARE then PREPARE(c) end
	local ns = {}
	c.ns = ns
	for _, file in ipairs(Files(ADDON_DIR or DIR)) do
		-- ADDON_DIR: another copy of the addon, for a client that runs an older version
		local chunk = assert(loadfile((ADDON_DIR or DIR) .. file))
		setfenv(chunk, env)
		chunk("LeatherGearSolid", ns)
	end
	-- The tests were written when the Recruiter's teams came over by themselves. They still do here, by the
	-- call an officer's click makes, unless a test turns it off with c.byHand.
	local function Sign(v)
		if type(v) ~= "table" then return tostring(v) end
		local keys = {}
		for k in pairs(v) do keys[#keys + 1] = k end
		table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
		local out = {}
		for i, k in ipairs(keys) do out[i] = tostring(k) .. "=" .. Sign(v[k]) end
		return "{" .. table.concat(out, ",") .. "}"
	end
	local last
	local function Follow()
		timers[#timers + 1] = { at = clock + 4, f = Follow }
		local source = env.LeatherGearSolidRecruiterDB or env.ForeverRecruiterDB
		if c.byHand or type(source) ~= "table" or type(env.LeatherGearSolidImportRecruiter) ~= "function" then return end
		local now = Sign(source)
		if now ~= last and c.ns.G() and c.ns.IsOfficer(c.ns.Me()) then
			last = now
			env.LeatherGearSolidImportRecruiter()
		end
	end
	timers[#timers + 1] = { at = clock + 4, f = Follow }
	clients[#clients + 1] = c
	return c
end

-- Game events reach the addon through the first frame Core made; find it by its OnEvent handler
function Event(c, event, ...)
	c.eventFrame.handlers.OnEvent(c.eventFrame, event, ...)
end

function Run(seconds)
	local stop = clock + seconds
	while true do
		for _, c in ipairs(clients) do
			while c.inbox[1] do
				local m = table.remove(c.inbox, 1)
				Event(c, "CHAT_MSG_ADDON", unpack(m))
			end
		end
		table.sort(timers, function(a, b) return a.at < b.at end)
		local t = timers[1]
		if not t or t.at > stop then break end
		table.remove(timers, 1)
		clock = t.at
		if not (t.c and t.c.gone) then t.f() end
	end
	clock = stop
end
