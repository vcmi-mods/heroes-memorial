local Base = require("battleEvent/battleEvent")
local X = require("heroes-memorial.h7:combat/h7InfLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- H7 memorial, Inferno: states attached to an affected stack (by hook in h7InfLib), kind:
---   noheal  no healing / halved healing (Cursed Claws, Healing Freeze, Infection): engine healing spells are stopped in patches/h7InfHeal; other mods call
---           healUnit directly and there is no common entry, so health is recorded and the surplus is taken back
---   burn    burning: val Fire damage when the unit's first action of each round ends
---   web     Infernal Web: when the unit's action ends, each opposing Tarantula feeds once and each Spider whose Predator is active shoots it once

local AB = require("heroes-memorial.h7:spells/h7abLib")

local A, S = X.A, X.S
local WAIT = "h7InfStateWait"

local function audit(self, server, battle, unit) if self.kind == "noheal" then X.audit(server, battle, unit) end end
Script.onBeforeAttacked, Script.onAfterAttack, Script.onAfterAttacked = audit, audit, audit
Script.onSpellHit, Script.onRoundStart = audit, audit

local function key(self) return WAIT .. "_" .. tostring(self.kind) end
function Script:onWait(server, battle, unit) X.waitHook(server, battle, unit, key(self)) end
function Script:onUnitSpellcast(server, battle, unit) A.noteNoSkipCast(server, battle, unit, key(self)) end

local function feast(server, battle, unit)
	for _, u in ipairs(battle:getUnitsIf(function(o) return o:isAlive() and not o:isGhost() and battle:isHostile(o, unit) and X.has(o, "H7_INF_FEAST_H7C") end)) do
		local amount, level = AB.reviveHeal(u, X.value(u, "H7_INF_FEAST_H7C"))      -- With the Ring of Oblivion present only the top creature is healed
		local healed, raised = 0, 0
		if amount > 0 then healed, raised = server:healUnit(battle, u, amount, level, ENUM.HealPower.permanent) end
		if (healed or 0) > 0 then
			X.anim(server, battle, { u }, "h7InfHeal")
			X.log(server, battle, 12, { X.name(u) }, { healed, raised or 0 })
		end
	end
end

local function hunt(server, battle, unit)
	for _, u in ipairs(battle:getUnitsIf(function(o)
		return o:isAlive() and not o:isGhost() and X.has(o, "H7_INF_PREDATOR_H7C") and X.has(o, "H7_INF_SECRET_H7C") and A.canShoot(o) and S.canHit(battle, o, unit)
	end)) do
		if not unit:isAlive() then return end
		local name = X.name(unit)
		local dealt, killed = A.hit(server, battle, unit, A.attackDamage(server, u, unit, 100, true), server:describeChanges() and "h7/fx/h7InfWebHit" or nil)
		if (dealt or 0) > 0 then
			X.log(server, battle, 13, { X.name(u), name }, { dealt })
			if (killed or 0) > 0 and server:describeChanges() then A.perish(server, battle, unit, killed) end
		end
	end
end

function Script:onActionFinished(server, battle, unit, other)
	if self.kind == "noheal" then X.audit(server, battle, unit); return end
	if not X.turnEnded(server, battle, unit, other, key(self)) or not unit:isAlive() or unit:isGhost() then return end
	if self.kind == "burn" then
		if A.markValue(unit, "h7InfBurnTick") ~= nil then return end
		A.setMark(server, battle, unit, "h7InfBurnTick", 1, 1)
		X.strike(server, battle, unit, self.val or 0, "sfBurning", 14, "h7/sf_burning_tick.ogg")
	elseif self.kind == "web" then
		if A.markValue(unit, "h7InfWebTick") ~= nil then return end
		A.setMark(server, battle, unit, "h7InfWebTick", 1, 1)
		feast(server, battle, unit)
		hunt(server, battle, unit)
		X.refresh(server, battle)
	end
end

return Script
