local _, ns = ...
local FUI = ns.FUI

--[[
	Bausteine für Fenster im Blizzard-Stil (Goldrahmen, dunkler Stein, Blizzard-Schriften).
	Alles basiert auf Blizzards eigenen Vorlagen aus Blizzard_SharedXML (Branch "forever"):
	ButtonFrameTemplate, InsetFrameTemplate, ScrollFrameTemplate, UICheckButtonTemplate,
	UISliderTemplate, WowStyle1DropdownTemplate, InputBoxTemplate, UIPanelButtonTemplate.

	Die Bedienelemente werden in Pools wiederverwendet, damit beim Neuzeichnen einer Seite
	keine Frames verloren gehen.
]]

local UI = {}
FUI.UI = UI

UI.SIDEBAR_WIDTH = 190
UI.ROW_GAP = 10
UI.CONTROL_WIDTH = 240

local function AtlasExists(atlas)
	return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) ~= nil
end

local function ShowTooltip(owner, title, text)
	if not title and not text then return end
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:SetText(title or "", 1, 0.82, 0)
	if text and text ~= "" then
		GameTooltip:AddLine(text, 1, 1, 1, true)
	end
	GameTooltip:Show()
end
UI.ShowTooltip = ShowTooltip

-- --- Fenster ---------------------------------------------------------------------

