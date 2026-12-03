local _, ns = ...
local FUI = _G.ForeverUI
local L = FUI.L
local Navi = ns.Navi

--[[
	Die aktuelle Route des Navis: planen (asynchron, Router/WalkSearch.lua), veröffentlichen, folgen
	(Guide.lua) und bei Abweichung neu planen. Aufbau der Route und Ereignisse: Kommentar oben in Navi.lua.

	Ablauf: SetDestination -> Replan -> RequestRoute -> "RouteChanged" mit der Schätzung
	(plan.provisional = true, Fußwege gerade) -> "RouteChanged" mit der fertigen Route (Fußwege mit
	echten Wegpunkten). Ein Ticker (5 pro Sekunde, nur mit Route) prüft den Fortschritt: "LegChanged"
	beim nächsten Abschnitt, "Arrived" am Ziel (danach ist das Ziel gelöscht). Weicht man auf einem
	Fußweg mehr als Guide.DEVIATION Yards ab, wird dieser Fußweg ab hier neu gesucht ("RouteChanged" mit
	derselben Route, plan.rerouted); mehr als Guide.LOST Yards oder eine andere Karte plant die ganze
	Route neu (höchstens alle REPLAN_SECONDS).

	Die Route ist der Plan des Planers (Router/Planner.lua), ergänzt um Ziel, Punkte und Fortschritt; sie
	liegt in Navi.lastPlan und wird mit Navi:SetRoute (Navi.lua) gemeldet.
]]

local TICK = 0.2
local REPLAN_SECONDS = 5

-- Von ForeverUI_Navi_Nav/Register.lua aufgerufen (NavData.lua)
function Navi:RegisterNav(maps)
	return ns.Nav.Accept(maps)
end

local function Now()
	return GetTime()
end

-- ===== Planen ========================================================================

function Navi:IsPlanning()
	return self.search ~= nil and not self.search.finished and not self.search.cancelled
end

function Navi:CancelRoute()
	if self.search then
		ns.WalkSearch.Cancel(self.search)
		self.search = nil
	end
	if self.reroute then
		ns.WalkSearch.Cancel(self.reroute)
		self.reroute = nil
	end
	self.printWhenReady = nil
end

local function Fail(self, reason)
	self.lastReason = reason
	self:SetRoute(nil)
	return nil, reason
end

-- Plant die Route vom Standort zum Ziel neu (asynchron, Ergebnis kommt mit "RouteChanged"). Liefert die
-- bisherige Route (oder nil) bzw. nil, Grund, wenn nicht geplant werden kann.
function Navi:RequestRoute()
	local printWhenReady = self.printWhenReady
	self:CancelRoute()
	self.printWhenReady = printWhenReady
	local to = self.destination
	if not to then
		return Fail(self, self:NoDestinationText())
	end
	local data, reason = self:EnsureData()
	if not data then return Fail(self, reason) end
	local from = self:PlayerPoint()
	if not from then
		return Fail(self, L["Your position is unknown here (for example inside a dungeon)."])
	end
	self.lastReason = nil
	self.replannedAt = Now()
	self.replanPending = false -- ein schon angefordertes Neuplanen (Navi:RequestReplan) ist damit erledigt
	local handle
	handle = ns.WalkSearch.Start({
		build = function()
			local built = self:CurrentProfile()
			return ns.Context.Options(data, from, to, built, self.db.profile, self.db.char)
		end,
		publish = function(plan, stage)
			if self.search ~= handle then return end
			self:PublishPlan(plan, stage, to)
		end,
	})
	self.search = handle
	return self.lastPlan
end

-- Ein Plan aus WalkSearch wird zur Route (stage "estimate", "final" oder "error"). Läuft in der Coroutine
-- der Wegesuche; gemeldet wird im nächsten Frame, außerhalb davon.
function Navi:PublishPlan(plan, stage, destination)
	if plan then
		plan.destination = destination
		plan.index = 1
		plan.now = plan.now or GetTime() * 1000
		for index, leg in ipairs(plan.legs) do
			leg.index = index
			leg.text = self:LegText(leg)
		end
	end
	local search = self.search
	C_Timer.After(0, function()
		if self.search ~= search or destination ~= self.destination then return end
		if not plan then
			if stage == "error" and self.lastPlan then
				-- Die Schätzung bleibt (Fußwege gerade)
				self.lastPlan.provisional = nil
				plan = self.lastPlan
			else
				self.lastReason = stage == "error" and L["The route could not be planned."]
					or L["No route found to %s."]:format(destination.label or UNKNOWN)
				self:SetRoute(nil)
				if self.printWhenReady then
					self.printWhenReady = nil
					FUI:Print(self.lastReason)
				end
				return
			end
		end
		self:SetRoute(plan)
		self:StartTracking()
		if not plan.provisional and self.printWhenReady then
			self.printWhenReady = nil
			self:PrintRoute()
		end
	end)
end

-- Die aktuelle Route oder nil, Grund. Plant nicht synchron: Ist ein Ziel gesetzt und noch keine Route da,
-- beginnt die Planung (Grund "planning") und die Route kommt mit "RouteChanged".
function Navi:CurrentRoute()
	if self.lastPlan then return self.lastPlan end
	if not self.destination then
		return nil, self:NoDestinationText()
	end
	if self:IsPlanning() then return nil, "planning" end
	if self.lastReason then return nil, self.lastReason end
	local route, reason = self:RequestRoute()
	if reason then return nil, reason end
	return route, "planning"
