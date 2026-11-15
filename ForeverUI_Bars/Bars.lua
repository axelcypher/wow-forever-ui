local _, ns = ...
local FUI = _G.ForeverUI
local L = FUI.L

--[[
	Modul "Bars": ersetzt Blizzards Erfahrungs-/Zusatzleiste (StatusTrackingBarManager)
	und die Zauberleiste des Spielers (PlayerCastingBarFrame) durch eigene 1:1-Kopien.

	Die Kopien verwenden dieselben Atlas-Grafiken, Größen und Regeln wie Blizzards
	Forever-Client (Gethe/wow-ui-source, Branch "forever"), sind aber eigene Frames:
	frei verschiebbar (Regler in den Optionen oder Edit Mode, siehe Core/Positions.lua im Kern),
	skalierbar und über den Fader ausblendbar.

	Blizzards Originale werden so früh wie möglich stillgelegt (beim Laden dieses
	Addons, vor PLAYER_ENTERING_WORLD), damit Blizzard sie gar nicht erst einblendet.
	Einmal stillgelegt lassen sie sich nur per /reload zurückholen.
]]

local Bars = FUI:NewSuiteModule("Bars", "AceEvent-3.0")
Bars.title = L["Bars"]
Bars.description = L["Replaces the experience, status tracking and cast bars with 1:1 copies that can be moved freely."]
ns.Bars = Bars

local defaults = {
	profile = {
		status = {
			enabled = true,
			width = 1192, -- Breite der Forever-Container (StatusTrackingManagerOverrides)
			scale = 1,
			main = { point = "BOTTOM", x = 0, y = 19 },
			secondary = { point = "BOTTOM", x = 0, y = 2 },
		},
		cast = {
			enabled = true,
			scale = 1,
			showCastTime = true,
			position = { point = "BOTTOM", x = 0, y = 190 },
		},
	},
}

ns.defaults = defaults

-- Teile des Moduls (StatusBars.lua, CastBar.lua) melden sich hier an:
-- { key = "status", Enable = fn, Disable = fn, Refresh = fn, SetPreview = fn(shown) }
ns.parts = {}

-- Schlüssel der Elemente bei FUI.Positions
ns.POSITION_KEYS = {
	main = "Bars.statusMain",
	secondary = "Bars.statusSecondary",
	cast = "Bars.cast",
}

-- --- Originale stilllegen --------------------------------------------------------

local hiddenParent = CreateFrame("Frame")
hiddenParent:Hide()

local blizzardHidden = {}

-- Erfahrungs- und Zusatzleiste: Der Manager bekommt keine Ereignisse mehr und blendet
-- seine Container daher nicht mehr ein. Blizzard zeigt sie aber schon an, bevor dieses
-- Addon lädt (Ereignisse beim Einloggen). Deshalb werden bereits sichtbare Container
-- einmalig versteckt, nur außerhalb des Kampfes und nicht im Edit Mode. Kein Hook auf
-- OnShow: Der liefe mitten in Blizzards Layout-Code für die Aktionsleisten.
local function HideShownStatusContainers()
	if InCombatLockdown() then return end
	if EditModeManagerFrame and EditModeManagerFrame.IsEditModeActive and EditModeManagerFrame:IsEditModeActive() then
		return
	end
	for _, container in ipairs({ _G.MainStatusTrackingBarContainer, _G.SecondaryStatusTrackingBarContainer }) do
		if container and container:IsShown() then
			container:Hide()
		end
	end
end

local function HideBlizzardStatusBars()
	if blizzardHidden.status or not StatusTrackingBarManager then return end
	blizzardHidden.status = true
	StatusTrackingBarManager:UnregisterAllEvents()
	HideShownStatusContainers()
end

-- Nachkontrolle nach dem Betreten der Welt und nach dem Edit Mode
local checkFrame = CreateFrame("Frame")
checkFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
checkFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
checkFrame:SetScript("OnEvent", function()
	if not blizzardHidden.status then return end
	C_Timer.After(0, HideShownStatusContainers)
	C_Timer.After(2, HideShownStatusContainers)
end)
if EventRegistry and EventRegistry.RegisterCallback then
	EventRegistry:RegisterCallback("EditMode.Exit", function()
		if blizzardHidden.status then C_Timer.After(0, HideShownStatusContainers) end
	end, checkFrame)
end

-- Zauberleiste: keine Ereignisse mehr und an einen versteckten Elternframe hängen.
-- Achtung: Die Edit-Mode-Option "An Spielerrahmen anheften" hängt sie wieder um.
local function HideBlizzardCastBar()
	if blizzardHidden.cast or not PlayerCastingBarFrame then return end
	blizzardHidden.cast = true
	PlayerCastingBarFrame:UnregisterAllEvents()
	PlayerCastingBarFrame:SetParent(hiddenParent)
end

local function PartEnabled(part)
	return Bars.db.profile[part.key].enabled
end

-- --- Edit Mode -----------------------------------------------------------------

-- Im Edit Mode zeigen die Teile Platzhalter, damit man auch leere Leisten greifen kann
function Bars:IsPreviewing()
	return FUI.Positions:IsEditing()
end

function Bars:OnEditMode()
	local shown = self:IsPreviewing()
	for _, part in ipairs(ns.parts) do
		if part.SetPreview and PartEnabled(part) then part.SetPreview(shown) end
	end
end

-- --- Lebenszyklus ----------------------------------------------------------------

function Bars:OnInitialize()
	self.db = FUI.db:RegisterNamespace("Bars", defaults)

	-- So früh wie möglich, damit Blizzard die Originale gar nicht erst einblendet
	if FUI:IsModuleEnabledInProfile("Bars") then
		if self.db.profile.status.enabled then HideBlizzardStatusBars() end
		if self.db.profile.cast.enabled then HideBlizzardCastBar() end
	end

	FUI.db.RegisterCallback(self, "OnProfileChanged", "RefreshAll")
	FUI.db.RegisterCallback(self, "OnProfileCopied", "RefreshAll")
	FUI.db.RegisterCallback(self, "OnProfileReset", "RefreshAll")
end

function Bars:OnEnable()
	self:RegisterMessage(FUI.MSG_EDIT_MODE, "OnEditMode")
	self:RefreshAll()
end

function Bars:OnDisable()
	for _, part in ipairs(ns.parts) do
		part.Disable()
	end
end

-- Teile an die aktuellen Einstellungen anpassen
function Bars:RefreshAll()
	if not self:IsEnabled() then return end
	for _, part in ipairs(ns.parts) do
		if PartEnabled(part) then
			if part.key == "status" then HideBlizzardStatusBars() end
			if part.key == "cast" then HideBlizzardCastBar() end
			part.Enable()
			part.Refresh()
		else
			part.Disable()
		end
	end
end

-- true, wenn ein Original stillgelegt ist, die Kopie aber aus ist: dann hilft nur /reload
function Bars:NeedsReload()
	if not self:IsEnabled() then
		return blizzardHidden.status or blizzardHidden.cast
	end
	return (blizzardHidden.status and not self.db.profile.status.enabled)
		or (blizzardHidden.cast and not self.db.profile.cast.enabled)
end
