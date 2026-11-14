local _, ns = ...
local FUI = ns.FUI
local UI = FUI.UI

--[[
	Zeichnet Optionstabellen im AceConfig-Format mit den Blizzard-Stil-Bausteinen.

	So bleiben die GetOptions()-Funktionen der Module unverändert (auch AceDBOptions für die
	Profilverwaltung funktioniert), nur die Darstellung ist eigen:
	- Gruppen der obersten Ebene werden Einträge in der Seitenleiste,
	  nicht-eingebettete Untergruppen eingerückte Unterpunkte.
	- inline-Gruppen werden auf der Seite als Abschnitt mit Überschrift gezeichnet.
	- Unterstützte Typen: group, header, description, toggle, range, select, input, execute.
	- get/set/func/values/hidden/disabled dürfen Funktionen oder Methodennamen (handler) sein,
	  und erben wie bei AceConfig von übergeordneten Gruppen.

		FUI.UI:OpenConfig("ForeverUI", "Forever UI", function() return optionsTable end, ...)
]]

local windows = {} -- [appName] = Fenster

local INHERITED = { "handler", "get", "set", "disabled", "func", "validate", "confirm" }

local function SortedArgs(args)
	local list = {}
	for key, option in pairs(args or {}) do
		table.insert(list, { key = key, option = option })
	end
	table.sort(list, function(a, b)
		local oa, ob = a.option.order or 100, b.option.order or 100
		if oa ~= ob then return oa < ob end
		return tostring(a.key) < tostring(b.key)
	end)
	return list
end

-- info-Tabelle wie AceConfig sie an get/set übergibt
local function MakeInfo(window, path, option, inherited)
	local info = {}
	for i, key in ipairs(path) do info[i] = key end
	info.options = window.root
	info.option = option
	info.arg = option.arg
	info.handler = option.handler or inherited.handler
	info.type = option.type
	info.uiType = "dialog"
	info.uiName = window.appName
	info.appName = window.appName
	return info
end

local function Resolve(value, info, ...)
	if type(value) == "function" then
		return value(info, ...)
	elseif type(value) == "string" and info.handler and type(info.handler[value]) == "function" then
		return info.handler[value](info.handler, info, ...)
	end
	return value
end

-- Wert eines Feldes, mit Vererbung (für get/set/disabled ...)
local function Field(option, inherited, key)
	local value = option[key]
	if value == nil then value = inherited[key] end
	return value
end

local function Text(value, info)
	if type(value) == "function" then return value(info) end
	return value
end

local function IsHidden(option, info)
	return Resolve(option.hidden, info) and true or false
end

local function IsDisabled(option, inherited, info)
	return (Resolve(Field(option, inherited, "disabled"), info) or inherited.parentDisabled) and true or false
end

local function Inherit(inherited, option, info)
	local result = {}
	for _, key in ipairs(INHERITED) do
		result[key] = option[key]
		if result[key] == nil then result[key] = inherited[key] end
	end
	result.parentDisabled = inherited.parentDisabled or (info and Resolve(option.disabled, info) and true)
	return result
end

-- --- Seitenleiste ----------------------------------------------------------------

-- Liste der Navigationspunkte: { path = {...}, label, level }
local function CollectNav(window)
	local list = {}
	local function walk(group, path, inherited, level)
		for _, entry in ipairs(SortedArgs(group.args)) do
			local option = entry.option
			if option.type == "group" and not option.inline then
				local childPath = { unpack(path) }
				table.insert(childPath, entry.key)
				local info = MakeInfo(window, childPath, option, inherited)
				if not IsHidden(option, info) then
					table.insert(list, { path = childPath, label = Text(option.name, info), level = level })
					if level < 2 then
						walk(option, childPath, Inherit(inherited, option, info), level + 1)
					end
				end
			end
		end
	end
	walk(window.root, {}, Inherit({}, window.root), 1)
	return list
end

local function PathKey(path)
	return table.concat(path, "\001")
end

-- --- Seite zeichnen --------------------------------------------------------------

local function Refresh(window) window:Render() end

-- Neu zeichnen, aber nicht während ein Regler gezogen wird
local function RequestRefresh(window)
	if window.refreshPending then return end
	window.refreshPending = true
	local function try()
		if IsMouseButtonDown("LeftButton") then
			C_Timer.After(0.1, try)
			return
		end
		window.refreshPending = false
		if window:IsShown() then window:Render() end
	end
	C_Timer.After(0, try)
