local _, PK = ...

-- The one place that reads the player's own buffs.
--
-- Probe #1 showed Forever returns nothing for the player's auras in combat,
-- so this keeps a snapshot:
--  * Out of combat it rescans on every UNIT_AURA (fully readable).
--  * In combat, if a scan comes back empty or secret, the snapshot is
--    "frozen": the last known buffs are kept, and their timers keep
--    counting down from the expiration times read before combat.
--  * While frozen, the player's own casts (readable in combat, probe #2)
--    update predictions: Seal, Righteous Fury, Twist of Light Echo, Iron
--    Creed. The active Paladin aura comes from the stance bar, which stays
--    readable in combat.
-- Fires PK_AURAS_UPDATED after every change.

local Compat = PK.Compat
local Secrets = PK.Secrets
local AS = { auras = {}, frozen = false }
PK.AuraService = AS

-- Durations learned from readable auras, used for predictions in combat.
local learnedDuration = {}
local DEFAULT_SEAL_DURATION = 30

local function readAura(a)
	local name = Secrets.SafeString(select(2, Secrets.Field(a, "name")))
	local spellID = Secrets.SafeNumber(select(2, Secrets.Field(a, "spellId")))
	if not name or not spellID then
		return nil
	end
	-- A hidden timer is not "no timer": reading it as 0 ("never expires")
	-- filled the Seal bar and froze it (CurseForge report 2026-12-05: the
	-- Seal bar refilled when a mob hit you and stopped matching the Seal).
	local dState, dRaw = Secrets.Field(a, "duration")
	local eState, eRaw = Secrets.Field(a, "expirationTime")
	if dState == Secrets.SECRET or eState == Secrets.SECRET
		or (dRaw ~= nil and type(dRaw) ~= "number") or (eRaw ~= nil and type(eRaw) ~= "number") then
		return nil
	end
	local duration = Secrets.SafeNumber(dRaw) or 0
	local expiration = Secrets.SafeNumber(eRaw) or 0
	return {
		name = name,
		spellID = spellID,
		icon = Secrets.SafeNumber(select(2, Secrets.Field(a, "icon"))),
		duration = duration,
		expirationTime = expiration, -- 0 = no expiry
		stacks = Secrets.SafeNumber(select(2, Secrets.Field(a, "applications"))),
		instanceID = Secrets.SafeNumber(select(2, Secrets.Field(a, "auraInstanceID"))),
		-- "Cast by any player character" (not NPC), NOT "cast by you".
		fromPlayer = Secrets.SafeBool(select(2, Secrets.Field(a, "isFromPlayerOrPlayerPet"))),
		-- Who cast it. Forever only reveals "player" (you); other casters read
		-- as nil. So `mine` (source == "player") is the reliable "you cast it".
		source = Secrets.SafeString(select(2, Secrets.Field(a, "sourceUnit"))),
	}
end

-- Did you cast this aura? (Predicted auras come from your own casts.)
function AS.IsMine(aura)
	return aura ~= nil and (aura.source == "player" or aura.predicted == true)
end

-- Registry keys in `category` -> set of the player's spell IDs for them.
local function idsForCategory(category)
	local ids = {}
	for _, r in pairs(PK.SpellRegistry.byKey) do
		if r.category == category and r.spellID then
			ids[r.spellID] = true
			for id in pairs(r.ids or {}) do
				ids[id] = true
			end
		end
	end
	return ids
end
AS.IdsForCategory = idsForCategory

-- A Seal cast no readable scan has shown yet: { spellID, at }. Combat hides your
-- buffs before the next scan notices, so a Seal cast right at the pull is
-- neither in the snapshot nor counted as a cast in combat.
local unseenSeal
local UNSEEN_MAX = 1 -- seconds a readable scan may lag behind the cast

-- That Seal, for a swing that lands before the scan.
local function unseenSealAura()
	local info = unseenSeal and Compat.GetSpellInfo(unseenSeal.spellID)
	return info and info.name and { name = info.name, icon = info.iconID, spellID = unseenSeal.spellID } or nil
end

local function freeze()
	AS.frozen = true
	local cast = unseenSeal
	unseenSeal = nil
	if cast and AS:PredictCast(cast.spellID, true) then
		AS.predictedSeal.expirationTime = cast.at + AS.predictedSeal.duration
		AS.lastSealCast = cast.at
		if AS.twist then
			AS.twist.at = cast.at
		end
	end
end

