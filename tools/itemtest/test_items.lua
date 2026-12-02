-- Host test of lua/IEX_Items.lua (no game): engine objects, resources and script actions are stand-ins.
--   lua tools/itemtest/test_items.lua        (from the repository root, any Lua 5.1-5.4)
local failed, passed = 0, 0
local function check(what, got, want)
	if got == want then
		passed = passed + 1
	else
		failed = failed + 1
		print(('FAIL %s: got %s, want %s'):format(what, tostring(got), tostring(want)))
	end
end

-- --- Stand-ins for the IEX runtime ---

IEX_Listeners = {}
function IEX_AddListener(event, fn)
	IEX_Listeners[event] = IEX_Listeners[event] or {}
	table.insert(IEX_Listeners[event], fn)
end
function IEX_Dispatch(event, ...)
	local consumed = false
	for _, fn in ipairs(IEX_Listeners[event] or {}) do
		if fn(...) then consumed = true end
	end
	return consumed
end
function IEX_Log() end

-- ITM files: header fields + abilities; the used-up resref at +0x10 is read through EEex_ReadLString.
local itm, nextAddress = {}, 0x1000
local function addItem(res, maxStack, abilities, usedUp)
	nextAddress = nextAddress + 0x100
	local header = { maxStackable = maxStack, usedUp = usedUp or '', address = nextAddress }
	function header.getAbility(self, i) return abilities[i + 1] end
	itm[res] = header
	itm[header.address] = header
end
function EEex_Resource_Demand(res, ext) return itm[string.upper(res)] end
function IEX_Address(header) return header.address end
function EEex_ReadLString(address, n) return itm[address - 0x10].usedUp end

local actionIds = {
	{ id = 34, line = 'UseItem(S:Object*,O:Target*)' },
	{ id = 97, line = 'UseItemPoint(S:Object*,P:Target*)' },
	{ id = 191, line = 'UseItemSlot(O:Target*,I:Slot*SLOTS)' },
	{ id = 300, line = 'UseItemSlotAbility(O:Target*,I:Slot*SLOTS,I:Ability*)' },
	{ id = 3, line = 'Attack(O:Target*)' },
}
function EEex_Resource_LoadIDS(name) return { entries = actionIds } end

