-- Test build only: the game-drawn buff row (Modules/NativeTest.lua).
local P = NyteLytePaladinToolkit
local T = P.NativeTest
local realCreate = CreateFrame
local built = {}
local function buttonFrame()
	local b = MOCK.newFrame("AuraButton")
	for _, m in ipairs({ "SetIcon", "SetDurationCooldown", "SetApplicationCount", "SetDurationText", "SetApplicationBar" }) do
		b[m] = function(_, element, opts)
			assert(element, m .. " needs an element")
			b[m .. "Opts"] = opts or true
		end
	end
	return b
end
CreateFrame = function(kind, name, parent, template)
	local f = realCreate(kind, name, parent, template)
	if kind == "AuraContainer" then
		assert(template == "CustomAuraContainerTemplate", "Blizzard's template")
		f.SetUnit = function(_, u) f.unit = u end
		f.AddAuraSlot = function(_, key, filter, opts)
			assert(filter == "HELPFUL" and next(opts.candidateFilters.includeSpellIDs), key .. ": needs spell IDs")
			built[key] = buttonFrame()
			built[key].ids = opts.candidateFilters.includeSpellIDs
			opts.initializeFrame(built[key])
		end
	end
	return f
end
T.container, T.gaveUp, T.inits, T.failed = nil, nil, nil, nil
-- Never in combat or while buffs are hidden.
MOCK.combat = true
T:Build()
assert(T.container == nil and not T.gaveUp, "waits for the end of combat")
MOCK.combat = false
MOCK.fire("PLAYER_REGEN_ENABLED")
assert(T.container and T.container.unit == "player" and T.inits == 3 and not T.failed, "three buttons set up: " .. tostring(T.failed))
assert(built.echo.ids[1311703] and built.vengeance.ids[20050] and built.seal.ids[21084], "spell IDs")
assert(built.echo.SetApplicationBarOpts.minApplications == 2 and built.vengeance.SetApplicationBarOpts.minApplications == 5, "stack looks")
assert(rawget(built.seal, "SetApplicationBarOpts") == nil, "no stack look on the Seal")
-- Screenshots: Ret fights only, with our guess logged next to them.
local shots, realShot, realSpec = 0, Screenshot, P.SpecProfile.GetSpec
Screenshot = function() shots = shots + 1 end
local spec = "holy"
P.SpecProfile.GetSpec = function() return spec end
P.db.nativeShots = 0
local function fight()
	MOCK.combat = true
	MOCK.fire("PLAYER_REGEN_DISABLED")
	MOCK.runTimers(true)
	MOCK.combat = false
	MOCK.fire("PLAYER_REGEN_ENABLED")
	MOCK.runTimers(true)
end
fight()
assert(shots == 0, "no screenshots outside Ret")
spec = "ret"
for _ = 1, 10 do fight() end
assert(shots == 12 and P.db.nativeShots == 12, "stops at 12, got " .. shots)
local last = P.db.nativeLog[#P.db.nativeLog]
assert(last.event == "shot" and last.echo and last.veng and last.seal, "guess logged with the shot")
P.SpecProfile.GetSpec, Screenshot, CreateFrame = realSpec, realShot, realCreate
