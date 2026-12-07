-- What the invented guild has done, and the pages to draw
local C, V, OUT = SCEN.C, SCEN.V, SCEN.OUT
local function S(name) return C[name].ns end
local DAY = 86400
local now = V.ns.Now()

-- Notices, a raid night with answers, a poll and a group being formed
V.ns.Share.PostNotice("Onyxia on Wednesday", "Invites go out at 19:45. Bring the Drakefire Amulet and two fire protection potions.")
Run(5)
S("Odric Fallowmere").Share.PostNotice("Guild bank", "Flask reagents go in the Consumables tab. Ask an officer for raid flasks.")
local t = os.date("*t", now + 2 * DAY)
t.hour, t.min, t.sec = 20, 0, 0
local night = V.ns.Share.SaveEvent(nil, os.time(t), "Onyxia's Lair", "Invites 19:45. Fire resistance helps.", os.time(t) + 3 * 3600)
t = os.date("*t", now + 6 * DAY)
t.hour, t.min, t.sec = 20, 0, 0
V.ns.Share.SaveEvent(nil, os.time(t), "Barrow Deeps", "First look. Read the notice first.")
Run(30)
local answers = { ["Maren Coldwater"] = "yes", ["Odric Fallowmere"] = "yes", ["Tobin Ashgrove"] = "yes", ["Brakka Stonehand"] = "yes", ["Corin Vale"] = "maybe",
	["Ilsa Thornwood"] = "yes", ["Keth Varrow"] = "yes", ["Lysa Windmere"] = "no", ["Sella Brightmoor"] = "yes", ["Wynn Harrowgate"] = "yes" }
for name, status in pairs(answers) do S(name).Share.Sign(night, status) end
local poll = V.ns.Share.CreatePoll("Which raid do we open after Onyxia?", { "Barrow Deeps", "Hyjal Summit" }, 5)
Run(30)
for name, choice in pairs({ ["Maren Coldwater"] = 1, ["Odric Fallowmere"] = 2, ["Brakka Stonehand"] = 1, ["Keth Varrow"] = 1, ["Sella Brightmoor"] = 2, ["Wynn Harrowgate"] = 1 }) do
	local polls = S(name).Share.Polls()
	if polls[1] then S(name).Share.Vote(polls[1].id, choice) end
end
S("Keth Varrow").Groups.Post("Upper Blackrock Spire", { Tank = true, Healer = true })
Run(30)

