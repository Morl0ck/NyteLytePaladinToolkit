local _, PK = ...

-- The "Paladin" tab of the shared Nyte settings window (NyteCore module
-- "lyte"; /nyte, /ptk and /ptk config open it). Built from NyteCore widgets
-- only. NyteCore re-reads every widget when the tab is shown; S:Refresh()
-- redraws the open page after spec, profile, layout or setting changes.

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
local modeButtons, matrixLabels = {}, {}

local function ms(module)
	return PK.Config:GetModuleSettings(module)
end

-- Module options shown as checkboxes: { label, get(), set(value) }.
local OPTIONS = {
	{ L["Sound alerts"], function()
		return PK.profile.alerts.sound
	end, function(v)
		PK.profile.alerts.sound = v
	end },
	{ L["Buff Sentinel: also show buffs that are fine"], function()
		return ms("BuffSentinel").showAll
	end, function(v)
		ms("BuffSentinel").showAll = v
	end },
	{ L["Buff Sentinel: warn about a duplicate Aura"], function()
		return ms("BuffSentinel").checkDuplicateAura
	end, function(v)
		ms("BuffSentinel").checkDuplicateAura = v
	end },
	{ L["Buff Sentinel: Oath of Light on the tank (Holy)"], function()
		return ms("BuffSentinel").checkOath
	end, function(v)
		ms("BuffSentinel").checkOath = v
	end },
	{ L["Buff Sentinel: Light's Vigil timer (Holy)"], function()
		return ms("BuffSentinel").checkVigil
	end, function(v)
		ms("BuffSentinel").checkVigil = v
	end },
	{ L["Righteous Fury warning as Protection"], function()
		return ms("BuffSentinel").rfSpecs.prot
	end, function(v)
		ms("BuffSentinel").rfSpecs.prot = v
	end },
	{ L["Righteous Fury warning as Holy/Retribution"], function()
		return ms("BuffSentinel").rfSpecs.holy
	end, function(v)
		ms("BuffSentinel").rfSpecs.holy = v
		ms("BuffSentinel").rfSpecs.ret = v
	end },
	{ L["Seal Tracker: time bar"], function()
		return ms("SealTracker").showBar
	end, function(v)
		ms("SealTracker").showBar = v
	end },
	{ L["Seal Tracker: proc stacks (Vengeance, Infusion of Light, Holy Shield)"], function()
		return ms("SealTracker").showProcs ~= false
	end, function(v)
		ms("SealTracker").showProcs = v
	end },
	{ L["Seal Tracker: Echo stacks (Ret)"], function()
		return ms("SealTracker").showEcho
	end, function(v)
		ms("SealTracker").showEcho = v
	end },
	{ L["Tank Kit: big Righteous Fury warning"], function()
		return ms("TankKit").rfWarning
	end, function(v)
		ms("TankKit").rfWarning = v
	end },
	{ L["Tank Kit: Righteous Fury sound (zone-in, ready check)"], function()
		return ms("TankKit").rfSound
	end, function(v)
		ms("TankKit").rfSound = v
	end },
	{ L["Blessing buff button when solo"], function()
		return ms("BlessingManager").showWhenSolo
	end, function(v)
		ms("BlessingManager").showWhenSolo = v
	end },
	{ L["Buff button: refresh the lowest timer when nobody needs it"], function()
		return ms("BlessingManager").refreshLowest
	end, function(v)
		ms("BlessingManager").refreshLowest = v
	end },
	{ L["Buff button: Greater Blessings in a party or raid"], function()
		return ms("BlessingManager").useGreater
	end, function(v)
		PK.modules.BlessingManager:SetUseGreater(v)
	end },
	{ L["Buff button: Greater Blessings on yourself when solo too"], function()
		return ms("BlessingManager").greaterSolo
	end, function(v)
		ms("BlessingManager").greaterSolo = v
		if v and not ms("BlessingManager").useGreater then
			PK.modules.BlessingManager:SetUseGreater(true) -- it needs both
		end
	end },
	{ L["Warn when another paladin gives a class the same Blessing as you"], function()
		return ms("BlessingManager").warnOverlap ~= false
	end, function(v)
		ms("BlessingManager").warnOverlap = v
	end },
	{ L["Buff button: move on to the next person in combat"], function()
		return ms("BlessingManager").combatCycle
	end, function(v)
		ms("BlessingManager").combatCycle = v
	end },
	{ L["Buff button: alert after combat when someone needs a rebuff"], function()
		return ms("BlessingManager").postCombatAlert
	end, function(v)
		ms("BlessingManager").postCombatAlert = v
	end },
	{ L["Seal Tracker: warn in the last 5 seconds (combat)"], function()
		return (ms("SealTracker").warnSeconds or 0) > 0
	end, function(v)
		ms("SealTracker").warnSeconds = v and 5 or 0
	end },
	{ L["Holy: Seal reminders (Light on bosses, Wisdom at low mana)"], function()
		return ms("SealTracker").holySealReminders
	end, function(v)
		ms("SealTracker").holySealReminders = v
	end },
	{ L["Seal Tracker: warning sound"], function()
		return ms("SealTracker").warnSound
	end, function(v)
		ms("SealTracker").warnSound = v
	end },
	{ L["Cooldown HUD: show unlearned spells"], function()
		return ms("CooldownHUD").showUnknown
	end, function(v)
		ms("CooldownHUD").showUnknown = v
	end },
	{ L["Cooldown HUD: vertical"], function()
		return ms("CooldownHUD").direction == "DOWN"
	end, function(v)
		ms("CooldownHUD").direction = v and "DOWN" or "RIGHT"
	end },
	{ L["Cooldown HUD: two rows at 8+ spells"], function()
		return ms("CooldownHUD").twoRows
	end, function(v)
		ms("CooldownHUD").twoRows = v
	end },
}
local statusText, lockButton, profileText, scaleHeader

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

