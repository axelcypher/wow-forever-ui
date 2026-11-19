local _, ns = ...
local FUI = _G.ForeverUI
local L = FUI.L

--[[
	Hintergründe für Blizzards Aktionsleisten.

	Pro Leiste wählt man in den Optionen eine Vorlage (oder "Keiner"). Vorlagen sind ein
	kleines Verzeichnis, weitere lassen sich auch aus anderen Dateien anmelden:

		ns.ActionBarBackgrounds:RegisterPreset("key", {
			name = "...",                      -- Anzeigename (lokalisiert)
			build = function(frame)            -- baut die Grafik auf unserem Frame (einmalig)
				local texture = frame:CreateTexture(nil, "BACKGROUND")
				...
				return { texture }             -- alle Regions der Vorlage (zum Ein-/Ausblenden)
			end,
		})

	Der Frame hat genau die Größe der Leiste; die Grafik darf darüber hinausragen.

	Aufbau (Quelle: Gethe/wow-ui-source, Branch "forever"):
	- Die Leisten (MainActionBar, MultiBar*, StanceBar, PetActionBar) sind geschützte
	  ResizeLayoutFrames. Ihre Größe errechnet Layout() aus allen sichtbaren Kindern und
	  Regions (BaseLayoutMixin:GetLayoutChildren, ausgenommen nur ignoreInLayout). Ein eigenes
	  Kind der Leiste, das über sie hinausragt, würde die Leiste also bei jedem Layout
	  vergrößern; es per ignoreInLayout auszunehmen hieße, dass Blizzards Layout-Code (der im
	  Kampf SetSize auf der geschützten Leiste aufruft) ein von uns geschriebenes Feld liest
	  (Taint). Darum hängt unser Frame an UIParent und ist nur an der Leiste verankert
	  (SetAllPoints). Größenänderungen (Symbolgröße, Abstand, Zeilen, ausgeblendete leere
	  Knöpfe) folgen damit von selbst.
	- Sichtbarkeit und Deckkraft erbt der Frame so nicht; er folgt der Leiste über HookScript
	  (OnShow/OnHide/OnSizeChanged) und hooksecurefunc(bar, "SetAlpha") – darüber blendet auch
	  der Fader die Leisten. Ebene: dieselbe Strata wie die Leiste, eine Frame-Ebene darunter,
	  also hinter den Knöpfen und hinter Blizzards eigener Leistengrafik. Keine Mausabfrage.
	- Erzeugen und Verankern nur außerhalb des Kampfes (sonst nach PLAYER_REGEN_ENABLED).
	  Ein-/Ausblenden und Vorlagenwechsel betreffen nur unsere Frames und gehen immer.
]]

local KEY = "actionBarBackgrounds"
local NONE = "none"

-- Leisten in der Nummerierung des Edit Mode; names: mögliche globale Namen (der erste
-- vorhandene zählt). Die Hauptleiste heißt im Forever-Client MainActionBar und zeichnet
-- selbst schon einen Rahmen (BorderArt, abschaltbar im Edit Mode über die Einstellung
-- HideBarArt).
local BARS = {
	{
		key = "bar1", names = { "MainActionBar", "MainMenuBar" }, label = L["Action bar %d"]:format(1),
		desc = L["This bar has its own frame unless you hide the bar art in Edit Mode."],
	},
	{ key = "bar2", names = { "MultiBarBottomLeft" }, label = L["Action bar %d"]:format(2) },
	{ key = "bar3", names = { "MultiBarBottomRight" }, label = L["Action bar %d"]:format(3) },
	{ key = "bar4", names = { "MultiBarRight" }, label = L["Action bar %d"]:format(4) },
	{ key = "bar5", names = { "MultiBarLeft" }, label = L["Action bar %d"]:format(5) },
	{ key = "bar6", names = { "MultiBar5" }, label = L["Action bar %d"]:format(6) },
	{ key = "bar7", names = { "MultiBar6" }, label = L["Action bar %d"]:format(7) },
	{ key = "bar8", names = { "MultiBar7" }, label = L["Action bar %d"]:format(8) },
	{ key = "stance", names = { "StanceBar" }, label = L["Stance bar"] },
	{ key = "pet", names = { "PetActionBar" }, label = L["Pet bar"] },
}

