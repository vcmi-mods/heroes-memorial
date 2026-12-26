--- Strike then Move (Tactical Maneuver of the Ocean Guard and Depth Guard): click an enemy, walk there and strike once; the turn does not end and the unit can still move (or wait, or defend).
--- Marks and clean-up are shared with the Mobile Shooter (SHOT of h7MobileLib, battle event combat/h7MobilePhase): after striking, no more attacks this turn.
local Base = require("battleAction/meleeAttack")
local M = require("heroes-memorial.h7:battleAction/h7MobileLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

function Script:isAvailable(battle, unit, option)
	if M.inPhase(unit) then return false end
	return Base.isAvailable(self, battle, unit, option) and unit:canMove()
end

function Script:getPriority(battle, option, unit, target)
	return 3
end

--- Not offered to auto combat and the AI: the AI would not move again afterwards, a plain melee attack does the same
function Script:isMeleeAttackFrom(battle, option, unit, targetHex, attackFrom)
	return false
end

function Script:validate(battle, action, problem)
	if M.inPhase(action.actor) then return false end
	return Base.validate(self, battle, action, problem)
end

function Script:apply(env, battle, action)
	local unit = action.actor
	Base.apply(self, env, battle, action)
	if unit:isAlive() then M.mark(env, unit, M.SHOT) end
end

return Script
