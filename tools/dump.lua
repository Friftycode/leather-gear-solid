-- Writes what a page of the window holds, as the mock remembers it: every shown frame, texture and text
-- with where it sits and what it was told. tools/preview.py draws the pictures from it.
local function esc(s)
	return (tostring(s):gsub('[%c"\\]', function(c)
		if c == '"' then return '\\"' elseif c == "\\" then return "\\\\" elseif c == "\n" then return "\\n" end
		return ("\\u%04x"):format(c:byte())
	end))
end
local function json(v, depth)
	depth = depth or 0
	local t = type(v)
	if t == "number" then return (v ~= v or v == math.huge or v == -math.huge) and "0" or tostring(v) end
	if t == "boolean" then return tostring(v) end
	if t == "string" then return '"' .. esc(v) .. '"' end
	if t == "table" and depth < 3 then
		local out = {}
		for i = 1, math.min(#v, 12) do out[i] = json(v[i], depth + 1) end
		return "[" .. table.concat(out, ",") .. "]"
	end
	return "null"
end

local index
function Dump(c, path, W, H)
	local frame = c.env.LeatherGearSolidFrame
	frame.rect = { l = 0, t = 0, r = W, b = H }
	index = {}
	for i, o in ipairs(OBJECTS) do index[o] = i end
	local function Shown(o)
		local n = 0
		while o do
			if o == frame then return true end
			if not rawget(o, "shown") then return false end
			o = rawget(o, "parent")
			n = n + 1
			if n > 60 then return false end
		end
		return false
	end
	-- The mock knows no size the game gives by itself: a dropdown's height, and how wide a text without a
	-- set width is
	local auto = {}
	for _, o in ipairs(OBJECTS) do
		if rawget(o, "p_template") == "WowStyle1DropdownTemplate" and not rawget(o, "h") then rawset(o, "h", 24) end
		if rawget(o, "isText") and not rawget(o, "w") and not rawget(o, "all") and #(rawget(o, "points") or {}) < 2 then
			rawset(o, "w", o:GetStringWidth())
			auto[o] = true
		end
	end
	local out = {}
	for i, o in ipairs(OBJECTS) do
		if Shown(o) then
			local rect = Rect(o)
			local parts = { '"id":' .. i }
			local parent = rawget(o, "parent")
			if parent and index[parent] then parts[#parts + 1] = '"parent":' .. index[parent] end
			parts[#parts + 1] = '"type":"' .. (rawget(o, "isText") and "text" or rawget(o, "isTex") and "tex" or "frame") .. '"'
			if rect then parts[#parts + 1] = ('"rect":[%.1f,%.1f,%.1f,%.1f]'):format(rect.l, rect.t, rect.r, rect.b) end
			local points = rawget(o, "points")
			if points and points[1] then parts[#parts + 1] = '"point":"' .. points[1][1] .. '"' end
			if points then parts[#parts + 1] = '"npoints":' .. #points end
			if auto[o] then parts[#parts + 1] = '"auto":true' end
			for k, v in pairs(o) do
				if type(k) == "string" and (k:find("^c_") or k:find("^p_") or k == "text" or k == "kind" or k == "w" or k == "h" or k == "disabled") then
					-- A button keeps its label on the text it was given
					if k == "text" and type(v) == "table" then v = rawget(v, "text") end
					if type(v) ~= "function" and not (k == "text" and type(v) ~= "string") then parts[#parts + 1] = '"' .. k .. '":' .. json(v) end
				end
			end
			out[#out + 1] = "{" .. table.concat(parts, ",") .. "}"
		end
	end
	frame.rect = nil
	for o in pairs(auto) do rawset(o, "w", nil) end
	local f = assert(io.open(path, "w"))
	f:write("[\n" .. table.concat(out, ",\n") .. "\n]\n")
	f:close()
	return #out
end
