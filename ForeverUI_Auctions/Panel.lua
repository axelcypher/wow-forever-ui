local _, ns = ...
local FUI = _G.ForeverUI
local L = FUI.L
local Auctions = ns.Auctions
local Money = Auctions.FormatMoney
local MoneyExact = Auctions.FormatMoneyExact

--[[
	Panel des Moduls "Auctions": ein eigenes Fenster rechts neben Blizzards Auktionshaus.

	Es wird an AuctionHouseFrame nur angeheftet (SetPoint des eigenen Fensters) und folgt dessen
	Sichtbarkeit über HookScript("OnShow"/"OnHide"); in Blizzards Reiter oder Frames wird nichts
	eingebaut. Ist das Panel geschlossen (oder "automatisch zeigen" aus), öffnet ein kleiner
	Münzknopf neben dem Auktionshaus es wieder. Andere Addons am Auktionshaus (z. B. Auctionator)
	bleiben unberührt.

	Aufbau von oben nach unten: Scan-Knopf mit Status und Menü, Liste der Gegenstände unter
	Händlerpreis (nach Gewinn sortiert; Klick wählt, Rechtsklick-Menü zum Ignorieren), darunter
	die Auktionen des gewählten Gegenstands mit Kaufknöpfen, unten der Sitzungsgewinn.
]]

local Panel = {}
ns.Panel = Panel

local WIDTH = 420
local ROW_HEIGHT = 20
local DETAIL_ROW_HEIGHT = 22
local DETAIL_HEIGHT = 236

local frame, toggle
local hooked = false

local function QualityName(name, quality, itemID)
	name = name or C_Item.GetItemNameByID(itemID) or ("item:" .. itemID)
	local color = ITEM_QUALITY_COLORS and quality and ITEM_QUALITY_COLORS[quality]
	if color and color.hex then
		return color.hex .. name .. "|r"
	end
	return name
end

local function Percent(profit, cost)
	if not cost or cost <= 0 then return "" end
	return ("%d %%"):format(math.floor(profit / cost * 100 + 0.5))
end

local function FontString(parent, font, justify)
	local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
	fs:SetJustifyH(justify or "LEFT")
	fs:SetWordWrap(false)
	return fs
end

local function AddTooltipMoney(left, amount)
	GameTooltip:AddDoubleLine(left, MoneyExact(amount), 1, 0.82, 0, 1, 1, 1)
end

-- --- Ergebnisliste ---------------------------------------------------------------------
-- Spalten: Symbol | Name | Menge | billigster Stückpreis | Händlerpreis | Gewinn

local COLUMNS = {
	name = { x = 22, width = 134 },
	qty = { x = 158, width = 34 },
	cheapest = { x = 196, width = 58 },
	vendor = { x = 258, width = 58 },
	profit = { x = 320, width = 62 },
}

local function ShowRowTooltip(button)
	local row = button.row
	if not row then return end
	GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
	GameTooltip:SetItemByID(row.itemID)
	GameTooltip:AddLine(" ")
	GameTooltip:AddDoubleLine(L["Quantity below vendor price"], row.qty, 1, 0.82, 0, 1, 1, 1)
	AddTooltipMoney(L["Cheapest per unit"], row.minUnit)
	AddTooltipMoney(L["Vendor price per unit"], row.sellPrice)
	AddTooltipMoney(L["Buying all costs"], row.cost)
	AddTooltipMoney(L["Vendor pays"], row.value)
	GameTooltip:AddDoubleLine(L["Profit"], MoneyExact(row.profit) .. " (" .. Percent(row.profit, row.cost) .. ")",
		1, 0.82, 0, 0.2, 1, 0.2)
	GameTooltip:AddLine(L["Click: show auctions. Right-click: menu."], 0.6, 0.6, 0.6, true)
	GameTooltip:Show()
end

local function OpenRowMenu(button)
	local row = button.row
	if not row then return end
	if not (MenuUtil and MenuUtil.CreateContextMenu) then
		Auctions:IgnoreItem(row.itemID)
		return
	end
	MenuUtil.CreateContextMenu(button, function(_, root)
		root:CreateTitle(QualityName(row.name, row.quality, row.itemID))
		root:CreateButton(L["Ignore this item"], function()
			Auctions:IgnoreItem(row.itemID)
		end)
	end)
