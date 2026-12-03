local _, ns = ...
local FUI = _G.ForeverUI
local L = FUI.L

--[[
	Modul "Auctions" (in den Optionen "Auktionshaus"): findet Auktionen, die billiger sind als
	der Preis, den ein Händler für den Gegenstand zahlt, und kauft sie auf Klick.

	Ablauf:
	1. Vollscan (dieser Datei): C_AuctionHouse.ReplicateItems() liefert das ganze Auktionshaus
	   auf einmal (REPLICATE_ITEM_LIST_UPDATE, danach GetNumReplicateItems/GetReplicateItemInfo,
	   Index ab 0). Der Server erlaubt das nur selten (bei Blizzard alle 15 Minuten); verweigert
	   er, kommt einfach kein Ereignis. Die Ergebnisse werden in Zeitscheiben gelesen (höchstens
	   BUDGET_MS je Bild), fehlende Gegenstandsdaten asynchron geladen (Item:ContinueOnItemLoad).
	2. Filter: Eine Auktion zählt, wenn buyout < sellPrice * count (Stückpreis unter dem
	   Händlerpreis). Je Gegenstand eine Zeile (Menge, billigster Stückpreis, Händlerpreis,
	   Gewinn = sellPrice * Menge - Kaufpreis). Mindestgewinn und Mindestprozent wirken erst beim
	   Anzeigen, damit Änderungen in den Optionen ohne neuen Scan greifen.
	3. Kaufen (Buy.lua): gezielte Suche nach dem gewählten Gegenstand, jeder Kauf ein Klick.
	4. Händler (Merchant.lua): optional ein Knopf, der die hier gekauften Gegenstände verkauft.

	Der Vollscan überschreibt keine Blizzard-Frames; das Panel ist ein eigenes Fenster neben dem
	Auktionshaus (Panel.lua). Startet ein anderes Addon (z. B. Auctionator) einen Vollscan, liest
	das Modul dessen Ergebnis mit.
]]

local Auctions = FUI:NewSuiteModule("Auctions", "AceEvent-3.0")
Auctions.title = L["Auction house"]
Auctions.description = L["Finds auctions below the vendor sell price. Every purchase is a click of your own."]
ns.Auctions = Auctions

-- Abstand zwischen zwei Vollscans, den der Server erzwingt (bei Blizzard 15 Minuten). Der
-- Client meldet ihn nicht, daher merkt sich das Modul die Zeit des letzten Scans selbst.
Auctions.SCAN_COOLDOWN = 15 * 60
local SCAN_TIMEOUT = 60       -- Sekunden ohne Antwort, bis der Scan als abgelehnt gilt
local BUDGET_MS = 8           -- Rechenzeit je Bild beim Auswerten
local MAX_PENDING_LOADS = 60  -- gleichzeitig angeforderte Gegenstandsdaten
local LOAD_TIMEOUT = 20       -- Sekunden, die auf fehlende Gegenstandsdaten gewartet wird

local defaults = {
	profile = {
		minProfit = 100,  -- Kupfer je Zeile (1 Silber)
		minPercent = 0,   -- Gewinn im Verhältnis zum Kaufpreis (0.1 = 10 %)
		autoShow = true,  -- Panel beim Öffnen des Auktionshauses zeigen
		sellHelper = true, -- Verkaufsknopf beim Händler
	},
	global = {
		ignored = {},  -- [itemID] = true
		lastScan = {}, -- [Realm-Fraktion] = time() des letzten Vollscans
	},
	char = {
		bought = {},   -- [itemID] = gekaufte, noch nicht verkaufte Menge
	},
}

-- Zustand
Auctions.ahOpen = false
Auctions.scan = { state = "idle" } -- idle, waiting, reading, pricing, done, failed
Auctions.rows = nil                -- Ergebnis des letzten Scans (unabhängig von den Filtern)
Auctions.session = { spent = 0, value = 0, purchases = 0 }

