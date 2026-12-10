--[[
Specialist memorize probe (tools/specmem/run_linux.sh). Our own code. New Game (SoA or ToB), chargen driven through
createCharScreen; race & class through IEX's Race & Class screen (IEXRC_*): SM_RACE, the classes SM_CLASSES (base
class IDs in pick order) and SM_KITS ({[class] = KITLIST row}). Then the engine's steps up to the first wizard
spell panels:
  - CHARGEN_CHOOSE_SPELLS (learn): the school spells first, then any;
  - CHARGEN_MEMORIZE_MAGE level 1: only spells of the specialist school (Blindness for an Illusionist), as many as
    the panel takes; Done must be clickable (CScreenCreateChar::IsDoneButtonClickable: a specialist must memorize one school spell, counted only for the
    spells whose mageSpells[level][resref].specialist flag ResetSpellTables set).
Logged at each step: CRE kit, LOCALS IEXMCKIT2/3, mageSpells[1].SPWI106.specialist, chargen.extraSpells.
SM_WILD (Wild Mage part, case cmt-wm): every school offered, no school spell flag, Done clickable after any choice,
and the caster level of the creation sprite follows LVLMODWM.
Output IEX/sm_out.txt (PASS / FAIL), status IEX/sm_status.txt; the runner presses ScrollLock while the status ends
with "- keys". Never saves.
--]]
SM = SM or {}
local S = SM
S.lines = S.lines or {}
S.state = S.state or 'boot'
S.passes, S.fails = S.passes or 0, S.fails or 0

local function writeFile(name, text) if IEX_WriteFile then return IEX_WriteFile(name, text) end return false end
function S.status(s)
	if IEX_Log then pcall(IEX_Log, '[SM] ' .. tostring(s)) end
	pcall(writeFile, 'sm_status.txt', tostring(s) .. '\n')
