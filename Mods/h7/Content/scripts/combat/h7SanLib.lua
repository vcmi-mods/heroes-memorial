--- H7 memorial, Sanctuary (7.5): helpers shared by the battle scripts. Only used through require("heroes-memorial.h7:combat/h7SanLib"), not registered as a script.
--- Built on h7InfLib (functions not written here come from it).
---
---   X.strike(…, src, t, amount, school, anim, logN, sound)  one instance of extra damage (school = nil is physical); log parameters {src, target}, {damage}
---   X.bubble(…, u, val)     Bubble: blocks up to val of the next damage, then it is gone (kind = bubble)
---   X.absorb(…, u, amount)  lets the Bubble block first before another script deals damage directly; returns what is left
---   X.bleed(…, src, u)      bleeding: at most 3 layers, 3 turns each, damage at the start of each round (kind = bleed)
---   X.empower(…, u, k, pct, key, show)  raises Attack, Defense, damage, Health, Luck and Morale together until the end of the round
---   X.level(u)              level of the own hero (1 without a hero)
---   X.film(server, battle, skip)  standing Bubble: a faint bubble stays around each stack that has one (skip = do not draw this stack, it is about to move)
---   X.ground(…, list, name)  effect with a disc on the ground: the disc lies under the feet, the rest is played on the unit as usual
---   X.sync / X.flush        waits until the client has finished the previous animations

local I = require("heroes-memorial.h7:combat/h7InfLib")
local L = require("heroes-memorial.h7:combat/h7SLLib")
local X = setmetatable({}, { __index = I })
local A, S = I.A, I.S
X.L, X.LOG, X.LINK = L, "H7_LOG_SAN_H7C", "H7_SHARE_LINK_H7C"
X.LAYERS = 3

function X.log(server, battle, n, strings, numbers)
	if not server:describeChanges() then return end
	server:appendLog(battle, {
		append = { "core.bonus." .. X.LOG .. ".description." .. n },
		replaceStrings = strings or {},
		replaceNumbers = numbers or {}
	})
end

--- Attach a battle event (combat/h7SanState)
function X.hook(server, battle, unit, kind, val, turns)
	local key = "h7SanHook_" .. kind
	X.drop(server, battle, unit, key, { "BATTLE_EVENT_TRIGGER" })
	X.add(server, battle, unit, { type = "BATTLE_EVENT_TRIGGER", subtype = X.MOD .. ":h7SanState", val = val or 0, hidden = true,
		addInfo = { kind = kind } }, key, turns)
end
function X.unhook(server, battle, unit, kind) X.drop(server, battle, unit, "h7SanHook_" .. kind, { "BATTLE_EVENT_TRIGGER" }) end

function X.level(u) return math.max(1, X.value(u, "H7_SAN_LV_H7C")) end

--- count x (lo-hi): above 10 creatures, 10 are sampled and scaled up; server = nil gives the average
function X.dice(server, n, lo, hi)
	if server == nil then return math.floor((lo + hi) / 2 * n) end
	local v = 0
	if n <= 10 then for _ = 1, n do v = v + server:rngInt(lo, hi) end return v end
	for _ = 1, 10 do v = v + server:rngInt(lo, hi) end
	return math.floor(v * n / 10)
end

local AVG = { rngInt = function(_, a, b) return math.floor((a + b) / 2) end }
--- Chance scaled by CHANGECHANCE_BOOST (from an optional skill mod; 0 when absent)
function X.chance(u, pct) return math.min(100, math.floor(pct * (100 + X.value(u, "CHANGECHANCE_BOOST")) / 100 + 0.5)) end
--- Damage of one own normal attack, then reduced by school
function X.ownDamage(server, src, t, school, ranged)
	local v = A.attackDamage(server or AVG, src, t, 100, ranged or false)
	if school and v > 0 then v = A.schoolDamage(t, v, school) end
	return math.floor(v)
end

