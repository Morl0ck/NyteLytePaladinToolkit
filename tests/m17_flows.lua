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
local function echo(stacks, seal, left)
	played = {}
	AS.auras, AS.frozen, AS.predictedSeal, AS.twist, AS.echo = {}, true, nil, nil, nil
	if stacks > 0 then
		local copies = {}
		for i = 1, stacks do copies[i] = GetTime() + left end
		AS.echo = { name = "Echo", sealName = seal, copies = copies, stacks = stacks, duration = 15,
			expirationTime = GetTime() + left, predicted = true }
	end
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
assert(echo(1, RIGHTEOUS, 15) == "stamp", "used up: the new one starts")
echo(2, RIGHTEOUS, 15)
assert(echo(1, COMMAND, 15) == "stamp", "and back")
s.crestAnimate = false
assert(echo(3, COMMAND, 15) == "", "option off")
s.crestAnimate = true
assert(echo(3, COMMAND, 15) == "", "switching it on isn't a stack")
s.echoLook = "suns"
assert(echo(0) == "" and echo(1, COMMAND, 10) == "", "the crest only")
s.echoLook = "crest"
ED.Play = realPlay

-- Built from calls the game knows, and every movement plays.
local KNOWN = {}
for name in ("SetFromAlpha SetToAlpha SetScaleFrom SetScaleTo SetOrigin SetDuration SetOrder SetSmoothing SetStartDelay")
	:gmatch("%S+") do KNOWN[name] = true end
local made, plays, moved, scales = 0, 0, {}, {}
local function animated(frame, part)
	frame.CreateAnimationGroup = function()
		moved[part] = true
		return { SetLooping = function() error("nothing may add up over time") end, Stop = function() end, IsPlaying = function() return false end,
			Play = function() plays = plays + 1 end,
			CreateAnimation = function(_, kind)
				-- Moving a frame that holds the game's pictures doesn't fully undo itself:
				-- the sword drifted off the screen (seen 2026-12-24).
				assert(kind == "Alpha" or kind == "Scale", "nothing may change place: " .. kind)
				made = made + 1
				return setmetatable({}, { __index = function(_, k)
					assert(KNOWN[k], "unknown animation call " .. tostring(k))
					return function(_, ...)
						assert(select("#", ...) > 0)
						if part == "weapon" and kind == "Scale" then scales[k] = { ... } end
					end
				end })
			end }
	end
end
for part, f in pairs(ED.parts) do animated(f, part) end
ED.BuildMoves()
assert(made > 5, "movements built: " .. made)
for _, name in ipairs({ "shield", "stamp", "wings", "weapon" }) do
	local before = plays
	ED.Play(name)
	assert(plays > before, name .. " plays")
end
-- The weapon comes from above: shrunk toward a point far below it, to its own size.
assert(scales.SetOrigin[3] < -50 and scales.SetScaleFrom[2] > 1 and scales.SetScaleTo[2] == 1, "falls into place")
-- Only frames that hold nothing but the game's pieces move. Seen 2026-12-24: a
-- weapon of ours fell, and pieces flashed, without a single Echo.
assert(not moved.all, "the stone crest stays still")
assert(ED.flashes == nil and ED.drop == nil, "no pictures of ours to play without an Echo")
for _, f in pairs(ED.parts) do f.CreateAnimationGroup = nil end
ED.BuildMoves()
ED.Play("weapon") -- a client without animations: nothing happens

AS.auras, AS.frozen, AS.predictedSeal, AS.echo, AS.twist, s.echoLook = unpack(kept, 1, 6)
P.SpecProfile.GetSpec = realSpec
ST:Render()
