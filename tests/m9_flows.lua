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

-- R2: a buff change every 0.1 s must not put the scan off forever.
do
	group({ HOLY })
	PPL:Reset() -- nobody asked yet
	local after, getTime, scan = C_Timer.After, GetTime, Roster.Scan
	local clock, scans, due = getTime(), 0, {}
	GetTime = function() return clock end
	C_Timer.After = function(delay, fn) due[#due + 1] = { at = clock + delay, fn = fn } end
	Roster.Scan = function(self) scans = scans + 1 return scan(self) end
	for _ = 1, 100 do
		clock = clock + 0.1
		MOCK.fire("UNIT_AURA", "party1")
		local list = due
		due = {}
		for _, t in ipairs(list) do
			if t.at <= clock then t.fn() else due[#due + 1] = t end
		end
	end
	local asked = P.Comm.queue["PP:REQ"] ~= nil
	C_Timer.After, GetTime, Roster.Scan = after, getTime, scan
	for _, t in ipairs(due) do t.fn() end
	assert(scans >= 10 and scans <= 25, "R2: scans in 10 busy seconds: " .. scans)
	assert(asked, "R2: PallyPower users are still asked for their state")
	settle()
end

-- R3: Kings, Might, Kings while the queue waits: Kings must arrive last.
do
	group({ HOLY }, "player")
	hear("PLPWR", "SELF 1010101010nn@nnnnnnnnn", "Holy Moly")
	settle()
	MOCK.sent = {}
	MOCK.combat = true
	for _, key in ipairs({ "BLESSING_KINGS", "BLESSING_MIGHT", "BLESSING_KINGS" }) do
		assert(BM:SetAssignment(HM, "MAGE", key))
	end
	MOCK.combat = false
	MOCK.tick(20)
	local out = sentTexts("^ASSIGN")
	assert(out[#out] == "ASSIGN Holy Moly 7 3", "R3: the last edit arrives last: " .. table.concat(out, " ; "))
end

-- R4: a throttled message stays queued, waits a second and goes out.
do
	group({ HOLY })
	local send, tries = C_ChatInfo.SendAddonMessage, 0
	C_ChatInfo.SendAddonMessage = function(...)
		tries = tries + 1
		if tries == 1 then return 3 end
		return send(...)
	end
	Comm:Send("ROW|first", "r4a")
	Comm:Send("ROW|second", "r4b")
	MOCK.tick(8)
	assert(tries == 1 and Comm:Pending() == 2, "R4: kept and waiting: " .. tries .. " tries, " .. Comm:Pending() .. " queued")
	MOCK.advance(2)
	MOCK.tick(8)
	C_ChatInfo.SendAddonMessage = send
	local out = sentTexts("^ROW|")
	assert(#out == 2 and out[1] == "ROW|first" and out[2] == "ROW|second" and Comm:Pending() == 0, "R4: both sent, in order")
end

-- R5: rows of paladins from old groups stay home; the group's rows go out.
do
	group({ HOLY })
	local a = P.profile.blessing.assignments
	local savedHM = a[HM]
	a["Player-1-OLDFRIEND"] = { classes = { MAGE = "BLESSING_MIGHT" }, overrides = {}, seq = 1, ts = 1, by = ME }
	a[HM] = { classes = { MAGE = "BLESSING_WISDOM" }, overrides = {}, seq = 1, ts = 1, by = ME }
	hear("NLPT", "REQ", "Holy Moly")
	settle()
	assert(#sentTexts("OLDFRIEND") == 0, "R5: no row for someone who isn't here")
	assert(#sentTexts("^ROW|.*HOLYMOLY") == 1, "R5: the group's row is sent")
	-- A paladin who has just joined asks before our next scan.
	Roster.members, Roster.paladins = { Roster.members[1] }, { Roster.paladins[1] }
	MOCK.sent = {}
	MOCK.fire("GROUP_ROSTER_UPDATE")
	hear("NLPT", "REQ", "Holy Moly")
	settle()
	assert(#sentTexts("^ROW|.*HOLYMOLY") == 1, "R5: also to someone who just joined")
	a["Player-1-OLDFRIEND"], a[HM] = nil, savedHM
end

-- R6: "Holy" and "Holy Moly" are the same paladin, "Big" and "Big Tank" the same target.
do
	group({ HOLY, { unit = "party2", name = "Big Tank", class = "WARRIOR" } }, "party2")
	hear("PLPWR", "SELF 1010101010nn@nnnnnnnnn", "Holy Moly")
	hear("PLPWR", "ASSIGN Holy 7 3", "Big Tank")
	hear("PLPWR", "NASSIGN Holy_Moly 1 Big_Tank 2", "Holy Moly")
	hear("PLPWR", "NASSIGN Holy 1 Big 3", "Holy Moly")
	local names, targets = {}, {}
	for name, row in pairs(PPL.rows) do
		names[#names + 1] = name
		for target in pairs(row.overrides) do targets[#targets + 1] = target end
	end
	assert(#names == 1 and names[1] == "Holy Moly", "R6: one row, got " .. table.concat(names, ", "))
	assert(#targets == 1 and targets[1] == "Big Tank", "R6: one exception, got " .. table.concat(targets, ", "))
	local row = BM:Effective()[HM]
	assert(row.classes.MAGE == "BLESSING_KINGS" and row.overrides["Player-1-BIGTANK"] == "BLESSING_KINGS", "R6: latest edits win")
end

-- R7: five exceptions with long names don't fit in one message.
do
	local list = {}
	for i = 1, 8 do
		list[i] = { class = "MAGE", target = "Abcdefghijkl Mnopqrstuvw" .. i, key = "BLESSING_KINGS" }
	end
	local count = 0
	for _, text in ipairs(P.PallyPower.EncodeExceptions("Abcdefghijkl Mnopqrstuvwx", list)) do
		assert(#text <= 250, "R7: message fits: " .. #text)
		for _, e in ipairs(P.PallyPower.Parse(text).entries) do
			count = count + 1
			assert(e.target == list[count].target, "R7: in order")
		end
	end
	assert(count == 8, "R7: every exception is sent, got " .. count)
end

-- R8: /reload in a battleground: no buffs known, and none can be read.
do
	local mode, secret, auras = P.profile.specMode, C_Secrets.ShouldAurasBeSecret, AS.auras
	P.SpecProfile:SetMode("prot")
	AS:Scan()
	MOCK.instance = "pvp"
	C_Secrets.ShouldAurasBeSecret = function() return true end
	AS.auras = {}
	AS:Scan()
	assert(not P.modules.TankKit:State().warningShown, "R8: hidden isn't missing")
	MOCK.instance = nil
	C_Secrets.ShouldAurasBeSecret = function() return false end
	AS.auras = {}
	local readable = MOCK.auras
	MOCK.auras = {}
	AS:Scan()
	assert(P.modules.TankKit:State().warningShown, "R8: still warns when it's really missing")
	MOCK.auras, C_Secrets.ShouldAurasBeSecret, AS.auras = readable, secret, auras
	P.SpecProfile:SetMode(mode)
	AS:Scan()
	settle()
end

-- R9: the master switch covers every warning; testing a sound still works.
do
	local playSound, on, played = PlaySound, P.profile.alerts.sound, 0
	PlaySound = function() played = played + 1 end
	P.profile.alerts.sound = false
	for _, ev in ipairs(P.Sounds.EVENTS) do P.Sounds:Play(ev.key) end
	assert(played == 0, "R9: silent when Sound alerts is off, played " .. played)
	P.Sounds:Preview(P.Sounds.byKey.RAID_WARNING)
	assert(played == 1, "R9: the Test button still plays")
	P.profile.alerts.sound = true
	P.Sounds:Play("seal")
	assert(played == 2, "R9: plays when it's on")
	PlaySound, P.profile.alerts.sound = playSound, on
end

-- R10: a rogue claiming the raid leader's GUID.
do
	local BOSS = "Player-1-BOSSPALLY"
	local a = P.profile.blessing.assignments
	local mine = a[ME]
	group({ { unit = "raid1", name = "Boss Pally", class = "PALADIN" }, { unit = "raid2", name = "Sneaky", class = "ROGUE" } },
		"raid1", true)
	local function claim(from)
		hear("NLPT", "HELLO|0.15.0|MI|DE|" .. BOSS .. "|Boss Pally", from)
		hear("NLPT", "ROW|999999|1|" .. ME .. "||MA=LI|", from)
	end
	claim("Sneaky")
	assert(a[ME] == mine and not BM.peers[BOSS], "R10: not taken from someone else")
	-- Claimed before our scan knew the leader: checked again with every row.
	BM.senders.Sneaky = BOSS
	hear("NLPT", "ROW|999999|1|" .. ME .. "||MA=LI|", "Sneaky")
	assert(a[ME] == mine, "R10: rows are checked too")
	claim("Boss") -- chat may show only the first name
	assert(a[ME] ~= mine and a[ME].by == BOSS and BM.peers[BOSS], "R10: the real leader is still heard")
	a[ME] = mine
	group({}, nil, nil)
end

-- R11: module off: nothing goes out, not even an answer. On again: it does.
do
	local spec = P.SpecProfile:GetSpec()
	P.Config:SetModuleEnabled("BlessingManager", spec, false)
	group({})
	MOCK.party, MOCK.inGroup = { HOLY }, true
	Roster:Scan()
	settle()
	hear("PLPWR", "REQ", "Holy Moly")
	settle()
	local quiet = #MOCK.sent
	P.Config:SetModuleEnabled("BlessingManager", spec, true)
	Roster:Scan()
	settle()
	local talks = #sentTexts("^SELF ")
	group({})
	assert(quiet == 0, "R11: silent while off, sent " .. quiet)
	assert(talks > 0, "R11: talks again once it's on")
end