end

local function SetupResultRow(button)
	button:SetHeight(ROW_HEIGHT)
	button:RegisterForClicks("LeftButtonUp", "RightButtonUp")

	button.selected = button:CreateTexture(nil, "BACKGROUND")
	button.selected:SetAllPoints()
	button.selected:SetColorTexture(1, 0.82, 0, 0.18)
	button:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")

	button.icon = button:CreateTexture(nil, "ARTWORK")
	button.icon:SetSize(16, 16)
	button.icon:SetPoint("LEFT", 3, 0)

	for key, column in pairs(COLUMNS) do
		local fs = FontString(button, "GameFontHighlightSmall", key == "name" and "LEFT" or "RIGHT")
		fs:SetPoint("LEFT", column.x, 0)
		fs:SetWidth(column.width)
		button[key] = fs
	end

	button:SetScript("OnClick", function(self, mouseButton)
		if mouseButton == "RightButton" then
			OpenRowMenu(self)
		elseif self.row then
			Auctions:SelectRow(self.row)
		end
	end)
	button:SetScript("OnEnter", ShowRowTooltip)
	button:SetScript("OnLeave", GameTooltip_Hide)
	button.isSetUp = true
end

local function UpdateRowSelection(button)
	local target = Auctions.target
	button.selected:SetShown(target ~= nil and button.row ~= nil and target.itemID == button.row.itemID)
end

local function InitResultRow(button, row)
	if not button.isSetUp then SetupResultRow(button) end
	button.row = row
	button.icon:SetTexture(row.icon or 134400) -- Fragezeichen
	button.name:SetText(QualityName(row.name, row.quality, row.itemID))
	button.qty:SetText(row.qty)
	button.cheapest:SetText(Money(row.minUnit))
	button.vendor:SetText(Money(row.sellPrice))
	button.profit:SetText("|cff33ff33" .. Money(row.profit) .. "|r")
	UpdateRowSelection(button)
end

-- --- Auktionen des gewählten Gegenstands -----------------------------------------------------
-- Spalten: Menge | Preis gesamt | Stückpreis | Gewinn | Kaufen

local DETAIL_COLUMNS = {
	qty = { x = 4, width = 40 },
	total = { x = 48, width = 84 },
	unit = { x = 136, width = 84 },
	profit = { x = 224, width = 84 },
}

local function SetupDetailRow(button)
	button:SetHeight(DETAIL_ROW_HEIGHT)
	for key, column in pairs(DETAIL_COLUMNS) do
		local fs = FontString(button, "GameFontHighlightSmall", "RIGHT")
		fs:SetPoint("LEFT", column.x, 0)
		fs:SetWidth(column.width)
		button[key] = fs
	end
	local buy = CreateFrame("Button", nil, button, "UIPanelButtonTemplate")
	buy:SetSize(64, 20)
	buy:SetPoint("RIGHT", -2, 0)
	buy:SetText(L["Buy"])
	-- Ein Klick = genau ein Kauf (PlaceBid braucht das Hardware-Ereignis dieses Klicks)
	buy:SetScript("OnClick", function(self)
		local data = self:GetParent().data
		if data and data.auction then
			Auctions:BuyAuction(data.auction)
		end
	end)
	buy:SetScript("OnEnter", function(self)
		local data = self:GetParent().data
		if not data or not data.auction then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		if data.auction.link then
			GameTooltip:SetHyperlink(data.auction.link)
		else
			GameTooltip:SetText(L["Buy"])
		end
		GameTooltip:AddLine(" ")
		AddTooltipMoney(L["Price"], data.auction.buyout)
		GameTooltip:Show()
	end)
	buy:SetScript("OnLeave", GameTooltip_Hide)
	button.buy = buy
	button.isSetUp = true
end

local function UpdateBuyButton(button)
	local data = button.data
	local auction = data and data.auction
	button.buy:SetShown(auction ~= nil)
	if auction then
		button.buy:SetEnabled(Auctions:CanBuy() and GetMoney() >= auction.buyout)
	end
