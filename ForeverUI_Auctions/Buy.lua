local _, ns = ...
local FUI = _G.ForeverUI
local L = FUI.L
local Auctions = ns.Auctions

--[[
	Kaufen (Teil des Moduls "Auctions").

	Der Vollscan liefert keine Auktions-IDs. Für einen gewählten Gegenstand sucht das Modul daher
	gezielt (höchstens 100 Suchen je Minute erlaubt):
	- Massenware (Commodity): SendSearchQuery(itemKey) -> COMMODITY_SEARCH_RESULTS_UPDATED,
	  Preisstufen über GetCommoditySearchResultInfo (nach Stückpreis aufsteigend).
	- Einzelauktionen: SendSellSearchQuery(itemKey ohne Stufe/Suffix), wie Blizzards Verkaufsseite
	  für Ausrüstung; liefert alle Auktionen der itemID -> ITEM_SEARCH_RESULTS_UPDATED,
	  GetItemSearchResultInfo mit auctionID und buyoutAmount. Bleibt das leer, einmal
	  SendSearchQuery(itemKey) versuchen.
	Ob ein Gegenstand Massenware ist, sagt GetItemKeyInfo (ggf. erst nach
	ITEM_KEY_ITEM_INFO_RECEIVED); beide Ergebnis-Ereignisse werden ohnehin ausgewertet.

	Jeder Kauf geht von einem echten Klick aus (PlaceBid und StartCommoditiesPurchase sind laut
	API-Doku eingeschränkt, brauchen also ein Hardware-Ereignis):
	- Einzelauktion: Klick auf "Kaufen" -> PlaceBid(auctionID, buyout) -> AUCTION_HOUSE_PURCHASE_COMPLETED.
	- Massenware: Klick auf "Kaufen" -> StartCommoditiesPurchase -> COMMODITY_PRICE_UPDATED mit dem
	  verbindlichen Gesamtpreis. Liegt der nicht mehr unter dem Händlerwert, bricht das Modul ab
	  (CancelCommoditiesPurchase). Sonst zweiter Klick "Jetzt kaufen" -> ConfirmCommoditiesPurchase
	  -> COMMODITY_PURCHASE_SUCCEEDED/FAILED. Das Angebot verfällt nach GetQuoteDurationRemaining().
	Ereignisse, die Blizzards Oberfläche oder andere Addons auslösen, werden nur beachtet, wenn sie
	zum eigenen Ziel bzw. eigenen offenen Kauf passen.
]]

local SEARCH_TIMEOUT = 10  -- Sekunden ohne Suchergebnis
local KEYINFO_WAIT = 3     -- Sekunden Warten auf GetItemKeyInfo
local PURCHASE_TIMEOUT = 15
local MAX_MORE_REQUESTS = 5

local function Sorts(order)
	return { { sortOrder = order, reverseSort = false } }
end

local function IsReady()
	return not C_AuctionHouse.IsThrottledMessageSystemReady or C_AuctionHouse.IsThrottledMessageSystemReady()
end

local function CancelTimer(owner, key)
	if owner[key] then
		owner[key]:Cancel()
		owner[key] = nil
	end
end

-- --- Ziel (gewählter Gegenstand) -----------------------------------------------------

function Auctions:ClearTarget()
	local target = self.target
	if target then
		CancelTimer(target, "searchTimer")
		CancelTimer(target, "keyTimer")
	end
	self.target = nil
	self.message = nil
	self:Changed("target")
end

function Auctions:SelectRow(row)
	if self.pending then
		self:SetMessage(L["Finish or cancel the current purchase first."], true)
		return
	end
	self:ClearTarget()
	self.target = {
		itemID = row.itemID,
		row = row,
		sellPrice = row.sellPrice,
		name = row.name,
		quality = row.quality,
		icon = row.icon,
		state = "searching",
		auctions = {},
		tiers = {},
		qty = 0,
		cost = 0,
		profit = 0,
	}
	self:SearchTarget()
end

