-- Host test of lua/EEex_Options.lua (issue IEX#2): options registered while the engine has no INI functions yet
-- (IEX_Main.lua time) get their Baldur.lua value once the UI is up, on screen (working value) and live.
-- Run from the repository root: lua tools/optionstest/test_options_restart.lua
local fails = 0
local function check(cond, what) if not cond then fails = fails + 1 print('FAIL ' .. what) end end

-- engine stubs: no Infinity_GetINIValue at load, as in the game
local mainLoaded = {}
function EEex_Menu_AddMainFileLoadedListener(fn) mainLoaded[#mainLoaded + 1] = fn end
function IEX_Log() end
local eeexIni = { ['empty container module'] = { Enable = '1' } }
function IEX_ReadINIFile(path, section, key) local s = eeexIni[section] return s and s[key] end
function IEX_WriteINIFile(path, section, key, value) eeexIni[section] = eeexIni[section] or {} eeexIni[section][key] = value return true end

dofile('lua/EEex_Options.lua')

local changes = {}
local function opt(id, default, section, key, storageClass, accessor)
	return EEex_Options_Register(id, EEex_Options_Option.new({
		default = default,
		type = EEex_Options_ToggleType.new(),
		accessor = accessor or EEex_Options_ClampedAccessor.new({ min = 0, max = 1000 }),
		storage = (storageClass or EEex_Options_NumberLuaStorage).new({ section = section, key = key }),
		onChange = function(o, old) changes[#changes + 1] = { id, old, o:get() } end,
	}))
end
local path = opt('Path', 0, 'IEX', 'Pathfinding Redux')
local fps = opt('ShowFps', 0, 'IEX', 'Show FPS')
local limit = opt('Limit', 144, 'EEex', 'Uncap FPS Limit')
local cursor = opt('Cursor', 1, 'EEex Modules', 'Attack Info Open With Attack Cursor')
local unsaved = opt('Unsaved', 1, 'IEX', 'Never Saved')
local key = EEex_Options_Register('Key', EEex_Options_Option.new({ default = { 92 }, type = EEex_Options_KeybindType.new(),
	accessor = EEex_Options_KeybindAccessor.new(),
	storage = EEex_Options_KeybindLuaStorage.new({ section = 'IEX', key = 'Options Key' }) }))
local early = EEex_Options_Register('Early', EEex_Options_Option.new({ default = 0,
	accessor = EEex_Options_ClampedAccessor.new({ min = 0, max = 1 }),
	storage = EEex_Options_NumberINIStorage.new({ path = 'EEex.ini', section = 'empty container module', key = 'Enable' }) }))

-- before the INI functions exist: defaults stand in, EEex.ini options are read at once
check(limit:get() == 144, 'limit default before INI')
check(cursor:get() == 1, 'cursor default before INI')
check(early:get() == 1, 'EEex.ini option read early')

-- the engine's INI functions arrive with the values the player saved
local baldur = { IEX = { ['Pathfinding Redux'] = 1, ['Show FPS'] = 1, ['Options Key'] = '304+93' },
	EEex = { ['Uncap FPS Limit'] = 60 }, ['EEex Modules'] = { ['Attack Info Open With Attack Cursor'] = 0 } }
function Infinity_GetINIValue(section, key, default)
	local s = baldur[section]
	local v = s and s[key]
	if v == nil then return default end
	return tonumber(v) or 0
end
function Infinity_GetINIString(section, key, default)
	local s = baldur[section]
	local v = s and s[key]
	if v == nil then return default end
	return tostring(v)
end
function Infinity_SetINIValue(section, key, value) baldur[section] = baldur[section] or {} baldur[section][key] = value end
for _, fn in ipairs(mainLoaded) do fn() end

check(path:get() == 1 and path:_getWorkingValue() == 1, 'Allied Pass-Through on after restart')
check(fps:get() == 1 and fps:_getWorkingValue() == 1, 'Show FPS on after restart')
check(limit:get() == 60 and limit:_getWorkingValue() == 60, 'FPS limit 60 after restart')
check(cursor:get() == 0 and cursor:_getWorkingValue() == 0, 'Open With Attack Cursor off after restart')
check(unsaved:get() == 1, 'unsaved option keeps its default')
local k = key:get()
check(type(k) == 'table' and k[1] == 304 and k[2] == 93, 'key binding read after restart')

-- onChange(option, nil) ran again for the options whose value changed, not for the others
local seen = {}
for _, c in ipairs(changes) do if c[2] == nil then seen[c[1]] = (seen[c[1]] or 0) + 1 end end
check(seen.Limit == 2 and seen.Cursor == 2 and seen.Path == 2, 'onChange(nil) again for changed values')
check(seen.Unsaved == 1, 'onChange(nil) once for an unchanged value')

-- a toggle widget on screen shows the stored value
local entry = EEex_Options_DisplayEntry.new({ optionID = 'Path', widget = EEex_Options_ToggleWidget.new() })
entry.widget:_onShowBeforeLayout()
check(entry.widget.toggleState == true, 'toggle drawn on')

-- changing and saving still works, and a later restart reads it back
cursor:set(1)
check(baldur['EEex Modules']['Attack Info Open With Attack Cursor'] == 1, 'cursor saved')

-- an option registered after the INI functions exist is read at once
local late = opt('Late', 144, 'EEex', 'Uncap FPS Limit')
check(late:get() == 60, 'late registration reads Baldur.lua')

if fails == 0 then print('options restart: all passed') os.exit(0) end
print(fails .. ' failure(s)') os.exit(1)
