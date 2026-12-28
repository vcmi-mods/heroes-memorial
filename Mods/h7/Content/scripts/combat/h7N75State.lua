local Base = require("battleEvent/battleEvent")
local X = require("heroes-memorial.h7:combat/h7N75Lib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Heroes 7 memorial, new creatures of the seven factions: states on units (added by hook of h7N75Lib), kind:
---   charged   charged (val = id of the Thunderbird stack): takes air damage at the start of the next round and is slowed until that round ends
---   bramble   Bramble Armour: on expiry, cuts the top creature's health back to the old maximum
---   shielded  Elemental Protection, Dark Guard: attack damage taken passes to the guardian in proportion (magic damage does not)

local A, L = X.A, X.L
local K = {}

K.charged = { onRoundStart = function(self, server, battle, unit)
	X.unhook(server, battle, unit, "charged")
	local v = X.value(unit, "H7_N75_CHARGED_H7C")
	if not unit:isAlive() or unit:isGhost() or v <= 0 then return end
	X.drop(server, battle, unit, "h7N75Charged", { "H7_N75_CHARGED_H7C" })      -- already discharged, only the slow remains
	local src = battle:getUnitByID(self.val) or unit
	X.strike(server, battle, src, unit, v, "air", "h7N75Shock", 12)
end }

K.bramble = { onRoundStart = function(self, server, battle, unit)
	if X.has(unit, "H7_N75_BRAMBLE_H7C") then return end
	X.unhook(server, battle, unit, "bramble")
	if unit:isAlive() then X.clampHealth(server, battle, unit); X.touch(server) end
end }

local function pct(g) local v = X.value(g, "H7_N75_PROTECT_H7C") return v > 0 and v or 90 end      -- Volcanic Golem 90, Black Knight 80
K.shielded = {
	onBeforeAttacked = function(self, server, battle, unit)
		if X.shielderOf(battle, unit) ~= nil and X.guardianOf(battle, unit) == nil then L.preHit(server, battle, unit, "N75Shield", X.LINK) end
	end,
	onAfterAttacked = function(self, server, battle, unit, other, payload)
		local dealt, full = L.postHit(server, battle, unit, "N75Shield", X.LINK, payload, self)
		if dealt == nil then return end
		local g = X.shielderOf(battle, unit)
		local share = g and math.floor(full * pct(g) / 100) or 0
		if share <= 0 then L.settle(server, battle, unit, dealt, full) return end
		local names = { X.name(g), X.name(unit) }
		local take = math.min(share, g:getAvailableHealth())      -- when the golem has too little health left, the excess goes back to the original target
		X.anim(server, battle, { g }, "h7N75Protect")
		local rest = X.absorb(server, battle, g, take)
		local done, killed = 0, 0
		if rest > 0 then done, killed = server:damageUnit(battle, g, rest) end
		X.log(server, battle, 13, names, { done or 0 })
		L.perishLog(server, battle, g, killed or 0)
		L.settle(server, battle, unit, dealt, full - take)
	end,
}

for _, ev in ipairs({ "onRoundStart", "onBeforeAttacked", "onAfterAttacked" }) do
	Script[ev] = function(self, server, battle, unit, other, payload)
		local f = K[self.kind] and K[self.kind][ev]
		if f then
			f(self, server, battle, unit, other, payload or {})
			if ev ~= "onBeforeAttacked" then X.flush(server, battle) end
		end
	end
end

return Script
