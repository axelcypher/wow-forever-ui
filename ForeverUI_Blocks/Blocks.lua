local _, ns = ...
local FUI = _G.ForeverUI
local L = FUI.L

--[[
	Modul "Blocks" (in den Optionen "Blöcke"): fasst mehrere UI-Elemente zu einem Block
	zusammen, der sich im Edit Mode als Ganzes verschiebt.

	Ein Block ist ein unsichtbarer Frame "ForeverUIBlock_<id>" auf UIParent (Skalierung 1,
	keine Texturen). Er ist bei FUI.Positions als "Blocks.<id>" angemeldet, also wie jedes
	eigene Element per Regler und im Edit Mode verschiebbar. Die Mitglieder werden nicht
	umgehängt (kein SetParent), sondern nur an unsichtbare Zellen des Blocks verankert
	(Raster aus Zeilen und Spalten, siehe Layout.lua). Ihre Skalierung bleibt unverändert und
	wirkt nicht doppelt.

	Gespeichert im AceDB-Namespace "Blocks" (Profil):

		profile = {
			version = 1,
			blocks = {
				b1 = {
					name = "Leisten",
					enabled = true,
					position = { point = "BOTTOM", x = 0, y = 200 }, -- über FUI.Positions
					spacingX = 4, spacingY = 4,   -- Abstand zwischen belegten Spalten/Zeilen
					autoRule = nil,               -- true, sobald die Sichtbarkeit (Fader) ihre
					                              -- Regel für den Block angelegt hat (nur einmal)
					attachTo = nil,               -- nil: frei positioniert; sonst an einen anderen Frame
					                              -- gehängt (siehe Attach.lua):
					                              -- { frame = "MainActionBar", point = "BOTTOM",
					                              --   relativePoint = "TOP", x = 0, y = 0 }
					members = {
						{ frame = "ForeverUICastBar", row = 1, column = 1, point = "CENTER", x = 0, y = 0 },
					},
				},
			},
		}

	Mitglieder:
	- Ein Frame gehört zu höchstens einem Block. Blöcke enthalten keine Blöcke.
	- Blizzard-Frames (sichere globale Variablen, Edit-Mode-Systeme mit .system oder
	  .isManagedFrame) sind nicht erlaubt: Ihre Position verwaltet Blizzards Edit Mode.
	- Eigene Elemente der Suite (bei FUI.Positions angemeldet) übernimmt der Block über
	  Positions:SetOwner. Positions:Apply der Module ordnet dann den Block neu an, die
	  Auswahl im Edit Mode und die Positionsregler des Elements sind gesperrt.
	- Fremde Frames werden direkt verankert. Die alten Ankerpunkte merkt sich das Modul (nur
	  im Speicher) und stellt sie beim Entfernen wieder her. Verankert das fremde Addon seinen
	  Frame selbst neu, setzt der Block ihn im nächsten Frame wieder an seinen Platz.
	- Frames, die ihre Größe nur aus ihren Ankern beziehen (nach ClearAllPoints 0x0), werden
	  übersprungen und auf der Seite des Blocks als Warnung angezeigt.

	Anhängen (Attach.lua): Ein Block kann statt einer freien Position an einen anderen Frame
	gehängt werden (z. B. eine Blizzard-Aktionsleiste); dann folgt er ihm, wenn er sich bewegt.

	Kampf: Geschützte Frames (z. B. der Aufsitz-Knopf) dürfen im Kampf nicht verankert werden;
	ein Frame, an dem ein geschützter Frame hängt, gilt dann ebenfalls als geschützt. Betrifft
	eine Änderung so einen Block, wartet sie bis PLAYER_REGEN_ENABLED.

	Schnittstelle für andere Teile der Suite (Edit-Mode-Dialog, Sichtbarkeit):
		FUI.Blocks:IterateBlocks()               -- for id, block in ... (nach Namen sortiert)
		FUI.Blocks:GetBlock(id), :GetBlockName(id)
		FUI.Blocks:GetBlockFrame(id), :GetBlockFrameName(id), :GetBlockIdForFrameName(name)
		FUI.Blocks:GetMemberFrames(frameName)    -- Mitglieder-Frames eines Block-Frames (sonst nil)
		FUI.Blocks:GetDisplayName(frameName)     -- "Block: <Name>" für Block-Frames, sonst frameName
		FUI.Blocks:MarkAutoRule(id), :NeedsAutoRule(id)
		FUI.Blocks:CanBeMember(frameName)        -- ok, grund
		FUI.Blocks:CreateBlock(name, frameName), :RenameBlock(id, name), :DeleteBlock(id)
		FUI.Blocks:AddMember(id, frameName), :RemoveMember(id, frameName)
		FUI.Blocks:SetBlockValue(id, key, value), :SetMemberValue(id, index, key, value)
		FUI.Blocks:RequestLayout(id), :Refresh()
		FUI.Blocks:CanAttachTo(id, frameName), :Attach(id, frameName), :Detach(id),
		  :SetAttachValue(id, key, value), :GetAttachTargets(id), :IsAttachActive(id)
	Nachricht FUI.MSG_BLOCKS_CHANGED (action, id) mit action "create", "rename", "delete",
	"members" (Mitglieder geändert, Block ein-/ausgeschaltet oder ein Abgleich hat
	tatsächlich andere Frames übernommen/freigegeben, z. B. nach ADDON_LOADED) und "all" (id = nil: anderes
	Profil aktiv, Modul ein-/ausgeschaltet; alle Blöcke neu lesen).
]]

