# Forever UI

Eine UI-Suite für **WoW Forever** (Interface `16001`): ein Kern-Addon, nachladbare
Optionen und weitere Module als eigene Addons. Dazu ein Installer, der Profile für
beliebte Addons wie BigWigs einspielt.

## Aufbau

| Ordner | Zweck |
|---|---|
| `ForeverUI/` | Kern: Datenbank (AceDB), Modulsystem, Installer, Profile für fremde Addons, Liste der unterstützten Addons |
| `ForeverUI_Options/` | Optionsfenster (AceConfig), `LoadOnDemand`, lädt erst bei `/fui` |
| `ForeverUI_Skins/` | Modul „Skins“: passt fremde Addons optisch an, wenn sie geladen sind |
| `tools/` | Hilfsskripte für die Entwicklung (nicht im Paket) |

Alle drei Addons landen beim Paketieren als eigene Ordner in **einer** Zip
(`move-folders` in `.pkgmeta`). Die Unter-Addons tragen `## Group: ForeverUI` und
erscheinen in der Addon-Liste eingerückt unter dem Kern.

### Umgang mit fremden Addons

Das veröffentlichbare Paket der Suite enthält keine fremden Addons. Die kommen nur ins
private Bundle (siehe unten). In der Suite selbst gilt:

- **Bibliotheken** (Ace3) werden eingebettet und beim Paketieren über `externals` geholt.
- **Unterstützte Addons** stehen in `ForeverUI/Core/AddonList.lua`. Der Installer zeigt,
  welche davon installiert sind.
- **Profile** (`ForeverUI/Profiles/Addons/<Addon>.lua`) spielt der Installer über die
  Import-Schnittstelle des jeweiligen Addons ein, aber nur, wenn es installiert ist.
- **Skins** (`ForeverUI_Skins/Addons/<Addon>.lua`) greifen ebenfalls nur bei geladenen Addons.

## Privates Bundle (Suite + fremde Addons)

Für den privaten Gebrauch baut `tools/bundle.ps1` ein Paket aus der Suite und allen Addons
aus [`bundle/addons.json`](bundle/addons.json). **Das Bundle enthält fremde Addons und wird
nicht veröffentlicht.** Es entsteht nur lokal unter `.release/`; die fremden Zips sind per
`.gitignore` vom Repo ausgeschlossen, und der Release-Workflow baut weiterhin nur die Suite.

1. Einmalig die Libs holen: `bash tools/fetch-libs.sh`
2. Die Addons mit `"source": "manual"` von CurseForge laden und die Zips unverändert nach
   `bundle/manual/` legen. Das Skript sagt am Ende, welche noch fehlen.
3. Bundle bauen und optional direkt installieren (PowerShell):

   ```powershell
   .\tools\bundle.ps1 -AddOnsPath "<WoW-Ordner>\_forever_\Interface\AddOns"
   ```

Was das Skript tut:

- lädt für `"source": "github"` das neueste Release-Zip (Zwischenspeicher: `.release/downloads`,
  `-Offline` nutzt nur diesen)
- lässt bei `"onlyForever": true` Zusatzordner ohne Forever-TOC weg (Retail-Raids von BigWigs/LittleWigs)
- meldet fehlende Addons, doppelte Ordner und Addons, deren TOC nicht für Forever (Interface 160xx)
  markiert ist
- schreibt `.release/bundle/` und `.release/ForeverUI-Bundle.zip`
- ersetzt mit `-AddOnsPath` vorhandene Addon-Ordner gleichen Namens; Einstellungen in `WTF\`
  bleiben erhalten, per `link-addons.ps1` verlinkte Ordner werden übersprungen

Neues Addon aufnehmen: Eintrag in `bundle/addons.json` und in `ForeverUI/Core/AddonList.lua`.

## Befehle im Spiel

- `/fui` oder `/foreverui`: Optionen öffnen
- `/fui install`: Installer öffnen (startet beim ersten Login automatisch)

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

## Release

Ein Git-Tag `v*` startet `.github/workflows/release.yml`: Der BigWigs-Packager baut die
Zip und hängt sie an ein GitHub-Release. Für CurseForge und Wago zusätzlich
`X-Curse-Project-ID` / `X-Wago-ID` in `ForeverUI/ForeverUI.toc` setzen und die Secrets
`CF_API_KEY` / `WAGO_API_TOKEN` im Repo hinterlegen.

## Offen

- Ordnernamen von GlowingBars, HealKit, Speedy AutoLoot und WIM prüfen, sobald deren Zips in
  `bundle/manual/` liegen (das Skript meldet Abweichungen als „fehlt“).
- Exportstrings für die Profile hinterlegen. Bisher gibt es nur die BigWigs-Vorlage, noch ohne Profil.
- Lizenz für das Projekt festlegen (`LICENSE.md`).
