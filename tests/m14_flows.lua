-- Your own backup order per class (UI/BackupOrder.lua).
local P = NyteLytePaladinToolkit
local B, BO, blessing = P.Blessings, P.BackupOrder, P.profile.blessing
local W, K, S, L, M = "BLESSING_WISDOM", "BLESSING_KINGS", "BLESSING_SALVATION", "BLESSING_LIGHT", "BLESSING_MIGHT"
assert(BO, "there is a backup order window")
assert(next(P.Config.BuildDefaults().blessing.backupOrder) == nil, "nothing changed by default")
local function order(class) return table.concat(B.BackupOrder(blessing.backupOrder, class), " ") end
local function is(class, ...) return order(class) == table.concat({ ... }, " ") end

assert(is("PRIEST", W, K, S, L), "default: the built-in order")
-- Bad saved or imported values never reach the button.
for _, bad in ipairs({ 5, { PRIEST = "x" } }) do
	assert(#B.BackupOrder(bad, "PRIEST") == 4, "bad value: the built-in order")
end
assert(table.concat(B.BackupOrder({ PRIEST = { K, "JUNK", K, 7, "BLESSING_FREEDOM", L } }, "PRIEST"), " ") == K .. " " .. L,
	"unknown, short and repeated ones are dropped")

-- The window: left-click moves earlier or adds, right-click leaves out.
BO:Toggle()
local function click(class, key, button)
	for _, cell in ipairs(BO.cells) do
		if cell.class == class and cell.key == key then
			cell:GetScript("OnClick")(cell, button or "LeftButton")
			return
		end
	end
	error("no cell for " .. class .. " " .. key)
end
click("PRIEST", L)
assert(is("PRIEST", W, K, L, S), "moved one earlier: " .. order("PRIEST"))
click("PRIEST", W)
assert(is("PRIEST", W, K, L, S), "the first stays first")
click("PRIEST", K, "RightButton")
assert(is("PRIEST", W, L, S), "left out")
click("PRIEST", M)
assert(is("PRIEST", W, L, S, M), "one the built-in list doesn't have, added last")
click("PRIEST", K, "RightButton")
assert(is("PRIEST", W, L, S, M, K), "right-click brings it back")
assert(is("MAGE", W, K, S, L), "other classes untouched")
for _, key in ipairs({ W, L, S, M, K }) do click("PRIEST", key, "RightButton") end
assert(is("PRIEST"), "all left out: never a backup")
assert(#BO.cells == 9 * 5, "every class shows all five")

-- The buff button follows it.
local known = { [W] = true, [K] = true, [L] = true }
blessing.backupOrder = { PRIEST = { L, K } }
assert(B.Backup("PRIEST", { [W] = true }, known, false, blessing.backupOrder) == L, "your order")
assert(B.Backup("PRIEST", { [W] = true, [L] = true }, known, false, blessing.backupOrder) == K)
local BM, a, sets = P.modules.BlessingManager, blessing.assignments, P.modules.BlessingManager.KnownSets
local mine = a["Player-1-TESTER"]
a["Player-1-TESTER"] = { classes = { PRIEST = W }, overrides = {}, seq = 1, ts = 1 }
BM.KnownSets = function() return known, {} end
local key, taken = BM:KeyFor({ class = "PRIEST", guid = "Player-1-ANNA", taken = { [W] = true } }, a)
assert(key == L and taken, "Light before Kings for priests now, got " .. tostring(key))
BM.KnownSets, a["Player-1-TESTER"] = sets, mine

BO.reset:GetScript("OnClick")(BO.reset)
assert(next(blessing.backupOrder) == nil and is("PRIEST", W, K, S, L), "back to the built-in order")
BO:Toggle()