end

local function InitDetailRow(button, data)
	if not button.isSetUp then SetupDetailRow(button) end
	button.data = data
	local sellPrice = Auctions.target and Auctions.target.sellPrice or 0
	local entry = data.auction or data.tier
	local quantity = entry.quantity
	local cost = entry.cost
	button.qty:SetText(quantity)
	button.total:SetText(Money(cost))
	button.unit:SetText(Money(cost / quantity))
	button.profit:SetText("|cff33ff33" .. Money(sellPrice * quantity - cost) .. "|r")
	UpdateBuyButton(button)
end

-- --- Aufbau -------------------------------------------------------------------------------

local function CreateScrollList(parent, rowHeight, initializer)
	local box = CreateFrame("Frame", nil, parent, "WowScrollBoxList")
	local bar = CreateFrame("EventFrame", nil, parent, "MinimalScrollBar")
	bar:SetPoint("TOPLEFT", box, "TOPRIGHT", 4, 0)
	bar:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 4, 0)
	local view = CreateScrollBoxListLinearView()
	view:SetElementExtent(rowHeight)
	view:SetElementInitializer("Button", initializer)
	ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)
	return box
end

local function ShowMenu(owner)
	if not (MenuUtil and MenuUtil.CreateContextMenu) then
		FUI:OpenOptions("module_Auctions")
		return
	end
	MenuUtil.CreateContextMenu(owner, function(_, root)
		local profile = Auctions.db.profile
		root:CreateCheckbox(L["Show automatically at the auction house"],
			function() return profile.autoShow end,
			function() profile.autoShow = not profile.autoShow end)
		root:CreateCheckbox(L["Sell button at merchants"],
			function() return profile.sellHelper end,
			function()
				profile.sellHelper = not profile.sellHelper
				Auctions:Changed("settings")
			end)
		root:CreateDivider()
		root:CreateButton(L["Clear ignore list (%d)"]:format(Auctions:CountIgnored()), function()
			Auctions:ClearIgnored()
		end)
		root:CreateButton(L["Reset session"], function() Auctions:ResetSession() end)
		root:CreateDivider()
		root:CreateButton(L["Options"], function() FUI:OpenOptions("module_Auctions") end)
	end)
end

local function CreateCommodityBar(parent)
	local bar = CreateFrame("Frame", nil, parent)
	bar:SetHeight(24)

	bar.label = FontString(bar, "GameFontNormalSmall")
	bar.label:SetPoint("LEFT", 4, 0)
	bar.label:SetText(L["Quantity"])

	bar.edit = CreateFrame("EditBox", nil, bar, "InputBoxTemplate")
	bar.edit:SetSize(52, 20)
	bar.edit:SetPoint("LEFT", bar.label, "RIGHT", 10, 0)
	bar.edit:SetAutoFocus(false)
	bar.edit:SetNumeric(true)
	bar.edit:SetMaxLetters(6)
	bar.edit:SetScript("OnEnterPressed", function(edit) edit:ClearFocus() end)
	bar.edit:SetScript("OnEscapePressed", function(edit) edit:ClearFocus() end)
	bar.edit:SetScript("OnTextChanged", function(_, userInput)
		if userInput then Panel:UpdateCommodityBar() end
	end)

	bar.buy = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
	bar.buy:SetSize(70, 22)
	bar.buy:SetPoint("LEFT", bar.edit, "RIGHT", 8, 0)
	bar.buy:SetText(L["Buy"])
	-- Erster Klick: verbindlichen Preis anfragen (StartCommoditiesPurchase)
	bar.buy:SetScript("OnClick", function()
		bar.edit:ClearFocus()
		Auctions:StartCommodityPurchase(bar.edit:GetNumber())
	end)

	bar.confirm = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
	bar.confirm:SetSize(96, 22)
	bar.confirm:SetPoint("RIGHT", -74, 0)
	bar.confirm:SetText(L["Buy now"])
	-- Zweiter Klick: Kauf zum angezeigten Preis (ConfirmCommoditiesPurchase)
	bar.confirm:SetScript("OnClick", function() Auctions:ConfirmCommodityPurchase() end)

	bar.cancel = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
	bar.cancel:SetSize(70, 22)
	bar.cancel:SetPoint("RIGHT", -2, 0)
	bar.cancel:SetText(CANCEL or L["Cancel"])
	bar.cancel:SetScript("OnClick", function() Auctions:CancelCommodity() end)

	bar.info = FontString(bar, "GameFontHighlightSmall")
	bar.info:SetPoint("LEFT", bar.buy, "RIGHT", 8, 0)
	bar.info:SetPoint("RIGHT", -4, 0)

	-- Restzeit des Angebots; läuft es ab, wird der Kauf verworfen
	bar:SetScript("OnUpdate", function(self, elapsed)
		self.elapsed = (self.elapsed or 0) + elapsed
		if self.elapsed < 0.25 then return end
		self.elapsed = 0
		local pending = Auctions.pending
		if pending and pending.kind == "commodity" and pending.state == "confirm" then
			if C_AuctionHouse.GetQuoteDurationRemaining() <= 0 then
				Auctions:CancelCommodity(L["The price quote expired. Click Buy again."])
			else
				Panel:UpdateCommodityBar()
			end
		end
	end)
	return bar
