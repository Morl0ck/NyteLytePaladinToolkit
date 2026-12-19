local _, PK = ...

-- Listens to paladins running PallyPower (PallyPower Forever, PP Forever,
-- Hand of Light). Their rows show in our grid read-only and count for
-- coverage and duplicate Auras. The only thing we ever send on their channel
-- is REQ ("send me your state"), and only when a paladin in the group isn't
-- running the Toolkit and hasn't been heard on it yet.
--
-- Rows are kept by name (PallyPower knows nobody's GUID) and matched to the
-- roster when asked for (PPL:Rows). A paladin who also runs the Toolkit is
-- always taken from the Toolkit's own sync instead.

local PP = PK.PallyPower
local Compat = PK.Compat
local PPL = { rows = {}, stats = { received = 0, applied = 0, ignored = 0, requests = 0 } }
PK.PallyPowerListen = PPL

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

-- Toolkit users are never taken from PallyPower.
local function runsToolkit(m)
	local bm = manager()
	return m.guid == Compat.UnitGUID("player") or (bm and m.guid and bm.peers[m.guid] ~= nil)
end

local function rowFor(name)
	name = PP.CleanName(name)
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
	if PP.CleanName(paladin) == PP.CleanName(sender) then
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
				r.overrides[PP.CleanName(e.target)] = e.key
				row = r
			end
			why = why or w
		end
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
	if Compat.InCombat() or not PK.Comm:Channel() or GetTime() - lastReq < REQ_EVERY then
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
	self.rows = {}
	lastReq = -math.huge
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
	PK:Debounce("PallyPowerReq", 5, function()
		PPL:MaybeRequest()
	end)
end)
