local Base = require("battleEvent/battleEvent")
local X = require("heroes-memorial.h7:combat/h7CovLib")
local W = require("heroes-memorial.h7:combat/h7WarfareLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Heroes VII Memorial, Cove (7.5): states put on stacks (by hook in h7CovLib), kind:
---   prison    target of Abyssal Prison (val = unit id of the Fangarm): takes Water damage at the start of each round and the Fangarm heals; ends when the Fangarm is dead (at the next round start) or when dispelled
---   mist      Misty Assassination (Reef Fury): until the end of its own next action
---   charmed   Siren Song: val 1 = waiting for it to act for the other side, 2 = just recovered, safe until it has acted once itself

local A = X.A
local K = {}

function Script.free(server, battle, u)
	X.drop(server, battle, u, "h7CovPrison", { "BIND_EFFECT", "H7_COV_PRISON_H7C", "H7_COV_PRISONHEAL_H7C" })
	X.unhook(server, battle, u, "prison")
end
K.prison = { onRoundStart = function(self, server, battle, unit)
	if not X.present(unit) then return end
	local c, per, back = battle:getUnitByID(self.val), X.value(unit, "H7_COV_PRISON_H7C"), X.value(unit, "H7_COV_PRISONHEAL_H7C")
	if c == nil or not X.present(c) or per <= 0 then Script.free(server, battle, unit) return end
	local names, n = { X.name(c), X.name(unit) }, c:getCount()
	local dealt = X.strike(server, battle, c, unit, per * n, "water", "h7CovPrisonTick")
	if dealt <= 0 then return end
	local got = W.heal(server, battle, c, back * n)
	X.log(server, battle, 11, names, { dealt, got })
end }

--- The end of the action in which it was cast does not count
K.mist = {
	onActionFinished = function(self, server, battle, unit, other)
		if not X.turnEnded(server, battle, unit, other, "h7CovMistWait") then return end
		if A.markValue(unit, "h7CovMistNew") ~= nil then A.clearMark(server, battle, unit, "h7CovMistNew") return end
		X.endMist(server, battle, unit)
		X.touch(server)
	end,
	wait = "h7CovMistWait",
}

K.charmed = {
	onActionFinished = function(self, server, battle, unit, other)
		if not X.turnEnded(server, battle, unit, other, "h7CovSirenWait") then return end
		if self.val == 1 then
			X.drop(server, battle, unit, "h7CovCharm", { "HYPNOTIZED" })
			X.hook(server, battle, unit, "charmed", 2)
		else X.unhook(server, battle, unit, "charmed") end
		X.touch(server)
	end,
	onRoundStart = function(self, server, battle, unit)      -- dispelled or expired: clean up
		if self.val == 1 and not X.has(unit, "HYPNOTIZED") then X.unhook(server, battle, unit, "charmed") end
	end,
	wait = "h7CovSirenWait",
}

for _, ev in ipairs({ "onRoundStart", "onActionFinished" }) do
	Script[ev] = function(self, server, battle, unit, other, payload)
		local f = K[self.kind] and K[self.kind][ev]
		if f then
			f(self, server, battle, unit, other, payload or {})
			X.flush(server, battle)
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
