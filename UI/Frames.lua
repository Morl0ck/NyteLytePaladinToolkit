local _, PK = ...

-- Shared UI building blocks:
--  * Anchors: one frame per module that the module's widgets attach to.
--    Each is a NyteCore mover ("lyte:<Module>"): NyteCore owns its position
--    and size, saved per spec (mover sets) in this addon's profile, and one
--    /nyte unlock (or /ptk unlock) shows every Nyte frame's mover.
--  * Icons: a pooled spell icon with cooldown swipe, border and text, used by
--    the cooldown/buff modules. Cooldowns are fed either a duration object
--    (display-only, works with secret values) or plain numbers already
--    checked to be non-secret.

local Compat = PK.Compat
local L = PK.L
local Secrets = PK.Secrets
local Presets = PK.Presets
local Frames = { anchors = {} }
PK.Frames = Frames

-- Anchors ---------------------------------------------------------------------------------

local function currentSpec()
	return PK.SpecProfile:GetSpec()
end

local function NC()
	return PK.NC
end

-- NyteCore mover id of a module's anchor (no '@': that separates the set).
function Frames.MoverID(module)
	return "lyte:" .. module
end
local moverID = Frames.MoverID

local function db()
	return PK.Config.ncdb
end

-- The default spot of a module (the same in every spec).
local function defaultLayout(module, spec)
	return Presets.LayoutFor(spec or currentSpec())[module] or { point = "CENTER", x = 0, y = 0, scale = 1 }
end

local function label(module)
	return string.format("%s %s  %d%%", PK.Theme.InlineIcon(PK.Theme.ICON, 12),
		Presets.MODULE_LABELS[module] or module, math.floor(Frames:GetScale(module) * 100 + 0.5))
end

-- Specs whose default spot or size differs from the base one (Holy's
-- smaller Seal Tracker), as NyteCore per-set defaults.
local function setDefaults(module)
	local base, out = Presets.layout[module] or {}, nil
	for _, spec in ipairs({ "holy", "prot", "ret" }) do
		local d = Presets.LayoutFor(spec)[module]
		if d and (d.x ~= base.x or d.y ~= base.y or (d.scale or 1) ~= (base.scale or 1)) then
			out = out or {}
			out[spec] = { point = { "CENTER", d.x or 0, d.y or 0 }, scale = PK.Config.ClampScale(d.scale or 1) }
		end
	end
	return out
end

-- Frames that aren't a module of their own: where they start (beside: next to
-- another frame, until they're dragged; else Presets.layout) and when they're in use.
local EXTRA = {
	Echo = {
		beside = "SealTracker", x = 40, y = 12, -- leaves room for Vengeance, and the cooldowns below
		used = function(spec)
			return spec == "ret" and PK.Config:IsModuleEnabled("SealTracker", spec)
				and PK.Config:GetModuleSettings("SealTracker").showEcho == true
		end,
	},
	RighteousFury = {
		used = function(spec)
			return PK.Config:IsModuleEnabled("TankKit", spec) and PK.Config:GetModuleSettings("TankKit").rfWarning == true
		end,
	},
}
Frames.EXTRA = EXTRA

local function isUsed(module, spec)
	local extra = EXTRA[module]
	if extra then
		return extra.used(spec)
	end
	return PK.Config:IsModuleEnabled(module, spec)
end

-- The default spot of an extra frame, and per spec the size its neighbour
-- has there (the Echo used to be part of the Seal Tracker).
local function besideDefaults(extra)
	local point = { "LEFT", Frames:GetAnchor(extra.beside), "RIGHT", extra.x, extra.y }
	local sets, saved = {}, db().profile.nyteMovers or {}
	for _, spec in ipairs({ "holy", "prot", "ret" }) do
		local pos = saved[moverID(extra.beside) .. "@" .. spec]
		sets[spec] = { point = point, scale = PK.Config.ClampScale(pos and pos.scale or 1) }
	end
	return point, sets
end

