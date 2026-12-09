local _, ns = ...

local UI, Store, Share = ns.UI, ns.Store, ns.Share
local C = UI.C
local W, H = UI.CONTENT_W - 1, UI.CONTENT_H - 1
local PAD = 12

local NEWS = {
	join = "%s joined the guild", left = "%s left the guild", up = "%s was promoted to %s",
	down = "%s was moved to %s", cap = "%s reached level " .. ns.LEVEL_CAP,
}
local ANSWERS = { { "yes", "Coming", C.good }, { "maybe", "Maybe", C.amber }, { "no", "Can't", C.bad } }
ns.ANSWERS = ANSWERS

-- A right of this player's rank, asked of the game; a client without the question means no
local function Allowed(check)
	return type(check) == "function" and check() == true
end

function ns.When(at, to)
	return date("%a %d %b, %H:%M", at) .. (to and (" to " .. date("%H:%M", to)) or "")
end

-- The same time of day some days on. A day is not always 86400 seconds: the night the clocks change it is
-- an hour more or less, and counting in seconds would move a 20:00 raid to 19:00 or 21:00.
function ns.AddDays(at, days)
	local t = date("*t", at)
	t.day, t.isdst = t.day + days, nil
	return time(t) or (at + days * 86400)
end

function ns.Counts(id)
	local counts = { yes = 0, maybe = 0, no = 0, unsure = 0 }
	-- An answer of someone who has left the guild since counts for nothing
	for _, r in pairs(Share.Counted("G")) do
		if r.e == id and counts[r.s] then counts[r.s] = counts[r.s] + 1 end
	end
	-- Nor does one a guildmate passed on that neither its member nor an officer has said: it is told apart
	for _, r in pairs(Share.Unconfirmed("G")) do
		if r.e == id then counts.unsure = counts.unsure + 1 end
	end
	return counts
end

-- Home -----------------------------------------------------------------------
-- Four things and no more: what you still have to do, the next raid, what the officers want you to know,
-- and what changed in the guild.

