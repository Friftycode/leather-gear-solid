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
local GOOD, BAD = "|cff4dd959", "|cffff594d"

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
	{ key = "summary", text = "Summary" }, { key = "damage", text = "Damage" }, { key = "healing", text = "Healing" },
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
local function RaidTitle(r)
	return ("%s, %s, %d players%s"):format(r.z, date("%d %b %H:%M", r.a), r.size, r.names[ns.Me()] and ", with you" or "")
end

-- How many deaths make a wipe: about a fifth of the raid, so the chaos after it is left out
local function WipePoint(size)
	return math.max(2, math.floor((tonumber(size) or 10) / 5 + 0.5))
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
		local result = f.k == 1 and (GOOD .. "Kill|r") or (BAD .. "Wipe|r" .. (left and (" at " .. Pct(left)) or ""))
		items[#items + 1] = {
			key = f.id, label = f.n, labelSub = result .. ", " .. Clock(f.l) .. (count[f.e] > 1 and (", pull " .. pulls[f.e]) or ""),
			icon = f.k == 1 and READY or NOT_READY, records = { f }, fight = f, pull = pulls[f.e],
			-- How far the boss went down, drawn under the row
			progress = left and (1 - left / 100) or nil,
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
			line = line .. (line:sub(-1) == ":" and " " or ", ") .. p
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
		if other.e == f.e and other.k == 0 then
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
	local cut = WipePoint(f.s and f.s > 0 and f.s or #sum.names)
	local deaths = sum.deaths
	local lines = {}
	if not deaths[1] then
		local left = Logs.BossLeft(f)
		lines[1] = left and ("Nobody died. The boss had %s left when the pull ended."):format(Pct(left)) or "Nobody died before the pull ended."
	else
		local order, by, unknown = SpellCounts(deaths)
		local named = {}
		for i = 1, math.min(2, #order) do named[#named + 1] = ("%s (%d)"):format(KeyName(order[i]), by[order[i]]) end
		if named[1] then lines[#lines + 1] = "Most deaths came from " .. table.concat(named, " and ") .. "." end
		if unknown > 0 then lines[#lines + 1] = unknown == 1 and "One death has no recap." or (unknown .. " deaths have no recap.") end
		local first = deaths[1]
		local hit = first.hits[1]
		lines[#lines + 1] = ("The first death was %s at %s%s."):format(ClassText(sum.names[first.player] or "?", sum.classes[first.player]), Clock(first.at),
			hit and (", to " .. Cause(hit)) or "")
		if deaths[cut] then lines[#lines + 1] = ("Death %d of %d came at %s: that is where the wipe started."):format(cut, #sum.names, Clock(deaths[cut].at)) end
		local left = Logs.BossLeft(f)
		local phase = Logs.Phase(f.e, left)
		if left then lines[#lines + 1] = ("The boss had %s left%s."):format(Pct(left), phase and (", in phase " .. phase) or "") end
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
		else
			hint = "The deaths are spread out: check healing and avoidable damage."
		end
	end
	return table.concat(lines, " "), hint
end

local function Tile(parent, x, y, w)
	local t = CreateFrame("Frame", nil, parent)
	t:SetSize(w, 46)
	t:SetPoint("TOPLEFT", x, -y)
	UI.Box(t, { C.raised[1], C.raised[2], C.raised[3], 0.45 }, C.line)
	t.label = UI.Text(t, "small", C.muted)
	t.label:SetPoint("TOPLEFT", 10, -6)
	t.value = UI.Text(t, "title", C.text)
	t.value:SetPoint("TOPLEFT", 10, -21)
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
	UI.Box(b, { C.raised[1], C.raised[2], C.raised[3], 0.35 }, C.line)
	b.head = UI.Text(b, "bold", C.accent)
	b.head:SetPoint("TOPLEFT", 10, -6)
	b.head:SetText(heading)
	b.rows = {}
	for i = 1, rows do
		local r = CreateFrame("Button", nil, b)
		r:SetSize(w - 16, 22)
		r:SetPoint("TOPLEFT", 8, -24 - (i - 1) * 24)
		r.bar = r:CreateTexture(nil, "BACKGROUND")
		r.bar:SetPoint("TOPLEFT")
		r.bar:SetPoint("BOTTOMLEFT")
		r.bar:SetWidth(1)
		r.icon = r:CreateTexture(nil, "ARTWORK")
		r.icon:SetSize(16, 16)
		r.icon:SetPoint("LEFT", 2, 0)
		r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		r.left = UI.Text(r, "body", C.text)
		r.left:SetPoint("LEFT", 24, 0)
		r.left:SetWidth(w - 120)
		r.left:SetWordWrap(false)
		r.left:SetJustifyH("LEFT")
		r.right = UI.Text(r, "body", C.sec)
		r.right:SetPoint("RIGHT", -4, 0)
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
		r.left:SetPoint("LEFT", icon and 24 or 4, 0)
		r.left:SetWidth(w - 16 - 104 - (icon and 24 or 4))
		r.left:SetText(left or "")
		r.right:SetText(right or "")
		r.spell = spell
		if ratio and ratio > 0 then
			local c = rgb or C.bad
			r.bar:SetColorTexture(c[1], c[2], c[3], 0.22)
			r.bar:SetWidth(math.max(1, (w - 16) * math.min(ratio, 1)))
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
	local tileW = math.floor((RIGHT_W - 16) / 3)
	s.tiles = { Tile(s, 0, 56, tileW), Tile(s, tileW + 8, 56, tileW), Tile(s, (tileW + 8) * 2, 56, tileW) }
	local half = math.floor((RIGHT_W - 8) / 2)
	s.left = Box(s, 0, 110, half, 124, "", 4)
	s.right = Box(s, half + 8, 110, half, 124, "", 4)
	s.bottom = Box(s, 0, 242, RIGHT_W, 100, "", 3)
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
			local hit = d.hits[1]
			s.right:Set(i, nil, Clock(d.at) .. "  " .. ClassText(sum.names[d.player] or "?", sum.classes[d.player]), hit and Cause(hit) or "")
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
	text:SetText("The game saves the combat log in this folder, in a file named by the date and time it started. The addon turns it on when you enter a raid and off a while after you leave, so look for the time below.")
	local path = UI.Text(box, "body", C.text)
	path:SetPoint("TOPLEFT", 16, -92)
	path:SetText(Logs.FOLDER)
	local copyPath = UI.Button(box, "Copy", 70, 22)
	copyPath:SetPoint("TOPRIGHT", -16, -88)
	copyPath:SetScript("OnClick", function() UI.Copy("The combat log folder", Logs.FOLDER, "Press Ctrl+C to copy.") end)
	f.list = UI.Table(box, 528, 130, {
		{ key = "raid", title = "Raid", w = 150 },
		{ key = "at", title = "Started", w = 120, color = C.sec },
		{ key = "file", title = "File", color = C.accent },
	}, 22, { own = true, empty = "No files yet. The first starts when you enter a raid." })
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
	label:SetText("Turn the combat log on in raids")
	local note = UI.Text(box, "small", C.muted)
	note:SetPoint("TOPLEFT", 16, -322)
	note:SetWidth(528)
	note:SetJustifyH("LEFT")
	note:SetText("A raid's file can be a few hundred MB. Delete old ones after you upload them.")
	f:Hide()
	return f
end

local function MeterRow(row)
	row.bar = row:CreateTexture(nil, "BACKGROUND")
	row.bar:SetPoint("TOPLEFT", 2, -1)
	row.bar:SetPoint("BOTTOMLEFT", 2, 1)
	row.bar:SetWidth(1)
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
			row.bar:SetColorTexture(d.rgb[1], d.rgb[2], d.rgb[3], 0.28)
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
		GameTooltip:AddLine(("Killing blow: %s%s%s."):format(Cause(kill), kill.world and "" or from, kill.over > 0 and (", " .. Commas(kill.over) .. " overkill") or ""), C.sec[1], C.sec[2], C.sec[3], true)
		if kill.avoid then GameTooltip:AddLine("The game marks it avoidable.", C.amber[1], C.amber[2], C.amber[3]) end
	end
	GameTooltip:Show()
end

local function BuildDeaths(parent)
	local t = UI.Table(parent, RIGHT_W, LIST_H, {
		{ key = "at", title = "Time", w = 46, color = C.muted },
		{ key = "who", title = "Player", w = 140 },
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
		local result = f.k == 1 and (GOOD .. "Kill|r in ") or (BAD .. "Wipe|r" .. (left and (" at " .. Pct(left)) or "") .. " after ")
		if hidden then
			titleNote:SetText(("%s%s, numbers hidden, %s"):format(result, Clock(f.l), date("%H:%M", f.a)))
		else
			titleNote:SetText(("%s%s, %d players, %s, %s"):format(result, Clock(f.l), #sum.names, deaths == 1 and "1 death" or (deaths .. " deaths"), date("%H:%M", f.a)))
		end
	else
		titleNote:SetText(("%s, %d players, %s"):format(Clock(Length(item.records)), #sum.names, deaths == 1 and "1 death" or (deaths .. " deaths")))
	end
	viewChips:Select(view)
	summary:SetShown(view == "summary")
	meter:SetShown(false)
	spells:SetShown(false)
	deathList:SetShown(view == "deaths")
	strip:SetShown(view ~= "summary")
	strip.back:SetShown(pi ~= nil)
	strip.text:ClearAllPoints()
	strip.text:SetPoint("LEFT", pi and 70 or 2, 0)
	strip.text:SetWidth(RIGHT_W - (pi and 70 or 2) - (view == "taken" and not pi and 200 or 4))
	takenChips:SetShown(view == "taken" and not pi)
	takenChips:Select(Ui().taken == "abilities" and "abilities" or "players")
	strip.text:SetText("")
	if view == "summary" then
		FillSummary(raid, item, sum)
	elseif view == "deaths" then
		local cut = f and f.k == 0 and WipePoint(f.s and f.s > 0 and f.s or #sum.names) or nil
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
	status:SetText(logging and "|cff4dd959Combat log on|r" or (fileOn and "|cff948a78Combat log on in raids|r" or "|cff948a78Combat log off|r"))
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
	if raidPick then
		raidPick:SetPoint("TOPLEFT", 0, -4)
		x = 370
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
	page.who:SetWidth(140)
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

	fights = UI.Table(page, LIST_W, H - TOP, {
		{ key = "icon", w = 14, icon = true },
		{ key = "label", title = "Fights", sub = true },
	}, 32, {
		empty = "No fights yet.",
		build = function(row)
			row.progress = row:CreateTexture(nil, "ARTWORK")
			row.progress:SetHeight(2)
			row.progress:SetPoint("BOTTOMLEFT", 30, 2)
		end,
		fill = function(row, d)
			local p = d.progress
			row.progress:SetShown(p ~= nil)
			if p then
				local c = d.fight and d.fight.k == 1 and C.good or C.amber
				row.progress:SetColorTexture(c[1], c[2], c[3], 0.8)
				row.progress:SetWidth(math.max(1, (LIST_W - 50) * math.max(0, math.min(1, p))))
			end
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
	viewChips = UI.Segments(detail, VIEWS, math.floor(RIGHT_W / #VIEWS), 24, function(key)
		Ui().view, state.player = key, nil
		UI.Refresh()
	end)
	viewChips:SetPoint("TOPLEFT", 0, -28)

	summary = BuildSummary(detail)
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
	takenChips = UI.Segments(strip, { { key = "players", text = "By player" }, { key = "abilities", text = "By ability" } }, 96, 22, function(key)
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
ns.logsPage = { State = function() return state end, Report = Report, Current = function() return current end }
