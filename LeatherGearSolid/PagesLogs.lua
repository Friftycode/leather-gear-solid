local _, ns = ...

local UI, Logs, Store = ns.UI, ns.Logs, ns.Store
local C = UI.C
local W, H = UI.CONTENT_W - 1, UI.CONTENT_H - 1
local TOP = 34
-- The fight is picked from a dropdown over the pane, so the pane has the page's width. The title row
-- goes on 70 past the dropdown, after its two steps.
local PANE_W, FIGHT_W = W, 300
local BODY_TOP = 62
local BODY_H = H - TOP - BODY_TOP
-- Lists sit under a strip that holds their total, the taken switch or the way back
local STRIP = 30
local LIST_TOP, LIST_H = BODY_TOP + STRIP, BODY_H - STRIP

local READY, NOT_READY = "Interface\\RaidFrame\\ReadyCheck-Ready", "Interface\\RaidFrame\\ReadyCheck-NotReady"
-- The skull of the raid target marks
local SKULL = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8"
local ROLE_ART = "Interface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES"
local GOOD, WIPE, MUTED = "|cff4dd959", "|cffff9933", "|cff948a78"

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
	{ key = "summary", text = "Summary" }, { key = "players", text = "Players" }, { key = "why", text = "Why we wiped" }, { key = "damage", text = "Damage" },
	{ key = "healing", text = "Healing" }, { key = "taken", text = "Taken" }, { key = "deaths", text = "Deaths" }, { key = "dispels", text = "Dispels" },
}
local KNOWN = {}
for _, v in ipairs(VIEWS) do KNOWN[v.key] = true end

local function Ui()
	ns.db.ui.logs = ns.db.ui.logs or {}
	return ns.db.ui.logs
end

-- Interrupts had a view of their own before they became a side of Dispels
local function View()
	local ui = Ui()
	if ui.view == "interrupts" then ui.view, ui.dispels = "dispels", "interrupts" end
	if not KNOWN[ui.view] then ui.view = "summary" end
	return ui.view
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

-- A recap can reach back past the start of the pull, into the fight before. A death's time counts from
-- the start of its record, so on trash this only finds hits from before the visit.
local function Before(death, hit)
	return death.at ~= nil and (hit.dt or 0) > death.at + 1
end

-- How a death came about, its hits newest first: from the newest hit that found the player at 95%
-- health or more to the killing blow. With none such kept, from the oldest hit kept: a lower bound.
local function Fall(death)
	local hits = death.hits
	if not hits[1] then return nil end
	local last = #hits
	while last > 1 and Before(death, hits[last]) do last = last - 1 end
	local n, known
	for i = 1, last do
		local h = hits[i]
		known = known or h.hp ~= nil
		if h.hp and h.hp >= 95 then
			n = i
			break
		end
	end
	-- big: its biggest hit. Hits from before the player was last near full health are left out.
	local fall = { n = n or last, lower = n == nil, known = known, taken = 0, big = hits[1] }
	for i = 1, fall.n do
		fall.taken = fall.taken + (hits[i].amount or 0)
		if (hits[i].amount or 0) > fall.big.amount then fall.big = hits[i] end
	end
	fall.secs, fall.from = hits[fall.n].dt or 0, hits[fall.n].hp
	return fall
end

-- What a death is put down to: its killing blow, or the biggest hit of its fall when the killing blow
-- was under a quarter of that. Then the killing blow, as what finished them.
local function Blow(death)
	local kill = death.hits[1]
	if not kill then return nil end
	local big = Fall(death).big
	if big ~= kill and kill.amount * 4 < big.amount then return big, kill end
	return kill
end

-- When a death came: the time in its pull, on all the pulls of a boss with the pull's number, and
-- elsewhere the clock's time
local function DiedAt(item, d)
	if item.fight then return Clock(d.at) end
	for n, r in ipairs(item.boss and item.records or {}) do
		if r == d.fight then return ("%s in pull %d"):format(Clock(d.at), n) end
	end
	return date("%H:%M", d.clock) or Clock(d.at)
end

-- "Shadow Bolt Volley, finished by Corruption", or the one hit's name
local function BlowText(death)
	local hit, finish = Blow(death)
	if not hit then return nil end
	return Cause(hit) .. (finish and (", finished by " .. Cause(finish)) or "")
end

-- Four groups in one raid on one night: told apart by start time, and by whether you were there
-- Teams in a raid at once are told apart by start time and leader; the size says 10, 20 or 40-man
local function RaidTitle(r)
	local when = date("%d %b", r.a) == date("%d %b", ns.Now()) and date("%H:%M", r.a) or date("%d %b %H:%M", r.a)
	local size = r.man and (r.man .. "-man") or (r.size .. " players")
	local who = (r.names[ns.Me()] or r.by[ns.Me()]) and "with you" or r.lead
	return ("%s %s, %s%s"):format(r.name or r.z, when, size, who and (", " .. who) or "")
end

-- How many deaths make a wipe: about a fifth of the raid, so the chaos after it is left out
local function WipePoint(size)
	return math.max(2, math.floor((tonumber(size) or 10) / 5 + 0.5))
end

-- The death the wipe began at, in deaths by time, and the deaths that fell with it: those within two
-- seconds of it count too, so a burst is not split. Also the wipe point itself. Under Deaths the
-- cutoff can be set to the 3rd or 5th death instead, or to none: then every death counts (nil).
local function WipeCut(f, deaths, players)
	local pick = Ui().cut
	if pick == "none" then return nil, nil end
	local fixed = tonumber(pick)
	if fixed then return fixed, fixed end
	local base = WipePoint(f and f.s and f.s > 0 and f.s or players)
	local cut, from = base, deaths[base] and deaths[base].at
	while from and deaths[cut + 1] and deaths[cut + 1].at - from <= 2 do cut = cut + 1 end
	return cut, base
end

-- pick: the pull last shown, so the page stays on it when other logs arrive. player: a name, whose
-- card shows. back: the view their card was opened from.
-- newest: the newest boss pull at the last look. Shown then, the page moves on to a newer one.
-- death: the death whose recap is pinned, by its pull, player and time; deathOf: that item's key;
-- from: the screen the recap was opened from, when not the list of deaths.
local state = { raid = nil, fight = nil, player = nil, pick = nil, back = nil, newest = nil, death = nil, deathOf = nil, from = nil }
local page, raidPick, prevRaid, nextRaid, raidLabel, status, fileButton, reportButton, deleteButton
local fightPick, prevFight, nextFight, readingText, detail, title, titleNote, viewChips, empty, watch
local meter, avoidMeter, spells, deathList, summary, players, enemyList, sideChips, strip, files, card, recap
local current -- what the page shows: raid, item, sum
local reading = false -- a boss pull of the raid shown is still being read
-- The fight dropdown: what it lists for the raid shown, and its text
local Fights = { items = {}, name = "" }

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

local function Plural(n, one, many)
	return n .. " " .. (n == 1 and one or many)
end

