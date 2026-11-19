local _, ns = ...
local FUI = ns.FUI
local L = FUI.L

--[[
	Positionen der eigenen UI-Elemente der Suite.

	Ein Modul meldet jedes Element einmal an (nachdem der Frame erstellt ist):

		FUI.Positions:Register("Bars.cast", frame,
			function() return Bars.db.profile.cast.position end, -- Tabelle im aktiven Profil
			{ point = "BOTTOM", x = 0, y = 190 },                  -- Standardposition
			{
				label = L["Cast bar"],                             -- Name im Edit Mode
				scale = {                                          -- optional: Regler im Edit Mode
					get = function() return ... end, set = function(value) ... end,
					min = 0.5, max = 2, step = 0.05, default = 1,
				},
			})

	Danach setzt FUI.Positions:Apply(key) die gespeicherte Position (z. B. nach einem
	Profilwechsel), und FUI.Positions:GetOptionsArgs(key) liefert AceConfig-Einträge für die
	Optionen: Ankerpunkt, X- und Y-Regler, „Position zurücksetzen“.

	Gespeichert wird { point, x, y } relativ zu UIParent (Ankerpunkt des Elements = Ankerpunkt
	am Bildschirm), x/y in der Skalierung des Elements. Die Tabelle liegt in der AceDB der Suite
	(ForeverUIDB), daher nimmt auch die Admin-Voreinstellung die Positionen mit.

	Dieselbe Tabelle bedienen die Regler im Optionsfenster und der Edit Mode (über LibEditMode:
	Ziehen, Koordinaten-Dialog, „Position zurücksetzen“, Skalierung). Edit-Mode-Layouts werden
	bewusst ignoriert: Es gibt eine Position pro Suite-Profil, egal welches Layout aktiv ist.

	Die getter-Funktion statt einer festen Tabelle ist nötig, weil AceDB beim Profilwechsel
	eine andere Profiltabelle liefert.
]]

local Positions = {}
FUI.Positions = Positions

-- Nachricht an die Module, wenn der Edit Mode betreten (true) oder verlassen (false) wird
FUI.MSG_EDIT_MODE = "FOREVERUI_EDIT_MODE"

-- Fehlt die Bibliothek (z. B. Libs nicht geholt), bleiben die Regler in den Optionen.
local LEM = LibStub("LibEditMode", true)

local OPTIONS_APP = "ForeverUI" -- appName des Optionsfensters (ForeverUI_Options)

local POINTS = {
	"TOPLEFT", "TOP", "TOPRIGHT",
	"LEFT", "CENTER", "RIGHT",
	"BOTTOMLEFT", "BOTTOM", "BOTTOMRIGHT",
}

local POINT_NAMES = {
	TOPLEFT = L["Top left"],
	TOP = L["Top"],
	TOPRIGHT = L["Top right"],
	LEFT = L["Left"],
	CENTER = L["Center"],
	RIGHT = L["Right"],
	BOTTOMLEFT = L["Bottom left"],
	BOTTOM = L["Bottom"],
	BOTTOMRIGHT = L["Bottom right"],
}

local elements = {} -- [key] = { frame, getPosition, default, label, scale }
local pending = {}  -- [key] = true: im Kampf aufgeschoben

local function Round(value)
	return math.floor(value + 0.5)
end

-- Lage eines Ankerpunkts je Achse: -1 links/unten, 0 Mitte, 1 rechts/oben
local function PointSides(point)
	local horizontal = point:find("LEFT") and -1 or (point:find("RIGHT") and 1 or 0)
	local vertical = point:find("BOTTOM") and -1 or (point:find("TOP") and 1 or 0)
	return horizontal, vertical
end

local function Pick(low, high, side)
	if side < 0 then return low end
	if side > 0 then return high end
	return (low + high) / 2
end

-- Verhältnis der Skalierung des Elements zu UIParent (x/y sind in Einheiten des Elements)
local function ScaleRatio(frame)
	return frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
end

-- Versatz, den frame mit diesem Ankerpunkt bräuchte, um an seiner jetzigen Stelle zu bleiben
local function OffsetsFor(frame, point)
	local left, right, top, bottom = frame:GetLeft(), frame:GetRight(), frame:GetTop(), frame:GetBottom()
	if not (left and right and top and bottom) then return nil end
	local ratio = ScaleRatio(frame)
	local width, height = UIParent:GetWidth() / ratio, UIParent:GetHeight() / ratio
	local horizontal, vertical = PointSides(point)
	local x = Pick(left, right, horizontal) - Pick(0, width, horizontal)
	local y = Pick(bottom, top, vertical) - Pick(0, height, vertical)
	return Round(x), Round(y)
