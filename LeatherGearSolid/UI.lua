local _, ns = ...

local UI = {}
ns.UI = UI
ns.Pages = {}

-- Built from the game's own parts wherever the client has them: its window frame, buttons, input boxes,
-- fonts and list highlight. Players already know how those look and work. Our own colors are few and quiet:
-- gold for headings, white for text, and the class and item quality colors the game itself uses.
local C = {
	bg = { 0.055, 0.047, 0.039 },
	bar = { 0.086, 0.071, 0.055 },
	card = { 0.098, 0.082, 0.066 },
	raised = { 0.165, 0.129, 0.090 },
	line = { 0.310, 0.251, 0.165 },
	text = { 1.000, 1.000, 1.000 },
	sec = { 0.800, 0.765, 0.690 },
	muted = { 0.580, 0.541, 0.471 },
	accent = { 1.000, 0.820, 0.000 },
	amber = { 1.000, 0.600, 0.200 },
	good = { 0.300, 0.850, 0.350 },
	bad = { 1.000, 0.350, 0.300 },
}
UI.C = C

-- The window opens from the minimap button or /lgs. The guild key is left to the game: its own window is
-- where chat and guild management are.
-- Around the page area it keeps a title bar, the tabs and the sub pages above, and a status line below.
local FRAME_W, FRAME_H = 880, 520
local TOP, BOTTOM, EDGE = 80, 22, 8
local BODY_W, BODY_H = FRAME_W - EDGE * 2, FRAME_H - TOP - BOTTOM
UI.CONTENT_W, UI.CONTENT_H = BODY_W, BODY_H

local HIGHLIGHT = "Interface\\QuestFrame\\UI-QuestTitleHighlight"
local FONTS = {
	body = "GameFontHighlight", small = "GameFontHighlightSmall", bold = "GameFontNormal",
	title = "GameFontNormalLarge", rank = "GameFontNormalLarge",
}

function UI.Text(parent, kind, color)
	local fs = parent:CreateFontString(nil, "OVERLAY", FONTS[kind or "body"])
	fs:SetJustifyH("LEFT")
	color = color or C.text
	fs:SetTextColor(color[1], color[2], color[3])
	return fs
end

-- Headings in the game's gold, as on its own panels
function UI.Label(parent, text)
	local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	fs:SetJustifyH("LEFT")
	fs:SetText(text)
	return fs
end

function UI.Fill(frame, color, layer)
	local tex = frame:CreateTexture(nil, layer or "BACKGROUND")
	tex:SetAllPoints()
	tex:SetColorTexture(color[1], color[2], color[3], color[4] or 1)
	return tex
end

function UI.Line(parent, color)
	local tex = parent:CreateTexture(nil, "BORDER")
	color = color or C.line
	tex:SetColorTexture(color[1], color[2], color[3], color[4] or 1)
	return tex
end

function UI.SetBorder(frame, color)
	if not frame.edges then return end
	for _, edge in ipairs(frame.edges) do edge:SetColorTexture(color[1], color[2], color[3], color[4] or 1) end
end

function UI.Box(frame, bg, border)
	if bg then frame.bg = UI.Fill(frame, bg) end
	frame.edges = {}
	local points = { { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true }, { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }
	for i, p in ipairs(points) do
		local edge = UI.Line(frame, border or C.line)
		edge:SetPoint(p[1])
		edge:SetPoint(p[2])
		if p[3] then edge:SetHeight(1) else edge:SetWidth(1) end
		frame.edges[i] = edge
	end
	return frame
end

-- An action is the game's own red button. style "chip" is a choice that stays lit while it is on (UI.Lit):
-- the game has no button for that, so it is drawn here, dark with a gold edge when lit.
function UI.Button(parent, text, width, height, style)
	local b
	if style ~= "chip" then
		local ok, native = pcall(CreateFrame, "Button", nil, parent, "UIPanelButtonTemplate")
		if ok and native then
			b = native
			b:SetSize(width, math.min(height or 22, 24))
			b:SetText(text)
			b.text = b:GetFontString()
			function b:SetOn(enabled) self:SetEnabled(enabled) end
		end
	end
	if not b or not b.text then
		b = CreateFrame("Button", nil, parent)
		b:SetSize(width, height or 24)
		UI.Box(b, { C.raised[1], C.raised[2], C.raised[3], 0.9 }, C.line)
		b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		b.text:SetPoint("CENTER")
		b.text:SetText(text)
		local hover = b:CreateTexture(nil, "HIGHLIGHT")
		hover:SetAllPoints()
		hover:SetColorTexture(1, 0.85, 0.4, 0.10)
		function b:SetOn(enabled)
			self:SetEnabled(enabled)
			self:SetAlpha(enabled and 1 or 0.4)
		end
	end
	return b
end

-- A chip that is on: gold edge and white text. Off: quiet.
function UI.Lit(button, on, color)
	color = on and (color or C.accent) or nil
	UI.SetBorder(button, color or C.line)
	local tc = color or C.sec
	button.text:SetTextColor(tc[1], tc[2], tc[3])
	if button.bg then button.bg:SetColorTexture(C.raised[1], C.raised[2], C.raised[3], on and 1 or 0.45) end
	button.lit = on and true or false
end

function UI.Tip(frame, title, line)
	frame:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(title, 1, 1, 1)
		if line then GameTooltip:AddLine(line, 0.8, 0.76, 0.69, true) end
		GameTooltip:Show()
	end)
	frame:HookScript("OnLeave", GameTooltip_Hide)
