local _, ns = ...
local FUI = ns.FUI

--[[
	Addons, mit denen Forever UI zusammenarbeitet.

	Die Suite liefert sie nicht selbst aus. Der Installer zeigt, welche davon
	installiert sind; Profile (Profiles/Addons/) und Skins (ForeverUI_Skins)
	greifen nur bei installierten Addons.

	folder   = Ordnername unter Interface\AddOns (für C_AddOns.IsAddOnLoaded).
	settings = SavedVariables mit Einstellungen (inkl. Fensterpositionen), die das
	           Admin-Addon in die Voreinstellung übernehmen darf. Große Datenbestände
	           (Preise, Taschen-Inhalte, Chat-Verläufe, Fehlerlisten, eigene Notizen)
	           stehen bewusst nicht drin. Namen aus den TOC-Dateien der Addons.
	Alle Ordnernamen sind an einer echten Forever-Installation bestätigt.
]]
FUI.supportedAddons = {
	{ title = "Auctionator", folder = "Auctionator", settings = { "AUCTIONATOR_CONFIG", "AUCTIONATOR_CHARACTER_CONFIG" } },
	{ title = "Baganator", folder = "Baganator", settings = { "BAGANATOR_CONFIG" } },
	{ title = "BigWigs", folder = "BigWigs", settings = { "BigWigs3DB", "BigWigsIconDB" } },
	{ title = "BugGrabber", folder = "!BugGrabber" },
	{ title = "BugSack", folder = "BugSack", settings = { "BugSackDB", "BugSackLDBIconDB" } },
	{ title = "DungeonJournal", folder = "ForeverDungeonJournal", settings = { "ForeverDungeonJournalDB" } },
	{ title = "DynamicCam", folder = "DynamicCam", settings = { "DynamicCamDB" } },
	{ title = "GlowingBars", folder = "GlowingBars", settings = { "GlowingBarsDB" } },
	{ title = "HandyNotes", folder = "HandyNotes", settings = { "HandyNotesDB" } },
	{ title = "HealKit: Healing Frames", folder = "HealKit", settings = { "HealKitDB" } },
	{ title = "Immersion", folder = "Immersion", settings = { "ImmersionSetup" } },
	{ title = "LittleWigs", folder = "LittleWigs" },
	{ title = "LittleWigs Forever", folder = "LittleWigs_Forever" }, -- steckt in der LittleWigs-Zip
	{ title = "Masque", folder = "Masque", settings = { "MasqueDB" } },
	{ title = "MinimapButtonButton", folder = "MinimapButtonButton", settings = { "MinimapButtonButtonOptions" } },
	{ title = "Prat 3.0", folder = "Prat-3.0", settings = { "Prat3DB" } },
	{ title = "Scrap", folder = "Scrap", settings = { "Scrap_Sets" } },
	{ title = "SexyMap", folder = "SexyMap", settings = { "SexyMap2DB" } },
	{ title = "Speedy AutoLoot", folder = "SpeedyAutoLoot", settings = { "SpeedyAutoLootDB" } },
	{ title = "Syndicator", folder = "Syndicator", settings = { "SYNDICATOR_CONFIG" } },
	{ title = "WIM", folder = "WIM", settings = { "WIM3_Data" } },
}

-- Installiert UND aktiviert (für den Installer)
function FUI:IsSupportedAddonLoaded(entry)
	return C_AddOns.IsAddOnLoaded(entry.folder)
end

function FUI:GetSupportedAddon(folder)
	for _, entry in ipairs(self.supportedAddons) do
		if entry.folder == folder then return entry end
	end
end
