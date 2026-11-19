local _, ns = ...
local FUI = _G.ForeverUI
local L = FUI.L

--[[
	Skin für die Questfenster von ForeverDungeonJournal ("Track" auf der Questliste eines Dungeons):
	Jedes Fenster wird als eigener Abschnitt direkt unter Blizzards Zielverfolgung
	(ObjectiveTrackerFrame, Kopfzeile "Alle Ziele") angedockt und sieht aus wie ein weiteres Modul
	der Zielverfolgung: Kopfzeile aus Blizzards Vorlage mit Seitenname, Fortschritt "erledigt/gesamt"
	und Knopf zum Einklappen, darunter die Zeilen des Journals ohne Rahmen und Hintergrund.

	Grundsätze:
	- Die Fenster bleiben die des Journals. Zeilen, Klicks, Symbole, Tooltips und der Wegpfeil
	  funktionieren unverändert. Nichts wird abgewählt (das würde auch den Wegpfeil beenden).
	- An Blizzards Zielverfolgung wird nichts geändert: keine Module, keine Frame-Pools, keine
	  Abstandsgeber. Sie wird nur gelesen (Position, Größe, Zustand) und per HookScript /
	  hooksecurefunc beobachtet. Unsere Abschnitte sind eigene Frames, die nur Blizzards
	  Vorlagen, Schriften und Farben verwenden und an der Zielverfolgung verankert sind.
	- In die Frames des Journals werden keine Felder geschrieben; der eigene Zustand liegt in
	  einer Tabelle mit schwachen Schlüsseln. Die Fenster und ihre Zeilen sind nicht geschützt
	  (InsecureActionButtonTemplate), daher klappt das Andocken auch im Kampf.
	- Passt der Aufbau des Journals nicht mehr zu den erwarteten Schlüsseln, bleibt das Fenster,
	  wie das Journal es zeichnet.
	- Ausschalten (Option, Modul "Skins" aus) stellt Aussehen und Positionen des Journals sofort
	  wieder her. Gespeicherte Fensterpositionen des Journals werden während des Andockens nicht
	  dauerhaft verändert (Schnappschuss vor dem Andocken, Rückgabe beim Abdocken und Logout).

	Was die Zielverfolgung vorgibt:
	- Eingeklappt ("Alle Ziele" zu): Abschnitte verschwinden wie Blizzards Module.
	- Leer oder ausgeblendet: Abschnitte beginnen dort, wo sonst die Kopfzeile "Alle Ziele" steht.
	- Sonst: direkt unter dem Hintergrund (NineSlice), der am Ende des letzten Moduls endet.
	- Platz nach unten: vom Ende des Inhalts bis zum Bildschirmrand, also auch unterhalb der
	  Unterkante der Zielverfolgung (deren Höhe aus dem Edit Mode), insgesamt höchstens
	  MAX_HEIGHT_FRACTION der Spalte von der Oberkante der Zielverfolgung bis zum Bildschirmrand.
	  Reicht er nicht, zeigen Abschnitte von unten nur ihre Kopfzeile (wie Blizzards gekürzte
	  Module). Der Knopf eines solchen Abschnitts gibt ihm Vorrang vor den anderen.
	- Füllen Blizzards Quests die ganze Höhe der Zielverfolgung, bleibt für uns nur der Platz
	  unter ihrer Unterkante. Mehr Platz schafft der Spieler selbst im Edit Mode: Zielverfolgung
	  aus der Standardposition ziehen (nur dann gibt es die Einstellung "Höhe") und die Höhe
	  verringern. Ein Hinweis dazu steht im Reiter "Skins" und im Tooltip gekürzter Abschnitte.
	- Deckkraft (z. B. vom Fader-Modul) wird auf die Abschnitte übertragen.

	Warum verkleinern wir die Höhe der Zielverfolgung nicht selbst (SetHeight)?
	Blizzard_ObjectiveTrackerContainer.xml gibt dem Frame ein OnSizeChanged-Skript
	(ObjectiveTrackerContainerMixin:OnSizeChanged -> MarkDirty). Ob die Engine es noch innerhalb
	unseres SetHeight-Aufrufs ausführt, lässt sich aus dem Quelltext nicht ausschließen; dann liefe
	MarkDirty verseucht, schriebe self.dirty und plante mit RunNextFrame das nächste
	Container:Update aus verseuchter Ausführung (Quest-Gegenstandsknöpfe, ManageFramePositions).
	Außerdem setzt Blizzard die Höhe selbst ständig neu (UpdateHeight bei OnShow, bei jeder
	Neuordnung der verwalteten Frames rechts, Edit-Mode-Einstellung, Ziehen), in der
	Standardposition sogar ohne Edit-Mode-Wert (Höhe des Containers). Die Edit-Mode-Einstellung
	per Code zu ändern, wäre dauerhaft und verseucht den Edit Mode. Deshalb nur lesen.

	Warum nicht über Blizzards Quests (zwischen "Alle Ziele" und dem ersten Modul)?
	Der einzige Weg dorthin wären die "Abstandsgeber" der Zielverfolgung
	(EventRegistry "ObjectiveTrackerContainerMixin.AddTopPaddingProvider"). Container:Update ruft
	deren GetTopPadding direkt auf (ohne securecall) und speichert das Ergebnis in
	topModulePadding; danach baut dieselbe Ausführung die Quest-Gegenstandsknöpfe (SetAttribute
	"questLogIndex", Klick ruft das geschützte UseQuestLogSpecialItem) und ruft
	ManageFramePositions auf. Eine Funktion von uns dort würde all das verseuchen (Taint). Außerdem
	schiebt der Abstand bei ObjectiveTrackerFrame auch die Kopfzeile "Alle Ziele" nach unten, der
	Platz läge also über ihr, nicht darunter.
]]

