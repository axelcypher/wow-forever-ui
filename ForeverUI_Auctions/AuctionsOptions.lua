local _, ns = ...
local FUI = _G.ForeverUI
local L = FUI.L
local Auctions = ns.Auctions

-- Optionen des Moduls "Auctions" (Reiter "Auktionshaus"). Wird erst aufgerufen, wenn
-- ForeverUI_Options geladen ist. Zwei Spalten: Regler nebeneinander, Schalter nebeneinander.

local function Profile()
	return Auctions.db.profile
end

function Auctions:GetOptions()
	return {
		type = "group",
		name = self.title,
		args = {
			intro = {
				type = "description",
				order = 1,
				name = L["At the auction house a panel next to the window lists items that cost less than a vendor pays for them. Every purchase is a click of your own."],
			},
			filter = {
				type = "group",
				inline = true,
				order = 10,
				name = L["Filter"],
				args = {
					minProfit = {
						type = "range",
						order = 1,
						name = L["Minimum profit per item (silver)"],
						desc = L["Items whose total profit is lower are not listed."],
						min = 0, max = 100000, softMax = 500, step = 1, bigStep = 10,
						get = function() return (Profile().minProfit or 0) / 100 end,
						set = function(_, value)
							Profile().minProfit = math.floor(value * 100 + 0.5)
							Auctions:Changed("rows")
						end,
					},
					minPercent = {
						type = "range",
						order = 2,
						name = L["Minimum profit in percent"],
						desc = L["Profit in relation to the purchase price. 0 % lists everything below the vendor price."],
						min = 0, max = 10, softMax = 2, step = 0.01, bigStep = 0.05, isPercent = true,
						get = function() return Profile().minPercent or 0 end,
						set = function(_, value)
							Profile().minPercent = value
							Auctions:Changed("rows")
						end,
					},
				},
			},
			display = {
				type = "group",
				inline = true,
				order = 20,
				name = L["Panel and merchant"],
				args = {
					autoShow = {
						type = "toggle",
						order = 1,
						width = "normal",
						name = L["Show automatically at the auction house"],
						desc = L["Off: a coin button next to the auction house opens the panel."],
						get = function() return Profile().autoShow end,
						set = function(_, value)
							Profile().autoShow = value
							Auctions:Changed("settings")
						end,
					},
					sellHelper = {
						type = "toggle",
						order = 2,
						width = "normal",
						name = L["Sell button at merchants"],
						desc = L["At a merchant a button sells the items you bought with the panel (only these amounts, whole stacks)."],
						get = function() return Profile().sellHelper end,
						set = function(_, value)
							Profile().sellHelper = value
							Auctions:Changed("settings")
						end,
					},
				},
			},
			lists = {
				type = "group",
				inline = true,
				order = 30,
				name = L["Ignore list and session"],
				args = {
					ignored = {
						type = "description",
						order = 1,
						width = "normal",
						name = function()
							return L["Ignored items: %d (right-click a row to ignore an item)"]:format(Auctions:CountIgnored())
						end,
					},
					clearIgnored = {
						type = "execute",
						order = 2,
						name = L["Clear ignore list"],
						disabled = function() return Auctions:CountIgnored() == 0 end,
						func = function() Auctions:ClearIgnored() end,
					},
					session = {
						type = "description",
						order = 3,
						width = "normal",
						name = function()
							local session = Auctions.session
							return L["This session: %d purchases, profit %s"]:format(session.purchases,
								Auctions.FormatMoney(session.value - session.spent))
						end,
					},
					resetSession = {
						type = "execute",
						order = 4,
						name = L["Reset session"],
						func = function() Auctions:ResetSession() end,
					},
				},
			},
		},
	}
end