function Auctions:SearchTarget()
	local target = self.target
	if not target then return end
	self.message = nil
	if not self.ahOpen then
		target.state = "closed"
		self:Changed("target")
		return
	end
	CancelTimer(target, "searchTimer")
	CancelTimer(target, "keyTimer")
	target.querySent = false
	target.moreRequests = 0

	if not IsReady() then
		-- Weiter bei AUCTION_HOUSE_THROTTLED_SYSTEM_READY
		target.state = "throttled"
		target.waitingForThrottle = true
		self:Changed("target")
		return
	end

	target.state = "searching"
	if target.isCommodity == nil then
		local info = C_AuctionHouse.GetItemKeyInfo(C_AuctionHouse.MakeItemKey(target.itemID))
		if info then
			target.isCommodity = info.isCommodity and true or false
		else
			-- Weiter bei ITEM_KEY_ITEM_INFO_RECEIVED, sonst nach kurzer Zeit als Einzelauktion
			target.keyTimer = C_Timer.NewTimer(KEYINFO_WAIT, function()
				target.keyTimer = nil
				if self.target == target and not target.querySent then
					self:SendTargetQuery(target)
				end
			end)
			self:Changed("target")
			return
		end
	end
	self:SendTargetQuery(target)
end

function Auctions:SendTargetQuery(target)
	if target.querySent or self.target ~= target then return end
	if not IsReady() then
		target.state = "throttled"
		target.waitingForThrottle = true
		self:Changed("target")
		return
	end
	target.querySent = true
	target.state = "searching"
	local itemKey = C_AuctionHouse.MakeItemKey(target.itemID)
	target.itemKey = itemKey
	if target.isCommodity then
		C_AuctionHouse.SendSearchQuery(itemKey, Sorts(Enum.AuctionHouseSortOrder.Price), false)
	elseif C_AuctionHouse.SendSellSearchQuery and not target.plainSearch then
		target.usedSellSearch = true
		C_AuctionHouse.SendSellSearchQuery(itemKey, Sorts(Enum.AuctionHouseSortOrder.Buyout), false)
	else
		target.usedSellSearch = false
		C_AuctionHouse.SendSearchQuery(itemKey, Sorts(Enum.AuctionHouseSortOrder.Buyout), false)
	end
	target.searchTimer = C_Timer.NewTimer(SEARCH_TIMEOUT, function()
		target.searchTimer = nil
		if self.target == target and target.state == "searching" then
			target.state = "noanswer"
			self:Changed("target")
		end
	end)
	self:Changed("target")
end

-- Zeile des Scans an die frischen Suchergebnisse anpassen
local function SyncRow(target)
	local row = target.row
	if not row then return end
	row.qty = target.qty
	row.cost = target.cost
	row.value = target.sellPrice * target.qty
	row.profit = row.value - target.cost
	row.minUnit = target.minUnit or row.minUnit
end

local function Summarize(target, list, kind)
	local qty, cost, minUnit = 0, 0, nil
	for _, entry in ipairs(list) do
		qty = qty + entry.quantity
		cost = cost + entry.cost
		local unit = entry.cost / entry.quantity
		if not minUnit or unit < minUnit then minUnit = unit end
	end
	target.qty, target.cost, target.minUnit = qty, cost, minUnit
	target.profit = target.sellPrice * qty - cost
	target.isCommodity = kind == "commodity"
	target.state = qty > 0 and "ready" or "empty"
	CancelTimer(target, "searchTimer")
	SyncRow(target)
end

function Auctions:ReadCommodityResults(itemID)
	local target = self.target
	if not target or target.itemID ~= itemID then return end
	local sellPrice = target.sellPrice
	local tiers = {}
	local count = C_AuctionHouse.GetNumCommoditySearchResults(itemID) or 0
	local lastProfitable = false
	for index = 1, count do
		local result = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, index)
		if result then
			if result.unitPrice >= sellPrice then
				lastProfitable = false
				break
			end
			-- Eigene Auktionen kann man nicht kaufen
			local quantity = result.quantity - (result.numOwnerItems or 0)
			if quantity > 0 then
				table.insert(tiers, {
					quantity = quantity,
					unitPrice = result.unitPrice,
					cost = quantity * result.unitPrice,
				})
			end
			lastProfitable = true
		end
	end
	-- Weitere Stufen nachladen, solange auch die letzte noch Gewinn bringt
	if lastProfitable and count > 0 and target.moreRequests < MAX_MORE_REQUESTS
		and not C_AuctionHouse.HasFullCommoditySearchResults(itemID) then
		target.moreRequests = target.moreRequests + 1
		C_AuctionHouse.RequestMoreCommoditySearchResults(itemID)
	end
	target.tiers = tiers
	target.auctions = {}
	Summarize(target, tiers, "commodity")
	target.quantityDirty = true
	self:Changed("target")
	self:Changed("rows")
