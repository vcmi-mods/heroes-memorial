local Base = require("battleEvent/battleEvent")
local H5R = require("combat/h5Common")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- H5 Regeneration (put on by the spell h5Regeneration): restores val health at the start of each round (parameter fx: effect animation), can resurrect fallen creatures of this stack (until the end of this battle).

function Script:onRoundStart(server, battle, unit, other, payload)
	if not unit:isAlive() then return end
	local amount = self.val or 0
	if amount <= 0 then return end
	if unit:getTotalHealth() <= unit:getAvailableHealth() then return end
	local amt, lvl = H5R.reviveHeal(unit, amount)
	if amt <= 0 then return end
	-- The effect is shown only when something is healed (reviveHeal returns 0 when healing is blocked, e.g. Ring of Oblivion with a full top creature);
	-- each generation passes its own effect in "fx" (default: the Heroes V one)
	-- No effect or redraw during AI simulation
	if server:describeChanges() then
		server:showBattleAnimation(battle, { { unit = unit } }, self.fx or "h5/fx/Spells_Regeneration_Effect", "", 0.8, true)
	end
	-- Plain healing must be permanent (the engine ignores heal + oneBattle); resurrection stays oneBattle
	local power = (lvl == ENUM.HealLevel.heal) and ENUM.HealPower.permanent or ENUM.HealPower.oneBattle
	server:healUnit(battle, unit, amt, lvl, power)
	if server:describeChanges() then server:refreshBattleUnits(battle) end
end

return Script
