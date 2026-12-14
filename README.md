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
| `ForeverUI_Extras/` | Modul „Extras“: ergänzt bestehende UI-Elemente, z. B. Mikromenü-Knöpfe für die Optionen und DungeonJournal, Hintergründe für Aktionsleisten, Aufsitz-Knopf, neue Zauberränge auf die Aktionsleisten übernehmen, Totemleiste im Vordergrund |
| `ForeverUI_Bars/` | Modul „Leisten“: 1:1-Kopien von Erfahrungs-, Zusatz- und Zauberleiste, frei verschiebbar |
| `ForeverUI_DamageMeter/` | Modul „Schadensmeter“: Kopfzeile unter den Balken, Liste wächst nach oben |
| `ForeverUI_Blocks/` | Modul „Blöcke“: fasst mehrere UI-Elemente zu Blöcken zusammen, die sich als Ganzes verschieben |
| `ForeverUI_Auctions/` | Modul „Auktionshaus“: findet Auktionen unter dem Händler-Verkaufspreis, jeder Kauf ein eigener Klick |
| `ForeverUI_Navi/` | Modul „Navi“: schnellste Route zu einem Ziel mit Schiffen, Zeppelinen, Flügen, Portalen und den eigenen Reit- und Reisefähigkeiten (Planer aus Shortest Path Forever) |
| `ForeverUI_Navi_Data/` | Routendaten des Navis (aus Shortest Path Forever), `LoadOnDemand`, lädt erst beim ersten Plan |
| `ForeverUI_Navi_Nav/` | Gehkarten des Navis für echte Fußwege (aus Shortest Path Forever, rund 23 MB, nicht im Repo: `.pkgmeta` bzw. `tools/fetch-libs.sh nav`), `LoadOnDemand` |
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

## Totemleiste im Vordergrund

Blizzards Totemleiste der Schamanen (`MultiCastActionBarFrame`, Knöpfe `MultiCastActionButton1..n`)
liegt in Strata MEDIUM und wird dort von anderen Fenstern verdeckt, z. B. vom Rahmen von HealKit.
Das Feature (Extras > Totemleiste im Vordergrund, standardmäßig an) hebt die Leiste samt Knöpfen auf
HIGH; was schon höher liegt (Aufklappmenü), bleibt. Gesetzt wird beim Betreten der Welt, wenn die
Leiste sich aufbaut oder einblendet, im Kampf erst danach. Ausschalten stellt die alte Strata wieder
her. Code: `ForeverUI_Extras/Features/TotemBarOnTop.lua`.

## Schadensmeter

`ForeverUI_DamageMeter` verschiebt in Blizzards eingebautem Schadensmeter die Kopfzeile an den
unteren Rand und lässt die Balkenliste von unten nach oben wachsen. Die Liste ist genau so
hoch wie ihre Einträge (Anzahl x Balkenhöhe + Abstand, aus Blizzards eigenen Gettern) und wird
nach jedem Refresh des Fensters nachgeführt, auch im Kampf. Gemessen wird dabei nichts, und
an Blizzards Frames setzt das Modul nur Anker und Höhe (die Meter-Werte sind im Kampf geschützt).
Passt die Liste nicht mehr ins Fenster, lässt sie sich scrollen.

## Auktionshaus

`ForeverUI_Auctions` sucht Auktionen, die weniger kosten, als ein Händler für den Gegenstand
zahlt. Am Auktionshaus hängt rechts neben Blizzards Fenster ein eigenes, kompaktes Panel (in
Blizzards Reiter wird nichts eingebaut, das Fenster selbst bleibt unverändert). Ist es
geschlossen oder „automatisch zeigen“ aus, öffnet ein Münzknopf neben dem Auktionshaus es.

- **Vollscan:** liest das ganze Auktionshaus auf einmal (`C_AuctionHouse.ReplicateItems`). Der
  Server erlaubt das nur selten (bei Blizzard alle 15 Minuten) und meldet eine Ablehnung nicht;
  das Panel zeigt daher die eigene Wartezeit und nach 60 Sekunden ohne Antwort einen Hinweis.
  Umschalt-Klick versucht es trotzdem. Ausgewertet wird in Zeitscheiben ohne Ruckler, fehlende
  Gegenstandsdaten werden nachgeladen. Startet ein anderes Addon (z. B. Auctionator) einen
  Vollscan, liest das Panel dessen Ergebnis mit.
