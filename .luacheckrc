-- luacheck für die Forever-UI-Suite (CI-Standard WoW). Lokal: luacheck .
-- Die WoW-Globals stehen in tools/luacheck/wow_globals.lua und kommen aus Ketho/BlizzardInterfaceResources
-- (Branch forever); neu erzeugen mit: python tools/luacheck/update-wow-globals.py --branch forever
std = "lua51"
max_line_length = false
codes = true

exclude_files = {
	"**/Libs/**",
	"ForeverUI_Navi_Nav/Nav/**",
	".release/**",
	"tools/.cache/**",
}

local wow = dofile("tools/luacheck/wow_globals.lua")

-- Globale Tabellen und Funktionen des Clients, die in den Listen von Ketho fehlen
-- (Tabellen ohne eigene Funktionen, Bibliotheken, ältere API, die Forever noch anbietet).
for _, name in ipairs({
	"LibStub",
	"EventRegistry",
	"Settings",
	"Menu",
	"MenuResponse",
	"MicroMenu",
	"Minimap",
	"Item",
	"ScrollBoxConstants",
	"UISpecialFrames",
	"StaticPopup_Resize",
	"GetItemCount",
	"GetMinimapShape",
	"GetMouseFocus",
	"IsPlayerSpell",
	"IsSpellKnown",
}) do
	wow[#wow + 1] = name
end
read_globals = wow

-- Was die Suite selbst global setzt (SavedVariables, Rückruffunktionen der TOC, Blizzard-Tabellen).
globals = {
	"ForeverUI",
	"ForeverUI_OnAddonCompartmentClick",
	"ForeverUIAdminDB",
	"ForeverUIAdminPreset",
	"ShortestPathForeverPathData",
	"StaticPopupDialogs",
	"SlashCmdList",
}

ignore = {
	"212", -- unbenutzte Argumente (self, Event-Parameter)
	"213", -- unbenutzte Schleifenvariablen
	"231", -- Variable gesetzt, aber nie gelesen (Mehrfachrückgaben wie UnitCastingInfo)
	"311", -- Wert wird vor dem Lesen überschrieben (local a, b = nil, nil)
	"43.", -- Verdecken von Upvalues (self in verschachtelten Closures)
	"211/^ns$", -- local _, ns = ... ohne Nutzung
	"211/^FUI$",
	"113/^[A-Z][A-Z0-9_]+$", -- GlobalStrings und Konstanten (CANCEL, GRAY_FONT_COLOR, ...)
	"111/^SLASH_[A-Z0-9_]+$", -- Slash-Befehle
	"111/^BINDING_[A-Z0-9_]+$", -- Tastenbelegungen
}

-- Offline-Tests ersetzen Client-Globals durch Attrappen.
files["tools/tests/**"] = {
	std = "+max",
	ignore = { "1..", "4.." },
}