local Blocks = FUI:NewSuiteModule("Blocks", "AceEvent-3.0")
Blocks.title = L["Blocks"]
Blocks.description = L["Groups several UI elements into a block that moves as a whole."]
ns.Blocks = Blocks
FUI.Blocks = Blocks

FUI.MSG_BLOCKS_CHANGED = "FOREVERUI_BLOCKS_CHANGED"

Blocks.MAX_ROWS = 8
Blocks.MAX_COLUMNS = 8
Blocks.OFFSET_MIN = -200
Blocks.OFFSET_MAX = 200
Blocks.ATTACH_OFFSET = 500 -- Versatz zum Ziel beim Anhängen: -500 bis 500
Blocks.FRAME_PREFIX = "ForeverUIBlock_"
Blocks.POSITION_PREFIX = "Blocks."
Blocks.POINTS = {
	"TOPLEFT", "TOP", "TOPRIGHT",
	"LEFT", "CENTER", "RIGHT",
	"BOTTOMLEFT", "BOTTOM", "BOTTOMRIGHT",
}

local DATA_VERSION = 1
local DEFAULT_POSITION = { point = "CENTER", x = 0, y = 0 }
local DEFAULT_SPACING = 4
Blocks.DEFAULT_SPACING = DEFAULT_SPACING -- für „Auf Standard zurücksetzen“ im Edit-Mode-Dialog

local defaults = {
	profile = {
		version = DATA_VERSION,
		blocks = {},
	},
}

local VALID_POINTS = {}
for _, point in ipairs(Blocks.POINTS) do VALID_POINTS[point] = true end
Blocks.VALID_POINTS = VALID_POINTS

-- --- Laufzeitzustand -------------------------------------------------------------

local blockFrames = {}  -- [id] = Block-Frame (einmal erzeugt, nie zerstört; unbenutzt versteckt)
local owners = {}       -- [id] = Besitzer-Tabelle für FUI.Positions:SetOwner
local claims = {}       -- [Frame] = { id, member, key (Positions) oder points (fremd) }
local warnings = {}     -- [id] = { Text, ... } aus dem letzten Abgleich
local fallbackPositions = {} -- [id] = Positionstabelle, solange der Block im Profil fehlt
local hooked = {}       -- [Frame] = true: Hooks einmal gesetzt (lassen sich nicht entfernen)
ns.applying = {}        -- [Frame] = true, während der Block selbst verankert (Hook-Sperre)
ns.claims = claims
ns.blockFrames = blockFrames

local pendingRefresh = false
local combatNotified = false
local quietRefresh = false -- true: Aufrufer meldet "members" selbst (kein doppeltes Senden)

-- --- Hilfsfunktionen -------------------------------------------------------------

local function GetFrame(name)
	if type(name) ~= "string" or name == "" then return nil end
	local frame = _G[name]
	if type(frame) == "table" and type(frame.SetPoint) == "function" and type(frame.GetObjectType) == "function" then
		return frame
	end
end
ns.GetFrame = GetFrame

local function Clamp(value, low, high, default)
	value = tonumber(value)
	if not value then return default end
	return math.min(high, math.max(low, value))
end

