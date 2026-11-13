local _, ns = ...

-- Vorlage für einen Skin. Läuft nur, wenn Auctionator geladen ist.
ns.Skins:RegisterSkin("Auctionator", function()
	-- TODO: Auctionator-Fenster an den Stil der Suite anpassen.
	-- Möglichst eigene Schnittstellen/Optionen des Addons nutzen statt fremde
	-- Frames direkt umzubauen; das übersteht Updates des Addons besser.
end)