local ADDON = "ForeverDungeonJournal"
local WINDOW_PREFIX = "ForeverDungeonJournalQuestTracker" -- Fenster 1; weitere mit Nummer (2, 3, ...)
local MAX_WINDOWS = 20
local SETTING = "dungeonJournalTracker"
local HEADER_TEMPLATE = "ObjectiveTrackerModuleHeaderTemplate"

-- Höchstens dieser Anteil der Spalte von der Oberkante der Zielverfolgung bis zum Bildschirmrand
-- für alle unsere Abschnitte zusammen (Kopfzeilen und Inhalte)
local MAX_HEIGHT_FRACTION = 1 / 3
local BOTTOM_MARGIN = 4         -- Abstand zum unteren Bildschirmrand

-- Maße der Zielverfolgung (Blizzard_ObjectiveTrackerModule.lua / ...Container.xml)
local HEADER_HEIGHT = 25        -- headerHeight eines Moduls
local CONTENT_OFFSET = 10       -- -fromHeaderOffsetY: Kopfzeile bis zum ersten Eintrag
local MODULE_SPACING = 10       -- moduleSpacing zwischen zwei Modulen
local DEFAULT_WIDTH = 260
local NINESLICE_LEFT, NINESLICE_RIGHT = -30, 5 -- Anker des Hintergrunds, falls nicht messbar
local MINIMIZE_WIDTH = 16

-- Maße des Journals (Systems/QuestText.lua); nur Ersatz, sonst an den Zeilen gemessen
local DJ_SIDE = 12              -- linker Rand der Zeilen im Fenster
local DJ_ROWS_TOP = 31          -- erste Zeile unter der Titelleiste

-- Zeilen beginnen bündig mit dem linken Rand der Zielverfolgung: die Symbole des Journals
-- stehen dann etwa dort, wo Blizzard die Quest-Knöpfe zeigt, der Text bei etwa 23 Pixeln.
local ROW_INDENT = 0

local TICK = 0.1                -- Abstand der Prüfung, ob sich die Zielverfolgung verschoben hat

-- Teile eines Backdrops; die gehören nicht zum gezeichneten Ersatzrahmen des Journals
local BACKDROP_PIECES = { "Center", "TopLeftCorner", "TopRightCorner", "BottomLeftCorner",
	"BottomRightCorner", "TopEdge", "BottomEdge", "LeftEdge", "RightEdge" }

local FDJ                       -- Namensraum des Journals (_G.ForeverDungeonJournal_NS)
local installed = false
local broken = false            -- nach einem unerwarteten Fehler: für diese Sitzung nicht mehr andocken
local docked = false
local placing = false           -- eigene SetPoint-Aufrufe auf Journal-Fenstern
local relayouting = false
local dirty = false
local trackerHooked = false
local snapshot                  -- gespeicherte Fensterplätze des Journals vor dem Andocken

-- [Journal-Fenster] = eigener Zustand (schwache Schlüssel, nichts im fremden Frame)
local windows = setmetatable({}, { __mode = "k" })
-- [Seitenname] = Zähler; zuletzt bevorzugte Abschnitte bekommen zuerst Platz
local preferred = {}
local preferCounter = 0

local stack                     -- unser Stapel unter der Zielverfolgung
local driver                    -- OnUpdate für verzögerte Neuordnung und Prüfungen
local lastSignature

local Relayout, Undock

-- --- Hilfen ------------------------------------------------------------------------

local function Tracker()
	return _G.ObjectiveTrackerFrame
end

local function CharDB()
	local db = _G.ForeverDungeonJournalCharacterDB
	return type(db) == "table" and db or nil
end

local function TrackedIndex(name)
	local db = CharDB()
	local list = db and db.trackedDungeons
	if type(list) ~= "table" or name == nil then return nil end
	for i, tracked in ipairs(list) do
		if tracked == name then return i end
	end
	return nil
end

-- Vom Journal selbst eingeklappt (nur Titelleiste)
local function IsFolded(name)
	local db = CharDB()
	local folded = db and db.trackerFolded
	return type(folded) == "table" and name ~= nil and folded[name] == true
end

local function Round(value)
	return value and math.floor(value + 0.5) or -1
end

-- Fenster mit dem erwarteten Aufbau? Sonst bleibt es, wie das Journal es zeichnet.
local function IsUsable(f)
	return type(f) == "table" and type(f.rows) == "table"
		and type(f.header) == "table" and type(f.header.Hide) == "function"
		and type(f.grip) == "table" and type(f.grip.SetAlpha) == "function"
		and type(f.fold) == "table" and type(f.fold.GetScript) == "function"
		and (type(f.ClearBackdrop) == "function" or type(f.SetBackdrop) == "function")
		and type(f.SetPoint) == "function" and type(f.IsShown) == "function"
