-- The big Righteous Fury warning has a frame of its own: with the Tank Kit made
-- small it couldn't be seen (reported 2026-12-25).
local P = NyteLytePaladinToolkit
local F, TK, s = P.Frames, P.modules.TankKit, P.Config:GetModuleSettings("TankKit")
local realSpec, realCreate = P.SpecProfile.GetSpec, CreateFrame
local wasOn, warned = P.Config:IsModuleEnabled("TankKit", "prot"), s.rfWarning
P.SpecProfile.GetSpec = function() return "prot" end
P.Config:SetModuleEnabled("TankKit", "prot", true)
s.rfWarning = true
F:Refresh()
local own, tank = F:GetAnchor("RighteousFury"), F:GetAnchor("TankKit")
assert(own ~= tank and F.EXTRA.RighteousFury.used("prot"), "a frame of its own")
assert(TK:State().warningAnchor == own, "the warning is on it")
local before = F:GetScale("RighteousFury")
F:SetScale("TankKit", 0.5)
assert(F:GetScale("RighteousFury") == before, "a small Tank Kit leaves it alone")
SlashCmdList.NYTELYTEPALADINTOOLKIT("scale fury 150")
assert(F:GetScale("RighteousFury") == 1.5 and F:GetScale("TankKit") == 0.5, "and the other way round")
F:SetScale("RighteousFury", 1)
F:SetScale("TankKit", 1)
s.rfWarning = false
assert(not F.EXTRA.RighteousFury.used("prot"), "warning off: nothing to move")
s.rfWarning = true
P.Config:SetModuleEnabled("TankKit", "prot", false)
assert(not F.EXTRA.RighteousFury.used("prot"), "Tank Kit off: likewise")
P.Config:SetModuleEnabled("TankKit", "prot", wasOn)
s.rfWarning, P.SpecProfile.GetSpec = warned, realSpec
F:Refresh()