end

local function CreatePanel()
	local f = CreateFrame("Frame", "ForeverUIAuctionsPanel", UIParent, "ButtonFrameTemplate")
	if ButtonFrameTemplate_HidePortrait then ButtonFrameTemplate_HidePortrait(f) end
	if f.Inset then f.Inset:Hide() end
	f:SetTitle(L["Below vendor price"])
	f:SetWidth(WIDTH)
	f:EnableMouse(true)
	f:Hide()
	if f.CloseButton then
		f.CloseButton:SetScript("OnClick", function() f:Hide() end)
	end

	-- Kopfzeile: Scan, Status, Menü
	f.scan = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	f.scan:SetSize(100, 22)
	f.scan:SetPoint("TOPLEFT", 12, -30)
	f.scan:SetText(L["Full scan"])
	f.scan:SetScript("OnClick", function() Auctions:StartScan(IsShiftKeyDown()) end)
	f.scan:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(L["Full scan"], 1, 0.82, 0)
		GameTooltip:AddLine(L["Reads the whole auction house at once. The server allows this only every 15 minutes."], 1, 1, 1, true)
		local cooldown = Auctions:GetScanCooldown()
		if cooldown > 0 then
			GameTooltip:AddLine(L["Next scan in %s (shift-click: try anyway)."]:format(SecondsToClock(cooldown)), 1, 0.5, 0.25, true)
		end
		GameTooltip:Show()
	end)
	f.scan:SetScript("OnLeave", GameTooltip_Hide)

	f.menu = CreateFrame("Button", nil, f)
	f.menu:SetSize(20, 20)
	f.menu:SetPoint("TOPRIGHT", -10, -31)
	f.menu:SetNormalTexture("Interface\\Buttons\\UI-OptionsButton")
	f.menu:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
	f.menu:SetScript("OnClick", ShowMenu)
	f.menu:SetScript("OnEnter", function(self) FUI.UI.ShowTooltip(self, L["Settings menu"], nil) end)
	f.menu:SetScript("OnLeave", GameTooltip_Hide)

	f.status = FontString(f, "GameFontHighlightSmall")
	f.status:SetPoint("LEFT", f.scan, "RIGHT", 8, 0)
	f.status:SetPoint("RIGHT", f.menu, "LEFT", -6, 0)

	-- Spaltenköpfe
	local heads = {
		{ "name", L["Item"], "LEFT" }, { "qty", L["Qty"], "RIGHT" }, { "cheapest", L["Cheapest"], "RIGHT" },
		{ "vendor", L["Vendor"], "RIGHT" }, { "profit", L["Profit"], "RIGHT" },
	}
	for _, head in ipairs(heads) do
		local column = COLUMNS[head[1]]
		local fs = FontString(f, "GameFontNormalSmall", head[3])
		fs:SetPoint("TOPLEFT", 8 + 4 + column.x, -62)
		fs:SetWidth(column.width)
		fs:SetText(head[2])
	end

	-- Unten: Auktionen des gewählten Gegenstands
	local detail = CreateFrame("Frame", nil, f, "InsetFrameTemplate")
	detail:SetPoint("BOTTOMLEFT", 8, 28)
	detail:SetPoint("BOTTOMRIGHT", -8, 28)
	detail:SetHeight(DETAIL_HEIGHT)
	f.detail = detail

	-- Mitte: Gegenstände unter Händlerpreis
	local listInset = CreateFrame("Frame", nil, f, "InsetFrameTemplate")
	listInset:SetPoint("TOPLEFT", 8, -76)
	listInset:SetPoint("TOPRIGHT", -8, -76)
	listInset:SetPoint("BOTTOM", detail, "TOP", 0, 6)
	f.list = CreateScrollList(listInset, ROW_HEIGHT, InitResultRow)
	f.list:SetPoint("TOPLEFT", 4, -4)
	f.list:SetPoint("BOTTOMRIGHT", -18, 4)
	f.listEmpty = FontString(listInset, "GameFontDisable", "CENTER")
	f.listEmpty:SetWordWrap(true)
	f.listEmpty:SetPoint("LEFT", 16, 0)
	f.listEmpty:SetPoint("RIGHT", -16, 0)

	-- Kopf des Detailbereichs
	detail.icon = detail:CreateTexture(nil, "ARTWORK")
	detail.icon:SetSize(20, 20)
	detail.icon:SetPoint("TOPLEFT", 8, -6)
	detail.refresh = CreateFrame("Button", nil, detail)
	detail.refresh:SetSize(20, 20)
	detail.refresh:SetPoint("TOPRIGHT", -6, -6)
	detail.refresh:SetNormalTexture("Interface\\Buttons\\UI-RefreshButton")
	detail.refresh:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
	detail.refresh:SetScript("OnClick", function() Auctions:SearchTarget() end)
	detail.refresh:SetScript("OnEnter", function(self) FUI.UI.ShowTooltip(self, L["Search again"], nil) end)
	detail.refresh:SetScript("OnLeave", GameTooltip_Hide)
	detail.vendor = FontString(detail, "GameFontHighlightSmall", "RIGHT")
	detail.vendor:SetPoint("RIGHT", detail.refresh, "LEFT", -6, 0)
	detail.name = FontString(detail, "GameFontNormal")
	detail.name:SetPoint("LEFT", detail.icon, "RIGHT", 6, 0)
	detail.name:SetPoint("RIGHT", detail.vendor, "LEFT", -6, 0)

	detail.summary = FontString(detail, "GameFontHighlightSmall")
	detail.summary:SetPoint("TOPLEFT", 8, -32)
	detail.summary:SetPoint("TOPRIGHT", -8, -32)

	local detailHeads = {
		{ "qty", L["Qty"] }, { "total", L["Price"] }, { "unit", L["Per unit"] }, { "profit", L["Profit"] },
	}
	detail.heads = {}
	for _, head in ipairs(detailHeads) do
		local column = DETAIL_COLUMNS[head[1]]
		local fs = FontString(detail, "GameFontNormalSmall", "RIGHT")
		fs:SetPoint("TOPLEFT", 4 + column.x, -48)
		fs:SetWidth(column.width)
		fs:SetText(head[2])
		table.insert(detail.heads, fs)
	end

	detail.bar = CreateCommodityBar(detail)
	detail.bar:SetPoint("BOTTOMLEFT", 6, 4)
	detail.bar:SetPoint("BOTTOMRIGHT", -6, 4)

	detail.message = FontString(detail, "GameFontHighlightSmall")
	detail.message:SetPoint("BOTTOMLEFT", 8, 32)
	detail.message:SetPoint("BOTTOMRIGHT", -8, 32)

	detail.list = CreateScrollList(detail, DETAIL_ROW_HEIGHT, InitDetailRow)
	detail.list:SetPoint("TOPLEFT", 4, -62)
	detail.list:SetPoint("BOTTOMRIGHT", -18, 46)

	detail.hint = FontString(detail, "GameFontDisable", "CENTER")
	detail.hint:SetWordWrap(true)
	detail.hint:SetPoint("LEFT", 16, 0)
	detail.hint:SetPoint("RIGHT", -16, 0)
	detail.hint:SetText(L["Click an item above to see its auctions."])

	-- Fußzeile: Gewinn der Sitzung
	f.footer = FontString(f, "GameFontHighlightSmall")
	f.footer:SetPoint("BOTTOMLEFT", 12, 9)
	f.footer:SetPoint("BOTTOMRIGHT", -12, 9)

	-- Wartezeit des Vollscans sekündlich nachführen
	f:SetScript("OnUpdate", function(self, elapsed)
		self.elapsed = (self.elapsed or 0) + elapsed
		if self.elapsed >= 1 then
			self.elapsed = 0
			Panel:RefreshStatus()
		end
	end)
	f:SetScript("OnShow", function()
		if toggle then toggle:Hide() end
		Panel:RefreshAll()
	end)
	f:SetScript("OnHide", function()
		if Auctions:IsEnabled() and AuctionHouseFrame and AuctionHouseFrame:IsShown() and toggle then
			toggle:Show()
		end
	end)
	return f
