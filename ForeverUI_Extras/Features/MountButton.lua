local _, ns = ...
local FUI = _G.ForeverUI
local L = FUI.L

--[[
	Aufsitz-Knopf.

	Ein sicherer Knopf (SecureActionButtonTemplate, type = "macro"), der aufsitzt oder – wo
	kein Reittier geht (drinnen, im Kampf, beim Schwimmen, ohne Reittier) – die
	Ausweichfähigkeit wirkt, standardmäßig die Fortbewegungsfähigkeit der Klasse. Das Makro:

		/dismount [mounted]
		/stopmacro [mounted]
		/cast [outdoors,nocombat,noswimming] <Reittier-Zauber>; <Ausweichfähigkeit>

	Ohne Reittier nur "/cast <Ausweichfähigkeit>", ohne Ausweichfähigkeit fällt der Teil hinter
	dem Semikolon weg, ohne beides bleibt nur "/dismount [mounted]". Zauber stehen mit ihrem
	lokalisierten Namen ohne Rang im Makro, damit immer der höchste bekannte Rang wirkt.

	Zusätzlich prüft PreClick (nur außerhalb des Kampfes) mit
	C_MountJournal.GetMountUsabilityByID, ob das Reittier gerade nutzbar ist (z. B. fehlt die
	Reitfertigkeit); wenn nicht, wirkt dieser eine Klick nur die Ausweichfähigkeit. PostClick
	stellt das volle Makro wieder her.

	Welches Reittier und welche Ausweichfähigkeit gelten, entscheiden allein
	MountButton:ResolveMount() und MountButton:ResolveFallback(). Dort hängt sich später das
	Regelsystem ein.

	Der Frame entsteht beim Laden der Datei und heißt ForeverUIMountButton: Die Tastenbelegung
	(Bindings.xml, "CLICK ForeverUIMountButton:LeftButton") braucht ihn auch dann, wenn der
	sichtbare Knopf über die Einstellung ausgeblendet ist. Über den globalen Namen findet ihn
	auch der Fader. Position und Skalierung laufen über FUI.Positions (Regler und Edit Mode).

	Rahmen (Einstellung "frame"): "actionButton" = Blizzards Aktionsknopf-Rahmen (Standard),
	"none" = nur das Symbol, oder der Schlüssel einer Vorlage aus ns.ActionBarBackgrounds. Eine
	Vorlage wird wie an einer Aktionsleiste um den Knopf gezeichnet, der Aktionsknopf-Rahmen
	bleibt dabei (wie an einer Leiste mit nur einem Knopf). Die Vorlage liegt auf einem eigenen,
	ungeschützten Kind-Frame eine Ebene unter dem Knopf und erbt so Sichtbarkeit, Skalierung und
	Deckkraft (Fader). Symbolmaske, Gedrückt- und Mouseover-Grafik bleiben in allen Varianten,
	damit Klicks sichtbar sind und Maske und Rückmeldung dieselbe Form haben.

	Taint: Der Knopf ist geschützt. SetAttribute, Show/Hide, SetScale und Anker nur außerhalb
	des Kampfes; im Kampf angeforderte Änderungen werden nach PLAYER_REGEN_ENABLED übernommen.
	Symbol, Abklingzeit, Tastentext, Tooltip und Rahmen (nur Texturen und unser Kind-Frame) sind
	ungeschützt und folgen jederzeit.
]]

local KEY = "mountButton"
local POSITION_KEY = "Extras.mountButton"
local BUTTON_NAME = "ForeverUIMountButton"
local BINDING = "CLICK " .. BUTTON_NAME .. ":LeftButton"
local GENERIC_ICON = "Interface\\Icons\\Ability_Mount_RidingHorse"
local DEFAULT_POSITION = { point = "BOTTOM", x = 280, y = 190 }
local MOUNT_CONDITION = "outdoors,nocombat,noswimming"

local NONE = "none"
local FALLBACK_CLASS = "class"
local FALLBACK_NONE = "none"
local FALLBACK_CUSTOM = "custom"
local FRAME_ACTION_BUTTON = "actionButton"
local FRAME_NONE = "none"

