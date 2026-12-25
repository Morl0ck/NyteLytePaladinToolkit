local _, PK = ...

-- Unsealed Wrath's Echo stacks (Ret), in a movable frame of their own. Part
-- of the Seal Tracker module (it switches this on, off and updates it).
-- Looks (option echoLook):
--   "suns"  three suns in rising steps, bottom left to top right, that light
--           up with each stack and glow together at three; the Seal the Echo
--           holds and the seconds left sit under the steps.
--   "icon"  the game's Echo icon with the stack count, a gold frame from two
--           stacks and a glow at three.
--   "crest" a stone crest that comes alive: the shield, in the color of the
--           Echo's Seal, the wings, then the weapon (options crestWeapon and
--           crestDown) in rays of light. Art: tools/make_crest_art.py.
--   "medallion", "wrath", "libram", "scales", "helm"  the same with another
--           emblem (EMBLEMS below). Art: tools/make_emblem_art.py.
-- The game draws them (UI/GameAuras.lua), exact in combat. Our own guess
-- draws the same looks when the game's version isn't available.
-- Above them (option echoPrompt): "Switch" at three stacks, then "Attack" once
-- you cast another Seal, until a hit uses the Echo up.

local AS = PK.AuraService
local L = PK.L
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
-- The crest's pictures share one canvas, with room for the light around it.
local CREST, CREST_GLOW, CREST_W, CREST_H = 128, 170, 100, 84
local CREST_TIME_X, CREST_TIME_Y = 84, -38
local PROMPT_W, PROMPT_H = 90, 16

local root, pulse, guessIcon
local game, gameGlow
local gameCrest -- { wings, still, stamping, weapon, glow = display } (nil: our own guess)
local gamePrompts -- { { seal, word, host, display }, ... } (nil: our own text)
-- The Echo buff each Seal leaves.
local ECHO_OF = { SEAL_FURY = 1311701, SEAL_COMMAND = 1311703, SEAL_RIGHTEOUSNESS = 1311704, SEAL_JUSTICE = 1311705,
	SEAL_LIGHT = 1328198, SEAL_WISDOM = 1328206 }
local TINT = { SEAL_FURY = { 0.90, 0.18, 0.22 }, SEAL_COMMAND = { 1, 0.42, 0.12 }, SEAL_RIGHTEOUSNESS = { 1, 0.84, 0.30 },
	SEAL_JUSTICE = { 0.30, 0.55, 1 }, SEAL_LIGHT = { 1, 1, 0.94 }, SEAL_WISDOM = { 0.20, 0.85, 0.75 } }
-- Each emblem's pictures (Media/Echo<art>*). icon: size and height of the spell
-- icon in it, as parts of the picture (nil: no room for one). behind: the weapon
-- rises behind it.
local EMBLEMS = {
	crest = { art = "Crest", icon = { 0.41, -0.04 } },
	medallion = { art = "Medallion", icon = { 0.29, -0.024 } },
	wrath = { art = "Wrath", icon = { 0.212, 0.008 } },
	libram = { art = "Libram", icon = { 0.192, -0.016 } },
	scales = { art = "Scales", icon = { 0.204, -0.016 } },
	helm = { art = "Helm", behind = true },
}
local WEAPONS = { hammer = "Hammer", axe = "Axe", sword = "Sword" }

local function settings()
	return PK.Config:GetModuleSettings("SealTracker")
end

local function look()
	local l = settings().echoLook
	return EMBLEMS[l] and "crest" or l == "icon" and l or "suns"
end
E.Look = look

-- As picked in the settings: which emblem, not just "crest".
function E.Picked()
	return look() == "crest" and settings().echoLook or look()
end

local function emblem()
	return EMBLEMS[settings().echoLook] or EMBLEMS.crest
end

local function art(part)
	return MEDIA .. emblem().art .. part
end

