-- Regressions: one block per bug, each fails without its fix.
local P = NyteLytePaladinToolkit
local BM, PPL, Comm, Roster, AS = P.modules.BlessingManager, P.PallyPowerLink, P.Comm, P.Roster, P.AuraService
local ME, HM = "Player-1-TESTER", "Player-1-HOLYMOLY"

local function settle()
	for _ = 1, 4 do MOCK.runTimers() end
	MOCK.tick(60)
end
local function group(party, leader, raid)
	MOCK.party, MOCK.inGroup, MOCK.leader, MOCK.inRaid = party, #party > 0, leader, raid
	BM.peers, BM.senders = {}, {}
	PPL:Reset()
	Roster:Scan()
	settle()
	MOCK.sent = {}
end
local function hear(prefix, text, from)
	MOCK.fire("CHAT_MSG_ADDON", prefix, text, "PARTY", from)
end
local function sentTexts(pattern)
	local out = {}
	for _, s in ipairs(MOCK.sent) do
		if s.text:find(pattern) then out[#out + 1] = s.text end
	end
	return out
end
local HOLY = { unit = "party1", name = "Holy Moly", class = "PALADIN" }

-- R1: a Blessing from someone else, on a German client, that you haven't learned.
if C_UnitAuras then
	local getName, book, auras = C_Spell.GetSpellName, MOCK.book, MOCK.auras
	local german = { [20217] = "Segen der Koenige", [25898] = "Grosser Segen der Koenige" }
	C_Spell.GetSpellName = function(id) return german[id] end
	MOCK.book = {}
	for _, b in ipairs(book) do
		if b.name ~= "Blessing of Kings" then MOCK.book[#MOCK.book + 1] = b end
	end
	P.SpellRegistry:Refresh()
	for _, id in ipairs({ 20217, 25898 }) do
		MOCK.auras = { { name = german[id], spellId = id, duration = 3600, expirationTime = GetTime() + 3000, fromOther = true } }
		AS:Scan()
		assert(AS:GetBlessing(), "R1: localized Blessing seen on you: " .. german[id])
		assert(AS:GetBlessingByKey("BLESSING_KINGS"), "R1: matched to its key: " .. german[id])
		Roster:Scan()
		assert(Roster.members[1].buffs.BLESSING_KINGS, "R1: group scan sees it: " .. german[id])
	end
	C_Spell.GetSpellName, MOCK.book, MOCK.auras = getName, book, auras
	P.SpellRegistry:Refresh()
	AS:Scan()
	Roster:Scan()
	settle()
end
