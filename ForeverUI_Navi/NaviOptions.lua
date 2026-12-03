local _, ns = ...
local Navi = ns.Navi
local FUI = _G.ForeverUI
local L = FUI.L

-- Optionen des Navis (Reiter "Navi"). Wird erst aufgerufen, wenn ForeverUI_Options geladen ist.
-- Zwei Spalten: "Planen als" und die Schalter je eine Spalte, darunter der aktuelle Stand, dann die
-- Anzeige (Pfeil, Linien, Schrittliste, Kartenklick), "Ziele" (Suchleiste, Questmenüs; eine Zeile)
-- und die Positionen von Pfeil und Schrittliste.
-- Dieselben Anzeige-Schalter stehen auch im Menü von Pfeil und Schrittliste (UI/Display.lua).

local function OverrideValues()
	local values = {}
	for _, mode in ipairs(ns.Profile.MODES) do
		values[mode] = Navi:KindLabel(mode)
	end
	return values
end

function Navi:GetOptions()
	local profile = self.db.profile
	-- Einstellungen der Planung: mit Ziel neu planen (asynchron, im nächsten Frame gebündelt)
	local function Replan()
		if self:GetDestination() then self:RequestReplan() end
	end
	return {
		type = "group",
		name = self.title,
		args = {
			override = {
				type = "select",
				order = 1,
				width = "normal",
				name = L["Plan as"],
				desc = L["Automatic uses what this character can do (riding skill and mount, Ghost Wolf, Aspect of the Cheetah, Travel Form). Choose a fixed profile to plan as if you had it. Saved per character."],
				values = OverrideValues,
				sorting = ns.Profile.MODES,
				get = function() return self.db.char.override or "auto" end,
				set = function(_, value) self.db.char.override = value; Replan() end,
			},
			countCheetah = {
				type = "toggle",
				order = 2,
				width = "normal",
				name = L["Count Aspect of the Cheetah"],
				desc = L["Hunters without riding plan with Aspect of the Cheetah (or the Pack) on long walks."],
				get = function() return profile.countCheetah end,
				set = function(_, value) profile.countCheetah = value; Replan() end,
			},
			useHearthstone = {
				type = "toggle",
				order = 3,
				width = "normal",
				name = L["Use Hearthstone"],
				desc = L["Routes may start with your Hearthstone (or Astral Recall) when it is ready and saves enough time."],
				get = function() return profile.useHearthstone end,
				set = function(_, value) profile.useHearthstone = value; Replan() end,
			},
			useTeleports = {
				type = "toggle",
				order = 4,
				width = "normal",
				name = L["Use teleports"],
				desc = L["Routes may use your class teleports (for example a mage's city teleports or Teleport: Moonglade)."],
				get = function() return profile.useTeleports end,
				set = function(_, value) profile.useTeleports = value; Replan() end,
			},
			avoidFlights = {
				type = "toggle",
				order = 5,
				width = "normal",
				name = L["Avoid paid flights"],
				desc = L["Plans without flight paths; boats, zeppelins, the tram and portals are still used."],
				get = function() return profile.avoidFlights end,
				set = function(_, value) profile.avoidFlights = value; Replan() end,
			},
			status = {
				type = "description",
				order = 10,
				width = "full",
				name = function()
					local built = self:CurrentProfile()
					local text = self:ProfileLine(built)
					if not self:ShowsGuidance() then
						text = text .. "\n" .. L["Shortest Path Forever is loaded: Forever UI will not draw its own arrow or route lines."]
					end
					return text .. "\n" .. L["%s on the world map sets the destination; %s shows the route."]:format(
						ns.Display:KeyLabel(), "/fui navi")
				end,
			},
			display = self:GetDisplayOptions(20),
			destinations = {
				type = "group",
				inline = true,
				order = 25,
				name = L["Destinations"],
				args = {
					searchBar = {
						type = "toggle",
						order = 1,
						width = "normal",
						name = L["Search bar on the world map"],
						desc = L["A search field on the world map finds zones, cities, flight masters, dungeon entrances, harbours, portals and the quests in your log, and starts the Navi there."],
						get = function() return profile.searchBar ~= false end,
						set = function(_, value) ns.Search:SetShown(value) end,
					},
					questMenus = {
						type = "toggle",
						order = 2,
						width = "normal",
						name = L["Quest menu entries"],
						desc = L["Adds \"Navigate to objective\" and \"Navigate to turn-in\" to the right-click menus of the quest log and the objective tracker."],
						get = function() return profile.questMenus ~= false end,
						set = function(_, value) profile.questMenus = value end,
					},
				},
			},
			arrowPosition = {
				type = "group",
				inline = true,
				order = 30,
				name = L["Arrow position"],
				hidden = function() return not FUI.Positions:IsRegistered(ns.Arrow.POSITION_KEY) end,
				args = FUI.Positions:GetOptionsArgs(ns.Arrow.POSITION_KEY, 1),
			},
			stepsPosition = {
				type = "group",
				inline = true,
				order = 40,
				name = L["Step list position"],
				hidden = function() return not FUI.Positions:IsRegistered(ns.Steps.POSITION_KEY) end,
				args = FUI.Positions:GetOptionsArgs(ns.Steps.POSITION_KEY, 1),
			},
		},
	}
