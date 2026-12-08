-- Host test of lua/IEX_FreeRules.lua (run from the repository root: lua tools/freekits/test_free_rules.lua).
-- 2DA texts are cut-down stubs (values chosen for the test), parsed by lua/EEex_Resource.lua as in game.
local fails = 0
local function check(cond, what) if not cond then fails = fails + 1 print('FAIL ' .. what) end end

local texts = {
	CLSRCREQ = '2DA V1.0\n0\n           HUMAN ELF DWARF\nMAGE       1     1   0\nFIGHTER_MAGE 0   1   0\nDUALCLASS  1     0   0\n',
	ALIGNMNT = '2DA V1.0\n0\n         L_G N_N C_E\nPALADIN  1   0   0\nDRUID    0   1   0\n',
	ABCLASRQ = '2DA V1.0\n0\n         MIN_STR MIN_INT\nPALADIN  12      3\nMAGE     3       9\n',
	ABRACERQ = '2DA V1.0\n0\n         MIN_STR MAX_STR\nDWARF    8       18\n',
	ABDCSCRQ = '2DA V1.0\n0\n         MIN_STR MIN_INT\nFIGHTER  15      0\n',
	ABDCDSRQ = '2DA V1.0\n0\n         MIN_STR MIN_INT\nMAGE     0       17\n',
	KITLIST = '2DA V1.0\n*\n   ROWNAME\n1  FOO\n',
}
function IEX_ResourceText(name) return texts[name] end
function IEX_Log() end
local options = {}
function IEX_Multiclass_GetOption(n) return options[n] or 0 end

dofile('lua/EEex_Resource.lua')
dofile('lua/IEX_FreeRules.lua')
local function at(t, c, r) return EEex_Resource_Load2DA(t):getAtLabels(c, r) end

-- all off: the files' values
check(at('CLSRCREQ', 'HUMAN', 'FIGHTER_MAGE') == '0', 'off: human fighter/mage refused')
check(at('CLSRCREQ', 'ELF', 'DUALCLASS') == '0', 'off: elf dual refused')
check(at('ALIGNMNT', 'C_E', 'PALADIN') == '0', 'off: chaotic evil paladin refused')
check(at('ABCLASRQ', 'MIN_STR', 'PALADIN') == '12', 'off: paladin STR 12')
check(at('ABDCDSRQ', 'MIN_INT', 'MAGE') == '17', 'off: dual mage INT 17')

options.races = 1
check(at('CLSRCREQ', 'HUMAN', 'FIGHTER_MAGE') == '1', 'races: human fighter/mage')
check(at('CLSRCREQ', 'ELF', 'DUALCLASS') == '1', 'races: elf dual')
check(at('CLSRCREQ', 'DWARF', 'MAGE') == '1', 'races: dwarf mage')
check(at('CLSRCREQ', 'DWARF', 'NOSUCHROW') == '1', 'races: missing row')
check(at('ALIGNMNT', 'C_E', 'PALADIN') == '0', 'races only: alignment unchanged')

options.alignment = 1
check(at('ALIGNMNT', 'C_E', 'PALADIN') == '1', 'alignment: chaotic evil paladin')
check(at('ALIGNMNT', 'L_G', 'DRUID') == '1', 'alignment: lawful good druid')

options.minimums = 1
check(at('ABCLASRQ', 'MIN_STR', 'PALADIN') == '3', 'minimums: creation class min 3')
check(at('ABRACERQ', 'MIN_STR', 'DWARF') == '3', 'minimums: creation race min 3')
check(at('ABRACERQ', 'MAX_STR', 'DWARF') == '18', 'minimums: race maximum kept')
check(at('ABDCSCRQ', 'MIN_STR', 'FIGHTER') == '0', 'minimums: dual source 0')
check(at('ABDCDSRQ', 'MIN_INT', 'MAGE') == '0', 'minimums: dual target 0')
check(at('KITLIST', 'ROWNAME', '1') == 'FOO', 'other tables untouched')

-- reputation fall
texts.FALLEN = '2DA V1.0\n0\n         FALLEN\nPALADIN  1\nRANGER   1\n'
check(at('FALLEN', 'FALLEN', 'PALADIN') == '1', 'fall off: paladin can fall')
options.fall = 1
check(at('FALLEN', 'FALLEN', 'PALADIN') == '0', 'fall on: paladin cannot fall')
check(at('FALLEN', 'FALLEN', 'RANGER') == '0', 'fall on: ranger cannot fall')

if fails == 0 then print('free rules: all checks passed') else print(fails .. ' failure(s)') os.exit(1) end
