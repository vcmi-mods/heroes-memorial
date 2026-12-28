local Base = require("spells/unitEffect")
local Lib = require("heroes-memorial:spells/h5SpellLib")
local BattleLog = require("battleLog")
local AB = require("heroes-memorial.h7:spells/h7abLib")
local X = require("heroes-memorial.h7:combat/h7InfLib")
local F = require("heroes-memorial.h7:combat/h7FormSwap")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- 7.5 guild spells (four-value arrays are none / basic / advanced / expert, M = spell power), kind:
---   vamp      life steal: adds a battle event, restores base + per x M after each hit
---   heal      restores base + per x M, can resurrect. only = "construct" constructs only (Repair), "living" living units only (Healing Spring), "any" both (the miracle);
---             livingOnly: undead and constructs may be chosen but are not healed or raised, only the extra action of the same spell applies
---   regen     lasting part of Healing Spring: restores per x M at the start of each round for turns rounds (uses the Regeneration (H7) event script), first removes the spell effects in drops
---   drop      removes the spell effects listed in drops from the target (Regeneration (H7) uses it to replace Healing Spring)
---   again     Elrath's Miracle: a unit that already acted this round acts again (the stand-in of combat/h7FormSwap)
---   ice       freezing part of Ice Armor, chance%
---   meteor    Meteor Shower: random lo-hi + per x M
---   vuln      fire damage taken +pct%
---   recharge  Instant Recharge: clears the own side's H6 spell cooldowns and allows val more spells this round, once per battle
---   bloom     summons a Flower of Life: hp health, heals per x M each round, only one at a time

local S, Proxy = X.S, X.Proxy
local LOG = "H7_GUILD75_LOG_H7C"
local BLOOM = "H7_BLOOM_H7C"
local CD = "H6_SPELL_CD_H6C"
local EVENT = "heroes-memorial.h7:h7Guild75Event"

local function tier(t, lvl, default)
	if type(t) ~= "table" then return t or default end
	return t[lvl + 1] or t[#t] or default
end

local function log(server, battle, n, strings, numbers)
	if not server:describeChanges() then return end
	server:appendLog(battle, { append = { "core.bonus." .. LOG .. ".description." .. n },
		replaceStrings = strings or {}, replaceNumbers = numbers or {} })
end

--- Scorched Land: "no healing, no resurrection"
local function noHeal(u)
	local ok, r = pcall(function() return u:hasBonuses({ type = "AOM_CHI_NOHEAL" }) end)
	return ok and r == true
end

function Script:value(mechanics) return math.floor(Lib.value(self.base, self.per, Lib.level(mechanics), Lib.power(mechanics))) end

-- ---- Targets -----------------------------------------------------------------------------------

local function construct(u) return X.construct(u) and not Lib.has(u, "UNDEAD") end

local function buried(battle, unit)
	local hexes = unit:getHexes()
	for i = 1, hexes:size() do
		local o = battle:getUnitByPos(hexes:at(i), true)
		if o ~= nil and o:unitID() ~= unit:unitID() then return true end
		if #battle:getObstaclesOnPos(hexes:at(i), true) > 0 then return true end
	end
	return false
end

function Script:isValidTarget(mechanics, unit)
	local kind = self.kind
	if unit:isGhost() or unit:isTurret() then return false end
	if kind == "meteor" or kind == "vuln" then return unit:isValidTarget(false) end
	if unit:getSide() ~= mechanics:getCasterSide() then return false end
	if self.only == "construct" then
		if not construct(unit) or not unit:isValidTarget(true) or unit:getAvailableHealth() >= unit:getTotalHealth() then return false end
		return not unit:isDead() or not buried(mechanics:getBattle(), unit)
	end
	if not unit:isValidTarget(false) then return false end
	if self.only == "living" then return X.living(unit) end
	if self.livingOnly == true and not X.living(unit) and not Lib.has(unit, "SIEGE_WEAPON") then
		return Lib.level(mechanics) >= 3 or (S.markValue(unit, "h7Acted75") ~= nil and not unit:isClone())
	end
	if kind == "vamp" then return not construct(unit) and not Lib.has(unit, "SIEGE_WEAPON") end
	return not Lib.has(unit, "SIEGE_WEAPON")
end

function Script:isReceptive(mechanics, unit)
	if self.kind == "meteor" or self.kind == "vuln" then
		if S.schoolImmune(unit, "fire") and self.kind == "vuln" then return false end
		return Base.isReceptive(self, mechanics, unit)
	end
	return not unit:hasAbsoluteImmunity(mechanics:getSpell()) and mechanics:isReceptive(unit)
end

--- For undead and constructs the miracle only gives the extra action (and the expert buff); useless targets cannot be chosen
local function actionOnly(script, u) return script.livingOnly == true and not X.living(u) end

--- The two without a target: Instant Recharge and Flower of Life
local function battleMark(battle, key)
	return #battle:getUnitsIf(function(u) return S.markValue(u, key) ~= nil end) > 0
end

local function hasBloom(mechanics)
	local side = mechanics:getCasterSide()
	return #mechanics:getBattle():getUnitsIf(function(u)
		return u:getSide() == side and u:isAlive() and not u:isGhost() and u:hasBonuses({ type = BLOOM })
	end) > 0
