local _, ns = ...
local FUI = ns.FUI
local L = FUI.L

--[[
	Voreinstellungen der Suite.

	Das Admin-Addon (ForeverUI_Admin, wird nicht ausgeliefert) erfasst im Spiel:
	- suite:    das aktuelle Profil der Suite inkl. aller Modul-Namespaces (u. a. Positionen)
	- editMode: das aktive Edit-Mode-Layout als Text (Positionen der Blizzard-Elemente)
	- addons:   Einstellungen fremder Addons (siehe settings in Core/AddonList.lua)

	tools/import-preset.ps1 schreibt das Ergebnis nach Presets/Default.lua, das
	FUI:RegisterPreset aufruft. Der Installer spielt die Voreinstellung bei Spielern ein.

	Fremde Addons:
	- AceDB-Datenbanken (z. B. Prat, BigWigs, Masque): als Profil "Forever UI" angelegt
	  und aktiviert; andere Profile des Spielers bleiben erhalten.
	- Sonstige SavedVariables: Inhalt wird in der bestehenden Tabelle ersetzt.
	Beides wirkt vollständig erst nach einem Neuladen der UI.
]]

local PROFILE_NAME = "Forever UI"
FUI.PRESET_PROFILE_NAME = PROFILE_NAME

local Snapshot = {}
FUI.Snapshot = Snapshot

-- Kopiert Daten ohne Funktionen/Frames; Metatabellen (AceDB-Standardwerte) fallen weg
local function DeepCopy(value, seen)
	local kind = type(value)
	if kind ~= "table" then
		if kind == "function" or kind == "userdata" or kind == "thread" then return nil end
		return value
	end
	seen = seen or {}
	if seen[value] then return nil end
	seen[value] = true
	local copy = {}
	for key, item in pairs(value) do
		local keyType = type(key)
		if keyType == "string" or keyType == "number" or keyType == "boolean" then
			copy[key] = DeepCopy(item, seen)
		end
	end
	seen[value] = nil
	return copy
end
Snapshot.DeepCopy = DeepCopy

local function CopyInto(target, source)
	for key, value in pairs(source) do
		if type(value) == "table" then
			target[key] = DeepCopy(value)
		else
			target[key] = value
		end
	end
end

-- AceDB-Datenbank zu einer SavedVariables-Tabelle finden
local function FindAceDB(savedVariable)
	local AceDB = LibStub("AceDB-3.0", true)
	if not AceDB or type(savedVariable) ~= "table" then return nil end
	for db in pairs(AceDB.db_registry or {}) do
		if db.sv == savedVariable and not db.parent then
			return db
		end
	end
end
Snapshot.FindAceDB = FindAceDB

-- --- Suite -----------------------------------------------------------------------

function Snapshot.CaptureSuite()
	local sv = _G.ForeverUIDB
	local key = FUI.db:GetCurrentProfile()
	local data = { profile = DeepCopy(sv.profiles and sv.profiles[key] or {}), namespaces = {} }
	for name, namespace in pairs(sv.namespaces or {}) do
		if namespace.profiles and namespace.profiles[key] then
			data.namespaces[name] = DeepCopy(namespace.profiles[key])
		end
	end
	return data
end

function Snapshot.ApplySuite(data)
	FUI.db:ResetProfile(nil, true)
	CopyInto(FUI.db.profile, data.profile or {})
	local key = FUI.db:GetCurrentProfile()
	for name, values in pairs(data.namespaces or {}) do
		local namespace = FUI.db:GetNamespace(name, true)
		if namespace then
			namespace:ResetProfile(nil, true)
			CopyInto(namespace.profile, values)
		else
			-- Modul nicht geladen: direkt in die SavedVariables schreiben. Kein RegisterNamespace,
			-- sonst scheitert das Modul später an einem schon vorhandenen Namespace.
			local sv = _G.ForeverUIDB
			sv.namespaces = sv.namespaces or {}
			sv.namespaces[name] = sv.namespaces[name] or {}
			sv.namespaces[name].profiles = sv.namespaces[name].profiles or {}
			sv.namespaces[name].profiles[key] = DeepCopy(values)
		end
	end
	return true
end

-- --- Edit Mode -------------------------------------------------------------------

local function CountPresetLayouts()
	local count = 0
	for _ in pairs(Enum.EditModePresetLayouts or {}) do count = count + 1 end
	return count
end

function Snapshot.CaptureEditMode()
	if not (EditModeManagerFrame and EditModeManagerFrame.GetActiveLayoutInfo) then return nil end
	local info = EditModeManagerFrame:GetActiveLayoutInfo()
	if not info then return nil end
	return {
		name = info.layoutName,
		layout = C_EditMode.ConvertLayoutInfoToString(info),
	}
