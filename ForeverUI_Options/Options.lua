local FUI = _G.ForeverUI
local L = FUI.L

-- Die Optionen sind AceConfig-Tabellen; gezeichnet werden sie vom Kern im Blizzard-Stil
-- (ForeverUI/UI/ConfigWindow.lua), nicht von AceConfigDialog.
local AceConfigRegistry = LibStub("AceConfigRegistry-3.0")
local AceDBOptions = LibStub("AceDBOptions-3.0")

local APP = "ForeverUI"

-- Profilverwaltung der Suite (AceDB), einmal erzeugt
local dbProfilesOptions = AceDBOptions:GetOptionsTable(FUI.db)
dbProfilesOptions.order = 100

local function ModuleArgs()
	local args = {}
	local order = 0
	for name, module in FUI:IterateModules() do
		order = order + 1
		args[name] = {
			type = "toggle",
			order = order,
			width = "normal", -- zwei Module je Zeile
			name = module.title or name,
			desc = module.description,
			get = function() return FUI:IsModuleEnabledInProfile(name) end,
			set = function(_, value) FUI:SetModuleEnabled(name, value) end,
		}
	end
	if order == 0 then
		args.none = { type = "description", name = L["No modules loaded."] }
	end
	return args
end

local function AddonProfileArgs()
	local args = {
		installer = {
			type = "execute",
			order = 0,
			name = L["Open installer"],
			func = function() FUI:ShowInstaller() end,
		},
	}
	local order = 0
	for key, def in FUI:IterateAddonProfiles() do
		order = order + 1
		args[key] = {
			type = "group",
			inline = true,
			order = order,
			name = def.title,
			args = {
				status = {
					type = "description",
					order = 1,
					width = "normal", -- [Status][Anwenden] in einer Zeile
					name = function()
						if not FUI:IsAddonProfileAvailable(def) then
							return L["Not installed"]
						end
						if not FUI:IsAddonProfileReady(def) then
							return L["No profile string stored yet."]
						end
						local applied = FUI.db.global.appliedProfiles[key]
						return applied and L["Applied (%s)"]:format(applied) or L["Ready"]
					end,
				},
				apply = {
					type = "execute",
					order = 2,
					name = L["Apply"],
					disabled = function()
						return not (FUI:IsAddonProfileAvailable(def) and FUI:IsAddonProfileReady(def))
					end,
					func = function() FUI:ApplyAddonProfile(key) end,
				},
			},
		}
	end
	return args
end

-- Module mit eigener GetOptions()-Funktion bekommen einen eigenen Reiter "module_<Name>"
local function AddModuleTabs(args)
	local order = 10
	for name, module in FUI:IterateModules() do
		if type(module.GetOptions) == "function" then
			order = order + 1
			local ok, group = pcall(module.GetOptions, module)
			if ok and type(group) == "table" then
				group.order = order
				group.name = group.name or module.title or name
				group.disabled = function() return not module:IsEnabled() end
				args["module_" .. name] = group
			elseif not ok then
				geterrorhandler()(group)
			end
		end
	end
end

-- Als Funktion registriert, damit Module und Profile aus später geladenen
-- Suite-Addons beim nächsten Öffnen automatisch auftauchen.
local function GetOptions()
	local options = {
		type = "group",
		name = "Forever UI",
		childGroups = "tab",
		args = {
			general = {
				type = "group",
				order = 1,
				name = L["General"],
				args = {
					version = {
						type = "description",
						order = 1,
						name = L["Version: %s"]:format(FUI.version),
					},
					modules = {
						type = "group",
						inline = true,
						order = 2,
						name = L["Modules"],
						args = ModuleArgs(),
					},
				},
			},
			addonProfiles = {
				type = "group",
				order = 2,
				name = L["Addon profiles"],
				args = AddonProfileArgs(),
			},
			profiles = dbProfilesOptions,
		},
	}
	AddModuleTabs(options.args)
	return options
end

-- Wird vom Kern über FUI:OpenOptions() aufgerufen; ... wählt optional eine Seite,
-- z. B. FUI:ShowOptions("module_Fader", "rule_r1")
function FUI:ShowOptions(...)
	FUI.UI:OpenConfig(APP, "Forever UI", GetOptions, ...)
end

function FUI:CloseOptions()
	FUI.UI:CloseConfig(APP)
end

-- Offenes Fenster aktualisieren, wenn ein Profil angewendet wurde
local events = LibStub("AceEvent-3.0"):Embed({})
events:RegisterMessage(FUI.MSG_PROFILE_APPLIED, function()
	AceConfigRegistry:NotifyChange(APP)
end)
