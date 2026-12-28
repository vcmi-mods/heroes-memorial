--- Heroes 7 memorial, Conflux family (7.5): shared battle script helpers. Only used through require("heroes-memorial.h7:combat/h7CfxLib"), not registered as a script.
--- Built on h7SanLib (functions not written here come from it).
---
---   X.hook / X.unhook          add or remove a battle event (combat/h7CfxState)
---   X.strike(…)                same as h7SanLib.strike, the battle log uses H7_LOG_CFX_H7C
---   X.slow / X.unluck          lowers speed or luck (does not add up, later ones refresh it)
---   X.obstruct(...)            earth slow: units immune to harmful earth magic or to Slow are not affected
---   X.mana(…, unit, n)         mana discount: the hero's next cast this round costs n less (as with the Djinn's mana drain, the largest of several stacks counts)
---   X.cone(battle, unit, t)    cone: the target hex and the three hexes behind it
---   X.erased(u)                magic immunity was removed by Soothing Waters

local N = require("heroes-memorial.h7:combat/h7SanLib")
local M = require("heroes-memorial.h7:combat/h7dLib")
local Schools = require("heroes-memorial:lib/memorialSchools")
local X = setmetatable({}, { __index = N })
--- Subtype that spells of a school use now: the schools of Tears of Ashan when it is loaded, otherwise the memorial's own
local function current(school) local ids = Schools.ids(school); return ids[#ids] end
local A, S = N.A, N.S
X.LOG, X.M = "H7_LOG_CFX_H7C", M
X.SCHOOLS = { "fire", "water", "air", "earth", "light", "dark" }
X.SUB = { fire = "spellSchool.fire", water = "spellSchool.water", air = "spellSchool.air", earth = "spellSchool.earth",
	light = current("lightSchool"), dark = current("darkSchool") }
local BOTH = { "damageTypeMelee", "damageTypeRanged" }

function X.log(server, battle, n, strings, numbers)
	if not server:describeChanges() then return end
	server:appendLog(battle, {
		append = { "core.bonus." .. X.LOG .. ".description." .. n },
		replaceStrings = strings or {},
		replaceNumbers = numbers or {}
	})
end

function X.hook(server, battle, unit, kind, val, turns)
	local key = "h7CfxHook_" .. kind
	X.drop(server, battle, unit, key, { "BATTLE_EVENT_TRIGGER" })
	X.add(server, battle, unit, { type = "BATTLE_EVENT_TRIGGER", subtype = X.MOD .. ":h7CfxState", val = val or 0, hidden = true,
		addInfo = { kind = kind } }, key, turns)
end
function X.hooked(unit, kind) return A.byStacking(unit, "BATTLE_EVENT_TRIGGER", "h7CfxHook_" .. kind):size() > 0 end
function X.unhook(server, battle, unit, kind) X.drop(server, battle, unit, "h7CfxHook_" .. kind, { "BATTLE_EVENT_TRIGGER" }) end

--- One instance for the whole battle (every unit inherits it), added only once
function X.watch(server, battle, unit, kind)
	local key = "h7CfxWatch_" .. kind
	if A.byStacking(unit, "BATTLE_EVENT_TRIGGER", key):size() > 0 then return end
	server:addBattleBonus(battle, { type = "BATTLE_EVENT_TRIGGER", subtype = X.MOD .. ":h7CfxState", val = 0, hidden = true,
		duration = "ONE_BATTLE", sourceType = "OTHER", stacking = key, addInfo = { kind = kind } })
end

--- raw = true: amount already includes school resistance
function X.strike(server, battle, src, t, amount, school, anim, logN, sound, raw)
	if t == nil or not t:isAlive() then return 0, 0 end
	local v = math.floor(amount)
	if school and not raw then v = A.schoolDamage(t, v, school) end
	if v <= 0 then return 0, 0 end
	local names = { X.name(src), X.name(t) }
	if anim then X.anim(server, battle, { t }, anim, sound) end
	local dealt, killed = A.hit(server, battle, t, v)
	dealt, killed = dealt or v, killed or 0
	if logN and dealt > 0 then X.log(server, battle, logN, names, { dealt }) end
	if killed > 0 and server:describeChanges() then A.perish(server, battle, t, killed) end
	return dealt, killed
end

--- Damage percentage change (melee and ranged)
function X.damagePct(server, battle, u, pct, key, turns)
	for _, s in ipairs(BOTH) do X.add(server, battle, u, { type = "PERCENTAGE_DAMAGE_BOOST", subtype = s, val = pct, hidden = true }, key, turns) end
end

-- ---- Timed slow and luck penalty ---------------------------------------------------------------
function X.obstruct(server, battle, u, val, turns)
	if X.negImmune(u) or S.schoolImmune(u, "earth") or X.has(u, "SPELL_IMMUNITY", "slow") then return false end
	X.drop(server, battle, u, "h7CfxObstruct", { "STACKS_SPEED", "H7_CFX_OBSTRUCT_H7C" })
	X.add(server, battle, u, { type = "STACKS_SPEED", val = -val, hidden = true }, "h7CfxObstruct", turns)
	X.add(server, battle, u, { type = "H7_CFX_OBSTRUCT_H7C", val = val }, "h7CfxObstruct", turns)
	return true
end
function X.unluck(server, battle, u, val, turns)
	if X.negImmune(u) or X.has(u, "H7_PRIME_IMMUNITY_H7C") and not X.erased(u) then return false end
	X.drop(server, battle, u, "h7CfxParanoia", { "LUCK", "H7_CFX_PARANOIA_H7C" })
	X.add(server, battle, u, { type = "LUCK", val = -val, hidden = true }, "h7CfxParanoia", turns)
	X.add(server, battle, u, { type = "H7_CFX_PARANOIA_H7C", val = val }, "h7CfxParanoia", turns)
	return true
end

-- ---- Mana discount (same markers as h7ManaDrain) -----------------------------------------------
local PENDING, CREDIT, COST, TAG = "H7_MANA_PENDING_H7C", "H7_MANA_CREDIT_H7C", "CHANGES_SPELL_COST_FOR_ALLY", "h7ManaCredit"
function X.mana(server, battle, unit, n)
	M.setMark(server, battle, unit, PENDING, (M.markVal(unit, PENDING, TAG) or 0) + n, nil, TAG, true)
	X.log(server, battle, 15, { X.name(unit) }, { n })
end
function X.manaRound(server, battle, unit)
	M.clearMark(server, battle, unit, COST, TAG)
	M.clearMark(server, battle, unit, CREDIT, TAG)
	local have = M.markVal(unit, PENDING, TAG) or 0
	if not unit:isAlive() or have <= 0 then return end
	M.clearMark(server, battle, unit, PENDING, TAG)
	M.setMark(server, battle, unit, COST, have, 1, TAG, true)
	M.setMark(server, battle, unit, CREDIT, have, 1, TAG, false, { icon = "h7/abilities/h7CfxAttract" })
end

-- ---- Cone --------------------------------------------------------------------------------------
function X.cone(battle, unit, t)
	local from, to = A.nearestHex(unit, t), A.nearestHex(t, unit)
	local out = {}
	if from == nil or to == nil or A.hexDistance(from, to) ~= 1 then return out end
	for _, h in pairs(A.hexTable(battle)) do
		local d = A.hexDistance(to, h)
		if d == 0 or (d == 1 and A.hexDistance(from, h) == 2) then out[#out + 1] = h end
	end
	return out
end

-- ---- Schools -----------------------------------------------------------------------------------
function X.erased(u) return X.has(u, "H7_CFX_ERASED_H7C") end
local NAMES = { light = "lightSchool", dark = "darkSchool" }
--- Sum of the creature's innate damage reduction for a school (positive is resistance, negative is weakness)
function X.innate(u, school)
	local want, sum = NAMES[school] or school, 0
	local ok, list = pcall(function() return u:getBonuses({ type = "SPELL_DAMAGE_REDUCTION", sourceType = ENUM.BonusSource.creatureAbility }) end)
	if not ok or list == nil then return 0, false end
	local weak = false
	for i = 1, list:size() do
		local b = list:getBonus(i)
		local sub = string.gsub(tostring(b:getSubtype() or ""), "%d+(%a+School)$", "%1") -- 01lightSchool of Tears of Ashan = lightSchool
		if sub == want or sub:sub(-(#want + 1)) == "." .. want or sub:sub(-(#want + 1)) == ":" .. want then
			sum = sum + b:getVal()
			if b:getVal() < 0 then weak = true end
		end
	end
	return sum, weak
end
--- Schools a unit belongs to: innate resistance or immunity to that school
function X.schoolsOf(u)
	local out = {}
	local tags = {}
	local list = u:getBonuses({ type = "BATTLE_EVENT_TRIGGER" })
	for i = 1, list:size() do
		local s = tostring(list:getBonus(i):getStacking() or ""):match("^h7SchoolImmunity_(%w+)$")
		if s then tags[s] = true end
	end
	for _, s in ipairs(X.SCHOOLS) do
		local sub = NAMES[s] and X.SUB[s] or s
		local own = tags[s] or X.innate(u, s) > 0
		if not own then
			local ok, n = pcall(function()
				return u:getBonuses({ type = "SPELL_SCHOOL_IMMUNITY", subtype = sub, sourceType = ENUM.BonusSource.creatureAbility }):size()
			end)
			own = ok and n > 0
		end
		if own then out[#out + 1] = s end
	end
	return out
end

return X
