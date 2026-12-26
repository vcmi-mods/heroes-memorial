local Base = require("spells/spellEffect")
local X = require("heroes-memorial.h7:combat/h7InfLib")
local W = require("heroes-memorial.h7:combat/h7WarfareLib")
local AB = require("heroes-memorial.h7:spells/h7abLib")
local Use = require("heroes-memorial.h7:spells/h7AbUse")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- H7 memorial, Inferno: active creature abilities (charges and "not when blocked" are handled by h7AbUse in the same spell), kind:
---   nova     Fire Nova (Lilim, choose a hex): friend and foe within radius take min-max x count Fire damage; survivors burn for `turns` turns, burn x count per turn
---   web      Infernal Web (Spider, Tarantula, choose a hex): enemies in 2x2 hexes get Attack and Defense -30%, Speed -1 for `turns` turns; does not end the action
---   heal     Infernal Healing (Ifrit, Ifrit Sultan): every friendly stack regains val x count, can resurrect
---   venge    Vengeance (Arch Devil): enemies that damaged it take val x count Fire damage each
---   lava     Lava Wave (Ruthless Hunter): enemies in the area 4 wide and 5 long in front of it take val x count Fire damage each
---   profane  Profanity (Akuma, warfare unit, choose an enemy): Morale is lowered and Fire damage taken raised for 2 turns, values by warfare level

local A, S = X.A, X.S
local AIMED = { nova = true, web = true, profane = true }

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

