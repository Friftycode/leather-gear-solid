local _, ns = ...

local UI, Logs, Store = ns.UI, ns.Logs, ns.Store
local C = UI.C
local W, H = UI.CONTENT_W - 1, UI.CONTENT_H - 1
local LIST_W, GAP, TOP = 214, 8, 34
local RIGHT_W = W - LIST_W - GAP
local BODY_TOP = 62
local BODY_H = H - TOP - BODY_TOP
-- Lists sit under a strip that holds their total, the taken switch or the way back
local STRIP = 30
local LIST_TOP, LIST_H = BODY_TOP + STRIP, BODY_H - STRIP

local READY, NOT_READY = "Interface\\RaidFrame\\ReadyCheck-Ready", "Interface\\RaidFrame\\ReadyCheck-NotReady"
-- The skull and the star of the raid target marks: trash, and the night as a whole
local SKULL, STAR = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8", "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1"
local GOOD, WIPE = "|cff4dd959", "|cffff9933"

-- Boss health left, to one decimal under ten
local function Pct(left)
	if not left then return nil end
	return left < 10 and ("%.1f%%"):format(left) or ("%d%%"):format(math.floor(left + 0.5))
end

-- " at 49%, phase 2" for a wipe whose boss health is known
local function WipeAt(f)
	local left = Logs.BossLeft(f)
	if not left then return "" end
	local phase = Logs.Phase(f.e, left)
	return " at " .. Pct(left) .. (phase and (", phase " .. phase) or "")
end

local VIEWS = {
	{ key = "summary", text = "Summary" }, { key = "why", text = "Why we wiped" }, { key = "damage", text = "Damage" }, { key = "healing", text = "Healing" },
	{ key = "taken", text = "Taken" }, { key = "deaths", text = "Deaths" }, { key = "dispels", text = "Dispels" },
	{ key = "interrupts", text = "Interrupts" },
}

local function Ui()
	ns.db.ui.logs = ns.db.ui.logs or {}
	return ns.db.ui.logs
end

local function Commas(n)
	local s = tostring(math.floor((tonumber(n) or 0) + 0.5))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end

local function Big(n)
	n = tonumber(n) or 0
	if n >= 1e6 then return ("%.2fM"):format(n / 1e6) end
	if n >= 1e4 then return ("%.1fk"):format(n / 1e3) end
	return Commas(n)
end

local function Clock(sec)
	sec = math.max(0, math.floor((tonumber(sec) or 0) + 0.5))
	if sec >= 3600 then return ("%d:%02d:%02d"):format(math.floor(sec / 3600), math.floor(sec % 3600 / 60), sec % 60) end
	return ("%d:%02d"):format(math.floor(sec / 60), sec % 60)
end