end

local function RunWithConfirm(window, option, inherited, info, func)
	local confirm = Field(option, inherited, "confirm")
	if confirm then
		local text = option.confirmText
		if type(confirm) == "function" or type(confirm) == "string" then
			local result = Resolve(confirm, info)
			if type(result) == "string" then text = result elseif not result then func() return end
		end
		UI:Confirm(text or FUI.L["Are you sure?"], func)
	else
		func()
	end
end

local function AddControl(window, state, key, option, path, inherited)
	local childPath = { unpack(path) }
	table.insert(childPath, key)
	local info = MakeInfo(window, childPath, option, inherited)
	if IsHidden(option, info) then return end

	local page = window.page
	local width = window.pageWidth - state.indent
	local disabled = IsDisabled(option, inherited, info)
	local def = {
		label = Text(option.name, info),
		desc = Text(option.desc, info),
		disabled = disabled,
		width = width,
	}
	local kind = option.type
	local get = Field(option, inherited, "get")
	local set = Field(option, inherited, "set")
	local widget

	if kind == "header" then
		def.small = true
		widget = UI:Widget("header", page, def)
	elseif kind == "description" then
		def.fontObject = option.fontSize == "medium" and "GameFontHighlightMedium" or "GameFontHighlight"
		widget = UI:Widget("description", page, def)
	elseif kind == "toggle" then
		def.get = function() return Resolve(get, info) end
		def.set = function(value)
			Resolve(set, info, value and true or false)
			RequestRefresh(window)
		end
		widget = UI:Widget("toggle", page, def)
	elseif kind == "range" then
		def.min, def.max = option.softMin or option.min or 0, option.softMax or option.max or 1
		def.step = option.bigStep or option.step or 1
		def.isPercent = option.isPercent
		def.get = function() return Resolve(get, info) end
		def.set = function(value) Resolve(set, info, value) end
		def.onRelease = function() RequestRefresh(window) end
		widget = UI:Widget("range", page, def)
	elseif kind == "select" then
		local values = Resolve(option.values, info) or {}
		def.values = values
		def.sorting = type(option.sorting) == "table" and option.sorting or nil
		def.get = function() return Resolve(get, info) end
		def.set = function(value)
			Resolve(set, info, value)
			RequestRefresh(window)
		end
		widget = UI:Widget("select", page, def)
	elseif kind == "input" then
		def.get = function() return Resolve(get, info) end
		def.set = function(value)
			Resolve(set, info, value)
			RequestRefresh(window)
		end
		widget = UI:Widget("input", page, def)
	elseif kind == "execute" then
		local func = Field(option, inherited, "func")
		def.func = function()
			RunWithConfirm(window, option, inherited, info, function()
				Resolve(func, info)
				RequestRefresh(window)
			end)
		end
		widget = UI:Widget("execute", page, def)
	else
		return
	end

	-- Knöpfe nebeneinander, alles andere untereinander
	if kind == "execute" and state.lastKind == "execute" and state.rowX + widget:GetWidth() <= width then
		widget:SetPoint("TOPLEFT", page, "TOPLEFT", state.indent + state.rowX, state.rowY)
		state.rowX = state.rowX + widget:GetWidth() + 8
	else
		if state.lastKind then state.y = state.y - UI.ROW_GAP end
		widget:SetPoint("TOPLEFT", page, "TOPLEFT", state.indent, state.y)
		state.rowY = state.y
		state.rowX = widget:GetWidth() + 8
		state.y = state.y - widget:GetHeight()
	end
	state.lastKind = kind
end

local function RenderGroup(window, state, group, path, inherited)
	for _, entry in ipairs(SortedArgs(group.args)) do
		local option = entry.option
		if option.type == "group" then
			if option.inline then
				local childPath = { unpack(path) }
				table.insert(childPath, entry.key)
				local info = MakeInfo(window, childPath, option, inherited)
				if not IsHidden(option, info) then
					if state.lastKind then state.y = state.y - UI.ROW_GAP * 1.5 end
					local header = UI:Widget("header", window.page, {
						label = Text(option.name, info), small = true, width = window.pageWidth - state.indent,
					})
					header:SetPoint("TOPLEFT", window.page, "TOPLEFT", state.indent, state.y)
					header:SetPoint("RIGHT", window.page, "RIGHT")
					state.y = state.y - header:GetHeight()
					state.lastKind = "header"
					state.indent = state.indent + 12
					RenderGroup(window, state, option, childPath, Inherit(inherited, option, info))
					state.indent = state.indent - 12
				end
			end
		else
			AddControl(window, state, entry.key, option, path, inherited)
		end
	end