-- Rescans the player's buffs. Returns true if the result was trusted.
function AS:Scan()
	-- In combat Forever refuses aura reads outright ("Auras cannot be accessed
	-- when secret"), so skip the call when the client says auras are secret.
	-- In a PvP match that's the whole match, also between fights.
	if Compat.AurasAreSecret() then
		if not self.frozen then
			freeze()
			PK:Debug("AuraService: frozen (auras secret)")
		end
		self.stanceSpellID = Compat.GetActiveStanceSpell()
		PK:Fire("PK_AURAS_UPDATED")
		return false
	end
	local list, _, err = Compat.GetAuras("player", "HELPFUL")
	local auras, unreadable = {}, err and 1 or 0
	for _, a in ipairs(list) do
		local aura = readAura(a)
		if aura then
			auras[#auras + 1] = aura
			if aura.duration > 0 then
				learnedDuration[aura.spellID] = aura.duration
			end
		else
			unreadable = unreadable + 1
		end
	end
	local inCombat = Compat.InCombat()
	-- A refused read, or in combat an empty or partly secret result, means
	-- "can't see", not "no buffs".
	if err or (inCombat and (#auras == 0 or unreadable > 0)) then
		if not self.frozen then
			freeze()
			PK:Debug("AuraService: frozen (%d readable, %d unreadable)", #auras, unreadable)
		end
	else
		if self.frozen then
			self:CheckPredictions(auras)
		end
		self.auras = auras
		self.frozen = false
		self.predictedSeal = nil
		self.echo = nil
		self.vengeance = nil
		self.infusion = nil
		self.healCastAt = nil
		self.twist = nil
		self.lastStoreAt = nil
		self.provisional = nil
		self.lastTargetHit = nil
		self.ironCreed = nil
		if unseenSeal and (GetTime() - unseenSeal.at > UNSEEN_MAX
			or self.SealKey((self:GetSeal())) == self.SealKey(unseenSeal)) then
			unseenSeal = nil
		end
	end
	self.stanceSpellID = Compat.GetActiveStanceSpell()
	if _G.UnitAttackSpeed then
		local ok, speed = pcall(_G.UnitAttackSpeed, "player")
		speed = ok and Secrets.SafeNumber(speed)
		if speed and speed > 0.5 and speed < 6 then
			self.swingSpeed = speed
		end
	end
	PK:Fire("PK_AURAS_UPDATED")
	return not self.frozen
end

-- First readable scan after combat: how close were the guesses? Saved to
-- NyteLytePaladinToolkitDB.procLog so in-game runs can be checked.
function AS:CheckPredictions(real)
	local db = PK.db
	if not db then
		return
	end
	local function stacksOf(aura)
		return (aura and aura.stacks and aura.stacks > 0) and aura.stacks or 1
	end
	local function find(pred)
		for _, a in ipairs(real) do
			if pred(a) then
				return a
			end
		end
	end
	local realEcho = find(function(a)
		return type(a.name) == "string" and a.name:find("^Echo") ~= nil
	end)
	local realVeng = find(function(a)
		return a.spellID == 20050 or a.name == "Vengeance"
	end)
	local infEntry = PK.SpellRegistry:Get("INFUSION_OF_LIGHT")
	local realInf = find(function(a)
		return a.name == "Infusion of Light" or (infEntry and infEntry.name and a.name == infEntry.name)
	end)
	if realInf and realInf.duration and realInf.duration > 0 then
		self.infusionDuration = realInf.duration
	end
	-- Copies that already ran out don't count (GetEcho / GetProc drop them).
	if self.echo then
		self:GetEcho()
	end
	if self.vengeance then
		self:GetProc("VENGEANCE")
	end
	local e, v = self.echo, self.vengeance
	local seals = idsForCategory("seal")
	local realSeal = find(function(a)
		return seals[a.spellID] or a.name:sub(1, 8) == "Seal of "
	end)
	local seal = self:GetSeal()
	local row = {
		sealGuess = seal and seal.name or nil, sealReal = realSeal and realSeal.name or nil,
		t = time(), hits = self.hitStats.hits, crits = self.hitStats.crits,
		echoGuess = e and (tostring(e.sealName) .. " x" .. stacksOf(e)) or nil,
		echoReal = realEcho and (realEcho.name .. " x" .. stacksOf(realEcho)) or nil,
		trail = self.hitStats.trail and table.concat(self.hitStats.trail, ", ") or nil,
		swingSpeed = self.swingSpeed,
		vengGuess = v and stacksOf(v) or nil,
		vengReal = realVeng and stacksOf(realVeng) or nil,
		infGuess = (self.infusion and self:Remaining(self.infusion)) and true or nil,
		infReal = realInf and true or nil,
		group = (IsInGroup and IsInGroup()) or nil,
	}
	db.procLog = db.procLog or {}
	table.insert(db.procLog, row)
	while #db.procLog > 40 do
		table.remove(db.procLog, 1)
	end
	self.hitStats = { hits = 0, crits = 0 }
end

-- Seconds left on an aura, math.huge for no expiry, or nil if expired.
function AS:Remaining(aura)
	if not aura then
		return nil
	end
	if not aura.expirationTime or aura.expirationTime == 0 then
		return math.huge
	end
	local left = aura.expirationTime - GetTime()
	if left <= 0 then
		return nil
	end
	return left
end

-- Your buffs are hidden and the snapshot may be old: one that isn't in it may
-- well be up. (In a normal fight the snapshot is from just before the pull. In
-- a battleground buffs stay hidden between fights too.)
function AS:IsBlind()
	return self.frozen and (not Compat.InCombat() or Compat.InPvPMatch())
end

-- First current aura matching predicate(aura), skipping expired ones.
function AS:Find(predicate)
	for _, aura in ipairs(self.auras) do
		if self:Remaining(aura) and predicate(aura) then
			return aura
		end
	end
	return nil
end

function AS:FindBySpellIDs(ids)
	return self:Find(function(a)
		return ids[a.spellID] == true
	end)
end

function AS:FindByNamePrefix(prefix)
	return self:Find(function(a)
		return a.name:sub(1, #prefix) == prefix
	end)
end

-- The active Seal: the real aura when readable, else the in-combat prediction.
function AS:GetSeal()
	local aura = self:FindBySpellIDs(idsForCategory("seal")) or self:FindByNamePrefix("Seal of ")
	if aura then
		return aura, "aura"
	end
	local p = self.predictedSeal
	if p and self:Remaining(p) then
		return p, "predicted"
	end
	return nil
end

-- Registry key of a Seal aura ("SEAL_WISDOM"), by any rank's ID or by name.
function AS.SealKey(aura)
	if not aura then
		return nil
	end
	for key, r in pairs(PK.SpellRegistry.byKey) do
		if r.category == "seal" and ((aura.spellID and (r.spellID == aura.spellID or (r.ids and r.ids[aura.spellID])))
			or (r.name and r.name == aura.name)) then
			return key
		end
	end
	for _, entry in ipairs(PK.Spells.list) do
		if entry.category == "seal" then
			for _, n in ipairs(entry.names) do
				if n == aura.name then
					return entry.key
				end
			end
		end
	end
	return nil
end

-- Holy Seal reminders (option on by default): Holy doesn't get the generic
-- "No Seal" warning; the Seal Tracker shows Seal of Light / Seal of Wisdom
-- reminders instead (see Modules/SealTracker.lua).
function AS:HolySealMode()
	local s = PK.Config:GetModuleSettings("SealTracker")
	return PK.SpecProfile:GetSpec() == "holy" and s ~= nil and s.holySealReminders == true
end

-- The active Paladin aura: stance bar first (readable in combat), then buffs.
function AS:GetPaladinAura()
	local stance = self.stanceSpellID
	if stance then
		local info = Compat.GetSpellInfo(stance)
		return {
			name = info and info.name or "?",
			spellID = stance,
			icon = info and info.iconID,
			duration = 0,
			expirationTime = 0,
		}, "stance"
	end
	local aura = self:FindBySpellIDs(idsForCategory("aura"))
	if aura then
		return aura, "aura"
	end
	return nil
end

-- Another paladin's Aura of the same kind as yours, on you. Auras of one
-- kind don't stack, so one of the two is wasted. Forever only reveals the
-- caster (sourceUnit) when it's you (2026-09-27 probes), so an Aura like
-- yours that isn't yours is someone else's. Out of combat only.
-- ("isFromPlayerOrPlayerPet" can't tell: it's true for any player caster.)
function AS:GetDuplicateAura()
	if self.frozen then
		return nil
	end
	local mine = self:GetPaladinAura()
	if not mine or not mine.name then
		return nil
	end
	return self:Find(function(a)
		return a.name == mine.name and not AS.IsMine(a)
	end)
end

-- A specific Blessing on the player (registry key, e.g. "BLESSING_MIGHT"),
-- any rank, Greater version included. AS.IsMine(aura) says whether you cast it.
function AS:GetBlessingByKey(key)
	local names = PK.SpellRegistry:BlessingNames()
	-- Prefer your own copy if there are two.
	local other
	for _, a in ipairs(self.auras) do
		if self:Remaining(a) and names[a.name] == key then
			if AS.IsMine(a) then
				return a
			end
			other = other or a
		end
	end
	return other
end

-- Any Blessing on the player (from anyone, any rank).
function AS:GetBlessing()
	local names = PK.SpellRegistry:BlessingNames()
	return self:Find(function(a)
		return names[a.name] ~= nil
	end)
end

function AS:GetByKey(key)
	local r = PK.SpellRegistry:Get(key) or {}
	local entry = PK.Spells.byKey[key]
	-- Every confirmed ID and name counts (e.g. one Echo per Seal), so buffs
	-- that aren't in your spellbook (procs like Vengeance) still match.
	local known, names = {}, {}
	for _, id in ipairs(entry and entry.ids or {}) do
		known[id] = true
	end
	for _, n in ipairs(entry and entry.names or {}) do
		names[n] = true
	end
	if not (r.spellID or next(known) or next(names)) then
		return nil
	end
	return self:Find(function(a)
		return (r.spellID and a.spellID == r.spellID) or (r.ids and r.ids[a.spellID]) or known[a.spellID]
			or (r.name and a.name == r.name) or names[a.name]
	end)
end

-- Events --------------------------------------------------------------------------------------

local function queueScan()
	PK:Debounce("AuraService", 0.1, function()
		AS:Scan()
	end)
end

-- The Seal cast's own buff change comes right with it; later ones are the
-- Echo swap (see AS:OnTargetHit).
local CAST_AURA_WINDOW = 0.3
-- A buff change only counts for Echo if one of your melee hits on the target
-- follows within this long. Other buffs change too: a shield soaking a
-- mob's hit on you, procs from being hit (CurseForge report 2026-12-05: the
-- Seal of Command Echo timer refilled when mobs hit the player).
local CONFIRM_WINDOW = 1.0

-- Shows an Echo change from a buff update right away, and takes it back if
-- no hit on your target confirms it.
-- (Swings often arrive as Holy damage at the same moment as the buff change,
-- sometimes just before it: seen 2026-12-15, five real Echoes undone. Right on
-- your own swing the game may report no hit at all: seen 2026-12-24.)
local function provisional(now, store)
	if (AS.lastTargetHit and now - AS.lastTargetHit <= CAST_AURA_WINDOW)
		or (AS.swingAt and now - AS.swingAt <= CAST_AURA_WINDOW) then
		return store()
	end
	local undo = { at = now, echo = AS.echo, lastStoreAt = AS.lastStoreAt, twist = AS.twist, swingOpen = AS.swingOpen }
	local note = store()
	AS.provisional = undo
	C_Timer.After(CONFIRM_WINDOW, function()
		if AS.provisional == undo then
			AS.provisional = nil
			AS.echo, AS.lastStoreAt, AS.twist, AS.swingOpen = undo.echo, undo.lastStoreAt, undo.twist, undo.swingOpen
			AS:Trail("no hit followed: undone")
			PK:Fire("PK_AURAS_UPDATED")
		end
	end)
	return note
end

-- Your buffs changing in combat: the game still sends UNIT_AURA, only
-- its contents are hidden, but whether something was added, removed or
-- updated is readable. Echo uses it (it arrives up to ~0.6 s before the hit
-- report, seen 2026-11-27):
--  * twist pending + a buff swapped in and out = the Echo changing Seal;
--  * otherwise a buff updated (no add/remove) on a swing's schedule = a
--    new Echo copy of your Seal. The swing-timer check keeps other buffs'
--    updates from adding extra stacks, and the hit report that follows is
--    then "too soon" and doesn't count twice.
PK:RegisterEvent("UNIT_AURA", AS, function(_, _, unit, info)
	if not Compat.IsSecret(unit) and unit == "player" then
		if AS.frozen and type(info) == "table" and not Compat.IsSecret(info) then
			local now = GetTime()
			local added, removed = info.addedAuras ~= nil, info.removedAuraInstanceIDs ~= nil
			local updated = info.updatedAuraInstanceIDs ~= nil
			local note
			local tw = AS.twist
			local afterCast = not (AS.lastSealCast and now - AS.lastSealCast < CAST_AURA_WINDOW)
			if tw and added and removed and now - tw.at >= CAST_AURA_WINDOW then
				note = " = Echo swap" .. provisional(now, function()
					AS.twist = nil
					AS.lastStoreAt, AS.swingOpen = now, false
					return AS:StoreEcho(tw.seal, now)
				end)
			elseif updated and not added and not removed and not tw and afterCast and AS:HasUnsealedWrath()
				and PK.SpecProfile:GetSpec() == "ret" and not AS:TooSoonForSwing(now) then
				local seal = AS:GetSeal()
				if seal then
					note = " = Echo stack" .. provisional(now, function()
						AS.lastStoreAt, AS.swingOpen = now, false
						return AS:StoreEcho(seal, now)
					end)
				end
			end
			if note then
				PK:Fire("PK_AURAS_UPDATED")
			end
			if note or (AS.lastSealCast and now - AS.lastSealCast < 5) then
				AS:Trail("buffs" .. (added and " +" or "") .. (removed and " -" or "") .. (updated and " ~" or "")
					.. (note or ""))
			end
		end
		queueScan()
	end
end)

-- Predictions while blind ------------------------------------------------------------------
-- Forever hides your buffs in combat but not your own casts (probe #2), so
-- casts update the frozen snapshot: a new Seal replaces the old one,
-- Righteous Fury is refreshed, Twist of Light's Echo and Iron Creed are
-- inferred from the rules in their tooltips. Predicted auras carry
-- predicted = true and are shown with a * by the modules.

-- Unverified Forever durations; replaced by the real ones once seen out of combat.
local DEFAULT_DURATION = { TWIST_ECHO = 15, IRON_CREED = 6 } -- Echo: 15 s seen 2026-11-26


-- Registry entry for a cast: any learned rank's ID matches, and if the ID is
-- new (e.g. a rank learned since the last spellbook scan) the name decides.
-- Third return: true when only the name matched.
local function registryKeyFor(spellID)
	for key, r in pairs(PK.SpellRegistry.byKey) do
		if r.spellID == spellID or (r.ids and r.ids[spellID]) then
			return key, r
		end
	end
	local name = Compat.GetSpellName(spellID)
	if type(name) == "string" and not Compat.IsSecret(name) then
		for key, r in pairs(PK.SpellRegistry.byKey) do
			if r.known and r.name == name then
				return key, r, true
			end
		end
	end
	return nil
end

-- Spells you started yourself (UNIT_SPELLCAST_SENT). Effects the game casts
-- for you, like Seal of Command's damage (another spell with the same
-- name), never send one.
local sentAt = {}
PK:RegisterEvent("UNIT_SPELLCAST_SENT", AS, function(_, _, unit, _, _, spellID)
	local id = Secrets.SafeNumber(spellID)
	if not Compat.IsSecret(unit) and unit == "player" and id then
		sentAt[id] = GetTime()
	end
end)

local function predictedAura(spellID, name, icon, durationKey)
	local duration = learnedDuration[spellID] or DEFAULT_DURATION[durationKey or ""] or DEFAULT_SEAL_DURATION
	return {
		name = name or "?",
		spellID = spellID,
		icon = icon,
		duration = duration,
		expirationTime = GetTime() + duration,
		predicted = true,
	}
end

local function removeWhere(predicate)
	for i = #AS.auras, 1, -1 do
		if predicate(AS.auras[i]) then
			table.remove(AS.auras, i)
		end
	end
end

-- sent: known to be your own cast.
function AS:PredictCast(spellID, sent)
	local key, r, byName = registryKeyFor(spellID)
	if not key then
		return false
	end
	-- A Seal-named spell you didn't cast is the Seal's own effect (Seal of
	-- Command's damage on a hit), not a new Seal: it must not restart the bar.
	if byName and r.category == "seal" and not sent and not (sentAt[spellID] and GetTime() - sentAt[spellID] < 3) then
		self:Trail("Seal effect, not a cast")
		return false
	end
	local info = Compat.GetSpellInfo(spellID)
	local name, icon = (info and info.name) or r.name, (info and info.iconID) or r.icon
	local registry = PK.SpellRegistry

	if r.category == "seal" then
		local previous = self:GetSeal()
		local seals = idsForCategory("seal")
		removeWhere(function(a)
			return seals[a.spellID] or a.name:sub(1, 8) == "Seal of "
		end)
		self.predictedSeal = predictedAura(spellID, name, icon)
		self.lastSealCast = GetTime()
		-- A twist: a different Seal while an Echo is stored. The game swaps
		-- the Echo on a later attack (see AS:OnTargetHit / UNIT_AURA below).
		local echo = self:GetEcho()
		if echo and AS.EchoSeal(echo) ~= self.predictedSeal.name then
			self.twist = {
				at = GetTime(), seal = self.predictedSeal,
				oldSeal = previous or { name = AS.EchoSeal(echo), icon = echo.icon },
			}
		else
			self.twist = nil
		end
		-- Echo (Unsealed Wrath) changes on your next landed hit, not here:
		-- see AS:OnTargetHit.
		return true
	elseif key == "RIGHTEOUS_FURY" then
		removeWhere(function(a)
			return a.spellID == spellID
		end)
		self.auras[#self.auras + 1] = predictedAura(spellID, name, icon)
		return true
	elseif key == "HOLY_STRIKE" and registry:IsKnown("IRON_CREED") and self:GetByKey("RIGHTEOUS_FURY") then
		-- Iron Creed: Holy Strike with Righteous Fury active grants damage reduction.
		local ic = registry:Get("IRON_CREED")
		self.ironCreed = predictedAura(ic.spellID, ic.name or "Iron Creed", ic.icon, "IRON_CREED")
		return true
	end
	return false
end

-- Hits on your target in combat (UNIT_COMBAT, readable on Forever: the
-- action and "CRITICAL" are plain, only the amount is secret; checked
-- 2026-11-26). They drive two Ret procs while buffs are hidden:
--  * Unsealed Wrath (Echo): each landed melee hit stores a copy of your
--    active Seal for 15 s, up to 3 stacks; a hit with a different Seal
--    consumes them all, and that hit starts storing the new Seal.
--  * Vengeance: each critical hit adds a stack (up to 5) and restarts its
--    30 s timer.
-- Solo these are your hits. In a group other players' hits on the same
-- target count too, so it runs a little ahead; the * says it's a guess.
local ECHO_MAX, ECHO_DURATION = 3, 15
-- A swing landing this soon after a Seal cast still used the old Seal.
local SWING_GRACE = 0.6
-- Hits closer together than this are one swing as far as Echo goes...
local SAME_SWING = 0.5
-- ...and so are hits sooner than this share of your weapon speed after the
-- last stored swing (haste and parries can shorten a swing a little).
local SWING_FRACTION = 0.7
-- The game reports your swings (PLAYER_SWING, Forever). Once it has, only they
-- count: a hit belongs to a swing up to this long before it, or this long after.
local SWING_BEFORE, SWING_AFTER = 0.7, 0.3

local VENGEANCE_MAX, VENGEANCE_DURATION = 5, 30
AS.hitStats = { hits = 0, crits = 0 }

-- The Seal an Echo stores: predicted ones carry it, a real "Echo of
-- Command" buff names it (English clients; otherwise treated as unknown).
local function echoSeal(echo)
	if not echo then
		return nil
	end
	if echo.sealName then
		return echo.sealName
	end
	local suffix = type(echo.name) == "string" and echo.name:match("^Echo of (.+)$")
	return suffix and ("Seal of " .. suffix) or nil
end
AS.EchoSeal = echoSeal

local function stacksOf(aura)
	return (aura and aura.stacks and aura.stacks > 0) and aura.stacks or 1
end

-- Talents aren't always findable by name (Unsealed Wrath wasn't, 2026-11-27),
-- so any Echo buff seen this session, or playing Ret, counts too.
function AS:HasUnsealedWrath()
	local reg = PK.SpellRegistry
	if self:GetByKey("TWIST_ECHO") ~= nil then
		self.sawEcho = true
	end
	return self.sawEcho or reg:IsKnown("UNSEALED_WRATH") or reg:IsKnown("TWIST_OF_LIGHT")
		or PK.SpecProfile:GetSpec() == "ret"
end

-- A short trail of what happened in this fight (Seal presses, hits, crits),
-- saved with the after-fight check so the order of events can be read back.
local TRAIL_MAX = 120
function AS:Trail(entry)
	local t = self.hitStats.trail
	if not t then
		t = {}
		self.hitStats.trail = t
		self.hitStats.start = GetTime()
	end
	if #t < TRAIL_MAX then
		t[#t + 1] = string.format("%.1f %s", GetTime() - self.hitStats.start, entry)
	end
end

-- Short Seal name for the trail ("Seal of Command" -> "Command").
local function shortSeal(name)
	return type(name) == "string" and (name:match("^Seal of (.+)$") or name) or "?"
end

function AS:OnTargetHit(physical, crit)
	local now = GetTime()
	self.lastTargetHit = now
	-- any hit of yours confirms a buff change just counted for Echo
	if self.provisional and now - self.provisional.at <= CONFIRM_WINDOW then
		self.provisional = nil
	end
	self.hitStats.hits = self.hitStats.hits + 1
	local changed = false
	local result = ""
	local melee = physical or self.swingAt ~= nil -- swings can arrive as Holy damage
	if melee and not self:HasUnsealedWrath() then
		result = " (no Unsealed Wrath)"
	elseif melee and self.swingAt and self:TooSoonForSwing(now) then
		result = " (not a swing)"
		self.earlyHit = now -- unless its swing is reported right after
	elseif melee then
		local seal = unseenSealAura() or self:GetSeal()
		local tw = self.twist
		if tw and now - tw.at < SWING_GRACE then
			-- Already in flight when the Seal was cast: the game used the old
			-- Seal for it (seen 2026-11-27: hits 0.1-0.2 s after a twist
			-- never swapped the Echo).
			seal = tw.oldSeal
			result = " (old Seal, just cast)"
		elseif tw then
			self.twist = nil
		end
		if not seal then
			result = " (no Seal known)"
		elseif self:TooSoonForSwing(now) then
			-- Too soon after the last stored swing to be another auto-attack
			-- (seen 2026-11-27: a physical "hit" 1.3 s after a swap with a
			-- 3.4 s weapon, and the game's buffs didn't change for it).
			result = result .. " (too soon for a swing)"
		elseif self:EchoJustRead(now) then
			self.lastStoreAt, self.swingOpen = now, false
			result = result .. " (already on you)"
		else
			self.lastStoreAt, self.swingOpen = now, false
			result = result .. self:StoreEcho(seal, now)
			changed = true
		end
	end
	self:Trail((physical and "hit" or "holy") .. (crit and " CRIT" or "") .. result)
	return self:OnCrit(crit, now) or changed
end

-- Did the last readable scan already show the Echo of this very swing?
function AS:EchoJustRead(now)
	local real = not self.echo and self:GetByKey("TWIST_ECHO")
	return real and (real.expirationTime or 0) - now > ECHO_DURATION - SWING_BEFORE
end

-- Is `now` too soon after the last stored copy to be another swing? With the
-- game's swing reports: is there no swing of yours it could belong to?
function AS:TooSoonForSwing(now)
	if self.swingAt then
		return not (self.swingOpen and now - self.swingAt <= SWING_BEFORE)
	end
	return self.lastStoreAt ~= nil
		and now - self.lastStoreAt < math.max(SAME_SWING, SWING_FRACTION * (self.swingSpeed or 0))
end

-- Stores one copy of `seal` (Unsealed Wrath). Copies of another Seal are
-- used up first. Each copy lasts its own 15 s (stacks fall off one by one:
-- seen 2026-11-27, real stacks lower than all-at-once predicted).
-- Returns a short note for the trail.
function AS:StoreEcho(seal, now)
	local result = ""
	do
		do
			local echo = self:GetEcho()
			local copies = {}
			if echo and echoSeal(echo) == seal.name then
				if echo.copies then
					for _, t in ipairs(echo.copies) do
						copies[#copies + 1] = t
					end
				else
					for _ = 1, stacksOf(echo) do
						copies[#copies + 1] = echo.expirationTime or now
					end
				end
			elseif echo then
				result = " (used " .. shortSeal(echoSeal(echo)) .. " x" .. stacksOf(echo) .. ")"
			end
			copies[#copies + 1] = now + ECHO_DURATION
			while #copies > ECHO_MAX do
				table.remove(copies, 1)
			end
			self.echo = {
				name = "Echo", sealName = seal.name, icon = seal.icon, copies = copies, stacks = #copies,
				duration = ECHO_DURATION, expirationTime = now + ECHO_DURATION, predicted = true,
			}
			result = result .. " -> " .. shortSeal(seal.name) .. " x" .. #copies
		end
	end
	return result
end

-- Infusion of Light (Holy talent): a Flash of Light or Holy Shock crit
-- gives a buff that your next Holy Light uses. Your heals' crits are
-- readable in combat (UNIT_COMBAT "HEAL" + "CRITICAL"), but not whose heal
-- it was, so only a crit right after your own cast counts. Lasts 15 s
-- unless the real buff was seen with another duration.
local HEAL_CRIT_WINDOW = 0.6
local INFUSION_DURATION = 15
function AS:OnHealCrit(isHeal)
	local now = GetTime()
	if not (self.healCastAt and now - self.healCastAt < HEAL_CRIT_WINDOW) then
		return false
	end
	if not isHeal and self.healCastKey ~= "HOLY_SHOCK" then
		return false
	end
	if PK.SpecProfile:GetSpec() ~= "holy" then
		return false
	end
	self.healCastAt = nil
	local real = self:GetByKey("INFUSION_OF_LIGHT")
	local r = PK.SpellRegistry:Get("INFUSION_OF_LIGHT")
	local d = (real and real.duration and real.duration > 0 and real.duration) or self.infusionDuration or INFUSION_DURATION
	self.infusion = {
		name = (real and real.name) or (r and r.name) or "Infusion of Light",
		icon = (real and real.icon) or (r and r.icon) or Compat.GetSpellTexture(426065),
		stacks = 1, duration = d, expirationTime = now + d, predicted = true,
	}
	self:Trail((isHeal and "heal" or "Holy Shock") .. " CRIT after " .. tostring(self.healCastKey) .. " -> Infusion")
	return true
end

function AS:OnCrit(crit, now)
	local changed = false
	if crit and PK.SpecProfile:GetSpec() == "ret" then
		self.hitStats.crits = self.hitStats.crits + 1
		-- Like Echo, each crit's stack runs out on its own 30 s (seen
		-- 2026-11-27: real stacks well below an all-refresh guess).
		local v = self:GetProc("VENGEANCE")
		local r = PK.SpellRegistry:Get("VENGEANCE")
		local copies = {}
		if v and v.copies then
			for _, t in ipairs(v.copies) do
				copies[#copies + 1] = t
			end
		elseif v then
			for _ = 1, stacksOf(v) do
				copies[#copies + 1] = (v.expirationTime and v.expirationTime > 0) and v.expirationTime or now
			end
		end
		copies[#copies + 1] = now + VENGEANCE_DURATION
		while #copies > VENGEANCE_MAX do
			table.remove(copies, 1)
		end
		self.vengeance = {
			name = (v and v.name) or (r and r.name) or "Vengeance",
			icon = (v and v.icon) or (r and r.icon) or Compat.GetSpellTexture(20050),
			copies = copies, stacks = #copies,
			duration = VENGEANCE_DURATION, expirationTime = now + VENGEANCE_DURATION, predicted = true,
		}
		changed = true
	end
	return changed
end

-- Twist of Light's Echo: the real buff when readable, else the prediction.
function AS:GetEcho()
	local aura = self:GetByKey("TWIST_ECHO")
	-- Drop predicted copies that have run out; the stack count follows.
	local e = self.echo
	if e and e.copies then
		local now = GetTime()
		for i = #e.copies, 1, -1 do
			if e.copies[i] <= now then
				table.remove(e.copies, i)
			end
		end
		e.stacks = #e.copies
		if #e.copies == 0 then
			self.echo = nil
		end
	end
	local predicted = self.echo and self:Remaining(self.echo) and self.echo
	if predicted and (not aura or (predicted.expirationTime or 0) > (aura.expirationTime or 0)) then
		return predicted, "predicted"
	end
	if aura then
		return aura, self.frozen and "snapshot" or "aura"
	end
	return nil
end

-- Procs worth watching per spec (registry keys). Forever blocks every aura
-- read in combat (proc test 2026-11-26), so in combat these come from the
-- last out-of-combat look: the timer keeps running, the stacks are as of
-- the pull, and a proc gained or refreshed mid-fight isn't seen until
-- combat ends. Returns aura, "aura" | "snapshot".
AS.PROCS = { ret = { "VENGEANCE" }, holy = { "INFUSION_OF_LIGHT" }, prot = { "HOLY_SHIELD" } }
function AS:GetProc(key)
	local aura = self:GetByKey(key)
	-- Drop predicted Vengeance stacks that have run out.
	local pv = key == "VENGEANCE" and self.vengeance
	if pv and pv.copies then
		local now = GetTime()
		for i = #pv.copies, 1, -1 do
			if pv.copies[i] <= now then
				table.remove(pv.copies, i)
			end
		end
		pv.stacks = #pv.copies
		if #pv.copies == 0 then
			self.vengeance = nil
		end
	end
	local p = (key == "VENGEANCE" and self.vengeance) or (key == "INFUSION_OF_LIGHT" and self.infusion) or nil
	local predicted = p and self:Remaining(p) and p
	if predicted and (not aura or (predicted.expirationTime or 0) > (aura.expirationTime or 0)) then
		return predicted, "predicted"
	end
	if aura then
		return aura, self.frozen and "snapshot" or "aura"
	end
	return nil
end

function AS:GetIronCreed()
	local aura = self:GetByKey("IRON_CREED")
	if aura then
		return aura, "aura"
	end
	if self.ironCreed and self:Remaining(self.ironCreed) then
		return self.ironCreed, "predicted"
	end
	return nil
end

PK:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED", AS, function(_, _, unit, _, spellID)
	if Compat.IsSecret(unit) or unit ~= "player" then
		return
	end
	local id = Secrets.SafeNumber(spellID)
	if not AS.frozen then
		local key, r
		if id then
			key, r = registryKeyFor(id)
		end
		if key and r.category == "seal" and sentAt[id] and GetTime() - sentAt[id] < 3 then
			unseenSeal = { spellID = id, at = GetTime() }
		end
		return
	end
	if id then
		local n = Compat.GetSpellName(id)
		AS:Trail("cast " .. ((type(n) == "string" and not Compat.IsSecret(n)) and n or tostring(id)))
	end
	if id then
		local key = registryKeyFor(id)
		if key == "FLASH_OF_LIGHT" or key == "HOLY_SHOCK" then
			AS.healCastAt, AS.healCastKey = GetTime(), key
		elseif key == "HOLY_LIGHT" and AS.infusion then
			AS.infusion = nil
			AS:Trail("Holy Light used Infusion")
			PK:Fire("PK_AURAS_UPDATED")
		end
	end
	if id and AS:PredictCast(id) then
		PK:Fire("PK_AURAS_UPDATED")
	end
end)


-- weapon 0 is the main hand, the only one a Paladin swings.
PK:RegisterEvent("PLAYER_SWING", AS, function(_, _, _, weapon)
	local hand = Secrets.SafeNumber(weapon)
	if hand and hand ~= 0 then
		return
	end
	-- Also before buffs are hidden: the opening swing starts the fight. (A
	-- readable scan replaces the count with the real one.)
	local now = GetTime()
	AS:Trail("swing")
	AS.swingAt, AS.swingOpen = now, true
	local early = AS.earlyHit
	AS.earlyHit = nil
	if early and now - early <= SWING_AFTER and AS:OnTargetHit(true, false) then
		PK:Fire("PK_AURAS_UPDATED")
	end
end)

local MISSES = { MISS = true, DODGE = true, PARRY = true }

PK:RegisterEvent("UNIT_COMBAT", AS, function(_, _, unit, action, descriptor, _, school)
	if Compat.IsSecret(unit) or Compat.IsSecret(action) then
		return
	end
	local crit = not Compat.IsSecret(descriptor) and type(descriptor) == "string"
		and descriptor:find("CRITICAL", 1, true) ~= nil
	local physical = not Compat.IsSecret(school) and school == 1
	-- Infusion of Light: a critical heal (any unit) or a Holy Shock damage
	-- crit on your target, right after your own Flash of Light / Holy Shock.
	if AS.frozen and crit and (action == "HEAL" or (action == "WOUND" and unit == "target" and not physical)) then
		if AS:OnHealCrit(action == "HEAL") then
			PK:Fire("PK_AURAS_UPDATED")
		end
	end
	-- "target" only: the same hit also arrives as nameplateN / softenemy.
	if unit == "target" and MISSES[action] and not (IsInGroup and IsInGroup()) then
		AS.swingOpen = false -- your swing didn't land (in a group it may be anyone's)
	end
	if unit ~= "target" or action ~= "WOUND" then
		return
	end
	if AS:OnTargetHit(physical, crit and AS.frozen) then
		PK:Fire("PK_AURAS_UPDATED")
	end
end)

PK:RegisterEvent("UPDATE_SHAPESHIFT_FORM", AS, queueScan)
PK:RegisterEvent("PLAYER_REGEN_ENABLED", AS, queueScan)
PK:RegisterEvent("PLAYER_REGEN_DISABLED", AS, queueScan)
PK:RegisterEvent("PLAYER_ENTERING_WORLD", AS, queueScan)
PK:On("PK_READY", AS, function()
	AS:Scan()
end)
PK:On("PK_SPELLS_UPDATED", AS, queueScan)