-- Vorlagen der Aktionsleisten-Hintergründe (Features\ActionBarBackgrounds.lua, laut .toc
-- vor dieser Datei geladen; die Vorlagen gibt es auch, wenn jenes Feature aus ist)
local Backgrounds = ns.ActionBarBackgrounds

-- ===== Klassenfähigkeiten =========================================================
-- Fortbewegungsfähigkeit je Klasse (Spell-IDs aus Classic Era). Pro Eintrag zählt die
-- Fähigkeit, wenn eine der IDs bekannt ist (Ränge); gewirkt wird per Name ohne Rang.
-- condition: Makro-Bedingung ohne Klammern (nil = immer). Nach dem Test im Spiel hier
-- korrigieren. Krieger, Paladin, Priester, Hexenmeister: keine (Klassenreittiere von
-- Paladin und Hexenmeister sind Reittiere und stehen in der Reittierliste).
local CLASS_FALLBACKS = {
	DRUID = {
		{ condition = "swimming", ids = { 1066 } }, -- Wassergestalt
		{ condition = "outdoors", ids = { 783 } },  -- Reisegestalt
		{ ids = { 768 } },                          -- Katzengestalt
	},
	SHAMAN = {
		{ ids = { 2645 } },                         -- Geisterwolf
	},
	HUNTER = {
		{ ids = { 5118, 186257 } },                 -- Aspekt des Geparden
	},
	ROGUE = {
		{ ids = { 2983, 8696, 11305 } },            -- Sprinten
	},
	MAGE = {
		{ ids = { 1953 } },                         -- Blinzeln
	},
}
-- ==================================================================================

local MountButton = {}
ns.MountButton = MountButton

local active = false          -- Feature an?
local pending = false         -- Übernahme nach dem Kampf ausstehend
local settingsPending = false -- ... ausgelöst durch eine Änderung in den Optionen
local notified = false        -- Chat-Hinweis für diesen Kampf schon gezeigt
local registered = false      -- bei FUI.Positions angemeldet
local swapped = false         -- PreClick hat auf "nur Ausweichfähigkeit" umgestellt
local scheduled = false
local mountList               -- Zwischenspeicher der Reittierliste für die Optionen

-- Aktueller Stand des Makros (nur außerhalb des Kampfes neu berechnet)
local state = {}

local function Settings()
	return ns.Extras.db and ns.Extras:GetFeatureSettings(KEY)
end

-- Tastenbelegung (Tastaturbelegung > AddOns)
_G.BINDING_HEADER_FOREVERUI = "Forever UI"
_G["BINDING_NAME_" .. BINDING] = "Forever UI: " .. L["Mount up"]

-- --- Zauber ------------------------------------------------------------------------

local function IsKnown(spellID)
	if not (spellID and C_SpellBook) then return false end
	if C_SpellBook.IsSpellKnown and C_SpellBook.IsSpellKnown(spellID) then return true end
	if C_SpellBook.IsSpellKnownOrInSpellBook and C_SpellBook.IsSpellKnownOrInSpellBook(spellID) then return true end
	return false
end

-- Name, ID und Symbol zu einer Eingabe (Name oder ID)
local function LookupSpell(text)
	if type(text) ~= "string" then return nil end
	text = strtrim(text)
	if text == "" then return nil end
	local info = C_Spell.GetSpellInfo(tonumber(text) or text)
	if not (info and info.name) then return nil end
	return info.name, info.spellID, info.iconID
end

-- Bekannte Fortbewegungsfähigkeiten der eigenen Klasse als Makro-Teile.
-- Zweiter Rückgabewert: ob die Klasse überhaupt welche hat.
local function GetClassFallback()
	local _, class = UnitClass("player")
	local entries = class and CLASS_FALLBACKS[class]
	local pieces = {}
	if not entries then return pieces, false end
	for _, entry in ipairs(entries) do
		for _, id in ipairs(entry.ids) do
			if IsKnown(id) then
				local name = C_Spell.GetSpellName(id)
				if name then
					table.insert(pieces, { condition = entry.condition, spell = name, spellID = id })
				end
				break
			end
		end
	end
	return pieces, true
end

