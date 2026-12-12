-- Host test of lua/IEX_Missing.lua (no game): EEex's asm / JIT names used by SadoEE files are not listed in
-- missing_api.txt (IEX replaces those patches with native hook points), other mods' uses and real gaps still are.
--   lua tools/missingtest/test_missing.lua   (from the repository root, Lua 5.1-5.4)
local written = {}
function IEX_Log() end
function IEX_WriteFile(name, text) written[name] = text end
IEX_EEexNames = { EEex_JITNear = true, EEex_HookIntegrityWatchdog_IgnoreStackSizes = true, EEex_Foo = true }
dofile('lua/IEX_Missing.lua')
local load = loadstring or load
load('local x = EEex_JITNear', '@override/M_SQATKM.lua')()
load('local y = EEex_HookIntegrityWatchdog_IgnoreStackSizes', '@M_SQCONT.lua')()
load('local z = EEex_Foo', '@M_SQX.lua')()
load('local w = EEex_JITNear', '@M_OTHER.lua')()
local probe = load('return EEex_ReadS16', '@M_PSXP7.lua')()
local file = written['missing_api.txt'] or ''
local failed = 0
local function check(what, ok) if not ok then failed = failed + 1 print('FAIL ' .. what) end end
check('stand-in still given', EEex_JITNear ~= nil)
check('non-EEex name reads nil', probe == nil)
check('non-EEex name not listed', not file:find('ReadS16', 1, true))
check('SadoEE JIT use not listed', not file:find('M_SQATKM', 1, true))
check('SadoEE watchdog use not listed', not file:find('Watchdog', 1, true))
check('real gap listed', file:find('EEex_Foo\tM_SQX.lua:1', 1, true) ~= nil)
check('other mod JIT use listed', file:find('EEex_JITNear\tM_OTHER.lua:1', 1, true) ~= nil)
print(failed == 0 and 'missing_api: all passed' or ('missing_api: ' .. failed .. ' failed'))
os.exit(failed == 0 and 0 or 1)
