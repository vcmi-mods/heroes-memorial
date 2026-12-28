--- H7 memorial, Inferno (7.5): helpers shared by the battle scripts. Only used through require("heroes-memorial.h7:combat/h7InfLib"), not registered as a script.
--- Built on h7AttackLib / h7StatusLib / h7abLib. Hidden marks all use A.setMark (H7_ATK_MARK_H7C, told apart by stacking group).
---
---   X.noHeal(…, u, pct, turns)   healing received is cut (100 = no healing or resurrection at all); bookkeeping in combat/h7InfState (kind = noheal)
---   X.burn(…, u, per, turns)     burning: Fire damage when the unit's first action of each round ends (kind = burn)
---   X.web(…, u, turns)           Infernal Web: Attack and Defense -30%, Speed -1 (kind = web handles feasting and Predator)
---   X.strike(…)                  one instance of Fire damage, with log and casualty text

local A = require("heroes-memorial.h7:combat/h7AttackLib")
local S = require("heroes-memorial.h7:combat/h7StatusLib")
local Proxy = require("lib/kadAiProxy")
local X = { A = A, S = S, Proxy = Proxy }

X.MOD, X.LOG = "heroes-memorial.h7", "H7_LOG_INF_H7C"
X.DEMONS = { ["heroes-memorial.h7:h7InfernoHornedDemon"] = true, ["heroes-memorial.h7:h7InfernoSupervisorDemon"] = true }
local D = ENUM.BonusDuration

local function has(u, t, sub)
	local ok, r = pcall(function()
		if sub then return u:hasBonuses({ type = t, subtype = sub }) end
		return u:hasBonuses({ type = t })
	end)
	return ok and r == true
end
X.has = has

local function value(u, t, sub)
	local v = 0
	pcall(function()
		if sub then v = u:getBonusesValue({ type = t, subtype = sub }) or 0 else v = u:getBonusesValue({ type = t }) or 0 end
	end)
	return v
end
X.value = value

function X.src(u) return u:getCreature():getJsonKey() end
--- Which creature this is: shrunk and downgraded copies carry a source mark that is read first (as h7NecroRaise.sourceKey)
function X.kindOf(u)
	local ok, list = pcall(function() return u:getBonuses({ type = "H7_SOURCE_H7C" }) end)
	if ok and list ~= nil then
		for i = 1, list:size() do
			local st = list:getBonus(i):getStacking() or ""
			if string.sub(st, 1, 6) == "h7Src|" then return string.sub(st, 7) end
		end
	end
	return X.src(u)
end
function X.name(u) return u:getCreature():getNameTextID(math.max(1, u:getCount())) end

function X.log(server, battle, n, strings, numbers)
	if not server:describeChanges() then return end
	server:appendLog(battle, {
		append = { "core.bonus." .. X.LOG .. ".description." .. n },
		replaceStrings = strings or {},
		replaceNumbers = numbers or {}
	})
end

function X.anim(server, battle, list, name, sound)
	if #list == 0 or not server:describeChanges() then return end
	local fx = {}
	for _, u in ipairs(list) do table.insert(fx, { unit = u }) end
	server:showBattleAnimation(battle, fx, "h7/fx/" .. name, sound or "", 1.0, true)
end

function X.refresh(server, battle)
	if server:describeChanges() then server:refreshBattleUnits(battle) end
end

--- Constructs (non-living, mechanical, gargoyles); undead are counted separately
function X.construct(u) return has(u, "NON_LIVING") or has(u, "MECHANICAL") or has(u, "GARGOYLE") or has(u, "SIEGE_WEAPON") end
function X.living(u) return not X.construct(u) and not has(u, "UNDEAD") end
function X.negImmune(u)
	if has(u, "H7_CFX_ERASED_H7C") then return false end      -- magic immunity was removed by Soothing Waters (Conflux family)
	return has(u, "NEGATIVE_EFFECTS_IMMUNITY", "any") or has(u, "NEGATIVE_EFFECTS_IMMUNITY", "spellSchool.any")
end

function X.enemies(battle, unit, pred)
	return battle:getUnitsIf(function(o) return S.canHit(battle, unit, o) and (pred == nil or pred(o)) end)
end

function X.allies(battle, unit, pred)
	local side = unit:getSide()
	return battle:getUnitsIf(function(o)
		return o:isAlive() and not o:isGhost() and not o:isTurret() and o:getSide() == side and not has(o, "SIEGE_WEAPON")
			and (pred == nil or pred(o))
	end)
