--[[
Career rules probe (docs/MODDERS.md "Career rules", src/core/career.cpp, lua/IEX_Career.lua). Our own code. One game
session on Player1 of the "CAREER" save (Chapter 1 Start). Every case sets Player1 up (class, levels, XP 0, stats 18,
LOCALS), optionally gives the thief slot (4) the career of a "warlock-like" class:
    { xp = 'MAGE', thac0 = 'CLERIC', attacks = 'none', symbol = 'WARLOCK' }
(the runner adds LUABBR rows WARLOCK -> Ma0, FIGHTER_WARLOCK -> FM0 and an LUNUMAB row WARLOCK = MAGE's), then
gives XP and runs the engine's level-ups, and checks levels (character screen level-up), the record screen numbers
(IEX_Sprite_GetExperience = CGameSprite::GetExperience), base THAC0, the HLA list offered and attacks per round.
CT_MODE 'world': the cases below, then SaveGame(9) (a quick save) with a Fighter/Warlock at 5,000 XP.
CT_MODE 'reload': loads that save, checks the rules, levels and records, levels up once more.
Output IEX/career_out.txt, status IEX/career_status.txt (the runner sends F11 while it ends with "- keys").
--]]

CT = CT or {}
local S = CT
S.lines = S.lines or {}
S.state = S.state or 'boot'
S.passes = S.passes or 0
S.fails = S.fails or 0
S.rows = S.rows or {}
local MODE = CT_MODE or 'world'

local function writeFile(name, text) if IEX_WriteFile then return IEX_WriteFile(name, text) end return false end
function S.status(s)
	if IEX_Log then pcall(IEX_Log, '[CT] ' .. tostring(s)) end
	pcall(writeFile, 'career_status.txt', tostring(s) .. '\n')
end
function S.flush() pcall(writeFile, 'career_out.txt', table.concat(S.lines, '\n') .. '\n') end
local function out(s) S.lines[#S.lines + 1] = s pcall(IEX_Log, '[CT] ' .. s) S.flush() end

local MAGE, FIGHTER, CLERIC, THIEF = 1, 2, 3, 4
local ROW = { [1] = 'MAGE', [2] = 'FIGHTER', [3] = 'CLERIC', [4] = 'THIEF' }
local WARLOCK = { xp = 'MAGE', thac0 = 'CLERIC', attacks = 'none', symbol = 'WARLOCK' }
local NO_APR = { attacks = 'none' }

-- Cases ----------------------------------------------------------------------------------------------------------
-- cls: class ID; parts: base classes in level-slot order; careers: {[slot] = rules}; rounds: XP given before each
-- level-up round with the levels expected after it ({[part] = level}, nil = computed from XPLEVEL with the career's
-- row); levels: start levels; apr: no level-up, attacks per round compared with case `aprOf`.
local CASES = {
	{ id = 'FT', what = 'Fighter/Thief control', cls = 9, parts = { FIGHTER, THIEF },
		rounds = { { xp = 4000, want = { [FIGHTER] = 2, [THIEF] = 2 } }, { xp = 1000, want = { [FIGHTER] = 2, [THIEF] = 3 } } } },
	{ id = 'FW', what = 'Fighter/Warlock (thief slot, Mage XP)', cls = 9, parts = { FIGHTER, THIEF }, careers = { [THIEF] = WARLOCK },
		rounds = { { xp = 4000, want = { [FIGHTER] = 2, [THIEF] = 1 } }, { xp = 1000, want = { [FIGHTER] = 2, [THIEF] = 2 } } } },
	{ id = 'W', what = 'pure Warlock to 3,000,000 XP (HLA)', cls = THIEF, parts = { THIEF }, careers = { [THIEF] = WARLOCK },
		rounds = { { xp = 3000000, hla = { has = 'Alacrity', hasNot = 'Use Any Item' } } } },
	{ id = 'T', what = 'pure Thief control to 3,000,000 XP', cls = THIEF, parts = { THIEF },
		rounds = { { xp = 3000000 } } },
	{ id = 'FW3M', what = 'Fighter/Warlock to 3,000,000 XP (HLA)', cls = 9, parts = { FIGHTER, THIEF }, careers = { [THIEF] = WARLOCK },
		rounds = { { xp = 3000000, hla = { has = 'Alacrity', has2 = 'Whirlwind', hasNot = 'Use Any Item' } } } },
	{ id = 'FT3M', what = 'Fighter/Thief control to 3,000,000 XP (HLA)', cls = 9, parts = { FIGHTER, THIEF },
		rounds = { { xp = 3000000, hla = { has = 'Whirlwind', hasNot = 'Alacrity' } } } },
	{ id = 'A1', what = 'Fighter 13, attacks control', cls = FIGHTER, parts = { FIGHTER }, levels = { 13 }, apr = true },
	{ id = 'A2', what = 'Fighter 13 with attacks = none', cls = FIGHTER, parts = { FIGHTER }, levels = { 13 },
		careers = { [FIGHTER] = NO_APR }, apr = true, aprOf = 'A1', aprLess = true },
	{ id = 'A3', what = 'Fighter/Thief 13/13, attacks control', cls = 9, parts = { FIGHTER, THIEF }, levels = { 13, 13 }, apr = true },
	{ id = 'A4', what = 'Fighter/Warlock 13/13 (warlock: none)', cls = 9, parts = { FIGHTER, THIEF }, levels = { 13, 13 },
		careers = { [THIEF] = WARLOCK }, apr = true, aprOf = 'A3', aprSame = true },
	{ id = 'A5', what = 'Fighter/Thief 13/13, both parts none', cls = 9, parts = { FIGHTER, THIEF }, levels = { 13, 13 },
		careers = { [FIGHTER] = NO_APR, [THIEF] = NO_APR }, apr = true, aprOf = 'A3', aprLess = true },
	{ id = 'D1', what = 'Warlock 7 dual-classed to Fighter (inactive former Warlock)', cls = THIEF, parts = { THIEF }, levels = { 7 },
		careers = { [THIEF] = WARLOCK }, dualTo = FIGHTER, dualClass = 9,
		rounds = { { xp = 3000, want = { [FIGHTER] = 2, [THIEF] = 7 } }, { xp = 130000, want = { [FIGHTER] = 8, [THIEF] = 7 } } } },
	{ id = 'D2', what = 'Fighter 4 dual-classed to Warlock', cls = FIGHTER, parts = { FIGHTER }, levels = { 4 },
		careers = { [THIEF] = WARLOCK }, dualTo = THIEF, dualClass = 9,
		rounds = { { xp = 40000, want = { [FIGHTER] = 4, [THIEF] = 6 } } } },
}
if CT_ONLY then
	local keep = {}
	for _, c in ipairs(CASES) do if CT_ONLY[c.id] then keep[#keep + 1] = c end end
	CASES = keep
end

-- Tables -------------------------------------------------------------------------------------------------------
local tables = {}
local function cell(res, col, row)
	tables[res] = tables[res] or EEex_Resource_Load2DA(res)
	return tables[res]:getAtLabels(tostring(col), row)
end
local function xpRow(c, part) return (c.careers and c.careers[part] and c.careers[part].xp) or ROW[part] end
local function thac0Row(c, part) return (c.careers and c.careers[part] and c.careers[part].thac0) or ROW[part] end
local function levelFor(row, xp)
	local level = 1
	for l = 2, 50 do
		local need = tonumber(cell('XPLEVEL', l, row))
		if not need or need < 0 or need > xp then break end
		level = l
	end
	return level
end
local function xpFor(row, level) return tonumber(cell('XPLEVEL', level, row)) or 0 end

-- Game helpers -------------------------------------------------------------------------------------------------
local function P(i) return EEex_Sprite_GetInPortrait(i) end
local function try(f, ...) local ok, v = pcall(f, ...) if ok then return v end return 'error: ' .. tostring(v) end
local function onStack(name) local ok, r = pcall(Infinity_IsMenuOnStack, name) return ok and r end
local function cc(method, ...) local f = createCharScreen[method] return f(createCharScreen, ...) end
local function doneClickable() local ok, r = pcall(cc, 'IsDoneButtonClickable') return ok and r end
local function stat(sp, id) local ok, v = pcall(EEex_Sprite_GetStat, sp, id) return ok and v or nil end
local function baseTHAC0(sp) return try(function() return EEex_ReadU8(EEex_UDToPtr(sp.m_baseStats) + 0x4a) end) end
local ccField
local function popDone(what)
	if not doneClickable() then
		return ('%s: done not clickable (proficiency slots %s, skill points %s, spells %s)'):format(what,
			tostring(ccField(0x774)), tostring(ccField(0x780)), tostring(chargen.extraSpells)) .. " panel " .. tostring(currentPanelID) .. " step " .. tostring(ccField(0x768))
	end
	Infinity_PopMenu()
	cc('OnDoneButtonClick')
	return what .. ': done'
end
local function toWorld()
	pcall(function() if e:GetActiveEngine() ~= worldScreen then e:SelectEngine(worldScreen) end end)
end
local MENUS = { 'CHARGEN_CLASS', 'CHARGEN_PROFICIENCIES', 'LEVELUP_PROFICIENCIES', 'CHARGEN_SKILLS', 'CHARGEN_HATEDRACE',
	'CHARGEN_CHOOSE_SPELLS', 'CHARGEN_MEMORIZE_MAGE', 'CHARGEN_MEMORIZE_PRIEST', 'CHARGEN_HIGH_LEVEL_ABILITIES',
	'CHARGEN_DUALCLASS' }
local function bail()
	pcall(function() createCharScreen:OnCancelButtonClick() end)
	for _ = 1, 6 do
		local any = false
		for _, m in ipairs(MENUS) do
			if onStack(m) then any = true pcall(Infinity_PopMenu, m) end
		end
		if not any then break end
	end
	toWorld()
end
-- points left on the creation screen (CScreenCreateChar +0x774 proficiency slots, +0x780 skill points)
ccField = function(off)
	local ok, v = pcall(function()
		local cs = EngineGlobals.g_pBaldurChitin.m_pEngineCreateChar
		return EEex_Read32(EEex_UDToPtr(cs) + off)
	end)
	return ok and v or nil
end
local function profs()
	local last
	for _ = 1, 40 do
		local left = ccField(0x774)
		if not left or left <= 0 or left == last then break end
		last = left
		for _, p in ipairs(chargen.proficiency or {}) do
			if (ccField(0x774) or 0) <= 0 then break end
			pcall(cc, 'OnProficiencyPlusMinusButtonClick', p.id, true)
		end
	end
end
local function skills()
	local last
	for _ = 1, 400 do
		local left = ccField(0x780)
		if not left or left <= 0 or left == last then break end
		last = left
		for _, t in ipairs(chargen.thief_skill or {}) do pcall(cc, 'OnThiefSkillPlusMinusButtonClick', t.id, true) end
	end
end
local function levelsOf(sp, c)
	local b = sp.m_baseStats
	local lv = { b.m_level1, b.m_level2, b.m_level3 }
	local r = {}
	for i, part in ipairs(c.slots or c.parts) do r[part] = lv[i] end
	return r
end
local function levelsText(c, l)
	local t = {}
	for _, part in ipairs(c.slots or c.parts) do
		local name = (c.careers and c.careers[part] and c.careers[part].xp == 'MAGE') and 'WAR' or ROW[part]:sub(1, 3)
		t[#t + 1] = name .. tostring(l[part])
	end
	return table.concat(t, ' ')
end

local function check(c, label, ok, detail)
	if ok then S.passes = S.passes + 1 else S.fails = S.fails + 1 c.fails = (c.fails or 0) + 1 c.failText = c.failText or label end
	c.checks = (c.checks or 0) + 1
	out(('%s %s: %s%s'):format(ok and 'PASS' or 'FAIL', c.id, label, detail and (' (' .. tostring(detail) .. ')') or ''))
end

-- Records (CGameSprite::GetExperience): {text, [part] = {xp, next}} read from the text the record screen shows
-- ("Fighter: Level 2\nExperience: 2000\nNext Level: 4000"; a single class has no class name line). The table the
-- engine fills lists the active class first, so the text is the reference.
local NAMES = { [1] = 'Mage', [2] = 'Fighter', [3] = 'Cleric', [4] = 'Thief' }
local function records(sp, c)
	local text = IEX_Sprite_GetExperience(sp)
	local r = { text = text }
	text = tostring(text)
	local parts = c.slots or c.parts
	for _, part in ipairs(parts) do
		local at = text:find(NAMES[part] .. ': Level', 1, true)
		if not at and #parts == 1 then at = 1 end
		if at then
			local block = text:sub(at, at + 120)
			r[part] = { xp = tonumber(block:match('Experience: (%d+)')), next = tonumber(block:match('Next Level: (%d+)')) }
		end
	end
	return r
end

-- The panels of a level-up or dual-class, one per tick; nil when none is up.
local function panelStep(c)
	if onStack('CHARGEN_CLASS') then
		local found
		local ids = {}
		for _, x in ipairs(chargen.class or {}) do ids[#ids + 1] = tostring(x.id) if x.id == c.dualTo then found = x end end
		if not found then Infinity_PopMenu() toWorld() return 'target not listed: ' .. table.concat(ids, ',') end
		cc('OnClassSelectButtonClick', found.id)
		return popDone('class ' .. c.dualTo)
	end
	if onStack('CHARGEN_HIGH_LEVEL_ABILITIES') then
		if not c.hlaNames then
			local names = {}
			for _, h in ipairs(chargen.HLAs or {}) do names[#names + 1] = tostring(try(Infinity_FetchString, h.name)) end
			c.hlaNames = names
			c.hlaCount = chargen.numHLAs
			out(('   %s HLA panel: %s to pick from %d: %s'):format(c.id, tostring(chargen.numHLAs), #names, table.concat(names, '; ')))
		end
		for _ = 1, 30 do
			if doneClickable() then break end
			for i, h in ipairs(chargen.HLAs or {}) do
				if doneClickable() then break end
				if h.canAdd then pcall(cc, 'OnHLAButtonClick', i, 1) end
			end
		end
		if not doneClickable() then return popDone('HLA') end
		cc('OnDoneButtonClick')
		if onStack('CHARGEN_HIGH_LEVEL_ABILITIES') then pcall(Infinity_PopMenu, 'CHARGEN_HIGH_LEVEL_ABILITIES') end
		return 'HLA: done'
	end
	if onStack('CHARGEN_PROFICIENCIES') then
		profs() skills() profs()
		if (ccField(0x780) or 0) > 0 and not doneClickable() then
			out(('   %s: %d skill points left that the skills cannot take; dropped'):format(c.id, ccField(0x780)))
			pcall(function() EEex_Write32(EEex_UDToPtr(EngineGlobals.g_pBaldurChitin.m_pEngineCreateChar) + 0x780, 0) end)
		end
		local okH, hla = pcall(cc, 'IsHighLevelAbilitiesButtonClickable')
		if not doneClickable() and okH and hla and not c.hlaOpened then
			c.hlaOpened = true
			cc('OnHighLevelAbilitiesButtonClick')
			return 'HLA button'
		end
		return popDone('proficiencies')
	end
	if onStack('LEVELUP_PROFICIENCIES') then profs() skills() profs() return popDone('level-up proficiencies') end
	if onStack('CHARGEN_SKILLS') then skills() return popDone('skills') end
	if onStack('CHARGEN_HATEDRACE') then
		local h = chargen.hatedRace and chargen.hatedRace[1]
		if h then cc('OnRacialEnemySelectButtonClick', h.id) end
		return popDone('hated race')
	end
	if onStack('CHARGEN_CHOOSE_SPELLS') then
		for i = 1, 30 do if doneClickable() then break end pcall(cc, 'OnLearnMageSpellButtonClick', i) end
		return popDone('spells')
	end
	if onStack('CHARGEN_MEMORIZE_MAGE') then return popDone('memorize mage') end
	if onStack('CHARGEN_MEMORIZE_PRIEST') then return popDone('memorize priest') end
	if onStack('CHARGEN_DUALCLASS') then
		local step = cc('GetCurrentStep')
		if step == const.STEP_DUALCLASS_DONE then
			Infinity_PopMenu()
			cc('OnDoneButtonClick')
			c.dualDone = true
			return 'dual done'
		end
		cc('OnMenuButtonClick')
		return 'dual menu (step ' .. tostring(step) .. ')'
	end
	return nil
end

local function giveXP(sp, amount)
	pcall(EEex_GameObject_ApplyEffect, sp, { effectID = 104, durationType = 1, effectAmount = amount, dicesize = 0,
		sourceID = sp.m_id, sourceTarget = sp.m_id })
end
local function refresh(sp)
	pcall(EEex_GameObject_ApplyEffect, sp, { effectID = 0, durationType = 0, duration = 1, effectAmount = 0,
		sourceID = sp.m_id, sourceTarget = sp.m_id })
end

local function setup(c)
	local sp = P(0)
	for _, f in ipairs({ 'm_typeAI', 'm_liveTypeAI', 'm_startTypeAI' }) do
		pcall(function() sp[f].m_Class = c.cls sp[f].m_Race = 1 sp[f].m_Alignment = 0x22 end)
	end
	local b = sp.m_baseStats
	pcall(function() b.m_race = 1 end)
	local lv = c.levels or { 1, 1, 1 }
	b.m_level1 = lv[1] or 1
	b.m_level2 = #c.parts > 1 and (lv[2] or 1) or 0
	b.m_level3 = #c.parts > 2 and (lv[3] or 1) or 0
	b.m_mageSpecUpperWord, b.m_mageSpecialization = 0, 0x4000
	local flags = tonumber(b.m_flags) or 0
	pcall(function() b.m_flags = flags - flags % 0x200 + flags % 0x8 end)
	for _, f in ipairs({ 'm_STRBase', 'm_INTBase', 'm_WISBase', 'm_DEXBase', 'm_CONBase', 'm_CHRBase' }) do
		pcall(function() b[f] = 18 end)
	end
	pcall(function() b.m_STRExtraBase = 0 end)
	-- base THAC0 20: a level-up keeps the better of it and the table's
	pcall(EEex_WriteU8, EEex_UDToPtr(b) + 0x4a, 20)
	for _, n in ipairs({ 'IEXDUAL', 'IEXDUAL2', 'IEXMCKIT2', 'IEXMCKIT3' }) do EEex_Sprite_SetLocalInt(sp, n, 0) end
	IEX_Career_Clear(sp)
	for slot, rules in pairs(c.careers or {}) do IEX_Career_Set(sp, slot, rules) end
	-- experience matching the start levels (a dual-class source needs its old class's XP)
	local xp = 0
	if c.levels then
		for i, part in ipairs(c.parts) do xp = math.max(xp, xpFor(xpRow(c, part), lv[i]) * #c.parts) end
	end
	b.m_xp = xp
	refresh(sp)
	local cr = {}
	for slot in pairs(c.careers or {}) do
		local g = IEX_Career_Get(sp, slot)
		cr[#cr + 1] = slot .. '=' .. (g and ('xp ' .. tostring(g.xp) .. ' thac0 ' .. tostring(g.thac0) .. ' attacks ' .. tostring(g.attacks) .. ' symbol ' .. tostring(g.symbol)) or 'nil')
	end
	out(('== %s: %s; class %d, levels %s, xp %d%s'):format(c.id, c.what, c.cls, table.concat(lv, '/'), xp,
		#cr > 0 and (', careers ' .. table.concat(cr, ', ')) or ''))
	if c.careers then
		local slot = next(c.careers)
		local g = IEX_Career_Get(sp, slot)
		check(c, 'IEX_Career_Get gives the rules back', g ~= nil and (c.careers[slot].xp == nil or g.xp == c.careers[slot].xp) and g.attacks == (c.careers[slot].attacks or 'class'))
	end
	c.round = 0
	return true
end

local function settled(c)
	local sp = P(0)
	local b = sp.m_baseStats
	c.settle = (c.settle or 0) + 1
	local ok = stat(sp, 44) == b.m_xp and stat(sp, 34) == b.m_level1 and stat(sp, 68) == b.m_level2
	if ok or c.settle >= 20 then c.settle = 0 return true end
	return false
end

local function aprCheck(c)
	local sp = P(0)
	c.aprValue = stat(sp, 8)
	S.apr = S.apr or {}
	S.apr[c.id] = c.aprValue
	out(('   %s: NUMBEROFATTACKS %s'):format(c.id, tostring(c.aprValue)))
	if c.aprOf then
		local ref = S.apr[c.aprOf]
		-- codes: 1..5 = attacks, 6..10 = 1/2 .. 9/2
		local function value(code) code = tonumber(code) or 0 if code >= 6 then return (code - 5) - 0.5 end return code end
		if c.aprLess then check(c, 'fewer attacks than ' .. c.aprOf, value(c.aprValue) < value(ref), tostring(c.aprValue) .. ' vs ' .. tostring(ref)) end
		if c.aprSame then check(c, 'same attacks as ' .. c.aprOf .. ' (the fighter part keeps them)', c.aprValue == ref, tostring(c.aprValue) .. ' vs ' .. tostring(ref)) end
	else
		check(c, 'attacks read', c.aprValue ~= nil, c.aprValue)
	end
	return true
end

local function openCharacter(c)
	pcall(function() Infinity_OnPortraitLClick(0) end)
	pcall(function() e:SelectEngine(characterScreen) end)
	return true
end

local function clickDual(c)
	local okC, clickable = pcall(function() return characterScreen:IsDualClassButtonClickable() end)
	check(c, 'dual-class button clickable', okC and clickable == true, tostring(clickable))
	if not (okC and clickable) then toWorld() return 'abort' end
	local ok, err = pcall(function() characterScreen:OnDualClassButtonClick() end)
	if not ok then check(c, 'dual-class panel opens', false, err) toWorld() return 'abort' end
	c.panelTicks = 0
	return true
end

local function runDual(c)
	c.panelTicks = c.panelTicks + 1
	local r = panelStep(c)
	if r then out('   ' .. c.id .. ' dual: ' .. r) c.lastStep = r end
	if r and r:find('not listed', 1, true) then check(c, 'dual-class target listed', false, r) return 'abort' end
	if c.dualDone then return true end
	if c.panelTicks > 30 then check(c, 'dual-class panel finishes', false, 'stuck: ' .. tostring(c.lastStep)) bail() return 'abort' end
	return false
end

local function dualResult(c)
	toWorld()
	local sp = P(0)
	local cls = try(function() return sp.m_typeAI.m_Class end)
	check(c, 'class after dual-class ' .. c.dualClass, cls == c.dualClass, cls)
	-- engine multiclass slots: Fighter/Thief = fighter LEVEL, thief LEVEL2
	c.slots = { FIGHTER, THIEF }
	local l = levelsOf(sp, c)
	out(('   %s after dual: %s, xp %d'):format(c.id, levelsText(c, l), sp.m_baseStats.m_xp))
	local old = c.parts[1]
	check(c, 'old class keeps its level, new class 1', l[old] == c.levels[1] and l[c.dualTo] == 1, levelsText(c, l))
	-- the old class of a dual-class: the record screen shows the XP of its level (CDerivedStats::GetXP -> GetNextLevelXP)
	local rec = records(sp, c)
	out('   records text: ' .. tostring(rec.text):gsub('\n', ' | '):sub(1, 400))
	local want = xpFor(xpRow(c, old), c.levels[1])
	local thiefWould = xpFor(ROW[old], c.levels[1])
	check(c, ('records: old class XP = %s XPLEVEL %d (%d; slot row %d)'):format(xpRow(c, old), c.levels[1], want, thiefWould),
		tostring(rec.text):find('Level ' .. c.levels[1] .. '\nExperience: ' .. want .. '\n', 1, true) ~= nil
			or (rec[old] and rec[old].xp == want), 'text / table xp ' .. tostring(rec[old] and rec[old].xp))
	return true
end

local function levelUpStart(c)
	if not c.lvSelected then
		toWorld()
		pcall(function() e:SelectEngine(characterScreen) end)
		c.lvSelected = true
		return 'wait'
	end
	local okC, clickable = pcall(function() return characterScreen:IsLevelUpButtonClickable() end)
	if not (okC and clickable) then
		c.lvRetry = (c.lvRetry or 0) + 1
		if c.lvRetry < 3 then pcall(function() e:SelectEngine(characterScreen) end) return 'wait' end
		c.lvTries, c.lvRetry, c.lvSelected = 0, 0, false
		return 'none'
	end
	c.lvRetry, c.lvSelected = 0, false
	c.lvTries = (c.lvTries or 0) + 1
	if c.lvTries > 30 then check(c, 'level-ups end', false, 'more than 30') return 'none' end
	local ok, err = pcall(function() characterScreen:OnLevelUpButtonClick() end)
	if not ok then check(c, 'level-up opens', false, err) return 'none' end
	c.panelTicks, c.idle, c.hlaOpened = 0, 0, false
	return true
end

local function runLevelUp(c)
	c.panelTicks = c.panelTicks + 1
	local r = panelStep(c)
	if r then out('   ' .. c.id .. ' level-up: ' .. r) c.idle = 0 c.lastStep = r else c.idle = c.idle + 1 end
	if c.idle >= 2 then return true end
	if c.panelTicks > 40 then check(c, 'level-up panels finish', false, 'stuck: ' .. tostring(c.lastStep)) bail() return true end
	return false
end

local function xpRound(c)
	c.round = c.round + 1
	local r = c.rounds[c.round]
	giveXP(P(0), r.xp)
	out(('   %s: +%d XP'):format(c.id, r.xp))
	return true
end

-- Expected level of a part from the XP it gets (multiclass: XP / parts; dual-class: the new class's XP).
local function expected(c, sp, part)
	local xp = sp.m_baseStats.m_xp
	local n = #c.parts
	if c.dualTo then return levelFor(xpRow(c, part), xp) end
	return levelFor(xpRow(c, part), math.floor(xp / n))
end

local function roundResult(c)
	toWorld()
	local sp = P(0)
	local r = c.rounds[c.round]
	local l = levelsOf(sp, c)
	local xp = sp.m_baseStats.m_xp
	local ok, want = true, {}
	for _, part in ipairs(c.slots or c.parts) do
		local w = r.want and r.want[part] or expected(c, sp, part)
		want[part] = w
		ok = ok and l[part] == w
	end
	check(c, ('round %d: levels after level-up'):format(c.round), ok, ('xp %d: %s, want %s'):format(xp, levelsText(c, l), levelsText(c, want)))
	-- record screen: the next level's XP of every active part, from the career's row
	local rec = records(sp, c)
	local recOk, recText = true, {}
	for _, part in ipairs(c.slots or c.parts) do
		local active = not c.dualTo or part == c.dualTo
		if active then
			local w = xpFor(xpRow(c, part), l[part] + 1)
			local got = rec[part] and rec[part].next
			recText[#recText + 1] = ('%s next %s (want %d)'):format(ROW[part], tostring(got), w)
			recOk = recOk and got == w
		end
	end
	check(c, ('round %d: records next-level XP'):format(c.round), recOk, table.concat(recText, ', '))
	if c.round == 1 then out('   records text: ' .. tostring(rec.text):gsub('\n', ' | '):sub(1, 400)) end
	-- base THAC0: the best THAC0.2DA value of the usable parts (career rows), as the level-up set it
	local best
	for _, part in ipairs(c.slots or c.parts) do
		local usable = not c.dualTo or part == c.dualTo or (l[c.dualTo] or 0) > (l[part] or 0)
		if usable then
			local v = tonumber(cell('THAC0', l[part], thac0Row(c, part)))
			if v and (not best or v < best) then best = v end
		end
	end
	local base = baseTHAC0(sp)
	check(c, ('round %d: base THAC0 from the THAC0 rows (%s)'):format(c.round,
		table.concat((function() local t = {} for _, p in ipairs(c.slots or c.parts) do t[#t + 1] = thac0Row(c, p) end return t end)(), '/')),
		base == best, tostring(base) .. ' want ' .. tostring(best))
	if r.hla then
		local names = table.concat(c.hlaNames or {}, '; ')
		check(c, 'HLA panel offered', c.hlaNames ~= nil and #c.hlaNames > 0, c.hlaCount)
		if r.hla.has then check(c, 'HLA list has "' .. r.hla.has .. '"', names:find(r.hla.has, 1, true) ~= nil) end
		if r.hla.has2 then check(c, 'HLA list has "' .. r.hla.has2 .. '"', names:find(r.hla.has2, 1, true) ~= nil) end
		if r.hla.hasNot then check(c, 'HLA list has no "' .. r.hla.hasNot .. '"', c.hlaNames ~= nil and names:find(r.hla.hasNot, 1, true) == nil) end
	elseif c.id == 'T' then
		check(c, 'control: no HLA panel (thief level ' .. tostring(l[THIEF]) .. ' < 24)', c.hlaNames == nil)
	end
	return true
end

local function phasesOf(c)
	local p = { setup, 'wait', settled }
	if c.apr then p[#p + 1] = 'wait' p[#p + 1] = aprCheck return p end
	if c.dualTo then
		for _, f in ipairs({ openCharacter, clickDual, runDual, 'wait', dualResult }) do p[#p + 1] = f end
	end
	for _ in ipairs(c.rounds) do
		for _, f in ipairs({ xpRound, 'wait', settled, 'levelups', roundResult }) do p[#p + 1] = f end
	end
	return p
end

-- The save for the reload run: a Fighter/Warlock at 5,000 XP (F2/W2), then SaveGame(9).
local SAVECASE = { id = 'SAVE', what = 'Fighter/Warlock at 5,000 XP, saved', cls = 9, parts = { FIGHTER, THIEF },
	careers = { [THIEF] = WARLOCK }, rounds = { { xp = 5000, want = { [FIGHTER] = 2, [THIEF] = 2 } } } }
local function queue(s, sprite) if sprite then pcall(EEex_Action_QueueResponseStringOnAIBase, s, sprite) end end
local function saveGame(c)
	queue('SaveGame(9)', P(0))
	out('   SAVE: SaveGame(9) queued')
	return true
end
local function waitSaved(c)
	c.saveWait = (c.saveWait or 0) + 1
	return c.saveWait > 6
end

-- Reload: the saved Fighter/Warlock keeps its rules, levels and records, and levels up with them.
local RELOAD = { id = 'RELOAD', what = 'Fighter/Warlock after reload', cls = 9, parts = { FIGHTER, THIEF },
	careers = { [THIEF] = WARLOCK }, rounds = { { xp = 5000, want = { [FIGHTER] = 3, [THIEF] = 3 } } } }
local function reloadChecks(c)
	local sp = P(0)
	local g = IEX_Career_Get(sp, THIEF)
	out(('== RELOAD: class %s, levels %d/%d, xp %d, career %s'):format(tostring(sp.m_typeAI.m_Class), sp.m_baseStats.m_level1,
		sp.m_baseStats.m_level2, sp.m_baseStats.m_xp, g and ('xp ' .. tostring(g.xp) .. ' thac0 ' .. tostring(g.thac0) .. ' attacks ' .. tostring(g.attacks) .. ' symbol ' .. tostring(g.symbol)) or 'nil'))
	check(c, 'rules saved with the creature', g ~= nil and g.xp == 'MAGE' and g.thac0 == 'CLERIC' and g.attacks == 'none' and g.symbol == 'WARLOCK')
	check(c, 'class and levels saved (F2/W2 at 5000)', sp.m_typeAI.m_Class == 9 and sp.m_baseStats.m_level1 == 2 and sp.m_baseStats.m_level2 == 2 and sp.m_baseStats.m_xp == 5000)
	local rec = records(sp, c)
	check(c, 'records after reload: Warlock next level at MAGE XPLEVEL 3 (5000)', rec[THIEF] and rec[THIEF].next == 5000, rec[THIEF] and rec[THIEF].next)
	c.round = 0
	return true
end

-- Driver -------------------------------------------------------------------------------------------------------
local function row(c)
	S.rows[#S.rows + 1] = ('| %s | %s | %s |'):format(c.id, c.what,
		(c.fails or 0) == 0 and ('PASS ' .. (c.checks or 0)) or ('FAIL ' .. c.fails .. '/' .. (c.checks or 0) .. ': ' .. c.failText))
end

local function finishAll()
	out('')
	out('| case | what | result |')
	out('|---|---|---|')
	for _, r in ipairs(S.rows) do out(r) end
	out(('summary: %d pass, %d fail'):format(S.passes, S.fails))
	S.state = 'done'
	S.status('DONE ' .. S.passes .. ' pass ' .. S.fails .. ' fail')
end

local function tickCase()
	if not S.cases then
		if MODE == 'reload' then
			RELOAD.phases = { reloadChecks }
			for _, f in ipairs({ xpRound, 'wait', settled, 'levelups', roundResult }) do RELOAD.phases[#RELOAD.phases + 1] = f end
			S.cases = { RELOAD }
		else
			S.cases = {}
			for _, c in ipairs(CASES) do S.cases[#S.cases + 1] = c end
			SAVECASE.phases = phasesOf(SAVECASE)
			SAVECASE.phases[#SAVECASE.phases + 1] = saveGame
			SAVECASE.phases[#SAVECASE.phases + 1] = waitSaved
			S.cases[#S.cases + 1] = SAVECASE
		end
		S.ci, S.pi, S.wait = 1, 1, 0
	end
	local c = S.cases[S.ci]
	if not c then finishAll() return end
	c.phases = c.phases or phasesOf(c)
	local ph = c.phases[S.pi]
	if not ph then row(c) S.ci, S.pi = S.ci + 1, 1 return end
	if ph == 'wait' then
		S.wait = S.wait + 1
		if S.wait >= 2 then S.wait = 0 S.pi = S.pi + 1 end
		return
	end
	if ph == 'levelups' then
		if c.inLevel then
			if runLevelUp(c) then c.inLevel = false toWorld() end
			return
		end
		local r = levelUpStart(c)
		if r == 'none' then S.pi = S.pi + 1 elseif r ~= 'wait' then c.inLevel = true end
		return
	end
	local ok, r = pcall(ph, c)
	if not ok then check(c, 'phase ' .. S.pi, false, r) r = 'abort' end
	if r == 'abort' then toWorld() row(c) S.ci, S.pi = S.ci + 1, 1
	elseif r then S.pi = S.pi + 1 end
end

local function tickWorld()
	if e:GetActiveEngine() == worldScreen then
		pcall(function() if worldScreen:CheckIfPaused() then worldScreen:TogglePauseGame(true) end end)
	end
	pcall(function()
		local choices = worldPlayerDialogChoices
		if choices and #choices > 0 and choices[1].marker then worldScreen:OnDialogReplyClick(choices[1].marker)
		elseif Infinity_IsMenuOnStack('WORLD_DIALOG') then worldScreen:StepDialog() end
	end)
	S.worldTick = (S.worldTick or 0) + 1
	if S.worldTick < 3 then return end
	tickCase()
end

local function inWorld()
	local ok, r = pcall(function() return P(0) ~= nil and e:GetActiveEngine() == worldScreen end)
	return ok and r
end

local function onKey()
	if S.state == 'done' then return end
	if S.state == 'boot' then
		local i = IEX_Multiclass and IEX_Multiclass() or {}
		out(('mode %s; IEX_Multiclass installed=%s sites=%s; IEX_Career_API=%s; IEX_Features.career=%s'):format(MODE,
			tostring(i.installed), tostring(i.sites), tostring(IEX_Career_API), tostring(IEX_Features and IEX_Features.career)))
		if not IEX_Career_API then out('FAIL: IEX_Career_API missing') S.fails = S.fails + 1 end
		S.state = 'loadscreen'
		S.status('opening load screen - keys')
		startEngine:OnLoadGameButtonClick()
	elseif S.state == 'loadscreen' then
		local want = MODE == 'reload' and 'a quick save' or 'CAREER'
		for _, f in ipairs(gameSaves and gameSaves.files or {}) do
			local label = tostring(f.slotName or '') .. '|' .. tostring(f.fileName or '')
			out('save listed: ' .. label)
			-- SaveGame(9) writes a quick save ("Quick-Save-N")
			local hit = MODE == 'reload' and not label:find('CAREER', 1, true)
				or (MODE ~= 'reload' and label:find('CAREER', 1, true) and not label:find('000000009', 1, true))
			if hit then
				S.state = 'loading'
				S.status('loading ' .. tostring(f.fileName) .. ' - keys')
				loadScreen:LoadGame(f.fileName)
				return
			end
		end
		S.status('save not found')
	elseif S.state == 'loading' and inWorld() then
		S.state = 'world'
		S.status('world - keys')
	elseif S.state == 'world' then
		local ok, err = pcall(tickWorld)
		if not ok then out('world step error: ' .. tostring(err)) end
	end
end

pcall(EEex_Key_AddPressedListener, function(key)
	if key ~= EEex_Key_GetFromName('F11') then return end
	local ok, err = pcall(onKey)
	if not ok then out('key step error: ' .. tostring(err)) end
end)
pcall(EEex_Menu_AddMainFileLoadedListener, function() S.status('main file loaded - keys') end)
S.status('probe loaded')
