local _, ns = ...
local FUI = ns.FUI
local L = FUI.L

-- Einfaches Installer-Fenster:
--   1. Addon-Profile: pro registriertem Profil Status + Knopf "Übernehmen"
--   2. Unterstützte Addons: welche aus FUI.supportedAddons installiert sind

local WIDTH = 520
local PADDING = 20
local PROFILE_ROW_HEIGHT = 28
local ADDON_ROW_HEIGHT = 18
local ADDON_COLUMNS = 3
local FOOTER_HEIGHT = 56

local ICON_READY = "|TInterface\\RaidFrame\\ReadyCheck-Ready:14|t "
local ICON_MISSING = "|TInterface\\RaidFrame\\ReadyCheck-NotReady:14|t "

local installer
local profileRows = {}
local addonLabels = {}

StaticPopupDialogs["FOREVERUI_RELOAD"] = {
	text = L["The preset was applied. Reload the UI now to activate it?"],
	button1 = L["Reload UI"],
	button2 = LATER or CANCEL,
	OnAccept = ReloadUI,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	preferredIndex = 3,
}

local function CreateHeader(parent, text)
	local header = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	header:SetJustifyH("LEFT")
	header:SetText(text)
	return header
end

local function CreateProfileRow(def)
	local row = CreateFrame("Frame", nil, installer)
	row:SetSize(WIDTH - 2 * PADDING, PROFILE_ROW_HEIGHT)
	row.def = def

	row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.label:SetPoint("LEFT")
	row.label:SetText(def.title)

	row.button = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
	row.button:SetSize(110, 22)
	row.button:SetPoint("RIGHT")
	row.button:SetText(L["Apply"])
	row.button:SetScript("OnClick", function()
		FUI:ApplyAddonProfile(def.key)
	end)

	row.status = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.status:SetPoint("RIGHT", row.button, "LEFT", -10, 0)
	return row
end

local function UpdateProfileRow(row)
	local def = row.def
	local available = FUI:IsAddonProfileAvailable(def)
	local ready = FUI:IsAddonProfileReady(def)
	local appliedVersion = FUI.db.global.appliedProfiles[def.key]

	if not available then
		row.status:SetText(GRAY_FONT_COLOR:WrapTextInColorCode(L["Not installed"]))
	elseif not ready then
		row.status:SetText(GRAY_FONT_COLOR:WrapTextInColorCode(L["No profile string stored yet."]))
	elseif appliedVersion then
		row.status:SetText(GREEN_FONT_COLOR:WrapTextInColorCode(L["Applied (%s)"]:format(appliedVersion)))
	else
		row.status:SetText(L["Ready"])
	end
	row.button:SetEnabled(available and ready)
end

