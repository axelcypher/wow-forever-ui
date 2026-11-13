local _, ns = ...
local L = _G.ForeverUI.L

--[[
	Knopf im Mikromenü für DungeonJournal (Ordner ForeverDungeonJournal, von Exehn).

	DungeonJournal stellt dafür die globale Funktion ForeverDungeonJournal_Toggle()
	bereit (Core/Journal.lua, Version 2.0.4). Als Ersatz dient die Funktion, die das
	Addon für den Addon-Knopf an der Minimap einträgt.
]]

local ADDON = "ForeverDungeonJournal"

local function ToggleJournal()
	if _G.ForeverDungeonJournal_Toggle then
		_G.ForeverDungeonJournal_Toggle()
	elseif _G.ForeverDungeonJournal_OnAddonCompartmentClick then
		_G.ForeverDungeonJournal_OnAddonCompartmentClick()
	end
end

ns.Extras:RegisterFeature("dungeonJournalMicroButton", {
	name = L["DungeonJournal button"],
	desc = L["Adds a button to the micro menu that opens DungeonJournal."],
	default = true,
	isAvailable = function()
		return C_AddOns.IsAddOnLoaded(ADDON)
	end,
	enable = function()
		ns.MicroButtons:Create("dungeonJournal", {
			order = 1,
			-- Sieht aus wie Blizzards Abenteuerführer, falls der Atlas im Client vorhanden ist
			atlas = "UI-HUD-MicroMenu-AdventureGuide",
			icon = "Interface\\Icons\\INV_Misc_Book_09",
			title = "DungeonJournal",
			tooltip = L["Open the dungeon journal."],
			onClick = ToggleJournal,
		})
		ns.MicroButtons:SetShown("dungeonJournal", true)
	end,
	disable = function()
		ns.MicroButtons:SetShown("dungeonJournal", false)
	end,
})