local Backgrounds = {}
ns.ActionBarBackgrounds = Backgrounds

local presets = {}
local presetOrder = {}

local holders = {} -- [Leisten-Key] = unser Frame
local enabled = false
local scheduled = false

-- --- Vorlagen ----------------------------------------------------------------------

function Backgrounds:RegisterPreset(key, def)
	if not presets[key] then
		table.insert(presetOrder, key)
	end
	presets[key] = def
end

-- Zugriff für andere Features (z. B. den Rahmen des Aufsitz-Knopfs).
-- for key, name in Backgrounds:IteratePresets() do ... end – in Anmelde-Reihenfolge
function Backgrounds:IteratePresets()
	local index = 0
	return function()
		index = index + 1
		local key = presetOrder[index]
		if key then
			return key, presets[key].name
		end
	end
end

function Backgrounds:HasPreset(key)
	return key ~= nil and presets[key] ~= nil
end

-- Baut die Grafik einer Vorlage auf einem eigenen Frame und liefert ihre Regions
-- (nil bei unbekannter Vorlage). Einmal pro Frame und Vorlage aufrufen.
function Backgrounds:BuildPreset(key, frame)
	local def = presets[key]
	if not def then return nil end
	return def.build(frame) or {}
end

-- Rahmen wie Blizzards Mikromenü (Blizzard_MicroMenu/Camelot/MainMenuBarMicroMenu.xml):
-- BorderArt 8 Pixel um den Inhalt, darauf verankert BackgroundArt.
Backgrounds:RegisterPreset("microMenu", {
	name = L["Blizzard (micro menu)"],
	build = function(frame)
		local border = frame:CreateTexture(nil, "BACKGROUND", nil, -3)
		border:SetAtlas("UI-HUD-ActionBar-Frame")
		border:SetPoint("TOPLEFT", frame, "TOPLEFT", -8, 8)
		border:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 8, -8)

		local background = frame:CreateTexture(nil, "BACKGROUND", nil, -3)
		background:SetAtlas("UI-HUD-ActionBar-IconFrame-Background")
		background:SetPoint("TOPLEFT", border, "TOPLEFT", -13, 0)
		background:SetPoint("BOTTOMRIGHT", border, "BOTTOMRIGHT", 14, 4)

		return { border, background }
	end,
})

-- Nur der Rahmen wie an Blizzards Taschenleiste
-- (Blizzard_MainMenuBarBagButtons/Camelot/MainMenuBarBagButtons.xml, BagsBar.BorderArt).
Backgrounds:RegisterPreset("bagBar", {
	name = L["Blizzard (bag bar)"],
	build = function(frame)
		local border = frame:CreateTexture(nil, "BACKGROUND", nil, -3)
		border:SetAtlas("UI-HUD-ActionBar-Frame")
		border:SetPoint("TOPLEFT", frame, "TOPLEFT", -6, 6)
		border:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 5, -5)
		return { border }
	end,
})

-- --- Leisten -----------------------------------------------------------------------

local function GetBar(def)
	for _, name in ipairs(def.names) do
		local frame = _G[name]
		if type(frame) == "table" and frame.IsObjectType and frame:IsObjectType("Frame") then
			return frame
		end
	end
end

local function GetPresetKey(def)
	if not enabled then return nil end
	local settings = ns.Extras:GetFeatureSettings(KEY)
	local key = settings and settings.bars[def.key]
	if key and presets[key] then
		return key
	end
	return nil
end

