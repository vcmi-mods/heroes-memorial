local Base = require("spells/spellEffect")
local X = require("heroes-memorial.h7:combat/h7N75EliteLib")
local W = require("heroes-memorial.h7:combat/h7WarfareLib")
local Air = require("heroes-memorial.h7:spells/h7AirLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Heroes 7 memorial, new creatures of the seven factions, batch 2: active skills (uses and the melee restriction are handled by h7AbUse in the same spell).
--- Embalming is in spells/h7N75Embalm. All damage is min-max x count, reduced by school resistance, ignoring attack and defence. kind:
---   smite     Heavenly Smite (Divine Priestess): 4 hexes in a line from the target; afterwards each hit adds val x count damage for turns rounds
---   radiance  Sun Radiance (Shantiri Guard): the target and those around it take val% more magic damage for turns rounds
---   blockade  Caltrops (Anoukis, no target): all level 4-6 enemies; speed -1 for turns rounds, moving costs val x count damage
---   rot       Rotting Strike (Wight): the target and those around it
---   stab      Assassination (Vampire Prince): one enemy at any distance, returns afterwards
---   siphon    Void Siphon (Oblivion Archon, no target): all enemies; allies gain val% life steal for turns rounds
---   venom     Devouring Venom (Abyssal Emissary): the target takes val x count each round until the battle ends
---   bond      Shaman's Bond (Sky Daughter, choose an ally): restores val x count, no resurrection, and gives it Soul Ward
---   storm     Forest Storm (Ancient Emerald Dragon, choose a hex): radius 2; shooters miss 20% of the time for turns rounds
---   strafe    Aerial Assault (Ancient Emerald Dragon): 5 hexes in a line from the target; afterwards val x count damage each round for turns rounds
---   eternal   Eternal Life (Unicorn, no target): restores val x count, can resurrect; allies attuned to the earth restore heal x count each round for turns rounds
---   ram       Ram (Rune Golem): from itself through the target to the edge of the battlefield
---   tempest   Elemental Tempest (Runic Matriarch, choose a hex): two rows of 6 hexes ahead of the chosen hex; flyers cannot move for 1 round
---   gust      Air Manipulation (Runic Matriarch): air damage of one normal attack, pushes the target away

local A, S, P, AB = X.A, X.S, X.Proxy, X.AB
local AIMED = { smite = true, radiance = true, rot = true, stab = true, venom = true, bond = true, storm = true, strafe = true, ram = true, tempest = true, gust = true }
local GROUND = { storm = true, tempest = true }      -- an empty hex may be chosen
local CURSOR = { bond = "combatHeal", stab = "kadCursorDive", venom = "kadCursorCurse", gust = "combatTeleport", ram = "kadCursorRay", smite = "kadCursorRay", strafe = "kadCursorRay" }
local SCHOOL = { smite = "light", radiance = "light", blockade = "prime", rot = "dark", stab = "dark", siphon = "dark", storm = "air", strafe = "earth", ram = "earth", tempest = "air", gust = "air" }
local LINE = { smite = 4, strafe = 5 }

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
local function nearest(c, hex)
	local hs, best, bd = c:getHexes(), nil, 1000
	for i = 1, hs:size() do
		local d = A.hexDistance(hs:at(i), hex)
		if d < bd then best, bd = hs:at(i), d end
	end
	return best, bd
end

--- Hexes covered by the skill (without "target and those around it", which counts by unit)
function Script:hexes(battle, c, hex)
	local k, all, out = self.kind, A.hexTable(battle), {}
	if k == "storm" then
		for _, h in pairs(all) do if A.hexDistance(h, hex) <= (self.radius or 2) then out[#out + 1] = h end end
	elseif k == "tempest" then
		local step = c:getSide() == ENUM.BattleSide.attacker and 1 or -1
		local y0 = hex:getY()
		local y1 = y0 < 10 and y0 + 1 or y0 - 1
		for _, y in ipairs({ y0, y1 }) do
			for i = 0, 5 do
				local x = hex:getX() + step * i
				local h = x >= 1 and x <= 15 and all[x + y * 17] or nil
				if h ~= nil then out[#out + 1] = h end
			end
		end
	elseif LINE[k] or k == "ram" then
		local from, n = nearest(c, hex)
		if n <= 0 then return { hex } end
		local first, last = n, n + (LINE[k] or 0) - 1
		if k == "ram" then first, last = 1, 20 end
		for i = first, last do
			local idx = A.lineIndex(from, hex, i)
			if idx == nil or all[idx] == nil then break end
			out[#out + 1] = all[idx]
		end
	else out[1] = hex end
	return out
end

local function level(u)
	local ok, v = pcall(function() return u:creatureLevel() end)
	return ok and v or 0
end
local function friend(c, u) return u ~= nil and u:isAlive() and not u:isGhost() and not u:isTurret() and u:getSide() == c:getSide() and not X.has(u, "SIEGE_WEAPON") end
local function hurt(u) return u:getFirstHPleft() < u:getMaxHealth() end

function Script:canAim(battle, c, u)
	if u == nil then return false end
	if self.kind == "bond" then return friend(c, u) and (W.healable(u, true) and hurt(u) or not X.has(u, "H7_N75_SOULWARD_H7C")) end
	if not S.canHit(battle, c, u) then return false end
	if self.kind == "venom" then return not X.has(u, "H7_N75_VENOM_H7C") and not X.negImmune(u) and not S.schoolImmune(u, "dark") end
	return true
end

function Script:victims(battle, c, hex)
	local k = self.kind
	if k == "blockade" then return X.enemies(battle, c, function(o) return level(o) >= 4 and level(o) <= 6 end) end
	if k == "siphon" then return X.enemies(battle, c) end
	if k == "eternal" then return X.allies(battle, c, function(o) return o:unitID() ~= c:unitID() and X.earthly(o) and W.healable(o, true) end) end
	if hex == nil then return {} end
	if not GROUND[k] then
		local t = battle:getUnitByPos(hex, true)
		if not self:canAim(battle, c, t) then return {} end
		if k == "radiance" or k == "rot" then
			local out = { t }
			for _, u in ipairs(S.adjacentUnits(battle, t, function(o) return S.canHit(battle, c, o) end)) do out[#out + 1] = u end
			return out
		end
		if not LINE[k] and k ~= "ram" then return { t } end
	end
	local out, seen = {}, {}
	for _, h in ipairs(self:hexes(battle, c, hex)) do
		local u = battle:getUnitByPos(h, true)
		if u ~= nil and not seen[u:unitID()] then
			seen[u:unitID()] = true
			if S.canHit(battle, c, u) then out[#out + 1] = u end
		end
	end
	return out
end

function Script:applicableGeneral(mechanics, problem)
	local battle, c = mechanics:getBattle(), caster(mechanics)
	local ok = c ~= nil
	if ok then
		if self.kind == "bond" then ok = #X.allies(battle, c, function(o) return self:canAim(battle, c, o) end) > 0
		elseif AIMED[self.kind] then ok = #X.enemies(battle, c, function(o) return self:canAim(battle, c, o) end) > 0
		elseif self.kind == "eternal" then ok = c:getAvailableHealth() < c:getTotalHealth() or #self:victims(battle, c) > 0
		else ok = #self:victims(battle, c) > 0 end
	end
	if not ok then problem:addStandard(mechanics, ENUM.SpellCastProblem.noAppropriateTarget) end
	return ok
end

function Script:applicableTarget(mechanics, problem, target)
	if not AIMED[self.kind] then return true end
	local battle, c, hex = mechanics:getBattle(), caster(mechanics), aimHex(target)
	if c == nil or hex == nil then return false end
	return #self:victims(battle, c, hex) > 0
end

function Script:transformTarget(mechanics, aimPoint, spellTarget)
	if not AIMED[self.kind] then return spellTarget end
	local hex, c = aimHex(spellTarget) or aimHex(aimPoint), caster(mechanics)
	if hex == nil or c == nil then return {} end
	local out = { { hex = hex } }      -- the first item keeps the chosen hex, apply needs it
	for _, u in ipairs(self:victims(mechanics:getBattle(), c, hex)) do out[#out + 1] = { unit = u, hex = u:getPosition() } end
	return out
end

function Script:adjustAffectedHexes(mechanics, hexes, spellTarget)
	local hex, c = aimHex(spellTarget), caster(mechanics)
	if not AIMED[self.kind] or hex == nil or c == nil then return hexes end
	local battle = mechanics:getBattle()
	if self.kind == "radiance" or self.kind == "rot" then
		local t = battle:getUnitByPos(hex, true)
		if t == nil then return hexes end
		local mine, around = t:getHexes(), t:getSurroundingHexes()
		for i = 1, mine:size() do hexes:insert(mine:at(i)) end
		for i = 1, around:size() do hexes:insert(around:at(i)) end
		return hexes
	end
	for _, h in ipairs(self:hexes(battle, c, hex)) do hexes:insert(h) end
	return hexes
end

--- School resistance already included; server = nil takes the average
function Script:amount(server, c, u)
	local k = self.kind
	if k == "gust" then return X.ownDamage(server, c, u, "air", true) end
	return X.schoolDamage(u, X.dice(server, c:getCount(), self.min or 0, self.max or self.min or 0), SCHOOL[k])
end

--- AI trial run: slow, poison and other effects without a direct number count as a small part of the target's health
local function worth(server, battle, u, turns, severity) P.damage(server, battle, u, u:getAvailableHealth() * P.controlRatio(turns, severity)) end
local function credit(server, battle, c, hp)
	local best = nil
	for _, u in ipairs(X.enemies(battle, c)) do if best == nil or u:getAvailableHealth() > best:getAvailableHealth() then best = u end end
	if best ~= nil then P.damage(server, battle, best, math.min(best:getAvailableHealth() / 2, hp)) end
end

local FX = { smite = "h7N75Smite", radiance = "h7N75Radiance", blockade = "h7N75Block", rot = "h7N75Rot", siphon = "h7N75Siphon", storm = "h7N75Storm", strafe = "h7N75Strafe", ram = "h7N75Ram", tempest = "h7N75Tempest", gust = "h7N75Gust" }
local LOGN = { smite = 32, radiance = 34, blockade = 35, rot = 37, storm = 46, strafe = 48, ram = 51, tempest = 52, gust = 53 }

--- State left after a hit; u must still be alive and not immune to harmful effects
local AFTER = {}
AFTER.smite = function(self, server, battle, c, u, trial)
	if trial then worth(server, battle, u, 2, 0.1) return end
	X.drop(server, battle, u, "h7N75Smitten", { "H7_N75_SMITTEN_H7C" })
	X.add(server, battle, u, X.bySpell({ type = "H7_N75_SMITTEN_H7C", val = (self.val or 5) * c:getCount() }, "h7AbN75Smite"), "h7N75Smitten", self.turns or 3)
	X.hook(server, battle, u, "smitten", c:unitID(), self.turns or 3)
end
AFTER.radiance = function(self, server, battle, c, u, trial)
	if trial then worth(server, battle, u, 2, 0.1) return end
	X.drop(server, battle, u, "h7N75Radiant", { "SPELL_DAMAGE_REDUCTION", "H7_N75_RADIANT_H7C" })
	X.add(server, battle, u, X.bySpell({ type = "SPELL_DAMAGE_REDUCTION", subtype = "spellSchool.any", val = -(self.val or 50), hidden = true }, "h7AbN75Radiance"), "h7N75Radiant", self.turns or 3)
	X.add(server, battle, u, X.bySpell({ type = "H7_N75_RADIANT_H7C", val = self.val or 50 }, "h7AbN75Radiance"), "h7N75Radiant", self.turns or 3)
end
AFTER.blockade = function(self, server, battle, c, u, trial)
	if trial then worth(server, battle, u, 2, 0.1) return end
	X.drop(server, battle, u, "h7N75Caltrop", { "H7_N75_CALTROP_H7C" })
	X.slow(server, battle, u, 1, "h7N75Caltrop", self.turns or 3, "h7AbN75Blockade")
	X.add(server, battle, u, X.bySpell({ type = "H7_N75_CALTROP_H7C", val = (self.val or 9) * c:getCount() }, "h7AbN75Blockade"), "h7N75Caltrop", self.turns or 3)
	X.hook(server, battle, u, "caltrop", c:unitID(), self.turns or 3)
end
AFTER.storm = function(self, server, battle, c, u, trial)
	if not u:isShooter() then return end
	if trial then worth(server, battle, u, 3, 0.2) return end
	X.drop(server, battle, u, "h7N75Stormy", { "H7_N75_STORMY_H7C" })
	X.add(server, battle, u, X.bySpell({ type = "H7_N75_STORMY_H7C", val = 20 }, "h7AbN75Storm"), "h7N75Stormy", self.turns or 3)
	X.hook(server, battle, u, "stormy", c:unitID(), self.turns or 3)
end
AFTER.strafe = function(self, server, battle, c, u, trial)
	if S.schoolImmune(u, "earth") then return end
	if trial then P.damage(server, battle, u, A.schoolDamage(u, (self.val or 8) * c:getCount() * 2, "earth")) return end
	X.dot(server, battle, c, u, "scorch", (self.val or 8) * c:getCount(), self.turns or 3, "h7AbN75Strafe")
end
AFTER.tempest = function(self, server, battle, c, u, trial)
	if not X.has(u, "FLYING") then return end
	if trial then worth(server, battle, u, 1, 0.5) return end
	X.drop(server, battle, u, "h7N75Grounded", { "BIND_EFFECT", "H7_N75_GROUNDED_H7C" })
	local n = S.turnsFor(u, 1)
	X.add(server, battle, u, X.bySpell({ type = "BIND_EFFECT", val = 0, hidden = true }, "h7AbN75Tempest"), "h7N75Grounded", n)
	X.add(server, battle, u, X.bySpell({ type = "H7_N75_GROUNDED_H7C", val = 1 }, "h7AbN75Tempest"), "h7N75Grounded", n)
end

--- Push: attackers to the right, defenders to the left, straight first, then diagonal (same path as Gust)
local function shove(battle, c, u)
	if Air.immovable(u) or X.has(u, "BIND_EFFECT") or X.has(u, "H7_ENTANGLED_H7C") then return nil end
	local right = c:getSide() == ENUM.BattleSide.attacker
	local best, n = nil, 0
	for _, d in ipairs(right and { { "copyToEast", 4 }, { "copyToNorthEast", 3 }, { "copyToSouthEast", 3 } } or { { "copyToWest", 4 }, { "copyToNorthWest", 3 }, { "copyToSouthWest", 3 } }) do
		local h, k = Air.slide(battle, u, d[1], d[2])
		if k > n then best, n = h, k end
	end
	return best
end

local K = {}

K.stab = function(self, server, battle, c, list, trial)
	local u = list[1]
	local v = self:amount(not trial and server or nil, c, u)
	if trial then P.damage(server, battle, u, v) return end
	local home, near = c:getPosition(), A.unitDistance(c, u) > 1 and AB.freeHexNextTo(battle, c, u, c:getPosition()) or nil
	local bound = X.has(c, "BIND_EFFECT") or X.has(c, "H7_ENTANGLED_H7C")
	if near ~= nil and not bound then
		server:moveUnit(battle, c, near, true)
		X.touch(server); X.flush(server, battle)
	end
	X.strike(server, battle, c, u, v, "dark", "h7N75Stab", 38, nil, true)
	if near ~= nil and not bound then
		X.touch(server); X.flush(server, battle)
		server:moveUnit(battle, c, home, true)
		X.touch(server)
	end
end

K.siphon = function(self, server, battle, c, list, trial)
	local total, pals = 0, X.allies(battle, c, function(o) return not X.construct(o) or o:unitID() == c:unitID() end)
	X.anim(server, battle, list, FX.siphon)
	for _, u in ipairs(list) do total = total + X.strike(server, battle, c, u, self:amount(not trial and server or nil, c, u), nil, nil, nil, nil, true) end
	if trial then credit(server, battle, c, P.attackEstimate(c, list[1], 25 * #pals, false)) return end
	for _, u in ipairs(pals) do
		X.drop(server, battle, u, "h7N75Siphon", { "BATTLE_EVENT_TRIGGER", "H7_N75_SIPHON_H7C" })
		X.add(server, battle, u, X.bySpell({ type = "BATTLE_EVENT_TRIGGER", subtype = "lifeDrain", val = self.val or 30, hidden = true }, "h7AbN75Siphon"), "h7N75Siphon", self.turns or 3)
		X.add(server, battle, u, X.bySpell({ type = "H7_N75_SIPHON_H7C", val = self.val or 30 }, "h7AbN75Siphon"), "h7N75Siphon", self.turns or 3)
	end
	if total > 0 then X.log(server, battle, 39, { X.name(c) }, { total }) end
end

K.venom = function(self, server, battle, c, list, trial)
	local u, v = list[1], (self.val or 5) * c:getCount()
	if trial then P.damage(server, battle, u, A.schoolDamage(u, v * 5, "dark")) return end
	X.dot(server, battle, c, u, "venom", v, nil, "h7AbN75Venom")
	X.anim(server, battle, { u }, "h7N75Venom")
	X.log(server, battle, 40, { X.name(c), X.name(u) }, { v })
end

K.bond = function(self, server, battle, c, list, trial)
	local u, got = list[1], 0
	if trial then
		if W.healable(u, true) then W.heal(server, battle, u, (self.val or 14) * c:getCount()) end
		credit(server, battle, c, P.threat(battle, u) * 0.3)
		return
	end
	if W.healable(u, true) then got = W.heal(server, battle, u, (self.val or 14) * c:getCount()) end
	X.anim(server, battle, { u }, "h7N75Bond")
	if got > 0 then X.log(server, battle, 45, { X.name(c), X.name(u) }, { got }) end
	X.soulWard(server, battle, u, u:unitID() == c:unitID(), "h7AbN75Bond")
end

K.eternal = function(self, server, battle, c, list, trial)
	local amount, lv = AB.reviveHeal(c, (self.val or 5) * c:getCount())
	local got = 0
	if amount > 0 and c:getAvailableHealth() < c:getTotalHealth() then got = server:healUnit(battle, c, amount, lv, ENUM.HealPower.permanent) or 0 end
	local v = (self.heal or 14) * c:getCount()
	if trial then
		for _, u in ipairs(list) do if hurt(u) then W.heal(server, battle, u, v) end end
		return
	end
	for _, u in ipairs(list) do
		X.dot(server, battle, c, u, "regen", v, self.turns or 2, "h7AbN75Eternal")
	end
	list[#list + 1] = c
	X.anim(server, battle, list, "h7N75Eternal")
	if got > 0 then X.log(server, battle, 49, { X.name(c) }, { got }) end
end

function Script:apply(mechanics, server, target)
	local battle, c = mechanics:getBattle(), caster(mechanics)
	if c == nil then return end
	local k, trial, hex = self.kind, P.trial(server), aimHex(target)
	local list = self:victims(battle, c, hex)
	if #list == 0 and k ~= "eternal" then return end
	if K[k] then K[k](self, server, battle, c, list, trial)
	else
		X.anim(server, battle, list, FX[k])
		for _, u in ipairs(list) do
			X.strike(server, battle, c, u, self:amount(not trial and server or nil, c, u), nil, nil, LOGN[k], nil, true)
			if AFTER[k] and u:isAlive() and not X.negImmune(u) and not X.schoolWard(u, SCHOOL[k]) then AFTER[k](self, server, battle, c, u, trial) end
			if k == "gust" and u:isAlive() and not X.schoolWard(u, "air") then
				local to = shove(battle, c, u)
				if to ~= nil then
					if trial then if u:isMeleeAttacker() then worth(server, battle, u, 1, 0.3) end
					else X.touch(server); X.flush(server, battle); server:moveUnit(battle, u, to, true); X.touch(server) end
				end
			end
		end
	end
	X.refresh(server, battle)
end

function Script:getHealthChange(mechanics, spellTarget)
	local ok, r = pcall(function()
		local battle, c, k = mechanics:getBattle(), caster(mechanics), self.kind
		if c == nil or k == "venom" then return nil end
		local list, hp, dead = self:victims(battle, c, aimHex(spellTarget)), 0, 0
		if k == "bond" then
			local u = list[1]
			if u == nil or not W.healable(u, true) then return nil end
			return { hpDelta = math.min((self.val or 14) * c:getCount(), u:getMaxHealth() - u:getFirstHPleft()), unitsDelta = 0 }
		end
		if k == "eternal" then
			local h, d = c:copy():heal((self.val or 5) * c:getCount(), X.sealed(c) and ENUM.HealLevel.heal or ENUM.HealLevel.resurrect, ENUM.HealPower.permanent)
			return { hpDelta = h or 0, unitsDelta = d or 0, unitType = c:getCreature() }
		end
		for _, u in ipairs(list) do
			local h, d = X.estimate(u, self:amount(nil, c, u))
			hp, dead = hp + h, dead + d
		end
		return { hpDelta = -hp, unitsDelta = -dead }
	end)
	return ok and r or { hpDelta = 0, unitsDelta = 0 }
end

function Script:describeTargetStep(mechanics, partialTarget, hoveredHex)
	if not AIMED[self.kind] or #partialTarget ~= 0 or hoveredHex == nil or not hoveredHex:isValid() then return nil end
	local cursor = CURSOR[self.kind] or "castSpell"
	local u = mechanics:getBattle():getUnitByPos(hoveredHex, true)
	local name = mechanics:getSpell():getNameTextID()
	if u == nil then
		return { cursor = cursor, text = { append = { "core.genrltxt.26" }, replaceStrings = { name } }, blockedText = { append = { "core.genrltxt.23" } }, healthGainTextID = "vcmi.battleWindow.healValuePreview" }
	end
	return { cursor = cursor, text = { append = { "core.genrltxt.27" }, replaceStrings = { name, X.name(u) } },
		blockedText = { append = { "core.genrltxt.23" } }, healthGainTextID = "vcmi.battleWindow.healValuePreview" }
end

return Script
