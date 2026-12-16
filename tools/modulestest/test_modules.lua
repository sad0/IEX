-- Host test (IEX issue #4): the Scale, Hotkey and Invisibility modules, switched on by override/EEex_Modules.lua
-- (IEX_Settings.modulesLua) or EEex.ini; EEex_Keybinds_Cast / CastTwoStep / SelectPortrait; EEex_Menu_Scale*.
-- Engine calls are stubbed: this checks the Lua side only (the native hooks need the game).
local failures = 0
local function check(cond, what)
	if cond then print('PASS ' .. what) else failures = failures + 1 print('FAIL ' .. what) end
end

-- --- engine / IEX stubs ---
local listeners = {}
function IEX_AddListener(name, fn) listeners[name] = listeners[name] or {} table.insert(listeners[name], fn) end
local function fire(name, ...) for _, fn in ipairs(listeners[name] or {}) do fn(...) end end
local logs = {}
function IEX_Log(msg) logs[#logs + 1] = msg end
local clock = 0
function Infinity_GetClockTicks() return clock end
function Infinity_GetScreenSize() return 1365, 768 end
local stack = {}
function Infinity_IsMenuOnStack(m) return stack[m] end
function Infinity_PushMenu(m) stack[m] = true end
function Infinity_PopMenu(m) stack[m] = nil end
function IEX_MenuLoadFile() return true end
function EEex_Menu_AddMainFileLoadedListener(f) f() end
local KEYS = { a = 97, f = 102, q = 113, w = 119, ['1'] = 49, ['Left Shift'] = 1073742049, ['Left Alt'] = 1073742050,
	['Left Ctrl'] = 1073742048 }
function EEex_Key_GetFromName(name) return KEYS[name] or 0 end
function EEex_Key_IsDown() return false end
local keyPressed, keyReleased = {}, {}
function EEex_Key_AddPressedListener(fn) keyPressed[#keyPressed + 1] = fn end
function EEex_Key_AddReleasedListener(fn) keyReleased[#keyReleased + 1] = fn end
local function press(name) for _, fn in ipairs(keyPressed) do fn(KEYS[name]) end end
local function release(name) for _, fn in ipairs(keyReleased) do fn(KEYS[name]) end end

-- options
local registered, tabs = {}, {}
local function newClass() return { new = function(t) return t or {} end } end
EEex_Options_Option = { new = function(t)
	local o = t
	o.value = t.default
	function o:get() return self.value end
	function o:set(v)
		local old = self.value
		self.value = v
		if self.onChange then self.onChange(self, old) end
	end
	return o
end }
for _, n in ipairs({ 'KeybindType', 'KeybindAccessor', 'KeybindLuaStorage', 'EditType', 'ClampedAccessor',
	'NumberLuaStorage', 'ToggleType', 'DisplayEntry', 'KeybindWidget', 'EditWidget', 'ToggleWidget' }) do
	_G['EEex_Options_' .. n] = newClass()
end
function EEex_Options_Register(id, o) registered[id] = o end
function EEex_Options_Get(id) return registered[id] end
function EEex_Options_AddTab(name, fn) tabs[name] = fn end

-- world screen, game objects
worldScreen = {}
e = { GetActiveEngine = function() return worldScreen end }
local readied, internalReadied, selected, unselected = {}, {}, {}, 0
local function buttonList(entries) return { entries = entries } end
function IEX_IterateList(list, fn) for _, d in ipairs(list.entries) do fn(d) end end
local freed = 0
function EEex_Utility_FreeCPtrList() freed = freed + 1 end
local function button(res, count, disabled)
	return { m_abilityId = { m_res = res }, m_count = count, m_bDisabled = disabled and 1 or 0 }
end
local sprite = {
	m_id = 7,
	seeInvisible = 0,
	GetQuickButtons = function(self, kind)
		if kind == 2 then return buttonList({ button('SPWI112', 0), button('SPWI304', 2), button('SPWI510', 1) }) end
		return buttonList({ button('SPIN101', 1) })
	end,
	GetInternalButtonList = function() return buttonList({ button('SPWI212', 1), button('SPWI304', 1) }) end,
	ReadySpell = function(self, data) readied[#readied + 1] = data.m_abilityId.m_res end,
	ReadyOffInternalList = function(self, data) internalReadied[#internalReadied + 1] = data.m_abilityId.m_res end,
	getActiveStats = function(self) return { m_bSeeInvisible = self.seeInvisible } end,
}
function EEex_Sprite_GetSelected() return sprite end
function EEex_GameObject_Get(id) return id == 7 and sprite or nil end
function EEex_GameObject_IsSprite(s) return s == sprite end
function EEex_Sprite_IterateSelected(fn) fn(sprite) end
function EEex_Sprite_GetInPortraitID(i) return i == 1 and 7 or -1 end
EEex_EngineGlobal_CBaldurChitin = {
	m_pObjectGame = {
		UnselectAll = function() unselected = unselected + 1 end,
		SelectCharacter = function(self, id) selected[#selected + 1] = id end,
	},
	cVideo = { pCurrentMode = { nWidth = 1920, nHeight = 1080 } },
}

-- native modules
local scaleCalls = {}
function IEX_UIScale_Set(mode, value) scaleCalls[#scaleCalls + 1] = { mode, value } return true end
function IEX_UIScale_Get() return { available = true } end
local invisOn = nil
function IEX_SetInvisTargets(on) invisOn = on return true end
function IEX_InvisTargetsInfo() return { available = true } end
local hotkeyFileLoaded = false
function EEex_DoFile(name)
	assert(name == 'B3Hotkey')
	hotkeyFileLoaded = true
	B3Hotkey_Cast({ 'Left Shift', 'f' }, 'SPWI304')
	B3Hotkey_Cast({ 'q', 'w' }, 'SPWI510', 'SPWI212')
	B3Hotkey_SelectPortrait({ 'Left Alt', '1' }, 1)
	check(B3Hotkey_Cast({ 'Left Shift', 'nokey' }, 'SPWI304') == false, 'unknown key name refused')
	check(B3Hotkey_Cast({ 'Left Shift' }, 'SPWI304') == false, 'modifier-only hotkey refused')
end

-- Scale, Hotkey and Invisibility on through override/EEex_Modules.lua; Hotkey through EEex.ini as well.
IEX_Settings = {
	eeexIni = { ['hotkey module'] = { enable = 1 } },
	modulesLua = { B3Scale = true, B3Invis = true, B3Timer = false },
}

dofile('lua/IEX_Settings.lua')
check(IEX_ModuleEnabled('B3Scale', 'scale module') == true, 'EEex_Modules.lua true turns a module on')
check(IEX_ModuleEnabled('B3Hotkey', 'hotkey module') == true, 'EEex.ini Enable=1 turns a module on')
check(IEX_ModuleEnabled('B3Timer', 'timer module') == false, 'EEex_Modules.lua false leaves it off')
check(IEX_ModulesAvailableNames.B3Scale and IEX_ModulesAvailableNames.B3Hotkey and IEX_ModulesAvailableNames.B3Invis,
	'the three modules are listed as available')

EEex_Keybinds_FireType = nil
dofile('lua/EEex_Keybinds.lua')
dofile('lua/IEX_Modules.lua')

check(EEex_Modules.B3Scale == true and EEex_Modules.B3Hotkey == true and EEex_Modules.B3Invis == true,
	'EEex_Modules lists the three modules as on (Infinity UI++ checks EEex_Modules.B3Scale)')
check(EEex_Modules.B3Timer == false, 'a module left off stays false')

-- Scale
check(type(B3Scale_SetPercentage) == 'function' and type(B3Scale_SetWidth) == 'function', 'B3Scale API defined')
B3Scale_SetPercentage(0.4)
check(scaleCalls[#scaleCalls][1] == 'percent' and scaleCalls[#scaleCalls][2] == 0.4, 'SetPercentage(0.4) -> percent 0.4')
B3Scale_SetPercentage(3)
check(scaleCalls[#scaleCalls][2] == 1, 'SetPercentage clamps to 1')
B3Scale_SetWidth(1775)
check(scaleCalls[#scaleCalls][1] == 'width' and scaleCalls[#scaleCalls][2] == 1775, 'SetWidth -> width mode')
B3Scale_Reset()
check(scaleCalls[#scaleCalls][1] == 'engine', 'Reset -> engine size')
local n = #scaleCalls
registered.B3Scale_Percentage:set(50)
check(#scaleCalls == n + 1 and scaleCalls[#scaleCalls][1] == 'engine', 'percentage option alone keeps the engine size')
registered.B3Scale_Custom:set(1)
check(scaleCalls[#scaleCalls][1] == 'percent' and scaleCalls[#scaleCalls][2] == 0.5, 'Custom UI Scale on: 50 % applied')
check(tabs.EEex_Options_TRANSLATION_Scale_TabTitle ~= nil, 'Scale tab in the options screen')

-- Hotkey file is loaded once the game state is up
fire('GameStateInitialized')
check(hotkeyFileLoaded, 'B3Hotkey.lua loaded at game start')
local defs = 0
for _ in pairs(EEex_Keybinds_Private_Definitions) do defs = defs + 1 end
check(defs == 3, 'three hotkeys registered (got ' .. defs .. ')')

-- Shift+F casts Fireball (the copy with a count)
press('Left Shift') press('f')
check(readied[#readied] == 'SPWI304', 'Shift+F readies SPWI304')
release('f') release('Left Shift')
-- Q held then W (EEex keybinds: the keys of a sequence stay held): two-step, SPWI510 first, then SPWI212 from the
-- opcode 214 list
press('q') press('w')
check(readied[#readied] == 'SPWI510', 'Q W readies the first spell SPWI510')
release('w') release('q')
fire('ActionbarState', 28, 111)
check(internalReadied[#internalReadied] == 'SPWI212', 'second spell SPWI212 picked from the 214 list')
-- Alt+1 selects portrait 1
press('Left Alt') press('1')
check(unselected == 1 and selected[#selected] == 7, 'Alt+1 selects the creature of portrait 1')
release('1') release('Left Alt')

-- EEex_Keybinds_Cast: no castable copy (count 0) -> false; innate found in the innate list
check(EEex_Keybinds_Cast('SPWI112') == false, 'a spell with no memorized copy is not cast')
check(EEex_Keybinds_Cast('spin101') == true and readied[#readied] == 'SPIN101', 'innate ability cast, resref case ignored')
check(freed >= 3, 'the lists from GetQuickButtons are freed')
-- a late 214 list (after the timeout) is ignored
clock = 0
EEex_Keybinds_CastTwoStep('SPWI510', 'SPWI304')
clock = 5000
local before = #internalReadied
fire('ActionbarState', 28, 111)
check(#internalReadied == before, 'two-step second spell ignored after the timeout')
-- hotkeys do nothing outside the game screen
e.GetActiveEngine = function() return {} end
local r = #readied
press('Left Shift') press('f')
check(#readied == r, 'hotkeys ignored outside the world screen')
release('f') release('Left Shift')
e.GetActiveEngine = function() return worldScreen end

-- Invisibility: the per-frame tick follows m_bSeeInvisible of the selection
IEXModules_Tick()
check(invisOn == false, 'nobody sees invisible: targets off')
sprite.seeInvisible = 1
IEXModules_Tick()
check(invisOn == true and B3Invis_CanSelectedSeeInvis() == true, 'op193 on a selected creature: targets on')
sprite.seeInvisible = 0
IEXModules_Tick()
check(invisOn == false, 'op193 gone: targets off')

-- EEex_Menu_Scale*: raw pixels <-> UI (1920 x 1080 window, UI 1365 x 768)
do
	local src = io.open('lua/EEex_Objects.lua'):read('a')
	local a = src:find('-- Raw screen (window pixel)', 1, true)
	local b = src:find('-- Game-world point', 1, true)
	assert(load(src:sub(a, b - 1)))()
end
local x, y = EEex_Menu_ScaleXY(960, 540)
check(math.abs(x - 682.5) < 0.01 and math.abs(y - 384) < 0.01, 'EEex_Menu_ScaleXY(960, 540) = 682.5, 384')
check(math.abs(EEex_Menu_UnscaleX(EEex_Menu_ScaleX(1234)) - 1234) < 1e-9, 'Unscale(Scale(x)) = x')

if failures > 0 then
	for _, l in ipairs(logs) do print('  log: ' .. l) end
	error(failures .. ' check(s) failed')
end
print('modules: all checks passed')
