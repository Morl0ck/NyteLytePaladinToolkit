local _, PK = ...

-- The "Paladin" tab of the shared Nyte settings window (NyteCore module
-- "lyte"; /nyte, /ptk and /ptk config open it). Built from NyteCore widgets
-- only. NyteCore re-reads every widget when the tab is shown; S:Refresh()
-- redraws the open page after spec, profile, layout or setting changes.
-- The tab is split into sections (S.SECTIONS), one per feature: where it's
-- turned on, its options, its warning sounds and its frame size together.
-- The classic layout (profile.classicSettings) shows the same on one long page.

local Presets = PK.Presets
local SP = PK.SpecProfile
local L = PK.L
local S = {}
PK.Settings = S

S.MODULE_ID = "lyte"
S.openCount = 0
local SPECS = { "holy", "prot", "ret" }
local MODE_BUTTONS = { "auto", "holy", "prot", "ret" }
local W = 560 -- page width

local page
local redraw = {} -- functions that update what isn't a NyteCore value widget
local currentSection = "general" -- kept until the next /reload
S.frames = {} -- [section key] = its frame

local function ms(module)
	return PK.Config:GetModuleSettings(module)
end

-- A checkbox for one on/off value of a module. indent: it belongs to the one above.
local function flag(label, module, key, indent)
	return { label = label, indent = indent, get = function()
		return ms(module)[key]
	end, set = function(v)
		ms(module)[key] = v
	end }
end

-- module: its "turned on for" row. frames: size sliders. sounds: set of Sounds.EVENTS keys.
S.SECTIONS = {
	{ key = "general", label = L["General"], options = {
		{ label = L["Sound alerts"], get = function()
			return PK.profile.alerts.sound
		end, set = function(v)
			PK.profile.alerts.sound = v
		end },
	} },
	{ key = "buffs", label = L["Buffs"], module = "BuffSentinel", frames = { "BuffSentinel" },
		sounds = { missing = true, readyCheck = true }, options = {
		flag(L["Also show buffs that are fine"], "BuffSentinel", "showAll"),
		flag(L["Warn about a duplicate Aura"], "BuffSentinel", "checkDuplicateAura"),
		{ label = L["Righteous Fury warning as Protection"], get = function()
			return ms("BuffSentinel").rfSpecs.prot
		end, set = function(v)
			ms("BuffSentinel").rfSpecs.prot = v
		end },
		{ label = L["Righteous Fury warning as Holy/Retribution"], get = function()
			return ms("BuffSentinel").rfSpecs.holy
		end, set = function(v)
			ms("BuffSentinel").rfSpecs.holy = v
			ms("BuffSentinel").rfSpecs.ret = v
		end },
		flag(L["Oath of Light on the tank (Holy)"], "BuffSentinel", "checkOath"),
		flag(L["Light's Vigil timer (Holy)"], "BuffSentinel", "checkVigil"),
	} },
	{ key = "seals", label = L["Seals"], module = "SealTracker", frames = { "SealTracker", "Echo" },
		sounds = { seal = true }, options = {
		flag(L["Time bar"], "SealTracker", "showBar"),
		flag(L["Attack swing bar under it"], "SealTracker", "showSwing", true),
		{ label = L["Warn in the last 5 seconds (combat)"], get = function()
			return (ms("SealTracker").warnSeconds or 0) > 0
		end, set = function(v)
			ms("SealTracker").warnSeconds = v and 5 or 0
		end },
		flag(L["Warning sound"], "SealTracker", "warnSound", true),
		flag(L["Proc stacks (Vengeance, Infusion of Light, Holy Shield)"], "SealTracker", "showProcs"),
		flag(L["Holy: Seal reminders (Light on bosses, Wisdom at low mana)"], "SealTracker", "holySealReminders"),
		flag(L["Echo stacks (Ret)"], "SealTracker", "showEcho"),
		flag(L["Switch / Attack text above them"], "SealTracker", "echoPrompt", true),
		flag(L["Crest: the Seal's spell icon in the middle"], "SealTracker", "crestIcon", true),
		flag(L["Crest: turn the weapon upside down"], "SealTracker", "crestDown", true),
		flag(L["Crest: animate it as it grows"], "SealTracker", "crestAnimate", true),
		flag(L["Crest: stamp the first stack in"], "SealTracker", "crestStamp", true),
	} },
	{ key = "cooldowns", label = L["Cooldowns"], module = "CooldownHUD", frames = { "CooldownHUD" }, options = {
		flag(L["Two rows at 8+ spells"], "CooldownHUD", "twoRows"),
		{ label = L["Vertical"], get = function()
			return ms("CooldownHUD").direction == "DOWN"
		end, set = function(v)
			ms("CooldownHUD").direction = v and "DOWN" or "RIGHT"
		end },
		flag(L["Show unlearned spells"], "CooldownHUD", "showUnknown"),
	} },
	{ key = "blessings", label = L["Blessings"], module = "BlessingManager", frames = { "BlessingManager" },
		sounds = { rebuff = true }, options = {
		flag(L["Blessing buff button when solo"], "BlessingManager", "showWhenSolo"),
		flag(L["Refresh the lowest timer when nobody needs it"], "BlessingManager", "refreshLowest"),
		flag(L["If another paladin already gave it, give the next best Blessing"], "BlessingManager", "backupBlessing"),
		flag(L["Move on to the next person in combat"], "BlessingManager", "combatCycle"),
		{ label = L["Greater Blessings in a party or raid"], get = function()
			return ms("BlessingManager").useGreater
		end, set = function(v)
			PK.modules.BlessingManager:SetUseGreater(v)
		end },
		{ label = L["Greater Blessings on yourself when solo too"], indent = true, get = function()
			return ms("BlessingManager").greaterSolo
		end, set = function(v)
			ms("BlessingManager").greaterSolo = v
			if v and not ms("BlessingManager").useGreater then
				PK.modules.BlessingManager:SetUseGreater(true) -- it needs both
			end
		end },
		flag(L["Alert after combat when someone needs a rebuff"], "BlessingManager", "postCombatAlert"),
		flag(L["Warn when another paladin gives a class the same Blessing as you"], "BlessingManager", "warnOverlap"),
	} },
	{ key = "tank", label = L["Tank"], module = "TankKit", frames = { "TankKit", "RighteousFury" }, sounds = { rf = true }, options = {
		flag(L["Big Righteous Fury warning"], "TankKit", "rfWarning"),
		flag(L["Righteous Fury sound (zone-in, ready check)"], "TankKit", "rfSound"),
	} },
}