local function Hex(r, g, b)
	return ("|cff%02x%02x%02x"):format(math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
end

local function ClassText(name, class)
	local r, g, b = UI.ClassRGB(class)
	return Hex(r, g, b) .. name .. "|r"
end

-- The game's melee swing has its own id
local MELEE = { [1] = true, [6603] = true }
local spellCache = {}
local function Spell(id)
	id = tonumber(id) or 0
	if MELEE[id] then id = 6603 end
	if spellCache[id] then return spellCache[id][1], spellCache[id][2] end
	local name, icon
	if id > 0 and C_Spell and C_Spell.GetSpellInfo then
		local ok, info = pcall(C_Spell.GetSpellInfo, id)
		if ok and type(info) == "table" then name, icon = info.name, info.iconID end
	end
	if not name and id > 0 and GetSpellInfo then
		local ok, n, _, i = pcall(GetSpellInfo, id)
		if ok and type(n) == "string" then name, icon = n, i end
	end
	if MELEE[id] then name = "Melee" end
	if type(name) ~= "string" or name == "" then
		return id > 0 and ("Spell " .. id) or "Unknown", 134400
	end
	spellCache[id] = { name, icon or 134400 }
	return name, icon or 134400
end

-- What a hit was: its spell, or for the world (lava, a fall) the game's own word
local function Cause(hit)
	if hit.world then return hit.world, 134400 end
	return Spell(hit.spell)
end

-- Killing blows are counted by spell, and world deaths by the game's word for them
local function KeyOf(hit)
	return hit.world and ("w:" .. hit.world) or hit.spell
end
local function KeyName(key)
	if type(key) == "string" then return key:sub(3), 134400 end
	return Spell(key)
end

-- Four groups in one raid on one night: told apart by start time, and by whether you were there
-- Teams in a raid at once are told apart by start time and leader; the size says 10, 20 or 40-man
local function RaidTitle(r)
	local when = date("%d %b", r.a) == date("%d %b", ns.Now()) and date("%H:%M", r.a) or date("%d %b %H:%M", r.a)
	local size = r.man and (r.man .. "-man") or (r.size .. " players")
	local who = (r.names[ns.Me()] or r.by[ns.Me()]) and "with you" or r.lead
	return ("%s %s, %s%s"):format(r.z, when, size, who and (", " .. who) or "")
end

-- How many deaths make a wipe: about a fifth of the raid, so the chaos after it is left out
local function WipePoint(size)
	return math.max(2, math.floor((tonumber(size) or 10) / 5 + 0.5))
end

-- The death the wipe began at, in deaths by time, and the deaths that fell with it: those within two
-- seconds of it count too, so a burst is not split. Also the wipe point itself.
local function WipeCut(f, deaths, players)
	local base = WipePoint(f and f.s and f.s > 0 and f.s or players)
	local cut, from = base, deaths[base] and deaths[base].at
	while from and deaths[cut + 1] and deaths[cut + 1].at - from <= 2 do cut = cut + 1 end
	return cut, base
end

-- pick: the pull last shown, so the page stays on it when other logs arrive. player: a name.
local state = { raid = nil, fight = nil, player = nil, pick = nil }
local page, raidPick, raidChips, prevRaid, nextRaid, raidLabel, status, fileButton, reportButton
local fights, detail, title, titleNote, viewChips, empty
local meter, spells, deathList, summary, takenChips, strip, files
local current -- what the page shows: raid, item, sum

local function Current()
	local raids = Logs.Raids()
	local raid
	for _, r in ipairs(raids) do
		if r.id == state.raid then raid = r end
	end
	-- A raid's id moves when an earlier pull of it arrives: follow the pull that was shown
	if not raid and state.pick then
		for _, r in ipairs(raids) do
			for _, f in ipairs(r.fights) do
				if f.id == state.pick.id or Logs.SamePull(f, state.pick) then raid = r end
			end
			for _, f in ipairs(r.trash) do
				if f.id == state.pick.id then raid = r end
			end
		end
	end
	raid = raid or raids[1]
	state.raid = raid and raid.id or nil
	return raids, raid
end

local function Items(raid)
	local items, count, pulls = {}, {}, {}
	if not raid then return items end
	for _, f in ipairs(raid.fights) do count[f.e] = (count[f.e] or 0) + 1 end
	for _, f in ipairs(raid.fights) do
		pulls[f.e] = (pulls[f.e] or 0) + 1
		local left = Logs.BossLeft(f)
		items[#items + 1] = {
			key = f.id, label = f.n, labelSub = (count[f.e] > 1 and ("Pull " .. pulls[f.e] .. ", ") or "") .. Clock(f.l),
			result = f.k == 1 and "Kill" or (Pct(left) or "Wipe"), won = f.k == 1,
			icon = f.k == 1 and READY or NOT_READY, records = { f }, fight = f, pull = pulls[f.e],
		}
	end
	if raid.trash[1] then
		local l, n = 0, 0
		for _, f in ipairs(raid.trash) do
			l = l + (f.l or 0)
			n = n + (f.np or 0)
		end
		items[#items + 1] = { key = "trash", label = "Trash", labelSub = ("%d %s, %s"):format(n, n == 1 and "pull" or "pulls", Clock(l)), icon = SKULL, records = raid.trash, group = true }
	end
	if #items > 1 then
		local all = {}
		for _, f in ipairs(raid.fights) do all[#all + 1] = f end
		for _, f in ipairs(raid.trash) do all[#all + 1] = f end
		items[#items + 1] = { key = "all", label = "Whole raid", labelSub = Clock(raid.last - raid.a), icon = STAR, records = all, group = true }
	end
	return items
end

local function Length(records)
	local l = 0
	for _, f in ipairs(records) do l = l + (f.l or 0) end
	return math.max(l, 1)
end

-- One sum kept per list item, made again when its records change
local sums = {}
local function Sum(item)
	local key = item.key
	for _, f in ipairs(item.records) do key = key .. ":" .. f.id .. ":" .. tostring(f.t) end
	local have = sums[item.key]
	if not have or have.key ~= key then
		have = { key = key, sum = Logs.Sum(item.records) }
		sums[item.key] = have
	end
	return have.sum
end

-- One amount per player for a view, biggest first
local function Rows(sum, view, seconds)
	local list, total, top = {}, 0, 0
	for i, name in ipairs(sum.names) do
		local amount, extra
		if view == "damage" then
			amount = sum.v.d[i] or 0
		elseif view == "healing" then
			amount, extra = (sum.v.h[i] or 0) + (sum.v.b[i] or 0), sum.v.b[i] or 0
		elseif view == "dispels" then
			amount = sum.v.x[i] or 0
		elseif view == "interrupts" then
			amount = sum.v.i[i] or 0
		else
			amount, extra = sum.v.t[i] or 0, sum.v.v[i] or 0
		end
		if amount > 0 then
			list[#list + 1] = { index = i, who = name, class = sum.classes[i], amount = amount, extra = extra }
			total = total + amount
			top = math.max(top, amount)
		end
	end
	table.sort(list, function(a, b)
		if a.amount ~= b.amount then return a.amount > b.amount end
		return a.who < b.who
	end)
	local counts = view == "dispels" or view == "interrupts"
	for rank, d in ipairs(list) do
		d.rank = rank
		d.ratio = top > 0 and d.amount / top or 0
		d.amountText = counts and Commas(d.amount) or Big(d.amount)
		if view == "taken" then
			d.rate = d.extra and d.extra > 0 and Big(d.extra) or ""
		elseif not counts then
			d.rate = Commas(d.amount / seconds)
		else
			d.rate = ""
		end
		d.pct = total > 0 and ("%.1f%%"):format(d.amount / total * 100) or ""
		local r, g, b = UI.ClassRGB(d.class)
		d.rgb = { r, g, b }
	end
	return list, total
end

-- The page's chat report: the view's top five, or the wipe's first deaths
-- Why we wiped, further down, is reported too
local Reasons, KillNotes, Plain, OneShot

local function Report()
	if not current or not current.item then return end
	local channel = IsInRaid and IsInRaid() and "RAID" or (IsInGroup and IsInGroup() and "PARTY") or nil
	local lock = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
	if lock and lock() then return ns.Print("Chat is locked during a boss fight. Report after it.") end
	local item, sum, view = current.item, current.sum, Ui().view or "summary"
	if not sum.names[1] then return ns.Print("Nothing to report here.") end
	local head = item.fight and (item.label .. " (" .. (item.fight.k == 1 and "kill " or ("wipe" .. WipeAt(item.fight) .. ", ")) .. Clock(item.fight.l) .. ")") or item.label
	local parts, drill = {}, current.player
	if drill and (view == "damage" or view == "healing" or view == "taken") then
		local key = view == "damage" and "d" or view == "healing" and "h" or "v"
		local list = {}
		for _, sp in ipairs(sum.spells[key] and sum.spells[key][drill] or {}) do list[#list + 1] = { Spell(sp.id), sp.amount } end
		if view == "healing" and (sum.v.b[drill] or 0) > 0 then list[#list + 1] = { "Absorbs", sum.v.b[drill] } end
		table.sort(list, function(a, b) return a[2] > b[2] end)
		for i, sp in ipairs(list) do
			if i > 5 then break end
			parts[#parts + 1] = ("%s %s"):format(sp[1], Big(sp[2]))
		end
		head = ("%s, %s, %s"):format(sum.names[drill] or "?", ({ damage = "damage", healing = "healing", taken = "avoidable damage taken" })[view], head)
	elseif view == "taken" and Ui().taken == "abilities" then
		for i, t in ipairs(sum.taken) do
			if i > 5 then break end
			parts[#parts + 1] = ("%s %s"):format(Spell(t.id), Big(t.amount))
		end
		head = "Damage taken by ability, " .. head
	elseif view == "why" then
		local f = item.fight
		if not f then return ns.Print("Pick a boss pull to report why it ended.") end
		local list = f.k == 1 and KillNotes(current.raid, f, sum) or Reasons(current.raid, f, sum)
		for i = 1, math.min(3, #list) do parts[#parts + 1] = Plain(list[i].title) end
		head = (f.k == 1 and "How the kill went, " or "Why we wiped, ") .. head
	elseif view == "deaths" or view == "summary" then
		for i, d in ipairs(sum.deaths) do
			if i > 5 then break end
			local hit = d.hits[1]
			parts[#parts + 1] = ("%s %s (%s)"):format(item.fight and Clock(d.at) or date("%H:%M", d.clock), sum.names[d.player] or "?", hit and (Cause(hit) .. " " .. Commas(hit.amount)) or "?")
		end
		head = "Deaths, " .. head
		if not parts[1] then parts[1] = "nobody died" end
	else
		local list = Rows(sum, view == "taken" and "taken" or view, Length(item.records))
		for i, d in ipairs(list) do
			if i > 5 then break end
			parts[#parts + 1] = ("%d. %s %s"):format(i, d.who, d.amountText)
		end
		head = (({ damage = "Damage", healing = "Healing", taken = "Damage taken", dispels = "Dispels", interrupts = "Interrupts" })[view] or view) .. ", " .. head
	end
	if not parts[1] then return ns.Print("Nothing to report here.") end
	local lines, line = {}, head .. ":"
	for _, p in ipairs(parts) do
		if #line + #p + 2 > 250 then
			lines[#lines + 1] = line
			line = p
		else
			line = line .. ((line:sub(-1) == ":" or view == "why") and " " or ", ") .. p
		end
	end
	lines[#lines + 1] = line
	local say = C_ChatInfo and C_ChatInfo.SendChatMessage or SendChatMessage
	for _, text in ipairs(lines) do
		if channel and type(say) == "function" then pcall(say, text, channel) else ns.Print(text) end
	end
end

-- Summary: a plain account of the pull, and what to look at
-- Killing blows by spell; deaths whose last hits the game kept hidden are counted apart
local function SpellCounts(deaths, upto)
	local by, order, unknown = {}, {}, 0
	for i, d in ipairs(deaths) do
		if upto and i > upto then break end
		local hit = d.hits[1]
		if hit then
			local key = KeyOf(hit)
			if not by[key] then
				by[key] = 0
				order[#order + 1] = key
			end
			by[key] = by[key] + 1
		else
			unknown = unknown + 1
		end
	end
	table.sort(order, function(a, b)
		if by[a] ~= by[b] then return by[a] > by[b] end
		return tostring(a) < tostring(b)
	end)
	return order, by, unknown
end

local function Best(raid, f)
	local best
	for _, other in ipairs(raid.fights) do
		local left = other.e == f.e and other.k == 0 and Logs.BossLeft(other)
		if left and (not best or left < best) then best = left end
	end
	return best
end

-- The phase every wipe on this boss ended in, once there are a few: the wall to get past
local function Wall(raid, f)
	local phase, n = nil, 0
	for _, other in ipairs(raid.fights) do
		if other.e == f.e and other.k == 1 then return nil end
		if other.e == f.e and other.k == 0 and other.a <= f.a then
			local p = Logs.Phase(other.e, Logs.BossLeft(other))
			if not p or (phase and p ~= phase) then return nil end
			phase, n = p, n + 1
		end
	end
	return n >= 3 and phase or nil
end

local function Previous(raid, f)
	local prev
	for _, other in ipairs(raid.fights) do
		if other.e == f.e and other.a < f.a and (not prev or other.a > prev.a) then prev = other end
	end
	return prev
end

local function RaidDps(f)
	local o = Logs.Open(f)
	local total = 0
	for _, n in pairs(o.v.d) do total = total + n end
	return total / math.max(f.l or 1, 1)
end

local function Tank(name)
	local at = Store.Placed and Store.Placed()[name]
	return at and (at.role == "Tank" or at.role == "Off-tank")
end

local function WipeText(raid, f, sum)
	local cut = WipeCut(f, sum.deaths, #sum.names)
	local deaths = sum.deaths
	local lines = {}
	if not deaths[1] then
		lines[1] = "Nobody died."
	else
		local order, by, unknown = SpellCounts(deaths)
		local named = {}
		for i = 1, math.min(2, #order) do named[#named + 1] = ("%s (%d)"):format(KeyName(order[i]), by[order[i]]) end
		if named[1] then lines[#lines + 1] = "Most deaths: " .. table.concat(named, " and ") .. "." end
		if deaths[cut] then lines[#lines + 1] = ("The wipe began at %s."):format(Clock(deaths[cut].at)) end
		if unknown > 0 then lines[#lines + 1] = unknown == 1 and "One death has no recap." or (unknown .. " have no recap.") end
	end
	-- One hint, from plain rules
	local hint
	local left, wall = Logs.BossLeft(f), Wall(raid, f)
	if left and left <= 10 then
		hint = ("Close: the boss had %s left. A little more damage would do it."):format(Pct(left))
	elseif wall then
		hint = ("Every pull on this boss so far ended in phase %d: that phase is the one to work on."):format(wall)
	elseif deaths[1] and Tank(sum.names[deaths[1].player]) then
		hint = "A tank died first. Look at their last hits under Deaths."
	elseif deaths[1] and select(3, SpellCounts(deaths, cut)) * 2 >= math.min(cut, #deaths) then
		hint = "Most of the first deaths have no recap. Look at each one under Deaths."
	elseif deaths[1] then
		local order, by = SpellCounts(deaths, cut)
		local early, avoid = math.min(cut, #deaths), 0
		for i = 1, early do
			local hit = deaths[i].hits[1]
			if hit and (hit.avoid or hit.deadly) then avoid = avoid + 1 end
		end
		if avoid > 0 and avoid * 2 >= early then
			hint = ("Mechanics: %d of the first %d deaths were to damage the game marks avoidable."):format(avoid, early)
		elseif order[1] and by[order[1]] * 2 >= early and early > 1 then
			hint = ("Mechanics: %d of the first %d deaths were to %s."):format(by[order[1]], early, KeyName(order[1]))
		end
	end
	return table.concat(lines, " "), hint
end

local function Tile(parent, x, y, w)
	local t = CreateFrame("Frame", nil, parent)
	t:SetSize(w, 46)
	t:SetPoint("TOPLEFT", x, -y)
	t.label = UI.Text(t, "small", C.muted)
	t.label:SetPoint("TOPLEFT", 0, -4)
	t.value = UI.Text(t, "title", C.text)
	t.value:SetPoint("TOPLEFT", 0, -20)
	t.note = UI.Text(t, "small", C.muted)
	t.note:SetPoint("LEFT", t.value, "RIGHT", 10, -1)
	t.note:SetWidth(w - 70)
	t.note:SetWordWrap(false)
	return t
end

local function Box(parent, x, y, w, h, heading, rows)
	local b = CreateFrame("Frame", nil, parent)
	b:SetSize(w, h)
	b:SetPoint("TOPLEFT", x, -y)
	b.head = UI.Text(b, "bold", C.accent)
	b.head:SetPoint("TOPLEFT", 0, 0)
	b.head:SetText(heading)
	b.rows = {}
	for i = 1, rows do
		local r = CreateFrame("Button", nil, b)
		r:SetSize(w, 26)
		r:SetPoint("TOPLEFT", 0, -20 - (i - 1) * 28)
		r.line = r:CreateTexture(nil, "BACKGROUND")
		r.line:SetColorTexture(C.line[1], C.line[2], C.line[3], 0.45)
		r.line:SetHeight(1)
		r.line:SetPoint("BOTTOMLEFT", 0, -1)
		r.line:SetPoint("BOTTOMRIGHT", 0, -1)
		r.bar = r:CreateTexture(nil, "ARTWORK")
		r.bar:SetHeight(3)
		r.bar:SetPoint("BOTTOMLEFT", 0, 1)
		r.bar:SetWidth(1)
		r.icon = r:CreateTexture(nil, "ARTWORK")
		r.icon:SetSize(16, 16)
		r.icon:SetPoint("LEFT", 0, 0)
		r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		r.left = UI.Text(r, "body", C.text)
		r.left:SetPoint("LEFT", 24, 0)
		r.left:SetWidth(w - 120)
		r.left:SetWordWrap(false)
		r.left:SetJustifyH("LEFT")
		r.right = UI.Text(r, "body", C.sec)
		r.right:SetPoint("RIGHT", 0, 0)
		r.right:SetWidth(92)
		r.right:SetWordWrap(false)
		r.right:SetJustifyH("RIGHT")
		r:SetScript("OnEnter", function(self)
			if not self.spell then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			if not pcall(GameTooltip.SetHyperlink, GameTooltip, "spell:" .. self.spell) then GameTooltip:SetText(Spell(self.spell)) end
			GameTooltip:Show()
		end)
		r:SetScript("OnLeave", GameTooltip_Hide)
		b.rows[i] = r
	end
	function b:Set(i, icon, left, right, spell, ratio, rgb)
		local r = self.rows[i]
		if not r then return end
		r.icon:SetTexture(icon)
		r.icon:SetShown(icon ~= nil)
		r.left:ClearAllPoints()
		r.left:SetPoint("LEFT", icon and 24 or 0, 0)
		-- No number on the right: the name may use the whole row
		r.left:SetWidth(w - (icon and 24 or 0) - ((right and right ~= "") and 100 or 4))
		r.left:SetText(left or "")
		r.right:SetText(right or "")
		r.spell = spell
		if ratio and ratio > 0 then
			local c = rgb or C.bad
			r.bar:SetColorTexture(c[1], c[2], c[3], 0.6)
			r.bar:SetWidth(math.max(1, w * math.min(ratio, 1)))
			r.bar:Show()
		else
			r.bar:Hide()
		end
		r:Show()
	end
	function b:Clear()
		for _, r in ipairs(self.rows) do r:Hide() end
	end
	return b
end

local function BuildSummary(parent)
	local s = CreateFrame("Frame", nil, parent)
	s:SetPoint("TOPLEFT", 0, -BODY_TOP)
	s:SetSize(RIGHT_W, BODY_H)
	s.text = UI.Text(s, "body", C.sec)
	s.text:SetPoint("TOPLEFT", 0, 0)
	s.text:SetWidth(RIGHT_W)
	s.text:SetJustifyH("LEFT")
	s.text:SetJustifyV("TOP")
	if s.text.SetSpacing then s.text:SetSpacing(3) end
	local tileW = math.floor((RIGHT_W - 24) / 3)
	s.tiles = { Tile(s, 0, 28, tileW), Tile(s, tileW + 12, 28, tileW), Tile(s, (tileW + 12) * 2, 28, tileW) }
	local half = math.floor((RIGHT_W - 28) / 2)
	s.left = Box(s, 0, 90, half, 132, "", 4)
	s.right = Box(s, half + 28, 90, half, 132, "", 4)
	s.bottom = Box(s, 0, 236, RIGHT_W, 104, "", 3)
	s.hint = UI.Text(s, "body", C.amber)
	s.hint:SetPoint("TOPLEFT", 0, -350)
	s.hint:SetWidth(RIGHT_W)
	s.hint:SetJustifyH("LEFT")
	s.hint:SetWordWrap(false)
	return s
end

local function FillSummary(raid, item, sum)
	local s = summary
	s.left:Clear()
	s.right:Clear()
	s.bottom:Clear()
	local f = item.fight
	local seconds = Length(item.records)
	local damage, healing = 0, 0
	for i = 1, #sum.names do
		damage = damage + (sum.v.d[i] or 0)
		healing = healing + (sum.v.h[i] or 0) + (sum.v.b[i] or 0)
	end
	local deaths = #sum.deaths
	if not sum.names[1] then
		s.text:SetText(f and "The game kept this pull's numbers hidden, so only its result and length are known." or "Nothing recorded yet.")
		for _, t in ipairs(s.tiles) do t:Hide() end
		s.left:Hide()
		s.right:Hide()
		s.bottom:Hide()
		s.hint:SetText("")
		return
	end
	for _, t in ipairs(s.tiles) do t:Show() end
	s.left:Show()
	s.right:Show()
	s.bottom:Show()
	local wipe = f and f.k == 0
	local hint
	if wipe then
		local text
		text, hint = WipeText(raid, f, sum)
		s.text:SetText(text)
		local best, left = Best(raid, f), Logs.BossLeft(f)
		local phase = Logs.Phase(f.e, left)
		local t = s.tiles[1]
		t.label:SetText("Boss health left")
		t.value:SetText(Pct(left) or "?")
		t.value:SetTextColor(C.amber[1], C.amber[2], C.amber[3])
		local note = {}
		if phase then note[#note + 1] = "phase " .. phase end
		if left and best then note[#note + 1] = best >= left - 0.05 and "best pull" or ("best " .. Pct(best)) end
		t.note:SetText(table.concat(note, ", "))
	else
		s.text:SetText(f and ("Killed in %s with %s."):format(Clock(f.l), deaths == 1 and "1 death" or (deaths == 0 and "no deaths" or (deaths .. " deaths")))
			or ("%s of fighting, %d %s."):format(Clock(seconds), deaths, deaths == 1 and "death" or "deaths"))
		local t = s.tiles[1]
		t.label:SetText(f and "Kill time" or "Fight time")
		t.value:SetText(Clock(f and f.l or seconds))
		t.value:SetTextColor(C.good[1], C.good[2], C.good[3])
		t.note:SetText("")
	end
	local t2 = s.tiles[2]
	t2.label:SetText("Deaths")
	t2.value:SetText(tostring(deaths))
	t2.value:SetTextColor(deaths > 0 and C.bad[1] or C.text[1], deaths > 0 and C.bad[2] or C.text[2], deaths > 0 and C.bad[3] or C.text[3])
	t2.note:SetText(("of %d"):format(#sum.names))
	local t3 = s.tiles[3]
	t3.label:SetText("Raid DPS")
	t3.value:SetText(Commas(damage / seconds))
	t3.value:SetTextColor(C.text[1], C.text[2], C.text[3])
	local prev = f and Previous(raid, f)
	if prev and RaidDps(prev) > 0 then
		local change = (RaidDps(f) / RaidDps(prev) - 1) * 100
		t3.note:SetText(("%s%d%% on the last pull"):format(change >= 0 and "+" or "", math.floor(change + (change >= 0 and 0.5 or -0.5))))
	else
		t3.note:SetText(("HPS %s"):format(Commas(healing / seconds)))
	end

	if wipe then
		s.left.head:SetText("What killed us")
		local order, by, unknown = SpellCounts(sum.deaths)
		local rows = math.min(unknown > 0 and 3 or 4, #order)
		for i = 1, rows do
			local name, icon = KeyName(order[i])
			s.left:Set(i, icon, name, by[order[i]] == 1 and "1 death" or (by[order[i]] .. " deaths"), type(order[i]) == "number" and order[i] or nil)
		end
		if unknown > 0 then s.left:Set(rows + 1, nil, "|cff948a78No recap|r", unknown == 1 and "1 death" or (unknown .. " deaths")) end
		s.right.head:SetText("First deaths")
		for i = 1, math.min(4, #sum.deaths) do
			local d = sum.deaths[i]
			s.right:Set(i, nil, "|cff948a78" .. Clock(d.at) .. "|r   " .. ClassText(sum.names[d.player] or "?", sum.classes[d.player]), "")
		end
		s.bottom.head:SetText("Avoidable damage taken")
		local list = {}
		for i, name in ipairs(sum.names) do
			if (sum.v.v[i] or 0) > 0 then list[#list + 1] = { i = i, name = name, amount = sum.v.v[i] } end
		end
		table.sort(list, function(a, b) return a.amount > b.amount end)
		for i = 1, math.min(3, #list) do
			local e = list[i]
			local top = sum.spells.v[e.i] and sum.spells.v[e.i][1]
			local r, g, b = UI.ClassRGB(sum.classes[e.i])
			s.bottom:Set(i, nil, ClassText(e.name, sum.classes[e.i]) .. (top and ("   |cff948a78" .. Spell(top.id) .. "|r") or ""), Big(e.amount), top and top.id, e.amount / list[1].amount, { r, g, b })
		end
		if not list[1] then
			s.bottom.head:SetText("Most damage taken from")
			local top = sum.taken[1] and sum.taken[1].amount or 0
			for i = 1, math.min(3, #sum.taken) do
				local t = sum.taken[i]
				local name, icon = Spell(t.id)
				s.bottom:Set(i, icon, name, Big(t.amount), t.id, top > 0 and t.amount / top or 0, C.bad)
			end
			if not sum.taken[1] then s.bottom:Set(1, nil, "|cff948a78Not recorded for this pull.|r", "") end
		end
	else
		s.left.head:SetText("Top damage")
		local list = Rows(sum, "damage", seconds)
		for i = 1, math.min(4, #list) do
			local d = list[i]
			s.left:Set(i, nil, ClassText(d.who, d.class), d.amountText, nil, d.ratio, d.rgb)
		end
		s.right.head:SetText("Top healing")
		list = Rows(sum, "healing", seconds)
		for i = 1, math.min(4, #list) do
			local d = list[i]
			s.right:Set(i, nil, ClassText(d.who, d.class), d.amountText, nil, d.ratio, d.rgb)
		end
		s.bottom.head:SetText("Most damage taken from")
		local top = sum.taken[1] and sum.taken[1].amount or 0
		for i = 1, math.min(3, #sum.taken) do
			local t = sum.taken[i]
			local name, icon = Spell(t.id)
			s.bottom:Set(i, icon, name .. (t.avoid and "  |cffff9933avoidable|r" or ""), Big(t.amount), t.id, top > 0 and t.amount / top or 0, C.bad)
		end
		if not sum.taken[1] then s.bottom:Set(1, nil, "|cff948a78Not recorded for this part of the raid.|r", "") end
	end
	s.hint:SetText(hint or "")
end

-- The files panel stands alone: the lists behind it are hidden while it is open
local function ShowFiles(on)
	files:SetShown(on)
	UI.Refresh()
end

local function BuildFiles(parent)
	local f = CreateFrame("Frame", nil, parent)
	f:SetAllPoints()
	f:EnableMouse(true)
	if f.SetFrameLevel and parent.GetFrameLevel then f:SetFrameLevel((parent:GetFrameLevel() or 1) + 30) end
	UI.Fill(f, { 0, 0, 0, 0.6 })
	local box = CreateFrame("Frame", nil, f)
	box:SetSize(560, 360)
	box:SetPoint("CENTER", 0, 10)
	UI.Box(box, { C.bg[1], C.bg[2], C.bg[3], 0.98 }, C.line)
	local head = UI.Text(box, "title", C.accent)
	head:SetPoint("TOPLEFT", 16, -14)
	head:SetText("Combat log files")
	local close = UI.Close and UI.Close(box, function() ShowFiles(false) end)
	if close then close:SetPoint("TOPRIGHT", -6, -6) end
	local text = UI.Text(box, "body", C.sec)
	text:SetPoint("TOPLEFT", 16, -42)
	text:SetWidth(528)
	text:SetJustifyH("LEFT")
	text:SetText("The game saves the combat log in this folder, in a file named by the date and time it started. The addon turns it on when you enter a guild raid and off a while after you leave, so look for the time below.")
	local path = UI.Text(box, "body", C.text)
	path:SetPoint("TOPLEFT", 16, -92)
	path:SetText(Logs.FOLDER)
	local copyPath = UI.Button(box, "Copy", 70, 22)
	copyPath:SetPoint("TOPRIGHT", -16, -88)
	copyPath:SetScript("OnClick", function() UI.Copy("The combat log folder", Logs.FOLDER, "Press Ctrl+C to copy.") end)
	f.list = UI.Table(box, 528, 130, {
		{ key = "raid", title = "Raid", w = 120 },
		{ key = "at", title = "Started", w = 120, color = C.sec },
		{ key = "file", title = "File", color = C.accent },
	}, 22, { own = true, empty = "No files yet. The first starts when you enter a guild raid." })
	f.list:SetPoint("TOPLEFT", 16, -116)
	local upload = UI.Text(box, "body", C.sec)
	upload:SetPoint("TOPLEFT", 16, -254)
	upload:SetWidth(430)
	upload:SetJustifyH("LEFT")
	upload:SetText("To upload, open the Warcraft Logs uploader, choose this folder and pick the raid's file.")
	local copyLink = UI.Button(box, "Copy link", 90, 22)
	copyLink:SetPoint("TOPRIGHT", -16, -252)
	copyLink:SetScript("OnClick", function() UI.Copy("Warcraft Logs for Forever", Logs.UPLOAD) end)
	local okBox, check = pcall(CreateFrame, "CheckButton", nil, box, "UICheckButtonTemplate")
	if not okBox or not check then check = CreateFrame("CheckButton", nil, box) end
	check:SetSize(24, 24)
	check:SetPoint("TOPLEFT", 12, -290)
	check:SetScript("OnClick", function() Logs.SetFileOn(not Logs.FileOn()) end)
	f.check = check
	local label = UI.Text(box, "body", C.text)
	label:SetPoint("LEFT", check, "RIGHT", 2, 0)
	label:SetText("Turn the combat log on in guild raids")
	local note = UI.Text(box, "small", C.muted)
	note:SetPoint("TOPLEFT", 16, -322)
	note:SetWidth(528)
	note:SetJustifyH("LEFT")
	note:SetText("A raid's file can be a few hundred MB. Delete old ones after you upload them.")
	f:Hide()
	return f
end

-- A soft bar in the class's colour, and a solid edge at its start
local function MeterRow(row)
	row.bar = row:CreateTexture(nil, "BACKGROUND")
	row.bar:SetPoint("TOPLEFT", 2, -1)
	row.bar:SetPoint("BOTTOMLEFT", 2, 1)
	row.bar:SetWidth(1)
	row.edge = row:CreateTexture(nil, "BORDER")
	row.edge:SetPoint("TOPLEFT", 2, -1)
	row.edge:SetPoint("BOTTOMLEFT", 2, 1)
	row.edge:SetWidth(2)
end

local function BuildMeter(parent)
	local t = UI.Table(parent, RIGHT_W, LIST_H, {
		{ key = "rank", title = "", w = 20, align = "RIGHT", color = C.muted },
		{ key = "who", title = "Player" },
		{ key = "amountText", title = "Amount", w = 64, align = "RIGHT" },
		{ key = "rate", title = "Per second", w = 70, align = "RIGHT", color = C.sec },
		{ key = "pct", title = "%", w = 46, align = "RIGHT", color = C.muted },
	}, 22, {
		own = true,
		empty = "Nobody did any of this here.",
		build = MeterRow,
		fill = function(row, d)
			row.bar:SetColorTexture(d.rgb[1], d.rgb[2], d.rgb[3], 0.2)
			row.edge:SetColorTexture(d.rgb[1], d.rgb[2], d.rgb[3], 0.9)
			row.bar:SetWidth(math.max(1, (RIGHT_W - 16) * d.ratio))
			row.cells.who:SetTextColor(d.rgb[1], d.rgb[2], d.rgb[3])
		end,
		onClick = function(d)
			local view = Ui().view
			if view == "damage" or view == "healing" or view == "taken" then
				state.player = d.who
				UI.Refresh()
			end
		end,
	})
	t:SetPoint("TOPLEFT", 0, -LIST_TOP)
	return t
end

local function BuildSpells(parent)
	local t = UI.Table(parent, RIGHT_W, LIST_H, {
		{ key = "icon", w = 18, icon = true },
		{ key = "spell", title = "Ability" },
		{ key = "amountText", title = "Amount", w = 70, align = "RIGHT" },
		{ key = "pct", title = "%", w = 50, align = "RIGHT", color = C.muted },
	}, 22, { own = true, empty = "No details for this." })
	t:SetPoint("TOPLEFT", 0, -LIST_TOP)
	return t
end

local function RecapTip(row)
	local d = row.data
	if not d or not d.death then return end
	local death, names, classes = d.death, current.sum.names, current.sum.classes
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	local r, g, b = UI.ClassRGB(classes[death.player])
	GameTooltip:SetText(names[death.player] or "?", r, g, b)
	GameTooltip:AddLine(("Died at %s"):format(d.at), C.muted[1], C.muted[2], C.muted[3])
	if not death.hits[1] then
		GameTooltip:AddLine("The game kept the last hits hidden.", C.sec[1], C.sec[2], C.sec[3], true)
	else
		for i = #death.hits, 1, -1 do
			local h = death.hits[i]
			local c = i == 1 and C.bad or ((h.avoid or h.deadly) and C.amber or C.text)
			GameTooltip:AddDoubleLine(("-%.1fs  %s"):format(h.dt, Cause(h)), Commas(h.amount) .. (h.hp and ("  " .. h.hp .. "%") or ""), c[1], c[2], c[3], C.sec[1], C.sec[2], C.sec[3])
		end
		local kill = death.hits[1]
		local from = kill.src ~= "" and (" from " .. kill.src) or ""
		local full
		for _, h in ipairs(death.hits) do
			if h.hp and h.hp >= 80 then full = full or h end
		end
		if kill.hp and kill.hp >= 80 then
			if OneShot(kill) then GameTooltip:AddLine(("One-shot from %d%% health."):format(kill.hp), C.amber[1], C.amber[2], C.amber[3]) end
		elseif full and full.dt <= 10 then
			GameTooltip:AddLine(("From %d%% health to dead in %.1f seconds."):format(full.hp, full.dt), C.sec[1], C.sec[2], C.sec[3])
		end
		GameTooltip:AddLine(("Killing blow: %s%s%s."):format(Cause(kill), kill.world and "" or from, kill.over > 0 and (", " .. Commas(kill.over) .. " overkill") or ""), C.sec[1], C.sec[2], C.sec[3], true)
		if kill.avoid then GameTooltip:AddLine("The game marks it avoidable.", C.amber[1], C.amber[2], C.amber[3]) end
	end
	GameTooltip:Show()
end

local function BuildDeaths(parent)
	local t = UI.Table(parent, RIGHT_W, LIST_H, {
		{ key = "at", title = "Time", w = 46, color = C.muted },
		{ key = "who", title = "Player", w = 150 },
		{ key = "icon", w = 18, icon = true },
		{ key = "spell", title = "Killed by" },
		{ key = "hit", title = "Hit", w = 64, align = "RIGHT" },
	}, 24, {
		own = true,
		empty = "Nobody died.",
		build = function(row) row:HookScript("OnEnter", RecapTip) end,
		fill = function(row, d)
			row:SetAlpha(d.late and 0.45 or 1)
			local r, g, b = UI.ClassRGB(d.class)
			row.cells.who:SetTextColor(r, g, b)
		end,
	})
	t:SetPoint("TOPLEFT", 0, -LIST_TOP)
	return t
end

-- Why we wiped: the pull's deaths along its length, what stands out, and every pull on the boss
local MARKS, MARK_ROWS, AXIS = 60, 4, 66
-- A mark and the room it takes: drawn 5 by 10, a slot 6 wide and 12 high
local MARK_W, MARK_H, SLOT, ROW_H = 5, 10, 6, 12
local ROLE_ART = "Interface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES"
local ICONS = {
	tank = { ROLE_ART, 0, 19 / 64, 22 / 64, 41 / 64 }, healer = { ROLE_ART, 20 / 64, 39 / 64, 1 / 64, 20 / 64 },
	fast = { "Interface\\Icons\\Ability_Warrior_DefensiveStance" }, slow = { "Interface\\Icons\\Spell_Holy_FlashHeal" },
	clock = { "Interface\\Icons\\INV_Misc_PocketWatch_01" }, close = { "Interface\\Icons\\Ability_Rogue_Eviscerate" },
	again = { SKULL, 0, 1, 0, 1 }, avoid = { "Interface\\Icons\\Spell_Fire_SelfDestruct" },
	kill = { READY, 0, 1, 0, 1 }, none = { "Interface\\Icons\\INV_Misc_QuestionMark" },
}
local why
-- Attacks that hit only where a tank should stand: Flame Breath and Cleave in front, Tail Sweep behind
local WRONG_SIDE = { [1084] = { spells = { [18435] = true, [19983] = true, [15847] = true }, where = "at her front or tail", word = "sides" } }

-- A class's round icon, for a line about one player
local function ClassIcon(class)
	local coords = class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class]
	if not coords then return ICONS.again end
	return { "Interface\\TargetingFrame\\UI-Classes-Circles", coords[1], coords[2], coords[3], coords[4] }
end

local function Role(name)
	local at = name and Store.Placed and Store.Placed()[name]
	local role = at and at.role
	if role == "Off-tank" then return "Tank" end
	return role
end

function Plain(text)
	return (tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- The raid guide's word on a cause: the ability's own line, else a role tip that names it
local GUIDE_FIELDS = { { "ab" }, { "tk", "tanks" }, { "hl", "healers" }, { "dp", "DPS" } }
local function Escape(text)
	return (text:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%1"))
end
local function GuideLine(boss, word)
	if not ns.Guide or not boss or type(word) ~= "string" or #word < 4 then return nil end
	local low = word:lower()
	local forms = {}
	for _, form in ipairs({ low, low .. "s", low .. "es" }) do forms[#forms + 1] = "%f[%w]" .. Escape(form) .. "%f[%W]" end
	local function Names(sentence)
		local text = sentence:lower()
		for _, form in ipairs(forms) do
			if text:find(form) then return true end
		end
		return false
	end
	for _, raid in ipairs(ns.Guide.Raids()) do
		for _, b in ipairs(raid.b or {}) do
			if b.n == boss then
				for _, field in ipairs(GUIDE_FIELDS) do
					local text = b[field[1]]
					if type(text) == "string" then
						for sentence in (text .. " "):gmatch("(.-[%.!?])%s+") do
							sentence = sentence:match("^%s*(.-)$")
							if Names(sentence) then
								local head, tail = sentence:match("^([^:]+):%s*(.+)$")
								if not field[2] and head and #head <= 40 then return ("Raid guide on %s: %s"):format(head, tail) end
								return field[2] and ("Raid guide for %s: %s"):format(field[2], sentence) or ("Raid guide: " .. sentence)
							end
						end
					end
				end
				return nil
			end
		end
	end
end

-- A hit in words, with a swing's attacker; and the word the guide knows it by. A swing goes by its
-- attacker ("whelp"), and the boss's own swings by nothing: "melee" would find the wrong tip.
local function HitText(hit)
	if MELEE[hit.spell] and hit.src and hit.src ~= "" then return "melee from " .. hit.src end
	return (Cause(hit))
end
local function GuideWord(hit, boss)
	if not hit or hit.world then return nil end
	if MELEE[hit.spell] then
		if not hit.src or hit.src == "" or hit.src == boss then return nil end
		return hit.src:match("(%a+)$")
	end
	return (Cause(hit))
end

-- A killing blow from over 80% health, when the health it took is a whole character's. A reading
-- that would make someone a few hundred health strong is the game's mistake, not a one-shot.
function OneShot(hit)
	if not hit or not hit.hp or hit.hp < 80 then return false end
	return (hit.amount - (hit.over or 0)) / (hit.hp / 100) >= 1500
end

-- How a death came about, from its last hits (the killing blow first): "fast" from over 80% health
-- to dead in 4 seconds, "slow" under half health for 4 seconds or more first. A recap can hold hits
-- from minutes before, out of an earlier fight: those are left out.
local function Speed(hits)
	local kill = hits[1]
	if kill and kill.hp and kill.hp >= 80 and not OneShot(kill) then return nil end
	for _, h in ipairs(hits) do
		if h.hp and h.hp >= 80 and h.dt <= 4 then return "fast" end
	end
	local span
	for _, h in ipairs(hits) do
		if not h.hp or h.hp >= 50 or h.dt > 15 then break end
		span = h.dt
	end
	return span and span >= 4 and "slow" or nil
end

-- A pull's deaths by time, and how many of them come before the wipe began
local function Ordered(f, o)
	local list = {}
	for _, d in ipairs(o.deaths) do list[#list + 1] = d end
	table.sort(list, function(a, b) return a.at < b.at end)
	return list, WipeCut(f, list, #o.names)
end

-- A tank: placed as one, or the boss's own swings are in their last hits
local function Tanking(f, sum, death)
	if Role(sum.names[death.player]) == "Tank" then return true end
	for _, h in ipairs(death.hits) do
		if MELEE[h.spell] and h.src == f.n and h.dt <= 15 then return true end
	end
	return false
end

-- What stands out in a wipe, the most telling first: { score, icon, title, detail, spell }
function Reasons(raid, f, sum)
	local out = {}
	local function Add(score, icon, title, detail, spell)
		local r = { score = score, icon = icon, title = title, detail = detail or "", spell = spell }
		out[#out + 1] = r
		return r
	end
	local deaths, cut, base = Ordered(f, sum)
	local early = math.min(cut, #deaths)
	local began = deaths[base] and deaths[base].at
	local left = Logs.BossLeft(f)
	if left and left <= 10 then
		Add(90, ICONS.close, ("Close: the boss had %s left."):format(Pct(left)), "A little more damage, or one death fewer, and it dies.")
	end
	if not deaths[1] then
		Add(20, ICONS.none, "Nobody died.", "The pull was stopped, or the boss reset.")
	end
	-- A tank down before the wipe began
	for i = 1, early do
		local p = deaths[i].player
		if Role(sum.names[p]) == "Tank" then
			local before = began and deaths[i].at < began - 1
			local when = not began and "" or before and ", before the wipe began" or ", as the wipe began"
			Add(before and 95 or 70, ICONS.tank, ("The tank %s died at %s%s."):format(ClassText(sum.names[p], sum.classes[p]), Clock(deaths[i].at), when),
				"With a tank down the boss turns on the next in line. Point at their mark above for the hits.")
			break
		end
	end
	-- What killed the first ones
	local order, by = SpellCounts(deaths, cut)
	local top = order[1]
	if top and by[top] >= 2 then
		local name, icon = KeyName(top)
		local word = type(top) == "number" and name or nil
		local melee = type(top) == "number" and MELEE[top]
		local base = ("%s killed %d of the first %d"):format(name, by[top], early)
		if melee then
			-- Swings: by attacker, the boss's own apart from its adds'
			local count, from, most = {}, nil, 0
			for i = 1, early do
				local hit = deaths[i].hits[1]
				if hit and KeyOf(hit) == top and hit.src and hit.src ~= "" then
					count[hit.src] = (count[hit.src] or 0) + 1
					if count[hit.src] > most then from, most = hit.src, count[hit.src] end
				end
			end
			word = from and from ~= f.n and from:match("(%a+)$") or nil
			if from and most == by[top] then
				base = ("Melee from %s killed %d of the first %d"):format(from, by[top], early)
			elseif from then
				base = ("Melee killed %d of the first %d, %d of them from %s"):format(by[top], early, most, from)
			end
		end
		local detail = GuideLine(f.n, word)
		if not detail and type(top) == "number" and not melee then
			for _, t in ipairs(sum.taken) do
				if t.id == top then detail = ("It did %s damage to the raid in this pull."):format(Big(t.amount)) end
			end
		end
		local second = order[2]
		local also = second and by[second] >= 2 and not base:find(" of them ", 1, true) and (", " .. KeyName(second) .. " " .. by[second]) or ""
		local r = Add(60 + 35 * by[top] / math.max(early, 1), icon, base .. also .. ".", detail, type(top) == "number" and top or nil)
		r.kind, r.key, r.count = "killer", top, by[top]
		if not base:find(" of them ", 1, true) then r.base = base end
	end
	-- Many at once: one moment that took a big part of the raid
	local burst, at, from = 0, nil, nil
	for i = 1, #deaths do
		if i > cut then break end
		local n, last = 0, i
		for j = i, math.min(cut, #deaths) do
			if deaths[j].at - deaths[i].at > 3 then break end
			n, last = n + 1, j
		end
		if n > burst then burst, at, from = n, deaths[i].at, { i, last } end
	end
	if burst >= math.max(3, math.ceil((f.s and f.s > 0 and f.s or #sum.names) * 0.15)) then
		local counted, most, key = {}, 0, nil
		for i = from[1], from[2] do
			local hit = deaths[i].hits[1]
			if hit then
				local k = KeyOf(hit)
				counted[k] = (counted[k] or 0) + 1
				if counted[k] > most then most, key = counted[k], k end
			end
		end
		local name, icon = KeyName(key or 0)
		local word = type(key) == "number" and name or nil
		if type(key) == "number" and MELEE[key] then
			local who
			for i = from[1], from[2] do
				local hit = deaths[i].hits[1]
				if hit and KeyOf(hit) == key then
					if who == nil then who = hit.src or "" elseif who ~= hit.src then who = false end
				end
			end
			word = who and who ~= "" and who ~= f.n and who:match("(%a+)$") or nil
			if who and who ~= "" then name = "Melee from " .. who end
		end
		local span = deaths[from[2]].at - deaths[from[1]].at
		local within = span <= 1 and "1 second" or (math.ceil(span) .. " seconds")
		local title
		if key and most == burst then
			title = ("%s killed %d within %s at %s."):format(name, burst, within, Clock(at))
		else
			local keys = {}
			for k in pairs(counted) do keys[#keys + 1] = k end
			table.sort(keys, function(a, b)
				if counted[a] ~= counted[b] then return counted[a] > counted[b] end
				return tostring(a) < tostring(b)
			end)
			local parts = {}
			for i = 1, math.min(3, #keys) do parts[#parts + 1] = KeyName(keys[i]) .. " " .. counted[keys[i]] end
			title = ("%d died within %s at %s%s."):format(burst, within, Clock(at), parts[1] and (": " .. table.concat(parts, ", ")) or "")
		end
		local r = Add(85, key and icon or ICONS.again, title, GuideLine(f.n, word) or "One moment took a big part of the raid. Point at the marks above.", type(key) == "number" and key or nil)
		r.kind, r.key, r.count, r.when = "burst", key, key and counted[key] or 0, ("within %s at %s"):format(within, Clock(at))
	end
	-- Big hits, or slow deaths with time to save them
	local fast, slow, known, single = 0, 0, 0, 0
	for i = 1, early do
		local hits = deaths[i].hits
		if hits[1] and hits[1].hp then
			known = known + 1
			local kind = Speed(hits)
			if kind == "fast" then
				fast = fast + 1
				if OneShot(hits[1]) then single = single + 1 end
			elseif kind == "slow" then
				slow = slow + 1
			end
		end
	end
	if known >= 2 and fast * 2 > known then
		Add(55 + 20 * fast / math.max(early, 1), ICONS.fast, single * 2 > known and ("%d of the first %d died in one hit from over 80%% health."):format(single, early)
			or ("%d of the first %d went from over 80%% health to dead in 4 seconds or less."):format(fast, early),
			"Big hits, not slow healing: avoid them, or use a defensive before they land.")
	elseif known >= 2 and slow * 2 > known then
		Add(55 + 20 * slow / math.max(early, 1), ICONS.slow, ("%d of the first %d were under half health for 4 seconds or more before they died."):format(slow, early),
			"There was time to save them: a heal, a potion or a defensive.")
	end
	-- Standing where only a tank should
	local side = WRONG_SIDE[f.e]
	if side then
		local n, names, seen, counts, firstId = 0, {}, {}, {}, nil
		for i = 1, early do
			local hit = deaths[i].hits[1]
			if hit and side.spells[hit.spell] and not Tanking(f, sum, deaths[i]) then
				n = n + 1
				firstId = firstId or hit.spell
				counts[hit.spell] = (counts[hit.spell] or 0) + 1
				local spell = Spell(hit.spell)
				if not seen[spell] then seen[spell], names[#names + 1] = true, spell end
			end
		end
		if n > 0 then
			local spells = table.concat(names, " or ")
			local title = n == early and ("The first %d died to %s, %s."):format(early, spells, side.where)
				or ("%d of the first %d died to %s, %s."):format(n, early, spells, side.where)
			local _, sideIcon = Spell(firstId)
			local r = Add(60 + 35 * n / math.max(early, 1), sideIcon, title,
				GuideLine(f.n, side.word) or "")
			r.kind, r.spells, r.counts = "side", side.spells, counts
		end
	end
	local first = deaths[1]
	if first and first.hits[1] and not Tanking(f, sum, first) then
		local hit, p = first.hits[1], first.player
		local _, deathIcon = Cause(hit)
		Add(50, deathIcon, ("First death: %s %s %s at %s."):format(ClassText(sum.names[p] or "?", sum.classes[p]), OneShot(hit) and "one-shot by" or "died to", HitText(hit), Clock(first.at)),
			GuideLine(f.n, GuideWord(hit, f.n)) or (hit.hp and ("From %d%% health%s."):format(hit.hp, hit.over > 0 and (", " .. Commas(hit.over) .. " overkill") or "") or ""), type(hit.spell) == "number" and hit.spell > 0 and hit.spell or nil)
	end
	-- Healers lost early
	local healers = {}
	for i = 1, early do
		local p = deaths[i].player
		if Role(sum.names[p]) == "Healer" and (not began or deaths[i].at < began - 1) then healers[#healers + 1] = ClassText(sum.names[p], sum.classes[p]) end
	end
	if #healers >= 2 then
		Add(70, ICONS.healer, began and ("%d healers died before the wipe began."):format(#healers) or ("%d healers died."):format(#healers), table.concat(healers, ", ") .. ".")
	end
	-- Avoidable damage: as killing blows, else as the raid's total
	local avoid = 0
	for i = 1, early do
		local hit = deaths[i].hits[1]
		if hit and (hit.avoid or hit.deadly) then avoid = avoid + 1 end
	end
	local avoidIcon = ICONS.avoid
	for _, t in ipairs(sum.taken) do
		if t.avoid or t.deadly then
			avoidIcon = select(2, Spell(t.id))
			break
		end
	end
	if avoid > 0 then
		Add(55 + 35 * avoid / early, avoidIcon, ("%d of the first %d died to damage the game marks avoidable."):format(avoid, early), "Taken, by ability, shows which.")
	else
		local list, total = {}, 0
		for i, name in ipairs(sum.names) do
			local v = sum.v.v[i] or 0
			if v > 0 then
				total = total + v
				list[#list + 1] = { name = name, class = sum.classes[i], amount = v }
			end
		end
		table.sort(list, function(a, b) return a.amount > b.amount end)
		if list[1] then
			local most = {}
			for i = 1, math.min(3, #list) do most[#most + 1] = ClassText(list[i].name, list[i].class) .. " " .. Big(list[i].amount) end
			Add(40, avoidIcon, ("The raid took %s avoidable damage."):format(Big(total)), "Most: " .. table.concat(most, ", ") .. ".")
		end
	end
	-- The same players early in pull after pull
	local pulls, unread, seen = 0, 0, {}
	for _, other in ipairs(raid.fights) do
		if other.e == f.e and other.k == 0 then
			local o = Logs.Open(other)
			if not o.names[1] then unread = unread + 1 end
			if o.names[1] then
				pulls = pulls + 1
				local list, n = Ordered(other, o)
				local named = {}
				for i = 1, math.min(n, #list) do named[o.names[list[i].player] or "?"] = true end
				for name in pairs(named) do seen[name] = (seen[name] or 0) + 1 end
			end
		end
	end
	if pulls >= 2 then
		local who, most, class = nil, 0, nil
		for i = 1, early do
			local p = deaths[i].player
			local name = sum.names[p]
			if name and (seen[name] or 0) > most then who, most, class = name, seen[name], sum.classes[p] end
		end
		if who and most >= 2 and most * 2 >= pulls then
			Add(48 + 30 * most / pulls, ClassIcon(class), ("%s was among the first deaths in %d of %d wipes%s."):format(ClassText(who, class), most, pulls, unread > 0 and " with numbers" or ""),
				"Point at their mark above for what hit them this time.")
		end
	end
	-- Every pull stopped in the same phase
	local wall = Wall(raid, f)
	if wall then
		Add(62, ICONS.clock, ("Every pull on %s so far ended in phase %d."):format(f.n, wall), GuideLine(f.n, "phase " .. wall) or "That phase is the one to work on.")
	end
	-- Against the pull before
	local prev = Previous(raid, f)
	if prev and prev.k == 0 and deaths[cut] then
		local list, n = Ordered(prev, Logs.Open(prev))
		local before = list[n] and list[n].at
		local now = deaths[cut].at
		if before and math.abs(now - before) >= 20 then
			Add(35, ICONS.clock, ("The wipe began %s %s than on the pull before."):format(Clock(math.abs(now - before)), now > before and "later" or "earlier"),
				("At %s, against %s."):format(Clock(now), Clock(before)))
		end
	end
	-- One story, one line: the burst joins the killer it shares, and deaths to the wrong side say it all
	local killer, moment, wrong
	for _, r in ipairs(out) do
		if r.kind == "killer" then killer = r elseif r.kind == "burst" then moment = r elseif r.kind == "side" then wrong = r end
	end
	if killer and killer.base and moment and moment.key == killer.key and moment.count >= 2 and moment.count <= killer.count then
		killer.title = ("%s, %d of them %s."):format(killer.base, moment.count, moment.when)
		killer.score = math.max(killer.score, moment.score)
		moment.drop = true
	end
	if wrong then
		if killer and wrong.spells[killer.key] and (wrong.counts[killer.key] or 0) >= killer.count then killer.drop = true end
		if moment and wrong.spells[moment.key] and (wrong.counts[moment.key] or 0) >= moment.count then moment.drop = true end
	end
	local kept = {}
	for _, r in ipairs(out) do
		if not r.drop then kept[#kept + 1] = r end
	end
	table.sort(kept, function(a, b) return a.score > b.score end)
	return kept
end

-- A kill: how long, and what the deaths in it were
function KillNotes(raid, f, sum)
	local out = {}
	local deaths = Ordered(f, sum)
	local wipes = 0
	for _, other in ipairs(raid.fights) do
		if other.e == f.e and other.k == 0 and other.a < f.a then wipes = wipes + 1 end
	end
	out[1] = { icon = ICONS.kill, title = ("Killed in %s%s."):format(Clock(f.l), wipes > 0 and (", after " .. wipes .. (wipes == 1 and " wipe" or " wipes")) or ", first pull"),
		detail = not deaths[1] and "Nobody died." or (#deaths == 1 and "1 death." or (#deaths .. " deaths.")) }
	local order, by = SpellCounts(deaths)
	for i = 1, math.min(2, #order) do
		local name, icon = KeyName(order[i])
		local melee = type(order[i]) == "number" and MELEE[order[i]]
		out[#out + 1] = { icon = icon, title = ("%s killed %d."):format(name, by[order[i]]), detail = not melee and GuideLine(f.n, name) or "", spell = type(order[i]) == "number" and order[i] or nil }
	end
	return out
end

local function SetIcon(tex, icon)
	if type(icon) == "table" then
		tex:SetTexture(icon[1])
		if icon[2] then tex:SetTexCoord(icon[2], icon[3], icon[4], icon[5]) else tex:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
	else
		tex:SetTexture(icon)
		tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	end
end

local function BuildTimeline(parent, w)
	local t = CreateFrame("Frame", nil, parent)
	t:SetSize(w, AXIS + 16)
	t.head = UI.Text(t, "bold", C.accent)
	t.head:SetPoint("TOPLEFT", 0, 0)
	t.head:SetText("Deaths over time")
	t.note = UI.Text(t, "small", C.muted)
	t.note:SetPoint("TOPRIGHT", 0, -2)
	t.note:SetJustifyH("RIGHT")
	t.panel = t:CreateTexture(nil, "BACKGROUND", nil, -1)
	t.panel:SetColorTexture(C.raised[1], C.raised[2], C.raised[3], 0.22)
	t.panel:SetPoint("TOPLEFT", 0, -16)
	t.panel:SetPoint("TOPRIGHT", 0, -16)
	t.panel:SetHeight(AXIS - 16)
	t.after = t:CreateTexture(nil, "BACKGROUND")
	t.after:SetColorTexture(C.bad[1], C.bad[2], C.bad[3], 0.08)
	t.ticks = {}
	for i = 1, 30 do
		local tick = t:CreateTexture(nil, "BORDER")
		tick:SetColorTexture(C.line[1], C.line[2], C.line[3], 1)
		tick:SetSize(1, 3)
		tick:Hide()
		t.ticks[i] = tick
	end
	t.axis = t:CreateTexture(nil, "BORDER")
	t.axis:SetColorTexture(C.line[1], C.line[2], C.line[3], 1)
	t.axis:SetHeight(1)
	t.axis:SetPoint("TOPLEFT", 0, -AXIS)
	t.axis:SetPoint("TOPRIGHT", 0, -AXIS)
	t.line = t:CreateTexture(nil, "ARTWORK")
	t.line:SetColorTexture(C.amber[1], C.amber[2], C.amber[3], 0.9)
	t.line:SetWidth(1)
	t.from = UI.Text(t, "small", C.muted)
	t.from:SetPoint("TOPLEFT", 0, -(AXIS + 4))
	t.wipe = UI.Text(t, "small", C.amber)
	t.to = UI.Text(t, "small", C.muted)
	t.to:SetPoint("TOPRIGHT", 0, -(AXIS + 4))
	t.to:SetJustifyH("RIGHT")
	t.marks = {}
	for i = 1, MARKS do
		local m = CreateFrame("Button", nil, t)
		m:SetSize(MARK_W + 2, MARK_H + 2)
		m.tex = m:CreateTexture(nil, "ARTWORK")
		m.tex:SetSize(MARK_W, MARK_H)
		m.tex:SetPoint("CENTER")
		m:SetScript("OnEnter", RecapTip)
		m:SetScript("OnLeave", GameTooltip_Hide)
		m:Hide()
		t.marks[i] = m
	end
	function t:Set(f, sum)
		local len = math.max(f.l or 1, 1)
		local deaths, cut = Ordered(f, sum)
		local wipe = f.k == 0 and deaths[cut] ~= nil
		local rows = {}
		local function Free(px)
			for r = 1, MARK_ROWS do
				local taken = false
				for _, other in ipairs(rows[r] or {}) do
					if math.abs(other - px) < SLOT then taken = true break end
				end
				if not taken then return r end
			end
		end
		for i, m in ipairs(self.marks) do
			local d = deaths[i]
			if d then
				-- Deaths close together stack upward, then spread out to either side, nearest first
				local base = math.max(1, math.min(w - SLOT, math.floor(d.at / len * w + 0.5) - 2))
				local x, row = base, nil
				for step = 0, 60 do
					local px = base + (step % 2 == 1 and 1 or -1) * math.ceil(step / 2) * SLOT
					if px >= 1 and px <= w - SLOT then
						row = Free(px)
						if row then x = px break end
					end
				end
				if not row then x, row = base, MARK_ROWS end
				rows[row] = rows[row] or {}
				table.insert(rows[row], x)
				m:ClearAllPoints()
				m:SetPoint("BOTTOMLEFT", self, "TOPLEFT", x - 1, -(AXIS - 1) + (row - 1) * ROW_H)
				local r, g, b = UI.ClassRGB(sum.classes[d.player])
				m.tex:SetColorTexture(r, g, b, 1)
				m:SetAlpha(wipe and i > cut and 0.4 or 1)
				m.data = { death = d, at = Clock(d.at) }
				m:Show()
			else
				m.data = nil
				m:Hide()
			end
		end
		-- A tick each minute, or each two or five on a long pull
		local every = len <= 900 and 60 or len <= 1800 and 120 or 300
		for i, tick in ipairs(self.ticks) do
			local at = i * every
			tick:SetShown(at < len)
			if at < len then
				tick:ClearAllPoints()
				tick:SetPoint("TOPLEFT", math.floor(at / len * w + 0.5), -(AXIS - 3))
			end
		end
		self.from:SetText("0:00")
		self.from:Show()
		local left = Logs.BossLeft(f)
		self.to:SetText(f.k == 1 and (Clock(len) .. "  " .. GOOD .. "Kill|r") or (Clock(len) .. (left and ("  |cffff9933" .. Pct(left) .. " left|r") or "")))
		self.line:SetShown(wipe)
		self.after:SetShown(wipe)
		self.wipe:SetShown(wipe)
		if wipe then
			local x = math.max(0, math.min(w - 1, math.floor(deaths[cut].at / len * w + 0.5)))
			self.line:ClearAllPoints()
			self.line:SetPoint("TOPLEFT", x, -16)
			self.line:SetHeight(AXIS - 14)
			self.after:ClearAllPoints()
			self.after:SetPoint("TOPLEFT", x, -16)
			self.after:SetSize(math.max(1, w - x), AXIS - 16)
			self.wipe:SetText("Wipe began " .. Clock(deaths[cut].at))
			self.wipe:ClearAllPoints()
			-- Its label sits right of the line, or left of it when the end label is in the way
			local room = w - (tonumber((self.to:GetStringWidth())) or 90) - 8
			local width = tonumber((self.wipe:GetStringWidth())) or 90
			local left
			if x + 4 + width <= room then
				left = x + 4
				self.wipe:SetPoint("TOPLEFT", left, -(AXIS + 4))
			else
				left = math.min(x - 4, room) - width
				self.wipe:SetPoint("TOPRIGHT", self, "TOPLEFT", math.min(x - 4, room), -(AXIS + 4))
			end
			self.from:SetShown(left > 34)
		end
		local n = #deaths
		self.note:SetText(n == 0 and "Nobody died." or wipe and ("%d deaths. The wipe began at death %d."):format(n, cut) or (n == 1 and "1 death." or (n .. " deaths.")))
	end
	return t
end

local function BuildReasons(parent, w, n)
	local r = CreateFrame("Frame", nil, parent)
	r:SetSize(w, 18 + n * 39)
	r.head = UI.Text(r, "bold", C.accent)
	r.head:SetPoint("TOPLEFT", 0, 0)
	r.note = UI.Text(r, "small", C.muted)
	r.note:SetPoint("TOPRIGHT", 0, -2)
	r.note:SetJustifyH("RIGHT")
	r.rows = {}
	for i = 1, n do
		local row = CreateFrame("Button", nil, r)
		row:SetSize(w, 37)
		row:SetPoint("TOPLEFT", 0, -18 - (i - 1) * 39)
		row.line = row:CreateTexture(nil, "BACKGROUND")
		row.line:SetColorTexture(C.line[1], C.line[2], C.line[3], 0.45)
		row.line:SetHeight(1)
		row.line:SetPoint("BOTTOMLEFT", 0, -1)
		row.line:SetPoint("BOTTOMRIGHT", 0, -1)
		row.frame = row:CreateTexture(nil, "BORDER")
		row.frame:SetSize(24, 24)
		row.frame:SetPoint("LEFT", 0, 0)
		row.frame:SetColorTexture(0, 0, 0, 0.75)
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(22, 22)
		row.icon:SetPoint("LEFT", 1, 0)
		row.title = UI.Text(row, "body", C.text)
		row.title:SetPoint("TOPLEFT", 32, -4)
		row.title:SetWidth(w - 32)
		row.title:SetJustifyH("LEFT")
		row.title:SetWordWrap(false)
		row.detail = UI.Text(row, "small", C.muted)
		row.detail:SetPoint("TOPLEFT", 32, -21)
		row.detail:SetWidth(w - 32)
		row.detail:SetJustifyH("LEFT")
		row.detail:SetWordWrap(false)
		-- The whole text, when a line is cut short
		row:SetScript("OnEnter", function(self)
			local d = self.data
			if not d then return end
			GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
			GameTooltip:SetText(d.title, 1, 1, 1, 1, true)
			if d.detail ~= "" then GameTooltip:AddLine(d.detail, C.sec[1], C.sec[2], C.sec[3], true) end
			GameTooltip:Show()
		end)
		row:SetScript("OnLeave", GameTooltip_Hide)
		row:Hide()
		r.rows[i] = row
	end
	function r:Set(list)
		for i, row in ipairs(self.rows) do
			local d = list[i]
			row.data = d
			if d then
				SetIcon(row.icon, d.icon)
				row.title:SetText(d.title)
				row.detail:SetText(d.detail)
				row:Show()
			else
				row:Hide()
			end
		end
	end
	return r
end

local PULL_BARS, BAR_H, BAR_TOP = 24, 46, 32
local function BuildPulls(parent, w)
	local p = CreateFrame("Frame", nil, parent)
	p:SetSize(w, BAR_TOP + BAR_H + 16)
	p.head = UI.Text(p, "bold", C.accent)
	p.head:SetPoint("TOPLEFT", 0, 0)
	p.note = UI.Text(p, "small", C.muted)
	p.note:SetPoint("TOPRIGHT", 0, -2)
	p.note:SetJustifyH("RIGHT")
	p.base = p:CreateTexture(nil, "BORDER")
	p.base:SetColorTexture(C.line[1], C.line[2], C.line[3], 1)
	p.base:SetHeight(1)
	p.base:SetPoint("TOPLEFT", 0, -(BAR_TOP + BAR_H))
	p.base:SetPoint("TOPRIGHT", 0, -(BAR_TOP + BAR_H))
	p.phases = {}
	for i = 1, 3 do
		local line = p:CreateTexture(nil, "BACKGROUND")
		line:SetColorTexture(C.line[1], C.line[2], C.line[3], 0.5)
		line:SetHeight(1)
		local text = UI.Text(p, "small", C.muted)
		text:SetJustifyH("RIGHT")
		p.phases[i] = { line = line, text = text }
	end
	p.bars = {}
	for i = 1, PULL_BARS do
		local b = CreateFrame("Button", nil, p)
		b.ghost = b:CreateTexture(nil, "BACKGROUND")
		b.ghost:SetPoint("BOTTOMLEFT", 0, 14)
		b.ghost:SetPoint("BOTTOMRIGHT", 0, 14)
		b.ghost:SetHeight(BAR_H)
		b.ghost:SetColorTexture(C.line[1], C.line[2], C.line[3], 0.22)
		b.fill = b:CreateTexture(nil, "ARTWORK")
		b.fill:SetPoint("BOTTOMLEFT", 0, 14)
		b.fill:SetPoint("BOTTOMRIGHT", 0, 14)
		b.cap = b:CreateTexture(nil, "OVERLAY")
		b.cap:SetHeight(2)
		b.cap:SetPoint("TOPLEFT", b.fill, "TOPLEFT")
		b.cap:SetPoint("TOPRIGHT", b.fill, "TOPRIGHT")
		b.mark = b:CreateTexture(nil, "OVERLAY")
		b.mark:SetHeight(2)
		b.mark:SetPoint("BOTTOMLEFT", 4, -3)
		b.mark:SetPoint("BOTTOMRIGHT", -4, -3)
		b.mark:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 1)
		b.value = UI.Text(b, "small", C.sec)
		b.value:SetPoint("BOTTOM", b.ghost, "TOP", 0, 2)
		b.label = UI.Text(b, "small", C.muted)
		b.label:SetPoint("BOTTOM", 0, 0)
		b:SetScript("OnClick", function(self)
			if not self.fight then return end
			state.fight, state.player, state.pick = self.fight.id, nil, self.fight
			UI.Refresh()
		end)
		b:SetScript("OnEnter", function(self)
			if not self.tip then return end
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText(self.tip, 1, 1, 1)
			GameTooltip:AddLine("Click to see this pull.", C.muted[1], C.muted[2], C.muted[3])
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", GameTooltip_Hide)
		b:Hide()
		p.bars[i] = b
	end
	function p:Set(raid, f)
		local list = {}
		for _, other in ipairs(raid.fights) do
			if other.e == f.e then list[#list + 1] = other end
		end
		local shown = #list
		for i, other in ipairs(list) do
			if other.id == f.id then shown = i end
		end
		local first = math.max(1, math.min(shown - math.floor(PULL_BARS / 2), #list - PULL_BARS + 1))
		local n = #list - first + 1
		local gap = n > 12 and 4 or 10
		local barW = math.max(8, math.min(52, math.floor((w - 100 - (n - 1) * gap) / math.max(n, 1))))
		local best, bestN, killN
		for i, other in ipairs(list) do
			local left = Logs.BossLeft(other)
			if other.k == 1 and not killN then killN = i end
			if other.k == 0 and left and (not best or left < best) then best, bestN = left, i end
		end
		self.head:SetText(date("%d %b", raid.a) == date("%d %b", ns.Now()) and (f.n .. " tonight") or (f.n .. " in this raid"))
		self.note:SetText(killN and ("Killed on pull %d."):format(killN) or best and ("Best: pull %d, %s left."):format(bestN, Pct(best)) or "")
		for i, b in ipairs(self.bars) do
			local other = list[first + i - 1]
			if other then
				local on = other.id == f.id or Logs.SamePull(other, f)
				local left = Logs.BossLeft(other)
				local h = other.k == 1 and BAR_H or left and math.max(2, math.floor((100 - left) / 100 * BAR_H + 0.5)) or 2
				local c = other.k == 1 and C.good or left and C.amber or C.muted
				b:ClearAllPoints()
				b:SetPoint("TOPLEFT", (i - 1) * (barW + gap), -BAR_TOP + 12)
				b:SetSize(barW, BAR_H + 26)
				b.fill:SetHeight(h)
				b.fill:SetColorTexture(c[1], c[2], c[3], on and 0.95 or 0.45)
				b.cap:SetColorTexture(math.min(1, c[1] + 0.25), math.min(1, c[2] + 0.25), math.min(1, c[3] + 0.25), on and 1 or 0.55)
				b.mark:SetShown(on)
				b.label:SetText(tostring(first + i - 1))
				local lc = on and C.text or C.muted
				b.label:SetTextColor(lc[1], lc[2], lc[3])
				b.value:SetText((n <= 12 or on) and (other.k == 1 and "Kill" or Pct(left) or "?") or "")
				local vc = on and C.text or C.sec
				b.value:SetTextColor(vc[1], vc[2], vc[3])
				b.fight = other
				b.tip = ("Pull %d: %s, %s"):format(first + i - 1, other.k == 1 and "kill" or ("wipe" .. WipeAt(other)), Clock(other.l))
				b:Show()
			else
				b.fight, b.tip = nil, nil
				b:Hide()
			end
		end
		local marks = Logs.Phases(f.e) or {}
		for i, ph in ipairs(self.phases) do
			local mark = marks[i]
			ph.line:SetShown(mark ~= nil)
			ph.text:SetShown(mark ~= nil)
			if mark then
				local y = BAR_TOP + BAR_H - math.floor((100 - mark) / 100 * BAR_H + 0.5)
				ph.line:ClearAllPoints()
				ph.line:SetPoint("TOPLEFT", 0, -y)
				ph.line:SetPoint("TOPRIGHT", -84, -y)
				ph.text:ClearAllPoints()
				ph.text:SetPoint("RIGHT", self, "TOPRIGHT", 0, -y)
				ph.text:SetText(("phase %d at %d%%"):format(i + 1, mark))
			end
		end
	end
	return p
end

local function BuildWhy(parent)
	local s = CreateFrame("Frame", nil, parent)
	s:SetPoint("TOPLEFT", 0, -BODY_TOP)
	s:SetSize(RIGHT_W, BODY_H)
	s.timeline = BuildTimeline(s, RIGHT_W)
	s.timeline:SetPoint("TOPLEFT", 0, 0)
	s.reasons = BuildReasons(s, RIGHT_W, 4)
	s.pulls = BuildPulls(s, RIGHT_W)
	-- Trash and the whole raid: each boss, its pulls and what killed the most
	s.bosses = Box(s, 0, 0, RIGHT_W, 20 + 12 * 28, "Each boss in this raid", 12)
	for _, row in ipairs(s.bosses.rows) do
		row:SetScript("OnClick", function(self)
			if not self.fight then return end
			state.fight, state.player, state.pick = self.fight.id, nil, self.fight
			UI.Refresh()
		end)
	end
	s.text = UI.Text(s, "small", C.muted)
	s.text:SetPoint("TOPRIGHT", 0, -2)
	s.text:SetJustifyH("RIGHT")
	return s
end

local function FillBosses(raid)
	local b = why.bosses
	b:Clear()
	local order, by = {}, {}
	for _, f in ipairs(raid.fights) do
		if not by[f.e] then
			by[f.e] = { name = f.n, pulls = 0, kills = 0, best = nil, last = f, killers = {} }
			order[#order + 1] = f.e
		end
		local e = by[f.e]
		e.pulls = e.pulls + 1
		e.last = f
		if f.k == 1 then
			e.kills = e.kills + 1
		else
			local left = Logs.BossLeft(f)
			if left and (not e.best or left < e.best) then e.best = left end
			local o = Logs.Open(f)
			local list, cut = Ordered(f, o)
			for i = 1, math.min(cut, #list) do
				local hit = list[i].hits[1]
				if hit then
					local key = KeyOf(hit)
					e.killers[key] = (e.killers[key] or 0) + 1
				end
			end
		end
	end
	for i, key in ipairs(order) do
		if i > #b.rows then break end
		local e = by[key]
		local wipes = e.pulls - e.kills
		local note = e.kills > 0 and (wipes > 0 and ("killed after %d %s"):format(wipes, wipes == 1 and "wipe" or "wipes") or "killed") or
			(("%d %s%s"):format(wipes, wipes == 1 and "wipe" or "wipes", e.best and (", best " .. Pct(e.best)) or ""))
		local top, most = nil, 0
		for k, n in pairs(e.killers) do
			if n > most or (n == most and tostring(k) < tostring(top)) then top, most = k, n end
		end
		local killer = top and (", most early deaths to " .. KeyName(top)) or ""
		b:Set(i, e.kills > 0 and READY or NOT_READY, e.name .. "   |cff948a78" .. note .. killer .. "|r", "", type(top) == "number" and top or nil)
		b.rows[i].fight = e.last
	end
	local more = #order - #b.rows
	why.text:SetText(not order[1] and "No boss pulls in this raid yet." or more > 0 and ("Click a boss for its last pull. %d more not shown."):format(more)
		or "Click a boss for its last pull.")
end

local function FillWhy(raid, item, sum)
	local w = why
	local f = item.fight
	if not f then
		w.timeline:Hide()
		w.reasons:Hide()
		w.pulls:Hide()
		w.bosses:Show()
		w.text:Show()
		FillBosses(raid)
		return
	end
	w.bosses:Hide()
	w.text:Hide()
	w.reasons:Show()
	w.pulls:Show()
	local hidden = not sum.names[1]
	w.timeline:SetShown(not hidden)
	w.reasons:ClearAllPoints()
	w.reasons:SetPoint("TOPLEFT", 0, hidden and 0 or -(AXIS + 24))
	local list
	if hidden then
		list = { { icon = ICONS.none, title = "The game kept this pull's numbers hidden.", detail = "Only its result and length are known." } }
	elseif f.k == 1 then
		w.timeline:Set(f, sum)
		list = KillNotes(raid, f, sum)
	else
		w.timeline:Set(f, sum)
		list = Reasons(raid, f, sum)
	end
	w.reasons.head:SetText(f.k == 1 and "How the kill went" or "Why we wiped")
	local note = ""
	if not hidden and f.k == 0 then
		local deaths, cut = Ordered(f, sum)
		if deaths[cut] then note = ("From the first %d deaths, up to %s."):format(cut, Clock(deaths[cut].at)) end
	end
	w.reasons.note:SetText(note)
	w.reasons:Set(list)
	local shown = math.min(#list, #w.reasons.rows)
	w.pulls:ClearAllPoints()
	w.pulls:SetPoint("TOPLEFT", 0, -((hidden and 0 or AXIS + 24) + 18 + shown * 39 + 10))
	w.pulls:Set(raid, f)
end

local function FillDetail(raid, item)
	local view = Ui().view or "summary"
	local sum = Sum(item)
	local pi
	if state.player then
		for i, name in ipairs(sum.names) do
			if name == state.player then pi = i end
		end
		if not pi or not (view == "damage" or view == "healing" or view == "taken") then state.player, pi = nil, nil end
	end
	current = { raid = raid, item = item, sum = sum, player = pi }
	local f = item.fight
	-- A pull whose numbers the game never let us read: its result and length only
	local hidden = f ~= nil and not sum.names[1]
	title:SetText(item.label)
	local deaths = #sum.deaths
	if f then
		local left = Logs.BossLeft(f)
		local result = f.k == 1 and (GOOD .. "Kill|r in ") or (WIPE .. "Wipe|r" .. (left and (" at " .. Pct(left)) or "") .. " after ")
		if hidden then
			titleNote:SetText(("%s%s, numbers hidden, %s"):format(result, Clock(f.l), date("%H:%M", f.a)))
		else
			titleNote:SetText(("%s%s, %s"):format(result, Clock(f.l), date("%H:%M", f.a)))
		end
	else
		titleNote:SetText(("%s, %d players, %s"):format(Clock(Length(item.records)), #sum.names, deaths == 1 and "1 death" or (deaths .. " deaths")))
	end
	viewChips:Select(view)
	summary:SetShown(view == "summary")
	why:SetShown(view == "why")
	meter:SetShown(false)
	spells:SetShown(false)
	deathList:SetShown(view == "deaths")
	strip:SetShown(view ~= "summary" and view ~= "why")
	strip.back:SetShown(pi ~= nil)
	strip.text:ClearAllPoints()
	strip.text:SetPoint("LEFT", pi and 70 or 2, 0)
	strip.text:SetWidth(RIGHT_W - (pi and 70 or 2) - (view == "taken" and not pi and 184 or 4))
	takenChips:SetShown(view == "taken" and not pi)
	takenChips:Select(Ui().taken == "abilities" and "abilities" or "players")
	strip.text:SetText("")
	if view == "summary" then
		FillSummary(raid, item, sum)
	elseif view == "why" then
		FillWhy(raid, item, sum)
	elseif view == "deaths" then
		local cut = f and f.k == 0 and WipeCut(f, sum.deaths, #sum.names) or nil
		local list = {}
		for i, d in ipairs(sum.deaths) do
			local hit = d.hits[1]
			local name, icon = Cause(hit or { spell = 0 })
			list[#list + 1] = {
				death = d, class = sum.classes[d.player], who = sum.names[d.player] or "?",
				at = f and Clock(d.at) or date("%H:%M", d.clock), icon = hit and icon or nil,
				spell = hit and (name .. ((hit.avoid or hit.deadly) and "  |cffff9933avoidable|r" or "")) or "|cff948a78Not known|r",
				hit = hit and Commas(hit.amount) or "", late = cut ~= nil and i > cut,
			}
		end
		deathList.empty:SetText(hidden and "The game kept this pull's numbers hidden." or "Nobody died.")
		deathList:SetData(list)
		strip.text:SetText(not list[1] and "" or cut and list[cut] and ("%d deaths. The wipe began at death %d (%s), so later ones are dimmed."):format(#list, cut, list[cut].at)
			or (#list == 1 and "1 death. Point at it for the last hits." or (#list .. " deaths. Point at one for the last hits.")))
	elseif pi then
		-- One player's abilities. Healing counts absorbs too, as the meter row does.
		local key = view == "damage" and "d" or view == "healing" and "h" or "v"
		local i = pi
		local absorbs = view == "healing" and (sum.v.b[i] or 0) or 0
		local total = view == "damage" and (sum.v.d[i] or 0) or view == "healing" and ((sum.v.h[i] or 0) + absorbs) or (sum.v.v[i] or 0)
		local list, listed = {}, 0
		for _, sp in ipairs(sum.spells[key] and sum.spells[key][i] or {}) do
			local name, icon = Spell(sp.id)
			listed = listed + sp.amount
			list[#list + 1] = { icon = icon, spell = name, spellTip = sp.id, amount = sp.amount, amountText = Big(sp.amount), pct = total > 0 and ("%.1f%%"):format(sp.amount / total * 100) or "" }
		end
		if absorbs > 0 then
			listed = listed + absorbs
			list[#list + 1] = { icon = 134400, spell = "Absorbs", amount = absorbs, amountText = Big(absorbs), pct = ("%.1f%%"):format(absorbs / total * 100) }
		end
		table.sort(list, function(a, b) return a.amount > b.amount end)
		if list[1] and total - listed > total * 0.005 then
			list[#list + 1] = { icon = 134400, spell = item.group and "|cff948a78Trash and other abilities|r" or "|cff948a78Other abilities|r", amountText = Big(total - listed), pct = ("%.1f%%"):format((total - listed) / total * 100) }
		end
		spells.empty:SetText(view == "taken" and "No avoidable damage for this player." or "No ability details for this player here.")
		spells:SetData(list)
		spells:Show()
		strip.text:SetText(ClassText(sum.names[i] or "?", sum.classes[i]) .. "   |cff948a78" .. (view == "damage" and "damage" or view == "healing" and "healing and absorbs" or "avoidable damage taken") .. ", " .. Big(total) .. "|r")
	elseif view == "taken" and Ui().taken == "abilities" then
		local list, total = {}, 0
		for _, t in ipairs(sum.taken) do total = total + t.amount end
		for _, t in ipairs(sum.taken) do
			local name, icon = Spell(t.id)
			list[#list + 1] = { icon = icon, spell = name .. (t.avoid and "  |cffff9933avoidable|r" or "") .. (t.deadly and "  |cffff594ddeadly|r" or ""), spellTip = t.id,
				amountText = Big(t.amount), pct = total > 0 and ("%.1f%%"):format(t.amount / total * 100) or "" }
		end
		spells.empty:SetText(hidden and "The game kept this pull's numbers hidden." or item.fight and "No damage taken recorded." or "Damage taken by ability is kept for boss fights.")
		spells:SetData(list)
		spells:Show()
		strip.text:SetText(total > 0 and ("Total " .. Big(total) .. ". Avoidable and deadly are the game's own marks.") or "")
	else
		local list, total = Rows(sum, view, Length(item.records))
		meter.heads.amountText:SetText(view == "taken" and "Taken" or (view == "dispels" or view == "interrupts") and "Count" or "Amount")
		meter.heads.rate:SetText(view == "taken" and "Avoidable" or (view == "dispels" or view == "interrupts") and "" or "Per second")
		meter.empty:SetText(hidden and "The game kept this pull's numbers hidden." or ("Nobody %s here."):format(({ damage = "did damage", healing = "healed", taken = "took damage", dispels = "dispelled anything", interrupts = "interrupted anything" })[view] or "did this"))
		meter:SetData(list)
		meter:Show()
		local counts = view == "dispels" or view == "interrupts"
		local text = total > 0 and ("Total " .. (counts and Commas(total) or Big(total))) or ""
		if total > 0 and (view == "damage" or view == "healing") then text = text .. ", " .. Commas(total / Length(item.records)) .. " per second" end
		local key = view == "damage" and "d" or view == "healing" and "h" or nil
		if total > 0 and key and next(sum.spells[key] or {}) then text = text .. ". Click a player for their abilities." end
		strip.text:SetText(text)
	end
end

local function Refresh()
	if not page then return end
	local raids, raid = Current()
	local fileOn, logging = Logs.FileOn(), ns.db.logState ~= nil
	status:SetText(Logs.Skipped() and "|cffff9933Not a guild raid|r" or logging and "|cff4dd959Combat log on|r"
		or (fileOn and "|cff948a78Combat log ready|r" or "|cff948a78Combat log off|r"))
	files.check:SetChecked(fileOn)
	local fileRows = {}
	for _, file in ipairs(Logs.Files()) do
		local name = tostring(file.file or "")
		fileRows[#fileRows + 1] = { raid = file.z, at = date("%a %d %b, %H:%M", file.at), file = name:find("%.txt$") and name or (name .. "...") }
	end
	files.list:SetData(fileRows)
	if raidPick then
		raidPick:Relabel()
		raidPick:SetShown(raid ~= nil)
	else
		raidLabel:SetText(raid and RaidTitle(raid) or "")
		local index = 0
		for i, r in ipairs(raids) do if r == raid then index = i end end
		prevRaid:SetShown(raid ~= nil)
		nextRaid:SetShown(raid ~= nil)
		prevRaid:SetOn(index < #raids)
		nextRaid:SetOn(index > 1)
	end
	raidLabel:SetShown(raid ~= nil and not raidPick)
	reportButton:SetOn(raid ~= nil)
	if raid then
		local addon = 0
		for _, f in ipairs(raid.fights) do addon = math.max(addon, f.w or 0) end
		page.who:SetText(addon > 0 and ("%d of %d have the addon"):format(math.min(addon, raid.size), raid.size) or "")
	else
		page.who:SetText("")
	end

	local items = Items(raid)
	local item, chosen
	for _, it in ipairs(items) do
		if it.key == state.fight then item = it end
	end
	-- The shown pull's own copy gave way to the guild's: the same pull, under another id
	if not item and state.pick then
		for _, it in ipairs(items) do
			if it.fight and (it.fight.id == state.pick.id or Logs.SamePull(it.fight, state.pick)) then item = it end
		end
	end
	if not item then
		-- The latest boss pull, else the first thing listed
		for _, it in ipairs(items) do
			if not it.group then item = it end
		end
		item = item or items[1]
		state.player, chosen = nil, true
	end
	state.fight = item and item.key or nil
	if item then state.pick = item.fight or item.records[1] or state.pick end
	if chosen and item then
		for i, it in ipairs(items) do
			if it == item then fights.offset = math.max(0, i - #fights.rows) end
		end
	end
	local open = files:IsShown()
	fights:SetShown(not open)
	fights:SetData(items)
	fights.count:SetText(raid and ("%d %s, %d %s"):format(raid.kills, raid.kills == 1 and "kill" or "kills", raid.wipes, raid.wipes == 1 and "wipe" or "wipes") or "")
	detail:SetShown(item ~= nil and not open)
	empty:SetShown(item == nil and not open)
	if not item then
		empty:SetText(Logs.Available() and "No raid logs yet.\n\nEveryone with the addon records each fight in a raid, and one player per group shares it with the guild. Logs from guildmates arrive when you open this page."
			or "This game version gives addons no fight data, so there is nothing to record. The combat log file still works for Warcraft Logs.")
		return
	end
	FillDetail(raid, item)
end

local function Build(holder)
	page = holder
	local x = 0
	raidPick = UI.Dropdown(page, 360, function(root)
		for _, r in ipairs(Logs.Raids()) do
			root:CreateRadio(RaidTitle(r), function() return r.id == state.raid end, function()
				state.raid, state.fight, state.player, state.pick = r.id, nil, nil, nil
				fights.offset = 0
				UI.Refresh()
			end)
		end
	end, function()
		local _, raid = Current()
		return raid and RaidTitle(raid) or "No raids"
	end)
	raidLabel = UI.Text(page, "bold", C.text)
	raidLabel:SetWidth(272)
	raidLabel:SetWordWrap(false)
	raidLabel:SetJustifyH("LEFT")
	if raidPick then
		raidPick:SetPoint("TOPLEFT", 0, -4)
		x = 372
	else
		prevRaid = UI.Button(page, "<", 24, 22)
		prevRaid:SetPoint("TOPLEFT", 0, -6)
		nextRaid = UI.Button(page, ">", 24, 22)
		nextRaid:SetPoint("TOPLEFT", 28, -6)
		local function Step(by)
			local raids, raid = Current()
			for i, r in ipairs(raids) do
				if r == raid and raids[i + by] then
					state.raid, state.fight, state.player, state.pick = raids[i + by].id, nil, nil, nil
					fights.offset = 0
				end
			end
			UI.Refresh()
		end
		prevRaid:SetScript("OnClick", function() Step(1) end)
		nextRaid:SetScript("OnClick", function() Step(-1) end)
		raidLabel:SetPoint("LEFT", nextRaid, "RIGHT", 8, 0)
		x = 340
	end
	page.who = UI.Text(page, "small", C.muted)
	page.who:SetPoint("TOPLEFT", x, -12)
	page.who:SetWidth(124)
	page.who:SetWordWrap(false)
	page.who:SetJustifyH("LEFT")
	reportButton = UI.Button(page, "Report", 74, 22)
	reportButton:SetPoint("TOPRIGHT", 0, -6)
	reportButton:SetScript("OnClick", Report)
	UI.Tip(reportButton, "Report", "Posts the top five of this view, or the deaths, in raid or party chat.")
	fileButton = UI.Button(page, "Log files", 84, 22)
	fileButton:SetPoint("RIGHT", reportButton, "LEFT", -6, 0)
	fileButton:SetScript("OnClick", function() ShowFiles(not files:IsShown()) end)
	status = UI.Text(page, "small", C.sec)
	status:SetPoint("RIGHT", fileButton, "LEFT", -10, 0)
	status:SetWidth(90)
	status:SetJustifyH("RIGHT")
	status:SetWordWrap(false)
	local statusTip = CreateFrame("Frame", nil, page)
	statusTip:SetSize(90, 20)
	statusTip:EnableMouse(true)
	statusTip:SetPoint("RIGHT", fileButton, "LEFT", -10, 0)
	UI.Tip(statusTip, "Combat log", "Turns on by itself in a guild raid, a file for each raid, for Warcraft Logs. Raids where guildmates join another guild are not logged.")

	fights = UI.Table(page, LIST_W, H - TOP, {
		{ key = "icon", w = 14, icon = true },
		{ key = "label", title = "Fights", sub = true },
		{ key = "result", w = 34, align = "RIGHT" },
	}, 32, {
		empty = "No fights yet.",
		fill = function(row, d)
			local c = d.won and C.good or C.amber
			row.cells.result:SetTextColor(c[1], c[2], c[3])
		end,
		selected = function(d) return d.key == state.fight end,
		onClick = function(d)
			state.fight, state.player = d.key, nil
			state.pick = d.fight or d.records[1] or state.pick
			UI.Refresh()
		end,
	})
	fights:SetPoint("TOPLEFT", 0, -TOP)
	fights.count = UI.Text(fights, "small", C.muted)
	fights.count:SetPoint("TOPRIGHT", -14, -8)

	detail = CreateFrame("Frame", nil, page)
	detail:SetPoint("TOPLEFT", LIST_W + GAP, -TOP)
	detail:SetSize(RIGHT_W, H - TOP)
	title = UI.Text(detail, "title", C.accent)
	title:SetPoint("TOPLEFT", 0, -4)
	titleNote = UI.Text(detail, "body", C.muted)
	titleNote:SetPoint("TOPRIGHT", 0, -6)
	titleNote:SetJustifyH("RIGHT")
	-- Each tab as wide as its name, the row filled
	local chars, used = 0, 0
	for _, v in ipairs(VIEWS) do chars = chars + #v.text end
	local per = (RIGHT_W - 14 * #VIEWS) / chars
	for i, v in ipairs(VIEWS) do
		v.w = i < #VIEWS and math.floor(14 + #v.text * per) or (RIGHT_W - used)
		used = used + v.w
	end
	viewChips = UI.Segments(detail, VIEWS, 0, 24, function(key)
		Ui().view, state.player = key, nil
		UI.Refresh()
	end)
	viewChips:SetPoint("TOPLEFT", 0, -28)

	summary = BuildSummary(detail)
	why = BuildWhy(detail)
	meter = BuildMeter(detail)
	deathList = BuildDeaths(detail)
	spells = BuildSpells(detail)
	strip = CreateFrame("Frame", nil, detail)
	strip:SetPoint("TOPLEFT", 0, -BODY_TOP)
	strip:SetSize(RIGHT_W, STRIP - 4)
	strip.back = UI.Button(strip, "Back", 60, 22)
	strip.back:SetPoint("LEFT", 0, 0)
	strip.back:SetScript("OnClick", function()
		state.player = nil
		UI.Refresh()
	end)
	strip.text = UI.Text(strip, "body", C.muted)
	strip.text:SetPoint("LEFT", 2, 0)
	strip.text:SetWidth(RIGHT_W - 200)
	strip.text:SetWordWrap(false)
	strip.text:SetJustifyH("LEFT")
	takenChips = UI.Segments(strip, { { key = "players", text = "By player" }, { key = "abilities", text = "By ability" } }, 88, 22, function(key)
		Ui().taken, state.player = key, nil
		UI.Refresh()
	end)
	takenChips:SetPoint("RIGHT", 0, 0)

	empty = UI.Text(page, "body", C.sec)
	empty:SetPoint("TOPLEFT", LIST_W + GAP + 8, -TOP - 12)
	empty:SetWidth(RIGHT_W - 16)
	empty:SetJustifyH("LEFT")
	empty:Hide()

	files = BuildFiles(page)
	-- Guildmates are asked for what is missing when the page opens, not at every refresh
	holder:HookScript("OnShow", function() Logs.Ask() end)
	Logs.Ask()
end

ns.Pages[#ns.Pages + 1] = {
	key = "logs", group = "Raids", section = "Logs", nav = "Raid logs", title = "Raid logs", build = Build, refresh = Refresh,
}

-- Tests reach these
ns.logsPage = { State = function() return state end, Report = Report, Current = function() return current end, Why = function() return why end,
	Reasons = function(...) return Reasons(...) end, KillNotes = function(...) return KillNotes(...) end }
