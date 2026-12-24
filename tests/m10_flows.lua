-- The settings page: one section per feature, everything about it in one place.
local P = NyteLytePaladinToolkit
local S, Presets = P.Settings, P.Presets

assert(type(S.SECTIONS) == "table", "settings are split into sections")
S:Open()

-- Nothing got lost: every module, frame size and warning sound has one home.
local function homes(field)
	local seen = {}
	for _, section in ipairs(S.SECTIONS) do
		local v = section[field]
		local names = type(v) == "table" and v or { v }
		if field == "sounds" then
			names = {}
			for name in pairs(v or {}) do names[#names + 1] = name end
		end
		for _, name in ipairs(names) do
			assert(not seen[name], field .. " shown twice: " .. name)
			seen[name] = true
		end
	end
	return seen
end
local modules, frames, sounds = homes("module"), homes("frames"), homes("sounds")
for _, name in ipairs(Presets.MODULES) do assert(modules[name], "no section for " .. name) end
for _, name in ipairs(Presets.FRAMES) do assert(frames[name], "no size slider for " .. name) end
for _, ev in ipairs(P.Sounds.EVENTS) do assert(sounds[ev.key], "no sound picker for " .. ev.key) end

-- Every checkbox reads back what it was set to, and no two share a setting.
local count, labels = 0, {}
for _, section in ipairs(S.SECTIONS) do
	for _, opt in ipairs(section.options) do
		assert(not labels[opt.label], "label used twice: " .. opt.label)
		labels[opt.label], count = true, count + 1
		local before = opt.get() and true or false
		opt.set(not before)
		assert((opt.get() and true or false) == not before, "doesn't stick: " .. opt.label)
		opt.set(before)
		assert((opt.get() and true or false) == before, "doesn't go back: " .. opt.label)
	end
end
assert(count == 30, "30 checkboxes, got " .. count)
P.Config:GetModuleSettings("BlessingManager").useGreater = false -- greaterSolo turned it on
P:Fire("PK_SETTINGS_CHANGED")

-- One section at a time; it stays open through a refresh, and an unknown one is ignored.
for _, section in ipairs(S.SECTIONS) do
	S:ShowSection(section.key)
	S:Refresh()
	for _, other in ipairs(S.SECTIONS) do
		assert(S.frames[other.key]:IsShown() == (other == section), section.key .. ": only its own section shows")
	end
end
S:ShowSection("nonsense")
assert(S.frames.tank:IsShown(), "unknown section: nothing changes")
S:ShowSection("general")

-- The classic one-page layout: a switch, saved in the profile, sections by default.
assert(P.Config.BuildDefaults().classicSettings == false and S.classicCheck, "sections by default, with a switch")
local click = S.classicCheck:GetScript("OnClick")
click(S.classicCheck)
assert(P.profile.classicSettings == true, "the switch is saved")
S:Refresh()
assert(S.classic:IsShown() and not S.nav:IsShown(), "classic: one page, no section buttons")
for key, f in pairs(S.frames) do assert(not f:IsShown(), "classic: section hidden: " .. key) end
click(S.classicCheck)
assert(P.profile.classicSettings == false and not S.classic:IsShown() and S.nav:IsShown() and S.frames.general:IsShown(),
	"and back to the section that was open")