end

local function CanDock()
	return installed and not broken and ns.Skins:IsEnabled() and ns.Skins:GetSetting(SETTING) == true
		and Tracker() ~= nil and type(_G.ObjectiveTrackerModuleHeaderMixin) == "table"
end

-- --- Gespeicherte Plätze des Journals ----------------------------------------------

local function SlotTable()
	local db = _G.ForeverDungeonJournalDB
	local saved = type(db) == "table" and db.questTracker
	local slots = type(saved) == "table" and saved.slots
	return type(slots) == "table" and slots or nil
end

-- Vor dem Andocken: Plätze merken. Solange angedockt ist, speichert das Journal beim Öffnen
-- neuer Fenster eventuell die angedockte Position; die wird hiermit wieder ersetzt.
local function TakeSnapshot()
	snapshot = {}
	local slots = SlotTable()
	if not slots then return end
	for index, slot in pairs(slots) do
		if type(slot) == "table" then
			snapshot[index] = { left = slot.left, top = slot.top, scale = slot.scale }
		end
	end
end

local function RestoreSnapshot()
	local slots = SlotTable()
	if not snapshot or not slots then return end
	for index, slot in pairs(slots) do
		if type(slot) == "table" then
			local old = snapshot[index]
			slot.left = old and old.left or nil
			slot.top = old and old.top or nil
			slot.scale = old and old.scale or nil
		end
	end
end

-- --- Zeilen des Journals -----------------------------------------------------------

-- Alle Knöpfe einer Zeile, an denen das Journal das Verschieben des Fensters startet
local function ForEachDragButton(f, func)
	for _, row in ipairs(f.rows) do
		if type(row) == "table" then
			func(row)
			func(row.mark)
			func(row.chainIcon)
			func(row.step)
			if type(row.chainLines) == "table" then
				for _, line in ipairs(row.chainLines) do
					func(line)
					func(type(line) == "table" and line.mark or nil)
				end
			end
		end
	end
end

local function DisableDrag(button)
	if type(button) == "table" and type(button.RegisterForDrag) == "function" then
		button:RegisterForDrag()
	end
end

local function EnableDrag(button)
	if type(button) == "table" and type(button.RegisterForDrag) == "function" then
		button:RegisterForDrag("LeftButton")
	end
end

local function HideRows(f)
	for _, row in ipairs(f.rows) do
		if type(row) == "table" and row.Hide then row:Hide() end
	end
end

-- Zeigt nur, was das Journal selbst zeigen würde (belegte Zeilen, nicht eingeklappt)
local function ShowRows(f)
	if IsFolded(f.dungeon) then return end
	for _, row in ipairs(f.rows) do
		if type(row) == "table" and row.info and row.Show then row:Show() end
	end
end

-- Zeilen von uns verborgen (Zielverfolgung eingeklappt, zu wenig Platz)
local function SetSuppressed(f, st, value)
	if value then
		st.suppressed = true
		HideRows(f)
	elseif st.suppressed then
		st.suppressed = false
		ShowRows(f)
	end
end

-- Lage der belegten Zeilen im Fenster, an ihren Ankern gemessen (unabhängig davon, ob sie
-- gerade sichtbar sind): Abstand der ersten Zeile von oben, Höhe aller Zeilen, linker Rand
local function Measure(f)
	local top, bottom, left
	for _, row in ipairs(f.rows) do
		if type(row) == "table" and row.info and row.GetPoint and row:GetNumPoints() > 0 then
			local _, relativeTo, _, x, y = row:GetPoint(1)
			if relativeTo == f and type(y) == "number" then
				local rowTop = -y
				local rowBottom = rowTop + (row:GetHeight() or 0)
				if not top or rowTop < top then
					top, left = rowTop, x
				end
				if not bottom or rowBottom > bottom then
					bottom = rowBottom
				end
			end
		end
	end
	if not top then return nil end
	return top, math.max(0, bottom - top), left or DJ_SIDE
end

-- --- Aussehen der Journal-Fenster --------------------------------------------------

