--- Heroes 7 memorial, new creatures of the seven factions, batch 2 (14 extra creatures): shared helpers. Only used through require("heroes-memorial.h7:combat/h7N75EliteLib"), not registered as a script.
--- Built on h7N75Lib (functions not written here come from it).
---
---   X.lost(…, u, key)               whether it lost anything since last time (by count), and updates the record
---   X.dot(…, src, u, kind, v, n)    damage at the start of each round: shows H7_N75_<KIND>_H7C, settled in h7N75EliteState; n = nil lasts until the battle ends
---   X.soulWard(…, u, acting)        Soul Ward: takes half damage until the end of its next action (acting = it is acting right now, this action does not count)
---   X.charge(…, u)                  Embalming becomes available until the end of the next round
---   X.runeCount(battle, side)       number of runes on the own side: runestones + balance runes
---   X.earthly(u)                    creatures attuned to the earth: forest creatures and creatures immune to earth magic
---   X.sealed(u)                     the Ring of Oblivion is present, no resurrection

local N = require("heroes-memorial.h7:combat/h7N75Lib")
local R = require("heroes-memorial.h7:combat/h7RuneLib")
local Z = require("heroes-memorial.h7:combat/h7dZones")
local EARTH = require("heroes-memorial.h7:combat/h7N75Earth")
local Schools = require("heroes-memorial:lib/memorialSchools")
local X = setmetatable({}, { __index = N })
local A = N.A
X.AB = require("heroes-memorial.h7:spells/h7abLib")
--- Light and Dark: the schools of Tears of Ashan when it is loaded, otherwise the memorial's own
local function current(school) local ids = Schools.ids(school); return ids[#ids] end
X.LIGHT, X.DARK = current("lightSchool"), current("darkSchool")

function X.hook(server, battle, unit, kind, val, turns)
	local key = "h7N75Hook_" .. kind
	X.drop(server, battle, unit, key, { "BATTLE_EVENT_TRIGGER" })
	X.add(server, battle, unit, { type = "BATTLE_EVENT_TRIGGER", subtype = X.MOD .. ":h7N75EliteState", val = val or 0, hidden = true,
		addInfo = { kind = kind } }, key, turns)
end

function X.sealed(u)
	local ok, ring = pcall(function() return u:hasBonuses({ type = "HOTA_RING_OF_OBLIVION" }) end)
	return ok and ring == true
end

function X.lost(server, battle, u, key)
	local n, was = u:isAlive() and u:getCount() or 0, A.markValue(u, key)
	if was == nil or was ~= n + 1 then A.setMark(server, battle, u, key, n + 1) end      -- the marker cannot be 0, so store count + 1
	return was ~= nil and n + 1 < was
end

--- Keeps a heavier one if present, the round counter restarts
local function own(d, spell) return spell and X.bySpell(d, spell) or d end      -- an active cast counts as a spell effect and can be dispelled
function X.dot(server, battle, src, u, kind, amount, turns, spell)
	local show, key = "H7_N75_" .. kind:upper() .. "_H7C", "h7N75Dot_" .. kind
	local v, left = math.max(math.floor(amount), X.value(u, show)), turns and turns + 1 or nil      -- the round counter is reduced before settling each round, so add 1
	X.drop(server, battle, u, key, { show })
	X.add(server, battle, u, own({ type = show, val = v }, spell), key, left)
	X.hook(server, battle, u, kind, src:unitID(), left)
end
function X.undot(server, battle, u, kind)
	X.drop(server, battle, u, "h7N75Dot_" .. kind, { "H7_N75_" .. kind:upper() .. "_H7C" })
	X.unhook(server, battle, u, kind)
end

local SOUL = "h7N75Soul"
function X.soulWard(server, battle, u, acting, spell)
	X.endWard(server, battle, u)
	X.add(server, battle, u, own({ type = "GENERAL_DAMAGE_REDUCTION", subtype = "damageTypeAll", val = 50, hidden = true }, spell), SOUL, 2)
	X.add(server, battle, u, own({ type = "SPELL_DAMAGE_REDUCTION", subtype = "spellSchool.any", val = 50, hidden = true }, spell), SOUL, 2)
	X.add(server, battle, u, own({ type = "H7_N75_SOULWARD_H7C", val = 50 }, spell), SOUL, 2)
	X.hook(server, battle, u, "souled", 0, 2)
	if acting then A.setMark(server, battle, u, "h7N75SoulNew", 1, 1) end
	X.log(server, battle, 44, { X.name(u) }, {})
end
function X.endWard(server, battle, u)
	X.drop(server, battle, u, SOUL, { "GENERAL_DAMAGE_REDUCTION", "SPELL_DAMAGE_REDUCTION", "H7_N75_SOULWARD_H7C" })
	X.unhook(server, battle, u, "souled")
end

function X.charge(server, battle, u)
	X.drop(server, battle, u, "h7N75Embalm", { "H7_N75_EMBALM_H7C" })
	X.add(server, battle, u, { type = "H7_N75_EMBALM_H7C", val = 1 }, "h7N75Embalm", 2)
end
function X.spend(server, battle, u) X.drop(server, battle, u, "h7N75Embalm", { "H7_N75_EMBALM_H7C" }) end

function X.runeCount(battle, side)
	local n = 0
	pcall(function() for _, s in ipairs(R.stones(battle)) do if s:getSide() == side then n = n + 1 end end end)
	pcall(function() if Z.runeCenter(battle, side) ~= nil or #Z.carriers(battle, side) > 0 then n = n + 1 end end)
	return n
end

function X.earthly(u) return EARTH[(X.kindOf(u):gsub("^.*:", ""))] == true end

return X
