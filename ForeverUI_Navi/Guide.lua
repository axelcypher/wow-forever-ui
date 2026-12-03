local _, ns = ...

--[[
	Folgen einer Route: wo auf einem Fußweg man steht, welcher Abschnitt dran ist, der nächste Wegpunkt,
	ob man angekommen ist oder vom Weg abgewichen ist. Reine Rechnung ohne Spiel-API (offline testbar,
	tools/tests/navi_router_test.lua); Route.lua ruft sie mit der Spielerposition auf.

	Punkte und Positionen: { map, x, y [, z] } in Weltkoordinaten (UnitPosition-Rahmen, x Nord, y West,
	map = Instanzkarte). Abstände in Yards, nur in der Ebene; Punkte auf einer anderen Karte sind
	unendlich weit weg.
]]

local Guide = {}
ns.Guide = Guide

Guide.ARRIVAL = 15    -- Ziel bzw. Ende eines Fußwegs erreicht (wie SPF)
Guide.TRANSIT = 50    -- Ende einer Fahrt, eines Flugs, Portals oder Teleports erreicht (Anleger sind weitläufig)
Guide.LOOKAHEAD = 8   -- ein Wegpunkt so nah gilt als passiert, der nächste wird angesteuert
Guide.DEVIATION = 40  -- so weit neben dem Fußweg: neuer Weg ab hier zum Ende dieses Abschnitts
Guide.LOST = 250      -- so weit daneben (oder auf einer anderen Karte): ganze Route neu planen

local huge, sqrt = math.huge, math.sqrt

function Guide.Distance(a, b)
	if not (a and b) or a.map ~= b.map then return huge end
	return sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
end
local Distance = Guide.Distance

-- Wo "here" auf einer Punktliste liegt: Index des Segment-Endpunkts, Anteil t auf dem Segment, Abstand
-- zum Segment und die Yards bis zum Ende. nil, wenn kein Segment auf der Karte von here liegt.
function Guide.OnPath(points, here)
	if not (points and here and #points > 0) then return nil end
	if #points == 1 then
		local off = Distance(points[1], here)
		if off == huge then return nil end
		return 1, 1, off, 0
	end
	local lengths, total = {}, 0
	for i = 2, #points do
		local a, b = points[i - 1], points[i]
		lengths[i] = a.map == b.map and sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2) or 0
		total = total + lengths[i]
	end
	local walked, best, found, along, after = 0, huge, nil, nil, nil
	for i = 2, #points do
		local a, b = points[i - 1], points[i]
		if a.map == here.map and b.map == here.map then
			local dx, dy, length = b.x - a.x, b.y - a.y, lengths[i]
			local t = 0
			if length > 0 then
				t = ((here.x - a.x) * dx + (here.y - a.y) * dy) / (length * length)
				t = t < 0 and 0 or (t > 1 and 1 or t)
			end
			local off = sqrt((a.x + t * dx - here.x) ^ 2 + (a.y + t * dy - here.y) ^ 2)
			if off < best then
				best, found, along, after = off, i, t, total - walked - t * length
			end
		end
		walked = walked + lengths[i]
	end
	if not found then return nil end
	return found, along, best, after
end

local function Reach(leg)
	return leg.mode == "walk" and Guide.ARRIVAL or Guide.TRANSIT
end

--[[
	Fortschritt: Liefert den Index des Abschnitts, der jetzt dran ist, und arrived = true, wenn das Ziel
	erreicht ist. Gesucht wird vom aktuellen Abschnitt an vorwärts der erste, dessen Ende man erreicht hat
	(so überspringt ein Portal oder Teleport die Abschnitte dazwischen, ohne dass ein späteres Ende in der
	Nähe des Starts die Route vorspult). destination: das Ziel der Route (zählt immer als Ankunft).
]]
function Guide.Advance(legs, index, here, destination)
	index = index or 1
	if not here then return index, false end
	if destination and Distance(here, destination) <= Guide.ARRIVAL then
		return #legs + 1, true
	end
	for j = index, #legs do
		local leg = legs[j]
		if Distance(here, leg.to) <= Reach(leg) then
			if j == #legs then
				return #legs + 1, true
			end
			return j + 1, false
		end
	end
	return index, false
end

--[[
	Nächster Wegpunkt auf dem Abschnitt legs[index] für den Pfeil:
	- Fußweg: der Endpunkt des nächstgelegenen Segments (bzw. der erste weiter als LOOKAHEAD entfernte
	  Punkt danach), zuletzt das Ende des Abschnitts. kind = "walk"
	- Fahrt, Flug, Portal: erst zum Einstieg (leg.from, kind = "board"), dort angekommen das Ende
	  (leg.to, kind = "ride").
	- Teleport, Ruhestein: das Ziel des Zaubers (kind = "cast"); gezaubert wird, wo man steht.
	Liefert point, kind, pointIndex (Index in leg.points bei Fußwegen).
]]
function Guide.NextWaypoint(legs, index, here)
	local leg = legs and legs[index]
	if not leg then return nil end
	if leg.mode == "walk" then
		local points = leg.points
		if points and #points >= 2 and here then
			local seg = Guide.OnPath(points, here)
			if seg then
				for i = seg, #points do
					if i == #points or Distance(here, points[i]) > Guide.LOOKAHEAD then
						return points[i], "walk", i
					end
				end
			end
		end
		return leg.to, "walk", points and #points or nil
	elseif leg.mode == "teleport" then
		return leg.to, "cast"
	end
	if here and Distance(here, leg.from) > Guide.TRANSIT then
		return leg.from, "board"
	end
	return leg.to, "ride"
end

--[[
	Abweichung vom aktuellen Fußweg in Yards (nil, wenn der Abschnitt kein gemessener Fußweg ist).
	math.huge, wenn man auf einer anderen Karte steht.
]]
function Guide.Deviation(legs, index, here)
	local leg = legs and legs[index]
	if not (leg and here and leg.mode == "walk" and leg.measured and leg.points) then return nil end
	local seg, _, off = Guide.OnPath(leg.points, here)
	if not seg then return huge end
	return off
end
