local _, ns = ...
local Blocks = ns.Blocks
local FUI = _G.ForeverUI
local L = FUI.L

--[[
	Block an einen anderen Frame hängen (block.attachTo).

		block.attachTo = { frame = "MainActionBar", point = "BOTTOM", relativePoint = "TOP", x = 0, y = 0 }
		block.attachTo = nil  -- frei positioniert (block.position über FUI.Positions)

	Verankert wird nur der eigene Block-Frame:
		blockFrame:SetPoint(point, Ziel, relativePoint, x, y)
	Das Ziel selbst wird nie angefasst (keine Felder, kein SetPoint, keine Hooks). Verschiebt
	Blizzards Edit Mode das Ziel (Verlassen des Edit Mode, anderes Layout, Spezialisierung,
	Login), folgt der Block von selbst, weil Anker live sind.

	Ziele: Blizzard-Frames (gerade die, die als Mitglied abgelehnt werden), eigene Elemente der
	Suite, Frames anderer Addons und andere Blöcke. Nicht erlaubt: UIParent/WorldFrame,
	verbotene Frames, der Block selbst, seine Zellen und Mitglieder, und alles, was über seine
	Anker (oder Eltern) schon vom Block abhängt (Anker-Schleife). Schleifen über mehrere Blöcke
	werden zusätzlich in den Daten erkannt (Block A an Block B, B an ein Mitglied von A ...),
	auch wenn einer davon gerade nicht verankert ist.

	Umsetzung über FUI.Positions: Solange der Block angehängt ist, ist er Besitzer seiner eigenen
	Position ("Blocks.<id>") mit
	- Apply: verankert am Ziel (statt an UIParent),
	- keepSelection: die Auswahl im Edit Mode bleibt sichtbar (Dialog lässt sich öffnen),
	- OnMoved: nach dem Ziehen (oder Koordinaten-Dialog, Pfeiltasten, „Position zurücksetzen“)
	  hat LibEditMode den Block an UIParent verankert; die neue Stelle wird in Versätze zum Ziel
	  umgerechnet (point/relativePoint bleiben) und der Block wieder am Ziel verankert.
	Die Positionsregler der Seite sind dabei wie bei jedem Besitzer gesperrt („Positioniert durch
	die Verankerung an …“).

	Fehlt das Ziel (Addon nicht geladen) oder ist es ungültig, nutzt der Block seine freie
	Position und die Seite des Blocks zeigt eine Warnung (fehlende Ziele einmal je Sitzung auch im
	Chat). Später erzeugte Ziele greifen beim nächsten Abgleich (ADDON_LOADED,
	PLAYER_ENTERING_WORLD).

	Lösen: Die freie Position wird aus der jetzigen Stelle des Blocks berechnet (kein Sprung).
	Kampf: Ist der Block (über geschützte Mitglieder) geschützt, wartet SetPoint bis
	PLAYER_REGEN_ENABLED.
]]

local GetFrame = ns.GetFrame
local Clamp = ns.Clamp
local IsProtected = ns.IsProtected

local DEFAULT_POINT, DEFAULT_RELATIVE_POINT = "BOTTOM", "TOP"
Blocks.ATTACH_DEFAULT_POINT = DEFAULT_POINT
Blocks.ATTACH_DEFAULT_RELATIVE_POINT = DEFAULT_RELATIVE_POINT

