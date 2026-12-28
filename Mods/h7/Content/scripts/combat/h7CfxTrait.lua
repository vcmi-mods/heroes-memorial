local Base = require("battleEvent/battleEvent")
local X = require("heroes-memorial.h7:combat/h7CfxLib")
local W = require("heroes-memorial.h7:combat/h7WarfareLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Heroes 7 memorial, Conflux family (7.5): passive abilities, kind:
---   provoke   Taunt (Prime Apprentice, Prime Elemental): after acting, adjacent enemies deal val% less damage until the end of their next action
---   quake     Earthen Shot (elemental acolyte): enemies hurt by the shot lose val speed, 2 rounds
---   flux      Elemental Conflux (Elemental Shaper): a different element each round changes the shot; 1 earth 2 fire 3 water 4 air 5 prime
---   earthen   Earthen Resilience (Ganesha, Shiva): when defending, defence +val and +hp health per creature, retaliates before being hit, until its next action starts
---   fleet     Fleet as the Wind (Shiva): speed +val after waiting, until the end of the round
---   cone      Fire Breath: after a melee attack the cone burns, enemies in it immediately take another min-max x count fire damage
---   amplify   Magic Amplification (Prismatic and Quantum Dragon): on waiting, hero spell power +val per adjacent enemy until the end of the round
---   rift      Time Rift (Quantum Dragon): given to all allies when the battle starts (settled in rift of h7CfxState)
---   attract   Magic Attraction (Elemental Alchemist): on waiting, the hero's next cast this round costs val less mana per adjacent enemy
---   mirror    Magic Mirror (Faerie Dragon): sets up the watcher when the battle starts (settled in mirror of h7CfxState)
---   shadow    Shadow of Death (Greater Dark Elemental): enemies it hurts lose val% maximum health for 3 rounds; never kills directly
---   explode   Explosion (Greater Fire Elemental): whenever it is hurt, adjacent enemies take val x count fire damage
---   renew     Aura of Renewal (Greater Earth Elemental): at the start of each round it and adjacent allies restore val x count health
---   shield    Wind Shield (Greater Air Elemental): blocks the first damage of each battle completely

local A, S, L = X.A, X.S, X.L
local K = {}

K.provoke = {
	onActionFinished = function(self, server, battle, unit, other)
		if not X.turnEnded(server, battle, unit, other, "h7CfxProvokeWait") or not unit:isAlive() then return end
		local fx = {}
		for _, u in ipairs(S.adjacentUnits(battle, unit, function(o) return S.canHit(battle, unit, o) and not X.negImmune(o) end)) do
			if not X.has(u, "H7_CFX_PROVOKE_H7C") then
				fx[#fx + 1] = u
				X.log(server, battle, 1, { X.name(unit), X.name(u) }, { self.val or 25 })
			end
			X.drop(server, battle, u, "h7CfxProvoke", { "PERCENTAGE_DAMAGE_BOOST", "H7_CFX_PROVOKE_H7C" })
			X.damagePct(server, battle, u, -(self.val or 25), "h7CfxProvoke", 2)
			X.add(server, battle, u, { type = "H7_CFX_PROVOKE_H7C", val = self.val or 25 }, "h7CfxProvoke", 2)
			X.hook(server, battle, u, "provoked", 0, 2)
		end
		X.anim(server, battle, fx, "h7CfxProvoke")
	end,
	wait = "h7CfxProvokeWait",
}

-- ---- Earthen Shot, Elemental Conflux -----------------------------------------------------------
local function quake(self, server, battle, unit, hit, val)
	local fx = {}
	for _, e in ipairs(hit) do
		if X.obstruct(server, battle, e.unit, val, self.turns or 2) then
			fx[#fx + 1] = e.unit
			X.log(server, battle, 8, { X.name(unit), X.name(e.unit) }, { val })
		end
	end
	X.anim(server, battle, fx, "h7CfxObstruct")
end
K.quake = { onAfterAttack = function(self, server, battle, unit, other, payload)
	if not payload.ranged then return end
	local fx = {}
	for _, e in ipairs(X.hitTargets(battle, unit, payload)) do fx[#fx + 1] = e.unit end
	X.anim(server, battle, fx, "h7CfxHitEarth")
	quake(self, server, battle, unit, X.hitTargets(battle, unit, payload, true), self.val or 2)
end }

local FLUX, FKEY = "H7_CFX_FLUX_H7C", "h7CfxFlux"
local HIT = { "h7CfxHitEarth", "h7CfxHitFire", "h7CfxHitWater", "h7CfxHitAir", "h7CfxHitPrime" }
--- Air: ignores defence. The engine bonus does not distinguish melee from ranged, so it is removed for the melee hit and added back afterwards
local function pierce(server, battle, unit, n)
	if n == 4 then X.add(server, battle, unit, { type = "ENEMY_DEFENCE_REDUCTION", val = 100, hidden = true }, FKEY) end
end
local function turnTo(server, battle, unit, n)
	X.drop(server, battle, unit, FKEY, { FLUX, "ENEMY_DEFENCE_REDUCTION" })
	X.add(server, battle, unit, { type = FLUX, val = n }, FKEY)
	pierce(server, battle, unit, n)
	X.anim(server, battle, { unit }, "h7CfxFlux" .. n)
	X.log(server, battle, 20 + n, { X.name(unit) }, {})
end
K.flux = {
	onBattleStart = function(self, server, battle, unit) if unit:isAlive() and not unit:isGhost() then turnTo(server, battle, unit, 1) end end,
	onRoundStart = function(self, server, battle, unit)
		if not unit:isAlive() or unit:isGhost() then return end
		turnTo(server, battle, unit, X.value(unit, FLUX) % 5 + 1)
	end,
	onBeforeAttack = function(self, server, battle, unit, other, payload)
		if not payload.ranged and X.value(unit, FLUX) == 4 then X.drop(server, battle, unit, FKEY, { "ENEMY_DEFENCE_REDUCTION" }) end
	end,
	onAfterAttack = function(self, server, battle, unit, other, payload)
		local n = X.value(unit, FLUX)
		if not payload.ranged then
			if n == 4 and unit:isAlive() then
				X.drop(server, battle, unit, FKEY, { "ENEMY_DEFENCE_REDUCTION" })
				pierce(server, battle, unit, n)
			end
			return
		end
		local hit = X.hitTargets(battle, unit, payload)
		if HIT[n] == nil or #hit == 0 then return end
		local fx = {}
		for _, e in ipairs(hit) do fx[#fx + 1] = e.unit end
		X.anim(server, battle, fx, HIT[n])
		local alive = X.hitTargets(battle, unit, payload, true)
		if n == 1 then quake(self, server, battle, unit, alive, self.val or 2)
		elseif n == 2 then
			fx = {}
			for _, e in ipairs(alive) do
				if X.burn(server, battle, e.unit, X.dice(server, math.max(1, unit:getCount()), self.min or 2, self.max or 4), self.turns or 2) then fx[#fx + 1] = e.unit end
			end
			X.anim(server, battle, fx, "h7CfxBurn")
		elseif n == 3 then
			local seen, total = {}, 0
			fx = {}
			for _, e in ipairs(hit) do
				for _, u in ipairs(S.adjacentUnits(battle, e.unit, function(o) return o:getSide() == unit:getSide() and W.healable(o, true) end)) do
					if not seen[u:unitID()] then
						seen[u:unitID()] = true
						local v = W.heal(server, battle, u, X.dice(server, math.max(1, unit:getCount()), self.min or 2, self.max or 4))
						if v > 0 then total = total + v; fx[#fx + 1] = u end
					end
				end
			end
			X.anim(server, battle, fx, "h7CfxWave")
			if total > 0 then X.log(server, battle, 10, { X.name(unit) }, { total }) end
		elseif n == 5 then
			fx = {}
			for _, e in ipairs(alive) do
				if X.unluck(server, battle, e.unit, self.val or 2, self.turns or 2) then
					fx[#fx + 1] = e.unit
					X.log(server, battle, 9, { X.name(unit), X.name(e.unit) }, { self.val or 2 })
				end
			end
			X.anim(server, battle, fx, "h7CfxParanoia")
		end
	end,
}

-- ---- Ganesha, Shiva ----------------------------------------------------------------------------
local EARTH, ETYPES = "h7CfxEarthen", { "PRIMARY_SKILL", "STACK_HEALTH", "FIRST_STRIKE", "H7_CFX_EARTHEN_H7C" }
local GETS = ENUM.BonusDuration.stackGetsTurn
--- The engine removes the bonus when its next action starts; the top creature's health is then cut to the new maximum (never kills)
local function settle(self, server, battle, unit) if unit:isAlive() then X.clampHealth(server, battle, unit) end end
K.earthen = {
	onDefend = function(self, server, battle, unit)
		if not unit:isAlive() then return end
		X.drop(server, battle, unit, EARTH, ETYPES)
		local src = X.src(unit)
		local function add(d)
			d.stacking, d.duration, d.sourceType, d.sourceID = EARTH, GETS, ENUM.BonusSource.other, src
			server:addUnitBonus(battle, unit, d, false)
		end
		local full = unit:getFirstHPleft() >= unit:getMaxHealth()
		add({ type = "PRIMARY_SKILL", subtype = "primarySkill.defence", val = self.val or 22, hidden = true })
		add({ type = "STACK_HEALTH", val = self.hp or 22, hidden = true })
		add({ type = "FIRST_STRIKE", subtype = "damageTypeMelee", val = 0, hidden = true })
		add({ type = "H7_CFX_EARTHEN_H7C", val = self.val or 22 })
		local lost = unit:getMaxHealth() - unit:getFirstHPleft()
		if full and lost > 0 then
			local st = unit:copy(); st:heal(lost, ENUM.HealLevel.heal, ENUM.HealPower.permanent); server:changeUnit(battle, st, lost)
		end
		X.anim(server, battle, { unit }, "h7CfxStone")
		X.log(server, battle, 11, { X.name(unit) }, { self.val or 22, self.hp or 22 })
	end,
	onBeforeMove = settle, onBeforeAttack = settle, onWait = settle, onActionFinished = settle, onRoundStart = settle,
}
K.fleet = { onWait = function(self, server, battle, unit)
	if not unit:isAlive() then return end
	X.drop(server, battle, unit, "h7CfxFleet", { "STACKS_SPEED", "H7_CFX_FLEET_H7C" })
	X.add(server, battle, unit, { type = "STACKS_SPEED", val = self.val or 2, hidden = true }, "h7CfxFleet", 1)
	X.add(server, battle, unit, { type = "H7_CFX_FLEET_H7C", val = self.val or 2 }, "h7CfxFleet", 1)
	X.anim(server, battle, { unit }, "h7CfxWind")
	X.log(server, battle, 12, { X.name(unit) }, { self.val or 2 })
end }

K.cone = { onAfterAttack = function(self, server, battle, unit, other, payload)
	if payload.ranged or payload.isCounter or (payload.attackIndex or 0) ~= 0 or not unit:isAlive() then return end
	local main = payload.targets and payload.targets[1]
	local t = other or (main and main.unit)
	if t == nil then return end
	local n = unit:getCount()
	local hexes = X.cone(battle, unit, t)
	local list, seen = {}, {}
	local function put(u)
		if u ~= nil and not seen[u:unitID()] and S.canHit(battle, unit, u) then seen[u:unitID()] = true; list[#list + 1] = u end
	end
	for _, e in ipairs(X.hitTargets(battle, unit, payload, true)) do put(e.unit) end
	for _, h in ipairs(hexes) do put(battle:getUnitByPos(h, true)) end
	for _, u in ipairs(list) do X.strike(server, battle, unit, u, X.dice(server, n, self.min or 10, self.max or 10), "fire", "h7FireImpact", 33) end
	A.burnHexes(server, battle, unit, hexes, "h7AbFireBreathFlames", math.floor(((self.min or 10) + (self.max or 10)) / 2 * n), self.turns or 2,
		"h7/fx/h7FireBreathGround", "h7/fx/h7FireBreathGroundAppear")
	X.touch(server)
end }

-- ---- Prismatic Dragon, Quantum Dragon ----------------------------------------------------------
local function near(battle, unit) return #S.adjacentUnits(battle, unit, function(o) return S.canHit(battle, unit, o) end) end
K.amplify = { onWait = function(self, server, battle, unit)
	local n = unit:isAlive() and near(battle, unit) * (self.val or 1) or 0
	if n <= 0 then return end
	local key = "h7CfxAmp|" .. unit:unitID()
	X.drop(server, battle, unit, key, { "PRIMARY_SKILL", "H7_CFX_AMPLIFY_H7C" })
	X.add(server, battle, unit, { type = "PRIMARY_SKILL", subtype = "primarySkill.spellpower", val = n, propagator = "HERO", hidden = true }, key, 1)
	X.add(server, battle, unit, { type = "H7_CFX_AMPLIFY_H7C", val = n }, key, 1)
	X.anim(server, battle, { unit }, "h7CfxAmplify")
	X.log(server, battle, 13, { X.name(unit) }, { n })
end }
K.rift = { onBattleStart = function(self, server, battle, unit)
	for _, u in ipairs(X.allies(battle, unit, function(o) return not o:isClone() and not X.hooked(o, "rift") end)) do
		X.hook(server, battle, u, "rift", self.val or 25)
		X.add(server, battle, u, { type = "H7_CFX_RIFT_H7C", val = self.val or 25 }, "h7CfxRift")
	end
end }

-- ---- Elemental Alchemist, Faerie Dragon --------------------------------------------------------
K.attract = {
	onRoundStart = function(self, server, battle, unit) X.manaRound(server, battle, unit) end,
	onWait = function(self, server, battle, unit)
		local n = unit:isAlive() and near(battle, unit) * (self.val or 5) or 0
		if n <= 0 then return end
		X.anim(server, battle, { unit }, "h7CfxMana")
		X.mana(server, battle, unit, n)
	end,
}
K.mirror = { onBattleStart = function(self, server, battle, unit) X.watch(server, battle, unit, "mirror") end }

-- ---- Greater elementals ------------------------------------------------------------------------
K.shadow = { onAfterAttack = function(self, server, battle, unit, other, payload)
	local fx = {}
	for _, e in ipairs(X.hitTargets(battle, unit, payload, true)) do
		local u = e.unit
		if S.canHit(battle, unit, u) and not X.negImmune(u) and not S.schoolImmune(u, "dark") then
			if not X.has(u, "H7_CFX_SHADOW_H7C") then
				fx[#fx + 1] = u
				X.log(server, battle, 6, { X.name(unit), X.name(u) }, { self.val or 25 })
			end
			X.drop(server, battle, u, "h7CfxShadow", { "STACK_HEALTH", "H7_CFX_SHADOW_H7C" })
			X.add(server, battle, u, { type = "STACK_HEALTH", val = -(self.val or 25), valueType = ENUM.BonusValueType.percentToBase, hidden = true }, "h7CfxShadow", self.turns or 3)
			X.add(server, battle, u, { type = "H7_CFX_SHADOW_H7C", val = self.val or 25 }, "h7CfxShadow", self.turns or 3)
			X.clampHealth(server, battle, u)
		end
	end
	X.anim(server, battle, fx, "h7CfxShadow")
end }

local function explode(self, server, battle, unit, other, payload)
	local e = Script.ownEntry(self, unit, payload)
	if e == nil or (e.damage or 0) <= 0 or not unit:isAlive() then return end
	local list = S.adjacentUnits(battle, unit, function(o) return S.canHit(battle, unit, o) end)
	if #list == 0 then return end
	X.anim(server, battle, { unit }, "h7CfxExplosion")
	for _, u in ipairs(list) do X.strike(server, battle, unit, u, (self.val or 1) * unit:getCount(), "fire", nil, 5) end
end
K.explode = { onAfterAttacked = explode, onSpellHit = explode }

K.renew = { onRoundStart = function(self, server, battle, unit)
	if not unit:isAlive() or unit:isGhost() then return end
	local list = S.adjacentUnits(battle, unit, function(o) return o:getSide() == unit:getSide() and W.healable(o, false) end)
	list[#list + 1] = unit
	local total, fx = 0, {}
	for _, u in ipairs(list) do
		if A.markValue(u, "h7CfxRenewed") == nil then      -- auras of several stacks do not add up
			local v = W.heal(server, battle, u, (self.val or 4) * unit:getCount())
			if v > 0 then total = total + v; fx[#fx + 1] = u; A.setMark(server, battle, u, "h7CfxRenewed", 1, 1) end
		end
	end
	if total <= 0 then return end
	X.anim(server, battle, fx, "h7CfxRenewal")
	X.log(server, battle, 3, { X.name(unit) }, { total })
end }

local USED = "h7CfxShieldUsed"
K.shield = {
	onBattleStart = function(self, server, battle, unit)
		if unit:isAlive() then X.add(server, battle, unit, { type = "H7_CFX_SHIELD_H7C", val = 1 }, "h7CfxShield") end
	end,
	onBeforeAttacked = function(self, server, battle, unit)
		if A.markValue(unit, USED) == nil then L.preHit(server, battle, unit, "CfxShield", X.LINK) end
	end,
	onAfterAttacked = function(self, server, battle, unit, other, payload)
		local dealt, full = L.postHit(server, battle, unit, "CfxShield", X.LINK, payload, self)
		if dealt == nil or full <= 0 or not unit:isAlive() then return end
		A.setMark(server, battle, unit, USED, 1)
		X.drop(server, battle, unit, "h7CfxShield", { "H7_CFX_SHIELD_H7C" })
		X.anim(server, battle, { unit }, "h7CfxShield")
		L.settle(server, battle, unit, dealt, 0)
		X.log(server, battle, 4, { X.name(unit) }, { full })
	end,
	onSpellHit = function(self, server, battle, unit, other, payload)
		local e = Script.ownEntry(self, unit, payload)
		if A.markValue(unit, USED) ~= nil or e == nil or e.unitBefore == nil or not unit:isAlive() then return end
		local lost = e.unitBefore:getAvailableHealth() - unit:getAvailableHealth()
		if lost <= 0 then return end
		A.setMark(server, battle, unit, USED, 1)
		X.drop(server, battle, unit, "h7CfxShield", { "H7_CFX_SHIELD_H7C" })
		X.anim(server, battle, { unit }, "h7CfxShield")
		server:healUnit(battle, unit, lost, ENUM.HealLevel.resurrect, ENUM.HealPower.permanent)
		X.log(server, battle, 4, { X.name(unit) }, { lost })
	end,
}

for _, ev in ipairs({ "onBattleStart", "onRoundStart", "onBeforeMove", "onBeforeAttack", "onBeforeAttacked", "onAfterAttack", "onAfterAttacked",
	"onSpellHit", "onActionFinished", "onDefend", "onDeath" }) do
	Script[ev] = function(self, server, battle, unit, other, payload)
		local f = K[self.kind] and K[self.kind][ev]
		if f then
			f(self, server, battle, unit, other, payload or {})
			if ev:sub(1, 8) ~= "onBefore" then X.flush(server, battle) end
		end
	end
end
function Script:onWait(server, battle, unit)
	local t = K[self.kind]
	if t and t.wait then X.waitHook(server, battle, unit, t.wait) end
	if t and t.onWait then t.onWait(self, server, battle, unit); X.flush(server, battle) end
end
function Script:onUnitSpellcast(server, battle, unit)
	local k = K[self.kind] and K[self.kind].wait
	if k then A.noteNoSkipCast(server, battle, unit, k) end
end

return Script
