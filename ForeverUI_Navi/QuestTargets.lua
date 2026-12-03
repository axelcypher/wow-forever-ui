local _, ns = ...
local Navi = ns.Navi
local FUI = _G.ForeverUI
local L = FUI.L

--[[
	Questziele als Navi-Ziel: Navi:SetQuestDestination(questID, objectiveIndex | "turnin" | nil).

	Woher die Position kommt (in dieser Reihenfolge):
	1. Client: Der Quest-POI des Questlogs. GetQuestUiMapID(questID, true) nennt die Karte,
	   C_QuestLog.GetQuestsOnMap(uiMapID) die Punkte { questID, x, y } darauf (ersatzweise die Karte
	   des Spielers und deren Kontinent; Aufgaben über C_TaskQuest.GetQuestLocation). Der Client hat
	   je Quest und Karte EINEN Punkt: solange die Quest offen ist, das Ziel (Mitte der Zielfläche),
	   ist sie fertig, der Abgabeort. Die Zielflächen selbst ("Blobs") zeichnet der Client in C,
	   ihre Form ist für Addons nicht lesbar; deshalb gilt der POI-Punkt und nicht der nächste Punkt
	   der Fläche. Einzelne Ziele (Kill 8 X, Sammle Y) haben keine eigenen Punkte.
	2. ForeverQuestUI (Schwesteraddon, Daten in ForeverQuestUI_Data, nur gelesen): Abgabe-NPC bzw.
	   -Objekt aus ForeverQuestsDB (mit den Korrekturen aus ForeverQuestUI_QuestOverlay) und dessen
	   Spawnpunkt aus ForeverQuestUI_Spawns (der nächste zum Spieler). Spawns gibt es dort nur für
	   Questgeber und Abgaben; NPCs/Objekte eines Ziels haben nur dann einen Punkt, wenn sie
	   zufällig auch Questgeber sind. Das Datenaddon wird nur auf ausdrücklichen Wunsch geladen
	   (Navigieren zu einer Quest), und nur, wenn ForeverQuestUI selbst geladen ist.
	3. Client: C_QuestLog.GetNextWaypoint(questID) (Zwischenziel, z. B. ein Durchgang).

	Höhle/Gebäude: Die Punkte sind zweidimensional. Das Ziel bekommt prefer = "below": Liegt an der
	Stelle eine begehbare Fläche UNTER dem Gelände (Höhle, Tunnel, Stadt unter der Erde), wählt die
	Wegesuche die tiefste davon (Router/WalkSearch.lua, WalkSearch.FloorFor), sonst wie bisher die
	billigste Fläche an der Stelle. So führt der Weg durch den Höhleneingang statt auf den Berg
	darüber.

	Einstiege: Suchleiste auf der Weltkarte (UI/Search.lua, Abschnitt "Quests"), Rechtsklick-Menü
	im Questlog (Menü-Tag MENU_QUEST_MAP_LOG_TITLE, owner.questID) und in der Zielverfolgung
	(MENU_QUEST_OBJECTIVE_TRACKER; die Quest kommt dort nicht mit, deshalb merkt sich das Navi die
	Quest unter der Maus über EventRegistry "OnQuestBlockHeader.OnEnter" und prüft, dass die Maus
	noch auf deren Kopfzeile steht). Nur Menu.ModifyMenu und EventRegistry, nichts am Blizzard-Frame.
]]

local QuestTargets = {}
ns.QuestTargets = QuestTargets

local FQUI_ADDON, FQUI_DATA = "ForeverQuestUI", "ForeverQuestUI_Data"
local EMPTY = {}

local function Accessible(value)
	if issecretvalue and issecretvalue(value) then return false end
	if canaccessvalue and not canaccessvalue(value) then return false end
	return true
end

local function Number(value)
	if value == nil or not Accessible(value) then return nil end
	return tonumber(value)
end

