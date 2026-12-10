local _, ns = ...

local Share = ns.Share
local Bank = {}
ns.Bank = Bank

-- The game shows the guild bank only at the banker, so each visitor shares what their rank sees.
-- A tab is only as fresh as its last visitor, so each records who saw it and when.

local SLOTS = 98
-- Far above any real bank, so a made-up number cannot fill the page
local MAX_COUNT, MAX_COPPER = 1000, 1e12

-- Each tab and log counts only from the member who saw it, or an officer, like profiles
local function Seer(r) return r.by end
local function Seen(r) return Share.Named(r.by) end
local GUILD_BANKER = Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.GuildBanker or 10

Share.Define({
	key = "B", field = "bank", signal = "BANK", owner = Seer, vouch = true, fits = Seen,
	clean = function(_, r)
		if not Share.Named(r.by) then return nil end
		if r.id == "gold" then
			return { by = ns.Store.Name(r.by), c = math.max(0, math.min(MAX_COPPER, math.floor(tonumber(r.c) or 0))) }
		end
		local tab = tonumber(r.n)
		if not tab or tab < 1 or tab > 8 or r.id ~= "tab" .. tab then return nil end
		local items = {}
		if type(r.items) == "table" then
			for i = 1, SLOTS do
				local entry = r.items[i]
				if type(entry) ~= "table" or type(entry[1]) ~= "number" then break end
				items[i] = { math.floor(entry[1]), math.max(1, math.min(MAX_COUNT, math.floor(tonumber(entry[2]) or 1))) }
			end
		end
		return { by = ns.Store.Name(r.by), n = tab, name = Share.Text(r.name, 30) or ("Tab " .. tab), icon = type(r.icon) == "number" and r.icon or nil, items = items, pub = r.pub == true or nil }
	end,
})

-- The bank log per tab and for the gold, as its last visitor read it.
-- The game gives times only to the hour.
local LOG_MAX = 25
local KINDS = { d = true, w = true, m = true, r = true, b = true }
Bank.KIND = { d = "Deposited", w = "Withdrew", m = "Moved", r = "Repair", b = "Bought a tab" }

Share.Define({
	key = "J", field = "banklog", signal = "BANK", owner = Seer, vouch = true, fits = Seen,
	clean = function(_, r)
		if not Share.Named(r.by) or type(r.e) ~= "table" then return nil end
		local tab = tonumber(r.n)
		if r.id ~= "gold" and (not tab or tab < 1 or tab > 8 or r.id ~= "tab" .. tab) then return nil end
		local entries = {}
		for i = 1, LOG_MAX do
			local e = r.e[i]
			if type(e) ~= "table" or not KINDS[e[1]] or type(e[3]) ~= "number" or type(e[5]) ~= "number" then break end
			entries[i] = { e[1], Share.Text(e[2], 48) or "", math.max(0, math.min(MAX_COPPER, math.floor(e[3]))), math.max(1, math.min(MAX_COUNT, math.floor(tonumber(e[4]) or 1))), math.floor(e[5]) }
		end
		return { by = ns.Store.Name(r.by), n = r.id ~= "gold" and tab or nil, e = entries }
	end,
})

-- The log of a tab, or of the gold: newest first, each { kind, who, item or copper, count, when }
function Bank.Log(id)
	return Share.ShownOne("J", id)
end

function Bank.Enabled()
	return ns.db ~= nil and ns.db.ui.bankShare ~= false
end

