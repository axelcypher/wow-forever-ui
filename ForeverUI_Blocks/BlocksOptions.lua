local _, ns = ...
local Blocks = ns.Blocks
local FUI = _G.ForeverUI
local L = FUI.L

-- Optionen der Blöcke. Wird erst aufgerufen, wenn ForeverUI_Options geladen ist.
-- Die Übersichtsseite legt neue Blöcke an, jeder Block hat eine eigene Seite in der
-- Seitenleiste (Schlüssel "block_<id>", z. B. FUI:ShowOptions("module_Blocks", "block_b1")).

local APP = "ForeverUI"

-- Häufige Frames fremder Addons, die gut in Blöcke passen; angezeigt werden nur die, die es
-- gibt. Die eigenen Elemente der Suite (bei FUI.Positions angemeldet) kommen automatisch dazu.
local COMMON_FRAMES = {}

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

local newBlockFrameName = "" -- Eingabe auf der Übersichtsseite
local newMemberNames = {}    -- [Block-ID] = Eingabe auf der Seite des Blocks

local function Refresh()
	local registry = LibStub("AceConfigRegistry-3.0", true)
	if registry then
		registry:NotifyChange(APP)
	end
end

local function ShowBlock(id)
	FUI:ShowOptions("module_Blocks", "block_" .. id)
end

local function NumberValues(count)
	local values, sorting = {}, {}
	for index = 1, count do
		values[index] = tostring(index)
		sorting[index] = index
	end
	return values, sorting
end

local ROW_VALUES, ROW_SORTING = NumberValues(Blocks.MAX_ROWS)
local COLUMN_VALUES, COLUMN_SORTING = NumberValues(Blocks.MAX_COLUMNS)

-- Frame-Auswahl per Maus: Blizzard-Frames und Blöcke gleich im Tooltip ablehnen
local function PickerFilter(name)
	return Blocks:CanBeMember(name)
end

