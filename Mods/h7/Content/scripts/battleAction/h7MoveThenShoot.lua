--- Move then Shoot (mobile shooter): click an empty hex and move there; the turn does not end and the stack can still shoot once (or wait, defend).
--- Only hexes with no adjacent enemy are allowed (otherwise it could not shoot there). After moving it can not move again or attack in melee this turn.
local Base = require("battleAction/move")
local M = require("heroes-memorial.h7:battleAction/h7MobileLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

local function hexDistance(a, b)
	local y1, y2 = a:getY(), b:getY()
	local x1 = a:getX() + math.floor(y1 / 2)
	local x2 = b:getX() + math.floor(y2 / 2)
	local dx, dy = x2 - x1, y2 - y1
	if (dx >= 0 and dy >= 0) or (dx < 0 and dy < 0) then
		return math.max(math.abs(dx), math.abs(dy))
	end
	return math.abs(dx) + math.abs(dy)
end

--- Whether the stack would have an adjacent enemy when standing on hex
local function adjacentEnemy(battle, unit, hex)
	local mine = unit:getHexes(hex)
	local foes = battle:getUnitsIf(function(u)
		return u:unitID() ~= unit:unitID() and u:isAlive() and not u:isGhost() and battle:isHostile(unit, u)
	end)
	for _, u in ipairs(foes) do
		local hs = u:getHexes()
		for i = 1, mine:size() do
			for j = 1, hs:size() do
				if hexDistance(mine:at(i), hs:at(j)) <= 1 then return true end
			end
		end
	end
	return false
end

function Script:isAvailable(battle, unit, option)
	if M.inPhase(unit) or battle:getTacticDistance() > 0 then return false end
	return Base.isAvailable(self, battle, unit, option) and unit:canShoot()
end

function Script:getPriority(battle, option, unit, target)
	return 3
end

function Script:validate(battle, action, problem)
	local unit = action.actor
	if M.inPhase(unit) or battle:getTacticDistance() > 0 or not unit:canShoot() then return false end
	if not Base.validate(self, battle, action, problem) then return false end
	local hex = battle:toWhichHexMove(unit, action.target[1].hex)
	if not unit:hasBonuses({ type = "FREE_SHOOTING" }) and adjacentEnemy(battle, unit, hex) then
		self:addProblem(problem, "core.bonus.H7_MOBILE_SHOOTER_H7C.description.1")
		return false
	end
	return true
end

function Script:apply(env, battle, action)
	local unit = action.actor
	Base.apply(self, env, battle, action)
	if unit:isAlive() then M.mark(env, unit, M.MOVED) end
end

return Script
