local _, PK = ...

-- The addon's look, now the shared Nyte UI style: every color, font, border
-- and button comes from NyteCore (PK.NC, set at startup through
-- NyteCoreReady). This file only adapts the Toolkit's older calls to the
-- NyteCore helpers, so callers keep working while the look matches the
-- other Nyte addons: flat dark chrome, 1 px pixel-snapped borders, the
-- purple suite accent, Friz 11 with a drop shadow. Gold is kept only as a
-- Paladin flavour color (Theme "holy": glows and max-stack highlights).
--
-- Everything here runs after NyteCore is ready (all UI is built at or after
-- PK_READY). Theme.Color also works before that, for early chat messages.

local Theme = {}
PK.Theme = Theme

Theme.ICON = "Interface\\Icons\\Spell_Holy_HolyBolt"
Theme.ICON_BLESSING = "Interface\\Icons\\Spell_Holy_FistOfJustice"
Theme.ICON_SEAL = "Interface\\Icons\\Spell_Holy_RighteousnessAura"
Theme.ICON_GRID = "Interface\\Icons\\Spell_Holy_GreaterBlessingofKings"

local function NC()
	return PK.NC
end

-- Toolkit color names -> NyteCore style tokens. "gold" used to be the
-- chrome accent; it now follows the suite accent. "holy" is the Paladin gold.
local TOKEN = {
	gold = "accent",
	light = "text",
	text = "text",
	dim = "textDim",
	alarm = "danger",
	ok = "ok",
	holy = "gold",
	accent = "accent",
	accentLight = "accentLight",
	danger = "danger",
	textDim = "textDim",
}
Theme.TOKEN = TOKEN

-- Same values as NyteCore's tokens, for the few chat lines printed before
-- NyteCore is ready (it holds its election at PLAYER_LOGIN).
local EARLY_HEX = {
	accent = "ff8a7dff", text = "ffffffff", textDim = "ff888888", danger = "ffff4533",
	ok = "ff9be070", gold = "ffffd140", accentLight = "ffbfadff",
}

-- r, g, b, a of a Toolkit or NyteCore color name.
function Theme.RGBA(name)
	local nc = NC()
	local c = nc and nc.style.colors[TOKEN[name] or name]
	if c then
		return c[1], c[2], c[3], c[4] or 1
	end
	return 1, 1, 1, 1
end

local function hexOf(name)
	local token = TOKEN[name] or name
	local nc = NC()
	if nc and nc.style.colors[token] then
		return nc:Hex(token)
	end
	return EARLY_HEX[token] or EARLY_HEX.text
end

-- Wraps text in a style color: Theme.Color("dim", "(no addon)").
function Theme.Color(name, text)
	return "|c" .. hexOf(name) .. tostring(text) .. "|r"
end

-- Inline icon for chat and font strings.
function Theme.InlineIcon(path, size)
	return "|T" .. (path or Theme.ICON) .. ":" .. (size or 14) .. ":" .. (size or 14) .. "|t"
end

-- Shared font on a FontString. size: number or "title" / "section" /
-- "small"; color: Toolkit or NyteCore color name; outline e.g. "OUTLINE"
-- (NyteCore keeps outlines for small overlay numbers only).
function Theme.Font(fs, size, color, outline)
	local nc = NC()
	if nc then
		nc:StyleFont(fs, size, TOKEN[color] or color, outline)
	end
	return fs
end

-- New FontString in the shared font.
function Theme.Text(parent, text, size, color, layer, outline)
	local fs = parent:CreateFontString(nil, layer or "OVERLAY")
	Theme.Font(fs, size, color, outline)
	fs:SetText(text or "")
	return fs
end

-- Standard icon trim (and a 1 px black inset border on the icon's own
-- holder frame, unless noInset).
function Theme.StyleIcon(tex, noInset)
	local nc = NC()
	if nc then
		nc:StyleIcon(tex, { noInset = noInset })
	end
	return tex
end

-- Shows a class icon on a texture. The old character-create sheet
-- (UI-CharacterCreate-Classes + CLASS_ICON_TCOORDS) doesn't line up on
-- Forever's modern client, so use the class atlas, else the ClassIcon_ file.
function Theme.SetClassIcon(tex, class)
	if type(class) ~= "string" then
		return false
	end
	local atlas = "classicon-" .. class:lower()
	if tex.SetAtlas and C_Texture and C_Texture.GetAtlasInfo then
		local ok, info = pcall(C_Texture.GetAtlasInfo, atlas)
		if ok and info then
			tex:SetTexCoord(0, 1, 0, 1)
			tex:SetAtlas(atlas)
			return true
		end
	end
	tex:SetTexture("Interface\\Icons\\ClassIcon_" .. class:sub(1, 1) .. class:sub(2):lower())
	Theme.StyleIcon(tex, true)
	return true
end

-- Class color as r, g, b (NyteCore: respects CUSTOM_CLASS_COLORS).
function Theme.ClassColor(class)
	local nc = NC()
	if nc then
		return nc:ClassColor(class)
	end
	return 1, 1, 1
end

-- Flat background + pixel border (NyteCore StyleFrame). opts as NyteCore:
-- { bg = color or false, border = color or false, borderSize, alpha }.
function Theme.StyleFrame(frame, opts)
	local nc = NC()
	if nc and frame then
		if opts then
			local o = {}
			for k, v in pairs(opts) do
				o[k] = (type(v) == "string" and TOKEN[v]) or v
			end
			opts = o
		end
		nc:StyleFrame(frame, opts)
	end
	return frame