-- Width and height of the look in use.
local function lookSize()
	local l = look()
	if l == "crest" then
		return CREST_W, CREST_H
	elseif l == "icon" then
		return ICON, ICON
	end
	return WIDTH, HEIGHT
end

-- The crest weapon's picture: "Axe", or "AxeDown" upside down.
function E.Weapon()
	return (WEAPONS[settings().crestWeapon] or WEAPONS.hammer) .. (settings().crestDown and "Down" or "")
end

-- Left edge and height of sun i, from the frame's left center.
local function sunAt(i)
	return SIZE / 2 + (i - 1) * STEP_X - SUN / 2, (i - (MAX + 1) / 2) * STEP_Y
end

-- Left edge and height of the text above the look in use, likewise.
local function promptAt()
	local w, h = lookSize()
	return (w - PROMPT_W) / 2, h / 2 + 17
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
	E.BuildCrestFrames()
	E.crest = {}
	E.icons = {} -- [art] = our own spell icon in it
	local on = { empty = "all", wings = "wings", field = "shield", shield = "shield", weapon = "weapon" }
	for i, part in ipairs({ "empty", "wings", "field", "shield", "weapon" }) do
		local t = E.parts[on[part]]:CreateTexture(nil, "ARTWORK", nil, i)
		t:SetSize(CREST, CREST)
		t:SetPoint("CENTER")
		t:Hide()
		E.crest[part] = t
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

	E.promptText = PK.Theme.Text(root, "", "title", "holy", "OVERLAY", "OUTLINE")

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
	E.parts.glow = CreateFrame("Frame", nil, pulse)
	E.parts.glow:SetAllPoints(root)
	pulse.crest = E.parts.glow:CreateTexture(nil, "BACKGROUND")
	pulse.crest:SetTexture(MEDIA .. "CrestGlow")
	pulse.crest:SetSize(CREST_GLOW, CREST_GLOW)
	for _, t in ipairs({ pulse.suns, pulse.icon, pulse.crest }) do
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

-- One frame per piece, to stack them in order. still and stamping: the game's
-- shields, one of them seen at a time (E.ShowShield).
function E.BuildCrestFrames()
	local base = root:GetFrameLevel() or 1
	local function frame(parent, level)
		local f = CreateFrame("Frame", nil, parent)
		f:SetAllPoints(root)
		f:SetFrameLevel(base + level)
		return f
	end
	local all = frame(root, 1)
	E.parts = { all = all, wings = frame(all, 2), shield = frame(all, 3), still = frame(all, 3),
		stamping = frame(all, 3), weapon = frame(all, 4) }
end

-- Is the Echo drawn by the game right now?
function E.GameDraws()
	return game ~= nil and (look() ~= "crest" or gameCrest ~= nil) and PK.GameAuras:IsCertain("ECHO")
end

