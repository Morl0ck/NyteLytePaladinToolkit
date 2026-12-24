-- The attack swing bar under the Seal timer (Forever's PLAYER_SWING event).
local P = NyteLytePaladinToolkit
local ST, AS = P.modules.SealTracker, P.AuraService
local s = P.Config:GetModuleSettings("SealTracker")
local speed, showBar = AS.swingSpeed, s.showBar

assert(P.Config.BuildDefaults().moduleSettings.SealTracker.showSwing == true, "on by default")
s.showBar = true
ST:Render()
local value
ST.swingBar.SetValue = function(_, v) value = v end
local function swing(duration, hand)
	MOCK.fire("PLAYER_SWING", duration, hand or 0)
	ST:UpdateSwing()
end
local function shown() return ST.swingBar:IsShown() end

ST:UpdateSwing()
assert(not shown(), "nothing before the first swing")
MOCK.combat = true
swing(4)
assert(shown() and value == 0, "a swing starts it empty")
MOCK.advance(1)
ST:UpdateSwing()
assert(value == 0.25, "fills towards the next swing: " .. tostring(value))
swing(9, 1)
assert(value == 0.25, "only the main hand counts")
MOCK.advance(5)
ST:UpdateSwing()
assert(shown() and value == 1, "full while the next swing waits (out of reach)")
swing(2)
MOCK.advance(1)
ST:UpdateSwing()
assert(value == 0.5, "each swing brings its own length")

-- A hidden length falls back to your weapon speed; without one there is no bar.
AS.swingSpeed = 4
swing(MOCK.secret())
MOCK.advance(1)
ST:UpdateSwing()
assert(shown() and value == 0.25, "hidden length: weapon speed")
AS.swingSpeed = nil
swing(MOCK.secret())
assert(not shown(), "nothing to go by: no bar")

swing(4)
MOCK.combat = false
ST:UpdateSwing()
assert(shown(), "the last swing runs out after combat")
MOCK.advance(5)
ST:UpdateSwing()
assert(not shown(), "then it goes away")

MOCK.combat = true
swing(4)
s.showSwing = false
ST:UpdateSwing()
assert(not shown(), "option off")
s.showSwing, s.showBar = true, false
ST:UpdateSwing()
assert(not shown(), "it belongs to the time bar")
s.showBar = showBar
MOCK.combat = false
AS.swingSpeed, ST.swingBar.SetValue = speed, nil
ST.swing = nil
ST:Render()
