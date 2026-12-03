local _, ns = ...
local Navi = ns.Navi
local Display = ns.Display
local FUI = _G.ForeverUI
local L = FUI.L

--[[
	Schrittliste des Navis (ForeverUINaviSteps): kompaktes Fenster im Tooltip-Stil des Clients.

	Kopfzeile: Ziel (gold), gesamte Ankunftszeit und ein Menüknopf (dasselbe Menü wie am Pfeil:
	neu planen, Ziel löschen, "Planen als", Anzeige-Schalter, Optionen).
	Darunter eine Zeile je Schritt: Farbbalken (Farbe der Kartenlinie), Symbol, kurzer Text
	("Reite nach Ratschet", "Schiff nach Beutebucht (Abfahrt in 1:20)", "Flug nach Gadgetzan"),
	Dauer mm:ss. Der aktuelle Schritt ist hervorgehoben (Restzeit), erledigte sind grau.

	Öffnet sich bei jeder neuen Route (Option "automatisch zeigen", sonst über das Menü des Pfeils)
	und schließt sich, wenn das Ziel gelöscht oder erreicht ist. Position und Skalierung über
	FUI.Positions ("Navi.steps"); globaler Name für Fader und Blöcke. Kein geschützter Frame.
]]

local Steps = {}
ns.Steps = Steps

local FRAME_NAME = "ForeverUINaviSteps"
local POSITION_KEY = "Navi.steps"
local DEFAULT_POSITION = { point = "RIGHT", x = -60, y = 160 }
local WIDTH = 250
local PADDING = 7
local HEADER_HEIGHT = 18
local ROW_HEIGHT = 16
local ICON_SIZE = 14
local TIME_WIDTH = 44
local BACKDROP_TEMPLATE = "TooltipBorderedFrameTemplate"
local MENU_ATLAS = "common-dropdown-a-button-settings-shadowless"
local MENU_ATLAS_HOVER = "common-dropdown-a-button-settings-hover-shadowless"
local MENU_ATLAS_PRESSED = "common-dropdown-a-button-settings-pressed-shadowless"

local function TemplateExists(name)
	return C_XMLUtil ~= nil and C_XMLUtil.GetTemplateInfo ~= nil and C_XMLUtil.GetTemplateInfo(name) ~= nil
end

local function AtlasExists(atlas)
	if not (C_Texture and C_Texture.GetAtlasInfo) then return false end
	local ok, info = pcall(C_Texture.GetAtlasInfo, atlas)
	return ok and info ~= nil
end

-- --- Frame -------------------------------------------------------------------------

local frame
if TemplateExists(BACKDROP_TEMPLATE) then
	frame = CreateFrame("Frame", FRAME_NAME, UIParent, BACKDROP_TEMPLATE)
else
	frame = CreateFrame("Frame", FRAME_NAME, UIParent)
	local background = frame:CreateTexture(nil, "BACKGROUND")
	background:SetAllPoints()
	background:SetColorTexture(0.03, 0.03, 0.03, 0.8)
end
frame:SetSize(WIDTH, 60)
frame:SetFrameStrata("MEDIUM")
frame:SetClampedToScreen(true)
frame:EnableMouse(true)
frame:Hide()
Steps.frame = frame

-- Menüknopf oben rechts (Zahnrad-Knopf des Clients, sonst kleiner Pfeil-Knopf).
-- SetupMenu erst in Steps:Init: der DropdownButton baut das Menü sofort, und das liest die Datenbank,
-- die es beim Laden der Datei noch nicht gibt.
local menuButton
local menuReady = false
local function MenuGenerator(_, root)
	Display:BuildMenu(root)
end
if AtlasExists(MENU_ATLAS) then
	local ok, button = pcall(CreateFrame, "DropdownButton", nil, frame)
	if ok and button and button.SetupMenu then
		menuButton = button
		menuButton:SetSize(18, 18)
		-- HookScript: die eingebauten Skripte des DropdownButton (Menü öffnen) bleiben
		local texture = menuButton:CreateTexture(nil, "ARTWORK")
		texture:SetAllPoints()
		texture:SetAtlas(MENU_ATLAS)
		menuButton:HookScript("OnEnter", function(self)
			texture:SetAtlas(MENU_ATLAS_HOVER)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(L["Navi"], 1, 0.82, 0)
			GameTooltip:AddLine(L["Menu"], 1, 1, 1)
			GameTooltip:Show()
		end)
		menuButton:HookScript("OnLeave", function()
			texture:SetAtlas(MENU_ATLAS)
			GameTooltip:Hide()
		end)
		menuButton:HookScript("OnMouseDown", function() texture:SetAtlas(MENU_ATLAS_PRESSED) end)
		menuButton:HookScript("OnMouseUp", function() texture:SetAtlas(MENU_ATLAS) end)
	end
end
if not menuButton and TemplateExists("WowStyle1ArrowDropdownTemplate") then
	local ok, button = pcall(CreateFrame, "DropdownButton", nil, frame, "WowStyle1ArrowDropdownTemplate")
	if ok and button and button.SetupMenu then
		menuButton = button
	end
