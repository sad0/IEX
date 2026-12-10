--[[
Multiclass XP cap probe (tools/multiclass/run_xpcap_linux.sh; docs/MULTICLASS.md, "XP cap"). Our own code. One game
session, cases on Player1 of the "XPCAP" save: Player1 becomes the class at level 1 with 0 XP, gets XP_GIVEN XP
(opcode 104), then level-ups until none is left (every panel answered, every high level ability pick taken). Checks:
  - XP stat (44) = min(given, cap): the cap of a vanilla multiclass (XPCAP.2DA row, 8000000 in BG2EE / EET with ToB)
    for the IEX classes too (before the fix: the table default, 2950000 = 983333 per class for three parts);
  - each part at the XPLEVEL level of XP stat / number of parts;
  - the high level ability panel was offered and its picks taken.
Output IEX/xpcap_out.txt (PASS / FAIL lines, the HLAs offered, a summary table), status IEX/xpcap_status.txt; the
runner sends F11 while the status ends with "- keys" and grabs the screen on "SHOT <name> - keys". Never saves.
--]]

XC = XC or {}
local S = XC
S.lines = S.lines or {}
S.state = S.state or 'boot'
S.passes = S.passes or 0
S.fails = S.fails or 0
S.rows = S.rows or {}
local XP_GIVEN = XC_XP or 9000000
local CAP = XC_CAP or 8000000

local function writeFile(name, text) if IEX_WriteFile then return IEX_WriteFile(name, text) end return false end
function S.status(s)
	if IEX_Log then pcall(IEX_Log, '[XC] ' .. tostring(s)) end
	pcall(writeFile, 'xpcap_status.txt', tostring(s) .. '\n')