-- Eigene Elemente der Suite und häufige fremde Frames, die es gibt. Bei Frames eines
-- anderen Blocks steht dessen Name dahinter. exceptId: Frames dieses Blocks weglassen.
local function CommonFrameValues(exceptId)
	local values = {}
	local function Add(name, label)
		if not Blocks:CanBeMember(name) then return end
		local id, block = Blocks:FindBlockOf(name)
		if not id then
			values[name] = label
		elseif id ~= exceptId then
			values[name] = ("%s |cff999999(%s)|r"):format(label, block.name)
		end
	end
	for key, frame, label in FUI.Positions:IterateElements() do
		local name = frame:GetName()
		if name and key:sub(1, #Blocks.POSITION_PREFIX) ~= Blocks.POSITION_PREFIX then
			Add(name, label)
		end
	end
	for _, name in ipairs(COMMON_FRAMES) do
		Add(name, name)
	end
	return values
end

-- Prüft einen Frame und meldet den Grund im Chat
local function CheckFrame(name)
	if not name or name == "" then return false end
	local ok, reason = Blocks:CanBeMember(name)
	if not ok then
		FUI:Print(reason)
		return false
	end
	return true
end

-- Neuer Block mit diesem Frame (leerer Name: leerer Block). Gehört der Frame schon zu
-- einem Block, wird stattdessen dieser geöffnet.
local function CreateBlockAndShow(name)
	if name == nil then return end -- Auswahl abgebrochen
	if name ~= "" then
		if not CheckFrame(name) then return end
		local id, block = Blocks:FindBlockOf(name)
		if id then
			FUI:Print(L["%s already belongs to the block %s."]:format(name, block.name))
			ShowBlock(id)
			Refresh()
			return
		end
	end
	local id, reason = Blocks:CreateBlock(nil, name ~= "" and name or nil)
	if not id then
		if reason then FUI:Print(reason) end
		return
	end
	ShowBlock(id)
	Refresh()
end

-- Frame zum Block hinzufügen; aus einem anderen Block wird er verschoben
local function AddToBlock(id, name)
	if not CheckFrame(name) then return end
	local ok, result = Blocks:AddMember(id, name)
	if not ok then
		if result then FUI:Print(result) end
	elseif result then
		FUI:Print(L["%s was moved from the block %s."]:format(name, result))
	end
	Refresh()
end

-- Schaltflächen und Felder zum Hinzufügen eines Frames (wie bei der Sichtbarkeit).
-- onFrame(name) übernimmt ihn, getText/setText speichern die Eingabe im Namensfeld.
local function AddFrameArgs(onFrame, exceptId, getText, setText, reopen, addLabel)
	return {
		pick = {
			type = "execute",
			order = 1,
			name = L["Pick a frame with the mouse"],
			desc = L["Hover over the element and press Enter. Blizzard frames are shown in red and cannot be chosen."],
			func = function()
				FUI:CloseOptions()
				FUI.UI:StartFramePicker(function(name)
					reopen()
					if name then onFrame(name) end
				end, PickerFilter)
			end,
		},
		common = {
			type = "select",
			order = 2,
			name = L["Common frames"],
			values = function() return CommonFrameValues(exceptId) end,
			get = function() return nil end,
			set = function(_, value) onFrame(value) end,
		},
		frameName = {
			type = "input",
			order = 3,
			name = L["Frame name"],
			desc = L["Global name of the frame. /fstack shows names in the game."],
			get = function() return getText() end,
			set = function(_, value) setText(strtrim(value)) end,
		},
		add = {
			type = "execute",
			order = 4,
			width = "half",
			name = addLabel,
			func = function()
				local name = getText()
				setText("")
				onFrame(name)
			end,
		},
	}
end

-- Abschnitt eines Mitglieds: [Ankerpunkt][Zeile][Spalte][Entfernen] / [X][Y]
local function MemberGroup(id, index, member, order)
	local function Set(key)
		return function(_, value)
			Blocks:SetMemberValue(id, index, key, value)
			Refresh()
		end
	end
	return {
		type = "group",
		inline = true,
		order = order,
		name = ("%d. %s"):format(index, Blocks:GetFrameLabel(member.frame)),
		args = {
			point = {
				type = "select",
				order = 1,
				width = "half",
				name = L["Anchor point"],
				desc = L["Point of the element that sits at the same point of its cell."],
				values = POINT_NAMES,
				sorting = Blocks.POINTS,
				get = function() return member.point end,
				set = Set("point"),
			},
			row = {
				type = "select",
				order = 2,
				width = "half",
				name = L["Row"],
				values = ROW_VALUES,
				sorting = ROW_SORTING,
				get = function() return member.row end,
				set = Set("row"),
			},
			column = {
				type = "select",
				order = 3,
				width = "half",
				name = L["Column"],
				values = COLUMN_VALUES,
				sorting = COLUMN_SORTING,
				get = function() return member.column end,
				set = Set("column"),
			},
			remove = {
				type = "execute",
				order = 4,
				width = "half",
				name = L["Remove"],
				desc = L["Removes the element from the block and puts it back where it was."],
				func = function()
					Blocks:RemoveMember(id, member.frame)
					Refresh()
				end,
			},
			x = {
				type = "range",
				order = 5,
				name = L["Horizontal offset"],
				min = Blocks.OFFSET_MIN, max = Blocks.OFFSET_MAX, step = 1, bigStep = 5,
				get = function() return member.x end,
				set = Set("x"),
			},
			y = {
				type = "range",
				order = 6,
				name = L["Vertical offset"],
				min = Blocks.OFFSET_MIN, max = Blocks.OFFSET_MAX, step = 1, bigStep = 5,
				get = function() return member.y end,
				set = Set("y"),
			},
		},
	}
end

-- Abschnitt „An Frame hängen“:
-- [Angehängt (ganze Zeile)] / [Frame ▾][Mit der Maus wählen] / [Frame-Name][ ] /
-- [Ankerpunkt ▾][Punkt am Frame ▾] / [X][Y]
local function AttachGroup(id, block, order)
	local function NotAttached()
		return block.attachTo == nil
	end
	local function AttachTo(name)
		if not name or name == "" then return end
		local ok, reason = Blocks:Attach(id, name)
		if not ok and reason then FUI:Print(reason) end
		Refresh()
	end
	local function SetValue(key)
		return function(_, value)
			Blocks:SetAttachValue(id, key, value)
			Refresh()
		end
	end
	local function GetValue(key, fallback)
		return function()
			local attach = block.attachTo
			if attach then return attach[key] end
			return fallback
		end
	end
	return {
		type = "group",
		inline = true,
		order = order,
		name = L["Attach to frame"],
		args = {
			info = {
				type = "description",
				order = 0,
				name = L["An attached block follows the frame (e.g. a Blizzard action bar) when it moves in Edit Mode. Dragging the block in Edit Mode changes its offset to the frame."],
			},
			attached = {
				type = "toggle",
				order = 1,
				width = "full",
				name = L["Attached"],
				desc = L["Turned off, the block keeps its current place and is positioned freely again."],
				get = function() return block.attachTo ~= nil end,
				set = function(_, value)
					local ok, reason = Blocks:SetAttached(id, value)
					if not ok and reason then FUI:Print(reason) end
					Refresh()
				end,
			},
			target = {
				type = "select",
				order = 2,
				name = L["Attached to"],
				desc = L["Frame the block is attached to. Choosing one attaches the block."],
				values = function()
					local values = {}
					for _, entry in ipairs(Blocks:GetAttachTargets(id)) do
						values[entry.value] = entry.text
					end
					return values
				end,
				get = GetValue("frame", nil),
				set = function(_, value) AttachTo(value) end,
			},
			pick = {
				type = "execute",
				order = 3,
				name = L["Pick a frame with the mouse"],
				desc = L["Hover over the frame and press Enter; Up selects the parent frame (e.g. the whole action bar instead of one button)."],
				func = function()
					FUI:CloseOptions()
					FUI.UI:StartFramePicker(function(name)
						ShowBlock(id)
						if name then AttachTo(name) end
					end, function(name)
						return Blocks:CanAttachTo(id, name)
					end)
				end,
			},
			frameName = {
				type = "input",
				order = 4,
				name = L["Frame name"],
				desc = L["Global name of the frame. /fstack shows names in the game."],
				get = GetValue("frame", ""),
				set = function(_, value) AttachTo(strtrim(value or "")) end,
			},
			-- Platzhalter: die Ankerpunkte beginnen eine eigene Zeile
			frameNameFiller = {
				type = "description",
				order = 4.5,
				width = "normal",
				name = "",
			},
			point = {
				type = "select",
				order = 5,
				name = L["Anchor point"],
				desc = L["Point of the block that sits at the chosen point of the frame."],
				values = POINT_NAMES,
				sorting = Blocks.POINTS,
				disabled = NotAttached,
				get = GetValue("point", Blocks.ATTACH_DEFAULT_POINT),
				set = SetValue("point"),
			},
			relativePoint = {
				type = "select",
				order = 6,
				name = L["Point of the frame"],
				desc = L["Point of the frame the block is attached to."],
				values = POINT_NAMES,
				sorting = Blocks.POINTS,
				disabled = NotAttached,
				get = GetValue("relativePoint", Blocks.ATTACH_DEFAULT_RELATIVE_POINT),
				set = SetValue("relativePoint"),
			},
			x = {
				type = "range",
				order = 7,
				name = L["Horizontal offset"],
				min = -Blocks.ATTACH_OFFSET, max = Blocks.ATTACH_OFFSET, step = 1, bigStep = 5,
				disabled = NotAttached,
				get = GetValue("x", 0),
				set = SetValue("x"),
			},
			y = {
				type = "range",
				order = 8,
				name = L["Vertical offset"],
				min = -Blocks.ATTACH_OFFSET, max = Blocks.ATTACH_OFFSET, step = 1, bigStep = 5,
				disabled = NotAttached,
				get = GetValue("y", 0),
				set = SetValue("y"),
			},
			combat = {
				type = "description",
				order = 9,
				name = "|cffff8800" .. L["Changes to blocks are applied after combat."] .. "|r",
				hidden = function() return not Blocks:IsAttachPending(id) end,
			},
		},
	}
end

-- Seite eines Blocks
local function BlockGroup(id, block, order)
	local positionKey = Blocks:GetPositionKey(id)
	-- Auch ausgeschaltete Blöcke haben einen (versteckten) Frame, damit die Position einstellbar ist
	Blocks:GetBlockFrame(id)
	local args = {
		enabled = {
			type = "toggle",
			order = 1,
			width = "full",
			name = L["Enabled"],
			desc = L["Turned off, the elements go back to their own positions; the block keeps its settings."],
			get = function() return block.enabled end,
			set = function(_, value)
				Blocks:SetBlockValue(id, "enabled", value)
				Refresh()
			end,
		},
		name = {
			type = "input",
			order = 2,
			name = L["Name"],
			get = function() return block.name end,
			set = function(_, value)
				Blocks:RenameBlock(id, value)
				Refresh()
			end,
		},
		-- Platzhalter: die Abstände beginnen eine eigene Zeile
		nameFiller = {
			type = "description",
			order = 2.5,
			width = "normal",
			name = "",
		},
		spacingX = {
			type = "range",
			order = 3,
			name = L["Column spacing"],
			desc = L["Space between occupied columns."],
			min = 0, max = 100, softMax = 40, step = 1,
			get = function() return block.spacingX end,
			set = function(_, value)
				Blocks:SetBlockValue(id, "spacingX", value)
				Refresh()
			end,
		},
		spacingY = {
			type = "range",
			order = 4,
			name = L["Row spacing"],
			desc = L["Space between occupied rows."],
			min = 0, max = 100, softMax = 40, step = 1,
			get = function() return block.spacingY end,
			set = function(_, value)
				Blocks:SetBlockValue(id, "spacingY", value)
				Refresh()
			end,
		},
		attach = AttachGroup(id, block, 9),
		position = {
			type = "group",
			inline = true,
			order = 10,
			name = L["Position"],
			hidden = function() return not FUI.Positions:IsRegistered(positionKey) end,
			args = FUI.Positions:GetOptionsArgs(positionKey, 1),
		},
		warnings = {
			type = "description",
			order = 20,
			name = function()
				local list = Blocks:GetWarnings(id)
				return "|cffff8800" .. table.concat(list, "\n") .. "|r"
			end,
			hidden = function()
				return not block.enabled or #Blocks:GetWarnings(id) == 0
			end,
		},
		combat = {
			type = "description",
			order = 21,
			name = "|cffff8800" .. L["Changes to blocks are applied after combat."] .. "|r",
			hidden = function() return not Blocks:IsLayoutPending(id) end,
		},
		empty = {
			type = "description",
			order = 30,
			name = L["This block has no elements yet. Add elements below."],
			hidden = function() return #block.members > 0 end,
		},
		addElement = {
			type = "group",
			inline = true,
			order = 600,
			name = L["Add element"],
			args = AddFrameArgs(
				function(name) AddToBlock(id, name) end,
				id,
				function() return newMemberNames[id] or "" end,
				function(value) newMemberNames[id] = value end,
				function() ShowBlock(id) end,
				L["Add"]
			),
		},
		deleteDivider = {
			type = "header",
			order = 900,
			name = "",
		},
		deleteBlock = {
			type = "execute",
			order = 901,
			name = L["Delete block"],
			confirm = function()
				return L["Delete the block %s? Its elements go back to their own positions."]:format(block.name)
			end,
			func = function()
				Blocks:DeleteBlock(id)
				newMemberNames[id] = nil
				-- Zurück zur Übersicht statt zur ersten Seite des Fensters
				FUI:ShowOptions("module_Blocks")
				Refresh()
			end,
		},
	}

	args.addElement.args.info = {
		type = "description",
		order = 0,
		name = L["An element can only belong to one block. Adding it here moves it from its old block."],
	}

	for index, member in ipairs(block.members) do
		args["member" .. index] = MemberGroup(id, index, member, 100 + index)
	end

	return {
		type = "group",
		order = order,
		name = block.name,
		args = args,
	}
end

function Blocks:GetOptions()
	local args = AddFrameArgs(
		CreateBlockAndShow,
		nil,
		function() return newBlockFrameName end,
		function(value) newBlockFrameName = value end,
		function() FUI:ShowOptions("module_Blocks") end,
		L["Create block"]
	)
	args.intro = {
		type = "description",
		order = 0,
		name = L["A block groups several elements. In Edit Mode it moves as a whole; on its page you set where each element sits (row, column, anchor point and offset). Choose a frame to create a block with it, or create an empty block."],
	}
	args.note = {
		type = "description",
		order = 5,
		name = L["Blizzard frames (action bars, micro menu, bags, minimap, unit frames ...) cannot be part of a block, because Blizzard's Edit Mode positions them."],
	}

	-- Blöcke alphabetisch nach Namen in der Seitenleiste
	local index = 0
	for id, block in self:IterateBlocks() do
		index = index + 1
		args["block_" .. id] = BlockGroup(id, block, 10 + index)
	end

	return {
		type = "group",
		name = self.title,
		childGroups = "tree",
		args = args,
	}
end
