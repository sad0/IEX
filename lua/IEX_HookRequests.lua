--[[
Router: EEex_Hook* / EEex_JITAt requests of mods written for EEex's x64 asm API -> IEX native hook points.

IEX has no assembler / JIT. The EEex_Hook* functions here are inert stand-ins: nothing is assembled, written or
executed. A request names a patch address (the mod's EEex 2.7.3 Windows x64 address, used only as a key) and asm
text; the only thing read from the text is the Lua function its EEex_GenLuaCall names. The address is looked up
in IEX_AsmSites (lua/IEX_AsmSites.lua, generated from the corpus catalogue by tools/compat/asm_sites.py; see
docs/NATIVE_HOOK_POINTS.md): a site IEX implements activates its hook point (src/core/hook_points.h) and binds
the named callback as a listener, its arguments / result translated by the site's binding:
  args  'idN' object id of the point's argument N (-1 for nil), 'argN' argument N as is, 'ptrN' address of
        argument N, 'objN' argument N (engine object)
  ret   'number': a number replaces the engine value (a non-number counts 0, as EEex's GenLuaCall reads it);
        a Lua error or a missing function keeps the engine value
        'boolean': the callback's truth; 'none'
  switch: the request is a pure asm patch: the point is turned on (IEX_NativeHook_Enable)
  bridge: the point needs data the request does not carry (SadoEE bridge, lua/IEX_NativeHooks.lua, binds it)
Unknown sites, and known sites whose point IEX does not implement, are logged once ("not supported natively:
<mod> <address>") and recorded in IEX/missing_api.txt. EEex_JITNear / EEex_JITNearAsLuaFunction stay undefined
(the missing-API trap): their result is code a mod would jump to, and IEX has none to give.
--]]

IEX_HookRequests = IEX_HookRequests or { bound = {}, logged = {}, standIns = {} }
local R = IEX_HookRequests
R.bound = R.bound or {}
R.logged = R.logged or {}
R.standIns = R.standIns or {}

local CALL_MARK = '\0IEXLUACALL:'

-- EEex_GenLuaCall(name, options) -> asm text. Here: a text that only carries the function name.
function EEex_GenLuaCall(name, options)
	return { CALL_MARK .. tostring(name) }
end

-- EEex_FlattenTable comes from EEex_Utility.lua (EEex's one-level behaviour); findCall below walks any depth.

EEex_LuaCallReturnType = EEex_LuaCallReturnType or { Boolean = 1, Number = 2 }
EEex_HookIntegrityWatchdogRegister = EEex_HookIntegrityWatchdogRegister or {
	RAX = 'RAX', RBX = 'RBX', RCX = 'RCX', RDX = 'RDX', RSI = 'RSI', RDI = 'RDI', RBP = 'RBP', RSP = 'RSP',
	R8 = 'R8', R9 = 'R9', R10 = 'R10', R11 = 'R11', R12 = 'R12', R13 = 'R13', R14 = 'R14', R15 = 'R15',
}

local function findCall(v, depth)
	if depth > 8 then return nil end
	if type(v) == 'string' then
		if v:sub(1, #CALL_MARK) == CALL_MARK then return v:sub(#CALL_MARK + 1) end
	elseif type(v) == 'table' then
		for i = 1, #v do
			local n = findCall(v[i], depth + 1)
			if n then return n end
		end
	end
	return nil
end

-- The requesting mod: the Lua file that called the stand-in (called from the stand-in itself).
local function requester()
	local info
	-- skip C frames (a mod may call the stand-in through pcall)
	for level = 3, 6 do
		info = debug and debug.getinfo and debug.getinfo(level, 'S')
		if not info or info.what ~= 'C' then break end
	end
	if not info then return '?' end
	local src = tostring(info.short_src or info.source or '?'):gsub('^@', '')
	return src:match('([^/\\]+)$') or src
end

-- Windows: a mod may compute its address from the image base; the table keys use the default base 0x140000000.
local function key(address)
	local base = IEX_ImageBase
	if IEX_Platform == 'win64' and type(base) == 'number' and base ~= 0x140000000 and address >= base and
			address < base + 0x2000000 then
		return address - base + 0x140000000
	end
	return address
end

-- Hex text of an address (Lua 5.2's %X takes 32-bit values only).
local function hex(a)
	if a < 0 or a ~= math.floor(a) then return tostring(a) end
	local hi, lo = math.floor(a / 4294967296), a % 4294967296
	return hi > 0 and string.format('0x%X%08X', hi, lo) or string.format('0x%X', lo)
end

local labelSites
local function siteOf(address)
	local s = IEX_AsmSites and IEX_AsmSites[address]
	if s then return s end
	if not labelSites then
		labelSites = {}
		for _, l in ipairs(IEX_AsmLabelSites or {}) do
			local ok, a = pcall(function() return EEex_Label(l.label) end)
			if ok and type(a) == 'number' and a ~= 0 then labelSites[key(a + l.offset)] = l end
		end
	end
	return labelSites[address]
end

local function unsupported(kind, address, mod, fn, why)
	local k = (mod .. ' ' .. hex(address))
	if R.logged[k] then return end
	R.logged[k] = true
	IEX_Log(string.format('[hooks] not supported natively: %s %s (%s%s)%s', mod, hex(address), kind,
		fn and (', ' .. fn) or '', why and (': ' .. why) or ''))
	if IEX_RecordMissing then IEX_RecordMissing(kind .. '(' .. hex(address) .. ')', mod) end
end

-- Argument translation of a binding: a function (point args...) -> callback args.
local function idOf(v)
	if v == nil then return -1 end
	if type(v) == 'number' then return v end
	local ok, id = pcall(function() return v.m_id end)
	return ok and id or -1
end

local function ptrOf(v)
	if v == nil then return 0 end
	if type(v) == 'number' then return v end
	return (IEX_Address and IEX_Address(v)) or 0
end

local function translator(spec)
	local ops = {}
	for i, a in ipairs(spec or {}) do
		local what, n = a:match('^(%a+)(%d+)$')
		ops[i] = { what, tonumber(n) }
	end
	return function(...)
		local out = {}
		for i, op in ipairs(ops) do
			local v = (select(op[2], ...))
			if op[1] == 'id' then v = idOf(v) elseif op[1] == 'ptr' then v = ptrOf(v) end
			out[i] = v
		end
		return out, #ops
	end
end

local unpack = table.unpack or unpack

-- A binding's `when` = { 'argN', field, value, value... }: the mod's asm guard of the request (a field of the point's
-- argument N must hold one of the values), which IEX checks before calling the mod's function.
local function guard(when)
	if not when then return nil end
	local n = tonumber(tostring(when[1]):match('(%d+)$'))
	local field, values = when[2], {}
	for i = 3, #when do values[when[i]] = true end
	return function(...)
		local v = n and (select(n, ...))
		if v == nil then return false end
		local ok, x = pcall(function() return v[field] end)
		return ok and values[x] == true
	end
end

-- Listener calling the mod's global `fn` by name at each call (the mod may redefine it later, as with EEex).
local function adapter(point, fn, bind)
	local args = translator(bind.args)
	local ret = bind.ret
	local when = guard(bind.when)
	local errors = 0
	return function(...)
		if when and not when(...) then return nil end
		local f = _G[fn]
		if type(f) ~= 'function' then return nil end
		local a, n = args(...)
		local ok, r = pcall(f, unpack(a, 1, n))
		if not ok then
			errors = errors + 1
			if errors <= 20 then IEX_Log('[hooks] Lua error in ' .. fn .. ' (' .. point .. '): ' .. tostring(r)) end
			return nil
		end
		if ret == 'number' then
			if type(r) ~= 'number' then r = tonumber(r) or 0 end
			return r
		elseif ret == 'boolean' then
			return r and true or false
		end
		return nil
	end
end

-- True once the request (point, callback) is bound (a bridge then leaves it alone).
function IEX_HookRequests_IsBound(point, fn)
	return R.bound[point .. ':' .. tostring(fn)] == true
end

local function bind(kind, address, fn, site, mod)
	local b = site.bind
	if site.status == 'feature' then
		local k = mod .. ' ' .. hex(address)
		if not R.logged[k] then
			R.logged[k] = true
			IEX_Log(string.format('[hooks] %s %s (%s): covered by the IEX feature %s', mod, hex(address), kind, site.point))
		end
		return true
	end
	if site.status ~= 'native' or not b then
		unsupported(kind, address, mod, fn, 'point ' .. tostring(site.point) .. ' ' .. tostring(site.status))
		return false
	end
	if b.bridge then
		local hook = IEX_HookBridges and IEX_HookBridges[b.bridge]
		if hook then
			local ok, r = pcall(hook, fn or b.fn, site, mod)
			IEX_Log(string.format('[hooks] %s %s (%s): point %s, %s bridge%s', mod, hex(address), kind, site.point,
				b.bridge, ok and r and '' or (', NOT AVAILABLE: ' .. tostring(r))))
			return ok and r and true or false
		end
		IEX_Log(string.format('[hooks] %s %s (%s): point %s, bound by the %s bridge', mod, hex(address), kind, site.point,
			b.bridge))
		return true
	end
	if b.switch then
		local ok, why = IEX_NativeHook_Enable(site.point)
		IEX_Log(string.format('[hooks] %s %s -> %s (switch)%s', mod, hex(address), site.point,
			ok and '' or (', NOT AVAILABLE: ' .. tostring(why))))
		return ok
	end
	fn = fn or b.fn
	if not fn then
		unsupported(kind, address, mod, nil, 'no Lua callback named')
		return false
	end
	local k = site.point .. ':' .. fn
	if R.bound[k] then return true end
	local ok, why = IEX_NativeHook_AddListener(site.point, adapter(site.point, fn, b))
	if ok then R.bound[k] = true end
	IEX_Log(string.format('[hooks] %s %s -> %s (Lua %s)%s', mod, hex(address), site.point, fn,
		ok and '' or (', NOT AVAILABLE on this build: ' .. tostring(why))))
	return ok
end

local function request(kind, mod, address, ...)
	if type(address) ~= 'number' then return end
	local fn
	for i = 1, select('#', ...) do
		fn = fn or findCall(select(i, ...), 0)
	end
	local a = key(address)
	local site = siteOf(a)
	if not site then
		unsupported(kind, a, mod, fn, 'unknown site')
		return
	end
	bind(kind, a, fn, site, mod)
end

-- Every address-taking hook kind of EEex's x64 API (and the older names mods still call).
for _, name in ipairs({
	'HookAfterCall', 'HookAfterCallWithLabels', 'HookBeforeCall', 'HookBeforeCallWithLabels',
	'HookBeforeAndAfterCall', 'HookBeforeAndAfterCallWithLabels', 'HookRemoveCall', 'HookRemoveCallWithLabels',
	'HookBeforeRestore', 'HookBeforeRestoreWithLabels', 'HookAfterRestore', 'HookAfterRestoreWithLabels',
	'HookBetweenRestore', 'HookBetweenRestoreWithLabels',
	'HookConditionalJump', 'HookConditionalJumpWithLabels', 'HookConditionalJumpOnSuccess',
	'HookConditionalJumpOnSuccessWithLabels', 'HookConditionalJumpOnFail', 'HookConditionalJumpOnFailWithLabels',
	'HookBeforeConditionalJump', 'HookBeforeConditionalJumpWithLabels',
	'HookReplaceFunctionMaintainOriginal', 'HookShimFunctionMaintainOriginal', 'JITAt',
}) do
	local kind = 'EEex_' .. name
	if rawget(_G, kind) == nil then
		local f = function(address, ...)
			local ok, err = pcall(request, kind, requester(), address, ...)
			if not ok then IEX_Log('[hooks] ' .. kind .. ' request failed: ' .. tostring(err)) end
		end
		_G[kind] = f
		R.standIns[f] = true
	end
end

-- True when the global `name` is undefined or one of these inert stand-ins (no real asm API: SadoEE bridge).
function IEX_IsAsmStandIn(name)
	local v = rawget(_G, name)
	return v == nil or R.standIns[v] == true
end

-- StickLuaFunctions tells 2.6 from 2.7 by EEex_Label('Hook-CAIGroup::IsPartyLeader()-Override') (0x14011AC1A on
-- 2.7) before its hook requests. win64: the engine place (CAIGroup::IsPartyLeader, rva 0x11ABD0: the call that
-- looks the leader id up in the party list), its bytes checked. linux64: no such Windows address; IEX gives the
-- value the mod expects for 2.7 (it is only compared, never read). EEex_Label reads both tables.
IEX_AsmEngineLabels = IEX_AsmEngineLabels or {}
IEX_AsmAbsoluteLabels = IEX_AsmAbsoluteLabels or {}
do
	local name = 'Hook-CAIGroup::IsPartyLeader()-Override'
	if IEX_Platform == 'win64' then
		local ok, good = pcall(function()
			local want = { 0xE8, 0xD1, 0xCA, 0x2E, 0x00 }
			for i, b in ipairs(want) do
				if EEex_ReadU8(IEX_ImageBase + 0x11AC1A + i - 1) % 256 ~= b then return false end
			end
			return true
		end)
		if ok and good then IEX_AsmEngineLabels[name] = 0x11AC1A end
	elseif IEX_Platform == 'linux64' then
		IEX_AsmAbsoluteLabels[name] = 0x14011AC1A
	end
end

-- InfinityLoader.db labels IEX knows: a mod adds a [name] Pattern=<hex> section to the game's InfinityLoader.db and
-- reads the address with EEex_TryLabel / EEex_Label. IEX does not scan for arbitrary patterns (a label it cannot
-- route would only invite raw writes into the engine); it answers the labels whose sites are routed to a hook
-- point (IEX_AsmLabelSites), from its own record of where the pattern lies in Baldur.exe 2.7.3 (rva, each pattern
-- found once). win64: the bytes at that place are checked against the pattern. linux64: the 2.7.3 Windows value
-- (a key for the router, never read or written).
IEX_LoaderLabels = IEX_LoaderLabels or {
	-- Skills and Abilities, Favored Soul: the CheckItemUsableByClass calls of CheckItemUsable / SwapItemPersonal
	-- (point itemClassUsable, src/core/item_usable.cpp)
	['MOFS-WeaponClassCheck'] = { rva = 0x271C69, pattern = '4889742430895C242888442420E8' },
	['MOFS-EquipClassCheck'] = { rva = 0x290252, pattern = '4C89742430895C242888442420E8' },
	-- morpheus-tweaks #11 (engine fixpack): byte patches the mod writes itself after checking the bytes around the
	-- label (M_MOBSDX / M_MONPIT / M_MOTRIG.lua). win64 only (patch = true): the real address, as EEex gives it.
	-- linux64 gets no address (the mod turns the fix off): its bytes are Windows code (docs/MORPHEUS_FIXPACK.md).
	['MO-BackstabDexThreshold'] = { rva = 0x39E76E, pattern = '0FB745486603454066894548448BC7488D15', patch = true },
	['MO-NonPartyItemSearch'] = { rva = 0x168916,
		pattern = 'BA13000000488D83D01000008BCA483930745DFFCA4883E8084883E90179EF', patch = true },
	['MO-TriggerOverrideScope'] = { rva = 0x116619,
		pattern = '4585E4740F8BDF4885ED742D4533E44C8BCDEB034D8BC84D8BC2498BCD', patch = true },
	-- morpheus-tweaks #11 hooks: the mod checks the bytes, then its EEex_Hook* request turns on IEX's point
	-- (lua/IEX_AsmSites.lua, src/core/morpheus_fixpack.cpp). at: where the .db pattern starts, from the label.
	['MO-SummonNormalCount'] = { rva = 0x1C86CA, at = 26,
		pattern = '4533C933FF4533C0E967FFFFFF4C89A42440010000B930000000', patch = true },
	['MO-SimulacrumAverage'] = { rva = 0x1AA9F5, at = 5,
		pattern = '0FB6C84C8D4C245803C948C7442458FFFFFFFFB86766666648C7442460FFFFFFFFF7E9', patch = true },
	['MO-ScribeSchoolCheck'] = { rva = 0x1B7C31,
		pattern = '3AD88B442460750983C00F89442460EB0D83E80F89442460EB048B4424603BF0', patch = true },
	['MO-FogSelector'] = { rva = 0x25C4BF, at = -10,
		pattern = '488BD0488D8B48920000E82C65FFFF4885C074468B4828488D54246041B80A000000', patch = true },
	['MO-SeqFirstFireCall'] = { rva = 0x14E81A, at = -49, patch = true,
		pattern = '83E504488D5340896C243841BF00000000410F94C7448BCF44897C24304D8BC448C744242800000000C7442420F500F000' },
	['MO-SeqRangeAccepted'] = { rva = 0x16AE7C, at = -37, patch = true,
		pattern = '0FAFC9418BC0450FAFDB9941F7FA448BC0418BC19941F7FA442BC0450FAFC04503C3443BC10F8EAF000000' },
	['MO-SimulacrumBookOwner'] = { rva = 0x2E9402, at = -28, patch = true,
		pattern = '488B44243083B8A44E000000488D88201100007507488D88C81D00008B89BC01000083F9FF7418488D542438' },
	['MO-BoltArrival'] = { rva = 0x228B87, at = -22, patch = true,
		pattern = '0FBF4F640FAFC00FAFF603F08D41010FAFC03BF07F184489470C895710488B07488BCFFF90D8000000' },
	['MO-BoltRayDirection'] = { rva = 0x233652, at = 13, patch = true,
		pattern = '84C07409488B879C040000EB57488B4D58488B01FF5008' },
	['MO-ShieldDelivery'] = { rva = 0x22F17A, at = 14, patch = true,
		pattern = '4885F60F84840000004C8974243066660F1F8400000000004C8B7610B920000000488B36418B5E14' },
	['MO-ShieldImmunity'] = { rva = 0x1CCC49, at = 5, patch = true,
		pattern = '85C0743D488B07488BCFFF500833F6498D8EC84E00008974244041BF010000008974243841B9E2000000' },
	-- M_MOCPIN: the mod checks these bytes and defines its MO_KeepNpcTemplate / MO_NpcPrepareInventory /
	-- MO_NpcReleaseInventory before its EEex_JITNear (left undefined) stops it; IEX_ModFilePoints wires them.
	['MO-NpcLevelReplacement'] = { rva = 0x27F6DF, at = -18, patch = true,
		pattern = '488B442478443978F80F8E8602000080382A' },
	-- M_MOBLND's blind-death guards (EEex_HookBeforeCall on both calls) turn on moBlindDeath
	['MO-SightOnStatChange'] = { rva = 0x34EF41, at = -17, patch = true, pattern = '0FB683F05200003BC1740B0FB7D1488BCB' },
	['MO-NotifyOnDeath'] = { rva = 0x1AEA03, at = 5, patch = true, pattern = 'F783780500000008000074670FBF8B10470000' },
	-- morpheus-tweaks #12 (M_MOTIME.lua): its 5 EEex_HookBeforeRestore requests turn on moTimeStop
	['MO-TimeStop-Tick'] = { rva = 0x251DEB, patch = true, pattern = 'FF01B8716EB036448B0141F7E0418BC02BC2' },
	['MO-TimeStop-Area'] = { rva = 0x1C9230, at = 48, patch = true,
		pattern = '448B4748488B90901000008B43282B82A03F0000418941104589410C45894108498909' },
	['MO-TimeStop-State'] = { rva = 0x2157C5, at = 43, patch = true, pattern = '8B4110898298960000' },
	['MO-TimeStop-Persistent'] = { rva = 0x226500, patch = true,
		pattern = '48896C2410488974241857415641574883EC20488B7908458BF04C8BFA48' },
	['MO-TimeStop-Poll'] = { rva = 0x3BE347, patch = true, pattern = '4C8BC1488B909010000080BAA43F00000074138B81405000' },
	['MO-TimeStop-Conditions'] = { rva = 0x14DF80, at = 152, patch = true,
		pattern = '41C78640500000640000004D8B7D084C897C24584D8BE74D85FF0F' },
	-- Skills and Abilities, 3.5 Edition feats (#600): sites routed to IEX points (src/core/sa_feats.cpp,
	-- lua/IEX_SAFeats.lua, docs/SA_FEATS.md).
	['SAF-PointBlank-Hit'] = { rva = 0x39E4E5, pattern = '0FB700B9FF0000006623C1B9FDFF00006683E8026685C174' },
	['SAF-PointBlank-Damage'] = { rva = 0x3906E8, pattern = '0FB700B9FF0000006623C1B9FDFF00006683E8026685C10F84' },
	['SAF-EmpowerRoll'] = { rva = 0x1AD4B3, pattern = '4101761C458B561C4489559B740B41F6464820' },
	['SAF-SongEffectCheck'] = { rva = 0x1CC6FF, pattern = '488B85A80100004889442460488B85B0010000' },
	['SAF-BackstabMultiplier'] = { rva = 0x390E1F, pattern = '0FBFF60FAFF1488D4D874439AFA44E0000' },
	-- Cleave / Great Cleave: Swing's melee Damage return (pattern + 20), CGameEffectDamage::ApplyEffect entry and return
	-- (pattern + 15); IEX gives meleeWeaponDamage / damageApplyBefore / damageApplyAfter there. The JIT-built strike
	-- (SAF-CleaveHitSetup, SAF-CleaveDirectionSetup, CGameSprite::Damage) is not given: the patched mod calls
	-- IEX_Sprite_WeaponStrike instead (tools/morpheus/0008-sa-cleave-iex.patch).
	['SAF-CleaveMeleeDamage'] = { rva = 0x3B92B1, at = -20, pattern = '4889542428488B5424584489642420E8' },
	['SAF-CleaveDamageStart'] = { rva = 0x1AD18F, pattern = '8B8910010000488D55BF4C89AC24C8000000' },
	['SAF-CleaveDamageEnd'] = { rva = 0x1AD3A0, at = -15, pattern = '4589A6140100004C8BAC24C8000000488B4D174833CC' },
	-- called, not patched: the mod's patched build calls IEX_CreateChar_CompleteHLA instead of a JIT stub
	['SAF-CScreenCreateChar::CompleteCharacterHighLevelAbilities'] = { rva = 0x2B3330, pattern = '4C8BDC555641554881ECA0000000' },
}
for name, l in pairs(IEX_LoaderLabels) do
	if IEX_Platform == 'win64' then
		local ok, good = pcall(function()
			for i = 1, #l.pattern / 2 do
				local b = tonumber(l.pattern:sub(2 * i - 1, 2 * i), 16)
				if EEex_ReadU8(IEX_ImageBase + l.rva + (l.at or 0) + i - 1) % 256 ~= b then return false end
			end
			return true
		end)
		if ok and good then
			IEX_AsmEngineLabels[name] = l.rva
		else
			IEX_Log('[hooks] InfinityLoader label ' .. name .. ': pattern not at its 2.7.3 place, label not given')
		end
	elseif IEX_Platform == 'linux64' and not l.patch then
		IEX_AsmAbsoluteLabels[name] = 0x140000000 + l.rva
	end
end

-- EEex_TryLabel(name) -> address, or nil when the label is unknown (EEex_Label raises an error instead). Mods test
-- it to turn off features whose engine patch is unavailable (Skills and Abilities' feats).
if rawget(_G, 'EEex_TryLabel') == nil then
	function EEex_TryLabel(name)
		if type(name) ~= 'string' then return nil end
		local ok, a = pcall(EEex_Label, name)
		if ok and type(a) == 'number' and a ~= 0 then return a end
		return nil
	end
end

-- EEex_OffsetOf('Type.field.field...') -> byte offset: the sum of the field offsets along the path, through embedded
-- structs and pointers alike (as EEex: a mod subtracts two results to get an offset inside a pointed-to object).
-- Asm mods use it for their code; IEX has no asm, but their Lua needs the numbers before asking for a hook. Names
-- EEex's type headers have and the engine description lacks are in IEX_OffsetAliases. Unknown: a Lua error.
IEX_OffsetAliases = IEX_OffsetAliases or {
	-- CDerivedStats::GetAtOffset cases 138-141 (PUPPETMASTERID, PUPPETMASTERTYPE, PUPPETTYPE, PUPPETID), both builds
	['CDerivedStats.m_nPuppetMasterId'] = { 0x1B0 }, ['CDerivedStats.m_nPuppetMasterType'] = { 0x1B4 },
	['CDerivedStats.m_nPuppetType'] = { 0x1B8 }, ['CDerivedStats.m_nPuppetId'] = { 0x1BC },
	-- the same field under its other name (the Linux description has only m_useDerivedStats)
	['CGameSprite.m_bAllowEffectListCall'] = { rename = 'm_useDerivedStats' },
	-- projectile fields (CProjectile::DecodeProjectile, CProjectileBAM::AIUpdate, CProjectileArea::RayAreaEffect)
	['CProjectile.m_projectileType'] = { IEX_Platform == 'linux64' and 0x5C or 0x60 },
	['CProjectile.m_posDelta'] = { IEX_Platform == 'linux64' and 0xCC or 0xD4 },
	['CProjectileArea.m_initialVector'] = { IEX_Platform == 'linux64' and 0x494 or 0x49C },
}
-- Fixpack components whose Lua cannot run under IEX (M_MOSVFB.lua needs EEex_JITNear, which IEX does not give):
-- IEX turns the matching point on when the mod's file is installed. The mod itself then prints that it skips.
-- moNpcLevel's listener: the native point's three calls go to M_MOCPIN.lua's own functions.
function IEX_MoNpcLevel(phase, a, b, c)
	if phase == 'keep' then return MO_KeepNpcTemplate(a, b, c) == true end
	if phase == 'prepare' then MO_NpcPrepareInventory(a, b) elseif phase == 'release' then MO_NpcReleaseInventory(a) end
	return false
end
-- Mod files whose fix needs JIT under EEex: when the file is installed (and, with needs, when it defined that
-- global), IEX turns the native point on at game init (with the listener when one is given).
IEX_ModFilePoints = IEX_ModFilePoints or {
	M_MOSVFB = { point = 'moSaveFeedback' },
	M_MOCPIN = { point = 'moNpcLevel', needs = 'MO_KeepNpcTemplate', listener = 'IEX_MoNpcLevel' },
	M_MOWHND = { point = 'moWeaponHand' },
	-- Skills and Abilities #11 / #12, bard thief skill points (EEex_HookRelativeJumpWithLabels at the labels of its
	-- MO_BardSkillPoints.db): src/core/sa_skills.cpp
	M_MOTHI9 = { point = 'saBardSkillPoints' },
}
local function modFilePoints()
	for file, p in pairs(IEX_ModFilePoints) do
		local ok, present = pcall(IEX_ResourceExists, file, 0x409)
		if ok and present and (not p.needs or _G[p.needs] ~= nil) then
			local on, why
			if p.listener then
				on, why = IEX_NativeHook_AddListener(p.point, function(...) return _G[p.listener](...) end)
			else
				on, why = IEX_NativeHook_Enable(p.point)
			end
			IEX_Log(string.format('[hooks] %s.lua installed -> %s%s', file, p.point,
				on and '' or (', NOT AVAILABLE: ' .. tostring(why))))
		end
	end
end
if EEex_GameState_AddInitializedListener then
	EEex_GameState_AddInitializedListener(function() pcall(modFilePoints) end)
end

-- moBoltPath's listener (M_MOBOLT.lua's request): true for the Lightning Bolt projectiles of PROJECTL.IDS, as the
-- mod's own filter (LIGHTB, LIGHTBO, IDPRO40). IEX asks once per projectile type.
function IEX_MoBoltPath_IsBolt(projectileType)
	if not IEX_MoBoltTypes then
		IEX_MoBoltTypes = {}
		local names = { LIGHTB = true, LIGHTBO = true, IDPRO40 = true }
		local ok, err = pcall(function()
			EEex_Resource_LoadIDS('PROJECTL'):iterateUnpackedEntries(function(id, line, name)
				if names[tostring(name):upper()] then IEX_MoBoltTypes[id] = true end
			end)
		end)
		if not ok then IEX_Log('[hooks] moBoltPath: PROJECTL.IDS: ' .. tostring(err)) end
	end
	return IEX_MoBoltTypes[projectileType] == true
end
if rawget(_G, 'EEex_OffsetOf') == nil then
	function EEex_OffsetOf(path)
		if type(path) ~= 'string' then error('EEex_OffsetOf: path is not a string', 2) end
		local parts = {}
		for p in path:gmatch('[^%.]+') do parts[#parts + 1] = p end
		local typeName = (parts[1] or ''):gsub('^EEex_', '')
		local offset = 0
		for i = 2, #parts do
			local alias = IEX_OffsetAliases[typeName .. '.' .. parts[i]]
			local o, nextType
			if alias and alias.rename then
				o, nextType = IEX_FieldOffset(typeName, alias.rename)
			elseif alias then
				o, nextType = alias[1], alias[2]
			else
				o, nextType = IEX_FieldOffset(typeName, parts[i])
			end
			if not o then error('EEex_OffsetOf: unknown field ' .. typeName .. '.' .. parts[i] .. ' (' .. path .. ')', 2) end
			offset = offset + o
			if i < #parts and not nextType then
				error('EEex_OffsetOf: ' .. typeName .. '.' .. parts[i] .. ' has no fields (' .. path .. ')', 2)
			end
			typeName = nextType
		end
		return offset
	end
end
