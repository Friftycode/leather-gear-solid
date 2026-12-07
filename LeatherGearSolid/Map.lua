local _, ns = ...

local Comm = ns.Comm
local Map = {}
ns.Map = Map

-- Guildmates on the world map: a class icon where each one is who shares their place. Nothing is stored;
-- a place not renewed for a few minutes is dropped. The game gives no position inside instances.

local SEND_EVERY, RESEND, STALE = 30, 120, 330
local ICONS = "Interface\\TargetingFrame\\UI-Classes-Circles"
local PIN_SIZE = 18

local places, pins, used = {}, {}, 0
local lastSent, lastAt, gone = nil, 0, true

function Map.Enabled()
	return ns.db ~= nil and ns.db.ui.map ~= false
end

-- Where this character is: map, x and y in ten-thousandths, or nothing inside an instance
local function Where()
	local inside = IsInInstance and IsInInstance()
	if ns.IsSecret(inside) or inside then return nil end
	local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
	if type(map) ~= "number" or ns.IsSecret(map) then return nil end
	local ok, pos = pcall(C_Map.GetPlayerMapPosition, map, "player")
	if not (ok and pos and pos.GetXY) then return nil end
	local x, y = pos:GetXY()
	if type(x) ~= "number" or type(y) ~= "number" or ns.IsSecret(x) or x <= 0 or y <= 0 or x > 1 or y > 1 then return nil end
	return map, math.floor(x * 10000 + 0.5), math.floor(y * 10000 + 0.5)
end

local function Tell(force)
	if not ns.G() then return end
	local map, x, y
	if Map.Enabled() then map, x, y = Where() end
	if not map then
		if not gone then
			gone, lastSent = true, nil
			Comm.Send({ k = "L", x = true })
		end
		return
	end
	local key = map .. ":" .. x .. ":" .. y
	local now = GetTime()
	if not force and ((key == lastSent and now - lastAt < RESEND) or now - lastAt < SEND_EVERY) then return end
	lastSent, lastAt, gone = key, now, false
	Comm.Send({ k = "L", m = map, a = x, b = y })
end
Map.Tell = Tell

function Map.Places()
	return places
end

ns.Store.handlers.L = function(_, m, sender)
	if m.x then
		places[sender] = nil
	elseif type(m.m) == "number" and type(m.a) == "number" and type(m.b) == "number" and m.a >= 0 and m.a <= 10000 and m.b >= 0 and m.b <= 10000 then
		places[sender] = { map = m.m, x = m.a / 10000, y = m.b / 10000, t = GetTime() }
	end
	Map.Draw()
end

-- A newcomer sees everyone within seconds, those standing still too
ns.Listen("HELLO", function()
	ns.Debounce("mapHello", 2 + math.random() * 4, function() Tell(true) end)
end)

-- A place on another map moved onto the one shown, through the game's world coordinates
local function Onto(place, shown)
	if place.map == shown then return place.x, place.y end
	if not (C_Map.GetWorldPosFromMapPos and C_Map.GetMapPosFromWorldPos and CreateVector2D) then return nil end
	local ok, continent, world = pcall(C_Map.GetWorldPosFromMapPos, place.map, CreateVector2D(place.x, place.y))
	if not (ok and continent and world) or ns.IsSecret(continent) then return nil end
	local ok2, _, pos = pcall(C_Map.GetMapPosFromWorldPos, continent, world, shown)
	if not (ok2 and pos and pos.GetXY) then return nil end
	local x, y = pos:GetXY()
	if type(x) ~= "number" or type(y) ~= "number" or x < 0 or y < 0 or x > 1 or y > 1 then return nil end
	return x, y
end

local function Tooltip(pin)
	GameTooltip:SetOwner(pin, "ANCHOR_RIGHT")
	local m = ns.roster[pin.name]
	local r, g, b = ns.ClassColor(pin.name)
	GameTooltip:SetText(pin.name, r, g, b)
	if m then GameTooltip:AddLine(("Level %d %s"):format(m.level, m.class or ""), 1, 1, 1) end
	if m and m.zone ~= "" then GameTooltip:AddLine(m.zone, 0.8, 0.76, 0.69) end
	GameTooltip:AddLine("Leather Gear Solid", 1, 0.82, 0)
	GameTooltip:Show()