local function GetCustomFallback(settings)
	local name, spellID = LookupSpell(settings.customSpell)
	if not name then return {} end
	return { { spell = name, spellID = spellID } }
end

-- Makro-Klausel aus Teilen: "[swimming] A; [outdoors] B; C"
local function Clause(pieces)
	local parts = {}
	for _, piece in ipairs(pieces) do
		if piece.condition then
			table.insert(parts, "[" .. piece.condition .. "] " .. piece.spell)
		else
			table.insert(parts, piece.spell)
		end
	end
	return table.concat(parts, "; ")
end

local function PieceNames(pieces)
	local names = {}
	for _, piece in ipairs(pieces) do table.insert(names, piece.spell) end
	return table.concat(names, " / ")
end

-- --- Auswahl (Andockstelle für das spätere Regelsystem) ----------------------------

-- Welches Reittier jetzt? Liefert eine mountID oder nil.
-- Heute einfach das in den Optionen gewählte Reittier, sofern dieser Charakter es hat.
-- Das spätere Regelsystem entscheidet hier (z. B. nach Zone, Gruppe, Zufall aus Favoriten).
function MountButton:ResolveMount()
	local settings = Settings()
	local mountID = settings and settings.mountID
	if not (mountID and C_MountJournal and C_MountJournal.GetMountInfoByID) then return nil end
	local name, _, _, _, _, _, _, _, _, shouldHideOnChar, isCollected = C_MountJournal.GetMountInfoByID(mountID)
	if name and isCollected and not shouldHideOnChar then
		return mountID
	end
	return nil
end

-- Welche Ausweichfähigkeit? Liefert eine Liste von Teilen { condition, spell, spellID }
-- (leer = keine). Das spätere Regelsystem kann auch hier eingreifen.
function MountButton:ResolveFallback()
	local settings = Settings()
	if not settings then return {} end
	local mode = settings.fallback or FALLBACK_CLASS
	if mode == FALLBACK_NONE then return {} end
	if mode == FALLBACK_CUSTOM then return GetCustomFallback(settings) end
	return (GetClassFallback())
end

-- --- Makro -------------------------------------------------------------------------

local MACRO_HEAD = "/dismount [mounted]\n/stopmacro [mounted]"

local function Rebuild()
	wipe(state)
	if not active then return end

	local mountID = MountButton:ResolveMount()
	if mountID then
		local name, spellID, icon = C_MountJournal.GetMountInfoByID(mountID)
		state.mountID = mountID
		state.mountName = name
		state.mountSpell = (spellID and C_Spell.GetSpellName(spellID)) or name
		state.mountIcon = icon
	end

	local pieces = MountButton:ResolveFallback()
	state.pieces = pieces
	if pieces[1] then
		state.fallbackIcon = C_Spell.GetSpellTexture(pieces[1].spellID or pieces[1].spell)
	end

	local fallback = pieces[1] and Clause(pieces) or nil
	if state.mountSpell then
		state.castFull = "[" .. MOUNT_CONDITION .. "] " .. state.mountSpell
		if fallback then
			state.castFull = state.castFull .. "; " .. fallback
			state.castFallback = fallback
		end
	else
		state.castFull = fallback
	end

	if state.castFull then
		state.macroFull = MACRO_HEAD .. "\n/cast " .. state.castFull
	else
		state.macroFull = "/dismount [mounted]"
	end
	if state.castFallback then
		state.macroFallback = MACRO_HEAD .. "\n/cast " .. state.castFallback
	end
end

-- --- Knopf -------------------------------------------------------------------------

local button = CreateFrame("Button", BUTTON_NAME, UIParent, "SecureActionButtonTemplate")
button:RegisterForClicks("AnyUp", "AnyDown")
button:SetSize(45, 45)
button:SetFrameStrata("MEDIUM")
button:SetFrameLevel(10) -- Platz für den Rahmen-Frame darunter
button:Hide()

-- Aussehen wie Blizzards Aktionsknöpfe (Blizzard_ActionBar/Mainline/ActionButtonTemplate.xml)
local icon = button:CreateTexture(nil, "BACKGROUND")
icon:SetAllPoints()
local iconMask = button:CreateMaskTexture()
iconMask:SetAtlas("UI-HUD-ActionBar-IconFrame-Mask")
iconMask:SetAllPoints(icon)
icon:AddMaskTexture(iconMask)

