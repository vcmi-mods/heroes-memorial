local Base = require("spells/spellEffect")
local X = require("heroes-memorial.h7:combat/h7SanLib")
local AB = require("heroes-memorial.h7:spells/h7abLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- H7 memorial, Sanctuary: active creature abilities (charges and "not when blocked" are handled by h7AbUse in the same spell), kind:
---   feast     Feast (Wanizame): regains val% of its total health per bleeding enemy stack, can resurrect
---   petrify   Static Petrification (Naga Ryoshi, choose an enemy): Air damage of one own normal attack, the target cannot act or retaliate; no effect on constructs
---   guard     Guardian (Ocean Guard, Depth Guard): all attack damage to adjacent friends goes to itself until its next action ends; cooldown `turns` turns; does not end the action
---   ravage    Ravage (Unagi, choose an enemy within range): the target and enemies in the two rows behind it take Water damage of one own normal attack each
---   torrent   Cleansing Torrent (Umi no Kami): removes harmful spells from itself and adjacent friends, then deals one normal attack to each adjacent enemy

local A, S = X.A, X.S
local AIMED = { petrify = true, ravage = true }
local SCHOOL = { petrify = "air", ravage = "water" }
local FX = { petrify = "h7SanStatic", ravage = "h7SanRavage", torrent = "h7SanTorrent" }
local LOGN = { petrify = 19, ravage = 21, torrent = 22 }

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

--- The own hex nearest to hex
local function nearest(c, hex)
	local hs, best, bd = c:getHexes(), nil, 1000
	for i = 1, hs:size() do
		local d = A.hexDistance(hs:at(i), hex)
		if d < bd then best, bd = hs:at(i), d end
	end
	return best, bd
end

function Script:hexes(battle, c, hex)
	if self.kind ~= "ravage" then return { hex } end
	local from, n = nearest(c, hex)
	local all, out = A.hexTable(battle), { hex }
	if n <= 0 then return out end
	local idx = A.lineIndex(from, hex, n + 2)
	local mid = idx and all[idx]
	for _, h in pairs(all) do
		local dc, dt = A.hexDistance(from, h), A.hexDistance(hex, h)
		if (dc == n + 1 and dt == 1) or (dc == n + 2 and dt == 2 and mid ~= nil and A.hexDistance(mid, h) <= 1) then out[#out + 1] = h end
	end
	return out
end

function Script:canAim(battle, c, u)
	if u == nil or not S.canHit(battle, c, u) then return false end
	if self.kind == "petrify" then return not X.construct(u) end
	return (self.range or 0) <= 0 or A.unitDistance(c, u) <= self.range
end

function Script:friends(battle, c)
	return S.adjacentUnits(battle, c, function(o) return o:getSide() == c:getSide() and o:isAlive() and not o:isGhost() and not o:isTurret() and not X.has(o, "SIEGE_WEAPON") end)
end

function Script:victims(battle, c, hex)
	if self.kind == "torrent" then return S.adjacentUnits(battle, c, function(o) return S.canHit(battle, c, o) end) end
	if self.kind == "feast" then return X.enemies(battle, c, X.bleeding) end
	if self.kind == "guard" then return self:friends(battle, c) end
	if hex == nil then return {} end
	local out, seen = {}, {}
	for _, h in ipairs(self:hexes(battle, c, hex)) do
		local u = battle:getUnitByPos(h, true)
		if u ~= nil and not seen[u:unitID()] then
			seen[u:unitID()] = true
			if S.canHit(battle, c, u) and (self.kind ~= "petrify" or not X.construct(u)) then out[#out + 1] = u end
		end
	end
	return out
end

function Script:applicableGeneral(mechanics, problem)
	local battle, c = mechanics:getBattle(), caster(mechanics)
	local ok = c ~= nil
	if ok then
		if AIMED[self.kind] then ok = #X.enemies(battle, c, function(o) return self:canAim(battle, c, o) end) > 0
		elseif self.kind == "guard" then ok = A.markValue(c, "h7SanGuardCd") == nil and #self:friends(battle, c) > 0
		elseif self.kind == "feast" then ok = c:getAvailableHealth() < c:getTotalHealth() and #self:victims(battle, c) > 0
		else ok = #self:victims(battle, c) > 0 end
	end
	if not ok then problem:addStandard(mechanics, ENUM.SpellCastProblem.noAppropriateTarget) end
	return ok
end

function Script:applicableTarget(mechanics, problem, target)
	if not AIMED[self.kind] then return true end
	local battle, c, hex = mechanics:getBattle(), caster(mechanics), aimHex(target)
	if c == nil or hex == nil then return false end
	return self:canAim(battle, c, battle:getUnitByPos(hex, true))
end

function Script:transformTarget(mechanics, aimPoint, spellTarget)
	if not AIMED[self.kind] then return spellTarget end
	local hex, c = aimHex(spellTarget) or aimHex(aimPoint), caster(mechanics)
	if hex == nil or c == nil then return {} end
	local out = { { hex = hex } }
	for _, u in ipairs(self:victims(mechanics:getBattle(), c, hex)) do out[#out + 1] = { unit = u, hex = u:getPosition() } end
	return out
end

function Script:adjustAffectedHexes(mechanics, hexes, spellTarget)
	local hex, c = aimHex(spellTarget), caster(mechanics)
	if self.kind == "ravage" and hex ~= nil and c ~= nil then
		for _, h in ipairs(self:hexes(mechanics:getBattle(), c, hex)) do hexes:insert(h) end
	end
	return hexes
end

local function guard(self, server, battle, c, trial)
	local list = self:friends(battle, c)
	if trial then
		-- AI evaluation: taking part of the damage for a friend counts as a very small benefit
		for _, u in ipairs(X.enemies(battle, c)) do X.Proxy.damage(server, battle, u, u:getAvailableHealth() * 0.01 * #list) return end
		return
	end
	local seamless = X.has(c, "H7_SAN_SEAMLESS_H7C")
	X.drop(server, battle, c, "h7SanGuard", { "H7_SAN_GUARD_H7C" })
	X.add(server, battle, c, { type = "H7_SAN_GUARD_H7C", val = 100 }, "h7SanGuard", 2)
	A.setMark(server, battle, c, "h7SanGuardNew", 1, 1)
	A.setMark(server, battle, c, "h7SanGuardCd", 1, self.turns or 3)
	for _, u in ipairs(list) do
		X.unguard(server, battle, u)
		A.setMark(server, battle, u, "h7SanGuardBy", c:unitID() + 1, 2)      -- The mark cannot be 0, so id + 1 is stored
		X.add(server, battle, u, { type = "H7_SAN_GUARDED_H7C", val = 100 }, "h7SanGuarded", 2)
		if seamless then
			X.add(server, battle, u, { type = "MORALE", val = self.morale or 3, hidden = true }, "h7SanGuarded", 2)
			X.add(server, battle, u, { type = "PRIMARY_SKILL", subtype = "primarySkill.defence", val = self.defence or 10, hidden = true }, "h7SanGuarded", 2)
		end
		X.hook(server, battle, u, "guarded", 0, 2)
	end
	X.anim(server, battle, list, "h7SanGuard")
	X.log(server, battle, 20, { X.name(c) }, { #list })
	AB.markNoSkip(server, battle, c)
end

function Script:apply(mechanics, server, target)
	local battle, c = mechanics:getBattle(), caster(mechanics)
	if c == nil then return end
	local trial = X.Proxy.trial(server)
	local list = self:victims(battle, c, aimHex(target))
	if self.kind == "guard" then guard(self, server, battle, c, trial)
	elseif self.kind == "feast" then
		local amount, level = AB.reviveHeal(c, math.floor(c:getTotalHealth() * (self.val or 10) / 100) * #list)
		local healed, raised = 0, 0
		if amount > 0 then healed, raised = server:healUnit(battle, c, amount, level, ENUM.HealPower.permanent) end
		X.anim(server, battle, { c }, "h7SanHeal")
		X.log(server, battle, 18, { X.name(c) }, { healed or 0, raised or 0 })
	else
		if self.kind == "torrent" then
			local n, clean = 0, self:friends(battle, c)
			clean[#clean + 1] = c
			X.ground(server, battle, clean, "h7SanPure")
			for _, u in ipairs(clean) do n = n + X.cleanse(server, battle, u, false) end
			if n > 0 then X.log(server, battle, 23, { X.name(c) }, { n }) end
		end
		if self.kind == "petrify" and list[1] ~= nil then X.arc(server, battle, c, list[1], "h7SanArc") end
		X.anim(server, battle, list, FX[self.kind])
		for _, u in ipairs(list) do
			X.strike(server, battle, c, u, X.ownDamage(server, c, u, SCHOOL[self.kind], self.kind == "petrify"), nil, nil, LOGN[self.kind], nil, true)
			if self.kind == "petrify" and u:isAlive() and not X.negImmune(u) then
				if trial then X.Proxy.damage(server, battle, u, u:getAvailableHealth() * X.Proxy.controlRatio(1, 1))
				elseif S.incapacitate(server, battle, c, u, { anim = "h7/fx/h7SanStun", spell = "heroes-memorial.h7:h7AbSanPetrify" }) then X.touch(server); X.log(server, battle, 5, { X.name(c), X.name(u) }, {}) end
			end
		end
	end
	X.refresh(server, battle)
end

function Script:getHealthChange(mechanics, spellTarget)
	local ok, r = pcall(function()
		local battle, c = mechanics:getBattle(), caster(mechanics)
		if c == nil or self.kind == "guard" then return nil end
		local list = self:victims(battle, c, aimHex(spellTarget))
		if self.kind == "feast" then
			return { hpDelta = math.min(math.floor(c:getTotalHealth() * (self.val or 10) / 100) * #list, c:getTotalHealth() - c:getAvailableHealth()), unitsDelta = 0 }
		end
		local hp, dead = 0, 0
		for _, u in ipairs(list) do
			local v, k = X.estimate(u, X.ownDamage(nil, c, u, SCHOOL[self.kind], self.kind == "petrify"))
			hp, dead = hp + v, dead + k
		end
		return { hpDelta = -hp, unitsDelta = -dead }
	end)
	return ok and r or { hpDelta = 0, unitsDelta = 0 }
end

--- The status bar names the target while choosing
local HOVER = { petrify = 29, ravage = 30 }
function Script:describeTargetStep(mechanics, partialTarget, hoveredHex)
	if HOVER[self.kind] == nil or #partialTarget ~= 0 or hoveredHex == nil or not hoveredHex:isValid() then return nil end
	local u = mechanics:getBattle():getUnitByPos(hoveredHex, true)
	if u == nil then return nil end
	return { cursor = "castSpell", text = { append = { "core.bonus." .. X.LOG .. ".description." .. HOVER[self.kind] }, replaceStrings = { X.name(u) } },
		blockedText = { append = { "core.genrltxt.23" } } }
end

return Script
