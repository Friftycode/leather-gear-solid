-- Fills an invented guild through the addon's own functions, as its members' addons would, and writes each
-- page of the window for tools/preview.py to draw. lua5.1 tools/preview.lua <out folder>
ROOT = arg[0]:match("^(.*)tools/[^/]+$") or "./"
RECORD = true
dofile(ROOT .. "test/mock.lua")
dofile(ROOT .. "tools/dump.lua")
local OUT = arg[1] or "/tmp/preview"
local ok, ITEMS = pcall(dofile, ROOT .. "tools/items.lua")
if not ok then ITEMS = {} end

ASKED = {}
local RANKS = { [0] = "Guild Master", "Officer", "Raider", "Member", "Initiate" }
-- name, rank, class, level, zone, online, hours away, has the addon
local MEMBERS = {
	{ "Maren Coldwater", 0, "Mage", 60, "Ironforge", true, 0, true },
	{ "Odric Fallowmere", 1, "Paladin", 60, "Stormwind City", true, 0, true },
	{ "Tobin Ashgrove", 1, "Warlock", 60, "Blackrock Mountain", true, 0, true },
	{ "Brakka Stonehand", 2, "Warrior", 60, "Blackrock Mountain", true, 0, true },
	{ "Corin Vale", 2, "Paladin", 60, "Eastern Plaguelands", true, 0, true },
	{ "Ilsa Thornwood", 2, "Druid", 60, "Felwood", true, 0, true },
	{ "Keth Varrow", 2, "Hunter", 60, "Winterspring", true, 0, true },
	{ "Lysa Windmere", 2, "Priest", 60, "Scholomance", true, 0, true },
	{ "Sella Brightmoor", 2, "Priest", 60, "Stratholme", true, 0, true },
	{ "Wynn Harrowgate", 2, "Rogue", 60, "Stratholme", true, 0, true },
	{ "Jorah Pike", 3, "Warlock", 49, "Searing Gorge", true, 0, false },
	{ "Pella Quickwater", 3, "Mage", 58, "Tanaris", true, 0, false },
	{ "Rurik Emberfall", 3, "Warrior", 54, "Burning Steppes", true, 0, false },
	{ "Tavi Marshwell", 3, "Hunter", 47, "Feralas", true, 0, false },
	{ "Brenna Locke", 4, "Priest", 41, "Stranglethorn Vale", true, 0, false },
	{ "Mirren Holt", 4, "Mage", 34, "Hillsbrad Foothills", true, 0, false },
	{ "Dunmar Greyforge", 2, "Shaman", 60, "Ironforge", false, 3, true },
	{ "Alda Fenwick", 3, "Paladin", 60, "Stormwind City", false, 9, false },
	{ "Harn Blackbriar", 3, "Rogue", 52, "Un'Goro Crater", false, 20, false },
	{ "Nessa Greenlow", 3, "Druid", 60, "Darnassus", false, 48, false },
	{ "Edda Fairwind", 3, "Hunter", 38, "Arathi Highlands", false, 120, false },
	{ "Orin Tallow", 4, "Shaman", 22, "Duskwood", false, 290, false },
}
local roster, C = {}, {}
for i, m in ipairs(MEMBERS) do roster[i] = { m[1], m[2], m[3] } end

local COLORS = {
	WARRIOR = { 0.78, 0.61, 0.43 }, MAGE = { 0.41, 0.80, 0.94 }, ROGUE = { 1, 0.96, 0.41 }, DRUID = { 1, 0.49, 0.04 }, HUNTER = { 0.67, 0.83, 0.45 },
	SHAMAN = { 0, 0.44, 0.87 }, PRIEST = { 1, 1, 1 }, WARLOCK = { 0.58, 0.51, 0.79 }, PALADIN = { 0.96, 0.55, 0.73 },
}
local QUALITY = { [0] = "9d9d9d", "ffffff", "1eff00", "0070dd", "a335ee", "ff8000" }

local function Dress(c)
	local env = c.env
	env.GetGuildRosterInfo = function(i)
		local m = MEMBERS[i]
		return m[1] .. "-77", RANKS[m[2]], m[2], m[4], m[3], m[6] and m[5] or "", "", "", m[6], 0, m[3]:upper(), 0, 0, false, false, 0, "Player-77-" .. i
	end
	env.GetGuildRosterLastOnline = function(i)
		local h = MEMBERS[i][7]
		return 0, 0, math.floor(h / 24), h % 24
	end
	env.GuildControlGetNumRanks = function() return 5 end
	env.GuildControlGetRankName = function(i) return RANKS[i - 1] end
	env.CLASS_ICON_TCOORDS = {
		WARRIOR = { 0, 0.25, 0, 0.25 }, MAGE = { 0.25, 0.49609375, 0, 0.25 }, ROGUE = { 0.49609375, 0.7421875, 0, 0.25 }, DRUID = { 0.7421875, 0.98828125, 0, 0.25 },
		HUNTER = { 0, 0.25, 0.25, 0.5 }, SHAMAN = { 0.25, 0.49609375, 0.25, 0.5 }, PRIEST = { 0.49609375, 0.7421875, 0.25, 0.5 }, WARLOCK = { 0.7421875, 0.98828125, 0.25, 0.5 },
		PALADIN = { 0, 0.25, 0.5, 0.75 },
	}
	env.RAID_CLASS_COLORS = {}
	for k, v in pairs(COLORS) do
		env.RAID_CLASS_COLORS[k] = { r = v[1], g = v[2], b = v[3], colorStr = ("ff%02x%02x%02x"):format(v[1] * 255, v[2] * 255, v[3] * 255) }
	end
	env.ITEM_QUALITY_COLORS = {}
	for q, hex in pairs(QUALITY) do env.ITEM_QUALITY_COLORS[q] = { hex = "|cff" .. hex } end
	env.GetItemInfo = function(id)
		local n = tonumber(id) or tonumber(tostring(id):match("item:(%d+)"))
		ASKED[n or 0] = true
		local it = ITEMS[n]
		if not it then return nil end
		return it[1], "|cff" .. QUALITY[it[2]] .. "|Hitem:" .. id .. "::::|h[" .. it[1] .. "]|h|r", it[2], 60, 0, "Armor", "", 1, "", "Interface\\Icons\\" .. it[3]
	end
	env.GetItemInfoInstant = function(id)
		ASKED[tonumber(id) or 0] = true
		local it = ITEMS[tonumber(id) or 0]
		return id, "Armor", "", "", "Interface\\Icons\\" .. (it and it[3] or ("item_" .. tostring(id)))
	end
	env.UnitFactionGroup = function() return "Alliance" end
	env.GetAddOnMetadata = function() return VERSION end
	env.C_AddOns = { GetAddOnMetadata = function() return VERSION end }
