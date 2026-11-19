local _, ns = ...
local FUI = _G.ForeverUI
local L = FUI.L

--[[
	Modul "DamageMeter": passt das Layout von Blizzards eingebautem Schadensmeter an.

	- Kopfzeile unten: Die Kopfzeile (Texture "Header") wandert an den unteren Fensterrand.
	  Alle Kopf-Elemente (Timer, Auswahlmenüs, Minimieren) hängen an ihr und ziehen mit.
	- Wächst nach oben: Die Balkenliste (ScrollBox) sitzt unten an der Kopfzeile und ist
	  nur so hoch wie nötig. Neue Einträge kommen oben dazu, die Liste wächst nach oben.

	Aufbau laut Blizzard_DamageMeter (Branch "forever"): Fenster DamageMeterSessionWindow1-3,
	darin Header, MinimizeContainer.ScrollBox / .ScrollBar / .NotActive.

	Höhe der Liste: Anzahl Einträge x Balkenhöhe + Abstände. Die Zahl kommt aus dem
	DataProvider der Liste, Balkenhöhe und Abstand aus GetBarHeight/GetBarSpacing des
	Fensters. Nachgeführt wird nach jedem Refresh des Fensters (hooksecurefunc), also auch
	wenn mitten im oder nach dem Kampf Einträge dazukommen.

	Regeln gegen Taint (die Meter-Werte sind im Kampf "geheim"):
	- Nur Anker und Höhe setzen, nie Blizzard-Methoden zum Aktualisieren aufrufen und keine
	  Felder in Blizzard-Frames schreiben; eigener Zustand liegt in einer eigenen Tabelle.
	- Im Kampf nichts messen (GetHeight/GetTop könnten ein Neu-Layout in unserem Aufruf
	  auslösen). Fensterhöhe kommt aus OnSizeChanged bzw. wird außerhalb des Kampfes gelesen.
	- Blizzards Änderungen werden per hooksecurefunc erkannt und im nächsten Frame
	  übersteuert, nicht innerhalb von Blizzards Aufruf.
]]

local DM = FUI:NewSuiteModule("DamageMeter", "AceEvent-3.0")
DM.title = L["Damage meter"]
DM.description = L["Adjusts the layout of Blizzard's damage meter: header below the bars, list grows upward."]

local MAX_WINDOWS = 3
local HEADER_HEIGHT = 32 -- Header-Textur in DamageMeterSessionWindow.xml
local LIST_PADDING = 8

local defaults = {
	profile = {
		headerBottom = true,
		growUp = true,
	},
}

local windows = setmetatable({}, { __mode = "k" }) -- [Fenster] = eigener Zustand
local applying = false
local managerHooked = false

local function Parts(window)
	local container = window.MinimizeContainer
	return window.Header, container and container.ScrollBox, container and container.ScrollBar,
		container and container.NotActive
end

local function SavePoints(region)
	local points = {}
	for i = 1, region:GetNumPoints() do
		points[i] = { region:GetPoint(i) }
	end
	return points
end

local function RestorePoints(region, points)
	region:ClearAllPoints()
	for _, point in ipairs(points) do
		region:SetPoint(unpack(point))
	end
end

-- Höhe, die alle Einträge brauchen (mindestens ein Balken). Nur Getter, kein Messen.
local function ContentHeight(window, scrollBox)
	local provider = scrollBox.GetDataProvider and scrollBox:GetDataProvider()
	local count = provider and provider.GetSize and provider:GetSize() or 0
	count = math.max(count, 1)
	local barHeight = window.GetBarHeight and window:GetBarHeight() or 20
	local spacing = window.GetBarSpacing and window:GetBarSpacing() or 2
	return count * barHeight + (count - 1) * spacing
end

-- Platz für die Liste im Fenster; Fensterhöhe nur außerhalb des Kampfes lesen
local function AvailableHeight(window, state)
	if not InCombatLockdown() then
		state.windowHeight = window:GetHeight()
	end
	return math.max(20, (state.windowHeight or 200) - HEADER_HEIGHT - LIST_PADDING)
