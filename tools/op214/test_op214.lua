-- Host test of the opcode 214 Lua mode (lua/IEX_Op214.lua) with the exact logic of Artisan's Kitpack
-- M_C0_MOD (modal abilities menu): only the 2DA rows the creature knows become buttons, with the 2DA cast type.
bit32 = bit32 or setmetatable({}, { __index = function() return function() return 0 end end })
local logs = {}
function IEX_Log(m) logs[#logs + 1] = m end
function IEX_AddListener() end
local permissive = setmetatable({}, { __index = function(_, k)
	local v = rawget(_G, k)
	if v ~= nil then return v end
	return function() end
end, __newindex = _G })
local function load(path)
	local chunk = assert(loadfile(path, 't', permissive))
	chunk()
end
load('lua/EEex_Utility.lua')
load('lua/EEex_Actionbar.lua')
load('lua/IEX_Op214.lua')

local fails = 0
local function check(cond, what)
	if not cond then fails = fails + 1; print('FAIL ' .. what) else print('ok   ' .. what) end
end

-- Mocks: 2DA C0EEex_M (ResRef, Type), spells with one ability, a creature that knows POWER_ATTACK (innate),
-- RAPID_SHOT (innate) and two wizard spells.
local rows = { { 'C0FIG01', '5' }, { 'C0FIG02', '5' }, { 'C0ARC03', '5' }, { 'C0_MOD_X', '5' } }
function EEex_Resource_Load2DA()
	return { getRowColumnsItr = function(_, _, c1, c2)
		local i = 0
		return function()
			i = i + 1
			if rows[i] then return rows[i][c1 + 1], rows[i][c2 + 1] end
		end
	end }
end
local function res(s) return { get = function() return s end } end
local function list(t)
	local i = 0
	return function() i = i + 1; if t[i] then return 0, i, t[i] end end
end
local sprite = {
	getKnownMageSpellsItr = function() return list({ 'SPWI112', 'SPWI304' }) end,
	getKnownInnateSpellsItr = function() return list({ 'C0FIG01', 'C0ARC03', 'C0_MOD_X' }) end,
	getValidSpellsWithAbilityItr = function(_, itr)
		return function()
			local r = itr()
			if r == nil then return nil end
			return r, { genericName = 1000 }, { quickSlotIcon = res(r .. 'B'), actionType = 5, actionCount = 0 }
		end
	end,
}
-- M_C0_MOD as shipped by Artisan's Kitpack (modal/M_C0_MOD.lua), unchanged.
function M_C0_MOD(effect, sprite)
    local array = EEex_Resource_Load2DA("C0EEex_M")
    local knownSpells = EEex_Utility_MapItrValues(3, EEex_Utility_ChainItrs(
        sprite:getKnownMageSpellsItr(1, 9),
        sprite:getKnownInnateSpellsItr(1, 9)
    ))
    local savedCastType
    return EEex_Utility_MutateItr(
        EEex_Actionbar_GetOp214ButtonDataItr(sprite:getValidSpellsWithAbilityItr(EEex_Utility_FilterItr(
            EEex_Utility_ApplyItr(array:getRowColumnsItr(nil, 0, 1), function(spellResRef, castType)
                savedCastType = castType
                return spellResRef
            end),
            function(spellResRef)
                return knownSpells[spellResRef:upper()] ~= nil
            end
        ))),
        function(buttonData)
            buttonData.m_abilityId.m_itemType = tonumber(savedCastType) or 3
        end
    )
end

local got = {}
function IEX_Op214AddButton(...) got[#got + 1] = table.pack(...) end
IEX_Op214Collect({ m_res = res('M_C0_MOD') }, sprite)

check(#got == 3, 'three known modal abilities offered (got ' .. #got .. ')')
local names = {}
for _, b in ipairs(got) do names[#names + 1] = b[1] end
check(table.concat(names, ',') == 'C0FIG01,C0ARC03,C0_MOD_X', 'only the known 2DA rows, no wizard spell: ' .. table.concat(names, ','))
check(got[1] and got[1][2] == 'C0FIG01B', 'icon from the ability')
check(got[1] and got[1][3] == 1000, 'name = generic name')
check(got[1] and got[1][4] == 5, 'cast type from the 2DA (MutateItr)')
check(got[1] and got[1][5] == 5, 'target type from the ability')
check(got[1] and got[1][7] == 1, 'one use per button, like the engine lists')
check(got[1] and got[1][8] == false, 'count not displayed')

got = {}
IEX_Op214Collect({ m_res = res('NO_SUCH_FN') }, sprite)
check(#got == 0 and logs[#logs]:find('NO_SUCH_FN', 1, true), 'missing function: no buttons, logged')

if fails > 0 then print(fails .. ' failure(s)'); os.exit(1) end
print('all op214 tests passed')
