local addonName, ns = ...
local FUI = ns.FUI
local L = FUI.L

-- Exportstring aus BigWigs (Optionen > Profile > Exportieren).
-- Leer heißt: noch kein Profil hinterlegt, der Installer meldet das nur.
local IMPORT_STRING = ""

FUI:RegisterAddonProfile({
	key = "BigWigs",
	title = "BigWigs",
	addon = "BigWigs",
	-- BigWigsAPI stellt der BigWigs-Loader bereit; der Boss-Kern selbst lädt erst bei Bedarf.
	isAvailable = function()
		return _G.BigWigsAPI ~= nil
	end,
	isReady = function()
		return IMPORT_STRING ~= ""
	end,
	apply = function(profileName, finish)
		if IMPORT_STRING == "" then
			return false, L["No profile string stored yet."]
		end
		-- BigWigs fragt den Spieler selbst, ob er das Profil übernehmen will.
		_G.BigWigsAPI.RegisterProfile(addonName, IMPORT_STRING, profileName, function(accepted)
			finish(accepted, not accepted and L["Declined in the BigWigs dialog."] or nil)
		end)
		return "pending"
	end,
})
