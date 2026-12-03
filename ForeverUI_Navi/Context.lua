-- Forever UI Navi: Eingaben eines Plans (Daten, Charakter, Einstellungen, Geschwindigkeitsprofil)
-- Based on Shortest Path Forever, Core/PlanContext.lua (v1.43.14, commit
-- 474b25427c1680b66cd42f9a3877ca13477da871), https://github.com/cjber/shortest-path-forever
-- Copyright (C) 2026 Cillian Berragan
-- Modified for Forever UI (2026).
--
-- This program is free software: you can redistribute it and/or modify it under the terms of the GNU General
-- Public License as published by the Free Software Foundation, either version 3 of the License, or (at your
-- option) any later version. This program is distributed in the hope that it will be useful, but WITHOUT ANY
-- WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
-- GNU General Public License for more details (LICENSE in the root of Forever UI).
--
-- Änderungen: Laufgeschwindigkeit kommt aus dem Profil (Profile.lua) statt aus GetUnitSpeed; Einstellungen
-- Ruhestein, Teleports und "kostenpflichtige Flüge meiden"; ohne Fahrplan-Beobachtung (Abfahrten werden mit
-- der halben Periode geschätzt), ohne Gruppenportale, Gefahrenmodell und gemessene Flugzeiten.

local _, ns = ...

local Context = {}
ns.Context = Context

-- Geschätzte Fußwege (Luftlinie vom Standort bzw. zum Ziel) sind in Wirklichkeit länger
Context.ESTIMATE_FACTOR = 1.3

local EMPTY = {}
-- Gleichbleibende Tabellen, damit der Planer seine Topologie zwischen zwei Plänen wiederverwendet
local routeSource, routeFaction, unguarded
local cache = {}

-- Aufzüge mit Wachen der anderen Fraktion bleiben außen vor (wie bei SPF)
local function Routes(data, faction)
	if routeSource ~= data.Routes or routeFaction ~= faction then
		routeSource, routeFaction, unguarded = data.Routes, faction, {}
		local excluded = false
		for id, route in pairs(data.Routes or EMPTY) do
			if not route.guardedFaction or route.guardedFaction == faction then
				unguarded[id] = route
			else
				excluded = true
			end
		end
		if not excluded then
			unguarded = data.Routes
		end
	end
	return unguarded
end

function Context.Now()
	return GetTime() * 1000
end

-- Optionen für Planner.Plan. built = Ergebnis von Profile:Current(); settings = db.profile; char = db.char
function Context.Options(data, from, to, built, settings, char)
	local now = Context.Now()
	local faction = UnitFactionGroup("player")
	local teleports, ready = ns.Transit:UsableTeleports(now, data, settings, char)
	local flights = not settings.avoidFlights
	local options = {
		class = select(2, UnitClass("player")),
		from = from,
		to = to,
		now = now,
		faction = faction,
		otherFaction = false,
		taxiKnown = char.taxi or EMPTY,
		docks = data.Docks,
		routes = Routes(data, faction),
		taxiNodes = flights and data.TaxiNodes or EMPTY,
		taxiPaths = flights and data.TaxiPaths or EMPTY,
		portals = data.Portals,
		teleports = teleports,
		teleportReady = ready,
		landmasses = data.Landmasses,
		baked = data.Walks,
		estimateFactor = Context.ESTIMATE_FACTOR,
		-- Fußwege (gebackene Walks und die auf den Gehkarten gemessenen, Router/WalkSearch.lua) kennen nur
		-- gelaufene Yards, Wasser mit dem Schwimmfaktor der Gehkarte gewichtet; drinnen/draußen unterscheiden die
		-- Daten nicht: alle Fußwege gelten als "outdoor" (terrainOf bleibt leer).
		terrainOf = nil,
		cache = cache,
	}
	return ns.Profile.PlannerOptions(built, options)
end
