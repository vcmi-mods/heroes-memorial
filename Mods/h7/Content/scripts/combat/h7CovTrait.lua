local Base = require("battleEvent/battleEvent")
local X = require("heroes-memorial.h7:combat/h7CovLib")
local C = require("heroes-memorial.h7:combat/h7CfxLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Heroes VII Memorial, Cove (7.5): passive abilities of the creatures, kind:
---   cross     Ravenous Crossing (both fish swarms): when it moves itself, each enemy on the way takes val x count Water damage, each stack once per round
---   scavenge  Scavenger (Swarm of Piranhas): when an adjacent stack is wiped out, +val creatures, kept after combat, at most +max per combat
---   command   Command of the Sea (Cabin Boy, Sea Commander): allies with Sea Warfare get Morale +val; several stacks do not add up
---   morale    condition of Noble Strike (Sea Commander): remembers whether the last action was an extra one from Morale
---   blast     Blast Shot (Hammerman, Gunnery Captain): in melee the other enemies in the cone ahead also take Fire damage once
---   hunter    secret ability of the God of the Hunt (both Harpooners): with hero Attack >= need, allies with Sea Warfare get +val% Health
---   abyss     secret ability of the Spirit of the Abyss (both Reef creatures): with hero Power >= need, the sea creatures of the Cove get +val% Health; the two bonuses do not add up
---   siren     Siren Song (Mermaid): a living enemy that hits it in melee is charmed and its next action is ours; the same stack is not charmed twice in a row
---   absorb    Damage Absorption (Leviathan): each time it is damaged, +val% damage, up to +max%, reset after its own attack
---   bulwark   Living Bulwark (Leviathan): at the start of each round adjacent allies get Defense +val until it has acted
---   pearls    Soul Pearls (Sanctum ultimate "Recruitment", on the hero and passed to the whole army): logs the number of pearls when it changes

local A, S = X.A, X.S
local K = {}

local function hurtNow(self, unit, payload)
	local e = Script.ownEntry(self, unit, payload)
	if e == nil then return false end
	if (e.damage or 0) > 0 then return true end
	local ok, lost = pcall(function() return e.unitBefore:getAvailableHealth() - unit:getAvailableHealth() end)
	return ok and lost > 0
end

-- ---- Fish ------------------------------------------------------------------------------------------
local FROM = "h7CovCrossFrom"
K.cross = {
	onBeforeMove = function(self, server, battle, unit)
		local p = X.present(unit) and unit:getPosition() or nil
		if p ~= nil and p:isValid() then A.setMark(server, battle, unit, FROM, A.hexIndex(p) + 1, 1) end
	end,
	onAfterMove = function(self, server, battle, unit)
		local from = A.markValue(unit, FROM)
		if from == nil then return end
		A.clearMark(server, battle, unit, FROM)
		if not X.present(unit) then return end
		local all, stop, list, seen = A.hexTable(battle), unit:getPosition(), {}, {}
		local start = all[from - 1]
		if start == nil or stop == nil then return end
		for i = 1, A.hexDistance(start, stop) - 1 do
			local h = all[A.lineIndex(start, stop, i)]
			local u = h and battle:getUnitByPos(h, true)
			if u ~= nil and not seen[u:unitID()] and S.canHit(battle, unit, u) and A.markValue(u, "h7CovCrossed") == nil then
				seen[u:unitID()] = true
				list[#list + 1] = u
			end
		end
		for _, u in ipairs(list) do
			A.setMark(server, battle, u, "h7CovCrossed", 1, 1)
			X.strike(server, battle, unit, u, (self.val or 1) * unit:getCount(), "water", "h7CovCross", 1)
		end
	end,
}

--- Each wiped-out stack counts once; walking next to an old corpse does not count, it was noted long ago
local FED = "h7CovOnce_scavenge"
local function feast(self, server, battle, unit)
	if not X.present(unit) then return end
	local fed, max, meals = A.markValue(unit, FED) or 0, self.max or 6, 0
	for _, u in ipairs(X.fallen(battle, function(o) return A.markValue(unit, "h7CovSeen" .. o:unitID()) == nil end)) do
		A.setMark(server, battle, unit, "h7CovSeen" .. u:unitID(), 1)
		local p = u:getPosition()
		if p ~= nil and p:isValid() and A.unitDistance(unit, u) <= 1 then meals = meals + 1 end
	end
	if meals == 0 or fed >= max or not X.realUnit(unit) or X.sealed(unit) then return end      -- nothing extra with the Ring of Oblivion around
	local n = math.min(max - fed, meals * (self.val or 2))
	A.setMark(server, battle, unit, FED, fed + n)
	server:healUnit(battle, unit, n * unit:getMaxHealth(), ENUM.HealLevel.overheal, ENUM.HealPower.permanent)
	X.anim(server, battle, { unit }, "h7CovFeast")
	X.log(server, battle, 2, { X.name(unit) }, { n })
	X.touch(server)
end
K.scavenge = { onRoundStart = feast, onActionFinished = feast }

-- ---- Cabin Boy, Sea Commander ----------------------------------------------------------------------
local CMD = "h7CovCommand"
--- Lasts 1 round and is renewed at the start of each; when all who give it are dead it is gone the next round
local function command(self, server, battle, unit)
	if not X.present(unit) then return end
	for _, u in ipairs(X.allies(battle, unit, function(o) return X.sailor(o) and not X.has(o, "H7_COV_COMMAND_H7C") end)) do
		X.add(server, battle, u, { type = "MORALE", val = self.val or 1, hidden = true }, CMD, 1)
		X.add(server, battle, u, { type = "H7_COV_COMMAND_H7C", val = self.val or 1 }, CMD, 1)
	end
end
K.command = { onBattleStart = command, onRoundStart = command }

--- Acting again after having finished an action this round comes from Morale (waiting and casts that do not end the turn do not count); same test as Unstoppable Charge
local ACTS, MORAL = "h7CovActs", "h7CovMoraleAct"
K.morale = {
	onActionFinished = function(self, server, battle, unit, other)
		if not X.turnEnded(server, battle, unit, other, "h7CovMoraleWait") then return end
		local n = A.markValue(unit, ACTS) or 0
		A.setMark(server, battle, unit, ACTS, n + 1, 1)
		if n > 0 then A.setMark(server, battle, unit, MORAL, 1) else A.clearMark(server, battle, unit, MORAL) end
	end,
	wait = "h7CovMoraleWait",
}

-- ---- Hammerman, Gunnery Captain --------------------------------------------------------------------------
K.blast = { onAfterAttack = function(self, server, battle, unit, other, payload)
	if payload.ranged or payload.isCounter or (payload.attackIndex or 0) ~= 0 or not unit:isAlive() then return end
	local main = payload.targets and payload.targets[1]
	local t = other or (main and main.unit)
	if t == nil then return end
	local list, seen = {}, { [t:unitID()] = true }
	for _, h in ipairs(C.cone(battle, unit, t)) do
		local u = battle:getUnitByPos(h, true)
		if u ~= nil and not seen[u:unitID()] and S.canHit(battle, unit, u) then seen[u:unitID()] = true; list[#list + 1] = u end
	end
	for _, u in ipairs(list) do X.strike(server, battle, unit, u, X.ownDamage(server, unit, u, "fire", false), nil, "h7CovBlast", 5, nil, true) end
end }

-- ---- Secret abilities --------------------------------------------------------------------------------
local LORD = "h7CovLord"
local function lord(self, server, battle, unit, stat, pred, logN)
	if not X.present(unit) or not X.secret(unit, stat, self.need or 10) then return end
	local list = X.allies(battle, unit, function(o) return pred(o) and not X.has(o, "H7_COV_LORD_H7C") end)
	for _, u in ipairs(list) do
		X.moreHealth(server, battle, u, self.val or 15, LORD)
		X.add(server, battle, u, { type = "H7_COV_LORD_H7C", val = self.val or 15 }, LORD)
	end
	if #list > 0 then X.log(server, battle, logN, { X.name(unit) }, { self.val or 15 }); X.touch(server) end
end
K.hunter = { onBattleStart = function(self, server, battle, unit) lord(self, server, battle, unit, "attack", X.sailor, 7) end }
K.abyss = { onBattleStart = function(self, server, battle, unit) lord(self, server, battle, unit, "spellpower", X.deep, 8) end }

-- ---- Mermaid ------------------------------------------------------------------------------------------
--- When hit, only note who did it; hypnotise once the whole action is over, so that the stack does not change sides in the middle of an attack
local PEND = "h7CovSirenPend"
local function canCharm(u)
	return X.present(u) and not u:isTurret() and not u:isCommander() and X.living(u) and not X.has(u, "MIND_IMMUNITY") and not X.has(u, "HYPNOTIZED")
		and not X.negImmune(u) and u:getBonusesValue({ type = "LEVEL_SPELL_IMMUNITY" }) < 5 and not X.hooked(u, "charmed")
end
K.siren = {
	onAfterAttacked = function(self, server, battle, unit, other, payload)
		if payload.ranged or payload.isCounter or other == nil or not unit:isAlive() then return end
		if other:getSide() ~= unit:getSide() and canCharm(other) then A.setMark(server, battle, unit, PEND, other:unitID() + 1) end
	end,
	onActionFinished = function(self, server, battle, unit)
		local id = A.markValue(unit, PEND)
		if id == nil then return end
		A.clearMark(server, battle, unit, PEND)
		local u = battle:getUnitByID(id - 1)
		if not unit:isAlive() or u == nil or not canCharm(u) then return end
		X.add(server, battle, u, { type = "HYPNOTIZED", val = 1 }, "h7CovCharm", 2)
		X.hook(server, battle, u, "charmed", 1)
		X.anim(server, battle, { u }, "h7CovCharm")
		X.log(server, battle, 13, { X.name(unit), X.name(u) }, {})
		X.touch(server)
	end,
}

-- ---- Leviathan ----------------------------------------------------------------------------------------
local SOAK, STYPES = "h7CovAbsorb", { "PERCENTAGE_DAMAGE_BOOST", "H7_COV_ABSORB_H7C" }
local function soak(self, server, battle, unit, other, payload)
	if not X.present(unit) or not hurtNow(self, unit, payload) then return end
	local was = X.value(unit, "H7_COV_ABSORB_H7C")
	local now = math.min(self.max or 50, was + (self.val or 10))
	if now <= was then return end
	X.drop(server, battle, unit, SOAK, STYPES)
	X.damagePct(server, battle, unit, now, SOAK)
	X.add(server, battle, unit, { type = "H7_COV_ABSORB_H7C", val = now }, SOAK)
	X.anim(server, battle, { unit }, "h7CovAbsorb")
	X.log(server, battle, 14, { X.name(unit) }, { now })
end
K.absorb = {
	onAfterAttacked = soak, onSpellHit = soak,
	onAfterAttack = function(self, server, battle, unit, other, payload)
		if not payload.isCounter then X.drop(server, battle, unit, SOAK, STYPES) end
	end,
}

local WALL, WTYPES = "h7CovBulwark", { "PRIMARY_SKILL", "H7_COV_BULWARK_H7C" }
local function wall(self, server, battle, unit)
	if not X.present(unit) then return end
	local list = S.adjacentUnits(battle, unit, function(o)
		return o:getSide() == unit:getSide() and X.realUnit(o) and not X.has(o, "H7_COV_BULWARK_H7C")
	end)
	for _, u in ipairs(list) do
		local key = WALL .. unit:unitID()
		X.add(server, battle, u, { type = "PRIMARY_SKILL", subtype = "primarySkill.defence", val = self.val or 14, hidden = true }, key, 1)
		X.add(server, battle, u, { type = "H7_COV_BULWARK_H7C", val = self.val or 14 }, key, 1)
	end
	if #list == 0 then return end
	X.anim(server, battle, list, "h7CovBulwark")
	X.log(server, battle, 15, { X.name(unit) }, { self.val or 14 })
end
K.bulwark = {
	onBattleStart = wall, onRoundStart = wall,      -- the engine does not fire onRoundStart in round 1
	onActionFinished = function(self, server, battle, unit, other)
		if not X.turnEnded(server, battle, unit, other, "h7CovWallWait") then return end
		local key = WALL .. unit:unitID()
		for _, u in ipairs(X.allies(battle, unit, function(o) return X.has(o, "H7_COV_BULWARK_H7C") end)) do X.drop(server, battle, u, key, WTYPES) end
	end,
	wait = "h7CovWallWait",
}

-- ---- Soul Pearls --------------------------------------------------------------------------------------
--- The whole army inherits it, only the stack with the lowest id reports; nothing more once Recruitment was used
K.pearls = { onActionFinished = function(self, server, battle, unit)
	if not X.present(unit) or not server:describeChanges() then return end
	local side = unit:getSide()
	for _, u in ipairs(X.allies(battle, unit)) do if u:unitID() < unit:unitID() then return end end
	local n = X.pearls(battle, side)
	if (A.markValue(unit, "h7CovPearls") or 1) == n + 1 then return end
	A.setMark(server, battle, unit, "h7CovPearls", n + 1)      -- a mark cannot be 0, so it holds the number + 1
	if A.markValue(unit, "h7CovRecruitSeen" .. math.floor(side)) == nil then X.log(server, battle, 17, {}, { n }) end
end }

local QUIET = { onBeforeMove = true }
for _, ev in ipairs({ "onBattleStart", "onRoundStart", "onBeforeMove", "onAfterMove", "onAfterAttack", "onAfterAttacked", "onSpellHit", "onActionFinished" }) do
	Script[ev] = function(self, server, battle, unit, other, payload)
		local f = K[self.kind] and K[self.kind][ev]
		if f then
			f(self, server, battle, unit, other, payload or {})
			if not QUIET[ev] then X.flush(server, battle) end
		end
	end
end
function Script:onWait(server, battle, unit)
	local k = K[self.kind] and K[self.kind].wait
	if k then X.waitHook(server, battle, unit, k) end
end
function Script:onUnitSpellcast(server, battle, unit)
	local k = K[self.kind] and K[self.kind].wait
	if k then A.noteNoSkipCast(server, battle, unit, k) end
end

return Script