local function ApplyLook(f, st)
	if not st.orig then
		local orig = {
			strata = f:GetFrameStrata(),
			clamped = f:IsClampedToScreen(),
			mouse = f:IsMouseEnabled(),
			alpha = f:GetAlpha(),
			scale = f:GetScale(),
			backdrop = f.backdropInfo,
			regions = {},
		}
		if orig.backdrop and f.GetBackdropColor then
			orig.color = { f:GetBackdropColor() }
		end
		-- Ohne Blizzards Rahmen zeichnet das Journal einen Ersatz aus eigenen Texturen direkt
		-- am Fenster (ohne Schlüssel); die werden für die Dauer des Andockens verborgen.
		if not f.artClip then
			local pieces = {}
			for _, key in ipairs(BACKDROP_PIECES) do
				if f[key] then pieces[f[key]] = true end
			end
			for _, region in ipairs({ f:GetRegions() }) do
				if region:IsObjectType("Texture") and not pieces[region] and region:IsShown() then
					table.insert(orig.regions, region)
				end
			end
		end
		st.orig = orig
	end

	-- Rahmen und Hintergrund weg
	if f.backdropInfo then
		if f.ClearBackdrop then
			f:ClearBackdrop()
		else
			f:SetBackdrop(nil)
		end
	end
	if type(f.artClip) == "table" and f.artClip.Hide then
		f.artClip:Hide()
	end
	for _, region in ipairs(st.orig.regions) do
		region:Hide()
	end

	-- Titelleiste des Journals (Zähler, Buch, Name, Einklappen, Schließen): ersetzt durch unsere
	-- Kopfzeile. Das Journal zeigt sie selbst nie wieder an.
	f.header:Hide()
	-- Griff zum Skalieren: das Journal zeigt ihn bei jedem Neuzeichnen wieder, daher unsichtbar
	-- und ohne Maus statt versteckt
	f.grip:SetAlpha(0)
	f.grip:EnableMouse(false)

	-- Nicht verschieben, nicht an den Bildschirmrand klemmen (der Rand unter den Zeilen würde
	-- das Fenster sonst nach oben schieben), Schicht der Zielverfolgung
	f:EnableMouse(false)
	f:SetClampedToScreen(false)
	local tracker = Tracker()
	f:SetFrameStrata((tracker and tracker:GetFrameStrata()) or "LOW")
	ForEachDragButton(f, DisableDrag)
	st.styled = true
end

local function RestoreLook(f, st)
	local orig = st.orig
	if not orig then return end
	if orig.backdrop and f.SetBackdrop then
		f:SetBackdrop(orig.backdrop)
		if orig.color and f.SetBackdropColor then
			f:SetBackdropColor(unpack(orig.color))
		end
	end
	if type(f.artClip) == "table" and f.artClip.Show then
		f.artClip:Show()
	end
	for _, region in ipairs(orig.regions) do
		region:Show()
	end
	f.header:Show()
	f.grip:SetAlpha(1)
	f.grip:EnableMouse(true)
	f:EnableMouse(orig.mouse ~= false)
	f:SetClampedToScreen(orig.clamped and true or false)
	f:SetFrameStrata(orig.strata or "MEDIUM")
	f:SetAlpha(orig.alpha or 1)
	if orig.scale then f:SetScale(orig.scale) end
	ForEachDragButton(f, EnableDrag)
	if st.suppressed then
		st.suppressed = false
		ShowRows(f)
	end
	if st.section then st.section:Hide() end
	st.orig, st.styled, st.placed = nil, false, nil
end

-- Angedockt: effektive Skalierung der Zielverfolgung statt der eigenen des Journals (Griff)
local function SetWindowScale(f, scale)
	if math.abs((f:GetScale() or 1) - scale) > 0.001 then
		f:SetScale(scale)
	end
end

-- Fenster an seinen Abschnitt hängen: die erste Zeile beginnt CONTENT_OFFSET unter der Kopfzeile
local function PlaceWindow(f, st, anchor, headerHeight, contentTop, left)
	st.placed = {
		anchor = anchor,
		x = ROW_INDENT - (left or DJ_SIDE),
		y = -(headerHeight + CONTENT_OFFSET) + (contentTop or DJ_ROWS_TOP),
	}
	placing = true
	local ok, err = pcall(function()
		f:ClearAllPoints()
		f:SetPoint("TOPLEFT", st.placed.anchor, "TOPLEFT", st.placed.x, st.placed.y)
	end)
	placing = false
	if not ok then error(err, 0) end
end

-- --- Aktionen ----------------------------------------------------------------------

local function OpenJournal(name)
	if not name or not FDJ or type(FDJ.OpenQuestPage) ~= "function" then return end
	local journal = _G.ForeverDungeonJournalFrame
	if journal and not journal:IsShown() then journal:Show() end
	FDJ.OpenQuestPage(name, nil)
end

local function StopTracking(name)
	-- ToggleQuestTracking schaltet um: nur aufrufen, solange die Seite noch verfolgt wird
	if name and TrackedIndex(name) and FDJ and type(FDJ.ToggleQuestTracking) == "function" then
		FDJ.ToggleQuestTracking(name)
	end
end

local function Prefer(name)
	preferCounter = preferCounter + 1
	preferred[name] = preferCounter
end

-- Knopf der Kopfzeile: Einklappen des Journals umschalten (über dessen eigenen Knopf, der den
-- Zustand speichert und das Fenster neu zeichnet). Ein Abschnitt, der nur aus Platzmangel
-- eingeklappt ist, bekommt stattdessen Vorrang.
local function ToggleSection(section)
	local f = section.window
	local name = f and f.dungeon
	if not name then return end
	if section.clamped then
		Prefer(name)
		if PlaySound and SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON then
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		end
		Relayout()
		return
	end
	if IsFolded(name) then
		-- Wer aufklappt, will den Abschnitt sehen
		Prefer(name)
	end
	local fold = f.fold
	local onClick = fold and fold:GetScript("OnClick")
	if onClick then
		onClick(fold, "LeftButton")
	else
		local db = CharDB()
		if db then
			if type(db.trackerFolded) ~= "table" then db.trackerFolded = {} end
			db.trackerFolded[name] = not db.trackerFolded[name] or nil
		end
		if FDJ and type(FDJ.RefreshQuestTracker) == "function" then FDJ.RefreshQuestTracker() end
	end
