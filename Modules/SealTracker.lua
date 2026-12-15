local _, PK = ...

-- Seal Tracker: your active Seal with a draining time bar. Durations come
-- from the aura itself (never hardcoded). In combat it shows the Seal
-- predicted from your own cast (marked with *) while buffs can't be read.
-- Judgement no longer consumes Seals in Forever, so there is no
-- "consumed" state. Holy defaults to a smaller frame (layout scale 0.8).
-- Ret: Unsealed Wrath's Echo shows as three symbols after the bar (hammer,
-- shield, sun) that light up with each stack, all three glowing at the full
-- three, over the stored Seal's icon and the time left. It only shows state;
-- it never suggests when to twist.
-- The Seal bar, Echo and the spec procs are drawn by the game on top of all
-- that (UI/GameAuras.lua), exact in combat too. What's underneath is the
-- guess: it shows if the game's version isn't available, and it still drives
-- the last-seconds warning and the sounds.

local AS = PK.AuraService
local L = PK.L
local Frames = PK.Frames
local M = PK:RegisterModule("SealTracker", {})

local BAR_WIDTH = 130
local container, icon, bar, nameText, timeText, echoIcon, adviceIcon, adviceLabel
local procIcons = {}
local game, warnLayer -- the game-drawn version (nil until built)
local PROC_SIZE = 24
-- Echo symbols (tools/make_echo_art.py). The pictures have room for their
-- halo, so they are bigger than the step between them.
local SYMBOLS = { "Hammer", "Shield", "Sun" }
local SYMBOL_SIZE, SYMBOL_STEP = 44, 28
local echoRow, echoPulse, gameGlow
local function media(name)
	return "Interface\\AddOns\\NyteLytePaladinToolkit\\Media\\Echo" .. name
end
-- Left edge of symbol i from the row's left edge.
local function symbolX(i)
	return (i - 1) * SYMBOL_STEP - (SYMBOL_SIZE - SYMBOL_STEP) / 2
end
local current

local function settings()
	return PK.Config:GetModuleSettings("SealTracker")
end

-- Any Seal worth tracking for this spec? (Holy reminders: Wisdom / Light.)
local function knowsSeal()
	if AS:HolySealMode() then
		return PK.SpellRegistry:IsKnown("SEAL_WISDOM") or PK.SpellRegistry:IsKnown("SEAL_LIGHT")
	end
	for _, r in pairs(PK.SpellRegistry.byKey) do
		if r.category == "seal" and r.known then
			return true
		end
	end
	return false
end

local function formatTime(sec)
	if not sec or sec == math.huge then
		return ""
	elseif sec >= 60 then
		return string.format("%d:%02d", math.floor(sec / 60), math.floor(sec % 60))
	end
	return string.format("%.0f", sec)
end

