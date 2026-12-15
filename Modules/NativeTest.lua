local _, PK = ...

-- TEST ONLY (branch native-auras, never released): buffs drawn by the game
-- itself, next to the Seal Tracker's guesses.
--
-- In combat Forever hides your buffs from addons, but Blizzard's aura
-- container (CustomAuraContainerTemplate, Blizzard_AuraContainer) shows them:
-- the addon says "draw buff X of unit Y with this texture, this text, this
-- swipe" and the game fills them in. The addon can't read the result, so
-- this module takes a few screenshots in Ret fights and logs our guess at
-- that moment, to compare the two afterwards.
--
-- Everything is set up in initializeFrame: the game's buttons refuse addon
-- code while auras are secret (combat, PvP matches).

local Compat = PK.Compat
local AS = PK.AuraService
local T = {}
PK.NativeTest = T

local SIZE, GAP = 30, 10
local SHOTS_MAX = 12
local SHOT_TIMES = { 7, 14 } -- seconds into a fight
local LOG_MAX = 60

local function log(event, fields)
	local db = PK.db
	if not db then
		return
	end
	db.nativeLog = db.nativeLog or {}
	local row = { t = time(), event = event }
	for k, v in pairs(fields or {}) do
		row[k] = v
	end
	table.insert(db.nativeLog, row)
	while #db.nativeLog > LOG_MAX do
		table.remove(db.nativeLog, 1)
	end
end

-- Spell IDs ---------------------------------------------------------------------