end

-- Index des Abschnitts, der gerade dran ist (oder nil ohne Route)
function Navi:GetLegIndex()
	return self.lastPlan and self.lastPlan.index
end

-- Zeiten der letzten Suche in ms: estimate (Schätzung da), final (fertig), frames, cpu (Wegearbeit)
function Navi:GetRouteTiming()
	return self.search and self.search.timing
end

-- ===== Folgen ========================================================================

--[[
	Nächster Wegpunkt für den Pfeil: {
		map, x, y [, z],  Weltpunkt (wie die Punkte der Route)
		kind,             "walk" (Fußweg), "board" (zum Einstieg einer Fahrt/eines Flugs/Portals),
		                  "ride" (am Einstieg bzw. an Bord: Ende dieses Abschnitts), "cast" (Teleport)
		leg,              Index des Abschnitts
		point,            Index in leg.points (nur bei Fußwegen)
		distance,         Yards vom Spieler (math.huge auf einer anderen Karte)
		final,            true, wenn der Punkt das Ziel der Route ist
	} oder nil (keine Route, Position unbekannt)
]]
function Navi:GetNextWaypoint()
	local route = self.lastPlan
	if not (route and route.index) then return nil end
	local here = self:PlayerPoint()
	local point, kind, pointIndex = ns.Guide.NextWaypoint(route.legs, route.index, here)
	if not point then return nil end
	local leg = route.legs[route.index]
	return {
		map = point.map,
		x = point.x,
		y = point.y,
		z = point.z,
		kind = kind,
		leg = route.index,
		point = pointIndex,
		distance = here and ns.Guide.Distance(here, point) or math.huge,
		final = route.index == #route.legs and kind ~= "board"
			and (point == leg.to or (leg.points ~= nil and point == leg.points[#leg.points])),
	}
end

-- Weltpunkt -> normierte Kartenkoordinaten auf uiMapID (Standard: die beste Karte für den Punkt), für Pins
-- und Linien. Liefert x, y, uiMapID oder nil.
function Navi:ToMap(point, uiMapID)
	if not point then return nil end
	local ok, mapID, position = pcall(C_Map.GetMapPosFromWorldPos, point.map, CreateVector2D(point.x, point.y),
		uiMapID)
	if not (ok and mapID and position) then return nil end
	local x, y = position:GetXY()
	return x, y, mapID
end

function Navi:StartTracking()
	if self.tracker then return end
	self.tracker = C_Timer.NewTicker(TICK, function() self:UpdateProgress() end)
end

function Navi:StopTracking()
	if self.tracker then
		self.tracker:Cancel()
		self.tracker = nil
	end
end

-- Ziel erreicht: "Arrived", dann wird das Ziel gelöscht ("RouteChanged" mit nil)
function Navi:Arrive()
	local destination = self.destination
	self:StopTracking()
	self:FireCallback("Arrived", destination)
	self:ClearDestination()
end

-- Neuer Fußweg ab hier zum Ende des aktuellen Abschnitts (Abweichung). Die übrigen Abschnitte bleiben.
function Navi:RerouteLeg(here)
	local route = self.lastPlan
	local leg = route and route.legs[route.index]
	if not (leg and leg.mode == "walk") then return end
	if self.reroute then
		ns.WalkSearch.Cancel(self.reroute)
	end
	self.replannedAt = Now()
	local handle
	handle = ns.WalkSearch.Reroute(here, leg.to, function(points)
		if self.reroute ~= handle then return end
		self.reroute = nil
		if self.lastPlan ~= route then return end
		if points and #points >= 2 then
			leg.points, leg.measured = points, true
			route.rerouted = (route.rerouted or 0) + 1
			self:SetRoute(route)
		else
			self:RequestRoute()
		end
	end)
	self.reroute = handle
end

function Navi:UpdateProgress()
	local route = self.lastPlan
	if not (route and route.index and self.destination) or not self:IsEnabled() then
		self:StopTracking()
		return
	end
	if UnitOnTaxi and UnitOnTaxi("player") then return end
	local here = self:PlayerPoint()
	if not here then return end -- z. B. in einer Instanz: pausieren
	local index, arrived = ns.Guide.Advance(route.legs, route.index, here, route.destination)
	if arrived then
		self:Arrive()
		return
	end
	if index ~= route.index then
		route.index = index
		self:FireCallback("LegChanged", index, route.legs[index], route)
		return
	end
	if route.provisional or self:IsPlanning() or self.reroute then return end
	if Now() - (self.replannedAt or 0) < REPLAN_SECONDS then return end
	local leg = route.legs[index]
	if not (leg and leg.mode == "walk") then return end
	local off = ns.Guide.Deviation(route.legs, index, here)
	if here.map ~= leg.to.map or (off and off > ns.Guide.LOST) then
		self:RequestRoute()
	elseif off and off > ns.Guide.DEVIATION then
		self:RerouteLeg(here)
	end
end
