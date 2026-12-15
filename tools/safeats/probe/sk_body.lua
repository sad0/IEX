--[[
Skills and Abilities "Assign Skills to Bards" probe (docs/SA_SKILLS.md; tools/safeats/run_saskills_linux.sh /
run_saskills_wine.sh). Our own code. One game session on Player1 of the "SKTEST" save (Chapter 1 Start):
  SK_MODE 'on'   (S&A #12 installed, M_MOTHI9.lua + M_MOTHI1.lua in override): IEX's saBardSkillPoints / fullThieving.
  SK_MODE 'off'  (both files moved away): the engine's own behaviour (control).
  SK_MODE 'reload': loads the quick save the 'on' run wrote and prints the bard's levels and skills.
Each case: Player1 becomes the class at level 1 with 0 XP and Pick Pockets PP0, gets the XP of a target level, then
level-ups until none is left. On every level-up panel (right after CScreenCreateChar::ResetLevelUpPanel) it reads
createCharScreen.m_nExtraSkillPoints (the pool), the base Pick Pockets and chargen.levelInfo (the level-up text), then
spends the pool on the skills other than Pick Pockets and presses Done.
The bard's Thieving button: the action bar button of type THIEVING (12) pressed with CInfButtonArray::OnLButtonPressed,
then the game cursor (m_iconIndex: 0x24 thief, 0x28 bard pick pocket).
Output IEX/sk_out.txt (PASS / FAIL lines, summary table), status IEX/sk_status.txt; the runner sends F11 while the
status ends with "- keys" and grabs the screen on "SHOT <name> - keys".
--]]

SK = SK or {}
local S = SK
S.lines = S.lines or {}
S.state = S.state or 'boot'
S.passes, S.fails = S.passes or 0, S.fails or 0
S.rows = S.rows or {}
local MODE = SK_MODE or 'on'
local FIX = MODE == 'on'

local function writeFile(name, text) if IEX_WriteFile then return IEX_WriteFile(name, text) end return false end
function S.status(s)
	if IEX_Log then pcall(IEX_Log, '[SK] ' .. tostring(s)) end
	pcall(writeFile, 'sk_status.txt', tostring(s) .. '\n')
end
function S.flush() pcall(writeFile, 'sk_out.txt', table.concat(S.lines, '\n') .. '\n') end
local function out(s) S.lines[#S.lines + 1] = s pcall(IEX_Log, '[SK] ' .. s) S.flush() end

-- CRE header offsets of the thief skills (m_baseStats = CCreatureFileHeader, CRE offset - 8)
local SK_OFF = { PP = 0x62, OL = 0x5f, FT = 0x5e, MS = 0x60, HS = 0x5d, DI = 0x5c, ST = 0x61 }
local PP0 = 40
local HUMAN, CN = 1, 0x22
local K = { NONE = { row = 0, kit = 0x4000 }, BLADE = { row = 13, kit = 0x400D }, SKALD = { row = 15, kit = 0x400F } }
local BASE = { MAGE = 1, FIGHTER = 2, CLERIC = 3, THIEF = 4, BARD = 5, SORCERER = 19 }
local ROW = {}
for k, v in pairs(BASE) do ROW[v] = k end

-- steps: target level of the checked part (bard / thief part); the XP given is what that level needs (x parts)
local CASES = {
	{ id = 'T1', from = 'THIEF', cre = 'NONE', part = 4, steps = { 2, 3 }, what = 'single thief (control)' },
	{ id = 'ST', from = 'SORCERER_THIEF', cre = 'NONE', part = 4, steps = { 2, 3 }, what = 'IEX Sorcerer/Thief (S&A #500, control)' },
	{ id = 'B2', from = 'BARD', cre = 'BLADE', part = 5, steps = { 2, 3 }, what = 'Blade (bard kit)' },
	{ id = 'B1', from = 'BARD', cre = 'NONE', part = 5, steps = { 2, 3, 5 }, what = 'pure bard', cursor = true, save = true },
}
if SK_ONLY then
	local keep = {}
	for _, c in ipairs(CASES) do if SK_ONLY[c.id] then keep[#keep + 1] = c end end
	CASES = keep
end

local function classOf(name)
	if BASE[name] then return BASE[name], { BASE[name] } end
	for _, row in ipairs(IEX_Multiclass_Classes and IEX_Multiclass_Classes() or {}) do
		if row.name == name then
			local id = IEX_Multiclass_Assign(name)
			local p = {}
			for i, c in ipairs(row.sub) do p[i] = c end
			return id, p
		end
	end
	return nil, nil
end
local xpTable, skTable
local function xpFor(cls, level)
	xpTable = xpTable or EEex_Resource_Load2DA('XPLEVEL')
	return tonumber(xpTable:getAtLabels(tostring(level), ROW[cls])) or 0
end
-- THIEFSKL LEVEL_POINTS of a row (bard kits have rows of their own with S&A)
local function levelPoints(rowName)
	skTable = skTable or EEex_Resource_Load2DA('THIEFSKL')
	return tonumber(skTable:getAtLabels('LEVEL_POINTS', rowName)) or tonumber(skTable:getAtLabels(rowName, 'LEVEL_POINTS'))
end
local function startPoints(rowName)
	skTable = skTable or EEex_Resource_Load2DA('THIEFSKL')
	return tonumber(skTable:getAtLabels('START_POINTS', rowName)) or tonumber(skTable:getAtLabels(rowName, 'START_POINTS'))
end

local function P(i) return EEex_Sprite_GetInPortrait(i) end
local function try(f, ...) local ok, v = pcall(f, ...) if ok then return v end return 'error: ' .. tostring(v) end
local function onStack(name) local ok, r = pcall(Infinity_IsMenuOnStack, name) return ok and r end
local function cc(method, ...) local f = createCharScreen[method] return f(createCharScreen, ...) end
local function check(c, label, ok, detail)
	if ok then S.passes = S.passes + 1 else S.fails = S.fails + 1 c.fails = (c.fails or 0) + 1 c.failText = c.failText or label end
	c.checks = (c.checks or 0) + 1
	out(('%s %s: %s%s'):format(ok and 'PASS' or 'FAIL', c.id, label, detail and (' (' .. tostring(detail) .. ')') or ''))
end
local function baseAddr(sp) return EEex_UDToPtr(sp) + 0x560 end
local function skill(sp, k) return EEex_ReadU8(baseAddr(sp) + SK_OFF[k]) end
local function setSkill(sp, k, v) EEex_WriteU8(baseAddr(sp) + SK_OFF[k], v) end
local function skillsText(sp)
	local t = {}
	for _, k in ipairs({ 'PP', 'OL', 'FT', 'MS', 'HS', 'DI', 'ST' }) do t[#t + 1] = k .. '=' .. tostring(try(skill, sp, k)) end
	return table.concat(t, ' ')
end
local function toWorld() pcall(function() if e:GetActiveEngine() ~= worldScreen then e:SelectEngine(worldScreen) end end) end
local function doneClickable() local ok, r = pcall(cc, 'IsDoneButtonClickable') return ok and r end
local function levels(sp) local b = sp.m_baseStats return { b.m_level1, b.m_level2, b.m_level3 } end
local function partLevel(c, sp)
	local lv = levels(sp)
	for i, p in ipairs(c.parts) do if p == c.part then return lv[i] end end
	return nil
end

local function setup(c)
	local sp = P(0)
	local id, p = classOf(c.from)
	if not id then check(c, 'class ' .. c.from .. ' known', false) return 'abort' end
	c.classId, c.parts = id, p
	for _, f in ipairs({ 'm_typeAI', 'm_liveTypeAI', 'm_startTypeAI' }) do
		pcall(function() sp[f].m_Class = id sp[f].m_Race = HUMAN sp[f].m_Alignment = CN end)
	end
	local b = sp.m_baseStats
	pcall(function() b.m_race = HUMAN end)
	b.m_level1, b.m_level2, b.m_level3 = 1, #p > 1 and 1 or 0, #p > 2 and 1 or 0
	b.m_xp = 0
	local kit = K[c.cre].kit
	b.m_mageSpecUpperWord, b.m_mageSpecialization = bit32.rshift(kit, 16), bit32.band(kit, 0xffff)
	for _, f in ipairs({ 'm_STRBase', 'm_INTBase', 'm_WISBase', 'm_DEXBase', 'm_CONBase', 'm_CHRBase' }) do
		pcall(function() b[f] = 17 end)
	end
	for _, n in ipairs({ 'IEXDUAL', 'IEXDUAL2', 'IEXMCKIT2', 'IEXMCKIT3' }) do EEex_Sprite_SetLocalInt(sp, n, 0) end
	for k in pairs(SK_OFF) do setSkill(sp, k, 0) end
	setSkill(sp, 'PP', PP0)
	pcall(EEex_GameObject_ApplyEffect, sp, { effectID = 0, durationType = 0, duration = 1, effectAmount = 0,
		sourceID = sp.m_id, sourceTarget = sp.m_id })
	c.lpRow = (c.part == 5 and c.cre ~= 'NONE') and c.cre or ROW[c.part]
	c.lp = levelPoints(c.lpRow)
	out(('== %s: %s; %s (%d), CRE kit 0x%x, level 1, XP 0, THIEFSKL %s START %s LEVEL %s; skills %s'):format(c.id, c.what,
		c.from, id, kit, c.lpRow, tostring(startPoints(c.lpRow)), tostring(c.lp), skillsText(sp)))
	c.si = 1
	return true
end

-- XP for the target level of the checked part (every part gets XP / parts)
local function giveXP(c)
	local sp = P(0)
	local target = c.steps[c.si]
	local want = xpFor(c.part, target) * #c.parts
	local have = sp.m_baseStats.m_xp
	c.fromLevel = partLevel(c, sp)
	c.ppBefore = skill(sp, 'PP')
	c.pool, c.panels, c.panelPP, c.texts, c.panelPools = 0, 0, {}, {}, {}
	pcall(EEex_GameObject_ApplyEffect, sp, { effectID = 104, durationType = 1, effectAmount = want - have, dicesize = 0,
		sourceID = sp.m_id, sourceTarget = sp.m_id })
	out(('   %s step L%d -> L%d: +%d XP (opcode 104), Pick Pockets before %d'):format(c.id, c.fromLevel, target, want - have, c.ppBefore))
	c.settle, c.stable, c.lastX = 0, 0, nil
	return true
end
local function settled(c)
	-- the derived XP (stat 44) must have caught up with the base XP: under Wine the effect can take longer than the
	-- 3 stable ticks (the old value stays stable meanwhile)
	local x = EEex_Sprite_GetStat(P(0), 44)
	local base = P(0).m_baseStats.m_xp
	c.settle = c.settle + 1
	if x and x > 0 and x == c.lastX and x == base then c.stable = c.stable + 1 else c.stable = 0 end
	c.lastX = x
	return c.stable >= 3 or c.settle >= 200
end

-- one level-up panel: read the pool, Pick Pockets, the text; spend the pool away from Pick Pockets; Done
local function readPanel(c)
	local sp = P(0)
	local pool = tonumber(try(function() return createCharScreen.m_nExtraSkillPoints end))
	local pp = skill(sp, 'PP')
	local info = tostring(try(function() return chargen.levelInfo end))
	c.panels = c.panels + 1
	c.pool = c.pool + (pool or 0)
	c.panelPP[#c.panelPP + 1] = pp
	c.panelPools[#c.panelPools + 1] = pool or 0
	c.lastPanelPP = pp
	local line
	for l in info:gmatch('[^\r\n]+') do
		if l:find(':%s*%-?%d+%s*$') and (l:lower():find('skill') or l:lower():find('thie')) then line = l end
	end
	c.texts[#c.texts + 1] = line or '(no skill point line)'
	out(('   %s panel %d: m_nExtraSkillPoints %s, base Pick Pockets %d, levels %s, text line: %s'):format(c.id, c.panels,
		tostring(pool), pp, table.concat(levels(sp), '/'), tostring(line)))
	if not c.infoShown then
		c.infoShown = true
		out('   level-up text: ' .. info:gsub('[\r\n]+', ' | '))
	end
end
local function spend()
	for _ = 1, 60 do
		if doneClickable() then break end
		local any = false
		for _, k in ipairs(chargen.thief_skill or {}) do
			local name = tostring(try(Infinity_FetchString, k.name)):lower()
			if not name:find('pick') then
				if pcall(cc, 'OnThiefSkillPlusMinusButtonClick', k.id, true) then any = true end
			end
		end
		if not any then break end
	end
end
local function profs()
	for _ = 1, 20 do
		if doneClickable() then break end
		for _, p in ipairs(chargen.proficiency or {}) do pcall(cc, 'OnProficiencyPlusMinusButtonClick', p.id, true) end
	end
end
local function popDone(c, what)
	if not doneClickable() then
		c.forced = (c.forced or 0) + 1
		if c.forced < 3 then return what .. ': done not clickable' end
		c.forced = 0
		Infinity_PopMenu()
		cc('OnDoneButtonClick')
		return what .. ': done pressed with points left'
	end
	c.forced = 0
	Infinity_PopMenu()
	cc('OnDoneButtonClick')
	return what .. ': done'
end
local function panelStep(c)
	if onStack('LEVELUP_PROFICIENCIES') or onStack('CHARGEN_PROFICIENCIES') then
		if not c.panelRead then
			c.panelRead = true
			readPanel(c)
			if not c.shot then c.shot = true S.status('SHOT ' .. MODE .. '-' .. c.id .. '-L' .. c.steps[c.si] .. ' - keys') return 'shot' end
		end
		spend() profs() spend()
		return popDone(c, 'level-up panel')
	end
	if onStack('CHARGEN_SKILLS') then spend() return popDone(c, 'skills') end
	if onStack('CHARGEN_CHOOSE_SPELLS') then
		for _ = 1, 4 do for i = 1, 60 do if doneClickable() then break end pcall(cc, 'OnLearnMageSpellButtonClick', i) end end
		return popDone(c, 'spells')
	end
	if onStack('CHARGEN_MEMORIZE_MAGE') then return popDone(c, 'memorize mage') end
	if onStack('CHARGEN_MEMORIZE_PRIEST') then return popDone(c, 'memorize priest') end
	if onStack('CHARGEN_HIGH_LEVEL_ABILITIES') then return popDone(c, 'HLA') end
	return nil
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
		if c.lvRetry < (SK_LVRETRY or 3) then pcall(function() e:SelectEngine(characterScreen) end) return 'wait' end
		out(('   %s level-up button not clickable after %d tries: XP %s stat44 %s levels %s'):format(c.id, c.lvRetry,
			tostring(try(function() return P(0).m_baseStats.m_xp end)), tostring(EEex_Sprite_GetStat(P(0), 44)),
			table.concat(levels(P(0)), '/')))
		c.lvRetry, c.lvSelected = 0, false
		return 'none'
	end
	c.lvRetry, c.lvSelected = 0, false
	c.lvTries = (c.lvTries or 0) + 1
	if c.lvTries > 20 then check(c, 'level-ups end', false, 'more than 20') return 'none' end
	c.panelRead, c.shot = false, c.shot
	local ok, err = pcall(function() characterScreen:OnLevelUpButtonClick() end)
	if not ok then check(c, 'level-up opens', false, err) return 'none' end
	c.panelTicks, c.idle = 0, 0
	return true
end
local function runLevelUp(c)
	c.panelTicks = c.panelTicks + 1
	local r = panelStep(c)
	if r then out('   ' .. c.id .. ' level-up: ' .. r) c.idle = 0 else c.idle = c.idle + 1 end
	if c.idle >= 2 then return true end
	if c.panelTicks > 100 then
		check(c, 'level-up panels finish', false, 'stuck')
		pcall(function() createCharScreen:OnCancelButtonClick() end)
		toWorld()
		return true
	end
	return false
end

-- after the level-ups of a step: the checks
local function stepResult(c)
	toWorld()
	local sp = P(0)
	local target = c.steps[c.si]
	local now = partLevel(c, sp)
	local gained = now - c.fromLevel
	local tag = ('L%d->L%d'):format(c.fromLevel, now)
	check(c, tag .. ' level reached', now == target, ('%s, want %d; %d panel(s)'):format(table.concat(levels(sp), '/'), target, c.panels))
	local want
	if c.part == 5 and not FIX then
		-- engine (no fix): START - old level x LEVEL per panel, one panel per level
		local st = startPoints(c.lpRow) or 0
		want = 0
		if c.panels == 1 then
			want = st - c.fromLevel * (c.lp or 0)
		else
			for l = c.fromLevel, now - 1 do want = want + st - l * (c.lp or 0) end
		end
	else
		want = gained * (c.lp or 0)
	end
	check(c, tag .. ' skill points to spend', c.pool == want, ('%d over %d panel(s), want %d'):format(c.pool, c.panels, want))
	if c.part == 5 then
		if FIX then
			-- THIEFSCL BARD / kit Pick Pockets 100 (S&A): the points put there stay
			local okPP = true
			for _, pp in ipairs(c.panelPP) do okPP = okPP and pp == c.ppBefore end
			check(c, tag .. ' invested Pick Pockets kept', okPP and skill(sp, 'PP') == c.ppBefore,
				('before %d, on the panels %s, after %d'):format(c.ppBefore, table.concat(c.panelPP, ','), skill(sp, 'PP')))
			local okText = true
			-- each panel's text line shows that panel's pool (15 per bard level gained)
			for i, t in ipairs(c.texts) do okText = okText and t:find(':%s*' .. tostring(c.panelPools[i]) .. '%s*$') ~= nil end
			check(c, tag .. ' level-up text shows the points', okText, table.concat(c.texts, ' / '))
		else
			check(c, tag .. ' Pick Pockets reset by the engine (SKILLBRD, control)', c.lastPanelPP ~= c.ppBefore,
				('before %d, on the panels %s'):format(c.ppBefore, table.concat(c.panelPP, ',')))
		end
	end
	out(('   %s %s: skills now %s'):format(c.id, tag, skillsText(sp)))
	c.result = (c.result and (c.result .. '; ') or '') .. ('%s pool %d/%d PP %d->%s'):format(tag, c.pool, want, c.ppBefore,
		table.concat(c.panelPP, ','))
	-- next step: back to giveXP
	c.si = c.si + 1
	if c.steps[c.si] then
		S.pi = c.stepPhase - 1
		-- set PP to a new known value before the next step (Pick Pockets kept must not be a coincidence)
		setSkill(sp, 'PP', PP0 + 5 * c.si)
	end
	return true
end

-- the bard's Thieving button
local function cursorTest(c)
	if not c.cursor then return true end
	local sp = P(0)
	toWorld()
	pcall(Infinity_OnPortraitLClick, 1) pcall(Infinity_OnPortraitLClick, 0)
	local arr = EEex_Actionbar_GetArray()
	local slot
	for i = 0, 11 do
		local t = try(function() return arr.m_buttonTypes:get(i) end)
		if t == 12 then slot = i end
	end
	c.cursorSlot = slot
	out(('   %s action bar state %s, Thieving button slot %s'):format(c.id, tostring(try(EEex_Actionbar_GetState)), tostring(slot)))
	return true
end
local function cursorPress(c)
	if not c.cursor then return true end
	local g = EEex_EngineGlobal_CBaldurChitin.m_pObjectGame
	if not c.cursorSlot then check(c, 'Thieving button on the bard bar', false) return true end
	local ok, err = pcall(function() EEex_Actionbar_GetArray():OnLButtonPressed(c.cursorSlot) end)
	local icon, st = try(function() return g.m_iconIndex end), try(function() return g.m_nState end)
	local want = FIX and 0x24 or 0x28
	check(c, ('Thieving button cursor %s'):format(FIX and 'thief (0x24, fullThieving)' or 'bard pick pocket (0x28, engine)'),
		ok and icon == want, ('pressed %s %s, game state %s, cursor 0x%x'):format(tostring(ok), tostring(err or ''), tostring(st),
		tonumber(icon) or -1))
	c.result = (c.result or '') .. ('; cursor 0x%x'):format(tonumber(icon) or -1)
	S.status('SHOT ' .. MODE .. '-cursor - keys')
	return true
end
local function cursorRelease(c)
	if not c.cursor then return true end
	pcall(function() EEex_EngineGlobal_CBaldurChitin.m_pObjectGame:SetState(0, 0) end)
	return true
end
local function saveIt(c)
	if not (c.save and FIX) then return true end
	local sp = P(0)
	out(('SAVED class %d levels %s skills %s'):format(sp.m_typeAI.m_Class, table.concat(levels(sp), '/'), skillsText(sp)))
	pcall(EEex_Action_QueueResponseStringOnAIBase, 'SaveGame(9)', sp)
	out('   save: SaveGame(9) queued')
	return true
end

local function phasesOf(c)
	local ph = { setup, 'wait', 'wait', giveXP, settled, 'levelups', stepResult, cursorTest, 'wait', cursorPress, 'wait',
		cursorRelease, saveIt, 'wait', 'wait', 'wait', 'wait', 'wait', 'wait' }
	c.stepPhase = 4  -- index of giveXP: stepResult sets S.pi = stepPhase - 1, tickCase adds 1
	return ph
end

local function row(c)
	S.rows[#S.rows + 1] = ('| %s | %s (%s) %s | %s | %s |'):format(c.id, c.from, tostring(c.classId), c.cre, tostring(c.result),
		(c.fails or 0) == 0 and ('PASS ' .. (c.checks or 0)) or ('FAIL ' .. c.fails .. '/' .. (c.checks or 0) .. ': ' .. c.failText))
end
local function finishAll()
	toWorld()
	out('')
	out('| case | class | steps | result |')
	out('|---|---|---|---|')
	for _, r in ipairs(S.rows) do out(r) end
	out(('summary (%s): %d pass, %d fail'):format(MODE, S.passes, S.fails))
	S.state = 'done'
	S.status('DONE ' .. S.passes .. ' pass ' .. S.fails .. ' fail')
end

local function tickCase()
	if not S.ci then S.ci, S.pi = 1, 1 end
	local c = CASES[S.ci]
	if not c then finishAll() return end
	c.phases = c.phases or phasesOf(c)
	local ph = c.phases[S.pi]
	if not ph then row(c) toWorld() S.status('next case - keys') S.ci, S.pi = S.ci + 1, 1 return end
	if ph == 'wait' then S.pi = S.pi + 1 return end
	if ph == 'levelups' then
		if c.inLevel then
			if runLevelUp(c) then c.inLevel = false toWorld() S.status('world - keys') end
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

local function reloadReport()
	local sp = P(0)
	out(('RELOADED class %d levels %s skills %s'):format(sp.m_typeAI.m_Class, table.concat(levels(sp), '/'), skillsText(sp)))
	if SK_EXPECT then
		local got = ('class %d levels %s skills %s'):format(sp.m_typeAI.m_Class, table.concat(levels(sp), '/'), skillsText(sp))
		local c = { id = 'RL' }
		check(c, 'quick save reloaded with the same bard', got == SK_EXPECT, 'got "' .. got .. '", saved "' .. SK_EXPECT .. '"')
	end
	out(('summary (%s): %d pass, %d fail'):format(MODE, S.passes, S.fails))
	S.state = 'done'
	S.status('DONE ' .. S.passes .. ' pass ' .. S.fails .. ' fail')
end

local function tickWorld()
	-- SK_PASSIVE: no pause toggle, no dialog step (diagnosis of crashes at world entry)
	if SK_PASSIVE then
		S.worldTick = (S.worldTick or 0) + 1
		if S.worldTick >= SK_PASSIVE then finishAll() end
		return
	end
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
	if MODE == 'reload' then reloadReport() return end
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
		local pts = {}
		local okP, all = pcall(IEX_NativeHook_Points)
		for _, n in ipairs({ 'saBardSkillPoints', 'fullThieving' }) do
			local info = okP and type(all) == 'table' and all[n]
			local t = {}
			if type(info) == 'table' then for k, v in pairs(info) do if k ~= 'moment' then t[#t + 1] = k .. '=' .. tostring(v) end end end
			table.sort(t)
			pts[#pts + 1] = n .. ' {' .. table.concat(t, ' ') .. '}'
		end
		out(('mode %s; IEX %s; multiclass installed=%s sites=%s; HasFullThieving global %s; points: %s'):format(MODE,
			tostring(IEX_Version and IEX_Version() or '?'), tostring(i.installed), tostring(i.sites),
			type(rawget(_G, 'EEex_Actionbar_Hook_HasFullThieving')), table.concat(pts, ', ')))
		S.state = 'loadscreen'
		S.status('opening load screen - keys')
		startEngine:OnLoadGameButtonClick()
	elseif S.state == 'loadscreen' then
		for _, f in ipairs(gameSaves and gameSaves.files or {}) do
			local label = tostring(f.slotName or '') .. '|' .. tostring(f.fileName or '')
			local want = MODE == 'reload' and label:lower():find('quick', 1, true) or (MODE ~= 'reload' and label:find('SKTEST', 1, true))
			if want then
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
