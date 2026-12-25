local _, PK = ...

-- Buffs drawn by the game itself, exact even in combat.
--
-- Forever hides your buffs from addons in combat, but Blizzard's aura
-- container (CustomAuraContainerTemplate, Blizzard_AuraContainer) shows them:
-- the addon says which spell IDs to show and hands over a texture, a text, a
-- swipe or a bar, and the game fills them in (confirmed 2026-12-15: real Echo
-- and Vengeance stacks in combat). What it shows can't be read back, so
-- sounds and warnings still go by AuraService.
--
--  * GA:IDs(key)       spell IDs for a buff. The container only matches IDs,
--                      and a buff's ID can differ from the spellbook's (Seal
--                      of Command), so IDs are also collected by name: once
--                      per game build, and from every buff that can be read.
--  * GA:Create(parent, level, slots)  a container with one slot per buff.
--
-- The game locks its buttons while buffs are hidden (combat, PvP matches):
-- all changes go through GA:WhenOpen.

local Compat = PK.Compat
local AS = PK.AuraService
local GA = {}
PK.GameAuras = GA

-- IDs known from the game. Echo: one per Seal (Fury, Command, Righteousness,
-- Justice, Light, Wisdom).
local KNOWN = {
	ECHO = { 1311701, 1311703, 1311704, 1311705, 1328198, 1328206 },
	VENGEANCE = { 20050 },
	-- The talent, then the buff as read in game (2026-12-15).
	INFUSION_OF_LIGHT = { 426065, 437063 },
	HOLY_SHIELD = { 20925 },
	SEAL = {},
	-- Every rank, normal and Greater (shown on group members in PvP matches).
	BLESSING_MIGHT = { 19740, 19834, 19835, 19836, 19837, 19838, 25291, 25782, 25916 },
	BLESSING_WISDOM = { 19742, 19850, 19852, 19853, 19854, 25290, 25894, 25918 },
	BLESSING_KINGS = { 20217, 25898 },
	BLESSING_LIGHT = { 19977, 19978, 19979 },
	BLESSING_SALVATION = { 1038 },
}
-- Buffs whose IDs were checked in game: the guess is hidden for these even
-- before one has been read. The others first have to be seen once.
local CHECKED = { ECHO = true, VENGEANCE = true }

