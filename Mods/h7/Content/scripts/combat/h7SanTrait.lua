local Base = require("battleEvent/battleEvent")
local X = require("heroes-memorial.h7:combat/h7SanLib")
local W = require("heroes-memorial.h7:combat/h7WarfareLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- H7 memorial, Sanctuary (7.5): passive creature abilities, kind:
---   bleed      Bleeding (Shark Warrior, Wanizame): after damage the target takes val x count at the start of each round for 3 rounds, at most 3 layers; undead and constructs are immune
---   petrify    Petrifying Aura (Naga): at the start of each round, a val% chance to petrify adjacent enemies (no action, no retaliation); immune for 2 rounds afterwards
---   unluck     Misfortune (Water Maiden, Mizu-Onna): wounded enemies get Luck -val for 2 turns
---   sea        Restless Sea (Mizu-Onna): when its turn ends, adjacent friends deal +val% damage until the end of the Mizu-Onna's next turn
---   guardian   Guardian (Ocean Guard, Depth Guard): takes back expired protection (cast in spells/h7SanSkill, guard)
---   seamless   Seamless Support (Ocean Guard, Depth Guard): with hero Defense ≥ need, Health +val%, and Guardian also gives Morale and Defense
---   combo      Combo (Saru No): the 2nd and 3rd attack on the same target deal extra damage; with Combo Master the 2nd heals adjacent friends and the 3rd hits all adjacent enemies
---   comboMaster Combo Master: with hero Knowledge ≥ need, Health +val%
---   blades     Thousand Blades (Ronin, Daimyo): a lucky strike marks the prey until the end of the round; wounding the prey rolls 3 times, each val% to add min-max x count Air damage
---   samurai    Way of the Samurai (Ronin, Daimyo): every loss in the stack gives damage +10% (at most +50%), every two losses Luck +1 (at most +2)
---   resolve    Resolve (Unagi): starts the field-wide watch for bad morale at battle start (resolved in h7SanState, morale)
---   grudge     Grudge (Denki Unagi): after losses in the stack, until the end of the next round, being damaged deals val x count Air damage to adjacent enemies
---   wave       Sword Wave (Bushi Jinja): when shooting, other enemies on the line take min-max x count Air damage each
---   art        Art of War (Bushi Jinja): at the start of each round, per adjacent enemy stack, Attack, Defense, damage, Health, Luck and Morale rise by val% until the end of the round
---   pure       Purity (Umi no Kami): dealing damage removes beneficial spells from the target
---   meditate   Meditation (Daimyo): after waiting, damage +val% and Luck +luck until the next attack; lost on taking damage or at the end of the round
---   anemone    Song of Healing (Anemone, warfare unit): when its action ends, heals all friendly stacks (amount per level in SKILL.anemone of h7WarfareLib)
---   matchless  Matchless (Umi no Kami): at the start of each round, when the top creature has less than 10% health, everything +val% until the end of the round

local A, S = X.A, X.S
local K = {}

K.bleed = { onAfterAttack = function(self, server, battle, unit, other, payload)
	local fx = {}
	for _, e in ipairs(X.hitTargets(battle, unit, payload, true)) do
		if X.living(e.unit) and not X.negImmune(e.unit) then
			if not X.bleeding(e.unit) then fx[#fx + 1] = e.unit end
			X.bleed(server, battle, e.unit, (self.val or 1) * math.max(1, unit:getCount()), self.turns or 3)
		end
	end
	X.anim(server, battle, fx, "h7SanBleed")
end }

K.petrify = { onRoundStart = function(self, server, battle, unit)
	if not unit:isAlive() or unit:isGhost() then return end
	for _, u in ipairs(S.adjacentUnits(battle, unit, function(o) return S.canHit(battle, unit, o) end)) do
		if not X.negImmune(u) and A.roll(server, battle, unit, X.chance(unit, self.val or 30))
			and S.incapacitate(server, battle, unit, u, { anim = "h7/fx/h7SanPetrify" }) then
			X.touch(server)
			X.log(server, battle, 5, { X.name(unit), X.name(u) }, {})
		end
	end
end }

--- Splash when a water bullet hits (PS_Impact_Water_Bullet of 7.5)
local function splash(server, battle, unit, payload)
	if not payload.ranged then return end
	local fx = {}
	for _, e in ipairs(X.hitTargets(battle, unit, payload)) do fx[#fx + 1] = e.unit end
	X.anim(server, battle, fx, "h7SanSplash")
end

K.unluck = { onAfterAttack = function(self, server, battle, unit, other, payload)
	splash(server, battle, unit, payload)
	local fx = {}
	for _, e in ipairs(X.hitTargets(battle, unit, payload, true)) do
		if not X.negImmune(e.unit) and not X.has(e.unit, "H7_SAN_UNLUCK_H7C") then fx[#fx + 1] = e.unit end
	end
	X.anim(server, battle, fx, "h7SanMark")
	for _, e in ipairs(X.hitTargets(battle, unit, payload, true)) do
		if not X.negImmune(e.unit) then
			X.drop(server, battle, e.unit, "h7SanUnluck", { "LUCK", "H7_SAN_UNLUCK_H7C" })
			X.add(server, battle, e.unit, { type = "LUCK", val = -(self.val or 2), hidden = true }, "h7SanUnluck", self.turns or 2)
			X.add(server, battle, e.unit, { type = "H7_SAN_UNLUCK_H7C", val = self.val or 2 }, "h7SanUnluck", self.turns or 2)
			X.log(server, battle, 28, { X.name(unit), X.name(e.unit) }, { self.val or 2 })
		end
	end
end }

-- ---- Restless Sea ------------------------------------------------------------------------------
local SEA = "h7SanSea"
K.sea = {
	onActionFinished = function(self, server, battle, unit, other)
		if not X.turnEnded(server, battle, unit, other, "h7SanSeaWait") then return end
		local mine = SEA .. "|" .. unit:unitID()
		local near = {}
		if unit:isAlive() then
			for _, u in ipairs(S.adjacentUnits(battle, unit, function(o) return o:getSide() == unit:getSide() and not X.has(o, "SIEGE_WEAPON") and not o:isTurret() end)) do near[u:unitID()] = true end
		end
		local fx = {}
		for _, u in ipairs(X.allies(battle, unit)) do
			if near[u:unitID()] or A.markValue(u, mine) ~= nil then
				X.drop(server, battle, u, mine, { "PERCENTAGE_DAMAGE_BOOST", "H7_SAN_SEA_H7C" })
				A.clearMark(server, battle, u, mine)
			end
			if near[u:unitID()] and not X.has(u, "H7_SAN_SEA_H7C") then      -- Several Mizu-Onna stacks do not add up
				A.setMark(server, battle, u, mine, 1)
				for _, s in ipairs({ "damageTypeMelee", "damageTypeRanged" }) do X.add(server, battle, u, { type = "PERCENTAGE_DAMAGE_BOOST", subtype = s, val = self.val or 15, hidden = true }, mine, 2) end
				X.add(server, battle, u, { type = "H7_SAN_SEA_H7C", val = self.val or 15 }, mine, 2)
				fx[#fx + 1] = u
			end
		end
		if #fx > 0 then X.anim(server, battle, fx, "h7SanSea"); X.refresh(server, battle) end
	end,
	wait = "h7SanSeaWait",
}

-- ---- Guardian, secret abilities ----------------------------------------------------------------
local function release(server, battle, unit)
	for _, u in ipairs(X.allies(battle, unit, function(o) return A.markValue(o, "h7SanGuardBy") == unit:unitID() + 1 end)) do X.unguard(server, battle, u) end
	X.drop(server, battle, unit, "h7SanGuard", { "H7_SAN_GUARD_H7C" })
end
K.guardian = {
	onActionFinished = function(self, server, battle, unit, other)
		if not X.turnEnded(server, battle, unit, other, "h7SanGuardWait") or not unit:isAlive() then return end
		if X.has(unit, "H7_SAN_GUARD_H7C") and A.markValue(unit, "h7SanGuardNew") == nil then release(server, battle, unit); X.refresh(server, battle) end
	end,
	onDeath = function(self, server, battle, unit) if not unit:isAlive() then release(server, battle, unit) end end,
	wait = "h7SanGuardWait",
}
local function secret(self, server, battle, unit, stat, show)
	if not unit:isAlive() or X.heroStat(unit, stat) < (self.need or 10) then return end
	X.moreHealth(server, battle, unit, self.val or 20, "h7SanSecret")
	X.add(server, battle, unit, { type = show, val = self.val or 20 }, "h7SanSecret")
	X.log(server, battle, 17, { X.name(unit) }, { self.val or 20 })
	X.refresh(server, battle)
end
K.seamless = { onBattleStart = function(self, server, battle, unit) secret(self, server, battle, unit, "defence", "H7_SAN_SEAMLESS_H7C") end }
K.comboMaster = { onBattleStart = function(self, server, battle, unit) secret(self, server, battle, unit, "knowledge", "H7_SAN_COMBOMASTER_H7C") end }

-- ---- Combo -------------------------------------------------------------------------------------
local function setCombo(server, battle, t, key, stage)
	A.clearMark(server, battle, t, key)
	X.drop(server, battle, t, key, { "H7_SAN_COMBO_H7C" })
	if stage > 0 and t:isAlive() then
		A.setMark(server, battle, t, key, stage, 2)
		X.add(server, battle, t, { type = "H7_SAN_COMBO_H7C", val = stage }, key, 2)
	end
end
K.combo = { onAfterAttack = function(self, server, battle, unit, other, payload)
	if other == nil or not unit:isAlive() then return end
	local ok = false
	for _, e in ipairs(X.hitTargets(battle, unit, payload)) do ok = ok or e.unit:unitID() == other:unitID() end
	if not ok then return end
	local key, n = "h7SanCombo|" .. unit:unitID(), unit:getCount()
	local stage, master = A.markValue(other, key) or 0, X.has(unit, "H7_SAN_COMBOMASTER_H7C")
	if stage == 0 then setCombo(server, battle, other, key, 1); return end
	if stage == 1 then
		setCombo(server, battle, other, key, 2)
		X.strike(server, battle, unit, other, X.dice(server, n, self.min or 7, self.max or 8), nil, "h7SanCombo", 6)
		if master then
			local total, fx = 0, {}
			for _, u in ipairs(S.adjacentUnits(battle, unit, function(o) return o:getSide() == unit:getSide() and W.healable(o, true) end)) do
				local v = W.heal(server, battle, u, (self.heal or 4) * n)
				if v > 0 then total = total + v; fx[#fx + 1] = u end
			end
			if total > 0 then X.anim(server, battle, fx, "h7SanHeal"); X.log(server, battle, 8, { X.name(unit) }, { total }) end
		end
		return
	end
	setCombo(server, battle, other, key, 0)
	local list = { other }
	if master then
		for _, u in ipairs(S.adjacentUnits(battle, unit, function(o) return S.canHit(battle, unit, o) end)) do
			if u:unitID() ~= other:unitID() then list[#list + 1] = u end
		end
	end
	X.anim(server, battle, list, "h7SanCombo")
	for _, u in ipairs(list) do X.strike(server, battle, unit, u, X.dice(server, n, self.min2 or 5, self.max2 or 6), nil, nil, 7) end
end }

-- ---- Thousand Blades ---------------------------------------------------------------------------
K.blades = { onAfterAttack = function(self, server, battle, unit, other, payload)
	if not unit:isAlive() then return end
	local hit = X.hitTargets(battle, unit, payload, true)
	if #hit == 0 then return end
	local key = "h7SanPrey|" .. unit:unitID()
	if other ~= nil and other:isAlive() and S.canHit(battle, unit, other) and A.markValue(other, key) == nil and S.crit(server, battle, unit) then
		A.setMark(server, battle, other, key, 1, 1)
		X.add(server, battle, other, { type = "H7_SAN_PREY_H7C", val = 1 }, key, 1)
		X.anim(server, battle, { other }, "h7SanMark")
		X.anim(server, battle, { unit }, "h7SanCrit")      -- The small water swirl of the critical strike in 7.5
		X.log(server, battle, 9, { X.name(unit), X.name(other) }, {})
	end
	for _, e in ipairs(hit) do
		if A.markValue(e.unit, key) ~= nil then
			for _ = 1, 3 do
				if e.unit:isAlive() and A.roll(server, battle, unit, X.chance(unit, self.val or 20)) then
					X.strike(server, battle, unit, e.unit, X.dice(server, unit:getCount(), self.min or 6, self.max or 8), "air", "h7SanCombo", 10)
				end
			end
		end
	end
end }

-- ---- Way of the Samurai ------------------------------------------------------------------------
local function samurai(self, server, battle, unit)
	if unit:isGhost() or not unit:isAlive() then return end
	local now = unit:getCount()
	local last = A.markValue(unit, "h7SanSamN") or unit:getBaseAmount()
	if last ~= now or A.markValue(unit, "h7SanSamN") == nil then A.setMark(server, battle, unit, "h7SanSamN", now) end
	if now >= last then return end
	local dead = (A.markValue(unit, "h7SanSamDead") or 0) + last - now
	A.setMark(server, battle, unit, "h7SanSamDead", dead)
	local pct, luck, key = math.min(self.max or 50, dead * (self.val or 10)), math.min(2, math.floor(dead / 2)), "h7SanSam"
	if pct == X.value(unit, "H7_SAN_SAMURAI_H7C") then return end
	X.drop(server, battle, unit, key, { "PERCENTAGE_DAMAGE_BOOST", "LUCK", "H7_SAN_SAMURAI_H7C" })
	for _, s in ipairs({ "damageTypeMelee", "damageTypeRanged" }) do X.add(server, battle, unit, { type = "PERCENTAGE_DAMAGE_BOOST", subtype = s, val = pct, hidden = true }, key) end
	if luck > 0 then X.add(server, battle, unit, { type = "LUCK", val = luck, hidden = true }, key) end
	X.add(server, battle, unit, { type = "H7_SAN_SAMURAI_H7C", val = pct }, key)
	X.anim(server, battle, { unit }, "h7SanMark")
	X.log(server, battle, 25, { X.name(unit) }, { pct, luck })
end
K.samurai = { onAfterAttacked = samurai, onAfterAttack = samurai, onSpellHit = samurai, onActionFinished = samurai, onRoundStart = samurai }

-- ---- Resolve, Grudge ---------------------------------------------------------------------------
K.resolve = { onBattleStart = function(self, server, battle, unit)
	if A.byStacking(unit, "BATTLE_EVENT_TRIGGER", "h7SanMorale"):size() > 0 then return end
	server:addBattleBonus(battle, { type = "BATTLE_EVENT_TRIGGER", subtype = X.MOD .. ":h7SanState", val = 0, hidden = true,
		duration = "ONE_BATTLE", sourceType = "OTHER", stacking = "h7SanMorale", addInfo = { kind = "morale" } })
end }

local function grudge(self, server, battle, unit, other, payload)
	if not unit:isAlive() then return end
	local e = Script.ownEntry(self, unit, payload)
	if e == nil or (e.damage or 0) <= 0 then return end
	if X.has(unit, "H7_SAN_GRUDGE_H7C") then
		local near = S.adjacentUnits(battle, unit, function(o) return S.canHit(battle, unit, o) end)
		X.anim(server, battle, near, "h7SanGrudge")
		for _, u in ipairs(near) do
			X.strike(server, battle, unit, u, (self.val or 15) * unit:getCount(), "air", nil, 12)
		end
	end
	if (e.killed or 0) > 0 and unit:isAlive() then
		if not X.has(unit, "H7_SAN_GRUDGE_H7C") then X.anim(server, battle, { unit }, "h7SanMark") end
		X.drop(server, battle, unit, "h7SanGrudge", { "H7_SAN_GRUDGE_H7C" })
		X.add(server, battle, unit, { type = "H7_SAN_GRUDGE_H7C", val = self.val or 15 }, "h7SanGrudge", 2)
	end
end
K.grudge = { onAfterAttacked = grudge, onSpellHit = grudge }

-- ---- Bushi Jinja ----------------------------------------------------------------------------
K.wave = { onAfterAttack = function(self, server, battle, unit, other, payload)
	if not payload.ranged or payload.isCounter or other == nil or not unit:isAlive() then return end
	local from, to = unit:getPosition(), other:getPosition()
	if not from:isValid() or not to:isValid() or A.hexDistance(from, to) <= 0 then return end
	local hexes, seen, list = A.hexTable(battle), { [unit:unitID()] = true, [other:unitID()] = true }, {}
	for k = 1, A.hexDistance(from, to) + 20 do
		local idx = A.lineIndex(from, to, k)
		if idx == nil then break end
		local u = hexes[idx] and battle:getUnitByPos(hexes[idx], true)
		if u ~= nil and not seen[u:unitID()] and S.canHit(battle, unit, u) then seen[u:unitID()] = true; list[#list + 1] = u end
	end
	X.anim(server, battle, list, X.dirAnim(unit, "h7SanGust"))
	for _, u in ipairs(list) do X.strike(server, battle, unit, u, X.dice(server, unit:getCount(), self.min or 6, self.max or 8), "air", nil, 13) end
end }

K.art = { onRoundStart = function(self, server, battle, unit)
	if unit:isGhost() then return end
	X.calm(server, battle, unit, "h7SanArt", "H7_SAN_ART_H7C")
	if not unit:isAlive() then return end
	local n = #S.adjacentUnits(battle, unit, function(o) return S.canHit(battle, unit, o) end)
	if n <= 0 then return end
	X.empower(server, battle, unit, n, self.val or 20, "h7SanArt", "H7_SAN_ART_H7C")
	X.anim(server, battle, { unit }, "h7SanArt")
	X.log(server, battle, 16, { X.name(unit) }, { n * (self.val or 20) })
	X.refresh(server, battle)
end }

-- ---- Umi no Kami -----------------------------------------------------------------------------------
K.pure = { onAfterAttack = function(self, server, battle, unit, other, payload)
	for _, e in ipairs(X.hitTargets(battle, unit, payload, true)) do
		if X.cleanse(server, battle, e.unit, true) > 0 then
			X.ground(server, battle, { e.unit }, "h7SanPure")
			X.log(server, battle, 14, { X.name(unit), X.name(e.unit) }, {})
			X.refresh(server, battle)
		end
	end
end }
-- ---- Meditation of the Daimyo, Anemone ---------------------------------------------------------
local MED, MTYPES = "h7SanMeditate", { "PERCENTAGE_DAMAGE_BOOST", "LUCK", "H7_SAN_MEDITATE_H7C" }
local function wake(self, server, battle, unit)
	if X.has(unit, "H7_SAN_MEDITATE_H7C") then X.drop(server, battle, unit, MED, MTYPES); X.refresh(server, battle) end
end
local function hurt(self, server, battle, unit, other, payload)
	local e = Script.ownEntry(self, unit, payload)
	if e ~= nil and (e.damage or 0) > 0 then wake(self, server, battle, unit) end
end
K.meditate = {
	onWait = function(self, server, battle, unit)
		if not unit:isAlive() then return end
		X.drop(server, battle, unit, MED, MTYPES)
		for _, s in ipairs({ "damageTypeMelee", "damageTypeRanged" }) do X.add(server, battle, unit, { type = "PERCENTAGE_DAMAGE_BOOST", subtype = s, val = self.val or 10, hidden = true }, MED, 1) end
		X.add(server, battle, unit, { type = "LUCK", val = self.luck or 3, hidden = true }, MED, 1)
		X.add(server, battle, unit, { type = "H7_SAN_MEDITATE_H7C", val = self.val or 10 }, MED, 1)
		X.anim(server, battle, { unit }, "h7SanMeditate")
		X.log(server, battle, 26, { X.name(unit) }, { self.val or 10, self.luck or 3 })
		X.refresh(server, battle)
	end,
	onAfterAttack = function(self, server, battle, unit, other, payload) if not payload.isCounter then wake(self, server, battle, unit) end end,
	onAfterAttacked = hurt, onSpellHit = hurt,
}

K.anemone = {
	onActionFinished = function(self, server, battle, unit, other)
		if not X.turnEnded(server, battle, unit, other, "h7SanAnemoneWait") or not unit:isAlive() then return end
		local per, total, fx = W.SKILL.anemone[W.levelOf(unit) or 2], 0, {}
		for _, u in ipairs(X.allies(battle, unit, function(o) return W.healable(o, true) end)) do
			local v = W.heal(server, battle, u, per)
			if v > 0 then total = total + v; fx[#fx + 1] = u end
		end
		if total > 0 then X.anim(server, battle, fx, "h7SanHeal"); X.log(server, battle, 27, { X.name(unit) }, { total }); X.refresh(server, battle) end
	end,
	onAfterAttack = function(self, server, battle, unit, other, payload) splash(server, battle, unit, payload) end,
	wait = "h7SanAnemoneWait",
}

K.matchless = { onRoundStart = function(self, server, battle, unit)
	if unit:isGhost() then return end
	X.calm(server, battle, unit, "h7SanMatchless", "H7_SAN_MATCHLESS_H7C")
	if not unit:isAlive() or unit:getFirstHPleft() * 10 >= unit:getMaxHealth() then return end
	X.empower(server, battle, unit, 1, self.val or 20, "h7SanMatchless", "H7_SAN_MATCHLESS_H7C")
	X.anim(server, battle, { unit }, "h7SanMusou")
	X.log(server, battle, 15, { X.name(unit) }, { self.val or 20 })
	X.refresh(server, battle)
end }

for _, ev in ipairs({ "onBattleStart", "onRoundStart", "onAfterAttack", "onAfterAttacked", "onSpellHit", "onActionFinished", "onDeath" }) do
	Script[ev] = function(self, server, battle, unit, other, payload)
		local f = K[self.kind] and K[self.kind][ev]
		if f then f(self, server, battle, unit, other, payload or {}); X.flush(server, battle) end
	end
end
function Script:onWait(server, battle, unit)
	local t = K[self.kind]
	if t and t.wait then X.waitHook(server, battle, unit, t.wait) end
	if t and t.onWait then t.onWait(self, server, battle, unit) end
end
function Script:onUnitSpellcast(server, battle, unit)
	local k = K[self.kind] and K[self.kind].wait
	if k then A.noteNoSkipCast(server, battle, unit, k) end
end

return Script