end

local function ApplyScrollBox(window, state)
	local db = DM.db.profile
	local header, scrollBox, scrollBar = Parts(window)
	local right = (scrollBar and scrollBar:IsShown()) and -16 or -1

	-- Anker nur neu setzen, wenn sich etwas geändert hat oder Blizzard sie überschrieben hat
	local mode = ("%s/%s/%d"):format(db.growUp and "up" or "fill", db.headerBottom and "bottom" or "top", right)
	if state.anchorsDirty or state.mode ~= mode then
		state.anchorsDirty = false
		state.mode = mode
		state.height = nil

		-- Bezugskante unten: Oberkante der Kopfzeile oder Fensterunterkante
		local bottomRegion, bottomPoint, bottomY = window, "BOTTOM", 6
		if db.headerBottom then
			bottomRegion, bottomPoint, bottomY = header, "TOP", 2
		end

		scrollBox:ClearAllPoints()
		if db.growUp then
			scrollBox:SetPoint("BOTTOMLEFT", bottomRegion, bottomPoint .. "LEFT", 5, bottomY)
			scrollBox:SetPoint("BOTTOMRIGHT", bottomRegion, bottomPoint .. "RIGHT", right, bottomY)
		elseif db.headerBottom then
			scrollBox:SetPoint("TOPLEFT", window, "TOPLEFT", 5, -6)
			scrollBox:SetPoint("BOTTOMRIGHT", header, "TOPRIGHT", right, 2)
		else
			-- Blizzards eigene Anker (DamageMeterSessionWindow.lua)
			scrollBox:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 5, -2)
			scrollBox:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", right, 6)
		end
	end

	-- Wachsen nach oben: Liste genau so hoch wie ihr Inhalt, unten fest an der Kopfzeile
	if db.growUp then
		local height = math.min(AvailableHeight(window, state), ContentHeight(window, scrollBox))
		if height ~= state.height then
			state.height = height
			scrollBox:SetHeight(height)
		end
	end
end

local function Apply(window)
	local header, scrollBox, _, notActive = Parts(window)
	if not header or not scrollBox then return end

	local state = windows[window]
	if not state then
		state = {
			header = SavePoints(header),
			notActive = notActive and SavePoints(notActive),
			anchorsDirty = true,
		}
		windows[window] = state
		DM:HookWindow(window, scrollBox, state)
	end

	applying = true
	local db = DM.db.profile
	local headerBottom = DM:IsEnabled() and db.headerBottom
	-- Kopfzeile nur bei Änderungen umhängen (Refresh kommt im Kampf sehr oft)
	if state.headerBottom ~= headerBottom then
		state.headerBottom = headerBottom
		if headerBottom then
			header:ClearAllPoints()
			header:SetPoint("BOTTOMLEFT", window, "BOTTOMLEFT")
			header:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT")
			if notActive then
				notActive:ClearAllPoints()
				notActive:SetPoint("TOPLEFT", window, "TOPLEFT", 20, -4)
				notActive:SetPoint("BOTTOMRIGHT", header, "TOPRIGHT", -20, 0)
			end
		else
			RestorePoints(header, state.header)
			if notActive and state.notActive then
				RestorePoints(notActive, state.notActive)
			end
		end
	end

	if DM:IsEnabled() then
		ApplyScrollBox(window, state)
	elseif state.mode then
		state.mode = nil
		local scrollBar = window.MinimizeContainer.ScrollBar
		local right = (scrollBar and scrollBar:IsShown()) and -16 or -1
		scrollBox:ClearAllPoints()
		scrollBox:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 5, -2)
		scrollBox:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", right, 6)
	end
	applying = false
end

