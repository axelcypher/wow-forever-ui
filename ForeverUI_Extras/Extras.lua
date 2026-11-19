local _, ns = ...
local FUI = _G.ForeverUI
local L = FUI.L

--[[
	Modul "Extras": ergänzt bestehende UI-Elemente um neue.

	Jede Ergänzung ist ein Feature in einer eigenen Datei unter Features/ und lässt sich
	in den Optionen einzeln an- und ausschalten:

		ns.Extras:RegisterFeature("optionsMicroButton", {
			name = "...",                 -- Anzeigename
			desc = "...",                 -- Tooltip
			default = true,               -- standardmäßig an?
			isAvailable = nil,            -- optional: false, wenn z. B. das zugehörige Addon fehlt
			enable = function() end,      -- Feature einschalten (mehrfacher Aufruf muss gehen)
			disable = function() end,     -- Feature ausschalten
			defaults = nil,               -- optional: Standardwerte eigener Einstellungen
			options = nil,                -- optional: function() return args end, eigene Optionsseite
		})

	Eigene Einstellungen liegen pro Profil unter settings[<key>] im Namespace des Moduls und
	kommen über ns.Extras:GetFeatureSettings(key). Nach einem Profilwechsel ruft das Modul
	enable() erneut auf, das Feature liest seine Einstellungen dann frisch.
	options liefert AceConfig-args; sie erscheinen als eigene Seite (Unterpunkt von "Extras"
	in der Seitenleiste), die gesperrt ist, solange das Feature aus ist.
]]

local Extras = FUI:NewSuiteModule("Extras", "AceEvent-3.0")
Extras.title = L["Extras"]
Extras.description = L["Adds new elements to the existing UI."]
ns.Extras = Extras

local features = {}
local featureOrder = {}

function Extras:RegisterFeature(key, def)
	if not features[key] then
		table.insert(featureOrder, key)
	end
	features[key] = def
end

function Extras:IsFeatureEnabled(key)
	local value = self.db.profile.features[key]
	if value == nil then
		value = features[key].default ~= false
	end
	return value
end

-- Eigene Einstellungen eines Features im aktuellen Profil (nil ohne defaults).
-- Nicht zwischenspeichern: Nach einem Profilwechsel ist es eine andere Tabelle.
function Extras:GetFeatureSettings(key)
	return self.db.profile.settings[key]
end

local function IsAvailable(def)
	return not def.isAvailable or def.isAvailable()
end

local function Run(def, method)
	local ok, err = pcall(def[method])
	if not ok then
		geterrorhandler()(err)
	end
end

function Extras:ApplyFeature(key)
	local def = features[key]
	if self:IsEnabled() and self:IsFeatureEnabled(key) and IsAvailable(def) then
		Run(def, "enable")
	else
		Run(def, "disable")
	end
end

function Extras:ApplyFeatures()
	for _, key in ipairs(featureOrder) do
		self:ApplyFeature(key)
	end
end

function Extras:SetFeatureEnabled(key, enabled)
	self.db.profile.features[key] = enabled
	self:ApplyFeature(key)
end

function Extras:OnInitialize()
	-- Alle Features sind zu diesem Zeitpunkt registriert (ADDON_LOADED kommt nach den Dateien)
	local settings = {}
	for key, def in pairs(features) do
		if def.defaults then
			settings[key] = def.defaults
		end
	end
	self.db = FUI.db:RegisterNamespace("Extras", { profile = { features = {}, settings = settings } })
	FUI.db.RegisterCallback(self, "OnProfileChanged", "ApplyFeatures")
	FUI.db.RegisterCallback(self, "OnProfileCopied", "ApplyFeatures")
	FUI.db.RegisterCallback(self, "OnProfileReset", "ApplyFeatures")
end

function Extras:OnEnable()
	-- Blizzard baut manche Leisten erst beim Betreten der Welt fertig auf
	self:RegisterEvent("PLAYER_ENTERING_WORLD", "ApplyFeatures")
	self:ApplyFeatures()
end

function Extras:OnDisable()
	for _, key in ipairs(featureOrder) do
		Run(features[key], "disable")
	end
end

-- Optionen (aufgerufen von ForeverUI_Options)
function Extras:GetOptions()
	local args = {}
	for index, key in ipairs(featureOrder) do
		local def = features[key]
		args[key] = {
			type = "toggle",
			order = index,
			width = "normal", -- zwei Features je Zeile
			name = function()
				if IsAvailable(def) then return def.name end
				return def.name .. " |cff999999(" .. L["addon not installed"] .. ")|r"
			end,
			desc = def.desc,
			disabled = function() return not IsAvailable(def) end,
			get = function() return self:IsFeatureEnabled(key) end,
			set = function(_, value) self:SetFeatureEnabled(key, value) end,
		}

		-- Eigene Seite des Features (Unterpunkt in der Seitenleiste)
		if type(def.options) == "function" then
			local ok, featureArgs = pcall(def.options)
			if ok and type(featureArgs) == "table" then
				args["feature_" .. key] = {
					type = "group",
					order = 100 + index,
					name = def.name,
					desc = def.desc,
					disabled = function()
						return not (self:IsFeatureEnabled(key) and IsAvailable(def))
					end,
					args = featureArgs,
				}
			elseif not ok then
				geterrorhandler()(featureArgs)
			end
		end
	end
	return {
		type = "group",
		name = self.title,
		args = args,
	}
end