end
if not menuButton then
	menuButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	menuButton:SetSize(20, 16)
	menuButton:SetText("...")
	menuButton:SetScript("OnClick", function(self) Display:OpenMenu(self) end)
end
menuButton:SetPoint("TOPRIGHT", -PADDING + 2, -PADDING + 3)

local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
title:SetPoint("TOPLEFT", PADDING + 1, -PADDING - 2)
title:SetJustifyH("LEFT")
title:SetWordWrap(false)

local total = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
total:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -(PADDING + 22), -PADDING - 2)
total:SetJustifyH("RIGHT")
title:SetPoint("RIGHT", total, "LEFT", -6, 0)

-- Lange Ziele (Questziel aus Suche oder Menü) werden abgeschnitten: ganzer Name im Tooltip
local titleHit = CreateFrame("Frame", nil, frame)
titleHit:SetAllPoints(title)
if titleHit.SetMouseMotionEnabled then titleHit:SetMouseMotionEnabled(true) end -- nur Hover, Klicks gehen durch
titleHit:SetScript("OnEnter", function(self)
	if not (title.IsTruncated and title:IsTruncated()) then return end
	GameTooltip:SetOwner(self, "ANCHOR_TOP")
	GameTooltip:SetText(title:GetText() or "", 1, 0.82, 0, 1, true)
	GameTooltip:Show()
end)
titleHit:SetScript("OnLeave", GameTooltip_Hide)

local divider = frame:CreateTexture(nil, "ARTWORK")
divider:SetPoint("TOPLEFT", PADDING, -PADDING - HEADER_HEIGHT - 2)
divider:SetPoint("TOPRIGHT", -PADDING, -PADDING - HEADER_HEIGHT - 2)
if AtlasExists("Options_HorizontalDivider") then
	divider:SetAtlas("Options_HorizontalDivider")
	divider:SetHeight(2)
else
	divider:SetColorTexture(1, 0.82, 0, 0.3)
	divider:SetHeight(1)
end

-- --- Zeilen ------------------------------------------------------------------------

local rows = {}

local function RowTooltip(row)
	local leg = row.leg
	if not leg then return end
	GameTooltip:SetOwner(row, "ANCHOR_LEFT")
	GameTooltip:SetText(Display:StepText(leg), 1, 0.82, 0, 1, true)
	local now = Display.Now()
	GameTooltip:AddLine(L["Duration: %s"]:format(Display:FormatDuration((leg.arrive or now) - (leg.depart or now))),
		1, 1, 1)
	if leg.wait and leg.wait > 0 then
		GameTooltip:AddLine(L["(wait %s%s)"]:format(leg.estimated and "~" or "", Display:FormatDuration(leg.wait)),
			0.8, 0.8, 0.8)
	elseif leg.estimated then
		GameTooltip:AddLine(L["(estimated)"], 0.8, 0.8, 0.8)
	end
	local note = Display:StepNote(leg, now)
	if note then GameTooltip:AddLine(note, 0.8, 0.8, 0.8) end
	GameTooltip:Show()
end

local function CreateRow(index)
	local row = CreateFrame("Frame", nil, frame)
	row:SetHeight(ROW_HEIGHT)
	row:SetPoint("TOPLEFT", PADDING, -PADDING - HEADER_HEIGHT - 6 - (index - 1) * ROW_HEIGHT)
	row:SetPoint("RIGHT", -PADDING, 0)
	row:EnableMouse(true)

	row.highlight = row:CreateTexture(nil, "BACKGROUND")
	row.highlight:SetAllPoints()
	row.highlight:SetColorTexture(1, 0.82, 0, 0.12)
	row.highlight:Hide()

	row.bar = row:CreateTexture(nil, "ARTWORK")
	row.bar:SetPoint("TOPLEFT", 0, -2)
	row.bar:SetPoint("BOTTOMLEFT", 0, 2)
	row.bar:SetWidth(3)

	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(ICON_SIZE, ICON_SIZE)
	row.icon:SetPoint("LEFT", 6, 0)
	row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

	row.time = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.time:SetPoint("RIGHT", -2, 0)
	row.time:SetWidth(TIME_WIDTH)
	row.time:SetJustifyH("RIGHT")

	row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.text:SetPoint("LEFT", row.icon, "RIGHT", 5, 0)
	row.text:SetPoint("RIGHT", row.time, "LEFT", -4, 0)
	row.text:SetJustifyH("LEFT")
	row.text:SetWordWrap(false)

	row:SetScript("OnEnter", RowTooltip)
	row:SetScript("OnLeave", GameTooltip_Hide)
	return row
end

local function Row(index)
	rows[index] = rows[index] or CreateRow(index)
	return rows[index]
end

