local Base = require("battleEvent/battleEvent")
local X = require("heroes-memorial.h7:combat/h7InfLib")
local E = require("heroes-memorial.h7:combat/h7EarthLib")
local SL = require("heroes-memorial.h7:combat/h7SLLib")
local F = require("heroes-memorial.h7:combat/h7FormSwap")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Battle events of the 7.5 guild spells, kind:
---   acted    (global, carried by every unit) records that it has acted this round, waiting does not count; used by the miracle
---   vamp     life steal: counts every attack or retaliation that dealt damage and restores val per count when the action ends (no resurrection)
---   ice      Ice Armor: enemies hitting it in melee have a val% chance to be frozen, only when the action ends, so the retaliation does not break the ice
---   twin     the miracle's stand-in: swaps the original back after acting or when a round starts; if it dies, the original dies with it
---   bloom    (global, carried by every unit) Flower of Life: heals adjacent allies at the start of the round; it absorbs 30% of the melee and ranged damage they take;
---            when a side has only flowers left, the flower leaves too

local A, S = X.A, X.S
--- Scorched Land (Shenzhou): "no healing, no resurrection"; without that mod the bonus type does not exist and counts as absent
function X.noHeal(u)
	local ok, r = pcall(function() return u:hasBonuses({ type = "AOM_CHI_NOHEAL" }) end)
	return ok and r == true
end
local LOG = "H7_GUILD75_LOG_H7C"
local BLOOM = "H7_BLOOM_H7C"
local TAG, LINK = "Bloom75", "H7_SHARE_LINK_H7C"
local SHARE = 30

local function log(server, battle, n, strings, numbers)
	if not server:describeChanges() then return end
	server:appendLog(battle, { append = { "core.bonus." .. LOG .. ".description." .. n },
		replaceStrings = strings or {}, replaceNumbers = numbers or {} })
end

local function same(a, b) return a ~= nil and b ~= nil and a:unitID() == b:unitID() end

-- ---- Whether the unit has acted this round -----------------------------------------------------

local ACTED, WAITED = "h7Acted75", "h7Waited75"
local function actedDone(server, battle, unit, other)
	if not same(unit, other) or not unit:isAlive() then return end
	if S.markValue(unit, WAITED) ~= nil then S.clearMark(server, battle, unit, WAITED); return end
	if S.markValue(unit, ACTED) == nil then S.setMark(server, battle, unit, ACTED, 1, 1) end
end

-- ---- Swapping the stand-in back ----------------------------------------------------------------

--- Life steal: settles the recorded hits
local function vampSettle(server, battle, unit, val)
	local n = S.markValue(unit, "h7Vamp75")
	if n == nil then return end
	S.clearMark(server, battle, unit, "h7Vamp75")
	if not unit:isAlive() or X.noHeal(unit) then return end
	local want = math.min((val or 0) * n, unit:getMaxHealth() - unit:getFirstHPleft())
	if want <= 0 then return end
	local got = server:healUnit(battle, unit, want, ENUM.HealLevel.heal, ENUM.HealPower.permanent) or 0
	if got > 0 then
		X.anim(server, battle, { unit }, "h7CfxDrainHeal")
		log(server, battle, 1, { X.name(unit) }, { got })
		X.refresh(server, battle)
	end
end

--- Ice Armor: freezes the recorded enemies. Units acting now or already done this round need one more round to really lose 1 action
local function iceSettle(server, battle, unit, other)
	for _, t in ipairs(battle:getUnitsIf(function(u) return S.markValue(u, "h7IceArmorHit") == unit:unitID() + 1 end)) do
		S.clearMark(server, battle, t, "h7IceArmorHit")
		if t:isAlive() then
			local acting = same(t, other) or S.markValue(t, "h7Acted75") ~= nil
			if S.incapacitate(server, battle, t, t, { fragile = true, acting = acting, spell = "heroes-memorial.h7:h7IceArmor",
				showType = "H7_INF_FROZEN_H7C", anim = "h7/fx/swIceStrikeImpact", sound = "", logN = 7 }) then
				local D = ENUM.BonusDuration
				server:addUnitBonus(battle, t, { type = "GENERAL_DAMAGE_REDUCTION", subtype = "damageTypeAll", val = -30, hidden = true,
					stacking = "h7InfFrozen", duration = D.nTurns + D.untilBeingAttacked + D.untilTakingIndirectDamage,
					turns = S.turnsFor(t, 1, acting), sourceType = ENUM.BonusSource.spellEffect, sourceID = "heroes-memorial.h7:h7IceArmor", sourceSecondaryID = 0 }, false)
			end
		end
	end