-- Fehlende oder ungültige Felder eines Blocks auffüllen (z. B. von Hand bearbeitete Daten)
local function NormalizeBlock(id, block)
	if type(block.name) ~= "string" or block.name == "" then
		block.name = L["Block %d"]:format(tonumber(tostring(id):match("%d+")) or 1)
	end
	if block.enabled == nil then block.enabled = true end
	if type(block.position) ~= "table" then block.position = CopyTable(DEFAULT_POSITION) end
	block.spacingX = Clamp(block.spacingX, 0, 100, DEFAULT_SPACING)
	block.spacingY = Clamp(block.spacingY, 0, 100, DEFAULT_SPACING)
	if type(block.members) ~= "table" then block.members = {} end
	for index = #block.members, 1, -1 do
		local member = block.members[index]
		if type(member) ~= "table" or type(member.frame) ~= "string" or member.frame == "" then
			table.remove(block.members, index)
		else
			member.row = Clamp(member.row, 1, Blocks.MAX_ROWS, 1)
			member.column = Clamp(member.column, 1, Blocks.MAX_COLUMNS, 1)
			if not VALID_POINTS[member.point] then member.point = "CENTER" end
			member.x = Clamp(member.x, Blocks.OFFSET_MIN, Blocks.OFFSET_MAX, 0)
			member.y = Clamp(member.y, Blocks.OFFSET_MIN, Blocks.OFFSET_MAX, 0)
		end
	end
	local attach = block.attachTo
	if attach ~= nil then
		if type(attach) ~= "table" or type(attach.frame) ~= "string" or attach.frame == "" then
			block.attachTo = nil
		else
			if not VALID_POINTS[attach.point] then attach.point = "BOTTOM" end
			if not VALID_POINTS[attach.relativePoint] then attach.relativePoint = "TOP" end
			attach.x = Clamp(attach.x, -Blocks.ATTACH_OFFSET, Blocks.ATTACH_OFFSET, 0)
			attach.y = Clamp(attach.y, -Blocks.ATTACH_OFFSET, Blocks.ATTACH_OFFSET, 0)
		end
	end
end

-- Freie Block-ID ("b1", "b2", ...)
local function FreeBlockId(blocks)
	local index = 1
	while blocks["b" .. index] ~= nil do
		index = index + 1
	end
	return "b" .. index
end

local function SortedIds(blocks)
	local ids = {}
	for id in pairs(blocks) do table.insert(ids, id) end
	table.sort(ids, function(a, b) return tostring(a) < tostring(b) end)
	return ids
end

local function Notify(action, id)
	FUI:SendMessage(FUI.MSG_BLOCKS_CHANGED, action, id)
end
ns.Clamp = Clamp

-- --- Daten -----------------------------------------------------------------------

function Blocks:GetProfile()
	local profile = self.db.profile
	if type(profile.blocks) ~= "table" then profile.blocks = {} end
	profile.version = DATA_VERSION
	return profile
end

function Blocks:GetBlocks()
	return self:GetProfile().blocks
end

function Blocks:GetBlock(id)
	if not self.db or id == nil then return nil end
	local block = self:GetBlocks()[id]
	if type(block) ~= "table" then return nil end
	NormalizeBlock(id, block)
	return block
end

function Blocks:GetBlockName(id)
	local block = self:GetBlock(id)
	return block and block.name or tostring(id)
end

-- Alle Blöcke des aktiven Profils, nach Namen sortiert: for id, block in IterateBlocks()
function Blocks:IterateBlocks()
	local list = {}
	if self.db then
		for id in pairs(self:GetBlocks()) do
			local block = self:GetBlock(id)
			if block then table.insert(list, id) end
		end
	end
	local blocks = self.db and self:GetBlocks() or {}
	table.sort(list, function(a, b)
		local na, nb = blocks[a].name:lower(), blocks[b].name:lower()
		if na ~= nb then return na < nb end
		return tostring(a) < tostring(b)
	end)
	local index = 0
	return function()
		index = index + 1
		local id = list[index]
		if id == nil then return nil end
		return id, blocks[id]
	end
end

function Blocks:GetBlockFrameName(id)
	return self.FRAME_PREFIX .. tostring(id)
end

function Blocks:GetPositionKey(id)
	return self.POSITION_PREFIX .. tostring(id)
end

