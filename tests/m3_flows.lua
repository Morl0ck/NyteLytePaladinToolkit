-- M3 flows (Tank Kit, Twist of Light Echo, Iron Creed), run after m2_flows.lua.
local P = NyteLytePaladinToolkit
local AS = P.AuraService
local TK, ST = P.modules.TankKit, P.modules.SealTracker
local function slash(msg)
	SlashCmdList.NYTELYTEPALADINTOOLKIT(msg)
end
local function rescan()
	MOCK.fire("UNIT_AURA", "player", { isFullUpdate = true })
	MOCK.runTimers()
end

slash("prot")
assert(TK.enabled, "Tank Kit on for Prot")

-- Aura-dependent parts need an aura API.
if not MOCK_NO_AURAS then
	-- Teach the mock character some Prot/Ret spells and talents.
	local added = {
		{ name = "Seal of Fury", spellID = 900010, itemType = 1 },
		{ name = "Seal of Command", spellID = 900011, itemType = 1 },
		{ name = "Twist of Light", spellID = 900012, itemType = 1 },
		{ name = "Iron Creed", spellID = 900013, itemType = 1 },
		{ name = "Consecration", spellID = 26573, itemType = 1 },
		{ name = "Seal of the Crusader", spellID = 21082, itemType = 1 },
	}
	local bookSize = #MOCK.book
	for _, b in ipairs(added) do
		table.insert(MOCK.book, b)
	end
	MOCK.fire("SPELLS_CHANGED")
	MOCK.runTimers()
	MOCK.runTimers()
	assert(TK:State().icons == 3, "Judgement, Consecration, Holy Strike; got " .. TK:State().icons)

	-- Righteous Fury warning
	rescan()
	TK:UpdateAuras()
	assert(TK:State().warningShown, "RF warning while missing")
	local auraCount = #MOCK.auras
	table.insert(MOCK.auras, { name = "Righteous Fury", spellId = 25780, duration = 1800, expirationTime = GetTime() + 1800 })
	rescan()
	assert(not TK:State().warningShown, "RF warning hidden once active")

	-- Seal of Fury makes Judgement a taunt.
	local sealIndex
	for i, a in ipairs(MOCK.auras) do
		if a.spellId == 21084 then
			sealIndex = i
		end
	end
	local oldSeal = MOCK.auras[sealIndex]
	MOCK.auras[sealIndex] = { name = "Seal of Fury", spellId = 900010, duration = 30, expirationTime = GetTime() + 30 }
	rescan()
	assert(TK:State().taunt, "TAUNT label with Seal of Fury")

	-- Combat: casts drive predictions.
	MOCK.combat = true
	MOCK.fire("PLAYER_REGEN_DISABLED")
	rescan()
	assert(AS.frozen, "frozen")
	MOCK.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", 900001) -- Holy Strike (mock ID)
	TK:UpdateAuras()
	assert(TK:State().ironCreed, "Iron Creed predicted from Holy Strike with RF")
	assert(select(2, AS:GetIronCreed()) == "predicted", "Iron Creed marked predicted")

	-- Unsealed Wrath (Echo): landed melee hits store the active Seal, up to 3.
	MOCK.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-2", 900011)
	assert(AS:GetSeal().name == "Seal of Command", "new Seal predicted")
	-- CurseForge report 2026-12-05: the Seal bar refilled when a mob hit and
	-- stopped matching the Seal. Two causes, both checked here.
	do
		local exp = AS:GetSeal().expirationTime
		-- 1. Seal of Command's damage is another spell named "Seal of Command";
		--    the game casts it for you on a hit (no UNIT_SPELLCAST_SENT).
		local realName = P.Compat.GetSpellName
		P.Compat.GetSpellName = function(id)
			if id == 920424 then return "Seal of Command" end
			return realName(id)
		end
		MOCK.advance(5)
		MOCK.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-proc", 920424)
		assert(AS:GetSeal().expirationTime == exp, "Seal of Command's damage doesn't restart the Seal bar")
		-- A rank learned since the last spellbook scan is still a real cast.
		MOCK.fire("UNIT_SPELLCAST_SENT", "player", "", "Cast-r", 920424)
		MOCK.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-r", 920424)
		assert(AS:GetSeal().expirationTime > exp, "your own cast of a new rank does")
		P.Compat.GetSpellName = realName
		exp = AS:GetSeal().expirationTime
		-- 2. Getting hit rescans your buffs; if the Seal reads but its timer is
		--    hidden, that isn't "never expires".
		MOCK.timersHidden = true
		local seal = { name = "Seal of Command", spellId = 900011, duration = 30, expirationTime = GetTime() + 30 }
		table.insert(MOCK.auras, seal)
		rescan()
		local now = AS:GetSeal()
		assert(AS:Remaining(now) ~= math.huge and now.expirationTime == exp, "hidden Seal timer doesn't fill the bar")
		for i, a in ipairs(MOCK.auras) do
			if a == seal then table.remove(MOCK.auras, i) break end
		end
		MOCK.timersHidden = nil
		MOCK.advance(-5)
	end
	assert(not TK:State().taunt, "no taunt label once Seal of Fury is gone")
	assert(AS:GetEcho() == nil, "a Seal cast alone stores nothing")
	-- One swing per second unless told otherwise (hits within 0.5 s are one swing).
	local function hit(unit, action, descriptor, school, dt)
		MOCK.advance(dt or 1)
		MOCK.fire("UNIT_COMBAT", unit or "target", action or "WOUND", descriptor or "", 100, school or 1)
	end
	hit()
	local echo, source = AS:GetEcho()
	assert(echo and source == "predicted" and echo.sealName == "Seal of Command" and echo.stacks == 1,
		"first hit stores Seal of Command")
	hit()
	hit()
	hit()
	assert(AS:GetEcho().stacks == 3, "capped at 3 stacks")
	hit("target", "WOUND", "", 2) -- Holy damage (Seal proc, Judgement) isn't a melee hit
	hit("nameplate1") -- the same hit again under another unit
	hit("target", "PARRY") -- not landed
	assert(AS:GetEcho().stacks == 3 and AS.hitStats.hits == 5, "only landed hits on the target count")
	ST:Render()
	ST:UpdateEcho()
	-- A new Seal: the stacks stay until the next hit, which consumes them and
	-- starts storing the new Seal.
	MOCK.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3", 21082) -- Seal of the Crusader
	assert(AS:GetEcho().sealName == "Seal of Command" and AS:GetEcho().stacks == 3, "kept until the next hit")
	assert(AS.twist, "twist pending")
	hit(nil, nil, nil, nil, 0.1) -- a swing right after the cast still uses the old Seal
	assert(AS:GetEcho().sealName == "Seal of Command" and AS:GetEcho().stacks == 3, "swing in flight: old Seal")
	MOCK.advance(1)
	hit()
	echo = AS:GetEcho()
	assert(echo.sealName == AS:GetSeal().name and echo.stacks == 1 and AS.twist == nil, "consumed, new Seal stored")
	-- Every hit renews all of them (seen 2026-12-24: still three in the game when
	-- we had counted down to one).
	hit()
	MOCK.advance(10)
	hit()
	assert(AS:GetEcho().stacks == 3, "three copies")
	MOCK.advance(6)
	assert(AS:GetEcho().stacks == 3, "all renewed by the last hit, got " .. AS:GetEcho().stacks)
	MOCK.advance(10)
	assert(AS:GetEcho() == nil, "and gone together")
	-- The game's buff change can come before the hit report: a buff swapped
	-- in and out while a twist is pending is the Echo swap.
	MOCK.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-6", 21082) -- fresh Seal of the Crusader
	hit()
	hit()
	MOCK.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-7", 900011) -- Seal of Command
	MOCK.fire("UNIT_AURA", "player", { addedAuras = {}, removedAuraInstanceIDs = {} }) -- the cast's own change
	assert(AS:GetEcho().sealName ~= "Seal of Command", "the cast's own buff change isn't the swap")
	MOCK.advance(0.8)
	MOCK.fire("UNIT_AURA", "player", { addedAuras = {}, removedAuraInstanceIDs = {} })
	echo = AS:GetEcho()
	assert(echo.sealName == "Seal of Command" and echo.stacks == 1 and AS.twist == nil, "swapped on the buff change")
	MOCK.advance(0.5)
	hit()
	assert(AS:GetEcho().stacks == 2, "then hits stack as usual")
	-- With a 3.4 s weapon, a physical hit 1.3 s after a stored swing isn't a
	-- swing; one 3.8 s after is.
	AS.swingSpeed = 3.4
	hit(nil, nil, nil, nil, 1.3)
	assert(AS:GetEcho().stacks == 2, "too soon for a swing")
	hit(nil, nil, nil, nil, 2.5)
	assert(AS:GetEcho().stacks == 3, "next real swing stores")
	-- The buff update for a new stack arrives before the hit report: the
	-- stack counts then, and the hit right after doesn't count again.
	MOCK.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-8", 900011) -- fresh Seal of Command
	MOCK.advance(5)
	local before = AS:GetEcho() and AS:GetEcho().stacks or 0
	local realSpec = P.SpecProfile.GetSpec
	P.SpecProfile.GetSpec = function()
		return "ret"
	end
	MOCK.fire("UNIT_AURA", "player", { updatedAuraInstanceIDs = {} })
	assert(AS:GetEcho().stacks == math.min(3, before + 1), "stack on the buff update")
	hit(nil, nil, nil, nil, 0.4)
	assert(AS:GetEcho().stacks == math.min(3, before + 1), "the hit report after it doesn't count twice")
	MOCK.fire("UNIT_AURA", "player", { updatedAuraInstanceIDs = {} }) -- another buff, mid-swing
	assert(AS:GetEcho().stacks == math.min(3, before + 1), "updates between swings don't add stacks")
	MOCK.runTimers()
	assert(AS:GetEcho().stacks == math.min(3, before + 1), "a confirmed stack stays")
	-- A mob hitting you changes your buffs too (a shield soaking it): with no
	-- hit of yours on the target after it, that isn't an Echo (CurseForge
	-- report 2026-12-05: the timer refilled when mobs hit the player).
	MOCK.advance(8)
	local echoBefore = AS:GetEcho()
	local leftBefore = AS:Remaining(echoBefore)
	MOCK.fire("UNIT_AURA", "player", { updatedAuraInstanceIDs = {} })
	hit("player", "WOUND", "", 1, 0.3) -- the mob's hit on you
	MOCK.runTimers()
	local echoAfter = AS:GetEcho()
	assert(echoAfter and echoAfter.stacks == echoBefore.stacks and math.abs(AS:Remaining(echoAfter) - leftBefore) < 1,
		"being hit doesn't refill the Echo timer")
	-- A swing can arrive as Holy damage at the same moment as the buff change
	-- (seen 2026-12-15: 0.13.1 took five real Echoes back).
	MOCK.advance(4)
	hit("target", "WOUND", "", 2, 0)
	MOCK.fire("UNIT_AURA", "player", { updatedAuraInstanceIDs = {} })
	local stamped = AS:GetEcho().expirationTime
	MOCK.runTimers()
	assert(AS:GetEcho().expirationTime == stamped and AS:Remaining(AS:GetEcho()) > 14, "an Echo with a Holy hit stays")
	P.SpecProfile.GetSpec = realSpec
	AS.swingSpeed = nil

	local usedLogged = false
	for _, line in ipairs(AS.hitStats.trail or {}) do
		usedLogged = usedLogged or line:find("used", 1, true) ~= nil
	end
	assert(usedLogged, "trail shows the used stacks")

	-- Predictions expire on their own.
	MOCK.advance(11)
	assert(AS:GetIronCreed() == nil, "Iron Creed expired")
	MOCK.advance(-11)

	-- Leaving combat clears predictions.
	MOCK.combat = false
	MOCK.fire("PLAYER_REGEN_ENABLED")
	MOCK.runTimers()
	assert(AS.echo == nil and AS.ironCreed == nil, "predictions cleared after combat")

	-- Ready check / zone-in reminders with RF present: silent.
	MOCK.fire("READY_CHECK", "Leader", 30)
	MOCK.fire("PLAYER_ENTERING_WORLD")
	MOCK.runTimers()

	-- Restore mock state.
	MOCK.auras[sealIndex] = oldSeal
	while #MOCK.auras > auraCount do
		table.remove(MOCK.auras)
	end
	while #MOCK.book > bookSize do
		table.remove(MOCK.book)
	end
	MOCK.fire("SPELLS_CHANGED")
	MOCK.runTimers()
	MOCK.runTimers()
	rescan()
end

-- Tank Kit is off for Ret/Holy by default and toggles live.
slash("ret")
assert(not TK.enabled, "Tank Kit off for Ret")
P.Config:SetModuleEnabled("TankKit", "ret", true)
assert(TK.enabled, "Tank Kit enabled for Ret on request")
P.Config:SetModuleEnabled("TankKit", "ret", false)
assert(not TK.enabled, "and off again")
slash("holy")

M3_OK = true
