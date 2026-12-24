local _, PK = ...

-- Unsealed Wrath's Echo stacks (Ret), in a movable frame of their own. Part
-- of the Seal Tracker module (it switches this on, off and updates it).
-- Three looks (option echoLook):
--   "suns"  three suns in rising steps, bottom left to top right, that light
--           up with each stack and glow together at three; the Seal the Echo
--           holds and the seconds left sit under the steps.
--   "icon"  the game's Echo icon with the stack count, a gold frame from two
--           stacks and a glow at three.
--   "crest" a stone crest that comes alive: the shield, in the color of the
--           Echo's Seal, the wings, then the weapon (options crestWeapon and
--           crestDown) in rays of light. Art: tools/make_crest_art.py.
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
local gameCrest -- { wings, shield, weapon, glow = display } (nil: our own guess)
local gamePrompts -- { { seal, word, host, display }, ... } (nil: our own text)
-- The Echo buff each Seal leaves.
local ECHO_OF = { SEAL_FURY = 1311701, SEAL_COMMAND = 1311703, SEAL_RIGHTEOUSNESS = 1311704, SEAL_JUSTICE = 1311705,
	SEAL_LIGHT = 1328198, SEAL_WISDOM = 1328206 }
local TINT = { SEAL_FURY = { 0.90, 0.18, 0.22 }, SEAL_COMMAND = { 1, 0.42, 0.12 }, SEAL_RIGHTEOUSNESS = { 1, 0.84, 0.30 },
	SEAL_JUSTICE = { 0.30, 0.55, 1 }, SEAL_LIGHT = { 1, 1, 0.94 }, SEAL_WISDOM = { 0.20, 0.85, 0.75 } }
local WEAPONS = { hammer = "Hammer", axe = "Axe", sword = "Sword" }

local function settings()
	return PK.Config:GetModuleSettings("SealTracker")
end

local function look()
	local l = settings().echoLook
	return (l == "icon" or l == "crest") and l or "suns"
end
E.Look = look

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
	local on = { empty = "all", wings = "wings", field = "shield", shield = "shield", weapon = "weapon" }
	for i, part in ipairs({ "empty", "wings", "field", "shield", "weapon" }) do
		local t = E.parts[on[part]]:CreateTexture(nil, "ARTWORK", nil, i)
		if part ~= "weapon" then
			t:SetTexture(MEDIA .. "Crest" .. part:sub(1, 1):upper() .. part:sub(2))
		end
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
	E.BuildMoves()
end

-- Movement. Every piece sits on a frame of ours and only that frame moves, so
-- whatever the game draws on it comes along. In combat the real stacks can't
-- be read: which movement plays, and when, goes by our own count.
-- Only scaling and fading, once each: a frame moved up and down with the game's
-- pictures on it didn't come all the way back (the sword left the screen).
-- all > wings, shield, weapon; flashes: bright copies that fade out; drop: the
-- stand-in that falls while the weapon itself is faded out.
function E.BuildCrestFrames()
	local base = root:GetFrameLevel() or 1
	local function frame(parent, level)
		local f = CreateFrame("Frame", nil, parent)
		f:SetAllPoints(root)
		f:SetFrameLevel(base + level)
		return f
	end
	local all = frame(root, 1)
	E.parts = { all = all, wings = frame(all, 2), shield = frame(all, 3), weapon = frame(all, 4) }
	E.flashes = {}
	for name, picture in pairs({ shield = "CrestShield", wings = "CrestWings", weapon = "CrestHammer" }) do
		local f = frame(all, 40)
		f:SetAlpha(0) -- only seen while it moves
		f.picture = f:CreateTexture(nil, "ARTWORK")
		f.picture:SetTexture(MEDIA .. picture)
		f.picture:SetSize(CREST, CREST)
		f.picture:SetPoint("CENTER")
		f.picture:SetBlendMode("ADD")
		E.flashes[name] = f
	end
	E.BuildDrop()
end

local LAND, BOUNCE = 0.24, 0.18 -- seconds until the weapon hits the shield, then to rest
local DROP_FROM, TRAIL = 72, 0.035 -- pixels above; seconds between the copies trailing it

-- Our own pictures only, placed anew each frame from the time since the start:
-- nothing can add up, however often it plays or gets cut short.
function E.BuildDrop()
	E.drop = CreateFrame("Frame", nil, E.parts.all)
	E.drop:SetAllPoints(root)
	E.drop:SetFrameLevel((root:GetFrameLevel() or 1) + 35)
	E.drop.pictures = {}
	for i = 1, 3 do -- the weapon, then two fading copies of light behind it
		local t = E.drop:CreateTexture(nil, "ARTWORK", nil, 4 - i)
		t:SetSize(CREST, CREST)
		if i > 1 then
			t:SetBlendMode("ADD")
			t:SetAlpha(0.6 / i)
		end
		t:Hide()
		E.drop.pictures[i] = t
	end
end

local function dropHeight(t)
	if t < LAND then
		return DROP_FROM * (1 - (t / LAND) ^ 2) -- faster and faster
	end
	return 4 * math.sin(math.pi * math.min(1, (t - LAND) / BOUNCE))
