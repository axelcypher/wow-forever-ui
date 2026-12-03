local _, ns = ...
local Navi = ns.Navi
local Display = ns.Display
local FUI = _G.ForeverUI

--[[
	Route auf der Weltkarte: eine Linie je Abschnitt (Farbe je Art: Fußweg, Flug, Schiff/Zeppelin/
	Tram/Aufzug, Portal/Teleport, Ruhestein) mit dunklem Rand, erledigte Abschnitte blass, dazu eine
	Zielnadel.

	Taint: Kein MapCanvasDataProvider und kein Pin. Auf Forever führt die Gamepad-Oberfläche den
	Lua-Code der Karte aus sicherem Code aus und läuft dabei durch map.dataProviders und
	map.pinPools; ein Addon-Provider oder -Pin dort hat laut SPF (UI/Canvas.lua, #158) geschützte
	Aufrufe der Gamepad-Leiste blockiert. Deshalb wie bei SPF: zwei eigene Frames ohne Maus, ohne
	Elternteil erzeugt und dann auf die Leinwand gesetzt (die Karte beschneidet und zeigt/verbirgt
	sie), und von der Karte wird nur gelesen (GetMapID, GetCanvas, GetCanvasScale,
	GetPinFrameLevelsManager():GetValidFrameLevel). Ein OnUpdate auf dem eigenen Frame läuft nur,
	solange die Karte offen ist, und zeichnet neu, wenn sich Karte, Größe, Zoom oder Route ändern.

	Umrechnung Welt -> Karte: Display:MapTransform (C_Map.GetWorldPosFromMapPos an den Ecken der
	Karte, lineare Abbildung; sonst Punkt für Punkt mit C_Map.GetMapPosFromWorldPos). Strecken
	werden auf die Karte (0..1) beschnitten. Linienstärke in Bildschirmpixeln, also geteilt durch
	den Zoom der Leinwand.
]]

local MapLines = {}
ns.MapLines = MapLines

local THICKNESS = 3       -- Pixel
local BORDER = 2          -- Pixel dunkler Rand
local DONE_ALPHA = 0.35   -- erledigte Abschnitte
local LATER_ALPHA = 0.8   -- spätere Abschnitte
local PIN_SIZE = 26       -- Pixel
local PIN_ATLAS = "Waypoint-MapPin-Tracked"

local map, canvas, host, pinHost, pin
local lines = {}  -- { top, under } je Strecke
local used = 0
local state = {}  -- zuletzt gezeichnet: mapID, width, height, scale, revision, leg, settings

local function AtlasExists(atlas)
	if not (C_Texture and C_Texture.GetAtlasInfo) then return false end
	local ok, info = pcall(C_Texture.GetAtlasInfo, atlas)
	return ok and info ~= nil
end

-- Eigener Frame ohne Elternteil, danach unter parent (Gamepad-Oberfläche folgt sonst dem Erzeugen)
local function FrameUnder(parent)
	local frame = CreateFrame("Frame")
	frame:SetParent(parent)
	frame:EnableMouse(false)
	return frame
end

local function Level(levelType, fallback)
	local manager = map.GetPinFrameLevelsManager and map:GetPinFrameLevelsManager()
	local ok, level = false, nil
	if manager and manager.GetValidFrameLevel then
		ok, level = pcall(manager.GetValidFrameLevel, manager, levelType)
	end
	if ok and type(level) == "number" then return level end
	return canvas:GetFrameLevel() + fallback
end

local function CanvasScale()
	local scale = map:GetCanvasScale()
	if not scale or scale <= 0 then scale = 1 end
	return scale
end

-- --- Linien ------------------------------------------------------------------------

local function Acquire()
	used = used + 1
	local entry = lines[used]
	if not entry then
		entry = {
			under = host:CreateLine(nil, "ARTWORK", nil, 0),
			top = host:CreateLine(nil, "ARTWORK", nil, 1),
		}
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

local function ApplyThickness(scale)
	for index = 1, used do
		local entry = lines[index]
		entry.top:SetThickness(entry.px / scale)
		entry.under:SetThickness((entry.px + BORDER) / scale)
	end
	if pin then pin:SetSize(PIN_SIZE / scale, PIN_SIZE / scale) end
end

local function Segment(x1, y1, x2, y2, color, alpha, px, width, height)
	local entry = Acquire()
	entry.px = px
	local ax, ay, bx, by = x1 * width, -y1 * height, x2 * width, -y2 * height
	entry.under:SetColorTexture(0, 0, 0, 0.6 * alpha)
	entry.under:SetStartPoint("TOPLEFT", host, ax, ay)
	entry.under:SetEndPoint("TOPLEFT", host, bx, by)
	entry.under:Show()
	entry.top:SetColorTexture(color[1], color[2], color[3], alpha)
	entry.top:SetStartPoint("TOPLEFT", host, ax, ay)
	entry.top:SetEndPoint("TOPLEFT", host, bx, by)
	entry.top:Show()
end

local function Visible()
	local settings = Display:Settings()
	return Navi:IsEnabled() and settings.mapLines and Display.plan ~= nil and Display:ShowsGuidance()
end

local function Draw()
	ReleaseAll()
	pin:Hide()
	if not Visible() then return end
	local transform = Display:MapTransform(map:GetMapID())
	if not transform then return end
	local width, height = canvas:GetWidth(), canvas:GetHeight()
	if not (width and height and width > 0 and height > 0) then return end
	local plan, current = Display.plan, Display.legIndex
	for index, leg in ipairs(plan.legs) do
		local alpha = index < current and DONE_ALPHA or (index == current and 1 or LATER_ALPHA)
		local color = Display:LegColor(leg)
		local path = Display:LegPoints(index)
		local previousU, previousV
		for i = 1, #path do
			local point = path[i]
			local u, v = Display.Project(transform, point)
			if u and previousU and not path[i - 1].jump then
				local cx1, cy1, cx2, cy2 = Display.ClipRect(previousU, previousV, u, v, 0, 0, 1, 1)
				if cx1 then
					Segment(cx1, cy1, cx2, cy2, color, alpha, THICKNESS, width, height)
				end
			end
			previousU, previousV = u, v
		end
	end
	-- Zielnadel
	local destination = Navi:GetDestination()
	if destination then
		local u, v = Display.Project(transform, destination)
		if u and u >= 0 and u <= 1 and v >= 0 and v <= 1 then
			pin:ClearAllPoints()
			pin:SetPoint("BOTTOM", pinHost, "TOPLEFT", u * width, -v * height)
			pin:Show()
		end
	end
	ApplyThickness(CanvasScale())
end

-- Prüfen, ob sich etwas geändert hat (nur bei offener Karte)
local function Watch()
	local settings = Display:Settings()
	local mapID = map:GetMapID()
	local width, height = canvas:GetWidth(), canvas:GetHeight()
	local scale = CanvasScale()
	local visible = Visible()
	if mapID ~= state.mapID or width ~= state.width or height ~= state.height
		or Display.revision ~= state.revision or visible ~= state.visible
		or settings.mapLines ~= state.setting then
		state.mapID, state.width, state.height, state.scale = mapID, width, height, scale
		state.revision, state.visible, state.setting = Display.revision, visible, settings.mapLines
		host:SetFrameLevel(Level("PIN_FRAME_LEVEL_QUEST_BLOB", 100))
		pinHost:SetFrameLevel(Level("PIN_FRAME_LEVEL_WAYPOINT_LOCATION", 2000))
		Draw()
	elseif scale ~= state.scale then
		state.scale = scale
		ApplyThickness(scale)
	end
end

local function Attach()
	if host or not (WorldMapFrame and WorldMapFrame.GetCanvas) then return end
	map = WorldMapFrame
	canvas = map:GetCanvas()
	if not canvas then return end
	host = FrameUnder(canvas)
	host:SetAllPoints(canvas)
	pinHost = FrameUnder(canvas)
	pinHost:SetAllPoints(canvas)
	pin = pinHost:CreateTexture(nil, "OVERLAY")
	if AtlasExists(PIN_ATLAS) then
		pin:SetAtlas(PIN_ATLAS)
	else
		pin:SetColorTexture(1, 0.82, 0.1, 0.9)
	end
	pin:Hide()
	host:SetScript("OnUpdate", Watch)
end

-- --- Teil der Anzeige --------------------------------------------------------------

function MapLines:Init()
	if WorldMapFrame then
		Attach()
	elseif EventUtil and EventUtil.ContinueOnAddOnLoaded then
		EventUtil.ContinueOnAddOnLoaded("Blizzard_WorldMap", Attach)
	end
end

function MapLines:Refresh(reason)
	-- Die Karte zeichnet beim nächsten Frame selbst neu (Watch vergleicht revision und Einstellung);
	-- nur Abschnittswechsel und Einstellungen erzwingen es hier.
	if host and (reason == "settings" or reason == "leg" or reason == "route") then
		state.revision = nil
	end
end

function MapLines:Disable()
	if host then
		ReleaseAll()
		pin:Hide()
		state.revision = nil
	end
end

Display:RegisterPart(MapLines)
