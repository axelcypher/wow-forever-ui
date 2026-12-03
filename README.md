# Forever UI

Eine UI-Suite für **WoW Forever** (Interface `16001`): ein Kern-Addon, nachladbare
Optionen und weitere Module als eigene Addons. Dazu ein Installer, der Profile für
beliebte Addons wie BigWigs einspielt.

## Aufbau

| Ordner | Zweck |
|---|---|
| `ForeverUI/` | Kern: Datenbank (AceDB), Modulsystem, Installer, Voreinstellungen, Oberfläche im Blizzard-Stil, Liste der unterstützten Addons |
| `ForeverUI_Options/` | Inhalt des Optionsfensters, `LoadOnDemand`, lädt erst bei `/fui` |
| `ForeverUI_Skins/` | Modul „Skins“: passt fremde Addons optisch an, wenn sie geladen sind |
| `ForeverUI_Fader/` | Modul „Sichtbarkeit“: blendet Blizzard- und Addon-Fenster je nach Situation weich ein und aus |
| `ForeverUI_Extras/` | Modul „Extras“: ergänzt bestehende UI-Elemente, z. B. Mikromenü-Knöpfe für die Optionen und DungeonJournal, Hintergründe für Aktionsleisten, Aufsitz-Knopf, neue Zauberränge auf die Aktionsleisten übernehmen |
| `ForeverUI_Bars/` | Modul „Leisten“: 1:1-Kopien von Erfahrungs-, Zusatz- und Zauberleiste, frei verschiebbar |
| `ForeverUI_DamageMeter/` | Modul „Schadensmeter“: Kopfzeile unter den Balken, Liste wächst nach oben |
| `ForeverUI_Blocks/` | Modul „Blöcke“: fasst mehrere UI-Elemente zu Blöcken zusammen, die sich als Ganzes verschieben |
| `ForeverUI_Admin/` | Admin-Addon für den Suite-Autor: erfasst die Voreinstellung (nicht im Paket) |
| `tools/` | Hilfsskripte für die Entwicklung (nicht im Paket) |

Alle Suite-Addons landen beim Paketieren als eigene Ordner in **einer** Zip
(`move-folders` in `.pkgmeta`). Die Unter-Addons tragen `## Group: ForeverUI` und
erscheinen in der Addon-Liste eingerückt unter dem Kern.

### Umgang mit fremden Addons

Die Suite liefert keine fremden Addons mit, sie verwaltet sie nur. Die Addons installierst
du ganz normal selbst (z. B. über die CurseForge-App) und hältst sie dort aktuell. In der
Suite gilt:

- **Bibliotheken** (Ace3, LibEditMode) werden eingebettet und beim Paketieren über `externals` geholt.
- **Unterstützte Addons** stehen in `ForeverUI/Core/AddonList.lua`. Der Installer zeigt,
  welche davon installiert sind.
- **Profile** (`ForeverUI/Profiles/Addons/<Addon>.lua`) spielt der Installer über die
  Import-Schnittstelle des jeweiligen Addons ein, aber nur, wenn es installiert ist.
- **Skins** (`ForeverUI_Skins/Addons/<Addon>.lua`) greifen ebenfalls nur bei geladenen Addons.
  Bisher: DungeonJournal (Hauptfenster mit Blizzard-Fensterrahmen ohne Porträt; Inhalt unverändert;
  Questfenster als Abschnitte unter Blizzards Zielverfolgung, bis zum Bildschirmrand und zusammen
  höchstens ein Drittel der Spalte ab ihrer Oberkante; ihre Höhe bleibt unangetastet, mehr Platz
  schafft man im Edit Mode über die Einstellung „Höhe“; abschaltbar im Reiter „Skins“).
  Ein Addon darf mehrere Skin-Dateien haben (`RegisterSkin` sammelt sie in Registrierreihenfolge).

## Optionsfenster

