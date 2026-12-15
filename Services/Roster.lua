local _, PK = ...

-- Group roster for the Blessing Manager: who is in the group, their class,
-- whether they can be buffed right now, and which Blessings they have.
-- Scans only out of combat (group auras are secret in combat); in combat
-- the last scan is kept. Each member's Blessings are kept with their
-- expiration times so the buff button can pick the lowest timer.
-- Fires PK_ROSTER_UPDATED.

local Compat = PK.Compat
local Secrets = PK.Secrets
local Roster = { members = {}, paladins = {} }
-- Battlegrounds hide everyone's buffs, so there the buff button goes by your
-- own casts: given[id][key] = expiration, tried[id] = last press that didn't
-- turn into a cast. Only used in a PvP match (see Compat.InPvPMatch).
local given, tried = {}, {}
PK.Roster = Roster

-- "Blessing of Might" / "Greater Blessing of Might" -> "BLESSING_MIGHT"
local function blessingNameMap()
	local map = {}
	for _, entry in ipairs(PK.Spells.list) do
		local key = entry.category == "blessing" and entry.key or PK.Blessings.GREATER[entry.key]
		if key then
			for _, name in ipairs(entry.names) do
				map[name] = key
			end
			-- Localized name from the player's spellbook, if resolved.
			local r = PK.SpellRegistry:Get(entry.key)
			if r and r.name then
				map[r.name] = key
			end
		end
	end
	return map
end

