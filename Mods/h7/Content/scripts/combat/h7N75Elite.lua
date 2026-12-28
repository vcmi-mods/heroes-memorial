local Base = require("battleEvent/battleEvent")
local X = require("heroes-memorial.h7:combat/h7N75EliteLib")
local W = require("heroes-memorial.h7:combat/h7WarfareLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Heroes 7 memorial, new creatures of the seven factions, batch 2 (14 extra creatures): passive abilities, kind:
---   prophet   Prophetic Fortune (Archangel): after being hurt, luck +1 for all allies until the battle ends, does not add up
---   avenge    Heavenly Vengeance (Archangel): at the end of the action in which it first takes losses, all enemies take val x count light damage, once per battle
---   prayer    Shantiri Prayer (Shantiri Guard): repairs own constructs at the start of each round, val per creature, no resurrection
---   embalm    Embalming (Anoukis): after dealing damage, Embalming can be cast until the end of the next round (spells/h7N75Embalm)
---   afterlife Friend of Death (Wight): when wiped out, val% chance to rise at full strength, once per battle (registered as h7N75EliteR, before death reactions)
---   zombify   Zombify (Wight): living creatures it hits become undead for turns rounds
---   blood     Fresh Blood, Blood Drinker (Vampire Prince): marks adjacent living enemies at the start of each round, they take val x count dark damage every round;
---             when it hits a marked enemy it restores half% of the damage dealt, can resurrect
---   void      Void Purge (Oblivion Archon): when its action ends, adjacent enemies take val x count prime damage and get morale -1
---   fury      Battle Fury (Paokai): attack +1 and damage +1 at the start of each round, up to max stacks
---   frenzy    Frenzy (Paokai): speed +1 and luck +1 each time it takes losses, up to max stacks
---   soulward  Soul Ward (Sky Daughter): when it takes losses, val% chance to take half damage until the end of its next action
---   grudge    Barbarian Wrath (Sky Daughter): enemies that hit it are remembered for turns rounds, its own attacks on them are always lucky
---   pureblood Pure Blood (Unicorn): when wiped out, allies are untouched by enemy magic for turns rounds, once per battle
---   runes     Runic Empowerment (Rune Golem): double-wide allies gain attack and defence +1 per own rune, at most +max

local A, S = X.A, X.S
local K = {}

local function hurtNow(self, unit, payload)
	local e = Script.ownEntry(self, unit, payload)
	return e ~= nil and (e.damage or 0) > 0
end
local function present(unit) return unit:isAlive() and not unit:isGhost() end

-- ---- Archangel ---------------------------------------------------------------------------------
local function bless(self, server, battle, unit)
	local fx = X.allies(battle, unit, function(o) return not X.has(o, "H7_N75_PROPHET_H7C") end)
	if #fx == 0 then return end
	for _, u in ipairs(fx) do
		X.add(server, battle, u, { type = "LUCK", val = self.val or 1, hidden = true }, "h7N75Prophet")
		X.add(server, battle, u, { type = "H7_N75_PROPHET_H7C", val = self.val or 1 }, "h7N75Prophet")
	end
	X.anim(server, battle, fx, "h7N75Prophet")
	X.log(server, battle, 20, { X.name(unit) }, { self.val or 1 })
end
local function prophet(self, server, battle, unit, other, payload)
	if present(unit) and hurtNow(self, unit, payload) then bless(self, server, battle, unit) end
end
--- Health lost to other scripts (skills, damage over time) raises no event: compare total health with last time when an action ends or a round starts
local function prophetLate(self, server, battle, unit)
	local hp, was = unit:isAlive() and unit:getAvailableHealth() or 0, A.markValue(unit, "h7N75ProphetHP")
	if was ~= hp + 1 then A.setMark(server, battle, unit, "h7N75ProphetHP", hp + 1) end
	if was ~= nil and hp + 1 < was and present(unit) then bless(self, server, battle, unit) end
end
K.prophet = { onBattleStart = prophetLate, onAfterAttacked = prophet, onSpellHit = prophet, onActionFinished = prophetLate, onRoundStart = prophetLate }

local function avenge(self, server, battle, unit)
	if not X.lost(server, battle, unit, "h7N75AvengeN") or not present(unit) or A.markValue(unit, "h7N75Once_avenge") ~= nil then return end
	A.setMark(server, battle, unit, "h7N75Once_avenge", 1)
	local list, total, n = X.enemies(battle, unit), 0, unit:getCount()
	if #list == 0 then return end
	X.anim(server, battle, { unit }, "h7N75Avenge")
	X.anim(server, battle, list, "h7N75Smite")
	for _, u in ipairs(list) do total = total + X.strike(server, battle, unit, u, (self.val or 60) * n, "light") end
	if total > 0 then X.log(server, battle, 21, { X.name(unit) }, { total }) end
end
K.avenge = { onBattleStart = function(self, server, battle, unit) X.lost(server, battle, unit, "h7N75AvengeN") end, onActionFinished = avenge, onRoundStart = avenge }

-- ---- Shantiri Guard ----------------------------------------------------------------------------
K.prayer = { onRoundStart = function(self, server, battle, unit)
	if not present(unit) then return end
	local total, fx = 0, {}
	for _, u in ipairs(X.allies(battle, unit, X.construct)) do
		local v = W.heal(server, battle, u, (self.val or 9) * unit:getCount())
		if v > 0 then total = total + v; fx[#fx + 1] = u end
	end
	if total <= 0 then return end
	X.anim(server, battle, fx, "h7N75Prayer")
	X.log(server, battle, 22, { X.name(unit) }, { total })
end }

-- ---- Anoukis ------------------------------------------------------------------------------------
local EMB = "h7N75Embalm"
K.embalm = {
	onAfterAttack = function(self, server, battle, unit, other, payload)
		if present(unit) and #X.hitTargets(battle, unit, payload) > 0 then X.charge(server, battle, unit) end
	end,
}

-- ---- Wight -------------------------------------------------------------------------------------
K.afterlife = { onDeath = function(self, server, battle, unit)
	if unit:isAlive() or unit:isGhost() or not X.realUnit(unit) or A.markValue(unit, "h7N75Once_afterlife") ~= nil or X.sealed(unit) then return end
	if not A.roll(server, battle, unit, X.chance(unit, self.val or 20)) then return end
	A.setMark(server, battle, unit, "h7N75Once_afterlife", 1)
	server:healUnit(battle, unit, unit:getBaseAmount() * unit:getMaxHealth(), ENUM.HealLevel.resurrect, ENUM.HealPower.permanent)
	if not unit:isAlive() then return end
	X.anim(server, battle, { unit }, "h7N75Afterlife")
	X.log(server, battle, 23, { X.name(unit) }, { unit:getCount() })
	X.touch(server)
end }

K.zombify = { onAfterAttack = function(self, server, battle, unit, other, payload)
	if not present(unit) then return end
	local fx = {}
	for _, e in ipairs(X.hitTargets(battle, unit, payload, true)) do
		local u, turns = e.unit, self.turns or 2
		if X.has(u, "H7_N75_ZOMBIE_H7C") or X.living(u) and S.canHit(battle, unit, u) and not X.negImmune(u) then
			local new = not X.has(u, "H7_N75_ZOMBIE_H7C")
			X.drop(server, battle, u, "h7N75Zombie", { "UNDEAD", "SPELL_DAMAGE_REDUCTION", "H7_N75_ZOMBIE_H7C" })
			X.add(server, battle, u, { type = "UNDEAD", val = 0, hidden = true }, "h7N75Zombie", turns)
			X.add(server, battle, u, { type = "SPELL_DAMAGE_REDUCTION", subtype = X.LIGHT, val = -25, hidden = true }, "h7N75Zombie", turns)
			X.add(server, battle, u, { type = "H7_N75_ZOMBIE_H7C", val = 1 }, "h7N75Zombie", turns)
			if new then fx[#fx + 1] = u; X.log(server, battle, 24, { X.name(unit), X.name(u) }, {}) end
		end
	end
	X.anim(server, battle, fx, "h7N75Zombie")
end }

-- ---- Vampire Prince ----------------------------------------------------------------------------
K.blood = {
	onRoundStart = function(self, server, battle, unit)
		if not present(unit) then return end
		local fx = {}
		for _, u in ipairs(S.adjacentUnits(battle, unit, function(o) return S.canHit(battle, unit, o) and X.living(o) and not X.negImmune(o) and not S.schoolImmune(o, "dark") end)) do
			local new = not X.has(u, "H7_N75_BLOOD_H7C")
			X.dot(server, battle, unit, u, "blood", (self.val or 9) * unit:getCount(), self.turns or 3)
			if new then fx[#fx + 1] = u; X.log(server, battle, 25, { X.name(unit), X.name(u) }, {}) end
		end
		X.anim(server, battle, fx, "h7N75Blood")
	end,
	onAfterAttack = function(self, server, battle, unit, other, payload)
		if not present(unit) then return end
		local dealt = 0
		for _, e in ipairs(X.hitTargets(battle, unit, payload)) do if X.has(e.unit, "H7_N75_BLOOD_H7C") then dealt = dealt + e.damage end end
		local amount, level = X.AB.reviveHeal(unit, math.floor(dealt * (self.half or 50) / 100))
		if amount <= 0 or unit:getAvailableHealth() >= unit:getTotalHealth() then return end
		local healed = server:healUnit(battle, unit, amount, level, ENUM.HealPower.permanent) or 0
		if healed <= 0 then return end
		X.anim(server, battle, { unit }, "h7N75Drink")
		X.log(server, battle, 26, { X.name(unit) }, { healed })
	end,
}

-- ---- Oblivion Archon --------------------------------------------------------------------------
K.void = {
	onActionFinished = function(self, server, battle, unit, other)
		if not X.turnEnded(server, battle, unit, other, "h7N75VoidWait") or not present(unit) then return end
		local list = S.adjacentUnits(battle, unit, function(o) return S.canHit(battle, unit, o) end)
		X.anim(server, battle, list, "h7N75Void")
		for _, u in ipairs(list) do
			X.strike(server, battle, unit, u, (self.val or 15) * unit:getCount(), "prime", nil, 27)
			if u:isAlive() and not X.negImmune(u) and not X.schoolWard(u, "prime") then
				X.drop(server, battle, u, "h7N75Void", { "MORALE", "H7_N75_VOID_H7C" })
				X.add(server, battle, u, { type = "MORALE", val = -1, hidden = true }, "h7N75Void", 2)
				X.add(server, battle, u, { type = "H7_N75_VOID_H7C", val = 1 }, "h7N75Void", 2)
			end
		end
	end,
	wait = "h7N75VoidWait",
}

-- ---- Breeder / Paokai --------------------------------------------------------------------
local function fury(self, server, battle, unit)
	local n = X.value(unit, "H7_N75_FURY_H7C")
	if not present(unit) or n >= (self.max or 5) then return end
	n = n + 1
	X.drop(server, battle, unit, "h7N75Fury", { "PRIMARY_SKILL", "CREATURE_DAMAGE", "H7_N75_FURY_H7C" })
	X.add(server, battle, unit, { type = "PRIMARY_SKILL", subtype = "primarySkill.attack", val = n, hidden = true }, "h7N75Fury")
	X.add(server, battle, unit, { type = "CREATURE_DAMAGE", subtype = "creatureDamageBoth", val = n, hidden = true }, "h7N75Fury")
	X.add(server, battle, unit, { type = "H7_N75_FURY_H7C", val = n }, "h7N75Fury")
	if n > 1 then X.anim(server, battle, { unit }, "h7N75Fury") end
end
K.fury = { onBattleStart = fury, onRoundStart = fury }

local function frenzy(self, server, battle, unit)
	if not X.lost(server, battle, unit, "h7N75FrenzyN") or not present(unit) then return end
	local n = X.value(unit, "H7_N75_FRENZY_H7C")
	if n >= (self.max or 3) then return end
	n = n + 1
	X.drop(server, battle, unit, "h7N75Frenzy", { "STACKS_SPEED", "LUCK", "H7_N75_FRENZY_H7C" })
	X.add(server, battle, unit, { type = "STACKS_SPEED", val = n, hidden = true }, "h7N75Frenzy")
	X.add(server, battle, unit, { type = "LUCK", val = n, hidden = true }, "h7N75Frenzy")
	X.add(server, battle, unit, { type = "H7_N75_FRENZY_H7C", val = n }, "h7N75Frenzy")
	X.anim(server, battle, { unit }, "h7N75Fury")
	X.log(server, battle, 28, { X.name(unit) }, { n })
end
K.frenzy = { onBattleStart = function(self, server, battle, unit) X.lost(server, battle, unit, "h7N75FrenzyN") end, onActionFinished = frenzy, onRoundStart = frenzy }

-- ---- Sky Daughter --------------------------------------------------------------------------
local function soulward(self, server, battle, unit, other)
	if not X.lost(server, battle, unit, "h7N75SoulN") or not present(unit) or X.has(unit, "H7_N75_SOULWARD_H7C") then return end
	if not A.roll(server, battle, unit, X.chance(unit, self.val or 30)) then return end
	X.soulWard(server, battle, unit, other ~= nil and other:unitID() == unit:unitID())
	X.anim(server, battle, { unit }, "h7N75Soul")
end
K.soulward = { onBattleStart = function(self, server, battle, unit) X.lost(server, battle, unit, "h7N75SoulN") end, onActionFinished = soulward, onRoundStart = soulward }

local GL = "h7N75GrudgeLuck"
local function calm(server, battle, unit) X.drop(server, battle, unit, GL, { "NO_LUCK", "PERCENTAGE_DAMAGE_BOOST" }) end
K.grudge = {
	onAfterAttacked = function(self, server, battle, unit, other, payload)
		if other == nil or not other:isAlive() or not present(unit) or not S.canHit(battle, unit, other) or not hurtNow(self, unit, payload) then return end
		local new = not X.has(other, "H7_N75_GRUDGE_H7C")
		X.drop(server, battle, other, "h7N75Grudge", { "H7_N75_GRUDGE_H7C" })
		X.add(server, battle, other, { type = "H7_N75_GRUDGE_H7C", val = 1 }, "h7N75Grudge", self.turns or 3)
		if new then X.log(server, battle, 29, { X.name(unit), X.name(other) }, {}) end
	end,
	onBeforeAttack = function(self, server, battle, unit, other, payload)
		calm(server, battle, unit)
		if other == nil or payload.isCounter or not unit:isAlive() or not battle:isHostile(unit, other) or not X.has(other, "H7_N75_GRUDGE_H7C") then return end
		X.add(server, battle, unit, { type = "NO_LUCK", val = 0, hidden = true }, GL, 1)      -- guaranteed luck: damage is doubled, and real luck is suppressed so it does not double twice
		X.damagePct(server, battle, unit, 100, GL, 1)
		if server:describeChanges() then server:showBattleAnimation(battle, { { unit = unit } }, "C09SPA0", "GOODLUCK", 1.0, true) end
		X.log(server, battle, 30, { X.name(unit), X.name(other) }, {})
	end,
	onAfterAttack = function(self, server, battle, unit) calm(server, battle, unit) end,
}

-- ---- Unicorn -----------------------------------------------------------------------------------
K.pureblood = { onDeath = function(self, server, battle, unit)
	if unit:isAlive() or unit:isGhost() or not X.realUnit(unit) or A.markValue(unit, "h7N75Once_pure") ~= nil then return end
	A.setMark(server, battle, unit, "h7N75Once_pure", 1)
	local list, turns = X.allies(battle, unit), self.turns or 2
	if #list == 0 then return end
	for _, u in ipairs(list) do
		X.drop(server, battle, u, "h7N75Pure", { "NEGATIVE_EFFECTS_IMMUNITY", "H7_N75_PURE_H7C" })
		X.add(server, battle, u, { type = "NEGATIVE_EFFECTS_IMMUNITY", subtype = "spellSchool.any", val = 0, hidden = true }, "h7N75Pure", turns)
		X.add(server, battle, u, { type = "H7_N75_PURE_H7C", val = 1 }, "h7N75Pure", turns)
	end
	X.anim(server, battle, list, "h7N75Pure")
	X.log(server, battle, 31, { X.name(unit) }, { turns })
end }

-- ---- Rune Golem -------------------------------------------------------------------------------
local RK = "h7N75Runes"
--- Lasts 2 rounds and is renewed each round by the golem with the lowest id: if the golem changes form or leaves, the bonus is gone a round later
local function runes(self, server, battle, unit, renew)
	if unit:isGhost() then return end
	local all, first = X.allies(battle, unit, function(o) return X.has(o, "H7_N75_RUNER_H7C") end), nil
	for _, o in ipairs(all) do if first == nil or o:unitID() < first then first = o:unitID() end end
	local alive = #all > 0
	if alive and first ~= unit:unitID() then return end
	local n = alive and math.min(self.max or 5, X.runeCount(battle, unit:getSide())) or 0
	for _, u in ipairs(X.allies(battle, unit, function(o) return o:getCreature():isDoubleWide() end)) do
		local have = X.value(u, "H7_N75_RUNED_H7C")
		if have ~= n or renew and n > 0 then
			X.drop(server, battle, u, RK, { "PRIMARY_SKILL", "H7_N75_RUNED_H7C" })
			if n > 0 then
				for _, s in ipairs({ "attack", "defence" }) do X.add(server, battle, u, { type = "PRIMARY_SKILL", subtype = "primarySkill." .. s, val = n, hidden = true }, RK, 2) end
				X.add(server, battle, u, { type = "H7_N75_RUNED_H7C", val = n }, RK, 2)
			end
			if n > have then X.anim(server, battle, { u }, "h7N75Runed") end
		end
	end
end
local function runesNow(self, server, battle, unit) runes(self, server, battle, unit, false) end
K.runes = { onBattleStart = runesNow, onRoundStart = function(self, server, battle, unit) runes(self, server, battle, unit, true) end, onActionFinished = runesNow, onDeath = runesNow }

for _, ev in ipairs({ "onBattleStart", "onRoundStart", "onBeforeAttack", "onAfterAttack", "onAfterAttacked", "onSpellHit", "onActionFinished", "onDeath" }) do
	Script[ev] = function(self, server, battle, unit, other, payload)
		local f = K[self.kind] and K[self.kind][ev]
		if f then
			f(self, server, battle, unit, other, payload or {})
			if ev ~= "onBeforeAttack" then X.flush(server, battle) end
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
