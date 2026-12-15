-- Forever UI Navi: Decken über Gehkarten-Zellen (Höhe der Decke je Zelle und Stockwerk)
-- Based on Shortest Path Forever, Routing/PathCeiling.lua (v1.59.5, commit 23351f059c5a6ed90fe5fe092bb488101dcf3439),
-- https://github.com/cjber/shortest-path-forever
-- Copyright (C) 2026 Cillian Berragan
-- Modified for Forever UI (2026).
--
-- This program is free software: you can redistribute it and/or modify it under the terms of the GNU General
-- Public License as published by the Free Software Foundation, either version 3 of the License, or (at your
-- option) any later version. This program is distributed in the hope that it will be useful, but WITHOUT ANY
-- WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
-- GNU General Public License for more details (LICENSE in the root of Forever UI).
--
-- Unverändert übernommen (nur dieser Kopf). Läuft im privaten Namespace von ForeverUI_Navi.

---@class SPFNamespace
local ns = select(2, ...)

if ns.broken then
	return
end

local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local symbols = {}
for i = 1, #alphabet do
	symbols[alphabet:byte(i)] = i - 1
end
local floor = math.floor

local function readUnsigned(text, pos)
	local value, place = 0, 1
	while true do
		local digit = symbols[text:byte(pos)]
		pos = pos + 1
		value = value + (digit % 32) * place
		if digit < 32 then
			return value, pos
		end
		place = place * 32
	end
end

-- Each record is a node-key delta followed by an absolute height and its source bit. The least significant
-- five bits of each base64 symbol carry the integer, with bit 5 set when another symbol follows.
---@param text string
---@return table<number, number>
function ns.DecodePathCeilings(text)
	local ceilings = {}
	local key, pos = -1, 1
	while pos <= #text do
		local delta, value
		delta, pos = readUnsigned(text, pos)
		value, pos = readUnsigned(text, pos)
		key = key + delta
		ceilings[2 * key + value % 2] = floor(value / 2)
	end
	return ceilings
end

local function decodeHeight(height)
	return (height % 2 == 0 and height / 2 or -(height + 1) / 2) / 8
end

---@param ceilings table<number, number>
---@param cell number
---@param layer number
---@return number? height
---@return "terrain"|"structure"|nil kind
---@return number? structureHeight if terrain and structure both cover the layer
function ns.PathCeilingAt(ceilings, cell, layer)
	local key = 2 * (cell * 64 + layer)
	local terrain, structure = ceilings[key], ceilings[key + 1]
	if terrain then
		return decodeHeight(terrain), "terrain", structure and decodeHeight(structure)
	end
	if structure then
		return decodeHeight(structure), "structure"
	end
	return nil
end
