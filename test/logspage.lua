-- Raid logs: the raid logs page. Run alone (lua test/logspage.lua) or from test/run.lua.
ROOT = ROOT or (arg and arg[0] and arg[0]:match("^(.*)test/[^/]+$")) or "./"
dofile(ROOT .. "test/mock.lua")
math.randomseed(SEED or 7)

local function check(what, ok, got)
	print((ok and "PASS  " or "FAIL  ") .. what .. ((not ok and got ~= nil) and ("   [" .. tostring(got) .. "]") or ""))
	if not ok then FAILS = (FAILS or 0) + 1 end
end

clients, timers = {}, {}
local GUILD = "Page Guild"
local roster = { { "Olga Strand", 1, "Warrior" }, { "Mia Berg", 3, "Priest" }, { "Tor Vik", 3, "Mage" }, { "Ulla Ek", 3, "Rogue" }, { "Pia Dal", 3, "Druid" } }
local function boot(c)
	Event(c, "ADDON_LOADED", "LeatherGearSolid")
	Event(c, "PLAYER_LOGIN")
	Event(c, "PLAYER_ENTERING_WORLD")
	Event(c, "GUILD_ROSTER_UPDATE")
	return c
end
local O = boot(NewClient("Olga", "Strand", GUILD, 1, roster))
Run(40)
local L, P = O.ns.Logs, O.ns.logsPage
local B36, now = L.B36, O.ns.Now()
local OLGA, MIA, TOR, ULLA, PIA = "Olga Strand", "Mia Berg", "Tor Vik", "Ulla Ek", "Pia Dal"
local NAMES = {
	[11567] = "Heroic Strike", [10151] = "Fireball", [10181] = "Frostbolt", [1752] = "Sinister Strike", [2098] = "Eviscerate", [5176] = "Wrath",
	[10917] = "Flash Heal", [10901] = "Power Word: Shield", [6064] = "Heal", [11426] = "Ice Barrier", [5185] = "Healing Touch", [18435] = "Flame Breath",
}
O.env.C_Spell = { GetSpellInfo = function(id) return NAMES[id] and { name = NAMES[id], iconID = 1 } or nil end }
-- Olga tanks and Pia heals in the raid team; the others have no place
O.ns.Store.Placed = function() return { [OLGA] = { role = "Tank" }, [PIA] = { role = "Healer" } } end

-- Records as the recorder packs them. who: { name, class letter, d, h, b, t, x, i, v } in p order.
local KEYS = { "d", "h", "b", "t", "x", "i", "v" }
local function Record(e, n, ago, k, l, who, more)
	local names, classes, v = {}, {}, {}
	for _, key in ipairs(KEYS) do v[key] = {} end
	for i, w in ipairs(who) do
		names[i], classes[i] = w[1], w[2]
		for j, key in ipairs(KEYS) do v[key][i] = B36(w[j + 2] or 0) end
	end
	local r = { by = OLGA, f = 1, gr = 1, a = now - ago, l = l, z = "Barrow Deeps", e = e, n = n, k = k, s = 10,
		p = table.concat(names, ";"), c = table.concat(classes), v = {}, t = now - 10 }
	for _, key in ipairs(KEYS) do
		local list = table.concat(v[key], ",")
		if list:find("[1-9a-z]") then r.v[key] = list end
	end
	for key, value in pairs(more or {}) do r[key] = value end
	r.id = L.IdOf(r)
	return r
