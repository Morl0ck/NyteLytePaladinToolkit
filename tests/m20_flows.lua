-- The Seal's own spell icon on the crest's shield, instead of a color and a cross.
if MOCK_NO_AURAS then
	return
end
local P = NyteLytePaladinToolkit
local ED, ST, AS = P.EchoDisplay, P.modules.SealTracker, P.AuraService
local s = P.Config:GetModuleSettings("SealTracker")
assert(P.Config.BuildDefaults().moduleSettings.SealTracker.crestIcon == false, "color and cross unless you pick it")
local realCreate, realSpec, realIcon = CreateFrame, P.SpecProfile.GetSpec, ED.SealIcon
local kept = { AS.auras, AS.frozen, AS.predictedSeal, AS.echo, AS.twist, s.echoLook }
P.SpecProfile.GetSpec = function() return "ret" end
assert(realIcon("SEAL_COMMAND"), "the game's icon of the Seal")
ED.SealIcon = function(seal) return seal ~= "SEAL_FURY" and "icon of " .. seal or nil end
s.echoLook = "crest"
AS.auras, AS.frozen, AS.echo = {}, false, nil

local pictures
CreateFrame = function(kind, name, parent, template)
	local f = realCreate(kind, name, parent, template)
	if kind == "AuraContainer" then
		f.AddAuraSlot = function(_, key, _, opts)
			local b, seen = MOCK.newFrame("AuraButton"), {}
			b.CreateTexture = function()
				local t = MOCK.newFrame("Texture")
				t.SetTexture = function(_, path) seen[#seen + 1] = tostring(path):match("[^\\]+$") end
				t.AddMaskTexture = function(_, m) seen[#seen + 1] = "in " .. m.path end
				return t
			end
			b.CreateMaskTexture = function()
				local m = MOCK.newFrame("MaskTexture")
				m.SetTexture = function(_, path) m.path = path:match("[^\\]+$") end
				return m
			end
			pictures[key] = seen
			opts.initializeFrame(b)
		end
	end
	return f
end
local function build(icon)
	pictures, s.crestIcon = {}, icon
	ED.gameFailed = nil
	ST:UpdateEcho()
	assert(not ED.gameFailed, tostring(P.db.gameEcho.err))
	return function(key) return table.concat(pictures[key] or {}, ", ") end
end
ED.DropGame()
ED.gameLook = nil
local on = build(false)
assert(on("crestShield_SEAL_COMMAND") == "EchoCrestField, EchoCrestShield", "color and cross: " .. on("crestShield_SEAL_COMMAND"))
on = build(true) -- picked while playing
for _, key in ipairs({ "crestShield_SEAL_COMMAND", "crestStamp_SEAL_COMMAND" }) do
	assert(on(key) == "EchoCrestField, in EchoCrestMask, icon of SEAL_COMMAND, EchoCrestRim", key .. ": " .. on(key))
end
assert(on("crestShield_SEAL_JUSTICE"):find("icon of SEAL_JUSTICE", 1, true), "each Seal its own")
assert(on("crestShield_SEAL_FURY") == "EchoCrestField, EchoCrestShield", "no icon known: color and cross")

CreateFrame, P.SpecProfile.GetSpec, ED.SealIcon, s.crestIcon = realCreate, realSpec, realIcon, false
ED.DropGame()
ED.gameLook = nil
AS.auras, AS.frozen, AS.predictedSeal, AS.echo, AS.twist, s.echoLook = unpack(kept, 1, 6)
ST:Render()
