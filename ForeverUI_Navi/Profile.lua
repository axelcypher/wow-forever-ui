local _, ns = ...

--[[
	Geschwindigkeitsprofil des Navis: wie schnell dieser Charakter draußen, drinnen und im Wasser
	vorankommt, und was das Aufsitzen bzw. die Gestalt kostet. Der Planer (Router/Planner.lua)
	bepreist damit jeden Fußweg einzeln (options.speeds, options.mountUp, options.mounted).

	Fähigkeiten (aus dem Zauberbuch und der Reittiersammlung):
	- Reiten: 33391 bekannt -> 100 %, sonst 33388 -> 60 %; zählt nur mit einem Reittier.
	  WoW Forever hat keine 40-%-Stufe und kein Fliegen.
	- Klassen: Geisterwolf (Schamane, draußen und drinnen), Aspekt des Geparden bzw. des Rudels
	  (Jäger, draußen und drinnen, abschaltbar über "Gepard zählen"), Reisegestalt (Druide, nur
	  draußen), Wassergestalt (Druide, nur im Wasser). Kurze Spurts (Sprinten, Blinzeln, Spurt)
	  zählen nicht.

	Je Geländeart gilt das Schnellste, was der Charakter hat (oder was die Überschreibung
	vorgibt). Die Nennwerte (Laufen 7, Schwimmen 4,72 Yards/s, Faktoren unten) ersetzen gemessene
	Werte, sobald es welche gibt: Kalibrierung über GetUnitSpeed, wenn man aufgesessen ist, in
	Gestalt ist oder den Aspekt trägt (deckt Sporen, Talente und Forever-Boni ab). Gespeichert pro
	Charakter (db.char.calibration). GetUnitSpeed kann im Kampf geheim sein (Secret Values):
	gemessen wird nur außerhalb des Kampfes, und nur Werte, die lesbar sind.

	Profile.Build ist reine Rechnung ohne Spiel-API (auch offline testbar, siehe
	tools/tests/navi_router_test.lua); Profile:Current() liest das Spiel und ruft Build auf.
]]

local Profile = {}
ns.Profile = Profile

Profile.RUN = 7
Profile.SWIM = 4.72

-- Geschwindigkeitsfaktoren gegenüber Laufen bzw. Schwimmen (Nennwerte, bis gemessen wurde)
Profile.FACTOR = {
	mount60 = 1.6,
	mount100 = 2.0,
	ghostwolf = 1.4,
	cheetah = 1.3,
	travel = 1.4,
	aquatic = 1.5,
}

-- Zeit fürs Aufsitzen bzw. die Gestalt in ms (Zauberzeit plus globale Abklingzeit, geschätzt;
-- nach Tests im Spiel hier anpassen)
Profile.CAST = {
	mount60 = 3000,
	mount100 = 3000,
	ghostwolf = 3000,
	cheetah = 1500,
	travel = 1500,
}

-- Zauber-IDs (Classic; mehrere IDs = Ränge oder Varianten)
Profile.SPELLS = {
	riding100 = { 33391 },
	riding60 = { 33388 },
	ghostwolf = { 2645 },
	cheetah = { 5118, 186257, 13159 }, -- Aspekt des Geparden, Variante, Aspekt des Rudels
	travel = { 783 },
	aquatic = { 1066 },
}

-- Gestalt-IDs von GetShapeshiftFormID()
local FORM_TRAVEL, FORM_AQUATIC, FORM_GHOSTWOLF = 3, 4, 16

-- Auswahl "Planen als" in den Optionen; "auto" = was der Charakter hat
Profile.MODES = { "auto", "foot", "mount60", "mount100", "ghostwolf", "cheetah", "travel" }

-- Gemessener Wert, wenn er plausibel zum Nennwert passt (sonst der Nennwert)
local function Calibrated(calibration, key, nominal)
	local value = calibration and calibration[key]
	if type(value) == "number" and value >= nominal * 0.9 and value <= nominal * 1.6 then
		return value
	end
	return nominal
end

