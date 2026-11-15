local _, ns = ...
local Bars = ns.Bars
local FUI = _G.ForeverUI
local L = FUI.L

-- Optionen der Leisten (aufgerufen von ForeverUI_Options)

local function Set(group, key)
	return function(_, value)
		Bars.db.profile[group][key] = value
		Bars:RefreshAll()
	end
end

local function Get(group, key)
	return function() return Bars.db.profile[group][key] end
end

-- Abschnitt mit Ankerpunkt, X/Y-Reglern und Zurücksetzen (aus FUI.Positions)
local function PositionGroup(positionKey, name, order)
	return {
		type = "group",
		inline = true,
		order = order,
		name = name,
		hidden = function() return not FUI.Positions:IsRegistered(positionKey) end,
		args = FUI.Positions:GetOptionsArgs(positionKey, 1),
	}
end

function Bars:GetOptions()
	return {
		type = "group",
		name = self.title,
		args = {
			reload = {
				type = "description",
				order = 0,
				name = "|cffff8800" .. L["Blizzard's original bars only come back after reloading the UI."] .. "|r",
				hidden = function() return not Bars:NeedsReload() end,
			},
			reloadButton = {
				type = "execute",
				order = 0.5,
				name = L["Reload UI"],
				hidden = function() return not Bars:NeedsReload() end,
				func = ReloadUI,
			},
			positionInfo = {
				type = "description",
				order = 1,
				name = L["Move the bars with the sliders below or in Edit Mode (Esc > Edit Mode): select a bar there and drag it."],
			},
			status = {
				type = "group",
				inline = true,
				order = 10,
				name = L["Experience and status tracking bar"],
				args = {
					enabled = {
						type = "toggle",
						order = 1,
						width = "full",
						name = L["Replace Blizzard's bars"],
						get = Get("status", "enabled"),
						set = Set("status", "enabled"),
					},
					width = {
						type = "range",
						order = 2,
						name = L["Width"],
						min = 300, max = 2400, step = 1, bigStep = 10,
						get = Get("status", "width"),
						set = Set("status", "width"),
					},
					scale = {
						type = "range",
						order = 3,
						name = L["Scale"],
						min = 0.5, max = 2, step = 0.05, isPercent = true,
						get = Get("status", "scale"),
						set = Set("status", "scale"),
					},
					textInfo = {
						type = "description",
						order = 4,
						name = L["The bar text follows Blizzard's setting 'Always show experience bar text' and otherwise appears on mouseover."],
					},
					mainPosition = PositionGroup(ns.POSITION_KEYS.main, L["Position: %s"]:format(L["Main status bar"]), 10),
					secondaryPosition = PositionGroup(ns.POSITION_KEYS.secondary,
						L["Position: %s"]:format(L["Secondary status bar"]), 11),
				},
			},
			cast = {
				type = "group",
				inline = true,
				order = 20,
				name = L["Cast bar"],
				args = {
					enabled = {
						type = "toggle",
						order = 1,
						width = "full",
						name = L["Replace Blizzard's cast bar"],
						get = Get("cast", "enabled"),
						set = Set("cast", "enabled"),
					},
					scale = {
						type = "range",
						order = 2,
						name = L["Scale"],
						min = 0.5, max = 2, step = 0.05, isPercent = true,
						get = Get("cast", "scale"),
						set = Set("cast", "scale"),
					},
					showCastTime = {
						type = "toggle",
						order = 3,
						name = L["Show cast time"],
						get = Get("cast", "showCastTime"),
						set = Set("cast", "showCastTime"),
					},
					position = PositionGroup(ns.POSITION_KEYS.cast, L["Position: %s"]:format(L["Cast bar"]), 10),
				},
			},
		},
	}
end
