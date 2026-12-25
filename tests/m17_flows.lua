-- The crest's wings and weapon glide into place: the game moves them, by the
-- real stacks. (2026-12-24: movements timed by our own count came at wrong
-- moments; "we should be reliant on the echo stack count".)
if MOCK_NO_AURAS then
	return
end
local P = NyteLytePaladinToolkit
local ED, ST, AS = P.EchoDisplay, P.modules.SealTracker, P.AuraService
local s = P.Config:GetModuleSettings("SealTracker")
assert(P.Config.BuildDefaults().moduleSettings.SealTracker.crestAnimate == true, "on by default")
local realCreate, realSpec, realEnum, realCertain = CreateFrame, P.SpecProfile.GetSpec, Enum, P.GameAuras.IsCertain
local realIDs, realName = P.GameAuras.IDs, P.Compat.GetSpellName
local kept = { AS.auras, AS.frozen, AS.predictedSeal, AS.echo, AS.twist, s.echoLook, s.crestWeapon, s.crestDown }
P.SpecProfile.GetSpec = function() return "ret" end
Enum = setmetatable({ StatusBarInterpolation = { Immediate = 0, ExponentialEaseOut = 1 } }, { __index = realEnum })
s.echoLook, s.crestWeapon, s.crestDown = "crest", "sword", false
AS.auras, AS.frozen, AS.echo = {}, false, nil

local slots, refuses, placed, noStamp
CreateFrame = function(kind, name, parent, template)
	local f = realCreate(kind, name, parent, template)
	if kind == "AuraContainer" then
		f.AddAuraSlot = function(_, key, _, opts)
			local b = MOCK.newFrame("AuraButton")
			b.SetApplicationBar = function(_, bar, o)
				assert(not (refuses and o.interpolation), "unknown option")
				b.bar, b.options = bar, o
			end
			b.SetPoint = function(_, _, _, _, x, y) placed[key] = { x, y } end
			b.SetSize = function(_, w, h) b.w, b.h = w, h end
			slots[key], b.ids = b, opts.candidateFilters.includeSpellIDs
			b.CreateAnimationGroup = function()
				local g = { kinds = {} }
				g.CreateAnimation = function(_, kind)
					assert(not b.shown, "added before it is handed over")
					g.kinds[kind] = true
					return setmetatable({}, { __index = function() return function() end end })
				end
				return g
			end
			b.AddAuraShownAnimation = function(_, g)
				assert(not noStamp, "refused")
				b.shown = g
			end
			opts.initializeFrame(b)
		end
		f.SetAuraSlotEnabled = function(_, key, on) slots[key].on = on end
	end
	return f
end
local function build(fresh)
	slots, placed = {}, {}
	if fresh then
		ED.DropGame()
		ED.gameLook = nil
	end
	ED.gameFailed = nil
	ST:UpdateEcho()
	assert(not ED.gameFailed and slots.crestSword, "crest built: " .. tostring(P.db.gameEcho.err))
end
-- Two Echoes learned in game: one of a Seal we know under another ID, one we don't.
P.GameAuras.IDs = function(self, key)
	local ids = realIDs(self, key)
	if key == "ECHO" then ids[999001], ids[999002] = true, true end
	return ids
end
P.Compat.GetSpellName = function(id)
	return id == 999001 and "Echo of Justice" or id == 999002 and "Echo of Something" or realName(id)
end
build(true)
local drop, left, right = slots.crestWeaponGlide, slots.crestWingLeftGlide, slots.crestWingRightGlide
assert(drop and left and right and drop.on ~= false and left.on ~= false and right.on ~= false, "a gliding bar each")
-- The wings come in from the sides: each bar ends in the middle of the crest.
assert(placed.crestWingLeftGlide[1] + left.w == 50 and placed.crestWingRightGlide[1] == 50, "meet in the middle")
assert(left.w == right.w and left.w >= 40, "from equally far out")
assert(placed.crestWeaponGlide[2] == drop.h / 2, "the weapon's ends there too, from above")
assert(drop.options.interpolation == 1 and drop.options.maxApplications == 3 and not drop.options.minApplications,
	"the weapon's reaches its end at three real stacks")
for _, side in ipairs({ left, right }) do
	assert(side.options.interpolation == 1 and side.options.maxApplications == 2, "the wings' at two")
