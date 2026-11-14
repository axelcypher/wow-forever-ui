local addonName = ...
local L = LibStub("AceLocale-3.0"):NewLocale(addonName, "enUS", true)

-- Core
L["Welcome to Forever UI! Type %s to open the installer."] = true
L["Commands:"] = true
L["%s - open the options"] = true
L["%s - open the installer"] = true
L["Options could not be loaded: %s"] = true
L["Open options"] = true
L["Version: %s"] = true

-- Addon profiles
L["Not available in combat."] = true
L["%s is not installed or enabled."] = true
L["%s profile applied."] = true
L["%s profile could not be applied: %s"] = true
L["No profile string stored yet."] = true
L["Declined in the BigWigs dialog."] = true

-- Installer
L["Installer"] = true
L["Applies Forever UI profiles to the supported addons you have installed. Missing addons are skipped."] = true
L["Apply"] = true
L["Apply all"] = true
L["Reload UI"] = true
L["Finish"] = true
L["Not installed"] = true
L["Applied (%s)"] = true
L["Ready"] = true
L["Supported addons (%d of %d installed)"] = true

-- Options (ForeverUI_Options)
L["General"] = true
L["Modules"] = true
L["Addon profiles"] = true
L["Open installer"] = true
L["No modules loaded."] = true

-- Skins (ForeverUI_Skins)
L["Skins"] = true
L["Adjusts the look of other addons. Turning it off takes effect after a reload."] = true

-- Config window
L["Are you sure?"] = true

-- Visibility (ForeverUI_Fader)
L["Visibility"] = true
L["Always visible"] = true
L["Always hidden"] = true
L["Only in combat"] = true
L["Only out of combat"] = true
L["On mouseover"] = true
L["In combat or on mouseover"] = true
L["Custom rules"] = true
L["Opacity when visible"] = true
L["Opacity when hidden"] = true
L["Fades UI elements in and out depending on the situation (combat, zone, resting, ...)."] = true
L["In combat"] = true
L["Resting"] = true
L["Instance type"] = true
L["Open world"] = true
L["Dungeon"] = true
L["Raid"] = true
L["Battleground"] = true
L["Arena"] = true
L["Scenario"] = true
L["Zone"] = true
L["Subzone"] = true
L["Indoors"] = true
L["Mounted"] = true
L["Flying"] = true
L["Swimming"] = true
L["Moving"] = true
L["In a group"] = true
L["In a raid group"] = true
L["Has a target"] = true
L["Dead or ghost"] = true
L["In a vehicle"] = true
L["Stealthed"] = true
L["Away (AFK)"] = true
L["Mouse over the element"] = true
L["Pet battle"] = true
L["No named frame here"] = true
L["Enter: add  |  Up/Down: parent/child frame  |  Esc: cancel"] = true
L["Pick a frame with the mouse"] = true
L["Works for Blizzard and addon windows. Hover over the window and press Enter."] = true
L["Common frames"] = true
L["Frame name"] = true
L["Global name of the frame. /fstack shows names in the game."] = true
L["Add"] = true
L["Frame %s not found."] = true
L["Only the opacity changes, so hidden elements can still be clicked."] = true
L["Enabled"] = true
L["The frame does not exist right now (addon not loaded?)."] = true
L["Default opacity"] = true
L["Opacity when no rule applies."] = true
L["Fade in (seconds)"] = true
L["Fade out (seconds)"] = true
L["Rules"] = true
L["The first matching rule decides the opacity."] = true
L["Add rule"] = true
L["Remove element"] = true
L["Condition"] = true
L["Value"] = true
L["Names separated by commas, exactly as shown in the game."] = true
L["Use current"] = true
L["Negate"] = true
L["The rule applies when the condition is NOT met."] = true
L["Opacity"] = true
L["Up"] = true
L["Remove"] = true

-- Extras (ForeverUI_Extras)
L["Extras"] = true
L["Adds new elements to the existing UI."] = true
L["Micro menu button"] = true
L["Adds a button to the micro menu that opens the Forever UI options."] = true
L["Open the Forever UI options."] = true
L["DungeonJournal button"] = true
L["Adds a button to the micro menu that opens DungeonJournal."] = true
L["Open the dungeon journal."] = true
L["addon not installed"] = true

-- Bars (ForeverUI_Bars)
L["Bars"] = true
L["Replaces the experience, status tracking and cast bars with 1:1 copies that can be moved freely."] = true
L["Blizzard's original bars only come back after reloading the UI."] = true
L["Move bars"] = true
L["Shows handles on the bars. Drag them to a new position."] = true
L["Reset positions"] = true
L["Experience and status tracking bar"] = true
L["Replace Blizzard's bars"] = true
L["Width"] = true
L["Scale"] = true
L["The bar text follows Blizzard's setting 'Always show experience bar text' and otherwise appears on mouseover."] = true
L["Cast bar"] = true
L["Replace Blizzard's cast bar"] = true
L["Show cast time"] = true
L["Main status bar"] = true
L["Secondary status bar"] = true

-- Damage meter (ForeverUI_DamageMeter)
L["Damage meter"] = true
L["Adjusts the layout of Blizzard's damage meter: header below the bars, list grows upward."] = true
L["Blizzard's damage meter is not loaded or turned off."] = true
L["Header below the bars"] = true
L["Grow upward"] = true
L["The bars stack from the bottom, the list grows upward. The height adapts outside of combat to the group size."] = true
