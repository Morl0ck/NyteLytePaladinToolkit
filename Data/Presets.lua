local _, PK = ...

-- Per-spec defaults: which modules are on, default cooldown lists (by
-- Data/Spells.lua key), and default frame positions. Every value here is only
-- a default; the player can override all of it per spec in settings.

local Presets = {}
PK.Presets = Presets

-- Module order as shown in settings.
Presets.MODULES = { "BuffSentinel", "SealTracker", "CooldownHUD", "BlessingManager", "TankKit" }

-- Everything with its own movable frame: the modules, plus the Seal
-- Tracker's Echo stacks (Ret) and the Tank Kit's big Righteous Fury warning.
Presets.FRAMES = { "BuffSentinel", "SealTracker", "Echo", "CooldownHUD", "BlessingManager", "TankKit", "RighteousFury" }

local L = PK.L
Presets.MODULE_LABELS = {
	Echo = L["Echo stacks"],
	BuffSentinel = L["Buff Sentinel (missing buffs)"],
	SealTracker = L["Seal Tracker"],
	CooldownHUD = L["Cooldown HUD"],
	BlessingManager = L["Blessing Manager"],
	TankKit = L["Tank Kit"],
	RighteousFury = L["Righteous Fury warning"],
}

-- Short names for the frame-size rows.
Presets.SHORT_LABELS = {
	Echo = L["Echo stacks"],
	BuffSentinel = L["Buff Sentinel"],
	SealTracker = L["Seal Tracker"],
	CooldownHUD = L["Cooldown bar"],
	BlessingManager = L["Blessing buff button"],
	TankKit = L["Tank Kit"],
	RighteousFury = L["Righteous Fury warning"],
}

Presets.modules = {
	holy = { BuffSentinel = true, SealTracker = true, CooldownHUD = true, BlessingManager = true, TankKit = false },
	prot = { BuffSentinel = true, SealTracker = true, CooldownHUD = true, BlessingManager = true, TankKit = true },
	ret = { BuffSentinel = true, SealTracker = true, CooldownHUD = true, BlessingManager = true, TankKit = false },
}

-- Earlier Tank Kit spell lists (see Config.Migrate).
Presets.previousTankKitSpells = {
	{ "JUDGEMENT", "CONSECRATION", "HOLY_STRIKE", "HAMMER_OF_JUSTICE", "TEMPLARS_BULWARK" },
}

-- Earlier default lists, so a migration can upgrade profiles that never changed them.
Presets.previousCooldownLists = {
	holy = {
		{ "HOLY_SHOCK", "DIVINE_FAVOR", "LAY_ON_HANDS", "DIVINE_SHIELD", "BLESSING_PROTECTION",
			"BLESSING_FREEDOM", "CLEANSE", "PURIFY", "CONSECRATION", "HOLY_STRIKE", "LIGHTS_VIGIL" },
	},
	prot = {
		{ "JUDGEMENT", "CONSECRATION", "HOLY_STRIKE", "HAMMER_OF_JUSTICE", "TEMPLARS_BULWARK",
			"LAY_ON_HANDS", "BLESSING_PROTECTION", "DIVINE_PROTECTION", "DIVINE_SHIELD" },
	},
	ret = {
		{ "HOLY_STRIKE", "JUDGEMENT", "HAMMER_OF_WRATH", "EXORCISM", "CONSECRATION",
			"HAMMER_OF_JUSTICE", "REPENTANCE", "LAY_ON_HANDS" },
	},
}

Presets.cooldownLists = {
	-- "@group": only shown in a party/raid (dispels matter little while solo).
	holy = { "HOLY_SHOCK", "DIVINE_FAVOR", "LAY_ON_HANDS", "DIVINE_SHIELD", "BLESSING_PROTECTION",
		"BLESSING_FREEDOM", "HAMMER_OF_JUSTICE", "CONSECRATION", "HOLY_STRIKE", "LIGHTS_VIGIL",
		"CLEANSE@group", "PURIFY@group" },
	-- Prot's core rotation (Judgement/taunt, Consecration, Holy Strike, HoJ,
	-- Templar's Bulwark) is shown big in the Tank Kit, so it isn't repeated here.
	prot = { "LAY_ON_HANDS", "DIVINE_PROTECTION", "DIVINE_SHIELD", "BLESSING_PROTECTION",
		"BLESSING_FREEDOM", "CLEANSE@group", "PURIFY@group" },
	ret = { "HOLY_STRIKE", "JUDGEMENT", "HAMMER_OF_WRATH", "EXORCISM", "CONSECRATION", "CRUSADE",
		"HAMMER_OF_JUSTICE", "REPENTANCE", "LAY_ON_HANDS", "CLEANSE@group", "PURIFY@group" },
}

