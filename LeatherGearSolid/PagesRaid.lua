local _, ns = ...

local UI, Store, Share = ns.UI, ns.Store, ns.Share
local C = UI.C
local W, H = UI.CONTENT_W - 1, UI.CONTENT_H - 1
local PAD = 12

local ROLE_COLOR = { Tank = { 0.62, 0.83, 1 }, ["Off-tank"] = { 0.74, 0.66, 1 }, Healer = { 0.44, 0.86, 0.55 }, DPS = { 0.95, 0.70, 0.37 } }
ns.ROLE_COLOR = ROLE_COLOR

function ns.WantedText(row)
	local parts = {}
	for _, class in ipairs(row.c) do
		local color = RAID_CLASS_COLORS and RAID_CLASS_COLORS[class:upper()]
		parts[#parts + 1] = color and ("|c" .. color.colorStr .. class .. "|r") or class
	end
	return table.concat(parts, " / ")
end

-- Raid team ------------------------------------------------------------------
-- The team as everyone sees it: one line saying how well each role is covered, then who has which place.
-- Everything else about a player is one click away on the Members page. Officers change the team on their own page.

do
	local list, summary, foot, edit, pick, fortyChip
	local chips, partChips = {}, {}
	-- Twenty places, a full Hyjal Summit team, show without scrolling
	local ROW_H = 17

	local function Refresh()
		local g, me, rows = ns.G(), ns.Me(), {}
		local teams, _, stamp = Store.Teams()
		local raid = g and Store.Team()
		local places = Store.ViewRows(raid)
		for i, chip in ipairs(chips) do
			local team = teams[i]
			chip:SetShown(not pick and team ~= nil and #teams > 1)
			if team then
				chip.id = team.id
				chip.text:SetText(team.name)
				UI.Lit(chip, raid ~= nil and team.id == raid.id)
			end
		end
		if pick then
			pick:SetShown(#teams > 1)
			pcall(pick.GenerateMenu, pick)
			pick:Relabel()
		end
		local twenties = 0
		for _, team in ipairs(teams) do if #team.rows == 20 then twenties = twenties + 1 end end
		fortyChip:SetShown(not pick and twenties >= 2)
		fortyChip:ClearAllPoints()
		fortyChip:SetPoint("TOPLEFT", PAD + #teams * 74, -5)
		UI.Lit(fortyChip, raid ~= nil and raid.id == Store.FORTY)
		-- Beside the team: the whole of it, then its halves and groups of ten, each one click away
		local parts = Store.Parts(raid)
		local x = PAD + ((pick and #teams > 1) and 170 or (not pick and #teams > 1) and (#teams + (fortyChip:IsShown() and 1 or 0)) * 74 + 8 or 0)
		for i, chip in ipairs(partChips) do
			local part = i > 1 and parts[i - 1] or nil
			chip:SetShown(#parts > 0 and (i == 1 or part ~= nil))
			if chip:IsShown() then
				chip.key = part and part.key or false
				chip.text:SetText(part and (part.name:gsub("[()]", "")) or ("%d man"):format(#raid.rows))
				chip:ClearAllPoints()
				chip:SetPoint("TOPLEFT", x + (i - 1) * 70, -5)
				UI.Lit(chip, (Store.part or false) == chip.key)
			end
		end
		local count = { Tank = { 0, 0 }, ["Off-tank"] = { 0, 0 }, Healer = { 0, 0 }, DPS = { 0, 0 } }
		local signed, on = 0, 0
		-- How many of the team are saved to each raid, and to each raid ID: one saved with another group has
		-- an ID of their own, and cannot come into the team's raid until the reset
		local ids = Share.LockCounts(raid and raid.rows or places)
		-- Looked at whole, a team of more than ten shows each group of ten under its own heading
		local whole = raid and not Store.part and #places > 10
		local groupHead
		for at, row in ipairs(places) do
			if whole and at % 10 == 1 then
				local g = math.ceil(at / 10)
				local half = raid.halves and raid.halves[math.ceil(at / 20)]
				groupHead = { heading = ("10 man %d"):format(g) .. (half and ("  |cff948a78" .. half.name .. "|r") or ""), filled = 0, size = math.min(10, #places - at + 1) }
				rows[#rows + 1] = groupHead
			end
			local m, wished = row.p and ns.roster[row.p], row.p and Store.Count(row.p) or 0
			local online
			count[row.r][2] = count[row.r][2] + 1
			if row.p then
				signed = signed + 1
				if groupHead then groupHead.filled = groupHead.filled + 1 end
				count[row.r][1] = count[row.r][1] + 1
				online = row.p == me or (m and m.online) or false
				if online then on = on + 1 end
			end
			local locks, alone = Share.TeamLocks(row.p, ids)
			rows[#rows + 1] = {
				saved = locks, savedTone = alone and C.bad or locks and #locks > 0 and C.amber or C.muted,
				savedText = not row.p and "" or not locks and "?" or #locks == 0 and "-" or Share.LocksText(locks),
				hint = row.p and not locks and "Saved raids not known: their Leather Gear Solid is older than this one, or not on." or nil,
				role = row.r, name = row.p, player = row.p or "Open", online = online,
				lead = row.ld and "Raid lead" or "", spec = Store.RowSpec(row) or "", wanted = ns.WantedText(row),
				wish = not row.p and "" or wished > 0 and (wished == 1 and "1 item" or wished .. " items") or "Empty",
			}
		end
		for _, d in ipairs(rows) do
			if d.heading then d.headingNote = ("%d / %d"):format(d.filled, d.size) end
		end
		list:SetData(rows)
		-- Off-tanks are counted on their own only where the team has such places
		local off = count["Off-tank"]
		summary:SetText(raid and ("%s:  |cff9ed4ffTanks %d/%d|r   %s|cff70db8cHealers %d/%d|r   |cfff2b35eDPS %d/%d|r   |cffccc3b0%d of %d places filled, %d online|r"):format(
			raid.name, count.Tank[1], count.Tank[2], off[2] > 0 and ("|cffbda8ffOff-tanks %d/%d|r   "):format(off[1], off[2]) or "",
			count.Healer[1], count.Healer[2], count.DPS[1], count.DPS[2], signed, #places, on) or "")
		local by = stamp and ((g.raid and g.raid.t > stamp.t) and g.raid or stamp)
		foot:SetText(raid and by and by.t > 0 and ("Changed %s by %s."):format(UI.Ago(by.t), by.by) or "")
		edit:SetShown(ns.IsOfficer(me))
	end

	local function Build(page)
		-- The game's dropdown on the top line picks the team and nothing else; where the client has no such
		-- dropdown, one chip a team. What of the team is looked at is picked on the page itself.
		pick = UI.Dropdown(page, 160, function(root)
			for _, team in ipairs((Store.Teams())) do
				root:CreateRadio(team.name, function()
					local raid = Store.Team()
					return raid ~= nil and raid.id == team.id
				end, function() Store.View(team.id) end)
			end
			-- A forty is two of the teams of twenty: one line for each two
			for _, pair in ipairs(Store.FortyPairs()) do
				root:CreateRadio(pair.name, function()
					local raid, picks = Store.Team(), Store.FortyPicks()
					return raid ~= nil and raid.id == Store.FORTY and picks[1] == pair.a and picks[2] == pair.b
				end, function()
					Store.FortySet(pair.a, pair.b)
				end)
			end
		end, function()
			local raid = Store.Team()
			return raid and (raid.id == Store.FORTY and Store.FortyName() or raid.name) or ""
		end)
		if pick then pick:SetPoint("TOPLEFT", PAD, -4) end
		for i = 1, Store.MAX_TEAMS do
			local chip = UI.Button(page, "", 70, 22, "chip")
			chip:SetPoint("TOPLEFT", PAD + (i - 1) * 74, -5)
			chip:SetScript("OnClick", function(self) Store.View(self.id) end)
			chips[i] = chip
		end
		-- Where the client has no dropdown: the forty of the first two teams of twenty
		fortyChip = UI.Button(page, "40 man", 70, 22, "chip")
		fortyChip:SetScript("OnClick", function() Store.FortyView() end)
		for i = 1, 7 do
			local chip = UI.Button(page, "", 66, 22, "chip")
			chip:SetScript("OnClick", function(self)
				local raid = Store.Team()
				if raid then Store.View(raid.id, self.key or nil) end
			end)
			partChips[i] = chip
		end
		ns.raidPick, ns.raidPartChips, ns.raidFortyChip = pick, partChips, fortyChip
		local top = 30
		list = UI.Table(page, W, H - top - 30, {
			{ key = "dot", title = "", w = 14 },
			{ key = "cls", title = "", w = 16, class = true },
			{ key = "role", title = "Role", w = 54 },
			{ key = "player", title = "Player" },
			{ key = "lead", title = "", w = 58, color = C.accent },
			{ key = "spec", title = "Spec", w = 96 },
			{ key = "wanted", title = "Class", w = 110 },
			{ key = "savedText", title = "Saved", w = 80 },
			{ key = "wish", title = "Wishlist", w = 64 },
		}, ROW_H, {
			empty = "The guild has no raid team yet. Officers set it up under Officers, Raid team.",
			build = function(row) row.dot = UI.Dot(row, 12) end,
			onClick = function(d, button)
				if d.name and button == "RightButton" then UI.Whisper(d.name) end
			end,
			fill = function(row, d)
				row.dot:Set(d.online)
				local rc = ROLE_COLOR[d.role] or C.text
				row.cells.role:SetTextColor(rc[1], rc[2], rc[3])
				if d.name then
					row.cells.player:SetTextColor(ns.ClassColor(d.name))
				else
					row.cells.player:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
				end
				local wc = d.wish == "Empty" and C.amber or C.sec
				row.cells.wish:SetTextColor(wc[1], wc[2], wc[3])
				local sc = d.savedTone or C.muted
				row.cells.savedText:SetTextColor(sc[1], sc[2], sc[3])
			end,
		})
		list:SetPoint("TOPLEFT", 0, -top)
		ns.raidTable = list
		foot = UI.Note(page, "")
		foot:SetPoint("TOPRIGHT", -PAD, -10)
		summary = UI.Text(page, "bold", C.accent)
		summary:SetPoint("BOTTOMLEFT", PAD + 4, 10)
		edit = UI.Button(page, "Change the team", 130, 22)
		edit:SetPoint("BOTTOMRIGHT", -PAD, 5)
		edit:SetScript("OnClick", function() UI.Open("team") end)
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "roster", group = "Raids", section = "Raid", title = "Raid team",
		build = Build, refresh = Refresh,
	}
end

-- Raid nights ----------------------------------------------------------------
-- The planned raids on the left; the one you pick on the right, with your answer and everyone else's.

do
	local events, people, card, pastChip, plan
	local picked, past = nil, false
	local LIST_W = 260
	local CARD_H = 116
	local LABEL = { yes = "Coming", maybe = "Maybe", no = "Can't" }
	local ORDER = { yes = 1, maybe = 2, no = 3, none = 4 }
	local COLOR = { yes = C.good, maybe = C.amber, no = C.bad, none = C.muted }

	local function Refresh()
		local g, me = ns.G(), ns.Me()
		local list, rows = Share.Events(past), {}
		local found
		for _, e in ipairs(list) do
			-- A raid night without sign-ups has no answers, whatever was answered before it was made so
			local mine = not e.ns and Share.Answer(e.id, me) or nil
			rows[#rows + 1] = { id = e.id, when = ns.When(e.at), whenSub = e.name, mine = mine and LABEL[mine] or ((past or e.ns) and "" or "No answer"), status = mine or "none" }
			if e.id == picked then found = e end
		end
		if not found then
			found = list[1]
			picked = found and found.id
		end
		events:SetData(rows)
		UI.Lit(pastChip, past)
		plan:SetShown(ns.IsOfficer(me))

		card.name:SetText(found and found.name or (past and "No past raid nights" or "No raid night is planned"))
		card.when:SetText(found and ns.When(found.at, found.to) or "")
		card.note:SetText(found and (found.note or "") or "Officers plan raid nights in Officers, Raid nights.")
		card.by:SetText(found and ("Planned by " .. found.by) or "")
		local mine = found and Share.Answer(found.id, me)
		for _, b in ipairs(card.buttons) do
			b:SetShown(found ~= nil and not past and not found.ns)
			UI.Lit(b, mine == b.status, b.color)
		end

		local who, seen, unsure = {}, {}, false
		if found and g then
			local came = {}
			for _, name in ipairs(found.came or {}) do came[name] = true end
			local slot = Store.TeamRoles()
			-- An answer a guildmate passed on, that neither the member nor an officer has said, counts for
			-- nothing. It is shown beside the one that counts, where attendance stands once it is taken.
			local passed = {}
			for _, r in pairs(not found.ns and Share.Unconfirmed("G") or {}) do
				if r.e == found.id then
					passed[r.n] = r.s
					unsure = true
				end
			end
			local function Add(name, status)
				if seen[name] then return end
				seen[name] = true
				local m = ns.roster[name]
				if found.ns then status = "none" end
				who[#who + 1] = {
					name = name, player = name, status = status, answer = found.ns and "" or LABEL[status] or "No answer", role = slot[name] or "",
					passed = not found.came and passed[name] and LABEL[passed[name]] or nil,
					hint = not found.came and passed[name] and ("Unconfirmed: a guildmate's addon passed this answer on. It counts when " .. name .. "'s own addon says it, or an officer's.") or nil,
					online = m and m.online or false, there = found.came and (came[name] and "Was there" or "Missed") or passed[name] and LABEL[passed[name]] or "",
				}
			end
			for _, r in pairs(not found.ns and Share.Counted("G") or {}) do
				if r.e == found.id then Add(r.n, r.s) end
			end
			for name in pairs(passed) do Add(name, "none") end
			for name in pairs(slot) do Add(name, "none") end
			for name in pairs(came) do Add(name, "none") end
		end
		table.sort(who, function(a, b)
			if a.status ~= b.status then return ORDER[a.status] < ORDER[b.status] end
			return a.name < b.name
		end)
		people:SetData(who)
		if people.heads.answer then people.heads.answer:SetShown(not (found and found.ns)) end
		-- One column for both: attendance of a night that is over, unconfirmed answers to one that is to come
		if people.heads.there then
			people.heads.there:SetText(found and found.came and "Attendance" or "Unconfirmed")
			people.heads.there:SetShown(found ~= nil and (found.came ~= nil or unsure))
		end
		local counts = found and not found.ns and ns.Counts(found.id)
		card.counts:SetText(counts and ("%d coming, %d maybe, %d can't"):format(counts.yes, counts.maybe, counts.no) or "")
		-- The unconfirmed on a line of their own under it: beside the buttons there is room for one short line
		local apart = counts and counts.unsure > 0
		card.unsure:SetText(apart and ("%d unconfirmed"):format(counts.unsure) or "")
		card.counts:ClearAllPoints()
		card.counts:SetPoint("BOTTOMRIGHT", -14, apart and 23 or 16)
	end

	local function Build(page)
		pastChip = UI.Button(page, "Past raid nights", 116, 22, "chip")
		pastChip:SetPoint("TOPLEFT", PAD, -9)
		pastChip:SetScript("OnClick", function()
			past, picked = not past, nil
			UI.Refresh()
		end)
		plan = UI.Button(page, "Plan raid nights", 116, 22)
		plan:SetPoint("TOPLEFT", PAD + 122, -9)
		plan:SetScript("OnClick", function() UI.Open("plan") end)
		events = UI.Table(page, LIST_W, H - 38, {
			{ key = "when", title = "When", sub = true },
			{ key = "mine", title = "You", w = 62, font = "small" },
		}, 32, {
			empty = "Nothing here yet.",
			selected = function(d) return d.id == picked end,
			onClick = function(d)
				picked = d.id
				UI.Refresh()
			end,
			fill = function(row, d)
				local c = COLOR[d.status]
				row.cells.mine:SetTextColor(c[1], c[2], c[3])
			end,
		})
		events:SetPoint("TOPLEFT", 0, -38)

		local cardW = W - LIST_W - PAD * 2
		card = UI.Card(page, nil, cardW, CARD_H)
		card:SetPoint("TOPLEFT", LIST_W + PAD, -8)
		card.name = UI.Text(card, "title", C.accent)
		card.name:SetPoint("TOPLEFT", 14, -10)
		card.when = UI.Text(card, "bold")
		card.when:SetPoint("TOPLEFT", 14, -32)
		card.by = UI.Text(card, "small", C.muted)
		card.by:SetPoint("TOPRIGHT", -14, -14)
		card.note = UI.Note(card, "", C.sec)
		card.note:SetPoint("TOPLEFT", 14, -50)
		card.note:SetWidth(cardW - 28)
		card.note:SetHeight(26)
		card.buttons = {}
		for i, answer in ipairs(ns.ANSWERS) do
			local b = UI.Button(card, answer[2], 86, 24, "chip")
			b:SetPoint("BOTTOMLEFT", 14 + (i - 1) * 92, 10)
			b.status, b.color = answer[1], answer[3]
			b:SetScript("OnClick", function() if picked then Share.Sign(picked, answer[1]) end end)
			card.buttons[i] = b
		end
		card.counts = UI.Text(card, "small", C.muted)
		card.counts:SetPoint("BOTTOMRIGHT", -14, 16)
		card.unsure = UI.Text(card, "small", C.muted)
		card.unsure:SetPoint("BOTTOMRIGHT", -14, 9)

		people = UI.Table(page, cardW + PAD, H - 8 - CARD_H - 6, {
			{ key = "dot", title = "", w = 14 },
			{ key = "cls", title = "", w = 16, class = true },
			{ key = "player", title = "Player" },
			{ key = "answer", title = "Answer", w = 80 },
			{ key = "role", title = "Team place", w = 80 },
			{ key = "there", title = "Attendance", w = 80, color = C.sec },
		}, 20, {
			empty = "Nobody has answered yet.",
			build = function(row) row.dot = UI.Dot(row, 12) end,
			onClick = function(d, button)
				if button == "RightButton" then UI.Whisper(d.name) end
			end,
			fill = function(row, d)
				row.dot:Set(d.online)
				row.cells.player:SetTextColor(ns.ClassColor(d.name))
				local c = COLOR[d.status]
				row.cells.answer:SetTextColor(c[1], c[2], c[3])
				local rc = ROLE_COLOR[d.role] or C.muted
				row.cells.role:SetTextColor(rc[1], rc[2], rc[3])
				local tc = d.passed and C.muted or C.sec
				row.cells.there:SetTextColor(tc[1], tc[2], tc[3])
			end,
		})
		people:SetPoint("TOPLEFT", LIST_W, -(8 + CARD_H + 6))
		local edge = UI.Line(page)
		edge:SetWidth(1)
		edge:SetPoint("TOPLEFT", LIST_W, 0)
		edge:SetPoint("BOTTOMLEFT", LIST_W, 0)
		ns.nightsPeople = people
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "nights", group = "Raids", section = "Raid", title = "Raid nights",
		build = Build, refresh = Refresh,
	}
end

-- Gear check -----------------------------------------------------------------
-- What each raider wears, as their own addon reports it: the average item level, empty slots and slots
-- without an enchant. The card on the right lists every slot of the player you click, each with what it is
-- enchanted with.

do
	local list, card, foot, teamChip, search
	local picked, teamOnly = nil, true
	local Gear = ns.Gear
	local CARD_W = 360
	local EMPTY = "Nobody to show. The raid team is set under Officers, Raid team."

	local function Refresh()
		local g, rows, names = ns.G(), {}, {}
		if g then
			for name, role in pairs(Store.TeamRoles()) do names[name] = role end
			if not teamOnly then
				for name in pairs(g.gear or {}) do names[name] = names[name] or "" end
			end
		end
		local find = search:GetText():lower()
		for name, role in pairs(names) do
			if find == "" or name:lower():find(find, 1, true) or role:lower():find(find, 1, true) then
				local sheet, m = Gear.Of(name), ns.roster[name]
				-- The Onyxia key, as the member's own addon tells it with their professions
				local profile = Share.Profile(name)
				rows[#rows + 1] = {
					name = name, player = name, role = role, online = m and m.online or false,
					il = sheet and ("%.1f"):format(sheet.il / 10) or "", ilNumber = sheet and sheet.il or -1,
					ony = Share.OnyxiaText(profile, "Yes", "No"), steps = Share.OnyxiaSteps(profile),
					miss = sheet and (#sheet.miss > 0 and #sheet.miss or "") or "",
					shared = sheet ~= nil or profile ~= nil,
				}
			end
		end
		table.sort(rows, function(a, b)
			if a.ilNumber ~= b.ilNumber then return a.ilNumber > b.ilNumber end
			return a.name < b.name
		end)
		list.empty:SetText(find ~= "" and "Nobody matches." or EMPTY)
		list:SetData(rows)
		-- The button says what a click shows, as the bank's log button does
		teamChip.text:SetText(teamOnly and "Show everyone" or "Raid team only")

		-- The card is the picked player's while that player is in the list, else the first one's
		local listed = false
		for _, d in ipairs(rows) do listed = listed or d.name == picked end
		local name = listed and picked or (rows[1] and rows[1].name)
		local sheet = name and Gear.Of(name)
		card.name:SetText(name or "Nobody picked")
		card.who = name or false
		card.armory:SetShown(name ~= nil)
		if name then card.name:SetTextColor(ns.ClassColor(name)) end
		card.what:SetText(not name and "" or not sheet and "Has not shared gear. It comes from their own addon."
			or ("Item level %.1f, shared %s"):format(sheet.il / 10, UI.Ago(sheet.t)))
		local missing, empty = {}, {}
		for _, slot in ipairs(sheet and sheet.miss or {}) do missing[slot] = true end
		for _, slot in ipairs(sheet and Gear.Empty(sheet) or {}) do empty[slot] = true end
		local stats = sheet and sheet.st
		card.statsHead:SetShown(stats ~= nil)
		card.statsRule:SetShown(stats ~= nil)
		for i, line in ipairs(card.stats) do
			line:SetShown(stats ~= nil)
			if stats then line.value:SetText(Gear.StatText(sheet, i)) end
		end
		for i, line in ipairs(card.lines) do
			local slot = Gear.SLOTS[i]
			line:SetShown(sheet ~= nil)
			if sheet then
				local id = sheet.items[slot]
				local link = id > 0 and Gear.Link(sheet, slot) or false
				line.value:SetText(link and ns.ItemText(id, link) or (empty[slot] and "|cffff594dEmpty|r" or "|cff948a78Empty|r"))
				local worn = Gear.Enchant(sheet, slot)
				local fc = worn and C.good or C.amber
				line.flag:SetText(worn or (missing[slot] and "No enchant") or "")
				line.flag:SetTextColor(fc[1], fc[2], fc[3])
				line.link = link
			end
		end
	end

	local function Build(page)
		teamChip = UI.Button(page, "Show everyone", 110, 22, "chip")
		teamChip:SetPoint("TOPLEFT", PAD, -9)
		teamChip:SetScript("OnClick", function()
			teamOnly = not teamOnly
			UI.Refresh()
		end)
		search = UI.Edit(page, 170, 22, "Name, role", "search")
		search:SetPoint("LEFT", teamChip, "RIGHT", 12, 0)
		search:HookScript("OnTextChanged", function() UI.Refresh() end)
		ns.gearSearch = search
		list = UI.Table(page, W - CARD_W - PAD, H - 38, {
			{ key = "dot", title = "", w = 14 },
			{ key = "cls", title = "", w = 16, class = true },
			{ key = "player", title = "Player" },
			{ key = "role", title = "Role", w = 48 },
			{ key = "il", title = "iLvl", w = 38, align = "RIGHT", color = C.accent },
			{ key = "ony", title = "Ony key", w = 56, align = "RIGHT" },
			{ key = "miss", title = "No ench.", w = 54, align = "RIGHT", color = C.amber },
		}, 22, {
			empty = EMPTY,
			build = function(row) row.dot = UI.Dot(row, 12) end,
			selected = function(d) return d.name == picked end,
			onClick = function(d, button)
				picked = d.name
				if button == "RightButton" then UI.Whisper(d.name) end
				UI.Refresh()
			end,
			fill = function(row, d)
				row.dot:Set(d.online)
				row.cells.player:SetTextColor(ns.ClassColor(d.name))
				local rc = ns.ROLE_COLOR[d.role] or C.muted
				row.cells.role:SetTextColor(rc[1], rc[2], rc[3])
				local oc = (d.ony == "Yes" or d.ony == "Worn") and C.good or (d.ony == "In bag" or d.ony == "In bank") and C.amber or C.bad
				row.cells.ony:SetTextColor(oc[1], oc[2], oc[3])
				row:SetAlpha(d.shared and 1 or 0.6)
			end,
		})
		list:SetPoint("TOPLEFT", 0, -38)
		ns.gearList = list

		-- Every slot in two columns, so the whole sheet is in view at once
		card = UI.Card(page, nil, CARD_W, H - 16)
		card:SetPoint("TOPRIGHT", -PAD, -8)
		ns.gearCard = card
		card.name = UI.Text(card, "title")
		card.name:SetPoint("TOPLEFT", 14, -10)
		card.name:SetWidth(CARD_W - 28 - 84)
		-- The member's page on the armory, as a link to copy
		card.armory = UI.Button(card, "Armory", 76, 22)
		card.armory:SetPoint("TOPRIGHT", -12, -9)
		card.armory:SetScript("OnClick", function()
			local link = card.who and ns.ArmoryLink(card.who)
			if link then UI.Copy(card.who .. " on the armory", link) end
		end)
		UI.Tip(card.armory, "Armory", "Shows the link to this character's page on the game's armory, to copy into a browser.")
		card.name:SetWordWrap(false)
		card.what = UI.Note(card, "", C.sec)
		card.what:SetPoint("TOPLEFT", 14, -31)
		card.what:SetWidth(CARD_W - 28)
		local rule = UI.Line(card)
		rule:SetHeight(1)
		rule:SetPoint("TOPLEFT", 14, -48)
		rule:SetPoint("TOPRIGHT", -14, -48)
		card.lines = {}
		local colW = math.floor((CARD_W - 28 - 12) / 2)
		local perCol = math.ceil(#Gear.SLOTS / 2)
		for i, slot in ipairs(Gear.SLOTS) do
			local col, line_ = math.floor((i - 1) / perCol), (i - 1) % perCol
			local line = CreateFrame("Frame", nil, card)
			line:SetSize(colW, 26)
			line:SetPoint("TOPLEFT", 14 + col * (colW + 12), -54 - line_ * 27)
			line.label = UI.Label(line, Gear.NAMES[slot])
			line.label:SetPoint("TOPLEFT", 0, -1)
			-- The enchant beside the slot's name, in the room the name leaves
			line.flag = UI.Text(line, "small", C.amber)
			line.flag:SetPoint("TOPRIGHT", 0, -1)
			line.flag:SetJustifyH("RIGHT")
			line.flag:SetWordWrap(false)
			line.flag:SetWidth(colW - math.ceil(line.label:GetStringWidth()) - 6)
			line.value = UI.Text(line, "small")
			line.value:SetPoint("TOPLEFT", 0, -13)
			line.value:SetWidth(colW)
			line.value:SetWordWrap(false)
			line:EnableMouse(true)
			line:SetScript("OnEnter", function(self)
				if self.link then
					GameTooltip:SetOwner(self, "ANCHOR_LEFT")
					GameTooltip:SetHyperlink(self.link)
					GameTooltip:Show()
				end
			end)
			line:SetScript("OnLeave", GameTooltip_Hide)
			card.lines[i] = line
		end
		-- Under the gear: the character's numbers, as the character window has them
		local top = -54 - perCol * 27 - 8
		card.statsHead = UI.Label(card, "Stats")
		card.statsHead:SetPoint("TOPLEFT", 14, top)
		card.statsRule = UI.Line(card)
		card.statsRule:SetHeight(1)
		card.statsRule:SetPoint("TOPLEFT", 14, top - 15)
		card.statsRule:SetPoint("TOPRIGHT", -14, top - 15)
		card.stats = {}
		local perStat = math.ceil(#Gear.STATS / 2)
		for i, stat in ipairs(Gear.STATS) do
			local col, row = math.floor((i - 1) / perStat), (i - 1) % perStat
			local line = CreateFrame("Frame", nil, card)
			line:SetSize(colW, 15)
			line:SetPoint("TOPLEFT", 14 + col * (colW + 12), top - 20 - row * 15)
			if row % 2 == 0 then UI.Fill(line, { 1, 1, 1, 0.03 }) end
			line.label = UI.Label(line, stat[1])
			line.label:SetPoint("LEFT", 4, 0)
			line.value = UI.Text(line, "small")
			line.value:SetPoint("RIGHT", -4, 0)
			line.value:SetJustifyH("RIGHT")
			card.stats[i] = line
		end
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "gear", group = "Raids", section = "Raid", title = "Gear check",
		build = Build, refresh = Refresh,
	}
end
