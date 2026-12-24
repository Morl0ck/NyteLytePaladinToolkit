local _, PK = ...

-- Blessing Manager: PallyPower-style Blessing and Aura coordination.
--  * Assignments: which Blessing each paladin gives each class, and each
--    paladin's Aura (edited in the grid, UI/BlessingGrid.lua, /ptk bless).
--    In a party anyone can edit any row; in a raid, your own row only,
--    unless you're the raid leader or an assistant.
--  * Sync with other paladins running the addon through addon messages
--    (Services/Comm.lua: out of combat, outside encounters, party/raid only).
--  * The buff button: a secure action button that casts your assigned
--    Blessing on the next group member missing it. One press = one cast;
--    the addon only picks the target and spell. Out of combat it re-picks
--    after every scan. In combat normal addon code can't retarget it, so
--    before the pull it hands the button a queue (missing first, then the
--    lowest timers) and a small secure script inside the button moves to
--    the next person on each press (M.CYCLE_SNIPPET).
--  * Blessings you cast in combat are assumed to last 60 minutes on that
--    person (shown with *) until the first scan after combat checks them.
-- It never sends chat on its own; "Announce" in the grid is a manual button.

local B = PK.Blessings
local Comm = PK.Comm
local Roster = PK.Roster
local Theme = PK.Theme
local L = PK.L
local M = PK:RegisterModule("BlessingManager", {})

-- Short Blessing names ("Kings") for chat lines and lists.
local SHORT_BLESSING = {
	BLESSING_KINGS = L["Kings"], BLESSING_MIGHT = L["Might"], BLESSING_WISDOM = L["Wisdom"],
	BLESSING_SALVATION = L["Salvation"], BLESSING_LIGHT = L["Light"], BLESSING_FREEDOM = L["Freedom"],
	BLESSING_PROTECTION = L["Protection"], BLESSING_SACRIFICE = L["Sacrifice"],
}
local function shortBlessing(key)
	return SHORT_BLESSING[key] or key
end

-- A class token in the client's language ("WARRIOR" -> "Warrior"/"Krieger").
local function className(token)
	local localized = _G.LOCALIZED_CLASS_NAMES_MALE
	local name = type(localized) == "table" and localized[token]
	if type(name) == "string" and name ~= "" then
		return name
	end
	return L[token:sub(1, 1) .. token:sub(2):lower()]
end

-- A spell's name in the client's language, else the English registry name.
local function localName(key)
	local r = PK.SpellRegistry:Get(key)
	if r and r.name then
		return r.name
	end
	local e = PK.Spells.byKey[key]
	return e and e.names[1] or key
end
-- Paladins are identified by GUID everywhere (assignments, peers, rows);
-- names are only for display (see M:NameOf).
M.peers = {} -- [guid] = { name, version, blessings = set, auras = set, seen }
M.senders = {} -- [chat sender] = guid, learned from HELLO
M.legacy = {} -- [chat sender] = version, for paladins on 0.6.0 or older
-- What happened to incoming rows, for /ptk sync and bug reports.
M.rowStats = { accepted = 0, rejected = 0 }

local BUTTON_NAME = "NyteLytePaladinToolkitBuffButton"
local button, gridButton, countText, targetText, classIcon
local preCombatNeeding, awaitingPostCombat = 0, false
local BLESSING_DURATION = 3600 -- until the real length has been read (Roster)
local QUEUE_MAX = 40
local LOG_MAX = 60
M.queue = {} -- what the button works through in combat (B.BuildQueue)
M.assumed = {} -- { guid, name, key, at } cast in combat, checked after combat
M.cycling = false -- the secure in-combat script is installed
local pendingCast -- { target, at } from UNIT_SPELLCAST_SENT
local wasInGroup = false

local function settings()
	return PK.Config:GetModuleSettings("BlessingManager")
end

local function assignments()
	return PK.profile.blessing.assignments
end

-- Your identity: GUID (falls back to "player" only if the game hasn't
-- provided one yet).
local function me()
	return PK.Compat.UnitGUID("player") or "player"
end

-- Display name for a paladin id: roster, then what they told us, then the id.
function M:NameOf(id)
	if id == me() then
		return PK.Compat.UnitDisplayName("player") or "you"
	end
	local m = Roster:Find(id)
	if m and m.name then
		return m.name
	end
	local peer = self.peers[id]
	return peer and peer.name or tostring(id)
end

-- Saved to NyteLytePaladinToolkitDB.buffLog so in-game runs can be checked.
local function log(event, fields)
	local db = PK.db
	if not db then
		return
	end
	db.buffLog = db.buffLog or {}
	local row = { t = time(), event = event, inCombat = PK.Compat.InCombat() or nil }
	for k, v in pairs(fields or {}) do
		row[k] = v
	end
	table.insert(db.buffLog, row)
	while #db.buffLog > LOG_MAX do
		table.remove(db.buffLog, 1)
	end
end
M.Log = log

local function inGroup()
	return (IsInGroup and IsInGroup()) or false
end

-- Blessings and Auras this character knows (registry keys).
function M:KnownSets()
	local blessings, auras = {}, {}
	for key, r in pairs(PK.SpellRegistry.byKey) do
		if r.known then
			if r.category == "blessing" then
				blessings[key] = true
			elseif r.category == "greaterBlessing" and B.GREATER[key] then
				blessings[B.GREATER[key]] = true
			elseif r.category == "aura" then
				auras[key] = true
			end
		end
	end
	return blessings, auras
end

