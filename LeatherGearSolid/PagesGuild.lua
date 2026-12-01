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

function ns.When(at)
	return date("%a %d %b, %H:%M", at)
end

function ns.Counts(id)
	local g, counts = ns.G(), { yes = 0, maybe = 0, no = 0 }
	for _, r in pairs(g and g.signups or {}) do
		if r.e == id and counts[r.s] then counts[r.s] = counts[r.s] + 1 end
	end
	return counts
end

-- Home -----------------------------------------------------------------------
-- Four things and no more: what you still have to do, the next raid, what the officers want you to know,
-- and what changed in the guild. Who is online is on the chat page, where the game's own window has it.

do
	local motd, todo, raid, notices, news

	-- At most three things this player still has to do, each with the page that settles it
	local function ForYou()
		local g, me, out = ns.G(), ns.Me(), {}
		if not g then return { { text = "You are not in a guild." } } end
		local event = Share.Events()[1]
		if event and not Share.Answer(event.id, me) then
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
		if #Store.List(me) == 0 then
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
		local text = ns.MOTD()
		motd:SetText(text ~= "" and text or "No message of the day.")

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

		local event = Share.Events()[1]
		raid.event = event or false
		raid.name:SetText(event and event.name or "No raid night is planned yet.")
		raid.when:SetText(event and ns.When(event.at) or "")
		raid.note:SetText(event and event.note or "")
		local counts = event and ns.Counts(event.id)
		raid.counts:SetText(counts and ("%d coming, %d maybe, %d can't"):format(counts.yes, counts.maybe, counts.no) or "")
		local mine = event and Share.Answer(event.id, me)
		for _, b in ipairs(raid.buttons) do
			b:SetShown(event ~= nil)
			UI.Lit(b, mine == b.status, b.color)
		end
		raid.more:SetShown(event ~= nil)

		local list = Share.Notices()
		for i, box in ipairs(notices.boxes) do
			local n = list[i]
			box:SetShown(n ~= nil)
			if n then
				box.title:SetText(n.title)
				box.meta:SetText(n.by .. ", " .. UI.Ago(n.at))
				box.text:SetText(n.text)
			end
		end
		notices.empty:SetShown(#list == 0)

		local wall = {}
		for _, n in ipairs(g and g.news or {}) do
			wall[#wall + 1] = { text = (NEWS[n.k] or "%s"):format(n.n, n.d or ""), when = UI.Ago(n.t), kind = n.k }
		end
		news:SetData(wall)
	end

	local function Build(page)
		local label = UI.Label(page, "Message of the day")
		label:SetPoint("TOPLEFT", PAD + 4, -8)
		motd = UI.Text(page, "body")
		motd:SetPoint("TOPLEFT", PAD + 4, -22)
		motd:SetWidth(W - PAD * 2 - 8)
		motd:SetHeight(26)
		motd:SetJustifyV("TOP")

		local top = -56
		local gap = 28
		local leftW = math.floor((W - PAD * 2 - 8 - gap) / 2)
		local rightX = PAD + 4 + leftW + gap

		todo = UI.Section(page, "For you", leftW, 96)
		todo:SetPoint("TOPLEFT", PAD + 4, top)
		todo.lines = {}
		for i = 1, 3 do
			local line = CreateFrame("Frame", nil, todo)
			line:SetSize(leftW, 22)
			line:SetPoint("TOPLEFT", 0, -24 - (i - 1) * 24)
			line.text = UI.Text(line, "body")
			line.text:SetPoint("LEFT")
			line.text:SetWidth(leftW - 90)
			line.text:SetWordWrap(false)
			line.button = UI.Button(line, "", 80, 22)
			line.button:SetPoint("RIGHT")
			line.page = false
			line.button:SetScript("OnClick", function() if line.page then UI.Open(line.page) end end)
			todo.lines[i] = line
		end

		raid = UI.Section(page, "Next raid night", leftW, 120)
		raid:SetPoint("TOPLEFT", todo, "BOTTOMLEFT", 0, -12)
		raid.event = false
		raid.name = UI.Text(raid, "title")
		raid.name:SetPoint("TOPLEFT", 0, -24)
		raid.when = UI.Text(raid, "body", C.sec)
		raid.when:SetPoint("TOPLEFT", 0, -44)
		raid.counts = UI.Text(raid, "small", C.muted)
		raid.counts:SetPoint("TOPRIGHT", 0, -45)
		raid.note = UI.Note(raid, "")
		raid.note:SetPoint("TOPLEFT", 0, -62)
		raid.note:SetWidth(leftW)
		raid.note:SetHeight(24)
		raid.buttons = {}
		for i, answer in ipairs(ANSWERS) do
			local b = UI.Button(raid, answer[2], 80, 24, "chip")
			b:SetPoint("TOPLEFT", (i - 1) * 86, -92)
			b.status, b.color = answer[1], answer[3]
			b:SetScript("OnClick", function() if raid.event then Share.Sign(raid.event.id, answer[1]) end end)
			raid.buttons[i] = b
		end
		raid.more = UI.Button(raid, "Who is coming", 110, 22)
		raid.more:SetPoint("TOPRIGHT", 0, -93)
		raid.more:SetScript("OnClick", function() UI.Open("nights") end)

		local rightW = W - rightX - PAD - 4
		local noticesH = 148
		notices = UI.Section(page, "Notices", rightW, noticesH)
		notices:SetPoint("TOPLEFT", rightX, top)
		notices.empty = UI.Note(notices, "Nothing from the officers right now.")
		notices.empty:SetPoint("TOPLEFT", 0, -26)
		notices.boxes = {}
		for i = 1, 2 do
			local box = CreateFrame("Frame", nil, notices)
			box:SetSize(rightW, 58)
			box:SetPoint("TOPLEFT", 0, -24 - (i - 1) * 62)
			box.title = UI.Text(box, "bold")
			box.title:SetPoint("TOPLEFT")
			box.meta = UI.Text(box, "small", C.muted)
			box.meta:SetPoint("TOPRIGHT")
			box.text = UI.Text(box, "body", C.sec)
			box.text:SetPoint("TOPLEFT", 0, -16)
			box.text:SetWidth(rightW)
			box.text:SetHeight(40)
			box.text:SetJustifyV("TOP")
			notices.boxes[i] = box
		end

		local newsH = H + top - noticesH - 12 - 6
		local wall = UI.Section(page, "Guild news", rightW, newsH)
		wall:SetPoint("TOPLEFT", notices, "BOTTOMLEFT", 0, -12)
		news = UI.Table(wall, rightW + 12, newsH - 22, {
			{ key = "text" },
			{ key = "when", w = 70, align = "RIGHT", font = "small", color = C.muted },
		}, 20, {
			noHeader = true, empty = "Joins, promotions and level 60s show here as they happen.",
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
			noHeader = true, empty = "Joins, promotions and level 60s show here as they happen.",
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
-- Everything about one member. It sits on the Members page, and opens beside the window from the member
-- list on the chat page, the way the game's guild window opens its own.

local CARD_LABEL_W = 78

local function TeamSlot(g, name)
	for i, row in ipairs(g.raid and g.raid.rows or {}) do
		if row.p == name then return i, row end
	end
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
	if not m then
		card.what:SetText("Not in the guild list")
		for _, line in ipairs(card.lines) do line:Hide() end
		return
	end
	card.what:SetText(("Level %d %s"):format(m.level, m.class or ""))
	lines[#lines + 1] = { "Rank", m.rank }
	lines[#lines + 1] = m.online and { "Zone", m.zone } or { "Last seen", UI.Away(m.away) .. " ago" }
	if m.note ~= "" then lines[#lines + 1] = { "Note", m.note } end
	if m.onote ~= "" and SeesOfficerNote() then lines[#lines + 1] = { "Officer note", m.onote } end
	local skills = Share.ProfessionText(name, false, "\n")
	if skills ~= "" then lines[#lines + 1] = { "Professions", skills } end
	local profile = Share.Profile(name)
	if profile and profile.main then lines[#lines + 1] = { "Main", profile.main } end
	local alts = {}
	for other, p in pairs(g and g.profiles or {}) do
		if p.main == name then alts[#alts + 1] = other end
	end
	if #alts > 0 then
		table.sort(alts)
		lines[#lines + 1] = { "Alts", table.concat(alts, ", ") }
	end
	if g then
		local slot, row = TeamSlot(g, name)
		if slot then lines[#lines + 1] = { "Raid team", row.r .. (Store.RowSpec(row) and (", " .. Store.RowSpec(row)) or "") } end
		local came, taken = Share.Attendance(name)
		if taken > 0 then lines[#lines + 1] = { "Raid nights", came .. " of " .. taken } end
		local w = g.wish[name]
		lines[#lines + 1] = { "Wishlist", w and #w.items > 0 and (#w.items == 1 and "1 item" or #w.items .. " items") or "Empty" }
		lines[#lines + 1] = { "Loot received", tostring(Store.GotCount(name)) }
		if profile then lines[#lines + 1] = { "Onyxia key", profile.ony and "Has it" or "Not yet" } end
		local peer = g.peers[name]
		lines[#lines + 1] = { "Addon", name == ns.Me() and ("v" .. ns.VERSION) or peer and ("v" .. peer.v) or "Not seen" }
	end
	-- What does not fit above the buttons is left out, so the least telling lines come last
	local y, floor = -56, -(card.height - 40)
	for i, line in ipairs(card.lines) do
		local data = lines[i]
		local height = 14
		if data then
			line.label:SetText(data[1])
			line.value:SetText(data[2] or "")
			height = math.max(14, math.ceil(line.value:GetStringHeight() or 14))
		end
		local fits = data ~= nil and y - height >= floor
		line:SetShown(fits)
		if fits then
			line:ClearAllPoints()
			line:SetPoint("TOPLEFT", 14, y)
			line:SetHeight(height)
			y = y - height - 5
		elseif data then
			floor = 0
		end
	end
end

local function MemberCard(parent, width, height)
	local card = UI.Card(parent, nil, width, height)
	card.width, card.height = width, height
	card.name = UI.Text(card, "title")
	card.name:SetPoint("TOPLEFT", 14, -10)
	card.name:SetWordWrap(false)
	card.cells, card.widths = { name = card.name }, { name = width - 28 }
	card.crown = UI.Crown(card, "name")
	card.what = UI.Text(card, "body", C.sec)
	card.what:SetPoint("TOPLEFT", 14, -30)
	local rule = UI.Line(card)
	rule:SetHeight(1)
	rule:SetPoint("TOPLEFT", 14, -49)
	rule:SetPoint("TOPRIGHT", -14, -49)
	card.lines = {}
	for i = 1, 14 do
		local line = CreateFrame("Frame", nil, card)
		line:SetSize(width - 28, 14)
		line.label = UI.Label(line, "")
		line.label:SetPoint("TOPLEFT")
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
	card.manage = UI.Button(card, "Manage", math.floor((width - 40) / 3), 22)
	card.manage:SetPoint("BOTTOMRIGHT", -14, 10)
	card.manage:SetScript("OnClick", function()
		UI.GameGuildWindow(("Rank and notes are changed in the game's guild window: click %s in its member list."):format(card.member or ns.Me()))
	end)
	UI.Tip(card.manage, "Rank, notes and removal", "Opens the game's own guild window. WoW: Forever lets only that window change these.")
	card.Fill = FillCard
	return card
end

-- Chat -------------------------------------------------------------------------
-- Guild chat inside the window, read the way the game's own guild window reads it: from the server's
-- history, so the lines from before you logged in are there too.

do
	local lines, box, status, chips, members, count, invite, detail = nil, nil, nil, {}, nil, nil, nil, nil
	local chat = { streams = {}, drawn = {}, requests = 0, stream = "guild" }
	local SIDE_W = 214
	local STREAM = Enum and Enum.ClubStreamType
	local TYPES = { guild = STREAM and STREAM.Guild or 1, officer = STREAM and STREAM.Officer or 2 }
	local PAGE = 60

	local function Locked()
		local check = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
		if not check then return false end
		local locked = check()
		return ns.IsSecret(locked) or locked == true
	end

	local function ReadClub()
		if not (C_Club and C_Club.GetGuildClubId and C_Club.GetStreams) then return false end
		local clubId = C_Club.GetGuildClubId()
		if not clubId or ns.IsSecret(clubId) then return false end
		if clubId ~= chat.clubId then chat.clubId, chat.streams = clubId, {} end
		local streams = C_Club.GetStreams(clubId)
		if type(streams) ~= "table" then return false end
		for _, s in ipairs(streams) do
			if not ns.IsSecret(s.streamId) then
				for key, kind in pairs(TYPES) do
					if s.streamType == kind and not chat.streams[key] then chat.streams[key] = s.streamId end
				end
			end
		end
		return chat.streams[chat.stream] ~= nil
	end

	-- A downloaded range holding nothing, as the game's own guild chat tests one: its newest before its oldest
	local function Empty(range)
		local o, n = range.oldestMessageId, range.newestMessageId
		if type(o) ~= "table" or type(n) ~= "table" then return true end
		if n.epoch ~= o.epoch then return n.epoch < o.epoch end
		return n.position < o.position
	end

	local function Key(id)
		return ("%.0f:%.0f"):format(id.epoch or 0, id.position or 0)
	end

	local function ClassOf(author)
		local info = author.classID and C_CreatureInfo and C_CreatureInfo.GetClassInfo and C_CreatureInfo.GetClassInfo(author.classID)
		return info and info.classFile
	end

	local function Line(m)
		local a = type(m.author) == "table" and m.author or {}
		local name = type(a.name) == "string" and ns.Short(a.name) or "?"
		local class = ClassOf(a) or (ns.roster[name] and ns.roster[name].classFile)
		local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
		local shown = c and ("|c" .. c.colorStr .. name .. "|r") or name
		local stamp = date("%H:%M", math.floor((m.messageId.epoch or 0) / 1000000))
		local text = m.destroyed and "|cff94897a(removed)|r" or (type(m.content) == "string" and m.content or "")
		return "|cff94897a" .. stamp .. "|r  |Hplayer:" .. name .. "|h" .. shown .. "|h: " .. text
	end

	local function Add(m, back)
		if type(m) ~= "table" or type(m.messageId) ~= "table" or ns.IsSecret(m.content) then return end
		local key = Key(m.messageId)
		if chat.drawn[key] then return end
		chat.drawn[key] = true
		if back then lines:BackFillMessage(Line(m)) else lines:AddMessage(Line(m)) end
		if back or not chat.oldest then chat.oldest = m.messageId end
	end

	local function System(text)
		lines:AddMessage(text, C.muted[1], C.muted[2], C.muted[3])
	end

	local function Draw()
		lines:Clear()
		wipe(chat.drawn)
		chat.oldest, chat.loaded, chat.older = nil, false, false
		if Locked() then
			System("Chat is locked here. The lines come back when you leave the instance.")
			return
		end
		if not ReadClub() then return end
		local clubId, streamId = chat.clubId, chat.streams[chat.stream]
		if chat.focused ~= streamId then
			if chat.focused and not (CommunitiesFrame and CommunitiesFrame:IsShown()) then C_Club.UnfocusStream(clubId, chat.focused) end
			C_Club.FocusStream(clubId, streamId)
			chat.focused = streamId
		end
		if not C_Club.IsSubscribedToStream(clubId, streamId) then return end
		chat.loaded = true
		local ranges = C_Club.GetMessageRanges(clubId, streamId)
		local last = type(ranges) == "table" and ranges[#ranges]
		if not last or Empty(last) then
			if chat.requests < 3 then
				chat.requests = chat.requests + 1
				C_Club.RequestMoreMessagesBefore(clubId, streamId, nil)
			end
			return
		end
		local messages = C_Club.GetMessagesBefore(clubId, streamId, last.newestMessageId, PAGE)
		for _, m in ipairs(type(messages) == "table" and messages or {}) do Add(m) end
	end

	local function Older()
		if not (chat.loaded and chat.oldest) or chat.older or Locked() then return end
		local clubId, streamId = chat.clubId, chat.streams[chat.stream]
		local function Fill()
			chat.older = false
			local messages = C_Club.GetMessagesBefore(clubId, streamId, chat.oldest, PAGE)
			if type(messages) ~= "table" then return end
			for i = #messages, 1, -1 do Add(messages[i], true) end
		end
		chat.fill = Fill
		if C_Club.RequestMoreMessagesBefore(clubId, streamId, chat.oldest, PAGE) then Fill() else chat.older = true end
	end

	local function Safe(fn, ...)
		local ok, err = pcall(fn, ...)
		if not ok then geterrorhandler()(err) end
	end

	local function Shown()
		return lines and lines:IsVisible()
	end

	ns.On("CLUB_MESSAGE_ADDED", function(clubId, streamId, messageId)
		if not Shown() or ns.IsSecret(clubId) or clubId ~= chat.clubId or streamId ~= chat.streams[chat.stream] then return end
		if not chat.loaded then return Safe(Draw) end
		Safe(function() Add(C_Club.GetMessageInfo(clubId, streamId, messageId)) end)
	end)
	ns.On("CLUB_MESSAGE_HISTORY_RECEIVED", function(clubId, streamId)
		if not Shown() or ns.IsSecret(clubId) or clubId ~= chat.clubId or streamId ~= chat.streams[chat.stream] then return end
		if chat.older and chat.fill then Safe(chat.fill) else Safe(Draw) end
	end)
	ns.On("CLUB_STREAM_SUBSCRIBED", function()
		if Shown() and not chat.loaded then Safe(Draw) end
	end)

	local function Say()
		local text = box:GetText() or ""
		if text:match("^%s*$") then return box:ClearFocus() end
		local why
		if text:sub(1, 1) == "/" then
			why = "Commands go in the chat window, not here."
		elseif Locked() then
			why = "Chat is locked here, so nothing can be sent until you leave. Your text is still in the box."
		elseif chat.stream == "guild" and C_GuildInfo and C_GuildInfo.CanSpeakInGuildChat and not C_GuildInfo.CanSpeakInGuildChat() then
			why = "Your rank cannot speak in guild chat."
		end
		if not why then
			-- Sent the way /g and /o are, from the Enter the player pressed
			local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
			local ok, err = pcall(send, text, chat.stream == "officer" and "OFFICER" or "GUILD")
			if ok then
				box:SetText("")
				return
			end
			why = "Not sent: " .. tostring(err)
		end
		System(why)
	end

	local function Refresh()
		if not chat.loaded then Safe(Draw) end
		for key, chip in pairs(chips) do
			chip:SetShown(key == "guild" or chat.streams.officer ~= nil)
			UI.Lit(chip, chat.stream == key)
		end
		status:SetText(not (C_Club and C_Club.GetGuildClubId) and "Guild chat is not available on this client."
			or not chat.loaded and "Guild chat is loading ..." or "")

		-- The member list beside the chat, as in the game's guild window: online first, by rank
		local rows, on = {}, 0
		for name, m in pairs(ns.roster) do
			if m.online then on = on + 1 end
			rows[#rows + 1] = { name = name, player = name, level = m.level, online = m.online, rankIndex = m.rankIndex }
		end
		table.sort(rows, function(a, b)
			if a.online ~= b.online then return a.online end
			if a.online and a.rankIndex ~= b.rankIndex then return a.rankIndex < b.rankIndex end
			return a.name < b.name
		end)
		members:SetData(rows)
		count:SetText(on .. " online of " .. #rows)
		invite:SetShown(CanGuildInvite ~= nil and CanGuildInvite() == true)
		if detail:IsShown() then detail:Fill(detail.member) end
	end

	-- The member you click opens beside the window, as in the game's guild window: on its right, or on
	-- its left when the screen has no room there
	local function ShowDetail(name)
		if detail:IsShown() and detail.member == name then
			detail:Hide()
		else
			local window = _G.LeatherGearSolidFrame
			local right, screen = window:GetRight(), UIParent:GetRight()
			detail:ClearAllPoints()
			if type(right) == "number" and type(screen) == "number" and right + detail.width + 4 > screen then
				detail:SetPoint("TOPRIGHT", window, "TOPLEFT", -2, -24)
			else
				detail:SetPoint("TOPLEFT", window, "TOPRIGHT", 2, -24)
			end
			detail:Fill(name)
			detail:Show()
		end
		UI.Refresh()
	end

	local function Invite()
		UI.GameGuildWindow("Guild invites go through the game's guild window: use Invite Member at its bottom.")
	end

	local function MemberTip(row)
		local d = row.data
		local m = d and ns.roster[d.name]
		if not m then return end
		GameTooltip:SetOwner(row, "ANCHOR_LEFT")
		local r, g, b = ns.ClassColor(d.name)
		GameTooltip:SetText(d.name, r, g, b)
		GameTooltip:AddLine(("Level %d %s"):format(m.level, m.class or ""), 1, 1, 1)
		GameTooltip:AddLine(m.rank or "", 1, 0.82, 0)
		GameTooltip:AddLine(m.online and m.zone or ("Last seen " .. UI.Away(m.away) .. " ago"), 0.8, 0.76, 0.69)
		local skills = Share.ProfessionText(d.name)
		if skills ~= "" then GameTooltip:AddLine(skills, 1, 1, 1, true) end
		if m.note ~= "" then GameTooltip:AddLine(m.note, 0.8, 0.76, 0.69, true) end
		GameTooltip:AddLine("Right-click to whisper", 0.58, 0.54, 0.47)
		GameTooltip:Show()
	end

	local function Build(page)
		local x = PAD
		for _, def in ipairs({ { "guild", "Guild" }, { "officer", "Officers" } }) do
			local chip = UI.Button(page, def[2], 84, 22, "chip")
			chip:SetPoint("TOPLEFT", x, -8)
			chip:SetScript("OnClick", function()
				chat.stream, chat.loaded, chat.requests = def[1], false, 0
				UI.Refresh()
			end)
			chips[def[1]] = chip
			x = x + 90
		end
		local holder = CreateFrame("Frame", nil, page)
		holder:SetPoint("TOPLEFT", PAD, -36)
		holder:SetPoint("BOTTOMRIGHT", -(PAD + SIDE_W + 8), 54)
		UI.Box(holder, { 0, 0, 0, 0.3 }, { C.line[1], C.line[2], C.line[3], 0.7 })
		lines = CreateFrame("ScrollingMessageFrame", nil, holder)
		lines:SetPoint("TOPLEFT", 10, -6)
		lines:SetPoint("BOTTOMRIGHT", -10, 6)
		lines:SetFontObject(ChatFontNormal or GameFontHighlight)
		lines:SetJustifyH("LEFT")
		lines:SetIndentedWordWrap(true)
		lines:SetSpacing(3)
		lines:SetFading(false)
		lines:SetMaxLines(400)
		lines:SetHyperlinksEnabled(true)
		lines:EnableMouseWheel(true)
		lines:SetScript("OnMouseWheel", function(self, delta)
			if delta > 0 then
				self:ScrollUp()
				if self:AtTop() then Safe(Older) end
			else
				self:ScrollDown()
			end
		end)
		lines:SetScript("OnHyperlinkClick", function(_, link, text, button)
			local name = link:match("^player:(.+)$")
			if name then UI.Whisper(name) elseif SetItemRef then pcall(SetItemRef, link, text, button) end
		end)
		lines:SetScript("OnHide", function() chat.loaded = false end)
		-- Never focused by itself: a box that took the keyboard would swallow the movement keys
		box = UI.Edit(page, W - PAD * 2 - SIDE_W - 14, 24, "Message the guild")
		box:SetPoint("BOTTOMLEFT", PAD + 4, 24)
		box:SetMaxLetters(255)
		box:SetScript("OnEnterPressed", Say)
		status = UI.Note(page, "")
		status:SetPoint("BOTTOMLEFT", PAD, 7)

		local side = UI.Card(page, "Members", SIDE_W, H - 16)
		side:SetPoint("TOPRIGHT", -PAD, -8)
		side.title:SetPoint("TOPLEFT", 12, -9)
		count = UI.Text(side, "small", C.muted)
		count:SetPoint("TOPRIGHT", -12, -9)
		invite = UI.Button(side, "Invite member", SIDE_W - 24, 22)
		invite:SetPoint("BOTTOM", 0, 8)
		invite:SetScript("OnClick", Invite)
		UI.Tip(invite, "Invite to the guild", "Opens the game's own guild window. WoW: Forever lets only that window invite.")
		members = UI.Table(side, SIDE_W - 2, H - 16 - 28 - 30, {
			{ key = "dot", w = 14 },
			{ key = "player" },
			{ key = "level", w = 20, align = "RIGHT", font = "small", color = C.muted },
		}, 20, {
			noHeader = true, empty = "The guild list is loading.",
			build = function(row)
				row.dot = UI.Dot(row, 12)
				row.crown = UI.Crown(row, "player")
				row:HookScript("OnEnter", MemberTip)
				row:HookScript("OnLeave", GameTooltip_Hide)
			end,
			selected = function(d) return detail:IsShown() and detail.member == d.name end,
			onClick = function(d, button)
				if button == "RightButton" then UI.Whisper(d.name) else ShowDetail(d.name) end
			end,
			fill = function(row, d)
				row.dot:Set(d.online)
				row.crown:Set(d.name)
				if d.online then
					row.cells.player:SetTextColor(ns.ClassColor(d.name))
				else
					row.cells.player:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
				end
			end,
		})
		members:SetPoint("TOPLEFT", 1, -26)

		detail = MemberCard(page, 236, 300)
		detail.bg:SetColorTexture(C.bg[1], C.bg[2], C.bg[3], 0.96)
		detail:EnableMouse(true)
		detail:Hide()
		detail.widths.name = 236 - 28 - 22
		local ok, close = pcall(CreateFrame, "Button", nil, detail, "UIPanelCloseButton")
		if ok and close then
			close:SetPoint("TOPRIGHT", 2, 2)
			close:SetScript("OnClick", function()
				detail:Hide()
				UI.Refresh()
			end)
		end
		page:HookScript("OnHide", function() detail:Hide() end)
	end

	-- The page the guild key opens comes first in the list, as chat does in the game's own guild window
	table.insert(ns.Pages, 1, {
		key = "chat", group = "Guild", nav = "Chat", title = "Guild chat",
		build = Build, refresh = Refresh,
	})
end

-- Members --------------------------------------------------------------------
-- The list the game's guild window has, with the columns players look for there and each member's
-- professions, and a card for the member you click with everything the addon knows about them.

do
	local list, card, search, foot
	local toggles, picked = { online = false, cap = false }, nil
	local CARD_W = 226

	local function Refresh()
		local g, rows, on = ns.G(), {}, 0
		local find = search:GetText():lower()
		for name, m in pairs(ns.roster) do
			if m.online then on = on + 1 end
			local skills = Share.ProfessionText(name, true)
			if (not toggles.online or m.online) and (not toggles.cap or m.level >= ns.LEVEL_CAP)
				and (find == "" or name:lower():find(find, 1, true) or m.zone:lower():find(find, 1, true)
					or m.rank:lower():find(find, 1, true) or skills:lower():find(find, 1, true)) then
				rows[#rows + 1] = {
					name = name, player = name, level = m.level, zone = m.online and m.zone or (m.away and (UI.Away(m.away) .. " ago") or ""), rank = m.rank,
					skills = skills, online = m.online, rankIndex = m.rankIndex,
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
		search = UI.Edit(page, 180, 22, "Name, zone, rank, profession")
		search:SetPoint("TOPLEFT", PAD + 4, -9)
		search:HookScript("OnTextChanged", function() UI.Refresh() end)
		toggles.chips = {}
		for i, def in ipairs({ { "online", "Online only", 90 }, { "cap", "Level " .. ns.LEVEL_CAP, 70 } }) do
			local chip = UI.Button(page, def[2], def[3], 22, "chip")
			chip:SetPoint("TOPLEFT", PAD + 194 + (i - 1) * 96, -9)
			chip:SetScript("OnClick", function()
				toggles[def[1]] = not toggles[def[1]]
				UI.Refresh()
			end)
			toggles.chips[def[1]] = chip
		end
		foot = UI.Note(page, "")
		foot:SetPoint("TOPLEFT", PAD + 194 + 2 * 96 - 12, -14)

		local listW = W - CARD_W - PAD
		list = UI.Table(page, listW, H - 38, {
			{ key = "dot", title = "", w = 14 },
			{ key = "player", title = "Name" },
			{ key = "level", title = "Lvl", w = 22, align = "RIGHT", color = C.sec },
			{ key = "zone", title = "Zone", w = 92, color = C.sec },
			{ key = "rank", title = "Rank", w = 76, color = C.sec },
			{ key = "skills", title = "Professions", w = 148, font = "small" },
		}, 20, {
			empty = "Nobody matches. The guild list may still be loading.",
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
			end,
		})
		list:SetPoint("TOPLEFT", 0, -38)

		card = MemberCard(page, CARD_W, H - 16)
		card:SetPoint("TOPRIGHT", -PAD, -8)
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "members", group = "Guild", title = "Members",
		build = Build, refresh = Refresh,
	}
end

-- Professions ----------------------------------------------------------------

do
	local list, search, foot
	local chips, filter = {}, nil

	local function Refresh()
		local find, rows = search:GetText():lower(), {}
		for _, row in ipairs(Share.Skills()) do
			if (not filter or row.prof == filter) and (find == "" or row.name:lower():find(find, 1, true)) then
				local m = ns.roster[row.name]
				local profile = Share.Profile(row.name)
				rows[#rows + 1] = {
					name = row.name, player = row.name, prof = row.prof, skill = row.skill or "", rank = row.skill or -1, online = m and m.online or false,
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
		for name, chip in pairs(chips) do UI.Lit(chip, filter == name) end
		foot:SetText(#rows .. " shown")
	end

	local function Build(page)
		local x, y = PAD, -8
		for i, name in ipairs(Share.PROFESSIONS) do
			local width = math.floor(16 + #name * 5.6)
			if x + width > W - PAD then x, y = PAD, y - 26 end
			local chip = UI.Button(page, name, width, 22, "chip")
			chip:SetPoint("TOPLEFT", x, y)
			chip:SetScript("OnClick", function()
				filter = filter ~= name and name or nil
				UI.Refresh()
			end)
			chips[name] = chip
			x = x + width + 4
		end
		search = UI.Edit(page, 200, 22, "Search a member")
		search:SetPoint("TOPLEFT", PAD + 4, y - 28)
		search:HookScript("OnTextChanged", function() UI.Refresh() end)
		foot = UI.Note(page, "")
		foot:SetPoint("LEFT", search, "RIGHT", 12, 0)
		local top = -y + 28 + 26
		list = UI.Table(page, W, H - top, {
			{ key = "dot", title = "", w = 14 },
			{ key = "player", title = "Member", w = 220 },
			{ key = "prof", title = "Profession", w = 150 },
			{ key = "skill", title = "Skill", w = 50, align = "RIGHT", color = C.accent },
			{ key = "main", title = "" , color = C.muted },
		}, 20, {
			empty = "Nothing known yet. The guild list may still be loading.",
			build = function(row) row.dot = UI.Dot(row, 12) end,
			fill = function(row, d)
				row.dot:Set(d.online)
				row.cells.player:SetTextColor(ns.ClassColor(d.name))
			end,
			onClick = function(d, button)
				if button == "RightButton" then UI.Whisper(d.name) end
			end,
		})
		list:SetPoint("TOPLEFT", 0, -top)
	end

	ns.Pages[#ns.Pages + 1] = {
		key = "professions", group = "Workshop", title = "Professions",
		build = Build, refresh = Refresh,
	}
end