end

--- Enemies really hurt by this attack; alive = true: only those still alive
function X.hitTargets(battle, unit, payload, alive)
	local out = {}
	for _, e in ipairs(payload.targets or {}) do
		if e.unit ~= nil and e.unit:unitID() ~= unit:unitID() and (e.damage or 0) > 0 and battle:isHostile(unit, e.unit)
			and (not alive or e.unit:isAlive()) then table.insert(out, e) end
	end
	return out
end

--- A real stack: war machines, towers, summons and clones do not count (for casualty counting)
function X.realUnit(u)
	return not has(u, "SIEGE_WEAPON") and not u:isTurret() and not u:isClone() and not u:copy():isSummoned()
end

--- Hero primary skill: the total seen on the unit without what comes from the creature, experience or temporary effects; only hero base and artifacts count (as h7WarfareLib.heroAttack)
function X.heroStat(u, skill)
	local v = 0
	for _, src in ipairs({ "artifact", "heroBaseSkill" }) do
		local ok, n = pcall(function()
			return u:getBonusesValue({ type = "PRIMARY_SKILL", subtype = "primarySkill." .. skill, sourceType = ENUM.BonusSource[src] })
		end)
		if ok and type(n) == "number" then v = v + n end
	end
	return v
end

function X.add(server, battle, unit, d, key, turns)
	d.stacking = key
	d.sourceType = d.sourceType or ENUM.BonusSource.other
	d.sourceID = d.sourceID or X.src(unit)
	if turns then d.duration = D.nTurns; d.turns = turns else d.duration = D.oneBattle end
	server:addUnitBonus(battle, unit, d, false)
end

function X.drop(server, battle, unit, key, types)
	for _, t in ipairs(types) do A.removeByStacking(server, battle, unit, t, key) end
end

--- Attach a battle event (combat/h7InfState)
function X.hook(server, battle, unit, kind, val, turns)
	local key = "h7InfHook_" .. kind
	X.drop(server, battle, unit, key, { "BATTLE_EVENT_TRIGGER" })
	X.add(server, battle, unit, { type = "BATTLE_EVENT_TRIGGER", subtype = X.MOD .. ":h7InfState", val = val or 0, hidden = true,
		addInfo = { kind = kind } }, key, turns)
end

-- ---- Fire damage -------------------------------------------------------------------------------

--- Fire immunity and Fire reduction apply; returns the damage dealt. Parameters of logN: {target}, {damage}
function X.strike(server, battle, t, amount, anim, logN, sound)
	if t == nil or not t:isAlive() then return 0 end
	local v = A.schoolDamage(t, math.floor(amount), "fire")
	if v <= 0 then return 0 end
	local name = X.name(t)
	if anim then X.anim(server, battle, { t }, anim, sound) end
	local dealt, killed = A.hit(server, battle, t, v)
	dealt = dealt or v
	if logN then X.log(server, battle, logN, { name }, { dealt }) end
	if (killed or 0) > 0 and server:describeChanges() then A.perish(server, battle, t, killed) end
	return dealt, killed or 0
end

function X.estimate(u, amount)
	local v = A.schoolDamage(u, math.floor(amount), "fire")
	if v <= 0 then return 0, 0 end
	local first, per, n = u:getFirstHPleft(), u:getMaxHealth(), u:getCount()
	local killed = 0
	if v >= first then killed = math.min(n, 1 + math.floor((v - first) / per)) end
	return math.min(v, u:getAvailableHealth()), killed
end

-- ---- Burning -----------------------------------------------------------------------------------

function X.burning(u) return has(u, "H7_INF_BURN_H7C") end
function X.burn(server, battle, u, amount, turns)
	if amount <= 0 or u == nil or not u:isAlive() or S.schoolImmune(u, "fire") then return false end
	X.drop(server, battle, u, "h7InfBurn", { "H7_INF_BURN_H7C" })
	X.add(server, battle, u, { type = "H7_INF_BURN_H7C", val = math.floor(amount) }, "h7InfBurn", turns)
	X.hook(server, battle, u, "burn", math.floor(amount), turns)
	return true
end

-- ---- No healing --------------------------------------------------------------------------------

local N, HP, MAX = "h7InfNhN", "h7InfNhHp", "h7InfNhMax"
function X.healCut(u) return math.min(100, value(u, "H7_INF_NOHEAL_H7C")) end

