local _, ns = ...

local Share = ns.Share
local Gear = {}
ns.Gear = Gear

-- Each member shares what their character wears: items, enchants, average item level and slots
-- missing an enchant, so officers see who is ready for a raid.

local SLOTS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 }
Gear.SLOTS = SLOTS
Gear.NAMES = {
	[1] = "Head", [2] = "Neck", [3] = "Shoulder", [5] = "Chest", [6] = "Waist", [7] = "Legs", [8] = "Feet", [9] = "Wrist", [10] = "Hands",
	[11] = "Ring", [12] = "Ring", [13] = "Trinket", [14] = "Trinket", [15] = "Back", [16] = "Main hand", [17] = "Off hand", [18] = "Ranged",
}
-- Slots a raider enchants (the off hand only when something is held).
-- Off hand and ranged may be empty.
local ENCHANTED = { [2] = true, [5] = true, [7] = true, [8] = true, [9] = true, [10] = true, [15] = true, [16] = true, [17] = true }
local OPTIONAL = { [17] = true, [18] = true }

-- A random item ("of Shadow Wrath") needs its bonus numbers: the base id alone names another item.
-- They are kept as the link has them: "12761" or "1:2".
local MAX_BONUS = 4
local function Bonus(text)
	if type(text) ~= "string" or #text > 43 then return nil end
	local n = 0
	for part in (text .. ":"):gmatch("([^:]*):") do
		local id = part:match("^%d+$") and tonumber(part)
		n = n + 1
		if not id or id < 1 or id > 2147483647 or n > MAX_BONUS then return nil end
	end
	return text
end

-- Armor kits, spurs and scopes are enchants too: the link's second field, whatever put it there
local function Enchant(value)
	local id = tonumber(value)
	return id and id >= 1 and id <= 2147483647 and id == math.floor(id) and id or nil
end

