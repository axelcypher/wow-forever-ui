local _, ns = ...
local Navi = ns.Navi
local FUI = _G.ForeverUI
local L = FUI.L

--[[
	Anzeige des Navis: gemeinsamer Stand für Pfeil (Arrow.lua), Weltkartenlinien (MapLines.lua),
	Minikartenlinie (Minimap.lua) und Schrittliste (Steps.lua).

	Quelle ist allein die Routen-API (Navi.lua):
	- Rückruf "RouteChanged" (plan oder nil): neue Route bzw. keine mehr.
	- Rückrufe "LegChanged" / "Arrived": Fortschritt, falls ihn das Modul selbst verfolgt.
	- Navi:GetNextWaypoint() (falls vorhanden) für die Richtung des Pfeils.
	- plan.legs[i]: mode, from/to ({ map, x, y [, z] } Weltpunkte), depart/arrive (ms, GetTime()*1000),
	  wait, estimated, yards, teleport, hops (Flug), route/boarding/alighting (Fahrt), points bzw.
	  walkPoints (Fußweg, Weltpunkte).

	Fortschritt (welcher Abschnitt dran ist): Navi verfolgt ihn selbst (Route.lua, Navi:GetLegIndex(),
	"LegChanged", "Arrived", Neuplanung bei Abweichung). Fehlt der Index (z. B. eine Route aus
	PrintRoute), rechnet die Anzeige ersatzweise selbst und meldet "LegChanged"/"Arrived" über
	Navi:FireCallback. Die Ankunftsmeldung im Chat gibt die Anzeige beim Rückruf "Arrived" aus.

	Punkte eines Abschnitts (Display:LegPoints): ns.Planner.LegPoints (Flugstrecken, Schiffswege,
	Fußwege), sonst leg.points/leg.walkPoints, sonst die Gerade von from nach to. Ein Punkt mit
	jump = true wird nicht mit dem nächsten verbunden (Kontinentwechsel einer Fahrt, Teleport).
	leg.points darf auch { uiMapID, x, y } (normiert) oder flache map/x/y-Listen enthalten.

	Nichts davon schreibt in Blizzard-Frames; alle Frames sind eigene, ungeschützte Frames.
]]

local Display = {}
ns.Display = Display
LibStub("AceEvent-3.0"):Embed(Display)

local TICK = 0.25            -- Sekunden zwischen zwei Fortschrittsprüfungen
local REPLAN_GAP = 10        -- Sekunden: höchstens so oft automatisch neu planen
local LATE = 45000           -- ms hinter dem Plan auf einem Fußweg: neu planen
local MISSED = 20000         -- ms nach der Abfahrt noch am Anleger: Fahrt verpasst, neu planen
local REACH_TRANSIT = 50     -- Yards: Anleger, Flugmeister, Portal erreicht
local REACH_WAYPOINT = 8     -- Yards: Wegpunkt eines Fußwegs passiert
local OFF_PATH = 250         -- Yards neben einem gemessenen Fußweg: neu planen
local OFF_LINE = 400         -- Yards neben einer bloßen Geraden (geschätzter Fußweg): neu planen

Display.parts = {}
Display.revision = 0       -- steigt bei jeder neuen Route und jedem Abschnittswechsel (Linien neu zeichnen)
Display.legIndex = 1
Display.paths = {}

-- Farben je Art des Abschnitts (Linien, Farbbalken der Schrittliste)
Display.COLORS = {
	walk = { 1, 0.82, 0.1 },
	flight = { 0.35, 0.75, 1 },
	transport = { 0.3, 0.9, 0.55 },
	portal = { 0.78, 0.48, 1 },
	hearth = { 1, 0.55, 0.15 },
}

local TRANSPORT_MODES = { boat = true, zeppelin = true, tram = true, lift = true }
local KIND_SPELLS = { ghostwolf = 2645, cheetah = 5118, travel = 783, aquatic = 1066 }
local ICONS = {
	foot = "Interface\\Icons\\Ability_Tracking",
	mount = "Interface\\Icons\\Ability_Mount_RidingHorse",
	flight = "Interface\\Minimap\\Tracking\\FlightMaster",
	boat = "Interface\\Icons\\INV_Misc_Spyglass_02",
	zeppelin = "Interface\\Icons\\INV_Misc_Spyglass_02",
	tram = "Interface\\Icons\\INV_Gizmo_01",
	lift = "Interface\\Icons\\INV_Gizmo_01",
	portal = "Interface\\Icons\\Spell_Arcane_Blink",
	teleport = "Interface\\Icons\\INV_Misc_Rune_01",
}