end

-- Münzknopf neben dem Auktionshaus: öffnet das Panel
local function CreateToggle()
	local button = CreateFrame("Button", "ForeverUIAuctionsToggle", UIParent)
	button:SetSize(30, 30)
	button:SetNormalTexture("Interface\\Icons\\INV_Misc_Coin_02")
	button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
	button:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")
	button:Hide()
	button:SetScript("OnClick", function() Panel:Show() end)
	button:SetScript("OnEnter", function(self)
		FUI.UI.ShowTooltip(self, L["Below vendor price"], L["Shows auctions you can buy below the vendor sell price."])
	end)
	button:SetScript("OnLeave", GameTooltip_Hide)
	return button
end

local function Anchor()
	frame:ClearAllPoints()
	frame:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPRIGHT", 4, 0)
	frame:SetPoint("BOTTOMLEFT", AuctionHouseFrame, "BOTTOMRIGHT", 4, 0)
	frame:SetFrameStrata(AuctionHouseFrame:GetFrameStrata())
	toggle:ClearAllPoints()
	toggle:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPRIGHT", 4, -28)
	toggle:SetFrameStrata(AuctionHouseFrame:GetFrameStrata())
end

-- --- Anzeigen ---------------------------------------------------------------------------

function Panel:Show()
	if not AuctionHouseFrame or not AuctionHouseFrame:IsShown() then return end
	if not frame then
		frame = CreatePanel()
	end
	toggle = toggle or CreateToggle()
	Anchor()
	frame:Show()
