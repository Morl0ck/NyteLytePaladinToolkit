-- PallyPower link (Logic/PallyPower.lua, Services/PallyPowerLink.lua).
local P = NyteLytePaladinToolkit
local PP, PPL, BM, B = P.PallyPower, P.PallyPowerLink, P.modules.BlessingManager, P.Blessings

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
assert(PP.Parse("FREEASSIGN YES").yes and PP.Parse("FREEASSIGN NO").yes == false)
assert(PP.Parse("SYMCOUNT 3") == nil and PP.Parse("junk") == nil and PP.Parse(nil) == nil)
-- The writer, read back by the reader.
local self1 = PP.EncodeSelf({ BLESSING_MIGHT = 7, BLESSING_KINGS = 1 }, { WARRIOR = "BLESSING_KINGS", MAGE = "BLESSING_WISDOM" })
assert(self1 == "SELF nn7010nnnnnn@3nnnnn1nn", self1)
local back = PP.Parse(self1)
assert(back.blessings.BLESSING_MIGHT and not back.blessings.BLESSING_WISDOM and back.classes.MAGE == "BLESSING_WISDOM")
assert(PP.EncodeAuraSelf({ AURA_DEVOTION = 8 }, "AURA_CONCENTRATION") == "ASELF 80nnnnnnnnnnnn@3")
assert(PP.EncodeAssign("Holy Moly", "HUNTER", "BLESSING_MIGHT") == "ASSIGN Holy Moly 6 2")
assert(PP.EncodeAssign("Holy Moly", "HUNTER", nil) == "ASSIGN Holy Moly 6 0")
assert(PP.EncodeAssign("Holy Moly", "HUNTER", "BLESSING_SACRIFICE") == nil, "nothing PallyPower can't say")
assert(PP.EncodeAuraAssign("Holy Moly", "AURA_CRUSADER") == nil and PP.EncodeAuraAssign("Holy Moly", "AURA_FIRE") == "AASSIGN Holy Moly 6")
local many = {}
for i = 1, 6 do many[i] = { class = "MAGE", target = "Mage " .. i, key = "BLESSING_KINGS" } end
local nm = PP.EncodeExceptions("Holy Moly", many)
assert(#nm == 2 and nm[2] == "NASSIGN Holy_Moly 7 Mage_6 3" and #PP.Parse(nm[1]).entries == 5, "NASSIGN in fives")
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
	assert(s.prefix ~= "PLPWR" or not s.text:find("ASSIGN"), "never edits others on its own: " .. s.text)
	if s.prefix == "PLPWR" and s.text == "REQ" then reqs = reqs + 1 end
end
assert(reqs == 1, "asked PallyPower users for their state once, got " .. reqs)

local function hear(text, from, channel)
	MOCK.fire("CHAT_MSG_ADDON", "PLPWR", text, channel or "PARTY", from or "Holy Moly")
end
local function sentPP(from)
	local out = {}
	for i = from or 1, #MOCK.sent do
		if MOCK.sent[i].prefix == "PLPWR" then out[#out + 1] = MOCK.sent[i].text end
	end
	return out, #MOCK.sent + 1
end
local function has(list, pattern)
	for _, t in ipairs(list) do
		if t:find(pattern) then return true end
	end
	return false
end
-- We showed up in their PallyPower too.
local out = sentPP()
assert(has(out, "^SELF ") and has(out, "^ASELF "), "our own row went out in PallyPower's format")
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
-- Overlap: they give Warriors Kings; so do we -> one warning, then quiet.
assert(#B.Overlaps({ a = { classes = { WARRIOR = "BLESSING_KINGS", MAGE = "BLESSING_MIGHT" } },
	b = { classes = { WARRIOR = "BLESSING_KINGS", MAGE = "BLESSING_WISDOM" } } }, { "a", "b" }) == 1, "B.Overlaps")
