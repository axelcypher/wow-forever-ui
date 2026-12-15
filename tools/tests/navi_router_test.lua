-- Offline-Test für das Navi: Geschwindigkeitsprofil (ForeverUI_Navi/Profile.lua) und Planer
-- (ForeverUI_Navi/Router/Planner.lua) ohne Spiel. Aus dem Repo-Wurzelordner mit einem beliebigen
-- Lua-Interpreter (5.1 bis 5.4) starten:
--
--   lua tools/tests/navi_router_test.lua
--
-- Zwei künstliche Routen vom Start S zum Ziel G auf derselben Karte:
--   A: 100 Yards zum Flugmeister, Flug 219 s (+3 s Ansprechen), 100 Yards zum Ziel
--   B: 3000 Yards zu Fuß bzw. geritten
-- Zu Fuß, mit Gepard und mit 60 % ist A schneller, mit 100 % B. Der Planer muss je nach Profil
-- umschalten. Bricht mit einem Fehler ab, wenn nicht.

local ns = {}
for _, file in ipairs({
	"ForeverUI_Navi/Router/Model.lua",
	"ForeverUI_Navi/Router/Savings.lua",
	"ForeverUI_Navi/Router/PlanBounds.lua",
	"ForeverUI_Navi/Router/Planner.lua",
	"ForeverUI_Navi/Profile.lua",
}) do
	local chunk = assert(loadfile(file))
	chunk("ForeverUI_Navi", ns)
end
local Planner, Profile = ns.Planner, ns.Profile

local function Options(built)
	local options = {
		from = { map = 0, x = 0, y = 0 },
		to = { map = 0, x = 3000, y = 0, label = "G" },
		now = 0,
		faction = "Alliance",
		class = "HUNTER",
		taxiNodes = {
			[1] = { map = 0, x = 100, y = 0, name = "Flugmeister West" },
			[2] = { map = 0, x = 2900, y = 0, name = "Flugmeister Ost" },
		},
		taxiPaths = { { from = 1, to = 2, seconds = 219 } },
		taxiKnown = { [1] = true, [2] = true },
		estimateFactor = 1,
	}
	return Profile.PlannerOptions(built, options)
end

local function Route(plan)
	for _, leg in ipairs(plan.legs) do
		if leg.mode == "flight" then return "A" end
	end
	return "B"
end