end

-- The game's own input box; plain is for a few lines of text, which that box cannot hold
function UI.Edit(parent, width, height, placeholder, plain)
	local e
	if not plain then
		local ok, native = pcall(CreateFrame, "EditBox", nil, parent, "InputBoxTemplate")
		if ok and native then
			e = native
			e:SetSize(width, height or 22)
			e:SetTextInsets(2, 2, 0, 0)
		end
	end
	if not e then
		e = CreateFrame("EditBox", nil, parent)
		e:SetSize(width, height or 22)
		UI.Box(e, { 0, 0, 0, 0.45 }, C.line)
		e:SetTextInsets(8, 8, 0, 0)
	end
	e:SetFontObject("GameFontHighlight")
	e:SetAutoFocus(false)
	e.hint = e:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	e.hint:SetPoint("LEFT", e.edges and 8 or 3, 0)
	e.hint:SetText(placeholder or "")
	e:SetScript("OnEscapePressed", e.ClearFocus)
	e:SetScript("OnEnterPressed", e.ClearFocus)
	e:HookScript("OnEditFocusGained", function(self) UI.activeEdit = self end)
	e:HookScript("OnTextChanged", function(self) self.hint:SetShown(self:GetText() == "") end)
	return e
end

-- A list with a fixed pool of rows; the mouse wheel moves an offset through the data.
-- cols: { key, title, w (or flex), align, font, color, icon, sub, class }. opts: build, fill, onClick, selected, empty, noHeader
-- A class column shows the class icon of the row's member.
function UI.Table(parent, width, height, cols, rowH, opts)
	opts = opts or {}
	local t = CreateFrame("Frame", nil, parent)
	t:SetSize(width, height)
	t.list, t.offset, t.rows = {}, 0, {}
	local fixed, flexible = 24 + 8 * (#cols - 1), 0
	for _, col in ipairs(cols) do
		if col.w then fixed = fixed + col.w else flexible = flexible + 1 end
	end
	local top = opts.noHeader and 0 or 26
	local x = 12
	for _, col in ipairs(cols) do
		col.width = col.w or math.floor((width - fixed) / math.max(flexible, 1))
		col.x = x
		if col.title and col.title ~= "" and not opts.noHeader then
			local head = UI.Label(t, col.title)
			head:SetPoint("TOPLEFT", x, -7)
			head:SetWidth(col.width)
			head:SetJustifyH(col.align or "LEFT")
		end
		x = x + col.width + 8
	end
	if not opts.noHeader then
		-- The column names sit on a quiet band, so the list under it reads as one block
		local band = t:CreateTexture(nil, "BACKGROUND")
		band:SetColorTexture(C.raised[1], C.raised[2], C.raised[3], 0.45)
		band:SetPoint("TOPLEFT", 6, -2)
		band:SetPoint("TOPRIGHT", -6, -2)
		band:SetHeight(23)
		local rule = UI.Line(t)
		rule:SetHeight(1)
		rule:SetPoint("TOPLEFT", 6, -25)
		rule:SetPoint("TOPRIGHT", -6, -25)
	end
	local visible = math.floor((height - top) / rowH)

	t.empty = UI.Text(t, "body", C.muted)
	t.empty:SetPoint("TOPLEFT", 12, -top - 12)
	t.empty:SetPoint("RIGHT", -12, 0)
	t.empty:SetText(opts.empty or "Nothing here yet.")

	for i = 1, visible do
		local row = CreateFrame("Button", nil, t)
		row:SetPoint("TOPLEFT", 0, -top - (i - 1) * rowH)
		row:SetPoint("TOPRIGHT", 0, -top - (i - 1) * rowH)
		row:SetHeight(rowH)
		row.bg = UI.Fill(row, { 0, 0, 0, 0 })
		-- The picked row and the row under the mouse use the highlight of the game's own lists
		row.mark = row:CreateTexture(nil, "BORDER")
		row.mark:SetTexture(HIGHLIGHT)
		row.mark:SetBlendMode("ADD")
		row.mark:SetVertexColor(1, 0.82, 0, 0.75)
		row.mark:SetAllPoints()
		local hover = row:CreateTexture(nil, "HIGHLIGHT")
		hover:SetTexture(HIGHLIGHT)
		hover:SetBlendMode("ADD")
		hover:SetAlpha(0.35)
		hover:SetAllPoints()
		row.cells, row.subs, row.widths, row.xs = {}, {}, {}, {}
		row.classIcon = false
		for _, col in ipairs(cols) do
			row.widths[col.key], row.xs[col.key] = col.width, col.x
			if col.class then row.classIcon = UI.ClassIcon(row, col.key) end
			if col.icon then
				local tex = row:CreateTexture(nil, "ARTWORK")
				tex:SetSize(col.width, col.width)
				tex:SetPoint("LEFT", col.x, 0)
				tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
				row.cells[col.key] = tex
			else
				local fs = UI.Text(row, col.font, col.color)
				fs:SetPoint("LEFT", col.x, col.sub and 6 or 0)
				fs:SetWidth(col.width)
				fs:SetWordWrap(false)
				fs:SetJustifyH(col.align or "LEFT")
				row.cells[col.key] = fs
				if col.sub then
					local sub = UI.Text(row, "small", C.muted)
					sub:SetPoint("LEFT", col.x, -7)
					sub:SetWidth(col.width)
					sub:SetWordWrap(false)
					row.subs[col.key] = sub
				end
			end
		end
		if opts.build then opts.build(row) end
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		row:SetScript("OnClick", function(self, button)
			if opts.onClick and self.data then opts.onClick(self.data, button) end
		end)
		t.rows[i] = row
	end

	function t:Paint()
		self.offset = math.max(0, math.min(self.offset, #self.list - visible))
		self.empty:SetShown(#self.list == 0)
		for i, row in ipairs(self.rows) do
			local index = self.offset + i
			local d = self.list[index]
			row.data, row.index = d, index
			if d then
				for _, col in ipairs(cols) do
					local cell = row.cells[col.key]
					if col.icon then
						cell:SetTexture(d[col.key] or 134400)
					else
						cell:SetText(d[col.key] ~= nil and tostring(d[col.key]) or "")
						if row.subs[col.key] then row.subs[col.key]:SetText(d[col.key .. "Sub"] or "") end
					end
				end
				if row.classIcon then row.classIcon:Set(d.name or d.leader) end
				row.bg:SetColorTexture(0, 0, 0, index % 2 == 1 and 0.2 or 0)
				row.mark:SetShown(opts.selected and opts.selected(d) or false)
				if opts.fill then opts.fill(row, d, index) end
				row:Show()
			else
				row:Hide()
			end
		end
	end

	function t:SetData(list)
		self.list = list
		self:Paint()
	end

	t:EnableMouseWheel(true)
	t:SetScript("OnMouseWheel", function(self, delta)
		self.offset = self.offset - delta * 2
		self:Paint()
	end)
	return t
end

function UI.Note(parent, text, color)
	local fs = UI.Text(parent, "small", color or C.muted)
	fs:SetText(text or "")
	fs:SetJustifyV("TOP")
	return fs
end

-- A panel set into the page, as the game insets its own: one per page at most, for what belongs together
function UI.Card(parent, title, width, height)
	local card = CreateFrame("Frame", nil, parent)
	card:SetSize(width, height)
	UI.Box(card, { 0, 0, 0, 0.3 }, { C.line[1], C.line[2], C.line[3], 0.7 })
	if title then
		card.title = UI.Label(card, title)
		card.title:SetPoint("TOPLEFT", 14, -12)
	end
	return card
end

-- A part of a page with only a heading and a rule: no box, so several can share a page without crowding it
function UI.Section(parent, title, width, height)
	local section = CreateFrame("Frame", nil, parent)
	section:SetSize(width, height)
	section.title = UI.Text(section, "bold", C.accent)
	section.title:SetPoint("TOPLEFT", 0, 0)
	section.title:SetText(title)
	local rule = UI.Line(section)
	rule:SetHeight(1)
	rule:SetPoint("TOPLEFT", 0, -18)
	rule:SetPoint("TOPRIGHT", 0, -18)
	return section
end

-- One value with a step back and a step forward, for dates and times nobody should have to type
function UI.Stepper(parent, width, onStep)
	local f = CreateFrame("Frame", nil, parent)
	f:SetSize(width, 24)
	f.text = UI.Text(f, "body")
	f.text:SetPoint("CENTER")
	local prev = UI.Button(f, "<", 26, 22)
	prev:SetPoint("LEFT")
	prev:SetScript("OnClick", function() onStep(-1) end)
	local nextButton = UI.Button(f, ">", 26, 22)
	nextButton:SetPoint("RIGHT")
	nextButton:SetScript("OnClick", function() onStep(1) end)
	return f
end

-- A few lines of text to type
function UI.TextArea(parent, width, height, placeholder, limit)
	local e = UI.Edit(parent, width, height, placeholder, true)
	e:SetMultiLine(true)
	e:SetMaxLetters(limit or 400)
	e:SetTextInsets(8, 8, 8, 8)
	e.hint:ClearAllPoints()
	e.hint:SetPoint("TOPLEFT", 8, -9)
	return e
end

function UI.ClassRGB(class)
	local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class:upper()]
	if c then return c.r, c.g, c.b end
	return C.text[1], C.text[2], C.text[3]
end

function UI.Whisper(name)
	if ChatFrame_SendTell then
		ChatFrame_SendTell(name)
	elseif ChatFrameUtil and ChatFrameUtil.SendTell then
		ChatFrameUtil.SendTell(name)
	elseif ChatFrame_OpenChat then
		-- Typed as a line, a surname's space would end the name: /w takes a hyphen there
		ChatFrame_OpenChat("/w " .. name:gsub(" ", "-") .. " ")
	end
end

-- WoW: Forever lets only the game's own guild window change a rank, a note, the message of the day or who
-- is in the guild: the same call from an addon is refused, from a click too. So those open that window,
-- as the other guild addons do, and one line in chat says where to click.
function UI.GameGuildWindow(where)
	if InCombatLockdown and InCombatLockdown() then
		ns.Print("The game's guild window cannot be opened in combat.")
		return false
	end
	local open = ToggleGuildFrame or ToggleCommunitiesFrame
	if not open then return false end
	if not (CommunitiesFrame and CommunitiesFrame:IsShown()) then open() end
	local window = _G.LeatherGearSolidFrame
	if window then window:Hide() end
	if where then ns.Print(where) end
	return true
end

function UI.Invite(name)
	local invite = (C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit
	if invite then pcall(invite, name) end
end

-- How long a member has been away, the way the guild window says it
function UI.Away(hours)
	if not hours then return "" end
	if hours < 1 then return "< 1 hour" end
	if hours < 24 then return hours .. " h" end
	if hours < 24 * 30 then return math.floor(hours / 24) .. " d" end
	return math.floor(hours / 24 / 30) .. " mo"
end

-- The game's own friend-list dots, so online and offline read the way players already know them
function UI.Dot(parent, x)
	local tex = parent:CreateTexture(nil, "ARTWORK")
	tex:SetSize(14, 14)
	tex:SetPoint("LEFT", x - 1, 0)
	function tex:Set(online)
		self:SetShown(online ~= nil)
		self:SetTexture(online and "Interface\\FriendsFrame\\StatusIcon-Online" or "Interface\\FriendsFrame\\StatusIcon-Offline")
	end
	return tex
end

-- A member's class icon, the round one the game uses on its own lists and maps
function UI.ClassIcon(row, key)
	local tex = row:CreateTexture(nil, "ARTWORK")
	tex:SetSize(16, 16)
	tex:SetPoint("LEFT", row.xs[key], 0)
	function tex:Set(name)
		local m = name and ns.roster[name]
		local coords = m and m.classFile and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[m.classFile]
		self:SetShown(coords ~= nil)
		if coords then
			self:SetTexture("Interface\\TargetingFrame\\UI-Classes-Circles")
			self:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
		end
	end
	return tex
end

-- The crown the game's guild window puts after the name of the guild master and of an officer
function UI.Crown(row, key)
	local cell, width = row.cells[key], row.widths[key]
	local tex = row:CreateTexture(nil, "OVERLAY")
	tex:SetSize(12, 12)
	function tex:Set(name)
		local icon = name and ns.RankIcon(name)
		self:SetShown(icon ~= nil)
		cell:SetWidth(icon and width - 16 or width)
		if icon then
			self:SetTexture(icon)
			self:ClearAllPoints()
			self:SetPoint("LEFT", cell, "LEFT", math.min(cell:GetStringWidth() or width, width - 16) + 3, 0)
		end
	end
	return tex
end

function UI.Ago(t)
	if not t or t <= 1 then return "" end
	local s = math.max(0, ns.Now() - t)
	if s < 90 then return "just now" end
	if s < 5400 then return math.floor(s / 60 + 0.5) .. " min ago" end
	if s < 129600 then return math.floor(s / 3600 + 0.5) .. " h ago" end
	return math.floor(s / 86400 + 0.5) .. " d ago"
end

-- Seconds as a short age: "now", "5m", "2h"
function UI.AgoShort(seconds)
	if seconds < 60 then return "now" end
	if seconds < 3600 then return math.floor(seconds / 60) .. "m" end
	return math.floor(seconds / 3600) .. "h"
end

-- Window ---------------------------------------------------------------------
-- Two levels and no more: a few tabs across the top, and under the picked tab its own pages. Only the page
-- you are on is drawn, so the window never shows everything at once. A page is built the first time it opens.

local TABS = { "Guild", "Raids", "Loot", "Workshop", "Officers" }
local frame, body, current

local function PageIndex(key)
	for i, page in ipairs(ns.Pages) do
		if page.key == key then return i end
	end
end

-- The page a tab opens on: the one last used there, else its first
local function TabPage(tab)
	local last = ns.db.ui.sub and ns.db.ui.sub[tab]
	local index = last and PageIndex(last)
	if index and ns.Pages[index].group == tab then return last end
	for _, page in ipairs(ns.Pages) do
		if page.group == tab then return page.key end
	end
end

local function Underline(button)
	local line = button:CreateTexture(nil, "ARTWORK")
	line:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 1)
	line:SetHeight(2)
	line:SetPoint("BOTTOMLEFT", 6, 0)
	line:SetPoint("BOTTOMRIGHT", -6, 0)
	return line
end

local function Refresh()
	if not frame or not frame:IsShown() then return end
	local g, officer = ns.G(), ns.IsOfficer(ns.Me())
	-- A rank that stopped counting as an officer leaves the officers' pages
	if ns.Pages[current].group == "Officers" and not officer then current = 1 end
	local page = ns.Pages[current]

	local x = frame.tabLeft
	for _, tab in ipairs(frame.tabs) do
		local shown = tab.name ~= "Officers" or officer
		local on = tab.name == page.group
		tab:SetShown(shown)
		if shown then
			tab:ClearAllPoints()
			tab:SetPoint("TOPLEFT", x, -26)
			x = x + tab:GetWidth() + 2
		end
		-- Picked: white text, a lit back and a gold line under it
		tab.back:SetShown(on)
		tab.line:SetShown(on)
		local c = on and C.text or C.accent
		tab.text:SetTextColor(c[1], c[2], c[3])
	end

	local sx = 14
	for _, sub in ipairs(frame.subs) do
		local shown = sub.page.group ~= nil and sub.page.group == page.group
		sub:SetShown(shown)
		if shown then
			local on = sub.page == page
			sub:ClearAllPoints()
			sub:SetPoint("TOPLEFT", sx, -56)
			sx = sx + sub:GetWidth() + 4
			sub.line:SetShown(on)
			local c = on and C.text or C.sec
			sub.text:SetTextColor(c[1], c[2], c[3])
		end
	end
	frame.settingsLine:SetShown(page.group == nil)

	for i, holder in ipairs(frame.pages) do
		local on = i == current
		holder:SetShown(on)
		if on and not holder.built then
			holder.built = true
			local ok, err = pcall(page.build, holder)
			if not ok then
				holder.broken = true
				geterrorhandler()(err)
			end
		end
	end

	local online, waiting = 0, ns.Comm.Waiting()
	if g then
		for name, peer in pairs(g.peers) do
			if ns.Now() - peer.t < 1800 and (not ns.roster[name] or ns.roster[name].online) then online = online + 1 end
		end
	end
	frame.sync:SetText((not g and "Not in a guild" or waiting > 0 and ("Sending " .. waiting .. " ...")
		or (online .. " online with the addon")) .. "   v" .. ns.VERSION)
	local members, here = 0, 0
	for _, m in pairs(ns.roster) do
		members = members + 1
		if m.online then here = here + 1 end
	end
	local guild = g and GetGuildInfo("player")
	frame.guild:SetText(type(guild) == "string" and not ns.IsSecret(guild) and members > 0
		and ("%s   %d members, %d online"):format(guild, members, here) or "")
	frame.lock:SetShown(g ~= nil and g.settings.lock == true)
	local holder = frame.pages[current]
	if page.refresh and holder.built and not holder.broken then page.refresh() end
end

function UI.Refresh()
	ns.Debounce("refresh", 0.05, Refresh)
end

-- The game's own window frame where this client has one, with our icon as its portrait
local function Shell()
	local icon = "Interface\\Icons\\INV_Chest_Leather_06"
	for _, template in ipairs({ "PortraitFrameTemplate", "BasicFrameTemplateWithInset" }) do
		local ok, f = pcall(CreateFrame, "Frame", nil, UIParent, template)
		if ok and f then
			if type(f.SetTitle) == "function" then
				f:SetTitle("Leather Gear Solid")
			elseif type(f.TitleText) == "table" then
				f.TitleText:SetText("Leather Gear Solid")
			elseif type(f.TitleContainer) == "table" and type(f.TitleContainer.TitleText) == "table" then
				f.TitleContainer.TitleText:SetText("Leather Gear Solid")
			end
			local portrait = template == "PortraitFrameTemplate"
			if portrait and type(f.SetPortraitToAsset) == "function" then pcall(f.SetPortraitToAsset, f, icon) end
			if type(f.CloseButton) == "table" then f.CloseButton:SetScript("OnClick", function() f:Hide() end) end
			return f, portrait and 62 or 12
		end
	end
	local f = CreateFrame("Frame", nil, UIParent)
	UI.Box(f, { C.bg[1], C.bg[2], C.bg[3], 0.97 }, C.line)
	local title = UI.Text(f, "bold", C.accent)
	title:SetPoint("TOP", 0, -5)
	title:SetText("Leather Gear Solid")
	local close = UI.Button(f, "X", 22, 20)
	close:SetPoint("TOPRIGHT", -3, -2)
	close:SetScript("OnClick", function() f:Hide() end)
	return f, 12
end

local function Build()
	local left
	frame, left = Shell()
	_G.LeatherGearSolidFrame = frame
	frame:SetSize(FRAME_W, FRAME_H)
	frame:SetPoint("CENTER")
	frame:SetFrameStrata("HIGH")
	frame:SetToplevel(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
	frame:SetClampedToScreen(true)
	tinsert(UISpecialFrames, "LeatherGearSolidFrame")
	frame.tabLeft = left

	-- The strip the sub pages sit on joins the picked tab above it, so the two read as one
	local strip = frame:CreateTexture(nil, "ARTWORK")
	strip:SetColorTexture(C.raised[1], C.raised[2], C.raised[3], 0.55)
	strip:SetPoint("TOPLEFT", EDGE, -52)
	strip:SetPoint("TOPRIGHT", -EDGE, -52)
	strip:SetHeight(26)

	frame.tabs = {}
	for i, name in ipairs(TABS) do
		local tab = CreateFrame("Button", nil, frame)
		tab.name = name
		tab.text = tab:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		tab.text:SetPoint("CENTER")
		tab.text:SetText(name)
		tab:SetSize(math.max(64, (tab.text:GetStringWidth() or 50) + 30), 26)
		tab.back = tab:CreateTexture(nil, "BACKGROUND")
		tab.back:SetColorTexture(C.raised[1], C.raised[2], C.raised[3], 0.55)
		tab.back:SetAllPoints()
		tab.line = Underline(tab)
		local hover = tab:CreateTexture(nil, "HIGHLIGHT")
		hover:SetTexture(HIGHLIGHT)
		hover:SetBlendMode("ADD")
		hover:SetAlpha(0.3)
		hover:SetAllPoints()
		tab:SetScript("OnClick", function()
			local key = TabPage(name)
			if key then UI.Open(key) end
		end)
		frame.tabs[i] = tab
	end

	local settings = CreateFrame("Button", nil, frame)
	settings.text = settings:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	settings.text:SetPoint("CENTER")
	settings.text:SetText("Settings")
	settings:SetSize(70, 22)
	settings:SetPoint("TOPRIGHT", -EDGE - 4, -28)
	local settingsHover = settings:CreateTexture(nil, "HIGHLIGHT")
	settingsHover:SetTexture(HIGHLIGHT)
	settingsHover:SetBlendMode("ADD")
	settingsHover:SetAlpha(0.3)
	settingsHover:SetAllPoints()
	settings:SetScript("OnClick", function() UI.Open("settings") end)
	frame.settingsLine = Underline(settings)

	body = CreateFrame("Frame", nil, frame)
	body:SetPoint("TOPLEFT", EDGE, -TOP)
	body:SetSize(BODY_W, BODY_H)
	-- The page sits in a darker inset with a thin edge, as the panels of the game's own windows do
	UI.Box(body, { 0, 0, 0, 0.22 }, { C.line[1], C.line[2], C.line[3], 0.55 })

	frame.subs, frame.pages = {}, {}
	for i, page in ipairs(ns.Pages) do
		local sub = CreateFrame("Button", nil, frame)
		sub.page = page
		sub.text = sub:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		sub.text:SetPoint("CENTER")
		sub.text:SetText(page.nav or page.title)
		sub:SetSize((sub.text:GetStringWidth() or 60) + 22, 22)
		sub.line = Underline(sub)
		local hover = sub:CreateTexture(nil, "HIGHLIGHT")
		hover:SetTexture(HIGHLIGHT)
		hover:SetBlendMode("ADD")
		hover:SetAlpha(0.3)
		hover:SetAllPoints()
		sub:SetScript("OnClick", function() UI.Open(page.key) end)
		frame.subs[i] = sub
		local holder = CreateFrame("Frame", nil, body)
		holder:SetAllPoints()
		holder:Hide()
		holder.built, holder.broken = false, false
		frame.pages[i] = holder
	end

	-- The status line: the guild and who is on, and the guild's addon state
	frame.guild = UI.Text(frame, "small", C.muted)
	frame.guild:SetPoint("BOTTOMLEFT", EDGE + 6, 7)
	frame.sync = UI.Text(frame, "small", C.muted)
	frame.sync:SetPoint("BOTTOMRIGHT", -EDGE - 6, 7)
	frame.lock = UI.Text(frame, "small", C.amber)
	frame.lock:SetPoint("TOPRIGHT", -EDGE - 10, -61)
	frame.lock:SetText("Wishlists are locked")
	frame:Hide()
	-- Who is online only stays right while the guild list is asked for again
	C_Timer.NewTicker(15, function()
		if frame:IsShown() then ns.RequestRoster() end
	end)
end

function UI.Open(key)
	if not ns.db then return end
	if not frame then
		local ok, err = pcall(Build)
		if not ok then
			if frame then frame:Hide() end
			frame = nil
			geterrorhandler()(err)
			return
		end
	end
	current = PageIndex(key) or current or 1
	local page = ns.Pages[current]
	ns.db.ui.page = page.key
	if page.group then
		ns.db.ui.sub = ns.db.ui.sub or {}
		ns.db.ui.sub[page.group] = page.key
	end
	frame:Show()
	frame:Raise()
	ns.RequestRoster()
	Refresh()
end

local lastToggle = 0
-- With a page named, the window opens there; without one, where it was last
function UI.Toggle(key)
	if GetTime() - lastToggle < 0.3 then return end
	lastToggle = GetTime()
	if frame and frame:IsShown() then frame:Hide() else UI.Open(type(key) == "string" and key or (ns.db and ns.db.ui.page)) end
end

for _, signal in ipairs({ "WISH", "AWARDS", "CATALOG", "SETTINGS", "PEERS", "ROSTER", "ITEMS", "DROP", "GROUP", "RAID", "NOTICES", "EVENTS", "PROFILES", "CHAT", "POLLS", "BANK", "GEAR", "GROUPS" }) do
	ns.Listen(signal, UI.Refresh)
end

-- Shift-clicking an item anywhere puts its link in our box while that box has focus
local function TakeLink(link)
	local edit = UI.activeEdit
	if edit and edit:IsVisible() and edit:HasFocus() and type(link) == "string" and not ns.IsSecret(link) then
		edit:SetText(link)
	end
end
if ChatEdit_InsertLink then hooksecurefunc("ChatEdit_InsertLink", TakeLink) end
if ChatFrameUtil and ChatFrameUtil.InsertLink then hooksecurefunc(ChatFrameUtil, "InsertLink", TakeLink) end

-- Minimap button ---------------------------------------------------------------

local function BuildMinimap()
	local broker = LibStub and LibStub("LibDataBroker-1.1", true)
	local icon = LibStub and LibStub("LibDBIcon-1.0", true)
	ns.db.ui.minimap = ns.db.ui.minimap or {}
	local function Tooltip(tt)
		tt:AddLine("Leather Gear Solid", C.accent[1], C.accent[2], C.accent[3])
		tt:AddLine("Click to open. Drag to move.", 0.71, 0.75, 0.78)
	end
	if broker and icon then
		local launcher = broker:NewDataObject("LeatherGearSolid", {
			type = "launcher", text = "Leather Gear Solid", icon = "Interface\\Icons\\INV_Chest_Leather_06",
			OnClick = UI.Toggle, OnTooltipShow = Tooltip,
		})
		if launcher and pcall(icon.Register, icon, "LeatherGearSolid", launcher, ns.db.ui.minimap) then
			UI.minimap = { Show = function() icon:Show("LeatherGearSolid") end, Hide = function() icon:Hide("LeatherGearSolid") end }
			return
		end
	end
	local b = CreateFrame("Button", "LeatherGearSolidMinimapButton", Minimap)
	b:SetSize(31, 31)
	b:SetFrameStrata("MEDIUM")
	b:SetFrameLevel(8)
	b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
	local border = b:CreateTexture(nil, "OVERLAY")
	border:SetSize(50, 50)
	border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	border:SetPoint("TOPLEFT")
	local tex = b:CreateTexture(nil, "ARTWORK")
	tex:SetSize(18, 18)
	tex:SetTexture("Interface\\Icons\\INV_Chest_Leather_06")
	tex:SetPoint("CENTER")
	local function Place()
		local angle = math.rad(ns.db.ui.minimap.minimapPos or 215)
		local radius = Minimap:GetWidth() / 2 + 5
		b:ClearAllPoints()
		b:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
	end
	b:RegisterForClicks("AnyUp")
	b:RegisterForDrag("LeftButton")
	b:SetScript("OnMouseDown", function(self) self.downX, self.downY = GetCursorPosition() end)
	b:SetScript("OnDragStart", function(self)
		self:SetScript("OnUpdate", function()
			local mx, my = Minimap:GetCenter()
			local x, y = GetCursorPosition()
			local scale = Minimap:GetEffectiveScale()
			ns.db.ui.minimap.minimapPos = math.deg(math.atan2(y / scale - my, x / scale - mx)) % 360
			Place()
		end)
	end)
	b:SetScript("OnDragStop", function(self)
		self:SetScript("OnUpdate", nil)
		-- A mouse that moved a few pixels while clicking meant a click, not a drag
		local x, y = GetCursorPosition()
		if self.downX and math.abs(x - self.downX) + math.abs(y - self.downY) < 12 * UIParent:GetEffectiveScale() then UI.Toggle() end
	end)
	b:SetScript("OnClick", UI.Toggle)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		Tooltip(GameTooltip)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", GameTooltip_Hide)
	Place()
	UI.minimap = b
end

function UI.ApplyMinimap()
	if not UI.minimap then BuildMinimap() end
	if ns.db.ui.minimap.hide then UI.minimap:Hide() else UI.minimap:Show() end
end

ns.On("PLAYER_LOGIN", function()
	if ns.db then UI.ApplyMinimap() end
end)

SLASH_LEATHERGEARSOLID1 = "/lgs"
SLASH_LEATHERGEARSOLID2 = "/leathergearsolid"
SlashCmdList.LEATHERGEARSOLID = function() UI.Toggle() end