-- Standardwerte der Anzeige; Navi.lua übernimmt sie in OnInitialize (Navi.defaults)
local DISPLAY_DEFAULTS = {
	arrow = true,           -- Pfeil auf dem Bildschirm
	mapLines = true,        -- Linien auf der Weltkarte
	minimapLine = true,     -- Linie auf der Minikarte
	steps = true,           -- Schrittliste
	autoShowSteps = true,   -- Schrittliste bei jeder neuen Route öffnen
	clickModifier = "auto", -- Taste für den Kartenklick ("auto", "shift", "alt", "altshift")
	arrival = 15,           -- Yards: Ziel erreicht
	useSPF = false,         -- ist SPF geladen: dessen Anzeige nutzen, eigene Pfeil/Linien aus
	arrowScale = 1,
	arrowPosition = {},
	stepsScale = 1,
	stepsPosition = {},
}
if Navi.defaults then
	Navi.defaults.profile.display = DISPLAY_DEFAULTS
	Navi.defaults.global = Navi.defaults.global or {}
	Navi.defaults.global.spfHintShown = false
end

local function Accessible(value)
	if issecretvalue and issecretvalue(value) then return false end
	if canaccessvalue and not canaccessvalue(value) then return false end
	return true
end
Display.Accessible = Accessible

local function Now()
	return GetTime() * 1000
end
Display.Now = Now

-- Ohne Datenbank (vor OnInitialize, z. B. ein Menü, das schon beim Laden gebaut wird): nur lesen,
-- mit den Standardwerten; Schreibversuche verfallen und ändern die Standardwerte nicht.
local fallback = setmetatable({}, { __index = DISPLAY_DEFAULTS, __newindex = function() end })

function Display:Settings()
	local profile = Navi.db and Navi.db.profile
	if not profile then return fallback end
	if not profile.display then
		profile.display = CopyTable(DISPLAY_DEFAULTS)
	end
	return profile.display
end

-- Einzelne Einstellung, auch ohne Datenbank (dann der Standardwert)
function Display:GetSetting(key)
	local value = self:Settings()[key]
	if value == nil then value = DISPLAY_DEFAULTS[key] end
	return value
end

local function NotifyOptions()
	if FUI.UI and FUI.UI.RefreshConfig then
		FUI.UI:RefreshConfig("ForeverUI")
	end
end
Display.NotifyOptions = NotifyOptions

-- ===== Geometrie =====================================================================

local huge, sqrt = math.huge, math.sqrt

local function Distance(a, b)
	if not (a and b) or a.map ~= b.map then return huge end
	return sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
end
Display.Distance = Distance

local function SegmentDistance(p, a, b)
	if not (p and a and b) or a.map ~= p.map or b.map ~= p.map then return huge end
	local dx, dy = b.x - a.x, b.y - a.y
	local length2 = dx * dx + dy * dy
	local t = length2 > 0 and ((p.x - a.x) * dx + (p.y - a.y) * dy) / length2 or 0
	t = t < 0 and 0 or (t > 1 and 1 or t)
	return sqrt((a.x + t * dx - p.x) ^ 2 + (a.y + t * dy - p.y) ^ 2)
end

-- Strecke (x1,y1)-(x2,y2) auf das Rechteck beschneiden (Liang-Barsky). nil, wenn nichts übrig bleibt.
function Display.ClipRect(x1, y1, x2, y2, minX, minY, maxX, maxY)
	local dx, dy = x2 - x1, y2 - y1
	local t0, t1 = 0, 1
	local checks = { { -dx, x1 - minX }, { dx, maxX - x1 }, { -dy, y1 - minY }, { dy, maxY - y1 } }
	for _, check in ipairs(checks) do
		local p, q = check[1], check[2]
		if p == 0 then
			if q < 0 then return nil end
		else
			local r = q / p
			if p < 0 then
				if r > t1 then return nil end
				if r > t0 then t0 = r end
			else
				if r < t0 then return nil end
				if r < t1 then t1 = r end
			end
		end
	end
	return x1 + t0 * dx, y1 + t0 * dy, x1 + t1 * dx, y1 + t1 * dy
end

