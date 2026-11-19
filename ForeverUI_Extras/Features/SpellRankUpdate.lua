local _, ns = ...
local FUI = _G.ForeverUI
local L = FUI.L

--[[
	Neue Zauberränge auf die Aktionsleisten übernehmen.

	Lernt man einen neuen Rang (meist beim Lehrer, oft mehrere auf einmal), sucht das Feature
	auf den Aktionsleisten nach niedrigeren Rängen desselben Zaubers und fragt, ob sie ersetzt
	werden sollen (oder ersetzt sie gleich, oder tut nichts – Einstellung "mode").

	Aufbau (Quelle: Gethe/wow-ui-source, Branch "forever"):
	- Der Client tauscht Ränge auf den Leisten nicht selbst aus; im Lua-Code gibt es dafür weder
	  Logik noch CVar. Blizzard_ActionBar/Camelot/ActionButtonUtilOverrides.lua markiert im
	  Zauberbuch nur den höchsten Rang als "fehlt auf den Leisten" (C_ActionBar.IsHighestSpellRank).
	  Tauscht ihn doch einmal etwas anderes aus, findet die Suche keine alten Ränge mehr und es
	  passiert nichts.
	- Gelernt: LEARNED_SPELL_IN_SKILL_LINE (spellID); LEARNED_SPELL_IN_TAB gibt es seit 11.0 nicht
	  mehr. SPELLS_CHANGED feuert auch beim Login und zählt nicht. Ereignisse werden 0,5 Sekunden
	  gesammelt, damit ein Lehrerbesuch nur eine Abfrage ergibt.
	- Gleicher Zauber, anderer Rang: gleicher Name (C_Spell.GetSpellName), Rang als Zahl aus dem
	  Untertitel (C_Spell.GetSpellSubtext, "Rang 3"/"Rank 3"); ohne Zahl entscheidet
	  C_ActionBar.IsHighestSpellRank. Ein gelernter Rang, der nicht der höchste bekannte ist
	  (Lehrer bringt Rang 3 und 4), wird übergangen; Rang 4 ersetzt dann alles darunter.
	- Plätze: GetActionInfo(slot) -> "spell", spellID. Seiten 1–10 (Haupt- und Zusatzleisten,
	  Haltungs-/Gestaltseiten, Slots 1–120) und 13–15 (MultiBar5–7, Slots 145–180). Seiten 11/12
	  (121–144) belegt der Client selbst (Besessen-/Fahrzeugleiste), die Begleiterleiste ist eigen.
	- Ersetzen nur außerhalb des Kampfes: C_Spell.PickupSpell(neue ID) legt genau diesen Rang
	  auf den Cursor (geprüft über GetCursorInfo, sonst über den Zauberbuch-Eintrag der ID),
	  PlaceAction(slot) tauscht ihn ein (der alte Rang landet auf dem Cursor), ClearCursor()
	  wirft den alten weg. Vorher wird jeder Platz neu gelesen; was sich seit der Abfrage
	  geändert hat, bleibt unangetastet. Liegt gerade etwas auf dem Cursor, wird gewartet.
	- Im Kampf gelernt: Abfrage nach PLAYER_REGEN_ENABLED. Beginnt der Kampf, während die
	  Abfrage offen ist, wird "Ersetzen" bis zum Kampfende aufgeschoben (Hinweis im Chat).
]]

local KEY = "spellRankUpdate"
local POPUP = "FOREVERUI_SPELL_RANK_UPDATE"

local MODE_ASK = "ask"
local MODE_AUTO = "auto"
local MODE_NEVER = "never"

local COLLECT_DELAY = 0.5   -- Sekunden, in denen gelernte Ränge gesammelt werden
local CURSOR_RETRY = 0.5    -- Sekunden bis zum nächsten Versuch, wenn der Cursor belegt ist
local CURSOR_TRIES = 60     -- höchstens so oft warten (30 Sekunden)
local MAX_LISTED = 6        -- so viele Zauber stehen höchstens einzeln in der Abfrage

-- Aktionsplätze, die der Spieler selbst belegt (siehe oben)
local SLOT_RANGES = { { 1, 120 }, { 145, 180 } }

local enabled = false
local pending = {}       -- [spellID] = true: gelernt, noch nicht ausgewertet
local collecting = false -- Sammel-Timer läuft
local deferredJobs = nil -- nach dem Kampf zu ersetzen (Liste wie BuildJobs)

