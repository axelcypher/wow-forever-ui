local _, ns = ...
local Navi = ns.Navi
local Display = ns.Display

--[[
	Linie auf der Minikarte: die nächsten Punkte des aktuellen Fußwegs ab dem Spieler, bis etwa
	zum Rand der Minikarte, dazu eine kleine Nadel am Ende des Abschnitts, wenn es im Blick ist.

	Eigener Frame als Kind der Minikarte (die Linien und die Nadel gehören zu diesem Frame; auf der
	Minikarte selbst wird nichts erzeugt oder geändert). Die Maske der Minikarte beschneidet Kinder
	nicht, deshalb wird selbst beschnitten: rund, eckig oder gemischt nach GetMinimapShape() (eine
	globale Funktion, die Minikarten-Addons anbieten; ohne sie rund).

	Projektion: Weltkoordinaten (x Nord, y West) relativ zum Spieler, Osten = -West, Maßstab
	halbe Breite / Sichtradius (C_Minimap.GetViewRadius, sonst Tabelle nach Zoomstufe drinnen und
	draußen). Mit gedrehter Minikarte (CVar rotateMinimap) wird um die Blickrichtung gedreht.
	Gedrosselt (0,1 s) und nur neu gezeichnet, wenn sich Position, Richtung, Zoom oder Weg ändern.
]]

local MinimapLine = {}
ns.MinimapLine = MinimapLine

local UPDATE = 0.1
local THICKNESS = 3
local BORDER = 2
local PLAYER_GAP = 8       -- Pixel um den Spielerpfeil frei lassen
local MAX_POINTS = 40
local REACH = 2.5          -- so viele Sichtradien weit voraus zeichnen
local PIN_SIZE = 14
local PIN_ATLAS = "Waypoint-MapPin-Tracked"

-- Sichtdurchmesser in Yards je Zoomstufe 0..5 (Ersatz, falls C_Minimap.GetViewRadius fehlt)
local OUTDOOR = { 466 + 2 / 3, 400, 333 + 1 / 3, 266 + 2 / 3, 200, 133 + 1 / 3 }
local INDOOR = { 300, 240, 180, 120, 80, 50 }

-- Viertel: oben links, unten links, oben rechts, unten rechts; true = rund
local SHAPES = {
	ROUND = { true, true, true, true },
	SQUARE = { false, false, false, false },
	["CORNER-TOPLEFT"] = { true, false, false, false },
	["CORNER-TOPRIGHT"] = { false, false, true, false },
	["CORNER-BOTTOMLEFT"] = { false, true, false, false },
	["CORNER-BOTTOMRIGHT"] = { false, false, false, true },
	["SIDE-LEFT"] = { true, true, false, false },
	["SIDE-RIGHT"] = { false, false, true, true },
	["SIDE-TOP"] = { true, false, true, false },
	["SIDE-BOTTOM"] = { false, true, false, true },
	["TRICORNER-TOPLEFT"] = { true, true, true, false },
	["TRICORNER-TOPRIGHT"] = { true, false, true, true },
	["TRICORNER-BOTTOMLEFT"] = { true, true, false, true },
	["TRICORNER-BOTTOMRIGHT"] = { false, true, true, true },
}

local overlay, pin
local lines = {}
local used = 0
local signature

local sqrt, cos, sin, max, min = math.sqrt, math.cos, math.sin, math.max, math.min

local function AtlasExists(atlas)
	if not (C_Texture and C_Texture.GetAtlasInfo) then return false end
	local ok, info = pcall(C_Texture.GetAtlasInfo, atlas)
	return ok and info ~= nil
end

local function ViewRadius()
	if C_Minimap and C_Minimap.GetViewRadius then
		local ok, radius = pcall(C_Minimap.GetViewRadius)
		if ok and type(radius) == "number" and radius > 0 and Display.Accessible(radius) then return radius end
	end
	local zoom = (Minimap.GetZoom and Minimap:GetZoom()) or 0
	local indoors = IsIndoors and IsIndoors()
	local list = indoors and INDOOR or OUTDOOR
	return (list[zoom + 1] or list[1]) / 2