-- Export / import (the same strings as NyteCore's Profiles tab; old NLPT
-- strings from before NyteCore still import).
local function exportProfile()
	local str, err = PK.Config:ExportProfile()
	if not str then
		PK:Print(L["export failed: %s"]:format(L[tostring(err)]))
		return
	end
	PK.CopyWindow:Show(PK.displayName .. " - " .. L["export profile \"%s\""]:format(PK.Config:GetProfileName()), str)
end

local function importProfile()
	local nc = PK.NC
	if not (nc and nc.ShowTextWindow) then
		return
	end
	nc:ShowTextWindow({
		title = PK.displayName .. " - " .. L["import profile"],
		note = L["Paste an export string (Ctrl+V), then click Import. This replaces your current profile."],
		width = 560,
		height = 340,
		buttons = {
			{ text = L["Import"], onClick = function(text)
				local ok, err = PK.Config:ImportProfile(text)
				if not ok then
					return false, L["import failed: %s"]:format(L[tostring(err)])
				end
				PK:Print(L["profile imported into \"%s\"."]:format(PK.Config:GetProfileName()))
				return true
			end },
			{ text = L["Check"], onClick = function(text)
				local changes, count = PK.Config:PreviewImport(text)
				if not changes then
					return false, L["import failed: %s"]:format(L[tostring(count)])
				end
				return true, L["readable: %d setting(s) would change."]:format(count), true
			end },
		},
	})
end