local eventFrame = CreateFrame("Frame")

-- --- Einstellungen -----------------------------------------------------------------

local function GetMode()
	local settings = ns.Extras:GetFeatureSettings(KEY)
	local mode = settings and settings.mode
	if mode == MODE_AUTO or mode == MODE_NEVER then
		return mode
	end
	return MODE_ASK
end

-- --- Ränge -------------------------------------------------------------------------

-- Rang als Zahl aus dem Untertitel ("Rang 3" -> 3), nil ohne Rang
local function GetRank(spellID)
	local subtext = C_Spell.GetSpellSubtext(spellID)
	local digits = subtext and subtext:match("(%d+)")
	return digits and tonumber(digits) or nil
end

-- nil, wenn der Client die Abfrage nicht kennt
local function IsHighestRank(spellID)
	if C_ActionBar and C_ActionBar.IsHighestSpellRank then
		return C_ActionBar.IsHighestSpellRank(spellID)
	end
	return nil
end

-- Ist oldID ein niedrigerer Rang des Zaubers job (gleicher Name)?
local function IsLowerRank(oldID, job)
	if oldID == job.newID then return false end
	if C_Spell.GetSpellName(oldID) ~= job.name then return false end
	local oldRank = GetRank(oldID)
	if oldRank and job.newRank then
		return oldRank < job.newRank, oldRank
	end
	-- Ohne Rangzahlen: der alte darf nicht der höchste bekannte Rang sein
	return IsHighestRank(oldID) == false, oldRank
end

-- Zauber, den der Platz tatsächlich wirkt (bei Überschreibungen nicht die ID aus GetActionInfo)
local function EffectiveSpell(slot)
	if C_ActionBar and C_ActionBar.GetSpell then
		return C_ActionBar.GetSpell(slot)
	end
	return nil
end

local function IsKnown(spellID)
	if C_SpellBook and C_SpellBook.IsSpellKnown then
		return C_SpellBook.IsSpellKnown(spellID)
	end
	return IsSpellKnown and IsSpellKnown(spellID) or false
end

-- Aus gelernten Zauber-IDs die Aufträge bauen:
-- { { newID, name, newRank, slots = { { slot, oldID, oldRank }, ... } }, ... }, nach Name sortiert.
-- Leer, wenn auf den Leisten nichts zu ersetzen ist.
local function BuildJobs(spellIDs)
	local byName = {}
	for spellID in pairs(spellIDs) do
		local name = C_Spell.GetSpellName(spellID)
		-- Nur der höchste bekannte Rang zählt (Lehrer bringt oft mehrere Ränge auf einmal)
		if name and IsKnown(spellID) and IsHighestRank(spellID) ~= false then
			local rank = GetRank(spellID)
			local current = byName[name]
			if not current or (rank and current.newRank and rank > current.newRank) then
				byName[name] = { newID = spellID, name = name, newRank = rank, slots = {} }
			end
		end
	end
	if not next(byName) then return {} end

	for _, range in ipairs(SLOT_RANGES) do
		for slot = range[1], range[2] do
			local actionType, id = GetActionInfo(slot)
			if actionType == "spell" and type(id) == "number" then
				local job = byName[C_Spell.GetSpellName(id) or ""]
				-- Zeigt der Platz den neuen Rang schon (Client führt ihn selbst nach), nichts tun
				if job and EffectiveSpell(slot) ~= job.newID then
					local lower, oldRank = IsLowerRank(id, job)
					if lower then
						table.insert(job.slots, { slot = slot, oldID = id, oldRank = oldRank })
					end
				end
			end
		end
	end

	local jobs = {}
	for _, job in pairs(byName) do
		if #job.slots > 0 then
			table.insert(jobs, job)
		end
	end
	table.sort(jobs, function(a, b) return a.name < b.name end)
	return jobs
end

-- --- Ersetzen ----------------------------------------------------------------------