- **Filter:** Eine Auktion zählt, wenn ihr Stückpreis (Sofortkauf / Menge) unter dem
  Händlerpreis liegt. Je Gegenstand eine Zeile mit Menge, billigstem Stückpreis, Händlerpreis
  und Gewinn (Händlerpreis x Menge minus Kaufpreis), nach Gewinn sortiert. Mindestgewinn und
  Mindestprozent wirken sofort ohne neuen Scan. Rechtsklick auf eine Zeile ignoriert den
  Gegenstand (Ignorierliste für alle Charaktere, leeren über das Menü oder die Optionen).
- **Kaufen:** Klick auf eine Zeile sucht gezielt nach dem Gegenstand und zeigt die Auktionen
  unter Händlerpreis. Einzelauktionen haben je einen Knopf „Kaufen“ (ein Klick = ein Kauf).
  Bei Massenware steht die gewinnbringende Menge vorbelegt im Mengenfeld; „Kaufen“ fragt den
  verbindlichen Preis an, „Jetzt kaufen“ zeigt Gesamtpreis und Gewinn und kauft erst beim
  zweiten Klick. Liegt der verbindliche Preis nicht mehr unter dem Händlerwert, bricht das
  Panel ab. Nichts wird automatisch gekauft; die Drosselung des Auktionshauses sperrt die
  Knöpfe, bis es wieder bereit ist. Unten zählt das Panel die Sitzung mit (bezahlt,
  Händlerwert, Gewinn).
- **Händler:** Optional erscheint neben dem Händlerfenster der Knopf „AH-Käufe verkaufen“. Er
  verkauft mit einem Klick die über das Panel gekauften Mengen (je Charakter gemerkt), nur ganze
  Stapel bis zur gekauften Menge, nacheinander mit kurzer Pause.

Einstellungen im Reiter „Auktionshaus“: Mindestgewinn (Silber), Mindestprozent, Panel
automatisch zeigen, Verkaufsknopf beim Händler, Ignorierliste und Sitzung zurücksetzen.
Code: `ForeverUI_Auctions/` (Scan in `Auctions.lua`, Kaufen in `Buy.lua`, Panel in `Panel.lua`,
Händler in `Merchant.lua`).

## Navi