-- The raid team: ten places for Onyxia, one still open
local TEAM = {
	{ "Tank", "Warrior", "Protection", "Brakka Stonehand" }, { "Off-tank", "Paladin", "Protection", "Odric Fallowmere" },
	{ "Healer", "Priest", "Holy", "Sella Brightmoor" }, { "Healer", "Druid", "Restoration", "Ilsa Thornwood" }, { "Healer", "Priest", "Holy", nil },
	{ "DPS", "Warlock", "Destruction", "Tobin Ashgrove" }, { "DPS", "Mage", "Frost", "Maren Coldwater" }, { "DPS", "Rogue", "Combat", "Wynn Harrowgate" },
	{ "DPS", "Hunter", "Marksmanship", "Keth Varrow" }, { "DPS", "Paladin", "Retribution", "Corin Vale" },
}
local St = V.ns.Store
St.View(nil)
if not St.Team() then print("team added", St.TeamAdd(10)) end
print("team", St.Team() and #St.Team().rows)
for i, p in ipairs(TEAM) do
	St.RaidRole(i, p[1])
	local row = St.Team().rows[i]
	for _, have in ipairs({ unpack(row and row.c or {}) }) do St.RaidClass(i, have) end
	St.RaidClass(i, p[2])
	if i == 5 then St.RaidClass(i, "Paladin") end
	St.RaidSpec(i, p[3])
	if p[4] then St.RaidPlayer(i, p[4]) end
end
St.RaidLead(1)
St.RaidName("Onyxia's Lair")
St.SetNote("Brakka Stonehand", "Main tank. Calls the pulls and brings his own flasks.")
St.SetNote("Sella Brightmoor", "Holy. Raids Wednesday and Sunday.")
Run(60)

-- Wishlists from the Onyxia loot, and what has been handed out
local WISH = {
	["Maren Coldwater"] = { 17078, 18813, 17067, 17064, 18205 }, ["Tobin Ashgrove"] = { 17067, 18813, 17078 }, ["Odric Fallowmere"] = { 17064, 17068, 18813 },
	["Brakka Stonehand"] = { 17068, 17075, 18205 }, ["Corin Vale"] = { 17068, 17064 }, ["Ilsa Thornwood"] = { 17064, 17078, 18813 }, ["Keth Varrow"] = { 18205, 17075 },
	["Lysa Windmere"] = { 17078, 17064 }, ["Sella Brightmoor"] = { 17064, 18813, 17078, 17067 }, ["Wynn Harrowgate"] = { 17075, 18205 },
}
for name, list in pairs(WISH) do
	for _, id in ipairs(list) do S(name).Store.Add(id) end
end
Run(60)

-- Gear and the Onyxia key
local SETS = {
	Warrior = { 16731, 16733, 16730, 16736, 16732, 16734, 16735, 16737 }, Paladin = { 16727, 16729, 16726, 16723, 16728, 16725, 16722, 16724 },
	Priest = { 16693, 16695, 16690, 16696, 16694, 16691, 16697, 16692 }, Druid = { 16720, 16718, 16706, 16716, 16719, 16715, 16714, 16717 },
	Warlock = { 16698, 16701, 16700, 16702, 16699, 16704, 16703, 16705 }, Mage = { 16686, 16689, 16688, 16685, 16687, 16682, 16683, 16684 },
	Rogue = { 16707, 16708, 16721, 16713, 16709, 16711, 16710, 16712 }, Hunter = { 16677, 16679, 16674, 16680, 16678, 16675, 16681, 16676 },
	Shaman = { 16667, 16669, 16666, 16673, 16668, 16670, 16671, 16672 },
}
local ARMOR = { 1, 3, 5, 6, 7, 8, 9, 10 }
local EXTRA = { [2] = 18205, [11] = 18813, [12] = 13098, [13] = 13965, [14] = 11815, [15] = 17078, [16] = 17068, [17] = 12602, [18] = 12651 }
-- What a slot is enchanted with, in the game's words: a caster's first, then everyone else's
local ENCHANTS = {
	[5] = { { 8492, "Spell Power +6 and Armor +40" }, { 1892, "+100 Health" } }, [7] = { { 8492, "Spell Power +6 and Armor +40" }, { 2503, "Armor +40" } },
	[8] = { { 911, "Minor Speed" }, { 911, "Minor Speed" } }, [9] = { { 1883, "+7 Intellect" }, { 1885, "+9 Strength" } },
	[10] = { { 2616, "Shadow Spell Power +20" }, { 2564, "+15 Agility" } }, [15] = { { 1888, "+5 All Resistances" }, { 1888, "+5 All Resistances" } },
	[16] = { { 2504, "Spell Power +30" }, { 1900, "Crusader" } },
	[2] = { { 2701, "Spell Power +8" }, { 2702, "+6 Strength" } }, [17] = { { 2703, "+9 Intellect" }, { 1890, "+7 Stamina" } },
}
local WORDS = {}
for _, pair in pairs(ENCHANTS) do
	for _, enchant in ipairs(pair) do WORDS[enchant[1]] = enchant[2] end
end
V.env.Enum.TooltipDataLineType = { ItemEnchantmentPermanent = 15 }
V.env.C_TooltipInfo = { GetHyperlink = function(link)
	local words = WORDS[tonumber(link:match("^item:%d+:(%d+)"))]
	return { lines = { words and { type = 15, leftText = words } or nil } }
end }
local GEAR = {
	-- item level, slots without an enchant, has the key, quests done, where the key is
	["Brakka Stonehand"] = { 63.4, {}, true, nil, "worn" }, ["Odric Fallowmere"] = { 62.9, { 15 }, true, nil, "bag" }, ["Maren Coldwater"] = { 62.6, {}, true, nil, "worn" },
	["Tobin Ashgrove"] = { 62.1, {}, false, 14 }, ["Sella Brightmoor"] = { 61.8, { 9, 10 }, true, nil, "bank" }, ["Ilsa Thornwood"] = { 61.5, {}, false, 12 },
	["Keth Varrow"] = { 61.1, { 8 }, false, 9 }, ["Wynn Harrowgate"] = { 60.7, {}, true, nil, "worn" }, ["Corin Vale"] = { 59.8, { 5, 15, 16 }, false, 5 },
	["Lysa Windmere"] = { 59.2, { 9 }, false, 2 },
}
for name, g in pairs(GEAR) do
	local c, class = C[name], nil
	for _, m in ipairs(SCEN.MEMBERS) do if m[1] == name then class = m[3] end end
	local worn, bare = {}, {}
	for _, slot in ipairs(g[2]) do bare[slot] = true end
	for i, slot in ipairs(ARMOR) do worn[slot] = SETS[class][i] end
	for slot, id in pairs(EXTRA) do worn[slot] = id end
	if g[5] == "worn" then worn[2] = 16309 end
	c.env.GetInventoryItemID = function(_, slot) return worn[slot] end
	local casts = class == "Mage" or class == "Warlock" or class == "Priest" or class == "Druid"
	c.env.GetInventoryItemLink = function(_, slot)
		local enchant = not bare[slot] and ENCHANTS[slot] and ENCHANTS[slot][casts and 1 or 2][1] or ""
		return worn[slot] and ("|cff0070dd|Hitem:" .. worn[slot] .. ":" .. enchant .. ":::|h[x]|h|r")
	end
	c.env.GetDetailedItemLevelInfo = function() return g[1] end
	c.env.GetItemCount = function(item, bank) return item == 16309 and g[3] and (g[5] ~= "bank" or bank) and 1 or 0 end
	-- The numbers of the character window, by class
	local caster = class == "Mage" or class == "Warlock" or class == "Priest" or class == "Druid" or class == "Paladin"
	local seed = #name
	c.env.UnitHealthMax = function() return caster and 3400 + seed * 31 or 5200 + seed * 47 end
	c.env.UnitPowerType = function() return (class == "Warrior" and 1) or (class == "Rogue" and 3) or 0 end
	c.env.UnitPowerMax = function() return 4100 + seed * 38 end
	c.env.UnitStat = function(_, i) local base = caster and { 45, 50, 134, 179, 140 } or { 212, 96, 248, 34, 52 } return base[i], base[i] + seed % 7 end
	c.env.UnitArmor = function() return 0, caster and 812 + seed * 9 or 5460 + seed * 21 end
	c.env.UnitAttackPower = function() return caster and 35 or 640 + seed * 6, 0, 0 end
	c.env.GetCritChance = function() return caster and 4.3 or 14.6 + seed % 5 end
	c.env.GetSpellBonusDamage = function() return caster and 268 + seed * 4 or 0 end
	c.env.GetSpellBonusHealing = function() return caster and 301 + seed * 5 or 0 end
	c.env.GetSpellCritChance = function() return caster and 6.9 + seed % 4 or 0 end
	c.env.GetDodgeChance = function() return caster and 3.4 or 11.2 + seed % 6 end
	c.env.UnitResistance = function(_, school) return 0, school == 2 and 60 + seed * 3 or 10 end
	local chain, done = c.ns.Share.ONYXIA_CHAIN.Alliance, {}
	for i = 1, g[4] or 0 do
		local quest = chain[i]
		done[type(quest) == "table" and quest[1] or quest] = true
	end
	c.env.C_QuestLog = { IsQuestFlaggedCompleted = function(q) return done[q] == true end }
	c.ns.Gear.UpdateMe()
	c.ns.Share.UpdateMe()
end
Run(60)

-- Recipes: each crafter knows a good part of what their professions hold, the higher the skill the more
local MOONCLOTH = 18560
for name, skills in pairs(SCEN.SKILLS) do
	local c = C[name]
	for _, skill in ipairs(skills) do
		local list = c.ns.Recipes.list[skill[1]]
		if list then
			for i, recipe in ipairs(list) do
				local classic = recipe[1] < 30000 and (recipe[2] == 0 or recipe[2] < 23000)
				if classic and (i * 7 + #name) % 10 < math.floor(skill[2] / 34) then c.spells[recipe[1]] = true end
			end
		end
	end
end
C["Maren Coldwater"].spells[MOONCLOTH], C["Lysa Windmere"].spells[MOONCLOTH] = true, true
C["Lysa Windmere"].env.GetSpellCooldown = function(spell) if spell == MOONCLOTH then return GetTimeMock() - 100000, 342000 end return 0, 0 end
GetTimeMock = function() return clock end
for _, c in pairs(C) do c.ns.Share.UpdateRecipes() end
Run(90)

-- The guild bank and its log, as the officer who last opened it saw them
do
	local B = C["Odric Fallowmere"]
	local bank = {
		{ name = "Consumables", slots = { { 13444, 20 }, { 13444, 20 }, { 13446, 15 }, { 13461, 10 }, { 13457, 20 }, { 13510, 4 }, { 13512, 6 }, { 13511, 3 }, { 9206, 12 }, { 13452, 18 }, { 12820, 9 }, { 20007, 11 } } },
		{ name = "Cloth and leather", slots = { { 14047, 20 }, { 14047, 20 }, { 14256, 14 }, { 14342, 3 }, { 8170, 20 }, { 15407, 2 }, { 12810, 7 } } },
		{ name = "Ore and bars", slots = { { 12359, 20 }, { 12359, 16 }, { 12360, 5 }, { 11371, 8 }, { 17010, 3 }, { 17011, 2 } } },
	}
	local function Link(id) return "|cffffffff|Hitem:" .. id .. "::::|h[x]|h|r" end
	local tabLog = {
		[1] = {
			{ "deposit", "Sella Brightmoor-77", Link(13444), 20, 0, 0, 0, 0, 0, 2 }, { "withdraw", "Brakka Stonehand-77", Link(13510), 2, 0, 0, 0, 0, 0, 5 },
			{ "deposit", "Ilsa Thornwood-77", Link(13457), 20, 0, 0, 0, 0, 1, 3 }, { "withdraw", "Maren Coldwater-77", Link(13512), 1, 0, 0, 0, 0, 1, 7 },
			{ "deposit", "Sella Brightmoor-77", Link(13452), 18, 0, 0, 0, 0, 2, 1 }, { "withdraw", "Odric Fallowmere-77", Link(13461), 5, 0, 0, 0, 0, 2, 4 },
			{ "deposit", "Tobin Ashgrove-77", Link(13446), 15, 0, 0, 0, 0, 3, 9 }, { "withdraw", "Keth Varrow-77", Link(13444), 10, 0, 0, 0, 0, 4, 2 },
			{ "deposit", "Ilsa Thornwood-77", Link(13511), 3, 0, 0, 0, 0, 5, 6 }, { "withdraw", "Wynn Harrowgate-77", Link(20007), 4, 0, 0, 0, 0, 6, 0 },
		},
	}
	local goldLog = { { "deposit", "Maren Coldwater-77", 2500000, 0, 0, 0, 4 }, { "repair", "Brakka Stonehand-77", 184500, 0, 0, 1, 2 }, { "withdraw", "Odric Fallowmere-77", 600000, 0, 0, 3, 0 },
		{ "deposit", "Tobin Ashgrove-77", 1200000, 0, 0, 5, 8 } }
	B.env.GetNumGuildBankTabs = function() return #bank end
	B.env.GetGuildBankTabInfo = function(tab) return bank[tab].name, 134400, true end
	B.env.QueryGuildBankTab = function() timers[#timers + 1] = { at = clock + 0.3, f = function() Event(B, "GUILDBANKBAGSLOTS_CHANGED") end } end
	B.env.GetGuildBankItemInfo = function(tab, slot) local s = bank[tab].slots[slot] if s then return 134400, s[2] end end
	B.env.GetGuildBankItemLink = function(tab, slot) local s = bank[tab].slots[slot] return s and Link(s[1]) end
	B.env.GetGuildBankMoney = function() return 48731250 end
	B.env.GetCurrentGuildBankTab = function() return 1 end
	B.env.QueryGuildBankLog = function() timers[#timers + 1] = { at = clock + 0.3, f = function() Event(B, "GUILDBANKLOG_UPDATE") end } end
	B.env.GetNumGuildBankTransactions = function(tab) return tabLog[tab] and #tabLog[tab] or 0 end
	B.env.GetGuildBankTransaction = function(tab, i) return unpack(tabLog[tab][i]) end
	B.env.GetNumGuildBankMoneyTransactions = function() return #goldLog end
	B.env.GetGuildBankMoneyTransaction = function(i) return unpack(goldLog[i]) end
	Event(B, "PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 10)
	Run(120)
end

-- Loot handed out on an earlier night
V.ns.Store.Award(17078, "Lysa Windmere", 1)
V.ns.Store.Award(18813, "Sella Brightmoor", 2)
V.ns.Store.Award(17075, "Wynn Harrowgate", 1)
Run(60)

local function Click(match)
	for _, f in ipairs(V.frames) do
		if rawget(f, "shown") and f.handlers.OnClick and match(f) then f:Click("LeftButton") return true end
	end
end
local function Row(key, value)
	return function(f) local d = rawget(f, "data") return type(d) == "table" and d[key] == value end
end
local function Label(text)
	return function(f) local t = rawget(f, "text") return type(t) == "table" and rawget(t, "text") == text end
end
local function Shot(key, name, before)
	V.ns.UI.Open(key) Run(2)
	if before then before() Run(2) end
	V.ns.UI.Refresh() Run(1)
	print(name, Dump(V, OUT .. "/" .. name .. ".json", 960, 594))
end

V.env.GetGuildRosterMOTD = function() return "Onyxia on Wednesday. Fill in your wishlist before the lists lock, and bring the Drakefire Amulet." end
Shot("home", "01-home")
print("note", V.ns.Store.Note("Sella Brightmoor"))
Shot("members", "02-members", function() print("  pick", Click(Row("name", "Sella Brightmoor"))) end)
Shot("bank", "03-bank")
Shot("bank", "04-bank-log", function() print("  log", Click(Label("Show log"))) end)
Shot("roster", "05-raid-team")
Shot("nights", "06-raid-nights")
Shot("gear", "07-gear-check", function() print("  pick", Click(Row("name", "Brakka Stonehand"))) end)
V.ns.db.ui.wishRaid = "Onyxia's Lair"
Shot("wish", "08-my-wishlist")
V.ns.Store.SetLock(true) Run(60)
Shot("guild", "09-guild-wishlists")
Shot("professions", "10-crafters")
Shot("recipes", "11-recipes")
Shot("team", "12-raid-team-setup", function() print("  pick", Click(Row("n", 1))) end)

local ids = {}
for id in pairs(ASKED) do if id > 0 then ids[#ids + 1] = id end end
table.sort(ids)
local f = io.open(OUT .. "/asked.txt", "w") f:write(table.concat(ids, ",")) f:close()
print("items asked for", #ids)