-- Genau diesen Rang auf den Cursor legen; true, wenn er dort liegt
local function PickupExactSpell(spellID)
	C_Spell.PickupSpell(spellID)
	local cursorType, _, _, cursorSpellID = GetCursorInfo()
	if cursorType == "spell" and cursorSpellID == spellID then
		return true
	end
	ClearCursor()

	-- Ersatzweg: der Zauberbuch-Eintrag genau dieser ID (jeder Rang hat einen eigenen)
	if C_SpellBook and C_SpellBook.FindSpellBookSlotForSpell then
		local index, bank = C_SpellBook.FindSpellBookSlotForSpell(spellID, true, false)
		if index then
			C_SpellBook.PickupSpellBookItem(index, bank)
			cursorType, _, _, cursorSpellID = GetCursorInfo()
			if cursorType == "spell" and cursorSpellID == spellID then
				return true
			end
			ClearCursor()
		end
	end
	return false
end

-- Einen Platz austauschen; true bei Erfolg
local function ReplaceSlot(newID, entry)
	-- Platz neu lesen: nur austauschen, was noch genau der alte Rang ist
	local actionType, id = GetActionInfo(entry.slot)
	if actionType ~= "spell" or id ~= entry.oldID then
		return false
	end
	if not PickupExactSpell(newID) then
		return false
	end
	PlaceAction(entry.slot)
	ClearCursor() -- der alte Rang liegt jetzt auf dem Cursor
	actionType, id = GetActionInfo(entry.slot)
	return actionType == "spell" and (id == newID or EffectiveSpell(entry.slot) == newID)
end

local function MergeJobs(target, jobs)
	for _, job in ipairs(jobs) do
		table.insert(target, job)
	end
	return target
end

local ReplaceJobs

local function DeferUntilCombatEnds(jobs, announce)
	deferredJobs = MergeJobs(deferredJobs or {}, jobs)
	eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
	if announce then
		FUI:Print(L["Your action bars will be updated to the new spell ranks after combat."])
	end
end

function ReplaceJobs(jobs, tries)
	if InCombatLockdown() then
		DeferUntilCombatEnds(jobs, true)
		return
	end
	-- Etwas auf dem Cursor gehört dem Spieler: warten, bis er es abgelegt hat
	if GetCursorInfo() then
		tries = (tries or 0) + 1
		if tries <= CURSOR_TRIES then
			C_Timer.After(CURSOR_RETRY, function()
				if enabled then ReplaceJobs(jobs, tries) end
			end)
		end
		return
	end

	local count = 0
	for _, job in ipairs(jobs) do
		if IsKnown(job.newID) then
			for _, entry in ipairs(job.slots) do
				if ReplaceSlot(job.newID, entry) then
					count = count + 1
				end
			end
		end
	end
	ClearCursor()

	if count == 1 then
		FUI:Print(L["1 action slot updated to a new spell rank."])
	elseif count > 1 then
		FUI:Print(L["%d action slots updated to new spell ranks."]:format(count))
	end
end

-- --- Abfrage -----------------------------------------------------------------------