end

-- Geschützte Frames dürfen im Kampf nicht verankert werden (unsere sind es nicht, aber sicher ist sicher)
local function CanPosition(frame)
	return not (InCombatLockdown() and frame:IsProtected())
end

local regenFrame = CreateFrame("Frame")
regenFrame:SetScript("OnEvent", function(self)
	self:UnregisterEvent("PLAYER_REGEN_ENABLED")
	local keys = {}
	for key in pairs(pending) do table.insert(keys, key) end
	wipe(pending)
	for _, key in ipairs(keys) do Positions:Apply(key) end
end)

-- Offenes Optionsfenster neu zeichnen (z. B. nach dem Ziehen im Edit Mode)
local function NotifyOptions()
	if FUI.UI and FUI.UI.RefreshConfig then
		FUI.UI:RefreshConfig(OPTIONS_APP)
	end
end

-- Offenen Edit-Mode-Dialog des Elements auffrischen, wenn die Optionen die Position ändern.
-- Nicht bei Änderungen aus dem Edit Mode selbst: Der Dialog baut dabei seine Regler neu auf.
local function RefreshEditModeDialog(frame)
	if LEM and LEM:IsInEditMode() then
		LEM:RefreshFrameSettings(frame)
	end
end

-- Alte Positionen mit eigenem relativePoint (früheres Verschieben per Griff) umrechnen
local function Migrate(frame, position)
	local relativePoint = position.relativePoint
	if relativePoint == nil then return end
	if relativePoint ~= position.point then
		frame:ClearAllPoints()
		frame:SetPoint(position.point, UIParent, relativePoint, position.x, position.y)
		local x, y = OffsetsFor(frame, position.point)
		if x then position.x, position.y = x, y end
	end
	position.relativePoint = nil
end

-- --- Schnittstelle ----------------------------------------------------------------

function Positions:IsRegistered(key)
	return elements[key] ~= nil
end

function Positions:IsEditing()
	return LEM ~= nil and LEM:IsInEditMode()
end

-- Gespeicherte Position (mit Standardwerten aufgefüllt)
function Positions:Get(key)
	local element = elements[key]
	local position = element.getPosition()
	return position.point or element.default.point, position.x or element.default.x, position.y or element.default.y
end

-- Setzt das Element auf seine gespeicherte Position
function Positions:Apply(key)
	local element = elements[key]
	if not element then return end
	local frame = element.frame
	if not CanPosition(frame) then
		pending[key] = true
		regenFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
		return
	end
	Migrate(frame, element.getPosition())
	local point, x, y = self:Get(key)
	frame:ClearAllPoints()
	frame:SetPoint(point, UIParent, point, x, y)
end

-- Speichert eine neue Position und wendet sie an
function Positions:Set(key, point, x, y)
	local element = elements[key]
	if not element then return end
	local position = element.getPosition()
	position.point, position.x, position.y = point, Round(x), Round(y)
	position.relativePoint = nil
	self:Apply(key)
end

function Positions:Reset(key)
	local element = elements[key]
	if not element then return end
	self:Set(key, element.default.point, element.default.x, element.default.y)
end

