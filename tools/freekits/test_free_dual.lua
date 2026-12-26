-- Host test of lua/IEX_FreeDual.lua (run from the repository root: lua tools/freekits/test_free_dual.lua).
-- Tables are cut-down stubs (alignment and ability values chosen for the test, not BG2EE's own numbers).
local fails = 0
local function check(cond, what) if not cond then fails = fails + 1 print('FAIL ' .. what) end end

local function t2da(default, columns, rows)
	local o = {}
	function o:getAtPoint(x, y) local row = rows[y + 1] return row and row[x + 2] or default end
	function o:getDimensions() return #columns, #rows end
	function o:getDefault() return default end
	function o:getAtLabels(c, r)
		for _, row in ipairs(rows) do
			if row[1] == r then
				for i, col in ipairs(columns) do if col == c then return row[i + 1] end end
			end
		end
		return default
	end
	return o
end
local tables = {
	CLASTEXT = t2da('-1', { 'MIXED', 'DESCSTR' }, { { 'PALADIN', '1078', '9558' }, { 'MONK', '33', '34' } }),
	ALIGNMNT = t2da('0', { 'L_G', 'N_N', 'C_E' }, { { 'PALADIN', '1', '0', '0' }, { 'MONK', '1', '0', '0' },
		{ 'CAVALIER', '1', '0', '0' }, { 'INQUISITOR', '1', '0', '0' }, { 'BLACKGUARD', '0', '0', '1' },
		{ 'DARK_MOON', '1', '0', '1' }, { 'BARD', '0', '1', '0' }, { 'SORCERER', '0', '1', '0' },
		{ 'SHAMAN', '0', '1', '0' }, { 'FIGHTER', '1', '1', '1' }, { 'MAGE', '1', '1', '1' } }),
	MXSPLBRD = t2da('0', { '1', '2' }, { { '1', '0', '0' } }),
	SPLSRCKN = t2da('0', { '1', '2' }, { { '1', '2', '0' } }),
	SPLSHMKN = t2da('0', { '1', '2' }, { { '1', '2', '0' } }),
	KITTABLE = t2da('*', { 'HUMAN', 'ELF' }, { { 'PALADIN', 'K_P_H', 'K_P_E' }, { 'MONK', 'K_MO_H', '*' } }),
	K_P_H = t2da('*', { 'KIT' }, { { '0', '0' }, { '1', '4' }, { '2', '5' }, { '3', '6' } }),
	K_P_E = t2da('*', { 'KIT' }, { { '0', '0' } }),
	K_MO_H = t2da('*', { 'KIT' }, { { '0', '0' }, { '1', '7' } }),
	-- ROWNAME LOWER MIXED HELP a b c CLASS KITIDS
	KITLIST = t2da('*', { 'ROWNAME', 'LOWER', 'MIXED', 'HELP', 'a', 'b', 'c', 'CLASS', 'KITIDS' }, {
		{ '0', 'RESERVE', '0', '0', '0', '0', '0', '0', '0', '0' }, { '1', 'K1', '0', '0', '0', '0', '0', '0', '2', '0' },
		{ '2', 'K2', '0', '0', '0', '0', '0', '0', '2', '0' }, { '3', 'K3', '0', '0', '0', '0', '0', '0', '2', '0' },
		{ '4', 'CAVALIER', '104', '0', '304', '0', '0', '0', '6', '0x4004' },
		{ '5', 'INQUISITOR', '105', '0', '305', '0', '0', '0', '6', '0x4005' },
		{ '6', 'BLACKGUARD', '106', '0', '306', '0', '0', '0', '6', '0x4006' },
		{ '7', 'DARK_MOON', '107', '0', '307', '0', '0', '0', '20', '0x4007' } }),
	CLSRCREQ = t2da('1', { 'HUMAN', 'ELF' }, { { 'INQUISITOR', '1', '0' } }),
	ABDCDSRQ = t2da('0', { 'MIN_STR', 'MIN_DEX', 'MIN_CON', 'MIN_INT', 'MIN_WIS', 'MIN_CHR' },
		{ { 'PALADIN', '17', '0', '0', '0', '0', '17' }, { 'MONK', '0', '17', '0', '0', '17', '0' },
			{ 'INQUISITOR', '0', '0', '0', '0', '18', '0' } }),
	ABDCSCRQ = t2da('0', { 'MIN_STR', 'MIN_DEX', 'MIN_CON', 'MIN_INT', 'MIN_WIS', 'MIN_CHR' },
		{ { 'FIGHTER', '15', '0', '0', '0', '0', '0' } }),
}
function EEex_Resource_Load2DA(name) return tables[name] end
local option, extOption = 1, 0
function IEX_Multiclass_GetOption(n)
	if n == 'dual' then return option elseif n == 'dualext' then return extOption end
	return 0
end
local classes = {
	{ name = 'FIGHTER_PALADIN', id = 70, sub = { 2, 6 } },
	{ name = 'FIGHTER_MONK', sub = { 2, 20 } },
	{ name = 'FIGHTER_PALADIN_MONK', id = 90, sub = { 2, 6, 20 } },
	{ name = 'FIGHTER_BARD', id = 25, sub = { 2, 5 } },
	{ name = 'FIGHTER_SORCERER', id = 23, sub = { 2, 19 } },
	{ name = 'FIGHTER_SHAMAN', id = 22, sub = { 2, 21 } },
	{ name = 'MAGE_BARD', id = 53, sub = { 1, 5 } },
	{ name = 'SHAMAN_MAGE', id = 54, sub = { 21, 1 } },
	{ name = 'FIGHTER_PALADIN_THIEF', id = 120, sub = { 2, 6, 4 } },
	{ name = 'FIGHTER_MONK_THIEF', sub = { 2, 20, 4 } },
}
local subClasses = { [70] = { 2, 6 }, [25] = { 2, 5 } }
function IEX_Multiclass_SubClasses(id) return subClasses[id] end
function IEX_Multiclass_Classes() return classes end
local assigned
function IEX_Multiclass_Assign(name)
	assigned = name
	for _, c in ipairs(classes) do if c.name == name then c.id = c.id or 80 return c.id end end
end

local function sprite(t)
	local s = { locals = {}, m_startTypeAI = { m_Class = t.class or 2, m_Race = t.race or 1, m_Alignment = t.align or 0x11 },
		m_baseStats = { m_level1 = t.level or 7, m_level2 = t.level2 or 6, m_level3 = 0, m_STRBase = t.str or 18, m_DEXBase = t.dex or 18, m_CONBase = 16,
			m_INTBase = 10, m_WISBase = t.wis or 18, m_CHRBase = t.chr or 18 } }
	return s
end
local objects = {}
function EEex_GameObject_Get(id) return objects[id] end
function EEex_Sprite_GetInPortrait(slot) return objects[100 + slot] end
function EEex_Sprite_SetLocalInt(s, n, v) if not s.noLocals then s.locals[n] = v end end
function EEex_Sprite_GetLocalInt(s, n) return s.locals[n] or 0 end

dofile('lua/IEX_FreeDual.lua')

-- human lawful good fighter: paladin and monk
objects[1] = sprite({})
local list = IEX_FreeDual_List(objects[1])
check(#list == 2 and list[1].id == 6 and list[2].id == 20, 'fighter L_G: paladin and monk')
check(list[1].name == 1078 and list[1].desc == 9558, 'paladin strings from CLASTEXT')

-- chargen.class gets them after the engine's entries, without duplicates
chargen = { class = { { id = 1, name = 1, desc = 1 } } }
check(IEX_FreeDual_Targets(1) == 3, 'Targets: 1 engine + 2 free')
check(IEX_FreeDual_Targets(1) == 3, 'Targets: no duplicate on a second call')

-- alignment, race, minimums, source class, option
check(#IEX_FreeDual_List(sprite({ align = 0x33 })) == 0, 'chaotic evil: none')
check(#IEX_FreeDual_List(sprite({ race = 2 })) == 0, 'elf: none')
local noChr = IEX_FreeDual_List(sprite({ chr = 10 }))
check(#noChr == 1 and noChr[1].id == 20, 'CHR 10: monk only')
-- (milestone d: a paladin source has targets, checked below)
option = 0
check(#IEX_FreeDual_List(objects[1]) == 0, 'option off: none')
option = 1

-- the button: level 2+, source minimums
objects[100] = sprite({})
objects[101] = sprite({ level = 1 })
objects[102] = sprite({ str = 12 })
check(IEX_FreeDual_HasTarget(0) == true, 'button: fighter 7')
check(IEX_FreeDual_HasTarget(1) == false, 'button: level 1')
check(IEX_FreeDual_HasTarget(2) == false, 'button: STR below ABDCSCRQ')

-- GetDualClass answer
check(IEX_FreeDual_ClassFor(2, 6) == 70 and IEX_FreeDual_ClassFor(6, 2) == 70, 'ClassFor: both orders')
check(IEX_FreeDual_ClassFor(2, 20) == 0, 'ClassFor: no ID yet')
check(IEX_FreeDual_ClassFor(2, 2) == 0, 'ClassFor: same class')

-- MakeDualClass: assigns the ID and writes IEXDUAL
objects[2] = sprite({})
check(IEX_FreeDual_Prepare(2, 2, 20) == 80 and assigned == 'FIGHTER_MONK', 'Prepare: monk gets an ID')
check(objects[2].locals.IEXDUAL == 2, 'Prepare: IEXDUAL = fighter')
check(IEX_FreeDual_Prepare(2, 2, 3) == 0, 'Prepare: cleric is the engine\'s pair')
objects[3] = sprite({})
objects[3].noLocals = true
check(IEX_FreeDual_Prepare(3, 2, 6) == 0, 'Prepare: no LOCALS, nothing made')

-- kits of the new class: human file, CLSRCREQ, ALIGNMNT, kit minimums
local function rows(list) local r = {} for _, k in ipairs(list) do r[#r + 1] = k.row end return table.concat(r, ',') end
check(rows(IEX_FreeDual_Kits(sprite({}), 6)) == '4,5', 'paladin kits L_G: cavalier, inquisitor (not blackguard)')
check(rows(IEX_FreeDual_Kits(sprite({ wis = 17 }), 6)) == '4', 'WIS 17: no inquisitor (ABDCDSRQ)')
check(rows(IEX_FreeDual_Kits(sprite({}), 20)) == '7', 'monk kits: dark moon')
check(rows(IEX_FreeDual_Kits(sprite({}), 3)) == '', 'cleric is not a free target: no kits')
local k5 = IEX_FreeDual_Kits(sprite({}), 6)[2]
check(k5.name == 105 and k5.desc == 305, 'kit strrefs from KITLIST LOWER / HELP')

-- Prepare writes the picked kit in IEXMCKIT2, 0 when none or no longer allowed
IEX_FreeDual_Targets(4)
objects[4] = sprite({})
IEX_FreeDual.kit[6] = 5
check(IEX_FreeDual_Prepare(4, 2, 6) == 70 and objects[4].locals.IEXMCKIT2 == 5, 'Prepare: inquisitor in IEXMCKIT2')
check(next(IEX_FreeDual.kit) == nil, 'Prepare: pick cleared')
objects[5] = sprite({ wis = 10 })
IEX_FreeDual.kit[6] = 5
check(IEX_FreeDual_Prepare(5, 2, 6) == 70 and objects[5].locals.IEXMCKIT2 == 0, 'Prepare: kit no longer allowed -> 0')
objects[6] = sprite({})
check(IEX_FreeDual_Prepare(6, 2, 6) == 70 and objects[6].locals.IEXMCKIT2 == 0, 'Prepare: no pick -> 0')

-- milestone (c): bard, sorcerer, shaman for a true neutral fighter; a mage gets neither bard nor shaman
local function ids(list) local r = {} for _, t in ipairs(list) do r[#r + 1] = t.id end table.sort(r) return table.concat(r, ',') end
check(ids(IEX_FreeDual_List(sprite({ align = 0x22 }))) == '5,19,21', 'TN fighter: bard, sorcerer, shaman')
check(ids(IEX_FreeDual_List(sprite({ align = 0x22, class = 1 }))) == '5,21', 'TN mage: bard and shaman (no sorcerer)')
-- IEX #12 follow-up: the engine's six classes also get each other when the pair has an IEX class (ranger -> mage)
table.insert(classes, { name = 'MAGE_RANGER', id = 34, sub = { 1, 12 } })
table.insert(classes, { name = 'THIEF_RANGER', id = 35, sub = { 4, 12 } })
check(ids(IEX_FreeDual_List(sprite({ align = 0x22, class = 12 }))) == '1', 'TN ranger: mage (IEX class; thief has no row in the test ALIGNMNT, so no alignment allows it)')
check(IEX_FreeDual_ClassFor(12, 1) == 34, 'ClassFor: ranger -> mage = MAGE_RANGER')
objects[13] = sprite({ class = 12, align = 0x22 })
check(IEX_FreeDual_Prepare(13, 12, 1) == 34 and objects[13].locals.IEXDUAL == 12, 'Prepare: ranger -> mage')
check(IEX_FreeDual_Prepare(13, 2, 3) == 0, 'Prepare: fighter -> cleric stays the engine\'s (no IEX class)')
objects[7] = sprite({ align = 0x22, class = 1 })
check(IEX_FreeDual_Prepare(7, 1, 5) == 53, 'Prepare: mage -> bard (MAGE_BARD)')
objects[8] = sprite({ align = 0x22 })
check(IEX_FreeDual_Prepare(8, 2, 21) == 22, 'Prepare: fighter -> shaman')
-- spells learned at level 1 on the dual-class panel
check(IEX_FreeDual_SpellCount(5) == 0, 'bard with no level 1 slot: no spell panel')
tables.MXSPLBRD = t2da('0', { '1' }, { { '1', '1' } })
check(IEX_FreeDual_SpellCount(5) == 2, 'bard with 1 slot: 2 spells (MXSPLBRD + 1)')
check(IEX_FreeDual_SpellCount(19) == 2 and IEX_FreeDual_SpellCount(21) == 2, 'sorcerer, shaman: SPLSRCKN / SPLSHMKN')
check(IEX_FreeDual_SpellCount(6) == 0, 'paladin: no spell panel')

-- the wizard book kept aside and given back around the engine's spell panel
local book = {}
function EEex_Sprite_GetKnownMageSpellsIterator(s)
	local i = 0
	return function() i = i + 1 local e = s.book and s.book[i] if e then return e[1], i, e[2] end end
end
local added = {}
function IEX_FreeDual_AddKnownMage(id, res, level)
	added[#added + 1] = level .. ':' .. res
	local s = objects[id]
	s.book[#s.book + 1] = { level, res }
	return true
end
objects[9] = sprite({ class = 1 })
objects[9].book = { { 0, 'SPWI112' }, { 1, 'SPWI211' } }
check(IEX_FreeDual_SaveBook(9) == 1, 'SaveBook: 2 spells kept')
objects[9].book = { { 0, 'SPWI112' } }  -- the panel left one known
check(IEX_FreeDual_RestoreBook(9) == 1 and added[1] == '1:SPWI211', 'RestoreBook: only the missing spell, its level')
check(IEX_FreeDual_RestoreBook(9) == 0, 'RestoreBook: once')
objects[10] = sprite({})
objects[10].book = {}
check(IEX_FreeDual_SaveBook(10) == 0, 'SaveBook: empty book, nothing kept')

-- milestone (d): paladin, monk, bard, sorcerer, shaman as the old class
check(ids(IEX_FreeDual_List(sprite({ class = 6 }))) == '2', 'L_G paladin 7: fighter (FIGHTER_PALADIN)')
check(ids(IEX_FreeDual_List(sprite({ class = 5, align = 0x22 }))) == '1,2', 'TN bard: fighter and mage')
objects[103] = sprite({ class = 6 })
check(IEX_FreeDual_HasTarget(3) == true, 'button: paladin 7 has a target')
objects[11] = sprite({ class = 6 })
check(IEX_FreeDual_Prepare(11, 6, 2) == 70 and objects[11].locals.IEXDUAL == 6, 'Prepare: paladin -> fighter, IEXDUAL 6')
objects[12] = sprite({ class = 5, align = 0x22 })
check(IEX_FreeDual_Prepare(12, 5, 1) == 53, 'Prepare: bard -> mage (MAGE_BARD)')
objects[13] = sprite({ class = 2 })
check(IEX_FreeDual_Prepare(13, 2, 1) == 0, 'Prepare: fighter -> mage is the engine\'s pair')

-- extended dual-class (docs/FREE_DUAL_EXT.md): two classes -> a third
check(#IEX_FreeDual_List(sprite({ class = 9 })) == 0, 'ext off: fighter/thief has no target')
extOption = 1
option = 0
-- vanilla FIGHTER_THIEF (9), L_G: paladin (FIGHTER_PALADIN_THIEF has an ID) and monk (FIGHTER_MONK_THIEF, none yet)
check(ids(IEX_FreeDual_List(sprite({ class = 9 }))) == '6,20', 'ext: fighter/thief -> paladin, monk')
check(ids(IEX_FreeDual_List(sprite({ class = 2 }))) == '', 'ext only: a single class gets nothing (Free Dual Class off)')
check(#IEX_FreeDual_List(sprite({ class = 9, race = 2 })) == 0, 'ext: elf multiclass refused without Free Races')
objects[104] = sprite({ class = 9 })
objects[105] = sprite({ class = 9, level2 = 1 })
check(IEX_FreeDual_HasTarget(4) == true, 'ext button: fighter 7 / thief 6')
check(IEX_FreeDual_HasTarget(5) == false, 'ext button: a class at level 1')
check(IEX_FreeDual_ClassFor(9, 6) == 120, 'ext ClassFor: fighter/thief + paladin')
objects[14] = sprite({ class = 9 })
objects[14].locals.IEXMCKIT2 = 0
check(IEX_FreeDual_Prepare(14, 9, 6) == 120, 'ext Prepare: FIGHTER_PALADIN_THIEF')
check(objects[14].locals.IEXDUAL == 2 and objects[14].locals.IEXDUAL2 == 4, 'ext Prepare: IEXDUAL fighter, IEXDUAL2 thief')
check(IEX_FreeDual_Prepare(14, 9, 2) == 0, 'ext Prepare: a class it already has')
-- an IEX dual-class (FIGHTER_PALADIN, 70) dual-classed again: into monk
objects[15] = sprite({ class = 70 })
check(IEX_FreeDual_Prepare(15, 70, 20) == 90 and objects[15].locals.IEXDUAL2 == 6, 'ext Prepare: re-dual FIGHTER_PALADIN -> monk')
-- extended, case A: a single class dual-classes into a two-class class (PALADIN_MONK, 95)
classes[#classes + 1] = { name = 'PALADIN_MONK', id = 95, sub = { 6, 20 } }
subClasses[95] = { 6, 20 }
local fl = IEX_FreeDual_List(sprite({}))
check(ids(fl) == '95' and fl[1].pair[1] == 6 and fl[1].pair[2] == 20, 'into: L_G fighter -> PALADIN_MONK (triple FIGHTER_PALADIN_MONK)')
check(#IEX_FreeDual_List(sprite({ chr = 10 })) == 0, 'into: CHR 10 fails paladin ABDCDSRQ, no pair')
check(#IEX_FreeDual_List(sprite({ align = 0x22 })) == 0, 'into: TN fails both alignments')
option = 1
check(ids(IEX_FreeDual_List(sprite({}))) == '6,20,95', 'into + Free Dual Class: singles then the pair')
option = 0
objects[106] = sprite({})
check(IEX_FreeDual_HasTarget(6) == true, 'into button: fighter 7, ext only')
check(IEX_FreeDual_ClassFor(2, 95) == 90, 'into ClassFor: fighter + PALADIN_MONK -> FIGHTER_PALADIN_MONK')
objects[16] = sprite({})
objects[16].locals.IEXDUAL2, objects[16].locals.IEXMCKIT2 = 9, 9
check(IEX_FreeDual_Prepare(16, 2, 95) == 90, 'into Prepare: FIGHTER_PALADIN_MONK')
check(objects[16].locals.IEXDUAL == 2 and objects[16].locals.IEXDUAL2 == 0 and objects[16].locals.IEXMCKIT2 == 0, 'into Prepare: IEXDUAL fighter, IEXDUAL2 0, no kit')
check(IEX_FreeDual_Prepare(17, 6, 95) == 0, 'into Prepare: the old class is in the pair')
extOption, option = 0, 1

if fails > 0 then print(fails .. ' failure(s)') os.exit(1) end
print('free dual: all checks passed')
