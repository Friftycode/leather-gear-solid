local _, ns = ...

local UI = {}
ns.UI = UI
ns.Pages = {}

-- Built from the game's own UI parts wherever the client has them, so players already know them.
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

-- Measures copied from the game's profession window: 594 high, panes 72 under the top edge,
-- inset 484 high with a strip under it.
local FRAME_W, FRAME_H = 960, 594
local TOP, NAV_W, PAD, INSET_H = 72, 160, 8, 484
local BODY_W, BODY_H = FRAME_W - 5 - NAV_W - 2 - 2 - PAD * 2, INSET_H - PAD * 2
UI.CONTENT_W, UI.CONTENT_H = BODY_W, BODY_H

local HIGHLIGHT = "Interface\\QuestFrame\\UI-QuestTitleHighlight"
local FONTS = {
	body = "GameFontHighlight", small = "GameFontHighlightSmall", bold = "GameFontNormal",
	title = "GameFontNormalLarge", rank = "GameFontNormalLarge",
}

-- Returns false when this client lacks the atlas, so the caller draws its own.
function UI.HasAtlas(name)
	return C_Texture ~= nil and C_Texture.GetAtlasInfo ~= nil and C_Texture.GetAtlasInfo(name) ~= nil
end

function UI.Atlas(tex, name)
	if not UI.HasAtlas(name) then return false end
	tex:SetAtlas(name)
	return true
end

function UI.RowMarks(row, inset)
	inset = inset or 0
	row.mark = row:CreateTexture(nil, "BORDER")
	row.mark:SetPoint("TOPLEFT", inset, 0)
	row.mark:SetPoint("BOTTOMRIGHT", -inset, 0)
	if not UI.Atlas(row.mark, "Professions_Recipe_Active") then
		row.mark:SetTexture(HIGHLIGHT)
		row.mark:SetBlendMode("ADD")
		row.mark:SetVertexColor(1, 0.82, 0, 0.75)
	end
	local hover = row:CreateTexture(nil, "HIGHLIGHT")
	hover:SetPoint("TOPLEFT", inset, 0)
	hover:SetPoint("BOTTOMRIGHT", -inset, 0)
	if UI.Atlas(hover, "Professions_Recipe_Hover") then
		hover:SetAlpha(0.5)
	else
		hover:SetTexture(HIGHLIGHT)
		hover:SetBlendMode("ADD")
		hover:SetAlpha(0.35)
	end
end

function UI.Text(parent, kind, color)
	local fs = parent:CreateFontString(nil, "OVERLAY", FONTS[kind or "body"])
	fs:SetJustifyH("LEFT")
	color = color or C.text
	fs:SetTextColor(color[1], color[2], color[3])
	return fs
end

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

-- The game's red panel button. style "chip" is a toggle that stays lit while on (UI.Lit).
-- A client without the template gets one drawn here.
function UI.Button(parent, text, width, height, style)
	local b
	do
		-- SharedButtonSmallTemplate is only a fallback: its ends stay dark under the mouse.
		for _, template in ipairs({ "UIPanelButtonTemplate", "SharedButtonSmallTemplate" }) do
			local ok, native = pcall(CreateFrame, "Button", nil, parent, template)
			-- SharedButtonSmallTemplate draws nothing until it has found its atlas
			if ok and native and template == "SharedButtonSmallTemplate" and type(native.leftAtlasInfo) ~= "table" then
				native:Hide()
				ok = false
			end
			if ok and native then
				b = native
				b:SetSize(width, math.min(height or 22, 24))
				b:SetText(text)
				b.text = b:GetFontString()
				b.native = true
				-- Swapping in the highlight font shows it on without changing the text size
				local okN, normal = pcall(b.GetNormalFontObject, b)
				local okH, highlight = pcall(b.GetHighlightFontObject, b)
				b.fonts = okN and okH and normal and highlight and { normal, highlight } or false
				function b:SetOn(enabled) self:SetEnabled(enabled) end
				break
			end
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

-- One flat bar split into choices, the picked one gold and underlined. items: { key, text, atlas }.
-- An atlas the client lacks is left out rather than drawn as a green box.
-- An item's w, when given, is its own width; the rest are segW wide
function UI.Segments(parent, items, segW, height, onPick)
	local bar = CreateFrame("Frame", nil, parent)
	local total = 0
	for _, item in ipairs(items) do total = total + (item.w or segW) end
	bar:SetSize(total, height)
	UI.Box(bar, { 0, 0, 0, 0.45 }, C.line)
	bar.buttons = {}
	local x = 0
	for i, item in ipairs(items) do
		local b = CreateFrame("Button", nil, bar)
		b:SetSize(item.w or segW, height)
		b:SetPoint("LEFT", x, 0)
		x = x + (item.w or segW)
		b.fill = b:CreateTexture(nil, "BACKGROUND")
		b.fill:SetPoint("TOPLEFT", 1, -1)
		b.fill:SetPoint("BOTTOMRIGHT", -1, 1)
		b.fill:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.16)
		b.fill:Hide()
		b.mark = b:CreateTexture(nil, "ARTWORK")
		b.mark:SetPoint("BOTTOMLEFT", 1, 1)
		b.mark:SetPoint("BOTTOMRIGHT", -1, 1)
		b.mark:SetHeight(2)
		b.mark:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 1)
		b.mark:Hide()
		local hover = b:CreateTexture(nil, "HIGHLIGHT")
		hover:SetAllPoints()
		hover:SetColorTexture(1, 0.85, 0.4, 0.08)
		if i > 1 then
			local divider = UI.Line(b, C.line)
			divider:SetWidth(1)
			divider:SetPoint("TOPLEFT", 0, -4)
			divider:SetPoint("BOTTOMLEFT", 0, 4)
		end
		b.text = UI.Text(b, "bold", C.sec)
		b.text:SetText(item.text)
		local atlas
		for _, name in ipairs(item.atlas or {}) do
			if not atlas and UI.HasAtlas(name) then atlas = name end
		end
		if atlas then
			b.icon = b:CreateTexture(nil, "OVERLAY")
			b.icon:SetSize(height - 8, height - 8)
			UI.Atlas(b.icon, atlas)
			local textW = tonumber((b.text:GetStringWidth())) or 0
			b.icon:SetPoint("CENTER", -(textW / 2) - 2, 0)
			b.text:SetPoint("LEFT", b.icon, "RIGHT", 4, 0)
		else
			b.text:SetPoint("CENTER", 0, 0)
		end
		b:SetScript("OnClick", function() onPick(item.key) end)
		function b:SetOn(enabled)
			self:SetEnabled(enabled)
			self:SetAlpha(enabled and 1 or 0.4)
		end
		b.key = item.key
		bar.buttons[item.key] = b
	end
	function bar:Select(key)
		for k, b in pairs(self.buttons) do
			local on = k == key
			b.fill:SetShown(on)
			b.mark:SetShown(on)
			local c = on and C.accent or C.sec
			b.text:SetTextColor(c[1], c[2], c[3])
			b.lit = on
		end
	end
	return bar
end

function UI.Lit(button, on, color)
	if button.native then
		-- Held PUSHED with its highlight font: the game's look for a pressed button, same text size
		if type(button.SetButtonState) == "function" then pcall(button.SetButtonState, button, on and "PUSHED" or "NORMAL", on and true or false) end
		if type(button.UpdateButton) == "function" then pcall(button.UpdateButton, button) end
		if button.fonts then pcall(button.SetNormalFontObject, button, button.fonts[on and 2 or 1]) end
		button.lit = on and true or false
		return
	end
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

-- A player's raid lockouts for a tooltip, with raid IDs beside the team's. A member saved to
-- another ID than the team cannot join the team there.
function UI.AddLocks(tip, locks)
	for i, lock in ipairs(locks) do
		if i > 1 then tip:AddLine(" ") end
		tip:AddDoubleLine("Saved to " .. lock.r, ("%d/%d bosses dead"):format(lock.c, lock.n), C.amber[1], C.amber[2], C.amber[3], C.sec[1], C.sec[2], C.sec[3])
		for _, boss in ipairs(lock.b or {}) do
			tip:AddLine("|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_8:12|t " .. boss, C.text[1], C.text[2], C.text[3])
		end
		tip:AddLine("Resets " .. date("%a %d %b, %H:%M", lock.at), C.muted[1], C.muted[2], C.muted[3])
		if lock.id then
			local text, c = "Raid ID " .. ("%.0f"):format(lock.id), C.muted
			if (lock.mates or 0) > 0 then
				text = text .. (lock.mates == 1 and ", the same as 1 more on the team" or (", the same as %d more on the team"):format(lock.mates))
			elseif (lock.others or 0) > 0 then
				text, c = text .. ", not the one the rest of the team is saved to", C.bad
			end
			tip:AddLine(text, c[1], c[2], c[3], true)
		end
	end
end

-- plain true: a few lines of text, which the game's input box cannot hold.
-- plain "search": the game's search box.
function UI.Edit(parent, width, height, placeholder, plain)
	local e, search
	if plain ~= true then
		local ok, native = pcall(CreateFrame, "EditBox", nil, parent, plain == "search" and "SearchBoxTemplate" or "InputBoxTemplate")
		if ok and native then
			e = native
			e:SetSize(width, height or 22)
			search = plain == "search" and type(e.Instructions) == "table"
			if not search then e:SetTextInsets(2, 2, 0, 0) end
		end
	end
	if not e then
		e = CreateFrame("EditBox", nil, parent)
		e:SetSize(width, height or 22)
		UI.Box(e, { 0, 0, 0, 0.45 }, C.line)
		e:SetTextInsets(8, 8, 0, 0)
	end
	e:SetAutoFocus(false)
	if not search then e:SetFontObject("GameFontHighlight") end
	if search then
		e.hint = e.Instructions
		e.hint:SetText(placeholder or "")
	else
		e.hint = e:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		e.hint:SetPoint("LEFT", e.edges and 8 or 3, 0)
		e.hint:SetText(placeholder or "")
		e:HookScript("OnTextChanged", function(self) self.hint:SetShown(self:GetText() == "") end)
	end
	e:SetScript("OnEscapePressed", e.ClearFocus)
	e:SetScript("OnEnterPressed", e.ClearFocus)
	e:HookScript("OnEditFocusGained", function(self) UI.activeEdit = self end)
	return e