local function SetupStateTexture(texture)
	texture:ClearAllPoints()
	texture:SetPoint("TOPLEFT")
	texture:SetSize(46, 45)
end
button:SetNormalAtlas("UI-HUD-ActionBar-IconFrame")
SetupStateTexture(button:GetNormalTexture())
button:SetPushedAtlas("UI-HUD-ActionBar-IconFrame-Down")
SetupStateTexture(button:GetPushedTexture())
button:SetHighlightAtlas("UI-HUD-ActionBar-IconFrame-Mouseover")
SetupStateTexture(button:GetHighlightTexture())
local normalTexture = button:GetNormalTexture()

-- Hintergrund aus einer Vorlage der Aktionsleisten-Hintergründe: eigener, ungeschützter
-- Kind-Frame eine Ebene unter dem Knopf, ohne Mausabfrage. Grafik darf über ihn hinausragen.
local backdrop = CreateFrame("Frame", nil, button)
backdrop:SetAllPoints()
backdrop:EnableMouse(false)
backdrop:Hide()
backdrop.regions = {} -- [Vorlage] = { Regions }

-- Gültiger Rahmen aus den Einstellungen (unbekannte Vorlage = Aktionsknopf)
local function FrameStyle()
	local settings = Settings()
	local style = settings and settings.frame or FRAME_ACTION_BUTTON
	if style == FRAME_ACTION_BUTTON or style == FRAME_NONE then return style end
	if Backgrounds and Backgrounds:HasPreset(style) then return style end
	return FRAME_ACTION_BUTTON
end

-- Rahmen anwenden. Ändert nur Texturen und unseren Kind-Frame, geht also auch im Kampf.
local function ApplyFrameStyle()
	local style = FrameStyle()
	local preset = (style ~= FRAME_ACTION_BUTTON and style ~= FRAME_NONE) and style or nil

	-- Alpha statt Hide: Den Zustand der Normal-Grafik verwaltet der Knopf selbst
	normalTexture:SetAlpha(style == FRAME_NONE and 0 or 1)

	if preset and not backdrop.regions[preset] then
		backdrop.regions[preset] = Backgrounds:BuildPreset(preset, backdrop) or {}
	end
	for key, regions in pairs(backdrop.regions) do
		for _, region in ipairs(regions) do
			region:SetShown(key == preset)
		end
	end
	backdrop:SetFrameLevel(math.max(0, button:GetFrameLevel() - 1))
	backdrop:SetShown(preset ~= nil)
end

local cooldown = CreateFrame("Cooldown", BUTTON_NAME .. "Cooldown", button, "CooldownFrameTemplate")
cooldown:SetPoint("TOPLEFT", icon, "TOPLEFT", 3, -3)
cooldown:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", -3, 3)
cooldown:SetDrawBling(false)
cooldown:SetDrawEdge(false)

local textOverlay = CreateFrame("Frame", nil, button)
textOverlay:SetAllPoints()
textOverlay:SetFrameLevel(button:GetFrameLevel() + 5)
local hotkey = textOverlay:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmallGray")
hotkey:SetJustifyH("RIGHT")
hotkey:SetSize(37, 10)
hotkey:SetPoint("TOPRIGHT", -4, -5)

-- Kann das gewählte Reittier gerade genutzt werden? (unbekannt = ja)
local function MountUsableNow()
	if not state.mountID then return false end
	local usable = C_MountJournal.GetMountUsabilityByID(state.mountID, true)
	return usable ~= false
end

-- Soll der nächste Klick nur die Ausweichfähigkeit wirken? (nur außerhalb des Kampfes)
local function UseFallbackOnly()
	return state.macroFallback ~= nil and not InCombatLockdown() and not IsMounted() and not MountUsableNow()
end