local function Describe(plan)
	local parts = {}
	for _, leg in ipairs(plan.legs) do
		parts[#parts + 1] = ("%s %.1fs"):format(leg.mode, (leg.arrive - leg.depart) / 1000)
	end
	return table.concat(parts, ", ")
end

local cases = {
	{ name = "zu Fuss", abilities = {}, expect = "A" },
	{ name = "Gepard (Jaeger ohne Reiten)", abilities = { cheetah = true }, expect = "A" },
	{ name = "Gepard abgeschaltet", abilities = { cheetah = true }, settings = { countCheetah = false }, expect = "A" },
	{ name = "Reiten 60 %", abilities = { riding = 60, mount = true }, expect = "A" },
	{ name = "Reiten 100 %", abilities = { riding = 100, mount = true }, expect = "B" },
	{ name = "Reiten 100 %, Ueberschreibung 60 %", abilities = { riding = 100, mount = true },
		settings = { override = "mount60" }, expect = "A" },
	{ name = "zu Fuss, Ueberschreibung 100 %", abilities = {}, settings = { override = "mount100" }, expect = "B" },
	{ name = "Reiten 100 % ohne Reittier", abilities = { riding = 100, mount = false }, expect = "A" },
	{ name = "Reiten 100 %, schon aufgesessen", abilities = { riding = 100, mount = true }, active = "mount100",
		expect = "B" },
}

local failed = 0
for _, case in ipairs(cases) do
	local built = Profile.Build({ abilities = case.abilities, settings = case.settings, active = case.active })
	local plan = assert(Planner.Plan(Options(built)), "kein Plan für " .. case.name)
	local route = Route(plan)
	local ok = route == case.expect
	if not ok then failed = failed + 1 end
	print(("%s  %-38s draussen %-9s %5.2f yd/s  Aufsitzen %4.1fs  -> Route %s in %6.1fs  [%s]"):format(
		ok and "ok  " or "FAIL", case.name, built.outdoorKind, built.outdoor, built.mountUp / 1000,
		route, plan.arrive / 1000, Describe(plan)))
end

-- Profil: Kalibrierung ersetzt Nennwerte nur, wenn sie plausibel ist
local calibrated = Profile.Build({ abilities = { riding = 100, mount = true }, calibration = { mount100 = 15.4 } })
assert(math.abs(calibrated.outdoor - 15.4) < 1e-9, "Kalibrierung (Sporen) nicht übernommen")
local implausible = Profile.Build({ abilities = { riding = 100, mount = true }, calibration = { mount100 = 3 } })
assert(math.abs(implausible.outdoor - 14) < 1e-9, "unplausible Kalibrierung übernommen")
-- Reisegestalt nur draußen, Geisterwolf auch drinnen, Wassergestalt im Wasser
local druid = Profile.Build({ abilities = { travel = true, aquatic = true } })
assert(druid.outdoorKind == "travel" and druid.indoorKind == "foot" and druid.swimKind == "aquatic", "Druide")
local shaman = Profile.Build({ abilities = { ghostwolf = true } })
assert(shaman.outdoorKind == "ghostwolf" and shaman.indoorKind == "ghostwolf", "Schamane")

-- Planer: Geländeart je Kante. Ist der direkte Weg "drinnen", gilt dort nur Laufen.
local built = Profile.Build({ abilities = { riding = 100, mount = true } })
local options = Options(built)
options.terrainOf = function(a, b)
	if (a.kind == "start" and b.kind == "goal") or (a.kind == "goal" and b.kind == "start") then
		return "indoor"
	end
	return "outdoor"
end
local plan = assert(Planner.Plan(options))
assert(Route(plan) == "A", "drinnen gilt die Reitgeschwindigkeit nicht")
print("ok    Gelaendeart je Kante (direkter Weg drinnen -> Route A)")

-- Echte Daten (ForeverUI_Navi_Data): Stormwind -> Darnassus als Allianz, alle Allianz-Flugpunkte bekannt.
-- Erwartet: eine Route über Kontinente mit Schiff; mit 100 % schneller als zu Fuß.
local D = {}
for _, name in ipairs({ "Routes", "Transports", "Taxi", "Portals", "Teleports", "Zones", "Walks" }) do
	assert(loadfile("ForeverUI_Navi_Data/Data/" .. name .. ".lua"))("ForeverUI_Navi_Data", D)
end
local known = {}
for id, node in pairs(D.TaxiNodes) do
	if node.faction ~= "Horde" and not node.class then known[id] = true end
end
local arrivals = {}
for _, abilities in ipairs({ {}, { riding = 100, mount = true } }) do
	local profile = Profile.Build({ abilities = abilities })
	local realOptions = Profile.PlannerOptions(profile, {
		from = { map = 0, x = -8833, y = 479 },
		to = { map = 1, x = 9947, y = 2630, label = "Darnassus" },
		now = 0, faction = "Alliance", class = "WARRIOR", otherFaction = false,
		docks = D.Docks, routes = D.Routes, taxiNodes = D.TaxiNodes, taxiPaths = D.TaxiPaths, taxiKnown = known,
		portals = D.Portals, landmasses = D.Landmasses, baked = D.Walks, estimateFactor = 1.3,
	})
	local realPlan = assert(Planner.Plan(realOptions), "keine Route Stormwind -> Darnassus")
	local modes = {}
	for _, leg in ipairs(realPlan.legs) do modes[#modes + 1] = leg.mode end
	assert(table.concat(modes, " "):find("boat"), "Route ohne Schiff: " .. table.concat(modes, " "))
	arrivals[#arrivals + 1] = realPlan.arrive
	print(("ok    echte Daten, %-9s Stormwind -> Darnassus in %5.0fs: %s"):format(profile.outdoorKind,
		realPlan.arrive / 1000, table.concat(modes, ", ")))
end
assert(arrivals[2] < arrivals[1], "mit 100 % nicht schneller als zu Fuss")

-- ===== Folgen einer Route (ForeverUI_Navi/Guide.lua) ======================================
assert(loadfile("ForeverUI_Navi/Guide.lua"))("ForeverUI_Navi", ns)
local Guide = ns.Guide
do
	local A, B, D = { map = 0, x = 0, y = 0 }, { map = 0, x = 100, y = 0 }, { map = 1, x = 500, y = 500 }
	local legs = {
		{ mode = "walk", from = A, to = B, measured = true, points = { A, { map = 0, x = 50, y = 0 }, B } },
		{ mode = "boat", from = B, to = D, points = { B, D } },
		{ mode = "walk", from = D, to = { map = 1, x = 600, y = 500 }, measured = true,
			points = { D, { map = 1, x = 600, y = 500 } } },
	}
	local goal = legs[3].to
	-- Fortschritt: am Start bleibt Abschnitt 1, am Anleger Abschnitt 2, nach der Fahrt Abschnitt 3, am Ziel Ankunft
	assert(Guide.Advance(legs, 1, { map = 0, x = 10, y = 0 }, goal) == 1, "Start")
	assert(Guide.Advance(legs, 1, { map = 0, x = 95, y = 5 }, goal) == 2, "Anleger erreicht")
	assert(Guide.Advance(legs, 2, { map = 1, x = 520, y = 510 }, goal) == 3, "Fahrt zu Ende")
	local _, arrived = Guide.Advance(legs, 3, { map = 1, x = 590, y = 500 }, goal)
	assert(arrived, "Ankunft")
	-- Nächster Wegpunkt: der nächste Knick des Fußwegs; beim Schiff erst der Anleger, dort das Ziel der Fahrt
	local point, kind, index = Guide.NextWaypoint(legs, 1, { map = 0, x = 10, y = 3 })
	assert(kind == "walk" and index == 2 and point.x == 50, "Wegpunkt auf dem Fußweg")
	point = Guide.NextWaypoint(legs, 1, { map = 0, x = 47, y = 0 })
	assert(point == B, "nahen Wegpunkt überspringen")
	point, kind = Guide.NextWaypoint(legs, 2, { map = 0, x = 0, y = 0 })
	assert(point == B and kind == "board", "zum Einstieg")
	point, kind = Guide.NextWaypoint(legs, 2, { map = 0, x = 98, y = 0 })
	assert(point == D and kind == "ride", "an Bord")
	-- Abweichung: Abstand zum Fußweg, andere Karte unendlich
	assert(math.abs(Guide.Deviation(legs, 1, { map = 0, x = 50, y = 30 }) - 30) < 1e-9, "Abweichung")
	assert(Guide.Deviation(legs, 1, { map = 1, x = 50, y = 30 }) == math.huge, "andere Karte")
	assert(Guide.Deviation(legs, 2, { map = 0, x = 50, y = 30 }) == nil, "Fahrt hat keine Abweichung")
	print("ok    Folgen: Fortschritt, nächster Wegpunkt, Abweichung")
end

-- ===== Globaler Name der Gehkarten (ForeverUI_Navi_Nav/Begin.lua, Register.lua) ==============
assert(loadfile("ForeverUI_Navi/NavData.lua"))("ForeverUI_Navi", ns)
local function LoadNavAddon(files)
	local navNS = {}
	assert(loadfile("ForeverUI_Navi_Nav/Begin.lua"))("ForeverUI_Navi_Nav", navNS)
	for _, file in ipairs(files) do
		file(navNS)
	end
	local received
	ForeverUI = { Navi = { RegisterNav = function(_, maps)
		received = maps
		return ns.Nav.Accept(maps)
	end } }
	assert(loadfile("ForeverUI_Navi_Nav/Register.lua"))("ForeverUI_Navi_Nav", navNS)
	ForeverUI = nil
	return received
end
C_EncodingUtil = dofile("tools/tests/lib/encoding.lua")
Enum = { CompressionMethod = { Zlib = 1 } }
do
	-- Ohne SPF: danach gibt es den globalen Namen nicht
	ShortestPathForeverPathData = nil
	local maps = LoadNavAddon({ function()
		ShortestPathForeverPathData = ShortestPathForeverPathData or {}
		ShortestPathForeverPathData[7] = { cells = 4, packed = { graph = { {} } }, counts = { graph = 1 } }
	end })
	assert(ShortestPathForeverPathData == nil, "globaler Name ohne SPF nicht entfernt")
	assert(maps and maps[7] and ns.Nav.HasMap(7), "Karten nicht übergeben")
	-- Mit SPF: dessen Tabelle bleibt dieselbe und unverändert
	local spf = { [0] = { spf = true } }
	ShortestPathForeverPathData = spf
	ns.NavData = nil
	maps = LoadNavAddon({ function()
		ShortestPathForeverPathData = ShortestPathForeverPathData or {}
		ShortestPathForeverPathData[0] = { cells = 4, packed = { graph = {} }, counts = { graph = 1 } }
	end })
	assert(ShortestPathForeverPathData == spf and spf[0].spf and not spf[0].cells, "SPF-Tabelle verändert")
	assert(maps ~= spf and maps[0].cells == 4, "eigene Tabelle fehlt")
	-- Unvollständige Karte (Zähler passen nicht) wird verworfen
	assert(not ns.Nav.HasMap(0), "unvollständige Karte angenommen")
	ShortestPathForeverPathData = nil
	ns.NavData = nil
	print("ok    Gehkarten: globaler Name wiederhergestellt (mit und ohne SPF), unvollständige Karte verworfen")
end

-- ===== Wege-Router auf echten Gehkarten (Östliche Königreiche, Ausschnitt Elwynn) =========
-- Braucht ForeverUI_Navi_Nav/Nav (tools/fetch-libs.sh nav). Entpackt wird hier in reinem Lua
-- (tools/tests/lib/encoding.lua), deshalb dauert dieser Teil einige Sekunden.
if not loadfile("ForeverUI_Navi_Nav/Nav/Nav0.lua") then
	print("--    Wege-Router übersprungen: Gehkarten fehlen (tools/fetch-libs.sh nav)")
else
	for _, file in ipairs({ "ForeverUI_Navi/Router/LegPoints.lua", "ForeverUI_Navi/Router/PathCeiling.lua",
		"ForeverUI_Navi/Router/PathGrid.lua",
		"ForeverUI_Navi/Router/Path.lua", "ForeverUI_Navi/Router/PathJobs.lua",
		"ForeverUI_Navi/Router/WalkSearch.lua" }) do
		assert(loadfile(file))("ForeverUI_Navi", ns)
	end
	local Path, WalkSearch = ns.Path, ns.WalkSearch
	local spf = { spf = true }
	ShortestPathForeverPathData = spf
	local files = { function(navNS)
		assert(loadfile("ForeverUI_Navi_Nav/Nav/Nav0.lua"))("ForeverUI_Navi_Nav", navNS)
	end }
	for i = 1, 99 do
		local chunk = loadfile("ForeverUI_Navi_Nav/Nav/Nav0_" .. i .. ".lua")
		if not chunk then break end
		files[#files + 1] = function(navNS) chunk("ForeverUI_Navi_Nav", navNS) end
	end
	LoadNavAddon(files)
	assert(ShortestPathForeverPathData == spf, "SPF-Tabelle nach dem Laden nicht wiederhergestellt")
	assert(ns.Nav.HasMap(0) and Path.HasData(0) and not Path.HasData(1), "Karte 0 nicht angenommen")
	ShortestPathForeverPathData = nil

	-- Ein Weg: Handelsdistrikt Sturmwind -> Goldhain
	local tradeDistrict = { map = 0, x = -8833, y = 479 }
	local goldshire = { map = 0, x = -9464, y = 62, label = "Goldhain" }
	local straight = math.sqrt((tradeDistrict.x - goldshire.x) ^ 2 + (tradeDistrict.y - goldshire.y) ^ 2)
	local points, cost = Path.FindSync(0, tradeDistrict, goldshire)
	assert(points and #points >= 3, "kein Weg Sturmwind -> Goldhain")
	assert(cost > straight and cost < straight * 2, "Weglänge unplausibel: " .. tostring(cost))
	assert(points[1].x == tradeDistrict.x and points[#points].x == goldshire.x, "Wegpunkte ohne Endpunkte")
	print(("ok    Wege-Router: Sturmwind -> Goldhain %.0f yd gelaufen (Luftlinie %.0f), %d Wegpunkte, %.0f yd im Wasser")
		:format(cost, straight, #points, points.wet or 0))

	-- Zeitscheiben: Path.after sammelt die Frames, die der Test nacheinander abarbeitet
	local frameQueue, longest = {}, 0
	Path.after = function(fn, seconds)
		if not seconds then frameQueue[#frameQueue + 1] = fn end
	end
	geterrorhandler = function() return function(message) error(message, 0) end end
	-- Zeit im Entpacken (im Spiel macht das der Client in C) zählt nicht zur Zeitscheibe des Routers
	local unpacking = 0
	local decode, decompress = C_EncodingUtil.DecodeBase64, C_EncodingUtil.DecompressString
	C_EncodingUtil = {
		DecodeBase64 = function(text)
			local began = Path.clock()
			local result = decode(text)
			unpacking = unpacking + Path.clock() - began
			return result
		end,
		DecompressString = function(data)
			local began = Path.clock()
			local result = decompress(data)
			unpacking = unpacking + Path.clock() - began
			return result
		end,
	}
	local function Pump()
		local count = 0
		while #frameQueue > 0 do
			local began = Path.clock()
			unpacking = 0
			table.remove(frameQueue, 1)()
			longest = math.max(longest, Path.clock() - began - unpacking)
			count = count + 1
			assert(count < 100000, "Wegesuche endet nicht")
		end
		return count
	end

	-- Asynchrone Route mit echten Fußwegen. Erwartet: zuerst eine Schätzung (gerade Fußwege, Luftlinie x 1,3),
	-- dann die gemessene Route mit Wegpunkten je Fußweg; der direkte Fußweg kostet genau den gelaufenen Weg.
	local function SearchRoute(taxi)
		local published = {}
		local built = Profile.Build({ abilities = {} })
		local handle = WalkSearch.Start({
			build = function()
				return Profile.PlannerOptions(built, {
					from = tradeDistrict, to = goldshire, now = 0, faction = "Alliance", class = "WARRIOR",
					taxiNodes = taxi and taxi.nodes or {}, taxiPaths = taxi and taxi.paths or {},
					taxiKnown = { [1] = true, [2] = true }, estimateFactor = 1.3,
				})
			end,
			publish = function(found, stage)
				published[#published + 1] = { plan = found, stage = stage }
			end,
		})
		return published, handle, Pump()
	end
	local published, handle, frames = SearchRoute()
	assert(#published == 2 and published[1].stage == "estimate" and published[2].stage == "final",
		"Veröffentlichungen")
	local estimate, final = published[1].plan, published[2].plan
	assert(estimate.provisional and not final.provisional and final.walksMeasured, "Schätzung/Messung")
	local walk = final.legs[1]
	assert(#final.legs == 1 and walk.mode == "walk" and walk.measured and #walk.points >= 3, "gemessener Fußweg")
	assert(math.abs(walk.yards - cost) < 1, ("gelaufene Yards %.1f statt %.1f"):format(walk.yards, cost))
	assert(math.abs(estimate.legs[1].yards - straight * 1.3) < 1, "Schätzung nicht Luftlinie x 1,3")
	print(("ok    Route asynchron: Schätzung %.0f yd -> gemessen %.0f yd, %d Wegpunkte, %d Frames, %.0f ms Wegearbeit")
		:format(estimate.legs[1].yards, walk.yards, #walk.points, frames, handle.timing.cpu or 0))

	-- Künstlicher Flug (10 s) von einem Flugmeister am Kanal nach Goldhain: zu Fuß hin, fliegen, zu Fuß weiter
	local taxi = {
		nodes = {
			[1] = { map = 0, x = -8840, y = 490, name = "Kanal" },
			[2] = { map = 0, x = -9450, y = 70, name = "Goldhain" },
		},
		paths = { { from = 1, to = 2, seconds = 10 } },
	}
	published, handle, frames = SearchRoute(taxi)
	final = published[#published].plan
	local modes = {}
	for _, leg in ipairs(final.legs) do
		modes[#modes + 1] = leg.mode
		assert(leg.points and #leg.points >= 2, "Abschnitt ohne Punkte: " .. leg.mode)
		if leg.mode == "walk" then
			assert(leg.measured, "Fußweg ohne Geometrie")
			local first, last = leg.points[1], leg.points[#leg.points]
			assert(first.x == leg.from.x and last.x == leg.to.x, "Fußweg-Punkte passen nicht zu den Enden")
		end
	end
	assert(table.concat(modes, " ") == "walk flight walk", "Route mit Flug erwartet: " .. table.concat(modes, " "))
	print(("ok    Route mit Flug: %s, %d Frames"):format(table.concat(modes, ", "), frames))
	print(("      längste Zeitscheibe ohne Entpacken %.1f ms (Budget %.1f ms; der Test-Interpreter ist langsamer als der Client)")
		:format(longest, Path.budget))

	-- Abbrechen: nach dem Abbruch wird nichts mehr veröffentlicht
	local late = 0
	local cancelled = WalkSearch.Start({
		build = function()
			return Profile.PlannerOptions(Profile.Build({}), { from = tradeDistrict, to = goldshire, now = 0,
				faction = "Alliance", class = "WARRIOR", estimateFactor = 1.3 })
		end,
		publish = function() late = late + 1 end,
	})
	WalkSearch.Cancel(cancelled)
	Pump()
	assert(late == 0, "nach Abbruch veröffentlicht")
	print("ok    Abbruch einer Wegesuche")
end

if failed > 0 then
	error(("%d Fall/Faelle fehlgeschlagen"):format(failed))
end
print("Alle Navi-Tests bestanden.")