local function warnings()
	local n = 0
	for _, line in ipairs(MOCK.printed) do
		if line:find("Blessing overlap", 1, true) then n = n + 1 end
	end
	return n
end
MOCK.printed = {}
BM.overlapSeen = nil
assert(BM:SetAssignment("Player-1-TESTER", "WARRIOR", "BLESSING_KINGS"))
for _ = 1, 3 do MOCK.runTimers() end
assert(warnings() == 1, "warned about the overlap: " .. table.concat(MOCK.printed, " | "))
local warned = MOCK.printed[1]
assert(warned:find("Holy Moly", 1, true) and warned:find("Warrior", 1, true), warned)
P.Roster:Scan()
for _ = 1, 3 do MOCK.runTimers() end
assert(warnings() == 1, "only once while nothing changes")
assert(BM:SetAssignment("Player-1-TESTER", "WARRIOR", "BLESSING_MIGHT"))
for _ = 1, 3 do MOCK.runTimers() end
assert(warnings() == 1 and BM.overlapSeen == "", "fixed: quiet again")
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
local mark = #MOCK.sent + 1
hear("REQ")
MOCK.runTimers()
MOCK.tick(10)
out = sentPP(mark)
assert(has(out, "^SELF ") and has(out, "^ASELF "), "answers REQ with our row")
assert(not has(out, "^ASSIGN") and not has(out, "^PASSIGN"), "never changes their rows on its own")
MOCK.leader = nil
P.Roster:Scan()
-- Editing their row: only when PallyPower would accept it.
_, mark = sentPP()
assert(not BM:CanEdit(HM) and BM:SetAssignment(HM, "MAGE", "BLESSING_WISDOM") == false, "not leader, no free-assign")
hear("FREEASSIGN YES")
assert(BM:CanEdit(HM), "free-assign lets us")
assert(BM:SetAssignment(HM, "MAGE", "BLESSING_WISDOM"))
assert(BM:SetAssignment(HM, nil, nil, "AURA_CONCENTRATION"))
assert(BM:SetOverride(HM, "Player-1-FROSTY", "BLESSING_MIGHT"))
assert(BM:SetAssignment(HM, "MAGE", "BLESSING_SACRIFICE") == false, "nothing PallyPower can't say")
MOCK.tick(10)
out = sentPP(mark)
assert(has(out, "^ASSIGN Holy Moly 7 1$") and has(out, "^AASSIGN Holy Moly 3$") and has(out, "^NASSIGN Holy_Moly 7 Frosty 2$"),
	"edits sent: " .. table.concat(out, " ; "))
eff = BM:Effective()[HM]
assert(eff.classes.MAGE == "BLESSING_WISDOM" and eff.aura == "AURA_CONCENTRATION" and eff.overrides["Player-1-FROSTY"] == "BLESSING_MIGHT",
	"grid shows the edit right away")
hear("FREEASSIGN NO")
assert(not BM:CanEdit(HM))
-- Leader can edit without free-assign.
MOCK.leader = "player"
P.Roster:Scan()
assert(BM:CanEdit(HM))
MOCK.leader = "party1"
P.Roster:Scan()
-- Our own exceptions go out as NASSIGN, and clearing one sends 0.
_, mark = sentPP()
assert(BM:SetOverride("Player-1-TESTER", "Player-1-BIGTANK", "BLESSING_LIGHT"))
for _ = 1, 3 do MOCK.runTimers() end
MOCK.tick(10)
assert(has(sentPP(mark), "^NASSIGN Tester 1 Big_Tank 5$"), "our exception: " .. table.concat(sentPP(mark), " ; "))
_, mark = sentPP()
assert(BM:SetOverride("Player-1-TESTER", "Player-1-BIGTANK", nil))
for _ = 1, 3 do MOCK.runTimers() end
MOCK.tick(10)
assert(has(sentPP(mark), "^NASSIGN Tester 1 Big_Tank 0$"), "cleared exception")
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
