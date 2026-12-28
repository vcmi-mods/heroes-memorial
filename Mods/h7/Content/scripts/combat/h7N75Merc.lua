local Base = require("battleEvent/battleEvent")
local X = require("heroes-memorial.h7:combat/h7N75EliteLib")
local W = require("heroes-memorial.h7:combat/h7WarfareLib")
local INF = require("heroes-memorial.h7:combat/h7InfLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Heroes 7 memorial, mercenary camp neutrals (7.5): passive abilities, kind:
---   shadowson Child of Darkness (Shadow Panther): when it walks, every enemy it passes takes val x count dark damage, once per round each
---   lonewolf  Lone Wolf (Pirate Captain): with no ally adjacent, health +val% and speed +speed, taken back when an ally comes close
---   guard     Dark Guard (Black Knight): takes back expired protection (cast in spells/h7N75MercPower)
---   predator  Predator (Tiger): val% chance to gain 1 creature after a melee kill, kept after battle, at most max per battle
---   contagion Contagion (Werewolf): after a lucky strike, the enemy hero's spells cost val more mana until the end of the next round
---   vamphate  Vampire Hatred (Werewolf): +val% damage against vampires, vampires it hits cannot heal for turns rounds
---   revive    Earthen Revival (Sylvan Princess and Queen): after being hurt, val% chance to restore heal health, no resurrection
---   holyheal  Holy Healing (Sea Queen, Sea Amazon): at the start of each round every adjacent ally restores val x count, no resurrection
---   excite    Excitement (Moloch): speed +val after being hurt, for turns rounds
---   fatal     Fatal Strike (Moloch): the prepared melee attack deals val x count fire damage instead

local A, S = X.A, X.S
local K = {}

local function present(unit) return unit:isAlive() and not unit:isGhost() end
local function hurtNow(self, unit, payload)
	local e = Script.ownEntry(self, unit, payload)
	if e == nil or (e.damage or 0) > 0 then return e ~= nil end
	local ok, lost = pcall(function() return e.unitBefore:getAvailableHealth() - unit:getAvailableHealth() end)
	return ok and lost > 0
end

-- ---- Shadow panther ----------------------------------------------------------------------------
local FROM = "h7N75CrossFrom"
K.shadowson = {
	onBeforeMove = function(self, server, battle, unit)
		local p = present(unit) and unit:getPosition() or nil
		if p ~= nil and p:isValid() then A.setMark(server, battle, unit, FROM, A.hexIndex(p) + 1, 1) end
	end,
	onAfterMove = function(self, server, battle, unit)
		local from = A.markValue(unit, FROM)
		if from == nil then return end
		A.clearMark(server, battle, unit, FROM)
		if not present(unit) then return end
		local all, stop, list, seen = A.hexTable(battle), unit:getPosition(), {}, {}
		local start = all[from - 1]
		if start == nil or stop == nil then return end
		for i = 1, A.hexDistance(start, stop) - 1 do
			local h = all[A.lineIndex(start, stop, i)]
			local u = h and battle:getUnitByPos(h, true)
			if u ~= nil and not seen[u:unitID()] and S.canHit(battle, unit, u) and A.markValue(u, "h7N75Crossed") == nil then
				seen[u:unitID()] = true
				list[#list + 1] = u
			end
		end
		for _, u in ipairs(list) do
			A.setMark(server, battle, u, "h7N75Crossed", 1, 1)
			X.strike(server, battle, unit, u, (self.val or 1) * unit:getCount(), "dark", "h7N75Cross", 56)
		end
	end,
}

-- ---- Pirate Captain ----------------------------------------------------------------------------
local LONE = "h7N75Lone"
local function lone(self, server, battle, unit)
	if not present(unit) then return end
	local want = #S.adjacentUnits(battle, unit, function(o) return not battle:isHostile(unit, o) and not X.has(o, "SIEGE_WEAPON") end) == 0
	if want == X.has(unit, "H7_N75_LONE_H7C") then return end
	if want then
		X.swell(server, battle, unit, self.val or 15, LONE)
		X.add(server, battle, unit, { type = "STACKS_SPEED", val = self.speed or 1, hidden = true }, LONE)
		X.add(server, battle, unit, { type = "H7_N75_LONE_H7C", val = self.val or 15 }, LONE)
	else
		X.drop(server, battle, unit, LONE, { "STACK_HEALTH", "STACKS_SPEED", "H7_N75_LONE_H7C" })
		X.clampHealth(server, battle, unit)
	end
	X.touch(server)
end
K.lonewolf = { onBattleStart = lone, onRoundStart = lone, onActionFinished = lone }

-- ---- Black Knight ------------------------------------------------------------------------------
K.guard = {
	onRoundStart = function(self, server, battle, unit)      -- when it expires or is dispelled the engine removes the bonus; clean up here
		if unit:isAlive() and not X.has(unit, "H7_N75_PROTECT_H7C") then X.endProtect(server, battle, unit) end
	end,
	onDeath = function(self, server, battle, unit) if not unit:isAlive() then X.endProtect(server, battle, unit) end end,
}

-- ---- Tiger -------------------------------------------------------------------------------------
local FED = "h7N75Once_predator"
K.predator = { onAfterAttack = function(self, server, battle, unit, other, payload)
	if payload.ranged or not present(unit) or not X.realUnit(unit) or X.sealed(unit) then return end      -- no extra units while the Ring of Oblivion is present
	local fed, prey = A.markValue(unit, FED) or 0, false
	if fed >= (self.max or 3) then return end
	for _, e in ipairs(X.hitTargets(battle, unit, payload)) do if (e.killed or 0) > 0 and X.realUnit(e.unit) then prey = true end end
	if not prey or not A.roll(server, battle, unit, X.chance(unit, self.val or 35)) then return end
	A.setMark(server, battle, unit, FED, fed + 1)
	server:healUnit(battle, unit, unit:getMaxHealth(), ENUM.HealLevel.overheal, ENUM.HealPower.permanent)
	X.anim(server, battle, { unit }, "h7N75Predator")
	X.log(server, battle, 57, { X.name(unit) }, { 1 })
	X.touch(server)
end }

-- ---- Werewolf ----------------------------------------------------------------------------------
K.contagion = { onAfterAttack = function(self, server, battle, unit, other, payload)
	if not present(unit) or #X.hitTargets(battle, unit, payload) == 0 or not S.crit(server, battle, unit) then return end
	X.drop(server, battle, unit, "h7N75Contagion", { "CHANGES_SPELL_COST_FOR_ENEMY", "H7_N75_CONTAGION_H7C" })
	X.add(server, battle, unit, { type = "CHANGES_SPELL_COST_FOR_ENEMY", val = self.val or 5, hidden = true }, "h7N75Contagion", 2)
	X.add(server, battle, unit, { type = "H7_N75_CONTAGION_H7C", val = self.val or 5 }, "h7N75Contagion", 2)
	X.anim(server, battle, { unit }, "h7N75Contagion")
	X.log(server, battle, 58, { X.name(unit) }, { self.val or 5 })
end }

--- Vampires: creatures with vampire or nosferatu in the name; for other mods, undead with innate life steal
local function vampire(u)
	local key = X.kindOf(u):lower()
	if key:find("vampire", 1, true) or key:find("nosferatu", 1, true) then return true end
	if not X.has(u, "UNDEAD") then return false end
	if X.has(u, "LIFE_DRAIN") then return true end
	local list = u:getBonuses({ type = "BATTLE_EVENT_TRIGGER" })
	for i = 1, list:size() do
		local b = list:getBonus(i)
		if tostring(b:getSubtype() or ""):match("([^:]+)$") == "lifeDrain" and b:getSource() == ENUM.BonusSource.creatureAbility then return true end
	end
	return false
end
local HATE = "h7N75VampHate"
local function calm(server, battle, unit) X.drop(server, battle, unit, HATE, { "PERCENTAGE_DAMAGE_BOOST" }) end
K.vamphate = {
	onBeforeAttack = function(self, server, battle, unit, other)
		calm(server, battle, unit)
		if other ~= nil and unit:isAlive() and battle:isHostile(unit, other) and vampire(other) then X.damagePct(server, battle, unit, self.val or 100, HATE, 1) end
	end,
	onAfterAttack = function(self, server, battle, unit, other, payload)
		calm(server, battle, unit)
		local fx = {}
		for _, e in ipairs(X.hitTargets(battle, unit, payload, true)) do
			if vampire(e.unit) then
				if INF.healCut(e.unit) < 100 then X.log(server, battle, 59, { X.name(unit), X.name(e.unit) }, {}) end
				INF.noHeal(server, battle, e.unit, 100, self.turns or 2, "h7N75VampNoHeal")
				fx[#fx + 1] = e.unit
			end
		end
		X.anim(server, battle, fx, "h7N75VampHate")
	end,
}

-- ---- Dryad princess and queen ------------------------------------------------------------------
local function revive(self, server, battle, unit, other, payload)
	if not present(unit) or not hurtNow(self, unit, payload) or unit:getFirstHPleft() >= unit:getMaxHealth() then return end
	if not A.roll(server, battle, unit, X.chance(unit, self.val or 30)) then return end
	local got = W.heal(server, battle, unit, self.heal or 95)
	if got <= 0 then return end
	X.anim(server, battle, { unit }, "h7N75Revive")
	X.log(server, battle, 60, { X.name(unit) }, { got })
end
K.revive = { onAfterAttacked = revive, onSpellHit = revive }

-- ---- Sea Queen, Sea Amazon ---------------------------------------------------------------------
K.holyheal = { onRoundStart = function(self, server, battle, unit)
	if not present(unit) then return end
	local total, fx = 0, {}
	for _, u in ipairs(S.adjacentUnits(battle, unit, function(o) return o:getSide() == unit:getSide() and W.healable(o, false) end)) do
		local v = W.heal(server, battle, u, (self.val or 5) * unit:getCount())
		if v > 0 then total = total + v; fx[#fx + 1] = u end
	end
	if total <= 0 then return end
	X.anim(server, battle, fx, "h7N75HolyHeal")
	X.log(server, battle, 61, { X.name(unit) }, { total })
end }

-- ---- Moloch ------------------------------------------------------------------------------------
local function excite(self, server, battle, unit, other, payload)
	if not present(unit) or not hurtNow(self, unit, payload) then return end
	local new = not X.has(unit, "H7_N75_EXCITE_H7C")
	X.drop(server, battle, unit, "h7N75Excite", { "STACKS_SPEED", "H7_N75_EXCITE_H7C" })
	X.add(server, battle, unit, { type = "STACKS_SPEED", val = self.val or 2, hidden = true }, "h7N75Excite", self.turns or 2)
	X.add(server, battle, unit, { type = "H7_N75_EXCITE_H7C", val = self.val or 2 }, "h7N75Excite", self.turns or 2)
	if new then X.anim(server, battle, { unit }, "h7N75Excite"); X.log(server, battle, 62, { X.name(unit) }, { self.val or 2 }) end
end
K.excite = { onAfterAttacked = excite, onSpellHit = excite }

local FAT = "h7N75Fatal"
local function disarm(server, battle, unit) X.drop(server, battle, unit, FAT, { "GENERAL_ATTACK_REDUCTION", "NO_LUCK" }) end
K.fatal = {
	onBeforeAttack = function(self, server, battle, unit, other, payload)
		disarm(server, battle, unit)
		if payload.ranged or payload.isCounter or not X.has(unit, "H7_N75_FATAL_H7C") then return end
		X.add(server, battle, unit, { type = "GENERAL_ATTACK_REDUCTION", val = 100, hidden = true }, FAT, 1)
		X.add(server, battle, unit, { type = "NO_LUCK", val = 0, hidden = true }, FAT, 1)
	end,
	onAfterAttack = function(self, server, battle, unit, other, payload)
		disarm(server, battle, unit)
		if payload.ranged or payload.isCounter or not X.has(unit, "H7_N75_FATAL_H7C") then return end
		X.drop(server, battle, unit, "h7N75FatalArm", { "H7_N75_FATAL_H7C" })
		A.clearMark(server, battle, unit, "h7N75FatalWait")
		if other ~= nil and other:isAlive() and S.canHit(battle, unit, other) then
			X.strike(server, battle, unit, other, (self.val or 46) * math.max(1, unit:getCount()), "fire", "h7N75Fatal", 63)
		end
	end,
	onRoundStart = function(self, server, battle, unit)      -- prepared but not used: this time does not count
		if A.markValue(unit, "h7N75FatalWait") == nil then return end
		A.clearMark(server, battle, unit, "h7N75FatalWait")
		if unit:isAlive() then X.AB.clearMark(server, battle, unit, "h7AbN75Fatal") end
	end,
}

local QUIET = { onBeforeAttack = true, onBeforeMove = true }
for _, ev in ipairs({ "onBattleStart", "onRoundStart", "onBeforeMove", "onAfterMove", "onBeforeAttack", "onAfterAttack", "onAfterAttacked", "onSpellHit", "onActionFinished", "onDeath" }) do
	Script[ev] = function(self, server, battle, unit, other, payload)
		local f = K[self.kind] and K[self.kind][ev]
		if f then
			f(self, server, battle, unit, other, payload or {})
			if not QUIET[ev] then X.flush(server, battle) end
		end
	end
end

return Script
