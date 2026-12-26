local Base = require("battleEvent/battleEvent")
local X = require("heroes-memorial.h7:combat/h7SanLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- H7 memorial, Sanctuary: states attached to a stack (by hook in h7SanLib), kind:
---   bubble   Bubble: blocks up to val of the next damage (attacks and spells), then it is gone; it stays while a guardian takes the hit instead
---   guarded  guarded: all attack damage received goes to the guardian (spell damage does not)
---   bleed    bleeding: takes the total of all layers at the start of each round
---   judged   the mark of Glory of the Sanctuary: also disappears when the stack is first damaged by a spell in the round
---   morale   watches the whole field for bad morale (for Resolve of the Unagi): a stack with negative Morale that did nothing in its action had bad morale

local A, S, L = X.A, X.S, X.L
local TAG = { bubble = "SanBubble", guarded = "SanGuard" }
local DID = "h7SanDid"

function Script:onBeforeAttacked(server, battle, unit)
	local k = self.kind
	if k == "guarded" then
		if X.guardianOf(battle, unit) == nil then return end
	elseif k == "bubble" then
		if X.bubbleOf(unit) <= 0 or X.guardianOf(battle, unit) ~= nil then return end
	else return end
	L.preHit(server, battle, unit, TAG[k], X.LINK)
end

local function transfer(server, battle, unit, full)
	local g = X.guardianOf(battle, unit)
	if g == nil or full <= 0 then return full end
	X.anim(server, battle, { g }, "h7SanGuard")
	local gName, uName = X.name(g), X.name(unit)
	local rest = X.absorb(server, battle, g, full)
	local blocked, done, killed = full - rest, 0, 0
	if rest > 0 then done, killed = server:damageUnit(battle, g, rest) end
	X.log(server, battle, 4, { gName, uName }, { done or 0 })
	L.perishLog(server, battle, g, killed or 0)
	return full - blocked - (done or 0)
end

function Script:onAfterAttacked(server, battle, unit, other, payload)
	local k = self.kind
	if TAG[k] == nil then return end
	local dealt, full = L.postHit(server, battle, unit, TAG[k], X.LINK, payload, self)
	if dealt == nil then return end
	if k == "guarded" then
		local g = X.guardianOf(battle, unit)
		local val = g and X.has(g, "H7_SAN_PROBUBBLE_H7C") and 8 * X.level(g) + 1 or 0
		L.settle(server, battle, unit, dealt, transfer(server, battle, unit, full))
		if val > 0 and full > 0 and unit:isAlive() then X.bubble(server, battle, unit, val) end
	else
		L.settle(server, battle, unit, dealt, X.absorb(server, battle, unit, full))
	end
	X.refresh(server, battle)
end

function Script:onSpellHit(server, battle, unit, other, payload)
	if self.kind == "judged" then
		local e = self:ownEntry(unit, payload)
		if e ~= nil and (e.damage or 0) > 0 then
			X.drop(server, battle, unit, "h7SanJudge", { "H7_SAN_JUDGE_H7C" })
			X.unhook(server, battle, unit, "judged")
		end
		return
	end
	if self.kind ~= "bubble" or not unit:isAlive() or X.bubbleOf(unit) <= 0 then return end
	local e = self:ownEntry(unit, payload)
	local before = e and e.unitBefore
	if before == nil then return end
	local lost = before:getAvailableHealth() - unit:getAvailableHealth()
	if lost <= 0 then return end
	local back = lost - X.absorb(server, battle, unit, lost)
	if back > 0 then server:healUnit(battle, unit, back, ENUM.HealLevel.resurrect, ENUM.HealPower.permanent) end
	X.refresh(server, battle)
end

function Script:onRoundStart(server, battle, unit)
	if self.kind ~= "bleed" or not unit:isAlive() or unit:isGhost() then return end
	local sum = 0
	for i = 1, X.LAYERS do
		local n = A.markValue(unit, "h7SanBlL" .. i) or 0
		if n > 0 then
			sum = sum + (A.markValue(unit, "h7SanBlD" .. i) or 0)
			if n > 1 then A.setMark(server, battle, unit, "h7SanBlL" .. i, n - 1)
			else A.clearMark(server, battle, unit, "h7SanBlL" .. i); A.clearMark(server, battle, unit, "h7SanBlD" .. i) end
		end
	end
	X.bleedShow(server, battle, unit)
	if sum <= 0 then return end
	if A.markValue(unit, "h7SanBlFx") == nil then      -- All bleeding stacks on the field are played together instead of one after another
		local fx = {}
		for _, u in ipairs(X.allies(battle, unit, X.bleeding)) do fx[#fx + 1] = u end
		for _, u in ipairs(X.enemies(battle, unit, X.bleeding)) do fx[#fx + 1] = u end
		if #fx == 0 or not X.bleeding(unit) then fx[#fx + 1] = unit end
		for _, u in ipairs(fx) do A.setMark(server, battle, u, "h7SanBlFx", 1, 1) end
		X.anim(server, battle, fx, "h7SanBleed")
	end
	X.strike(server, battle, unit, unit, sum, nil, nil, 1)
	X.flush(server, battle)
end

-- ---- Bad morale --------------------------------------------------------------------------------
local function did(self, server, battle, unit, other, payload)
	if self.kind ~= "morale" or not unit:isAlive() or (payload and payload.isCounter) or A.markValue(unit, DID) ~= nil then return end
	A.setMark(server, battle, unit, DID, 1, 1)
end
Script.onBeforeAttack = did
--- Standing Bubble: a stack takes its bubble down before moving and puts it back on arrival
function Script:onBeforeMove(server, battle, unit, other, payload)
	if self.kind == "bubble" then X.film(server, battle, unit:unitID()) else did(self, server, battle, unit, other, payload) end
end
function Script:onAfterMove(server, battle, unit, other, payload)
	if self.kind == "bubble" then X.film(server, battle) else did(self, server, battle, unit, other, payload) end
end
function Script:onDeath(server, battle, unit) if self.kind == "bubble" then X.film(server, battle) end end
Script.onWait, Script.onDefend, Script.onUnitSpellcast = did, did, did

function Script:onActionFinished(server, battle, unit, other)
	if self.kind == "bubble" then X.film(server, battle) return end      -- Pushed and teleported stacks are corrected here as well
	if self.kind ~= "morale" or other == nil or other:unitID() ~= unit:unitID() then return end
	if A.markValue(unit, DID) ~= nil then A.clearMark(server, battle, unit, DID); return end
	if not unit:isAlive() or unit:isTurret() or X.has(unit, "SIEGE_WEAPON") or X.has(unit, "NOT_ACTIVE") or unit:getMorale() >= 0 then return end
	local once = "h7SanResolved"
	if A.markValue(unit, once) ~= nil then return end
	A.setMark(server, battle, unit, once, 1, 1)
	for _, u in ipairs(X.allies(battle, unit, function(o) return X.has(o, "H7_SAN_RESOLVE_H7C") end)) do
		local pct, key = X.value(u, "H7_SAN_RESOLVE_H7C"), "h7SanResolve|" .. unit:unitID()
		for _, s in ipairs({ "damageTypeMelee", "damageTypeRanged" }) do X.add(server, battle, u, { type = "PERCENTAGE_DAMAGE_BOOST", subtype = s, val = pct, hidden = true }, key, 1) end
		local sum = X.value(u, "H7_SAN_RESOLVED_H7C") + pct
		X.drop(server, battle, u, "h7SanResolve", { "H7_SAN_RESOLVED_H7C" })
		X.add(server, battle, u, { type = "H7_SAN_RESOLVED_H7C", val = sum }, "h7SanResolve", 1)
		X.anim(server, battle, { u }, "h7SanMark")
		X.log(server, battle, 11, { X.name(unit), X.name(u) }, { pct })
	end
	X.refresh(server, battle)
end

return Script
