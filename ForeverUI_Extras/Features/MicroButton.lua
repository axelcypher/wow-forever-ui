local _, ns = ...
local FUI = _G.ForeverUI
local L = FUI.L

--[[
	Knopf im Mikromenü, der die Forever-UI-Optionen öffnet.

	Der Knopf hängt am Mikromenü (MicroMenu), blendet sich also mit ihm ein und aus
	(auch über den Fader). In das Layout des Mikromenüs greift er bewusst nicht ein:
	Er sitzt links neben dem am weitesten links stehenden Knopf und folgt, wenn
	Blizzard das Menü neu anordnet (hooksecurefunc verändert Blizzards Ablauf nicht).
]]

local button
local hooked = false

-- Am weitesten links stehender sichtbarer Knopf des Mikromenüs
local function FindLeftmostMicroButton()
	local leftmost, minLeft
	for _, child in ipairs({ MicroMenu:GetChildren() }) do
		if child ~= button and child:IsObjectType("Button") and child:IsShown() then
			local left = child:GetLeft()
			if left and (not minLeft or left < minLeft) then
				leftmost, minLeft = child, left
			end
		end
	end
	return leftmost
end

local function Reposition()
	if not button or not button:IsShown() then return end
	local anchor = FindLeftmostMicroButton()
	button:ClearAllPoints()
	if anchor then
		button:SetSize(anchor:GetSize())
		button:SetPoint("RIGHT", anchor, "LEFT", -2, 0)
	else
		button:SetPoint("RIGHT", MicroMenu, "LEFT", -2, 0)
	end
end

local function CreateButton()
	local b = CreateFrame("Button", "ForeverUIMicroButton", MicroMenu)
	b:SetSize(32, 40)

	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetTexture("Interface\\Icons\\INV_Misc_Gear_01")
	b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	b.icon:SetPoint("TOPLEFT", 4, -6)
	b.icon:SetPoint("BOTTOMRIGHT", -4, 6)

	b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")

	-- Gedrückt-Effekt: Symbol leicht versetzen
	b:SetScript("OnMouseDown", function(self)
		self.icon:SetPoint("TOPLEFT", 5, -7)
		self.icon:SetPoint("BOTTOMRIGHT", -3, 5)
	end)
	b:SetScript("OnMouseUp", function(self)
		self.icon:SetPoint("TOPLEFT", 4, -6)
		self.icon:SetPoint("BOTTOMRIGHT", -4, 6)
	end)

	b:SetScript("OnClick", function() FUI:OpenOptions() end)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Forever UI")
		GameTooltip:AddLine(L["Open the Forever UI options."], 1, 1, 1, true)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", GameTooltip_Hide)
	return b
end

ns.Extras:RegisterFeature("microButton", {
	name = L["Micro menu button"],
	desc = L["Adds a button to the micro menu that opens the Forever UI options."],
	default = true,
	enable = function()
		if not MicroMenu then return end
		button = button or CreateButton()
		button:Show()
		if not hooked and MicroMenu.Layout then
			hooked = true
			hooksecurefunc(MicroMenu, "Layout", Reposition)
		end
		-- Die Blizzard-Knöpfe haben ihre Position evtl. erst im nächsten Frame
		Reposition()
		C_Timer.After(0, Reposition)
	end,
	disable = function()
		if button then
			button:Hide()
		end
	end,
})