--- raw = true: the school reduction has already been applied to amount
function X.strike(server, battle, src, t, amount, school, anim, logN, sound, raw)
	if t == nil or not t:isAlive() then return 0, 0 end
	local v = math.floor(amount)
	if school and not raw then v = A.schoolDamage(t, v, school) end
	if v <= 0 then return 0, 0 end
	local names = src:unitID() == t:unitID() and { X.name(t) } or { X.name(src), X.name(t) }      -- Bleeding: only one name in the text
	if anim then X.anim(server, battle, { t }, anim, sound) end
	local dealt, killed = A.hit(server, battle, t, v)
	dealt, killed = dealt or v, killed or 0
	if logN then X.log(server, battle, logN, names, { dealt }) end
	if killed > 0 and server:describeChanges() then A.perish(server, battle, t, killed) end
	return dealt, killed
end

function X.estimate(u, v)
	if v <= 0 then return 0, 0 end
	local first, per, n = u:getFirstHPleft(), u:getMaxHealth(), u:getCount()
	local killed = 0
	if v >= first then killed = math.min(n, 1 + math.floor((v - first) / per)) end
	return math.min(v, u:getAvailableHealth()), killed
end

-- ---- Queueing animations -----------------------------------------------------------------------
-- An effect started together with other changes is not waited for: the client starts the next action early and reports "Unexpected animations state".
-- Placing an invisible obstacle and removing it makes the client wait for all animations before the removal.
local HUD, BLANK = "heroes-memorial.h7:h7SanHud", "h7/fx/h7SanBlank.json"
local dirty = false
local function hud() local ok, sp = pcall(function() return LIBRARY:getSpellByName(HUD) end); return ok and sp or nil end
local function isHud(o) local s = o:getSpell(); return s ~= nil and s:getJsonKey() == HUD end
local function hexAt(battle, x, y)
	local arr = battle:getAllPossibleHexes()
	for i = 1, arr:size() do local h = arr:at(i); if h:getX() == x and h:getY() == y then return h end end
	return nil
end
local function mark(server, battle, sp, pos, corner, anim, hidden)
	server:addObstacle(battle, { pos = pos, obstacleType = ENUM.ObstacleType.spellCreated, spell = sp, casterSpellPower = 1, spellLevel = 0, casterSide = ENUM.BattleSide.attacker,
		turnsRemaining = -1, hidden = hidden, passable = true, nativeVisible = false, trap = false, removeOnTrigger = false, minimalDamage = 0,
		appearSound = "", appearAnimation = BLANK, animation = anim, removalAnimation = "", customSize = { corner } })
end
function X.sync(server, battle)
	if not server:describeChanges() then return end
	local sp, c = hud(), hexAt(battle, 0, 0)
	if sp == nil or c == nil then return end
	mark(server, battle, sp, c, c, BLANK, true)
	for _, o in ipairs(battle:getAllObstacles()) do
		if isHud(o) and o:getPosition():getX() == 0 and o:getPosition():getY() == 0 then server:removeObstacle(battle, o) end
	end
end
function X.anim(server, battle, list, name, sound)
	if #list == 0 or not server:describeChanges() then return end
	dirty = true
	I.anim(server, battle, list, name, sound)
end
-- Discs on the ground: the engine draws effects above the units of the same row, so the disc would cover the legs. It is therefore played on a hex one or two rows above the target;
-- the images are cut for "feet 83 (two rows up: 125) pixels below the image center, 0/22/44 pixels to the left or right" (<name>G? one row up, <name>H? two rows up); the rest is <name>Top.
-- Take the nearest suitable hex; not one with a two-hex stack (the engine would shift the image by half a hex). If none fits (top row, or only two-hex stacks above) the whole image <name> is played.
local KINDS = { [0] = "0", [22] = "L", [-22] = "R", [44] = "1", [-44] = "2" }
local function hexAbove(battle, u)
	local pos = u:getPosition()
	if not pos:isValid() then return nil end
	local function px(x, y) return 44 * x + (y % 2 == 0 and 22 or 0) end      -- Even rows are shifted half a hex to the right
	local two = u:getHexes():size() > 1 and (u:getSide() == ENUM.BattleSide.attacker and -22 or 22) or 0      -- Center line of a two-hex creature
	local c = px(pos:getX(), pos:getY()) + two
	for up = 1, 2 do
		local y = pos:getY() - up
		if y < 0 then return nil end
		for _, dx in ipairs({ 0, 22, -22, 44, -44 }) do
			local x = (c - dx - (y % 2 == 0 and 22 or 0)) / 44
			local h = x == math.floor(x) and x >= 1 and x <= 15 and hexAt(battle, math.floor(x), y) or nil
			if h ~= nil and h:isValid() then
				local by = battle:getUnitByPos(h, false)
				if by == nil or by:getHexes():size() == 1 then return h, (up == 1 and "G" or "H") .. KINDS[dx] end
			end
		end
	end
	return nil
