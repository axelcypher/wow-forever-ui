local _, ns = ...
local FUI = ns.FUI

--[[
	Module der Suite. Jedes Suite-Addon (z. B. ForeverUI_Skins) legt sein Modul so an:

		local Skins = ForeverUI:NewSuiteModule("Skins", "AceEvent-3.0")
		Skins.title = "Skins"            -- Anzeigename in den Optionen
		Skins.description = "..."        -- Tooltip in den Optionen

	Ob ein Modul läuft, steht im aktiven Profil unter db.profile.modules[name].
	Die Suite-Addons laden nach dem Kern (## Dependencies: ForeverUI), daher ist
	FUI.db hier normalerweise schon vorhanden.
]]
function FUI:NewSuiteModule(name, ...)
	local module = self:NewModule(name, ...)
	if self.db then
		module:SetEnabledState(self.db.profile.modules[name])
	end
	return module
end

function FUI:IsModuleEnabledInProfile(name)
	return self.db.profile.modules[name]
end

function FUI:SetModuleEnabled(name, enabled)
	self.db.profile.modules[name] = enabled
	local module = self:GetModule(name, true)
	if not module then return end
	if enabled then
		module:Enable()
	else
		module:Disable()
	end
end

-- Beim Start: Zustand für Module setzen, die schon vor der Datenbank existierten
function FUI:ApplyModuleStates()
	for name, module in self:IterateModules() do
		module:SetEnabledState(self.db.profile.modules[name])
	end
end

-- Nach einem Profilwechsel: Module an das neue Profil anpassen
function FUI:RefreshModules()
	for name, module in self:IterateModules() do
		if self.db.profile.modules[name] then
			module:Enable()
		else
			module:Disable()
		end
	end
end
