local _, ns = ...
local FUI = _G.ForeverUI
local L = FUI.L

-- Knopf im Mikromenü, der die Forever-UI-Optionen öffnet.
ns.Extras:RegisterFeature("optionsMicroButton", {
	name = L["Micro menu button"],
	desc = L["Adds a button to the micro menu that opens the Forever UI options."],
	default = true,
	enable = function()
		ns.MicroButtons:Create("options", {
			order = 10,
			icon = "Interface\\Icons\\INV_Misc_Gear_01",
			title = "Forever UI",
			tooltip = L["Open the Forever UI options."],
			onClick = function() FUI:OpenOptions() end,
		})
		ns.MicroButtons:SetShown("options", true)
	end,
	disable = function()
		ns.MicroButtons:SetShown("options", false)
	end,
})
