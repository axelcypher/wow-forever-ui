local _, ns = ...
local FUI = _G.ForeverUI
local L = FUI.L

--[[
	Modul "Fader" (in den Optionen "Sichtbarkeit"): blendet UI-Elemente je nach Situation
	weich ein und aus.

	Ein Element ist ein Frame mit globalem Namen (z. B. "MinimapCluster"). Seine Sichtbarkeit
	wählt man über mode:
		"always", "never", "combat" (nur im Kampf), "nocombat" (außerhalb des Kampfes),
		"mouseover", "combatmouseover" (im Kampf oder bei Mausberührung) oder
		"custom" (eigene Regeln, siehe unten).
	Sichtbar heißt Deckkraft alpha, unsichtbar Deckkraft hiddenAlpha (Standard 0).

	Bei "custom" bestimmt die erste zutreffende Regel die Deckkraft, sonst gilt alpha:

		elements["ObjectiveTrackerFrame"] = {
			enabled = true,
			mode = "custom",
			alpha = 1,          -- Deckkraft, wenn keine Regel greift
			fadeIn = 0.3,       -- Sekunden für einen vollen Übergang 0 -> 1
			fadeOut = 0.6,      -- Sekunden für einen vollen Übergang 1 -> 0
			rules = {
				{ condition = "combat", alpha = 0 },
				{ condition = "instance", value = "raid", negate = true, alpha = 0.5 },
			},
		}

	Der Fader ändert nur die Deckkraft (SetAlpha), das ist auch im Kampf erlaubt.
	Ausgeblendete Elemente bleiben daher anklickbar.
]]

local Fader = FUI:NewSuiteModule("Fader", "AceEvent-3.0")
Fader.title = L["Visibility"]
Fader.description = L["Fades UI elements in and out depending on the situation (combat, zone, resting, ...)."]
ns.Fader = Fader

-- Einfache Sichtbarkeits-Modi; "custom" nutzt die Regeln des Elements
Fader.MODES = {
	always = {},
	never = { hidden = true },
	combat = { conditions = { "combat" } },
	nocombat = { conditions = { "combat" }, negate = true },
	mouseover = { conditions = { "mouseover" } },
	combatmouseover = { conditions = { "combat", "mouseover" } },
}
Fader.MODE_ORDER = { "always", "never", "combat", "nocombat", "mouseover", "combatmouseover", "custom" }

local POLL_INTERVAL = 0.2

local defaults = {
	profile = {
		elements = {},
	},
}

-- Bedingungen: Conditions.lua meldet sie über RegisterCondition an
Fader.conditions = {}
Fader.conditionOrder = {}

--[[
	def = {
		name = "Im Kampf",                 -- Anzeigename
		events = { "PLAYER_REGEN_DISABLED" }, -- Ereignisse, nach denen neu geprüft wird
		poll = false,                      -- true: alle POLL_INTERVAL Sekunden prüfen (kein passendes Ereignis)
		value = nil | "text" | "select",   -- braucht die Regel einen Wert?
		values = { key = "Anzeige" },      -- bei value = "select"
		current = function() end,          -- optional: aktueller Wert für "Aktuellen übernehmen"
		test = function(value, frame) return bool end,
	}
]]
function Fader:RegisterCondition(key, def)
	if not self.conditions[key] then
		table.insert(self.conditionOrder, key)
	end
	self.conditions[key] = def
end

-- --- Animation -------------------------------------------------------------------

local animations = {} -- [frame] = { from, to, elapsed, duration }

local driver = CreateFrame("Frame")
driver:Hide()
driver:SetScript("OnUpdate", function(self, elapsed)
	local active = false
	for frame, anim in pairs(animations) do
		anim.elapsed = anim.elapsed + elapsed
		local progress = anim.duration > 0 and math.min(anim.elapsed / anim.duration, 1) or 1
		frame:SetAlpha(anim.from + (anim.to - anim.from) * progress)
		if progress >= 1 then
			animations[frame] = nil
		else
			active = true
		end
	end
	if not active then
		self:Hide()
	end
end)

-- duration gilt für einen vollen Übergang; kürzere Wege gehen anteilig schneller
local function FadeTo(frame, target, duration)
	local anim = animations[frame]
	if anim and anim.to == target then return end

	local current = frame:GetAlpha()
	if not anim and math.abs(current - target) < 0.01 then return end

	animations[frame] = {
		from = current,
		to = target,
		elapsed = 0,
		duration = (duration or 0) * math.abs(target - current),
	}
	driver:Show()
end

-- --- Verwaltete Frames -----------------------------------------------------------

local originals = {} -- [frame] = Deckkraft vor der ersten Übernahme
local targets = {}   -- [frame] = zuletzt berechnete Ziel-Deckkraft
local hooked = {}

