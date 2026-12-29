--- Heroes VII Memorial, Cove (7.5): shared helpers of the combat scripts. Only used through require("heroes-memorial.h7:combat/h7CovLib"), not registered as a script.
--- Built on h7N75EliteLib (every function not written here is taken from it).
---
---   X.hook / X.unhook       put on and take off a combat event (combat/h7CovState)
---   X.strike(...)           same as h7N75Lib.strike, logs to H7_LOG_COV_H7C
---   X.sailor(u) / X.deep(u) creature with Sea Warfare / sea creature of the Cove
---   X.fallen(battle, pred)  real stacks that are wiped out (summons, clones and war machines do not count)
---   X.pearls(battle, side)  Soul Pearls: how many real enemy stacks are wiped out right now

local N = require("heroes-memorial.h7:combat/h7N75EliteLib")
local X = setmetatable({}, { __index = N })
local A = N.A
X.LOG = "H7_LOG_COV_H7C"

function X.log(server, battle, n, strings, numbers)
	if not server:describeChanges() then return end
	server:appendLog(battle, {
		append = { "core.bonus." .. X.LOG .. ".description." .. n },
		replaceStrings = strings or {},
		replaceNumbers = numbers or {}
	})
end

function X.hook(server, battle, unit, kind, val, turns)
	local key = "h7CovHook_" .. kind
	X.drop(server, battle, unit, key, { "BATTLE_EVENT_TRIGGER" })
	X.add(server, battle, unit, { type = "BATTLE_EVENT_TRIGGER", subtype = X.MOD .. ":h7CovState", val = val or 0, hidden = true,
		addInfo = { kind = kind } }, key, turns)
end
function X.hooked(unit, kind) return A.byStacking(unit, "BATTLE_EVENT_TRIGGER", "h7CovHook_" .. kind):size() > 0 end
function X.unhook(server, battle, unit, kind) X.drop(server, battle, unit, "h7CovHook_" .. kind, { "BATTLE_EVENT_TRIGGER" }) end

--- raw = true: amount already includes the school damage reduction
function X.strike(server, battle, src, t, amount, school, anim, logN, sound, raw)
	if t == nil or not t:isAlive() then return 0, 0 end
	local v = math.floor(amount)
	if school and not raw then v = X.schoolDamage(t, v, school) end
	if v <= 0 then return 0, 0 end
	local names = { X.name(src), X.name(t) }
	if anim then X.anim(server, battle, { t }, anim, sound) end
	local dealt, killed = A.hit(server, battle, t, v)
	dealt, killed = dealt or v, killed or 0
	if logN and dealt > 0 then X.log(server, battle, logN, names, { dealt }) end
	if killed > 0 and server:describeChanges() then A.perish(server, battle, t, killed) end
	return dealt, killed
end

function X.present(u) return u:isAlive() and not u:isGhost() end
function X.sailor(u) return X.has(u, "H7_SEA_WARFARE_H7C") end
function X.deep(u) return X.has(u, "H7_COV_DEEP_H7C") end

function X.fallen(battle, pred)
	return battle:getUnitsIf(function(u) return not u:isAlive() and X.realUnit(u) and (pred == nil or pred(u)) end)
end
function X.pearls(battle, side) return #X.fallen(battle, function(u) return u:getSide() ~= side end) end

--- Misty Assassination: takes no damage, own damage +pct%
local MIST = "h7CovMist"
function X.endMist(server, battle, u)
	X.drop(server, battle, u, MIST, { "INVINCIBLE", "PERCENTAGE_DAMAGE_BOOST", "H7_COV_MIST_H7C" })
	A.clearMark(server, battle, u, "h7CovMistNew")
	X.unhook(server, battle, u, "mist")
end
function X.mist(server, battle, u, pct)
	X.endMist(server, battle, u)
	X.add(server, battle, u, { type = "INVINCIBLE", val = 0, hidden = true }, MIST, 3)
	X.damagePct(server, battle, u, pct, MIST, 3)
	X.add(server, battle, u, { type = "H7_COV_MIST_H7C", val = pct }, MIST, 3)
	X.hook(server, battle, u, "mist", 0, 3)
	A.setMark(server, battle, u, "h7CovMistNew", 1, 1)
end

return X