local function Build(parent)
	local NC = PK.NC
	local st = NC.style
	local y = 0
	local function place(w, x, gap)
		w:SetPoint("TOPLEFT", parent, "TOPLEFT", x or 0, y)
		y = y - (w:GetHeight() or 20) - (gap or st.gap)
		return w
	end
	local function note(str)
		local fs = NC:CreateText(parent, str, "small", "textDim")
		fs:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, y)
		fs:SetWidth(W)
		fs:SetJustifyH("LEFT")
		local h = fs.GetStringHeight and fs:GetStringHeight()
		y = y - (type(h) == "number" and h > 0 and h or 14) - 10
		return fs
	end
	local function section(str)
		y = y - 6
		return place(NC:CreateHeader(parent, str, W))
	end

	local title = NC:CreateText(parent, PK.displayName .. "  " .. PK.Theme.Color("dim", "v" .. tostring(PK.version)))
	title:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, y)
	y = y - 22

	-- Spec mode
	section(L["Spec"])
	for i, mode in ipairs(MODE_BUTTONS) do
		local b = NC:CreateButton(parent, SP.LABELS[mode], function()
			SP:SetMode(mode)
		end, 132)
		b:SetPoint("TOPLEFT", parent, "TOPLEFT", (i - 1) * (132 + st.gap), y)
		modeButtons[mode] = b
	end
	y = y - st.buttonHeight - st.gap
	statusText = NC:CreateText(parent, "", "small")
	statusText:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, y)
	statusText:SetWidth(W)
	statusText:SetJustifyH("LEFT")
	y = y - 18

	-- Module matrix
	section(L["Modules per spec"])
	local COL_X, COL_W = 300, 90
	for i, spec in ipairs(SPECS) do
		local fs = NC:CreateText(parent, SP.LABELS[spec], "small", "textDim")
		fs:SetPoint("TOPLEFT", parent, "TOPLEFT", COL_X + (i - 1) * COL_W, y)
	end
	y = y - 16
	for _, module in ipairs(Presets.MODULES) do
		local label = NC:CreateText(parent, "")
		label:SetPoint("TOPLEFT", parent, "TOPLEFT", 8, y - 3)
		label:SetWidth(COL_X - 16)
		label:SetJustifyH("LEFT")
		matrixLabels[module] = label
		for i, spec in ipairs(SPECS) do
			local c = NC:CreateCheck(parent, "", function()
				return PK.Config:IsModuleEnabled(module, spec)
			end, function(v)
				PK.Config:SetModuleEnabled(module, spec, v)
			end, 24)
			c:SetPoint("TOPLEFT", parent, "TOPLEFT", COL_X + (i - 1) * COL_W, y)
		end
		y = y - st.rowHeight - 4
	end

	-- Frames
	section(L["Frames"])
	lockButton = NC:CreateButton(parent, L["Unlock frames"], function()
		PK.Frames:ToggleLock()
	end, 150)
	lockButton:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, y)
	local reset = NC:CreateButton(parent, L["Reset layout"], function()
		PK.Frames:ResetPositions()
	end, 150)
	reset:SetPoint("LEFT", lockButton, "RIGHT", st.gap, 0)
	local movers = NC:CreateButton(parent, L["Movers tab"], function()
		NC:OpenSettings("movers")
	end, 120)
	movers:SetPoint("LEFT", reset, "RIGHT", st.gap, 0)
	y = y - st.buttonHeight - st.gap
	note(L["Unlocking shows every Nyte addon's frames. Positions and sizes are saved per spec; Reset layout resets this addon's frames for the current spec."])

	-- Frame sizes for the active spec (saved per spec, like positions).
	scaleHeader = section(L["Frame size"])
	local half = (W - 20) / 2
	for i, module in ipairs(Presets.FRAMES) do
		local col = (i - 1) % 2
		local s = NC:CreateSlider(parent, Presets.SHORT_LABELS[module] or module, 50, 200, 5, function()
			return math.floor(PK.Frames:GetScale(module) * 100 + 0.5)
		end, function(v)
			PK.Frames:SetScale(module, v / 100)
		end, half)
		s:SetPoint("TOPLEFT", parent, "TOPLEFT", col * (half + 20), y)
		if col == 1 or i == #Presets.FRAMES then
			y = y - 32 - st.gap - 4
		end
	end
	note(L["Percent of normal size, saved per spec. Shift + mouse wheel over a slider steps it; or unlock frames and scroll over a box."])

	-- Options
	section(L["Options"])
	for _, opt in ipairs(OPTIONS) do
		place(NC:CreateCheck(parent, opt[1], function()
			return opt[2]() and true or false
		end, function(v)
			opt[3](v and true or false)
			PK:Fire("PK_SETTINGS_CHANGED")
		end, W), 0, 2)
	end
	y = y - 4
	place(NC:CreateDropdown(parent, L["Echo look"], function()
		return { { value = "suns", text = L["Glowing suns"] }, { value = "icon", text = L["Icon with glow"] } }
	end, function()
		return ms("SealTracker").echoLook == "icon" and "icon" or "suns"
	end, function(v)
		ms("SealTracker").echoLook = v
		PK:Fire("PK_SETTINGS_CHANGED")
	end, 330))
	y = y - 4
	note(L["Edit this spec's cooldown bar with /ptk cd (list, add, remove, reset)."])

	-- Sounds: which sound each warning plays.
	section(L["Sounds"])
	for _, ev in ipairs(PK.Sounds.EVENTS) do
		local dd = NC:CreateDropdown(parent, ev.label, soundItems, function()
			return PK.Sounds:Get(ev.key).key
		end, function(v)
			PK.Sounds:Set(ev.key, v)
			PK.Sounds:Preview(PK.Sounds:Get(ev.key))
		end, 330)
		place(dd)
		local test = NC:CreateButton(parent, L["Test"], function()
			PK.Sounds:Preview(PK.Sounds:Get(ev.key))
		end, 60)
		test:SetPoint("LEFT", dd, "RIGHT", st.gap, 0)
	end
	note(L["Whether each warning plays a sound at all is set in Options."]
		.. " " .. L["Own sounds: put custom1 ... custom5 (.ogg or .mp3) in Interface\\AddOns\\NyteLytePaladinToolkit_Sounds, then restart the game."])

	-- Profile
	section(L["Profile"])
	profileText = NC:CreateText(parent, "", "small")
	profileText:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, y)
	profileText:SetWidth(W)
	profileText:SetJustifyH("LEFT")
	y = y - 18
	local export = NC:CreateButton(parent, L["Export"], exportProfile, 100)
	export:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, y)
	local import = NC:CreateButton(parent, L["Import"], importProfile, 100)
	import:SetPoint("LEFT", export, "RIGHT", st.gap, 0)
	local resetProfile = confirmButton(parent, L["Reset profile"], function()
		PK.Config:ResetProfile()
		PK:Print(L["profile reset to defaults."])
	end, 130)
	resetProfile:SetPoint("LEFT", import, "RIGHT", st.gap, 0)
	local profiles = NC:CreateButton(parent, L["Profiles tab"], function()
		NC:OpenSettings("profiles")
	end, 120)
	profiles:SetPoint("LEFT", resetProfile, "RIGHT", st.gap, 0)
	y = y - st.buttonHeight - st.gap
	note(L["Profiles are shared by every Nyte addon: switch, copy or create them in the Profiles tab. Reset profile only resets this addon's settings (click twice)."]
		.. " " .. L["Export your profile now and then: the Forever beta has a reported bug where saved settings can reset on a fresh client start. Type /ptk help for all commands."])

	return -y + 20