end

function Script:applicableGeneral(mechanics, problem)
	if self.kind == "recharge" then
		if battleMark(mechanics:getBattle(), "h7Recharge" .. mechanics:getCasterSide()) then problem:addGeneric(mechanics); return false end
		return true
	elseif self.kind == "bloom" then
		if hasBloom(mechanics) then problem:addGeneric(mechanics); return false end
		return true
	elseif self.kind == "drop" or self.kind == "again" or self.kind == "vuln" or self.kind == "regen" then return true end
	return Base.applicableGeneral(self, mechanics, problem)
end

function Script:bloomFits(mechanics, hex)
	local creature = LIBRARY:getCreatureByName(self.creature)
	local battle = mechanics:getBattle()
	return creature ~= nil and hex ~= nil and hex:isValid() and hex:isAvailable() and battle:getUnitByPos(hex, true) == nil
		and battle:isAccessibleForNewUnit(hex, creature, mechanics:getCasterSide())
end

function Script:applicableTarget(mechanics, problem, target)
	if self.kind == "recharge" or self.kind == "drop" or self.kind == "again" or self.kind == "vuln" or self.kind == "regen" then return true end
	if self.kind == "bloom" then
		if target[1] == nil or not self:bloomFits(mechanics, target[1].hex) then
			problem:addStandard(mechanics, ENUM.SpellCastProblem.noAppropriateTarget)
			return false
		end
		return true
	end
	return Base.applicableTarget(self, mechanics, problem, target)
end

function Script:transformTarget(mechanics, aimPoint, spellTarget)
	if self.kind == "recharge" then return {} end
	if self.kind == "bloom" then
		local d = (aimPoint and aimPoint[1]) or (spellTarget and spellTarget[1])
		return d and { { hex = d.hex } } or {}
	end
	return Base.transformTarget(self, mechanics, aimPoint, spellTarget)
end

function Script:filterTarget(mechanics, target)
	if self.kind == "recharge" or self.kind == "bloom" then return target end
	return Base.filterTarget(self, mechanics, target)
end

-- ---- Cast --------------------------------------------------------------------------------------

local function dropEffects(server, battle, unit, spells)
	for _, key in ipairs(spells or {}) do
		local list = unit:getBonuses({ sourceType = ENUM.BonusSource.spellEffect }):filter(function(b) return b:getSourceID() == key end)
		if list:size() > 0 then Proxy.removeExact(server, battle, unit, list) end
	end
end

function Script:attach(mechanics, server, unit, subtype, val, turns, info)
	server:addUnitBonus(mechanics:getBattle(), unit, {
		type = "BATTLE_EVENT_TRIGGER", subtype = subtype, val = val, duration = "N_TURNS", turns = turns,
		sourceType = "SPELL_EFFECT", sourceID = mechanics:getSpell():getJsonKey(), sourceSecondaryID = mechanics:getEffectLevel(),
		stacking = mechanics:getSpell():getJsonKey() .. "|" .. self.kind, icon = self.icon, addInfo = info }, false)
end

function Script:healOne(mechanics, server, unit)
	if actionOnly(self, unit) then return end
	local battle = mechanics:getBattle()
	local amount, level = AB.reviveHeal(unit, mechanics:applySpellBonus(self:value(mechanics), unit))
	if amount <= 0 or noHeal(unit) then return end
	local _, raised = server:healUnit(battle, unit, amount, level, ENUM.HealPower.permanent)
	if (raised or 0) > 0 and server:describeChanges() then
		server:appendLog(battle, { append = { raised == 1 and "core.genrltxt.117" or "core.genrltxt.116" },
			replaceStrings = { unit:getCreature():getNameTextID(raised) }, replaceNumbers = { raised } })
	end
