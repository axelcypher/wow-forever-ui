local _, ns = ...
local FUI = ns.FUI

--[[
	Addons, mit denen Forever UI zusammenarbeitet.

	Die Suite liefert sie nicht selbst aus. Der Installer zeigt, welche davon
	installiert sind; Profile (Profiles/Addons/) und Skins (ForeverUI_Skins)
	greifen nur bei installierten Addons.

	folder = Ordnername unter Interface\AddOns (für C_AddOns.IsAddOnLoaded).
	Einträge mit "TODO: Ordnername prüfen" sind noch nicht am echten Addon bestätigt.
]]
FUI.supportedAddons = {
	{ title = "Auctionator", folder = "Auctionator" },
	{ title = "Baganator", folder = "Baganator" },
	{ title = "BigWigs", folder = "BigWigs" },
	{ title = "BugGrabber", folder = "!BugGrabber" },
	{ title = "BugSack", folder = "BugSack" },
	{ title = "DungeonJournal", folder = "ForeverDungeonJournal" },
	{ title = "DynamicCam", folder = "DynamicCam" },
	{ title = "GlowingBars", folder = "GlowingBars" }, -- TODO: Ordnername prüfen
	{ title = "HandyNotes", folder = "HandyNotes" },
	{ title = "HealKit: Healing Frames", folder = "HealKit" }, -- TODO: Ordnername prüfen
	{ title = "Immersion", folder = "Immersion" },
	{ title = "LittleWigs", folder = "LittleWigs" },
	{ title = "LittleWigs Forever", folder = "LittleWigs_Forever" }, -- steckt in der LittleWigs-Zip
	{ title = "Masque", folder = "Masque" },
	{ title = "MinimapButtonButton", folder = "MinimapButtonButton" },
	{ title = "Prat 3.0", folder = "Prat-3.0" },
	{ title = "Scrap", folder = "Scrap" },
	{ title = "SexyMap", folder = "SexyMap" },
	{ title = "Speedy AutoLoot", folder = "SpeedyAutoLoot" },
	{ title = "Syndicator", folder = "Syndicator" },
	{ title = "WIM", folder = "WIM" },
}

-- Installiert UND aktiviert (für den Installer)
function FUI:IsSupportedAddonLoaded(entry)
	return C_AddOns.IsAddOnLoaded(entry.folder)
end
