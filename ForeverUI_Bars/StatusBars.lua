local _, ns = ...
local Bars = ns.Bars
local FUI = _G.ForeverUI
local L = FUI.L

--[[
	1:1-Kopie von Blizzards Erfahrungs- und Zusatzleiste (Blizzard_StatusTrackingBar, Forever).

	Werte aus dem Forever-Client (Camelot/StatusTrackingBarConstants.lua):
	Container 1192 x 17, Leiste 3 px kleiner und unten links um 1/2 versetzt, 20 Segmente.
	Prioritäten wie bei Blizzard: Ehre 3 > Ruf 2 > Erfahrung 0. Die Leiste mit der höchsten
	Priorität kommt in den Haupt-Slot, die nächste in den Zweit-Slot. Im Forever-Client steht
	Erfahrung also im Zweit-Slot, sobald ein Ruf beobachtet wird.

	Nicht übernommen: die Gewinn-/Levelaufstieg-Animationen (Flipbooks) und der Tooltip
	der Erholungs-Markierung.
]]

local CONTAINER_HEIGHT = 17
local SIZE_ADJUSTMENT = 3
local NUM_SEGMENTS = 20

local ATLAS = {
	frame = "UI-HUD-ExperienceBar-Frame",
	background = "UI-HUD-ExperienceBar-Background",
	divider = "ui-hud-experiencebar-divider",
	prediction = "UI-HUD-ExperienceBar-Fill-Prediction",
	tick = "UI-HUD-ExperienceBar-Frame-Pip",
	tickHighlight = "UI-HUD-ExperienceBar-Frame-Pip-Mouseover",
	xp = "UI-HUD-ExperienceBar-Fill-Experience",
	rested = "UI-HUD-ExperienceBar-Fill-Rested",
	honor = "UI-HUD-ExperienceBar-Fill-Honor",
	majorFaction = "UI-HUD-ExperienceBar-Fill-Reputation-Faction-Blue",
}

-- Ruf-Füllung je Reaktionsstufe 1-8 (ReputationBarOverrides.lua)
local REPUTATION_FILLS = {
	"UI-HUD-ExperienceBar-Fill-Reputation-Faction-Red",
	"UI-HUD-ExperienceBar-Fill-Reputation-Faction-Red",
	"UI-HUD-ExperienceBar-Fill-Reputation-Faction-Orange",
	"UI-HUD-ExperienceBar-Fill-Reputation-Faction-Yellow",
	"UI-HUD-ExperienceBar-Fill-Reputation-Faction-Green",
	"UI-HUD-ExperienceBar-Fill-Reputation-Faction-Green",
	"UI-HUD-ExperienceBar-Fill-Reputation-Faction-Green",
	"UI-HUD-ExperienceBar-Fill-Reputation-Faction-Green",
}

local function FormatNumber(value)
	return BreakUpLargeNumbers and BreakUpLargeNumbers(value) or tostring(value)
end

-- --- Datenquellen ----------------------------------------------------------------
-- get() liefert { min, max, value, fill, text, prediction (0-1, optional) }

local function GetExperience()
	local current, maximum = UnitXP("player"), UnitXPMax("player")
	if maximum <= 0 then maximum = 1 end
	local exhaustion = GetXPExhaustion()
	local format = _G.XP_STATUS_BAR_TEXT or "XP %s / %s"
	return {
		min = 0,
		max = maximum,
		value = current,
		fill = GetRestState() == 1 and ATLAS.rested or ATLAS.xp,
		text = format:format(FormatNumber(current), FormatNumber(maximum)),
		prediction = exhaustion and exhaustion > 0 and (current + exhaustion) / maximum or nil,
	}
end