function Frames:GetAnchor(module)
	local anchor = self.anchors[module]
	if anchor then
		return anchor
	end
	anchor = CreateFrame("Frame", nil, UIParent)
	anchor.module = module
	anchor:SetSize(160, 36)
	anchor:SetClampedToScreen(true)
	self.anchors[module] = anchor

	local nc = NC()
	if nc and db() then
		local d = Presets.layout[module] or { x = 0, y = 0 }
		local point, sets = { "CENTER", d.x or 0, d.y or 0 }, setDefaults(module)
		if EXTRA[module] and EXTRA[module].beside then
			point, sets = besideDefaults(EXTRA[module])
		end
		-- pick the spec's set first, so nothing is saved outside a spec
		nc:SetMoverSet(db(), currentSpec())
		nc:RegisterMover(anchor, moverID(module), point,
			Presets.MODULE_LABELS[module] or module, db(), {
				sets = true,
				scale = true,
				setDefaults = sets,
				labelFn = function()
					return label(module)
				end,
				onMove = function(_, _, _, _, dragging)
					if not dragging then
						PK:Fire("PK_LAYOUT_CHANGED", module, currentSpec())
					end
				end,
			})
		-- the mover box follows the frame when a module resizes it
		anchor:SetScript("OnSizeChanged", function()
			if nc.moversUnlocked then
				nc:ApplyMover(moverID(module))
			end
		end)
	else
		local d = defaultLayout(module)
		anchor:SetPoint("CENTER", UIParent, "CENTER", d.x or 0, d.y or 0)
	end
	return anchor
end

-- Marks an anchor as holding secure frames. NyteCore already moves and
-- scales movers only out of combat; the flag stays for modules to check.
function Frames:SetProtected(module)
	self:GetAnchor(module).protected = true
end

-- Re-applies a module's saved spot (after a module rebuilt its frame).
function Frames:ApplyLayout(module)
	if self.anchors[module] and NC() then
		NC():ApplyMover(moverID(module))
	end
end

-- Frame sizes (per spec, like positions) ------------------------------------------------------

function Frames:GetScale(module)
	local nc = NC()
	local s = nc and nc.movers and nc.movers[moverID(module)] and nc:GetMoverScale(moverID(module))
	return PK.Config.ClampScale(s or defaultLayout(module).scale or 1)
end

function Frames:SetScale(module, scale)
	self:GetAnchor(module)
	local s = PK.Config.ClampScale(scale)
	if NC() then
		NC():SetMoverScale(moverID(module), s)
	end
	return s
end

function Frames:NudgeScale(module, steps)
	return self:SetScale(module, self:GetScale(module) + steps * PK.Config.SCALE_STEP)
end

function Frames:DefaultScale(module)
	return defaultLayout(module).scale or 1
end

function Frames:IsLocked()
	return not (NC() and NC().moversUnlocked)
end

-- Picks this spec's saved layout and shows movers only for modules enabled
-- in it.
function Frames:Refresh()
	local nc = NC()
	if not (nc and db() and PK.profile) then
		return
	end
	local spec = currentSpec()
	nc:SetMoverSet(db(), spec)
	for _, module in ipairs(Presets.FRAMES) do
		local enabled = isUsed(module, spec)
		if enabled then
			self:GetAnchor(module)
		end
		if self.anchors[module] then
			nc:SetMoverEnabled(moverID(module), enabled)
		end
	end
end

function Frames:SetLocked(locked)
	local nc = NC()
	if not nc then
		return
	end
	if not nc:SetMoversUnlocked(not locked) then
		return -- refused in combat (NyteCore says so)
	end
	PK:Print(locked and L["frames locked."]
		or L["frames unlocked: drag the boxes, scroll the mouse wheel over one to resize it, click two cooldown icons to reorder them, then /ptk lock."])
end

function Frames:ToggleLock()
	self:SetLocked(not self:IsLocked())
end

-- Back to the default spots and sizes, for the current spec only.
function Frames:ResetPositions()
	local nc = NC()
	if not nc then
		return
	end
	-- every frame, including modules that are off in this spec (their mover
	-- exists once registered; Refresh hides it again)
	for _, module in ipairs(Presets.FRAMES) do
		self:GetAnchor(module)
		nc:ResetMover(moverID(module))
	end
	self:Refresh()
	PK:Fire("PK_LAYOUT_CHANGED", nil, currentSpec())
	PK:Print(L["frame positions and sizes reset for %s."]:format(PK.SpecProfile.LABELS[currentSpec()]))
end

-- Lock state changes come from NyteCore (/nyte unlock, combat, the Movers tab).
local function hookMoverCallback()
	local nc = NC()
	if nc and not Frames.moverCallback then
		Frames.moverCallback = true
		nc:RegisterMoverCallback(function(unlocked)
			PK:Fire("PK_LOCK_CHANGED", not unlocked)
		end)
	end
