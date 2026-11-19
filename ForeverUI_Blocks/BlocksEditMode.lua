local _, ns = ...
local Blocks = ns.Blocks
local FUI = _G.ForeverUI
local L = FUI.L

--[[
	Edit-Mode-Dialog der Blöcke (über LibEditMode).

	Jeder Block-Frame ist bei FUI.Positions angemeldet ("Blocks.<id>"), dadurch hat er im
	Edit Mode schon eine Auswahl, den Koordinaten-Dialog und „Position zurücksetzen“. Diese
	Datei hängt die Einstellungen des Blocks an seinen Dialog:

		Spaltenabstand, Zeilenabstand
		„An Frame hängen“: Angehängt, Frame, Ankerpunkt, Punkt am Frame, horizontaler und
			vertikaler Versatz (-500 bis 500; siehe Attach.lua)
		je Mitglied ein ausklappbarer Abschnitt (zu Beginn eingeklappt):
			Ankerpunkt, Zeile, Spalte, horizontaler und vertikaler Versatz,
			Skalierung (nur eigene Elemente der Suite mit Skalierungs-Regler bei Positions)
		Schaltflächen: „Element hinzufügen (Maus)“, „An Frame hängen (Maus)“,
			„In Forever UI bearbeiten“

	Angehängte Blöcke behalten ihre Auswahl im Edit Mode: Ziehen (auch Koordinaten-Dialog und
	„Position zurücksetzen“) verschiebt den Versatz zum Frame, der Block bleibt angehängt.

	Alle Werte laufen über FUI.Blocks (SetBlockValue/SetMemberValue), also dieselben Daten
	wie in den Optionen; danach wird das Optionsfenster neu gezeichnet. Ändern die Optionen
	einen Wert, während der Dialog offen ist, frischt er sich im nächsten Frame auf.
	Entfernen lassen sich Mitglieder nur in den Optionen.

	LibEditMode kennt nur eine feste Liste je Frame. Ändern sich die Mitglieder (Nachricht
	FUI.MSG_BLOCKS_CHANGED, anderes Profil) oder wird ein Block-Frame neu angemeldet, wird die
	Liste neu gebaut und der Dialog im nächsten Frame aufgefrischt (nie direkt aus einem
	Regler heraus: LibEditMode baut dabei alle Regler neu auf, auch den gerade benutzten).
]]

local LEM = LibStub("LibEditMode", true)
if not LEM or not Blocks then return end

local OPTIONS_APP = "ForeverUI"

local POINT_NAMES = {
	TOPLEFT = L["Top left"],
	TOP = L["Top"],
	TOPRIGHT = L["Top right"],
	LEFT = L["Left"],
	CENTER = L["Center"],
	RIGHT = L["Right"],
	BOTTOMLEFT = L["Bottom left"],
	BOTTOM = L["Bottom"],
	BOTTOMRIGHT = L["Bottom right"],
}

local POINT_VALUES = {}
for _, point in ipairs(Blocks.POINTS) do
	table.insert(POINT_VALUES, { text = POINT_NAMES[point] or point, value = point })
end

-- Standardwerte für „Auf Standard zurücksetzen“ (wie beim Hinzufügen eines Mitglieds)
local DEFAULT_POINT, DEFAULT_X, DEFAULT_Y = "CENTER", 0, 0
local DEFAULT_SPACING = Blocks.DEFAULT_SPACING or 4

local expanded = {}         -- [Block-ID .. "\001" .. Frame-Name] = true: Abschnitt aufgeklappt
local buttonsAdded = {}     -- [Block-Frame] = true: Schaltflächen angehängt (nur anhängbar)
local refreshScheduled = {} -- [Block-Frame] = true: Auffrischen im nächsten Frame geplant
local rebuildScheduled = false
local fromDialog = false    -- true, solange ein Regler des Dialogs einen Wert setzt

local function Round(value)
	return math.floor(value + 0.5)
end

local function ExpandKey(id, frameName)
	return tostring(id) .. "\001" .. frameName
end

local function NotifyOptions()
	if FUI.UI and FUI.UI.RefreshConfig then
		FUI.UI:RefreshConfig(OPTIONS_APP)
	end
end