function Bank.Tabs()
	local tabs, shown = {}, Share.Shown("B")
	for id, r in pairs(shown) do
		if id ~= "gold" and r.pub then tabs[#tabs + 1] = r end
	end
	table.sort(tabs, function(a, b) return a.n < b.n end)
	return tabs, shown.gold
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
	if not (have and have.pub) and ns.IsOfficer(ns.Me()) then return end
	if have and have.pub and have.name == name and Signature(have.items) == Signature(items) and have.t > ns.Now() - 6 * 3600 then return end
	Share.Put("B", "tab" .. tab, { by = ns.Me(), n = tab, name = name, icon = ok and type(icon) == "number" and icon or nil, items = items, pub = true })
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

local function Ago(years, months, days, hours)
	if type(years) ~= "number" or type(months) ~= "number" or type(days) ~= "number" or type(hours) ~= "number" then return 0 end
	return ((years * 365 + months * 30 + days) * 24 + hours) * 3600
end

-- What was done, without when: the same log read an hour later is the same log
local function LogSignature(entries)
	local parts = {}
	for i, e in ipairs(entries) do parts[i] = e[1] .. e[2] .. ":" .. e[3] .. "x" .. e[4] end
	return table.concat(parts, ",")
end

local function SaveLog(id, tab, entries)
	local g = ns.G()
	if not g then return end
	local have = g.banklog and g.banklog[id]
	local tabRecord = tab and g.bank and g.bank["tab" .. tab]
	if tab and ns.IsOfficer(ns.Me()) and not (tabRecord and tabRecord.pub) then return end
	if have and LogSignature(have.e) == LogSignature(entries) then return end
	Share.Put("J", id, { by = ns.Me(), n = tab, e = entries })
end

-- The newest lines of a tab's log; the game numbers them oldest first
local function ReadLog(tab)
	local okN, n = pcall(GetNumGuildBankTransactions, tab)
	if not okN or type(n) ~= "number" then return nil end
	local entries, now = {}, ns.Now()
	for i = n, math.max(1, n - LOG_MAX + 1), -1 do
		local ok, kind, name, link, count, _, _, years, months, days, hours = pcall(GetGuildBankTransaction, tab, i)
		local id = ok and type(link) == "string" and ns.ItemID(link)
		local k = ok and type(kind) == "string" and kind:sub(1, 1):lower()
		if id and KINDS[k] then
			entries[#entries + 1] = { k, type(name) == "string" and not ns.IsSecret(name) and ns.Short(name) or "", id, tonumber(count) or 1,
				math.floor((now - Ago(years, months, days, hours)) / 3600) * 3600 }
		end
	end
	return entries
end

local function ReadMoneyLog()
	if not (GetNumGuildBankMoneyTransactions and GetGuildBankMoneyTransaction) then return nil end
	local okN, n = pcall(GetNumGuildBankMoneyTransactions)
	if not okN or type(n) ~= "number" then return nil end
	local entries, now = {}, ns.Now()
	for i = n, math.max(1, n - LOG_MAX + 1), -1 do
		local ok, kind, name, amount, years, months, days, hours = pcall(GetGuildBankMoneyTransaction, i)
		local k = ok and type(kind) == "string" and kind:sub(1, 1):lower()
		if KINDS[k] and type(amount) == "number" then
			entries[#entries + 1] = { k, type(name) == "string" and not ns.IsSecret(name) and ns.Short(name) or "", amount, 1,
				math.floor((now - Ago(years, months, days, hours)) / 3600) * 3600 }
		end
	end
	return entries
end

-- The sweep queries one tab at a time and reads it when the game says its slots arrived
local open, queue, waiting = false, {}, nil
local Next

-- A log is read when the game says it arrived, or after a timeout if it says nothing
local logWait
local function LogDone()
	local w = logWait
	if not w then return end
	logWait = nil
	if open then
		local entries
		if w.tab then entries = ReadLog(w.tab) else entries = ReadMoneyLog() end
		if entries and (#entries > 0 or Bank.Log(w.id)) then SaveLog(w.id, w.tab, entries) end
	end
	w.done()
end

local function AskLog(tab, done)
	if not (QueryGuildBankLog and GetNumGuildBankTransactions and GetGuildBankTransaction) then return done() end
	local w = { tab = tab, id = tab and ("tab" .. tab) or "gold", done = done }
	logWait = w
	pcall(QueryGuildBankLog, tab or ((MAX_GUILDBANK_TABS or 8) + 1))
	ns.After(1.5, function() if logWait == w then LogDone() end end)
end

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
	-- A tab that held items and now reads empty is queried once more before it is believed
	if items and #items == 0 and have and #have.items > 0 and not w.confirmed then
		w.confirmed = true
		pcall(QueryGuildBankTab, w.tab)
		ns.After(1.5, function() if waiting == w then Read(true) end end)
		return
	end
	if items then Save(w.tab, items) end
	waiting = nil
	AskLog(w.tab, function() ns.After(0.4, Next) end)
end

function Next()
	local tab = table.remove(queue, 1)
	if not tab or not open then
		waiting = nil
		-- The gold's log goes last, once a visit
		if open and queue.gold then
			queue.gold = nil
			AskLog(nil, function() end)
		end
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
		queue.gold = true
		if not waiting and not logWait then Next() end
	end)
end

local function Closed()
	open, waiting, logWait = false, nil, nil
	wipe(queue)
end

ns.On("GUILDBANKLOG_UPDATE", function()
	if not open or not logWait then return end
	local w = logWait
	ns.Debounce("banklog", 0.2, function() if logWait == w then LogDone() end end)
end)

ns.On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(kind) if kind == GUILD_BANKER then Opened() end end)
ns.On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(kind) if kind == GUILD_BANKER then Closed() end end)
ns.On("GUILDBANKFRAME_OPENED", Opened)
ns.On("GUILDBANKFRAME_CLOSED", Closed)
ns.On("GUILDBANK_UPDATE_MONEY", function()
	if not open then return end
	ns.Debounce("bankgold", 1, function()
		SaveGold()
		if open and not waiting and not logWait then AskLog(nil, function() end) end
	end)
end)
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
				if not logWait then AskLog(tab, function() end) end
			end
		end)
	end
end)