end

-- Icons -----------------------------------------------------------------------------------------

local IconMixin = {}

-- state: "ready" | "cooldown" | "missing" (red border) | "wrong" (yellow
-- border: there, but not as assigned) | "unusable"
function IconMixin:SetState(state)
	self.state = state
	local desat = state == "missing" or state == "unusable"
	self.icon:SetDesaturated(desat)
	self.icon:SetAlpha(state == "unusable" and 0.5 or 1)
	if state == "missing" then
		self.border:SetVertexColor(PK.Theme.RGBA("danger"))
		self.border:Show()
	elseif state == "wrong" then
		self.border:SetVertexColor(PK.Theme.RGBA("holy"))
		self.border:Show()
	else
		self.border:Hide()
	end
end

function IconMixin:SetSpell(spellID)
	self.spellID = spellID
	self.icon:SetTexture(Compat.GetSpellTexture(spellID) or 134400) -- question mark
end

-- Display-only cooldown from a duration object (works with secret values).
function IconMixin:SetCooldownFromDuration(duration)
	local cd = self.cooldown
	if type(duration) == "nil" or not cd.SetCooldownFromDurationObject then
		cd:Clear()
		return false
	end
	local ok = pcall(cd.SetCooldownFromDurationObject, cd, duration)
	if not ok then
		cd:Clear()
	end
	return ok
end

-- Numeric cooldown; ignored unless both numbers are readable.
function IconMixin:SetCooldownNumbers(start, duration)
	local s, d = Secrets.SafeNumber(start), Secrets.SafeNumber(duration)
	if s and d and d > 0 then
		self.cooldown:SetCooldown(s, d)
	else
		self.cooldown:Clear()
	end
end

local GCD_MAX = 1.6

-- Reads this icon's spell cooldown and draws it. Combat-safe: isActive and
-- isOnGCD stay readable in combat on Forever, numbers are used only when
-- readable, and otherwise the client draws the swipe from a duration
-- object. Sets state ready/cooldown/unusable and returns it.
function IconMixin:RefreshCooldown(dimUnusable)
	local id = self.spellID
	if not id then
		return self.state
	end
	local info = Compat.GetSpellCooldown(id)
	local activeState, isActive = Secrets.Field(info, "isActive")
	local gcdState, isOnGCD = Secrets.Field(info, "isOnGCD")
	local start = Secrets.SafeNumber(select(2, Secrets.Field(info, "startTime")))
	local duration = Secrets.SafeNumber(select(2, Secrets.Field(info, "duration")))
	local onCooldown
	if activeState == Secrets.VALUE then
		onCooldown = isActive == true and not (gcdState == Secrets.VALUE and isOnGCD == true)
	elseif start and duration then
		onCooldown = duration > GCD_MAX
	end
	if onCooldown == false then
		self.cooldown:Clear()
	elseif start and duration then
		self:SetCooldownNumbers(start, duration)
	else
		local drawn = self:SetCooldownFromDuration(Compat.GetSpellCooldownDuration(id, true))
		if onCooldown == nil then
			onCooldown = drawn
		end
	end
	local usable = Compat.IsSpellUsable(id)
	if onCooldown then
		self:SetState("cooldown")
	elseif usable == false and dimUnusable then
		self:SetState("unusable")
	else
		self:SetState("ready")
	end
	return self.state
end

function IconMixin:SetText(text)
	self.text:SetText(text or "")
end

local pool = {}

function Frames:AcquireIcon(parent, size)
	local f = table.remove(pool)
	if not f then
		f = CreateFrame("Frame", nil, parent)
		f.icon = f:CreateTexture(nil, "ARTWORK")
		f.icon:SetAllPoints()
		-- Shared icon trim with a 1 px black inset border.
		PK.Theme.StyleIcon(f.icon)
		f.cooldown = CreateFrame("Cooldown", nil, f, "CooldownFrameTemplate")
		f.cooldown:SetAllPoints(f.icon)
		f.cooldown:SetDrawEdge(false)
		-- A 2 px state edge: danger when missing, Paladin gold when "wrong".
		f.border = PK.Theme.Edge(f, 1, 1, 1, 1, 2)
		f.border:Hide()
		-- Overlay numbers keep an outline (the shared rule for small counts).
		f.text = PK.Theme.Text(f, "", "section", "text", "OVERLAY", "OUTLINE")
		f.text:SetPoint("BOTTOMRIGHT", -1, 1)
		for k, fn in pairs(IconMixin) do
			f[k] = fn
		end
	end
	f:SetParent(parent)
	-- (the cooldown bar raises its icons above the mover box while unlocked)
	f.homeStrata = parent:GetFrameStrata() or "MEDIUM"
	f:SetFrameStrata(f.homeStrata)
	f:SetSize(size or 36, size or 36)
	f:SetState("ready")
	f:Show()
	return f