`/fui` öffnet ein Fenster im Blizzard-Stil (Goldrahmen, Steinoptik, Seitenleiste). Die Module
beschreiben ihre Optionen weiterhin als AceConfig-Tabellen (`GetOptions()`); gezeichnet werden
sie aber von `ForeverUI/UI/ConfigWindow.lua` mit Blizzards eigenen Vorlagen
(`ButtonFrameTemplate`, `UICheckButtonTemplate`, `MinimalSliderWithSteppersTemplate`,
`WowStyle1DropdownTemplate` ...). Das Admin-Addon nutzt dasselbe Fenster.
Die Einträge stehen in einem Raster aus zwei Spalten und brechen um, wenn die Zeile voll ist;
`width` wird wie bei AceConfig beachtet (`"full"`, `"double"`, `"normal"` = eine Spalte, `"half"`).
Ohne `width` bekommen kurze Häkchen eine halbe Spalte, Auswahl, Eingabe und Regler eine Spalte,
Knöpfe ihre Beschriftungsbreite, Beschreibungen und Überschriften eine eigene Zeile. Regler haben
Pfeilknöpfe für den feinen Schritt `step` (Ziehen nutzt `bigStep`) und ein Feld für den genauen Wert.
Der Reiter „Profile“ (AceDBOptions) hat zusätzlich „Duplizieren“: Es kopiert das aktive Profil
samt Moduleinstellungen unter einem neuen Namen und wechselt dorthin.
Darunter steht „Automatischer Profilwechsel“ (`ForeverUI/Core/SpecProfiles.lua`, Einstellungen pro
Charakter in `ForeverUI.db.char`): je Talentgruppe (WoW Forever hat eine Spezialisierung pro Klasse
und wechselt über Primär-/Sekundärtalente) ein Profil und optional ein PvP-Profil. Als PvP-Modus
zählen wahlweise Schlachtfeld/Arena und die PvP-Markierung (Kriegsmodus nur, wenn der Client ihn
hat). Gewechselt wird beim Login und wenn sich Talentgruppe oder PvP-Modus ändern, im Kampf erst
danach; ein von Hand gewähltes Profil bleibt bis zur nächsten Änderung.

## Sichtbarkeit (Fader)

Ein Element ist ein Frame mit globalem Namen, egal ob von Blizzard oder einem Addon. Elemente
werden über benannte Sichtbarkeitsregeln gesteuert: Eine Regel schaltet alle ihre Elemente
gemeinsam (z. B. alle Aktionsleisten), ein Element gehört zu höchstens einer Regel.

Unter `/fui` > Sichtbarkeit legst du eine Regel an, indem du einen Frame wählst: per „Frame mit
der Maus wählen“ (Maus über das Fenster, Enter; Pfeil hoch/runter wechselt zum übergeordneten
Frame), aus einer Liste häufiger Frames (auch die Leisten-Kopien der Suite) oder per Namen
(`/fstack` zeigt Namen). Die Regel heißt zunächst wie der Frame und lässt sich auf ihrer Seite
umbenennen. Dort fügst du auf denselben Wegen weitere Frames hinzu (ein Frame aus einer anderen
Regel wird verschoben) oder entfernst sie wieder. Eine Regel ohne Elemente bleibt erhalten;
„Regel löschen“ gibt ihren Frames die ursprüngliche Deckkraft zurück. Einstellungen aus
älteren Versionen (eine Einstellung je Element) werden beim Laden automatisch in je eine Regel
umgewandelt.

Pro Regel wählst du die Sichtbarkeit: immer sichtbar, immer versteckt, nur im Kampf, nur
außerhalb des Kampfes, bei Mausberührung, im Kampf oder bei Mausberührung, oder eigene Bedingungen.
Bei eigenen Bedingungen bestimmt die erste zutreffende die Deckkraft. Bedingungen: Kampf, Ruhezone, Gebietstyp (offene
Welt, Dungeon, Schlachtzug, Schlachtfeld, Arena, Szenario), Gebiets- und Teilgebietsname,
in Gebäuden, Reittier, Fliegen, Schwimmen, Bewegung, Gruppe, Schlachtzugsgruppe, Ziel,
tot/Geist, Fahrzeug, Tarnung, AFK, Maus über einem der Elemente (die Maus über einem Element
blendet die ganze Gruppe ein), Haustierkampf. Jede Bedingung lässt
sich umkehren („wenn nicht …“). Weitere Bedingungen meldet man mit
`Fader:RegisterCondition` in `ForeverUI_Fader/Conditions.lua` an.

