local _, ns = ...

local Share = ns.Share
local Gear = {}
ns.Gear = Gear

-- Every member's addon tells the guild what that character wears: the item in each slot, the average item
-- level, and which slots lack an enchant. Officers see at a glance who is ready for a raid.

local SLOTS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 }
Gear.SLOTS = SLOTS
Gear.NAMES = {
	[1] = "Head", [2] = "Neck", [3] = "Shoulder", [5] = "Chest", [6] = "Waist", [7] = "Legs", [8] = "Feet", [9] = "Wrist", [10] = "Hands",
	[11] = "Ring", [12] = "Ring", [13] = "Trinket", [14] = "Trinket", [15] = "Back", [16] = "Main hand", [17] = "Off hand", [18] = "Ranged",
}
-- The slots nearly every raider enchants; an off hand and a ranged slot may rightly be empty
local ENCHANTED = { [15] = true, [5] = true, [9] = true, [10] = true, [8] = true, [16] = true }
local OPTIONAL = { [17] = true, [18] = true }

Share.Define({
	key = "K", field = "gear", signal = "GEAR",
	live = function(_, r) return not ns.rosterReady or ns.roster[r.id] ~= nil end,
	clean = function(_, r)
		if not Share.Member(r.id) or type(r.items) ~= "table" then return nil end
		local items, miss = {}, {}
		for slot = 1, 18 do items[slot] = math.max(0, math.floor(tonumber(r.items[slot]) or 0)) end
		if type(r.miss) == "table" then
			for i = 1, 8 do
				local slot = tonumber(r.miss[i])
				if not slot or not Gear.NAMES[slot] then break end
				miss[i] = slot
			end
		end
		return { items = items, miss = miss, il = math.max(0, math.min(9999, math.floor(tonumber(r.il) or 0))) }
	end,
})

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

-- What this character wears now, or nothing while an item is still loading
local function Sheet()
	local items, miss, sum, count = {}, {}, 0, 0
	for slot = 1, 18 do items[slot] = 0 end
	for _, slot in ipairs(SLOTS) do
		local link = GetInventoryItemLink and GetInventoryItemLink("player", slot)
		-- Right after login the game can know the slot holds an item before it has the item's link: that is
		-- a sheet still loading, not an empty slot
		if not link and GetInventoryItemID then
			local ok, worn = pcall(GetInventoryItemID, "player", slot)
			if ok and worn and not ns.IsSecret(worn) then return nil end
		end
		if link and not ns.IsSecret(link) then
			local id, enchant = link:match("item:(%d+):(%d*)")
			if not id then return nil end
			local level = ItemLevel(link)
			if not level then return nil end
			items[slot] = tonumber(id)
			sum, count = sum + level, count + 1
			if ENCHANTED[slot] and (enchant == "" or enchant == "0") then miss[#miss + 1] = slot end
		end
	end
	return { items = items, miss = miss, il = count > 0 and math.floor(sum / count * 10 + 0.5) or 0 }
end

local function Signature(sheet)
	return table.concat(sheet.items, ",") .. "|" .. table.concat(sheet.miss, ",") .. "|" .. sheet.il
end

local tries = 0
function Gear.UpdateMe()
	local g, me = ns.G(), ns.Me()
	if not g then return end
	local sheet = Sheet()
	if not sheet then
		-- An item the client has not loaded yet: look again shortly, a few times
		tries = tries + 1
		if tries <= 6 then ns.After(4, Gear.UpdateMe) end
		return
	end
	tries = 0
	local have = g.gear and g.gear[me]
	if have and Signature(have) == Signature(sheet) then return end
	Share.Put("K", me, sheet)
end

function Gear.Of(name)
	local g = ns.G()
	return g and g.gear and g.gear[name] or nil
end

-- Slots with nothing in them, the off hand and ranged slot left out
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
ns.On("PLAYER_EQUIPMENT_CHANGED", function()
	if not Gear.started then return end
	ns.Debounce("gear", 15, function()
		-- A new change gets its own tries, whatever an earlier look ran out of
		tries = 0
		Gear.UpdateMe()
	end)
end)