end

local function OpenMenu(section)
	local name = section.window and section.window.dungeon
	if not name or not (MenuUtil and MenuUtil.CreateContextMenu) then return end
	local title = section.titleText or name
	MenuUtil.CreateContextMenu(section.header, function(_, root)
		root:CreateTitle(title)
		root:CreateButton(L["Open in DungeonJournal"], function() OpenJournal(name) end)
		root:CreateButton(L["Stop tracking"], function() StopTracking(name) end)
	end)
end

local function ShowHeaderTooltip(header)
	local section = header:GetParent()
	GameTooltip:SetOwner(header, "ANCHOR_LEFT")
	GameTooltip:SetText(section.titleText or "", NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g, NORMAL_FONT_COLOR.b)
	if section.countText and section.countText ~= "" then
		GameTooltip:AddLine(section.countText, 1, 1, 1)
	end
	if section.clamped then
		GameTooltip:AddLine(L["Not enough room: only the header is shown. The button on the right gives this section priority."], 1, 0.5, 0.25, true)
		GameTooltip:AddLine(L["More room: lower the objective tracker's height in Edit Mode."], 1, 0.82, 0, true)
	end
	GameTooltip:AddLine(L["Left-click: open in DungeonJournal"], 0.7, 0.7, 0.7)
	GameTooltip:AddLine(L["Right-click: more options"], 0.7, 0.7, 0.7)
	GameTooltip:Show()
end

-- --- Abschnitte (eigene Frames) ----------------------------------------------------

local function EnsureStack()
	if stack then return stack end
	stack = CreateFrame("Frame", nil, UIParent)
	stack:SetSize(DEFAULT_WIDTH, 1)
	stack:Hide()
	return stack
end

local function CreateSection(f)
	local section = CreateFrame("Frame", nil, EnsureStack())
	section:Hide()
	section.window = f
	-- Die Vorlage ruft beim Umschalten GetParent():ToggleCollapsed(); unser eigener Frame
	section.ToggleCollapsed = ToggleSection

	local header = CreateFrame("Frame", nil, section, HEADER_TEMPLATE)
	if not (header.Text and header.MinimizeButton and header.SetCollapsed) then
		error("ObjectiveTrackerModuleHeaderTemplate has an unexpected layout", 0)
	end
	section.header = header
	header:ClearAllPoints()
	header:SetPoint("TOPLEFT", section, "TOPLEFT", 0, 0)
	header:SetPoint("TOPRIGHT", section, "TOPRIGHT", 0, 0)
	header.MinimizeButton:SetScript("OnClick", function() ToggleSection(section) end)

	-- Fortschritt "erledigt/gesamt" rechts vor dem Knopf
	local count = header:CreateFontString(nil, "ARTWORK", "ObjectiveTrackerLineFont")
	count:SetPoint("RIGHT", header.MinimizeButton, "LEFT", -4, 0)
	count:SetJustifyH("RIGHT")
	local color = OBJECTIVE_TRACKER_COLOR and OBJECTIVE_TRACKER_COLOR.Normal
	if color then count:SetTextColor(color.r, color.g, color.b) end
	section.count = count

	header:EnableMouse(true)
	header:SetScript("OnMouseUp", function(self, button)
		if not self:IsMouseOver() then return end
		if button == "RightButton" then
			OpenMenu(section)
		elseif button == "LeftButton" then
			OpenJournal(section.window and section.window.dungeon)
		end
	end)
	header:SetScript("OnEnter", ShowHeaderTooltip)
	header:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return section
end

local function UpdateHeader(section, f, width, collapsed, clamped)
	local djHeader = f.header
	local title = djHeader.title and djHeader.title.GetText and djHeader.title:GetText()
	local count = djHeader.count and djHeader.count.GetText and djHeader.count:GetText()
	title = (type(title) == "string" and title ~= "") and title or f.dungeon or ""
	count = type(count) == "string" and count or ""

	local header = section.header
	if section.countText ~= count then
		section.countText = count
		section.count:SetText(count)
	end
	local countWidth = count ~= "" and (section.count:GetStringWidth() or 0) + 8 or 0
	local textWidth = math.max(40, width - 7 - MINIMIZE_WIDTH - 6 - countWidth)
	if section.titleText ~= title or section.textWidth ~= textWidth then
		section.titleText, section.textWidth = title, textWidth
		header.Text:SetWidth(textWidth)
		header.Text:SetText(title)
	end
	if section.collapsedShown ~= collapsed then
		section.collapsedShown = collapsed
		header:SetCollapsed(collapsed)
	end
	section.clamped = clamped
end

local function ShowSection(section)
	if section:IsShown() then return end
	section:Show()
	-- Wie Blizzard beim ersten Erscheinen eines Moduls: kurzer Glanz über die Kopfzeile
	local anim = section.header.AddAnim
	if anim and anim.Restart then pcall(anim.Restart, anim) end
end

-- --- Anordnung ---------------------------------------------------------------------

