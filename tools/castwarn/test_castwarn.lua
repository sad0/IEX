-- Host test of lua/IEX_CastWarnings.lua (the rule and the cast path with stubs), run from the repository root:
-- lua tools/castwarn/test_castwarn.lua.
local fails = 0
local function check(cond, what) if not cond then fails = fails + 1 print('FAIL ' .. what) end end

-- --- stubs: a few spells, an options file, the native hook point, the combat log ---
local strings = { [100] = 'Fireball', [101] = 'Cure Light Wounds', [102] = 'Lay on Hands', [103] = 'Just 10 damage',
	[104] = 'Haste', [105] = 'Psionic Blast' }
-- resref -> { type, strref, own display string among the casting features }
local SPL = {
	SPWI304 = { 1, 100 }, SPPR103 = { 2, 101 }, SPWI305 = { 1, 104 },
	SPIN101 = { 4, 102 },          -- kit / racial innate, no spell of that name
	SPIN977 = { 4, 100 },          -- a dragon's innate Fireball
	TRAPDMG = { 0, 103 },          -- internal spell
	SPPS001 = { 3, 105 },          -- psionic
	TAFIRE = { 1, 100, true },     -- Fireball with Tweaks Anthology's display string (op139 casting feature)
}
local memory, nextAddr, headers = {}, 0x10000, {}
local function header(res)
	local s = SPL[res]
	if not s then return nil end
	if headers[res] then return headers[res] end
	local base = nextAddr
	nextAddr = nextAddr + 0x1000
	local h = { genericName = s[2], identifiedName = 0xFFFFFFFF, itemType = s[1], effectsOffset = 0x100, __addr = base }
	memory[base + 0x6e] = 0
	memory[base + 0x70] = s[3] and 1 or 0
	memory[base + 0x100] = s[3] and 139 or 0
	headers[res] = h
	return h
end
function IEX_ResourceData(res) return SPL[res:upper()] and 1 or nil end
function EEex_Resource_ExtToType() return 0x3ee end
function EEex_Resource_Demand(res) return header(res:upper()) end
function IEX_Address(o) return type(o) == 'table' and o.__addr or o end
function EEex_ReadU16(a) return memory[a] or 0 end
function Infinity_FetchString(n) return strings[n] or '' end
local ini = {}
function Infinity_GetINIValue(section, key, default) return ini[key] or default end
local listeners = {}
function IEX_NativeHook_AddListener(point, fn) listeners[point] = fn return true end
local log = {}
function IEX_DisplayText(name, text) log[#log + 1] = name .. ': ' .. text end
local area = { __addr = 0xA0 }
function EEex_Area_GetVisible() return area end
function EEex_Sprite_GetState(sprite) return sprite.state end
function EEex_Sprite_GetName(sprite) return sprite.name end
local destroyed
function IEX_AddListener(name, fn) if name == 'GameStateDestroyed' then destroyed = fn end end

dofile('lua/IEX_CastWarnings.lua')

-- --- the rule ---
local none = function() return false end
local W = IEXCastWarnings_Wanted
check(W({ type = 1, name = 'Fireball' }, false, none), 'wizard spell')
check(W({ type = 2, name = 'Bless' }, false, none), 'priest spell')
check(not W({ type = 4, name = 'Lay on Hands' }, false, none), 'other innate: off by default')
check(W({ type = 4, name = 'Lay on Hands' }, true, none), 'other innate: All Innates')
check(W({ type = 4, name = 'Fireball' }, false, function(n) return n == 'fireball' end), 'innate copy of a spell')
check(not W({ type = 0, name = 'Just 10 damage' }, true, none), 'special spell: never')
check(not W({ type = 3, name = 'Psionic Blast' }, true, none), 'psionic: never')
check(not W({ type = 1, name = 'Fireball', own = true }, false, none), 'own display string: skipped')
check(not W({ type = 1 }, false, none), 'no name: skipped')
check(not W(false, false, none), 'missing spell')

-- --- the cast path ---
local mage = { name = 'Edwin', state = 0, m_bInvisible = 0, m_pArea = area }
local function cast(sprite, res) log = {} if listeners.castStart then listeners.castStart(sprite, res, 1) end return log[1] end

IEXCastWarnings_Refresh()
check(listeners.castStart == nil, 'off: no listener added')

ini['Cast Warnings'] = 1
IEXCastWarnings_Refresh()
check(listeners.castStart ~= nil, 'on: listener added')
check(cast(mage, 'SPWI304') == 'Edwin: Casting Fireball...', 'wizard line: ' .. tostring(cast(mage, 'SPWI304')))
check(cast(mage, 'sppr103') == 'Edwin: Casting Cure Light Wounds...', 'priest line, lower-case resref')
check(cast(mage, 'SPIN977') == 'Edwin: Casting Fireball...', 'innate Fireball')
check(cast(mage, 'SPIN101') == nil, 'Lay on Hands: not by default')
check(cast(mage, 'TRAPDMG') == nil, 'internal spell')
check(cast(mage, 'SPPS001') == nil, 'psionic')
check(cast(mage, 'TAFIRE') == nil, 'Tweaks Anthology display string: not twice')
check(cast(mage, 'NOSUCH') == nil, 'missing file')
check(cast(mage, '') == nil, 'empty resref')
check(cast({ name = 'X', state = 0x10, m_bInvisible = 0, m_pArea = area }, 'SPWI304') == nil, 'invisible caster')
check(cast({ name = 'X', state = 0x400000, m_bInvisible = 0, m_pArea = area }, 'SPWI304') == nil, 'improved invisibility')
check(cast({ name = 'X', state = 0, m_bInvisible = 1, m_pArea = area }, 'SPWI304') == nil, 'script-invisible caster')
check(cast({ name = 'X', state = 0, m_bInvisible = 0, m_pArea = { __addr = 0xB0 } }, 'SPWI304') == nil, 'other area')

ini['Cast Warnings All Innates'] = 1
IEXCastWarnings_Refresh()
check(cast(mage, 'SPIN101') == 'Edwin: Casting Lay on Hands...', 'All Innates: Lay on Hands')

ini['Cast Warnings'] = 0
IEXCastWarnings_Refresh()
check(cast(mage, 'SPWI304') == nil, 'turned off again: silent')

-- a new game reads the spells again (a mod may have changed them)
ini['Cast Warnings'] = 1
IEXCastWarnings_Refresh()
cast(mage, 'SPWI305')
strings[104] = 'Improved Haste'
check(cast(mage, 'SPWI305') == 'Edwin: Casting Haste...', 'cached in the session')
destroyed()
check(cast(mage, 'SPWI305') == 'Edwin: Casting Improved Haste...', 'read again after GameStateDestroyed')

if fails > 0 then print(fails .. ' failure(s)') os.exit(1) end
print('cast warnings: all tests passed')
