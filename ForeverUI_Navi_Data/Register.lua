local _, ns = ...

-- Übergibt die geladenen Routendaten (ns.Docks, ns.Routes, ns.TaxiNodes, ns.TaxiPaths, ns.Landmasses,
-- ns.Portals, ns.Teleports, ns.Zones, ns.Walks, ...) an das Modul Navi. Kein globaler Name.
local FUI = _G.ForeverUI
local Navi = FUI and FUI:GetModule("Navi", true)
if Navi and Navi.RegisterData then
	Navi:RegisterData(ns)
end
