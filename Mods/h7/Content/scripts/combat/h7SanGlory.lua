local Base = require("battleEvent/battleEvent")
local X = require("heroes-memorial.h7:combat/h7SanLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Glory of the Sanctuary (Sanctuary ultimate skill of the Memorial Shrine, given by the hero to the whole army):
---   At the start of each round, a val% chance to get a Bubble (8 x hero level + 1, blocks once), and all enemies are marked (until the end of the round).
---   A stack with a Bubble that wounds a marked enemy deals extra damage: 2 per creature at level 1-3, 7 at level 4-6, 18 at level 7.
---   The mark disappears after that enemy is damaged for the first time in the round.
---   Round 1 is handled at battle start (the engine does not fire onRoundStart in round 1 and does not count down turns there, only from round 2, so 1 turn is stored everywhere).

local A, S = X.A, X.S
local KEY, DONE, SHOWN = "h7SanJudge", "h7SanGloryDone", "h7SanGloryShown"
local TIER = { 2, 2, 2, 7, 7, 7, 18 }

local function glory(self, server, battle, unit, n)
	if not unit:isAlive() or unit:isGhost() or unit:isTurret() or X.has(unit, "SIEGE_WEAPON") then return end
	if A.markValue(unit, DONE) ~= nil then return end      -- This round was already handled for the whole side by the first stack in order (the Bubbles appear together, not stack by stack)
	local marked = {}
	for _, u in ipairs(X.enemies(battle, unit, function(o) return not X.has(o, "H7_SAN_JUDGE_H7C") end)) do
		X.add(server, battle, u, { type = "H7_SAN_JUDGE_H7C", val = 1 }, KEY, n)
		X.hook(server, battle, u, "judged", 0, n)
		if A.markValue(u, SHOWN) == nil then A.setMark(server, battle, u, SHOWN, 1); marked[#marked + 1] = u end
	end
	local fx = {}
	for _, u in ipairs(X.allies(battle, unit, function(o) return o:isAlive() and not o:isGhost() and not o:isTurret() and not X.has(o, "SIEGE_WEAPON") end)) do
		A.setMark(server, battle, u, DONE, 1, n)
		if X.bubbleOf(u) > 0 then fx[#fx + 1] = u      -- A Bubble left from the last round is shown again
		elseif A.roll(server, battle, u, X.chance(u, self.val or 75)) and X.bubble(server, battle, u, 8 * X.level(u) + 1, true) then fx[#fx + 1] = u end
	end
	X.anim(server, battle, fx, "h7SanBubble")
	X.anim(server, battle, marked, "h7SanGlory")      -- The "Worthy Opponent" mark of 7.5: each enemy lights up once when first marked
	X.refresh(server, battle)
	X.film(server, battle)
end
function Script:onBattleStart(server, battle, unit) glory(self, server, battle, unit, 1) end
function Script:onRoundStart(server, battle, unit) glory(self, server, battle, unit, 1) end

function Script:onAfterAttack(server, battle, unit, other, payload)
	local wet, n = unit:isAlive() and X.bubbleOf(unit) > 0, unit:getCount()
	for _, e in ipairs(X.hitTargets(battle, unit, payload)) do
		if X.has(e.unit, "H7_SAN_JUDGE_H7C") then
			X.drop(server, battle, e.unit, KEY, { "H7_SAN_JUDGE_H7C" })
			X.unhook(server, battle, e.unit, "judged")
			if wet and e.unit:isAlive() then
				local lv = math.max(1, math.min(7, unit:creatureLevel()))
				X.strike(server, battle, unit, e.unit, TIER[lv] * n, nil, "h7SanGlory", 24)
			end
		end
	end
	X.flush(server, battle)
end

return Script
