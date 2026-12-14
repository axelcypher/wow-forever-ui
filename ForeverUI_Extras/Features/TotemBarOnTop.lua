local _, ns = ...
local FUI = _G.ForeverUI
local L = FUI.L

--[[
	Totemleiste der Schamanen über anderen Fenstern (z. B. Rahmen von Heil-Addons).

	Blizzards MultiCastActionBarFrame und seine Knöpfe liegen in Strata MEDIUM, wo andere
	Addons sie verdecken können. Das Feature hebt die Leiste samt allen Kindern auf HIGH;
	Kinder, die schon höher liegen (z. B. das Aufklappmenü), bleiben, wie sie sind.

	- Die Leiste ist geschützt: Strata nur außerhalb des Kampfes ändern, sonst nach
	  PLAYER_REGEN_ENABLED.
	- Neu gesetzt beim Betreten der Welt (über Extras:ApplyFeatures), bei
	  UPDATE_MULTI_CAST_ACTIONBAR und beim Einblenden der Leiste.
	- Ausschalten stellt die ursprüngliche Strata jedes Frames wieder her.
]]

local KEY = "totemBarOnTop"
local STRATA = "HIGH"
local RANK = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8 }

local enabled = false
local original = {} -- [frame] = Strata vor dem Anheben
local eventFrame = CreateFrame("Frame")
local hooked = false

local function Raise(frame)
	local current = frame:GetFrameStrata()
	if (RANK[current] or 0) < RANK[STRATA] then
		if original[frame] == nil then
			original[frame] = current
		end
		frame:SetFrameStrata(STRATA)
	end
	for _, child in ipairs({ frame:GetChildren() }) do
		Raise(child)
	end
end

local function Apply()
	local bar = _G.MultiCastActionBarFrame
	if not enabled or not bar then return end
	if InCombatLockdown() then
		eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
		return
	end
	Raise(bar)
end

local function Restore()
	if InCombatLockdown() then
		eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
		return
	end
	for frame, strata in pairs(original) do
		frame:SetFrameStrata(strata)
	end
	original = {}
end

eventFrame:SetScript("OnEvent", function(self, event)
	if event == "PLAYER_REGEN_ENABLED" then
		self:UnregisterEvent("PLAYER_REGEN_ENABLED")
		if enabled then Apply() else Restore() end
	else
		Apply()
	end
end)

ns.Extras:RegisterFeature(KEY, {
	name = L["Totem bar on top"],
	desc = L["Raises the shaman totem bar above other windows, e.g. the frames of healing addons."],
	default = true,
	isAvailable = function() return _G.MultiCastActionBarFrame ~= nil end,
	enable = function()
		enabled = true
		eventFrame:RegisterEvent("UPDATE_MULTI_CAST_ACTIONBAR")
		if not hooked and _G.MultiCastActionBarFrame then
			hooked = true
			_G.MultiCastActionBarFrame:HookScript("OnShow", Apply)
		end
		Apply()
	end,
	disable = function()
		enabled = false
		eventFrame:UnregisterEvent("UPDATE_MULTI_CAST_ACTIONBAR")
		Restore()
	end,
})
