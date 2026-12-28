local Base = require("spells/spellEffect")
local X = require("heroes-memorial.h7:combat/h7CfxLib")
local AB = require("heroes-memorial.h7:spells/h7abLib")
local W = require("heroes-memorial.h7:combat/h7WarfareLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Heroes 7 memorial, Conflux family: active skills (uses are handled by h7AbUse in the same spell), kind:
---   powder    Healing Powder (Sprite, choose an ally): restores one damage roll x count, can resurrect, removes harmful spells; no effect on undead and constructs
---   circle    Circle of Protection (Prime Elemental): all allies take val% less magic damage for turns rounds (spell effect, can be dispelled)
---   erase     Soothing Waters (Ganesha, Shiva): all enemies lose magic immunity and innate school resistance until the battle ends; restores val x count per enemy
---   control   Mind Control (Prismatic and Quantum Dragon, choose an enemy): the target immediately attacks a random adjacent unit, friend or foe
---   tear      Phoenix Tear (Phoenix, choose an ally): restores val x count; the same unit only once within turns rounds
---   drain     Soul Drain (Elemental Alchemist, choose an enemy): settled in drain and linked of combat/h7CfxState; can be used again if the target dies during the drain
---   time      Time Warp (Elemental Alchemist): the hero's next cast this round costs val less mana
---   nova      Magic Explosion (Faerie Dragon, choose an enemy): releases all stored magic damage in a random school
---   touch     Touch of Light (Greater Light Elemental, choose an ally): moves next to it, removes its harmful spells and restores one damage roll x count health
---   weaken    Magic Weakening (warfare unit Magnifier, choose an enemy): air, fire, water, earth and prime damage taken +val% until the end of the round; can still shoot afterwards

local A, S, P = X.A, X.S, X.Proxy
local FRIEND = { powder = true, tear = true, touch = true }
local FOE = { control = true, drain = true, nova = true, weaken = true }
local CURSOR = { powder = "combatHeal", tear = "combatHeal", touch = "combatTeleport", control = "kadCursorCharm", drain = "kadCursorCurse", nova = "castSpell", weaken = "kadCursorCurse" }
local STORE, SKEY = "H7_MAGIC_ABSORB_H7C", "h7MagicAbsorb"
local ELEMENTS = { "fire", "water", "air", "earth", "prime" }
local NOVAFX = { fire = "h7CfxHitFire", water = "h7CfxHitWater", air = "h7CfxHitAir", earth = "h7CfxHitEarth", prime = "h7CfxHitPrime" }

local function caster(mechanics)
	local c = mechanics:getUnitCaster()
	if c == nil or not c:isAlive() then return nil end
	return c
end
local function aimHex(list)
	local d = list and list[1]
	if d == nil then return nil end
	if d.hex ~= nil and d.hex:isValid() then return d.hex end
	if d.unit ~= nil then return d.unit:getPosition() end
	return nil
end
local function aimed(kind) return FRIEND[kind] or FOE[kind] end

local function roll(server, c) return X.dice(server, c:getCount(), c:getMinDamage(false), math.max(c:getMinDamage(false), c:getMaxDamage(false))) end

--- Neighbours that can be hit under Mind Control
local function neighbours(battle, u)
	return S.adjacentUnits(battle, u, function(o) return not o:isTurret() and not o:isInvincible() end)
end

local function dirty(u)      -- has a harmful spell on it
	local list = u:getBonuses({ sourceType = ENUM.BonusSource.spellEffect })
	for i = 1, list:size() do
		local ok, sp = pcall(function() return LIBRARY:getSpellByName(tostring(list:getBonus(i):getSourceID())) end)
		if ok and sp ~= nil and sp:isNegative() and not sp:isPersistent() then return true end
	end
	return false
end
local function hurt(u, all) return (all and u:getTotalHealth() > u:getAvailableHealth()) or u:getFirstHPleft() < u:getMaxHealth() end

function Script:canAim(battle, c, u)
	if u == nil or u:isGhost() or not u:isAlive() or u:isTurret() then return false end
	local k = self.kind
	if FRIEND[k] then
		if u:getSide() ~= c:getSide() or u:unitID() == c:unitID() or not W.healable(u, k ~= "powder") then return false end
		if k == "tear" then return A.markValue(u, "h7CfxTear") == nil and hurt(u) end
		if k == "touch" then
			if not hurt(u) and not dirty(u) then return false end
			return A.unitDistance(c, u) == 1 or AB.freeHexNextTo(battle, c, u, c:getPosition()) ~= nil
		end
		return hurt(u, true) or dirty(u)
	end
	if not S.canHit(battle, c, u) then return false end
	if k == "control" then
		return not X.has(u, "MIND_IMMUNITY") and u:getMaxDamage(false) > 0 and #neighbours(battle, u) > 0
	end
	if k == "weaken" then return not X.negImmune(u) end
	if k == "drain" then return not X.hooked(u, "drain") and not X.negImmune(u) and not S.schoolImmune(u, "water") end      -- a unit already being drained cannot be drained again
	return true
end

local function candidates(self, battle, c)
	return battle:getUnitsIf(function(o) return self:canAim(battle, c, o) end)
end

function Script:applicableGeneral(mechanics, problem)
	local battle, c = mechanics:getBattle(), caster(mechanics)
	local ok, k = c ~= nil, self.kind
	if ok and k == "nova" then ok = X.value(c, STORE) > 0 end
	if ok and k == "drain" then ok = A.markValue(c, "h7CfxDrainUsed") == nil end
	if ok and aimed(k) then ok = #candidates(self, battle, c) > 0 end
	if ok and k == "time" then ok = mechanics:getBattle():hasHero(c:getSide()) end
	if ok and k == "erase" then ok = #X.enemies(battle, c) > 0 end
	if not ok then problem:addStandard(mechanics, ENUM.SpellCastProblem.noAppropriateTarget) end
	return ok
end

function Script:applicableTarget(mechanics, problem, target)
	if not aimed(self.kind) then return true end
	local battle, c, hex = mechanics:getBattle(), caster(mechanics), aimHex(target)
	if c == nil or hex == nil then return false end
	return self:canAim(battle, c, battle:getUnitByPos(hex, true))
end

function Script:transformTarget(mechanics, aimPoint, spellTarget)
	if not aimed(self.kind) then return spellTarget end
	local hex, c = aimHex(spellTarget) or aimHex(aimPoint), caster(mechanics)
	if hex == nil or c == nil then return {} end
	local u = mechanics:getBattle():getUnitByPos(hex, true)
	if u == nil or not self:canAim(mechanics:getBattle(), c, u) then return {} end
	return { { unit = u, hex = u:getPosition() } }
end

-- ---- Abilities ---------------------------------------------------------------------------------
local K = {}

--- AI trial run: skills without a direct number are recorded as a little damage to the strongest enemy
local function credit(server, battle, c, pct)
	local best = nil
	for _, u in ipairs(X.enemies(battle, c)) do if best == nil or u:getAvailableHealth() > best:getAvailableHealth() then best = u end end
	if best ~= nil then P.damage(server, battle, best, math.min(best:getAvailableHealth() / 2, roll(nil, c) * pct / 100)) end
end

K.powder = function(self, server, battle, c, u, trial)
	local amount, level = AB.reviveHeal(u, roll(not trial and server or nil, c))
	X.anim(server, battle, { u }, "h7CfxPowder")
	X.cleanse(server, battle, u, false)
	local healed, raised = 0, 0
	if amount > 0 then healed, raised = server:healUnit(battle, u, amount, level, ENUM.HealPower.permanent) end
	healed, raised = healed or 0, raised or 0
	if raised > 0 then X.log(server, battle, 17, { X.name(c), X.name(u) }, { healed, raised })
	elseif healed > 0 then X.log(server, battle, 35, { X.name(c), X.name(u) }, { healed })
	else X.log(server, battle, 34, { X.name(c), X.name(u) }, {}) end
end

K.circle = function(self, server, battle, c, _, trial)
	local list = X.allies(battle, c)
	if trial then credit(server, battle, c, 15 * #list) return end
	for _, u in ipairs(list) do
		for _, d in ipairs({ { type = "SPELL_DAMAGE_REDUCTION", subtype = "spellSchool.any", val = self.val or 30, hidden = true }, { type = "H7_CFX_CIRCLE_H7C", val = self.val or 30 } }) do
			X.drop(server, battle, u, "h7CfxCircle", { d.type })
			d.sourceType, d.sourceID, d.sourceSecondaryID = ENUM.BonusSource.spellEffect, X.MOD .. ":h7AbCfxCircle", 0
			X.add(server, battle, u, d, "h7CfxCircle", self.turns or 2)
		end
	end
	X.anim(server, battle, list, "h7CfxCircle")
	X.log(server, battle, 18, { X.name(c) }, { self.val or 30 })
end

K.erase = function(self, server, battle, c, _, trial)
	local list = X.enemies(battle, c)
	local heal = (self.val or 22) * c:getCount() * #list
	if trial then
		credit(server, battle, c, 10 * #list)
		W.heal(server, battle, c, heal)
		return
	end
	local Imm = require("heroes-memorial.h7:combat/h7ImmuneLib")
	for _, u in ipairs(list) do
		if not X.erased(u) then
			for _, s in ipairs(X.SCHOOLS) do
				local v = X.innate(u, s)
				if v > 0 then X.add(server, battle, u, { type = "SPELL_DAMAGE_REDUCTION", subtype = X.SUB[s], val = -v, hidden = true }, "h7CfxErase_" .. s) end
				Imm.clear(server, battle, u, "h7Imm|" .. s)
			end
			Imm.clear(server, battle, u, "h7Imm|any")
			Imm.clear(server, battle, u, "h7Imm|prime")
			X.add(server, battle, u, { type = "NEGATE_ALL_NATURAL_IMMUNITIES", subtype = "immunityBattleWide", val = 0, hidden = true }, "h7CfxErase")
			X.add(server, battle, u, { type = "H7_CFX_ERASED_H7C", val = 1 }, "h7CfxErase")
		end
	end
	X.anim(server, battle, list, "h7CfxErase")
	local v = W.heal(server, battle, c, heal)
	if v > 0 then X.anim(server, battle, { c }, "h7CfxWave") end
	X.log(server, battle, v > 0 and 19 or 36, { X.name(c) }, v > 0 and { v } or {})
end

K.control = function(self, server, battle, c, u, trial)
	local list = neighbours(battle, u)
	if #list == 0 then return end
	local v = list[trial and 1 or server:rngInt(1, #list)]
	X.anim(server, battle, { u }, "h7CfxMind")
	X.strike(server, battle, u, v, X.ownDamage(not trial and server or nil, u, v), nil, nil, 20)
end

K.tear = function(self, server, battle, c, u, trial)
	X.anim(server, battle, { u }, "h7CfxTear")
	local v = W.heal(server, battle, u, (self.val or 16) * c:getCount())
	if trial then return end
	A.setMark(server, battle, u, "h7CfxTear", 1, self.turns or 5)
	X.drop(server, battle, u, "h7CfxTearShow", { "H7_CFX_TEAR_H7C" })
	X.add(server, battle, u, { type = "H7_CFX_TEAR_H7C", val = v }, "h7CfxTearShow", self.turns or 5)
	if v > 0 then X.log(server, battle, 32, { X.name(c), X.name(u) }, { v }) end
end

K.drain = function(self, server, battle, c, u, trial)
	if trial then P.damage(server, battle, u, (self.val or 11) * c:getCount() * 2, { school = "water" }) return end
	A.setMark(server, battle, c, "h7CfxDrainUsed", 1)
	A.setMark(server, battle, u, "h7CfxDrainLeft", self.turns or 3)
	X.drop(server, battle, u, "h7CfxDrain", { "H7_CFX_DRAIN_H7C" })
	X.add(server, battle, u, { type = "H7_CFX_DRAIN_H7C", val = self.val or 11, sourceType = ENUM.BonusSource.spellEffect, sourceID = X.MOD .. ":h7AbCfxDrain", sourceSecondaryID = 0 }, "h7CfxDrain", (self.turns or 3) + 1)      -- spell effect: can be dispelled
	X.hook(server, battle, u, "drain", c:unitID())
	X.hook(server, battle, c, "linked", u:unitID())
	X.anim(server, battle, { u }, "h7CfxDrain")
	X.log(server, battle, 27, { X.name(c), X.name(u) }, {})
end

K.time = function(self, server, battle, c, _, trial)
	if trial then credit(server, battle, c, 40) return end
	X.anim(server, battle, { c }, "h7CfxTime")
	X.mana(server, battle, c, self.val or 20)
end

K.nova = function(self, server, battle, c, u, trial)
	local v = X.value(c, STORE)
	A.removeByStacking(server, battle, c, STORE, SKEY)
	local school = ELEMENTS[trial and 5 or server:rngInt(1, #ELEMENTS)]
	X.anim(server, battle, { u }, "h7CfxNova")
	X.strike(server, battle, c, u, v, school, NOVAFX[school], 28)
end

K.touch = function(self, server, battle, c, u, trial)
	if A.unitDistance(c, u) > 1 then
		local h = AB.freeHexNextTo(battle, c, u, c:getPosition())
		if h == nil then return end
		server:moveUnit(battle, c, h, true)
	end
	X.anim(server, battle, { u }, "h7CfxTouch")
	X.cleanse(server, battle, u, false)
	local v = W.heal(server, battle, u, roll(not trial and server or nil, c))
	X.log(server, battle, v > 0 and 7 or 37, { X.name(c), X.name(u) }, v > 0 and { v } or {})
end

local WEAK = { "fire", "water", "air", "earth" }
K.weaken = function(self, server, battle, c, u, trial)
	if trial then P.damage(server, battle, u, math.max(1, u:getAvailableHealth() * 0.02)) return end
	local id = X.MOD .. ":h7wfMagicWeaken"
	local function add(d, key)
		d.sourceType, d.sourceID, d.sourceSecondaryID = ENUM.BonusSource.spellEffect, id, 0
		X.drop(server, battle, u, key, { d.type })
		X.add(server, battle, u, d, key, 1)
	end
	for _, s in ipairs(WEAK) do add({ type = "SPELL_DAMAGE_REDUCTION", subtype = X.SUB[s], val = -(self.val or 20), hidden = true }, "h7CfxWeaken_" .. s) end
	add({ type = "H7_CFX_WEAKEN_H7C", val = self.val or 20 }, "h7CfxWeaken")
	X.anim(server, battle, { u }, "h7CfxWeaken")
	X.log(server, battle, 29, { X.name(c), X.name(u) }, { self.val or 20 })
end

function Script:apply(mechanics, server, target)
	local battle, c = mechanics:getBattle(), caster(mechanics)
	if c == nil or K[self.kind] == nil then return end
	local u = nil
	if aimed(self.kind) then
		local hex = aimHex(target)
		u = hex and battle:getUnitByPos(hex, true)
		if u == nil then return end
	end
	K[self.kind](self, server, battle, c, u, P.trial(server))
	if self.refund then AB.refundCast(server, battle, c) end
	X.refresh(server, battle)
end

function Script:getHealthChange(mechanics, spellTarget)
	local ok, r = pcall(function()
		local battle, c, k = mechanics:getBattle(), caster(mechanics), self.kind
		if c == nil then return nil end
		if k == "erase" then
			return { hpDelta = math.min((self.val or 22) * c:getCount() * #X.enemies(battle, c), c:getMaxHealth() - c:getFirstHPleft()), unitsDelta = 0 }
		end
		local hex = aimHex(spellTarget)
		local u = hex and battle:getUnitByPos(hex, true)
		if u == nil then return nil end
		if k == "powder" then
			local amount, level = AB.reviveHeal(u, roll(nil, c))
			local copy = u:copy()
			local h, n = copy:heal(amount, level, ENUM.HealPower.permanent)
			if (n or 0) > 0 then return { hpDelta = h or 0, unitsDelta = n, unitType = u:getCreature() } end
			return { hpDelta = h or 0, unitsDelta = 0 }
		elseif k == "tear" or k == "touch" then
			local v = k == "tear" and (self.val or 16) * c:getCount() or roll(nil, c)
			return { hpDelta = math.min(v, u:getMaxHealth() - u:getFirstHPleft()), unitsDelta = 0 }
		elseif k == "nova" then
			local hp, dead = X.estimate(u, A.schoolDamage(u, X.value(c, STORE), "prime"))
			return { hpDelta = -hp, unitsDelta = -dead }
		elseif k == "control" then
			local list = neighbours(battle, u)
			if #list ~= 1 then return nil end      -- the unit hit is random, so give a number only when there is just one
			local hp, dead = X.estimate(list[1], X.ownDamage(nil, u, list[1]))
			return { hpDelta = -hp, unitsDelta = -dead }
		end
	end)
	return ok and r or { hpDelta = 0, unitsDelta = 0 }
end

function Script:describeTargetStep(mechanics, partialTarget, hoveredHex)
	local cursor = CURSOR[self.kind]
	if cursor == nil or #partialTarget ~= 0 or hoveredHex == nil or not hoveredHex:isValid() then return nil end
	local u = mechanics:getBattle():getUnitByPos(hoveredHex, true)
	local names = { mechanics:getSpell():getNameTextID() }
	if u ~= nil then names[2] = X.name(u) end
	return { cursor = cursor, text = { append = { "core.genrltxt.27" }, replaceStrings = names },
		blockedText = { append = { "core.genrltxt.23" } }, healthGainTextID = "vcmi.battleWindow.healValuePreview" }
end

return Script