-- ID des Blocks zu einem Frame-Namen "ForeverUIBlock_<id>" (auch wenn es den Block im
-- aktiven Profil nicht gibt)
function Blocks:GetBlockIdForFrameName(name)
	if type(name) ~= "string" then return nil end
	local prefix = self.FRAME_PREFIX
	if name:sub(1, #prefix) ~= prefix then return nil end
	local id = name:sub(#prefix + 1)
	return id ~= "" and id or nil
end

-- Block, zu dem ein Frame-Name gehört: id, block, Position in block.members
function Blocks:FindBlockOf(frameName)
	if not self.db then return nil end
	for id in pairs(self:GetBlocks()) do
		local block = self:GetBlock(id)
		if block then
			for index, member in ipairs(block.members) do
				if member.frame == frameName then
					return id, block, index
				end
			end
		end
	end
end

-- Ist der Block gerade wirksam (Modul an, Block an)?
function Blocks:IsBlockActive(id)
	local block = self:GetBlock(id)
	return self:IsEnabled() and block ~= nil and block.enabled ~= false
end

-- Anzeigename eines Frames für Listen der Optionen: Name der Suite für eigene Elemente
function Blocks:GetFrameLabel(frameName)
	local frame = GetFrame(frameName)
	local key = frame and FUI.Positions:FindKey(frame)
	if key then return FUI.Positions:GetLabel(key) end
	return frameName
end

-- --- Schnittstelle für andere Module (Sichtbarkeit, Edit Mode) ----------------------

-- Vorhandene Mitglieder-Frames eines Block-Frames ("ForeverUIBlock_<id>"), in der
-- Reihenfolge des Blocks; leer, wenn der Block aus ist. nil für andere Namen.
function Blocks:GetMemberFrames(frameName)
	local id = self:GetBlockIdForFrameName(frameName)
	if not id then return nil end
	local frames = {}
	if not self:IsBlockActive(id) then return frames end
	for _, member in ipairs(self:GetBlock(id).members) do
		local frame = GetFrame(member.frame)
		if frame and claims[frame] and claims[frame].id == id then
			table.insert(frames, frame)
		end
	end
	return frames
end

-- "Block: <Name>" für Block-Frames, sonst der Name selbst. Zweiter Wert: ist ein Block.
function Blocks:GetDisplayName(frameName)
	local id = self:GetBlockIdForFrameName(frameName)
	if id and self:GetBlock(id) then
		return L["Block: %s"]:format(self:GetBlockName(id)), true
	end
	return frameName, false
end

-- Die Sichtbarkeit legt ihre Regel für einen Block nur einmal an und meldet das hier
function Blocks:MarkAutoRule(id)
	local block = self:GetBlock(id)
	if block then block.autoRule = true end
end

function Blocks:NeedsAutoRule(id)
	local block = self:GetBlock(id)
	return block ~= nil and not block.autoRule
end

-- Darf der Frame Mitglied eines Blocks werden? Rückgabe: ok, grund
function Blocks:CanBeMember(frameName)
	if type(frameName) ~= "string" or frameName == "" then
		return false, L["Enter a frame name."]
	end
	if self:GetBlockIdForFrameName(frameName) then
		return false, L["Blocks cannot contain other blocks."]
	end
	local frame = GetFrame(frameName)
	if not frame then
		return false, L["Frame %s not found."]:format(frameName)
	end
	if frame == UIParent or frame == WorldFrame
		or (issecurevariable and issecurevariable(frameName))
		or frame.system ~= nil or frame.isManagedFrame then
		return false, L["%s is a Blizzard frame. Blizzard's Edit Mode positions it, so it cannot be part of a block."]:format(frameName)
	end
	return true
end

-- Probleme des Blocks aus dem letzten Abgleich (nicht gefunden, abgelehnt, 0x0 ...)
function Blocks:GetWarnings(id)
	return warnings[id] or {}
end

function Blocks:AddWarning(id, text)
	warnings[id] = warnings[id] or {}
	table.insert(warnings[id], text)
end

-- --- Block-Frames ----------------------------------------------------------------

local function GetPositionTable(id)
	local block = Blocks:GetBlock(id)
	if block then return block.position end
	fallbackPositions[id] = fallbackPositions[id] or CopyTable(DEFAULT_POSITION)
	return fallbackPositions[id]
end

-- Block-Frame (wird beim ersten Aufruf erzeugt und bei FUI.Positions angemeldet)
function Blocks:GetBlockFrame(id)
	local frame = blockFrames[id]
	if frame then return frame end

	frame = CreateFrame("Frame", self:GetBlockFrameName(id), UIParent)
	frame:SetSize(32, 32)
	frame:Hide()
	frame.blockId = id
	frame.cells = {}
	blockFrames[id] = frame

	owners[id] = {
		Apply = function() Blocks:RequestLayout(id) end,
		label = function() return L["the block %s"]:format(Blocks:GetBlockName(id)) end,
	}

	local key = self:GetPositionKey(id)
	FUI.Positions:Register(key, frame, function() return GetPositionTable(id) end, DEFAULT_POSITION, {
		label = function() return L["Block: %s"]:format(Blocks:GetBlockName(id)) end,
	})

	-- Auswahl des Blocks über den Mitgliedern, damit sie im Edit Mode anklickbar bleibt
	local LEM = LibStub("LibEditMode", true)
	local selection = LEM and LEM.frameSelections and LEM.frameSelections[frame]
	if selection then
		selection:SetFrameStrata("HIGH")
	end
	return frame
end

function Blocks:GetOwner(id)
	return owners[id]
end

-- --- Übernehmen und Freigeben ----------------------------------------------------

local function IsCell(frame)
	return type(frame) == "table" and frame.isForeverUIBlockCell == true
end

-- Ankerpunkte eines Frames (ohne solche an Zellen eines Blocks)
local function SavePoints(frame)
	local points = {}
	local ok, count = pcall(frame.GetNumPoints, frame)
	if not ok then return points end
	for index = 1, count or 0 do
		local okPoint, point, relativeTo, relativePoint, x, y = pcall(frame.GetPoint, frame, index)
		if okPoint and point and not IsCell(relativeTo) then
			table.insert(points, { point, relativeTo, relativePoint, x, y })
		end
	end
	return points
end

local function RestorePoints(frame, points)
	if not points or #points == 0 then return end -- ohne alte Anker lieber stehen lassen
	ns.applying[frame] = true
	frame:ClearAllPoints()
	for _, p in ipairs(points) do
		pcall(frame.SetPoint, frame, p[1], p[2], p[3], p[4], p[5])
	end
	ns.applying[frame] = nil
end

-- Hooks einmal je Frame; sie wirken nur, solange der Frame einem Block gehört
local function HookFrame(frame)
	if hooked[frame] then return end
	hooked[frame] = true

	-- Fremdes Addon verankert seinen Frame neu: neue Anker als "alte" merken (für das
	-- Entfernen) und den Frame im nächsten Frame wieder in den Block setzen
	local function OnSetPoint(self)
		if ns.applying[self] then return end
		local claim = claims[self]
		if not claim then return end
		if not claim.key then
			local points = SavePoints(self)
			if #points > 0 then claim.points = points end
		end
		Blocks:RequestLayout(claim.id)
	end
	hooksecurefunc(frame, "SetPoint", OnSetPoint)
	if frame.SetAllPoints then
		hooksecurefunc(frame, "SetAllPoints", OnSetPoint)
	end

	-- Größe oder Skalierung geändert: Block neu anordnen (Zellen passen sich an)
	local function Changed(self)
		local claim = claims[self]
		if claim then Blocks:RequestLayout(claim.id) end
	end
	if frame.SetScale then
		hooksecurefunc(frame, "SetScale", Changed)
	end
	if frame.HookScript then
		frame:HookScript("OnSizeChanged", Changed)
	end
end

-- Übernimmt einen Frame für den Block. false, wenn er nicht verankert werden kann.
local function Claim(frame, id, member)
	local key = FUI.Positions:FindKey(frame)
	local claim = { id = id, member = member, key = key }

	if not key then
		-- Fremder Frame: Anker merken; bezieht er seine Größe nur aus den Ankern, fällt er
		-- ohne sie auf 0x0 zusammen und lässt sich nicht in eine Zelle setzen
		claim.points = SavePoints(frame)
		ns.applying[frame] = true
		frame:ClearAllPoints()
		local width, height = frame:GetWidth() or 0, frame:GetHeight() or 0
		ns.applying[frame] = nil
		if width < 1 or height < 1 then
			RestorePoints(frame, claim.points)
			Blocks:AddWarning(id, L["%s has no size of its own (it is sized by its anchors) and was skipped."]:format(member.frame))
			return false
		end
	end

	HookFrame(frame)
	claims[frame] = claim
	if key then
		FUI.Positions:SetOwner(key, owners[id])
	end
	return true
end

local function Release(frame)
	local claim = claims[frame]
	if not claim then return end
	claims[frame] = nil
	if claim.key then
		FUI.Positions:SetOwner(claim.key, nil) -- setzt das Element auf seine gespeicherte Position
	else
		RestorePoints(frame, claim.points)
	end
end

-- Gibt einen einzelnen Frame frei (z. B. wenn er sich nicht verankern lässt)
function Blocks:ReleaseFrame(frame)
	Release(frame)
end

function Blocks:ReleaseAll()
	local frames = {}
	for frame in pairs(claims) do table.insert(frames, frame) end
	for _, frame in ipairs(frames) do Release(frame) end
end

-- Mitglieder eines Blocks, die er gerade hält: { { frame, member }, ... } in Blockreihenfolge
function Blocks:GetClaimedMembers(id)
	local list = {}
	local block = self:GetBlock(id)
	if not block then return list end
	for _, member in ipairs(block.members) do
		local frame = GetFrame(member.frame)
		local claim = frame and claims[frame]
		if claim and claim.id == id then
			claim.member = member
			table.insert(list, { frame = frame, member = member })
		end
	end
	return list
end

-- --- Kampf -----------------------------------------------------------------------

local regenFrame = CreateFrame("Frame")
regenFrame:SetScript("OnEvent", function(self)
	self:UnregisterEvent("PLAYER_REGEN_ENABLED")
	combatNotified = false
	if pendingRefresh then
		pendingRefresh = false
		if Blocks.releaseAllPending then
			Blocks.releaseAllPending = false
			Blocks:ReleaseAll()
		end
		Blocks:Refresh()
	else
		Blocks:RunPendingLayouts()
	end
	if Blocks.RunPendingAttachments then Blocks:RunPendingAttachments() end
	if FUI.UI and FUI.UI.RefreshConfig then FUI.UI:RefreshConfig("ForeverUI") end
end)

function Blocks:WaitForCombatEnd()
	regenFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
end

local function IsProtected(frame)
	return frame ~= nil and frame.IsProtected ~= nil and frame:IsProtected() and true or false
end
ns.IsProtected = IsProtected

-- Wäre ein Abgleich jetzt blockiert? (Kampf und ein beteiligter Frame ist geschützt)
local function RefreshBlocked(desired)
	if not InCombatLockdown() then return false end
	for _, frame in pairs(blockFrames) do
		if IsProtected(frame) then return true end
	end
	for frame in pairs(claims) do
		if IsProtected(frame) then return true end
	end
	for frame in pairs(desired or {}) do
		if IsProtected(frame) then return true end
	end
	return false
end

-- --- Abgleich mit dem Profil -----------------------------------------------------

--[[
	Bringt die Übernahmen auf den Stand des aktiven Profils: Mitglieder, die nicht mehr
	gewünscht sind, freigeben; neue übernehmen; Block-Frames zeigen/verstecken, positionieren
	und anordnen. Liefert false, wenn der Abgleich wegen des Kampfes aufgeschoben wurde.
]]
function Blocks:Refresh()
	if not self.db then return true end
	local desired = {} -- [Frame] = { id, member }
	local active = {}  -- [id] = true
	local newWarnings = {}

	if self:IsEnabled() then
		for _, id in ipairs(SortedIds(self:GetBlocks())) do
			local block = self:GetBlock(id)
			if block and block.enabled ~= false then
				active[id] = true
				newWarnings[id] = {}
				for _, member in ipairs(block.members) do
					local frame = GetFrame(member.frame)
					local ok, reason = self:CanBeMember(member.frame)
					if not frame then
						table.insert(newWarnings[id], L["Not found right now (addon not loaded?): %s"]:format(member.frame))
					elseif not ok then
						table.insert(newWarnings[id], reason)
					elseif desired[frame] then
						table.insert(newWarnings[id], L["%s already belongs to the block %s."]:format(member.frame, self:GetBlockName(desired[frame].id)))
					else
						desired[frame] = { id = id, member = member }
					end
				end
			end
		end
	end

	if RefreshBlocked(desired) then
		pendingRefresh = true
		self:WaitForCombatEnd()
		return false
	end

	wipe(warnings)
	for id, list in pairs(newWarnings) do warnings[id] = list end

	-- Übernommene Frames je Block vorher (für "members" nur bei echten Änderungen)
	local before = {}
	for frame, claim in pairs(claims) do before[frame] = claim.id end

	-- Freigeben: nicht mehr gewünscht, anderer Block, oder inzwischen bei Positions
	-- angemeldet (bzw. umgekehrt) und daher anders zu übernehmen
	local release = {}
	for frame, claim in pairs(claims) do
		local want = desired[frame]
		local isSuite = FUI.Positions:FindKey(frame) ~= nil
		if not want or want.id ~= claim.id or isSuite ~= (claim.key ~= nil) then
			table.insert(release, frame)
		end
	end
	for _, frame in ipairs(release) do Release(frame) end

	-- Block-Frames vor dem Übernehmen anlegen (Besitzer-Tabelle)
	for id in pairs(active) do self:GetBlockFrame(id) end

	for frame, want in pairs(desired) do
		local claim = claims[frame]
		if claim then
			claim.member = want.member
		else
			Claim(frame, want.id, want.member)
		end
	end

	for id, frame in pairs(blockFrames) do
		-- Angehängt oder frei? (setzt den Besitzer der Position, siehe Attach.lua)
		if self.UpdateAttachment then self:UpdateAttachment(id) end
		if active[id] then
			frame:Show()
			FUI.Positions:Apply(self:GetPositionKey(id))
			FUI.Positions:RefreshLabel(self:GetPositionKey(id))
			self:LayoutBlock(id)
		else
			frame:Hide()
		end
	end

	-- Blöcke, deren übernommene Frames sich wirklich geändert haben, melden (z. B. ein Addon
	-- wurde nachgeladen, nach dem Kampf, Frame ließ sich nicht verankern)
	if not quietRefresh then
		local changed = {}
		for frame, id in pairs(before) do
			local claim = claims[frame]
			if not claim or claim.id ~= id then changed[id] = true end
		end
		for frame, claim in pairs(claims) do
			if before[frame] ~= claim.id then changed[claim.id] = true end
		end
		for _, id in ipairs(SortedIds(changed)) do
			if self:GetBlock(id) then Notify("members", id) end
		end
	end
	return true
end

-- Abgleich im nächsten Frame (viele Ereignisse hintereinander, z. B. ADDON_LOADED)
function Blocks:RequestRefresh()
	if self.refreshScheduled then return end
	self.refreshScheduled = true
	C_Timer.After(0, function()
		self.refreshScheduled = false
		self:Refresh()
	end)
end

-- Nach einer Änderung in den Optionen: sofort anwenden, im Kampf einmal Bescheid sagen.
-- quiet: der Aufrufer sendet "members" selbst (der Abgleich meldet dann nichts doppelt)
function Blocks:Changed(quiet)
	quietRefresh = quiet and true or false
	local ok, done = pcall(self.Refresh, self)
	quietRefresh = false
	if not ok then
		geterrorhandler()(done)
		return
	end
	if not done then
		self:NotifyCombatDelay()
	end
end

-- Einmal im Chat sagen, dass eine Änderung erst nach dem Kampf wirkt
function Blocks:NotifyCombatDelay()
	if not combatNotified then
		combatNotified = true
		FUI:Print(L["Changes to blocks are applied after combat."])
	end
end

-- --- Blöcke verwalten ------------------------------------------------------------

-- Neuer Block, optional gleich mit einem ersten Frame. Steht der Frame auf dem Bildschirm,
-- beginnt der Block an dessen Stelle. Rückgabe: id, block (oder nil, grund)
function Blocks:CreateBlock(name, frameName)
	if frameName and frameName ~= "" then
		local ok, reason = self:CanBeMember(frameName)
		if not ok then return nil, reason end
	end
	local blocks = self:GetBlocks()
	local id = FreeBlockId(blocks)
	local block = {
		enabled = true,
		position = CopyTable(DEFAULT_POSITION),
		spacingX = DEFAULT_SPACING,
		spacingY = DEFAULT_SPACING,
		members = {},
	}
	name = strtrim(name or "")
	block.name = name ~= "" and name or L["Block %d"]:format(tonumber(id:match("%d+")) or 1)
	blocks[id] = block

	local frame = frameName and GetFrame(frameName)
	if frame and frame:GetCenter() then
		local x, y = frame:GetCenter()
		local ratio = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
		block.position.x = math.floor(x * ratio - UIParent:GetWidth() / 2 + 0.5)
		block.position.y = math.floor(y * ratio - UIParent:GetHeight() / 2 + 0.5)
	end

	Notify("create", id)
	if frameName and frameName ~= "" then
		self:AddMember(id, frameName)
	else
		self:Changed()
	end
	return id, block
end

function Blocks:RenameBlock(id, name)
	local block = self:GetBlock(id)
	if not block then return end
	name = strtrim(name or "")
	if name == "" then
		name = L["Block %d"]:format(tonumber(tostring(id):match("%d+")) or 1)
	end
	if block.name == name then return end
	block.name = name
	FUI.Positions:RefreshLabel(self:GetPositionKey(id))
	Notify("rename", id)
end

-- Löscht den Block; seine Mitglieder kommen an ihre alten Plätze zurück
function Blocks:DeleteBlock(id)
	local blocks = self:GetBlocks()
	if blocks[id] == nil then return end
	blocks[id] = nil
	warnings[id] = nil
	self:Changed(true)
	Notify("delete", id)
end

-- Fügt einen Frame hinzu (neue Zelle rechts neben den belegten der ersten Zeile).
-- Steckt er schon in einem anderen Block, wird er verschoben.
-- Rückgabe: true, Name des alten Blocks (oder nil) | false, grund
function Blocks:AddMember(id, frameName)
	local block = self:GetBlock(id)
	if not block then return false end
	local ok, reason = self:CanBeMember(frameName)
	if not ok then return false, reason end

	local otherId, other, index = self:FindBlockOf(frameName)
	if otherId == id then return true end
	if other then
		table.remove(other.members, index)
	end

	-- Erste freie Spalte in Zeile 1, sonst eine neue Zeile
	local row, column = 1, 0
	local maxRow = 0
	for _, member in ipairs(block.members) do
		maxRow = math.max(maxRow, member.row)
		if member.row == 1 then column = math.max(column, member.column) end
	end
	column = column + 1
	if column > self.MAX_COLUMNS then
		row, column = math.min(maxRow + 1, self.MAX_ROWS), 1
	end

	table.insert(block.members, {
		frame = frameName, row = row, column = column, point = "CENTER", x = 0, y = 0,
	})
	self:Changed(true)
	if other then Notify("members", otherId) end
	Notify("members", id)
	return true, other and other.name
end

function Blocks:RemoveMember(id, frameName)
	local block = self:GetBlock(id)
	if not block then return end
	for index = #block.members, 1, -1 do
		if block.members[index].frame == frameName then
			table.remove(block.members, index)
		end
	end
	self:Changed(true)
	Notify("members", id)
end

-- Einstellung eines Blocks: enabled, spacingX, spacingY
function Blocks:SetBlockValue(id, key, value)
	local block = self:GetBlock(id)
	if not block then return end
	if key == "enabled" then
		block.enabled = value and true or false
		self:Changed(true)
		Notify("members", id)
	elseif key == "spacingX" or key == "spacingY" then
		block[key] = Clamp(value, 0, 100, DEFAULT_SPACING)
		self:RequestLayoutNow(id)
	end
end

-- Einstellung eines Mitglieds: row, column, point, x, y
function Blocks:SetMemberValue(id, index, key, value)
	local block = self:GetBlock(id)
	local member = block and block.members[index]
	if not member then return end
	if key == "row" then
		member.row = Clamp(value, 1, self.MAX_ROWS, member.row)
	elseif key == "column" then
		member.column = Clamp(value, 1, self.MAX_COLUMNS, member.column)
	elseif key == "point" then
		if not VALID_POINTS[value] then return end
		member.point = value
	elseif key == "x" or key == "y" then
		member[key] = Clamp(value, self.OFFSET_MIN, self.OFFSET_MAX, member[key])
	else
		return
	end
	self:RequestLayoutNow(id)
end

-- Sofort neu anordnen (Änderung aus den Optionen); im Kampf einmal Bescheid sagen
function Blocks:RequestLayoutNow(id)
	if self:IsBlockActive(id) and not self:LayoutBlock(id) then
		self:NotifyCombatDelay()
	end
end

-- --- Lebenszyklus ----------------------------------------------------------------

function Blocks:OnInitialize()
	self.db = FUI.db:RegisterNamespace("Blocks", defaults)
	FUI.db.RegisterCallback(self, "OnProfileChanged", "OnProfileChanged")
	FUI.db.RegisterCallback(self, "OnProfileCopied", "OnProfileChanged")
	FUI.db.RegisterCallback(self, "OnProfileReset", "OnProfileChanged")
end

function Blocks:OnEnable()
	for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "ADDON_LOADED" }) do
		self:RegisterEvent(event, "RequestRefresh")
	end
	for _, event in ipairs({ "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED" }) do
		-- Unbekannte Ereignisse (anderer Client-Stand) würden sonst einen Fehler werfen
		pcall(self.RegisterEvent, self, event, "RequestLayoutAll")
	end
	self:RegisterMessage(FUI.MSG_POSITION_REGISTERED, "OnPositionRegistered")
	self:RegisterMessage(FUI.MSG_PROFILE_APPLIED, "OnProfileChanged")
	self:Refresh()
	Notify("all", nil)
end

function Blocks:OnDisable()
	-- Refresh gibt bei ausgeschaltetem Modul alles frei und versteckt die Blöcke
	-- (im Kampf mit geschützten Frames erst danach)
	self:Refresh()
	Notify("all", nil)
end

-- Später angemeldetes eigenes Element (z. B. Modul erst jetzt eingeschaltet)
function Blocks:OnPositionRegistered(_, key)
	if type(key) == "string" and key:sub(1, #self.POSITION_PREFIX) == self.POSITION_PREFIX then return end
	self:RequestRefresh()
end

-- Profilwechsel, kopiertes oder zurückgesetztes Profil, angewendetes Addon-Profil:
-- alles freigeben und neu aufbauen
function Blocks:OnProfileChanged()
	if not self.db then return end
	if RefreshBlocked(nil) then
		pendingRefresh = true
		self.releaseAllPending = true
		self:WaitForCombatEnd()
	else
		self:ReleaseAll()
		self:Refresh()
	end
	Notify("all", nil)
end
