-- M1 flows, run after login by run_tests.py (mocks + addon already loaded).
local P = NyteLytePaladinToolkit
local function slash(msg)
	SlashCmdList.NYTELYTEPALADINTOOLKIT(msg)
end

-- The embedded NyteCore won the election and the addon started through it.
assert(P.NC and P.NC == _G.NyteCore and (P.NC.API or 0) >= P.NYTECORE_API_NEEDED, "started through NyteCoreReady")
assert(P.NC.embedded and P.NC.style and P.NC.StyleFrame, "embedded NyteCore with its style API")

assert(NyteLytePaladinToolkitDB.version == P.Config.DB_VERSION, "db version")
assert(NyteLytePaladinToolkitDB.chars[P.NC.CharKey()] == "Default", "profile chosen through NyteCore")
assert(P.Config.ncdb and P.Config.ncdb.ready and P.profile == P.Config.ncdb.profile, "settings live in NyteCore's db")
assert(P.NC.modules.lyte and P.NC.modules.lyte.title == "Paladin", "Paladin tab registered")
assert(P.profile and P.profile.specMode == "auto", "default spec mode")

-- The chat prefix follows the NyteCore theme (purple by default and early).
do
	local nc = P.NC
	P:Print("theme test")
	assert(MOCK.printed[#MOCK.printed]:find("|c" .. nc:Hex("accent"), 1, true) == 1, "prefix in the theme's accent")
	local old = nc.style.hex.accent
	nc.style.hex.accent = "ffff7a1a"
	P:Print("theme test")
	assert(MOCK.printed[#MOCK.printed]:find("|cffff7a1a", 1, true) == 1, "prefix follows a theme change")
	nc.style.hex.accent = old
	P.NC = nil
	P:Print("theme test")
	assert(MOCK.printed[#MOCK.printed]:find("|cff8a7dff", 1, true) == 1, "purple before NyteCore is ready")
	P.NC = nc
end

-- Spec switching
local changes = 0
P:On("PK_SPEC_CHANGED", "test", function()
	changes = changes + 1
end)
slash("prot")
assert(P.SpecProfile:GetSpec() == "prot", "manual prot")
slash("ret")
slash("auto")
assert(P.SpecProfile:GetSpec() == "holy", "auto should detect holy from Holy Shock")
assert(P.SpecProfile:GetDecision().method == "known spells", "detection method")
assert(changes == 3, "expected 3 spec changes, got " .. changes)
slash("spec")
-- Talent points (one tree, three columns by x position) beat known spells.
MOCK.traitX = { [1] = 5620, [2] = 9680 } -- node 1 in Protection, node 2 in Retribution
MOCK.traitRanks = { [1] = 5, [2] = 1 }
MOCK.fire("TRAIT_CONFIG_UPDATED", 7516683)
MOCK.runTimers()
local d = P.SpecProfile:GetDecision()
assert(d.spec == "prot" and d.method == "talent points" and d.confidence == "high",
	"talents: 5 Prot vs 1 Ret -> Prot (" .. tostring(d.spec) .. ", " .. tostring(d.method) .. ")")
MOCK.traitRanks = { [1] = 1, [2] = 1 }
MOCK.fire("TRAIT_CONFIG_UPDATED", 7516683)
MOCK.runTimers()
assert(P.SpecProfile:GetDecision().method == "known spells", "tied talents fall back to known spells")
MOCK.traitRanks, MOCK.traitX = {}, {}
MOCK.fire("TRAIT_CONFIG_UPDATED", 7516683)
MOCK.runTimers()
assert(P.SpecProfile:GetSpec() == "holy", "back to Holy")

P.SpecProfile:Cycle()
assert(P.profile.specMode == "holy", "cycle auto -> holy")
P:Off("PK_SPEC_CHANGED", "test")

-- Frames
slash("unlock")
assert(P.NC.moversUnlocked and not P.Frames:IsLocked(), "unlocked: one NyteCore mover set")
assert(P.Frames.anchors.CooldownHUD and P.NC.movers["lyte:CooldownHUD"], "anchor is a NyteCore mover")
assert(P.NC:GetMoverSet(P.Config.ncdb) == "holy", "layout set follows the spec")
slash("lock")
assert(P.Frames:IsLocked() and not P.NC.moversUnlocked, "locked")
P.NC:SetMoverPosition("lyte:CooldownHUD", 12, -40)
assert(P.profile.nyteMovers["lyte:CooldownHUD@holy"].x == 12, "position saved for this spec")
assert(P.profile.nyteMovers["lyte:CooldownHUD@prot"] == nil, "other specs untouched")
P.Config:SetModuleEnabled("TankKit", "holy", false)
P.profile.nyteMovers["lyte:TankKit@holy"] = { x = 7, y = 7 }
slash("reset")
assert(P.NC:GetMoverPosition("lyte:CooldownHUD") == nil, "position back to the default")
assert(P.profile.nyteMovers["lyte:TankKit@holy"] == nil, "reset includes frames that are off in this spec")
assert(P.Frames:GetScale("SealTracker") == 0.8 and not (P.profile.nyteMovers or {})["lyte:SealTracker@holy"],
	"Holy's smaller Seal Tracker is a per-set default, nothing saved")

-- Settings
local before = P.Settings.openCount
slash("")
slash("config")
assert(P.Settings.openCount == before + 2, "settings opened")
assert(P.NC.modules.lyte.page, "Paladin page built")
MOCK.combat = true
slash("")
assert(P.Settings.openCount == before + 2, "settings must not open in combat")
MOCK.combat = false
MOCK.fire("PLAYER_REGEN_ENABLED")
assert(P.Settings.openCount == before + 3, "settings open after combat")
P.Settings:Refresh()

-- Module toggles
P.Config:SetModuleEnabled("TankKit", "holy", true)
assert(P.Config:IsModuleEnabled("TankKit", "holy"), "toggle on")

-- Export / import
P.profile.cooldownLists.holy = { "HOLY_SHOCK" }
P.profile.alerts.expiringThresholdSec = 45
P.NC:SetMoverPosition("lyte:CooldownHUD", 21, -99)
local s = P.Config:ExportProfile()
assert(type(s) == "string" and s:find("^" .. P.NC.EXPORT_PREFIX .. "%d+:"), "export: NyteCore format with a version header")
assert(not s:find("|", 1, true), "export must not contain pipes")
P.Config:ResetProfile()
assert(#P.profile.cooldownLists.holy > 1, "reset restores preset list")
assert(P.Config:ImportProfile("  " .. s .. "\n"), "import round trip")
assert(#P.profile.cooldownLists.holy == 1, "imported list must not be refilled from defaults")
assert(P.profile.alerts.expiringThresholdSec == 45, "imported number")
assert(P.Config:IsModuleEnabled("TankKit", "holy"), "imported toggle")
assert(P.NC:GetMoverPosition("lyte:CooldownHUD") == 21, "imported frame position")
-- An old string (before NyteCore) still imports, its layout becoming mover positions.
local old = P.Serializer.Encode({ specMode = "ret", cooldownLists = { holy = { "HOLY_SHOCK", "CONSECRATION" } },
	layout = { holy = { CooldownHUD = { point = "CENTER", x = 5, y = -55, scale = 1.5 } } } })
assert(old:find("^NLPT:1:"), "old format")
assert(P.Config:ImportProfile(old), "old NLPT string imported")
assert(P.profile.specMode == "ret" and #P.profile.cooldownLists.holy == 2, "old string's settings")
assert(P.profile.nyteMovers["lyte:CooldownHUD@holy"].x == 5 and P.profile.nyteMovers["lyte:CooldownHUD@holy"].scale == 1.5,
	"old string's layout became a mover position")
P.profile.specMode = "holy"
local changes, n = P.Config:PreviewImport(s)
assert(changes and n > 0, "preview counts changes")
assert(not P.Config:PreviewImport("NYTE1:nonsense"), "bad NYTE string: clean error")
local ok, err = P.Config:ImportProfile("garbage")
assert(not ok and type(err) == "string" and err ~= "", "garbage rejected with a reason: " .. tostring(err))
local tampered = s:sub(1, -6) .. (s:sub(-5, -5) == "A" and "B" or "A") .. s:sub(-4)
ok = P.Config:ImportProfile(tampered)
assert(not ok, "tampered string rejected")
-- Unknown keys and wrong types are dropped on import.
local evil = P.Serializer.Encode({ specMode = "paladin", locked = "yes", junk = { a = 1 }, alerts = { sound = false } })
assert(P.Config:ImportProfile(evil), "partial import accepted")
assert(P.profile.specMode == "auto" and P.profile.locked == true and P.profile.junk == nil, "sanitised")
assert(not (P.profile.nyteMovers and P.profile.nyteMovers["lyte:CooldownHUD@holy"]), "import replaced the positions too")
assert(P.profile.alerts.sound == false and P.profile.alerts.expiringThresholdSec == 120, "merged with defaults")
slash("export")
slash("import")

-- Combat queue
MOCK.combat = true
local ran = false
assert(P.CombatQueue:Run("x", function()
	ran = true
end) == false)
assert(not ran, "queued in combat")
MOCK.combat = false
MOCK.fire("PLAYER_REGEN_ENABLED")
assert(ran, "ran after combat")

-- Icons: secret numbers must be ignored, not errored on.
local ic = P.Frames:AcquireIcon(UIParent, 30)
ic:SetSpell(20271)
ic:SetState("missing")
ic:SetCooldownNumbers(MOCK.secret(), 5)
ic:SetCooldownFromDuration(nil)
P.Frames:ReleaseIcon(ic)

-- Secrets (secret detection needs issecretvalue)
if not MOCK_NO_SECRETS then
	assert(P.Secrets.State(MOCK.secret()) == "secret")
	assert(P.Secrets.SafeNumber(MOCK.secret()) == nil)
	assert(P.Secrets.Read(UnitHealth, "player") == "secret")
end
assert(P.Secrets.State(nil) == "unavailable")
assert(P.Secrets.State(0) == "value")
assert(P.Secrets.Read(nil) == "unavailable")

-- Spell registry refresh on SPELLS_CHANGED (debounced)
MOCK.fire("SPELLS_CHANGED")
MOCK.runTimers()
MOCK.runTimers()
assert(P.SpellRegistry:IsKnown("JUDGEMENT"), "registry knows Judgement")
assert(P.SpellRegistry:Get("JUDGEMENT").icon == 135920, "icon resolved")

M1_OK = true
