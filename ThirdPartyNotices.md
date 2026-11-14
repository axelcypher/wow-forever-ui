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

Die Addons aus `ForeverUI/Core/AddonList.lua` (Auctionator, BigWigs, Prat, ...) sind
**nicht** Teil dieses Pakets und werden separat installiert. Forever UI spielt nur Profile
über deren eigene Import-Schnittstellen ein, passt sie optisch an und öffnet ihre
Einstellungen, wenn sie installiert sind.