--- Hexes of the Lava Wave: 5 columns in front (by side), in its own row, one row above and two below; moved up one row at the lower edge
function Script.lavaHexes(battle, c)
	local out, table_ = {}, A.hexTable(battle)
	local right = c:getSide() == ENUM.BattleSide.attacker
	local front, hs = nil, c:getHexes()
	for i = 1, hs:size() do
		local x = hs:at(i):getX()
		if front == nil or (right and x > front) or (not right and x < front) then front = x end
	end
	local y0 = c:getPosition():getY()
	local top = math.max(0, math.min(7, y0 - 1))
	for y = top, top + 3 do
		for k = 1, 5 do
			local x = right and front + k or front - k
			if x >= 1 and x <= 15 then
				local h = table_[x + y * 17]
				if h ~= nil then out[#out + 1] = h end
			end
		end
	end
	return out
end

function Script:hexes(mechanics, hex)
	local battle = mechanics:getBattle()
	if self.kind == "nova" then
		local out = {}
		for _, h in pairs(A.hexTable(battle)) do if A.hexDistance(h, hex) <= (self.radius or 2) then out[#out + 1] = h end end
		return out
	elseif self.kind == "web" then return Use.square2x2(hex)
	elseif self.kind == "lava" then
		local c = caster(mechanics)
		return c and Script.lavaHexes(battle, c) or {}
	end
	return { hex }
end

function Script:victims(mechanics, hex)
	local battle, c = mechanics:getBattle(), caster(mechanics)
	if c == nil then return {} end
	if self.kind == "heal" then
		return X.allies(battle, c, function(o) return W.healable(o, true) and not o:isClone() and o:getAvailableHealth() < o:getTotalHealth() end)
	elseif self.kind == "venge" then
		local key = "h7InfVenge|" .. c:unitID()
		return X.enemies(battle, c, function(o) return A.markValue(o, key) ~= nil end)
	end
	local out, seen = {}, {}
	for _, h in ipairs(self:hexes(mechanics, hex)) do
		local u = battle:getUnitByPos(h, true)
		if u ~= nil and not seen[u:unitID()] then
			seen[u:unitID()] = true
			local ok
			if self.kind == "nova" then ok = u:unitID() ~= c:unitID() and A.damageable(u) and not u:isTurret() and not X.has(u, "SIEGE_WEAPON")
			elseif self.kind == "web" then ok = X.canWeb(battle, c, u)
			else ok = S.canHit(battle, c, u) and not (self.kind == "profane" and X.negImmune(u)) end
			if ok then out[#out + 1] = u end
		end
	end
	return out
end

function Script:applicableGeneral(mechanics, problem)
	local c = caster(mechanics)
	local ok = c ~= nil
	if ok then
		if AIMED[self.kind] then ok = #X.enemies(mechanics:getBattle(), c, function(o)
			if self.kind == "web" then return X.canWeb(mechanics:getBattle(), c, o) end
			return self.kind ~= "profane" or not X.negImmune(o)
		end) > 0
		else ok = #self:victims(mechanics) > 0 end
	end
	if not ok then problem:addStandard(mechanics, ENUM.SpellCastProblem.noAppropriateTarget) end
	return ok
end

function Script:applicableTarget(mechanics, problem, target)
	if not AIMED[self.kind] then return true end
	local c, hex = caster(mechanics), aimHex(target)
	if c == nil or hex == nil then return false end
	for _, u in ipairs(self:victims(mechanics, hex)) do
		if S.canHit(mechanics:getBattle(), c, u) then return true end
	end
	return false
end

function Script:transformTarget(mechanics, aimPoint, spellTarget)
	if not AIMED[self.kind] then return spellTarget end
	local hex = aimHex(spellTarget) or aimHex(aimPoint)
	if hex == nil then return {} end
	local out = { { hex = hex } }
	for _, u in ipairs(self:victims(mechanics, hex)) do out[#out + 1] = { unit = u, hex = u:getPosition() } end
	return out
end

function Script:adjustAffectedHexes(mechanics, hexes, spellTarget)
	local hex = aimHex(spellTarget)
	if self.kind == "lava" or (AIMED[self.kind] and hex ~= nil) then
		for _, h in ipairs(self:hexes(mechanics, hex)) do hexes:insert(h) end
	end
	return hexes
end

local FX = { nova = "h7InfNova", venge = "h7InfVenge", lava = "h7InfLava" }
local LOGN = { nova = 16, venge = 17, lava = 18 }

function Script:raw(c, server)
	local n = c:getCount()
	if self.kind == "nova" then
		local lo, hi = self.min or 3, self.max or 4
		if server == nil then return (lo + hi) / 2 * n end
		local v = 0
		if n <= 10 then for _ = 1, n do v = v + server:rngInt(lo, hi) end return v end
		for _ = 1, 10 do v = v + server:rngInt(lo, hi) end
		return math.floor(v * n / 10)
	end
	return (self.val or 0) * n
end

function Script:apply(mechanics, server, target)
	local battle, c = mechanics:getBattle(), caster(mechanics)
	if c == nil then return end
	local list = self:victims(mechanics, aimHex(target))
	local trial = X.Proxy.trial(server)
	if self.kind == "heal" then
		local total, up, fx = 0, 0, {}
		for _, u in ipairs(list) do
			local amount, level = AB.reviveHeal(u, (self.val or 4) * c:getCount())
			local healed, raised = 0, 0
			if amount > 0 then healed, raised = server:healUnit(battle, u, amount, level, ENUM.HealPower.permanent) end
			if (healed or 0) > 0 then total = total + healed; up = up + (raised or 0); table.insert(fx, u) end
		end
		X.anim(server, battle, fx, "h7InfHeal")
		if total > 0 then X.log(server, battle, 19, { X.name(c) }, { total, up }) end
	elseif self.kind == "web" then
		for _, u in ipairs(list) do
			if trial then
				-- Already webbed enemies bring no value, so the AI does not waste a second web on the same stack
				if not X.webbed(u) then X.Proxy.damage(server, battle, u, u:getAvailableHealth() * X.Proxy.controlRatio(self.turns or 2, 0.3)) end
			else X.web(server, battle, u, self.turns or 2); X.log(server, battle, 20, { X.name(u) }, { self.turns or 2 }) end
		end
		X.anim(server, battle, list, "h7InfWeb")
		if not trial then AB.markNoSkip(server, battle, c) end
	elseif self.kind == "profane" then
		local lv = W.levelOf(c) or 2
		local morale, fire = W.SKILL.profaneMorale[lv] or 1, W.SKILL.profaneFire[lv] or 5
		for _, u in ipairs(list) do
			if trial then X.Proxy.damage(server, battle, u, u:getAvailableHealth() * X.Proxy.controlRatio(2, 0.1 * morale))
			else
				X.drop(server, battle, u, "h7InfProfane", { "MORALE", "SPELL_DAMAGE_REDUCTION", "H7_INF_PROFANE_H7C" })
				X.add(server, battle, u, { type = "MORALE", val = -morale, hidden = true }, "h7InfProfane", 2)
				X.add(server, battle, u, { type = "SPELL_DAMAGE_REDUCTION", subtype = "spellSchool.fire", val = -fire, hidden = true }, "h7InfProfane", 2)
				X.add(server, battle, u, { type = "H7_INF_PROFANE_H7C", val = fire }, "h7InfProfane", 2)
				X.log(server, battle, 21, { X.name(c), X.name(u) }, { morale, fire })
			end
		end
		X.anim(server, battle, list, "h7InfProfane")
	else
		local fx = FX[self.kind]
		if self.kind == "lava" and c:getSide() ~= ENUM.BattleSide.attacker then fx = "h7InfLavaL" end -- The defender faces left and uses the mirrored image
		X.anim(server, battle, list, fx)
		for _, u in ipairs(list) do
			X.strike(server, battle, u, self:raw(c, server), nil, LOGN[self.kind])
			if (self.burn or 0) > 0 and u:isAlive() and not trial then X.burn(server, battle, u, self.burn * c:getCount(), self.turns or 2) end
		end
	end
	X.refresh(server, battle)
end

function Script:getHealthChange(mechanics, spellTarget)
	local ok, r = pcall(function()
		local c = caster(mechanics)
		if c == nil or self.kind == "web" or self.kind == "profane" then return nil end
		local hp, dead = 0, 0
		local list = self:victims(mechanics, aimHex(spellTarget))
		if self.kind == "heal" then
			for _, u in ipairs(list) do hp = hp + math.min((self.val or 4) * c:getCount(), u:getTotalHealth() - u:getAvailableHealth()) end
			return { hpDelta = hp, unitsDelta = 0 }
		end
		for _, u in ipairs(list) do
			if mechanics:getBattle():isHostile(c, u) then
				local v, k = X.estimate(u, self:raw(c))
				hp, dead = hp + v, dead + k
			end
		end
		return { hpDelta = -hp, unitsDelta = -dead }
	end)
	return ok and r or { hpDelta = 0, unitsDelta = 0 }
end

function Script:describeTargetStep(mechanics, partialTarget, hoveredHex) return nil end

return Script