end

function Panel:OnAuctionHouseShow()
	if not Auctions:IsEnabled() then return end
	toggle = toggle or CreateToggle()
	if Auctions.db.profile.autoShow then
		self:Show()
	else
		-- Nur den Münzknopf anheften; das Panel entsteht erst beim ersten Öffnen
		toggle:ClearAllPoints()
		toggle:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPRIGHT", 4, -28)
		toggle:SetFrameStrata(AuctionHouseFrame:GetFrameStrata())
		toggle:Show()
	end
end

function Panel:HideAll()
	if frame then frame:Hide() end
	if toggle then toggle:Hide() end
end

function Panel:HookAuctionHouse()
	if hooked or not AuctionHouseFrame then return end
	hooked = true
	AuctionHouseFrame:HookScript("OnShow", function() Panel:OnAuctionHouseShow() end)
	AuctionHouseFrame:HookScript("OnHide", function() Panel:HideAll() end)
end

function Panel:IsShown()
	return frame ~= nil and frame:IsShown()
end

-- Panel oder Münzknopf sichtbar
function Panel:IsActive()
	return self:IsShown() or (toggle ~= nil and toggle:IsShown())
end

-- --- Aktualisieren --------------------------------------------------------------------------

function Panel:RefreshStatus()
	if not self:IsShown() then return end
	local scan = Auctions.scan
	local text
	if scan.state == "waiting" then
		text = L["Waiting for the server..."]
	elseif scan.state == "reading" then
		text = L["Reading auctions %d / %d"]:format(scan.done or 0, scan.total or 0)
	elseif scan.state == "pricing" then
		text = L["Loading item data %d / %d"]:format(scan.done or 0, scan.total or 0)
	elseif scan.state == "failed" then
		text = "|cffff5050" .. (scan.message or "") .. "|r"
	elseif Auctions.scanTime then
		text = L["%d auctions scanned at %s"]:format(Auctions.scanAuctions or 0, date("%H:%M", Auctions.scanTime))
		if not scan.own and scan.state == "done" then
			text = text .. " " .. L["(scan of another addon)"]
		end
	else
		text = L["No scan yet."]
	end
	local cooldown = Auctions:GetScanCooldown()
	if cooldown > 0 and not Auctions:IsScanning() and scan.state ~= "failed" then
		text = text .. "  |cff999999" .. L["next in %s"]:format(SecondsToClock(cooldown)) .. "|r"
	end
	frame.status:SetText(text)
	frame.scan:SetEnabled(Auctions.ahOpen and not Auctions:IsScanning())