-- Was ein Klick jetzt täte: "dismount", "mount" (+ Zauber), "spell" (+ Zauber) oder nil
local function CurrentAction()
	if not active then return nil end
	if IsMounted() then return "dismount" end
	local line = UseFallbackOnly() and state.castFallback or state.castFull
	if not line then return nil end
	local spell = SecureCmdOptionParse(line)
	if not spell or spell == "" then return nil end
	if spell == state.mountSpell then return "mount", spell end
	return "spell", spell
end

local function ShowTooltip(self)
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:SetText(L["Mount up"], 1, 1, 1)

	local kind, spell = CurrentAction()
	if kind == "dismount" then
		GameTooltip:AddLine(L["Click: dismount"], 0, 1, 0)
	elseif kind == "mount" then
		GameTooltip:AddLine(L["Click: summon %s"]:format(state.mountName or spell), 0, 1, 0)
	elseif kind == "spell" then
		GameTooltip:AddLine(L["Click: cast %s"]:format(spell), 0, 1, 0)
	elseif not (state.mountSpell or state.castFull) then
		GameTooltip:AddLine(L["No mount and no fallback ability set. Choose them in the options."], 1, 0.5, 0, true)
	else
		GameTooltip:AddLine(L["Nothing to cast here right now."], 1, 0.5, 0, true)
	end

	GameTooltip:AddLine(" ")
	GameTooltip:AddLine(L["Mount: %s"]:format(state.mountName or L["None"]), 0.8, 0.8, 0.8)
	local pieces = state.pieces
	GameTooltip:AddLine(L["Fallback: %s"]:format(pieces and pieces[1] and PieceNames(pieces) or L["None"]), 0.8, 0.8, 0.8)
	local key = GetBindingKey(BINDING)
	if key then
		GameTooltip:AddLine(L["Key: %s"]:format(GetBindingText(key)), 0.8, 0.8, 0.8)
	end
	if settingsPending then
		GameTooltip:AddLine(L["Changes to the mount button are applied after combat."], 1, 0.5, 0, true)
	end
	GameTooltip:Show()
end

local function UpdateHotkey()
	local key = GetBindingKey(BINDING)
	local text = key and GetBindingText(key, 1) or ""
	hotkey:SetText(text)
	hotkey:SetShown(text ~= "")
end

local function UpdateCooldown(kind, spell)
	if kind == "spell" then
		local info = C_Spell.GetSpellCooldown(spell)
		if info and info.isActive then
			-- Werte können im Kampf geheim sein: nur weiterreichen, nicht rechnen
			if pcall(cooldown.SetCooldown, cooldown, info.startTime, info.duration, info.modRate) then
				return
			end
		end
	end
	cooldown:Clear()
end

-- Symbol, Abklingzeit, Tastentext, Tooltip (ungeschützt, geht immer)
local function UpdateDisplay()
	local kind, spell = CurrentAction()
	local texture
	if kind == "mount" or kind == "dismount" then
		texture = state.mountIcon
	elseif kind == "spell" then
		texture = C_Spell.GetSpellTexture(spell)
	end
	icon:SetTexture(texture or state.mountIcon or state.fallbackIcon or GENERIC_ICON)
	icon:SetDesaturated(kind == nil)
	UpdateCooldown(kind, spell)
	UpdateHotkey()
	if GameTooltip:IsOwned(button) then
		ShowTooltip(button)
	end
end

button:SetScript("OnEnter", ShowTooltip)
button:SetScript("OnLeave", GameTooltip_Hide)

-- PreClick/PostClick laufen ungeschützt vor bzw. nach dem sicheren OnClick
button:SetScript("PreClick", function(self)
	if not active or InCombatLockdown() then return end
	if UseFallbackOnly() then
		self:SetAttribute("macrotext", state.macroFallback)
		swapped = true
	end
end)
button:SetScript("PostClick", function(self)
	if swapped then
		if InCombatLockdown() then
			MountButton:Apply() -- stellt nach dem Kampf wieder her
		else
			self:SetAttribute("macrotext", state.macroFull)
			swapped = false
		end
	end
	UpdateDisplay()
end)

-- --- Übernehmen --------------------------------------------------------------------

local scaleSetting = {
	get = function()
		local settings = Settings()
		return settings and settings.scale or 1
	end,
	set = function(value)
		Settings().scale = value
		MountButton:Apply()
	end,
	min = 0.5, max = 2, step = 0.05, default = 1,
}