-- --- Benachrichtigung der Oberfläche -------------------------------------------------

-- what: "scan", "rows", "target", "session", "settings"
function Auctions:Changed(what)
	if ns.Panel then ns.Panel:OnChanged(what) end
	if ns.Merchant and (what == "session" or what == "settings") then ns.Merchant:Update() end
end

function Auctions:SetMessage(text, isError)
	self.message = text
	self.messageIsError = isError and true or false
	self:Changed("target")
end

-- --- Hilfen ------------------------------------------------------------------------

local function ScanKey()
	return (GetRealmName() or "?") .. "-" .. (UnitFactionGroup("player") or "?")
end

-- Sekunden bis zum nächsten erlaubten Vollscan (nach eigener Buchführung)
function Auctions:GetScanCooldown()
	local last = self.db.global.lastScan[ScanKey()]
	if not last then return 0 end
	return math.max(0, last + self.SCAN_COOLDOWN - time())
end

function Auctions:IsScanning()
	local state = self.scan.state
	return state == "waiting" or state == "reading" or state == "pricing"
end

function Auctions:IsIgnored(itemID)
	return self.db.global.ignored[itemID] and true or false
end

function Auctions:IgnoreItem(itemID)
	self.db.global.ignored[itemID] = true
	if self.target and self.target.itemID == itemID then
		self:ClearTarget()
	end
	self:Changed("rows")
end

function Auctions:ClearIgnored()
	wipe(self.db.global.ignored)
	self:Changed("rows")
end

function Auctions:CountIgnored()
	local count = 0
	for _ in pairs(self.db.global.ignored) do count = count + 1 end
	return count
end

-- Kompakte Geldanzeige für Listen ("12g 05s", "3s 20c", "45c")
local GOLD = "|cffffd700" .. (GOLD_AMOUNT_SYMBOL or "g") .. "|r"
local SILVER = "|cffc7c7cf" .. (SILVER_AMOUNT_SYMBOL or "s") .. "|r"
local COPPER = "|cffeda55f" .. (COPPER_AMOUNT_SYMBOL or "c") .. "|r"

function Auctions.FormatMoney(copper)
	copper = math.floor((copper or 0) + 0.5)
	local negative = copper < 0
	if negative then copper = -copper end
	local gold = math.floor(copper / 10000)
	local silver = math.floor(copper / 100) % 100
	local rest = copper % 100
	local text
	if gold > 0 then
		text = ("%d%s %02d%s"):format(gold, GOLD, silver, SILVER)
	elseif silver > 0 then
		text = ("%d%s %02d%s"):format(silver, SILVER, rest, COPPER)
	else
		text = ("%d%s"):format(rest, COPPER)
	end
	return negative and ("-" .. text) or text
end

-- Genaue Geldanzeige mit Münzsymbolen (Bestätigung, Tooltips)
function Auctions.FormatMoneyExact(copper)
	copper = math.max(0, math.floor((copper or 0) + 0.5))
	if GetMoneyString then return GetMoneyString(copper, true) end
	return Auctions.FormatMoney(copper)
end

-- --- Zeilen ------------------------------------------------------------------------

-- Zeilen nach den aktuellen Einstellungen, nach Gewinn absteigend
function Auctions:GetVisibleRows()
	local list = {}
	if not self.rows then return list end
	local profile = self.db.profile
	local minProfit = profile.minProfit or 0
	local minPercent = profile.minPercent or 0
	local ignored = self.db.global.ignored
	for _, row in ipairs(self.rows) do
		if row.qty > 0 and row.profit > 0 and not ignored[row.itemID]
			and row.profit >= minProfit
			and (minPercent <= 0 or row.profit >= row.cost * minPercent) then
			table.insert(list, row)
		end
	end
	table.sort(list, function(a, b)
		if a.profit ~= b.profit then return a.profit > b.profit end
		return a.itemID < b.itemID
	end)
	return list
end

