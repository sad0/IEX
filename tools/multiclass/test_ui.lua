-- Host test of lua/IEX_MulticlassUI.lua with stubbed engine functions (run from the repository root:
-- lua tools/multiclass/test_ui.lua). Table cells are from BG2EE 2.7.3 (KITTABLE, CLASTEXT, CLSRCREQ, ALIGNMNT); the
-- tables are cut down to the rows the test uses.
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
local A = { 'L_G', 'L_N', 'L_E', 'N_G', 'N_N', 'N_E', 'C_G', 'C_N', 'C_E' }
local function arow(name, cells) local r = { name } for c in cells:gmatch('%d') do r[#r + 1] = c end return r end
local tables = {
	KITTABLE = t2da('*', { 'HUMAN', 'ELF' }, { { 'FIGHTER', 'K_F_H', 'K_F_E' }, { 'MAGE', 'K_M_H', 'K_M_E' },
		{ 'THIEF', 'K_T_H', 'K_T_E' }, { 'PALADIN', 'K_P_H', '*' }, { 'DRUID', 'K_D_H', 'K_D_E' },
		{ 'SORCERER', 'K_S_H', 'K_S_E' }, { 'FIGHTER_MAGE', 'K_FM_H', 'K_FM_E' } }),
	K_F_H = t2da('0', { 'KIT' }, { { '1', '0' }, { '2', '1' } }),
	K_F_E = t2da('0', { 'KIT' }, { { '1', '0' }, { '2', '1' } }),
	K_M_E = t2da('0', { 'KIT' }, { { '1', '0' }, { '2', '2' } }),
	K_T_E = t2da('0', { 'KIT' }, { { '1', '0' }, { '2', '3' } }),
	K_P_H = t2da('0', { 'KIT' }, { { '1', '0' } }),
	K_D_E = t2da('0', { 'KIT' }, { { '1', '0' } }),
	K_S_E = t2da('0', { 'KIT' }, { { '1', '0' } }),
	KITLIST = t2da('*', { 'ROWNAME', 'LOWER', 'MIXED', 'HELP' },
		{ { '0', 'NONE', '0', '0', '0' }, { '1', 'BERSERKER', '100', '100', '101' }, { '2', 'ABJURER', '200', '200', '201' },
		{ '3', 'ASSASIN', '300', '300', '301' }, { '4', 'TRICKSTER', '400', '400', '401' } }),
	K_FM_E = t2da('0', { 'KIT' }, { { '1', '0' }, { '2', '4' } }),
	CLSRCREQ = t2da('0', { 'HUMAN', 'ELF' }, { { 'TRICKSTER', '0', '1' }, { 'BERSERKER', '1', '1' }, { 'ABJURER', '1', '1' }, { 'ASSASIN', '1', '1' },
		{ 'FIGHTER', '1', '1' }, { 'MAGE', '1', '1' }, { 'THIEF', '1', '1' }, { 'PALADIN', '1', '0' },
		{ 'DRUID', '1', '1' }, { 'SORCERER', '1', '1' }, { 'FIGHTER_MAGE', '0', '1' } }),
	CLASTEXT = t2da('-1', { 'MIXED', 'DESCSTR' }, { { 'FIGHTER', '1076', '9556' }, { 'MAGE', '1081', '9563' },
		{ 'THIEF', '1082', '9561' }, { 'PALADIN', '1078', '9557' }, { 'DRUID', '1083', '9559' },
		{ 'SORCERER', '1084', '9562' }, { 'FIGHTER_MAGE', '1090', '9570' }, { 'FIGHTER_SORCERER_THIEF', '5000', '5001' } }),
	ALIGNMNT = t2da('0', A, { arow('MAGE', '111111111'), arow('FIGHTER', '111111111'), arow('THIEF', '011111111'),
		arow('PALADIN', '100000000'), arow('DRUID', '000010000'), arow('SORCERER', '111111111'),
		arow('FIGHTER_MAGE', '111111111'), arow('BERSERKER', '000111111'), arow('ASSASIN', '011011011') }),
}
function EEex_Resource_Load2DA(name) return tables[name] or t2da('*', {}, {}) end
function Infinity_FetchString(n) return 'S' .. tostring(n) end
local stack = {}
function Infinity_IsMenuOnStack(m) return stack[m] == true end
function Infinity_PushMenu(m) stack[m] = true end
function Infinity_PopMenu(m) stack[m] = nil end
IEX_Features = { multiclass = 900 }

-- the creation screen: the engine's steps
local calls, step, kitScreen = {}, 3, false
local function log(s) calls[#calls + 1] = s end
createCharScreen = {
	GetCurrentStep = function() return step end,
	OnRaceSelectButtonClick = function(_, id) log('race ' .. id) end,
	OnClassSelectButtonClick = function(_, id) log('class ' .. id) end,
	OnKitSelectButtonClick = function(_, row) log('kit ' .. row) end,
	OnAlignmentSelectButtonClick = function(_, id) log(('align 0x%x'):format(id)) end,
	OnDoneButtonClick = function()
		log('done')
		if step == 3 then step = 4 stack.CHARGEN_RACE = nil
		elseif step == 4 then
			if kitScreen then step = 6 stack.CHARGEN_KIT = true else step = 7 end
		elseif step == 6 then step = 7 stack.CHARGEN_KIT = nil
		elseif step == 7 then step = 8 end
	end,
	OnMenuButtonClick = function() log('menu') end,
	OnCancelButtonClick = function() log('cancel') end,
}
function IEX_Multiclass_Classes()
	return { { name = 'FIGHTER_SORCERER_THIEF', sub = { 2, 19, 4 } }, { name = 'PALADIN_DRUID', sub = { 6, 11 } },
		{ name = 'FIGHTER_SORCERER', sub = { 2, 19 } }, { name = 'SORCERER_THIEF', sub = { 19, 4 } } }
end
function IEX_Multiclass_RaceAllowed(name, race) return race == 2 or name == 'PALADIN_DRUID' end
local assigned = { FIGHTER_SORCERER_THIEF = 75, PALADIN_DRUID = 60, FIGHTER_MAGE_DRUID = 80 }
function IEX_Multiclass_Assign(name) return assigned[name] end
local creationRace = 2
function IEX_Multiclass_Creation() return { sprite = 7, race = creationRace, class = 0 } end
local locals = {}
function EEex_GameObject_Get(id) return id == 7 and {} or nil end
function EEex_Sprite_SetLocalInt(_, n, v) locals[n] = v end

-- menus: loading, the race screen's onopen
local loadedMenus, mainListener, raceOnOpen = {}, nil, nil
function IEX_MenuLoadFile(name) loadedMenus[name] = true return true end
local raceMenu = { reference_onOpen = 'race_onopen' }
function EEex_Menu_Find(name) return name == 'CHARGEN_RACE' and raceMenu or nil end
function EEex_Menu_GetItemFunction(ref) return function() log('ui onopen') end end
function EEex_Menu_SetItemFunction(ref, f) if ref == 'race_onopen' then raceOnOpen = f end end
function EEex_Menu_AddMainFileLoadedListener(f) mainListener = f end
fontcolors = { B = 'FFCECECE' }

dofile('lua/IEX_MulticlassUI.lua')

-- the game's UI: IEXRC covers the race screen
mainListener()
check(loadedMenus.IEXRC and not loadedMenus.IEXRCU and fontcolors.X == 'FF7D7D7D', 'game UI: IEXRC loaded, grey added')
stack.CHARGEN_RACE = true
raceOnOpen()
check(calls[1] == 'ui onopen' and stack.IEXRC, 'race screen opened: UI onopen then IEXRC')
stack.IEXRC = nil
IEX_Features.multiclass = 0
raceOnOpen()
check(not stack.IEXRC, 'multiclass off: race screen kept')
IEX_Features.multiclass = 900
IEX_Features.multiclassCreation = false
raceOnOpen()
check(not stack.IEXRC, 'classes not offered (Multiclass = 0): race screen kept')
IEX_Features.multiclassCreation = true
step = 4 raceOnOpen() step = 3
check(not stack.IEXRC, 'not on the race step: race screen kept')
-- UI++: IEXRCU
rgChargenSteps = function() end
mainListener()
check(loadedMenus.IEXRCU, 'UI++: IEXRCU loaded')
raceOnOpen()
check(stack.IEXRCU, 'UI++: IEXRCU covers the race screen')

local M = IEX_MulticlassUI
chargen = { races = { { id = 1, name = 11, desc = 21 }, { id = 2, name = 12, desc = 22 } },
	class = { { id = 2, name = 1076, desc = 9556 }, { id = 1 }, { id = 7 } }, kit = { { id = 0 }, { id = 1 } } }
local function reset()
	calls, step, kitScreen, locals = {}, 3, false, {}
	stack = { CHARGEN = true, CHARGEN_RACE = true, IEXRCU = true, POPUP_INFO = true }
	IEXRC_OnOpen()
end
local function rowOf(id) for i, b in ipairs(iexrcBase) do if b.id == id then return i end end end
local function pick(id) iexrcBaseRow = rowOf(id) IEXRC_BaseClick() end
local function race(id) for i, r in ipairs(chargen.races) do if r.id == id then iexrcRaceRow = i end end IEXRC_RaceClick() end
local function kitRow(key, row)
	for i, k in ipairs(iexrcKits) do if not k.header and k.key == key and k.row == row then return i end end
end
local function kit(key, row) iexrcKitRow = kitRow(key, row) IEXRC_KitClick() end
local function aligns() local t = {} for _, a in ipairs(iexrcAlign) do t[#t + 1] = ('%x'):format(a.id) end return table.concat(t, ' ') end
local function align(id) for i, a in ipairs(iexrcAlign) do if a.id == id then iexrcAlignRow = i end end IEXRC_AlignClick() end

-- opening: the creation's race is picked
reset()
check(M.race == 2 and IEXRC_RaceSel(2) and not IEXRC_RaceSel(1) and IEXRC_Skin(true) == 1, 'race of the creation picked')
check(#iexrcBase == 11 and not IEXRC_CanApply() and IEXRC_Problem() == '', 'opening: 11 classes, nothing to apply')

-- 1. single class with kit: fighter berserker
pick(2)
check(M.cur and M.cur.kind == 'single' and M.cur.id == 2, 'fighter alone: the game class')
check(#iexrcKits == 3 and IEXRC_KitIsHeader(1) and IEXRC_KitText(1) == 'S1076' and kitRow(2, 0) and kitRow(2, 1),
	'fighter kits: title, no kit, berserker')
check(aligns() == '11 21 31 12 22 32 13 23 33', 'fighter alignments: all: ' .. aligns())
kit(2, 1)
check(IEXRC_KitSel(kitRow(2, 1)) and IEXRC_KitText(kitRow(2, 1)):sub(1, 2) == '> ', 'berserker picked')
check(aligns() == '21 31 22 32 23 33', 'berserker alignments (its own row): ' .. aligns())
check(not IEXRC_CanApply(), 'no alignment picked yet')
align(0x32)
check(IEXRC_CanApply(), 'fighter berserker ready')
kitScreen = true
IEXRC_Apply()
check(table.concat(calls, ',') == 'race 2,done,class 2,done,kit 1,done,align 0x32,done,menu',
	'fighter berserker: engine steps: ' .. table.concat(calls, ','))
check(not stack.IEXRCU and not stack.POPUP_INFO and not stack.CHARGEN_RACE and not stack.CHARGEN_KIT, 'screens closed')
check(currentChargenClass == 1 and currentChargenKit == 2 and currentChargenRace == 2, 'UI vars: class, kit, race rows')
check(chargen.alignment[currentChargenAlignment].id == 0x32, 'UI vars: alignment')
check(rgChargenStepRace == 1 and rgChargenStepClass == 1 and rgChargenStepKit == 1 and rgKitSelected == -1,
	'UI++ picks not applied again')

-- 2. fighter + mage: the game's FIGHTER_MAGE (elf), no kit
reset()
pick(2) pick(1)
check(M.cur and M.cur.kind == 'vanilla' and M.cur.id == 7, 'fighter/mage: the game class 7')
-- the game's multiclasses get one kit per part too (the engine has none for them)
check(#iexrcKits == 9 and IEXRC_KitText(1) == 'S1090' and kitRow('mc:FIGHTER_MAGE', 0) and kitRow('mc:FIGHTER_MAGE', 4) and IEXRC_KitText(4) == 'S1076'
	and kitRow(2, 0) and kitRow(2, 1) and kitRow(1, 0) and kitRow(1, 2),
	'fighter/mage: a mod kit of the multiclass (K_FM_E), then fighter and mage kits')
kit(2, 1)
kit('mc:FIGHTER_MAGE', 4)
check(M.kits['mc:FIGHTER_MAGE'] == 4 and M.kits[2] == 0 and M.kits[1] == 0, 'multiclass kit clears the parts\' kits')
kit(1, 2)
check(M.kits['mc:FIGHTER_MAGE'] == 0 and M.kits[1] == 2, 'a part kit clears the multiclass kit')
check(#iexrcAlign == 9 and M.align == nil, 'fighter/mage alignments')
kit(2, 1) kit(1, 2)
check(aligns() == '21 31 22 32 23 33', 'berserker/abjurer alignments: ' .. aligns())
align(0x22)
IEXRC_Apply()
check(table.concat(calls, ',') == 'race 2,done,class 7,kit 2,done,align 0x22,done,menu', 'fighter/mage steps: ' .. table.concat(calls, ','))
check(locals.IEXMCKIT2 == 1 and locals.IEXMCKIT3 == 0, 'fighter/mage: abjurer in the creature, berserker in LOCALS')
check(#chargen.kit == 2 and chargen.kit[currentChargenKit].id == 2, 'fighter/mage: one kit row per part')
reset()
pick(2) pick(1)
kit('mc:FIGHTER_MAGE', 4)
align(0x11)
IEXRC_Apply()
check(table.concat(calls, ',') == 'race 2,done,class 7,kit 4,done,align 0x11,done,menu', 'fighter/mage trickster steps: ' .. table.concat(calls, ','))
check(locals.IEXMCKIT2 == 0 and locals.IEXMCKIT3 == 0 and chargen.kit[currentChargenKit].id == 4, 'trickster: in the creature only')
check(chargen.class[currentChargenClass].id == 7, 'fighter/mage class row')

-- 3. fighter + sorcerer + thief: IEX class, one kit per part
reset()
pick(2) pick(19)
check(not IEXRC_BaseAllowed(rowOf(1)) and IEXRC_BaseAllowed(rowOf(4)), 'fighter/sorcerer: mage grey, thief allowed')
pick(1)
check(#M.picked == 2, 'a grey class is not picked')
pick(4)
check(M.cur and M.cur.kind == 'iex' and M.cur.name == 'FIGHTER_SORCERER_THIEF', 'F/S/T: IEX class')
check(IEXRC_BaseText(rowOf(4)) == '[3] S1082', 'pick order shown: ' .. IEXRC_BaseText(rowOf(4)))
kit(2, 1) kit(4, 3)
check(aligns() == '22 32 23 33', 'berserker + assassin + sorcerer alignments: ' .. aligns())
align(0x33)
IEXRC_Apply()
-- the sorcerer part has no kit: the creature keeps none (any CRE kit gives a sorcerer one more spell per level)
check(table.concat(calls, ',') == 'race 2,done,class 75,done,align 0x33,done,menu', 'F/S/T steps: ' .. table.concat(calls, ','))
check(locals.IEXMCKIT2 == 1 and locals.IEXMCKIT3 == 3, 'berserker and assassin kits in LOCALS')
check(chargen.class[currentChargenClass].id == 75 and chargen.class[currentChargenClass].name == 5000, 'IEX class row')
check(#chargen.kit == 3 and chargen.kit[1].name == 100 and chargen.kit[3].name == 300 and currentChargenKit == 1,
	'one kit entry per part, berserker current')
check(IEXRC_Help():find('^Class: S5000'), 'class shown: ' .. IEXRC_Help())

-- 4. paladin + druid (human): no common alignment, LG given with a message
creationRace = 1
reset()
check(M.race == 1, 'human')
pick(6) pick(11)
check(M.cur and M.cur.name == 'PALADIN_DRUID', 'paladin/druid: IEX class')
check(aligns() == '11' and M.align == 0x11 and M.forced, 'paladin/druid: LG given')
check(IEXRC_Problem():find('S' .. 0xf0043a, 1, true) and IEXRC_Problem():find('most virtuous'), 'forced message: ' .. IEXRC_Problem())
check(IEXRC_CanApply(), 'paladin/druid can be made')
IEXRC_Apply()
check(table.concat(calls, ',') == 'race 1,done,class 60,done,align 0x11,done,menu', 'P/D steps: ' .. table.concat(calls, ','))

-- 5. human: classes without a human class are grey
reset()
pick(2)
check(not IEXRC_BaseAllowed(rowOf(1)) and not IEXRC_BaseAllowed(rowOf(19)), 'human fighter: mage and sorcerer grey')

-- 6. live race change: elf F/S then human drops the sorcerer
creationRace = 2
reset()
pick(2) pick(19)
check(M.cur and M.cur.name == 'FIGHTER_SORCERER', 'elf fighter/sorcerer')
race(1)
check(M.race == 1 and #M.picked == 1 and M.picked[1] == 2 and M.cur.id == 2, 'human: sorcerer dropped, fighter kept')
check(IEXRC_Help() == 'Class: S1076\n\nS21', 'race description shown: ' .. IEXRC_Help())
race(2)
check(IEXRC_BaseAllowed(rowOf(19)), 'elf again: sorcerer allowed')
-- paladin is not allowed for elves (CLSRCREQ), but paladin/druid is (IEX race rule)
pick(2)
check(#M.picked == 0, 'fighter dropped')
check(IEXRC_BaseAllowed(rowOf(6)), 'elf: paladin allowed through paladin/druid')
pick(6)
check(not M.cur and IEXRC_Problem():find('cannot take this class'), 'elf paladin alone refused: ' .. IEXRC_Problem())

-- no free class ID
reset()
pick(19) pick(4)
align(0x22)
IEXRC_Apply()
check(calls[1] == nil and IEXRC_Help():find('no free class ID'), 'no class ID: nothing applied')

-- Back
reset()
IEXRC_Back()
check(not stack.IEXRCU and not stack.POPUP_INFO and not stack.CHARGEN_RACE and calls[1] == 'cancel', 'Back')

-- mod class choices (IEX_RaceClass_AddChoice): a fighter variant, refused in the game's FIGHTER_MAGE
local confirmed, cancelled = {}, {}
check(IEX_RaceClass_API == 1, 'API version')
check(IEX_RaceClass_AddChoice({ key = 'WM', base = 2, name = 'Weapon Master', desc = 'WM desc',
	allows = function(info) return info.name ~= 'FIGHTER_MAGE' end,
	onConfirm = function(info) confirmed[#confirmed + 1] = info end,
	onCancel = function(info) cancelled[#cancelled + 1] = info end }), 'choice added')
check(not IEX_RaceClass_AddChoice({ key = 'X', base = 99 }), 'unknown base refused')
reset()
local function wmRow() for i, b in ipairs(iexrcBase) do if b.choice then return i end end end
check(#iexrcBase == 12 and wmRow() == rowOf(2) + 1, 'choice row under fighter')
check(IEXRC_BaseText(wmRow()) == 'Weapon Master' and IEXRC_BaseAllowed(wmRow()), 'choice row shown, allowed')
iexrcBaseRow = wmRow() IEXRC_BaseClick()
check(#M.picked == 1 and M.picked[1] == 2 and IEXRC_BaseSel(wmRow()) and not IEXRC_BaseSel(rowOf(2)),
	'choice picked as the fighter part')
check(IEXRC_BaseText(wmRow()) == '[1] Weapon Master' and IEX_RaceClass_GetChoices()[2] == 'WM', 'choice marked')
check(#iexrcKits == 2 and IEXRC_KitText(1) == 'Weapon Master' and kitRow(2, 0), 'choice: no kit only')
check(IEXRC_Help():find('^Class: Weapon Master'), 'choice title: ' .. IEXRC_Help())
check(not IEXRC_BaseAllowed(rowOf(1)), 'choice: mage grey (FIGHTER_MAGE refused by the mod)')
pick(2)
check(#M.picked == 1 and IEXRC_BaseSel(rowOf(2)) and not IEXRC_BaseSel(wmRow()), 'plain fighter replaces the choice')
check(IEXRC_BaseAllowed(rowOf(1)), 'plain fighter: mage allowed')
iexrcBaseRow = wmRow() IEXRC_BaseClick()
align(0x22)
IEXRC_Apply()
check(#confirmed == 1 and confirmed[1].key == 'WM' and confirmed[1].class == 2 and confirmed[1].sprite == 7
	and confirmed[1].kind == 'single' and confirmed[1].parts[1] == 2 and confirmed[1].classRow.id == 2,
	'onConfirm: single fighter choice')
check(calls[#calls] == 'menu', 'choice: abilities screen opened')
reset()
check(#cancelled == 1 and cancelled[1].key == 'WM' and #M.picked == 0, 'Race & Class again: onCancel')
-- the choice as a part of an IEX class
iexrcBaseRow = wmRow() IEXRC_BaseClick()
pick(19) pick(4)
check(M.cur and M.cur.name == 'FIGHTER_SORCERER_THIEF' and IEXRC_Help():find('(Weapon Master)', 1, true),
	'IEX class with the choice: ' .. IEXRC_Help())
align(0x22)
IEXRC_Apply()
check(#confirmed == 2 and confirmed[2].class == 75 and confirmed[2].kind == 'iex' and #confirmed[2].parts == 3,
	'onConfirm: IEX class 75')
IEXRC_Back()
check(#cancelled == 2 and cancelled[2].class == 75, 'Back: onCancel')
-- another character: an old confirmation is dropped without a call
iexrcBaseRow = wmRow() IEXRC_BaseClick()
align(0x22)
IEXRC_Apply()
local oldCreation = IEX_Multiclass_Creation
IEX_Multiclass_Creation = function() return { sprite = 8, race = 2, class = 0 } end
reset()
check(#cancelled == 2 and #M.confirmed == 0, 'new character: no onCancel for the old one')
IEX_Multiclass_Creation = oldCreation
check(IEX_RaceClass_RemoveChoice('WM'), 'choice removed')
reset()
check(#iexrcBase == 11, 'removed choice: 11 rows')

-- action bars from the parts
local function bar(parts) local b = IEXMC_BarButtons(parts) local t = {} for i = 0, 11 do t[#t + 1] = b[i] end return table.concat(t, ' ') end
check(bar({ 2, 4, 11 }) == '5 27 28 4 12 11 3 14 21 22 23 10', 'fighter/thief/druid bar: ' .. bar({ 2, 4, 11 }))
check(bar({ 2, 20 }) == '5 27 28 4 11 29 30 14 21 22 23 10', 'fighter/monk bar: ' .. bar({ 2, 20 }))
check(bar({ 5, 6 }) == '5 27 28 2 12 13 3 14 21 22 23 10', 'paladin/bard bar: ' .. bar({ 5, 6 }))
-- more class buttons than slots: Thieving gives way (vanilla Cleric/Thief bar), then quick item slots 3 and 2
check(bar({ 3, 1, 4 }) == '5 27 28 4 13 11 3 14 21 22 12 10', 'cleric/mage/thief bar: ' .. bar({ 3, 1, 4 }))
check(bar({ 4, 5 }) == '5 27 28 2 4 11 3 14 21 22 12 10', 'thief/bard bar: ' .. bar({ 4, 5 }))
check(bar({ 3, 20, 5 }) == '5 27 28 2 4 13 3 14 21 12 11 10', 'cleric/monk/bard bar: ' .. bar({ 3, 20, 5 }))
check(bar({ 20, 5 }) == '5 27 28 2 4 11 3 14 21 22 12 10', 'monk/bard bar: ' .. bar({ 20, 5 }))
-- mods' listeners for the parts (lua/IEX_ActionbarParts.lua): Shadow Magic's Stealth for a Shadow Disciple
-- sorcerer part, Tactics Remix taking Turn Undead from the paladin
local function barc(parts, changes) local b = IEXMC_BarButtons(parts, changes) local t = {} for i = 0, 11 do t[#t + 1] = b[i] end return table.concat(t, ' ') end
check(barc({ 2, 19 }, { add = { 11 }, remove = { [26] = true } }) == '5 27 28 11 24 25 3 14 21 22 23 10',
	'fighter/sorcerer + stealth: ' .. barc({ 2, 19 }, { add = { 11 }, remove = { [26] = true } }))
check(barc({ 2, 19 }, { add = { 24, 3 }, remove = {} }) == bar({ 2, 19 }), 'kinds a caster has anyway are not class buttons')
check(barc({ 6, 4 }, { add = {}, remove = { [13] = true } }) == '5 27 28 4 12 11 3 14 21 22 23 10',
	'paladin/thief without turn undead: ' .. barc({ 6, 4 }, { add = {}, remove = { [13] = true } }))
check(barc({ 3, 1, 4 }, { add = { 2 }, remove = {} }) == '5 27 28 4 13 11 3 14 21 12 2 10',
	'C/M/T + a fourth class button: overflow to quick items 3 and 2: ' .. barc({ 3, 1, 4 }, { add = { 2 }, remove = {} }))
-- a mod's kit of a game multiclass inside a 3-class IEX class: fighter/mage kit (K_FM_E row 4) for fighter + mage,
-- the druid part apart
do
	local classes = IEX_Multiclass_Classes
	IEX_Multiclass_Classes = function()
		local t = classes()
		t[#t + 1] = { name = 'FIGHTER_MAGE_DRUID', sub = { 2, 1, 11 } }
		return t
	end
	reset()
	pick(2) pick(1) pick(11)
	check(M.cur and M.cur.name == 'FIGHTER_MAGE_DRUID', 'F/M/D: IEX class')
	check(kitRow('mc:FIGHTER_MAGE', 4) and kitRow(2, 1) and kitRow(11, 0), 'F/M/D: fighter/mage kit offered with the parts\' kits')
	kit(2, 1)
	kit('mc:FIGHTER_MAGE', 4)
	check(M.kits[2] == 0 and M.kits[1] == 0 and M.kits['mc:FIGHTER_MAGE'] == 4, 'F/M/D: whole kit clears fighter and mage kits')
	align(0x22)
	IEXRC_Apply()
	check(table.concat(calls, ',') == 'race 2,done,class 80,kit 4,done,align 0x22,done,menu', 'F/M/D steps: ' .. table.concat(calls, ','))
	check(locals.IEXMCKIT2 == 0 and #chargen.kit == 2 and chargen.kit[1].id == 4, 'F/M/D: trickster in the creature, druid row')
	reset()
	pick(2) pick(11)
	check(not kitRow('mc:FIGHTER_MAGE', 4), 'fighter/druid: no fighter/mage kit')
	IEX_Multiclass_Classes = classes
end

-- lefreut's Enhanced UI: IEXRCL, its buttons at the y of LeUI's race screen buttons (SoD skin: 640), red added
do
	rgChargenSteps = nil
	LeUI_uiStrings = {}
	fontcolors = { B = 'FFCECECE' }
	local left, right = { area = { x = 210, y = 653, w = 234, h = 44 } }, { area = { x = 464, y = 653, w = 234, h = 44 } }
	raceMenu.items = { area = { x = 0, y = 0, w = 864, h = 710 },
		next = { area = { x = 0, y = 0, w = 0, h = 0 }, next = { area = { x = 210, y = 640, w = 234, h = 44 } } } }
	function IEX_MenuEachItem(menu, fn)
		local it = menu.items
		while it do if fn(it) then return it end it = it.next end
	end
	function EEex_Menu_GetItem(n) return ({ iexrclLeft = left, iexrclRight = right })[n] end
	loadedMenus = {}
	mainListener()
	check(loadedMenus.IEXRCL and not loadedMenus.IEXRC and not loadedMenus.IEXRCU, 'LeUI: IEXRCL loaded')
	check(left.area.y == 640 and right.area.y == 640, 'LeUI: buttons moved to the race screen buttons y')
	check(fontcolors.X == 'FF7D7D7D' and fontcolors.R == 'FFD03C3C', 'LeUI: grey and red added')
	stack = { CHARGEN = true, CHARGEN_RACE = true }
	step = 3
	raceOnOpen()
	check(stack.IEXRCL and not stack.IEXRC, 'LeUI: IEXRCL covers the race screen')
	IEXRC_Back()
	check(not stack.IEXRCL and not stack.CHARGEN_RACE, 'LeUI: Back closes IEXRCL')
	LeUI_uiStrings = nil
end

if fails > 0 then print(fails .. ' failure(s)') os.exit(1) end
print('multiclass UI: all tests passed')
