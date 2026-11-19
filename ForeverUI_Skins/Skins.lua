local _, ns = ...
local FUI = _G.ForeverUI
local L = FUI.L

-- Modul "Skins": passt fremde Addons optisch an, aber nur, wenn sie geladen sind.
local Skins = FUI:NewSuiteModule("Skins", "AceEvent-3.0")
Skins.title = L["Skins"]
Skins.description = L["Adjusts the look of other addons. Turning it off takes effect after a reload."]
ns.Skins = Skins

-- Eigene Einstellungen im Namespace "Skins" des Suite-Profils
local defaults = {
	profile = {
		-- Questfenster von DungeonJournal unter Blizzards Zielverfolgung andocken
		dungeonJournalTracker = true,
	},
}

-- [Ordnername des Addons] = { funcs = { Skin-Funktionen in Registrierreihenfolge }, applied = bool }
local registry = {}

-- Funktionen, die nach jeder Änderung der Einstellungen laufen (auch Profilwechsel, Modul aus)
local settingListeners = {}

local function SafeCall(func, ...)
	local ok, err = pcall(func, ...)
	if not ok then
		geterrorhandler()(err)
	end
end

--[[
	Pro Addon eine Datei unter Addons/ anlegen, sie in der TOC eintragen und das
	Addon unter ## OptionalDeps aufnehmen (damit es vor den Skins lädt):

		ns.Skins:RegisterSkin("Auctionator", function() ... end)

	Ein Addon darf mehrere Skins haben (z. B. Hauptfenster und Questfenster in getrennten
	Dateien); sie laufen in der Reihenfolge der Registrierung, jeder für sich geschützt.
	Ein Skin läuft höchstens einmal pro Sitzung. Zurücknehmen geht nur per Reload, außer der
	Skin reagiert selbst auf seine Einstellung (siehe Skins:OnSettingsChanged).
]]
function Skins:RegisterSkin(addon, func)
	local skin = registry[addon]
	if not skin then
		skin = { funcs = {}, applied = false }
		registry[addon] = skin
	end
	table.insert(skin.funcs, func)
	-- Nachzügler: Das Addon wurde schon umgebaut, also diesen Skin gleich anwenden
	if skin.applied then
		SafeCall(func)
	end
end

local function TryApply(addon)
	local skin = registry[addon]
	if not skin or skin.applied or not C_AddOns.IsAddOnLoaded(addon) then return end
	skin.applied = true
	for _, func in ipairs(skin.funcs) do
		SafeCall(func)
	end
end

-- --- Einstellungen ----------------------------------------------------------------

function Skins:OnInitialize()
	self.db = FUI.db:RegisterNamespace("Skins", defaults)
	FUI.db.RegisterCallback(self, "OnProfileChanged", "NotifySettingsChanged")
	FUI.db.RegisterCallback(self, "OnProfileCopied", "NotifySettingsChanged")
	FUI.db.RegisterCallback(self, "OnProfileReset", "NotifySettingsChanged")
end

function Skins:GetSetting(key)
	return self.db and self.db.profile[key]
end

function Skins:SetSetting(key, value)
	if not self.db then return end
	self.db.profile[key] = value
	self:NotifySettingsChanged()
end

-- func() läuft nach jeder Änderung; der Skin prüft dann selbst Skins:IsEnabled() und GetSetting
function Skins:OnSettingsChanged(func)
	table.insert(settingListeners, func)
end

function Skins:NotifySettingsChanged()
	for _, func in ipairs(settingListeners) do
		SafeCall(func)
	end
end

-- --- Modul -----------------------------------------------------------------------

function Skins:OnEnable()
	for addon in pairs(registry) do
		TryApply(addon)
	end
	-- Addons, die erst später geladen werden (LoadOnDemand)
	self:RegisterEvent("ADDON_LOADED", "OnAddonLoaded")
	-- Skins, die schon liefen und live umschalten können, wieder einschalten
	self:NotifySettingsChanged()
end

function Skins:OnDisable()
	self:UnregisterEvent("ADDON_LOADED")
	-- IsEnabled() ist hier schon false: live umschaltbare Skins nehmen sich zurück
	self:NotifySettingsChanged()
end

function Skins:OnAddonLoaded(_, addon)
	TryApply(addon)
end

-- Optionen (aufgerufen von ForeverUI_Options, eigener Reiter "module_Skins")
function Skins:GetOptions()
	local function DungeonJournalLoaded()
		return C_AddOns.IsAddOnLoaded("ForeverDungeonJournal")
	end
	return {
		type = "group",
		name = self.title,
		args = {
			reloadNote = {
				type = "description",
				order = 0,
				name = L["Most skins change the other addon only once per session; turning one off takes effect after a reload."],
			},
			dungeonJournal = {
				type = "group",
				inline = true,
				order = 1,
				name = "DungeonJournal",
				args = {
					missing = {
						type = "description",
						order = 0,
						name = "|cffff8800" .. L["DungeonJournal is not installed or not loaded."] .. "|r",
						hidden = DungeonJournalLoaded,
					},
					dungeonJournalTracker = {
						type = "toggle",
						order = 1,
						width = "full",
						name = L["Dock the quest tracker under the objective tracker"],
						desc = L["DungeonJournal's quest windows appear as sections below Blizzard's objective tracker and look like its modules. Takes effect immediately."],
						disabled = function() return not DungeonJournalLoaded() end,
						get = function() return self:GetSetting("dungeonJournalTracker") end,
						set = function(_, value) self:SetSetting("dungeonJournalTracker", value) end,
					},
					-- Die Höhe der Zielverfolgung ändern wir nicht selbst (Taint); das macht der
					-- Spieler im Edit Mode
					trackerHeightHint = {
						type = "description",
						order = 2,
						name = L["If Blizzard's quests fill the whole objective tracker, the sections only get the room below it. To make room, open Edit Mode, move the objective tracker out of its default position (only then does it offer \"Height\") and lower its height."],
						hidden = function() return not DungeonJournalLoaded() end,
					},
				},
			},
		},
	}
end
