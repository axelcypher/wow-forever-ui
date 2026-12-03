# Changelog

## Unreleased

- CI nach dem WoW-Standard: luacheck mit WoW-Globals, TOC-Check, Testpaket als Artefakt; Release per Tag ohne Upload zu CurseForge/Wago
- Grundgerüst der Suite: Kern (ForeverUI), Optionen (ForeverUI_Options), Skins (ForeverUI_Skins)
- Liste der unterstützten Addons; der Installer zeigt, welche installiert sind
- Profil-Installer mit Vorlage für BigWigs
- Fader: blendet Blizzard- und Addon-Fenster je nach Situation weich ein und aus, mit Frame-Auswahl per Maus
- Extras: Knopf im Mikromenü, der die Optionen öffnet
- Extras: Mikromenü-Knopf für DungeonJournal (nur wenn das Addon installiert ist)
- Extras: Hintergründe für Aktionsleisten, pro Leiste wählbar aus Vorlagen (z. B. wie das Mikromenü)
- Optionen: Module mit eigener `GetOptions()` bekommen einen eigenen Reiter
- Leisten: 1:1-Kopien von Erfahrungs-, Zusatz- und Zauberleiste, frei verschiebbar
- Schadensmeter: Kopfzeile unter den Balken, Liste wächst nach oben
- Optionsfenster und Installer im Blizzard-Stil mit Seitenleiste
- Sichtbarkeit: einfache Auswahl pro Element (immer, nie, Kampf, außerhalb, Mausberührung, eigene Regeln)
- Admin-Addon und tools/import-preset.ps1: Voreinstellung mit Suite, Edit-Mode-Layout und fremden Addons
- Leisten: bereits sichtbare Blizzard-Leisten werden beim Laden versteckt
- Positionen der eigenen Elemente per Regler in den Optionen und im Edit Mode (LibEditMode); ersetzt die Griffe zum Verschieben
- Sichtbarkeit: benannte Regeln, die mehrere Elemente gemeinsam schalten (umbenennbar, Elemente hinzufügen/entfernen); alte Einstellungen werden automatisch umgewandelt
- Extras: Aufsitz-Knopf mit wählbarem Reittier; wo kein Reittier geht, wirkt er die Fortbewegungsfähigkeit der Klasse (einstellbar), per Taste belegbar, im Edit Mode verschiebbar und mit wählbarem Rahmen (Aktionsknopf, keiner oder ein Hintergrund der Aktionsleisten)
- Leisten: ersetzte Blizzard-Leisten (Erfahrungs-/Zusatzleiste, Zauberleiste) erscheinen auch im Edit Mode nicht mehr, solange die Kopie eingeschaltet ist
- Optionen: Knopf „Duplizieren“ bei den Profilen; kopiert das aktive Profil samt Moduleinstellungen unter einem neuen Namen (Dialog mit Namensvorschlag) und wechselt dorthin
- Optionsfenster: Einstellungen stehen im Raster nebeneinander statt eine pro Zeile; Regler mit Pfeilknöpfen für feine Schritte (gedrückt halten wiederholt) und Eingabefeld für den genauen Wert
- Skins: DungeonJournal bekommt einen Blizzard-Fensterrahmen (Titelleiste mit Titel und Schließen-Knopf, neutraler Stein, kein Porträt); Inhalt, Reiter und Suchfeld bleiben unverändert
- Skins: Questfenster von DungeonJournal docken als Abschnitte unter Blizzards Zielverfolgung an (Kopfzeile wie ein Modul mit Fortschritt, Einklappen und Rechtsklick-Menü, folgen Einklappen und Deckkraft der Zielverfolgung, nutzen den Platz bis zum Bildschirmrand, auch unter der Unterkante der Zielverfolgung, zusammen höchstens ein Drittel der Spalte ab ihrer Oberkante, sonst nur Kopfzeilen; Hinweis, die Höhe der Zielverfolgung im Edit Mode zu verringern); eigener Reiter „Skins“ mit Schalter, Ausschalten stellt das Journal sofort wieder her
- Sichtbarkeit: einstellbare Verzögerung beim Ausblenden pro Regel (0–10 Sekunden); wird die Gruppe in der Wartezeit wieder sichtbar, entfällt das Ausblenden, Einblenden bleibt sofort
- Profile: automatischer Profilwechsel pro Charakter je Talentgruppe, mit eigenem PvP-Profil (Schlachtfeld/Arena, PvP-Markierung); wechselt beim Login und bei Talentgruppen- oder PvP-Wechsel, im Kampf erst danach, und lässt von Hand gewählte Profile bis zur nächsten Änderung stehen
- Blöcke (neues Addon ForeverUI_Blocks): fassen mehrere eigene Elemente oder Fenster anderer Addons zusammen, die sich im Edit Mode als Ganzes verschieben; Zeile, Spalte, Ankerpunkt und Versatz je Element in den Optionen, ohne doppelte Skalierung; Blizzard-Frames sind ausgeschlossen, ein Block lässt sich aber an einen Blizzard-Frame (oder einen anderen Frame) hängen und folgt ihm dann im Edit Mode (Ankerpunkte und Versatz in den Optionen und im Edit-Mode-Dialog, Ziehen ändert den Versatz, Schleifen werden abgelehnt, fehlt der Frame, gilt die eigene Position)
- Sichtbarkeit: Blöcke als Elemente (steuern alle Mitglieder, Maus zählt auch in den Lücken); jeder neue Block bekommt einmal eine eigene Regel, die Umbenennen und Löschen des Blocks folgt; Mitglieder mit eigener Regel folgen dieser; Edit-Mode-Dialog des Blocks mit Abständen und einem ausklappbaren Abschnitt je Element (Ankerpunkt, Zeile, Spalte, Versatz, Skalierung bei eigenen Elementen), Element per Maus hinzufügen und Sprung in die Optionen
- Extras: neue Zauberränge auf die Aktionsleisten übernehmen; beim Lernen eines höheren Rangs fragt ein Dialog, ob niedrigere Ränge auf den Leisten ersetzt werden sollen (einstellbar: nachfragen, automatisch, nie; nie im Kampf)
