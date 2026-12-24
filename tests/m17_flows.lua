-- The crest moves as the Echo grows.
local P = NyteLytePaladinToolkit
local ED, ST, AS = P.EchoDisplay, P.modules.SealTracker, P.AuraService
local s = P.Config:GetModuleSettings("SealTracker")
assert(P.Config.BuildDefaults().moduleSettings.SealTracker.crestAnimate == true, "on by default")
local realSpec = P.SpecProfile.GetSpec
local kept = { AS.auras, AS.frozen, AS.predictedSeal, AS.echo, AS.twist, s.echoLook }
P.SpecProfile.GetSpec = function() return "ret" end
s.echoLook = "crest"

local COMMAND, RIGHTEOUS = "Seal of Command", "Seal of Righteousness"
local played, realPlay = {}, ED.Play
ED.Play = function(name) played[#played + 1] = name end
-- What the game shows, as the markers on its pictures tell it.
local realWatches, shows, sealKey = ED.watches, 0, nil
ED.watches = {}
for key, at in pairs({ crestShield = 1, crestWings = 2, ["crest" .. ED.Weapon()] = 3 }) do
	ED.watches[key] = { IsVisible = function() return shows >= at end }
end
for _, key in ipairs({ "SEAL_COMMAND", "SEAL_RIGHTEOUSNESS" }) do
	ED.watches["crestField_" .. key] = { IsVisible = function() return shows > 0 and sealKey == key end }
end
local function echo(stacks, seal)
	played, shows, sealKey = {}, stacks, AS.SealKey({ name = seal })
	AS.auras, AS.frozen, AS.predictedSeal, AS.twist, AS.echo = {}, true, nil, nil, nil
	ST:UpdateEcho()
	return table.concat(played, " ")
end
echo(0)
assert(echo(1, COMMAND, 10) == "shield", "first stack")
assert(echo(1, COMMAND, 10) == "", "nothing new: still")
assert(echo(2, COMMAND, 11) == "wings", "second")
assert(echo(3, COMMAND, 12) == "weapon", "third")
assert(echo(3, COMMAND, 12) == "", "still full: still")
assert(echo(3, COMMAND, 14) == "", "hits at three only renew it: once is enough")
assert(echo(2, COMMAND, 14) == "" and echo(3, COMMAND, 14) == "", "a guess taken back and made again: not twice")
MOCK.advance(1)
echo(3, COMMAND, 14)
MOCK.advance(1)
assert(echo(2, COMMAND, 14) == "" and echo(3, COMMAND, 14) == "", "counted from the last time it was full")
echo(2, COMMAND, 14)
MOCK.advance(2)
assert(echo(2, COMMAND, 14) == "", "running out is quiet")
assert(echo(3, COMMAND, 14) == "weapon", "really lost and reached again")
assert(echo(1, RIGHTEOUS, 15) == "spent3 stamp", "used up: bursts, and the new one starts")
echo(2, RIGHTEOUS, 15)
assert(echo(1, COMMAND, 15) == "spent2 stamp", "bursts what was there")
s.crestAnimate = false
assert(echo(3, COMMAND, 15) == "", "option off")
s.crestAnimate = true
assert(echo(3, COMMAND, 15) == "", "switching it on isn't a stack")
s.echoLook = "suns"
assert(echo(0) == "" and echo(1, COMMAND, 10) == "", "the crest only")
s.echoLook = "crest"
ED.Play, ED.watches = realPlay, realWatches

-- Built from calls the game knows, and every movement plays.
local KNOWN = {}
for name in ("SetFromAlpha SetToAlpha SetScaleFrom SetScaleTo SetOrigin SetDuration SetOrder SetSmoothing SetStartDelay")
	:gmatch("%S+") do KNOWN[name] = true end
local made, plays = 0, 0
local function animated(frame)
	frame.CreateAnimationGroup = function()
		return { SetLooping = function() error("nothing may add up over time") end, Stop = function() end, IsPlaying = function() return false end,
			Play = function() plays = plays + 1 end,
			CreateAnimation = function(_, kind)
				-- Moving a frame that holds the game's pictures doesn't fully undo itself:
				-- the sword drifted off the screen (seen 2026-12-24).
				assert(kind == "Alpha" or kind == "Scale", "nothing may change place: " .. kind)
				made = made + 1
				return setmetatable({}, { __index = function(_, k)
					assert(KNOWN[k], "unknown animation call " .. tostring(k))
					return function(_, ...) assert(select("#", ...) > 0) end
				end })
			end }
	end
end
for _, f in pairs(ED.parts) do animated(f) end
for _, f in pairs(ED.flashes) do animated(f) end
ED.BuildMoves()
assert(made > 10, "movements built: " .. made)
for _, name in ipairs({ "shield", "stamp", "wings", "weapon", "spent1", "spent2", "spent3" }) do
	local before = plays
	ED.Play(name)
	assert(plays > before, name .. " plays")
end
-- The weapon falls as a stand-in of ours; its place comes from the time alone.
do
	assert(ED.drop, "a stand-in falls")
	local weapon, y, x = ED.drop.pictures[1]
	weapon.SetPoint = function(_, point, _, _, px, py) assert(point == "CENTER") x, y = px, py end
	local function step(dt)
		local fn = ED.drop:GetScript("OnUpdate")
		if fn then fn(ED.drop, dt) end
		return fn ~= nil
	end
	ED.Play("weapon")
	step(0.001)
	local high = y
	assert(high > 50 and weapon:IsShown(), "starts high above: " .. tostring(high))
	step(0.12)
	assert(y < high and y > 5, "on its way down: " .. y)
	step(0.12)
	assert(y >= 0 and y < 5, "lands: " .. y)
	step(0.5)
	assert(not weapon:IsShown() and not step(0.1), "then the real one takes over and nothing keeps running")
	for _ = 1, 300 do -- a long fight, uneven frames, some cut short by the next one
		ED.Play("weapon")
		for i = 1, 9 do step(0.013 * i) end
		ED.Play("weapon")
		step(0.05)
		step(0.19)
		assert(x == 0 and y >= 0 and y < 5, "always lands in the same spot: " .. x .. ", " .. y)
	end
	step(1)
	for _, t in ipairs(ED.drop.pictures) do assert(not t:IsShown(), "no trail left behind") end
end
for _, f in pairs(ED.parts) do f.CreateAnimationGroup = nil end
for _, f in pairs(ED.flashes) do f.CreateAnimationGroup = nil end
ED.BuildMoves()
ED.Play("weapon") -- a client without animations: nothing happens
assert(not ED.drop:GetScript("OnUpdate"), "no stand-in either: the real one isn't hidden")

AS.auras, AS.frozen, AS.predictedSeal, AS.echo, AS.twist, s.echoLook = unpack(kept, 1, 6)
P.SpecProfile.GetSpec = realSpec
ST:Render()