end
function X.ground(server, battle, list, name)
	if #list == 0 or not server:describeChanges() then return end
	local under, order, top, whole = {}, {}, {}, {}
	for _, u in ipairs(list) do
		local h, kind = hexAbove(battle, u)
		if h ~= nil then
			if under[kind] == nil then under[kind] = {}; order[#order + 1] = kind end
			table.insert(under[kind], { hex = h }); top[#top + 1] = u
		else whole[#whole + 1] = u end
	end
	for _, kind in ipairs(order) do
		X.touch(server); server:showBattleAnimation(battle, under[kind], "h7/fx/" .. name .. kind, "", 1.0, true)
	end
	X.anim(server, battle, top, name .. "Top")
	X.anim(server, battle, whole, name)
end
function X.refresh(server, battle)
	if not server:describeChanges() then return end
	server:refreshBattleUnits(battle)
	if dirty then dirty = false; X.sync(server, battle) end
end
function X.touch(server) if server:describeChanges() then dirty = true end end
--- After the event: if effects were played, refresh and wait until they are finished
function X.flush(server, battle) if dirty and server:describeChanges() then X.refresh(server, battle) end end

-- ---- Standing Bubble ---------------------------------------------------------------------------
-- The left edge of an obstacle image is aligned with the left edge of its hex; in the same row it is drawn behind units, from the row below in front of them. So it is placed a little left in the row below;
-- in the lowest row, or when there is no room on the left, a little left in the same row. The obstacle itself only occupies the corner hex (0,0) and can be passed, so it blocks nothing.
local function spot(battle, u)
	local h = u:getPosition()
	if not h:isValid() then return nil end
	local x, y = h:getX(), h:getY()
	local two = u:getCreature():isDoubleWide() and (u:getSide() == ENUM.BattleSide.attacker and -22 or 22) or 0      -- Distance of a two-hex creature's center line from that of its head hex
	local left = y % 2 == 0 and x - 1 or x - 2      -- Even rows are shifted half a hex to the right
	if y < 10 and left >= 0 then return hexAt(battle, left, y + 1), "f" .. math.floor(88 + two) end
	if two < 0 then return hexAt(battle, x - 2, y), "b66" end
	return hexAt(battle, x - 1, y), two > 0 and "b88" or "b66"
end
function X.film(server, battle, skip)
	if not server:describeChanges() then return end
	local sp, c = hud(), hexAt(battle, 0, 0)
	if sp == nil or c == nil then return end
	local want = {}
	for _, u in ipairs(battle:getUnitsIf(function(o) return o:isAlive() and not o:isGhost() and not o:isTurret() and X.bubbleOf(o) > 0 end)) do
		if u:unitID() ~= skip then
			local h, set = spot(battle, u)
			if h ~= nil then want[h:getX() + 100 * h:getY()] = { h, set } end
		end
	end
	for _, o in ipairs(battle:getAllObstacles()) do
		if isHud(o) then
			local p = o:getPosition(); local k = p:getX() + 100 * p:getY()
			if want[k] ~= nil then want[k] = nil else server:removeObstacle(battle, o) end
		end
	end
	local new = false
	for _, w in pairs(want) do new = true; mark(server, battle, sp, w[1], c, "h7/fx/h7SanFilm/" .. w[2] .. ".json", false) end
	if new then dirty = false; X.sync(server, battle) end      -- The client does not wait for the appear animation when an obstacle is placed, only when it is removed
end

-- ---- Bubble ------------------------------------------------------------------------------------
local BUBBLE, BKEY = "H7_SAN_BUBBLE_H7C", "h7SanBubble"
function X.bubbleOf(u) return X.value(u, BUBBLE) end
function X.pop(server, battle, u)
	X.drop(server, battle, u, BKEY, { BUBBLE })
	X.unhook(server, battle, u, "bubble")
end
--- One per stack at a time; a thicker one is not replaced. quiet = true: no animation (the caller plays it once for the whole side)
function X.bubble(server, battle, u, val, quiet)
	val = math.floor(val)
	if val <= 0 or u == nil or not u:isAlive() or X.bubbleOf(u) >= val then return false end
	X.pop(server, battle, u)
	X.add(server, battle, u, { type = BUBBLE, val = val }, BKEY)
	X.hook(server, battle, u, "bubble", val)
	if not quiet then X.anim(server, battle, { u }, "h7SanBubble"); X.film(server, battle) end
	X.log(server, battle, 2, { X.name(u) }, { val })
	return true
end
function X.absorb(server, battle, u, amount)
	local have = X.bubbleOf(u)
	if have <= 0 or amount <= 0 then return amount end
	local n = math.min(have, amount)
	X.pop(server, battle, u)
	X.film(server, battle)
	X.anim(server, battle, { u }, "h7SanBubblePop")
	X.log(server, battle, 3, { X.name(u) }, { n })
	return amount - n
end

-- ---- Guardian ----------------------------------------------------------------------------------
--- The guardian that takes the hit for unit; nil if there is none
function X.guardianOf(battle, unit)
	local id = A.markValue(unit, "h7SanGuardBy")
	if id == nil then return nil end
	local g = battle:getUnitByID(id - 1)
	if g == nil or not g:isAlive() or g:isInvincible() or not X.has(g, "H7_SAN_GUARD_H7C") or g:unitID() == unit:unitID() then return nil end
	return g
end
function X.unguard(server, battle, u)
	A.clearMark(server, battle, u, "h7SanGuardBy")
	X.unhook(server, battle, u, "guarded")
	X.drop(server, battle, u, "h7SanGuarded", { "H7_SAN_GUARDED_H7C", "MORALE", "PRIMARY_SKILL" })
end

--- Directional effects: the defender faces left and uses the mirrored set
function X.dirAnim(c, name) return c:getSide() == ENUM.BattleSide.attacker and name or name .. "L" end

--- Lays a beam from a to b (the beam of Static Petrification in 7.5): one piece per hex, with angle (12 steps) and offset (7 steps) chosen from the true line so the pieces join without steps
function X.arc(server, battle, a, b, name)
	local from, to = a:getPosition(), b:getPosition()
	if not server:describeChanges() or not from:isValid() or not to:isValid() then return end
	local n, all = A.hexDistance(from, to), A.hexTable(battle)
	if n <= 1 then return end
	local px = function(h) return 44 * h:getX() + (h:getY() % 2 == 0 and 22 or 0), 42 * h:getY() end
	local x1, y1 = px(from)
	local x2, y2 = px(to)
	local dx, dy = x2 - x1, y2 - y1
	local deg = 90
	if dx ~= 0 then deg = math.deg(math.atan(-dy / dx)) end      -- Up and to the right on screen is positive; both ends of the beam look the same, so left and right do not matter
	if deg < -82.5 then deg = 90 end
	local ai = math.max(0, math.min(11, math.floor((deg + 75) / 15 + 0.5)))
	local steep = math.abs(ai * 15 - 75) > 45
	local groups, order = {}, {}
	for k = 1, n - 1 do
		local idx = A.lineIndex(from, to, k)
		local h = idx ~= nil and all[idx] or nil
		if h ~= nil then
			local hx, hy = px(h)
			local off = steep and (x1 + dx * (hy - y1) / dy - hx) or (y1 + dy * (hx - x1) / dx - hy)
			local oi = math.max(0, math.min(6, math.floor((off + 24) / 8 + 0.5)))
			if groups[oi] == nil then groups[oi] = {}; order[#order + 1] = oi end
			table.insert(groups[oi], { hex = h })
		end
	end
	for _, oi in ipairs(order) do
		X.touch(server)
		server:showBattleAnimation(battle, groups[oi], "h7/fx/" .. name .. "/a" .. math.floor(ai) .. "_" .. math.floor(oi), "", 1.0, true)
	end
end

-- ---- Bleeding ----------------------------------------------------------------------------------
function X.bleeding(u) return X.has(u, "H7_SAN_BLEED_H7C") end
--- Each layer keeps two marks: damage per round (h7SanBlD) and rounds left (h7SanBlL); only the total is visible
function X.bleedShow(server, battle, u)
	local sum, left = 0, 0
	for i = 1, X.LAYERS do
		local n = A.markValue(u, "h7SanBlL" .. i) or 0
		if n > 0 then sum = sum + (A.markValue(u, "h7SanBlD" .. i) or 0); left = math.max(left, n) end
	end
	X.drop(server, battle, u, "h7SanBleed", { "H7_SAN_BLEED_H7C" })
	if sum > 0 then
		X.add(server, battle, u, { type = "H7_SAN_BLEED_H7C", val = sum }, "h7SanBleed", left + 1)
		if A.byStacking(u, "BATTLE_EVENT_TRIGGER", "h7SanHook_bleed"):size() == 0 then X.hook(server, battle, u, "bleed", 0) end
	else X.unhook(server, battle, u, "bleed") end
	return sum
end
function X.bleed(server, battle, u, dmg, turns)
	local slot, best = 1, 1000
	for i = 1, X.LAYERS do
		local n = A.markValue(u, "h7SanBlL" .. i) or 0
		if n < best then slot, best = i, n end
	end
	A.setMark(server, battle, u, "h7SanBlD" .. slot, math.floor(dmg))
	A.setMark(server, battle, u, "h7SanBlL" .. slot, turns)
	X.bleedShow(server, battle, u)
end

-- ---- Raising everything together ---------------------------------------------------------------
local ETYPES = { "PRIMARY_SKILL", "PERCENTAGE_DAMAGE_BOOST", "STACK_HEALTH", "LUCK", "MORALE" }
function X.calm(server, battle, u, key, show)
	X.drop(server, battle, u, key, ETYPES)
	X.drop(server, battle, u, key, { show })
	if u:isAlive() then X.clampHealth(server, battle, u) end
end
function X.empower(server, battle, u, k, pct, key, show)
	local all, base = ENUM.BonusValueType.percentToAll, ENUM.BonusValueType.percentToBase
	local full = u:getFirstHPleft() >= u:getMaxHealth()
	X.add(server, battle, u, { type = show, val = pct * k }, key, 1)
	for _, s in ipairs({ "attack", "defence" }) do X.add(server, battle, u, { type = "PRIMARY_SKILL", subtype = "primarySkill." .. s, val = pct * k, valueType = all, hidden = true }, key, 1) end
	for _, s in ipairs({ "damageTypeMelee", "damageTypeRanged" }) do X.add(server, battle, u, { type = "PERCENTAGE_DAMAGE_BOOST", subtype = s, val = pct * k, hidden = true }, key, 1) end
	X.add(server, battle, u, { type = "STACK_HEALTH", val = pct * k, valueType = base, hidden = true }, key, 1)
	X.add(server, battle, u, { type = "LUCK", val = k, hidden = true }, key, 1)
	X.add(server, battle, u, { type = "MORALE", val = k, hidden = true }, key, 1)
	local lost = u:getMaxHealth() - u:getFirstHPleft()
	if full and lost > 0 then local st = u:copy(); st:heal(lost, ENUM.HealLevel.heal, ENUM.HealPower.permanent); server:changeUnit(battle, st, lost) end
end

-- ---- Removing spell effects --------------------------------------------------------------------
--- positive = true removes beneficial effects, false harmful ones; returns how many kinds were removed
function X.cleanse(server, battle, u, positive)
	local ids, n = {}, 0
	local list = u:getBonuses({}):filter(function(b)
		if b:getSource() ~= ENUM.BonusSource.spellEffect then return false end
		local id = tostring(b:getSourceID() or "")
		if ids[id] == nil then
			local ok, sp = pcall(function() return LIBRARY:getSpellByName(id) end)
			local hit = false
			if ok and sp ~= nil and not sp:isPersistent() and not sp:isAdventure() then
				if positive then hit = sp:isPositive() else hit = sp:isNegative() end
			end
			ids[id] = hit
			if hit then n = n + 1 end
		end
		return ids[id]
	end)
	if list:size() > 0 then server:removeUnitBonuses(battle, u, list) end
	return n
end

return X
