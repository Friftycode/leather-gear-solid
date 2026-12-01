local _, ns = ...

local UI, Share, Bank, Groups = ns.UI, ns.Share, ns.Bank, ns.Groups
local C = UI.C
local W, H = UI.CONTENT_W - 1, UI.CONTENT_H - 1
local PAD = 12

local function Icon(id)
	local _, _, _, icon = ns.Item(id)
	return icon
end

local function Money(copper)
	local gold, silver = math.floor(copper / 10000), math.floor(copper / 100) % 100
	return ("%dg %ds %dc"):format(gold, silver, copper % 100)
end

-- Guild bank -----------------------------------------------------------------
-- The bank as a member last saw it, so anyone can look anywhere. Tabs on the left, the picked tab's items
-- on the right; a search looks through every tab at once.

do
	local tabs, items, search, gold, foot
	local picked

	local function Refresh()
		local list, money = Bank.Tabs()
		local rows, found = {}, nil
		for _, tab in ipairs(list) do
			local count = 0
			for _, entry in ipairs(tab.items) do count = count + entry[2] end
			rows[#rows + 1] = { n = tab.n, name = tab.name, nameSub = ("%d items, seen %s by %s"):format(count, UI.Ago(tab.t), tab.by) }
			if tab.n == picked then found = tab end
		end
		if not found and list[1] then
			found = list[1]
			picked = found.n
		end
		tabs:SetData(rows)
		gold:SetText(money and ("Gold: " .. Money(money.c) .. "  (seen " .. UI.Ago(money.t) .. " by " .. money.by .. ")") or "")

		local find, lines = search:GetText():lower(), {}
		local function Add(tab, entry)
			local name = ns.Item(entry[1]) or ("Item " .. entry[1])
			if find == "" or name:lower():find(find, 1, true) then
				lines[#lines + 1] = { id = entry[1], icon = Icon(entry[1]), item = ns.ItemText(entry[1]), itemSub = find ~= "" and tab.name or "", count = entry[2], name = name }
			end
		end
		if find ~= "" then
			for _, tab in ipairs(list) do
				for _, entry in ipairs(tab.items) do Add(tab, entry) end
			end
		elseif found then
			for _, entry in ipairs(found.items) do Add(found, entry) end
		end
		table.sort(lines, function(a, b) return a.name < b.name end)
		items:SetData(lines)
		foot:SetText(#list == 0 and "" or (find ~= "" and (#lines .. " matches in the whole bank.") or (found.name .. ": " .. #lines .. " different items.")))
	end

	local function Build(page)
		local listW = 270
		search = UI.Edit(page, 240, 26, "Search the whole bank")
		search:SetPoint("TOPLEFT", listW + PAD, -PAD)
		search:HookScript("OnTextChanged", function() UI.Refresh() end)
		gold = UI.Text(page, "body", C.accent)
		gold:SetPoint("TOPRIGHT", -PAD, -PAD - 6)
		tabs = UI.Table(page, listW, H, {
			{ key = "name", title = "Tab", sub = true },
		}, 40, {
			empty = "Nobody with the addon has opened the guild bank yet.",
			selected = function(d) return d.n == picked and search:GetText() == "" end,
			onClick = function(d)
				picked = d.n
				search:SetText("")
				UI.Refresh()
			end,
		})
		tabs:SetPoint("TOPLEFT")
		local edge = UI.Line(page)
		edge:SetWidth(1)
		edge:SetPoint("TOPLEFT", listW, 0)
		edge:SetPoint("BOTTOMLEFT", listW, 0)
		items = UI.Table(page, W - listW, H - 46 - 28, {
			{ key = "icon", title = "", w = 24, icon = true },
			{ key = "item", title = "Item", sub = true },
			{ key = "count", title = "Count", w = 50, align = "RIGHT", color = C.accent },
		}, 32, {
			empty = "Nothing here.",
			build = function(row)
				row:HookScript("OnEnter", function(self)
					if self.data then
						GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
						GameTooltip:SetHyperlink("item:" .. self.data.id)
						GameTooltip:Show()
					end
				end)
				row:HookScript("OnLeave", GameTooltip_Hide)
			end,
		})
		items:SetPoint("TOPLEFT", listW, -46)
		foot = UI.Note(page, "")
		foot:SetPoint("BOTTOMLEFT", listW + PAD, 8)
		local how = UI.Note(page, "Updated each time a member with the addon opens the bank.")
		how:SetPoint("BOTTOMRIGHT", -PAD, 8)
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "bank", group = "Workshop", nav = "Bank", title = "Guild bank", subtitle = "What is in the guild bank, as a member last saw it.",
		build = Build, refresh = Refresh,
	}
end

-- Groups -----------------------------------------------------------------------
-- Forming a group for a dungeon or a raid inside the guild: say what and which roles are missing, and
-- guildmates answer with one click.

do
	local list, answers, form, live, what, start, close
	local needChips, roleChips = {}, {}
	local need = { Tank = true, Healer = true, DPS = true }
	local LEFT_W = 540

	local function Refresh()
		local mine, rows = Groups.Mine(), {}
		for _, group in ipairs(Groups.List()) do
			local m = ns.roster[group.leader]
			rows[#rows + 1] = {
				leader = group.leader, player = group.leader, playerSub = group.role, what = group.what, need = Groups.NeedText(group.need),
				age = UI.AgoShort(GetTime() - group.at), mine = group.mine, asked = group.asked, online = m and m.online or group.mine,
			}
		end
		list:SetData(rows)
		form:SetShown(mine == nil)
		live:SetShown(mine ~= nil)
		if mine then live.text:SetText(mine.what .. "\nNeeds: " .. Groups.NeedText(mine.need)) end
		for _, chip in ipairs(needChips) do UI.Lit(chip, need[chip.role], ns.ROLE_COLOR[chip.role]) end
		local role = Groups.MyRole()
		for _, chip in ipairs(roleChips) do UI.Lit(chip, role == chip.role, ns.ROLE_COLOR[chip.role]) end
		local people = {}
		for _, answer in ipairs(Groups.Answers()) do
			people[#people + 1] = { name = answer.name, player = answer.name, playerSub = answer.role }
		end
		answers:SetData(people)
	end

	local function Build(page)
		local card = UI.Card(page, "Your group", LEFT_W - PAD, 150)
		card:SetPoint("TOPLEFT", PAD, -PAD)
		local inner = LEFT_W - PAD - 28

		form = CreateFrame("Frame", nil, card)
		form:SetAllPoints()
		what = UI.Edit(form, inner, 26, "What are you forming? Stratholme, Barrow Deeps, a quest ...")
		what:SetPoint("TOPLEFT", 14, -34)
		what:SetMaxLetters(40)
		local label = UI.Label(form, "Still missing")
		label:SetPoint("TOPLEFT", 14, -74)
		for i, role in ipairs(Groups.ROLES) do
			local chip = UI.Button(form, role, 70, 24, "chip")
			chip:SetPoint("TOPLEFT", 96 + (i - 1) * 76, -68)
			chip.role = role
			chip:SetScript("OnClick", function()
				need[role] = not need[role]
				UI.Refresh()
			end)
			needChips[i] = chip
		end
		start = UI.Button(form, "Start a group", 130, 28, "primary")
		start:SetPoint("BOTTOMLEFT", 14, 12)
		start:SetScript("OnClick", function()
			if Groups.Post(what:GetText(), need) then
				what:SetText("")
				what:ClearFocus()
			else
				ns.Print("Say what you are forming first.")
			end
		end)

		live = CreateFrame("Frame", nil, card)
		live:SetAllPoints()
		live.text = UI.Text(live, "bold")
		live.text:SetPoint("TOPLEFT", 14, -36)
		live.text:SetWidth(inner)
		live.text:SetSpacing(6)
		live.text:SetJustifyV("TOP")
		local shown = UI.Note(live, "Guildmates with the addon see it under Guild, Groups. It closes by itself after two hours.")
		shown:SetPoint("TOPLEFT", 14, -84)
		shown:SetWidth(inner)
		close = UI.Button(live, "Close my group", 130, 28)
		close:SetPoint("BOTTOMLEFT", 14, 12)
		close:SetScript("OnClick", function() Groups.Close() end)

		list = UI.Table(page, LEFT_W, H - 150 - PAD * 2, {
			{ key = "dot", title = "", w = 14 },
			{ key = "player", title = "Leader", w = 150, sub = true },
			{ key = "what", title = "Forming" },
			{ key = "need", title = "Needs", w = 110, color = C.sec },
			{ key = "age", title = "", w = 34, font = "small", color = C.muted },
			{ key = "join", title = "", w = 84 },
		}, 38, {
			empty = "No group is forming in the guild right now.",
			build = function(row)
				row.dot = UI.Dot(row, 12)
				row.join = UI.Button(row, "I can come", 84, 24, "primary")
				row.join:SetPoint("RIGHT", -12, 0)
				row.join:SetScript("OnClick", function() Groups.Join(row.data.leader) end)
			end,
			onClick = function(d, button)
				if button == "RightButton" and not d.mine then UI.Whisper(d.leader) end
			end,
			fill = function(row, d)
				row.dot:Set(d.online and true or false)
				row.cells.player:SetTextColor(ns.ClassColor(d.leader))
				row.join:SetShown(not d.mine)
				row.join.text:SetText(d.asked and "Asked" or "I can come")
				row.join:SetOn(not d.asked)
			end,
		})
		list:SetPoint("TOPLEFT", 0, -(150 + PAD * 2))

		local sideW = W - LEFT_W - PAD
		local roleCard = UI.Card(page, "You play", sideW, 70)
		roleCard:SetPoint("TOPLEFT", LEFT_W, -PAD)
		local chipW = math.floor((sideW - 28 - 12) / 3)
		for i, role in ipairs(Groups.ROLES) do
			local chip = UI.Button(roleCard, role, chipW, 24, "chip")
			chip:SetPoint("TOPLEFT", 14 + (i - 1) * (chipW + 6), -34)
			chip.role = role
			chip:SetScript("OnClick", function()
				ns.db.ui.role = role
				UI.Refresh()
			end)
			roleChips[i] = chip
		end
		answers = UI.Table(page, sideW + PAD, H - 70 - PAD * 2, {
			{ key = "player", title = "Wants to join your group", sub = true },
			{ key = "invite", title = "", w = 70 },
		}, 38, {
			empty = "Answers to your own group show here.",
			build = function(row)
				row.invite = UI.Button(row, "Invite", 66, 24, "primary")
				row.invite:SetPoint("RIGHT", -12, 0)
				row.invite:SetScript("OnClick", function() UI.Invite(row.data.name) end)
			end,
			fill = function(row, d) row.cells.player:SetTextColor(ns.ClassColor(d.name)) end,
		})
		answers:SetPoint("TOPLEFT", LEFT_W - PAD, -(70 + PAD * 2))
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "groups", group = "Guild", title = "Groups", subtitle = "Find guildmates for a dungeon or a raid. Right-click a leader to whisper.",
		build = Build, refresh = Refresh,
	}
end

-- Polls ------------------------------------------------------------------------

do
	local list, card, make
	local picked
	local LIST_W = 300

	local function Left(poll)
		local seconds = poll.ends - ns.Now()
		if seconds <= 0 then return "Closed" end
		if seconds < 3600 then return "Open, under an hour left" end
		if seconds < 86400 then return ("Open, %d h left"):format(math.floor(seconds / 3600)) end
		return ("Open, %d d left"):format(math.floor(seconds / 86400))
	end

	local function Refresh()
		local rows, found = {}, nil
		for _, poll in ipairs(Share.Polls()) do
			local _, total = Share.Tally(poll.id)
			rows[#rows + 1] = { id = poll.id, q = poll.q, qSub = Left(poll) .. ", " .. total .. (total == 1 and " vote" or " votes"), open = poll.ends > ns.Now(), voted = Share.MyVote(poll.id) ~= nil }
			if poll.id == picked then found = poll end
		end
		if not found then
			found = Share.Polls()[1]
			picked = found and found.id
		end
		list:SetData(rows)
		make:SetShown(ns.IsOfficer(ns.Me()))

		card.question:SetText(found and found.q or "No polls yet")
		card.meta:SetText(found and ("Asked by " .. found.by .. ", " .. UI.Ago(found.at) .. ". " .. Left(found) .. ".") or "Officers ask the guild under Officers, Polls.")
		local counts, total = { 0, 0, 0, 0, 0 }, 0
		if found then counts, total = Share.Tally(found.id) end
		local mine = found and Share.MyVote(found.id)
		local open = found ~= nil and found.ends > ns.Now()
		for i, row in ipairs(card.rows) do
			local option = found and found.o[i]
			row:SetShown(option ~= nil)
			if option then
				row.button.text:SetText(option)
				row.button:SetOn(open)
				UI.Lit(row.button, mine == i)
				row.count:SetText(counts[i] .. (total > 0 and ("  (%d%%)"):format(math.floor(counts[i] / total * 100 + 0.5)) or ""))
				row.bar:SetWidth(math.max(1, math.floor(card.barW * (total > 0 and counts[i] / total or 0))))
			end
		end
		card.hint:SetText(not found and "" or open and (mine and "Your vote is counted. You can change it until the poll ends." or "Click an answer to vote.") or "This poll is closed.")
	end

	local function Build(page)
		list = UI.Table(page, LIST_W, H - 44, {
			{ key = "q", title = "Poll", sub = true },
			{ key = "mark", title = "", w = 44, font = "small" },
		}, 40, {
			empty = "No polls yet.",
			selected = function(d) return d.id == picked end,
			onClick = function(d)
				picked = d.id
				UI.Refresh()
			end,
			fill = function(row, d)
				row.cells.mark:SetText(d.open and (d.voted and "Voted" or "Vote") or "")
				local c = d.voted and C.good or C.amber
				row.cells.mark:SetTextColor(c[1], c[2], c[3])
				row:SetAlpha(d.open and 1 or 0.6)
			end,
		})
		list:SetPoint("TOPLEFT", 0, -44)
		make = UI.Button(page, "Make a poll", 110, 24)
		make:SetPoint("TOPLEFT", PAD, -PAD)
		make:SetScript("OnClick", function() UI.Open("makepoll") end)
		local edge = UI.Line(page)
		edge:SetWidth(1)
		edge:SetPoint("TOPLEFT", LIST_W, 0)
		edge:SetPoint("BOTTOMLEFT", LIST_W, 0)

		local cardW = W - LIST_W - PAD * 2
		card = UI.Card(page, nil, cardW, H - PAD * 2)
		card:SetPoint("TOPLEFT", LIST_W + PAD, -PAD)
		card.question = UI.Text(card, "title", C.accent)
		card.question:SetPoint("TOPLEFT", 14, -14)
		card.question:SetWidth(cardW - 28)
		card.question:SetHeight(44)
		card.question:SetJustifyV("TOP")
		card.meta = UI.Note(card, "")
		card.meta:SetPoint("TOPLEFT", 14, -62)
		card.barW = cardW - 28 - 260 - 90
		card.rows = {}
		for i = 1, 5 do
			local row = CreateFrame("Frame", nil, card)
			row:SetSize(cardW - 28, 30)
			row:SetPoint("TOPLEFT", 14, -92 - (i - 1) * 38)
			row.button = UI.Button(row, "", 250, 26, "chip")
			row.button:SetPoint("LEFT")
			row.button:SetScript("OnClick", function() if picked then Share.Vote(picked, i) end end)
			row.bar = row:CreateTexture(nil, "ARTWORK")
			row.bar:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.55)
			row.bar:SetPoint("LEFT", 260, 0)
			row.bar:SetHeight(12)
			row.count = UI.Text(row, "body", C.sec)
			row.count:SetPoint("RIGHT")
			card.rows[i] = row
		end
		card.hint = UI.Note(card, "")
		card.hint:SetPoint("BOTTOMLEFT", 14, 14)
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "polls", group = "Guild", title = "Polls", subtitle = "The officers ask, everyone has one vote.",
		build = Build, refresh = Refresh,
	}
end
