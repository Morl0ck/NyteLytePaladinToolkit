-- Buffs drawn by the game (UI/GameAuras.lua) in the Seal Tracker.
local P = NyteLytePaladinToolkit
local GA, ST, AS, ED = P.GameAuras, P.modules.SealTracker, P.AuraService, P.EchoDisplay
if MOCK_NO_AURAS then
	return
end
-- Without Blizzard's container (every flow before this one) the guesses stay.
assert(not ED.GameDraws(), "no container: guesses show")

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
ED.gameFailed, ED.gameLook = nil, nil
MOCK.combat = true
ST:Render()
assert(#containers == 0, "waits for the end of combat")
MOCK.combat = false
MOCK.fire("PLAYER_REGEN_ENABLED")
MOCK.runTimers()
local c, e, glow
for _, f in ipairs(containers) do
	if f.slots.seal then c = f elseif f.slots.sun1 then e = f elseif f.slots.suns then glow = f end
end
assert(e and glow and not ED.gameFailed and P.db.gameEcho.ok and P.db.gameEcho.glow, "Echo built: " .. tostring(P.db.gameEcho and P.db.gameEcho.err))
assert(c and not ST.gameFailed and P.db.gameAuras.ok, "built: " .. tostring(P.db.gameAuras and P.db.gameAuras.err))
assert(c.slots.seal.ids[21084] and e.slots.sun1.ids[1311703] and c.slots.VENGEANCE.ids[20050]
	and c.slots.INFUSION_OF_LIGHT.ids[437063], "IDs")
local function from(slot)
	local bar = slot.button.calls.SetApplicationBar
	return bar and bar.minApplications or 0
end
assert(from(e.slots.sun1) == 0 and from(e.slots.sun2) == 2 and from(e.slots.sun3) == 3 and from(e.slots.icon) == 2
	and from(glow.slots.suns) == 3 and from(glow.slots.icon) == 3 and from(c.slots.vengeanceFull) == 5, "suns at 1, 2, 3; glow at 3")
assert(e.slots.sun1.on and e.slots.time.on and not e.slots.icon.on and glow.slots.suns.on and not glow.slots.icon.on, "suns by default")
assert(c.slots.VENGEANCE.on and not c.slots.INFUSION_OF_LIGHT.on and not c.slots.HOLY_SHIELD.on, "Ret's proc only")

-- The guess is hidden for buffs whose ID is certain, kept for the others.
assert(ED.GameDraws() and ST.GameDraws("VENGEANCE"), "checked in game")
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
assert(not e.slots.sun1.on and not e.slots.sun3.on and not glow.slots.suns.on, "Echo option off")
s.showEcho = oldEcho
ST:Render()
-- The other look, switched live.
s.echoLook = "icon"
P:Fire("PK_SETTINGS_CHANGED")
assert(e.slots.icon.on and glow.slots.icon.on and not e.slots.sun1.on and not e.slots.time.on and not glow.slots.suns.on, "icon with glow")
s.echoLook = "suns"
P:Fire("PK_SETTINGS_CHANGED")
assert(e.slots.sun2.on and not e.slots.icon.on, "back to the suns")

-- Its own movable frame: Ret only, starts beside the Seal Tracker, saved per spec.
local nc, F = P.NC, P.Frames
spec = "ret"
F:Refresh()
local m = nc.movers["lyte:Echo"]
assert(m and m.enabled, "Echo mover for Ret")
assert(nc:GetMoverPosition("lyte:Echo") == nil, "starts next to the Seal Tracker")
nc:SetMoverPosition("lyte:Echo", 150, 60)
assert(P.profile.nyteMovers["lyte:Echo@ret"].x == 150, "saved for Ret")
assert(F:SetScale("Echo", 1.5) == 1.5 and F:GetScale("Echo") == 1.5, "resizable")
s.showEcho = false
P:Fire("PK_SETTINGS_CHANGED")
assert(not m.enabled, "no box when the Echo is off")
s.showEcho = oldEcho
spec = "prot"
F:Refresh()
assert(not m.enabled, "no box outside Ret")
spec = "ret"
F:Refresh() -- (as PK_SPEC_CHANGED does)
assert(nc:GetMoverPosition("lyte:Echo") == 150, "back in Ret: where it was left")
F:ResetPositions()
assert(nc:GetMoverPosition("lyte:Echo") == nil, "reset puts it back")
spec = "prot"
ST:Render()

-- If the game refuses something later, the old tracker comes back.
c.SetAuraSlotEnabled = function() error("refused") end
spec = "ret"
ST:Render()
assert(ST.gameFailed and not ST.GameDraws("VENGEANCE") and P.db.gameAuras.ok == false, "falls back to the guesses")
e.SetAuraSlotEnabled = c.SetAuraSlotEnabled
s.echoLook = "icon"
ST:Render()
assert(ED.gameFailed and not ED.GameDraws(), "the Echo too")
s.echoLook = "suns"
-- and then our own count lights the suns.
AS.echo = { name = "Echo", sealName = "Seal of Command", copies = { GetTime() + 9, GetTime() + 12 }, stacks = 2,
	duration = 15, expirationTime = GetTime() + 12, predicted = true }
ST:UpdateEcho()
assert(ED.lit == 2, "two suns lit from the guess")
s.echoLook = "icon"
ST:UpdateEcho()
assert(ED.lit == 2, "and the icon look")
s.echoLook = "suns"
AS.echo = nil
ST:UpdateEcho()
assert(ED.lit == 0, "none without an Echo")
P.SpecProfile.GetSpec, CreateFrame = realSpec, realCreate
ST:Render()

-- Between fights in a battleground the buffs stay hidden: nothing is forgotten
-- or called missing (found 2026-12-15; "No Seal" in a BG).
local BS = P.modules.BuffSentinel
local function status(id)
	for _, r in ipairs(BS:Evaluate()) do
		if r.id == id then return r.status end
	end
end
MOCK.auras[#MOCK.auras + 1] = { name = "Seal of Righteousness", spellId = 21084, duration = 30, expirationTime = GetTime() + 30 }
AS:Scan()
local seal = AS:GetSeal()
assert(seal and not AS.frozen, "readable before the match")
assert(status("blessing") == "missing", "outside: a missing Blessing is reported")
MOCK.hideAuras, MOCK.instance = true, "pvp"
AS:Scan()
assert(AS.frozen and AS:GetSeal() == seal, "BG between fights: the Seal isn't forgotten")
assert(status("blessing") == "idle", "BG: an unseen Blessing isn't called missing")
MOCK.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "bg", 21084)
assert(select(2, AS:GetSeal()) == "predicted", "BG between fights: your Seal cast counts")
MOCK.hideAuras, MOCK.instance = nil, nil
AS:Scan()
assert(not AS.frozen and select(2, AS:GetSeal()) == "aura", "readable again afterwards")
MOCK.auras[#MOCK.auras] = nil
AS:Scan()

-- Battlegrounds: the buff button shows the real Blessing on the next person
-- (found 2026-12-15: "not blessed yet" on someone with Kings).
do
	local shown, unit, refreshed = {}, nil, 0
	local realC = CreateFrame
	CreateFrame = function(kind, name, parent, template)
		local f = realC(kind, name, parent, template)
		if kind == "AuraContainer" then
			f.AddAuraSlot = function(_, key, _, opts)
				assert(next(opts.candidateFilters.includeSpellIDs), key .. ": IDs")
				shown[key] = true
				opts.initializeFrame(MOCK.newFrame("AuraButton"))
			end
			f.SetAuraSlotEnabled = function(_, key, on) shown[key] = on end
			f.SetUnit = function(_, u) unit = u end
			f.UpdateAllAuras = function() refreshed = refreshed + 1 end
		end
		return f
	end
	MOCK.hideAuras = true -- built during a match, after a /reload
	local slots = {}
	for _, key in ipairs(P.Blessings.ASSIGNABLE) do
		slots[#slots + 1] = { key = key, ids = key, kind = "time", size = 16 }
	end
	local d = assert(GA:Create(UIParent, 3, slots), "built while buffs are hidden: " .. tostring(GA.failure))
	d:Watch(nil, nil)
	for key, on in pairs(shown) do
		assert(not on, key .. " hidden until there is someone to show")
	end
	assert(d:Watch("raid4", "BLESSING_KINGS", "Orn Ulf") and unit == "raid4" and shown.BLESSING_KINGS
		and not shown.BLESSING_MIGHT, "shows that person's Kings")
	assert(d:Watch("raid4", "BLESSING_KINGS", "Someone Else") and refreshed == 1, "raid slot changed owner")
	assert(d:Watch(nil, nil) and not shown.BLESSING_KINGS, "cleared")
	assert(GA:IDs("BLESSING_KINGS")[25898] and GA:IDs("BLESSING_KINGS")[20217], "normal and Greater")
	MOCK.hideAuras, CreateFrame = nil, realC
end

-- The real length of a Blessing is remembered by name.
do
	MOCK.auras[#MOCK.auras + 1] = { name = "Blessing of Might", spellId = 19740, duration = 7200, expirationTime = GetTime() + 7000 }
	P.Roster:Scan()
	assert(P.db.blessingLengths["Blessing of Might"] == 7200, "length learned")
	MOCK.auras[#MOCK.auras] = nil
	P.Roster:Scan()
end