end

function Snapshot.GetActiveLayoutName()
	if not (EditModeManagerFrame and EditModeManagerFrame.GetActiveLayoutInfo) then return nil end
	local info = EditModeManagerFrame:GetActiveLayoutInfo()
	return info and info.layoutName
end

-- Legt das Layout als Konto-Layout "Forever UI" an (ersetzt ein gleichnamiges) und aktiviert es
function Snapshot.ApplyEditMode(data)
	if InCombatLockdown() then return false, L["Not available in combat."] end
	local info = C_EditMode.ConvertStringToLayoutInfo(data.layout)
	if not info then return false, L["Invalid Edit Mode layout."] end
	info.layoutName = PROFILE_NAME
	info.layoutType = Enum.EditModeLayoutType.Account

	local layouts = C_EditMode.GetLayouts()
	for index = #layouts.layouts, 1, -1 do
		if layouts.layouts[index].layoutName == PROFILE_NAME then
			table.remove(layouts.layouts, index)
		end
	end
	table.insert(layouts.layouts, info)
	layouts.activeLayout = CountPresetLayouts() + #layouts.layouts
	C_EditMode.SaveLayouts(layouts)
	return true
end

-- --- Fremde Addons ---------------------------------------------------------------

function Snapshot.CaptureAddon(entry)
	if not entry.settings or not C_AddOns.IsAddOnLoaded(entry.folder) then return nil end
	local vars = {}
	for _, name in ipairs(entry.settings) do
		local savedVariable = _G[name]
		local db = FindAceDB(savedVariable)
		if db then
			local key = db:GetCurrentProfile()
			local data = { kind = "acedb", profile = DeepCopy(db.sv.profiles and db.sv.profiles[key] or {}), namespaces = {} }
			for namespaceName, namespace in pairs(db.sv.namespaces or {}) do
				if namespace.profiles and namespace.profiles[key] then
					data.namespaces[namespaceName] = DeepCopy(namespace.profiles[key])
				end
			end
			vars[name] = data
		elseif savedVariable ~= nil then
			vars[name] = { kind = "raw", data = DeepCopy(savedVariable) }
		end
	end
	if next(vars) == nil then return nil end
	return { title = entry.title, vars = vars }
end

function Snapshot.ApplyAddon(folder, data)
	if not C_AddOns.IsAddOnLoaded(folder) then return false end
	for name, item in pairs(data.vars or {}) do
		if item.kind == "acedb" then
			local db = FindAceDB(_G[name])
			if db then
				db.sv.profiles = db.sv.profiles or {}
				db.sv.profiles[PROFILE_NAME] = DeepCopy(item.profile)
				for namespaceName, values in pairs(item.namespaces or {}) do
					db.sv.namespaces = db.sv.namespaces or {}
					db.sv.namespaces[namespaceName] = db.sv.namespaces[namespaceName] or {}
					local namespace = db.sv.namespaces[namespaceName]
					namespace.profiles = namespace.profiles or {}
					namespace.profiles[PROFILE_NAME] = DeepCopy(values)
				end
				db:SetProfile(PROFILE_NAME)
			end
		elseif item.kind == "raw" then
			local target = _G[name]
			if type(target) == "table" and type(item.data) == "table" then
				-- In der bestehenden Tabelle ersetzen, damit Verweise des Addons gültig bleiben
				wipe(target)
				CopyInto(target, item.data)
			else
				_G[name] = DeepCopy(item.data)
			end
		end
	end
	return true
end

-- --- Registrieren und anwenden ---------------------------------------------------

function FUI:RegisterPreset(preset)
	self.preset = preset
end

function FUI:HasPreset()
	return type(self.preset) == "table"
end

-- Wendet alle Teile der Voreinstellung an; danach ist ein Neuladen nötig
function FUI:ApplyPreset()
	if not self:HasPreset() then return false end
	if InCombatLockdown() then
		self:Print(L["Not available in combat."])
		return false
	end
	local preset = self.preset
	if preset.suite then
		Snapshot.ApplySuite(preset.suite)
		self:Print(L["Suite settings applied."])
	end
	if preset.editMode and preset.editMode.layout then
		local ok, reason = Snapshot.ApplyEditMode(preset.editMode)
		self:Print(ok and L["Edit Mode layout applied."] or (L["Edit Mode layout could not be applied: %s"]):format(tostring(reason)))
	end
	for folder, data in pairs(preset.addons or {}) do
		local ok = pcall(Snapshot.ApplyAddon, folder, data)
		if ok and C_AddOns.IsAddOnLoaded(folder) then
			self:Print(L["%s settings applied."]:format(data.title or folder))
		end
	end
	self.db.global.presetApplied = preset.version or true
	return true
end