local function JobLine(job)
	-- Alte Ränge aufsteigend, unbekannte (ohne Zahl) als "?" am Ende
	local numbers, seen, unknown = {}, {}, false
	for _, entry in ipairs(job.slots) do
		if entry.oldRank then
			if not seen[entry.oldRank] then
				seen[entry.oldRank] = true
				table.insert(numbers, entry.oldRank)
			end
		else
			unknown = true
		end
	end
	table.sort(numbers)
	local oldRanks = {}
	for _, rank in ipairs(numbers) do
		table.insert(oldRanks, tostring(rank))
	end
	if unknown then
		table.insert(oldRanks, "?")
	end
	local ranks = L["%s (rank %s to %s)"]:format(job.name, table.concat(oldRanks, "/"),
		job.newRank and tostring(job.newRank) or "?")
	if #job.slots == 1 then
		return L["%s: 1 slot"]:format(ranks)
	end
	return L["%s: %d slots"]:format(ranks, #job.slots)
end

local function PopupText(jobs)
	local lines = { L["You learned new spell ranks. Replace the lower ranks on your action bars?"], "" }
	for index, job in ipairs(jobs) do
		if index > MAX_LISTED then
			table.insert(lines, L["and %d more"]:format(#jobs - MAX_LISTED))
			break
		end
		table.insert(lines, JobLine(job))
	end
	return table.concat(lines, "\n")
end

StaticPopupDialogs[POPUP] = {
	text = "%s",
	button1 = L["Replace"],
	button2 = L["Keep"],
	OnAccept = function(_, data)
		if data and data.jobs then
			ReplaceJobs(data.jobs) -- prüft selbst auf Kampf und schiebt dann auf
		end
	end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true, -- Esc = Behalten
	preferredIndex = 3,
}

local function Ask(jobs)
	-- Eine offene Abfrage wird um die neuen Ränge ergänzt statt eine zweite zu öffnen
	if StaticPopup_Visible(POPUP) then
		local dialog = StaticPopup_FindVisible and StaticPopup_FindVisible(POPUP)
		local data = dialog and dialog.data
		if data and data.jobs then
			local merged, byID = {}, {}
			for _, job in ipairs(jobs) do
				byID[job.newID] = true
				table.insert(merged, job)
			end
			for _, job in ipairs(data.jobs) do
				if not byID[job.newID] then
					table.insert(merged, job)
				end
			end
			table.sort(merged, function(a, b) return a.name < b.name end)
			jobs = merged
		end
		StaticPopup_Hide(POPUP)
	end
	StaticPopup_Show(POPUP, PopupText(jobs), nil, { jobs = jobs })
end

-- --- Auswertung --------------------------------------------------------------------

local function Evaluate()
	collecting = false
	if not enabled or not next(pending) then return end

	-- Im Kampf weder fragen noch ersetzen: nach dem Kampf erneut auswerten
	if InCombatLockdown() then
		eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
		return
	end

	local learned = pending
	pending = {}
	local mode = GetMode()
	if mode == MODE_NEVER then return end

	local jobs = BuildJobs(learned)
	if #jobs == 0 then return end

	if mode == MODE_AUTO then
		ReplaceJobs(jobs)
	else
		Ask(jobs)
	end
end

local function OnLearned(spellID)
	if not enabled or type(spellID) ~= "number" or not IsLoggedIn() then return end
	if GetMode() == MODE_NEVER then return end
	pending[spellID] = true
	if not collecting then
		collecting = true
		C_Timer.After(COLLECT_DELAY, Evaluate)
	end
end

eventFrame:SetScript("OnEvent", function(self, event, ...)
	if event == "LEARNED_SPELL_IN_SKILL_LINE" then
		OnLearned((...))
	elseif event == "PLAYER_REGEN_ENABLED" then
		self:UnregisterEvent("PLAYER_REGEN_ENABLED")
		if not enabled then return end
		if deferredJobs then
			local jobs = deferredJobs
			deferredJobs = nil
			ReplaceJobs(jobs)
		end
		if next(pending) and not collecting then
			Evaluate()
		end
	end
end)

-- --- Feature -----------------------------------------------------------------------

local function Options()
	return {
		info = {
			type = "description",
			order = 0,
			name = L["When you learn a new spell rank, Forever UI looks for lower ranks of the same spell on your action bars (not on the pet bar) and replaces them with the new rank. Nothing is changed in combat; it happens after combat."],
		},
		mode = {
			type = "select",
			order = 1,
			name = L["When a new rank is learned"],
			desc = L["Ask: a dialog lists the spells and their action slots. Replace automatically: without asking, with a note in chat."],
			values = {
				[MODE_ASK] = L["Ask"],
				[MODE_AUTO] = L["Replace automatically"],
				[MODE_NEVER] = L["Never"],
			},
			sorting = { MODE_ASK, MODE_AUTO, MODE_NEVER },
			get = function() return GetMode() end,
			set = function(_, value)
				ns.Extras:GetFeatureSettings(KEY).mode = value
			end,
		},
	}
end

ns.Extras:RegisterFeature(KEY, {
	name = L["New spell ranks on action bars"],
	desc = L["Offers to replace lower spell ranks on your action bars when you learn a new rank."],
	default = true,
	defaults = { mode = MODE_ASK },
	options = Options,
	enable = function()
		enabled = true
		eventFrame:RegisterEvent("LEARNED_SPELL_IN_SKILL_LINE")
	end,
	disable = function()
		enabled = false
		eventFrame:UnregisterEvent("LEARNED_SPELL_IN_SKILL_LINE")
		eventFrame:UnregisterEvent("PLAYER_REGEN_ENABLED")
		pending = {}
		deferredJobs = nil
		if StaticPopup_Visible(POPUP) then
			StaticPopup_Hide(POPUP)
		end
	end,
})