local function NotifyOptions()
	if FUI.UI and FUI.UI.RefreshConfig then
		FUI.UI:RefreshConfig("ForeverUI")
	end
end

local regenFrame = CreateFrame("Frame")
regenFrame:SetScript("OnEvent", function(self)
	self:UnregisterEvent("PLAYER_REGEN_ENABLED")
	if pending then
		MountButton:Apply()
		NotifyOptions()
	end
end)

-- Makro neu bauen und Attribute setzen; Sichtbarkeit, Skalierung und Position übernehmen.
-- Liefert false, wenn es wegen des Kampfes aufgeschoben wurde.
function MountButton:Apply()
	if InCombatLockdown() then
		pending = true
		regenFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
		return false
	end
	pending, settingsPending, notified, swapped = false, false, false, false

	Rebuild()
	local settings = Settings()
	if active and settings then
		button:SetAttribute("type", "macro")
		button:SetAttribute("macrotext", state.macroFull)
		button:SetScale(settings.scale or 1)
		if registered then
			FUI.Positions:Apply(POSITION_KEY)
		else
			registered = true
			FUI.Positions:Register(POSITION_KEY, button,
				function() return Settings().position end,
				DEFAULT_POSITION,
				{ label = "Forever UI: " .. L["Mount button"], scale = scaleSetting })
		end
		button:SetShown(settings.show ~= false)
	else
		button:SetAttribute("type", nil)
		button:SetAttribute("macrotext", nil)
		button:Hide()
	end
	ApplyFrameStyle()
	UpdateDisplay()
	return true
end

-- Nach einer Änderung in den Optionen
local function SettingsChanged()
	if not MountButton:Apply() then
		settingsPending = true
		if not notified then
			notified = true
			FUI:Print(L["Changes to the mount button are applied after combat."])
		end
	end
end

-- Mehrere Ereignisse kurz hintereinander (z. B. SPELLS_CHANGED) zu einem Neubau bündeln
local function ScheduleApply()
	if scheduled then return end
	scheduled = true
	C_Timer.After(0, function()
		scheduled = false
		if active or button:IsShown() then
			MountButton:Apply()
		end
	end)
end

-- --- Ereignisse --------------------------------------------------------------------

local REBUILD_EVENTS = {
	"PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "SPELLS_CHANGED", "LEARNED_SPELL_IN_SKILL_LINE",
	"NEW_MOUNT_ADDED", "COMPANION_LEARNED", "COMPANION_UNLEARNED",
}
local MOUNT_LIST_EVENTS = {
	NEW_MOUNT_ADDED = true, COMPANION_LEARNED = true, COMPANION_UNLEARNED = true,
}
-- Nur Anzeige (günstig): Symbol, Abklingzeit, Tastentext
local DISPLAY_EVENTS = {
	"PLAYER_MOUNT_DISPLAY_CHANGED", "MOUNT_JOURNAL_USABILITY_CHANGED", "ZONE_CHANGED",
	"ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
	"UPDATE_SHAPESHIFT_FORM", "SPELL_UPDATE_COOLDOWN", "SPELL_UPDATE_USABLE", "UPDATE_BINDINGS",
}

local rebuildEvents = {}
local eventFrame = CreateFrame("Frame")
for _, event in ipairs(REBUILD_EVENTS) do
	rebuildEvents[event] = true
	pcall(eventFrame.RegisterEvent, eventFrame, event)
end
for _, event in ipairs(DISPLAY_EVENTS) do
	pcall(eventFrame.RegisterEvent, eventFrame, event)
end
eventFrame:SetScript("OnEvent", function(_, event)
	if MOUNT_LIST_EVENTS[event] then
		mountList = nil
		NotifyOptions()
	end
	if rebuildEvents[event] then
		ScheduleApply()
	elseif active then
		UpdateDisplay()
	end
end)

-- --- Optionen ----------------------------------------------------------------------