local function Manage(frame)
	if originals[frame] == nil then
		originals[frame] = frame:GetAlpha()
	end
	-- Manche Blizzard-Frames setzen ihre Deckkraft beim Einblenden zurück
	if not hooked[frame] and frame.HookScript then
		hooked[frame] = true
		frame:HookScript("OnShow", function(self)
			if targets[self] and Fader:IsEnabled() then
				animations[self] = nil
				self:SetAlpha(targets[self])
			end
		end)
	end
end

local function Restore(frame)
	animations[frame] = nil
	targets[frame] = nil
	if originals[frame] ~= nil then
		frame:SetAlpha(originals[frame])
		originals[frame] = nil
	end
end

local function GetFrame(name)
	local frame = _G[name]
	if type(frame) == "table" and type(frame.SetAlpha) == "function" and type(frame.GetAlpha) == "function" then
		return frame
	end
end

-- --- Auswertung ------------------------------------------------------------------

local function RuleMatches(rule, frame)
	local condition = Fader.conditions[rule.condition]
	if not condition then return false end
	local ok, result = pcall(condition.test, rule.value, frame)
	if not ok then return false end
	return (result and true or false) ~= (rule.negate and true or false)
end

local function TestCondition(key, frame)
	local condition = Fader.conditions[key]
	if not condition then return false end
	local ok, result = pcall(condition.test, nil, frame)
	return ok and result and true or false
end

-- Ältere Elemente ohne mode stammen aus der Regel-Zeit
function Fader:GetMode(element)
	return element.mode or "custom"
end

function Fader:EvaluateElement(element, frame)
	local mode = self:GetMode(element)
	local definition = self.MODES[mode]
	if definition then
		local hiddenAlpha = element.hiddenAlpha or 0
		if definition.hidden then return hiddenAlpha end
		if not definition.conditions then return element.alpha end
		local active = false
		for _, key in ipairs(definition.conditions) do
			if TestCondition(key, frame) then
				active = true
				break
			end
		end
		if definition.negate then active = not active end
		return active and element.alpha or hiddenAlpha
	end

	for _, rule in ipairs(element.rules) do
		if RuleMatches(rule, frame) then
			return rule.alpha
		end
	end
	return element.alpha
end

-- Braucht das Element regelmäßiges Prüfen (Maus, Fliegen, Bewegung ...)?
function Fader:NeedsPolling(element)
	local definition = self.MODES[self:GetMode(element)]
	local keys = {}
	if definition then
		keys = definition.conditions or {}
	else
		for _, rule in ipairs(element.rules) do table.insert(keys, rule.condition) end
	end
	for _, key in ipairs(keys) do
		local condition = self.conditions[key]
		if condition and condition.poll then return true end
	end
	return false
end

function Fader:UpdateAll()
	if not self:IsEnabled() then return end
	local needsPoll = false

	for name, element in pairs(self.db.profile.elements) do
		local frame = GetFrame(name)
		if frame and element.enabled then
			Manage(frame)
			if self:NeedsPolling(element) then
				needsPoll = true
			end
			local target = self:EvaluateElement(element, frame)
			targets[frame] = target
			local duration = target > frame:GetAlpha() and element.fadeIn or element.fadeOut
			FadeTo(frame, target, duration)
		elseif frame and originals[frame] ~= nil then
			Restore(frame)
		end
	end

	self:SetPolling(needsPoll)
end

-- Viele Ereignisse kommen gebündelt; ausgewertet wird einmal im nächsten Frame.
function Fader:RequestUpdate()
	if self.updatePending then return end
	self.updatePending = true
	C_Timer.After(0, function()
		self.updatePending = false
		self:UpdateAll()
	end)
end

function Fader:SetPolling(enabled)
	if enabled and not self.ticker then
		self.ticker = C_Timer.NewTicker(POLL_INTERVAL, function() self:UpdateAll() end)
	elseif not enabled and self.ticker then
		self.ticker:Cancel()
		self.ticker = nil
	end
end

-- --- Elemente verwalten ----------------------------------------------------------

function Fader:AddElement(name)
	if self.db.profile.elements[name] then return self.db.profile.elements[name] end
	local element = { enabled = true, mode = "always", alpha = 1, hiddenAlpha = 0, fadeIn = 0.3, fadeOut = 0.5, rules = {} }
	self.db.profile.elements[name] = element
	self:RequestUpdate()
	return element
end

function Fader:RemoveElement(name)
	self.db.profile.elements[name] = nil
	local frame = GetFrame(name)
	if frame then
		Restore(frame)
	end
	self:RequestUpdate()
end

function Fader:AddRule(element)
	table.insert(element.rules, { condition = "combat", alpha = 1 })
	self:RequestUpdate()
end

function Fader:FrameExists(name)
	return GetFrame(name) ~= nil
end

-- --- Frame-Auswahl per Maus ------------------------------------------------------
-- Funktioniert für Blizzard- und Addon-Fenster gleichermaßen: Maus über das Fenster,
-- Enter übernimmt, Pfeil hoch/runter wechselt zum übergeordneten/untergeordneten
-- benannten Frame, Esc bricht ab.