-- Spell ID ranges worth searching by name (Paladin spells and Forever's own).
local RANGES = { { 19000, 33000 }, { 425000, 440000 }, { 1300000, 1335000 } }
-- Spell name calls can be slow on this client: at most this many
-- milliseconds (or IDs, without a clock) per frame.
-- Raise when a key is added to KNOWN: searches again on this game build.
local SEARCH_VERSION = 3
local MS_PER_STEP, IDS_PER_STEP = 2, 1500

-- Changes while the game allows them --------------------------------------------------

local waiting, order = {}, {}

function GA:IsOpen()
	return not Compat.InCombat() and not Compat.AurasAreSecret()
end

-- Runs fn now, or (latest per key) once buffs are readable again.
function GA:WhenOpen(key, fn)
	if self:IsOpen() then
		fn()
		return
	end
	if not waiting[key] then
		order[#order + 1] = key
	end
	waiting[key] = fn
end

local function runWaiting()
	if #order == 0 or not GA:IsOpen() then
		return
	end
	local fns, keys = waiting, order
	waiting, order = {}, {}
	for _, key in ipairs(keys) do
		PK.SafeCall(fns[key])
	end
end

-- Spell IDs -----------------------------------------------------------------------------

local ids -- [key] = { [id] = true }
local watchers = {} -- fn(key) when a buff got a new ID

local function store()
	local db = PK.db
	if not db then
		return nil
	end
	local build = select(2, GetBuildInfo())
	local saved = db.auraIds
	if type(saved) ~= "table" or saved.locale ~= PK.LOCALE then
		saved = { locale = PK.LOCALE, ids = {}, seen = {} }
		db.auraIds = saved
	end
	if saved.build ~= build then
		saved.build, saved.searched = build, nil -- IDs stay; search again
	end
	return saved
end

-- Names (lower case, in the client's language) -> key.
local nameCache
PK:On("PK_SPELLS_UPDATED", "GameAuras.names", function()
	nameCache = nil
end)
local function wantedNames()
	if nameCache then
		return nameCache
	end
	local names, complete = {}, true
	local function add(name, key)
		if type(name) == "string" and name ~= "" and not Compat.IsSecret(name) then
			names[name:lower()] = key
		else
			complete = false -- spell data loads late: ask again next time
		end
	end
	for key, list in pairs(KNOWN) do
		for _, id in ipairs(list) do
			add(Compat.GetSpellName(id), key)
		end
	end
	for _, entry in ipairs(PK.Spells.list) do
		if entry.category == "seal" then
			for _, id in ipairs(entry.ids or {}) do
				add(Compat.GetSpellName(id), "SEAL")
			end
			local r = PK.SpellRegistry:Get(entry.key)
			if r and r.name then
				add(r.name, "SEAL")
			end
		end
	end
	nameCache = complete and names or nil
	return names
end

local function load()
	if ids then
		return
	end
	ids = {}
	local saved = store()
	for key, list in pairs(KNOWN) do
		ids[key] = {}
		for _, id in ipairs(list) do
			ids[key][id] = true
		end
		for id in pairs(saved and saved.ids[key] or {}) do
			ids[key][id] = true
		end
	end
end

local function addId(key, id)
	load()
	if ids[key][id] then
		return false
	end
	ids[key][id] = true
	local saved = store()
	if saved then
		saved.ids[key] = saved.ids[key] or {}
		saved.ids[key][id] = true
	end
	return true
end

local function notify(changed)
	for key in pairs(changed) do
		for _, fn in ipairs(watchers) do
			fn(key)
		end
	end
end

-- key: a KNOWN key, or a fixed set of IDs (returned as it is).
function GA:IDs(key)
	if type(key) == "table" then
		return key
	end
	load()
	local out = {}
	for id in pairs(ids[key]) do
		out[id] = true
	end
	if key == "SEAL" then
		for id in pairs(AS.IdsForCategory("seal")) do
			out[id] = true
		end
	end
	return out
end

-- May our own guess be hidden for this buff? Only once its ID is certain.
function GA:IsCertain(key)
	local saved = store()
	return CHECKED[key] == true or (saved ~= nil and saved.seen[key] == true)
end

-- Every buff that can be read teaches its exact ID.
function GA:Learn()
	if AS.frozen then
		return
	end
	local names, changed = wantedNames(), {}
	local saved = store()
	for _, a in ipairs(AS.auras) do
		local key = names[a.name:lower()]
		if key and not a.predicted then
			if addId(key, a.spellID) then
				changed[key] = true
			end
			if saved and not saved.seen[key] then
				saved.seen[key] = true
				changed[key] = true
			end
		end
	end
	notify(changed)
end

-- Looks up every ID in RANGES by name, a few per frame. Once per game build.
function GA:Search()
	local saved = store()
	if self.searching or not saved or saved.searched == SEARCH_VERSION then
		return
	end
	self.searching = true
	local names, changed = wantedNames(), {}
	local range, id = 1, RANGES[1][1]
	local function chunk()
		if Compat.InCombat() then
			C_Timer.After(3, chunk)
			return
		end
		local clock = _G.debugprofilestop
		local started = clock and clock()
		for n = 1, IDS_PER_STEP do
			if started and n % 10 == 0 and clock() - started > MS_PER_STEP then
				break
			end
			if id > RANGES[range][2] then
				range = range + 1
				if not RANGES[range] then
					self.searching = nil
					saved.searched = SEARCH_VERSION
					notify(changed)
					return
				end
				id = RANGES[range][1]
			end
			local name = Compat.GetSpellName(id)
			local key = type(name) == "string" and not Compat.IsSecret(name) and names[name:lower()]
			if key and addId(key, id) then
				changed[key] = true
			end
			id = id + 1
		end
		C_Timer.After(0, chunk)
	end
	chunk()
end

-- The display ------------------------------------------------------------------------------

local WHITE = "Interface\\Buttons\\WHITE8X8"

-- Four lines around a frame. (Plain textures: the game's buttons don't run
-- addon scripts, which the shared border helper relies on.)
local function lines(frame, size, r, g, b, a)
	local function line(p1, p2, horizontal)
		local t = frame:CreateTexture(nil, "OVERLAY")
		t:SetTexture(WHITE)
		t:SetVertexColor(r, g, b, a or 1)
		t:SetPoint(p1)
		t:SetPoint(p2)
		if horizontal then
			t:SetHeight(size)
		else
			t:SetWidth(size)
		end
	end
	line("TOPLEFT", "TOPRIGHT", true)
	line("BOTTOMLEFT", "BOTTOMRIGHT", true)
	line("TOPLEFT", "BOTTOMLEFT")
	line("TOPRIGHT", "BOTTOMRIGHT")
end

local function addIcon(button, host)
	local back = host:CreateTexture(nil, "BACKGROUND")
	back:SetTexture(WHITE)
	back:SetVertexColor(0, 0, 0, 1)
	back:SetAllPoints()
	local icon = host:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", 1, -1)
	icon:SetPoint("BOTTOMRIGHT", -1, 1)
	icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	button:SetIcon(icon)
end

-- A gold frame the game shows from `min` stacks on: an invisible stack bar
-- with our lines on it. One per button, so each look gets its own slot.
local function addStackFrame(button, min, size)
	local f = CreateFrame("StatusBar", nil, button)
	f:SetPoint("TOPLEFT", -size, size)
	f:SetPoint("BOTTOMRIGHT", size, -size)
	f:SetStatusBarTexture(WHITE)
	f:SetStatusBarColor(0, 0, 0, 0)
	local r, g, b = PK.Theme.RGBA("holy")
	lines(f, size, r, g, b)
	button:SetApplicationBar(f, { minApplications = min, maxApplications = min + 1 })
end

-- Kinds of slot: how the game's button is dressed.
local DRESS = {}

-- Icon with swipe, stack count and seconds. slot: size, label, frameAt
-- (thin gold frame from that many stacks), always (gold frame whenever up).
function DRESS.icon(button, slot)
	button:SetSize(slot.size, slot.size)
	addIcon(button, button)
	local cd = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
	cd:SetPoint("TOPLEFT", 1, -1)
	cd:SetPoint("BOTTOMRIGHT", -1, 1)
	cd:SetDrawEdge(false)
	cd:SetReverse(true)
	cd:SetHideCountdownNumbers(true)
	button:SetDurationCooldown(cd)
	local top = CreateFrame("Frame", nil, button)
	top:SetAllPoints()
	top:SetFrameLevel((button:GetFrameLevel() or 1) + 5)
	local stacks = PK.Theme.Text(top, "", 16, "text", "OVERLAY", "OUTLINE")
	stacks:SetPoint("CENTER", 0, 1)
	button:SetApplicationCount(stacks)
	local left = PK.Theme.Text(top, "", "small", "text", "OVERLAY", "OUTLINE")
	left:SetPoint("TOP", button, "BOTTOM", 0, -2)
	button:SetDurationText(left)
	if slot.label then
		local label = PK.Theme.Text(top, slot.label, "small", "gold", "OVERLAY")
		label:SetPoint("BOTTOM", button, "TOP", 0, 3)
	end
	if slot.always then
		local r, g, b = PK.Theme.RGBA("holy")
		local edge = CreateFrame("Frame", nil, button)
		edge:SetPoint("TOPLEFT", -3, 3)
		edge:SetPoint("BOTTOMRIGHT", 3, -3)
		lines(edge, 3, r, g, b)
	elseif slot.frameAt then
		addStackFrame(button, slot.frameAt, 2)
	end
end

-- Only a thick gold frame, from slot.frameAt stacks (laid over an icon slot).
function DRESS.frame(button, slot)
	button:SetSize(slot.size, slot.size)
	addStackFrame(button, slot.frameAt, 4)
end

-- Can the game glide a bar to its new value?
function GA:CanGlide()
	return Enum and Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.ExponentialEaseOut ~= nil or false
end

-- A spell icon in the middle of the crest's emblem (a picture of
-- `size`), cut to its shape. at: its size and height, as parts of the picture.
-- The caller sets the icon.
function GA.AddCutIcon(host, size, shape, at)
	local t = host:CreateTexture(nil, "ARTWORK", nil, 1)
	t:SetSize(size * at[1], size * at[1])
	t:SetPoint("CENTER", 0, size * at[2])
	t:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	local mask = host:CreateMaskTexture()
	mask:SetTexture(shape, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	mask:SetSize(size, size)
	mask:SetPoint("CENTER")
	t:AddMaskTexture(mask)
	return t
end

-- An invisible bar that fills by 1/slot.full per stack.
-- The game glides it there by the real stacks, so a picture hung on its moving
-- end (slot.glide of a symbol) moves without anyone counting. slot.from: the
-- side it fills from, "TOP", "LEFT" or "RIGHT".
local OPPOSITE = { TOP = "BOTTOM", LEFT = "RIGHT", RIGHT = "LEFT" }
function DRESS.glide(button, slot)
	button:SetSize(slot.size, slot.height)
	local bar = CreateFrame("StatusBar", nil, button)
	bar:SetAllPoints()
	bar:SetOrientation(slot.from == "TOP" and "VERTICAL" or "HORIZONTAL")
	bar:SetReverseFill(slot.from ~= "LEFT")
	bar:SetStatusBarTexture(WHITE)
	bar:SetStatusBarColor(0, 0, 0, 0)
	slot.fill, slot.fillEnd = bar:GetStatusBarTexture(), OPPOSITE[slot.from]
	button:SetApplicationBar(bar, { maxApplications = slot.full,
		interpolation = Enum.StatusBarInterpolation.ExponentialEaseOut })
end

-- slot.stamp: comes down from close up whenever the game shows the buff. The
-- game plays it (12.1.5's "shown" trigger); without that it just appears.
local function addStamp(button, slot)
	local ok, err = pcall(function()
		local ag = button:CreateAnimationGroup()
		local fade, scale = ag:CreateAnimation("Alpha"), ag:CreateAnimation("Scale")
		fade:SetFromAlpha(0)
		fade:SetToAlpha(1)
		fade:SetDuration(0.2)
		scale:SetOrigin("CENTER", 0, 0)
		scale:SetScaleFrom(1.55, 1.55)
		scale:SetScaleTo(1, 1)
		scale:SetDuration(0.3)
		scale:SetSmoothing("OUT")
		button:AddAuraShownAnimation(ag) -- last: it belongs to the game from here on
	end)
	slot.stamped = ok or tostring(err)
end

-- slot.icon: a spell icon on it, cut to the shape of slot.mask.
-- slot.tint colors it, slot.cover is a second picture over it, in its own colors.
-- One picture (slot.texture) or word (slot.text, slot.color), from slot.frameAt stacks or, without it,
-- whenever the buff is up.
function DRESS.symbol(button, slot)
	button:SetSize(slot.size, slot.height or slot.size)
	local host = button
	if slot.frameAt then
		host = CreateFrame("StatusBar", nil, button)
		host:SetAllPoints()
		host:SetStatusBarTexture(WHITE)
		host:SetStatusBarColor(0, 0, 0, 0)
	end
	if slot.text then
		PK.Theme.Text(host, slot.text, "title", slot.color, "OVERLAY", "OUTLINE"):SetPoint("CENTER")
	else
		local t = host:CreateTexture(nil, "ARTWORK")
		t:SetTexture(slot.texture)
		if slot.glide then
			-- slot.half: only that half of the picture, its inner edge on the bar's end
			local half = slot.half
			t:SetSize(half and slot.size / 2 or slot.size, slot.height or slot.size)
			t:SetPoint(half and OPPOSITE[half] or "CENTER", slot.glide.fill, slot.glide.fillEnd)
			if half then
				t:SetTexCoord(half == "LEFT" and 0 or 0.5, half == "LEFT" and 0.5 or 1, 0, 1)
			end
		else
			t:SetAllPoints()
		end
		if slot.tint then
			t:SetVertexColor(unpack(slot.tint))
		end
		if slot.icon then
			GA.AddCutIcon(host, slot.size, slot.mask, slot.iconAt):SetTexture(slot.icon)
		end
		if slot.cover then
			local cover = host:CreateTexture(nil, "ARTWORK", nil, 2)
			cover:SetTexture(slot.cover)
			cover:SetAllPoints()
		end
		if slot.add then
			t:SetBlendMode("ADD") -- light, for glows
		end
	end
	if slot.stamp then
		addStamp(button, slot)
	end
	if slot.frameAt then
		button:SetApplicationBar(host, { minApplications = slot.frameAt, maxApplications = slot.frameAt + 1 })
	end
end

-- A small icon with the time left next to it. slot.rightOf: region it sits
-- next to for good (it follows that region's size even while locked).
function DRESS.time(button, slot)
	button:SetSize(slot.size, slot.size)
	addIcon(button, button)
	local left = PK.Theme.Text(button, "", "small", "text", "OVERLAY", "OUTLINE")
	left:SetPoint("LEFT", button, "RIGHT", 3, 0)
	button:SetDurationText(left)
	if slot.rightOf then
		button:SetPoint("LEFT", slot.rightOf, "RIGHT", 6, 0)
	end
end

-- Icon plus a draining bar with the seconds left. Covers what is under it.
function DRESS.bar(button, slot)
	local host = CreateFrame("Frame", nil, button)
	host:SetPoint("LEFT")
	addIcon(button, host)
	local bar = CreateFrame("StatusBar", nil, button)
	bar:SetPoint("LEFT", host, "RIGHT", 4, 0)
	bar:SetStatusBarTexture(PK.NC:BarTexture())
	bar:SetStatusBarColor(PK.Theme.RGBA("holy"))
	local back = bar:CreateTexture(nil, "BACKGROUND")
	back:SetTexture(WHITE)
	back:SetVertexColor(0.08, 0.08, 0.1, 1)
	back:SetAllPoints()
	lines(bar, 1, 0, 0, 0)
	local dir = Enum and Enum.StatusBarTimerDirection and Enum.StatusBarTimerDirection.RemainingTime
	button:SetDurationBar(bar, dir and { direction = dir } or {})
	local text = PK.Theme.Text(bar, "", "small", "text", "OVERLAY")
	text:SetPoint("RIGHT", bar, "RIGHT", -3, 0)
	button:SetDurationText(text)
	slot.host, slot.bar = host, bar
end

local Display = {}
Display.__index = Display

-- slots: list of { key = unique name, ids = GA key, kind = "icon" | "frame" |
-- "bar", ... }. Returns a display, or nil if the game refused.
function GA:Create(parent, level, slots)
	local display = setmetatable({ slots = {}, parent = parent }, Display)
	local failure
	local ok, err = pcall(function()
		local c = CreateFrame("AuraContainer", nil, parent, "CustomAuraContainerTemplate")
		display.container = c
		c:SetPoint("TOPLEFT", parent, "TOPLEFT")
		c:SetSize(1, 1)
		c:SetFrameLevel((parent:GetFrameLevel() or 1) + level)
		c:SetUnit("player")
		for _, slot in ipairs(slots) do
			display.slots[slot.key] = slot
			c:AddAuraSlot(slot.key, "HELPFUL", {
				candidateFilters = { includeSpellIDs = self:IDs(slot.ids) },
				initializeFrame = function(button)
					slot.button = button
					local fine, why = pcall(function()
						button:EnableMouse(false)
						DRESS[slot.kind](button, slot)
					end)
					if not fine then
						failure = slot.key .. ": " .. tostring(why)
					end
				end,
			})
			if not slot.button then
				failure = failure or (slot.key .. ": not initialized")
			end
		end
	end)
	if not ok then
		failure = tostring(err)
	end
	if failure then
		self.failure = failure:sub(1, 300)
		PK:Debug("GameAuras: %s", self.failure)
		if display.container then
			pcall(display.container.Hide, display.container)
		end
		return nil
	end
	watchers[#watchers + 1] = function(key)
		display:UpdateIDs(key)
	end
	return display
end

-- Shows one slot (nil: none) for a group member. The container itself isn't
-- locked while buffs are hidden, only its buttons, so this also works in
-- combat and PvP matches. `who` tells raid slots that changed owner apart.
-- False if the game refused.
function Display:Watch(unit, name, who)
	if self.watched and self.watching == name and (not name or (self.unit == unit and self.who == who)) then
		return true
	end
	local ok, err = pcall(function()
		if unit and self.unit ~= unit then
			self.container:SetUnit(unit)
			self.unit = unit
		elseif unit and self.who ~= who then
			self.container:UpdateAllAuras() -- same raid slot, someone else in it
		end
		self.who = who
		for key, slot in pairs(self.slots) do
			local on = key == name
			if slot.enabled ~= on then
				self.container:SetAuraSlotEnabled(key, on)
				slot.enabled = on
			end
		end
		self.watched, self.watching = true, name
	end)
	if not ok then
		GA.failure = ("watch: " .. tostring(err)):sub(1, 300)
		self.watched = nil
	end
	return ok
end

function Display:UpdateIDs(key)
	GA:WhenOpen("ids:" .. key .. tostring(self), function()
		for name, slot in pairs(self.slots) do
			if slot.ids == key then
				self.container:SetAuraSlotCandidateFilters(name, { includeSpellIDs = GA:IDs(key) })
			end
		end
	end)
end

-- Shows or hides a slot and puts it at x, y from `region`'s center-left.
-- Call through GA:WhenOpen.
function Display:Place(name, enabled, region, x, y)
	local slot = self.slots[name]
	if slot.enabled ~= enabled then
		slot.enabled = enabled
		self.container:SetAuraSlotEnabled(name, enabled)
	end
	if enabled then
		slot.button:ClearAllPoints()
		slot.button:SetPoint("LEFT", region, "LEFT", x or 0, y or 0)
	end
end

PK:On("PK_AURAS_UPDATED", GA, function()
	GA:Learn()
	runWaiting()
end)
PK:RegisterEvent("PLAYER_REGEN_ENABLED", GA, runWaiting)
PK:On("PK_READY", GA, function()
	C_Timer.After(8, function()
		GA:Search()
	end)
end)
