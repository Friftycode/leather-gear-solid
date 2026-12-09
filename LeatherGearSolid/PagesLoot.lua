local _, ns = ...

local UI, Store = ns.UI, ns.Store
local C = UI.C
local W, H = UI.CONTENT_W - 1, UI.CONTENT_H - 1
local SIDE_W = 250

local function Icon(id)
	local _, _, _, icon = ns.Item(id)
	return icon
end

local function Note(parent, text)
	local fs = UI.Text(parent, "small", C.muted)
	fs:SetText(text)
	fs:SetJustifyV("TOP")
	return fs
end

-- Take the item out of a box holding a link or an item number; anything else stays as a search text
local function ReadItem(edit)
	local id = ns.ItemID(edit:GetText())
	if id then
		edit:SetText("")
		edit:ClearFocus()
	end
	return id
end

-- A wishlist with its tools: my own under Raids, and any member's for the officers ---------------

-- The raids loot is known from, as the item list is filtered by them
ns.WISH_RAIDS = { "All raids", "Barrow Deeps", "Hyjal Summit", "Onyxia's Lair", "Tier 1 sets", "Added by hand" }

-- Which of those a known item's source is: the name of the raid it fell in, or its label
function ns.RaidOf(source)
	local s = (source or ""):lower()
	if s:find("barrow", 1, true) then return "Barrow Deeps" end
	if s:find("hyjal", 1, true) then return "Hyjal Summit" end
	if s:find("onyxia", 1, true) then return "Onyxia's Lair" end
	if s:find("tier", 1, true) then return "Tier 1 sets" end
	return "Added by hand"
end

function ns.wishRaid()
	local picked = ns.db and ns.db.ui and ns.db.ui.wishRaid
	for _, choice in ipairs(ns.WISH_RAIDS) do
		if choice == picked and choice ~= "All raids" then return choice end
	end
	return nil
end

-- Where a member's own list stands under the lock, in a line. short: a few words, for a tile.
local DELIVERY = {
	held = { "the officers have it.", "with the officers" },
	waiting = { "not with an officer yet. It is sent by itself when one is online with you.", "not sent yet" },
	changed = { "changed by %s.", "changed by an officer" },
	late = { "not part of the lock yet. An officer has to take it in.", "waits for an officer" },
	unsent = { "not part of the lock, and not with an officer yet.", "not sent yet" },
	empty = { "it was empty.", "empty" },
	away = { "not on this computer. An officer hands it back.", "not on this computer" },
}
function ns.DeliveryText(short)
	local state, by = Store.Delivery()
	local text = state and DELIVERY[state]
	if not text then return nil end
	if (state == "waiting" or state == "unsent") and ns.Comm.Whispers() == false then
		return short and "Locked, cannot be sent" or "Locked: it cannot be sent. The game carries no private addon messages here: tell an officer."
	end
	return (short and "Locked, " or "Locked: ") .. text[short and 2 or 1]:format(by or "an officer")
end

