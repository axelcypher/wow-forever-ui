local _, ns = ...
local Bars = ns.Bars
local FUI = _G.ForeverUI
local L = FUI.L

--[[
	1:1-Kopie von Blizzards Zauberleiste des Spielers (PlayerCastingBarFrame, Look "CLASSIC").

	Maße und Grafiken aus Blizzard_UIPanels_Game/Mainline/CastingBarFrame.xml (Forever):
	208 x 11, Hintergrund -1/+1, Rahmen -2/+2, Textfeld bis 12 px unter der Leiste,
	Funke 8 x 20, Text 185 x 16 bei TOP 0/-10, Zauberzeit 10 px rechts daneben.
	Zustände wie in CastingBarFrame.lua: Handwerk, nicht unterbrechbar, kanalisiert,
	normal; fehlgeschlagen/unterbrochen in Rot. Ausblenden: 0,2 s warten, 0,3 s ausblenden,
	nach Unterbrechung 1 s halten.

	Nicht übernommen: Partikel- und Glüheffekte, Aufladen-Stufen (Empowered) und das
	Wackeln bei Unterbrechung. Aufladbare Zauber laufen wie kanalisierte.
]]

local WIDTH, HEIGHT = 208, 11
local FADE_DELAY, FADE_DURATION, FAILED_HOLD = 0.2, 0.3, 1

local FILL = {
	standard = { "ui-castingbar-filling-standard", "ui-castingbar-full-standard" },
	channel = { "ui-castingbar-filling-channel", "ui-castingbar-full-channel" },
	uninterruptable = { "ui-castingbar-uninterruptable", "ui-castingbar-uninterruptable" },
	crafting = { "ui-castingbar-filling-applyingcrafting", "ui-castingbar-full-applyingcrafting" },
	interrupted = { "ui-castingbar-interrupted", "ui-castingbar-interrupted" },
}

-- Midnight-Client: Werte können "geheim" sein, dann dürfen Addons nicht damit rechnen
local function IsSecret(...)
	if not issecretvalue then return false end
	for i = 1, select("#", ...) do
		if issecretvalue((select(i, ...))) then return true end
	end
	return false
end

local function AtlasExists(atlas)
	return C_Texture.GetAtlasInfo(atlas) ~= nil
end

local bar
local eventFrame = CreateFrame("Frame")
local active = false

-- state: nil | "casting" | "channeling" | "finished" | "failed"
local cast = {}

local SetPreview -- weiter unten, wird schon von OnUpdate gebraucht

local function SetFill(kind, full)
	local atlas = FILL[kind] and FILL[kind][full and 2 or 1]
	if atlas and AtlasExists(atlas) then
		bar:SetStatusBarTexture(atlas)
		bar:SetStatusBarColor(1, 1, 1)
	else
		bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
		if kind == "interrupted" then
			bar:SetStatusBarColor(1, 0, 0)
		elseif kind == "channel" then
			bar:SetStatusBarColor(0, 1, 0)
		else
			bar:SetStatusBarColor(1, 0.7, 0)
		end
	end
end

local function BarKind(isTradeSkill, notInterruptible, isChannel)
	if isTradeSkill then return "crafting" end
	if notInterruptible then return "uninterruptable" end
	if isChannel then return "channel" end
	return "standard"
end

local function UpdateSpark()
	local minimum, maximum = bar:GetMinMaxValues()
	local range = maximum - minimum
	if range <= 0 then
		bar.spark:Hide()
		return
	end
	local ratio = (bar:GetValue() - minimum) / range
	bar.spark:ClearAllPoints()
	bar.spark:SetPoint("CENTER", bar, "LEFT", WIDTH * ratio, 0)
	bar.spark:Show()
end

local function ShowBar()
	bar.fadeStart = nil
	bar:SetAlpha(1)
	bar:Show()
end

-- Beginnt das Ausblenden nach delay Sekunden
local function FadeOutAfter(delay)
	bar.fadeStart = GetTime() + delay
end

local function StartCast(isChannel)
	local name, text, texture, startMS, endMS, isTradeSkill, castID, notInterruptible
	if isChannel then
		name, text, texture, startMS, endMS, isTradeSkill, notInterruptible = UnitChannelInfo("player")
	else
		name, text, texture, startMS, endMS, isTradeSkill, castID, notInterruptible = UnitCastingInfo("player")
	end
	if not name then return end
	-- Geheime Werte (einzelne Zauber im Midnight-Client): diesen Zauber nicht anzeigen
	if IsSecret(startMS, endMS, notInterruptible, isTradeSkill) then return end

	cast.state = isChannel and "channeling" or "casting"
	cast.castID = castID
	cast.startTime = startMS / 1000
	cast.endTime = endMS / 1000
	cast.kind = BarKind(isTradeSkill, notInterruptible, isChannel)

	SetFill(cast.kind, false)
	bar:SetMinMaxValues(0, cast.endTime - cast.startTime)
	bar:SetValue(isChannel and (cast.endTime - GetTime()) or (GetTime() - cast.startTime))
	bar.text:SetText(IsSecret(text) and "" or (text or name))
	bar.flash:Hide()
	bar.spark:SetAtlas("ui-castingbar-pip")
	UpdateSpark()
	ShowBar()