end

function Script:again(mechanics, server, O)
	local battle = mechanics:getBattle()
	if S.markValue(O, "h7Acted75") == nil or not O:isAlive() or O:isClone() then return end
	if Proxy.trial(server) then
		local e = Proxy.nearestHostile(battle, O)
		if e ~= nil then
			local dmg = Proxy.attackEstimate(O, e, 100, O:canShoot())
			Proxy.damage(server, battle, e, dmg * 0.8)
		end
		return
	end
	local n = 0
	local list = O:getBonuses({ type = "LUCK" })
	for i = 1, list:size() do if string.sub(list:getBonus(i):getStacking() or "", 1, 8) == "kadCast|" then n = n + 1 end end
	local dry = O:isShooter() and not O:canShoot()
	local G = F.swapOut(server, battle, O, O:getCreature(), { keepSlow = true })
	if G == nil then return end
	S.removeByStacking(server, battle, G, S.MARK, "h7Acted75")
	S.removeByStacking(server, battle, G, S.MARK, "h7Acted")
	-- abilities that read a second action in the same round as morale (Unstoppable, the Haven of Filth's miasma feast): an action from the miracle is not morale, so the stand-in starts from zero
	local acts = G:getBonuses({}):filter(function(b)
		return b:getStacking() == "h75MiasmaActs" or (b:getType() == "H7_SANCTUM_H7C" and math.floor(b:getVal() / 100000) == 1)
	end)
	if acts:size() > 0 then server:removeUnitBonuses(battle, G, acts) end
	local st = G:copy(); st:setHadMorale(true); server:changeUnit(battle, st, 0)
	local one = ENUM.BonusDuration.oneBattle
	server:addUnitBonus(battle, G, { type = "BATTLE_EVENT_TRIGGER", subtype = EVENT, val = 0, hidden = true, duration = one,
		sourceType = ENUM.BonusSource.other, stacking = "h7Twin75", addInfo = { kind = "twin" } }, true)
	if n > 0 then
		S.setMark(server, battle, G, "h7ActAgainCasts", n)
		server:addUnitBonus(battle, G, { type = "CASTS", val = -n, hidden = true, duration = one, sourceType = ENUM.BonusSource.other, stacking = "h7ActAgainSpent" }, true)
	end
	if dry then
		server:addUnitBonus(battle, G, { type = "FORGETFULL", val = 100, hidden = true, duration = one, sourceType = ENUM.BonusSource.other, stacking = "h7ActAgainDry" }, true)
	end
	log(server, battle, 2, { X.name(G) })
end

function Script:recharge(mechanics, server)
	if Proxy.trial(server) then return end
	local battle, side = mechanics:getBattle(), mechanics:getCasterSide()
	for _, u in ipairs(battle:getUnitsIf(function(x) return X.has(x, CD) end)) do
		-- the cooldown sits on each unit (by round) and "once per battle" on the battlefield; only the former is removed; the last digit of the id is the casting side
		local list = u:getBonuses({ type = CD }):filter(function(b)
			if b:getVal() % 10 ~= side then return false end
			for _, d in ipairs(b:getDuration() or {}) do if d == ENUM.BonusDuration.nTurns then return true end end
			return false
		end)
		if list:size() > 0 then Proxy.removeExact(server, battle, u, list) end
	end
	for _, u in ipairs(battle:getUnitsIf(function(x) return x:isAlive() and not x:isGhost() and not x:isTurret() and x:getSide() == side end)) do
		server:addUnitBonus(battle, u, { type = "HERO_SPELL_CASTS_PER_COMBAT_TURN", val = self.val or 2, hidden = true, propagator = "HERO",
			duration = "N_TURNS", turns = 1, sourceType = "OTHER", stacking = "h7Recharge75" }, false)
	end
	server:addBattleBonus(battle, { type = S.MARK, val = 1, hidden = true, duration = "ONE_BATTLE", sourceType = "OTHER", stacking = "h7Recharge" .. side })
	X.anim(server, battle, battle:getUnitsIf(function(x) return x:isAlive() and not x:isGhost() and not x:isTurret() and x:getSide() == side end), "swDispelMagic")
	log(server, battle, 3, {}, { self.val or 2 })
end

function Script:bloom(mechanics, server, dest)
	local battle, lvl = mechanics:getBattle(), Lib.level(mechanics)
	if Proxy.trial(server) or dest == nil or not self:bloomFits(mechanics, dest.hex) then return end      -- the computer does not cast this spell, and trial runs do not change the battlefield
	local creature = LIBRARY:getCreatureByName(self.creature)
	local unit = server:addUnit(battle, { count = 1, type = creature, side = mechanics:getCasterSide(), position = dest.hex, summoned = true })
	if unit == nil then return end
	local src = { type = BLOOM, val = self:value(mechanics), duration = "ONE_BATTLE", sourceType = "OTHER", stacking = BLOOM }
	server:addUnitBonus(battle, unit, src, false)
	server:addUnitBonus(battle, unit, { type = "H7_BLOOM_SHARE_H7C", val = 30, duration = "ONE_BATTLE", sourceType = "OTHER", stacking = "H7_BLOOM_SHARE_H7C" }, false)
	local extra = tier(self.hp, lvl, 500) - unit:getMaxHealth()
	if extra > 0 then
		server:addUnitBonus(battle, unit, { type = "STACK_HEALTH", val = extra, hidden = true, duration = "ONE_BATTLE", sourceType = "OTHER", stacking = "h7BloomHp" }, false)
		local st = unit:copy(); st:heal(extra, ENUM.HealLevel.heal, ENUM.HealPower.permanent); server:changeUnit(battle, st, extra)
	end
	if server:describeChanges() then
		server:addBattleBonus(battle, { type = "BATTLE_EVENT_TRIGGER", subtype = EVENT, val = 1, hidden = true, duration = "ONE_BATTLE",
			sourceType = "OTHER", stacking = "h7BloomWatch", addInfo = { kind = "bloom" } })
	end
end

function Script:meteorDamage(mechanics, unit, roll)
	local lvl = Lib.level(mechanics)
	local lo, hi = tier(self.lo, lvl, 0), tier(self.hi, lvl, 0)
	local raw = (roll or (lo + hi) / 2) + tier(self.per, lvl, 0) * Lib.power(mechanics)
	return Lib.adjust(mechanics, unit, raw * Lib.casterDamageFactor(mechanics))
end

function Script:apply(mechanics, server, target)
	local kind, battle, lvl = self.kind, mechanics:getBattle(), Lib.level(mechanics)
	local trial, key = Proxy.trial(server), mechanics:getSpell():getJsonKey()
	if kind == "recharge" then self:recharge(mechanics, server); X.refresh(server, battle); return end
	if kind == "bloom" then self:bloom(mechanics, server, target[1]); X.refresh(server, battle); return end
	local first, total, dead, many = nil, 0, 0, false
	for _, dest in ipairs(target) do
		local u = dest.unit
		if u == nil then
		elseif kind == "heal" then self:healOne(mechanics, server, u)
		elseif not u:isAlive() then
		elseif kind == "again" then self:again(mechanics, server, u)
		elseif kind == "drop" then if not trial then dropEffects(server, battle, u, self.drops) end
		elseif kind == "vamp" then
			local val = self:value(mechanics)
			if trial then Proxy.creditSide(server, battle, mechanics:getCasterSide(), Proxy.value(u) * math.min(val, u:getMaxHealth()) / u:getMaxHealth())
			else self:attach(mechanics, server, u, "heroes-memorial.h7:h7VampirismEvent", val, tier(self.turns, lvl, 2), { kind = "vamp" }) end
		elseif kind == "regen" then
			local val, turns = self:value(mechanics), tier(self.turns, lvl, 3)
			if trial then
				local miss = math.min(u:getTotalHealth() - u:getAvailableHealth() + Proxy.threat(battle, u) * 0.5, val * (turns - 1))
				Proxy.creditSide(server, battle, mechanics:getCasterSide(), Proxy.value(u) * miss * 0.6 / u:getMaxHealth())
			else
				dropEffects(server, battle, u, self.drops)
				self:attach(mechanics, server, u, "heroes-memorial.h7:h7SpringTick", val, turns)
			end
		elseif kind == "ice" then
			if trial then
				Proxy.creditSide(server, battle, mechanics:getCasterSide(), Proxy.value(u) * math.min(Proxy.threat(battle, u), u:getAvailableHealth()) * 0.2 / u:getMaxHealth())
			else self:attach(mechanics, server, u, "heroes-memorial.h7:h7IceArmorEvent", tier(self.chance, lvl, 50), tier(self.turns, lvl, 1), { kind = "ice" }) end
		elseif kind == "vuln" then
			local pct = tier(self.pct, lvl, 0)
			if pct > 0 and not trial then
				server:addUnitBonus(battle, u, { type = "SPELL_DAMAGE_REDUCTION", subtype = "fire", val = -pct, duration = "N_TURNS",
					turns = tier(self.turns, lvl, 2), sourceType = "SPELL_EFFECT", sourceID = key, sourceSecondaryID = mechanics:getEffectLevel(),
					stacking = key, icon = self.icon }, false)
			end
		elseif kind == "meteor" then
			local lo, hi = tier(self.lo, lvl, 0), tier(self.hi, lvl, 0)
			local dmg, killed = server:damageUnit(battle, u, self:meteorDamage(mechanics, u, not trial and server:rngInt(lo, hi) or nil))
			if first then many = true else first = u end
			total, dead = total + (dmg or 0), dead + (killed or 0)
		end
	end
	if first and total > 0 and server:describeChanges() then
		BattleLog.spellDamage(server, battle, mechanics:getSpell(), not many and first or nil, total, dead)
	end
	X.refresh(server, battle)
end

-- ---- Hover preview -----------------------------------------------------------------------------

function Script:getHealthChange(mechanics, spellTarget)
	local ok, r = pcall(function()
		if self.kind ~= "heal" and self.kind ~= "meteor" then return nil end
		local hp, n, unitType, mixed = 0, 0, nil, false
		for _, dest in ipairs(spellTarget or {}) do
			local u = dest.unit
			if u and not actionOnly(self, u) and self:isValidTarget(mechanics, u) and self:isReceptive(mechanics, u) then
				local c = u:copy()
				if self.kind == "meteor" then
					local h0, n0 = c:getAvailableHealth(), c:getCount()
					c:damage(self:meteorDamage(mechanics, u))
					hp, n = hp - (h0 - c:getAvailableHealth()), n - (n0 - c:getCount())
				else
					local amount, level = AB.reviveHeal(u, mechanics:applySpellBonus(self:value(mechanics), u))
					if amount > 0 and not noHeal(u) then
						local h, up = c:heal(math.floor(amount), level, ENUM.HealPower.permanent)
						hp, n = hp + (h or 0), n + (up or 0)
						if (up or 0) > 0 then
							if unitType ~= nil and unitType:getJsonKey() ~= u:getCreature():getJsonKey() then mixed = true end
							unitType = u:getCreature()
						end
					end
				end
			end
		end
		if self.kind == "meteor" then return { hpDelta = hp, unitsDelta = n } end
		if unitType == nil or mixed then return { hpDelta = hp, unitsDelta = 0 } end
		return { hpDelta = hp, unitsDelta = n, unitType = unitType }
	end)
	return ok and r or { hpDelta = 0, unitsDelta = 0 }
end

function Script:describeTargetStep(mechanics, partialTarget, hoveredHex)
	if #partialTarget ~= 0 or hoveredHex == nil or not hoveredHex:isValid() or mechanics:isMassive() then return nil end
	local spellName = mechanics:getSpell():getNameTextID()
	if self.kind == "bloom" then
		return { cursor = "kadCursorSummon", text = { append = { "core.genrltxt.26" }, replaceStrings = { spellName } },
			blockedText = { append = { "core.genrltxt.181" }, replaceStrings = { spellName } }, healthGainTextID = "vcmi.battleWindow.healValuePreview" }
	elseif self.kind == "heal" then
		local battle = mechanics:getBattle()
		local unit = battle:getUnitByPos(hoveredHex, true) or battle:getUnitByPos(hoveredHex, false)
		local names = { spellName }
		if unit ~= nil then names[2] = unit:getCreature():getNameTextID(unit:getCount()) end
		return { cursor = "combatHeal", text = { append = { "core.genrltxt.27" }, replaceStrings = names },
			blockedText = { append = { "core.genrltxt.23" } }, healthGainTextID = "vcmi.battleWindow.healValuePreview" }
	end
	return nil
end

return Script
