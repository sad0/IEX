--[[
Multiclass / extended dual-class matrix probe (tools/freekits/run_linux.sh matrix 1; docs/FREE_DUAL_EXT.md). Our own
code. One game session, many cases on Player1 of the "FREEKITS" save (options: Extended Dual Class 1, Free Dual
Class 1). Every case sets Player1 up (class, levels, alignment, XP, stats 18, LOCALS, CRE original-class flag), then:
  multi  an IEX or vanilla multiclass at level 1 gets XP; level-ups until none is left; every part must be at the
         level XPLEVEL gives for XP / number of parts.
  dual   the dual-class panel must list the target; it is taken (proficiencies, spells, hated race, skills as the
         engine asks); the class must be the one made of the old and new classes, old classes keep their levels,
         new classes level 1, XP 0, LOCALS IEXDUAL / IEXDUAL2 as docs/FREE_DUAL_EXT.md says; then two XP rounds with
         level-ups: a small one, then one that takes every new class past the highest old level. After each, new
         classes are at the XPLEVEL level of XP / number of new classes, old classes keep their levels.
Kinds of dual: single -> single (engine and IEX), single -> two-class class ("into"), two-class multiclass -> single
("multi"), dual-class -> single ("redual"). Output IEX/freekits_out.txt (one block per case, PASS / FAIL lines, a
summary table), status IEX/freekits_status.txt; the runner sends F11 while the status ends with "- keys". Never saves.
--]]

MX = MX or {}
local S = MX
S.lines = S.lines or {}
S.state = S.state or 'boot'
S.passes = S.passes or 0
S.fails = S.fails or 0
S.rows = S.rows or {}

local function writeFile(name, text) if IEX_WriteFile then return IEX_WriteFile(name, text) end return false end
function S.status(s)
	if IEX_Log then pcall(IEX_Log, '[MX] ' .. tostring(s)) end
	pcall(writeFile, 'freekits_status.txt', tostring(s) .. '\n')