do
	local motd, todo, notices, news, banner, rightX, shownRaider
	local tiles = {}
	local BANNER_H, TILE_H = 56, 56

	-- A member who does not raid has no raid fields along the top: the rest of the page moves up into their room
	local function Layout(raider)
		shownRaider = raider
		for _, tile in pairs(tiles) do tile:SetShown(raider) end
		local lift = raider and 0 or (TILE_H + 8)
		banner:ClearAllPoints()
		banner:SetPoint("TOPLEFT", PAD + 4, -8 - TILE_H - 8 + lift)
		local top = -8 - TILE_H - 8 - BANNER_H - 12 + lift
		notices:ClearAllPoints()
		notices:SetPoint("TOPLEFT", PAD + 4, top)
		notices.height = H + top - 8
		notices:SetHeight(notices.height)
		todo:ClearAllPoints()
		todo:SetPoint("TOPLEFT", rightX, top)
	end

	local function Tone(text, color)
		text:SetTextColor(color[1], color[2], color[3])
	end

	-- A field's value in the large font, or a size smaller where it would not fit the field
	local function Value(tile, text)
		local value = tile.value
		value:SetFontObject("GameFontNormalLarge")
		value:SetText(text)
		local wide = value:GetStringWidth()
		if type(wide) == "number" and wide > tile:GetWidth() - 18 then value:SetFontObject("GameFontNormal") end
	end

	-- How long until a raid night, counted in days of the calendar
	local function Until(at)
		local now = ns.Now()
		if at <= now then return "now" end
		local t = date("*t", now)
		local midnight = time({ year = t.year, month = t.month, day = t.day, hour = 0 })
		local days = math.floor((at - midnight) / 86400)
		if days <= 0 then return "today" end
		return days == 1 and "tomorrow" or ("in " .. days .. " days")
	end

	-- What this player still has to do, each with the page that settles it; the page shows the first four
	local function ForYou()
		local g, me, out = ns.G(), ns.Me(), {}
		if not g then return { { text = "You are not in a guild." } } end
		local raider = ns.IsRaider(me)
		local event = Share.Events()[1]
		if raider and event and not event.ns and not Share.Answer(event.id, me) then
			out[#out + 1] = { text = "Answer for " .. event.name .. ", " .. ns.When(event.at), action = "Answer", page = "nights" }
		end
		for _, poll in ipairs(Share.Polls()) do
			if poll.ends > ns.Now() and not Share.MyVote(poll.id) then
				out[#out + 1] = { text = "Vote: " .. poll.q, action = "Vote", page = "polls" }
				break
			end
		end
		local forming = 0
		for _, group in ipairs(ns.Groups.List()) do
			if not group.mine then forming = forming + 1 end
		end
		if forming > 0 then
			out[#out + 1] = { text = forming .. (forming == 1 and " guild group is looking for players" or " guild groups are looking for players"), action = "See", page = "groups" }
		end
		if raider and #Store.List(me) == 0 then
			out[#out + 1] = { text = "Your loot wishlist is empty", action = "Fill in", page = "wish" }
		end
		if ns.IsOfficer(me) then
			local open = 0
			for _, row in ipairs(g.raid and g.raid.rows or {}) do
				if not row.p then open = open + 1 end
			end
			if not g.raid then
				out[#out + 1] = { text = "The guild has no raid team yet", action = "Set up", page = "team" }
			elseif open > 0 then
				out[#out + 1] = { text = open .. (open == 1 and " raid place is open" or " raid places are open"), action = "Fill", page = "team" }
			end
			if not event then out[#out + 1] = { text = "No raid night is planned", action = "Plan", page = "plan" } end
		end
		if #out == 0 then out[1] = { text = "All caught up." } end
		return out
	end

	local function Refresh()
		local g, me = ns.G(), ns.Me()
		local raider = ns.IsRaider(me)
		if raider ~= shownRaider then Layout(raider) end
		local text = ns.MOTD()
		-- One line or two: the label and the text sit in the middle of the box, with the same room above and
		-- under them. Measured with room to spare, as a text says the height it was cut to.
		motd:SetHeight(1000)
		motd:SetText(text ~= "" and text or "No message of the day.")
		local high = (motd:GetStringHeight() or 24) > 18 and 24 or 12
		local above = math.floor((BANNER_H - 13 - high) / 2)
		motd:SetHeight(24)
		banner.label:ClearAllPoints()
		banner.label:SetPoint("TOPLEFT", 34, -above)
		motd:ClearAllPoints()
		motd:SetPoint("TOPLEFT", 34, -above - 13)

		local items = ForYou()
		for i, line in ipairs(todo.lines) do
			local item = items[i]
			line:SetShown(item ~= nil)
			if item then
				line.text:SetText(item.text)
				line.button:SetShown(item.action ~= nil)
				line.button.text:SetText(item.action or "")
				line.page = item.page or false
			end
		end

		-- Under the lines there are, so the guild news moves up when little is asked of the player
		todo:SetHeight(24 + math.max(1, math.min(#items, #todo.lines)) * 24)

		-- The five fields along the top: the next raid, the player's place, class and spec, the Onyxia key and
		-- the wishlist
		local event = Share.Events()[1]
		Value(tiles.raid, event and date("%a %d %b", event.at) or "None planned")
		Tone(tiles.raid.value, event and C.accent or C.muted)
		tiles.raid.sub:SetText(event and (date("%H:%M", event.at) .. ", " .. Until(event.at)) or "")
		tiles.raid.tip = event and { event.name, ns.When(event.at, event.to) .. ((event.note and event.note ~= "") and ("\n" .. event.note) or "") } or false
		local row, team, at
		if g then row, team, at = Store.PlaceOf(me) end
		-- The team and which ten of it the place is in, and under it the role
		Value(tiles.place, row and (team.name .. (#team.rows > 10 and (", Group " .. math.ceil(at / 10)) or "")) or "Not placed")
		Tone(tiles.place.value, row and C.text or C.muted)
		tiles.place.sub:SetText(row and (row.r .. (row.ld and ", raid lead" or "")) or "")
		-- The class is the game's; the spec is what the officers set, and only they can change it
		local m = ns.roster[me]
		local class = m and m.class or (UnitClass and UnitClass("player")) or ""
		local spec = g and Share.SpecOf(me)
		Value(tiles.spec, spec or "Not set")
		if spec then
			tiles.spec.value:SetTextColor(ns.ClassColor(me))
		else
			Tone(tiles.spec.value, C.muted)
		end
		tiles.spec.sub:SetText(class)
		local key = Share.OnyxiaText(Share.Profile(me), "Yes", "No")
		Value(tiles.key, key ~= "" and key or "No")
		Tone(tiles.key.value, (key == "Yes" or key == "Worn") and C.good or (key == "In bag" or key == "In bank") and C.amber or C.bad)
		local wished = g and Store.Count(me) or 0
		Value(tiles.wish, wished > 0 and (wished == 1 and "1 item" or wished .. " items") or "Empty")
		Tone(tiles.wish.value, wished > 0 and C.text or C.amber)
		local lockAt = Store.LockAt()
		tiles.wish.sub:SetText(Store.Locked() and (ns.DeliveryText and ns.DeliveryText(true) or "Locked") or lockAt and ("Locks " .. date("%d %b, %H:%M", lockAt)) or "")

		-- Each notice as high as its text: the headline, who wrote it and when, then the text
		local list = Share.Notices()
		local y, floor = -26, -notices.height
		for i, box in ipairs(notices.boxes) do
			local n = list[i]
			if n then
				box.title:SetText(n.title)
				box.meta:SetText(n.by .. ", " .. UI.Ago(n.at))
				-- Measured with room to spare: a text put into a height it does not fit is cut there and then
				-- says the height it was cut to, and the box would never grow past the notice it held before
				box.text:SetHeight(1000)
				box.text:SetText(n.text)
				local height = 34 + math.max(14, math.ceil(box.text:GetStringHeight() or 14))
				-- One that would run over the bottom is cut there, and the ones after it wait
				local room = y - floor
				if i > 1 and room < 60 then n = nil else
					box.text:SetHeight(math.max(14, math.min(height, room) - 34))
					box:SetHeight(math.min(height, room))
					box:ClearAllPoints()
					box:SetPoint("TOPLEFT", 0, y)
					box.rule:SetShown(i > 1)
					y = y - math.min(height, room) - 14
				end
			end
			box:SetShown(n ~= nil)
		end
		notices.empty:SetText(UI.Receiving() or "Nothing from the officers right now.")
		notices.empty:SetShown(#list == 0)

		local wall = {}
		for _, n in ipairs(g and g.news or {}) do
			wall[#wall + 1] = { text = (NEWS[n.k] or "%s"):format(n.n, n.d or ""), when = UI.Ago(n.t), kind = n.k }
		end
		news:SetData(wall)
	end

	local function Build(page)
		local full = W - PAD * 2 - 8
		-- The player's own standing first: five fields along the top, each the way to its page
		local tileW, tileH = math.floor((full - 24) / 5), TILE_H
		local function Tile(i, key, title, target)
			local tile = CreateFrame("Button", nil, page)
			tile:SetSize(tileW, tileH)
			tile:SetPoint("TOPLEFT", PAD + 4 + (i - 1) * (tileW + 6), -8)
			UI.Box(tile, C.card, C.line)
			tile.label = UI.Text(tile, "small", C.muted)
			tile.label:SetPoint("TOPLEFT", 9, -7)
			tile.label:SetText(title)
			tile.value = UI.Text(tile, "title")
			tile.value:SetPoint("TOPLEFT", 9, -20)
			tile.value:SetWidth(tileW - 18)
			tile.value:SetWordWrap(false)
			tile.sub = UI.Text(tile, "small", C.sec)
			tile.sub:SetPoint("TOPLEFT", 9, -38)
			tile.sub:SetWidth(tileW - 18)
			tile.sub:SetWordWrap(false)
			tile.tip = false
			tile:SetScript("OnClick", function() UI.Open(target) end)
			tile:SetScript("OnEnter", function(self)
				for _, edge in ipairs(self.edges) do edge:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.8) end
				if not self.tip then return end
				GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
				GameTooltip:SetText(self.tip[1], 1, 1, 1)
				if self.tip[2] and self.tip[2] ~= "" then GameTooltip:AddLine(self.tip[2], 0.8, 0.76, 0.69, true) end
				GameTooltip:Show()
			end)
			tile:SetScript("OnLeave", function(self)
				for _, edge in ipairs(self.edges) do edge:SetColorTexture(C.line[1], C.line[2], C.line[3], 1) end
				GameTooltip_Hide()
			end)
			tiles[key] = tile
		end
		Tile(1, "raid", "Next raid night", "nights")
		Tile(2, "place", "Your place", "roster")
		Tile(3, "spec", "Class and spec", "roster")
		Tile(4, "key", "Onyxia key", "gear")
		Tile(5, "wish", "Wishlist", "wish")
		tiles.key.sub:SetText("Drakefire Amulet")
		ns.homeTiles = tiles

		-- The message of the day stands out as a notice of its own: a lit box with the game's yellow mark
		banner = CreateFrame("Frame", nil, page)
		banner:SetSize(full, BANNER_H)
		banner:SetPoint("TOPLEFT", PAD + 4, -8 - tileH - 8)
		UI.Box(banner, C.raised, { C.accent[1], C.accent[2], C.accent[3], 0.55 })
		local mark = banner:CreateTexture(nil, "ARTWORK")
		mark:SetSize(16, 16)
		mark:SetPoint("LEFT", 10, 0)
		mark:SetTexture("Interface\\GossipFrame\\AvailableQuestIcon")
		local label = UI.Text(banner, "small", C.accent)
		label:SetPoint("TOPLEFT", 34, -9)
		label:SetText("Message of the day")
		motd = UI.Text(banner, "body")
		motd:SetPoint("TOPLEFT", 34, -22)
		motd:SetWidth(full - 44)
		motd:SetHeight(24)
		motd:SetJustifyV("TOP")
		if motd.SetNonSpaceWrap then motd:SetNonSpaceWrap(true) end
		banner.label, banner.motd = label, motd
		ns.homeBanner = banner

		local top = -8 - tileH - 8 - BANNER_H - 12
		local gap = 28
		local rightW = 300
		local leftW = full - gap - rightW
		rightX = PAD + 4 + leftW + gap

		-- The officers' notices have the wide column, with room to read them
		local noticesH = H + top - 8
		notices = UI.Section(page, "Notices", leftW, noticesH)
		notices:SetPoint("TOPLEFT", PAD + 4, top)
		notices.height = noticesH
		notices.empty = UI.Note(notices, "Nothing from the officers right now.")
		notices.empty:SetPoint("TOPLEFT", 0, -26)
		notices.boxes = {}
		for i = 1, 5 do
			local box = CreateFrame("Frame", nil, notices)
			box:SetSize(leftW, 60)
			box.title = UI.Text(box, "bold", C.text)
			box.title:SetPoint("TOPLEFT")
			box.title:SetWidth(leftW)
			box.title:SetWordWrap(false)
			box.meta = UI.Text(box, "small", C.muted)
			box.meta:SetPoint("TOPLEFT", 0, -16)
			box.text = UI.Text(box, "body", C.sec)
			box.text:SetPoint("TOPLEFT", 0, -32)
			box.text:SetWidth(leftW)
			box.text:SetJustifyV("TOP")
			if box.text.SetNonSpaceWrap then box.text:SetNonSpaceWrap(true) end
			box.rule = UI.Line(box, { C.line[1], C.line[2], C.line[3], 0.4 })
			box.rule:SetHeight(1)
			box.rule:SetPoint("TOPLEFT", 0, 7)
			box.rule:SetPoint("TOPRIGHT", 0, 7)
			notices.boxes[i] = box
		end
		ns.homeNotices = notices

		todo = UI.Section(page, "For you", rightW, 120)
		todo:SetPoint("TOPLEFT", rightX, top)
		todo.lines = {}
		for i = 1, 4 do
			local line = CreateFrame("Frame", nil, todo)
			line:SetSize(rightW, 22)
			line:SetPoint("TOPLEFT", 0, -24 - (i - 1) * 24)
			line.text = UI.Text(line, "body")
			line.text:SetPoint("LEFT")
			line.text:SetWidth(rightW - 90)
			line.text:SetWordWrap(false)
			line.button = UI.Button(line, "", 80, 22)
			line.button:SetPoint("RIGHT")
			line.page = false
			line.button:SetScript("OnClick", function() if line.page then UI.Open(line.page) end end)
			todo.lines[i] = line
		end

		-- Under it: the latest of what happened in the guild; the whole list is on the Info page
		local newsH = H + top - 120 - 14 - 8
		local wall = UI.Section(page, "Guild news", rightW, newsH)
		wall:SetPoint("TOPLEFT", todo, "BOTTOMLEFT", 0, -14)
		news = UI.Table(wall, rightW + 12, newsH - 22, {
			{ key = "text" },
			{ key = "when", w = 70, align = "RIGHT", font = "small", color = C.muted },
		}, 20, {
			noHeader = true, own = true, empty = "Joins, promotions and level 60s show here as they happen.",
			fill = function(row, d)
				local c = d.kind == "left" and C.muted or C.text
				row.cells.text:SetTextColor(c[1], c[2], c[3])
			end,
		})
		news:SetPoint("TOPLEFT", -12, -22)
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "home", group = "Guild", title = "Home",
		build = Build, refresh = Refresh,
	}
end

-- Info -----------------------------------------------------------------------
-- What the game's guild window has on its info page: the message of the day and the guild information,
-- and everything that happened in the guild.

do
	local motd, info, news

	-- A text, with an Edit button for those whose rank may change it. WoW: Forever takes the change only from
	-- the game's own guild window, so Edit opens that.
	local function Text(page, title, x, y, width, height, empty, read, canEdit)
		local section = UI.Section(page, title, width, height)
		section:SetPoint("TOPLEFT", x, y)
		local text = UI.Text(section, "body")
		text:SetPoint("TOPLEFT", 0, -26)
		text:SetWidth(width)
		text:SetHeight(height - 26)
		text:SetJustifyV("TOP")
		-- A word wider than the text, a link or a long shout, breaks instead of ending the text there
		if text.SetNonSpaceWrap then text:SetNonSpaceWrap(true) end
		local edit = UI.Button(section, "Edit", 56, 18)
		edit:SetPoint("TOPRIGHT", 0, 3)
		edit:SetScript("OnClick", function()
			UI.GameGuildWindow("The message of the day and the guild information are changed on the info tab of the game's guild window.")
		end)
		return function()
			local current = read()
			text:SetText(current ~= "" and current or empty)
			local c = current ~= "" and C.text or C.muted
			text:SetTextColor(c[1], c[2], c[3])
			edit:SetShown(canEdit())
		end
	end

	local function Refresh()
		motd()
		info()
		local g, wall = ns.G(), {}
		for _, n in ipairs(g and g.news or {}) do
			wall[#wall + 1] = { text = (NEWS[n.k] or "%s"):format(n.n, n.d or ""), when = UI.Ago(n.t), kind = n.k }
		end
		news:SetData(wall)
	end

	local function Build(page)
		local gap = 28
		local leftW = math.floor((W - PAD * 2 - 8 - gap) / 2)
		local rightX = PAD + 4 + leftW + gap
		motd = Text(page, "Message of the day", PAD + 4, -12, leftW, 96, "No message of the day.", ns.MOTD,
			function() return Allowed(CanEditMOTD) end)
		info = Text(page, "Guild information", PAD + 4, -12 - 96 - 16, leftW, H - 12 - 96 - 16 - 10, "No guild information.", ns.GuildInfoText,
			function() return Allowed(CanEditGuildInfo) end)

		local rightW = W - rightX - PAD - 4
		local wall = UI.Section(page, "Guild news", rightW, H - 12 - 10)
		wall:SetPoint("TOPLEFT", rightX, -12)
		news = UI.Table(wall, rightW + 12, H - 12 - 10 - 22, {
			{ key = "text" },
			{ key = "when", w = 70, align = "RIGHT", font = "small", color = C.muted },
		}, 20, {
			noHeader = true, own = true, empty = "Joins, promotions and level 60s show here as they happen.",
			fill = function(row, d)
				local c = d.kind == "left" and C.muted or C.text
				row.cells.text:SetTextColor(c[1], c[2], c[3])
			end,
		})
		news:SetPoint("TOPLEFT", -12, -22)
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "info", group = "Guild", nav = "Info", title = "Guild info",
		build = Build, refresh = Refresh,
	}
end

-- Member card -----------------------------------------------------------------
-- Everything about one member, on the Members page.

local CARD_LABEL_W = 78

-- Whether a member has the addon, and which version it last said it runs: the version, whether the addon is
-- known of at all, the days it is behind the newest heard of, and when it was last heard
local function Addon(g, name, newest)
	local peer = g and g.peers[name]
	local version = name == ns.Me() and ns.VERSION or peer and peer.v
	local behind = version and ns.VersionDay(version) and ns.VersionDay(newest) and ns.VersionDay(newest) - ns.VersionDay(version) or 0
	return version, version ~= nil or Share.Profile(name) ~= nil, behind, peer and peer.t
end
-- Three days or more behind is old
local OLD = 3

-- The member's place in the main team, or else in another team
local function TeamSlot(g, name)
	local list, main = Store.Teams()
	local slot, found
	for _, team in ipairs(list) do
		for i, row in ipairs(team.rows) do
			if row.p == name and (not found or team.id == main) then slot, found = i, row end
		end
	end
	return slot, found
end

-- What this player's rank may change about a member. WoW: Forever lets no addon make the change, so the
-- card only offers the way to the game's own guild window (UI.GameGuildWindow) to those who could use it.
local function SeesOfficerNote()
	return Allowed(C_GuildInfo and C_GuildInfo.CanViewOfficerNote or CanViewOfficerNote)
end

local function Manages(m, name)
	local mine = ns.roster[ns.Me()]
	if not (m and mine) then return false end
	if name == ns.Me() or Allowed(CanEditPublicNote) or Allowed(C_GuildInfo and C_GuildInfo.CanEditOfficerNote or CanEditOfficerNote) then return true end
	return m.rankIndex > mine.rankIndex and (Allowed(CanGuildPromote) or Allowed(CanGuildDemote) or Allowed(CanGuildRemove))
end

local function FillCard(card, name)
	local g = ns.G()
	-- A note still being written belongs to the member it was begun on: it is saved there before the card
	-- turns to someone else
	if card.note.who and card.note.who ~= name and card.note:HasFocus() then card.note:ClearFocus() end
	card.member = name
	local m, lines = ns.roster[name], {}
	card.name:SetText(name)
	card.name:SetTextColor(ns.ClassColor(name))
	card.crown:Set(m and name)
	-- Whisper and Invite share the row with Manage when your rank may change something about this member
	local manages = Manages(m, name)
	local width = manages and math.floor((card.width - 40) / 3) or (card.width - 34) / 2
	card.manage:SetShown(manages)
	card.whisper:SetWidth(width)
	card.invite:SetWidth(width)
	card.invite:ClearAllPoints()
	card.invite:SetPoint("BOTTOMLEFT", 14 + width + 6, 10)
	-- Nobody whispers or invites themselves
	card.whisper:SetShown(name ~= ns.Me())
	card.invite:SetShown(name ~= ns.Me())
	if not m then
		card.what:SetText("Not in the guild list")
		card.icon:Hide()
		for _, line in ipairs(card.lines) do line:Hide() end
		card.addon.text:SetText("")
		card.addon.tip = nil
		return
	end
	card.what:SetText(("Level %d %s"):format(m.level, m.class or ""))
	local coords = m.classFile and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[m.classFile]
	card.icon:SetShown(coords ~= nil)
	if coords then card.icon:SetTexCoord(coords[1], coords[2], coords[3], coords[4]) end

	-- Grouped under headings, as the game's own detail panes are: a heading only shows when it has lines
	local function Group(title, entries)
		if #entries == 0 then return end
		lines[#lines + 1] = { head = title }
		for _, entry in ipairs(entries) do lines[#lines + 1] = entry end
	end
	local guild = { { "Rank", m.rank }, m.online and { "Zone", m.zone } or { "Last seen", m.away and (UI.Away(m.away) .. " ago") or "Offline" } }
	if m.note ~= "" then guild[#guild + 1] = { "Note", m.note } end
	if m.onote ~= "" and SeesOfficerNote() then guild[#guild + 1] = { "Officer note", m.onote } end
	local profile = Share.Profile(name)
	if profile and profile.main then guild[#guild + 1] = { "Main", profile.main } end
	local alts = {}
	for other, p in pairs(g and g.profiles or {}) do
		if p.main == name then alts[#alts + 1] = other end
	end
	if #alts > 0 then
		table.sort(alts)
		guild[#guild + 1] = { "Alts", table.concat(alts, ", ") }
	end
	Group("Guild", guild)
	-- A line a profession, its name where the other groups have theirs and the skill beside it
	local skills = {}
	for _, entry in ipairs(Share.ProfessionsOf(name)) do skills[#skills + 1] = { entry[1], entry[2] and tostring(entry[2]) or "" } end
	Group("Professions", skills)
	if g then
		local raid = {}
		local slot, row = TeamSlot(g, name)
		local spec = Share.SpecOf(name)
		if slot then
			raid[#raid + 1] = { "Raid team", row.r .. (spec and (", " .. spec) or "") }
		elseif spec then
			-- Without a place: the spec the officers last set for the player
			raid[#raid + 1] = { "Spec", spec }
		end
		local came, taken = Share.Attendance(name)
		if taken > 0 then raid[#raid + 1] = { "Raid nights", came .. " of " .. taken } end
		local wished = Store.Count(name)
		raid[#raid + 1] = { "Wishlist", wished > 0 and (wished == 1 and "1 item" or wished .. " items") or "Empty" }
		raid[#raid + 1] = { "Loot received", tostring(Store.GotCount(name)) }
		if profile then raid[#raid + 1] = { "Onyxia key", Share.OnyxiaText(profile, "Has it", "Not yet") } end
		Group("Raid and loot", raid)
	end
	-- An old version stands in red
	local newest = ns.NewestVersion()
	local version, known, behind, heard = Addon(g, name, newest)
	local old = behind >= OLD
	card.addon.text:SetText(version and ("Addon " .. version .. (old and "  (old)" or "")) or known and "Addon" or "No addon")
	local color = old and C.bad or C.muted
	card.addon.text:SetTextColor(color[1], color[2], color[3])
	card.addon.tip = { version = version, newest = newest, behind = behind, old = old, heard = heard, known = known }
	-- Officers write a note only they see, above the buttons
	local officer = ns.IsOfficer(ns.Me())
	card.note:SetShown(officer)
	if officer and not card.note:HasFocus() then card.note:SetText(Store.Note(name) or "") end
	-- What does not fit above the buttons is left out, so the least telling lines come last
	card.addon:ClearAllPoints()
	card.addon:SetPoint("BOTTOMLEFT", 14, officer and 86 or 38)
	local y, floor = -58, -(card.height - (officer and 106 or 56))
	for i, line in ipairs(card.lines) do
		local data = lines[i]
		local height, gap = 14, 4
		line.head:SetShown(data ~= nil and data.head ~= nil)
		line.rule:SetShown(data ~= nil and data.head ~= nil)
		line.label:SetShown(data ~= nil and data.head == nil)
		line.value:SetShown(data ~= nil and data.head == nil)
		if data and data.head then
			line.head:SetText(data.head)
			height, gap = 18, 5
			if i > 1 then y = y - 7 end
		elseif data then
			line.label:SetText(data[1] or "")
			line.value:ClearAllPoints()
			line.value:SetPoint("TOPLEFT", data[1] and CARD_LABEL_W or 0, 1)
			line.value:SetWidth(card.width - 28 - (data[1] and CARD_LABEL_W or 0))
			line.value:SetText(data[2] or "")
			height = math.max(14, math.ceil(line.value:GetStringHeight() or 14))
		end
		local fits = data ~= nil and y - height >= floor
		line:SetShown(fits)
		if fits then
			line:ClearAllPoints()
			line:SetPoint("TOPLEFT", 14, y)
			line:SetHeight(height)
			y = y - height - gap
		elseif data then
			floor = 0
		end
	end
end

local function MemberCard(parent, width, height)
	local card = UI.Card(parent, nil, width, height)
	card.width, card.height = width, height
	-- The class icon beside the name, as the profession window puts a recipe's icon beside its name
	card.icon = card:CreateTexture(nil, "ARTWORK")
	card.icon:SetSize(34, 34)
	card.icon:SetPoint("TOPLEFT", 12, -10)
	card.icon:SetTexture("Interface\\TargetingFrame\\UI-Classes-Circles")
	card.name = UI.Text(card, "title")
	card.name:SetPoint("TOPLEFT", 54, -11)
	card.name:SetWordWrap(false)
	card.cells, card.widths = { name = card.name }, { name = width - 68 }
	card.crown = UI.Crown(card, "name")
	card.what = UI.Text(card, "body", C.sec)
	card.what:SetPoint("TOPLEFT", 54, -30)
	card.lines = {}
	for i = 1, 26 do
		local line = CreateFrame("Frame", nil, card)
		line:SetSize(width - 28, 14)
		line.head = UI.Text(line, "bold", C.accent)
		line.head:SetPoint("TOPLEFT")
		line.rule = UI.Line(line)
		line.rule:SetHeight(1)
		line.rule:SetPoint("BOTTOMLEFT", 0, 0)
		line.rule:SetPoint("BOTTOMRIGHT", 0, 0)
		line.label = UI.Text(line, "small", C.muted)
		line.label:SetPoint("TOPLEFT", 0, -1)
		line.value = UI.Text(line, "body")
		line.value:SetPoint("TOPLEFT", CARD_LABEL_W, 1)
		line.value:SetWidth(width - 28 - CARD_LABEL_W)
		line.value:SetJustifyV("TOP")
		card.lines[i] = line
	end
	local half = (width - 34) / 2
	card.whisper = UI.Button(card, "Whisper", half, 22)
	card.whisper:SetPoint("BOTTOMLEFT", 14, 10)
	card.whisper:SetScript("OnClick", function() UI.Whisper(card.member or ns.Me()) end)
	card.invite = UI.Button(card, "Invite", half, 22)
	card.invite:SetPoint("BOTTOMLEFT", 14 + half + 6, 10)
	card.invite:SetScript("OnClick", function() UI.Invite(card.member or ns.Me()) end)
	UI.Tip(card.invite, "Invite to your group")
	card.addon = CreateFrame("Frame", nil, card)
	card.addon:SetSize(width - 28, 14)
	card.addon:EnableMouse(true)
	card.addon.text = UI.Text(card.addon, "small", C.muted)
	card.addon.text:SetPoint("LEFT")
	card.addon:SetScript("OnEnter", function(self)
		local tip = self.tip
		if not tip then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Addon", 1, 1, 1)
		if tip.version then
			GameTooltip:AddDoubleLine("Version", tip.version, 0.8, 0.76, 0.69, 1, 1, 1)
			GameTooltip:AddDoubleLine("Newest in the guild", tip.newest, 0.8, 0.76, 0.69, 1, 1, 1)
			if tip.behind > 0 then
				local r, g, b = 0.8, 0.76, 0.69
				if tip.old then r, g, b = C.bad[1], C.bad[2], C.bad[3] end
				GameTooltip:AddDoubleLine("Behind", tip.behind == 1 and "1 day" or tip.behind .. " days", 0.8, 0.76, 0.69, r, g, b)
			end
			if tip.heard then GameTooltip:AddDoubleLine("Last heard", UI.Ago(tip.heard), 0.8, 0.76, 0.69, 1, 1, 1) end
		elseif tip.known then
			GameTooltip:AddLine("Has the addon. Its version shows once it is online with you.", 0.8, 0.76, 0.69, true)
		else
			GameTooltip:AddLine("The addon has never been heard from this member.", 0.8, 0.76, 0.69, true)
		end
		GameTooltip:Show()
	end)
	card.addon:SetScript("OnLeave", GameTooltip_Hide)
	card.manage = UI.Button(card, "Manage", math.floor((width - 40) / 3), 22)
	card.manage:SetPoint("BOTTOMRIGHT", -14, 10)
	card.manage:SetScript("OnClick", function()
		UI.GameGuildWindow(("Rank and notes are changed in the game's guild window: click %s in its member list."):format(card.member or ns.Me()))
	end)
	UI.Tip(card.manage, "Rank, notes and removal", "Opens the game's own guild window. WoW: Forever lets only that window change these.")
	card.note = UI.Edit(card, width - 28, 22)
	card.note:SetPoint("BOTTOMLEFT", 14, 38)
	-- Named above the box whatever is in it: a note with no name on it is taken for one of the game's two
	local noteName = UI.Label(card.note, UI.NOTE)
	noteName:SetPoint("BOTTOMLEFT", card.note, "TOPLEFT", 0, 4)
	card.note:SetMaxLetters(Store.NOTE_MAX)
	card.note.who = false
	card.note:HookScript("OnEditFocusGained", function(self) self.who = card.member or false end)
	card.note:HookScript("OnEditFocusLost", function(self)
		local who = self.who or card.member
		self.who = false
		if who then Store.SetNote(who, self:GetText()) end
	end)
	UI.Tip(card.note, UI.NOTE, UI.NOTE_TIP)
	card.Fill = FillCard
	return card
end

-- Members --------------------------------------------------------------------
-- The list the game's guild window has, with the columns players look for there and whether each member
-- has the addon, and a card for the member you click with everything the addon knows about them.

do
	local list, card, search, foot
	local toggles, picked = { online = false, cap = false }, nil
	local CARD_W = 220

	local function Refresh()
		local g, rows, on = ns.G(), {}, 0
		local find, newest = search:GetText():lower(), ns.NewestVersion()
		for name, m in pairs(ns.roster) do
			if m.online then on = on + 1 end
			-- Not a column any more, and still searched: the professions are on the card and on their own tab
			local skills = Share.ProfessionText(name, true)
			if (not toggles.online or m.online) and (not toggles.cap or m.level >= ns.LEVEL_CAP)
				and (find == "" or name:lower():find(find, 1, true) or m.zone:lower():find(find, 1, true)
					or m.rank:lower():find(find, 1, true) or skills:lower():find(find, 1, true)) then
				local _, known, behind = Addon(g, name, newest)
				rows[#rows + 1] = {
					name = name, player = name, level = m.level, zone = m.online and m.zone or (m.away and (UI.Away(m.away) .. " ago") or ""), rank = m.rank,
					addon = known and (behind >= OLD and "Old" or "Yes") or "No", online = m.online, rankIndex = m.rankIndex,
				}
			end
		end
		table.sort(rows, function(a, b)
			if a.online ~= b.online then return a.online end
			if a.rankIndex ~= b.rankIndex then return a.rankIndex < b.rankIndex end
			return a.name < b.name
		end)
		list:SetData(rows)
		local total = 0
		for _ in pairs(ns.roster) do total = total + 1 end
		foot:SetText(("%d shown. %d of %d online."):format(#rows, on, total))
		for key, chip in pairs(toggles.chips) do UI.Lit(chip, toggles[key]) end
		card:Fill(picked or ns.Me())
	end

	local function Build(page)
		-- Search and Filter over the list, as the profession window has them over its recipes
		search = UI.Edit(page, 190, 22, "Name, zone, rank, profession", "search")
		search:SetPoint("TOPLEFT", PAD + 4, -9)
		search:HookScript("OnTextChanged", function() UI.Refresh() end)
		toggles.chips = {}
		local choices = { { "online", "Online only", 90 }, { "cap", "Level " .. ns.LEVEL_CAP, 70 } }
		local filter = UI.Filter(page, choices, toggles, UI.Refresh)
		local after = PAD + 204
		if filter then
			filter:SetPoint("LEFT", search, "RIGHT", 8, 0)
			after = after + 104
		else
			for i, def in ipairs(choices) do
				local chip = UI.Button(page, def[2], def[3], 22, "chip")
				chip:SetPoint("TOPLEFT", after + (i - 1) * 96, -9)
				chip:SetScript("OnClick", function()
					toggles[def[1]] = not toggles[def[1]]
					UI.Refresh()
				end)
				toggles.chips[def[1]] = chip
			end
			after = after + 2 * 96 - 2
		end
		foot = UI.Note(page, "")
		foot:SetPoint("TOPLEFT", after, -14)

		local listW = W - CARD_W - PAD
		list = UI.Table(page, listW, H - 38, {
			{ key = "dot", title = "", w = 14 },
			{ key = "cls", title = "", w = 16, class = true },
			{ key = "player", title = "Name" },
			{ key = "level", title = "Lvl", w = 22, align = "RIGHT", color = C.sec },
			{ key = "zone", title = "Zone", w = 124, color = C.sec },
			{ key = "rank", title = "Rank", w = 84, color = C.sec },
			{ key = "addon", title = "Addon", w = 40, align = "RIGHT" },
		}, 20, {
			own = true, empty = "Nobody matches. The guild list may still be loading.",
			build = function(row)
				row.dot = UI.Dot(row, 12)
				row.crown = UI.Crown(row, "player")
			end,
			selected = function(d) return d.name == (picked or ns.Me()) end,
			onClick = function(d, button)
				picked = d.name
				if button == "RightButton" then UI.Whisper(d.name) end
				UI.Refresh()
			end,
			fill = function(row, d)
				row.dot:Set(d.online)
				row.crown:Set(d.name)
				row.cells.player:SetTextColor(ns.ClassColor(d.name))
				local c = d.online and C.sec or C.muted
				row.cells.zone:SetTextColor(c[1], c[2], c[3])
				local ac = d.addon == "Yes" and C.good or d.addon == "Old" and C.amber or C.bad
				row.cells.addon:SetTextColor(ac[1], ac[2], ac[3])
			end,
		})
		list:SetPoint("TOPLEFT", 0, -38)
		ns.memberList = list

		card = MemberCard(page, CARD_W, H - 16)
		card:SetPoint("TOPRIGHT", -PAD, -8)
		ns.memberCard = card
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "members", group = "Guild", title = "Members",
		build = Build, refresh = Refresh,
	}
end

-- Professions ----------------------------------------------------------------

do
	local list, search, foot, pick
	-- Which professions are shown: any number of them, all to begin with
	local chips, shown = {}, {}
	for _, name in ipairs(Share.PROFESSIONS) do shown[name] = true end
	local function Count()
		local n, one = 0, nil
		for _, name in ipairs(Share.PROFESSIONS) do
			if shown[name] then n, one = n + 1, one or name end
		end
		return n, one
	end
	local function SetAll(on)
		for _, name in ipairs(Share.PROFESSIONS) do shown[name] = on end
		UI.Refresh()
	end
	local function Label()
		local n, one = Count()
		return n == #Share.PROFESSIONS and "All professions" or n == 0 and "No profession" or n == 1 and one or (n .. " professions")
	end
	-- A click in the menu leaves it open, where the game has a word for that
	local function Stay()
		return MenuResponse and MenuResponse.Refresh or nil
	end

	local function Refresh()
		local find, rows = search:GetText():lower(), {}
		-- How many recipes of the profession the member's addon has told of
		local books = {}
		local function Known(name, prof)
			books[name] = books[name] or Share.MemberRecipes(name)
			local n = 0
			for _ in pairs(books[name][prof] or {}) do n = n + 1 end
			return n > 0 and n or ""
		end
		for _, row in ipairs(Share.Skills()) do
			if shown[row.prof] ~= false and (find == "" or row.name:lower():find(find, 1, true)) then
				local m = ns.roster[row.name]
				local profile = Share.Profile(row.name)
				rows[#rows + 1] = {
					name = row.name, player = row.name, prof = row.prof, skill = row.skill or "", recipes = Known(row.name, row.prof), rank = row.skill or -1, online = m and m.online or false,
					main = profile and profile.main and ("alt of " .. profile.main) or "",
				}
			end
		end
		table.sort(rows, function(a, b)
			if a.prof ~= b.prof then return a.prof < b.prof end
			if a.rank ~= b.rank then return a.rank > b.rank end
			return a.name < b.name
		end)
		list:SetData(rows)
		for name, chip in pairs(chips) do UI.Lit(chip, shown[name] == true) end
		if pick then pick:Relabel() end
		foot:SetText(#rows .. " shown")
	end

	local function Build(page)
		-- The game's dropdown picks the professions, any number of them, with all and none at the top. Where
		-- the client has none, one chip a profession.
		pick = UI.Dropdown(page, 180, function(root)
			root:CreateButton("Select all", function()
				SetAll(true)
				return Stay()
			end)
			root:CreateButton("Unselect all", function()
				SetAll(false)
				return Stay()
			end)
			if root.CreateDivider then root:CreateDivider() end
			for _, name in ipairs(Share.PROFESSIONS) do
				root:CreateCheckbox(name, function() return shown[name] == true end, function()
					shown[name] = not shown[name]
					UI.Refresh()
					return Stay()
				end)
			end
		end, Label)
		local x, y = PAD, -8
		search = UI.Edit(page, 200, 22, "Search a member", "search")
		if pick then
			pick:SetPoint("TOPLEFT", PAD, -6)
			search:SetPoint("TOPLEFT", PAD + 196, -8)
			y = y + 28
		else
			local function Chip(text, click)
				local width = math.floor(24 + #text * 6.4)
				if x + width > W - PAD then x, y = PAD, y - 26 end
				local chip = UI.Button(page, text, width, 22, "chip")
				chip:SetPoint("TOPLEFT", x, y)
				chip:SetScript("OnClick", click)
				x = x + width + 6
				return chip
			end
			Chip("Select all", function() SetAll(true) end)
			Chip("Unselect all", function() SetAll(false) end)
			for _, name in ipairs(Share.PROFESSIONS) do
				chips[name] = Chip(name, function()
					shown[name] = not shown[name]
					UI.Refresh()
				end)
			end
			search:SetPoint("TOPLEFT", PAD + 4, y - 28)
		end
		search:HookScript("OnTextChanged", function() UI.Refresh() end)
		foot = UI.Note(page, "")
		foot:SetPoint("LEFT", search, "RIGHT", 12, 0)
		local top = -y + 28 + 26
		list = UI.Table(page, W, H - top, {
			{ key = "dot", title = "", w = 14 },
			{ key = "cls", title = "", w = 16, class = true },
			{ key = "player", title = "Member", w = 220 },
			{ key = "prof", title = "Profession", w = 150 },
			{ key = "skill", title = "Skill", w = 50, align = "RIGHT", color = C.accent },
			{ key = "recipes", title = "Recipes", w = 60, align = "RIGHT", color = C.sec },
			{ key = "main", title = "" , color = C.muted },
		}, 20, {
			empty = "Nothing known yet. The guild list may still be loading.",
			build = function(row) row.dot = UI.Dot(row, 12) end,
			fill = function(row, d)
				row.dot:Set(d.online)
				row.cells.player:SetTextColor(ns.ClassColor(d.name))
			end,
			onClick = function(d, button)
				if button == "RightButton" then UI.Whisper(d.name) else ns.ShowRecipes(d.name, d.prof) end
			end,
		})
		list:SetPoint("TOPLEFT", 0, -top)
		ns.craftersList = list
		ns.craftersPick = {
			all = function() SetAll(true) end, none = function() SetAll(false) end, label = Label,
			toggle = function(name)
				shown[name] = not shown[name]
				UI.Refresh()
			end,
		}
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "professions", group = "Professions", nav = "Crafters", title = "Professions",
		build = Build, refresh = Refresh,
	}
end

-- Recipes --------------------------------------------------------------------
-- One profession at a time: every recipe someone in the guild knows and who knows it, from what each member's
-- own addon tells. The recipes nobody knows yet are one click away.

do
	local list, search, foot, pick, state
	local chips, modes = {}, {}
	local missing = false
	-- How many lines are known and missing in the profession picked, for the Known / Missing dropdown
	local counts = { 0, 0 }
	local function StateText(isMissing)
		return isMissing and ("Missing " .. counts[2]) or ("Known " .. counts[1])
	end
	local MUTED = "|cff8c8577"

	local function Online(name)
		local m = ns.roster[name]
		return name == ns.Me() or (m ~= nil and m.online == true)
	end

	local ALL = "All"

	-- The profession looked at last, or the one the guild knows most of
	local function Prof()
		local saved = ns.db and ns.db.ui.recipes
		if saved == ALL or saved and ns.Recipes.list[saved] then return saved end
		local best, most = ns.Recipes.order[1], 0
		for _, name in ipairs(ns.Recipes.order) do
			local n = 0
			for _ in pairs(Share.Crafters(name)) do n = n + 1 end
			if n > most then best, most = name, n end
		end
		return best
	end

	local function SetProf(name)
		if ns.db then ns.db.ui.recipes = name end
		UI.Refresh()
	end

	-- A cooldown recipe: ready, or how long until it is
	local function Cooldown(name, spell)
		local at = spell and Share.ReadyAt(name, spell)
		if not at then return "" end
		local left = at - ns.Now()
		if left <= 0 then return " |cff4ae04aready|r" end
		-- Rounded up to whole minutes first and split after, so 1 h 59 m 30 s reads 2h 0m and never 1h 0m
		local minutes = math.ceil(left / 60)
		local d, h, m = math.floor(minutes / 1440), math.floor(minutes % 1440 / 60), minutes % 60
		return " " .. MUTED .. (d > 0 and ("%dd %dh"):format(d, h) or h > 0 and ("%dh %dm"):format(h, m) or ("%dm"):format(m)) .. "|r"
	end
	ns.RecipeCooldown = Cooldown

	-- Whoever is online first, in their class colour; the rest quiet. A cooldown recipe says when each is ready.
	local function Who(names, spell)
		table.sort(names, function(a, b)
			local ao, bo = Online(a), Online(b)
			if ao ~= bo then return ao end
			return a < b
		end)
		local parts = {}
		for i, name in ipairs(names) do
			if i > 3 then
				parts[#parts + 1] = ("%s+%d more|r"):format(MUTED, #names - 3)
				break
			end
			if Online(name) then
				local r, g, b = ns.ClassColor(name)
				parts[#parts + 1] = ("|cff%02x%02x%02x%s|r"):format(r * 255, g * 255, b * 255, name) .. Cooldown(name, spell)
			else
				parts[#parts + 1] = MUTED .. name .. "|r" .. Cooldown(name, spell)
			end
		end
		return table.concat(parts, ", ")
	end

	local function Icon(recipe)
		local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
		local texture = (C_Spell and C_Spell.GetSpellTexture) or GetSpellTexture
		local ok, a, _, _, _, e
		if recipe[2] > 0 and instant then
			ok, a, _, _, _, e = pcall(instant, recipe[2])
			if ok and e then return e end
		end
		if texture then
			ok, a = pcall(texture, recipe[1])
			if ok and a then return a end
		end
	end

	-- Everyone who can make it, online first, for the line's tooltip
	local function TipLines(names, spell)
		local lines = { ("|cffffd100Can make (%d)|r"):format(#names) }
		for _, name in ipairs(names) do
			local r, g, b = ns.ClassColor(name)
			lines[#lines + 1] = ("|cff%02x%02x%02x%s|r%s%s"):format(r * 255, g * 255, b * 255, name, Cooldown(name, spell), Online(name) and "" or (MUTED .. "  offline|r"))
		end
		return lines
	end

	-- One line an item: the recipes that make the same item are one, and whoever knows any of them can make it
	local function Lines(prof)
		if prof == ALL then
			local lines = {}
			for _, name in ipairs(ns.Recipes.order) do
				for _, line in ipairs(Lines(name)) do lines[#lines + 1] = line end
			end
			return lines
		end
		local who, lines, byKey = Share.Crafters(prof), {}, {}
		for _, recipe in ipairs(ns.Recipes.list[prof]) do
			local key = recipe[2] > 0 and ("i" .. recipe[2]) or ("s" .. recipe[1])
			local line = byKey[key]
			if not line then
				line = { recipe = recipe, set = {} }
				byKey[key] = line
				lines[#lines + 1] = line
			end
			for _, name in ipairs(who[recipe[1]] or {}) do line.set[name] = true end
		end
		for _, line in ipairs(lines) do
			local names = {}
			for name in pairs(line.set) do names[#names + 1] = name end
			line.names = #names > 0 and names or nil
		end
		return lines
	end

	local function Refresh()
		local prof, find = Prof(), search:GetText():lower()
		local rows, known, lacking = {}, 0, 0
		for _, line in ipairs(Lines(prof)) do
			local recipe, names = line.recipe, line.names
			if names then known = known + 1 else lacking = lacking + 1 end
			if (names == nil) == missing then
				local hit = find == "" or recipe[4]:lower():find(find, 1, true) ~= nil
				for _, name in ipairs(not hit and names or {}) do
					if name:lower():find(find, 1, true) then
						hit = true
						break
					end
				end
				if hit then
					local spell = Share.COOLDOWNS[recipe[1]] and recipe[1] or nil
					local text = names and Who(names, spell) or ""
					rows[#rows + 1] = {
						recipe = recipe[4], quality = recipe[3], icon = Icon(recipe), tip = recipe[2] > 0 and recipe[2] or nil, spellTip = recipe[1],
						who = text, names = names, count = names and #names or "", tipLines = names and TipLines(names, spell) or nil,
					}
				end
			end
		end
		list.empty:SetText(find ~= "" and "No match." or missing and "Nothing missing." or "No recipes known yet.")
		list:SetData(rows)
		counts[1], counts[2] = known, lacking
		if modes[1] then
			modes[1].text:SetText(StateText(false))
			modes[2].text:SetText(StateText(true))
			UI.Lit(modes[1], not missing)
			UI.Lit(modes[2], missing)
		end
		if state then
			pcall(state.GenerateMenu, state)
			state:Relabel()
		end
		if pick then
			pcall(pick.GenerateMenu, pick)
			pick:Relabel()
		end
		for name, chip in pairs(chips) do UI.Lit(chip, name == prof) end
		foot:SetText(#rows .. " shown")
	end

	local function Build(page)
		-- The game's dropdown picks the profession; where the client has none, one chip a profession
		local names = { ALL }
		for _, name in ipairs(ns.Recipes.order) do names[#names + 1] = name end
		pick = UI.Dropdown(page, 150, function(root)
			for _, name in ipairs(names) do
				root:CreateRadio(name, function() return Prof() == name end, function() SetProf(name) end)
			end
		end, Prof)
		local x, y = PAD, -8
		if pick then
			pick:SetPoint("TOPLEFT", PAD, -4)
			x = PAD + 160
		else
			for _, name in ipairs(names) do
				local width = math.floor(16 + #name * 5.6)
				if x + width > W - PAD then x, y = PAD, y - 26 end
				local chip = UI.Button(page, name, width, 22, "chip")
				chip:SetPoint("TOPLEFT", x, y)
				chip:SetScript("OnClick", function() SetProf(name) end)
				chips[name] = chip
				x = x + width + 4
			end
			x, y = PAD, y - 28
		end
		-- Known or Missing: a dropdown next to the profession's, Known first; chips where the client has none
		state = pick and UI.Dropdown(page, 130, function(root)
			for _, isMissing in ipairs({ false, true }) do
				root:CreateRadio(StateText(isMissing), function() return missing == isMissing end, function()
					missing = isMissing
					UI.Refresh()
				end)
			end
		end, function() return StateText(missing) end)
		local searchX = x + 4
		if state then
			state:SetPoint("TOPLEFT", x, -4)
			searchX = x + 150
		else
			for i, isMissing in ipairs({ false, true }) do
				local chip = UI.Button(page, "", 92, 22, "chip")
				chip:SetPoint("TOPLEFT", x + 204 + (i - 1) * 96, y + 3)
				chip:SetScript("OnClick", function()
					missing = isMissing
					UI.Refresh()
				end)
				modes[i] = chip
			end
		end
		search = UI.Edit(page, 190, 22, "Recipe or member", "search")
		search:SetPoint("TOPLEFT", searchX, y + 3)
		search:HookScript("OnTextChanged", function() UI.Refresh() end)
		foot = UI.Note(page, "")
		foot:SetPoint("TOPRIGHT", -PAD, y - 3)
		local top = -y + 26
		list = UI.Table(page, W, H - top, {
			{ key = "icon", title = "", w = 16, icon = true },
			{ key = "recipe", title = "Recipe", w = 250 },
			{ key = "count", title = "", w = 22, align = "RIGHT", color = C.accent },
			{ key = "who", title = "Can make" },
		}, 20, {
			fill = function(row, d)
				local color = not d.names and C.sec or ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[d.quality]
				if color and color.r then
					row.cells.recipe:SetTextColor(color.r, color.g, color.b)
				else
					color = color or C.text
					row.cells.recipe:SetTextColor(color[1], color[2], color[3])
				end
				row.cells.icon:SetDesaturated(not d.names)
			end,
			onClick = function(d, button)
				if button == "RightButton" and d.names and Online(d.names[1]) and d.names[1] ~= ns.Me() then UI.Whisper(d.names[1]) end
			end,
		})
		list:SetPoint("TOPLEFT", 0, -top)
		ns.recipesPage = {
			list = list, modes = modes, search = search, state = state,
			label = StateText, missing = function() return missing end,
			show = function(isMissing)
				missing = isMissing
				UI.Refresh()
			end,
		}
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "recipes", group = "Professions", nav = "Recipes", title = "Recipes",
		build = Build, refresh = Refresh,
	}

	-- One member's recipes in a window over the page: a tab a profession they share recipes for
	local box
	local function BuildBox()
		box = CreateFrame("Frame", "LeatherGearSolidRecipes", UIParent)
		box:SetSize(470, 470)
		box:SetFrameStrata("DIALOG")
		box:SetToplevel(true)
		box:EnableMouse(true)
		box:SetMovable(true)
		box:RegisterForDrag("LeftButton")
		box:SetScript("OnDragStart", box.StartMoving)
		box:SetScript("OnDragStop", box.StopMovingOrSizing)
		box:SetClampedToScreen(true)
		UI.Box(box, { C.bg[1], C.bg[2], C.bg[3], 0.97 }, C.line)
		tinsert(UISpecialFrames, "LeatherGearSolidRecipes")
		box.name = UI.Text(box, "title")
		box.name:SetPoint("TOPLEFT", 14, -12)
		box.sub = UI.Note(box, "")
		box.sub:SetPoint("TOPLEFT", box.name, "BOTTOMLEFT", 0, -3)
		local close = UI.Close(box, function() box:Hide() end)
		close:SetPoint("TOPRIGHT", -4, -4)
		box.close = close
		box.tabs = {}
		for i = 1, #ns.Recipes.order do
			local tab = UI.Button(box, "", 96, 22, "chip")
			tab:SetScript("OnClick", function(self)
				box.prof = self.prof
				box:Refresh()
			end)
			box.tabs[i] = tab
		end
		box.search = UI.Edit(box, 180, 22, "Search a recipe", "search")
		box.search:HookScript("OnTextChanged", function() if box:IsShown() then box:Refresh() end end)
		box.count = UI.Note(box, "")
		box.list = UI.Table(box, 450, 330, {
			{ key = "icon", title = "", w = 16, icon = true },
			{ key = "recipe", title = "Recipe" },
			{ key = "cd", title = "", w = 70, align = "RIGHT", font = "small" },
		}, 20, {
			noHeader = true,
			empty = "No recipes shared yet.",
			fill = function(row, d)
				local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[d.quality]
				if color and color.r then row.cells.recipe:SetTextColor(color.r, color.g, color.b) end
			end,
		})
		box.list:SetPoint("BOTTOMLEFT", 10, 10)
		local main = _G.LeatherGearSolidFrame
		if main then main:HookScript("OnHide", function() box:Hide() end) end

		function box:Refresh()
			local books, profs = Share.MemberRecipes(self.who), {}
			for _, prof in ipairs(ns.Recipes.order) do
				if books[prof] and next(books[prof]) then profs[#profs + 1] = prof end
			end
			if not books[self.prof] or not next(books[self.prof]) then self.prof = profs[1] end
			local r, g, b = ns.ClassColor(self.who)
			self.name:SetText(self.who)
			self.name:SetTextColor(r, g, b)
			local m = ns.roster[self.who]
			self.sub:SetText(m and (("Level %d %s%s"):format(m.level or 0, m.class or "", Online(self.who) and "" or ", offline")) or "")
			-- The tabs, wrapped onto a second line when they do not fit
			local x, y = 14, -52
			for i, tab in ipairs(self.tabs) do
				local prof = profs[i]
				tab:SetShown(prof ~= nil)
				if prof then
					local width = math.floor(18 + #prof * 6)
					if x + width > 470 - 14 then x, y = 14, y - 26 end
					tab.prof = prof
					tab.text:SetText(prof)
					tab:SetWidth(width)
					tab:ClearAllPoints()
					tab:SetPoint("TOPLEFT", x, y)
					UI.Lit(tab, prof == self.prof)
					x = x + width + 4
				end
			end
			self.search:ClearAllPoints()
			self.search:SetPoint("TOPLEFT", 18, y - 30)
			self.count:ClearAllPoints()
			self.count:SetPoint("LEFT", self.search, "RIGHT", 12, 0)
			local find, rows, seen = self.search:GetText():lower(), {}, {}
			local known = self.prof and books[self.prof] or {}
			for _, recipe in ipairs(self.prof and ns.Recipes.list[self.prof] or {}) do
				local key = recipe[2] > 0 and ("i" .. recipe[2]) or ("s" .. recipe[1])
				if known[recipe[1]] and not seen[key] and (find == "" or recipe[4]:lower():find(find, 1, true)) then
					seen[key] = true
					rows[#rows + 1] = { recipe = recipe[4], quality = recipe[3], icon = Icon(recipe), tip = recipe[2] > 0 and recipe[2] or nil, spellTip = recipe[1],
						cd = Cooldown(self.who, recipe[1]):gsub("^ ", "") }
				end
			end
			table.sort(rows, function(a, b) return a.recipe < b.recipe end)
			self.list:SetData(rows)
			self.count:SetText(self.prof and (#rows .. " recipes") or "")
			-- The list keeps its height; the window grows by a line of tabs
			self:SetHeight(-y + 30 + 30 + 330 + 10)
		end
	end

	function ns.ShowRecipes(name, prof)
		if not box then BuildBox() end
		if box:IsShown() and box.who == name and (not prof or box.prof == prof) then return box:Hide() end
		box.who, box.prof = name, prof
		box.search:SetText("")
		box:ClearAllPoints()
		local main = _G.LeatherGearSolidFrame
		if main then box:SetPoint("CENTER", main, "CENTER", 0, 0) else box:SetPoint("CENTER") end
		box:Show()
		box:Raise()
		box:Refresh()
		ns.recipesBox = box
	end
end
