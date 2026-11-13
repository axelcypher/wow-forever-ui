local _, ns = ...

--[[
	Eigene Knöpfe im Mikromenü.

	Die Knöpfe hängen am Mikromenü (MicroMenu) und blenden sich mit ihm ein und aus
	(auch über den Fader). In Blizzards Layout greifen sie bewusst nicht ein: Sie reihen
	sich links neben dem am weitesten links stehenden Blizzard-Knopf auf und folgen,
	wenn Blizzard das Menü neu anordnet (hooksecurefunc verändert Blizzards Ablauf nicht).

		ns.MicroButtons:Create("dungeonJournal", {
			order = 1,                       -- kleiner = näher an den Blizzard-Knöpfen
			atlas = "UI-HUD-MicroMenu-...",  -- optional: Blizzard-Atlas (Basis ohne -Up/-Down/-Mouseover)
			icon = "Interface\\Icons\\...",  -- Ersatz, wenn es den Atlas im Client nicht gibt
			title = "...",                   -- Tooltip-Überschrift
			tooltip = "...",                 -- Tooltip-Text
			onClick = function() end,
		})
		ns.MicroButtons:SetShown("dungeonJournal", true)
]]

local MicroButtons = {}
ns.MicroButtons = MicroButtons

local buttons = {} -- [key] = Button
local hooked = false

local function AtlasExists(atlas)
	return atlas and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) ~= nil
end

-- Am weitesten links stehender sichtbarer Blizzard-Knopf des Mikromenüs
local function FindLeftmostBlizzardButton()
	local leftmost, minLeft
	for _, child in ipairs({ MicroMenu:GetChildren() }) do
		if not child.isForeverUI and child:IsObjectType("Button") and child:IsShown() then
			local left = child:GetLeft()
			if left and (not minLeft or left < minLeft) then
				leftmost, minLeft = child, left
			end
		end
	end
	return leftmost
end

local function Layout()
	if not MicroMenu then return end

	local shown = {}
	for _, button in pairs(buttons) do
		if button:IsShown() then
			table.insert(shown, button)
		end
	end
	table.sort(shown, function(a, b) return a.order < b.order end)

	local anchor = FindLeftmostBlizzardButton()
	local width, height = 32, 40
	if anchor then
		width, height = anchor:GetSize()
	end

	local previous = anchor
	for _, button in ipairs(shown) do
		button:SetSize(width, height)
		button:ClearAllPoints()
		if previous then
			button:SetPoint("RIGHT", previous, "LEFT", -2, 0)
		else
			button:SetPoint("RIGHT", MicroMenu, "LEFT", -2, 0)
		end
		previous = button
	end
end

local function StyleWithAtlas(button, atlas)
	button:SetNormalAtlas(atlas .. "-Up")
	button:SetPushedAtlas(atlas .. "-Down")
	button:SetHighlightAtlas(atlas .. "-Mouseover", "ADD")
end

local function StyleWithIcon(button, icon)
	button.icon = button:CreateTexture(nil, "ARTWORK")
	button.icon:SetTexture(icon)
	button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	button.icon:SetPoint("TOPLEFT", 4, -6)
	button.icon:SetPoint("BOTTOMRIGHT", -4, 6)
	button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")

	-- Gedrückt-Effekt: Symbol leicht versetzen
	button:SetScript("OnMouseDown", function(self)
		self.icon:SetPoint("TOPLEFT", 5, -7)
		self.icon:SetPoint("BOTTOMRIGHT", -3, 5)
	end)
	button:SetScript("OnMouseUp", function(self)
		self.icon:SetPoint("TOPLEFT", 4, -6)
		self.icon:SetPoint("BOTTOMRIGHT", -4, 6)
	end)
end

function MicroButtons:Create(key, def)
	if buttons[key] then return buttons[key] end
	if not MicroMenu then return nil end

	local button = CreateFrame("Button", "ForeverUIMicroButton_" .. key, MicroMenu)
	button.isForeverUI = true
	button.order = def.order or 100
	button:Hide()

	if AtlasExists(def.atlas and def.atlas .. "-Up") then
		StyleWithAtlas(button, def.atlas)
	else
		StyleWithIcon(button, def.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
	end

	button:SetScript("OnClick", function() def.onClick() end)
	button:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(def.title)
		if def.tooltip then
			GameTooltip:AddLine(def.tooltip, 1, 1, 1, true)
		end
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", GameTooltip_Hide)

	if not hooked and MicroMenu.Layout then
		hooked = true
		hooksecurefunc(MicroMenu, "Layout", Layout)
	end

	buttons[key] = button
	return button
end

function MicroButtons:SetShown(key, shown)
	local button = buttons[key]
	if not button then return end
	button:SetShown(shown)
	-- Die Blizzard-Knöpfe haben ihre Position evtl. erst im nächsten Frame
	Layout()
	C_Timer.After(0, Layout)
end
