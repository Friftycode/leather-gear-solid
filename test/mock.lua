local DIR = ROOT .. "LeatherGearSolid/"
local FILES = { "Core.lua", "Comm.lua", "Data.lua", "Store.lua", "Share.lua", "Bank.lua", "Gear.lua", "Groups.lua", "Map.lua", "Loot.lua", "UI.lua", "PagesGuild.lua", "PagesCommunity.lua", "PagesRaid.lua", "PagesLoot.lua", "PagesOfficer.lua" }
clock, timers, clients, sent = 1000, {}, {}, 0
local BASE = 1796100000

local function Stub()
	local o = { handlers = {}, shown = true, text = "" }
	local fixed = {
		SetScript = function(self, k, f) self.handlers[k] = f end,
		HookScript = function(self, k, f) local old = self.handlers[k]; self.handlers[k] = function(...) if old then old(...) end f(...) end end,
		GetScript = function(self, k) return self.handlers[k] end,
		CreateTexture = function() return Stub() end, CreateFontString = function() return Stub() end,
		SetText = function(self, t) self.text = t; if self.handlers.OnTextChanged then self.handlers.OnTextChanged(self, false) end end,
		GetText = function(self) return self.text end,
		Show = function(self) self.shown = true end, Hide = function(self) self.shown = false end,
		SetShown = function(self, v) self.shown = v and true or false end,
		SetEnabled = function(self, v) self.disabled = not v end,
		GetFontString = function(self) local fs = rawget(self, "fontString") if not fs then fs = Stub() rawset(self, "fontString", fs) end return fs end,
		IsShown = function(self) return self.shown end, IsVisible = function(self) return self.shown end,
		GetStringWidth = function() return 80 end, GetWidth = function() return 140 end,
		GetFont = function() return "font", 12, "" end, HasFocus = function(self) return self.focus end,
		SetFocus = function(self) self.focus = true if self.handlers.OnEditFocusGained then self.handlers.OnEditFocusGained(self) end end,
		ClearFocus = function(self) self.focus = false end, GetCenter = function() return 0, 0 end,
		GetEffectiveScale = function() return 1 end, RegisterEvent = function(self, e) if e == "NOPE_EVENT" then error("x") end end,
		Click = function(self, ...) if self.handlers.OnClick then self.handlers.OnClick(self, ...) end end,
	}
	return setmetatable(o, { __index = function(_, k) return fixed[k] or function() end end })
end

function NewClient(first, surname, guild, rankIndex, roster)
	local env = setmetatable({}, { __index = _G })
	local full = first .. " " .. surname
	local c = { env = env, name = full, guild = guild, inbox = {} }
	env._G = env
	c.frames = {}
	env.CreateFrame = function(kind, name, parent) local f = Stub(); if name then env[name] = f end; f.kind = kind; f.parent = parent; c.eventFrame = c.eventFrame or f; c.frames[#c.frames + 1] = f; return f end
	env.CreateFont = function() return Stub() end
	env.UIParent, env.Minimap, env.GameTooltip, env.ItemRefTooltip = Stub(), Stub(), Stub(), Stub()
	env.GameFontHighlight, env.DEFAULT_CHAT_FRAME = Stub(), { AddMessage = function(_, t) c.lastPrint = t; if VERBOSE then print("[" .. first .. "] " .. t) end end }
	env.UISpecialFrames, env.SlashCmdList = {}, {}
	env.tinsert, env.wipe = table.insert, function(t) for k in pairs(t) do t[k] = nil end return t end
	env.hooksecurefunc = function() end
	env.GetTime = function() return clock end
	env.GetServerTime = function() return BASE + math.floor(clock) end
	env.time, env.date = env.GetServerTime, os.date
	env.UnitName = function(u) if u == "player" then return first, surname end end
	env.IsInGuild = function() return guild ~= nil end
	env.GetGuildInfo = function() return guild, "Rank" .. rankIndex, rankIndex end
	env.GetNumGuildMembers = function() return #roster end
	env.GetGuildRosterInfo = function(i) local r = roster[i]; return r[1] .. "-77", "Rank" .. r[2], r[2], 60, r[3], "", "", "", true, 0, r[3]:upper() end
	env.GetNumGroupMembers = function() return 0 end
	env.IsInRaid, env.IsInGroup = function() return false end, function() return false end
	env.IsInInstance = function() return c.inRaid, c.inRaid and "raid" or "none" end
	env.GetInstanceInfo = function() return "Barrow Deeps" end
	env.GetNumLootItems = function() return 0 end
	env.PlaySound = function() end
	env.GetItemInfo = function(id) return nil end
	env.GetItemInfoInstant = function(id) return id, "Armor", "Cloth", "INVTYPE_HEAD", 134400 end
	env.INVTYPE_HEAD = "Head"
	env.GetAddOnMetadata = function() return "test" end
	env.geterrorhandler = function() return function(e) print("LUA ERROR", e) ERRORS = (ERRORS or 0) + 1 end end
	env.C_Timer = {
		After = function(d, f) timers[#timers + 1] = { at = clock + d, f = f } end,
		NewTicker = function(d, f) local t = { cancelled = false }; local function tick() if t.cancelled then return end f() timers[#timers + 1] = { at = clock + d, f = tick } end; timers[#timers + 1] = { at = clock + d, f = tick }; t.Cancel = function() t.cancelled = true end; return t end,
	}
	env.C_ChatInfo = {
		RegisterAddonMessagePrefix = function() end,
		InChatMessagingLockdown = function() return c.lockdown end,
		SendAddonMessage = function(prefix, text, channel)
			assert(#text <= 255, "too long") assert(#prefix <= 16) assert(not text:find("%z"))
			sent = sent + 1
			for _, other in ipairs(clients) do
				if other.guild == guild and channel == "GUILD" then other.inbox[#other.inbox + 1] = { prefix, text, channel, full .. "-77" } end
			end
			return 0
		end,
	}
	local ns = {}
	c.ns = ns
	for _, file in ipairs(FILES) do
		local chunk = assert(loadfile(DIR .. file))
		setfenv(chunk, env)
		chunk("LeatherGearSolid", ns)
	end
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
		t.f()
	end
	clock = stop
end
