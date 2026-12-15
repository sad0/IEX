-- Host test (IEX issue #3): the Attack Info and Effect Menu popups open beside the cursor and stay on screen;
-- EEex_Menu_IsCursorWithinRect uses screen coordinates. Infinity_GetMousePosition is stubbed as the engine computes it
-- (pointer relative to the top menu as if centred) so the old code fails here.
local SW, SH = 1920, 1080
MOUSE = {960, 540}
TOPW = 0
areas = {}
function Infinity_SetArea(n, x, y, w, h) areas[n] = {x, y, w, h} end
function Infinity_GetScreenSize() return SW, SH end
function Infinity_GetMousePosition() return MOUSE[1] - (SW - TOPW) / 2, MOUSE[2] - (SH - TOPW) / 2 end
EEex_EngineGlobal_CBaldurChitin = setmetatable({}, {__index = function(_, k)
	if k == 'm_ptPointer' then return {x = MOUSE[1], y = MOUSE[2]} end end})
do
	local src = io.open('lua/EEex_Objects.lua'):read('a')
	local a = src:find('function EEex_Menu_GetMousePos', 1, true)
	local b = src:find('-- Game-world point', 1, true)
	local c = src:find('function EEex_Menu_IsCursorWithinRect', 1, true)
	local d = src:find('\nend', c, true)
	assert(load(src:sub(a, b - 1) .. src:sub(c, d + 4)))()
end
local function opt(v) return {get = function() return v end, set = function() end} end
local reg = {}
EEex_Options_Register = function(id, o) reg[id] = o end
EEex_Options_Get = function(id)
	local d = { B3AttackInfo_Enable = 1, B3AttackInfo_FontPoint = 11, B3AttackInfo_OpenWithAttackCursor = 1,
		B3AttackInfo_ShowColumnHeaders = 1, B3EffectMenu_RowCount = 4 }
	if id:find('Keybind') then return opt({ 99 }) end
	return opt(d[id] or 0)
end
local stubClass = setmetatable({}, {__index = function() return {new = function() return {} end} end})
EEex_Options_Option, EEex_Options_KeybindType, EEex_Options_KeybindAccessor = stubClass.a, stubClass.b, stubClass.c
EEex_Options_KeybindLuaStorage, EEex_Options_EditType, EEex_Options_ClampedAccessor = stubClass.d, stubClass.e, stubClass.f
EEex_Options_NumberLuaStorage, EEex_Options_ToggleType, EEex_Options_DisplayEntry = stubClass.g, stubClass.h, stubClass.i
EEex_Options_KeybindWidget, EEex_Options_EditWidget, EEex_Options_ToggleWidget = stubClass.j, stubClass.k, stubClass.l
EEex_Options_AddTab = function() end
EEex_Key_IsDown = function() return true end
EEex_Key_GetFromName = function() return 99 end
IEX_Settings = { eeexIni = { ['attack info module'] = { enable = 1 }, ['effect menu module'] = { enable = 1 } } }
EEex_Modules = {}
EEex_Menu_AddMainFileLoadedListener = function(f) f() end
IEX_MenuLoadFile = function() return true end
IEX_AddListener = function() end
local stack = {}
Infinity_IsMenuOnStack = function(m) return stack[m] end
Infinity_PushMenu = function(m) stack[m] = true end
Infinity_PopMenu = function(m) stack[m] = nil end
Infinity_GetClockTicks = function() return 0 end
local target = { m_id = 1, m_typeAI = { m_EnemyAlly = 255 } }
local member = { m_id = 2 }
EEex_GameObject_GetUnderCursor = function() return target end
EEex_GameObject_IsSprite = function() return true end
EEex_Sprite_IterateSelected = function(f) f(member) end
EEex_Sprite_GetStat = function() return 10 end
EEex_Sprite_GetName = function() return 'Hero' end
EEex_Resource_Demand = function() return nil end
EEex_Utility_IterateCPtrList = function(l, f) f({ m_sourceRes = { get = function() return 'SPWI101' end } }) end
EEex_Menu_IsCursorWithin = function() return false end
Infinity_FetchString = function() return 'x' end
dofile('lua/IEX_Modules.lua')
local fails = 0
local function check(name, cond) print((cond and 'PASS ' or 'FAIL ') .. name) if not cond then fails = fails + 1 end end
for _, case in ipairs({ {960, 540}, {100, 100}, {1900, 1060}, {5, 1075}, {1915, 5} }) do
	MOUSE = case
	IEXModules.effectMenu.open = false
	IEXModules_Tick()
	for _, n in ipairs({ 'B3AttackInfo_Menu_Border', 'B3EffectMenu_Menu_Border' }) do
		local a = areas[n]
		local inside = a and a[1] >= 0 and a[2] >= 0 and a[1] + a[3] <= SW and a[2] + a[4] <= SH
		local dx, dy = a[1] + a[3] / 2 - case[1], a[2] + a[4] / 2 - case[2]
		local near = math.abs(dx) < a[3] / 2 + 40 and math.abs(dy) < a[4] / 2 + 40
		check(string.format('%s mouse %d,%d -> %d,%d %dx%d on screen + near cursor', n, case[1], case[2], a[1], a[2], a[3], a[4]), inside and near)
	end
end
MOUSE = {960, 540}
check('IsCursorWithinRect screen coords', EEex_Menu_IsCursorWithinRect(950, 530, 20, 20) and not EEex_Menu_IsCursorWithinRect(0, 0, 20, 20))
os.exit(fails == 0 and 0 or 1)
