local _, ns = ...

-- Läuft vor den Gehkarten (Nav\*.lua, unverändert aus Shortest Path Forever). Diese schreiben in die
-- globale Tabelle ShortestPathForeverPathData. Damit sie nie die Tabelle eines installierten SPF
-- anfassen, bekommen sie hier eine frische Tabelle; der alte Inhalt (SPFs Tabelle oder nil) wird
-- gemerkt und von Register.lua wiederhergestellt. Zwischen Begin.lua und Register.lua läuft nur
-- dieses Addon (Dateien werden synchron nacheinander geladen).
local GLOBAL = "ShortestPathForeverPathData"
ns.previous = rawget(_G, GLOBAL)
ns.maps = {}
_G[GLOBAL] = ns.maps
