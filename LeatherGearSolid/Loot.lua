local _, ns = ...

local Store = ns.Store
local MIN_QUALITY, SAME_DROP = 4, 120

ns.drops = {}

-- Quality comes from the link: a number on this client ("|cnIQ4:"), a color on older ones.
-- Unknown quality stays nil, or every such drop would count as epic.
local HEX = { ["9d9d9d"] = 0, ffffff = 1, ["1eff00"] = 2, ["0070dd"] = 3, a335ee = 4, ff8000 = 5, e6cc80 = 6 }
local function Quality(id, link)
	if link then
		local q = link:match("|cnIQ(%d+):")
		if q then return tonumber(q) end
		local hex = link:match("|c%x%x(%x%x%x%x%x%x)|Hitem:")
		if hex and HEX[hex:lower()] then return HEX[hex:lower()] end
	end
	if C_Item and C_Item.GetItemQualityByID then
		local ok, q = pcall(C_Item.GetItemQualityByID, id)
		if ok and type(q) == "number" then return q end
	end
	local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	if info then
		local ok, _, _, q = pcall(info, id)
		if ok and type(q) == "number" then return q end
	end
	return nil
end

local function InRaidInstance()
	local inside, kind = IsInInstance()
	return inside and kind == "raid"
end

-- The boss a drop came from: the creature looted, else the boss killed in the last few minutes.
-- Named as the raid guide names it, so the guide can list the drop under that boss.
local BOSS_LOOT = 600
local lastKill

local function GuideName(npc, name)
	for _, raid in ipairs(ns.Guide and ns.Guide.Raids() or {}) do
		for _, boss in ipairs(raid.b) do
			if (npc and boss.npc == npc) or (name and boss.n == name) then return boss.n end
		end
	end
	return name
end

for _, event in ipairs({ "ENCOUNTER_END", "BOSS_KILL" }) do
	ns.On(event, function(_, name, _, _, success)
		if event == "ENCOUNTER_END" and success ~= 1 then return end
		if type(name) == "string" and name ~= "" and not ns.IsSecret(name) then lastKill = { n = GuideName(nil, name), t = ns.Now() } end
	end)
end

local function SourceNpc(slot)
	if type(GetLootSourceInfo) ~= "function" then return nil end
	local ok, guid = pcall(GetLootSourceInfo, slot)
	if not ok or type(guid) ~= "string" or ns.IsSecret(guid) then return nil end
	local kind, _, _, _, _, npc = strsplit("-", guid)
	return (kind == "Creature" or kind == "Vehicle") and tonumber(npc) or nil
end

function ns.AddDrop(id, byHand, npc)
	local now = ns.Now()
	for _, d in ipairs(ns.drops) do
		if d.item == id and now - d.t < SAME_DROP then return end
	end
	local place = GetInstanceInfo and GetInstanceInfo() or ""
	table.insert(ns.drops, 1, { item = id, t = now })
	if #ns.drops > 60 then table.remove(ns.drops) end
	local boss = npc and GuideName(npc)
	if not boss and lastKill and now - lastKill.t < BOSS_LOOT then boss = lastKill.n end
	if byHand or place == "" then
		Store.Learn(id, "Added by hand")
	else
		Store.Learn(id, place, type(boss) == "string" and boss or nil)
	end
	ns.Fire("DROP", id)
end

local function Seen(link, npc)
	if not link or ns.IsSecret(link) or not InRaidInstance() then return end
	local id = ns.ItemID(link)
	if id and (Quality(id, link) or 0) >= MIN_QUALITY then ns.AddDrop(id, nil, npc) end
end

ns.On("LOOT_READY", function()
	for slot = 1, GetNumLootItems() do
		local ok, link = pcall(GetLootSlotLink, slot)
		if ok then Seen(link, SourceNpc(slot)) end
	end
end)
ns.On("START_LOOT_ROLL", function(rollID)
	local ok, link = pcall(GetLootRollItemLink, rollID)
	if ok then Seen(link) end
end)
ns.On("CHAT_MSG_LOOT", function(text)
	if ns.IsSecret(text) or type(text) ~= "string" then return end
	-- Keep the color prefix: the quality is read from it
	Seen(text:match("|c[^|]*|Hitem:.-|h.-|h") or text:match("|Hitem:.-|h.-|h"))
end)

-- Rolls
-- Only an officer's addon keeps them, after a drop is announced; none of it is sent anywhere.
ns.rolls = { list = {} }