-- Weltpunkt eines Eintrags aus leg.points (verschiedene Formen, siehe Kopfkommentar)
local function ConvertPoint(point)
	if type(point) ~= "table" then return nil end
	local uiMap = point.uiMapID or point.mapID
	if uiMap and point.x and point.y then
		local ok, continent, world = pcall(C_Map.GetWorldPosFromMapPos, uiMap, CreateVector2D(point.x, point.y))
		if ok and continent and world then
			local x, y = world:GetXY()
			return { map = continent, x = x, y = y }
		end
		return nil
	end
	if point.map and point.x and point.y then
		return { map = point.map, x = point.x, y = point.y, z = point.z, jump = point.jump and true or nil }
	end
	if point[1] and point[2] and point[3] then
		return { map = point[1], x = point[2], y = point[3] }
	end
	return nil
end

local function Normalize(raw)
	local list = {}
	if type(raw) ~= "table" then return list end
	if type(raw[1]) == "number" then
		for i = 1, #raw - 2, 3 do
			list[#list + 1] = { map = raw[i], x = raw[i + 1], y = raw[i + 2] }
		end
	else
		for _, point in ipairs(raw) do
			local converted = ConvertPoint(point)
			if converted then list[#list + 1] = converted end
		end
	end
	return list
end

-- Weltpunkte eines Abschnitts (zwischengespeichert bis zur nächsten Route)
function Display:LegPoints(index)
	local cached = self.paths[index]
	if cached then return cached end
	local plan = self.plan
	local leg = plan and plan.legs[index]
	if not leg then return {} end
	local list
	if leg.points or leg.walkPoints then
		list = Normalize(leg.points or leg.walkPoints)
	elseif leg.mode == "teleport" or leg.mode == "portal" then
		list = {}
	elseif ns.Planner and ns.Planner.LegPoints and Navi.data then
		local ok, points = pcall(ns.Planner.LegPoints, leg, Navi.data.Routes or {})
		list = ok and Normalize(points) or {}
	else
		list = {}
	end
	-- Anfang und Ende sicherstellen (tolerant, falls die Punkte sie nicht enthalten)
	local from, to = ConvertPoint(leg.from), ConvertPoint(leg.to)
	if from and (not list[1] or Distance(list[1], from) > 1) then
		table.insert(list, 1, from)
	end
	if to and (not list[#list] or Distance(list[#list], to) > 1) then
		list[#list + 1] = to
	end
	if leg.mode == "teleport" or leg.mode == "portal" then
		-- Sprung: nichts zu zeichnen, nur die Enden
		if list[1] then list[1].jump = true end
	end
	list.measured = leg.measured or (leg.points ~= nil or leg.walkPoints ~= nil) and #list > 2
	self.paths[index] = list
	return list
end

-- Lage der Weltkarte uiMap: Kontinent und lineare Umrechnung Welt -> Karte (nil, wenn nicht möglich)
local transforms = {}
function Display:MapTransform(uiMap)
	if not uiMap then return nil end
	local cached = transforms[uiMap]
	if cached ~= nil then return cached or nil end
	local result = false
	local function World(u, v)
		local ok, continent, world = pcall(C_Map.GetWorldPosFromMapPos, uiMap, CreateVector2D(u, v))
		if ok and continent and world then
			local x, y = world:GetXY()
			return continent, x, y
		end
	end
	local c0, x0, y0 = World(0, 0)
	local c1, x1, y1 = World(1, 1)
	local c2, x2, y2 = World(1, 0)
	if c0 and c0 == c1 and x1 ~= x0 and y1 ~= y0 then
		-- Achsen wie üblich (u nach Osten = Welt-y, v nach Süden = Welt-x)? Sonst Punkt für Punkt.
		local aligned = c2 == c0 and math.abs(x2 - x0) < 1 and math.abs(y2 - y1) < 1
		result = { continent = c0, x0 = x0, y0 = y0, dx = x1 - x0, dy = y1 - y0, uiMap = uiMap, slow = not aligned }
	end
	transforms[uiMap] = result
	return result or nil
end

-- Normierte Kartenkoordinaten eines Weltpunkts (dürfen außerhalb 0..1 liegen)
function Display.Project(transform, point)
	if point.map ~= transform.continent then return nil end
	if transform.slow then
		local ok, _, position = pcall(C_Map.GetMapPosFromWorldPos, point.map, CreateVector2D(point.x, point.y),
			transform.uiMap)
		if ok and position then return position:GetXY() end
		return nil
	end
	return (point.y - transform.y0) / transform.dy, (point.x - transform.x0) / transform.dx
end

-- ===== Spieler =======================================================================

-- Weltposition des Spielers mit Höhe (für Aufzüge) oder nil
function Display:PlayerPoint()
	local point = Navi:PlayerPoint()
	if point then
		local ok, _, _, z = pcall(UnitPosition, "player")
		if ok and z and Accessible(z) then point.z = z end
	end
	return point
end

-- Blickrichtung (Bogenmaß, gegen den Uhrzeigersinn ab Norden) oder nil (geheim/unbekannt)
function Display.Facing()
	if not GetPlayerFacing then return nil end
	local ok, facing = pcall(GetPlayerFacing)
	if not ok or facing == nil or not Accessible(facing) then return nil end
	return facing
end

-- ===== Abschnitte: Art, Text, Symbol =================================================

function Display.LegKind(leg)
	if not leg then return "walk" end
	local mode = leg.mode
	if mode == "walk" then return "walk" end
	if mode == "flight" then return "flight" end
	if TRANSPORT_MODES[mode] then return "transport" end
	if mode == "teleport" and leg.teleport and leg.teleport.bind then return "hearth" end
	return "portal"
end

function Display:LegColor(leg)
	return self.COLORS[self.LegKind(leg)] or self.COLORS.walk
end

local function SpellIcon(spellID)
	if not spellID then return nil end
	if C_Spell and C_Spell.GetSpellTexture then
		local ok, texture = pcall(C_Spell.GetSpellTexture, spellID)
		if ok and texture then return texture end
	end
	return nil
end

-- Fortbewegung auf Fußwegen laut Profil der Route ("foot", "mount100", "ghostwolf", ...)
function Display:WalkKind()
	local built = self.built
	return built and built.outdoorKind or "foot"
end

local function Mounted(kind)
	return kind == "mount60" or kind == "mount100"
end

function Display:LegIcon(leg)
	local mode = leg and leg.mode
	if mode == "walk" then
		local kind = self:WalkKind()
		if Mounted(kind) then return ICONS.mount end
		return SpellIcon(KIND_SPELLS[kind]) or ICONS.foot
	elseif mode == "teleport" then
		return SpellIcon(leg.teleport and leg.teleport.spell) or ICONS.teleport
	end
	return ICONS[mode] or ICONS.portal
end

function Display:FormatDuration(ms)
	return Navi.FormatDuration(ms or 0)
end

-- Restzeit bis zur Ankunft als Text ("~" solange die Route eine erste Schätzung ist)
function Display:ArrivalText(now)
	local plan = self.plan
	if not plan then return "" end
	now = now or Now()
	return (plan.provisional and "~" or "") .. self:FormatDuration(math.max(0, (plan.arrive or now) - now))
end

-- Kurzer Schritttext, z. B. "Reite nach Ratschet", "Schiff nach Beutebucht", "Flug nach Gadgetzan"
function Display:StepText(leg)
	if not leg then return "" end
	if leg.mode == "walk" and Mounted(self:WalkKind()) and (leg.yards or 100) >= 100 then
		return L["Ride to %s"]:format(Navi:NodeLabel(leg.to))
	end
	return Navi:LegText(leg)
end

-- Zusatz zum Schritttext: Abfahrt einer Fahrt, Wartezeit
function Display:StepNote(leg, now)
	if not leg then return nil end
	now = now or Now()
	if TRANSPORT_MODES[leg.mode] and leg.depart and leg.depart > now then
		return L["departs in %s"]:format((leg.estimated and "~" or "") .. self:FormatDuration(leg.depart - now))
	end
	return nil
end

-- ===== Route und Fortschritt =========================================================

function Display:CurrentLeg()
	local plan = self.plan
	return plan and plan.legs[self.legIndex], self.legIndex
end

-- Läuft die eigene Anzeige (Pfeil, Linien) oder überlässt sie SPF das Feld?
function Display:ShowsGuidance()
	if Navi.ShowsGuidance then return Navi:ShowsGuidance() end
	return true
end

function Display:Active()
	return Navi:IsEnabled() and self.plan ~= nil
end

function Display:OnRouteChanged(plan)
	local same = plan ~= nil and plan == self.plan
	self.plan = plan
	if not same then
		self.legIndex, self.pointIndex = 1, 2
	end
	self.paths = {}
	self.arrived = false
	self.built = nil
	if plan then
		local ok, built = pcall(Navi.CurrentProfile, Navi)
		self.built = ok and built or nil
		self.reason = nil
	else
		self.reason = Navi:GetDestination() and Navi.lastReason or nil
	end
	self.revision = self.revision + 1
	if plan then
		self:StartTicker()
		self:Update()
	else
		self:StopTicker()
	end
	self:Refresh("route")
end

-- Fortschritt von Navi selbst (Stufe 2a), sonst nil
local function ProvidedLegIndex()
	if type(Navi.GetLegIndex) == "function" then
		local ok, index = pcall(Navi.GetLegIndex, Navi)
		if ok and type(index) == "number" then return index end
	end
	return nil
end

-- Erreicht? Ende von leg (Höhe zählt bei Aufzügen mit)
local function Reached(point, leg, radius)
	local to = leg.to
	if Distance(point, to) > radius then return false end
	if point.z and to.z and math.abs(point.z - to.z) > 15 then return false end
	return true
end

-- Eigene Fortschrittsrechnung (nur, wenn Navi keine anbietet)
function Display:OwnAdvance(point, onTaxi)
	local legs = self.plan.legs
	local index = self.legIndex
	if onTaxi then
		for k = index, #legs do
			if legs[k].mode == "flight" then return k, false end
		end
		return index, false
	end
	if not point then return index, false end
	local destination = Navi:GetDestination()
	local arrival = self:Settings().arrival or 15
	if destination and Distance(point, destination) <= arrival then
		return #legs + 1, true
	end
	for k = index, #legs do
		local leg = legs[k]
		local radius = k == #legs and arrival or (leg.mode == "walk" and math.max(arrival, 20) or REACH_TRANSIT)
		if Reached(point, leg, radius) then
			if k == #legs then return #legs + 1, true end
			return k + 1, false
		end
	end
	return index, false
end

-- Nächster Punkt des aktuellen Fußwegs (eigene Rechnung, auch für die Restentfernung)
function Display:AdvancePoint(point)
	local leg, index = self:CurrentLeg()
	if not (leg and point) then return end
	local path = self:LegPoints(index)
	if #path < 2 then return end
	local i = math.max(2, math.min(self.pointIndex or 2, #path))
	local best, bestDistance = i, SegmentDistance(point, path[i - 1], path[i])
	for j = i + 1, math.min(#path, i + 12) do
		local distance = SegmentDistance(point, path[j - 1], path[j])
		if distance + 2 < bestDistance then
			best, bestDistance = j, distance
		end
	end
	i = best
	while i < #path and Distance(point, path[i]) <= REACH_WAYPOINT do
		i = i + 1
	end
	self.pointIndex = i
	self.offPath = bestDistance
end

-- Restliche Yards des aktuellen Fußwegs ab point
function Display:RemainingYards(point)
	local leg, index = self:CurrentLeg()
	if not (leg and point) then return nil end
	local path = self:LegPoints(index)
	local i = self.pointIndex or 2
	if not path[i] then return Distance(point, leg.to) end
	local total = Distance(point, path[i])
	if total == huge then return nil end
	for j = i + 1, #path do
		local step = Distance(path[j - 1], path[j])
		if step ~= huge then total = total + step end
	end
	return total
end

-- Ziel des Pfeils: Navi:GetNextWaypoint() (Stufe 2a), sonst der eigene nächste Punkt, sonst leg.to
function Display:Target(point)
	local leg, index = self:CurrentLeg()
	if not leg then return nil end
	if type(Navi.GetNextWaypoint) == "function" then
		local ok, a, b, c = pcall(Navi.GetNextWaypoint, Navi)
		if ok then
			local target
			if type(a) == "table" then
				-- An Bord bzw. am Einstieg ("ride") und bei Teleports ("cast") zeigt der Pfeil nichts
				if a.kind == "ride" or a.kind == "cast" then return nil end
				target = ConvertPoint(a)
			elseif type(a) == "number" and type(b) == "number" and type(c) == "number" then
				target = { map = a, x = b, y = c }
			end
			if target then return target end
		end
	end
	if leg.mode == "walk" then
		local path = self:LegPoints(index)
		local target = path[self.pointIndex or 2] or path[#path]
		if target then return target end
	end
	if leg.mode == "teleport" then return nil end
	-- Fahrt, Flug, Portal: erst zum Einstieg
	if point and Distance(point, leg.from) > REACH_TRANSIT then return leg.from end
	return nil
end

function Display:Replan(reason)
	local now = GetTime()
	if self.lastReplan and now - self.lastReplan < REPLAN_GAP then return end
	self.lastReplan = now
	self.replanReason = reason
	if Navi.Replan then Navi:Replan() end
end

-- Wird gerade geplant (erste Schätzung noch nicht da)?
function Display:IsPlanning()
	return Navi.IsPlanning and Navi:IsPlanning() or false
end

-- Abweichungen: vom Weg abgekommen, viel zu spät, Fahrt verpasst -> neu planen
function Display:CheckDeviation(point, now, onTaxi)
	local leg = self:CurrentLeg()
	if not leg or onTaxi or not point then return end
	if ProvidedLegIndex() then return end -- Navi verfolgt selbst
	if leg.mode == "walk" then
		local limit = self:LegPoints(self.legIndex).measured and OFF_PATH or OFF_LINE
		if self.offPath and self.offPath > limit then
			self:Replan("offpath")
		elseif leg.arrive and now > leg.arrive + LATE then
			self:Replan("late")
		end
	elseif TRANSPORT_MODES[leg.mode] then
		if leg.depart and now > leg.depart + MISSED and Distance(point, leg.from) <= REACH_TRANSIT then
			self:Replan("missed")
		end
	elseif leg.depart and now > leg.depart + 2 * LATE then
		self:Replan("late")
	end
end

function Display:SetLeg(index)
	local plan = self.plan
	if not plan or index == self.legIndex then return end
	self.legIndex, self.pointIndex = index, 2
	self.revision = self.revision + 1
	if index > #plan.legs then return end
	self:Refresh("leg")
end

-- Eigene Ankunft (nur ohne Fortschritt von Navi): melden und Ziel löschen
function Display:Arrive()
	if self.arrived then return end
	self.arrived = true
	Navi:FireCallback("Arrived", Navi:GetDestination())
	Navi:ClearDestination()
end

function Display:OnArrived(destination)
	FUI:Print(L["You have arrived: %s"]:format(destination and destination.label or UNKNOWN))
	if SOUNDKIT and SOUNDKIT.MAP_PING then PlaySound(SOUNDKIT.MAP_PING) end
end

function Display:Update()
	local plan = self.plan
	if not plan or not Navi:IsEnabled() then return end
	local now = Now()
	local point = self:PlayerPoint()
	self.point = point
	local onTaxi = UnitOnTaxi and UnitOnTaxi("player") or false
	if onTaxi then
		self.flightStart = self.flightStart or now
	else
		self.flightStart = nil
	end
	local provided = ProvidedLegIndex()
	if provided then
		if provided ~= self.legIndex then self:SetLeg(provided) end
	else
		local index, arrived = self:OwnAdvance(point, onTaxi)
		if arrived then
			self.legIndex = #plan.legs + 1
			self:Arrive()
			return
		end
		if index ~= self.legIndex then
			self:SetLeg(index)
			Navi:FireCallback("LegChanged", index, plan.legs[index], plan)
		end
	end
	if point then self:AdvancePoint(point) end
	self:CheckDeviation(point, now, onTaxi)
	self:Refresh("tick")
end

function Display:StartTicker()
	if self.ticker then return end
	self.ticker = C_Timer.NewTicker(TICK, function() self:Update() end)
end

function Display:StopTicker()
	if self.ticker then
		self.ticker:Cancel()
		self.ticker = nil
	end
end

-- Zustand für Pfeil und Kopfzeilen: was gerade zu tun ist
-- Liefert { leg, index, text, note, eta (ms), remaining (ms) oder nil, kind ("walk", "flight", ...),
--           airborne, waiting, yards }
function Display:Status()
	local plan = self.plan
	local leg, index = self:CurrentLeg()
	if not (plan and leg) then return nil end
	local now = Now()
	local status = {
		leg = leg,
		index = index,
		kind = self.LegKind(leg),
		text = self:StepText(leg),
		eta = math.max(0, (plan.arrive or now) - now),
	}
	if leg.mode == "walk" then
		status.yards = self:RemainingYards(self.point)
	elseif leg.mode == "flight" then
		if self.flightStart then
			status.airborne = true
			status.remaining = math.max(0, (leg.arrive - leg.depart) - (now - self.flightStart))
		else
			status.note = L["Talk to the flight master"]
		end
	elseif TRANSPORT_MODES[leg.mode] then
		if leg.depart and leg.depart > now then
			status.waiting = true
			status.note = self:StepNote(leg, now)
		else
			status.airborne = true
			status.remaining = math.max(0, (leg.arrive or now) - now)
		end
	elseif leg.mode == "portal" then
		status.note = L["Step into the portal"]
	elseif leg.mode == "teleport" then
		status.note = L["Cast it now"]
	end
	return status
end

-- ===== Teile =========================================================================

-- part = { Init(), Refresh(reason), Enable(), Disable() } (alle optional)
-- reason: "route", "leg", "tick", "settings", "preview"
function Display:RegisterPart(part)
	table.insert(self.parts, part)
end

function Display:Refresh(reason)
	for _, part in ipairs(self.parts) do
		if part.Refresh then
			local ok, err = pcall(part.Refresh, part, reason)
			if not ok then geterrorhandler()(err) end
		end
	end
end

local function CallParts(method)
	for _, part in ipairs(Display.parts) do
		if part[method] then
			local ok, err = pcall(part[method], part)
			if not ok then geterrorhandler()(err) end
		end
	end
end

-- ===== Kartenklick und SPF ===========================================================

local KEY_LABELS = {
	shift = "Shift-click",
	alt = "Alt-click",
	altshift = "Alt+Shift-click",
}
Display.KEY_ORDER = { "auto", "shift", "alt", "altshift" }

-- Taste von SPF für seine Reiseplanung ("shift" oder "alt"), nil ohne SPF
local function SPFKey()
	if not Navi:IsSPFActive() then return nil end
	local db = _G.ShortestPathForeverDB
	local key = type(db) == "table" and db.journeyKey
	return key == "alt" and "alt" or "shift"
end

-- Tatsächliche Taste: "auto" = Umschalt, mit SPF die Taste, die SPF nicht benutzt
function Display:AutoKey()
	if SPFKey() == "shift" then return "alt" end
	return "shift"
end

function Display:ResolvedKey()
	local key = self:Settings().clickModifier or "auto"
	if key == "auto" or not KEY_LABELS[key] then return self:AutoKey() end
	return key
end

function Display:KeyLabel(key)
	key = key or self:ResolvedKey()
	return L[KEY_LABELS[key] or KEY_LABELS.shift]
end

function Navi:MapClickModifierDown()
	local key = Display:ResolvedKey()
	local shift, alt, ctrl = IsShiftKeyDown(), IsAltKeyDown(), IsControlKeyDown()
	if ctrl then return false end
	if key == "alt" then return alt and not shift end
	if key == "altshift" then return alt and shift end
	return shift and not alt
end

function Navi:MapClickKeyLabel()
	return Display:KeyLabel()
end

-- Einmaliger Hinweis, wenn SPF geladen ist (beide reagieren auf Kartenklicks)
function Display:SPFHint()
	if not (Navi:IsSPFActive() and Navi.db) then return end
	local global = Navi.db.global
	if global.spfHintShown then return end
	global.spfHintShown = true
	FUI:Print(L["Shortest Path Forever is loaded. It plans its own journey on %s on the world map, Forever UI Navi on %s."]:format(
		L[KEY_LABELS[SPFKey() or "shift"]], self:KeyLabel()))
	print("  " .. L["Change SPF's key under Options > AddOns > Shortest Path Forever (\"Key to plan a journey\"), Navi's key and display under /fui > Navi."])
end

-- ===== Menü (Pfeil, Schrittliste) ====================================================

local function Refreshed()
	return MenuResponse and MenuResponse.Refresh or nil
end

function Display:SetSetting(key, value)
	if not Navi.db then return end
	self:Settings()[key] = value
	if key == "clickModifier" and Navi.RegisterSlash then Navi:RegisterSlash() end
	self:ApplySettings()
	self:Refresh("settings")
	NotifyOptions()
end

-- Einstellungen, die andere Teile des Moduls lesen (Ankunftsabstand für Guide.lua)
function Display:ApplySettings()
	local arrival = self:Settings().arrival
	if ns.Guide and type(arrival) == "number" then
		ns.Guide.ARRIVAL = arrival
	end
end

function Display:BuildMenu(root)
	local destination = Navi:GetDestination()
	root:CreateTitle(destination and destination.label or L["Navi"])
	local replan = root:CreateButton(L["Replan route"], function()
		local plan, reason = Navi:Replan()
		if not plan and reason then FUI:Print(reason) end
	end)
	replan:SetEnabled(destination ~= nil)
	local clear = root:CreateButton(L["Clear destination"], function()
		Navi:ClearDestination()
		FUI:Print(L["Destination cleared."])
	end)
	clear:SetEnabled(destination ~= nil)

	root:CreateDivider()
	local planAs = root:CreateButton(L["Plan as"])
	for _, mode in ipairs(ns.Profile.MODES) do
		planAs:CreateRadio(Navi:KindLabel(mode),
			function() return (Navi.db and Navi.db.char.override or "auto") == mode end,
			function()
				if not Navi.db then return end
				Navi.db.char.override = mode
				if Navi:GetDestination() then Navi:Replan() end
				NotifyOptions()
				return Refreshed()
			end)
	end

	root:CreateDivider()
	local settings = self:Settings()
	local function Toggle(label, key)
		root:CreateCheckbox(label,
			function() return settings[key] and true or false end,
			function()
				self:SetSetting(key, not settings[key])
				return Refreshed()
			end)
	end
	Toggle(L["Arrow"], "arrow") -- Settings() liest ohne Datenbank die Standardwerte
	Toggle(L["World map line"], "mapLines")
	Toggle(L["Minimap line"], "minimapLine")
	if settings.steps and ns.Steps then
		root:CreateCheckbox(L["Step list"],
			function() return ns.Steps:IsOpen() end,
			function()
				ns.Steps:SetOpen(not ns.Steps:IsOpen())
				return Refreshed()
			end)
	end

	root:CreateDivider()
	root:CreateButton(L["Open options"], function() FUI:OpenOptions("module_Navi") end)
end

function Display:OpenMenu(owner)
	if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
	MenuUtil.CreateContextMenu(owner, function(_, root) self:BuildMenu(root) end)
end

-- ===== Lebenszyklus ==================================================================

local function ProfileChanged()
	Display:ApplySettings()
	CallParts("ApplyLayout")
	Display:Refresh("settings")
end

-- Von Navi:OnInitialize aufgerufen (Datenbank steht)
function Navi:OnDisplayInitialize()
	self:RegisterCallback("RouteChanged", function(_, plan) Display:OnRouteChanged(plan) end)
	self:RegisterCallback("Arrived", function(_, destination) Display:OnArrived(destination) end)
	self:RegisterCallback("LegChanged", function(_, index)
		-- Meldung von Navi selbst (eigene Meldungen haben den Abschnitt schon gesetzt)
		if type(index) == "number" and index ~= Display.legIndex then Display:SetLeg(index) end
	end)
	self.db.RegisterCallback(Display, "OnProfileChanged", ProfileChanged)
	self.db.RegisterCallback(Display, "OnProfileCopied", ProfileChanged)
	self.db.RegisterCallback(Display, "OnProfileReset", ProfileChanged)
	Display:ApplySettings()
	CallParts("Init")
end

function Navi:OnDisplayEnable()
	Display:RegisterMessage(FUI.MSG_EDIT_MODE, function(_, editing)
		Display.editing = editing and true or false
		Display:Refresh("preview")
	end)
	Display:RegisterEvent("PLAYER_ENTERING_WORLD", function()
		C_Timer.After(1, function()
			if not Navi:IsEnabled() then return end
			if Display.plan then
				Display:Update()
			elseif Navi:GetDestination() and Navi.RequestReplan then
				Navi:RequestReplan() -- z. B. aus einem Dungeon zurück
			end
		end)
	end)
	Display:RegisterEvent("ZONE_CHANGED_NEW_AREA", function()
		if not Display.plan and Navi:GetDestination() and Navi.RequestReplan then Navi:RequestReplan() end
	end)
	CallParts("Enable")
	if Display.plan then Display:StartTicker() end
	C_Timer.After(5, function() if Navi:IsEnabled() then Display:SPFHint() end end)
	Display:Refresh("settings")
end

function Navi:OnDisplayDisable()
	Display:UnregisterAllEvents()
	Display:UnregisterAllMessages()
	Display:StopTicker()
	Display.editing = false
	CallParts("Disable")
end