local function UpdateHolder(holder)
	local bar = holder.bar
	local presetKey = GetPresetKey(holder.def)

	if presetKey and not holder.regions[presetKey] then
		holder.regions[presetKey] = Backgrounds:BuildPreset(presetKey, holder)
	end
	for key, regions in pairs(holder.regions) do
		for _, region in ipairs(regions) do
			region:SetShown(key == presetKey)
		end
	end

	local width, height = bar:GetSize()
	local shown = presetKey ~= nil and bar:IsVisible() and width > 1 and height > 1
	if shown then
		holder:SetFrameStrata(bar:GetFrameStrata())
		holder:SetFrameLevel(math.max(0, bar:GetFrameLevel() - 1))
		holder:SetScale(bar:GetEffectiveScale() / UIParent:GetEffectiveScale())
		holder:SetAlpha(bar:GetAlpha())
	end
	holder:SetShown(shown)
end

local function Refresh()
	for _, def in ipairs(BARS) do
		local holder = holders[def.key]
		if holder then
			UpdateHolder(holder)
		elseif GetPresetKey(def) then
			Backgrounds:CreateHolder(def)
		end
	end
end

-- Änderungen an der Leiste einen Frame später übernehmen (Blizzard legt sie oft in
-- mehreren Schritten an, z. B. Layout() setzt die Größe erst auf 1x1)
local function ScheduleRefresh()
	if scheduled then return end
	scheduled = true
	C_Timer.After(0, function()
		scheduled = false
		Refresh()
	end)
end

local combatFrame = CreateFrame("Frame")
combatFrame:SetScript("OnEvent", function(self)
	self:UnregisterEvent("PLAYER_REGEN_ENABLED")
	Refresh()
end)

local function HookBar(bar, holder)
	bar:HookScript("OnShow", ScheduleRefresh)
	bar:HookScript("OnHide", function()
		holder:Hide()
		ScheduleRefresh()
	end)
	bar:HookScript("OnSizeChanged", ScheduleRefresh)
	hooksecurefunc(bar, "SetAlpha", function(self)
		if holder:IsShown() then
			holder:SetAlpha(self:GetAlpha())
		end
	end)
end

-- Eigener Frame pro Leiste, einmalig und nur außerhalb des Kampfes
function Backgrounds:CreateHolder(def)
	local bar = GetBar(def)
	if not bar then return nil end
	if InCombatLockdown() then
		combatFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
		return nil
	end

	local holder = CreateFrame("Frame", "ForeverUIActionBarBackground_" .. def.key, UIParent)
	holder:EnableMouse(false)
	holder:SetAllPoints(bar)
	holder:Hide()
	holder.bar = bar
	holder.def = def
	holder.regions = {} -- [Vorlage] = { Regions }
	holders[def.key] = holder

	HookBar(bar, holder)
	UpdateHolder(holder)
	return holder
end

-- --- Feature -----------------------------------------------------------------------

local function PresetValues()
	local values = { [NONE] = L["None"] }
	for _, key in ipairs(presetOrder) do
		values[key] = presets[key].name
	end
	return values
end

local function Options()
	local sorting = { NONE }
	for _, key in ipairs(presetOrder) do
		table.insert(sorting, key)
	end

	local args = {
		info = {
			type = "description",
			order = 0,
			name = L["Choose a background for each action bar."],
		},
	}
	for index, def in ipairs(BARS) do
		-- Leisten, die es im Client nicht gibt, fehlen
		if GetBar(def) then
			args[def.key] = {
				type = "select",
				order = index,
				name = def.label,
				desc = def.desc,
				values = PresetValues,
				sorting = sorting,
				get = function()
					local key = ns.Extras:GetFeatureSettings(KEY).bars[def.key]
					return presets[key] and key or NONE
				end,
				set = function(_, value)
					ns.Extras:GetFeatureSettings(KEY).bars[def.key] = value ~= NONE and value or nil
					Refresh()
				end,
			}
		end
	end
	return args
end

ns.Extras:RegisterFeature(KEY, {
	name = L["Action bar backgrounds"],
	desc = L["Shows a background behind the chosen action bars, e.g. like the micro menu."],
	default = true,
	defaults = { bars = {} }, -- [Leisten-Key] = Vorlage; fehlt = keiner
	options = Options,
	enable = function()
		enabled = true
		Refresh()
		ScheduleRefresh()
	end,
	disable = function()
		enabled = false
		Refresh()
	end,
})