-- The game writes both words, each on a frame of ours per Seal's Echo: which
-- ones may show depends only on the Seal you have up (E:UpdatePrompt), so it
-- needs no guess about which hit used the Echo. Also only nice to have.
function E.BuildPrompts()
	gamePrompts = {}
	for seal, id in pairs(ECHO_OF) do
		for word, look in pairs({ switch = { L["Switch"], "holy", MAX }, attack = { L["Attack"], "ok" } }) do
			local host = CreateFrame("Frame", nil, root)
			host:SetAllPoints(root)
			local display = PK.GameAuras:Create(host, 14, {
				{ key = "word", ids = { [id] = true }, kind = "symbol", size = PROMPT_W, height = PROMPT_H, text = look[1],
					color = look[2], frameAt = look[3] },
			})
			gamePrompts[#gamePrompts + 1] = { seal = seal, word = word, host = host, display = display }
			if not display then
				for _, p in ipairs(gamePrompts) do
					p.host:Hide()
				end
				gamePrompts = nil
				return
			end
		end
	end
end

-- Hides and forgets the game's crest.
local function dropCrest()
	for _, d in pairs(gameCrest or {}) do
		pcall(d.container.Hide, d.container)
	end
	gameCrest = nil
end

-- How far the wings come in from the sides and the weapon falls into place.
local SIDE, DROP = 40, 72

-- The Echo's IDs per Seal, with those learned in game, and the ones whose Seal
-- isn't known.
local function echoIds()
	local bySeal, others = {}, {}
	local known = {}
	for seal, id in pairs(ECHO_OF) do
		bySeal[seal], known[id] = { [id] = true }, true
	end
	for id in pairs(PK.GameAuras:IDs("ECHO")) do
		if not known[id] then
			local name = PK.Compat.GetSpellName(id)
			local of = type(name) == "string" and not PK.Compat.IsSecret(name) and name:match("^Echo of (.+)$")
			local ids = of and bySeal[AS.SealKey({ name = "Seal of " .. of })] or others
			ids[id] = true
		end
	end
	return bySeal, others
end

-- The Seal's own spell icon, if you want it on the shield and the game knows it.
function E.SealIcon(seal)
	local r = PK.SpellRegistry:Get(seal)
	return r and (r.icon or PK.Compat.GetSpellTexture(r.spellID or r.ids and next(r.ids))) or
		PK.Compat.GetSpellTexture(ECHO_OF[seal])
end

-- What the crest is built from: a change needs a new one.
local function crestParts()
	return emblem().art .. tostring(settings().crestAnimate) .. tostring(settings().crestIcon)
end

-- One container per piece. On its own, so the other looks don't depend on it:
-- all of it or none. With glide, the wings and the weapon hang on bars the game
-- moves by the real stacks (it never tells us how many there are, not even out
-- of combat: seen 2026-12-24). The bar is a stack away from its end just before.
local function buildCrest(glide)
	local function picture(key, texture, from)
		return { key = key, ids = "ECHO", kind = "symbol", size = CREST, texture = texture, frameAt = from }
	end
	-- A shield per Seal, not one for all: the game plays the stamp when a button
	-- gets shown, and one that goes on to the next Seal's Echo stays shown.
	local bySeal, others = echoIds()
	local function shields(key, stamp)
		local out = {}
		for seal, ids in pairs(bySeal) do
			local s = picture(key .. "_" .. seal, art("Field"))
			s.icon = settings().crestIcon and emblem().icon and E.SealIcon(seal) or nil
			s.mask, s.iconAt = art("Mask"), emblem().icon
			s.ids, s.tint, s.stamp = ids, TINT[seal], stamp
			s.cover = art(s.icon and "Rim" or "Shield")
			out[#out + 1] = s
		end
		if next(others) then
			local s = picture(key, art("Shield"))
			s.ids, s.stamp = others, stamp
			out[#out + 1] = s
		end
		return out
	end
	local weapons = {}
	for _, name in pairs(WEAPONS) do
		for _, way in ipairs({ "", "Down" }) do
			weapons[#weapons + 1] = picture("crest" .. name .. way, MEDIA .. "Crest" .. name .. way, MAX)
		end
	end
	local glow = picture("crestGlow", MEDIA .. "CrestGlow", MAX)
	glow.size, glow.add = CREST_GLOW, true
	local wings = { picture("crestWings", art("Wings"), 2) }
	if glide then
		wings = {}
		for side, x in pairs({ Left = CREST_W / 2 - SIDE * 2, Right = CREST_W / 2 }) do
			local bar = { key = "crestWing" .. side .. "Glide", ids = "ECHO", kind = "glide", size = SIDE * 2, height = 2,
				full = 2, from = side:upper(), x = x }
			local wing = picture("crestWing" .. side, art("Wings"), 2)
			wing.glide, wing.half = bar, side:upper()
			wings[#wings + 1] = bar
			wings[#wings + 1] = wing
		end
		local drop = { key = "crestWeaponGlide", ids = "ECHO", kind = "glide", size = 2, height = DROP * MAX, full = MAX,
			from = "TOP", y = DROP * MAX / 2 }
		for _, w in ipairs(weapons) do
			w.glide = drop
		end
		table.insert(weapons, 1, drop)
	end
	gameCrest = {}
	local displays = { { "glow", 4, { glow } }, { "wings", 6, wings }, { "still", 10, shields("crestShield") },
		{ "weapon", emblem().behind and 0 or 20, weapons } }
	if settings().crestAnimate then
		displays[#displays + 1] = { "stamping", 10, shields("crestStamp", true) }
	end
	for _, d in ipairs(displays) do
		local part = d[1]
		gameCrest[part] = PK.GameAuras:Create(E.parts[part], d[2], d[3])
		if not gameCrest[part] then
			dropCrest()
			return
		end
	end
	gameCrest.still.glides = glide
	E.ShowShield(PK.Compat.InCombat())
end

-- The game plays the stamp again whenever your status changes (seen 2026-12-24:
-- at the end of combat, while looting), so it is only seen in combat. Faded,
-- never hidden: allowed at any time, so option crestStamp works mid-fight.
local inFight = false
function E.ShowShield(fighting)
	if fighting ~= nil then
		inFight = fighting
	end
	if not E.parts then
		return
	end
	local stamping = inFight and settings().crestStamp and gameCrest ~= nil and gameCrest.stamping ~= nil
	E.parts.stamping:SetAlpha(stamping and 1 or 0)
	E.parts.still:SetAlpha(stamping and 0 or 1)
end
PK:RegisterEvent("PLAYER_REGEN_DISABLED", E, function()
	E.ShowShield(true)
end)
PK:RegisterEvent("PLAYER_REGEN_ENABLED", E, function()
	E.ShowShield(false)
end)

function E.BuildGameCrest()
	dropCrest()
	local glide = settings().crestAnimate and PK.GameAuras:CanGlide()
	buildCrest(glide)
	if glide and not gameCrest then
		buildCrest(false)
	end
	E.crestParts = crestParts()
end

-- For tests and /ptk echo.
function E.HasGameCrest()
	return gameCrest ~= nil
end
function E.Glides()
	return gameCrest ~= nil and gameCrest.still.glides or false
end
function E.Stamp()
	local shield = gameCrest and gameCrest.stamping and gameCrest.stamping.slots.crestStamp_SEAL_COMMAND
	return tostring(shield and shield.stamped or false):sub(1, 200)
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
	E.BuildPrompts()
	E.BuildGameCrest()
end

local function placeGame()
	local on = settings().showEcho and true or false
	local suns, icon, crest = on and look() == "suns", on and look() == "icon", on and look() == "crest"
	for i = 1, MAX do
		local x, y = sunAt(i)
		game:Place("sun" .. i, suns, root, x, y)
	end
	if crest then
		game:Place("time", true, root, CREST_TIME_X, CREST_TIME_Y)
	else
		game:Place("time", suns, root, TIME_X, TIME_Y)
	end
	game:Place("icon", icon, root)
	if gameGlow then
		gameGlow:Place("suns", suns, root, (WIDTH - SUNS_GLOW_W) / 2)
		gameGlow:Place("icon", icon, root, (ICON - ICON_GLOW) / 2)
	end
	for _, display in pairs(gameCrest or {}) do
		for key, slot in pairs(display.slots) do
			local weapon = display == gameCrest.weapon
			display:Place(key, crest and (not weapon or slot.kind == "glide" or key == "crest" .. E.Weapon()), root,
				slot.x or (CREST_W - slot.size) / 2, slot.y)
		end
	end
	for _, p in ipairs(gamePrompts or {}) do
		p.display:Place("word", on, root, promptAt())
	end
end

local function dropGame()
	for _, d in pairs({ game or false, gameGlow or false }) do
		if d then
			pcall(d.container.Hide, d.container)
		end
	end
	for _, p in ipairs(gamePrompts or {}) do
		p.host:Hide()
	end
	dropCrest()
	game, gameGlow, gamePrompts = nil, nil, nil
end
E.DropGame = dropGame -- for tests

-- Builds the game's version once and keeps it in step with the options.
-- Waits until buffs are readable; until then the guess shows.
function E:UpdateGame()
	if self.gameFailed then
		return
	end
	local now = tostring(settings().showEcho) .. look() .. (look() == "crest" and E.Weapon() .. crestParts() or "")
	if now == self.gameLook then
		return
	end
	PK.GameAuras:WhenOpen("Echo", function()
		local ok, err = pcall(function()
			if not game then
				buildGame()
			elseif look() == "crest" and E.crestParts ~= crestParts() then
				E.BuildGameCrest()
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

-- What the stacks ask for by our own count: "switch" (full), "attack" (another
-- Seal is up, the next hit uses them) or nil.
local function promptFor(echo)
	if not echo then
		return nil
	end
	local stored, seal = AS.EchoSeal(echo), AS:GetSeal()
	if AS.twist or (stored and seal and seal.name ~= stored) then
		return "attack"
	end
	return (echo.stacks or 1) >= MAX and "switch" or nil
end

function E:UpdatePrompt(echo)
	local on = settings().echoPrompt
	local prompt = on and promptFor(echo) or nil
	self.prompt = prompt
	-- Faded, never hidden: allowed in combat.
	local current = AS.SealKey((AS:GetSeal()))
	for _, p in ipairs(gamePrompts or {}) do
		local show = on and (p.word == "switch") == (current == nil or current == p.seal)
		p.host:SetAlpha(show and 1 or 0)
	end
	local text = self.promptText
	local x, y = promptAt()
	text:ClearAllPoints()
	text:SetPoint("CENTER", root, "LEFT", x + PROMPT_W / 2, y)
	if gamePrompts then
		text:SetText("")
	elseif prompt == "attack" then
		text:SetTextColor(PK.Theme.RGBA("ok"))
		text:SetText(L["Attack"])
	elseif prompt == "switch" then
		text:SetTextColor(PK.Theme.RGBA("holy"))
		text:SetText(L["Switch"])
	else
		text:SetText("")
	end
end

function E:Hide()
	if root then
		root:Hide()
	end
end

-- Our guess at the crest (echo nil: nothing lit).
function E:UpdateCrest(echo, stacks)
	local c = self.crest
	stacks = echo and stacks or 0
	if self.dressed ~= emblem().art then
		self.dressed = emblem().art
		c.empty:SetTexture(art("Empty"))
		c.wings:SetTexture(art("Wings"))
		c.field:SetTexture(art("Field"))
	end
	c.field:SetShown(stacks >= 1)
	c.shield:SetShown(stacks >= 1)
	c.wings:SetShown(stacks >= 2)
	c.weapon:SetShown(stacks >= MAX)
	pulse.crest:SetShown(stacks >= MAX)
	if echo then
		c.weapon:SetTexture(MEDIA .. "Crest" .. E.Weapon())
		local seal = AS.SealKey({ name = AS.EchoSeal(echo) })
		c.field:SetVertexColor(unpack(TINT[seal] or TINT.SEAL_RIGHTEOUSNESS))
		local icon = settings().crestIcon and emblem().icon and seal and E.SealIcon(seal) or nil
		local name = emblem().art
		if icon and not self.icons[name] then
			self.icons[name] = PK.GameAuras.AddCutIcon(E.parts.shield, CREST, art("Mask"), emblem().icon)
			self.icons[name]:SetDrawLayer("ARTWORK", 4) -- between field and rim
			c.shield:SetDrawLayer("ARTWORK", 5)
		end
		for of, t in pairs(self.icons) do
			t:SetTexture(of == name and icon or nil)
		end
		c.shield:SetTexture(art(icon and "Rim" or "Shield"))
	end
end

-- Called with every Seal Tracker update. draw: its timer / stack helpers.
function E:Update(draw)
	if not root then
		build()
	end
	local suns, icon, crest = look() == "suns", look() == "icon", look() == "crest"
	Frames:GetAnchor("Echo"):SetSize(lookSize())
	if settings().showEcho or game then
		self:UpdateGame() -- also switches the game's version off
	end
	if not settings().showEcho then
		root:Hide()
		return
	end
	root:Show()
	local echo, source = AS:GetEcho()
	self:UpdatePrompt(echo)
	E.ShowShield()
	-- The empty suns or stone crest: in combat as Ret, with any Echo, and while unlocked.
	local ret = PK.SpecProfile:GetSpec() == "ret"
	local outline = echo ~= nil or not Frames:IsLocked() or (ret and PK.Compat.InCombat() and AS:HasUnsealedWrath())
	for _, t in ipairs(root.empty) do
		t:SetShown(suns and outline and true or false)
	end
	self.crest.empty:SetShown(crest and outline and true or false)
	-- Our guess, unless the game draws it.
	local mine = echo and not self.GameDraws() and echo or nil
	local stacks = mine and math.max(1, mine.stacks or 1) or 0
	for i, t in ipairs(root.lit) do
		t:SetShown(suns and i <= stacks)
	end
	pulse.suns:SetShown(suns and stacks >= MAX)
	pulse.icon:SetShown(icon and stacks >= MAX)
	self:UpdateCrest(crest and mine or nil, stacks)
	root.seal:SetShown(not icon and mine ~= nil)
	root.seal:ClearAllPoints()
	root.seal:SetPoint("LEFT", crest and CREST_TIME_X or TIME_X, crest and CREST_TIME_Y or TIME_Y)
	local left = not icon and mine and AS:Remaining(mine)
	if mine then
		root.seal:SetTexture(mine.icon or 134400)
	end
	root.time:SetText((left and left ~= math.huge)
		and (string.format("%.0f", left) .. (source == "predicted" and "*" or "")) or "")
	if mine and icon then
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

PK:RegisterCommand("stamp", function()
	local s = settings()
	s.crestStamp = not s.crestStamp
	PK:Fire("PK_SETTINGS_CHANGED")
	PK:Print(s.crestStamp and L["The first Echo stack stamps in."] or L["The first Echo stack appears without a stamp."])
end, L["switch the stamp of the first Echo stack on or off"])

-- /ptk echo: the last fights' swings, hits and counts, to copy into a report.
PK:RegisterCommand("echo", function()
	local out = { ("Toolkit %s, look %s, animate %s, glides %s, stamp %s, drawn by the game %s"):format(PK.version, look(),
		tostring(settings().crestAnimate), tostring(E.Glides()), E.Stamp(), tostring(E.GameDraws())) }
	local function named(label, id)
		out[#out + 1] = ("%s %d = %s"):format(label, id, tostring(PK.Compat.GetSpellName(id)))
	end
	local bySeal, others = echoIds()
	for seal, ids in pairs(bySeal) do
		for id in pairs(ids) do
			named(seal, id)
		end
	end
	for id in pairs(others) do
		named("other", id)
	end
	local rows = PK.db.procLog or {}
	for i = #rows, math.max(1, #rows - 4), -1 do
		local r = rows[i]
		out[#out + 1] = ("\n--- ours: %s | real: %s | Seal: %s / %s | group: %s | swing: %s\n%s"):format(tostring(r.echoGuess),
			tostring(r.echoReal) .. (r.echoId and " (" .. r.echoId .. ")" or ""), tostring(r.sealGuess), tostring(r.sealReal), tostring(r.group), tostring(r.swingSpeed),
			tostring(r.trail))
	end
	PK.CopyWindow:Show(PK.displayName .. " - Echo", table.concat(out, "\n"))
end, L["show how your Echo stacks were followed in the last fights (for bug reports)"])
