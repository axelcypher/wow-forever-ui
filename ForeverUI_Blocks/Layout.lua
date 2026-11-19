local _, ns = ...
local Blocks = ns.Blocks
local L = _G.ForeverUI.L

--[[
	Anordnung der Mitglieder in einem Block (Raster aus Zeilen und Spalten).

	Alle Maße in Einheiten des Blocks (Skalierung 1 auf UIParent):
	- Größe eines Mitglieds: w = Breite * eigene effektive Skalierung / effektive Skalierung
	  des Blocks (h entsprechend). So zählt die Skalierung des Mitglieds genau einmal.
	- Spaltenbreite = größtes w der Spalte, Zeilenhöhe = größtes h der Zeile. Nur belegte
	  Spalten/Zeilen zählen (leere Indizes fallen weg), dazwischen spacingX/spacingY.
	- Blockgröße = Summe (mindestens 32x32, damit ein leerer Block im Edit Mode greifbar ist).
	- Je belegter Zelle (Zeile, Spalte) ein unsichtbarer Kind-Frame des Blocks:
	  cell:SetPoint("TOPLEFT", block, "TOPLEFT", spaltenX, -zeilenY), Größe Spalte x Zeile.
	- Mitglied: SetPoint(P, cell, P, x * k, y * k) mit P = Ankerpunkt des Mitglieds,
	  x/y in Block-Einheiten und k = Skalierung des Blocks / Skalierung des Mitglieds
	  (SetPoint-Versätze gelten in Einheiten des verankerten Frames).
	Versteckte Mitglieder behalten ihren Platz.

	Neu angeordnet wird gebündelt im nächsten Frame (RequestLayout), nach Änderungen in den
	Optionen sofort (LayoutBlock). Im Kampf wartet ein Block mit geschützten Teilen bis
	PLAYER_REGEN_ENABLED.
]]

local MIN_SIZE = 32

local queued = {}   -- [id] = true: im nächsten Frame anordnen
local pending = {}  -- [id] = true: wegen des Kampfes aufgeschoben
local scheduled = false

local function IsProtected(frame)
	return frame.IsProtected ~= nil and frame:IsProtected() and true or false
end

-- Darf der Block jetzt angeordnet werden? (nicht im Kampf, wenn er oder ein Mitglied
-- geschützt ist)
local function IsLocked(blockFrame, members)
	if not InCombatLockdown() then return false end
	if IsProtected(blockFrame) then return true end
	for _, entry in ipairs(members) do
		if IsProtected(entry.frame) then return true end
	end
	return false
end

local function GetCell(blockFrame, row, column)
	local key = row * 100 + column
	local cell = blockFrame.cells[key]
	if not cell then
		cell = CreateFrame("Frame", nil, blockFrame)
		cell.isForeverUIBlockCell = true
		cell:EnableMouse(false)
		blockFrame.cells[key] = cell
	end
	return cell
end

-- Größe eines Mitglieds in Einheiten des Blocks
local function MemberSize(frame, blockScale)
	local ratio = frame:GetEffectiveScale() / blockScale
	return (frame:GetWidth() or 0) * ratio, (frame:GetHeight() or 0) * ratio
end

-- Ordnet einen Block an. false, wenn es wegen des Kampfes aufgeschoben wurde.
function Blocks:LayoutBlock(id)
	queued[id] = nil
	local blockFrame = ns.blockFrames[id]
	local block = self:GetBlock(id)
	if not blockFrame or not block or not self:IsBlockActive(id) then
		pending[id] = nil
		return true
	end

	local members = self:GetClaimedMembers(id)
	if IsLocked(blockFrame, members) then
		pending[id] = true
		self:WaitForCombatEnd()
		return false
	end
	pending[id] = nil

	-- Spaltenbreiten und Zeilenhöhen der belegten Zellen
	local blockScale = blockFrame:GetEffectiveScale()
	local widths, heights = {}, {}
	for _, entry in ipairs(members) do
		local width, height = MemberSize(entry.frame, blockScale)
		local row, column = entry.member.row, entry.member.column
		widths[column] = math.max(widths[column] or 0, width)
		heights[row] = math.max(heights[row] or 0, height)
	end

	local columnX, rowY = {}, {}
	local totalWidth, totalHeight = 0, 0
	local first = true
	for column = 1, self.MAX_COLUMNS do
		if widths[column] then
			if not first then totalWidth = totalWidth + block.spacingX end
			first = false
			columnX[column] = totalWidth
			totalWidth = totalWidth + widths[column]
		end
	end
	first = true
	for row = 1, self.MAX_ROWS do
		if heights[row] then
			if not first then totalHeight = totalHeight + block.spacingY end
			first = false
			rowY[row] = totalHeight
			totalHeight = totalHeight + heights[row]
		end
	end

	blockFrame:SetSize(math.max(MIN_SIZE, totalWidth), math.max(MIN_SIZE, totalHeight))

	-- Zellen setzen, unbenutzte verstecken (Mitglieder hängen nur an benutzten)
	local used = {}
	for _, entry in ipairs(members) do
		local row, column = entry.member.row, entry.member.column
		local cell = GetCell(blockFrame, row, column)
		if not used[cell] then
			used[cell] = true
			cell:ClearAllPoints()
			cell:SetPoint("TOPLEFT", blockFrame, "TOPLEFT", columnX[column], -rowY[row])
			cell:SetSize(math.max(1, widths[column]), math.max(1, heights[row]))
			cell:Show()
		end
	end
	for _, cell in pairs(blockFrame.cells) do
		if not used[cell] then cell:Hide() end
	end

	-- Mitglieder verankern (die eigenen Hooks dabei sperren)
	for _, entry in ipairs(members) do
		local frame, member = entry.frame, entry.member
		local cell = GetCell(blockFrame, member.row, member.column)
		local k = blockScale / frame:GetEffectiveScale()
		ns.applying[frame] = true
		frame:ClearAllPoints()
		local ok = pcall(frame.SetPoint, frame, member.point, cell, member.point, member.x * k, member.y * k)
		ns.applying[frame] = nil
		if not ok then
			-- z. B. Anker-Schleife: Frame freigeben statt ihn ohne Anker zu lassen
			self:AddWarning(id, L["%s could not be anchored to its cell and was released."]:format(member.frame))
			self:ReleaseFrame(frame)
		end
	end
	return true
end

-- Im nächsten Frame anordnen (Größen-/Skalierungsänderungen, Hooks, Positions:Apply)
function Blocks:RequestLayout(id)
	if id == nil then return end
	queued[id] = true
	if scheduled then return end
	scheduled = true
	C_Timer.After(0, function()
		scheduled = false
		local ids = {}
		for queuedId in pairs(queued) do table.insert(ids, queuedId) end
		for _, queuedId in ipairs(ids) do
			Blocks:LayoutBlock(queuedId)
		end
	end)
end

function Blocks:RequestLayoutAll()
	for id in pairs(ns.blockFrames) do
		self:RequestLayout(id)
	end
end

-- Nach dem Kampf: aufgeschobene Blöcke anordnen
function Blocks:RunPendingLayouts()
	local ids = {}
	for id in pairs(pending) do table.insert(ids, id) end
	for _, id in ipairs(ids) do
		self:LayoutBlock(id)
	end
end

function Blocks:IsLayoutPending(id)
	return pending[id] == true
end