-- Ordnet alle Elemente von oben nach unten an und passt die Fensterhöhe an
local function Layout()
	local y = -36

	installer.intro:SetPoint("TOPLEFT", PADDING, y)
	y = y - installer.intro:GetStringHeight() - 16

	-- 0. Voreinstellung aus dem Admin-Addon (Suite, Edit-Mode-Layout, fremde Addons)
	local preset = FUI.preset
	installer.presetHeader:SetShown(preset ~= nil)
	installer.presetRow:SetShown(preset ~= nil)
	if preset then
		installer.presetHeader:SetPoint("TOPLEFT", PADDING, y)
		y = y - 24
		local addonCount = 0
		for _ in pairs(preset.addons or {}) do addonCount = addonCount + 1 end
		local parts = {}
		if preset.suite then table.insert(parts, L["Suite"]) end
		if preset.editMode then table.insert(parts, L["Edit Mode layout"]) end
		if addonCount > 0 then table.insert(parts, L["%d addons"]:format(addonCount)) end
		local row = installer.presetRow
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", PADDING, y)
		row.label:SetText(table.concat(parts, ", "))
		row.status:SetText(FUI.db.global.presetApplied
			and GREEN_FONT_COLOR:WrapTextInColorCode(L["Applied (%s)"]:format(tostring(FUI.db.global.presetApplied)))
			or L["Ready"])
		y = y - PROFILE_ROW_HEIGHT - 12
	end

	-- 1. Addon-Profile
	installer.profileHeader:SetPoint("TOPLEFT", PADDING, y)
	y = y - 24
	for key, def in FUI:IterateAddonProfiles() do
		local row = profileRows[key] or CreateProfileRow(def)
		profileRows[key] = row
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", PADDING, y)
		UpdateProfileRow(row)
		y = y - PROFILE_ROW_HEIGHT
	end
	y = y - 12

	-- 2. Unterstützte Addons
	installer.addonHeader:SetPoint("TOPLEFT", PADDING, y)
	local loadedCount = 0
	local columnWidth = (WIDTH - 2 * PADDING) / ADDON_COLUMNS
	for index, entry in ipairs(FUI.supportedAddons) do
		local label = addonLabels[index]
		if not label then
			label = installer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			label:SetJustifyH("LEFT")
			label:SetWidth(columnWidth - 4)
			label:SetWordWrap(false)
			addonLabels[index] = label
		end
		local column = (index - 1) % ADDON_COLUMNS
		local line = math.floor((index - 1) / ADDON_COLUMNS)
		label:ClearAllPoints()
		label:SetPoint("TOPLEFT", PADDING + column * columnWidth, y - 24 - line * ADDON_ROW_HEIGHT)

		if FUI:IsSupportedAddonLoaded(entry) then
			loadedCount = loadedCount + 1
			label:SetText(ICON_READY .. entry.title)
		else
			label:SetText(ICON_MISSING .. GRAY_FONT_COLOR:WrapTextInColorCode(entry.title))
		end
	end
	installer.addonHeader:SetText(L["Supported addons (%d of %d installed)"]:format(loadedCount, #FUI.supportedAddons))
	local lines = math.ceil(#FUI.supportedAddons / ADDON_COLUMNS)
	y = y - 24 - lines * ADDON_ROW_HEIGHT

	installer:SetHeight(-y + FOOTER_HEIGHT)
end

local function CreateInstaller()
	local frame = CreateFrame("Frame", "ForeverUIInstaller", UIParent, "ButtonFrameTemplate")
	if ButtonFrameTemplate_HidePortrait then ButtonFrameTemplate_HidePortrait(frame) end
	if frame.Inset then frame.Inset:Hide() end
	frame:SetWidth(WIDTH)
	frame:SetPoint("CENTER")
	frame:SetFrameStrata("DIALOG")
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
	frame:SetClampedToScreen(true)
	frame:Hide()
	table.insert(UISpecialFrames, frame:GetName()) -- mit Esc schließbar

	frame:SetTitle("Forever UI - " .. L["Installer"])

	frame.intro = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	frame.intro:SetWidth(WIDTH - 2 * PADDING)
	frame.intro:SetJustifyH("LEFT")
	frame.intro:SetText(L["Applies Forever UI profiles to the supported addons you have installed. Missing addons are skipped."])

	frame.profileHeader = CreateHeader(frame, L["Addon profiles"])
	frame.addonHeader = CreateHeader(frame, "")

	-- Zeile für die Voreinstellung
	frame.presetHeader = CreateHeader(frame, L["Forever UI preset"])
	local presetRow = CreateFrame("Frame", nil, frame)
	presetRow:SetSize(WIDTH - 2 * PADDING, PROFILE_ROW_HEIGHT)
	presetRow.label = presetRow:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	presetRow.label:SetPoint("LEFT")
	presetRow.button = CreateFrame("Button", nil, presetRow, "UIPanelButtonTemplate")
	presetRow.button:SetSize(110, 22)
	presetRow.button:SetPoint("RIGHT")
	presetRow.button:SetText(L["Apply"])
	presetRow.button:SetScript("OnClick", function()
		if FUI:ApplyPreset() then
			StaticPopup_Show("FOREVERUI_RELOAD")
			Layout()
		end
	end)
	presetRow.status = presetRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	presetRow.status:SetPoint("RIGHT", presetRow.button, "LEFT", -10, 0)
	frame.presetRow = presetRow

	local applyAll = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	applyAll:SetSize(140, 24)
	applyAll:SetPoint("BOTTOMLEFT", PADDING, 16)
	applyAll:SetText(L["Apply all"])
	applyAll:SetScript("OnClick", function() FUI:ApplyAllAddonProfiles() end)

	local reload = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	reload:SetSize(140, 24)
	reload:SetPoint("BOTTOM", 0, 16)
	reload:SetText(L["Reload UI"])
	reload:SetScript("OnClick", ReloadUI)

	local finish = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	finish:SetSize(140, 24)
	finish:SetPoint("BOTTOMRIGHT", -PADDING, 16)
	finish:SetText(L["Finish"])
	finish:SetScript("OnClick", function()
		FUI.db.global.installedVersion = FUI.version
		frame:Hide()
	end)

	frame:SetScript("OnShow", Layout)
	return frame
end

function FUI:ShowInstaller()
	installer = installer or CreateInstaller()
	if installer:IsShown() then
		Layout()
	else
		installer:Show()
	end
end

-- Status aktualisieren, sobald ein Profil angewendet wurde
FUI:RegisterMessage(FUI.MSG_PROFILE_APPLIED, function()
	if installer and installer:IsShown() then
		Layout()
	end
end)