local function units()
	local list = {}
	local n = GetNumGroupMembers and GetNumGroupMembers() or 0
	if IsInRaid and IsInRaid() then
		for i = 1, n do
			list[#list + 1] = "raid" .. i
		end
	else
		list[1] = "player"
		if IsInGroup and IsInGroup() then
			for i = 1, 4 do
				list[#list + 1] = "party" .. i
			end
		end
	end
	return list
end

local function safeCall(fn, ...)
	if not fn then
		return nil
	end
	local ok, v = pcall(fn, ...)
	if not ok or Compat.IsSecret(v) then
		return nil
	end
	return v
end

-- Names your Oath of Light can show up as (registry + localized name).
local function oathNames()
	local names = {}
	for _, n in ipairs(PK.Spells.byKey.OATH_OF_LIGHT and PK.Spells.byKey.OATH_OF_LIGHT.names or {}) do
		names[n] = true
	end
	local r = PK.SpellRegistry:Get("OATH_OF_LIGHT")
	if r and r.name then
		names[r.name] = true
	end
	return names
end

-- Blessings on a unit as { key = expirationTime } (0 = no expiry), or nil
-- if the unit's buffs can't be read. Second return: your own Oath of Light
-- on them as { expirationTime, duration, spellID }, if any. Third (only when
-- the first is nil): the Blessings that could be read.
local function readBlessings(unit, nameMap, oaths)
	local list, _, err = Compat.GetAuras(unit, "HELPFUL")
	local set, oath = {}, nil
	local unreadable = err ~= nil
	Roster.lastReadError = err or Roster.lastReadError
	for _, a in ipairs(list) do
		local name = Secrets.SafeString(select(2, Secrets.Field(a, "name")))
		if not name then
			unreadable = true
			name = ""
		end
		-- Only "player" when you cast it (Forever hides other casters).
		if oaths[name] and Secrets.SafeString(select(2, Secrets.Field(a, "sourceUnit"))) == "player" then
			oath = {
				expirationTime = Secrets.SafeNumber(select(2, Secrets.Field(a, "expirationTime"))) or 0,
				duration = Secrets.SafeNumber(select(2, Secrets.Field(a, "duration"))),
				spellID = Secrets.SafeNumber(select(2, Secrets.Field(a, "spellId"))),
			}
		end
		local key = nameMap[name]
		if key then
			local exp = Secrets.SafeNumber(select(2, Secrets.Field(a, "expirationTime"))) or 0
			-- Real length per Blessing name (a Greater one has its own).
			local length = Secrets.SafeNumber(select(2, Secrets.Field(a, "duration")))
			if length and length > 60 and PK.db then
				PK.db.blessingLengths = PK.db.blessingLengths or {}
				PK.db.blessingLengths[name] = length
			end
			-- Keep the longest copy if the blessing shows up twice.
			if set[key] == nil or exp == 0 or (set[key] ~= 0 and exp > set[key]) then
				set[key] = exp
			end
		end
	end
	if unreadable then
		return nil, nil, set
	end
	return set, oath
end

local function idOf(m)
	return m.guid or m.name
end

-- Your Blessing landed on m in a PvP match.
function Roster:NoteGiven(m, key, expirationTime)
	local id = idOf(m)
	given[id] = given[id] or {}
	given[id][key] = expirationTime
	tried[id] = nil
	if m.guess then
		m.guess[key] = expirationTime
	end
	m.triedAt = nil
end

-- A press on m didn't become a cast (line of sight, range): others go first.
function Roster:NoteTried(m)
	m.triedAt = GetTime()
	tried[idOf(m)] = m.triedAt
end

function Roster:FindUnit(unit)
	for _, m in ipairs(self.members) do
		if m.unit == unit then
			return m
		end
	end
	return nil
end

function Roster:Scan()
	if Compat.InCombat() then
		return false
	end
	local nameMap, oaths = blessingNameMap(), oathNames()
	local members, paladins = {}, {}
	for _, unit in ipairs(units()) do
		if safeCall(UnitExists, unit) then
			local name = Compat.UnitDisplayName(unit) or safeCall(UnitName, unit)
			-- UnitClass returns localized name, token; pcall adds a leading ok flag.
			local _, _, class = pcall(UnitClass, unit)
			class = Secrets.SafeString(class)
			if name and class then
				local online = safeCall(UnitIsConnected, unit) ~= false
				local dead = safeCall(UnitIsDeadOrGhost, unit) == true
				local visible = safeCall(UnitIsVisible, unit) ~= false
				local m = {
					unit = unit,
					guid = Compat.UnitGUID(unit),
					name = name,
					-- "TANK" / "HEALER" / "DAMAGER" / "NONE" when the game reports roles.
					role = Secrets.SafeString(safeCall(UnitGroupRolesAssigned, unit)),
					class = class,
					online = online,
					dead = dead,
					visible = visible,
					usable = online and not dead and visible,
				}
				local partial
				m.buffs, m.myOath, partial = readBlessings(unit, nameMap, oaths)
				if not m.buffs and Compat.InPvPMatch() then
					local id = idOf(m)
					if dead then
						given[id] = nil -- Blessings don't survive death
					end
					m.guess = partial or {}
					for key, exp in pairs(given[id] or {}) do
						m.guess[key] = m.guess[key] or exp
					end
					m.triedAt = tried[id]
				end
				members[#members + 1] = m
				if class == "PALADIN" then
					paladins[#paladins + 1] = m
				end
			end
		end
	end
	self.members, self.paladins = members, paladins
	PK:Fire("PK_ROSTER_UPDATED")
	return true
end

-- The member with this GUID (or, failing that, this display name).
function Roster:Find(id)
	for _, m in ipairs(self.members) do
		if (m.guid and m.guid == id) or m.name == id then
			return m
		end
	end
	return nil
end

-- Is this player (GUID or name) the group leader or an assistant?
function Roster:IsLeaderOrAssist(id)
	if not (IsInGroup and IsInGroup()) then
		return id == Compat.UnitGUID("player") or id == Compat.UnitDisplayName("player")
	end
	local m = self:Find(id)
	if m then
		return safeCall(UnitIsGroupLeader, m.unit) == true or safeCall(UnitIsGroupAssistant, m.unit) == true
	end
	return false
end

-- May this player (GUID or name) change other paladins' Blessing rows?
-- In a party, anyone in it can; in a raid, only the leader and assistants.
function Roster:CanEditAnyRow(id)
	if IsInRaid and IsInRaid() then
		return self:IsLeaderOrAssist(id)
	end
	if not (IsInGroup and IsInGroup()) then
		return self:IsLeaderOrAssist(id)
	end
	return self:Find(id) ~= nil or id == Compat.UnitGUID("player") or id == Compat.UnitDisplayName("player")
end

-- Range check for casting `spellName` on unit: true, false, or nil if unknown.
function Roster:InRange(spellName, unit)
	if unit == "player" then
		return true
	end
	local fn = Compat.Resolve("C_Spell.IsSpellInRange")
	if not fn then
		return nil
	end
	local ok, v = pcall(fn, spellName, unit)
	if not ok or Compat.IsSecret(v) then
		return nil
	end
	return v
end

local function queueScan()
	PK:Debounce("Roster", 0.5, function()
		Roster:Scan()
	end)
end

-- In a PvP match nothing announces a death or someone coming into range, so
-- look every few seconds (deaths also during combat, scans only outside it).
local pvpTicker
PK:RegisterEvent("PLAYER_ENTERING_WORLD", Roster, function(_, _, _, isReload)
	-- A /reload mid-match must not forget who you blessed.
	local kept = isReload and Compat.InPvPMatch() and PK.db and PK.db.pvpGiven
	given, tried = type(kept) == "table" and kept or {}, {}
	if PK.db then
		PK.db.pvpGiven = Compat.InPvPMatch() and given or nil
	end
	if pvpTicker then
		pvpTicker:Cancel()
		pvpTicker = nil
	end
	if Compat.InPvPMatch() and C_Timer.NewTicker then
		pvpTicker = C_Timer.NewTicker(3, function()
			for _, m in ipairs(Roster.members) do
				if given[idOf(m)] and safeCall(UnitIsDeadOrGhost, m.unit) == true then
					given[idOf(m)] = nil
				end
			end
			Roster:Scan()
		end)
	end
end)

PK:RegisterEvent("GROUP_ROSTER_UPDATE", Roster, queueScan)
PK:RegisterEvent("PLAYER_REGEN_ENABLED", Roster, queueScan)
PK:RegisterEvent("UNIT_AURA", Roster, function(_, _, unit)
	if Compat.InCombat() or Compat.IsSecret(unit) or type(unit) ~= "string" then
		return
	end
	if unit == "player" or unit:find("^party") or unit:find("^raid") then
		queueScan()
	end
end)
PK:On("PK_READY", Roster, queueScan)
PK:On("PK_SPELLS_UPDATED", Roster, queueScan)