end
function S.flush() pcall(writeFile, 'xpcap_out.txt', table.concat(S.lines, '\n') .. '\n') end
local function out(s) S.lines[#S.lines + 1] = s pcall(IEX_Log, '[XC] ' .. s) S.flush() end

local NG, CN, TN = 0x21, 0x32, 0x22
-- picks: high level abilities at 8,000,000 XP (LUNUMAB.2DA MULTI rows; IEX parts without one: DerivedFirstLevel);
-- on: resrefs the panel must list, and whether each is enabled when it opens (canAdd: spells need the part's top
-- spell level, LEVELUP_MAGE_HIGH / LEVELUP_PRIEST_HIGH).
local CASES = {
	{ id = 'I3', from = 'FIGHTER_SORCERER_THIEF', align = CN, picks = 20,      -- IEX, three parts
	  on = { SPCL900 = true, SPCL928 = true, SPWI920 = false, SPCL910 = true } },
	{ id = 'I2', from = 'FIGHTER_SORCERER', align = CN, picks = 18,            -- IEX, two parts (23)
	  on = { SPCL900 = true, SPCL928 = true, SPWI920 = true } },
	{ id = 'I3b', from = 'CLERIC_MAGE_MONK', align = 0x12, picks = 19,         -- IEX, three parts, no warrior first
	  on = { SPPR721 = true, SPCL928 = true, SPWI920 = false, SPCL900 = true } },
	{ id = 'I2s', from = 'SHAMAN_MONK', align = 0x12, picks = 18,              -- IEX, two parts without MULTI rows
	  on = { SPPR721 = true, SPPR751 = true, SPCL940 = true, SPCL900 = true } },
	{ id = 'I3p', from = 'PALADIN_CLERIC_SORCERER', align = 0x11, picks = 17,  -- IEX, paladin + priest + sorcerer
	  on = { SPCL900 = true, SPCL923 = true, SPPR721 = true, SPCL928 = true, SPWI920 = false } },
	{ id = 'V3', from = 'FIGHTER_MAGE_THIEF', align = CN, picks = 20,          -- vanilla control (10)
	  on = { SPCL900 = true, SPCL910 = true, SPCL928 = true } },
	{ id = 'V2', from = 'FIGHTER_MAGE', align = CN, picks = 18,                -- vanilla control (7)
	  on = { SPCL900 = true, SPCL928 = true, SPWI920 = true } },
	{ id = 'S1', from = 'FIGHTER', align = CN },                               -- single class (Remove XP Cap test)
}
if XC_ONLY then
	local keep = {}
	for _, c in ipairs(CASES) do if XC_ONLY[c.id] then keep[#keep + 1] = c end end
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
		if not need or need <= 0 or need > xp then break end  -- past the table's last level: 0 (default)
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
local function check(c, label, ok, detail)
	if ok then S.passes = S.passes + 1 else S.fails = S.fails + 1 c.fails = (c.fails or 0) + 1 c.failText = c.failText or label end
	c.checks = (c.checks or 0) + 1
	out(('%s %s: %s%s'):format(ok and 'PASS' or 'FAIL', c.id, label, detail and (' (' .. tostring(detail) .. ')') or ''))
end
local function stat(sp, id) local ok, v = pcall(EEex_Sprite_GetStat, sp, id) return ok and v or nil end
local function toWorld()
	pcall(function() if e:GetActiveEngine() ~= worldScreen then e:SelectEngine(worldScreen) end end)
end
local function doneClickable() local ok, r = pcall(cc, 'IsDoneButtonClickable') return ok and r end
-- Done; when Done stays greyed after the high level abilities are taken, the third time it is pressed anyway (unspent
-- points are not what this probe checks).
local function popDone(what, c)
	if not doneClickable() then
		if not c then return what .. ': done not clickable' end
		c.forced = (c.forced or 0) + 1
		if c.forced < 3 then return what .. ': done not clickable' end
		c.forced = 0
		c.forcedDone = (c.forcedDone or 0) + 1
		Infinity_PopMenu()
		cc('OnDoneButtonClick')
		return what .. ': done pressed with points left'
	end
	Infinity_PopMenu()
	cc('OnDoneButtonClick')
	return what .. ': done'
end
local MENUS = { 'CHARGEN_PROFICIENCIES', 'LEVELUP_PROFICIENCIES', 'CHARGEN_SKILLS', 'CHARGEN_HATEDRACE',
	'CHARGEN_CHOOSE_SPELLS', 'CHARGEN_MEMORIZE_MAGE', 'CHARGEN_MEMORIZE_PRIEST', 'CHARGEN_HIGH_LEVEL_ABILITIES' }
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
		local any = false
		for _, k in ipairs(chargen.thief_skill or {}) do
			if pcall(cc, 'OnThiefSkillPlusMinusButtonClick', k.id, true) then any = true end
		end
		if not any then break end
	end
end
local function spells()
	for _ = 1, 4 do
		for i = 1, 60 do
			if doneClickable() then return end
			pcall(cc, 'OnLearnMageSpellButtonClick', i)
		end
	end
end
-- High level abilities: the names offered, then picks (first row with a free "+") until none is left.
local function hlas(c)
	local names = {}
	for i, h in ipairs(chargen.HLAs or {}) do
		names[#names + 1] = tostring(Infinity_FetchString(h.name))
	end
	c.hlaOffered = (c.hlaOffered or 0) + #names
	if not c.hlaPicks0 then
		c.hlaPicks0 = chargen.numHLAs
		local seen, dup, state = {}, {}, {}
		for _, h in ipairs(chargen.HLAs or {}) do
			local r = tostring(h.resref):upper()
			if seen[r] then dup[#dup + 1] = r end
			seen[r] = true
			state[#state + 1] = r .. (h.canAdd and '+' or '-')
		end
		out(('   %s HLA rows: %s'):format(c.id, table.concat(state, ' ')))
		if c.picks then
			check(c, 'HLA picks', tonumber(chargen.numHLAs) == c.picks, ('%s, expected %d'):format(tostring(chargen.numHLAs), c.picks))
		end
		check(c, 'HLA list has no duplicate', #dup == 0, #dup > 0 and table.concat(dup, ' ') or nil)
		for r, want in pairs(c.on or {}) do
			-- Player1 keeps the abilities picked in earlier cases: one it already has (count > 0) may be at its
			-- NUM_ALLOWED, so "enabled" accepts it greyed out.
			local got, had
			for _, h in ipairs(chargen.HLAs or {}) do
				if tostring(h.resref):upper() == r then got = h.canAdd and true or false had = (tonumber(h.count) or 0) > 0 end
			end
			local ok = got == want or (want and got == false and had)
			check(c, 'HLA ' .. r .. (want and ' enabled' or ' listed, disabled'), ok, 'got ' .. tostring(got) .. (had and ', already owned' or ''))
		end
	end
	out(('   %s HLA panel: %s picks, %d offered: %s'):format(c.id, tostring(chargen.numHLAs), #names, table.concat(names, ', ')))
	for _ = 1, 30 do
		if (tonumber(chargen.numHLAs) or 0) <= 0 then break end
		local picked = false
		for i = 1, #(chargen.HLAs or {}) do
			if chargenHLAPlusMinusFrame(3, i) ~= 3 then
				pcall(cc, 'OnHLAButtonClick', i, 1)
				picked = true
				break
			end
		end
		if not picked then break end
	end
	local taken = {}
	for _, h in ipairs(chargen.HLAs or {}) do
		if (tonumber(h.count) or 0) > 0 then taken[#taken + 1] = tostring(Infinity_FetchString(h.name)) .. ' x' .. h.count end
	end
	c.hlaTaken = table.concat(taken, ', ')
	out(('   %s HLA picks taken: %s (left %s)'):format(c.id, c.hlaTaken, tostring(chargen.numHLAs)))
end
-- The level-up panel's High Level Abilities button: Done stays greyed until the picks are taken.
local function hlaButton(c)
	if c.hlaSeen then return nil end
	local ok, clickable = pcall(cc, 'IsHighLevelAbilitiesButtonClickable')
	if not (ok and clickable) then return nil end
	cc('OnHighLevelAbilitiesButtonClick')
	return 'high level abilities button'
end
local function panelStep(c)
	if onStack('CHARGEN_HIGH_LEVEL_ABILITIES') then
		if not c.hlaShot then
			c.hlaShot = true
			S.status('SHOT hla-' .. c.id .. ' - keys')
			return 'HLA shot'
		end
		hlas(c)
		c.hlaSeen = true
		return popDone('HLA')
	end
	if (onStack('CHARGEN_PROFICIENCIES') or onStack('LEVELUP_PROFICIENCIES')) and not doneClickable() then
		local r = hlaButton(c)
		if r then return r end
	end
	if onStack('CHARGEN_PROFICIENCIES') then profs() skills() profs() return popDone('proficiencies', c) end
	if onStack('LEVELUP_PROFICIENCIES') then profs() skills() profs() return popDone('level-up proficiencies', c) end
	if onStack('CHARGEN_SKILLS') then skills() return popDone('skills', c) end
	if onStack('CHARGEN_HATEDRACE') then
		local h = chargen.hatedRace and chargen.hatedRace[1]
		if h then cc('OnRacialEnemySelectButtonClick', h.id) end
		return popDone('hated race')
	end
	if onStack('CHARGEN_CHOOSE_SPELLS') then spells() return popDone('spells') end
	if onStack('CHARGEN_MEMORIZE_MAGE') then return popDone('memorize mage') end
	if onStack('CHARGEN_MEMORIZE_PRIEST') then return popDone('memorize priest') end
	if onStack('CHARGEN_HIGH_LEVEL_ABILITIES') then
		if not c.hlaShot then
			c.hlaShot = true
			S.status('SHOT hla-' .. c.id .. ' - keys')
			return 'HLA shot'
		end
		hlas(c)
		c.hlaSeen = true
		return popDone('HLA')
	end
	return nil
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
	for i, cls in ipairs(sub) do r[#r + 1] = { cls, lv[i] } end
	return r
end
local function levelsText(pl)
	local t = {}
	for _, x in ipairs(pl) do t[#t + 1] = ROW[x[1]]:sub(1, 3) .. tostring(x[2]) end
	return table.concat(t, ' ')
end

local function setup(c)
	local sp = P(0)
	local id, p = classOf(c.from)
	if not id then check(c, 'class ' .. c.from .. ' known', false) return 'abort' end
	c.classId, c.parts = id, p
	for _, f in ipairs({ 'm_typeAI', 'm_liveTypeAI', 'm_startTypeAI' }) do
		pcall(function() sp[f].m_Class = id sp[f].m_Race = 2 sp[f].m_Alignment = c.align end)
	end
	local b = sp.m_baseStats
	pcall(function() b.m_race = 2 end)
	b.m_level1, b.m_level2, b.m_level3 = 1, #p > 1 and 1 or 0, #p > 2 and 1 or 0
	b.m_xp = 0
	b.m_mageSpecUpperWord, b.m_mageSpecialization = 0, 0x4000
	for _, f in ipairs({ 'm_STRBase', 'm_INTBase', 'm_WISBase', 'm_DEXBase', 'm_CONBase', 'm_CHRBase' }) do
		pcall(function() b[f] = 18 end)
	end
	pcall(function() b.m_STRExtraBase = 0 end)
	for _, n in ipairs({ 'IEXDUAL', 'IEXDUAL2', 'IEXMCKIT2', 'IEXMCKIT3' }) do EEex_Sprite_SetLocalInt(sp, n, 0) end
	pcall(EEex_GameObject_ApplyEffect, sp, { effectID = 0, durationType = 0, duration = 1, effectAmount = 0,
		sourceID = sp.m_id, sourceTarget = sp.m_id })
	out(('== %s: %s (%d), %d parts, level 1, XP 0'):format(c.id, c.from, id, #p))
	return true
end

local function giveXP(c)
	local sp = P(0)
	pcall(EEex_GameObject_ApplyEffect, sp, { effectID = 104, durationType = 1, effectAmount = XP_GIVEN, dicesize = 0,
		sourceID = sp.m_id, sourceTarget = sp.m_id })
	out(('   %s: +%d XP (opcode 104)'):format(c.id, XP_GIVEN))
	c.settle = 0
	return true
end

-- derived XP stat follows (capped): wait until it is non-zero and stable for 3 ticks
local function settled(c)
	local sp = P(0)
	local x = stat(sp, 44)
	c.settle = (c.settle or 0) + 1
	if x and x > 0 and x == c.lastX then c.stable = (c.stable or 0) + 1 else c.stable = 0 end
	c.lastX = x
	return c.stable >= 3 or c.settle >= 40
end

local function capResult(c)
	local sp = P(0)
	local x = stat(sp, 44)
	local want = math.min(XP_GIVEN, CAP)
	c.xpStat = x
	out(('   %s: base XP %s, XP stat (44) %s, XP trigger XP(Myself,%d) %s / XPGT(Myself,%d) %s'):format(c.id,
		tostring(sp.m_baseStats.m_xp), tostring(x), want, tostring(try(EEex_Trigger_EvalConditionalStringAsAIBase,
		('XP(Myself,%d)'):format(want), sp)), 2950000, tostring(try(EEex_Trigger_EvalConditionalStringAsAIBase,
		'XPGT(Myself,2950000)', sp))))
	check(c, ('XP stat = cap %d'):format(want), x == want, ('%s, %s per class'):format(tostring(x),
		x and math.floor(x / #c.parts) or '?'))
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
		if c.lvRetry < 3 then
			pcall(function() e:SelectEngine(characterScreen) end)
			return 'wait'
		end
		c.lvRetry, c.lvSelected = 0, false
		return 'none'
	end
	c.lvRetry, c.lvSelected = 0, false
	c.lvTries = (c.lvTries or 0) + 1
	if c.lvTries > 40 or (c.stuckOnce and c.lvTries > 2) then check(c, 'level-ups end', false, 'more than 40') return 'none' end
	local ok, err = pcall(function() characterScreen:OnLevelUpButtonClick() end)
	if not ok then check(c, 'level-up opens', false, err) return 'none' end
	c.panelTicks = 0
	c.idle = 0
	return true
end

local function runLevelUp(c)
	c.panelTicks = c.panelTicks + 1
	local r = panelStep(c)
	if r and r == c.lastStep and r:find('not clickable', 1, true) then
		c.stuck = (c.stuck or 0) + 1
		if c.stuck == 1 then out('   ' .. c.id .. ' level-up: ' .. r) end
	elseif r then
		c.stuck = 0
		out('   ' .. c.id .. ' level-up: ' .. r)
	end
	if r then c.idle = 0 c.lastStep = r else c.idle = c.idle + 1 end
	if (c.stuck or 0) >= 15 then
		S.status('SHOT stuck-' .. c.id .. ' - keys')
		check(c, 'level-up panels finish', false, 'stuck: ' .. tostring(c.lastStep))
		c.stuckOnce = true
		bail()
		return true
	end
	if c.idle >= 2 then return true end
	if c.panelTicks > 200 then check(c, 'level-up panels finish', false, 'stuck: ' .. tostring(c.lastStep)) bail() return true end
	return false
end

local function levelResult(c)
	toWorld()
	local sp = P(0)
	local pl = parts(sp)
	local x = stat(sp, 44) or 0
	local ok, want = true, {}
	for _, pr in ipairs(pl) do
		local w = levelFor(pr[1], math.floor(x / #pl))
		want[#want + 1] = ROW[pr[1]]:sub(1, 3) .. w
		ok = ok and pr[2] == w
	end
	c.levels = levelsText(pl)
	out(('   %s: %d level-up(s); levels %s'):format(c.id, c.lvTries or 0, c.levels))
	check(c, 'every part at its XPLEVEL level (XP stat / parts)', ok, ('xp %d: %s, want %s'):format(x, c.levels,
		table.concat(want, ' ')))
	check(c, 'high level abilities offered and taken', c.hlaSeen == true and (c.hlaOffered or 0) > 0,
		('offered %s, picks %s, taken: %s'):format(tostring(c.hlaOffered), tostring(c.hlaPicks0), tostring(c.hlaTaken)))
	c.recordShot = true
	return true
end

local function openRecord(c)
	pcall(function() e:SelectEngine(characterScreen) end)
	S.status('SHOT record-' .. c.id .. ' - keys')
	return true
end

local function phasesOf(c)
	return { setup, 'wait', 'wait', giveXP, settled, capResult, 'levelups', levelResult, openRecord, 'wait', 'wait', 'wait' }
end

local function row(c)
	S.rows[#S.rows + 1] = ('| %s | %s (%s) | %s | %s | %s | %s |'):format(c.id, c.from, tostring(c.classId),
		tostring(c.xpStat), tostring(c.levels), tostring(c.hlaTaken),
		(c.fails or 0) == 0 and ('PASS ' .. (c.checks or 0)) or ('FAIL ' .. c.fails .. '/' .. (c.checks or 0) .. ': ' .. c.failText))
end

local function finishAll()
	toWorld()
	out('')
	out('| case | class | XP stat | levels | HLAs taken | result |')
	out('|---|---|---|---|---|---|')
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
		toWorld()
		S.status('next case - keys')
		S.ci, S.pi = S.ci + 1, 1
		return
	end
	if ph == 'wait' then
		S.pi = S.pi + 1
		return
	end
	if ph == 'levelups' then
		if c.inLevel then
			local done = runLevelUp(c)
			if done then c.inLevel = false toWorld() S.status('world - keys') end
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
		out(('IEX_Multiclass: installed=%s sites=%s classes=%s refused=%s why=%s; IEX %s'):format(tostring(i.installed),
			tostring(i.sites), tostring(i.classes), tostring(i.refused), tostring(i.why), tostring(IEX_Version and IEX_Version() or '?')))
		S.state = 'loadscreen'
		S.status('opening load screen - keys')
		startEngine:OnLoadGameButtonClick()
	elseif S.state == 'loadscreen' then
		for _, f in ipairs(gameSaves and gameSaves.files or {}) do
			local label = tostring(f.slotName or '') .. '|' .. tostring(f.fileName or '')
			if label:find('XPCAP', 1, true) then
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
