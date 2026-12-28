local Base = require("spells/spellEffect")
local X = require("heroes-memorial.h7:combat/h7N75EliteLib")
local W = require("heroes-memorial.h7:combat/h7WarfareLib")
local Air = require("heroes-memorial.h7:spells/h7AirLib")
local Sea = require("heroes-memorial.h7:spells/h7SWLib")
local AI = require("heroes-memorial.h7:spells/h7AiTrial")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Heroes 7 memorial, mercenary camp neutrals (7.5): active skills (uses are handled by h7AbUse in the same spell), kind:
---   guard     Dark Guard (Black Knight): own health +max%, takes val% of the attack damage dealt to all allies, turns rounds
---   rekindle  Fiery Rebirth (golem champion): morale +1 for all allies and val x count restored at the start of each round, turns rounds
---   rose      Climbing Roses (Golden Shantiri Titan, choose an enemy): takes min x count earth damage, defence -val% and speed -2 for turns rounds
---   weaken    Shantiri Weakening (Golden Shantiri Titan, choose an enemy): takes min x count prime damage and its attacks deal no damage for turns rounds
---   fortune   Leprechaun's Fortune (Leprechaun): luck +val for all allies, turns rounds
---   revenge   Forest's Vengeance (Sylvan Queen, choose an enemy): the target and those around it take min-max x count earth damage, attack and defence -val for turns rounds
---   wither    Withering Forest (forest speaker, choose an enemy): damage -val% for turns rounds
---   tsunami   Tsunami (Sea Amazon): all enemies take min-max x count water damage and are pushed up to 2 hexes
---   immolate  Immolation (Juggernaut line): surrounding enemies each take min x count fire damage
---   offering  Healing Sacrifice (Juggernaut line): sacrifices the whole stack, adjacent allies each restore val x count, can resurrect
---   judgment  Divine Judgment (Paladin): all allies restore min-max x count, can resurrect; does not end the turn
---   absorb    Absorb (Moloch, choose an ally): it loses val% of its current health and Moloch restores heal x count, can resurrect
---   fatal     Fatal Strike (Moloch): prepares, the next melee attack this round deals val x count fire damage instead (settled in combat/h7N75Merc); does not end the turn

local A, S, P, AB = X.A, X.S, X.Proxy, X.AB
local FOE = { rose = true, weaken = true, revenge = true, wither = true }
local AIMED = { rose = true, weaken = true, revenge = true, wither = true, absorb = true }
local SCHOOL = { rose = "earth", weaken = "prime", revenge = "earth", wither = "earth", tsunami = "water", immolate = "fire" }
local CURSOR = { wither = "kadCursorCurse", weaken = "kadCursorCurse" }
local ID = { guard = "h7AbN75Guard", rekindle = "h7AbN75Rekindle", rose = "h7AbN75Rose", weaken = "h7AbN75Weaken", fortune = "h7AbN75Fortune", revenge = "h7AbN75Revenge", wither = "h7AbN75Wither" }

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
local function lively(o) return W.healable(o, false) end
--- How much health can be restored: with the Ring of Oblivion only what the top creature lacks
local function lack(u)
	if X.sealed(u) then return math.max(0, u:getMaxHealth() - u:getFirstHPleft()) end
	return math.max(0, u:getTotalHealth() - u:getAvailableHealth())
end
--- AI trial run: what restoring v health is worth (value units)
local function healWorth(u, v) return P.value(u) * math.min(v, lack(u)) / u:getMaxHealth() end
--- AI trial run: the most a direct attack is worth this round
local function hitWorth(battle, c)
	local best = 0
	for _, e in ipairs(X.enemies(battle, c)) do if AI.reach(c, e) then best = math.max(best, AI.val(e, AI.est(c, e, 100, false))) end end
	return best
end

function Script:canAim(battle, c, u)
	if u == nil then return false end
	if self.kind == "absorb" then
		return u:unitID() ~= c:unitID() and u:isAlive() and not u:isGhost() and not u:isTurret() and u:getSide() == c:getSide() and X.realUnit(u) and not u:isInvincible()
	end
	if not S.canHit(battle, c, u) then return false end
	if self.kind == "wither" then return not X.negImmune(u) and not S.schoolImmune(u, "earth") and not X.has(u, "H7_N75_WITHER_H7C") end
	return true
end