end

function Panel:RefreshList()
	if not self:IsShown() then return end
	local rows = Auctions:GetVisibleRows()
	frame.list:SetDataProvider(CreateDataProvider(rows), ScrollBoxConstants.RetainScrollPosition)
	if #rows > 0 then
		frame.listEmpty:Hide()
	else
		if not Auctions.rows then
			frame.listEmpty:SetText(L["Click Full scan to search the whole auction house for items below the vendor price."])
		else
			frame.listEmpty:SetText(L["Nothing below the vendor price with your minimum profit."])
		end
		frame.listEmpty:Show()
	end
end

local function UpdateSelections()
	frame.list:ForEachFrame(function(button)
		if button.isSetUp then UpdateRowSelection(button) end
	end)
end

local TARGET_TEXTS = {
	searching = function() return L["Searching the auction house..."] end,
	throttled = function() return L["The auction house is busy. The search starts as soon as it is ready."] end,
	noanswer = function() return L["No search result. Click the refresh button to try again."] end,
	dropped = function() return L["The server dropped the search (too many requests). Click the refresh button."] end,
	empty = function() return L["No auctions below the vendor price any more."] end,
	closed = function() return L["Open the auction house first."] end,
}

function Panel:UpdateCommodityBar()
	local detail = frame.detail
	local bar = detail.bar
	local target = Auctions.target
	local show = target ~= nil and target.isCommodity and (target.state == "ready" or Auctions.pending ~= nil)
	bar:SetShown(show)
	if not show then return end

	local pending = Auctions.pending
	local confirming = pending and pending.kind == "commodity" and pending.state == "confirm"
	bar.label:SetShown(not confirming)
	bar.edit:SetShown(not confirming)
	bar.buy:SetShown(not confirming)
	bar.confirm:SetShown(confirming and true or false)
	bar.cancel:SetShown(pending ~= nil and pending.kind == "commodity" and pending.state ~= "buying")

	if target.quantityDirty and not bar.edit:HasFocus() then
		target.quantityDirty = false
		bar.edit:SetNumber(target.qty)
	end

	bar.info:ClearAllPoints()
	if confirming then
		bar.info:SetPoint("LEFT", 4, 0)
		bar.info:SetPoint("RIGHT", bar.confirm, "LEFT", -6, 0)
		local profit = pending.value - pending.total
		bar.info:SetText(L["%d for %s, profit %s (%d s)"]:format(pending.quantity, Money(pending.total),
			"|cff33ff33" .. Money(profit) .. "|r", C_AuctionHouse.GetQuoteDurationRemaining()))
		bar.confirm:SetEnabled(GetMoney() >= pending.total)
	else
		bar.info:SetPoint("LEFT", bar.buy, "RIGHT", 8, 0)
		bar.info:SetPoint("RIGHT", bar.cancel:IsShown() and bar.cancel or bar, bar.cancel:IsShown() and "LEFT" or "RIGHT", -4, 0)
		if pending and pending.kind == "commodity" then
			bar.info:SetText(pending.state == "buying" and L["Buying..."] or L["Asking for the price..."])
			bar.buy:Disable()
		else
			local quantity = math.min(bar.edit:GetNumber(), target.qty)
			local cost = Auctions.ExpectedCost(target, quantity)
			if quantity > 0 then
				bar.info:SetText(L["about %s, profit %s"]:format(Money(cost),
					"|cff33ff33" .. Money(target.sellPrice * quantity - cost) .. "|r"))
			else
				bar.info:SetText(L["max. %d"]:format(target.qty))
			end
			bar.buy:SetEnabled(Auctions:CanBuy() and quantity > 0 and GetMoney() >= cost)
		end
	end
