local _, ns = ...

local UI, Store, Share = ns.UI, ns.Store, ns.Share
local C = UI.C
local W, H = UI.CONTENT_W - 1, UI.CONTENT_H - 1
local PAD = 12

local ROLES = { "Tank", "Healer", "DPS" }
local CLASSES = { "Warrior", "Paladin", "Hunter", "Rogue", "Priest", "Shaman", "Mage", "Warlock", "Druid" }
local SPECS = {
	Warrior = { "Arms", "Fury", "Protection", "Offspec Tank" },
	Paladin = { "Holy", "Protection", "Retribution", "Offspec Tank" },
	Hunter = { "Beast Mastery", "Marksmanship", "Survival" },
	Rogue = { "Assassination", "Combat", "Subtlety" },
	Priest = { "Discipline", "Holy", "Shadow" },
	Shaman = { "Elemental", "Enhancement", "Restoration" },
	Mage = { "Arcane", "Fire", "Frost" },
	Warlock = { "Affliction", "Demonology", "Destruction" },
	Druid = { "Balance", "Feral", "Offspec Tank", "Restoration" },
}

local function Field(parent, text, x, y)
	local label = UI.Label(parent, text)
	label:SetPoint("TOPLEFT", x, y)
	return label
end

-- Raid team setup -------------------------------------------------------------
-- Read left to right: the places in the team, then the place you picked with the guild's members to put
-- in it. Nothing is typed to place a player: you click the place, then the member.

