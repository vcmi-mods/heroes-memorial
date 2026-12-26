-- Patch: healing spells of the engine (core:heal) do not take living stacks that cannot be healed at all (Cursed Claws, Healing Freeze) as targets. Dead stacks are not concerned (Resurrection works as usual).
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

function Script:isValidTarget(mechanics, unit)
	if unit:isAlive() and unit:getBonusesValue({ type = "H7_INF_NOHEAL_H7C" }) >= 100 then return false end
	return Base.isValidTarget(self, mechanics, unit)
end

return Script