end
assert(slots.crestSword.options.minApplications == 3 and slots.crestWingLeft.options.minApplications == 2
	and slots.crestWingRight.options.minApplications == 2 and not slots.crestWings,
	"and the pieces themselves only show from there")

-- The shield stamps in when the game shows the Echo. One per Seal: a button that
-- goes from one Seal's Echo to the next was shown all along and doesn't play
-- (seen 2026-12-24: "didn't see the stamping all the time").
local shields = {}
for key, b in pairs(slots) do
	if key:find("^crestShield") then
		for id in pairs(b.ids) do
			assert(not shields[id], "two shields for " .. id)
			shields[id] = key
		end
	end
end
assert(shields[1311703] == "crestShield_SEAL_COMMAND" and shields[1311705] == "crestShield_SEAL_JUSTICE", "one per Seal")
assert(shields[999001] == "crestShield_SEAL_JUSTICE", "another ID of a known Seal")
assert(shields[999002] == "crestShield", "an unknown Echo gets a plain one")
for _, key in ipairs({ "crestStamp", "crestStamp_SEAL_COMMAND", "crestStamp_SEAL_JUSTICE" }) do
	assert(slots[key].shown and slots[key].shown.kinds.Scale and slots[key].shown.kinds.Alpha, key .. " stamps in")
end
assert(not slots.crestSword.shown and not slots.crestWingLeft.shown, "the others wait for their stack")
assert(ED.Stamp() == "true", "in the report: " .. ED.Stamp())
-- The game plays it again whenever your status changes (seen 2026-12-24: after
-- combat and while looting), so out of combat a shield without it shows.
assert(slots.crestShield_SEAL_COMMAND and not slots.crestShield_SEAL_COMMAND.shown, "one that doesn't move")
local function seen() return ED.parts.stamping:GetAlpha() .. " " .. ED.parts.still:GetAlpha() end
assert(seen() == "0 1", "out of combat: still, got " .. seen())
MOCK.fire("PLAYER_REGEN_DISABLED")
assert(seen() == "1 0", "in combat: stamping, got " .. seen())
-- Its own switch, at once and in the middle of a fight; the rest keeps moving.
local built = slots.crestStamp_SEAL_COMMAND
SlashCmdList.NYTELYTEPALADINTOOLKIT("stamp")
assert(s.crestStamp == false and seen() == "0 1", "/ptk stamp: off, got " .. seen())
assert(slots.crestStamp_SEAL_COMMAND == built and ED.Glides(), "nothing is rebuilt, wings and weapon still glide")
SlashCmdList.NYTELYTEPALADINTOOLKIT("stamp")
assert(s.crestStamp == true and seen() == "1 0", "and on again, got " .. seen())
MOCK.fire("PLAYER_REGEN_ENABLED")
assert(seen() == "0 1", "and still again, got " .. seen())

-- Nothing is left that our own count could set off.
assert(not ED.Animate and not ED.Play and not ED.BuildMoves, "no movements by our own count")

-- Switched off, or a client that can't glide: the pieces just appear.
s.crestAnimate = false
build()
assert(not slots.crestWeaponGlide and not slots.crestWingLeftGlide and slots.crestWings, "off: no gliding, wings in one piece")
assert(not slots.crestStamp_SEAL_COMMAND and ED.Stamp() == "false", "and no stamp")
MOCK.fire("PLAYER_REGEN_DISABLED")
assert(seen() == "0 1", "the still shield in combat too, got " .. seen())
MOCK.fire("PLAYER_REGEN_ENABLED")
s.crestAnimate, refuses, noStamp = true, true, true
build()
assert(ED.Stamp():find("refused", 1, true), "the shield just appears, and the report says why")
assert(ED.HasGameCrest() and not ED.Glides(), "refused: the game still draws the crest")
refuses, noStamp = nil, nil
Enum = realEnum
build(true)
assert(ED.HasGameCrest() and not ED.Glides(), "no such option: likewise")

P.GameAuras.IDs, P.Compat.GetSpellName = realIDs, realName
CreateFrame, P.SpecProfile.GetSpec, P.GameAuras.IsCertain = realCreate, realSpec, realCertain
ED.DropGame()
ED.gameLook = nil
AS.auras, AS.frozen, AS.predictedSeal, AS.echo, AS.twist, s.echoLook, s.crestWeapon, s.crestDown = unpack(kept, 1, 8)
ST:Render()