Pro Regel gibt es eine Verzögerung beim Ausblenden (0–10 Sekunden); kommt die Maus vorher
zurück, bleibt die Gruppe ohne Flackern sichtbar.

**Blöcke** (nur mit `ForeverUI_Blocks`): Für jeden neuen Block legt die Sichtbarkeit einmal eine
Regel mit dem Namen des Blocks an (Modus „immer sichtbar“, ändert also nichts); löscht man sie,
kommt sie nicht wieder. Blöcke stehen auch in der Liste häufiger Frames („Block: <Name>“). Ein
Block als Element steuert alle seine Mitglieder; die Maus zählt auch in den Lücken zwischen ihnen
als „über dem Block“. Vorrang: Steckt ein Mitglied selbst in einer eingeschalteten Regel, folgt
es dieser; die Seite der Block-Regel weist darauf hin. Umbenennen des Blocks benennt seine Regel
mit um, solange man sie nicht selbst umbenannt hat; Löschen des Blocks entfernt ihn aus allen
Regeln (seine Regel fällt weg, wenn sie dadurch leer ist). Ohne das Addon gelten Block-Elemente
als nicht gefunden.

Der Fader ändert nur die Deckkraft (auch im Kampf erlaubt); ausgeblendete Elemente bleiben
anklickbar.

## Leisten

`ForeverUI_Bars` ersetzt Blizzards Erfahrungs-/Zusatzleiste und die Zauberleiste des Spielers
durch eigene Frames mit denselben Grafiken, Maßen und Regeln wie im Forever-Client
(Quelle: `Gethe/wow-ui-source`, Branch `forever`). Die Kopien heißen `ForeverUIStatusBarMain`,
`ForeverUIStatusBarSecondary` und `ForeverUICastBar` und lassen sich verschieben, skalieren
und mit dem Fader ausblenden.

- Position: unter `/fui` > Leisten pro Leiste Ankerpunkt, horizontaler und vertikaler Regler
  sowie „Position zurücksetzen“, oder im Edit Mode (Esc > Edit Mode): Leiste anklicken und
  ziehen; der Dialog daneben bietet Koordinaten und die Skalierung. Beide Wege schreiben
  dieselbe Position ins Suite-Profil (`ForeverUIDB`), daher erfasst sie auch die
  Admin-Voreinstellung. Edit-Mode-Layouts spielen dafür keine Rolle: eine Position pro Profil.

- Welche Leiste oben steht, entscheidet wie bei Blizzard die Priorität: Ehre > Ruf > Erfahrung.
  Im Forever-Client ist die Erfahrung daher die Zusatzleiste, sobald ein Ruf beobachtet wird.
- Blizzards Originale werden beim Laden stillgelegt. Schaltet man eine Kopie aus, kommt das
  Original erst nach `/reload` zurück.
- Auch im Edit Mode bleiben die Originale verborgen und lassen sich nicht anwählen, solange die
  Kopie eingeschaltet ist (die Häkchen für Zauberleiste und zweite Statusleiste im
  Edit-Mode-Fenster zeigen dann nichts an); ist die Kopie aus, verhält sich der Edit Mode wie gewohnt.
- Noch nicht übernommen: Gewinn-/Levelaufstieg-Animationen, Partikeleffekte der Zauberleiste
  und die Stufen aufladbarer Zauber.

## Positionen eigener Elemente

`ForeverUI/Core/Positions.lua` verwaltet die Positionen aller eigenen Frames der Suite. Ein Modul
meldet ein Element mit `FUI.Positions:Register(key, frame, getPosition, default, extra)` an
(gespeichert wird `{ point, x, y }` relativ zu `UIParent`) und bekommt mit
`FUI.Positions:GetOptionsArgs(key)` die Regler für seine Optionen. Die Edit-Mode-Anbindung
übernimmt [LibEditMode](https://github.com/p3lim-wow/LibEditMode) (eingebettet im Kern,
`ForeverUI/Libs/LibEditMode`); fehlt die Bibliothek, bleiben die Regler.
Mit `FUI.Positions:SetOwner(key, owner)` übernimmt ein anderer Teil der Suite (die Blöcke) die
Positionierung eines Elements: `Apply` ruft dann den Besitzer auf, die Auswahl im Edit Mode ist
verborgen und die Regler sind mit dem Hinweis „Positioniert durch …“ gesperrt.
Die Frame-Auswahl per Maus liegt ebenfalls im Kern (`ForeverUI/UI/FramePicker.lua`,
`FUI.UI:StartFramePicker(callback, filter)`) und wird von Sichtbarkeit und Blöcken genutzt.

