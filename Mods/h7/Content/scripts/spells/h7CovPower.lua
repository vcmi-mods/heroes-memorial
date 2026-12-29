local Base = require("spells/spellEffect")
local X = require("heroes-memorial.h7:combat/h7CovLib")
local AI = require("heroes-memorial.h7:spells/h7AiTrial")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Heroes VII Memorial, Cove (7.5): active abilities (uses are counted by h7AbUse in the same spell), kind:
---   noble     Noble Strike (Sea Commander): all one-hex enemies take val x count damage each; if its last action was an extra one from Morale, all enemies take another extra x count
---   hunt      Mark of the Ruthless Hunter (Ruthless Harpooner, pick an enemy): attack damage taken +val% (+more% with hero Attack >= need), until the end of combat
---   mist      Misty Assassination (Reef Fury): takes no damage, damage +val% (another +more% with hero Power >= need), until the end of its own next action
---   prison    Abyssal Prison (both Fangarms, pick an enemy): cannot move for turns rounds, takes val x count Water damage at each round start, the caster heals heal x count
---   control   Mind Control (Ancient Fangarm, pick an enemy): makes it hit a random other stack next to it at once (does not use up its action, no retaliation)

local A, S, P, AB = X.A, X.S, X.Proxy, X.AB
local AIMED = { hunt = true, prison = true, control = true }
local ID = { hunt = "h7AbCovHunt", prison = "h7AbCovPrison" }      -- during Misty Assassination the stack is invincible and Dispel cannot pick it, so no spell source is needed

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
local function single(u) return u:getHexes():size() == 1 end
local function pushed(c) return A.markValue(c, "h7CovMoraleAct") ~= nil end      -- set by morale in combat/h7CovTrait
--- Stacks next to the target of Mind Control that can be hit
local function around(battle, u)
	return S.adjacentUnits(battle, u, function(o) return not o:isTurret() and not o:isInvincible() and not X.has(o, "SIEGE_WEAPON") end)
end

function Script:canAim(battle, c, u)
	if u == nil or not S.canHit(battle, c, u) or X.negImmune(u) then return false end
	local k = self.kind
	if k == "hunt" then return not X.has(u, "H7_COV_HUNT_H7C") end
	if u:isCommander() then return false end
	if k == "prison" then return X.living(u) and not X.schoolWard(u, "water") and not X.has(u, "H7_COV_PRISON_H7C") end
	return X.living(u) and not X.has(u, "MIND_IMMUNITY") and u:getBonusesValue({ type = "LEVEL_SPELL_IMMUNITY" }) < 5 and #around(battle, u) > 0
end

function Script:victims(battle, c, hex)
	local k = self.kind
	if k == "mist" then return { c } end
	if k == "noble" then return X.enemies(battle, c, function(o) return pushed(c) or single(o) end) end
	local t = hex and battle:getUnitByPos(hex, true)
	return self:canAim(battle, c, t) and { t } or {}
end

function Script:applicableGeneral(mechanics, problem)
	local battle, c = mechanics:getBattle(), caster(mechanics)
	local ok = c ~= nil
	if ok then
		if AIMED[self.kind] then ok = #X.enemies(battle, c, function(o) return self:canAim(battle, c, o) end) > 0
		elseif self.kind == "mist" then ok = not X.has(c, "H7_COV_MIST_H7C")
		else ok = #self:victims(battle, c) > 0 end
	end
	if not ok then problem:addStandard(mechanics, ENUM.SpellCastProblem.noAppropriateTarget) end
	return ok
end

function Script:applicableTarget(mechanics, problem, target)
	if not AIMED[self.kind] then return true end
	local c, hex = caster(mechanics), aimHex(target)
	return c ~= nil and hex ~= nil and #self:victims(mechanics:getBattle(), c, hex) > 0
end

