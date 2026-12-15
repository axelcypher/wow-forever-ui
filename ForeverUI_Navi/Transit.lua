-- Forever UI Navi: bekannte Flugpunkte, Bindepunkt und nutzbare Teleports dieses Charakters
-- Based on Shortest Path Forever, Transport/Taxi.lua and Transport/Teleports.lua (v1.43.14, commit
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
-- Änderungen: neu geschrieben für das Modul Navi (Daten aus ForeverUI_Navi_Data, Einstellungen und
-- Charakterdaten im Namespace "Navi" von ForeverUIDB); ohne Flugkarten-Linien, Ruhestein-Pin und die
-- Landeerkennung per Reise-Takt von SPF (hier: sekündliche Prüfung und nach jedem Ladebildschirm).

local _, ns = ...

--[[
	Flugpunkte: Nur die klassische Liste am Flugmeister sagt, welche Punkte der Charakter kennt
	(Plätze 1 bis NumTaxiNodes(), Typ CURRENT oder REACHABLE; DISTANT heißt auf diesem Client
	unentdeckt). Beim Öffnen der Flugkarte (TAXIMAP_OPENED) werden die bekannten Punkte pro
	Charakter gespeichert (db.char.taxi, Namen in db.char.taxiNames). Ohne Besuch beim Flugmeister
	plant das Navi keine Flüge (außer Klassen-Flugmeistern).

	Bindepunkt: Der Client nennt ihn nur beim Namen (GetBindLocation). Gespeichert wird, wo man beim
	Binden stand bzw. wo Ruhestein oder Astraler Rückruf einen abgesetzt haben, zusammen mit dem
	Namen. Passt der Name nicht mehr (anderswo gebunden), gibt es keinen Ruhestein-Teleport, bis man
	wieder bindet oder den Ruhestein benutzt.
]]

local Transit = {}
ns.Transit = Transit

local HEARTHSTONE = 6948
local LANDING_WAIT = 60 -- Sekunden nach dem Wirken, in denen die Landung gesucht wird

local function Accessible(value)
	if issecretvalue and issecretvalue(value) then return false end
	if canaccessvalue and not canaccessvalue(value) then return false end
	return true
end

-- ===== Flugpunkte ======================================================================

local function SlotKnown(slot)
	local kind = TaxiNodeGetType(slot)
	return kind == "CURRENT" or kind == "REACHABLE"
end

-- Am Flugmeister: bekannte Plätze lernen. Ein Punkt eine Flugstrecke von einem gelisteten Punkt
-- entfernt, der selbst nicht gelistet ist, ist sicher unbekannt (sonst stünde er in der Liste) und
-- wird vergessen; alle anderen gespeicherten Punkte bleiben.
function Transit:ScanFlightMaster(data, char)
	if not (data and char and GetTaxiMapID and C_TaxiMap and C_TaxiMap.GetAllTaxiNodes and NumTaxiNodes) then
		return false
	end
	char.taxi = char.taxi or {}
	char.taxiNames = char.taxiNames or {}
	local uiMap = GetTaxiMapID()
	local nodes = uiMap and C_TaxiMap.GetAllTaxiNodes(uiMap) or {}
	local bySlot = {}
	for _, node in ipairs(nodes) do
		if node.slotIndex and data.TaxiNodes[node.nodeID] then
			bySlot[node.slotIndex] = node
		end
	end
	local listed, continent, changed = {}, nil, false
	for slot = 1, NumTaxiNodes() do
		local node = bySlot[slot]
		if node and SlotKnown(slot) then
			if not char.taxi[node.nodeID] then
				changed = true
			end
			char.taxi[node.nodeID] = true
			listed[node.nodeID] = true
			continent = continent or data.TaxiNodes[node.nodeID].map
			local name = TaxiNodeName(slot)
			if not name or name == "" then
				name = node.name
			end
			if name and name ~= "" then
				char.taxiNames[node.nodeID] = name
			end
		end
	end
	if continent ~= nil then
		local linked = {}
		for _, path in ipairs(data.TaxiPaths or {}) do
			if listed[path.from] then
				linked[path.to] = true
			end
		end
		for nodeID in pairs(char.taxi) do
			local node = data.TaxiNodes[nodeID]
			if linked[nodeID] and not listed[nodeID] and node and node.map == continent then
				char.taxi[nodeID] = nil
				char.taxiNames[nodeID] = nil
				changed = true
			end
		end
	end
	return changed
end

-- ===== Bindepunkt ======================================================================

local function BindName()
	local name = GetBindLocation and GetBindLocation()
	if Accessible(name) and type(name) == "string" and name ~= "" then
		return name
	end
end

-- Der gespeicherte Bindepunkt, wenn sein Name zum aktuellen passt
function Transit:Bind(char)
	local bind, name = char and char.bind, BindName()
	if bind and name and bind.name == name then
		return bind
	end
end

-- Gebunden (HEARTHSTONE_BOUND): die aktuelle Position ist der Bindepunkt
function Transit:RecordBind(char, point)
	local name = BindName()
	if char and name and point then
		char.bind = { name = name, map = point.map, x = point.x, y = point.y }
	elseif char then
		char.bind = nil
	end
end

-- Ruhestein oder Astraler Rückruf gewirkt: Die erste Position mehr als JUMP Yards vom Ort des Wirkens
-- (oder auf einer anderen Karte) ist die Landung. Geprüft wird jede Sekunde und nach jedem
-- Ladebildschirm (FinishLanding aus PLAYER_ENTERING_WORLD), höchstens LANDING_WAIT Sekunden lang.
-- pointFn liefert die aktuelle Weltposition (nil in Instanzen).
local JUMP = 100

function Transit:ExpectLanding(char, pointFn)
	local name = BindName()
	if not (char and name) then return end
	local landing = { name = name, from = pointFn(), deadline = GetTime() + LANDING_WAIT, char = char, pointFn = pointFn }
	self.landing = landing
	local function Check()
		if self.landing ~= landing then return end
		if not self:FinishLanding() and self.landing == landing then
			C_Timer.After(1, Check)
		end
	end
	C_Timer.After(1, Check)
end

-- true, wenn die Landung erledigt ist (gespeichert oder aufgegeben)
function Transit:FinishLanding()
	local landing = self.landing
	if not landing then return true end
	if GetTime() > landing.deadline or BindName() ~= landing.name then
		self.landing = nil
		return true
	end
	local point = landing.pointFn()
	if not point then return false end
	local from = landing.from
	if from and from.map == point.map and (from.x - point.x) ^ 2 + (from.y - point.y) ^ 2 <= JUMP * JUMP then
		return false
	end
	self.landing = nil
	landing.char.bind = { name = landing.name, map = point.map, x = point.x, y = point.y }
	return true
end

-- ===== Teleports =======================================================================

local function ItemCount(item)
	if C_Item and C_Item.GetItemCount then
		return C_Item.GetItemCount(item) or 0
	end
	return GetItemCount and GetItemCount(item) or 0
end

local function Known(teleport)
	if teleport.item then
		-- Ein Schmuckstück mit requiresEquip wirkt nur angelegt; Anlegen kostet 30 s Abklingzeit, das plant
		-- Forever UI nicht ein. Also zählt es nur, wenn es schon angelegt ist.
		if teleport.requiresEquip then
			return C_Item ~= nil and C_Item.IsEquippedItem ~= nil and C_Item.IsEquippedItem(teleport.item) == true
		end
		return ItemCount(teleport.item) > 0
	end
	if C_SpellBook and C_SpellBook.IsSpellKnown then
		return C_SpellBook.IsSpellKnown(teleport.spell) == true
	end
	return IsSpellKnown and IsSpellKnown(teleport.spell) == true
end

local function Stocked(teleport)
	for item, count in pairs(teleport.reagents or {}) do
		if ItemCount(item) < count then
			return false
		end
	end
	return true
end

-- Sekunden bis zur Bereitschaft, oder nil, solange der Client die Abklingzeit geheim hält
local function Cooldown(teleport)
	local start, duration
	if teleport.item then
		local getter = (C_Container and C_Container.GetItemCooldown) or (C_Item and C_Item.GetItemCooldown)
		if getter then
			start, duration = getter(teleport.item)
		end
	elseif C_Spell and C_Spell.GetSpellCooldown then
		local info = C_Spell.GetSpellCooldown(teleport.spell)
		if info then
			start, duration = info.startTime, info.duration
		end
	end
	if not (Accessible(start) and Accessible(duration)) then
		return nil
	end
	if start and duration and start > 0 then
		return math.max(0, start + duration - GetTime())
	end
	return 0
end

local function CastTime(teleport)
	local info = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(teleport.spell)
	local cast = info and info.castTime
	if Accessible(cast) and type(cast) == "number" and cast > 0 then
		return cast
	end
	return teleport.cast
end

-- Orte bleiben dieselben Tabellen, solange sich die Menge nicht ändert (dann kann der Planer seine
-- Topologie wiederverwenden); neu gelesen wird nur die Bereitschaft.
local places, placesKey, sources = {}, nil, {}
local NONE = {}

-- Nutzbare Teleports: places (Liste für den Planer) und ready ([Index] = ms, ab wann wirkbar).
-- settings = db.profile (useHearthstone, useTeleports), char = db.char
function Transit:UsableTeleports(now, data, settings, char)
	local hearth = settings.useHearthstone ~= false
	local class = settings.useTeleports ~= false
	if not (hearth or class) or not data.Teleports then
		return NONE, NONE
	end
	local bind = self:Bind(char)
	local known, keys = {}, {}
	for _, teleport in ipairs(data.Teleports) do
		local wanted = teleport.bind and hearth or (teleport.to and class)
		if wanted and (teleport.to or (teleport.bind and bind)) and Known(teleport) and Stocked(teleport) then
			known[#known + 1] = teleport
			keys[#keys + 1] = teleport.spell
		end
	end
	local key = table.concat(keys, ",") .. (bind and string.format(":%d:%.1f:%.1f", bind.map, bind.x, bind.y) or "")
	if key ~= placesKey then
		placesKey, places, sources = key, {}, known
		for index, teleport in ipairs(known) do
			local to = teleport.to or bind
			places[index] = {
				map = to.map,
				x = to.x,
				y = to.y,
				z = to.z,
				label = not teleport.to and bind and bind.name or nil,
				bind = teleport.bind,
				spell = teleport.spell,
				item = teleport.item,
				cast = CastTime(teleport),
			}
		end
	end
	local ready = {}
	for index, teleport in ipairs(sources) do
		local wait = Cooldown(teleport)
		if wait then
			ready[index] = now + wait * 1000
		end
	end
	return places, ready
end

Transit.HEARTHSTONE = HEARTHSTONE
