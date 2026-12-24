-- A wrong count of ours can't show anything on the crest the game draws.
if MOCK_NO_AURAS then
	return
end
local P = NyteLytePaladinToolkit
local ED, ST, AS = P.EchoDisplay, P.modules.SealTracker, P.AuraService
local s = P.Config:GetModuleSettings("SealTracker")
local realSpec, realCreate, realCertain = P.SpecProfile.GetSpec, CreateFrame, P.GameAuras.IsCertain
local kept = { AS.auras, AS.frozen, AS.predictedSeal, AS.echo, AS.twist, s.echoLook }
P.SpecProfile.GetSpec = function() return "ret" end
s.echoLook, s.crestWeapon, s.crestDown = "crest", "hammer", false

local holds = {}
CreateFrame = function(kind, name, parent, template)
	local f = realCreate(kind, name, parent, template)
	if kind == "AuraContainer" then
		holds[parent] = true
		f.AddAuraSlot = function(_, _, _, opts) opts.initializeFrame(MOCK.newFrame("AuraButton")) end
	end
	return f
end
AS.auras, AS.frozen, AS.echo = {}, false, nil
ED.DropGame()
ED.gameFailed, ED.gameLook = nil, nil
ST:UpdateEcho()
CreateFrame = realCreate
for _, part in ipairs({ "shield", "wings", "weapon", "glow" }) do
	assert(holds[ED.parts[part]], "the game's " .. part .. " sits on the frame that moves")
end
P.GameAuras.IsCertain = function() return true end
AS.frozen, ED.peak, AS.hitStats.trail = true, nil, nil
for n = 0, 3 do -- swings counted, no Echo in the game
	local copies = {}
	for i = 1, n do copies[i] = GetTime() + 9 end
	AS.echo = n > 0 and { name = "Echo", sealName = "Seal of Command", copies = copies, stacks = n, duration = 15,
		expirationTime = GetTime() + 9, predicted = true } or nil
	ST:UpdateEcho()
	assert(((AS:GetEcho() or {}).stacks or 0) == n, "counted " .. n)
	for name, t in pairs(ED.crest) do
		assert(name == "empty" or not t:IsShown(), "our own " .. name .. " stays hidden at a count of " .. n)
	end
end
assert(table.concat(AS.hitStats.trail, " "):find("PLAY weapon", 1, true), "the report says what was played")
P.GameAuras.IsCertain = realCertain

-- The report for bug hunting: no names of other players in it.
P.db.procLog = { { t = 1, echoGuess = "Seal of Command x2", echoReal = "Echo of Command x3", trail = "0.0 swing, 0.1 hit -> Command x1" } }
local shown
local realShow = P.CopyWindow.Show
P.CopyWindow.Show = function(_, _, text) shown = text end
SlashCmdList.NYTELYTEPALADINTOOLKIT("echo")
P.CopyWindow.Show = realShow
assert(shown and shown:find("Echo of Command x3", 1, true) and shown:find("0.0 swing", 1, true), "report")

ED.peak = nil
AS.auras, AS.frozen, AS.predictedSeal, AS.echo, AS.twist, s.echoLook = unpack(kept, 1, 6)
P.SpecProfile.GetSpec = realSpec
ST:Render()