-- state: "done", "current", "next"
local function SetRow(row, leg, state, label, timeText, color, iconTexture)
	row.leg = leg
	row.bar:SetColorTexture(color[1], color[2], color[3], state == "done" and 0.35 or 1)
	row.icon:SetTexture(iconTexture)
	row.icon:SetShown(iconTexture ~= nil)
	row.icon:SetDesaturated(state == "done")
	row.icon:SetAlpha(state == "done" and 0.5 or 1)
	row.text:SetText(label)
	row.time:SetText(timeText or "")
	row.highlight:SetShown(state == "current")
	if state == "done" then
		row.text:SetTextColor(0.5, 0.5, 0.5)
		row.time:SetTextColor(0.5, 0.5, 0.5)
	elseif state == "current" then
		row.text:SetTextColor(1, 1, 1)
		row.time:SetTextColor(1, 0.82, 0)
	else
		row.text:SetTextColor(0.85, 0.85, 0.85)
		row.time:SetTextColor(0.75, 0.75, 0.75)
	end
	row:Show()
end

local function Layout(count)
	for index = count + 1, #rows do
		rows[index]:Hide()
		rows[index].leg = nil
	end
	frame:SetHeight(PADDING * 2 + HEADER_HEIGHT + 6 + math.max(1, count) * ROW_HEIGHT + 2)
end

local function Fill()
	local plan = Display.plan
	local destination = Navi:GetDestination()
	local now = Display.Now()
	title:SetText(destination and destination.label or L["Navi"])
	if not plan then
		total:SetText("")
		local row = Row(1)
		local message = Display:IsPlanning() and L["Planning route…"] or Display.reason or L["No route found."]
		SetRow(row, nil, "next", message, nil, { 0.5, 0.5, 0.5 }, nil)
		Layout(1)
		return
	end
	total:SetText(Display:ArrivalText(now))
	local current = Display.legIndex
	for index, leg in ipairs(plan.legs) do
		local state = index < current and "done" or (index == current and "current" or "next")
		local label = Display:StepText(leg)
		local stepNote = Display:StepNote(leg, now)
		if stepNote and state ~= "done" then
			label = L["%s (%s)"]:format(label, stepNote)
		end
		local duration
		if state == "current" then
			duration = math.max(0, (leg.arrive or now) - math.max(now, leg.depart or now))
		else
			duration = (leg.arrive or 0) - (leg.depart or 0)
		end
		SetRow(Row(index), leg, state, label, Display:FormatDuration(duration), Display:LegColor(leg),
			Display:LegIcon(leg))
	end
	Layout(#plan.legs)
end

local function FillPreview()
	title:SetText(L["Navi"])
	total:SetText("4:20")
	SetRow(Row(1), nil, "current", L["The steps of your route appear here."], "1:05", Display.COLORS.walk,
		"Interface\\Icons\\Ability_Tracking")
	SetRow(Row(2), nil, "next", L["Fly to %s"]:format("…"), "3:15", Display.COLORS.flight,
		"Interface\\Minimap\\Tracking\\FlightMaster")
	Layout(2)
end

-- --- Sichtbarkeit ------------------------------------------------------------------

Steps.open = false

function Steps:IsOpen()
	return self.open
end

function Steps:SetOpen(open)
	self.open = open and true or false
	self:Refresh()
end

-- Zeigt die Liste neue Routen von selbst? (dann braucht der Kartenklick keine Chatausgabe)
function Navi:ShowsStepList()
	local settings = Display:Settings()
	return self:IsEnabled() and settings.steps and settings.autoShowSteps and true or false
end

function Steps:ShouldShow()
	local settings = Display:Settings()
	if not (Navi:IsEnabled() and settings.steps) then return false end
	if Display.editing then return true end
	return self.open and (Display.plan ~= nil or Navi:GetDestination() ~= nil)
end

function Steps:Refresh(reason)
	if reason == "route" then
		if Display.plan then
			if Display:Settings().autoShowSteps then self.open = true end
		elseif not Navi:GetDestination() then
			self.open = false
		end
	end
	if not self:ShouldShow() then
		frame:Hide()
		return
	end
	if Display.editing and not Display.plan then
		FillPreview()
	else
		Fill()
	end
	frame:Show()
end

-- --- Lebenszyklus ------------------------------------------------------------------

local scaleSetting = {
	get = function() return Display:Settings().stepsScale or 1 end,
	set = function(value)
		Display:Settings().stepsScale = value
		frame:SetScale(value)
		FUI.Positions:Apply(POSITION_KEY)
	end,
	min = 0.5, max = 2, step = 0.05, default = 1,
}

function Steps:Init()
	if menuButton.SetupMenu and not menuReady then
		menuReady = true
		menuButton:SetupMenu(MenuGenerator)
	end
	frame:SetScale(Display:Settings().stepsScale or 1)
	FUI.Positions:Register(POSITION_KEY, frame,
		function() return Display:Settings().stepsPosition end,
		DEFAULT_POSITION,
		{ label = "Forever UI: " .. L["Navi steps"], scale = scaleSetting })
end

function Steps:ApplyLayout()
	frame:SetScale(Display:Settings().stepsScale or 1)
	FUI.Positions:Apply(POSITION_KEY)
end

function Steps:Disable()
	frame:Hide()
end

Steps.POSITION_KEY = POSITION_KEY
Display:RegisterPart(Steps)
