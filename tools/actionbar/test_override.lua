-- Host test of lua/IEX_ActionbarOverride.lua (opcodes 404 / 405), run from the repository root:
-- lua tools/actionbar/test_override.lua. Bars from.
local fails = 0
local function check(cond, what) if not cond then fails = fails + 1 print('FAIL ' .. what) end end
local function mk(s) local b, i = {}, 0 for n in s:gmatch('%d+') do b[i] = tonumber(n) i = i + 1 end return b end
local function str(bar) local t = {} for i = 0, 11 do t[#t + 1] = bar[i] end return table.concat(t, ' ') end

-- stubs
local CONFIG_OF_STATE = { [20] = 18, [21] = 19, [109] = 26, [112] = 29, [113] = 30 }
function IEX_ActionbarConfig(state)
	if state >= 1 and state <= 18 then return state - 1 end
	return CONFIG_OF_STATE[state] or -1
end
local ticks = {}
function IEX_AddListener(name, fn) if name == 'EngineTickDone' then ticks[#ticks + 1] = fn end end
dofile('lua/IEX_ActionbarOverride.lua')

local FIGHTER = '5 27 28 8 7 15 100 14 21 22 23 10'   -- talk, weapons, attack, guard, stop, -, use item, items, abilities
local MAGE = '5 27 28 3 24 25 26 14 21 22 23 10'
local CONTROLLED = '5 27 28 8 7 15 100 14 21 22 23 10'

-- 404: every Guard (7) becomes Stealth (11)
local b = mk(FIGHTER)
check(IEXABO_Apply(b, 2, false, { { op = 404, p1 = 7, p2 = 11, special = 0 } }), '404 changes')
check(str(b) == '5 27 28 8 11 15 100 14 21 22 23 10', '404 fighter: ' .. str(b))
-- 404: several occurrences
b = mk('5 7 7 8 7 15 100 14 21 22 23 10')
IEXABO_Apply(b, 2, false, { { op = 404, p1 = 7, p2 = 12, special = 0 } })
check(str(b) == '5 12 12 8 12 15 100 14 21 22 23 10', '404 all occurrences: ' .. str(b))
-- 404 also on the controlled bar
b = mk(CONTROLLED)
IEXABO_Apply(b, 112, false, { { op = 404, p1 = 8, p2 = 13, special = 0 } })
check(b[3] == 13, '404 controlled bar')
-- 405 special -1 (0xFFFFFFFF as stored): any class bar
b = mk(MAGE)
IEXABO_Apply(b, 1, false, { { op = 405, p1 = 4, p2 = 11, special = 0xFFFFFFFF } })
check(b[4] == 11, '405 -1 mage: ' .. str(b))
-- 405 -1: not the controlled bar of a summon
b = mk(CONTROLLED)
check(not IEXABO_Apply(b, 112, false, { { op = 405, p1 = 4, p2 = 11, special = -1 } }), '405 -1 skips controlled')
-- 405 -1: an IEX class's bar (state 112) counts as a class bar
b = mk(CONTROLLED)
IEXABO_Apply(b, 112, true, { { op = 405, p1 = 4, p2 = 11, special = -1 } })
check(b[4] == 11, '405 -1 IEX class bar')
-- 405 config: mage config 0 only on the mage bar
b = mk(MAGE)
IEXABO_Apply(b, 1, false, { { op = 405, p1 = 3, p2 = 13, special = 0 } })
check(b[3] == 13, '405 config 0 on mage')
b = mk(FIGHTER)
check(not IEXABO_Apply(b, 2, false, { { op = 405, p1 = 3, p2 = 13, special = 0 } }), '405 config 0 not on fighter')
-- 405 config 29 = controlled bar
b = mk(CONTROLLED)
IEXABO_Apply(b, 112, false, { { op = 405, p1 = 1, p2 = 3, special = 29 } })
check(b[1] == 3, '405 config 29 on controlled')
-- 405 bad index ignored
b = mk(MAGE)
check(not IEXABO_Apply(b, 1, false, { { op = 405, p1 = 12, p2 = 3, special = -1 } }), '405 index 12 ignored')
-- lists and group bar untouched
b = mk('31 32 33 34 35 36 37 38 39 40 41 42')
check(not IEXABO_Apply(b, 113, false, { { op = 404, p1 = 31, p2 = 7, special = 0 } }), 'spell list untouched')
b = mk('5 16 17 18 19 20 100 100 100 100 8 7')
check(not IEXABO_Apply(b, 109, false, { { op = 404, p1 = 8, p2 = 11, special = 0 } }), 'group bar untouched')
-- list order: 404 then 405 on the same slot, the later effect wins
b = mk(FIGHTER)
IEXABO_Apply(b, 2, false, { { op = 404, p1 = 7, p2 = 11, special = 0 }, { op = 405, p1 = 4, p2 = 13, special = -1 } })
check(b[4] == 13, 'list order: ' .. str(b))

-- IEX_ActionbarApplyOverrides with a stubbed array and sprite, and the tick refresh
local types = mk(FIGHTER)
local array = { m_nState = 2, m_buttonTypes = { get = function(_, i) return types[i] end, set = function(_, i, v) types[i] = v end } }
local effects = {}
local sprite = { m_timedEffectList = 't', m_equipedEffectList = 'e', m_typeAI = { m_Class = 2 } }
function IEX_IterateList(list, fn) if list == 't' then for _, e in ipairs(effects) do fn(e) end end end
function EEex_Sprite_GetSelected() return sprite end
function EEex_Sprite_GetSelectedID() return 7 end
function EEex_Actionbar_GetArray() return array end
local setStates = 0
function EEex_Actionbar_SetState(state) setStates = setStates + 1 IEX_ActionbarApplyOverrides(array, state) end
local seen = false
function IEX_ActionbarOverridesSeen() return seen end
IEX_ActionbarApplyOverrides(array, 2)
check(str(types) == FIGHTER, 'no effect: bar unchanged')
for _, f in ipairs(ticks) do f() end
check(setStates == 0, 'no 404 seen: no refresh')
effects[1] = { m_effectId = 404, m_effectAmount = 7, m_dWFlags = 11, m_special = 0 }
seen = true
for _, f in ipairs(ticks) do f() end
check(setStates == 1 and types[4] == 11, 'effect added: bar set again (' .. setStates .. ') ' .. str(types))
for _, f in ipairs(ticks) do f() end
check(setStates == 1, 'no change: no second refresh')
effects[1] = nil
types = mk(FIGHTER)  -- what the engine SetState rebuilds
for _, f in ipairs(ticks) do f() end
check(setStates == 2 and types[4] == 7, 'effect gone: bar set again, back to normal')

if fails > 0 then print(fails .. ' failure(s)') os.exit(1) end
print('IEX_ActionbarOverride: all checks passed')