do
	local slots, members, card, teamEdit, count, search, importButton, mainChip, removeTeam, pick
	local roleButtons, classChips, teamChips, addChips, moveChips = {}, {}, {}, {}, {}
	local picked, loaded
	-- The teams sit on a strip of their own above the places
	local TOP = 28
	local toggles = { fits = true, cap = true, free = true }
	-- The places on the left. On the right the picked place, read top to bottom: what it is for, who plays
	-- it, and the guild's members to put in it.
	local SLOT_W = 300
	local RIGHT_W = W - SLOT_W - PAD

	local function Row()
		local team = Store.Team()
		return team and picked and team.rows[picked]
	end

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
		-- A forty is two teams: what belongs to one team is set on that team
		local forty = raid ~= nil and raid.id == Store.FORTY
		for _, chip in ipairs(addChips) do chip:SetShown(not pick and #teams < Store.MAX_TEAMS) end
		removeTeam:SetShown(not forty)
		teamEdit:SetShown(not forty)
		mainChip:SetShown(raid ~= nil and not forty)
		UI.Lit(mainChip, raid ~= nil and raid.id == main)
		removeTeam:SetOn(#teams > 1)
		-- More than ten places: each ten under its own heading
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
				n = i, group = math.ceil(i / 10), role = row.r, name = row.p, player = row.p or "Open",
				spec = row.ld and "Raid lead" or Store.RowSpec(row) or (not row.p and #row.c > 0 and ns.WantedText(row)) or "",
			}
		end
		for _, d in ipairs(rows) do
			if d.heading then d.headingNote = ("%d / %d"):format(d.filled, d.size) end
		end
		if picked and picked > #places then picked = #places > 0 and #places or nil end
		if not picked and #places > 0 then picked = 1 end
		slots:SetData(rows)
		count:SetText(signed .. " of " .. #places .. " filled")
		importButton:SetShown(Store.HasRecruiter())

		local row = Row()
		card.title:SetText(row and ("Place " .. picked) or "No place picked")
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
			card.player:SetText(row.p or "Nobody yet")
			if row.p then card.player:SetTextColor(ns.ClassColor(row.p)) else card.player:SetTextColor(C.muted[1], C.muted[2], C.muted[3]) end
			-- A note still being written is saved on the player it was begun on before the card shows another
			if card.note.who and card.note.who ~= row.p and card.note:HasFocus() then card.note:ClearFocus() end
			card.noteBox:SetShown(row.p ~= nil)
			if row.p and not card.note:HasFocus() then card.note:SetText(Store.Note(row.p) or "") end
			card.pickLabel:SetText(row.p and "Swap in a guild member" or "Put a guild member here")
			card.remove:SetOn(row.p ~= nil)
			card.lead:SetOn(row.p ~= nil)
			card.lead.text:SetText(row.ld == true and "Not raid lead" or "Make raid lead")
			-- The other teams in their own order, read left to right up to the Remove button
			local others = {}
			for _, team in ipairs(teams) do
				if team.id ~= raid.id then others[#others + 1] = team end
			end
			local n = math.min(#others, #moveChips)
			for k = 1, n do
				local chip = moveChips[n - k + 1]
				chip.id = others[k].id
				chip.text:SetText(others[k].name)
				chip:Show()
			end
			for i = n + 1, #moveChips do moveChips[i]:Hide() end
			if forty then
				n = 0
				for _, chip in ipairs(moveChips) do chip:Hide() end
			end
			card.moveTo:SetShown(n > 0)
			if n > 0 then
				card.moveTo:ClearAllPoints()
				card.moveTo:SetPoint("RIGHT", moveChips[n], "LEFT", -8, 0)
			end
		end
		local key = (raid and raid.id or 0) .. ":" .. (picked or 0) .. ":" .. math.max(stamp and stamp.t or 0, g and g.raid and g.raid.t or 0)
		if key ~= loaded then
			loaded = key
			if not card.spec:HasFocus() then card.spec:SetText(row and Store.RowSpec(row) or "") end
			if not teamEdit:HasFocus() then teamEdit:SetText(raid and raid.name or "") end
		end

		local find, list = search:GetText():lower(), {}
		for name, m in pairs(ns.roster) do
			local fits = not row or #row.c == 0
			for _, class in ipairs(row and row.c or {}) do fits = fits or class == m.class or class:upper() == m.classFile end
			if (not toggles.fits or fits) and (not toggles.cap or m.level >= ns.LEVEL_CAP) and (not toggles.free or not placed[name])
				and (find == "" or name:lower():find(find, 1, true)) then
				list[#list + 1] = {
					name = name, player = placed[name] and (name .. "  |cff948a78place " .. placed[name] .. "|r") or name,
					level = m.level, online = m.online, act = row and row.p and "Swap in" or "Put here",
				}
			end
		end
		table.sort(list, function(a, b)
			if a.online ~= b.online then return a.online end
			return a.name < b.name
		end)
		members:SetData(list)
		for key2, chip in pairs(toggles.chips) do UI.Lit(chip, toggles[key2]) end
	end

	local function Build(page)
		-- Top: the team in the game's dropdown (one chip a team where the client has none), then the picked
		-- team's name, whether it is the main one, and new teams by size. A team is set up whole here; its halves
		-- and groups of ten are places 1-20 and 21-40, 1-10, 11-20 and so on.
		pick = UI.Dropdown(page, 160, function(root)
			local twenties = {}
			for _, team in ipairs((Store.Teams())) do
				root:CreateRadio(team.name, function()
					local raid = Store.Team()
					return raid ~= nil and raid.id == team.id
				end, function()
					picked, loaded = nil, nil
					Store.View(team.id)
				end)
				if #team.rows == 20 then twenties[#twenties + 1] = team end
			end
			-- A forty is two of the teams of twenty together: tick the two
			if #twenties >= 2 and root.CreateCheckbox then
				if root.CreateDivider then root:CreateDivider() end
				if root.CreateTitle then root:CreateTitle("40 man") end
				for _, team in ipairs(twenties) do
					root:CreateCheckbox(team.name, function()
						for _, id in ipairs(Store.FortyPicks()) do
							if id == team.id then return true end
						end
						return false
					end, function()
						picked, loaded = nil, nil
						Store.FortyPick(team.id)
					end)
				end
			end
			-- A new team, of ten or of twenty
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
			return raid and raid.name or ""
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
		removeTeam = UI.Button(page, "Delete team", 90, 22, "ghost")
		removeTeam:SetPoint("TOPRIGHT", -PAD, -4)
		removeTeam:SetScript("OnClick", function()
			local team = Store.Team()
			if not team then return end
			local players = 0
			for _, row in ipairs(team.rows) do if row.p then players = players + 1 end end
			UI.Confirm(("Delete %s?"):format(team.name),
				players > 0 and ("Its %d %s lose their places in it."):format(players, players == 1 and "player" or "players") or "It has nobody placed in it.",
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
		-- Where the client has no dropdown, new teams are two chips
		for i, size in ipairs({ 20, 10 }) do
			local chip = UI.Button(page, "+" .. size, 34, 22, "chip")
			chip:SetPoint("RIGHT", mainChip, "LEFT", -10 - (i - 1) * 38, 0)
			chip:SetScript("OnClick", function()
				if Store.TeamAdd(size) then picked, loaded = nil, nil end
			end)
			UI.Tip(chip, "New team", size .. " places")
			addChips[i] = chip
		end
		local strip = UI.Line(page)
		strip:SetHeight(1)
		strip:SetPoint("TOPLEFT", 0, -TOP)
		strip:SetPoint("TOPRIGHT", 0, -TOP)

		-- Left: the places
		count = UI.Text(page, "small", C.muted)
		count:SetPoint("TOPLEFT", PAD, -14 - TOP)
		slots = UI.Table(page, SLOT_W, H - 38 - 34 - TOP, {
			{ key = "n", title = "#", w = 16, align = "RIGHT", color = C.muted },
			{ key = "role", title = "Role", w = 46 },
			{ key = "player", title = "Player" },
			{ key = "spec", title = "Spec", w = 84, font = "small", color = C.sec },
		}, 18, {
			empty = "No places yet. Add the first one below.",
			selected = function(d) return d.n == picked end,
			onClick = function(d)
				picked, loaded = d.n, nil
				UI.Refresh()
			end,
			-- Inside a group of ten a place takes a new place; dropped on a place of another group the two change
			-- Lines are places and headings: a drop on a heading is a drop on the first place under it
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
		local add = UI.Button(page, "Add a place", 110, 22, "primary")
		add:SetPoint("BOTTOMLEFT", PAD, 7)
		add:SetScript("OnClick", function()
			local n = Store.RaidAdd()
			if n then picked, loaded = n, nil end
		end)
		importButton = UI.Button(page, "Import Recruiter", 130, 22)
		importButton:SetPoint("BOTTOMLEFT", PAD + 116, 7)
		importButton:SetScript("OnClick", function()
			UI.Confirm("Import the teams from the Recruiter?", "Every team here is replaced by the teams in your Recruiter addon.", "Import", function()
				if Store.ImportRecruiter() then picked, loaded = nil, nil end
			end)
		end)
		UI.Tip(importButton, "Import from the Recruiter addon", "A change made in the Recruiter comes over by itself.")
		local edge = UI.Line(page)
		edge:SetWidth(1)
		edge:SetPoint("TOPLEFT", SLOT_W, -TOP)
		edge:SetPoint("BOTTOMLEFT", SLOT_W, 0)

		-- Right: the picked place
		local x0 = SLOT_W + PAD
		card = CreateFrame("Frame", nil, page)
		card:SetPoint("TOPLEFT", x0, -TOP)
		card:SetSize(RIGHT_W, H - TOP)
		card.title = UI.Text(card, "title", C.accent)
		card.title:SetPoint("TOPLEFT", 0, -10)
		card.empty = UI.Note(card, "No place picked.")
		card.empty:SetPoint("TOPLEFT", 0, -46)
		local body = CreateFrame("Frame", nil, card)
		body:SetAllPoints()
		card.body = body

		-- The place itself: its order in the list, or out of the team
		local delete = UI.Button(body, "Delete place", 90, 22, "ghost")
		-- Right under Delete team, edge to edge
		delete:SetPoint("TOPRIGHT", removeTeam, "BOTTOMRIGHT", 0, -10)
		delete:SetScript("OnClick", function()
			local row, at = Row(), picked
			if not row then return end
			UI.Confirm(("Delete place %d?"):format(at),
				("The %s place%s goes from the team, and the places under it move up."):format(row.r, row.p and (" of " .. row.p) or ""),
				"Delete place", function()
					Store.RaidRemove(at)
					loaded = nil
				end)
		end)
		-- To another team, where it takes an open place of its role
		for i = 1, Store.MAX_TEAMS - 1 do
			local chip = UI.Button(body, "", 58, 22, "chip")
			chip:SetPoint("RIGHT", i == 1 and delete or moveChips[i - 1], "LEFT", -6, 0)
			chip:SetScript("OnClick", function(self)
				local at, why = Store.RaidToTeam(picked, self.id)
				if at then picked, loaded = nil, nil elseif why then ns.Print(why) end
			end)
			UI.Tip(chip, "Move to this team", "The place changes with an open place of its role there.")
			moveChips[i] = chip
		end
		card.moveTo = UI.Label(body, "Move to")
		ns.moveChips = moveChips
		local rule = UI.Line(body)
		rule:SetHeight(1)
		rule:SetPoint("TOPLEFT", 0, -36)
		rule:SetPoint("TOPRIGHT", 0, -36)

		-- What the place is for: its role, the classes wanted and a spec, side by side
		-- Two columns under the title line. Left: what the place wants, a line each, the label beside its
		-- choice. Right: who plays it, with the buttons and the officers' note. Under a rule: the members.
		local LEFT_W, LABEL_W = 196, 54
		local RIGHT_X = LEFT_W + 28
		local wants = UI.Text(body, "bold", C.accent)
		wants:SetPoint("TOPLEFT", 0, -46)
		wants:SetText("This place wants")
		local split = UI.Line(body)
		split:SetWidth(1)
		split:SetPoint("TOPLEFT", LEFT_W + 14, -44)
		split:SetPoint("BOTTOMLEFT", body, "TOPLEFT", LEFT_W + 14, -172)
		Field(body, "Role", 0, -72)
		card.role = UI.Dropdown(body, LEFT_W - LABEL_W, function(root)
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
			card.role:SetPoint("TOPLEFT", LABEL_W, -66)
		else
			for i, role in ipairs(ROLES) do
				local b = UI.Button(body, role, 40, 22, "chip")
				b:SetPoint("TOPLEFT", LABEL_W + (i - 1) * 42, -66)
				b.role = role
				b:SetScript("OnClick", function() Store.RaidRole(picked, role) end)
				roleButtons[i] = b
			end
		end
		Field(body, "Classes", 0, -102)
		card.classes = UI.Dropdown(body, LEFT_W - LABEL_W, function(root)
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
			card.classes:SetPoint("TOPLEFT", LABEL_W, -96)
		else
			-- Where the client has no dropdown: one small chip a class, on two lines
			for i, class in ipairs(CLASSES) do
				local col, line = (i - 1) % 3, math.floor((i - 1) / 3)
				local b = UI.Button(body, class:sub(1, 4), 44, 18, "chip")
				b:SetPoint("TOPLEFT", LABEL_W + col * 46, -94 - line * 20)
				b.class = class
				b:SetScript("OnClick", function() Store.RaidClass(picked, class) end)
				classChips[i] = b
			end
		end
		-- Without the game's dropdown the classes are three lines of chips, and the spec goes under them
		local specY = card.classes and -126 or -158
		Field(body, "Spec", 0, specY - 6)
		card.spec = UI.Edit(body, LEFT_W - LABEL_W - 4, 22, "Holy, Ret ...")
		card.spec:SetPoint("TOPLEFT", LABEL_W + 4, specY)
		card.spec:SetMaxLetters(16)
		-- What is typed belongs to the place it was begun on: with another place picked since, it is let go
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
		-- The spec is picked from the wanted classes' own; typing is only for something else
		card.specPick = UI.Dropdown(body, LEFT_W - LABEL_W, function(root)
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
			card.specPick:SetPoint("TOPLEFT", LABEL_W, specY)
			card.spec:HookScript("OnEditFocusLost", function()
				card.typing = false
				UI.Refresh()
			end)
		end

		-- Who plays it
		local who = UI.Text(body, "bold", C.accent)
		who:SetPoint("TOPLEFT", RIGHT_X, -46)
		who:SetText("Player")
		card.player = UI.Text(body, "bold")
		card.player:SetPoint("TOPLEFT", RIGHT_X, -68)
		card.player:SetWidth(RIGHT_W - RIGHT_X)
		card.player:SetWordWrap(false)
		card.remove = UI.Button(body, "Remove player", 104, 22)
		card.remove:SetPoint("TOPLEFT", RIGHT_X, -88)
		card.remove:SetScript("OnClick", function() Store.RaidPlayer(picked, nil) end)
		UI.Tip(card.remove, "Remove the player from this place", "The place stays, open for someone else.")
		-- The game's own button, as Remove player beside it: it says what a click does
		card.lead = UI.Button(body, "Make raid lead", 108, 22)
		card.lead:SetPoint("LEFT", card.remove, "RIGHT", 6, 0)
		card.lead:SetScript("OnClick", function() Store.RaidLead(picked) end)

		-- What only officers and the guild master read about the player
		-- Three rows in view; a longer note scrolls
		card.note, card.noteBox = UI.NoteArea(body, RIGHT_W - RIGHT_X, 3, "Officers' note", Store.NOTE_MAX)
		card.noteBox:SetPoint("TOPLEFT", RIGHT_X, -118)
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
		UI.Tip(card.note, "Officers' note", "Only officers and the guild master see it.")
		ns.placeCard, card.teamEdit = card, teamEdit

		-- The guild's members: a click puts one in this place
		local under = UI.Line(body)
		under:SetHeight(1)
		under:SetPoint("TOPLEFT", 0, -182)
		under:SetPoint("TOPRIGHT", 0, -182)
		card.pickLabel = UI.Text(body, "bold", C.accent)
		card.pickLabel:SetPoint("TOPLEFT", 0, -196)
		card.pickLabel:SetText("Put a guild member here")
		card.pickLabel:SetWidth(178)
		card.pickLabel:SetWordWrap(false)
		search = UI.Edit(body, 160, 22, "Search a name", "search")
		search:SetPoint("TOPLEFT", 186, -191)
		search:HookScript("OnTextChanged", function() UI.Refresh() end)
		toggles.chips = {}
		local choices = { { "fits", "Right class", 74 }, { "cap", "Level " .. ns.LEVEL_CAP, 58 }, { "free", "Not placed", 70 } }
		local filter = UI.Filter(body, choices, toggles, UI.Refresh, { fits = true, cap = true, free = true })
		if filter then
			filter:SetPoint("LEFT", search, "RIGHT", 8, 0)
		else
			local cx = 0
			for _, def in ipairs(choices) do
				local chip = UI.Button(body, def[2], def[3], 22, "chip")
				chip:SetPoint("TOPLEFT", cx, -218)
				chip:SetScript("OnClick", function()
					toggles[def[1]] = not toggles[def[1]]
					UI.Refresh()
				end)
				toggles.chips[def[1]] = chip
				cx = cx + def[3] + 5
			end
		end
		-- Chips, where the client has no Filter button, take a line of their own above the list
		local listY = filter and 220 or 246
		members = UI.Table(body, RIGHT_W + 8, H - listY - 2 - TOP, {
			{ key = "dot", w = 14 },
			{ key = "cls", title = "", w = 16, class = true },
			{ key = "player" },
			{ key = "act", w = 64, align = "RIGHT", color = C.accent },
		}, 20, {
			noHeader = true, empty = "Nobody matches.",
			build = function(row) row.dot = UI.Dot(row, 12) end,
			onClick = function(d, button)
				if button == "RightButton" then return UI.Whisper(d.name) end
				if picked then Store.RaidPlayer(picked, d.name) end
			end,
			fill = function(row, d)
				row.dot:Set(d.online)
				row.cells.player:SetTextColor(ns.ClassColor(d.name))
			end,
		})
		members:SetPoint("TOPLEFT", -8, -listY)
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "team", group = "Officers", nav = "Raid team", title = "Raid team setup", build = Build, refresh = Refresh,
	}
end

-- Plan raid nights ---------------------------------------------------------------

do
	local list, form, attendance
	local picked, draft

	local function NewDraft()
		local t = date("*t", time())
		t.hour, t.min, t.sec = 20, 0, 0
		local g = ns.G()
		local team = g and Store.Team()
		return { at = time(t) + 86400, name = team and team.raid or "Barrow Deeps", note = "" }
	end

	local function Load(event)
		picked = event and event.id or nil
		draft = event and { at = event.at, name = event.name, note = event.note or "" } or NewDraft()
		form.name:SetText(draft.name)
		form.note:SetText(draft.note)
	end

	local function Refresh()
		local rows = {}
		for _, past in ipairs({ false, true }) do
			for _, e in ipairs(Share.Events(past)) do
				local c = ns.Counts(e.id)
				rows[#rows + 1] = { id = e.id, when = ns.When(e.at), whenSub = e.name .. (past and "  (past)" or ""), answers = c.yes .. " / " .. c.maybe .. " / " .. c.no, past = past }
			end
		end
		list:SetData(rows)
		if not draft then Load(nil) end
		local event = picked and Share.Event(picked)
		if picked and not event then Load(nil) end
		form.title:SetText(event and "Change raid night" or "New raid night")
		form.day.text:SetText(date("%a %d %b %Y", draft.at))
		form.time.text:SetText(date("%H:%M", draft.at))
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
			{ key = "answers", title = "Yes / maybe / no", w = 100, color = C.sec },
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
		local formH = 204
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
		form.day = UI.Stepper(form, 220, function(step)
			draft.at = ns.AddDays(draft.at, step)
			UI.Refresh()
		end)
		form.day:SetPoint("TOPLEFT", 14, -94)
		Field(form, "Start (your local time)", 250, -80)
		form.time = UI.Stepper(form, 150, function(step)
			draft.at = draft.at + step * 1800
			UI.Refresh()
		end)
		form.time:SetPoint("TOPLEFT", 250, -94)
		Field(form, "Note for the guild", 14, -126)
		form.note = UI.Edit(form, formW - 34, 22, "Invites 15 minutes before, bring consumables ...")
		form.note:SetPoint("TOPLEFT", 18, -140)
		form.note:SetMaxLetters(200)
		form.note:HookScript("OnTextChanged", function(self) if draft then draft.note = self:GetText() end end)
		form.save = UI.Button(form, "", 150, 24, "primary")
		form.save:SetPoint("BOTTOMLEFT", 14, 10)
		form.save:SetScript("OnClick", function()
			local id = Share.SaveEvent(picked, draft.at, draft.name, draft.note)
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

-- Notices ----------------------------------------------------------------------

do
	local list, title, text

	local function Refresh()
		local rows = {}
		for _, n in ipairs(Share.Notices()) do
			rows[#rows + 1] = { id = n.id, title = n.title, titleSub = n.by .. ", " .. UI.Ago(n.at) }
		end
		list:SetData(rows)
	end

	local function Build(page)
		-- The posted notices on the left, the new one on the right, as on the other officers' pages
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
			if Share.PostNotice(title:GetText(), text:GetText()) then
				title:SetText("")
				text:SetText("")
				title:ClearFocus()
				text:ClearFocus()
			else
				ns.Print("A notice needs a headline.")
			end
		end)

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
end

-- Make a poll -------------------------------------------------------------------

do
	local list, question, length
	local options, days = {}, 3

	local function Refresh()
		local rows = {}
		for _, poll in ipairs(Share.Polls()) do
			local _, total = Share.Tally(poll.id)
			rows[#rows + 1] = { id = poll.id, q = poll.q, qSub = (poll.ends > ns.Now() and "Open" or "Closed") .. ", " .. total .. (total == 1 and " vote" or " votes") .. ", by " .. poll.by }
		end
		list:SetData(rows)
		length.text:SetText(days == 1 and "1 day" or (days .. " days"))
	end

	local function Build(page)
		-- The polls on the left, the new one on the right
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

-- One setting: its name, what it does, and a button showing how it is set now.
-- Shared by the loot rules and the personal settings.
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

local function RankName(index)
	if index == 0 then return "Guild Master" end
	for _, m in pairs(ns.roster) do
		if m.rankIndex == index then return m.rank end
	end
	return "rank " .. (index + 1)
end

-- Any member's wishlist, with the same tools a member has for their own
ns.Pages[#ns.Pages + 1] = ns.WishPage(true)

-- Loot rules ---------------------------------------------------------------------

do
	local rows, when = {}, nil

	local function NextHalfHour()
		return math.ceil((ns.Now() + 1800) / 1800) * 1800
	end

	local function Refresh()
		local g, me = ns.G(), ns.Me()
		local gm = ns.IsGM(me)
		local set, locked = Store.LockAt(), Store.Locked()
		if not when or (when ~= set and when <= ns.Now()) then when = set or NextHalfHour() end
		rows.at.day.text:SetText(date("%a %d %b", when))
		rows.at.time.text:SetText(date("%H:%M", when))
		rows.at.button.text:SetText(set == when and "Clear" or "Set lock time")
		rows.at.button:SetOn(not locked)
		rows.at.note:SetText(locked and "" or set and ("Locks %s"):format(date("%a %d %b %H:%M", set)) or "No lock time")
		rows.lock.button.text:SetText(g and g.settings.lock and "Unlock wishlists" or "Lock wishlists")
		local seal = Store.SealInfo()
		rows.lock.note:SetText(seal and ("Locked by %s, %s. %d lists sealed, seal %s.%s"):format(seal.by or "an officer", date("%d %b %H:%M", seal.at), seal.lists, seal.code,
				seal.eby and (" Changed by " .. seal.eby .. ".") or "")
			or g and g.settings.lock and ("Locked by " .. (g.settings.by or "an officer") .. ". Nobody can change their wishlist until it is unlocked.")
			or "Nobody sees another member's wishlist until the lists are locked. Lock them before a raid.")
		local rank, manual = ns.OfficerRank()
		rows.rank.button.text:SetText(manual and ("Down to " .. RankName(rank)) or "Automatic")
		rows.rank.button:SetOn(gm)
		rows.rank.note:SetText(("Officers are now: Guild Master down to %s. %s %s"):format(RankName(rank),
			manual and "Set by hand." or "Automatic follows the guild's own ranks: every rank that can read officer chat.",
			gm and "Click to change it." or "Only the guild master can change this."))
	end

	local function Build(page)
		rows.lock = SettingRow(page, 16, -12, W - 32, "Wishlist lock", function()
			local ok, why = Store.SetLock(not Store.Locked())
			if ok == false and why then ns.Print(why) end
		end)
		rows.at = SettingRow(page, 16, -12 - ROW_H, W - 32, "Lock time", function()
			local set = Store.LockAt()
			local ok, why = Store.SetLockAt(set ~= when and when or nil)
			if ok == false and why then ns.Print(why) end
		end)
		rows.at.note:SetWidth(200)
		rows.at.day = UI.Stepper(page, 170, function(step)
			when = math.max(ns.AddDays(when, step), NextHalfHour() - 1800)
			UI.Refresh()
		end)
		rows.at.day:SetPoint("TOPLEFT", 16 + W - 32 - 126 - 12 - 120 - 8 - 170, -12 - ROW_H - 2)
		rows.at.time = UI.Stepper(page, 120, function(step)
			when = math.max(when + step * 1800, NextHalfHour() - 1800)
			UI.Refresh()
		end)
		rows.at.time:SetPoint("TOPLEFT", 16 + W - 32 - 126 - 12 - 120, -12 - ROW_H - 2)
		rows.rank = SettingRow(page, 16, -12 - ROW_H * 2, W - 32, "Who counts as an officer", function()
			local rank, manual = ns.OfficerRank()
			local highest = 0
			for _, m in pairs(ns.roster) do highest = math.max(highest, m.rankIndex < 99 and m.rankIndex or 0) end
			if not manual then
				Store.SetRank(0)
			elseif rank + 1 >= highest then
				Store.SetRank(nil)
			else
				Store.SetRank(rank + 1)
			end
		end)
		local head = UI.Text(page, "bold", C.accent)
		head:SetPoint("TOPLEFT", 16, -12 - ROW_H * 3)
		head:SetText("How loot is handed out")
		local rules = UI.Text(page, "body", C.sec)
		rules:SetPoint("TOPLEFT", 16, -32 - ROW_H * 3)
		rules:SetWidth(W - 32)
		rules:SetJustifyV("TOP")
		rules:SetSpacing(3)
		rules:SetText("1. Nobody sees another member's wishlist until the lists are locked.\n"
			.. "2. Among the players in the raid, the lowest wishlist number wins the item.\n"
			.. "3. On the same number, the player who has received less loot wins.\n"
			.. "4. If that is the same too, they roll for it.\n"
			.. "5. An item you receive leaves your wishlist, and the rest move up.\n"
			.. "Officers hand out loot under Raids, Raid drops, and can undo an award under Raids, Loot history.")
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "rules", group = "Officers", title = "Loot rules",
		build = Build, refresh = Refresh,
	}
	ns.lockRows = rows
end

-- Settings -----------------------------------------------------------------------

do
	local rows, main = {}, nil

	local function Refresh()
		local ui = ns.db.ui
		rows.alert.button.text:SetText(ui.alert and "On" or "Off")
		rows.minimap.button.text:SetText(ui.minimap and ui.minimap.hide and "Hidden" or "Shown")
		rows.map.button.text:SetText(ui.map ~= false and "On" or "Off")
		rows.bank.button.text:SetText(ui.bankShare ~= false and "On" or "Off")
		rows.groups.button.text:SetText(ui.groupNotice ~= false and "On" or "Off")
		if not main:HasFocus() then main:SetText(ui.main or "") end
	end

	-- Two columns, so every setting is in view without scrolling
	local function Build(page)
		local colW = math.floor((W - 32 - 28) / 2)
		local left, right = 16, 16 + colW + 28
		local function Y(i) return -12 - (i - 1) * ROW_H end

		rows.alert = SettingRow(page, left, Y(1), colW, "Notice when a wishlist item drops", function()
			ns.db.ui.alert = not ns.db.ui.alert
			UI.Refresh()
		end)
		rows.alert.note:SetText("A small notice and a sound when something from your wishlist drops in a raid.")
		rows.groups = SettingRow(page, left, Y(2), colW, "Chat line when a guild group forms", function()
			ns.db.ui.groupNotice = ns.db.ui.groupNotice == false
			UI.Refresh()
		end)
		rows.groups.note:SetText("One line in chat when a guildmate starts a group under Guild, Groups.")
		rows.minimap = SettingRow(page, left, Y(3), colW, "Minimap button", function()
			local m = ns.db.ui.minimap
			m.hide = not m.hide
			UI.ApplyMinimap()
			UI.Refresh()
		end)
		rows.minimap.note:SetText("Open the window with /lgs when the button is hidden.")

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
				UI.Refresh()
			end
		end
		main:SetScript("OnEnterPressed", function(self)
			self:ClearFocus()
			Save()
		end)
		main:HookScript("OnEditFocusLost", Save)

	end

	ns.Pages[#ns.Pages + 1] = {
		key = "settings", title = "Settings", build = Build, refresh = Refresh,
	}
end