-- Offenen Dialog des Blocks im nächsten Frame neu aufbauen (nur, wenn er ihn gerade zeigt)
local function ScheduleDialogRefresh(frame)
	if not frame or refreshScheduled[frame] then return end
	refreshScheduled[frame] = true
	C_Timer.After(0, function()
		refreshScheduled[frame] = nil
		if LEM:IsInEditMode() then
			LEM:RefreshFrameSettings(frame)
		end
	end)
end

-- Mitglied über den Frame-Namen suchen (die Position in der Liste kann sich ändern)
local function FindMember(id, frameName)
	local block = Blocks:GetBlock(id)
	if not block then return nil end
	for index, member in ipairs(block.members) do
		if member.frame == frameName then
			return member, index
		end
	end
end

-- Wert über FUI.Blocks setzen; der Dialog selbst wird dabei nicht aufgefrischt
local function CallFromDialog(method, ...)
	fromDialog = true
	local ok, err = pcall(method, Blocks, ...)
	fromDialog = false
	if not ok then
		geterrorhandler()(err)
	end
	NotifyOptions()
end

local function SetMember(id, frameName, key, value)
	local _, index = FindMember(id, frameName)
	if not index then return end
	CallFromDialog(Blocks.SetMemberValue, id, index, key, value)
end

local function IntegerFormatter(value)
	return Round(value)
end

local function PercentFormatter(value)
	return ("%d %%"):format(Round(value * 100))
end

-- Anzeigename eines Mitglieds im Dialog: "1. Zauberleiste", mit "(inaktiv)", wenn der Block
-- den Frame gerade nicht hält (nicht geladen, abgelehnt, Block aus ...)
local function MemberLabel(id, index, frameName, claimed)
	local label = ("%d. %s"):format(index, Blocks:GetFrameLabel(frameName))
	if not claimed[frameName] then
		label = label .. " |cff999999(" .. L["inactive"] .. ")|r"
	end
	return label
end

-- Angehängt ein-/ausschalten oder anderes Ziel: Grund im Chat, Dialog im nächsten Frame
-- auffrischen (Koordinaten und sichtbare Regler ändern sich)
local function ChangeAttachment(id, method, ...)
	fromDialog = true
	local ok, done, reason = pcall(method, Blocks, id, ...)
	fromDialog = false
	if not ok then
		geterrorhandler()(done)
	elseif not done and reason then
		FUI:Print(reason)
	end
	NotifyOptions()
	ScheduleDialogRefresh(ns.blockFrames and ns.blockFrames[id])
end

