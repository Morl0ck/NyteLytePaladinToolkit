local _, PK = ...

-- SavedVariables layout, profiles (through NyteCore's NewDB), defaults,
-- migration and profile export/import.
--
-- NyteLytePaladinToolkitDB = {
--   schema, chars = { ["Name - realm"] = profileName }, global = {},  -- NyteCore's
--   profiles = { Default = { specMode, locked, modules, layout, cooldownLists, alerts, blessing } },
--   version = 5, profileKeys = { [GUID] = profileName },  -- from before NyteCore, kept
--   nyteCoreMigration = 1,
--   meta, probe, probeCombat, errors, debugLog, debug  -- diagnostics, not part of profiles
-- }
-- NyteLytePaladinToolkitBackup: a one-time copy of the settings from before
-- NyteCore. NyteLytePaladinToolkitCharDB: NyteCore's character backup.
--
-- Messages fired: PK_PROFILE_CHANGED (profile swapped, reset or imported),
-- PK_MODULES_CHANGED (a module toggle changed), PK_LAYOUT_CHANGED.

local Presets = PK.Presets
local Config = {}
PK.Config = Config

local DB_VERSION = 5
Config.DB_VERSION = DB_VERSION

-- Table helpers ----------------------------------------------------------------------

local function isArray(t)
	return type(t) == "table" and t[1] ~= nil
end

local function deepCopy(v)
	if type(v) ~= "table" then
		return v
	end
	local out = {}
	for k, val in pairs(v) do
		out[k] = deepCopy(val)
	end
	return out
end
Config.DeepCopy = deepCopy

-- Adds any keys missing from target, never overwriting what's there. Lists
-- (like cooldown lists) are treated as one value so removed entries stay removed.
local function fillDefaults(target, defaults)
	for k, v in pairs(defaults) do
		if target[k] == nil then
			target[k] = deepCopy(v)
		elseif type(v) == "table" and type(target[k]) == "table" and not isArray(v) then
			fillDefaults(target[k], v)
		end
	end
	return target
end
Config.FillDefaults = fillDefaults

-- Keeps only keys that exist in defaults with a matching type. An empty
-- defaults table or a list means "free-form": the imported table is kept whole.
local function sanitize(imported, defaults)
	local out = {}
	for k, v in pairs(imported) do
		local d = defaults[k]
		if d ~= nil and type(v) == type(d) then
			if type(v) == "table" and next(d) ~= nil and not isArray(d) then
				out[k] = sanitize(v, d)
			else
				out[k] = deepCopy(v)
			end
		end
	end
	return out
end

-- Defaults ------------------------------------------------------------------------------

function Config.BuildDefaults()
	local layout = {}
	for _, spec in ipairs({ "holy", "prot", "ret" }) do
		layout[spec] = Presets.LayoutFor(spec)
	end
	return {
		specMode = "auto",
		locked = true,
		classicSettings = false, -- the settings tab: true = one long page, false = sections
		modules = deepCopy(Presets.modules),
		layout = layout,
		cooldownLists = deepCopy(Presets.cooldownLists),
		alerts = {
			sound = true,
			expiringThresholdSec = 120,
			-- Which sound each warning plays (Core/Sounds.lua).
			sounds = { missing = "RAID_WARNING", readyCheck = "RAID_WARNING", seal = "RAID_WARNING",
				rf = "RAID_WARNING", rebuff = "RAID_WARNING" },
		},
		moduleSettings = deepCopy(Presets.moduleSettings),
		-- assignments: { [paladin] = row } (see Logic/Blessings.lua)
		-- backupOrder: { [CLASS] = { blessing keys } }, only for changed classes
		blessing = { assignments = {}, autoSuggest = true, refreshMinutes = 5, backupOrder = {} },
	}
end

local function sameList(a, b)
	if type(a) ~= "table" or #a ~= #b then
		return false
	end
	for i = 1, #b do
		if a[i] ~= b[i] then
			return false
		end
	end
	return true
end

-- Migration --------------------------------------------------------------------------------

-- Upgrades an older saved-variables table in place. Add a step per version bump.
function Config.Migrate(db)
	local v = tonumber(db.version) or 0
	if v < 1 then
		db.profileKeys = db.profileKeys or {}
		db.profiles = db.profiles or {}
		v = 1
	end
	if v < 2 then
		-- Holy default list changed (HoJ added, Cleanse/Purify group-only):
		-- upgrade profiles still using an old default, leave edited ones alone.
		for _, profile in pairs(db.profiles) do
			Config.UpgradeDefaultLists(profile)
		end
		v = 2
	end
	if v < 3 then
		-- Prot/Ret default lists changed (Tank Kit took over Prot's rotation).
		for _, profile in pairs(db.profiles) do
			Config.UpgradeDefaultLists(profile)
		end
		v = 3
	end
	if v < 4 then
		-- Tank Kit gained Holy Shield (a real Forever talent).
		for _, profile in pairs(db.profiles) do
			local tk = type(profile) == "table" and profile.moduleSettings and profile.moduleSettings.TankKit
			if tk then
				for _, old in ipairs(Presets.previousTankKitSpells) do
					if sameList(tk.spells, old) then
						tk.spells = deepCopy(Presets.moduleSettings.TankKit.spells)
					end
				end
			end
		end
		v = 4
	end
	if v < 5 then
		-- Buff Sentinel's default spot overlapped the Seal Tracker: raise it,
		-- but only where the player never moved it.
		for _, profile in pairs(db.profiles) do
			local layout = type(profile) == "table" and profile.layout
			for _, spec in pairs(type(layout) == "table" and layout or {}) do
				local l = type(spec) == "table" and spec.BuffSentinel
				if type(l) == "table" and (l.point or "CENTER") == "CENTER" and l.x == 0 and l.y == -120 then
					l.y = -110
				end
			end
		end
		v = 5
	end
	db.version = v
	return db
end

-- Replaces a spec's cooldown list with the current default if it exactly
-- matches an earlier default (i.e. the player never edited it).
function Config.UpgradeDefaultLists(profile)
	local lists = type(profile) == "table" and profile.cooldownLists
	if type(lists) ~= "table" then
		return
	end
	for spec, olds in pairs(Presets.previousCooldownLists) do
		for _, old in ipairs(olds) do
			if sameList(lists[spec], old) then
				lists[spec] = deepCopy(Presets.cooldownLists[spec])
			end
		end
	end
end

-- Setup -------------------------------------------------------------------------------------
--
-- Settings live in NyteCore's NewDB: profiles are shared by every Nyte addon
-- (switched together in the Profiles tab), and each addon keeps its own
-- settings under the profile name. NyteCore uses the file layout this addon
-- always had ({ profiles = { [name] = profile } }), so profiles carry over as
-- they are. Two things move:
--   * which profile a character uses: this addon keyed it by GUID
--     (profileKeys); NyteCore keys it "Name - realm" (chars).
--   * the character backup: this addon kept it in CharDB.profile; NyteCore
--     keeps it in CharDB.backup.
-- Old keys are never removed. Before the first NyteCore load the settings
-- part of the file is copied to NyteLytePaladinToolkitBackup (once).

Config.NYTECORE_MIGRATION = 1 -- acct.nyteCoreMigration when done
-- NyteCore profile schema; steps up to DB_VERSION 5 are Config.Migrate.
-- 2: frame positions move to NyteCore's movers (Config.LayoutToMovers).
Config.SCHEMA = 2

-- Copies the settings (not the diagnostics) to the backup variable. Never
-- overwrites an existing backup. Returns true when it wrote one.
function Config.BackupLegacy(acct, char)
	if type(NyteLytePaladinToolkitBackup) == "table" then
		return false
	end
	NyteLytePaladinToolkitBackup = {
		takenAt = time and time() or 0,
		addonVersion = PK.version,
		reason = "settings before the move to NyteCore",
		version = acct.version,
		profileKeys = deepCopy(acct.profileKeys),
		profiles = deepCopy(acct.profiles),
		character = type(char) == "table" and deepCopy(char) or nil,
	}
	return true
end

-- Gets the saved variables ready for NewDB. Runs at every login before the
-- db binds; running it again changes nothing.
--   acct: NyteLytePaladinToolkitDB, char: NyteLytePaladinToolkitCharDB,
--   coreKey: NyteCore's key for this character (nil on cores without one),
--   guid: this character's GUID (the old key).
function Config.PrepareForNyteCore(acct, char, coreKey, guid)
	if type(acct) ~= "table" then
		return
	end
	if type(acct.profiles) ~= "table" then
		-- fresh install (or the account file didn't load): NewDB builds it.
		-- Nothing old to back up or migrate.
		if acct.version == nil then
			acct.version = DB_VERSION
		end
	else
		if (tonumber(acct.nyteCoreMigration) or 0) < Config.NYTECORE_MIGRATION then
			Config.BackupLegacy(acct, char)
		end
		Config.Migrate(acct) -- older pre-NyteCore steps; nothing to do at version 5
		-- This character's profile: carry the GUID entry over to NyteCore's key.
		local keys = acct.profileKeys
		local old = type(keys) == "table" and guid and keys[guid]
		if coreKey and type(old) == "string" and type(acct.profiles[old]) == "table" then
			if type(acct.chars) ~= "table" then
				acct.chars = {}
			end
			if acct.chars[coreKey] == nil then
				acct.chars[coreKey] = old
			end
		end
	end
	if (tonumber(acct.nyteCoreMigration) or 0) < Config.NYTECORE_MIGRATION then
		acct.nyteCoreMigration = Config.NYTECORE_MIGRATION
	end
	-- The old character backup becomes NyteCore's (used if the account file
	-- fails to load). The old copy stays where it was.
	if type(char) == "table" and char.backup == nil and type(char.profile) == "table" then
		char.backup = deepCopy(char.profile)
	end
end

-- NewDB fills the defaults (NyteCore 0.8.0 keeps a list as one value, so
-- entries removed from cooldown lists stay removed). The same fill runs here
-- too, so a running NyteCore without that rule can't refill them.
local function adopt(db)
	PK.profile = fillDefaults(db.profile, Config.BuildDefaults())
	Config.profileName = db.profileName
end

-- Called from startup once NyteCore is ready.
function Config:Bind(NC)
	local guid = PK.Compat.UnitGUID("player")
	local coreKey = type(NC.CharKey) == "function" and NC.CharKey() or nil
	Config.PrepareForNyteCore(NyteLytePaladinToolkitDB, NyteLytePaladinToolkitCharDB, coreKey, guid)
	local db = NC:NewDB("NyteLytePaladinToolkit", Config.BuildDefaults(), {
		schema = Config.SCHEMA,
		migrations = {
			[2] = function(profile)
				Config.LayoutToMovers(profile)
			end,
		},
		validate = Config.ValidateImport,
		legacyImport = Config.LegacyImport,
		-- no longer read (positions and the lock live in NyteCore)
		exportOmit = { "layout", "locked" },
	})
	self.ncdb = db
	db:RegisterCallback(function(_, event)
		adopt(db)
		if event ~= "rename" then
			PK:Fire("PK_PROFILE_CHANGED")
		end
	end)
	db:OnReady(adopt)
	if db.restoredFromCharacter and PK.svState then
		PK.svState.restoredFromCharacter = true
	end
	return db
end

-- Until NyteCore is ready (PLAYER_LOGIN) PK.profile is a plain defaults
-- table, so nothing reading it early can fail. Nothing written to it is kept.
PK:On("PK_DB_READY", Config, function()
	PK.profile = Config.BuildDefaults()
end)

function Config:GetProfileName()
	return self.ncdb and self.ncdb:GetProfileName() or self.profileName
end

function Config:ListProfiles()
	return self.ncdb and self.ncdb:ListProfiles() or {}
end

-- Switches this addon only (the Profiles tab switches every Nyte addon).
function Config:SetProfile(name)
	return self.ncdb:SetProfile(name)
end

function Config:ResetProfile()
	return self.ncdb:ResetProfile()
end

-- Modules -----------------------------------------------------------------------------------

function Config:IsModuleEnabled(module, spec)
	local m = PK.profile and PK.profile.modules[spec]
	return m and m[module] == true or false
end

function Config:SetModuleEnabled(module, spec, enabled)
	local m = PK.profile.modules[spec]
	if m then
		m[module] = enabled and true or false
		PK:Fire("PK_MODULES_CHANGED", module, spec)
	end
end

-- Layout ------------------------------------------------------------------------------------
-- Frame positions and sizes belong to NyteCore's movers (UI/Frames.lua),
-- saved in this profile's nyteMovers as "lyte:<Module>@<spec>". The old
-- profile.layout table is kept as it was (never removed) but no longer read.

-- Frame size, 50% to 200% in 5% steps.
Config.SCALE_MIN, Config.SCALE_MAX, Config.SCALE_STEP = 0.5, 2, 0.05

function Config.ClampScale(scale)
	if type(scale) ~= "number" or scale ~= scale then
		return 1
	end
	scale = math.max(Config.SCALE_MIN, math.min(Config.SCALE_MAX, scale))
	return math.floor(scale / Config.SCALE_STEP + 0.5) * Config.SCALE_STEP
end

-- Profile schema 2: copies saved positions (profile.layout[spec][module] =
-- { point, x, y, scale }, the frame's center offset from the screen center
-- in UIParent units) to NyteCore's mover store, which uses the same units,
-- so nothing moves. Entries already there are left alone; layout stays.
function Config.LayoutToMovers(profile)
	local layout = type(profile) == "table" and profile.layout
	if type(layout) ~= "table" then
		return
	end
	for spec, modules in pairs(layout) do
		if PK.SpecDecision.IsSpec(spec) and type(modules) == "table" then
			for module, l in pairs(modules) do
				if type(module) == "string" and type(l) == "table" and type(l.x) == "number" and type(l.y) == "number"
					and (l.point == nil or l.point == "CENTER") then
					if type(profile.nyteMovers) ~= "table" then
						profile.nyteMovers = {}
					end
					local key = "lyte:" .. module .. "@" .. spec
					if profile.nyteMovers[key] == nil then
						local pos = { x = math.floor(l.x + 0.5), y = math.floor(l.y + 0.5) }
						if type(l.scale) == "number" then
							pos.scale = Config.ClampScale(l.scale)
						end
						profile.nyteMovers[key] = pos
					end
				end
			end
		end
	end
end

-- Module options ------------------------------------------------------------------------------

function Config:GetModuleSettings(module)
	return PK.profile.moduleSettings[module]
end

-- Export / import ------------------------------------------------------------------------------
-- Strings come from NyteCore (Core:Export: "NYTE<format>:..." with a version
-- header, the same as every Nyte addon's Profiles tab). Strings from before
-- NyteCore ("NLPT:1:...") still import through LegacyImport.

local MOVER_KEY = "^lyte:%a+@?%a*$"
local POINTS = { TOPLEFT = true, TOP = true, TOPRIGHT = true, LEFT = true, CENTER = true, RIGHT = true,
	BOTTOMLEFT = true, BOTTOM = true, BOTTOMRIGHT = true }

-- Keeps only this addon's well-formed mover positions (sizes clamped).
function Config.CleanMovers(movers)
	if type(movers) ~= "table" then
		return nil
	end
	local out
	for key, pos in pairs(movers) do
		if type(key) == "string" and key:match(MOVER_KEY) and type(pos) == "table"
			and type(pos.x) == "number" and type(pos.y) == "number" and pos.x == pos.x and pos.y == pos.y
			and math.abs(pos.x) < 10000 and math.abs(pos.y) < 10000 then
			local clean = { x = pos.x, y = pos.y }
			if type(pos.point) == "string" and POINTS[pos.point] then
				clean.point = pos.point
			end
			if type(pos.scale) == "number" then
				clean.scale = Config.ClampScale(pos.scale)
			end
			out = out or {}
			out[key] = clean
		end
	end
	return out
end

-- NewDB validate: what an imported profile may contain. Unknown keys and
-- wrong types are dropped, missing values come from the defaults.
function Config.ValidateImport(profile)
	local defaults = Config.BuildDefaults()
	local clean = sanitize(profile, defaults)
	local movers = Config.CleanMovers(profile.nyteMovers)
	if next(clean) == nil and not movers then
		return nil, PK.L["the string didn't contain any Paladin Toolkit settings"]
	end
	if not PK.SpecDecision.IsSpec(clean.specMode) and clean.specMode ~= "auto" then
		clean.specMode = nil
	end
	fillDefaults(clean, defaults)
	clean.nyteMovers = movers
	clean._schema = profile._schema
	return clean
end

-- NewDB legacyImport: an "NLPT:1:..." string from before NyteCore. It is a
-- schema 1 profile, so its frame positions move to NyteCore's movers.
function Config.LegacyImport(str)
	local tbl, err = PK.Serializer.Decode(str)
	if not tbl then
		return nil, PK.L[tostring(err)]
	end
	tbl._schema = 1
	tbl.nyteMovers = nil
	return tbl
end

function Config:ExportProfile()
	if not self.ncdb then
		return nil, "settings aren't loaded yet."
	end
	return self.ncdb:ExportProfile()
end

-- Replaces the current profile with an imported string (a NYTE string from
-- any Nyte Profiles tab or /ptk export, or an old NLPT string).
-- Returns true, or false and a user-readable reason.
function Config:ImportProfile(str)
	if not self.ncdb then
		return false, "settings aren't loaded yet."
	end
	local name, err = self.ncdb:ImportProfile(str, nil, { into = "current" })
	if not name then
		return false, err
	end
	return true
end

-- What an import would change: count and the first few setting names, or
-- nil + reason.
function Config:PreviewImport(str)
	if not self.ncdb then
		return nil, "settings aren't loaded yet."
	end
	return self.ncdb:PreviewImport(str)
end