function Script:victims(battle, c, hex)
	local k, me = self.kind, c:unitID()
	if k == "guard" then return X.allies(battle, c, function(o) return o:unitID() ~= me and not X.has(o, "H7_N75_PROTECT_H7C") and X.shielderOf(battle, o) == nil end) end
	if k == "rekindle" then return X.allies(battle, c, function(o) return not X.has(o, "H7_N75_REKINDLE_H7C") end) end
	if k == "fortune" then return X.allies(battle, c, function(o) return not X.has(o, "H7_N75_FORTUNE_H7C") end) end
	if k == "tsunami" then return X.enemies(battle, c) end
	if k == "immolate" then return S.adjacentUnits(battle, c, function(o) return S.canHit(battle, c, o) end) end
	if k == "offering" then return S.adjacentUnits(battle, c, function(o) return o:getSide() == c:getSide() and lively(o) and lack(o) > 0 end) end
	if k == "judgment" then return X.allies(battle, c, function(o) return lively(o) and lack(o) > 0 end) end
	if k == "fatal" then return X.enemies(battle, c) end
	local t = hex and battle:getUnitByPos(hex, true)
	if not self:canAim(battle, c, t) then return {} end
	local out = { t }
	if k == "revenge" then for _, u in ipairs(S.adjacentUnits(battle, t, function(o) return S.canHit(battle, c, o) end)) do out[#out + 1] = u end end
	return out
end

function Script:applicableGeneral(mechanics, problem)
	local battle, c = mechanics:getBattle(), caster(mechanics)
	local ok = c ~= nil
	if ok then
		if self.kind == "absorb" then ok = lack(c) > 0 and #X.allies(battle, c, function(o) return self:canAim(battle, c, o) end) > 0
		elseif FOE[self.kind] then ok = #X.enemies(battle, c, function(o) return self:canAim(battle, c, o) end) > 0
		elseif self.kind == "guard" then ok = not X.has(c, "H7_N75_PROTECT_H7C") and #self:victims(battle, c) > 0
		elseif self.kind == "offering" then ok = X.realUnit(c) and #self:victims(battle, c) > 0      -- summons and clones cannot be sacrificed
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
	local hex = aimHex(spellTarget)
	if self.kind ~= "revenge" or hex == nil then return hexes end
	local t = mechanics:getBattle():getUnitByPos(hex, true)
	if t == nil then return hexes end
	local mine, around = t:getHexes(), t:getSurroundingHexes()
	for i = 1, mine:size() do hexes:insert(mine:at(i)) end
	for i = 1, around:size() do hexes:insert(around:at(i)) end
	return hexes
end

--- School resistance already included; server = nil takes the average
function Script:amount(server, c, u)
	return X.schoolDamage(u, X.dice(server, c:getCount(), self.min or 0, self.max or self.min or 0), SCHOOL[self.kind])
end
function Script:put(server, battle, u, d, key, turns)
	X.add(server, battle, u, X.bySpell(d, ID[self.kind]), key, turns)
end

--- AI trial run: effects without a direct number count as a small part of the target's health, or a little damage to the strongest enemy
local function worth(server, battle, u, turns, severity) P.damage(server, battle, u, u:getAvailableHealth() * P.controlRatio(turns, severity)) end
local function credit(server, battle, c, pct)
	local best = nil
	for _, u in ipairs(X.enemies(battle, c)) do if best == nil or u:getAvailableHealth() > best:getAvailableHealth() then best = u end end
	if best ~= nil then P.damage(server, battle, best, math.min(best:getAvailableHealth() / 2, P.attackEstimate(c, best, pct, c:isShooter()))) end
end

local FX = { rose = "h7N75Rose", weaken = "h7N75Weaken", revenge = "h7N75Revenge", immolate = "h7N75Immolate" }
local LOGN = { rose = 64, weaken = 65, revenge = 66, tsunami = 67, immolate = 68 }

--- State left after a hit; u must still be alive when it acts and not immune to harmful effects
local AFTER = {}
AFTER.rose = function(self, server, battle, c, u, trial)
	if trial then worth(server, battle, u, 2, 0.35) return end
	local key, turns = "h7N75Rose", self.turns or 2
	X.drop(server, battle, u, key, { "PRIMARY_SKILL", "H7_N75_ROSE_H7C" })
	self:put(server, battle, u, { type = "PRIMARY_SKILL", subtype = "primarySkill.defence", val = -(self.val or 50), valueType = ENUM.BonusValueType.percentToAll, hidden = true }, key, turns)
	self:put(server, battle, u, { type = "H7_N75_ROSE_H7C", val = self.val or 50 }, key, turns)
	X.slow(server, battle, u, 2, key, turns, ID.rose)
end
AFTER.weaken = function(self, server, battle, c, u, trial)
	if trial then worth(server, battle, u, 2, 0.8) return end
	local key, turns = "h7N75Weaken", self.turns or 2
	X.drop(server, battle, u, key, { "GENERAL_ATTACK_REDUCTION", "H7_N75_WEAKEN_H7C" })
	self:put(server, battle, u, { type = "GENERAL_ATTACK_REDUCTION", val = 100, hidden = true }, key, turns)
	self:put(server, battle, u, { type = "H7_N75_WEAKEN_H7C", val = 1 }, key, turns)
end
AFTER.revenge = function(self, server, battle, c, u, trial)
	if trial then worth(server, battle, u, 2, 0.25) return end
	local key, turns = "h7N75Revenge", self.turns or 2
	X.drop(server, battle, u, key, { "PRIMARY_SKILL", "H7_N75_REVENGE_H7C" })
	for _, s in ipairs({ "attack", "defence" }) do self:put(server, battle, u, { type = "PRIMARY_SKILL", subtype = "primarySkill." .. s, val = -(self.val or 8), hidden = true }, key, turns) end
	self:put(server, battle, u, { type = "H7_N75_REVENGE_H7C", val = self.val or 8 }, key, turns)
end

--- Pushes back up to 2 hexes: attackers to the right, defenders to the left
local function shove(battle, c, u)
	if Air.immovable(u) or X.has(u, "BIND_EFFECT") or X.has(u, "H7_ENTANGLED_H7C") then return nil end
	local right = c:getSide() == ENUM.BattleSide.attacker
	local best, n = nil, 0
	for _, d in ipairs(right and { "copyToEast", "copyToNorthEast", "copyToSouthEast" } or { "copyToWest", "copyToNorthWest", "copyToSouthWest" }) do
		local h, k = Air.slide(battle, u, d, 2)
		if k > n then best, n = h, k end
	end
	return best
end

local K = {}

K.guard = function(self, server, battle, c, list, trial)
	if trial then credit(server, battle, c, math.min(120, 35 * #list)) return end
	local turns, pct = self.turns or 2, self.val or 80
	X.endProtect(server, battle, c)
	X.swell(server, battle, c, self.max or 50, "h7N75Protect", turns, ID.guard)
	self:put(server, battle, c, { type = "H7_N75_PROTECT_H7C", val = pct }, "h7N75Protect", turns)
	for _, u in ipairs(list) do
		X.unshield(server, battle, u)
		A.setMark(server, battle, u, "h7N75ShieldBy", c:unitID() + 1, turns)
		X.add(server, battle, u, { type = "H7_N75_SHIELDED_H7C", val = pct }, "h7N75Shielded", turns)
		-- settling hits taken for others is in h7N75State of the first batch
		X.drop(server, battle, u, "h7N75Hook_shielded", { "BATTLE_EVENT_TRIGGER" })
		X.add(server, battle, u, { type = "BATTLE_EVENT_TRIGGER", subtype = X.MOD .. ":h7N75State", val = 0, hidden = true, addInfo = { kind = "shielded" } }, "h7N75Hook_shielded", turns)
	end
	X.anim(server, battle, { c }, "h7N75Guard")
	X.log(server, battle, 69, { X.name(c) }, {})
end

K.rekindle = function(self, server, battle, c, list, trial)
	if trial then credit(server, battle, c, math.min(150, 40 * #list)) return end
	local v, turns = (self.val or 10) * c:getCount(), self.turns or 3
	for _, u in ipairs(list) do
		self:put(server, battle, u, { type = "MORALE", val = 1, hidden = true }, "h7N75Rekindle", turns)
		self:put(server, battle, u, { type = "H7_N75_REKINDLE_H7C", val = 1 }, "h7N75Rekindle", turns)
		if not X.has(u, "UNDEAD") then X.dot(server, battle, c, u, "regen", v, turns, ID.rekindle) end
	end
	X.anim(server, battle, list, "h7N75Rekindle")
	X.log(server, battle, 70, { X.name(c) }, { v })
end

K.fortune = function(self, server, battle, c, list, trial)
	if trial then credit(server, battle, c, math.min(150, 35 * #list)) return end
	for _, u in ipairs(list) do
		self:put(server, battle, u, { type = "LUCK", val = self.val or 1, hidden = true }, "h7N75Fortune", self.turns or 3)
		self:put(server, battle, u, { type = "H7_N75_FORTUNE_H7C", val = self.val or 1 }, "h7N75Fortune", self.turns or 3)
	end
	X.anim(server, battle, list, "h7N75Fortune")
	X.log(server, battle, 71, { X.name(c) }, { self.val or 1 })
end

K.wither = function(self, server, battle, c, list, trial)
	local u = list[1]
	if trial then worth(server, battle, u, 3, 0.45) return end
	for _, s in ipairs(X.BOTH) do self:put(server, battle, u, { type = "PERCENTAGE_DAMAGE_BOOST", subtype = s, val = -(self.val or 50), hidden = true }, "h7N75Wither", self.turns or 3) end
	self:put(server, battle, u, { type = "H7_N75_WITHER_H7C", val = self.val or 50 }, "h7N75Wither", self.turns or 3)
	X.anim(server, battle, { u }, "h7N75Wither")
	X.log(server, battle, 72, { X.name(c), X.name(u) }, { self.val or 50 })
end

K.tsunami = function(self, server, battle, c, list, trial)
	local right = c:getSide() == ENUM.BattleSide.attacker
	if not trial then Sea.fieldAnim(server, battle, c:getPosition(), right and "h7/fx/swTsunamiL" or "h7/fx/swTsunamiR", "h7/spell_tsunami_impact") end
	-- push the farthest ones first so the front ones do not block those behind
	table.sort(list, function(a, b)
		local x, y = a:getPosition():getX(), b:getPosition():getX()
		if x == y then return a:unitID() < b:unitID() end
		if right then return x > y end
		return x < y
	end)
	for _, u in ipairs(list) do
		X.strike(server, battle, c, u, self:amount(not trial and server or nil, c, u), nil, nil, LOGN.tsunami, nil, true)
		if u:isAlive() and not X.schoolWard(u, "water") then
			local to = shove(battle, c, u)
			if to ~= nil then
				if trial then if u:isMeleeAttacker() then worth(server, battle, u, 1, 0.15) end
				else X.touch(server); X.flush(server, battle); server:moveUnit(battle, u, to, true); X.touch(server) end
			end
		end
	end
end

--- Healing, can resurrect; with the Ring of Oblivion only the top creature is healed
local function mend(server, battle, u, v)
	local amount, lv = AB.reviveHeal(u, v)
	if amount <= 0 then return 0, 0 end
	local got, back = server:healUnit(battle, u, amount, lv, ENUM.HealPower.permanent)
	return got or 0, back or 0
end

K.offering = function(self, server, battle, c, list, trial)
	if trial then      -- what is saved must be worth more than this stack plus what it could deal this round
		local gain = -AI.val(c, c:getAvailableHealth())
		for _, u in ipairs(list) do gain = gain + healWorth(u, (self.val or 75) * c:getCount()) end
		if gain > hitWorth(battle, c) * 1.1 then P.credit(server, battle, c, gain * AI.K) end
		return
	end
	local name, v, total, fx = X.name(c), (self.val or 75) * c:getCount(), 0, {}
	for _, u in ipairs(list) do
		local got = mend(server, battle, u, v)
		if got > 0 then total = total + got; fx[#fx + 1] = u end
	end
	X.anim(server, battle, { c }, "h7N75Immolate")
	X.anim(server, battle, fx, "h7N75Offering")
	if total > 0 then X.log(server, battle, 73, { name }, { total }) end
	A.hit(server, battle, c, c:getAvailableHealth())
end

K.judgment = function(self, server, battle, c, list, trial)
	local total, fx = 0, {}
	for _, u in ipairs(list) do
		local got = mend(server, battle, u, X.dice(not trial and server or nil, c:getCount(), self.min or 13, self.max or 14))
		if got > 0 then total = total + got; fx[#fx + 1] = u end
	end
	if trial then return end
	AB.markNoSkip(server, battle, c)
	AB.ensureTracker(server, battle, c)
	X.anim(server, battle, fx, "h7N75Judgment")
	if total > 0 then X.log(server, battle, 74, { X.name(c) }, { total }) end
end

K.absorb = function(self, server, battle, c, list, trial)
	local u = list[1]
	local un, v = X.name(u), math.max(1, math.floor(u:getAvailableHealth() * (self.val or 25) / 100))
	if trial then      -- what it heals must be worth more than what the ally loses plus what it could deal this round
		local gain = healWorth(c, (self.heal or 72) * c:getCount()) - AI.val(u, v)
		if gain > hitWorth(battle, c) * 1.1 then P.credit(server, battle, c, gain * AI.K) end
		return
	end
	X.anim(server, battle, { u }, "h7N75Absorb")
	local dealt, killed = A.hit(server, battle, u, v)
	if (killed or 0) > 0 and server:describeChanges() then A.perish(server, battle, u, killed) end
	local got = mend(server, battle, c, (self.heal or 72) * c:getCount())
	X.anim(server, battle, { c }, "h7N75Drink")
	X.log(server, battle, 75, { X.name(c), un }, { dealt or v, got })
end

K.fatal = function(self, server, battle, c, list, trial)
	if trial then      -- prepare only when a target is in reach and the hit is clearly heavier than a normal one
		local best, hits, gain = nil, nil, 0
		for _, u in ipairs(list) do
			if AI.reach(c, u) then
				local v = X.schoolDamage(u, (self.val or 46) * c:getCount(), "fire")
				local g = AI.val(u, v) - AI.val(u, AI.est(c, u, 100, false)) * 1.1
				if g > gain then best, hits, gain = u, { { u, v } }, g end
			end
		end
		if best ~= nil then AI.report(server, battle, c, best, hits, 0) end
		return
	end
	X.drop(server, battle, c, "h7N75FatalArm", { "H7_N75_FATAL_H7C" })
	X.add(server, battle, c, { type = "H7_N75_FATAL_H7C", val = self.val or 46 }, "h7N75FatalArm", 1)
	A.setMark(server, battle, c, "h7N75FatalWait", 1)
	AB.markNoSkip(server, battle, c)
	AB.ensureTracker(server, battle, c)
	X.anim(server, battle, { c }, "h7N75Excite")
	X.log(server, battle, 76, { X.name(c) }, {})
end

function Script:apply(mechanics, server, target)
	local battle, c = mechanics:getBattle(), caster(mechanics)
	if c == nil then return end
	local k, trial = self.kind, P.trial(server)
	local list = self:victims(battle, c, aimHex(target))
	if #list == 0 then return end
	if K[k] then K[k](self, server, battle, c, list, trial)
	else
		X.anim(server, battle, list, FX[k])
		for _, u in ipairs(list) do
			X.strike(server, battle, c, u, self:amount(not trial and server or nil, c, u), nil, nil, LOGN[k], nil, true)
			if AFTER[k] and u:isAlive() and not X.negImmune(u) and not X.schoolWard(u, SCHOOL[k]) then AFTER[k](self, server, battle, c, u, trial) end
		end
	end
	X.refresh(server, battle)
end

function Script:getHealthChange(mechanics, spellTarget)
	local ok, r = pcall(function()
		local battle, c, k = mechanics:getBattle(), caster(mechanics), self.kind
		if c == nil or not (LOGN[k] or k == "absorb") then return nil end
		local list, hp, dead = self:victims(battle, c, aimHex(spellTarget)), 0, 0
		for _, u in ipairs(list) do
			local h, d = X.estimate(u, k == "absorb" and math.floor(u:getAvailableHealth() * (self.val or 25) / 100) or self:amount(nil, c, u))
			hp, dead = hp + h, dead + d
		end
		return { hpDelta = -hp, unitsDelta = -dead }
	end)
	return ok and r or { hpDelta = 0, unitsDelta = 0 }
end

function Script:describeTargetStep(mechanics, partialTarget, hoveredHex)
	if not AIMED[self.kind] or #partialTarget ~= 0 or hoveredHex == nil or not hoveredHex:isValid() then return nil end
	local u = mechanics:getBattle():getUnitByPos(hoveredHex, true)
	local names = { mechanics:getSpell():getNameTextID() }
	if u ~= nil then names[2] = X.name(u) end
	return { cursor = CURSOR[self.kind] or "castSpell", text = { append = { u and "core.genrltxt.27" or "core.genrltxt.26" }, replaceStrings = names },
		blockedText = { append = { "core.genrltxt.23" } }, healthGainTextID = "vcmi.battleWindow.healValuePreview" }
end

return Script