end

-- Section header: accent text with the shared 1 px accent rule.
-- Returns the FontString and the rule texture.
function Theme.Header(parent, text, x, y, width)
	local nc = NC()
	local h = nc:CreateHeader(parent, text, width or 260)
	h:SetPoint("TOPLEFT", x, y)
	return h.text, h.rule
end

-- Title row: a small icon and the window title.
function Theme.Title(parent, text, x, y, icon)
	local holder = CreateFrame("Frame", nil, parent)
	holder:SetSize(22, 22)
	holder:SetPoint("TOPLEFT", x, y)
	local tex = holder:CreateTexture(nil, "ARTWORK")
	tex:SetAllPoints()
	tex:SetTexture(icon or Theme.ICON)
	Theme.StyleIcon(tex)
	local fs = Theme.Text(parent, text, "title", "text")
	fs:SetPoint("LEFT", holder, "RIGHT", 8, 0)
	return fs, tex
end

-- A movable, Esc-closable window in the shared style, with a close button.
-- `name` must be a unique global frame name (needed for Esc to close it).
function Theme.CreateWindow(name, title, width, height, icon)
	local nc = NC()
	local f = CreateFrame("Frame", name, UIParent)
	f:SetSize(width, height)
	f:SetPoint("CENTER")
	f:SetFrameStrata("DIALOG")
	f:SetClampedToScreen(true)
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", f.StopMovingOrSizing)
	nc:StyleFrame(f)
	local pad = nc.style.pad
	f.titleText, f.titleIcon = Theme.Title(f, title or PK.displayName, pad, -12, icon)
	local close = nc:CreateButton(f, "X", function()
		f:Hide()
	end, nc.style.buttonHeight)
	close:SetPoint("TOPRIGHT", -8, -8)
	f.closeButton = close
	if name then
		tinsert(UISpecialFrames, name)
	end
	f:Hide()
	return f
end

-- A pixel-exact border (or `size` px) around a frame, as an object with
-- SetVertexColor/Show/Hide so it can stand in for a border texture. Drawn
-- by NyteCore's StyleFrame on a child frame laid over `frame`, so a frame
-- can have several (e.g. an icon's dark edge and its red "missing" edge).
function Theme.Edge(frame, r, g, b, a, size, layer)
	local holder = CreateFrame("Frame", nil, frame)
	holder:SetAllPoints()
	if holder.SetFrameLevel and frame.GetFrameLevel then
		holder:SetFrameLevel((frame:GetFrameLevel() or 0) + 3)
	end
	local nc = NC()
	nc:StyleFrame(holder, { bg = false, border = { r or 1, g or 1, b or 1, a or 1 }, borderSize = size or 1,
		layer = layer })
	local edge = { holder = holder }
	function edge:SetVertexColor(cr, cg, cb, ca)
		nc:SetBorderColor(holder, cr, cg, cb, ca or 1)
	end
	function edge:Show()
		holder:Show()
	end
	function edge:Hide()
		holder:Hide()
	end
	function edge:SetShown(on)
		holder:SetShown(on)
	end
	return edge
end

-- The game's rotating gold "spell is ready" border on any frame. Uses the
-- client's own spell-alert glow when it has one, else a pulsing edge in the
-- Paladin gold.
function Theme.SetGlow(frame, on)
	on = on and true or false
	if frame.glowOn == on then
		return
	end
	frame.glowOn = on
	local done = false
	local mgr = _G.ActionButtonSpellAlertManager
	if mgr and mgr.ShowAlert and mgr.HideAlert then
		done = pcall(on and mgr.ShowAlert or mgr.HideAlert, mgr, frame)
	end
	if not done and _G.ActionButton_ShowOverlayGlow and _G.ActionButton_HideOverlayGlow then
		done = pcall(on and _G.ActionButton_ShowOverlayGlow or _G.ActionButton_HideOverlayGlow, frame)
	end
	if not frame.glowEdge then
		local r, g, b = Theme.RGBA("holy")
		frame.glowEdge = Theme.Edge(frame, r, g, b, 1, 3)
		frame.glowEdge:Hide()
		if frame.CreateAnimationGroup then
			local ag = frame:CreateAnimationGroup()
			if ag then
				ag:SetLooping("BOUNCE")
				local fade = ag:CreateAnimation("Alpha")
				fade:SetFromAlpha(1)
				fade:SetToAlpha(0.45)
				fade:SetDuration(0.4)
				frame.glowPulse = ag
			end
		end
	end
	if on and not done then
		frame.glowEdge:Show()
		if frame.glowPulse then
			frame.glowPulse:Play()
		end
	else
		frame.glowEdge:Hide()
		if frame.glowPulse then
			frame.glowPulse:Stop()
		end
		if frame.SetAlpha then
			frame:SetAlpha(1)
		end
	end
end

-- Shared button (flat face, hover / pressed / disabled states). Keeps the
-- old (parent, text, width, onClick) order; :SetText works as before.
function Theme.Button(parent, text, width, onClick)
	local nc = NC()
	local b = nc:CreateButton(parent, text, onClick, width)
	b.SetText = b.SetLabel
	return b
end