end

local function NewPin(canvas)
	local pin = CreateFrame("Frame", nil, canvas)
	pin:SetSize(PIN_SIZE, PIN_SIZE)
	-- The hover is ours for the tooltip; the clicks stay the map's
	pin:EnableMouse(true)
	if pin.SetMouseClickEnabled then
		pin:SetMouseClickEnabled(false)
		pin:SetMouseMotionEnabled(true)
	end
	pin.icon = pin:CreateTexture(nil, "OVERLAY")
	pin.icon:SetAllPoints()
	pin:SetScript("OnEnter", Tooltip)
	pin:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return pin
end

local function Level(map, canvas)
	local ok, manager = pcall(function() return map.GetPinFrameLevelsManager and map:GetPinFrameLevelsManager() end)
	if ok and type(manager) == "table" and manager.GetValidFrameLevel then
		local ok2, level = pcall(manager.GetValidFrameLevel, manager, "PIN_FRAME_LEVEL_GROUP_MEMBER")
		if ok2 and type(level) == "number" and level > 0 then return level + 1 end
	end
	return (canvas:GetFrameLevel() or 0) + 200
end

function Map.Draw()
	local map = WorldMapFrame
	local count = 0
	if map and map:IsShown() and map.GetCanvas and map.GetMapID and Map.Enabled() then
		local canvas, shown = map:GetCanvas(), map:GetMapID()
		if canvas and shown then
			local w, h = canvas:GetWidth(), canvas:GetHeight()
			local scale = map.GetCanvasScale and map:GetCanvasScale() or 1
			if not scale or scale <= 0 then scale = 1 end
			local level, group = Level(map, canvas), ns.Group()
			for name, place in pairs(places) do
				local m = ns.roster[name]
				-- The game already shows your own party and raid
				if m and name ~= ns.Me() and not group[name] then
					local x, y = Onto(place, shown)
					if x then
						count = count + 1
						local pin = pins[count]
						if not pin then
							pin = NewPin(canvas)
							pins[count] = pin
						end
						if pin:GetParent() ~= canvas then pin:SetParent(canvas) end
						-- The same size on screen at any zoom
						local s = 1 / scale
						pin:SetScale(s)
						pin:SetFrameLevel(level)
						pin:ClearAllPoints()
						pin:SetPoint("CENTER", canvas, "TOPLEFT", x * w / s, -y * h / s)
						local coords = CLASS_ICON_TCOORDS and m.classFile and CLASS_ICON_TCOORDS[m.classFile]
						if coords then
							pin.icon:SetTexture(ICONS)
							pin.icon:SetTexCoord(unpack(coords))
						else
							pin.icon:SetTexture("Interface\\Minimap\\PartyRaidBlips")
							pin.icon:SetTexCoord(0, 0.125, 0, 0.5)
						end
						pin.name = name
						pin:Show()
					end
				end
			end
		end
	end
	for i = count + 1, used do pins[i]:Hide() end
	used = count
end

local hooked
local function Hook()
	local map = WorldMapFrame
	if hooked or not map then return end
	hooked = true
	if map.HookScript then
		map:HookScript("OnShow", function() Map.Draw() end)
		map:HookScript("OnHide", function() Map.Draw() end)
	end
	if map.OnMapChanged then hooksecurefunc(map, "OnMapChanged", function() Map.Draw() end) end
	if map.OnCanvasScaleChanged then hooksecurefunc(map, "OnCanvasScaleChanged", function() Map.Draw() end) end
end

C_Timer.NewTicker(10, function()
	Hook()
	local now, dropped = GetTime(), false
	for name, place in pairs(places) do
		local m = ns.roster[name]
		-- Offline by a guild list read after the place was told: a list read before that is the older word
		if now - place.t > STALE or (ns.rosterReady and (not m or not m.online) and place.t < (ns.rosterAt or 0)) then
			places[name] = nil
			dropped = true
		end
	end
	Tell(false)
	if dropped or (WorldMapFrame and WorldMapFrame:IsShown()) then Map.Draw() end
end)