end

local function casts(u)
	local n = 0
	local list = u:getBonuses({ type = "LUCK" })
	for i = 1, list:size() do if string.sub(list:getBonus(i):getStacking() or "", 1, 8) == "kadCast|" then n = n + 1 end end
	return n
end

local function back(server, battle, G)
	local O = F.original(battle, G)
	if O == nil then return end
	local used = casts(G) - (S.markValue(G, "h7ActAgainCasts") or 0)
	S.clearMark(server, battle, G, "h7ActAgainCasts")
	F.swapBack(server, battle, G, O)
	if used > 0 then
		server:addUnitBonus(battle, O, { type = "CASTS", val = -used, hidden = true, duration = ENUM.BonusDuration.oneBattle,
			sourceType = ENUM.BonusSource.other, stacking = "h7ActAgainSpent" }, true)
	end
	if O:isAlive() then S.setMark(server, battle, O, ACTED, 1, 1) end
	X.refresh(server, battle)
end

-- ---- Flower of Life ----------------------------------------------------------------------------

local function isBloom(u) return u:isAlive() and not u:isGhost() and u:hasBonuses({ type = BLOOM }) end

--- Own flower adjacent to unit (returns quickly when there is none)
local function bloomNear(battle, unit)
	if unit:hasBonuses({ type = BLOOM }) then return nil end
	local side, id = unit:getSide(), unit:unitID()
	return battle:getUnitsIf(function(u)
		return u:getSide() == side and u:unitID() ~= id and isBloom(u) and not u:isInvincible() and S.adjacent(u, unit)
	end)[1]
end

