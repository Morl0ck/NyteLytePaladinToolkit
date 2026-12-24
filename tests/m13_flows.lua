-- Backup Blessing: never overwrite what another paladin already gave.
if MOCK_NO_AURAS then
	return
end
local P = NyteLytePaladinToolkit
local BM, Roster, B = P.modules.BlessingManager, P.Roster, P.Blessings
local ME, ANNA, OTHER = "Player-1-TESTER", "Player-1-ANNA", "Player-1-OTHERPALLY"
local s, a = P.Config:GetModuleSettings("BlessingManager"), P.profile.blessing.assignments
local kept = { book = MOCK.book, party = MOCK.party, group = MOCK.inGroup, units = MOCK.unitAuras, auras = MOCK.auras,
	mine = a[ME], other = a[OTHER], lowest = s.refreshLowest, greater = s.useGreater, sees = Roster.seesMine }
local WISDOM, KINGS = "Blessing of Wisdom", "Blessing of Kings"

local function learn(...)
	MOCK.book = {}
	for _, b in ipairs(kept.book) do
		if not (b.name or ""):find("^Blessing") then MOCK.book[#MOCK.book + 1] = b end
	end
	for id, name in pairs({ ... }) do MOCK.book[#MOCK.book + 1] = { name = name, spellID = 880000 + id, itemType = 1 } end
	P.SpellRegistry:Refresh()
end
local function buff(name, mine) return { name = name, spellId = 1, duration = 3600, expirationTime = GetTime() + 3000, mine = mine } end
local function anna(...) MOCK.unitAuras.party1 = { ... } Roster:Scan() end
local button = _G.NyteLytePaladinToolkitBuffButton
local function next(unit)
	return button:GetAttribute("unit") == (unit or "party1") and button:GetAttribute("spell") or nil
end

MOCK.unitAuras, MOCK.inGroup = {}, true
MOCK.party = { { unit = "party1", name = "Anna", class = "PRIEST" }, { unit = "party2", name = "Other Pally", class = "PALADIN" } }
learn(WISDOM, KINGS)
a[ME] = { classes = { PRIEST = "BLESSING_WISDOM" }, overrides = {}, seq = 1, ts = 1, by = ME }
a[OTHER] = nil
s.refreshLowest, s.useGreater, Roster.seesMine = true, false, nil
assert(P.Config.BuildDefaults().moduleSettings.BlessingManager.backupBlessing == true, "on by default")

anna()
assert(next() == WISDOM, "nobody gave it: your assigned Blessing")
anna(buff(WISDOM, true))
assert(next() == WISDOM and BM.next.reason == "lowest", "yours: refreshed as before")
anna(buff(WISDOM))
assert(next() == KINGS and BM.next.reason == "missing", "someone else's Wisdom: Kings instead, got " .. tostring(next()))
anna(buff(WISDOM), buff(KINGS, true))
assert(next() == KINGS and BM.next.reason == "lowest", "your backup is up: only that gets refreshed")
anna(buff(WISDOM), buff(KINGS))
assert(next() == nil and BM.needingCount == 0, "nothing left to add: left alone")
s.backupBlessing = false
anna(buff(WISDOM))
assert(next() == WISDOM, "option off: as before")
s.backupBlessing = true

-- Not a Blessing another paladin here is about to give, nor Salvation on a tank.
a[OTHER] = { classes = { PRIEST = "BLESSING_KINGS" }, overrides = {}, seq = 1, ts = 1, by = OTHER }
anna(buff(WISDOM))
assert(next() == nil, "Kings is the other paladin's job")
a[OTHER] = nil
local all = { BLESSING_WISDOM = true, BLESSING_SALVATION = true, BLESSING_LIGHT = true }
assert(B.Backup("PRIEST", { BLESSING_WISDOM = true }, all) == "BLESSING_SALVATION")
assert(B.Backup("PRIEST", { BLESSING_WISDOM = true }, all, true) == "BLESSING_LIGHT", "tank: no Salvation")

-- Greater Blessings cover the class: not while someone in it needs a backup.
learn(WISDOM, KINGS, "Greater Blessing of Wisdom", "Greater Blessing of Kings")
s.useGreater = true
MOCK.party[3] = { unit = "party3", name = "Bert", class = "PRIEST" }
anna()
assert(next() == "Greater Blessing of Wisdom", "whole class free: Greater")
anna(buff(WISDOM))
assert(next() == KINGS, "backup: the single version, got " .. tostring(next()))
anna(buff(WISDOM), buff(KINGS, true))
assert(next("party3") == WISDOM, "the rest of the class too: a Greater one would hit Anna, got " .. tostring(next("party3")))
MOCK.party[3], s.useGreater = nil, false

-- A client that doesn't say which buffs are yours: your own cast is the record.
Roster.seesMine = nil
anna()
MOCK.fire("UNIT_SPELLCAST_SENT", "player", "Anna", "c", 880001)
MOCK.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c", 880001)
anna(buff(WISDOM))
assert(next() == WISDOM, "your own Wisdom isn't mistaken for someone else's, got " .. tostring(next()))

-- On yourself: the Buff Sentinel accepts the backup.
a[ME].classes = { PALADIN = "BLESSING_WISDOM" }
local function sentinel()
	P.AuraService:Scan()
	Roster:Scan()
	for _, r in ipairs(P.modules.BuffSentinel:Evaluate()) do
		if r.id == "blessing" then return r.status end
	end
end
local theirs, mine = buff(WISDOM), buff(KINGS)
theirs.fromOther = true
MOCK.auras = { theirs }
assert(sentinel() == "missing", "your backup isn't up yet: " .. tostring(sentinel()))
MOCK.auras = { theirs, mine }
assert(sentinel() == "ok", "their Wisdom and your Kings: fine, got " .. tostring(sentinel()))

MOCK.book, MOCK.party, MOCK.inGroup, MOCK.unitAuras, MOCK.auras = kept.book, kept.party, kept.group, kept.units, kept.auras
a[ME], a[OTHER] = kept.mine, kept.other
s.refreshLowest, s.useGreater, Roster.seesMine = kept.lowest, kept.greater, kept.sees
P.SpellRegistry:Refresh()
P.AuraService:Scan()
Roster:Scan()
for _ = 1, 4 do MOCK.runTimers() end