end
-- "index=id:amount,..." for each player, ids and amounts in base 36
local function Spells(by)
	local out = {}
	for i = 1, 10 do
		if by[i] then
			local parts = {}
			for _, s in ipairs(by[i]) do parts[#parts + 1] = B36(s[1]) .. ":" .. B36(s[2]) end
			out[#out + 1] = i .. "=" .. table.concat(parts, ",")
		end
	end
	return table.concat(out, ";")
end
-- { index, seconds in, spell, amount }: a death with its killing blow
local function Deaths(list)
	local out = {}
	for _, d in ipairs(list) do
		out[#out + 1] = d[1] .. "," .. B36(d[2] * 10) .. "/" .. table.concat({ "0", B36(d[3]), B36(d[4]), "0", "", "0", "Chillhowl" }, ",")
	end
	return table.concat(out, ";")
end
local function List(amounts)
	local out = {}
	for i, n in ipairs(amounts) do out[i] = B36(n) end
	return table.concat(out, ",")
end

-- A kill whose healing holds the shields (hb 1): the priest's shield and the mage's Ice Barrier are
-- among their healing spells. Damage on the boss is kept, and the rogue dies twice.
local kill = Record(3001, "Chillhowl", 3000, 1, 200, {
	{ OLGA, "W", 120000, 0, 0, 90000 },
	{ MIA, "I", 5000, 150000, 30000, 20000, 6 },
	{ TOR, "M", 260000, 2709, 2709, 15000, 0, 1 },
	{ ULLA, "R", 50000, 0, 0, 30000, 0, 2 },
	{ PIA, "D", 20000, 5000, 0, 8000, 2 },
}, {
	hb = 1, vb = List({ 100000, 0, 200000, 30000, 10000 }),
	sd = Spells({ [1] = { { 11567, 120000 } }, [3] = { { 10151, 200000 }, { 10181, 60000 } }, [4] = { { 1752, 30000 }, { 2098, 20000 } }, [5] = { { 5176, 20000 } } }),
	sh = Spells({ [2] = { { 10917, 100000 }, { 10901, 30000 }, { 6064, 20000 } }, [3] = { { 11426, 2709 } }, [5] = { { 5185, 5000 } } }),
	x = Deaths({ { 4, 120, 18435, 4512 }, { 4, 150, 18435, 3900 } }),
	en = "Chillhowl:" .. B36(340000) .. ";Chillhowl Add:" .. B36(100000),
	ta = B36(18435) .. ":" .. B36(60000) .. ":0",
})
-- A wipe where the record found the shield left out of the healing (hb 0)
local wipe = Record(3002, "Elder Tangleclaw", 2500, 0, 100, {
	{ OLGA, "W", 80000, 0, 0, 50000 },
	{ MIA, "I", 0, 100000, 40000, 10000 },
}, { hb = 0, sd = Spells({ [1] = { { 11567, 80000 } } }), sh = Spells({ [2] = { { 10917, 100000 } } }) })
-- From an addon before damage on the boss and the healing mark
local old = Record(3003, "Gorefang", 2000, 1, 150, {
	{ OLGA, "W", 150000, 0, 0, 30000 },
	{ TOR, "M", 100000, 0, 0, 5000 },
}, { en = "Gorefang:" .. B36(200000) .. ";Gorefang Pup:" .. B36(50000) })
-- The game's avoidable mark, should it ever be set
local marked = Record(3005, "Ashmaw", 1500, 0, 100, {
	{ OLGA, "W", 50000, 0, 0, 40000 },
	{ ULLA, "R", 30000, 0, 0, 20000, 0, 0, 9000 },
}, { ta = B36(20001) .. ":" .. B36(20000) .. ":1" })
O.ns.G().logs = { [kill.id] = kill, [wipe.id] = wipe, [old.id] = old, [marked.id] = marked }

O.ns.UI.Open("logs") Run(2)
O.ns.db.ui.logs = O.ns.db.ui.logs or {}
local st, ui = P.State(), O.ns.db.ui.logs
local lists = P.Lists()
local strip, chips = P.Strip()
-- The pane's width: the page's own, the fight being picked from a dropdown over it
local PANE = P.Width()
-- r: a pull, nil for the whole raid. set: saved page settings. who: a player's abilities.
local function Show(r, view, set, who)
	st.raid, st.fight, st.pick, st.player, st.back, st.death = nil, r and r.id or "all", r, who, nil, nil
	ui.view = view
	for key, value in pairs(set or {}) do ui[key] = value end
	O.ns.UI.Refresh() Run(1)
end
local function Rows(t)
	local out = {}
	for _, d in ipairs(t.list) do
		if not d.heading then out[d.who] = d end
	end
	return out
end
local function Names(t)
	local out = {}
	for _, d in ipairs(t.list) do
		if not d.heading then out[#out + 1] = d.who end
	end
	return table.concat(out, ",")
end
local function Plain(text) return (tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local function Strip() return Plain(strip.text:GetText()) end
local function Report()
	O.said = nil
	O.env.IsInRaid = function() return true end
	P.Report()
	O.env.IsInRaid = function() return false end
	return O.said and O.said[1] or ""
end
-- What a row's tooltip says, line by line
local function Tip(row)
	local tip, lines = O.env.GameTooltip, {}
	tip.AddLine = function(_, text) lines[#lines + 1] = tostring(text) end
	tip.AddDoubleLine = function(_, left, right) lines[#lines + 1] = tostring(left) .. " " .. tostring(right) end
	row:GetScript("OnEnter")(row)
	tip.AddLine, tip.AddDoubleLine = nil, nil
	return lines
end

local views, n = P.ViewChips(), 0
for _ in pairs(views.buttons) do n = n + 1 end
check("logspage: eight view chips filling the pane, Players after Summary and no Interrupts", n == 8 and views.buttons.players ~= nil and views.buttons.interrupts == nil
	and views.buttons.players.points[1][4] == rawget(views.buttons.summary, "w") and rawget(views, "w") == PANE and PANE == O.ns.UI.CONTENT_W - 1, n)

-- Healing counted once
Show(kill, "healing", { healing = "all" })
local heal = Rows(lists.meter)
check("logspage: healing is the meter's own, shields not added again", heal[MIA] and heal[MIA].amount == 150000 and heal[TOR] and heal[TOR].amount == 2709
	and heal[PIA] and heal[PIA].amount == 5000, heal[MIA] and heal[MIA].amount)
check("logspage: the strip says how much of it was shields", Strip() == "Total 157.7k, 789 per second, 32.7k of it shields.", Strip())
local said = Tip(lists.meter.rows[1])
check("logspage: a healer's row splits heals and shields", said[1] == "Heals 120.0k, shields 30.0k" and said[2] == "Click for their abilities.", said[1])
Show(kill, "healing", nil, MIA)
local card = lists.card
local absorbs
for _, d in ipairs(card.abilities.list) do
	if Plain(d.spell) == "Absorbs" then absorbs = d end
end
check("logspage: no Absorbs line where the shield is one of the healing spells", card:IsShown() and #card.abilities.list == 3 and absorbs == nil
	and card.tiles[2].value:GetText() == "150.0k" and card.lines[1].text:GetText() == "30.0k of their healing was shields (20%).", #card.abilities.list)
check("logspage: and the report of them has none", not Report():find("Absorbs", 1, true))
Show(wipe, "healing", nil, MIA)
absorbs = nil
for _, d in ipairs(card.abilities.list) do
	if Plain(d.spell) == "Absorbs" then absorbs = d end
end
check("logspage: an Absorbs line where the record found the shields left out of the healing", absorbs ~= nil and absorbs.amount == 40000 and absorbs.pct == "28.6%"
	and card.tiles[2].value:GetText() == "140.0k", card.tiles[2].value:GetText())
check("logspage: and in the report", Report():find("Absorbs 40.0k", 1, true) ~= nil)
Show(kill, "summary")
local sm = lists.summary
check("logspage: the summary's healing counts shields once too", sm.healing.total:GetText() == "157.7k, 789 per second" and sm.healing.rows[1].cells.amount:GetText() == "150.0k",
	sm.healing.total:GetText())

-- Everyone or healers
Show(kill, "healing", { healing = "all" })
check("logspage: healing lists everyone at first", Names(lists.meter) == "Mia Berg,Pia Dal,Tor Vik" and chips.healing:IsShown(), Names(lists.meter))
chips.healing.buttons.healers:GetScript("OnClick")() Run(1)
check("logspage: the Healers chip lists the team's healers and whoever healed more than their damage", ui.healing == "healers" and Names(lists.meter) == "Mia Berg,Pia Dal"
	and chips.healing.buttons.healers.lit, Names(lists.meter))
check("logspage: the healers' report is what the screen shows", (function()
	local text = Report()
	return text:find("Healing, Chillhowl", 1, true) and text:find("2. Pia Dal 5,000", 1, true) and not text:find("Tor Vik", 1, true)
end)())
ui.healing = "all"

-- Players
Show(kill, "players")
local list, order = lists.players.list, {}
for _, d in ipairs(list) do order[#order + 1] = d.heading or d.who end
check("logspage: Players groups by role under headings, each role by its own number", table.concat(order, ",") == "Tanks (1),Olga Strand,Healers (2),Mia Berg,Pia Dal,Damage dealers (2),Tor Vik,Ulla Ek",
	table.concat(order, ","))
check("logspage: each heading gives its role's total", list[1].headingNote == "90.0k taken" and list[3].headingNote == "155.0k healing" and list[6].headingNote == "310.0k damage")
check("logspage: Died has the first death's time, +1 for each one after", list[8].died == "2:00 +1" and list[2].died == "" and list[4].died == "", list[8].died)
check("logspage: every number for every player, healing counted once", list[4].healing == "150.0k" and list[4].hps == "750" and list[7].damage == "260.0k"
	and list[7].dps == "1,300" and list[2].taken == "90.0k" and list[4].dispels == "6" and list[2].dispels == "" and list[5].healing == "5,000")
check("logspage: your own row is marked", lists.players.rows[2].mark:IsShown() and not lists.players.rows[4].mark:IsShown() and not lists.players.rows[1].mark:IsShown())
check("logspage: the strip has the totals", Strip() == "5 players: 455.0k damage (2,275 per second), 157.7k healing, 163.0k taken, 2 deaths.", Strip())
said = Tip(lists.players.rows[8])
check("logspage: a row's tooltip has the top abilities with their share, then the deaths", said[1] == "Damage" and said[2] == "Sinister Strike 60%" and said[3] == "Eviscerate 40%"
	and said[4] == "Died at 2:00 to Flame Breath (4,512)" and said[5] == "Died at 2:30 to Flame Breath (3,900)", table.concat(said, " | "))
check("logspage: Report on Players posts the top damage and the top healing", (function()
	local text = Report()
	return text:find("Players, Chillhowl", 1, true) and text:find("Damage: Tor Vik 260.0k, Olga Strand 120.0k, Ulla Ek 50.0k.", 1, true)
		and text:find("Healing: Mia Berg 150.0k, Pia Dal 5,000, Tor Vik 2,709.", 1, true)
end)())
lists.players.rows[4]:GetScript("OnClick")(lists.players.rows[4], "LeftButton") Run(1)
check("logspage: a healer picked in Players opens their healing", ui.view == "healing" and st.player == MIA and card:IsShown() and strip.back:IsShown())
strip.back:GetScript("OnClick")(strip.back) Run(1)
check("logspage: and Back goes to Players again", ui.view == "players" and st.player == nil and lists.players:IsShown())
lists.players.rows[2]:GetScript("OnClick")(lists.players.rows[2], "LeftButton") Run(1)
check("logspage: a tank opens under Taken, which says plainly what is kept", ui.view == "taken" and st.player == OLGA and card:IsShown() and card.tiles[3].value:GetText() == "90.0k"
	and #card.abilities.list == 0 and card.abilities.empty:GetText():find("one total", 1, true) ~= nil and not Plain(strip.sub:GetText()):find("void", 1, true))
Show(kill, "players")
lists.players.rows[7]:GetScript("OnClick")(lists.players.rows[7], "LeftButton") Run(1)
check("logspage: anyone else opens under Damage", ui.view == "damage" and st.player == TOR and card.abilities.list[1] and Plain(card.abilities.list[1].spell) == "Fireball")
Show(nil, "players")
local whole = Rows(lists.players)
check("logspage: for the whole raid Died counts the deaths", whole[ULLA] and whole[ULLA].died == "2" and whole[OLGA] and whole[OLGA].died == "", whole[ULLA] and whole[ULLA].died)
Show(wipe, "players")
check("logspage: a pull with fewer players lists only them", Names(lists.players) == "Olga Strand,Mia Berg" and lists.players.list[3].heading == "Healers (1)")

-- Dispels and interrupts in one view
Show(kill, "interrupts", { dispels = "dispels" })
check("logspage: an old Interrupts setting opens Dispels on its Interrupts side", ui.view == "dispels" and ui.dispels == "interrupts" and chips.dispels:IsShown()
	and chips.dispels.buttons.interrupts.lit and Names(lists.meter) == "Ulla Ek,Tor Vik" and lists.meter.list[1].amount == 2, Names(lists.meter))
check("logspage: Report reports the side shown", Report():find("Interrupts, Chillhowl (kill 3:20): 1. Ulla Ek 2, 2. Tor Vik 1", 1, true) ~= nil)
chips.dispels.buttons.dispels:GetScript("OnClick")() Run(1)
check("logspage: the Dispels side counts dispels", ui.dispels == "dispels" and Names(lists.meter) == "Mia Berg,Pia Dal" and lists.meter.heads.amountText:GetText() == "Count"
	and Report():find("Dispels, Chillhowl", 1, true) ~= nil)

-- Damage by target
Show(kill, "damage", { damage = "all" })
check("logspage: damage on all targets at first, with the three target chips", chips.bosses:IsShown() and not chips.damage:IsShown() and chips.bosses.buttons.all.lit
	and Names(lists.meter) == "Tor Vik,Olga Strand,Ulla Ek,Pia Dal,Mia Berg" and Strip() == "Total 455.0k, 2,275 per second.", Strip())
local textW = rawget(strip.text, "w")
check("logspage: the strip's text stops short of its chips", chips.bosses.width == 252 and 2 + textW + 8 + chips.bosses.width <= PANE, textW)
Show(kill, "damage", { damage = "enemies" })
local foes = lists.enemies.list
check("logspage: By enemy lists each enemy, a skull for the boss", lists.enemies:IsShown() and not lists.meter:IsShown() and #foes == 2 and foes[1].enemy == "Chillhowl"
	and foes[1].icon ~= nil and foes[2].icon == nil and not lists.enemies.rows[2].cells.icon:IsShown() and lists.enemies.rows[1].cells.icon:IsShown())
check("logspage: with amount, per second and share of the raid's damage", foes[1].amountText == "340.0k" and foes[1].rate == "1,700" and foes[1].pct == "74.7%"
	and Strip() == "Each enemy's share of the raid's 455.0k damage.", foes[1] and foes[1].pct)
check("logspage: Report on By enemy names the enemies", Report():find("Damage by enemy, Chillhowl (kill 3:20): Chillhowl 340.0k, Chillhowl Add 100.0k", 1, true) ~= nil)
Show(old, "damage", { damage = "enemies" })
check("logspage: By enemy works on an older record too, which gets no Bosses chip", lists.enemies:IsShown() and lists.enemies.list[1] and lists.enemies.list[1].enemy == "Gorefang"
	and lists.enemies.list[1].icon ~= nil and chips.damage:IsShown() and not chips.bosses:IsShown() and chips.damage.buttons.enemies.lit)
local opened = L.Open(kill)
if next(opened.boss or {}) == nil then
	print("SKIP  logspage: Bosses, as Logs.Open gives no damage on the boss yet")
else
	check("logspage: Logs.Open gives each player's damage on the boss from vb", opened.boss[3] == 200000 and opened.boss[1] == 100000 and opened.boss[2] == 0)
	Show(kill, "damage", { damage = "bosses" })
	check("logspage: Bosses ranks players by their damage on the boss", chips.bosses.buttons.bosses.lit and lists.meter:IsShown() and Names(lists.meter) == "Tor Vik,Olga Strand,Ulla Ek,Pia Dal"
		and lists.meter.list[1].amount == 200000 and lists.meter.list[1].rate == "1,000", Names(lists.meter))
	check("logspage: and the strip says how much of the raid's damage went into bosses", Strip() == "Damage to bosses 340.0k of 455.0k (75%).", Strip())
	check("logspage: Report on Bosses says so", Report():find("Damage to bosses, Chillhowl (kill 3:20): 1. Tor Vik 200.0k", 1, true) ~= nil)
	Show(old, "damage")
	check("logspage: a record without it shows all targets, the choice kept for the next", ui.damage == "bosses" and not chips.bosses:IsShown() and chips.damage.buttons.all.lit
		and lists.meter:IsShown() and lists.meter.list[1].amount == 150000)
end
ui.damage = "all"

-- Taken, and the game's avoidable mark, empty on Forever
Show(kill, "taken", { taken = "players" })
local taken = Rows(lists.meter)
check("logspage: Taken has a Per second column for every player", lists.meter:IsShown() and lists.meter.heads.rate:GetText() == "Per second" and lists.meter.heads.amountText:GetText() == "Taken"
	and taken[OLGA].rate == "450" and taken[PIA].rate == "40" and taken[MIA].rate == "100")
check("logspage: no avoidable column when nothing was marked avoidable", not lists.avoid:IsShown() and lists.meter.heads.avoid == nil and Strip() == "Total 163.0k, 815 per second.", Strip())
Show(kill, "taken", { taken = "abilities" })
check("logspage: Taken by ability says nothing of marks no entry has", Strip() == "Total 60.0k, 300 per second." and not Plain(lists.spells.list[1].spell):find("avoidable", 1, true), Strip())
Show(wipe, "summary")
check("logspage: a wipe's summary says nothing of avoidable damage when nothing was marked", sm.taken.title:GetText() == "Damage taken (by player)"
	and not Plain(sm.taken.rows[1].cells.who:GetText()):find("avoidable", 1, true))
Show(marked, "taken", { taken = "players" })
check("logspage: a record with avoidable damage gets the column", lists.avoid:IsShown() and not lists.meter:IsShown() and Rows(lists.avoid)[ULLA].avoid == "9,000"
	and Rows(lists.avoid)[OLGA].avoid == "" and lists.avoid.heads.avoid:GetText() == "Avoidable")
Show(marked, "taken", { taken = "abilities" })
check("logspage: and the game's marks are named", Strip() == "Total 20.0k. Avoidable and deadly are the game's own marks." and Plain(lists.spells.list[1].spell):find("avoidable", 1, true) ~= nil, Strip())
Show(marked, "summary")
check("logspage: and the summary tags the ability the game marked", sm.taken.title:GetText() == "Damage taken" and Plain(sm.taken.rows[1].cells.who:GetText()):find("avoidable", 1, true) ~= nil)

-- The summary: three tiles, four panels, then you, the team and a hint
local function Cells(panel, i)
	local r = panel.rows[i]
	if not r or not r:IsShown() then return "" end
	local out = {}
	for _, key in ipairs({ "rank", "time", "who", "amount", "rate", "blow" }) do
		local cell = r.cells[key]
		if cell and cell:GetText() ~= "" then out[#out + 1] = Plain(cell:GetText()) end
	end
	if r.note:GetText() ~= "" then out[#out + 1] = r.note:GetText() end
	return table.concat(out, " ")
end
local function NoIcons(text) return (Plain(text):gsub("|T.-|t ?", "")) end
Show(kill, "summary")
local tiles = sm.tiles
check("logspage: a kill's tiles: its time, the deaths and when the first came, and how much of the damage went into the boss",
	tiles[1].label:GetText() == "Kill time" and tiles[1].value:GetText() == "3:20" and tiles[2].value:GetText() == "2" and tiles[2].note:GetText() == "of 5, first at 2:00"
	and tiles[3].value:GetText() == "2,275" and tiles[3].note:GetText() == "75% on Chillhowl", tiles[2].note:GetText() .. " | " .. tiles[3].note:GetText())
check("logspage: the damage panel ranks the players with amount and per second, its total in the heading", sm.damage.title:GetText() == "Damage done"
	and sm.damage.total:GetText() == "455.0k, 2,275 per second" and Cells(sm.damage, 1) == "1 Tor Vik 260.0k 1,300" and Cells(sm.damage, 5) == "5 Mia Berg 5,000 25", Cells(sm.damage, 1))
check("logspage: the healing panel likewise, with only those who healed", sm.healing.title:GetText() == "Healing" and Cells(sm.healing, 1) == "1 Mia Berg 150.0k 750"
	and Cells(sm.healing, 3) == "3 Tor Vik 2,709 14" and not sm.healing.rows[4]:IsShown(), Cells(sm.healing, 3))
check("logspage: damage taken by ability, each a share of all the damage taken", sm.taken.title:GetText() == "Damage taken" and sm.taken.total:GetText() == "163.0k"
	and Cells(sm.taken, 1) == "Flame Breath 60.0k 36.8%" and sm.taken.rows[1].cells.icon:IsShown() and not sm.taken.rows[2]:IsShown(), Cells(sm.taken, 1))
check("logspage: the deaths panel has each death's time, the player and what killed them", sm.deaths.title:GetText() == "Deaths" and sm.deaths.total:GetText() == "2 of 5"
	and Cells(sm.deaths, 1) == "2:00 Ulla Ek Flame Breath" and Cells(sm.deaths, 2) == "2:30 Ulla Ek Flame Breath" and not sm.deaths.rows[3]:IsShown(), Cells(sm.deaths, 1))
check("logspage: the You line ranks you by your main number", sm.you:IsShown() and sm.you.text:GetText() == "You: 2nd of 5 in damage (600 per second, 26.4%).", sm.you.text:GetText())
check("logspage: the team line counts the roles and names who dispelled and interrupted",
	NoIcons(sm.team.text:GetText()) == "1 tank, 2 healers, 2 damage dealers. Dispels: Mia Berg 6, Pia Dal 2. Interrupts: Ulla Ek 2, Tor Vik 1.", NoIcons(sm.team.text:GetText()))
check("logspage: no hint on a kill", sm.hint.text:GetText() == "" and not sm.text:IsShown())
said = Tip(sm.deaths.rows[1])
check("logspage: pointing at a death in the panel gives its last hits", said[1] == "Died at 2:00" and (said[3] or ""):find("Killing blow: Flame Breath", 1, true) ~= nil, said[1])
check("logspage: Report on Summary posts the result, the top damage and healing, and the first deaths", Report():find("Chillhowl (kill 3:20). Damage: Tor Vik 260.0k, Olga Strand 120.0k, "
	.. "Ulla Ek 50.0k. Healing: Mia Berg 150.0k, Pia Dal 5,000, Tor Vik 2,709. First deaths: Ulla Ek 2:00 Flame Breath, Ulla Ek 2:30 Flame Breath.", 1, true) ~= nil)
sm.damage.rows[1]:GetScript("OnClick")(sm.damage.rows[1]) Run(1)
check("logspage: a name in the summary opens their card", ui.view == "damage" and st.player == TOR and st.back == "summary" and card:IsShown() and strip.back:IsShown())
strip.back:GetScript("OnClick")(strip.back) Run(1)
check("logspage: and Back goes to the summary again", ui.view == "summary" and st.player == nil and sm:IsShown())
sm.taken.rows[1]:GetScript("OnClick")(sm.taken.rows[1]) Run(1)
check("logspage: an ability opens Taken by ability", ui.view == "taken" and ui.taken == "abilities" and st.player == nil and lists.spells:IsShown())
Show(kill, "summary")
sm.deaths.rows[2]:GetScript("OnClick")(sm.deaths.rows[2]) Run(1)
check("logspage: a death opens Deaths with its recap pinned", ui.view == "deaths" and P.Current().death == 2 and lists.recap:IsShown() and not lists.deaths:IsShown())
strip.back:GetScript("OnClick")(strip.back) Run(1)
check("logspage: and Back from it goes to the summary again", ui.view == "summary" and st.death == nil and sm:IsShown() and not lists.recap:IsShown())
Show(kill, "summary")
sm.healing.head:GetScript("OnClick")(sm.healing.head) Run(1)
check("logspage: a panel's heading opens its whole list", ui.view == "healing" and st.player == nil and lists.meter:IsShown())
Show(wipe, "summary")
check("logspage: a wipe's first tile is the boss health left, a question mark until the guild kills it", tiles[1].label:GetText() == "Boss health left" and tiles[1].value:GetText() == "?"
	and tiles[2].value:GetText() == "0" and tiles[2].note:GetText() == "of 2" and tiles[3].note:GetText() == "", tiles[1].value:GetText())
check("logspage: healing on a record that kept the shields apart adds them, once", sm.healing.total:GetText() == "140.0k, 1,400 per second" and Cells(sm.healing, 1) == "1 Mia Berg 140.0k 1,400",
	sm.healing.total:GetText())
check("logspage: damage taken by player where no abilities were kept", sm.taken.title:GetText() == "Damage taken (by player)" and sm.taken.total:GetText() == "60.0k"
	and Cells(sm.taken, 1) == "1 Olga Strand 50.0k 83.3%" and Cells(sm.taken, 2) == "2 Mia Berg 10.0k 16.7%", Cells(sm.taken, 1))
check("logspage: a pull nobody died in says so", Cells(sm.deaths, 1) == "Nobody died." and sm.deaths.total:GetText() == "0 of 2" and not sm.deaths.rows[2]:IsShown())
check("logspage: and you were the only one doing damage", sm.you.text:GetText() == "You: 1st of 1 in damage (800 per second, 100.0%).", sm.you.text:GetText())
-- Everything in the summary inside the pane and clear of each other
local function Spot(f)
	local p = f.points[1]
	return { x = p[4], y = -p[5], w = rawget(f, "w"), h = rawget(f, "h") }
end
local spots, inside = {}, true
for _, f in ipairs({ tiles[1], tiles[2], tiles[3], sm.damage, sm.healing, sm.taken, sm.deaths, sm.you, sm.team, sm.hint }) do spots[#spots + 1] = Spot(f) end
for i, a in ipairs(spots) do
	if a.x < 0 or a.y < 0 or a.x + a.w > PANE or a.y + a.h > rawget(sm, "h") then inside = false end
	for j = i + 1, #spots do
		local b = spots[j]
		if a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h then inside = false end
	end
end
for _, panel in ipairs(sm.panels) do
	for _, r in ipairs(panel.rows) do
		for _, cell in pairs(r.cells) do
			local x, w = cell.points[1][4], rawget(cell, "w") or 0
			if x < 0 or x + w > rawget(panel, "w") then inside = false end
		end
	end
end
check("logspage: the summary's tiles, panels and lines fit the pane without overlapping", inside and rawget(sm, "h") == 371 and Spot(sm.hint).y + 16 <= 371)

-- Every new list fits the pane: each column inside it, left of the scroll bar
local fits = true
for _, t in ipairs({ lists.players, lists.enemies, lists.avoid, lists.meter }) do
	for _, cell in pairs(t.rows[1].cells) do
		local x, w = cell.points[1][4], rawget(cell, "w") or 0
		if x < 0 or x + w > PANE - 10 then fits = false end
	end
	if rawget(t, "w") ~= PANE then fits = false end
end
check("logspage: every column of the lists sits inside the pane", fits)

-- The fight list by boss: Khalith pulled four times, a pull of Bandalar between two of them
local function Held(...)
	local out = {}
	for _, r in ipairs({ ... }) do out[r.id] = r end
	return out
end
local function Team() return { { OLGA, "W", 100000, 0, 0, 40000 }, { MIA, "I", 1000, 60000, 0, 10000, 3 }, { TOR, "M", 200000, 0, 0, 8000 } } end
local ame = Record(3010, "Amethrax", 9000, 1, 353, Team())
local k1 = Record(3011, "Khalith", 8000, 0, 200, Team(), { hp = 40 })
local band = Record(3012, "Bandalar", 7600, 0, 90, { { MIA, "I", 0, 20000 }, { TOR, "M", 50000 } })
local k2 = Record(3011, "Khalith", 7400, 0, 200, Team(), { hp = 8, x = Deaths({ { 3, 60, 18435, 5000 }, { 1, 61, 18435, 5000 }, { 2, 120, 10151, 3000 } }) })
local k3 = Record(3011, "Khalith", 7000, 0, 200, Team())
local k4 = Record(3011, "Khalith", 6500, 1, 200, Team())
local junk = Record(0, "Trash", 8500, nil, 300, { { OLGA, "W", 9000 }, { TOR, "M", 20000 } }, { np = 3 })
O.ns.G().logs = Held(ame, k1, band, k2, k3, k4, junk)
st.raid, st.fight, st.pick, st.player, st.back, st.newest = nil, nil, nil, nil, nil, nil
ui.view = "summary"
O.ns.UI.Refresh() Run(1)
local fights, watch = P.Fights()
local function Order()
	local out = {}
	for _, d in ipairs(fights.items()) do
		out[#out + 1] = d.heading and ("[" .. d.heading .. ": " .. d.headingNote .. "]") or (d.text .. ((d.result or "") ~= "" and (" " .. d.result) or ""))
	end
	return table.concat(out, ", ")
end
local function Item(text)
	for _, d in ipairs(fights.items()) do
		if d.text == text then return d end
	end
end
-- The fight dropdown opened: its titles, lines and entries in order
local function Menu()
	local out, root = {}, {}
	function root:CreateTitle(text) out[#out + 1] = { kind = "title", text = text } end
	function root:CreateDivider() out[#out + 1] = { kind = "line", text = "" } end
	function root:CreateRadio(text, on, pick)
		local e = { kind = "entry", text = text, on = on, pick = pick }
		out[#out + 1] = e
		return { SetTooltip = function(_, fn) e.tip = fn end }
	end
	rawget(fights.pick, "menuSetup")(fights.pick, root)
	return out
end
-- The first entry that begins with text
local function Entry(text)
	for _, e in ipairs(Menu()) do
		local plain = Plain(e.text)
		if e.kind == "entry" and (plain == text or plain:sub(1, #text + 2) == text .. "  ") then return e end
	end
end
local function Pick(text)
	Entry(text).pick() Run(1)
end
-- What an entry's tooltip says, after its title
local function MenuTip(e)
	local lines = {}
	if e and e.tip then e.tip({ SetText = function() end, AddLine = function(_, text) lines[#lines + 1] = text end }) end
	return lines
end
check("logspage: a boss pulled more than once gets a heading, its pulls by number and an entry for all of them, with trash and the whole raid last",
	Order() == "Amethrax Kill, [Khalith: killed on pull 4], Pull 1 40%, Pull 2 8.0%, Pull 3 ?, Pull 4 Kill, All 4 pulls, Bandalar Wipe, Trash, Whole raid", Order())
O.ns.db.bossNames = { [ame.e] = "Amethrax Here" }
O.ns.UI.Refresh() Run(1)
check("logspage: a boss goes by the name this client knows it by, whatever language the record came in", Item("Amethrax Here") ~= nil and Item("Amethrax") == nil, Order())
O.ns.db.bossNames = nil
O.ns.UI.Refresh() Run(1)
check("logspage: the page opens on the newest pull by start time, not on the last boss entry", st.fight == k4.id and P.Current().item.fight == k4)
check("logspage: a pull's entry gives its length and when it began, and the entry for all of them how they went",
	Item("Pull 1").textSub == "3:20, " .. os.date("%H:%M", k1.a) and Item("Amethrax").textSub == "5:53, " .. os.date("%H:%M", ame.a)
	and Item("All 4 pulls").textSub == "1 kill, 3 wipes, 13:20" and Item("Trash").textSub == "3 pulls, 5:00", Item("All 4 pulls").textSub)
check("logspage: the fight is picked from a dropdown, its name on it, with a step to each side", fights.pick ~= nil and fights.pick:IsShown() and fights.prev:IsShown() and fights.next:IsShown())
local kinds = {}
for _, e in ipairs(Menu()) do kinds[#kinds + 1] = e.kind == "entry" and Plain(e.text):match("^(%S+)") or e.kind end
check("logspage: the dropdown starts with the raid's tally, a line between the groups, each boss pulled more than once under its heading",
	table.concat(kinds, ",") == "title,line,Amethrax,line,title,Pull,Pull,Pull,Pull,All,line,Bandalar,line,Trash,Whole" and Menu()[1].text == "2 kills, 4 wipes",
	table.concat(kinds, ","))
local menu = Menu()
check("logspage: the heading names the boss with how its pulls went, and cannot be picked", menu[5].kind == "title" and Plain(menu[5].text) == "Khalith  killed on pull 4" and menu[5].pick == nil)
check("logspage: an entry gives the pull, how it went and when: a kill in green, a wipe's health left in amber, a muted question mark while it is not known",
	Plain(Entry("Pull 1").text) == "Pull 1  40%  3:20, " .. os.date("%H:%M", k1.a) and Entry("Pull 4").text:find("|cff4dd959Kill|r", 1, true) ~= nil
	and Entry("Pull 1").text:find("|cffff993340%|r", 1, true) ~= nil and Entry("Pull 3").text:find("|cff948a78?|r", 1, true) ~= nil
	and Plain(Entry("All 4 pulls").text) == "All 4 pulls  1 kill, 3 wipes, 13:20", Entry("Pull 1").text)
check("logspage: the pull shown is the one checked", Entry("Pull 4").on() and not Entry("Pull 1").on())
said = MenuTip(Entry("Pull 3"))
check("logspage: a question mark says when the boss's health becomes known", said[1] == "Boss health is known after the guild's first kill.", said[1])
check("logspage: and a pull alone on its boss, as a wipe, says so too", MenuTip(Entry("Bandalar"))[1] == "Boss health is known after the guild's first kill." and MenuTip(Entry("Pull 2"))[1] == nil)
-- A long menu opens scrolled to the fight shown: where it is among all the menu's lines
do
	local menu, at = Menu(), nil
	for i, e in ipairs(menu) do
		if e.kind == "entry" and e.on() then at = i end
	end
	local asked
	local box = { IsShown = function() return true end, ScrollToElementDataIndex = function(_, i, align) asked = { i, align } end }
	fights.scroll({ menu = { ScrollBox = box } })
	check("logspage: the dropdown opens scrolled to the fight shown, centred", at ~= nil and fights.at() == at and asked and asked[1] == at and asked[2] == 0.5, tostring(at) .. "/" .. tostring(fights.at()))
	asked = nil
	box.IsShown = function() return false end
	fights.scroll({ menu = { ScrollBox = box } })
	fights.scroll({})
	check("logspage: a short menu, or none open, is left alone", asked == nil)
end
-- The steps go through the entries in the dropdown's order, past the headings
local function Step(b) b:GetScript("OnClick")(b) Run(1) end
Pick("Pull 1")
Step(fights.next)
check("logspage: the step after goes to the next entry", st.fight == k2.id)
Step(fights.prev)
Step(fights.prev)
check("logspage: and the step before past the heading to the boss before", st.fight == ame.id and fights.prev.disabled == true and fights.next.disabled ~= true)
Pick("Whole raid")
check("logspage: there is no step after the last entry", st.fight == "all" and fights.next.disabled == true and fights.prev.disabled ~= true)
local title = P.Title()
Pick("Pull 2")
check("logspage: a pull of a boss pulled more than once is titled with its number", st.fight == k2.id and title:GetText() == "Khalith, pull 2", title:GetText())
check("logspage: a wipe at 8% gets the hint that it was close, and you died in it", sm.hint.text:GetText() == "Close: the boss had 8.0% left. A little more damage would do it."
	and tiles[1].value:GetText() == "8.0%" and tiles[1].note:GetText() == "best pull" and sm.you.text:GetText() == "You: 2nd of 3 in damage (500 per second, 33.2%), died at 1:01 to Flame Breath.",
	sm.you.text:GetText())
check("logspage: deaths after the wipe began are dimmed", sm.deaths.rows[2].data.late == false and sm.deaths.rows[3].data.late == true)
check("logspage: a small team in words", NoIcons(sm.team.text:GetText()) == "1 tank, 1 healer, 1 damage dealer. Dispels: Mia Berg 3. No interrupts.", NoIcons(sm.team.text:GetText()))
Pick("Bandalar")
check("logspage: no You line for a pull you were not in", not sm.you:IsShown() and sm.team:IsShown())

-- All the pulls on a boss as one
Pick("All 4 pulls")
local cur = P.Current()
local function Of(sum, name, key)
	for i, n in ipairs(sum.names) do
		if n == name then return sum.v[key][i] end
	end
end
check("logspage: All 4 pulls is the four pulls added up", cur.item.text == "All 4 pulls" and #cur.item.records == 4 and cur.item.group and Of(cur.sum, OLGA, "d") == 400000
	and Of(cur.sum, MIA, "x") == 12 and #cur.sum.deaths == 3, Of(cur.sum, OLGA, "d"))
check("logspage: its summary has the fight time, how the pulls went, and each death's pull", title:GetText() == "Khalith, all 4 pulls" and tiles[1].label:GetText() == "Fight time"
	and tiles[1].value:GetText() == "13:20" and tiles[1].note:GetText() == "killed on pull 4" and Cells(sm.deaths, 1) == "#2 1:00 Tor Vik Flame Breath" and sm.deaths.total:GetText() == "3",
	Cells(sm.deaths, 1))
check("logspage: Report on it names the boss and all its pulls", Report():find("Khalith, all 4 pulls. Damage: Tor Vik 800.0k, Olga Strand 400.0k, Mia Berg 4,000. Healing: Mia Berg 240.0k.", 1, true) ~= nil)
for _, view in ipairs({ "players", "why", "damage", "healing", "taken", "deaths", "dispels", "summary" }) do
	ui.view = view
	O.ns.UI.Refresh() Run(1)
	if view == "damage" then check("logspage: every view works on it, as Damage", lists.meter:IsShown() and lists.meter.list[1].who == TOR and lists.meter.list[1].amount == 800000) end
	if view == "players" then check("logspage: and Players, where Died counts the deaths", Rows(lists.players)[OLGA].died == "1") end
	if view == "why" then
		local why = P.Why()
		local bars, marked = 0, false
		for _, b in ipairs(why.pulls.bars) do
			if b:IsShown() then bars = bars + 1 end
			if b:IsShown() and b.mark:IsShown() then marked = true end
		end
		local lines = why.reasons.rows
		check("logspage: and Why we wiped, with every pull on the boss and what ended each", why.pulls:IsShown() and bars == 4 and not marked and not why.bosses:IsShown()
			and not why.timeline:IsShown() and why.reasons.head:GetText() == "Each pull" and lines[1].title:GetText() == "Pull 1: wipe at 40% after 3:20" and lines[1].detail:GetText() == "Nobody died."
			and lines[2].detail:GetText() == "Flame Breath killed 2 of the first 2." and lines[3].title:GetText() == "Pull 3: wipe after 3:20"
			and lines[4].title:GetText() == "Pull 4: killed in 3:20" and lines[4].detail:GetText() == "Nobody died.", lines[2].detail:GetText())
		lines[2]:GetScript("OnClick")(lines[2]) Run(1)
		check("logspage: a pull's line there opens it", st.fight == k2.id and why.timeline:IsShown())
		Pick("All 4 pulls")
	end
end
check("logspage: and none of them errs", not ERRORS)
local del = P.DeleteButton()
del:GetScript("OnClick")(del) Run(1)
local box = O.ns.UI.confirmBox
check("logspage: an officer deleting it is asked first, with the boss and how many pulls named", del:IsShown() and box and box:IsShown() and box.title:GetText() == "Delete all 4 pulls of Khalith?"
	and box.detail:GetText():find("The other bosses and the trash stay.", 1, true) ~= nil, box and box.title:GetText())
box.yes:GetScript("OnClick")(box.yes) Run(5)
local kept = O.ns.G().logs
check("logspage: and only those four pulls go", not kept[k1.id] and not kept[k2.id] and not kept[k3.id] and not kept[k4.id] and kept[ame.id] and kept[band.id] and kept[junk.id])

-- Following new pulls: Onyxia, half her health gone in the first
local function Ony(ago, k, damage)
	return Record(1084, "Onyxia", ago, k, 200, Team(), { z = "Onyxia's Lair", en = "Onyxia:" .. B36(damage) })
end
local o1, o2, o3, o4, o5 = Ony(5000, 0, 3022124), Ony(4600, 0, 4000000), Ony(4200, 0, 5000000), Ony(3800, 0, 5500000), Ony(3400, 1, 6044247)
O.ns.G().logs = Held(o1, o2)
st.raid, st.fight, st.pick, st.player, st.back, st.newest = nil, nil, nil, nil, nil, nil
O.ns.UI.Refresh() Run(1)
check("logspage: a wipe's entry gives the phase it ended in, where the boss has phases", st.fight == o2.id and Item("Pull 1").textSub == "3:20, " .. os.date("%H:%M", o1.a) .. ", phase 2"
	and Item("Pull 1").result == "50%", Item("Pull 1").textSub)
O.ns.G().logs = Held(o1, o2, o3)
O.ns.UI.Refresh() Run(1)
check("logspage: on the newest pull when a newer one lands, the page moves to it", st.fight == o3.id and P.Current().item.fight == o3)
Pick("Pull 1")
O.ns.G().logs = Held(o1, o2, o3, o4)
O.ns.UI.Refresh() Run(1)
check("logspage: an older pull picked stays when a new one lands", st.fight == o1.id)
Pick("Pull 4")
ui.view, st.player = "damage", TOR
O.ns.UI.Refresh() Run(1)
O.ns.G().logs = Held(o1, o2, o3, o4, o5)
O.ns.UI.Refresh() Run(1)
check("logspage: and picking the newest again follows again, with the view and the player kept", st.fight == o5.id and ui.view == "damage" and st.player == TOR and card:IsShown())
ui.view, st.player = "summary", nil

-- A pull still being read, in the raid being recorded
local plain, here = L.Pending, L.Here
L.Pending = function() return 1 end
L.Here = function() return false end
O.ns.UI.Refresh() Run(1)
local function LastLine()
	local menu = Menu()
	return menu[#menu]
end
check("logspage: a pull being read on a raid you are not in says nothing", not fights.reading:IsShown() and Plain(LastLine().text) ~= "Reading the last pull...")
L.Here = function() return true end
O.ns.UI.Refresh() Run(1)
local last = LastLine()
check("logspage: while a pull waits for its numbers, a muted note beside the steps says so, and the dropdown ends with it", fights.reading:IsShown()
	and fights.reading:GetText() == "Reading the last pull..." and last.kind == "title" and last.text == "|cff948a78Reading the last pull...|r")
check("logspage: it cannot be picked, and the pull shown stays", last.pick == nil and st.fight == o5.id)
local was = fights.reading:IsShown()
L.Pending = function() return 0 end
watch:GetScript("OnUpdate")(watch, 1.2) Run(1)
check("logspage: the note goes once the pull is read, the page looking by itself", was and not fights.reading:IsShown() and Plain(LastLine().text) ~= "Reading the last pull...")
L.Pending = function() return 1 end
watch:GetScript("OnUpdate")(watch, 0.5) Run(1)
local early = fights.reading:IsShown()
watch:GetScript("OnUpdate")(watch, 0.6) Run(1)
check("logspage: and comes back within a second of a pull starting to wait", not early and fights.reading:IsShown())
L.Pending, L.Here = plain, here
O.ns.UI.Refresh() Run(1)

-- You as a healer, in a pull with more deaths than the panel has rows. Ids go by start and recorder,
-- so these pulls start apart from the others.
local big = Record(3014, "Gloomfang", 2700, 0, 100, {
	{ OLGA, "W", 1000, 50000, 0, 5000 }, { MIA, "I", 2000, 40000 }, { TOR, "M", 90000 }, { ULLA, "R", 60000 },
	{ PIA, "D", 30000, 10000 }, { "Ari Lund", "H", 20000 }, { "Bo Nygren", "L", 20000 }, { "Cai Holm", "W", 20000 },
}, { z = "Gloom Hollow", x = Deaths({ { 2, 10, 10151, 900 }, { 3, 20, 10151, 900 }, { 4, 30, 10151, 900 }, { 5, 40, 10151, 900 }, { 6, 50, 10151, 900 }, { 7, 60, 10151, 900 }, { 8, 70, 10151, 900 } }) })
O.ns.G().logs = Held(big)
Show(big, "summary")
check("logspage: someone healing more than their damage is ranked by their healing", sm.you.text:GetText() == "You: 1st of 3 in healing (500 per second, 50.0%).", sm.you.text:GetText())
check("logspage: more deaths than rows end in a row for the rest", Cells(sm.deaths, 4) == "0:40 Pia Dal Fireball" and Cells(sm.deaths, 5) == "+3 more" and sm.deaths.total:GetText() == "7 of 8",
	Cells(sm.deaths, 5))
sm.deaths.rows[5]:GetScript("OnClick")(sm.deaths.rows[5]) Run(1)
check("logspage: which opens Deaths", ui.view == "deaths" and #lists.deaths.list == 7)

-- A pull whose numbers the game kept hidden
local hid = Record(3013, "Gloomfang", 2900, 0, 100, {}, { z = "Gloom Hollow" })
O.ns.G().logs = Held(hid)
Show(hid, "summary")
check("logspage: a pull with its numbers hidden has only that to say", sm.text:IsShown() and sm.text:GetText():find("numbers hidden", 1, true) ~= nil and not tiles[1]:IsShown()
	and not sm.damage:IsShown() and not sm.you:IsShown() and not sm.hint:IsShown(), sm.text:GetText())

-- The player card and the deaths: Grimtusk pulled three times, five deaths in the last. A death is
-- { index, seconds in, hits }, its hits newest first as { tenths of a second before it, spell, amount,
-- overkill, health % before the hit }.
do
	NAMES[15245], NAMES[11672] = "Shadow Bolt Volley", "Corruption"
	local function Recaps(list)
		local out = {}
		for _, d in ipairs(list) do
			local parts = { d[1] .. "," .. B36(d[2] * 10) }
			for _, h in ipairs(d[3]) do parts[#parts + 1] = table.concat({ B36(h[1]), B36(h[2]), B36(h[3]), B36(h[4]), h[5] and B36(h[5]) or "", "0", "Grimtusk" }, ",") end
			out[#out + 1] = table.concat(parts, "/")
		end
		return table.concat(out, ";")
	end
	-- Olga tanks and Pia heals by the team plan, Mia heals more than she hits; Tor is in some pulls
	local function Team(tor)
		local t = { { OLGA, "W", 50000, 0, 0, 40000 }, { MIA, "I", 2000, 80000, 5000, 10000, 2 }, { ULLA, "R", 60000, 0, 0, 20000 }, { PIA, "D", 4000, 50000, 0, 5000 } }
		if tor then table.insert(t, 3, { TOR, "M", tor, 0, 0, 8000 }) end
		return t
	end
	-- Not 7000 seconds ago: Khalith's third pull began then, and a record's id is its start and recorder
	local amb = Record(3021, "Amberhide", 7100, 1, 120, Team(90000), { z = "Grim Hold", x = Recaps({ { 4, 60, { { 0, 10151, 3000, 200, 70 } } } }) })
	local g1 = Record(3020, "Grimtusk", 6000, 0, 100, Team(100000), { z = "Grim Hold", x = Recaps({ { 4, 20, { { 0, 18435, 4000, 500, 80 }, { 3000, 10151, 700, 0, 100 } } } }) })
	local g2 = Record(3020, "Grimtusk", 5600, 0, 100, Team(), { z = "Grim Hold" })
	local g3 = Record(3020, "Grimtusk", 5200, 0, 100, Team(150000), {
		z = "Grim Hold", vb = List({ 30000, 0, 120000, 40000, 0 }), sd = Spells({ [3] = { { 10151, 100000 }, { 10181, 40000 } } }),
		x = Recaps({
			-- A small killing blow after a big hit, twice: the big hit is the cause
			{ 4, 30, { { 0, 11672, 200, 50, 4 }, { 8, 15245, 3200, 0, 70 }, { 40, 10151, 500, 0, 100 } } },
			{ 3, 45, { { 0, 11672, 150, 20, 3 }, { 10, 15245, 3000, 0, 65 }, { 30, 15245, 300, 0, 100 } } },
			-- From 96% in 1.8 seconds, healed between the first two hits
			{ 5, 48, { { 0, 15245, 2000, 500, 30 }, { 12, 10151, 1500, 0, 60 }, { 18, 10151, 1200, 0, 96 }, { 50, 10181, 800, 0, 100 } } },
			-- Raised and killed again in one hit from full health
			{ 4, 50, { { 0, 18435, 6000, 1000, 100 } } },
			-- Under 95% in every hit kept
			{ 2, 52, { { 0, 10151, 900, 100, 20 }, { 35, 10151, 1000, 0, 50 } } },
		}),
	})
	O.ns.G().logs = Held(amb, g1, g2, g3)
	ui.cut = nil
	local cuts, rc, why = chips.deaths, lists.recap, P.Why()
	local tonight = os.date("%d %b", amb.a) == os.date("%d %b", O.ns.Now()) and "This boss tonight" or "This boss in this raid"
	local function Said()
		local lines, plain = {}, O.env.SendChatMessage
		O.env.SendChatMessage = function(text, kind) lines[#lines + 1] = text plain(text, kind) end
		Report()
		O.env.SendChatMessage = plain
		return table.concat(lines, " ")
	end
	local function Reasons()
		local cur, out = P.Current(), {}
		for _, r in ipairs(P.Reasons(cur.raid, cur.item.fight, cur.sum)) do out[#out + 1] = Plain(r.title) end
		return table.concat(out, " | ")
	end
	local function Death(i)
		local d = lists.deaths.list[i]
		return d and table.concat({ d.at, Plain(d.who), Plain(d.spell), d.hit, d.over, d.taken }, " | ") or ""
	end
	local function Late()
		local out = {}
		for i, d in ipairs(lists.deaths.list) do out[i] = d.late and "x" or "-" end
		return table.concat(out)
	end
	local function Hit(i)
		local row = rc.rows[i]
		if not row:IsShown() then return "" end
		return table.concat({ row.time:GetText(), row.name:GetText(), row.amount:GetText(), row.tag:GetText(), row.before:GetText() }, " | ")
	end

	-- The card, opened from Players
	Show(g3, "players")
	local row
	for _, r in ipairs(lists.players.rows) do
		if r:IsShown() and r.data and r.data.who == TOR then row = r end
	end
	row:GetScript("OnClick")(row, "LeftButton") Run(1)
	check("logspage: a name in Players opens their card on their role's tab, the strip saying who they are", ui.view == "damage" and st.player == TOR and st.back == "players"
		and card:IsShown() and not lists.meter:IsShown() and strip.tabs:IsShown() and strip.tabs.buttons.damage.lit and Strip() == TOR
		and strip.sub:IsShown() and strip.sub:GetText() == "Mage, damage dealer, 1st of 2 damage dealers", strip.sub:GetText())
	local tiles = card.tiles
	check("logspage: the card's tiles: damage and healing with per second, damage taken with its rank, and their death with its cause",
		tiles[1].value:GetText() == "150.0k" and tiles[1].note:GetText() == "1,500 per second" and tiles[2].value:GetText() == "0" and tiles[2].note:GetText() == ""
		and tiles[3].value:GetText() == "8,000" and tiles[3].note:GetText() == "4th most of 5" and tiles[4].label:GetText() == "Died" and tiles[4].value:GetText() == "0:45"
		and tiles[4].note:GetText() == "Shadow Bolt Volley", tiles[3].note:GetText() .. " | " .. tiles[4].note:GetText())
	check("logspage: the card's lines: their damage that went into the boss, their death, and their figure on each pull of the boss tonight",
		card.lines[1].text:GetText() == "80% of their damage went into Grimtusk." and card.lines[2].text:GetText() == "Died at 0:45 to Shadow Bolt Volley from Grimtusk (3,000), finished by Corruption."
		and Plain(card.lines[3].text:GetText()) == tonight .. ": 1,000 / - / 1,500 damage per second, best on pull 3."
		and card.lines[3].text:GetText():find("|cffffd1001,500|r", 1, true) ~= nil, Plain(card.lines[3].text:GetText()))
	local ab = card.abilities.list
	check("logspage: the card's abilities with amount, per second and share, the rest as other abilities", #ab == 3 and Plain(ab[1].spell) == "Fireball" and ab[1].amountText == "100.0k"
		and ab[1].rate == "1,000" and ab[1].pct == "66.7%" and Plain(ab[3].spell) == "Other abilities" and ab[3].amountText == "10.0k" and ab[3].rate == "100" and ab[3].pct == "6.7%", #ab)
	check("logspage: Report from the card posts their abilities", Said():find("Tor Vik, damage, Grimtusk (wipe, 1:40): Fireball 100.0k, Frostbolt 40.0k", 1, true) ~= nil)
	local said = Tip(card.lines[2])
	check("logspage: pointing at the death line gives its last hits", said[1] == "Died at 0:45" and said[#said] == "Click for the whole recap.", said[1])

	-- The card stays while moving between the views that show players
	strip.tabs.buttons.healing:GetScript("OnClick")() Run(1)
	check("logspage: the card's Healing tab moves to Healing with the card kept", ui.view == "healing" and st.player == TOR and card:IsShown() and strip.tabs.buttons.healing.lit
		and Plain(card.lines[3].text:GetText()) == tonight .. ": 0 / - / 0 healing per second.", Plain(card.lines[3].text:GetText()))
	check("logspage: someone who did no healing is told so plainly", #card.abilities.list == 0 and card.abilities.empty:GetText() == "They did no healing here.",
		card.abilities.empty:GetText())
	views.buttons.taken:GetScript("OnClick")() Run(1)
	check("logspage: the view tabs keep it too: Taken shows its Taken tab, saying plainly what was kept", ui.view == "taken" and st.player == TOR and card:IsShown()
		and strip.tabs.buttons.taken.lit and #card.abilities.list == 0 and card.abilities.empty:GetText():find("one total", 1, true) ~= nil)
	check("logspage: Report there posts their damage taken", Said():find("Tor Vik, damage taken, Grimtusk (wipe, 1:40): 8,000, 80 per second", 1, true) ~= nil)
	views.buttons.summary:GetScript("OnClick")() Run(1)
	check("logspage: Summary shows the summary, the player still picked", ui.view == "summary" and st.player == TOR and sm:IsShown() and not card:IsShown())
	views.buttons.damage:GetScript("OnClick")() Run(1)
	check("logspage: and Damage has their card again", ui.view == "damage" and st.player == TOR and card:IsShown() and st.back == "players")
	views.buttons.deaths:GetScript("OnClick")() Run(1)
	check("logspage: Deaths lets the player go", ui.view == "deaths" and st.player == nil and not card:IsShown() and lists.deaths:IsShown())
	local gone = {}
	for _, view in ipairs({ "why", "dispels" }) do
		Show(g3, "damage", nil, TOR)
		views.buttons[view]:GetScript("OnClick")() Run(1)
		gone[#gone + 1] = card:IsShown() == false and ui.view == view and st.player == nil and not strip.tabs:IsShown()
	end
	views.buttons.damage:GetScript("OnClick")() Run(1)
	check("logspage: so do Why we wiped and Dispels, and Damage then lists everyone again", gone[1] and gone[2] and ui.view == "damage" and st.player == nil
		and lists.meter:IsShown() and not card:IsShown())

	-- Opened from Damage, then Back and right-click
	Show(g3, "damage", { damage = "all" })
	lists.meter.rows[1]:GetScript("OnClick")(lists.meter.rows[1], "LeftButton") Run(1)
	check("logspage: a name under Damage opens their card", ui.view == "damage" and st.player == TOR and st.back == "damage" and card:IsShown() and not lists.meter:IsShown())
	strip.tabs.buttons.healing:GetScript("OnClick")() Run(1)
	strip.back:GetScript("OnClick")(strip.back) Run(1)
	check("logspage: Back goes to the list it was opened from, whichever tab was last", ui.view == "damage" and st.player == nil and lists.meter:IsShown() and not card:IsShown())
	lists.meter.rows[1]:GetScript("OnClick")(lists.meter.rows[1], "LeftButton") Run(1)
	card:GetScript("OnMouseUp")(card, "RightButton") Run(1)
	check("logspage: right-click on the card goes back too", st.player == nil and lists.meter:IsShown())
	lists.meter.rows[1]:GetScript("OnClick")(lists.meter.rows[1], "LeftButton") Run(1)
	card.abilities.rows[1]:GetScript("OnClick")(card.abilities.rows[1], "RightButton") Run(1)
	check("logspage: and on one of its abilities", st.player == nil and lists.meter:IsShown())
	lists.meter.rows[1]:GetScript("OnClick")(lists.meter.rows[1], "LeftButton") Run(1)
	card.lines[2]:GetScript("OnMouseUp")(card.lines[2], "LeftButton") Run(1)
	check("logspage: clicking their death line pins its recap", ui.view == "deaths" and P.Current().death == 2 and rc:IsShown() and st.player == nil)
	strip.back:GetScript("OnClick")(strip.back) Run(1)
	check("logspage: and Back from the recap comes to the card again", ui.view == "damage" and st.player == TOR and st.back == "damage" and card:IsShown() and not rc:IsShown())

	-- A healer the team plan names, and the card on all the pulls together
	Show(g3, "healing", nil, PIA)
	check("logspage: a planned role says so, ranked among that role by its own number", strip.sub:GetText() == "Druid, planned healer, 2nd of 2 healers"
		and card.lines[1].text:GetText() == "Died at 0:48 to Shadow Bolt Volley from Grimtusk (2,000, 500 overkill).", strip.sub:GetText())
	Show(g3, "taken", nil, OLGA)
	check("logspage: a tank's card: the most damage taken, their share of the raid's, Alive, and no best marked for damage taken",
		strip.sub:GetText() == "Warrior, planned tank, 1st of 1 tank" and tiles[3].note:GetText() == "the most of 5" and tiles[4].value:GetText() == "Alive"
		and card.lines[1].text:GetText() == "They took 48% of the damage the raid took." and Plain(card.lines[2].text:GetText()) == tonight .. ": 400 / 400 / 400 damage taken per second."
		and not card.lines[2].text:GetText():find("ffd100", 1, true) and not card.lines[3]:IsShown(), Plain(card.lines[2].text:GetText()))
	st.raid, st.fight, st.pick, st.player, st.back, st.death = nil, "pulls:3020", g3, TOR, nil, nil
	ui.view = "damage"
	O.ns.UI.Refresh() Run(1)
	check("logspage: on all the pulls the card counts the deaths and names the pull", card:IsShown() and tiles[4].label:GetText() == "Deaths" and tiles[4].value:GetText() == "1"
		and tiles[4].note:GetText() == "most to Shadow Bolt Volley" and card.lines[2].text:GetText() == "Died once, first at 0:45 in pull 3 to Shadow Bolt Volley, finished by Corruption."
		and card.lines[3].text:GetText() == tonight .. ": 1,000 / - / |cffffd1001,500|r damage per second, best on pull 3.", card.lines[2].text:GetText())

	-- The card fits: tiles, lines and abilities inside the pane and clear of each other
	Show(g3, "damage", nil, TOR)
	local fits, bottom = true, 0
	for _, tile in ipairs(tiles) do
		local p = tile.points[1]
		if p[4] < 0 or p[4] + rawget(tile, "w") > PANE or -p[5] + rawget(tile, "h") > card.lines[1].points[1][5] * -1 then fits = false end
	end
	for _, line in ipairs(card.lines) do
		if line:IsShown() then bottom = math.max(bottom, -line.points[1][5] + rawget(line, "h")) end
	end
	local abY = -card.abilities.points[1][5]
	if bottom > abY or abY + rawget(card.abilities, "h") > rawget(card, "h") or -card.points[1][5] + rawget(card, "h") > 62 + 371 then fits = false end
	for _, cell in pairs(card.abilities.rows[1].cells) do
		local x, w = cell.points[1][4], rawget(cell, "w") or 0
		if x < 0 or x + w > PANE - 10 then fits = false end
	end
	local textX, textW = strip.text.points[1][4], rawget(strip.text, "w")
	check("logspage: the card fits the pane, nothing overlapping, its strip clear of its tabs", fits and #card.lines == 3 and bottom <= abY and textX == 70
		and textX + textW + 8 + strip.tabs.width <= PANE and rawget(strip.sub, "w") == textW and strip.tabs.width == 210, textW)

	-- Deaths: the cause, the hit, how long the fall took and the damage in it
	Show(g3, "deaths")
	check("logspage: deaths give the time, the player, what killed them, the hit, Over and Taken",
		Death(1) == "0:30 | Ulla Ek | Shadow Bolt Volley, finished by Corruption | 3,200 | 4.0s | 3,900"
		and Death(3) == "0:48 | Pia Dal | Shadow Bolt Volley from Grimtusk | 2,000 | 1.8s | 4,700", Death(1) .. " // " .. Death(3))
	check("logspage: a second death in a pull says so, one hit from full health is one hit, and with no hit near full health Over is a lower bound",
		Death(4) == "0:50 | Ulla Ek 2nd | Flame Breath from Grimtusk | 6,000 | one hit | 6,000" and Death(5) == "0:52 | Mia Berg | Fireball from Grimtusk | 900 | >3.5s | 1,900",
		Death(4) .. " // " .. Death(5))
	fits = true
	for _, cell in pairs(lists.deaths.rows[1].cells) do
		local x, w = cell.points[1][4], rawget(cell, "w") or 0
		if x < 0 or x + w > PANE - 10 then fits = false end
	end
	check("logspage: the seven columns fit the pane", fits and lists.deaths.heads.at:GetText() == "Time" and lists.deaths.heads.over:GetText() == "Over"
		and lists.deaths.heads.taken:GetText() == "Taken")

	-- The cutoff, Auto at first: the second death began the wipe on this 10-man pull
	check("logspage: a wipe has the cutoff chips, Auto at first, dimming the deaths after it", cuts:IsShown() and cuts.width == 192 and cuts.buttons.auto.lit and Late() == "--xxx"
		and Strip() == "5 deaths. Those after the 2nd are dimmed." and 2 + rawget(strip.text, "w") + 8 + cuts.width <= PANE, Late() .. " " .. Strip())
	cuts.buttons["3"]:GetScript("OnClick")() Run(1)
	check("logspage: 3 dims those after the third", ui.cut == "3" and cuts.buttons["3"].lit and Late() == "---xx" and Strip() == "5 deaths. Those after the 3rd are dimmed.", Late())
	ui.view = "why"
	O.ns.UI.Refresh() Run(1)
	check("logspage: and Why we wiped counts the same three", why.reasons.note:GetText() == "From the first 3 deaths, up to 0:48." and why.timeline.wipe:GetText() == "Wipe began 0:48"
		and Reasons():find("Shadow Bolt Volley killed 3 of the first 3.", 1, true) ~= nil, Reasons())
	ui.view = "deaths"
	O.ns.UI.Refresh() Run(1)
	cuts.buttons["5"]:GetScript("OnClick")() Run(1)
	check("logspage: 5 dims none of five deaths", ui.cut == "5" and Late() == "-----" and Strip() == "5 deaths. Click one for its last hits.", Late())
	cuts.buttons.none:GetScript("OnClick")() Run(1)
	check("logspage: None dims none", ui.cut == "none" and cuts.buttons.none.lit and Late() == "-----")
	ui.view = "why"
	O.ns.UI.Refresh() Run(1)
	check("logspage: and Why we wiped then reads every death, with no moment the wipe began", why.reasons.note:GetText() == "From all 5 deaths." and not why.timeline.wipe:IsShown()
		and Reasons():find("Shadow Bolt Volley killed 3 of the first 5.", 1, true) ~= nil, why.reasons.note:GetText())
	-- A wipe with fewer deaths than the cutoff picked
	local burn = { 0, 10151, 3000, 100, 50 }
	local ember = Record(3022, "Ember Matron", 4800, 0, 90, Team(), { z = "Grim Hold", x = Recaps({ { 1, 20, { burn } }, { 2, 25, { burn } }, { 4, 30, { burn } } }) })
	O.ns.G().logs = Held(amb, g1, g2, g3, ember)
	Show(ember, "why", { cut = "5" })
	check("logspage: a cutoff past the last death counts every death", why.reasons.note:GetText() == "From all 3 deaths." and not why.timeline.wipe:IsShown(), why.reasons.note:GetText())
	Show(g3, "why")
	ui.cut = "auto"
	O.ns.UI.Refresh() Run(1)
	check("logspage: a small killing blow is not the cause: what killed the first two is the big hit before it, and the first death names both",
		Reasons():find("Shadow Bolt Volley killed 2 of the first 2.", 1, true) ~= nil and not Reasons():find("Corruption killed", 1, true)
		and Reasons():find("First death: Ulla Ek died to Shadow Bolt Volley at 0:30, finished by Corruption.", 1, true) ~= nil, Reasons())
	ui.view = "summary"
	O.ns.UI.Refresh() Run(1)
	check("logspage: the summary's hint, deaths and report put deaths down to the big hit, and first deaths stop at the cutoff",
		sm.hint.text:GetText() == "Mechanics: 2 of the first 2 deaths were to Shadow Bolt Volley." and Cells(sm.deaths, 1) == "0:30 Ulla Ek Shadow Bolt Volley, finished by Corruption"
		and sm.deaths.rows[2].data.late == false and sm.deaths.rows[3].data.late == true
		and Said():find("First deaths: Ulla Ek 0:30 Shadow Bolt Volley, finished by Corruption, Tor Vik 0:45 Shadow Bolt Volley, finished by Corruption.", 1, true) ~= nil, sm.hint.text:GetText())

	-- A death's recap pinned in place of the list
	Show(g3, "deaths")
	lists.deaths.rows[3]:GetScript("OnClick")(lists.deaths.rows[3], "LeftButton") Run(1)
	check("logspage: clicking a death pins its recap in place of the list, with Back and the deaths before and after", P.Current().death == 3 and rc:IsShown() and not lists.deaths:IsShown()
		and strip.back:IsShown() and strip.prev:IsShown() and strip.next:IsShown() and not cuts:IsShown() and Strip() == "Pia Dal   died at 0:48, death 3 of 5", Strip())
	check("logspage: its hits go oldest first with the health before each, the killing blow last with its overkill", Hit(1) == "-5.0s | Frostbolt (Grimtusk) | 800 |  | 100%"
		and Hit(2) == "-1.8s | Fireball (Grimtusk) | 1,200 |  | 96%" and Hit(3) == "-1.2s | Fireball (Grimtusk) | 1,500 |  | 60%"
		and Hit(4) == "0s | Shadow Bolt Volley (Grimtusk) | 2,000 | 500 overkill | 30%" and not rc.rows[5]:IsShown(), Hit(1) .. " // " .. Hit(4))
	check("logspage: a line where health rose between two hits, by about how much", rc.heals[1]:IsShown() and rc.heals[1]:GetText() == "About 600 healed, up to 96%"
		and not rc.heals[2]:IsShown() and rc.heals[1].points[1][5] == -(22 + 24) and rc.rows[2].points[1][5] == -(22 + 24 + 14), rc.heals[1]:GetText())
	check("logspage: each hit's bar runs from the health left after it, then in red what it took", rawget(rc.rows[1].left, "w") == 64 and rawget(rc.rows[1].took, "w") == 12
		and rc.rows[1].took.points[1][4] == PANE - 80 + 64 and not rc.rows[4].left:IsShown() and rawget(rc.rows[4].took, "w") == 23 and rc.rows[4].took:IsShown())
	check("logspage: and a footer for the fall", rc.foot:GetText() == "From 96% to dead in 1.8 s." and rc.cause:GetText() == ""
		and rc.note:GetText() == "Health after each hit is worked out from the killing blow.", rc.foot:GetText())
	check("logspage: Report posts the pinned death", Said():find("Pia Dal died at 0:48, from 96% in 1.8 s, Grimtusk (wipe, 1:40): Frostbolt 800, Fireball 1,200, Fireball 1,500, Shadow Bolt Volley 2,000 (500 overkill)", 1, true) ~= nil)
	strip.next:GetScript("OnClick")(strip.next) Run(1)
	check("logspage: the next death: raised, then one hit from full health", P.Current().death == 4 and Strip() == "Ulla Ek   died at 0:50, the 2nd time, death 4 of 5"
		and Hit(1) == "0s | Flame Breath (Grimtusk) | 6,000 | 1,000 overkill | 100%" and not rc.rows[2]:IsShown() and rc.foot:GetText() == "One hit from 100% to dead.", Strip())
	strip.next:GetScript("OnClick")(strip.next) Run(1)
	check("logspage: the last death has none after it, and its fall is a lower bound", P.Current().death == 5 and strip.next.disabled == true and strip.prev.disabled == false
		and rc.foot:GetText() == "Under 95% health for at least 3.5 s before dying.", rc.foot:GetText())
	local inside = true
	for i = 5, 1, -1 do
		if i < 5 then strip.prev:GetScript("OnClick")(strip.prev) Run(1) end
		local y = -rc.note.points[1][5]
		if y + 14 > rawget(rc, "h") then inside = false end
		for _, r in ipairs(rc.rows) do
			if r:IsShown() and (r.track.points[1][4] + rawget(r.track, "w") > PANE or r.tag.points[1][4] + rawget(r.tag, "w") > r.before.points[1][4]) then inside = false end
		end
	end
	check("logspage: and the first none before it; every recap fits the pane", P.Current().death == 1 and strip.prev.disabled == true and inside)
	check("logspage: a small killing blow: the biggest hit is marked and named as the cause, finished by the small one", Hit(1) == "-4.0s | Fireball (Grimtusk) | 500 |  | 100%"
		and Hit(2) == "-0.8s | Shadow Bolt Volley (Grimtusk) | 3,200 | biggest hit | 70%" and Hit(3) == "0s | Corruption (Grimtusk) | 200 | 50 overkill | 4%"
		and rc.cause:GetText() == "Put down to Shadow Bolt Volley (3,200), finished by Corruption (200)." and Death(1) == "0:30 | Ulla Ek | Shadow Bolt Volley, finished by Corruption | 3,200 | 4.0s | 3,900",
		Hit(2) .. " // " .. rc.cause:GetText())
	check("logspage: without max health the bars show the health before each hit, and no healing is guessed", rc.note:GetText() == "Health after each hit is not known for this death."
		and rawget(rc.rows[1].left, "w") == 76 and not rc.rows[1].took:IsShown() and not rc.heals[1]:IsShown())
	rc:GetScript("OnMouseUp")(rc, "RightButton") Run(1)
	check("logspage: right-click on the recap goes back to the list", st.death == nil and not rc:IsShown() and lists.deaths:IsShown() and cuts:IsShown())

	-- All the pulls together, a recap reaching back before the pull, and a kill
	st.raid, st.fight, st.pick, st.player, st.back, st.death = nil, "pulls:3020", g3, nil, nil, nil
	O.ns.UI.Refresh() Run(1)
	check("logspage: all the pulls on a boss give each death its pull, and a second death counts within its own pull", lists.deaths.heads.at:GetText() == "Pull"
		and lists.deaths.list[1].at == "#1 0:20" and lists.deaths.list[2].at == "#3 0:30" and Plain(lists.deaths.list[2].who) == ULLA and Plain(lists.deaths.list[5].who) == "Ulla Ek 2nd"
		and not cuts:IsShown(), lists.deaths.list[1].at)
	local early = lists.deaths.list[1]
	lists.deaths.rows[1]:GetScript("OnClick")(lists.deaths.rows[1], "LeftButton") Run(1)
	check("logspage: a hit the recap kept from before the pull says so, and the fall, Over and Taken leave it out",
		Hit(1) == "-5:00 | Fireball (Grimtusk) | 700 | before the pull | 100%" and rc.foot:GetText() == "One hit from 80% to dead." and early.over == "" and early.taken == "",
		rc.foot:GetText() .. " / " .. tostring(early.over))
	check("logspage: on all the pulls the recap names the pull, and its report leaves out the hit from before", Strip() == "Ulla Ek   died at 0:20 in pull 1, death 1 of 6"
		and Said():find("Ulla Ek died at 0:20 in pull 1, Grimtusk, all 3 pulls: Flame Breath 4,000 (500 overkill)", 1, true) ~= nil and not Said():find("Fireball 700", 1, true), Strip())
	Show(amb, "deaths")
	check("logspage: a kill has no cutoff chips, and nothing is dimmed", lists.deaths:IsShown() and not cuts:IsShown() and lists.deaths.list[1] and not lists.deaths.list[1].late)
	Show(nil, "deaths")
	said = Tip(lists.deaths.rows[1])
	local when = os.date("%H:%M", amb.a + 60)
	check("logspage: on the whole raid a death's time is the clock's, and its tooltip names the boss", lists.deaths.heads.at:GetText() == "Time" and lists.deaths.list[1].at == when
		and said[1] == "Died at " .. when .. " in Amberhide", said[1])
	ui.cut = nil
	check("logspage: the card and the deaths without lua errors", not ERRORS)
end
-- Rates and shares over what the records hold; a pinned death stays itself; a delete keeps its raid
do
	local base = 50000
	local hidden = Record(3101, "Khalith", base, 0, 200, {})
	local read = Record(3101, "Khalith", base - 600, 0, 200, { { TOR, "M", 200000 }, { OLGA, "W", 100000 } },
		{ x = Deaths({ { 1, 60, 18435, 3000 } }) })
	local boss = Record(3101, "Khalith", base - 1200, 1, 100, { { TOR, "M", 100000 } }, { vb = List({ 100000 }) })
	local plain = Record(3101, "Khalith", base - 1800, 0, 100, { { TOR, "M", 100000 } })
	O.ns.G().logs = { [hidden.id] = hidden, [read.id] = read }
	Show(nil, "damage", { damage = "all" })
	st.fight, st.pick = "pulls:3101", read
	O.ns.UI.Refresh() Run(1)
	local tor = Rows(lists.meter)[TOR]
	check("logspage: on all the pulls a pull whose numbers were hidden adds no time to the rates", tor and tor.rate == "1,000", tor and tor.rate)
	O.ns.G().logs = { [boss.id] = boss, [plain.id] = plain }
	Show(nil, "damage", { damage = "bosses" })
	st.fight, st.pick = "pulls:3101", boss
	O.ns.UI.Refresh() Run(1)
	tor = Rows(lists.meter)[TOR]
	check("logspage: damage on bosses is over the pulls that hold it: its rate and its share", tor and tor.rate == "1,000" and Strip():find("of 100.0k (100%)", 1, true) ~= nil, Strip())
	ui.damage = "all"
	-- A pinned death stays the same death when an earlier pull arrives
	local first = Record(3101, "Khalith", base + 600, 0, 120, { { ULLA, "R", 1000 } }, { x = Deaths({ { 1, 30, 18435, 2000 } }) })
	O.ns.G().logs = { [read.id] = read, [boss.id] = boss }
	Show(nil, "deaths")
	st.fight, st.pick = "pulls:3101", read
	O.ns.UI.Refresh() Run(1)
	lists.deaths.rows[1]:GetScript("OnClick")(lists.deaths.rows[1], "LeftButton") Run(1)
	check("logspage: a death is pinned", lists.recap:IsShown() and Strip():find(TOR, 1, true) ~= nil, Strip())
	O.ns.G().logs[first.id] = first
	L.Receive(first, OLGA)
	O.ns.UI.Refresh() Run(1)
	check("logspage: and stays the same player's death when an earlier pull arrives", lists.recap:IsShown() and Strip():find(TOR, 1, true) ~= nil and Strip():find(ULLA, 1, true) == nil, Strip())
	-- Deleting a raid's first record keeps the page on that raid
	local trash = Record(0, "Trash", base + 900, nil, 300, { { TOR, "M", 9000 } }, { np = 2 })
	local other = Record(3201, "Grimtusk", 41000, 1, 100, { { MIA, "I", 1000 } }, { z = "Grim Hold" })
	O.ns.G().logs = { [trash.id] = trash, [read.id] = read, [other.id] = other }
	Show(trash, "summary")
	st.fight = "trash"
	O.ns.UI.Refresh() Run(1)
	P.Delete() Run(1)
	local box = O.ns.UI.confirmBox
	box.yes:GetScript("OnClick")(box.yes) Run(2)
	local cur = P.Current()
	check("logspage: deleting a raid's first record keeps the page on that raid", O.ns.G().logs[trash.id] == nil and cur and cur.raid and cur.raid.z == "Barrow Deeps", cur and cur.raid and cur.raid.z)
	-- One boss in two languages is one enemy
	O.ns.db.bossNames = { [3101] = "Khalith" }
	local fr = Record(3101, "Khalith la Tisseffroi", base - 2400, 0, 100, { { TOR, "M", 50000 } }, { en = "Khalith la Tisseffroi:" .. B36(50000) })
	local en = Record(3101, "Khalith", base - 3000, 0, 100, { { TOR, "M", 60000 } }, { en = "Khalith:" .. B36(60000) })
	O.ns.G().logs = { [fr.id] = fr, [en.id] = en }
	Show(nil, "damage", { damage = "enemies" })
	st.fight, st.pick = "pulls:3101", fr
	O.ns.UI.Refresh() Run(1)
	local foes = lists.enemies.list
	check("logspage: a boss recorded in two languages is one enemy, with a skull, named in this client's", #foes == 1 and foes[1].enemy == "Khalith" and foes[1].icon ~= nil, #foes)
	O.ns.db.bossNames = nil
	ui.damage = "all"
end
check("logspage: no lua errors", not ERRORS)

print("logspage fails", FAILS or 0)
if not FROM_RUN then os.exit((FAILS or 0) == 0 and not ERRORS and 0 or 1) end
