# Hinweise zu Fremdmaterial

Forever UI bettet die folgenden Bibliotheken ein. Sie werden beim Paketieren über
`.pkgmeta` geholt und liegen im Paket unter `<Addon>/Libs/`.

## Ace3

- **Quelle:** https://github.com/WoWUIDev/Ace3
- **Verwendet in:** `ForeverUI/Libs/Ace3`, `ForeverUI_Options/Libs/Ace3`
- **Enthält u. a.:** LibStub, CallbackHandler-1.0, AceAddon, AceEvent, AceConsole,
  AceDB, AceDBOptions, AceLocale, AceGUI, AceConfig
- **Lizenz:** BSD-artige Lizenz des Ace3 Development Team. Der vollständige Text liegt
  jeder Kopie bei (`Libs/Ace3/LICENSE.txt`). Eingebettet weitergeben ist erlaubt, eine
  eigenständige Ace3-Ausgabe zu verteilen nicht.

## Fremde Addons

Die Addons aus `bundle/addons.json` (Auctionator, BigWigs, Prat, ...) sind **nicht** Teil
des veröffentlichbaren Pakets. `tools/bundle.ps1` packt sie nur lokal für den privaten
Gebrauch dazu. Die meisten erlauben keine Weitergabe (keine oder eine „All rights
reserved“-Lizenz); das Bundle darf daher nicht weitergegeben oder hochgeladen werden.
