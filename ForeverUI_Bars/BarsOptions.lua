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
			move = {
				type = "toggle",
				order = 1,
				name = L["Move bars"],
				desc = L["Shows handles on the bars. Drag them to a new position."],
				get = function() return Bars:IsMoving() end,
				set = function(_, value) Bars:SetMoving(value) end,
			},
			resetPositions = {
				type = "execute",
				order = 2,
				name = L["Reset positions"],
				confirm = true,
				func = function() Bars:ResetPositions() end,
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
				},
			},
		},
	}
end
