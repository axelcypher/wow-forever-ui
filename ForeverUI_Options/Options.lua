local FUI = _G.ForeverUI
local L = FUI.L

local AceConfig = LibStub("AceConfig-3.0")
local AceConfigDialog = LibStub("AceConfigDialog-3.0")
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
			width = "full",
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
					width = "double",
					name = function()
						if not FUI:IsAddonProfileAvailable(def) then
							return L["Not installed"]
						end
						local applied = FUI.db.global.appliedProfiles[key]
						return applied and L["Applied (%s)"]:format(applied) or L["Ready"]
					end,
				},
				apply = {
					type = "execute",
					order = 2,
					name = L["Apply"],
					disabled = function() return not FUI:IsAddonProfileAvailable(def) end,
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

AceConfig:RegisterOptionsTable(APP, GetOptions)
AceConfigDialog:SetDefaultSize(APP, 700, 520)

-- Wird vom Kern über FUI:OpenOptions() aufgerufen
function FUI:ShowOptions()
	AceConfigDialog:Open(APP)
end

-- Offenes Fenster aktualisieren, wenn ein Profil angewendet wurde
local events = LibStub("AceEvent-3.0"):Embed({})
events:RegisterMessage(FUI.MSG_PROFILE_APPLIED, function()
	AceConfigRegistry:NotifyChange(APP)
end)