local function bloomRound(server, battle, unit)
	if not isBloom(unit) then return end
	local fx, total, amount = {}, 0, unit:getBonusesValue({ type = BLOOM })
	for _, u in ipairs(S.adjacentUnits(battle, unit, function(o)
		return o:getSide() == unit:getSide() and not o:isTurret() and not isBloom(o) and X.living(o) and not X.noHeal(o) end)) do
		if u:getAvailableHealth() < u:getTotalHealth() then
			local v = E.revive(server, battle, u, amount) or 0
			if v > 0 then total = total + v; fx[#fx + 1] = u end
		end
	end
	if total > 0 then
		X.anim(server, battle, fx, "h7InfHeal")
		log(server, battle, 4, { X.name(unit) }, { total })
		X.refresh(server, battle)
	end
end

--- Only flowers left on one side: they leave, so the battle ends normally
local function bloomAlone(server, battle, unit)
	if not isBloom(unit) then return end
	local side = unit:getSide()
	local left = battle:getUnitsIf(function(u)
		return u:getSide() == side and u:isAlive() and not u:isGhost() and not u:isTurret() and not isBloom(u) and not X.has(u, "SIEGE_WEAPON")
	end)
	if #left == 0 then
		server:removeUnit(battle, unit)
		X.refresh(server, battle)
	end
end

-- ---- Events ------------------------------------------------------------------------------------

function Script:onWait(server, battle, unit, other)
	if other ~= nil and not same(unit, other) then return end
	if self.kind == "acted" then S.setMark(server, battle, unit, WAITED, 1, 1)
	elseif self.kind == "twin" then S.setMark(server, battle, unit, "h7TwinWait", 1, 1) end
end

--- Casts that do not use up the turn (preparations) count like waiting
function Script:onUnitSpellcast(server, battle, unit)
	if self.kind == "acted" and S.noSkipCast(unit) then S.setMark(server, battle, unit, WAITED, 1, 1)
	elseif self.kind == "twin" and S.noSkipCast(unit) then S.setMark(server, battle, unit, "h7TwinWait", 1, 1) end
end

function Script:onAfterAttack(server, battle, unit, other, payload)
	if self.kind ~= "vamp" or not unit:isAlive() then return end
	if #X.hitTargets(battle, unit, payload) == 0 then return end
	S.setMark(server, battle, unit, "h7Vamp75", (S.markValue(unit, "h7Vamp75") or 0) + 1, 1)
end

function Script:onBeforeAttacked(server, battle, unit)
	if self.kind ~= "bloom" or bloomNear(battle, unit) == nil then return end
	SL.preHit(server, battle, unit, TAG, LINK)
end

function Script:onAfterAttacked(server, battle, unit, other, payload)
	if self.kind == "bloom" then
		local dealt, full = SL.postHit(server, battle, unit, TAG, LINK, payload, self)
		if dealt == nil then return end
		local want, b = full, bloomNear(battle, unit)
		if b ~= nil and full > 0 then
			local part = math.floor(full * SHARE / 100 + 0.5)
			if part > 0 then
				local bName = X.name(b)
				X.anim(server, battle, { b }, "slMartyr")
				local done, killed = server:damageUnit(battle, b, part)
				want = full - done
				-- the engine log only shows the hit that carried the temporary reduction (often 1 point) and not the damage added afterwards, so write the real amount here
				log(server, battle, 5, { bName, X.name(unit) }, { done, want })
				SL.perishLog(server, battle, b, killed)
			end
		end
		SL.settle(server, battle, unit, dealt, want)
	elseif self.kind == "ice" then
		if payload.ranged or other == nil or not other:isAlive() or not battle:isHostile(unit, other) then return end
		if S.schoolImmune(other, "water") or X.negImmune(other) or X.has(other, "SIEGE_WEAPON") or other:isTurret() or other:isCommander() then return end
		if S.spellImmune(other, "heroes-memorial.h7:h7IceArmor") or other:getBonusesValue({ type = "LEVEL_SPELL_IMMUNITY" }) >= 3 then return end      -- Ice Armor is level 3
		if other:hasBonuses({ type = "H7_NO_INCAPACITATE_H7C" }) then return end      -- dwarven Shield Wall: cannot lose its action
		if S.spellImmune(other, "core:iceBolt") and S.spellImmune(other, "core:frostRing") then return end      -- ice creatures (water and ice elementals)
		local pct = math.min(100, math.floor((self.val or 50) * (100 + S.boost(unit)) / 100 + 0.5))
		if server:rngInt(1, 100) <= pct then S.setMark(server, battle, other, "h7IceArmorHit", unit:unitID() + 1, 1) end
	end
end

function Script:onActionFinished(server, battle, unit, other)
	local kind = self.kind
	if kind == "acted" then actedDone(server, battle, unit, other)
	elseif kind == "vamp" then
		vampSettle(server, battle, unit, self.val)
	elseif kind == "ice" then iceSettle(server, battle, unit, other)
	elseif kind == "twin" then
		if unit:isGhost() then return end
		local O = F.original(battle, unit)
		if O == nil then return end
		-- before swapping back, settle the stand-in's life steal and freeze for this hit (event order is not fixed and the stand-in is gone after the swap; settling twice is harmless, the marker is already cleared)
		local v = unit:getBonuses({ type = "BATTLE_EVENT_TRIGGER" }):filter(function(b) return string.match(tostring(b:getSubtype() or ""), "([^:]+)$") == "h7VampirismEvent" end)
		if v:size() > 0 then vampSettle(server, battle, unit, v:getBonus(1):getVal()) end
		iceSettle(server, battle, unit, other)
		if unit:isAlive() and not O:isAlive() then back(server, battle, unit); return end   -- was resurrected after dying
		F.syncHealth(server, battle, unit, O)
		if not same(unit, other) then return end
		if S.markValue(unit, "h7TwinWait") ~= nil then S.clearMark(server, battle, unit, "h7TwinWait"); return end
		back(server, battle, unit)
	elseif kind == "bloom" then bloomAlone(server, battle, unit) end
end

function Script:onRoundStart(server, battle, unit)
	if self.kind == "twin" then
		if not unit:isGhost() then back(server, battle, unit) end
	elseif self.kind == "bloom" then
		bloomRound(server, battle, unit)
		bloomAlone(server, battle, unit)
	end
end

function Script:onDeath(server, battle, unit)
	if self.kind ~= "twin" then return end
	local O = F.original(battle, unit)
	if O ~= nil and O:isAlive() then F.syncHealth(server, battle, unit, O) end
end

return Script
