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

-- A link or item number is taken out of the box; any other text stays as a search
local function ReadItem(edit)
	local id = ns.ItemID(edit:GetText())
	if id then
		edit:SetText("")
		edit:ClearFocus()
	end
	return id
end

-- Wishlist page: my own under Raids, and any member's for the officers

ns.WISH_RAIDS = { "All raids", "Barrow Deeps", "Hyjal Summit", "Onyxia's Lair", "Tier 1 sets", "Added by hand" }

-- The raid a known item drops in, or its label
function ns.RaidOf(source)
	local s = (source or ""):lower()
	-- First, as a tier token's source also names its boss, Onyxia among them
	if s:find("tier", 1, true) then return "Tier 1 sets" end
	if s:find("barrow", 1, true) then return "Barrow Deeps" end
	if s:find("hyjal", 1, true) then return "Hyjal Summit" end
	if s:find("onyxia", 1, true) then return "Onyxia's Lair" end
	return "Added by hand"
end

function ns.wishRaid()
	local picked = ns.db and ns.db.ui and ns.db.ui.wishRaid
	for _, choice in ipairs(ns.WISH_RAIDS) do
		if choice == picked and choice ~= "All raids" then return choice end
	end
	return nil
end

-- Where a member's own list stands under the lock: { line, a few words for a tile }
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
	local target, canChange = nil, false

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
		local rows, onList = {}, {}
		for place, id in ipairs(who and Store.List(who) or {}) do
			onList[id] = true
			local got = Store.Got(who, id)
			-- A received item keeps its number: that place stays used up
			rows[#rows + 1] = {
				id = id, tip = id, prio = place, icon = Icon(id), item = ns.ItemText(id),
				itemSub = got and "Received" or ns.ItemSub(id),
				comp = (got or not officers) and "" or Competition(id, who), got = got,
			}
		end
		target, canChange = who, open
		list:SetData(rows)
		-- Another member's list is hidden before the lock; only its length is known
		local hidden = who and #rows == 0 and Store.Count(who) or 0
		local count = (who and #rows > 0) and ("%d of %d items"):format(#rows, ns.MAX_WISH) or ""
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
				if not onList[id] and not ns.SEED_GONE[id] and (find == "" or name:lower():find(find, 1, true)) and (not raid or ns.RaidOf(entry.s) == raid) then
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
		-- Without a picked member, Store.Add would put the item on the officer's own list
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
			-- Competition is for officers only; a member's own list never shows it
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

-- Marks the rolls on the announced drop: who of those tied on the top number wins, and a line
-- for each roll that should not have been made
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

-- Raid drops board, officers only

local function Board(mode)
	local items, people, picked, head, headSub, headIcon, announce, edit
	local raid = mode == "raid"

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
		-- Who wants a drop is for officers only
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
		-- Say only who gets it or who rolls: no numbers, nobody else.
		-- A chat line holds 255 characters; names that would not fit whole are left out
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

-- Not added to ns.Pages here: listed with the officers' pages, after the guild's wishlists
ns.RaidBoard = Board("raid")

-- Loot history

do
	local list
	local function Refresh()
		local g, rows = ns.G(), {}
		local officer = ns.IsOfficer(ns.Me())
		if g then
			for _, a in pairs(g.awards) do
				if not a.x then
					rows[#rows + 1] = { id = a.id, tip = a.item, at = a.at, when = date("%d.%m %H:%M", a.at), icon = Icon(a.item), item = ns.ItemText(a.item),
						to = a.to, by = a.by }
				end
			end
			-- Passed on by a member while no officer was online: shown, but counts for nothing yet
			for id, a in pairs(Store.Unconfirmed()) do
				if not a.x and not g.awards[id] then
					rows[#rows + 1] = { id = a.id, tip = a.item, at = a.at, when = date("%d.%m %H:%M", a.at), icon = Icon(a.item), item = ns.ItemText(a.item),
						to = a.to, by = "Unconfirmed", unsure = true,
						tipLines = { "Not confirmed by an officer yet." } }
				end
			end
		end
		table.sort(rows, function(a, b) return a.at > b.at end)
		list.officer = officer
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

-- How loot works
-- The officers' rules shown on one made-up raid, with the guild's current settings

do
	local rules, lock, lists, drops
	local PAD = 16
	local GOLD, GREY, END = "|cffffd100", "|cff948a78", "|r"
	-- An item's number is the place it was put in
	local LISTS = {
		{ "Aldra", { "Cloak", "Ring", "Boots" } },
		{ "Borin", { "Boots", "Ring", "Cloak" } },
		{ "Cela", { "Ring", "Boots" } },
		{ "Dorn", { "Cloak" }, "Not in the raid on night 1" },
	}

	local function Drops(byLoot)
		local tie = byLoot
			and "Aldra and Borin both have it as number 2 and have received one item each, so they /roll 100. Borin wins."
			or "Aldra and Borin both have it as number 2, so they /roll 100. Borin wins."
		local out = {
			{ "Night 1: the Cloak drops.", "Aldra has it as number 1 and wins. Dorn has it as number 1 too, but is not in the raid." },
			{ "The Boots drop.", "Borin has them as number 1 and wins." },
			{ "The Ring drops.", "Cela has it as number 1 and wins." },
			{ "Another Ring drops.", tie },
			{ "Night 2: another Cloak drops.", "Dorn is in the raid now and wins with number 1. Aldra received her Cloak, so her number 1 is empty: her Ring stays number 2 and does not move up." },
		}
		local lines = {}
		for i, drop in ipairs(out) do lines[i] = GOLD .. i .. ". " .. drop[1] .. END .. " " .. drop[2] end
		return table.concat(lines, "\n")
	end

	local function Refresh()
		local lines = {}
		for i, line in ipairs(Store.Rules()) do lines[i] = i .. ". " .. line end
		rules:SetText(table.concat(lines, "\n"))
		local at = Store.LockAt()
		local state = Store.Locked() and "The wishlists are locked now: only an officer can change one."
			or at and ("The wishlists lock " .. date("%a %d %b, %H:%M", at) .. ". Until then you change your own as you like.")
			or "The wishlists are open: you change your own as you like until the officers lock them."
		lock:SetText(("A wishlist holds up to %d items. %s"):format(ns.MAX_WISH, state))
		drops:SetText(Drops(Store.Opt("tie") == "loot"))
	end

	local function Build(page)
		local inner = W - 2 * PAD
		local top = UI.Section(page, "The rules", inner, 130)
		top:SetPoint("TOPLEFT", PAD, -12)
		rules = UI.Text(top, "body", C.text)
		rules:SetPoint("TOPLEFT", 0, -28)
		rules:SetWidth(inner)
		rules:SetJustifyH("LEFT")
		rules:SetJustifyV("TOP")
		rules:SetSpacing(4)
		lock = Note(top, "")
		lock:SetPoint("TOPLEFT", rules, "BOTTOMLEFT", 0, -10)
		lock:SetWidth(inner)

		local example = UI.Section(page, "An example", inner, 290)
		example:SetPoint("TOPLEFT", PAD, -170)
		local intro = Note(example, "Four players have made their wishlists. The number is the place each item was put in.")
		intro:SetPoint("TOPLEFT", 0, -26)
		intro:SetWidth(inner)
		local colW = math.floor((inner - 3 * 10) / 4)
		lists = {}
		for i, def in ipairs(LISTS) do
			local card = UI.Card(example, nil, colW, 80)
			card:SetPoint("TOPLEFT", (i - 1) * (colW + 10), -44)
			local name = UI.Text(card, "bold", C.text)
			name:SetPoint("TOPLEFT", 10, -8)
			name:SetText(def[1])
			local items = {}
			for n, item in ipairs(def[2]) do items[n] = GREY .. n .. "." .. END .. " " .. item end
			local body = UI.Text(card, "body", C.sec)
			body:SetPoint("TOPLEFT", 10, -26)
			body:SetWidth(colW - 20)
			body:SetJustifyH("LEFT")
			body:SetJustifyV("TOP")
			body:SetText(table.concat(items, "\n"))
			if def[3] then
				local note = Note(card, def[3])
				note:SetPoint("BOTTOMLEFT", 10, 8)
				note:SetWidth(colW - 20)
			end
			lists[i] = { name = name, body = body }
		end
		drops = UI.Text(example, "body", C.sec)
		drops:SetPoint("TOPLEFT", 0, -136)
		drops:SetWidth(inner)
		drops:SetJustifyH("LEFT")
		drops:SetJustifyV("TOP")
		drops:SetSpacing(6)
		ns.lootRules = { rules = rules, lock = lock, drops = drops, lists = lists }
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "lootrules", group = "Raids", section = "Loot", nav = "How loot works", title = "How loot works",
		build = Build, refresh = Refresh,
	}
