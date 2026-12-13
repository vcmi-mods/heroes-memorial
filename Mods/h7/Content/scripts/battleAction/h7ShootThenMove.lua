--- Shoot then Move (mobile shooter): click an enemy and shoot once as usual; the turn does not end and the stack can still move once (or wait, defend).
--- After shooting it can not shoot again or attack in melee this turn. The AI does not press this button (the engine AI only picks attack actions); AI mobile shooters fight as ordinary shooters.
local Base = require("battleAction/rangedAttack")
local M = require("heroes-memorial.h7:battleAction/h7MobileLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

function Script:isAvailable(battle, unit, option)
	if M.inPhase(unit) then return false end
	return Base.isAvailable(self, battle, unit, option) and unit:canMove() and unit:getMovementRange() > 0
end

function Script:getPriority(battle, option, unit, target)
	return 3
end

function Script:validate(battle, action, problem)
	if M.inPhase(action.actor) or not action.actor:canMove() or action.actor:getMovementRange() <= 0 then return false end
	return Base.validate(self, battle, action, problem)
end

function Script:apply(env, battle, action)
	local unit = action.actor
	Base.apply(self, env, battle, action)
	if unit:isAlive() then M.mark(env, unit, M.SHOT) end
end

return Script
