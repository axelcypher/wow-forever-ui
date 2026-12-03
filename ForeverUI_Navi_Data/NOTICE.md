# Forever UI Navi Data: Herkunft

Die Dateien in `Data/` stammen unverändert aus **Shortest Path Forever** von Cillian Berragan
(https://github.com/cjber/shortest-path-forever, GPL-3.0-or-later), v1.43.14, Commit
`474b25427c1680b66cd42f9a3877ca13477da871`. Es sind Ausgaben der SPF-Generatoren
(`tools/gen_routes.py`, `tools/gen_transit.py`, `tools/bake_walks.lua`); sie werden nicht von
Hand bearbeitet, sondern bei einem Update neu kopiert. Ihre eigenen Quellenangaben stehen im Kopf
jeder Datei.

| Datei | Inhalt |
|---|---|
| `Routes.lua` | Anleger (Docks) und Schiffs-/Zeppelinrouten mit Fahrplan |
| `Transports.lua` | Aufzüge und Tiefenbahn (Tram) |
| `Taxi.lua` | Flugpunkte, Flugstrecken mit Dauer, Inseln (Landmassen) |
| `Portals.lua` | öffentliche Portale und Durchgänge, Instanzeingänge |
| `Teleports.lua` | Klassenteleports, Ruhestein, Astraler Rückruf |
| `Zones.lua` | Stufenbereiche und Kartenausschnitte der Zonen |
| `Walks.lua` | vorab berechnete Fußwege (gelaufene Yards) zwischen allen festen Orten |

Weitere Quellen der Daten (laut SPF `THIRD_PARTY.md`): Spieltabellen des WoW-Forever-Clients
über wago.tools (Blizzard Entertainment), CMaNGOS classic-db (GPL-3.0), das Transportmodell von
CMaNGOS mangos-classic (nachimplementiert, GPL-2.0-or-later) und Flugzeiten von InFlight (MIT,
Lizenztext im Kopf von `Taxi.lua`). `Walks.lua` wurde aus dem Gelände eines lokalen Clients
gebacken.

`Register.lua` gehört zu Forever UI und übergibt die Daten an das Modul Navi.