local function GetMountList()
	if mountList then return mountList end
	mountList = {}
	if C_MountJournal and C_MountJournal.GetMountIDs then
		for _, mountID in ipairs(C_MountJournal.GetMountIDs() or {}) do
			local name, _, mountIcon, _, _, _, _, _, _, shouldHideOnChar, isCollected = C_MountJournal.GetMountInfoByID(mountID)
			if name and isCollected and not shouldHideOnChar then
				table.insert(mountList, { id = mountID, name = name, icon = mountIcon })
			end
		end
	end
	table.sort(mountList, function(a, b) return a.name < b.name end)
	return mountList
end

local function MountLabel(name, mountIcon)
	if mountIcon then
		return ("|T%s:16:16:0:0|t %s"):format(mountIcon, name)
	end
	return name
end

local function MountValues()
	local values = { [NONE] = L["None"] }
	for _, mount in ipairs(GetMountList()) do
		values[mount.id] = MountLabel(mount.name, mount.icon)
	end
	-- Gewähltes Reittier, das dieser Charakter nicht hat (Profil von einem anderen Charakter)
	local settings = Settings()
	local stored = settings and settings.mountID
	if stored and not values[stored] then
		local name, _, mountIcon = C_MountJournal.GetMountInfoByID(stored)
		if name then
			values[stored] = MountLabel(name, mountIcon) .. " |cff999999(" .. L["not available on this character"] .. ")|r"
		end
	end
	return values
end

local function MountSorting()
	local sorting = { NONE }
	local settings = Settings()
	local stored = settings and settings.mountID
	local listed = false
	for _, mount in ipairs(GetMountList()) do
		table.insert(sorting, mount.id)
		if mount.id == stored then listed = true end
	end
	if stored and not listed then
		table.insert(sorting, 2, stored)
	end
	return sorting
end

local function Highlight(text)
	return "|cffffd100" .. text .. "|r"
end

local function ClassInfoText()
	local pieces, hasAbility = GetClassFallback()
	local text
	if not hasAbility then
		text = L["None"]
	elseif not pieces[1] then
		text = L["none learned yet"]
	else
		text = PieceNames(pieces)
	end
	return L["Class ability of this character: %s"]:format(Highlight(text))
end

local function CustomInfoText()
	local settings = Settings()
	local input = settings and settings.customSpell or ""
	if strtrim(input) == "" then
		return L["Enter a spell name or ID."]
	end
	local name, spellID, spellIcon = LookupSpell(input)
	if not name then
		return "|cffff5555" .. L["No spell found for: %s"]:format(input) .. "|r"
	end
	local label = spellIcon and ("|T%s:16:16:0:0|t %s"):format(spellIcon, name) or name
	if IsKnown(spellID) then
		return L["Spell: %s (known)"]:format(Highlight(label))
	end
	return L["Spell: %s (not known)"]:format(Highlight(label))
end

local function FrameValues()
	local values = {
		[FRAME_ACTION_BUTTON] = L["Action button"],
		[FRAME_NONE] = L["None"],
	}
	if Backgrounds then
		for key, name in Backgrounds:IteratePresets() do
			if not values[key] then values[key] = name end
		end
	end
	return values
end

local function FrameSorting()
	local sorting = { FRAME_ACTION_BUTTON, FRAME_NONE }
	if Backgrounds then
		for key in Backgrounds:IteratePresets() do
			if key ~= FRAME_ACTION_BUTTON and key ~= FRAME_NONE then
				table.insert(sorting, key)
			end
		end
	end
	return sorting
end

