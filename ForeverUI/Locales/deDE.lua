local addonName = ...
local L = LibStub("AceLocale-3.0"):NewLocale(addonName, "deDE")
if not L then return end

-- Kern
L["Welcome to Forever UI! Type %s to open the installer."] = "Willkommen bei Forever UI! Mit %s öffnest du den Installer."
L["Commands:"] = "Befehle:"
L["%s - open the options"] = "%s - Optionen öffnen"
L["%s - open the installer"] = "%s - Installer öffnen"
L["Options could not be loaded: %s"] = "Optionen konnten nicht geladen werden: %s"
L["Open options"] = "Optionen öffnen"
L["Version: %s"] = "Version: %s"

-- Addon-Profile
L["Not available in combat."] = "Im Kampf nicht möglich."
L["%s is not installed or enabled."] = "%s ist nicht installiert oder nicht aktiviert."
L["%s profile applied."] = "Profil für %s übernommen."
L["%s profile could not be applied: %s"] = "Profil für %s konnte nicht übernommen werden: %s"
L["No profile string stored yet."] = "Noch kein Profil hinterlegt."
L["Declined in the BigWigs dialog."] = "Im BigWigs-Dialog abgelehnt."

-- Installer
L["Installer"] = "Installer"
L["Applies Forever UI profiles to the supported addons you have installed. Missing addons are skipped."] = "Überträgt die Forever-UI-Profile auf die unterstützten Addons, die du installiert hast. Fehlende Addons werden übersprungen."
L["Apply"] = "Übernehmen"
L["Apply all"] = "Alle übernehmen"
L["Reload UI"] = "UI neu laden"
L["Finish"] = "Fertig"
L["Not installed"] = "Nicht installiert"
L["Applied (%s)"] = "Übernommen (%s)"
L["Ready"] = "Bereit"
L["Supported addons (%d of %d installed)"] = "Unterstützte Addons (%d von %d installiert)"

-- Optionen (ForeverUI_Options)
L["General"] = "Allgemein"
L["Modules"] = "Module"
L["Addon profiles"] = "Addon-Profile"
L["Open installer"] = "Installer öffnen"
L["No modules loaded."] = "Keine Module geladen."

-- Skins (ForeverUI_Skins)
L["Skins"] = "Skins"
L["Adjusts the look of other addons. Turning it off takes effect after a reload."] = "Passt das Aussehen anderer Addons an. Ausschalten wirkt erst nach einem Neuladen."
