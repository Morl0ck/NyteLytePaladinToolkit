-- A Seal cast right at the pull (reported: "Attack" stayed after the Echo was
-- used). Combat hides your buffs a moment before the addon notices.
if MOCK_NO_AURAS then
	return
end
local P = NyteLytePaladinToolkit
local AS = P.AuraService
local book, auras = MOCK.book, MOCK.auras
MOCK.book = { { name = "Seal of Command", spellID = 20375, itemType = 1 } }
for _, b in ipairs(book) do MOCK.book[#MOCK.book + 1] = b end
P.SpellRegistry:Refresh()

local function wear(name, id)
	MOCK.auras = { { name = name, spellId = id, duration = 30, expirationTime = GetTime() + 28 } }
end
local function cast(id)
	MOCK.fire("UNIT_SPELLCAST_SENT", "player", nil, "c", id)
	MOCK.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c", id)
end
local function sealKey() return AS.SealKey((AS:GetSeal())) end
local function calm(name, id)
	MOCK.combat = false
	wear(name, id)
	AS:Scan()
	assert(not AS.frozen)
end

-- In combat already, but not noticed yet.
calm("Seal of Righteousness", 21084)
MOCK.combat = true
cast(20375)
MOCK.advance(1)
AS:Scan()
assert(AS.frozen and sealKey() == "SEAL_COMMAND", "the cast at the pull counts, got " .. tostring(sealKey()))
assert(math.abs(AS:Remaining((AS:GetSeal())) - 29) < 0.01, "its time runs from the cast")

-- Just before the pull; a scan at the same moment still saw the old Seal.
calm("Seal of Righteousness", 21084)
cast(20375)
AS:Scan()
MOCK.combat = true
AS:Scan()
assert(sealKey() == "SEAL_COMMAND", "a scan that came too early doesn't lose it, got " .. tostring(sealKey()))

-- Once the new Seal was read, or time went by without it, the cast is history.
calm("Seal of Righteousness", 21084)
cast(20375)
calm("Seal of Command", 20375)
calm("Seal of Righteousness", 21084)
MOCK.combat = true
AS:Scan()
assert(sealKey() == "SEAL_RIGHTEOUSNESS", "read since: forgotten")
calm("Seal of Righteousness", 21084)
cast(20375)
MOCK.advance(5)
calm("Seal of Righteousness", 21084)
MOCK.combat = true
AS:Scan()
assert(sealKey() == "SEAL_RIGHTEOUSNESS", "never arrived: forgotten")

-- The game's own Seal effects (never sent by you) still don't count.
calm("Seal of Righteousness", 21084)
MOCK.book[#MOCK.book + 1] = { name = "Seal of Command", spellID = 20424, itemType = 2 }
MOCK.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c", 20424)
MOCK.combat = true
AS:Scan()
assert(sealKey() == "SEAL_RIGHTEOUSNESS", "a Seal's damage isn't a cast")

-- The after-fight log tells whether the Seal was followed right.
MOCK.combat = false
wear("Seal of Righteousness", 21084)
AS:Scan()
local row = P.db.procLog[#P.db.procLog]
assert(row.sealGuess == "Seal of Righteousness" and row.sealReal == "Seal of Righteousness", "logged")

MOCK.book, MOCK.auras = book, auras
P.SpellRegistry:Refresh()
AS:Scan()
for _ = 1, 4 do MOCK.runTimers() end
