-- Host test (Candlekeep-releases #12): object ids neither the engine nor IEX knows (lua/EEex_TA.lua,
-- IEX_DecodeUnknownObject). Player7..Player32 (160-185) name nobody unless SadoEE's engine patch resolves them, and
-- mods can wrap EEex_Object_Hook_OnEvaluatingUnknown for their own ids.
--   lua tools/unknownobjtest/test_unknown_objects.lua   (from the repository root)
local failures = 0
local function check(cond, what)
	if cond then print('PASS ' .. what) else failures = failures + 1 print('FAIL ' .. what) end
end

-- --- stubs: a type is a table, its "fields" stand for the 16 bytes IEX_MemCopy moves ---
local logs = {}
function IEX_Log(msg) logs[#logs + 1] = msg end
CItem, CAIObjectType = {}, {}
setmetatable(_G, { __index = function(_, k)
	if type(k) == 'string' and (k:match('^C%u') or k:match('^IEX_') or k:match('^EEex_')) then
		return setmetatable({}, { __call = function() end })
	end
end })
local memory = {}
local function newType(address, ...)
	local ids = { ... }
	local t = setmetatable({ address = address, fields = 'own' }, { __index = CAIObjectType })
	t.m_SpecialCase = { get = function(_, i) return ids[i + 1] or 0 end }
	memory[address] = t
	return t
end
local nobody = newType(1)
nobody.fields = 'nobody'
memory[2] = { address = 2, m_typeAI = 'caller type' }
function IEX_EngineGlobalAt(symbol) return symbol:find('NOONE') and nobody or nil end
function IEX_Address(o) return o.address end
function IEX_ToObject(address) return memory[address] end
function IEX_MemCopy(dst, src, size)
	assert(size == 0x10)
	memory[dst - 8].fields = memory[src - 8].fields
end

assert(loadfile('lua/EEex_TA.lua'))()

local function decode(i, ...)
	local t = newType(3, ...)
	return IEX_DecodeUnknownObject(3, 2, i), t.fields
end

for id = 160, 185 do
	local handled, fields = decode(0, id)
	if handled ~= true or fields ~= 'nobody' then check(false, 'id ' .. id .. ' names nobody') end
end
local handled, fields = decode(1, 1, 160)
check(handled == true and fields == 'nobody', 'Player7 as an outer function names nobody')
for _, id in ipairs({ 119, 159, 186, 255 }) do
	handled, fields = decode(0, id)
	check(handled == false and fields == 'own', 'other unknown id ' .. id .. ' left to the engine')
end

-- SadoEE's patch running with 16 members: 160-169 are its own, the rest still name nobody
PSXP7 = { enabled = true, n = 16 }
check(decode(0, 160) == false and decode(0, 169) == false, 'ids the engine patch resolves are left to it')
check(decode(0, 170) == true, 'ids past the party size name nobody')
PSXP7 = { enabled = false, n = 16 }
check(decode(0, 160) == true, 'patch present but off: nobody')
PSXP7 = nil

-- a mod's wrapper, as SadoEE's M_PSXP7.lua installs it
local RT = EEex_Object_Hook_OnEvaluatingUnknown_ReturnType
local original, seen = EEex_Object_Hook_OnEvaluatingUnknown, nil
EEex_Object_Hook_OnEvaluatingUnknown = function(objectType, caller, i, current)
	local id = objectType.m_SpecialCase:get(i)
	if id == 200 then
		seen = { caller = caller, i = i, current = current }
		objectType:Set(CAIObjectType.NOONE)
		return RT.HANDLED_DONE
	end
	return original(objectType, caller, i, current)
end
handled, fields = decode(1, 1, 200)
check(handled == true and fields == 'nobody', "a mod's own id is resolved by its wrapper")
check(seen and seen.caller == memory[2] and seen.i == 1 and seen.current == 'caller type', 'hook arguments')
check(decode(0, 201) == false, 'ids the wrapper does not know go to the engine')

-- a broken wrapper never breaks the scripts
EEex_Object_Hook_OnEvaluatingUnknown = function() error('boom') end
check(decode(0, 160) == true and decode(0, 201) == false, 'error in a wrapper: default rule')
check(#logs == 1 and logs[1]:find('boom') ~= nil, 'the error is logged once')

print(failures == 0 and 'unknown objects: all passed' or ('unknown objects: ' .. failures .. ' failed'))
os.exit(failures == 0 and 0 or 1)
