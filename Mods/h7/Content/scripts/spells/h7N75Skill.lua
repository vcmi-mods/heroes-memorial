local Base = require("spells/spellEffect")
local X = require("heroes-memorial.h7:combat/h7N75Lib")
local AB = require("heroes-memorial.h7:spells/h7abLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Heroes 7 memorial, new creatures of the seven factions: active skills (uses are handled by h7AbUse in the same spell), kind:
---   bonecare  Bone Care (Grave Oracle): every other undead ally restores val health per own skeleton, can resurrect
---   flash     Lightning Flash (Roc, Thunderbird, choose an enemy): the target and enemies around it take min-max x count air damage, attack and defence apply
---   bramble   Bramble Armour (elder centaur): own melee units get defence and health +val% and morale +1 for turns rounds
---   protect   Elemental Protection (Sulphur and Volcanic Golem): doubles its own health and takes 90% of the attack damage dealt to all allies, until the end of its next action

local A, S, P = X.A, X.S, X.Proxy
local AIMED = { flash = true }
local CURSOR = { flash = "castSpell" }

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

local function bones(battle, c)
	local n = 0
	for _, u in ipairs(X.allies(battle, c, X.skeleton)) do n = n + u:getCount() end
	return n
end
local function hurt(u) return u:getTotalHealth() > u:getAvailableHealth() end
local function sealed(u)      -- Ring of Oblivion: cannot be used, like the listed resurrection spells
	local ok, ring = pcall(function() return u:hasBonuses({ type = "HOTA_RING_OF_OBLIVION" }) end)
	return ok and ring == true
end

function Script:victims(battle, c, hex)
	local k = self.kind
	if k == "bonecare" then return X.allies(battle, c, function(o) return X.has(o, "UNDEAD") and not X.skeleton(o) and hurt(o) and not sealed(o) end) end
	if k == "bramble" then return X.allies(battle, c, function(o) return not o:isShooter() and not X.has(o, "H7_N75_BRAMBLE_H7C") end) end
	if k == "protect" then return X.allies(battle, c, function(o) return o:unitID() ~= c:unitID() and not X.has(o, "H7_N75_PROTECT_H7C") and X.shielderOf(battle, o) == nil end) end
	if hex == nil then return {} end
	local t = battle:getUnitByPos(hex, true)
	if t == nil or not S.canHit(battle, c, t) then return {} end
	local out = { t }
	for _, u in ipairs(S.adjacentUnits(battle, t, function(o) return S.canHit(battle, c, o) end)) do out[#out + 1] = u end
	return out
end

function Script:applicableGeneral(mechanics, problem)
	local battle, c = mechanics:getBattle(), caster(mechanics)
	local ok = c ~= nil
	if ok then
		if AIMED[self.kind] then ok = #X.enemies(battle, c) > 0
		else ok = #self:victims(battle, c) > 0 and (self.kind ~= "bonecare" or bones(battle, c) > 0) end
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
	local out = {}
	for _, u in ipairs(self:victims(mechanics:getBattle(), c, hex)) do out[#out + 1] = { unit = u, hex = u:getPosition() } end
	return out
end

function Script:adjustAffectedHexes(mechanics, hexes, spellTarget)
	local hex = aimHex(spellTarget)
	if self.kind ~= "flash" or hex == nil then return hexes end
	local t = mechanics:getBattle():getUnitByPos(hex, true)
	if t == nil then return hexes end
	local mine, around = t:getHexes(), t:getSurroundingHexes()
	for i = 1, mine:size() do hexes:insert(mine:at(i)) end
	for i = 1, around:size() do hexes:insert(around:at(i)) end
	return hexes
end

local function flashDamage(server, self, c, u)
	local v = X.dice(server, c:getCount(), self.min or 4, self.max or 4) * X.factor(c, u, true)
	return A.schoolDamage(u, math.floor(v), "air")
end

--- AI trial run: skills without a direct number count as a little damage to the strongest enemy (in units of one normal attack)
local function credit(server, battle, c, pct)
	local best = nil
	for _, u in ipairs(X.enemies(battle, c)) do if best == nil or u:getAvailableHealth() > best:getAvailableHealth() then best = u end end
	if best == nil then return end
	P.damage(server, battle, best, math.min(best:getAvailableHealth() / 2, P.attackEstimate(c, best, pct, c:isShooter())))
end

local K = {}

K.bonecare = function(self, server, battle, c, list)
	local n = bones(battle, c) * (self.val or 1)
	local cn, total, back, fx = X.name(c), 0, 0, {}
	for _, u in ipairs(list) do
		local amount, level = AB.reviveHeal(u, n)
		if amount > 0 then
			local healed, raised = server:healUnit(battle, u, amount, level, ENUM.HealPower.permanent)
			if (healed or 0) > 0 then fx[#fx + 1] = u end
			total, back = total + (healed or 0), back + (raised or 0)
		end
	end
	X.anim(server, battle, fx, "h7N75Bone")
	if back > 0 then X.log(server, battle, 14, { cn }, { total, back }) elseif total > 0 then X.log(server, battle, 18, { cn }, { total }) end
end

K.flash = function(self, server, battle, c, list, trial)
	X.anim(server, battle, list, "h7N75Flash")
	for _, u in ipairs(list) do X.strike(server, battle, c, u, flashDamage(not trial and server or nil, self, c, u), nil, nil, 15) end
end

K.bramble = function(self, server, battle, c, list, trial)
	if trial then credit(server, battle, c, math.min(150, 45 * #list)) return end
	local SP = "h7AbN75Bramble"
	local key, turns, pct = "h7N75Bramble", self.turns or 2, self.val or 25
	for _, u in ipairs(list) do
		X.swell(server, battle, u, pct, key, turns, SP)
		X.add(server, battle, u, X.bySpell({ type = "PRIMARY_SKILL", subtype = "primarySkill.defence", val = pct, valueType = ENUM.BonusValueType.percentToAll, hidden = true }, SP), key, turns)
		X.add(server, battle, u, X.bySpell({ type = "MORALE", val = 1, hidden = true }, SP), key, turns)
		X.add(server, battle, u, X.bySpell({ type = "H7_N75_BRAMBLE_H7C", val = pct }, SP), key, turns)
		X.hook(server, battle, u, "bramble", 0)
	end
	X.anim(server, battle, list, "h7N75Bramble")
	X.log(server, battle, 16, { X.name(c) }, { pct })
end

K.protect = function(self, server, battle, c, list, trial)
	if trial then credit(server, battle, c, math.min(150, 45 * #list)) return end
	X.endProtect(server, battle, c)
	X.swell(server, battle, c, 100, "h7N75Protect", 2, "h7AbN75Protect")
	X.add(server, battle, c, X.bySpell({ type = "H7_N75_PROTECT_H7C", val = 90 }, "h7AbN75Protect"), "h7N75Protect", 2)
	A.setMark(server, battle, c, "h7N75ProtectNew", 1, 1)
	for _, u in ipairs(list) do
		X.unshield(server, battle, u)
		A.setMark(server, battle, u, "h7N75ShieldBy", c:unitID() + 1, 2)
		X.add(server, battle, u, { type = "H7_N75_SHIELDED_H7C", val = 90 }, "h7N75Shielded", 2)
		X.hook(server, battle, u, "shielded", 0, 2)
	end
	X.anim(server, battle, { c }, "h7N75Protect")
	X.log(server, battle, 17, { X.name(c) }, {})
end

function Script:apply(mechanics, server, target)
	local battle, c = mechanics:getBattle(), caster(mechanics)
	if c == nil or K[self.kind] == nil then return end
	local list = self:victims(battle, c, aimHex(target))
	if #list == 0 then return end
	K[self.kind](self, server, battle, c, list, P.trial(server))
	X.refresh(server, battle)
end

function Script:getHealthChange(mechanics, spellTarget)
	local ok, r = pcall(function()
		local battle, c = mechanics:getBattle(), caster(mechanics)
		if c == nil or self.kind ~= "flash" then return nil end
		local hp, dead = 0, 0
		for _, u in ipairs(self:victims(battle, c, aimHex(spellTarget))) do
			local h, d = X.estimate(u, flashDamage(nil, self, c, u))
			hp, dead = hp + h, dead + d
		end
		return { hpDelta = -hp, unitsDelta = -dead }
	end)
	return ok and r or { hpDelta = 0, unitsDelta = 0 }
end

function Script:describeTargetStep(mechanics, partialTarget, hoveredHex)
	local cursor = CURSOR[self.kind]
	if cursor == nil or #partialTarget ~= 0 or hoveredHex == nil or not hoveredHex:isValid() then return nil end
	local u = mechanics:getBattle():getUnitByPos(hoveredHex, true)
	local names = { mechanics:getSpell():getNameTextID() }
	if u ~= nil then names[2] = X.name(u) end
	return { cursor = cursor, text = { append = { "core.genrltxt.27" }, replaceStrings = names },
		blockedText = { append = { "core.genrltxt.23" } } }
end

return Script