function X.write(server, battle, u)
	A.setMark(server, battle, u, N, u:getCount())
	A.setMark(server, battle, u, HP, u:getFirstHPleft())
	A.setMark(server, battle, u, MAX, u:getMaxHealth())
end

--- spell = { id = spell json id, level = mastery }: put on by a spell, recorded as a spell effect, so it can be dispelled and removed by immunity
function X.noHeal(server, battle, u, pct, turns, key, spell)
	key = key or "h7InfNoHeal"
	X.drop(server, battle, u, key, { "H7_INF_NOHEAL_H7C" })
	local d = { type = "H7_INF_NOHEAL_H7C", val = pct }
	if spell then d.sourceType, d.sourceID, d.sourceSecondaryID = ENUM.BonusSource.spellEffect, spell.id, spell.level end
	X.add(server, battle, u, d, key, turns)
	X.hook(server, battle, u, "noheal", 0, 6)
	X.write(server, battle, u)
end

--- Audit: health above the last record was healed and is taken back proportionally; a count above the starting one or a changed maximum health is not healing, the record is renewed
function X.audit(server, battle, u)
	local pct = X.healCut(u)
	if pct <= 0 or not u:isAlive() then return 0 end
	local n, hp, max = A.markValue(u, N), A.markValue(u, HP), A.markValue(u, MAX)
	local cn, chp, cmax = u:getCount(), u:getFirstHPleft(), u:getMaxHealth()
	if n == nil or hp == nil or max ~= cmax or (cn > n and cn > u:getBaseAmount()) then X.write(server, battle, u); return 0 end
	local was, now = (n - 1) * max + hp, (cn - 1) * cmax + chp
	if now == was then return 0 end
	local back = now > was and math.floor((now - was) * pct / 100) or 0
	if back > 0 then
		local state = u:copy()
		state:damage(back)
		server:changeUnit(battle, state, 0)      -- 0: does not count as being hit
		X.log(server, battle, 2, { X.name(u) }, { back })
		X.refresh(server, battle)
	end
	X.write(server, battle, u)
	return back
end

-- ---- Infernal Web ------------------------------------------------------------------------------

function X.webbed(u) return has(u, "H7_INF_WEB_H7C") end
function X.canWeb(battle, src, u) return S.canHit(battle, src, u) and not X.construct(u) and not X.negImmune(u) end
function X.web(server, battle, u, turns)
	local key = "h7InfWeb"
	X.drop(server, battle, u, key, { "H7_INF_WEB_H7C", "PRIMARY_SKILL", "STACKS_SPEED" })
	local pct = ENUM.BonusValueType.percentToAll
	X.add(server, battle, u, { type = "H7_INF_WEB_H7C", val = 30 }, key, turns)
	X.add(server, battle, u, { type = "PRIMARY_SKILL", subtype = "primarySkill.attack", val = -30, valueType = pct, hidden = true }, key, turns)
	X.add(server, battle, u, { type = "PRIMARY_SKILL", subtype = "primarySkill.defence", val = -30, valueType = pct, hidden = true }, key, turns)
	if not has(u, "SPELL_IMMUNITY", "slow") then X.add(server, battle, u, { type = "STACKS_SPEED", val = -1, hidden = true }, key, turns) end
	X.hook(server, battle, u, "web", 0, turns)
end

-- ---- Maximum health changes --------------------------------------------------------------------

--- Raise maximum health by a percentage and fill up the top creature (used at battle start)
function X.moreHealth(server, battle, u, pct, key)
	local full = u:getFirstHPleft() >= u:getMaxHealth()
	X.add(server, battle, u, { type = "STACK_HEALTH", val = pct, valueType = ENUM.BonusValueType.percentToBase, hidden = true }, key)
	local lost = u:getMaxHealth() - u:getFirstHPleft()
	if full and lost > 0 then
		local st = u:copy(); st:heal(lost, ENUM.HealLevel.heal, ENUM.HealPower.permanent); server:changeUnit(battle, st, lost)
	end
end

--- After maximum health drops, the top creature may not exceed the new maximum
function X.clampHealth(server, battle, u)
	local over = u:getFirstHPleft() - u:getMaxHealth()
	if over > 0 then local st = u:copy(); st:damage(over); server:changeUnit(battle, st, 0) end
end

function X.waitHook(server, battle, unit, key) A.setMark(server, battle, unit, key, 1, 1) end
function X.turnEnded(server, battle, unit, other, key) return A.ownTurnEnded(server, battle, unit, other, key) end

return X