-- "collapsed": "Alle Ziele" eingeklappt. "below": unter dem Hintergrund der Zielverfolgung.
-- "top": Zielverfolgung leer/versteckt, Abschnitte beginnen an ihrer Oberkante.
local function DockMode(tracker)
	local shown = tracker:IsShown()
	local header = tracker.Header
	local headerShown = type(header) == "table" and header:IsShown()
	if shown and headerShown and type(tracker.IsCollapsed) == "function" and tracker:IsCollapsed() then
		return "collapsed"
	end
	local nine = tracker.NineSlice
	if shown and type(nine) == "table" and nine:IsShown() then
		local nineBottom = nine:GetBottom()
		local headerBottom = headerShown and header:GetBottom()
		if nineBottom and (not headerBottom or nineBottom < headerBottom) then
			return "below"
		end
	end
	return "top"
end

local function Signature()
	local tracker = Tracker()
	if not tracker then return "" end
	local mode = DockMode(tracker)
	local top = mode == "below" and tracker.NineSlice:GetBottom() or tracker:GetTop()
	local padding = tracker.topModulePadding
	return string.format("%s:%d:%d:%d:%d:%d:%d:%d", mode, Round(top), Round(tracker:GetTop()),
		Round(tracker:GetBottom()), Round(tracker:GetWidth()),
		Round((tracker:GetEffectiveScale() or 1) * 100), Round(UIParent:GetHeight()),
		Round(type(padding) == "number" and padding or nil))
end

-- Spalte von der Oberkante der Zielverfolgung bis zum Bildschirmrand: Platz für Blizzards
-- Module und unsere Abschnitte zusammen. Nur gelesen, nichts aufgerufen.
local function ColumnHeight(tracker, screenBottom)
	local top = tracker:GetTop()
	if not top then return 0 end
	return math.max(0, top - screenBottom)
end

local function SortWindows(a, b)
	local ia = TrackedIndex(a.dungeon) or (1000 + windows[a].index)
	local ib = TrackedIndex(b.dungeon) or (1000 + windows[b].index)
	if ia ~= ib then return ia < ib end
	return windows[a].index < windows[b].index
end