end

function Panel:RefreshDetail()
	if not self:IsShown() then return end
	local detail = frame.detail
	local target = Auctions.target
	local hasTarget = target ~= nil
	detail.icon:SetShown(hasTarget)
	detail.name:SetShown(hasTarget)
	detail.vendor:SetShown(hasTarget)
	detail.refresh:SetShown(hasTarget)
	detail.summary:SetShown(hasTarget)
	detail.list:SetShown(hasTarget)
	for _, head in ipairs(detail.heads) do head:SetShown(hasTarget) end
	detail.hint:SetShown(not hasTarget)

	if Auctions.message then
		local color = Auctions.messageIsError and "|cffff5050" or "|cff33ff33"
		detail.message:SetText(color .. Auctions.message .. "|r")
	else
		detail.message:SetText("")
	end

	if not hasTarget then
		detail.list:SetDataProvider(CreateDataProvider({}))
		detail.bar:Hide()
		UpdateSelections()
		return
	end

	detail.icon:SetTexture(target.icon or 134400)
	detail.name:SetText(QualityName(target.name, target.quality, target.itemID))
	detail.vendor:SetText(L["Vendor: %s"]:format(Money(target.sellPrice)))

	if target.state == "ready" then
		local count = target.isCommodity and target.qty or #target.auctions
		local format = target.isCommodity and L["%d units below vendor price, cost %s, profit %s"]
			or L["%d auctions below vendor price, cost %s, profit %s"]
		detail.summary:SetText(format:format(count, Money(target.cost), "|cff33ff33" .. Money(target.profit) .. "|r"))
	else
		local textFunc = TARGET_TEXTS[target.state]
		detail.summary:SetText(textFunc and textFunc() or "")
	end

	local elements = {}
	if target.isCommodity then
		for _, tier in ipairs(target.tiers) do
			table.insert(elements, { tier = tier })
		end
	else
		for _, auction in ipairs(target.auctions) do
			table.insert(elements, { auction = auction })
		end
	end
	detail.list:SetDataProvider(CreateDataProvider(elements), ScrollBoxConstants.RetainScrollPosition)
	-- Kaufknöpfe auch ohne neue Daten frei-/sperren (Drosselung, offener Kauf, Geld)
	detail.list:ForEachFrame(function(button)
		if button.isSetUp then UpdateBuyButton(button) end
	end)
	self:UpdateCommodityBar()
	UpdateSelections()
end

function Panel:RefreshFooter()
	if not self:IsShown() then return end
	local session = Auctions.session
	if session.purchases == 0 then
		frame.footer:SetText(L["Session: no purchases yet."])
	else
		frame.footer:SetText(L["Session: %d purchases, paid %s, vendor value %s, profit %s"]:format(
			session.purchases, Money(session.spent), Money(session.value),
			"|cff33ff33" .. Money(session.value - session.spent) .. "|r"))
	end
end

function Panel:RefreshAll()
	self:RefreshStatus()
	self:RefreshList()
	self:RefreshDetail()
	self:RefreshFooter()
end

function Panel:OnChanged(what)
	if what == "settings" and Auctions.ahOpen and AuctionHouseFrame and AuctionHouseFrame:IsShown()
		and Auctions.db.profile.autoShow and not self:IsShown() then
		self:Show()
	end
	if not self:IsShown() then return end
	if what == "scan" then
		self:RefreshStatus()
	elseif what == "rows" then
		self:RefreshStatus()
		self:RefreshList()
	elseif what == "target" then
		self:RefreshDetail()
	elseif what == "session" then
		self:RefreshFooter()
	else
		self:RefreshAll()
	end
end
