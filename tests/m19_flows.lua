-- The crest's movements follow what the game shows, when that can be noticed.
if MOCK_NO_AURAS then
	return
end
local P = NyteLytePaladinToolkit
local ED, ST, AS = P.EchoDisplay, P.modules.SealTracker, P.AuraService
local s = P.Config:GetModuleSettings("SealTracker")
local realSpec, realCreate, realPlay = P.SpecProfile.GetSpec, CreateFrame, ED.Play
local kept = { AS.auras, AS.frozen, AS.predictedSeal, AS.echo, AS.twist, s.echoLook }
P.SpecProfile.GetSpec = function() return "ret" end
s.echoLook, s.crestWeapon, s.crestDown = "crest", "hammer", false

CreateFrame = function(kind, name, parent, template)
	local f = realCreate(kind, name, parent, template)
	if kind == "AuraContainer" then
		f.AddAuraSlot = function(_, _, _, opts) opts.initializeFrame(MOCK.newFrame("AuraButton")) end
	end
	return f
end
AS.auras, AS.frozen, AS.echo = {}, false, nil
ED.DropGame()
ED.gameFailed, ED.gameLook = nil, nil
ST:UpdateEcho()
CreateFrame = realCreate
assert(ED.watches and ED.watches.crestShield and ED.watches.crestHammer and ED.watches.crestField_SEAL_COMMAND, "markers on every piece")

local real, seal, hidden = 0, "SEAL_COMMAND", false
for key, w in pairs(ED.watches) do
	w.IsVisible = function()
		if hidden then return MOCK.secret() end
		if key == "crestShield" then return real >= 1 end
		if key == "crestWings" then return real >= 2 end
		if key == "crestHammer" then return real >= 3 end
		return real >= 1 and key == "crestField_" .. seal
	end
end
local played = {}
ED.Play = function(name) played[#played + 1] = name end
local function guess(n)
	AS.echo = n > 0 and { name = "Echo", sealName = "Seal of Command", copies = { GetTime() + 9, GetTime() + 9, GetTime() + 9 },
		stacks = n, duration = 15, expirationTime = GetTime() + 9, predicted = true } or nil
	if n > 0 then for _ = n + 1, 3 do table.remove(AS.echo.copies) end end
end
local function look(realStacks, guessed)
	played, real = {}, realStacks
	guess(guessed)
	ST:UpdateEcho()
	return table.concat(played, " ")
end
AS.frozen, ED.peak, ED.trust = true, nil, nil
look(0, 0)
assert(look(1, 1) == "shield" and ED.trust, "seen appearing in a fight: trusted from then on")
assert(look(1, 2) == "", "our count ran ahead: nothing moves")
assert(look(1, 3) == "", "no weapon that isn't there")
assert(look(2, 3) == "wings", "the wings when they really come")
assert(look(3, 2) == "weapon", "our count fell behind: the weapon on time")
assert(look(3, 3) == "", "and not again when it catches up")
seal = "SEAL_RIGHTEOUSNESS"
assert(look(1, 3) == "spent3 stamp", "used up: by the Seal the game shows")
-- The moment it appears, not at the next look.
MOCK.advance(3)
look(2, 2)
played, real = {}, 3
ED.watches.crestHammer:GetScript("OnShow")(ED.watches.crestHammer)
assert(table.concat(played, " ") == "weapon", "at once")

-- If the game hides that too, our own count is all there is.
hidden = true
MOCK.advance(3)
look(3, 0)
MOCK.advance(3)
look(3, 0)
seal = "SEAL_COMMAND"
assert(look(3, 1) == "shield", "unreadable: by our count, got " .. table.concat(played, " "))
-- A marker that always says yes proves nothing.
hidden, ED.trust, ED.peak, ED.said = false, nil, nil, nil
look(3, 0)
assert(look(3, 1) == "shield" and not ED.trust, "never changed: not trusted")

-- The report for bug hunting: no names of other players in it.
P.db.procLog = { { t = 1, echoGuess = "Seal of Command x2", echoReal = "Echo of Command x3", trail = "0.0 swing, 0.1 hit -> Command x1" } }
local shown
local realShow = P.CopyWindow.Show
P.CopyWindow.Show = function(_, _, text) shown = text end
SlashCmdList.NYTELYTEPALADINTOOLKIT("echo")
P.CopyWindow.Show = realShow
assert(shown and shown:find("Echo of Command x3", 1, true) and shown:find("0.0 swing", 1, true) and shown:find("trusted", 1, true), "report")

ED.Play = realPlay
ED.trust, ED.peak, ED.said = nil, nil, nil
AS.auras, AS.frozen, AS.predictedSeal, AS.echo, AS.twist, s.echoLook = unpack(kept, 1, 6)
P.SpecProfile.GetSpec = realSpec
ST:Render()