function Script:transformTarget(mechanics, aimPoint, spellTarget)
	if not AIMED[self.kind] then return spellTarget end
	local hex, c = aimHex(spellTarget) or aimHex(aimPoint), caster(mechanics)
	if hex == nil or c == nil then return {} end
	local out = { { hex = hex } }      -- the first entry keeps the chosen hex for apply
	for _, u in ipairs(self:victims(mechanics:getBattle(), c, hex)) do out[#out + 1] = { unit = u, hex = u:getPosition() } end
	return out
end

function Script:put(server, battle, u, d, key, turns) X.add(server, battle, u, X.bySpell(d, ID[self.kind]), key, turns) end
function Script:nobleDamage(c, u) return ((single(u) and (self.val or 5) or 0) + (pushed(c) and (self.extra or 6) or 0)) * c:getCount() end
--- The extra part when the hero has enough of the primary skill
function Script:bonusOf(c, stat, low, high) return X.secret(c, stat, self.need or 10) and high or low end

local function worth(server, battle, u, turns, severity) P.damage(server, battle, u, u:getAvailableHealth() * P.controlRatio(turns, severity)) end

local K = {}

K.noble = function(self, server, battle, c, list, trial)
	X.anim(server, battle, { c }, "h7CovNobleCast")
	X.anim(server, battle, list, "h7CovNoble")
	for _, u in ipairs(list) do X.strike(server, battle, c, u, self:nobleDamage(c, u), nil, nil, 3) end
end

K.hunt = function(self, server, battle, c, list, trial)
	local u, pct = list[1], self:bonusOf(c, "attack", self.val or 30, self.more or 50)
	if trial then worth(server, battle, u, 3, pct / 150) return end
	self:put(server, battle, u, { type = "GENERAL_DAMAGE_REDUCTION", subtype = "damageTypeAll", val = -pct, hidden = true }, "h7CovHunt")
	self:put(server, battle, u, { type = "H7_COV_HUNT_H7C", val = pct }, "h7CovHunt")
	X.anim(server, battle, { u }, "h7CovHunt")
	X.log(server, battle, 6, { X.name(c), X.name(u) }, { pct })
end

K.mist = function(self, server, battle, c, list, trial)
	local pct = self:bonusOf(c, "spellpower", self.val or 100, (self.val or 100) + (self.more or 100))
	if trial then      -- dodges a round of attacks and the next hit deals pct% more; worth more the more enemies can reach it
		local best, foes = nil, 0
		for _, u in ipairs(X.enemies(battle, c)) do
			if AI.reach(u, c) then foes = foes + 1 end
			if best == nil or AI.val(u, AI.est(c, u, 100, false)) > AI.val(best, AI.est(c, best, 100, false)) then best = u end
		end
		if best ~= nil and foes > 0 then P.damage(server, battle, best, math.min(best:getAvailableHealth() / 2, P.attackEstimate(c, best, pct / 2 + 40 * math.min(3, foes), false))) end
		return
	end
	X.mist(server, battle, c, pct)
	X.anim(server, battle, { c }, "h7CovMist")
	X.log(server, battle, 9, { X.name(c) }, {})
end

--- The rounds are counted down before the damage at round start, hence one more
K.prison = function(self, server, battle, c, list, trial)
	local u, turns = list[1], (self.turns or 3) + 1
	if trial then
		P.damage(server, battle, u, X.schoolDamage(u, (self.val or 30) * c:getCount(), "water") * 2)
		if u:isAlive() and not u:isShooter() then worth(server, battle, u, 3, 0.5) end
		return
	end
	local key = "h7CovPrison"
	self:put(server, battle, u, { type = "BIND_EFFECT", val = 0, hidden = true }, key, turns)
	self:put(server, battle, u, { type = "H7_COV_PRISON_H7C", val = self.val or 30 }, key, turns)
	self:put(server, battle, u, { type = "H7_COV_PRISONHEAL_H7C", val = self.heal or 27, hidden = true }, key, turns)
	X.hook(server, battle, u, "prison", c:unitID(), turns)
	X.anim(server, battle, { u }, "h7CovPrison")
	X.log(server, battle, 10, { X.name(c), X.name(u) }, {})
end

K.control = function(self, server, battle, c, list, trial)
	local u = list[1]
	local near = around(battle, u)
	if #near == 0 then return end
	if trial then
		for _, o in ipairs(near) do P.damage(server, battle, o, AI.est(u, o, 100, false) / #near) end
		return
	end
	local t = near[server:rngInt(1, #near)]
	local v, a, b, d = A.attackDamage(server, u, t, 100, false), X.name(u), X.name(t), X.name(c)
	X.anim(server, battle, { u }, "h7CovControl")
	X.anim(server, battle, { t }, "h7CovControlHit")
	local dealt, killed = A.hit(server, battle, t, v)
	X.log(server, battle, 12, { d, a, b }, { dealt or v })
	if (killed or 0) > 0 then A.perish(server, battle, t, killed) end
end

function Script:apply(mechanics, server, target)
	local battle, c = mechanics:getBattle(), caster(mechanics)
	if c == nil then return end
	local list = self:victims(battle, c, aimHex(target))
	if #list == 0 then return end
	K[self.kind](self, server, battle, c, list, P.trial(server))
	X.refresh(server, battle)
end

function Script:getHealthChange(mechanics, spellTarget)
	local ok, r = pcall(function()
		local c = caster(mechanics)
		if c == nil then return nil end
		if self.kind == "control" then      -- a random stack gets hit, so numbers are only shown when there is just one
			local battle, hex = mechanics:getBattle(), aimHex(spellTarget)
			local u = hex and battle:getUnitByPos(hex, true)
			if not self:canAim(battle, c, u) then return nil end
			local near = around(battle, u)
			if #near ~= 1 then return nil end
			local hp, dead = X.estimate(near[1], AI.est(u, near[1], 100, false))
			return { hpDelta = -hp, unitsDelta = -dead }
		end
		if self.kind ~= "noble" then return nil end
		local hp, dead = 0, 0
		for _, u in ipairs(self:victims(mechanics:getBattle(), c)) do
			local h, d = X.estimate(u, self:nobleDamage(c, u))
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
	return { cursor = self.kind == "control" and "kadCursorCharm" or "kadCursorCurse", text = { append = { u and "core.genrltxt.27" or "core.genrltxt.26" }, replaceStrings = names },
		blockedText = { append = { "core.genrltxt.23" } } }
end

return Script
