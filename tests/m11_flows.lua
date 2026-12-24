-- "Switch" / "Attack" above the Echo stacks.
local P = NyteLytePaladinToolkit
local ED, ST, AS = P.EchoDisplay, P.modules.SealTracker, P.AuraService
local s = P.Config:GetModuleSettings("SealTracker")
local realSpec, realCreate, realDraws = P.SpecProfile.GetSpec, CreateFrame, ED.GameDraws
local kept = { AS.auras, AS.frozen, AS.predictedSeal, AS.echo, AS.twist }
P.SpecProfile.GetSpec = function() return "ret" end

local COMMAND, RIGHTEOUS = "Seal of Command", "Seal of Righteousness"
local function state(echoSeal, stacks, seal, twist)
	local ends = GetTime() + 12
	local copies = {}
	for i = 1, stacks do copies[i] = ends end
	AS.auras, AS.frozen = {}, true
	AS.echo = stacks > 0 and { name = "Echo", sealName = echoSeal, copies = copies, stacks = stacks, duration = 15,
		expirationTime = ends, predicted = true } or nil
	AS.predictedSeal = { name = seal, spellID = 1, duration = 30, expirationTime = GetTime() + 25, predicted = true }
	AS.twist = twist and { at = GetTime(), seal = AS.predictedSeal, oldSeal = { name = echoSeal } } or nil
	ST:UpdateEcho()
	return ED.prompt
end

assert(P.Config.BuildDefaults().moduleSettings.SealTracker.echoPrompt == true, "text on by default")
for _, look in ipairs({ "suns", "icon" }) do
	s.echoLook = look
	assert(state(COMMAND, 0, COMMAND) == nil, "no Echo: nothing")
	assert(state(COMMAND, 2, COMMAND) == nil, "two stacks: not ready")
	assert(state(COMMAND, 3, COMMAND) == "switch", "three stacks: Switch")
	assert(ED.promptText:GetText() == "Switch", "our own text without the game's")
	assert(state(COMMAND, 3, RIGHTEOUS, true) == "attack" and ED.promptText:GetText() == "Attack", "switched: Attack")
	assert(state(COMMAND, 3, RIGHTEOUS) == "attack", "still Attack until a hit uses the Echo")
	assert(state(RIGHTEOUS, 1, RIGHTEOUS) == nil and ED.promptText:GetText() == "", "the hit landed: starts over")
	assert(state(COMMAND, 3, COMMAND) == "switch", "switched back before attacking: Switch again")
end
s.echoLook = "suns"
s.echoPrompt = false
assert(state(COMMAND, 3, COMMAND) == nil and ED.promptText:GetText() == "", "option off")
s.echoPrompt = true

-- With Blizzard's container the game draws "Switch" from three real stacks.
if not MOCK_NO_AURAS then
	local slot
	CreateFrame = function(kind, name, parent, template)
		local f = realCreate(kind, name, parent, template)
		if kind == "AuraContainer" then
			f.AddAuraSlot = function(_, key, _, opts)
				local b = MOCK.newFrame("AuraButton")
				b.SetApplicationBar = function(_, _, o) b.from = o.minApplications end
				opts.initializeFrame(b)
				if key == "switch" then slot = b end
			end
		end
		return f
	end
	AS.auras, AS.frozen = {}, false
	ED.gameFailed, ED.gameLook = nil, nil
	ED:UpdateGame()
	CreateFrame = realCreate
	assert(slot and slot.from == 3, "the game's text starts at three stacks")
	assert(state(COMMAND, 1, COMMAND) == nil and ED.promptHost:GetAlpha() == 1, "our guess may be low: the game decides")
	assert(state(COMMAND, 3, COMMAND) == "switch" and ED.promptText:GetText() == "", "not written twice")
	assert(state(COMMAND, 3, RIGHTEOUS, true) == "attack" and ED.promptHost:GetAlpha() == 0
		and ED.promptText:GetText() == "Attack", "Attack replaces the game's Switch")
	s.echoPrompt = false
	state(COMMAND, 3, COMMAND)
	assert(ED.promptHost:GetAlpha() == 0, "option off hides the game's text too")
	s.echoPrompt = true
end
AS.auras, AS.frozen, AS.predictedSeal, AS.echo, AS.twist = unpack(kept, 1, 5)
P.SpecProfile.GetSpec, ED.GameDraws = realSpec, realDraws
ST:Render()