local function DoRelayout()
	local tracker = Tracker()
	if not tracker then return end
	EnsureStack()

	-- Sichtbare Fenster in der Reihenfolge, in der sie verfolgt werden
	local list = {}
	for f, st in pairs(windows) do
		if st.usable and f:IsShown() and f.dungeon then
			list[#list + 1] = f
		end
	end
	table.sort(list, SortWindows)

	-- Stapel: gleiche Schicht und effektive Skalierung wie die Zielverfolgung
	local uiScale = UIParent:GetEffectiveScale() or 1
	local scale = (tracker:GetEffectiveScale() or uiScale) / uiScale
	local alpha = tracker:GetAlpha() or 1
	stack:SetScale(scale)
	stack:SetFrameStrata(tracker:GetFrameStrata() or "LOW")
	stack:SetAlpha(alpha)
	stack:ClearAllPoints()

	local mode = DockMode(tracker)
	local top
	if mode == "below" then
		local nine = tracker.NineSlice
		local tl, tr, nl, nr = tracker:GetLeft(), tracker:GetRight(), nine:GetLeft(), nine:GetRight()
		local dl = (tl and nl) and (tl - nl) or -NINESLICE_LEFT
		local dr = (tr and nr) and (tr - nr) or -NINESLICE_RIGHT
		stack:SetPoint("TOPLEFT", nine, "BOTTOMLEFT", dl, 0)
		stack:SetPoint("TOPRIGHT", nine, "BOTTOMRIGHT", dr, 0)
		top = nine:GetBottom()
	else
		stack:SetPoint("TOPLEFT", tracker, "TOPLEFT", 0, 0)
		stack:SetPoint("TOPRIGHT", tracker, "TOPRIGHT", 0, 0)
		top = tracker:GetTop()
	end
	local width = tracker:GetWidth()
	if not width or width <= 0 then width = DEFAULT_WIDTH end

	-- Platz nach unten (Einheiten der Zielverfolgung = Einheiten des Stapels): vom Ende des
	-- Inhalts bis zum Bildschirmrand, auch unter der Unterkante der Zielverfolgung. Deren Höhe
	-- wird nicht angetastet (siehe Kopfkommentar).
	local screenBottom = (UIParent:GetBottom() or 0) * uiScale / (tracker:GetEffectiveScale() or uiScale)
	local available = top and (top - screenBottom - BOTTOM_MARGIN) or math.huge
	-- Zusammen höchstens ein fester Anteil der Spalte unter der Oberkante der Zielverfolgung
	available = math.min(available, ColumnHeight(tracker, screenBottom) * MAX_HEIGHT_FRACTION)

	local inList = {}
	for _, f in ipairs(list) do inList[f] = true end
	for f, st in pairs(windows) do
		if st.section and not inList[f] then st.section:Hide() end
	end

	if mode == "collapsed" then
		-- Wie Blizzards Module: nichts zeigen, solange "Alle Ziele" eingeklappt ist
		for _, f in ipairs(list) do
			local st = windows[f]
			if st.section then st.section:Hide() end
			SetSuppressed(f, st, true)
			local contentTop, _, left = Measure(f)
			PlaceWindow(f, st, stack, 0, contentTop, left)
			SetWindowScale(f, scale)
			f:SetAlpha(alpha)
		end
		stack:SetHeight(1)
		stack:Show()
		return
	end

	-- Bedarf je Abschnitt
	local metrics, want = {}, {}
	local room = available - #list * HEADER_HEIGHT - math.max(0, #list - 1) * MODULE_SPACING
	for _, f in ipairs(list) do
		local contentTop, contentHeight, left = Measure(f)
		metrics[f] = { top = contentTop, left = left }
		if contentTop and not IsFolded(f.dungeon) then
			want[f] = CONTENT_OFFSET + contentHeight
		else
			want[f] = 0
		end
	end

	-- Platz vergeben: bevorzugte Abschnitte zuerst, dann von oben nach unten. Was nicht passt,
	-- zeigt nur seine Kopfzeile.
	local byPriority = {}
	for i, f in ipairs(list) do byPriority[i] = f end
	local position = {}
	for i, f in ipairs(list) do position[f] = i end
	table.sort(byPriority, function(a, b)
		local pa, pb = preferred[a.dungeon] or 0, preferred[b.dungeon] or 0
		if pa ~= pb then return pa > pb end
		return position[a] < position[b]
	end)
	local clamped = {}
	for _, f in ipairs(byPriority) do
		local need = want[f]
		if need > 0 then
			if need <= room then
				room = room - need
			else
				clamped[f] = true
			end
		end
	end

	-- Anordnen
	local y = 0
	for i, f in ipairs(list) do
		local st = windows[f]
		if not st.section then st.section = CreateSection(f) end
		local section = st.section
		section.window = f
		if i > 1 then y = y + MODULE_SPACING end
		local showRows = want[f] > 0 and not clamped[f]
		local height = HEADER_HEIGHT + (showRows and want[f] or 0)
		section:ClearAllPoints()
		section:SetPoint("TOPLEFT", stack, "TOPLEFT", 0, -y)
		section:SetPoint("TOPRIGHT", stack, "TOPRIGHT", 0, -y)
		section:SetHeight(height)
		UpdateHeader(section, f, width, not showRows, clamped[f] == true)
		SetSuppressed(f, st, clamped[f] == true)
		PlaceWindow(f, st, section, HEADER_HEIGHT, metrics[f].top, metrics[f].left)
		SetWindowScale(f, scale)
		f:SetAlpha(alpha)
		ShowSection(section)
		y = y + height
	end
	stack:SetHeight(math.max(1, y))
	stack:Show()
end

-- Unerwarteter Fehler: abdocken und das Journal für diese Sitzung in Ruhe lassen
local function Fail(err)
	broken = true
	geterrorhandler()(err)
	if docked then pcall(Undock) end
end

Relayout = function()
	if not docked or relayouting then return end
	relayouting = true
	local ok, err = pcall(DoRelayout)
	relayouting = false
	if not ok then Fail(err) end
end

-- Hook-Funktion, die nur angedockt läuft und Fehler abfängt
local function Guarded(func)
	return function(...)
		if not docked then return end
		local ok, err = pcall(func, ...)
		if not ok then Fail(err) end
	end
end

local function RequestRelayout()
	if docked then dirty = true end
end

local function MirrorAlpha()
	if not docked or not stack then return end
	local tracker = Tracker()
	local alpha = tracker and tracker:GetAlpha() or 1
	stack:SetAlpha(alpha)
	for f, st in pairs(windows) do
		if st.styled then f:SetAlpha(alpha) end
	end
end

-- --- Hooks am Journal --------------------------------------------------------------

-- Nach jedem Neuzeichnen (SetHeight ist der letzte Schritt von Layout im Journal) und beim
-- Erscheinen: Aussehen nachziehen (neue Zeilen nicht verschiebbar) und neu anordnen
local OnWindowLayout = Guarded(function(f)
	local st = windows[f]
	if not st or not st.usable then return end
	ApplyLook(f, st)
	Relayout()
end)

local OnWindowHidden = Guarded(function()
	Relayout()
end)

local function OnWindowMoved(f)
	if not docked or placing then return end
	local st = windows[f]
	local placed = st and st.placed
	if not placed then return end
	-- Das Journal hat das Fenster selbst platziert (Place, PopOutBeside, SavePosition):
	-- sofort wieder andocken
	placing = true
	pcall(function()
		f:ClearAllPoints()
		f:SetPoint("TOPLEFT", placed.anchor, "TOPLEFT", placed.x, placed.y)
	end)
	placing = false
end

local function HookWindow(f, index)
	local st = { index = index, usable = IsUsable(f) }
	windows[f] = st
	if not st.usable then return end
	hooksecurefunc(f, "SetHeight", OnWindowLayout)
	hooksecurefunc(f, "SetPoint", OnWindowMoved)
	f:HookScript("OnShow", OnWindowLayout)
	f:HookScript("OnHide", OnWindowHidden)
	OnWindowLayout(f)
end

-- Fenster entstehen erst, wenn das Journal sie braucht (Build(index)); per Name suchen
local function Scan()
	for index = 1, MAX_WINDOWS do
		local f = _G[index == 1 and WINDOW_PREFIX or (WINDOW_PREFIX .. index)]
		if type(f) == "table" and not windows[f] then
			HookWindow(f, index)
		end
	end
end

-- --- An-/Abdocken ------------------------------------------------------------------

local function Dock()
	docked = true
	TakeSnapshot()
	EnsureStack()
	for f, st in pairs(windows) do
		if st.usable then ApplyLook(f, st) end
	end
	lastSignature = nil
	if driver then driver:Show() end
	Relayout()
end

Undock = function()
	docked = false
	dirty = false
	if driver then driver:Hide() end
	RestoreSnapshot()
	snapshot = nil
	for f, st in pairs(windows) do
		if st.orig then pcall(RestoreLook, f, st) end
	end
	if stack then stack:Hide() end
	-- Das Journal setzt seine Fenster selbst wieder an ihre Plätze: sichtbare kurz verstecken,
	-- sein Refresh zeigt sie dann neu (Place) und zeichnet den Rahmen passend zur Höhe.
	local any = false
	for f, st in pairs(windows) do
		if st.usable and f:IsShown() then
			f:Hide()
			any = true
		end
	end
	if any and FDJ and type(FDJ.RefreshQuestTracker) == "function" then
		pcall(FDJ.RefreshQuestTracker)
	end
end

local function Evaluate()
	if not installed then return end
	local want = CanDock()
	if want then Scan() end
	if want and not docked then
		local ok, err = pcall(Dock)
		if not ok then Fail(err) end
	elseif not want and docked then
		pcall(Undock)
	elseif docked then
		Relayout()
	end
end

-- --- Hooks an der Zielverfolgung (nur beobachten) ----------------------------------

local function HookTracker()
	local tracker = Tracker()
	if trackerHooked or not tracker then return end
	trackerHooked = true
	for _, script in ipairs({ "OnShow", "OnHide", "OnSizeChanged" }) do
		tracker:HookScript(script, RequestRelayout)
	end
	local nine = tracker.NineSlice
	if type(nine) == "table" and nine.HookScript then
		for _, script in ipairs({ "OnShow", "OnHide", "OnSizeChanged" }) do
			nine:HookScript(script, RequestRelayout)
		end
	end
	local header = tracker.Header
	if type(header) == "table" and header.HookScript then
		header:HookScript("OnShow", RequestRelayout)
		header:HookScript("OnHide", RequestRelayout)
	end
	if type(tracker.SetCollapsed) == "function" then
		hooksecurefunc(tracker, "SetCollapsed", RequestRelayout)
	end
	-- Deckkraft (Fader-Modul u. a.) sofort übernehmen
	hooksecurefunc(tracker, "SetAlpha", MirrorAlpha)
end

local function Install()
	if installed then return end
	FDJ = _G.ForeverDungeonJournal_NS
	if type(FDJ) ~= "table" then return end
	installed = true

	-- Öffentliche Funktionen des Journals, nach denen Fenster neu entstehen können. Intern ruft
	-- das Journal sein Refresh direkt auf; das fangen Scan (jeder Frame) und die Fenster-Hooks ab.
	local afterRefresh = Guarded(function()
		Scan()
		Relayout()
	end)
	for _, key in ipairs({ "ToggleQuestTracking", "RefreshQuestTracker" }) do
		if type(FDJ[key]) == "function" then
			hooksecurefunc(FDJ, key, afterRefresh)
		end
	end

	driver = CreateFrame("Frame")
	driver:Hide()
	-- Läuft nur, solange angedockt ist. Neue Fenster werden in jedem Frame gesucht (20 Namen),
	-- damit ein vom Journal intern geöffnetes Fenster praktisch sofort andockt.
	local elapsedSum = 0
	driver:SetScript("OnUpdate", Guarded(function(_, elapsed)
		Scan()
		if dirty then
			dirty = false
			Relayout()
		end
		elapsedSum = elapsedSum + elapsed
		if elapsedSum < TICK then return end
		elapsedSum = 0
		local signature = Signature()
		if signature ~= lastSignature then
			lastSignature = signature
			Relayout()
		end
	end))

	local events = CreateFrame("Frame")
	events:RegisterEvent("PLAYER_ENTERING_WORLD")
	events:RegisterEvent("PLAYER_LOGOUT")
	events:RegisterEvent("ADDON_LOADED")
	events:RegisterEvent("UI_SCALE_CHANGED")
	events:RegisterEvent("DISPLAY_SIZE_CHANGED")
	pcall(events.RegisterEvent, events, "EDIT_MODE_LAYOUTS_UPDATED")
	events:SetScript("OnEvent", function(_, event, arg)
		if event == "PLAYER_LOGOUT" then
			-- Gespeicherte Plätze des Journals so hinterlassen, wie sie vor dem Andocken waren
			if docked then RestoreSnapshot() end
		elseif event == "ADDON_LOADED" then
			if arg == "Blizzard_ObjectiveTracker" then
				HookTracker()
				Evaluate()
			end
		elseif event == "PLAYER_ENTERING_WORLD" then
			HookTracker()
			Evaluate()
		else
			RequestRelayout()
		end
	end)

	HookTracker()
	Evaluate()
end

ns.Skins:RegisterSkin(ADDON, Install)
ns.Skins:OnSettingsChanged(Evaluate)