end

-- Abschnitt "Anzeige": vier Schalter in einer Zeile (Pfeil, Weltkarte, Minikarte, Schrittliste),
-- darunter je eine Spalte für automatisches Öffnen, Kartenklick-Taste, Ankunftsabstand und SPF.
function Navi:GetDisplayOptions(order)
	local Display = ns.Display
	local function Get(key)
		return function() return Display:Settings()[key] end
	end
	local function Set(key)
		return function(_, value) Display:SetSetting(key, value) end
	end
	local function KeyValues()
		local values = {}
		for _, key in ipairs(Display.KEY_ORDER) do
			if key == "auto" then
				values[key] = L["Automatic (%s)"]:format(Display:KeyLabel(Display:AutoKey()))
			else
				values[key] = Display:KeyLabel(key)
			end
		end
		return values
	end
	return {
		type = "group",
		inline = true,
		order = order,
		name = L["Display"],
		args = {
			arrow = {
				type = "toggle",
				order = 1,
				width = "half",
				name = L["Arrow"],
				desc = L["An arrow on the screen points to the next waypoint and shows the distance, the current step and the arrival time."],
				get = Get("arrow"),
				set = Set("arrow"),
			},
			mapLines = {
				type = "toggle",
				order = 2,
				width = "half",
				name = L["World map"],
				desc = L["Draws the route on the world map, one colour per kind of step, and marks the destination."],
				get = Get("mapLines"),
				set = Set("mapLines"),
			},
			minimapLine = {
				type = "toggle",
				order = 3,
				width = "half",
				name = L["Minimap"],
				desc = L["Draws the next stretch of the current walk on the minimap."],
				get = Get("minimapLine"),
				set = Set("minimapLine"),
			},
			steps = {
				type = "toggle",
				order = 4,
				width = "half",
				name = L["Step list"],
				desc = L["A compact window lists the steps of the route with their durations and the total arrival time."],
				get = Get("steps"),
				set = Set("steps"),
			},
			autoShowSteps = {
				type = "toggle",
				order = 5,
				width = "normal",
				name = L["Open the step list for new routes"],
				desc = L["Off: the step list opens only from the arrow's menu (right-click)."],
				disabled = function() return not Display:Settings().steps end,
				get = Get("autoShowSteps"),
				set = Set("autoShowSteps"),
			},
			useSPF = {
				type = "toggle",
				order = 6,
				width = "normal",
				name = L["Use the display of Shortest Path Forever"],
				desc = L["Shortest Path Forever is loaded. On: Forever UI draws no arrow and no route lines of its own, so there is only one arrow."],
				hidden = function() return not self:IsSPFActive() end,
				get = Get("useSPF"),
				set = Set("useSPF"),
			},
			clickModifier = {
				type = "select",
				order = 7,
				width = "normal",
				name = L["Map click"],
				desc = L["Key to hold while left-clicking the world map to set the destination. Automatic uses Shift, or the key Shortest Path Forever does not use when it is loaded."],
				values = KeyValues,
				sorting = Display.KEY_ORDER,
				get = Get("clickModifier"),
				set = Set("clickModifier"),
			},
			arrival = {
				type = "range",
				order = 8,
				width = "normal",
				name = L["Arrival distance"],
				desc = L["Yards from the destination at which the route counts as finished."],
				min = 5, max = 60, step = 1, bigStep = 5,
				get = Get("arrival"),
				set = Set("arrival"),
			},
		},
	}
end