-- Häufige Ziele (nur die, die es im Client gibt; erster vorhandener Name je Eintrag)
local COMMON_TARGETS = {
	{ names = { "MainActionBar", "MainMenuBar" }, label = L["Action bar %d"]:format(1) },
	{ names = { "MultiBarBottomLeft" }, label = L["Action bar %d"]:format(2) },
	{ names = { "MultiBarBottomRight" }, label = L["Action bar %d"]:format(3) },
	{ names = { "MultiBarRight" }, label = L["Action bar %d"]:format(4) },
	{ names = { "MultiBarLeft" }, label = L["Action bar %d"]:format(5) },
	{ names = { "MultiBar5" }, label = L["Action bar %d"]:format(6) },
	{ names = { "MultiBar6" }, label = L["Action bar %d"]:format(7) },
	{ names = { "MultiBar7" }, label = L["Action bar %d"]:format(8) },
	{ names = { "StanceBar" }, label = L["Stance bar"] },
	{ names = { "PetActionBar" }, label = L["Pet bar"] },
	{ names = { "MicroMenuContainer", "MicroMenu" }, label = L["Micro menu"] },
	{ names = { "BagsBar" }, label = L["Bags"] },
	{ names = { "ObjectiveTrackerFrame" }, label = L["Objective tracker"] },
	{ names = { "MinimapCluster" }, label = L["Minimap"] },
	{ names = { "PlayerFrame" }, label = L["Player frame"] },
	{ names = { "TargetFrame" }, label = L["Target frame"] },
	{ names = { "FocusFrame" }, label = L["Focus frame"] },
	{ names = { "BuffFrame" }, label = L["Buffs"] },
	{ names = { "DebuffFrame" }, label = L["Debuffs"] },
	{ names = { "ChatFrame1" }, label = L["Chat window"] },
}

local attachOwners = {}  -- [id] = Besitzer-Tabelle für FUI.Positions (angehängt)
local pendingAttach = {} -- [id] = true: wegen des Kampfes aufgeschoben
local failed = {}        -- [id] = Frame-Name, an dem SetPoint scheiterte (bis anderes Ziel)
local lastAttach = {}    -- [id] = letzte Einstellung vor dem Lösen (für erneutes Anhängen)
local reported = {}      -- [id .. "\001" .. Name] = true: fehlendes Ziel im Chat gemeldet

local function Round(value)
	return math.floor(value + 0.5)
end

local function ClampOffset(value, fallback)
	return Round(Clamp(value, -Blocks.ATTACH_OFFSET, Blocks.ATTACH_OFFSET, fallback or 0))
end

local function NotifyOptions()
	if FUI.UI and FUI.UI.RefreshConfig then
		FUI.UI:RefreshConfig("ForeverUI")
	end
end

-- Lage eines Ankerpunkts in Bildschirm-Einheiten (effektive Skalierung eingerechnet)
local function PointPosition(frame, point)
	local left, right, top, bottom = frame:GetLeft(), frame:GetRight(), frame:GetTop(), frame:GetBottom()
	if not (left and right and top and bottom) then return nil end
	local x = point:find("LEFT") and left or (point:find("RIGHT") and right or (left + right) / 2)
	local y = point:find("TOP") and top or (point:find("BOTTOM") and bottom or (top + bottom) / 2)
	local scale = frame:GetEffectiveScale()
	return x * scale, y * scale
end

-- Hängt start über seine Anker (oder Eltern) von einem Frame aus avoid ab?
local function DependsOn(start, avoid)
	local stack, seen, steps = { start }, {}, 0
	while #stack > 0 and steps < 500 do
		steps = steps + 1
		local frame = table.remove(stack)
		if avoid[frame] then return true end
		if not seen[frame] and frame ~= UIParent and frame ~= WorldFrame then
			seen[frame] = true
			local okParent, parent = pcall(frame.GetParent, frame)
			if okParent and type(parent) == "table" then
				table.insert(stack, parent)
			end
			local okCount, count = pcall(frame.GetNumPoints, frame)
			for index = 1, (okCount and count) or 0 do
				local okPoint, _, relativeTo = pcall(frame.GetPoint, frame, index)
				if okPoint and type(relativeTo) == "table" then
					table.insert(stack, relativeTo)
				end
			end
		end
	end
	return false
end

-- --- Ziele -----------------------------------------------------------------------

