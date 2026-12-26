local Base = require("spells/spellEffect")
local X = require("heroes-memorial.h7:combat/h7InfLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Summon Abyssal Worm (Inferno ultimate skill of the Memorial Shrine, hero spell): once per battle, calls an Abyssal Worm (a summon, gone after battle).
---   Hero level L: attack damage 10 x L (Attack and Defense apply as usual); extra health 20 + 35 x L, gone after 3 rounds; Hellish Ruin 15 x L (combat/h7InfWorm)

local CREATURE, SEEN = "heroes-memorial.h7:h7InfernoAbyssalWorm", "h7InfWormSeen"

local function level(mechanics)
	local ok, v = pcall(function() return mechanics:getHeroCaster():getLevel() end)
	return ok and type(v) == "number" and math.max(1, v) or 1
end

function Script:applicableGeneral(mechanics, problem)
	local side = mechanics:getCasterSide()
	for _, u in ipairs(mechanics:getBattle():getUnitsIf(function(o) return o:getSide() == side end)) do
		if X.A.markValue(u, SEEN .. side) ~= nil then problem:addGeneric(mechanics); return false end
	end
	return true
end
function Script:applicableTarget() return true end

function Script:apply(mechanics, server, target)
	local battle, side, lv = mechanics:getBattle(), mechanics:getCasterSide(), level(mechanics)
	local creature = LIBRARY:getCreatureByName(CREATURE)
	if creature == nil then return end
	if X.Proxy.trial(server) then      -- AI evaluation: units cannot be added to an imaginary battlefield, so the value of the summon is booked against the enemy
		X.Proxy.creditSide(server, battle, side, 150 * lv)
		return
	end
	local hex = battle:getAvailableHex(creature, side)
	if hex == nil or not hex:isValid() then return end
	-- The mark is put on the whole battle: stacks that join later carry it too, so it cannot be cast again when the first ones are gone
	server:addBattleBonus(battle, { type = X.A.MARK, val = 1, hidden = true, duration = "ONE_BATTLE", sourceType = "OTHER", stacking = SEEN .. side })
	server:addUnit(battle, { count = 1, type = creature, side = side, position = hex, summoned = true })
	local u = battle:getUnitByPos(hex, true)
	if u == nil then return end
	X.A.setMark(server, battle, u, "h7InfWormLevel", lv)
	local shield, hit = 20 + 35 * lv, 10 * lv
	X.add(server, battle, u, { type = "STACK_HEALTH", val = shield, hidden = true }, "h7InfWormShield", 3)
	X.add(server, battle, u, { type = "H7_INF_SHIELD_H7C", val = shield }, "h7InfWormShield", 3)
	for _, s in ipairs({ "creatureDamageMin", "creatureDamageMax" }) do
		X.add(server, battle, u, { type = "CREATURE_DAMAGE", subtype = s, val = hit, valueType = ENUM.BonusValueType.independentMax, hidden = true }, "h7InfWorm_" .. s)
	end
	local lost = u:getMaxHealth() - u:getFirstHPleft()
	if lost > 0 then local st = u:copy(); st:heal(lost, ENUM.HealLevel.heal, ENUM.HealPower.permanent); server:changeUnit(battle, st, lost) end
	X.log(server, battle, 23, { X.name(u) }, { shield })
	X.anim(server, battle, { u }, "h7InfWormCall", "h7/sf_summon_elemental.ogg")
	X.refresh(server, battle)
end

function Script:describeTargetStep() return nil end

return Script
