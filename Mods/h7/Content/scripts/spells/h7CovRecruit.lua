local Base = require("spells/unitEffect")
local X = require("heroes-memorial.h7:combat/h7CovLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Recruitment (Memorial Sanctum, ultimate of the Cove, hero spell): once per combat, spend Soul Pearls to add creatures to an allied stack, kept after combat.
---   Soul Pearls = number of real enemy stacks that are wiped out right now (summons, clones and war machines do not count)
---   levels 1-3: 1 pearl for 15 creatures, levels 4-6: 2 pearls for 3, level 7 and up: 3 pearls for 1
--- An effect that picks a stack must inherit unitEffect: the targets given by spellEffect only have a hex, no unit

local A, SEEN = X.A, "h7CovRecruitSeen"

local function terms(u)
	local lv = u:creatureLevel()
	if lv <= 3 then return 1, 15 elseif lv <= 6 then return 2, 3 end
	return 3, 1
end
local function fits(battle, side, u)
	if u == nil or u:getSide() ~= side or not X.present(u) or u:isTurret() or not X.realUnit(u) or X.sealed(u) then return false end
	return X.pearls(battle, side) >= (terms(u))
end

function Script:isValidTarget(mechanics, unit) return fits(mechanics:getBattle(), mechanics:getCasterSide(), unit) end
function Script:isReceptive() return true end      -- own troops, immunity does not matter
function Script:applicableGeneral(mechanics, problem)
	local side = mechanics:getCasterSide()
	for _, u in ipairs(mechanics:getBattle():getUnitsIf(function(o) return o:getSide() == side end)) do
		if A.markValue(u, SEEN .. side) ~= nil then problem:addGeneric(mechanics) return false end
	end
	return Base.applicableGeneral(self, mechanics, problem)
end

function Script:apply(mechanics, server, target)
	local battle, side = mechanics:getBattle(), mechanics:getCasterSide()
	for _, d in ipairs(target) do
		local u = d.unit
		if fits(battle, side, u) then
			local cost, n = terms(u)
			if X.Proxy.trial(server) then X.Proxy.credit(server, battle, u, n * X.Proxy.value(u)) return end
			-- the mark lasts for the whole combat: stacks that join later carry it too
			server:addBattleBonus(battle, { type = A.MARK, val = 1, hidden = true, duration = "ONE_BATTLE", sourceType = "OTHER", stacking = SEEN .. side })
			server:healUnit(battle, u, n * u:getMaxHealth(), ENUM.HealLevel.overheal, ENUM.HealPower.permanent)
			X.anim(server, battle, { u }, "h7CovRecruit")
			X.log(server, battle, 16, { X.name(u) }, { n, cost })
			X.refresh(server, battle)
			return
		end
	end
end

function Script:getHealthChange(mechanics, spellTarget)
	local ok, r = pcall(function()
		local u = spellTarget[1] and spellTarget[1].unit
		if not fits(mechanics:getBattle(), mechanics:getCasterSide(), u) then return nil end
		local _, n = terms(u)
		return { hpDelta = n * u:getMaxHealth(), unitsDelta = n, unitType = u:getCreature() }
	end)
	return ok and r or { hpDelta = 0, unitsDelta = 0 }
end

function Script:describeTargetStep(mechanics, partialTarget, hoveredHex)
	if #partialTarget ~= 0 or hoveredHex == nil or not hoveredHex:isValid() then return nil end
	local u = mechanics:getBattle():getUnitByPos(hoveredHex, true)
	local names = { mechanics:getSpell():getNameTextID() }
	if u ~= nil then names[2] = X.name(u) end
	return { cursor = "kadCursorSummon", text = { append = { u and "core.genrltxt.27" or "core.genrltxt.26" }, replaceStrings = names },
		blockedText = { append = { "core.genrltxt.23" } }, healthGainTextID = "vcmi.battleWindow.healValuePreview" }
end

return Script
