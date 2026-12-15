# Hinweise zu Fremdmaterial

Forever UI selbst steht unter der GNU General Public License, Version 3 oder später
(GPL-3.0-or-later, Volltext in `LICENSE`). Die Suite bettet die folgenden Bibliotheken ein und
enthält Code und Daten aus Shortest Path Forever. Die Bibliotheken werden beim Paketieren über
`.pkgmeta` geholt und liegen im Paket unter `<Addon>/Libs/`; sie behalten ihre eigenen Lizenzen.

## Ace3

- **Quelle:** https://github.com/WoWUIDev/Ace3
- **Verwendet in:** `ForeverUI/Libs/Ace3`, `ForeverUI_Options/Libs/Ace3`
- **Enthält u. a.:** LibStub, CallbackHandler-1.0, AceAddon, AceEvent, AceConsole,
  AceDB, AceDBOptions, AceLocale, AceGUI, AceConfig
- **Lizenz:** BSD-artige Lizenz des Ace3 Development Team. Der vollständige Text liegt
  jeder Kopie bei (`Libs/Ace3/LICENSE.txt`). Eingebettet weitergeben ist erlaubt, eine
  eigenständige Ace3-Ausgabe zu verteilen nicht.
- **Neben GPL-Code:** Ace3 wird unverändert und nur eingebettet weitergegeben, mit Copyright-
  Hinweis und Lizenztext; die Bedingungen sind damit erfüllt. Die Klausel gegen eine
  eigenständige Ausgabe geht über die GPL hinaus. Für den von Forever UI selbst geschriebenen
  Code ist das unproblematisch; die Einbettung in GPL-Addons ist in der WoW-Szene üblich.
  Streng genommen ist die Klausel aber eine zusätzliche Einschränkung, die die GPL nicht
  erlaubt; siehe „Offene Lizenzfrage“.

## LibEditMode

- **Quelle:** https://github.com/p3lim-wow/LibEditMode
- **Verwendet in:** `ForeverUI/Libs/LibEditMode` (nur der Kern)
- **Lizenz:** eigene Lizenz von Adrian L Lange (`Libs/LibEditMode/LICENSE.txt`, „All rights
  reserved“ mit Erlaubnissen): Nutzen und Lesen frei; Änderungen nur unter anderem Namen;
  Bündeln mit anderen, nicht davon abgeleiteten Werken zu einem WoW-Addon erlaubt, solange die
  Bibliothek unverändert bleibt (Entfernen von Dateien außer der Lizenz ist erlaubt);
  eigenständige Weitergabe nur mit Erlaubnis.
- **Neben GPL-Code:** Weitergegeben wird LibEditMode unverändert, mit Lizenz, nur gebündelt;
  Tests und Hilfsskripte werden entfernt (laut Lizenz erlaubt). Die Lizenz ist **nicht
  GPL-kompatibel** (Namens- und Weitergabebeschränkungen). Für eigenen Code kann der
  Rechteinhaber von Forever UI eine Ausnahme nach GPL Abschnitt 7 erteilen; für den aus Shortest
  Path Forever übernommenen Code (Navi) gilt das nicht. Offene Frage, siehe Abschnitt
  „Offene Lizenzfrage“ unten.

## Shortest Path Forever

- **Quelle:** https://github.com/cjber/shortest-path-forever
- **Autor:** Cillian Berragan (cjber), https://cillian.dev
- **Lizenz:** GPL-3.0-or-later
- **Stand:** v1.59.5, Commit `23351f059c5a6ed90fe5fe092bb488101dcf3439` (Router, Daten, Gehkarten); `Context.lua`, `Transit.lua`
  und `WalkSearch.lua` sind nach dem Vorbild von v1.43.14 (Commit `474b25427c1680b66cd42f9a3877ca13477da871`) neu geschrieben
