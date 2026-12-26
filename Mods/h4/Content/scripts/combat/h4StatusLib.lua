--- Heroes IV Memorial (heroes-memorial.h4): helpers shared by the status abilities of combat/h4Proc.
--- Only loaded with require("heroes-memorial.h4:combat/h4StatusLib"), not registered as a script.
--- Started as a copy of the Heroes VII h7StatusLib; it now uses only Heroes IV identifiers, so the Heroes IV submod works without Heroes VII.
---
--- Function list (L = require("heroes-memorial.h4:combat/h4StatusLib"))
---   Marks (hidden bonus H4_STATE_H4C, kept apart by stacking group): L.markValue / L.setMark / L.clearMark / L.removeByStacking
---   Chances: L.boost(unit) (Deduction), L.roll(server, battle, unit, pct)
---   Targets: L.canHit(battle, unit, t) (alive, not a ghost, not an arrow tower, not a war machine, not invincible, hostile)
---         L.schoolImmune(t, school) (school: earth / fire / water / air / dark / light), L.spellImmune(t, spell)
---   Action tracking: L.ensureTracker(server, battle, unit) adds the battlefield tick of combat/h4Proc (mode "tick") once
---         L.acted(unit) already acted this round; L.turnsFor(t, n, acting) engine rounds needed to last n of its "own turns"
---   Display bonuses: L.setShow(server, battle, unit, type, val, turns, stacking, extraDuration)
---   Random negative spells: L.DEBUFFS (used by the random curse of combat/h4Proc)

local Proxy = require("lib/kadAiProxy")   -- Round 352: precise bonus removal (removal ignores the stacking group, see removeExact)
local M = {}

M.MOD = "heroes-memorial.h4"
M.MARK = "H4_STATE_H4C"
M.TRACKER = "h4ProcTick"

local D = ENUM.BonusDuration

-- ---- Marks -------------------------------------------------------------------------------------

local function byStacking(unit, typeName, key)
	return unit:getBonuses({ type = typeName }):filter(function(b) return b:getStacking() == key end)
end

function M.removeByStacking(server, battle, unit, typeName, key)
	local list = byStacking(unit, typeName, key)
	if list:size() > 0 then Proxy.removeExact(server, battle, unit, list) end
end

function M.markValue(unit, key)
	local list = byStacking(unit, M.MARK, key)
	if list:size() == 0 then return nil end
	return list:getBonus(1):getVal()
end

function M.clearMark(server, battle, unit, key)
	M.removeByStacking(server, battle, unit, M.MARK, key)
end

--- turns = nil: whole battle; otherwise N rounds (the engine counts down at the start of each round)
function M.setMark(server, battle, unit, key, val, turns)
	M.clearMark(server, battle, unit, key)
	local d = {
		type = M.MARK, val = val, hidden = true, stacking = key,
		sourceType = ENUM.BonusSource.other, sourceID = unit:getCreature():getJsonKey()
	}
	if turns then d.duration = D.nTurns; d.turns = turns else d.duration = D.oneBattle end
	server:addUnitBonus(battle, unit, d, true)
end

-- ---- Chances -------------------------------------------------------------------------------------

function M.boost(unit)
	local ok, v = pcall(function() return unit:getBonusesValue({ type = "CHANGECHANCE_BOOST" }) end)
	if ok and type(v) == "number" and v > 0 then return v end
	return 0
end

function M.roll(server, battle, unit, pct)
	if pct >= 100 then return true end
	if pct <= 0 then return false end
	local ok, r = pcall(function() return server:rollAbility(battle, unit, pct) end)
	if ok and type(r) == "boolean" then return r end
	return server:rngInt(1, 100) <= pct
end

-- ---- Targets and immunity -------------------------------------------------------------------------------

function M.canHit(battle, unit, t)
	if t == nil or not t:isAlive() or t:isGhost() or t:isTurret() or t:isInvincible() then return false end
	if not battle:isHostile(unit, t) then return false end
	if t:hasBonuses({ type = "SIEGE_WEAPON" }) then return false end
	return true
end

local Schools = require("heroes-memorial:lib/memorialSchools")
local SCHOOL = {
	earth = { "earth" }, fire = { "fire" }, water = { "water" }, air = { "air" },
	dark = Schools.ids("darkSchool"),
	light = Schools.ids("lightSchool"),
}

local function has(t, typeName, subtype)
	local ok, r = pcall(function() return t:hasBonuses({ type = typeName, subtype = subtype }) end)
	return ok and r == true
end

--- School immunity, negative school immunity, immunity to all negative effects
--- Plus H7 X Immunity / Magic Immunity (combat/h7Immunity, BATTLE_EVENT_TRIGGER h7SchoolImmunity with stacking h7SchoolImmunity_<school>,
--- h7MagicImmunity): blocks only that school's negative statuses (damage over time included); damage spells still hit (review R1: these were not recognized before, so Shadow Dragons still got Withering Venom)
local function h7Immune(t, school)
	local ok, list = pcall(function() return t:getBonuses({ type = "BATTLE_EVENT_TRIGGER" }) end)
	if not ok or list == nil then return false end
	for i = 1, list:size() do
		local b = list:getBonus(i)
		local st = b:getStacking() or ""
		local sub = tostring(b:getSubtype() or "")
		if st == "h7SchoolImmunity_" .. tostring(school) then return true end
		if sub == "h7MagicImmunity" or sub:sub(-16) == ":h7MagicImmunity" or sub:sub(-16) == ".h7MagicImmunity" then return true end
	end
	return false
