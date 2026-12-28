--- Heroes 7 memorial, new creatures of the seven factions (7.5): shared battle script helpers. Only used through require("heroes-memorial.h7:combat/h7N75Lib"), not registered as a script.
--- Built on h7SanLib (functions not written here come from it).
---
---   X.mage(u)                 spellcasting creature (the Academy skill list, see h7N75Mages)
---   X.skeleton(u)             skeleton (both Heroes 7 skeletons and both original ones)
---   X.factor(src, t)          attack and defence factor
---   X.dispelOne(…, u, good)   removes one spell effect (good = true for a buff, false for a debuff) and returns the removed spell
---   X.slow(…, u, val, key)    timed slow, units immune to Slow are not affected
---   X.secret(u, stat, need)   condition of a secret ability: whether the hero's primary skill is high enough

local N = require("heroes-memorial.h7:combat/h7SanLib")
local MAGES = require("heroes-memorial.h7:combat/h7N75Mages")
local X = setmetatable({}, { __index = N })
local A = N.A
X.LOG = "H7_LOG_N75_H7C"
X.BOTH = { "damageTypeMelee", "damageTypeRanged" }

function X.log(server, battle, n, strings, numbers)
	if not server:describeChanges() then return end
	server:appendLog(battle, {
		append = { "core.bonus." .. X.LOG .. ".description." .. n },
		replaceStrings = strings or {},
		replaceNumbers = numbers or {}
	})
end

--- States from active skills count as effects of that spell and can be dispelled
function X.bySpell(d, spell)
	d.sourceType, d.sourceID, d.sourceSecondaryID = ENUM.BonusSource.spellEffect, X.MOD .. ":" .. spell, 0
	return d
end

function X.hook(server, battle, unit, kind, val, turns)
	local key = "h7N75Hook_" .. kind
	X.drop(server, battle, unit, key, { "BATTLE_EVENT_TRIGGER" })
	X.add(server, battle, unit, { type = "BATTLE_EVENT_TRIGGER", subtype = X.MOD .. ":h7N75State", val = val or 0, hidden = true,
		addInfo = { kind = kind } }, key, turns)
end
function X.unhook(server, battle, unit, kind) X.drop(server, battle, unit, "h7N75Hook_" .. kind, { "BATTLE_EVENT_TRIGGER" }) end

--- Prime immunity (hidden marker, value = damage reduction percentage; not counted if removed by Soothing Waters)
function X.primeWard(u) return X.has(u, "H7_PRIME_IMMUNITY_H7C") and not X.has(u, "H7_CFX_ERASED_H7C") and X.value(u, "H7_PRIME_IMMUNITY_H7C") or 0 end
function X.schoolDamage(t, v, school)
	v = A.schoolDamage(t, v, school)
	if school == "prime" then v = math.floor(v * (100 - math.min(100, X.primeWard(t))) / 100) end
	return v
end
--- States of this school cannot be added: school immunity, for prime the prime immunity
function X.schoolWard(u, school)
	if school == nil then return false end
	return school == "prime" and X.primeWard(u) > 0 or X.S.schoolImmune(u, school)
end

--- Same as h7SanLib.strike with its own log group; raw = true: amount already includes school resistance
function X.strike(server, battle, src, t, amount, school, anim, logN, sound, raw)
	if t == nil or not t:isAlive() then return 0, 0 end
	local v = math.floor(amount)
	if school and not raw then v = X.schoolDamage(t, v, school) end
	if v <= 0 then return 0, 0 end
	local names = { X.name(src), X.name(t) }
	if anim then X.anim(server, battle, { t }, anim, sound) end
	local dealt, killed = A.hit(server, battle, t, v)
	dealt, killed = dealt or v, killed or 0
	if logN and dealt > 0 then X.log(server, battle, logN, names, { dealt }) end
	if killed > 0 and server:describeChanges() then A.perish(server, battle, t, killed) end
	return dealt, killed
end

function X.mage(u) return MAGES[X.kindOf(u):gsub("^.*:", "")] == true end

local BONES = { ["heroes-memorial.h7:h7NecropolisSkeleton"] = true, ["heroes-memorial.h7:h7NecropolisSkeletonHoplite"] = true,
	["core:skeleton"] = true, ["core:skeletonWarrior"] = true, ["skeleton"] = true, ["skeletonWarrior"] = true }