-- A button that runs action only on a second click within 3 seconds (the
-- way NyteCore's Profiles tab confirms).
local function confirmButton(parent, text, action, width)
	local b
	local function disarm()
		b.armed = false
		b:SetLabel(text)
	end
	b = PK.NC:CreateButton(parent, text, function()
		if b.armed then
			disarm()
			action()
		else
			b.armed = true
			b:SetLabel(L["Click again"])
			C_Timer.After(3, function()
				if b.armed then
					disarm()
				end
			end)
		end
	end, width)
	return b
end

local function soundItems()
	local out = {}
	for _, s in ipairs(PK.Sounds.LIST) do
		out[#out + 1] = { value = s.key, text = s.label }
	end
	return out
end

-- A button's label, and whether it's the chosen one of its row.
local function mark(b, label, selected)
	b.nyteSelected = selected
	b:SetLabel(label)
	if b.NyteRefresh then
		b:NyteRefresh()
	end
end

-- Stacks widgets top to bottom on one section's frame.
local function column(parent)
	local NC, st = PK.NC, PK.NC.style
	local c = { y = 0 }
	function c.place(w, x, gap)
		w:SetPoint("TOPLEFT", parent, "TOPLEFT", x or 0, c.y)
		c.y = c.y - (w:GetHeight() or 20) - (gap or st.gap)
		return w
	end
	-- Buttons next to each other.
	function c.buttons(...)
		for i = 1, select("#", ...) do
			local b = select(i, ...)
			if i == 1 then
				b:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, c.y)
			else
				b:SetPoint("LEFT", (select(i - 1, ...)), "RIGHT", st.gap, 0)
			end
		end
		c.y = c.y - st.buttonHeight - st.gap
	end
	function c.line()
		local fs = NC:CreateText(parent, "", "small")
		fs:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, c.y)
		fs:SetWidth(W)
		fs:SetJustifyH("LEFT")
		c.y = c.y - 18
		return fs
	end
	function c.note(str)
		local fs = NC:CreateText(parent, str, "small", "textDim")
		fs:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, c.y)
		fs:SetWidth(W)
		fs:SetJustifyH("LEFT")
		local h = fs.GetStringHeight and fs:GetStringHeight()
		c.y = c.y - (type(h) == "number" and h > 0 and h or 14) - 10
		return fs
	end
	function c.header(str)
		c.y = c.y - 6
		return c.place(NC:CreateHeader(parent, str, W))
	end
	return c
end

-- prefix: put before each label (the classic page says which feature it's for).
local function addOptions(c, parent, options, prefix)
	for _, opt in ipairs(options) do
		local x = opt.indent and 22 or 0
		c.place(PK.NC:CreateCheck(parent, (prefix or "") .. opt.label, function()
			return opt.get() and true or false
		end, function(v)
			opt.set(v and true or false)
			PK:Fire("PK_SETTINGS_CHANGED")
		end, W - x), x, 2)
	end
	c.y = c.y - 4
end

-- One check per spec for a module, on the row starting with `label`.
local SPEC_X, SPEC_W = 140, 140
local function addSpecs(c, parent, module, label, x, w)
	local fs = PK.NC:CreateText(parent, label)
	fs:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, c.y - 4)
	for i, spec in ipairs(SPECS) do
		local check = PK.NC:CreateCheck(parent, SP.LABELS[spec], function()
			return PK.Config:IsModuleEnabled(module, spec)
		end, function(v)
			PK.Config:SetModuleEnabled(module, spec, v)
		end, w - 10)
		check:SetPoint("TOPLEFT", parent, "TOPLEFT", x + (i - 1) * w, c.y)
	end
	c.y = c.y - PK.NC.style.rowHeight - PK.NC.style.gap
end

-- Which sound each of these warnings plays (keys: a set of Sounds.EVENTS keys).
local function addSounds(c, parent, keys)
	for _, ev in ipairs(PK.Sounds.EVENTS) do
		if keys[ev.key] then
			local function preview()
				PK.Sounds:Preview(PK.Sounds:Get(ev.key))
			end
			-- Its own label: a dropdown's cuts off "Righteous Fury missing".
			local fs = PK.NC:CreateText(parent, ev.label)
			fs:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, c.y - 5)
			local dd = PK.NC:CreateDropdown(parent, "", soundItems, function()
				return PK.Sounds:Get(ev.key).key
			end, function(v)
				PK.Sounds:Set(ev.key, v)
				preview()
			end, 330)
			PK.NC:CreateButton(parent, L["Test"], preview, 60):SetPoint("LEFT", dd, "RIGHT", PK.NC.style.gap, 0)
			c.place(dd, 100)
		end
	end