-- Anzeigename eines Ziels: bekannte Blizzard-Frames, Blöcke, eigene Elemente, sonst der Name
function Blocks:GetAttachLabel(frameName)
	if type(frameName) ~= "string" then return "?" end
	for _, entry in ipairs(COMMON_TARGETS) do
		for _, name in ipairs(entry.names) do
			if name == frameName then return entry.label end
		end
	end
	local display, isBlock = self:GetDisplayName(frameName)
	if isBlock then return display end
	return self:GetFrameLabel(frameName)
end

-- Würde das Anhängen an frameName eine Anker-Schleife bilden?
function Blocks:WouldCreateAttachCycle(id, frameName, frame)
	-- In den Daten: Kette Ziel -> Block des Ziels -> dessen Ziel ... zurück zu id?
	local current, visited = frameName, {}
	for _ = 1, 64 do
		local otherId = self:GetBlockIdForFrameName(current) or (self:FindBlockOf(current))
		if otherId == nil then break end
		if otherId == id then return true end
		if visited[otherId] then break end
		visited[otherId] = true
		local other = self:GetBlock(otherId)
		local attach = other and other.attachTo
		if not attach then break end
		current = attach.frame
	end

	-- Live: hängt das Ziel schon (über Anker oder Eltern) am Block oder seinen Mitgliedern?
	local avoid = {}
	local own = ns.blockFrames[id]
	if own then avoid[own] = true end
	local block = self:GetBlock(id)
	for _, member in ipairs(block and block.members or {}) do
		local memberFrame = GetFrame(member.frame)
		if memberFrame then avoid[memberFrame] = true end
	end
	return DependsOn(frame or GetFrame(frameName), avoid)
end

-- Darf der Block an diesen Frame gehängt werden? Rückgabe: ok, grund
function Blocks:CanAttachTo(id, frameName)
	if type(frameName) ~= "string" or frameName == "" then
		return false, L["Enter a frame name."]
	end
	if frameName == self:GetBlockFrameName(id) then
		return false, L["A block cannot be attached to itself."]
	end
	local frame = GetFrame(frameName)
	if not frame then
		return false, L["Frame %s not found."]:format(frameName)
	end
	if frame == UIParent or frame == WorldFrame or frame.isForeverUIBlockCell
		or (frame.IsForbidden and frame:IsForbidden()) then
		return false, L["%s cannot be used as an anchor."]:format(frameName)
	end
	local block = self:GetBlock(id)
	for _, member in ipairs(block and block.members or {}) do
		if member.frame == frameName then
			return false, L["%s belongs to this block. A block cannot be attached to its own elements."]:format(frameName)
		end
	end
	if self:WouldCreateAttachCycle(id, frameName, frame) then
		return false, L["%s depends on this block, attaching to it would create a loop."]:format(frameName)
	end
	return true
end

-- Häufige Ziele, die es gibt und die für den Block gehen, plus das aktuelle Ziel:
-- { { value = Name, text = Anzeigename }, ... } in fester Reihenfolge
function Blocks:GetAttachTargets(id)
	local list, seen = {}, {}
	for _, entry in ipairs(COMMON_TARGETS) do
		for _, name in ipairs(entry.names) do
			if GetFrame(name) then
				if self:CanAttachTo(id, name) then
					table.insert(list, { value = name, text = entry.label })
					seen[name] = true
				end
				break
			end
		end
	end
	local block = self:GetBlock(id)
	local current = block and block.attachTo and block.attachTo.frame
	if current and not seen[current] then
		table.insert(list, { value = current, text = self:GetAttachLabel(current) })
	end
	return list
end

-- --- Zustand ---------------------------------------------------------------------

local function GetAttachOwner(id)
	local owner = attachOwners[id]
	if owner then return owner end
	owner = {
		keepSelection = true,
		Apply = function() Blocks:ApplyAttachment(id) end,
		OnMoved = function() Blocks:OnAttachedMoved(id) end,
		label = function()
			local block = Blocks:GetBlock(id)
			local target = block and block.attachTo and block.attachTo.frame
			return L["the attachment to %s"]:format(Blocks:GetAttachLabel(target))
		end,
	}
	attachOwners[id] = owner
	return owner