end

function Frames:ReleaseIcon(f)
	f:Hide()
	f:ClearAllPoints()
	f.cooldown:Clear()
	f.spellID = nil
	f:SetText("")
	-- Undo anything a module added (e.g. the cooldown bar's click-to-reorder).
	f:EnableMouse(false)
	f:EnableMouseWheel(false)
	for _, script in ipairs({ "OnMouseDown", "OnMouseUp", "OnDragStart", "OnDragStop", "OnEnter", "OnLeave",
		"OnMouseWheel" }) do
		f:SetScript(script, nil)
	end
	if f.pickGlow then
		f.pickGlow:Hide()
	end
	pool[#pool + 1] = f
end
-- Events and commands ----------------------------------------------------------------------------

local function refresh()
	Frames:Refresh()
end
PK:On("PK_SPEC_CHANGED", Frames, refresh)
PK:On("PK_PROFILE_CHANGED", Frames, refresh)
PK:On("PK_MODULES_CHANGED", Frames, refresh)
PK:On("PK_SETTINGS_CHANGED", Frames, refresh)
PK:On("PK_READY", Frames, function()
	hookMoverCallback()
	Frames:Refresh()
end)

PK:RegisterCommand("unlock", function()
	Frames:SetLocked(false)
end, L["unlock frames so you can drag them"])
PK:RegisterCommand("lock", function()
	Frames:SetLocked(true)
end, L["lock frames in place"])
PK:RegisterCommand("reset", function()
	Frames:ResetPositions()
end, L["reset frame positions and sizes for the current spec"])

-- Names accepted by /ptk scale.
local SCALE_ALIASES = {
	sentinel = "BuffSentinel", buffs = "BuffSentinel", buffsentinel = "BuffSentinel",
	seal = "SealTracker", sealtracker = "SealTracker", echo = "Echo",
	cd = "CooldownHUD", cooldowns = "CooldownHUD", hud = "CooldownHUD", cooldownhud = "CooldownHUD",
	button = "BlessingManager", blessing = "BlessingManager", bless = "BlessingManager",
	blessingmanager = "BlessingManager",
	tank = "TankKit", tankkit = "TankKit", fury = "RighteousFury", rf = "RighteousFury",
}

local function listScales()
	PK:Print(L["frame sizes for %s:"]:format(PK.SpecProfile.LABELS[currentSpec()]))
	for _, module in ipairs(Presets.FRAMES) do
		print(string.format("  %s: %d%%", Presets.MODULE_LABELS[module] or module,
			math.floor(Frames:GetScale(module) * 100 + 0.5)))
	end
	print("  " .. L["/ptk scale <sentinel|seal|echo|cd|button|tank|fury|all> <50-200>, or /ptk scale reset"])
	print("  " .. L["Or /ptk unlock and scroll the mouse wheel over a box."])
end

PK:RegisterCommand("scale", function(args)
	local which, value = args[1], args[2]
	if which == "reset" then
		for _, module in ipairs(Presets.FRAMES) do
			Frames:SetScale(module, Frames:DefaultScale(module))
		end
		PK:Print(L["frame sizes reset for %s."]:format(PK.SpecProfile.LABELS[currentSpec()]))
		return
	end
	local modules
	if which == "all" then
		modules = Presets.FRAMES
	elseif which and SCALE_ALIASES[which] then
		modules = { SCALE_ALIASES[which] }
	end
	local pct = value and tonumber((value:gsub("%%$", "")))
	if not modules or not pct then
		listScales()
		return
	end
	for _, module in ipairs(modules) do
		local s = Frames:SetScale(module, pct / 100)
		PK:Print(string.format("%s: %d%%", Presets.MODULE_LABELS[module] or module, math.floor(s * 100 + 0.5)))
	end
	if PK.Compat.InCombat() then
		PK:Print(L["the buff button resizes when combat ends."])
	end
end, L["resize frames (e.g. /ptk scale button 150)"])
