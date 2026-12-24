local _, PK = ...

-- Reads and writes PallyPower's addon messages (prefix PLPWR), so paladins running
-- PallyPower Forever, PP Forever or Hand of Light show up in our grid.
-- Pure Lua (no game calls), written from the message format alone; none of
-- PallyPower's code is used. Format notes: private/pallypower-protocol.md.
--
-- PP.Parse(text) returns a table with `type` and the fields below, or nil:
--   REQ                                     "send me your state"
--   SELF    blessings (set), classes        a paladin's own row
--   ASELF   auras (set), aura               their Auras and assigned Aura
--   ASSIGN  paladin, class, key             one cell (key nil = none)
--   PASSIGN paladin, classes                a whole row
--   MASSIGN paladin, key                    one Blessing for every class
--   NASSIGN entries = { { paladin, class, target, key }, ... }
--   AASSIGN paladin, aura
--   CLEAR   skipAuras
--   FREEASSIGN yes                          "others may change my row"
-- classes: { CLASS = key } for every class PallyPower sends, key false = none.
-- Blessings and Auras we don't have (Sanctuary, Sacrifice, ...) read as none.

local PP = {}
PK.PallyPower = PP

PP.PREFIX = "PLPWR"
PP.MAX_LENGTH = 250 -- the most Comm:Send accepts

-- PallyPower's class order on Forever.
PP.CLASSES = { "WARRIOR", "ROGUE", "PRIEST", "DRUID", "PALADIN", "HUNTER", "MAGE", "WARLOCK", "SHAMAN" }
PP.BLESSINGS = { "BLESSING_WISDOM", "BLESSING_MIGHT", "BLESSING_KINGS", "BLESSING_SALVATION", "BLESSING_LIGHT" }
PP.AURAS = { "AURA_DEVOTION", "AURA_RETRIBUTION", "AURA_CONCENTRATION", "AURA_SHADOW", "AURA_FROST",
	"AURA_FIRE", "AURA_SANCTITY" }

local function blessing(code)
	return PP.BLESSINGS[tonumber(code) or 0]
end

local function aura(code)
	return PP.AURAS[tonumber(code) or 0]
end

-- "WA..." -> one key (or false) per class, in PallyPower's order.
local function classString(s)
	if type(s) ~= "string" then
		return nil
	end
	local classes = {}
	for i, class in ipairs(PP.CLASSES) do
		local c = s:sub(i, i)
		classes[class] = (c ~= "" and blessing(c)) or false
	end
	return classes
end

-- Pairs of characters, one per spell: "nn" = not known.
local function knownSet(s, list)
	local set = {}
	for i, key in ipairs(list) do
		local pair = s:sub(i * 2 - 1, i * 2)
		if #pair == 2 and pair:sub(1, 1) ~= "n" then
			set[key] = true
		end
	end
	return set
end

-- Names on the wire: NASSIGN writes spaces as "_".
function PP.Unwire(name)
	return (name:gsub("_", " "))
end

