-- Host test of lua/IEX_MulticlassUI.lua with stubbed engine functions (run from the repository root:
-- lua tools/multiclass/test_ui.lua). Table cells are from BG2EE 2.7.3 (KITTABLE, CLASTEXT, CLSRCREQ); the K_ table
-- and KITLIST rows are cut down.
local fails = 0
local function check(cond, what) if not cond then fails = fails + 1 print('FAIL ' .. what) end end

-- 2DA objects (getAtLabels / getAtPoint / getDimensions / getDefault)
local function t2da(default, columns, rows)
	local o = { default = default, columns = columns, rows = rows }
	function o:getAtLabels(c, r)
		for _, row in ipairs(self.rows) do
			if row[1] == r then
				for i, col in ipairs(self.columns) do if col == c then return row[i + 1] end end
			end
		end
		return self.default
	end
	function o:getAtPoint(x, y) local row = self.rows[y + 1] return row and row[x + 2] or self.default end
	function o:getDimensions() return #self.columns + 1, #self.rows end
	function o:getDefault() return self.default end
	return o
end
local tables = {
	KITTABLE = t2da('*', { 'HUMAN', 'ELF' }, { { 'FIGHTER', 'K_F_H', 'K_F_E' }, { 'MAGE', 'K_M_H', 'K_M_E' },
		{ 'THIEF', 'K_T_H', 'K_T_E' } }),
	K_F_E = t2da('0', { 'KIT' }, { { '0', '0' }, { '1', '1' } }),
	K_M_E = t2da('0', { 'KIT' }, { { '0', '0' }, { '1', '2' } }),
	K_T_E = t2da('0', { 'KIT' }, { { '0', '0' } }),
	KITLIST = t2da('*', { 'ROWNAME', 'LOWER', 'MIXED', 'HELP' },
		{ { '0', 'NONE', '0', '0', '0' }, { '1', 'BERSERKER', '100', '100', '101' }, { '2', 'ABJURER', '200', '200', '201' } }),
	CLSRCREQ = t2da('0', { 'HUMAN', 'ELF' }, { { 'BERSERKER', '1', '1' }, { 'ABJURER', '1', '1' } }),
	CLASTEXT = t2da('-1', { 'MIXED', 'DESCSTR' }, { { 'FIGHTER', '1076', '9556' }, { 'MAGE', '1081', '9563' },
		{ 'THIEF', '1082', '9561' } }),
}
function EEex_Resource_Load2DA(name) return tables[name] or t2da('*', {}, {}) end
function Infinity_FetchString(n) return 'S' .. tostring(n) end
local stack = {}
function Infinity_IsMenuOnStack(m) return stack[m] end
function Infinity_PushMenu(m) stack[m] = true end
function Infinity_PopMenu(m) stack[m] = nil end
IEX_Features = { multiclass = 900 }
local calls = {}
createCharScreen = {
	GetCurrentStep = function() return 3 end,
	OnClassSelectButtonClick = function(_, id) calls[#calls + 1] = 'class ' .. id end,
	OnKitSelectButtonClick = function(_, row) calls[#calls + 1] = 'kit ' .. row end,
	OnDoneButtonClick = function() calls[#calls + 1] = 'done' end,
}
const = { STEP_DUALCLASS_CLASS = 99 }
function IEX_Multiclass_Classes()
	return { { name = 'FIGHTER_MAGE_THIEF_X', id = 40, sub = { 2, 1, 4 } }, { name = 'MAGE_SORCERER', sub = { 1, 19 } } }
end
function IEX_Multiclass_RaceAllowed(name, race) return race == 2 end
function IEX_Multiclass_Assign(name) return name == 'FIGHTER_MAGE_THIEF_X' and 40 or nil end
function IEX_Multiclass_Creation() return { sprite = 7, race = 2, class = 0 } end
local locals = {}
function EEex_GameObject_Get(id) return id == 7 and {} or nil end
function EEex_Sprite_SetLocalInt(_, n, v) locals[n] = v end
function EEex_Sprite_GetLocalInt(_, n) return locals[n] or 0 end

dofile('lua/IEX_MulticlassUI.lua')

check(IEXMC_ButtonClickable(), 'button clickable')
IEXMC_Open()
check(stack.IEXMC, 'menu pushed')
IEXMC_OnOpen()
check(not IEXMC_CanApply(), 'nothing picked')
local function pick(id) for i, b in ipairs(iexmcBase) do if b.id == id then iexmcBaseRow = i IEXMC_BaseClick() end end end
pick(2) pick(1)
check(not IEXMC_CanApply(), 'fighter/mage: no such row in the stub table')
check(IEXMC_Help():find('does not exist'), 'no combination text')
pick(4)
check(IEXMC_CanApply(), 'fighter/mage/thief')
check(IEXMC_BaseText(1) == '[1] S1076', 'pick order shown: ' .. IEXMC_BaseText(1))
check(#iexmcKits == 5, 'kits: none + berserker, none + abjurer, none: ' .. #iexmcKits)
-- pick berserker (fighter) and abjurer (mage)
for i, k in ipairs(iexmcKits) do if k.row > 0 then iexmcKitRow = i IEXMC_KitClick() end end
check(IEXMC_KitText(2):sub(1, 2) == '> ', 'kit marked')
IEXMC_Apply()
check(calls[1] == 'class 40', 'class picked')
check(calls[2] == 'kit 2', 'the mage kit goes in the creature: ' .. tostring(calls[2]))
check(locals.IEXMCKIT2 == 1 and locals.IEXMCKIT3 == 0, 'other kit in LOCALS')
check(calls[3] == 'done' and not stack.IEXMC, 'class step ended')
-- a race the class does not allow
IEX_Multiclass_Creation = function() return { sprite = 7, race = 1, class = 0 } end
IEXMC_OnOpen() pick(2) pick(1) pick(4)
check(not IEXMC_CanApply() and IEXMC_Help():find('race'), 'race refused')
-- action bars from the parts
local function bar(parts) local b = IEXMC_BarButtons(parts) local t = {} for i = 0, 11 do t[#t + 1] = b[i] end return table.concat(t, ' ') end
check(bar({ 2, 4, 11 }) == '5 27 28 4 12 11 3 14 21 22 23 10', 'fighter/thief/druid bar: ' .. bar({ 2, 4, 11 }))
check(bar({ 2, 20 }) == '5 27 28 4 11 29 30 14 21 22 23 10', 'fighter/monk bar: ' .. bar({ 2, 20 }))
check(bar({ 5, 6 }) == '5 27 28 2 12 13 3 14 21 22 23 10', 'paladin/bard bar: ' .. bar({ 5, 6 }))
if fails > 0 then print(fails .. ' failure(s)') os.exit(1) end
print('multiclass UI: all tests passed')
