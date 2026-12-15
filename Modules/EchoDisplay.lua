local _, PK = ...

-- Unsealed Wrath's Echo stacks (Ret), in a movable frame of their own. Part
-- of the Seal Tracker module (it switches this on, off and updates it).
-- Two looks (option echoLook):
--   "suns"  three suns in rising steps, bottom left to top right, that light
--           up with each stack and glow together at three; the Seal the Echo
--           holds and the seconds left sit under the steps.
--   "icon"  the game's Echo icon with the stack count, a gold frame from two
--           stacks and a glow at three.
-- The game draws both (UI/GameAuras.lua), exact in combat. Our own guess
-- draws the same looks when the game's version isn't available.
-- It only shows state; it never suggests when to twist.

local AS = PK.AuraService
local Frames = PK.Frames
local E = {}
PK.EchoDisplay = E

local MEDIA = "Interface\\AddOns\\NyteLytePaladinToolkit\\Media\\Echo"
local MAX = 3
-- The sun picture has room for its halo: 44 wide for a sun of about 28.
local SUN, SIZE = 44, 28
local STEP_X, STEP_Y = 24, 15
local WIDTH, HEIGHT = STEP_X * (MAX - 1) + SIZE, STEP_Y * (MAX - 1) + SIZE
local ICON = 30
local SUNS_GLOW_W, SUNS_GLOW_H, ICON_GLOW = 124, 106, 74
local TIME_X, TIME_Y = 36, -23

local root, pulse, guessIcon
local game, gameGlow

local function settings()
	return PK.Config:GetModuleSettings("SealTracker")
end

local function look()
	return settings().echoLook == "icon" and "icon" or "suns"
end
E.Look = look

-- Left edge and height of sun i, from the frame's left center.
local function sunAt(i)
	return SIZE / 2 + (i - 1) * STEP_X - SUN / 2, (i - (MAX + 1) / 2) * STEP_Y
end