local function BonusOf(link)
	local fields = {}
	for field in ((link:match("item:([%-%d:]*)") or "") .. ":"):gmatch("([^:]*):") do fields[#fields + 1] = field end
	-- Field 13 is the bonus count; the bonus ids follow it
	local n = tonumber(fields[13]) or 0
	if n < 1 or n > MAX_BONUS or #fields < 13 + n then return nil end
	return Bonus(table.concat(fields, ":", 14, 13 + n))
end

Share.Define({
	key = "K", field = "gear", signal = "GEAR", owner = function(r) return r.id end, own = true, vouch = true, fits = Share.Mine,
	live = function(_, r) return not ns.rosterReady or ns.roster[r.id] ~= nil end,
	-- Guildmates on older versions relay sheets without bonus numbers or enchants
	fuller = function(have, record)
		return (have.bonus == nil and record.bonus ~= nil) or (have.ench == nil and record.ench ~= nil)
	end,
	clean = function(_, r)
		if not Share.Member(r.id) or type(r.items) ~= "table" then return nil end
		local items, miss = {}, {}
		for slot = 1, 18 do items[slot] = math.max(0, math.floor(tonumber(r.items[slot]) or 0)) end
		local bonus, ench
		if type(r.bonus) == "table" then
			for slot = 1, 18 do
				local own = items[slot] > 0 and Bonus(r.bonus[slot])
				if own then
					bonus = bonus or {}
					bonus[slot] = own
				end
			end
		end
		if type(r.ench) == "table" then
			for slot = 1, 18 do
				local worn = items[slot] > 0 and Enchant(r.ench[slot])
				if worn then
					ench = ench or {}
					ench[slot] = worn
				end
			end
		end
		if type(r.miss) == "table" then
			for i = 1, 12 do
				local slot = tonumber(r.miss[i])
				if not slot or not Gear.NAMES[slot] then break end
				miss[i] = slot
			end
		end
		-- In Gear.STATS order; sheets from older versions have none
		local stats
		if type(r.st) == "table" and #r.st == #Gear.STATS then
			stats = {}
			for i = 1, #Gear.STATS do stats[i] = math.max(0, math.min(999999, math.floor(tonumber(r.st[i]) or 0))) end
		end
		return { items = items, miss = miss, il = math.max(0, math.min(9999, math.floor(tonumber(r.il) or 0))), st = stats, bonus = bonus, ench = ench }
	end,
})

-- Character window stats when the gear was last shared, buffs included.
-- Chances are in tenths of a percent.
Gear.STATS = {
	{ "Health" }, { "Mana" }, { "Strength" }, { "Agility" }, { "Stamina" }, { "Intellect" }, { "Spirit" }, { "Armor" },
	{ "Attack power" }, { "Crit chance", true }, { "Spell power" }, { "Healing" }, { "Spell crit", true }, { "Dodge", true },
	{ "Fire resistance" }, { "Shadow resistance" },
}

local function Number(read, ...)
	if type(read) ~= "function" then return nil end
	local out = { pcall(read, ...) }
	if not out[1] then return nil end
	table.remove(out, 1)
	for i, v in ipairs(out) do
		if type(v) ~= "number" or ns.IsSecret(v) then out[i] = false end
	end
	return out
end

-- A stat is nil when this client does not report it
local function Stats()
	local function One(read, pick, ...)
		local out = Number(read, ...)
		return out and out[pick] or nil
	end
	local stats = {}
	stats[1] = One(UnitHealthMax, 1, "player")
	-- Mana only: a warrior's rage and a rogue's energy say nothing of gear
	stats[2] = One(UnitPowerType, 1, "player") == 0 and One(UnitPowerMax, 1, "player", 0) or 0
	for i = 1, 5 do stats[2 + i] = One(UnitStat, 2, "player", i) end
	stats[8] = One(UnitArmor, 2, "player")
	local ap = Number(UnitAttackPower, "player")
	stats[9] = ap and ap[1] and (ap[1] + (ap[2] or 0) + (ap[3] or 0)) or nil
	local crit = One(GetCritChance, 1)
	stats[10] = crit and crit * 10
	-- Best school, holy to arcane
	local power, spellCrit = 0, 0
	for school = 2, 7 do
		power = math.max(power, One(GetSpellBonusDamage, 1, school) or 0)
		spellCrit = math.max(spellCrit, One(GetSpellCritChance, 1, school) or 0)
	end
	stats[11], stats[13] = power, spellCrit * 10
	stats[12] = One(GetSpellBonusHealing, 1) or 0
	local dodge = One(GetDodgeChance, 1)
	stats[14] = dodge and dodge * 10 or 0
	stats[15] = One(UnitResistance, 2, "player", 2) or 0
	stats[16] = One(UnitResistance, 2, "player", 5) or 0
	for i = 1, #Gear.STATS do
		if type(stats[i]) ~= "number" then return nil end
		stats[i] = math.max(0, math.floor(stats[i] + 0.5))
	end
	return stats
end

function Gear.StatText(sheet, i)
	local value = sheet and sheet.st and sheet.st[i]
	if not value then return "" end
	if Gear.STATS[i][2] then return ("%.1f%%"):format(value / 10) end
	return tostring(value)
end

local function ItemLevel(link)
	local detailed = (C_Item and C_Item.GetDetailedItemLevelInfo) or GetDetailedItemLevelInfo
	if detailed then
		local ok, level = pcall(detailed, link)
		if ok and type(level) == "number" then return level end
	end
	local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	local ok, _, _, _, level = pcall(info, link)
	return ok and type(level) == "number" and level or nil
end

-- Nil while an item is still loading
local function Sheet()
	local items, miss, sum, count, bonus, ench = {}, {}, 0, 0, nil, nil
	for slot = 1, 18 do items[slot] = 0 end
	for _, slot in ipairs(SLOTS) do
		local link = GetInventoryItemLink and GetInventoryItemLink("player", slot)
		-- Right after login the game may know a slot holds an item before it has the link: still loading
		if link and ns.IsSecret(link) then return nil end
		if not link and GetInventoryItemID then
			local ok, worn = pcall(GetInventoryItemID, "player", slot)
			if ok and worn then return nil end
		end
		if link then
			local id, enchant = link:match("item:(%d+):(%d*)")
			if not id then return nil end
			local level = ItemLevel(link)
			if not level then return nil end
			items[slot] = tonumber(id)
			sum, count = sum + level, count + 1
			enchant = Enchant(enchant)
			if enchant then
				ench = ench or {}
				ench[slot] = enchant
			elseif ENCHANTED[slot] then
				miss[#miss + 1] = slot
			end
			local own = BonusOf(link)
			if own then
				bonus = bonus or {}
				bonus[slot] = own
			end
		end
	end
	return { items = items, miss = miss, il = count > 0 and math.floor(sum / count * 10 + 0.5) or 0, st = Stats(), bonus = bonus, ench = ench }
end

-- Gear only: buffs change the stats and are no reason to resend. A sheet's first stats go out once.
local function Signature(sheet)
	local bonus, ench = {}, {}
	for i, slot in ipairs(SLOTS) do
		bonus[i] = sheet.bonus and sheet.bonus[slot] or ""
		ench[i] = sheet.ench and sheet.ench[slot] or ""
	end
	return table.concat(sheet.items, ",") .. "|" .. table.concat(sheet.miss, ",") .. "|" .. sheet.il .. "|" .. (sheet.st and "s" or "")
		.. "|" .. table.concat(bonus, ",") .. "|" .. table.concat(ench, ",")
end

local tries = 0
function Gear.UpdateMe()
	local g, me = ns.G(), ns.Me()
	if not g then return end
	local sheet = Sheet()
	if not sheet then
		-- An item is not loaded yet: retry a few times
		tries = tries + 1
		if tries <= 6 then ns.After(4, Gear.UpdateMe) end
		return
	end
	tries = 0
	local have = g.gear and g.gear[me]
	if not sheet.st and have and have.st then sheet.st = have.st end
	if have and Signature(have) == Signature(sheet) then return end
	Share.Put("K", me, sheet)
end

function Gear.Of(name)
	return Share.ShownOne("K", name)
end

function Gear.Link(sheet, slot)
	local id, bonus, enchant = sheet.items[slot], sheet.bonus and sheet.bonus[slot], sheet.ench and sheet.ench[slot]
	if not bonus then return enchant and ("item:%d:%d"):format(id, enchant) or ("item:" .. id) end
	local _, more = bonus:gsub(":", "")
	return ("item:%d:%s:::::::::::%d:%s"):format(id, enchant or "", more + 1, bonus)
end

-- Only the game knows an enchant's text, so it is read from the enchanted item's tooltip
local function Lines(link)
	local read = C_TooltipInfo and C_TooltipInfo.GetHyperlink
	if not read then return nil end
	local ok, data = pcall(read, link)
	return ok and type(data) == "table" and type(data.lines) == "table" and data.lines or nil
end

local function Words(line)
	local text = type(line) == "table" and line.leftText
	return type(text) == "string" and not ns.IsSecret(text) and text ~= "" and text or nil
end

local said = {}
local function Said(id, enchant)
	if said[enchant] then return said[enchant] end
	local lines = Lines(("item:%d:%d"):format(id, enchant))
	if not lines then return nil end
	local kind = Enum and Enum.TooltipDataLineType and Enum.TooltipDataLineType.ItemEnchantmentPermanent
	local text
	for _, line in ipairs(lines) do
		if kind and type(line) == "table" and line.type == kind then text = text or Words(line) end
	end
	if not text then
		-- Clients without line types: take the last line the bare item lacks
		local bare = {}
		for _, line in ipairs(Lines("item:" .. id) or {}) do
			if Words(line) then bare[Words(line)] = true end
		end
		for _, line in ipairs(next(bare) and lines or {}) do
			if Words(line) and not bare[Words(line)] then text = Words(line) end
		end
	end
	if not text then return nil end
	text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:|]*:", ""):gsub("|r", "")
	-- Some clients write the line as "Enchanted: +7 Stamina"
	local shape = ENCHANTED_TOOLTIP_LINE
	if type(shape) == "string" and shape:find("%s", 1, true) then
		local pattern = "^" .. shape:gsub("%%s", "\1"):gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"):gsub("\1", "(.+)") .. "$"
		text = text:match(pattern) or text
	end
	if text == "" then return nil end
	said[enchant] = text
	return text
end

function Gear.Enchant(sheet, slot)
	local enchant = sheet.ench and sheet.ench[slot]
	if not enchant then return nil end
	return Said(sheet.items[slot], enchant) or "Enchanted"
end

function Gear.Empty(sheet)
	local empty = {}
	for _, slot in ipairs(SLOTS) do
		if sheet.items[slot] == 0 and not OPTIONAL[slot] then empty[#empty + 1] = slot end
	end
	return empty
end

function Gear.SlotNames(slots)
	local names = {}
	for i, slot in ipairs(slots) do names[i] = Gear.NAMES[slot] end
	return table.concat(names, ", ")
end

ns.On("PLAYER_ENTERING_WORLD", function()
	if Gear.started then return end
	Gear.started = true
	ns.After(30, Gear.UpdateMe)
end)
local function Changed()
	if not Gear.started then return end
	ns.Debounce("gear", 15, function()
		-- A new change gets fresh retries even if an earlier look ran out
		tries = 0
		Gear.UpdateMe()
	end)
end
ns.On("PLAYER_EQUIPMENT_CHANGED", Changed)
-- Enchanting a worn item fires no PLAYER_EQUIPMENT_CHANGED, only these
ns.On("ENCHANT_SPELL_COMPLETED", Changed)
ns.On("UNIT_INVENTORY_CHANGED", function(unit)
	if unit == "player" then Changed() end
end)
