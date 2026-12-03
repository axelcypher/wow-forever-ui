local _, ns = ...
local FUI = _G.ForeverUI
local L = FUI.L

--[[
	Modul "Navi": schnellste Route zu einem Ziel, auch über Kontinente, mit Fußwegen, bekannten
	Flugpunkten, Schiffen, Zeppelinen, Aufzügen, der Tram, Portalen, Ruhestein und Klassenteleports.

	Stufe 1 (dieser Stand):
	- Planer und Daten aus Shortest Path Forever (SPF, GPL-3.0-or-later, siehe NOTICE.md):
	  Router/ (Planer, Fahrplan-Arithmetik, Mindestersparnis) und das nachladbare Datenaddon
	  ForeverUI_Navi_Data (Docks, Routen, Aufzüge/Tram, Flugpunkte, Portale, Teleports, vorab
	  berechnete Fußwege zwischen festen Orten). Die Daten werden erst beim ersten Plan bzw. am
	  Flugmeister geladen.
	- Geschwindigkeitsprofil (Profile.lua): Reiten, Reittier, Klassenfähigkeiten, Kalibrierung;
	  der Planer bepreist damit jeden Fußweg.
	- Ziel per Umschalt-Klick auf die Weltkarte (HookScript auf WorldMapFrame.ScrollContainer,
	  keine Skripte ersetzt) oder über die API; Ausgabe der Schritte mit Ankunftszeit im Chat
	  (/fui navi).
	- Anzeige (Stufe 2, UI/*.lua): Pfeil, Linien auf Welt- und Minikarte, Schrittliste; sie hört nur
	  auf die Rückrufe unten. Ist SPF selbst geladen (ShortestPathForever), bleibt die eigene Anzeige,
	  außer man wählt "Anzeige von SPF nutzen" (Navi:ShowsGuidance()).

	Weltkoordinaten wie bei SPF: UnitPosition-Rahmen (x Nord, y West), map = Instanzkarte
	(0 Östliche Königreiche, 1 Kalimdor, 2991 Zephras).

	API für andere Addons (FUI.Navi):
		Navi:SetDestination(uiMapID, x, y, label [, opts]) -> true/false  (x, y normiert 0..1)
		Navi:SetWorldDestination(map, x, y, label [, opts])
			opts (optional): z = Höhe in Yards (wählt das Stockwerk), prefer = "below" (ohne z: liegt an
			der Stelle eine begehbare Fläche unter dem Gelände, z. B. eine Höhle, endet der Weg dort; siehe
			Router/WalkSearch.lua), source/questID/which (nur zur Info, landen im Ziel)
		Navi:SetQuestDestination(questID [, objectiveIndex | "turnin"]) -> true oder false, Grund
			(QuestTargets.lua; ohne zweiten Wert: fertig -> Abgabe, sonst das erste offene Ziel)
		Navi:ClearDestination()
		Navi:GetDestination() -> { map, x, y, label } oder nil
		Navi:GetRoute() -> route oder nil, Grund ("planning", solange die erste Schätzung läuft);
			plant nie synchron, die Route kommt mit "RouteChanged" (Route.lua)
		Navi:Replan() -> plant asynchron neu (Ergebnis mit "RouteChanged"); nil, Grund, wenn das nicht geht
		Navi:GetNextWaypoint() -> nächster Wegpunkt für den Pfeil (Aufbau in Route.lua) oder nil
		Navi:GetLegIndex() -> Index des Abschnitts, der dran ist
		Navi:ToMap(point, uiMapID) -> x, y, uiMapID (Weltpunkt auf einer Karte, normiert 0..1)
		Navi:Estimate(uiMapID, x, y) -> Sekunden bis zur Ankunft oder nil (synchron, Fußwege geschätzt)
		Navi:RegisterCallback(event, fn) / Navi:UnregisterCallback(event, fn)
			Ereignisse "RouteChanged", "LegChanged", "Arrived" (siehe Abschnitt Rückrufe)

	Route (Ergebnis des Planers, Router/Planner.lua, ergänzt in Route.lua und Router/WalkSearch.lua):
		route.legs         Abschnitte in Reihenfolge (siehe unten)
		route.now          Planungszeit in ms (GetTime() * 1000); route.arrive Ankunft in ms, gleiche Uhr
		route.destination  das Ziel { map, x, y, label }
		route.index        Abschnitt, der gerade dran ist (Fortschritt, Route.lua)
		route.provisional  true: erste Schätzung, Fußwege vom Standort/zum Ziel noch Luftlinie x 1,3 und
		                   als gerade Linie; die fertige Route folgt mit einem weiteren "RouteChanged"
		route.walksMeasured true: Wege vom Standort und zum Ziel sind auf den Gehkarten gemessen
		route.rerouted     Zähler: der aktuelle Fußweg wurde nach einer Abweichung neu gesucht
	Abschnitt (leg):
		leg.mode           "walk", "flight", "boat", "zeppelin", "tram", "lift", "portal", "teleport"
		leg.from, leg.to   Knoten { kind, id, map, x, y [, z], label } (kind "start", "goal", "taxi",
		                   "dock", "portal", "teleport"); nicht verändern, der Planer teilt sie
		leg.depart, leg.arrive  ms (gleiche Uhr wie route.now); leg.wait Wartezeit in ms vor der Abfahrt
		leg.estimated      Zeit geschätzt (Fahrplan unbekannt oder Fußweg nicht gemessen)
		leg.yards          gelaufene Yards (Fußwege; Wasser zählt mit dem Schwimmfaktor der Gehkarte)
		leg.index, leg.text  Position in route.legs und Text der Schrittliste (Navi:LegText)
		leg.points         geordnete Punkte { map, x, y [, z] } in Weltkoordinaten (wie oben), immer
		                   vorhanden: Fußweg = Weg auf der Gehkarte (leg.measured = true) bzw. gerade
		                   Linie from -> to; Flug = Wegpunkte der Flugstrecke; Schiff/Zeppelin = Fahrt
		                   (ein Punkt mit jump = Karte wechselt danach); Portal/Teleport = from, to (jump).
		                   Kartenkoordinaten bei Bedarf mit Navi:ToMap(point, uiMapID).
		leg.measured       Fußweg mit echter Geometrie; leg.wetYards davon im Wasser (gezeichnet)
]]

local Navi = FUI:NewSuiteModule("Navi", "AceEvent-3.0")
Navi.title = L["Navi"]
Navi.description = L["Finds the fastest route to a destination, including boats, zeppelins, flight paths, portals and your own riding or travel abilities."]
ns.Navi = Navi
FUI.Navi = Navi

local DATA_ADDON = "ForeverUI_Navi_Data"
local SPF_ADDON = "ShortestPathForever"
local SPELL_HEARTHSTONE, SPELL_ASTRAL_RECALL = 8690, 556

local defaults = {
	profile = {
		countCheetah = true,  -- Aspekt des Geparden für Jäger ohne Reiten mitrechnen
		useHearthstone = true, -- Ruhestein (und Astraler Rückruf) planen
		useTeleports = true,  -- Klassenteleports planen
		avoidFlights = false, -- keine (kostenpflichtigen) Flüge planen
		searchBar = true,     -- Suchleiste auf der Weltkarte (UI/Search.lua)
		questMenus = true,    -- Einträge im Rechtsklick-Menü von Questlog und Zielverfolgung (QuestTargets.lua)
	},
	char = {
		override = "auto",    -- "Planen als" (Profile.MODES)
		calibration = {},     -- gemessene Geschwindigkeiten (Profile:Sample)
		taxi = {},            -- [nodeID] = true, bekannte Flugpunkte
		taxiNames = {},       -- [nodeID] = Name laut Flugkarte
		bind = nil,           -- { name, map, x, y } Bindepunkt
		seenMounted = false,
	},
}
-- Die Anzeige (UI/Display.lua) ergänzt hier vor OnInitialize ihre Standardwerte (profile.display, global)
Navi.defaults = defaults

local function Accessible(value)
	if issecretvalue and issecretvalue(value) then return false end
	if canaccessvalue and not canaccessvalue(value) then return false end
	return true
end

-- ===== Daten =========================================================================

-- Vom Datenaddon aufgerufen (ForeverUI_Navi_Data/Register.lua)
function Navi:RegisterData(data)
	self.data = data
end

function Navi:EnsureData()
	if self.data then return self.data end
	if not C_AddOns.IsAddOnLoaded(DATA_ADDON) then
		local loaded, reason = C_AddOns.LoadAddOn(DATA_ADDON)
		if not loaded then
			local text = reason and _G["ADDON_" .. reason] or tostring(reason)
			return nil, L["The route data (%s) could not be loaded: %s"]:format(DATA_ADDON, text)
		end
	end
	if not self.data then
		return nil, L["The route data (%s) could not be loaded: %s"]:format(DATA_ADDON, "?")
	end
	return self.data
end

-- ===== Positionen ====================================================================

-- Weltposition des Spielers { map, x, y } oder nil (z. B. in Instanzen)
function Navi:PlayerPoint()
	local ok, x, y, _, map = pcall(UnitPosition, "player")
	if ok and Accessible(x) and Accessible(y) and Accessible(map) and x and y and map then
		return { map = map, x = x, y = y }
	end
	local uiMap = C_Map.GetBestMapForUnit("player")
	local position = uiMap and C_Map.GetPlayerMapPosition(uiMap, "player")
	if not (position and Accessible(position)) then return nil end
	local mapX, mapY = position:GetXY()
	if not (Accessible(mapX) and Accessible(mapY) and mapX and mapY) then return nil end
	local continent, world = C_Map.GetWorldPosFromMapPos(uiMap, CreateVector2D(mapX, mapY))
	if not (continent and world) then return nil end
	local wx, wy = world:GetXY()
	return { map = continent, x = wx, y = wy }
end

-- Name der Zone, in der ein Weltpunkt liegt (Kontinentkarte -> Zone darunter)
function Navi:ZoneName(map, x, y)
	local ok, uiMap, position = pcall(C_Map.GetMapPosFromWorldPos, map, CreateVector2D(x, y))
	if not (ok and uiMap) then return UNKNOWN end
	local info = C_Map.GetMapInfo(uiMap)
	if info and info.mapType ~= Enum.UIMapType.Zone and position then
		local zone = C_Map.GetMapInfoAtPosition(uiMap, position:GetXY())
		if zone then info = zone end
	end
	return info and info.name or UNKNOWN
end

-- ===== Rückrufe ======================================================================

--[[
	Navi:RegisterCallback(event, fn) / Navi:UnregisterCallback(event, fn); fn(event, ...)
	- "RouteChanged" (plan oder nil): neue Route berechnet bzw. Ziel gelöscht. Pro Planung zweimal:
	  erst die Schätzung (plan.provisional), dann die fertige Route mit echten Fußwegen; außerdem mit
	  derselben Route, wenn ein Fußweg nach einer Abweichung neu gesucht wurde (plan.rerouted)
	- "LegChanged" (index, leg, plan): der nächste Abschnitt ist dran
	- "Arrived" (destination): Ziel erreicht (danach wird es gelöscht -> RouteChanged nil)
	Empfänger von RouteChanged sollen den übergebenen Plan benutzen (GetRoute liefert denselben).
]]
local callbacks = {}

function Navi:RegisterCallback(event, fn)
	if type(event) ~= "string" or type(fn) ~= "function" then return nil end
	local list = callbacks[event] or {}
	callbacks[event] = list
	for _, known in ipairs(list) do
		if known == fn then return fn end
	end
	list[#list + 1] = fn
	return fn
end

function Navi:UnregisterCallback(event, fn)
	local list = callbacks[event]
	if not list then return end
	for i = #list, 1, -1 do
		if list[i] == fn then table.remove(list, i) end
	end
end

function Navi:FireCallback(event, ...)
	local list = callbacks[event]
	if not list then return end
	for _, fn in ipairs({ unpack(list) }) do
		local ok, err = pcall(fn, event, ...)
		if not ok then geterrorhandler()(err) end
	end
end

-- Neue Route merken und melden
function Navi:SetRoute(plan)
	self.lastPlan = plan
	self.replanPending = false
	self:FireCallback("RouteChanged", plan)
end

-- Route neu berechnen (asynchron, Route.lua): die Schätzung und danach die fertige Route kommen mit
-- "RouteChanged". Liefert die bisherige Route (oder nil) bzw. nil, Grund, wenn nicht geplant werden kann.
function Navi:Replan()
	return self:RequestRoute()
end

-- Neu planen im nächsten Frame (mehrere Anlässe kurz hintereinander zählen einmal)
function Navi:RequestReplan()
	if self.replanPending then return end
	self.replanPending = true
	C_Timer.After(0, function()
		if not self.replanPending then return end
		self.replanPending = false
		if self.destination and self:IsEnabled() then self:Replan() end
	end)
end

-- ===== Ziel ==========================================================================

-- Kartenklick-Taste, die gerade gilt, als Text ("Umschalt-Klick", "Alt-Klick" ...; UI/Display.lua)
function Navi:ClickLabel()
	if self.MapClickKeyLabel then return self:MapClickKeyLabel() end
	return L["Shift-click"]
end

function Navi:NoDestinationText()
	return L["No destination set. %s on a spot on the world map."]:format(self:ClickLabel())
end

-- opts: siehe API oben (z, prefer, source, questID, which)
function Navi:SetWorldDestination(map, x, y, label, opts)
	if not (map and x and y) then return false end
	opts = type(opts) == "table" and opts or nil
	self.destination = {
		map = map, x = x, y = y, label = label or self:ZoneName(map, x, y),
		z = opts and type(opts.z) == "number" and opts.z or nil,
		prefer = opts and opts.prefer or nil,
		source = opts and opts.source or nil,
		questID = opts and opts.questID or nil,
		which = opts and opts.which or nil,
	}
	self.lastPlan = nil
	self:RequestReplan()
	return true
end

function Navi:SetDestination(uiMapID, x, y, label, opts)
	if not (uiMapID and x and y) then return false end
	local ok, continent, world = pcall(C_Map.GetWorldPosFromMapPos, uiMapID, CreateVector2D(x, y))
	if not (ok and continent and world) then return false end
	local wx, wy = world:GetXY()
	if not label then
		local info = C_Map.GetMapInfo(uiMapID)
		label = ("%s (%.1f, %.1f)"):format(info and info.name or UNKNOWN, x * 100, y * 100)
	end
	return self:SetWorldDestination(continent, wx, wy, label, opts)
end

-- Nach einem Ziel aus Kartenklick, Suche oder Questmenü: mit Schrittliste zeigt die Anzeige die
-- Route, sonst der Chat
function Navi:ShowNewRoute()
	if self.ShowsStepList and self:ShowsStepList() then
		local plan, reason = self:Replan()
		if not plan and reason then FUI:Print(reason) end
	else
		self:PrintRoute()
	end
end

function Navi:ClearDestination()
	self.destination, self.lastReason = nil, nil
	self:CancelRoute()
	self:StopTracking()
	self:SetRoute(nil)
end

function Navi:GetDestination()
	return self.destination
end

-- ===== Planen ========================================================================

function Navi:CurrentProfile()
	return ns.Profile:Current(self.db.profile, self.db.char)
end

-- Plan vom Standort zu "to" (Standard: das gesetzte Ziel). Liefert plan, options, built oder nil, Grund.
function Navi:Plan(to)
	to = to or self.destination
	if not to then return nil, self:NoDestinationText() end
	local data, reason = self:EnsureData()
	if not data then return nil, reason end
	local from = self:PlayerPoint()
	if not from then return nil, L["Your position is unknown here (for example inside a dungeon)."] end
	local built = self:CurrentProfile()
	local options = ns.Context.Options(data, from, to, built, self.db.profile, self.db.char)
	local ok, plan = pcall(ns.Planner.Plan, options)
	if not ok then
		geterrorhandler()(plan)
		return nil, L["The route could not be planned."]
	end
	if not plan then return nil, L["No route found to %s."]:format(to.label or UNKNOWN) end
	return plan, options, built
end

-- Aktuelle Route ohne synchrones Planen (Route.lua, Aufbau oben im Kopf)
function Navi:GetRoute()
	return self:CurrentRoute()
end

function Navi:Estimate(uiMapID, x, y)
	local continent, world = C_Map.GetWorldPosFromMapPos(uiMapID, CreateVector2D(x, y))
	if not (continent and world) then return nil end
	local wx, wy = world:GetXY()
	local plan, options = self:Plan({ map = continent, x = wx, y = wy })
	return plan and (plan.arrive - options.now) / 1000 or nil
end

-- ===== Ausgabe =======================================================================

local function FormatDuration(ms)
	local seconds = math.max(0, math.floor(ms / 1000 + 0.5))
	if seconds >= 3600 then
		return ("%d:%02d:%02d"):format(math.floor(seconds / 3600), math.floor(seconds % 3600 / 60), seconds % 60)
	end
	return ("%d:%02d"):format(math.floor(seconds / 60), seconds % 60)
end
Navi.FormatDuration = FormatDuration

local function SpellName(spellID)
	local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spellID)
	return name or tostring(spellID)
end

-- Bezeichnung einer Fortbewegung des Profils ("foot", "mount100", "ghostwolf", ...)
local KIND_SPELLS = { ghostwolf = 2645, cheetah = 5118, travel = 783, aquatic = 1066 }
function Navi:KindLabel(kind)
	if kind == "foot" then return L["on foot"] end
	if kind == "swim" then return L["swimming"] end
	if kind == "mount60" then return L["riding 60%"] end
	if kind == "mount100" then return L["riding 100%"] end
	if kind == "auto" then return L["Automatic"] end
	if KIND_SPELLS[kind] then return SpellName(KIND_SPELLS[kind]) end
	return tostring(kind)
end

function Navi:NodeLabel(node)
	local data = self.data
	if node.kind == "start" then return L["your position"] end
	if node.kind == "goal" then return node.label or (self.destination and self.destination.label) or UNKNOWN end
	if node.kind == "taxi" then
		local name = self.db.char.taxiNames[node.id]
		local info = data and data.TaxiNodes[node.id]
		return name or (info and info.name) or UNKNOWN
	end
	if node.kind == "dock" then
		local dock = data and data.Docks[node.id]
		if dock and dock.site then
			return dock.name and ("%s, %s"):format(dock.site, dock.name) or dock.site
		end
		return self:ZoneName(node.map, node.x, node.y)
	end
	if node.kind == "teleport" then
		return node.label or self:ZoneName(node.map, node.x, node.y)
	end
	return node.label or self:ZoneName(node.map, node.x, node.y)
end

local TRANSPORT_TEXT = {
	boat = "Boat to %s",
	zeppelin = "Zeppelin to %s",
	tram = "Tram to %s",
	lift = "Lift to %s",
}

function Navi:LegText(leg)
	local to = self:NodeLabel(leg.to)
	local mode = leg.mode
	if mode == "walk" then
		return L["Go to %s"]:format(to)
	elseif mode == "flight" then
		return L["Fly to %s"]:format(to)
	elseif TRANSPORT_TEXT[mode] then
		return L[TRANSPORT_TEXT[mode]]:format(to)
	elseif mode == "portal" then
		return L["Portal to %s"]:format(to)
	elseif mode == "teleport" and leg.teleport then
		if leg.teleport.bind then
			return L["%s to %s"]:format(SpellName(leg.teleport.spell), to)
		end
		return L["Cast %s"]:format(SpellName(leg.teleport.spell))
	end
	return ("%s: %s"):format(tostring(mode), to)
end

function Navi:ProfileLine(built)
	local line = L["Profile: %s outdoors (%.1f yd/s), %s indoors (%.1f), %s in water (%.1f); mounting %.1f s"]:format(
		self:KindLabel(built.outdoorKind), built.outdoor, self:KindLabel(built.indoorKind), built.indoor,
		self:KindLabel(built.swimKind), built.swim, built.mountUp / 1000)
	if built.mode ~= "auto" then
		line = line .. " " .. L["(planned as: %s)"]:format(self:KindLabel(built.mode))
	end
	return line
end

-- Schritte der aktuellen Route im Chat. Wird noch geplant (oder ist es nur die Schätzung), folgt die
-- Ausgabe, sobald die fertige Route da ist (Route.lua, printWhenReady).
function Navi:PrintRoute()
	local plan, reason = self:CurrentRoute()
	if not plan or plan.provisional or self:IsPlanning() then
		if reason and reason ~= "planning" then
			FUI:Print(reason)
			return
		end
		self.printWhenReady = true
		FUI:Print(L["Planning the route to %s..."]:format(self.destination and self.destination.label or UNKNOWN))
		return
	end
	local built = self:CurrentProfile()
	FUI:Print(L["Route to %s: arrival in %s"]:format(self.destination.label or UNKNOWN,
		FormatDuration(plan.arrive - plan.now)))
	for index, leg in ipairs(plan.legs) do
		local text = ("  %d. %s - %s"):format(index, self:LegText(leg), FormatDuration(leg.arrive - leg.depart))
		if leg.wait and leg.wait > 0 then
			text = text .. " " .. L["(wait %s%s)"]:format(leg.estimated and "~" or "", FormatDuration(leg.wait))
		elseif leg.estimated then
			text = text .. " " .. L["(estimated)"]
		end
		print(text)
	end
	print("  |cff999999" .. self:ProfileLine(built) .. "|r")
end

function Navi:PrintStatus()
	local built, abilities = self:CurrentProfile()
	FUI:Print(self:ProfileLine(built))
	local known = 0
	for _ in pairs(self.db.char.taxi) do known = known + 1 end
	local bind = ns.Transit:Bind(self.db.char)
	print("  " .. L["Riding: %s, mount: %s; known flight points: %d; bind point: %s"]:format(
		abilities.riding > 0 and (abilities.riding .. "%") or NONE, abilities.mount and YES or NO, known,
		bind and bind.name or L["unknown (bind at an innkeeper or use your Hearthstone once)"]))
	if self.destination then
		print("  " .. L["Destination: %s"]:format(self.destination.label or UNKNOWN))
		-- Stockwerk eines Ziels in einer Höhle o. Ä. (Router/WalkSearch.lua, FloorFor)
		if self.destination.prefer == "below" and self.destination.z then
			print("  " .. L["Destination floor: %.1f yards (below ground, chosen on the walking map)"]:format(
				self.destination.z))
		end
	end
	if not self:ShowsGuidance() then
		print("  " .. L["Shortest Path Forever is loaded: Forever UI will not draw its own arrow or route lines."])
	end
	-- Gehkarten (NavData.lua) und die letzte Wegesuche (Route.lua)
	local memory = ns.Nav.MemoryKB()
	if ns.NavData then
		print("  " .. L["Walking maps: loaded (%.1f MB)"]:format((memory or 0) / 1024))
	else
		print("  " .. L["Walking maps: not loaded (they load with the first route)"])
	end
	local timing = self:GetRouteTiming()
	if timing and timing.final then
		print("  " .. L["Last route: estimate after %d ms, walking paths after %d ms (%d frames, %d ms of work)"]:format(
			math.floor(timing.estimate or 0), math.floor(timing.final), timing.frames or 0, math.floor(timing.cpu or 0)))
	end
end

function Navi:HandleSlash(input)
	if not self:IsEnabled() then
		FUI:Print(L["The module %s is turned off."]:format(self.title))
		return
	end
	local command = input and input:match("^(%S+)")
	command = command and command:lower()
	if command == nil or command == "route" then
		if self.destination then
			self:PrintRoute()
		else
			self:PrintStatus()
			print("  " .. self:NoDestinationText())
		end
	elseif command == "clear" then
		self:ClearDestination()
		FUI:Print(L["Destination cleared."])
	elseif command == "status" or command == "profile" then
		self:PrintStatus()
	else
		FUI:Print(L["Commands:"])
		print("  " .. L["%s - route to the destination with arrival time"]:format("/fui navi"))
		print("  " .. L["%s - speed profile, flight points and bind point"]:format("/fui navi status"))
		print("  " .. L["%s - clear the destination"]:format("/fui navi clear"))
		print("  " .. L["%s on the world map sets the destination."]:format(self:ClickLabel()))
	end
end

-- ===== Shortest Path Forever =========================================================

-- Ist SPF geladen, zeigt das Navi weiter Pfeil und Linien, außer man wählt "Anzeige von SPF nutzen"
-- (display.useSPF); dann bleibt es bei einem Pfeil.
function Navi:IsSPFActive()
	return C_AddOns.IsAddOnLoaded(SPF_ADDON) or type(_G.ShortestPathForever) == "table"
end

function Navi:ShowsGuidance()
	local display = self.db and self.db.profile.display
	return not (self:IsSPFActive() and display and display.useSPF)
end

-- ===== Weltkarte =====================================================================

-- Umschalt-Linksklick setzt das Ziel. Nur HookScript, nichts am Blizzard-Frame wird ersetzt.
-- Ziehen (Verschieben der Karte) zählt nicht als Klick.
function Navi:HookWorldMap()
	if self.mapHooked then return end
	local container = WorldMapFrame and WorldMapFrame.ScrollContainer
	if not container then return end
	self.mapHooked = true
	local downX, downY
	container:HookScript("OnMouseDown", function(_, button)
		if button == "LeftButton" then
			downX, downY = GetCursorPosition()
		end
	end)
	container:HookScript("OnMouseUp", function(frame, button)
		if button ~= "LeftButton" or not self:IsEnabled() then return end
		-- Taste aus den Optionen (UI/Display.lua: Umschalt, Alt, Alt+Umschalt; mit SPF automatisch die andere)
		local down
		if self.MapClickModifierDown then down = self:MapClickModifierDown() else down = IsShiftKeyDown() end
		if not down then return end
		local cursorX, cursorY = GetCursorPosition()
		if downX and (math.abs(cursorX - downX) > 6 or math.abs(cursorY - downY) > 6) then return end
		local x, y = frame:GetNormalizedCursorPosition()
		local uiMap = WorldMapFrame:GetMapID()
		if not (uiMap and x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1) then return end
		if self:SetDestination(uiMap, x, y) then
			self:ShowNewRoute()
		else
			FUI:Print(L["No route can be planned to that spot."])
		end
	end)
end

-- ===== Ereignisse ====================================================================

function Navi:ScheduleSample()
	if self.samplePending then return end
	self.samplePending = true
	C_Timer.After(0.5, function()
		self.samplePending = false
		if self:IsEnabled() then
			ns.Profile:Sample(self.db.char)
		end
	end)
end

function Navi:TAXIMAP_OPENED()
	local data = self:EnsureData()
	if data then
		ns.Transit:ScanFlightMaster(data, self.db.char)
	end
end

function Navi:HEARTHSTONE_BOUND()
	ns.Transit:RecordBind(self.db.char, self:PlayerPoint())
end

function Navi:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, spellID)
	if unit ~= "player" or not Accessible(spellID) then return end
	if spellID == SPELL_HEARTHSTONE or spellID == SPELL_ASTRAL_RECALL then
		ns.Transit:ExpectLanding(self.db.char, function() return self:PlayerPoint() end)
	end
end

function Navi:PLAYER_ENTERING_WORLD()
	ns.Transit:FinishLanding()
	self:ScheduleSample()
end

-- /fui navi anmelden; erneut nach dem Login (SPF geladen?) und wenn sich die Kartenklick-Taste ändert,
-- damit die Hilfe die gültige Taste nennt
function Navi:RegisterSlash()
	FUI:RegisterSlashCommand("navi", function(input) self:HandleSlash(input) end,
		L["%s - Navi: route to the destination (%s on the world map)"]:format("/fui navi", self:ClickLabel()))
end

function Navi:OnInitialize()
	self.db = FUI.db:RegisterNamespace("Navi", defaults)
	self:RegisterSlash()
	if self.OnDisplayInitialize then self:OnDisplayInitialize() end
end

function Navi:OnEnable()
	self:RegisterSlash()
	self:RegisterEvent("TAXIMAP_OPENED")
	self:RegisterEvent("HEARTHSTONE_BOUND")
	self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	self:RegisterEvent("PLAYER_ENTERING_WORLD")
	-- Kalibrierung: nach jedem Wechsel der Fortbewegung kurz danach messen
	for _, event in ipairs({ "PLAYER_MOUNT_DISPLAY_CHANGED", "UPDATE_SHAPESHIFT_FORM", "PLAYER_STARTED_MOVING",
		"PLAYER_REGEN_ENABLED" }) do
		self:RegisterEvent(event, "ScheduleSample")
	end
	if WorldMapFrame then
		self:HookWorldMap()
	else
		EventUtil.ContinueOnAddOnLoaded("Blizzard_WorldMap", function() self:HookWorldMap() end)
	end
	-- Rechtsklick-Menüs von Questlog und Zielverfolgung (einmalig; die Einträge prüfen Schalter und IsEnabled)
	if ns.QuestTargets then ns.QuestTargets:EnableMenus() end
	if self.OnDisplayEnable then self:OnDisplayEnable() end
end

function Navi:OnDisable()
	-- Ereignisse meldet AceEvent selbst ab; die Kartenhaken prüfen IsEnabled()
	ns.Transit.landing = nil
	self:CancelRoute()
	self:StopTracking()
	if self.OnDisplayDisable then self:OnDisplayDisable() end
end
