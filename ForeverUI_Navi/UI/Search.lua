local _, ns = ...
local Navi = ns.Navi
local Display = ns.Display
local FUI = _G.ForeverUI
local L = FUI.L

--[[
	Suchleiste auf der Weltkarte (ForeverUINaviSearch): Ort oder Quest eintippen, Vorschläge wählen,
	das Navi startet dorthin.

	Taint/Gamepad: eigener Frame unter UIParent (kein Kind der Weltkarte, kein Datenprovider, kein
	Pin), nur an die Ecke der Kartenfläche geheftet (WorldMapFrame:GetCanvasContainer, gelesen) und
	über HookScript OnShow/OnHide der Karte gezeigt bzw. verborgen. Schicht DIALOG, damit sie über der
	Karte (HIGH) liegt. Nichts davon ist geschützt; Ziele setzen geht auch im Kampf.

	Quellen (Index beim ersten Fokus nach jedem Öffnen der Karte gebaut, Datenaddon wird dafür geladen):
	- Karten des Clients: alle Zonen und Städte unter den Kontinenten (C_Map.GetMapChildrenInfo),
	  Unterkarten (Höhlen, Gebäude: Kartentyp Micro/Dungeon mit Lage auf der Zone,
	  C_Map.GetMapRectOnMap). Namen in der Sprache des Clients, dazu die englischen Namen der
	  klassischen Zonen (ZONE_EN unten), damit auch "Westfall" oder "Elwynn" auf deDE findet.
	- Navi-Daten (ForeverUI_Navi_Data): Flugmeister (eigene Fraktion und neutral, Name laut Flugkarte
	  des Charakters bzw. C_TaxiMap.GetTaxiNodesForMap, dazu der englische Name), Instanzeingänge
	  (Entrances, Name über GetRealZoneText und englisch; Schlachtzüge eigens markiert), Häfen und
	  Zeppelintürme (Anleger der Routen eigener Fraktion; Name = nächster Flugmeister im Umkreis,
	  sonst die Zone; dazu die Ziele der Route), Aufzüge, Portale und Durchgänge.
	- Quests aus dem Questlog (QuestTargets.lua): Titel, Stufe, Zone; Rechtsklick, der Knopf "+" am
	  Zeilenende oder Tab klappen die Ziele auf ("Kill 8 X", "Abgabe"); die beste Quest beim Tippen
	  ist schon aufgeklappt. Klick auf die Quest selbst: nächstes offenes Ziel bzw. die Abgabe.
	Ohne Text zeigt die Liste die Quests im Log.

	Abgleich: Kleinbuchstaben, Umlaute/Akzente gefaltet (ä = a = ae, ß = ss), Satzzeichen wie
	Leerzeichen. Punkte: gleicher Name, Anfang des Namens, Wortanfänge aller Suchwörter, Teilstring,
	ein Tippfehler (ab 4 Zeichen), Buchstaben in Reihenfolge (ab 3 Zeichen); Städte und Zonen etwas
	vorn. Höchstens MAX_ROWS Zeilen.

	Ziel einer Zone: der Flugmeister der eigenen Fraktion in dieser Zone (bekannte zuerst), weil dort
	ein Ort mit Weg ist; ohne Flugmeister die Mitte der Zonenkarte. Städte: Mitte der Stadtkarte
	(Unterstadt und Eisenschmiede mit prefer = "below", sie liegen unter der Erde). Unterkarten: Mitte
	ihrer Fläche auf der Zone, prefer = "below" (meist Höhlen). Flugmeister, Anleger und Portale: ihr
	Punkt mit Höhe; Instanzeingänge: ihr Punkt mit prefer = "below".

	Tasten: Hoch/Runter wählt, Eingabe startet, Tab klappt eine Quest auf/zu, Escape schließt.
]]

local Search = {}
ns.Search = Search

local FRAME_NAME = "ForeverUINaviSearch"
local BOX_WIDTH, BOX_HEIGHT = 180, 20
local LIST_WIDTH = 330
local ROW_HEIGHT = 18
local ICON_SIZE = 14
local MAX_ROWS = 12
local MAX_QUEST_ROWS = 6    -- Zeilen für den Abschnitt "Quests", wenn auch Orte passen
local PADDING = 6
local TYPE_WIDTH = 92
local BACKDROP_TEMPLATE = "TooltipBorderedFrameTemplate"

local RAIDS = { [249] = true, [309] = true, [409] = true, [469] = true, [509] = true, [531] = true, [533] = true }
local UNDERGROUND_CITIES = { [1455] = true, [1458] = true } -- Eisenschmiede, Unterstadt
local DOCK_NAME_RADIUS = 600 -- Yards: Anleger heißt wie der Flugmeister in diesem Umkreis