-- Fenster mit Titel, Seitenleiste links und scrollbarem Inhalt rechts
function UI:CreateWindow(name, title, width, height)
	local frame = CreateFrame("Frame", name, UIParent, "ButtonFrameTemplate")
	if ButtonFrameTemplate_HidePortrait then
		ButtonFrameTemplate_HidePortrait(frame)
	end
	frame:SetTitle(title)
	frame:SetSize(width, height)
	frame:SetPoint("CENTER")
	frame:SetFrameStrata("HIGH")
	frame:SetToplevel(true)
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
	frame:Hide()
	if frame.Inset then frame.Inset:Hide() end
	table.insert(UISpecialFrames, name) -- mit Esc schließbar

	local sidebar = CreateFrame("Frame", nil, frame, "InsetFrameTemplate")
	sidebar:SetPoint("TOPLEFT", 6, -26)
	sidebar:SetPoint("BOTTOMLEFT", 6, 26)
	sidebar:SetWidth(self.SIDEBAR_WIDTH)
	frame.sidebar = sidebar

	local content = CreateFrame("Frame", nil, frame, "InsetFrameTemplate")
	content:SetPoint("TOPLEFT", sidebar, "TOPRIGHT", 4, 0)
	content:SetPoint("BOTTOMRIGHT", -6, 26)
	frame.contentInset = content

	local scroll = CreateFrame("ScrollFrame", nil, content, "ScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 12, -12)
	scroll:SetPoint("BOTTOMRIGHT", -28, 10)
	local child = CreateFrame("Frame", nil, scroll)
	child:SetSize(width - self.SIDEBAR_WIDTH - 70, 1)
	scroll:SetScrollChild(child)
	frame.scroll = scroll
	frame.page = child
	frame.pageWidth = child:GetWidth()

	frame.footer = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	frame.footer:SetPoint("BOTTOMLEFT", 12, 9)

	return frame
end

-- Eintrag in der Seitenleiste; level 2 = eingerückter Unterpunkt
function UI:CreateNavButton(parent)
	local button = CreateFrame("Button", nil, parent)
	button:SetHeight(22)

	button.selected = button:CreateTexture(nil, "BACKGROUND")
	button.selected:SetAllPoints()
	button.selected:SetTexture("Interface\\QuestFrame\\UI-QuestLogTitleHighlight")
	button.selected:SetBlendMode("ADD")
	button.selected:SetVertexColor(1, 0.82, 0, 0.55)
	button.selected:Hide()

	button:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")

	button.text = button:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	button.text:SetJustifyH("LEFT")
	button.text:SetWordWrap(false)

	function button:Setup(text, level, isSelected)
		self.text:SetText(text)
		self.text:ClearAllPoints()
		self.text:SetPoint("LEFT", 10 + (level - 1) * 14, 0)
		self.text:SetPoint("RIGHT", -6, 0)
		self.text:SetFontObject(level > 1 and "GameFontHighlightSmall" or "GameFontNormal")
		self.selected:SetShown(isSelected)
		if isSelected then self.text:SetTextColor(1, 1, 1) end
	end
	return button
end

-- --- Pools -----------------------------------------------------------------------

local factories = {}
local pools = {}

local function Acquire(kind, parent)
	pools[kind] = pools[kind] or { free = {}, used = {} }
	local pool = pools[kind]
	local widget = table.remove(pool.free)
	if not widget then
		widget = factories[kind](parent)
		widget.poolKind = kind
	end
	widget:SetParent(parent)
	widget:ClearAllPoints()
	widget:Show()
	pool.used[widget] = true
	return widget
end

-- Gibt alle Bausteine einer Seite frei
function UI:ReleaseAll(parent)
	for _, pool in pairs(pools) do
		for widget in pairs(pool.used) do
			if widget:GetParent() == parent then
				widget:Hide()
				widget:ClearAllPoints()
				pool.used[widget] = nil
				table.insert(pool.free, widget)
			end
		end
	end
end

-- --- Bausteine -------------------------------------------------------------------
-- Jeder Baustein hat :Setup(def) und liefert seine Höhe über :GetHeight().
-- def: label, desc, disabled, get, set, plus typabhängige Felder.

factories.header = function(parent)
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetHeight(30)
	frame.text = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	frame.text:SetPoint("TOPLEFT", 0, -4)
	frame.line = frame:CreateTexture(nil, "ARTWORK")
	frame.line:SetPoint("BOTTOMLEFT", 0, 2)
	frame.line:SetPoint("BOTTOMRIGHT", 0, 2)
	if AtlasExists("Options_HorizontalDivider") then
		frame.line:SetAtlas("Options_HorizontalDivider")
		frame.line:SetHeight(2)
	else
		frame.line:SetColorTexture(1, 0.82, 0, 0.35)
		frame.line:SetHeight(1)
	end
	function frame:Setup(def)
		self.text:SetFontObject(def.small and "GameFontNormal" or "GameFontNormalLarge")
		self.text:SetText(def.label)
		self:SetHeight(def.small and 24 or 30)
	end
	return frame
end

factories.description = function(parent)
	local frame = CreateFrame("Frame", nil, parent)
	frame.text = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	frame.text:SetPoint("TOPLEFT")
	frame.text:SetJustifyH("LEFT")
	frame.text:SetJustifyV("TOP")
	function frame:Setup(def)
		self.text:SetFontObject(def.fontObject or "GameFontHighlight")
		self.text:SetWidth(def.width)
		self.text:SetText(def.label or "")
		self:SetSize(def.width, math.max(12, self.text:GetStringHeight()))
	end
	return frame
end

factories.toggle = function(parent)
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetHeight(26)
	frame.check = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
	frame.check:SetSize(26, 26)
	frame.check:SetPoint("LEFT")
	frame.label = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	frame.label:SetPoint("LEFT", frame.check, "RIGHT", 4, 1)
	frame.label:SetJustifyH("LEFT")
	function frame:Setup(def)
		self.def = def
		self:SetWidth(def.width)
		self.label:SetWidth(def.width - 34)
		self.label:SetText(def.label)
		self.check:SetChecked(def.get() and true or false)
		self.check:SetEnabled(not def.disabled)
		self.label:SetFontObject(def.disabled and "GameFontDisable" or "GameFontHighlight")
		self.check:SetScript("OnClick", function(button) def.set(button:GetChecked()) end)
		self.check:SetScript("OnEnter", function(button) ShowTooltip(button, def.label, def.desc) end)
		self.check:SetScript("OnLeave", GameTooltip_Hide)
	end
	return frame
end

factories.range = function(parent)
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetHeight(48)
	frame.label = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	frame.label:SetPoint("TOPLEFT", 0, 0)
	frame.slider = CreateFrame("Slider", nil, frame, "UISliderTemplate")
	frame.slider:SetPoint("TOPLEFT", 2, -20)
	frame.slider:SetSize(UI.CONTROL_WIDTH, 17)
	frame.slider:SetObeyStepOnDrag(true)
	frame.value = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	frame.value:SetPoint("LEFT", frame.slider, "RIGHT", 12, 0)
	function frame:Setup(def)
		self.def = def
		self:SetWidth(def.width)
		self.label:SetText(def.label)
		self.label:SetFontObject(def.disabled and "GameFontDisable" or "GameFontNormal")
		local function Format(value)
			if def.isPercent then return ("%d %%"):format(math.floor(value * 100 + 0.5)) end
			if (def.step or 1) < 1 then return ("%.2f"):format(value) end
			return tostring(math.floor(value + 0.5))
		end
		self.slider:SetScript("OnValueChanged", nil)
		self.slider:SetMinMaxValues(def.min, def.max)
		self.slider:SetValueStep(def.step or 1)
		self.slider:SetValue(def.get() or def.min)
		self.value:SetText(Format(self.slider:GetValue()))
		if def.disabled then self.slider:Disable() else self.slider:Enable() end
		self.slider:SetAlpha(def.disabled and 0.5 or 1)
		self.slider:SetScript("OnValueChanged", function(slider, value, userInput)
			self.value:SetText(Format(value))
			if userInput then def.set(value) end
		end)
		-- Erst beim Loslassen neu zeichnen, nicht bei jedem Zwischenwert
		self.slider:SetScript("OnMouseUp", function() if def.onRelease then def.onRelease() end end)
		self.slider:SetScript("OnEnter", function(slider) ShowTooltip(slider, def.label, def.desc) end)
		self.slider:SetScript("OnLeave", GameTooltip_Hide)
	end
	return frame
end

factories.select = function(parent)
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetHeight(50)
	frame.label = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	frame.label:SetPoint("TOPLEFT", 0, 0)
	frame.dropdown = CreateFrame("DropdownButton", nil, frame, "WowStyle1DropdownTemplate")
	frame.dropdown:SetPoint("TOPLEFT", 0, -18)
	frame.dropdown:SetWidth(UI.CONTROL_WIDTH)
	function frame:Setup(def)
		self.def = def
		self:SetWidth(def.width)
		self.label:SetText(def.label)
		self.label:SetFontObject(def.disabled and "GameFontDisable" or "GameFontNormal")
		local keys = def.sorting
		if not keys then
			keys = {}
			for key in pairs(def.values) do table.insert(keys, key) end
			table.sort(keys, function(a, b) return tostring(def.values[a]) < tostring(def.values[b]) end)
		end
		self.dropdown:SetupMenu(function(_, root)
			for _, key in ipairs(keys) do
				if def.values[key] ~= nil then
					root:CreateRadio(tostring(def.values[key]),
						function() return def.get() == key end,
						function() def.set(key) end)
				end
			end
		end)
		local current = def.get()
		if current == nil or def.values[current] == nil then
			self.dropdown:SetDefaultText(def.placeholder or "-")
		end
		self.dropdown:SetEnabled(not def.disabled)
		self.dropdown:SetScript("OnEnter", function(dropdown) ShowTooltip(dropdown, def.label, def.desc) end)
		self.dropdown:SetScript("OnLeave", GameTooltip_Hide)
	end
	return frame
end

factories.input = function(parent)
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetHeight(46)
	frame.label = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	frame.label:SetPoint("TOPLEFT", 0, 0)
	frame.edit = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
	frame.edit:SetPoint("TOPLEFT", 6, -18)
	frame.edit:SetSize(UI.CONTROL_WIDTH, 22)
	frame.edit:SetAutoFocus(false)
	function frame:Setup(def)
		self.def = def
		self:SetWidth(def.width)
		self.label:SetText(def.label)
		self.label:SetFontObject(def.disabled and "GameFontDisable" or "GameFontNormal")
		self.edit:SetText(def.get() or "")
		if def.disabled then self.edit:Disable() else self.edit:Enable() end
		self.edit:SetScript("OnEnterPressed", function(edit)
			edit:ClearFocus()
			def.set(edit:GetText())
		end)
		self.edit:SetScript("OnEscapePressed", function(edit)
			edit:SetText(def.get() or "")
			edit:ClearFocus()
		end)
		self.edit:SetScript("OnEnter", function(edit) ShowTooltip(edit, def.label, def.desc) end)
		self.edit:SetScript("OnLeave", GameTooltip_Hide)
	end
	return frame
end

factories.execute = function(parent)
	local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	button:SetHeight(24)
	function button:Setup(def)
		self:SetText(def.label)
		self:SetWidth(math.max(120, self:GetFontString():GetStringWidth() + 36))
		self:SetEnabled(not def.disabled)
		self:SetScript("OnClick", function() def.func() end)
		self:SetScript("OnEnter", function(b) ShowTooltip(b, def.label, def.desc) end)
		self:SetScript("OnLeave", GameTooltip_Hide)
	end
	return button
end

-- Bausteine anfordern: UI:Widget("toggle", parent, def)
function UI:Widget(kind, parent, def)
	local widget = Acquire(kind, parent)
	widget:Setup(def)
	return widget
end

-- Sicherheitsabfrage im Blizzard-Stil
StaticPopupDialogs["FOREVERUI_CONFIRM"] = {
	text = "%s",
	button1 = YES,
	button2 = NO,
	OnAccept = function(_, data) if data and data.func then data.func() end end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	preferredIndex = 3,
}

function UI:Confirm(text, func)
	StaticPopup_Show("FOREVERUI_CONFIRM", text, nil, { func = func })
end
