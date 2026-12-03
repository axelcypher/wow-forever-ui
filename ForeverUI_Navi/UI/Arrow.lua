local _, ns = ...
local Navi = ns.Navi
local Display = ns.Display
local FUI = _G.ForeverUI
local L = FUI.L

--[[
	Pfeil des Navis (ForeverUINaviArrow): zeigt zum nächsten Wegpunkt, darunter Restweg in Yards,
	der aktuelle Schritt und die Ankunftszeit in kleiner Schrift.

	- Fußweg: Pfeil zum nächsten Punkt (Display:Target: Navi:GetNextWaypoint() oder eigener Punkt),
	  Restweg entlang des Wegs.
	- Flug oder Fahrt unterwegs: kein Pfeil, Symbol des Schritts und "Flug nach X – mm:ss".
	- Warten am Anleger, Teleport, Portal: Symbol und Hinweis (Abfahrt in, jetzt wirken ...).
	- Ohne Position (Instanzen) oder ohne lesbare Blickrichtung: kein Pfeil bzw. ausgeblendet.

	Sichtbarkeit und Texte folgen Display:Refresh (alle 0,25 s), die Drehung einem eigenen,
	gedrosselten OnUpdate (0,05 s). Position und Skalierung über FUI.Positions ("Navi.arrow",
	Edit Mode und Regler); der globale Name macht ihn für Fader und Blöcke wählbar. Nur der Bereich
	des Pfeils nimmt die Maus (Rechtsklick: Menü), der Rest lässt Klicks in die Welt durch.
]]

local Arrow = {}
ns.Arrow = Arrow

local FRAME_NAME = "ForeverUINaviArrow"
local POSITION_KEY = "Navi.arrow"
local DEFAULT_POSITION = { point = "TOP", x = 0, y = -150 }
local WIDTH, HEIGHT = 200, 96
local ARROW_HEIGHT = 40
local ICON_SIZE = 30
local UPDATE = 0.05
local ARROW_ATLAS = "Navigation-Tracked-Arrow"
local ARROW_FALLBACK = "Interface\\Minimap\\MinimapArrow"

local function AtlasInfo(atlas)
	if not (C_Texture and C_Texture.GetAtlasInfo) then return nil end
	local ok, info = pcall(C_Texture.GetAtlasInfo, atlas)
	return ok and info or nil
end

-- --- Frame -------------------------------------------------------------------------

local frame = CreateFrame("Frame", FRAME_NAME, UIParent)
frame:SetSize(WIDTH, HEIGHT)
frame:SetFrameStrata("MEDIUM")
frame:SetClampedToScreen(true)
frame:EnableMouse(false)
frame:Hide()
Arrow.frame = frame

local arrow = frame:CreateTexture(nil, "ARTWORK")
arrow:SetPoint("TOP", 0, -2)
local atlasInfo = AtlasInfo(ARROW_ATLAS)
if atlasInfo then
	arrow:SetAtlas(ARROW_ATLAS)
	local ratio = (atlasInfo.width and atlasInfo.height and atlasInfo.height > 0)
		and atlasInfo.width / atlasInfo.height or 1
	arrow:SetSize(ARROW_HEIGHT * ratio, ARROW_HEIGHT)
else
	arrow:SetTexture(ARROW_FALLBACK)
	arrow:SetSize(ARROW_HEIGHT, ARROW_HEIGHT)
end

-- Symbol des Schritts statt des Pfeils (Flug, Fahrt, Teleport)
local icon = frame:CreateTexture(nil, "ARTWORK")
icon:SetSize(ICON_SIZE, ICON_SIZE)
icon:SetPoint("CENTER", arrow, "CENTER")
icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
icon:Hide()
local iconBorder = frame:CreateTexture(nil, "OVERLAY")
iconBorder:SetPoint("TOPLEFT", icon, -1, 1)
iconBorder:SetPoint("BOTTOMRIGHT", icon, 1, -1)
iconBorder:SetColorTexture(0, 0, 0, 0.6)
iconBorder:SetDrawLayer("ARTWORK", -1)
iconBorder:Hide()

local distance = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
distance:SetPoint("TOP", arrow, "BOTTOM", 0, -2)

local text = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
text:SetPoint("TOP", distance, "BOTTOM", 0, -2)
text:SetWidth(WIDTH)
text:SetJustifyH("CENTER")
text:SetWordWrap(true)
if text.SetMaxLines then text:SetMaxLines(2) end

local note = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
note:SetPoint("TOP", text, "BOTTOM", 0, -1)
note:SetWidth(WIDTH)
note:SetJustifyH("CENTER")
note:SetWordWrap(false)

