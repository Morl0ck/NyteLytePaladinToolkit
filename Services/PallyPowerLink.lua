local _, PK = ...

-- Talks with paladins running PallyPower (PallyPower Forever, PP Forever,
-- Hand of Light), in PallyPower's own message format.
--  * Listening: their rows show in our grid and count for coverage and
--    duplicate Auras.
--  * Talking: our own row goes out as SELF/ASELF/NASSIGN, so in their
--    PallyPower we look like any other PallyPower user. Only while a paladin
--    in the group isn't running the Toolkit, and only when it changed or
--    someone asks (REQ).
--  * Editing: changing their row in our grid sends ASSIGN/AASSIGN/NASSIGN,
--    allowed when we lead or assist, or they turned on free-assign. Nothing
--    is ever sent on its own for their rows; only when you click.
-- Everything goes through Comm's queue: never in combat or boss fights.
--
-- Rows are kept by name (PallyPower knows nobody's GUID) and matched to the
-- roster when asked for (PPL:Rows). A paladin who also runs the Toolkit is
-- always taken from the Toolkit's own sync instead.

local PP = PK.PallyPower
local Compat = PK.Compat
local B = PK.Blessings
local PPL = { rows = {}, sent = {}, myExceptions = {},
	stats = { received = 0, applied = 0, ignored = 0, requests = 0, edits = 0 } }
PK.PallyPowerLink = PPL

local LOG_MAX = 40
local REQ_EVERY = 30 -- seconds between requests
local lastReq = -math.huge

local function log(from, channel, text, result)
	local db = PK.db
	if not db then
		return
	end
	db.ppLog = db.ppLog or {}
	table.insert(db.ppLog, { t = time(), from = from, ch = channel, text = text:sub(1, 200), result = result })
	while #db.ppLog > LOG_MAX do
		table.remove(db.ppLog, 1)
	end
end

local function manager()
	return PK.modules.BlessingManager
end

-- The roster member a PallyPower name means: exact name first, else the only
-- member whose name starts with it (Forever chat names can be first names).
local function member(name)
	name = PP.CleanName(name)
	if not name then
		return nil
	end
	local found
	for _, m in ipairs(PK.Roster.members) do
		if m.name == name then
			return m
		elseif m.name and m.name:sub(1, #name + 1) == name .. " " then
			if found then
				return nil -- two people could be meant
			end
			found = m
		end
	end
	return found
end
PPL.Member = member

-- The name rows and exceptions are kept under: the member's full name, so a
-- first name alone doesn't start a second entry for the same person.
local function fullName(name)
	local m = member(name)
	return m and m.name or PP.CleanName(name)
end

-- Toolkit users are never taken from PallyPower.
local function runsToolkit(m)
	local bm = manager()
	return m.guid == Compat.UnitGUID("player") or (bm and m.guid and bm.peers[m.guid] ~= nil)
end

local function rowFor(name)
	name = fullName(name)
	local row = PPL.rows[name]
	if not row then
		row = { classes = {}, overrides = {} }
		PPL.rows[name] = row
	end
	row.at = time()
	return row
end

-- May `sender` change `paladin`'s row? Same rule PallyPower uses: your own,
-- or anyone's if you lead or assist.
local function allowed(sender, paladin)
	if fullName(paladin) == fullName(sender) then
		return true
	end
	local m = member(sender)
	return m ~= nil and PK.Roster:IsLeaderOrAssist(m.guid or m.name)
end

local function setClasses(row, classes)
	for class, key in pairs(classes or {}) do
		row.classes[class] = key or nil
	end
end

-- Applies one message from `sender`. Returns a short result for the log.
function PPL:Apply(sender, msg)
	local function target(paladin)
		if not allowed(sender, paladin) then
			return nil, "not allowed"
		end
		local m = member(paladin)
		if m and runsToolkit(m) then
			return nil, "Toolkit user"
		end
		return rowFor(paladin)
	end
	local row, why
	if msg.type == "SELF" then
		row, why = target(sender)
		if row then
			row.classes, row.blessings = {}, msg.blessings
			setClasses(row, msg.classes)
		end
	elseif msg.type == "ASELF" then
		row, why = target(sender)
		if row then
			row.auras, row.aura = msg.auras, msg.aura
		end
	elseif msg.type == "ASSIGN" then
		row, why = target(msg.paladin)
		if row then
			row.classes[msg.class] = msg.key
		end
	elseif msg.type == "PASSIGN" then
		row, why = target(msg.paladin)
		if row then
			row.classes = {}
			setClasses(row, msg.classes)
		end
	elseif msg.type == "MASSIGN" then
		row, why = target(msg.paladin)
		if row then
			for _, class in ipairs(PP.CLASSES) do
				row.classes[class] = msg.key
			end
		end
	elseif msg.type == "AASSIGN" then
		row, why = target(msg.paladin)
		if row then
			row.aura = msg.aura
		end
	elseif msg.type == "NASSIGN" then
		for _, e in ipairs(msg.entries) do
			local r, w = target(e.paladin)
			if r then
				r.overrides[fullName(e.target)] = e.key
				row = r
			end
			why = why or w
		end
	elseif msg.type == "FREEASSIGN" then
		row, why = target(sender)
		if row then
			row.freeAssign = msg.yes
		end
	elseif msg.type == "REQ" then
		PK:Debounce("PallyPowerAnswer", 1, function()
			PPL:SendState(true)
		end)
		return "answered"
	elseif msg.type == "CLEAR" then
		local m = member(sender)
		if m and PK.Roster:IsLeaderOrAssist(m.guid or m.name) then
			for _, r in pairs(self.rows) do
				r.classes, r.overrides = {}, {}
				if not msg.skipAuras then
					r.aura = nil
				end
			end
			row = true
		else
			why = "not allowed"
		end
	else
		return "ignored " .. msg.type
	end
	return row and "applied" or why
end

-- Rows of group members running PallyPower (and not the Toolkit), as
-- { [guid] = row } in the Toolkit's format, exceptions keyed by GUID.
function PPL:Rows()
	local out = {}
	for name, r in pairs(self.rows) do
		local m = member(name)
		if m and m.guid and m.class == "PALADIN" and not runsToolkit(m) then
			local row = { classes = {}, overrides = {}, aura = r.aura, pp = true }
			for class, key in pairs(r.classes) do
				row.classes[class] = key
			end
			for targetName, key in pairs(r.overrides) do
				local t = member(targetName)
				if t and t.guid and key then
					row.overrides[t.guid] = key
				end
			end
			out[m.guid] = row
			row.blessings, row.auras = r.blessings, r.auras
		end
	end
	return out
end

-- Asks for everyone's state when a paladin in the group isn't running the
-- Toolkit and hasn't been heard on PallyPower's channel (out of combat only,
-- through the same careful queue as our own messages).
function PPL:MaybeRequest()
	if not manager().enabled or Compat.InCombat() or not PK.Comm:Channel() or GetTime() - lastReq < REQ_EVERY then
		return
	end
	for _, m in ipairs(PK.Roster.paladins) do
		if not runsToolkit(m) and not self.rows[PP.CleanName(m.name) or ""] then
			lastReq = GetTime()
			self.stats.requests = self.stats.requests + 1
			PK.Comm:Send("REQ", "PP:REQ", PP.PREFIX)
			return
		end
	end
end

function PPL:Reset()
	self.rows, self.sent, self.myExceptions = {}, {}, {}
	lastReq = -math.huge
end

-- Talking ----------------------------------------------------------------------------------------

-- Is there a paladin in the group who isn't running the Toolkit?
local function otherPaladin()
	for _, m in ipairs(PK.Roster.paladins) do
		if not runsToolkit(m) then
			return true
		end
	end
	return false
end

local function rankOf(r)
	local n = 0
	if type(r.ids) == "table" then
		for _ in pairs(r.ids) do
			n = n + 1
		end
	end
	return math.max(n, 1)
end

-- What we know, with ranks: { key = rank } for Blessings and Auras.
function PPL:KnownRanks()
	local blessings, auras = {}, {}
	for key, r in pairs(PK.SpellRegistry.byKey or {}) do
		if r.known then
			if r.category == "blessing" then
				blessings[key] = math.max(blessings[key] or 0, rankOf(r))
			elseif r.category == "greaterBlessing" and B.GREATER[key] then
				blessings[B.GREATER[key]] = blessings[B.GREATER[key]] or 1
			elseif r.category == "aura" then
				auras[key] = rankOf(r)
			end
		end
	end
	return blessings, auras
end

local function send(key, text, force)
	if not force and PPL.sent[key] == text then
		return
	end
	PPL.sent[key] = text
	PK.Comm:Send(text, key, PP.PREFIX)
end

-- Sends our own row in PallyPower's format. force: answer a REQ (send even
-- if unchanged).
function PPL:SendState(force)
	local bm = manager()
	if not (bm and bm.enabled) or not PK.Comm:Channel() or not (force or otherPaladin()) then
		return
	end
	local id = Compat.UnitGUID("player")
	local row = id and bm:Effective()[id]
	if not row then
		return
	end
	local blessings, auras = self:KnownRanks()
	send("PP:SELF", PP.EncodeSelf(blessings, row.classes), force)
	send("PP:ASELF", PP.EncodeAuraSelf(auras, row.aura), force)
	-- Exceptions: send new or changed ones, clear ones we dropped. "Don't
	-- buff" has no PallyPower form, so it reads as no exception there.
	local now, list = {}, {}
	for guid, key in pairs(row.overrides or {}) do
		local t = PK.Roster:Find(guid)
		if t and t.name and t.class and key ~= B.NONE and PP.BlessingCode(key) then
			now[t.name] = { class = t.class, key = key }
		end
	end
	for name, e in pairs(now) do
		local was = self.myExceptions[name]
		if force or not was or was.key ~= e.key or was.class ~= e.class then
			list[#list + 1] = { class = e.class, target = name, key = e.key }
		end
	end
	for name, e in pairs(self.myExceptions) do
		if not now[name] then
			list[#list + 1] = { class = e.class, target = name }
		end
	end
	self.myExceptions = now
	table.sort(list, function(a, b)
		return a.target < b.target
	end)
	for _, text in ipairs(PP.EncodeExceptions(PK.Comm.PlayerName() or "", list)) do
		PK.Comm:Send(text, nil, PP.PREFIX)
	end
end

-- Editing their rows -------------------------------------------------------------------------

-- The PallyPower row (and the name it's kept under) for a group member's GUID.
local function rowOf(guid)
	for name, r in pairs(PPL.rows) do
		local m = member(name)
		if m and m.guid == guid then
			return name, r
		end
	end
	return nil
end

-- May we change this PallyPower user's row? Their addon only accepts it from
-- the leader or an assistant, or when they turned on free-assign.
function PPL:CanEdit(guid)
	if PK.Roster:IsLeaderOrAssist(Compat.UnitGUID("player")) then
		return true
	end
	local _, r = rowOf(guid)
	return r ~= nil and r.freeAssign == true
end

-- change: { class = CLASS, key = blessing } | { aura = true, key = aura }
--       | { target = guid, key = blessing or nil }
-- Returns false if PallyPower has no way to say it.
function PPL:Edit(guid, change)
	local name, r = rowOf(guid)
	if not r then
		return false
	end
	local text
	if change.target then
		local t = PK.Roster:Find(change.target)
		if not (t and t.name and t.class) then
			return false
		end
		local key = change.key ~= B.NONE and change.key or nil
		text = PP.EncodeExceptions(name, { { class = t.class, target = t.name, key = key } })[1]
		if text then
			r.overrides[t.name] = key
		end
	elseif change.aura then
		text = PP.EncodeAuraAssign(name, change.key)
		if text then
			r.aura = change.key
		end
	else
		text = PP.EncodeAssign(name, change.class, change.key)
		if text then
			r.classes[change.class] = change.key
		end
	end
	if not text then
		return false
	end
	self.stats.edits = self.stats.edits + 1
	PK.Comm:Send(text, nil, PP.PREFIX)
	log(PK.Comm.PlayerName() or "you", "out", text, "sent")
	return true
end

PK:On("PK_READY", PPL, function()
	local register = Compat.Resolve("C_ChatInfo.RegisterAddonMessagePrefix")
	if register then
		pcall(register, PP.PREFIX)
	end
end)

PK:RegisterEvent("CHAT_MSG_ADDON", PPL, function(_, _, prefix, text, channel, sender)
	if Compat.IsSecret(prefix) or prefix ~= PP.PREFIX then
		return
	end
	local s = PPL.stats
	if Compat.IsSecret(text) or Compat.IsSecret(sender) or type(text) ~= "string" or type(sender) ~= "string" then
		s.ignored = s.ignored + 1
		return
	end
	-- WHISPER: PallyPower answers our REQ that way unless we lead the group.
	if channel ~= "PARTY" and channel ~= "RAID" and channel ~= "INSTANCE_CHAT" and channel ~= "WHISPER" then
		s.ignored = s.ignored + 1
		return
	end
	local from = PK.Comm.ShortName(sender)
	local m = member(from)
	if not m or m.guid == Compat.UnitGUID("player") then
		s.ignored = s.ignored + 1 -- our own echo, or someone outside the group
		return
	end
	s.received = s.received + 1
	s.lastFrom = m.name
	local msg = PP.Parse(text)
	local result = msg and PPL:Apply(m.name, msg) or "unknown"
	if result == "applied" then
		s.applied = s.applied + 1
		PK:Fire("PK_BLESSINGS_CHANGED")
	end
	log(m.name, channel, text, result)
end)

PK:On("PK_ROSTER_UPDATED", PPL, function()
	if not (IsInGroup and IsInGroup()) then
		PPL:Reset()
		return
	end
	-- Give Toolkit users a moment to say hello first.
	PK:Throttle("PallyPowerReq", 5, function()
		PPL:MaybeRequest()
		PPL:SendState()
	end)
end)

local function stateChanged()
	PK:Debounce("PallyPowerState", 2, function()
		PPL:SendState()
	end)
end
PK:On("PK_BLESSINGS_CHANGED", PPL, stateChanged)
PK:On("PK_SPELLS_UPDATED", PPL, stateChanged)