-- Im nächsten Frame anwenden, damit unser Code nicht in Blizzards Aufruf mitläuft
local function Schedule(window)
	local state = windows[window]
	if state then
		if state.pending then return end
		state.pending = true
	end
	C_Timer.After(0, function()
		if state then state.pending = false end
		Apply(window)
	end)
end

local function ForEachWindow(func)
	for i = 1, MAX_WINDOWS do
		local window = _G["DamageMeterSessionWindow" .. i]
		if window then
			func(window)
		end
	end
end

-- Nach Einstellungsänderungen, Laden, Kampfende: alles neu verankern
function DM:ApplyAll()
	for _, state in pairs(windows) do
		state.anchorsDirty = true
	end
	ForEachWindow(Schedule)
end

function DM:HookWindow(window, scrollBox, state)
	-- Blizzard setzt die Anker der Liste neu, wenn die Scrollleiste ein- oder ausblendet
	hooksecurefunc(scrollBox, "SetPoint", function()
		if applying then return end
		state.anchorsDirty = true
		Schedule(window)
	end)
	-- Größenänderung des Fensters (Edit Mode / Ziehen); die Höhe kommt als Argument mit
	window:HookScript("OnSizeChanged", function(_, _, height)
		if applying then return end
		state.windowHeight = height
		Schedule(window)
	end)
	-- Neue oder weggefallene Einträge: Höhe der Liste nachführen
	if type(window.Refresh) == "function" then
		hooksecurefunc(window, "Refresh", function()
			Schedule(window)
		end)
	end
end

function DM:HookManager()
	if managerHooked or not _G.DamageMeter then return end
	managerHooked = true
	for _, method in ipairs({ "SetupSessionWindow", "ShowNewSecondarySessionWindow" }) do
		if type(_G.DamageMeter[method]) == "function" then
			hooksecurefunc(_G.DamageMeter, method, function() DM:ApplyAll() end)
		end
	end
end

function DM:OnInitialize()
	self.db = FUI.db:RegisterNamespace("DamageMeter", defaults)
	FUI.db.RegisterCallback(self, "OnProfileChanged", "ApplyAll")
	FUI.db.RegisterCallback(self, "OnProfileCopied", "ApplyAll")
	FUI.db.RegisterCallback(self, "OnProfileReset", "ApplyAll")
end

function DM:OnEnable()
	self:HookManager()
	self:RegisterEvent("ADDON_LOADED", function(_, addon)
		if addon == "Blizzard_DamageMeter" then
			DM:HookManager()
			DM:ApplyAll()
		end
	end)
	-- Neu messen, wenn sich die Gruppe ändert oder der Kampf vorbei ist
	self:RegisterEvent("PLAYER_ENTERING_WORLD", "ApplyAll")
	self:RegisterEvent("PLAYER_REGEN_ENABLED", "ApplyAll")
	self:ApplyAll()
end

function DM:OnDisable()
	-- Blizzards Anordnung wiederherstellen (Apply prüft IsEnabled)
	ForEachWindow(Apply)
end

function DM:GetOptions()
	local function set(key)
		return function(_, value)
			self.db.profile[key] = value
			self:ApplyAll()
		end
	end
	return {
		type = "group",
		name = self.title,
		args = {
			missing = {
				type = "description",
				order = 0,
				name = "|cffff8800" .. L["Blizzard's damage meter is not loaded or turned off."] .. "|r",
				hidden = function() return _G.DamageMeterSessionWindow1 ~= nil end,
			},
			headerBottom = {
				type = "toggle",
				order = 1,
				width = "normal",
				name = L["Header below the bars"],
				get = function() return self.db.profile.headerBottom end,
				set = set("headerBottom"),
			},
			growUp = {
				type = "toggle",
				order = 2,
				width = "normal",
				name = L["Grow upward"],
				desc = L["The bars stack from the bottom, the list grows upward with every new entry."],
				get = function() return self.db.profile.growUp end,
				set = set("growUp"),
			},
		},
	}
end