## Blöcke

Ein Block (`ForeverUI_Blocks/`, Reiter „Blöcke“) fasst mehrere UI-Elemente zusammen. Im Edit
Mode verschiebt er sich als Ganzes und lässt sich nicht auseinanderziehen; auch die Regler
„Position“ auf seiner Seite verschieben den ganzen Block.

- **Anlegen:** Unter `/fui` > Blöcke einen Frame wählen (per Maus, aus der Liste der eigenen
  Elemente der Suite oder per Namen) und „Block anlegen“; ohne Frame entsteht ein leerer Block.
  Der Block beginnt dort, wo der erste Frame gerade steht.
- **Anordnen:** Auf der Seite des Blocks hat jedes Element Zeile und Spalte (je 1–8),
  Ankerpunkt und Versatz (±200). Spaltenbreite und Zeilenhöhe richten sich nach dem größten
  Element, leere Zeilen/Spalten fallen weg, dazwischen liegen Spalten- und Zeilenabstand.
  Versteckte Elemente behalten ihren Platz.
- **Keine doppelte Skalierung:** Die Elemente werden nicht umgehängt, sondern nur an
  unsichtbare Zellen des Blocks verankert. Ihre eigene Skalierung bleibt, der Block selbst hat
  keine.
- **Eigene Elemente der Suite** (Leisten, Zauberleiste, Aufsitz-Knopf): Solange sie in einem
  Block stecken, sind ihre eigenen Positionsregler gesperrt und sie sind im Edit Mode nicht
  einzeln anwählbar. Nach dem Entfernen kommen sie an ihre gespeicherte Position zurück.
- **Fenster anderer Addons:** Ihre alten Ankerpunkte merkt sich der Block bis zum Entfernen
  (nur im Speicher, nicht über `/reload` hinweg). Verankert das Addon sein Fenster neu, setzt
  der Block es sofort zurück. Fenster, deren Größe sich nur aus ihren Ankern ergibt, werden
  übersprungen und auf der Seite des Blocks als Warnung angezeigt.
- **Grenzen:** Blizzard-Frames (Aktionsleisten, Mikromenü, Taschen, Zielverfolgung, Buffs,
  Minimap, Einheitenfenster ...) können nicht in einen Block, weil Blizzards Edit Mode sie
  positioniert; die Auswahl per Maus markiert sie rot. Ein Frame gehört zu höchstens einem
  Block, Blöcke enthalten keine Blöcke. Blöcke mit geschützten Elementen (z. B. Aufsitz-Knopf)
  ändern sich im Kampf nicht, Änderungen folgen nach dem Kampf.

**Im Edit Mode** öffnet ein Klick auf den Block einen Dialog wie bei Blizzards Systemen (Titel
= Name des Blocks): Spalten- und Zeilenabstand, darunter je Element ein ausklappbarer
Abschnitt mit Ankerpunkt, Zeile, Spalte, horizontalem und vertikalem Versatz, bei eigenen
Elementen der Suite mit Skalierungsregler auch die Skalierung. Es sind dieselben Werte wie in
den Optionen. „Auf Standard zurücksetzen“ setzt Abstände, Ankerpunkte, Versatz und
Skalierung zurück, Zeilen und Spalten bleiben. „Element hinzufügen (Maus)“ startet die
Frame-Auswahl (Maus über das Element, Enter); „In Forever UI bearbeiten“ öffnet die Seite des
Blocks. Entfernen lassen sich Elemente nur in den Optionen.

