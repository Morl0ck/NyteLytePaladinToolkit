-- PallyPower listening (Logic/PallyPower.lua, Services/PallyPowerListen.lua).
local P = NyteLytePaladinToolkit
local PP, PPL, BM, B = P.PallyPower, P.PallyPowerListen, P.modules.BlessingManager, P.Blessings

-- The reader on its own.
local m = PP.Parse("SELF 1010n0n01010nn@3n2n1122n")
assert(m.type == "SELF" and m.blessings.BLESSING_WISDOM and m.blessings.BLESSING_MIGHT and not m.blessings.BLESSING_KINGS
	and m.blessings.BLESSING_SALVATION == nil and m.blessings.BLESSING_LIGHT, "known Blessings")
assert(m.classes.WARRIOR == "BLESSING_KINGS" and m.classes.ROGUE == false and m.classes.PRIEST == "BLESSING_MIGHT"
	and m.classes.PALADIN == "BLESSING_WISDOM" and m.classes.SHAMAN == false, "class string")
m = PP.Parse("ASELF 1010101010nn10@2")
assert(m.aura == "AURA_RETRIBUTION" and m.auras.AURA_DEVOTION and m.auras.AURA_FROST and not m.auras.AURA_FIRE and m.auras.AURA_SANCTITY, "Auras")
m = PP.Parse("ASSIGN Holy Moly 7 3")
assert(m.paladin == "Holy Moly" and m.class == "MAGE" and m.key == "BLESSING_KINGS", "ASSIGN with a two-part name")
m = PP.Parse("NASSIGN Holy_Moly 1 Big_Tank 3@Holy_Moly 7 Frosty 0")
assert(#m.entries == 2 and m.entries[1].target == "Big Tank" and m.entries[2].key == nil, "NASSIGN, two entries")
assert(PP.Parse("MASSIGN Holy Moly 2").key == "BLESSING_MIGHT" and PP.Parse("AASSIGN Holy Moly 1").aura == "AURA_DEVOTION")
assert(PP.Parse("CLEAR SKIP").skipAuras and PP.Parse("REQ").type == "REQ")
assert(PP.Parse("ASSIGN Holy Moly 6 6").key == nil, "Sanctuary reads as none")
assert(PP.Parse("FREEASSIGN YES | SYMCOUNT 3 | COOLDOWNS:n:n:n:n") == nil and PP.Parse("junk") == nil and PP.Parse(nil) == nil)
assert(PP.CleanName("Holy_Moly-Other Realm") == "Holy Moly")

-- In a group with a paladin who runs PallyPower.
local saved = { MOCK.party, MOCK.inGroup, MOCK.leader }
MOCK.inGroup, MOCK.leader = true, nil
MOCK.party = {
	{ unit = "party1", name = "Holy Moly", class = "PALADIN" },
	{ unit = "party2", name = "Big Tank", class = "WARRIOR" },
	{ unit = "party3", name = "Frosty", class = "MAGE" },
}
BM.peers, BM.senders = {}, {}
PPL:Reset()
MOCK.sent = {}
P.Roster:Scan()
for _ = 1, 3 do MOCK.runTimers() end -- rescans restart the 5 s wait
MOCK.tick(10)
local reqs = 0
for _, s in ipairs(MOCK.sent) do
	assert(s.prefix ~= "PLPWR" or s.text == "REQ", "only REQ ever goes on PallyPower's channel: " .. s.text)
	if s.prefix == "PLPWR" then reqs = reqs + 1 end
end
assert(reqs == 1, "asked PallyPower users for their state once, got " .. reqs)

local function hear(text, from, channel)
	MOCK.fire("CHAT_MSG_ADDON", "PLPWR", text, channel or "PARTY", from or "Holy Moly")
end
hear("SELF 1010101010nn@3n2n1122n")
hear("ASELF 1010101010nn10@1", "Holy Moly", "WHISPER")
local HM = "Player-1-HOLYMOLY"
local eff = BM:Effective()
assert(eff[HM] and eff[HM].pp and eff[HM].classes.WARRIOR == "BLESSING_KINGS" and eff[HM].aura == "AURA_DEVOTION",
	"their row shows")
assert(eff["Player-1-TESTER"], "yours is still there")
assert(BM:IsPallyPower(HM) and not BM:CanEdit(HM), "read-only")
local kb = BM:KnownFor(HM)
assert(kb and kb.BLESSING_KINGS, "what they know")
assert(P.db.ppLog[#P.db.ppLog].result == "applied", "logged")
-- Exceptions by name become exceptions by GUID.
hear("NASSIGN Holy_Moly 1 Big_Tank 2")
assert(BM:Effective()[HM].overrides["Player-1-BIGTANK"] == "BLESSING_MIGHT", "exception")
assert(B.AssignedFor(BM:Effective(), HM, "WARRIOR", "Player-1-BIGTANK") == "BLESSING_MIGHT", "exception wins")
-- Someone who isn't leader can't change another paladin's row.
hear("ASSIGN Holy Moly 7 3", "Frosty")
assert(BM:Effective()[HM].classes.MAGE == "BLESSING_MIGHT", "not allowed from a non-leader")
hear("ASSIGN Holy Moly 7 3")
assert(BM:Effective()[HM].classes.MAGE == "BLESSING_KINGS", "their own change")
-- Coverage counts them: a mage with Might assigned by them.
local _, uncovered = BM:Coverage()
assert(not uncovered.MAGE and not uncovered.WARRIOR, "coverage counts PallyPower rows")
-- PallyPower can't change your row, and never sees a reply from us.
local mine = P.profile.blessing.assignments["Player-1-TESTER"]
MOCK.leader = "party1"
P.Roster:Scan()
hear("ASSIGN Tester 7 5")
assert(P.profile.blessing.assignments["Player-1-TESTER"] == mine, "our own row is ours")
hear("REQ")
for _, s in ipairs(MOCK.sent) do
	assert(s.prefix ~= "PLPWR" or s.text == "REQ", "never answers on PallyPower's channel")
end
-- A paladin who also runs the Toolkit comes from our own sync instead.
BM.peers[HM] = { name = "Holy Moly", version = "0.15.0", seen = time() }
assert(BM:Effective()[HM] == P.profile.blessing.assignments[HM] and not BM:IsPallyPower(HM), "Toolkit sync wins")
BM.peers[HM] = nil
-- Leaving the group forgets them.
MOCK.inGroup = false
P.Roster:Scan()
assert(next(PPL.rows) == nil and not BM:IsPallyPower(HM), "forgotten after leaving")
MOCK.party, MOCK.inGroup, MOCK.leader = unpack(saved, 1, 3)
P.Roster:Scan()
MOCK.runTimers()