function PP.Parse(text)
	if type(text) ~= "string" or text == "" or #text > 255 then
		return nil
	end
	if text == "REQ" then
		return { type = "REQ" }
	end
	local ranks, assign = text:match("^SELF ([0-9a-fn]*)@([0-9n]*)$")
	if ranks then
		return { type = "SELF", blessings = knownSet(ranks, PP.BLESSINGS), classes = classString(assign) }
	end
	ranks, assign = text:match("^ASELF ([0-9a-fn]*)@([0-9n]*)$")
	if ranks then
		return { type = "ASELF", auras = knownSet(ranks, PP.AURAS), aura = aura(assign) }
	end
	local paladin, class, code = text:match("^ASSIGN (.+) (%d+) (%d+)$")
	if paladin then
		local c = PP.CLASSES[tonumber(class)]
		return c and { type = "ASSIGN", paladin = paladin, class = c, key = blessing(code) } or nil
	end
	paladin, assign = text:match("^PASSIGN (.+)@([0-9n]*)$")
	if paladin then
		return { type = "PASSIGN", paladin = paladin, classes = classString(assign) }
	end
	paladin, code = text:match("^MASSIGN (.+) (%d+)$")
	if paladin then
		return { type = "MASSIGN", paladin = paladin, key = blessing(code) }
	end
	paladin, code = text:match("^AASSIGN (.+) (%d+)$")
	if paladin then
		return { type = "AASSIGN", paladin = paladin, aura = aura(code) }
	end
	local body = text:match("^NASSIGN (.+)$")
	if body then
		local entries = {}
		for part in (body .. "@"):gmatch("([^@]*)@") do
			local p, cl, target, k = part:match("^(%S+) (%d+) (%S+) (%d+)$")
			local c = cl and PP.CLASSES[tonumber(cl)]
			if c then
				entries[#entries + 1] = { paladin = PP.Unwire(p), class = c, target = PP.Unwire(target), key = blessing(k) }
			end
		end
		return #entries > 0 and { type = "NASSIGN", entries = entries } or nil
	end
	local free = text:match("^FREEASSIGN (%u+)")
	if free then
		return { type = "FREEASSIGN", yes = free == "YES" }
	end
	if text:match("^CLEAR") then
		return { type = "CLEAR", skipAuras = text:find("SKIP", 1, true) ~= nil }
	end
	return nil
end

-- A chat name as PallyPower writes it ("First Last", maybe "-Realm") in the
-- form our roster uses ("First Last").
function PP.CleanName(name)
	if type(name) ~= "string" then
		return nil
	end
	return (PP.Unwire(name):match("^([^%-]+)") or name)
end

-- Writing ----------------------------------------------------------------------------------------

local function indexOf(list, key)
	for i, k in ipairs(list) do
		if k == key then
			return i
		end
	end
	return nil
end

-- Our key -> PallyPower's number (0 = none); nil for a Blessing it lacks.
function PP.BlessingCode(key)
	if key == nil or key == false then
		return 0
	end
	return indexOf(PP.BLESSINGS, key)
end

function PP.AuraCode(key)
	if key == nil then
		return 0
	end
	return indexOf(PP.AURAS, key)
end

function PP.Wire(name)
	return (name:gsub(" ", "_"))
end

-- known: { key = rank } ("nn" for keys not in it); talent points are sent as 0.
local function rankPairs(known, list, count)
	local out = {}
	for i = 1, count do
		local rank = list[i] and known[list[i]]
		out[i] = rank and string.format("%x0", math.max(1, math.min(15, rank))) or "nn"
	end
	return table.concat(out)
end

local function classChars(classes)
	local out = {}
	for i, class in ipairs(PP.CLASSES) do
		local code = classes and PP.BlessingCode(classes[class])
		out[i] = (code and code > 0) and tostring(code) or "n"
	end
	return table.concat(out)
end

-- Your own row: Blessings known (6 slots), then one Blessing per class.
function PP.EncodeSelf(known, classes)
	return "SELF " .. rankPairs(known or {}, PP.BLESSINGS, 6) .. "@" .. classChars(classes)
end

-- Your own Auras (7 slots) and the Aura you're on.
function PP.EncodeAuraSelf(known, aura)
	return "ASELF " .. rankPairs(known or {}, PP.AURAS, 7) .. "@" .. (PP.AuraCode(aura) or 0)
end

-- One cell of someone's row. nil if PallyPower has no such Blessing.
function PP.EncodeAssign(paladin, class, key)
	local c, code = indexOf(PP.CLASSES, class), PP.BlessingCode(key)
	return (c and code) and string.format("ASSIGN %s %d %d", paladin, c, code) or nil
end

function PP.EncodeAuraAssign(paladin, aura)
	local code = PP.AuraCode(aura)
	return code and string.format("AASSIGN %s %d", paladin, code) or nil
end

-- Per-player exceptions: list of { class, target, key } -> messages of up
-- to 5 each, fewer with long names. key nil clears one; Blessings PallyPower lacks are skipped.
function PP.EncodeExceptions(paladin, list)
	local out, parts = {}, {}
	local function flush()
		if #parts > 0 then
			out[#out + 1] = "NASSIGN " .. table.concat(parts, "@")
			parts = {}
		end
	end
	for _, e in ipairs(list) do
		local c, code = indexOf(PP.CLASSES, e.class), PP.BlessingCode(e.key)
		if c and code then
			local part = string.format("%s %d %s %d", PP.Wire(paladin), c, PP.Wire(e.target), code)
			if #parts == 5 or #("NASSIGN " .. table.concat(parts, "@") .. "@" .. part) > PP.MAX_LENGTH then
				flush()
			end
			parts[#parts + 1] = part
		end
	end
	flush()
	return out
end
