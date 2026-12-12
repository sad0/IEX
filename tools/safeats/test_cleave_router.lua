-- Host test (no game) of the router for Skills and Abilities' Cleave / Great Cleave under IEX:
--   lua tools/safeats/test_cleave_router.lua [<SAF_CombatFeats.lua of the patched mod>] [linux64|win64]
-- Stubs the C side (EEex_Label as src/core/lua_memory.cpp answers it, IEX_NativeHook_AddListener), loads
-- lua/IEX_AsmSites.lua + lua/IEX_HookRequests.lua, then makes the mod's three requests (EEex_Hook*WithLabels at the
-- SAF-Cleave* labels, as SAF_CombatFeats.install does): each must bind the mod's function on its IEX point, and the
-- two damage observers only for effects carrying the mod's marker (m_effectAmount5 'SAF1' / 'SAF2').
-- With the mod's file, its own install() makes the requests and SAF_CleaveStrike must be IEX_Sprite_WeaponStrike.
local modFile, platform = arg[1], arg[2] or 'linux64'
if modFile == '' then modFile = nil end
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
-- Baldur.exe bytes at the Cleave pattern places (win64): the patterns themselves.
local image = {}
local function put(rva, hex)
	for i = 1, #hex / 2 do image[rva + i - 1] = tonumber(hex:sub(2 * i - 1, 2 * i), 16) end
end
put(0x3B929D, '4889542428488B5424584489642420E8')
put(0x1AD18F, '8B8910010000488D55BF4C89AC24C8000000')
put(0x1AD391, '4589A6140100004C8BAC24C8000000488B4D174833CC')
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
	local function add(v) if type(v) == 'table' then for _, w in ipairs(v) do add(w) end else out[#out + 1] = v end end
	add(t)
	return out
end
function EEex_DisableCodeProtection() end
function EEex_EnableCodeProtection() end
function EEex_GameState_AddInitializedListener() end

dofile('lua/IEX_AsmSites.lua')
dofile('lua/IEX_HookRequests.lua')

for _, l in ipairs({ 'SAF-CleaveMeleeDamage', 'SAF-CleaveDamageStart', 'SAF-CleaveDamageEnd' }) do
	check(type(EEex_TryLabel(l)) == 'number', 'EEex_TryLabel(' .. l .. ') is a number')
end
for _, l in ipairs({ 'SAF-CleaveHitSetup', 'SAF-CleaveDirectionSetup' }) do
	check(EEex_TryLabel(l) == nil, 'EEex_TryLabel(' .. l .. ') is nil (the strike is IEX_Sprite_WeaponStrike)')
end

local MARK1, MARK2 = 0x53414631, 0x53414632
local seen = {}
local function recorder(name) return function(...) seen[#seen + 1] = { name, ... } end end
SAF_TagMelee, SAF_BeforeMeleeDamage, SAF_AfterMeleeDamage = recorder('tag'), recorder('before'), recorder('after')

if modFile then
	-- the mod's own install(), with what it reads from the engine stubbed
	IEX_Sprite_WeaponStrike = function() return 0 end
	SAF_Catalog = { cleave = {} }
	local mem = {}
	CGameEffect = { sizeof = 0x200 }
	local nextPtr = 0x1000
	function EEex_NewUD() local p = nextPtr nextPtr = nextPtr + 0x1000 return setmetatable({ p = p }, { __newindex = function(t, k, v)
		if k == 'm_effectAmount5' then mem[rawget(t, 'p') + 0x6C] = v end end }) end
	function EEex_UDToPtr(u) return rawget(u, 'p') end
	function EEex_FreeUD() end
	function EEex_Read32(a) return mem[a] or 0 end
	function EEex_TryLabelAt() end
	function EEex_Trigger_ParseConditionalString() return {} end
	function EEex_Opcode_AddDeferredListsResolvedListener() end
	-- only the Cleave requests here (Empower / Lingering Song / Hamstring: tools/safeats in the game)
	local tryLabel = EEex_TryLabel
	EEex_TryLabel = function(name) if tostring(name):find('^SAF%-Cleave') then return tryLabel(name) end end
	dofile(modFile)
	local ok, err = pcall(SAF_CombatFeats.install)
	check(ok, 'the mod\'s SAF_CombatFeats.install() runs' .. (ok and '' or (': ' .. tostring(err))))
	check(SAF_CleaveStrike == IEX_Sprite_WeaponStrike, 'SAF_CleaveStrike is IEX_Sprite_WeaponStrike')
	-- install() names the global functions it defines itself; put the recorders back
	SAF_TagMelee, SAF_BeforeMeleeDamage, SAF_AfterMeleeDamage = recorder('tag'), recorder('before'), recorder('after')
else
	local function request(hook, label, fn, guard)
		hook(EEex_Label(label), 0, 8, 8, {}, EEex_FlattenTable({ guard or '', EEex_GenLuaCall(fn, { args = {} }) }))
	end
	request(EEex_HookAfterRestoreWithLabels, 'SAF-CleaveMeleeDamage', 'SAF_TagMelee', 'test rdi, rdi\njz return\n')
	request(EEex_HookBeforeRestoreWithLabels, 'SAF-CleaveDamageStart', 'SAF_BeforeMeleeDamage', 'cmp dword ptr [r14+0x6c], 1396786737\n')
	request(EEex_HookBeforeRestoreWithLabels, 'SAF-CleaveDamageEnd', 'SAF_AfterMeleeDamage', 'cmp dword ptr [r14+0x6c], 1396786737\n')
end

check(listeners.meleeWeaponDamage and #listeners.meleeWeaponDamage == 1, 'one meleeWeaponDamage listener')
check(listeners.damageApplyBefore and #listeners.damageApplyBefore == 1, 'one damageApplyBefore listener')
check(listeners.damageApplyAfter and #listeners.damageApplyAfter == 1, 'one damageApplyAfter listener')
for _, l in ipairs(logs) do print('  log: ' .. l) end

local effect, plain, attacker, target = { m_effectAmount5 = 0 }, { m_effectAmount5 = 0 }, { m_id = 1 }, { m_id = 2 }
local function fire(point, ...) for _, f in ipairs(listeners[point] or {}) do f(...) end end
fire('meleeWeaponDamage', effect, attacker, target)
check(#seen == 1 and seen[1][1] == 'tag' and seen[1][2] == effect and seen[1][3] == attacker and seen[1][4] == target,
	'meleeWeaponDamage -> SAF_TagMelee(effect, attacker, target)')
seen = {}
fire('damageApplyBefore', plain, target) fire('damageApplyAfter', plain, target)
check(#seen == 0, 'unmarked damage effect: the mod\'s observers are not called')
effect.m_effectAmount5 = MARK1
fire('damageApplyBefore', effect, target) fire('damageApplyAfter', effect, target)
check(#seen == 2 and seen[1][1] == 'before' and seen[1][2] == effect and seen[1][3] == target and seen[2][1] == 'after',
	'Cleave-marked effect: SAF_BeforeMeleeDamage then SAF_AfterMeleeDamage(effect, target)')
seen = {}
effect.m_effectAmount5 = MARK2
fire('damageApplyBefore', effect, target)
check(#seen == 1, 'Great Cleave-marked effect reaches SAF_BeforeMeleeDamage')
print(fails == 0 and 'ALL PASS' or (fails .. ' FAIL'))
os.exit(fails == 0 and 0 or 1)