`ForeverUI_Navi` plant die schnellste Route zu einem Ziel, auch über Kontinente: Fußwege,
bekannte Flugpunkte, Schiffe, Zeppeline, Aufzüge, die Tiefenbahn, Portale, Ruhestein und
Klassenteleports, mit Fraktion und Abklingzeiten. Planer und Daten stammen aus
[Shortest Path Forever](https://github.com/cjber/shortest-path-forever) von Cillian Berragan
(GPL-3.0-or-later); was genau übernommen und geändert wurde, steht in
`ForeverUI_Navi/NOTICE.md`.

**Stand: Stufe 1.** Ziel per **Umschalt-Klick auf die Weltkarte**; die Schritte mit
Ankunftszeit erscheinen im Chat. `/fui navi` zeigt die Route erneut (vom aktuellen Standort),
`/fui navi status` das Geschwindigkeitsprofil, die bekannten Flugpunkte und den Bindepunkt,
`/fui navi clear` löscht das Ziel. Pfeil, Linien und Schrittliste: siehe **Anzeige** unten;
Ortssuche und Questziele: siehe **Suche und Quests**.

**Geschwindigkeitsprofil** (`ForeverUI_Navi/Profile.lua`): Jeder Fußweg wird mit der
Geschwindigkeit bepreist, die der Charakter dort hat. Draußen zählt das Schnellste aus Laufen,
Reittier (Reiten 60 % bzw. 100 %, nur mit Reittier in der Sammlung; Forever hat keine 40-%-Stufe
und kein Fliegen), Geisterwolf, Aspekt des Geparden bzw. des Rudels und Reisegestalt; drinnen
Laufen, Geisterwolf und Gepard; im Wasser Schwimmen und Wassergestalt. Kurze Spurts zählen
nicht. Vor jedem Fußweg nach einem Transport, Flug, Portal oder Teleport kostet das Aufsitzen
(bzw. die Gestalt) Zeit; kurze Wege läuft man lieber. Gemessene Geschwindigkeiten
(`GetUnitSpeed`, nur außerhalb des Kampfes, aufgesessen, in Gestalt oder mit Aspekt) ersetzen
die Nennwerte und decken Sporen, Talente und Forever-Boni ab; sie gelten pro Charakter. So
nimmt das Navi mit 60 % die Route mit Flug und mit 100 % den direkten Ritt, wenn der schneller
ist. Fußwege kennen gelaufene Yards (Wasser zählt mit dem Schwimmfaktor der Gehkarte, damit
Wege nicht durchs Wasser führen), aber nicht drinnen/draußen: Die Gehkarten unterscheiden nur
Boden, Wasser, steilen Boden und Stockwerke. Bis es dafür Daten gibt, gelten alle Fußwege als
draußen.

Flugpunkte lernt das Navi beim Öffnen der Flugkarte am Flugmeister (pro Charakter); ohne
Besuch plant es keine Flüge. Den Bindepunkt merkt es sich beim Binden oder nach dem ersten
Ruhestein. Abfahrten von Schiffen und Zeppelinen werden mit der halben Taktzeit geschätzt.

Optionen unter `/fui` > Navi: **Planen als** (automatisch oder festes Profil, pro Charakter),
**Aspekt des Geparden zählen** (Standard an), **Ruhestein benutzen**, **Teleports benutzen**,
**Bezahlte Flüge meiden**.

**Anzeige** (`ForeverUI_Navi/UI/`), sie folgt nur den Rückrufen des Navis (`RouteChanged`,
`LegChanged`, `Arrived`):
- **Pfeil** (`ForeverUINaviArrow`): zeigt zum nächsten Wegpunkt, darunter Restweg, aktueller
  Schritt und Ankunftszeit. Im Flug oder an Bord kein Pfeil, sondern „Flug nach X – mm:ss“; am
  Anleger die Abfahrt, bei Teleports „Jetzt wirken“. In Instanzen (keine Position) ausgeblendet.
  Rechtsklick öffnet das Menü: Route neu planen, Ziel löschen, Planen als, Anzeige-Schalter,
  Optionen.
- **Weltkarte**: eine Linie je Schritt mit dunklem Rand, Farbe nach Art (Fußweg gold, Flug blau,
  Schiff/Zeppelin/Tram/Aufzug grün, Portal violett, Ruhestein orange), erledigte Schritte blass,
  dazu eine Zielnadel. Ohne Datenprovider und Pins: zwei eigene Frames auf der Leinwand, von der
  Karte wird nur gelesen (die Gamepad-Oberfläche von Forever läuft sonst durch Addon-Pins und wird
  blockiert, siehe SPF).
- **Minimap**: das nächste Stück des aktuellen Fußwegs, beschnitten auf runde, eckige oder
  gemischte Minimaps (`GetMinimapShape`), auch mit gedrehter Minimap.
- **Schrittliste** (`ForeverUINaviSteps`): kompaktes Fenster im Tooltip-Stil mit Ziel, gesamter
  Ankunftszeit und Menüknopf; eine Zeile je Schritt mit Farbbalken, Symbol, kurzem Text
  („Reite nach Ratschet“, „Schiff nach Beutebucht (Abfahrt in 1:20)“) und Dauer; der aktuelle
  Schritt ist hervorgehoben, erledigte sind grau. Öffnet sich bei jeder neuen Route und schließt
  sich, wenn das Ziel erreicht oder gelöscht ist.

Pfeil und Schrittliste lassen sich im Edit Mode verschieben und skalieren (oder per Regler in den
Optionen) und sind über ihre globalen Namen für Sichtbarkeit (Fader) und Blöcke wählbar. Optionen
unter `/fui` > Navi > **Anzeige**: Pfeil, Weltkarte, Minimap, Schrittliste (je an/aus),
Schrittliste bei neuen Routen öffnen, **Kartenklick** (Taste: automatisch, Umschalt, Alt,
Alt+Umschalt) und **Ankunftsabstand**.

**Suche und Quests** (`ForeverUI_Navi/UI/Search.lua`, `ForeverUI_Navi/QuestTargets.lua`):
- **Suchleiste auf der Weltkarte** (`ForeverUINaviSearch`, oben rechts auf der Kartenfläche): Ort
  oder Quest eintippen, darunter erscheinen bis zu zwölf Vorschläge mit Symbol und Art (Gebiet,
  Stadt, Teilgebiet, Flugmeister, Dungeon, Schlachtzug, Hafen, Zeppelinturm, Aufzug, Portal, Quest).
  Hoch/Runter wählt, Eingabe oder Klick startet das Navi, Escape schließt. Gesucht wird in den
  Karten des Clients (Zonen, Städte, Höhlen- und Gebäudekarten), in den Navi-Daten (Flugmeister der
  eigenen Fraktion, Instanzeingänge, Häfen und Zeppelintürme mit ihren Zielen, Aufzüge, Portale)
  und im Questlog. Namen in der Sprache des Clients und englisch (Zonen, Flugmeister, Instanzen),
  Umlaute und Akzente egal („Dusterwald“, „Duesterwald“, „Düsterwald“), ein Tippfehler und
  ausgelassene Buchstaben werden verziehen. Ziel einer Zone ist ihr Flugmeister der eigenen
  Fraktion (bekannte zuerst), sonst die Mitte der Karte; Städte und Höhlen: die Mitte ihrer Karte;
  Flugmeister, Anleger, Portale und Instanzeingänge: ihr Punkt. Ohne Text zeigt die Liste die
  Quests im Log; Rechtsklick, der Knopf „+“ oder Tab klappt die Ziele einer Quest auf („8 X
  getötet“, „Abgabe“), ein Klick auf die Quest selbst nimmt das nächste offene Ziel bzw. die Abgabe.
  Eigener Frame unter UIParent, nur an die Karte geheftet (kein Datenprovider, kein Pin).
- **Rechtsklick-Menüs** im Questlog und in der Zielverfolgung: „Zum Ziel navigieren“ (bei mehreren
  offenen Zielen ein Untermenü) und „Zur Abgabe navigieren“ (`Menu.ModifyMenu` mit den Tags
  `MENU_QUEST_MAP_LOG_TITLE` und `MENU_QUEST_OBJECTIVE_TRACKER`).
- **API**: `FUI.Navi:SetQuestDestination(questID [, objectiveIndex | "turnin"])`, ohne zweiten Wert
  die Abgabe einer fertigen Quest bzw. das erste offene Ziel. `SetDestination`/`SetWorldDestination`
  nehmen zusätzlich `opts` (`z`, `prefer = "below"`).

Woher die Questpunkte kommen: Der Client liefert je Quest einen Punkt (`C_QuestLog.GetQuestsOnMap`
auf der Karte aus `GetQuestUiMapID`): solange die Quest offen ist, die Mitte des Zielgebiets, ist
sie fertig, den Abgabeort. Eigene Punkte je Ziel und die Form der Zielflächen gibt der Client nicht
heraus. Ersatzweise nimmt das Navi den Abgabe-NPC bzw. das Abgabe-Objekt aus **Forever Quest UI**
(nur gelesen; dessen Daten werden dafür geladen, wenn Forever Quest UI läuft), zuletzt
`C_QuestLog.GetNextWaypoint`. **Höhlen**: Die Punkte haben keine Höhe. Questziele, Höhlenkarten,
Instanzeingänge, Eisenschmiede und Unterstadt planen deshalb mit „unten bevorzugt“: Liegt an der
Stelle eine begehbare Fläche unter dem Gelände, endet der Weg auf der tiefsten davon und führt durch
den Eingang statt auf den Berg darüber (`WalkSearch.FloorFor`); sonst gilt wie bisher die billigste
Fläche an der Stelle.

Optionen unter `/fui` > Navi > **Ziele**: Suchleiste auf der Weltkarte, Einträge im Questmenü (je
an/aus). Lange Ziele stehen abgeschnitten in der Schrittliste, der ganze Name im Tooltip.

**Shortest Path Forever**: Ist SPF installiert, plant es auf seiner eigenen Taste (Standard
Umschalt) eine eigene Reise. Die Taste „automatisch“ des Navis nimmt dann die Taste, die SPF nicht
benutzt (bei SPF auf Umschalt also Alt-Klick; Alt+Umschalt hilft nicht, SPF prüft nur, ob Umschalt
gedrückt ist). Beim ersten Login mit SPF erklärt ein Hinweis im Chat, wo sich beide Tasten
umstellen lassen. Mit **Anzeige von Shortest Path Forever nutzen** (nur sichtbar, wenn SPF
geladen ist) zeichnet das Navi keinen eigenen Pfeil und keine Linien.

Daten: `ForeverUI_Navi_Data` (rund 390 KB, unverändert aus SPF) liegt im Repo und lädt erst beim
ersten Plan oder am Flugmeister.

**Echte Fußwege.** Die Gehkarten von SPF (Ordner `Nav/`, Kollisionskarten der Kontinente,
rund 23 MB) liegen im nachladbaren Addon `ForeverUI_Navi_Nav`, aber **nicht im Repo**: Der
Packager holt beim Release nur diesen Unterordner aus dem SPF-Repo (external
`ForeverUI_Navi_Nav/Nav` in `.pkgmeta`, fest auf Tag `v1.43.14`), lokal holt ihn
`bash tools/fetch-libs.sh nav` per sparse checkout (`.gitignore`d). Toc, `Begin.lua` und
`Register.lua` des Addons liegen im Repo. Der Wege-Router aus SPF (`ForeverUI_Navi/Router/Path*.lua`)
sucht darauf Wege wie SPF: HPA* zwischen Kacheln, ein Raster von knapp 8 Yards darin, Linienglättung.
Ablauf einer Route (`Router/WalkSearch.lua`): sofort eine Schätzung (Wege vom Standort und zum Ziel
Luftlinie mal 1,3, als gerade Linie), dann lädt das Navi einmalig die Gehkarten (ein kurzer
Ruckler, rund 23 MB Speicher), misst die Wege vom Standort und zum Ziel zu allen festen Orten
derselben Landmasse und plant damit, bis der Plan bewiesen ist; zuletzt bekommt jeder Fußweg
seine Wegpunkte. Alles läuft in Coroutinen mit 2,5 ms je Frame (im Kampf pausiert); die Anzeige
bekommt zweimal `RouteChanged` (Schätzung, fertige Route). Unterwegs prüft das Navi fünfmal pro
Sekunde den Fortschritt (nächster Schritt, Ankunft), sucht einen Fußweg neu, wenn man mehr als
40 Yards davon abweicht, und plant die ganze Route neu, wenn man über 250 Yards daneben oder
auf einer anderen Karte ist. Fehlen die Gehkarten, bleiben die Wege geschätzt und gerade.

Die Nav-Dateien sind unverändert und schreiben in SPFs globale Tabelle
`ShortestPathForeverPathData`. `Begin.lua` setzt dafür eine frische Tabelle und merkt sich den
alten Inhalt (die Tabelle eines installierten SPF oder nil), `Register.lua` stellt ihn wieder her
und übergibt die eigene Tabelle an das Navi (`ForeverUI_Navi/NavData.lua`). Ein installiertes SPF
sieht seine Tabelle also nie verändert, und das Navi rechnet nie auf SPFs Daten.
`/fui navi status` zeigt, ob die Gehkarten geladen sind, ihren Speicher und die Zeiten der letzten
Suche.

Offline-Test für Profil, Planer, Folgen, Gehkarten-Übergabe und Wege-Router (beliebiger
Lua-Interpreter 5.1 bis 5.4, aus dem Repo-Wurzelordner): `lua tools/tests/navi_router_test.lua`.
Der Teil mit echten Gehkarten braucht `tools/fetch-libs.sh nav` und entpackt in reinem Lua
(`tools/tests/lib/encoding.lua`), dauert also einige Sekunden.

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
- `/fui navi`: Route zum Navi-Ziel mit Ankunftszeit (`status`, `clear`, siehe Navi)
- `/fuiadmin`: Admin-Addon öffnen (nur mit `ForeverUI_Admin`)

## Entwicklung

1. Bibliotheken und die Gehkarten des Navis holen (Git Bash; `libs` bzw. `nav` holt nur eins davon):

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
| PR gegen `dev` oder `main`, Push auf `dev`/`main` | luacheck mit den WoW-Globals, TOC-Check (`## Interface` gesetzt, `## Version` vorhanden, dazu `tools/check-toc.py`), Offline-Tests aus `tools/tests/`, Testpaket per BigWigs-Packager als Artefakt des Laufs (PR und `dev`) |
| Tag `v*` auf `main` | TOC-Check gegen den Tag, Packager baut die Zip mit den Bibliotheken aus `.pkgmeta` und legt ein GitHub-Release mit dem Abschnitt aus `CHANGELOG.md` an |

Beides steckt im zentralen WoW-Workflow aus [ci-workflows](https://github.com/axelcypher/ci-workflows) (`wow-addon.yml`), den `.github/workflows/ci.yml` aufruft.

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
- Navi Stufe 2: Ortssuche, gelernte Abfahrtszeiten, gemessene Flugzeiten, Gehkarten für echte
  Wege in den Zonen. Die Anzeige (Pfeil, Linien, Schrittliste) ist noch nicht im Spiel getestet.

## Lizenz

Forever UI steht unter der **GNU General Public License, Version 3 oder später**
(GPL-3.0-or-later), Volltext in [`LICENSE`](LICENSE). Der Packager legt eine Kopie in jeden
Addon-Ordner des Pakets (`license-output` in `.pkgmeta`). Das Navi enthält Code und Daten aus
Shortest Path Forever (ebenfalls GPL-3.0-or-later). Eingebettete Bibliotheken und fremde
Quellen: [`ThirdPartyNotices.md`](ThirdPartyNotices.md).
