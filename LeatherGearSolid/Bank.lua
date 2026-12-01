local _, ns = ...

local Share = ns.Share
local Bank = {}
ns.Bank = Bank

-- The game lets an addon read the guild bank only while it is open at the banker. So whoever opens it
-- records what their rank can see, and that picture is shared: every member can look at the bank anywhere.
-- A tab is as true as its last visitor, so each one says who saw it and when.

local SLOTS = 98
local GUILD_BANKER = Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.GuildBanker or 10

Share.Define({
	key = "B", field = "bank", signal = "BANK",
	clean = function(_, r)
		if not Share.Member(r.by) then return nil end
		if r.id == "gold" then
			return { by = r.by, c = math.max(0, math.floor(tonumber(r.c) or 0)) }
		end
		local tab = tonumber(r.n)
		if not tab or tab < 1 or tab > 8 or r.id ~= "tab" .. tab then return nil end
		local items = {}
		if type(r.items) == "table" then
			for i = 1, SLOTS do
				local entry = r.items[i]
				if type(entry) ~= "table" or type(entry[1]) ~= "number" then break end
				items[i] = { math.floor(entry[1]), math.max(1, math.floor(tonumber(entry[2]) or 1)) }
			end
		end
		return { by = r.by, n = tab, name = Share.Text(r.name, 30) or ("Tab " .. tab), icon = type(r.icon) == "number" and r.icon or nil, items = items }
	end,
})

function Bank.Enabled()
	return ns.db ~= nil and ns.db.ui.bankShare ~= false
end

-- Every tab somebody has seen, in order, and the gold
function Bank.Tabs()
	local g, tabs = ns.G(), {}
	for id, r in pairs(g and g.bank or {}) do
		if id ~= "gold" then tabs[#tabs + 1] = r end
	end
	table.sort(tabs, function(a, b) return a.n < b.n end)
	return tabs, g and g.bank and g.bank.gold or nil
end

local function Signature(items)
	local parts = {}
	for i, entry in ipairs(items) do parts[i] = entry[1] .. "x" .. entry[2] end
	return table.concat(parts, ",")
end

-- The items of a tab added up per item, or nothing with the reason: a link the client has not loaded yet
-- ("wait"), or a tab that looks empty while nothing said its slots arrived ("empty")
local function ReadTab(tab, trustEmpty)
	local totals, waiting = {}, false
	for slot = 1, SLOTS do
		local ok, texture, count = pcall(GetGuildBankItemInfo, tab, slot)
		if ok and texture then
			local okLink, link = pcall(GetGuildBankItemLink, tab, slot)
			local id = okLink and ns.ItemID(link)
			if id then totals[id] = (totals[id] or 0) + (tonumber(count) or 1) else waiting = true end
		end
	end
	if waiting then return nil, "wait" end
	local items = {}
	for id, count in pairs(totals) do items[#items + 1] = { id, count } end
	if #items == 0 and not trustEmpty then return nil, "empty" end
	table.sort(items, function(a, b) return a[1] < b[1] end)
	return items
end

local function Save(tab, items)
	local g = ns.G()
	if not g then return end
	local ok, name, icon = pcall(GetGuildBankTabInfo, tab)
	local have = g.bank and g.bank["tab" .. tab]
	name = ok and type(name) == "string" and name or ("Tab " .. tab)
	if have and have.name == name and Signature(have.items) == Signature(items) and have.t > ns.Now() - 6 * 3600 then return end
	Share.Put("B", "tab" .. tab, { by = ns.Me(), n = tab, name = name, icon = ok and type(icon) == "number" and icon or nil, items = items })
end

local function SaveGold()
	local g = ns.G()
	if not g or not GetGuildBankMoney then return end
	local ok, copper = pcall(GetGuildBankMoney)
	if not ok or type(copper) ~= "number" then return end
	local have = g.bank and g.bank.gold
	if have and have.c == copper and have.t > ns.Now() - 6 * 3600 then return end
	Share.Put("B", "gold", { by = ns.Me(), c = copper })
end

-- The sweep: one tab asked for at a time, read when the game says its slots came
local open, queue, waiting = false, {}, nil
local Next

local function Read(fromEvent)
	local w = waiting
	if not w or not open then return end
	local items, why = ReadTab(w.tab, fromEvent)
	if why == "wait" and w.tries < 4 then
		w.tries = w.tries + 1
		ns.After(0.6, function() if waiting == w then Read(fromEvent) end end)
		return
	end
	local g = ns.G()
	local have = g and g.bank and g.bank["tab" .. w.tab]
	-- A tab that held items and now reads empty is asked for once more before it is believed
	if items and #items == 0 and have and #have.items > 0 and not w.confirmed then
		w.confirmed = true
		pcall(QueryGuildBankTab, w.tab)
		ns.After(1.5, function() if waiting == w then Read(true) end end)
		return
	end
	if items then Save(w.tab, items) end
	waiting = nil
	ns.After(0.4, Next)
end

function Next()
	local tab = table.remove(queue, 1)
	if not tab or not open then
		waiting = nil
		return
	end
	local w = { tab = tab, at = GetTime(), tries = 0 }
	waiting = w
	pcall(QueryGuildBankTab, tab)
	ns.After(2, function() if waiting == w then Read(false) end end)
end

local function Opened()
	if open or not Bank.Enabled() or not ns.G() or not (GetNumGuildBankTabs and GetGuildBankTabInfo and GetGuildBankItemInfo and QueryGuildBankTab) then return end
	open = true
	-- The tab list is not there the instant the window opens
	ns.After(1, function()
		if not open then return end
		wipe(queue)
		local ok, tabs = pcall(GetNumGuildBankTabs)
		for tab = 1, ok and tonumber(tabs) or 0 do
			local okInfo, _, _, viewable = pcall(GetGuildBankTabInfo, tab)
			if okInfo and viewable then queue[#queue + 1] = tab end
		end
		SaveGold()
		if not waiting then Next() end
	end)
end

local function Closed()
	open, waiting = false, nil
	wipe(queue)
end

ns.On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(kind) if kind == GUILD_BANKER then Opened() end end)
ns.On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(kind) if kind == GUILD_BANKER then Closed() end end)
ns.On("GUILDBANKFRAME_OPENED", Opened)
ns.On("GUILDBANKFRAME_CLOSED", Closed)
ns.On("GUILDBANK_UPDATE_MONEY", function() if open then ns.Debounce("bankgold", 1, SaveGold) end end)
ns.On("GUILDBANKBAGSLOTS_CHANGED", function()
	if not open then return end
	if waiting then
		local w = waiting
		if GetTime() - w.at > 0.05 then ns.Debounce("bankread", 0.3, function() if waiting == w then Read(true) end end) end
	elseif GetCurrentGuildBankTab then
		-- A deposit or a withdrawal outside the sweep: the tab on screen is read again
		ns.Debounce("bankchange", 1.5, function()
			local ok, tab = pcall(GetCurrentGuildBankTab)
			if open and not waiting and ok and type(tab) == "number" and tab > 0 then
				local items = ReadTab(tab, true)
				if items then Save(tab, items) end
			end
		end)
	end
end)
