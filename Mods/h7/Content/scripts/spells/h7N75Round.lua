local Base = require("spells/spellEffect")
local L = require("spells/h7abLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Heroes 7 memorial, mercenary neutrals: use counter for "once per round" skills (in the same spell like h7AbUse, another way of counting).
--- The marker H7_AB_USED_H7C (stacking group = key) lasts 1 round and is removed by the engine when the next round starts; each use refunds one cast.
--- Parameters: key (required), notInMelee (cannot be used with an enemy adjacent)

function Script:applicableGeneral(mechanics, problem)
	local c = mechanics:getUnitCaster()
	if c == nil or L.markVal(c, self.key) ~= nil or (self.notInMelee and L.enemyAdjacent(mechanics:getBattle(), c)) then
		problem:addStandard(mechanics, ENUM.SpellCastProblem.noAppropriateTarget)
		return false
	end
	return true
end

function Script:applicableTarget() return true end

function Script:apply(mechanics, server, target)
	local battle, c = mechanics:getBattle(), mechanics:getUnitCaster()
	if c == nil then return end
	L.clearMark(server, battle, c, self.key)
	L.addBonus(server, battle, c, { type = L.MARK, val = 1, duration = "nTurns", turns = 1, stacking = self.key, hidden = true })
	L.refundCast(server, battle, c)
end

function Script:describeTargetStep() return nil end

return Script