- **Verwendet in:** `ForeverUI_Navi/Router/` (Planer, Fahrplan-Arithmetik, Mindestersparnis;
  der Planer ist für das Geschwindigkeitsprofil geändert; Wege-Router `PathGrid.lua`, `Path.lua`,
  `PathJobs.lua`, `PathCeiling.lua` und `LegPoints.lua`, nur auf die eigene Kopie der Gehkarten umgestellt;
  `PlanBounds.lua` unverändert;
  `WalkSearch.lua` nach dem Vorbild von SPFs Reisesuche neu geschrieben),
  `ForeverUI_Navi/Context.lua` und `ForeverUI_Navi/Transit.lua` (Teile, neu geschrieben),
  `ForeverUI_Navi_Data/Data/` (Generator-Ausgaben, unverändert) und `ForeverUI_Navi_Nav/Nav/`
  (Gehkarten, unverändert, nicht im Repo, beim Paketieren über `.pkgmeta` geholt). Einzelheiten in
  `ForeverUI_Navi/NOTICE.md`, `ForeverUI_Navi_Data/NOTICE.md` und `ForeverUI_Navi_Nav/NOTICE.md`;
  jede übernommene Code-Datei trägt einen Kopf mit Herkunft, Copyright und Änderungen.
- **Quellen der Daten** (laut SPF `THIRD_PARTY.md`, mit den Daten weitergegeben):
  - Spieltabellen des WoW-Forever-Clients über https://wago.tools (Daten von Blizzard Entertainment)
  - CMaNGOS classic-db, https://github.com/cmangos/classic-db (GPL-3.0): Ziele von Portalen und
    Teleports, Transport-Spawns und Taktzeiten
  - CMaNGOS mangos-classic, https://github.com/cmangos/mangos-classic (GPL-2.0-or-later):
    Fahrplanmodell, in den SPF-Generatoren nachimplementiert, kein Code übernommen
  - InFlight, https://github.com/LudiusMaximus/InFlight (MIT): Flugzeiten in `Taxi.lua`, der
    MIT-Lizenztext steht im Kopf der Datei
  - Gelände eines lokalen Clients, mit den Werkzeugen von TrinityCore gebacken: vorab berechnete
    Fußwege in `Walks.lua`
  - Gelände eines lokalen WoW-Forever-Clients (1.60.1), gebacken mit TrinityCore,
    https://github.com/TrinityCore/TrinityCore (GPL-2.0-or-later; mit CascLib, MIT, und
    Recast/Detour, zlib) und den Kollisionsgrenzen des Spielers aus benilla-re,
    https://github.com/samwhosung/benilla-re (MIT OR Apache-2.0, nur Werte, kein Code): die
    Gehkarten in `ForeverUI_Navi_Nav/Nav/` (abgeleitete Daten, GPL-3.0-or-later; für die
    Client-Dateien gilt die EULA von Blizzard Entertainment)

## Offene Lizenzfrage

Forever UI ist GPL-3.0-or-later; das Navi enthält GPL-Code eines anderen Autors (Shortest Path
Forever). Der Kern bettet LibEditMode ein, dessen Lizenz nicht GPL-kompatibel ist, und das Navi
läuft als Modul des Kerns (gleicher Lua-Zustand, ruft den Kern auf; in Stufe 2 auch dessen
Positions- und Edit-Mode-Anbindung). Ob Kern und Navi zusammen ein „kombiniertes Werk“ im Sinne
der GPL sind, ist nicht entschieden. In abgeschwächter Form gilt dasselbe für die Klausel von
Ace3 gegen eine eigenständige Ausgabe. Mögliche Wege: eine ausdrückliche Erlaubnis von Cillian
Berragan (Polestar hat ihn für die Nutzung seines Routers gefragt und eine Zusage bekommen), eine
Erlaubnis von p3lim für die Weitergabe neben GPL-Code bzw. eine GPL-kompatible Lizenz, oder
LibEditMode durch eigenen Code ersetzen.

## Fremde Addons

Die Addons aus `ForeverUI/Core/AddonList.lua` (Auctionator, BigWigs, Prat, ...) sind
**nicht** Teil dieses Pakets und werden separat installiert. Forever UI spielt nur Profile
über deren eigene Import-Schnittstellen ein, passt sie optisch an und öffnet ihre
Einstellungen, wenn sie installiert sind. Ist Shortest Path Forever installiert, liest das Navi
nur, ob es geladen ist (dann kein eigener Pfeil); es nutzt weder seine Daten noch seine API.
Den globalen Namen `ShortestPathForeverPathData` belegen die Gehkarten nur während des Ladens von
`ForeverUI_Navi_Nav`; danach hat er wieder seinen alten Inhalt (die Tabelle von SPF oder nil).
