-- The crest's other emblems, picked under Echo look.
if MOCK_NO_AURAS then
	return
end
local P = NyteLytePaladinToolkit
local ED, ST, AS = P.EchoDisplay, P.modules.SealTracker, P.AuraService
local s = P.Config:GetModuleSettings("SealTracker")
local realCreate, realSpec, realIcon, realCertain = CreateFrame, P.SpecProfile.GetSpec, ED.SealIcon, P.GameAuras.IsCertain
local kept = { AS.auras, AS.frozen, AS.predictedSeal, AS.echo, AS.twist, s.echoLook, s.crestIcon }
P.SpecProfile.GetSpec = function() return "ret" end
ED.SealIcon = function(seal) return "icon of " .. seal end
AS.auras, AS.frozen, AS.echo = {}, false, nil

local pictures, levels
CreateFrame = function(kind, name, parent, template)
	local f = realCreate(kind, name, parent, template)
	if kind == "AuraContainer" then
		f.SetFrameLevel = function(_, l) f.level = l end
		f.AddAuraSlot = function(_, key, _, opts)
			local b, seen = MOCK.newFrame("AuraButton"), {}
			local function texture()
				local t = MOCK.newFrame("Texture")
				t.SetTexture = function(_, path) seen[#seen + 1] = tostring(path):match("[^\\]+$") end
				return t
			end
			b.CreateTexture, b.CreateMaskTexture = texture, texture
			pictures[key], levels[key] = seen, f.level
			opts.initializeFrame(b)
		end
	end
	return f
end
local function pick(look, icon)
	pictures, levels, s.echoLook, s.crestIcon = {}, {}, look, icon
	ED.gameFailed = nil
	ST:UpdateEcho()
	assert(not ED.gameFailed and ED.HasGameCrest(), look .. ": " .. tostring(P.db.gameEcho.err))
	return table.concat(pictures.crestShield_SEAL_COMMAND or {}, ", ")
end
ED.parts.shield.CreateMaskTexture = function() return MOCK.newFrame("MaskTexture") end
ED.DropGame()
ED.gameLook = nil
for look, art in pairs({ medallion = "Medallion", wrath = "Wrath", libram = "Libram", scales = "Scales", helm = "Helm", crest = "Crest" }) do
	local e = "Echo" .. art
	local got = pick(look, false)
	assert(got == e .. "Field, " .. e .. "Shield", look .. ": " .. got)
	assert(ED.Look() == "crest" and ED.Picked() == look, look .. " is a kind of crest")
	got = pick(look, true)
	assert(got == (look == "helm" and "EchoHelmField, EchoHelmShield"
		or ("%sField, %sMask, icon of SEAL_COMMAND, %sRim"):format(e, e, e)), look .. " with the icon: " .. got)
	assert((levels.crestSword < levels.crestShield_SEAL_COMMAND) == (look == "helm"), look .. ": only the helm has the weapon behind it")
	-- Our own version, and the unlit one, follow too.
	P.GameAuras.IsCertain = function() return false end
	AS.frozen = true
	AS.echo = { name = "Echo", sealName = "Seal of Command", copies = { GetTime() + 9 }, stacks = 1, duration = 15,
		expirationTime = GetTime() + 9, predicted = true }
	local set = {}
	for _, part in ipairs({ "empty", "wings", "field" }) do
		local t = ED.crest[part]
		t.SetTexture = function(_, path) set[part] = path:match("[^\\]+$") end
	end
	ED.dressed = nil
	ST:UpdateEcho()
	assert(set.empty == e .. "Empty" and set.wings == e .. "Wings" and set.field == e .. "Field", look .. ": ours")
	P.GameAuras.IsCertain, AS.frozen, AS.echo = realCertain, false, nil
end
s.echoLook = "nonsense"
assert(ED.Look() == "suns" and ED.Picked() == "suns", "anything else: the suns")
for _, t in pairs(ED.icons) do t:SetTexture(nil) end
ED.dressed = nil

CreateFrame, P.SpecProfile.GetSpec, ED.SealIcon = realCreate, realSpec, realIcon
ED.DropGame()
ED.gameLook = nil
AS.auras, AS.frozen, AS.predictedSeal, AS.echo, AS.twist, s.echoLook, s.crestIcon = unpack(kept, 1, 7)
ST:Render()
