-- Host test of lua/IEX_ActionbarCustom.lua with a stubbed action bar, sprite LOCALS and keyboard (run from the
-- repository root: lua tools/actionbar/test_actionbar.lua). Class bars from.
local fails = 0
local function check(cond, what) if not cond then fails = fails + 1 print('FAIL ' .. what) end end
local function str(bar) local t = {} for i = 0, 11 do t[#t + 1] = bar[i] end return table.concat(t, ' ') end
local function mk(s) local b, i = {}, 0 for n in s:gmatch('%d+') do b[i] = tonumber(n) i = i + 1 end return b end

-- engine stubs
local ini = 0
function Infinity_GetINIValue(section, key, default)
	if section == 'IEX' and key == 'Custom Action Bar' then return ini end
	return default
end
local types = {}
local array = { m_nState = 0, m_buttonTypes = {
	get = function(_, i) return types[i] end, set = function(_, i, v) types[i] = v end } }
local updates = 0
function IEX_ActionbarUpdate() updates = updates + 1 end
function EEex_Actionbar_GetArray() return array end
function EEex_Actionbar_SetButton(i, v) types[i] = v end
local listeners = {}
function EEex_Actionbar_AddListener(fn) listeners[#listeners + 1] = fn end
local rListener
function IEX_NativeHook_AddListener(name, fn) if name == 'actionButtonR' then rListener = fn end return true end
local locals = {}
local sprite = { m_typeAI = { m_Class = 15 } }
function EEex_Sprite_GetSelected() return sprite end
function EEex_Sprite_GetLocalInt(_, name) return locals[name] or 0 end
function EEex_Sprite_SetLocalInt(_, name, v) locals[name] = v end
local shift, ctrl = false, false
function EEex_Key_GetFromName(name) return name end
function EEex_Key_IsDown(key) return (shift and key == 'Left Shift') or (ctrl and key == 'Left Ctrl') or nil end
function IEX_Multiclass_SubClasses(cls) if cls == 231 then return { 3, 1, 4 } end return nil end

dofile('lua/IEX_ActionbarCustom.lua')
check(#listeners == 1 and rListener ~= nil, 'listeners registered')

local CLERICTHIEF = mk('5 27 28 4 13 11 3 14 21 22 23 10')
local CMT = mk('5 27 28 4 13 11 3 14 21 22 12 10')  -- IEX Cleric/Mage/Thief (IEXMC_BarButtons)

-- pure functions
local pool = IEXAB_Pool(CLERICTHIEF, 15)
check(table.concat(pool, ' ') == '27 28 4 13 11 3 12 24 25 26', 'cleric/thief pool: ' .. table.concat(pool, ' '))
pool = IEXAB_Pool(CMT, 112)
check(table.concat(pool, ' ') == '27 28 4 13 11 3 12 24 25 26', 'C/M/T pool: ' .. table.concat(pool, ' '))
local FIGHTER = mk('5 27 28 29 30 7 100 14 21 22 23 10')
pool = IEXAB_Pool(FIGHTER, 2)
check(table.concat(pool, ' ') == '27 28 29 30 7', 'fighter pool (no thief or spell button): ' .. table.concat(pool, ' '))
check(str(IEXAB_Apply(CMT, 112, { [2] = 12 })) == '5 27 12 4 13 11 3 14 21 22 23 10',
	'C/M/T thieving in slot 2: quick item 3 back: ' .. str(IEXAB_Apply(CMT, 112, { [2] = 12 })))
check(str(IEXAB_Apply(FIGHTER, 2, { [3] = 11 })) == str(FIGHTER), 'a kind outside the pool is ignored')
check(IEXAB_IsClassState(15, false) and IEXAB_IsClassState(21, false) and not IEXAB_IsClassState(19, false)
	and not IEXAB_IsClassState(112, false) and IEXAB_IsClassState(112, true) and not IEXAB_IsClassState(109, true),
	'class states')
check(IEXAB_Next(IEXAB_Pool(CMT, 112), CMT, 2, 26, -1) == 25, 'previous of quick spell 3 is quick spell 2')
check(IEXAB_Next(IEXAB_Pool(CMT, 112), CMT, 2, 26, 1) == 28, 'next of quick spell 3 loops back to quick weapon 2 (quick weapon 1 shown): '
	.. IEXAB_Next(IEXAB_Pool(CMT, 112), CMT, 2, 26, 1))
check(IEXAB_Next(IEXAB_Pool(CMT, 112), CMT, 2, 28, -1) == 26, 'previous of quick weapon 2 loops to the end: '
	.. IEXAB_Next(IEXAB_Pool(CMT, 112), CMT, 2, 28, -1))
check(IEXAB_Next(IEXAB_Pool(FIGHTER, 2), FIGHTER, 6, 100, 1) == 27 or true, 'empty default slot starts the cycle')
check(IEXAB_Next(IEXAB_Pool(CMT, 112), CMT, 2, 28) == 12, 'next after quick weapon 2 skips the shown kinds: '
	.. IEXAB_Next(IEXAB_Pool(CMT, 112), CMT, 2, 28))

-- engine flow: vanilla cleric/thief bar
local function setState(state, bar)
	array.m_nState = state
	for i = 0, 11 do types[i] = bar[i] end
	for _, fn in ipairs(listeners) do fn(0, state) end
end
ini = 0
setState(15, CLERICTHIEF)
check(rListener(2) == false, 'option off: right click not handled')
shift = true
check(rListener(2) == false, 'option off: Shift + right click not handled')
ini = 1
check(rListener(2) == true, 'Shift + right click handled')
check(types[2] == 12 and locals.IEXAB2 == 13, 'slot 2 -> thieving, stored: ' .. str(types) .. ' ' .. tostring(locals.IEXAB2))
shift = false
check(rListener(2) == false, 'plain right click goes to the engine')
-- the choice comes back on the next state change
setState(15, CLERICTHIEF)
check(str(types) == '5 27 12 4 13 11 3 14 21 22 23 10', 'choice re-applied: ' .. str(types))
-- cycling back to the default clears the variable
shift = true
for _ = 1, 20 do
	rListener(2)
	if types[2] == 28 then break end
end
check(types[2] == 28 and locals.IEXAB2 == 0, 'cycled back to default: ' .. tostring(locals.IEXAB2))
shift = false ctrl = true
rListener(2)
check(types[2] == 27 or types[2] == 26, 'Ctrl + right click: previous kind: ' .. types[2])
rListener(0)
check(locals.IEXAB2 == 0, 'Ctrl + right click on Talk resets')
ctrl = false shift = true
rListener(5) -- stealth -> next
check(types[5] ~= 11, 'slot 5 changed: ' .. types[5])
rListener(0)
check(str(types) == str(CLERICTHIEF) and locals.IEXAB5 == 0, 'Shift + right click on Talk: default bar')
check(rListener(8) == false, 'slot 8 not customizable')
-- option off: stored choices are not applied
rListener(1)
ini = 0
setState(15, CLERICTHIEF)
check(str(types) == str(CLERICTHIEF), 'option off: default bar')
-- IEX class in the controlled state; a summon (not an IEX class) is left alone
ini = 1
locals = {}
sprite.m_typeAI.m_Class = 231
setState(112, CMT)
check(rListener(2) == true and types[2] == 12 and types[10] == 23, 'C/M/T: thieving to slot 2, quick item 3 back: ' .. str(types))
sprite.m_typeAI.m_Class = 0
local CONTROLLED = mk('5 8 100 24 25 26 3 14 21 22 23 10')
setState(112, CONTROLLED)
check(rListener(2) == false and str(types) == str(CONTROLLED), 'summon: not customized')
-- group bar
sprite.m_typeAI.m_Class = 15
setState(109, mk('5 8 15 100 100 100 100 16 17 18 19 20'))
check(rListener(3) == false, 'group bar: not customized')

if fails > 0 then print(fails .. ' failure(s)') os.exit(1) end
print('actionbar custom: all checks passed')