--[[
	Reine Rechnung. state = {
		abilities = { riding = 0|60|100, mount = bool, ghostwolf = bool, cheetah = bool,
		              travel = bool, aquatic = bool },
		calibration = { run, swim, mount60, mount100, ghostwolf, cheetah, travel, aquatic } (Yards/s),
		settings = { override = "auto"|..., countCheetah = bool },
		active = Schlüssel der gerade aktiven Fortbewegung ("mount60", "ghostwolf", ...) oder nil,
	}
	Ergebnis: { run, outdoor, indoor, swim, mountUp (ms), mounted, outdoorKind, indoorKind,
	            swimKind, mode }
]]
function Profile.Build(state)
	local abilities = state.abilities or {}
	local calibration = state.calibration or {}
	local settings = state.settings or {}
	local mode = settings.override or "auto"
	local countCheetah = settings.countCheetah ~= false

	local run = Calibrated(calibration, "run", Profile.RUN)
	local swim = Calibrated(calibration, "swim", Profile.SWIM)
	local function Speed(kind)
		if kind == "foot" then return run end
		if kind == "swim" then return swim end
		if kind == "aquatic" then
			return Calibrated(calibration, kind, Profile.SWIM * Profile.FACTOR.aquatic)
		end
		return Calibrated(calibration, kind, Profile.RUN * Profile.FACTOR[kind])
	end

	-- Kandidaten je Geländeart
	local outdoor, indoor, water = { "foot" }, { "foot" }, { "swim" }
	if mode == "auto" then
		if abilities.mount and abilities.riding == 100 then
			outdoor[#outdoor + 1] = "mount100"
		elseif abilities.mount and abilities.riding == 60 then
			outdoor[#outdoor + 1] = "mount60"
		end
		if abilities.ghostwolf then
			outdoor[#outdoor + 1] = "ghostwolf"
			indoor[#indoor + 1] = "ghostwolf"
		end
		if abilities.cheetah and countCheetah then
			outdoor[#outdoor + 1] = "cheetah"
			indoor[#indoor + 1] = "cheetah"
		end
		if abilities.travel then
			outdoor[#outdoor + 1] = "travel"
		end
		if abilities.aquatic then
			water[#water + 1] = "aquatic"
		end
	elseif mode == "mount60" or mode == "mount100" then
		outdoor[#outdoor + 1] = mode
	elseif mode == "ghostwolf" or mode == "cheetah" then
		outdoor[#outdoor + 1] = mode
		indoor[#indoor + 1] = mode
	elseif mode == "travel" then
		outdoor[#outdoor + 1] = "travel"
		water[#water + 1] = "aquatic"
	end

	local function Best(list)
		local bestKind, bestSpeed = list[1], Speed(list[1])
		for i = 2, #list do
			local speed = Speed(list[i])
			if speed > bestSpeed then
				bestKind, bestSpeed = list[i], speed
			end
		end
		return bestKind, bestSpeed
	end

	local outdoorKind, outdoorSpeed = Best(outdoor)
	local indoorKind, indoorSpeed = Best(indoor)
	local swimKind, swimSpeed = Best(water)
	return {
		mode = mode,
		run = run,
		outdoor = outdoorSpeed,
		indoor = indoorSpeed,
		swim = swimSpeed,
		outdoorKind = outdoorKind,
		indoorKind = indoorKind,
		swimKind = swimKind,
		mountUp = Profile.CAST[outdoorKind] or 0,
		-- Sitzt man schon auf dem, was draußen gilt, kostet der erste Weg kein Aufsitzen
		mounted = state.active ~= nil and state.active == outdoorKind,
	}
end

-- Für den Planer: die Felder, die Router/Planner.lua erwartet
function Profile.PlannerOptions(built, options)
	options.speeds = { run = built.run, outdoor = built.outdoor, indoor = built.indoor, swim = built.swim }
	options.mountUp = built.mountUp
	options.mounted = built.mounted
	return options
end

-- ===== Spiel lesen =====================================================================

local function IsKnown(spellID)
	if C_SpellBook and C_SpellBook.IsSpellKnown then
		local ok, known = pcall(C_SpellBook.IsSpellKnown, spellID)
		if ok and known then return true end
	end
	if IsSpellKnown then
		local ok, known = pcall(IsSpellKnown, spellID)
		if ok and known then return true end
	end
	if IsPlayerSpell then
		local ok, known = pcall(IsPlayerSpell, spellID)
		if ok and known then return true end
	end
	return false
end

local function AnyKnown(ids)
	for _, id in ipairs(ids) do
		if IsKnown(id) then return true end
	end
	return false
end

-- Ein Wert, den das Addon lesen darf (keine Secret Value) und der eine Zahl ist
local function Readable(value)
	if issecretvalue and issecretvalue(value) then return false end
	if canaccessvalue and not canaccessvalue(value) then return false end
	return type(value) == "number" and value > 0 and value < math.huge
end
Profile.Readable = Readable

-- Hat der Charakter ein Reittier in der Sammlung? Merkt sich ein beobachtetes Aufsitzen.
-- Ein gefundenes Reittier bleibt gemerkt (die Sammlung zu durchsuchen kostet bei vielen Reittieren).
local mountFound = false
local function HasMount(char)
	if mountFound or (char and char.seenMounted) then return true end
	if C_MountJournal and C_MountJournal.GetMountIDs and C_MountJournal.GetMountInfoByID then
		local ok, ids = pcall(C_MountJournal.GetMountIDs)
		if ok and type(ids) == "table" then
			for _, mountID in ipairs(ids) do
				local name, _, _, _, _, _, _, _, _, shouldHideOnChar, isCollected = C_MountJournal.GetMountInfoByID(mountID)
				if name and isCollected and not shouldHideOnChar then
					mountFound = true
					return true
				end
			end
		end
	end
	return false
end

local function RidingTier()
	if AnyKnown(Profile.SPELLS.riding100) then return 100 end
	if AnyKnown(Profile.SPELLS.riding60) then return 60 end
	return 0
end

function Profile:ReadAbilities(char)
	local riding = RidingTier()
	return {
		riding = riding,
		mount = riding > 0 and HasMount(char),
		ghostwolf = AnyKnown(Profile.SPELLS.ghostwolf),
		cheetah = AnyKnown(Profile.SPELLS.cheetah),
		travel = AnyKnown(Profile.SPELLS.travel),
		aquatic = AnyKnown(Profile.SPELLS.aquatic),
	}
end

local function HasAura(ids)
	if not (C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID) then return false end
	for _, id in ipairs(ids) do
		local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, id)
		if ok and aura then return true end
	end
	return false
end

-- Was gerade aktiv ist: "mount60"/"mount100", "ghostwolf", "travel", "aquatic", "cheetah" oder nil
function Profile:ActiveKind(abilities)
	if IsMounted and IsMounted() then
		return (abilities and abilities.riding == 100) and "mount100" or "mount60"
	end
	local form = GetShapeshiftFormID and GetShapeshiftFormID()
	if form == FORM_GHOSTWOLF then return "ghostwolf" end
	if form == FORM_TRAVEL then return "travel" end
	if form == FORM_AQUATIC then return "aquatic" end
	if HasAura(Profile.SPELLS.cheetah) then return "cheetah" end
	return nil
end

-- Kalibrierung: misst die Geschwindigkeit der gerade aktiven Fortbewegung (nur außerhalb des
-- Kampfes, nur lesbare Werte). char = db.char des Moduls.
function Profile:Sample(char)
	if not char then return end
	if InCombatLockdown() or (UnitAffectingCombat and UnitAffectingCombat("player")) then return end
	if UnitIsDeadOrGhost("player") or (UnitOnTaxi and UnitOnTaxi("player")) then return end
	local ok, _, runSpeed, _, swimSpeed = pcall(GetUnitSpeed, "player")
	if not ok then return end
	char.calibration = char.calibration or {}
	local calibration = char.calibration
	local active = self:ActiveKind({ riding = RidingTier() })
	if IsMounted and IsMounted() then
		char.seenMounted = true
	end
	local form = GetShapeshiftFormID and GetShapeshiftFormID()
	if active == "aquatic" then
		if Readable(swimSpeed) then calibration.aquatic = swimSpeed end
	elseif active then
		if Readable(runSpeed) then calibration[active] = runSpeed end
	elseif not form or form == 0 then
		-- Laufen und Schwimmen nur ohne Gestalt (Katzengestalt u. a. können schneller sein)
		if Readable(runSpeed) then calibration.run = runSpeed end
		if Readable(swimSpeed) then calibration.swim = swimSpeed end
	end
end

-- Das aktuelle Profil dieses Charakters. settings = db.profile, char = db.char
function Profile:Current(settings, char)
	local abilities = self:ReadAbilities(char)
	return Profile.Build({
		abilities = abilities,
		calibration = char and char.calibration,
		settings = {
			override = char and char.override or "auto",
			countCheetah = settings == nil or settings.countCheetah ~= false,
		},
		active = self:ActiveKind(abilities),
	}), abilities
end