end

function Auctions:ReadItemResults(itemKey)
	local target = self.target
	if not target or not itemKey or itemKey.itemID ~= target.itemID then return end
	local sellPrice = target.sellPrice
	local list = {}
	local count = C_AuctionHouse.GetNumItemSearchResults(itemKey) or 0
	for index = 1, count do
		local result = C_AuctionHouse.GetItemSearchResultInfo(itemKey, index)
		local buyout = result and result.buyoutAmount
		if buyout and buyout > 0 and result.quantity > 0 and not result.containsOwnerItem
			and buyout < sellPrice * result.quantity then
			table.insert(list, {
				auctionID = result.auctionID,
				quantity = result.quantity,
				buyout = buyout,
				cost = buyout,
				link = result.itemLink,
			})
		end
	end
	table.sort(list, function(a, b)
		local ua, ub = a.buyout / a.quantity, b.buyout / b.quantity
		if ua ~= ub then return ua < ub end
		return a.auctionID < b.auctionID
	end)

	if count == 0 and target.usedSellSearch and not target.plainSearch then
		-- Verkaufssuche ergab nichts: einmal die normale Suche versuchen
		target.plainSearch = true
		target.querySent = false
		self:SendTargetQuery(target)
		return
	end
	if count > 0 and target.moreRequests < MAX_MORE_REQUESTS
		and not C_AuctionHouse.HasFullItemSearchResults(itemKey) then
		target.moreRequests = target.moreRequests + 1
		C_AuctionHouse.RequestMoreItemSearchResults(itemKey)
	end
	target.resultKey = itemKey
	target.auctions = list
	target.tiers = {}
	Summarize(target, list, "item")
	self:Changed("target")
	self:Changed("rows")
end

-- --- Einzelauktion kaufen ---------------------------------------------------------------

function Auctions:CanBuy()
	return self.ahOpen and not self.pending and IsReady()
end

-- Nur aus dem OnClick eines Knopfs aufrufen (Hardware-Ereignis)
function Auctions:BuyAuction(auction)
	local target = self.target
	if not target or not auction or self.pending or not self.ahOpen then return end
	if not IsReady() then
		self:SetMessage(L["The auction house is busy. Try again in a moment."], true)
		return
	end
	if GetMoney() < auction.buyout then
		self:SetMessage(ERR_NOT_ENOUGH_MONEY or L["Not enough money."], true)
		return
	end
	local pending = {
		kind = "item",
		auctionID = auction.auctionID,
		itemID = target.itemID,
		quantity = auction.quantity,
		cost = auction.buyout,
		value = target.sellPrice * auction.quantity,
	}
	pending.timer = C_Timer.NewTimer(PURCHASE_TIMEOUT, function()
		if self.pending == pending then
			self.pending = nil
			self:SetMessage(L["No confirmation from the server. Refresh the list to check the purchase."], true)
		end
	end)
	self.pending = pending
	self.message = nil
	C_AuctionHouse.PlaceBid(auction.auctionID, auction.buyout)
	self:Changed("target")
end

function Auctions:AUCTION_HOUSE_PURCHASE_COMPLETED(_, auctionID)
	local pending = self.pending
	if not pending or pending.kind ~= "item" or pending.auctionID ~= auctionID then return end
	CancelTimer(pending, "timer")
	self.pending = nil
	self:RecordPurchase(pending.itemID, pending.quantity, pending.cost, pending.value)
	local target = self.target
	if target and target.itemID == pending.itemID then
		for index, auction in ipairs(target.auctions) do
			if auction.auctionID == auctionID then
				table.remove(target.auctions, index)
				break
			end
		end
		Summarize(target, target.auctions, "item")
	end
	self:SetMessage(L["Bought %d for %s (vendor value %s)."]:format(pending.quantity,
		Auctions.FormatMoney(pending.cost), Auctions.FormatMoney(pending.value)))
	self:Changed("rows")
end

function Auctions:AUCTION_HOUSE_SHOW_ERROR()
	local pending = self.pending
	if not pending then return end
	if pending.kind == "item" then
		CancelTimer(pending, "timer")
		self.pending = nil
		-- Blizzard zeigt den Grund schon oben im Bild; die Auktion ist vermutlich weg
		self:SetMessage(L["Purchase failed. The auction may be gone; the list is being refreshed."], true)
		self:SearchTarget()
	elseif pending.kind == "commodity" and pending.state == "quote" then
		self:CancelCommodity(L["Purchase failed. The list is being refreshed."])
		self:SearchTarget()
	end