-- Abschnitt „An Frame hängen“ (Regler nur sichtbar, solange der Block angehängt ist)
local function AddAttachSettings(list, id)
	local function Attached()
		local block = Blocks:GetBlock(id)
		return block ~= nil and block.attachTo ~= nil
	end
	local function NotAttached()
		return not Attached()
	end
	local function Get(field, fallback)
		return function()
			local block = Blocks:GetBlock(id)
			local attach = block and block.attachTo
			if attach then return attach[field] end
			return fallback
		end
	end
	local function Set(field)
		return function(_, value)
			if NotAttached() then return end
			CallFromDialog(Blocks.SetAttachValue, id, field, value)
		end
	end

	table.insert(list, {
		kind = LEM.SettingType.Divider,
		name = L["Attach to frame"],
	})
	table.insert(list, {
		kind = LEM.SettingType.Checkbox,
		name = L["Attached"],
		desc = L["An attached block follows the frame (e.g. a Blizzard action bar) when it moves in Edit Mode. Dragging the block in Edit Mode changes its offset to the frame."],
		default = false,
		get = Attached,
		set = function(_, value, fromReset)
			if fromReset then return end -- „Zurücksetzen“ löst nichts
			if (value and true or false) == Attached() then return end
			ChangeAttachment(id, Blocks.SetAttached, value and true or false)
		end,
	})
	table.insert(list, {
		kind = LEM.SettingType.Dropdown,
		name = L["Attached to"],
		desc = L["Frame the block is attached to. Choosing one attaches the block."],
		default = nil,
		hidden = NotAttached,
		values = function() return Blocks:GetAttachTargets(id) end,
		get = Get("frame", nil),
		set = function(_, value, fromReset)
			if fromReset or not value then return end
			ChangeAttachment(id, Blocks.Attach, value)
		end,
	})
	table.insert(list, {
		kind = LEM.SettingType.Dropdown,
		name = L["Anchor point"],
		desc = L["Point of the block that sits at the chosen point of the frame."],
		default = Blocks.ATTACH_DEFAULT_POINT,
		values = POINT_VALUES,
		hidden = NotAttached,
		get = Get("point", Blocks.ATTACH_DEFAULT_POINT),
		set = Set("point"),
	})
	table.insert(list, {
		kind = LEM.SettingType.Dropdown,
		name = L["Point of the frame"],
		desc = L["Point of the frame the block is attached to."],
		default = Blocks.ATTACH_DEFAULT_RELATIVE_POINT,
		values = POINT_VALUES,
		hidden = NotAttached,
		get = Get("relativePoint", Blocks.ATTACH_DEFAULT_RELATIVE_POINT),
		set = Set("relativePoint"),
	})
	table.insert(list, {
		kind = LEM.SettingType.Slider,
		name = L["Horizontal offset"],
		default = 0,
		minValue = -Blocks.ATTACH_OFFSET, maxValue = Blocks.ATTACH_OFFSET, valueStep = 1,
		formatter = IntegerFormatter,
		hidden = NotAttached,
		get = Get("x", 0),
		set = function(layout, value) Set("x")(layout, Round(value)) end,
	})
	table.insert(list, {
		kind = LEM.SettingType.Slider,
		name = L["Vertical offset"],
		default = 0,
		minValue = -Blocks.ATTACH_OFFSET, maxValue = Blocks.ATTACH_OFFSET, valueStep = 1,
		formatter = IntegerFormatter,
		hidden = NotAttached,
		get = Get("y", 0),
		set = function(layout, value) Set("y")(layout, Round(value)) end,
	})
	table.insert(list, {
		kind = LEM.SettingType.Divider,
		name = L["Elements"],
	})
end

-- Einstellungen eines Mitglieds: Abschnitt und die Regler, die nur aufgeklappt sichtbar sind
local function AddMemberSettings(list, id, index, member, claimed)
	local frameName = member.frame
	local key = ExpandKey(id, frameName)
	local function Collapsed()
		return not expanded[key]
	end
	local function Get(field, fallback)
		return function()
			local current = FindMember(id, frameName)
			if current then return current[field] end
			return fallback
		end
	end

	table.insert(list, {
		kind = LEM.SettingType.Expander,
		name = MemberLabel(id, index, frameName, claimed),
		default = false,
		get = function() return expanded[key] == true end,
		set = function(_, value, fromReset)
			if fromReset then return end -- „Zurücksetzen“ klappt nichts zu
			expanded[key] = value and true or nil
		end,
	})

	table.insert(list, {
		kind = LEM.SettingType.Dropdown,
		name = L["Anchor point"],
		desc = L["Point of the element that sits at the same point of its cell."],
		default = DEFAULT_POINT,
		values = POINT_VALUES,
		hidden = Collapsed,
		get = Get("point", DEFAULT_POINT),
		set = function(_, value) SetMember(id, frameName, "point", value) end,
	})

	table.insert(list, {
		kind = LEM.SettingType.Slider,
		name = L["Row"],
		default = 1,
		minValue = 1, maxValue = Blocks.MAX_ROWS, valueStep = 1,
		formatter = IntegerFormatter,
		hidden = Collapsed,
		get = Get("row", 1),
		set = function(_, value, fromReset)
			if fromReset then return end -- Raster bleibt beim Zurücksetzen erhalten
			SetMember(id, frameName, "row", Round(value))
		end,
	})

	table.insert(list, {
		kind = LEM.SettingType.Slider,
		name = L["Column"],
		default = 1,
		minValue = 1, maxValue = Blocks.MAX_COLUMNS, valueStep = 1,
		formatter = IntegerFormatter,
		hidden = Collapsed,
		get = Get("column", 1),
		set = function(_, value, fromReset)
			if fromReset then return end
			SetMember(id, frameName, "column", Round(value))
		end,
	})

	table.insert(list, {
		kind = LEM.SettingType.Slider,
		name = L["Horizontal offset"],
		default = DEFAULT_X,
		minValue = Blocks.OFFSET_MIN, maxValue = Blocks.OFFSET_MAX, valueStep = 1,
		formatter = IntegerFormatter,
		hidden = Collapsed,
		get = Get("x", DEFAULT_X),
		set = function(_, value) SetMember(id, frameName, "x", Round(value)) end,
	})

	table.insert(list, {
		kind = LEM.SettingType.Slider,
		name = L["Vertical offset"],
		default = DEFAULT_Y,
		minValue = Blocks.OFFSET_MIN, maxValue = Blocks.OFFSET_MAX, valueStep = 1,
		formatter = IntegerFormatter,
		hidden = Collapsed,
		get = Get("y", DEFAULT_Y),
		set = function(_, value) SetMember(id, frameName, "y", Round(value)) end,
	})

	-- Skalierung nur für eigene Elemente der Suite, die bei Positions eine anbieten
	local frame = _G[frameName]
	local positionKey = type(frame) == "table" and FUI.Positions:FindKey(frame)
	local scale = positionKey and FUI.Positions:GetScaleSetting(positionKey)
	if scale then
		table.insert(list, {
			kind = LEM.SettingType.Slider,
			name = L["Scale"],
			default = scale.default or 1,
			minValue = scale.min or 0.5, maxValue = scale.max or 2, valueStep = scale.step or 0.05,
			formatter = PercentFormatter,
			hidden = Collapsed,
			get = function() return scale.get() end,
			set = function(_, value)
				scale.set(value) -- Modul skaliert und ruft Positions:Apply, der Block ordnet neu an
				NotifyOptions()
			end,
		})
	end
