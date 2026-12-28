local Base = require("battleEvent/battleEvent")
local X = require("heroes-memorial.h7:combat/h7CfxLib")
local AB = require("heroes-memorial.h7:spells/h7abLib")
local W = require("heroes-memorial.h7:combat/h7WarfareLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Heroes 7 memorial, Conflux family: states on units (added by hook / watch of h7CfxLib), kind:
---   provoked  taunted: less damage until the end of its next action
---   drain     target of Soul Drain (val = id of the alchemist stack): water damage at the start of each round, the alchemist restores the same amount; 3 rounds
---   linked    alchemist of Soul Drain (val = id of the target stack): 30% of the damage it takes goes to the target
---   rift      Time Rift: at the end of round 2, 25% of the losses return, 50% of those killed by Implosion
---   mirror    watches the hero's beneficial spells and copies each onto the Faerie Dragons on the field

local A, S, L = X.A, X.S, X.L
local K = {}

K.provoked = {
	onActionFinished = function(self, server, battle, unit, other)
		if not X.turnEnded(server, battle, unit, other, "h7CfxProvWait") then return end
		X.drop(server, battle, unit, "h7CfxProvoke", { "PERCENTAGE_DAMAGE_BOOST", "H7_CFX_PROVOKE_H7C" })
		X.unhook(server, battle, unit, "provoked")
	end,
	wait = "h7CfxProvWait",
}

-- ---- Soul Drain --------------------------------------------------------------------------------
local PCT = 30
local function release(server, battle, target, caster)
	X.drop(server, battle, target, "h7CfxDrain", { "H7_CFX_DRAIN_H7C" })
	A.clearMark(server, battle, target, "h7CfxDrainLeft")
	X.unhook(server, battle, target, "drain")
	if caster ~= nil then X.unhook(server, battle, caster, "linked") end
end
K.drain = {
	onRoundStart = function(self, server, battle, unit)
		local c = battle:getUnitByID(self.val)
		if not unit:isAlive() or unit:isGhost() then return end
		local per = X.value(unit, "H7_CFX_DRAIN_H7C")
		if c == nil or not c:isAlive() or c:isGhost() or per <= 0 then release(server, battle, unit, c) return end      -- the alchemist died, or it was dispelled
		local left = (A.markValue(unit, "h7CfxDrainLeft") or 1) - 1
		X.anim(server, battle, { unit }, "h7CfxDrain")
		local dealt = X.strike(server, battle, c, unit, per * c:getCount(), "water", nil, 2)
		if dealt > 0 and W.heal(server, battle, c, dealt) > 0 then X.anim(server, battle, { c }, "h7CfxDrainHeal") end
		if not unit:isAlive() then return end      -- deaths are finished by onDeath
		if left <= 0 then release(server, battle, unit, c) else A.setMark(server, battle, unit, "h7CfxDrainLeft", left) end
	end,
	onDeath = function(self, server, battle, unit)
		if unit:isAlive() or unit:isGhost() then return end
		local c = battle:getUnitByID(self.val)
		release(server, battle, unit, c)
		if c ~= nil then A.clearMark(server, battle, c, "h7CfxDrainUsed") end      -- if the target dies during the drain, it can be used again
	end,
}
local function victimOf(battle, self)
	local t = battle:getUnitByID(self.val)
	if t == nil or not t:isAlive() or t:isGhost() or t:isInvincible() or not X.has(t, "H7_CFX_DRAIN_H7C") then return nil end      -- no more damage transfer once dispelled
	return t
end
local function pass(server, battle, unit, t, share)
	X.anim(server, battle, { t }, "h7CfxDrain")
	local names = { X.name(unit), X.name(t) }
	local done, killed = server:damageUnit(battle, t, share)
	if (done or share) > 0 then X.log(server, battle, 26, names, { done or share }) end
	L.perishLog(server, battle, t, killed or 0)
end
K.linked = {
	onBeforeAttacked = function(self, server, battle, unit)
		if victimOf(battle, self) ~= nil then L.preHit(server, battle, unit, "CfxSoul", X.LINK) end
	end,
	onAfterAttacked = function(self, server, battle, unit, other, payload)
		local dealt, full = L.postHit(server, battle, unit, "CfxSoul", X.LINK, payload, self)
		if dealt == nil then return end
		local t = victimOf(battle, self)
		local share = t and math.floor(full * PCT / 100) or 0
		L.settle(server, battle, unit, dealt, full - share)
		if share > 0 then pass(server, battle, unit, t, share) end
	end,
	onSpellHit = function(self, server, battle, unit, other, payload)
		local e, t = Script.ownEntry(self, unit, payload), victimOf(battle, self)
		if t == nil or e == nil or e.unitBefore == nil or not unit:isAlive() then return end
		local share = math.floor((e.unitBefore:getAvailableHealth() - unit:getAvailableHealth()) * PCT / 100)
		if share <= 0 then return end
		server:healUnit(battle, unit, share, ENUM.HealLevel.resurrect, ENUM.HealPower.permanent)
		pass(server, battle, unit, t, share)
	end,
}

-- ---- Time Rift ---------------------------------------------------------------------------------
K.rift = {
	onSpellHit = function(self, server, battle, unit, other, payload)
		local ok, key = pcall(function() return payload.spell:getJsonKey() end)
		if not ok or not tostring(key):lower():find("implosion", 1, true) then return end
		local e = Script.ownEntry(self, unit, payload)
		local n = e and e.killed or 0
		if n > 0 then A.setMark(server, battle, unit, "h7CfxImploded", (A.markValue(unit, "h7CfxImploded") or 0) + n) end
	end,
	onRoundStart = function(self, server, battle, unit)
		if unit:isGhost() then return end
		local n = (A.markValue(unit, "h7CfxRiftN") or 0) + 1
		if n < 2 then A.setMark(server, battle, unit, "h7CfxRiftN", n) return end
		X.unhook(server, battle, unit, "rift")
		X.drop(server, battle, unit, "h7CfxRift", { "H7_CFX_RIFT_H7C" })
		if not unit:isAlive() then return end
		local lost = unit:getBaseAmount() - unit:getCount()
		if lost <= 0 then return end
		local imp = math.min(lost, A.markValue(unit, "h7CfxImploded") or 0)
		local hp = math.floor((lost + imp) * unit:getMaxHealth() * (self.val or 25) / 100)
		local amount, level = AB.reviveHeal(unit, hp)
		if amount <= 0 then return end
		X.anim(server, battle, { unit }, "h7CfxRift")
		local _, raised = server:healUnit(battle, unit, amount, level, ENUM.HealPower.permanent)
		if (raised or 0) > 0 then X.log(server, battle, 14, { X.name(unit) }, { raised }) end      -- if it only healed and nobody rose, write nothing
	end,
}

-- ---- Magic Mirror ------------------------------------------------------------------------------
--- Not copied: Teleport, Clone, Sacrifice (they need another target or make no sense on itself)
local SKIP = { teleport = true, h7Teleport = true, clone = true, sacrifice = true }
local function turnsOf(unit, spell)
	local n, key = 0, spell:getJsonKey()
	local list = unit:getBonuses({ sourceType = ENUM.BonusSource.spellEffect })
	for i = 1, list:size() do
		local b = list:getBonus(i)
		local id = tostring(b:getSourceID() or "")
		if id == key or id == key:gsub("^.*:", "") then n = math.max(n, b:getTurnsRemain() or 0) end
	end
	return n
end
K.mirror = { onSpellHit = function(self, server, battle, unit, other, payload)
	local spell = payload.spell
	if spell == nil or other ~= nil or not spell:isPositive() then return end
	local short = spell:getJsonKey():gsub("^.*:", "")
	if SKIP[short] then return end
	local first, hit = nil, {}
	for _, e in ipairs(payload.targets or {}) do
		if e.unit ~= nil then first = first or e.unit; hit[e.unit:unitID()] = true end
	end
	if first == nil or first:unitID() ~= unit:unitID() then return end      -- it would trigger once per unit hit; only the first one counts
	local turns = math.max(1, turnsOf(unit, spell))
	for _, d in ipairs(battle:getUnitsIf(function(o) return o:isAlive() and not o:isGhost() and X.has(o, "H7_CFX_MIRROR_H7C") end)) do
		if not hit[d:unitID()] and not d:hasAbsoluteImmunity(spell) then
			X.anim(server, battle, { d }, "h7CfxMirror")
			server:applySpellEffects(battle, d, spell, { d }, 3, turns, false)
			X.log(server, battle, 16, { X.name(d), spell:getNameTextID() }, {})
		end
	end
end }

for _, ev in ipairs({ "onRoundStart", "onBeforeAttacked", "onAfterAttacked", "onSpellHit", "onActionFinished", "onDeath" }) do
	Script[ev] = function(self, server, battle, unit, other, payload)
		local f = K[self.kind] and K[self.kind][ev]
		if f then
			f(self, server, battle, unit, other, payload or {})
			if ev ~= "onBeforeAttacked" then X.flush(server, battle) end
		end
	end
end
function Script:onWait(server, battle, unit)
	local k = K[self.kind] and K[self.kind].wait
	if k then X.waitHook(server, battle, unit, k) end
end
function Script:onUnitSpellcast(server, battle, unit)
	local k = K[self.kind] and K[self.kind].wait
	if k then A.noteNoSkipCast(server, battle, unit, k) end
end

return Script
