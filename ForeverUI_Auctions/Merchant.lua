local _, ns = ...
local FUI = _G.ForeverUI
local L = FUI.L
local Auctions = ns.Auctions

--[[
	Verkaufshilfe beim Händler (Teil des Moduls "Auctions", abschaltbar).

	Merkt sich je Charakter, welche Gegenstände über das Panel gekauft wurden
	(db.char.bought[itemID] = Menge). Bei offenem Händler erscheint neben dessen Fenster ein Knopf,
	der genau diese Mengen mit einem Klick verkauft: C_Container.UseContainerItem verkauft bei
	offenem Händler und ist laut API-Doku nicht eingeschränkt (kein Hardware-Ereignis nötig, wie bei
	den üblichen Schrott-Verkäufern). Verkauft wird Platz für Platz mit kurzer Pause, nur ganze
	Stapel, die nicht größer sind als die gekaufte Restmenge, und nur solange der Händler offen ist.
	Der Knopf wird nur an das Händlerfenster angeheftet; MerchantFrame selbst bleibt unverändert.
]]

local Merchant = {}
ns.Merchant = Merchant

local SELL_INTERVAL = 0.2

local button
local merchantOpen = false
local selling = false

local function LastBag()
	return NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
end

-- Plätze mit gekauften Gegenständen: { bag, slot, itemID, count }
local function CollectSlots()
	local bought = Auctions.db.char.bought
	local remaining = {}
	for itemID, count in pairs(bought) do
		if count > 0 then
			remaining[itemID] = math.min(count, (C_Item.GetItemCount or GetItemCount)(itemID))
		end
	end
	local slots, skipped = {}, 0
	for bag = 0, LastBag() do
		for slot = 1, C_Container.GetContainerNumSlots(bag) do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			local left = info and remaining[info.itemID]
			if left and left > 0 and not info.hasNoValue and not info.isLocked then
				if info.stackCount <= left then
					table.insert(slots, { bag = bag, slot = slot, itemID = info.itemID, count = info.stackCount })
					remaining[info.itemID] = left - info.stackCount
				else
					skipped = skipped + 1
				end
			end
		end
	end
	return slots, skipped
end

local function SellValue(slots)
	local value = 0
	for _, entry in ipairs(slots) do
		local sellPrice = select(11, C_Item.GetItemInfo(entry.itemID)) or 0
		value = value + sellPrice * entry.count
	end
	return value
end

local function Forget(itemID, count)
	local bought = Auctions.db.char.bought
	local left = (bought[itemID] or 0) - count
	bought[itemID] = left > 0 and left or nil
end

function Merchant:SellAll()
	if selling or not merchantOpen then return end
	local slots = CollectSlots()
	if #slots == 0 then return end
	selling = true
	button:Disable()
	local index, sold, value = 0, 0, 0
	local function Step()
		if not selling or not merchantOpen then
			selling = false
			Merchant:Update()
			return
		end
		index = index + 1
		local entry = slots[index]
		if not entry then
			selling = false
			FUI:Print(L["Sold %d items for %s."]:format(sold, Auctions.FormatMoneyExact(value)))
			Merchant:Update()
			return
		end
		-- Platz noch wie erfasst? Sonst überspringen (Taschen haben sich geändert)
		local info = C_Container.GetContainerItemInfo(entry.bag, entry.slot)
		if info and info.itemID == entry.itemID and info.stackCount == entry.count and not info.isLocked then
			C_Container.UseContainerItem(entry.bag, entry.slot)
			Forget(entry.itemID, entry.count)
			sold = sold + entry.count
			value = value + (select(11, C_Item.GetItemInfo(entry.itemID)) or 0) * entry.count
		end
		C_Timer.After(SELL_INTERVAL, Step)
	end
	Step()
end

local function ShowTooltip(self)
	local slots, skipped = CollectSlots()
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:SetText(L["Sell AH purchases"], 1, 0.82, 0)
	GameTooltip:AddLine(L["Sells the items you bought with the auction panel, as far as they are still in your bags."], 1, 1, 1, true)
	local counts = {}
	for _, entry in ipairs(slots) do
		counts[entry.itemID] = (counts[entry.itemID] or 0) + entry.count
	end
	for itemID, count in pairs(counts) do
		local name, _, quality = C_Item.GetItemInfo(itemID)
		local color = ITEM_QUALITY_COLORS and quality and ITEM_QUALITY_COLORS[quality]
		GameTooltip:AddDoubleLine((color and color.hex or "") .. (name or ("item:" .. itemID)) .. "|r", "x" .. count,
			1, 1, 1, 1, 1, 1)
	end
	GameTooltip:AddDoubleLine(L["Vendor pays"], Auctions.FormatMoneyExact(SellValue(slots)), 1, 0.82, 0, 1, 1, 1)
	if skipped > 0 then
		GameTooltip:AddLine(L["%d stacks are larger than the bought amount and stay in your bags."]:format(skipped),
			1, 0.5, 0.25, true)
	end
	GameTooltip:Show()
end

local function CreateButton()
	local b = CreateFrame("Button", "ForeverUIAuctionsSellButton", UIParent, "UIPanelButtonTemplate")
	b:SetText(L["Sell AH purchases"])
	b:SetSize(math.max(140, b:GetFontString():GetStringWidth() + 30), 24)
	b:Hide()
	b:SetScript("OnClick", function() Merchant:SellAll() end)
	b:SetScript("OnEnter", ShowTooltip)
	b:SetScript("OnLeave", GameTooltip_Hide)
	return b
end

function Merchant:Update()
	local show = merchantOpen and Auctions:IsEnabled() and Auctions.db.profile.sellHelper and MerchantFrame ~= nil
	if show and not selling then
		show = #CollectSlots() > 0
	end
	if not show then
		if button then button:Hide() end
		return
	end
	button = button or CreateButton()
	button:ClearAllPoints()
	button:SetPoint("TOPLEFT", MerchantFrame, "TOPRIGHT", 4, -28)
	button:SetFrameStrata(MerchantFrame:GetFrameStrata())
	button:SetEnabled(not selling)
	button:Show()
end

-- Ereignisse laufen über das Modul (AceEvent)
function Auctions:MERCHANT_SHOW()
	merchantOpen = true
	Merchant:Update()
end

function Auctions:MERCHANT_CLOSED()
	merchantOpen = false
	selling = false
	Merchant:Update()
end

function Auctions:BAG_UPDATE_DELAYED()
	if merchantOpen then Merchant:Update() end
end

-- register = Anmeldung mit pcall (unbekannte Ereignisse anderer Client-Stände)
function Merchant:Enable(register)
	register(Auctions, "MERCHANT_SHOW")
	register(Auctions, "MERCHANT_CLOSED")
	register(Auctions, "BAG_UPDATE_DELAYED")
	merchantOpen = MerchantFrame ~= nil and MerchantFrame:IsShown()
	self:Update()
end

function Merchant:Disable()
	merchantOpen = false
	selling = false
	if button then button:Hide() end
end