-- extra: a block over the list, on the officers' page: { height, build(page), refresh() }
local function WishPage(officers, extra)
	local list, known, edit, foot, addButton, pick, popup, names, search, raidPick, raidCycle
	-- Whose list the page shows now, and whether it may be changed here
	local target, canChange = nil, false

	-- Whose list the page holds: mine, or on the officers' page the member picked there
	local function Who()
		if not officers then return ns.Me() end
		local name = ns.wishTarget
		return name and (not ns.rosterReady or ns.roster[name] ~= nil) and name or nil
	end

	local function Competition(id, who)
		local others, best = 0, nil
		for _, c in ipairs(Store.Wanters(id)) do
			if c.name ~= who then
				others = others + 1
				best = math.min(best or c.prio, c.prio)
			end
		end
		if others == 0 then return officers and "Nobody else" or "Only you" end
		return ("%d other%s, best %d"):format(others, others == 1 and "" or "s", best)
	end

	local function Refresh()
		if extra then extra.refresh() end
		local who = Who()
		local open = who ~= nil and Store.CanEdit(who) == true
		local rows, onList, place = {}, {}, who and Store.UsedFirst(who) and 1 or 0
		for _, id in ipairs(who and Store.List(who) or {}) do
			onList[id] = true
			local got = Store.Got(who, id)
			if not got then place = place + 1 end
			rows[#rows + 1] = {
				id = id, tip = id, prio = got and "" or place, icon = Icon(id), item = ns.ItemText(id),
				itemSub = got and "Received" or ns.ItemSub(id),
				comp = (got or not officers) and "" or Competition(id, who), got = got,
			}
		end
		target, canChange = who, open
		list:SetData(rows)
		-- Another member's list is not shown before the lock: only how long it is
		local hidden = who and #rows == 0 and Store.Count(who) or 0
		local count = (who and #rows > 0) and ("%d of %d items"):format(#rows, ns.MAX_WISH) or ""
		-- On a member's own page: where the list stands under the lock
		local stands = not officers and ns.DeliveryText() or nil
		foot:SetText(hidden > 0 and ("%d item%s, %s"):format(hidden, hidden == 1 and "" or "s", Store.SealInfo() and "not received yet: sent when this member is online" or "shown when the wishlists are locked")
			or stands and ((count ~= "" and (count .. ". ") or "") .. stands) or count)
		addButton:SetOn(open)

		local g, find = ns.G(), edit:GetText():lower()
		if ns.ItemID(find) then find = "" end
		local items, raid = {}, ns.RaidOf and ns.wishRaid and ns.wishRaid() or nil
		if g then
			for id, entry in pairs(g.catalog) do
				local name = ns.Item(id)
				if not onList[id] and (find == "" or name:lower():find(find, 1, true)) and (not raid or ns.RaidOf(entry.s) == raid) then
					items[#items + 1] = { id = id, tip = id, icon = Icon(id), item = ns.ItemText(id), itemSub = ns.SourceText(id, entry.s), name = name }
				end
			end
		end
		table.sort(items, function(a, b) return a.name < b.name end)
		known.empty:SetText(find ~= "" and "No match." or "Nothing has dropped here yet.")
		known:SetData(items)
		if raidPick then
			pcall(raidPick.GenerateMenu, raidPick)
			raidPick:Relabel()
		elseif raidCycle then
			raidCycle.text:SetText(raid or "All raids")
		end

		if officers then
			pick.text:SetText(who or "Pick a member")
			if popup:IsShown() then
				local want, members = search:GetText():lower(), {}
				for name in pairs(ns.roster) do
					if want == "" or name:lower():find(want, 1, true) then
						local n = Store.Count(name)
						members[#members + 1] = { name = name, player = name, n = n > 0 and n or "" }
					end
				end
				table.sort(members, function(a, b) return a.name < b.name end)
				names:SetData(members)
			end
		end
	end

	local function Add(id)
		if not id then return end
		-- With no member picked there is no list to add to: without a name it would go on the officer's own
		if officers and not target then return ns.Print("Pick a member first.") end
		local ok, why = Store.Add(id, target)
		if not ok and why then ns.Print(why) end
	end

	return {
		key = officers and "wishes" or "wish", group = officers and "Officers" or "Raids", section = not officers and "Loot" or nil,
		nav = officers and "Wishlists" or nil, title = officers and "Member wishlists" or "My wishlist", refresh = Refresh,
		build = function(page)
			local whole, PH = page, H
			if extra then
				extra.build(page)
				page = CreateFrame("Frame", nil, whole)
				page:SetPoint("TOPLEFT", 0, -extra.height)
				page:SetPoint("BOTTOMRIGHT")
				PH = H - extra.height
			end
			local bar = officers and 34 or 0
			-- What others want is the officers' to see: a member's own list shows no competition
			local cols = {
				{ key = "prio", title = "Prio", w = 30, align = "RIGHT", font = "rank", color = C.amber },
				{ key = "icon", w = 26, icon = true },
				{ key = "item", title = "Item", sub = true },
			}
			if officers then cols[#cols + 1] = { key = "comp", title = "Competition", w = 118, font = "small", color = C.sec } end
			cols[#cols + 1] = { key = "order", title = "Order", w = 112 }
			list = UI.Table(page, W - SIDE_W, PH - 24 - bar, cols, 32, {
				own = not officers,
				empty = officers and "Nothing on this wishlist." or "Your wishlist is empty. Add what you want from the list on the right, or shift-click an item into the box.",
				drag = {
					on = function() return canChange end,
					drop = function(d, to) Store.Place(d.id, to, target) end,
				},
				build = function(row)
					row.remove = UI.Button(row, "X", 24, 22, nil)
					row.remove:SetPoint("RIGHT", -12, 0)
					row.remove:SetScript("OnClick", function() Store.Remove(row.data.id, target) end)
					UI.Tip(row.remove, officers and "Remove from the wishlist" or "Remove from your wishlist")
					row.down = UI.Button(row, "Down", 46, 22)
					row.down:SetPoint("RIGHT", row.remove, "LEFT", -4, 0)
					row.down:SetScript("OnClick", function() Store.Move(row.data.id, 1, target) end)
					row.up = UI.Button(row, "Up", 34, 22)
					row.up:SetPoint("RIGHT", row.down, "LEFT", -4, 0)
					row.up:SetScript("OnClick", function() Store.Move(row.data.id, -1, target) end)
					UI.Tip(row.up, "Want it more", "Moves the item one place up.")
					UI.Tip(row.down, "Want it less", "Moves the item one place down.")
				end,
				fill = function(row, d, index)
					row.up:SetOn(canChange and index > 1)
					row.down:SetOn(canChange and index < #list.list)
					row.remove:SetOn(canChange)
					row:SetAlpha(d.got and 0.5 or 1)
				end,
			})
			list:SetPoint("TOPLEFT", 0, -bar)
			foot = Note(page, "")
			foot:SetPoint("BOTTOMLEFT", 12, 7)
			if not officers then ns.wishFoot = foot end

			local side = CreateFrame("Frame", nil, page)
			side:SetPoint("TOPRIGHT")
			side:SetPoint("BOTTOMRIGHT")
			side:SetWidth(SIDE_W)
			UI.Fill(side, { 0, 0, 0, 0.3 })
			local edge = UI.Line(side)
			edge:SetWidth(1)
			edge:SetPoint("TOPLEFT")
			edge:SetPoint("BOTTOMLEFT")
			local label = UI.Label(side, "Add item")
			label:SetPoint("TOPLEFT", 12, -8)
			edit = UI.Edit(side, SIDE_W - 30, 22, "Shift-click an item, or search")
			edit:SetPoint("TOPLEFT", 16, -24)
			edit:HookScript("OnTextChanged", function() UI.Refresh() end)
			edit:SetScript("OnEnterPressed", function(self) Add(ReadItem(self)) end)
			addButton = UI.Button(side, "Add to wishlist", SIDE_W - 24, 22, "primary")
			addButton:SetPoint("TOPLEFT", 12, -50)
			addButton:SetScript("OnClick", function()
				local id = ReadItem(edit)
				if id then Add(id) else ns.Print("Shift-click an item into the box, or type its item number.") end
			end)
			-- Which raid's loot: the three that are open, the tier sets, or what was added by hand
			raidPick = UI.Dropdown(side, SIDE_W - 24, function(root)
				for _, choice in ipairs(ns.WISH_RAIDS) do
					root:CreateRadio(choice, function() return (ns.wishRaid() or "All raids") == choice end, function()
						ns.db.ui.wishRaid = choice ~= "All raids" and choice or nil
						UI.Refresh()
					end)
				end
			end, function() return ns.wishRaid() or "All raids" end)
			if raidPick then
				raidPick:SetPoint("TOPLEFT", 12, -78)
			else
				raidCycle = UI.Button(side, "All raids", SIDE_W - 24, 22, "chip")
				raidCycle:SetPoint("TOPLEFT", 12, -78)
				raidCycle:SetScript("OnClick", function()
					local now, at = ns.wishRaid() or "All raids", 1
					for i, choice in ipairs(ns.WISH_RAIDS) do if choice == now then at = i end end
					local nextOne = ns.WISH_RAIDS[at % #ns.WISH_RAIDS + 1]
					ns.db.ui.wishRaid = nextOne ~= "All raids" and nextOne or nil
					UI.Refresh()
				end)
			end
			known = UI.Table(side, SIDE_W, PH - 106, {
				{ key = "icon", title = "", w = 24, icon = true },
				{ key = "item", title = "Known raid loot", sub = true },
				{ key = "add", title = "", w = 44 },
			}, 30, {
				empty = "No match.",
				build = function(row)
					row.add = UI.Button(row, "Add", 44, 22, "ghost")
					row.add:SetPoint("RIGHT", -12, 0)
					row.add:SetScript("OnClick", function() Add(row.data.id) end)
				end,
				fill = function(row) row.add:SetOn(canChange) end,
			})
			known:SetPoint("TOPLEFT", 0, -106)
			if not officers then ns.knownLoot = known end

			if not officers then return end
			-- Whose list: a button that opens the guild's members to pick from
			local label2 = UI.Label(page, "Member")
			label2:SetPoint("TOPLEFT", 12, -11)
			pick = UI.Button(page, "Pick a member", 220, 22)
			pick:SetPoint("TOPLEFT", 70, -6)
			popup = CreateFrame("Frame", nil, page)
			popup:SetFrameStrata("DIALOG")
			local popH = math.min(300, PH - 34)
			popup:SetSize(260, popH)
			popup:SetPoint("TOPLEFT", pick, "BOTTOMLEFT", 0, -2)
			popup:EnableMouse(true)
			UI.Box(popup, { C.bg[1], C.bg[2], C.bg[3], 0.98 }, C.line)
			popup:Hide()
			search = UI.Edit(popup, 236, 22, "Search a member", "search")
			search:SetPoint("TOPLEFT", 14, -8)
			search:HookScript("OnTextChanged", function() UI.Refresh() end)
			names = UI.Table(popup, 260, popH - 38, {
				{ key = "cls", w = 16, class = true },
				{ key = "player" },
				{ key = "n", w = 24, align = "RIGHT", font = "small", color = C.amber },
			}, 20, {
				noHeader = true, empty = "No match.",
				fill = function(row, d) row.cells.player:SetTextColor(ns.ClassColor(d.name)) end,
				onClick = function(d)
					ns.wishTarget = d.name
					popup:Hide()
					UI.Refresh()
				end,
			})
			names:SetPoint("TOPLEFT", 0, -34)
			pick:SetScript("OnClick", function()
				popup:SetShown(not popup:IsShown())
				UI.Refresh()
			end)
			whole:HookScript("OnHide", function() popup:Hide() end)
		end,
	}
end

ns.Pages[#ns.Pages + 1] = WishPage(false)
ns.WishPage = WishPage

-- The rolls on the announced drop, written into the lines of those who want it: what each of those on the
-- same number rolled and who of them wins, and a line of its own for every roll that should not have been made
local function Rolls(picked, list)
	local rolls = ns.rolls
	if not rolls or rolls.item ~= picked then return end
	local byName, tied, number = {}, 0, list[1] and list[1].prio
	for _, d in ipairs(list) do
		byName[d.name] = d
		if d.c.tie then tied = tied + 1 end
	end
	for _, r in ipairs(rolls.list) do
		local d = byName[r.name]
		local plain = r.low == 1 and r.high == 100
		if d and d.c.tie and plain and not d.roll then
			d.roll = r.roll
		else
			local why = not plain and ("Rolled %d of %d-%d, not of 1-100"):format(r.roll, r.low, r.high)
				or d and d.roll and ("Rolled again (%d): the first roll counts"):format(r.roll)
				or d and tied > 0 and ("Rolled %d, but is not on number %d"):format(r.roll, number)
				or d and ("Rolled %d: no roll is needed"):format(r.roll)
				or ("Rolled %d, but does not have it on a wishlist"):format(r.roll)
			local m = ns.roster[r.name]
			list[#list + 1] = { name = r.name, prio = "", player = r.name, playerSub = m and m.class or "", why = why, wrong = true, c = { here = true } }
		end
	end
	local top, same, waiting = nil, 0, 0
	for _, d in ipairs(list) do
		if d.c.tie and not d.wrong then
			if not d.roll then
				waiting = waiting + 1
			elseif not top or d.roll > top then
				top, same = d.roll, 1
			elseif d.roll == top then
				same = same + 1
			end
		end
	end
	for _, d in ipairs(list) do
		if d.c.tie and not d.wrong then
			if not d.roll then
				d.why = "Has not rolled yet"
			elseif waiting == 0 and d.roll == top then
				d.why, d.won = same == 1 and ("Rolled %d: wins"):format(d.roll) or ("Rolled %d: the same, roll again"):format(d.roll), same == 1
			else
				d.why = ("Rolled %d"):format(d.roll)
			end
		end
	end
end

-- Raid drops, the officers' own: the drops on the left, who wants the picked one on the right

local function Board(mode)
	local items, people, picked, head, headSub, headIcon, announce, edit
	local raid = mode == "raid"

	-- In a raid the first in line wins the drop; on the guild's wishlists it only says who stands first
	local WHY = raid and { winner = "Winner", tie = "Same number: /roll 100", away = "Not in the raid" }
		or { winner = "First in line", tie = "Same number", away = "Not in your group" }

	local function Refresh()
		local g = ns.G()
		local rows = {}
		if raid then
			for _, d in ipairs(ns.drops) do
				rows[#rows + 1] = { id = d.item, tip = d.item, icon = Icon(d.item), item = ns.ItemText(d.item),
					itemSub = date("%H:%M", d.t) .. (d.to and ("  given to " .. d.to) or ""), state = d.to and "Awarded" or "Open", drop = d }
			end
		elseif g then
			local count = {}
			for name, items in pairs(Store.Lists()) do
				for _, id in ipairs(items) do
					if not Store.Got(name, id) then count[id] = (count[id] or 0) + 1 end
				end
			end
			for id, n in pairs(count) do
				rows[#rows + 1] = { id = id, tip = id, icon = Icon(id), item = ns.ItemText(id), itemSub = ns.ItemSub(id), state = n, name = ns.Item(id) }
			end
			table.sort(rows, function(a, b)
				if a.state ~= b.state then return a.state > b.state end
				return a.name < b.name
			end)
		end
		local found
		for _, r in ipairs(rows) do
			if r.id == picked then found = true end
		end
		if not found then picked = rows[1] and rows[1].id end
		items:SetData(rows)

		local officer = ns.IsOfficer(ns.Me())
		local list = {}
		if picked then
			for _, c in ipairs(Store.Wanters(picked)) do
				local m = ns.roster[c.name]
				list[#list + 1] = { name = c.name, prio = c.prio, player = c.name, playerSub = m and m.class or "",
					why = WHY[c.winner and "winner" or c.tie and "tie" or (not c.here) and "away" or ""] or "", c = c }
			end
			if raid then Rolls(picked, list) end
		end
		-- Who wants a drop is the officers' to see
		people.officer = officer
		people:SetData(officer and list or {})
		people.empty:SetText(officer and "Nobody is waiting for this item." or "")
		headIcon:SetTexture(picked and Icon(picked) or 134400)
		head:SetText(picked and ns.ItemText(picked) or "No item picked")
		headSub:SetText(officer and picked and (#list == 0 and "Nobody has this on a wishlist." or ("On %d wishlist%s"):format(#list, #list == 1 and "" or "s")) or "")
		if announce then announce:SetOn(officer and picked ~= nil and #list > 0) end
		if edit then edit:SetShown(officer) edit.label:SetShown(officer) end
	end

	local function Announce()
		if not picked then return end
		local list = Store.Wanters(picked)
		local _, link = ns.Item(picked)
		local first = list[1]
		if not first or not first.here then return ns.Print("Nobody in the raid has this on a wishlist.") end
		-- Only what the raid has to know is said: who gets it, or who rolls for it. No numbers, nobody else.
		-- A chat line holds 255 letters: the names that fit are said whole, never one cut in half
		local text
		if first.tie then
			local said = 0
			text = (link or ns.Item(picked)) .. " /roll 100: "
			for _, c in ipairs(list) do
				local part = c.tie and ((said > 0 and ", " or "") .. c.name)
				if part and #text + #part <= 255 then text, said = text .. part, said + 1 end
			end
		else
			text = (link or ns.Item(picked)) .. " goes to " .. first.name
		end
		-- From now on the rolls in the group are kept for this drop
		ns.StartRolls(picked)
		UI.Refresh()
		local channel = IsInRaid() and "RAID" or IsInGroup() and "PARTY"
		local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
		if channel and send then pcall(send, text, channel) else ns.Print(text) end
	end

	return {
		key = mode, group = "Officers", nav = "Raid drops", refresh = Refresh,
		title = "Raid drops",
		build = function(page)
			local left = CreateFrame("Frame", nil, page)
			left:SetPoint("TOPLEFT")
			left:SetPoint("BOTTOMLEFT")
			left:SetWidth(SIDE_W + 20)
			UI.Fill(left, { 0, 0, 0, 0.3 })
			local edge = UI.Line(left)
			edge:SetWidth(1)
			edge:SetPoint("TOPRIGHT")
			edge:SetPoint("BOTTOMRIGHT")
			items = UI.Table(left, SIDE_W + 20, raid and H - 56 or H, {
				{ key = "icon", title = "", w = 24, icon = true },
				{ key = "item", title = raid and "Dropped this session" or "Wanted items", sub = true },
				{ key = "state", title = raid and "" or "Want", w = 50, align = "RIGHT", font = "small", color = C.amber },
			}, 32, {
				empty = raid and "Nothing has dropped yet. Drops in a raid show up here by themselves." or "No wishlists yet.",
				onClick = function(d) picked = d.id UI.Refresh() end,
				selected = function(d) return d.id == picked end,
			})
			items:SetPoint("TOPLEFT")
			if raid then
				edit = UI.Edit(left, SIDE_W - 10, 22, "Shift-click the item, then Enter")
				edit:SetPoint("BOTTOMLEFT", 16, 8)
				edit.label = UI.Label(left, "Add a drop by hand")
				edit.label:SetPoint("BOTTOMLEFT", edit, "TOPLEFT", -4, 4)
				edit:SetScript("OnEnterPressed", function(self)
					local id = ReadItem(self)
					if id then
						ns.AddDrop(id, true)
						picked = id
					end
				end)
			end

			local right = CreateFrame("Frame", nil, page)
			right:SetPoint("TOPLEFT", left, "TOPRIGHT")
			right:SetPoint("BOTTOMRIGHT")
			local holder = CreateFrame("Frame", nil, right)
			holder:SetSize(30, 30)
			holder:SetPoint("TOPLEFT", 14, -9)
			UI.Box(holder, C.raised, C.line)
			headIcon = holder:CreateTexture(nil, "ARTWORK")
			headIcon:SetPoint("TOPLEFT", 1, -1)
			headIcon:SetPoint("BOTTOMRIGHT", -1, 1)
			headIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
			head = UI.Text(right, "bold")
			head:SetPoint("TOPLEFT", holder, "TOPRIGHT", 10, 0)
			head:SetWidth(W - SIDE_W - 20 - 68 - (raid and 180 or 0))
			head:SetWordWrap(false)
			headSub = UI.Text(right, "small", C.muted)
			headSub:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -3)
			if raid then
				announce = UI.Button(right, "Announce in raid chat", 164, 22)
				announce:SetPoint("TOPRIGHT", -12, -13)
				announce:SetScript("OnClick", Announce)
			end
			local wide = W - SIDE_W - 20
			people = UI.Table(right, wide, H - 46, {
				{ key = "prio", title = "Prio", w = 30, align = "RIGHT", font = "rank", color = C.amber },
				{ key = "player", title = "Player", sub = true },
				{ key = "why", title = raid and "Why" or "", w = 230, font = "small", color = C.muted },
				{ key = "award", title = "", w = 76 },
			}, 32, {
				empty = "",
				build = function(row)
					if not raid then
						-- An officer goes from a name here straight to that member's list
						row.award = UI.Button(row, "Edit", 76, 22)
						row.award:SetPoint("RIGHT", -12, 0)
						row.award:SetScript("OnClick", function()
							ns.wishTarget = row.data.name
							UI.Open("wishes")
						end)
						UI.Tip(row.award, "Change this member's wishlist")
						return
					end
					row.award = UI.Button(row, "Award", 76, 22, "primary")
					row.award:SetPoint("RIGHT", -12, 0)
					row.award:SetScript("OnClick", function()
						local d = row.data
						local ok, why = Store.Award(picked, d.name, d.prio)
						if not ok then ns.Print(why) return end
						for _, drop in ipairs(ns.drops) do
							if drop.item == picked and not drop.to then drop.to = d.name break end
						end
						ns.Print(("%s goes to %s (number %d)."):format(ns.ItemText(picked), d.name, d.prio))
					end)
				end,
				fill = function(row, d)
					row.cells.player:SetTextColor(ns.ClassColor(d.name))
					local c = d.wrong and C.bad or (d.c.winner or d.won) and C.accent or d.c.tie and C.amber or C.muted
					row.cells.why:SetTextColor(c[1], c[2], c[3])
					row.award:SetShown(people.officer and not d.wrong)
					row:SetAlpha(d.c.here and 1 or 0.55)
				end,
			})
			people:SetPoint("TOPLEFT", 0, -46)
		end,
	}
end

-- Listed with the officers' pages, after the guild's wishlists
ns.RaidBoard = Board("raid")

-- Loot history -----------------------------------------------------------------

do
	local list
	local function Refresh()
		local g, rows = ns.G(), {}
		-- The wishlist number an item was handed out on is the officers' to see: it is not on a member's computer
		local officer = ns.IsOfficer(ns.Me())
		if g then
			for _, a in pairs(g.awards) do
				if not a.x then
					rows[#rows + 1] = { id = a.id, tip = a.item, at = a.at, when = date("%d.%m %H:%M", a.at), icon = Icon(a.item), item = ns.ItemText(a.item),
						to = a.to, prio = officer and Store.AwardNumber(a) or "", by = a.by }
				end
			end
			-- Passed on by a member while no officer was on: shown, and counted for nothing yet
			for id, a in pairs(Store.Unconfirmed()) do
				if not a.x and not g.awards[id] then
					rows[#rows + 1] = { id = a.id, tip = a.item, at = a.at, when = date("%d.%m %H:%M", a.at), icon = Icon(a.item), item = ns.ItemText(a.item),
						to = a.to, prio = "", by = "Unconfirmed", unsure = true,
						tipLines = { "Not confirmed by an officer yet." } }
				end
			end
		end
		table.sort(rows, function(a, b) return a.at > b.at end)
		list.officer = officer
		if list.heads and list.heads.prio then list.heads.prio:SetShown(officer) end
		list:SetData(rows)
	end
	ns.lootHistory = function() return list end
	ns.Pages[#ns.Pages + 1] = {
		key = "history", group = "Raids", section = "Loot", nav = "History", title = "Loot history", refresh = Refresh,
		build = function(page)
			list = UI.Table(page, W, H, {
				{ key = "when", title = "When", w = 90, color = C.sec },
				{ key = "icon", title = "", w = 24, icon = true },
				{ key = "item", title = "Item" },
				{ key = "to", title = "Went to", w = 150 },
				{ key = "prio", title = "Prio", w = 40, align = "RIGHT", color = C.amber },
				{ key = "by", title = "Given by", w = 140, color = C.muted },
				{ key = "undo", title = "", w = 56 },
			}, 26, {
				empty = "No loot has been handed out yet.",
				build = function(row)
					row.undo = UI.Button(row, "Undo", 56, 20)
					row.undo:SetPoint("RIGHT", -12, 0)
					row.undo:SetScript("OnClick", function() Store.Undo(row.data.id) end)
					UI.Tip(row.undo, "Undo this award", "The item goes back on the player's wishlist.")
				end,
				fill = function(row, d)
					row.cells.to:SetTextColor(ns.ClassColor(d.to))
					row:SetAlpha(d.unsure and 0.55 or 1)
					row.undo:SetShown(list.officer and not d.unsure)
				end,
			})
			list:SetPoint("TOPLEFT")
		end,
	}
end