-- Meldet ein Element an. getPosition: Funktion, die die Positionstabelle im aktiven Profil
-- liefert (oder direkt die Tabelle, wenn sie sich nie ändert). default: { point, x, y }.
-- extra (optional): { label = Name im Edit Mode, scale = { get, set, min, max, step, default } }
function Positions:Register(key, frame, getPosition, default, extra)
	if elements[key] then return end
	extra = extra or {}
	if type(getPosition) == "table" then
		local tbl = getPosition
		getPosition = function() return tbl end
	end
	local element = {
		frame = frame,
		getPosition = getPosition,
		default = { point = default.point, x = default.x, y = default.y },
		label = extra.label or frame:GetName() or key,
		scale = extra.scale,
	}
	elements[key] = element
	frame:SetClampedToScreen(true)
	self:Apply(key)

	if not LEM then return end

	-- Ziehen im Edit Mode: LibEditMode hat den Frame schon neu verankert, wir speichern nur
	-- (gerundet) in dieselbe Tabelle, die auch die Regler benutzen. Layout-Name wird ignoriert.
	LEM:AddFrame(frame, function(_, _, point, x, y)
		if frame:IsMovable() then
			frame:SetUserPlaced(false) -- Position speichern wir selbst, nicht Blizzards Layout-Cache
		end
		Positions:Set(key, point, x, y)
		NotifyOptions()
	end, CopyTable(element.default), element.label)

	local scale = element.scale
	if scale then
		LEM:AddFrameSettings(frame, {
			{
				kind = LEM.SettingType.Slider,
				name = L["Scale"],
				default = scale.default or 1,
				get = function() return scale.get() end,
				set = function(_, value)
					scale.set(value)
					NotifyOptions()
				end,
				minValue = scale.min or 0.5,
				maxValue = scale.max or 2,
				valueStep = scale.step or 0.05,
				formatter = function(value) return ("%d %%"):format(Round(value * 100)) end,
			},
		})
	end
end

-- AceConfig-Einträge für die Position eines Elements. Leer, solange es nicht angemeldet ist.
-- order: erste Reihenfolge-Nummer, disabled: optional (Funktion oder Wert wie bei AceConfig)
-- Belegt order bis order + 3, im Raster: [Ankerpunkt][Zurücksetzen] / [Horizontal][Vertikal]
function Positions:GetOptionsArgs(key, order, disabled)
	local element = elements[key]
	if not element then return {} end
	order = order or 1
	local frame = element.frame

	-- Reglerbereich aus der Bildschirmgröße (in Einheiten des Elements), je nach Ankerpunkt:
	-- links verankert 0 bis Breite, rechts -Breite bis 0, mittig ±Breite/2
	local point = self:Get(key)
	local ratio = ScaleRatio(frame)
	local width = math.ceil(UIParent:GetWidth() / ratio)
	local height = math.ceil(UIParent:GetHeight() / ratio)
	local horizontal, vertical = PointSides(point)
	local function Range(size, side)
		if side < 0 then return 0, size end
		if side > 0 then return -size, 0 end
		local half = math.ceil(size / 2)
		return -half, half
	end
	local minX, maxX = Range(width, horizontal)
	local minY, maxY = Range(height, vertical)

	return {
		point = {
			type = "select",
			order = order,
			name = L["Anchor point"],
			desc = L["Point of the screen the element is anchored to. Changing it keeps the element in place."],
			values = POINT_NAMES,
			sorting = POINTS,
			disabled = disabled,
			get = function() return (Positions:Get(key)) end,
			set = function(_, value)
				local x, y = OffsetsFor(frame, value)
				Positions:Set(key, value, x or 0, y or 0)
				RefreshEditModeDialog(frame)
			end,
		},
		x = {
			type = "range",
			order = order + 2,
			name = L["Horizontal position"],
			min = minX, max = maxX, step = 1, bigStep = 5,
			disabled = disabled,
			get = function() return (select(2, Positions:Get(key))) end,
			set = function(_, value)
				local currentPoint, _, y = Positions:Get(key)
				Positions:Set(key, currentPoint, value, y)
				RefreshEditModeDialog(frame)
			end,
		},
		y = {
			type = "range",
			order = order + 3,
			name = L["Vertical position"],
			min = minY, max = maxY, step = 1, bigStep = 5,
			disabled = disabled,
			get = function() return select(3, Positions:Get(key)) end,
			set = function(_, value)
				local currentPoint, x = Positions:Get(key)
				Positions:Set(key, currentPoint, x, value)
				RefreshEditModeDialog(frame)
			end,
		},
		reset = {
			type = "execute",
			order = order + 1,
			name = L["Reset position"],
			disabled = disabled,
			func = function()
				Positions:Reset(key)
				RefreshEditModeDialog(frame)
			end,
		},
	}
end

-- --- Edit Mode --------------------------------------------------------------------

if LEM then
	LEM:RegisterCallback("enter", function()
		FUI:SendMessage(FUI.MSG_EDIT_MODE, true)
	end)
	LEM:RegisterCallback("exit", function()
		FUI:SendMessage(FUI.MSG_EDIT_MODE, false)
	end)
end
