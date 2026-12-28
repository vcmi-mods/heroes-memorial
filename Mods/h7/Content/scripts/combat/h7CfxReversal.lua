local Base = require("battleEvent/battleEvent")
local X = require("heroes-memorial.h7:combat/h7CfxLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Elemental Reversal (ultimate skill of the memorial's Conflux family, given to the whole army by the hero):
---   enemies with a school (innate resistance or immunity) take +val% from the opposing school: air beats water, water beats fire, fire beats earth, earth beats air, light and dark beat each other.
---   does not add up with an existing weakness of the same school, units without a school are not affected, prime has no opposite.
---   spell power +1 per point of hero knowledge, at most +max.
---   done when the battle starts; enemies that appear later are filled in at the start of the next round.

local A = X.A
local COUNTER = { water = "air", fire = "water", earth = "fire", air = "earth", light = "dark", dark = "light" }
local KEY, DONE = "h7CfxReversal", "h7CfxReversalHero"

local function reverse(self, server, battle, unit)
	if not unit:isAlive() or unit:isGhost() or unit:isTurret() or X.has(unit, "SIEGE_WEAPON") then return end
	local fx = {}
	for _, u in ipairs(X.enemies(battle, unit, function(o) return A.markValue(o, KEY) == nil end)) do
		A.setMark(server, battle, u, KEY, 1)
		local any = false
		for _, s in ipairs(X.schoolsOf(u)) do
			local c = COUNTER[s]
			local _, weak = X.innate(u, c)
			if not weak then
				any = true
				X.add(server, battle, u, { type = "SPELL_DAMAGE_REDUCTION", subtype = X.SUB[c], val = -(self.val or 25), hidden = true }, KEY .. "_" .. c)
			end
		end
		if any then
			X.add(server, battle, u, { type = "H7_CFX_REVERSED_H7C", val = self.val or 25 }, KEY)
			X.log(server, battle, 30, { X.name(u) }, { self.val or 25 })
			fx[#fx + 1] = u
		end
	end
	X.anim(server, battle, fx, "h7CfxReversal")
	X.flush(server, battle)
end

--- Spell power sits on one real unit and passes to the hero; done once for the whole army
local function hero(self, server, battle, unit)
	if not unit:isAlive() or not X.realUnit(unit) or A.markValue(unit, DONE) ~= nil then return end
	for _, u in ipairs(X.allies(battle, unit)) do A.setMark(server, battle, u, DONE, 1) end
	local n = math.min(self.max or 5, X.heroStat(unit, "knowledge"))
	if n <= 0 then return end
	X.add(server, battle, unit, { type = "PRIMARY_SKILL", subtype = "primarySkill.spellpower", val = n, propagator = "HERO", hidden = true }, DONE)
	X.log(server, battle, 31, {}, { n })
end

function Script:onBattleStart(server, battle, unit) hero(self, server, battle, unit); reverse(self, server, battle, unit) end
function Script:onRoundStart(server, battle, unit) reverse(self, server, battle, unit) end

return Script
