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

---------------------------------------------------------------------------
-- Profil duplizieren
---------------------------------------------------------------------------

local function Trim(text)
	return (tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function ProfileExists(name)
	for _, existing in ipairs(FUI.db:GetProfiles()) do
		if existing == name then return true end
	end
	return false
end

-- Grund, warum ein Name nicht geht (nil = Name ist in Ordnung)
local function NameProblem(name)
	if name == "" then
		return L["Enter a name for the new profile."]
	elseif ProfileExists(name) then
		return L["A profile with this name already exists."]
	end
end

-- Vorschlag "<aktuell> (Kopie)", bei Bedarf "<aktuell> (Kopie 2)", "(Kopie 3)" ...
local function SuggestName(current)
	local name = L["%s (copy)"]:format(current)
	local n = 1
	while ProfileExists(name) do
		n = n + 1
		name = L["%s (copy %d)"]:format(current, n)
	end
	return name
end

-- Neuere Clients (GameDialog) haben Zugriffsmethoden, ältere nur Felder
local function DialogEditBox(dialog)
	return dialog.GetEditBox and dialog:GetEditBox() or dialog.editBox
end

local function DialogButton1(dialog)
	return dialog.GetButton1 and dialog:GetButton1() or dialog.button1
end

local function SetDialogText(dialog, text)
	if dialog.GetTextFontString and dialog.SetText then
		dialog:SetText(text)
		if dialog.Resize then dialog:Resize() end
	elseif dialog.text then
		dialog.text:SetText(text)
		if StaticPopup_Resize then StaticPopup_Resize(dialog, dialog.which) end
	end
end

-- Knopf "Annehmen" nur bei gültigem Namen; sonst den Grund unter dem Titel zeigen
local function ValidateDialog(dialog, data)
	local editBox = DialogEditBox(dialog)
	local problem = editBox and NameProblem(Trim(editBox:GetText()))
	local button1 = DialogButton1(dialog)
	if button1 then button1:SetEnabled(editBox ~= nil and problem == nil) end
	if data and data.problem ~= problem then
		data.problem = problem
		SetDialogText(dialog, problem and (data.text .. "\n|cffff2020" .. problem .. "|r") or data.text)
	end
end

local function DeepCopy(source)
	local copy = {}
	for key, value in pairs(source) do
		copy[key] = type(value) == "table" and DeepCopy(value) or value
	end
	return copy
end

-- Kopiert die gespeicherten Tabellen eines Profils unter einen neuen Namen, wie
-- AceDB:CopyProfile, aber ohne das aktive Profil zu wechseln. Die SavedVariables der
-- Namespaces liegen in sv.namespaces[name]; geladene Namespaces (db.children) nutzen
-- genau diese Tabelle als ihr sv, daher deckt eine Schleife geladene und nicht geladene ab.
-- Hat das alte Profil (noch) keine Tabelle, bleibt die neue leer: SetProfile legt sie
-- dann mit den Voreinstellungen an.
local function CopyStoredProfile(oldName, newName)
	local sv = FUI.db.sv
	local profiles = sv.profiles
	if profiles and type(profiles[oldName]) == "table" then
		profiles[newName] = DeepCopy(profiles[oldName])
	end
	if sv.namespaces then
		for _, data in pairs(sv.namespaces) do
			if type(data) == "table" and data.profiles then
				local source = data.profiles[oldName]
				data.profiles[newName] = type(source) == "table" and DeepCopy(source) or nil
			end
		end
	end
end

local function DuplicateProfile(oldName, newName)
	if InCombatLockdown() then
		FUI:Print(L["Not available in combat."])
		return false
	end
	newName = Trim(newName)
	local problem = NameProblem(newName)
	if problem then
		FUI:Print(problem)
		return false
	end
	-- Erst die gespeicherten Daten kopieren, dann genau einmal wechseln. So feuert nur
	-- OnProfileChanged, und kein im alten Profil ausgeschaltetes Modul geht kurz an
	-- (SetProfile + CopyProfile würde zweimal mit erst leerem Profil auffrischen).
	CopyStoredProfile(oldName, newName)
	FUI.db:SetProfile(newName)
	AceConfigRegistry:NotifyChange(APP)
	FUI:Print(L["Profile \"%s\" created and activated."]:format(newName))
	return true
end

StaticPopupDialogs["FOREVERUI_DUPLICATE_PROFILE"] = {
	text = "%s",
	button1 = ACCEPT,
	button2 = CANCEL,
	hasEditBox = true,
	maxLetters = 64,
	OnShow = function(dialog, data)
		local editBox = DialogEditBox(dialog)
		if editBox then
			editBox:SetText(data.suggestion)
			editBox:HighlightText()
			editBox:SetFocus()
		end
		data.problem = nil
		ValidateDialog(dialog, data)
	end,
	OnAccept = function(dialog, data)
		local editBox = DialogEditBox(dialog)
		-- true lässt den Dialog offen, falls der Name doch nicht geht
		return not DuplicateProfile(data.oldName, editBox and editBox:GetText())
	end,
	EditBoxOnTextChanged = function(editBox, data)
		ValidateDialog(editBox:GetParent(), data)
	end,
	EditBoxOnEnterPressed = function(editBox)
		local button1 = DialogButton1(editBox:GetParent())
		if button1 and button1:IsEnabled() then
			button1:Click()
		end
	end,
	EditBoxOnEscapePressed = function(editBox)
		editBox:GetParent():Hide()
	end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	preferredIndex = 3,
}

local duplicateOption = {
	type = "execute",
	-- direkt hinter der Auswahl "Vorhandene Profile" (order 40, danach copydesc mit 50)
	order = 45,
	name = L["Duplicate"],
	desc = L["Copies the active profile with all module settings into a new profile and switches to it."],
	func = function()
		if InCombatLockdown() then
			FUI:Print(L["Not available in combat."])
			return
		end
		local current = FUI.db:GetCurrentProfile()
		local text = L["Duplicate profile \"%s\" as:"]:format(current)
		StaticPopup_Show("FOREVERUI_DUPLICATE_PROFILE", text, nil, {
			oldName = current,
			suggestion = SuggestName(current),
			text = text,
		})
	end,
}

-- Unsichtbarer Platzhalter neben "Neues Profil" (order 30): so beginnt "Vorhandene Profile"
-- (order 40) eine neue Zeile und "Duplizieren" steht direkt rechts daneben.
-- Niedriger als das Eingabefeld, macht die Zeile also nicht höher.
local chooseBreakOption = {
	type = "description",
	order = 35,
	width = "normal",
	name = "",
}

-- AceDBOptions verwendet dieselbe args-Tabelle für alle Addons, die die Bibliothek nutzen.
-- Darum eine flache Kopie der Gruppe mit eigenen args, statt die der Bibliothek zu ändern.
local function ProfileOptions()
	local group = {}
	for key, value in pairs(dbProfilesOptions) do
		group[key] = value
	end
	local args = {}
	for key, option in pairs(dbProfilesOptions.args) do
		args[key] = option
	end
	args.duplicate = duplicateOption
	args.chooseBreak = chooseBreakOption
	group.args = args
	return group
end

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
			profiles = ProfileOptions(),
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