end

-- Schaltflächen unter dem Dialog (LibEditMode kann sie nur anhängen: einmal je Block-Frame)
local function AddButtons(id, frame)
	if buttonsAdded[frame] then return end
	buttonsAdded[frame] = true
	LEM:AddFrameSettingsButtons(frame, {
		{
			text = L["Add element (mouse)"],
			click = function()
				-- Im Edit Mode liegt die Auswahl eines Elements über ihm; die Frame-Auswahl geht
				-- vom Frame unter der Maus zu den benannten Eltern hoch und landet so beim
				-- Element. Die Auswahl eines Blocks gehört zum Block-Frame und wird abgelehnt.
				FUI.UI:StartFramePicker(function(name)
					if not name then return end
					local ok, reason = Blocks:CanBeMember(name)
					if not ok then
						if reason then FUI:Print(reason) end
						return
					end
					expanded[ExpandKey(id, name)] = true -- neues Mitglied gleich aufgeklappt
					local added, result = Blocks:AddMember(id, name)
					if not added then
						expanded[ExpandKey(id, name)] = nil
						if result then FUI:Print(result) end
					elseif result then
						FUI:Print(L["%s was moved from the block %s."]:format(name, result))
					end
					NotifyOptions()
				end, function(name)
					local ok, reason = Blocks:CanBeMember(name)
					if not ok then return false, reason end
					if FindMember(id, name) then
						return false, L["%s already belongs to the block %s."]:format(name, Blocks:GetBlockName(id))
					end
					return true
				end)
			end,
		},
		{
			text = L["Attach to frame (mouse)"],
			click = function()
				-- Blizzard-Systeme haben im Edit Mode eine (namenlose) Auswahl über sich; die
				-- Frame-Auswahl geht von ihr zum benannten System-Frame hoch
				FUI.UI:StartFramePicker(function(name)
					if not name then return end
					ChangeAttachment(id, Blocks.Attach, name)
				end, function(name)
					return Blocks:CanAttachTo(id, name)
				end)
			end,
		},
		{
			text = L["Edit in Forever UI"],
			click = function()
				FUI:OpenOptions("module_Blocks", "block_" .. id)
			end,
		},
	})
end

