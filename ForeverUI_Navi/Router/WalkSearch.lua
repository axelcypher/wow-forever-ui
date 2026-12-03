-- Forever UI Navi: echte Fußwege für eine Route (Messen der ersten/letzten Wege, Geometrie jedes Fußwegs)
-- Nach dem Vorbild von Shortest Path Forever, Journey/JourneySearch.lua und Journey/JourneyWalks.lua (v1.43.14,
-- commit 474b25427c1680b66cd42f9a3877ca13477da871), https://github.com/cjber/shortest-path-forever
-- Copyright (C) 2026 Cillian Berragan
-- Modified for Forever UI (2026).
--
-- This program is free software: you can redistribute it and/or modify it under the terms of the GNU General
-- Public License as published by the Free Software Foundation, either version 3 of the License, or (at your
-- option) any later version. This program is distributed in the hope that it will be useful, but WITHOUT ANY
-- WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
-- GNU General Public License for more details (LICENSE in the root of Forever UI).
--
-- Neu geschrieben und vereinfacht: wie bei SPF misst je ein FindMany die Wege vom Standort und zum Ziel, und der
-- Planer plant mit den schon gemessenen Wegen und unteren Schranken für die offenen, bis der Plan keinen nur
-- geschätzten Weg mehr braucht; danach die Geometrie jedes Fußwegs (Path.Find). Ohne SPFs Proben, Wechselgewinn,
-- laufende Neuplanung unterwegs, Gefahrenmodell, Straßen, Höhenbänder und Wasserwandeln.

local _, ns = ...

--[[
	Ablauf einer Suche (alles in einem Path.Run-Job, also in Zeitscheiben von Path.budget ms je Frame,
	PathJobs.lua; im Kampf pausiert die Arbeit bis zum Kampfende):

	1. Schätzplan: Planner.Plan mit Luftlinie x Umwegfaktor für Wege vom Standort und zum Ziel; die
	   Wege zwischen festen Orten kennt der Planer schon gebacken (Data/Walks.lua). -> publish(plan, "estimate")
	2. Gehkarten laden (ns.Nav.Ensure, einmalig, synchron).
	3. Path.FindMany vom Standort zu allen festen Orten seiner Landmasse (und zum Ziel), und rückwärts vom
	   Ziel zu allen festen Orten dessen Landmasse. Ergebnis: gelaufene Yards (Wasser zählt wie bei SPF mit
	   dem Schwimmfaktor der Karte, damit Wege nicht durchs Wasser führen).
	4. Während die Suchen wachsen: Planner.Plan mit den gemessenen Wegen und für noch offene Orte dem
	   Suchradius als unterer Schranke (options.walks). Braucht der Plan keinen geschätzten Weg vom Standort
	   bzw. zum Ziel mehr, ist er bewiesen und die Suchen enden (sonst laufen sie bis zum Ende ihrer
	   Landmasse). Ein Ort, den kein Weg erreicht, bekommt keine Kante. Liefert der Plan nichts (z. B. Ziel
	   auf einem unerreichbaren Felsen), bleibt der Schätzplan.
	5. Geometrie: Path.Find für jeden Fußweg des Plans (vom Standort/zum Ziel und zwischen festen Orten).
	   -> publish(plan, "final"); jeder Abschnitt hat dann leg.points.

	Fehlt die Gehkarte einer Karte (Instanz, Datenaddon fehlt), bleiben deren Wege geschätzt und gerade.
]]

local WalkSearch = {}
ns.WalkSearch = WalkSearch

local function Copy(point)
	return { map = point.map, x = point.x, y = point.y, z = point.z }
end

-- Gerade Linie als Platzhalter (wie SPF Planner.WalkPoints)
local function Straight(leg)
	return { Copy(leg.from), Copy(leg.to) }
end