end

-- The game's Filter button. choices: { { key, label } }, ticked in state; defaults ticked at start.
-- Returns nil on a client without that button, where chips do the job.
-- more: choices that change, as a guild's ranks: menu(root) adds them, plain() says none is picked and
-- reset() unpicks them
function UI.Filter(parent, choices, state, onChange, defaults, more)
	if not WowStyle1FilterDropdownMixin then return nil end
	local ok, b = pcall(CreateFrame, "DropdownButton", nil, parent, "WowStyle1FilterDropdownTemplate")
	if not ok or not b then return nil end
	defaults = defaults or {}
	local function Plain()
		for _, choice in ipairs(choices) do
			if (state[choice[1]] == true) ~= (defaults[choice[1]] == true) then return false end
		end
		return not (more and more.plain) or more.plain()
	end
	local filled = type(b.SetupMenu) == "function" and pcall(b.SetupMenu, b, function(_, root)
		for _, choice in ipairs(choices) do
			root:CreateCheckbox(choice[2], function() return state[choice[1]] == true end, function()
				state[choice[1]] = not state[choice[1]]
				onChange()
			end)
		end
		if more and more.menu then more.menu(root) end
	end)
	if not filled then
		b:Hide()
		return nil
	end
	if type(b.SetIsDefaultCallback) == "function" and type(b.SetDefaultCallback) == "function" then
		pcall(b.SetIsDefaultCallback, b, Plain)
		pcall(b.SetDefaultCallback, b, function()
			for _, choice in ipairs(choices) do state[choice[1]] = defaults[choice[1]] == true end
			if more and more.reset then more.reset() end
			onChange()
		end)
	end
	return b
end