end

local function Shape()
	local shape = "ROUND"
	if type(GetMinimapShape) == "function" then
		local ok, result = pcall(GetMinimapShape)
		if ok and type(result) == "string" then shape = result end
	end
	return SHAPES[shape] or SHAPES.ROUND
end

local function Quadrant(x, y)
	local index = 1
	if x > 0 then index = index + 2 end
	if y < 0 then index = index + 1 end
	return index
end

-- Strecke auf den Kreis mit Radius r um (0, 0) beschneiden
local function ClipCircle(x1, y1, x2, y2, r)
	local dx, dy = x2 - x1, y2 - y1
	local a = dx * dx + dy * dy
	if a == 0 then
		if x1 * x1 + y1 * y1 <= r * r then return x1, y1, x2, y2 end
		return nil
	end
	local b = 2 * (x1 * dx + y1 * dy)
	local c = x1 * x1 + y1 * y1 - r * r
	local disc = b * b - 4 * a * c
	if disc <= 0 then return nil end
	local root = sqrt(disc)
	local t0 = max(0, (-b - root) / (2 * a))
	local t1 = min(1, (-b + root) / (2 * a))
	if t0 >= t1 then return nil end
	return x1 + t0 * dx, y1 + t0 * dy, x1 + t1 * dx, y1 + t1 * dy
end