-- Im Raster: Info / [Knopf anzeigen][Größe] / [Rahmen][Reittier] / [Ausweichfähigkeit][Zauber]
-- / Infotexte / Position: [Ankerpunkt][Zurücksetzen] / [Horizontal][Vertikal]
local function Options()
	return {
		info = {
			type = "description",
			order = 0,
			name = L["A button that mounts up. Where mounting is not possible (indoors, in combat, while swimming, without a mount) it uses the fallback ability instead."]
				.. "\n" .. L["Bind a key under Esc > Options > Keybindings > AddOns. Move the button with the sliders below or in Edit Mode."],
		},
		pending = {
			type = "description",
			order = 0.5,
			name = "|cffff8800" .. L["Changes to the mount button are applied after combat."] .. "|r",
			hidden = function() return not settingsPending end,
		},
		show = {
			type = "toggle",
			order = 1,
			width = "normal",
			name = L["Show button"],
			desc = L["The keybinding works even when the button is hidden."],
			get = function() return Settings().show ~= false end,
			set = function(_, value)
				Settings().show = value
				SettingsChanged()
			end,
		},
		scale = {
			type = "range",
			order = 1.5,
			name = L["Scale"],
			min = 0.5, max = 2, step = 0.05, isPercent = true,
			get = function() return scaleSetting.get() end,
			set = function(_, value)
				Settings().scale = value
				SettingsChanged()
			end,
		},
		frame = {
			type = "select",
			order = 2,
			name = L["Frame"],
			desc = L["With an action bar background the action button frame stays and the background is drawn around the button like around a bar."],
			values = FrameValues,
			sorting = FrameSorting(),
			get = function() return FrameStyle() end,
			set = function(_, value)
				Settings().frame = value
				ApplyFrameStyle() -- nur Texturen: sofort, auch im Kampf
			end,
		},
		mount = {
			type = "select",
			order = 10,
			name = L["Mount"],
			desc = L["Only mounts this character has collected are listed."],
			values = MountValues,
			sorting = MountSorting(),
			get = function() return Settings().mountID or NONE end,
			set = function(_, value)
				Settings().mountID = value ~= NONE and value or nil
				SettingsChanged()
			end,
		},
		fallback = {
			type = "select",
			order = 20,
			name = L["Fallback ability"],
			desc = L["Used where mounting is not possible: indoors, in combat, while swimming or without a mount."],
			values = {
				[FALLBACK_CLASS] = L["Class ability"],
				[FALLBACK_NONE] = L["None"],
				[FALLBACK_CUSTOM] = L["Custom spell"],
			},
			sorting = { FALLBACK_CLASS, FALLBACK_NONE, FALLBACK_CUSTOM },
			get = function() return Settings().fallback or FALLBACK_CLASS end,
			set = function(_, value)
				Settings().fallback = value
				SettingsChanged()
			end,
		},
		customSpell = {
			type = "input",
			order = 21,
			name = L["Spell name or ID"],
			hidden = function() return Settings().fallback ~= FALLBACK_CUSTOM end,
			get = function() return Settings().customSpell or "" end,
			set = function(_, value)
				Settings().customSpell = strtrim(value or "")
				SettingsChanged()
			end,
		},
		customInfo = {
			type = "description",
			order = 22,
			name = CustomInfoText,
			hidden = function() return Settings().fallback ~= FALLBACK_CUSTOM end,
		},
		classInfo = {
			type = "description",
			order = 23,
			name = ClassInfoText,
		},
		macro = {
			type = "description",
			order = 24,
			name = function()
				if not state.macroFull then return "" end
				return L["Current macro:"] .. "\n|cff999999" .. state.macroFull .. "|r"
			end,
			hidden = function() return not state.macroFull end,
		},
		position = {
			type = "group",
			inline = true,
			order = 30,
			name = L["Position"],
			hidden = function() return not FUI.Positions:IsRegistered(POSITION_KEY) end,
			args = FUI.Positions:GetOptionsArgs(POSITION_KEY, 1),
		},
	}
end

-- --- Feature -----------------------------------------------------------------------

ns.Extras:RegisterFeature(KEY, {
	name = L["Mount button"],
	desc = L["Adds a button that mounts up, or uses your class's movement ability where mounting is not possible."],
	default = true,
	defaults = {
		show = true,
		frame = FRAME_ACTION_BUTTON, -- "actionButton", "none" oder Vorlage der Aktionsleisten-Hintergründe
		mountID = nil,           -- gewähltes Reittier (mountID), nil = keins
		fallback = FALLBACK_CLASS, -- "class", "none" oder "custom"
		customSpell = "",         -- Name oder ID bei "custom"
		scale = 1,
		position = {},            -- { point, x, y } für FUI.Positions
	},
	options = Options,
	enable = function()
		active = true
		MountButton:Apply()
	end,
	disable = function()
		active = false
		MountButton:Apply()
	end,
})