-- The game's dropdown. setup(root) fills the menu each time it opens; label() gives the button text.
-- Returns nil on a client without it, where chips do the job.
function UI.Dropdown(parent, width, setup, label)
	local ok, b = pcall(CreateFrame, "DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
	if not ok or not b then return nil end
	local filled = type(b.SetupMenu) == "function" and pcall(b.SetupMenu, b, function(_, root) setup(root, b) end)
	if not filled then
		b:Hide()
		return nil
	end
	b:SetWidth(width)
	if type(b.SetSelectionTranslator) == "function" then pcall(b.SetSelectionTranslator, b, function() return label() end) end
	function b:Relabel()
		local text = label()
		if type(self.OverrideText) == "function" and pcall(self.OverrideText, self, text) then return end
		if type(self.SetText) == "function" then pcall(self.SetText, self, text) end
	end
	return b
end

-- Not called the officer note: the game has its own officer note, and this is not it.
UI.NOTE, UI.NOTE_TIP = "Secret note", "Only officers and the guild master see it. It is the addon's own, not the game's officer note."

-- While the addon catches up, an empty list says so instead: its data may not be here yet.
-- Lists marked own (local or game data) wait for nobody.
local RECEIVING = "Receiving guild data ..."
local AMBER = ("|cff%02x%02x%02x"):format(math.floor(C.amber[1] * 255 + 0.5), math.floor(C.amber[2] * 255 + 0.5), math.floor(C.amber[3] * 255 + 0.5))
-- Returns nil when the addon is not catching up
function UI.Receiving()
	return ns.Store.Receiving() and (AMBER .. RECEIVING .. "|r") or nil
end
local tables = {}
local function Idle(t)
	local empty = #t.list == 0
	local coming = empty and not t.own and ns.Store.Receiving()
	t.empty:SetShown(empty and not coming)
	t.coming:SetShown(coming)
end

-- A fixed pool of rows; the mouse wheel moves an offset. A row whose data has tip (an item ID)
-- shows that item's tooltip.
-- cols: { key, title, w (or flex), align, font, color, icon, sub, class }.
-- opts: build, fill, onClick, selected, empty, noHeader, own,
-- drag = { on, drop = function(data, place), group(index) }. With group, a line dropped on a line
-- of another group swaps places with it.
function UI.Table(parent, width, height, cols, rowH, opts)
	opts = opts or {}
	local t = CreateFrame("Frame", nil, parent)
	t:SetSize(width, height)
	t.list, t.offset, t.rows, t.heads = {}, 0, {}, {}
	local dragging
	-- Room for the scroll bar, so it never covers a line's buttons
	local BAR = 10
	local fixed, flexible = 24 + BAR + 8 * (#cols - 1), 0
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
			t.heads[col.key] = head
			head:SetPoint("TOPLEFT", x, -7)
			head:SetWidth(col.width)
			head:SetJustifyH(col.align or "LEFT")
		end
		x = x + col.width + 8
	end
	if not opts.noHeader then
		local band = t:CreateTexture(nil, "BACKGROUND")
		band:SetColorTexture(0, 0, 0, 0.35)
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
	-- own: the list shows local or game data, not what the guild's addons send
	t.own = opts.own
	t.coming = UI.Text(t, "body", C.amber)
	t.coming:SetPoint("TOPLEFT", 12, -top - 12)
	t.coming:SetPoint("RIGHT", -12, 0)
	t.coming:SetText(RECEIVING)
	t.coming:Hide()
	tables[#tables + 1] = t

	for i = 1, visible do
		local row = CreateFrame("Button", nil, t)
		row:SetPoint("TOPLEFT", 0, -top - (i - 1) * rowH)
		row:SetPoint("TOPRIGHT", -BAR, -top - (i - 1) * rowH)
		row:SetHeight(rowH)
		row.bg = UI.Fill(row, { 0, 0, 0, 0 })
		UI.RowMarks(row)
		row.head = UI.Text(row, "bold", C.accent)
		row.head:SetPoint("LEFT", 12, -1)
		row.headNote = UI.Text(row, "small", C.muted)
		row.headNote:SetPoint("RIGHT", -12, -1)
		row.headRule = UI.Line(row, C.line)
		row.headRule:SetHeight(1)
		row.headRule:SetPoint("BOTTOMLEFT", 6, 0)
		row.headRule:SetPoint("BOTTOMRIGHT", -6, 0)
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
		row:SetScript("OnEnter", function(self)
			local id, spell = self.data and self.data.tip, self.data and self.data.spellTip
			if dragging then return end
			-- Store.Note gives nothing to non-officers
			local who = self.data and not self.data.heading and type(self.data.name) == "string" and self.data.name
			local note = not (id or spell) and who and ns.Store.Note(who)
			local steps = not (id or spell) and who and self.data.steps
			local hint = not (id or spell) and who and self.data.hint
			local saved = not (id or spell) and who and self.data.saved
			if saved and #saved == 0 then saved = nil end
			if note or steps or hint or saved then
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:SetText(who, ns.ClassColor(who))
				if steps then
					local done = 0
					for _, step in ipairs(steps) do if step.done then done = done + 1 end end
					GameTooltip:AddDoubleLine("Onyxia key", done .. "/" .. #steps, C.muted[1], C.muted[2], C.muted[3], C.muted[1], C.muted[2], C.muted[3])
					for _, step in ipairs(steps) do
						local icon = step.done and "|TInterface\\RaidFrame\\ReadyCheck-Ready:14|t " or "|TInterface\\RaidFrame\\ReadyCheck-NotReady:14|t "
						local c = step.done and C.good or C.sec
						GameTooltip:AddLine(icon .. step.name, c[1], c[2], c[3])
					end
				end
				if hint then GameTooltip:AddLine(hint, C.sec[1], C.sec[2], C.sec[3], true) end
				if saved then
					if steps or hint then GameTooltip:AddLine(" ") end
					UI.AddLocks(GameTooltip, saved)
				end
				if note then
					if steps or hint or saved then GameTooltip:AddLine(" ") end
					GameTooltip:AddLine(UI.NOTE, C.muted[1], C.muted[2], C.muted[3])
					GameTooltip:AddLine(note, 1, 1, 1, true)
				end
				GameTooltip:Show()
				return
			end
			if not (id or spell) then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			-- An enchant makes no item: its spell is shown
			if id then ns.ItemTip(GameTooltip, id) else pcall(GameTooltip.SetHyperlink, GameTooltip, "spell:" .. spell) end
			local more = self.data.tipLines
			if more and #more > 0 then
				GameTooltip:AddLine(" ")
				for _, line in ipairs(more) do GameTooltip:AddLine(line, 1, 1, 1, true) end
			end
			GameTooltip:Show()
		end)
		row:SetScript("OnLeave", GameTooltip_Hide)
		if opts.build then opts.build(row) end
		if opts.drag then
			row:RegisterForDrag("LeftButton")
			row:SetScript("OnDragStart", function(self)
				if self.data and not self.data.heading and #t.list > 1 and (not opts.drag.on or opts.drag.on()) then t:StartDrag(self.data, self.index) end
			end)
			row:SetScript("OnDragStop", function() t:StopDrag(true) end)
		end
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		row:SetScript("OnClick", function(self, button)
			if opts.onClick and self.data and not self.data.heading then opts.onClick(self.data, button) end
		end)
		t.rows[i] = row
	end

	local bar = CreateFrame("Button", nil, t)
	bar:SetWidth(6)
	bar:SetPoint("TOPRIGHT", -3, -top - 2)
	bar:SetPoint("BOTTOMRIGHT", -3, 2)
	UI.Fill(bar, { C.bg[1], C.bg[2], C.bg[3], 0.9 })
	local groove = UI.Line(bar, C.line)
	groove:SetWidth(1)
	groove:SetPoint("TOP")
	groove:SetPoint("BOTTOM")
	local thumb = CreateFrame("Button", nil, bar)
	thumb:SetWidth(6)
	thumb.tex = thumb:CreateTexture(nil, "OVERLAY")
	thumb.tex:SetAllPoints()
	local function Tint(on) thumb.tex:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], on and 0.85 or 0.45) end
	Tint(false)
	thumb:SetScript("OnEnter", function() Tint(true) end)
	thumb:SetScript("OnLeave", function(self) if not self.held then Tint(false) end end)
	bar:Hide()
	t.scrollBar, t.scrollThumb = bar, thumb

	local function Length()
		local h = bar:GetHeight()
		if type(h) ~= "number" or h <= 0 then h = height - top - 4 end
		return h, math.max(18, math.floor(h * visible / math.max(#t.list, 1)))
	end

	local function Place()
		local more = #t.list - visible
		bar:SetShown(more > 0)
		if more <= 0 then return end
		local h, len = Length()
		thumb:SetHeight(len)
		thumb:ClearAllPoints()
		thumb:SetPoint("TOP", bar, "TOP", 0, -math.floor((h - len) * t.offset / more + 0.5))
	end

	local function CursorY()
		if not GetCursorPosition then return nil end
		local _, y = GetCursorPosition()
		local scale = bar:GetEffectiveScale()
		if type(y) ~= "number" or type(scale) ~= "number" then return nil end
		return y / scale
	end

	-- No drag is registered on the handle: a drag would take the release away from OnMouseUp
	local function Release(self)
		self.held = nil
		self:SetScript("OnUpdate", nil)
		Tint(self:IsMouseOver())
	end
	thumb:SetScript("OnMouseDown", function(self)
		local y, topY = CursorY(), self:GetTop()
		if not y or type(topY) ~= "number" then return end
		self.held, self.grab = true, topY - y
		self:SetScript("OnUpdate", function()
			if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then return Release(self) end
			local now, barTop = CursorY(), bar:GetTop()
			if not now or type(barTop) ~= "number" then return end
			local h, len = Length()
			local more = #t.list - visible
			if more <= 0 or h <= len then return end
			local down = barTop - (now + self.grab)
			local offset = math.floor(more * math.max(0, math.min(1, down / (h - len))) + 0.5)
			if offset ~= t.offset then
				t.offset = offset
				t:Paint()
			end
		end)
	end)
	thumb:SetScript("OnMouseUp", Release)
	thumb:SetScript("OnHide", Release)
	bar:SetScript("OnClick", function()
		local y, thumbTop = CursorY(), thumb:GetTop()
		if not y or type(thumbTop) ~= "number" then return end
		t.offset = t.offset + (y > thumbTop and -visible or visible)
		t:Paint()
	end)

	function t:Paint()
		self.offset = math.max(0, math.min(self.offset, #self.list - visible))
		Idle(self)
		Place()
		for i, row in ipairs(self.rows) do
			local index = self.offset + i
			local d = self.list[index]
			row.data, row.index = d, index
			local heading = d and d.heading
			row.head:SetShown(heading ~= nil)
			row.headNote:SetShown(heading ~= nil)
			row.headRule:SetShown(heading ~= nil)
			if heading then
				row.head:SetText(heading)
				row.headNote:SetText(d.headingNote or "")
				for _, col in ipairs(cols) do
					local cell = row.cells[col.key]
					if col.icon then cell:SetTexture(nil) else cell:SetText("") end
					if row.subs[col.key] then row.subs[col.key]:SetText("") end
				end
				if row.classIcon then row.classIcon:Set(nil) end
				row.bg:SetColorTexture(0, 0, 0, 0)
				row.mark:SetShown(false)
				row:SetAlpha(1)
				if opts.headingFill then opts.headingFill(row, d) end
				row:Show()
			elseif d then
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
				if opts.drag then row:SetAlpha(1) end
				if opts.fill then opts.fill(row, d, index) end
				if dragging and (d == dragging.data or (d.id ~= nil and d.id == dragging.data.id)) then row:SetAlpha(0.35) end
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

	if opts.drag then
		local line = t:CreateTexture(nil, "OVERLAY")
		line:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.9)
		line:SetHeight(2)
		line:Hide()
		local held = CreateFrame("Frame", nil, t)
		held:SetFrameStrata("TOOLTIP")
		held:SetSize(30, 30)
		held:Hide()
		held.icon = held:CreateTexture(nil, "ARTWORK")
		held.icon:SetAllPoints()
		held.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		local box = CreateFrame("Frame", nil, t)
		local level = t:GetFrameLevel()
		if type(level) == "number" then box:SetFrameLevel(level + 20) end
		box:SetHeight(rowH)
		UI.Box(box, { C.accent[1], C.accent[2], C.accent[3], 0.12 }, C.accent)
		box:Hide()
		local group = opts.drag.group

		local function Target(self, from)
			local slot, at = self:DragSlot()
			if not slot then return nil end
			if group and at >= 0 then
				local over = self.offset + math.floor(at) + 1
				if over ~= from and self.list[over] and group(over) ~= group(from) then return over, true end
			end
			-- Right above or below itself is where the line already is
			if slot == from or slot == from - 1 then return nil end
			local to = slot < from and slot + 1 or slot
			if group and group(to) ~= group(from) then return nil end
			return to, false, slot
		end

		-- Returns nil when the mouse has left the list sideways: letting go there cancels the drag
		function t:DragSlot()
			local x, y = GetCursorPosition()
			local scale, listTop, left, right = self:GetEffectiveScale(), self:GetTop(), self:GetLeft(), self:GetRight()
			if not (x and scale and listTop and left and right) then return nil end
			x, y = x / scale, y / scale
			if x < left - 40 or x > right + 40 then return nil end
			local at = (listTop - top - y) / rowH
			local slot = self.offset + math.max(0, math.min(visible, math.floor(at + 0.5)))
			return math.min(slot, #self.list), at
		end

		local function Track(self, elapsed)
			local drag = dragging
			if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then return self:StopDrag(true) end
			local slot, at = self:DragSlot()
			-- Held past the top or bottom, the list scrolls, so a line can go beyond the view
			drag.wait = (drag.wait or 0) - elapsed
			if slot and drag.wait <= 0 and ((at < 0 and self.offset > 0) or (at > visible and self.offset < #self.list - visible)) then
				drag.wait = 0.08
				self.offset = self.offset + (at < 0 and -1 or 1)
				self:Paint()
				slot = self:DragSlot()
			end
			local to, swap, gap = Target(self, drag.from)
			line:SetShown(to ~= nil and not swap)
			box:SetShown(swap == true)
			if swap then
				box:ClearAllPoints()
				box:SetPoint("TOPLEFT", 4, -top - (to - 1 - self.offset) * rowH)
				box:SetPoint("TOPRIGHT", -4, -top - (to - 1 - self.offset) * rowH)
			elseif to then
				local y = -top - (gap - self.offset) * rowH + 1
				line:ClearAllPoints()
				line:SetPoint("TOPLEFT", 8, y)
				line:SetPoint("TOPRIGHT", -8, y)
			end
			local x, y = GetCursorPosition()
			local scale = held:GetEffectiveScale()
			held:ClearAllPoints()
			held:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / scale + 10, y / scale - 6)
		end

		function t:StartDrag(data, index)
			dragging = { data = data, from = index }
			GameTooltip:Hide()
			held.icon:SetTexture(data.icon or 134400)
			held:SetShown(not opts.drag.noIcon)
			self:Paint()
			self:SetScript("OnUpdate", Track)
		end

		function t:StopDrag(drop)
			local drag = dragging
			if not drag then return end
			dragging = nil
			self:SetScript("OnUpdate", nil)
			line:Hide()
			held:Hide()
			box:Hide()
			local to = drop and Target(self, drag.from)
			self:Paint()
			if to then opts.drag.drop(drag.data, to) end
		end

		t:SetScript("OnHide", function(self) self:StopDrag(false) end)
	end
	return t
end

local confirm
-- An addon cannot open a web page, so the link stands selected in a box to copy from
local copyBox
-- note: what the box says under the text, when it is not a link for the browser
function UI.Copy(title, link, note)
	if not copyBox then
		copyBox = CreateFrame("Frame", "LeatherGearSolidCopy", UIParent)
		copyBox:SetSize(420, 104)
		copyBox:SetFrameStrata("FULLSCREEN")
		copyBox:SetToplevel(true)
		copyBox:EnableMouse(true)
		UI.Box(copyBox, { C.bg[1], C.bg[2], C.bg[3], 0.98 }, C.line)
		tinsert(UISpecialFrames, "LeatherGearSolidCopy")
		copyBox.title = UI.Text(copyBox, "title")
		copyBox.title:SetPoint("TOPLEFT", 16, -12)
		copyBox.edit = UI.Edit(copyBox, 388, 22, "")
		copyBox.edit:SetPoint("TOPLEFT", 16, -38)
		copyBox.edit:SetMaxLetters(300)
		-- Typing over the link puts it back, so the whole link is always what gets copied
		copyBox.edit:SetScript("OnTextChanged", function(self, user)
			if user and copyBox.link then
				self:SetText(copyBox.link)
				self:HighlightText()
			end
		end)
		copyBox.edit:SetScript("OnEscapePressed", function() copyBox:Hide() end)
		copyBox.edit:SetScript("OnEnterPressed", function() copyBox:Hide() end)
		copyBox.note = UI.Note(copyBox, "Press Ctrl+C to copy, then paste it in your browser.", C.sec)
		copyBox.note:SetPoint("BOTTOMLEFT", 16, 16)
		copyBox.close = UI.Button(copyBox, "Close", 80, 22)
		copyBox.close:SetPoint("BOTTOMRIGHT", -14, 12)
		copyBox.close:SetScript("OnClick", function() copyBox:Hide() end)
		local main = _G.LeatherGearSolidFrame
		if main then main:HookScript("OnHide", function() copyBox:Hide() end) end
		UI.copyBox = copyBox
	end
	copyBox.link = link
	copyBox.title:SetText(title)
	copyBox.note:SetText(note or "Press Ctrl+C to copy, then paste it in your browser.")
	copyBox:ClearAllPoints()
	copyBox:SetPoint("CENTER", _G.LeatherGearSolidFrame or UIParent, "CENTER", 0, 40)
	copyBox:Show()
	copyBox:Raise()
	copyBox.edit:SetText(link)
	copyBox.edit:SetFocus()
	copyBox.edit:HighlightText()
end

-- Text of many lines to copy, as a list for a spreadsheet: all of it selected in a box that scrolls.
-- Anything that changes it, typing or a shift-clicked link, puts the text back, and a click keeps it
-- all selected, so the whole of it is what gets copied.
local copyText
function UI.CopyText(title, text, note)
	if not copyText then
		copyText = CreateFrame("Frame", "LeatherGearSolidCopyText", UIParent)
		copyText:SetSize(560, 380)
		copyText:SetFrameStrata("FULLSCREEN")
		copyText:SetToplevel(true)
		copyText:EnableMouse(true)
		UI.Box(copyText, { C.bg[1], C.bg[2], C.bg[3], 0.98 }, C.line)
		tinsert(UISpecialFrames, "LeatherGearSolidCopyText")
		copyText.title = UI.Text(copyText, "title")
		copyText.title:SetPoint("TOPLEFT", 16, -12)
		local edit, box = UI.NoteArea(copyText, 528, 20, "", 0)
		box:SetPoint("TOPLEFT", 16, -38)
		local function All(self)
			self:SetCursorPosition(0)
			self:HighlightText()
		end
		edit:HookScript("OnTextChanged", function(self)
			if copyText.text and self:GetText() ~= copyText.text then
				self:SetText(copyText.text)
				All(self)
			end
		end)
		edit:HookScript("OnEditFocusGained", All)
		edit:HookScript("OnMouseUp", All)
		-- The top stays in view: the caret is not followed in a box nobody types in
		edit:SetScript("OnCursorChanged", nil)
		copyText.All = All
		edit:SetScript("OnEscapePressed", function() copyText:Hide() end)
		copyText.edit = edit
		copyText.note = UI.Note(copyText, "", C.sec)
		copyText.note:SetPoint("BOTTOMLEFT", 16, 18)
		copyText.close = UI.Button(copyText, "Close", 80, 22)
		copyText.close:SetPoint("BOTTOMRIGHT", -14, 12)
		copyText.close:SetScript("OnClick", function() copyText:Hide() end)
		local main = _G.LeatherGearSolidFrame
		if main then main:HookScript("OnHide", function() copyText:Hide() end) end
		UI.copyText = copyText
	end
	copyText.text = text
	copyText.title:SetText(title)
	copyText.note:SetText(note or "Press Ctrl+C to copy.")
	copyText:ClearAllPoints()
	copyText:SetPoint("CENTER", _G.LeatherGearSolidFrame or UIParent, "CENTER", 0, 20)
	copyText:Show()
	copyText:Raise()
	copyText.edit:SetText(text)
	copyText.edit:SetFocus()
	copyText.All(copyText.edit)
end

-- A box to write a short text about a player: Enter or Save keeps it, Escape or Cancel leaves it as it was.
-- With onDone it also has a Done button, for a text that is finished rather than changed.
local writeNote
function UI.WriteNote(title, text, note, onSave, onDone)
	if not writeNote then
		writeNote = CreateFrame("Frame", "LeatherGearSolidWriteNote", UIParent)
		writeNote:SetSize(420, 176)
		-- Above the team editor it is opened from, which is a dialog and would cover it when clicked. The
		-- copy and confirm boxes share this layer, so the one opened last is on top.
		writeNote:SetFrameStrata("FULLSCREEN")
		writeNote:SetToplevel(true)
		writeNote:EnableMouse(true)
		UI.Box(writeNote, { C.bg[1], C.bg[2], C.bg[3], 0.98 }, C.line)
		tinsert(UISpecialFrames, "LeatherGearSolidWriteNote")
		writeNote.title = UI.Text(writeNote, "title")
		writeNote.title:SetPoint("TOPLEFT", 16, -12)
		writeNote.title:SetPoint("RIGHT", -16, 0)
		writeNote.title:SetJustifyH("LEFT")
		local edit, box = UI.NoteArea(writeNote, 388, 4, "", ns.Store.NOTE_MAX)
		box:SetPoint("TOPLEFT", 16, -38)
		local function Save()
			local run = writeNote.onSave
			writeNote:Hide()
			if run then run(edit:GetText()) end
		end
		edit:SetScript("OnEnterPressed", Save)
		edit:SetScript("OnEscapePressed", function() writeNote:Hide() end)
		writeNote.edit = edit
		writeNote.note = UI.Note(writeNote, "", C.sec)
		writeNote.note:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 0, -6)
		writeNote.note:SetPoint("RIGHT", -16, 0)
		writeNote.note:SetJustifyH("LEFT")
		writeNote.cancel = UI.Button(writeNote, "Cancel", 80, 22)
		writeNote.cancel:SetPoint("BOTTOMRIGHT", -14, 12)
		writeNote.cancel:SetScript("OnClick", function() writeNote:Hide() end)
		writeNote.save = UI.Button(writeNote, "Save", 80, 22)
		writeNote.save:SetPoint("RIGHT", writeNote.cancel, "LEFT", -8, 0)
		writeNote.save:SetScript("OnClick", Save)
		writeNote.done = UI.Button(writeNote, "Done", 80, 22)
		writeNote.done:SetPoint("BOTTOMLEFT", 14, 12)
		writeNote.done:SetScript("OnClick", function()
			local run = writeNote.onDone
			writeNote:Hide()
			if run then run() end
		end)
		writeNote.Save = Save
		local main = _G.LeatherGearSolidFrame
		if main then main:HookScript("OnHide", function() writeNote:Hide() end) end
		UI.writeNote = writeNote
	end
	writeNote.title:SetText(title)
	writeNote.note:SetText(note or "")
	writeNote.onSave, writeNote.onDone = onSave, onDone
	writeNote.done:SetShown(onDone ~= nil)
	writeNote:ClearAllPoints()
	writeNote:SetPoint("CENTER", _G.LeatherGearSolidFrame or UIParent, "CENTER", 0, 40)
	writeNote:Show()
	writeNote:Raise()
	writeNote.edit:SetText(text or "")
	writeNote.edit:SetFocus()
	writeNote.edit:SetCursorPosition(#(text or ""))
end

function UI.Confirm(question, detail, yes, onYes)
	if not confirm then
		confirm = CreateFrame("Frame", "LeatherGearSolidConfirm", UIParent)
		confirm:SetSize(340, 124)
		confirm:SetFrameStrata("FULLSCREEN")
		confirm:SetToplevel(true)
		confirm:EnableMouse(true)
		UI.Box(confirm, { C.bg[1], C.bg[2], C.bg[3], 0.98 }, C.line)
		tinsert(UISpecialFrames, "LeatherGearSolidConfirm")
		confirm.title = UI.Text(confirm, "title")
		confirm.title:SetPoint("TOPLEFT", 16, -14)
		confirm.title:SetPoint("RIGHT", -16, 0)
		confirm.title:SetJustifyH("LEFT")
		confirm.detail = UI.Text(confirm, "body", C.sec)
		confirm.detail:SetPoint("TOPLEFT", confirm.title, "BOTTOMLEFT", 0, -8)
		confirm.detail:SetPoint("RIGHT", -16, 0)
		confirm.detail:SetJustifyH("LEFT")
		confirm.no = UI.Button(confirm, "Cancel", 90, 22)
		confirm.no:SetPoint("BOTTOMRIGHT", -14, 12)
		confirm.no:SetScript("OnClick", function() confirm:Hide() end)
		confirm.yes = UI.Button(confirm, "", 120, 22)
		confirm.yes:SetPoint("RIGHT", confirm.no, "LEFT", -8, 0)
		confirm.yes:SetScript("OnClick", function()
			local run = confirm.onYes
			confirm:Hide()
			if run then run() end
		end)
		local main = _G.LeatherGearSolidFrame
		if main then main:HookScript("OnHide", function() confirm:Hide() end) end
		UI.confirmBox = confirm
	end
	confirm.title:SetText(question)
	confirm.detail:SetText(detail or "")
	confirm.yes.text:SetText(yes)
	confirm.onYes = onYes
	confirm.no:SetShown(onYes ~= false)
	confirm.yes:ClearAllPoints()
	if onYes == false then confirm.yes:SetPoint("BOTTOMRIGHT", -14, 12) else confirm.yes:SetPoint("RIGHT", confirm.no, "LEFT", -8, 0) end
	confirm:ClearAllPoints()
	local main = _G.LeatherGearSolidFrame
	if main and main:IsShown() then confirm:SetPoint("CENTER", main, "CENTER", 0, 40) else confirm:SetPoint("CENTER", UIParent, "CENTER", 0, 120) end
	confirm:Show()
	confirm:Raise()
end

function UI.Alert(title, detail)
	UI.Confirm(title, detail, "OK", false)
end

-- The game's inset edge from corner and edge pieces, so it keeps its shape at any size.
-- A client without it gets a thin line round the panel.
function UI.Panel(f, dark)
	UI.Fill(f, { 0, 0, 0, dark or 0.3 })
	local ok, slices = pcall(CreateFrame, "Frame", nil, f, "NineSlicePanelTemplate")
	if ok and slices and NineSliceUtil and NineSliceUtil.ApplyLayoutByName and pcall(NineSliceUtil.ApplyLayoutByName, slices, "InsetFrameTemplate") then
		if type(slices.SetAllPoints) == "function" then slices:SetAllPoints() end
		return f
	end
	if ok and slices then slices:Hide() end
	UI.Box(f, nil, { C.line[1], C.line[2], C.line[3], 0.7 })
	return f
end

function UI.Note(parent, text, color)
	local fs = UI.Text(parent, "small", color or C.muted)
	fs:SetText(text or "")
	fs:SetJustifyV("TOP")
	return fs
end

-- One per page at most, for what belongs together
function UI.Card(parent, title, width, height)
	local card = CreateFrame("Frame", nil, parent)
	card:SetSize(width, height)
	UI.Panel(card)
	if title then
		card.title = UI.Label(card, title)
		card.title:SetPoint("TOPLEFT", 14, -12)
	end
	return card
end

-- Only a heading and a rule, no box, so several can share a page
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

-- For dates and times nobody should have to type
function UI.Stepper(parent, width, onStep)
	local f = CreateFrame("Frame", nil, parent)
	f:SetSize(width, 24)
	f.text = UI.Text(f, "body")
	f.text:SetPoint("CENTER")
	local function Arrow(way, step)
		local b = CreateFrame("Button", nil, f)
		b:SetSize(24, 24)
		local art = "Interface\\Buttons\\UI-SpellbookIcon-" .. way .. "Page-"
		b:SetNormalTexture(art .. "Up")
		b:SetPushedTexture(art .. "Down")
		b:SetDisabledTexture(art .. "Disabled")
		b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
		b:SetScript("OnClick", function()
			if PlaySound and SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON then PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) end
			onStep(step)
		end)
		return b
	end
	local prev = Arrow("Prev", -1)
	prev:SetPoint("LEFT")
	local nextButton = Arrow("Next", 1)
	nextButton:SetPoint("RIGHT")
	f.prev, f.next = prev, nextButton
	return f
end

-- A month grid, a line a week from Monday. onPick gets the year, the month and the day.
function UI.DayPicker(parent, width, onPick)
	local b = UI.Button(parent, "", width, 22)
	local box = CreateFrame("Frame", nil, parent)
	local CELL, LEFT = 26, 8
	box:SetSize(LEFT * 2 + CELL * 7, 196)
	box:SetFrameStrata("DIALOG")
	box:SetToplevel(true)
	box:EnableMouse(true)
	UI.Box(box, { C.bg[1], C.bg[2], C.bg[3], 0.98 }, C.line)
	box:SetPoint("TOPLEFT", b, "BOTTOMLEFT", 0, -2)
	box:Hide()
	local shown = { year = 0, month = 0 }
	local days = {}
	local function Draw()
		local first = date("*t", time({ year = shown.year, month = shown.month, day = 1, hour = 12 }))
		local last = date("*t", time({ year = shown.year, month = shown.month + 1, day = 0, hour = 12 })).day
		box.month.text:SetText(date("%B %Y", time({ year = shown.year, month = shown.month, day = 1, hour = 12 })))
		local lead = (first.wday + 5) % 7
		for i, cell in ipairs(days) do
			local day = i - lead
			local on = day >= 1 and day <= last
			cell:SetShown(on)
			if on then
				cell.day = day
				cell.text:SetText(tostring(day))
				UI.Lit(cell, b.year == shown.year and b.month == shown.month and b.day == day)
			end
		end
	end
	box.month = UI.Stepper(box, LEFT * 2 + CELL * 7 - 8, function(step)
		local t = date("*t", time({ year = shown.year, month = shown.month + step, day = 1, hour = 12 }))
		shown.year, shown.month = t.year, t.month
		Draw()
	end)
	box.month:SetPoint("TOP", 0, -6)
	for i, name in ipairs({ "Mo", "Tu", "We", "Th", "Fr", "Sa", "Su" }) do
		local head = UI.Text(box, "small", C.muted)
		head:SetPoint("TOP", box, "TOPLEFT", LEFT + (i - 1) * CELL + CELL / 2, -34)
		head:SetText(name)
	end
	for i = 1, 42 do
		local cell = UI.Button(box, "", CELL - 2, 20, "chip")
		cell:SetPoint("TOPLEFT", LEFT + ((i - 1) % 7) * CELL + 1, -50 - math.floor((i - 1) / 7) * 23)
		cell:SetScript("OnClick", function(self)
			box:Hide()
			onPick(shown.year, shown.month, self.day)
		end)
		days[i] = cell
	end
	b:SetScript("OnClick", function()
		box:SetShown(not box:IsShown())
		if box:IsShown() then
			shown.year, shown.month = b.year, b.month
			box:Raise()
			Draw()
		end
	end)
	parent:HookScript("OnHide", function() box:Hide() end)
	function b:SetDay(at)
		local t = date("*t", at)
		self.year, self.month, self.day = t.year, t.month, t.day
		self.text:SetText(date("%a %d %b %Y", at))
		if box:IsShown() then Draw() end
	end
	b.box, b.days = box, days
	return b
end

function UI.Close(parent, onClick)
	local ok, b = pcall(CreateFrame, "Button", nil, parent, "UIPanelCloseButton")
	if not ok or not b then b = UI.Button(parent, "X", 24, 22) end
	b:SetScript("OnClick", onClick)
	return b
end

function UI.TextArea(parent, width, height, placeholder, limit)
	local e = UI.Edit(parent, width, height, placeholder, true)
	e:SetMultiLine(true)
	e:SetMaxLetters(limit or 400)
	e:SetTextInsets(8, 8, 8, 8)
	e.hint:ClearAllPoints()
	e.hint:SetPoint("TOPLEFT", 8, -9)
	return e
end

-- Wraps, scrolls to follow the cursor; Enter leaves the box.
-- Returns the edit box and the frame round it that is placed and shown.
function UI.NoteArea(parent, width, rows, placeholder, limit)
	local LINE = 14
	local seen = rows * LINE
	local box = CreateFrame("Frame", nil, parent)
	box:SetSize(width, seen + 12)
	UI.Panel(box, 0.45)
	local view = CreateFrame("ScrollFrame", nil, box)
	view:SetPoint("TOPLEFT", 8, -6)
	view:SetPoint("BOTTOMRIGHT", -14, 6)
	local e = CreateFrame("EditBox", nil, view)
	e:SetMultiLine(true)
	e:SetAutoFocus(false)
	e:SetFontObject("GameFontHighlight")
	e:SetSize(width - 22, seen)
	e:SetMaxLetters(limit or 400)
	view:SetScrollChild(e)
	e.hint = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	e.hint:SetPoint("TOPLEFT", 8, -8)
	e.hint:SetText(placeholder or "")
	local bar = CreateFrame("Frame", nil, box)
	bar:SetWidth(4)
	bar:SetPoint("TOPRIGHT", -4, -6)
	bar:SetPoint("BOTTOMRIGHT", -4, 6)
	local thumb = bar:CreateTexture(nil, "OVERLAY")
	thumb:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.6)
	thumb:SetWidth(4)
	bar:Hide()

	local function Over()
		local h = e:GetHeight()
		return math.max(0, (type(h) == "number" and h or seen) - seen)
	end
	local function Scroll(to)
		local over = Over()
		to = math.max(0, math.min(over, to or 0))
		view:SetVerticalScroll(to)
		bar:SetShown(over > 0)
		if over > 0 then
			local len = math.max(10, math.floor(seen * seen / (seen + over)))
			thumb:SetHeight(len)
			thumb:ClearAllPoints()
			thumb:SetPoint("TOP", bar, "TOP", 0, -math.floor((seen - len) * to / over + 0.5))
		end
		e.at = to
	end
	e.at = 0
	e:SetScript("OnCursorChanged", function(self, _, y, _, height)
		if not self:HasFocus() then return end
		local top, h = -(tonumber(y) or 0), tonumber(height) or LINE
		if top < self.at then Scroll(top) elseif top + h > self.at + seen then Scroll(top + h - seen) else Scroll(self.at) end
	end)
	local function Wheel(_, delta) Scroll(e.at - delta * LINE) end
	for _, part in ipairs({ box, view, e }) do
		part:EnableMouseWheel(true)
		part:SetScript("OnMouseWheel", Wheel)
	end
	box:EnableMouse(true)
	box:SetScript("OnMouseDown", function() e:SetFocus() end)
	e:SetScript("OnTextChanged", function(self, user)
		self.hint:SetShown(self:GetText() == "")
		if not user then Scroll(0) else Scroll(self.at) end
	end)
	e:SetScript("OnEscapePressed", e.ClearFocus)
	e:SetScript("OnEnterPressed", e.ClearFocus)
	e:HookScript("OnEditFocusGained", function(self) UI.activeEdit = self end)
	e.Scroll, e.box, e.bar = Scroll, box, bar
	return e, box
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
		-- A space in a name would end it in /w: it takes a hyphen there
		ChatFrame_OpenChat("/w " .. name:gsub(" ", "-") .. " ")
	end
end

-- WoW: Forever refuses rank, note, MOTD and membership changes from addons, even on a click.
-- Only the game's guild window may make them, so we open it.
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

function UI.Away(hours)
	if not hours then return "" end
	if hours < 1 then return "< 1 hour" end
	if hours < 24 then return hours .. " h" end
	if hours < 24 * 30 then return math.floor(hours / 24) .. " d" end
	return math.floor(hours / 24 / 30) .. " mo"
end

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

-- Window
-- Only the page you are on is drawn; a page is built the first time it opens.

local TABS = { "Guild", "Raids", "Professions", "Officers" }
local SETTINGS = "Settings"
local frame, body, current

local function PageIndex(key)
	for i, page in ipairs(ns.Pages) do
		if page.key == key then return i end
	end
end

-- A page of a loot system the guild does not use is left out of the list
local function Hidden(page)
	return page.hide ~= nil and page.hide() == true
end

local function TabPage(tab)
	local last = ns.db.ui.sub and ns.db.ui.sub[tab]
	local index = last and PageIndex(last)
	if index and ns.Pages[index].group == tab and not Hidden(ns.Pages[index]) then return last end
	for _, page in ipairs(ns.Pages) do
		if page.group == tab and not Hidden(page) then return page.key end
	end
end

local function Refresh()
	if not frame or not frame:IsShown() then return end
	local g, officer, raider = ns.G(), ns.IsOfficer(ns.Me()), ns.IsRaider()
	-- A rank that lost officer or raider status leaves those pages
	if ns.Pages[current].group == "Officers" and not officer then current = 1 end
	if ns.Pages[current].group == "Raids" and not raider then
		current = 1
		ns.db.ui.page = ns.Pages[1].key
	end
	-- The officers changed the loot system: its own page in its place, else the tab's first
	if Hidden(ns.Pages[current]) then
		local was = ns.Pages[current]
		local key = was.alt and PageIndex(was.alt) and not Hidden(ns.Pages[PageIndex(was.alt)]) and was.alt or TabPage(was.group)
		current = key and PageIndex(key) or 1
		ns.db.ui.page = ns.Pages[current].key
	end
	local page = ns.Pages[current]
	local group = page.group or SETTINGS

	local x = 0
	for _, tab in ipairs(frame.tabs) do
		local shown = (tab.name ~= "Officers" or officer) and (tab.name ~= "Raids" or raider)
		tab:SetShown(shown)
		if shown then
			tab:ClearAllPoints()
			if tab.name == SETTINGS then
				tab:SetPoint("BOTTOMRIGHT", frame.strip, "BOTTOMRIGHT", 0, 0)
			else
				tab:SetPoint("BOTTOMLEFT", frame.strip, "BOTTOMLEFT", x, 0)
				x = x + tab:GetWidth() + 1
			end
			tab:SetTabSelected(tab.name == group)
		end
	end

	-- A tab with one part has the tab's own name as the heading
	local y, heads, part = -6, 0, nil
	local function Head(name)
		heads = heads + 1
		local head = frame.heads[heads] or frame.NewHead(heads)
		head.part = group .. "\031" .. name
		head:ClearAllPoints()
		head:SetPoint("TOPLEFT", 4, y)
		head:SetPoint("TOPRIGHT", -4, y)
		head:SetHeaderText(name)
		head:Fold(frame.folded[head.part])
		head:Show()
		y = y - 29
		return head.part
	end
	for _, sub in ipairs(frame.subs) do
		local mine = sub.page.group ~= nil and sub.page.group == page.group and not Hidden(sub.page)
		if mine and (sub.page.section or group) ~= part then
			part = sub.page.section or group
			if heads > 0 then y = y - 6 end
			sub.part = Head(part)
		elseif mine then
			sub.part = frame.heads[heads].part
		end
		local shown = mine and not frame.folded[sub.part]
		sub:SetShown(shown)
		if shown then
			local on = sub.page == page
			sub:ClearAllPoints()
			sub:SetPoint("TOPLEFT", 4, y)
			sub:SetPoint("TOPRIGHT", -4, y)
			y = y - 20
			sub.mark:SetShown(on)
			local c = on and C.text or C.sec
			sub.text:SetTextColor(c[1], c[2], c[3])
		end
	end
	if heads == 0 then Head(group) end
	for i = heads + 1, #frame.heads do frame.heads[i]:Hide() end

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

	local online, waiting = g and ns.AddonOnline() or 0, ns.Comm.Waiting()
	local receiving = g ~= nil and UI.Receiving() or nil
	frame.sync:SetText((not g and "Not in a guild" or receiving or waiting > 0 and ("Sending " .. waiting .. " ...")
		or (online .. " online with the addon")) .. "   Version " .. ns.VERSION)
	local members, here = 0, 0
	for _, m in pairs(ns.roster) do
		members = members + 1
		if m.online then here = here + 1 end
	end
	local guild = g and GetGuildInfo("player")
	frame.guild:SetText(type(guild) == "string" and not ns.IsSecret(guild) and members > 0
		and ("%s   %d members, %d online"):format(guild, members, here) or "")
	local seal, lockAt = ns.Store.SealInfo(), ns.Store.LockAt()
	local system = ns.Store.System()
	frame.lock:SetShown(g ~= nil and raider and system ~= "roll" and (ns.Store.Locked() or lockAt ~= nil))
	if system == "sr" then
		local s = g and g.settings
		frame.lock:SetText(ns.Store.Locked() and (s and s.lock and ("Reserves locked by %s, %s"):format(s.by or "an officer", date("%H:%M", s.t or 0)) or "Reserves are locked")
			or lockAt and ("Reserves lock " .. date("%a %d %b, %H:%M", lockAt)) or "")
	else
		frame.lock:SetText(seal and ("Wishlists locked by %s, %s   seal %s"):format(seal.by or "an officer", date("%H:%M", seal.at), seal.code)
			or ns.Store.Locked() and "Wishlists are locked" or lockAt and ("Wishlists lock " .. date("%a %d %b, %H:%M", lockAt)) or "")
	end
	local holder = frame.pages[current]
	if page.refresh and holder.built and not holder.broken then page.refresh() end
end

function UI.Refresh()
	ns.Debounce("refresh", 0.05, Refresh)
end

local ART = "Interface\\AddOns\\LeatherGearSolid\\Art\\"

local function Shell()
	local icon = ART .. "Portrait.tga"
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
			-- As the profession window does: its own backdrop, no streaks under the title
			local backdrop = "Profession-Background-Overview"
			if portrait and type(f.Bg) == "table" and UI.HasAtlas(backdrop) then
				if SetTextureWithAddressModeOptions then
					pcall(SetTextureWithAddressModeOptions, f.Bg, backdrop)
				else
					f.Bg:SetAtlas(backdrop)
				end
				if type(f.TopTileStreaks) == "table" then f.TopTileStreaks:Hide() end
			end
			return f, portrait and 62 or 12
		end
	end
	local f = CreateFrame("Frame", nil, UIParent)
	UI.Box(f, { C.bg[1], C.bg[2], C.bg[3], 0.97 }, C.line)
	local title = UI.Text(f, "bold", C.accent)
	title:SetPoint("TOP", 0, -5)
	title:SetText("Leather Gear Solid")
	local close = UI.Close(f, function() f:Hide() end)
	close:SetPoint("TOPRIGHT", -3, -2)
	return f, 12
end

-- The game's tab template asks its parent what it would ask a tab system
local function GameTab(strip, id, name)
	local ok, tab = pcall(CreateFrame, "Button", nil, strip, "TabSystemTopButtonTemplate")
	if not ok or not tab then return nil end
	if type(tab.Init) ~= "function" or type(tab.SetTabSelected) ~= "function" or not pcall(tab.Init, tab, id, name) then
		tab:Hide()
		return nil
	end
	return tab
end

-- For a client without that template
local function PlainTab(strip, id, name)
	local tab = CreateFrame("Button", nil, strip)
	tab.text = tab:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	tab.text:SetPoint("CENTER", 0, -1)
	tab.text:SetText(name)
	tab:SetSize(math.max(76, (tab.text:GetStringWidth() or 50) + 30), 28)
	UI.Box(tab, { 0, 0, 0, 0.4 }, C.line)
	local hover = tab:CreateTexture(nil, "HIGHLIGHT")
	hover:SetAllPoints()
	hover:SetColorTexture(1, 0.85, 0.4, 0.10)
	function tab:SetTabSelected(on)
		local c = on and C.text or C.accent
		self.text:SetTextColor(c[1], c[2], c[3])
		self.bg:SetColorTexture(on and C.raised[1] or 0, on and C.raised[2] or 0, on and C.raised[3] or 0, on and 1 or 0.4)
	end
	tab:SetScript("OnClick", function() strip:SetTab(id) end)
	return tab
end

local function ListHead(parent, onClick)
	local ok, head = pcall(CreateFrame, "Button", nil, parent, "ListHeaderVisualTemplate")
	if ok and head and type(head.SetHeaderText) == "function" and type(head.CheckHighlightTitle) == "function" then
		if type(head.SetTitleColor) == "function" and NORMAL_FONT_COLOR then pcall(head.SetTitleColor, head, false, NORMAL_FONT_COLOR) end
		head:SetScript("OnEnter", function(self) self:CheckHighlightTitle(true) end)
		head:SetScript("OnLeave", function(self) self:CheckHighlightTitle(false) end)
		function head:Fold(folded)
			local button = self.CollapseButton
			if type(button) == "table" and type(button.UpdateCollapsedState) == "function" then button:UpdateCollapsedState(folded and true or false) end
		end
	else
		if ok and head then head:Hide() end
		head = CreateFrame("Button", nil, parent)
		UI.Fill(head, { C.raised[1], C.raised[2], C.raised[3], 0.9 })
		head.label = UI.Text(head, "bold", C.accent)
		head.label:SetPoint("LEFT", 8, 0)
		head.sign = UI.Text(head, "bold", C.accent)
		head.sign:SetPoint("RIGHT", -8, 0)
		function head:SetHeaderText(text) self.label:SetText(text) end
		function head:Fold(folded) self.sign:SetText(folded and "+" or "-") end
	end
	head:SetHeight(25)
	head:SetScript("OnClick", onClick)
	return head
end

function UI.Inset(f)
	UI.Fill(f, { 0, 0, 0, 0.3 })
	local art = f:CreateTexture(nil, "BORDER")
	art:SetAllPoints()
	if UI.Atlas(art, "common-insideframe") then return f end
	art:Hide()
	local ok, slices = pcall(CreateFrame, "Frame", nil, f, "NineSlicePanelTemplate")
	if ok and slices and NineSliceUtil and NineSliceUtil.ApplyLayoutByName and pcall(NineSliceUtil.ApplyLayoutByName, slices, "InsetFrameTemplate") then return f end
	if ok and slices then slices:Hide() end
	UI.Box(f, nil, { C.line[1], C.line[2], C.line[3], 0.7 })
	return f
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

	local strip = CreateFrame("Frame", nil, frame)
	-- The game's tab art ends a few points above the tab's own lower edge
	strip:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", left, -TOP - 5)
	strip:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", -12, -TOP - 5)
	strip:SetHeight(32)
	strip.names = {}
	function strip:GetTabWidthConstraints() return 76, 160 end
	function strip:SetTab(id)
		local name = self.names[id]
		local key = name == SETTINGS and "settings" or name and TabPage(name)
		if key then UI.Open(key) end
	end
	function strip:PlayTabSelectSound()
		if PlaySound and SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB then PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB) end
	end
	frame.strip, frame.tabs = strip, {}
	for i = 1, #TABS + 1 do
		local name = TABS[i] or SETTINGS
		strip.names[i] = name
		local tab = GameTab(strip, i, name) or PlainTab(strip, i, name)
		tab.name = name
		frame.tabs[i] = tab
	end

	local nav = CreateFrame("Frame", nil, frame)
	nav:SetPoint("TOPLEFT", 5, -TOP)
	nav:SetSize(NAV_W, FRAME_H - TOP - 5)
	local back = nav:CreateTexture(nil, "BACKGROUND")
	back:SetAllPoints()
	if not UI.Atlas(back, "Professions-background-summarylist") then back:SetColorTexture(0, 0, 0, 0.3) end
	frame.folded, frame.heads = {}, {}
	function frame.NewHead(i)
		local head
		head = ListHead(nav, function()
			frame.folded[head.part] = not frame.folded[head.part]
			UI.Refresh()
		end)
		frame.heads[i] = head
		return head
	end

	local inset = CreateFrame("Frame", nil, frame)
	inset:SetPoint("TOPLEFT", 5 + NAV_W + 2, -TOP)
	inset:SetSize(BODY_W + PAD * 2, BODY_H + PAD * 2)
	UI.Inset(inset)
	body = CreateFrame("Frame", nil, inset)
	body:SetPoint("TOPLEFT", PAD, -PAD)
	body:SetSize(BODY_W, BODY_H)

	frame.subs, frame.pages = {}, {}
	for i, page in ipairs(ns.Pages) do
		local sub = CreateFrame("Button", nil, nav)
		sub.page = page
		sub:SetHeight(20)
		UI.RowMarks(sub)
		sub.text = sub:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		sub.text:SetPoint("LEFT", 14, 0)
		sub.text:SetText(page.nav or page.title)
		sub:SetScript("OnClick", function() UI.Open(page.key) end)
		frame.subs[i] = sub
		local holder = CreateFrame("Frame", nil, body)
		holder:SetAllPoints()
		holder:Hide()
		holder.built, holder.broken = false, false
		frame.pages[i] = holder
	end

	frame.guild = UI.Text(frame, "small", C.sec)
	frame.guild:SetPoint("BOTTOMLEFT", inset, "BOTTOMLEFT", 6, -24)
	frame.sync = UI.Text(frame, "small", C.muted)
	frame.sync:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -6, -24)
	frame.lock = UI.Text(frame, "small", C.amber)
	frame.lock:SetPoint("BOTTOM", inset, "BOTTOM", 0, -24)
	frame.lock:SetText("Wishlists are locked")
	frame:Hide()
	-- Online status only stays right while the guild roster is requested again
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
function UI.Toggle(key)
	if GetTime() - lastToggle < 0.3 then return end
	lastToggle = GetTime()
	if frame and frame:IsShown() then frame:Hide() else UI.Open(type(key) == "string" and key or (ns.db and ns.db.ui.page)) end
end

-- Bound to a click on a hidden button, so no Bindings.xml is needed and it works from the
-- first reload after an update.
local TOGGLE = "LeatherGearSolidToggle"
UI.TOGGLE_BIND = "CLICK " .. TOGGLE .. ":LeftButton"
do
	local button = CreateFrame("Button", TOGGLE, UIParent)
	button:SetScript("OnClick", function() UI.Toggle() end)
	-- A key binding clicks it even while hidden
	button:Hide()
end

-- As the game writes it: "CTRL-L". nil when there is none.
function UI.ToggleKey()
	if type(GetBindingKey) ~= "function" then return nil end
	return (GetBindingKey(UI.TOGGLE_BIND))
end

-- The key bound before is let go; nil unbinds. The second value names what the key did before.
function UI.SetToggleKey(key)
	if type(InCombatLockdown) == "function" and InCombatLockdown() then return false, "Keys cannot be changed in combat." end
	if type(SetBindingClick) ~= "function" or type(SetBinding) ~= "function" or type(GetBindingKey) ~= "function" then
		return false, "This game client cannot bind keys."
	end
	local was
	if key and type(GetBindingAction) == "function" then
		local action = GetBindingAction(key)
		if type(action) == "string" and action ~= "" and action ~= UI.TOGGLE_BIND then was = _G["BINDING_NAME_" .. action] or action end
	end
	for _, old in ipairs({ GetBindingKey(UI.TOGGLE_BIND) }) do SetBinding(old) end
	if key then SetBindingClick(key, TOGGLE, "LeftButton") end
	if type(SaveBindings) == "function" and type(GetCurrentBindingSet) == "function" then SaveBindings(GetCurrentBindingSet()) end
	return true, was
end

-- As the game writes a binding. nil for a modifier alone.
local MODIFIERS = { LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true, LMETA = true, RMETA = true, UNKNOWN = true }
function UI.KeyName(key)
	if type(key) ~= "string" or key == "" or MODIFIERS[key] then return nil end
	local function Down(fn) return type(fn) == "function" and fn() end
	return (Down(IsAltKeyDown) and "ALT-" or "") .. (Down(IsControlKeyDown) and "CTRL-" or "") .. (Down(IsShiftKeyDown) and "SHIFT-" or "") .. key
end

for _, signal in ipairs({ "GUIDE", "OPTIONS", "WISH", "AWARDS", "CATALOG", "SETTINGS", "PEERS", "ROSTER", "ITEMS", "DROP", "GROUP", "RAID", "NOTICES", "EVENTS", "PROFILES", "RECIPES", "CHAT", "POLLS", "BANK", "GEAR", "GROUPS", "NOTES", "INFLOW", "LOGS", "ROSTERLOG", "RESERVES" }) do
	ns.Listen(signal, UI.Refresh)
end
ns.Listen("INFLOW", function()
	for _, t in ipairs(tables) do Idle(t) end
end)

-- Shift-clicking an item anywhere puts its link in our box while that box has focus
local function TakeLink(link)
	local edit = UI.activeEdit
	if edit and edit:IsVisible() and edit:HasFocus() and type(link) == "string" and not ns.IsSecret(link) then
		edit:SetText(link)
	end
end
if ChatEdit_InsertLink then hooksecurefunc("ChatEdit_InsertLink", TakeLink) end
if ChatFrameUtil and ChatFrameUtil.InsertLink then hooksecurefunc(ChatFrameUtil, "InsertLink", TakeLink) end

-- Minimap button

-- Seated as the game's round buttons, whatever the button library did on this client.
-- The icon is a little wider than the ring's hole, so its rim ends under the ring.
local RING, DISC, ICON = 50, 24, 24
local function Seat(button)
	local tex, ring, disc = button.icon, button.border, button.background
	if type(tex) ~= "table" or type(tex.SetPoint) ~= "function" then return end
	button:SetSize(31, 31)
	if type(ring) == "table" and ring.SetPoint then
		ring:ClearAllPoints()
		ring:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)
		ring:SetSize(RING, RING)
	end
	if type(disc) == "table" and disc.SetPoint then
		disc:ClearAllPoints()
		disc:SetPoint("CENTER", button, "CENTER", 0, 0)
		disc:SetSize(DISC, DISC)
	end
	tex:ClearAllPoints()
	tex:SetPoint("CENTER", button, "CENTER", 0, 0)
	tex:SetSize(ICON, ICON)
end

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
			type = "launcher", text = "Leather Gear Solid", icon = ART .. "Minimap.tga",
			OnClick = UI.Toggle, OnTooltipShow = Tooltip,
		})
		if launcher and pcall(icon.Register, icon, "LeatherGearSolid", launcher, ns.db.ui.minimap) then
			-- The library only makes the button once it is to be shown
			local function SeatIcon()
				local button = type(icon.GetMinimapButton) == "function" and icon:GetMinimapButton("LeatherGearSolid")
				if type(button) == "table" then Seat(button) end
			end
			SeatIcon()
			UI.minimap = {
				Show = function() icon:Show("LeatherGearSolid") SeatIcon() end,
				Hide = function() icon:Hide("LeatherGearSolid") end,
			}
			return
		end
	end
	local b = CreateFrame("Button", "LeatherGearSolidMinimapButton", Minimap)
	b:SetSize(31, 31)
	b:SetFrameStrata("MEDIUM")
	b:SetFrameLevel(8)
	b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
	b.border = b:CreateTexture(nil, "OVERLAY")
	b.border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	b.background = b:CreateTexture(nil, "BACKGROUND")
	b.background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetTexture(ART .. "Minimap.tga")
	b.icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)
	Seat(b)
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
		-- A few pixels of movement while clicking meant a click, not a drag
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
-- /lgs errors lists the addon's own last errors, which the game may have hidden
SlashCmdList.LEATHERGEARSOLID = function(text)
	if type(text) == "string" and text:lower():match("^%s*errors") then
		local list = ns.Errors()
		if #list == 0 then
			ns.Print("No errors.")
			return
		end
		for i = 1, math.min(#list, 5) do
			local e = list[i]
			ns.Print(("%s %s  %s%s"):format(date("%d %b %H:%M", e.t), e.v or "", e.e, (e.n or 1) > 1 and ("  (" .. e.n .. " times)") or ""))
		end
		return
	end
	UI.Toggle()
end

-- Alerts
-- Kept in this file: the game only finds a new addon file on restart, not on reload.
do
	local Store, Share, Comm = ns.Store, ns.Share, ns.Comm
	local Alerts = {}
	ns.Alerts = Alerts
	-- Nothing here is sent anywhere: every addon works it out from what the guild already shares.

	local DAY = 86400
	-- Limits so a new install is not walked through the guild's last month
	local FRESH, MOST = 3 * DAY, 3
	local queue, showing, box, ready = {}, nil, nil, false

	function Alerts.On()
		return ns.db ~= nil and ns.db.ui.alerts ~= false
	end

	-- Kept for the account: seen on one character, not shown again on the next
	local function Seen()
		local ui = ns.db.ui
		if type(ui.seen) ~= "table" then ui.seen = {} end
		return ui.seen
	end

	local function Day()
		return date("%Y%m%d", ns.Now())
	end

	local Show

	local function Done()
		if not showing then return end
		Seen()[showing.key] = ns.Now()
		showing = nil
		if box and box:IsShown() then box:Hide() end
		ns.After(0.4, Show)
	end

	local function Build()
		box = CreateFrame("Frame", "LeatherGearSolidAlert", UIParent)
		box:SetSize(420, 140)
		box:SetFrameStrata("DIALOG")
		box:SetToplevel(true)
		box:EnableMouse(true)
		box:SetPoint("TOP", UIParent, "TOP", 0, -150)
		UI.Box(box, { C.bg[1], C.bg[2], C.bg[3], 0.98 }, C.accent)
		tinsert(UISpecialFrames, "LeatherGearSolidAlert")
		box.kind = UI.Text(box, "small", C.accent)
		box.kind:SetPoint("TOPLEFT", 16, -12)
		box.title = UI.Text(box, "title")
		box.title:SetPoint("TOPLEFT", 16, -30)
		box.title:SetPoint("RIGHT", -16, 0)
		box.text = UI.Text(box, "body", C.sec)
		box.text:SetPoint("TOPLEFT", 16, -56)
		box.text:SetWidth(388)
		box.text:SetJustifyV("TOP")
		box.ok = UI.Button(box, "OK", 110, 22, "primary")
		box.ok:SetPoint("BOTTOMRIGHT", -14, 12)
		box.ok:SetScript("OnClick", Done)
		box.more = UI.Text(box, "small", C.muted)
		box.more:SetPoint("BOTTOMLEFT", 16, 17)
		-- Hidden by Escape counts as read. Hidden with the whole UI (cinematic) does not:
		-- the box is still shown then.
		box:SetScript("OnHide", function(self) if showing and not self:IsShown() then Done() end end)
		Alerts.box = box
	end

	function Show()
		if showing or not queue[1] or not ns.db then return end
		if InCombatLockdown and InCombatLockdown() then return ns.After(5, Show) end
		showing = table.remove(queue, 1)
		if not box then Build() end
		box.kind:SetText(showing.from and ("From the officers: " .. showing.from) or "Leather Gear Solid")
		box.title:SetText(showing.title)
		-- Measured at a tall height first, then given its own
		box.text:SetHeight(1000)
		box.text:SetText(showing.text or "")
		local height = (showing.text or "") ~= "" and math.max(14, math.ceil(box.text:GetStringHeight() or 14)) or 0
		box.text:SetHeight(math.max(1, height))
		box:SetHeight(56 + height + 48)
		box.more:SetText(#queue > 0 and (#queue == 1 and "1 more after this" or (#queue .. " more after this")) or "")
		box:Show()
		if box.Raise then box:Raise() end
		if PlaySound then PlaySound(SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959) end
	end

	-- key: shown once per key. chat: a line in chat only, no box.
	function Alerts.Push(key, title, text, from, chat)
		if not Alerts.On() or Seen()[key] then return false end
		for _, waiting in ipairs(queue) do
			if waiting.key == key then return false end
		end
		if showing and showing.key == key then return false end
		ns.Print(title .. ((text and text ~= "") and (": " .. text:gsub("\n", " ")) or ""))
		if chat then
			Seen()[key] = ns.Now()
			return true
		end
		if #queue >= MOST then
			-- Too many waiting: the oldest stays only as its chat line
			Seen()[table.remove(queue, 1).key] = ns.Now()
		end
		queue[#queue + 1] = { key = key, title = title, text = text, from = from }
		Show()
		return true
	end

	function Alerts.Waiting()
		return #queue + (showing and 1 or 0), showing
	end

	-- Only what an officer posted, never what a member passed on
	local function Notices()
		local now, me = ns.Now(), ns.Me()
		local list = {}
		for _, n in ipairs(Share.Notices()) do
			if n.al and not n.unsure and n.by ~= me and n.at > now - FRESH and n.at <= now + 900 then list[#list + 1] = n end
		end
		-- Oldest first, so the newest is read last
		table.sort(list, function(a, b) return a.at < b.at end)
		for _, n in ipairs(list) do Alerts.Push("n:" .. n.id, n.title, n.text, n.by) end
	end

	-- Said once a day to whoever runs an older version than the officers ask for
	local function Version()
		local wanted = Store.Opt("mv")
		if type(wanted) ~= "string" or not ns.VersionOlder(ns.VERSION, wanted) then return end
		-- Stops the plain "guildmates run a newer version" box saying the same
		ns.toldBehind = ns.toldBehind or wanted
		Alerts.Push("v:" .. wanted .. ":" .. Day(), "Update Leather Gear Solid",
			("The officers ask everyone to run version %s or newer. You run %s.\nGet the new version on CurseForge."):format(wanted, ns.VERSION))
	end

	local SOON = 2 * DAY
	local function LockSoon()
		local at = Store.LockAt()
		local now = ns.Now()
		if not at or at <= now or at - now > SOON then return end
		local me, when = ns.Me(), date("%a %d %b, %H:%M", at)
		if not ns.IsRaider(me) then return end
		local kind, n = ns.LootList(me)
		if not kind then return end
		if kind == "Reserves" then
			if n == 0 and Store.Placed()[me] then
				Alerts.Push("r:" .. at .. ":" .. Day(), "You have not reserved any loot", ("The reserves lock on %s. After that only an officer can unlock them.\nOpen Raids, My reserves."):format(when))
			end
			return
		end
		if n == 0 then
			if Store.Placed()[me] then
				Alerts.Push("l:" .. at .. ":" .. Day(), "Your wishlist is empty", ("The wishlists lock on %s. After that only an officer can change yours.\nOpen Raids, My wishlist."):format(when))
			end
		else
			Alerts.Push("lc:" .. at .. ":" .. Day(), ("The wishlists lock on %s"):format(when), ("yours has %d item%s."):format(n, n == 1 and "" or "s"), nil, true)
		end
	end

	local function Delivery()
		-- Only wishlists are handed to the officers; reserves are seen by all
		if not Store.UsesWishlists() then return end
		local state = Store.Delivery()
		if not state then return end
		local g = ns.G()
		local at = g and g.seal and g.seal.at or 0
		local whispers = Comm.Whispers()
		local me = ns.Me()
		if not ns.IsOfficer(me) then
			if not ns.IsRaider(me) then return end
			if (state == "waiting" or state == "unsent") and whispers == false then
				Alerts.Push("w:" .. at .. ":" .. Day(), "Your wishlist cannot reach the officers",
					"The game does not carry private messages between addons here, so the addon cannot hand your wishlist to the officers.\nTell an officer.")
			elseif state == "late" or state == "unsent" then
				Alerts.Push("d:" .. at .. ":" .. Day(), "Your wishlist is not part of the lock yet",
					"it was changed after the officers last heard of it. An officer has to take it in.", nil, true)
			end
		else
			if whispers == false then
				Alerts.Push("wo:" .. at .. ":" .. Day(), "Members' wishlists cannot reach you",
					"The game does not carry private messages between addons here, so no member's addon can hand you a wishlist.")
			end
			local late = 0
			for _ in pairs(Store.Late()) do late = late + 1 end
			if late > 0 then
				Alerts.Push("late:" .. at .. ":" .. late, late == 1 and "1 wishlist waits for an officer" or (late .. " wishlists wait for an officer"),
					"changed before the lock, after the officers last heard of them. Take them in or leave them under Officers, Guild wishlists.", nil, true)
			end
		end
	end

	function Alerts.Check()
		if not ready or not ns.db or not ns.G() or not Alerts.On() then return end
		Notices()
		Version()
		LockSoon()
		Delivery()
	end

	for _, signal in ipairs({ "NOTICES", "SETTINGS", "OPTIONS", "WISH", "WHISPERS", "RAID" }) do
		ns.Listen(signal, function() ns.Debounce("alerts", 3, Alerts.Check) end)
	end

	ns.On("PLAYER_ENTERING_WORLD", function()
		if Alerts.started then return end
		Alerts.started = true
		local seen, now = Seen(), ns.Now()
		for key, at in pairs(seen) do
			if type(at) ~= "number" or at < now - 60 * DAY then seen[key] = nil end
		end
		-- Waits while the guild's answer to the hello is still coming in
		ns.After(40, function()
			ready = true
			Alerts.Check()
		end)
		-- The lock time coming closer says something new without anything changing
		C_Timer.NewTicker(1800, function() Alerts.Check() end)
	end)
end
