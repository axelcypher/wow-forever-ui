local addonName = ...
local FUI = _G.ForeverUI
local L = FUI.L
local Snapshot = FUI.Snapshot

--[[
	Admin-Addon: legt die Voreinstellung der Suite fest. Nur für den Suite-Autor, wird
	nicht ausgeliefert (.pkgmeta ignoriert diesen Ordner).

	Ablauf:
	1. Im Spiel alles einstellen: Suite-Optionen und Positionen der Suite-Elemente,
	   Blizzard-Elemente im Edit Mode, Fenster und Optionen der fremden Addons.
	2. /fuiadmin -> "Erfassen und neu laden". Die Voreinstellung landet in den
	   SavedVariables dieses Addons (ForeverUIAdminPreset).
	3. tools/import-preset.ps1 schreibt sie nach ForeverUI/Presets/Default.lua.
	4. Spieler übernehmen sie im Installer der Suite.
]]

local APP = "ForeverUIAdmin"
local TITLE = "Forever UI - Admin"

local function DB()
	ForeverUIAdminDB = ForeverUIAdminDB or {}
	local db = ForeverUIAdminDB
	if db.includeSuite == nil then db.includeSuite = true end
	if db.includeEditMode == nil then db.includeEditMode = true end
	db.addons = db.addons or {}
	return db
end

local function IsAddonIncluded(entry)
	local value = DB().addons[entry.folder]
	if value == nil then return entry.settings ~= nil end
	return value
end

-- Welche gespeicherten Daten eines Addons erfasst werden und wie
local function DescribeAddon(entry)
	if not entry.settings then
		return L["This addon has no settings to capture."]
	end
	local lines = {}
	for _, name in ipairs(entry.settings) do
		local kind = Snapshot.FindAceDB(_G[name]) and L["profile"] or L["saved variables"]
		table.insert(lines, ("%s (%s)"):format(name, kind))
	end
	return table.concat(lines, "\n")
end

local function Capture()
	local db = DB()
	local preset = {
		version = date("%Y-%m-%d %H:%M"),
		suiteVersion = FUI.version,
		addons = {},
	}
	if db.includeSuite then
		preset.suite = Snapshot.CaptureSuite()
	end
	if db.includeEditMode then
		preset.editMode = Snapshot.CaptureEditMode()
	end
	for _, entry in ipairs(FUI.supportedAddons) do
		if entry.settings and IsAddonIncluded(entry) then
			local ok, data = pcall(Snapshot.CaptureAddon, entry)
			if ok and data then
				preset.addons[entry.folder] = data
			elseif not ok then
				geterrorhandler()(data)
			end
		end
	end
	ForeverUIAdminPreset = preset
	FUI:Print(L["Preset captured. Reload the UI to save it, then run tools/import-preset.ps1."])
end

local function PresetSummary()
	local preset = ForeverUIAdminPreset
	if type(preset) ~= "table" then
		return L["Nothing captured yet."]
	end
	local addonNames = {}
	for _, data in pairs(preset.addons or {}) do
		table.insert(addonNames, data.title)
	end
	table.sort(addonNames)
	local lines = {
		L["Last captured: %s"]:format(preset.version or "?"),
		L["Suite: %s"]:format(preset.suite and YES or NO),
		L["Edit Mode layout: %s"]:format(preset.editMode and (preset.editMode.name or YES) or NO),
		L["Addons (%d): %s"]:format(#addonNames, #addonNames > 0 and table.concat(addonNames, ", ") or "-"),
	}
	return table.concat(lines, "\n")
end

local function GetOptions()
	local db = DB()

	local addonArgs = {
		info = {
			type = "description",
			order = 0,
			name = L["Only settings are captured. Large data such as prices, bag contents, chat history, error lists or own notes stays out."],
		},
	}
	for index, entry in ipairs(FUI.supportedAddons) do
		local installed = C_AddOns.IsAddOnLoaded(entry.folder)
		addonArgs[entry.folder] = {
			type = "toggle",
			order = index,
			width = "full",
			name = installed and entry.title or (entry.title .. " |cff999999(" .. L["addon not installed"] .. ")|r"),
			desc = DescribeAddon(entry),
			disabled = not installed or not entry.settings,
			get = function() return IsAddonIncluded(entry) end,
			set = function(_, value) db.addons[entry.folder] = value end,
		}
	end

	local bars = FUI:GetModule("Bars", true)

	return {
		type = "group",
		name = TITLE,
		args = {
			overview = {
				type = "group",
				order = 1,
				name = L["Overview"],
				args = {
					workflow = {
						type = "description",
						order = 1,
						name = L["ADMIN_WORKFLOW"],
					},
					statusHeader = { type = "header", order = 2, name = L["Current preset"] },
					status = {
						type = "description",
						order = 3,
						name = PresetSummary,
					},
					capture = {
						type = "execute",
						order = 4,
						name = L["Capture now"],
						func = Capture,
					},
					captureReload = {
						type = "execute",
						order = 5,
						name = L["Capture and reload"],
						desc = L["WoW only writes saved variables when the UI reloads or you log out."],
						func = function()
							Capture()
							ReloadUI()
						end,
					},
				},
			},
			suite = {
				type = "group",
				order = 2,
				name = L["Suite"],
				args = {
					include = {
						type = "toggle",
						order = 1,
						width = "full",
						name = L["Capture the suite settings"],
						desc = L["The active suite profile with all modules, including the positions of the suite elements."],
						get = function() return db.includeSuite end,
						set = function(_, value) db.includeSuite = value end,
					},
					profile = {
						type = "description",
						order = 2,
						name = function() return L["Active profile: %s"]:format(FUI.db:GetCurrentProfile()) end,
					},
					openOptions = {
						type = "execute",
						order = 3,
						name = L["Open options"],
						func = function() FUI:OpenOptions() end,
					},
					visibility = {
						type = "execute",
						order = 4,
						name = L["Set up visibility"],
						func = function() FUI:OpenOptions("module_Fader") end,
					},
					moveBars = {
						type = "execute",
						order = 5,
						name = function()
							return (bars and bars:IsMoving()) and L["Lock bars"] or L["Move bars"]
						end,
						hidden = function() return not (bars and bars:IsEnabled()) end,
						func = function() bars:SetMoving(not bars:IsMoving()) end,
					},
				},
			},
			editMode = {
				type = "group",
				order = 3,
				name = L["Blizzard layout"],
				args = {
					include = {
						type = "toggle",
						order = 1,
						width = "full",
						name = L["Capture the Edit Mode layout"],
						get = function() return db.includeEditMode end,
						set = function(_, value) db.includeEditMode = value end,
					},
					active = {
						type = "description",
						order = 2,
						name = function()
							return L["Active layout: %s"]:format(Snapshot.GetActiveLayoutName() or "?")
						end,
					},
					howto = {
						type = "description",
						order = 3,
						name = L["ADMIN_EDITMODE_HOWTO"],
					},
				},
			},
			addons = {
				type = "group",
				order = 4,
				name = L["Addons"],
				args = addonArgs,
			},
		},
	}
end

local function Open()
	FUI.UI:OpenConfig(APP, TITLE, GetOptions)
end

SLASH_FOREVERUIADMIN1 = "/fuiadmin"
SlashCmdList.FOREVERUIADMIN = Open

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(self, _, name)
	if name ~= addonName then return end
	DB()
	self:UnregisterEvent("ADDON_LOADED")
end)
