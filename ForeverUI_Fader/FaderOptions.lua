local _, ns = ...
local Fader = ns.Fader
local FUI = _G.ForeverUI
local L = FUI.L

-- Optionen des Faders. Wird erst aufgerufen, wenn ForeverUI_Options geladen ist.

local APP = "ForeverUI"

-- Häufige Blizzard-Frames; angezeigt werden nur die, die es im Client gibt.
-- Fenster anderer Addons wählt man über "Frame mit der Maus wählen".
local COMMON_FRAMES = {
	"MainActionBar", "MainMenuBar", "MultiBarBottomLeft", "MultiBarBottomRight",
	"MultiBarRight", "MultiBarLeft", "MultiBar5", "MultiBar6", "MultiBar7",
	"StanceBar", "PetActionBar", "MicroMenuContainer", "BagsBar",
	"MinimapCluster", "ObjectiveTrackerFrame", "PlayerFrame", "TargetFrame",
	"FocusFrame", "PartyFrame", "BuffFrame", "DebuffFrame", "ChatFrame1",
	"GeneralDockManager", "StatusTrackingBarManager",
	-- Eigene Elemente der Suite
	"ForeverUIStatusBarMain", "ForeverUIStatusBarSecondary", "ForeverUICastBar",
}

local MODE_LABELS = {
	always = L["Always visible"],
	never = L["Always hidden"],
	combat = L["Only in combat"],
	nocombat = L["Only out of combat"],
	mouseover = L["On mouseover"],
	combatmouseover = L["In combat or on mouseover"],
	custom = L["Custom rules"],
}

local newFrameName = ""

local function Refresh()
	local registry = LibStub("AceConfigRegistry-3.0", true)
	if registry then
		registry:NotifyChange(APP)
	end
	Fader:RequestUpdate()
end

local function ConditionValues()
	local values = {}
	for key, condition in pairs(Fader.conditions) do
		values[key] = condition.name
	end
	return values
end

local function AddAndShow(name)
	if not name or name == "" then return end
	if not Fader:FrameExists(name) then
		FUI:Print(L["Frame %s not found."]:format(name))
		return
	end
	Fader:AddElement(name)
	FUI:ShowOptions("module_Fader", "element_" .. name)
	Refresh()
end

local function RuleArgs(element, rule, index)
	local condition = Fader.conditions[rule.condition]
	return {
		condition = {
			type = "select",
			order = 1,
			name = L["Condition"],
			values = ConditionValues,
			sorting = Fader.conditionOrder,
			get = function() return rule.condition end,
			set = function(_, value)
				rule.condition = value
				rule.value = nil
				Refresh()
			end,
		},
		valueSelect = {
			type = "select",
			order = 2,
			name = L["Value"],
			hidden = function() return not condition or condition.value ~= "select" end,
			values = function() return condition and condition.values or {} end,
			get = function() return rule.value end,
			set = function(_, value) rule.value = value; Refresh() end,
		},
		valueText = {
			type = "input",
			order = 2,
			name = L["Value"],
			desc = L["Names separated by commas, exactly as shown in the game."],
			hidden = function() return not condition or condition.value ~= "text" end,
			get = function() return rule.value end,
			set = function(_, value) rule.value = value; Refresh() end,
		},
		useCurrent = {
			type = "execute",
			order = 3,
			name = L["Use current"],
			hidden = function() return not condition or not condition.current end,
			func = function()
				rule.value = condition.current()
				Refresh()
			end,
		},
		negate = {
			type = "toggle",
			order = 4,
			name = L["Negate"],
			desc = L["The rule applies when the condition is NOT met."],
			get = function() return rule.negate end,
			set = function(_, value) rule.negate = value or nil; Refresh() end,
		},
		alpha = {
			type = "range",
			order = 5,
			name = L["Opacity"],
			min = 0, max = 1, step = 0.05, isPercent = true,
			get = function() return rule.alpha end,
			set = function(_, value) rule.alpha = value; Refresh() end,
		},
		moveUp = {
			type = "execute",
			order = 6,
			width = "half",
			name = L["Up"],
			disabled = index == 1,
			func = function()
				element.rules[index], element.rules[index - 1] = element.rules[index - 1], element.rules[index]
				Refresh()
			end,
		},
		remove = {
			type = "execute",
			order = 7,
			width = "half",
			name = L["Remove"],
			func = function()
				table.remove(element.rules, index)
				Refresh()
			end,
		},
	}
end