function Auctions:FindRow(itemID)
	if not self.rows then return nil end
	for _, row in ipairs(self.rows) do
		if row.itemID == itemID then return row end
	end
end

-- --- Vollscan ------------------------------------------------------------------------
-- Ein Koroutinen-Auftrag, den ein OnUpdate-Frame Bild für Bild fortsetzt.

local driver = CreateFrame("Frame")
driver:Hide()
local job
local frameStart = 0

local function Yield()
	if debugprofilestop() - frameStart > BUDGET_MS then
		coroutine.yield()
	end
end

local function StopJob()
	job = nil
	driver:Hide()
end

local function Fail(scan, text)
	scan.state = "failed"
	scan.message = text
	Auctions:Changed("scan")
end

driver:SetScript("OnUpdate", function()
	if not job then
		driver:Hide()
		return
	end
	frameStart = debugprofilestop()
	local ok, err = coroutine.resume(job)
	if not ok then
		StopJob()
		Fail(Auctions.scan, L["The scan stopped with an error."])
		geterrorhandler()(err)
	elseif coroutine.status(job) == "dead" then
		StopJob()
	end
end)

-- Auktionen aus der Replikationsliste lesen: je Gegenstand Mengen und Kaufpreise
local function ReadReplicateOnce(scan)
	local total = C_AuctionHouse.GetNumReplicateItems() or 0
	scan.state = "reading"
	scan.done, scan.total = 0, total
	Auctions:Changed("scan")

	-- Index beginnt bei 0; falls ein Client doch ab 1 zählt, verschieben
	local first = 0
	if total > 0 and select(17, C_AuctionHouse.GetReplicateItemInfo(0)) == nil then
		first = 1
	end

	local me = UnitName("player")
	local items, order = {}, {}
	for index = first, first + total - 1 do
		if not Auctions.ahOpen then
			Fail(scan, L["The auction house was closed during the scan."])
			return nil
		end
		local _, _, count, _, _, _, _, _, _, buyout, _, _, _, owner, _, _, itemID =
			C_AuctionHouse.GetReplicateItemInfo(index)
		if itemID and count and count > 0 and buyout and buyout > 0 and owner ~= me then
			local entry = items[itemID]
			if not entry then
				entry = { counts = {}, buyouts = {} }
				items[itemID] = entry
				table.insert(order, itemID)
			end
			local n = #entry.counts + 1
			entry.counts[n] = count
			entry.buyouts[n] = buyout
		end
		scan.done = index - first + 1
		if scan.done % 500 == 0 then Auctions:Changed("scan") end
		Yield()
	end
	return items, order, total
end

-- Wächst die Liste während des Lesens noch (Daten kamen in mehreren Teilen), neu lesen
local function ReadReplicate(scan)
	local items, order, total
	for _ = 1, 3 do
		items, order, total = ReadReplicateOnce(scan)
		if not items or (C_AuctionHouse.GetNumReplicateItems() or 0) == total then break end
	end
	return items, order
end

-- Händlerpreise laden: fehlende Gegenstandsdaten asynchron, höchstens MAX_PENDING_LOADS zugleich
local function LoadItemData(scan, order)
	scan.state = "pricing"
	scan.done, scan.total = 0, #order
	scan.pending = 0
	Auctions:Changed("scan")

	local function WaitBelow(limit)
		local deadline = GetTime() + LOAD_TIMEOUT
		while scan.pending > limit and GetTime() < deadline do
			coroutine.yield()
		end
		-- Was dann noch fehlt, bleibt draußen (z. B. Gegenstände, die der Server nicht kennt)
		if scan.pending > limit then scan.pending = limit end
	end

	for index, itemID in ipairs(order) do
		if select(11, C_Item.GetItemInfo(itemID)) == nil
			and (not C_Item.DoesItemExistByID or C_Item.DoesItemExistByID(itemID)) then
			local item = Item:CreateFromItemID(itemID)
			if not item:IsItemEmpty() then
				scan.pending = scan.pending + 1
				item:ContinueOnItemLoad(function()
					scan.pending = math.max(0, scan.pending - 1)
				end)
			end
			if scan.pending >= MAX_PENDING_LOADS then
				WaitBelow(MAX_PENDING_LOADS - 1)
			end
		end
		scan.done = index
		if index % 100 == 0 then Auctions:Changed("scan") end
		Yield()
	end
	WaitBelow(0)