local picker

local function GetMouseFocusFrame()
	if GetMouseFoci then
		local foci = GetMouseFoci()
		return foci and foci[1]
	end
	return GetMouseFocus and GetMouseFocus()
end

-- Alle benannten Frames vom Frame unter der Maus bis hoch zu UIParent
local function CollectNamedAncestors(frame)
	local list = {}
	while frame and frame ~= UIParent and frame ~= WorldFrame do
		local name = frame.GetName and frame:GetName()
		if name and _G[name] == frame then
			table.insert(list, name)
		end
		frame = frame.GetParent and frame:GetParent()
	end
	return list
end

local function CreatePicker()
	local frame = CreateFrame("Frame", nil, UIParent)
	frame:SetFrameStrata("TOOLTIP")
	frame:EnableKeyboard(true)
	frame:Hide()

	local highlight = CreateFrame("Frame", nil, UIParent)
	highlight:SetFrameStrata("TOOLTIP")
	highlight:EnableMouse(false)
	highlight.texture = highlight:CreateTexture(nil, "OVERLAY")
	highlight.texture:SetAllPoints()
	highlight.texture:SetColorTexture(0.25, 0.78, 0.92, 0.35)
	highlight:Hide()
	frame.highlight = highlight

	frame.level = 1
	frame:SetScript("OnUpdate", function(self)
		-- Tastatur-Weitergabe ist im Kampf geschützt: Auswahl dann abbrechen
		if InCombatLockdown() then
			self:Finish(nil)
			return
		end
		local focus = GetMouseFocusFrame()
		if focus ~= self.focus then
			self.focus = focus
			self.candidates = CollectNamedAncestors(focus)
			self.level = 1
		end
		local name = self.candidates and self.candidates[self.level]
		self.current = name

		GameTooltip:SetOwner(UIParent, "ANCHOR_CURSOR")
		GameTooltip:SetText(name or L["No named frame here"])
		GameTooltip:AddLine(L["Enter: add  |  Up/Down: parent/child frame  |  Esc: cancel"], 1, 1, 1, true)
		GameTooltip:Show()

		local target = name and _G[name]
		if target and target.GetCenter and target:GetCenter() then
			highlight:ClearAllPoints()
			highlight:SetAllPoints(target)
			highlight:Show()
		else
			highlight:Hide()
		end
	end)

	frame:SetScript("OnKeyDown", function(self, key)
		if key == "ENTER" then
			self:SetPropagateKeyboardInput(false)
			self:Finish(self.current)
		elseif key == "ESCAPE" then
			self:SetPropagateKeyboardInput(false)
			self:Finish(nil)
		elseif key == "UP" and self.candidates and self.level < #self.candidates then
			self:SetPropagateKeyboardInput(false)
			self.level = self.level + 1
		elseif key == "DOWN" and self.level > 1 then
			self:SetPropagateKeyboardInput(false)
			self.level = self.level - 1
		else
			self:SetPropagateKeyboardInput(true)
		end
	end)

	function frame:Finish(name)
		self:Hide()
		highlight:Hide()
		GameTooltip:Hide()
		local callback = self.callback
		self.callback, self.focus, self.candidates = nil, nil, nil
		if callback then
			callback(name)
		end
	end

	return frame
end

-- callback(name) bekommt den gewählten Frame-Namen oder nil bei Abbruch
function Fader:StartFramePicker(callback)
	if InCombatLockdown() then
		FUI:Print(L["Not available in combat."])
		return
	end
	picker = picker or CreatePicker()
	picker.callback = callback
	picker:Show()
end

-- --- Lebenszyklus ----------------------------------------------------------------

function Fader:OnInitialize()
	self.db = FUI.db:RegisterNamespace("Fader", defaults)
	FUI.db.RegisterCallback(self, "OnProfileChanged", "OnProfileChanged")
	FUI.db.RegisterCallback(self, "OnProfileCopied", "OnProfileChanged")
	FUI.db.RegisterCallback(self, "OnProfileReset", "OnProfileChanged")
end

function Fader:OnEnable()
	local events = { ADDON_LOADED = true, PLAYER_ENTERING_WORLD = true }
	for _, condition in pairs(self.conditions) do
		for _, event in ipairs(condition.events or {}) do
			events[event] = true
		end
	end
	for event in pairs(events) do
		-- Unbekannte Ereignisse (anderer Client-Stand) würden sonst einen Fehler werfen
		pcall(self.RegisterEvent, self, event, "RequestUpdate")
	end
	self:RequestUpdate()
end

function Fader:OnDisable()
	self:SetPolling(false)
	for frame in pairs(originals) do
		Restore(frame)
	end
end

function Fader:OnProfileChanged()
	for frame in pairs(originals) do
		Restore(frame)
	end
	self:RequestUpdate()
end