end

local function Finish()
	if cast.state ~= "casting" and cast.state ~= "channeling" then return end
	local _, maximum = bar:GetMinMaxValues()
	bar:SetValue(cast.state == "casting" and maximum or 0)
	SetFill(cast.kind, true)
	cast.state = "finished"
	bar.spark:Hide()
	bar.flash:SetAlpha(1)
	bar.flash:Show()
	bar.castTime:SetText("")
	FadeOutAfter(FADE_DELAY)
end

local function Fail(interrupted)
	if cast.state ~= "casting" and cast.state ~= "channeling" then return end
	cast.state = "failed"
	SetFill("interrupted", false)
	local _, maximum = bar:GetMinMaxValues()
	bar:SetValue(maximum)
	bar.spark:Hide()
	bar.flash:Hide()
	bar.castTime:SetText("")
	bar.text:SetText(interrupted and (_G.INTERRUPTED or "Interrupted") or (_G.FAILED or "Failed"))
	FadeOutAfter(FAILED_HOLD)
end

local function Refresh(isChannel)
	local name, startMS, endMS, _
	if isChannel then
		name, _, _, startMS, endMS = UnitChannelInfo("player")
	else
		name, _, _, startMS, endMS = UnitCastingInfo("player")
	end
	if not name or IsSecret(startMS, endMS) then return end
	cast.startTime, cast.endTime = startMS / 1000, endMS / 1000
	bar:SetMinMaxValues(0, cast.endTime - cast.startTime)
end

local function UpdateInterruptible(notInterruptible)
	if cast.state ~= "casting" and cast.state ~= "channeling" then return end
	cast.kind = notInterruptible and "uninterruptable" or (cast.state == "channeling" and "channel" or "standard")
	SetFill(cast.kind, false)
end

local function OnUpdate(self)
	local now = GetTime()
	if cast.state == "casting" then
		local value = now - cast.startTime
		local _, maximum = self:GetMinMaxValues()
		if value >= maximum then
			Finish()
			return
		end
		self:SetValue(value)
		if Bars.db.profile.cast.showCastTime then
			self.castTime:SetFormattedText("%.1f", maximum - value)
		end
		UpdateSpark()
	elseif cast.state == "channeling" then
		local value = cast.endTime - now
		if value <= 0 then
			Finish()
			return
		end
		self:SetValue(value)
		if Bars.db.profile.cast.showCastTime then
			self.castTime:SetFormattedText("%.1f", value)
		end
		UpdateSpark()
	end

	if self.fadeStart and now >= self.fadeStart then
		local progress = (now - self.fadeStart) / FADE_DURATION
		if progress >= 1 then
			self.fadeStart = nil
			cast.state = nil
			if Bars:IsPreviewing() then
				SetPreview(true) -- im Edit Mode wieder den Platzhalter zeigen
			else
				self:Hide()
			end
		else
			self:SetAlpha(1 - progress)
		end
	end
end

eventFrame:SetScript("OnEvent", function(_, event, _, castGUID)
	if event == "UNIT_SPELLCAST_START" then
		StartCast(false)
	elseif event == "UNIT_SPELLCAST_CHANNEL_START" or event == "UNIT_SPELLCAST_EMPOWER_START" then
		StartCast(true)
	elseif event == "UNIT_SPELLCAST_STOP" or event == "UNIT_SPELLCAST_CHANNEL_STOP"
		or event == "UNIT_SPELLCAST_EMPOWER_STOP" then
		-- Nur den laufenden Zauber beenden (STOP eines alten Zaubers ignorieren)
		if cast.state == "casting" and cast.castID and castGUID and not IsSecret(castGUID)
			and castGUID ~= cast.castID then
			return
		end
		Finish()
	elseif event == "UNIT_SPELLCAST_FAILED" or event == "UNIT_SPELLCAST_INTERRUPTED" then
		if cast.state == "casting" and cast.castID and castGUID and not IsSecret(castGUID)
			and castGUID ~= cast.castID then
			return
		end
		Fail(event == "UNIT_SPELLCAST_INTERRUPTED")
	elseif event == "UNIT_SPELLCAST_DELAYED" then
		Refresh(false)
	elseif event == "UNIT_SPELLCAST_CHANNEL_UPDATE" or event == "UNIT_SPELLCAST_EMPOWER_UPDATE" then
		Refresh(true)
	elseif event == "UNIT_SPELLCAST_INTERRUPTIBLE" then
		UpdateInterruptible(false)
	elseif event == "UNIT_SPELLCAST_NOT_INTERRUPTIBLE" then
		UpdateInterruptible(true)
	elseif event == "PLAYER_ENTERING_WORLD" then
		-- Nach Ladebildschirm/Reload: laufenden Zauber übernehmen
		if UnitChannelInfo("player") then
			StartCast(true)
		elseif UnitCastingInfo("player") then
			StartCast(false)
		end
	end
end)

