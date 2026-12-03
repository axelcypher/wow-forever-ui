# Forever UI Navi Nav: Herkunft

Die Dateien in `Nav/` sind die Gehkarten aus **Shortest Path Forever** von Cillian Berragan
(https://github.com/cjber/shortest-path-forever, GPL-3.0-or-later), Tag `v1.43.14`, Commit
`474b25427c1680b66cd42f9a3877ca13477da871`, **unverändert**. Sie liegen nicht im Repo von Forever UI:
Der BigWigs-Packager holt beim Paketieren nur den Unterordner `Nav/` (external
`ForeverUI_Navi_Nav/Nav` in `.pkgmeta`), für die Entwicklung holt ihn `tools/fetch-libs.sh nav`.

Inhalt: begehbare Zellen der Kontinente (Östliche Königreiche, Kalimdor, Zephras), steiler Boden
(nur bergab), Stufen, Absprünge und Stockwerke, gepackt (zlib, Base64), rund 23 MB. Laut SPF
`THIRD_PARTY.md` aus dem Gelände eines lokalen WoW-Forever-Clients (1.60.1) mit den Werkzeugen von
TrinityCore (GPL-2.0-or-later; mit CascLib, MIT, und Recast/Detour, zlib) gebacken, mit den
Kollisionsgrenzen des Spielers aus benilla-re (MIT OR Apache-2.0); abgeleitete Daten,
GPL-3.0-or-later; für die Client-Dateien gilt die EULA von Blizzard Entertainment. Erzeugt von SPF
`tools/baker/gen_nav.py` und `tools/pack_nav.py` (Kopf jeder Datei).

`Begin.lua`, `Register.lua` und die TOC gehören zu Forever UI (GPL-3.0-or-later): Sie laden die
Gehkarten in eine eigene Tabelle, stellen den globalen Namen `ShortestPathForeverPathData` danach
wieder her (ein installiertes SPF behält seine Tabelle) und übergeben die Daten an das Modul Navi
(`ForeverUI_Navi/NavData.lua`).
