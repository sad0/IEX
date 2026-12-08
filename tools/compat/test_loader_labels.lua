-- Host test of the InfinityLoader labels and the router for Skills and Abilities' Favored Soul (no game needed):
--   lua tools/compat/test_loader_labels.lua <IEX repo> <M_MOFSWP.lua of the mod> [linux64|win64]
-- Stubs the C side (EEex_Label as src/core/lua_memory.cpp answers it, IEX_NativeHook_AddListener), loads
-- lua/IEX_AsmSites.lua + lua/IEX_HookRequests.lua, runs the mod's file and its GameState listener, then fires the
-- listeners of itemClassUsable as item_usable.cpp would.
local repo, modFile, platform = arg[1], arg[2], arg[3] or 'linux64'
local fails = 0
local function check(cond, what)
	print((cond and 'PASS ' or 'FAIL ') .. what)
	if not cond then fails = fails + 1 end
end

IEX_Platform = platform
IEX_ImageBase = platform == 'win64' and 0x7FF600000000 or 0x555555554000
local logs = {}
function IEX_Log(s) logs[#logs + 1] = s end
function IEX_RecordMissing(k, m) logs[#logs + 1] = 'missing ' .. k .. ' ' .. m end
-- Baldur.exe bytes at the two pattern places (win64): the patterns themselves.
local image = {}
local function put(rva, hex)
	for i = 1, #hex / 2 do image[rva + i - 1] = tonumber(hex:sub(2 * i - 1, 2 * i), 16) end
end
put(0x271C69, '4889742430895C242888442420E8')
put(0x290252, '4C89742430895C242888442420E8')
function EEex_ReadU8(a) return image[a - IEX_ImageBase] or 0 end
function EEex_Label(name)
	if IEX_AsmEngineLabels[name] then return IEX_ImageBase + IEX_AsmEngineLabels[name] end
	if IEX_AsmAbsoluteLabels[name] then return IEX_AsmAbsoluteLabels[name] end
	error("EEex_Label: unknown label '" .. name .. "'")
end
local listeners = {}
function IEX_NativeHook_AddListener(point, fn)
	listeners[point] = listeners[point] or {}
	table.insert(listeners[point], fn)
	return true
end
function IEX_NativeHook_Enable() return true end
function EEex_FlattenTable(t)
	local out = {}
	for _, v in ipairs(t) do
		if type(v) == 'table' then for _, w in ipairs(v) do out[#out + 1] = w end else out[#out + 1] = v end
	end
	return out
end
local initListeners = {}
function EEex_GameState_AddInitializedListener(f) initListeners[#initListeners + 1] = f end
function EEex_DisableCodeProtection() end
function EEex_EnableCodeProtection() end

dofile(repo .. '/lua/IEX_AsmSites.lua')
dofile(repo .. '/lua/IEX_HookRequests.lua')

check(type(EEex_TryLabel('MOFS-WeaponClassCheck')) == 'number', 'EEex_TryLabel(MOFS-WeaponClassCheck) is a number')
check(type(EEex_TryLabel('MOFS-EquipClassCheck')) == 'number', 'EEex_TryLabel(MOFS-EquipClassCheck) is a number')
check(EEex_TryLabel('SAF-EmpowerRoll') == nil, 'EEex_TryLabel(SAF-EmpowerRoll) is nil (feat turns itself off)')
check(EEex_TryLabel('nothing') == nil, 'EEex_TryLabel(unknown) is nil')

dofile(modFile)
for _, f in ipairs(initListeners) do f() end
check(listeners.itemClassUsable and #listeners.itemClassUsable == 1,
	'one itemClassUsable listener (both requests bind MOFS_CanEquipWeapon once)')
for _, l in ipairs(logs) do print('  log: ' .. l) end

-- The mod's callback receives (sprite, item) as the point gives them; its result decides.
local seen
MOFS_CanEquipWeapon = function(s, item) seen = { s, item }; return s.soul end
local fn = listeners.itemClassUsable and listeners.itemClassUsable[1]
if fn then
	local sprite, item = { soul = true }, { name = 'SW1H04' }
	check(fn(sprite, item) == true and seen[1] == sprite and seen[2] == item, 'Favored Soul: listener says usable')
	check(fn({ soul = false }, item) == false, 'other sprite: listener says no')
	MOFS_CanEquipWeapon = function() error('boom') end
	check(not fn(sprite, item), 'a Lua error in the callback keeps the engine refusal')
end
print(fails == 0 and 'ALL PASS' or (fails .. ' FAIL'))
os.exit(fails == 0 and 0 or 1)