end

-- --- Massenware kaufen --------------------------------------------------------------------

-- Erwarteter Preis der billigsten quantity Stück laut Suchergebnis
local function ExpectedCost(target, quantity)
	local left, cost = quantity, 0
	for _, tier in ipairs(target.tiers) do
		local take = math.min(left, tier.quantity)
		cost = cost + take * tier.unitPrice
		left = left - take
		if left <= 0 then break end
	end
	return cost, quantity - math.max(0, left)
end
Auctions.ExpectedCost = ExpectedCost

-- Nur aus dem OnClick eines Knopfs aufrufen (Hardware-Ereignis)
function Auctions:StartCommodityPurchase(quantity)
	local target = self.target
	if not target or not target.isCommodity or self.pending or not self.ahOpen then return end
	quantity = math.floor(tonumber(quantity) or 0)
	quantity = math.min(quantity, target.qty)
	if quantity < 1 then
		self:SetMessage(L["Enter a quantity."], true)
		return
	end
	if not IsReady() then
		self:SetMessage(L["The auction house is busy. Try again in a moment."], true)
		return
	end
	local expected = ExpectedCost(target, quantity)
	if GetMoney() < expected then
		self:SetMessage(ERR_NOT_ENOUGH_MONEY or L["Not enough money."], true)
		return
	end
	local pending = {
		kind = "commodity",
		state = "quote",
		itemID = target.itemID,
		quantity = quantity,
		expected = expected,
		value = target.sellPrice * quantity,
	}
	pending.timer = C_Timer.NewTimer(PURCHASE_TIMEOUT, function()
		if self.pending == pending and pending.state == "quote" then
			self:CancelCommodity(L["The server could not quote a price. The offers may be gone."])
		end
	end)
	self.pending = pending
	self.message = nil
	-- Dritter Wert wie bei Blizzards Kauffenster: erwarteter Stückpreis (auf Kupfer aufgerundet)
	C_AuctionHouse.StartCommoditiesPurchase(target.itemID, quantity, math.ceil(expected / quantity))
	self:Changed("target")
end

-- Zweiter Klick: verbindlichen Preis annehmen
function Auctions:ConfirmCommodityPurchase()
	local pending = self.pending
	if not pending or pending.kind ~= "commodity" or pending.state ~= "confirm" then return end
	if C_AuctionHouse.GetQuoteDurationRemaining() <= 0 then
		self:CancelCommodity(L["The price quote expired. Click Buy again."])
		return
	end
	if pending.total >= pending.value then
		self:CancelCommodity(L["The price is no longer below the vendor price. Purchase cancelled."])
		return
	end
	if GetMoney() < pending.total then
		self:CancelCommodity(ERR_NOT_ENOUGH_MONEY or L["Not enough money."])
		return
	end
	pending.state = "buying"
	CancelTimer(pending, "timer")
	pending.timer = C_Timer.NewTimer(PURCHASE_TIMEOUT, function()
		if self.pending == pending then
			self.pending = nil
			self:SetMessage(L["No confirmation from the server. Refresh the list to check the purchase."], true)
			self:SearchTarget()
		end
	end)
	C_AuctionHouse.ConfirmCommoditiesPurchase(pending.itemID, pending.quantity)
	self:Changed("target")
end

-- Laufenden Massenware-Kauf abbrechen; text = Hinweis (rot)
function Auctions:CancelCommodity(text)
	local pending = self.pending
	if not pending or pending.kind ~= "commodity" then return end
	CancelTimer(pending, "timer")
	self.pending = nil
	if pending.state ~= "buying" then
		C_AuctionHouse.CancelCommoditiesPurchase()
	end
	if text then
		self:SetMessage(text, true)
	else
		self:Changed("target")
	end
end

function Auctions:COMMODITY_PRICE_UPDATED(_, unitPrice, totalPrice)
	local pending = self.pending
	if not pending or pending.kind ~= "commodity" or pending.state ~= "quote" then return end
	if totalPrice >= pending.value then
		self:CancelCommodity(L["The price is no longer below the vendor price. Purchase cancelled."])
		self:SearchTarget()
		return
	end
	pending.state = "confirm"
	pending.unit = unitPrice
	pending.total = totalPrice
	self:Changed("target")
