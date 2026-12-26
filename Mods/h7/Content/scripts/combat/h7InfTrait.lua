local Base = require("battleEvent/battleEvent")
local X = require("heroes-memorial.h7:combat/h7InfLib")
local W = require("heroes-memorial.h7:combat/h7WarfareLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- H7 memorial, Inferno (7.5): passive creature abilities, kind:
---   claw      Cursed Claws (Horned Demon, Horned Overseer): wounded living targets cannot regain health or be resurrected for `turns` turns
---   kiss      Last Kiss (Seductress, Lilim): after a shot wipes out an enemy stack the next attack is a guaranteed lucky strike, until the end of its next turn
---   predator  Predator (Spider, Tarantula): with hero Power ≥ need, Health +val%, and it shoots a webbed enemy once when that enemy's action ends (resolved in h7InfState, web)
---   support   Military Support (Rampager, Ravager): gives supportHit to the own war machines at battle start
---   supportHit the war machine half: the first hit on an enemy each round adds Rampager count x (1-4, by the hero's best of Artillery, Ballistics, First Aid) damage
---   enrage    Enrage! (Ravager): when wounded by an enemy, all friendly stacks get Defense +val for `turns` turns; refreshes, does not add up
---   pact      secret ability of Infernal Healing (Ifrit, Ifrit Sultan): with hero Attack ≥ need, Health +val%, and hitting with a shot heals friends next to the target by heal x count
---   sear      Searing Strike (Devil, Arch Devil): a critical hit sets the main target on fire for `turns` turns, val x count per turn; not repeated while it burns
---   venge     the list for Vengeance (Arch Devil): remembers enemies that damaged it (used in spells/h7InfSkill)
---   empower   Fiery Empowerment (Magog): each one that dies gives the hero +1 Power for the battle; at most +max per side
---   convert   Abyssal Conversion (Nosferatu): each enemy creature it kills adds +1 to every own Horned Demon and Horned Overseer stack (may exceed the starting count, gone after battle)

local A, S = X.A, X.S
local D = ENUM.BonusDuration
local K = {}

-- ---- Cursed Claws ------------------------------------------------------------------------------
K.claw = { onAfterAttack = function(self, server, battle, unit, other, payload)
	for _, e in ipairs(X.hitTargets(battle, unit, payload, true)) do
		if X.living(e.unit) and not X.negImmune(e.unit) then
			local new = X.healCut(e.unit) < 100
			X.noHeal(server, battle, e.unit, 100, self.turns or 2)
			if new then X.log(server, battle, 1, { X.name(e.unit) }, { self.turns or 2 }) end
		end
	end
end }

-- ---- Last Kiss ---------------------------------------------------------------------------------
local KISS, LUCK = "h7InfKiss", "h7InfKissLuck"
local function clearLuck(server, battle, unit) X.drop(server, battle, unit, LUCK, { "NO_LUCK", "PERCENTAGE_DAMAGE_BOOST" }) end
K.kiss = {
	onBeforeAttack = function(self, server, battle, unit, other)
		clearLuck(server, battle, unit)
		if other == nil or not unit:isAlive() or not X.has(unit, "H7_INF_KISS_H7C") then return end
		X.add(server, battle, unit, { type = "NO_LUCK", val = 0, hidden = true }, LUCK, 1)
		X.add(server, battle, unit, { type = "PERCENTAGE_DAMAGE_BOOST", subtype = "damageTypeMelee", val = 100, hidden = true }, LUCK, 1)
		X.add(server, battle, unit, { type = "PERCENTAGE_DAMAGE_BOOST", subtype = "damageTypeRanged", val = 100, hidden = true }, LUCK, 1)
		if server:describeChanges() then server:showBattleAnimation(battle, { { unit = unit } }, "C09SPA0", "GOODLUCK", 1.0, true) end
		X.log(server, battle, 3, { X.name(unit) }, {})
	end,
	onAfterAttack = function(self, server, battle, unit, other, payload)
		if A.byStacking(unit, "NO_LUCK", LUCK):size() > 0 then
			clearLuck(server, battle, unit)
			X.drop(server, battle, unit, KISS, { "H7_INF_KISS_H7C" })
		end
		if not payload.ranged or not unit:isAlive() then return end
		for _, e in ipairs(X.hitTargets(battle, unit, payload)) do
			if not e.unit:isAlive() and X.realUnit(e.unit) then
				X.drop(server, battle, unit, KISS, { "H7_INF_KISS_H7C" })
				X.add(server, battle, unit, { type = "H7_INF_KISS_H7C", val = 1 }, KISS, 2)
				if not payload.isCounter then A.setMark(server, battle, unit, "h7InfKissFresh", 1, 1) end
				X.log(server, battle, 4, { X.name(unit) }, {})
				return
			end
		end
	end,
	onActionFinished = function(self, server, battle, unit, other)
		if not X.turnEnded(server, battle, unit, other, "h7InfKissWait") then return end
		if A.markValue(unit, "h7InfKissFresh") ~= nil then A.clearMark(server, battle, unit, "h7InfKissFresh")
		else X.drop(server, battle, unit, KISS, { "H7_INF_KISS_H7C" }) end
	end,
	wait = "h7InfKissWait",
}

-- ---- Predator, secret ability of Infernal Healing ----------------------------------------------
local function secret(self, server, battle, unit, stat)
	if not unit:isAlive() or X.heroStat(unit, stat) < (self.need or 10) then return end
	X.moreHealth(server, battle, unit, self.val or 10, "h7InfSecret")
	X.add(server, battle, unit, { type = "H7_INF_SECRET_H7C", val = self.val or 10 }, "h7InfSecret")
	X.log(server, battle, 5, { X.name(unit) }, { self.val or 10 })
	X.refresh(server, battle)
end
K.predator = { onBattleStart = function(self, server, battle, unit) secret(self, server, battle, unit, "spellpower") end }
K.pact = {
	onBattleStart = function(self, server, battle, unit) secret(self, server, battle, unit, "attack") end,
	onAfterAttack = function(self, server, battle, unit, other, payload)
		if not payload.ranged or other == nil or not unit:isAlive() or not X.has(unit, "H7_INF_SECRET_H7C") then return end
		local total, fx = 0, {}
		for _, u in ipairs(S.adjacentUnits(battle, other, function(o) return o:getSide() == unit:getSide() and W.healable(o, true) end)) do
			local v = W.heal(server, battle, u, (self.heal or 3) * unit:getCount())
			if v > 0 then total = total + v; table.insert(fx, u) end
		end
		if total <= 0 then return end
		X.anim(server, battle, fx, "h7InfHeal")
		X.log(server, battle, 6, { X.name(unit) }, { total })
		X.refresh(server, battle)
	end,
}

-- ---- Military Support --------------------------------------------------------------------------
local function supportOf(battle, side)
	local total = 0
	for _, u in ipairs(battle:getUnitsIf(function(o) return o:isAlive() and not o:isGhost() and o:getSide() == side and X.has(o, "H7_INF_SUPPORT_H7C") end)) do
		local lv = 0
		for _, s in ipairs({ "artillery", "ballistics", "firstAid" }) do lv = math.max(lv, W.skill(u, s)) end
		total = total + u:getCount() * (1 + math.min(3, lv))
	end
	return total
end
K.support = { onBattleStart = function(self, server, battle, unit)
	for _, m in ipairs(battle:getUnitsIf(function(o)
		return o:isAlive() and not o:isGhost() and not o:isTurret() and o:getSide() == unit:getSide() and X.has(o, "SIEGE_WEAPON")
	end)) do
		if A.byStacking(m, "BATTLE_EVENT_TRIGGER", "h7InfSupport"):size() == 0 then
			X.add(server, battle, m, { type = "BATTLE_EVENT_TRIGGER", subtype = X.MOD .. ":h7InfTrait", val = 0, hidden = true,
				addInfo = { kind = "supportHit" } }, "h7InfSupport")
		end
	end
end }
K.supportHit = { onAfterAttack = function(self, server, battle, unit, other, payload)
	if A.markValue(unit, "h7InfSupportUsed") ~= nil then return end
	local hit = X.hitTargets(battle, unit, payload, true)
	if #hit == 0 then return end
	local v = supportOf(battle, unit:getSide())
	if v <= 0 then return end
	A.setMark(server, battle, unit, "h7InfSupportUsed", 1, 1)
	local t = hit[1].unit
	local name = X.name(t)
	local dealt, killed = A.hit(server, battle, t, v)
	X.log(server, battle, 7, { X.name(unit), name }, { dealt or 0 })
	if (killed or 0) > 0 and server:describeChanges() then A.perish(server, battle, t, killed) end
end }

-- ---- Enrage! -----------------------------------------------------------------------------------
K.enrage = { onAfterAttacked = function(self, server, battle, unit, other, payload)
	local e = Script.ownEntry(self, unit, payload)
	if other == nil or e == nil or (e.damage or 0) <= 0 or not battle:isHostile(unit, other) then return end
	local list = X.allies(battle, unit)
	for _, u in ipairs(list) do
		X.drop(server, battle, u, "h7InfRage", { "PRIMARY_SKILL", "H7_INF_RAGE_H7C" })
		X.add(server, battle, u, { type = "PRIMARY_SKILL", subtype = "primarySkill.defence", val = self.val or 8, hidden = true }, "h7InfRage", self.turns or 2)
		X.add(server, battle, u, { type = "H7_INF_RAGE_H7C", val = self.val or 8 }, "h7InfRage", self.turns or 2)
	end
	if #list > 0 and A.markValue(unit, "h7InfRageShown") == nil then
		A.setMark(server, battle, unit, "h7InfRageShown", 1, 1)
		X.anim(server, battle, { unit }, "h7InfRage")
		X.log(server, battle, 8, { X.name(unit) }, { self.val or 8 })
	end
end }

-- ---- Searing Strike ----------------------------------------------------------------------------
K.sear = {
	onAfterAttack = function(self, server, battle, unit, other, payload)
		if other == nil or not unit:isAlive() or not S.canHit(battle, unit, other) or X.burning(other) then return end
		local ok = false
		for _, e in ipairs(X.hitTargets(battle, unit, payload, true)) do ok = ok or e.unit:unitID() == other:unitID() end
		if not ok or not S.crit(server, battle, unit) then return end
		if X.burn(server, battle, other, (self.val or 8) * unit:getCount(), self.turns or 3) then
			X.anim(server, battle, { other }, "sfBurning")
			X.log(server, battle, 9, { X.name(unit), X.name(other) }, { self.turns or 3 })
		end
	end,
}

-- ---- The list for Vengeance --------------------------------------------------------------------
local function remember(server, battle, unit, other)
	if other == nil or not battle:isHostile(unit, other) then return end
	local key = "h7InfVenge|" .. unit:unitID()
	if A.markValue(other, key) == nil then A.setMark(server, battle, other, key, 1) end
end
K.venge = {
	onAfterAttacked = function(self, server, battle, unit, other, payload)
		local e = Script.ownEntry(self, unit, payload)
		if e ~= nil and (e.damage or 0) > 0 then remember(server, battle, unit, other) end
	end,
	onSpellHit = function(self, server, battle, unit, other, payload)
		local ok, dmg = pcall(function() return payload.spell:isDamage() end)
		if ok and dmg then remember(server, battle, unit, other) end
	end,
}

-- ---- Fiery Empowerment -------------------------------------------------------------------------
local function losses(self, server, battle, unit)
	if unit:isGhost() then return end
	local last, now = A.markValue(unit, "h7InfEmpN"), unit:isAlive() and unit:getCount() or 0
	if last == nil then last = unit:getBaseAmount() end
	if last ~= now then A.setMark(server, battle, unit, "h7InfEmpN", now) end
	if now >= last then return end
	local have = X.value(unit, "H7_INF_EMPOWER_H7C")
	local n = math.min(last - now, (self.max or 10) - have)
	if n <= 0 then return end
	local key = "h7InfEmp:" .. unit:unitID() .. ":" .. have
	X.add(server, battle, unit, { type = "H7_INF_EMPOWER_H7C", val = n, propagator = "HERO", hidden = true }, key)
	X.add(server, battle, unit, { type = "PRIMARY_SKILL", subtype = "primarySkill.spellpower", val = n, propagator = "HERO", hidden = true }, key)
	X.log(server, battle, 10, { unit:getCreature():getNameTextID(2) }, { n })
end
K.empower = { onAfterAttacked = losses, onAfterAttack = losses, onSpellHit = losses, onActionFinished = losses, onRoundStart = losses, onDeath = losses }

-- ---- Abyssal Conversion ------------------------------------------------------------------------
--- Whether it is a real casualty: war machines, towers, summons and clones do not count
K.convert = { onAfterAttack = function(self, server, battle, unit, other, payload)
	local n = 0
	for _, e in ipairs(X.hitTargets(battle, unit, payload)) do if X.realUnit(e.unit) then n = n + (e.killed or 0) end end
	if n <= 0 then return end
	local fx = {}
	for _, u in ipairs(X.allies(battle, unit, function(o) return X.DEMONS[X.kindOf(o)] == true end)) do
		server:healUnit(battle, u, n * u:getMaxHealth(), ENUM.HealLevel.overheal, ENUM.HealPower.oneBattle)
		table.insert(fx, u)
		X.log(server, battle, 11, { X.name(unit), X.name(u) }, { n })
	end
	if #fx > 0 then X.anim(server, battle, fx, "sfSummonElemental"); X.refresh(server, battle) end
end }

for _, ev in ipairs({ "onBattleStart", "onRoundStart", "onBeforeAttack", "onAfterAttack", "onAfterAttacked", "onSpellHit", "onActionFinished", "onDeath" }) do
	Script[ev] = function(self, server, battle, unit, other, payload)
		local f = K[self.kind] and K[self.kind][ev]
		if f then f(self, server, battle, unit, other, payload or {}) end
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
