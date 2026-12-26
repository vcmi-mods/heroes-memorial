local Base = require("spells/unitEffect")
local Lib = require("heroes-memorial:spells/h5SpellLib")
local BattleLog = require("battleLog")
local Air = require("heroes-memorial.h7:spells/h7AirLib")
local AB = require("heroes-memorial.h7:spells/h7abLib")
local X = require("heroes-memorial.h7:combat/h7InfLib")
local Earth = require("heroes-memorial.h7:combat/h7EarthLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Guild spells new in 7.5: the parts the engine cannot express, kind (arrays of four: none / basic / advanced / expert):
---   breeze   Healing Breeze: a friendly stack (living creatures, alive) regains base + per x Power, can resurrect; then it is pushed `push` hexes towards the enemy
---   animate  Animate Corpse: a friendly undead stack (alive or dead) regains base + per x Power, can resurrect
---   noheal   Healing Freeze, Infection: healing received by the target is cut by pct% for `turns` turns; living = true: constructs are not affected
---   lance    Ice Spear: a line of 3 hexes (piercing away from the caster), friend and foe take base + per x Power; enemies are frozen with chance%:
---            they lose 1 action and take +30% damage, which thaws them at once; afterwards they cannot be frozen again for 2 rounds

local S = X.S

local function tier(t, lvl, default)
	if type(t) ~= "table" then return t or default end
	return t[lvl + 1] or t[#t] or default
end

function Script:amount(mechanics, unit)
	local raw = Lib.value(self.base, self.per, Lib.level(mechanics), Lib.power(mechanics))
	if self.kind == "lance" then return Lib.adjust(mechanics, unit, raw * Lib.casterDamageFactor(mechanics)) end
	return mechanics:applySpellBonus(math.floor(raw), unit)
end

local function buried(battle, unit)
	local hexes = unit:getHexes()
	for i = 1, hexes:size() do
		local hex = hexes:at(i)
		local o = battle:getUnitByPos(hex, true)
		if o ~= nil and o:unitID() ~= unit:unitID() then return true end
		if #battle:getObstaclesOnPos(hex, true) > 0 then return true end
	end
	return false
end

function Script:isValidTarget(mechanics, unit)
	if self.kind == "breeze" or self.kind == "animate" then
		if unit:getSide() ~= mechanics:getCasterSide() or unit:isGhost() or unit:isTurret() or Lib.has(unit, "SIEGE_WEAPON") then return false end
		if self.kind == "breeze" then return unit:isAlive() and X.living(unit) end
		if not Lib.has(unit, "UNDEAD") or not unit:isValidTarget(true) or unit:getAvailableHealth() >= unit:getTotalHealth() then return false end
		return not unit:isDead() or not buried(mechanics:getBattle(), unit)
	end
	if not unit:isValidTarget(false) then return false end
	if self.kind == "noheal" and self.living and X.construct(unit) then return false end
	return true
end

function Script:isReceptive(mechanics, unit)
	if self.kind == "breeze" or self.kind == "animate" then return not unit:hasAbsoluteImmunity(mechanics:getSpell()) end
	if self.kind == "noheal" and (self.pct or 100) < 100 and Earth.primeImmune(unit) then return false end      -- Infection originally belongs to Prime Magic
	if self.kind == "noheal" and (X.negImmune(unit) or S.schoolImmune(unit, (self.pct or 100) >= 100 and "water" or "earth")) then return false end
	if self.kind == "lance" and unit:isInvincible() then return false end      -- The spell is "indifferent", and the engine only checks invincibility for negative spells
	return Base.isReceptive(self, mechanics, unit)
end

--- Hexes of the Ice Spear: the target hex and two hexes behind it
local function line(mechanics, hex)
	local out, h, west = {}, hex, mechanics:getCasterSide() == ENUM.BattleSide.defender
	for _ = 1, 3 do
		if h == nil or not h:isValid() or h:getY() ~= hex:getY() then break end
		out[#out + 1] = h
		if west then h = h:copyToWest() else h = h:copyToEast() end
	end
	return out
end

local function aim(a, b)
	for _, t in ipairs({ a or {}, b or {} }) do
		local d = t[1]
		if d and d.hex and d.hex:isValid() then return d.hex end
		if d and d.unit then return d.unit:getPosition() end
	end
	return nil
end

--- Animate Corpse: getUnitsIf may not return corpses (see h7AbRestore), so they are looked up hex by hex with getUnitByPos(hex, false)
function Script:applicableGeneral(mechanics, problem)
	if self.kind == "animate" then
		for _, h in pairs(X.A.hexTable(mechanics:getBattle())) do
			local u = mechanics:getBattle():getUnitByPos(h, false)
			if u ~= nil and self:isValidTarget(mechanics, u) and self:isReceptive(mechanics, u) then return true end
		end
	end
	return Base.applicableGeneral(self, mechanics, problem)
end

function Script:transformTarget(mechanics, aimPoint, spellTarget)
	if self.kind == "animate" then
		local d = (spellTarget and spellTarget[1]) or (aimPoint and aimPoint[1])
		if d == nil then return {} end
		local u = d.unit
		if u == nil and d.hex ~= nil and d.hex:isValid() then
			u = mechanics:getBattle():getUnitByPos(d.hex, true) or mechanics:getBattle():getUnitByPos(d.hex, false)
		end
		if u == nil or not self:isValidTarget(mechanics, u) then return {} end
		return { { unit = u, hex = u:getPosition() } }
	end
	if self.kind ~= "lance" then return Base.transformTarget(self, mechanics, aimPoint, spellTarget) end
	local hex = aim(aimPoint, spellTarget)
	if hex == nil then return {} end
	local list = {}
	for _, h in ipairs(line(mechanics, hex)) do list[#list + 1] = { hex = h } end
	return self:transformByRange(mechanics, aimPoint, list)
end

function Script:adjustAffectedHexes(mechanics, hexes, spellTarget)
	if self.kind ~= "lance" then return Base.adjustAffectedHexes(self, mechanics, hexes, spellTarget) end
	local hex = aim(spellTarget)
	if hex ~= nil then for _, h in ipairs(line(mechanics, hex)) do hexes:insert(h) end end
	return hexes
end

local function raisedLog(server, battle, unit, raised)
	if (raised or 0) <= 0 or not server:describeChanges() then return end
	server:appendLog(battle, { append = { raised == 1 and "core.genrltxt.117" or "core.genrltxt.116" },
		replaceStrings = { unit:getCreature():getNameTextID(raised) }, replaceNumbers = { raised } })
end

--- Freezing: as h7StatusLib.incapacitate (ends when hit, then immune for 2 rounds), plus +30% damage taken
local function freeze(server, battle, t)
	if S.schoolImmune(t, "water") or X.negImmune(t) then return end
	if not S.incapacitate(server, battle, t, t, { fragile = true, showType = "H7_INF_FROZEN_H7C", anim = "h7/fx/swIceStrikeImpact", sound = "", logN = 7 }) then return end
	local D = ENUM.BonusDuration
	server:addUnitBonus(battle, t, { type = "GENERAL_DAMAGE_REDUCTION", subtype = "damageTypeAll", val = -30, hidden = true, stacking = "h7InfFrozen",
		duration = D.nTurns + D.untilBeingAttacked + D.untilTakingIndirectDamage, turns = S.turnsFor(t, 1), sourceType = ENUM.BonusSource.other, sourceID = X.src(t) }, false)
end

function Script:apply(mechanics, server, target)
	local battle, lvl, trial = mechanics:getBattle(), Lib.level(mechanics), X.Proxy.trial(server)
	local side = mechanics:getCasterSide()
	for _, dest in ipairs(target) do
		local u = dest.unit
		if u == nil then
		elseif self.kind == "breeze" or self.kind == "animate" then
			local amount, level = AB.reviveHeal(u, self:amount(mechanics, u))
			if amount > 0 then
				local _, raised = server:healUnit(battle, u, amount, level, ENUM.HealPower.permanent)
				raisedLog(server, battle, u, raised)
			end
			if self.kind == "breeze" and not trial and u:isAlive() and not Air.immovable(u) then
				local dir = side == ENUM.BattleSide.attacker and "copyToEast" or "copyToWest"
				local pos, n = Air.slide(battle, u, dir, tier(self.push, lvl, 1))
				if n > 0 then
					X.anim(server, battle, { u }, dir == "copyToEast" and "h7aGustR" or "h7aGustL")
					server:moveUnit(battle, u, pos, true)
				end
			end
		elseif self.kind == "noheal" then
			if u:isAlive() then
				local pct, turns = self.pct or 100, tier(self.turns, lvl, 2)
				if trial then X.Proxy.damage(server, battle, u, u:getAvailableHealth() * 0.03)
				else
					X.noHeal(server, battle, u, pct, turns, pct >= 100 and "h7InfNoHeal" or "h7InfInfect", { id = mechanics:getSpell():getJsonKey(), level = lvl })
					X.log(server, battle, pct >= 100 and 25 or 24, { X.name(u) }, { turns })
				end
			end
		elseif self.kind == "lance" and u:isAlive() then
			local dmg, killed = server:damageUnit(battle, u, self:amount(mechanics, u))
			if server:describeChanges() and dmg > 0 then BattleLog.spellDamage(server, battle, mechanics:getSpell(), u, dmg, killed) end
			local pct = tier(self.chance, lvl, 30)
			if u:isAlive() and u:getSide() ~= side then
				if trial then X.Proxy.damage(server, battle, u, u:getAvailableHealth() * pct / 100 * X.Proxy.controlRatio(1, 0.8))
				elseif server:rngInt(1, 100) <= pct then freeze(server, battle, u) end
			end
		end
	end
	X.refresh(server, battle)
end

function Script:getHealthChange(mechanics, spellTarget)
	local ok, r = pcall(function()
		if self.kind == "noheal" then return nil end
		local hp, n, kind = 0, 0, nil
		for _, dest in ipairs(spellTarget or {}) do
			local u = dest.unit
			if u and self:isValidTarget(mechanics, u) and self:isReceptive(mechanics, u) then
				local copy = u:copy()
				if self.kind == "lance" then
					local h0, c0 = copy:getAvailableHealth(), copy:getCount()
					copy:damage(self:amount(mechanics, u))
					hp, n = hp - (h0 - copy:getAvailableHealth()), n - (c0 - copy:getCount())
				else
					local amount, level = AB.reviveHeal(u, self:amount(mechanics, u))
					if amount > 0 then
						local h, up = copy:heal(math.floor(amount), level, ENUM.HealPower.permanent)
						hp, n, kind = hp + (h or 0), n + (up or 0), u:getCreature()
					end
				end
			end
		end
		return { hpDelta = hp, unitsDelta = n, unitType = kind }
	end)
	return ok and r or { hpDelta = 0, unitsDelta = 0 }
end

--- Hover cursor: combatHeal for healing and resurrection, the ray for the Ice Spear (as h7AbRestore, h7SunBurst); otherwise the engine default
local function healStep(mechanics, partialTarget, hoveredHex)
	local CURSORS = { [1] = "combatHeal" } -- Step number -> cursor
	local AIM = { ["*"] = "creature" } -- Target type of the first step (targetType of the spell)
	if hoveredHex == nil or not hoveredHex:isValid() or mechanics:isMassive() then return nil end
	local step = #partialTarget + 1
	local cursor = CURSORS[step]
	if cursor == nil then return nil end
	local spell = mechanics:getSpell()
	if step ~= 1 then return nil end
	local aim = AIM[spell:getJsonKey()] or AIM["*"]
	if aim ~= "creature" and aim ~= "location" then return nil end
	local spellName = spell:getNameTextID()
	if aim == "creature" then
		local battle = mechanics:getBattle()
		local unit = battle:getUnitByPos(hoveredHex, true) or battle:getUnitByPos(hoveredHex, false)
		local names = { spellName }
		if unit ~= nil then table.insert(names, unit:getCreature():getNameTextID(unit:getCount())) end
		return {
			cursor = cursor,
			text = { append = { "core.genrltxt.27" }, replaceStrings = names }, -- Cast %s on %s
			blockedText = { append = { "core.genrltxt.23" } },                  -- Select a spell target
			healthGainTextID = "vcmi.battleWindow.healValuePreview"
		}
	end
	return {
		cursor = cursor,
		text = { append = { "core.genrltxt.26" }, replaceStrings = { spellName } }, -- Cast %s
		healthGainTextID = "vcmi.battleWindow.healValuePreview"
	}
end

local function rayStep(mechanics, partialTarget, hoveredHex)
	local CURSORS = { [1] = "kadCursorRay" } -- Step number -> cursor
	local AIM = { ["*"] = "location" } -- Target type of the first step (targetType of the spell)
	if hoveredHex == nil or not hoveredHex:isValid() or mechanics:isMassive() then return nil end
	local step = #partialTarget + 1
	local cursor = CURSORS[step]
	if cursor == nil then return nil end
	local spell = mechanics:getSpell()
	if step ~= 1 then return nil end
	local aim = AIM[spell:getJsonKey()] or AIM["*"]
	if aim ~= "creature" and aim ~= "location" then return nil end
	local spellName = spell:getNameTextID()
	if aim == "creature" then
		local battle = mechanics:getBattle()
		local unit = battle:getUnitByPos(hoveredHex, true) or battle:getUnitByPos(hoveredHex, false)
		local names = { spellName }
		if unit ~= nil then table.insert(names, unit:getCreature():getNameTextID(unit:getCount())) end
		return {
			cursor = cursor,
			text = { append = { "core.genrltxt.27" }, replaceStrings = names }, -- Cast %s on %s
			blockedText = { append = { "core.genrltxt.23" } },                  -- Select a spell target
			healthGainTextID = "vcmi.battleWindow.healValuePreview"
		}
	end
	return {
		cursor = cursor,
		text = { append = { "core.genrltxt.26" }, replaceStrings = { spellName } }, -- Cast %s
		healthGainTextID = "vcmi.battleWindow.healValuePreview"
	}
end

function Script:describeTargetStep(mechanics, partialTarget, hoveredHex)
	if self.kind == "breeze" or self.kind == "animate" then return healStep(mechanics, partialTarget, hoveredHex) end
	if self.kind == "lance" then return rayStep(mechanics, partialTarget, hoveredHex) end
	return nil
end

return Script