**An einen Frame hängen:** Statt frei zu stehen, kann ein Block an einem anderen Frame hängen,
typischerweise an einem Blizzard-System (Aktionsleiste 1–8, Haltungs- und Begleiterleiste,
Mikromenü, Taschen, Zielverfolgung, Minimap, Spieler-, Ziel- und Fokusfenster, Buffs,
Debuffs, Chatfenster), aber auch an eigenen Elementen, Fenstern anderer Addons oder anderen
Blöcken. Verankert wird nur der Block selbst (Ankerpunkt am Block, Punkt am Frame, Versatz
±500); verschiebt man den Frame in Blizzards Edit Mode, wechselt das Layout oder die
Spezialisierung, folgt der Block von selbst. Einstellbar auf der Seite des Blocks im
Abschnitt „An Frame hängen“ (Liste häufiger Frames, Auswahl per Maus oder Frame-Name) und im
Edit-Mode-Dialog (Abschnitt „An Frame hängen“, Schaltfläche „An Frame hängen (Maus)“).
Solange der Block hängt, sind seine Positionsregler gesperrt; im Edit Mode bleibt er anwählbar,
und Ziehen ändert den Versatz zum Frame, statt ihn abzulösen. Nicht erlaubt sind die eigenen
Elemente des Blocks, UIParent und alles, was schon vom Block abhängt (Schleifen, auch über
mehrere Blöcke). Fehlt der Frame (Addon nicht geladen), steht der Block an seiner eigenen
Position, mit Warnung auf seiner Seite und einmal im Chat; taucht der Frame später auf, hängt
er sich wieder an. Ausschalten von „Angehängt“ lässt den Block an seiner jetzigen Stelle stehen.

Gespeichert wird im AceDB-Namespace `Blocks` des Suite-Profils (Profilwechsel und
Voreinstellung nehmen die Blöcke mit).

## Hintergründe für Aktionsleisten

Unter `/fui` > Extras > Hintergründe für Aktionsleisten wählst du pro Blizzard-Aktionsleiste
(Aktionsleiste 1 bis 8, Haltungs- und Begleiterleiste) einen Hintergrund: keinen oder eine
Vorlage. „Blizzard (Mikromenü)“ zeichnet denselben Rahmen und Hintergrund wie das Mikromenü,
„Blizzard (Taschenleiste)“ nur den Rahmen der Taschenleiste (Atlanten und Abstände aus
`Gethe/wow-ui-source`, Branch `forever`). Der Hintergrund ist ein eigener Frame an `UIParent`,
an der Leiste verankert; er folgt Größe (Edit Mode: Symbolgröße, Abstand, Zeilen), Sichtbarkeit
und Deckkraft der Leiste, auch dem Fader. Blizzards Leisten selbst bleiben unangetastet.
Weitere Vorlagen meldet man mit `ns.ActionBarBackgrounds:RegisterPreset` in
`ForeverUI_Extras/Features/ActionBarBackgrounds.lua` an.

## Aufsitz-Knopf

Ein Knopf (Extras > Aufsitz-Knopf), der aufsitzt. Wo kein Reittier geht (in Gebäuden, im Kampf,
beim Schwimmen, ohne Reittier oder ohne Reitfertigkeit), wirkt er stattdessen die
Ausweichfähigkeit; ist man schon aufgesessen, sitzt er ab. Einstellungen unter `/fui` > Extras >
Aufsitz-Knopf:

- **Knopf anzeigen**: blendet den sichtbaren Knopf aus; die Tastenbelegung funktioniert weiter.
- **Rahmen**: „Aktionsknopf“ (Standard), „Keiner“ (nur das Symbol) oder einer der Hintergründe
  der Aktionsleisten (Mikromenü, Taschenleiste), der zusätzlich wie an einer Leiste um den Knopf
  liegt; wirkt sofort, auch im Kampf.
- **Reittier**: eines der Reittiere, die der Charakter gesammelt hat (Standard: keins).
- **Ausweichfähigkeit**: „Klassenfähigkeit“ (Standard), „Keine“ oder „Eigener Zauber“ (Name
  oder ID). Klassenfähigkeiten: Druide Wasser-, Reise- bzw. Katzengestalt, Schamane
  Geisterwolf, Jäger Aspekt des Geparden, Schurke Sprinten, Magier Blinzeln; die übrigen Klassen
  haben keine (Klassenreittiere von Paladin und Hexenmeister stehen in der Reittierliste).
  Genutzt wird nur, was der Charakter gelernt hat. Die Tabelle steht oben in
  `ForeverUI_Extras/Features/MountButton.lua`.