local function build()
	local anchor = Frames:GetAnchor("Echo")
	root = CreateFrame("Frame", nil, anchor)
	root:SetAllPoints(anchor)
	root.empty, root.lit = {}, {}
	for i = 1, MAX do
		local x, y = sunAt(i)
		for kind, layer in pairs({ empty = "BORDER", lit = "ARTWORK" }) do
			local t = root:CreateTexture(nil, layer)
			t:SetTexture(MEDIA .. (kind == "lit" and "SunLit" or "SunEmpty"))
			t:SetSize(SUN, SUN)
			t:SetPoint("LEFT", x, y)
			root[kind][i] = t
		end
	end
	root.seal = root:CreateTexture(nil, "ARTWORK")
	root.seal:SetSize(12, 12)
	root.seal:SetPoint("LEFT", TIME_X, TIME_Y)
	root.seal:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	root.time = PK.Theme.Text(root, "", "small", "text", "OVERLAY", "OUTLINE")
	root.time:SetPoint("LEFT", root.seal, "RIGHT", 3, 0)

	guessIcon = Frames:AcquireIcon(root, ICON)
	guessIcon:SetPoint("LEFT", root, "LEFT")
	guessIcon:Hide()

	-- The glow at three stacks, breathing. This frame fades, and whatever
	-- sits on it (the game's glow too) fades along.
	pulse = CreateFrame("Frame", nil, root)
	pulse:SetAllPoints(root)
	pulse.suns = pulse:CreateTexture(nil, "BACKGROUND")
	pulse.suns:SetTexture(MEDIA .. "Glow")
	pulse.suns:SetSize(SUNS_GLOW_W, SUNS_GLOW_H)
	pulse.icon = pulse:CreateTexture(nil, "BACKGROUND")
	pulse.icon:SetTexture(MEDIA .. "IconGlow")
	pulse.icon:SetSize(ICON_GLOW, ICON_GLOW)
	for _, t in ipairs({ pulse.suns, pulse.icon }) do
		t:SetPoint("CENTER")
		t:SetBlendMode("ADD")
		t:Hide()
	end
	local ag = pulse.CreateAnimationGroup and pulse:CreateAnimationGroup()
	if ag then
		ag:SetLooping("BOUNCE")
		local a = ag:CreateAnimation("Alpha")
		a:SetFromAlpha(1)
		a:SetToAlpha(0.35)
		a:SetDuration(0.7)
		ag:Play()
		pulse:SetScript("OnShow", function() -- a hidden frame's animation stops
			ag:Play()
		end)
	end
end

-- Is the Echo drawn by the game right now?
function E.GameDraws()
	return game ~= nil and PK.GameAuras:IsCertain("ECHO")
end

local function buildGame()
	local GA = PK.GameAuras
	game = GA:Create(root, 12, {
		{ key = "sun1", ids = "ECHO", kind = "symbol", size = SUN, texture = MEDIA .. "SunLit" },
		{ key = "sun2", ids = "ECHO", kind = "symbol", size = SUN, texture = MEDIA .. "SunLit", frameAt = 2 },
		{ key = "sun3", ids = "ECHO", kind = "symbol", size = SUN, texture = MEDIA .. "SunLit", frameAt = 3 },
		{ key = "time", ids = "ECHO", kind = "time", size = 12 },
		{ key = "icon", ids = "ECHO", kind = "icon", size = ICON, frameAt = 2 },
	})
	if not game then
		error(GA.failure or "refused", 0)
	end
	-- Nice to have: without it there's just no glow.
	gameGlow = GA:Create(pulse, 8, {
		{ key = "suns", ids = "ECHO", kind = "symbol", size = SUNS_GLOW_W, height = SUNS_GLOW_H,
			texture = MEDIA .. "Glow", add = true, frameAt = MAX },
		{ key = "icon", ids = "ECHO", kind = "symbol", size = ICON_GLOW, texture = MEDIA .. "IconGlow", add = true,
			frameAt = MAX },
	})
end

local function placeGame()
	local on = settings().showEcho and true or false
	local suns, icon = on and look() == "suns", on and look() == "icon"
	for i = 1, MAX do
		local x, y = sunAt(i)
		game:Place("sun" .. i, suns, root, x, y)
	end
	game:Place("time", suns, root, TIME_X, TIME_Y)
	game:Place("icon", icon, root)
	if gameGlow then
		gameGlow:Place("suns", suns, root, (WIDTH - SUNS_GLOW_W) / 2)
		gameGlow:Place("icon", icon, root, (ICON - ICON_GLOW) / 2)
	end
end

local function dropGame()
	for _, d in pairs({ game or false, gameGlow or false }) do
		if d then
			pcall(d.container.Hide, d.container)
		end
	end
	game, gameGlow = nil, nil
end

-- Builds the game's version once and keeps it in step with the options.
-- Waits until buffs are readable; until then the guess shows.
function E:UpdateGame()
	if self.gameFailed then
		return
	end
	local now = tostring(settings().showEcho) .. look()
	if now == self.gameLook then
		return
	end
	PK.GameAuras:WhenOpen("Echo", function()
		local ok, err = pcall(function()
			if not game then
				buildGame()
			end
			placeGame()
		end)
		if ok then
			E.gameLook = now
		else
			E.gameFailed = true
			dropGame()
		end
		if PK.db then
			PK.db.gameEcho = { t = time(), ok = ok, err = not ok and tostring(err):sub(1, 300) or nil, look = now,
				glow = gameGlow ~= nil }
		end
	end)
end

function E:Hide()
	if root then
		root:Hide()
	end
end

-- Called with every Seal Tracker update. draw: its timer / stack helpers.
function E:Update(draw)
	if not root then
		build()
	end
	local suns = look() == "suns"
	Frames:GetAnchor("Echo"):SetSize(suns and WIDTH or ICON, suns and HEIGHT or ICON)
	if settings().showEcho or game then
		self:UpdateGame() -- also switches the game's version off
	end
	if not settings().showEcho then
		root:Hide()
		return
	end
	root:Show()
	local echo, source = AS:GetEcho()
	-- The empty suns: in combat as Ret, with any Echo, and while unlocked.
	local ret = PK.SpecProfile:GetSpec() == "ret"
	local outline = suns and (echo ~= nil or not Frames:IsLocked()
		or (ret and PK.Compat.InCombat() and AS:HasUnsealedWrath()))
	for _, t in ipairs(root.empty) do
		t:SetShown(outline and true or false)
	end
	-- Our guess, unless the game draws it.
	local mine = echo and not self.GameDraws() and echo or nil
	local stacks = mine and math.max(1, mine.stacks or 1) or 0
	for i, t in ipairs(root.lit) do
		t:SetShown(suns and i <= stacks)
	end
	pulse.suns:SetShown(suns and stacks >= MAX)
	pulse.icon:SetShown(not suns and stacks >= MAX)
	root.seal:SetShown(suns and mine ~= nil)
	local left = suns and mine and AS:Remaining(mine)
	if mine then
		root.seal:SetTexture(mine.icon or 134400)
	end
	root.time:SetText((left and left ~= math.huge)
		and (string.format("%.0f", left) .. (source == "predicted" and "*" or "")) or "")
	if mine and not suns then
		guessIcon.icon:SetTexture(mine.icon or 134400)
		draw.timer(guessIcon, mine)
		draw.stacks(guessIcon, mine, source, MAX)
		draw.border(guessIcon, stacks, 2)
		guessIcon:Show()
	else
		draw.border(guessIcon, 0)
		guessIcon:Hide()
	end
	self.lit = stacks
end