end

PREPARE = Dress
for line in io.lines(ROOT .. "LeatherGearSolid/LeatherGearSolid.toc") do
	VERSION = VERSION or line:match("^## Version: (.+)$")
end

for i, m in ipairs(MEMBERS) do
	if m[8] then
		local first, surname = m[1]:match("^(%S+) (.+)$")
		local c = NewClient(first, surname, "Leather Gear Solid", m[2], roster)
		c.ns.VERSION = VERSION
		C[m[1]] = c
	end
end
local V = C["Maren Coldwater"]
-- What the game's own guild window knows of the members without the addon
local CLUB = {
	["Maren Coldwater"] = { role = 1 }, ["Odric Fallowmere"] = { role = 3 }, ["Tobin Ashgrove"] = { role = 3 },
	["Jorah Pike"] = { p1 = "Engineering", r1 = 1, p2 = "Mining", r2 = 1 }, ["Pella Quickwater"] = { p1 = "Enchanting", r1 = 1, p2 = "Tailoring", r2 = 1 },
	["Rurik Emberfall"] = { p1 = "Mining", r1 = 1, p2 = "Skinning", r2 = 1 }, ["Tavi Marshwell"] = { p1 = "Leatherworking", r1 = 1, p2 = "Skinning", r2 = 1 },
	["Alda Fenwick"] = { p1 = "Blacksmithing", r1 = 1, p2 = "Mining", r2 = 1 }, ["Harn Blackbriar"] = { p1 = "Leatherworking", r1 = 1, p2 = "Skinning", r2 = 1 },
	["Nessa Greenlow"] = { p1 = "Alchemy", r1 = 1, p2 = "Herbalism", r2 = 1 }, ["Edda Fairwind"] = { p1 = "Skinning", r1 = 1 },
}
for _, c in pairs(C) do
	for name, extra in pairs(CLUB) do c.club[name] = extra end
	for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "GUILD_ROSTER_UPDATE" }) do Event(c, e, "LeatherGearSolid") end
end
Run(60)

-- Professions, as each character's skill list has them
local SKILLS = {
	["Maren Coldwater"] = { { "Enchanting", 300 }, { "Tailoring", 300 }, { "Cooking", 285 }, { "First Aid", 300 } },
	["Odric Fallowmere"] = { { "Blacksmithing", 300 }, { "Mining", 300 }, { "First Aid", 300 } },
	["Tobin Ashgrove"] = { { "Herbalism", 300 }, { "Tailoring", 295 }, { "Fishing", 210 } },
	["Brakka Stonehand"] = { { "Blacksmithing", 290 }, { "Mining", 300 }, { "Cooking", 240 } },
	["Corin Vale"] = { { "Engineering", 280 }, { "Mining", 300 } },
	["Ilsa Thornwood"] = { { "Alchemy", 285 }, { "Herbalism", 300 }, { "First Aid", 300 } },
	["Keth Varrow"] = { { "Engineering", 300 }, { "Mining", 295 }, { "Fishing", 300 } },
	["Lysa Windmere"] = { { "Enchanting", 265 }, { "Tailoring", 300 } },
	["Sella Brightmoor"] = { { "Alchemy", 300 }, { "Herbalism", 300 }, { "Cooking", 300 }, { "First Aid", 300 } },
	["Wynn Harrowgate"] = { { "Leatherworking", 300 }, { "Skinning", 300 } },
	["Dunmar Greyforge"] = { { "Enchanting", 290 }, { "Tailoring", 280 } },
}
for name, list in pairs(SKILLS) do
	local c = C[name]
	c.env.GetNumSkillLines = function() return #list + 1 end
	c.env.GetSkillLineInfo = function(i)
		if i == 1 then return "Professions", true, true end
		return list[i - 1][1], false, false, list[i - 1][2]
	end
	c.ns.Share.UpdateMe()
end
Run(60)
SCEN = { C = C, V = V, MEMBERS = MEMBERS, OUT = OUT, SKILLS = SKILLS }
dofile(ROOT .. "tools/scenes.lua")