- **Position** und **Skalierung**: Regler auf der Seite oder im Edit Mode (Knopf anklicken und ziehen).

Eine Taste legst du unter Esc > Optionen > Tastaturbelegung > AddOns > „Forever UI: Aufsitzen“
fest; sie steht dann auch auf dem Knopf. Technisch ist der Knopf ein sicherer Makro-Knopf
(`ForeverUIMountButton`, auch im Fader wählbar) mit
`/dismount [mounted]`, `/stopmacro [mounted]` und
`/cast [outdoors,nocombat,noswimming] <Reittier>; <Ausweichfähigkeit>`. Das Makro wird nur
außerhalb des Kampfes neu gebaut; Änderungen im Kampf greifen danach. Die Auswahl von Reittier
und Ausweichfähigkeit läuft über `ResolveMount()` und `ResolveFallback()`, dort setzt später
ein Regelsystem an.

## Neue Zauberränge auf Aktionsleisten

Lernst du einen neuen Zauberrang (meist beim Lehrer), sucht das Feature (Extras > Neue
Zauberränge auf Aktionsleisten, standardmäßig an) auf deinen Aktionsleisten nach niedrigeren
Rängen desselben Zaubers. Einstellung „Wenn ein neuer Rang gelernt wird“: **Nachfragen**
(Standard; ein Dialog listet die Zauber, z. B. „Frostblitz (Rang 3 auf 4): 2 Plätze“, mit
„Ersetzen“ und „Behalten“, Esc = Behalten), **Automatisch ersetzen** (mit Hinweis im Chat) oder
**Nie**. Mehrere Ränge eines Lehrerbesuchs ergeben eine Abfrage. Im Kampf wird nichts geändert:
im Kampf gelernte Ränge werden danach abgefragt, „Ersetzen“ im Kampf greift nach dem Kampf.
Ersetzt werden nur Plätze, die noch den alten Rang tragen (Aktionsplätze 1–120 und 145–180,
nicht die Begleiterleiste). Code: `ForeverUI_Extras/Features/SpellRankUpdate.lua`.

## Schadensmeter

`ForeverUI_DamageMeter` verschiebt in Blizzards eingebautem Schadensmeter die Kopfzeile an den
unteren Rand und lässt die Balkenliste von unten nach oben wachsen. Die Liste ist genau so
hoch wie ihre Einträge (Anzahl x Balkenhöhe + Abstand, aus Blizzards eigenen Gettern) und wird
nach jedem Refresh des Fensters nachgeführt, auch im Kampf. Gemessen wird dabei nichts, und
an Blizzards Frames setzt das Modul nur Anker und Höhe (die Meter-Werte sind im Kampf geschützt).
Passt die Liste nicht mehr ins Fenster, lässt sie sich scrollen.

## Voreinstellung (Admin-Addon)

Die Voreinstellung legt fest, wie die Suite bei Spielern nach dem Installer aussieht. Sie
umfasst die Einstellungen der Suite (mit den Positionen der Suite-Elemente), das Edit-Mode-
Layout (Positionen der Blizzard-Elemente) und Einstellungen fremder Addons (mit deren
Fensterpositionen). Welche gespeicherten Daten eines Addons als Einstellung gelten, steht unter
`settings` in `ForeverUI/Core/AddonList.lua`; Preise, Taschen-Inhalte, Chat-Verläufe usw.
bleiben draußen.

1. Im Spiel alles einstellen, dann `/fuiadmin` > „Erfassen und neu laden“.
2. Im Repo die Voreinstellung übernehmen (PowerShell):

   ```powershell
   .\tools\import-preset.ps1 -WoWPath "<WoW-Ordner>\_forever_"
   ```

   Das schreibt `ForeverUI/Presets/Default.lua`.
