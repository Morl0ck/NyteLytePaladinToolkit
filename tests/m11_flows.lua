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

-- With Blizzard's container the game writes both words, from the real Echo
-- (one buff per Seal), so a wrong guess of ours can't change them.
if not MOCK_NO_AURAS then
	local slots = {}
	CreateFrame = function(kind, name, parent, template)
		local f = realCreate(kind, name, parent, template)
		if kind == "AuraContainer" then
			f.AddAuraSlot = function(_, _, _, opts)
				local b = MOCK.newFrame("AuraButton")
				b.SetApplicationBar = function(_, _, o) b.from = o.minApplications end
				local text = P.Theme.Text
				P.Theme.Text = function(p, str, ...)
					b.word = b.word or str
					return text(p, str, ...)
				end
				opts.initializeFrame(b)
				P.Theme.Text = text
				slots[#slots + 1] = { button = b, ids = opts.candidateFilters.includeSpellIDs, host = parent }
			end
		end
		return f
	end
	AS.auras, AS.frozen = {}, false
	ED.gameFailed, ED.gameLook = nil, nil
	ED:UpdateGame()
	CreateFrame = realCreate
	-- What the player reads with this real Echo up.
	local function reads(id, stacks)
		local out = {}
		for _, slot in ipairs(slots) do
			local word = slot.button.word
			if (word == "Switch" or word == "Attack") and slot.ids[id] and stacks >= (slot.button.from or 1)
				and slot.host:GetAlpha() > 0 then
				out[#out + 1] = word
			end
		end
		return table.concat(out, "+") .. ED.promptText:GetText()
	end
	local ECHO_COMMAND, ECHO_RIGHTEOUS = 1311703, 1311704
	local function cast(seal, id)
		AS.predictedSeal = { name = seal, spellID = id, duration = 30, expirationTime = GetTime() + 25, predicted = true }
	end
	state(COMMAND, 1, COMMAND)
	cast(COMMAND, 20375)
	ST:UpdateEcho()
	assert(reads(ECHO_COMMAND, 3) == "Switch", "real stacks full, though we guessed one: " .. reads(ECHO_COMMAND, 3))
	assert(reads(ECHO_COMMAND, 2) == "" and reads(ECHO_COMMAND, 0) == "", "not before three")
	-- Reported from a fight: Seal changed, a hit that wasn't a swing made us think
	-- the Echo was used up, and "Switch" came back.
	assert(reads(ECHO_RIGHTEOUS, 3) == "Attack", "the other Seal's Echo is still up: " .. reads(ECHO_RIGHTEOUS, 3))
	cast(RIGHTEOUS, 21084)
	ST:UpdateEcho()
	assert(reads(ECHO_RIGHTEOUS, 3) == "Switch" and reads(ECHO_COMMAND, 1) == "Attack", "follows your Seal")
	cast("Seal of Light", 20165)
	ST:UpdateEcho()
	assert(reads(1328198, 3) == "Switch" and reads(1328206, 2) == "Attack" and reads(ECHO_COMMAND, 3) == "Attack",
		"Light and Wisdom leave Echoes too")
	AS.predictedSeal = nil
	ST:UpdateEcho()
	assert(reads(ECHO_COMMAND, 3) == "Switch", "no Seal up: time to cast one")
	cast(COMMAND, 20375)
	s.echoPrompt = false
	ST:UpdateEcho()
	assert(reads(ECHO_COMMAND, 3) == "" and reads(ECHO_RIGHTEOUS, 3) == "", "option off")
	s.echoPrompt = true
end
AS.auras, AS.frozen, AS.predictedSeal, AS.echo, AS.twist = unpack(kept, 1, 5)
P.SpecProfile.GetSpec, ED.GameDraws = realSpec, realDraws
ST:Render()

-- Default spots: one long row of cooldowns stays clear of what's above it.
do
	local layout, echo = P.Presets.layout, P.Frames.EXTRA.Echo
	local rowTop = layout.CooldownHUD.y + 20 -- a 40 px row around its center
	assert(rowTop <= layout.SealTracker.y - 12 - 2 - 12, "below the seconds under the proc icons: " .. rowTop)
	assert(rowTop <= layout.SealTracker.y + echo.y - 37, "below the lowest sun: " .. rowTop)
end
