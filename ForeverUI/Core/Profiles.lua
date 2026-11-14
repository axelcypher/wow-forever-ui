local _, ns = ...
local FUI = ns.FUI
local L = FUI.L

--[[
	Profile für fremde Addons (BigWigs, Prat, ...).

	Die Suite liefert diese Addons NICHT mit. Ein Profil wird nur angewendet, wenn
	das Addon installiert und geladen ist, und zwar über die Import-Schnittstelle
	des jeweiligen Addons. Jedes Addon bekommt eine eigene Datei unter
	Profiles/Addons/ und meldet sich hier an:

		FUI:RegisterAddonProfile({
			key = "BigWigs",        -- eindeutiger Schlüssel
			title = "BigWigs",      -- Anzeigename
			addon = "BigWigs",      -- Ordnername für C_AddOns.IsAddOnLoaded (Standard: key)
			isAvailable = nil,      -- optional: eigene Prüfung statt IsAddOnLoaded
			apply = function(profileName, finish)
				-- Profil einspielen. Rückgabe:
				--   true                fertig
				--   false, grund        fehlgeschlagen
				--   "pending"           Ergebnis kommt später über finish(ok, grund),
				--                       z. B. wenn das Addon selbst nachfragt
			end,
		})
]]

FUI.addonProfiles = {}
local registrationOrder = {}

function FUI:RegisterAddonProfile(def)
	assert(type(def) == "table" and type(def.key) == "string", "RegisterAddonProfile: key fehlt")
	assert(type(def.apply) == "function", "RegisterAddonProfile: apply fehlt")
	def.title = def.title or def.key
	def.addon = def.addon or def.key

	if not self.addonProfiles[def.key] then
		table.insert(registrationOrder, def.key)
	end
	self.addonProfiles[def.key] = def
end

-- Läuft die Profile in der Reihenfolge ihrer Anmeldung ab
function FUI:IterateAddonProfiles()
	local i = 0
	return function()
		i = i + 1
		local key = registrationOrder[i]
		if key then
			return key, self.addonProfiles[key]
		end
	end
end

-- Name, unter dem die Profile in den fremden Addons angelegt werden
function FUI:GetProfileName()
	return "ForeverUI " .. self.version
end

function FUI:IsAddonProfileAvailable(def)
	if def.isAvailable then
		return def.isAvailable() and true or false
	end
	return C_AddOns.IsAddOnLoaded(def.addon)
end

-- false, wenn für das Addon noch kein Profil hinterlegt ist (Vorlage ohne Exportstring)
function FUI:IsAddonProfileReady(def)
	if def.isReady then
		return def.isReady() and true or false
	end
	return true
end

function FUI:ReportAddonProfileResult(def, applied, reason)
	if applied then
		self.db.global.appliedProfiles[def.key] = self.version
		self:Print(L["%s profile applied."]:format(def.title))
	else
		self:Print(L["%s profile could not be applied: %s"]:format(def.title, tostring(reason)))
	end
	self:SendMessage(self.MSG_PROFILE_APPLIED, def.key, applied and true or false)
end

-- Gibt true zurück, wenn das Profil angewendet wurde oder auf eine Rückfrage wartet.
function FUI:ApplyAddonProfile(key)
	local def = self.addonProfiles[key]
	if not def then return false end

	if InCombatLockdown() then
		self:Print(L["Not available in combat."])
		return false
	end
	if not self:IsAddonProfileAvailable(def) then
		self:Print(L["%s is not installed or enabled."]:format(def.title))
		return false
	end

	local reported = false
	local function finish(applied, reason)
		if reported then return end
		reported = true
		self:ReportAddonProfileResult(def, applied, reason)
	end

	local ok, applied, reason = pcall(def.apply, self:GetProfileName(), finish)
	if not ok then
		applied, reason = false, applied
	end
	if applied == "pending" then
		return true
	end
	finish(applied, reason)
	return applied and true or false
end

-- Wendet alle Profile an, deren Addon installiert ist. Fehlende Addons werden übersprungen.
function FUI:ApplyAllAddonProfiles()
	if InCombatLockdown() then
		self:Print(L["Not available in combat."])
		return
	end
	for key, def in self:IterateAddonProfiles() do
		-- Vorlagen ohne hinterlegtes Profil still überspringen
		if self:IsAddonProfileAvailable(def) and self:IsAddonProfileReady(def) then
			self:ApplyAddonProfile(key)
		end
	end
end
