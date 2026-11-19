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
L["Duplicate"] = true
L["Copies the active profile with all module settings into a new profile and switches to it."] = true
L["Duplicate profile \"%s\" as:"] = true
L["%s (copy)"] = true
L["%s (copy %d)"] = true
L["Enter a name for the new profile."] = true
L["A profile with this name already exists."] = true
L["Profile \"%s\" created and activated."] = true
L["Automatic profile switching"] = true
L["Switch profile automatically"] = true
L["Switches the suite profile when you change your talent group or PvP mode starts or ends. Settings apply to this character."] = true
L["A profile you pick by hand stays until the next change of talent group or PvP mode. In combat the switch waits until combat ends."] = true
L["PvP mode is on if any of these applies (currently %s):"] = true
L["active"] = true
L["inactive"] = true
L["Battleground or arena"] = true
L["You are in a battleground or an arena."] = true
L["War Mode"] = true
L["War Mode is turned on."] = true
L["PvP flag"] = true
L["You are flagged for PvP (e.g. turned on in the menu of your player frame)."] = true
L["Profile per talent group; while PvP mode is on, the PvP profile is used if one is set. \"Keep current\" leaves the profile unchanged."] = true
L["- keep current -"] = true
L["- same as normal -"] = true
L["not unlocked"] = true
L["Profile for this talent group."] = true
L["PvP profile"] = true
L["Profile for this talent group while PvP mode is on."] = true

-- Automatic profile switching (Core/SpecProfiles.lua)
L["Talent group %d"] = true
L["PvP"] = true
L["Profile \"%s\" activated (%s)."] = true
L["Profile \"%s\" for automatic switching no longer exists."] = true

-- Skins (ForeverUI_Skins)
L["Skins"] = true
L["Adjusts the look of other addons. Turning it off takes effect after a reload."] = true

-- Presets and config window
L["The preset was applied. Reload the UI now to activate it?"] = true
L["Suite"] = true
L["Edit Mode layout"] = true
L["%d addons"] = true
L["Forever UI preset"] = true
L["Invalid Edit Mode layout."] = true
L["Suite settings applied."] = true
L["Edit Mode layout applied."] = true
L["Edit Mode layout could not be applied: %s"] = true
L["%s settings applied."] = true
L["Are you sure?"] = true

-- Admin (ForeverUI_Admin)
L["This addon has no settings to capture."] = true
L["profile"] = true
L["saved variables"] = true
L["Preset captured. Reload the UI to save it, then run tools/import-preset.ps1."] = true
L["Nothing captured yet."] = true
L["Last captured: %s"] = true
L["Suite: %s"] = true
L["Edit Mode layout: %s"] = true
L["Addons (%d): %s"] = true
L["Only settings are captured. Large data such as prices, bag contents, chat history, error lists or own notes stays out."] = true
L["Overview"] = true
L["ADMIN_WORKFLOW"] = "1. Set everything up in the game: suite options and the positions of the suite elements, Blizzard elements in Edit Mode, windows and options of the other addons.\n2. Click 'Capture and reload'. The preset is stored in the saved variables of this addon.\n3. In the repository run tools/import-preset.ps1. It writes ForeverUI/Presets/Default.lua.\n4. Players apply the preset in the installer of the suite."
L["Current preset"] = true
L["Capture now"] = true
L["Capture and reload"] = true
L["WoW only writes saved variables when the UI reloads or you log out."] = true
L["Capture the suite settings"] = true
L["The active suite profile with all modules, including the positions of the suite elements."] = true
L["Active profile: %s"] = true
L["Set up visibility"] = true
L["Blizzard layout"] = true
L["Capture the Edit Mode layout"] = true
L["Active layout: %s"] = true
L["ADMIN_EDITMODE_HOWTO"] = "Positions of Blizzard elements (action bars, unit frames, minimap ...) are set in Edit Mode (Esc > Edit Mode). The active layout is captured. Players get it as the account layout 'Forever UI'."
L["Addons"] = true

