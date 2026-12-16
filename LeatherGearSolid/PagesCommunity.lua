local _, ns = ...

local UI, Share, Bank = ns.UI, ns.Share, ns.Bank
local C = UI.C
local W, H = UI.CONTENT_W - 1, UI.CONTENT_H - 1
local PAD = 12

local function Icon(id)
	local _, _, _, icon = ns.Item(id)
	return icon
end

-- Like the game's money frame: each coin with its own icon, empty ones left out
local COINS = { { 10000, "Gold" }, { 100, "Silver" }, { 1, "Copper" } }
local function Money(copper)
	local parts = {}
	for i, coin in ipairs(COINS) do
		local n = i == 1 and math.floor(copper / coin[1]) or math.floor(copper / coin[1]) % 100
		if n > 0 or (i == 3 and #parts == 0) then
			parts[#parts + 1] = ("%s|TInterface\\MoneyFrame\\UI-%sIcon:13:13:2:0|t"):format(BreakUpLargeNumbers and BreakUpLargeNumbers(n) or n, coin[2])
		end
	end
	return table.concat(parts, "  ")
end

-- Guild bank
-- The bank as a member last saw it, so anyone can look anywhere.

do
	local tabs, items, search, gold, goldSeen, foot, log, logChip
	local picked
	-- False shows the picked tab's items, true its log
	local logs = false
	local GOLD = "gold"

	local function Refresh()
		local list, money = Bank.Tabs()
		local rows, found = {}, nil
		for _, tab in ipairs(list) do
			local count = 0
			for _, entry in ipairs(tab.items) do count = count + entry[2] end
			rows[#rows + 1] = { n = tab.n, name = tab.name, nameSub = ("%d item%s, seen %s by %s"):format(count, count == 1 and "" or "s", UI.Ago(tab.t), tab.by) }
			if tab.n == picked then found = tab end
		end
		-- The gold has no items, only a log: its own row once someone has read it
		local goldLog = Bank.Log(GOLD)
		if goldLog then
			rows[#rows + 1] = { n = GOLD, name = "Gold", nameSub = ("%d entries, seen %s by %s"):format(#goldLog.e, UI.Ago(goldLog.t), goldLog.by) }
		end
		local onGold = picked == GOLD and goldLog ~= nil
		if not found and not onGold and list[1] then
			found = list[1]
			picked = found.n
		end
		local showLog = logs or onGold
		tabs:SetData(rows)
		items:SetShown(not showLog)
		log:SetShown(showLog)
		logChip:SetShown(not onGold)
		logChip.text:SetText(logs and "Show items" or "Show log")
		search:SetShown(not showLog)
		if showLog then
			local record = onGold and goldLog or (found and Bank.Log("tab" .. found.n))
			local entries = {}
			for _, e in ipairs(record and record.e or {}) do
				entries[#entries + 1] = {
					name = e[2] ~= "" and e[2] or nil, who = e[2] ~= "" and e[2] or "Unknown", what = Bank.KIND[e[1]] or "", when = UI.Ago(e[5]),
					icon = not onGold and Icon(e[3]) or "Interface\\MoneyFrame\\UI-GoldIcon", tip = not onGold and e[3] or nil,
					item = onGold and Money(e[3]) or ns.ItemText(e[3]), count = not onGold and e[4] or "",
				}
			end
			log.empty:SetText(onGold and "No gold has gone in or out." or "Nobody with the addon has read this tab's log yet. It is read when the bank is opened.")
			log:SetData(entries)
			gold:SetText(money and Money(money.c) or "")
			goldSeen:SetText(money and ("Seen " .. UI.Ago(money.t)) or "")
			goldSeen.by = money and money.by
			foot:SetText(record and ("%s log: the last %d, seen %s by %s."):format(onGold and "Gold" or found.name, #entries, UI.Ago(record.t), record.by) or "")
			return
		end
		gold:SetText(money and Money(money.c) or "")
		goldSeen:SetText(money and ("Seen " .. UI.Ago(money.t)) or "")
		goldSeen.by = money and money.by

		local find, lines = search:GetText():lower(), {}
		local function Add(tab, entry)
			local name = ns.Item(entry[1]) or ("Item " .. entry[1])
			if find == "" or name:lower():find(find, 1, true) then
				lines[#lines + 1] = { id = entry[1], tip = entry[1], icon = Icon(entry[1]), item = ns.ItemText(entry[1]), itemSub = find ~= "" and tab.name or "", count = entry[2], name = name }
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
		local listW = 240
		search = UI.Edit(page, 220, 22, "Search the whole bank", "search")
		search:SetPoint("TOPLEFT", listW + PAD + 4, -9)
		search:HookScript("OnTextChanged", function() UI.Refresh() end)
		gold = UI.Text(page, "body", C.text)
		gold:SetPoint("TOPRIGHT", -PAD, -6)
		gold:SetWidth(W - listW - 4 - 220 - 24 - PAD * 2)
		gold:SetJustifyH("RIGHT")
		gold:SetWordWrap(false)
		goldSeen = UI.Text(page, "small", C.muted)
		goldSeen:SetPoint("TOPRIGHT", -PAD, -22)
		goldSeen:SetWidth(W - listW - 4 - 220 - 24 - PAD * 2)
		goldSeen:SetJustifyH("RIGHT")
		goldSeen:SetWordWrap(false)
		-- Who saw it is a long name, so it goes in the tooltip
		local hover = CreateFrame("Frame", nil, page)
		hover:SetPoint("TOPRIGHT", -PAD, -4)
		hover:SetSize(160, 32)
		hover:EnableMouse(true)
		hover:SetScript("OnEnter", function(self)
			if not goldSeen.by then return end
			GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
			GameTooltip:SetText("Guild bank gold", 1, 1, 1)
			GameTooltip:AddLine(goldSeen:GetText() .. " by " .. goldSeen.by, 0.8, 0.76, 0.69, true)
			GameTooltip:Show()
		end)
		hover:SetScript("OnLeave", GameTooltip_Hide)
		ns.bankPage = { gold = gold, seen = goldSeen }
		tabs = UI.Table(page, listW, H - 36, {
			{ key = "name", title = "Tab", sub = true },
		}, 32, {
			empty = "Nobody with the addon has opened the guild bank yet.",
			selected = function(d) return d.n == picked and (logs or picked == GOLD or search:GetText() == "") end,
			onClick = function(d)
				picked = d.n
				search:SetText("")
				UI.Refresh()
			end,
		})
		tabs:SetPoint("TOPLEFT")
		logChip = UI.Button(page, "Show log", listW - 24, 22)
		logChip:SetPoint("BOTTOMLEFT", 12, 8)
		logChip:SetScript("OnClick", function()
			logs = not logs
			UI.Refresh()
		end)
		UI.Tip(logChip, "Bank log", "Who put in and took out what, as the last visitor with the addon read it.")
		log = UI.Table(page, W - listW, H - 38 - 22, {
			{ key = "when", title = "When", w = 70, color = C.muted, font = "small" },
			{ key = "who", title = "Who", w = 150 },
			{ key = "what", title = "", w = 76, color = C.sec },
			{ key = "icon", title = "", w = 18, icon = true },
			{ key = "item", title = "What" },
			{ key = "count", title = "Count", w = 44, align = "RIGHT", color = C.accent },
		}, 22, {
			empty = "Nothing here.",
			fill = function(row, d)
				if d.name then
					row.cells.who:SetTextColor(ns.ClassColor(d.name))
				else
					row.cells.who:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
				end
				local c = d.what == "Withdrew" and C.amber or C.sec
				row.cells.what:SetTextColor(c[1], c[2], c[3])
			end,
		})
		log:SetPoint("TOPLEFT", listW, -38)
		log:Hide()
		ns.bankPage.log, ns.bankPage.logChip, ns.bankPage.tabs = log, logChip, tabs
		local edge = UI.Line(page)
		edge:SetWidth(1)
		edge:SetPoint("TOPLEFT", listW, 0)
		edge:SetPoint("BOTTOMLEFT", listW, 0)
		items = UI.Table(page, W - listW, H - 38 - 22, {
			{ key = "icon", title = "", w = 24, icon = true },
			{ key = "item", title = "Item", sub = true },
			{ key = "count", title = "Count", w = 50, align = "RIGHT", color = C.accent },
		}, 28, {
			empty = "Nothing here.",
		})
		items:SetPoint("TOPLEFT", listW, -38)
		foot = UI.Note(page, "")
		foot:SetPoint("BOTTOMLEFT", listW + PAD, 6)
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "bank", group = "Guild", nav = "Bank", title = "Guild bank",
		build = Build, refresh = Refresh,
	}
end

-- Polls

do
	local list, card, make
	local picked
	local LIST_W = 280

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
		local counts, total, unsure = { 0, 0, 0, 0, 0 }, 0, 0
		if found then counts, total, unsure = Share.Tally(found.id) end
		local mine = found and Share.MyVote(found.id)
		-- A poll held unconfirmed takes no vote until its officer's addon or another confirms it
		local open = found ~= nil and found.ends > ns.Now() and not found.unsure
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
		-- A vote relayed by a guildmate counts only once its member or an officer confirms it
		local apart = unsure > 0 and ((unsure == 1 and " 1 vote is" or (" %d votes are"):format(unsure)) .. " unconfirmed and not counted.") or ""
		card.hint:SetText(not found and "" or (found.unsure and found.ends > ns.Now()) and "Votes open once an officer's addon confirms this poll." or (open and (mine and "Your vote is counted. You can change it until the poll ends." or "Click an answer to vote.") or "This poll is closed.") .. apart)
		ns.pollCard = card
	end

	local function Build(page)
		list = UI.Table(page, LIST_W, H - 38, {
			{ key = "q", title = "Poll", sub = true },
			{ key = "mark", title = "", w = 44, font = "small" },
		}, 32, {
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
		list:SetPoint("TOPLEFT", 0, -38)
		make = UI.Button(page, "Make a poll", 110, 22)
		make:SetPoint("TOPLEFT", PAD, -9)
		make:SetScript("OnClick", function() UI.Open("makepoll") end)
		local edge = UI.Line(page)
		edge:SetWidth(1)
		edge:SetPoint("TOPLEFT", LIST_W, 0)
		edge:SetPoint("BOTTOMLEFT", LIST_W, 0)

		local cardW = W - LIST_W - PAD * 2
		card = UI.Card(page, nil, cardW, H - 16)
		card:SetPoint("TOPLEFT", LIST_W + PAD, -8)
		card.question = UI.Text(card, "title", C.accent)
		card.question:SetPoint("TOPLEFT", 14, -10)
		card.question:SetWidth(cardW - 28)
		card.question:SetHeight(34)
		card.question:SetJustifyV("TOP")
		card.meta = UI.Note(card, "")
		card.meta:SetPoint("TOPLEFT", 14, -48)
		card.barW = cardW - 28 - 240 - 90
		card.rows = {}
		for i = 1, 5 do
			local row = CreateFrame("Frame", nil, card)
			row:SetSize(cardW - 28, 28)
			row:SetPoint("TOPLEFT", 14, -70 - (i - 1) * 34)
			row.button = UI.Button(row, "", 230, 26, "chip")
			row.button:SetPoint("LEFT")
			row.button:SetScript("OnClick", function() if picked then Share.Vote(picked, i) end end)
			row.bar = row:CreateTexture(nil, "ARTWORK")
			row.bar:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.55)
			row.bar:SetPoint("LEFT", 240, 0)
			row.bar:SetHeight(12)
			row.count = UI.Text(row, "body", C.sec)
			row.count:SetPoint("RIGHT")
			card.rows[i] = row
		end
		card.hint = UI.Note(card, "")
		card.hint:SetPoint("BOTTOMLEFT", 14, 10)
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "polls", group = "Guild", title = "Polls",
		build = Build, refresh = Refresh,
	}
end