function X.skeleton(u) return BONES[X.kindOf(u)] == true end

function X.factor(src, t, ranged)
	local diff = src:getAttack(ranged or false) - t:getDefense(ranged or false)
	if diff > 0 then return 1 + 0.05 * math.min(diff, 100) end
	return 1 - 0.025 * math.min(-diff, 28)
end

function X.secret(u, stat, need) return X.heroStat(u, stat) >= (need or 10) end

--- Picks the spell that was added last
function X.dispelOne(server, battle, u, good)
	local list, pick, spell = u:getBonuses({ sourceType = ENUM.BonusSource.spellEffect }), nil, nil
	for i = 1, list:size() do
		local id = tostring(list:getBonus(i):getSourceID() or "")
		if id ~= pick then
			local ok, sp = pcall(function() return LIBRARY:getSpellByName(id) end)
			if ok and sp ~= nil and not sp:isPersistent() and not sp:isAdventure() then
				local hit = false
				if good then hit = sp:isPositive() else hit = sp:isNegative() end
				if hit then pick, spell = id, sp end
			end
		end
	end
	if pick == nil then return nil end
	local mine = list:filter(function(b) return tostring(b:getSourceID() or "") == pick end)
	server:removeUnitBonuses(battle, u, mine)
	return spell
end

--- spell: added by a spell, can be dispelled
function X.slow(server, battle, u, val, key, turns, spell)
	X.drop(server, battle, u, key, { "STACKS_SPEED" })
	if X.has(u, "SPELL_IMMUNITY", "slow") or X.has(u, "SPELL_IMMUNITY", "spell.slow") then return false end
	local d = { type = "STACKS_SPEED", val = -val, hidden = true }
	X.add(server, battle, u, spell and X.bySpell(d, spell) or d, key, turns)
	return true
end

--- Damage percentage change (melee and ranged)
function X.damagePct(server, battle, u, pct, key, turns)
	for _, s in ipairs(X.BOTH) do X.add(server, battle, u, { type = "PERCENTAGE_DAMAGE_BOOST", subtype = s, val = pct, hidden = true }, key, turns) end
end

--- Timed increase of maximum health: fills the top creature if it was at full health
function X.swell(server, battle, u, pct, key, turns, spell)
	local full = u:getFirstHPleft() >= u:getMaxHealth()
	local d = { type = "STACK_HEALTH", val = pct, valueType = ENUM.BonusValueType.percentToAll, hidden = true }      -- multiplied together with health from secret abilities and experience
	X.add(server, battle, u, spell and X.bySpell(d, spell) or d, key, turns)
	local lost = u:getMaxHealth() - u:getFirstHPleft()
	if full and lost > 0 then
		local st = u:copy(); st:heal(lost, ENUM.HealLevel.heal, ENUM.HealPower.permanent); server:changeUnit(battle, st, lost)
	end
end

-- ---- Elemental Protection ----------------------------------------------------------------------
--- The golem that takes hits for unit; nil if there is none
function X.shielderOf(battle, unit)
	local id = A.markValue(unit, "h7N75ShieldBy")
	if id == nil then return nil end
	local g = battle:getUnitByID(id - 1)      -- the marker cannot be 0, so store id + 1
	if g == nil or not g:isAlive() or g:isGhost() or g:isInvincible() or not X.has(g, "H7_N75_PROTECT_H7C") or g:unitID() == unit:unitID() then return nil end
	return g
end
function X.unshield(server, battle, u)
	A.clearMark(server, battle, u, "h7N75ShieldBy")
	X.unhook(server, battle, u, "shielded")
	X.drop(server, battle, u, "h7N75Shielded", { "H7_N75_SHIELDED_H7C" })
end
--- The golem takes its protection back, maximum health returns to normal
function X.endProtect(server, battle, g)
	for _, u in ipairs(X.allies(battle, g, function(o) return A.markValue(o, "h7N75ShieldBy") == g:unitID() + 1 end)) do X.unshield(server, battle, u) end
	X.drop(server, battle, g, "h7N75Protect", { "H7_N75_PROTECT_H7C", "STACK_HEALTH" })
	if g:isAlive() then X.clampHealth(server, battle, g) end
end

return X
