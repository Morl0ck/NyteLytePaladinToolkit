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
assert(echo(3, COMMAND, 14) == "bump", "a hit at three")
assert(echo(2, COMMAND, 14) == "", "running out is quiet")
echo(3, COMMAND, 14)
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
ED.Play = realPlay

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
for _, name in ipairs({ "shield", "stamp", "wings", "weapon", "bump", "spent1", "spent2", "spent3" }) do
	local before = plays
	ED.Play(name)
	assert(plays > before, name .. " plays")
end
for _, f in pairs(ED.parts) do f.CreateAnimationGroup = nil end
for _, f in pairs(ED.flashes) do f.CreateAnimationGroup = nil end
ED.BuildMoves()
ED.Play("weapon") -- a client without animations: nothing happens

AS.auras, AS.frozen, AS.predictedSeal, AS.echo, AS.twist, s.echoLook = unpack(kept, 1, 6)
P.SpecProfile.GetSpec = realSpec
ST:Render()
