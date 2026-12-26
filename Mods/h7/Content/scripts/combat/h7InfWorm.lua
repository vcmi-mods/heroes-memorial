local Base = require("battleEvent/battleEvent")
local X = require("heroes-memorial.h7:combat/h7InfLib")
local W = require("heroes-memorial.h7:combat/h7WarfareLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Abyssal Worm (summoned by the Inferno ultimate skill; spells/h7InfWormSummon sets its values by hero level):
---   Regeneration      heals adjacent friends by val at the start of each round (in 7.5 on its own turn; VCMI has no "turn begins" event, so it is done at round start)
---   Hellish Ruin      when its action ends, adjacent enemies take 15 x hero level Fire damage each
---   Vitality          the extra health disappears after 3 rounds, leaving the body's own 1 point (once the engine removes the bonus the top creature would exceed the maximum; it is clamped here)

local A, S = X.A, X.S
local WAIT = "h7InfWormWait"

function Script:onRoundStart(server, battle, unit)
	if not unit:isAlive() then return end
	X.clampHealth(server, battle, unit)
	local fx, total = {}, 0
	for _, u in ipairs(S.adjacentUnits(battle, unit, function(o) return o:getSide() == unit:getSide() and W.healable(o, true) end)) do
		local v = W.heal(server, battle, u, self.val or 68)
		if v > 0 then total = total + v; table.insert(fx, u) end
	end
	if total > 0 then
		X.anim(server, battle, fx, "h7InfHeal")
		X.log(server, battle, 6, { X.name(unit) }, { total })
	end
	X.refresh(server, battle)
end

function Script:onWait(server, battle, unit) X.waitHook(server, battle, unit, WAIT) end
function Script:onUnitSpellcast(server, battle, unit) A.noteNoSkipCast(server, battle, unit, WAIT) end

function Script:onActionFinished(server, battle, unit, other)
	if not X.turnEnded(server, battle, unit, other, WAIT) or not unit:isAlive() then return end
	local lv = A.markValue(unit, "h7InfWormLevel") or 1
	for _, t in ipairs(S.adjacentUnits(battle, unit, function(o) return S.canHit(battle, unit, o) end)) do
		X.strike(server, battle, t, 15 * lv, "h7FireImpact", 15)
	end
	X.refresh(server, battle)
end

return Script