end

-- Redraws the labels and buttons that aren't NyteCore value widgets.
local function refreshPage()
	if not page or not PK.profile then
		return
	end
	local d = SP:GetDecision()
	local mode = PK.profile.specMode
	for m, b in pairs(modeButtons) do
		b.nyteSelected = m == mode
		b:SetLabel(m == mode and (PK.Theme.InlineIcon(PK.Theme.ICON, 12) .. " " .. SP.LABELS[m]) or SP.LABELS[m])
		if b.NyteRefresh then
			b:NyteRefresh()
		end
	end
	if d then
		statusText:SetText(L["Active: |cffffffff%s|r   (Auto %s)"]:format(SP.LABELS[d.spec],
			SP:DescribeDetection(d.detected)))
	else
		statusText:SetText("")
	end
	for module, label in pairs(matrixLabels) do
		local built = PK.modules[module] ~= nil
		label:SetText((Presets.MODULE_LABELS[module] or module)
			.. (built and "" or (" " .. PK.Theme.Color("dim", L["(coming soon)"]))))
	end
	lockButton:SetLabel(PK.Frames:IsLocked() and L["Unlock frames"] or L["Lock frames"])
	if scaleHeader and scaleHeader.text and d then
		scaleHeader.text:SetText(L["Frame size (%s)"]:format(SP.LABELS[d.spec]))
	end
	profileText:SetText(L["Current profile: |cffffffff%s|r"]:format(tostring(PK.Config:GetProfileName())))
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
