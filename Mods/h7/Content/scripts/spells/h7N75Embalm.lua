local Base = require("heroes-memorial.h7:spells/h7AbRestore")
local X = require("heroes-memorial.h7:combat/h7N75EliteLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Embalming (Anoukis): after dealing damage (H7_N75_EMBALM_H7C, added by embalm of h7N75Elite, until the end of the next round),
--- An allied unit (alive or dead, not itself) restores min-max x count health, can resurrect. Unlimited uses, but damage must be dealt again each time.
--- Other rules as in h7AbRestore (mode = resurrect). The hover estimate uses the average per.

function Script:applicableGeneral(mechanics, problem)
	local c = mechanics:getUnitCaster()
	if c == nil or not X.has(c, "H7_N75_EMBALM_H7C") then
		problem:addStandard(mechanics, ENUM.SpellCastProblem.noAppropriateTarget)
		return false
	end
	return Base.applicableGeneral(self, mechanics, problem)
end

function Script:apply(mechanics, server, target)
	local battle, c = mechanics:getBattle(), mechanics:getUnitCaster()
	local u = target[1] and target[1].unit
	if c == nil or not c:isAlive() or u == nil or not self:isValidTarget(mechanics, u) then return end
	local trial = X.Proxy.trial(server)
	local amount, level = X.AB.reviveHeal(u, X.dice(not trial and server or nil, c:getCount(), self.min or 4, self.max or 6))
	local healed, raised = 0, 0
	if amount > 0 then healed, raised = server:healUnit(battle, u, amount, level, ENUM.HealPower.permanent) end
	if trial then return end
	X.spend(server, battle, c)
	X.anim(server, battle, { u }, "h7N75Embalm")
	if (raised or 0) > 0 then X.log(server, battle, 54, { X.name(c), X.name(u) }, { healed, raised })
	elseif (healed or 0) > 0 then X.log(server, battle, 55, { X.name(c), X.name(u) }, { healed }) end
	X.refresh(server, battle)
end

return Script