-- Paladins shown in the grid (ids): you, then the group's paladins by name.
function M:Paladins()
	local ids, seen = {}, {}
	local function add(id)
		if id and not seen[id] then
			seen[id] = true
			ids[#ids + 1] = id
		end
	end
	add(me())
	for _, p in ipairs(Roster.paladins) do
		add(p.guid or p.name)
	end
	table.sort(ids, function(a, b)
		if a == me() then
			return true
		elseif b == me() then
			return false
		end
		return self:NameOf(a) < self:NameOf(b)
	end)
	return ids
end

-- What a paladin knows: yours from the spellbook, others' from HELLO, else nil.
function M:KnownFor(id)
	if id == me() then
		return self:KnownSets()
	end
	local peer = self.peers[id]
	if peer then
		return peer.blessings, peer.auras
	end
	local pp = PK.PallyPowerLink:Rows()[id]
	if pp then
		return pp.blessings, pp.auras
	end
	return nil, nil
end

-- Group members in the tank role (when the game reports roles).
function M:Tanks()
	local tanks = {}
	for _, m in ipairs(Roster.members) do
		if m.role == "TANK" and m.guid then
			tanks[#tanks + 1] = { guid = m.guid, class = m.class, name = m.name }
		end
	end
	return tanks
end

-- Assignments with your own row filled in from a suggestion when you haven't
-- set one yet, so the buff button works out of the box.
-- Paladins running PallyPower instead of the Toolkit join in read-only
-- (Services/PallyPowerLink.lua).
function M:Effective()
	local a = assignments()
	local pp = PK.PallyPowerLink:Rows()
	if a[me()] and next(pp) == nil then
		return a
	end
	local out = {}
	for k, v in pairs(a) do
		out[k] = v
	end
	for guid, row in pairs(pp) do
		out[guid] = row
	end
	if not a[me()] then
		local blessings, auras = self:KnownSets()
		out[me()] = B.Suggest({ { name = me(), blessings = blessings, auras = auras } }, { tanks = self:Tanks() })[me()]
	end
	return out
end

-- Is this paladin's row coming from PallyPower (read-only)?
function M:IsPallyPower(paladin)
	return PK.PallyPowerLink:Rows()[paladin] ~= nil
end

function M:CanEdit(paladin)
	if paladin ~= me() and self:IsPallyPower(paladin) then
		return PK.PallyPowerLink:CanEdit(paladin) -- what their PallyPower accepts
	end
	return paladin == me() or Roster:CanEditAnyRow(me())
end

-- A change to a PallyPower user's row goes to their addon, not our table.
local function editPallyPower(self, paladin, change)
	if not self:CanEdit(paladin) then
		PK:Print(L["only the group leader or an assistant can change a PallyPower user's Blessings, unless they allow it in PallyPower."])
		return false
	end
	if not PK.PallyPowerLink:Edit(paladin, change) then
		PK:Print(L["PallyPower has no way to send that."])
		return false
	end
	PK:Fire("PK_BLESSINGS_CHANGED")
	return true
end

-- Local edit of one cell (class = nil and aura given edits the Aura).
function M:SetAssignment(paladin, class, blessingKey, auraKey)
	if paladin ~= me() and self:IsPallyPower(paladin) then
		return editPallyPower(self, paladin, class and { class = class, key = blessingKey } or { aura = true, key = auraKey })
	end
	if not self:CanEdit(paladin) then
		PK:Print(L["in a raid, only the raid leader or an assistant can change another paladin's Blessings."])
		return false
	end
	local cur = assignments()[paladin] or self:Effective()[paladin] or { classes = {} }
	local row = { classes = {}, overrides = {}, aura = cur.aura, seq = (tonumber(cur.seq) or 0) + 1, ts = time() }
	for c, k in pairs(cur.classes or {}) do
		row.classes[c] = k
	end
	for target, k in pairs(cur.overrides or {}) do
		row.overrides[target] = k
	end
	if class then
		row.classes[class] = blessingKey
	else
		row.aura = auraKey
	end
	B.ApplyRow(assignments(), paladin, row, { sender = me(), senderIsLeader = Roster:CanEditAnyRow(me()) })
	Comm:Send(B.EncodeRow(paladin, assignments()[paladin]), "ROW:" .. paladin)
	PK:Fire("PK_BLESSINGS_CHANGED")
	return true
end

-- Sets (or with key = nil clears) a per-player exception on a paladin's row.
-- key: a blessing key, or B.NONE for "don't buff this player".
function M:SetOverride(paladin, target, key)
	if paladin ~= me() and self:IsPallyPower(paladin) then
		return editPallyPower(self, paladin, { target = target, key = key })
	end
	if not self:CanEdit(paladin) then
		PK:Print(L["in a raid, only the raid leader or an assistant can change another paladin's Blessings."])
		return false
	end
	local cur = assignments()[paladin] or self:Effective()[paladin] or { classes = {} }
	local row = { classes = {}, overrides = {}, aura = cur.aura, seq = (tonumber(cur.seq) or 0) + 1, ts = time() }
	local count = 0
	for c, k in pairs(cur.classes or {}) do
		row.classes[c] = k
	end
	for t, k in pairs(cur.overrides or {}) do
		row.overrides[t] = k
		count = count + 1
	end
	if key and not row.overrides[target] and count >= B.MAX_OVERRIDES then
		PK:Print(L["a paladin can have at most %d player exceptions."]:format(B.MAX_OVERRIDES))
		return false
	end
	row.overrides[target] = key
	B.ApplyRow(assignments(), paladin, row, { sender = me(), senderIsLeader = Roster:CanEditAnyRow(me()) })
	Comm:Send(B.EncodeRow(paladin, assignments()[paladin]), "ROW:" .. paladin)
	PK:Fire("PK_BLESSINGS_CHANGED")
	return true
end

-- Whole-group coverage from every paladin's assignments (out of combat data).
-- Overlaps ---------------------------------------------------------------------------------

-- Every class two paladins give the same Blessing (B.Overlaps).
function M:Overlaps()
	return B.Overlaps(self:Effective(), self:Paladins())
end

function M:QueueOverlapCheck()
	PK:Debounce("BlessingOverlap", 3, function()
		M:CheckOverlaps()
	end)
end

-- Warns once (chat + middle of the screen) when your row gives a class in
-- the group the same Blessing as another paladin's. Again only if it changes.
function M:CheckOverlaps()
	if not inGroup() or PK.Compat.InCombat() or settings().warnOverlap == false then
		if not inGroup() then
			self.overlapSeen = nil
		end
		return
	end
	local present = {}
	for _, m in ipairs(Roster.members) do
		if m.class then
			present[m.class] = true
		end
	end
	-- { [other paladin .. key] = { other, key, classes } }
	local groups, order = {}, {}
	for _, o in ipairs(self:Overlaps()) do
		local mine = false
		for _, id in ipairs(o.ids) do
			mine = mine or id == me()
		end
		if mine and present[o.class] then
			for _, id in ipairs(o.ids) do
				if id ~= me() then
					local k = id .. "|" .. o.key
					if not groups[k] then
						groups[k] = { other = id, key = o.key, classes = {} }
						order[#order + 1] = k
					end
					table.insert(groups[k].classes, className(o.class))
				end
			end
		end
	end
	table.sort(order)
	local lines = {}
	for _, k in ipairs(order) do
		local g = groups[k]
		lines[#lines + 1] = L["you and %s both give %s to: %s."]:format(self:NameOf(g.other), localName(g.key),
			table.concat(g.classes, ", "))
	end
	local seen = table.concat(lines, "\n")
	if seen == (self.overlapSeen or "") then
		return
	end
	self.overlapSeen = seen
	if seen == "" then
		return
	end
	log("overlap", { text = seen:sub(1, 200) })
	for _, line in ipairs(lines) do
		PK:Print(Theme.Color("alarm", L["Blessing overlap:"]) .. " " .. line)
	end
	PK:Print(L["Change yours in /ptk bless (red edges show the overlap)."])
	local notice = PK.Compat.Resolve("RaidNotice_AddMessage")
	local frame = _G.RaidWarningFrame
	if notice and frame then
		pcall(notice, frame, L["Blessing overlap with %s - see chat"]:format(self:NameOf(groups[order[1]].other)),
			{ r = 1, g = 0.5, b = 0.2 })
	end
end

function M:Coverage()
	local members = {}
	for _, m in ipairs(Roster.members) do
		members[#members + 1] = { name = m.name, class = m.class, guid = m.guid, buffs = m.buffs }
	end
	return B.Coverage(self:Effective(), self:Paladins(), members, GetTime())
end

-- "Stabby (Kings, Might), Frosty (Wisdom)" and "Priest, Mage".
function M:CoverageText()
	local gaps, uncovered = self:Coverage()
	local parts = {}
	for _, g in ipairs(gaps) do
		local names = {}
		for _, key in ipairs(g.missing) do
			names[#names + 1] = shortBlessing(key)
		end
		parts[#parts + 1] = g.name .. " (" .. table.concat(names, ", ") .. ")"
	end
	local classes = {}
	for class in pairs(uncovered) do
		classes[#classes + 1] = className(class)
	end
	table.sort(classes)
	return table.concat(parts, ", "), table.concat(classes, ", ")
end

-- Fills the grid from the auto-suggest layout. Rows you can't edit are left alone.
function M:ApplySuggestion()
	local list = {}
	for _, name in ipairs(self:Paladins()) do
		local blessings, auras = self:KnownFor(name)
		list[#list + 1] = { name = name, blessings = blessings, auras = auras }
	end
	local suggestion = B.Suggest(list, { tanks = self:Tanks() })
	local leader = Roster:CanEditAnyRow(me())
	local changed = 0
	for name, sug in pairs(suggestion) do
		if name == me() or (leader and not self:IsPallyPower(name)) then
			local cur = assignments()[name]
			local row = { classes = sug.classes, overrides = sug.overrides, aura = sug.aura,
				seq = (cur and tonumber(cur.seq) or 0) + 1, ts = time() }
			if B.ApplyRow(assignments(), name, row, { sender = me(), senderIsLeader = leader }) then
				Comm:Send(B.EncodeRow(name, assignments()[name]), "ROW:" .. name)
				changed = changed + 1
			end
		end
	end
	PK:Fire("PK_BLESSINGS_CHANGED")
	return changed
end

-- Posts the assignments to party/raid chat. Only ever called from a button click.
function M:Announce()
	local channel = Comm:Channel()
	if not channel then
		PK:Print(L["you're not in a group."])
		return
	end
	local send = PK.Compat.Resolve("C_ChatInfo.SendChatMessage") or _G.SendChatMessage
	if not send then
		return
	end
	local eff = self:Effective()
	for _, id in ipairs(self:Paladins()) do
		local row = eff[id]
		if row then
			local byBlessing = {}
			for _, class in ipairs(B.CLASSES) do
				local key = row.classes and row.classes[class]
				if key then
					byBlessing[key] = byBlessing[key] or {}
					table.insert(byBlessing[key], className(class))
				end
			end
			local parts = {}
			for _, key in ipairs(B.ASSIGNABLE) do
				if byBlessing[key] then
					parts[#parts + 1] = shortBlessing(key) .. ": " .. table.concat(byBlessing[key], ", ")
				end
			end
			local line = self:NameOf(id) .. " - " .. table.concat(parts, "; ")
				.. (row.aura and (" | " .. L["Aura"] .. ": " .. localName(row.aura)) or "")
			pcall(send, line:sub(1, 250), channel)
		end
	end
end

-- Sync ------------------------------------------------------------------------------------------

function M:SendHello(withRequest)
	local blessings, auras = self:KnownSets()
	Comm:Send(B.EncodeHello(PK.version, blessings, auras, me(), self:NameOf(me())), "HELLO")
	local mine = assignments()[me()]
	if mine then
		Comm:Send(B.EncodeRow(me(), mine), "ROW:" .. me())
	end
	if withRequest then
		Comm:Send(B.EncodeRequest(), "REQ")
	end
end

-- Can a message from this chat name come from the player with this GUID? Chat
-- and unit names may differ in form (first name only, a realm), so either may
-- be the start of the other. True while the roster doesn't know the GUID.
local function mayBeFrom(guid, sender)
	local m = Roster:Find(guid)
	if not m then
		return true
	end
	local a, b = m.name, sender:match("^([^%-]+)") or sender
	return a == b or a:sub(1, #b + 1) == b .. " " or b:sub(1, #a + 1) == a .. " "
end

-- sender: the short chat name; raw: the chat sender exactly as received
-- (the key HELLO ties to a GUID, so later ROWs from that sender are trusted).
function M:OnMessage(text, sender, raw)
	local msg = B.Decode(text)
	if not msg then
		return
	end
	raw = raw or sender
	if msg.type == "HELLO" then
		if not msg.guid then
			self.legacy[raw] = msg.version -- 0.6.0 or older: can't sync, show "update"
			PK:Fire("PK_BLESSINGS_CHANGED")
			return
		end
		if msg.guid == me() then
			return -- our own message
		end
		if not mayBeFrom(msg.guid, sender) then
			local rs = self.rowStats
			rs.rejected, rs.lastRejected = rs.rejected + 1, "HELLO with someone else's GUID (" .. tostring(raw) .. ")"
			return
		end
		local isNew = self.peers[msg.guid] == nil
		self.senders[raw] = msg.guid
		self.legacy[raw] = nil
		self.peers[msg.guid] = { name = msg.name or sender, version = msg.version, blessings = msg.blessings,
			auras = msg.auras, seen = time() }
		if isNew then
			self:SendHello(false) -- introduce ourselves back once
		end
		PK:Fire("PK_BLESSINGS_CHANGED")
	elseif msg.type == "ROW" then
		local from = self.senders[raw]
		if from == me() then
			return
		end
		local rs = self.rowStats
		if not from then
			-- Haven't been introduced yet: ask, and ignore this row until then.
			rs.rejected, rs.lastRejected = rs.rejected + 1, "sender not introduced (" .. tostring(raw) .. ")"
			Comm:Send(B.EncodeRequest(), "REQ")
			return
		end
		if not mayBeFrom(from, sender) then
			rs.rejected, rs.lastRejected = rs.rejected + 1, "row under someone else's GUID (" .. tostring(raw) .. ")"
			return
		end
		if not B.IsGUID(msg.paladin) then
			rs.rejected, rs.lastRejected = rs.rejected + 1, "old-format row (no GUID)"
			return
		end
		local ok, why = B.ApplyRow(assignments(), msg.paladin, msg,
			{ sender = from, senderIsLeader = Roster:CanEditAnyRow(from) })
		if ok then
			rs.accepted = rs.accepted + 1
			PK:Fire("PK_BLESSINGS_CHANGED")
		else
			rs.rejected, rs.lastRejected = rs.rejected + 1, tostring(why) .. " (row for " .. self:NameOf(msg.paladin) .. ")"
		end
	elseif msg.type == "REQ" then
		-- Introduce ourselves (so they can trust our rows), then send every
		-- row we authored for this group (our own, plus others' if we're the
		-- leader). A second later: they may have joined just now, and the
		-- roster scan has to see them first.
		self:SendHello(false)
		PK:Throttle("BlessingRows", 1, function()
			for id, row in pairs(assignments()) do
				if row.by == me() and Roster:Find(id) then
					Comm:Send(B.EncodeRow(id, row), "ROW:" .. id)
				end
			end
		end)
	end
end

-- Assignments saved before 0.6.1 were keyed by name; names aren't reliable
-- on Forever, so those rows are dropped (they re-sync or are re-suggested).
function M:PruneLegacyAssignments()
	if not B.IsGUID(me()) then
		return
	end
	local a = assignments()
	for id in pairs(a) do
		if not B.IsGUID(id) then
			a[id] = nil
		end
	end
end

-- Buff button ------------------------------------------------------------------------------------

-- Greater version of each Blessing ("BLESSING_KINGS" -> "GREATER_KINGS").
local GREATER_OF = {}
for greater, normal in pairs(B.GREATER) do
	GREATER_OF[normal] = greater
end

-- With "Greater Blessings in groups" on, in a party or raid the button casts
-- the Greater version (it covers the whole class) when you know it. With
-- "greaterSolo" as well, also on yourself outside a group.
function M:UseGreater()
	return settings().useGreater == true and (settings().greaterSolo == true or inGroup())
end

-- single: the normal version, even with Greater Blessings on.
local function blessingSpell(key, single)
	if not single and M:UseGreater() then
		local g = GREATER_OF[key] and PK.SpellRegistry:Get(GREATER_OF[key])
		if g and g.known then
			return g.name, g.icon
		end
	end
	local r = PK.SpellRegistry:Get(key)
	if r and r.known then
		return r.name, r.icon
	end
	return nil
end

-- How long the Blessing you just cast lasts.
local function blessingLength(key, greater)
	local r = PK.SpellRegistry:Get(greater and GREATER_OF[key] or key)
	local known = PK.db and PK.db.blessingLengths
	return known and r and known[r.name] or BLESSING_DURATION
end

-- "N need it". While the game hides buffs it only knows your own casts.
local function countLabel(needing, hidden)
	if needing == 0 then
		return ""
	elseif hidden then
		return Theme.Color("dim", L["%d not blessed by you"]:format(needing))
	end
	return Theme.Color("gold", (needing == 1 and L["%d needs it"] or L["%d need it"]):format(needing))
end

local function anyHidden(members)
	for _, m in ipairs(members) do
		if m.hidden then
			return true
		end
	end
	return false
end

-- The real Blessing on the next target, drawn by the game (PvP matches).
local function watchRealBuff(n)
	local realBuff = M.realBuff
	if not realBuff then
		return false
	end
	if n and n.hidden and n.unit and realBuff.slots[n.key] then
		local ok = realBuff:Watch(n.unit, n.key, n.name)
		if not ok and not M.watchFailed then
			M.watchFailed = true
			log("realBuffRefused", { err = PK.GameAuras.failure })
		end
		return ok
	end
	realBuff:Watch(nil, nil)
	return false
end

function M:SetUseGreater(on)
	settings().useGreater = on and true or false
	PK:Fire("PK_SETTINGS_CHANGED")
	local known = false
	for greater in pairs(B.GREATER) do
		known = known or PK.SpellRegistry:IsKnown(greater)
	end
	if on and not known then
		PK:Print(L["Greater Blessings on, but you don't know any yet; the button keeps using normal Blessings."])
	end
end

-- Picks the next target out of combat and sets the secure attributes.
function M:UpdateButton()
	if not button then
		return
	end
	PK.CombatQueue:Run("BlessingButton", function()
		local shouldShow = M.enabled and (inGroup() or settings().showWhenSolo)
		if not shouldShow then
			button:Hide()
			watchRealBuff(nil)
			return
		end
		button:Show()
		local eff = M:Effective()
		local members = M:Members(eff)
		local now = GetTime()
		local refreshSec = (PK.profile.blessing.refreshMinutes or 5) * 60
		local target, key, left, reason = B.PickTarget(eff, me(), members, now, refreshSec,
			settings().refreshLowest)
		local needing, names = B.CountNeeding(eff, me(), members, now, refreshSec)
		M.missingNames = names
		M.needingCount = needing
		if needing == 0 then
			M:SetPulse(false)
		end
		M.next = target and { unit = target.unit, name = target.name, class = target.class, key = key, left = left, reason = reason,
			hidden = target.hidden }
		M:SetQueue(B.BuildQueue(eff, me(), members, now, refreshSec, settings().refreshLowest, QUEUE_MAX))
		if target then
			local spell, icon = blessingSpell(key, target.single)
			button:SetAttribute("type", "spell")
			button:SetAttribute("spell", spell)
			button:SetAttribute("unit", target.unit)
			button.icon:SetTexture(icon or Theme.ICON_BLESSING)
			button.icon:SetDesaturated(false)
		else
			button:SetAttribute("type", nil)
			button:SetAttribute("spell", nil)
			button:SetAttribute("unit", nil)
			button.icon:SetTexture(Theme.ICON_BLESSING)
			button.icon:SetDesaturated(true)
		end
		M:UpdateButtonText()
		countText:SetText(countLabel(needing, anyHidden(members)))
	end)
end

-- Hands the button its combat queue (out of combat only: these are secure
-- attributes). The secure script reads nlpt-unitN / nlpt-spellN.
function M:SetQueue(queue)
	self.queue = queue
	if not button or PK.Compat.InCombat() then
		return
	end
	local count = 0
	for i, e in ipairs(queue) do
		local spell = blessingSpell(e.key, e.member.single)
		if spell then
			count = i
			button:SetAttribute("nlpt-unit" .. i, e.member.unit)
			button:SetAttribute("nlpt-spell" .. i, spell)
		end
	end
	button:SetAttribute("nlpt-count", count)
	button:SetAttribute("nlpt-index", 1)
	button:SetAttribute("nlpt-cycle", settings().combatCycle ~= false)
end

-- The queue entry the next press will cast on in combat (nil once the queue
-- is used up), or false when the button isn't cycling.
function M:CombatNext()
	if not (self.cycling and button and settings().combatCycle ~= false) then
		return false
	end
	local i = tonumber(button:GetAttribute("nlpt-index")) or 1
	return self.queue[i]
end

-- The Blessing to give a roster member: the assigned one or, when another
-- paladin already gave them that (yours would replace it), the next best you
-- know that nobody else gave or is assigned to give. nil: leave them alone.
-- Second return: true when the assigned one was taken.
function M:KeyFor(m, eff)
	local key = B.AssignedFor(eff, me(), m.class, m.guid)
	if not (key and settings().backupBlessing and m.taken and m.taken[key]) then
		return key, false
	end
	local taken = {}
	for k in pairs(m.taken) do
		taken[k] = true
	end
	for _, id in ipairs(self:Paladins()) do
		local theirs = id ~= me() and B.AssignedFor(eff, id, m.class, m.guid)
		if theirs then
			taken[theirs] = true
		end
	end
	return B.Backup(m.class, taken, (self:KnownSets()), m.role == "TANK", PK.profile.blessing.backupOrder), true
end

-- Group members you could Bless, with range/usability for the buff button.
function M:Members(eff)
	local members, keys, split = {}, {}, {}
	for i, m in ipairs(Roster.members) do
		local key, taken = self:KeyFor(m, eff)
		keys[i] = key or false
		-- A Greater Blessing would land on them too: single ones for this class.
		split[m.class] = split[m.class] or taken
	end
	for i, m in ipairs(Roster.members) do
		local key = keys[i]
		local spell = key and blessingSpell(key, split[m.class])
		if spell then
			members[#members + 1] = {
				unit = m.unit, name = m.name, class = m.class, guid = m.guid, key = key, single = split[m.class],
				-- guess: battlegrounds only (what you cast there yourself)
				buffs = m.buffs or m.guess, hidden = m.buffs == nil and m.guess ~= nil, triedAt = m.triedAt,
				usable = m.usable and Roster:InRange(spell, m.unit) ~= false,
			}
		end
	end
	return members
end

-- A gold pulse around the buff button (texture animation only, so it is safe
-- on a secure button at any time). Stops by itself after 20 seconds.
function M:SetPulse(on)
	if not button or not button.glow then
		return
	end
	local pulse = button.pulse -- nil if animations are unavailable: steady glow
	if on then
		button.glow:Show()
		if pulse and not pulse:IsPlaying() then
			pulse:Play()
		end
		C_Timer.After(20, function()
			M:SetPulse(false)
		end)
	else
		if pulse then
			pulse:Stop()
		end
		button.glow:Hide()
	end
end

local function formatLeft(sec)
	if not sec or sec == math.huge then
		return ""
	elseif sec >= 60 then
		return math.floor(sec / 60 + 0.5) .. "m"
	end
	return math.floor(sec) .. "s"
end

local function classColor(class, text)
	local c = _G.RAID_CLASS_COLORS and _G.RAID_CLASS_COLORS[class]
	if c and c.colorStr then
		return "|c" .. c.colorStr .. text .. "|r"
	end
	return Theme.Color("light", text)
end

-- Name (class-colored) with a class icon, and what the next press does.
-- Safe in combat: only font strings and a plain texture change.
function M:UpdateButtonText()
	if not targetText then
		return
	end
	local n = self.next
	if PK.Compat.InCombat() then
		local q = self:CombatNext()
		if q ~= false then
			n = q and { unit = q.member.unit, name = q.member.name, class = q.member.class, key = q.key, left = q.left, reason = q.reason,
				hidden = q.member.hidden }
		end
	end
	local drawn = watchRealBuff(n)
	if not n then
		classIcon:Hide()
		targetText:SetText(Theme.Color("dim", PK.Compat.InCombat() and self.cycling and L["Queue done"] or L["All blessed"]))
		return
	end
	if Theme.SetClassIcon(classIcon, n.class) then
		classIcon:Show()
	else
		classIcon:Hide()
	end
	local status
	if drawn then
		status = "" -- the game shows the real Blessing and its time instead
	elseif n.reason == "missing" and n.hidden then
		status = Theme.Color("dim", L["not by you yet"])
	elseif n.reason == "missing" then
		status = Theme.Color("alarm", L["missing"])
	elseif n.reason == "expiring" then
		status = Theme.Color("gold", L["%s left"]:format(formatLeft(n.left)))
	else
		status = Theme.Color("dim", L["refresh (%s)"]:format(formatLeft(n.left)))
	end
	targetText:SetText(classColor(n.class, n.name) .. (status ~= "" and " " .. status or ""))
end

-- Runs inside the button (restricted secure code) before each click. In
-- combat it points the click at the next queue entry whose unit still
-- exists and advances; when the queue is used up the click does nothing.
-- It can't tell whether a cast went off, so a failed press still moves on.
M.CYCLE_SNIPPET = [[
	if not PlayerInCombat() or not self:GetAttribute("nlpt-cycle") then
		return
	end
	local count = self:GetAttribute("nlpt-count") or 0
	local i = self:GetAttribute("nlpt-index") or 1
	while i <= count do
		local unit = self:GetAttribute("nlpt-unit" .. i)
		if unit and UnitExists(unit) then
			self:SetAttribute("unit", unit)
			self:SetAttribute("spell", self:GetAttribute("nlpt-spell" .. i))
			self:SetAttribute("type", "spell")
			self:SetAttribute("nlpt-index", i + 1)
			return
		end
		i = i + 1
	end
	self:SetAttribute("nlpt-index", i)
	return false
]]

local function installCycling(anchor)
	local ok, err = pcall(function()
		local header = CreateFrame("Frame", nil, anchor, "SecureHandlerBaseTemplate")
		if not (header and header.WrapScript) then
			error("SecureHandlerBaseTemplate has no WrapScript")
		end
		header:WrapScript(button, "OnClick", M.CYCLE_SNIPPET)
	end)
	M.cycling = ok
	log("cycleSetup", { ok = ok, err = not ok and tostring(err) or nil })
end

local function buildButton()
	PK.Frames:SetProtected("BlessingManager")
	local anchor = PK.Frames:GetAnchor("BlessingManager")
	local size = settings().buttonSize or 40
	anchor:SetSize(math.max(160, size + 120), size)

	button = CreateFrame("Button", BUTTON_NAME, anchor, "SecureActionButtonTemplate")
	button:SetSize(size, size)
	button:SetPoint("LEFT", anchor, "LEFT", 0, 0)
	-- One press = one cast: fire on key down or key up, never both.
	local down = false
	if C_CVar and C_CVar.GetCVarBool then
		local ok, v = pcall(C_CVar.GetCVarBool, "ActionButtonUseKeyDown")
		down = ok and v == true
	end
	button:RegisterForClicks(down and "AnyDown" or "AnyUp")
	installCycling(anchor)
	button:SetScript("PostClick", function(self)
		M:OnPress(self:GetAttribute("unit"))
	end)
	button.icon = button:CreateTexture(nil, "ARTWORK")
	button.icon:SetAllPoints()
	button.icon:SetTexture(Theme.ICON_BLESSING)
	-- Shared icon trim with the 1 px black inset border (built out of
	-- combat: this runs through the CombatQueue).
	Theme.StyleIcon(button.icon)
	local hl = button:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	local ar, ag2, ab = Theme.RGBA("accent")
	hl:SetColorTexture(ar, ag2, ab, 0.25)
	button.glow = button:CreateTexture(nil, "OVERLAY")
	button.glow:SetPoint("TOPLEFT", -4, 4)
	button.glow:SetPoint("BOTTOMRIGHT", 4, -4)
	local gr, gg, gb = Theme.RGBA("holy")
	button.glow:SetColorTexture(gr, gg, gb, 0.45)
	button.glow:SetBlendMode("ADD")
	button.glow:Hide()
	local ag = button.glow.CreateAnimationGroup and button.glow:CreateAnimationGroup()
	if ag then
		ag:SetLooping("BOUNCE")
		local a = ag:CreateAnimation("Alpha")
		a:SetFromAlpha(1)
		a:SetToAlpha(0.1)
		a:SetDuration(0.6)
		button.pulse = ag
	end

	classIcon = anchor:CreateTexture(nil, "ARTWORK")
	classIcon:SetSize(16, 16)
	classIcon:SetPoint("TOPLEFT", button, "TOPRIGHT", 8, -1)
	classIcon:Hide()
	targetText = PK.Theme.Text(anchor, "", nil, "text")
	targetText:SetPoint("LEFT", classIcon, "RIGHT", 4, 0)
	countText = PK.Theme.Text(anchor, "", "small", "gold")
	countText:SetPoint("TOPLEFT", targetText, "BOTTOMLEFT", 0, -3)

	button:SetScript("OnEnter", function(self)
		if not GameTooltip then
			return
		end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(Theme.Color("gold", L["Buff next missing Blessing"]))
		local n = M.next
		if n then
			GameTooltip:AddLine(L["Next press: %s on %s"]:format(n.key and localName(n.key) or L["Blessing"], n.name)
				.. " (" .. (n.reason == "missing" and (n.hidden and L["not by you yet"] or L["missing"]) or L["%s left"]:format(formatLeft(n.left))) .. ")",
				1, 1, 1, true)
		else
			local r, g, b = Theme.RGBA("text")
			GameTooltip:AddLine(L["Nobody needs your Blessing right now."], r, g, b, true)
		end
		GameTooltip:AddLine(settings().refreshLowest
			and L["One press = one cast. Missing Blessings come first, then ones about to run out, then the lowest timer."]
			or L["One press = one cast. Missing Blessings come first, then ones about to run out."], 0.7, 0.7, 0.7, true)
		if M.next and M.next.hidden then
			local r, g, b = Theme.RGBA("holy")
			GameTooltip:AddLine(L["Battleground: the game hides everyone's buffs, so this goes by your own casts."], r, g, b, true)
		end
		if M.missingNames and #M.missingNames > 0 then
			local r, g, b = Theme.RGBA("accentLight")
			GameTooltip:AddLine(L["Need it: %s"]:format(table.concat(M.missingNames, ", ")), r, g, b, true)
		end
		if inGroup() and not PK.Compat.InCombat() then
			local gaps, uncovered = M:CoverageText()
			if gaps ~= "" then
				local r, g, b = Theme.RGBA("holy")
				GameTooltip:AddLine(L["Group missing (any paladin): %s"]:format(gaps), r, g, b, true)
			end
			if uncovered ~= "" then
				local r, g, b = Theme.RGBA("danger")
				GameTooltip:AddLine(L["No Blessings assigned for: %s"]:format(uncovered), r, g, b, true)
			end
		end
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", function()
		if GameTooltip then
			GameTooltip:Hide()
		end
	end)

	-- Small plain button that opens the assignment grid.
	gridButton = CreateFrame("Button", nil, anchor)
	gridButton:SetSize(16, 16)
	gridButton:SetPoint("BOTTOMLEFT", button, "BOTTOMRIGHT", 8, 1)
	local gi = gridButton:CreateTexture(nil, "ARTWORK")
	gi:SetAllPoints()
	gi:SetTexture(Theme.ICON_GRID)
	Theme.StyleIcon(gi)
	local ghl = gridButton:CreateTexture(nil, "HIGHLIGHT")
	ghl:SetAllPoints()
	local hr, hg, hb = Theme.RGBA("accent")
	ghl:SetColorTexture(hr, hg, hb, 0.3)
	gridButton:SetScript("OnClick", function()
		if PK.BlessingGrid then
			PK.BlessingGrid:Toggle()
		end
	end)
	gridButton:SetScript("OnEnter", function(self)
		if GameTooltip then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:AddLine(Theme.Color("gold", L["Blessing assignments"]))
			GameTooltip:AddLine(L["Open the assignment grid (/ptk bless)."], Theme.RGBA("text"))
			GameTooltip:Show()
		end
	end)
	gridButton:SetScript("OnLeave", function()
		if GameTooltip then
			GameTooltip:Hide()
		end
	end)
	countText:ClearAllPoints()
	countText:SetPoint("LEFT", gridButton, "RIGHT", 4, 0)

	-- New slots can be dressed even while buffs are hidden (a /reload during a
	-- match); if that's refused, once more when they are readable.
	local function buildRealBuff()
		local slots = {}
		for _, key in ipairs(B.ASSIGNABLE) do
			slots[#slots + 1] = { key = key, ids = key, kind = "time", size = 16, rightOf = targetText }
		end
		local realBuff = PK.GameAuras:Create(anchor, 3, slots)
		M.realBuff = realBuff
		log("realBuff", { ok = realBuff ~= nil, err = not realBuff and PK.GameAuras.failure or nil })
		if realBuff then
			realBuff:Watch(nil, nil)
			M:UpdateButtonText()
		end
		return realBuff ~= nil
	end
	if not buildRealBuff() and not PK.GameAuras:IsOpen() then
		PK.GameAuras:WhenOpen("blessingButton", buildRealBuff)
	end
end

-- Casts in combat ---------------------------------------------------------------------------------

-- Registry key for one of your hour-long Blessing spell IDs (the ones the
-- grid assigns), or nil. Protection, Freedom and Sacrifice are short
-- emergency spells, not Blessings to keep up.
local HOUR_LONG = {}
for _, key in ipairs(B.ASSIGNABLE) do
	HOUR_LONG[key] = true
end
-- Second return: true for a Greater Blessing (covers the target's class).
function M.BlessingKeyFor(spellID)
	for key, r in pairs(PK.SpellRegistry.byKey) do
		if (r.category == "blessing" or r.category == "greaterBlessing")
			and (r.spellID == spellID or (r.ids and r.ids[spellID])) then
			local k = B.GREATER[key] or key
			if HOUR_LONG[k] then
				return k, B.GREATER[key] ~= nil
			end
			return nil
		end
	end
	return nil
end

-- The roster member a cast target name refers to (Forever cast targets can
-- be just the first part of a two-part name).
local function memberByName(name)
	if not name then
		return nil
	end
	for _, m in ipairs(Roster.members) do
		if m.name == name or (m.name and m.name:sub(1, #name + 1) == name .. " ") then
			return m
		end
	end
	return nil
end

-- Battlegrounds: remember who the press was for. If no cast follows within
-- two seconds (line of sight, range), the next person gets a turn.
function M:OnPress(unit)
	local m = unit and PK.Compat.InPvPMatch() and Roster:FindUnit(unit)
	if not m then
		return
	end
	-- mashing on the same person keeps the first press's two seconds
	if self.press and (self.press.member.guid or self.press.member.name) == (m.guid or m.name) then
		return
	end
	local press = { member = m }
	self.press = press
	C_Timer.After(2, function()
		if M.press == press then
			M.press = nil
			-- the roster may have been rescanned meanwhile
			Roster:NoteTried(Roster:Find(m.guid or m.name) or m)
			log("pressNoCast", { target = m.name, unit = unit })
			M:UpdateButton()
		end
	end)
end

-- The battleground version of OnBlessingCast: buffs stay hidden, so the cast
-- itself is the only record.
function M:OnBattlegroundCast(key, target, greater)
	local press = self.press
	self.press = nil
	local m = memberByName(target and target:match("^([^%-]+)")) or (press and press.member)
	log("pvpCast", { key = key, target = target, matched = m and m.name or nil })
	if not m then
		return
	end
	for _, other in ipairs(Roster.members) do
		if (other.guid or other.name) == (m.guid or m.name) or (greater and other.class == m.class) then
			Roster:NoteGiven(other, key, GetTime() + blessingLength(key, greater))
		end
	end
	if PK.Compat.InCombat() then
		self:RefreshCombatText()
	else
		self:UpdateButton()
	end
end

-- One of your Blessings landed. In combat the group's buffs can't be read,
-- so assume it's on them for the full hour until the next scan says.
function M:OnBlessingCast(key, target, greater)
	if PK.Compat.InPvPMatch() then
		self:OnBattlegroundCast(key, target, greater)
		return
	end
	local m = memberByName(target)
	for _, other in ipairs(m and Roster.members or {}) do
		if other == m or (greater and other.class == m.class) then
			Roster:NoteCast(other, key)
		end
	end
	if not PK.Compat.InCombat() then
		return -- out of combat the next scan reads the real buff
	end
	local q = button and tonumber(button:GetAttribute("nlpt-index"))
	log("cast", { key = key, target = target, matched = m and m.name or nil,
		queueIndex = q, queueSize = #self.queue, cycling = self.cycling,
		buttonUnit = button and button:GetAttribute("unit") or nil })
	if not m then
		return
	end
	-- A Greater Blessing lands on everyone of the target's class.
	for _, other in ipairs(greater and Roster.members or { m }) do
		if other == m or other.class == m.class then
			other.buffs = other.buffs or {}
			other.buffs[key] = GetTime() + blessingLength(key, greater)
			other.assumed = other.assumed or {}
			other.assumed[key] = true
			self.assumed[#self.assumed + 1] = { guid = other.guid, name = other.name, key = key, at = GetTime() }
		end
	end
	self:RefreshCombatText()
end

-- Count and next-target text in combat (no secure changes).
function M:RefreshCombatText()
	if not countText then
		return
	end
	local eff = self:Effective()
	local refreshSec = (PK.profile.blessing.refreshMinutes or 5) * 60
	local members = self:Members(eff)
	local needing, names = B.CountNeeding(eff, me(), members, GetTime(), refreshSec)
	self.missingNames = names
	self.needingCount = needing
	self:UpdateButtonText()
	countText:SetText(countLabel(needing, anyHidden(members)))
end

-- After combat, the first scan checks every assumed Blessing against the
-- real buffs (logged), then forgets them.
function M:CheckAssumed()
	if #self.assumed == 0 then
		return
	end
	local confirmed, wrong = 0, 0
	for _, a in ipairs(self.assumed) do
		local m = (a.guid and Roster:Find(a.guid)) or Roster:Find(a.name)
		local seen
		if m and m.buffs then
			seen = m.buffs[a.key] ~= nil
		end
		if seen then
			confirmed = confirmed + 1
		elseif seen == false then
			wrong = wrong + 1
		end
		log("assumeCheck", { target = a.name, key = a.key, seen = seen,
			unreadable = (m == nil or m.buffs == nil) or nil })
	end
	log("assumeSummary", { assumed = #self.assumed, confirmed = confirmed, missing = wrong })
	self.assumed = {}
end

-- Lifecycle ----------------------------------------------------------------------------------------

function M:OnEnable()
	if not button then
		PK.CombatQueue:Run("BlessingButtonBuild", function()
			buildButton()
			M:UpdateButton()
		end)
	end
	local function update()
		M:UpdateButton()
		M:QueueOverlapCheck()
	end
	PK:On("PK_ROSTER_UPDATED", self, function()
		-- Once per match: what the game lets us read (checked from disk).
		local pvp = PK.Compat.InPvPMatch()
		if pvp and not M.pvpLogged and #Roster.members > 1 then
			M.pvpLogged = true
			local hidden = 0
			for _, m in ipairs(Roster.members) do
				hidden = hidden + (m.guess and 1 or 0)
			end
			log("pvpScan", { members = #Roster.members, hidden = hidden, secret = PK.Compat.AurasAreSecret(),
				err = hidden > 0 and tostring(Roster.lastReadError):sub(1, 120) or nil })
		elseif not pvp then
			M.pvpLogged = nil
		end
		local grouped = inGroup()
		if grouped and not wasInGroup then
			M:SendHello(true)
		end
		wasInGroup = grouped
		if not PK.Compat.InCombat() then
			M:CheckAssumed()
		end
		update()
		-- First rescan after a fight: flag anyone who newly needs a Blessing
		-- (died, was dispelled, or it ran out mid-fight).
		if awaitingPostCombat and not PK.Compat.InCombat() then
			awaitingPostCombat = false
			local now = M.needingCount or 0
			if settings().postCombatAlert and now > preCombatNeeding and not PK.Compat.InPvPMatch() then
				M:SetPulse(true)
				PK:Print(PK.Theme.Color("gold", L["After combat:"] .. " ")
					.. L["%d need your Blessing: %s"]:format(now, table.concat(M.missingNames or {}, ", ")))
				PK.Sounds:Play("rebuff")
			end
		end
	end)
	PK:RegisterEvent("PLAYER_REGEN_DISABLED", self, function()
		preCombatNeeding = M.needingCount or 0
		awaitingPostCombat = false
		M.assumed = {}
		M:RefreshCombatText()
	end)
	PK:RegisterEvent("PLAYER_REGEN_ENABLED", self, function()
		awaitingPostCombat = true
	end)
	PK:RegisterEvent("READY_CHECK", self, function()
		M:PrintReport(L["Ready check"])
	end)
	PK:RegisterEvent("UNIT_SPELLCAST_SENT", self, function(_, _, unit, target, _, spellID)
		if PK.Compat.IsSecret(unit) or unit ~= "player" then
			return
		end
		local id = PK.Secrets.SafeNumber(spellID)
		if id and M.BlessingKeyFor(id) then
			pendingCast = { target = PK.Secrets.SafeString(target), at = GetTime() }
		end
	end)
	PK:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED", self, function(_, _, unit, _, spellID)
		if PK.Compat.IsSecret(unit) or unit ~= "player" then
			return
		end
		local id = PK.Secrets.SafeNumber(spellID)
		local key, greater
		if id then
			key, greater = M.BlessingKeyFor(id)
		end
		if not key then
			return
		end
		local target = pendingCast and GetTime() - pendingCast.at < 10 and pendingCast.target or nil
		pendingCast = nil
		M:OnBlessingCast(key, target, greater)
	end)
	PK:On("PK_BLESSINGS_CHANGED", self, update)
	PK:On("PK_SPELLS_UPDATED", self, update)
	PK:On("PK_SETTINGS_CHANGED", self, update)
	PK:On("PK_PROFILE_CHANGED", self, update)
	PK:On("PK_COMM_MESSAGE", self, function(_, _, text, sender, raw)
		M:OnMessage(text, sender, raw)
	end)
	self:PruneLegacyAssignments()
	wasInGroup = inGroup()
	if wasInGroup then
		self:SendHello(true)
	end
	update()
end

function M:OnDisable()
	for _, msg in ipairs({ "PK_ROSTER_UPDATED", "PK_BLESSINGS_CHANGED", "PK_SPELLS_UPDATED",
		"PK_SETTINGS_CHANGED", "PK_PROFILE_CHANGED", "PK_COMM_MESSAGE" }) do
		PK:Off(msg, self)
	end
	for _, ev in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "READY_CHECK",
		"UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_SUCCEEDED" }) do
		PK:UnregisterEvent(ev, self)
	end
	awaitingPostCombat = false
	self:SetPulse(false)
	if button then
		PK.CombatQueue:Run("BlessingButton", function()
			button:Hide()
		end)
	end
	if PK.BlessingGrid then
		PK.BlessingGrid:Hide()
	end
end

function M:OnSpecChanged()
	self:UpdateButton()
end

-- Prints who is missing your Blessing and whose runs out soon.
function M:PrintReport(reason)
	if PK.Compat.InCombat() then
		PK:Print(L["group buffs can't be read in combat; try again after the fight."])
		return
	end
	Roster:Scan()
	local mine = Roster:FindUnit("player") or Roster.members[1]
	if mine and mine.guess then
		PK:Print(L["Battleground: the game hides everyone's buffs, so this goes by your own casts."])
		return
	end
	local minutes = settings().prepullMinutes or 10
	local missing, expiring = B.Report(self:Effective(), me(), self:Members(self:Effective()), GetTime(), minutes * 60)
	local label = Theme.Color("gold", (reason or L["Blessings"]) .. ": ")
	if inGroup() then
		local gaps, uncovered = self:CoverageText()
		if gaps ~= "" then
			PK:Print(label .. L["group missing (any paladin): %s"]:format(gaps))
		end
		if uncovered ~= "" then
			PK:Print(label .. L["no Blessings assigned for %s"]:format(uncovered))
		end
	end
	if #missing == 0 and #expiring == 0 then
		PK:Print(label .. L["all your Blessings last more than %d minutes."]:format(minutes))
		return
	end
	if #missing > 0 then
		PK:Print(label .. Theme.Color("alarm", L["missing"]) .. " " .. L["on %s"]:format(table.concat(missing, ", ")))
	end
	if #expiring > 0 then
		local parts = {}
		for _, e in ipairs(expiring) do
			parts[#parts + 1] = e.name .. " (" .. formatLeft(e.left) .. ")"
		end
		PK:Print(label .. L["running out within %dm on %s"]:format(minutes, table.concat(parts, ", ")))
	end
end

-- Shows what the sync is doing and re-announces you to the group.
function M:PrintSyncStatus()
	local s = Comm.stats
	local channel = Comm:Channel()
	local can, why = Comm:CanSend()
	PK:Print(Theme.Color("gold", L["Sync:"] .. " ") .. L["you are %s, channel %s, sending %s"]:format(self:NameOf(me()),
		tostring(channel or L["none (not in a group)"]), can and L["allowed"] or L["blocked: %s"]:format(L[tostring(why)])))
	PK:Print(string.format("sent %d (last %s, result %s), received %d (last from %s), own echoes %d, ignored %d%s",
		s.sent, tostring(s.lastSent or "-"), tostring(s.lastResult or "-"), s.received, tostring(s.lastFromRaw or "-"),
		s.echoes, s.ignored, s.lastIgnored and (" (" .. s.lastIgnored .. ")") or ""))
	local rs = self.rowStats
	PK:Print(string.format("rows received: %d accepted, %d rejected%s", rs.accepted, rs.rejected,
		rs.lastRejected and (" (last: " .. rs.lastRejected .. ")") or ""))
	local heard = {}
	for id, peer in pairs(self.peers) do
		heard[#heard + 1] = self:NameOf(id) .. " (v" .. tostring(peer.version) .. ")"
	end
	table.sort(heard)
	PK:Print(L["paladins heard from: %s"]:format(#heard > 0 and table.concat(heard, ", ") or L["none yet"]))
	local old = {}
	for sender, version in pairs(self.legacy) do
		old[#old + 1] = sender .. " (v" .. tostring(version) .. ")"
	end
	if #old > 0 then
		table.sort(old)
		PK:Print(Theme.Color("alarm", L["need to update the addon to sync:"] .. " ") .. table.concat(old, ", "))
	end
	local group = {}
	for _, p in ipairs(Roster.paladins) do
		if (p.guid or p.name) ~= me() then
			group[#group + 1] = p.name
		end
	end
	if #group > 0 then
		PK:Print(L["paladins in your group: %s"]:format(table.concat(group, ", ")))
	end
	local pps, pp = PK.PallyPowerLink.stats, {}
	for id in pairs(PK.PallyPowerLink:Rows()) do
		pp[#pp + 1] = self:NameOf(id)
	end
	table.sort(pp)
	PK:Print(L["PallyPower users heard from: %s"]:format(#pp > 0 and table.concat(pp, ", ") or L["none yet"])
		.. string.format(" (%d received, %d applied, %d requests, %d edits sent)", pps.received, pps.applied, pps.requests, pps.edits))
	if channel then
		self:SendHello(true)
		PK:Print(L["re-announced you to the group; run /ptk sync again in a few seconds."])
	end
end

PK:RegisterCommand("sync", function()
	M:PrintSyncStatus()
end, L["show Blessing sync status and re-announce yourself to the group"])

PK:RegisterCommand("buffs", function()
	M:PrintReport(L["Blessings"])
end, L["who is missing your Blessing, and whose runs out soon"])

PK:RegisterCommand("bless", function()
	if PK.BlessingGrid then
		PK.BlessingGrid:Toggle()
	end
end, L["open the Blessing assignment grid"])

-- Keybinding (Bindings.xml)
_G["BINDING_NAME_CLICK " .. BUTTON_NAME .. ":LeftButton"] = L["Buff next missing Blessing"]
BINDING_NAME_NLPT_TOGGLE_GRID = L["Open Blessing assignment grid"]