end

function Auctions:COMMODITY_PRICE_UNAVAILABLE()
	local pending = self.pending
	if not pending or pending.kind ~= "commodity" or pending.state ~= "quote" then return end
	self:CancelCommodity(L["The server could not quote a price. The offers may be gone."])
	self:SearchTarget()
end

function Auctions:COMMODITY_PURCHASE_SUCCEEDED()
	local pending = self.pending
	if not pending or pending.kind ~= "commodity" or pending.state ~= "buying" then return end
	CancelTimer(pending, "timer")
	self.pending = nil
	self:RecordPurchase(pending.itemID, pending.quantity, pending.total, pending.value)
	self:SetMessage(L["Bought %d for %s (vendor value %s)."]:format(pending.quantity,
		Auctions.FormatMoney(pending.total), Auctions.FormatMoney(pending.value)))
	self:SearchTarget()
end

function Auctions:COMMODITY_PURCHASE_FAILED()
	local pending = self.pending
	if not pending or pending.kind ~= "commodity" then return end
	CancelTimer(pending, "timer")
	self.pending = nil
	self:SetMessage(L["Purchase failed. The list is being refreshed."], true)
	self:SearchTarget()
end

-- --- Suchergebnisse und Drosselung --------------------------------------------------------

function Auctions:COMMODITY_SEARCH_RESULTS_UPDATED(_, itemID)
	self:ReadCommodityResults(itemID)
end
Auctions.COMMODITY_SEARCH_RESULTS_ADDED = Auctions.COMMODITY_SEARCH_RESULTS_UPDATED

function Auctions:ITEM_SEARCH_RESULTS_UPDATED(_, itemKey)
	self:ReadItemResults(itemKey)
end
Auctions.ITEM_SEARCH_RESULTS_ADDED = Auctions.ITEM_SEARCH_RESULTS_UPDATED

function Auctions:ITEM_KEY_ITEM_INFO_RECEIVED(_, itemID)
	local target = self.target
	if not target or target.itemID ~= itemID or target.querySent or target.isCommodity ~= nil then return end
	local info = C_AuctionHouse.GetItemKeyInfo(C_AuctionHouse.MakeItemKey(itemID))
	if not info then return end
	CancelTimer(target, "keyTimer")
	target.isCommodity = info.isCommodity and true or false
	self:SendTargetQuery(target)
end

function Auctions:AUCTION_HOUSE_THROTTLED_SYSTEM_READY()
	local target = self.target
	if target and target.waitingForThrottle then
		target.waitingForThrottle = false
		self:SearchTarget()
	else
		self:Changed("target") -- Kaufknöpfe wieder freigeben
	end
end

function Auctions:AUCTION_HOUSE_THROTTLED_MESSAGE_SENT()
	self:Changed("target")
end

function Auctions:AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED()
	local target = self.target
	if target and target.state == "searching" then
		target.state = "dropped"
		CancelTimer(target, "searchTimer")
		self:Changed("target")
	end
end

-- Offene Käufe beim Schließen des Auktionshauses verwerfen
function Auctions:ResetBuyState()
	local pending = self.pending
	if not pending then return end
	CancelTimer(pending, "timer")
	self.pending = nil
	if pending.kind == "commodity" and pending.state ~= "buying" then
		C_AuctionHouse.CancelCommoditiesPurchase()
	end
end

function Auctions:RegisterBuyEvents(register)
	for _, event in ipairs({
		"AUCTION_HOUSE_PURCHASE_COMPLETED", "AUCTION_HOUSE_SHOW_ERROR",
		"COMMODITY_PRICE_UPDATED", "COMMODITY_PRICE_UNAVAILABLE",
		"COMMODITY_PURCHASE_SUCCEEDED", "COMMODITY_PURCHASE_FAILED",
		"COMMODITY_SEARCH_RESULTS_UPDATED", "COMMODITY_SEARCH_RESULTS_ADDED",
		"ITEM_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_ADDED",
		"ITEM_KEY_ITEM_INFO_RECEIVED",
		"AUCTION_HOUSE_THROTTLED_SYSTEM_READY", "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT",
		"AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED",
	}) do
		register(self, event)
	end
end