local function GetReputation()
	local data = C_Reputation.GetWatchedFactionData()
	local minimum, maximum, value = data.currentReactionThreshold, data.nextReactionThreshold, data.currentStanding
	local fill = REPUTATION_FILLS[data.reaction] or REPUTATION_FILLS[4]
	local factionID = data.factionID

	-- Freundschaften (z. B. Händler-Ruf) zählen eigene Stufen und nutzen Grün (Index 5)
	if factionID and C_GossipInfo and C_GossipInfo.GetFriendshipReputation then
		local friendship = C_GossipInfo.GetFriendshipReputation(factionID)
		if friendship and friendship.friendshipFactionID and friendship.friendshipFactionID > 0 then
			minimum = friendship.reactionThreshold or minimum
			maximum = friendship.nextThreshold or maximum
			value = friendship.standing or value
			fill = REPUTATION_FILLS[5]
		end
	end

	-- Paragon: Fortschritt innerhalb der aktuellen Paragon-Runde, blaue Füllung
	if factionID and C_Reputation.IsFactionParagonForCurrentPlayer
		and C_Reputation.IsFactionParagonForCurrentPlayer(factionID) then
		local current, threshold = C_Reputation.GetFactionParagonInfo(factionID)
		if current and threshold and threshold > 0 then
			minimum, maximum, value = 0, threshold, current % threshold
			fill = ATLAS.majorFaction
		end
	end

	local capped = not maximum or maximum <= minimum
	if capped then
		minimum, maximum, value = 0, 1, 1
	end
	return {
		min = minimum,
		max = maximum,
		value = value,
		fill = fill,
		text = capped and data.name
			or ("%s %s / %s"):format(data.name, FormatNumber(value - minimum), FormatNumber(maximum - minimum)),
	}
end

local function GetHonor()
	local current, maximum = UnitHonor("player"), UnitHonorMax("player")
	if maximum <= 0 then maximum = 1 end
	return {
		min = 0,
		max = maximum,
		value = current,
		fill = ATLAS.honor,
		text = ("%s %s / %s"):format(_G.HONOR or "Honor", FormatNumber(current), FormatNumber(maximum)),
	}
end

local SOURCES = {
	{
		key = "honor",
		priority = 3,
		canShow = function()
			return (IsWatchingHonorAsXP and IsWatchingHonorAsXP())
				or (C_PvP and C_PvP.IsActiveBattlefield and C_PvP.IsActiveBattlefield())
				or (IsInActiveWorldPVP and IsInActiveWorldPVP())
		end,
		get = GetHonor,
	},
	{
		key = "reputation",
		priority = 2,
		canShow = function()
			local data = C_Reputation and C_Reputation.GetWatchedFactionData and C_Reputation.GetWatchedFactionData()
			return data and data.name and data.name ~= ""
		end,
		get = GetReputation,
	},
	{
		key = "experience",
		priority = 0,
		canShow = function()
			if GameRulesUtil and GameRulesUtil.CanShowExperienceBar then
				return GameRulesUtil.CanShowExperienceBar()
			end
			return not IsXPUserDisabled() and UnitLevel("player") < GetMaxLevelForPlayerExpansion()
		end,
		get = GetExperience,
	},
}

-- --- Leisten-Frames --------------------------------------------------------------

local containers = {} -- main, secondary

local function SetAtlasSafe(texture, atlas)
	if C_Texture.GetAtlasInfo(atlas) then
		texture:SetAtlas(atlas)
		return true
	end
	return false
end

local function UpdateTextVisibility(container)
	local show = container.mouseOver or GetCVarBool("xpBarText")
	container.text:SetShown(show and container.data ~= nil)
end