-- Englische Namen der klassischen Zonen und Städte (Navi-Daten, Zones.lua), für die Suche auf deDE
local ZONE_EN = {
	[1411] = "Durotar", [1412] = "Mulgore", [1413] = "The Barrens", [1416] = "Alterac Mountains",
	[1417] = "Arathi Highlands", [1418] = "Badlands", [1419] = "Blasted Lands", [1420] = "Tirisfal Glades",
	[1421] = "Silverpine Forest", [1422] = "Western Plaguelands", [1423] = "Eastern Plaguelands",
	[1424] = "Hillsbrad Foothills", [1425] = "The Hinterlands", [1426] = "Dun Morogh", [1427] = "Searing Gorge",
	[1428] = "Burning Steppes", [1429] = "Elwynn Forest", [1430] = "Deadwind Pass", [1431] = "Duskwood",
	[1432] = "Loch Modan", [1433] = "Redridge Mountains", [1434] = "Stranglethorn Vale",
	[1435] = "Swamp of Sorrows", [1436] = "Westfall", [1437] = "Wetlands", [1438] = "Teldrassil",
	[1439] = "Darkshore", [1440] = "Ashenvale", [1441] = "Thousand Needles", [1442] = "Stonetalon Mountains",
	[1443] = "Desolace", [1444] = "Feralas", [1445] = "Dustwallow Marsh", [1446] = "Tanaris", [1447] = "Azshara",
	[1448] = "Felwood", [1449] = "Un'Goro Crater", [1450] = "Moonglade", [1451] = "Silithus",
	[1452] = "Winterspring", [1453] = "Stormwind City", [1454] = "Orgrimmar", [1455] = "Ironforge",
	[1456] = "Thunder Bluff", [1457] = "Darnassus", [1458] = "Undercity", [2548] = "Riverglades",
}

local ICONS = {
	zone = { file = "Interface\\Icons\\INV_Misc_Map_01" },
	city = { atlas = "poi-town", file = "Interface\\Icons\\INV_Misc_Map_01" },
	subzone = { file = "Interface\\Icons\\INV_Misc_Map02" },
	flight = { file = "Interface\\Minimap\\Tracking\\FlightMaster" },
	dungeon = { atlas = "Dungeon", file = "Interface\\Icons\\INV_Misc_Key_04" },
	raid = { atlas = "Raid", file = "Interface\\Icons\\INV_Misc_Key_14" },
	boat = { file = "Interface\\Icons\\INV_Misc_Spyglass_02" },
	zeppelin = { file = "Interface\\Icons\\INV_Misc_Spyglass_02" },
	lift = { file = "Interface\\Icons\\INV_Gizmo_01" },
	tram = { file = "Interface\\Icons\\INV_Gizmo_01" },
	portal = { file = "Interface\\Icons\\Spell_Arcane_Blink" },
	quest = { atlas = "QuestNormal", file = "Interface\\GossipFrame\\AvailableQuestIcon" },
	questDone = { atlas = "QuestTurnin", file = "Interface\\GossipFrame\\ActiveQuestIcon" },
	turnin = { atlas = "QuestTurnin", file = "Interface\\GossipFrame\\ActiveQuestIcon" },
}

-- Vorrang je Art bei gleicher Trefferqualität
local KIND_BONUS = { city = 40, zone = 30, dungeon = 15, raid = 15, flight = 10, subzone = 5 }

-- Typbezeichnungen (Locale-Schlüssel)
local KIND_LABEL = {
	zone = "Zone", city = "City", subzone = "Subzone", flight = "Flight master", dungeon = "Dungeon",
	raid = "Raid", boat = "Harbour", zeppelin = "Zeppelin tower", lift = "Lift", tram = "Tram",
	portal = "Portal", quest = "Quest",
}

local function Accessible(value)
	if issecretvalue and issecretvalue(value) then return false end
	if canaccessvalue and not canaccessvalue(value) then return false end
	return true
end

local function TemplateExists(name)
	return C_XMLUtil ~= nil and C_XMLUtil.GetTemplateInfo ~= nil and C_XMLUtil.GetTemplateInfo(name) ~= nil
end

local function AtlasExists(atlas)
	if not (atlas and C_Texture and C_Texture.GetAtlasInfo) then return false end
	local ok, info = pcall(C_Texture.GetAtlasInfo, atlas)
	return ok and info ~= nil
end

local function SetIcon(texture, spec)
	if not spec then
		texture:Hide()
		return
	end
	if spec.atlas and AtlasExists(spec.atlas) then
		texture:SetAtlas(spec.atlas)
		texture:SetTexCoord(0, 1, 0, 1)
	else
		texture:SetTexture(spec.file)
		texture:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	end
	texture:Show()
end

-- ===== Abgleich ========================================================================

-- UTF-8-Zeichen mit Lead-Byte 0xC3 (Latin-1-Zusatz) -> Grundbuchstabe
local FOLD = {
	["ä"] = "a", ["Ä"] = "a", ["ö"] = "o", ["Ö"] = "o", ["ü"] = "u", ["Ü"] = "u", ["ß"] = "ss",
	["à"] = "a", ["á"] = "a", ["â"] = "a", ["ã"] = "a", ["å"] = "a", ["À"] = "a", ["Á"] = "a", ["Â"] = "a",
	["è"] = "e", ["é"] = "e", ["ê"] = "e", ["ë"] = "e", ["È"] = "e", ["É"] = "e", ["Ê"] = "e",
	["ì"] = "i", ["í"] = "i", ["î"] = "i", ["ï"] = "i",
	["ò"] = "o", ["ó"] = "o", ["ô"] = "o", ["õ"] = "o", ["Ó"] = "o", ["Ô"] = "o",
	["ù"] = "u", ["ú"] = "u", ["û"] = "u",
	["ç"] = "c", ["Ç"] = "c", ["ñ"] = "n", ["Ñ"] = "n",
}

