--- Stand-in helper for "act again" (Elrath's Miracle (H7)). Only used through require("heroes-memorial.h7:combat/h7FormSwap"), not registered as a script.
--- Copied from combat/h6FormSwap of h6-creatures (Sun Rider, Dual Form): h6-creatures depends on this mod, so this mod cannot depend on it and keeps its own copy.
---
--- The engine does not let scripts turn "acted" back to "not acted", so: hide the original O (ghost marker; count, experience, artifacts and army slot all stay),
--- Adds a temporary unit G of the same creature in place; G has not acted yet, so the engine gives it a turn; after acting it is removed and O takes G's place,
--- Health lost and spell effects gained or lost this turn all move back to O. If the battle ends while the stand-in is active, O counts.
--- Parameters of battle event triggers (BATTLE_EVENT_TRIGGER) cannot be read, so only the kinds in KNOWN are moved (life steal, Ice Armor, Healing Spring), the rest stay on O,
--- Does nothing while the stand-in acts. The stand-in's own marker (OWN) is never moved to O: the moved one has no parameters and would replace the real one next time, so the stand-in could not be swapped back.

local S = require("heroes-memorial.h7:combat/h7StatusLib")
local Proxy = require("lib/kadAiProxy")
local M = {}
local L = { setMark = S.setMark, markValue = S.markValue, removeByStacking = S.removeByStacking }
function L.spell(id)
	local ok, s = pcall(function() return LIBRARY:getSpellByName(id) end)
	return ok and s or nil
end

M.LINK = "h7ActAgainOrig"   -- marker on the stand-in: id of the original unit

local OWN = { h7Twin75 = true, h7TwinWait = true, h7ActAgainCasts = true, h7ActAgainSpent = true, h7ActAgainDry = true }
local KNOWN = { h7VampirismEvent = { kind = "vamp" }, h7IceArmorEvent = { kind = "ice" }, h7SpringTick = {} }
--- Whether it is a battle event trigger; for known ones returns the parameters needed to write it back
local function event(b)
	local t = b:getType() or ""
	if t ~= "" and t ~= "BATTLE_EVENT_TRIGGER" then return false end
	return true, KNOWN[string.match(tostring(b:getSubtype() or ""), "([^:]+)$") or ""]
end

local function durMask(b)
	local d = 0
	for _, x in ipairs(b:getDuration() or {}) do d = d + x end
	return d
end

-- subtype: a name that was read can be written back as is; the number -1 means "no subtype" (same as kadAiProxy.restoreSubtype)
local DAMAGE_SUB = { ["0"] = "damageTypeMelee", ["1"] = "damageTypeRanged" }
local DAMAGE_TYPES = { GENERAL_DAMAGE_REDUCTION = true, PERCENTAGE_DAMAGE_BOOST = true, FIRST_STRIKE = true }
local function subtypeOf(b)
	local sub = b:getSubtype()
	if sub == nil or sub == "" or sub == "none" or sub == "-1" then return nil end
	local n = tonumber(sub)
	if n == nil then return sub end
	if DAMAGE_TYPES[b:getType()] and DAMAGE_SUB[sub] then return DAMAGE_SUB[sub] end
	return n
end

local function key(b)
	return table.concat({ b:getType(), b:getSubtype(), tostring(b:getSource()), b:getSourceID(), b:getVal(),
		tostring(b:getValType()), tostring(b:getEffectRange()), durMask(b), b:getStacking(), b:getTurnsRemain(),
		tostring(b:isHidden()) }, "|")
end

-- description to write back unchanged; asCopy = the copy for the light form only (source set to stack experience, lasts all battle)
local function descOf(b, asCopy)
	local d = {
		type = b:getType(), val = b:getVal(), valueType = b:getValType(), effectRange = b:getEffectRange(),
		duration = durMask(b), stacking = b:getStacking(), hidden = b:isHidden()
	}
	local sub = subtypeOf(b)
	if sub ~= nil then d.subtype = sub end
	if b:getTurnsRemain() > 0 then d.turns = b:getTurnsRemain() end
	-- both getters throw when addInfo is a JSON object (battle event script parameters), so wrap them
	local okv, vec = pcall(function() return b:getParametersAsVector() end)
	if okv and vec ~= nil and #vec > 0 then d.addInfo = vec
	else
		local okn, n = pcall(function() return b:getParametersAsNumber() end)
		if okn and n ~= nil and n ~= 0 then d.addInfo = n end
	end
	local isEv, info = event(b)
	if isEv and info ~= nil then d.addInfo = next(info) and info or nil end
	local src = b:getSource()
	if asCopy then
		-- source is set to "stack experience": the stacking group stays (the charge bonus from experience must replace the creature's own, not add to it) and it is not moved when changing back
		d.sourceType = ENUM.BonusSource.stackExperience
		d.duration = ENUM.BonusDuration.oneBattle; d.turns = nil
	elseif src == ENUM.BonusSource.spellEffect and L.spell(b:getSourceID()) ~= nil then
		d.sourceType = src; d.sourceID = b:getSourceID()
		d.sourceSecondaryID = 0 -- Lua cannot read the original cast level, so use 0, or the status text would pick garbage for "any level"
	elseif src == ENUM.BonusSource.creatureAbility and b:getSourceID() ~= "" then
		d.sourceType = src; d.sourceID = b:getSourceID()
	else
		d.sourceType = ENUM.BonusSource.other
	end
	return d
end

local function isOwnAbility(b)
	return b:getSource() == ENUM.BonusSource.creatureAbility and durMask(b) == ENUM.BonusDuration.permanent
end

-- creature abilities ignore the source id (the original and the light form are two creatures): do not copy what the light form already has
local function abilityKey(b)
	return table.concat({ b:getType(), b:getSubtype(), b:getVal(), tostring(b:getValType()), tostring(b:getEffectRange()),
		b:getStacking() }, "|")
end

-- abilities of the original tied to the Sun Rider itself that the light form must not have (casting this skill, number of casts, cooldown trigger)
local NOT_FOR_LIGHT = { SPELLCASTER = true, CASTS = true, NO_SPELLCAST_BY_DEFAULT = true }
local function steedOnly(b)
	if NOT_FOR_LIGHT[b:getType()] then return true end
	-- BATTLE_EVENT_TRIGGER is not in the engine's bonus type table, so getType() returns an empty string; the subtype carries the mod prefix
	local t, sub = b:getType(), tostring(b:getSubtype() or "")
	return (t == "" or t == "BATTLE_EVENT_TRIGGER") and (sub == "h6Cooldown" or sub:sub(-12) == ":h6Cooldown")
end

--- Bonuses whose type cannot be read (BATTLE_EVENT_TRIGGER and so on) cannot be rebuilt, so they are not moved
local function rebuildable(b)
	if (b:getType() or "") == "" then return false end
	local isEv, info = event(b)
	return not isEv or info ~= nil or durMask(b) == ENUM.BonusDuration.permanent
end

--- Bonuses that change in battle and must move both ways: spell effects and temporary script bonuses with source "other / creature ability" (skill markers, cooldowns...)
local function transferable(b)
	local src = b:getSource()
	if src ~= ENUM.BonusSource.spellEffect and src ~= ENUM.BonusSource.other and src ~= ENUM.BonusSource.creatureAbility then return false end
	if durMask(b) == ENUM.BonusDuration.permanent then return false end
	local st = b:getStacking() or ""
	if st == M.LINK or OWN[st] then return false end
	-- casts are counted separately: refunded casts stay on their own unit (copying them would give the temporary unit extra casts)
	if b:getType() == "CASTS" then return false end
	return true
end

local function count(list, pred)
	local c, sample = {}, {}
	for i = 1, list:size() do
		local b = list:getBonus(i)
		if pred(b) then
			local k = key(b); c[k] = (c[k] or 0) + 1; sample[k] = b
		end
	end
	return c, sample
end

--- The light form is not slowed (original "immune to movement reduction"): negative speed from spells is not copied
local function slowing(b)
	return b:getSource() == ENUM.BonusSource.spellEffect and b:getType() == "STACKS_SPEED" and b:getVal() < 0
end

--- Bonuses to add from original O to light form G: what O has and G lacks. O's own creature abilities are added only if the light form lacks them
--- (abilities other mods add by creature come along too), the Sun Rider's own casting ability is not added
--- opts.abilities = false: do not copy the original's own abilities (Dual Form: the two forms have different abilities by design)
--- opts.keepSlow = true: copy slows from spells too (only the Sun Rider's light form is immune to slow)
function M.snapshotFor(O, opts)
	opts = opts or {}
	local all = O:getBonuses({})
	local out = {}
	for i = 1, all:size() do
		local b = all:getBonus(i)
		local skip = (slowing(b) and not opts.keepSlow) or (isOwnAbility(b) and (steedOnly(b) or opts.abilities == false))
			or b:getType() == "CASTS" or OWN[b:getStacking() or ""] or not rebuildable(b)
		if not skip then
			out[#out + 1] = { k = key(b), ak = isOwnAbility(b) and abilityKey(b) or nil, d = descOf(b, not transferable(b)) }
		end
	end
	return out
end

function M.copyTo(server, battle, G, snapshot)
	local gl = G:getBonuses({})
	local have = count(gl, function() return true end)
	local haveAb = {}
	for i = 1, gl:size() do
		local b = gl:getBonus(i)
		if isOwnAbility(b) then local k = abilityKey(b); haveAb[k] = (haveAb[k] or 0) + 1 end
	end
	local used, usedAb = {}, {}
	for _, e in ipairs(snapshot) do
		local k, pool, u = e.k, have, used
		if e.ak ~= nil then k, pool, u = e.ak, haveAb, usedAb end
		u[k] = (u[k] or 0) + 1
		if u[k] > (pool[k] or 0) then server:addUnitBonus(battle, G, e.d, true) end
	end
end

--- Changing back: syncs G's movable bonuses to O (adds what G has more of, removes what O has more of; cooldown markers are only added, those put on O while hidden must stay)
function M.syncBack(server, battle, G, O)
	local function movable(b) return transferable(b) and rebuildable(b) end
	local cg, sg = count(G:getBonuses({}), movable)
	local co, so = count(O:getBonuses({}), movable)
	-- what O has more of than G: remove all of it from O, then add back G's count (the engine matches eight fields on removal, a single one cannot be removed)
	local drop = {}
	for k, n in pairs(co) do
		if n > (cg[k] or 0) and so[k]:getType() ~= "H6_COOLDOWN_H6C" then drop[k] = true end
	end
	if next(drop) ~= nil then
		local list = O:getBonuses({}):filter(function(b) return movable(b) and drop[key(b)] == true end)
		if list:size() > 0 then Proxy.removeExact(server, battle, O, list) end
	end
	-- what G has more of than O (including what was just removed): add up to G's count
	for k, n in pairs(cg) do
		local have = drop[k] and 0 or (co[k] or 0)
		for _ = have + 1, n do server:addUnitBonus(battle, O, descOf(sg[k], false), true) end
	end
end

--- Swaps temporary form T back to the original O: moves bonuses back, removes T, puts O in T's place (health follows T)
function M.swapBack(server, battle, T, O)
	local pos = T:getPosition()
	local health = T:isAlive() and T:getAvailableHealth() or 0
	M.syncBack(server, battle, T, O)
	-- the figure on screen only changes place when the unit "moves"; setting the position directly would leave it behind. While O is still hidden, teleport it there silently, then remove T and release O
	if server:describeChanges() and T:isAlive() and O:getPosition() ~= pos then server:moveUnit(battle, O, pos, true) end
	server:removeUnit(battle, T)
	M.restore(server, battle, O, pos, health)
	return pos, health
end

--- Swaps original O for temporary form to: hides O, adds to in place (temporary unit), copies bonuses, aligns health and records the original id. Returns the new unit
function M.swapOut(server, battle, O, to, opts)
	local hex = O:getPosition()
	local health = O:getAvailableHealth()
	local carry = M.snapshotFor(O, opts)
	M.hide(server, battle, O)
	local G = server:addUnit(battle, { count = O:getCount(), type = to, side = O:getSide(), position = hex, summoned = true })
	if G == nil then
		M.restore(server, battle, O, hex, health)
		return nil
	end
	M.copyTo(server, battle, G, carry)
	local cur = G:getAvailableHealth()
	if cur > health then
		local st = G:copy(); st:damage(cur - health); server:changeUnit(battle, st, 0)
	elseif cur < health then      -- health bonuses (commander, stack experience, stack artifacts) are added afterwards, so the maximum rises while current health lags behind
		local st = G:copy(); st:heal(health - cur, ENUM.HealLevel.resurrect, ENUM.HealPower.permanent); server:changeUnit(battle, st, 0)
	end
	L.setMark(server, battle, G, M.LINK, O:unitID())
	return G
end

function M.byId(battle, id)
	local list = battle:getUnitsIf(function(u) return u:unitID() == id end)
	return list[1]
end

function M.original(battle, G)
	local id = L.markValue(G, M.LINK)
	if id == nil then return nil end
	return M.byId(battle, id)
end

--- O's health follows G's current state (O is hidden, no animation and no death event)
function M.syncHealth(server, battle, G, O)
	if O == nil then return end
	local gh = G:isAlive() and G:getAvailableHealth() or 0
	local oh = O:isAlive() and O:getAvailableHealth() or 0
	if gh == oh then return end
	local st = O:copy()
	if gh < oh then
		st:damage(oh - gh); server:changeUnit(battle, st, gh - oh)
	elseif O:isAlive() then
		st:heal(gh - oh, ENUM.HealLevel.resurrect, ENUM.HealPower.permanent); server:changeUnit(battle, st, gh - oh)
	end
end

--- Hides the original unit
-- the engine's spell targeting (isValidTarget) ignores the ghost marker, so mass spells would hit the hidden original. While it is hidden, give it a hidden
-- absolute spell immunity (LEVEL_SPELL_IMMUNITY 5), removed when the unit returns. Level 0 creature abilities are not affected.
M.HIDE_IMMUNE = "h6FormHiddenImmune"

function M.hide(server, battle, O)
	local st = O:copy()
	st:setGhost(true)
	st:setHadMorale(true)
	server:changeUnit(battle, st, 0)
	server:addUnitBonus(battle, O, { type = "LEVEL_SPELL_IMMUNITY", val = 5, hidden = true,
		duration = ENUM.BonusDuration.oneBattle, sourceType = ENUM.BonusSource.other, stacking = M.HIDE_IMMUNE,
		valueType = ENUM.BonusValueType.additiveValue }, false)
	-- for units whose shot counts as a spell (SPELL_LIKE_ATTACK, e.g. Titans) the engine collects targets by hex and ignores the ghost marker; such a shot is non-magical and level 0,
	-- the spell immunity above does not stop it: the hidden original would be hit as well, its hit animation would never finish and the battle would hang. The engine only skips invulnerable units here, so add a hidden invulnerability too
	server:addUnitBonus(battle, O, { type = "INVINCIBLE", val = 0, hidden = true,
		duration = ENUM.BonusDuration.oneBattle, sourceType = ENUM.BonusSource.other, stacking = M.HIDE_IMMUNE,
		valueType = ENUM.BonusValueType.additiveValue }, false)
end

--- Puts the original back: place and health follow G (G must be removed first to free the hexes)
function M.restore(server, battle, O, pos, health)
	L.removeByStacking(server, battle, O, "LEVEL_SPELL_IMMUNITY", M.HIDE_IMMUNE)
	L.removeByStacking(server, battle, O, "INVINCIBLE", M.HIDE_IMMUNE)
	local st = O:copy()
	st:setGhost(false)
	st:setPosition(pos)
	server:changeUnit(battle, st, 0)
	local cur = O:isAlive() and O:getAvailableHealth() or 0
	if health > cur then
		st = O:copy(); st:heal(health - cur, ENUM.HealLevel.resurrect, ENUM.HealPower.permanent); server:changeUnit(battle, st, health - cur)
	elseif health < cur then
		st = O:copy(); st:damage(cur - health); server:changeUnit(battle, st, health - cur)
	end
end

return M