end

-- Zeilen bilden: nur Auktionen mit Stückpreis unter dem Händlerpreis
local function Evaluate(items, order)
	local rows = {}
	for _, itemID in ipairs(order) do
		local name, _, quality, _, _, _, _, _, _, icon, sellPrice = C_Item.GetItemInfo(itemID)
		if sellPrice and sellPrice > 0 then
			local entry = items[itemID]
			local qty, cost, auctions, minUnit = 0, 0, 0, nil
			for i = 1, #entry.counts do
				local count, buyout = entry.counts[i], entry.buyouts[i]
				if buyout < sellPrice * count then
					qty = qty + count
					cost = cost + buyout
					auctions = auctions + 1
					local unit = buyout / count
					if not minUnit or unit < minUnit then minUnit = unit end
				end
			end
			if qty > 0 then
				table.insert(rows, {
					itemID = itemID,
					name = name,
					quality = quality,
					icon = icon or (C_Item.GetItemIconByID and C_Item.GetItemIconByID(itemID)),
					sellPrice = sellPrice,
					qty = qty,
					cost = cost,
					value = sellPrice * qty,
					profit = sellPrice * qty - cost,
					minUnit = minUnit,
					auctions = auctions,
				})
			end
		end
		Yield()
	end
	return rows
end

local function RunScan(scan)
	local items, order = ReadReplicate(scan)
	if not items then return end
	LoadItemData(scan, order)
	local rows = Evaluate(items, order)
	Auctions.rows = rows
	Auctions.scanTime = time()
	Auctions.scanAuctions = scan.total
	scan.state = "done"
	scan.found = #rows
	Auctions:ClearTarget()
	Auctions:Changed("rows")
	Auctions:Changed("scan")
end

local function BeginReading(scan)
	if scan.timer then scan.timer:Cancel() end
	job = coroutine.create(function() RunScan(scan) end)
	driver:Show()
end

-- force: Vollscan auch innerhalb der eigenen Wartezeit versuchen (Umschalt-Klick)
function Auctions:StartScan(force)
	if not self.ahOpen then
		Fail(self.scan, L["Open the auction house first."])
		return
	end
	if self:IsScanning() then return end
	if not C_AuctionHouse.ReplicateItems then
		Fail(self.scan, L["This client does not offer a full scan (C_AuctionHouse.ReplicateItems is missing)."])
		return
	end
	local cooldown = self:GetScanCooldown()
	if cooldown > 0 and not force then
		Fail(self.scan, L["The server allows a full scan only every 15 minutes. Next scan in %s (shift-click: try anyway)."]
			:format(SecondsToClock and SecondsToClock(cooldown) or (cooldown .. " s")))
		return
	end

	local scan = { state = "waiting", own = true }
	self.scan = scan
	self.db.global.lastScan[ScanKey()] = time()
	scan.timer = C_Timer.NewTimer(SCAN_TIMEOUT, function()
		if self.scan == scan and scan.state == "waiting" then
			Fail(scan, L["No answer from the server. It probably refused the full scan (only every 15 minutes). Try again later."])
		end
	end)
	self:Changed("scan")
	C_AuctionHouse.ReplicateItems()
end

function Auctions:CancelScan()
	if self.scan.timer then self.scan.timer:Cancel() end
	if job then StopJob() end
	if self:IsScanning() then
		self.scan = { state = "idle" }
	end
end

