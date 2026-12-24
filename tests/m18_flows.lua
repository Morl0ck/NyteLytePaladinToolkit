-- Counting Echo stacks by the game's own swing event. (Reported 2026-12-24: the
-- third stack was there, but the addon only noticed it a swing later.)
local P = NyteLytePaladinToolkit
local AS = P.AuraService
local realSpec, kept = P.SpecProfile.GetSpec, { AS.auras, AS.frozen, AS.predictedSeal, AS.echo, AS.twist, AS.swingSpeed, AS.lastStoreAt }
local party = MOCK.inGroup
P.SpecProfile.GetSpec = function() return "ret" end
MOCK.combat, MOCK.inGroup = true, false

local function fight()
	MOCK.advance(30)
	AS.auras, AS.frozen, AS.echo, AS.twist, AS.provisional, AS.lastStoreAt = {}, true, nil, nil, nil, nil
	AS.swingSpeed = 3.4
	AS.lastSealCast = GetTime() - 10
	AS.predictedSeal = { name = "Seal of Command", spellID = 1, duration = 300, expirationTime = GetTime() + 300, predicted = true }
end
local function swing(hand) MOCK.fire("PLAYER_SWING", 3.4, hand or 0) end
local function hit(school, action) MOCK.fire("UNIT_COMBAT", "target", action or "WOUND", "", 100, school or 1) end
local function stacks() local e = AS:GetEcho() return e and e.stacks or 0 end

-- Swings faster than your usual weapon speed (haste, a parry).
fight()
for n = 1, 3 do
	swing()
	MOCK.advance(0.1)
	hit()
	assert(stacks() == n, "swing " .. n .. " counts at once, got " .. stacks())
	MOCK.advance(1.9)
end
-- Swings that arrive as Holy damage, or whose hit is reported first.
fight()
swing()
hit(2)
assert(stacks() == 1, "a swing as Holy damage")
MOCK.advance(3)
hit()
assert(stacks() == 1, "a hit without a swing waits")
MOCK.advance(0.1)
swing()
assert(stacks() == 2, "its swing comes right after: counts")
hit()
assert(stacks() == 2, "one swing, one stack")
-- What isn't a swing of yours doesn't count.
MOCK.advance(1.5)
hit()
MOCK.advance(1)
swing()
assert(stacks() == 2, "a strike between swings isn't one")
hit(1, "DODGE")
MOCK.advance(0.2)
hit(2)
assert(stacks() == 2, "dodged")
MOCK.advance(3)
swing(1)
hit()
assert(stacks() == 2, "main hand only")
-- In a group someone else's miss says nothing about yours.
MOCK.inGroup = true
MOCK.advance(1)
swing()
hit(1, "MISS")
hit()
assert(stacks() == 3, "group: another player's miss is ignored")
-- A buff change shows it first; the hit that follows is the same swing.
fight()
MOCK.inGroup = false
swing()
MOCK.fire("UNIT_AURA", "player", { updatedAuraInstanceIDs = { 1 } })
MOCK.advance(0.2)
hit()
assert(stacks() == 1, "seen twice, counted once: " .. stacks())

-- Clients without the event keep the old way.
fight()
AS.swingAt = nil
hit()
MOCK.advance(1)
hit()
assert(stacks() == 1, "too soon for a swing")
MOCK.advance(3)
hit()
assert(stacks() == 2, "by weapon speed")

MOCK.combat, MOCK.inGroup = false, party
AS.auras, AS.frozen, AS.predictedSeal, AS.echo, AS.twist, AS.swingSpeed, AS.lastStoreAt = unpack(kept, 1, 7)
AS.swingAt, AS.lastSealCast = nil, nil
P.SpecProfile.GetSpec = realSpec
AS:Scan()
for _ = 1, 4 do MOCK.runTimers() end
