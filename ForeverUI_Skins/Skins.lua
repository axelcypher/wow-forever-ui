local _, ns = ...
local FUI = _G.ForeverUI
local L = FUI.L

-- Modul "Skins": passt fremde Addons optisch an, aber nur, wenn sie geladen sind.
local Skins = FUI:NewSuiteModule("Skins", "AceEvent-3.0")
Skins.title = L["Skins"]
Skins.description = L["Adjusts the look of other addons. Turning it off takes effect after a reload."]
ns.Skins = Skins

-- [Ordnername des Addons] = { func = Skin-Funktion, applied = bool }
local registry = {}

--[[
	Pro Addon eine Datei unter Addons/ anlegen, sie in der TOC eintragen und das
	Addon unter ## OptionalDeps aufnehmen (damit es vor den Skins lädt):

		ns.Skins:RegisterSkin("Auctionator", function() ... end)

	Ein Skin läuft höchstens einmal pro Sitzung. Zurücknehmen geht nur per Reload.
]]
function Skins:RegisterSkin(addon, func)
	registry[addon] = { func = func, applied = false }
end

local function TryApply(addon)
	local skin = registry[addon]
	if not skin or skin.applied or not C_AddOns.IsAddOnLoaded(addon) then return end
	skin.applied = true
	local ok, err = pcall(skin.func)
	if not ok then
		geterrorhandler()(err)
	end
end

function Skins:OnEnable()
	for addon in pairs(registry) do
		TryApply(addon)
	end
	-- Addons, die erst später geladen werden (LoadOnDemand)
	self:RegisterEvent("ADDON_LOADED", "OnAddonLoaded")
end

function Skins:OnDisable()
	self:UnregisterEvent("ADDON_LOADED")
end

function Skins:OnAddonLoaded(_, addon)
	TryApply(addon)
end
