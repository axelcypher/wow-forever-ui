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
		})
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

local function IsAvailable(def)
	return not def.isAvailable or def.isAvailable()
end

local function Run(def, method)
	local ok, err = pcall(def[method])
	if not ok then
		geterrorhandler()(err)
	end
end

function Extras:ApplyFeatures()
	for _, key in ipairs(featureOrder) do
		local def = features[key]
		if self:IsEnabled() and self:IsFeatureEnabled(key) and IsAvailable(def) then
			Run(def, "enable")
		else
			Run(def, "disable")
		end
	end
end

function Extras:SetFeatureEnabled(key, enabled)
	self.db.profile.features[key] = enabled
	self:ApplyFeatures()
end

function Extras:OnInitialize()
	self.db = FUI.db:RegisterNamespace("Extras", { profile = { features = {} } })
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
			width = "full",
			name = function()
				if IsAvailable(def) then return def.name end
				return def.name .. " |cff999999(" .. L["addon not installed"] .. ")|r"
			end,
			desc = def.desc,
			disabled = function() return not IsAvailable(def) end,
			get = function() return self:IsFeatureEnabled(key) end,
			set = function(_, value) self:SetFeatureEnabled(key, value) end,
		}
	end
	return {
		type = "group",
		name = self.title,
		args = args,
	}
end