-- Default anchor positions (offsets from the screen center, UIParent units).
Presets.layout = {
	BuffSentinel = { point = "CENTER", x = 0, y = -110, scale = 1 }, -- was -120: touched the Seal Tracker
	SealTracker = { point = "CENTER", x = 0, y = -150, scale = 1 },
	CooldownHUD = { point = "CENTER", x = 0, y = -198, scale = 1 }, -- was -190: touched the proc timers and the suns
	BlessingManager = { point = "CENTER", x = 300, y = 0, scale = 1 },
	TankKit = { point = "CENTER", x = 0, y = 120, scale = 1 },
	RighteousFury = { point = "CENTER", x = 0, y = 172, scale = 1 }, -- right above the Tank Kit's own spot
}

-- Per-spec tweaks on top of Presets.layout.
Presets.layoutOverrides = {
	holy = { SealTracker = { scale = 0.8 } }, -- Seal matters less for Holy: smaller
}

-- Full default layout for one spec.
function Presets.LayoutFor(spec)
	local out = {}
	for module, l in pairs(Presets.layout) do
		local copy = {}
		for k, v in pairs(l) do
			copy[k] = v
		end
		local o = Presets.layoutOverrides[spec] and Presets.layoutOverrides[spec][module]
		if o then
			for k, v in pairs(o) do
				copy[k] = v
			end
		end
		out[module] = copy
	end
	return out
end

-- Module options (per profile, shared by all specs).
Presets.moduleSettings = {
	BuffSentinel = {
		showAll = false, -- also show buffs that are fine, not just problems
		checkSeal = true,
		checkAura = true,
		checkDuplicateAura = true, -- warn when another paladin runs the same Aura
		checkBlessing = true, -- warn if you have no Blessing at all
		checkOath = true, -- Holy: Oath of Light missing, or not on the tank
		checkVigil = false, -- Holy (opt-in): Light's Vigil timer, red in combat when none is up
		rfSpecs = { holy = false, prot = true, ret = false }, -- warn about Righteous Fury in these specs
		iconSize = 32,
	},
	SealTracker = {
		showBar = true,
		showSwing = true, -- thin bar under it: time to your next auto-attack
		iconSize = 30,
		showEcho = true, -- Unsealed Wrath's Echo stacks (Ret), in their own frame
		echoLook = "suns", -- "suns" (three that light up), "icon" (the game's icon with a glow) or "crest" / "medallion" / "wrath" / "libram" / "scales" / "helm"
		crestWeapon = "hammer", -- "hammer" | "axe" | "sword"
		crestIcon = false, -- the Seal's spell icon in the crest instead of its color and a cross
		crestAnimate = true, -- the crest's pieces move as they arrive
		crestStamp = true, -- the first one too (needs crestAnimate)
		crestDown = false, -- the crest's weapon upside down
		echoPrompt = true, -- "Switch" / "Attack" above the Echo stacks
		showProcs = true, -- proc stacks next to the Seal: Vengeance, Infusion of Light, Holy Shield
		warnSeconds = 5, -- in combat, warn this long before the Seal runs out (0 = off)
		warnSound = false,
		holySealReminders = false, -- Holy (opt-in): Seal of Light on bosses, Seal of Wisdom at low mana
		holyManaPercent = 35, -- the low-mana line for the Seal of Wisdom reminder
	},
	BlessingManager = {
		showWhenSolo = true, -- show the buff button when not in a group
		refreshLowest = true, -- when nobody needs a Blessing, target the lowest timer
		postCombatAlert = true, -- after a fight, flag new Blessing needs (deaths, dispels)
		combatCycle = true, -- in combat, each press moves on to the next person in the pre-pull queue
		useGreater = false, -- in a party/raid, cast Greater Blessings (when known)
		backupBlessing = true, -- another paladin already gave yours: give the next best one
		greaterSolo = false, -- with useGreater: also on yourself when not in a group
		warnOverlap = true, -- warn when you give a class the same Blessing as another paladin
		prepullMinutes = 10, -- ready check / "/ptk buffs": warn about Blessings ending this soon
		buttonSize = 40,
	},
	TankKit = {
		iconSize = 44,
		spells = { "JUDGEMENT", "HOLY_SHIELD", "CONSECRATION", "HOLY_STRIKE", "HAMMER_OF_JUSTICE", "TEMPLARS_BULWARK" },
		rfWarning = true, -- big on-screen Righteous Fury warning
		rfSound = true, -- sound on zone-in / ready check if Righteous Fury is missing
		showIronCreed = true,
	},
	CooldownHUD = {
		iconSize = 36,
		spacing = 4,
		direction = "RIGHT", -- RIGHT | LEFT | DOWN | UP
		perRow = 12,
		twoRows = true, -- 8 or more icons: two even rows (5+4, 5+5, ...)
		showUnknown = false, -- show spells you haven't learned (greyed out)
		dimUnusable = true,
	},
}