end

-- Frame sizes for the active spec (saved per spec, like positions).
local function addSizes(c, parent, frames)
	local header = c.header("")
	redraw[#redraw + 1] = function()
		header.text:SetText(L["Frame size (%s)"]:format(SP.LABELS[SP:GetSpec()]))
	end
	local half = (W - 20) / 2
	for i, module in ipairs(frames) do
		local s = PK.NC:CreateSlider(parent, Presets.SHORT_LABELS[module] or module, 50, 200, 5, function()
			return math.floor(PK.Frames:GetScale(module) * 100 + 0.5)
		end, function(v)
			PK.Frames:SetScale(module, v / 100)
		end, half)
		local right = i % 2 == 0
		s:SetPoint("TOPLEFT", parent, "TOPLEFT", right and half + 20 or 0, c.y)
		if right or i == #frames then
			c.y = c.y - 32 - PK.NC.style.gap - 4
		end
	end
end

local function addSpecMode(c, parent)
	c.header(L["Spec"])
	local buttons = {}
	for i, mode in ipairs(MODE_BUTTONS) do
		buttons[i] = PK.NC:CreateButton(parent, SP.LABELS[mode], function()
			SP:SetMode(mode)
		end, 132)
	end
	c.buttons(unpack(buttons))
	local status = c.line()
	redraw[#redraw + 1] = function()
		for i, mode in ipairs(MODE_BUTTONS) do
			local chosen = mode == PK.profile.specMode
			mark(buttons[i], (chosen and PK.Theme.InlineIcon(PK.Theme.ICON, 12) .. " " or "") .. SP.LABELS[mode], chosen)
		end
		local d = SP:GetDecision()
		status:SetText(d and L["Active: |cffffffff%s|r   (Auto %s)"]:format(SP.LABELS[d.spec],
			SP:DescribeDetection(d.detected)) or "")
	end
end

local function addOwnSoundsNote(c)
	c.note(L["Own sounds: put custom1 ... custom5 (.ogg or .mp3) in Interface\\AddOns\\NyteLytePaladinToolkit_Sounds, then restart the game."])
end

local function addFrames(c, parent)
	local NC = PK.NC
	c.header(L["Frames"])
	local lock = NC:CreateButton(parent, L["Unlock frames"], function()
		PK.Frames:ToggleLock()
	end, 150)
	redraw[#redraw + 1] = function()
		lock:SetLabel(PK.Frames:IsLocked() and L["Unlock frames"] or L["Lock frames"])
	end
	c.buttons(lock, NC:CreateButton(parent, L["Reset layout"], function()
		PK.Frames:ResetPositions()
	end, 150), NC:CreateButton(parent, L["Movers tab"], function()
		NC:OpenSettings("movers")
	end))
	c.note(L["Unlocking shows every Nyte addon's frames. Positions and sizes are saved per spec; Reset layout resets this addon's frames for the current spec."])
	c.note(L["Percent of normal size, saved per spec. Shift + mouse wheel over a slider steps it; or unlock frames and scroll over a box."])
end

local function addProfile(c, parent)
	local NC = PK.NC
	c.header(L["Profile"])
	local current = c.line()
	redraw[#redraw + 1] = function()
		current:SetText(L["Current profile: |cffffffff%s|r"]:format(tostring(PK.Config:GetProfileName())))
	end
	c.buttons(NC:CreateButton(parent, L["Export"], exportProfile, 100),
		NC:CreateButton(parent, L["Import"], importProfile, 100),
		confirmButton(parent, L["Reset profile"], function()
			PK.Config:ResetProfile()
			PK:Print(L["profile reset to defaults."])
		end, 130),
		NC:CreateButton(parent, L["Profiles tab"], function()
			NC:OpenSettings("profiles")
		end))
	c.note(L["Profiles are shared by every Nyte addon: switch, copy or create them in the Profiles tab. Reset profile only resets this addon's settings (click twice)."]
		.. " " .. L["Export your profile now and then: the Forever beta has a reported bug where saved settings can reset on a fresh client start. Type /ptk help for all commands."])
end

-- Below a section's checkboxes, where it has more than those.
local EXTRA = {}

function EXTRA.seals(c, parent)
	c.place(PK.NC:CreateDropdown(parent, L["Echo look"], function()
		return { { value = "suns", text = L["Glowing suns"] }, { value = "icon", text = L["Icon with glow"] },
			{ value = "crest", text = L["Holy crest"] }, { value = "medallion", text = L["Seal of Judgement"] },
			{ value = "wrath", text = L["Avenging Wrath"] }, { value = "libram", text = L["Libram of Vengeance"] },
			{ value = "scales", text = L["Scales of Justice"] }, { value = "helm", text = L["Crusader's Helm"] } }
	end, function()
		return PK.EchoDisplay.Picked()
	end, function(v)
		ms("SealTracker").echoLook = v
		PK:Fire("PK_SETTINGS_CHANGED")
	end, 330))
	c.place(PK.NC:CreateDropdown(parent, L["Crest weapon"], function()
		return { { value = "hammer", text = L["Hammer"] }, { value = "axe", text = L["Battle axe"] },
			{ value = "sword", text = L["Sword"] } }
	end, function()
		return ms("SealTracker").crestWeapon
	end, function(v)
		ms("SealTracker").crestWeapon = v
		PK:Fire("PK_SETTINGS_CHANGED")
	end, 330))
end

function EXTRA.cooldowns(c, parent)
	c.note(L["Edit this spec's cooldown bar with /ptk cd (list, add, remove, reset)."])
end

function EXTRA.blessings(c, parent)
	c.buttons(PK.NC:CreateButton(parent, L["Blessing assignments"], function()
		PK.BlessingGrid:Toggle()
	end, 200), PK.NC:CreateButton(parent, L["Backup order"], function()
		PK.BackupOrder:Toggle()
	end, 200))
end

local function buildSection(parent, section)
	local f = CreateFrame("Frame", nil, parent)
	local c = column(f)
	if section.module then
		c.y = -4
		addSpecs(c, f, section.module, L["Turned on for"], SPEC_X, SPEC_W)
		c.header(L["Options"])
		addOptions(c, f, section.options)
		if EXTRA[section.key] then
			EXTRA[section.key](c, f)
		end
		if section.sounds then
			c.header(L["Sounds"])
			addSounds(c, f, section.sounds)
		end
		addSizes(c, f, section.frames)
	else
		addSpecMode(c, f)
		c.note(L["Each feature has its own section above. A dimmed one is turned off for your current spec."])
		c.header(L["Sounds"])
		addOptions(c, f, section.options)
		addOwnSoundsNote(c)
		addFrames(c, f)
		addProfile(c, f)
	end
	f:SetSize(W, -c.y)
	return f
end

-- The same settings on one long page, in the order they had before sections.
local function buildClassic(parent)
	local f = CreateFrame("Frame", nil, parent)
	local c = column(f)
	addSpecMode(c, f)
	c.header(L["Modules per spec"])
	for _, module in ipairs(Presets.MODULES) do
		addSpecs(c, f, module, Presets.MODULE_LABELS[module], 230, 110)
	end
	addFrames(c, f)
	addSizes(c, f, Presets.FRAMES)
	c.header(L["Options"])
	local sounds = {}
	for _, section in ipairs(S.SECTIONS) do
		addOptions(c, f, section.options, section.module and section.label .. ": ")
		if EXTRA[section.key] then
			EXTRA[section.key](c, f)
		end
		for key in pairs(section.sounds or {}) do
			sounds[key] = true
		end
	end
	c.header(L["Sounds"])
	addSounds(c, f, sounds)
	addOwnSoundsNote(c)
	addProfile(c, f)
	f:SetSize(W, -c.y)
	return f
end

local function scrollToTop()
	if page.nyteScrollBy then
		page.nyteScrollBy(100000)
	end
end

-- No height returned: NyteCore measures what is shown, so each section
-- scrolls only as far as it needs.
local function Build(parent)
	local NC = PK.NC
	local gap = NC.style.gap
	local title = NC:CreateText(parent, PK.displayName .. "  " .. PK.Theme.Color("dim", "v" .. tostring(PK.version)))
	title:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
	S.classicCheck = NC:CreateCheck(parent, L["Everything on one page"], function()
		return PK.profile.classicSettings
	end, function(v)
		PK.profile.classicSettings = v
		S:Refresh()
		scrollToTop()
	end, 200)
	S.classicCheck:SetPoint("TOPLEFT", parent, "TOPLEFT", W - 200, 2)

	S.nav = CreateFrame("Frame", nil, parent)
	S.nav:SetSize(W, NC.style.buttonHeight)
	S.nav:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -22)
	local width = (W - (#S.SECTIONS - 1) * gap) / #S.SECTIONS
	for i, section in ipairs(S.SECTIONS) do
		local b = NC:CreateButton(S.nav, section.label, function()
			S:ShowSection(section.key)
		end, width)
		b:SetPoint("TOPLEFT", S.nav, "TOPLEFT", (i - 1) * (width + gap), 0)
		redraw[#redraw + 1] = function()
			local off = section.module and not PK.Config:IsModuleEnabled(section.module, SP:GetSpec())
			mark(b, off and PK.Theme.Color("dim", section.label) or section.label, section.key == currentSection)
		end
		local f = buildSection(parent, section)
		f:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -22 - NC.style.buttonHeight - gap)
		S.frames[section.key] = f
	end
	S.classic = buildClassic(parent)
	S.classic:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -22)
end

-- Switches the open section (a key from S.SECTIONS), back at its top.
function S:ShowSection(key)
	if not self.frames[key] then
		return
	end
	currentSection = key
	self:Refresh()
	scrollToTop()
end

-- Shows the chosen layout and section, and redraws the labels and buttons
-- that aren't NyteCore value widgets.
local function refreshPage()
	if not page or not PK.profile then
		return
	end
	local classic = PK.profile.classicSettings == true
	S.nav:SetShown(not classic)
	S.classic:SetShown(classic)
	for key, f in pairs(S.frames) do
		f:SetShown(not classic and key == currentSection)
	end
	for _, fn in ipairs(redraw) do
		fn()
	end
end

-- Called after anything the page shows changes: re-reads every widget when
-- the Nyte window is open (NyteCore then calls refreshPage).
function S:Refresh()
	if not page then
		return
	end
	if PK.NC and PK.NC.RefreshSettings then
		PK.NC:RefreshSettings()
	end
	refreshPage()
end

local function register()
	local ok, err = PK.NC:RegisterModule(S.MODULE_ID, {
		title = "Paladin",
		order = 30,
		build = function(parent)
			page = parent
			return Build(parent)
		end,
		refresh = refreshPage,
	}, PK.Config.ncdb)
	if not ok then
		PK:Print("couldn't add the settings tab: " .. tostring(err))
	end
end

-- Opens the Nyte window on this addon's tab (after combat if needed).
function S:Open()
	if PK.Compat.InCombat() then
		PK:Print(L["settings will open when combat ends."])
		PK.CombatQueue:Run("openSettings", function()
			S:Open()
		end)
		return
	end
	if PK.NC and PK.NC:OpenSettings(S.MODULE_ID) then
		S.openCount = S.openCount + 1
	end
end

local function refresh()
	S:Refresh()
end
PK:On("PK_READY", S, register)
PK:On("PK_SPEC_EVALUATED", S, refresh)
PK:On("PK_PROFILE_CHANGED", S, refresh)
PK:On("PK_MODULES_CHANGED", S, refresh)
PK:On("PK_LOCK_CHANGED", S, refresh)
PK:On("PK_SETTINGS_CHANGED", S, refresh)
PK:On("PK_LAYOUT_CHANGED", S, refresh)
PK:On("PK_SPEC_CHANGED", S, refresh)

PK:RegisterCommand("config", function()
	S:Open()
end, L["open settings (same as /ptk)"])
PK:RegisterCommand("export", exportProfile, L["export your profile as a text string"])
PK:RegisterCommand("import", importProfile, L["import a profile string"])