-- Feste Orte (wie im Planer: gleiche Tabellen, damit die gemessenen Wege zu den Knoten passen) auf der
-- Karte und Landmasse eines Endpunkts
local function Targets(point, places, landmasses)
	local list = {}
	local mass = ns.Planner.Landmass(point, landmasses or {})
	for _, place in ipairs(places) do
		if place.map == point.map and ns.Planner.Landmass(place, landmasses or {}) == mass then
			list[#list + 1] = place
		end
	end
	return list, mass
end

-- Punkte jedes Abschnitts: Fußwege gerade (bis die Geometrie da ist), Flüge über ihre Wegpunkte,
-- Schiffe über ihre Fahrt, Teleports und Portale als Sprung (SPF Planner.LegPoints).
local function AttachPoints(plan, routes)
	for _, leg in ipairs(plan.legs) do
		if leg.mode == "walk" then
			leg.points, leg.measured = Straight(leg), false
		else
			local ok, points = pcall(ns.Planner.LegPoints, leg, routes or {})
			leg.points = ok and points or Straight(leg)
		end
	end
end

--[[
	Stockwerk eines Ziels ohne Höhe (Questziele, Höhlen-Unterkarten, Instanzeingänge; Ziel mit
	prefer = "below", siehe Navi:SetWorldDestination). Ohne z verbindet der Router ein Ziel mit JEDER
	Fläche an der Stelle und nimmt die billigste (Path.lua, surfaces) - bei einer Höhle unter einem
	Hügel ist das oft der Hügel darüber. Hier: Liegt in der Zelle des Ziels oder einer Nachbarzelle eine
	begehbare, trockene Fläche UNTER dem Gelände (Grid.ground meldet "down": Höhle, Tunnel, Stadt
	unter der Erde wie Unterstadt oder Eisenschmiede), gilt die tiefste davon als Höhe des Ziels; der
	Weg führt dann durch den Eingang. Sonst nil (wie bisher: die billigste Fläche). Liest nur die
	Gehkarte (der Cluster wird ohne Zeitscheibe dekodiert, Grid.Quiet).
]]
function WalkSearch.FloorFor(point)
	local Grid = ns.PathGrid
	if not (Grid and point and point.map and point.x and point.y) or point.z then return nil end
	local ok, height = pcall(function()
		local st = Grid.State(point.map)
		if not st then return nil end
		local k, lc = Grid.locate(st, point.x, point.y)
		if not k then return nil end
		local val = Grid.Quiet(Grid.grid, st, k)
		if not val then return nil end
		local C, z, at = st.C, st.z[k], st.at[k]
		if not (z and at) then return nil end
		local lx, ly = math.floor(lc / C), lc % C
		local best
		local function Consider(node)
			local value = val[node + 1]
			if value and value ~= 0 and value ~= 2 then -- begehbar, kein Wasser
				local h = z[node + 1]
				if h and (not best or h < best) and Grid.ground(point.map, point.x, point.y, h) == "down" then
					best = h
				end
			end
		end
		for dx = -1, 1 do
			for dy = -1, 1 do
				local x, y = lx + dx, ly + dy
				if x >= 0 and y >= 0 and x < C and y < C then
					local cell = x * C + y
					Consider(cell)
					local node = at[-(cell + 1)]
					while node and at[node + 1] == cell do
						Consider(node)
						node = node + 1
					end
				end
			end
		end
		return best
	end)
	return ok and height or nil
end

-- Neu geplant wird, wenn die Suchradien seit dem letzten Plan um RADIUS_STEP gewachsen sind (ab MIN_RADIUS Yards)
local MIN_RADIUS, RADIUS_STEP = 100, 1.25

-- Liste für options.walks aus einem laufenden oder fertigen FindMany (wie SPF JourneySearch "walks"):
-- erreichte Orte mit ihren gelaufenen Yards, unerreichbare ohne Kante (cost = false), noch offene mit einer
-- unteren Schranke (Suchradius bzw. Luftlinie, estimated). Eine fehlgeschlagene Suche (Endpunkt nicht auf
-- der Gehkarte) liefert nichts: dort bleiben die Schätzungen des Planers. reverse: Wege vom Ort zum Endpunkt.
local function BatchWalks(list, entry)
	if not entry or entry.failed then return end
	local job, point, reverse = entry.job, entry.point, entry.reverse
	local radius = entry.done and math.huge or (job.radius or 0)
	for i, target in ipairs(entry.targets) do
		local from, to = reverse and target or point, reverse and point or target
		local cost, estimated = job.costs[i], nil
		if cost == nil then
			if radius == math.huge then
				cost = false
			else
				cost, estimated = math.max(radius, ns.Path.LowerBound(point.map, from, to)), true
			end
		end
		list[#list + 1] = { from = from, to = to, cost = cost, estimated = estimated }
	end
end

--[[
	request = {
		build = function() -> options     Planner-Optionen (from, to, now, ...), bei jedem Plan frisch
		publish = function(plan, stage)   stage "estimate" oder "final"; plan nil = keine Route
	}
	Liefert einen Griff für WalkSearch.Cancel. handle.timing = { frames, cpu, began, estimate, final }.
]]
function WalkSearch.Start(request)
	local Path = ns.Path
	local handle = { jobs = {}, timing = {} }
	local timing = handle.timing
	timing.began = Path.clock()
	local work0 = { frames = Path.work.frames, cpu = Path.work.cpu }

	local function alive()
		return not handle.cancelled
	end

	local run
	-- Startet Wegesuchen und wartet, bis alle fertig sind (Path.Wait gibt die Zeitscheibe ab).
	local pending = 0
	local function finished(job)
		handle.jobs[job] = nil
		pending = pending - 1
		if pending == 0 and alive() then
			Path.Resume(run)
		end
	end
	local function track(job)
		handle.jobs[job] = true
		pending = pending + 1
		return job
	end
	local function wait()
		if pending > 0 then
			Path.Wait()
		end
		return alive()
	end

	local function work(job)
		-- 1. Schätzplan
		local options = request.build()
		local estimate = ns.Planner.Plan(options, job)
		if not alive() then return end
		if estimate then
			AttachPoints(estimate, options.routes)
			estimate.provisional, estimate.now = true, options.now
		end
		timing.estimate = Path.clock() - timing.began
		if not estimate then
			handle.finished = true
			request.publish(nil, "final")
			return
		end
		request.publish(estimate, "estimate")
		-- Die Schätzung soll sichtbar sein, bevor die Gehkarten (einmalig) laden: Frame beenden.
		coroutine.yield("load")
		if not alive() then return end

		-- 2. Gehkarten
		local from, to = options.from, options.to
		local navOK = ns.Nav.Ensure()
		if not alive() then return end
		local fromData = navOK and Path.HasData(from.map)
		local toData = navOK and Path.HasData(to.map)
		local plan = estimate
		-- Ziel ohne Höhe in einer Höhle o. Ä.: Stockwerk wählen (WalkSearch.FloorFor). Die Höhe bleibt am
		-- Ziel (options.to ist das Ziel des Navis), spätere Pläne und Neusuchen nutzen sie mit.
		if toData and to.prefer == "below" and to.z == nil and not to.floorChecked then
			to.floorChecked = true
			to.z = WalkSearch.FloorFor(to)
		end

		-- 3./4. Wege vom Standort und zum Ziel messen und dabei planen, bis der Plan bewiesen ist
		if fromData or toData then
			local places = ns.Planner.Places(options)
			local startTargets, startMass = Targets(from, places, options.landmasses)
			if to.map == from.map and ns.Planner.Landmass(to, options.landmasses or {}) == startMass then
				startTargets[#startTargets + 1] = to
			end
			local goalTargets = Targets(to, places, options.landmasses)
			-- Jede Meldung einer Suche (Zeitscheibe fertig oder Suche fertig) weckt diesen Job.
			local signal = false
			local function wake()
				signal = true
				if alive() then Path.Resume(run) end
			end
			local function batch(point, targets, reverse)
				local entry = { point = point, targets = targets, reverse = reverse }
				entry.job = Path.FindMany(point.map, point, targets, function(_, reason, done)
					handle.jobs[done] = nil
					entry.done, entry.failed = true, reason ~= nil
					wake()
				end, false, reverse, wake)
				handle.jobs[entry.job] = true
				return entry
			end
			local startBatch = fromData and #startTargets > 0 and batch(from, startTargets, false) or nil
			local goalBatch = toData and #goalTargets > 0 and batch(to, goalTargets, true) or nil
			local function open(entry)
				return entry ~= nil and not entry.done
			end
			local lastRadius = 0
			while open(startBatch) or open(goalBatch) do
				if not signal then
					Path.Wait()
				end
				if not alive() then return end
				signal = false
				local radius = math.max(open(startBatch) and startBatch.job.radius or 0,
					open(goalBatch) and goalBatch.job.radius or 0)
				local still = open(startBatch) or open(goalBatch)
				-- Neu planen, wenn eine Suche fertig ist oder die Suchradien um ein Viertel gewachsen sind
				if not still or radius >= math.max(MIN_RADIUS, lastRadius * RADIUS_STEP) then
					lastRadius = radius
					local walks = {}
					BatchWalks(walks, startBatch)
					BatchWalks(walks, goalBatch)
					options = request.build()
					options.from, options.to = from, to -- gleiche Punkte wie die gemessenen Wege
					options.walks = walks
					local measured = #walks > 0 and ns.Planner.Plan(options, job)
					if not alive() then return end
					if measured then
						plan = measured
						plan.walksMeasured, plan.now = true, options.now
						-- Bewiesen, wenn kein Fußweg vom Standort bzw. zum Ziel des Plans nur geschätzt ist (dann
						-- kann kein noch offener Ort mehr helfen) oder die zuständige Suche nichts mehr liefert.
						local needStart, needGoal = false, false
						for _, walk in ipairs(plan.pendingWalks or {}) do
							if walk.from.kind == "start" then
								needStart = true
							else
								needGoal = true
							end
						end
						if not ((needStart and open(startBatch)) or (needGoal and open(goalBatch))) then
							break
						end
					end
				end
			end
			for _, entry in ipairs({ startBatch or false, goalBatch or false }) do
				if entry and not entry.done then
					handle.jobs[entry.job] = nil
					Path.Cancel(entry.job)
				end
			end
			handle.startFailed = startBatch and startBatch.failed or nil
			handle.goalFailed = goalBatch and goalBatch.failed or nil
		end

		-- 5. Geometrie der Fußwege
		if plan ~= estimate then
			AttachPoints(plan, options.routes)
		end
		plan.provisional = nil
		if navOK then
			for _, leg in ipairs(plan.legs) do
				if leg.mode == "walk" and leg.from.map == leg.to.map and Path.HasData(leg.from.map) then
					track(Path.Find(leg.from.map, leg.from, leg.to, function(points, cost, done)
						if points and #points >= 2 then
							leg.points, leg.measured = points, true
							leg.walkCost, leg.wetYards = cost, points.wet
						else
							leg.walkError = cost
						end
						finished(done)
					end, false, nil, true))
				end
			end
			if not wait() then return end
		end
		timing.final = Path.clock() - timing.began
		-- Frames mit Wegearbeit und deren CPU-Zeit (ms) für diese Suche (alle Path-Jobs zusammen)
		timing.frames, timing.cpu = Path.work.frames - work0.frames, Path.work.cpu - work0.cpu
		handle.finished = true
		request.publish(plan, "final")
	end

	-- Bricht die Arbeit mit einem Lua-Fehler ab (PathJobs meldet ihn), gilt die letzte Veröffentlichung.
	run = Path.Run(work, function(_, reason)
		if reason == "error" and alive() and not handle.finished then
			handle.finished = true
			request.publish(nil, "error")
		end
	end)
	handle.run = run
	return handle
end

function WalkSearch.Cancel(handle)
	if not handle or handle.cancelled then return end
	handle.cancelled = true
	local Path = ns.Path
	for job in pairs(handle.jobs) do
		Path.Cancel(job)
	end
	handle.jobs = {}
	if handle.run and not handle.run.done then
		Path.Cancel(handle.run)
	end
end

-- Neuer Weg für einen Fußweg ab "here" (Abweichung vom Weg): callback(points, cost) oder callback(nil, Grund).
-- Liefert einen Griff für WalkSearch.Cancel.
function WalkSearch.Reroute(here, to, callback)
	local Path = ns.Path
	local handle = { jobs = {} }
	if not (ns.NavData and Path.HasData(here.map)) or here.map ~= to.map then
		callback(nil, "nodata")
		return handle
	end
	local job = Path.Find(here.map, here, to, function(points, cost, done)
		handle.jobs[done] = nil
		if not handle.cancelled then
			callback(points, cost)
		end
	end, false, nil, true)
	handle.jobs[job] = true
	return handle
end
