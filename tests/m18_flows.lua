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

-- Right on your swing it needs no hit report (seen 2026-12-24: a real swap at
-- 107.8 s was undone, and the count stayed one behind).
fight()
swing()
MOCK.fire("UNIT_AURA", "player", { updatedAuraInstanceIDs = { 1 } })
MOCK.advance(1.1)
MOCK.runTimers()
assert(stacks() == 1, "kept without a hit report, got " .. stacks())
-- Later than that it does: other buffs change too.
MOCK.advance(3)
swing()
MOCK.advance(0.5)
MOCK.fire("UNIT_AURA", "player", { updatedAuraInstanceIDs = { 1 } })
assert(stacks() == 2)
MOCK.advance(1.1)
MOCK.runTimers()
assert(stacks() == 1, "no hit followed: taken back, got " .. stacks())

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

-- The opening swing starts the fight: it lands before the addon notices that
-- buffs are hidden, and used to be missing from the count until the end.
if not MOCK_NO_AURAS then
	local auras, book = MOCK.auras, MOCK.book
	MOCK.book = { { name = "Seal of Command", spellID = 20375, itemType = 1 } }
	for _, b in ipairs(book) do MOCK.book[#MOCK.book + 1] = b end
	P.SpellRegistry:Refresh()
	local function calm(extra)
		MOCK.advance(30)
		MOCK.combat = false
		MOCK.auras = { { name = "Seal of Righteousness", spellId = 21084, duration = 30, expirationTime = GetTime() + 28 }, extra }
		AS:Scan()
		AS.swingSpeed, AS.lastStoreAt, AS.lastSealCast = 3.4, nil, nil
		assert(not AS.frozen)
	end
	calm()
	for n = 1, 3 do
		swing()
		hit()
		if n == 1 then
			MOCK.combat = true
			MOCK.advance(0.2)
			AS:Scan()
			assert(AS.frozen)
		end
		assert(stacks() == n, "from the first hit on: " .. n .. ", got " .. stacks())
		MOCK.advance(3)
	end
	assert(AS.EchoSeal((AS:GetEcho())) == "Seal of Righteousness")
	-- Already seen on you when its hit is reported: not counted twice.
	calm({ name = "Echo of Righteousness", spellId = 1311704, duration = 15, applications = 1, expirationTime = GetTime() + 44.8 })
	swing()
	hit()
	assert(stacks() == 1, "read and reported: one, got " .. stacks())
	MOCK.combat = true
	AS:Scan()
	MOCK.advance(3)
	swing()
	hit()
	assert(stacks() == 2, "goes on from there, got " .. stacks())
	-- A Seal cast just before the opening swing.
	calm()
	MOCK.fire("UNIT_SPELLCAST_SENT", "player", nil, "c", 20375)
	MOCK.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c", 20375)
	MOCK.advance(0.8)
	swing()
	hit()
	MOCK.combat = true
	AS:Scan()
	assert(AS.EchoSeal((AS:GetEcho())) == "Seal of Command" and stacks() == 1, "stored with the new Seal")
	MOCK.auras, MOCK.book = auras, book
	P.SpellRegistry:Refresh()
end

MOCK.combat, MOCK.inGroup = false, party
AS.auras, AS.frozen, AS.predictedSeal, AS.echo, AS.twist, AS.swingSpeed, AS.lastStoreAt = unpack(kept, 1, 7)
AS.swingAt, AS.lastSealCast = nil, nil
P.SpecProfile.GetSpec = realSpec
AS:Scan()
for _ = 1, 4 do MOCK.runTimers() end