end

function M.schoolImmune(t, school)
	if has(t, "NEGATIVE_EFFECTS_IMMUNITY", "any") then return true end
	for _, id in ipairs(SCHOOL[school] or {}) do
		if has(t, "SPELL_SCHOOL_IMMUNITY", id) or has(t, "NEGATIVE_EFFECTS_IMMUNITY", id) then return true end
	end
	return h7Immune(t, school)
end

function M.spellImmune(t, spell)
	return has(t, "SPELL_IMMUNITY", spell)
end

--- Two stacks adjacent (any hex touching)
function M.adjacent(a, b)
	if a:unitID() == b:unitID() then return false end
	local around = a:getSurroundingHexes()
	local hs = b:getHexes()
	for i = 1, hs:size() do
		if around:contains(hs:at(i)) then return true end
	end
	return false
end

--- units adjacent to unit that satisfy pred
function M.adjacentUnits(battle, unit, pred)
	local out = {}
	for _, o in ipairs(battle:getUnitsIf(function(u) return u:isAlive() and not u:isGhost() end)) do
		if M.adjacent(unit, o) and (pred == nil or pred(o)) then table.insert(out, o) end
	end
	return out
end

-- ---- Action tracking ---------------------------------------------------------------------------------

--- Same battlefield tick as combat/h4Proc ensureTick (BATTLE_EVENT_TRIGGER h4Proc, mode "tick", stacking h4ProcTick)
function M.ensureTracker(server, battle, unit)
	if byStacking(unit, "BATTLE_EVENT_TRIGGER", M.TRACKER):size() > 0 then return end
	server:addBattleBonus(battle, {
		type = "BATTLE_EVENT_TRIGGER", subtype = "heroes-memorial.h4:h4Proc", val = 0, hidden = true, addInfo = { mode = "tick" },
		duration = "ONE_BATTLE", sourceType = "OTHER", stacking = M.TRACKER
	})
end

--- Already acted this round (waiting does not count). The mark is added by the tick of combat/h4Proc when the action ends and disappears automatically at the start of the next round
function M.acted(unit)
	return M.markValue(unit, "h4Acted") ~= nil
end

--- Lasting until the target has acted n more times: one more engine round if it has already acted (or is acting) this round
function M.turnsFor(t, n, acting)
	if acting or M.acted(t) then return n + 1 end
	return n
end

-- ---- Display bonuses -------------------------------------------------------------------------------

--- Custom bonuses for display (the type has its own icon and description; the value fills ${val}). turns = nil means the whole battle; extra is an additional end condition (added to nTurns)
function M.setShow(server, battle, unit, typeName, val, turns, key, src, extra)
	M.removeByStacking(server, battle, unit, typeName, key)
	local d = {
		type = typeName, val = val, stacking = key,
		sourceType = ENUM.BonusSource.other, sourceID = src or unit:getCreature():getJsonKey()
	}
	if turns then d.duration = D.nTurns + (extra or 0); d.turns = turns else d.duration = D.oneBattle end
	server:addUnitBonus(battle, unit, d, false)
end

-- ---- Battle log ---------------------------------------------------------------------------------

function M.name(unit)
	return unit:getCreature():getNameTextID(unit:getCount())
end


-- ---- Random negative spells (Magic Touch, Shield of Chaos) ---------------------------------------------------------
--- H7's 7 negative statuses are replaced by original negative spells (Expert, H7 durations):
---   Dazzled (Light, Attack/Defense -4, 1 round) -> Misfortune; Burning (Fire, damage over time) -> Curse; Deep Freeze (Water, movement -3) -> Forgetfulness (shooters only);
---   Entangled (Earth, movement -2) -> Sorrow; Electrified (Air, Initiative to minimum) -> Slow; Time Control Slow -> Slow; Weakness -> Weakness
--- A new negative status first removes the one this table added before (H7 mRemoveCurrentDebuffs).
M.DEBUFFS = {
	{ spell = "misfortune",    turns = 1, anim = "C10SPF0", sound = "MISFORT" },
	{ spell = "curse",         turns = 3, anim = "C04SPW",  sound = "CURSE" },
	{ spell = "forgetfulness", turns = 3, anim = "C06SPW",  sound = "FORGET" },
	{ spell = "sorrow",        turns = 3, anim = "C14SPE0", sound = "SORROW" },
	{ spell = "slow",          turns = 3, anim = "C09SPE0", sound = "MUCKMIRE" },
	{ spell = "slow",          turns = 3, anim = "C09SPE0", sound = "MUCKMIRE" },
	{ spell = "weakness",      turns = 3, anim = "C17SPW0", sound = "WEAKNESS" },
}


return M