end

-- Raid guide
-- Kept in this file: the game finds a new addon file only at startup, so a member who updates
-- and reloads while the game runs would be without it.
do
	local Guide = ns.Guide
	local PAD = 12
	local ROLE_OF = { Tank = "tk", ["Off-tank"] = "tk", Healer = "hl", DPS = "dp" }

	local function MapView(parent, w, h)
		local v = CreateFrame("Frame", nil, parent)
		v:SetSize(w, h)
		UI.Panel(v, 0.6)
		local canvas = CreateFrame("Frame", nil, v)
		canvas:SetPoint("CENTER")
		canvas:SetSize(w - 8, h - 8)
		if canvas.SetClipsChildren then canvas:SetClipsChildren(true) end
		local none = UI.Text(v, "body", C.muted)
		none:SetPoint("CENTER")
		none:SetText("No map")
		local tiles, pins = {}, {}

		local function Pin(i)
			if pins[i] then return pins[i] end
			local pin = CreateFrame("Frame", nil, canvas)
			pin:SetSize(14, 14)
			pin:SetFrameLevel(canvas:GetFrameLevel() + 5)
			local dot = pin:CreateTexture(nil, "OVERLAY")
			dot:SetAllPoints()
			if UI.HasAtlas("Waypoint-MapPin-Untracked") then
				pin:SetSize(22, 22)
				dot:SetAtlas("Waypoint-MapPin-Untracked")
			else
				dot:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 1)
			end
			pin.label = UI.Text(pin, "bold", C.accent)
			pin.label:SetPoint("LEFT", pin, "RIGHT", 3, 0)
			if pin.label.SetShadowOffset then pin.label:SetShadowOffset(1, -1) end
			pins[i] = pin
			return pin
		end

		-- pins: { { x, y, label } }, coordinates 0 to 100
		function v.Draw(_, map, list)
			for _, t in ipairs(tiles) do t:Hide() end
			for _, p in ipairs(pins) do p:Hide() end
			local drawn = Guide.HasArt(map)
			local textures
			if drawn then
				local ok, got = pcall(C_Map.GetMapArtLayerTextures, map, 1)
				textures = ok and type(got) == "table" and #got > 0 and got or nil
				drawn = textures ~= nil
			end
			none:SetShown(not drawn)
			canvas:SetShown(drawn)
			if not drawn then return false end
			local layer = C_Map.GetMapArtLayers(map)[1]
			local lw, lh = layer.layerWidth, layer.layerHeight
			local tw, th = layer.tileWidth or 256, layer.tileHeight or 256
			local scale = math.min((w - 8) / lw, (h - 8) / lh)
			canvas:SetSize(lw * scale, lh * scale)
			local cols = math.max(1, math.ceil(lw / tw))
			for i, file in ipairs(textures) do
				local t = tiles[i] or canvas:CreateTexture(nil, "ARTWORK")
				tiles[i] = t
				local c, r = (i - 1) % cols, math.floor((i - 1) / cols)
				t:ClearAllPoints()
				t:SetSize(tw * scale, th * scale)
				t:SetPoint("TOPLEFT", c * tw * scale, -r * th * scale)
				t:SetTexture(file)
				t:Show()
			end
			for i, spot in ipairs(list or {}) do
				local pin = Pin(i)
				pin:ClearAllPoints()
				pin:SetPoint("CENTER", canvas, "TOPLEFT", lw * scale * spot[1] / 100, -lh * scale * spot[2] / 100)
				pin.label:SetText(spot[3] or "")
				pin:Show()
			end
			return true
		end
		return v
	end

	local function ModelView(parent, w, h)
		local ok, m = pcall(CreateFrame, "PlayerModel", nil, parent)
		if not ok or not m then return nil end
		m:SetSize(w, h)
		local facing, zoom = 0, 1
		m:EnableMouse(true)
		m:EnableMouseWheel(true)
		-- Turned only while the mouse holds it, so nothing runs every frame otherwise
		local function Turn(self)
			local x = GetCursorPosition()
			facing = facing + (x - self.dragX) * 0.012
			self.dragX = x
			pcall(self.SetFacing, self, facing)
		end
		local function Let(self)
			self.dragX = nil
			self:SetScript("OnUpdate", nil)
		end
		m:SetScript("OnMouseDown", function(self)
			self.dragX = GetCursorPosition()
			self:SetScript("OnUpdate", Turn)
		end)
		m:SetScript("OnMouseUp", Let)
		m:SetScript("OnHide", Let)
		m:SetScript("OnMouseWheel", function(self, delta)
			zoom = math.max(0.4, math.min(2.5, zoom - delta * 0.1))
			pcall(self.SetCamDistanceScale, self, zoom)
		end)
		-- Kept so a boss the game has not loaded yet is shown once it has
		function m:Show3D(boss)
			local key = boss and ((boss.d and ("d" .. boss.d)) or (boss.npc and ("n" .. boss.npc))) or nil
			self:SetShown(key ~= nil)
			if not key then
				self.key = nil
				return
			end
			local fresh = key ~= self.key
			if fresh then
				self.key = key
				facing, zoom = 0, 1
				pcall(self.ClearModel, self)
			end
			-- Set again only while nothing has loaded: setting it restarts the model, and the page redraws
			-- on every chat line and roster change
			local okFile, file = true, nil
			if self.GetModelFileID then okFile, file = pcall(self.GetModelFileID, self) end
			if fresh or not (okFile and file) then
				if boss.d then pcall(self.SetDisplayInfo, self, boss.d) else pcall(self.SetCreature, self, boss.npc) end
			end
			pcall(self.SetFacing, self, facing)
			pcall(self.SetCamDistanceScale, self, zoom)
		end
		return m
	end

	-- Instances

	do
		local pick, bosses, detail, model, roleChips, roleText, entranceView, mapView, viewChips, spotChips, floorPick, worldButton
		local paneChips, tactics, lootPane, lootList, lootMine, lootCount
		local raidChips, floorChips = {}, {}
		local VIEWS = { { "bosses", "Bosses" }, { "entrance", "Entrance" }, { "map", "Map" } }
		local state = { boss = nil, spot = 1, floor = 1 }

		local function Ui()
			ns.db.ui.guide = ns.db.ui.guide or {}
			return ns.db.ui.guide
		end

		local function Current()
			local raids = Guide.Raids()
			local id = Ui().raid
			for _, raid in ipairs(raids) do
				if raid.id == id then return raid, raids end
			end
			return raids[1], raids
		end

		local function Role()
			if Ui().role then return Ui().role end
			local me = ns.Me()
			local ok, list = pcall(Store.Teams)
			for _, team in ipairs(ok and list or {}) do
				for _, row in ipairs(team.rows or {}) do
					if row.p == me and ROLE_OF[row.r] then return ROLE_OF[row.r] end
				end
			end
			return "tk"
		end

		local function View()
			return Ui().view or "bosses"
		end

		local function SetRaid(id)
			Ui().raid = id
			state.boss, state.spot, state.floor = nil, 1, 1
			UI.Refresh()
		end

		-- Measured with room to spare: a text put into a height it does not fit is cut, and then
		-- reports the cut height
		local function Fit(text, value)
			text:SetHeight(1000)
			text:SetText(value or "")
			local high = (value and value ~= "") and math.ceil(text:GetStringHeight() or 14) or 1
			text:SetHeight(math.max(1, high))
		end

		local function Part(head, text, value, after)
			local has = value ~= nil and value ~= ""
			head:SetShown(has)
			text:SetShown(has)
			if not has then return after end
			head:ClearAllPoints()
			head:SetPoint("TOPLEFT", after, "BOTTOMLEFT", 0, -14)
			Fit(text, value)
			return text
		end

		-- What a class can wear and wield at 60. Armor and weapons by the item's class and subclass
		-- numbers, which the game knows before the item itself is loaded.
		local ARMOR = { WARRIOR = 4, PALADIN = 4, HUNTER = 3, SHAMAN = 3, ROGUE = 2, DRUID = 2, PRIEST = 1, MAGE = 1, WARLOCK = 1 }
		local SHIELD = { WARRIOR = true, PALADIN = true, SHAMAN = true }
		local RELIC = { [7] = "PALADIN", [8] = "DRUID", [9] = "SHAMAN" }
		local WEAPONS = {
			WARRIOR = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18 },
			PALADIN = { 0, 1, 4, 5, 6, 7, 8 },
			HUNTER = { 0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 16, 18 },
			ROGUE = { 2, 3, 4, 7, 13, 15, 16, 18 },
			PRIEST = { 4, 10, 15, 19 },
			SHAMAN = { 0, 1, 4, 5, 10, 13, 15 },
			MAGE = { 7, 10, 15, 19 },
			WARLOCK = { 7, 10, 15, 19 },
			DRUID = { 4, 5, 10, 13, 15 },
		}
		local TOKENS = { Warden = { HUNTER = true, MAGE = true, DRUID = true }, Sentinel = { PALADIN = true, ROGUE = true, PRIEST = true },
			Harbinger = { WARRIOR = true, SHAMAN = true, WARLOCK = true } }
		local TOKEN_NAMES = { Warden = "Hunter, Mage, Druid", Sentinel = "Paladin, Rogue, Priest", Harbinger = "Warrior, Shaman, Warlock" }
		-- Order on the list: armor from head to feet, then jewelry, then weapons; tokens and the rest last
		local SLOT_ORDER = { INVTYPE_HEAD = 1, INVTYPE_SHOULDER = 2, INVTYPE_CLOAK = 3, INVTYPE_CHEST = 4, INVTYPE_ROBE = 4, INVTYPE_WRIST = 5,
			INVTYPE_HAND = 6, INVTYPE_WAIST = 7, INVTYPE_LEGS = 8, INVTYPE_FEET = 9, INVTYPE_NECK = 10, INVTYPE_FINGER = 11, INVTYPE_TRINKET = 12,
			INVTYPE_2HWEAPON = 13, INVTYPE_WEAPON = 14, INVTYPE_WEAPONMAINHAND = 15, INVTYPE_WEAPONOFFHAND = 16, INVTYPE_SHIELD = 17,
			INVTYPE_HOLDABLE = 18, INVTYPE_RANGED = 19, INVTYPE_RANGEDRIGHT = 19, INVTYPE_THROWN = 19, INVTYPE_RELIC = 20 }
		local weaponSets = {}
		for class, list in pairs(WEAPONS) do
			weaponSets[class] = {}
			for _, sub in ipairs(list) do weaponSets[class][sub] = true end
		end

		local function Instant(id)
			local fn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
			if not fn then return end
			local ok, _, kind, subName, loc, _, classID, subID = pcall(fn, id)
			if ok then return kind, subName, loc, classID, subID end
		end

		local function Token(id)
			local name = ns.Item(id)
			for word in pairs(TOKENS) do
				if name:find("of the " .. word, 1, true) and name:find("^Corrupted ") then return word end
			end
		end

		-- true, false, or nil when the game cannot tell yet
		local function CanUse(id, class)
			if not class then return nil end
			local word = Token(id)
			if word then return TOKENS[word][class] == true end
			local known = ns.seedInfo[id]
			if known then return known[2]:upper() == class end
			local _, _, loc, classID, subID = Instant(id)
			if classID == 4 then
				if subID == 6 then return SHIELD[class] == true end
				if RELIC[subID] then return RELIC[subID] == class end
				if subID and subID >= 1 and subID <= 4 and loc ~= "INVTYPE_CLOAK" then return subID <= (ARMOR[class] or 1) end
				return true
			elseif classID == 2 then
				return subID ~= nil and weaponSets[class] and weaponSets[class][subID] == true or false
			end
			return nil
		end

		local function LootLine(id, class)
			local word = Token(id)
			if word then return "Tier token: " .. TOKEN_NAMES[word], CanUse(id, class) end
			local _, subName, loc = Instant(id)
			local slot = ns.Slot(id)
			if slot == "" and loc and loc ~= "" then slot = _G[loc] or "" end
			local kind = (type(subName) == "string" and subName ~= "" and subName ~= "Miscellaneous" and subName ~= slot) and subName or nil
			local line = slot ~= "" and (kind and (slot .. ", " .. kind) or slot) or (kind or ns.SourceText(id))
			return line, CanUse(id, class)
		end

		local function MyClass()
			if type(UnitClass) ~= "function" then return nil end
			local _, class = UnitClass("player")
			return type(class) == "string" and class or nil
		end

		local function OnWish(id)
			for _, have in ipairs(Store.List(ns.Me())) do
				if have == id then return true end
			end
			return false
		end

		local function ToggleWish(id)
			if OnWish(id) then
				Store.Remove(id)
			else
				local ok, why = Store.Add(id)
				if not ok and why then ns.Print(why) end
			end
			UI.Refresh()
		end

		local function Refresh()
			local raid = Current()
			if pick then
				pcall(pick.GenerateMenu, pick)
				pick:Relabel()
			end
			for id, chip in pairs(raidChips) do UI.Lit(chip, raid ~= nil and raid.id == id) end
			local view = View()
			viewChips:Select(view)
			bosses:SetShown(view == "bosses")
			detail:SetShown(view == "bosses")
			entranceView:SetShown(view == "entrance")
			mapView:SetShown(view == "map")
			for _, chip in ipairs(spotChips) do chip:Hide() end
			for _, chip in ipairs(floorChips) do chip:Hide() end
			if floorPick then floorPick:Hide() end
			worldButton:SetShown(view ~= "bosses" and raid ~= nil)
			if not raid then
				bosses:SetData({})
				detail:Hide()
				return
			end

			if view == "bosses" then
				local rows, picked = {}, nil
				for i, boss in ipairs(raid.b) do
					rows[#rows + 1] = { id = boss.id, num = i, name = boss.n }
					if boss.id == state.boss then picked = boss end
				end
				picked = picked or raid.b[1]
				state.boss = picked and picked.id or nil
				bosses:SetData(rows)
				detail:SetShown(picked ~= nil)
				if not picked then return end
				detail.name:SetText(picked.n)
				if model then model:Show3D(picked) end
				local role = Role()
				roleChips:Select(role)
				for key, chip in pairs(roleChips.buttons) do chip:SetOn(picked[key] ~= nil) end
				Fit(roleText, picked[role] or "No tips written for this role yet.")
				Part(detail.abilitiesHead, detail.abilities, picked.ab, roleText)

				-- Loot: items with a version per faction (Head of Onyxia) are listed once
				local class, only = MyClass(), Ui().usable == true
				local canWish = Store.CanEdit(nil) and true or false
				local items, named, shown = {}, {}, 0
				for _, id in ipairs(Guide.Loot(raid, picked)) do
					local name, link, quality, icon = ns.Item(id)
					if not named[name] then
						named[name] = true
						local line, usable = LootLine(id, class)
						if not (only and usable == false) then
							local wished = OnWish(id)
							items[#items + 1] = { id = id, tip = id, link = link, icon = icon, name = name, order = SLOT_ORDER[select(3, Instant(id)) or ""] or (Token(id) and 30 or 40),
								item = (wished and "|TInterface\\RaidFrame\\ReadyCheck-Ready:12|t " or "") .. ns.ItemText(id),
								itemSub = usable == false and ("|cffd05a4a" .. line .. "|r") or line, wished = wished,
								tipLines = { canWish and "|cff948a78Shift-click: link in chat.  Ctrl-click: try on.  Alt-click: wishlist.|r"
									or "|cff948a78Shift-click: link in chat.  Ctrl-click: try on.|r" } }
						end
						shown = shown + 1
					end
				end
				table.sort(items, function(a, b)
					if a.order ~= b.order then return a.order < b.order end
					return a.name < b.name
				end)
				if state.lootFor ~= picked.id then state.lootFor, lootList.offset = picked.id, 0 end
				lootList.empty:SetText(shown == 0 and "No loot known for this boss yet. It fills in once your guild has looted the boss with the addon on."
					or ("None of the %d items fit a %s. Untick the box to see them all."):format(shown, class and (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class] or class:lower()) or "your class"))
				lootList:SetData(items)
				lootCount:SetText(only and shown > 0 and ("%d of %d"):format(#items, shown) or (shown == 1 and "1 item" or ("%d items"):format(shown)))
				lootMine:SetChecked(only)
				paneChips.buttons.loot.text:SetText(("Loot (%d)"):format(shown))
				local pane = Ui().pane == "loot" and "loot" or "tactics"
				paneChips:Select(pane)
				tactics:SetShown(pane == "tactics")
				lootPane:SetShown(pane == "loot")
			elseif view == "entrance" then
				local spots = raid.e or {}
				state.spot = math.min(state.spot, math.max(1, #spots))
				for i, e in ipairs(spots) do
					local chip = spotChips[i]
					if chip and #spots > 1 then
						chip.text:SetText(e.n and e.n ~= "" and e.n or e.z)
						UI.Lit(chip, i == state.spot)
						chip:Show()
					end
				end
				local e = spots[state.spot]
				local map = e and Guide.ZoneMap(e.z)
				local pins = {}
				for _, other in ipairs(spots) do
					if map and Guide.ZoneMap(other.z) == map then pins[#pins + 1] = { other.x, other.y, other.n or "" } end
				end
				entranceView:Draw(map, pins)
				entranceView.where:SetText(e and ("%s  %.1f, %.1f"):format(e.z, e.x, e.y) or "")
				worldButton.go = map and function() Guide.ShowOnWorldMap(map, e.x, e.y) end or nil
				worldButton:SetOn(map ~= nil)
			else
				local floors = Guide.Floors(raid)
				state.floor = math.min(state.floor, math.max(1, #floors))
				if #floors > 1 then
					if floorPick then
						pcall(floorPick.GenerateMenu, floorPick)
						floorPick:Relabel()
						floorPick:Show()
					else
						for i, f in ipairs(floors) do
							local chip = floorChips[i]
							if chip then
								chip.text:SetText(f.name ~= "" and f.name or ("Floor " .. i))
								UI.Lit(chip, i == state.floor)
								chip:Show()
							end
						end
					end
				end
				local floor = floors[state.floor]
				mapView:Draw(floor and floor.id)
				worldButton.go = floor and function() Guide.ShowOnWorldMap(floor.id) end or nil
				worldButton:SetOn(floor ~= nil and Guide.HasArt(floor.id))
			end
		end

		local function Build(page)
			local raids = Guide.Raids()
			pick = UI.Dropdown(page, 300, function(root)
				for _, raid in ipairs(Guide.Raids()) do
					root:CreateRadio(Guide.Title(raid), function() local now = Current() return now ~= nil and now.id == raid.id end, function() SetRaid(raid.id) end)
				end
			end, function()
				local raid = Current()
				return raid and Guide.Title(raid) or "No raids"
			end)
			if pick then
				pick:SetPoint("TOPLEFT", PAD, -6)
			else
				local x = PAD
				for _, raid in ipairs(raids) do
					local width = math.floor(24 + #raid.n * 6.4)
					local chip = UI.Button(page, raid.n, width, 22, "chip")
					chip:SetPoint("TOPLEFT", x, -8)
					chip:SetScript("OnClick", function() SetRaid(raid.id) end)
					raidChips[raid.id] = chip
					x = x + width + 6
				end
			end
			local views = {}
			for i, v in ipairs(VIEWS) do views[i] = { key = v[1], text = v[2] } end
			viewChips = UI.Segments(page, views, 92, 24, function(key)
				Ui().view = key
				UI.Refresh()
			end)
			viewChips:SetPoint("TOPRIGHT", -PAD, -7)
			local top = 40

			local listW = 220
			bosses = UI.Table(page, listW, H - top, {
				{ key = "num", title = "", w = 18, align = "RIGHT", color = C.muted },
				{ key = "name", title = "Boss" },
			}, 22, {
				empty = "No bosses yet.",
				selected = function(d) return d.id == state.boss end,
				onClick = function(d)
					state.boss = d.id
					UI.Refresh()
				end,
			})
			bosses:SetPoint("TOPLEFT", 0, -top)
			detail = CreateFrame("Frame", nil, page)
			detail:SetPoint("TOPLEFT", listW + PAD, -top)
			detail:SetSize(W - listW - PAD * 2, H - top)
			detail.name = UI.Text(detail, "title", C.accent)
			detail.name:SetPoint("TOPLEFT", 0, -4)
			local modelW = 250
			local stage = CreateFrame("Frame", nil, detail)
			stage:SetSize(modelW, H - top - 34)
			stage:SetPoint("TOPLEFT", 0, -30)
			UI.Panel(stage, 0.45)
			model = ModelView(stage, modelW - 8, H - top - 42)
			if model then model:SetPoint("CENTER") end
			local textX = modelW + 16
			local textW = W - listW - PAD * 2 - textX
			local ROLE_ICONS = {
				tk = { "groupfinder-icon-role-large-tank", "UI-LFG-RoleIcon-Tank", "roleicon-tiny-tank" },
				hl = { "groupfinder-icon-role-large-heal", "UI-LFG-RoleIcon-Healer", "roleicon-tiny-healer" },
				dp = { "groupfinder-icon-role-large-dps", "UI-LFG-RoleIcon-DPS", "roleicon-tiny-dps" },
			}
			local roles = {}
			for i, role in ipairs(Guide.ROLES) do roles[i] = { key = role[1], text = role[2], atlas = ROLE_ICONS[role[1]] } end
			roleChips = UI.Segments(detail, roles, math.min(110, math.floor(textW / #roles)), 26, function(key)
				Ui().role = key
				UI.Refresh()
			end)
			paneChips = UI.Segments(detail, { { key = "tactics", text = "Tactics" }, { key = "loot", text = "Loot" } }, math.floor(textW / 2), 26, function(key)
				Ui().pane = key
				UI.Refresh()
			end)
			paneChips:SetPoint("TOPLEFT", textX, -30)
			tactics = CreateFrame("Frame", nil, detail)
			tactics:SetPoint("TOPLEFT", textX, -64)
			tactics:SetPoint("BOTTOMRIGHT")
			roleChips:SetParent(tactics)
			roleChips:ClearAllPoints()
			roleChips:SetPoint("TOPLEFT", 0, 0)
			roleText = UI.Text(tactics, "body", C.text)
			roleText:SetPoint("TOPLEFT", 0, -36)
			roleText:SetWidth(textW)
			roleText:SetJustifyH("LEFT")
			roleText:SetJustifyV("TOP")
			if roleText.SetSpacing then roleText:SetSpacing(3) end
			local function Section(title, anchor)
				local head = UI.Text(tactics, "bold", C.accent)
				head:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -14)
				head:SetText(title)
				local text = UI.Text(tactics, "body", C.sec)
				text:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -4)
				text:SetWidth(textW)
				text:SetJustifyH("LEFT")
				text:SetJustifyV("TOP")
				if text.SetSpacing then text:SetSpacing(2) end
				return head, text
			end
			detail.abilitiesHead, detail.abilities = Section("Abilities", roleText)

			lootPane = CreateFrame("Frame", nil, detail)
			lootPane:SetPoint("TOPLEFT", textX, -62)
			lootPane:SetSize(textW, H - top - 62)
			local okBox, box = pcall(CreateFrame, "CheckButton", nil, lootPane, "UICheckButtonTemplate")
			if not okBox or not box then box = CreateFrame("CheckButton", nil, lootPane) end
			box:SetSize(24, 24)
			box:SetPoint("TOPLEFT", -3, 1)
			box:SetScript("OnClick", function()
				Ui().usable = not Ui().usable or nil
				lootList.offset = 0
				UI.Refresh()
			end)
			lootMine = box
			local boxLabel = UI.Text(lootPane, "body", C.sec)
			boxLabel:SetPoint("LEFT", box, "RIGHT", 2, 0)
			boxLabel:SetText("Only what my class can use")
			lootCount = UI.Text(lootPane, "small", C.muted)
			lootCount:SetPoint("TOPRIGHT", -2, -6)
			lootList = UI.Table(lootPane, textW, H - top - 62 - 28, {
				{ key = "icon", w = 28, icon = true },
				{ key = "item", sub = true },
				{ key = "wish", w = 58 },
			}, 34, {
				noHeader = true,
				empty = "No loot known for this boss yet.",
				build = function(row)
					row.wish = UI.Button(row, "Wish", 58, 22, "ghost")
					row.wish:SetPoint("RIGHT", -8, 0)
					row.wish:SetScript("OnClick", function() if row.data then ToggleWish(row.data.id) end end)
				end,
				fill = function(row, d)
					-- Gone while the lists are locked: the check beside the name still shows what is on it
					row.wish:SetText(d.wished and "Remove" or "Wish")
					row.wish:SetShown(Store.CanEdit(nil) and true or false)
				end,
				onClick = function(d)
					local link = d.link or select(2, ns.Item(d.id)) or ("item:" .. d.id)
					if IsAltKeyDown and IsAltKeyDown() then
						if Store.CanEdit(nil) then ToggleWish(d.id) end
						return
					end
					if HandleModifiedItemClick then pcall(HandleModifiedItemClick, link) end
				end,
			})
			lootList:SetPoint("TOPLEFT", 0, -28)
			UI.Box(lootList, { 0, 0, 0, 0.25 }, C.line)
			local mapH = H - top - 34
			entranceView = MapView(page, W - PAD * 2, mapH)
			entranceView:SetPoint("TOPLEFT", PAD, -top)
			entranceView.where = UI.Text(entranceView, "small", C.sec)
			entranceView.where:SetPoint("TOPLEFT", entranceView, "BOTTOMLEFT", 2, -10)
			mapView = MapView(page, W - PAD * 2, mapH)
			mapView:SetPoint("TOPLEFT", PAD, -top)
			spotChips = {}
			for i = 1, 3 do
				local chip = UI.Button(page, "", 120, 22, "chip")
				chip:SetPoint("BOTTOMLEFT", PAD + 220 + (i - 1) * 126, 4)
				chip:SetScript("OnClick", function()
					state.spot = i
					UI.Refresh()
				end)
				chip:Hide()
				spotChips[i] = chip
			end
			floorPick = UI.Dropdown(page, 200, function(root)
				local raid = Current()
				for i, f in ipairs(raid and Guide.Floors(raid) or {}) do
					root:CreateRadio(f.name ~= "" and f.name or ("Floor " .. i), function() return state.floor == i end, function()
						state.floor = i
						UI.Refresh()
					end)
				end
			end, function()
				local raid = Current()
				local f = raid and Guide.Floors(raid)[state.floor]
				return f and f.name ~= "" and f.name or ("Floor " .. state.floor)
			end)
			if floorPick then
				floorPick:SetPoint("BOTTOMLEFT", PAD, 2)
				floorPick:Hide()
			else
				for i = 1, 6 do
					local chip = UI.Button(page, "", 110, 22, "chip")
					chip:SetPoint("BOTTOMLEFT", PAD + (i - 1) * 116, 4)
					chip:SetScript("OnClick", function()
						state.floor = i
						UI.Refresh()
					end)
					chip:Hide()
					floorChips[i] = chip
				end
			end
			worldButton = UI.Button(page, "World map", 120, 22)
			worldButton:SetPoint("BOTTOMRIGHT", -PAD, 4)
			worldButton:SetScript("OnClick", function(self) if self.go then self.go() end end)
			ns.guidePage = { bosses = bosses, detail = detail, roleText = roleText, roleChips = roleChips, model = model, entrance = entranceView,
				panes = paneChips, loot = lootList, lootMine = lootMine, lootCount = lootCount, wished = OnWish, canUse = CanUse,
				map = mapView, set = SetRaid, view = function(v) Ui().view = v UI.Refresh() end, pick = function(id) state.boss = id UI.Refresh() end }
		end

		ns.Pages[#ns.Pages + 1] = {
			key = "instances", group = "Raids", section = "Instances", nav = "Raid guide", title = "Raid guide",
			build = Build, refresh = Refresh,
		}
	end
end