local function CreateContainer(name)
	local container = CreateFrame("Frame", name, UIParent)
	container:SetFrameStrata("MEDIUM")
	container:SetHeight(CONTAINER_HEIGHT)
	container:EnableMouse(true)
	container:Hide()

	local bar = CreateFrame("StatusBar", nil, container)
	bar:SetPoint("BOTTOMLEFT", container, "BOTTOMLEFT", 1, SIZE_ADJUSTMENT - 1)
	bar:SetHeight(CONTAINER_HEIGHT - SIZE_ADJUSTMENT)
	bar:SetStatusBarTexture(ATLAS.xp)
	bar:SetStatusBarColor(1, 1, 1)
	container.bar = bar

	container.background = bar:CreateTexture(nil, "BACKGROUND")
	container.background:SetAllPoints()
	SetAtlasSafe(container.background, ATLAS.background)

	-- Erholte EP als Vorschau hinter der Füllung
	container.prediction = bar:CreateTexture(nil, "ARTWORK", nil, -1)
	container.prediction:SetPoint("TOPLEFT")
	container.prediction:SetPoint("BOTTOMLEFT")
	SetAtlasSafe(container.prediction, ATLAS.prediction)
	container.prediction:Hide()

	-- Rahmen, Trenner, Markierung und Text liegen über der Füllung
	local overlay = CreateFrame("Frame", nil, container)
	overlay:SetAllPoints()
	overlay:SetFrameLevel(bar:GetFrameLevel() + 2)
	container.overlay = overlay

	container.frameTexture = overlay:CreateTexture(nil, "OVERLAY")
	container.frameTexture:SetAllPoints()
	SetAtlasSafe(container.frameTexture, ATLAS.frame)

	container.dividers = {}
	for i = 1, NUM_SEGMENTS - 1 do
		local divider = overlay:CreateTexture(nil, "OVERLAY", nil, -1)
		divider:SetSize(3, 10)
		SetAtlasSafe(divider, ATLAS.divider)
		container.dividers[i] = divider
	end

	container.tick = overlay:CreateTexture(nil, "OVERLAY", nil, 1)
	container.tick:SetSize(10, 14)
	SetAtlasSafe(container.tick, ATLAS.tick)
	container.tick:Hide()

	container.text = overlay:CreateFontString(nil, "OVERLAY", "TextStatusBarText")
	container.text:SetPoint("CENTER", 0, 1)
	container.text:Hide()

	-- Weiches Auffüllen statt Springen (Blizzard: GradualAnimatedStatusBar)
	container:SetScript("OnUpdate", function(self, elapsed)
		if not self.targetValue then return end
		local current = self.bar:GetValue()
		local diff = self.targetValue - current
		if math.abs(diff) < 0.5 then
			self.bar:SetValue(self.targetValue)
			self.targetValue = nil
		else
			self.bar:SetValue(current + diff * math.min(1, elapsed * 6))
		end
	end)

	container:SetScript("OnEnter", function(self)
		self.mouseOver = true
		UpdateTextVisibility(self)
	end)
	container:SetScript("OnLeave", function(self)
		self.mouseOver = false
		UpdateTextVisibility(self)
	end)

	return container
end

local function LayoutContainer(container, width)
	container:SetWidth(width)
	local barWidth = width - SIZE_ADJUSTMENT
	container.bar:SetWidth(barWidth)
	container.barWidth = barWidth
	for i, divider in ipairs(container.dividers) do
		divider:ClearAllPoints()
		divider:SetPoint("CENTER", container.bar, "LEFT", barWidth * i / NUM_SEGMENTS, 0)
	end
end

local function ShowData(container, data)
	local previousMax = container.data and container.data.max
	local previousFill = container.data and container.data.fill
	container.data = data

	if data.fill ~= previousFill then
		container.bar:SetStatusBarTexture(data.fill)
	end
	container.bar:SetMinMaxValues(data.min, data.max)
	-- Neue Stufe oder andere Quelle: direkt setzen, sonst weich auffüllen
	if previousMax ~= data.max then
		container.bar:SetValue(data.value)
		container.targetValue = nil
	else
		container.targetValue = data.value
	end

	container.text:SetText(data.text)
	UpdateTextVisibility(container)

	-- Erholungs-Vorschau und Markierung (ExpBar.lua): Markierung nur zwischen 1 % und 99 %
	local range = data.max - data.min
	if data.prediction and range > 0 then
		local ratio = math.min(data.prediction, 1)
		container.prediction:SetWidth(math.max(1, container.barWidth * ratio))
		container.prediction:Show()
		container.tick:ClearAllPoints()
		container.tick:SetPoint("CENTER", container.bar, "LEFT", container.barWidth * ratio, 0)
		container.tick:SetShown(ratio > 0.01 and ratio < 0.99)
	else
		container.prediction:Hide()
		container.tick:Hide()
	end
