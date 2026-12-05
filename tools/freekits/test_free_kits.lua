-- Host test of lua/IEX_FreeKits.lua (run from the repository root: lua tools/freekits/test_free_kits.lua).
-- Cells from BG2EE 2.7.3 Linux (BIFF files, extracted 2026-12-04): KITTABLE MAGE / FIGHTER rows, K_M_H, K_M_G, K_M_E,
-- K_M_D, K_F_H, K_F_G, KITLIST rows 22-34 (names, LOWER / HELP strrefs replaced by fake numbers), ALIGNMNT cut down.
local fails = 0
local function check(cond, what) if not cond then fails = fails + 1 print('FAIL ' .. what) end end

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
	function o:getDimensions() return #self.columns, #self.rows end
	function o:getDefault() return self.default end
	function o:getColumnLabel(x) return self.columns[x + 1] or '' end
	return o
end
local function kfile(...)
	local rows = {}
	for i, v in ipairs({ ... }) do rows[i] = { tostring(i), tostring(v) } end
	return t2da('*', { 'KIT' }, rows)
end
local kitRows = { { '0', 'RESERVE' } }
local names = { [1] = 'BERSERKER', [2] = 'WIZARD_SLAYER', [3] = 'KENSAI', [22] = 'ABJURER', [23] = 'CONJURER',
	[24] = 'DIVINER', [25] = 'ENCHANTER', [26] = 'ILLUSIONIST', [27] = 'INVOKER', [28] = 'NECROMANCER',
	[29] = 'TRANSMUTER', [30] = 'WILDMAGE', [31] = 'BARBARIAN', [34] = 'DWARVEN_DEFENDER' }
for row = 1, 34 do
	local n = names[row] or ('KIT' .. row)
	kitRows[#kitRows + 1] = { tostring(row), n, tostring(1000 + row), '0', tostring(2000 + row), '0', '0', '0', '0',
		string.format('0x%08x', 0x4000 + row) }
end
local cols = { 'HUMAN', 'DWARF', 'GNOME', 'ELF', 'HALF_ELF', 'HALFLING', 'HALFORC' }
local tables = {
	KITTABLE = t2da('*', cols, {
		{ 'MAGE', 'K_M_H', 'K_M_D', 'K_M_G', 'K_M_E', 'K_M_HE', 'K_M_HL', 'K_M_HO' },
		{ 'FIGHTER', 'K_F_H', 'K_F_D', 'K_F_G', 'K_F_E', 'K_F_HE', 'K_F_HL', 'K_F_HO' } }),
	K_M_H = kfile(0, 22, 23, 24, 25, 26, 27, 28, 29, 30),
	K_M_G = kfile(26),
	K_M_D = kfile(0),
	K_M_E = kfile(0, 24, 25, 30),
	K_F_H = kfile(0, 1, 2, 3, 34, 31),
	K_F_G = kfile(0, 1, 2, 3, 34, 31),
	KITLIST = t2da('*', { 'ROWNAME', 'LOWER', 'MIXED', 'HELP', 'a', 'b', 'c', 'CLASS', 'KITIDS' }, kitRows),
	CLASTEXT = t2da('-1', { 'MIXED', 'DESCSTR' }, { { 'MAGE', '1081', '9563' }, { 'FIGHTER', '1076', '9556' } }),
	ALIGNMNT = t2da('1', { 'L_G', 'C_E' }, { { 'ILLUSIONIST', '1', '1' }, { 'INVOKER', '1', '0' } }),
}
function EEex_Resource_Load2DA(name) return tables[name] end
local option = 1
function IEX_Multiclass_GetOption(n) return n == 'kits' and option or 0 end

dofile('lua/IEX_FreeKits.lua')

-- gnome mage: own file (Illusionist) first, then no-kit and every other school
local rows = IEX_FreeKits_Rows('MAGE', 'GNOME')
check(rows[1] == 0, 'gnome mage: no kit first')
check(#rows == 10, 'gnome mage: 10 entries, got ' .. #rows)
check(rows[2] == 26, 'gnome mage: own Illusionist right after no kit')
local seen = {}
for _, r in ipairs(rows) do check(not seen[r], 'no duplicate ' .. r) seen[r] = true end
for r = 22, 30 do check(seen[r], 'gnome mage has school ' .. r) end

-- rebuild: chargen.kit entries, current kit, count
chargen = {}
currentChargenKit = 1
local n = IEX_FreeKits_Rebuild(1, 6, nil, 0x4000 + 26)
check(n == 10, 'rebuild count 10')
check(chargen.kit[1].id == 0 and chargen.kit[1].name == 1081 and chargen.kit[1].desc == 9563, 'no-kit entry')
check(chargen.kit[2].id == 26 and chargen.kit[2].name == 1026 and chargen.kit[2].desc == 2026, 'illusionist entry')
check(currentChargenKit == 2, 'current kit = Illusionist')

-- alignment step: chaotic evil drops Invoker (ALIGNMNT 0), keeps no kit and Illusionist
n = IEX_FreeKits_Rebuild(1, 6, 0x33, 0x4000)
check(n == 9, 'alignment step drops Invoker, got ' .. tostring(n))
check(currentChargenKit == 1, 'current = no kit')
for _, e in ipairs(chargen.kit) do check(e.id ~= 27, 'no Invoker for C_E') end

-- human fighter: same file as gnome, Dwarven Defender listed
rows = IEX_FreeKits_Rows('FIGHTER', 'HUMAN')
check(#rows == 6, 'human fighter 6 entries')

-- option off: nothing rebuilt
option = 0
chargen.kit = 'engine'
check(IEX_FreeKits_Rebuild(1, 6, nil, 0x4000) == nil and chargen.kit == 'engine', 'off keeps the engine list')

if fails == 0 then print('free kits: all checks passed') else print(fails .. ' failures') os.exit(1) end
