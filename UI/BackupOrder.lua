local _, PK = ...

-- Which Blessing to give when another paladin already gave yours: one row per
-- class, its Blessings in the order they are tried (left first). Opened from
-- the Blessings settings. Saved in profile.blessing.backupOrder, only for
-- classes you changed; the others follow B.PRIORITY.

local B = PK.Blessings
local Theme = PK.Theme
local L = PK.L
local BO = { cells = {} }
PK.BackupOrder = BO

local CELL, GAP, NAME_WIDTH, TOP = 28, 6, 110, -92
local window

local function indexOf(list, key)
	for i, k in ipairs(list) do
		if k == key then
			return i
		end
	end
	return nil
end

local function order(class)
	return B.BackupOrder(PK.profile.blessing.backupOrder, class)
end

local function onClick(cell, button)
	local list = order(cell.class)
	local i = indexOf(list, cell.key)
	if not i then
		list[#list + 1] = cell.key
	elseif button == "RightButton" then
		table.remove(list, i)
	elseif i > 1 then
		list[i], list[i - 1] = list[i - 1], list[i]
	end
	if type(PK.profile.blessing.backupOrder) ~= "table" then
		PK.profile.blessing.backupOrder = {}
	end
	PK.profile.blessing.backupOrder[cell.class] = list
	PK:Fire("PK_SETTINGS_CHANGED")
end

local function makeCell(class, x, y)
	local cell = CreateFrame("Button", nil, window)
	cell:SetSize(CELL, CELL)
	cell:SetPoint("TOPLEFT", x, y)
	Theme.StyleFrame(cell, { bg = "bgAlt" })
	cell.icon = cell:CreateTexture(nil, "ARTWORK")
	cell.icon:SetAllPoints()
	Theme.StyleIcon(cell.icon)
	cell.class = class
	cell:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	cell:SetScript("OnClick", onClick)
	cell:SetScript("OnEnter", function(self)
		if GameTooltip then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:AddLine(Theme.Color("gold", PK.BlessingGrid.SpellName(self.key)))
			GameTooltip:AddLine(self.used and L["Click: try it earlier. Right-click: leave it out."]
				or L["Left out. Click to use it."], 0.8, 0.8, 0.8, true)
			GameTooltip:Show()
		end
	end)
	cell:SetScript("OnLeave", function()
		if GameTooltip then
			GameTooltip:Hide()
		end
	end)
	BO.cells[#BO.cells + 1] = cell
end

local function build()
	local pad = PK.NC.style.pad
	local width = pad * 2 + math.max(NAME_WIDTH + #B.ASSIGNABLE * (CELL + GAP), 340)
	window = Theme.CreateWindow("NyteLytePaladinToolkitBackupOrder", L["Backup order"], width,
		-TOP + #B.CLASSES * (CELL + GAP) + 50, Theme.ICON_BLESSING)
	window:SetFrameStrata("FULLSCREEN_DIALOG") -- above the settings it is opened from
	local note = Theme.Text(window, L["When another paladin already gave your Blessing, the first one here that you know and nobody else gave is used."],
		"small", "dim")
	note:SetPoint("TOPLEFT", pad, -44)
	note:SetWidth(width - pad * 2)
	note:SetJustifyH("LEFT")
	for row, class in ipairs(B.CLASSES) do
		local y = TOP - (row - 1) * (CELL + GAP)
		local name = Theme.Text(window, PK.BlessingGrid.CLASS_NAMES[class], nil, "text")
		name:SetPoint("TOPLEFT", pad, y - 8)
		for i = 1, #B.ASSIGNABLE do
			makeCell(class, pad + NAME_WIDTH + (i - 1) * (CELL + GAP), y)
		end
	end
	BO.reset = Theme.Button(window, L["Built-in order"], 160, function()
		PK.profile.blessing.backupOrder = {}
		PK:Fire("PK_SETTINGS_CHANGED")
	end)
	BO.reset:SetPoint("BOTTOMLEFT", pad, 14)
end

-- Each row: the ones in use in order, then the ones left out, dimmed.
local function refresh()
	if not window or not window:IsShown() then
		return
	end
	for row, class in ipairs(B.CLASSES) do
		local list = order(class)
		local used = #list
		for _, key in ipairs(B.ASSIGNABLE) do
			if not indexOf(list, key) then
				list[#list + 1] = key
			end
		end
		for i, key in ipairs(list) do
			local cell = BO.cells[(row - 1) * #B.ASSIGNABLE + i]
			cell.key, cell.used = key, i <= used
			cell.icon:SetTexture(PK.BlessingGrid.SpellIcon(key) or 134400)
			cell.icon:SetDesaturated(not cell.used)
			cell:SetAlpha(cell.used and 1 or 0.35)
		end
	end
end

function BO:Toggle()
	if not window then
		build()
	end
	window:SetShown(not window:IsShown())
	refresh()
end

PK:On("PK_SETTINGS_CHANGED", BO, refresh)
PK:On("PK_PROFILE_CHANGED", BO, refresh)
PK:On("PK_SPELLS_UPDATED", BO, refresh)