local function Call(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, a, b, c = pcall(fn, ...)
	if ok then return a, b, c end
	return nil
end

-- ===== Questlog ========================================================================

function QuestTargets:Title(questID)
	local title = C_QuestLog and Call(C_QuestLog.GetTitleForQuestID, questID)
	if type(title) == "string" and title ~= "" and Accessible(title) then return title end
	return L["Quest %d"]:format(questID)
end

function QuestTargets:IsComplete(questID)
	if not C_QuestLog then return false end
	return Call(C_QuestLog.ReadyForTurnIn, questID) and true or Call(C_QuestLog.IsComplete, questID) and true or false
end

-- Ziele der Quest: { text, type, finished } (leer, wenn der Client nichts liefert)
function QuestTargets:Objectives(questID)
	local list = C_QuestLog and Call(C_QuestLog.GetQuestObjectives, questID)
	if type(list) ~= "table" then return {} end
	local out = {}
	for index, objective in ipairs(list) do
		if type(objective) == "table" and Accessible(objective.text) then
			out[index] = { text = objective.text or "", type = objective.type, finished = objective.finished and true or false }
		else
			out[index] = { text = "", finished = false }
		end
	end
	return out
end

-- Erstes offenes Ziel oder nil
function QuestTargets:FirstOpen(questID)
	for index, objective in ipairs(self:Objectives(questID)) do
		if not objective.finished then return index end
	end
	return nil
end

-- Kurzer Zieltext ohne Fortschritt ("Koboldungeziefer getötet: 3/10" -> "Koboldungeziefer getötet")
function QuestTargets.ShortText(text)
	if type(text) ~= "string" then return "" end
	text = text:gsub("%s*:?%s*%d+%s*/%s*%d+%s*$", ""):gsub("^%s*%d+%s*/%s*%d+%s*", "")
	return text
end

-- Quests im Log: { questID, title, level, zone (Überschrift im Log), complete } in Log-Reihenfolge
function QuestTargets:LogQuests()
	local out = {}
	if not (C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo) then return out end
	local count = Call(C_QuestLog.GetNumQuestLogEntries) or 0
	local header
	for index = 1, count do
		local info = Call(C_QuestLog.GetInfo, index)
		if type(info) == "table" then
			if info.isHeader then
				header = Accessible(info.title) and info.title or nil
			elseif not info.isHidden and info.questID and Accessible(info.questID) and not info.isTask then
				out[#out + 1] = {
					questID = info.questID,
					title = Accessible(info.title) and info.title or self:Title(info.questID),
					level = Number(info.level),
					zone = header,
					complete = self:IsComplete(info.questID),
				}
			end
		end
	end
	return out
end

-- ===== Client: Quest-POI ================================================================

local function Parent(uiMap)
	local info = uiMap and C_Map.GetMapInfo(uiMap)
	return info and info.parentMapID ~= 0 and info.parentMapID or nil
end

local function ContinentOf(uiMap)
	local guard = 0
	while uiMap and guard < 10 do
		local info = C_Map.GetMapInfo(uiMap)
		if not info then return nil end
		if info.mapType == Enum.UIMapType.Continent then return uiMap end
		uiMap = info.parentMapID ~= 0 and info.parentMapID or nil
		guard = guard + 1
	end
	return nil
end

-- Punkt der Quest auf einer Karte (normiert) oder nil
local function PointOnMap(questID, uiMap)
	local quests = C_QuestLog.GetQuestsOnMap and Call(C_QuestLog.GetQuestsOnMap, uiMap)
	if type(quests) == "table" then
		for _, quest in ipairs(quests) do
			if Accessible(quest.questID) and quest.questID == questID then
				local x, y = Number(quest.x), Number(quest.y)
				if x and y and x > 0 and y > 0 then return x, y end
			end
		end
	end
	if C_TaskQuest and C_TaskQuest.GetQuestLocation then
		local x, y = Call(C_TaskQuest.GetQuestLocation, questID, uiMap)
		x, y = Number(x), Number(y)
		if x and y and x > 0 and y > 0 then return x, y end
	end
	return nil
end

-- Karten, auf denen der POI gesucht wird: Questkarte, Karte des Spielers, deren Elternkarte und Kontinent
local function CandidateMaps(questID)
	local maps, seen = {}, {}
	local function Add(uiMap)
		uiMap = Number(uiMap)
		if uiMap and uiMap > 0 and not seen[uiMap] then
			seen[uiMap] = true
			maps[#maps + 1] = uiMap
		end
	end
	if type(GetQuestUiMapID) == "function" then
		Add(Call(GetQuestUiMapID, questID, true))
		Add(Call(GetQuestUiMapID, questID))
	end
	local player = C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
	Add(player)
	Add(Parent(player))
	Add(ContinentOf(maps[1]))
	Add(ContinentOf(player))
	return maps
end

function QuestTargets:ClientPOI(questID)
	if not (C_QuestLog and C_Map) then return nil end
	for _, uiMap in ipairs(CandidateMaps(questID)) do
		local x, y = PointOnMap(questID, uiMap)
		if x then return { uiMapID = uiMap, x = x, y = y, source = "poi" } end
	end
	return nil
end

function QuestTargets:ClientWaypoint(questID)
	if not (C_QuestLog and C_QuestLog.GetNextWaypoint) then return nil end
	local uiMap, x, y = Call(C_QuestLog.GetNextWaypoint, questID)
	uiMap, x, y = Number(uiMap), Number(x), Number(y)
	if uiMap and x and y and x > 0 and y > 0 then
		local text = C_QuestLog.GetNextWaypointText and Call(C_QuestLog.GetNextWaypointText, questID)
		return { uiMapID = uiMap, x = x, y = y, source = "waypoint",
			note = type(text) == "string" and Accessible(text) and text ~= "" and text or nil }
	end
	return nil
end

-- ===== ForeverQuestUI ===================================================================

-- Daten von ForeverQuestUI (nur lesen). load = true lädt das Datenaddon, wenn ForeverQuestUI läuft.
function QuestTargets:FQUIData(load)
	if type(rawget(_G, "ForeverQuestsDB")) ~= "table" and load and C_AddOns
		and C_AddOns.IsAddOnLoaded(FQUI_ADDON) and not C_AddOns.IsAddOnLoaded(FQUI_DATA) then
		pcall(C_AddOns.LoadAddOn, FQUI_DATA)
	end
	local db = rawget(_G, "ForeverQuestsDB")
	local spawns = rawget(_G, "ForeverQuestUI_Spawns")
	if type(db) ~= "table" or type(db.quests) ~= "table" or type(spawns) ~= "table" then return nil end
	return db, spawns, rawget(_G, "ForeverQuestUI_QuestOverlay")
end

-- Datensatz der Quest wie in ForeverQuestUI: Grunddaten, ersetzte Felder aus overlay.fixes, sonst overlay.quests
local function FQUIQuest(db, overlay, questID)
	local quest = db.quests[questID]
	local fixes = type(overlay) == "table" and type(overlay.fixes) == "table" and overlay.fixes[questID]
	if quest and fixes then
		local copy = {}
		for key, value in pairs(quest) do copy[key] = value end
		for key, value in pairs(fixes) do copy[key] = value end
		return copy
	end
	if not quest and type(overlay) == "table" and type(overlay.quests) == "table" then
		quest = overlay.quests[questID]
	end
	return quest
end

local function Coord(value)
	value = tonumber(value)
	if value and value > 1 then value = value / 100 end
	return value
end

-- Nächster Spawnpunkt einer Liste von IDs ({ uiMapID, x, y, name }) zum Spieler
local function NearestSpawn(list, ids)
	local here = Navi:PlayerPoint()
	local best, bestDistance
	for _, id in ipairs(ids or EMPTY) do
		id = type(id) == "table" and id[1] or id
		local entry = list and list[id]
		if type(entry) == "table" and type(entry.spawns) == "table" then
			for uiMap, points in pairs(entry.spawns) do
				for _, point in ipairs(points) do
					local x, y = Coord(point[1] or point.x), Coord(point[2] or point.y)
					if x and y then
						-- Gleicher Kontinent: Abstand; anderer Kontinent bzw. ohne Standort: danach;
						-- nicht umrechenbar (Instanzkarte): zuletzt
						local distance = 1e12
						local ok, continent, world = pcall(C_Map.GetWorldPosFromMapPos, uiMap, CreateVector2D(x, y))
						if ok and continent and world then
							distance = 1e9
							if here and continent == here.map then
								local wx, wy = world:GetXY()
								distance = math.sqrt((wx - here.x) ^ 2 + (wy - here.y) ^ 2)
							end
						end
						if not bestDistance or distance < bestDistance then
							best, bestDistance = { uiMapID = uiMap, x = x, y = y, name = entry.name }, distance
						end
					end
				end
			end
		end
	end
	return best
end

-- Abgabeort laut ForeverQuestUI
function QuestTargets:FQUITurnIn(questID, load)
	local db, spawns, overlay = self:FQUIData(load)
	if not db then return nil end
	local quest = FQUIQuest(db, overlay, questID)
	local finished = type(quest) == "table" and quest.finishedBy
	if type(finished) ~= "table" then return nil end
	local spot = NearestSpawn(spawns.npcs, finished.npcs) or NearestSpawn(spawns.objects, finished.objects)
	if spot then spot.source = "fqui" end
	return spot
end

-- Ziel laut ForeverQuestUI: das n-te "monster"- bzw. "object"-Ziel entspricht dem n-ten Eintrag von
-- objectives.creatures bzw. objectives.objects; einen Punkt gibt es nur, wenn ForeverQuestUI Spawns
-- dafür mitbringt (meist nicht, siehe Kopf).
function QuestTargets:FQUIObjective(questID, index, load)
	local db, spawns, overlay = self:FQUIData(load)
	if not db then return nil end
	local quest = FQUIQuest(db, overlay, questID)
	local objectives = type(quest) == "table" and quest.objectives
	if type(objectives) ~= "table" then return nil end
	local list = self:Objectives(questID)
	local kind = list[index] and list[index].type
	local field, pool = nil, nil
	if kind == "monster" then
		field, pool = "creatures", spawns.npcs
	elseif kind == "object" then
		field, pool = "objects", spawns.objects
	else
		return nil
	end
	local nth = 0
	for i = 1, index do
		if list[i] and list[i].type == kind then nth = nth + 1 end
	end
	local entry = type(objectives[field]) == "table" and objectives[field][nth]
	if not entry then return nil end
	local spot = NearestSpawn(pool, { entry })
	if spot then spot.source = "fqui" end
	return spot
end

-- ===== Auflösen =========================================================================

--[[
	Ziel einer Quest. which: Index eines Ziels, "turnin" oder nil (automatisch: fertig -> Abgabe,
	sonst das erste offene Ziel). load: ForeverQuestUI_Data darf geladen werden.
	Liefert { uiMapID, x, y, label, source ("poi", "fqui", "waypoint"), note } oder nil, Grund.
]]
function QuestTargets:Resolve(questID, which, load)
	questID = Number(questID)
	if not questID then return nil, L["No quest given."] end
	local title = self:Title(questID)
	local complete = self:IsComplete(questID)
	if which == nil then
		which = complete and "turnin" or self:FirstOpen(questID) or "poi"
	end
	local objectives = self:Objectives(questID)
	local label, spot
	if which == "turnin" then
		label = L["Turn in: %s"]:format(title)
		-- Der Client kennt den Abgabeort nur, wenn die Quest fertig ist (dann zeigt der POI dorthin)
		if complete then spot = self:ClientPOI(questID) end
		spot = spot or self:FQUITurnIn(questID, load)
		if not spot and complete then spot = self:ClientWaypoint(questID) end
		if not spot then
			return nil, L["The turn-in location of %s is unknown (no quest marker yet; Forever Quest UI knows it when its data is loaded)."]:format(title)
		end
	else
		local index = type(which) == "number" and which or nil
		local objective = index and objectives[index]
		local text = objective and QuestTargets.ShortText(objective.text) or ""
		label = text ~= "" and L["%s: %s"]:format(title, text) or title
		if index then spot = self:FQUIObjective(questID, index, false) end
		spot = spot or self:ClientPOI(questID) or self:ClientWaypoint(questID)
		if not spot and index then spot = self:FQUIObjective(questID, index, load) end
		if not spot then
			return nil, L["No location is known for %s (the client shows no quest marker for it)."]:format(title)
		end
	end
	spot.label = label
	spot.questID = questID
	spot.which = which
	return spot
end

-- API: Ziel auf ein Questziel setzen. Liefert true oder false, Grund.
function Navi:SetQuestDestination(questID, which)
	local spot, reason = QuestTargets:Resolve(questID, which, true)
	if not spot then return false, reason end
	local ok = self:SetDestination(spot.uiMapID, spot.x, spot.y, spot.label,
		{ prefer = "below", source = "quest", questID = spot.questID, which = spot.which })
	if not ok then return false, L["No route can be planned to that spot."] end
	return true
end

-- Für Menüs und die Suche: setzen, Route zeigen, Fehler im Chat
function QuestTargets:Navigate(questID, which)
	if not Navi:IsEnabled() then return end
	local ok, reason = Navi:SetQuestDestination(questID, which)
	if ok then
		Navi:ShowNewRoute()
	elseif reason then
		FUI:Print(reason)
	end
end

-- ===== Rechtsklick-Menüs =================================================================

function QuestTargets:MenusEnabled()
	return Navi:IsEnabled() and Navi.db and Navi.db.profile.questMenus ~= false
end

-- Einträge "Zum Ziel navigieren" (bei mehreren offenen Zielen ein Untermenü) und "Zur Abgabe navigieren"
function QuestTargets:AddMenuEntries(root, questID)
	questID = Number(questID)
	if not (questID and questID > 0 and self:MenusEnabled()) then return end
	root:CreateDivider()
	if not self:IsComplete(questID) then
		local open = {}
		for index, objective in ipairs(self:Objectives(questID)) do
			if not objective.finished then open[#open + 1] = { index = index, text = objective.text } end
		end
		if #open > 1 then
			local sub = root:CreateButton(L["Navigate to objective"])
			for _, entry in ipairs(open) do
				local text = QuestTargets.ShortText(entry.text)
				sub:CreateButton(text ~= "" and text or L["Objective %d"]:format(entry.index), function()
					self:Navigate(questID, entry.index)
				end)
			end
		else
			root:CreateButton(L["Navigate to objective"], function()
				self:Navigate(questID, open[1] and open[1].index or nil)
			end)
		end
	end
	root:CreateButton(L["Navigate to turn-in"], function() self:Navigate(questID, "turnin") end)
end

local hoveredBlock

-- Quest der Zielverfolgung unter der Maus (Kopfzeile des zuletzt berührten Blocks)
local function TrackerQuest()
	local block = hoveredBlock
	if not block then return nil end
	local header = block.HeaderButton
	if header and header.IsMouseOver and not header:IsMouseOver() then return nil end
	return Number(block.id)
end

function QuestTargets:EnableMenus()
	if self.menusHooked then return end
	if not (Menu and Menu.ModifyMenu) then return end
	self.menusHooked = true
	Menu.ModifyMenu("MENU_QUEST_MAP_LOG_TITLE", function(owner, root)
		-- owner ist der Titelknopf der Quest (im Gamepad-Modus die Weltkarte: dann ohne questID, kein Eintrag)
		local questID = type(owner) == "table" and rawget(owner, "questID")
		self:AddMenuEntries(root, questID)
	end)
	Menu.ModifyMenu("MENU_QUEST_OBJECTIVE_TRACKER", function(_, root)
		self:AddMenuEntries(root, TrackerQuest())
	end)
	if EventRegistry and EventRegistry.RegisterCallback then
		EventRegistry:RegisterCallback("OnQuestBlockHeader.OnEnter", function(_, block)
			hoveredBlock = block
		end, self)
	end
end
