# Forever UI Navi: Hinweise und Herkunft

Das Navi baut auf **Shortest Path Forever** (SPF) auf:

- **Projekt:** https://github.com/cjber/shortest-path-forever
- **Autor:** Cillian Berragan (cjber), https://cillian.dev
- **Lizenz:** GPL-3.0-or-later
- **Übernommener Stand:** v1.59.5, Commit `23351f059c5a6ed90fe5fe092bb488101dcf3439` (2026-12-15) für Router, Daten und Gehkarten;
  `Context.lua`, `Transit.lua` und `WalkSearch.lua` sind nach dem Vorbild von v1.43.14, Commit
  `474b25427c1680b66cd42f9a3877ca13477da871` (2026-11-21), neu geschrieben

Danke an Cillian Berragan für den Planer und die gebackenen Daten.

Forever UI steht unter derselben Lizenz (GPL-3.0-or-later, Volltext in `LICENSE` im
Wurzelordner bzw. in jedem Addon-Ordner des Pakets). SPF-Dateien hatten keine eigenen
Copyright-Köpfe; die übernommenen Code-Dateien tragen jetzt einen Kopf mit Herkunft, Copyright
von Cillian Berragan, GPL-Hinweis und den Änderungen.

## Übernommen

| Datei in Forever UI | Aus SPF | Änderungen |
|---|---|---|
| `ForeverUI_Navi/Router/Planner.lua` | `Routing/Planner.lua` | Fußwege je Kante über ein Geschwindigkeitsprofil bepreist (`options.speeds` draußen/drinnen/Schwimmen/Laufen, `options.terrainOf`, Aufsitzzeit `options.mountUp`, `options.mounted`) statt einer einzigen Laufgeschwindigkeit; Umwegfaktor `options.estimateFactor` für geschätzte Luftlinien-Wege; gespeicherte Kanten werden nur bei einem anderen Profil neu bepreist (`speedKey`); Zugriffe auf `ns.Path` abgesichert, `Savings.RideNote` liefert ohne Gefahrenmodell nichts. Jede Änderung ist mit `FUI:` markiert. |
| `ForeverUI_Navi/Router/PathGrid.lua` | `Routing/PathGrid.lua` | Gehkarten aus `ns.NavData` (eigene Kopie, siehe unten) statt aus der globalen Tabelle `ShortestPathForeverPathData`; mit `FUI:` markiert |
| `ForeverUI_Navi/Router/Path.lua` | `Routing/Path.lua` | `Path.LowerBound` liest `ns.NavData`; mit `FUI:` markiert |
| `ForeverUI_Navi/Router/PathJobs.lua` | `Routing/PathJobs.lua` | keine (nur Kopf) |
| `ForeverUI_Navi/Router/LegPoints.lua` | `Routing/LegPoints.lua` | keine (nur Kopf) |
| `ForeverUI_Navi/Router/PathCeiling.lua` | `Routing/PathCeiling.lua` | keine (nur Kopf) |
| `ForeverUI_Navi/Router/PlanBounds.lua` | `Routing/PlanBounds.lua` | keine (nur Kopf) |
| `ForeverUI_Navi/Router/WalkSearch.lua` | `Journey/JourneySearch.lua`, `Journey/JourneyWalks.lua` (Vorbild) | neu geschrieben und vereinfacht: Schätzung, FindMany vom Standort und vom Ziel mit Planen gegen untere Schranken bis zum Beweis, Geometrie per `Path.Find`; ohne Proben, Wechselgewinn, Gefahren, Straßen, Höhenbänder |
| `ForeverUI_Navi/Router/Model.lua` | `Transport/Model.lua` | keine (nur Kopf) |
| `ForeverUI_Navi/Router/Savings.lua` | `Routing/Savings.lua` | keine (nur Kopf) |
| `ForeverUI_Navi/Context.lua` | `Core/PlanContext.lua` (Teile) | neu geschrieben: Profil statt `GetUnitSpeed`, Einstellungen Ruhestein/Teleports/Flüge meiden; ohne Fahrplan-Beobachtung, Gruppenportale, Gefahrenmodell, gemessene Flugzeiten |
| `ForeverUI_Navi/Transit.lua` | `Transport/Taxi.lua`, `Transport/Teleports.lua` (Teile) | neu geschrieben: Lernen der Flugpunkte am Flugmeister, Bindepunkt, nutzbare Teleports (Schmuckstücke mit `requiresEquip` nur angelegt); ohne Flugkarten-Linien und Ruhestein-Pin |
| `ForeverUI_Navi_Data/Data/*.lua` | `Data/Routes.lua`, `Transports.lua`, `Taxi.lua`, `Portals.lua`, `Teleports.lua`, `Zones.lua`, `Walks.lua` | **unverändert** (Ausgaben der SPF-Generatoren, byteweise kopiert), siehe `ForeverUI_Navi_Data/NOTICE.md` |

| `ForeverUI_Navi_Nav/Nav/*.lua` | `Nav/` | **unverändert**, nicht im Repo: beim Paketieren über `.pkgmeta` geholt, lokal mit `tools/fetch-libs.sh nav`; siehe `ForeverUI_Navi_Nav/NOTICE.md` |

Eigene Dateien von Forever UI (GPL-3.0-or-later): `Profile.lua`, `Navi.lua`, `NaviOptions.lua`,
`NavData.lua`, `Route.lua`, `Guide.lua`, `ForeverUI_Navi_Data/Register.lua`,
`ForeverUI_Navi_Nav/Begin.lua`, `ForeverUI_Navi_Nav/Register.lua`, `tools/tests/navi_router_test.lua`,
`tools/tests/lib/encoding.lua`.

## Nicht übernommen

Die Oberfläche von SPF (Pfeil, Linien, Tracker, Karten-Pins, Einstellungen), ForeverCore,
`Routing/Floor.lua` und `Routing/Band.lua` (Stockwerk bzw. Höhenband des Spielers), Straßen-
(`RoadCells`, `RoadEdges`, nur für SPFs „Straßen bevorzugen“), Höhen- und Gefahrendaten und die
globalen Namen von SPF (`ShortestPathForever`, `ShortestPathForeverDB`, `/path`, `/way`). Alles
Übernommene läuft im privaten Namespace der Addons `ForeverUI_Navi`, `ForeverUI_Navi_Data` bzw.
`ForeverUI_Navi_Nav`; neben einem installierten SPF gibt es keine Namenskonflikte.

Einzige Ausnahme ist `ShortestPathForeverPathData`, in das die unveränderten Nav-Dateien
schreiben: `ForeverUI_Navi_Nav/Begin.lua` setzt den Namen für die Dauer des Ladens auf eine frische
Tabelle und merkt sich den alten Inhalt (Tabelle eines installierten SPF oder nil),
`ForeverUI_Navi_Nav/Register.lua` stellt ihn wieder her und übergibt die eigene Tabelle an das Navi
(`NavData.lua`). Das Laden ist synchron; ein installiertes SPF sieht seine Tabelle nie verändert,
und der Wege-Router des Navis liest nie SPFs Tabelle (er schreibt in die Kartentabellen, die er
liest).
