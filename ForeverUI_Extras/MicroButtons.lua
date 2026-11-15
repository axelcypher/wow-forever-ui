local _, ns = ...

--[[
	Eigene Knöpfe im Mikromenü.

	Die Knöpfe hängen am Mikromenü (MicroMenu) und blenden sich mit ihm ein und aus
	(auch über den Fader). In Blizzards Grid-Layout greifen sie bewusst nicht ein (kein
	layoutIndex, sonst liefe Blizzards Edit-Mode-Layout über Addon-Werte): Sie reihen sich
	links neben dem am weitesten links stehenden Blizzard-Knopf auf (bei senkrechtem Menü
	darüber) und folgen, wenn Blizzard das Menü neu anordnet (hooksecurefunc).

	Aussehen wie Blizzards Knöpfe (Blizzard_MicroMenu, Branch "forever"):
	  - Hintergrund UI-HUD-MicroMenu-ButtonBG-Up/-Down
	  - mit Atlas: UI-HUD-MicroMenu-<Name>-Up/-Down/-Mouseover (wie LoadMicroButtonTextures)
	  - mit Symbol: wie der Charakter-Knopf (Porträt-Maske, Schatten, Gedrückt-Rahmen)
	Rahmen und Hintergrund des Menüs (MicroMenu.BorderArt, darauf verankert BackgroundArt)
	werden bis über die eigenen Knöpfe gezogen.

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

-- Blizzards Abstand im Grid (MicroMenuTemplate: childXPadding/childYPadding = -5)
local OVERLAP = 5
-- Abstand des Rahmens zu den Knöpfen (MainMenuBarMicroMenu.xml, Camelot)
local BORDER_INSET = 8

local buttons = {} -- [key] = Button
local hooked = false
local borderOriginal -- ursprünglicher TOPLEFT-Anker von MicroMenu.BorderArt

local function AtlasExists(atlas)
	return atlas and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) ~= nil
end

local function IsHorizontal()
	return MicroMenu.isHorizontal ~= false
end

-- Äußerster sichtbarer Blizzard-Knopf: links (waagerecht) bzw. oben (senkrecht).
-- Nur Kinder mit layoutIndex zählen (wie MicroMenuMixin:GetEdgeButton): das sind genau
-- Blizzards Knöpfe, nicht unsere oder fremde Frames am MicroMenu.
local function FindEdgeBlizzardButton()
	local horizontal = IsHorizontal()
	local edge, best
	for _, child in ipairs({ MicroMenu:GetChildren() }) do
		if child.layoutIndex and child:IsShown() then
			local value
			if horizontal then
				value = child:GetLeft()
			else
				value = child:GetTop()
				value = value and -value
			end
			if value and (not best or value < best) then
				edge, best = child, value
			end
		end
	end
	return edge
end

-- --- Rahmen des Menüs --------------------------------------------------------------

local function SaveBorderAnchor(border)
	if borderOriginal then return end
	for i = 1, border:GetNumPoints() do
		local point, relativeTo, relativePoint, x, y = border:GetPoint(i)
		if point == "TOPLEFT" then
			borderOriginal = { point, relativeTo, relativePoint, x, y }
			return
		end
	end
	borderOriginal = { "TOPLEFT", MicroMenu, "TOPLEFT", -BORDER_INSET, BORDER_INSET }
end

-- Zieht die obere linke Ecke des Rahmens bis zum äußersten eigenen Knopf. Die untere
-- rechte Ecke bleibt bei Blizzard; BackgroundArt hängt am Rahmen und wächst mit.
local function UpdateBorder(outermost)
	local border = MicroMenu.BorderArt
	if not border then return end
	SaveBorderAnchor(border)
	if outermost then
		border:SetPoint("TOPLEFT", outermost, "TOPLEFT", -BORDER_INSET, BORDER_INSET)
	else
		border:SetPoint(unpack(borderOriginal))
	end
end

-- --- Anordnung ---------------------------------------------------------------------

local function Layout()
	if not MicroMenu then return end

	local shown = {}
	for _, button in pairs(buttons) do
		if button:IsShown() then
			table.insert(shown, button)
		end
	end
	table.sort(shown, function(a, b) return a.order < b.order end)

	local anchor = FindEdgeBlizzardButton()
	local width, height = 32, 40
	if anchor then
		width, height = anchor:GetSize()
	end
	local horizontal = IsHorizontal()

	local previous = anchor
	for _, button in ipairs(shown) do
		button:SetSize(width, height)
		button:ClearAllPoints()
		if horizontal then
			if previous then
				button:SetPoint("RIGHT", previous, "LEFT", OVERLAP, 0)
			else
				button:SetPoint("RIGHT", MicroMenu, "LEFT", OVERLAP, 0)
			end
		else
			if previous then
				button:SetPoint("BOTTOM", previous, "TOP", 0, -OVERLAP)
			else
				button:SetPoint("BOTTOM", MicroMenu, "TOP", 0, -OVERLAP)
			end
		end
		previous = button
	end

	UpdateBorder(shown[#shown])
end

-- --- Aussehen ----------------------------------------------------------------------

local function CreateBackground(button)
	button.Background = button:CreateTexture(nil, "BACKGROUND")
	button.Background:SetAtlas("UI-HUD-MicroMenu-ButtonBG-Up", true)
	button.Background:SetPoint("CENTER")

	button.PushedBackground = button:CreateTexture(nil, "BACKGROUND")
	button.PushedBackground:SetAtlas("UI-HUD-MicroMenu-ButtonBG-Down", true)
	button.PushedBackground:SetPoint("CENTER")
	button.PushedBackground:Hide()
end

local function SetIconPoints(button, pushed)
	button.Icon:ClearAllPoints()
	button.Icon:SetPoint("TOPLEFT", 7, -7)
	if pushed then
		button.Icon:SetPoint("BOTTOMRIGHT", -6, 5)
	else
		button.Icon:SetPoint("BOTTOMRIGHT", -7, 7)
	end
	button.IconMask:ClearAllPoints()
	button.IconMask:SetPoint("CENTER", pushed and 2 or 0, pushed and -2 or 0)
end

-- Wie Blizzards SetPushed/SetNormal
local function SetPushed(button, pushed)
	button.Background:SetShown(not pushed)
	button.PushedBackground:SetShown(pushed)
	button:SetButtonState(pushed and "PUSHED" or "NORMAL", pushed)

	if button.atlas then
		if pushed then
			button:SetHighlightAtlas(button.atlas .. "-Down", "ADD")
			button:GetHighlightTexture():SetAlpha(0.5)
		else
			button:SetHighlightAtlas(button.atlas .. "-Mouseover", "BLEND")
			button:GetHighlightTexture():SetAlpha(1)
		end
	else
		button.PushedShadow:SetShown(pushed)
		SetIconPoints(button, pushed)
	end
end

local function StyleWithAtlas(button, atlas)
	button.atlas = atlas
	button:SetNormalAtlas(atlas .. "-Up")
	button:SetPushedAtlas(atlas .. "-Down")
	button:SetHighlightAtlas(atlas .. "-Mouseover", "BLEND")
end

-- Symbol-Ausschnitt: Die Fläche ist 18x26 groß (Knopf 32x40, je 7 Pixel Rand), das
-- Symbol quadratisch. Seitlich stärker beschneiden, damit es nicht gestreckt wirkt.
local ICON_COORDS = { 0.21, 0.79, 0.08, 0.92 }

-- Symbol im Stil des Charakter-Knopfs (dort steht das Porträt)
local function StyleWithIcon(button, icon)
	button.Shadow = button:CreateTexture(nil, "BORDER")
	button.Shadow:SetAtlas("UI-HUD-MicroMenu-Portrait-Shadow", true)
	button.Shadow:SetPoint("CENTER")

	button.Icon = button:CreateTexture(nil, "ARTWORK")
	button.Icon:SetTexture(icon)
	button.Icon:SetTexCoord(unpack(ICON_COORDS))

	button.IconMask = button:CreateMaskTexture()
	button.IconMask:SetAtlas("UI-HUD-MicroMenu-Portrait-Mask")
	button.IconMask:SetSize(35, 65)
	button.Icon:AddMaskTexture(button.IconMask)

	button.PushedShadow = button:CreateTexture(nil, "OVERLAY")
	button.PushedShadow:SetAtlas("UI-HUD-MicroMenu-Portrait-Down", true)
	button.PushedShadow:SetPoint("CENTER", 1, -4)
	button.PushedShadow:Hide()

	-- Hervorhebung: dasselbe Symbol, aufgehellt und genauso maskiert
	local highlight = button:CreateTexture(nil, "HIGHLIGHT")
	highlight:SetTexture(icon)
	highlight:SetTexCoord(unpack(ICON_COORDS))
	highlight:SetAllPoints(button.Icon)
	highlight:SetBlendMode("ADD")
	highlight:SetAlpha(0.35)
	highlight:AddMaskTexture(button.IconMask)

	SetIconPoints(button, false)
end

function MicroButtons:Create(key, def)
	if buttons[key] then return buttons[key] end
	if not MicroMenu then return nil end

	local button = CreateFrame("Button", "ForeverUIMicroButton_" .. key, MicroMenu)
	button.order = def.order or 100
	button:SetSize(32, 40)
	button:Hide()

	CreateBackground(button)
	if AtlasExists(def.atlas and def.atlas .. "-Up") then
		StyleWithAtlas(button, def.atlas)
	else
		StyleWithIcon(button, def.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
	end

	-- Gedrückt-Zustand wie bei Blizzard (MainMenuBarMicroButtonMixin:OnMouseDown/OnMouseUp):
	-- OnClick kommt erst nach OnMouseUp; setzt OnMouseUp den Zustand schon auf NORMAL
	-- zurück, bleibt der Klick aus. Darum setzt OnMouseUp nur zurück, wenn kein Klick
	-- folgt (Maus außerhalb losgelassen); sonst übernimmt das OnClick.
	-- Nur die linke Maustaste drückt den Knopf, denn nur sie löst OnClick aus
	-- (Standard LeftButtonUp) – sonst bliebe er nach einem Rechtsklick gedrückt.
	button:SetScript("OnMouseDown", function(self, mouseButton)
		if mouseButton == "LeftButton" and self:IsEnabled() then SetPushed(self, true) end
	end)
	button:SetScript("OnMouseUp", function(self)
		if not self:IsMouseOver() then SetPushed(self, false) end
	end)
	button:SetScript("OnClick", function(self)
		SetPushed(self, false)
		def.onClick()
	end)
	-- Falls der Knopf verschwindet, während die Maustaste noch gedrückt ist
	button:SetScript("OnHide", function(self)
		SetPushed(self, false)
	end)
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
