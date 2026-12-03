local _, ns = ...

--[[
	Gehkarten des Navis: Kollisionskarten der Kontinente aus Shortest Path Forever (SPF, Ordner Nav/,
	GPL-3.0-or-later), rund 23 MB. Sie liegen im nachladbaren Addon ForeverUI_Navi_Nav, das erst beim
	ersten Plan geladen wird (der Packager holt den Ordner per .pkgmeta, lokal tools/fetch-libs.sh nav).

	Globaler Name: Die Nav-Dateien sind unverändert und schreiben in die globale Tabelle
	ShortestPathForeverPathData. ForeverUI_Navi_Nav/Begin.lua merkt sich deren alten Inhalt (die
	Tabelle eines installierten SPF oder nil) und setzt eine frische Tabelle; die Nav-Dateien füllen
	nur diese. ForeverUI_Navi_Nav/Register.lua stellt den alten Inhalt wieder her und übergibt die
	frische Tabelle hierher (ns.NavData). Laden ist synchron (zwischen Begin.lua und Register.lua läuft
	kein anderer Code), also sieht ein installiertes SPF seine eigene Tabelle nie verändert. Nav.Ensure
	prüft nach dem Laden zusätzlich, dass der globale Name wieder auf dem alten Stand ist.

	Der Wege-Router (Router/PathGrid.lua, Path.lua) liest nur ns.NavData. Er schreibt in diese Tabellen
	(entpackte Felder, Verdrängen), deshalb darf es nie die Tabelle von SPF sein.
]]

local Nav = {}
ns.Nav = Nav

Nav.ADDON = "ForeverUI_Navi_Nav"
Nav.GLOBAL = "ShortestPathForeverPathData"

-- ns.NavData = { [map] = Kartendaten } nach dem Laden, sonst nil
ns.NavData = nil

local tried, failure

-- Kann der Client die gepackten Felder entpacken? Ohne C_EncodingUtil würde der Router beim ersten
-- Cluster einen Fehler werfen; dann bleiben die Fußwege geschätzt.
local function CanDecode()
	local enc = C_EncodingUtil
	return type(enc) == "table" and type(enc.DecodeBase64) == "function"
		and type(enc.DecompressString) == "function"
end

-- Eine Karte zählt nur ganz: Fehlt ein Teil (eine Datei nicht geladen), stimmen die gepackten Einträge
-- nicht mit den Zählern (counts) überein und die Karte entfällt.
local function Complete(data)
	if type(data) ~= "table" or type(data.cells) ~= "number" then return false end
	if type(data.packed) ~= "table" or type(data.counts) ~= "table" then
		return data.packed == nil
	end
	for field, want in pairs(data.counts) do
		local have = 0
		for _ in pairs(data.packed[field] or {}) do
			have = have + 1
		end
		if have ~= want then return false end
	end
	return true
end

-- Von ForeverUI_Navi_Nav/Register.lua (über Navi:RegisterNav) aufgerufen. Liefert die Zahl der Karten.
function Nav.Accept(maps)
	if type(maps) ~= "table" then return 0 end
	if not CanDecode() then
		failure = "C_EncodingUtil"
		return 0
	end
	local accepted, count = {}, 0
	for map, data in pairs(maps) do
		if Complete(data) then
			accepted[map], count = data, count + 1
		end
	end
	if count > 0 then
		ns.NavData = accepted
	end
	return count
end

function Nav.HasMap(map)
	return ns.NavData ~= nil and map ~= nil and ns.NavData[map] ~= nil
end

-- Lädt die Gehkarten einmal (synchron, ein kurzer Ruckler beim ersten Plan). true oder false, Grund.
function Nav.Ensure()
	if ns.NavData then return true end
	if tried then return false, failure end
	tried = true
	if not (C_AddOns and C_AddOns.LoadAddOn) then
		failure = "LoadAddOn"
		return false, failure
	end
	local before = rawget(_G, Nav.GLOBAL)
	if not C_AddOns.IsAddOnLoaded(Nav.ADDON) then
		local loaded, reason = C_AddOns.LoadAddOn(Nav.ADDON)
		if not loaded then
			failure = reason or "?"
		end
	end
	-- Sicherheitsnetz: Der globale Name muss wieder auf dem alten Stand sein (Register.lua stellt ihn her).
	if rawget(_G, Nav.GLOBAL) ~= before then
		_G[Nav.GLOBAL] = before
	end
	if not ns.NavData then
		failure = failure or "MISSING"
		return false, failure
	end
	return true
end

-- Speicher des Datenaddons in KB (nur zur Anzeige im Status)
function Nav.MemoryKB()
	if not (C_AddOns and C_AddOns.IsAddOnLoaded(Nav.ADDON)) then return nil end
	local update = UpdateAddOnMemoryUsage
	local get = GetAddOnMemoryUsage or (C_AddOns and C_AddOns.GetAddOnMemoryUsage)
	if not (update and get) then return nil end
	update()
	return get(Nav.ADDON)
end