local function build()
	local anchor = Frames:GetAnchor("SealTracker")
	container = CreateFrame("Frame", nil, anchor)
	container:SetAllPoints(anchor)
	icon = Frames:AcquireIcon(container, settings().iconSize)
	icon:SetPoint("LEFT", container, "LEFT", 0, 0)

	bar = CreateFrame("StatusBar", nil, container)
	bar:SetPoint("LEFT", icon, "RIGHT", 4, 0)
	bar:SetSize(BAR_WIDTH, 14)
	-- Shared flat bar texture on a unit-style background with the 1 px border.
	bar:SetStatusBarTexture(PK.NC:BarTexture())
	bar:SetStatusBarColor(PK.Theme.RGBA("holy"))
	bar:SetMinMaxValues(0, 1)
	PK.Theme.StyleFrame(bar, { bg = "unitBg" })

	nameText = PK.Theme.Text(bar, "", "small", "text")
	nameText:SetPoint("BOTTOMLEFT", bar, "TOPLEFT", 0, 2)
	timeText = PK.Theme.Text(bar, "", "small", "text")
	timeText:SetPoint("RIGHT", bar, "RIGHT", -3, 0)

	echoIcon = Frames:AcquireIcon(container, 24)
	echoIcon:SetPoint("LEFT", bar, "RIGHT", 6, 0)
	echoIcon:Hide() -- only marks the spot; the symbols are drawn here:
	echoRow = CreateFrame("Frame", nil, container)
	echoRow:SetPoint("LEFT", echoIcon, "LEFT", 0, 0)
	echoRow:SetSize(#SYMBOLS * SYMBOL_STEP, PROC_SIZE)
	echoRow.empty, echoRow.lit = {}, {}
	for i, name in ipairs(SYMBOLS) do
		for kind, layer in pairs({ empty = "BORDER", lit = "ARTWORK" }) do
			local t = echoRow:CreateTexture(nil, layer)
			t:SetTexture(media(name .. (kind == "lit" and "Lit" or "Empty")))
			t:SetSize(SYMBOL_SIZE, SYMBOL_SIZE)
			t:SetPoint("LEFT", symbolX(i), 0)
			echoRow[kind][i] = t
		end
	end
	echoRow.seal = echoRow:CreateTexture(nil, "ARTWORK")
	echoRow.seal:SetSize(12, 12)
	echoRow.seal:SetPoint("TOP", -12, -PROC_SIZE - 4)
	echoRow.seal:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	echoRow.time = PK.Theme.Text(echoRow, "", "small", "text", "OVERLAY", "OUTLINE")
	echoRow.time:SetPoint("LEFT", echoRow.seal, "RIGHT", 3, 0)
	echoRow:Hide()
	-- The glow behind three lit symbols, breathing. This frame fades, and
	-- whatever sits on it (the game's version too) fades along.
	echoPulse = CreateFrame("Frame", nil, container)
	echoPulse:SetAllPoints(echoRow)
	echoPulse.glow = echoPulse:CreateTexture(nil, "BACKGROUND")
	echoPulse.glow:SetTexture(media("Glow"))
	echoPulse.glow:SetPoint("CENTER")
	echoPulse.glow:SetSize(#SYMBOLS * SYMBOL_STEP + 50, 74)
	echoPulse.glow:Hide()
	local breathe = echoPulse.CreateAnimationGroup and echoPulse:CreateAnimationGroup()
	if breathe then
		breathe:SetLooping("BOUNCE")
		local a = breathe:CreateAnimation("Alpha")
		a:SetFromAlpha(1)
		a:SetToAlpha(0.35)
		a:SetDuration(0.7)
		breathe:Play()
		-- (a hidden frame's animation stops)
		echoPulse:SetScript("OnShow", function()
			breathe:Play()
		end)
	end

	-- Holy reminder: "Light" (boss without your Judgement of Light) or
	-- "Mana" (low mana; its alpha comes straight from the game, see HolySeals).
	adviceIcon = Frames:AcquireIcon(container, 24)
	adviceIcon:SetPoint("LEFT", bar, "RIGHT", 6, 0)
	adviceLabel = PK.Theme.Text(adviceIcon, "", "small", "gold")
	adviceLabel:SetPoint("BOTTOM", adviceIcon, "TOP", 0, 1)
	adviceIcon:Hide()
	if adviceIcon.CreateAnimationGroup then
		local ag = adviceIcon:CreateAnimationGroup()
		if ag then
			ag:SetLooping("BOUNCE")
			local a = ag:CreateAnimation("Alpha")
			a:SetFromAlpha(1)
			a:SetToAlpha(0.35)
			a:SetDuration(0.5)
			adviceIcon.pulse = ag
		end
	end

	if icon.CreateAnimationGroup then
		local ag = icon:CreateAnimationGroup()
		if ag then
			ag:SetLooping("BOUNCE")
			local a = ag:CreateAnimation("Alpha")
			a:SetFromAlpha(1)
			a:SetToAlpha(0.3)
			a:SetDuration(0.35)
			icon.warnPulse = ag
		end
	end

	-- Redraw the bar ~10 times a second from the known expiration time.
	local elapsed = 0
	container:SetScript("OnUpdate", function(_, dt)
		elapsed = elapsed + dt
		if elapsed < 0.1 then
			return
		end
		elapsed = 0
		M:UpdateTimer()
	end)
end

-- Proc icons draw their own numbers on a layer above the timer swipe: the
-- stack count big in the middle, the seconds left small underneath. (The
-- game's own countdown numbers sat on top of the stack count and hid it.)
local function overlay(f)
	if not f.overlay then
		f.cooldown:SetHideCountdownNumbers(true)
		f.overlay = CreateFrame("Frame", nil, f)
		f.overlay:SetAllPoints()
		f.overlay:SetFrameLevel((f.cooldown:GetFrameLevel() or 1) + 2)
		f.stackText = PK.Theme.Text(f.overlay, "", 16, "text", "OVERLAY", "OUTLINE")
		f.stackText:SetPoint("CENTER", 0, 1)
		f.timeText = PK.Theme.Text(f.overlay, "", "small", "text", "OVERLAY", "OUTLINE")
		f.timeText:SetPoint("TOP", f, "BOTTOM", 0, -1)
		f.text:SetText("")
	end
	return f
end

-- Stack count in the middle (gold at max), "*" when it's a guess.
local function showStacks(f, aura, source, max)
	overlay(f)
	local n = (aura.stacks and aura.stacks > 0) and aura.stacks or 1
	f.stackText:SetText(n .. ((source == "predicted" or source == "snapshot") and "*" or ""))
	if max and n >= max then
		f.stackText:SetTextColor(PK.Theme.RGBA("holy"))
	else
		f.stackText:SetTextColor(PK.Theme.RGBA("text"))
	end
end

-- Timer as a swipe plus seconds left. Plain numbers only (read out of
-- combat or predicted), so it keeps running in combat without aura reads.
local function showTimer(f, aura)
	overlay(f)
	local d = aura.duration
	if d and d > 0 and aura.expirationTime and aura.expirationTime > 0 then
		local start = aura.expirationTime - d
		if f.timerStart ~= start then
			f.timerStart = start
			f:SetCooldownNumbers(start, d)
		end
		local left = aura.expirationTime - GetTime()
		f.timeText:SetText(left > 0 and string.format("%.0f", left) or "")
	else
		f.timerStart = nil
		f.cooldown:Clear()
		f.timeText:SetText("")
	end
end

-- Stack look: a thin gold border from `borderAt` stacks, the game's
-- rotating gold glow at `glowAt` (the most stacks it can have).
local function stackLook(f, stacks, borderAt, glowAt)
	stacks = stacks or 1
	local glow = glowAt and stacks >= glowAt
	if not f.stackBorder then
		local r, g, b = PK.Theme.RGBA("holy")
		f.stackBorder = PK.Theme.Edge(f, r, g, b, 1, 2)
	end
	if borderAt and stacks >= borderAt and not glow then
		f.stackBorder:Show()
	else
		f.stackBorder:Hide()
	end
	PK.Theme.SetGlow(f, glow)
end

-- Where proc icon `slot` starts, from the Echo spot: after the symbols for
-- Ret, after the one reminder icon for the others.
local function procX(slot)
	local first = PROC_SIZE + 8
	if PK.SpecProfile:GetSpec() == "ret" then
		first = settings().showEcho and #SYMBOLS * SYMBOL_STEP + 12 or 0
	end
	return first + (slot - 1) * (PROC_SIZE + 8)
end

-- Max stacks per proc: Vengeance 5.
local PROC_LOOK = { VENGEANCE = { glowAt = 5 }, INFUSION_OF_LIGHT = { glowAt = 1 } }

function M:UpdateEcho()
	if not echoIcon then
		return
	end
	local echo, source = PK.AuraService:GetEcho()
	-- The empty symbols: in combat as Ret, and whenever there is an Echo.
	local ret = PK.SpecProfile:GetSpec() == "ret"
	local show = settings().showEcho and (echo ~= nil or (ret and PK.Compat.InCombat() and AS:HasUnsealedWrath()))
	echoRow:SetShown(show and true or false)
	-- Lit ones from our guess, unless the game draws them on top.
	local mine = show and echo and not M.GameDraws("ECHO") and echo or nil
	local stacks = mine and math.max(1, mine.stacks or 1) or 0
	for i, t in ipairs(echoRow.lit) do
		t:SetShown(i <= stacks)
	end
	echoPulse.glow:SetShown(stacks >= #SYMBOLS)
	echoRow.seal:SetShown(mine ~= nil)
	local left = mine and AS:Remaining(mine)
	if mine then
		echoRow.seal:SetTexture(mine.icon or 134400)
	end
	echoRow.time:SetText((left and left ~= math.huge) and (string.format("%.0f", left) .. (source == "predicted" and "*" or "")) or "")
	self.echoLit = stacks
	self:UpdateProcs()
end

-- Spec procs (Ret: Vengeance, Holy: Infusion of Light, Prot: Holy Shield)
-- to the right of the Echo / reminder slot.
function M:UpdateProcs()
	if not echoIcon then
		return
	end
	local keys = (settings().showProcs ~= false) and AS.PROCS[PK.SpecProfile:GetSpec()] or {}
	local slot = 0
	for i, key in ipairs(keys) do
		local f = procIcons[i]
		local aura, source = AS:GetProc(key)
		if aura and M.GameDraws(key) then
			aura = nil
		end
		if aura then
			if not f then
				f = Frames:AcquireIcon(container, PROC_SIZE)
				procIcons[i] = f
			end
			slot = slot + 1
			f:ClearAllPoints()
			f:SetPoint("LEFT", echoIcon, "LEFT", procX(slot), 0)
			f.icon:SetTexture(aura.icon or 134400)
			showTimer(f, aura)
			local look = PROC_LOOK[key] or {}
			showStacks(f, aura, source, look.glowAt)
			stackLook(f, aura.stacks, look.borderAt, look.glowAt)
			f:Show()
		elseif f then
			f.timerStart = nil
			stackLook(f, 0)
			f:Hide()
		end
	end
	for i = #keys + 1, #procIcons do
		procIcons[i]:Hide()
	end
end

-- Game-drawn version ---------------------------------------------------------------------

-- Is this buff drawn by the game, so the guess can be hidden?
function M.GameDraws(key)
	return game ~= nil and PK.GameAuras:IsCertain(key)
end

local function buildGame()
	local GA = PK.GameAuras
	game = GA:Create(container, 12, {
		{ key = "seal", ids = "SEAL", kind = "bar" },
		{ key = "echo1", ids = "ECHO", kind = "symbol", size = SYMBOL_SIZE, texture = media("HammerLit") },
		{ key = "echo2", ids = "ECHO", kind = "symbol", size = SYMBOL_SIZE, texture = media("ShieldLit"), frameAt = 2 },
		{ key = "echo3", ids = "ECHO", kind = "symbol", size = SYMBOL_SIZE, texture = media("SunLit"), frameAt = 3 },
		{ key = "echoTime", ids = "ECHO", kind = "time", size = 12 },
		{ key = "VENGEANCE", ids = "VENGEANCE", kind = "icon", size = PROC_SIZE },
		{ key = "vengeanceFull", ids = "VENGEANCE", kind = "frame", size = PROC_SIZE, frameAt = 5 },
		{ key = "INFUSION_OF_LIGHT", ids = "INFUSION_OF_LIGHT", kind = "icon", size = PROC_SIZE, always = true },
		{ key = "HOLY_SHIELD", ids = "HOLY_SHIELD", kind = "icon", size = PROC_SIZE },
	})
	if not game then
		return
	end
	-- On the breathing frame, below the symbols. Nice to have: no glow if it fails.
	gameGlow = GA:Create(echoPulse, 8, {
		{ key = "glow", ids = "ECHO", kind = "symbol", size = #SYMBOLS * SYMBOL_STEP + 50, height = 74,
			texture = media("Glow"), frameAt = 3 },
	})
	-- The last-seconds warning, above the game's bar (it can't be recolored).
	warnLayer = CreateFrame("Frame", nil, container)
	warnLayer:SetFrameLevel((container:GetFrameLevel() or 1) + 40)
	warnLayer:SetAllPoints(icon)
	local r, g, b = PK.Theme.RGBA("danger")
	local tint = warnLayer:CreateTexture(nil, "OVERLAY")
	tint:SetColorTexture(r, g, b, 0.45)
	tint:SetAllPoints(bar)
	warnLayer.tint = tint
	local flash = warnLayer:CreateTexture(nil, "OVERLAY")
	flash:SetColorTexture(r, g, b, 0.6)
	flash:SetAllPoints()
	local ag = flash.CreateAnimationGroup and flash:CreateAnimationGroup()
	if ag then
		ag:SetLooping("BOUNCE")
		local a = ag:CreateAnimation("Alpha")
		a:SetFromAlpha(1)
		a:SetToAlpha(0)
		a:SetDuration(0.35)
		warnLayer:SetScript("OnShow", function()
			ag:Play()
		end)
		warnLayer:SetScript("OnHide", function()
			ag:Stop()
		end)
	end
	warnLayer:Hide()
end

-- Puts everything where the settings and the spec want it.
local function placeGame()
	local s = settings()
	local size = s.iconSize or 30
	local seal = game.slots.seal
	seal.button:SetSize(size + (s.showBar and (BAR_WIDTH + 4) or 0), size)
	seal.host:SetSize(size, size)
	seal.bar:SetSize(BAR_WIDTH, 14)
	seal.bar:SetShown(s.showBar and true or false)
	warnLayer.tint:SetShown(s.showBar and true or false)
	game:Place("seal", true, icon)
	local spec = PK.SpecProfile:GetSpec()
	local echo = s.showEcho and true or false
	for i = 1, #SYMBOLS do
		game:Place("echo" .. i, echo, echoIcon, symbolX(i))
	end
	game:Place("echoTime", echo, echoIcon, #SYMBOLS * SYMBOL_STEP / 2 - 18, -PROC_SIZE / 2 - 10)
	if gameGlow then
		gameGlow:Place("glow", echo, echoIcon, -25)
	end
	local slotOf = {}
	if s.showProcs ~= false then
		for i, key in ipairs(AS.PROCS[spec] or {}) do
			slotOf[key] = i
		end
	end
	for _, key in ipairs({ "VENGEANCE", "INFUSION_OF_LIGHT", "HOLY_SHIELD" }) do
		local x = procX(slotOf[key] or 1)
		game:Place(key, slotOf[key] ~= nil, echoIcon, x)
		if key == "VENGEANCE" then
			game:Place("vengeanceFull", slotOf[key] ~= nil, echoIcon, x)
		end
	end
end

-- Builds it once and keeps it in step with the settings and the spec. Both
-- wait until buffs are readable; until then the guesses show.
function M:UpdateGame()
	if not container or self.gameFailed then
		return
	end
	local s = settings()
	local look = table.concat({ s.iconSize or 30, tostring(s.showBar), tostring(s.showEcho), tostring(s.showProcs),
		PK.SpecProfile:GetSpec() }, " ")
	if look == self.gameLook then
		return
	end
	PK.GameAuras:WhenOpen("SealTracker", function()
		local ok, err = pcall(function()
			if not game then
				buildGame()
			end
			if not game then
				error(PK.GameAuras.failure or "refused", 0)
			end
			placeGame()
		end)
		if ok then
			M.gameLook = look
		else
			-- Back to the guesses for this session.
			M.gameFailed = true
			if game then
				pcall(game.container.Hide, game.container)
				game = nil
				if gameGlow then
					pcall(gameGlow.container.Hide, gameGlow.container)
					gameGlow = nil
				end
			end
			if warnLayer then
				warnLayer:Hide()
				warnLayer = nil
			end
		end
		if PK.db then
			PK.db.gameAuras = { t = time(), ok = ok, err = not ok and tostring(err):sub(1, 300) or nil, look = look }
		end
	end)
end

-- Holy Seal reminder icon (Light / Mana), refreshed with the timer.
function M:UpdateAdvice()
	if not adviceIcon then
		return
	end
	local which = PK.HolySeals:Reminder()
	if which ~= self.advice then
		self.advice = which
		PK.HolySeals.Log("reminder", { show = which or "none" })
	end
	local pulse = adviceIcon.pulse
	if pulse and which ~= "light" and pulse:IsPlaying() then
		pulse:Stop()
	end
	if which == "light" then
		local r = PK.SpellRegistry:Get("SEAL_LIGHT")
		adviceIcon.icon:SetTexture(r and r.icon or 134400)
		adviceLabel:SetText(L["Light"])
		adviceIcon:Show()
		if pulse then
			if not pulse:IsPlaying() then
				adviceIcon:SetAlpha(1) -- may still hold the low-mana alpha
				pulse:Play()
			end
		else
			adviceIcon:SetAlpha(1)
		end
	elseif which == "mana" then
		local r = PK.SpellRegistry:Get("SEAL_WISDOM")
		adviceIcon.icon:SetTexture(r and r.icon or 134400)
		adviceLabel:SetText(L["Mana"])
		adviceIcon:Show()
		if not PK.HolySeals:ApplyLowManaAlpha(adviceIcon) then
			adviceIcon:Hide()
		end
	else
		adviceIcon:Hide()
	end
end

function M:UpdateTimer()
	self:UpdateEcho()
	self:UpdateAdvice()
	if not current then
		return
	end
	local remaining = AS:Remaining(current)
	if not remaining then
		self:Render() -- expired
		return
	end
	if remaining == math.huge or (current.duration or 0) <= 0 then
		bar:SetValue(1)
		timeText:SetText("")
	else
		bar:SetValue(remaining / current.duration)
		timeText:SetText(formatTime(remaining))
	end
	self:UpdateWarning(remaining)
end

-- In combat, the last few seconds of a Seal turn the bar red and pulse the
-- icon (plus an optional sound, once per Seal). A reminder, not advice.
function M:UpdateWarning(remaining)
	local s = settings()
	local warn = PK.Compat.InCombat() and (s.warnSeconds or 0) > 0 and remaining ~= nil
		and remaining ~= math.huge and remaining <= s.warnSeconds
	if warnLayer then
		warnLayer:SetShown(warn and true or false) -- above the game's bar
	end
	if warn then
		bar:SetStatusBarColor(PK.Theme.RGBA("danger"))
		if icon.warnPulse and not icon.warnPulse:IsPlaying() then
			icon.warnPulse:Play()
		end
		local id = current and current.expirationTime
		if s.warnSound and id and self.warnedFor ~= id then
			self.warnedFor = id
			PK.Sounds:Play("seal")
		end
	else
		bar:SetStatusBarColor(PK.Theme.RGBA("holy"))
		if icon.warnPulse then
			icon.warnPulse:Stop()
			icon:SetAlpha(1)
		end
	end
	self.warning = warn and true or false
end

function M:Render()
	if not self.enabled then
		return
	end
	if not container then
		build()
	end
	local s = settings()
	local anchor = Frames:GetAnchor("SealTracker")
	local size = s.iconSize or 30
	icon:SetSize(size, size)
	if s.showBar then
		bar:Show()
	else
		bar:Hide()
	end
	anchor:SetSize(size + (s.showBar and (BAR_WIDTH + 4) or 0), size)
	echoIcon:ClearAllPoints()
	if s.showBar then
		echoIcon:SetPoint("LEFT", bar, "RIGHT", 6, 0)
	else
		echoIcon:SetPoint("LEFT", icon, "RIGHT", 6, 0)
	end
	self:UpdateEcho()

	if not knowsSeal() then
		container:Hide()
		return
	end
	container:Show()
	self:UpdateGame()

	local seal, source = AS:GetSeal()
	current = seal
	local holy = AS:HolySealMode()
	if holy then
		-- The reminder icon sits where Ret's Echo would.
		adviceIcon:ClearAllPoints()
		adviceIcon:SetPoint("LEFT", s.showBar and bar or icon, "RIGHT", 6, 0)
	end
	if seal then
		icon.icon:SetTexture(seal.icon or 134400)
		icon:SetState("ready")
		nameText:SetText(seal.name .. ((source == "predicted" and not game) and (" " .. PK.Theme.Color("dim", "*")) or ""))
		self:UpdateTimer()
	else
		local r = PK.SpellRegistry:Get(holy and (PK.SpellRegistry:IsKnown("SEAL_WISDOM") and "SEAL_WISDOM"
			or "SEAL_LIGHT") or "SEAL_RIGHTEOUSNESS")
		icon.icon:SetTexture(r and r.icon or 134400)
		-- A missing Seal only matters in combat (your casts are readable
		-- there). Holy relies on the Light / Mana reminders instead.
		if PK.Compat.InCombat() and not holy then
			icon:SetState("missing")
			nameText:SetText(PK.Theme.Color("alarm", L["No Seal"]))
		else
			icon:SetState("unusable")
			nameText:SetText(PK.Theme.Color("dim", L["No Seal"]))
		end
		bar:SetValue(0)
		timeText:SetText("")
		self:UpdateWarning(nil)
		self:UpdateAdvice()
	end
end

function M:OnEnable()
	local function render()
		M:Render()
	end
	PK:On("PK_AURAS_UPDATED", self, render)
	PK:On("PK_SPELLS_UPDATED", self, render)
	PK:On("PK_PROFILE_CHANGED", self, render)
	PK:On("PK_SETTINGS_CHANGED", self, render)
	PK:On("PK_HOLY_SEALS_UPDATED", self, render)
	PK:RegisterEvent("PLAYER_REGEN_DISABLED", self, render)
	PK:RegisterEvent("PLAYER_REGEN_ENABLED", self, render)
	self:Render()
end

function M:OnDisable()
	PK:Off("PK_AURAS_UPDATED", self)
	PK:Off("PK_SPELLS_UPDATED", self)
	PK:Off("PK_PROFILE_CHANGED", self)
	PK:Off("PK_SETTINGS_CHANGED", self)
	PK:Off("PK_HOLY_SEALS_UPDATED", self)
	PK:UnregisterEvent("PLAYER_REGEN_DISABLED", self)
	PK:UnregisterEvent("PLAYER_REGEN_ENABLED", self)
	current = nil
	if container then
		container:Hide()
	end
end

function M:OnSpecChanged()
	self:Render()
end