end

-- Ist der Block gerade wirklich am Ziel verankert (nicht frei als Ersatz)?
function Blocks:IsAttachActive(id)
	local owner = attachOwners[id]
	return owner ~= nil and FUI.Positions:GetOwner(self:GetPositionKey(id)) == owner
end

function Blocks:IsAttachPending(id)
	return pendingAttach[id] == true
end

--[[
	Aus Refresh: angehängt (Besitzer setzen, Refresh ruft danach Positions:Apply) oder frei
	(Besitzer entfernen; Positions setzt dabei die freie Position). Warnung, wenn ein
	eingestelltes Ziel fehlt oder nicht geht.
]]
function Blocks:UpdateAttachment(id)
	local key = self:GetPositionKey(id)
	local block = self:IsEnabled() and self:GetBlock(id) or nil
	local attach = block and block.attachTo
	local ok, reason = false, nil
	if attach then
		if failed[id] == attach.frame then
			reason = L["%s could not be used as an anchor and was skipped."]:format(attach.frame)
		elseif not GetFrame(attach.frame) then
			reason = L["Attached to %s, but this frame does not exist right now (addon not loaded?)."]:format(attach.frame)
			local reportKey = tostring(id) .. "\001" .. attach.frame
			if not reported[reportKey] and IsLoggedIn and IsLoggedIn() then
				reported[reportKey] = true
				FUI:Print(L["Block %s: %s"]:format(block.name, reason .. " " .. L["The block uses its own position for now."]))
			end
		else
			ok, reason = self:CanAttachTo(id, attach.frame)
		end
	end

	if ok then
		FUI.Positions:SetOwner(key, GetAttachOwner(id))
	else
		if attach and reason then
			self:AddWarning(id, reason .. " " .. L["The block uses its own position for now."])
		end
		pendingAttach[id] = nil
		FUI.Positions:SetOwner(key, nil)
	end
end

-- Verankert den Block an seinem Ziel (Apply des Besitzers). false: wegen des Kampfes aufgeschoben.
function Blocks:ApplyAttachment(id)
	local frame = ns.blockFrames[id]
	if not frame then return true end
	local block = self:GetBlock(id)
	local attach = block and block.attachTo
	local target = attach and GetFrame(attach.frame)
	if not target then
		-- Ziel inzwischen weg oder Block gelöst: der nächste Abgleich nimmt die freie Position
		self:RequestRefresh()
		return true
	end
	if InCombatLockdown() and IsProtected(frame) then
		pendingAttach[id] = true
		self:WaitForCombatEnd()
		return false
	end
	pendingAttach[id] = nil

	frame:ClearAllPoints()
	local ok = pcall(frame.SetPoint, frame, attach.point, target, attach.relativePoint, attach.x, attach.y)
	if not ok then
		-- z. B. eine Schleife, die die Prüfung nicht erkannt hat: frei positionieren
		failed[id] = attach.frame
		self:AddWarning(id, L["%s could not be used as an anchor and was skipped."]:format(attach.frame)
			.. " " .. L["The block uses its own position for now."])
		FUI.Positions:SetOwner(self:GetPositionKey(id), nil)
	end
	return ok
end

-- Sofort neu verankern (Änderung aus den Optionen); im Kampf einmal Bescheid sagen
local function ApplyNow(id)
	if Blocks:IsAttachActive(id) then
		if not Blocks:ApplyAttachment(id) then Blocks:NotifyCombatDelay() end
	end
end

