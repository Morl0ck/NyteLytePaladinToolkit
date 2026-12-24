-- The Echo crest: shield, wings, weapon.
local P = NyteLytePaladinToolkit
local ED, ST, AS = P.EchoDisplay, P.modules.SealTracker, P.AuraService
local s = P.Config:GetModuleSettings("SealTracker")
local d = P.Config.BuildDefaults().moduleSettings.SealTracker
assert(d.echoLook == "suns" and d.crestWeapon == "hammer" and d.crestDown == false, "the look only changes when you pick it")
local realSpec, realCreate = P.SpecProfile.GetSpec, CreateFrame
local kept = { AS.auras, AS.frozen, AS.predictedSeal, AS.echo, AS.twist, s.echoLook }
P.SpecProfile.GetSpec = function() return "ret" end

-- Every picture it can ask for is there.
s.echoLook = "crest"
local want = { hammer = { "Hammer", "HammerDown" }, axe = { "Axe", "AxeDown" }, sword = { "Sword", "SwordDown" } }
for weapon, names in pairs(want) do
	for i, down in ipairs({ false, true }) do
		s.crestWeapon, s.crestDown = weapon, down
		assert(ED.Weapon() == names[i], weapon .. ": " .. ED.Weapon())
	end
end
s.crestWeapon, s.crestDown = "spoon", false
assert(ED.Weapon() == "Hammer", "a bad saved value: the hammer")
s.echoLook = "nonsense"
assert(ED.Look() == "suns", "a bad saved look: the suns")
s.echoLook, s.crestWeapon = "crest", "axe"

-- Our own count, without the game's version.
ED.gameFailed = true
local function guess(stacks, seal)
	AS.auras, AS.frozen, AS.twist = {}, true, nil
	AS.predictedSeal = nil
	AS.echo = nil
	if stacks > 0 then
		local copies = {}
		for i = 1, stacks do copies[i] = GetTime() + 12 end
		AS.echo = { name = "Echo", sealName = seal, copies = copies, stacks = stacks, duration = 15,
			expirationTime = GetTime() + 12, predicted = true }
	end
	ST:UpdateEcho()
	local c, out = ED.crest, {}
	for _, part in ipairs({ "field", "shield", "wings", "weapon" }) do
		if c[part]:IsShown() then out[#out + 1] = part end
	end
	return table.concat(out, " ")
end
ED.GameDraws = (function(real) ED.realDraws = real return function() return false end end)(ED.GameDraws)
assert(guess(0) == "", "nothing lit without an Echo")
assert(guess(1, "Seal of Command") == "field shield", "one: the shield")
assert(guess(2, "Seal of Command") == "field shield wings", "two: the wings")
assert(guess(3, "Seal of Command") == "field shield wings weapon", "three: the weapon")
local red
ED.crest.field.SetVertexColor = function(_, r, g, b) red = r .. " " .. g .. " " .. b end
guess(1, "Seal of Command")
local command = red
guess(1, "Seal of Righteousness")
assert(command ~= red, "the shield shows whose Echo it is")
for _, look in ipairs({ "suns", "icon" }) do
	s.echoLook = look
	assert(guess(3, "Seal of Command") == "" and ED.lit == 3, look .. ": no crest")
end
s.echoLook = "crest"
ED.GameDraws, ED.realDraws = ED.realDraws, nil

-- The game's version: real stacks, the picked weapon, the Seal's color.
if not MOCK_NO_AURAS then
	local slots = {}
	CreateFrame = function(kind, name, parent, template)
		local f = realCreate(kind, name, parent, template)
		if kind == "AuraContainer" then
			f.AddAuraSlot = function(_, key, _, opts)
				local b = MOCK.newFrame("AuraButton")
				b.SetApplicationBar = function(_, _, o) b.from = o.minApplications end
				opts.initializeFrame(b)
				slots[key] = { from = b.from or 1, ids = opts.candidateFilters.includeSpellIDs, on = true }
			end
			f.SetAuraSlotEnabled = function(_, key, on) slots[key].on = on end
		end
		return f
	end
	AS.auras, AS.frozen, AS.echo = {}, false, nil
	ED.DropGame() -- an earlier test built it
	ED.gameFailed, ED.gameLook = nil, nil
	ST:UpdateEcho()
	CreateFrame = realCreate
	local function reads(id, stacks)
		local out = {}
		for key, slot in pairs(slots) do
			if key:find("^crest") and slot.on and slot.ids[id] and stacks >= slot.from then out[#out + 1] = key end
		end
		table.sort(out)
		return table.concat(out, " ")
	end
	assert(not ED.gameFailed, tostring(P.db.gameEcho and P.db.gameEcho.err))
	assert(reads(1311703, 0) == "")
	assert(reads(1311703, 1) == "crestField_SEAL_COMMAND crestShield", reads(1311703, 1))
	assert(reads(1311704, 2) == "crestField_SEAL_RIGHTEOUSNESS crestShield crestWings", reads(1311704, 2))
	assert(reads(1311703, 3) == "crestAxe crestField_SEAL_COMMAND crestGlow crestShield crestWings", reads(1311703, 3))
	-- Read from real buffs on 2026-12-24.
	assert(reads(1328198, 1) == "crestField_SEAL_LIGHT crestShield", "Echo of Light: " .. reads(1328198, 1))
	assert(reads(1328206, 2) == "crestField_SEAL_WISDOM crestShield crestWings", "Echo of Wisdom: " .. reads(1328206, 2))
	s.crestDown = true
	ST:UpdateEcho()
	assert(reads(1311703, 3):find("crestAxeDown ", 1, true) and not reads(1311703, 3):find("crestAxe ", 1, true), "flipped live")
	assert(not slots.sun1.on and not slots.icon.on, "only one look at a time")
	s.echoLook = "suns"
	ST:UpdateEcho()
	assert(reads(1311703, 3) == "" and slots.sun1.on, "back to the suns")
end
AS.auras, AS.frozen, AS.predictedSeal, AS.echo, AS.twist, s.echoLook = unpack(kept, 1, 6)
s.crestWeapon, s.crestDown = "hammer", false
P.SpecProfile.GetSpec = realSpec
ST:Render()
-- Read out of combat, whatever the client's language.
for _, id in ipairs({ 1328198, 1328206 }) do
	AS.auras = { { name = "?", spellID = id, stacks = 2, duration = 15, expirationTime = GetTime() + 9 } }
	assert(AS:GetByKey("TWIST_ECHO"), "known as an Echo: " .. id)
end
AS:Scan()