3. Spieler übernehmen sie im Installer (`/fui install`) unter „Forever-UI-Voreinstellung“.
   Fremde AceDB-Addons (Prat, BigWigs, Masque, HandyNotes, DynamicCam) bekommen dabei ein
   eigenes Profil „Forever UI“, bei den übrigen wird der Inhalt der Einstellungen ersetzt.
   Das Edit-Mode-Layout kommt als Konto-Layout „Forever UI“ dazu. Danach die UI neu laden.

Das Admin-Addon `ForeverUI_Admin` ist nur für dich als Autor und steht in `.pkgmeta` unter
`ignore`, landet also nicht im Paket.

## Befehle im Spiel

- `/fui` oder `/foreverui`: Optionen öffnen
- `/fui install`: Installer öffnen (startet beim ersten Login automatisch)
- `/fuiadmin`: Admin-Addon öffnen (nur mit `ForeverUI_Admin`)

## Entwicklung

1. Bibliotheken holen (Git Bash):

   ```bash
   bash tools/fetch-libs.sh
   ```

2. Addons in den AddOns-Ordner von WoW Forever verlinken (PowerShell, Pfad anpassen):

   ```powershell
   .\tools\link-addons.ps1 -AddOnsPath "<WoW-Ordner>\_forever_\Interface\AddOns"
   ```

   Danach reicht im Spiel ein `/reload`, um Änderungen zu sehen.

3. Optional ein Paket bauen wie im Release (BigWigs-Packager, ohne Upload):

   ```bash
   bash tools/build.sh
   ```

### Neues Addon-Profil

1. In dem Addon das Profil exportieren.
2. `ForeverUI/Profiles/Addons/BigWigs.lua` als Vorlage kopieren, den Exportstring
   einsetzen und `apply` an die Import-Schnittstelle des Addons anpassen.
3. Die Datei in `ForeverUI/ForeverUI.toc` eintragen.

### Neuer Skin

1. `ForeverUI_Skins/Addons/Auctionator.lua` als Vorlage kopieren.
2. Die Datei in `ForeverUI_Skins/ForeverUI_Skins.toc` eintragen und das Addon unter
   `## OptionalDeps` aufnehmen.

### Neues Modul-Addon

Ordner `ForeverUI_<Name>/` mit TOC (`## Dependencies: ForeverUI`, `## Group: ForeverUI`)
anlegen, darin `ForeverUI:NewSuiteModule("<Name>")` aufrufen und den Ordner unter
`move-folders` in `.pkgmeta` ergänzen.

## CI und Release

CI-Standard WoW (GitHub-hosted Runner, ein neuer Lauf bricht den laufenden ab):

| Ereignis | Was passiert |
| --- | --- |
| PR gegen `dev` oder `main`, Push auf `dev`/`main` | `.github/workflows/ci.yml`: luacheck mit den WoW-Globals, TOC-Check (`## Interface` gesetzt, `## Version` vorhanden), Offline-Tests aus `tools/tests/`, Testpaket per BigWigs-Packager als Artefakt des Laufs |
| Tag `v*` auf `main` | `.github/workflows/release.yml`: TOC-Check gegen den Tag, Packager baut die Zip mit den Bibliotheken aus `.pkgmeta` und legt ein GitHub-Release mit dem Abschnitt aus `CHANGELOG.md` an |

Feature-PRs gehen nach `dev`, `main` bekommt nur PRs aus `dev`. Uploads zu CurseForge oder Wago
gibt es nicht. Lokal prüfen:

```bash
luacheck .
python tools/check-toc.py
```

Die WoW-Globals für luacheck stehen in `tools/luacheck/wow_globals.lua` (aus
[Ketho/BlizzardInterfaceResources](https://github.com/Ketho/BlizzardInterfaceResources), Branch
`forever`). Neu erzeugen mit `python tools/luacheck/update-wow-globals.py --branch forever`; was dort
fehlt, steht als Ergänzung in `.luacheckrc`.

## Offen

- Exportstrings für die Profile hinterlegen. Bisher gibt es nur die BigWigs-Vorlage, noch ohne Profil.
- Lizenz für das Projekt festlegen (`LICENSE.md`).
