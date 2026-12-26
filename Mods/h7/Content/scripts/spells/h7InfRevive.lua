local Base = require("heroes-memorial.h7:spells/h7AbRestore")
local X = require("heroes-memorial.h7:combat/h7InfLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Burning Revival (Ruthless Hunter): a friendly stack (alive or dead, not itself) regains per x count health and can be resurrected,
--- but its maximum health is reduced by cut% until the end of the battle. Resurrection first, then the reduction; not reduced twice. Other rules as h7AbRestore (mode = resurrect).

local KEY = "h7InfScorched"

function Script:apply(mechanics, server, target)
	Base.apply(self, mechanics, server, target)
	local u, battle = target[1] and target[1].unit, mechanics:getBattle()
	if u == nil or not u:isAlive() or X.has(u, "H7_INF_SCORCHED_H7C") then return end
	local cut = self.cut or 50
	X.add(server, battle, u, { type = "STACK_HEALTH", val = -cut, valueType = ENUM.BonusValueType.percentToAll, hidden = true }, KEY)
	X.add(server, battle, u, { type = "H7_INF_SCORCHED_H7C", val = cut }, KEY)
	X.clampHealth(server, battle, u)
	X.log(server, battle, 22, { X.name(u) }, { cut })
	X.refresh(server, battle)
end

return Script