-- The container matches by spell ID only. Collects every ID in a range whose
-- name matches, plus the known ones.
local function idsByName(known, from, to, pattern)
	local ids, found = {}, {}
	for _, id in ipairs(known) do
		ids[id] = true
	end
	for id = from, to do
		local name = Compat.GetSpellName(id)
		if type(name) == "string" and not Compat.IsSecret(name) and name:find(pattern) then
			ids[id] = true
			found[#found + 1] = id .. "=" .. name
		end
	end
	return ids, table.concat(found, ", ")
end

-- What to show: { key, label, ids, borderAt, glowAt }.
local function slots()
	local echo, echoFound = idsByName({ 1311703, 1311704 }, 1311500, 1311900, "^Echo of ")
	local veng, vengFound = idsByName({ 20050 }, 20049, 20060, "^Vengeance$")
	log("ids", { echo = echoFound, vengeance = vengFound })
	return {
		{ key = "echo", label = "Echo", ids = echo, borderAt = 2, glowAt = 3 },
		{ key = "vengeance", label = "Veng", ids = veng, glowAt = 5 },
		{ key = "seal", label = "Seal", ids = AS.IdsForCategory("seal") },
	}
end

-- Building ------------------------------------------------------------------------

-- A frame around the icon that the game shows from `minStacks` stacks on: an
-- invisible stack bar with our border textures on it.
local function stackEdge(button, minStacks, size, alpha)
	local f = CreateFrame("StatusBar", nil, button)
	f:SetPoint("TOPLEFT", -size, size)
	f:SetPoint("BOTTOMRIGHT", size, -size)
	f:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
	f:SetStatusBarColor(0, 0, 0, 0)
	local r, g, b = PK.Theme.RGBA("holy")
	local function line(p1, p2, w, h)
		local t = f:CreateTexture(nil, "OVERLAY")
		t:SetColorTexture(r, g, b, alpha)
		t:SetPoint(p1)
		t:SetPoint(p2)
		if w then
			t:SetWidth(w)
		else
			t:SetHeight(h)
		end
	end
	line("TOPLEFT", "TOPRIGHT", nil, size)
	line("BOTTOMLEFT", "BOTTOMRIGHT", nil, size)
	line("TOPLEFT", "BOTTOMLEFT", size)
	line("TOPRIGHT", "BOTTOMRIGHT", size)
	button:SetApplicationBar(f, { minApplications = minStacks, maxApplications = minStacks + 1 })
end

-- Runs one setup step; a failure is logged and the rest still happens.
local function step(slot, name, fn)
	local ok, err = pcall(fn)
	if not ok then
		T.failed = (T.failed or 0) + 1
		log("stepFailed", { slot = slot.key, step = name, err = tostring(err):sub(1, 300) })
	end
end

local function initButton(slot, index, container, button)
	step(slot, "place", function()
		button:SetSize(SIZE, SIZE)
		button:SetPoint("TOPLEFT", container, "TOPLEFT", (index - 1) * (SIZE + GAP), 0)
		button:EnableMouse(false)
	end)
	step(slot, "icon", function()
		local icon = button:CreateTexture(nil, "ARTWORK")
		icon:SetAllPoints()
		icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		button:SetIcon(icon)
	end)
	step(slot, "swipe", function()
		local cd = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
		cd:SetAllPoints()
		cd:SetDrawEdge(false)
		cd:SetReverse(true)
		cd:SetHideCountdownNumbers(true)
		button:SetDurationCooldown(cd)
	end)
	-- Numbers sit on a layer above the swipe.
	local top = CreateFrame("Frame", nil, button)
	top:SetAllPoints()
	top:SetFrameLevel((button:GetFrameLevel() or 1) + 5)
	step(slot, "stacks", function()
		local fs = PK.Theme.Text(top, "", 16, "text", "OVERLAY", "OUTLINE")
		fs:SetPoint("CENTER", 0, 1)
		button:SetApplicationCount(fs)
	end)
	step(slot, "timer", function()
		local fs = PK.Theme.Text(top, "", "small", "text", "OVERLAY", "OUTLINE")
		fs:SetPoint("TOP", button, "BOTTOM", 0, -1)
		button:SetDurationText(fs)
	end)
	-- The game keeps one stack bar per button: the highest look wins a slot.
	-- Echo tests the thin border (2+), Vengeance the thick one (5).
	step(slot, "stackEdge", function()
		if slot.borderAt then
			stackEdge(button, slot.borderAt, 2, 1)
		elseif slot.glowAt then
			stackEdge(button, slot.glowAt, 4, 0.8)
		end
	end)
	T.inits = (T.inits or 0) + 1
end

function T:Build()
	if self.container or self.gaveUp then
		return
	end
	-- Not while buffs are hidden: the game would refuse the setup.
	if Compat.InCombat() or Compat.AurasAreSecret() then
		return
	end
	local ok, err = pcall(function()
		local anchor = PK.Frames:GetAnchor("SealTracker")
		local c = CreateFrame("AuraContainer", nil, anchor, "CustomAuraContainerTemplate")
		local list = slots()
		c:SetSize(#list * (SIZE + GAP), SIZE)
		c:SetPoint("BOTTOMLEFT", anchor, "TOPRIGHT", 6, 34)
		c:SetUnit("player")
		for i, slot in ipairs(list) do
			c:AddAuraSlot(slot.key, "HELPFUL", {
				candidateFilters = { includeSpellIDs = slot.ids },
				initializeFrame = function(button)
					initButton(slot, i, c, button)
				end,
			})
		end
		self.container = c
		-- Plain labels, on a frame of our own.
		local labels = CreateFrame("Frame", nil, anchor)
		labels:SetSize(1, 1)
		labels:SetPoint("BOTTOMLEFT", anchor, "TOPRIGHT", 6, 34 + SIZE)
		for i, slot in ipairs(list) do
			local fs = PK.Theme.Text(labels, slot.label, "small", "dim", "OVERLAY", "OUTLINE")
			fs:SetPoint("BOTTOMLEFT", (i - 1) * (SIZE + GAP), 3)
		end
		local head = PK.Theme.Text(labels, "GAME", "small", "ok", "OVERLAY", "OUTLINE")
		head:SetPoint("BOTTOMRIGHT", -4, 3 - SIZE / 2 - 6)
		self.labels = labels
	end)
	if not ok then
		self.gaveUp = true
	end
	log("build", { ok = ok, err = not ok and tostring(err):sub(1, 400) or nil, buttons = self.inits or 0,
		failedSteps = self.failed or 0, version = PK.version })
	PK:Print(ok and (self.failed and "game-drawn buffs: built with problems (logged)." or "game-drawn buffs: ready.")
		or "game-drawn buffs: couldn't be built (logged).")
end

-- Screenshots in Ret fights ---------------------------------------------------------

local function guessNow()
	local echo, v = AS:GetEcho(), AS:GetProc("VENGEANCE")
	local seal = AS:GetSeal()
	local function left(a)
		local s = a and AS:Remaining(a)
		return s and s ~= math.huge and math.floor(s * 10 + 0.5) / 10 or nil
	end
	return {
		echo = echo and (echo.stacks or 1) or 0, echoLeft = left(echo),
		veng = v and (v.stacks or 1) or 0, vengLeft = left(v),
		seal = seal and seal.name or "none", sealLeft = left(seal),
	}
end

local fight = 0
function T:Shoot(n, at)
	local db = PK.db
	db.nativeShots = db.nativeShots or 0
	if n ~= fight or not Compat.InCombat() or not _G.Screenshot or db.nativeShots >= SHOTS_MAX then
		return
	end
	db.nativeShots = db.nativeShots + 1
	local row = guessNow()
	row.shot, row.at, row.clock = db.nativeShots, at, date and date("%H:%M:%S") or nil
	local ok = pcall(_G.Screenshot)
	row.ok = ok
	log("shot", row)
end

PK:RegisterEvent("PLAYER_REGEN_DISABLED", T, function()
	fight = fight + 1
	if not (T.container and PK.SpecProfile:GetSpec() == "ret") then
		return
	end
	local n = fight
	for _, at in ipairs(SHOT_TIMES) do
		C_Timer.After(at, function()
			T:Shoot(n, at)
		end)
	end
end)

PK:RegisterEvent("PLAYER_REGEN_ENABLED", T, function()
	fight = fight + 1
	T:Build() -- if it couldn't be built at login
end)

-- After the spellbook is read (the Seal IDs come from it).
PK:On("PK_SPELLS_UPDATED", T, function()
	T:Build()
end)
