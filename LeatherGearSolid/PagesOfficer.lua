local _, ns = ...

local UI, Store, Share = ns.UI, ns.Store, ns.Share
local C = UI.C
local W, H = UI.CONTENT_W - 1, UI.CONTENT_H - 1
local PAD = 12

local ROLES = { "Tank", "Healer", "DPS" }
local CLASSES = { "Warrior", "Paladin", "Hunter", "Rogue", "Priest", "Shaman", "Mage", "Warlock", "Druid" }

local function Field(parent, text, x, y)
	local label = UI.Label(parent, text)
	label:SetPoint("TOPLEFT", x, y)
	return label
end

-- Raid team setup -------------------------------------------------------------
-- Three columns, read left to right: the places in the team, the place you picked, and the guild's members
-- to put in it. Nothing is typed to place a player: you click the place, then the member.

do
	local slots, members, card, nameEdit, count, search, hint, importButton
	local roleButtons, classChips = {}, {}
	local picked, loaded, armed
	local toggles = { fits = true, cap = true, free = true }
	local SLOT_W, CARD_W = 290, 250
	local PICK_W = W - SLOT_W - CARD_W - PAD * 2

	local function Row()
		local g = ns.G()
		return g and g.raid and picked and g.raid.rows[picked]
	end

	local function Refresh()
		local g, rows, signed = ns.G(), {}, 0
		local raid = g and g.raid
		local placed = {}
		for i, row in ipairs(raid and raid.rows or {}) do
			if row.p then
				signed = signed + 1
				placed[row.p] = i
			end
			rows[#rows + 1] = {
				n = i, role = row.r, name = row.p, player = row.p or "Open",
				playerSub = Store.RowSpec(row) or (not row.p and #row.c > 0 and ns.WantedText(row)) or "",
			}
		end
		if picked and picked > #rows then picked = #rows > 0 and #rows or nil end
		if not picked and #rows > 0 then picked = 1 end
		slots:SetData(rows)
		count:SetText(signed .. " of " .. #rows .. " places filled")
		importButton:SetShown(Store.HasRecruiter())

		local row = Row()
		card.title:SetText(row and ("Place " .. picked) or "No place picked")
		card.body:SetShown(row ~= nil)
		card.empty:SetShown(row == nil)
		if row then
			for _, b in ipairs(roleButtons) do UI.Lit(b, row.r == b.role, ns.ROLE_COLOR[b.role]) end
			for _, b in ipairs(classChips) do
				local on = false
				for _, class in ipairs(row.c) do on = on or class == b.class end
				UI.Lit(b, on, { UI.ClassRGB(b.class) })
			end
			card.player:SetText(row.p or "Nobody yet")
			if row.p then card.player:SetTextColor(ns.ClassColor(row.p)) else card.player:SetTextColor(C.muted[1], C.muted[2], C.muted[3]) end
			card.remove:SetOn(row.p ~= nil)
			card.up:SetOn(picked > 1)
			card.down:SetOn(picked < #rows)
		end
		local key = (picked or 0) .. ":" .. (raid and raid.t or 0)
		if key ~= loaded then
			loaded = key
			if not card.spec:HasFocus() then card.spec:SetText(row and Store.RowSpec(row) or "") end
			if not nameEdit:HasFocus() then nameEdit:SetText(raid and raid.name or "") end
		end

		local find, list = search:GetText():lower(), {}
		for name, m in pairs(ns.roster) do
			local fits = not row or #row.c == 0
			for _, class in ipairs(row and row.c or {}) do fits = fits or class == m.class end
			if (not toggles.fits or fits) and (not toggles.cap or m.level >= ns.LEVEL_CAP) and (not toggles.free or not placed[name])
				and (find == "" or name:lower():find(find, 1, true)) then
				list[#list + 1] = {
					name = name, player = name, level = m.level, online = m.online,
					where = placed[name] and ("place " .. placed[name]) or (m.class or ""),
				}
			end
		end
		table.sort(list, function(a, b)
			if a.online ~= b.online then return a.online end
			return a.name < b.name
		end)
		members:SetData(list)
		for key2, chip in pairs(toggles.chips) do UI.Lit(chip, toggles[key2]) end
		hint:SetText(row and ("Click a member to put them in place " .. picked .. ".") or "Pick a place on the left first.")
	end

	local function Build(page)
		-- Left: the places
		Field(page, "Raid", PAD, -PAD - 6)
		nameEdit = UI.Edit(page, 150, 26, "Raid name")
		nameEdit:SetPoint("TOPLEFT", PAD + 34, -PAD)
		nameEdit:SetMaxLetters(40)
		local function SaveName()
			local g = ns.G()
			if nameEdit:GetText() ~= (g and g.raid and g.raid.name or "") then Store.RaidName(nameEdit:GetText()) end
		end
		nameEdit:SetScript("OnEnterPressed", function(self)
			self:ClearFocus()
			SaveName()
		end)
		nameEdit:HookScript("OnEditFocusLost", SaveName)
		count = UI.Text(page, "small", C.muted)
		count:SetPoint("TOPLEFT", PAD, -PAD - 34)
		slots = UI.Table(page, SLOT_W, H - 58 - 46, {
			{ key = "n", title = "#", w = 18, align = "RIGHT", color = C.muted },
			{ key = "role", title = "Role", w = 50 },
			{ key = "player", title = "Player", sub = true },
		}, 36, {
			empty = "No places yet. Add the first one below.",
			selected = function(d) return d.n == picked end,
			onClick = function(d)
				picked, loaded = d.n, nil
				UI.Refresh()
			end,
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
		slots:SetPoint("TOPLEFT", 0, -58)
		local add = UI.Button(page, "Add a place", 110, 26, "primary")
		add:SetPoint("BOTTOMLEFT", PAD, 10)
		add:SetScript("OnClick", function()
			local n = Store.RaidAdd()
			if n then picked, loaded = n, nil end
		end)
		importButton = UI.Button(page, "Import Recruiter", 130, 26)
		importButton:SetPoint("BOTTOMLEFT", PAD + 118, 10)
		importButton:SetScript("OnClick", function(self)
			if armed and GetTime() - armed < 4 then
				armed = nil
				self.text:SetText("Import Recruiter")
				if Store.ImportRecruiter() then picked, loaded = nil, nil end
			else
				armed = GetTime()
				self.text:SetText("Click again")
				ns.After(4, function() self.text:SetText("Import Recruiter") end)
			end
		end)
		UI.Tip(importButton, "Import from the Recruiter addon", "Replaces this whole team with the roster in your Recruiter addon. Click twice.")
		local edge = UI.Line(page)
		edge:SetWidth(1)
		edge:SetPoint("TOPLEFT", SLOT_W, 0)
		edge:SetPoint("BOTTOMLEFT", SLOT_W, 0)

		-- Middle: the picked place
		card = UI.Card(page, nil, CARD_W, H - PAD * 2)
		card:SetPoint("TOPLEFT", SLOT_W + PAD, -PAD)
		card.title = UI.Text(card, "title", C.accent)
		card.title:SetPoint("TOPLEFT", 14, -12)
		card.empty = UI.Note(card, "Pick a place on the left to change it, or add a new one.")
		card.empty:SetPoint("TOPLEFT", 14, -44)
		card.empty:SetWidth(CARD_W - 28)
		local body = CreateFrame("Frame", nil, card)
		body:SetAllPoints()
		card.body = body
		local inner = CARD_W - 28

		Field(body, "Role", 14, -48)
		local bw = math.floor((inner - 12) / 3)
		for i, role in ipairs(ROLES) do
			local b = UI.Button(body, role, bw, 24, "chip")
			b:SetPoint("TOPLEFT", 14 + (i - 1) * (bw + 6), -64)
			b.role = role
			b:SetScript("OnClick", function() Store.RaidRole(picked, role) end)
			roleButtons[i] = b
		end

		Field(body, "Classes wanted in this place", 14, -104)
		for i, class in ipairs(CLASSES) do
			local col, line = (i - 1) % 3, math.floor((i - 1) / 3)
			local b = UI.Button(body, class, bw, 24, "chip")
			b:SetPoint("TOPLEFT", 14 + col * (bw + 6), -120 - line * 29)
			b.class = class
			b:SetScript("OnClick", function() Store.RaidClass(picked, class) end)
			classChips[i] = b
		end

		Field(body, "Spec", 14, -218)
		card.spec = UI.Edit(body, inner, 26, "Holy, Ret, Feral ...")
		card.spec:SetPoint("TOPLEFT", 14, -234)
		card.spec:SetMaxLetters(16)
		local function SaveSpec()
			local row = Row()
			if row and card.spec:GetText() ~= (Store.RowSpec(row) or "") then Store.RaidSpec(picked, card.spec:GetText()) end
		end
		card.spec:SetScript("OnEnterPressed", function(self)
			self:ClearFocus()
			SaveSpec()
		end)
		card.spec:HookScript("OnEditFocusLost", SaveSpec)

		Field(body, "Player", 14, -276)
		card.player = UI.Text(body, "bold")
		card.player:SetPoint("TOPLEFT", 14, -293)
		card.player:SetWidth(inner)
		card.player:SetWordWrap(false)
		card.remove = UI.Button(body, "Take the player out", inner, 26)
		card.remove:SetPoint("TOPLEFT", 14, -316)
		card.remove:SetScript("OnClick", function() Store.RaidPlayer(picked, nil) end)

		Field(body, "Order in the list", 14, -360)
		local half = math.floor((inner - 6) / 2)
		card.up = UI.Button(body, "Move up", half, 26)
		card.up:SetPoint("TOPLEFT", 14, -376)
		card.up:SetScript("OnClick", function()
			if Store.RaidMove(picked, -1) then picked, loaded = picked - 1, nil end
		end)
		card.down = UI.Button(body, "Move down", half, 26)
		card.down:SetPoint("TOPLEFT", 14 + half + 6, -376)
		card.down:SetScript("OnClick", function()
			if Store.RaidMove(picked, 1) then picked, loaded = picked + 1, nil end
		end)

		local delete = UI.Button(body, "Remove this place", inner, 26, "ghost")
		delete:SetPoint("BOTTOMLEFT", 14, 14)
		delete.text:SetTextColor(C.bad[1], C.bad[2], C.bad[3])
		delete:SetScript("OnClick", function()
			Store.RaidRemove(picked)
			loaded = nil
		end)
		local saved = UI.Note(body, "Every change is saved and shared with the guild at once.")
		saved:SetPoint("BOTTOMLEFT", 14, 50)
		saved:SetWidth(inner)

		-- Right: the guild's members to pick from
		local x = SLOT_W + CARD_W + PAD * 2
		local title = UI.Text(page, "bold", C.accent)
		title:SetPoint("TOPLEFT", x, -PAD - 2)
		title:SetText("Guild members")
		hint = UI.Note(page, "")
		hint:SetPoint("TOPLEFT", x, -PAD - 22)
		search = UI.Edit(page, PICK_W - PAD, 26, "Search a name")
		search:SetPoint("TOPLEFT", x, -PAD - 42)
		search:HookScript("OnTextChanged", function() UI.Refresh() end)
		toggles.chips = {}
		local cx = x
		for _, def in ipairs({ { "fits", "Right class", 84 }, { "cap", "Level " .. ns.LEVEL_CAP, 66 }, { "free", "Not placed", 80 } }) do
			local chip = UI.Button(page, def[2], def[3], 24, "chip")
			chip:SetPoint("TOPLEFT", cx, -PAD - 76)
			chip:SetScript("OnClick", function()
				toggles[def[1]] = not toggles[def[1]]
				UI.Refresh()
			end)
			toggles.chips[def[1]] = chip
			cx = cx + def[3] + 6
		end
		members = UI.Table(page, PICK_W + PAD, H - 118, {
			{ key = "dot", w = 14 },
			{ key = "player", sub = true },
			{ key = "level", w = 24, align = "RIGHT", color = C.sec },
		}, 34, {
			noHeader = true, empty = "Nobody matches. Turn a filter off to see more.",
			build = function(row) row.dot = UI.Dot(row, 12) end,
			onClick = function(d, button)
				if button == "RightButton" then return UI.Whisper(d.name) end
				if picked then Store.RaidPlayer(picked, d.name) end
			end,
			fill = function(row, d)
				row.dot:Set(d.online)
				row.cells.player:SetTextColor(ns.ClassColor(d.name))
				row.subs.player:SetText(d.where)
			end,
		})
		members:SetPoint("TOPLEFT", x - PAD, -118)
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "team", group = "Officers", nav = "Raid team", title = "Raid team setup",
		subtitle = "Pick a place, set what it needs, then click the member who gets it.", build = Build, refresh = Refresh,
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
		return { at = time(t) + 86400, name = g and g.raid and g.raid.name or "Barrow Deeps", note = "" }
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
		local listW = 360
		local new = UI.Button(page, "New raid night", 130, 26, "primary")
		new:SetPoint("TOPLEFT", PAD, -PAD)
		new:SetScript("OnClick", function()
			Load(nil)
			UI.Refresh()
		end)
		list = UI.Table(page, listW, H - 48, {
			{ key = "when", title = "When", sub = true },
			{ key = "answers", title = "Yes / maybe / no", w = 110, color = C.sec },
		}, 40, {
			empty = "No raid nights yet. Add the first one on the right.",
			selected = function(d) return d.id == picked end,
			onClick = function(d)
				Load(Share.Event(d.id))
				UI.Refresh()
			end,
			fill = function(row, d) row:SetAlpha(d.past and 0.6 or 1) end,
		})
		list:SetPoint("TOPLEFT", 0, -48)
		local edge = UI.Line(page)
		edge:SetWidth(1)
		edge:SetPoint("TOPLEFT", listW, 0)
		edge:SetPoint("BOTTOMLEFT", listW, 0)

		local formW = W - listW - PAD * 2
		form = UI.Card(page, nil, formW, 300)
		form:SetPoint("TOPLEFT", listW + PAD, -PAD)
		form.title = UI.Text(form, "title", C.accent)
		form.title:SetPoint("TOPLEFT", 14, -12)
		Field(form, "Raid", 14, -50)
		form.name = UI.Edit(form, formW - 28, 26, "Barrow Deeps")
		form.name:SetPoint("TOPLEFT", 14, -66)
		form.name:SetMaxLetters(40)
		form.name:HookScript("OnTextChanged", function(self) if draft then draft.name = self:GetText() end end)
		Field(form, "Day", 14, -106)
		form.day = UI.Stepper(form, 220, function(step)
			draft.at = draft.at + step * 86400
			UI.Refresh()
		end)
		form.day:SetPoint("TOPLEFT", 14, -122)
		Field(form, "Start (your local time)", 250, -106)
		form.time = UI.Stepper(form, 150, function(step)
			draft.at = draft.at + step * 1800
			UI.Refresh()
		end)
		form.time:SetPoint("TOPLEFT", 250, -122)
		Field(form, "Note for the guild", 14, -164)
		form.note = UI.Edit(form, formW - 28, 26, "Invites 15 minutes before, bring consumables ...")
		form.note:SetPoint("TOPLEFT", 14, -180)
		form.note:SetMaxLetters(200)
		form.note:HookScript("OnTextChanged", function(self) if draft then draft.note = self:GetText() end end)
		form.save = UI.Button(form, "", 150, 28, "primary")
		form.save:SetPoint("BOTTOMLEFT", 14, 14)
		form.save:SetScript("OnClick", function()
			local id = Share.SaveEvent(picked, draft.at, draft.name, draft.note)
			if id then picked = id end
		end)
		form.delete = UI.Button(form, "Remove raid night", 150, 28, "ghost")
		form.delete:SetPoint("BOTTOMRIGHT", -14, 14)
		form.delete.text:SetTextColor(C.bad[1], C.bad[2], C.bad[3])
		form.delete:SetScript("OnClick", function()
			if picked then Share.RemoveEvent(picked) end
			Load(nil)
		end)
		local shown = UI.Note(form, "Members see the raid night on Home and answer under Raids, Raid nights.")
		shown:SetPoint("BOTTOMLEFT", 14, 52)

		attendance = UI.Card(page, "Attendance", formW, 110)
		attendance:SetPoint("TOPLEFT", form, "BOTTOMLEFT", 0, -10)
		attendance.state = UI.Text(attendance, "body")
		attendance.state:SetPoint("TOPLEFT", 14, -36)
		attendance.record = UI.Button(attendance, "Record who is in the raid now", 230, 28)
		attendance.record:SetPoint("BOTTOMLEFT", 14, 14)
		attendance.record:SetScript("OnClick", function() if picked then Share.RecordAttendance(picked) end end)
		UI.Tip(attendance.record, "Record attendance", "Everyone in your raid group right now counts as having been there. Press it again later in the raid to add latecomers.")
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "plan", group = "Officers", nav = "Raid nights", title = "Plan raid nights",
		subtitle = "Set the day and time. Members answer on their own page.", build = Build, refresh = Refresh,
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
		local formW = 400
		local form = UI.Card(page, nil, formW, 290)
		form:SetPoint("TOPLEFT", PAD, -PAD)
		local head = UI.Text(form, "title", C.accent)
		head:SetPoint("TOPLEFT", 14, -12)
		head:SetText("New notice")
		Field(form, "Headline", 14, -50)
		title = UI.Edit(form, formW - 28, 26, "Raid starts 20:00 on Wednesday")
		title:SetPoint("TOPLEFT", 14, -66)
		title:SetMaxLetters(60)
		Field(form, "Text", 14, -106)
		text = UI.TextArea(form, formW - 28, 110, "What the guild should know", 300)
		text:SetPoint("TOPLEFT", 14, -122)
		local post = UI.Button(form, "Post notice", 130, 28, "primary")
		post:SetPoint("BOTTOMLEFT", 14, 14)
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
		local where = UI.Note(page, "The two newest notices show on everyone's Home page. A notice goes away by itself after 60 days.")
		where:SetPoint("TOPLEFT", PAD, -PAD - 300)
		where:SetWidth(formW)

		local listW = W - formW - PAD * 2
		list = UI.Table(page, listW, H, {
			{ key = "title", title = "Posted notices", sub = true },
			{ key = "remove", title = "", w = 70 },
		}, 40, {
			empty = "No notices posted.",
			build = function(row)
				row.remove = UI.Button(row, "Remove", 66, 22, "ghost")
				row.remove:SetPoint("RIGHT", -12, 0)
				row.remove:SetScript("OnClick", function() Share.RemoveNotice(row.data.id) end)
			end,
		})
		list:SetPoint("TOPLEFT", formW + PAD * 2, 0)
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "notices", group = "Officers", title = "Notices", subtitle = "Short messages from the officers to the whole guild.",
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
		local formW = 400
		local form = UI.Card(page, nil, formW, 400)
		form:SetPoint("TOPLEFT", PAD, -PAD)
		local head = UI.Text(form, "title", C.accent)
		head:SetPoint("TOPLEFT", 14, -12)
		head:SetText("New poll")
		Field(form, "Question", 14, -50)
		question = UI.Edit(form, formW - 28, 26, "Which raid night suits you best?")
		question:SetPoint("TOPLEFT", 14, -66)
		question:SetMaxLetters(120)
		Field(form, "Answers (two or more)", 14, -106)
		for i = 1, 5 do
			local edit = UI.Edit(form, formW - 28, 26, i <= 2 and ("Answer " .. i) or ("Answer " .. i .. " (optional)"))
			edit:SetPoint("TOPLEFT", 14, -122 - (i - 1) * 31)
			edit:SetMaxLetters(40)
			options[i] = edit
		end
		Field(form, "Open for", 14, -288)
		length = UI.Stepper(form, 150, function(step)
			days = math.max(1, math.min(14, days + step))
			UI.Refresh()
		end)
		length:SetPoint("TOPLEFT", 14, -304)
		local create = UI.Button(form, "Ask the guild", 130, 28, "primary")
		create:SetPoint("BOTTOMLEFT", 14, 14)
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
		local where = UI.Note(page, "Members vote under Guild, Polls, and are reminded on their Home page until they have.")
		where:SetPoint("TOPLEFT", PAD, -PAD - 410)
		where:SetWidth(formW)

		list = UI.Table(page, W - formW - PAD * 2, H, {
			{ key = "q", title = "Polls", sub = true },
			{ key = "remove", title = "", w = 70 },
		}, 40, {
			empty = "No polls yet.",
			build = function(row)
				row.remove = UI.Button(row, "Remove", 66, 22, "ghost")
				row.remove:SetPoint("RIGHT", -12, 0)
				row.remove:SetScript("OnClick", function() Share.RemovePoll(row.data.id) end)
			end,
		})
		list:SetPoint("TOPLEFT", formW + PAD * 2, 0)
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "makepoll", group = "Officers", nav = "Polls", title = "Make a poll", subtitle = "Ask the guild a question with up to five answers.",
		build = Build, refresh = Refresh,
	}
end

-- Rows of one setting each, shared by the loot rules and the personal settings

local function SettingRow(page, y, title, onClick)
	local name = UI.Text(page, "bold")
	name:SetPoint("TOPLEFT", 18, y)
	name:SetText(title)
	local note = UI.Note(page, "")
	note:SetPoint("TOPLEFT", 18, y - 20)
	note:SetWidth(W - 280)
	local button = UI.Button(page, "", 170, 28)
	button:SetPoint("TOPRIGHT", -18, y - 2)
	button:SetScript("OnClick", onClick)
	local rule = UI.Line(page)
	rule:SetHeight(1)
	rule:SetPoint("TOPLEFT", 0, y - 58)
	rule:SetPoint("TOPRIGHT", 0, y - 58)
	return { button = button, note = note }
end

local function RankName(index)
	if index == 0 then return "Guild Master" end
	for _, m in pairs(ns.roster) do
		if m.rankIndex == index then return m.rank end
	end
	return "rank " .. (index + 1)
end

-- Loot rules ---------------------------------------------------------------------

do
	local rows = {}

	local function Refresh()
		local g, me = ns.G(), ns.Me()
		local gm = ns.IsGM(me)
		rows.lock.button.text:SetText(g and g.settings.lock and "Unlock wishlists" or "Lock wishlists")
		rows.lock.note:SetText(g and g.settings.lock and ("Locked by " .. (g.settings.by or "an officer") .. ". Nobody can change their wishlist until it is unlocked.")
			or "Lock the wishlists before a raid, so nobody changes their order while loot is handed out.")
		local rank, manual = ns.OfficerRank()
		rows.rank.button.text:SetText(manual and ("Down to " .. RankName(rank)) or "Automatic")
		rows.rank.button:SetOn(gm)
		rows.rank.note:SetText(("Officers are now: Guild Master down to %s. %s %s"):format(RankName(rank),
			manual and "Set by hand." or "Automatic follows the guild's own ranks: every rank that can read officer chat.",
			gm and "Click to change it." or "Only the guild master can change this."))
	end

	local function Build(page)
		rows.lock = SettingRow(page, -18, "Wishlist lock", function() Store.SetLock(not Store.Locked()) end)
		rows.rank = SettingRow(page, -90, "Who counts as an officer", function()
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
		head:SetPoint("TOPLEFT", 18, -172)
		head:SetText("How loot is handed out")
		local rules = UI.Text(page, "body", C.sec)
		rules:SetPoint("TOPLEFT", 18, -196)
		rules:SetWidth(W - 36)
		rules:SetJustifyV("TOP")
		rules:SetSpacing(5)
		rules:SetText("1. Among the players in the raid, the lowest wishlist number wins the item.\n"
			.. "2. On the same number, the player who has received less loot wins.\n"
			.. "3. If that is the same too, they roll for it.\n"
			.. "4. An item you receive leaves your wishlist, and the rest move up.\n\n"
			.. "Officers hand out loot under Loot, Raid drops, and can undo an award under Loot, Loot history.")
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "rules", group = "Officers", title = "Loot rules", subtitle = "The guild's rules for wishlists and who may hand out loot.",
		build = Build, refresh = Refresh,
	}
end

-- Settings -----------------------------------------------------------------------

do
	local rows, main = {}, nil

	local function Refresh()
		local ui = ns.db.ui
		rows.alert.button.text:SetText(ui.alert and "On" or "Off")
		rows.minimap.button.text:SetText(ui.minimap and ui.minimap.hide and "Hidden" or "Shown")
		rows.key.button.text:SetText(ui.guildKey ~= false and "Opens this window" or "Opens the game's window")
		rows.map.button.text:SetText(ui.map ~= false and "On" or "Off")
		rows.bank.button.text:SetText(ui.bankShare ~= false and "On" or "Off")
		rows.groups.button.text:SetText(ui.groupNotice ~= false and "On" or "Off")
		if not main:HasFocus() then main:SetText(ui.main or "") end
	end

	local function Build(page)
		rows.alert = SettingRow(page, -18, "Notice when a wishlist item drops", function()
			ns.db.ui.alert = not ns.db.ui.alert
			UI.Refresh()
		end)
		rows.alert.note:SetText("A small notice and a sound when something from your wishlist drops in a raid.")
		rows.key = SettingRow(page, -90, "The guild key (J)", function()
			ns.db.ui.guildKey = ns.db.ui.guildKey == false
			UI.ApplyGuildKey()
			UI.Refresh()
		end)
		rows.key.note:SetText("The key that opens the game's guild window can open Leather Gear Solid instead. /lgs always opens it.")
		rows.minimap = SettingRow(page, -162, "Minimap button", function()
			local m = ns.db.ui.minimap
			m.hide = not m.hide
			UI.ApplyMinimap()
			UI.Refresh()
		end)
		rows.minimap.note:SetText("Open the window with /lgs or the guild key when the button is hidden.")

		rows.map = SettingRow(page, -234, "Guildmates on the world map", function()
			ns.db.ui.map = ns.db.ui.map == false
			ns.Map.Tell(true)
			ns.Map.Draw()
			UI.Refresh()
		end)
		rows.map.note:SetText("Shows where guildmates with the addon are, and shares where you are. Never inside dungeons or raids.")
		rows.bank = SettingRow(page, -306, "Share the guild bank when I open it", function()
			ns.db.ui.bankShare = ns.db.ui.bankShare == false
			UI.Refresh()
		end)
		rows.bank.note:SetText("What your rank can see in the bank is recorded when you open it, so the guild can look under Guild, Guild bank.")
		rows.groups = SettingRow(page, -378, "Chat line when a guild group forms", function()
			ns.db.ui.groupNotice = ns.db.ui.groupNotice == false
			UI.Refresh()
		end)
		rows.groups.note:SetText("One line in chat when a guildmate starts a group under Guild, Groups.")

		local name = UI.Text(page, "bold")
		name:SetPoint("TOPLEFT", 18, -450)
		name:SetText("This character is an alt of")
		local note = UI.Note(page, "Leave it empty on your main. The guild sees it on your member card. A few letters of the name are enough.")
		note:SetPoint("TOPLEFT", 18, -470)
		note:SetWidth(W - 280)
		main = UI.Edit(page, 170, 28, "Your main's name")
		main:SetPoint("TOPRIGHT", -18, -452)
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

		local about = UI.Note(page, "Everything here is shared only with members of your own guild who run the addon. A player in another guild sees that guild's data, never yours.")
		about:SetPoint("BOTTOMLEFT", 18, 16)
		about:SetWidth(W - 36)
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "settings", title = "Settings", subtitle = "Your own choices on this computer.", build = Build, refresh = Refresh,
	}
end