function Auctions:REPLICATE_ITEM_LIST_UPDATE()
	if not self.ahOpen then return end
	local scan = self.scan
	if scan.state == "waiting" then
		BeginReading(scan)
	elseif not self:IsScanning() then
		-- Vollscan eines anderen Addons (z. B. Auctionator): Ergebnis mitlesen
		scan = { state = "waiting", own = false }
		self.scan = scan
		self.db.global.lastScan[ScanKey()] = time()
		BeginReading(scan)
	end
end

-- --- Sitzung und gekaufte Gegenstände --------------------------------------------------

function Auctions:RecordPurchase(itemID, quantity, cost, value)
	local session = self.session
	session.spent = session.spent + cost
	session.value = session.value + value
	session.purchases = session.purchases + 1
	local bought = self.db.char.bought
	bought[itemID] = (bought[itemID] or 0) + quantity
	self:Changed("session")
end

function Auctions:ResetSession()
	self.session = { spent = 0, value = 0, purchases = 0 }
	self:Changed("session")
end

-- --- Auktionshaus öffnen und schließen ---------------------------------------------------

function Auctions:AUCTION_HOUSE_SHOW()
	self.ahOpen = true
	self:Changed("scan")
	-- Falls das Einhängen beim Laden von Blizzards Auktionshaus zu spät kam: nachholen
	C_Timer.After(0, function()
		if not self.ahOpen or not AuctionHouseFrame then return end
		ns.Panel:HookAuctionHouse()
		if AuctionHouseFrame:IsShown() and not ns.Panel:IsActive() then
			ns.Panel:OnAuctionHouseShow()
		end
	end)
end

function Auctions:AUCTION_HOUSE_CLOSED()
	self.ahOpen = false
	if self.scan.state == "waiting" or self.scan.state == "reading" then
		self:CancelScan()
	end
	self:ResetBuyState()
	self:ClearTarget()
	self:Changed("scan")
end

-- Blizzards Auktionshaus lädt erst bei Bedarf; dann das Panel einhängen
function Auctions:ADDON_LOADED(_, name)
	if name == "Blizzard_AuctionHouseUI" then
		ns.Panel:HookAuctionHouse()
	end
end

function Auctions:SettingsChanged()
	self:Changed("settings")
	self:Changed("rows")
end

-- --- Lebenszyklus ------------------------------------------------------------------

function Auctions:OnInitialize()
	self.db = FUI.db:RegisterNamespace("Auctions", defaults)
	FUI.db.RegisterCallback(self, "OnProfileChanged", "SettingsChanged")
	FUI.db.RegisterCallback(self, "OnProfileCopied", "SettingsChanged")
	FUI.db.RegisterCallback(self, "OnProfileReset", "SettingsChanged")
end

-- Ereignisse, die ein anderer Client-Stand vielleicht nicht kennt, werfen sonst einen Fehler
local function SafeRegister(self, event, method)
	pcall(self.RegisterEvent, self, event, method)
end

function Auctions:OnEnable()
	SafeRegister(self, "AUCTION_HOUSE_SHOW")
	SafeRegister(self, "AUCTION_HOUSE_CLOSED")
	SafeRegister(self, "REPLICATE_ITEM_LIST_UPDATE")
	SafeRegister(self, "ADDON_LOADED")
	self:RegisterBuyEvents(SafeRegister)
	ns.Merchant:Enable(SafeRegister)

	if C_AddOns.IsAddOnLoaded("Blizzard_AuctionHouseUI") then
		ns.Panel:HookAuctionHouse()
		-- Nach /reload am Auktionshaus ist es schon offen
		if AuctionHouseFrame and AuctionHouseFrame:IsShown() then
			self.ahOpen = true
			ns.Panel:OnAuctionHouseShow()
		end
	end
end

function Auctions:OnDisable()
	self:CancelScan()
	self:ResetBuyState()
	self:ClearTarget()
	self.ahOpen = false
	ns.Panel:HideAll()
	ns.Merchant:Disable()
end