end

local function startDrop()
	local elapsed = 0
	for _, t in ipairs(E.drop.pictures) do
		t:SetTexture(MEDIA .. "Crest" .. E.Weapon())
	end
	E.drop:SetScript("OnUpdate", function(self, dt)
		elapsed = elapsed + dt
		for i, t in ipairs(self.pictures) do
			local at = elapsed - (i - 1) * TRAIL
			local show = at >= 0 and at < (i == 1 and LAND + BOUNCE + 0.03 or LAND)
			t:SetShown(show)
			if show then
				t:ClearAllPoints()
				t:SetPoint("CENTER", root, "CENTER", 0, dropHeight(at))
			end
		end
		if elapsed > LAND + BOUNCE + 0.1 then
			self:SetScript("OnUpdate", nil)
		end
	end)
end

local moves = {} -- [name] = animation groups that play together

-- One group on a frame from { kind, order, seconds, ... } steps:
-- "Alpha", from, to | "Scale", x, y (to x2, y2, default 1).
local function group(frame, steps, delay)
	local ag = frame.CreateAnimationGroup and frame:CreateAnimationGroup()
	if not ag then
		return nil
	end
	for _, st in ipairs(steps) do
		local a = ag:CreateAnimation(st[1])
		a:SetOrder(st[2])
		a:SetDuration(st[3])
		a:SetSmoothing(st.smooth or "OUT")
		if delay and st[2] == 1 then
			a:SetStartDelay(delay)
		end
		if st[1] == "Alpha" then
			a:SetFromAlpha(st[4])
			a:SetToAlpha(st[5])
		else
			a:SetOrigin("CENTER", 0, 0)
			a:SetScaleFrom(st[4], st[5])
			a:SetScaleTo(st[6] or 1, st[7] or 1)
		end
	end
	return ag
end

function E.BuildMoves()
	local p, f = E.parts, E.flashes
	local function flash(frame, seconds, to, delay)
		return group(frame, { { "Alpha", 1, seconds, 0.95, 0 }, { "Scale", 1, seconds, 1, 1, to, to } }, delay)
	end
	local function burst(...)
		local out = {}
		for i = 1, select("#", ...) do
			out[i] = flash(select(i, ...), 0.52, 1.65)
		end
		return out
	end
	local stamp = group(p.shield, { { "Alpha", 1, 0.2, 0, 1 }, { "Scale", 1, 0.3, 1.55, 1.55 } })
	moves = {
		shield = { stamp, flash(f.shield, 0.46, 1.12) },
		stamp = { stamp }, -- with a burst, which already flashes
		wings = { group(p.wings, { { "Alpha", 1, 0.25, 0, 1 }, { "Scale", 1, 0.4, 0.25, 0.7 } }), flash(f.wings, 0.52, 1.08) },
		weapon = {
			-- out of sight while the stand-in falls; the crest gives a little on impact
			group(p.weapon, { { "Alpha", 1, LAND + BOUNCE, 0, 0 } }),
			group(p.all, { { "Scale", 1, 0.2, 1.07, 1.07 } }, LAND),
			group(p.glow, { { "Alpha", 1, LAND, 0, 0 }, { "Alpha", 2, 0.2, 0, 1 }, { "Scale", 2, 0.45, 0.3, 0.3 } }),
			flash(f.weapon, 0.46, 1.12, LAND),
		},
		spent1 = burst(f.shield),
		spent2 = burst(f.shield, f.wings),
		spent3 = burst(f.shield, f.wings, f.weapon),
	}
end

function E.Play(name)
	for _, ag in pairs(moves[name] or {}) do
		ag:Stop()
		ag:Play()
	end
	if name == "weapon" and next(moves.weapon or {}) then
		startDrop()
	end
end

-- What the game shows right now, from the markers on its pictures: stacks and
-- the Seal's key, or nil when that can't be read.
E.watches = {}
local function visible(key)
	local w = E.watches[key]
	local ok, v = pcall(function() return w:IsVisible() end)
	if ok and not PK.Compat.IsSecret(v) and type(v) == "boolean" then
		return v
	end
	return nil
end

local function gameShows()
	local shield, wings, weapon = visible("crestShield"), visible("crestWings"), visible("crest" .. E.Weapon())
	if shield == nil or wings == nil or weapon == nil then
		return nil
	end
	local seal
	for key in pairs(ECHO_OF) do
		if visible("crestField_" .. key) then
			seal = key
		end
	end
	return weapon and 3 or wings and 2 or shield and 1 or 0, seal
end

-- The game's word once it is seen changing in a fight (a marker that always
-- says the same proves nothing), else our own count.
function E:Count(echo)
	local stacks, seal = gameShows()
	if stacks then
		local said = stacks .. " " .. (seal or "-")
		if AS.frozen and self.said and self.said ~= said then
			self.trust = true
			AS:Trail("GAME " .. said)
		end
		self.said = AS.frozen and said or nil
		if self.trust then
			return stacks, seal
		end
	end
	return echo and math.min(MAX, math.max(1, echo.stacks or 1)) or 0, echo and AS.SealKey({ name = AS.EchoSeal(echo) }) or nil