end

-- Gruppe und vererbte Felder zu einem Pfad finden
local function FindGroup(window, path)
	local group, inherited = window.root, Inherit({}, window.root)
	local walked = {}
	for _, key in ipairs(path) do
		local child = group.args and group.args[key]
		if not child or child.type ~= "group" then return nil end
		table.insert(walked, key)
		local info = MakeInfo(window, walked, child, inherited)
		inherited = Inherit(inherited, child, info)
		group = child
	end
	return group, inherited
end

local function Render(window)
	window.root = window.getOptions()
	UI:ReleaseAll(window.page)
	for _, button in ipairs(window.navButtons) do button:Hide() end

	-- Seitenleiste
	local nav = CollectNav(window)
	local selectedKey = window.selected and PathKey(window.selected)
	local found = false
	for _, item in ipairs(nav) do
		if PathKey(item.path) == selectedKey then found = true end
	end
	if not found and nav[1] then
		window.selected = nav[1].path
		selectedKey = PathKey(window.selected)
	end

	local y = -8
	for index, item in ipairs(nav) do
		local button = window.navButtons[index] or UI:CreateNavButton(window.sidebar)
		window.navButtons[index] = button
		button:ClearAllPoints()
		button:SetPoint("TOPLEFT", window.sidebar, "TOPLEFT", 4, y)
		button:SetPoint("RIGHT", window.sidebar, "RIGHT", -4, 0)
		button:Setup(item.label or "?", item.level, PathKey(item.path) == selectedKey)
		button:SetScript("OnClick", function()
			window.selected = item.path
			window.scroll:SetVerticalScroll(0)
			Refresh(window)
		end)
		button:Show()
		y = y - (item.level > 1 and 20 or 24)
	end

	-- Inhalt der gewählten Seite
	local state = { y = 0, indent = 0 }
	local group, inherited = FindGroup(window, window.selected or {})
	if group then
		local info = MakeInfo(window, window.selected, group, inherited)
		local title = UI:Widget("header", window.page, { label = Text(group.name, info), width = window.pageWidth })
		title:SetPoint("TOPLEFT", window.page, "TOPLEFT", 0, 0)
		title:SetPoint("RIGHT", window.page, "RIGHT")
		state.y = -title:GetHeight()
		state.lastKind = "header"
		if group.desc then
			local desc = UI:Widget("description", window.page, {
				label = Text(group.desc, info), width = window.pageWidth, fontObject = "GameFontHighlightSmall",
			})
			desc:SetPoint("TOPLEFT", window.page, "TOPLEFT", 0, state.y - 6)
			state.y = state.y - 6 - desc:GetHeight()
		end
		RenderGroup(window, state, group, window.selected, inherited)
	end
	window.page:SetHeight(math.max(1, -state.y + 20))
end

-- Öffnet (oder erstellt) das Fenster einer Optionstabelle. path wählt optional eine Seite.
function UI:OpenConfig(appName, title, getOptions, ...)
	local window = windows[appName]
	if not window then
		window = self:CreateWindow("ForeverUIConfig_" .. appName, title, 900, 620)
		window.appName = appName
		window.navButtons = {}
		window.Render = Render
		window.footer:SetText(FUI.L["Version: %s"]:format(FUI.version))
		windows[appName] = window

		-- Andere Teile melden Änderungen über AceConfigRegistry (NotifyChange)
		local registry = LibStub("AceConfigRegistry-3.0", true)
		if registry then
			registry.RegisterCallback(window, "ConfigTableChange", function(_, changedApp)
				if changedApp == appName then RequestRefresh(window) end
			end)
		end
	end
	window.getOptions = getOptions
	if select("#", ...) > 0 then
		window.selected = { ... }
	end
	window:Show()
	window:Raise()
	window:Render()
	return window
end

function UI:CloseConfig(appName)
	if windows[appName] then windows[appName]:Hide() end
end

function UI:RefreshConfig(appName)
	if windows[appName] then RequestRefresh(windows[appName]) end
end
