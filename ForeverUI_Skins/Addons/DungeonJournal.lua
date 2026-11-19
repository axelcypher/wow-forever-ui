local _, ns = ...

--[[
	Skin für ForeverDungeonJournal: Das Hauptfenster bekommt einen echten Blizzard-Fensterrahmen
	(Metallrahmen, Titelleiste, neutraler Stein ohne Porträt) wie die Fenster der Suite
	(FUI.UI:CreateWindow). Nur der äußere Rahmen wird ersetzt; Inhalt, Reiter, Karten und
	Suchfeld des Addons bleiben unverändert, ebenso die Farbtönung der Innenflächen je Dungeon.

	Am Addon selbst wird nichts geändert. Der Rahmen ist ein eigenes Kind-Frame des Fensters
	und wandert daher beim Verschieben und beim Skalieren (Griff unten rechts) mit.
]]

local ADDON = "ForeverDungeonJournal"
local FRAME_NAME = "ForeverDungeonJournalFrame"

-- Höhe der Titelleiste: In PortraitFrameTexturedBaseTemplate beginnt der Stein 21 px unter der
-- Oberkante. Der Rahmen ragt um genau so viel über das Fenster hinaus, damit die Titelleiste
-- über der obersten Zeile des Journals sitzt und nichts davon verdeckt.
local TITLE_HEIGHT = 21

-- Schließen-Knopf wie UIPanelCloseButtonDefaultAnchors im Spieltyp "camelot"
-- (Blizzard_SharedXML/Camelot/SharedUIPanelTemplates.lua)
local CLOSE_SIZE, CLOSE_X, CLOSE_Y = 28, 0, 3

-- Das Journal baut sein Fenster erst in seinem eigenen PLAYER_LOGIN. Läuft der Skin vorher,
-- wird es ein paar Mal erneut versucht (erst im nächsten Frame, dann in Abständen).
local RETRIES = 10
local RETRY_DELAY = 0.5

-- Bereits umgebaute Fenster (schwache Schlüssel, nichts wird ins fremde Frame geschrieben)
local skinned = setmetatable({}, { __mode = "k" })

local function DefaultTitle()
	local title = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Title")
	return title or "DungeonJournal"
end

-- Region dauerhaft unsichtbar machen; Alpha 0 hält auch, falls das Addon sie später wieder zeigt
local function HideRegion(region)
	if region and region.Hide and region.SetAlpha then
		region:Hide()
		region:SetAlpha(0)
	end
end

-- Blizzard-Fenster ohne Porträt als Kind des Journals (gleiche Optik wie FUI.UI:CreateWindow)
local function CreateSkinFrame(f)
	local ok, skin = pcall(CreateFrame, "Frame", nil, f, "PortraitFrameTemplateNoCloseButton")
	if not ok or not skin or not skin.NineSlice or not skin.TitleContainer or not skin.SetTitle then
		return nil
	end

	if ButtonFrameTemplate_HidePortrait then
		ButtonFrameTemplate_HidePortrait(skin)
	else
		if skin.SetPortraitShown then skin:SetPortraitShown(false) end
		if skin.SetTitleOffsets then skin:SetTitleOffsets(0, 0) end
	end

	skin:ClearAllPoints()
	skin:SetPoint("TOPLEFT", f, "TOPLEFT", 0, TITLE_HEIGHT)
	skin:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)

	-- Die Vorlage setzt feste Ebenen (Rahmen 500, Titel 510). Hier liegt alles direkt auf der
	-- Ebene des Journals: der Stein unter den Innenflächen, der Rahmen knapp darüber (er reicht
	-- nicht bis an die Innenflächen heran). So bleibt der Skalier-Griff (Ebene +60) über der
	-- Ecke, und andere Fenster in der Schicht DIALOG geraten nicht unter den Rahmen.
	local base = f:GetFrameLevel() or 1
	skin:SetFrameLevel(base)
	skin.NineSlice:SetFrameLevel(base + 1)
	if skin.PortraitContainer then skin.PortraitContainer:SetFrameLevel(base + 1) end
	skin.TitleContainer:SetFrameLevel(base + 2)

	-- Schrift des Journals für den Titel: gleiche Größe wie GameFontNormal, findet aber auch
	-- bei einer anderen Sprache im Journal (z. B. Russisch, Koreanisch) die passenden Zeichen.
	local titleText = skin.GetTitleText and skin:GetTitleText()
	if titleText and _G.ForeverDJ_GameFontNormal then
		titleText:SetFontObject(_G.ForeverDJ_GameFontNormal)
	end

	return skin
end