end

-- Plays what the count newly reached. Each piece arrives once: hits that only
-- renew the stacks, and a guess taken back and made again, stay still.
local SETTLED = 1.5 -- seconds a lower count must hold before it is believed

function E:Animate(echo)
	if not (look() == "crest" and settings().crestAnimate) then
		self.peak = nil
		return
	end
	local t = GetTime()
	local now = { at = t }
	now.stacks, now.seal = self:Count(echo)
	local peak = self.peak
	if not peak then
		self.peak = now -- just switched on: nothing arrived
		return
	end
	if now.stacks > 0 and peak.stacks > 0 and peak.seal and now.seal and peak.seal ~= now.seal then
		self.flashes.weapon.picture:SetTexture(MEDIA .. "Crest" .. E.Weapon())
		E.Play("spent" .. peak.stacks)
		E.Play("stamp")
		self.peak = now
	elseif now.stacks > peak.stacks then
		if now.stacks >= MAX then
			self.flashes.weapon.picture:SetTexture(MEDIA .. "Crest" .. E.Weapon())
		end
		E.Play(({ "shield", "wings", "weapon" })[now.stacks])
		self.peak = now
	elseif now.stacks == peak.stacks or t - peak.at > SETTLED then
		self.peak = now
	end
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
	E.watches = {}
end

-- One container per moving piece. On its own, so the other looks don't depend
-- on it: all of it or none.
function E.BuildGameCrest()
	local function picture(key, name, from)
		return { key = key, ids = "ECHO", kind = "symbol", size = CREST, texture = MEDIA .. "Crest" .. name, frameAt = from,
			watch = true }
	end
	local shield, weapons = { picture("crestShield", "Shield") }, {}
	shield[1].level = 2
	for seal, id in pairs(ECHO_OF) do
		local field = picture("crestField_" .. seal, "Field")
		field.ids, field.tint, field.level = { [id] = true }, TINT[seal], 1
		shield[#shield + 1] = field
	end
	for _, name in pairs(WEAPONS) do
		for _, way in ipairs({ "", "Down" }) do
			weapons[#weapons + 1] = picture("crest" .. name .. way, name .. way, MAX)
		end
	end
	local glow = picture("crestGlow", "Glow", MAX)
	glow.size, glow.add = CREST_GLOW, true
	gameCrest = {}
	for _, c in ipairs({ { "glow", "glow", 4, { glow } }, { "wings", "wings", 6, { picture("crestWings", "Wings", 2) } },
		{ "shield", "shield", 10, shield }, { "weapon", "weapon", 20, weapons } }) do
		gameCrest[c[1]] = PK.GameAuras:Create(E.parts[c[2]], c[3], c[4])
		if not gameCrest[c[1]] then
			dropCrest()
			return
		end
	end
	for _, display in pairs(gameCrest) do
		for key, slot in pairs(display.slots) do
			E.watches[key] = slot.watchFrame
			-- The game may not run scripts here; then the next look notices.
			pcall(slot.watchFrame.SetScript, slot.watchFrame, "OnShow", function()
				if look() == "crest" and settings().crestAnimate then
					E:Animate(AS:GetEcho())
				end
			end)
		end
	end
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
			display:Place(key, crest and (not weapon or key == "crest" .. E.Weapon()), root, (CREST_W - slot.size) / 2)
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
	local now = tostring(settings().showEcho) .. look() .. (look() == "crest" and E.Weapon() or "")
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
	c.field:SetShown(stacks >= 1)
	c.shield:SetShown(stacks >= 1)
	c.wings:SetShown(stacks >= 2)
	c.weapon:SetShown(stacks >= MAX)
	pulse.crest:SetShown(stacks >= MAX)
	if echo then
		c.weapon:SetTexture(MEDIA .. "Crest" .. E.Weapon())
		c.field:SetVertexColor(unpack(TINT[AS.SealKey({ name = AS.EchoSeal(echo) })] or TINT.SEAL_RIGHTEOUSNESS))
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
	self:Animate(echo)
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

-- /ptk echo: the last fights' swings, hits and counts, to copy into a report.
PK:RegisterCommand("echo", function()
	local out = { ("Toolkit %s, look %s, animate %s, game crest %s, markers %s"):format(PK.version, look(),
		tostring(settings().crestAnimate), tostring(gameCrest ~= nil), E.trust and "trusted" or
		(gameShows() and "readable, not trusted yet" or "unreadable")) }
	local rows = PK.db.procLog or {}
	for i = #rows, math.max(1, #rows - 4), -1 do
		local r = rows[i]
		out[#out + 1] = ("\n--- ours: %s | real: %s | Seal: %s / %s | group: %s | swing: %s\n%s"):format(tostring(r.echoGuess),
			tostring(r.echoReal), tostring(r.sealGuess), tostring(r.sealReal), tostring(r.group), tostring(r.swingSpeed),
			tostring(r.trail))
	end
	PK.CopyWindow:Show(PK.displayName .. " - Echo", table.concat(out, "\n"))
end, L["show how your Echo stacks were followed in the last fights (for bug reports)"])