-- Strecke auf die Form der Minikarte beschneiden; Teilstücke landen in out
local function ClipShape(x1, y1, x2, y2, r, quads, out)
	local dx, dy = x2 - x1, y2 - y1
	local cuts = { 0, 1 }
	if (x1 < 0) ~= (x2 < 0) and dx ~= 0 then cuts[#cuts + 1] = -x1 / dx end
	if (y1 < 0) ~= (y2 < 0) and dy ~= 0 then cuts[#cuts + 1] = -y1 / dy end
	table.sort(cuts)
	for k = 2, #cuts do
		local ta, tb = cuts[k - 1], cuts[k]
		if tb > ta then
			local ax, ay = x1 + ta * dx, y1 + ta * dy
			local bx, by = x1 + tb * dx, y1 + tb * dy
			local cx1, cy1, cx2, cy2 = Display.ClipRect(ax, ay, bx, by, -r, -r, r, r)
			if cx1 and quads[Quadrant((ax + bx) / 2, (ay + by) / 2)] then
				cx1, cy1, cx2, cy2 = ClipCircle(cx1, cy1, cx2, cy2, r)
			end
			if cx1 then out[#out + 1] = { cx1, cy1, cx2, cy2 } end
		end
	end
end

local function Inside(x, y, r, quads)
	if math.abs(x) > r or math.abs(y) > r then return false end
	if quads[Quadrant(x, y)] then return x * x + y * y <= r * r end
	return true
end

-- --- Linien ------------------------------------------------------------------------

local function Acquire()
	used = used + 1
	local entry = lines[used]
	if not entry then
		entry = {
			under = overlay:CreateLine(nil, "ARTWORK", nil, 0),
			top = overlay:CreateLine(nil, "ARTWORK", nil, 1),
		}
		entry.under:SetThickness(THICKNESS + BORDER)
		entry.top:SetThickness(THICKNESS)
		lines[used] = entry
	end
	return entry
end

local function ReleaseAll()
	for index = 1, used do
		lines[index].under:Hide()
		lines[index].top:Hide()
	end
	used = 0
end

local function Segment(x1, y1, x2, y2, color)
	local entry = Acquire()
	entry.under:SetColorTexture(0, 0, 0, 0.6)
	entry.under:SetStartPoint("CENTER", overlay, x1, y1)
	entry.under:SetEndPoint("CENTER", overlay, x2, y2)
	entry.under:Show()
	entry.top:SetColorTexture(color[1], color[2], color[3], 1)
	entry.top:SetStartPoint("CENTER", overlay, x1, y1)
	entry.top:SetEndPoint("CENTER", overlay, x2, y2)
	entry.top:Show()
end

local function Visible()
	local settings = Display:Settings()
	return Navi:IsEnabled() and settings.minimapLine and Display.plan ~= nil and Display:ShowsGuidance()
		and Display.point ~= nil
end

local function Draw()
	local point = Display:PlayerPoint()
	local leg, index = Display:CurrentLeg()
	if not (point and leg and leg.mode == "walk") then
		if signature ~= false then
			ReleaseAll()
			pin:Hide()
			signature = false
		end
		return
	end
	local radius = ViewRadius()
	local rotate = GetCVarBool and GetCVarBool("rotateMinimap")
	local facing = rotate and Display.Facing() or 0
	local start = Display.pointIndex or 2
	local key = ("%d:%d:%.1f:%.1f:%.3f:%.1f:%d"):format(Display.revision, start, point.x, point.y, facing or 0,
		radius, overlay:GetWidth() or 0)
	if key == signature then return end
	signature = key
	ReleaseAll()
	pin:Hide()

	local half = (overlay:GetWidth() or 0) / 2
	if half <= 0 or radius <= 0 then return end
	local scale = half / radius
	local quads = Shape()
	local cosF, sinF = cos(facing or 0), sin(facing or 0)
	local function Project(p)
		local east, north = -(p.y - point.y), p.x - point.x
		if rotate then
			east, north = east * cosF + north * sinF, -east * sinF + north * cosF
		end
		return east * scale, north * scale
	end

	local path = Display:LegPoints(index)
	local color = Display:LegColor(leg)
	local previousX, previousY = 0, 0
	local travelled, count = 0, 0
	local last = point
	local clipped = {}
	for j = start, #path do
		local p = path[j]
		if p.map ~= point.map then break end
		local x, y = Project(p)
		local ax, ay = previousX, previousY
		if count == 0 then
			-- Spielerpfeil frei lassen
			local length = sqrt(x * x + y * y)
			if length > PLAYER_GAP then
				ax, ay = x * PLAYER_GAP / length, y * PLAYER_GAP / length
			else
				ax, ay = x, y
			end
		end
		wipe(clipped)
		ClipShape(ax, ay, x, y, half, quads, clipped)
		for _, piece in ipairs(clipped) do
			Segment(piece[1], piece[2], piece[3], piece[4], color)
		end
		count = count + 1
		travelled = travelled + Display.Distance(last, p)
		last = p
		previousX, previousY = x, y
		if j == #path and Inside(x, y, half, quads) then
			pin:ClearAllPoints()
			pin:SetPoint("BOTTOM", overlay, "CENTER", x, y)
			pin:Show()
		end
		if p.jump or count >= MAX_POINTS or travelled > radius * REACH then break end
	end
end

local elapsedSince = 0
local function OnUpdate(_, elapsed)
	elapsedSince = elapsedSince + elapsed
	if elapsedSince < UPDATE then return end
	elapsedSince = 0
	Draw()
end

-- --- Teil der Anzeige --------------------------------------------------------------

function MinimapLine:Init()
	if overlay or not Minimap then return end
	overlay = CreateFrame("Frame", nil, Minimap)
	overlay:SetAllPoints(Minimap)
	overlay:SetFrameLevel(Minimap:GetFrameLevel() + 5)
	overlay:EnableMouse(false)
	overlay:Hide()
	pin = overlay:CreateTexture(nil, "OVERLAY")
	pin:SetSize(PIN_SIZE, PIN_SIZE)
	if AtlasExists(PIN_ATLAS) then
		pin:SetAtlas(PIN_ATLAS)
	else
		pin:SetColorTexture(1, 0.82, 0.1, 0.9)
		pin:SetSize(5, 5)
	end
	pin:Hide()
	overlay:SetScript("OnUpdate", OnUpdate)
end

function MinimapLine:Refresh(reason)
	if not overlay then return end
	if Visible() then
		if reason ~= "tick" then signature = nil end
		overlay:Show()
	else
		overlay:Hide()
		ReleaseAll()
		pin:Hide()
		signature = nil
	end
end

function MinimapLine:Disable()
	if not overlay then return end
	overlay:Hide()
	ReleaseAll()
	signature = nil
end

Display:RegisterPart(MinimapLine)
