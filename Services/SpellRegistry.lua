local _, PK = ...

-- Resolves every Data/Spells.lua entry to the player's actual spell (ID,
-- name, icon, known) from the spellbook, and keeps it current as spells are
-- learned. Modules look spells up here by key instead of calling APIs.
-- Fires PK_SPELLS_UPDATED after each refresh.

local Compat = PK.Compat
local Spells = PK.Spells
local R = { byKey = {} }
PK.SpellRegistry = R

-- Rebuilds the cache. Returns the number of known registry spells.
function R:Refresh()
	local book = Compat.ScanSpellbook()
	local index = Spells.IndexSpellbook(book)
	local known = 0
	local byKey = {}
	for _, entry in ipairs(Spells.list) do
		local r = Spells.Resolve(entry, index)
		r.key = entry.key
		r.category = entry.category
		r.spec = entry.spec
		if r.spellID then
			r.icon = Compat.GetSpellTexture(r.spellID)
		end
		if r.known then
			known = known + 1
		end
		byKey[entry.key] = r
	end
	self.byKey = byKey
	self.blessingNames = nil
	PK:Debug("SpellRegistry: %d known of %d", known, #Spells.list)
	PK:Fire("PK_SPELLS_UPDATED")
	return known
end

-- { spellID, name, icon, known, method, category, spec } or nil.
function R:Get(key)
	return self.byKey[key]
end

function R:IsKnown(key)
	local r = self.byKey[key]
	return r ~= nil and r.known == true
end

-- Every name a Blessing's buff can have -> its key, Greater versions included
-- ("Greater Blessing of Might" -> "BLESSING_MIGHT"), in English and in the
-- client's language, also for Blessings you haven't learned. Spell names can
-- load late and are slow to ask for: kept, but rebuilt after a minute.
function R:BlessingNames()
	if self.blessingNames and GetTime() - self.blessingNamesAt < 60 then
		return self.blessingNames
	end
	local names = {}
	for _, entry in ipairs(Spells.list) do
		local key = entry.category == "blessing" and entry.key or PK.Blessings.GREATER[entry.key]
		if key then
			for _, name in ipairs(Spells.LookupNames(entry)) do
				names[name] = key
			end
			local r = self:Get(entry.key)
			if r and r.name then
				names[r.name] = key
			end
		end
	end
	self.blessingNames, self.blessingNamesAt = names, GetTime()
	return names
end

-- Number of known spells hinting at each tree: { holy = n, prot = n, ret = n }.
function R:CountKnownBySpec()
	local counts = { holy = 0, prot = 0, ret = 0 }
	for _, r in pairs(self.byKey) do
		if r.known and r.spec and counts[r.spec] then
			counts[r.spec] = counts[r.spec] + 1
		end
	end
	return counts
end

local function queueRefresh()
	PK:Debounce("SpellRegistry", 0.3, function()
		R:Refresh()
	end)
end

PK:RegisterEvent("SPELLS_CHANGED", R, queueRefresh)
PK:RegisterEvent("LEARNED_SPELL_IN_SKILL_LINE", R, queueRefresh)
