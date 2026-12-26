-- Host test (IEX issue #11): the Attack Info popup shows CGameSprite::Hit's chance (IEX_Sprite_WeaponHitChance), the
-- off hand only when the creature attacks with it, "Immune" for a weapon the target is immune to, and, without the
-- native helper, the record screen's THAC0 (THAC0 - THAC0BONUSRIGHT/LEFT - HITBONUS) instead of the bare base THAC0.
local SW, SH = 1920, 1080
function Infinity_SetArea() end
function Infinity_GetScreenSize() return SW, SH end
function EEex_Menu_GetMousePos() return 960, 540 end
local function opt(v) return {get = function() return v end, set = function() end} end
EEex_Options_Register = function() end
local held = {}
EEex_Options_Get = function(id)
	local d = { B3AttackInfo_Enable = 1, B3AttackInfo_FontPoint = 11, B3AttackInfo_OpenWithAttackCursor = 1,
		B3AttackInfo_ShowColumnHeaders = 1, B3EffectMenu_RowCount = 4 }
	if id == 'B3AttackInfo_ReverseKeybind' then return opt({ 98 }) end
	if id:find('Keybind') then return opt({ 99 }) end
	return opt(d[id] or 0)
end
local stubClass = setmetatable({}, {__index = function() return {new = function() return {} end} end})
EEex_Options_Option, EEex_Options_KeybindType, EEex_Options_KeybindAccessor = stubClass.a, stubClass.b, stubClass.c
EEex_Options_KeybindLuaStorage, EEex_Options_EditType, EEex_Options_ClampedAccessor = stubClass.d, stubClass.e, stubClass.f
EEex_Options_NumberLuaStorage, EEex_Options_ToggleType, EEex_Options_DisplayEntry = stubClass.g, stubClass.h, stubClass.i
EEex_Options_KeybindWidget, EEex_Options_EditWidget, EEex_Options_ToggleWidget = stubClass.j, stubClass.k, stubClass.l
EEex_Options_AddTab = function() end
EEex_Key_IsDown = function(k) return held[k] == true end
EEex_Key_GetFromName = function() return 99 end
IEX_Settings = { eeexIni = { ['attack info module'] = { enable = 1 } } }
EEex_Modules = {}
EEex_Menu_AddMainFileLoadedListener = function(f) f() end
IEX_MenuLoadFile = function() return true end
IEX_AddListener = function() end
local stack = {}
Infinity_IsMenuOnStack = function(m) return stack[m] end
Infinity_PushMenu = function(m) stack[m] = true end
Infinity_PopMenu = function(m) stack[m] = nil end
Infinity_GetClockTicks = function() return 0 end
EEex_Menu_IsCursorWithin = function() return false end
Infinity_FetchString = function() return 'x' end

-- Items: pRes.resref + an ITM header whose ability 0 has a damage type (4 = missile for the arrows).
local headers = { ARROW = { getAbility = function() return { damageType = 4, toHitBonus = 1 } end },
	SW1H01 = { getAbility = function() return { damageType = 3, toHitBonus = 0 } end } }
local function item(res) return { res = res, pRes = { resref = { get = function() return res end } } } end
local function sprite(id, name, ea, items, sel, stats)
	return { m_id = id, name = name, m_typeAI = { m_EnemyAlly = ea }, stats = stats,
		m_equipment = { m_selectedWeapon = sel, m_selectedWeaponAbility = 0,
			m_items = { get = function(_, slot) return items[slot] end } } }
end
-- Yoshi's archer: base THAC0 15, record screen THAC0 4 (bonuses in THAC0BONUSRIGHT 84), luck 0; orc AC 5.
local archer = sprite(2, 'Archer', 2, { [11] = item('ARROW') }, 11, { [7] = 15, [84] = 11, [151] = 0, [32] = 0 })
local fighter = sprite(3, 'Fighter', 2, { [35] = item('SW1H01'), [9] = item('SW1H01') }, 35,
	{ [7] = 10, [84] = 2, [85] = -2, [151] = 0, [32] = 0 })
local orc = sprite(1, 'Orc', 255, { [35] = item('SW1H01') }, 35, { [2] = 5, [3] = 0, [4] = 0, [5] = 0, [6] = 0, [7] = 17 })
EEex_GameObject_GetUnderCursor = function() return orc end
EEex_GameObject_IsSprite = function() return true end
local selected = { archer, fighter }
EEex_Sprite_IterateSelected = function(f) for _, s in ipairs(selected) do f(s) end end
EEex_Sprite_GetStat = function(s, id) return s.stats[id] or 0 end
EEex_Sprite_GetName = function(s) return s.name end
EEex_Resource_Demand = function(res) return headers[res] end

-- Native helpers (src/core/sa_feats.cpp) stubbed: the calls are recorded.
local calls = {}
local native = {
	hit = function(a, t, it, ab, left) calls[#calls + 1] = { a = a, t = t, item = it, ab = ab, left = left }
		return a.chance and a.chance[left and 'l' or 'r'] or 50 end,
	left = function(s) return s.offhand == true end,
	immune = function(a, t, slot, it) return t.immune == it.res end,
}
local function useNative(on)
	IEX_Sprite_WeaponHitChance = on and native.hit or nil
	IEX_Sprite_CanAttackWithLeftHand = on and native.left or nil
	IEX_Sprite_WeaponImmune = on and native.immune or nil
end
useNative(true)
dofile('lua/IEX_Modules.lua')

local fails = 0
local function check(name, cond) print((cond and 'PASS ' or 'FAIL ') .. name) if not cond then fails = fails + 1 end end
local function row(name)
	for _, r in ipairs(iexAtkRows) do if r[1] == name then return r end end
end

-- 1. Native chance per hand; off hand only when the creature attacks with it.
archer.chance = { r = 95 } fighter.chance = { r = 80, l = 70 } fighter.offhand = true
calls = {}
IEXModules_Tick()
check('archer main = Hit chance (95%)', row('Archer')[2] == '95%')
check('archer no off hand', row('Archer')[3] == '')
check('fighter main 80% / off 70%', row('Fighter')[2] == '80%' and row('Fighter')[3] == '70%')
check('offhand header shown', iexAtkRows[1][3] == 'Offhand')
local c1 = calls[1]
check('native gets the selected weapon item + ability, right hand', c1 and c1.a == archer and c1.t == orc
	and c1.item.res == 'ARROW' and c1.ab == 0 and not c1.left)
local leftCall
for _, c in ipairs(calls) do if c.left then leftCall = c end end
check('off hand asks slot 9 with left = true', leftCall and leftCall.a == fighter and leftCall.item == fighter.m_equipment.m_items:get(9))
fighter.offhand = false
IEXModules_Tick()
check('fighter without off-hand attack: no off-hand cell', row('Fighter')[3] == '' and iexAtkRows[1][3] == '')

-- 2. Immunity.
orc.immune = 'SW1H01'
IEXModules_Tick()
check('weapon the target is immune to: Immune', row('Fighter')[2] == 'Immune' and row('Archer')[2] == '95%')
orc.immune = nil

-- 3. Reverse key: the creature under the cursor attacks each party member.
held[98] = true
orc.chance = { r = 35 }
calls = {}
IEXModules_Tick()
check('reverse title', IEXAtk_Title() == 'Target attacks party')
check('reverse: orc is the attacker', calls[1] and calls[1].a == orc and calls[1].t == archer and row('Archer')[2] == '35%')
held[98] = nil

-- 4. No native helper: record-screen THAC0. Archer THAC0 15 - 11 = 4 vs AC 5 -> needs 2: 95% (the old code: 60%).
useNative(false)
IEXModules_Tick()
check('fallback archer THAC0 4 vs AC 5 = 95% (issue #11)', row('Archer')[2] == '95%')
-- Fighter right: THAC0 10 - 2 = 8 vs AC 5 -> 3: 90%; left: 10 + 2 = 12 -> 7: 70%; no CanAttackWithLeftHand: shown.
check('fallback fighter 90% / 70%', row('Fighter')[2] == '90%' and row('Fighter')[3] == '70%')
os.exit(fails == 0 and 0 or 1)
