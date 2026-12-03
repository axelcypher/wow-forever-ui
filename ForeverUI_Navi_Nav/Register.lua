local _, ns = ...

-- Läuft nach den Gehkarten: stellt den globalen Namen wieder her (Tabelle eines installierten SPF oder
-- nil) und übergibt die eigene Tabelle an das Modul Navi (ForeverUI_Navi/NavData.lua). Danach hält
-- kein globaler Name mehr die Gehkarten dieses Addons.
local GLOBAL = "ShortestPathForeverPathData"
local maps = ns.maps
_G[GLOBAL] = ns.previous
ns.previous, ns.maps = nil, nil

local FUI = _G.ForeverUI
local Navi = FUI and FUI.Navi
if Navi and Navi.RegisterNav then
	Navi:RegisterNav(maps)
end
