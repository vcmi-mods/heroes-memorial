local Base = require("battleEvent/battleEvent")
local X = require("heroes-memorial.h7:combat/h7N75EliteLib")
local W = require("heroes-memorial.h7:combat/h7WarfareLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Heroes 7 memorial, new creatures of the seven factions, batch 2: states on units (added by hook of h7N75EliteLib, val is the caster's unit id), kind:
---   venom     Devouring Venom (Abyssal Emissary): dark damage at the start of each round until the battle ends; undead and constructs suffer too
---   blood     Fresh Blood (Vampire Prince): dark damage at the start of each round
---   scorch    Aerial Assault (Ancient Emerald Dragon): earth damage at the start of each round
---   regen     Eternal Life (Unicorn): restores health at the start of each round, no resurrection
---   smitten   Heavenly Smite (Divine Priestess): extra light damage on every hit taken
---   caltrop   Caltrops (Anoukis): takes prime damage when it moves itself
---   souled    Soul Ward (Sky Daughter): removed when its next action ends
---   stormy    Forest Storm (Ancient Emerald Dragon): shots have a 20% chance to miss

local A = X.A
local K = {}
local MISS, MKEY = 20, "h7N75Miss"

local function show(kind) return "H7_N75_" .. kind:upper() .. "_H7C" end
local function source(self, battle, unit) return battle:getUnitByID(self.val or 0) or unit end

--- Damage at the start of each round. Removes itself once its display marker is gone (dispelled or expired)
local function drain(kind, school, anim, logN)
	return { onRoundStart = function(self, server, battle, unit)
		if not unit:isAlive() or unit:isGhost() then return end
		local v = X.value(unit, show(kind))
		if v <= 0 then X.unhook(server, battle, unit, kind) return end
		X.strike(server, battle, source(self, battle, unit), unit, v, school, anim, logN)
	end }
end
K.venom = drain("venom", "dark", "h7N75VenomTick", 41)
K.blood = drain("blood", "dark", "h7N75Blood", 42)
K.scorch = drain("scorch", "earth", "h7N75ScorchTick", 43)

K.regen = { onRoundStart = function(self, server, battle, unit)
	if not unit:isAlive() or unit:isGhost() then return end
	local v = X.value(unit, "H7_N75_REGEN_H7C")
	if v <= 0 then X.unhook(server, battle, unit, "regen") return end
	local got = W.heal(server, battle, unit, v)
	if got <= 0 then return end
	X.anim(server, battle, { unit }, "h7N75Regen")
	X.log(server, battle, 50, { X.name(unit) }, { got })
end }

K.smitten = { onAfterAttacked = function(self, server, battle, unit, other, payload)
	local e, v = Script.ownEntry(self, unit, payload), X.value(unit, "H7_N75_SMITTEN_H7C")
	if v <= 0 or not unit:isAlive() or e == nil or (e.damage or 0) <= 0 then return end
	X.strike(server, battle, source(self, battle, unit), unit, v, "light", "h7N75SmiteTick", 33)
end }

K.caltrop = { onAfterMove = function(self, server, battle, unit)
	local v = X.value(unit, "H7_N75_CALTROP_H7C")
	if v <= 0 or not unit:isAlive() then return end
	X.strike(server, battle, source(self, battle, unit), unit, v, "prime", "h7N75BlockTick", 36)
end }

K.souled = {
	onActionFinished = function(self, server, battle, unit, other)
		if not X.turnEnded(server, battle, unit, other, "h7N75SoulWait") then return end
		if A.markValue(unit, "h7N75SoulNew") ~= nil then A.clearMark(server, battle, unit, "h7N75SoulNew") return end
		X.endWard(server, battle, unit)
	end,
	wait = "h7N75SoulWait",
}

local function calm(server, battle, unit) X.drop(server, battle, unit, MKEY, { "GENERAL_ATTACK_REDUCTION", "NO_LUCK" }) end
K.stormy = {
	onBeforeAttack = function(self, server, battle, unit, other, payload)
		calm(server, battle, unit)
		if not payload.ranged or not X.has(unit, "H7_N75_STORMY_H7C") or not A.roll(server, battle, unit, MISS) then return end
		X.add(server, battle, unit, { type = "GENERAL_ATTACK_REDUCTION", val = 100, hidden = true }, MKEY, 1)
		X.add(server, battle, unit, { type = "NO_LUCK", val = 0, hidden = true }, MKEY, 1)
		X.log(server, battle, 47, { X.name(unit) }, {})
	end,
	onAfterAttack = function(self, server, battle, unit) calm(server, battle, unit) end,
}

for _, ev in ipairs({ "onRoundStart", "onAfterMove", "onBeforeAttack", "onAfterAttack", "onAfterAttacked", "onActionFinished" }) do
	Script[ev] = function(self, server, battle, unit, other, payload)
		local f = K[self.kind] and K[self.kind][ev]
		if f then
			f(self, server, battle, unit, other, payload or {})
			if ev ~= "onBeforeAttack" then X.flush(server, battle) end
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