end
function S.flush() pcall(writeFile, 'freekits_out.txt', table.concat(S.lines, '\n') .. '\n') end
local function out(s) S.lines[#S.lines + 1] = s pcall(IEX_Log, '[MX] ' .. s) S.flush() end

-- Cases --------------------------------------------------------------------------------------------------------
-- from / to: class names (CLASS.IDS base, vanilla multiclass or IEXMULTI.2DA row). levels: slot order of `from`.
-- dualOld: the old class of a dual-class source (LOCALS IEXDUAL for an IEX class; flag: CRE original-class flag
-- of a vanilla dual-class).
local LG, LN, LE, NG, TN, NE, CG, CN = 0x11, 0x12, 0x13, 0x21, 0x22, 0x23, 0x31, 0x32
local CASES = {
	-- multiclasses levelling up
	{ id = 'M1', kind = 'multi', from = 'SHAMAN_THIEF', align = TN },
	{ id = 'M2', kind = 'multi', from = 'RANGER_DRUID', align = NG },
	{ id = 'M3', kind = 'multi', from = 'FIGHTER_PALADIN_MONK', align = LG },
	{ id = 'M4', kind = 'multi', from = 'SORCERER_MONK', align = LN },
	{ id = 'M5', kind = 'multi', from = 'CLERIC_BARD', align = TN },
	{ id = 'M6', kind = 'multi', from = 'FIGHTER_MAGE_THIEF', align = CN },
	{ id = 'M7', kind = 'multi', from = 'MAGE_BARD', align = NG },
	{ id = 'M8', kind = 'multi', from = 'DRUID_MAGE_THIEF', align = TN },
	-- single -> single
	{ id = 'SS1', kind = 'dual', from = 'FIGHTER', levels = { 4 }, to = 'MAGE', align = TN },
	{ id = 'SS2', kind = 'dual', from = 'FIGHTER', levels = { 4 }, to = 'PALADIN', align = LG },
	{ id = 'SS3', kind = 'dual', from = 'THIEF', levels = { 4 }, to = 'CLERIC', align = CN },
	{ id = 'SS4', kind = 'dual', from = 'MAGE', levels = { 4 }, to = 'SHAMAN', align = TN },
	{ id = 'SS5', kind = 'dual', from = 'MONK', levels = { 4 }, to = 'THIEF', align = LN },
	{ id = 'SS6', kind = 'dual', from = 'RANGER', levels = { 4 }, to = 'CLERIC', align = NG },
	-- single -> two-class class (into)
	{ id = 'SP1', kind = 'dual', from = 'FIGHTER', levels = { 4 }, to = 'DRUID_MAGE', align = TN },
	{ id = 'SP2', kind = 'dual', from = 'THIEF', levels = { 4 }, to = 'MAGE_BARD', align = NG },
	{ id = 'SP3', kind = 'dual', from = 'CLERIC', levels = { 4 }, to = 'RANGER_THIEF', align = CG },
	{ id = 'SP4', kind = 'dual', from = 'MAGE', levels = { 4 }, to = 'FIGHTER_MONK', align = LN },
	{ id = 'SP5', kind = 'dual', from = 'PALADIN', levels = { 4 }, to = 'FIGHTER_CLERIC', align = LG },
	{ id = 'SP6', kind = 'dual', from = 'BARD', levels = { 4 }, to = 'SHAMAN_THIEF', align = TN },
	{ id = 'SP7', kind = 'dual', from = 'SORCERER', levels = { 4 }, to = 'FIGHTER_THIEF', align = CN },
	{ id = 'SP8', kind = 'dual', from = 'DRUID', levels = { 4 }, to = 'FIGHTER_THIEF', align = TN },
	{ id = 'SP9', kind = 'dual', from = 'MONK', levels = { 4 }, to = 'CLERIC_MAGE', align = LN },
	{ id = 'SP10', kind = 'dual', from = 'RANGER', levels = { 4 }, to = 'MAGE_BARD', align = NG },
	{ id = 'SP11', kind = 'dual', from = 'SHAMAN', levels = { 4 }, to = 'FIGHTER_THIEF', align = TN },
	-- two-class multiclass -> single
	{ id = 'PS1', kind = 'dual', from = 'FIGHTER_MAGE', levels = { 4, 3 }, to = 'DRUID', align = TN },
	{ id = 'PS2', kind = 'dual', from = 'CLERIC_THIEF', levels = { 4, 3 }, to = 'RANGER', align = CG },
	{ id = 'PS3', kind = 'dual', from = 'SHAMAN_BARD', levels = { 4, 3 }, to = 'FIGHTER', align = TN },
	{ id = 'PS4', kind = 'dual', from = 'PALADIN_MONK', levels = { 4, 3 }, to = 'FIGHTER', align = LG },
	{ id = 'PS5', kind = 'dual', from = 'SORCERER_THIEF', levels = { 4, 3 }, to = 'MONK', align = LE },
	{ id = 'PS6', kind = 'dual', from = 'DRUID_THIEF', levels = { 4, 3 }, to = 'MAGE', align = TN },
	-- dual-class -> single (re-dual)
	{ id = 'DS1', kind = 'dual', from = 'FIGHTER_MAGE', levels = { 4, 5 }, flag = 0x8, to = 'DRUID', align = TN },
	{ id = 'DS2', kind = 'dual', from = 'FIGHTER_PALADIN', levels = { 4, 5 }, dualOld = 'FIGHTER', to = 'MONK', align = LG },
	{ id = 'DS3', kind = 'dual', from = 'CLERIC_THIEF', levels = { 5, 4 }, flag = 0x40, to = 'BARD', align = NG },
	{ id = 'DS4', kind = 'dual', from = 'SHAMAN_MAGE', levels = { 5, 4 }, dualOld = 'MAGE', to = 'THIEF', align = TN },
}
if MX_ONLY then
	local keep = {}
	for _, c in ipairs(CASES) do if MX_ONLY[c.id] then keep[#keep + 1] = c end end
	CASES = keep
end

-- Classes ------------------------------------------------------------------------------------------------------
local BASE = { MAGE = 1, FIGHTER = 2, CLERIC = 3, THIEF = 4, BARD = 5, PALADIN = 6, DRUID = 11, RANGER = 12,
	SORCERER = 19, MONK = 20, SHAMAN = 21 }
local ROW = {}
for k, v in pairs(BASE) do ROW[v] = k end
local VANILLA = { FIGHTER_MAGE = { 7, { 2, 1 } }, FIGHTER_CLERIC = { 8, { 2, 3 } }, FIGHTER_THIEF = { 9, { 2, 4 } },
	FIGHTER_MAGE_THIEF = { 10, { 2, 1, 4 } }, MAGE_THIEF = { 13, { 1, 4 } }, CLERIC_MAGE = { 14, { 3, 1 } },
	CLERIC_THIEF = { 15, { 3, 4 } }, FIGHTER_DRUID = { 16, { 2, 11 } }, FIGHTER_MAGE_CLERIC = { 17, { 2, 1, 3 } },
	CLERIC_RANGER = { 18, { 3, 12 } } }
local ORIGINAL_FLAG = { [1] = 0x10, [2] = 0x8, [3] = 0x20, [4] = 0x40, [11] = 0x80, [12] = 0x100 }

-- {id, parts} of a class name; IEX classes without a default ID get one (IEX_Multiclass_Assign).
local function classOf(name)
	if BASE[name] then return BASE[name], { BASE[name] } end
	if VANILLA[name] then return VANILLA[name][1], VANILLA[name][2] end
	for _, row in ipairs(IEX_Multiclass_Classes and IEX_Multiclass_Classes() or {}) do
		if row.name == name then
			-- the ID this game gives the class, recorded as used (IEX_Multiclass_Assign, as any code giving a creature an
			-- IEX class must: an ID only read with IdOf can still be handed to another class)
			local id = IEX_Multiclass_Assign(name)
			local p = {}
			for i, c in ipairs(row.sub) do p[i] = c end
			return id, p
		end
	end
	return nil, nil
end
-- The class made of exactly the classes in `set`: name, or nil.
local function classNamed(set)
	local n = 0
	for _ in pairs(set) do n = n + 1 end
	local function same(parts)
		if #parts ~= n then return false end
		for _, c in ipairs(parts) do if not set[c] then return false end end
		return true
	end
	for name, v in pairs(VANILLA) do if same(v[2]) then return name end end
	for _, row in ipairs(IEX_Multiclass_Classes and IEX_Multiclass_Classes() or {}) do
		if same(row.sub) then return row.name end
	end
	return nil
end

local xpTable
local function levelFor(cls, xp)
	xpTable = xpTable or EEex_Resource_Load2DA('XPLEVEL')
	local level = 1
	for l = 2, 50 do
		local need = tonumber(xpTable:getAtLabels(tostring(l), ROW[cls]))
		if not need or need > xp then break end
		level = l
	end
	return level
end
local function xpFor(cls, level)
	xpTable = xpTable or EEex_Resource_Load2DA('XPLEVEL')
	return tonumber(xpTable:getAtLabels(tostring(level), ROW[cls])) or 0
end

-- Game helpers -------------------------------------------------------------------------------------------------
local function P(i) return EEex_Sprite_GetInPortrait(i) end
local function try(f, ...) local ok, v = pcall(f, ...) if ok then return v end return 'error: ' .. tostring(v) end
local function onStack(name) local ok, r = pcall(Infinity_IsMenuOnStack, name) return ok and r end
local function cc(method, ...) local f = createCharScreen[method] return f(createCharScreen, ...) end
local function doneClickable() local ok, r = pcall(cc, 'IsDoneButtonClickable') return ok and r end
local function popDone(what)
	if not doneClickable() then return what .. ': done not clickable' end
	Infinity_PopMenu()
	cc('OnDoneButtonClick')
	return what .. ': done'
end
local function toWorld()
	pcall(function() if e:GetActiveEngine() ~= worldScreen then e:SelectEngine(worldScreen) end end)
end
-- A panel that cannot finish: cancel it and take every chargen menu off, so the next case starts clean.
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
local function spells()
	for i = 1, 30 do
		if doneClickable() then break end
		pcall(cc, 'OnLearnMageSpellButtonClick', i)
	end
end
local function parts(sp)
	local id = try(function() return sp.m_typeAI.m_Class end)
	local sub = IEX_Multiclass_SubClasses and IEX_Multiclass_SubClasses(id)
	if not sub then
		for _, v in pairs(VANILLA) do if v[1] == id then sub = v[2] end end
	end
	if not sub then sub = { id } end
	local b = sp.m_baseStats
	local lv = { b.m_level1, b.m_level2, b.m_level3 }
	local r = {}
	for i, c in ipairs(sub) do r[c] = lv[i] end
	return r
end
local function levelsText(c, pl)
	local t = {}
	for _, cls in ipairs(c.all or {}) do t[#t + 1] = ROW[cls]:sub(1, 3) .. tostring(pl[cls]) end
	return table.concat(t, ' ')
end
-- The panel steps of a dual-class or a level-up, one per tick; nil when no panel is up.
local function panelStep(c)
	if onStack('CHARGEN_CLASS') then
		local list = chargen.class or {}
		local ids, found = {}, nil
		for _, x in ipairs(list) do
			ids[#ids + 1] = tostring(x.id)
			if x.id == c.toId then found = x end
		end
		c.listed = found ~= nil
		c.listText = table.concat(ids, ',')
		if not found then
			Infinity_PopMenu()
			pcall(function() e:SelectEngine(worldScreen) end)
			return 'target not listed'
		end
		cc('OnClassSelectButtonClick', found.id)
		return popDone('class ' .. c.toId)
	end
	-- the proficiency panel also holds the thief skill points (Done needs both spent: IsDoneButtonClickable)
	if onStack('CHARGEN_PROFICIENCIES') then profs() skills() profs() return popDone('proficiencies') end
	if onStack('LEVELUP_PROFICIENCIES') then profs() skills() profs() return popDone('level-up proficiencies') end
	if onStack('CHARGEN_SKILLS') then skills() return popDone('skills') end
	if onStack('CHARGEN_HATEDRACE') then
		local h = chargen.hatedRace and chargen.hatedRace[1]
		if h then cc('OnRacialEnemySelectButtonClick', h.id) end
		return popDone('hated race')
	end
	if onStack('CHARGEN_CHOOSE_SPELLS') then
		c.spellPanels = (c.spellPanels or 0) + 1
		spells()
		return popDone('spells')
	end
	if onStack('CHARGEN_MEMORIZE_MAGE') then return popDone('memorize mage') end
	if onStack('CHARGEN_MEMORIZE_PRIEST') then return popDone('memorize priest') end
	if onStack('CHARGEN_HIGH_LEVEL_ABILITIES') then return popDone('HLA') end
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

-- One case: a list of phases; a phase returns true when it is over ----------------------------------------------
local function check(c, label, ok, detail)
	if ok then S.passes = S.passes + 1 else S.fails = S.fails + 1 c.fails = (c.fails or 0) + 1 c.failText = c.failText or label end
	c.checks = (c.checks or 0) + 1
	out(('%s %s: %s%s'):format(ok and 'PASS' or 'FAIL', c.id, label, detail and (' (' .. tostring(detail) .. ')') or ''))
end

-- Wait until the derived stats follow the base stats (an effect pass): XP (stat 44) and LEVEL / LEVEL2 / LEVEL3
-- (34, 68, 69). Under Wine the pass can land several ticks later; the level-up reads the derived stats.
local function stat(sp, id) local ok, v = pcall(EEex_Sprite_GetStat, sp, id) return ok and v or nil end
local function settled(c)
	local sp = P(0)
	local b = sp.m_baseStats
	c.settle = (c.settle or 0) + 1
	local ok = stat(sp, 44) == b.m_xp and stat(sp, 34) == b.m_level1 and stat(sp, 68) == b.m_level2 and stat(sp, 69) == b.m_level3
	if ok or c.settle >= 20 then
		if not ok then
			out(('   %s: derived stats still differ after %d ticks (xp %s/%s, levels %s %s %s / %s %s %s)'):format(c.id, c.settle,
				tostring(stat(sp, 44)), tostring(b.m_xp), tostring(stat(sp, 34)), tostring(stat(sp, 68)), tostring(stat(sp, 69)),
				tostring(b.m_level1), tostring(b.m_level2), tostring(b.m_level3)))
		elseif c.settle > 1 then
			out(('   %s: derived stats followed after %d ticks'):format(c.id, c.settle))
		end
		c.settle = 0
		return true
	end
	return false
end

local function giveXP(sp, amount)
	pcall(EEex_GameObject_ApplyEffect, sp, { effectID = 104, durationType = 1, effectAmount = amount, dicesize = 0,
		sourceID = sp.m_id, sourceTarget = sp.m_id })
end

local function setup(c)
	local sp = P(0)
	local id, p = classOf(c.from)
	if not id then check(c, 'source class ' .. c.from .. ' known', false) return 'abort' end
	c.fromId, c.olds = id, p
	if c.kind == 'dual' then
		local tid, tp = classOf(c.to)
		if not tid then check(c, 'target class ' .. c.to .. ' known', false) return 'abort' end
		c.toId, c.news = tid, tp
		-- a dual-class source: its old class stays old, its other class is the new one; both become old classes
		local set = {}
		for _, x in ipairs(p) do set[x] = true end
		for _, x in ipairs(tp) do set[x] = true end
		c.want = classNamed(set)
		if not c.want then check(c, 'a class holds ' .. c.from .. ' + ' .. c.to, false) return 'abort' end
		c.all = {}
		for _, x in ipairs(p) do c.all[#c.all + 1] = x end
		for _, x in ipairs(tp) do c.all[#c.all + 1] = x end
	else
		c.all = p
	end
	for _, f in ipairs({ 'm_typeAI', 'm_liveTypeAI', 'm_startTypeAI' }) do
		pcall(function() sp[f].m_Class = id sp[f].m_Race = 1 sp[f].m_Alignment = c.align end)
	end
	local b = sp.m_baseStats
	pcall(function() b.m_race = 1 end)
	local lv = c.levels or { 1, 1, 1 }
	b.m_level1, b.m_level2, b.m_level3 = lv[1] or 0, (#p > 1 and (lv[2] or 1)) or 0, (#p > 2 and (lv[3] or 1)) or 0
	b.m_xp = c.kind == 'dual' and 100000 or 0
	b.m_mageSpecUpperWord, b.m_mageSpecialization = 0, 0x4000
	local flags = tonumber(b.m_flags) or 0
	local keepLow = flags % 0x8
	local high = flags - flags % 0x200
	pcall(function() b.m_flags = high + keepLow + (c.flag or 0) end)
	for _, f in ipairs({ 'm_STRBase', 'm_INTBase', 'm_WISBase', 'm_DEXBase', 'm_CONBase', 'm_CHRBase' }) do
		pcall(function() b[f] = 18 end)
	end
	pcall(function() b.m_STRExtraBase = 0 end)
	for _, n in ipairs({ 'IEXDUAL', 'IEXDUAL2', 'IEXMCKIT2', 'IEXMCKIT3' }) do EEex_Sprite_SetLocalInt(sp, n, 0) end
	if c.dualOld then EEex_Sprite_SetLocalInt(sp, 'IEXDUAL', BASE[c.dualOld]) end
	c.before = {}
	for i, cls in ipairs(p) do c.before[cls] = lv[i] or 1 end
	pcall(EEex_GameObject_ApplyEffect, sp, { effectID = 0, durationType = 0, duration = 1, effectAmount = 0,
		sourceID = sp.m_id, sourceTarget = sp.m_id })
	out(('== %s %s: %s (%s) %s%s, align 0x%X'):format(c.id, c.kind, c.from, tostring(id), table.concat(lv, '/'),
		c.to and (' -> ' .. c.to .. ' (' .. tostring(c.toId) .. '), expect ' .. c.want) or '', c.align))
	return true
end

local function openDual(c)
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
	if r == 'target not listed' then
		check(c, 'dual-class list holds ' .. c.to, false, c.listText)
		return 'abort'
	end
	if c.dualDone then return true end
	if c.panelTicks > 30 then check(c, 'dual-class panel finishes', false, 'stuck: ' .. tostring(c.lastStep)) bail() return 'abort' end
	return false
end

local function dualResult(c)
	toWorld()
	local sp = P(0)
	check(c, 'dual-class list holds ' .. c.to, c.listed == true, c.listText)
	local want = VANILLA[c.want] and VANILLA[c.want][1] or (IEX_Multiclass_IdOf and IEX_Multiclass_IdOf(c.want))
	local cls = try(function() return sp.m_typeAI.m_Class end)
	check(c, 'class ' .. c.want, want ~= nil and cls == want, tostring(cls) .. ' want ' .. tostring(want))
	check(c, 'start class too', want ~= nil and try(function() return sp.m_startTypeAI.m_Class end) == want)
	local pl = parts(sp)
	local ok = true
	for _, x in ipairs(c.olds) do ok = ok and pl[x] == c.before[x] end
	for _, x in ipairs(c.news) do ok = ok and pl[x] == 1 end
	check(c, 'old classes keep their levels, new classes 1', ok, levelsText(c, pl))
	check(c, 'XP 0', sp.m_baseStats.m_xp == 0, sp.m_baseStats.m_xp)
	-- LOCALS: IEX-made duals only (an engine pair, vanilla single -> single, leaves them 0)
	local engineMade = c.kind == 'dual' and #c.olds == 1 and #c.news == 1 and VANILLA[c.want] ~= nil
	if not engineMade then
		local d1, d2 = EEex_Sprite_GetLocalInt(sp, 'IEXDUAL'), EEex_Sprite_GetLocalInt(sp, 'IEXDUAL2')
		local o1, o2 = c.olds[1], c.olds[2] or 0
		check(c, ('LOCALS IEXDUAL %d / IEXDUAL2 %d'):format(o1, o2), (d1 == o1 and d2 == o2) or (d1 == o2 and d2 == o1 and o2 ~= 0),
			d1 .. '/' .. d2)
	end
	c.xp = 0
	c.round = 1
	return true
end

local function levelUpStart(c)
	if not c.lvSelected then toWorld() end
	c.lvTries = (c.lvTries or 0)
	-- the character screen is selected one tick before it is asked (under Wine the switch lands a frame later), and
	-- asked up to three times before "no level-up"
	if not c.lvSelected then
		pcall(function() e:SelectEngine(characterScreen) end)
		c.lvSelected = true
		return 'wait'
	end
	local okC, clickable = pcall(function() return characterScreen:IsLevelUpButtonClickable() end)
	if not (okC and clickable) then
		c.lvRetry = (c.lvRetry or 0) + 1
		if c.lvRetry < 3 then
			pcall(function() e:SelectEngine(characterScreen) end)
			return 'wait'
		end
		out(('   %s: no level-up offered (%s, active engine is character screen: %s)'):format(c.id, tostring(clickable),
			tostring(try(function() return e:GetActiveEngine() == characterScreen end))))
		c.lvTries, c.lvRetry, c.lvSelected = 0, 0, false
		return 'none'
	end
	c.lvRetry, c.lvSelected = 0, false
	c.lvTries = c.lvTries + 1
	if c.lvTries > 8 then check(c, 'level-ups end', false, 'more than 8') return 'none' end
	local ok, err = pcall(function() characterScreen:OnLevelUpButtonClick() end)
	if not ok then check(c, 'level-up opens', false, err) return 'none' end
	c.panelTicks = 0
	c.idle = 0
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

local function roundResult(c)
	toWorld()
	local sp = P(0)
	local pl = parts(sp)
	local xp = sp.m_baseStats.m_xp
	local news = c.kind == 'multi' and c.olds or c.news
	local ok, want = true, {}
	for _, x in ipairs(news) do
		local w = levelFor(x, math.floor(xp / #news))
		want[#want + 1] = ROW[x]:sub(1, 3) .. w
		ok = ok and pl[x] == w
	end
	local label = c.kind == 'multi' and 'every class at its XPLEVEL level (XP / classes)' or
		('round %d: new classes at their XPLEVEL level (XP / new classes)'):format(c.round)
	check(c, label, ok, ('xp %d: %s, want %s'):format(xp, levelsText(c, pl), table.concat(want, ' ')))
	if c.kind == 'dual' then
		local keep = true
		for _, x in ipairs(c.olds) do keep = keep and pl[x] == c.before[x] end
		check(c, ('round %d: old classes keep their levels'):format(c.round), keep, levelsText(c, pl))
		if c.round == 2 then
			local maxOld = 0
			for _, x in ipairs(c.olds) do maxOld = math.max(maxOld, c.before[x]) end
			local past = true
			for _, x in ipairs(c.news) do past = past and (pl[x] or 0) > maxOld end
			check(c, 'round 2: every new class past the highest old level ' .. maxOld, past, levelsText(c, pl))
		end
	end
	return true
end

local function xpRound(c)
	local sp = P(0)
	local news = c.kind == 'multi' and c.olds or c.news
	local amount
	if c.kind == 'multi' then
		amount = 60000 * #news
	elseif c.round == 1 then
		amount = 3000 * #news
	else
		local maxOld = 0
		for _, x in ipairs(c.olds) do maxOld = math.max(maxOld, c.before[x]) end
		local need = 0
		for _, x in ipairs(news) do need = math.max(need, xpFor(x, maxOld + 1)) end
		amount = math.max(1000, need * #news - sp.m_baseStats.m_xp + 500 * #news)
	end
	giveXP(sp, amount)
	out(('   %s: +%d XP'):format(c.id, amount))
	return true
end

local function phasesOf(c)
	if c.kind == 'multi' then
		return { setup, 'wait', settled, xpRound, 'wait', settled, 'levelups', roundResult }
	end
	return { setup, 'wait', settled, openDual, clickDual, runDual, 'wait', dualResult,
		xpRound, 'wait', settled, 'levelups', roundResult, function(cc_) cc_.round = 2 return true end,
		xpRound, 'wait', settled, 'levelups', roundResult }
end

-- Driver -------------------------------------------------------------------------------------------------------
local function row(c)
	S.rows[#S.rows + 1] = ('| %s | %s | %s%s | %s | %s |'):format(c.id, c.kind, c.from, c.to and (' -> ' .. c.to) or '',
		c.want or '', (c.fails or 0) == 0 and ('PASS ' .. (c.checks or 0)) or ('FAIL ' .. c.fails .. '/' .. (c.checks or 0) .. ': ' .. c.failText))
end

local function finishAll()
	out('')
	out('| case | kind | combination | class | result |')
	out('|---|---|---|---|---|')
	for _, r in ipairs(S.rows) do out(r) end
	out(('summary: %d pass, %d fail'):format(S.passes, S.fails))
	S.state = 'done'
	S.status('DONE ' .. S.passes .. ' pass ' .. S.fails .. ' fail')
end

local function tickCase()
	if not S.ci then S.ci, S.pi, S.wait = 1, 1, 0 end
	local c = CASES[S.ci]
	if not c then finishAll() return end
	c.phases = c.phases or phasesOf(c)
	local ph = c.phases[S.pi]
	if not ph then
		row(c)
		S.ci, S.pi = S.ci + 1, 1
		return
	end
	if ph == 'wait' then
		S.wait = S.wait + 1
		if S.wait >= 2 then S.wait = 0 S.pi = S.pi + 1 end
		return
	end
	if ph == 'levelups' then
		if c.inLevel then
			local done = runLevelUp(c)
			if done then c.inLevel = false toWorld() end
			return
		end
		local r = levelUpStart(c)
		if r == 'none' then S.pi = S.pi + 1 elseif r ~= 'wait' then c.inLevel = true end
		return
	end
	local ok, r = pcall(ph, c)
	if not ok then check(c, 'phase ' .. S.pi, false, r) r = 'abort' end
	if r == 'abort' then
		toWorld()
		row(c)
		S.ci, S.pi = S.ci + 1, 1
	elseif r then
		S.pi = S.pi + 1
	end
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
		out(('IEX_Multiclass: installed=%s classes=%s; options dualext=%s dual=%s'):format(tostring(i.installed),
			tostring(i.classes), tostring(IEX_Multiclass_GetOption and IEX_Multiclass_GetOption('dualext')),
			tostring(IEX_Multiclass_GetOption and IEX_Multiclass_GetOption('dual'))))
		S.state = 'loadscreen'
		S.status('opening load screen - keys')
		startEngine:OnLoadGameButtonClick()
	elseif S.state == 'loadscreen' then
		for _, f in ipairs(gameSaves and gameSaves.files or {}) do
			local label = tostring(f.slotName or '') .. '|' .. tostring(f.fileName or '')
			if label:find('FREEKITS', 1, true) then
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
