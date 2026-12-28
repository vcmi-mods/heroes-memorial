local Base = require("battleEvent/battleEvent")
local X = require("heroes-memorial.h7:combat/h7N75Lib")
local W = require("heroes-memorial.h7:combat/h7WarfareLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Heroes 7 memorial, new creatures of the seven factions (7.5): passive abilities, kind:
---   amplify   Magic Amplification (Spirit Elemental, Spirit Mystic): own spellcasting creatures deal +val% damage, lost when it dies; several stacks do not add up
---   purify    Magic Purification (same): at the start of each round, removes one harmful spell from every own spellcasting creature
---   restore   Magic Restoration (same, secret ability): when hero power >= need, heals own spellcasting creatures at the start of each round, val per creature
---   deflect   Magic Deflection (Spirit Mystic): when hurt by a spellcasting creature, strikes back for val x count prime damage and removes one of its buffs
---   devour    Corpse Eater (Priestess of Bones, Grave Oracle): when its shot destroys an enemy stack, one own skeleton stack gains +val (+max if hero power >= need), not kept after battle
---   volley    unlimited ranged retaliation (same): one more retaliation each time it is shot, taken back if unused
---   vigor     secret ability: health +val% when hero primary skill stat >= need (Manticore reflexes, Roc aura, Living Brazier)
---   sting     Crippling Sting (Scorpicore): after the prepared melee hit the target cannot move until the end of the next round
---   ward      Thunder Ward, Roc Aura (Roc, Thunderbird): the own army takes val% less magic damage (max% when hero knowledge >= need), several stacks do not add up
---   static    Lightning Aura (Thunderbird): when its action ends, adjacent enemies become charged (settled in charged of h7N75State)
---   perfect   Perfect Shot (centaur warrior, elder centaur): damage +val% after a lucky strike, turns rounds
---   instinct  Instinctive Shot (same, secret ability): when hero attack >= need, val% chance to shoot the nearest enemy again after moving
---   protect   Elemental Protection (Sulphur and Volcanic Golem): takes back expired protection (cast in spells/h7N75Skill)
---   erupt     Eruption (Volcanic Golem): if it did no melee this round, at the end of its action all non-spellcasting enemies take min-max x count fire damage;
---             while Living Brazier is active they also get attack -25% and speed -1 for turns rounds

local A, S = X.A, X.S
local K = {}

-- ---- Spirit Elemental, Spirit Mystic ---------------------------------------------------------------
local AMP = "h7N75Amp"
local function carriers(battle, unit, mark) return X.allies(battle, unit, function(o) return X.has(o, mark) end) end
--- With several stacks of the same creature only the one with the lowest id renews the aura
local function lead(battle, unit, mark)
	for _, o in ipairs(carriers(battle, unit, mark)) do if o:unitID() < unit:unitID() then return false end end
	return true
end
local function mages(battle, unit, pred) return X.allies(battle, unit, function(o) return X.mage(o) and (pred == nil or pred(o)) end) end

local function amplify(self, server, battle, unit)
	if unit:isGhost() then return end
	if #carriers(battle, unit, "H7_N75_AMPLIFIER_H7C") == 0 then
		for _, u in ipairs(X.allies(battle, unit, function(o) return X.has(o, "H7_N75_AMPLIFIED_H7C") end)) do
			X.drop(server, battle, u, AMP, { "PERCENTAGE_DAMAGE_BOOST", "H7_N75_AMPLIFIED_H7C" })
		end
		return
	end
	if not unit:isAlive() or not lead(battle, unit, "H7_N75_AMPLIFIER_H7C") then return end
	local fx = {}
	for _, u in ipairs(mages(battle, unit)) do      -- extended by 2 rounds every round: if the source changes form or leaves, the bonus is gone a round later
		if X.has(u, "H7_N75_AMPLIFIED_H7C") then X.drop(server, battle, u, AMP, { "PERCENTAGE_DAMAGE_BOOST", "H7_N75_AMPLIFIED_H7C" }) else fx[#fx + 1] = u end
		X.damagePct(server, battle, u, self.val or 15, AMP, 2)
		X.add(server, battle, u, { type = "H7_N75_AMPLIFIED_H7C", val = self.val or 15 }, AMP, 2)
	end
	X.anim(server, battle, fx, "h7N75Amplify")
end
K.amplify = { onBattleStart = amplify, onRoundStart = amplify, onDeath = amplify }

K.purify = { onRoundStart = function(self, server, battle, unit)
	if not unit:isAlive() or unit:isGhost() then return end
	local fx = {}
	for _, u in ipairs(mages(battle, unit)) do
		local sp = X.dispelOne(server, battle, u, false)
		if sp ~= nil then
			fx[#fx + 1] = u
			X.log(server, battle, 1, { X.name(unit), X.name(u), sp:getNameTextID() }, {})
		end
	end
	X.anim(server, battle, fx, "h7N75Purify")
end }

K.restore = { onRoundStart = function(self, server, battle, unit)
	if not unit:isAlive() or unit:isGhost() or not X.secret(unit, "spellpower", self.need) then return end
	local total, fx = 0, {}
	for _, u in ipairs(mages(battle, unit, function(o) return W.healable(o, true) end)) do
		local v = W.heal(server, battle, u, (self.val or 14) * unit:getCount())
		if v > 0 then total = total + v; fx[#fx + 1] = u end
	end
	if total <= 0 then return end
	X.anim(server, battle, fx, "h7N75Restore")
	X.log(server, battle, 2, { X.name(unit) }, { total })
end }

local function deflect(self, server, battle, unit, other, payload)
	if other == nil or not unit:isAlive() or not S.canHit(battle, unit, other) or not X.mage(other) then return end
	local e = Script.ownEntry(self, unit, payload)
	if e == nil or (e.damage or 0) <= 0 then return end
	X.strike(server, battle, unit, other, (self.val or 3) * unit:getCount(), "prime", "h7N75Deflect", 3)
	if not other:isAlive() then return end
	local sp = X.dispelOne(server, battle, other, true)
	if sp ~= nil then X.log(server, battle, 4, { X.name(unit), X.name(other), sp:getNameTextID() }, {}) end
end
K.deflect = { onAfterAttacked = deflect, onSpellHit = deflect }

-- ---- Priestess of Bones, Grave Oracle ---------------------------------------------------------------
K.devour = { onAfterAttack = function(self, server, battle, unit, other, payload)
	if not payload.ranged or not unit:isAlive() then return end
	local n = 0
	for _, e in ipairs(X.hitTargets(battle, unit, payload)) do if not e.unit:isAlive() and X.realUnit(e.unit) then n = n + 1 end end
	if n <= 0 then return end
	local best = nil
	for _, u in ipairs(X.allies(battle, unit, X.skeleton)) do if not u:isClone() and (best == nil or u:getCount() > best:getCount()) then best = u end end
	if best == nil then return end
	n = n * (X.secret(unit, "spellpower", self.need) and self.max or self.val or 15)
	server:healUnit(battle, best, n * best:getMaxHealth(), ENUM.HealLevel.overheal, ENUM.HealPower.oneBattle)
	X.anim(server, battle, { best }, "h7N75Devour")
	X.log(server, battle, 5, { X.name(unit), X.name(best) }, { n })
	X.touch(server)
end }

local VOL, PEND = "h7N75Volley", "h7N75VolleyOpen"
local function slots(unit)
	local l = A.byStacking(unit, "ADDITIONAL_RETALIATION", VOL)
	return l:size() > 0 and l:getBonus(1):getVal() or 0
end
local function setSlots(server, battle, unit, n)
	X.drop(server, battle, unit, VOL, { "ADDITIONAL_RETALIATION" })
	if n > 0 then X.add(server, battle, unit, { type = "ADDITIONAL_RETALIATION", val = n, hidden = true }, VOL, 1) end
end
K.volley = {
	onBeforeAttacked = function(self, server, battle, unit, other, payload)
		if not payload.ranged or payload.isCounter or not unit:isAlive() or A.markValue(unit, PEND) ~= nil then return end
		setSlots(server, battle, unit, slots(unit) + 1)
		A.setMark(server, battle, unit, PEND, 1, 1)
	end,
	onAfterAttack = function(self, server, battle, unit, other, payload)
		if payload.ranged and payload.isCounter then A.clearMark(server, battle, unit, PEND) end      -- used up
	end,
	onActionFinished = function(self, server, battle, unit)
		if A.markValue(unit, PEND) == nil then return end
		A.clearMark(server, battle, unit, PEND)
		setSlots(server, battle, unit, slots(unit) - 1)
	end,
}

-- ---- Secret abilities --------------------------------------------------------------------------
local function vigor(self, server, battle, unit)
	if not unit:isAlive() or unit:isGhost() or unit:isClone() or not X.secret(unit, self.stat, self.need) or X.has(unit, "H7_N75_VIGOR_H7C") then return end
	X.moreHealth(server, battle, unit, self.val or 20, "h7N75Vigor")
	X.add(server, battle, unit, { type = "H7_N75_VIGOR_H7C", val = self.val or 20 }, "h7N75Vigor")
	X.log(server, battle, 6, { X.name(unit) }, { self.val or 20 })
	X.touch(server)
end
K.vigor = { onBattleStart = vigor, onRoundStart = vigor }      -- units that changed form or were shrunk and changed back are filled in next round

-- ---- Scorpicore ------------------------------------------------------------------------
-- the prepared marker is removed by h7AbStrike after the hit in no fixed order, so remember it before striking
local STUNG = "h7N75StingNow"
K.sting = { onBeforeAttack = function(self, server, battle, unit, other, payload)
	if not payload.ranged and not payload.isCounter and X.has(unit, "H7_STING_ARMED_H7C") then A.setMark(server, battle, unit, STUNG, 1, 1) end
end, onAfterAttack = function(self, server, battle, unit, other, payload)
	if A.markValue(unit, STUNG) == nil then return end
	A.clearMark(server, battle, unit, STUNG)
	if other == nil or not other:isAlive() or not S.canHit(battle, unit, other) or X.negImmune(other) then return end
	X.drop(server, battle, other, "h7N75Root", { "BIND_EFFECT", "H7_N75_ROOTED_H7C" })
	X.add(server, battle, other, { type = "BIND_EFFECT", val = 0, hidden = true }, "h7N75Root", self.turns or 2)
	X.add(server, battle, other, { type = "H7_N75_ROOTED_H7C", val = 1 }, "h7N75Root", self.turns or 2)
	X.log(server, battle, 7, { X.name(unit), X.name(other) }, {})
end }

-- ---- Roc, Thunderbird --------------------------------------------------------------------------
local WARD = "h7N75Ward"
local function ward(self, server, battle, unit)
	if unit:isGhost() then return end
	local want = #carriers(battle, unit, "H7_N75_WARDER_H7C") > 0 and (X.secret(unit, "knowledge", self.need) and self.max or self.val or 10) or 0
	if want > 0 and not (unit:isAlive() and lead(battle, unit, "H7_N75_WARDER_H7C")) then return end
	local fx = {}
	for _, u in ipairs(X.allies(battle, unit)) do
		local have = X.value(u, "H7_N75_WARDED_H7C")
		if have ~= want or want > 0 then
			X.drop(server, battle, u, WARD, { "SPELL_DAMAGE_REDUCTION", "H7_N75_WARDED_H7C" })
			if want > 0 then
				X.add(server, battle, u, { type = "SPELL_DAMAGE_REDUCTION", subtype = "spellSchool.any", val = want, hidden = true }, WARD, 2)
				X.add(server, battle, u, { type = "H7_N75_WARDED_H7C", val = want }, WARD, 2)
				if have ~= want then fx[#fx + 1] = u end
			end
		end
	end
	if unit:isAlive() and #fx > 0 then X.anim(server, battle, { unit }, "h7N75Ward") end
end
K.ward = { onBattleStart = ward, onRoundStart = ward, onDeath = ward }

K.static = {
	onActionFinished = function(self, server, battle, unit, other)
		if not X.turnEnded(server, battle, unit, other, "h7N75StaticWait") or not unit:isAlive() then return end
		local fx = {}
		for _, u in ipairs(S.adjacentUnits(battle, unit, function(o) return S.canHit(battle, unit, o) and not X.negImmune(o) and not S.schoolImmune(o, "air") end)) do
			local v = math.max((self.val or 4) * unit:getCount(), X.value(u, "H7_N75_CHARGED_H7C"))
			X.drop(server, battle, u, "h7N75Charged", { "H7_N75_CHARGED_H7C" })
			X.add(server, battle, u, { type = "H7_N75_CHARGED_H7C", val = v }, "h7N75Charged", 2)
			local slowed = X.slow(server, battle, u, self.slow or 2, "h7N75Charged", 2)
			X.hook(server, battle, u, "charged", unit:unitID(), 2)
			fx[#fx + 1] = u
			if slowed then X.log(server, battle, 8, { X.name(unit), X.name(u) }, { self.slow or 2 }) else X.log(server, battle, 19, { X.name(unit), X.name(u) }, {}) end
		end
		X.anim(server, battle, fx, "h7N75Charge")
	end,
	wait = "h7N75StaticWait",
}

-- ---- Centaurs ----------------------------------------------------------------------------------
K.perfect = { onAfterAttack = function(self, server, battle, unit, other, payload)
	if not unit:isAlive() or #X.hitTargets(battle, unit, payload) == 0 or not S.crit(server, battle, unit) then return end
	X.drop(server, battle, unit, "h7N75Perfect", { "PERCENTAGE_DAMAGE_BOOST", "H7_N75_PERFECT_H7C" })
	X.damagePct(server, battle, unit, self.val or 25, "h7N75Perfect", self.turns or 2)
	X.add(server, battle, unit, { type = "H7_N75_PERFECT_H7C", val = self.val or 25 }, "h7N75Perfect", self.turns or 2)
	X.anim(server, battle, { unit }, "h7N75Perfect")
	X.log(server, battle, 9, { X.name(unit) }, { self.val or 25 })
end }

local MOVED = "h7N75Moved"
K.instinct = {
	onAfterMove = function(self, server, battle, unit)
		if unit:isAlive() and A.markValue(unit, MOVED) == nil and X.secret(unit, "attack", self.need) then A.setMark(server, battle, unit, MOVED, 1, 1) end
	end,
	onActionFinished = function(self, server, battle, unit, other)
		if A.markValue(unit, MOVED) == nil then return end
		A.clearMark(server, battle, unit, MOVED)
		if other == nil or other:unitID() ~= unit:unitID() then return end      -- being pushed or teleported during someone else's action does not count
		if not unit:isAlive() or not unit:canShoot() or not A.canShoot(unit) or A.engaged(battle, unit) then return end
		local best, bd = nil, 1000
		for _, u in ipairs(X.enemies(battle, unit)) do
			local d = A.unitDistance(unit, u)
			if d < bd then best, bd = u, d end
		end
		if best == nil or not A.roll(server, battle, unit, X.chance(unit, self.val or 15)) then return end
		local pct, ok, far = 100, pcall(function() return battle:hasDistancePenalty(unit, best) end)
		if ok and far then pct = 50 end
		local ok2, wall = pcall(function() return battle:hasWallPenalty(unit, best) end)
		if ok2 and wall then pct = pct / 2 end
		X.strike(server, battle, unit, best, A.attackDamage(server, unit, best, pct, true), nil, "h7N75Shot", 10)
	end,
}

-- ---- Sulphur Golem, Volcanic Golem -------------------------------------------------------------
K.protect = {
	onActionFinished = function(self, server, battle, unit, other)
		if not X.turnEnded(server, battle, unit, other, "h7N75ProtectWait") or not unit:isAlive() then return end
		if A.markValue(unit, "h7N75ProtectNew") ~= nil then A.clearMark(server, battle, unit, "h7N75ProtectNew") return end      -- the action in which it was just cast
		if X.has(unit, "H7_N75_PROTECT_H7C") then X.endProtect(server, battle, unit); X.touch(server) end
	end,
	onRoundStart = function(self, server, battle, unit)      -- controlled, skipping its action or dispelled: the engine removes the bonus on time, clean up here
		if unit:isAlive() and not X.has(unit, "H7_N75_PROTECT_H7C") then X.endProtect(server, battle, unit) end
	end,
	onDeath = function(self, server, battle, unit) if not unit:isAlive() then X.endProtect(server, battle, unit) end end,
	wait = "h7N75ProtectWait",
}

local FOUGHT = "h7N75Fought"
K.erupt = {
	onAfterAttack = function(self, server, battle, unit, other, payload)
		if not payload.ranged and unit:isAlive() then A.setMark(server, battle, unit, FOUGHT, 1, 1) end
	end,
	onActionFinished = function(self, server, battle, unit, other)
		if not X.turnEnded(server, battle, unit, other, "h7N75EruptWait") or not unit:isAlive() or A.markValue(unit, FOUGHT) ~= nil then return end
		local list = X.enemies(battle, unit, function(o) return not X.mage(o) end)
		if #list == 0 then return end
		local hot, n, total = X.has(unit, "H7_N75_VIGOR_H7C"), unit:getCount(), 0
		X.anim(server, battle, { unit }, "h7N75Erupt")
		X.anim(server, battle, list, "h7N75EruptHit")
		for _, u in ipairs(list) do
			total = total + X.strike(server, battle, unit, u, X.dice(server, n, self.min or 4, self.max or 5), "fire")
			if hot and u:isAlive() and not X.negImmune(u) and not S.schoolImmune(u, "fire") then
				X.drop(server, battle, u, "h7N75Scorch", { "PRIMARY_SKILL", "H7_N75_SCORCHED_H7C" })
				X.add(server, battle, u, { type = "PRIMARY_SKILL", subtype = "primarySkill.attack", val = -25, valueType = ENUM.BonusValueType.percentToAll, hidden = true }, "h7N75Scorch", self.turns or 2)
				X.add(server, battle, u, { type = "H7_N75_SCORCHED_H7C", val = 25 }, "h7N75Scorch", self.turns or 2)
				X.slow(server, battle, u, 1, "h7N75Scorch", self.turns or 2)
			end
		end
		if total > 0 then X.log(server, battle, 11, { X.name(unit) }, { total }) end
	end,
	wait = "h7N75EruptWait",
}

for _, ev in ipairs({ "onBattleStart", "onRoundStart", "onAfterMove", "onBeforeAttack", "onBeforeAttacked", "onAfterAttack", "onAfterAttacked", "onSpellHit", "onActionFinished", "onDeath" }) do
	Script[ev] = function(self, server, battle, unit, other, payload)
		local f = K[self.kind] and K[self.kind][ev]
		if f then
			f(self, server, battle, unit, other, payload or {})
			if ev ~= "onBeforeAttack" and ev ~= "onBeforeAttacked" and ev ~= "onAfterMove" then X.flush(server, battle) end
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
