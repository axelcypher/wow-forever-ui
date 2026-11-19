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

local function IsEditModeActive()
	return EditModeManagerFrame and EditModeManagerFrame.IsEditModeActive and EditModeManagerFrame:IsEditModeActive()
end

-- true, solange die Kopie eines Teils läuft (Original stillgelegt, Modul und Teil an).
-- Nur dann bleibt das Original auch im Edit Mode verborgen. Schaltet man den Teil aus,
-- greift Blizzards Edit Mode wieder ganz normal (Prüfung bei jedem Aufruf, kein Unhook).
local function IsReplacing(key)
	return blizzardHidden[key] and Bars.db and Bars:IsEnabled() and Bars.db.profile[key].enabled and true or false
end

-- Erfahrungs- und Zusatzleiste: Der Manager bekommt keine Ereignisse mehr und blendet
-- seine Container daher nicht mehr ein. Blizzard zeigt sie aber schon an, bevor dieses
-- Addon lädt (Ereignisse beim Einloggen), und im Edit Mode: Der Hauptcontainer zeigt
-- sich dort immer (OnEditModeEnter), der zweite, wenn im Edit-Mode-Fenster das Häkchen
-- gesetzt ist (RefreshStatusTrackingBar2). Deshalb werden sichtbare Container versteckt,
-- nur außerhalb des Kampfes und im Edit Mode nur, solange die Kopie läuft. Versteckte
-- Container sind samt Edit-Mode-Rahmen (Kind "Selection") unsichtbar und nicht anklickbar.
local function HideShownStatusContainers()
	if InCombatLockdown() then return end
	if IsEditModeActive() and not IsReplacing("status") then return end
	for _, container in ipairs({ _G.MainStatusTrackingBarContainer, _G.SecondaryStatusTrackingBarContainer }) do
		if container and container:IsShown() then
			container:Hide()
		end
	end
end

-- Zauberleiste: Blizzard hängt sie beim Anwenden eines Edit-Mode-Layouts um (an den
-- Spielerrahmen, an UIParent oder in den Container unten), und im Edit Mode zeigt sie
-- sich, wenn im Edit-Mode-Fenster das Häkchen "Zauberleiste" gesetzt ist (RefreshCastBar).
-- Deshalb wird sie im Edit Mode versteckt und wieder an den versteckten Elternframe
-- gehängt, solange die Kopie läuft. Erst Hide, dann SetParent: So meldet OnHide sie
-- noch beim Frame-Manager ab, und der hängt sie nicht wieder in seinen Container.
local function ParkBlizzardCastBar()
	if InCombatLockdown() or not PlayerCastingBarFrame then return end
	if not IsReplacing("cast") then return end
	if IsEditModeActive() and PlayerCastingBarFrame:IsShown() then
		PlayerCastingBarFrame:Hide()
	end
	if PlayerCastingBarFrame:GetParent() ~= hiddenParent then
		PlayerCastingBarFrame:SetParent(hiddenParent)
	end
end

-- Nachkontrolle, immer im nächsten Frame: So läuft unser Code nie mitten in Blizzards
-- Edit-Mode- oder Layout-Code (Aktionsleisten, Frame-Manager), sondern danach.
local checkPending = false

local function RunBlizzardCheck()
	checkPending = false
	if blizzardHidden.status then HideShownStatusContainers() end
	if blizzardHidden.cast then ParkBlizzardCastBar() end
end

local function ScheduleBlizzardCheck()
	if checkPending then return end
	checkPending = true
	C_Timer.After(0, RunBlizzardCheck)
end

-- Hooks auf einzelne Blizzard-Frames: nur nachträglich (hooksecurefunc) und nur zum
-- Einplanen der Nachkontrolle; keine Felder in Blizzard-Frames, keine Methoden ersetzt.
local function HookAfter(frame, method)
	if frame and type(frame[method]) == "function" then
		hooksecurefunc(frame, method, ScheduleBlizzardCheck)
	end
end

local function HideBlizzardStatusBars()
	if blizzardHidden.status or not StatusTrackingBarManager then return end
	blizzardHidden.status = true
	StatusTrackingBarManager:UnregisterAllEvents()
	HideShownStatusContainers()
	-- Läuft bei jedem Ein-/Ausblenden durch Blizzard, auch beim Betreten und Verlassen
	-- des Edit Mode und beim Häkchen für die zweite Leiste
	HookAfter(_G.MainStatusTrackingBarContainer, "UpdateShownState")
	HookAfter(_G.SecondaryStatusTrackingBarContainer, "UpdateShownState")
end

-- Zauberleiste: keine Ereignisse mehr und an einen versteckten Elternframe hängen
local function HideBlizzardCastBar()
	if blizzardHidden.cast or not PlayerCastingBarFrame then return end
	blizzardHidden.cast = true
	PlayerCastingBarFrame:UnregisterAllEvents()
	PlayerCastingBarFrame:SetParent(hiddenParent)
	-- UpdateShownState: Edit Mode zeigt sie (Häkchen); ApplySystemAnchor: Layout hängt sie um
	HookAfter(PlayerCastingBarFrame, "UpdateShownState")
	HookAfter(PlayerCastingBarFrame, "ApplySystemAnchor")
end

-- Nachkontrolle nach dem Betreten der Welt, nach dem Kampf und rund um den Edit Mode
local checkFrame = CreateFrame("Frame")
checkFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
checkFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
checkFrame:SetScript("OnEvent", function()
	if not (blizzardHidden.status or blizzardHidden.cast) then return end
	ScheduleBlizzardCheck()
	C_Timer.After(2, RunBlizzardCheck)
end)
if EventRegistry and EventRegistry.RegisterCallback then
	EventRegistry:RegisterCallback("EditMode.Enter", ScheduleBlizzardCheck, checkFrame)
	EventRegistry:RegisterCallback("EditMode.Exit", ScheduleBlizzardCheck, checkFrame)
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
	-- Teil im offenen Edit Mode wieder eingeschaltet: Original gleich verstecken
	ScheduleBlizzardCheck()
end

-- true, wenn ein Original stillgelegt ist, die Kopie aber aus ist: dann hilft nur /reload
function Bars:NeedsReload()
	if not self:IsEnabled() then
		return blizzardHidden.status or blizzardHidden.cast
	end
	return (blizzardHidden.status and not self.db.profile.status.enabled)
		or (blizzardHidden.cast and not self.db.profile.cast.enabled)
end