-- Titelleiste zum Verschieben; leitet an die Zieh-Skripte des Journals weiter
local function CreateDragHandle(f, skin)
	local handle = CreateFrame("Frame", nil, skin)
	handle:SetPoint("TOPLEFT", skin, "TOPLEFT", 0, 0)
	handle:SetPoint("BOTTOMRIGHT", skin, "TOPRIGHT", 0, -TITLE_HEIGHT)
	handle:SetFrameLevel(skin.TitleContainer:GetFrameLevel())
	handle:EnableMouse(true)
	handle:RegisterForDrag("LeftButton")
	handle:SetScript("OnDragStart", function(_, button)
		local onDragStart = f:GetScript("OnDragStart")
		if onDragStart then
			onDragStart(f, button)
		elseif f:IsMovable() then
			f:StartMoving()
		end
	end)
	handle:SetScript("OnDragStop", function()
		local onDragStop = f:GetScript("OnDragStop")
		if onDragStop then
			onDragStop(f)
		else
			f:StopMovingOrSizing()
		end
	end)
	return handle
end

local function Apply(f)
	if skinned[f] then return end
	-- Ohne diese Grundlagen lässt sich der alte Rahmen nicht sauber ersetzen: still überspringen
	if not (f.GetFrameLevel and f.StartMoving and f.StopMovingOrSizing) then return end
	if not (f.ClearBackdrop or f.SetBackdrop) then return end

	-- Zuerst den neuen Rahmen bauen; scheitert das, bleibt das Journal unverändert
	local skin = CreateSkinFrame(f)
	if not skin then return end
	skinned[f] = skin

	-- 1. Alten Rahmen entfernen. Ohne Backdrop laufen spätere SetBackdropColor-Aufrufe des
	--    Journals (ApplyTheme, Tönung je Dungeon) ins Leere; der Stein bleibt neutral.
	if f.ClearBackdrop then
		f:ClearBackdrop()
	else
		f:SetBackdrop(nil)
	end
	HideRegion(f.topStrip)
	HideRegion(f.topStripLine)
	HideRegion(f.topStripBottomLine)

	-- 2. Titel: Text des Journals in die Titelleiste übernehmen und dem Sprachwechsel folgen
	--    (ApplyLocalization setzt nur den Text von mainTitle neu, nicht dessen Alpha).
	local mainTitle = f.mainTitle
	if mainTitle and mainTitle.GetText and mainTitle.SetAlpha then
		mainTitle:SetAlpha(0)
		skin:SetTitle(mainTitle:GetText() or DefaultTitle())
		hooksecurefunc(mainTitle, "SetText", function(_, text)
			skin:SetTitle(text or DefaultTitle())
		end)
	else
		skin:SetTitle(DefaultTitle())
	end

	-- 3. Titelleiste zum Verschieben
	local handle = CreateDragHandle(f, skin)

	-- 4. Den eigenen Schließen-Knopf des Journals in die Titelleiste setzen. Er bleibt ein Kind
	--    des Journals, damit er weiterhin dessen Fenster schließt.
	local close = f.closeButton
	if close and close.SetPoint and close.GetFrameLevel then
		close:ClearAllPoints()
		close:SetSize(CLOSE_SIZE, CLOSE_SIZE)
		close:SetPoint("TOPRIGHT", skin, "TOPRIGHT", CLOSE_X, CLOSE_Y)
		if close:GetFrameLevel() <= handle:GetFrameLevel() then
			close:SetFrameLevel(handle:GetFrameLevel() + 1)
		end
	end

	-- 5. Die Titelleiste darf nicht über den oberen Bildschirmrand geschoben werden:
	--    Ein positiver oberer Wert erweitert die Klemmfläche nach oben.
	if f.SetClampRectInsets then
		local left, right, top, bottom = 0, 0, 0, 0
		if f.GetClampRectInsets then
			left, right, top, bottom = f:GetClampRectInsets()
		end
		f:SetClampRectInsets(left or 0, right or 0, math.max(top or 0, TITLE_HEIGHT), bottom or 0)
	end
end

local function TryApply(retriesLeft, delay)
	local f = _G[FRAME_NAME]
	if f then
		local ok, err = pcall(Apply, f)
		if not ok then
			geterrorhandler()(err)
		end
		return
	end
	if retriesLeft > 0 and C_Timer and C_Timer.After then
		C_Timer.After(delay, function()
			TryApply(retriesLeft - 1, RETRY_DELAY)
		end)
	end
end

ns.Skins:RegisterSkin(ADDON, function()
	if _G[FRAME_NAME] then
		Apply(_G[FRAME_NAME])
		return
	end

	-- Fenster gibt es noch nicht: im nächsten Frame und danach in Abständen erneut versuchen,
	-- zusätzlich einmal bei PLAYER_ENTERING_WORLD. Doppeltes Anwenden verhindert `skinned`.
	TryApply(RETRIES, 0)
	local watcher = CreateFrame("Frame")
	watcher:RegisterEvent("PLAYER_ENTERING_WORLD")
	watcher:SetScript("OnEvent", function(self)
		self:UnregisterAllEvents()
		TryApply(0, 0)
	end)
end)