local responses = {}
function EEex_Action_ExecuteResponseStringOnAIBaseInstantly(text, sprite) responses[#responses + 1] = text end

local function resref(s) return { get = function() return s end } end
local function newItem(res, c1, c2, c3)
	return { pRes = { resref = resref(res) }, m_useCount1 = c1 or 0, m_useCount2 = c2 or 0, m_useCount3 = c3 or 0 }
end
local function newSprite(items)
	return { m_equipment = { m_items = { get = function(self, i) return items[i] end } } }
end

dofile('lua/IEX_Items.lua')

-- --- Rule ---

local function rule(count, depletion) return table.concat({ tostring((IEX_Items_Rule(count, depletion))),
	tostring(select(2, IEX_Items_Rule(count, depletion))) }, ' ') end
check('rule: charge left', rule(3, 1), '2 used')
check('rule: last charge, item remains', rule(1, 0), '0 kept')
check('rule: last charge, item vanishes', rule(1, 1), '0 removed')
check('rule: last charge, used-up item', rule(1, 2), '0 replaced')
check('rule: last charge, recharges', rule(1, 3), '0 kept')
check('rule: unknown depletion keeps the item', rule(1, 9), '0 kept')
check('rule: nothing left', rule(0, 1), 'nil empty')

-- --- IEX_Sprite_UseItemCharge ---

addItem('WAND01', 1, { { maxUsageCount = 10, usageFlags = 1 }, { maxUsageCount = 5, usageFlags = 1 } })
addItem('POTN08', 10, { { maxUsageCount = 1, usageFlags = 1 } })
addItem('RING99', 1, { { maxUsageCount = 2, usageFlags = 2 } }, 'RING99U')
addItem('RING98', 1, { { maxUsageCount = 2, usageFlags = 2 } }, '')
addItem('ROD01', 1, { { maxUsageCount = 3, usageFlags = 3 } })
addItem('SW1H01', 1, { { maxUsageCount = 0, usageFlags = 0 } })

local wand, potion = newItem('WAND01', 2, 5), newItem('POTN08', 3)
local ring, ring2, rod, sword = newItem('RING99', 1), newItem('RING98', 1), newItem('ROD01', 1), newItem('SW1H01', 0)
local sprite = newSprite({ [15] = wand, [18] = potion, [19] = ring, [20] = ring2, [21] = rod, [9] = sword })

local r, o = IEX_Sprite_UseItemCharge(sprite, 15)
check('wand: count', r, 1) check('wand: outcome', o, 'used') check('wand: field', wand.m_useCount1, 1)
r, o = IEX_Sprite_UseItemCharge(sprite, 15, 1)
check('wand ability 1: count', r, 4) check('wand ability 1: field', wand.m_useCount2, 4)
check('wand ability 1: first counter untouched', wand.m_useCount1, 1)
r, o = IEX_Sprite_UseItemCharge(sprite, 15)
check('wand last charge: outcome', o, 'removed')
check('wand last charge: destroyed', responses[#responses], 'DestroyItem("WAND01")')

responses = {}
r, o = IEX_Sprite_UseItemCharge(sprite, 18, 2)
check('stack: one unit', r, 2) check('stack: first counter used', potion.m_useCount1, 2)
check('stack: no action', #responses, 0)

r, o = IEX_Sprite_UseItemCharge(sprite, 19)
check('used-up item: outcome', o, 'replaced')
check('used-up item: replaced', responses[#responses], 'TakeItemReplace("RING99U","RING99",Myself)')
r, o = IEX_Sprite_UseItemCharge(sprite, 20)
check('used-up rule, no used-up item: removed', o, 'removed')
check('used-up rule, no used-up item: destroyed', responses[#responses], 'DestroyItem("RING98")')

local before = #responses
r, o = IEX_Sprite_UseItemCharge(sprite, 21)
check('recharging item: kept', o, 'kept') check('recharging item: count', rod.m_useCount1, 0)
check('recharging item: no action', #responses, before)
r, o = IEX_Sprite_UseItemCharge(sprite, 21)
check('empty item: nil', r, nil) check('empty item: reason', o, 'empty')

r, o = IEX_Sprite_UseItemCharge(sprite, 9)
check('item without charges', o, 'no charges') check('item without charges: untouched', sword.m_useCount1, 0)
r, o = IEX_Sprite_UseItemCharge(sprite, 30)
check('empty slot', o, 'no item')
r, o = IEX_Sprite_UseItemCharge(sprite, 99)
check('slot out of range', o, 'no item')

-- --- Item use event ---

local spec = IEX_Items_ParseUseAction('UseItemSlotAbility(O:Target*,I:Slot*SLOTS,I:Ability*)')
check('parse: name', spec.name, 'UseItemSlotAbility')
check('parse: slot field', spec.int[1].field, 'm_specificID')
check('parse: ability field', spec.int[2].field, 'm_specificID2')
check('parse: not an item use', IEX_Items_ParseUseAction('Attack(O:Target*)'), nil)

local function action(id, fields)
	local a = { m_actionID = id, m_specificID = 0, m_specificID2 = 0, m_specificID3 = 0,
		m_string1 = resref(''), m_string2 = resref('') }
	for k, v in pairs(fields or {}) do a[k] = v end
	return a
end
local function start(a)
	for _, fn in ipairs(IEX_Listeners.SpriteStartedAction) do fn(sprite, a) end
	return a
end

-- no use listener: actions untouched
check('no listener: action kept', start(action(34, { m_string1 = resref('POTN08') })).m_actionID, 34)

local seen
IEX_Sprite_AddUseItemListener(function(sp, info, a)
	seen = info
	return info.resref == 'POTN08'  -- this mod forbids potions
end)

local a = start(action(34, { m_string1 = resref('potn08') }))
check('UseItem cancelled', a.m_actionID, 0)
check('UseItem: resref', seen.resref, 'POTN08') check('UseItem: slot found', seen.slot, 18)
check('UseItem: action name', seen.actionName, 'UseItem')

a = start(action(300, { m_specificID = 15, m_specificID2 = 1 }))
check('UseItemSlotAbility allowed', a.m_actionID, 300)
check('UseItemSlotAbility: resref from slot', seen.resref, 'WAND01')
check('UseItemSlotAbility: slot', seen.slot, 15) check('UseItemSlotAbility: ability', seen.ability, 1)

a = start(action(191, { m_specificID = 18 }))
check('UseItemSlot on the potion cancelled', a.m_actionID, 0)

seen = nil
a = start(action(3))
check('other actions: no event', seen, nil) check('other actions: kept', a.m_actionID, 3)

print(('test_items: %d passed, %d failed'):format(passed, failed))
if failed > 0 then os.exit(1) end
