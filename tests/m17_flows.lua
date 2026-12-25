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
local kept = { AS.auras, AS.frozen, AS.predictedSeal, AS.echo, AS.twist, s.echoLook, s.crestWeapon, s.crestDown }
P.SpecProfile.GetSpec = function() return "ret" end
Enum = setmetatable({ StatusBarInterpolation = { Immediate = 0, ExponentialEaseOut = 1 } }, { __index = realEnum })
s.echoLook, s.crestWeapon, s.crestDown = "crest", "sword", false
AS.auras, AS.frozen, AS.echo = {}, false, nil

local slots, refuses, placed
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
			slots[key] = b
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

-- Nothing is left that our own count could set off.
assert(not ED.Animate and not ED.Play and not ED.BuildMoves, "no movements by our own count")

-- Switched off, or a client that can't glide: the pieces just appear.
s.crestAnimate = false
build()
assert(not slots.crestWeaponGlide and not slots.crestWingLeftGlide and slots.crestWings, "off: no gliding, wings in one piece")
s.crestAnimate, refuses = true, true
build()
assert(ED.HasGameCrest() and not ED.Glides(), "refused: the game still draws the crest")
refuses = nil
Enum = realEnum
build(true)
assert(ED.HasGameCrest() and not ED.Glides(), "no such option: likewise")

CreateFrame, P.SpecProfile.GetSpec, P.GameAuras.IsCertain = realCreate, realSpec, realCertain
ED.DropGame()
ED.gameLook = nil
AS.auras, AS.frozen, AS.predictedSeal, AS.echo, AS.twist, s.echoLook, s.crestWeapon, s.crestDown = unpack(kept, 1, 8)
ST:Render()
