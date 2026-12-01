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

-- My wishlist ----------------------------------------------------------------

do
	local list, known, edit, foot, addButton

	local function Competition(id)
		local others, best = 0, nil
		for _, c in ipairs(Store.Wanters(id)) do
			if c.name ~= ns.Me() then
				others = others + 1
				best = math.min(best or c.prio, c.prio)
			end
		end
		if others == 0 then return "Only you" end
		return ("%d other%s, best %d"):format(others, others == 1 and "" or "s", best)
	end

	local function Refresh()
		local me, locked = ns.Me(), Store.Locked()
		local rows, onList, place = {}, {}, 0
		for _, id in ipairs(Store.List(me)) do
			onList[id] = true
			local got = Store.Got(me, id)
			if not got then place = place + 1 end
			rows[#rows + 1] = {
				id = id, prio = got and "" or place, icon = Icon(id), item = ns.ItemText(id),
				itemSub = got and "Received" or (ns.Slot(id) ~= "" and ns.Slot(id) or (ns.seedSource[id] or "")),
				comp = got and "" or Competition(id), got = got,
			}
		end
		list.locked = locked
		list:SetData(rows)
		foot:SetText(#rows == 0 and "" or ("%d of %d items. Everyone in the guild with the addon can see your list."):format(#rows, ns.MAX_WISH))
		addButton:SetOn(not locked)

		local g, search = ns.G(), edit:GetText():lower()
		if ns.ItemID(search) then search = "" end
		local items = {}
		if g then
			for id, entry in pairs(g.catalog) do
				local name = ns.Item(id)
				if not onList[id] and (search == "" or name:lower():find(search, 1, true)) then
					items[#items + 1] = { id = id, icon = Icon(id), item = ns.ItemText(id), itemSub = entry.s, name = name }
				end
			end
		end
		table.sort(items, function(a, b) return a.name < b.name end)
		known:SetData(items)
	end

	local function Add(id)
		if not id then return end
		local ok, why = Store.Add(id)
		if not ok and why then ns.Print(why) end
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "wish", group = "Loot", title = "My wishlist", subtitle = "1 is what you want most. Higher numbers matter less.", refresh = Refresh,
		build = function(page)
			list = UI.Table(page, W - SIDE_W, H - 34, {
				{ key = "prio", title = "Prio", w = 30, align = "RIGHT", font = "rank", color = C.amber },
				{ key = "icon", w = 26, icon = true },
				{ key = "item", title = "Item", sub = true },
				{ key = "comp", title = "Competition", w = 118, font = "small", color = C.sec },
				{ key = "order", title = "Order", w = 112 },
			}, 44, {
				empty = "Your wishlist is empty. Add what you want from the list on the right, or shift-click an item into the box.",
				build = function(row)
					row.remove = UI.Button(row, "X", 24, 24, nil)
					row.remove:SetPoint("RIGHT", -12, 0)
					row.remove:SetScript("OnClick", function() Store.Remove(row.data.id) end)
					UI.Tip(row.remove, "Remove from your wishlist")
					row.down = UI.Button(row, "Down", 46, 24)
					row.down:SetPoint("RIGHT", row.remove, "LEFT", -4, 0)
					row.down:SetScript("OnClick", function() Store.Move(row.data.id, 1) end)
					row.up = UI.Button(row, "Up", 34, 24)
					row.up:SetPoint("RIGHT", row.down, "LEFT", -4, 0)
					row.up:SetScript("OnClick", function() Store.Move(row.data.id, -1) end)
					UI.Tip(row.up, "Want it more", "Moves the item one place up.")
					UI.Tip(row.down, "Want it less", "Moves the item one place down.")
				end,
				fill = function(row, d, index)
					local open = not list.locked
					row.up:SetOn(open and index > 1)
					row.down:SetOn(open and index < #list.list)
					row.remove:SetOn(open)
					row:SetAlpha(d.got and 0.5 or 1)
				end,
			})
			list:SetPoint("TOPLEFT")
			foot = Note(page, "")
			foot:SetPoint("BOTTOMLEFT", 12, 12)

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
			label:SetPoint("TOPLEFT", 12, -12)
			edit = UI.Edit(side, SIDE_W - 24, 28, "Shift-click an item, or search")
			edit:SetPoint("TOPLEFT", 12, -30)
			edit:HookScript("OnTextChanged", function() UI.Refresh() end)
			edit:SetScript("OnEnterPressed", function(self) Add(ReadItem(self)) end)
			addButton = UI.Button(side, "Add to wishlist", SIDE_W - 24, 28, "primary")
			addButton:SetPoint("TOPLEFT", 12, -64)
			addButton:SetScript("OnClick", function()
				local id = ReadItem(edit)
				if id then Add(id) else ns.Print("Shift-click an item into the box, or type its item number.") end
			end)
			known = UI.Table(side, SIDE_W, H - 150, {
				{ key = "icon", title = "", w = 24, icon = true },
				{ key = "item", title = "Known raid loot", sub = true },
				{ key = "add", title = "", w = 44 },
			}, 36, {
				empty = "No match.",
				build = function(row)
					row.add = UI.Button(row, "Add", 44, 22, "ghost")
					row.add:SetPoint("RIGHT", -12, 0)
					row.add:SetScript("OnClick", function() Add(row.data.id) end)
				end,
				fill = function(row) row.add:SetOn(not list.locked) end,
			})
			known:SetPoint("TOPLEFT", 0, -100)
			local hint = Note(side, "New drops are added here for the whole guild the first time anyone sees them.")
			hint:SetPoint("BOTTOMLEFT", 12, 10)
			hint:SetWidth(SIDE_W - 24)
		end,
	}
end

-- Guild wishlists and Raid drops share one board: items on the left, who wants the picked one on the right

local function Board(mode)
	local items, people, picked, head, headSub, headIcon, announce, edit
	local raid = mode == "raid"

	local WHY = { winner = "Winner", tie = "Same number: roll for it", away = "Not in the raid" }

	local function Refresh()
		local g = ns.G()
		local rows = {}
		if raid then
			for _, d in ipairs(ns.drops) do
				rows[#rows + 1] = { id = d.item, icon = Icon(d.item), item = ns.ItemText(d.item),
					itemSub = date("%H:%M", d.t) .. (d.to and ("  given to " .. d.to) or ""), state = d.to and "Awarded" or "Open", drop = d }
			end
		elseif g then
			local count = {}
			for name, w in pairs(g.wish) do
				for _, id in ipairs(w.items) do
					if not Store.Got(name, id) then count[id] = (count[id] or 0) + 1 end
				end
			end
			for id, n in pairs(count) do
				rows[#rows + 1] = { id = id, icon = Icon(id), item = ns.ItemText(id), itemSub = ns.Slot(id), state = n, name = ns.Item(id) }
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
					loot = c.got .. " received", why = WHY[c.winner and "winner" or c.tie and "tie" or (not c.here) and "away" or ""] or "", c = c }
			end
		end
		people.officer = officer and raid
		people:SetData(list)
		headIcon:SetTexture(picked and Icon(picked) or 134400)
		head:SetText(picked and ns.ItemText(picked) or "No item picked")
		headSub:SetText(picked and (#list == 0 and "Nobody has this on a wishlist." or ("On %d wishlist%s"):format(#list, #list == 1 and "" or "s")) or "")
		if announce then announce:SetOn(officer and picked ~= nil and #list > 0) end
		if edit then edit:SetShown(officer) edit.label:SetShown(officer) end
	end

	local function Announce()
		if not picked then return end
		local list = Store.Wanters(picked)
		local _, link = ns.Item(picked)
		local parts = {}
		for i = 1, math.min(#list, 5) do
			if list[i].here then parts[#parts + 1] = ("%s (%d)"):format(list[i].name, list[i].prio) end
		end
		local text = ((link or ns.Item(picked)) .. " wishlist: " .. table.concat(parts, ", ")):sub(1, 255)
		local channel = IsInRaid() and "RAID" or IsInGroup() and "PARTY"
		local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
		if channel and send then pcall(send, text, channel) else ns.Print(text) end
	end

	return {
		key = mode, group = "Loot", refresh = Refresh,
		title = raid and "Raid drops" or "Guild wishlists",
		subtitle = raid and "Lowest number wins. On a tie the player with less loot wins, then a roll."
			or "What the guild wants, and who is first in line for each item.",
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
			items = UI.Table(left, SIDE_W + 20, raid and H - 80 or H, {
				{ key = "icon", title = "", w = 24, icon = true },
				{ key = "item", title = raid and "Dropped this session" or "Wanted items", sub = true },
				{ key = "state", title = raid and "" or "Want", w = 50, align = "RIGHT", font = "small", color = C.amber },
			}, 40, {
				empty = raid and "Nothing has dropped yet. Drops in a raid show up here by themselves." or "No wishlists yet.",
				onClick = function(d) picked = d.id UI.Refresh() end,
				selected = function(d) return d.id == picked end,
			})
			items:SetPoint("TOPLEFT")
			if raid then
				edit = UI.Edit(left, SIDE_W - 4, 28, "Shift-click the item, then Enter")
				edit:SetPoint("BOTTOMLEFT", 12, 14)
				edit.label = UI.Label(left, "Add a drop by hand")
				edit.label:SetPoint("BOTTOMLEFT", edit, "TOPLEFT", 0, 6)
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
			holder:SetPoint("TOPLEFT", 14, -14)
			UI.Box(holder, C.raised, C.line)
			headIcon = holder:CreateTexture(nil, "ARTWORK")
			headIcon:SetPoint("TOPLEFT", 1, -1)
			headIcon:SetPoint("BOTTOMRIGHT", -1, 1)
			headIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
			head = UI.Text(right, "bold")
			head:SetPoint("TOPLEFT", holder, "TOPRIGHT", 10, 0)
			headSub = UI.Text(right, "small", C.muted)
			headSub:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -3)
			if raid then
				announce = UI.Button(right, "Announce in raid chat", 170, 28)
				announce:SetPoint("TOPRIGHT", -14, -15)
				announce:SetScript("OnClick", Announce)
			end
			local wide = W - SIDE_W - 20
			people = UI.Table(right, wide, H - 58, {
				{ key = "prio", title = "Prio", w = 30, align = "RIGHT", font = "rank", color = C.amber },
				{ key = "player", title = "Player", sub = true },
				{ key = "loot", title = "Loot so far", w = 84, color = C.sec },
				{ key = "why", title = raid and "Why" or "", w = 150, font = "small", color = C.muted },
				{ key = "award", title = "", w = 76 },
			}, 44, {
				empty = "Nobody is waiting for this item.",
				build = function(row)
					row.award = UI.Button(row, "Award", 76, 26, "primary")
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
					local c = d.c.winner and C.accent or d.c.tie and C.amber or C.muted
					row.cells.why:SetTextColor(c[1], c[2], c[3])
					row.award:SetShown(people.officer)
					row:SetAlpha(d.c.here and 1 or 0.55)
				end,
			})
			people:SetPoint("TOPLEFT", 0, -58)
		end,
	}
end

ns.Pages[#ns.Pages + 1] = Board("guild")
ns.Pages[#ns.Pages + 1] = Board("raid")

-- Loot history -----------------------------------------------------------------

do
	local list
	local function Refresh()
		local g, rows = ns.G(), {}
		if g then
			for _, a in pairs(g.awards) do
				if not a.x then
					rows[#rows + 1] = { id = a.id, at = a.at, when = date("%d.%m %H:%M", a.at), icon = Icon(a.item), item = ns.ItemText(a.item),
						to = a.to, prio = a.p > 0 and a.p or "", by = a.by }
				end
			end
		end
		table.sort(rows, function(a, b) return a.at > b.at end)
		list.officer = ns.IsOfficer(ns.Me())
		list:SetData(rows)
	end
	ns.Pages[#ns.Pages + 1] = {
		key = "history", group = "Loot", nav = "History", title = "Loot history", subtitle = "Everything officers have handed out. An item you received leaves your wishlist.", refresh = Refresh,
		build = function(page)
			list = UI.Table(page, W, H, {
				{ key = "when", title = "When", w = 90, color = C.sec },
				{ key = "icon", title = "", w = 24, icon = true },
				{ key = "item", title = "Item" },
				{ key = "to", title = "Went to", w = 170 },
				{ key = "prio", title = "Prio", w = 40, align = "RIGHT", color = C.amber },
				{ key = "by", title = "Given by", w = 150, color = C.muted },
				{ key = "undo", title = "", w = 56 },
			}, 34, {
				empty = "No loot has been handed out yet.",
				build = function(row)
					row.undo = UI.Button(row, "Undo", 56, 22)
					row.undo:SetPoint("RIGHT", -12, 0)
					row.undo:SetScript("OnClick", function() Store.Undo(row.data.id) end)
					UI.Tip(row.undo, "Undo this award", "The item goes back on the player's wishlist.")
				end,
				fill = function(row, d)
					row.cells.to:SetTextColor(ns.ClassColor(d.to))
					row.undo:SetShown(list.officer)
				end,
			})
			list:SetPoint("TOPLEFT")
		end,
	}
end