-- Nach dem Kampf aufgeschobene Verankerungen nachholen
function Blocks:RunPendingAttachments()
	local ids = {}
	for id in pairs(pendingAttach) do table.insert(ids, id) end
	for _, id in ipairs(ids) do
		if self:IsAttachActive(id) then
			self:ApplyAttachment(id)
		else
			pendingAttach[id] = nil
		end
	end
end

-- Im Edit Mode gezogen (oder per Koordinaten-Dialog bewegt): LibEditMode hat den Block an
-- UIParent verankert. Die neue Stelle in Versätze zum Ziel umrechnen und wieder anhängen.
function Blocks:OnAttachedMoved(id)
	local frame = ns.blockFrames[id]
	local block = self:GetBlock(id)
	local attach = block and block.attachTo
	local target = attach and GetFrame(attach.frame)
	if frame and target then
		local fx, fy = PointPosition(frame, attach.point)
		local tx, ty = PointPosition(target, attach.relativePoint)
		if fx and tx then
			local scale = frame:GetEffectiveScale()
			attach.x = ClampOffset((fx - tx) / scale, attach.x)
			attach.y = ClampOffset((fy - ty) / scale, attach.y)
		end
	end
	FUI.Positions:Apply(self:GetPositionKey(id))
end

-- --- Ändern ----------------------------------------------------------------------

-- Hängt den Block an frameName. Ist er schon angehängt (oder war er es zuletzt), bleiben
-- Ankerpunkte und Versatz erhalten, sonst unten am Block / oben am Ziel ohne Versatz.
-- Rückgabe: true | false, grund
function Blocks:Attach(id, frameName)
	local block = self:GetBlock(id)
	if not block then return false end
	local ok, reason = self:CanAttachTo(id, frameName)
	if not ok then return false, reason end
	local previous = block.attachTo or lastAttach[id]
	block.attachTo = {
		frame = frameName,
		point = previous and previous.point or DEFAULT_POINT,
		relativePoint = previous and previous.relativePoint or DEFAULT_RELATIVE_POINT,
		x = previous and previous.x or 0,
		y = previous and previous.y or 0,
	}
	failed[id] = nil
	self:Changed()
	return true
end

-- Wieder frei positionieren, und zwar dort, wo der Block gerade steht
function Blocks:Detach(id)
	local block = self:GetBlock(id)
	if not block or not block.attachTo then return end
	local key = self:GetPositionKey(id)
	if self:IsAttachActive(id) then
		local point = block.position.point or "CENTER"
		local x, y = FUI.Positions:GetCurrentOffsets(key, point)
		if x then
			block.position.point, block.position.x, block.position.y = point, x, y
			block.position.relativePoint = nil
		end
	end
	lastAttach[id] = block.attachTo
	block.attachTo = nil
	failed[id] = nil
	pendingAttach[id] = nil
	self:Changed()
end

-- Angehängt ein-/ausschalten. Beim Einschalten ohne bekanntes Ziel: erstes gültiges der
-- häufigen Ziele. Rückgabe: true | false, grund
function Blocks:SetAttached(id, value)
	local block = self:GetBlock(id)
	if not block then return false end
	if not value then
		self:Detach(id)
		return true
	end
	if block.attachTo then return true end
	local last = lastAttach[id]
	if last and self:CanAttachTo(id, last.frame) then
		return self:Attach(id, last.frame)
	end
	local first = self:GetAttachTargets(id)[1]
	if not first then
		return false, L["No frame to attach to was found."]
	end
	return self:Attach(id, first.value)
end

-- Einstellung der Verankerung: point, relativePoint, x, y
function Blocks:SetAttachValue(id, key, value)
	local block = self:GetBlock(id)
	local attach = block and block.attachTo
	if not attach then return end
	if key == "point" or key == "relativePoint" then
		if not Blocks.VALID_POINTS[value] then return end
		attach[key] = value
	elseif key == "x" or key == "y" then
		attach[key] = ClampOffset(value, attach[key])
	else
		return
	end
	ApplyNow(id)
	NotifyOptions()
end