-- Visibility (ForeverUI_Fader)
L["Visibility"] = true
L["Always visible"] = true
L["Always hidden"] = true
L["Only in combat"] = true
L["Only out of combat"] = true
L["On mouseover"] = true
L["In combat or on mouseover"] = true
L["Custom conditions"] = true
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
L["Mouse over one of the elements"] = true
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
L["Not found right now (addon not loaded?): %s"] = true
L["Default opacity"] = true
L["Opacity when no condition applies."] = true
L["Fade in (seconds)"] = true
L["Fade out (seconds)"] = true
L["Fade-out delay (seconds)"] = true
L["Waits this long before fading out, e.g. after the mouse leaves an element. If the elements should become visible again in the meantime, they simply stay visible."] = true
L["Conditions"] = true
L["The first matching condition decides the opacity."] = true
L["Add condition"] = true
L["Condition"] = true
L["Value"] = true
L["Names separated by commas, exactly as shown in the game."] = true
L["Use current"] = true
L["Negate"] = true
L["Applies when the condition is NOT met."] = true
L["Opacity"] = true
L["Up"] = true
L["Remove"] = true
-- Visibility rules with several elements
L["Each rule switches all of its elements together. Choose a frame to create a new rule, then add more frames on the rule's page."] = true
L["Create rule"] = true
L["New rule %d"] = true
L["Name"] = true
L["Elements"] = true
L["Remove %s"] = true
L["Removes the frame from this rule and restores its opacity."] = true
L["This rule has no elements yet. Its settings are kept until you delete it."] = true
L["Add element"] = true
L["A frame can only belong to one rule. Adding it here moves it from its old rule."] = true
L["Delete rule"] = true
L["Delete the rule %s? Its frames get their original opacity back."] = true
L["%s already belongs to the rule %s."] = true
L["%s was moved from the rule %s."] = true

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
L["Action bar backgrounds"] = true
L["Shows a background behind the chosen action bars, e.g. like the micro menu."] = true
L["Choose a background for each action bar."] = true
L["None"] = true
L["Blizzard (micro menu)"] = true
L["Blizzard (bag bar)"] = true
L["Action bar %d"] = true
L["Stance bar"] = true
L["Pet bar"] = true
L["This bar has its own frame unless you hide the bar art in Edit Mode."] = true

-- Mount button (ForeverUI_Extras/Features/MountButton.lua)
L["Mount button"] = true
L["Adds a button that mounts up, or uses your class's movement ability where mounting is not possible."] = true
L["Mount up"] = true
L["A button that mounts up. Where mounting is not possible (indoors, in combat, while swimming, without a mount) it uses the fallback ability instead."] = true
L["Bind a key under Esc > Options > Keybindings > AddOns. Move the button with the sliders below or in Edit Mode."] = true
L["Changes to the mount button are applied after combat."] = true
L["Show button"] = true
L["The keybinding works even when the button is hidden."] = true
L["Frame"] = true
L["Action button"] = true
L["With an action bar background the action button frame stays and the background is drawn around the button like around a bar."] = true
L["Mount"] = true
L["Only mounts this character has collected are listed."] = true
L["not available on this character"] = true
L["Fallback ability"] = true
L["Used where mounting is not possible: indoors, in combat, while swimming or without a mount."] = true
L["Class ability"] = true
L["Custom spell"] = true
L["Spell name or ID"] = true
L["Enter a spell name or ID."] = true
L["No spell found for: %s"] = true
L["Spell: %s (known)"] = true
L["Spell: %s (not known)"] = true
L["Class ability of this character: %s"] = true
L["none learned yet"] = true
L["Current macro:"] = true
L["Position"] = true
L["Click: dismount"] = true
L["Click: summon %s"] = true
L["Click: cast %s"] = true
L["No mount and no fallback ability set. Choose them in the options."] = true
L["Nothing to cast here right now."] = true
L["Mount: %s"] = true
L["Fallback: %s"] = true
L["Key: %s"] = true

-- Positions (Core/Positions.lua)
L["Top left"] = true
L["Top"] = true
L["Top right"] = true
L["Left"] = true
L["Center"] = true
L["Right"] = true
L["Bottom left"] = true
L["Bottom"] = true
L["Bottom right"] = true
L["Anchor point"] = true
L["Point of the screen the element is anchored to. Changing it keeps the element in place."] = true
L["Horizontal position"] = true
L["Vertical position"] = true
L["Reset position"] = true

-- Bars (ForeverUI_Bars)
L["Bars"] = true
L["Replaces the experience, status tracking and cast bars with 1:1 copies that can be moved freely."] = true
L["Blizzard's original bars only come back after reloading the UI."] = true
L["Move the bars with the sliders below or in Edit Mode (Esc > Edit Mode): select a bar there and drag it."] = true
L["Position: %s"] = true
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
L["The bars stack from the bottom, the list grows upward with every new entry."] = true