local UNIT_EVENTS = {
	"UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_FAILED",
	"UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_DELAYED",
	"UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_CHANNEL_UPDATE", "UNIT_SPELLCAST_CHANNEL_STOP",
	"UNIT_SPELLCAST_EMPOWER_START", "UNIT_SPELLCAST_EMPOWER_UPDATE", "UNIT_SPELLCAST_EMPOWER_STOP",
	"UNIT_SPELLCAST_INTERRUPTIBLE", "UNIT_SPELLCAST_NOT_INTERRUPTIBLE",
}

local function Create()
	if bar then return end
	bar = CreateFrame("StatusBar", "ForeverUICastBar", UIParent)
	bar:SetSize(WIDTH, HEIGHT)
	bar:SetFrameStrata("HIGH")
	bar:Hide()
	SetFill("standard", false)

	local function Region(layer, sublevel, atlas)
		local texture = bar:CreateTexture(nil, layer, nil, sublevel)
		if atlas and AtlasExists(atlas) then texture:SetAtlas(atlas) end
		return texture
	end

	bar.textBorder = Region("BACKGROUND", 0, "ui-castingbar-textbox")
	bar.textBorder:SetPoint("TOPLEFT", 0, 0)
	bar.textBorder:SetPoint("BOTTOMRIGHT", 0, -12)

	bar.background = Region("BACKGROUND", 2, "ui-castingbar-background")
	bar.background:SetPoint("TOPLEFT", -1, 1)
	bar.background:SetPoint("BOTTOMRIGHT", 1, -1)

	bar.border = Region("ARTWORK", 4, "ui-castingbar-frame")
	bar.border:SetPoint("TOPLEFT", -2, 2)
	bar.border:SetPoint("BOTTOMRIGHT", 2, -2)

	bar.flash = Region("OVERLAY", 0, "ui-castingbar-full-glow-standard")
	bar.flash:SetBlendMode("ADD")
	bar.flash:SetPoint("TOPLEFT", -1, 1)
	bar.flash:SetPoint("BOTTOMRIGHT", 1, -1)
	bar.flash:Hide()

	bar.spark = Region("OVERLAY", 1, "ui-castingbar-pip")
	bar.spark:SetSize(8, 20)
	bar.spark:Hide()

	bar.text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	bar.text:SetSize(185, 16)
	bar.text:SetPoint("TOP", 0, -10)

	bar.castTime = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
	bar.castTime:SetPoint("LEFT", bar, "RIGHT", 10, 0)

	bar:SetScript("OnUpdate", OnUpdate)

	local settings = Bars.db.profile.cast
	bar:SetScale(settings.scale)
	FUI.Positions:Register(ns.POSITION_KEYS.cast, bar,
		function() return Bars.db.profile.cast.position end,
		ns.defaults.profile.cast.position,
		{
			label = "Forever UI: " .. L["Cast bar"],
			scale = {
				get = function() return Bars.db.profile.cast.scale end,
				set = function(value)
					Bars.db.profile.cast.scale = value
					Bars:RefreshAll()
				end,
				min = 0.5, max = 2, step = 0.05,
				default = ns.defaults.profile.cast.scale,
			},
		})
end

-- Platzhalter im Edit Mode: volle Leiste mit Namen, solange kein Zauber läuft
SetPreview = function(shown)
	if not bar or not active then return end
	if shown then
		if not cast.state then
			SetFill("standard", true)
			bar:SetMinMaxValues(0, 1)
			bar:SetValue(1)
			bar.text:SetText(L["Cast bar"])
			bar.castTime:SetText("")
			bar.spark:Hide()
			bar.flash:Hide()
			ShowBar()
		end
	elseif not cast.state then
		bar:Hide()
	end
end

table.insert(ns.parts, {
	key = "cast",
	Enable = function()
		Create()
		if active then return end
		active = true
		for _, event in ipairs(UNIT_EVENTS) do
			pcall(eventFrame.RegisterUnitEvent, eventFrame, event, "player")
		end
		eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
	end,
	Disable = function()
		active = false
		eventFrame:UnregisterAllEvents()
		cast.state = nil
		if bar then bar:Hide() end
	end,
	Refresh = function()
		local settings = Bars.db.profile.cast
		bar:SetScale(settings.scale)
		bar.castTime:SetShown(settings.showCastTime)
		FUI.Positions:Apply(ns.POSITION_KEYS.cast)
		if Bars:IsPreviewing() then SetPreview(true) end
	end,
	SetPreview = SetPreview,
})