-- Suchform: klein, gefaltet, "ae/oe/ue" wie "a/o/u" (auf beiden Seiten gleich, also harmlos),
-- Satzzeichen als Leerzeichen
local function Fold(text)
	if type(text) ~= "string" then return "" end
	text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	text = text:gsub("\195[\128-\191]", FOLD):lower()
	text = text:gsub("ae", "a"):gsub("oe", "o"):gsub("ue", "u")
	text = text:gsub("[%p%c%s]+", " "):gsub("^ ", ""):gsub(" $", "")
	return text
end
Search.Fold = Fold

local function Words(text)
	local list = {}
	for word in text:gmatch("%S+") do list[#list + 1] = word end
	return list
end

-- Höchstens ein Tippfehler (Einfügen, Löschen, Ersetzen) zwischen a und b?
local function OneEdit(a, b)
	local la, lb = #a, #b
	if math.abs(la - lb) > 1 then return false end
	if a == b then return true end
	local i, j, edits = 1, 1, 0
	while i <= la and j <= lb do
		if a:byte(i) ~= b:byte(j) then
			edits = edits + 1
			if edits > 1 then return false end
			if la > lb then
				i = i + 1
			elseif lb > la then
				j = j + 1
			else
				i, j = i + 1, j + 1
			end
		else
			i, j = i + 1, j + 1
		end
	end
	return edits + (la - i + 1) + (lb - j + 1) <= 1
end

-- Buchstaben der Suche in Reihenfolge im Schlüssel (erster an einem Wortanfang)? Liefert die Lücken oder nil.
local function Subsequence(key, query)
	local start = key:sub(1, 1) == query:sub(1, 1) and 1 or key:find(" " .. query:sub(1, 1), 1, true)
	if not start then return nil end
	if start > 1 then start = start + 1 end
	local position, gaps = start, 0
	for i = 2, #query do
		local char = query:sub(i, i)
		if char ~= " " then
			local found = key:find(char, position + 1, true)
			if not found then return nil end
			gaps = gaps + (found - position - 1)
			position = found
		end
	end
	return gaps
end

local function WordStart(key, word)
	return key:sub(1, #word) == word or key:find(" " .. word, 1, true) ~= nil
end

local function ScoreKey(key, query, words)
	if key == "" then return 0 end
	if key == query then return 1000 end
	if key:sub(1, #query) == query then return 900 - math.min(#key - #query, 100) end
	local all = true
	for _, word in ipairs(words) do
		if not WordStart(key, word) then
			all = false
			break
		end
	end
	if all then return 700 end
	if key:find(query, 1, true) then return 500 end
	if #query >= 4 then
		for word in key:gmatch("%S+") do
			if OneEdit(word:sub(1, #query), query) or OneEdit(word, query) then return 350 end
		end
	end
	if #query >= 3 then
		local gaps = Subsequence(key, query)
		if gaps and gaps <= #query * 2 then return math.max(100, 300 - gaps * 15) end
	end
	return 0
end

local function Score(keys, query, words)
	local best = 0
	for _, key in ipairs(keys) do
		local score = ScoreKey(key, query, words)
		if score > best then best = score end
	end
	return best
end
Search.Score = Score

-- ===== Index der Orte ===================================================================

local index = {}   -- Einträge { kind, name, alt, detail, keys, go = function() -> ok }
local dirty = true

local function MapName(uiMap)
	local info = uiMap and C_Map.GetMapInfo(uiMap)
	return info and info.name or nil
end

-- Zone eines Weltpunkts (uiMapID, Name) wie Navi:ZoneName
local function ZoneOf(map, x, y)
	local ok, uiMap, position = pcall(C_Map.GetMapPosFromWorldPos, map, CreateVector2D(x, y))
	if not (ok and uiMap) then return nil end
	local info = C_Map.GetMapInfo(uiMap)
	if info and info.mapType ~= Enum.UIMapType.Zone and position then
		local zone = C_Map.GetMapInfoAtPosition(uiMap, position:GetXY())
		if zone then info = zone end
	end
	local guard = 0
	while info and info.mapType and info.mapType > Enum.UIMapType.Zone and info.parentMapID ~= 0 and guard < 5 do
		info = C_Map.GetMapInfo(info.parentMapID)
		guard = guard + 1
	end
	if not info then return nil end
	return info.mapID, info.name
end

local function Add(entry)
	local keys = { Fold(entry.name) }
	if entry.alt and entry.alt ~= entry.name then keys[#keys + 1] = Fold(entry.alt) end
	if entry.extra then keys[#keys + 1] = Fold(entry.extra) end
	entry.keys = keys
	index[#index + 1] = entry
end

local function FactionOK(faction)
	return not faction or faction == UnitFactionGroup("player")
end

-- Oberste Karte (Azeroth o. Ä.) und ihre Kontinente
local function Continents()
	local uiMap = C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
	if not uiMap and C_Map.GetFallbackWorldMapID then uiMap = C_Map.GetFallbackWorldMapID() end
	local guard = 0
	while uiMap and guard < 12 do
		local info = C_Map.GetMapInfo(uiMap)
		if not info or info.parentMapID == 0 or info.mapType <= Enum.UIMapType.World then break end
		uiMap = info.parentMapID
		guard = guard + 1
	end
	local list, seen = {}, {}
	local children = uiMap and C_Map.GetMapChildrenInfo(uiMap, Enum.UIMapType.Continent, true) or {}
	for _, info in ipairs(children) do
		if not seen[info.mapID] then
			seen[info.mapID] = true
			list[#list + 1] = info.mapID
		end
	end
	for _, fallback in ipairs({ 1414, 1415 }) do
		if not seen[fallback] and C_Map.GetMapInfo(fallback) then
			seen[fallback] = true
			list[#list + 1] = fallback
		end
	end
	return list
end

-- Namen der Flugmeister laut Client (C_TaxiMap.GetTaxiNodesForMap, ohne Flugmeister in der Nähe)
local function ClientTaxiNames(continents)
	local names = {}
	if not (C_TaxiMap and C_TaxiMap.GetTaxiNodesForMap) then return names end
	for _, uiMap in ipairs(continents) do
		local ok, nodes = pcall(C_TaxiMap.GetTaxiNodesForMap, uiMap)
		if ok and type(nodes) == "table" then
			for _, node in ipairs(nodes) do
				if node.nodeID and type(node.name) == "string" and node.name ~= "" and Accessible(node.name) then
					names[node.nodeID] = node.name
				end
			end
		end
	end
	return names
end

local function First(name)
	return type(name) == "string" and (name:match("^([^,]+)") or name) or name
end

-- Ziel einer Zone (siehe Kopf): Flugmeister der Zone, sonst die Mitte
local function ZoneTarget(uiMap, label, taxiByZone, prefer)
	local nodes = taxiByZone[uiMap]
	if nodes and #nodes > 0 then
		local known = Navi.db and Navi.db.char.taxi or {}
		table.sort(nodes, function(a, b)
			local ka, kb = known[a.id] and 1 or 0, known[b.id] and 1 or 0
			if ka ~= kb then return ka > kb end
			return a.id < b.id
		end)
		local node = nodes[1]
		return function()
			return Navi:SetWorldDestination(node.map, node.x, node.y, label, { z = node.z, source = "search" })
		end, node.label
	end
	return function()
		return Navi:SetDestination(uiMap, 0.5, 0.5, label, { prefer = prefer, source = "search" })
	end, nil
end

function Search:BuildIndex()
	index = {}
	dirty = false
	local data = Navi:EnsureData()
	local faction = UnitFactionGroup("player")
	local class = select(2, UnitClass("player"))
	local continents = Continents()

	-- Flugmeister vorbereiten (für Zonenziele und eigene Einträge)
	local taxiByZone, taxiList = {}, {}
	if data and data.TaxiNodes then
		local clientNames = ClientTaxiNames(continents)
		local charNames = Navi.db and Navi.db.char.taxiNames or {}
		for id, node in pairs(data.TaxiNodes) do
			if FactionOK(node.faction) and (not node.class or node.class == class) then
				local name = charNames[id] or clientNames[id] or node.name
				local zone, zoneName = ZoneOf(node.map, node.x, node.y)
				local entry = { id = id, map = node.map, x = node.x, y = node.y, z = node.z, label = name,
					english = node.name, zone = zone, zoneName = zoneName }
				taxiList[#taxiList + 1] = entry
				if zone then
					taxiByZone[zone] = taxiByZone[zone] or {}
					table.insert(taxiByZone[zone], entry)
				end
			end
		end
	end

	-- Instanzeingänge (vorab, damit Unterkarten gleichen Namens entfallen)
	local entranceNames = {}
	local entrances = {}
	if data and data.Entrances then
		for instanceID, entrance in pairs(data.Entrances) do
			local localized
			if GetRealZoneText then
				local ok, text = pcall(GetRealZoneText, instanceID)
				if ok and type(text) == "string" and text ~= "" then localized = text end
			end
			local name = localized or entrance.name
			entranceNames[Fold(name)] = true
			entranceNames[Fold(entrance.name)] = true
			entrances[#entrances + 1] = { id = instanceID, entrance = entrance, name = name }
		end
	end

	-- Karten: Zonen, Städte, Unterkarten
	local seenMaps, seenSub = {}, {}
	for _, continent in ipairs(continents) do
		local children = C_Map.GetMapChildrenInfo(continent, nil, true) or {}
		for _, info in ipairs(children) do
			local uiMap = info.mapID
			if not seenMaps[uiMap] and info.name and info.name ~= "" then
				seenMaps[uiMap] = true
				local zoneData = data and data.Zones and data.Zones[uiMap]
				if info.mapType == Enum.UIMapType.Zone then
					local city = zoneData and zoneData.city ~= nil
					local prefer = UNDERGROUND_CITIES[uiMap] and "below" or nil
					local go, via
					if city then
						go = function()
							return Navi:SetDestination(uiMap, 0.5, 0.5, info.name, { prefer = prefer, source = "search" })
						end
					else
						go, via = ZoneTarget(uiMap, info.name, taxiByZone, prefer)
					end
					Add({
						kind = city and "city" or "zone",
						name = info.name,
						alt = ZONE_EN[uiMap],
						detail = via and L["via %s"]:format(First(via)) or MapName(info.parentMapID),
						go = go,
					})
				elseif (info.mapType == Enum.UIMapType.Micro or info.mapType == Enum.UIMapType.Dungeon)
					and info.parentMapID and info.parentMapID ~= 0 and not entranceNames[Fold(info.name)] then
					local parent = info.parentMapID
					local key = parent .. ":" .. Fold(info.name)
					local ok, minX, maxX, minY, maxY = pcall(C_Map.GetMapRectOnMap, uiMap, parent)
					if not seenSub[key] and ok and minX and maxX and maxY and minY and maxX > minX and maxY > minY then
						seenSub[key] = true
						local cx, cy = (minX + maxX) / 2, (minY + maxY) / 2
						Add({
							kind = "subzone",
							name = info.name,
							detail = MapName(parent),
							go = function()
								return Navi:SetDestination(parent, cx, cy, info.name, { prefer = "below", source = "search" })
							end,
						})
					end
				end
			end
		end
	end

	-- Flugmeister
	for _, node in ipairs(taxiList) do
		Add({
			kind = "flight",
			name = node.label,
			alt = node.english,
			detail = node.zoneName,
			known = Navi.db and Navi.db.char.taxi[node.id] or false,
			go = function()
				return Navi:SetWorldDestination(node.map, node.x, node.y, node.label, { z = node.z, source = "search" })
			end,
		})
	end

	-- Instanzeingänge
	for _, item in ipairs(entrances) do
		local entrance = item.entrance
		local zoneName = entrance.zones and MapName(entrance.zones[1])
		Add({
			kind = RAIDS[item.id] and "raid" or "dungeon",
			name = item.name,
			alt = entrance.name,
			detail = zoneName,
			go = function()
				return Navi:SetWorldDestination(entrance.map, entrance.x, entrance.y, item.name,
					{ z = entrance.z, prefer = "below", source = "search" })
			end,
		})
	end

	-- Anleger: Häfen, Zeppelintürme, Aufzüge, Tram
	if data and data.Routes and data.Docks then
		local kinds, partners = {}, {}
		for _, route in pairs(data.Routes) do
			if type(route) == "table" and route.stops and FactionOK(route.faction)
				and (not route.guardedFaction or route.guardedFaction == faction) then
				for _, stop in ipairs(route.stops) do
					kinds[stop.dock] = kinds[stop.dock] or route.kind
					partners[stop.dock] = partners[stop.dock] or {}
					for _, other in ipairs(route.stops) do
						if other.dock ~= stop.dock then table.insert(partners[stop.dock], other.dock) end
					end
				end
			end
		end
		local function Place(dock)
			local best, bestDistance
			for _, node in ipairs(taxiList) do
				if node.map == dock.map then
					local distance = math.sqrt((node.x - dock.x) ^ 2 + (node.y - dock.y) ^ 2)
					if distance <= DOCK_NAME_RADIUS and (not bestDistance or distance < bestDistance) then
						best, bestDistance = node, distance
					end
				end
			end
			if best then return First(best.label), First(best.english) end
			local _, zoneName = ZoneOf(dock.map, dock.x, dock.y)
			return zoneName or UNKNOWN, nil
		end
		for dockID, kind in pairs(kinds) do
			local dock = data.Docks[dockID]
			if dock then
				local name, alt, detail
				if dock.site then
					name = dock.name and ("%s (%s)"):format(dock.site, dock.name) or dock.site
				else
					name, alt = Place(dock)
					local targets = {}
					for _, other in ipairs(partners[dockID] or {}) do
						local otherDock = data.Docks[other]
						if otherDock then targets[#targets + 1] = (Place(otherDock)) end
					end
					detail = #targets > 0 and L["to %s"]:format(table.concat(targets, ", ")) or nil
				end
				local spot = dock.walk or dock
				Add({
					kind = kind,
					name = name,
					alt = alt,
					detail = detail,
					go = function()
						return Navi:SetWorldDestination(spot.map, spot.x, spot.y, name, { z = spot.z, source = "search" })
					end,
				})
			end
		end
	end

	-- Portale und Durchgänge
	if data and data.Portals then
		for _, portal in ipairs(data.Portals) do
			local from = portal.from
			if from and FactionOK(portal.faction) then
				local _, zoneName = ZoneOf(from.map, from.x, from.y)
				Add({
					kind = "portal",
					name = portal.name,
					detail = zoneName,
					go = function()
						return Navi:SetWorldDestination(from.map, from.x, from.y, portal.name, { z = from.z, source = "search" })
					end,
				})
			end
		end
	end
end

-- ===== Ergebnisse ========================================================================

local expanded = {} -- [questID] = true: Ziele aufgeklappt

-- Zeilen: { kind, name, detail, icon, go | questID, header, sub, finished }
local function QuestRows(quest, list, room)
	if room <= 0 then return end
	local level = quest.level and quest.level > 0 and ("[%d] "):format(quest.level) or ""
	list[#list + 1] = {
		kind = "quest",
		name = level .. quest.title,
		detail = quest.zone,
		icon = quest.complete and ICONS.questDone or ICONS.quest,
		questID = quest.questID,
		expandable = true,
		go = function() ns.QuestTargets:Navigate(quest.questID, nil) end,
	}
	if not expanded[quest.questID] then return end
	local QuestTargets = ns.QuestTargets
	for objectiveIndex, objective in ipairs(QuestTargets:Objectives(quest.questID)) do
		if #list >= room then return end
		list[#list + 1] = {
			kind = "objective",
			name = objective.text ~= "" and objective.text or L["Objective %d"]:format(objectiveIndex),
			sub = true,
			finished = objective.finished,
			go = function() QuestTargets:Navigate(quest.questID, objectiveIndex) end,
		}
	end
	if #list < room then
		list[#list + 1] = {
			kind = "turnin",
			name = L["Turn in"],
			sub = true,
			icon = ICONS.turnin,
			go = function() QuestTargets:Navigate(quest.questID, "turnin") end,
		}
	end
end

function Search:Results(text)
	local query = Fold(text)
	local rows = {}
	local quests = ns.QuestTargets and ns.QuestTargets:LogQuests() or {}
	if query == "" then
		-- Ohne Text: Quests im Log, die der aktuellen Zone zuerst
		local here = MapName(C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player"))
		table.sort(quests, function(a, b)
			local ha, hb = a.zone == here and 1 or 0, b.zone == here and 1 or 0
			if ha ~= hb then return ha > hb end
			if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) < (b.level or 0) end
			return a.title < b.title
		end)
		if #quests > 0 then rows[#rows + 1] = { header = L["Quests"] } end
		for _, quest in ipairs(quests) do
			if #rows >= MAX_ROWS then break end
			QuestRows(quest, rows, MAX_ROWS)
		end
		return rows
	end
	local words = Words(query)

	if dirty then self:BuildIndex() end
	local places = {}
	for _, entry in ipairs(index) do
		local score = Score(entry.keys, query, words)
		if score > 0 then
			places[#places + 1] = { entry = entry, score = score + (KIND_BONUS[entry.kind] or 0) + (entry.known and 5 or 0) }
		end
	end
	table.sort(places, function(a, b)
		if a.score ~= b.score then return a.score > b.score end
		return a.entry.name < b.entry.name
	end)

	local matched = {}
	for _, quest in ipairs(quests) do
		local score = Score({ Fold(quest.title) }, query, words)
		if score > 0 then matched[#matched + 1] = { quest = quest, score = score } end
	end
	table.sort(matched, function(a, b)
		if a.score ~= b.score then return a.score > b.score end
		return a.quest.title < b.quest.title
	end)
	-- Die beste Quest klappt beim Tippen von selbst auf
	if matched[1] and expanded[matched[1].quest.questID] == nil then
		expanded[matched[1].quest.questID] = true
	end

	-- Passen Orte und Quests, bekommen die Quests höchstens MAX_QUEST_ROWS Zeilen (mehr, wenn weniger Orte passen)
	local placeRoom = #matched > 0 and MAX_ROWS - MAX_QUEST_ROWS or MAX_ROWS
	for i = 1, math.min(#places, placeRoom) do
		local entry = places[i].entry
		rows[#rows + 1] = {
			kind = entry.kind,
			name = entry.name,
			detail = entry.detail,
			alt = entry.alt ~= entry.name and entry.alt or nil,
			icon = ICONS[entry.kind],
			go = function()
				if entry.go() then
					Navi:ShowNewRoute()
				else
					FUI:Print(L["No route can be planned to that spot."])
				end
			end,
		}
	end
	if #matched > 0 then
		rows[#rows + 1] = { header = L["Quests"] }
		for _, item in ipairs(matched) do
			if #rows >= MAX_ROWS then break end
			QuestRows(item.quest, rows, MAX_ROWS)
		end
	end
	return rows
end

-- ===== Frames ============================================================================

local holder, box, list
local rowFrames = {}
local rows = {}
local selected

local function HideList()
	if list then list:Hide() end
end
Search.HideList = HideList

local function Selectable(row)
	return row and not row.header
end

local function UpdateHighlight()
	for i, frame in ipairs(rowFrames) do
		frame.highlight:SetShown(frame:IsShown() and i == selected)
	end
end

local function Activate(row)
	if not (row and row.go) then return end
	box:ClearFocus()
	box:SetText("")
	HideList()
	row.go()
end

-- Ziele einer Quest auf-/zuklappen (Knopf, Rechtsklick oder Tab); ein Klick in die Liste kann dem Feld
-- den Fokus genommen haben, ohne Fokus schließt die Liste
local function ToggleExpand(row)
	if not (row and row.questID) then return end
	expanded[row.questID] = not expanded[row.questID]
	if not box:HasFocus() then box:SetFocus() end
	Search:Update()
end

local function RowTooltip(frame)
	local row = frame.row
	if not row or row.header then return end
	selected = frame.index
	UpdateHighlight()
	GameTooltip:SetOwner(frame, "ANCHOR_RIGHT")
	GameTooltip:SetText(row.name, 1, 0.82, 0, 1, true)
	if row.alt then GameTooltip:AddLine(row.alt, 0.8, 0.8, 0.8) end
	if row.detail then GameTooltip:AddLine(row.detail, 1, 1, 1) end
	if row.kind == "quest" then
		GameTooltip:AddLine(L["Click: navigate to the next objective (or the turn-in when complete)."], 0.6, 0.8, 1, true)
		GameTooltip:AddLine(L["Right-click, the + button or Tab: show the objectives."], 0.6, 0.8, 1, true)
	else
		GameTooltip:AddLine(L["Click to start the Navi here."], 0.6, 0.8, 1, true)
	end
	GameTooltip:Show()
end

local function CreateRow(i)
	local frame = CreateFrame("Button", nil, list)
	frame.index = i
	frame:SetHeight(ROW_HEIGHT)
	frame:SetPoint("TOPLEFT", PADDING, -PADDING - (i - 1) * ROW_HEIGHT)
	frame:SetPoint("RIGHT", -PADDING, 0)
	frame:RegisterForClicks("LeftButtonUp", "RightButtonUp")

	frame.highlight = frame:CreateTexture(nil, "BACKGROUND")
	frame.highlight:SetAllPoints()
	frame.highlight:SetColorTexture(1, 0.82, 0, 0.15)
	frame.highlight:Hide()

	frame.icon = frame:CreateTexture(nil, "ARTWORK")
	frame.icon:SetSize(ICON_SIZE, ICON_SIZE)
	frame.icon:SetPoint("LEFT", 2, 0)

	frame.expand = CreateFrame("Button", nil, frame)
	frame.expand:SetSize(14, 14)
	frame.expand:SetPoint("RIGHT", -1, 0)
	frame.expand.texture = frame.expand:CreateTexture(nil, "ARTWORK")
	frame.expand.texture:SetAllPoints()
	frame.expand:SetScript("OnClick", function() ToggleExpand(frame.row) end)

	frame.type = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	frame.type:SetPoint("RIGHT", frame.expand, "LEFT", -2, 0)
	frame.type:SetWidth(TYPE_WIDTH)
	frame.type:SetJustifyH("RIGHT")
	frame.type:SetWordWrap(false)

	frame.text = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	frame.text:SetPoint("LEFT", frame.icon, "RIGHT", 5, 0)
	frame.text:SetPoint("RIGHT", frame.type, "LEFT", -4, 0)
	frame.text:SetJustifyH("LEFT")
	frame.text:SetWordWrap(false)

	frame:SetScript("OnClick", function(self, button)
		if button == "RightButton" then
			ToggleExpand(self.row)
		else
			Activate(self.row)
		end
	end)
	frame:SetScript("OnEnter", RowTooltip)
	frame:SetScript("OnLeave", GameTooltip_Hide)
	return frame
end

local function SetExpandTexture(button, open)
	local atlas = open and "common-icon-minus" or "common-icon-plus"
	if AtlasExists(atlas) then
		button.texture:SetAtlas(atlas)
	else
		button.texture:SetTexture(open and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up")
	end
end

local function FillRow(frame, row)
	frame.row = row
	if row.header then
		frame.icon:Hide()
		frame.expand:Hide()
		frame.type:SetText("")
		frame.text:SetFontObject("GameFontNormalSmall")
		frame.text:SetText(row.header)
		frame.text:SetTextColor(1, 0.82, 0)
		frame:EnableMouse(false)
	else
		frame:EnableMouse(true)
		frame.text:SetFontObject("GameFontHighlightSmall")
		local name = row.name or ""
		if row.detail and row.detail ~= "" then
			name = ("%s |cff999999%s|r"):format(name, row.detail)
		end
		frame.text:SetText(name)
		if row.finished then
			frame.text:SetTextColor(0.5, 0.5, 0.5)
		else
			frame.text:SetTextColor(1, 1, 1)
		end
		frame.icon:ClearAllPoints()
		frame.icon:SetPoint("LEFT", row.sub and 16 or 2, 0)
		if row.icon then
			SetIcon(frame.icon, row.icon)
		elseif row.sub then
			frame.icon:SetColorTexture(1, 0.82, 0, row.finished and 0.3 or 0.8)
			frame.icon:SetTexCoord(0, 1, 0, 1)
			frame.icon:Show()
		else
			frame.icon:Hide()
		end
		if row.sub and not row.icon then
			frame.icon:SetSize(4, 4)
		else
			frame.icon:SetSize(ICON_SIZE, ICON_SIZE)
		end
		local label = KIND_LABEL[row.kind]
		frame.type:SetText(label and not row.sub and L[label] or "")
		if row.expandable then
			SetExpandTexture(frame.expand, expanded[row.questID])
			frame.expand:Show()
		else
			frame.expand:Hide()
		end
	end
	frame:Show()
end

function Search:Update()
	if not (list and box) then return end
	if not box:HasFocus() then
		HideList()
		return
	end
	rows = self:Results(box:GetText() or "")
	if #rows == 0 then
		rows = { { header = (box:GetText() or "") == "" and L["No quests in your quest log."] or L["Nothing found."] } }
	end
	for i, row in ipairs(rows) do
		rowFrames[i] = rowFrames[i] or CreateRow(i)
		FillRow(rowFrames[i], row)
	end
	for i = #rows + 1, #rowFrames do
		rowFrames[i]:Hide()
		rowFrames[i].row = nil
	end
	if not Selectable(rows[selected]) then
		selected = nil
		for i, row in ipairs(rows) do
			if Selectable(row) then
				selected = i
				break
			end
		end
	end
	list:SetHeight(PADDING * 2 + #rows * ROW_HEIGHT)
	list:Show()
	UpdateHighlight()
end

local function Move(step)
	if #rows == 0 then return end
	local i = selected or 0
	for _ = 1, #rows do
		i = i + step
		if i < 1 then i = #rows elseif i > #rows then i = 1 end
		if Selectable(rows[i]) then
			selected = i
			break
		end
	end
	UpdateHighlight()
end

-- Kartenfläche (Ankerpunkt) und Sichtbarkeit
local function Container()
	if not WorldMapFrame then return nil end
	if WorldMapFrame.GetCanvasContainer then
		local ok, container = pcall(WorldMapFrame.GetCanvasContainer, WorldMapFrame)
		if ok and container then return container end
	end
	return WorldMapFrame.ScrollContainer or WorldMapFrame
end

function Search:ShouldShow()
	return Navi:IsEnabled() and Navi.db ~= nil and Navi.db.profile.searchBar ~= false
		and WorldMapFrame ~= nil and WorldMapFrame:IsShown()
end

function Search:UpdateVisibility()
	if not holder then return end
	if self:ShouldShow() then
		holder:Show()
	else
		if box then box:ClearFocus() end
		HideList()
		holder:Hide()
	end
end

local function Create()
	if holder or not WorldMapFrame then return end
	holder = CreateFrame("Frame", FRAME_NAME, UIParent)
	holder:SetSize(BOX_WIDTH, BOX_HEIGHT)
	holder:SetFrameStrata("DIALOG")
	holder:SetClampedToScreen(true)
	holder:Hide()
	local container = Container()
	-- oben rechts auf der Kartenfläche, links neben den Knöpfen der Karte (Verfolgung, Kartenmarkierung)
	holder:SetPoint("TOPRIGHT", container, "TOPRIGHT", -78, -6)

	local template = TemplateExists("SearchBoxTemplate") and "SearchBoxTemplate" or "InputBoxTemplate"
	box = CreateFrame("EditBox", FRAME_NAME .. "Box", holder, template)
	box:SetAllPoints()
	box:SetAutoFocus(false)
	box:SetMaxLetters(60)
	if box.Instructions then
		box.Instructions:SetText(L["Search places and quests"])
	end

	if TemplateExists(BACKDROP_TEMPLATE) then
		list = CreateFrame("Frame", nil, holder, BACKDROP_TEMPLATE)
	else
		list = CreateFrame("Frame", nil, holder)
		local background = list:CreateTexture(nil, "BACKGROUND")
		background:SetAllPoints()
		background:SetColorTexture(0.03, 0.03, 0.03, 0.9)
	end
	list:SetWidth(LIST_WIDTH)
	list:SetPoint("TOPRIGHT", holder, "BOTTOMRIGHT", 4, -2)
	list:SetFrameLevel(holder:GetFrameLevel() + 10)
	list:EnableMouse(true)
	list:Hide()

	-- Skripte des eigenen Eingabefelds: Vorlage bleibt (HookScript), Tasten selbst
	box:HookScript("OnTextChanged", function(_, userInput)
		if userInput then selected = nil end
		Search:Update()
	end)
	box:HookScript("OnEditFocusGained", function()
		if dirty then Search:BuildIndex() end
		Search:Update()
	end)
	box:HookScript("OnEditFocusLost", function()
		-- Ein Klick in die Liste nimmt dem Feld den Fokus vor dem Klick selbst: kurz warten
		C_Timer.After(0.15, function()
			if box and not box:HasFocus() and not (list:IsMouseOver()) then HideList() end
		end)
	end)
	box:SetScript("OnEscapePressed", function(self)
		self:ClearFocus()
		HideList()
	end)
	box:SetScript("OnEnterPressed", function()
		Activate(rows[selected])
	end)
	box:SetScript("OnArrowPressed", function(_, key)
		if key == "UP" then
			Move(-1)
		elseif key == "DOWN" then
			Move(1)
		end
	end)
	box:SetScript("OnTabPressed", function()
		ToggleExpand(rows[selected])
	end)

	-- Karte: zeigen/verbergen, Index nach jedem Öffnen neu (neue Flugpunkte, Fraktion)
	WorldMapFrame:HookScript("OnShow", function()
		dirty = true
		Search:UpdateVisibility()
	end)
	WorldMapFrame:HookScript("OnHide", function()
		Search:UpdateVisibility()
	end)
	Search:UpdateVisibility()
end

-- ===== Teil der Anzeige ==================================================================

function Search:Init()
	if WorldMapFrame then
		Create()
	elseif EventUtil and EventUtil.ContinueOnAddOnLoaded then
		EventUtil.ContinueOnAddOnLoaded("Blizzard_WorldMap", Create)
	end
end

function Search:Refresh(reason)
	if reason == "settings" then self:UpdateVisibility() end
end

function Search:Enable()
	self:UpdateVisibility()
end

function Search:Disable()
	self:UpdateVisibility()
end

-- Schalter der Optionen
function Search:SetShown(shown)
	if not Navi.db then return end
	Navi.db.profile.searchBar = shown and true or false
	self:UpdateVisibility()
	Display.NotifyOptions()
end

Display:RegisterPart(Search)