-- What the fight dropdown lists. A boss pulled more than once gets a heading, its pulls by number and
-- an entry for all of them together. label is the item's full name, text its entry; set groups the
-- entries a line apart. Also returns the newest boss pull, by start time.
local function Items(raid)
	local items, newest = {}, nil
	if not raid then return items end
	local by, order = {}, {}
	for _, f in ipairs(raid.fights) do
		if not by[f.e] then
			by[f.e] = {}
			order[#order + 1] = f.e
		end
		table.insert(by[f.e], f)
	end
	for _, e in ipairs(order) do
		local pulls = by[e]
		-- Named in this client's language once it has fought the boss: guildmates may record in theirs
		local name, many = Logs.BossName(pulls[1]), #pulls > 1
		local kills, killedOn, best, seconds = 0, nil, nil, 0
		for n, f in ipairs(pulls) do
			local left = Logs.BossLeft(f)
			if f.k == 1 then
				kills, killedOn = kills + 1, killedOn or n
			elseif left and (not best or left < best) then
				best = left
			end
			seconds = seconds + (f.l or 0)
		end
		local wipes = #pulls - kills
		local note = killedOn and ("killed on pull " .. killedOn) or (Plural(wipes, "wipe", "wipes") .. (best and (", best " .. Pct(best)) or ""))
		local set = many and e or "single"
		if many then items[#items + 1] = { heading = name, headingNote = note, set = set } end
		for n, f in ipairs(pulls) do
			local left = Logs.BossLeft(f)
			local phase = f.k ~= 1 and Logs.Phase(f.e, left)
			local item = {
				key = f.id, label = name, text = many and ("Pull " .. n) or name,
				textSub = Clock(f.l) .. ", " .. date("%H:%M", f.a) .. (phase and (", phase " .. phase) or ""),
				result = f.k == 1 and "Kill" or Pct(left) or (many and "?" or "Wipe"), won = f.k == 1, unknown = f.k ~= 1 and not left,
				records = { f }, fight = f, pull = n, many = many, set = set,
			}
			items[#items + 1] = item
			if not newest or f.a >= newest.fight.a then newest = item end
		end
		if many then
			local parts = {}
			if kills > 0 then parts[#parts + 1] = Plural(kills, "kill", "kills") end
			if wipes > 0 then parts[#parts + 1] = Plural(wipes, "wipe", "wipes") end
			parts[#parts + 1] = Clock(seconds)
			items[#items + 1] = { key = "pulls:" .. e, label = ("%s, all %d pulls"):format(name, #pulls), text = ("All %d pulls"):format(#pulls),
				textSub = table.concat(parts, ", "), records = pulls, group = true, boss = name, note = note, set = set }
		end
	end
	if raid.trash[1] then
		local l, n = 0, 0
		for _, f in ipairs(raid.trash) do
			l = l + (f.l or 0)
			n = n + (f.np or 0)
		end
		items[#items + 1] = { key = "trash", label = "Trash", text = "Trash", textSub = Plural(n, "pull", "pulls") .. ", " .. Clock(l), records = raid.trash, group = true, set = "raid" }
	end
	if #raid.fights + (raid.trash[1] and 1 or 0) > 1 then
		local all = {}
		for _, f in ipairs(raid.fights) do all[#all + 1] = f end
		for _, f in ipairs(raid.trash) do all[#all + 1] = f end
		items[#items + 1] = { key = "all", label = "Whole raid", text = "Whole raid", textSub = Clock(raid.last - raid.a), records = all, group = true, set = "raid" }
	end
	return items, newest
end

-- The time the numbers cover: a pull whose numbers the game kept hidden adds none, so rates leave it out
local function Length(records)
	local l, all = 0, 0
	for _, f in ipairs(records) do
		all = all + (f.l or 0)
		if Logs.Players(f) > 0 then l = l + (f.l or 0) end
	end
	return math.max(l > 0 and l or all, 1)
end

-- The whole time, hidden pulls and all, for the fight time shown
local function Span(records)
	local l = 0
	for _, f in ipairs(records) do l = l + (f.l or 0) end
	return math.max(l, 1)
end

-- Damage on bosses is over the records that hold it
local function RateOf(item, sum, kind)
	if kind == "bosses" and (sum.bossL or 0) > 0 then return sum.bossL end
	return Length(item.records)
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

-- Healing counted once: the meter's healing already holds the shields. heal adds them only where the
-- record found the meter left them out; a record from before heal has the meter's own.
local function Heal(sum, i)
	local heal = sum.heal and sum.heal[i]
	if heal == nil then heal = sum.v.h[i] end
	return heal or 0
end

-- Raid team roles by name, an off-tank as a tank
local function Placed()
	return Store.Placed and Store.Placed() or {}
end
local function RoleIn(placed, name)
	local role = name and placed[name] and placed[name].role
	return role == "Off-tank" and "Tank" or role
end

-- Healers: placed as one in a raid team, or healing more than their damage
local function Healers(sum)
	local placed = Placed()
	return function(i) return RoleIn(placed, sum.names[i]) == "Healer" or Heal(sum, i) > (sum.v.d[i] or 0) end
end

-- The raid team's role, else a healer by healing more than damage. Nobody is guessed a tank.
local function RoleOf(placed, sum, i)
	local role = RoleIn(placed, sum.names[i])
	if role == "Tank" or role == "Healer" or role == "DPS" then return role end
	return Heal(sum, i) > (sum.v.d[i] or 0) and "Healer" or "DPS"
end

-- One amount per player for a list, biggest first. kind: damage, bosses, healing, taken, dispels or
-- interrupts. keep: which players by index, everyone when nil.
local function Rows(sum, kind, seconds, keep)
	local list, total, top = {}, 0, 0
	for i, name in ipairs(sum.names) do
		local amount, extra
		if kind == "damage" then
			amount = sum.v.d[i] or 0
		elseif kind == "bosses" then
			amount = sum.boss and sum.boss[i] or 0
		elseif kind == "healing" then
			amount, extra = Heal(sum, i), sum.v.b[i] or 0
		elseif kind == "dispels" then
			amount = sum.v.x[i] or 0
		elseif kind == "interrupts" then
			amount = sum.v.i[i] or 0
		else
			amount, extra = sum.v.t[i] or 0, sum.v.v[i] or 0
		end
		if amount > 0 and (not keep or keep(i)) then
			list[#list + 1] = { index = i, who = name, class = sum.classes[i], amount = amount, extra = extra }
			total = total + amount
			top = math.max(top, amount)
		end
	end
	table.sort(list, function(a, b)
		if a.amount ~= b.amount then return a.amount > b.amount end
		return a.who < b.who
	end)
	local counts = kind == "dispels" or kind == "interrupts"
	for rank, d in ipairs(list) do
		d.rank = rank
		d.ratio = top > 0 and d.amount / top or 0
		d.amountText = counts and Commas(d.amount) or Big(d.amount)
		d.rate = counts and "" or Commas(d.amount / seconds)
		d.avoid = kind == "taken" and d.extra > 0 and Big(d.extra) or ""
		d.pct = total > 0 and ("%.1f%%"):format(d.amount / total * 100) or ""
		local r, g, b = UI.ClassRGB(d.class)
		d.rgb = { r, g, b }
	end
	return list, total
end

-- The switch on the right of a list's strip, saved under the view's name. Bosses needs a record
-- that kept the damage on the boss.
local function Side(view, sum)
	local ui = Ui()
	if view == "damage" then
		if ui.damage == "bosses" and sum.hasBoss then return "bosses" end
		return ui.damage == "enemies" and "enemies" or "all"
	elseif view == "healing" then
		return ui.healing == "healers" and "healers" or "all"
	elseif view == "taken" then
		return ui.taken == "abilities" and "abilities" or "players"
	elseif view == "dispels" then
		return ui.dispels == "interrupts" and "interrupts" or "dispels"
	elseif view == "deaths" then
		return (ui.cut == "3" or ui.cut == "5" or ui.cut == "none") and ui.cut or "auto"
	end
end

-- A player's card shows under Damage, Healing and Taken, its tab the view. A player picked stays
-- while moving to Summary or Players and back.
local CARD_VIEWS = { damage = "tab", healing = "tab", taken = "tab", summary = "keep", players = "keep" }

-- What a meter list counts: the view, or the side of it picked
local function Kind(view, side)
	if view == "damage" then return side == "bosses" and "bosses" or "damage" end
	if view == "dispels" then return side end
	return view
end

-- The game's avoidable mark has never been set on Forever, so what shows it waits for a record with it
local function Avoidable(sum)
	for i = 1, #sum.names do
		if (sum.v.v[i] or 0) > 0 then return true end
	end
	return false
end

-- The page's chat report: what the view shows, its top five, the deaths or the reasons
local Reasons, KillNotes, Plain, OneShot, RecapTip

local function Report()
	if not current or not current.item then return end
	local channel = IsInRaid and IsInRaid() and "RAID" or (IsInGroup and IsInGroup() and "PARTY") or nil
	local lock = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
	if lock and lock() then return ns.Print("Chat is locked during a boss fight. Report after it.") end
	local item, sum, view = current.item, current.sum, View()
	if not sum.names[1] then return ns.Print("Nothing to report here.") end
	local head = item.fight and (item.label .. " (" .. (item.fight.k == 1 and "kill " or ("wipe" .. WipeAt(item.fight) .. ", ")) .. Clock(item.fight.l) .. ")") or item.label
	local parts, drill, side = {}, current.player, Side(view, sum)
	-- Each death that counts, at most five: those after the cutoff are left out on a wipe
	local cut = item.fight and item.fight.k == 0 and WipeCut(item.fight, sum.deaths, #sum.names) or nil
	local function Counted(i, most) return i <= most and (not cut or i <= cut) end
	if view == "deaths" and current.death then
		-- A pinned death: its hits, oldest first, and how it came about
		local d = sum.deaths[current.death]
		for i = #d.hits, 1, -1 do
			local h = d.hits[i]
			if not Before(d, h) then
				parts[#parts + 1] = ("%s %s%s"):format(Cause(h), Commas(h.amount), i == 1 and (h.over > 0 and (" (" .. Commas(h.over) .. " overkill)") or " (killing blow)") or "")
			end
		end
		local fall = Fall(d)
		local how = fall and fall.known and not fall.lower and fall.from and ((fall.n == 1 and ", one hit from %d%%" or ", from %d%% in %.1f s"):format(fall.from, fall.secs)) or ""
		head = ("%s died at %s%s, %s"):format(sum.names[d.player] or "?", DiedAt(item, d), how, head)
		if not parts[1] then parts[1] = "the game kept the last hits hidden" end
	elseif drill and view == "taken" and not Avoidable(sum) then
		-- Damage taken is kept as one total for each player
		local taken = sum.v.t[drill] or 0
		parts[1] = ("%s, %s per second"):format(Big(taken), Commas(taken / Length(item.records)))
		head = ("%s, damage taken, %s"):format(sum.names[drill] or "?", head)
	elseif drill and (view == "damage" or view == "healing" or view == "taken") then
		local key = view == "damage" and "d" or view == "healing" and "h" or "v"
		local list = {}
		for _, sp in ipairs(sum.spells[key] and sum.spells[key][drill] or {}) do list[#list + 1] = { Spell(sp.id), sp.amount } end
		-- Shields are among the healing spells already, unless the record found the meter left them out
		local apart = view == "healing" and Heal(sum, drill) - (sum.v.h[drill] or 0) or 0
		if apart > 0 then list[#list + 1] = { "Absorbs", apart } end
		table.sort(list, function(a, b) return a[2] > b[2] end)
		for i, sp in ipairs(list) do
			if i > 5 then break end
			parts[#parts + 1] = ("%s %s"):format(sp[1], Big(sp[2]))
		end
		head = ("%s, %s, %s"):format(sum.names[drill] or "?", ({ damage = "damage", healing = "healing", taken = "avoidable damage taken" })[view], head)
	elseif view == "taken" and side == "abilities" then
		for i, t in ipairs(sum.taken) do
			if i > 5 then break end
			parts[#parts + 1] = ("%s %s"):format(Spell(t.id), Big(t.amount))
		end
		head = "Damage taken by ability, " .. head
	elseif view == "damage" and side == "enemies" then
		for i, e in ipairs(sum.enemies) do
			if i > 5 then break end
			parts[#parts + 1] = ("%s %s"):format(e.name, Big(e.amount))
		end
		head = "Damage by enemy, " .. head
	elseif view == "players" then
		local seconds = Length(item.records)
		for _, kind in ipairs({ "damage", "healing" }) do
			local top = {}
			for i, d in ipairs(Rows(sum, kind, seconds)) do
				if i > 3 then break end
				top[i] = d.who .. " " .. d.amountText
			end
			if top[1] then parts[#parts + 1] = (kind == "damage" and "Damage: " or "Healing: ") .. table.concat(top, ", ") .. "." end
		end
		head = "Players, " .. head
	elseif view == "why" then
		local f = item.fight
		if not f then return ns.Print("Pick a boss pull to report why it ended.") end
		local list = f.k == 1 and KillNotes(current.raid, f, sum) or Reasons(current.raid, f, sum)
		for i = 1, math.min(3, #list) do parts[#parts + 1] = Plain(list[i].title) end
		head = (f.k == 1 and "How the kill went, " or "Why we wiped, ") .. head
	elseif view == "summary" then
		local seconds = Length(item.records)
		for _, kind in ipairs({ "damage", "healing" }) do
			local top = {}
			for i, d in ipairs(Rows(sum, kind, seconds)) do
				if i > 3 then break end
				top[i] = d.who .. " " .. d.amountText
			end
			if top[1] then parts[#parts + 1] = (kind == "damage" and "Damage: " or "Healing: ") .. table.concat(top, ", ") .. "." end
		end
		local first = {}
		for i, d in ipairs(sum.deaths) do
			if not Counted(i, 3) then break end
			local blow = BlowText(d)
			first[i] = ("%s %s%s"):format(sum.names[d.player] or "?", item.fight and Clock(d.at) or date("%H:%M", d.clock) or Clock(d.at), blow and (" " .. blow) or "")
		end
		parts[#parts + 1] = first[1] and ("First deaths: " .. table.concat(first, ", ") .. ".") or "Nobody died."
	elseif view == "deaths" then
		for i, d in ipairs(sum.deaths) do
			if not Counted(i, 5) then break end
			local hit, finish = Blow(d)
			parts[#parts + 1] = ("%s %s (%s)"):format(item.fight and Clock(d.at) or date("%H:%M", d.clock) or Clock(d.at), sum.names[d.player] or "?",
				hit and (Cause(hit) .. " " .. Commas(hit.amount) .. (finish and (", finished by " .. Cause(finish)) or "")) or "?")
		end
		head = "Deaths, " .. head
		if not parts[1] then parts[1] = "nobody died" end
	else
		local kind = Kind(view, side)
		local list = Rows(sum, kind, RateOf(item, sum, kind), side == "healers" and Healers(sum) or nil)
		for i, d in ipairs(list) do
			if i > 5 then break end
			parts[#parts + 1] = ("%d. %s %s"):format(i, d.who, d.amountText)
		end
		head = (({ damage = "Damage", bosses = "Damage to bosses", healing = "Healing", taken = "Damage taken", dispels = "Dispels", interrupts = "Interrupts" })[kind] or kind) .. ", " .. head
	end
	if not parts[1] then return ns.Print("Nothing to report here.") end
	-- Whole sentences follow each other; names and numbers make a list
	local sentences = view == "why" or view == "players" or view == "summary"
	local lines, line = {}, head .. (view == "summary" and "." or ":")
	for _, p in ipairs(parts) do
		if #line + #p + 2 > 250 then
			lines[#lines + 1] = line
			line = p
		else
			line = line .. ((line:sub(-1) == ":" or sentences) and " " or ", ") .. p
		end
	end
	lines[#lines + 1] = line
	local say = C_ChatInfo and C_ChatInfo.SendChatMessage or SendChatMessage
	for _, text in ipairs(lines) do
		if channel and type(say) == "function" then pcall(say, text, channel) else ns.Print(text) end
	end
end

-- An officer deletes what the page shows: a pull, the trash or the whole raid, for the whole guild
local function DeleteShown()
	if not current or not current.item or not Logs.CanDelete() then return end
	local item, raid = current.item, current.raid
	local what, detail
	if item.fight then
		what = item.label .. (item.many and (" pull " .. item.pull) or "")
		detail = "It goes from every guildmate's addon. This cannot be undone."
	elseif item.boss then
		what = ("all %d pulls of %s"):format(#item.records, item.boss)
		detail = "They go from every guildmate's addon. The other bosses and the trash stay. This cannot be undone."
	elseif item.key == "trash" then
		what = "the trash of " .. (raid.name or raid.z)
		detail = "It goes from every guildmate's addon. The boss pulls stay. This cannot be undone."
	else
		what = "the whole raid log"
		detail = ("%s: %d boss %s and the trash go from every guildmate's addon. This cannot be undone."):format(RaidTitle(raid), #raid.fights, #raid.fights == 1 and "pull" or "pulls")
	end
	UI.Confirm(("Delete %s?"):format(what), detail, "Delete", function()
		-- A raid's id is its first record's: the page follows a record that stays
		local going, stays = {}, nil
		for _, f in ipairs(item.records) do going[f] = true end
		for _, list in ipairs({ raid.fights, raid.trash }) do
			for _, f in ipairs(list) do
				if not going[f] and not stays then stays = f end
			end
		end
		local gone = Logs.Delete(item.records)
		state.fight, state.player = nil, nil
		if stays then state.pick, state.raid = stays, nil end
		if gone > 0 then ns.Print(("Deleted %s for the whole guild."):format(what)) end
		UI.Refresh()
	end)
end

-- Summary: a plain account of the pull, and what to look at
-- Deaths by what they are put down to; deaths whose last hits the game kept hidden are counted apart
local function SpellCounts(deaths, upto)
	local by, order, unknown = {}, {}, 0
	for i, d in ipairs(deaths) do
		if upto and i > upto then break end
		local hit = Blow(d)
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

-- One hint for a wipe, from plain rules. What killed whom is told under Why we wiped.
local function WipeHint(raid, f, sum)
	local cut = WipeCut(f, sum.deaths, #sum.names) or #sum.deaths
	local deaths = sum.deaths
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
			local hit = Blow(deaths[i])
			if hit and (hit.avoid or hit.deadly) then avoid = avoid + 1 end
		end
		if avoid > 0 and avoid * 2 >= early then
			hint = ("Mechanics: %d of the first %d deaths were to damage the game marks avoidable."):format(avoid, early)
		elseif order[1] and by[order[1]] * 2 >= early and early > 1 then
			hint = ("Mechanics: %d of the first %d deaths were to %s."):format(by[order[1]], early, KeyName(order[1]))
		end
	end
	return hint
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

-- The summary's panels: a heading that opens its view, with the total on its right, then five rows.
-- A spot is { key, x, width, align, colour }; the icon spot draws a spell's icon.
local PANEL_W, PANEL_ROW, PANEL_ROWS = math.floor((PANE_W - 20) / 2), 20, 5
-- Names take what the figures leave
local METER_SPOTS = { { "rank", 0, 16, "RIGHT", C.muted }, { "icon", 0, 16 }, { "who", 22, PANEL_W - 134 }, { "amount", PANEL_W - 106, 54, "RIGHT" },
	{ "rate", PANEL_W - 46, 46, "RIGHT", C.sec } }
local DEATH_SPOTS = { { "time", 0, 50, "LEFT", C.muted }, { "who", 56, 90 + math.floor((PANEL_W - 266) / 2) } }
DEATH_SPOTS[3] = { "blow", 62 + DEATH_SPOTS[2][3], PANEL_W - 62 - DEATH_SPOTS[2][3], "LEFT", C.sec }

local function PanelTip(row)
	local d = row.data
	if not d then return end
	if d.death then return RecapTip(row) end
	if not (d.spell or d.tip) then return end
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	if d.spell then
		if not pcall(GameTooltip.SetHyperlink, GameTooltip, "spell:" .. d.spell) then GameTooltip:SetText(Spell(d.spell)) end
		if d.tip then GameTooltip:AddLine(d.tip, C.muted[1], C.muted[2], C.muted[3]) end
	elseif d.title then
		local c = d.rgb or C.text
		GameTooltip:SetText(d.title, c[1], c[2], c[3])
		GameTooltip:AddLine(d.tip, C.muted[1], C.muted[2], C.muted[3])
	else
		GameTooltip:SetText(d.tip, 1, 1, 1)
	end
	GameTooltip:Show()
end

local function Panel(parent, x, y, spots)
	local p = CreateFrame("Frame", nil, parent)
	p:SetSize(PANEL_W, 18 + PANEL_ROWS * PANEL_ROW)
	p:SetPoint("TOPLEFT", x, -y)
	p.head = CreateFrame("Button", nil, p)
	p.head:SetSize(PANEL_W, 18)
	p.head:SetPoint("TOPLEFT", 0, 0)
	p.title = UI.Text(p.head, "bold", C.accent)
	p.title:SetPoint("LEFT", 0, 0)
	p.total = UI.Text(p.head, "small", C.sec)
	p.total:SetPoint("RIGHT", 0, 0)
	p.total:SetJustifyH("RIGHT")
	local rule = UI.Line(p.head)
	rule:SetHeight(1)
	rule:SetPoint("BOTTOMLEFT", 0, 0)
	rule:SetPoint("BOTTOMRIGHT", 0, 0)
	local lit = p.head:CreateTexture(nil, "HIGHLIGHT")
	lit:SetAllPoints()
	lit:SetColorTexture(1, 0.85, 0.4, 0.08)
	p.head:SetScript("OnClick", function(self) if self.open then self.open() end end)
	p.head:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(p.title:GetText() or "", 1, 1, 1)
		GameTooltip:AddLine("Click for the whole list.", C.muted[1], C.muted[2], C.muted[3])
		GameTooltip:Show()
	end)
	p.head:SetScript("OnLeave", GameTooltip_Hide)
	p.rows = {}
	for i = 1, PANEL_ROWS do
		local r = CreateFrame("Button", nil, p)
		r:SetSize(PANEL_W, PANEL_ROW)
		r:SetPoint("TOPLEFT", 0, -18 - (i - 1) * PANEL_ROW)
		r.bar = r:CreateTexture(nil, "BACKGROUND")
		r.bar:SetPoint("TOPLEFT", 0, -1)
		r.bar:SetPoint("BOTTOMLEFT", 0, 1)
		r.bar:SetWidth(1)
		local over = r:CreateTexture(nil, "HIGHLIGHT")
		over:SetAllPoints()
		over:SetColorTexture(1, 0.85, 0.4, 0.08)
		r.cells = {}
		for _, spot in ipairs(spots) do
			local key, at, w, align, color = spot[1], spot[2], spot[3], spot[4], spot[5]
			if key == "icon" then
				local tex = r:CreateTexture(nil, "ARTWORK")
				tex:SetSize(w, w)
				tex:SetPoint("LEFT", at, 0)
				tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
				r.cells.icon = tex
			else
				local fs = UI.Text(r, "body", color)
				fs:SetPoint("LEFT", at, 0)
				fs:SetWidth(w)
				fs:SetWordWrap(false)
				fs:SetJustifyH(align or "LEFT")
				r.cells[key] = fs
			end
		end
		-- A row that only says something, as "Nobody died."
		r.note = UI.Text(r, "body", C.muted)
		r.note:SetPoint("LEFT", 0, 0)
		r.note:SetWidth(PANEL_W)
		r.note:SetWordWrap(false)
		r:SetScript("OnEnter", PanelTip)
		r:SetScript("OnLeave", GameTooltip_Hide)
		r:SetScript("OnClick", function(self) if self.data and self.data.open then self.data.open() end end)
		r:Hide()
		p.rows[i] = r
	end
	-- A row: a text for each spot, or a note; rgb and ratio for its bar, late to dim it, open for a click
	function p:Set(heading, total, open, list)
		self.title:SetText(heading)
		self.total:SetText(total or "")
		self.head.open = open
		for i, r in ipairs(self.rows) do
			local d = list[i]
			r.data = d
			if d then
				for key, cell in pairs(r.cells) do
					if key == "icon" then
						cell:SetTexture(d.icon)
						cell:SetShown(d.icon ~= nil)
					else
						cell:SetText(d[key] ~= nil and tostring(d[key]) or "")
					end
				end
				r.note:SetText(d.note or "")
				if d.ratio and d.ratio > 0 and d.rgb then
					r.bar:SetColorTexture(d.rgb[1], d.rgb[2], d.rgb[3], 0.18)
					r.bar:SetWidth(math.max(1, math.floor(PANEL_W * math.min(d.ratio, 1) + 0.5)))
					r.bar:Show()
				else
					r.bar:Hide()
				end
				r:SetAlpha(d.late and 0.45 or 1)
				r:Show()
			else
				r:Hide()
			end
		end
	end
	return p
end

-- A line under the panels. A long one is cut short, so the whole of it is in its tooltip.
local function FootLine(parent, y, color)
	local f = CreateFrame("Frame", nil, parent)
	f:SetSize(PANE_W, 16)
	f:SetPoint("TOPLEFT", 0, -y)
	f:EnableMouse(true)
	f.text = UI.Text(f, "body", color)
	f.text:SetPoint("LEFT", 0, 0)
	f.text:SetWidth(PANE_W)
	f.text:SetWordWrap(false)
	f:SetScript("OnEnter", function(self)
		local text = self.text:GetText()
		local cut = (tonumber((self.text:GetStringWidth())) or 0) > PANE_W
		if not text or text == "" or not (cut or self.tip) then return end
		GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
		GameTooltip:SetText(text, 1, 1, 1, 1, true)
		if self.tip then GameTooltip:AddLine(self.tip, C.sec[1], C.sec[2], C.sec[3], true) end
		GameTooltip:Show()
	end)
	f:SetScript("OnLeave", GameTooltip_Hide)
	return f
end

local function BuildSummary(parent)
	local s = CreateFrame("Frame", nil, parent)
	s:SetPoint("TOPLEFT", 0, -BODY_TOP)
	s:SetSize(PANE_W, BODY_H)
	-- Only for a pull whose numbers were hidden, in place of the rest
	s.text = UI.Text(s, "body", C.sec)
	s.text:SetPoint("TOPLEFT", 0, 0)
	s.text:SetWidth(PANE_W)
	s.text:SetJustifyH("LEFT")
	local tileW = math.floor((PANE_W - 24) / 3)
	s.tiles = { Tile(s, 0, 0, tileW), Tile(s, tileW + 12, 0, tileW), Tile(s, (tileW + 12) * 2, 0, tileW) }
	local panelH = 18 + PANEL_ROWS * PANEL_ROW
	local x2, y2 = PANE_W - PANEL_W, 52 + panelH + 8
	s.damage = Panel(s, 0, 52, METER_SPOTS)
	s.healing = Panel(s, x2, 52, METER_SPOTS)
	s.taken = Panel(s, 0, y2, METER_SPOTS)
	s.deaths = Panel(s, x2, y2, DEATH_SPOTS)
	s.panels = { s.damage, s.healing, s.taken, s.deaths }
	local foot = y2 + panelH + 6
	s.you = FootLine(s, foot, C.text)
	s.team = FootLine(s, foot + 20, C.sec)
	s.team.tip = "Roles come from the raid team plan. Anyone else who healed more than they did damage counts as a healer."
	s.hint = FootLine(s, foot + 40, C.amber)
	return s
end

-- The share of the raid's damage that went into the boss: the damage kept on it, else what the enemy
-- named as the pull took
local function BossShare(f, sum, damage)
	if not f or damage <= 0 then return nil end
	local boss = 0
	if sum.hasBoss and sum.boss then
		for i = 1, #sum.names do boss = boss + (sum.boss[i] or 0) end
	else
		for _, e in ipairs(sum.enemies) do
			if e.name == f.n then boss = e.amount end
		end
	end
	return boss > 0 and math.min(1, boss / damage) or nil
end

local function Ordinal(n)
	local tens = n % 100
	return n .. ((tens >= 11 and tens <= 13) and "th" or ({ "st", "nd", "rd" })[n % 10] or "th")
end

-- "Dispels: Mia Berg 6, Pia Dal 2." with the top three, or "No dispels."
local function Counted(sum, kind, word)
	local top = {}
	for i, d in ipairs(Rows(sum, kind, 1)) do
		if i > 3 then break end
		top[i] = d.who .. " " .. d.amountText
	end
	return top[1] and (word .. ": " .. table.concat(top, ", ") .. ".") or ("No " .. word:lower() .. ".")
end

local function RoleIcon(l, r, t, b)
	return ("|T%s:14:14:0:0:64:64:%d:%d:%d:%d|t"):format(ROLE_ART, l, r, t, b)
end
local TEAM = {
	{ role = "Tank", one = "tank", many = "tanks", icon = RoleIcon(0, 19, 22, 41) },
	{ role = "Healer", one = "healer", many = "healers", icon = RoleIcon(20, 39, 1, 20) },
	{ role = "DPS", one = "damage dealer", many = "damage dealers", icon = RoleIcon(20, 39, 22, 41) },
}

-- Back from a player's card: to the view it was opened from
local function Back()
	if state.back then Ui().view = state.back end
	state.player, state.back = nil, nil
	UI.Refresh()
end

-- A pinned death is known by its pull, its player and its time, so it stays the same death when records
-- come and go and the list moves
local function DeathKey(sum, d)
	return d and { fight = d.fight, name = sum.names[d.player], at = d.at } or nil
end

local function FindDeath(sum, key)
	if type(key) ~= "table" then return nil end
	for i, d in ipairs(sum.deaths) do
		if sum.names[d.player] == key.name and math.abs((d.at or 0) - (key.at or 0)) < 0.5 and (d.fight == key.fight
			or (d.fight and key.fight and (d.fight.id == key.fight.id or Logs.SamePull(d.fight, key.fight)))) then
			return i
		end
	end
end

-- A death's recap in place of the list of deaths. from: the screen to go back to, when not the list.
local function Pin(index, from)
	return function()
		state.death, state.deathOf, state.from = current and DeathKey(current.sum, current.sum.deaths[index]), current and current.item.key, from
		Ui().view, state.player, state.back = "deaths", nil, nil
		UI.Refresh()
	end
end

local function Unpin()
	local from = state.from
	state.death, state.deathOf, state.from = nil, nil, nil
	if from then Ui().view, state.player, state.back = from.view, from.player, from.back end
	UI.Refresh()
end

local function FillSummary(raid, item, sum)
	local s = summary
	local f = item.fight
	local hidden = not sum.names[1]
	s.text:SetShown(hidden)
	for _, part in ipairs({ s.tiles[1], s.tiles[2], s.tiles[3], s.damage, s.healing, s.taken, s.deaths, s.you, s.team, s.hint }) do part:SetShown(not hidden) end
	if hidden then
		s.text:SetText(f and "The game kept this pull's numbers hidden, so only its result and length are known." or "Nothing recorded yet.")
		return
	end
	local seconds = Length(item.records)
	local damage, healing, taken = 0, 0, 0
	for i = 1, #sum.names do
		damage = damage + (sum.v.d[i] or 0)
		healing = healing + Heal(sum, i)
		taken = taken + (sum.v.t[i] or 0)
	end
	local deaths = sum.deaths
	local wipe = f and f.k == 0
	local t1 = s.tiles[1]
	if wipe then
		local best, left = Best(raid, f), Logs.BossLeft(f)
		local phase = Logs.Phase(f.e, left)
		t1.label:SetText("Boss health left")
		t1.value:SetText(Pct(left) or "?")
		t1.value:SetTextColor(C.amber[1], C.amber[2], C.amber[3])
		local note = {}
		if phase then note[#note + 1] = "phase " .. phase end
		if left and best then note[#note + 1] = best >= left - 0.05 and "best pull" or ("best " .. Pct(best)) end
		t1.note:SetText(table.concat(note, ", "))
	else
		t1.label:SetText(f and "Kill time" or "Fight time")
		t1.value:SetText(Clock(f and f.l or Span(item.records)))
		t1.value:SetTextColor(C.good[1], C.good[2], C.good[3])
		t1.note:SetText(item.note or "")
	end
	local t2 = s.tiles[2]
	t2.label:SetText("Deaths")
	t2.value:SetText(tostring(#deaths))
	local dc = deaths[1] and C.bad or C.text
	t2.value:SetTextColor(dc[1], dc[2], dc[3])
	t2.note:SetText(f and (("of %d"):format(#sum.names) .. (deaths[1] and (", first at " .. Clock(deaths[1].at)) or "")) or Plural(#sum.names, "player", "players"))
	local t3 = s.tiles[3]
	t3.label:SetText("Raid DPS")
	t3.value:SetText(Commas(damage / seconds))
	t3.value:SetTextColor(C.text[1], C.text[2], C.text[3])
	local prev, share = f and Previous(raid, f), BossShare(f, sum, damage)
	if prev and RaidDps(prev) > 0 then
		local change = (RaidDps(f) / RaidDps(prev) - 1) * 100
		t3.note:SetText(("%s%d%% on the last pull"):format(change >= 0 and "+" or "", math.floor(change + (change >= 0 and 0.5 or -0.5))))
	else
		t3.note:SetText(share and ("%d%% on %s"):format(math.floor(share * 100 + 0.5), Logs.BossName(f)) or "")
	end

	-- A heading opens its view; a row opens the player's abilities, the ability or the deaths
	local function Open(view, set)
		return function()
			local ui = Ui()
			ui.view = view
			for key, value in pairs(set or {}) do ui[key] = value end
			state.player, state.back = nil, nil
			UI.Refresh()
		end
	end
	local function Player(view, name)
		return function()
			Ui().view, state.player, state.back = view, name, "summary"
			UI.Refresh()
		end
	end
	for _, kind in ipairs({ "damage", "healing" }) do
		local rows = {}
		for i, d in ipairs(Rows(sum, kind, seconds)) do
			if i > PANEL_ROWS then break end
			rows[i] = { rank = i, who = ClassText(d.who, d.class), amount = d.amountText, rate = d.rate, ratio = d.ratio, rgb = d.rgb,
				title = d.who, tip = ("Click for their %s."):format(kind), open = Player(kind, d.who) }
		end
		if not rows[1] then rows[1] = { note = ("No %s recorded."):format(kind) } end
		local total = kind == "damage" and damage or healing
		s[kind]:Set(kind == "damage" and "Damage done" or "Healing", total > 0 and (Big(total) .. ", " .. Commas(total / seconds) .. " per second") or "", Open(kind), rows)
	end
	-- Damage taken by ability, as a share of all of it; by player where no abilities were kept, as on trash
	local rows = {}
	if sum.taken[1] then
		local listed = 0
		for _, t in ipairs(sum.taken) do listed = listed + t.amount end
		local all, top = taken > 0 and taken or listed, sum.taken[1].amount
		local open = Open("taken", { taken = "abilities" })
		for i, t in ipairs(sum.taken) do
			if i > PANEL_ROWS then break end
			local name, icon = Spell(t.id)
			rows[i] = { icon = icon, who = name .. (t.avoid and "  |cffff9933avoidable|r" or ""), amount = Big(t.amount), rate = all > 0 and ("%.1f%%"):format(t.amount / all * 100) or "",
				ratio = top > 0 and t.amount / top or 0, rgb = C.bad, spell = t.id, tip = "Click for damage taken by ability.", open = open }
		end
		s.taken:Set("Damage taken", Big(all), open, rows)
	else
		for i, d in ipairs(Rows(sum, "taken", seconds)) do
			if i > PANEL_ROWS then break end
			rows[i] = { rank = i, who = ClassText(d.who, d.class), amount = d.amountText, rate = d.pct, ratio = d.ratio, rgb = d.rgb,
				title = d.who, tip = "Click for their damage taken.", open = Player("taken", d.who) }
		end
		if not rows[1] then rows[1] = { note = "No damage taken recorded." } end
		s.taken:Set("Damage taken (by player)", taken > 0 and Big(taken) or "", Open("taken", { taken = "players" }), rows)
	end
	-- Deaths after the wipe began are dimmed. All pulls on a boss give each death its pull. A death
	-- opens its recap, and Back comes here again.
	local cut = wipe and WipeCut(f, deaths, #sum.names) or nil
	local pullOf, open = {}, Open("deaths")
	if item.boss then
		for n, r in ipairs(item.records) do pullOf[r] = n end
	end
	rows = {}
	local shown = #deaths > PANEL_ROWS and PANEL_ROWS - 1 or #deaths
	for i = 1, shown do
		local d = deaths[i]
		local at = f and Clock(d.at) or date("%H:%M", d.clock) or Clock(d.at)
		rows[i] = { time = pullOf[d.fight] and ("#%d %s"):format(pullOf[d.fight], Clock(d.at)) or at, who = ClassText(sum.names[d.player] or "?", sum.classes[d.player]),
			blow = BlowText(d) or (MUTED .. "Not known|r"), late = cut ~= nil and i > cut, death = d, at = at, open = Pin(i, { view = "summary" }), hint = "Click for the whole recap." }
	end
	if #deaths > shown then rows[#rows + 1] = { note = ("+%d more"):format(#deaths - shown), tip = "Click for every death.", open = open } end
	if not deaths[1] then rows[1] = { note = "Nobody died." } end
	s.deaths:Set("Deaths", f and ("%d of %d"):format(#deaths, #sum.names) or tostring(#deaths), open, rows)

	-- You: where you stand in your main number, healers by their healing
	local me
	for i, name in ipairs(sum.names) do
		if name == ns.Me() then me = i end
	end
	if me then
		local kind = Healers(sum)(me) and "healing" or "damage"
		local list, mine = Rows(sum, kind, seconds), nil
		for _, d in ipairs(list) do
			if d.index == me then mine = d end
		end
		local text = mine and ("You: %s of %d in %s (%s per second, %s)"):format(Ordinal(mine.rank), #list, kind, mine.rate, mine.pct) or ("You: no %s recorded"):format(kind)
		local died = {}
		for _, d in ipairs(deaths) do
			if d.player == me then died[#died + 1] = d end
		end
		if died[1] and f then
			local blow = BlowText(died[1])
			text = text .. (", died at %s%s"):format(Clock(died[1].at), blow and (" to " .. blow) or "")
				.. (died[3] and (", then " .. (#died - 1) .. " more times") or died[2] and ", then once more" or "")
		elseif died[1] then
			text = text .. ", died " .. (died[2] and (#died .. " times") or "once")
		end
		s.you.text:SetText(text .. ".")
	end
	s.you:SetShown(me ~= nil)
	local placed, counts, parts = Placed(), { Tank = 0, Healer = 0, DPS = 0 }, {}
	for i = 1, #sum.names do
		local role = RoleOf(placed, sum, i)
		counts[role] = counts[role] + 1
	end
	for _, g in ipairs(TEAM) do
		if counts[g.role] > 0 then parts[#parts + 1] = g.icon .. " " .. Plural(counts[g.role], g.one, g.many) end
	end
	s.team.text:SetText(table.concat(parts, ", ") .. ". " .. Counted(sum, "dispels", "Dispels") .. " " .. Counted(sum, "interrupts", "Interrupts"))
	s.hint.text:SetText(wipe and WipeHint(raid, f, sum) or "")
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
	text:SetText("The game saves the combat log here, in a file named by the time it started. The addon turns it on in a guild raid and off a while after the raid group breaks up; raids close together share a file. A log you or another addon started is left alone.")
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
	upload:SetText("To upload, choose this folder in the Warcraft Logs uploader and pick the raid's file. For a live log, choose it before the first pull.")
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

-- A meter row's lines under the name: healing split into heals and shields, and what a click opens
local function MeterTip(row)
	local d = row.data
	if not d or not d.lines or not d.lines[1] then return end
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	GameTooltip:SetText(d.who, d.rgb[1], d.rgb[2], d.rgb[3])
	for _, line in ipairs(d.lines) do GameTooltip:AddLine(line[1], line[2][1], line[2][2], line[2][3], true) end
	GameTooltip:Show()
end

-- avoidable: a column for the game's avoidable damage, for Taken once a record has any
local function BuildMeter(parent, avoidable)
	local cols = {
		{ key = "rank", title = "", w = 20, align = "RIGHT", color = C.muted },
		{ key = "who", title = "Player" },
		{ key = "amountText", title = "Amount", w = 64, align = "RIGHT" },
		{ key = "rate", title = "Per second", w = 70, align = "RIGHT", color = C.sec },
	}
	if avoidable then cols[#cols + 1] = { key = "avoid", title = "Avoidable", w = 64, align = "RIGHT", color = C.amber } end
	cols[#cols + 1] = { key = "pct", title = "%", w = 46, align = "RIGHT", color = C.muted }
	local t = UI.Table(parent, PANE_W, LIST_H, cols, 22, {
		own = true,
		empty = "Nobody did any of this here.",
		build = function(row)
			MeterRow(row)
			row:HookScript("OnEnter", MeterTip)
		end,
		fill = function(row, d)
			row.bar:SetColorTexture(d.rgb[1], d.rgb[2], d.rgb[3], 0.2)
			row.edge:SetColorTexture(d.rgb[1], d.rgb[2], d.rgb[3], 0.9)
			row.bar:SetWidth(math.max(1, (PANE_W - 16) * d.ratio))
			row.cells.who:SetTextColor(d.rgb[1], d.rgb[2], d.rgb[3])
		end,
		-- Their card, and Back comes to this list again
		onClick = function(d, button)
			local view = View()
			if button ~= "RightButton" and CARD_VIEWS[view] == "tab" then
				state.player, state.back = d.who, view
				UI.Refresh()
			end
		end,
	})
	t:SetPoint("TOPLEFT", 0, -LIST_TOP)
	return t
end

-- Players: a row's top three abilities and their share, then the deaths
local function PlayerTip(row)
	local d = row.data
	if not d or d.heading or not current then return end
	local sum, item = current.sum, current.item
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	local r, g, b = UI.ClassRGB(d.class)
	GameTooltip:SetText(d.who, r, g, b)
	local heals = d.open == "healing"
	local total = heals and Heal(sum, d.index) or (sum.v.d[d.index] or 0)
	local own = sum.spells[heals and "h" or "d"]
	own = own and own[d.index] or {}
	if own[1] and total > 0 then
		GameTooltip:AddLine(heals and "Healing" or "Damage", C.accent[1], C.accent[2], C.accent[3])
		for n = 1, math.min(3, #own) do
			GameTooltip:AddDoubleLine(Spell(own[n].id), ("%d%%"):format(math.floor(own[n].amount / total * 100 + 0.5)), C.text[1], C.text[2], C.text[3], C.sec[1], C.sec[2], C.sec[3])
		end
	end
	for n, death in ipairs(d.deaths) do
		if n > 4 then
			GameTooltip:AddLine(("And %d more."):format(#d.deaths - 4), C.muted[1], C.muted[2], C.muted[3])
			break
		end
		local hit, finish = Blow(death)
		local when = item.fight and Clock(death.at) or date("%H:%M", death.clock) or Clock(death.at)
		local where = not item.fight and death.fight and death.fight.e ~= 0 and (" in " .. Logs.BossName(death.fight)) or ""
		GameTooltip:AddLine(hit and ("Died at %s%s to %s (%s)%s"):format(when, where, Cause(hit), Commas(hit.amount), finish and (", finished by " .. Cause(finish)) or "")
			or ("Died at %s%s"):format(when, where), C.bad[1], C.bad[2], C.bad[3])
	end
	GameTooltip:AddLine(("Click for their %s."):format(d.open == "taken" and "damage taken" or d.open), C.muted[1], C.muted[2], C.muted[3])
	GameTooltip:Show()
end

local function BuildPlayers(parent)
	local t = UI.Table(parent, PANE_W, LIST_H, {
		{ key = "who", title = "Player" },
		{ key = "damage", title = "Damage", w = 54, align = "RIGHT" },
		{ key = "dps", title = "DPS", w = 42, align = "RIGHT", color = C.sec },
		{ key = "healing", title = "Healing", w = 54, align = "RIGHT" },
		{ key = "hps", title = "HPS", w = 42, align = "RIGHT", color = C.sec },
		{ key = "taken", title = "Taken", w = 54, align = "RIGHT" },
		{ key = "died", title = "Died", w = 48, align = "RIGHT", color = C.bad },
		{ key = "dispels", title = "Dispels", w = 42, align = "RIGHT", color = C.muted },
	}, 22, {
		own = true,
		empty = "Nobody here yet.",
		build = function(row) row:HookScript("OnEnter", PlayerTip) end,
		fill = function(row, d)
			local r, g, b = UI.ClassRGB(d.class)
			row.cells.who:SetTextColor(r, g, b)
		end,
		selected = function(d) return d.who == ns.Me() end,
		-- Their abilities under the view of their role, and Back comes here again
		onClick = function(d)
			Ui().view, state.player, state.back = d.open, d.who, "players"
			UI.Refresh()
		end,
	})
	t:SetPoint("TOPLEFT", 0, -LIST_TOP)
	return t
end

-- Damage by enemy: the meter's damage each enemy took. Who hit which was never recorded.
local function BuildEnemies(parent)
	local t = UI.Table(parent, PANE_W, LIST_H, {
		{ key = "icon", w = 18, icon = true },
		{ key = "enemy", title = "Enemy" },
		{ key = "amountText", title = "Amount", w = 64, align = "RIGHT" },
		{ key = "rate", title = "Per second", w = 70, align = "RIGHT", color = C.sec },
		{ key = "pct", title = "%", w = 46, align = "RIGHT", color = C.muted },
	}, 22, {
		own = true,
		empty = "No damage by enemy was recorded here.",
		build = MeterRow,
		fill = function(row, d)
			row.cells.icon:SetShown(d.icon ~= nil)
			row.bar:SetColorTexture(C.bad[1], C.bad[2], C.bad[3], 0.16)
			row.edge:SetColorTexture(C.bad[1], C.bad[2], C.bad[3], 0.8)
			row.bar:SetWidth(math.max(1, (PANE_W - 16) * d.ratio))
		end,
	})
	t:SetPoint("TOPLEFT", 0, -LIST_TOP)
	return t
end

local function BuildSpells(parent)
	local t = UI.Table(parent, PANE_W, LIST_H, {
		{ key = "icon", w = 18, icon = true },
		{ key = "spell", title = "Ability" },
		{ key = "amountText", title = "Amount", w = 70, align = "RIGHT" },
		{ key = "pct", title = "%", w = 50, align = "RIGHT", color = C.muted },
	}, 22, { own = true, empty = "No details for this." })
	t:SetPoint("TOPLEFT", 0, -LIST_TOP)
	return t
end

function RecapTip(row)
	local d = row.data
	if not d or not d.death then return end
	local death, names, classes = d.death, current.sum.names, current.sum.classes
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	local r, g, b = UI.ClassRGB(classes[death.player])
	GameTooltip:SetText(names[death.player] or "?", r, g, b)
	GameTooltip:AddLine(("Died at %s%s"):format(d.at, d.where and (" in " .. d.where) or ""), C.muted[1], C.muted[2], C.muted[3])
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
		local hit, finish = Blow(death)
		if finish then
			GameTooltip:AddLine(("Put down to %s (%s), the biggest hit: the killing blow was too small to be the cause."):format(Cause(hit), Commas(hit.amount)), C.amber[1], C.amber[2], C.amber[3], true)
		end
		if kill.avoid then GameTooltip:AddLine("The game marks it avoidable.", C.amber[1], C.amber[2], C.amber[3]) end
	end
	if d.hint then GameTooltip:AddLine(d.hint, C.muted[1], C.muted[2], C.muted[3]) end
	GameTooltip:Show()
end

local function BuildDeaths(parent)
	local t = UI.Table(parent, PANE_W, LIST_H, {
		{ key = "at", title = "Time", w = 56, color = C.muted },
		{ key = "who", title = "Player", w = 104 },
		{ key = "icon", w = 18, icon = true },
		{ key = "spell", title = "Killed by" },
		{ key = "hit", title = "Hit", w = 54, align = "RIGHT" },
		{ key = "over", title = "Over", w = 44, align = "RIGHT", color = C.sec },
		{ key = "taken", title = "Taken", w = 54, align = "RIGHT", color = C.sec },
	}, 24, {
		own = true,
		empty = "Nobody died.",
		build = function(row) row:HookScript("OnEnter", RecapTip) end,
		fill = function(row, d)
			row:SetAlpha(d.late and 0.45 or 1)
			local r, g, b = UI.ClassRGB(d.class)
			row.cells.who:SetTextColor(r, g, b)
		end,
		onClick = function(d, button)
			if button == "RightButton" or not current then return end
			state.death, state.deathOf, state.from = DeathKey(current.sum, current.sum.deaths[d.index]), current.item.key, nil
			UI.Refresh()
		end,
	})
	t:SetPoint("TOPLEFT", 0, -LIST_TOP)
	return t
end

-- Why we wiped: the pull's deaths along its length, what stands out, and every pull on the boss
local MARKS, MARK_ROWS, AXIS = 60, 4, 66
-- A mark and the room it takes: drawn 5 by 10, a slot 6 wide and 12 high
local MARK_W, MARK_H, SLOT, ROW_H = 5, 10, 6, 12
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
	return RoleIn(Placed(), name)
end

function Plain(text)
	return (tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- The raid guide's word on a cause: the ability's own line, else a role tip that names it
local GUIDE_FIELDS = { { "ab" }, { "tk", "tanks" }, { "hl", "healers" }, { "dp", "DPS" } }
local function Escape(text)
	return (text:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%1"))
end
-- enc: the fight's encounter id, as four Hyjal fights are named otherwise than their boss
local function GuideLine(boss, word, enc)
	if not ns.Guide or not boss or type(word) ~= "string" or #word < 4 then return nil end
	boss = ns.Guide.BossName(enc, boss)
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
	-- With no cutoff every death counts, and the wipe has no moment it began
	cut = cut or #deaths
	local early = math.min(cut, #deaths)
	local began = base and deaths[base] and deaths[base].at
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
				local hit = Blow(deaths[i])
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
		local detail = GuideLine(f.n, word, f.e)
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
			local hit = Blow(deaths[i])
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
				local hit = Blow(deaths[i])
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
		local r = Add(85, key and icon or ICONS.again, title, GuideLine(f.n, word, f.e) or "One moment took a big part of the raid. Point at the marks above.", type(key) == "number" and key or nil)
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
			local hit = Blow(deaths[i])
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
				GuideLine(f.n, side.word, f.e) or "")
			r.kind, r.spells, r.counts = "side", side.spells, counts
		end
	end
	local first = deaths[1]
	if first and first.hits[1] and not Tanking(f, sum, first) then
		local p = first.player
		local hit, finish = Blow(first)
		local _, deathIcon = Cause(hit)
		Add(50, deathIcon, ("First death: %s %s %s at %s%s."):format(ClassText(sum.names[p] or "?", sum.classes[p]), not finish and OneShot(hit) and "one-shot by" or "died to", HitText(hit), Clock(first.at),
			finish and (", finished by " .. Cause(finish)) or ""),
			GuideLine(f.n, GuideWord(hit, f.n), f.e) or (hit.hp and ("From %d%% health%s."):format(hit.hp, hit.over > 0 and (", " .. Commas(hit.over) .. " overkill") or "") or ""), type(hit.spell) == "number" and hit.spell > 0 and hit.spell or nil)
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
		local hit = Blow(deaths[i])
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
				for i = 1, math.min(n or #list, #list) do named[o.names[list[i].player] or "?"] = true end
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
		Add(62, ICONS.clock, ("Every pull on %s so far ended in phase %d."):format(Logs.BossName(f), wall), GuideLine(f.n, "phase " .. wall, f.e) or "That phase is the one to work on.")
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
		out[#out + 1] = { icon = icon, title = ("%s killed %d."):format(name, by[order[i]]), detail = not melee and GuideLine(f.n, name, f.e) or "", spell = type(order[i]) == "number" and order[i] or nil }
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
		-- A line about one pull opens it
		row:SetScript("OnClick", function(self)
			local f = self.data and self.data.fight
			if not f then return end
			state.fight, state.player, state.pick = f.id, nil, f
			UI.Refresh()
		end)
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
	-- all: every pull alike, none of them the one shown
	function p:Set(raid, f, all)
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
		self.head:SetText(date("%d %b", raid.a) == date("%d %b", ns.Now()) and (Logs.BossName(f) .. " tonight") or (Logs.BossName(f) .. " in this raid"))
		self.note:SetText(killN and ("Killed on pull %d."):format(killN) or best and ("Best: pull %d, %s left."):format(bestN, Pct(best)) or "")
		for i, b in ipairs(self.bars) do
			local other = list[first + i - 1]
			if other then
				local on = not all and (other.id == f.id or Logs.SamePull(other, f))
				local lit = on or all
				local left = Logs.BossLeft(other)
				local h = other.k == 1 and BAR_H or left and math.max(2, math.floor((100 - left) / 100 * BAR_H + 0.5)) or 2
				local c = other.k == 1 and C.good or left and C.amber or C.muted
				b:ClearAllPoints()
				b:SetPoint("TOPLEFT", (i - 1) * (barW + gap), -BAR_TOP + 12)
				b:SetSize(barW, BAR_H + 26)
				b.fill:SetHeight(h)
				b.fill:SetColorTexture(c[1], c[2], c[3], lit and 0.95 or 0.45)
				b.cap:SetColorTexture(math.min(1, c[1] + 0.25), math.min(1, c[2] + 0.25), math.min(1, c[3] + 0.25), lit and 1 or 0.55)
				b.mark:SetShown(on)
				b.label:SetText(tostring(first + i - 1))
				local lc = lit and C.text or C.muted
				b.label:SetTextColor(lc[1], lc[2], lc[3])
				b.value:SetText((n <= 12 or on) and (other.k == 1 and "Kill" or Pct(left) or "?") or "")
				local vc = lit and C.text or C.sec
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
	s:SetSize(PANE_W, BODY_H)
	s.timeline = BuildTimeline(s, PANE_W)
	s.timeline:SetPoint("TOPLEFT", 0, 0)
	s.reasons = BuildReasons(s, PANE_W, 4)
	s.pulls = BuildPulls(s, PANE_W)
	-- Trash and the whole raid: each boss, its pulls and what killed the most
	s.bosses = Box(s, 0, 0, PANE_W, 20 + 12 * 28, "Each boss in this raid", 12)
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
			by[f.e] = { name = Logs.BossName(f), pulls = 0, kills = 0, best = nil, last = f, killers = {} }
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
			for i = 1, math.min(cut or #list, #list) do
				local hit = Blow(list[i])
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
	if not f and item.boss then
		-- All pulls on a boss: how close each got, and what ended the last few
		w.timeline:Hide()
		w.bosses:Hide()
		w.text:Hide()
		w.pulls:ClearAllPoints()
		w.pulls:SetPoint("TOPLEFT", 0, 0)
		w.pulls:Set(raid, item.records[#item.records], true)
		w.pulls:Show()
		local list = {}
		for n = math.max(1, #item.records - #w.reasons.rows + 1), #item.records do
			local p = item.records[n]
			local o = Logs.Open(p)
			local top = o.names[1] and p.k ~= 1 and Reasons(raid, p, o)[1]
			list[#list + 1] = {
				icon = p.k == 1 and ICONS.kill or top and top.icon or ICONS.none, fight = p,
				title = ("Pull %d: %s"):format(n, p.k == 1 and ("killed in " .. Clock(p.l)) or ("wipe" .. WipeAt(p) .. " after " .. Clock(p.l))),
				detail = not o.names[1] and "The game kept its numbers hidden." or p.k == 1 and KillNotes(raid, p, o)[1].detail or top and Plain(top.title) or "",
			}
		end
		w.reasons.head:SetText(#item.records > #list and ("The last %d pulls"):format(#list) or "Each pull")
		w.reasons.note:SetText("Click one to see it.")
		w.reasons:ClearAllPoints()
		w.reasons:SetPoint("TOPLEFT", 0, -(BAR_TOP + BAR_H + 26))
		w.reasons:Set(list)
		w.reasons:Show()
		return
	end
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
		if cut and deaths[cut] then
			note = ("From the first %d deaths, up to %s."):format(cut, Clock(deaths[cut].at))
		elseif deaths[2] then
			note = ("From all %d deaths."):format(#deaths)
		end
	end
	w.reasons.note:SetText(note)
	w.reasons:Set(list)
	local shown = math.min(#list, #w.reasons.rows)
	w.pulls:ClearAllPoints()
	w.pulls:SetPoint("TOPLEFT", 0, -((hidden and 0 or AXIS + 24) + 18 + shown * 39 + 10))
	w.pulls:Set(raid, f)
end

-- Players: every number for every player, by role. Each role is sorted by its own number.
local GROUPS = {
	{ role = "Tank", title = "Tanks", open = "taken", word = "taken" },
	{ role = "Healer", title = "Healers", open = "healing", word = "healing" },
	{ role = "DPS", title = "Damage dealers", open = "damage", word = "damage" },
}

local function FillPlayers(item, sum, hidden)
	local seconds, placed = Length(item.records), Placed()
	local deaths = {}
	for _, d in ipairs(sum.deaths) do
		if d.player then
			deaths[d.player] = deaths[d.player] or {}
			table.insert(deaths[d.player], d)
		end
	end
	local by, damage, healing, taken = { Tank = {}, Healer = {}, DPS = {} }, 0, 0, 0
	for i, name in ipairs(sum.names) do
		local d, h, t, x = sum.v.d[i] or 0, Heal(sum, i), sum.v.t[i] or 0, sum.v.x[i] or 0
		damage, healing, taken = damage + d, healing + h, taken + t
		local role = RoleOf(placed, sum, i)
		-- A second death in a pull means a resurrection came between
		local mine, died = deaths[i] or {}, ""
		if mine[1] then died = item.fight and (Clock(mine[1].at) .. (mine[2] and (" +" .. (#mine - 1)) or "")) or tostring(#mine) end
		table.insert(by[role], {
			who = name, class = sum.classes[i], index = i, deaths = mine, main = role == "Tank" and t or role == "Healer" and h or d,
			damage = d > 0 and Big(d) or "", dps = d > 0 and Commas(d / seconds) or "", healing = h > 0 and Big(h) or "", hps = h > 0 and Commas(h / seconds) or "",
			taken = t > 0 and Big(t) or "", died = died, dispels = x > 0 and Commas(x) or "",
		})
	end
	local list = {}
	for _, g in ipairs(GROUPS) do
		local rows, total = by[g.role], 0
		table.sort(rows, function(a, b)
			if a.main ~= b.main then return a.main > b.main end
			return a.who < b.who
		end)
		for _, r in ipairs(rows) do
			r.open = g.open
			total = total + r.main
		end
		if rows[1] then
			list[#list + 1] = { heading = ("%s (%d)"):format(g.title, #rows), headingNote = Big(total) .. " " .. g.word }
			for _, r in ipairs(rows) do list[#list + 1] = r end
		end
	end
	players.empty:SetText(hidden and "The game kept this pull's numbers hidden." or "Nobody here yet.")
	players:SetData(list)
	players:Show()
	local n, dead = #sum.names, #sum.deaths
	strip.text:SetText(n == 0 and "" or ("%d %s: %s damage (%s per second), %s healing, %s taken, %s."):format(n, n == 1 and "player" or "players",
		Big(damage), Commas(damage / seconds), Big(healing), Big(taken), dead == 1 and "1 death" or (dead .. " deaths")))
end

-- Damage by enemy, with a skull for the boss: the enemy named as the pull is. Old records have it too.
local function FillEnemies(item, sum, hidden)
	local seconds, raid, bosses = Length(item.records), 0, {}
	for i = 1, #sum.names do raid = raid + (sum.v.d[i] or 0) end
	for _, f in ipairs(item.records) do
		if f.e ~= 0 and f.n then bosses[f.n] = true end
	end
	local list, top = {}, sum.enemies[1] and sum.enemies[1].amount or 0
	for _, e in ipairs(sum.enemies) do
		list[#list + 1] = { icon = (bosses[e.name] or (sum.bosses and sum.bosses[e.name])) and SKULL or nil, enemy = e.name, amountText = Big(e.amount), rate = Commas(e.amount / seconds),
			pct = raid > 0 and ("%.1f%%"):format(e.amount / raid * 100) or "", ratio = top > 0 and e.amount / top or 0 }
	end
	enemyList.empty:SetText(hidden and "The game kept this pull's numbers hidden." or "No damage by enemy was recorded here.")
	enemyList:SetData(list)
	enemyList:Show()
	strip.text:SetText(list[1] and raid > 0 and ("Each enemy's share of the raid's %s damage."):format(Big(raid)) or "")
end

-- The player card: who they are, four tiles, a line or three, then their abilities on the tab picked
local BuildCard, FillCard
do
	local CARD_TILE_W, CARD_LINES_Y, CARD_TABLE_Y = math.floor((PANE_W - 36) / 4), 56, 108
	local TEAM_OF = {}
	for _, g in ipairs(TEAM) do TEAM_OF[g.role] = g end

	local function ClassName(class)
		if not class then return nil end
		return LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class] or (class:sub(1, 1) .. class:sub(2):lower())
	end

	local function CardTile(parent, x)
		local t = CreateFrame("Frame", nil, parent)
		t:SetSize(CARD_TILE_W, 48)
		t:SetPoint("TOPLEFT", x, 0)
		t.label = UI.Text(t, "small", C.muted)
		t.label:SetPoint("TOPLEFT", 0, -2)
		t.value = UI.Text(t, "title", C.text)
		t.value:SetPoint("TOPLEFT", 0, -16)
		t.note = UI.Text(t, "small", C.muted)
		t.note:SetPoint("TOPLEFT", 0, -36)
		for _, text in ipairs({ t.label, t.value, t.note }) do
			text:SetWidth(CARD_TILE_W)
			text:SetWordWrap(false)
		end
		return t
	end

	function BuildCard(parent)
		local c = CreateFrame("Frame", nil, parent)
		c:SetPoint("TOPLEFT", 0, -LIST_TOP)
		c:SetSize(PANE_W, LIST_H)
		c:EnableMouse(true)
		c:SetScript("OnMouseUp", function(_, button) if button == "RightButton" then Back() end end)
		c.tiles = {}
		for i = 1, 4 do c.tiles[i] = CardTile(c, (i - 1) * (CARD_TILE_W + 12)) end
		-- The death line shows the recap and opens it; the others give their whole text when cut short
		c.lines = {}
		for i = 1, 3 do
			local line = FootLine(c, CARD_LINES_Y + (i - 1) * 16, C.sec)
			local plain = line:GetScript("OnEnter")
			line:SetScript("OnEnter", function(self)
				if self.data and self.data.death then return RecapTip(self) end
				plain(self)
			end)
			line:SetScript("OnMouseUp", function(self, button)
				if button == "RightButton" then return Back() end
				if self.open then self.open() end
			end)
			c.lines[i] = line
		end
		c.abilities = UI.Table(c, PANE_W, LIST_H - CARD_TABLE_Y, {
			{ key = "icon", w = 18, icon = true },
			{ key = "spell", title = "Ability" },
			{ key = "amountText", title = "Amount", w = 64, align = "RIGHT" },
			{ key = "rate", title = "Per second", w = 64, align = "RIGHT", color = C.sec },
			{ key = "pct", title = "%", w = 46, align = "RIGHT", color = C.muted },
		}, 22, {
			own = true,
			empty = "No ability details for this player here.",
			onClick = function(_, button) if button == "RightButton" then Back() end end,
		})
		c.abilities:SetPoint("TOPLEFT", 0, -CARD_TABLE_Y)
		c:Hide()
		return c
	end

	-- One player on the tab picked: damage, healing or taken
	function FillCard(raid, item, sum, view, i)
		local c, f = card, item.fight
		local seconds, placed = Length(item.records), Placed()
		local name, class = sum.names[i] or "?", sum.classes[i]
		local damage, healing, taken = sum.v.d[i] or 0, Heal(sum, i), sum.v.t[i] or 0
		-- Their place among those of the same role, by the role's own number as in Players
		local role = RoleOf(placed, sum, i)
		local function Main(j)
			local r = RoleOf(placed, sum, j)
			return r == "Tank" and (sum.v.t[j] or 0) or r == "Healer" and Heal(sum, j) or (sum.v.d[j] or 0)
		end
		local rank, of, mine = 1, 0, Main(i)
		for j, other in ipairs(sum.names) do
			if RoleOf(placed, sum, j) == role then
				of = of + 1
				local m = Main(j)
				if j ~= i and (m > mine or (m == mine and other < name)) then rank = rank + 1 end
			end
		end
		local g = TEAM_OF[role]
		local who = {}
		who[#who + 1] = ClassName(class)
		-- The raid team's plan is the only word on roles: the game does not tell an addon a spec
		who[#who + 1] = (RoleIn(placed, name) == role and "planned " or "") .. g.one
		who[#who + 1] = ("%s of %d %s"):format(Ordinal(rank), of, of == 1 and g.one or g.many)
		strip.text:SetText(ClassText(name, class))
		strip.sub:SetText(table.concat(who, ", "))

		local tiles = c.tiles
		local function Set(tile, label, value, note, color, lit)
			tile.label:SetText(label)
			tile.value:SetText(value)
			tile.note:SetText(note or "")
			local vc, lc = color or C.text, lit and C.accent or C.muted
			tile.value:SetTextColor(vc[1], vc[2], vc[3])
			tile.label:SetTextColor(lc[1], lc[2], lc[3])
		end
		Set(tiles[1], "Damage", Big(damage), damage > 0 and (Commas(damage / seconds) .. " per second"), nil, view == "damage")
		Set(tiles[2], "Healing", Big(healing), healing > 0 and (Commas(healing / seconds) .. " per second"), nil, view == "healing")
		local above = 0
		for j = 1, #sum.names do
			if (sum.v.t[j] or 0) > taken then above = above + 1 end
		end
		Set(tiles[3], "Damage taken", Big(taken), taken > 0 and ((above == 0 and "the most" or (Ordinal(above + 1) .. " most")) .. " of " .. #sum.names), nil, view == "taken")
		local died = {}
		for n, d in ipairs(sum.deaths) do
			if d.player == i then died[#died + 1] = { death = d, index = n } end
		end
		if f then
			local first = died[1] and died[1].death
			if first then
				-- The tile has room for the cause alone; the death line below says what finished them
				local hit = Blow(first)
				Set(tiles[4], "Died", Clock(first.at) .. (died[2] and (" +" .. (#died - 1)) or ""), hit and Cause(hit) or "Not known", C.bad)
			else
				Set(tiles[4], "Died", "Alive", nil, C.good)
			end
		else
			local count, most, key = {}, 0, nil
			for _, x in ipairs(died) do
				local hit = Blow(x.death)
				if hit then
					local k = KeyOf(hit)
					count[k] = (count[k] or 0) + 1
					if count[k] > most then most, key = count[k], k end
				end
			end
			Set(tiles[4], "Deaths", tostring(#died), key and ("most to " .. KeyName(key)), died[1] and C.bad or C.text)
		end

		-- The lines: a word for their role, their death, and their figure on each pull of this boss
		local lines = {}
		local onRecords = sum.bossD and sum.bossD[i] or damage
		if role == "DPS" and sum.hasBoss and onRecords > 0 then
			local into = f and Logs.BossName(f) or item.boss or "bosses"
			lines[#lines + 1] = { text = ("%d%% of their damage went into %s."):format(math.floor((sum.boss[i] or 0) / onRecords * 100 + 0.5), into) }
		elseif role == "Healer" and (sum.v.b[i] or 0) > 0 and healing > 0 then
			local shields = sum.v.b[i]
			lines[#lines + 1] = { text = ("%s of their healing was shields (%d%%)."):format(Big(shields), math.floor(math.min(1, shields / healing) * 100 + 0.5)) }
		elseif role == "Tank" and taken > 0 then
			local all = 0
			for j = 1, #sum.names do all = all + (sum.v.t[j] or 0) end
			lines[#lines + 1] = { text = ("They took %d%% of the damage the raid took."):format(math.floor(taken / all * 100 + 0.5)) }
		end
		if died[1] then
			local first, text, at = died[1].death, nil, nil
			if f then
				local hit, finish = Blow(first)
				at = Clock(first.at)
				text = "Died at " .. at
				if hit then
					local from = (hit.src or "") ~= "" and not hit.world and (" from " .. hit.src) or ""
					text = text .. " to " .. Cause(hit) .. from .. " (" .. Commas(hit.amount) .. (hit.over > 0 and (", " .. Commas(hit.over) .. " overkill") or "") .. ")"
						.. (finish and (", finished by " .. Cause(finish)) or "")
				end
				local again = {}
				for n = 2, #died do again[#again + 1] = Clock(died[n].death.at) end
				if again[1] then text = text .. "; died again at " .. table.concat(again, ", ") end
			else
				at = DiedAt(item, first) .. (not item.boss and first.fight and first.fight.e ~= 0 and (" in " .. Logs.BossName(first.fight)) or "")
				local blow = BlowText(first)
				text = ("Died %s, first at %s%s"):format(#died == 1 and "once" or (#died .. " times"), at, blow and (" to " .. blow) or "")
			end
			lines[#lines + 1] = { text = text .. ".", death = first, at = at, index = died[1].index, hint = "Click for the whole recap." }
		end
		local e = f and f.e or item.boss and item.records[1] and item.records[1].e
		if e and e ~= 0 then
			local pulls = {}
			for _, p in ipairs(raid.fights) do
				if p.e == e then pulls[#pulls + 1] = p end
			end
			if #pulls > 1 then
				local rates, best, bestN = {}, nil, nil
				for n, p in ipairs(pulls) do
					local o, j = Logs.Open(p), nil
					for k, other in ipairs(o.names) do
						if other == name then j = k end
					end
					if j then
						local amount = view == "damage" and (o.v.d[j] or 0) or view == "healing" and Heal(o, j) or (o.v.t[j] or 0)
						rates[n] = amount / math.max(p.l or 1, 1)
						-- Less damage taken is not plainly better, so Taken marks no best
						if view ~= "taken" and rates[n] > 0 and (not best or rates[n] > best) then best, bestN = rates[n], n end
					end
				end
				local parts = {}
				for n, p in ipairs(pulls) do
					local text = rates[n] and Commas(rates[n]) or "-"
					if n == bestN then
						text = "|cffffd100" .. text .. "|r"
					elseif f and p.id == f.id then
						text = "|cffffffff" .. text .. "|r"
					end
					parts[n] = text
				end
				local tonight = date("%d %b", raid.a) == date("%d %b", ns.Now())
				lines[#lines + 1] = { text = ("%s: %s %s per second%s."):format(tonight and "This boss tonight" or "This boss in this raid", table.concat(parts, " / "),
					view == "damage" and "damage" or view == "healing" and "healing" or "damage taken", bestN and (", best on pull " .. bestN) or ""),
					tip = "One figure for each pull, oldest first. A dash: not in that pull." }
			end
		end
		for n, line in ipairs(c.lines) do
			local d = lines[n]
			line.data, line.tip, line.open = d, d and d.tip, nil
			if d then
				line:ClearAllPoints()
				line:SetPoint("TOPLEFT", 0, -(CARD_LINES_Y + (n - 1) * 16))
				line.text:SetText(d.text)
				-- Back from the recap comes to this card again
				if d.death then line.open = Pin(d.index, { view = view, player = name, back = state.back }) end
			end
			line:SetShown(d ~= nil)
		end

		-- Their abilities. Healing is counted once: a shield is one of the healing spells already, so
		-- Absorbs is a line of its own only where the record found the meter left the shields out.
		local key = view == "damage" and "d" or view == "healing" and "h" or "v"
		local avoidable = view == "taken" and Avoidable(sum)
		local total = view == "damage" and damage or view == "healing" and healing or avoidable and (sum.v.v[i] or 0) or 0
		local list, listed = {}, 0
		if view ~= "taken" or avoidable then
			for _, sp in ipairs(sum.spells[key] and sum.spells[key][i] or {}) do
				local spell, icon = Spell(sp.id)
				listed = listed + sp.amount
				list[#list + 1] = { icon = icon, spell = spell, spellTip = sp.id, amount = sp.amount }
			end
		end
		local absorbs = view == "healing" and math.max(0, healing - (sum.v.h[i] or 0)) or 0
		if absorbs > 0 then
			listed = listed + absorbs
			list[#list + 1] = { icon = 134400, spell = "Absorbs", amount = absorbs }
		end
		table.sort(list, function(a, b) return a.amount > b.amount end)
		if list[1] and total - listed > total * 0.005 then
			-- The whole raid's totals hold the trash, whose abilities are not kept
			list[#list + 1] = { icon = 134400, spell = MUTED .. (item.key == "all" and "Trash and other abilities" or "Other abilities") .. "|r", amount = total - listed }
		end
		for _, d in ipairs(list) do
			d.amountText, d.rate = Big(d.amount), Commas(d.amount / seconds)
			d.pct = total > 0 and ("%.1f%%"):format(d.amount / total * 100) or ""
		end
		c.abilities.heads.spell:SetText(avoidable and "Avoidable damage taken" or "Ability")
		local none = view == "taken" and (avoidable and "No avoidable damage for this player."
			or "Damage taken is kept as one total for each player, not by ability. Taken, by ability, shows what hit the whole raid.")
			or total == 0 and ("They did no %s here."):format(view) or "No ability details for this player here."
		c.abilities.empty:SetText(none)
		c.abilities:SetData(list)
	end
end

-- Deaths: when, who, what they are put down to, the hit, and how long the fall took. All the pulls on
-- a boss give each death its pull; a second death in a pull means a resurrection came between.
local FillDeaths
do
	-- Seconds in a narrow column
	local function Secs(s)
		return s < 10 and ("%.1fs"):format(s) or ("%ds"):format(math.floor(s + 0.5))
	end

	-- Over: from the last hit that found them at 95% health or more to the death; ">" when no such hit
	-- was kept, as a lower bound. Taken: the damage in that time, overkill included.
	local function Over(death)
		local fall = Fall(death)
		if not fall or not fall.known then return "", "" end
		local over
		if not fall.lower then
			over = fall.n == 1 and "one hit" or Secs(fall.secs)
		elseif fall.secs > 0 then
			over = ">" .. Secs(fall.secs)
		end
		if not over then return "", "" end
		return over, Commas(fall.taken)
	end

	function FillDeaths(item, sum, hidden)
		local f = item.fight
		local cut = f and f.k == 0 and WipeCut(f, sum.deaths, #sum.names) or nil
		local pullOf = {}
		for n, r in ipairs(item.boss and item.records or {}) do pullOf[r] = n end
		local list, times = {}, {}
		for i, d in ipairs(sum.deaths) do
			local key = tostring(d.player) .. ":" .. tostring(d.fight and d.fight.id)
			times[key] = (times[key] or 0) + 1
			local hit, finish = Blow(d)
			local name, icon = Cause(hit or { spell = 0 })
			local text
			if hit then
				local src = (hit.src or "") ~= "" and not hit.world and hit.src or nil
				text = finish and (name .. ", finished by " .. Cause(finish)) or (name .. (src and (" from " .. src) or ""))
				if hit.avoid or hit.deadly then text = text .. "  |cffff9933avoidable|r" end
			end
			local over, taken = Over(d)
			list[#list + 1] = {
				death = d, index = i, class = sum.classes[d.player],
				at = pullOf[d.fight] and ("#%d %s"):format(pullOf[d.fight], Clock(d.at)) or f and Clock(d.at) or date("%H:%M", d.clock) or Clock(d.at),
				who = (sum.names[d.player] or "?") .. (times[key] > 1 and (" " .. MUTED .. Ordinal(times[key]) .. "|r") or ""),
				icon = hit and icon or nil, spell = text or (MUTED .. "Not known|r"), hit = hit and Commas(hit.amount) or "",
				over = over, taken = taken, late = cut ~= nil and i > cut, hint = "Click for the whole recap.",
				-- The whole raid's times are the clock's, so the tooltip names the boss
				where = not f and not item.boss and d.fight and d.fight.e ~= 0 and Logs.BossName(d.fight) or nil,
			}
		end
		deathList.heads.at:SetText(item.boss and "Pull" or "Time")
		deathList.empty:SetText(hidden and "The game kept this pull's numbers hidden." or "Nobody died.")
		deathList:SetData(list)
		local n = #list
		strip.text:SetText(n == 0 and "" or cut and list[cut + 1] and ("%d deaths. Those after the %s are dimmed."):format(n, Ordinal(cut))
			or (Plural(n, "death", "deaths") .. ". Click one for its last hits."))
	end
end

-- A death's recap pinned in place of the list: its hits oldest first with the health before and after
-- each, the healing that landed between them, and how it came about
local BuildRecap, FillRecap
do
	local RECAP_ROWS, RECAP_ROW, RECAP_HEAL, RECAP_HEAD = 7, 24, 14, 22
	-- The health bar at the right edge, the columns before it, and the ability taking the room left
	local COL = { health = PANE_W - 80, healthW = 76 }
	COL.before, COL.tag, COL.amount, COL.name = COL.health - 38, COL.health - 134, COL.health - 200, COL.health - 276

	function BuildRecap(parent)
		local r = CreateFrame("Frame", nil, parent)
		r:SetPoint("TOPLEFT", 0, -LIST_TOP)
		r:SetSize(PANE_W, LIST_H)
		r:EnableMouse(true)
		r:SetScript("OnMouseUp", function(_, button) if button == "RightButton" then Unpin() end end)
		for _, h in ipairs({ { "Time", 0, 46 }, { "Ability", 72, COL.name }, { "Amount", COL.amount, 58, "RIGHT" }, { "Health before", COL.before, 114 } }) do
			local head = UI.Label(r, h[1])
			head:SetPoint("TOPLEFT", h[2], -4)
			head:SetWidth(h[3])
			head:SetJustifyH(h[4] or "LEFT")
		end
		local rule = UI.Line(r)
		rule:SetHeight(1)
		rule:SetPoint("TOPLEFT", 0, -(RECAP_HEAD - 3))
		rule:SetPoint("TOPRIGHT", 0, -(RECAP_HEAD - 3))
		r.rows = {}
		for i = 1, RECAP_ROWS do
			local row = CreateFrame("Button", nil, r)
			row:SetSize(PANE_W, RECAP_ROW)
			row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
			row:SetScript("OnClick", function(_, button) if button == "RightButton" then Unpin() end end)
			row:SetScript("OnEnter", function(self)
				if not self.spell then return end
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				if not pcall(GameTooltip.SetHyperlink, GameTooltip, "spell:" .. self.spell) then GameTooltip:SetText(Spell(self.spell)) end
				GameTooltip:Show()
			end)
			row:SetScript("OnLeave", GameTooltip_Hide)
			row.time = UI.Text(row, "small", C.muted)
			row.time:SetPoint("LEFT", 0, 0)
			row.time:SetWidth(46)
			row.icon = row:CreateTexture(nil, "ARTWORK")
			row.icon:SetSize(16, 16)
			row.icon:SetPoint("LEFT", 50, 0)
			row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
			row.name = UI.Text(row, "body", C.text)
			row.name:SetPoint("LEFT", 72, 0)
			row.name:SetWidth(COL.name)
			row.amount = UI.Text(row, "body", C.text)
			row.amount:SetPoint("LEFT", COL.amount, 0)
			row.amount:SetWidth(58)
			row.amount:SetJustifyH("RIGHT")
			row.tag = UI.Text(row, "small", C.muted)
			row.tag:SetPoint("LEFT", COL.tag, 0)
			row.tag:SetWidth(92)
			row.before = UI.Text(row, "small", C.muted)
			row.before:SetPoint("LEFT", COL.before, 0)
			row.before:SetWidth(34)
			row.before:SetJustifyH("RIGHT")
			for _, text in ipairs({ row.time, row.name, row.tag }) do text:SetWordWrap(false) end
			-- A thin bar of the health: what was left after the hit, then in red what the hit took
			row.track = row:CreateTexture(nil, "BACKGROUND")
			row.track:SetPoint("LEFT", COL.health, 0)
			row.track:SetSize(COL.healthW, 4)
			row.track:SetColorTexture(0, 0, 0, 0.5)
			row.left = row:CreateTexture(nil, "BORDER")
			row.left:SetHeight(4)
			row.took = row:CreateTexture(nil, "ARTWORK")
			row.took:SetHeight(4)
			row.took:SetColorTexture(C.bad[1], C.bad[2], C.bad[3], 0.9)
			row:Hide()
			r.rows[i] = row
		end
		r.heals = {}
		for i = 1, RECAP_ROWS - 1 do
			local text = UI.Text(r, "small", C.good)
			text:SetWidth(360)
			text:SetWordWrap(false)
			text:Hide()
			r.heals[i] = text
		end
		r.foot = UI.Text(r, "body", C.sec)
		r.cause = UI.Text(r, "body", C.amber)
		r.note = UI.Text(r, "small", C.muted)
		for _, text in ipairs({ r.foot, r.cause, r.note }) do
			text:SetWidth(PANE_W)
			text:SetWordWrap(false)
		end
		r:Hide()
		return r
	end

	-- Max health from the killing blow: what it took was all the health left. A reading that makes
	-- someone a few hundred health strong is the game's mistake, as for one-shots.
	local function MaxHealth(hits)
		local kill = hits[1]
		if not kill or not kill.hp or kill.hp < 5 then return nil end
		local max = (kill.amount - (kill.over or 0)) * 100 / kill.hp
		return max >= 1500 and max or nil
	end

	-- Health left after a hit, in percent of the most: none after the killing blow
	local function After(hits, j, max)
		if j == 1 then return 0 end
		local h = hits[j]
		if not h.hp or not max then return nil end
		return math.max(0, h.hp - h.amount * 100 / max)
	end

	-- Health rose between a hit and the next: by about this much, else only that it rose. The game rounds
	-- health to whole percents, so a rise of less than three is not counted.
	local function Healed(hits, j, max)
		local now, later = hits[j], hits[j - 1]
		if not now.hp or not later.hp then return nil end
		local after = After(hits, j, max)
		if after then
			local rise = later.hp - after
			if rise >= 3 then return ("About %s healed, up to %d%%"):format(Big(rise / 100 * max), later.hp) end
		elseif later.hp > now.hp then
			return ("Healed up to %d%%"):format(later.hp)
		end
	end

	local function Span(s)
		return s < 60 and ("%.1f s"):format(s) or Clock(s)
	end

	function FillRecap(item, sum, index)
		local r = recap
		local d = sum.deaths[index]
		local hits = d.hits
		local again = 0
		for j = 1, index - 1 do
			local other = sum.deaths[j]
			if other.player == d.player and other.fight == d.fight then again = again + 1 end
		end
		strip.text:SetText(ClassText(sum.names[d.player] or "?", sum.classes[d.player]) .. "   " .. MUTED .. ("died at %s%s, death %d of %d|r"):format(DiedAt(item, d),
			again > 0 and (", the " .. Ordinal(again + 1) .. " time") or "", index, #sum.deaths))
		strip.prev:SetOn(index > 1)
		strip.next:SetOn(index < #sum.deaths)
		for _, row in ipairs(r.rows) do row:Hide() end
		for _, text in ipairs(r.heals) do text:Hide() end
		r.cause:SetText("")
		r.note:SetText("")
		local y = RECAP_HEAD
		if not hits[1] then
			r.foot:ClearAllPoints()
			r.foot:SetPoint("TOPLEFT", 0, -(y + 8))
			r.foot:SetText("The game kept the last hits hidden.")
			return
		end
		local fall, max = Fall(d), MaxHealth(hits)
		local big = fall.big
		local cause, finish = Blow(d)
		local shown, healN = math.min(#hits, #r.rows), 0
		local function Width(pct) return math.floor(COL.healthW * math.max(0, math.min(pct, 100)) / 100 + 0.5) end
		for slot = 1, shown do
			-- Oldest first, the killing blow last
			local j = shown - slot + 1
			local h, row = hits[j], r.rows[slot]
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", 0, -y)
			local spell, icon = Cause(h)
			local src = (h.src or "") ~= "" and not h.world and h.src or nil
			row.spell = not h.world and h.spell or nil
			row.time:SetText(j == 1 and "0s" or h.dt < 60 and ("-%.1fs"):format(h.dt) or ("-" .. Clock(h.dt)))
			row.icon:SetTexture(icon)
			row.name:SetText(spell .. (src and (" (" .. src .. ")") or ""))
			local nc, ac = j == 1 and C.bad or C.text, h == big and C.accent or j == 1 and C.bad or C.text
			row.name:SetTextColor(nc[1], nc[2], nc[3])
			row.amount:SetText(Commas(h.amount))
			row.amount:SetTextColor(ac[1], ac[2], ac[3])
			local tag, tc = "", C.muted
			if j == 1 then
				tag, tc = h.over > 0 and (Commas(h.over) .. " overkill") or "killing blow", C.bad
			elseif h == big then
				tag, tc = "biggest hit", C.amber
			elseif Before(d, h) then
				tag = "before the pull"
			end
			row.tag:SetText(tag)
			row.tag:SetTextColor(tc[1], tc[2], tc[3])
			row.before:SetText(h.hp and (h.hp .. "%") or "")
			local after = After(hits, j, max)
			local keep = h.hp and Width(after or h.hp) or 0
			local took = h.hp and after and Width(h.hp) - keep or 0
			-- Without the health after a hit, the bar is the health before it in a plain colour
			local lc = after and C.good or C.sec
			row.left:ClearAllPoints()
			row.left:SetPoint("LEFT", COL.health, 0)
			row.left:SetWidth(math.max(1, keep))
			row.left:SetColorTexture(lc[1], lc[2], lc[3], 0.7)
			row.left:SetShown(keep > 0)
			row.took:ClearAllPoints()
			row.took:SetPoint("LEFT", COL.health + keep, 0)
			row.took:SetWidth(math.max(1, took))
			row.took:SetShown(took > 0)
			row:Show()
			y = y + RECAP_ROW
			local healed = j > 1 and Healed(hits, j, max)
			if healed then
				healN = healN + 1
				local text = r.heals[healN]
				text:ClearAllPoints()
				text:SetPoint("TOPLEFT", 72, -y)
				text:SetText(healed)
				text:Show()
				y = y + RECAP_HEAL
			end
		end
		local foot = ""
		if fall.known and fall.from and (fall.n == 1 or not fall.lower) then
			foot = fall.n == 1 and ("One hit from %d%% to dead."):format(fall.from) or ("From %d%% to dead in %s."):format(fall.from, Span(fall.secs))
		elseif fall.known and fall.secs > 0 then
			foot = ("Under 95%% health for at least %s before dying."):format(Span(fall.secs))
		end
		y = y + 8
		for _, text in ipairs({ r.foot, r.cause, r.note }) do text:ClearAllPoints() end
		r.foot:SetPoint("TOPLEFT", 0, -y)
		r.foot:SetText(foot)
		if foot ~= "" then y = y + 18 end
		if finish then
			r.cause:SetPoint("TOPLEFT", 0, -y)
			r.cause:SetText(("Put down to %s (%s), finished by %s (%s)."):format(Cause(cause), Commas(cause.amount), Cause(finish), Commas(finish.amount)))
			y = y + 18
		end
		r.note:SetPoint("TOPLEFT", 0, -y)
		r.note:SetText(max and "Health after each hit is worked out from the killing blow." or "Health after each hit is not known for this death.")
	end
end

local EMPTY = { damage = "did damage", bosses = "did damage to a boss", healing = "healed", taken = "took damage", dispels = "dispelled anything", interrupts = "interrupted anything" }

local function FillMeter(item, sum, view, side, hidden)
	local kind = Kind(view, side)
	local seconds = RateOf(item, sum, kind)
	local list, total = Rows(sum, kind, seconds, side == "healers" and Healers(sum) or nil)
	local counts = kind == "dispels" or kind == "interrupts"
	local m = kind == "taken" and Avoidable(sum) and avoidMeter or meter
	local key = (kind == "damage" or kind == "bosses") and "d" or kind == "healing" and "h" or m == avoidMeter and "v" or nil
	local shields = 0
	for _, d in ipairs(list) do
		d.lines = {}
		if kind == "healing" and d.extra > 0 then
			shields = shields + d.extra
			d.lines[1] = { ("Heals %s, shields %s"):format(Big(math.max(0, d.amount - d.extra)), Big(d.extra)), C.sec }
		end
		local own = key and sum.spells[key] and sum.spells[key][d.index]
		if own and own[1] then d.lines[#d.lines + 1] = { "Click for their abilities.", C.muted } end
	end
	m.heads.amountText:SetText(kind == "taken" and "Taken" or counts and "Count" or "Amount")
	m.heads.rate:SetText(counts and "" or "Per second")
	m.empty:SetText(hidden and "The game kept this pull's numbers hidden." or side == "healers" and "No healers here." or ("Nobody %s here."):format(EMPTY[kind] or "did this"))
	m:SetData(list)
	m:Show()
	local text = ""
	if total > 0 and kind == "bosses" then
		-- Of the damage in the records that say how much went into the boss
		local all, base = 0, sum.bossD or sum.v.d
		for i = 1, #sum.names do all = all + (base[i] or 0) end
		text = ("Damage to bosses %s of %s (%d%%)."):format(Big(total), Big(all), all > 0 and math.floor(total / all * 100 + 0.5) or 0)
	elseif total > 0 then
		text = "Total " .. (counts and Commas(total) or (Big(total) .. ", " .. Commas(total / seconds) .. " per second"))
			.. (shields > 0 and (", " .. Big(shields) .. " of it shields") or "") .. "."
	end
	strip.text:SetText(text)
end

local function FillDetail(raid, item)
	local view = View()
	local sum = Sum(item)
	local pi
	if state.player then
		for i, name in ipairs(sum.names) do
			if name == state.player then pi = i end
		end
		if not pi or not CARD_VIEWS[view] then state.player, pi = nil, nil end
	end
	if not pi then state.back = nil end
	-- The card shows under Damage, Healing and Taken; under Summary and Players the player stays picked
	local shown = CARD_VIEWS[view] == "tab" and pi or nil
	local pinned = view == "deaths" and state.deathOf == item.key and FindDeath(sum, state.death) or nil
	if not pinned then state.death, state.deathOf, state.from = nil, nil, nil end
	current = { raid = raid, item = item, sum = sum, player = shown, death = pinned }
	local f = item.fight
	-- A pull whose numbers the game never let us read: its result and length only
	local hidden = f ~= nil and not sum.names[1]
	Fights.name = item.label .. (item.many and f and (", pull " .. item.pull) or "")
	title:SetText(Fights.name)
	if fightPick then fightPick:Relabel() end
	local canDelete = Logs.CanDelete()
	deleteButton:SetShown(canDelete)
	titleNote:ClearAllPoints()
	titleNote:SetPoint("TOPRIGHT", canDelete and -70 or 0, -6)
	titleNote:SetWidth(PANE_W - (canDelete and 70 or 0) - (reading and FIGHT_W + 200 or FIGHT_W + 70))
	local deaths = #sum.deaths
	if f then
		local left = Logs.BossLeft(f)
		local result = f.k == 1 and (GOOD .. "Kill|r in ") or (WIPE .. "Wipe|r" .. (left and (" at " .. Pct(left)) or "") .. " after ")
		titleNote:SetText(("%s%s, %s"):format(result, Clock(f.l), date("%H:%M", f.a)))
	else
		titleNote:SetText(("%s, %d players, %s"):format(Clock(Span(item.records)), #sum.names, deaths == 1 and "1 death" or (deaths .. " deaths")))
	end
	viewChips:Select(view)
	local side = Side(view, sum)
	summary:SetShown(view == "summary")
	why:SetShown(view == "why")
	for _, list in ipairs({ meter, avoidMeter, spells, players, enemyList }) do list:Hide() end
	card:SetShown(shown ~= nil)
	recap:SetShown(pinned ~= nil)
	deathList:SetShown(view == "deaths" and not pinned)
	strip:SetShown(view ~= "summary" and view ~= "why")
	strip.back:SetShown(shown ~= nil or pinned ~= nil)
	strip.prev:SetShown(pinned ~= nil)
	strip.next:SetShown(pinned ~= nil)
	strip.sub:SetShown(shown ~= nil)
	strip.tabs:SetShown(shown ~= nil)
	if shown then strip.tabs:Select(view) end
	-- The view's switch on the right of the strip. A card has its tabs there and a pinned recap nothing;
	-- the cutoff for deaths is only for a wipe.
	local chips
	if not shown and not pinned then
		if view == "damage" then
			chips = sum.hasBoss and sideChips.bosses or sideChips.damage
		elseif view == "deaths" then
			chips = f and f.k == 0 and sideChips.deaths or nil
		else
			chips = sideChips[view]
		end
	end
	for _, bar in pairs(sideChips) do bar:SetShown(bar == chips) end
	if chips then chips:Select(side) end
	-- A card's strip has its name above and who they are below
	local left = pinned and 124 or shown and 70 or 2
	local width = PANE_W - left - (shown and strip.tabs.width + 8 or chips and chips.width + 8 or 4)
	strip.text:ClearAllPoints()
	strip.text:SetPoint("LEFT", left, shown and 6 or 0)
	strip.text:SetWidth(width)
	strip.sub:SetWidth(width)
	strip.text:SetText("")
	if view == "summary" then
		FillSummary(raid, item, sum)
	elseif view == "why" then
		FillWhy(raid, item, sum)
	elseif view == "players" then
		FillPlayers(item, sum, hidden)
	elseif view == "deaths" and pinned then
		FillRecap(item, sum, pinned)
	elseif view == "deaths" then
		FillDeaths(item, sum, hidden)
	elseif shown then
		FillCard(raid, item, sum, view, shown)
	elseif view == "taken" and side == "abilities" then
		local list, total, marked = {}, 0, false
		for _, t in ipairs(sum.taken) do total = total + t.amount end
		for _, t in ipairs(sum.taken) do
			local name, icon = Spell(t.id)
			marked = marked or t.avoid or t.deadly
			list[#list + 1] = { icon = icon, spell = name .. (t.avoid and "  |cffff9933avoidable|r" or "") .. (t.deadly and "  |cffff594ddeadly|r" or ""), spellTip = t.id,
				amountText = Big(t.amount), pct = total > 0 and ("%.1f%%"):format(t.amount / total * 100) or "" }
		end
		spells.empty:SetText(hidden and "The game kept this pull's numbers hidden." or (item.fight or item.boss) and "No damage taken recorded." or "Damage taken by ability is kept for boss fights.")
		spells:SetData(list)
		spells:Show()
		strip.text:SetText(total == 0 and "" or marked and ("Total " .. Big(total) .. ". Avoidable and deadly are the game's own marks.")
			or ("Total %s, %s per second."):format(Big(total), Commas(total / Length(item.records))))
	elseif view == "damage" and side == "enemies" then
		FillEnemies(item, sum, hidden)
	else
		FillMeter(item, sum, view, side, hidden)
	end
end

-- A boss pull of the raid shown still waiting for its numbers
function Fights.Reading(raid)
	return Logs.Pending ~= nil and Logs.Pending(true) > 0 and (not Logs.Here or Logs.Here(raid))
end

-- An entry of the fight dropdown: its name, how it went, and its length and start
function Fights.Text(it)
	local parts = { it.text }
	if (it.result or "") ~= "" then parts[#parts + 1] = (it.won and GOOD or it.unknown and MUTED or WIPE) .. it.result .. "|r" end
	if (it.textSub or "") ~= "" then parts[#parts + 1] = MUTED .. it.textSub .. "|r" end
	return table.concat(parts, "  ")
end

function Fights.Pick(it)
	state.fight, state.player = it.key, nil
	state.pick = it.fight or it.records[1] or state.pick
	UI.Refresh()
end

-- The entry before or after the one shown, in the dropdown's order
function Fights.Step(by)
	local list = {}
	for _, it in ipairs(Fights.items) do
		if not it.heading then list[#list + 1] = it end
	end
	for i, it in ipairs(list) do
		if it.key == state.fight and list[i + by] then return Fights.Pick(list[i + by]) end
	end
end

-- The raid's tally, then each boss with its pulls, the trash and the whole raid, a line between groups.
-- at: where the fight shown is among all the menu's lines, so a long menu can open scrolled to it.
function Fights.Menu(root)
	local raid = current and current.raid
	Fights.at = nil
	if not raid then return end
	if type(root.SetScrollMode) == "function" then pcall(root.SetScrollMode, root, 400) end
	local set, n = nil, 0
	if root.CreateTitle then
		root:CreateTitle(Plural(raid.kills, "kill", "kills") .. ", " .. Plural(raid.wipes, "wipe", "wipes"))
		set, n = "tally", 1
	end
	for _, it in ipairs(Fights.items) do
		if set and it.set ~= set and root.CreateDivider then
			root:CreateDivider()
			n = n + 1
		end
		set = it.set
		if it.heading then
			if root.CreateTitle then
				root:CreateTitle(it.heading .. "  " .. MUTED .. it.headingNote .. "|r")
				n = n + 1
			end
		else
			local entry = root:CreateRadio(Fights.Text(it), function() return state.fight == it.key end, function() Fights.Pick(it) end)
			n = n + 1
			if it.key == state.fight then Fights.at = n end
			-- A question mark says when the boss's health becomes known
			if it.unknown and type(entry) == "table" and entry.SetTooltip then
				entry:SetTooltip(function(tip)
					tip:SetText(it.label, 1, 1, 1)
					tip:AddLine("Boss health is known after the guild's first kill.", C.sec[1], C.sec[2], C.sec[3], true)
				end)
			end
		end
	end
	if reading and root.CreateTitle then
		if root.CreateDivider then root:CreateDivider() end
		root:CreateTitle(MUTED .. "Reading the last pull...|r")
	end
end

-- The game's menu opens a long list at its top, where the fight shown may be out of sight
function Fights.Scroll(button)
	local box = button and button.menu and button.menu.ScrollBox
	if not (Fights.at and box and box.ScrollToElementDataIndex and box:IsShown()) then return end
	pcall(box.ScrollToElementDataIndex, box, Fights.at, 0.5, nil, true)
end

local function Refresh()
	if not page then return end
	local raids, raid = Current()
	local fileOn, file = Logs.FileOn(), Logs.FileState()
	status:SetText(Logs.Skipped() and "|cffff9933Not a guild raid|r" or file == "own" and "|cff4dd959Combat log on|r"
		or file == "theirs" and "|cff4dd959On, left alone|r" or file == "off" and "|cffff9933Off in this raid|r"
		or file == "other" and "|cff948a78Left to an addon|r"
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

	local items, newest = Items(raid)
	local item
	for _, it in ipairs(items) do
		if it.key ~= nil and it.key == state.fight then item = it end
	end
	-- The shown pull's own copy gave way to the guild's: the same pull, under another id
	if not item and state.pick then
		for _, it in ipairs(items) do
			if it.fight and (it.fight.id == state.pick.id or Logs.SamePull(it.fight, state.pick)) then item = it end
		end
	end
	-- On the newest pull when a newer one lands, the page moves on to it. An older pull picked stays.
	if newest and state.newest and state.fight == state.newest and newest.key ~= state.newest then item = newest end
	if not item then
		-- The newest boss pull, else the first thing listed
		item = newest or items[1]
		state.player = nil
	end
	state.fight, state.newest = item and item.key or nil, newest and newest.key or nil
	if item then state.pick = item.fight or item.records[1] or state.pick end
	reading, Fights.items = Fights.Reading(raid), items
	local at, count = nil, 0
	for _, it in ipairs(items) do
		if not it.heading then
			count = count + 1
			if it == item then at = count end
		end
	end
	prevFight:SetOn(at ~= nil and at > 1)
	nextFight:SetOn(at ~= nil and at < count)
	readingText:SetShown(reading)
	local open = files:IsShown()
	detail:SetShown(item ~= nil and not open)
	empty:SetShown(item == nil and not open)
	if not item then
		empty:SetText(Logs.Available() and "No raid logs yet.\n\nEveryone with the addon records each fight in a raid, and one player per group shares it with the guild. Logs from guildmates arrive when you open this page."
			or "This game version gives addons no fight data, so there is nothing to record. The combat log file still works for Warcraft Logs.")
		return
	end
	FillDetail(raid, item)
end

-- The pane under the raid row: the fight dropdown and its steps, the view tabs, each view and the strip above the lists
local function BuildDetail(parent)
	detail = CreateFrame("Frame", nil, parent)
	detail:SetPoint("TOPLEFT", 0, -TOP)
	detail:SetSize(PANE_W, H - TOP)
	-- The fight shown, picked from a dropdown, with steps to the one before and after it. A client
	-- without the game's dropdown shows its name as a title.
	fightPick = UI.Dropdown(detail, FIGHT_W, Fights.Menu, function() return Fights.name end)
	title = UI.Text(detail, "title", C.accent)
	title:SetPoint("TOPLEFT", 0, -4)
	title:SetWidth(FIGHT_W)
	title:SetWordWrap(false)
	title:SetJustifyH("LEFT")
	if fightPick then
		fightPick:SetPoint("TOPLEFT", 0, -1)
		title:Hide()
		-- Opened, a long menu scrolls to the fight shown; again a moment later, should it lay itself out after
		if type(fightPick.RegisterCallback) == "function" and type(DropdownButtonMixin) == "table" and DropdownButtonMixin.Event then
			pcall(fightPick.RegisterCallback, fightPick, DropdownButtonMixin.Event.OnMenuOpen, function(_, button)
				Fights.Scroll(button)
				ns.After(0, function() Fights.Scroll(button) end)
			end, Fights)
		end
	end
	prevFight = UI.Button(detail, "<", 24, 22)
	prevFight:SetPoint("TOPLEFT", FIGHT_W + 8, -2)
	prevFight:SetScript("OnClick", function() Fights.Step(-1) end)
	UI.Tip(prevFight, "The fight before")
	nextFight = UI.Button(detail, ">", 24, 22)
	nextFight:SetPoint("TOPLEFT", FIGHT_W + 36, -2)
	nextFight:SetScript("OnClick", function() Fights.Step(1) end)
	UI.Tip(nextFight, "The fight after")
	readingText = UI.Text(detail, "small", C.muted)
	readingText:SetPoint("TOPLEFT", FIGHT_W + 70, -8)
	readingText:SetText("Reading the last pull...")
	readingText:Hide()
	titleNote = UI.Text(detail, "body", C.muted)
	titleNote:SetPoint("TOPRIGHT", 0, -6)
	titleNote:SetJustifyH("RIGHT")
	titleNote:SetWordWrap(false)
	deleteButton = UI.Button(detail, "Delete", 62, 22)
	deleteButton:SetPoint("TOPRIGHT", 0, -2)
	deleteButton:SetScript("OnClick", DeleteShown)
	UI.Tip(deleteButton, "Delete", "Officers only. Deletes the pull, the trash or the whole raid shown here, for the whole guild.")
	deleteButton:Hide()
	-- Each tab as wide as its name, the row filled
	local chars, used = 0, 0
	for _, v in ipairs(VIEWS) do chars = chars + #v.text end
	local per = (PANE_W - 14 * #VIEWS) / chars
	for i, v in ipairs(VIEWS) do
		v.w = i < #VIEWS and math.floor(14 + #v.text * per) or (PANE_W - used)
		used = used + v.w
	end
	viewChips = UI.Segments(detail, VIEWS, 0, 24, function(key)
		Ui().view = key
		if not CARD_VIEWS[key] then state.player, state.back = nil, nil end
		state.death, state.deathOf, state.from = nil, nil, nil
		UI.Refresh()
	end)
	viewChips:SetPoint("TOPLEFT", 0, -28)

	summary = BuildSummary(detail)
	why = BuildWhy(detail)
	meter = BuildMeter(detail)
	avoidMeter = BuildMeter(detail, true)
	deathList = BuildDeaths(detail)
	spells = BuildSpells(detail)
	players = BuildPlayers(detail)
	enemyList = BuildEnemies(detail)
	card = BuildCard(detail)
	recap = BuildRecap(detail)
	strip = CreateFrame("Frame", nil, detail)
	strip:SetPoint("TOPLEFT", 0, -BODY_TOP)
	strip:SetSize(PANE_W, STRIP - 4)
	strip.back = UI.Button(strip, "Back", 60, 22)
	strip.back:SetPoint("LEFT", 0, 0)
	strip.back:SetScript("OnClick", function()
		if current and current.death then Unpin() else Back() end
	end)
	-- A pinned recap steps to the death before or after it
	local function Step(by)
		local at = current and current.death
		local d = at and current.sum.deaths[at + by]
		if d then
			state.death = DeathKey(current.sum, d)
			UI.Refresh()
		end
	end
	strip.prev = UI.Button(strip, "<", 24, 22)
	strip.prev:SetPoint("LEFT", 64, 0)
	strip.prev:SetScript("OnClick", function() Step(-1) end)
	UI.Tip(strip.prev, "The death before")
	strip.next = UI.Button(strip, ">", 24, 22)
	strip.next:SetPoint("LEFT", 92, 0)
	strip.next:SetScript("OnClick", function() Step(1) end)
	UI.Tip(strip.next, "The death after")
	strip.text = UI.Text(strip, "body", C.muted)
	strip.text:SetPoint("LEFT", 2, 0)
	strip.text:SetWidth(PANE_W - 200)
	strip.text:SetWordWrap(false)
	strip.text:SetJustifyH("LEFT")
	strip.sub = UI.Text(strip, "small", C.muted)
	strip.sub:SetPoint("LEFT", 70, -7)
	strip.sub:SetWordWrap(false)
	strip.sub:SetJustifyH("LEFT")
	strip.sub:Hide()
	-- A card's tabs are the views: picking one moves there with the card kept
	strip.tabs = UI.Segments(strip, { { key = "damage", text = "Damage" }, { key = "healing", text = "Healing" }, { key = "taken", text = "Taken" } }, 70, 22, function(key)
		Ui().view = key
		UI.Refresh()
	end)
	strip.tabs:SetPoint("RIGHT", 0, 0)
	strip.tabs.width = 210
	strip.tabs:Hide()
	-- Each list's switch, saved under the view's name. Damage has two: Bosses only shows for records
	-- that kept the damage on the boss.
	local function Switch(key, items, w)
		local bar = UI.Segments(strip, items, w, 22, function(pick)
			Ui()[key], state.player = pick, nil
			UI.Refresh()
		end)
		bar:SetPoint("RIGHT", 0, 0)
		bar.width = w * #items
		bar:Hide()
		return bar
	end
	local ALL, ENEMIES = { key = "all", text = "All targets" }, { key = "enemies", text = "By enemy" }
	sideChips = {
		taken = Switch("taken", { { key = "players", text = "By player" }, { key = "abilities", text = "By ability" } }, 88),
		healing = Switch("healing", { { key = "all", text = "Everyone" }, { key = "healers", text = "Healers" } }, 88),
		dispels = Switch("dispels", { { key = "dispels", text = "Dispels" }, { key = "interrupts", text = "Interrupts" } }, 88),
		damage = Switch("damage", { ALL, ENEMIES }, 84),
		bosses = Switch("damage", { ALL, { key = "bosses", text = "Bosses" }, ENEMIES }, 84),
		deaths = Switch("cut", { { key = "auto", text = "Auto" }, { key = "3", text = "3" }, { key = "5", text = "5" }, { key = "none", text = "None" } }, 48),
	}
	local LATER = "Later deaths are dimmed and left out of what killed us, here, under Summary and under Why we wiped."
	UI.Tip(sideChips.deaths.buttons.auto, "Auto", "Where the wipe began, as the page judges it: about a fifth of the raid dead, and any who died within two seconds after. " .. LATER)
	UI.Tip(sideChips.deaths.buttons["3"], "After 3 deaths", LATER)
	UI.Tip(sideChips.deaths.buttons["5"], "After 5 deaths", LATER)
	UI.Tip(sideChips.deaths.buttons.none, "None", "Every death counts, and none is dimmed.")
	UI.Tip(sideChips.healing.buttons.healers, "Healers", "Placed as a healer in a raid team, or healed more than they did damage.")
	UI.Tip(sideChips.bosses.buttons.bosses, "Bosses", "Damage on the boss, not on its adds.")
	for _, bar in ipairs({ sideChips.damage, sideChips.bosses }) do
		UI.Tip(bar.buttons.enemies, "By enemy", "The damage each enemy took. Who hit which is not recorded.")
	end
end

local function Build(holder)
	page = holder
	local x = 0
	raidPick = UI.Dropdown(page, 360, function(root)
		for _, r in ipairs(Logs.Raids()) do
			root:CreateRadio(RaidTitle(r), function() return r.id == state.raid end, function()
				state.raid, state.fight, state.player, state.pick = r.id, nil, nil, nil
				state.death, state.deathOf, state.from, state.back = nil, nil, nil, nil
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
					state.death, state.deathOf, state.from, state.back = nil, nil, nil, nil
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
	UI.Tip(reportButton, "Report", "Posts what this view shows in raid or party chat.")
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
	UI.Tip(statusTip, "Combat log", "Turns on by itself in a guild raid, for Warcraft Logs, and off a while after the raid group breaks up. A log that is already on, started by hand or by another addon, is left alone, and one you turn off with /combatlog stays off for that raid. With Archon Logger or another logging addon loaded, the log is left to it. Raids where guildmates join another guild are not logged.")

	BuildDetail(page)

	empty = UI.Text(page, "body", C.sec)
	empty:SetPoint("TOPLEFT", 8, -TOP - 12)
	empty:SetWidth(PANE_W - 16)
	empty:SetJustifyH("LEFT")
	empty:Hide()

	files = BuildFiles(page)
	-- Nothing tells the page that a pull has begun waiting for its numbers, so it looks while open
	watch = CreateFrame("Frame", nil, page)
	watch:SetScript("OnUpdate", function(self, elapsed)
		self.wait = (self.wait or 0) + (elapsed or 0)
		if self.wait < 1 then return end
		self.wait = 0
		if Fights.Reading(current and current.raid) ~= reading then UI.Refresh() end
	end)
	-- Guildmates are asked for what is missing when the page opens, not at every refresh
	holder:HookScript("OnShow", function() Logs.Ask() end)
	Logs.Ask()
end

ns.Pages[#ns.Pages + 1] = {
	key = "logs", group = "Raids", section = "Logs", nav = "Raid logs", title = "Raid logs", build = Build, refresh = Refresh,
}

-- Tests reach these
ns.logsPage = { State = function() return state end, Report = Report, Current = function() return current end, Why = function() return why end,
	Delete = DeleteShown, DeleteButton = function() return deleteButton end,
	Reasons = function(...) return Reasons(...) end, KillNotes = function(...) return KillNotes(...) end,
	Lists = function() return { meter = meter, avoid = avoidMeter, spells = spells, players = players, enemies = enemyList, deaths = deathList, summary = summary, card = card, recap = recap } end,
	Strip = function() return strip, sideChips end, ViewChips = function() return viewChips end,
	Fights = function() return { pick = fightPick, prev = prevFight, next = nextFight, reading = readingText, items = function() return Fights.items end,
		at = function() return Fights.at end, scroll = Fights.Scroll }, watch end,
	Title = function() return title, titleNote end, Width = function() return PANE_W end }