-- Einstellungsliste eines Block-Frames (neu) bauen und den offenen Dialog auffrischen
local function BuildSettings(id)
	local frame = ns.blockFrames and ns.blockFrames[id]
	if not frame or not (LEM.frameSelections and LEM.frameSelections[frame]) then return end

	local list = {}
	local block = Blocks:GetBlock(id)
	if block then
		table.insert(list, {
			kind = LEM.SettingType.Slider,
			name = L["Column spacing"],
			desc = L["Space between occupied columns."],
			default = DEFAULT_SPACING,
			minValue = 0, maxValue = 100, valueStep = 1,
			formatter = IntegerFormatter,
			get = function()
				local current = Blocks:GetBlock(id)
				return current and current.spacingX or DEFAULT_SPACING
			end,
			set = function(_, value)
				CallFromDialog(Blocks.SetBlockValue, id, "spacingX", Round(value))
			end,
		})
		table.insert(list, {
			kind = LEM.SettingType.Slider,
			name = L["Row spacing"],
			desc = L["Space between occupied rows."],
			default = DEFAULT_SPACING,
			minValue = 0, maxValue = 100, valueStep = 1,
			formatter = IntegerFormatter,
			get = function()
				local current = Blocks:GetBlock(id)
				return current and current.spacingY or DEFAULT_SPACING
			end,
			set = function(_, value)
				CallFromDialog(Blocks.SetBlockValue, id, "spacingY", Round(value))
			end,
		})

		AddAttachSettings(list, id)

		local claimed = {}
		for _, entry in ipairs(Blocks:GetClaimedMembers(id)) do
			claimed[entry.member.frame] = true
		end
		for index, member in ipairs(block.members) do
			AddMemberSettings(list, id, index, member, claimed)
		end
	end

	LEM:AddFrameSettings(frame, list)
	AddButtons(id, frame)
	ScheduleDialogRefresh(frame)
end

local function BuildAll()
	if not ns.blockFrames then return end
	for id in pairs(ns.blockFrames) do
		BuildSettings(id)
	end
end

-- Alle Listen im nächsten Frame neu bauen (z. B. "create" kommt, bevor der Block-Frame
-- existiert; viele Nachrichten hintereinander werden zusammengefasst)
local function ScheduleRebuild()
	if rebuildScheduled then return end
	rebuildScheduled = true
	C_Timer.After(0, function()
		rebuildScheduled = false
		BuildAll()
	end)
end

-- --- Ereignisse ------------------------------------------------------------------

local events = LibStub("AceEvent-3.0"):Embed({})

-- Mitglieder, Name, Block an/aus, anderes Profil: Listen neu bauen
events:RegisterMessage(FUI.MSG_BLOCKS_CHANGED, function(_, action, id)
	if action == "delete" and id ~= nil then
		-- Zustand der Abschnitte des gelöschten Blocks vergessen
		local prefix = tostring(id) .. "\001"
		for key in pairs(expanded) do
			if key:sub(1, #prefix) == prefix then expanded[key] = nil end
		end
	end
	ScheduleRebuild()
end)

-- Neu angemeldeter Block-Frame: sofort Liste und Schaltflächen anhängen. Andere Elemente:
-- Beschriftungen und Skalierungs-Regler im nächsten Frame auffrischen (Block hält sie evtl. jetzt).
events:RegisterMessage(FUI.MSG_POSITION_REGISTERED, function(_, key)
	if type(key) ~= "string" then return end
	local prefix = Blocks.POSITION_PREFIX
	if key:sub(1, #prefix) == prefix then
		BuildSettings(key:sub(#prefix + 1))
	else
		ScheduleRebuild()
	end
end)

-- Wert in den Optionen geändert, während der Dialog offen ist: Dialog im nächsten Frame
-- auffrischen. Änderungen aus dem Dialog selbst nicht (der Regler wird gerade benutzt).
local function OnValueChanged(_, id)
	if fromDialog or not LEM:IsInEditMode() then return end
	ScheduleDialogRefresh(ns.blockFrames and ns.blockFrames[id])
end
hooksecurefunc(Blocks, "SetBlockValue", OnValueChanged)
hooksecurefunc(Blocks, "SetMemberValue", OnValueChanged)
hooksecurefunc(Blocks, "SetAttachValue", OnValueChanged)
hooksecurefunc(Blocks, "Attach", OnValueChanged)
hooksecurefunc(Blocks, "Detach", OnValueChanged)

-- Beim Betreten des Edit Mode aktuelle Beschriftungen ("inaktiv" nach ADDON_LOADED usw.)
LEM:RegisterCallback("enter", BuildAll)

-- Schon angemeldete Block-Frames (falls diese Datei später geladen wird)
BuildAll()
