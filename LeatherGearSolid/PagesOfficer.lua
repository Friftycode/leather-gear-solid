local _, ns = ...

local UI, Store, Share = ns.UI, ns.Store, ns.Share
local C = UI.C
local W, H = UI.CONTENT_W - 1, UI.CONTENT_H - 1
local PAD = 12

local ROLES = { "Tank", "Off-tank", "Healer", "DPS" }
local CLASSES, SPECS = ns.CLASSES, ns.SPECS

local function Field(parent, text, x, y)
	local label = UI.Label(parent, text)
	label:SetPoint("TOPLEFT", x, y)
	return label
end

-- A right-click on a player: the officers' secret note and a follow-up, each written in a small box.
-- A follow-up waits on Officers > Follow-ups until an officer marks it done.
local PlayerNotes = {}
PlayerNotes.FOLLOW_TIP = "What an officer still has to do about this player. It stays on Officers > Follow-ups until someone marks it done."
function PlayerNotes.Secret(name)
	UI.WriteNote(name .. ": " .. UI.NOTE, Store.Note(name) or "", UI.NOTE_TIP, function(text)
		Store.SetNote(name, text)
		UI.Refresh()
	end)
end
function PlayerNotes.FollowUp(name)
	local fu = Store.FollowUp(name)
	UI.WriteNote("Follow up on " .. name, fu and fu.x or "", PlayerNotes.FOLLOW_TIP, function(text)
		Store.SetFollowUp(name, text)
		UI.Refresh()
	end, fu and function()
		Store.SetFollowUp(name, "")
		UI.Refresh()
	end or nil)
end
function PlayerNotes.Menu(root, name)
	if root.CreateTitle then root:CreateTitle(name) end
	root:CreateButton(Store.Note(name) and "Edit secret note ..." or "Secret note ...", function() PlayerNotes.Secret(name) end)
	local fu = Store.FollowUp(name)
	root:CreateButton(fu and "Edit follow-up ..." or "Follow up ...", function() PlayerNotes.FollowUp(name) end)
	if fu then
		root:CreateButton("Follow-up done", function()
			Store.SetFollowUp(name, "")
			UI.Refresh()
		end)
	end
end
function PlayerNotes.Open(owner, name)
	if MenuUtil and MenuUtil.CreateContextMenu then
		MenuUtil.CreateContextMenu(owner, function(_, root) PlayerNotes.Menu(root, name) end)
	else
		PlayerNotes.Secret(name)
	end
end
ns.PlayerNotes = PlayerNotes

-- Edit raid teams
-- Every team in one window by groups of five; players are dragged or clicked between rows.