end
local function out(s) S.lines[#S.lines + 1] = s pcall(IEX_Log, '[SM] ' .. s) pcall(writeFile, 'sm_out.txt', table.concat(S.lines, '\n') .. '\n') end
local function check(label, ok, detail)
	if ok then S.passes = S.passes + 1 else S.fails = S.fails + 1 end
	out(('%s %s%s'):format(ok and 'PASS' or 'FAIL', label, detail and (' (' .. tostring(detail) .. ')') or ''))
end
local function finish()
	out(('summary: %d pass, %d fail'):format(S.passes, S.fails))
	S.state = 'done'
	S.status('DONE ' .. S.passes .. ' pass ' .. S.fails .. ' fail')
end

local function onStack(name) local ok, r = pcall(Infinity_IsMenuOnStack, name) return ok and r end
local function cc(method, ...) local f = createCharScreen[method] return f(createCharScreen, ...) end
local function doneClickable() local ok, r = pcall(cc, 'IsDoneButtonClickable') return ok and r end
local function popDone(what)
	if not doneClickable() then return what .. ': done not clickable' end
	Infinity_PopMenu()
	cc('OnDoneButtonClick')
	return what .. ': done'
end

local function sprite()
	local ok, sp = pcall(function() return EEex_GameObject_Get(IEX_Multiclass_Creation().sprite) end)
	return ok and sp or nil
end
local function schoolFlag(level, res)
	local ok, v = pcall(function() return mageSpells[level][res].specialist end)
	return ok and tostring(v) or 'n/a'
end
local function describe(where)
	local sp = sprite()
	local t = { where }
	if sp then
		local b = sp.m_baseStats
		pcall(function()
			t[#t + 1] = ('class %d kit 0x%X levels %d/%d/%d'):format(sp.m_typeAI.m_Class,
				b.m_mageSpecUpperWord * 0x10000 + b.m_mageSpecialization, b.m_level1, b.m_level2, b.m_level3)
		end)
		t[#t + 1] = ('IEXMCKIT2 %s IEXMCKIT3 %s'):format(tostring(EEex_Sprite_GetLocalInt(sp, 'IEXMCKIT2')),
			tostring(EEex_Sprite_GetLocalInt(sp, 'IEXMCKIT3')))
		if IEX_Multiclass_KitMask then t[#t + 1] = ('kit mask 0x%X'):format(IEX_Multiclass_KitMask(sp) or -1) end
	else
		t[#t + 1] = 'no creation sprite'
	end
	t[#t + 1] = 'SPWI106.specialist ' .. schoolFlag(1, 'SPWI106') .. ', SPWI110.specialist ' .. schoolFlag(1, 'SPWI110')
	t[#t + 1] = 'extraSpells ' .. tostring(chargen and chargen.extraSpells)
	out(table.concat(t, '; '))
end

-- Race & Class screen ------------------------------------------------------------------------------------------
local function raceClass()
	for i, r in ipairs(iexrcRaces or {}) do if r.id == SM_RACE then iexrcRaceRow = i end end
	IEXRC_RaceClick()
	for _, cls in ipairs(SM_CLASSES) do
		for i, b in ipairs(iexrcBase or {}) do
			if b.id == cls and not b.choice then iexrcBaseRow = i IEXRC_BaseClick() break end
		end
	end
	local kits = {}
	for i, k in ipairs(iexrcKits or {}) do
		if not k.header then
			kits[#kits + 1] = tostring(k.key) .. ':' .. tostring(k.row)
			local want = SM_KITS[k.key] or 0
			if k.row == want then iexrcKitRow = i IEXRC_KitClick() end
		end
	end
	out('kit rows offered: ' .. table.concat(kits, ' '))
	local picked = {}
	for key, row in pairs(IEX_MulticlassUI.kits or {}) do picked[#picked + 1] = tostring(key) .. '=' .. tostring(row) end
	out('kits picked: ' .. table.concat(picked, ' '))
	for i = 1, #(iexrcAlign or {}) do
		iexrcAlignRow = i IEXRC_AlignClick()
		if IEXRC_CanApply() then break end
	end
	if not IEXRC_CanApply() then return 'race & class: cannot apply (' .. tostring(IEXRC_Problem and IEXRC_Problem()) .. ')' end
	IEXRC_Apply()
	describe('after race & class')
	return 'race & class applied'
end

-- Engine steps -------------------------------------------------------------------------------------------------
local function profs()
	for _ = 1, 20 do
		if doneClickable() then break end
		for _, p in ipairs(chargen.proficiency or {}) do pcall(cc, 'OnProficiencyPlusMinusButtonClick', p.id, true) end
	end
end
local function skills()
	for _ = 1, 40 do
		if doneClickable() then break end
		for i = 0, 8 do pcall(cc, 'OnThiefSkillPlusMinusButtonClick', i, true) end
	end
end
local function isSchool(level, key) return schoolFlag(level, key) == 'true' end

-- SM_WILD (case cmt-wm): a Wild Mage part has no school: every school's spells offered, none flagged as a school
-- spell, Done clickable after any choice; and the creation sprite's wizard caster level follows LVLMODWM (bit 31 of
-- the kit mask kept next to the other parts' kits: CombinedKitMask)
local function spellSchool(res)
	local ok, v = pcall(function()
		local address = IEX_ResourceData(res, 0x3EE)
		return address and EEex_ReadU8(address + 0x25) or nil
	end)
	return ok and v or nil
end
local function learnSchools(list)
	local seen, n, flagged = {}, 0, {}
	for _, x in ipairs(list) do
		local sc = spellSchool(x.key)
		if sc and not seen[sc] then seen[sc] = true n = n + 1 end
		if schoolFlag(1, x.key) == 'true' then flagged[#flagged + 1] = x.key end
	end
	local t = {}
	for sc in pairs(seen) do t[#t + 1] = tostring(sc) end
	table.sort(t)
	return n, table.concat(t, ','), table.concat(flagged, ' ')
end
local function wildTable()
	local sp = sprite()
	if not sp then return 'no sprite', false end
	local base = IEX_Platform == 'win64' and 0x4c86 or 0x4c6e
	local a = EEex_UDToPtr(sp) + base + 1
	local saved = EEex_ReadU8(a)
	local plain = EEex_Sprite_GetCasterLevelForSpell(sp, 'SPWI102', false)
	local lvlmod = EEex_Resource_Load2DA('LVLMODWM')
	local got, match, changed = {}, 0, 0
	for k = 0, 19 do
		EEex_WriteU8(a, k)
		local w = EEex_Sprite_GetCasterLevelForSpell(sp, 'SPWI102', true)
		got[#got + 1] = tostring(w)
		if w == math.max(plain + (tonumber(lvlmod:getAtPoint(k, plain - 1)) or 0), 1) then match = match + 1 end
		if w ~= plain then changed = changed + 1 end
	end
	EEex_WriteU8(a, saved)
	return ('plain %s, wild by column: %s'):format(tostring(plain), table.concat(got, ' ')), match == 20 and changed > 0
end
local function memorizeWild()
	local list = chargen.choose_spell or {}
	local n, schools, flagged = learnSchools(list)
	describe('memorize mage panel (' .. #list .. ' spells)')
	out(('memorize list: %d schools (%s), flagged as school spells: %s'):format(n, schools, flagged))
	-- only spells without the school flag: a Wild Mage must not need one to finish
	for i = 1, #list do
		if schoolFlag(1, list[i].key) == 'true' then goto continue end
		for _ = 1, 4 do
			local before = chargen.extraSpells
			pcall(cc, 'OnMemorizeMageSpellButtonClick', i, 1)
			if chargen.extraSpells == before then break end
		end
		if doneClickable() then break end
		::continue::
	end
	describe('after memorizing')
	check(SM_LABEL .. ': memorize level 1 without a school-flagged spell: Done clickable', doneClickable() == true,
		'extraSpells ' .. tostring(chargen.extraSpells))
	local text, ok = wildTable()
	check(SM_LABEL .. ': wizard caster level follows LVLMODWM (wild mage bit kept)', ok, text)
	finish()
	return 'memorize checked'
end

local function learn()
	S.learnPanels = (S.learnPanels or 0) + 1
	local list = chargen.choose_spell or {}
	describe('learn panel ' .. S.learnPanels .. ' (' .. #list .. ' spells)')
	if SM_WILD and S.learnPanels == 1 then
		local n, schools, flagged = learnSchools(list)
		check(SM_LABEL .. ': learn list: spells of every school (no specialist filter)', n >= 8,
			('%d spells, %d schools (%s); flagged as school spells: %s'):format(#list, n, schools, flagged))
	end
	-- Blindness (the Illusionist's level-1 school spell) is learned, in place of an auto-picked spell if need be;
	-- then any spell until Done is clickable
	local b
	for i, x in ipairs(list) do if x.key == 'SPWI106' then b = i end end
	if b and not list[b].enabled then
		for i, x in ipairs(list) do if x.enabled and i ~= b then pcall(cc, 'OnLearnMageSpellButtonClick', i) break end end
		pcall(cc, 'OnLearnMageSpellButtonClick', b)
		out('learn: Blindness picked ' .. tostring(list[b].enabled))
	end
	for pass = 1, 2 do
		for i, x in ipairs(list) do
			if doneClickable() then break end
			if not x.enabled and (pass == 2 or (x.key == 'SPWI106')) then pcall(cc, 'OnLearnMageSpellButtonClick', i) end
		end
	end
	return popDone('learn ' .. S.learnPanels)
end

local function memorize()
	if SM_WILD then return memorizeWild() end
	local list = chargen.choose_spell or {}
	local idx
	for i, x in ipairs(list) do if x.key == 'SPWI106' then idx = i end end
	describe('memorize mage panel (' .. #list .. ' spells, SPWI106 at ' .. tostring(idx) .. ')')
	if not idx then check('memorize: Blindness (SPWI106) known', false) finish() return 'no Blindness' end
	for _ = 1, 12 do
		local before = chargen.extraSpells
		pcall(cc, 'OnMemorizeMageSpellButtonClick', idx, 1)
		if chargen.extraSpells == before then break end
	end
	describe('after memorizing Blindness')
	check(SM_LABEL .. ': memorize level 1 with Blindness only: Done clickable', doneClickable() == true,
		'extraSpells ' .. tostring(chargen.extraSpells))
	finish()
	return 'memorize checked'
end

local CG = {
	{ 'CHARGEN_DIFFICULTY', function() Infinity_PopMenu() cc('AcceptCharacter', currentDifficulty or 3) return 'difficulty' end },
	{ 'CHARGEN_NAME', function() charNameEdit = 'Spec Tester' return popDone('name') end },
	{ 'CHARGEN_HATEDRACE', function()
		local h = chargen.hatedRace and chargen.hatedRace[1]
		if h then cc('OnRacialEnemySelectButtonClick', h.id) end
		return popDone('hated race')
	end },
	{ 'CHARGEN_CUSTOMSOUNDS', function() return popDone('sounds') end },
	{ 'CHARACTER_COLOR', function() cc('OnDoneButtonClick') Infinity_PopMenu('CHARACTER_COLOR', 0, 0) return 'colors' end },
	{ 'CHARGEN_PORTRAIT', function() return popDone('portrait') end },
	{ 'CHARGEN_CHOOSE_SPELLS', learn },
	{ 'CHARGEN_MEMORIZE_MAGE', memorize },
	{ 'CHARGEN_MEMORIZE_PRIEST', function() return popDone('memorize priest') end },
	{ 'CHARGEN_HIGH_LEVEL_ABILITIES', function() return popDone('HLA') end },
	{ 'CHARGEN_PROFICIENCIES', function() profs() skills() profs() return popDone('proficiencies') end },
	{ 'CHARGEN_SKILLS', function() skills() return popDone('skills') end },
	{ 'CHARGEN_ABILITIES', function() pcall(cc, 'OnCheatyMcCheaterson') return popDone('abilities') end },
	{ 'IEXRC', raceClass }, { 'IEXRCU', raceClass }, { 'IEXRCL', raceClass },
	{ 'CHARGEN_GENDER', function() cc('OnGenderSelectButtonClick', 1) return popDone('gender') end },
}

local function chargenStep()
	for _, m in ipairs(CG) do
		if onStack(m[1]) then return m[2]() end
	end
	if onStack('CHARGEN') then
		cc('OnMenuButtonClick')
		return 'menu (step ' .. tostring(cc('GetCurrentStep')) .. ')'
	end
	return nil
end

local function onKey()
	if S.state == 'done' then return end
	if S.state == 'boot' then
		out(('case %s: race %d, classes %s'):format(SM_LABEL, SM_RACE, table.concat(SM_CLASSES, ',')))
		S.state = 'chargen'
		if SM_WILD then
			IEX_Multiclass_SetOption('races', 1)
			out('races option set to 1 (free): human C/M/T')
		end
		pcall(function() startEngine:OnSoAButtonClick(SM_SOA) end)
		startEngine:OnNewGameButtonClick()
		S.status('chargen - keys')
	elseif S.state == 'chargen' then
		local ok, r = pcall(chargenStep)
		if not ok then r = 'error: ' .. tostring(r) end
		S.cgSteps = (S.cgSteps or 0) + 1
		if r then out('chargen: ' .. r) end
		if S.state ~= 'done' then
			if S.cgSteps > 120 then check('chargen reached the memorize panel', false, 'stuck') finish()
			else S.status('chargen ' .. S.cgSteps .. ' - keys') end
		end
	end
end

pcall(EEex_Key_AddPressedListener, function(key)
	if key ~= EEex_Key_GetFromName('ScrollLock') then return end
	local ok, err = pcall(onKey)
	if not ok then out('key step error: ' .. tostring(err)) end
end)
pcall(EEex_Menu_AddMainFileLoadedListener, function() S.status('main file loaded - keys') end)
S.status('probe loaded')
