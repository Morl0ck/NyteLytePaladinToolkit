-- M4 flows (Blessing Manager, sync, buff button, grid), run after m3_flows.lua.
local P = NyteLytePaladinToolkit
local BM = P.modules.BlessingManager
local slash = function(msg)
	SlashCmdList.NYTELYTEPALADINTOOLKIT(msg)
end
local function settle()
	for _ = 1, 3 do
		MOCK.runTimers()
	end
end
local function flush()
	MOCK.tick(40)
end
local function sentTexts()
	local out = {}
	for _, m in ipairs(MOCK.sent) do
		if m.prefix == "NLPT" then
			out[#out + 1] = m.channel .. " " .. m.text
		end
	end
	return out
end
local function lastSentStarting(prefix)
	for i = #MOCK.sent, 1, -1 do
		if MOCK.sent[i].text:sub(1, #prefix) == prefix then
			return MOCK.sent[i]
		end
	end
	return nil
end
local function receive(text, sender, channel)
	MOCK.fire("CHAT_MSG_ADDON", "NLPT", text, channel or "PARTY", sender)
end
local button = _G.NyteLytePaladinToolkitBuffButton
local ME, TANK = "Player-1-TESTER", "Player-1-TANKADIN"
local TANK_SENDER = "Tankadin-Beta Realm"
local TANK_HELLO = "HELLO|0.6.1|KI,MI,WI|DE,RE|" .. TANK .. "|Tankadin"

slash("holy")
assert(BM.enabled, "Blessing Manager on for Holy")
assert(button, "secure buff button created")
P.profile.blessing.assignments = {}

-- Solo: your own row is suggested from what you know (only Might at level 8 in the mocks).
local eff = BM:Effective()
assert(eff[ME] and eff[ME].classes.PALADIN == "BLESSING_MIGHT", "solo suggestion: Might for yourself")
assert(eff[ME].classes.MAGE == nil, "no Might on mages")

if not MOCK_NO_AURAS then
	P.Roster:Scan()
	BM:UpdateButton()
	assert(button:GetAttribute("type") == "spell", "button armed")
	assert(button:GetAttribute("spell") == "Blessing of Might", "casts Blessing of Might")
	assert(button:GetAttribute("unit") == "player", "on yourself")

	-- Once you have it (with plenty of time left), nothing to do.
	table.insert(MOCK.auras, { name = "Blessing of Might", spellId = 19740, duration = 3600, expirationTime = GetTime() + 3000 })
	P.Roster:Scan()
	-- Default: nobody needs it, so the lowest timer (you) gets refreshed.
	assert(button:GetAttribute("unit") == "player" and BM.next.reason == "lowest", "refreshes the lowest timer")
	P.Config:GetModuleSettings("BlessingManager").refreshLowest = false
	BM:UpdateButton()
	assert(button:GetAttribute("type") == nil and BM.next == nil, "refreshLowest off: all blessed, disarmed")
	P.Config:GetModuleSettings("BlessingManager").refreshLowest = true
	-- Under 5 minutes left counts as missing again.
	MOCK.auras[#MOCK.auras].expirationTime = GetTime() + 200
	P.Roster:Scan()
	assert(button:GetAttribute("unit") == "player" and BM.next.reason == "expiring", "refresh when under 5 minutes")
	table.remove(MOCK.auras)
end

-- Join a group: HELLO + REQ go out (after the queue drains).
MOCK.sent = {}
MOCK.inGroup = true
MOCK.party = {
	{ unit = "party1", name = "Tankadin", class = "PALADIN" },
	{ unit = "party2", name = "Stabby", class = "ROGUE" },
	{ unit = "party3", name = "Frosty", class = "MAGE" },
}
MOCK.fire("GROUP_ROSTER_UPDATE")
settle()
flush()
local sent = table.concat(sentTexts(), "\n")
assert(sent:find("PARTY HELLO|", 1, true), "HELLO sent to party: " .. sent)
assert(sent:find("PARTY REQ", 1, true), "REQ sent")
assert(#BM:Paladins() == 2 and BM:Paladins()[1] == ME and BM:Paladins()[2] == TANK, "you first, then Tankadin")

-- A peer introduces themselves; we answer once.
MOCK.sent = {}
receive(TANK_HELLO, TANK_SENDER)
flush()
assert(BM.peers[TANK] and BM.peers[TANK].blessings.BLESSING_KINGS, "peer knowledge stored by GUID")
assert(lastSentStarting("HELLO|"), "introduced ourselves back")
MOCK.sent = {}
receive(TANK_HELLO, TANK_SENDER)
flush()
assert(lastSentStarting("HELLO|") == nil, "only once")
-- Our own messages coming back are ignored (matched by GUID, not name).
receive("HELLO|0.6.1|MI|DE|" .. ME .. "|Tester", "Tester Surname")
assert(BM.peers[ME] == nil, "own HELLO ignored")
-- A paladin on an old version (no GUID in HELLO) is listed as needing an update.
receive("HELLO|0.5.7|MI|DE", "Oldie")
assert(BM.legacy.Oldie == "0.5.7", "old version noticed")

-- Rows: a paladin sets their own row; others can't set ours unless leader.
local A = P.profile.blessing.assignments
receive("ROW|1|100|" .. TANK .. "|RE|WA=KI,RO=KI,MA=WI", TANK_SENDER)
assert(A[TANK] and A[TANK].classes.WARRIOR == "BLESSING_KINGS" and A[TANK].aura == "AURA_RETRIBUTION", "own row accepted")
-- In a raid, only the leader/assistants can set someone else's row.
MOCK.inRaid = true
receive("ROW|1|100|" .. ME .. "|DE|WA=MI", TANK_SENDER)
assert(A[ME] == nil, "raid: non-leader can't set our row")
assert(not BM:CanEdit(TANK), "raid: we can't edit their row either")
MOCK.leader = "party1"
receive("ROW|1|100|" .. ME .. "|DE|WA=MI,RO=MI", TANK_SENDER)
assert(A[ME] and A[ME].classes.ROGUE == "BLESSING_MIGHT", "raid leader can set our row")
MOCK.leader = nil
MOCK.inRaid = false
-- In a party, anyone can.
assert(BM:CanEdit(TANK), "party: we can edit their row")
receive("ROW|2|100|" .. ME .. "|DE|WA=MI,RO=MI", TANK_SENDER)
assert(A[ME].classes.ROGUE == "BLESSING_MIGHT", "party: non-leader can set our row")
MOCK.leader = "party1"
receive("ROW|1|50|" .. ME .. "|DE|WA=WI", TANK_SENDER)
assert(A[ME].classes.WARRIOR == "BLESSING_MIGHT", "older update ignored")
MOCK.leader = nil
-- Rows from a sender we haven't been introduced to are ignored (and we ask them to introduce themselves).
MOCK.sent = {}
receive("ROW|5|500|" .. TANK .. "|DE|WA=WI", "Stranger")
flush()
assert(A[TANK].classes.WARRIOR == "BLESSING_KINGS", "unknown sender's row ignored")
assert(lastSentStarting("REQ"), "asked the stranger to introduce themselves")

-- Garbage and non-group channels are ignored.
receive("ROW|x|y|" .. ME .. "||", TANK_SENDER)
receive(string.rep("A", 300), TANK_SENDER)
receive("ROW|9|999|" .. ME .. "|DE|WA=WI", TANK_SENDER, "WHISPER")
assert(A[ME].classes.WARRIOR == "BLESSING_MIGHT", "garbage/whispers ignored")

-- Local edits: our row yes; theirs only in a party, or as raid leader/assist.
MOCK.sent = {}
assert(BM:SetAssignment(ME, "MAGE", "BLESSING_WISDOM") == true)
MOCK.inRaid = true
assert(BM:SetAssignment(TANK, "MAGE", "BLESSING_MIGHT") == false, "raid: can't edit another paladin's row")
MOCK.inRaid = false
assert(BM:CanEdit(TANK), "party: can edit another paladin's row")
flush()
local row = lastSentStarting("ROW|")
assert(row and row.text:find("|" .. ME .. "|", 1, true) and row.text:find("MA=WI", 1, true), "edit synced: " .. tostring(row and row.text))

-- Buff button targets the first member missing *our* assignment (Stabby, rogue, Might).
if not MOCK_NO_AURAS then
	MOCK.auras[#MOCK.auras + 1] = { name = "Blessing of Might", spellId = 19740, duration = 3600, expirationTime = GetTime() + 3000 }
	P.Roster:Scan()
	assert(button:GetAttribute("unit") == "party2", "targets Stabby, got " .. tostring(button:GetAttribute("unit")))
	assert(button:GetAttribute("spell") == "Blessing of Might")
	assert(BM.next.reason == "missing" and BM.next.class == "ROGUE", "next: the rogue, missing")
	-- Everyone buffed: the one with the least time left is next.
	MOCK.unitAuras.party2 = { { name = "Blessing of Might", spellId = 19740, duration = 3600, expirationTime = GetTime() + 900, mine = true } }
	P.Roster:Scan()
	assert(button:GetAttribute("unit") == "party2" and BM.next.reason == "lowest", "lowest timer: Stabby (15m) before you (50m)")
	MOCK.unitAuras.party2 = nil
	table.remove(MOCK.auras)
end

-- In combat: the button works through the pre-pull queue (secure script),
-- and your casts are assumed to last the full hour until the scan after combat.
if not MOCK_NO_AURAS then
	local oldPaladin = A[ME].classes.PALADIN
	A[ME].classes.PALADIN = "BLESSING_MIGHT" -- Might on paladins too, so the queue has several people
	MOCK.auras[#MOCK.auras + 1] = { name = "Blessing of Might", spellId = 19740, duration = 3600, expirationTime = GetTime() + 3000 }
	P.Roster:Scan()
	local q = BM.queue
	assert(#q >= 2, "queue has several people: " .. #q)
	assert(q[1].member.unit == button:GetAttribute("unit"), "queue starts where the button points")
	assert(button:GetAttribute("nlpt-count") == #q and button:GetAttribute("nlpt-index") == 1, "queue handed to the button")
	assert(BM.cycling, "secure script installed")
	local snippet = assert(loadstring("local self, button, down = ... " .. string.char(10) .. BM.CYCLE_SNIPPET))
	local inCombat = false
	setfenv(snippet, { PlayerInCombat = function() return inCombat end, UnitExists = UnitExists })
	assert(snippet(button, "LeftButton", false) == nil and button:GetAttribute("nlpt-index") == 1,
		"out of combat the script does nothing")
	MOCK.combat = true
	inCombat = true
	MOCK.fire("PLAYER_REGEN_DISABLED")
	local first = q[1].member
	assert(snippet(button, "LeftButton", false) == nil and button:GetAttribute("unit") == first.unit, "press 1: first in queue")
	local needBefore = BM.needingCount
	MOCK.fire("UNIT_SPELLCAST_SENT", "player", first.name, "b1", 19740)
	MOCK.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "b1", 19740)
	assert(#BM.assumed == 1 and BM.assumed[1].name == first.name, "cast assumed")
	assert(P.Roster:Find(first.name).assumed.BLESSING_MIGHT, "marked as assumed")
	assert(BM.needingCount < needBefore or q[1].reason ~= "missing", "count drops after an assumed Blessing")
	assert(BM:CombatNext() == q[2], "display moves to the next one")
	snippet(button, "LeftButton", false)
	assert(button:GetAttribute("unit") == q[2].member.unit, "press 2: second in queue")
	for _ = 3, #q do
		snippet(button, "LeftButton", false)
	end
	assert(snippet(button, "LeftButton", false) == false, "queue used up: the press does nothing")
	BM:UpdateButtonText()
	-- Option off: the script leaves the button alone (set before the pull).
	-- After combat the scan checks the assumption: Stabby's buff is real now.
	MOCK.unitAuras[first.unit] = { { name = "Blessing of Might", spellId = 19740, duration = 3600,
		expirationTime = GetTime() + 3590, mine = true } }
	if first.unit == "player" then
		MOCK.unitAuras.player = nil
	end
	MOCK.combat = false
	inCombat = false
	MOCK.fire("PLAYER_REGEN_ENABLED")
	settle()
	P.Roster:Scan()
	local summary
	for _, r in ipairs(P.db.buffLog) do
		if r.event == "assumeSummary" then
			summary = r
		end
	end
	assert(summary and summary.assumed == 1, "assumption checked after combat")
	assert(#BM.assumed == 0, "assumptions cleared")
	assert(button:GetAttribute("nlpt-index") == 1, "queue reset after combat")
	BM:Members(BM:Effective())
	P.Config:GetModuleSettings("BlessingManager").combatCycle = false
	BM:UpdateButton()
	assert(button:GetAttribute("nlpt-cycle") == false, "option off reaches the button")
	inCombat = true
	local before = button:GetAttribute("unit")
	snippet(button, "LeftButton", false)
	assert(button:GetAttribute("unit") == before, "option off: no cycling")
	inCombat = false
	P.Config:GetModuleSettings("BlessingManager").combatCycle = true
	MOCK.unitAuras[first.unit] = nil
	table.remove(MOCK.auras)
	A[ME].classes.PALADIN = oldPaladin
	P.Roster:Scan()
end

-- Greater Blessings toggle: in a group the button casts the Greater version
-- when it's known; off, or not known, it stays on the normal one.
if not MOCK_NO_AURAS then
	MOCK.auras[#MOCK.auras + 1] = { name = "Blessing of Might", spellId = 19740, duration = 3600, expirationTime = GetTime() + 3000 }
	P.Roster:Scan()
	assert(button:GetAttribute("spell") == "Blessing of Might", "normal Blessing by default")
	BM:SetUseGreater(true)
	assert(button:GetAttribute("spell") == "Blessing of Might", "Greater not known: normal Blessing")
	table.insert(MOCK.book, { name = "Greater Blessing of Might", spellID = 25782, itemType = 1 })
	P.SpellRegistry:Refresh()
	BM:UpdateButton()
	assert(button:GetAttribute("spell") == "Greater Blessing of Might", "Greater Blessing in a group")
	assert(BM.BlessingKeyFor(25782) == "BLESSING_MIGHT" and select(2, BM.BlessingKeyFor(25782)) == true,
		"a Greater cast counts as the normal Blessing, class-wide")
	-- Solo: only with "when solo too", and only while the main setting is on.
	local realGroup, realRaid, bs = IsInGroup, IsInRaid, P.Config:GetModuleSettings("BlessingManager")
	IsInGroup, IsInRaid = function() return false end, function() return false end
	assert(bs.greaterSolo == false and not BM:UseGreater(), "solo: normal by default")
	local realRefresh, realSolo, realOwn = bs.refreshLowest, bs.showWhenSolo, A[ME].classes.PALADIN
	A[ME].classes.PALADIN = "BLESSING_MIGHT"
	bs.greaterSolo, bs.refreshLowest, bs.showWhenSolo = true, true, true
	P.Roster:Scan()
	assert(button:GetAttribute("spell") == "Greater Blessing of Might" and button:GetAttribute("unit") == "player",
		"solo: Greater on yourself: " .. tostring(button:GetAttribute("spell")))
	bs.useGreater = false
	assert(not BM:UseGreater(), "main setting off: normal")
	bs.useGreater, bs.greaterSolo, bs.refreshLowest, bs.showWhenSolo = true, false, realRefresh, realSolo
	A[ME].classes.PALADIN = realOwn
	IsInGroup, IsInRaid = realGroup, realRaid
	P.Roster:Scan()
	BM:SetUseGreater(false)
	assert(button:GetAttribute("spell") == "Blessing of Might", "toggle off")
	table.remove(MOCK.book)
	P.SpellRegistry:Refresh()
	table.remove(MOCK.auras)
	P.Roster:Scan()
end

-- Combat: no attribute changes, no sends; both happen after combat.
MOCK.combat = true
local unitBefore = button:GetAttribute("unit")
MOCK.party[2].name = "Renamed"
P.Roster:Scan() -- refuses in combat
BM:UpdateButton()
assert(button:GetAttribute("unit") == unitBefore, "secure attributes untouched in combat")
MOCK.sent = {}
BM:SetAssignment(ME, "HUNTER", "BLESSING_MIGHT")
flush()
assert(#sentTexts() == 0, "nothing sent in combat")
MOCK.combat = false
MOCK.party[2].name = "Stabby"
MOCK.fire("PLAYER_REGEN_ENABLED")
settle()
flush()
assert(lastSentStarting("ROW|"), "queued row sent after combat")

-- Encounters hold messages too.
MOCK.fire("ENCOUNTER_START", 1, "Boss", 1, 10)
MOCK.sent = {}
BM:SetAssignment(ME, "PRIEST", "BLESSING_WISDOM")
flush()
assert(#sentTexts() == 0, "nothing sent during an encounter")
MOCK.fire("ENCOUNTER_END", 1, "Boss", 1, 10, 1)
flush()
assert(lastSentStarting("ROW|"), "sent after the encounter")

-- Auto-suggest in a raid as a non-leader only changes our row.
local theirs = A[TANK].seq
MOCK.inRaid = true
BM:ApplySuggestion()
assert(A[TANK].seq == theirs, "raid: other rows untouched when not leader")
MOCK.leader = "player"
BM:ApplySuggestion()
assert(A[TANK].seq == theirs + 1, "raid leader's suggestion covers everyone")
MOCK.leader = nil
MOCK.inRaid = false
-- In a party anyone's suggestion covers everyone.
BM:ApplySuggestion()
assert(A[TANK].seq == theirs + 2, "party: suggestion covers everyone")

-- Grid and announce.
slash("bless")
P.BlessingGrid:Refresh()
slash("bless")
MOCK.chat = {}
BM:Announce()
assert(#MOCK.chat >= 1 and MOCK.chat[1].channel == "PARTY", "announce posts to party")

-- REQ: we resend rows we authored.
MOCK.sent = {}
receive("REQ", TANK_SENDER)
flush()
assert(lastSentStarting("ROW|") and lastSentStarting("HELLO|"), "REQ answered with an introduction and rows")

-- Forever two-part names: UnitName says "Testered", chat says "Testered Pally".
-- Identity is the GUID, and the full name is what's displayed.
local TG = "Player-2-TESTERED"
MOCK.party[#MOCK.party + 1] = { unit = "party4", name = "Testered", fullName = "Testered Pally", guid = TG, class = "PALADIN" }
MOCK.fire("GROUP_ROSTER_UPDATE")
settle()
assert(P.Roster:Find(TG).name == "Testered Pally", "roster shows the full name")
receive("HELLO|0.6.1|KI,MI|DE|" .. TG .. "|Testered Pally", "Testered Pally")
assert(BM.peers[TG] and BM:NameOf(TG) == "Testered Pally", "peer matched by GUID despite the name mismatch")
local ids = BM:Paladins()
local found = false
for _, id in ipairs(ids) do
	found = found or id == TG
end
assert(found, "Testered is a grid row, not a stray name")
receive("ROW|1|100|" .. TG .. "||RO=MI", "Testered Pally")
assert(A[TG] and A[TG].classes.ROGUE == "BLESSING_MIGHT", "their row accepted")
slash("sync")
assert(P.Comm.stats.received > 0 and P.Comm.stats.lastFrom == "Testered Pally", "sync stats recorded")
table.remove(MOCK.party)

-- Leaving the group drops pending sends.
MOCK.inGroup = false
MOCK.party = {}
MOCK.fire("GROUP_ROSTER_UPDATE")
settle()
BM:SetAssignment(ME, "DRUID", "BLESSING_WISDOM")
flush()
assert(P.Comm:Pending() == 0, "queue dropped when solo")

-- Module toggles off and on live.
P.Config:SetModuleEnabled("BlessingManager", "holy", false)
settle()
assert(not BM.enabled)
P.Config:SetModuleEnabled("BlessingManager", "holy", true)
settle()
assert(BM.enabled)

M4_OK = true
