local addonName, ns = ...

-- Das Kern-Addon. Die anderen Addons der Suite greifen über _G.ForeverUI darauf zu.
local FUI = LibStub("AceAddon-3.0"):NewAddon(addonName, "AceConsole-3.0", "AceEvent-3.0")
ns.FUI = FUI
_G.ForeverUI = FUI

FUI.L = LibStub("AceLocale-3.0"):GetLocale(addonName)

-- Aus dem Quellcode gestartet steht hier noch der Platzhalter des Packagers.
local version = C_AddOns.GetAddOnMetadata(addonName, "Version") or ""
if version == "" or version:find("@", 1, true) then
	version = "dev"
end
FUI.version = version

FUI.OPTIONS_ADDON = "ForeverUI_Options"

-- Nachricht an andere Teile der Suite, wenn ein Addon-Profil angewendet wurde
FUI.MSG_PROFILE_APPLIED = "FOREVERUI_PROFILE_APPLIED"