-- Mausbereich nur um den Pfeil: Tooltip und Rechtsklick-Menü
local hit = CreateFrame("Button", nil, frame)
hit:SetPoint("TOP", frame, "TOP", 0, 0)
hit:SetSize(84, ARROW_HEIGHT + 22)
hit:RegisterForClicks("RightButtonUp")
hit:SetScript("OnClick", function(self, button)
	if button == "RightButton" then Display:OpenMenu(self) end
end)
hit:SetScript("OnEnter", function(self)
	local destination = Navi:GetDestination()
	GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
	GameTooltip:SetText(destination and destination.label or L["Navi"], 1, 0.82, 0)
	local status = Display:Status()
	if status then
		GameTooltip:AddLine(status.text, 1, 1, 1, true)
		GameTooltip:AddLine(L["Arrival in %s"]:format(Display:ArrivalText()), 0.8, 0.8, 0.8)
	end
	GameTooltip:AddLine(L["Right-click: menu"], 0.5, 0.5, 0.5)
	GameTooltip:Show()
end)
hit:SetScript("OnLeave", GameTooltip_Hide)

-- --- Zeichnen ----------------------------------------------------------------------

local function ShowArrow(shown)
	arrow:SetShown(shown)
	icon:SetShown(not shown and icon:GetTexture() ~= nil)
	iconBorder:SetShown(icon:IsShown())
end

local function SetIcon(texture)
	icon:SetTexture(texture)
end

-- Drehung und Entfernung (häufig)
local function Rotate()
	local status = Arrow.status
	if not status then return end
	local point = Display:PlayerPoint()
	local target = point and Display:Target(point)
	local facing = Display.Facing()
	if not (point and target and facing) or point.map ~= target.map then
		ShowArrow(false)
		distance:SetText("")
		return
	end
	ShowArrow(true)
	local bearing = math.atan2(target.y - point.y, target.x - point.x)
	arrow:SetRotation(bearing - facing)
	if status.leg.mode == "walk" then
		local yards = Display:RemainingYards(point) or Display.Distance(point, target)
		if yards and yards ~= math.huge then
			distance:SetText(L["%d yd"]:format(math.floor(yards + 0.5)))
		end
	else
		local yards = Display.Distance(point, target)
		distance:SetText(yards ~= math.huge and L["%d yd"]:format(math.floor(yards + 0.5)) or "")
	end
end

local elapsedSince = 0
frame:SetScript("OnUpdate", function(_, elapsed)
	elapsedSince = elapsedSince + elapsed
	if elapsedSince < UPDATE then return end
	elapsedSince = 0
	if not Display.editing then Rotate() end
end)

-- Texte aus dem Stand der Anzeige (bei jeder Prüfung)
local function UpdateTexts(status)
	SetIcon(Display:LegIcon(status.leg))
	local eta = L["Arrival in %s"]:format(Display:ArrivalText())
	if status.airborne and status.remaining then
		-- Flug oder Fahrt unterwegs: kein Pfeil
		distance:SetText("")
		text:SetText(L["%s – %s"]:format(status.text, Display:FormatDuration(status.remaining)))
		note:SetText(eta)
		Arrow.status = nil
		ShowArrow(false)
		return
	end
	text:SetText(status.text)
	if status.note then
		note:SetText(status.note)
	else
		note:SetText(eta)
	end
	if status.leg.mode == "walk" or (status.leg.mode ~= "teleport" and not status.waiting) then
		Arrow.status = status
		Rotate()
	else
		Arrow.status = nil
		distance:SetText("")
		ShowArrow(false)
	end
end

local function ShowPreview()
	Arrow.status = nil
	SetIcon(nil)
	ShowArrow(true)
	arrow:SetRotation(0)
	distance:SetText(L["%d yd"]:format(123))
	text:SetText(L["Navi arrow"])
	note:SetText(L["Arrival in %s"]:format("4:20"))
	frame:Show()
end

function Arrow:ShouldShow()
	local settings = Display:Settings()
	if not (Navi:IsEnabled() and settings.arrow) then return false end
	if Display.editing then return true end
	return Display.plan ~= nil and Display:ShowsGuidance() and Display.point ~= nil
end

function Arrow:Refresh()
	if not self:ShouldShow() then
		self.status = nil
		frame:Hide()
		return
	end
	if Display.editing then
		ShowPreview()
		return
	end
	local status = Display:Status()
	if not status then
		frame:Hide()
		return
	end
	frame:Show()
	UpdateTexts(status)
end

-- --- Lebenszyklus ------------------------------------------------------------------

local scaleSetting = {
	get = function() return Display:Settings().arrowScale or 1 end,
	set = function(value)
		Display:Settings().arrowScale = value
		frame:SetScale(value)
		FUI.Positions:Apply(POSITION_KEY)
	end,
	min = 0.5, max = 2, step = 0.05, default = 1,
}

function Arrow:Init()
	frame:SetScale(Display:Settings().arrowScale or 1)
	FUI.Positions:Register(POSITION_KEY, frame,
		function() return Display:Settings().arrowPosition end,
		DEFAULT_POSITION,
		{ label = "Forever UI: " .. L["Navi arrow"], scale = scaleSetting })
end

function Arrow:ApplyLayout()
	frame:SetScale(Display:Settings().arrowScale or 1)
	FUI.Positions:Apply(POSITION_KEY)
end

function Arrow:Disable()
	self.status = nil
	frame:Hide()
end

Arrow.POSITION_KEY = POSITION_KEY
Display:RegisterPart(Arrow)