local rollPattern
local function RollPattern()
	if not rollPattern then
		local text = type(RANDOM_ROLL_RESULT) == "string" and RANDOM_ROLL_RESULT or "%s rolls %d (%d-%d)"
		text = text:gsub("[%(%)%.%+%-%*%?%[%]%^%$]", "%%%0")
		rollPattern = "^" .. text:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)") .. "$"
	end
	return rollPattern
end

-- The roll message may give the first name alone; map it to the full name
local function Roller(name)
	if ns.roster[name] then return name end
	local group, found = ns.Group(), nil
	if group[name] then return name end
	for full in pairs(group) do
		if full:match("^(%S+)") == name then
			if found then return name end
			found = full
		end
	end
	return found or name
end

function ns.StartRolls(item)
	ns.rolls = { item = item, list = {} }
end

ns.On("CHAT_MSG_SYSTEM", function(text)
	if type(text) ~= "string" or ns.IsSecret(text) or not ns.rolls.item or not ns.G() or not ns.IsOfficer(ns.Me()) then return end
	local name, roll, low, high = text:match(RollPattern())
	roll, low, high = tonumber(roll), tonumber(low), tonumber(high)
	if not name or not roll or not low or not high or #ns.rolls.list >= 200 then return end
	table.insert(ns.rolls.list, { name = Roller(name), roll = roll, low = low, high = high })
	if ns.UI and ns.UI.Refresh then ns.UI.Refresh() end
end)

-- Wishlist drop notice

local toast

local function ShowToast(title, line)
	local UI = ns.UI
	if not toast then
		toast = CreateFrame("Button", nil, UIParent)
		toast:SetSize(360, 56)
		toast:SetPoint("TOP", 0, -140)
		toast:SetFrameStrata("DIALOG")
		UI.Box(toast, UI.C.card, UI.C.accent)
		toast.title = UI.Text(toast, "bold", UI.C.accent)
		toast.title:SetPoint("TOPLEFT", 14, -10)
		toast.line = UI.Text(toast, "body", UI.C.text)
		toast.line:SetPoint("TOPLEFT", 14, -30)
		toast.line:SetPoint("RIGHT", -14, 0)
		toast.line:SetWordWrap(false)
		toast:SetScript("OnClick", function(self)
			self:Hide()
			ns.UI.Open(ns.IsOfficer(ns.Me()) and "raid" or "wish")
		end)
	end
	toast.title:SetText(title)
	toast.line:SetText(line)
	toast:Show()
	PlaySound(SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959)
	ns.Debounce("toast", 12, function() toast:Hide() end)
end

ns.Listen("DROP", function(id)
	if not ns.db.ui.alert or not ns.UI then return end
	local mine = Store.Prio(ns.Me(), id)
	if mine then
		ShowToast("On your wishlist", ("%s  |cfff2b35enumber %d|r"):format(ns.ItemText(id), mine))
	elseif ns.IsOfficer(ns.Me()) then
		local wanters = Store.Wanters(id)
		if #wanters > 0 then
			ShowToast(("Wanted by %d"):format(#wanters), ("%s  first: %s"):format(ns.ItemText(id), wanters[1].name))
		end
	end
end)

-- Wishlist lines on item tooltips

local function AddLines(tooltip, id)
	if not id or not ns.G() then return end
	-- Privacy: officers see every wanter; a member sees only their own entry
	local wanters = Store.Wanters(id)
	if not ns.IsOfficer(ns.Me()) then
		local mine = {}
		for _, c in ipairs(wanters) do if c.name == ns.Me() then mine[1] = c end end
		wanters = mine
	end
	if #wanters == 0 then return end
	tooltip:AddLine(" ")
	tooltip:AddLine("Leather Gear Solid wishlists", 0.31, 0.82, 0.71)
	for i = 1, math.min(#wanters, 6) do
		local c = wanters[i]
		local r, g, b = ns.ClassColor(c.name)
		tooltip:AddDoubleLine(c.name, "number " .. c.prio, r, g, b, 0.95, 0.70, 0.37)
	end
	if #wanters > 6 then tooltip:AddLine(("and %d more"):format(#wanters - 6), 0.55, 0.60, 0.64) end
	tooltip:Show()
end

ns.Listen("READY", function()
	if TooltipDataProcessor and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item then
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
			if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
			local id = data and data.id
			if id and not ns.IsSecret(id) then pcall(AddLines, tooltip, id) end
		end)
	else
		for _, tooltip in ipairs({ GameTooltip, ItemRefTooltip }) do
			tooltip:HookScript("OnTooltipSetItem", function(self)
				local _, link = self:GetItem()
				local id = link and ns.ItemID(link)
				if id then pcall(AddLines, self, id) end
			end)
		end
	end
end)