local function ElementGroup(name, element, order)
	local args = {
		enabled = {
			type = "toggle",
			order = 1,
			name = L["Enabled"],
			get = function() return element.enabled end,
			set = function(_, value) element.enabled = value; Refresh() end,
		},
		missing = {
			type = "description",
			order = 2,
			name = "|cffff8800" .. L["The frame does not exist right now (addon not loaded?)."] .. "|r",
			hidden = function() return Fader:FrameExists(name) end,
		},
		mode = {
			type = "select",
			order = 2.5,
			name = L["Visibility"],
			values = MODE_LABELS,
			sorting = Fader.MODE_ORDER,
			get = function() return Fader:GetMode(element) end,
			set = function(_, value) element.mode = value; Refresh() end,
		},
		alpha = {
			type = "range",
			order = 3,
			name = function()
				return Fader:GetMode(element) == "custom" and L["Default opacity"] or L["Opacity when visible"]
			end,
			desc = L["Opacity when no rule applies."],
			hidden = function() return Fader:GetMode(element) == "never" end,
			min = 0, max = 1, step = 0.05, isPercent = true,
			get = function() return element.alpha end,
			set = function(_, value) element.alpha = value; Refresh() end,
		},
		hiddenAlpha = {
			type = "range",
			order = 3.5,
			name = L["Opacity when hidden"],
			hidden = function()
				local mode = Fader:GetMode(element)
				return mode == "always" or mode == "custom"
			end,
			min = 0, max = 1, step = 0.05, isPercent = true,
			get = function() return element.hiddenAlpha or 0 end,
			set = function(_, value) element.hiddenAlpha = value; Refresh() end,
		},
		fadeIn = {
			type = "range",
			order = 4,
			name = L["Fade in (seconds)"],
			min = 0, max = 3, step = 0.05,
			get = function() return element.fadeIn end,
			set = function(_, value) element.fadeIn = value end,
		},
		fadeOut = {
			type = "range",
			order = 5,
			name = L["Fade out (seconds)"],
			min = 0, max = 3, step = 0.05,
			get = function() return element.fadeOut end,
			set = function(_, value) element.fadeOut = value end,
		},
		rulesHeader = {
			type = "header",
			order = 10,
			name = L["Rules"],
			hidden = function() return Fader:GetMode(element) ~= "custom" end,
		},
		rulesInfo = {
			type = "description",
			order = 11,
			name = L["The first matching rule decides the opacity."],
			hidden = function() return Fader:GetMode(element) ~= "custom" end,
		},
		addRule = {
			type = "execute",
			order = 1000,
			name = L["Add rule"],
			hidden = function() return Fader:GetMode(element) ~= "custom" end,
			func = function()
				Fader:AddRule(element)
				Refresh()
			end,
		},
		removeElement = {
			type = "execute",
			order = 1001,
			name = L["Remove element"],
			confirm = true,
			func = function()
				Fader:RemoveElement(name)
				Refresh()
			end,
		},
	}

	for index, rule in ipairs(element.rules) do
		local condition = Fader.conditions[rule.condition]
		args["rule" .. index] = {
			type = "group",
			inline = true,
			order = 20 + index,
			name = ("%d. %s"):format(index, condition and condition.name or rule.condition),
			hidden = function() return Fader:GetMode(element) ~= "custom" end,
			args = RuleArgs(element, rule, index),
		}
	end

	return {
		type = "group",
		order = order,
		name = name,
		args = args,
	}
end

function Fader:GetOptions()
	local args = {
		pick = {
			type = "execute",
			order = 1,
			width = "double",
			name = L["Pick a frame with the mouse"],
			desc = L["Works for Blizzard and addon windows. Hover over the window and press Enter."],
			func = function()
				FUI:CloseOptions()
				Fader:StartFramePicker(function(name)
					FUI:ShowOptions()
					AddAndShow(name)
				end)
			end,
		},
		common = {
			type = "select",
			order = 2,
			name = L["Common frames"],
			values = function()
				local values = {}
				for _, name in ipairs(COMMON_FRAMES) do
					if Fader:FrameExists(name) then
						values[name] = name
					end
				end
				return values
			end,
			get = function() return nil end,
			set = function(_, value) AddAndShow(value) end,
		},
		frameName = {
			type = "input",
			order = 3,
			name = L["Frame name"],
			desc = L["Global name of the frame. /fstack shows names in the game."],
			get = function() return newFrameName end,
			set = function(_, value) newFrameName = strtrim(value) end,
		},
		add = {
			type = "execute",
			order = 4,
			width = "half",
			name = L["Add"],
			func = function()
				AddAndShow(newFrameName)
				newFrameName = ""
			end,
		},
		note = {
			type = "description",
			order = 5,
			name = L["Only the opacity changes, so hidden elements can still be clicked."],
		},
	}

	local names = {}
	for name in pairs(self.db.profile.elements) do
		table.insert(names, name)
	end
	table.sort(names)
	for index, name in ipairs(names) do
		args["element_" .. name] = ElementGroup(name, self.db.profile.elements[name], 10 + index)
	end

	return {
		type = "group",
		name = self.title,
		childGroups = "tree",
		args = args,
	}
end
