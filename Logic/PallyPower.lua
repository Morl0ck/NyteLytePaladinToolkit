local _, PK = ...

-- Reads PallyPower's addon messages (prefix PLPWR), so paladins running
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
-- classes: { CLASS = key } for every class PallyPower sends, key false = none.
-- Blessings and Auras we don't have (Sanctuary, Sacrifice, ...) read as none.

local PP = {}
PK.PallyPower = PP

PP.PREFIX = "PLPWR"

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
