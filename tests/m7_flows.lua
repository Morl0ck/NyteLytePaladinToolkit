-- Buffs drawn by the game (UI/GameAuras.lua) in the Seal Tracker.
local P = NyteLytePaladinToolkit
local GA, ST, AS = P.GameAuras, P.modules.SealTracker, P.AuraService
if MOCK_NO_AURAS then
	return
end
-- Without Blizzard's container (every flow before this one) the guesses stay.
assert(not ST.GameDraws("ECHO"), "no container: guesses show")

local realCreate, realSpec = CreateFrame, P.SpecProfile.GetSpec
local containers = {}
local function open()
	assert(not MOCK.combat and not MOCK.hideAuras, "the game refuses changes while buffs are hidden")
end
CreateFrame = function(kind, name, parent, template)
	local f = realCreate(kind, name, parent, template)
	if kind == "AuraContainer" then
		assert(template == "CustomAuraContainerTemplate")
		f.slots = {}
		containers[#containers + 1] = f
		f.AddAuraSlot = function(_, key, filter, opts)
			open()
			assert(filter == "HELPFUL" and next(opts.candidateFilters.includeSpellIDs), key .. ": needs IDs")
			local b = MOCK.newFrame("AuraButton")
			b.calls = {}
			for _, m in ipairs({ "SetIcon", "SetDurationCooldown", "SetApplicationCount", "SetDurationText",
				"SetApplicationBar", "SetDurationBar" }) do
				b[m] = function(_, element, o)
					assert(element, m)
					b.calls[m] = o or true
				end
			end
			b.SetPoint = open
			f.slots[key] = { button = b, ids = opts.candidateFilters.includeSpellIDs, on = true }
			opts.initializeFrame(b)
		end
		f.SetAuraSlotEnabled = function(_, key, on) open() f.slots[key].on = on end
		f.SetAuraSlotCandidateFilters = function(_, key, c) open() f.slots[key].ids = c.includeSpellIDs end
	end
	return f
end

-- Nothing is touched in combat; it's built once the fight ends.
local spec = "ret"
P.SpecProfile.GetSpec = function() return spec end
ST.gameFailed, ST.gameLook = nil, nil
MOCK.combat = true
ST:Render()
assert(#containers == 0, "waits for the end of combat")
MOCK.combat = false
MOCK.fire("PLAYER_REGEN_ENABLED")
MOCK.runTimers()
local c = containers[1]
assert(c and not ST.gameFailed and P.db.gameAuras.ok, "built: " .. tostring(P.db.gameAuras and P.db.gameAuras.err))
assert(c.slots.seal.ids[21084] and c.slots.echo.ids[1311703] and c.slots.VENGEANCE.ids[20050], "IDs")
assert(c.slots.echo.button.calls.SetApplicationBar.minApplications == 2
	and c.slots.echoFull.button.calls.SetApplicationBar.minApplications == 3
	and c.slots.vengeanceFull.button.calls.SetApplicationBar.minApplications == 5, "gold frames at 2, 3 and 5")
assert(c.slots.VENGEANCE.on and not c.slots.INFUSION_OF_LIGHT.on and not c.slots.HOLY_SHIELD.on, "Ret's proc only")

-- The guess is hidden for buffs whose ID is certain, kept for the others.
assert(ST.GameDraws("ECHO") and ST.GameDraws("VENGEANCE"), "checked in game")
P.db.auraIds.seen.HOLY_SHIELD = nil
assert(not ST.GameDraws("HOLY_SHIELD"), "not seen yet: the guess stays underneath")

-- A buff whose ID isn't the spellbook's (Seal of Command) is learned when read.
local n = #MOCK.auras
MOCK.auras[n + 1] = { name = "Seal of Righteousness", spellId = 777001, duration = 30, expirationTime = GetTime() + 30 }
MOCK.auras[n + 2] = { name = "Holy Shield", spellId = 777002, duration = 10, expirationTime = GetTime() + 10 }
local realName = P.Compat.GetSpellName
P.Compat.GetSpellName = function(id)
	if id == 20925 or id == 30123 then return "Holy Shield" end
	return realName(id)
end
MOCK.fire("SPELLS_CHANGED")
MOCK.runTimers() MOCK.runTimers()
AS:Scan()
assert(c.slots.seal.ids[777001] and P.db.auraIds.ids.SEAL[777001], "new Seal ID learned, saved and handed to the game")
assert(ST.GameDraws("HOLY_SHIELD") and c.slots.HOLY_SHIELD.ids[777002], "Holy Shield certain once read")
MOCK.auras[n + 1], MOCK.auras[n + 2] = nil, nil

-- The search by name, in pieces, once per game build.
P.db.auraIds.searched = nil
GA:Search()
for _ = 1, 60 do MOCK.runTimers() end
assert(P.db.auraIds.searched and c.slots.HOLY_SHIELD.ids[30123], "search found the rank")
P.Compat.GetSpellName = realName

-- Spec and settings changes wait while buffs are hidden, then apply.
spec = "prot"
MOCK.combat = true
ST:Render()
assert(c.slots.VENGEANCE.on, "untouched in combat")
MOCK.combat = false
MOCK.fire("PLAYER_REGEN_ENABLED")
MOCK.runTimers()
assert(not c.slots.VENGEANCE.on and not c.slots.vengeanceFull.on and c.slots.HOLY_SHIELD.on, "Prot's proc after combat")
local s = P.Config:GetModuleSettings("SealTracker")
local oldEcho = s.showEcho
s.showEcho = false
ST:Render()
assert(not c.slots.echo.on and not c.slots.echoFull.on, "Echo option off")
s.showEcho = oldEcho
ST:Render()

-- If the game refuses something later, the old tracker comes back.
c.SetAuraSlotEnabled = function() error("refused") end
spec = "ret"
ST:Render()
assert(ST.gameFailed and not ST.GameDraws("ECHO") and P.db.gameAuras.ok == false, "falls back to the guesses")
P.SpecProfile.GetSpec, CreateFrame = realSpec, realCreate
ST:Render()