do
	local SPEC_ICON = {
		["Warrior:Arms"] = "Ability_Warrior_SavageBlow", ["Warrior:Fury"] = "Ability_Warrior_InnerRage",
		["Warrior:Protection"] = "Ability_Warrior_DefensiveStance", ["Warrior:Offspec Tank"] = "Ability_Warrior_DefensiveStance",
		["Paladin:Holy"] = "Spell_Holy_HolyBolt", ["Paladin:Protection"] = "Spell_Holy_DevotionAura",
		["Paladin:Retribution"] = "Spell_Holy_AuraOfLight", ["Paladin:Offspec Tank"] = "Spell_Holy_DevotionAura",
		["Hunter:Beast Mastery"] = "Ability_Hunter_BeastTaming", ["Hunter:Marksmanship"] = "Ability_Marksmanship",
		["Hunter:Survival"] = "Ability_Hunter_SwiftStrike",
		["Rogue:Assassination"] = "Ability_Rogue_Eviscerate", ["Rogue:Combat"] = "Ability_BackStab", ["Rogue:Subtlety"] = "Ability_Stealth",
		["Priest:Discipline"] = "Spell_Holy_PowerWordShield", ["Priest:Holy"] = "Spell_Holy_Renew", ["Priest:Shadow"] = "Spell_Shadow_ShadowWordPain",
		["Shaman:Elemental"] = "Spell_Nature_Lightning", ["Shaman:Enhancement"] = "Spell_Nature_LightningShield",
		["Shaman:Restoration"] = "Spell_Nature_MagicImmunity",
		["Mage:Arcane"] = "Spell_Holy_MagicalSentry", ["Mage:Fire"] = "Spell_Fire_FlameBolt", ["Mage:Frost"] = "Spell_Frost_FrostBolt02",
		["Warlock:Affliction"] = "Spell_Shadow_DeathCoil", ["Warlock:Demonology"] = "Spell_Shadow_Metamorphosis",
		["Warlock:Destruction"] = "Spell_Shadow_RainOfFire",
		["Druid:Balance"] = "Spell_Nature_StarFall", ["Druid:Feral"] = "Ability_Druid_CatForm", ["Druid:Feral Tank"] = "Ability_Racial_BearForm",
		["Druid:Offspec Tank"] = "Ability_Racial_BearForm", ["Druid:Restoration"] = "Spell_Nature_HealingTouch",
	}
	local COLS, CARD_W, CARD_H, GAP, STEP = 4, 228, 30, 14, 36
	local PAD_IN = 16
	local INNER_W = COLS * CARD_W + (COLS - 1) * GAP + 2 * PAD_IN
	-- A group: its heading, five cards and a line for the party's buffs
	local BUFF_LINE = 18
	local GROUP_H = 24 + 5 * STEP + 10 + BUFF_LINE
	local BASE, EMPTY, FRIEND, HELD = { 1, 1, 1, 0.06 }, { 0, 0, 0, 0.35 }, { 0.30, 0.85, 0.35, 0.28 }, { 1, 0.82, 0, 0.26 }
	local win, scroll, content, benchArea, benchAll, search, ghost
	local SIDE_W, SIDE_ROW = 420, 20
	-- A bench row is inset 12px. Name, spec and rank sit in from its left. Sat out stays at the
	-- panel's right edge, its header 14px in and 48px wide, with a gap so rank text stops short of it.
	local NAME_X, NAME_W = 4, 140
	local SPEC_W = 100
	local SPEC_X = NAME_X + NAME_W + 8
	local RANK_X = SPEC_X + SPEC_W + 8
	local RANK_RIGHT = -(14 + 48 + 6 - 12)
	local side, sideCount, sideRows, sideOffset, sideNames = nil, nil, {}, 0, {}
	local nameHead, specHead, rankHead, outHead
	local cards, labels, used, usedLabels = {}, {}, 0, 0
	local boxes, usedBoxes = {}, 0
	local held, target, hover
	local friends, placedAt, clashes = {}, {}, {}
	local buffIcons, usedBuffs, teamTools = {}, 0, {}
	local Build, Paint, RoleMenu

	local ROLE_ICON = "|TInterface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES:14:14:0:0:64:64:%s|t"
	local TANK_ICON, HEAL_ICON, DPS_ICON = ROLE_ICON:format("0:19:22:41"), ROLE_ICON:format("20:39:1:20"), ROLE_ICON:format("20:39:22:41")

	-- The game's role icons; an off-tank is a tank's shield in the off-tank colour
	local ROLE_FILE = "Interface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES"
	local ROLE_COORDS = { Tank = { 0, 19 / 64, 22 / 64, 41 / 64 }, Healer = { 20 / 64, 39 / 64, 1 / 64, 20 / 64 }, DPS = { 20 / 64, 39 / 64, 22 / 64, 41 / 64 } }
	ROLE_COORDS["Off-tank"] = ROLE_COORDS.Tank
	local ROLE_WORD = { Tank = "tank", ["Off-tank"] = "off-tank", Healer = "heal", DPS = "do damage" }
	local function RoleTexture(tex, role)
		local coords = ROLE_COORDS[role]
		if not coords then return tex:Hide() end
		tex:SetTexture(ROLE_FILE)
		tex:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
		if role == "Off-tank" then tex:SetVertexColor(0.78, 0.68, 1) else tex:SetVertexColor(1, 1, 1) end
		tex:Show()
	end

	local function Roles(rows, first, last)
		local t, h, d = 0, 0, 0
		for i = first, last do
			local row = rows[i]
			if row and row.p then
				if row.r == "Tank" or row.r == "Off-tank" then t = t + 1 elseif row.r == "Healer" then h = h + 1 else d = d + 1 end
			end
		end
		return ("%s %d  %s %d  %s %d"):format(TANK_ICON, t, HEAL_ICON, h, DPS_ICON, d)
	end

	local function Hex(color)
		return ("|cff%02x%02x%02x"):format(math.floor(color[1] * 255), math.floor(color[2] * 255), math.floor(color[3] * 255))
	end

	-- Class names as the spec list spells them. Capitalizing the class file works only because
	-- there is no Death Knight in this game.
	local function ClassOf(name, fallback)
		local m = name and ns.roster[name]
		local file = m and m.classFile
		if type(file) == "string" and file ~= "" then return file:sub(1, 1) .. file:sub(2):lower() end
		return fallback
	end

	local function Icon(tex, class, spec)
		local path = class and spec and SPEC_ICON[class .. ":" .. spec]
		if path then
			tex:SetTexture("Interface\\Icons\\" .. path)
			tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
			return
		end
		local coords = class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class:upper()]
		if coords then
			tex:SetTexture("Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES")
			tex:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
			return
		end
		tex:SetColorTexture(0, 0, 0, 0.4)
	end

	local function Cursor()
		if not GetCursorPosition then return nil end
		local x, y = GetCursorPosition()
		if type(x) ~= "number" then return nil end
		local s = UIParent:GetEffectiveScale() or 1
		return x / s, y / s
	end

	local function Under()
		if side and side:IsShown() and side:IsMouseOver() then
			for _, r in ipairs(sideRows) do
				if r:IsShown() and r.who and r:IsMouseOver() then return r end
			end
			return side
		end
		if not scroll or not scroll:IsMouseOver() then return nil end
		for i = 1, used do
			local c = cards[i]
			if c:IsShown() and c:IsMouseOver() then return c end
		end
		if benchArea:IsShown() and benchArea:IsMouseOver() then return benchArea end
	end

	local function Drop(from, to)
		if not from or not to or from == to or not from.who then return false end
		if to.bench then
			return from.id ~= nil and Store.TeamTake(from.id, from.at) or false
		end
		if not to.id then return false end
		if from.id then return Store.TeamSwap(from.id, from.at, to.id, to.at) end
		return Store.TeamPut(from.who, to.id, to.at)
	end

	local function Carry(c)
		if not c.who then return end
		held = c
		Icon(ghost.icon, c.class, c.spec)
		ghost.name:SetText(c.who)
		ghost.name:SetTextColor(ns.ClassColor(c.who))
		ghost:Show()
		Paint()
	end

	local function Release()
		if not ghost:IsShown() then return end
		local to = Under()
		ghost:Hide()
		local from = held
		held, target = nil, nil
		Paint()
		Drop(from, to)
	end

	-- A click picks a player up and the next puts them down; a right click lets go, or with nobody held
	-- opens the player's notes
	local function Clicked(c, button)
		if button == "RightButton" then
			if held then
				held = nil
				return Paint()
			end
			if c.who then PlayerNotes.Open(c, c.who) end
			return
		end
		if held then
			local from = held
			held = nil
			Paint()
			if from ~= c then Drop(from, c) end
			return
		end
		if c.who then
			held = c
			Paint()
		end
	end

	local function Tip(c)
		if not c.who then return end
		GameTooltip:SetOwner(c, "ANCHOR_RIGHT")
		GameTooltip:SetText(c.who, ns.ClassColor(c.who))
		local line = c.row and (c.row.r .. (c.spec and ("  " .. c.spec) or "")) or c.spec
		if line then GameTooltip:AddLine(line, C.sec[1], C.sec[2], C.sec[3]) end
		if c.side and not c.spec then GameTooltip:AddLine("No spec", C.muted[1], C.muted[2], C.muted[3]) end
		if c.row and c.row.o then GameTooltip:AddLine("Can also " .. ROLE_WORD[c.row.o], C.sec[1], C.sec[2], C.sec[3]) end
		if c.clash then
			local tone = c.sameRaid and C.bad or C.amber
			GameTooltip:AddLine("Also in " .. table.concat(c.clash, ", ") .. (c.sameRaid and (", both for " .. c.sameRaid .. ": one character has one lockout, so they can raid with only one of them.") or "."),
				tone[1], tone[2], tone[3], true)
		end
		if c.row and c.row.ld then GameTooltip:AddLine("Raid lead", C.accent[1], C.accent[2], C.accent[3]) end
		if c.outOf then GameTooltip:AddLine(c.outOf, C.amber[1], C.amber[2], C.amber[3], true) end
		local list = {}
		for name in pairs(friends[c.who] or {}) do list[#list + 1] = name end
		table.sort(list)
		if #list > 0 then
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine("Friends", C.good[1], C.good[2], C.good[3])
			for _, name in ipairs(list) do
				local at = placedAt[name]
				local r, g, b = ns.ClassColor(name)
				GameTooltip:AddDoubleLine(name, at or "Bench", r, g, b, C.sec[1], C.sec[2], C.sec[3])
			end
		end
		local fu, note = Store.FollowUp(c.who), Store.Note(c.who)
		if fu then
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine("Follow up", C.amber[1], C.amber[2], C.amber[3])
			GameTooltip:AddLine(fu.x, 1, 1, 1, true)
		end
		if note then
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine(UI.NOTE, C.muted[1], C.muted[2], C.muted[3])
			GameTooltip:AddLine(note, 1, 1, 1, true)
		end
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("Right-click: secret note or follow-up", C.muted[1], C.muted[2], C.muted[3])
		GameTooltip:Show()
	end

	-- Any number of tanks, healers and damage: the role belongs to the player, and an officer picks it here
	RoleMenu = function(owner, c)
		local id, at, row = c.id, c.at, c.row
		if not (MenuUtil and MenuUtil.CreateContextMenu) then
			-- Without menus a click goes round the roles
			local i = 1
			for k, role in ipairs(ROLES) do if role == row.r then i = k end end
			Store.SetRole(id, at, ROLES[i % #ROLES + 1])
			return
		end
		MenuUtil.CreateContextMenu(owner, function(_, root)
			if root.CreateTitle then root:CreateTitle(row.p) end
			for _, role in ipairs(ROLES) do
				root:CreateRadio(role, function() return row.r == role end, function() Store.SetRole(id, at, role) end)
			end
			if root.CreateDivider then root:CreateDivider() end
			if root.CreateTitle then root:CreateTitle("Can also") end
			root:CreateRadio("Nothing else", function() return row.o == nil end, function() Store.SetRole(id, at, nil, false) end)
			for _, role in ipairs(ROLES) do
				if role ~= row.r then root:CreateRadio(role, function() return row.o == role end, function() Store.SetRole(id, at, nil, role) end) end
			end
			if row.rm then
				if root.CreateDivider then root:CreateDivider() end
				root:CreateButton("Back to what the spec says", function() Store.SetRole(id, at, "spec") end)
			end
		end)
	end

	local function NewCard()
		local c = CreateFrame("Button", nil, content)
		c:SetSize(CARD_W, CARD_H)
		UI.Box(c, BASE, C.line)
		c.icon = c:CreateTexture(nil, "ARTWORK")
		c.icon:SetSize(CARD_H - 6, CARD_H - 6)
		c.icon:SetPoint("LEFT", 3, 0)
		c.name = UI.Text(c, "body")
		c.name:SetPoint("TOPLEFT", c.icon, "TOPRIGHT", 6, 1)
		c.name:SetPoint("RIGHT", -36, 0)
		c.name:SetWordWrap(false)
		-- The role icon is a button of its own: a click on it picks the role, a click elsewhere the player
		c.role = CreateFrame("Button", nil, c)
		c.role:SetSize(13, 13)
		c.role:SetPoint("BOTTOMLEFT", c.icon, "BOTTOMRIGHT", 5, 0)
		c.role.tex = c.role:CreateTexture(nil, "ARTWORK")
		c.role.tex:SetAllPoints()
		c.role:SetScript("OnClick", function(self)
			-- With a player picked up, a click here is a drop on the card
			if held then return Clicked(self.card, "LeftButton") end
			if self.card.who and self.card.id then RoleMenu(self, self.card) end
		end)
		c.role:RegisterForDrag("LeftButton")
		c.role:SetScript("OnDragStart", function(self) Carry(self.card) end)
		c.role:SetScript("OnDragStop", Release)
		c.role:SetScript("OnEnter", function(self)
			local row = self.card.row
			hover = self.card.who
			Paint()
			if not row or not row.p then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(row.r, 1, 1, 1)
			if row.o then GameTooltip:AddLine("Can also " .. ROLE_WORD[row.o], C.sec[1], C.sec[2], C.sec[3]) end
			GameTooltip:AddLine(row.rm and "Set by an officer." or "From the spec.", C.muted[1], C.muted[2], C.muted[3])
			GameTooltip:AddLine("Click to change the role, or what else they can do.", C.muted[1], C.muted[2], C.muted[3], true)
			GameTooltip:Show()
		end)
		c.role:SetScript("OnLeave", function()
			hover = nil
			Paint()
			GameTooltip:Hide()
		end)
		c.role.card = c
		c.off = c:CreateTexture(nil, "ARTWORK")
		c.off:SetSize(10, 10)
		c.off:SetPoint("LEFT", c.role, "RIGHT", 2, -1)
		c.off:SetAlpha(0.75)
		c.sub = UI.Text(c, "small", C.sec)
		c.sub:SetPoint("BOTTOMLEFT", c.icon, "BOTTOMRIGHT", 6, -1)
		c.sub:SetPoint("RIGHT", -36, 0)
		c.sub:SetWordWrap(false)
		c.num = UI.Text(c, "small", C.muted)
		c.num:SetPoint("TOPRIGHT", -5, -3)
		c.heart = c:CreateTexture(nil, "OVERLAY")
		c.heart:SetSize(12, 12)
		c.heart:SetPoint("BOTTOMRIGHT", -18, 3)
		c.heart:SetTexture("Interface\\FriendsFrame\\XX")
		c.hearts = UI.Text(c, "small", C.good)
		c.hearts:SetPoint("LEFT", c.heart, "RIGHT", 2, 0)
		c:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		c:RegisterForDrag("LeftButton")
		c:SetScript("OnDragStart", Carry)
		c:SetScript("OnDragStop", Release)
		c:SetScript("OnClick", Clicked)
		c:SetScript("OnEnter", function(self)
			hover = self.who
			Paint()
			Tip(self)
		end)
		c:SetScript("OnLeave", function()
			hover = nil
			Paint()
			GameTooltip:Hide()
		end)
		return c
	end

	local function Use()
		used = used + 1
		local c = cards[used]
		if not c then
			c = NewCard()
			cards[used] = c
		end
		c:ClearAllPoints()
		c:Show()
		c.id, c.at, c.row, c.who, c.bench, c.class, c.spec, c.clash, c.sameRaid = nil, nil, nil, nil, nil, nil, nil, nil, nil
		c:SetFrameLevel((content:GetFrameLevel() or 1) + 3)
		return c
	end

	local function Label(text, x, y, kind, color, align)
		usedLabels = usedLabels + 1
		local fs = labels[usedLabels]
		if not fs then
			fs = UI.Text(content, "small")
			labels[usedLabels] = fs
		end
		fs:SetFontObject(kind == "title" and "GameFontNormalLarge" or kind == "bold" and "GameFontNormal" or "GameFontHighlightSmall")
		fs:SetTextColor(color[1], color[2], color[3])
		fs:ClearAllPoints()
		fs:SetPoint(align == "CENTER" and "TOP" or align == "RIGHT" and "TOPRIGHT" or "TOPLEFT", content, "TOPLEFT", x, -y)
		fs:SetText(text)
		fs:Show()
		return fs
	end

	local function FillRow(c, row, team, at)
		c.id, c.at, c.row, c.who = team.id, at, row, row.p
		c.class = row.p and ClassOf(row.p, row.pc) or nil
		c.spec = Store.RowSpec(row)
		Icon(c.icon, row.p and c.class or nil, row.p and c.spec or nil)
		if row.p then
			c.name:SetText(row.p)
			c.name:SetTextColor(ns.ClassColor(row.p))
			RoleTexture(c.role.tex, row.r)
			c.role:Show()
			if row.o then RoleTexture(c.off, row.o) else c.off:Hide() end
			c.sub:ClearAllPoints()
			c.sub:SetPoint("BOTTOMLEFT", c.role, "BOTTOMRIGHT", row.o and 16 or 4, 1)
			c.sub:SetPoint("RIGHT", -36, 0)
			c.sub:SetText((c.spec or (row.r == "Off-tank" and "Off-tank" or "")) .. (row.ld and "  |cffffd100Raid lead|r" or ""))
		else
			-- An open row is just open: rows have no role or class of their own
			c.name:SetText("Open")
			c.name:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
			c.role:Hide()
			c.off:Hide()
			c.sub:SetText("")
		end
		-- The same character in two teams: they can raid with one of them only
		c.clash, c.sameRaid = row.p and clashes[row.p] and {} or nil, nil
		for _, other in ipairs(c.clash and clashes[row.p] or {}) do
			if other.name ~= team.name then
				table.insert(c.clash, other.name)
				-- Teams for the same raid share one lockout; "Raid" says no raid was set
				if other.raid == team.raid and team.raid ~= "Raid" then c.sameRaid = team.raid end
			end
		end
		if c.clash and #c.clash == 0 then c.clash = nil end
		c.num:SetText(c.clash and ((c.sameRaid and "|cffff6b5b!|r " or "|cffe6c35c!|r ") .. at) or tostring(at))
		local n = 0
		local mine = row.p and friends[row.p]
		if mine then
			local first = (math.ceil(at / 5) - 1) * 5 + 1
			for k = first, first + 4 do
				local other = team.rows[k]
				if k ~= at and other and other.p and mine[other.p] then n = n + 1 end
			end
		end
		c.heart:SetShown(n > 0)
		c.hearts:SetText(n > 0 and tostring(n) or "")
	end

	Paint = function()
		if not win then return end
		local lit = held and held.who or hover
		local set = lit and friends[lit] or {}
		for i = 1, used do
			local c = cards[i]
			local color, edge = c.who and BASE or EMPTY, C.line
			if c.who and set[c.who] then color = FRIEND end
			if c.clash then edge = c.sameRaid and C.bad or C.amber end
			if c == held then color, edge = HELD, C.accent end
			if c == target and c ~= held then edge = C.accent end
			c.bg:SetColorTexture(color[1], color[2], color[3], color[4])
			UI.SetBorder(c, edge)
		end
		UI.SetBorder(benchArea, target == benchArea and C.accent or { C.line[1], C.line[2], C.line[3], 0.45 })
		for _, r in ipairs(sideRows) do
			local color = { 1, 1, 1, 0 }
			if r.who and set[r.who] then color = FRIEND end
			if r == held then color = HELD elseif r == target then color = { 1, 0.82, 0, 0.12 } end
			r.bg:SetColorTexture(color[1], color[2], color[3], color[4])
		end
		if side then UI.SetBorder(side, (target == side or (target and target.side)) and C.accent or C.line) end
	end

	local function FillSide()
		if not side then return end
		local text = (search:GetText() or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
		sideNames = {}
		-- The bench is the raiders without a row. A search finds any guild member by name, rank or the
		-- spec saved for them. Order stays rank, then name: the headers are not sort buttons.
		local benched = 0
		for name, m in pairs(ns.roster) do
			local raider = ns.IsRaider(name)
			if not placedAt[name] then
				if raider then benched = benched + 1 end
				local specFind = Share.SpecOf and Share.SpecOf(name) or nil
				specFind = specFind and specFind:lower() or ""
				if text == "" and raider or text ~= "" and (name:lower():find(text, 1, true) or (m.rank or ""):lower():find(text, 1, true) or specFind:find(text, 1, true)) then
					sideNames[#sideNames + 1] = name
				end
			end
		end
		table.sort(sideNames, function(a, b)
			local ma, mb = ns.roster[a], ns.roster[b]
			if (ma.rankIndex or 99) ~= (mb.rankIndex or 99) then return (ma.rankIndex or 99) < (mb.rankIndex or 99) end
			return a < b
		end)
		sideOffset = math.max(0, math.min(sideOffset, #sideNames - #sideRows))
		sideCount:SetText(("%d on the bench"):format(benched))
		for i, r in ipairs(sideRows) do
			local name = sideNames[sideOffset + i]
			r.who = name
			r:SetShown(name ~= nil)
			if name then
				local m = ns.roster[name]
				r.class = ClassOf(name)
				-- The spec officers saved, the same one Officers, Members shows. Read from here only.
				r.spec = Share.SpecOf and Share.SpecOf(name) or nil
				r.specName:SetText(r.spec or "-")
				local specTone = r.spec and C.sec or C.muted
				r.specName:SetTextColor(specTone[1], specTone[2], specTone[3])
				r.name:SetText(name)
				r.name:SetTextColor(ns.ClassColor(name))
				r.name:SetAlpha(m.online and 1 or 0.55)
				r.rank:SetText(m.rank or "")
				-- Nights they said yes to and sat out, so the bench is shared fairly
				local out, yes = Share.SatOut(name)
				r.out:SetText(yes > 0 and tostring(out) or "")
				local tone = out >= 3 and C.bad or out >= 1 and C.amber or C.muted
				r.out:SetTextColor(tone[1], tone[2], tone[3])
				r.outOf = yes > 0 and ("Sat out %d of the %d raid nights they said yes to."):format(out, yes) or nil
			end
		end
		Paint()
	end

	-- A buff's icon: lit when someone brings it, grey when nobody in the team does
	local function BuffIcon(x, y, size, entry, names, level)
		usedBuffs = usedBuffs + 1
		local b = buffIcons[usedBuffs]
		if not b then
			b = CreateFrame("Button", nil, content)
			b.tex = b:CreateTexture(nil, "ARTWORK")
			b.tex:SetAllPoints()
			b.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
			b:SetScript("OnEnter", function(self)
				local e = self.entry
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:SetText(e.name, 1, 1, 1)
				GameTooltip:AddLine(e.kind == "party" and "For the group of five it is in" or e.kind == "debuff" and "On the boss" or "For the whole raid", C.muted[1], C.muted[2], C.muted[3])
				if self.names then
					GameTooltip:AddLine("From " .. table.concat(self.names, ", "), C.good[1], C.good[2], C.good[3], true)
				else
					GameTooltip:AddLine("Nobody in the team brings it. " .. ns.Comp.Providers(e) .. " can.", C.amber[1], C.amber[2], C.amber[3], true)
				end
				GameTooltip:Show()
			end)
			b:SetScript("OnLeave", GameTooltip_Hide)
			buffIcons[usedBuffs] = b
		end
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", content, "TOPLEFT", x, -y)
		b:SetSize(size, size)
		b:SetFrameLevel(level + 2)
		b.tex:SetTexture("Interface\\Icons\\" .. entry.icon)
		if b.tex.SetDesaturated then b.tex:SetDesaturated(names == nil) end
		b:SetAlpha(names and 1 or 0.4)
		b.entry, b.names = entry, names
		b:Show()
	end

	local function TeamById(id)
		for _, t in ipairs(Store.Teams()) do
			if t.id == id then return t end
		end
	end

	local function InviteTeam(id)
		local team = TeamById(id)
		if not team then return end
		local n, off = ns.Comp.Invite(team.rows)
		if not n then return ns.Print(off) end
		ns.Print((n == 0 and ("Everyone online in %s is in your group already."):format(team.name) or ("Invited %d from %s."):format(n, team.name))
			.. (off > 0 and (" %d %s offline."):format(off, off == 1 and "is" or "are") or ""))
	end

	local function SortTeam(id)
		local team = TeamById(id)
		if not team then return end
		local rows, label = team.rows, team.name
		-- Half of the forty, in a raid bigger than the team: both halves, the second in groups 5 to 8
		local picks = Store.FortyPicks()
		if (picks[1] == id or picks[2] == id) and (GetNumGroupMembers and GetNumGroupMembers() or 0) > #team.rows then
			local forty = Store.Team(Store.FORTY)
			if forty and forty.id == Store.FORTY then rows, label = forty.rows, Store.FortyName() end
		end
		local ok, why = ns.Comp.Sort(rows, function(done, msg)
			ns.Print(done and ("The raid is sorted into %s's groups."):format(label) or (label .. ": " .. (msg or "not everyone could be moved.")))
		end)
		if not ok then ns.Print(why) end
	end

	-- Saved setups, the team on earlier days, and an even split
	local function SetupsMenu(owner, id)
		local team = TeamById(id)
		if not team then return end
		local function Save()
			UI.WriteNote("Save " .. team.name .. " as a setup", team.name .. " " .. date("%d %b"),
				"A name for this setup. Setups are kept on this computer; load one to put its players back in their places.", function(text)
				if Store.SaveLayout(id, text) then ns.Print(("Saved %s as the setup %s."):format(team.name, Store.Layouts()[1].name)) end
			end)
		end
		local function Load(text, fn)
			UI.Confirm(("Load %s?"):format(text), ("%s takes its places and players. Anyone in it who is in another team leaves that team."):format(team.name), "Load", fn)
		end
		if not (MenuUtil and MenuUtil.CreateContextMenu) then return Save() end
		MenuUtil.CreateContextMenu(owner, function(_, root)
			if root.CreateTitle then root:CreateTitle(team.name) end
			root:CreateButton("Save as a setup ...", Save)
			local saved = Store.Layouts()
			if #saved > 0 then
				if root.CreateDivider then root:CreateDivider() end
				if root.CreateTitle then root:CreateTitle("Load a saved setup") end
				for _, l in ipairs(saved) do
					root:CreateButton(("%s  |cff948a78%d places|r"):format(l.name, l.size), function()
						Load(l.name, function() Store.LoadLayout(id, l.name) end)
					end)
				end
				local del = root:CreateButton("Delete a setup")
				if type(del) == "table" and del.CreateButton then
					for _, l in ipairs(saved) do del:CreateButton(l.name, function() Store.DeleteLayout(l.name) end) end
				end
			end
			local history = Store.History(id)
			if #history > 0 then
				if root.CreateDivider then root:CreateDivider() end
				if root.CreateTitle then root:CreateTitle("Earlier days") end
				for i, h in ipairs(history) do
					if i > 7 then break end
					local when = date("%a %d %b", h.t)
					root:CreateButton("As it was " .. when, function()
						Load(team.name .. " as it was " .. when, function() Store.LoadHistory(id, h.at) end)
					end)
				end
			end
			if root.CreateDivider then root:CreateDivider() end
			root:CreateButton("Split evenly into two teams ...", function()
				UI.Confirm(("Split %s in two?"):format(team.name),
					"Half its players go to a new team of the same size, so each team has its share of tanks, healers, melee, ranged and of each class.", "Split", function()
					local ok, why = Store.SplitTeam(id)
					if not ok and why then ns.Print(why) end
				end)
			end)
		end)
	end

	-- Invite, Sort groups and Setups on each team's heading
	local function Tools(i)
		local t = teamTools[i]
		if t then return t end
		t = {
			invite = UI.Button(content, "Invite", 64, 20),
			sort = UI.Button(content, "Sort groups", 92, 20),
			setups = UI.Button(content, "Setups", 70, 20),
		}
		t.invite:SetScript("OnClick", function(self) InviteTeam(self.teamId) end)
		t.sort:SetScript("OnClick", function(self) SortTeam(self.teamId) end)
		t.setups:SetScript("OnClick", function(self) SetupsMenu(self, self.teamId) end)
		UI.Tip(t.invite, "Invite the team", "Invites its players who are online. A party becomes a raid when it needs to.")
		UI.Tip(t.sort, "Sort the raid into groups", "Moves everyone in your raid into the group of five their place is in. Needs raid lead or assist, out of combat.")
		UI.Tip(t.setups, "Setups", "Save this team as a setup, load one, go back to an earlier day, or split it evenly into two teams.")
		teamTools[i] = t
		return t
	end

	Build = function()
		if not win or not win:IsShown() then return end
		used, usedLabels, usedBuffs = 0, 0, 0
		friends = Share.FriendMap and Share.FriendMap() or {}
		placedAt, clashes = {}, {}
		local teams = Store.Teams()
		for _, team in ipairs(teams) do
			for i, row in ipairs(team.rows) do
				if row.p and not placedAt[row.p] then placedAt[row.p] = ("%s, row %d"):format(team.name, i) end
				if row.p then
					clashes[row.p] = clashes[row.p] or {}
					table.insert(clashes[row.p], { name = team.name, raid = team.raid })
				end
			end
		end
		for name, list in pairs(clashes) do if #list < 2 then clashes[name] = nil end end
		local y, level = 0, (content:GetFrameLevel() or 1) + 1
		usedBoxes = 0
		local function TeamBox(top, height)
			usedBoxes = usedBoxes + 1
			local box = boxes[usedBoxes]
			if not box then
				box = CreateFrame("Frame", nil, content)
				UI.Box(box, { 1, 1, 1, 0.025 }, { C.line[1], C.line[2], C.line[3], 0.45 })
				boxes[usedBoxes] = box
			end
			box:ClearAllPoints()
			box:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -top)
			box:SetSize(INNER_W, height)
			box:SetFrameLevel(level)
			box:Show()
			return box
		end
		local Comp = ns.Comp
		for ti, team in ipairs(teams) do
			local filled = 0
			for _, row in ipairs(team.rows) do if row.p then filled = filled + 1 end end
			local top0 = y
			y = y + PAD_IN
			local name = Label(team.name, PAD_IN, y + 3, "title", C.accent)
			local wide = name:GetStringWidth()
			-- As many tanks, healers and damage as the officers like: counted, never capped
			local n = Comp.Count(team.rows)
			Label(("%s %d   %s %d   %s %d"):format(TANK_ICON, n.tank, HEAL_ICON, n.heal, DPS_ICON, n.dps)
				.. (n.melee + n.ranged > 0 and ("    |cff948a78%d melee, %d ranged|r"):format(n.melee, n.ranged) or ""),
				PAD_IN + (type(wide) == "number" and wide or 80) + 18, y + 4, "bold", C.sec)
			Label(("%d / %d"):format(filled, #team.rows), INNER_W - PAD_IN, y + 6, "body", C.muted, "RIGHT")
			local tools = Tools(ti)
			for _, key in ipairs({ "invite", "sort", "setups" }) do
				tools[key].teamId = team.id
				tools[key]:ClearAllPoints()
				tools[key]:SetFrameLevel(level + 2)
				tools[key]:Show()
			end
			tools.setups:SetPoint("TOPRIGHT", content, "TOPLEFT", INNER_W - PAD_IN - 46, -(y + 1))
			tools.sort:SetPoint("RIGHT", tools.setups, "LEFT", -6, 0)
			tools.invite:SetPoint("RIGHT", tools.sort, "LEFT", -6, 0)
			tools.invite:SetOn(filled > 0)
			tools.sort:SetOn(filled > 0)
			y = y + 30
			-- What the whole raid gets, and what the boss gets, from who is in the team
			if #Comp.BUFFS > 0 then
				local have, x = Comp.Buffs(team.rows, 1, #team.rows, "raid"), PAD_IN
				Label("Raid buffs", x, y + 3, "small", C.muted)
				x = x + 62
				for _, kind in ipairs({ "raid", "debuff" }) do
					if kind == "debuff" then
						x = x + 24
						Label("On the boss", x, y + 3, "small", C.muted)
						x = x + 66
					end
					for _, entry in ipairs(Comp.BUFFS) do
						if entry.kind == kind and x < INNER_W - PAD_IN - 18 then
							BuffIcon(x, y, 18, entry, have[entry.key], level)
							x = x + 21
						end
					end
				end
				y = y + 28
			end
			local groups = math.ceil(#team.rows / 5)
			-- Room for the party buff line only when some group has a party buff
			local partyAny = next(Comp.Buffs(team.rows, 1, #team.rows, "party")) ~= nil
			local groupH = partyAny and GROUP_H or GROUP_H - BUFF_LINE
			for gi = 1, groups do
				local x = PAD_IN + ((gi - 1) % COLS) * (CARD_W + GAP)
				local top = y + math.floor((gi - 1) / COLS) * groupH
				Label(("Group %d    "):format(gi) .. Roles(team.rows, (gi - 1) * 5 + 1, gi * 5), x + CARD_W / 2, top, "bold", C.sec, "CENTER")
				for k = 1, 5 do
					local at = (gi - 1) * 5 + k
					local row = team.rows[at]
					if row then
						local c = Use()
						c:SetPoint("TOPLEFT", content, "TOPLEFT", x, -(top + 22 + (k - 1) * STEP))
						FillRow(c, row, team, at)
					end
				end
				-- The buffs only this group of five gets, such as totems and auras
				local party, px = Comp.Buffs(team.rows, (gi - 1) * 5 + 1, gi * 5, "party"), x + 2
				for _, entry in ipairs(Comp.BUFFS) do
					if entry.kind == "party" and party[entry.key] and px < x + CARD_W - 14 then
						BuffIcon(px, top + 24 + 5 * STEP, 14, entry, party[entry.key], level)
						px = px + 17
					end
				end
			end
			y = y + math.ceil(groups / COLS) * groupH + PAD_IN - 16
			TeamBox(top0, y - top0)
			y = y + 20
		end
		for i = usedBoxes + 1, #boxes do boxes[i]:Hide() end

		-- The bench is the column beside the window; the frame stays only as a drop target, hidden
		benchArea:Hide()
		local anyone = false
		for _, team in ipairs(teams) do
			for _, row in ipairs(team.rows) do anyone = anyone or row.p ~= nil end
		end
		benchAll:SetOn(anyone)
		for i = used + 1, #cards do cards[i]:Hide() end
		for i = usedLabels + 1, #labels do labels[i]:Hide() end
		for i = usedBuffs + 1, #buffIcons do buffIcons[i]:Hide() end
		for i = #teams + 1, #teamTools do
			for _, b in pairs(teamTools[i]) do b:Hide() end
		end
		content:SetHeight(y)
		if held and not held:IsShown() then held = nil end
		FillSide()
	end

	local function Make()
		win = CreateFrame("Frame", "LeatherGearSolidTeamEditor", UIParent)
		local tall = UIParent:GetHeight()
		win:SetSize(INNER_W + 52, math.min(780, math.max(440, (type(tall) == "number" and tall or 800) - 60)))
		win:SetPoint("CENTER", -SIDE_W / 2, 0)
		win:SetFrameStrata("DIALOG")
		win:SetToplevel(true)
		win:EnableMouse(true)
		win:SetMovable(true)
		win:SetClampedToScreen(true)
		win:RegisterForDrag("LeftButton")
		win:SetScript("OnDragStart", win.StartMoving)
		win:SetScript("OnDragStop", win.StopMovingOrSizing)
		UI.Box(win, { C.bg[1], C.bg[2], C.bg[3], 0.98 }, C.line)
		tinsert(UISpecialFrames, "LeatherGearSolidTeamEditor")
		local title = UI.Text(win, "title", C.accent)
		title:SetPoint("TOPLEFT", 26, -18)
		title:SetText("Edit raid teams")
		local hint = UI.Text(win, "small", C.muted)
		hint:SetPoint("LEFT", title, "RIGHT", 16, -1)
		hint:SetText("Drag a player to a row, or click the player and then the row. On another player the two swap.")
		local close = UI.Close(win, function() win:Hide() end)
		close:SetPoint("TOPRIGHT", -4, -4)

		scroll = CreateFrame("ScrollFrame", nil, win)
		scroll:SetPoint("TOPLEFT", 26, -56)
		scroll:SetPoint("BOTTOMRIGHT", -26, 18)
		content = CreateFrame("Frame", nil, scroll)
		content:SetSize(INNER_W, 10)
		scroll:SetScrollChild(content)
		scroll:EnableMouseWheel(true)
		scroll:SetScript("OnMouseWheel", function(self, delta)
			local most = math.max(0, (content:GetHeight() or 0) - (self:GetHeight() or 0))
			local now = self:GetVerticalScroll() or 0
			self:SetVerticalScroll(math.min(most, math.max(0, now - delta * 66)))
		end)

		-- Dropped on the bench, the player leaves the teams; the row stays, empty
		benchArea = CreateFrame("Button", nil, content)
		benchArea.bench = true
		UI.Box(benchArea, { 1, 1, 1, 0.025 }, { C.line[1], C.line[2], C.line[3], 0.45 })
		benchArea:SetScript("OnClick", function(self)
			if not held then return end
			local from = held
			held = nil
			Paint()
			Drop(from, self)
		end)
		side = CreateFrame("Frame", nil, win)
		side:SetPoint("TOPLEFT", win, "TOPRIGHT", -1, 0)
		side:SetPoint("BOTTOMLEFT", win, "BOTTOMRIGHT", -1, 0)
		side:SetWidth(SIDE_W)
		side:EnableMouse(true)
		side.bench = true
		UI.Box(side, { C.bg[1], C.bg[2], C.bg[3], 0.98 }, C.line)
		local sideTitle = UI.Text(side, "bold", C.accent)
		sideTitle:SetPoint("TOPLEFT", 14, -16)
		sideTitle:SetText("Bench")
		sideCount = UI.Text(side, "small", C.muted)
		sideCount:SetPoint("LEFT", sideTitle, "RIGHT", 10, -1)
		close:ClearAllPoints()
		close:SetPoint("TOPRIGHT", side, "TOPRIGHT", -4, -4)
		-- Clears every team at once, so the teams can be placed again from the start
		benchAll = UI.Button(side, "Move everyone to the bench", SIDE_W - 28, 22)
		benchAll:SetPoint("TOPLEFT", 14, -40)
		benchAll:SetScript("OnClick", function()
			held = nil
			UI.Confirm("Move everyone to the bench?", "Every player in every team goes to the bench. The teams and their rows stay, open, so you can place everyone again.", "Move everyone", function()
				Store.BenchAll()
			end)
		end)
		UI.Tip(benchAll, "Move everyone to the bench", "Takes every player off every team, so you can start placing them again.")
		ns.benchAll = benchAll
		search = UI.Edit(side, SIDE_W - 33, 22, "Search name, rank or spec", "search")
		search:SetPoint("TOPLEFT", 19, -70)
		search:HookScript("OnTextChanged", function()
			sideOffset = 0
			if win:IsShown() then FillSide() end
		end)
		ns.benchSearch = search
		nameHead = UI.Label(side, "Name")
		nameHead:SetPoint("TOPLEFT", 12 + NAME_X, -102)
		specHead = CreateFrame("Frame", nil, side)
		specHead:SetSize(SPEC_W, 14)
		specHead:SetPoint("TOPLEFT", 12 + SPEC_X, -102)
		local specLabel = UI.Label(specHead, "Spec")
		specLabel:SetPoint("TOPLEFT", 0, 0)
		specHead:EnableMouse(true)
		UI.Tip(specHead, "Spec", "The spec saved for them on Officers, Members. Showing it does not change their role.")
		rankHead = UI.Label(side, "Rank")
		rankHead:SetPoint("TOPLEFT", 12 + RANK_X, -102)
		outHead = CreateFrame("Frame", nil, side)
		outHead:SetSize(48, 14)
		outHead:SetPoint("TOPRIGHT", side, "TOPRIGHT", -14, -100)
		local outLabel = UI.Label(outHead, "Sat out")
		outLabel:SetPoint("RIGHT", 0, 0)
		outHead:EnableMouse(true)
		UI.Tip(outHead, "Sat out", "Raid nights they said yes to and were not in, where attendance was taken. Bench the ones with fewer first.")
		local winTall = win:GetHeight()
		local fit = math.max(8, math.floor(((type(winTall) == "number" and winTall or 600) - 130) / SIDE_ROW))
		for i = 1, fit do
			local r = CreateFrame("Button", nil, side)
			r:SetSize(SIDE_W - 24, SIDE_ROW)
			r:SetPoint("TOPLEFT", 12, -118 - (i - 1) * SIDE_ROW)
			r.bg = UI.Fill(r, { 1, 1, 1, 0 })
			r.name = UI.Text(r, "body")
			r.name:SetPoint("LEFT", NAME_X, 0)
			r.name:SetWidth(NAME_W)
			r.name:SetWordWrap(false)
			-- Wide enough for the longest spec this addon spells, such as Beast Mastery
			r.specName = UI.Text(r, "small", C.sec)
			r.specName:SetPoint("LEFT", SPEC_X, 0)
			r.specName:SetWidth(SPEC_W)
			r.specName:SetWordWrap(false)
			r.specName:SetJustifyH("LEFT")
			r.rank = UI.Text(r, "small", C.sec)
			r.rank:SetPoint("LEFT", RANK_X, 0)
			r.rank:SetPoint("RIGHT", RANK_RIGHT, 0)
			r.rank:SetWordWrap(false)
			r.out = UI.Text(r, "small", C.muted)
			r.out:SetPoint("RIGHT", -2, 0)
			r.out:SetJustifyH("RIGHT")
			r.bench, r.side = true, true
			r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
			r:RegisterForDrag("LeftButton")
			r:SetScript("OnDragStart", Carry)
			r:SetScript("OnDragStop", Release)
			r:SetScript("OnClick", Clicked)
			r:SetScript("OnEnter", function(self)
				hover = self.who
				Paint()
				Tip(self)
			end)
			r:SetScript("OnLeave", function()
				hover = nil
				Paint()
				GameTooltip:Hide()
			end)
			sideRows[i] = r
		end
		side:EnableMouseWheel(true)
		side:SetScript("OnMouseWheel", function(_, delta)
			sideOffset = math.max(0, sideOffset - delta * 3)
			FillSide()
		end)
		-- A click on the list with a player picked takes them off the teams
		side:SetScript("OnMouseUp", function(self)
			if not held or held.side then return end
			local from = held
			held = nil
			Paint()
			Drop(from, self)
		end)

		ghost = CreateFrame("Frame", nil, UIParent)
		ghost:SetSize(CARD_W, CARD_H)
		ghost:SetFrameStrata("TOOLTIP")
		UI.Box(ghost, { C.raised[1], C.raised[2], C.raised[3], 0.95 }, C.accent)
		ghost.icon = ghost:CreateTexture(nil, "ARTWORK")
		ghost.icon:SetSize(CARD_H - 6, CARD_H - 6)
		ghost.icon:SetPoint("LEFT", 3, 0)
		ghost.name = UI.Text(ghost, "body")
		ghost.name:SetPoint("LEFT", ghost.icon, "RIGHT", 6, 0)
		ghost:Hide()
		ghost:SetScript("OnUpdate", function(self)
			local x, cy = Cursor()
			if x then
				self:ClearAllPoints()
				self:SetPoint("LEFT", UIParent, "BOTTOMLEFT", x + 14, cy)
			end
			local t = Under()
			if t ~= target then
				target = t
				Paint()
			end
		end)
		win:SetScript("OnHide", function()
			held, target, hover = nil, nil, nil
			ghost:Hide()
		end)
		local function Again() if win:IsShown() then Build() end end
		ns.Listen("RAID", Again)
		ns.Listen("ROSTER", Again)
		ns.Listen("PROFILES", Again)
		ns.Listen("NOTES", Again)
	end

	ns.TeamEditor = {
		Open = function()
			if not ns.IsOfficer(ns.Me()) then return end
			if not win then Make() end
			win:Show()
			win:Raise()
			Build()
		end,
		Frame = function() return win end,
		Cards = function()
			local out = {}
			for i = 1, used do out[i] = cards[i] end
			return out
		end,
		Drop = Drop,
		Click = Clicked,
		Side = function() return sideRows, sideNames end,
		Columns = function() return nameHead, specHead, rankHead, outHead end,
		Buffs = function() return buffIcons, usedBuffs end,
		Tools = function() return teamTools end,
	}
end

-- Raid team setup
-- Click a place, then the guild member to put in it.

do
	local slots, members, card, teamEdit, count, search, mainChip, removeTeam, pick, addPlace, clearTeam, changes
	local roleButtons, classChips, teamChips, addChips = {}, {}, {}, {}
	local picked, loaded
	-- What the panel still shows for an empty row
	local OPEN_SHOWS = { Team = true, Row = true }
	-- Marks a friend who named this player too
	local MUTUAL = " |TInterface\\RaidFrame\\ReadyCheck-Ready:12:12|t"
	local function Painted(names)
		local out = {}
		for i, name in ipairs(names) do
			local r, g, b = ns.ClassColor(name)
			out[i] = ("|cff%02x%02x%02x%s|r"):format(math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5), name)
		end
		return table.concat(out, ", ")
	end
	local TOP = 28
	local SLOT_W = 362
	local RIGHT_W = W - SLOT_W - PAD

	local function Row()
		local team = Store.Team()
		return team and picked and team.rows[picked]
	end

	-- A search box on top of the friends picker. Typing builds the menu again with the matches only, so the
	-- box is our own and only lent to the menu's frame: the menu's pooled frames are cleared between uses.
	local MATCHES = 20
	-- Returns the search and whose friends they are: a rebuild while typing keeps both, so a list row
	-- that scrolled to another member under the open menu does not change whose they are
	local function FriendsSearch(root, owner, who)
		local s = owner.friendSearch or { text = "" }
		owner.friendSearch = s
		-- A fresh menu starts with an empty box
		if not s.keep then s.text, s.who, s.cursor = "", who, nil end
		s.keep = nil
		if not root.CreateFrame then return s.text, s.who end
		if not s.edit then
			local ok, edit = pcall(CreateFrame, "EditBox", nil, owner, "SearchBoxTemplate")
			if not ok or not edit then return s.text, s.who end
			edit:Hide()
			if type(edit.Instructions) == "table" then edit.Instructions:SetText("Search names") end
			-- Typed, or emptied by the box's own X: any change of the text searches again
			edit:SetScript("OnTextChanged", function(self)
				if SearchBoxTemplate_OnTextChanged then SearchBoxTemplate_OnTextChanged(self) end
				local text = self:GetText()
				if text == s.text then return end
				s.text = text
				if s.pending then return end
				s.pending = true
				-- Not from inside the box's own script: the rebuild takes the box out of the menu
				C_Timer.After(0, function()
					s.pending = nil
					if not (owner.IsMenuOpen and owner:IsMenuOpen()) then return end
					-- The keys go back to the box only if it had them: after the X, or Enter, they stay with the game
					local focus = edit:HasFocus()
					s.keep, s.refocus, s.cursor = true, focus, tonumber((edit:GetCursorPosition()))
					owner:GenerateMenu()
					s.refocus = nil
					if focus and edit:IsVisible() and not edit:HasFocus() then
						edit:SetFocus()
						edit:SetCursorPosition(math.min(s.cursor or #s.text, #s.text))
					end
				end)
			end)
			s.edit = edit
		end
		local edit = s.edit
		local place = root:CreateFrame()
		place:AddInitializer(function(frame)
			edit:SetParent(frame)
			edit:ClearAllPoints()
			edit:SetPoint("LEFT", 6, 0)
			edit:SetPoint("RIGHT", -2, 0)
			edit:SetHeight(20)
			edit:SetFrameLevel((frame:GetFrameLevel() or 0) + 2)
			edit:SetText(s.text)
			edit:Show()
			-- Only in a rebuild after typing; a tick redraws the menu without taking the keys
			if s.refocus then
				edit:SetFocus()
				edit:SetCursorPosition(math.min(s.cursor or #s.text, #s.text))
			end
			return 160, 26
		end)
		place:AddResetter(function()
			edit:Hide()
			edit:ClearAllPoints()
			edit:SetParent(owner)
		end)
		return s.text, s.who
	end

	-- The friends picker, here and on the Members page: a box per member, grouped by class, the friends
	-- already picked on top. Ticking saves at once and leaves the menu open. With owner (the dropdown) it
	-- has a search box, and a search lists the matching members instead.
	local function FriendsMenu(root, who, owner)
		local query = ""
		if owner then query, who = FriendsSearch(root, owner, who) end
		local function Is(name) return function() for _, have in ipairs(Share.Friends(who)) do if have == name then return true end end return false end end
		local function Flip(name)
			return function()
				Share.ToggleFriend(who, name)
				UI.Refresh()
				return MenuResponse and MenuResponse.Refresh or nil
			end
		end
		local function Box(menu, name) menu:CreateCheckbox(Painted({ name }), Is(name), Flip(name)) end
		query = query:gsub("^%s+", ""):gsub("%s+$", ""):lower()
		if query ~= "" then
			local found = {}
			for name in pairs(ns.roster) do
				if name ~= who and name:lower():find(query, 1, true) then found[#found + 1] = name end
			end
			table.sort(found)
			if #found == 0 and root.CreateTitle then root:CreateTitle("No one by that name") end
			for i = 1, math.min(#found, MATCHES) do Box(root, found[i]) end
			if #found > MATCHES and root.CreateTitle then
				root:CreateTitle(("%d more, type more of the name"):format(#found - MATCHES))
			end
			return
		end
		-- In the order of when the menu opened, so boxes do not jump while ticking
		local picked = {}
		for i, name in ipairs(Share.Friends(who)) do picked[i] = name end
		table.sort(picked)
		if #picked > 0 then
			if root.CreateTitle then root:CreateTitle("Friends now") end
			for _, name in ipairs(picked) do Box(root, name) end
			if root.CreateDivider then root:CreateDivider() end
		end
		local byClass = {}
		for name in pairs(ns.roster) do
			if name ~= who then
				local class = Store.ClassOf(name) or "Other"
				byClass[class] = byClass[class] or {}
				table.insert(byClass[class], name)
			end
		end
		local classes = {}
		for _, class in ipairs(ns.CLASSES) do classes[#classes + 1] = class end
		classes[#classes + 1] = "Other"
		for _, class in ipairs(classes) do
			local names = byClass[class]
			if names then
				table.sort(names)
				local sub = root:CreateButton(("%s (%d)"):format(class, #names))
				if sub.SetScrollMode then sub:SetScrollMode(400) end
				for _, name in ipairs(names) do Box(sub, name) end
			end
		end
	end
	ns.FriendsMenu = FriendsMenu

	local function Refresh()
		local g, rows, signed = ns.G(), {}, 0
		local teams, main, stamp = Store.Teams()
		local raid = g and Store.Team()
		local placed = {}
		if pick then
			pcall(pick.GenerateMenu, pick)
			pick:Relabel()
		end
		for i, chip in ipairs(teamChips) do
			local team = teams[i]
			chip:SetShown(not pick and team ~= nil)
			if team then
				chip.id = team.id
				chip.text:SetText(team.name)
				UI.Lit(chip, raid ~= nil and team.id == raid.id)
			end
		end
		-- A forty is two teams: per-team settings are set on each team
		local forty = raid ~= nil and raid.id == Store.FORTY
		for _, chip in ipairs(addChips) do chip:SetShown(not pick and #teams < Store.MAX_TEAMS) end
		removeTeam:SetShown(not forty)
		teamEdit:SetShown(not forty)
		mainChip:SetShown(raid ~= nil and not forty)
		UI.Lit(mainChip, raid ~= nil and raid.id == main)
		removeTeam:SetOn(#teams > 1)
		local places, head = raid and raid.rows or {}, nil
		for i, row in ipairs(places) do
			if #places > 10 and i % 10 == 1 then
				local half = raid.halves and raid.halves[math.ceil(i / 20)]
				head = { heading = ("10 man %d"):format(math.ceil(i / 10)) .. (half and ("  |cff948a78" .. half.name .. "|r") or ""), group = math.ceil(i / 10), filled = 0, size = math.min(10, #places - i + 1) }
				rows[#rows + 1] = head
			end
			if row.p then
				signed = signed + 1
				placed[row.p] = i
				if head then head.filled = head.filled + 1 end
			end
			rows[#rows + 1] = {
				n = i, group = math.ceil(i / 10), role = row.p and row.r or "", name = row.p, player = row.p or "Open",
				spec = row.p and (row.ld and "Raid lead" or Store.RowSpec(row)) or "",
			}
		end
		for _, d in ipairs(rows) do
			if d.heading then d.headingNote = ("%d / %d"):format(d.filled, d.size) end
		end
		if picked and picked > #places then picked = #places > 0 and #places or nil end
		if not picked and #places > 0 then picked = 1 end
		slots:SetData(rows)
		count:SetText(signed .. " of " .. #places .. " filled")
		-- The last team change this addon saw arrive, and who made it; the rest in the tooltip
		local log = Store.TeamLog()
		changes.text:SetText(log[1] and ("%s %s, %s"):format(log[1].by or "An officer", log[1].w, date("%a %H:%M", log[1].t or 0)) or "")
		changes:SetShown(log[1] ~= nil)
		-- Forty places is the most: a forty is its two teams
		addPlace:SetOn(raid ~= nil and not forty and #places < 40)
		clearTeam:SetShown(raid ~= nil)
		if raid then
			clearTeam.text:SetText(("Clear %s table"):format(raid.name or "team"))
			local wide = clearTeam.text:GetStringWidth()
			clearTeam:SetWidth(math.max(130, (type(wide) == "number" and wide or 0) + 32))
			clearTeam:SetOn(signed > 0)
		end

		local row = Row()
		card.title:SetText(row and ("Row " .. picked) or "No row selected")
		card.who:SetText(row and (row.p or "Open") or "")
		if row and row.p then card.who:SetTextColor(ns.ClassColor(row.p)) else card.who:SetTextColor(C.muted[1], C.muted[2], C.muted[3]) end
		card.tag:SetText(row and row.ld == true and "Raid lead" or "")
		card.body:SetShown(row ~= nil)
		card.empty:SetShown(row == nil)
		if row then
			if card.specPick then
				card.specPick:SetShown(not card.typing)
				card.spec:SetShown(card.typing == true)
			end
			for _, dropdown in pairs({ role = card.role, classes = card.classes, spec = card.specPick }) do
				pcall(dropdown.GenerateMenu, dropdown)
				dropdown:Relabel()
			end
			for _, b in ipairs(roleButtons) do UI.Lit(b, row.r == b.role, ns.ROLE_COLOR[b.role]) end
			for _, b in ipairs(classChips) do
				local on = false
				for _, class in ipairs(row.c) do on = on or class == b.class end
				UI.Lit(b, on, { UI.ClassRGB(b.class) })
			end
			-- An unsaved note is saved on the player it was begun on before the card shows another
			if card.note.who and card.note.who ~= row.p and card.note:HasFocus() then card.note:ClearFocus() end
			card.noteBox:SetShown(row.p ~= nil)
			card.noteCard:SetShown(row.p ~= nil)
			local who, info = row.p, card.info
			local m = who and ns.roster[who]
			local profile = who and Share.Profile(who)
			local spec = Store.RowSpec(row)
			local class = m and m.class or row.pc
			card.class:SetText(who and ((class or "") .. (spec and (", " .. spec) or "")) or "Open row")
			if who then card.class:SetTextColor(ns.ClassColor(who)) else card.class:SetTextColor(C.muted[1], C.muted[2], C.muted[3]) end
			local function Set(key, text, color)
				local blank = not text or text == ""
				color = blank and C.muted or color or C.text
				info[key]:SetText(blank and "-" or tostring(text))
				info[key]:SetTextColor(color[1], color[2], color[3])
			end
			Set("Team", raid and raid.name)
			Set("Row", ("Group %d, row %d"):format(math.ceil(picked / 5), picked))
			Set("Role", who and (row.r .. (row.o and (", can also " .. (row.o == "DPS" and "do damage" or row.o:lower())) or "")), ns.ROLE_COLOR and ns.ROLE_COLOR[row.r])
			Set("Rank", m and m.rank or (who and "Not in the guild"), not m and C.muted or nil)
			Set("Level", m and (m.level or 0) > 0 and tostring(m.level))
			Set("Status", m and (m.online and (m.zone ~= "" and m.zone or "Online") or (m.away and (m.away >= 48 and ("Away %d days"):format(math.floor(m.away / 24)) or ("Away %d hours"):format(math.max(1, math.floor(m.away)))) or "Offline")),
				m and m.online and C.good or C.sec)
			Set("Main or alt", profile and profile.main and ("Alt of " .. profile.main) or (who and "Main"))
			local came, taken = 0, 0
			if who then came, taken = Share.Attendance(who) end
			Set("Attendance", who and (taken > 0 and ("%d of %d nights"):format(came, taken) or "None yet"), taken > 0 and C.text or C.muted)
			local onyxia = who and Share.OnyxiaText(profile, "Yes", "Not known")
			Set("Onyxia key", onyxia, (onyxia == "Yes" or onyxia == "Worn") and C.good or (onyxia == "In bag" or onyxia == "In bank") and C.amber or C.muted)
			Set("Raid lead", who and (row.ld and "Yes" or "No"), row.ld and C.accent or C.muted)
			-- A raid ID other than the team's means a raid with another group
			local locks, alone = Share.TeamLocks(who, Share.LockCounts(raid and raid.rows))
			card.savedLocks = locks
			Set("Saved", who and (not locks and "Not known" or #locks == 0 and "No" or Share.LocksText(locks)),
				alone and C.bad or locks and #locks > 0 and C.amber or C.muted)
			local professions = who and Share.ProfessionText(who) or ""
			Set("Professions", professions ~= "" and professions or "Not known", professions == "" and C.muted or nil)
			local friends = Share.Friends(who or "")
			-- Unsaved friends are saved on the player they were begun on before another is shown
			if card.friends.who and card.friends.who ~= row.p and card.friends:HasFocus() then card.friends:ClearFocus() end
			local editing = card.friends:HasFocus()
			if who and not editing then card.friends:SetText(table.concat(friends, ", ")) end
			card.friendsEditing(editing)
			-- Friends set either way round count. Those named back are marked; those who named this
			-- player and are not named back get a line of their own, with a button to name them back.
			local named = {}
			for other, list in pairs(who and Store.AllNoteFriends() or {}) do
				for _, name in ipairs(list) do if name == who and other ~= who then named[other] = true end end
			end
			local shown, also, mine = {}, {}, {}
			for i, name in ipairs(friends) do
				mine[name] = true
				shown[i] = Painted({ name }) .. (named[name] and MUTUAL or "")
			end
			for name in pairs(named) do if not mine[name] then also[#also + 1] = name end end
			table.sort(also)
			card.friendsAlso = also
			card.friendsTitle:SetText(#friends > 0 and ("Friends (%d)"):format(#friends) or "Friends")
			card.friendsShown:SetText(#friends > 0 and table.concat(shown, ", ") or "|cff948a78None set yet. Pick the players they raid with.|r")
			card.friendsListed:SetText(#also > 0 and ("|cffd4af37Named them as a friend:|r " .. Painted(also)) or "")
			card.friendsBack:SetShown(#also > 0 and not editing)
			card.friendsBack.text:SetText(#also > 1 and "Add all back" or "Add back")
			if card.friendsPick then card.friendsPick:Relabel() end

			for key, tile in pairs(card.tiles) do tile:SetShown(who ~= nil or OPEN_SHOWS[key] == true) end
			for _, part in ipairs(card.whoOnly) do part:SetShown(who ~= nil) end
			if row.p and not card.note:HasFocus() then card.note:SetText(Store.Note(row.p) or "") end
			card.pickLabel:SetText(row.p and "Swap with another raider" or "Put a guild member here")
			-- Only places Add row put over the team's size can be removed
			card.extra:SetShown(Store.Extra() > 0)
			card.remove:SetOn(row.p ~= nil)
			card.lead:SetOn(row.p ~= nil)
			card.lead.text:SetText(row.ld == true and "Not raid lead" or "Make raid lead")
		end
		local key = (raid and raid.id or 0) .. ":" .. (picked or 0) .. ":" .. math.max(stamp and stamp.t or 0, g and g.raid and g.raid.t or 0)
		if key ~= loaded then
			loaded = key
			if not card.spec:HasFocus() then card.spec:SetText(row and Store.RowSpec(row) or "") end
			if not teamEdit:HasFocus() then teamEdit:SetText(raid and raid.name or "") end
		end

		-- Unplaced members of a wanted class at max level first, then other unplaced, then placed
		if not card.popup:IsShown() or not row then
			card.popup:Hide()
			return
		end
		local find, list, where = search:GetText():lower(), {}, Store.Placed()
		for name, m in pairs(ns.roster) do
			if name ~= row.p then
				local at = where[name]
				local fits = #row.c == 0
				for _, class in ipairs(row.c) do fits = fits or class == m.class or class:upper() == m.classFile end
				-- Without a place: the spec the officers last set
				local known = not at and Share.Raider(name)
				local what = at and at.spec or (known and known.sp) or m.class or ""
				local place = at and (at.team .. ", row " .. at.at) or "No row"
				if find == "" or (name .. " " .. (m.class or "") .. " " .. what .. " " .. place):lower():find(find, 1, true) then
					list[#list + 1] = {
						name = name, player = name, what = what, where = place, online = m.online, placed = at ~= nil,
						rank = at and 2 or (fits and m.level >= ns.LEVEL_CAP) and 0 or 1,
					}
				end
			end
		end
		table.sort(list, function(a, b)
			if a.rank ~= b.rank then return a.rank < b.rank end
			if a.online ~= b.online then return a.online end
			return a.name < b.name
		end)
		members:SetData(list)
	end

	local function Build(page)
		-- A team is set up whole; its halves and tens are places 1-20 and 21-40, 1-10, 11-20
		pick = UI.Dropdown(page, 160, function(root)
			for _, team in ipairs((Store.Teams())) do
				root:CreateRadio(team.name, function()
					local raid = Store.Team()
					return raid ~= nil and raid.id == team.id
				end, function()
					picked, loaded = nil, nil
					Store.View(team.id)
				end)
			end
			for _, pair in ipairs(Store.FortyPairs()) do
				root:CreateRadio(pair.name, function()
					local raid, picks = Store.Team(), Store.FortyPicks()
					return raid ~= nil and raid.id == Store.FORTY and picks[1] == pair.a and picks[2] == pair.b
				end, function()
					picked, loaded = nil, nil
					Store.FortySet(pair.a, pair.b)
				end)
			end
			if #(Store.Teams()) < Store.MAX_TEAMS then
				if root.CreateDivider then root:CreateDivider() end
				for _, size in ipairs({ 20, 10 }) do
					root:CreateButton(("New team of %d"):format(size), function()
						if Store.TeamAdd(size) then picked, loaded = nil, nil end
					end)
				end
			end
		end, function()
			local raid = Store.Team()
			return raid and (raid.id == Store.FORTY and Store.FortyName() or raid.name) or ""
		end)
		if pick then pick:SetPoint("TOPLEFT", PAD, -4) end
		for i = 1, Store.MAX_TEAMS do
			local chip = UI.Button(page, "", 66, 22, "chip")
			chip:SetPoint("TOPLEFT", PAD + (i - 1) * 70, -4)
			chip:SetScript("OnClick", function(self)
				picked, loaded = nil, nil
				Store.View(self.id)
			end)
			teamChips[i] = chip
		end
		local editAll = UI.Button(page, "Edit raid team", 120, 22, "primary")
		if pick then editAll:SetPoint("LEFT", pick, "RIGHT", 10, 0) else editAll:SetPoint("TOPLEFT", PAD + Store.MAX_TEAMS * 70, -4) end
		editAll:SetScript("OnClick", function() ns.TeamEditor.Open() end)
		UI.Tip(editAll, "Edit raid team", "Every team and the bench in one big window: drag players between rows and teams, and see who is friends with whom.")
		removeTeam = UI.Button(page, "Delete team", 90, 22, "ghost")
		removeTeam:SetPoint("TOPRIGHT", -PAD, -4)
		removeTeam:SetScript("OnClick", function()
			local team = Store.Team()
			if not team then return end
			local players = 0
			for _, row in ipairs(team.rows) do if row.p then players = players + 1 end end
			UI.Confirm(("Delete %s?"):format(team.name),
				players > 0 and ("Its %d %s lose their rows in it."):format(players, players == 1 and "player" or "players") or "It has nobody in it.",
				"Delete team", function()
					if Store.TeamRemove(team.id) then picked, loaded = nil, nil end
				end)
		end)
		mainChip = UI.Button(page, "Main", 50, 22, "chip")
		mainChip:SetScript("OnClick", function()
			local team = Store.Team()
			if team then Store.TeamMain(team.id) end
		end)
		UI.Tip(mainChip, "Main team", "The team shown first.")
		teamEdit = UI.Edit(page, 110, 22, "Team name")
		teamEdit:SetPoint("RIGHT", removeTeam, "LEFT", -8, 0)
		mainChip:SetPoint("RIGHT", teamEdit, "LEFT", -10, 0)
		teamEdit:SetMaxLetters(16)
		-- A name typed for one team is never given to the team picked after it
		teamEdit.id = false
		teamEdit:HookScript("OnEditFocusGained", function(self)
			local team = Store.Team()
			self.id = team and team.id or false
		end)
		local function SaveTeam()
			local team, id = Store.Team(), teamEdit.id
			teamEdit.id = false
			if id and team and team.id ~= id then
				teamEdit:SetText(team.name)
				return
			end
			if team and teamEdit:GetText() ~= team.name then
				if not Store.TeamName(team.id, teamEdit:GetText()) then teamEdit:SetText(team.name) end
			end
		end
		teamEdit:SetScript("OnEnterPressed", function(self)
			self:ClearFocus()
			SaveTeam()
		end)
		teamEdit:HookScript("OnEditFocusLost", SaveTeam)
		-- Clients without the dropdown get two chips for new teams
		for i, size in ipairs({ 20, 10 }) do
			local chip = UI.Button(page, "+" .. size, 34, 22, "chip")
			chip:SetPoint("RIGHT", mainChip, "LEFT", -10 - (i - 1) * 38, 0)
			chip:SetScript("OnClick", function()
				if Store.TeamAdd(size) then picked, loaded = nil, nil end
			end)
			UI.Tip(chip, "New team", size .. " rows")
			addChips[i] = chip
		end
		local strip = UI.Line(page)
		strip:SetHeight(1)
		strip:SetPoint("TOPLEFT", 0, -TOP)
		strip:SetPoint("TOPRIGHT", 0, -TOP)

		count = UI.Text(page, "small", C.muted)
		count:SetPoint("TOPLEFT", PAD, -14 - TOP)
		changes = CreateFrame("Button", nil, page)
		changes:SetSize(SLOT_W - PAD - 90, 16)
		changes:SetPoint("TOPLEFT", PAD + 90, -12 - TOP)
		changes.text = UI.Text(changes, "small", C.muted)
		changes.text:SetPoint("RIGHT")
		changes.text:SetWidth(SLOT_W - PAD - 96)
		changes.text:SetJustifyH("RIGHT")
		changes.text:SetWordWrap(false)
		changes:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText("Team changes", 1, 1, 1)
			GameTooltip:AddLine("As this addon saw them arrive, newest first.", C.sec[1], C.sec[2], C.sec[3], true)
			for i, e in ipairs(Store.TeamLog()) do
				if i > 15 then break end
				GameTooltip:AddDoubleLine(("%s %s"):format(e.by or "An officer", e.w), date("%a %d %b %H:%M", e.t or 0), 1, 0.82, 0, C.muted[1], C.muted[2], C.muted[3])
			end
			GameTooltip:Show()
		end)
		changes:SetScript("OnLeave", GameTooltip_Hide)
		ns.teamChanges = changes
		slots = UI.Table(page, SLOT_W, H - 38 - 34 - TOP, {
			{ key = "n", title = "#", w = 16, align = "RIGHT", color = C.muted },
			{ key = "role", title = "Role", w = 58 },
			{ key = "player", title = "Player" },
			{ key = "spec", title = "Spec", w = 84, font = "small", color = C.sec },
		}, 18, {
			empty = "No rows yet. Add the first one below.",
			selected = function(d) return d.n == picked end,
			onClick = function(d)
				picked, loaded = d.n, nil
				UI.Refresh()
			end,
			-- Within a ten a drop moves the player; on a place of another ten the two swap.
			-- A drop on a heading is a drop on the first place under it.
			drag = {
				noIcon = true,
				group = function(i)
					local d = slots.list[i]
					return d and d.group
				end,
				drop = function(d, to)
					local at = slots.list[to]
					-- A heading stands right above the first place of its ten
					if at and at.heading then at = slots.list[to + 1] end
					local n = at and at.n
					if not n or at.heading then return end
					if Store.RaidDrop(d.n, n) then picked, loaded = n, nil end
				end,
			},
			fill = function(row, d)
				local rc = ns.ROLE_COLOR[d.role] or C.text
				row.cells.role:SetTextColor(rc[1], rc[2], rc[3])
				if d.name then
					row.cells.player:SetTextColor(ns.ClassColor(d.name))
				else
					row.cells.player:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
				end
			end,
		})
		slots:SetPoint("TOPLEFT", 0, -38 - TOP)
		ns.officerSlots = slots
		local add = UI.Button(page, "Add row", 110, 22, "primary")
		addPlace = add
		add:SetPoint("BOTTOMLEFT", PAD, 7)
		add:SetScript("OnClick", function()
			local n = Store.RaidAdd()
			if n then picked, loaded = n, nil end
		end)
		-- Clears the players; the rows stay, open
		clearTeam = UI.Button(page, "Clear table", 130, 22)
		clearTeam:SetPoint("BOTTOMLEFT", PAD + 116, 7)
		clearTeam:SetScript("OnClick", function()
			local team = Store.Team()
			if not team then return end
			local name = team.name or "team"
			UI.Confirm(("Clear %s table?"):format(name),
				("Every player in %s goes to the bench. The rows stay, open."):format(name),
				"Clear table", function()
					if Store.RaidClearAll() then loaded = nil end
				end)
		end)
		UI.Tip(clearTeam, "Clear the table", "Empties every row of this team. The rows stay, so the team keeps its size.")
		local edge = UI.Line(page)
		edge:SetWidth(1)
		edge:SetPoint("TOPLEFT", SLOT_W, -TOP)
		edge:SetPoint("BOTTOMLEFT", SLOT_W, 0)

		local x0 = SLOT_W + PAD
		card = CreateFrame("Frame", nil, page)
		card:SetPoint("TOPLEFT", x0, -TOP)
		card:SetSize(RIGHT_W, H - TOP)
		card.title = UI.Text(card, "title", C.accent)
		card.title:SetPoint("TOPLEFT", 0, -10)
		card.empty = UI.Note(card, "No row selected.")
		card.empty:SetPoint("TOPLEFT", 0, -46)
		local body = CreateFrame("Frame", nil, card)
		body:SetAllPoints()
		card.body = body
		-- Row tools stay hidden: rows are changed only in Edit raid team
		local tools = CreateFrame("Frame", nil, body)
		tools:SetAllPoints()
		tools:Hide()
		card.tools = tools

		card.who = UI.Text(card, "title")
		card.who:SetPoint("LEFT", card.title, "RIGHT", 12, 0)
		card.who:SetWordWrap(false)
		card.tag = UI.Text(card, "small", C.accent)
		card.tag:SetPoint("LEFT", card.who, "RIGHT", 10, -1)
		-- Empties the place but keeps it, so the team keeps its size
		local clear = UI.Button(tools, "Clear row", 110, 22)
		clear:SetPoint("BOTTOMRIGHT", -2, 8)
		clear:SetScript("OnClick", function()
			local row, at = Row(), picked
			if not row then return end
			UI.Confirm(("Clear row %d?"):format(at),
				("%s. The row stays in the team, open."):format(row.p and (row.p .. " is taken off it") or "Nobody is on it"),
				"Clear row", function()
					Store.RaidClear(at)
					loaded = nil
				end)
		end)
		UI.Tip(clear, "Clear this row", "The player goes. The row stays, so the team keeps its size.")
		card.clear = clear
		-- Only while the team has more places than its size
		card.extra = UI.Button(tools, "Remove extra row", 140, 22)
		card.extra:SetPoint("BOTTOMLEFT", 0, 8)
		card.extra:SetScript("OnClick", function()
			local row, at = Row(), picked
			if not row or Store.Extra() <= 0 then return end
			UI.Confirm(("Remove row %d?"):format(at),
				("The team has %d more than its size. Row %d%s goes, and the rows under it move up."):format(Store.Extra(), at, row.p and (" of " .. row.p) or ""),
				"Remove row", function()
					if Store.Extra() > 0 then Store.RaidRemove(at) end
					loaded = nil
				end)
		end)
		UI.Tip(card.extra, "Remove a row added over the team's size", "Shown only while the team has more rows than a 10 or a 20 man.")
		card.extra:Hide()
		local rule = UI.Line(body)
		rule:SetHeight(1)
		rule:SetPoint("TOPLEFT", 0, -36)
		rule:SetPoint("TOPRIGHT", 0, -36)

		local COL_W, COL_GAP, WANTS_Y = math.floor((RIGHT_W - 2 * 12) / 3), 12, -168
		local function ColX(n) return (n - 1) * (COL_W + COL_GAP) end
		local wantsRule = UI.Line(tools)
		wantsRule:SetHeight(1)
		wantsRule:SetPoint("TOPLEFT", 0, WANTS_Y + 10)
		wantsRule:SetPoint("TOPRIGHT", 0, WANTS_Y + 10)
		local wants = UI.Text(tools, "bold", C.accent)
		wants:SetPoint("TOPLEFT", 0, WANTS_Y)
		wants:SetText("Selected row wants")
		Field(tools, "Role", ColX(1), WANTS_Y - 22)
		card.role = UI.Dropdown(tools, COL_W, function(root)
			for _, role in ipairs(ROLES) do
				root:CreateRadio(role, function()
					local row = Row()
					return row ~= nil and row.r == role
				end, function() Store.RaidRole(picked, role) end)
			end
		end, function()
			local row = Row()
			return row and row.r or ""
		end)
		if card.role then
			card.role:SetPoint("TOPLEFT", ColX(1), WANTS_Y - 36)
		else
			for i, role in ipairs(ROLES) do
				local b = UI.Button(tools, role, role == "Off-tank" and 56 or 40, 22, "chip")
				b:SetPoint("TOPLEFT", ColX(1) + (i - 1) * 42 + (i > 2 and 16 or 0), WANTS_Y - 38)
				b.role = role
				b:SetScript("OnClick", function() Store.RaidRole(picked, role) end)
				roleButtons[i] = b
			end
		end
		Field(tools, "Classes", ColX(2), WANTS_Y - 22)
		card.classes = UI.Dropdown(tools, COL_W, function(root)
			for _, class in ipairs(CLASSES) do
				root:CreateCheckbox(class, function()
					local row = Row()
					for _, have in ipairs(row and row.c or {}) do
						if have == class then return true end
					end
					return false
				end, function() Store.RaidClass(picked, class) end)
			end
		end, function()
			local row = Row()
			return row and (#row.c > 0 and table.concat(row.c, ", ") or "Any class") or ""
		end)
		if card.classes then
			card.classes:SetPoint("TOPLEFT", ColX(2), WANTS_Y - 36)
		else
			-- Clients without the dropdown: one chip per class
			for i, class in ipairs(CLASSES) do
				local col, line = (i - 1) % 3, math.floor((i - 1) / 3)
				local b = UI.Button(tools, class:sub(1, 4), 44, 18, "chip")
				b:SetPoint("TOPLEFT", ColX(2) + col * 46, WANTS_Y - 38 - line * 20)
				b.class = class
				b:SetScript("OnClick", function() Store.RaidClass(picked, class) end)
				classChips[i] = b
			end
		end
		Field(tools, "Spec", ColX(3), WANTS_Y - 22)
		card.spec = UI.Edit(tools, COL_W - 4, 22, "Holy, Ret ...")
		card.spec:SetPoint("TOPLEFT", ColX(3) + 4, WANTS_Y - 38)
		card.spec:SetMaxLetters(16)
		-- Text belongs to the place it was begun on; with another place picked since, it is dropped
		local function Place()
			local team = Store.Team()
			return (team and team.id or 0) .. ":" .. (picked or 0)
		end
		card.spec.at = false
		card.spec:HookScript("OnEditFocusGained", function(self) self.at = Place() end)
		local function SaveSpec()
			local row, at = Row(), card.spec.at
			card.spec.at = false
			if at and at ~= Place() then return end
			if row and card.spec:GetText() ~= (Store.RowSpec(row) or "") then Store.RaidSpec(picked, card.spec:GetText()) end
		end
		card.spec:SetScript("OnEnterPressed", function(self)
			self:ClearFocus()
			SaveSpec()
		end)
		card.spec:HookScript("OnEditFocusLost", SaveSpec)
		-- The spec is picked from the wanted classes' own; typing is for anything else
		card.specPick = UI.Dropdown(tools, COL_W, function(root)
			local row = Row()
			local now = row and Store.RowSpec(row)
			root:CreateRadio("Any spec", function() return now == nil end, function()
				card.typing = false
				Store.RaidSpec(picked, "")
			end)
			local classes = row and #row.c > 0 and row.c or CLASSES
			for _, class in ipairs(classes) do
				if #classes > 1 and root.CreateTitle then root:CreateTitle(class) end
				for _, spec in ipairs(SPECS[class] or {}) do
					root:CreateRadio(spec, function() return now == spec end, function()
						card.typing = false
						Store.RaidSpec(picked, spec)
					end)
				end
			end
			if root.CreateDivider then root:CreateDivider() end
			root:CreateButton("Other...", function()
				card.typing = true
				UI.Refresh()
				card.spec:SetFocus()
			end)
		end, function()
			local row = Row()
			return row and Store.RowSpec(row) or "Any spec"
		end)
		if card.specPick then
			card.specPick:SetPoint("TOPLEFT", ColX(3), WANTS_Y - 36)
			card.spec:HookScript("OnEditFocusLost", function()
				card.typing = false
				UI.Refresh()
			end)
		end

		card.pick = UI.Button(tools, "Put a guild member here", RIGHT_W - 228, 22)
		card.pick:SetPoint("TOPLEFT", 0, -46)
		card.pickLabel = card.pick.text
		UI.Tip(card.pick, "Pick a guild member", "A raider who has a row changes rows with whoever is here, in this team or another. A member without a row takes this one.")
		card.remove = UI.Button(tools, "Remove player", 104, 22)
		card.remove:SetPoint("LEFT", card.pick, "RIGHT", 8, 0)
		card.remove:SetScript("OnClick", function() Store.RaidPlayer(picked, nil) end)
		UI.Tip(card.remove, "Remove the player from this row", "The row stays, open for someone else.")
		card.lead = UI.Button(tools, "Make raid lead", 108, 22)
		card.lead:SetPoint("LEFT", card.remove, "RIGHT", 6, 0)
		card.lead:SetScript("OnClick", function() Store.RaidLead(picked) end)

		-- One card per part of the player, so no rules are needed between them
		card.class = UI.Text(body, "bold")
		card.class:SetPoint("TOPLEFT", 0, -46)
		card.class:SetPoint("RIGHT", 0, 0)
		card.class:SetWordWrap(false)
		card.info, card.tiles, card.whoOnly = {}, {}, {}
		local GAP, IN, LINE_H, NAME_W = 8, 8, 17, 72
		local HALF = math.floor((RIGHT_W - GAP) / 2)
		local function Section(parent, title, x, y, w, h)
			local s = CreateFrame("Frame", nil, parent)
			s:SetPoint("TOPLEFT", x, y)
			s:SetSize(w, h)
			-- Darker than the page, as the game sets its insets: a lighter card seems to float
			UI.Box(s, { 0, 0, 0, 0.22 }, { C.line[1], C.line[2], C.line[3], 0.45 })
			s.title = UI.Text(s, "bold", C.accent)
			s.title:SetPoint("TOPLEFT", IN, -IN)
			s.title:SetText(title)
			return s
		end
		local function Field(parent, key, label, y)
			local f = CreateFrame("Frame", nil, parent)
			f:SetPoint("TOPLEFT", IN, y)
			f:SetPoint("RIGHT", -IN, 0)
			f:SetHeight(LINE_H)
			local name = UI.Text(f, "small", C.muted)
			name:SetPoint("LEFT", 0, 0)
			name:SetText(label)
			local value = UI.Text(f, "body")
			value:SetPoint("LEFT", NAME_W, 0)
			value:SetPoint("RIGHT", 0, 0)
			value:SetWordWrap(false)
			card.info[key], card.tiles[key] = value, f
		end
		local SHEET_Y, SHEET_H = -66, 26 + 6 * LINE_H + 6
		local COLUMNS = {
			{ "In the raid", { { "Team", "Team" }, { "Row", "Place" }, { "Role", "Role" }, { "Raid lead", "Raid lead" }, { "Attendance", "Attendance" }, { "Saved", "Saved" } } },
			{ "In the guild", { { "Rank", "Rank" }, { "Level", "Level" }, { "Main or alt", "Main or alt" }, { "Status", "Status" }, { "Onyxia key", "Onyxia key" } } },
		}
		for c, column in ipairs(COLUMNS) do
			local s = Section(body, column[1], (c - 1) * (HALF + GAP), SHEET_Y, c == 1 and HALF or RIGHT_W - HALF - GAP, SHEET_H)
			if c == 2 then card.whoOnly[#card.whoOnly + 1] = s end
			for i, f in ipairs(column[2]) do Field(s, f[1], f[2], -26 - (i - 1) * LINE_H) end
		end

		local savedLine = card.tiles.Saved
		savedLine:EnableMouse(true)
		savedLine:SetScript("OnEnter", function(self)
			local locks = card.savedLocks
			if not locks or #locks == 0 then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			UI.AddLocks(GameTooltip, locks)
			GameTooltip:Show()
		end)
		savedLine:SetScript("OnLeave", GameTooltip_Hide)

		local PROF_Y = SHEET_Y - SHEET_H - GAP
		local professions = Section(body, "Professions", 0, PROF_Y, RIGHT_W, 46)
		card.whoOnly[#card.whoOnly + 1] = professions
		card.info.Professions = UI.Text(professions, "body")
		card.info.Professions:SetPoint("TOPLEFT", IN, -26)
		card.info.Professions:SetPoint("RIGHT", -IN, 0)
		card.info.Professions:SetWordWrap(false)

		-- Friends: the officers' list and those who name this player. Enter saves, Escape cancels.
		local FRIENDS_Y = PROF_Y - 46 - GAP
		local friends = Section(body, "Friends", 0, FRIENDS_Y, RIGHT_W, 70)
		card.whoOnly[#card.whoOnly + 1] = friends
		card.friendsTitle = friends.title
		-- Picked from the guild: a box per member, grouped by class, the friends already picked on top.
		-- Ticking saves at once and leaves the menu open. Names from outside the guild are typed.
		local change
		card.friendsPick = UI.Dropdown(friends, 120, function(root, owner)
			local row = Row()
			local who = row and row.p
			if not who then return end
			FriendsMenu(root, who, owner)
			if root.CreateDivider then root:CreateDivider() end
			root:CreateButton("Type names ...", function() change:Click() end)
		end, function() return "Pick friends" end)
		change = UI.Button(friends, "Add friend", 96, 20)
		change:SetPoint("LEFT", friends.title, "RIGHT", 10, 0)
		card.friendsChange = change
		UI.Tip(change, "Friends", "Who this player raids with: names with a comma between them, a few letters are enough. Only officers see them.")
		if card.friendsPick then
			card.friendsPick:SetPoint("LEFT", friends.title, "RIGHT", 10, 0)
			UI.Tip(card.friendsPick, "Friends", "Tick the guild members this player raids with; each tick is saved at once. A green check beside a friend means they named this player too. Only officers see them.")
			-- Kept for names from outside the guild, opened from the menu
			change:SetAlpha(0)
			change:EnableMouse(false)
		end
		card.friendsShown = UI.Text(friends, "body")
		card.friendsShown:SetPoint("TOPLEFT", IN, -32)
		card.friendsShown:SetPoint("RIGHT", -IN, 0)
		card.friendsShown:SetWordWrap(false)
		-- Who named this player, in full color: the officers set friends on those cards, not here
		card.friendsBack = UI.Button(friends, "Add back", 90, 18)
		card.friendsBack:SetPoint("TOPRIGHT", -IN, -47)
		UI.Tip(card.friendsBack, "Add back", "Names them as this player's friends too, so it goes both ways.")
		card.friendsBack:SetScript("OnClick", function()
			local row = Row()
			if row and row.p and card.friendsAlso then Share.AddFriendsBack(row.p, card.friendsAlso) end
			UI.Refresh()
		end)
		card.friendsBack:Hide()
		card.friendsListed = UI.Text(friends, "small", C.text)
		card.friendsListed:SetPoint("TOPLEFT", IN, -50)
		card.friendsListed:SetPoint("RIGHT", card.friendsBack, "LEFT", -6, 0)
		card.friendsListed:SetWordWrap(false)
		card.friends = UI.Edit(friends, RIGHT_W - 2 * IN - 72, 22, "Names, with a comma between them")
		card.friends:SetPoint("TOPLEFT", IN + 4, -30)
		card.friends:Hide()
		card.friendsSave = UI.Button(friends, "Save", 60, 22)
		card.friendsSave:SetPoint("LEFT", card.friends, "RIGHT", 6, 0)
		card.friendsSave:Hide()
		card.friendsHint = UI.Text(friends, "small", C.muted)
		card.friendsHint:SetPoint("TOPLEFT", IN, -55)
		card.friendsHint:SetText("A few letters are enough. Enter saves, Escape leaves them as they were.")
		card.friendsHint:Hide()
		-- Shown at once, not on the next refresh, so the names and the box never overlap
		local function Editing(on)
			card.friends:SetShown(on)
			card.friendsSave:SetShown(on)
			card.friendsHint:SetShown(on)
			card.friendsShown:SetShown(not on)
			card.friendsListed:SetShown(not on)
			if on then card.friendsBack:Hide() end
			if card.friendsPick then card.friendsPick:SetShown(not on) else change:SetShown(not on) end
		end
		card.friendsEditing = Editing
		change:SetScript("OnClick", function()
			Editing(true)
			card.friends:SetFocus()
			card.friends:HighlightText()
		end)
		card.friendsSave:SetScript("OnClick", function() card.friends:ClearFocus() end)
		card.friends.who = false
		card.friends:HookScript("OnEditFocusGained", function(self)
			local row = Row()
			self.who = row and row.p or false
		end)
		local function SaveFriends(self)
			local row = Row()
			local who = self.who or (row and row.p)
			self.who = false
			if self.cancel then
				self.cancel = false
			elseif who then
				local list = Share.SetFriends(who, self:GetText())
				if type(list) == "table" then self:SetText(table.concat(list, ", ")) end
			end
			Editing(false)
			UI.Refresh()
		end
		card.friends:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
		card.friends:SetScript("OnEscapePressed", function(self)
			self.cancel = true
			self:ClearFocus()
		end)
		card.friends:HookScript("OnEditFocusLost", SaveFriends)

		-- Officers and the guild master only. The card carries a name: a note without one is taken
		-- for one of the game's two.
		local NOTE_Y = FRIENDS_Y - 70 - GAP
		card.noteCard = Section(body, UI.NOTE, 0, NOTE_Y, RIGHT_W, 26 + 3 * 14 + 12 + IN)
		local noteHint = UI.Text(card.noteCard, "small", C.muted)
		noteHint:SetPoint("LEFT", card.noteCard.title, "RIGHT", 10, 0)
		noteHint:SetText("Only officers and the guild master see it")
		card.note, card.noteBox = UI.NoteArea(card.noteCard, RIGHT_W - 2 * IN, 3, nil, Store.NOTE_MAX)
		card.noteBox:SetPoint("TOPLEFT", IN, -26)
		card.note.who = false
		card.note:HookScript("OnEditFocusGained", function(self)
			local row = Row()
			self.who = row and row.p or false
		end)
		card.note:HookScript("OnEditFocusLost", function(self)
			local row = Row()
			local who = self.who or (row and row.p)
			self.who = false
			if who then Store.SetNote(who, self:GetText()) end
		end)
		UI.Tip(card.note, UI.NOTE, UI.NOTE_TIP)
		ns.placeCard, card.teamEdit = card, teamEdit

		local popup = CreateFrame("Frame", nil, page)
		popup:SetFrameStrata("DIALOG")
		popup:SetSize(RIGHT_W - 4, 300)
		popup:SetPoint("TOPLEFT", card.pick, "BOTTOMLEFT", 0, -2)
		popup:EnableMouse(true)
		UI.Box(popup, { C.bg[1], C.bg[2], C.bg[3], 0.98 }, C.line)
		popup:Hide()
		card.popup = popup
		search = UI.Edit(popup, RIGHT_W - 32, 22, "Name, class, spec or team", "search")
		search:SetPoint("TOPLEFT", 14, -8)
		search:HookScript("OnTextChanged", function() UI.Refresh() end)
		search:SetScript("OnEscapePressed", function(self)
			self:ClearFocus()
			popup:Hide()
		end)
		members = UI.Table(popup, RIGHT_W - 4, 262, {
			{ key = "dot", w = 14 },
			{ key = "cls", title = "", w = 16, class = true },
			{ key = "player" },
			{ key = "what", w = 88, color = C.sec },
			{ key = "where", w = 104, font = "small", color = C.muted },
		}, 20, {
			noHeader = true, own = true, empty = "Nobody matches.",
			build = function(row) row.dot = UI.Dot(row, 12) end,
			onClick = function(d, button)
				if button == "RightButton" then return UI.Whisper(d.name) end
				if picked and Store.RaidSwap(picked, d.name) then
					popup:Hide()
					search:SetText("")
				end
			end,
			fill = function(row, d)
				row.dot:Set(d.online)
				row.cells.player:SetTextColor(ns.ClassColor(d.name))
			end,
		})
		members:SetPoint("TOPLEFT", 0, -34)
		card.pick:SetScript("OnClick", function()
			popup:SetShown(not popup:IsShown())
			if popup:IsShown() then
				search:SetText("")
				search:SetFocus()
			end
			UI.Refresh()
		end)
		page:HookScript("OnHide", function() popup:Hide() end)
		card.members = members
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "team", group = "Officers", nav = "Raid team", title = "Raid team setup", build = Build, refresh = Refresh,
	}
end

-- Members
-- The spec officers set for a member applies on every team they raid in.

do
	local list, search, foot
	local toggles = { online = false, cap = false, nospec = false, team = false }
	-- The guild ranks picked in the filter, by name: none picked shows every rank
	local ranks = {}
	local rankButton -- the filter, whose reset mark follows the ranks picked
	local SPEC_W, FRIENDS_W = 136, 150

	-- Team, raid group (five rows each) and role
	local function Place(at)
		return at and ("%s, Group %d, %s"):format(at.team or "", math.ceil((tonumber(at.at) or 1) / 5), at.role or "") or ""
	end

	-- The guild's ranks that have members, highest first, each with how many
	local function Ranks()
		local by, out = {}, {}
		for _, m in pairs(ns.roster) do
			local rank = m.rank or ""
			if rank ~= "" then
				if not by[rank] then
					by[rank] = { name = rank, index = m.rankIndex or 99, n = 0 }
					out[#out + 1] = by[rank]
				end
				by[rank].n = by[rank].n + 1
			end
		end
		table.sort(out, function(a, b)
			if a.index ~= b.index then return a.index < b.index end
			return a.name < b.name
		end)
		return out, by
	end

	local function Refresh()
		local rows, without, total = {}, 0, 0
		local find = search:GetText():lower()
		local placed = Store.Placed()
		-- A rank picked that nobody has any more, renamed or emptied, would hide everyone
		local _, have = Ranks()
		if next(ns.roster) then
			local dropped = false
			for rank in pairs(ranks) do
				if not have[rank] then ranks[rank], dropped = nil, true end
			end
			-- The filter's reset mark goes with it
			if dropped and rankButton and type(rankButton.ValidateResetState) == "function" then pcall(rankButton.ValidateResetState, rankButton) end
		end
		local byRank = next(ranks) ~= nil
		for name, m in pairs(ns.roster) do
			total = total + 1
			local spec, class = Share.SpecOf(name), Store.ClassOf(name)
			if not spec then without = without + 1 end
			local at = placed[name]
			local place = Place(at)
			if (not toggles.online or m.online) and (not toggles.cap or m.level >= ns.LEVEL_CAP)
				and (not toggles.nospec or not spec) and (not toggles.team or at) and (not byRank or ranks[m.rank or ""])
				and (find == "" or name:lower():find(find, 1, true) or (m.rank or ""):lower():find(find, 1, true)
					or (class or ""):lower():find(find, 1, true) or (spec or ""):lower():find(find, 1, true)) then
				local friends = Share.Friends(name)
				rows[#rows + 1] = {
					name = name, player = name, level = m.level, rank = m.rank or "", rankIndex = m.rankIndex or 99,
					online = m.online, class = class, spec = spec, specText = spec or "No spec", place = place,
					friendsText = friends[1] and table.concat(friends, ", ") or "None",
				}
			end
		end
		table.sort(rows, function(a, b)
			if a.rankIndex ~= b.rankIndex then return a.rankIndex < b.rankIndex end
			return a.name < b.name
		end)
		list:SetData(rows)
		foot:SetText(("%d shown. %d of %d without a spec."):format(#rows, without, total))
		for key, chip in pairs(toggles.chips) do UI.Lit(chip, toggles[key]) end
	end

	-- The filter's ranks, under its other choices
	local rankFilter = {
		menu = function(root)
			local list = Ranks()
			if not list[1] then return end
			if root.CreateDivider then root:CreateDivider() end
			if root.CreateTitle then root:CreateTitle("Rank") end
			for _, r in ipairs(list) do
				root:CreateCheckbox(("%s (%d)"):format(r.name, r.n), function() return ranks[r.name] == true end, function()
					ranks[r.name] = not ranks[r.name] or nil
					UI.Refresh()
				end)
			end
		end,
		plain = function() return next(ranks) == nil end,
		reset = function()
			for rank in pairs(ranks) do ranks[rank] = nil end
		end,
	}

	-- A field as a spreadsheet reads it: quoted when it holds a comma, a quote or a line break
	local function Field(v)
		v = tostring(v or "")
		if v:find('[,"\n]') then v = '"' .. v:gsub('"', '""') .. '"' end
		return v
	end

	-- Every member, whatever the filter shows, in the list's order: rank, then name. A member in more
	-- than one team has each place, in the teams' order, whichever team this officer is looking at.
	local function Export()
		local places, all = {}, {}
		for _, team in ipairs(Store.Teams()) do
			for i, row in ipairs(team.rows or {}) do
				if row.p then
					places[row.p] = places[row.p] or {}
					table.insert(places[row.p], Place({ team = team.name, at = i, role = row.r }))
				end
			end
		end
		for name, m in pairs(ns.roster) do all[#all + 1] = { name = name, m = m } end
		table.sort(all, function(a, b)
			local ra, rb = a.m.rankIndex or 99, b.m.rankIndex or 99
			if ra ~= rb then return ra < rb end
			return a.name < b.name
		end)
		local lines = { "name,lvl,rank,raidteam,spec" }
		for _, e in ipairs(all) do
			lines[#lines + 1] = table.concat({ Field(e.name), Field(e.m.level), Field(e.m.rank), Field(table.concat(places[e.name] or {}, "; ")),
				Field(Share.SpecOf(e.name)) }, ",")
		end
		UI.CopyText(("All %d members"):format(#all), table.concat(lines, "\n"),
			"Ctrl+C copies it. In a spreadsheet, split it into columns by comma.")
	end

	-- The specs of the member's class, else of every class
	local function SpecMenu(root, d)
		root:CreateRadio("No spec", function() return d.spec == nil end, function() Store.PlayerSpec(d.name, "") end)
		local classes = SPECS[d.class] and { d.class } or CLASSES
		for _, class in ipairs(classes) do
			if #classes > 1 and root.CreateTitle then root:CreateTitle(class) end
			for _, spec in ipairs(SPECS[class] or {}) do
				root:CreateRadio(spec, function() return d.spec == spec end, function() Store.PlayerSpec(d.name, spec) end)
			end
		end
	end

	local function Build(page)
		search = UI.Edit(page, 190, 22, "Name, rank, class, spec", "search")
		search:SetPoint("TOPLEFT", PAD + 4, -9)
		search:HookScript("OnTextChanged", function() UI.Refresh() end)
		toggles.chips = {}
		local choices = { { "nospec", "Without a spec", 104 }, { "team", "In a raid team", 100 }, { "online", "Online only", 90 }, { "cap", "Level " .. ns.LEVEL_CAP, 70 } }
		local filter = UI.Filter(page, choices, toggles, UI.Refresh, nil, rankFilter)
		rankButton = filter
		local after = PAD + 204
		if filter then
			filter:SetPoint("LEFT", search, "RIGHT", 8, 0)
			after = after + 104
		else
			for _, def in ipairs(choices) do
				local chip = UI.Button(page, def[2], def[3], 22, "chip")
				chip:SetPoint("TOPLEFT", after, -9)
				chip:SetScript("OnClick", function()
					toggles[def[1]] = not toggles[def[1]]
					UI.Refresh()
				end)
				toggles.chips[def[1]] = chip
				after = after + def[3] + 6
			end
		end
		local export = UI.Button(page, "Export", 74, 22)
		export:SetPoint("TOPRIGHT", -PAD, -9)
		export:SetScript("OnClick", Export)
		UI.Tip(export, "Export", "Every member as lines to copy into a spreadsheet: name, level, rank, raid team and spec.")
		-- With chips in place of the filter, the count stops short of the button
		foot = UI.Note(page, "")
		foot:SetPoint("TOPLEFT", after, -14)
		foot:SetPoint("RIGHT", export, "LEFT", -10, 0)
		foot:SetJustifyH("LEFT")
		foot:SetWordWrap(false)

		list = UI.Table(page, W, H - 38, {
			{ key = "dot", title = "", w = 14 },
			{ key = "cls", title = "", w = 16, class = true },
			{ key = "player", title = "Name" },
			{ key = "level", title = "Lvl", w = 22, align = "RIGHT", color = C.sec },
			{ key = "rank", title = "Rank", w = 90, color = C.sec },
			{ key = "place", title = "Raid team", w = 150, color = C.sec },
			{ key = "specText", title = "Spec", w = SPEC_W },
			{ key = "friendsText", title = "Friends", w = FRIENDS_W },
		}, 26, {
			own = true, empty = "Nobody matches. The guild list may still be loading.",
			-- The same menu as on the raid team page: a secret note or a follow-up for this member
			onClick = function(d, button)
				if button == "RightButton" and d.name then PlayerNotes.Open(list, d.name) end
			end,
			build = function(row)
				row.dot = UI.Dot(row, 12)
				row.crown = UI.Crown(row, "player")
				-- Friends, cut short when many; a click opens the picker to add or take away
				row.friendsPick = ns.FriendsMenu and UI.Dropdown(row, FRIENDS_W, function(root, owner)
					if row.data then ns.FriendsMenu(root, row.data.name, owner) end
				end, function()
					return row.data and row.data.friendsText or ""
				end)
				if row.friendsPick then
					row.friendsPick:SetPoint("LEFT", row.xs.friendsText - 2, 0)
					row.friendsPick:SetHeight(22)
					row.cells.friendsText:Hide()
				end
				row.specPick = UI.Dropdown(row, SPEC_W, function(root)
					if row.data then SpecMenu(root, row.data) end
				end, function()
					return row.data and row.data.specText or "No spec"
				end)
				if row.specPick then
					row.specPick:SetPoint("LEFT", row.xs.specText - 2, 0)
					row.specPick:SetHeight(22)
					row.cells.specText:Hide()
				else
					-- Clients without the dropdown: the spec is typed, spelled the addon's way
					row.specEdit = UI.Edit(row, SPEC_W - 6, 20, "Spec")
					row.specEdit:SetPoint("LEFT", row.xs.specText + 2, 0)
					row.specEdit:SetMaxLetters(16)
					row.specEdit.who = false
					row.specEdit:HookScript("OnEditFocusGained", function(self) self.who = row.data and row.data.name or false end)
					local function Save(self)
						local who = self.who
						self.who = false
						if who and self:GetText() ~= (Share.SpecOf(who) or "") then Store.PlayerSpec(who, self:GetText()) end
						-- Rows are reused: the box shows the spec of the member its line shows now
						local d = row.data
						self:SetText(d and d.name and (Share.SpecOf(d.name) or "") or "")
					end
					row.specEdit:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
					row.specEdit:HookScript("OnEditFocusLost", Save)
					row.cells.specText:Hide()
				end
			end,
			fill = function(row, d)
				row.dot:Set(d.online)
				row.crown:Set(d.name)
				row.cells.player:SetTextColor(ns.ClassColor(d.name))
				if row.friendsPick then row.friendsPick:Relabel() end
				if row.specPick then
					row.specPick:Relabel()
				elseif row.specEdit:HasFocus() and row.specEdit.who and row.specEdit.who ~= d.name then
					-- The list scrolled under the box: what was typed goes to whom it was typed for
					row.specEdit:ClearFocus()
				elseif not row.specEdit:HasFocus() then
					row.specEdit:SetText(d.spec or "")
				end
			end,
		})
		list:SetPoint("TOPLEFT", 0, -38)
		list.export, list.ranks = export, { menu = rankFilter.menu, picked = ranks, reset = rankFilter.reset }
		ns.officerMembers = list
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "officermembers", group = "Officers", nav = "Members", title = "Members",
		build = Build, refresh = Refresh,
	}
end

-- Inactive: members who have not been online for X days, for the officers to follow up. The days come
-- from the guild roster's last online time. 30 days is the default; a dropdown picks another.

do
	local list, search, foot, pick
	local days = 30
	local DAYS = { 7, 14, 30, 60, 90 }
	local chips = {}

	local function Place(at)
		return at and ("%s, Group %d, %s"):format(at.team or "", math.ceil((tonumber(at.at) or 1) / 5), at.role or "") or ""
	end

	local function Label()
		return days .. " days"
	end

	local function SetDays(n)
		days = n
		UI.Refresh()
	end

	local function Refresh()
		local rows = {}
		local find = search:GetText():lower()
		local placed = Store.Placed()
		for _, e in ipairs(ns.InactiveMembers(days)) do
			local m, name = e.member, e.name
			local class = Store.ClassOf(name)
			local note, onote = m.note or "", m.onote or ""
			local fu = Store.FollowUp(name)
			local follow = fu and fu.x:gsub("%s*\n%s*", "  ") or ""
			if find == "" or name:lower():find(find, 1, true) or (m.rank or ""):lower():find(find, 1, true)
				or (class or ""):lower():find(find, 1, true) or note:lower():find(find, 1, true)
				or onote:lower():find(find, 1, true) or follow:lower():find(find, 1, true) then
				local hint = { ("Last online %s ago."):format(UI.Away(e.hours)) }
				if note ~= "" then hint[#hint + 1] = "Note: " .. note end
				if onote ~= "" then hint[#hint + 1] = "Officer note: " .. onote end
				if fu then hint[#hint + 1] = "Follow-up: " .. fu.x end
				hint[#hint + 1] = "Right-click: secret note or follow-up"
				rows[#rows + 1] = {
					name = name, player = name, level = m.level, rank = m.rank or "", class = class,
					days = e.days, daysText = e.days .. " d", away = UI.Away(e.hours),
					place = Place(placed[name]), note = note ~= "" and note or "", onote = onote ~= "" and onote or "",
					follow = follow, hint = table.concat(hint, "\n"),
				}
			end
		end
		list:SetData(rows)
		foot:SetText(#rows == 0 and "" or (#rows == 1 and ("1 member not online for %d days or more."):format(days)
			or (#rows .. (" members not online for %d days or more."):format(days))))
		if pick then pick:Relabel() end
		for n, chip in pairs(chips) do UI.Lit(chip, n == days) end
	end

	local function Build(page)
		search = UI.Edit(page, 190, 22, "Name, rank, class, note", "search")
		search:SetPoint("TOPLEFT", PAD + 4, -9)
		search:HookScript("OnTextChanged", function() UI.Refresh() end)
		pick = UI.Dropdown(page, 110, function(root)
			for _, n in ipairs(DAYS) do
				root:CreateRadio(n .. " days", function() return days == n end, function() SetDays(n) end)
			end
		end, Label)
		local after = PAD + 204
		if pick then
			pick:SetPoint("LEFT", search, "RIGHT", 8, 0)
			after = after + 118
			UI.Tip(pick, "Days offline", "Show members who have not been online for this many days. 30 days is the default.")
		else
			for _, n in ipairs(DAYS) do
				local chip = UI.Button(page, n .. " days", 62, 22, "chip")
				chip:SetPoint("TOPLEFT", after, -9)
				chip:SetScript("OnClick", function() SetDays(n) end)
				chips[n] = chip
				after = after + 68
			end
		end
		foot = UI.Note(page, "")
		foot:SetPoint("TOPLEFT", after, -14)
		foot:SetPoint("RIGHT", -PAD, 0)
		foot:SetJustifyH("LEFT")
		foot:SetWordWrap(false)

		list = UI.Table(page, W, H - 38, {
			{ key = "cls", title = "", w = 16, class = true },
			{ key = "player", title = "Name" },
			{ key = "level", title = "Lvl", w = 22, align = "RIGHT", color = C.sec },
			{ key = "rank", title = "Rank", w = 80, color = C.sec },
			{ key = "daysText", title = "Away", w = 48, align = "RIGHT" },
			{ key = "place", title = "Raid team", w = 150, color = C.sec },
			{ key = "note", title = "Note", w = 120, color = C.sec },
			{ key = "follow", title = "Follow-up", w = 120, color = C.sec },
		}, 26, {
			own = true, empty = "Nobody has been offline that long. The guild list may still be loading.",
			onClick = function(d, button)
				if button == "RightButton" and d.name then PlayerNotes.Open(list, d.name) end
			end,
			fill = function(row, d)
				row.cells.player:SetTextColor(ns.ClassColor(d.name))
			end,
		})
		list:SetPoint("TOPLEFT", 0, -38)
		list.days = function() return days end
		list.pick = pick
		ns.inactiveList = list
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "inactive", group = "Officers", nav = "Inactive", title = "Inactive members",
		build = Build, refresh = Refresh,
	}
end

-- Joins and leaves
-- Who came and went, and for a leaver the raid team places they left from. Each officer's addon writes
-- what its own character saw, so a change made while nobody was online shows when it was noticed.

do
	local list, search, foot
	local toggles = { joins = false, leaves = false }
	local DAYS = 30

	local function When(e)
		if e.from then
			-- Noticed in the member list later: it happened in between
			local a, b = date("%d %b", e.from), date("%d %b", e.t)
			return a == b and ("%s, by %s"):format(a, date("%H:%M", e.t)) or ("%s - %s"):format(a, b)
		end
		-- The game's guild log tells the hour
		if e.about then return date("%a %d %b, ~%H:%M", e.t) end
		return date("%a %d %b, %H:%M", e.t)
	end

	local function What(e)
		if e.k == "join" then return e.by and ("Joined, invited by " .. e.by) or "Joined" end
		if e.k == "kick" then return e.by and ("Removed by " .. e.by) or "Removed" end
		if e.k == "rename" then return "Renamed from " .. (e.was or "?") end
		return "Left"
	end

	local function PlaceText(p)
		local spec = type(p.sp) == "string" and p.sp ~= "" and p.sp or nil
		return ("%s, Group %d, %s"):format(p.tm or "?", p.gp or 1, spec and ((p.ro or "") .. " (" .. spec .. ")") or (p.ro or ""))
	end

	local function Refresh()
		local rows, joins, leaves = {}, 0, 0
		local find = search:GetText():lower()
		local since = ns.Now() - DAYS * 86400
		for _, e in ipairs(ns.Roster.List()) do
			local leaving = e.k == "left" or e.k == "kick"
			if (e.t or 0) >= since then
				if leaving then leaves = leaves + 1 elseif e.k == "join" then joins = joins + 1 end
			end
			local places = type(e.at) == "table" and e.at or {}
			local what = What(e)
			local place = ""
			if leaving then
				if places[1] then
					place = PlaceText(places[1]) .. (places[2] and (" +" .. (#places - 1)) or "")
				else
					place = (e.off or e.none) and "No raid team" or "Not known"
				end
			end
			local rank = e.rk and e.rk ~= "" and ((e.lv and e.lv > 0) and ("%s, %d"):format(e.rk, e.lv) or e.rk) or ""
			local shown = (toggles.joins == toggles.leaves) or (toggles.joins and not leaving) or (toggles.leaves and leaving)
			if shown and (find == "" or e.n:lower():find(find, 1, true) or what:lower():find(find, 1, true) or place:lower():find(find, 1, true)) then
				local hint = {}
				if e.from then hint[#hint + 1] = ("Noticed in the member list at %s. Last seen in it %s."):format(date("%d %b %H:%M", e.t), date("%d %b %H:%M", e.from)) end
				if e.about then hint[#hint + 1] = "From the game's guild log, which tells the hour." end
				for _, p in ipairs(places) do hint[#hint + 1] = PlaceText(p) end
				if leaving and not places[1] then
					hint[#hint + 1] = e.off and ("Had no raid team place since %s."):format(date("%d %b", e.off) or "?")
						or e.none and "Had no raid team place." or "Left before this computer kept track of the raid teams."
				end
				local c = e.k == "join" and C.good or e.k == "kick" and C.bad or e.k == "rename" and C.sec or C.amber
				rows[#rows + 1] = {
					name = e.n, player = e.n, classFile = type(e.c) == "string" and e.c or nil, when = When(e), what = what, whatColor = c,
					place = place, placeMuted = leaving and not places[1], rank = rank, hint = hint[1] and table.concat(hint, "\n") or nil,
				}
			end
		end
		list:SetData(rows)
		foot:SetText(("Last %d days: %d joined, %d left."):format(DAYS, joins, leaves))
		for key, chip in pairs(toggles.chips) do UI.Lit(chip, toggles[key]) end
	end

	local function Build(page)
		search = UI.Edit(page, 190, 22, "Name, team, role", "search")
		search:SetPoint("TOPLEFT", PAD + 4, -9)
		search:HookScript("OnTextChanged", function() UI.Refresh() end)
		toggles.chips = {}
		local choices = { { "joins", "Joined", 70 }, { "leaves", "Left", 60 } }
		local filter = UI.Filter(page, choices, toggles, UI.Refresh)
		local after = PAD + 204
		if filter then
			filter:SetPoint("LEFT", search, "RIGHT", 8, 0)
			after = after + 104
		else
			for _, def in ipairs(choices) do
				local chip = UI.Button(page, def[2], def[3], 22, "chip")
				chip:SetPoint("TOPLEFT", after, -9)
				chip:SetScript("OnClick", function()
					toggles[def[1]] = not toggles[def[1]]
					UI.Refresh()
				end)
				toggles.chips[def[1]] = chip
				after = after + def[3] + 6
			end
		end
		foot = UI.Note(page, "")
		foot:SetPoint("TOPLEFT", after, -14)

		list = UI.Table(page, W, H - 38, {
			{ key = "when", title = "When", w = 122, color = C.sec },
			{ key = "cls", title = "", w = 16, class = true },
			{ key = "player", title = "Name" },
			{ key = "what", title = "", w = 150 },
			{ key = "place", title = "Raid team when they left", w = 226 },
			{ key = "rank", title = "Rank", w = 92, font = "small", color = C.muted },
		}, 26, {
			own = true, empty = "Nobody has joined or left since the addon began keeping this. It notes each change it sees from now on.",
			fill = function(row, d)
				local m = ns.roster[d.name]
				local file = (m and m.classFile) or d.classFile
				-- A leaver is no longer in the member list: their class is the one noted when they left
				if row.classIcon and not m then
					local coords = file and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[file]
					row.classIcon:SetShown(coords ~= nil)
					if coords then
						row.classIcon:SetTexture("Interface\\TargetingFrame\\UI-Classes-Circles")
						row.classIcon:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
					end
				end
				local r, g, b = UI.ClassRGB(file)
				row.cells.player:SetTextColor(r, g, b)
				row.cells.what:SetTextColor(d.whatColor[1], d.whatColor[2], d.whatColor[3])
				local c = d.placeMuted and C.muted or C.sec
				row.cells.place:SetTextColor(c[1], c[2], c[3])
			end,
		})
		list:SetPoint("TOPLEFT", 0, -38)
		ns.rosterLogList = list
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "joinsleaves", group = "Officers", nav = "Joins and leaves", title = "Joins and leaves",
		build = Build, refresh = Refresh,
	}
end

-- Follow-ups: the officers' to-do list, one line per player, newest first. Written from a right-click
-- on a player; a click here changes it or marks it done.

do
	local list, foot

	local function Refresh()
		local rows = {}
		for _, f in ipairs(Store.FollowUps()) do
			rows[#rows + 1] = {
				name = f.name, player = f.name, what = f.x:gsub("%s*\n%s*", "  "),
				when = f.at and date("%d %b %H:%M", f.at) or "", by = f.by or "",
				hint = f.x .. (f.by and ("\n\nFrom " .. f.by .. (f.at and (", " .. (date("%a %d %b %H:%M", f.at) or "")) or "")) or "")
					.. "\n\nClick to change it or mark it done. Right-click for the secret note too.",
			}
		end
		list:SetData(rows)
		foot:SetText(#rows == 0 and "" or (#rows == 1 and "1 player to follow up." or (#rows .. " players to follow up.")))
	end

	local function Build(page)
		local about = UI.Note(page, "Right-click a player on the raid team page to add one. Every officer sees the same list.", C.sec)
		about:SetPoint("TOPLEFT", PAD + 4, -14)
		foot = UI.Note(page, "")
		foot:SetPoint("TOPRIGHT", -PAD - 4, -14)
		list = UI.Table(page, W, H - 38, {
			{ key = "when", title = "Added", w = 96, color = C.sec },
			{ key = "cls", title = "", w = 16, class = true },
			{ key = "player", title = "Name", w = 150 },
			{ key = "what", title = "Follow up" },
			{ key = "by", title = "By", w = 140, font = "small", color = C.muted },
		}, 26, {
			own = true, empty = "Nothing to follow up. Right-click a player on the raid team page to add something.",
			fill = function(row, d)
				local m = ns.roster[d.name]
				local r, g, b = UI.ClassRGB(m and m.classFile)
				row.cells.player:SetTextColor(r, g, b)
			end,
			onClick = function(d, button)
				if button == "RightButton" then return PlayerNotes.Open(list, d.name) end
				PlayerNotes.FollowUp(d.name)
			end,
		})
		list:SetPoint("TOPLEFT", 0, -38)
		ns.followUpList = list
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "followups", group = "Officers", nav = "Follow-ups", title = "Follow-ups",
		build = Build, refresh = Refresh,
	}
end

-- Plan raid nights

do
	local list, form, attendance
	local picked, draft

	local function NewDraft()
		local t = date("*t", time())
		t.hour, t.min, t.sec = 20, 0, 0
		local g = ns.G()
		local team = g and Store.Team()
		-- Default sign-ups from the last raid night planned
		local last
		for _, past in ipairs({ true, false }) do
			for _, e in ipairs(Share.Events(past)) do
				if not last or e.at > last.at then last = e end
			end
		end
		-- The same hour tomorrow, also across a daylight saving change
		local at = ns.AddDays(time(t), 1)
		return { at = at, to = at + 3 * 3600, ns = last ~= nil and last.ns == true, name = team and team.raid or "Barrow Deeps", note = "" }
	end

	local function Move(at)
		draft.to = draft.to + (at - draft.at)
		draft.at = at
	end

	local function Load(event)
		picked = event and event.id or nil
		draft = event and { at = event.at, to = event.to or event.at + 3 * 3600, ns = event.ns == true, name = event.name, note = event.note or "" } or NewDraft()
		form.name:SetText(draft.name)
		form.note:SetText(draft.note)
	end

	local function Refresh()
		local rows = {}
		for _, past in ipairs({ false, true }) do
			for _, e in ipairs(Share.Events(past)) do
				local c = ns.Counts(e.id)
				rows[#rows + 1] = { id = e.id, when = ns.When(e.at, e.to), whenSub = e.name .. (past and "  (past)" or ""), past = past,
					answers = e.ns and "No sign-ups" or (c.yes .. " / " .. c.maybe .. " / " .. c.no),
					answersSub = not e.ns and c.unsure > 0 and (c.unsure .. " unconfirmed") or "" }
			end
		end
		list:SetData(rows)
		if not draft then Load(nil) end
		local event = picked and Share.Event(picked)
		if picked and not event then Load(nil) end
		form.title:SetText(event and "Change raid night" or "New raid night")
		form.day:SetDay(draft.at)
		form.time.text:SetText(date("%H:%M", draft.at))
		form.to.text:SetText(date("%H:%M", draft.to))
		if form.signup then
			form.signup:Relabel()
		else
			UI.Lit(form.signs, not draft.ns)
			UI.Lit(form.noSigns, draft.ns)
		end
		form.save.text:SetText(event and "Save changes" or "Add raid night")
		form.delete:SetShown(event ~= nil)
		attendance:SetShown(event ~= nil)
		if event then
			local _, grouped = ns.Group()
			attendance.record:SetOn(grouped)
			attendance.state:SetText(event.came and (#event.came .. " players recorded as there.") or "Attendance has not been recorded for this raid night.")
		end
	end

	local function Build(page)
		local listW = 300
		local new = UI.Button(page, "New raid night", 130, 22, "primary")
		new:SetPoint("TOPLEFT", PAD, -9)
		new:SetScript("OnClick", function()
			Load(nil)
			UI.Refresh()
		end)
		list = UI.Table(page, listW, H - 38, {
			{ key = "when", title = "When", sub = true },
			{ key = "answers", title = "Yes / maybe / no", w = 100, color = C.sec, sub = true },
		}, 32, {
			empty = "No raid nights yet. Add the first one on the right.",
			selected = function(d) return d.id == picked end,
			onClick = function(d)
				Load(Share.Event(d.id))
				UI.Refresh()
			end,
			fill = function(row, d) row:SetAlpha(d.past and 0.6 or 1) end,
		})
		list:SetPoint("TOPLEFT", 0, -38)
		local edge = UI.Line(page)
		edge:SetWidth(1)
		edge:SetPoint("TOPLEFT", listW, 0)
		edge:SetPoint("BOTTOMLEFT", listW, 0)

		local formW = W - listW - PAD * 2
		local formH = 250
		form = UI.Card(page, nil, formW, formH)
		form:SetPoint("TOPLEFT", listW + PAD, -8)
		form.title = UI.Text(form, "title", C.accent)
		form.title:SetPoint("TOPLEFT", 14, -10)
		Field(form, "Raid", 14, -36)
		form.name = UI.Edit(form, formW - 34, 22, "Barrow Deeps")
		form.name:SetPoint("TOPLEFT", 18, -50)
		form.name:SetMaxLetters(40)
		form.name:HookScript("OnTextChanged", function(self) if draft then draft.name = self:GetText() end end)
		Field(form, "Day", 14, -80)
		form.day = UI.DayPicker(form, 140, function(year, month, day)
			local t = date("*t", draft.at)
			t.year, t.month, t.day, t.isdst = year, month, day, nil
			Move(time(t))
			UI.Refresh()
		end)
		form.day:SetPoint("TOPLEFT", 16, -95)
		Field(form, "Start (local time)", 168, -80)
		form.time = UI.Stepper(form, 120, function(step)
			Move(draft.at + step * 1800)
			UI.Refresh()
		end)
		form.time:SetPoint("TOPLEFT", 166, -94)
		Field(form, "End", 302, -80)
		form.to = UI.Stepper(form, 120, function(step)
			draft.to = math.max(draft.at + 1800, math.min(draft.at + 12 * 3600, draft.to + step * 1800))
			UI.Refresh()
		end)
		form.to:SetPoint("TOPLEFT", 300, -94)
		Field(form, "Note for the guild", 14, -126)
		form.note = UI.Edit(form, formW - 34, 22, "Invites 15 minutes before, bring consumables ...")
		form.note:SetPoint("TOPLEFT", 18, -140)
		form.note:SetMaxLetters(200)
		form.note:HookScript("OnTextChanged", function(self) if draft then draft.note = self:GetText() end end)
		-- Off means only the night is announced: the guild may sign up elsewhere
		Field(form, "Sign-ups", 14, -172)
		-- Picked for a raid night already planned, it is saved at once
		local function Signs(off)
			draft.ns = off
			if picked then Share.SaveEvent(picked, draft.at, draft.name, draft.note, draft.to, draft.ns) end
			UI.Refresh()
		end
		form.signup = UI.Dropdown(form, 170, function(root)
			root:CreateRadio("In the addon", function() return not draft.ns end, function() Signs(false) end)
			root:CreateRadio("No sign-ups", function() return draft.ns == true end, function() Signs(true) end)
		end, function() return draft and draft.ns and "No sign-ups" or "In the addon" end)
		if form.signup then
			form.signup:SetPoint("TOPLEFT", 16, -187)
		else
			form.signs = UI.Button(form, "In the addon", 110, 22, "chip")
			form.signs:SetPoint("TOPLEFT", 16, -187)
			form.signs:SetScript("OnClick", function() Signs(false) end)
			form.noSigns = UI.Button(form, "No sign-ups", 110, 22, "chip")
			form.noSigns:SetPoint("TOPLEFT", 132, -187)
			form.noSigns:SetScript("OnClick", function() Signs(true) end)
		end
		form.save = UI.Button(form, "", 150, 24, "primary")
		form.save:SetPoint("BOTTOMLEFT", 14, 10)
		form.save:SetScript("OnClick", function()
			local id = Share.SaveEvent(picked, draft.at, draft.name, draft.note, draft.to, draft.ns)
			if id then picked = id end
		end)
		form.delete = UI.Button(form, "Remove raid night", 150, 24, "ghost")
		form.delete:SetPoint("BOTTOMRIGHT", -14, 10)
		form.delete:SetScript("OnClick", function()
			if picked then Share.RemoveEvent(picked) end
			Load(nil)
		end)

		attendance = UI.Card(page, "Attendance", formW, H - 16 - formH - 8)
		attendance:SetPoint("TOPLEFT", form, "BOTTOMLEFT", 0, -8)
		attendance.title:SetPoint("TOPLEFT", 14, -9)
		attendance.state = UI.Text(attendance, "body")
		attendance.state:SetPoint("TOPLEFT", 14, -30)
		attendance.record = UI.Button(attendance, "Record who is in the raid now", 230, 24)
		attendance.record:SetPoint("BOTTOMLEFT", 14, 10)
		attendance.record:SetScript("OnClick", function() if picked then Share.RecordAttendance(picked) end end)
		UI.Tip(attendance.record, "Record attendance", "Everyone in your raid group right now counts as having been there. Press it again later in the raid to add latecomers.")
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "plan", group = "Officers", nav = "Raid nights", title = "Plan raid nights", build = Build, refresh = Refresh,
	}
end

-- Notices

do
	local list, title, text, alertChip
	local asAlert, version = false, {}

	-- By the last hello heard from each member
	local function Older(wanted)
		local g, n = ns.G(), 0
		for name, peer in pairs(g and g.peers or {}) do
			if ns.roster[name] and ns.VersionOlder(peer.v, wanted) then n = n + 1 end
		end
		return n
	end

	local function Refresh()
		local rows = {}
		for _, n in ipairs(Share.Notices()) do
			rows[#rows + 1] = { id = n.id, title = n.title, titleSub = (n.al and "Alert, " or "") .. n.by .. ", " .. UI.Ago(n.at) }
		end
		list:SetData(rows)
		UI.Lit(alertChip, asAlert)
		alertChip.text:SetText(asAlert and "Alert: on" or "Alert: off")
		-- This officer's own version, or the one another officer asked for
		local wanted = Store.Opt("mv")
		local asking = type(wanted) == "string" and wanted ~= ""
		local mine = ns.VersionDay(ns.VERSION) ~= nil
		local raise = asking and mine and ns.VersionOlder(wanted, ns.VERSION)
		version.stop = asking and not raise
		version.button.text:SetText(version.stop and "Stop asking" or "Ask to update")
		version.button:SetOn(asking or mine)
		if asking then
			local n = Older(wanted)
			version.note:SetText(("Asking for %s or newer. %s. Whoever runs an older one sees it on Home until they update.")
				:format(wanted, n == 0 and "Nobody heard from runs an older version" or n == 1 and "1 member runs an older version" or (n .. " members run an older version")))
		else
			local n = mine and Older(ns.VERSION) or 0
			version.note:SetText(mine and ("Not asking. %s than yours (%s).")
				:format(n == 0 and "Nobody heard from runs an older version" or n == 1 and "1 member runs an older version" or (n .. " members run an older version"), ns.VERSION)
				or "This copy of the addon has no version number to ask for.")
		end
	end

	local function Build(page)
		local listW = 300
		local formW, formH = W - listW - PAD * 2, 250
		local form = UI.Card(page, nil, formW, formH)
		form:SetPoint("TOPLEFT", listW + PAD, -8)
		local head = UI.Text(form, "title", C.accent)
		head:SetPoint("TOPLEFT", 14, -10)
		head:SetText("New notice")
		Field(form, "Headline", 14, -36)
		title = UI.Edit(form, formW - 34, 22, "Raid starts 20:00 on Wednesday")
		title:SetPoint("TOPLEFT", 18, -50)
		title:SetMaxLetters(60)
		Field(form, "Text", 14, -80)
		text = UI.TextArea(form, formW - 28, 110, "What the guild should know", 300)
		text:SetPoint("TOPLEFT", 14, -94)
		local post = UI.Button(form, "Post notice", 130, 24, "primary")
		post:SetPoint("BOTTOMLEFT", 14, 10)
		post:SetScript("OnClick", function()
			if Share.PostNotice(title:GetText(), text:GetText(), asAlert) then
				title:SetText("")
				text:SetText("")
				title:ClearFocus()
				text:ClearFocus()
				asAlert = false
				UI.Refresh()
			else
				ns.Print("A notice needs a headline.")
			end
		end)
		-- Posted as an alert, every member's addon shows it once
		alertChip = UI.Button(form, "Alert: off", 110, 24, "chip")
		alertChip:SetPoint("LEFT", post, "RIGHT", 8, 0)
		alertChip:SetScript("OnClick", function()
			asAlert = not asAlert
			UI.Refresh()
		end)
		UI.Tip(alertChip, "Post it as an alert", "Every member with the addon gets it once in a box, with a sound, when they are next online. Without it the notice waits on the Home page.")

		local ask = UI.Card(page, nil, formW, 104)
		ask:SetPoint("TOPLEFT", listW + PAD, -8 - formH - 10)
		local askHead = UI.Text(ask, "title", C.accent)
		askHead:SetPoint("TOPLEFT", 14, -10)
		askHead:SetText("Addon version")
		version.note = UI.Note(ask, "")
		version.note:SetPoint("TOPLEFT", 14, -34)
		version.note:SetWidth(formW - 28)
		version.button = UI.Button(ask, "Ask to update", 130, 24)
		version.button:SetPoint("BOTTOMLEFT", 14, 10)
		version.button:SetScript("OnClick", function()
			Store.SetOpt("mv", not version.stop and ns.VERSION or nil)
		end)
		UI.Tip(version.button, "Ask every member to update", "Whoever runs an older version than yours sees it on Home until they update. It reaches them without their updating first, from the version that knows of it on.")

		list = UI.Table(page, listW, H, {
			{ key = "title", title = "Posted notices", sub = true },
			{ key = "remove", title = "", w = 70 },
		}, 32, {
			empty = "No notices posted.",
			build = function(row)
				row.remove = UI.Button(row, "Remove", 66, 22, "ghost")
				row.remove:SetPoint("RIGHT", -12, 0)
				row.remove:SetScript("OnClick", function() Share.RemoveNotice(row.data.id) end)
			end,
		})
		list:SetPoint("TOPLEFT", 0, 0)
		local edge = UI.Line(page)
		edge:SetWidth(1)
		edge:SetPoint("TOPLEFT", listW, 0)
		edge:SetPoint("BOTTOMLEFT", listW, 0)
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "notices", group = "Officers", title = "Notices",
		build = Build, refresh = Refresh,
	}
	ns.noticeForm = { version = version, alert = function() return alertChip end }
end

-- Make a poll

do
	local list, question, length
	local options, days = {}, 3

	local function Refresh()
		local rows = {}
		for _, poll in ipairs(Share.Polls()) do
			local _, total, unsure = Share.Tally(poll.id)
			rows[#rows + 1] = { id = poll.id, q = poll.q, qSub = (poll.ends > ns.Now() and "Open" or "Closed") .. ", " .. total .. (total == 1 and " vote" or " votes")
				.. (unsure > 0 and (", " .. unsure .. " unconfirmed") or "") .. ", by " .. poll.by }
		end
		list:SetData(rows)
		length.text:SetText(days == 1 and "1 day" or (days .. " days"))
	end

	local function Build(page)
		local listW = 300
		local formW, formH = W - listW - PAD * 2, 278
		local form = UI.Card(page, nil, formW, formH)
		form:SetPoint("TOPLEFT", listW + PAD, -8)
		local head = UI.Text(form, "title", C.accent)
		head:SetPoint("TOPLEFT", 14, -10)
		head:SetText("New poll")
		Field(form, "Question", 14, -36)
		question = UI.Edit(form, formW - 34, 22, "Which raid night suits you best?")
		question:SetPoint("TOPLEFT", 18, -50)
		question:SetMaxLetters(120)
		Field(form, "Answers (two or more)", 14, -80)
		for i = 1, 5 do
			local edit = UI.Edit(form, formW - 34, 22, i <= 2 and ("Answer " .. i) or ("Answer " .. i .. " (optional)"))
			edit:SetPoint("TOPLEFT", 18, -94 - (i - 1) * 26)
			edit:SetMaxLetters(40)
			options[i] = edit
		end
		Field(form, "Open for", 14, -228)
		length = UI.Stepper(form, 150, function(step)
			days = math.max(1, math.min(14, days + step))
			UI.Refresh()
		end)
		length:SetPoint("BOTTOMLEFT", 14, 10)
		local create = UI.Button(form, "Ask the guild", 130, 24, "primary")
		create:SetPoint("BOTTOMRIGHT", -14, 10)
		create:SetScript("OnClick", function()
			local answers = {}
			for i, edit in ipairs(options) do answers[i] = edit:GetText() end
			if Share.CreatePoll(question:GetText(), answers, days) then
				question:SetText("")
				question:ClearFocus()
				for _, edit in ipairs(options) do
					edit:SetText("")
					edit:ClearFocus()
				end
			else
				ns.Print("A poll needs a question and at least two answers.")
			end
		end)

		list = UI.Table(page, listW, H, {
			{ key = "q", title = "Polls", sub = true },
			{ key = "remove", title = "", w = 70 },
		}, 32, {
			empty = "No polls yet.",
			build = function(row)
				row.remove = UI.Button(row, "Remove", 66, 22, "ghost")
				row.remove:SetPoint("RIGHT", -12, 0)
				row.remove:SetScript("OnClick", function() Share.RemovePoll(row.data.id) end)
			end,
		})
		list:SetPoint("TOPLEFT", 0, 0)
		local edge = UI.Line(page)
		edge:SetWidth(1)
		edge:SetPoint("TOPLEFT", listW, 0)
		edge:SetPoint("BOTTOMLEFT", listW, 0)
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "makepoll", group = "Officers", nav = "Polls", title = "Make a poll",
		build = Build, refresh = Refresh,
	}
end

-- One setting row, used by the personal settings
local ROW_H = 60

local function SettingRow(page, x, y, width, title, onClick)
	local name = UI.Text(page, "bold")
	name:SetPoint("TOPLEFT", x, y)
	name:SetText(title)
	local note = UI.Note(page, "")
	note:SetPoint("TOPLEFT", x, y - 17)
	note:SetWidth(width - 140)
	local button = UI.Button(page, "", 126, 22)
	button:SetPoint("TOPLEFT", x + width - 126, y - 2)
	button:SetScript("OnClick", onClick)
	local rule = UI.Line(page)
	rule:SetHeight(1)
	rule:SetPoint("TOPLEFT", x, y - ROW_H + 8)
	rule:SetWidth(width)
	return { button = button, note = note }
end

-- The lock, the lock time and the loot rules: over any member's wishlist, and under soft reserve over
-- the guild's reserves. One lock serves both: a guild uses one system at a time.
local function LockBlock()
	local rows, when, rules = { lock = {}, at = {}, tie = {}, first = {} }, nil, nil
	local TOP = 178

	local function NextHalfHour()
		return math.ceil((ns.Now() + 1800) / 1800) * 1800
	end

	local function Refresh()
		if not rows.at.button then return end
		local g = ns.G()
		local set, locked = Store.LockAt(), Store.Locked()
		local sr = Store.System() == "sr"
		local word = Store.ListWord()
		rows.lock.name:SetText(sr and "Reserve lock" or "Wishlist lock")
		if not when or (when ~= set and when <= ns.Now()) then when = set or NextHalfHour() end
		rows.at.day.text:SetText(date("%a %d %b", when))
		rows.at.time.text:SetText(date("%H:%M", when))
		rows.at.button.text:SetText(set == when and "Clear" or "Set lock time")
		rows.at.button:SetOn(not locked)
		rows.at.note:SetText(locked and "" or set and ("Locks %s"):format(date("%a %d %b %H:%M", set)) or "No lock time")
		rows.lock.button.text:SetText((g and g.settings.lock and "Unlock " or "Lock ") .. word)
		local seal = Store.SealInfo()
		-- Before a lock: whether lists could reach the officers, per the addon's whisper to itself
		local carried, code = ns.Comm.Whispers()
		local note = "Not locked. " .. (carried == true and "Whispers between addons work here: locked lists can reach the officers."
			or carried == false and ("The game carries no whispers between addons here%s: locked lists could not reach the officers."):format(code and (" (answer " .. code .. ")") or "")
			or "Whispers between addons are being tested.")
		if seal then
			note = ("Locked by %s, %s. %d list%s sealed, %d here%s.%s %s"):format(seal.by or "an officer", date("%d %b %H:%M", seal.at),
				seal.lists, seal.lists == 1 and "" or "s", seal.held, seal.late > 0 and (", %d to take in"):format(seal.late) or "",
				seal.eby and (" Changed by " .. seal.eby .. ".") or "",
				ns.Comm.Whispers() == false and "No list can arrive: the game carries no private addon messages here." or ("Seal " .. seal.code .. "."))
		elseif Store.Unsealed() then
			note = ("Locked by %s with an older version of the addon: nothing is sealed yet. This addon seals the lists in a few minutes."):format(g.settings.by or "an officer")
		elseif g and g.settings.lock then
			note = "Locked by " .. (g.settings.by or "an officer") .. ". Nobody can change their wishlist until it is unlocked."
		end
		if sr then
			local _, plus = Store.SoftRules()
			note = locked and ("Locked by %s, %s. Reserves changed after that do not count.%s"):format(g.settings.by or "an officer", date("%d %b %H:%M", Store.LockedSince() or ns.Now()),
				plus > 0 and " SR+ points are given as you award reserved items." or "")
				or "Not locked. Members can change their reserves until you lock them."
		end
		rows.lock.note:SetText(note)
		local roll = Store.Opt("tie") ~= "loot"
		rows.tie.text:SetText(roll and "Same number: /roll 100" or "Same number: least loot")
		rows.tie:SetShown(Store.System() == "wish")
		local lines = {}
		if sr then
			-- The whole rules are on How loot works; here what the settings make of them
			local n, plus, cap = Store.SoftRules()
			lines[1] = ("Up to %d reserve%s each, set under Officers, Settings. Reservers in the raid roll for a drop; one alone gets it. A drop nobody here reserved is an open roll."):format(n, n == 1 and "" or "s")
			lines[2] = plus > 0 and ("SR+: +%d on an item each time a reserver in the raid does not get it%s, added to their roll. The winner's points on it go."):format(plus, cap > 0 and (", up to +" .. cap) or "")
				or "Plain soft reserve: no SR+ points."
		else
			for i, line in ipairs(Store.Rules()) do lines[i] = i .. ". " .. line end
		end
		rules:SetText(table.concat(lines, "\n"))
	end

	local function Line(page, y, title, onClick)
		local name = UI.Text(page, "bold")
		name:SetPoint("TOPLEFT", 16, y)
		name:SetText(title)
		local note = UI.Note(page, "")
		note:SetPoint("TOPLEFT", 16, y - 17)
		note:SetWidth(W - 32 - 126 - 12 - 120 - 8 - 170 - 12)
		local button = UI.Button(page, "", 126, 22)
		button:SetPoint("TOPLEFT", W - 16 - 126, y - 2)
		button:SetScript("OnClick", onClick)
		return { button = button, note = note, name = name }
	end

	local function Build(page)
		rows.lock = Line(page, -10, "Wishlist lock", function()
			local ok, why = Store.SetLock(not Store.Locked())
			if ok == false and why then ns.Print(why) end
		end)
		rows.lock.note:SetWidth(W - 32 - 126 - 12)
		rows.at = Line(page, -50, "Lock time", function()
			local set = Store.LockAt()
			local ok, why = Store.SetLockAt(set ~= when and when or nil)
			if ok == false and why then ns.Print(why) end
		end)
		rows.at.day = UI.Stepper(page, 170, function(step)
			when = math.max(ns.AddDays(when, step), NextHalfHour() - 1800)
			UI.Refresh()
		end)
		rows.at.day:SetPoint("TOPLEFT", W - 16 - 126 - 12 - 120 - 8 - 170, -50)
		rows.at.time = UI.Stepper(page, 120, function(step)
			when = math.max(when + step * 1800, NextHalfHour() - 1800)
			UI.Refresh()
		end)
		rows.at.time:SetPoint("TOPLEFT", W - 16 - 126 - 12 - 120, -50)
		local rule = UI.Line(page)
		rule:SetHeight(1)
		rule:SetPoint("TOPLEFT", 16, -84)
		rule:SetWidth(W - 32)
		local head = UI.Text(page, "bold", C.accent)
		head:SetPoint("TOPLEFT", 16, -92)
		head:SetText("How loot is handed out")
		-- A change reaches every member's addon as it is made: nobody has to update
		rows.tie = UI.Button(page, "", 170, 20)
		rows.tie:SetPoint("TOPLEFT", W - 16 - 170, -88)
		rows.tie:SetScript("OnClick", function() Store.SetOpt("tie", Store.Opt("tie") == "loot" and "roll" or "loot") end)
		UI.Tip(rows.tie, "Several players on the same number", "/roll 100: all of them roll and the highest roll wins. Least loot: whoever has received the fewest items wins. Those level in that too roll.")
		rules = UI.Text(page, "small", C.sec)
		rules:SetPoint("TOPLEFT", 16, -112)
		rules:SetWidth(W - 32)
		rules:SetJustifyV("TOP")
		rules:SetSpacing(2)
		local edge = UI.Line(page)
		edge:SetHeight(1)
		edge:SetPoint("TOPLEFT", 0, -TOP + 1)
		edge:SetWidth(W)
	end

	return { height = TOP, build = Build, refresh = Refresh, rows = rows, rules = function() return rules end }
end

do
	local block = LockBlock()
	local page = ns.WishPage(true, block)
	page.hide, page.alt = function() return not Store.UsesWishlists() end, "reserves"
	ns.Pages[#ns.Pages + 1] = page
	ns.lockRows = block.rows
	ns.lockRules = block.rules
end

-- Guild wishlists, team by team. Officers only: a member who saw who wants what could pick
-- which nights to come.
do
	local list
	local ICON, GAP = 24, 3

	local function Icon(id)
		local _, _, _, icon = ns.Item(id)
		return icon
	end

	local function Strip(name)
		local out = {}
		for place, id in ipairs(Store.List(name)) do
			local got = Store.Got(name, id)
			out[#out + 1] = { id = id, prio = not got and place or nil, got = got }
		end
		return out
	end

	-- Why a list is missing: nothing locked, the addon too old to hand it over, or not online
	-- with an officer since the lock
	local function Why(name)
		local seal = Store.SealInfo()
		if not seal then return Store.Unsealed() and "Locked, not sealed yet" or "Shown when the wishlists are locked" end
		local g = ns.G()
		local peer = g and g.peers[name]
		if peer and ns.VersionOlder(peer.v, ns.PRIVATE_SINCE) then return ("Old addon (%s): has to update before it can be sent"):format(peer.v) end
		return "Not received yet: sent when this member is online"
	end

	local function Refresh()
		local rows, placed = {}, {}
		local late, seal = Store.Late(), Store.SealInfo()
		local function Add(name, sub)
			local items = Strip(name)
			local count = Store.Count(name)
			-- A list that is not the sealed one waits here, to be taken into the lock or left out
			local waits = #items == 0 and late[name] or nil
			if waits then
				for i, id in ipairs(waits.items) do items[i] = { id = id, late = true } end
				count = #waits.items
			end
			rows[#rows + 1] = {
				name = name, player = name, playerSub = sub, items = items, waits = waits,
				after = waits and seal and waits.t > seal.at or nil,
				n = waits and "Late" or count == 0 and "Empty" or count == 1 and "1 item" or (count .. " items"),
				hidden = #items == 0 and count > 0, why = #items == 0 and count > 0 and Why(name) or "",
			}
		end
		for _, team in ipairs((Store.Teams())) do
			local head = { heading = team.name, filled = 0 }
			rows[#rows + 1] = head
			for at, row in ipairs(team.rows or {}) do
				if row.p and not placed[row.p] then
					placed[row.p] = true
					head.filled = head.filled + 1
					local spec = Store.RowSpec(row)
					Add(row.p, ("%s  %s"):format(("10 man %d"):format(math.ceil(at / 10)), spec and spec ~= "" and spec or row.r or ""))
				end
			end
			head.headingNote = head.filled == 1 and "1 raider" or (head.filled .. " raiders")
		end
		local others = {}
		for name in pairs(Store.Wishers()) do
			if not placed[name] and (Store.Count(name) > 0 or late[name]) then others[#others + 1] = name end
		end
		table.sort(others)
		if #others > 0 then
			rows[#rows + 1] = { heading = "Not on a team", headingNote = #others == 1 and "1 member" or (#others .. " members") }
			for _, name in ipairs(others) do
				local m = ns.roster[name]
				Add(name, m and m.class or "")
			end
		end
		list:SetData(rows)
	end

	local function Build(page)
		list = UI.Table(page, W, H, {
			{ key = "cls", w = 16, class = true },
			{ key = "player", title = "Player", w = 150, sub = true },
			{ key = "items", title = "Wishlist" },
			{ key = "n", title = "", w = 62, align = "RIGHT", font = "small", color = C.muted },
			{ key = "edit", title = "", w = 112 },
		}, 34, {
			empty = "No raid team yet.",
			build = function(row)
				local x, width = row.xs.items, row.widths.items
				row.slots = {}
				local fit = math.max(1, math.floor((width + GAP) / (ICON + GAP)))
				for i = 1, fit do
					local slot = CreateFrame("Button", nil, row)
					slot:SetSize(ICON, ICON)
					slot:SetPoint("LEFT", x + (i - 1) * (ICON + GAP), 0)
					slot.tex = slot:CreateTexture(nil, "ARTWORK")
					slot.tex:SetAllPoints()
					slot.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
					slot.num = UI.Text(slot, "small", C.amber)
					slot.num:SetPoint("BOTTOMRIGHT", 1, -1)
					slot:SetScript("OnEnter", function(self)
						if not self.id then return end
						GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
						ns.ItemTip(GameTooltip, self.id)
						if self.prio then GameTooltip:AddLine(("Number %d"):format(self.prio), C.amber[1], C.amber[2], C.amber[3])
						elseif self.got then GameTooltip:AddLine("Received", C.muted[1], C.muted[2], C.muted[3])
						elseif self.late then GameTooltip:AddLine("Not in the lock yet", C.amber[1], C.amber[2], C.amber[3]) end
						GameTooltip:Show()
					end)
					slot:SetScript("OnLeave", GameTooltip_Hide)
					row.slots[i] = slot
				end
				row.more = UI.Text(row, "small", C.muted)
				row.more:SetPoint("LEFT", x + (fit - 1) * (ICON + GAP), 0)
				row.edit = UI.Button(row, "Edit", 52, 22)
				row.edit:SetPoint("RIGHT", -12, 0)
				row.edit:SetScript("OnClick", function()
					ns.wishTarget = row.data.name
					UI.Open("wishes")
				end)
				UI.Tip(row.edit, "Change this member's wishlist")
				row.leave = UI.Button(row, "Leave", 52, 22)
				row.leave:SetPoint("RIGHT", -12, 0)
				row.leave:SetScript("OnClick", function()
					local name = row.data.name
					UI.Confirm(("Leave %s's wishlist out?"):format(name), "This member then has no wishlist under this lock. An officer can still write one for them.", "Leave it out", function() Store.LeaveLate(name) end)
				end)
				UI.Tip(row.leave, "Leave it out of the lock", "This member then has no wishlist under this lock.")
				row.take = UI.Button(row, "Take", 52, 22)
				row.take:SetPoint("RIGHT", row.leave, "LEFT", -4, 0)
				row.take:SetScript("OnClick", function() Store.TakeLate(row.data.name) end)
				UI.Tip(row.take, "Take it into the lock", "Not the list that was sealed: the member changed it at a time the officers had not heard of when the lists were locked. Taken in, it is this member's wishlist.")
			end,
			fill = function(row, d)
				local items, slots = d.items or {}, row.slots
				local room = #items > #slots and #slots - 1 or #slots
				for i, slot in ipairs(slots) do
					local item = i <= room and items[i] or nil
					slot:SetShown(item ~= nil)
					if item then
						slot.id, slot.prio, slot.got, slot.late = item.id, item.prio, item.got, item.late
						slot.tex:SetTexture(Icon(item.id) or 134400)
						slot.tex:SetDesaturated(item.got == true)
						slot:SetAlpha(item.got and 0.45 or item.late and 0.6 or 1)
						slot.num:SetText(item.prio and tostring(item.prio) or "")
					else
						slot.id = nil
					end
				end
				row.more:SetText(#items > room and ("+%d"):format(#items - room) or "")
				row.cells.items:SetText(d.hidden and d.why or "")
				row.cells.player:SetTextColor(ns.ClassColor(d.name))
				local waits = d.waits ~= nil
				row.edit:SetShown(d.name ~= nil and not waits)
				row.take:SetShown(waits)
				row.leave:SetShown(waits)
				local tone = d.after and C.bad or waits and C.amber or C.muted
				row.cells.n:SetTextColor(tone[1], tone[2], tone[3])
				row.cells.n:SetText(d.after and "After lock" or d.n)
			end,
			headingFill = function(row)
				for _, slot in ipairs(row.slots) do slot:Hide() slot.id = nil end
				row.more:SetText("")
				row.edit:Hide()
				row.take:Hide()
				row.leave:Hide()
			end,
		})
		list:SetPoint("TOPLEFT")
		ns.guildWish = list
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "guildwish", group = "Officers", nav = "Guild wishlists", title = "Guild wishlists",
		build = Build, refresh = Refresh, alt = "reserves",
		hide = function() return not Store.UsesWishlists() end,
	}
end

-- Soft reserves, team by team, with the lock over them. Officers set a member's SR+ points by hand here;
-- awards set them by themselves.
do
	local block, list = LockBlock(), nil

	local function Icon(id)
		local _, _, _, icon = ns.Item(id)
		return icon
	end

	local function Refresh()
		block.refresh()
		local _, plus = Store.SoftRules()
		local all, rows, placed = ns.Reserve.All(), {}, {}
		local function Add(name, sub)
			local entries = all[name]
			if not entries then
				rows[#rows + 1] = { name = name, owner = name, player = name, playerSub = sub, icon = "", item = "", what = "Nothing reserved", pts = "", none = true }
				return
			end
			for k, e in ipairs(entries) do
				local p = ns.Reserve.Points(name, e.id)
				rows[#rows + 1] = {
					name = k == 1 and name or nil, owner = name, player = k == 1 and name or "", playerSub = k == 1 and sub or "", id = e.id, tip = e.id, icon = Icon(e.id), item = ns.ItemText(e.id),
					what = e.used and "Won: used up" or e.over and "Over the number" or e.after and "Changed after the lock" or e.unsure and "Unconfirmed" or "Counts",
					pts = plus > 0 and (p > 0 and ("+" .. p) or "0") or "", points = p, off = e.used or e.over or e.after or e.unsure,
				}
			end
		end
		for _, team in ipairs((Store.Teams())) do
			local head = { heading = team.name, filled = 0, done = 0 }
			rows[#rows + 1] = head
			for at, row in ipairs(team.rows or {}) do
				if row.p and not placed[row.p] then
					placed[row.p] = true
					head.filled = head.filled + 1
					if all[row.p] then head.done = head.done + 1 end
					local spec = Store.RowSpec(row)
					Add(row.p, ("%s  %s"):format(("10 man %d"):format(math.ceil(at / 10)), spec and spec ~= "" and spec or row.r or ""))
				end
			end
			head.headingNote = ("%d of %d reserved"):format(head.done, head.filled)
		end
		local others = {}
		for name in pairs(all) do
			if not placed[name] then others[#others + 1] = name end
		end
		table.sort(others)
		if #others > 0 then
			rows[#rows + 1] = { heading = "Not on a team", headingNote = #others == 1 and "1 member" or (#others .. " members") }
			for _, name in ipairs(others) do
				local m = ns.roster[name]
				Add(name, m and m.class or "")
			end
		end
		list.plus = plus
		list:SetData(rows)
	end

	local function Step(d, way)
		local _, plus = Store.SoftRules()
		if not d or not d.id then return end
		if not ns.Reserve.SetPoints(d.owner, d.id, math.max(0, d.points + way * math.max(plus, 1))) then ns.Print("Only officers can change SR+ points.") end
	end

	local function Build(page)
		block.build(page)
		list = UI.Table(page, W, H - block.height, {
			{ key = "cls", w = 16, class = true },
			{ key = "player", title = "Player", w = 150, sub = true },
			{ key = "icon", w = 24, icon = true },
			{ key = "item", title = "Reserve" },
			{ key = "what", title = "", w = 130, font = "small", color = C.sec },
			{ key = "pts", title = "SR+", w = 34, align = "RIGHT", font = "rank", color = C.amber },
			{ key = "edit", title = "", w = 56 },
		}, 30, {
			empty = "Nobody has reserved anything yet.",
			build = function(row)
				row.less = UI.Button(row, "-", 24, 20)
				row.less:SetPoint("RIGHT", -40, 0)
				row.less:SetScript("OnClick", function() Step(row.data, -1) end)
				row.more = UI.Button(row, "+", 24, 20)
				row.more:SetPoint("RIGHT", -12, 0)
				row.more:SetScript("OnClick", function() Step(row.data, 1) end)
				UI.Tip(row.more, "More SR+ points", "Adds one step of SR+ points to this reserve.")
				UI.Tip(row.less, "Fewer SR+ points", "Takes one step of SR+ points off this reserve.")
			end,
			fill = function(row, d)
				local editable = list.plus > 0 and d.id ~= nil and not d.heading
				row.more:SetShown(editable)
				row.less:SetShown(editable)
				if editable then row.less:SetOn(d.points > 0) end
				if d.owner then row.cells.player:SetTextColor(ns.ClassColor(d.owner)) end
				row:SetAlpha((d.off or d.none) and 0.55 or 1)
			end,
			headingFill = function(row)
				row.more:Hide()
				row.less:Hide()
			end,
		})
		list:SetPoint("TOPLEFT", 0, -block.height)
		ns.reserveRows = { list = list, step = Step, lock = block.rows }
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "reserves", group = "Officers", nav = "Soft reserves", title = "Soft reserves", alt = "guildwish",
		hide = function() return Store.System() ~= "sr" end,
		build = Build, refresh = Refresh,
	}
	ns.Pages[#ns.Pages + 1] = ns.RaidBoard
end

-- Officers: Raid guide
-- Saved changes reach the whole guild.

do
	local Guide = ns.Guide
	local pick, form, boss, list
	local sizeChips, spots, raidChips = {}, {}, {}
	local picked, pickedBoss, loadedRaid, loadedBoss
	local NEW = "\001new"

	local function Raid()
		if picked == NEW then return nil end
		local raids = Guide.Raids()
		for _, raid in ipairs(raids) do
			if raid.id == picked then return raid end
		end
		picked = raids[1] and raids[1].id or NEW
		return raids[1]
	end

	local function Boss(raid)
		for _, b in ipairs(raid and raid.b or {}) do
			if b.id == pickedBoss then return b end
		end
	end

	local function Number(edit)
		local v = tonumber((edit:GetText():gsub(",", ".")))
		return v
	end

	local function Whole(edit)
		local v = Number(edit)
		return v and v >= 1 and math.floor(v) or nil
	end

	-- Fields are read again only when another raid is picked or it was saved
	local function LoadRaid(raid)
		loadedRaid = raid and raid.id or NEW
		form.size = raid and raid.s or 10
		form.name:SetText(raid and raid.n or "")
		form.map:SetText(raid and (raid.mi and tostring(raid.mi) or raid.m) or "")
		for i, row in ipairs(spots) do
			local e = raid and raid.e and raid.e[i]
			row.zone:SetText(e and e.z or "")
			row.x:SetText(e and tostring(e.x) or "")
			row.y:SetText(e and tostring(e.y) or "")
			row.label:SetText(e and e.n or "")
		end
	end

	local FIELDS = { { "tk", "Tank" }, { "hl", "Healer" }, { "dp", "DPS" }, { "ab", "Abilities" } }

	local function LoadBoss(b)
		loadedBoss = b and b.id or NEW
		boss.name:SetText(b and b.n or "")
		boss.npc:SetText(b and b.npc and tostring(b.npc) or "")
		boss.display:SetText(b and b.d and tostring(b.d) or "")
		local items = {}
		for _, id in ipairs(b and b.it or {}) do items[#items + 1] = tostring(id) end
		boss.items:SetText(table.concat(items, ", "))
		for _, field in ipairs(FIELDS) do boss[field[1]]:SetText(b and b[field[1]] or "") end
	end

	local function SaveRaid()
		local raid = Raid()
		local entrances = {}
		for _, row in ipairs(spots) do
			local zone, x, y = row.zone:GetText():match("^%s*(.-)%s*$"), Number(row.x), Number(row.y)
			if zone ~= "" and x and y and x >= 0 and x <= 100 and y >= 0 and y <= 100 then
				entrances[#entrances + 1] = { z = zone, x = x, y = y, n = row.label:GetText() }
			end
		end
		local mapText = form.map:GetText():match("^%s*(.-)%s*$")
		local mapId = tonumber(mapText)
		local order = raid and raid.o or (#Guide.Raids() + 1)
		local id = Guide.SaveRaid(raid and raid.id or nil, { n = form.name:GetText(), s = form.size, o = order, e = entrances,
			m = not mapId and mapText ~= "" and mapText or nil, mi = mapId and mapId >= 1 and math.floor(mapId) or nil })
		if id then
			picked, loadedRaid = id, nil
			UI.Refresh()
		end
	end

	local function SaveBoss()
		local raid = Raid()
		if not raid then return end
		local b = Boss(raid)
		local fields = { o = b and b.o or (#raid.b + 1), n = boss.name:GetText(), npc = Whole(boss.npc), d = Whole(boss.display), it = boss.items:GetText() }
		for _, field in ipairs(FIELDS) do fields[field[1]] = boss[field[1]]:GetText() end
		local id = Guide.SaveBoss(raid.id, b and b.id or nil, fields)
		if id then
			pickedBoss, loadedBoss = id, nil
			UI.Refresh()
		end
	end

	local function Refresh()
		local raid = Raid()
		if pick then
			pcall(pick.GenerateMenu, pick)
			pick:Relabel()
		end
		for id, chip in pairs(raidChips) do UI.Lit(chip, id == picked) end
		if loadedRaid ~= (raid and raid.id or NEW) then LoadRaid(raid) end
		for size, chip in pairs(sizeChips) do UI.Lit(chip, size == form.size) end
		form.save.text:SetText(raid and "Save raid" or "Add raid")
		form.remove:SetShown(raid ~= nil)

		local rows = {}
		for i, b in ipairs(raid and raid.b or {}) do rows[#rows + 1] = { id = b.id, num = i, name = b.n } end
		list:SetData(rows)
		list:SetShown(raid ~= nil)
		list.tools:SetShown(raid ~= nil)
		local b = Boss(raid)
		if pickedBoss ~= NEW and not b then
			pickedBoss = raid and raid.b[1] and raid.b[1].id or NEW
			b = Boss(raid)
		end
		boss:SetShown(raid ~= nil)
		if loadedBoss ~= (b and b.id or NEW) then LoadBoss(b) end
		boss.title:SetText(b and b.n or "New boss")
		boss.save.text:SetText(b and "Save boss" or "Add boss")
		boss.remove:SetShown(b ~= nil)
		list.up:SetOn(b ~= nil and rows[1] ~= nil and rows[1].id ~= b.id)
		list.down:SetOn(b ~= nil and rows[#rows] ~= nil and rows[#rows].id ~= b.id)
	end

	local function Build(page)
		pick = UI.Dropdown(page, 260, function(root)
			for _, raid in ipairs(Guide.Raids()) do
				root:CreateRadio(Guide.Title(raid), function() return picked == raid.id end, function()
					picked, pickedBoss = raid.id, nil
					UI.Refresh()
				end)
			end
		end, function()
			local raid = Raid()
			return raid and Guide.Title(raid) or "New raid"
		end)
		if pick then
			pick:SetPoint("TOPLEFT", PAD, -6)
		else
			local x = PAD
			for _, raid in ipairs(Guide.Raids()) do
				local width = math.floor(24 + #raid.n * 6.4)
				local chip = UI.Button(page, raid.n, width, 22, "chip")
				chip:SetPoint("TOPLEFT", x, -8)
				chip:SetScript("OnClick", function()
					picked, pickedBoss = raid.id, nil
					UI.Refresh()
				end)
				raidChips[raid.id] = chip
				x = x + width + 6
			end
		end
		local new = UI.Button(page, "New raid", 110, 22, "primary")
		new:SetPoint("TOPRIGHT", -PAD, -8)
		new:SetScript("OnClick", function()
			picked, pickedBoss = NEW, NEW
			UI.Refresh()
		end)

		local leftW = 370
		form = CreateFrame("Frame", nil, page)
		form:SetPoint("TOPLEFT", PAD, -40)
		form:SetSize(leftW, 250)
		Field(form, "Name", 0, 0)
		form.name = UI.Edit(form, 220, 22, "Raid name")
		form.name:SetPoint("TOPLEFT", 4, -14)
		form.name:SetMaxLetters(Guide.NAME_MAX)
		Field(form, "Players", 236, 0)
		for i, size in ipairs(Guide.SIZES) do
			local chip = UI.Button(form, tostring(size), 40, 22, "chip")
			chip:SetPoint("TOPLEFT", 236 + (i - 1) * 44, -14)
			chip:SetScript("OnClick", function()
				form.size = size
				UI.Refresh()
			end)
			sizeChips[size] = chip
		end
		Field(form, "Map inside, name or number", 0, -44)
		form.map = UI.Edit(form, 220, 22, "As the raid's name")
		form.map:SetPoint("TOPLEFT", 4, -58)
		form.map:SetMaxLetters(60)
		Field(form, "Entrances: zone, x, y, label", 0, -88)
		for i = 1, 3 do
			local y = -102 - (i - 1) * 26
			local row = {}
			row.zone = UI.Edit(form, 120, 22, "Zone")
			row.zone:SetPoint("TOPLEFT", 4, y)
			row.zone:SetMaxLetters(40)
			row.x = UI.Edit(form, 42, 22, "x")
			row.x:SetPoint("TOPLEFT", 130, y)
			row.x:SetMaxLetters(6)
			row.y = UI.Edit(form, 42, 22, "y")
			row.y:SetPoint("TOPLEFT", 178, y)
			row.y:SetMaxLetters(6)
			row.label = UI.Edit(form, 90, 22, "Label")
			row.label:SetPoint("TOPLEFT", 226, y)
			row.label:SetMaxLetters(30)
			row.here = UI.Button(form, "Here", 44, 22)
			row.here:SetPoint("TOPLEFT", 322, y)
			row.here:SetScript("OnClick", function()
				if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetMapInfo and C_Map.GetPlayerMapPosition) then return end
				local map = C_Map.GetBestMapForUnit("player")
				local info = type(map) == "number" and C_Map.GetMapInfo(map)
				local ok, pos = pcall(C_Map.GetPlayerMapPosition, map, "player")
				if not (info and ok and pos and pos.GetXY) then return end
				local x, yy = pos:GetXY()
				row.zone:SetText(info.name or "")
				row.x:SetText(("%.1f"):format(x * 100))
				row.y:SetText(("%.1f"):format(yy * 100))
			end)
			spots[i] = row
		end
		form.save = UI.Button(form, "Save raid", 120, 24, "primary")
		form.save:SetPoint("TOPLEFT", 0, -186)
		form.save:SetScript("OnClick", SaveRaid)
		form.remove = UI.Button(form, "Remove raid", 120, 24, "ghost")
		form.remove:SetPoint("TOPLEFT", 128, -186)
		form.remove:SetScript("OnClick", function()
			local raid = Raid()
			if not raid then return end
			UI.Confirm("Remove " .. raid.n .. "?", "It goes from the raid guide for the whole guild.", "Remove", function()
				Guide.RemoveRaid(raid.id)
				picked, pickedBoss = nil, nil
				UI.Refresh()
			end)
		end)

		local listTop = 40 + 222
		list = UI.Table(page, leftW + PAD, H - listTop - 30, {
			{ key = "num", title = "", w = 18, align = "RIGHT", color = C.muted },
			{ key = "name", title = "Boss" },
		}, 20, {
			empty = "No bosses yet.",
			selected = function(d) return d.id == pickedBoss end,
			onClick = function(d)
				pickedBoss = d.id
				UI.Refresh()
			end,
		})
		list:SetPoint("TOPLEFT", 0, -listTop)
		list.tools = CreateFrame("Frame", nil, page)
		list.tools:SetSize(leftW, 24)
		list.tools:SetPoint("BOTTOMLEFT", PAD, 2)
		local add = UI.Button(list.tools, "Add boss", 100, 22)
		add:SetPoint("LEFT")
		add:SetScript("OnClick", function()
			pickedBoss = NEW
			UI.Refresh()
		end)
		list.up = UI.Button(list.tools, "Move up", 90, 22)
		list.up:SetPoint("LEFT", 106, 0)
		list.up:SetScript("OnClick", function()
			local raid = Raid()
			if raid and pickedBoss then Guide.MoveBoss(raid.id, pickedBoss, -1) end
		end)
		list.down = UI.Button(list.tools, "Move down", 90, 22)
		list.down:SetPoint("LEFT", 202, 0)
		list.down:SetScript("OnClick", function()
			local raid = Raid()
			if raid and pickedBoss then Guide.MoveBoss(raid.id, pickedBoss, 1) end
		end)

		local bx = leftW + PAD * 3
		local bw = W - bx - PAD
		boss = CreateFrame("Frame", nil, page)
		boss:SetPoint("TOPLEFT", bx, -40)
		boss:SetSize(bw, H - 40)
		boss.title = UI.Text(boss, "bold", C.accent)
		boss.title:SetPoint("TOPLEFT", 0, 0)
		boss.title:SetWidth(bw)
		boss.title:SetWordWrap(false)
		Field(boss, "Name", 0, -20)
		boss.name = UI.Edit(boss, bw - 8, 22, "Boss name")
		boss.name:SetPoint("TOPLEFT", 4, -34)
		boss.name:SetMaxLetters(Guide.NAME_MAX)
		Field(boss, "NPC number", 0, -62)
		boss.npc = UI.Edit(boss, 72, 22, "")
		boss.npc:SetPoint("TOPLEFT", 4, -76)
		boss.npc:SetMaxLetters(8)
		local target = UI.Button(boss, "Target", 58, 22)
		target:SetPoint("TOPLEFT", 80, -76)
		target:SetScript("OnClick", function()
			local npc, name = Guide.TargetNpc()
			if not npc then return end
			boss.npc:SetText(tostring(npc))
			if name and boss.name:GetText() == "" then boss.name:SetText(name) end
		end)
		UI.Tip(target, "Target", "The number of the creature you have targeted.")
		Field(boss, "Display", 146, -62)
		boss.display = UI.Edit(boss, 72, 22, "")
		boss.display:SetPoint("TOPLEFT", 150, -76)
		boss.display:SetMaxLetters(8)
		Field(boss, "Loot item numbers", 230, -62)
		boss.items = UI.Edit(boss, bw - 234, 22, "")
		boss.items:SetPoint("TOPLEFT", 234, -76)
		-- Room for the 32 items a boss can list
		boss.items:SetMaxLetters(280)
		local y = -104
		for _, field in ipairs(FIELDS) do
			Field(boss, field[2], 0, y)
			local edit, box = UI.NoteArea(boss, bw, 3, "", field[1] == "ab" and Guide.ABILITIES_MAX or Guide.ROLE_MAX)
			box:SetPoint("TOPLEFT", 0, y - 14)
			boss[field[1]] = edit
			y = y - 14 - 54 - 6
		end
		boss.save = UI.Button(boss, "Save boss", 120, 24, "primary")
		boss.save:SetPoint("TOPLEFT", 0, y - 4)
		boss.save:SetScript("OnClick", SaveBoss)
		boss.remove = UI.Button(boss, "Remove boss", 120, 24, "ghost")
		boss.remove:SetPoint("TOPLEFT", 128, y - 4)
		boss.remove:SetScript("OnClick", function()
			local raid = Raid()
			local b = Boss(raid)
			if not b then return end
			UI.Confirm("Remove " .. b.n .. "?", nil, "Remove", function()
				Guide.RemoveBoss(raid.id, b.id)
				pickedBoss = nil
				UI.Refresh()
			end)
		end)
		ns.guideEdit = { form = form, boss = boss, list = list, spots = spots, sizes = sizeChips, saveRaid = SaveRaid, saveBoss = SaveBoss,
			pick = function(id) picked, pickedBoss = id, nil UI.Refresh() end, pickBoss = function(id) pickedBoss = id UI.Refresh() end,
			new = function() picked, pickedBoss = NEW, NEW UI.Refresh() end }
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "guideedit", group = "Officers", nav = "Raid guide", title = "Raid guide", build = Build, refresh = Refresh,
	}
end

-- Officer settings
-- Only raiding ranks, officers and the guild master see raid content. Any number of ranks.

do
	local pick, label
	local chips = {}
	-- The loot system: a dropdown, or chips where the client has none; and the soft reserve numbers
	local sysPick, sysNote, sysChips, soft = nil, nil, {}, {}
	local PLUS, CAPS = { 0, 5, 10, 20 }, { 0, 30, 50, 100 }

	local function SystemName(key)
		for _, def in ipairs(Store.SYSTEMS) do
			if def[1] == key then return def[2], def[3] end
		end
	end

	-- Soft reserve needs this version to reserve at all, and older officers' addons misread the open roll
	-- calls: everyone on an older one is asked to update
	local function Choose(key)
		if not Store.SetOpt("ls", key ~= "wish" and key or nil) then return ns.Print("Only officers can choose the loot system.") end
		if (key == "sr" or key == "roll") and ns.VersionDay(ns.VERSION) then
			local wanted = Store.Opt("mv")
			if type(wanted) ~= "string" or wanted == "" or ns.VersionOlder(wanted, ns.VERSION) then Store.SetOpt("mv", ns.VERSION) end
		end
	end

	-- The next value in a list, from the one set now
	local function Next(list, now, step)
		local at = 1
		for i, v in ipairs(list) do
			if v == now then at = i end
		end
		return list[math.max(1, math.min(#list, at + step))]
	end

	-- Ranks under the officers: officers always see the raid content
	local function Ranks()
		local out, officer = {}, ns.OfficerRank()
		for _, rank in ipairs(ns.GuildRanks()) do
			if rank[1] > officer then out[#out + 1] = rank end
		end
		return out
	end

	local function Picked()
		local set, out = ns.RaiderRanks(), {}
		for _, rank in ipairs(Ranks()) do
			if not set or set[rank[1]] then out[rank[1]] = true end
		end
		return out
	end

	local function Save(set)
		local list = {}
		for _, rank in ipairs(Ranks()) do
			if set[rank[1]] then list[#list + 1] = rank[1] end
		end
		Store.SetOpt("raiders", #list > 0 and table.concat(list, ",") or "none")
	end

	local function Toggle(index)
		local set = Picked()
		set[index] = not set[index] or nil
		Save(set)
	end

	local function SetAll(on)
		local set = {}
		if on then
			for _, rank in ipairs(Ranks()) do set[rank[1]] = true end
		end
		Save(set)
	end

	local function Label()
		local set, names, ranks = Picked(), {}, Ranks()
		for _, rank in ipairs(ranks) do
			if set[rank[1]] then names[#names + 1] = rank[2] end
		end
		if #names == 0 then return "Officers only" end
		if #names == #ranks then return "All ranks" end
		return table.concat(names, ", ")
	end

	local function Stay()
		return MenuResponse and MenuResponse.Refresh or nil
	end

	local function Refresh()
		if pick then
			pcall(pick.GenerateMenu, pick)
			pick:Relabel()
		end
		local set = Picked()
		for index, chip in pairs(chips) do UI.Lit(chip, set[index] == true) end
		if label then label:SetText(Label()) end
		local system = Store.System()
		if sysPick then
			pcall(sysPick.GenerateMenu, sysPick)
			sysPick:Relabel()
		end
		for key, chip in pairs(sysChips) do UI.Lit(chip, key == system) end
		if sysNote then
			local _, line = SystemName(system)
			sysNote:SetText(line .. ((system == "sr" or system == "roll") and " It needs this version or newer: choosing it asked everyone to update." or ""))
		end
		local n, plus, cap = Store.SoftRules()
		for _, row in pairs(soft) do row.name:SetShown(system == "sr") row.step:SetShown(system == "sr") row.note:SetShown(system == "sr") end
		if soft.n then
			soft.n.step.text:SetText(n == 1 and "1 item" or (n .. " items"))
			soft.plus.step.text:SetText(plus > 0 and ("+" .. plus) or "Off")
			soft.cap.step.text:SetText(plus == 0 and "-" or cap > 0 and ("+" .. cap) or "No cap")
			soft.cap.step:SetAlpha(plus > 0 and 1 or 0.5)
		end
	end

	local function Build(page)
		local name = UI.Text(page, "bold")
		name:SetPoint("TOPLEFT", 16, -14)
		name:SetText("Ranks that raid")
		pick = UI.Dropdown(page, 240, function(root)
			root:CreateButton("Select all", function()
				SetAll(true)
				return Stay()
			end)
			root:CreateButton("Unselect all", function()
				SetAll(false)
				return Stay()
			end)
			if root.CreateDivider then root:CreateDivider() end
			for _, rank in ipairs(Ranks()) do
				root:CreateCheckbox(rank[2], function() return Picked()[rank[1]] == true end, function()
					Toggle(rank[1])
					return Stay()
				end)
			end
		end, Label)
		if pick then
			pick:SetPoint("TOPLEFT", W - 16 - 240, -10)
		else
			-- Clients without the dropdown: one chip per rank
			local x = 16
			for _, rank in ipairs(Ranks()) do
				local width = math.floor(24 + #rank[2] * 6.4)
				local chip = UI.Button(page, rank[2], width, 22, "chip")
				chip:SetPoint("TOPLEFT", x, -36)
				chip:SetScript("OnClick", function() Toggle(rank[1]) end)
				chips[rank[1]] = chip
				x = x + width + 6
			end
			label = UI.Text(page, "small", C.sec)
			label:SetPoint("TOPLEFT", 16, -64)
		end
		local rule = UI.Line(page)
		rule:SetHeight(1)
		rule:SetPoint("TOPLEFT", 16, pick and -44 or -84)
		rule:SetWidth(W - 32)
		ns.raidersPick = { toggle = Toggle, all = SetAll, label = Label }

		-- The loot system. A change reaches every member's addon as it is made.
		local y = pick and -56 or -96
		local head = UI.Text(page, "bold")
		head:SetPoint("TOPLEFT", 16, y)
		head:SetText("Loot system")
		sysNote = UI.Note(page, "")
		sysNote:SetPoint("TOPLEFT", 16, y - 18)
		sysNote:SetWidth(W - 32 - 240 - 16)
		sysPick = UI.Dropdown(page, 240, function(root)
			for _, def in ipairs(Store.SYSTEMS) do
				root:CreateRadio(def[2], function() return Store.System() == def[1] end, function()
					Choose(def[1])
					return Stay()
				end)
			end
		end, function() return (SystemName(Store.System())) end)
		local chipsAt = y - 48
		if sysPick then
			sysPick:SetPoint("TOPLEFT", W - 16 - 240, y + 4)
		else
			local x = 16
			for _, def in ipairs(Store.SYSTEMS) do
				local width = math.floor(24 + #def[2] * 6.4)
				local chip = UI.Button(page, def[2], width, 22, "chip")
				chip:SetPoint("TOPLEFT", x, chipsAt)
				chip:SetScript("OnClick", function() Choose(def[1]) end)
				sysChips[def[1]] = chip
				x = x + width + 6
			end
		end

		-- Soft reserve only
		local function Row(key, at, title, tip, onStep)
			local name = UI.Text(page, "body")
			name:SetPoint("TOPLEFT", 32, at)
			name:SetText(title)
			local note = UI.Note(page, tip)
			note:SetPoint("TOPLEFT", 32, at - 16)
			note:SetWidth(W - 64 - 160)
			local step = UI.Stepper(page, 140, onStep)
			step:SetPoint("TOPLEFT", W - 16 - 140, at + 2)
			soft[key] = { name = name, note = note, step = step }
		end
		local top = sysPick and y - 56 or chipsAt - 36
		Row("n", top, "Reserves per player", "How many items each member may reserve.", function(step)
			local n = Store.SoftRules()
			Store.SetOpt("srn", math.max(1, math.min(4, n + step)))
		end)
		Row("plus", top - 44, "SR+ points", "Gained on a reserved item each time it goes to someone else while the reserver is in the raid. Added to their roll.", function(step)
			local _, plus = Store.SoftRules()
			Store.SetOpt("srp", Next(PLUS, plus, step))
		end)
		Row("cap", top - 88, "Most SR+ points", "The most points one reserve can hold.", function(step)
			local _, plus, cap = Store.SoftRules()
			if plus == 0 then return end
			Store.SetOpt("srx", Next(CAPS, cap, step))
		end)
		ns.lootSystem = { choose = Choose, soft = soft, note = sysNote, chips = sysChips }
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "officerset", group = "Officers", nav = "Settings", title = "Officer settings",
		build = Build, refresh = Refresh,
	}
end

-- Settings

do
	local rows, main, mainPick = {}, nil, nil
	-- The name is typed instead of picked: the box shows where the dropdown was
	local typing = false
	local capturing, keyNote = false, nil
	local KEY_NOTE = "Click, then press a key or a combination, such as Ctrl-L. Right-click removes it."

	local function Refresh()
		local ui = ns.db.ui
		rows.alert.button.text:SetText(ui.alert and "On" or "Off")
		rows.alerts.button.text:SetText(ui.alerts ~= false and "On" or "Off")
		rows.minimap.button.text:SetText(ui.minimap and ui.minimap.hide and "Hidden" or "Shown")
		rows.map.button.text:SetText(ui.map ~= false and "On" or "Off")
		rows.bank.button.text:SetText(ui.bankShare ~= false and "On" or "Off")
		rows.combatLog.button.text:SetText(ns.Logs.FileOn() and "On" or "Off")
		rows.key.button.text:SetText(capturing and "Press a key ..." or UI.ToggleKey() or "Not set")
		rows.key.note:SetText(capturing and "Press the key now. Esc keeps the one you have." or keyNote or KEY_NOTE)
		if not main:HasFocus() then main:SetText(ui.main or "") end
		if mainPick then
			main:SetShown(typing or main:HasFocus())
			mainPick:SetShown(not main:IsShown())
			mainPick:Relabel()
		end
	end

	local function Capture(button, on)
		capturing = on
		button:EnableKeyboard(on)
		if button.SetPropagateKeyboardInput then pcall(button.SetPropagateKeyboardInput, button, not on) end
		UI.Refresh()
	end

	local function Bind(key)
		local ok, what = UI.SetToggleKey(key)
		if not ok then
			keyNote = what
		elseif what then
			keyNote = ("%s was the key for %s, which has no key now."):format(key, what)
		else
			keyNote = nil
		end
		UI.Refresh()
	end

	-- Two columns, so every setting is in view without scrolling
	local function Build(page)
		local colW = math.floor((W - 32 - 28) / 2)
		local left, right = 16, 16 + colW + 28
		local function Y(i) return -12 - (i - 1) * ROW_H end

		rows.alert = SettingRow(page, left, Y(1), colW, "Notice when your item drops", function()
			ns.db.ui.alert = not ns.db.ui.alert
			UI.Refresh()
		end)
		rows.alert.note:SetText("A small notice and a sound when something on your wishlist or reserves drops in a raid.")
		rows.minimap = SettingRow(page, left, Y(2), colW, "Minimap button", function()
			local m = ns.db.ui.minimap
			m.hide = not m.hide
			UI.ApplyMinimap()
			UI.Refresh()
		end)
		rows.minimap.note:SetText("Open the window with /lgs when the button is hidden.")
		rows.alerts = SettingRow(page, left, Y(3), colW, "Alerts", function()
			ns.db.ui.alerts = ns.db.ui.alerts == false
			UI.Refresh()
		end)
		rows.alerts.note:SetText("A box and a sound for the officers' alerts, and reminders about your wishlist around a lock.")
		rows.combatLog = SettingRow(page, left, Y(4), colW, "Combat log in raids", function()
			ns.Logs.SetFileOn(not ns.Logs.FileOn())
			UI.Refresh()
		end)
		rows.combatLog.note:SetText("Turns the game's combat log on in guild raids for Warcraft Logs, and leaves alone a log someone else runs. See Raids, Raid logs.")

		rows.map = SettingRow(page, right, Y(1), colW, "Guildmates on the world map", function()
			ns.db.ui.map = ns.db.ui.map == false
			ns.Map.Tell(true)
			ns.Map.Draw()
			UI.Refresh()
		end)
		rows.map.note:SetText("Shows guildmates who run the addon, and shares where you are. Not in instances.")
		rows.bank = SettingRow(page, right, Y(2), colW, "Share the guild bank when I open it", function()
			ns.db.ui.bankShare = ns.db.ui.bankShare == false
			UI.Refresh()
		end)
		rows.bank.note:SetText("What your rank can see is recorded, so the guild can look under Guild, Bank.")

		local name = UI.Text(page, "bold")
		name:SetPoint("TOPLEFT", right, Y(3))
		name:SetText("This character is an alt of")
		local note = UI.Note(page, "Leave it empty on your main. A few letters of the name are enough.")
		note:SetPoint("TOPLEFT", right, Y(3) - 17)
		note:SetWidth(colW - 150)
		main = UI.Edit(page, 132, 22, "Your main's name")
		main:SetPoint("TOPLEFT", right + colW - 132, Y(3) - 2)
		main:SetMaxLetters(48)
		local function Save()
			if main:GetText() ~= (ns.db.ui.main or "") then
				Share.SetMain(main:GetText())
			end
			typing = false
			UI.Refresh()
		end
		main:SetScript("OnEnterPressed", function(self)
			self:ClearFocus()
		end)
		main:HookScript("OnEditFocusLost", Save)
		-- A name from outside the guild is typed
		mainPick = UI.Dropdown(page, 140, function(root)
			if root.SetScrollMode then root:SetScrollMode(320) end
			local now = ns.db.ui.main
			root:CreateRadio("None: this is my main", function() return now == nil end, function()
				Share.SetMain("")
				UI.Refresh()
			end)
			root:CreateButton("Type a name ...", function()
				typing = true
				UI.Refresh()
				main:SetFocus()
			end)
			if root.CreateDivider then root:CreateDivider() end
			local names, me = {}, ns.Me()
			for name in pairs(ns.roster) do
				if name ~= me then names[#names + 1] = name end
			end
			table.sort(names)
			for _, name in ipairs(names) do
				local r, g, b = ns.ClassColor(name)
				local text = ("|cff%02x%02x%02x%s|r"):format(math.floor((r or 1) * 255 + 0.5), math.floor((g or 1) * 255 + 0.5), math.floor((b or 1) * 255 + 0.5), name)
				root:CreateRadio(text, function() return now == name end, function()
					Share.SetMain(name)
					UI.Refresh()
				end)
			end
		end, function()
			return ns.db.ui.main or "None"
		end)
		if mainPick then
			mainPick:SetPoint("TOPLEFT", right + colW - 140, Y(3))
			note:SetText("Leave it at None on your main. Pick your main from the guild, or type a name.")
		end

		rows.key = SettingRow(page, right, Y(4), colW, "Key to open and close", function(self, button)
			if button == "RightButton" then
				Capture(self, false)
				Bind(nil)
			elseif capturing then
				Capture(self, false)
			elseif type(InCombatLockdown) == "function" and InCombatLockdown() then
				-- The game lets no addon bind keys in combat
				keyNote = "Keys cannot be changed in combat."
				UI.Refresh()
			else
				keyNote = nil
				Capture(self, true)
			end
		end)
		local keyButton = rows.key.button
		keyButton:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		keyButton:SetScript("OnKeyDown", function(self, key)
			if not capturing then return end
			if key == "ESCAPE" then return Capture(self, false) end
			local name = UI.KeyName(key)
			if not name then return end
			Capture(self, false)
			Bind(name)
		end)
		keyButton:HookScript("OnHide", function(self) if capturing then Capture(self, false) end end)
		ns.settingsPage = { main = main, mainPick = mainPick, key = keyButton }
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "settings", title = "Settings", build = Build, refresh = Refresh,
	}
end