end

-- --- Aktualisieren ---------------------------------------------------------------

local eventFrame = CreateFrame("Frame")
local active = false

local EVENTS = {
	"PLAYER_ENTERING_WORLD", "PLAYER_XP_UPDATE", "UPDATE_EXHAUSTION", "PLAYER_LEVEL_UP",
	"PLAYER_UPDATE_RESTING", "UPDATE_FACTION", "MAJOR_FACTION_RENOWN_LEVEL_CHANGED",
	"ENABLE_XP_GAIN", "DISABLE_XP_GAIN", "CVAR_UPDATE", "HONOR_XP_UPDATE",
	"ZONE_CHANGED", "ZONE_CHANGED_NEW_AREA", "PLAYER_MAX_LEVEL_UPDATE",
}

local function Update()
	if not active then return end
	local shown = {}
	for _, source in ipairs(SOURCES) do
		local ok, canShow = pcall(source.canShow)
		if ok and canShow then
			table.insert(shown, source)
		end
	end
	table.sort(shown, function(a, b) return a.priority > b.priority end)

	for index, key in ipairs({ "main", "secondary" }) do
		local container = containers[key]
		local source = shown[index]
		local ok, data = false, nil
		if source then
			ok, data = pcall(source.get)
		end
		if ok and data then
			ShowData(container, data)
			container:Show()
		elseif Bars:IsPreviewing() then
			container:Show() -- Platzhalter im Edit Mode
		else
			container.data = nil
			container:Hide()
		end
	end
end

eventFrame:SetScript("OnEvent", function(_, event, arg1)
	if event == "UNIT_LEVEL" and arg1 ~= "player" then return end
	if event == "CVAR_UPDATE" then
		for _, container in pairs(containers) do UpdateTextVisibility(container) end
	end
	Update()
end)

-- Gemeinsame Skalierung beider Leisten, auch als Regler im Edit-Mode-Dialog
local scaleSetting = {
	get = function() return Bars.db.profile.status.scale end,
	set = function(value)
		Bars.db.profile.status.scale = value
		Bars:RefreshAll()
	end,
	min = 0.5, max = 2, step = 0.05,
	default = ns.defaults.profile.status.scale,
}

local LABELS = {
	main = L["Main status bar"],
	secondary = L["Secondary status bar"],
}

local function Create()
	if containers.main then return end
	containers.main = CreateContainer("ForeverUIStatusBarMain")
	containers.secondary = CreateContainer("ForeverUIStatusBarSecondary")

	-- Breite und Skalierung vor dem Anmelden setzen, damit die Position stimmt
	local settings = Bars.db.profile.status
	for _, key in ipairs({ "main", "secondary" }) do
		local container = containers[key]
		container:SetScale(settings.scale)
		LayoutContainer(container, settings.width)
		FUI.Positions:Register(ns.POSITION_KEYS[key], container,
			function() return Bars.db.profile.status[key] end,
			ns.defaults.profile.status[key],
			{ label = "Forever UI: " .. LABELS[key], scale = scaleSetting })
	end
end

table.insert(ns.parts, {
	key = "status",
	Enable = function()
		Create()
		if active then return end
		active = true
		for _, event in ipairs(EVENTS) do
			pcall(eventFrame.RegisterEvent, eventFrame, event)
		end
		pcall(eventFrame.RegisterUnitEvent, eventFrame, "UNIT_LEVEL", "player")
	end,
	Disable = function()
		active = false
		eventFrame:UnregisterAllEvents()
		for _, container in pairs(containers) do container:Hide() end
	end,
	Refresh = function()
		local settings = Bars.db.profile.status
		for _, key in ipairs({ "main", "secondary" }) do
			local container = containers[key]
			container:SetScale(settings.scale)
			LayoutContainer(container, settings.width)
			FUI.Positions:Apply(ns.POSITION_KEYS[key])
		end
		Update()
	end,
	SetPreview = function()
		Update()
	end,
})
