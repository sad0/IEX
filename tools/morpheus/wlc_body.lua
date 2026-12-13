--[[
Warlock (S&A #491) at character creation under IEX career rules (tools/morpheus/run_wlc.sh). Our own code. New game
(BG2: the creation gives starting XP), half-elf (human for the lone Warlock), chaotic evil first, then:
  WLC_CASE 'FW': Fighter/Warlock, 'W': lone Warlock (Fighter + MO_WARLOCK kit), 'FT': Fighter/Thief control;
  on IEX's Race & Class screen when it is up (the mod's "Warlock" choice under Thief, patch 0007), else on the game's
  class list (the mod's own rows, MOWL.selectClass). The rest of creation with the engine's screens (the mod's
  invocation pages and the S&A feat steps through the menus' own Done chains), then in the world: the starting levels
  follow MAGE XP for the Warlock part, the creator agreed before acceptance, the record screen agrees, the rules are
  on the creature.
Output IEX/wl_out.txt, status IEX/wl_status.txt. Driven every frame by FSPROBE.menu (FS_Tick).
--]]
WLC = WLC or {}
local S = WLC
S.lines = S.lines or {}
S.passes, S.fails = S.passes or 0, S.fails or 0
S.phase = S.phase or 'start'
local CASE = WLC_CASE or 'FW'
local CONTROL = CASE == 'FT'
-- FWfiend: the Fighter/Warlock with the Fiend pact (the pair's kit on the screen)
local FIEND = CASE == 'FWfiend'
if FIEND then CASE = 'FW' end

local function W(name, text) if IEX_WriteFile then pcall(IEX_WriteFile, name, text) end end
function S.status(s) if IEX_Log then pcall(IEX_Log, '[WL] ' .. tostring(s)) end W('wl_status.txt', tostring(s) .. '\n') end
local function out(s) S.lines[#S.lines + 1] = s if IEX_Log then pcall(IEX_Log, '[WL] ' .. s) end W('wl_out.txt', table.concat(S.lines, '\n') .. '\n') end
local function check(label, ok, detail)
	if ok then S.passes = S.passes + 1 else S.fails = S.fails + 1 end
	out((ok and 'PASS ' or 'FAIL ') .. label .. (detail ~= nil and (' (' .. tostring(detail) .. ')') or ''))
end
local function try(f, ...) local ok, v = pcall(f, ...) if ok then return v end return 'ERR ' .. tostring(v) end
local function onStack(n) local ok, r = pcall(Infinity_IsMenuOnStack, n) return ok and r end
local function cc(m, ...) return createCharScreen[m](createCharScreen, ...) end
local function step() return try(function() return cc('GetCurrentStep') end) end
local function doneClickable() local ok, r = pcall(cc, 'IsDoneButtonClickable') return ok and r end
local MENUS = { 'CHARGEN', 'CHARGEN_GENDER', 'CHARGEN_PORTRAIT', 'IEXRC', 'IEXRCU', 'CHARGEN_ABILITIES',
	'CHARGEN_PROFICIENCIES', 'CHARGEN_SKILLS', 'CHARGEN_CHOOSE_SPELLS', 'CHARGEN_HATEDRACE', 'CHARGEN_NAME',
	'CHARGEN_CUSTOMSOUNDS', 'CHARACTER_COLOR', 'CHARGEN_RACE', 'CHARGEN_CLASS', 'CHARGEN_KIT', 'CHARGEN_ALIGNMENT', 'SAF_FEATS', 'CHARGEN_DIFFICULTY', 'CHARGEN_HIGH_LEVEL_ABILITIES' }
local function stack()
	local t = {}
	for _, n in ipairs(MENUS) do if onStack(n) then t[#t + 1] = n end end
	return table.concat(t, ' ')
end

local tables = {}
local function cell(res, col, row)
	tables[res] = tables[res] or EEex_Resource_Load2DA(res)
	return tables[res]:getAtLabels(tostring(col), row)
end
local function levelFor(row, xp)
	local level = 1
	for l = 2, 50 do
		local need = tonumber(cell('XPLEVEL', l, row))
		if not need or need < 0 or need > xp then break end
		level = l
	end
	return level
end

local function register() end
local function done()
	if SAF_LevelUp and SAF_LevelUp.done then return SAF_LevelUp.done() end
	return cc('OnDoneButtonClick')
end

local function rowFor(want)
	for i, b in ipairs(iexrcBase or {}) do
		if type(want) == 'string' and b.choice and b.choice.key == want then return i end
		if type(want) ~= 'string' and not b.choice and b.id == want then return i end
	end
end

local function pickOnScreen(race, rows)
	for i, r in ipairs(iexrcRaces or {}) do if r.id == race then iexrcRaceRow = i break end end
	IEXRC_RaceClick()
	for _, want in ipairs(rows) do
		local i = rowFor(want)
		if not i then out('no row for ' .. tostring(want)) return false end
		iexrcBaseRow = i
		IEXRC_BaseClick()
		out(('picked row %d (%s): "%s"'):format(i, tostring(want), tostring(IEXRC_BaseText(i))))
	end
	local kits = {}
	for i = 1, #(iexrcKits or {}) do
		local k = iexrcKits[i]
		local name = tostring(k.name or k.row or k.text or '')
		kits[#kits + 1] = name
		local want = (CASE == 'W' and (name == 'MO_WARLOCK' or name:find('Warlock', 1, true) or tostring(k.id) == tostring(WL_KITS and WL_KITS.name)))
			or (FIEND and name:find('Fiend', 1, true) and not S.kitPicked)
		if not k.header and (want or (CASE ~= 'W' and not FIEND and not S.kitPicked)) then iexrcKitRow = i pcall(IEXRC_KitClick) S.kitPicked = name if want then break end end
	end
	out('kits: ' .. table.concat(kits, ', ') .. '; picked ' .. tostring(S.kitPicked))
	-- chaotic evil first (a Warlock is chaotic or evil)
	for pass = 1, 2 do
		for i = #(iexrcAlign or {}), 1, -1 do
			iexrcAlignRow = i IEXRC_AlignClick()
			if IEXRC_CanApply() then break end
		end
		if IEXRC_CanApply() then break end
	end
	return IEXRC_CanApply()
end

local ccField
local function popDone(what)
	if not doneClickable() then
		return ('%s: done not clickable (proficiency slots %s, skill points %s, spells %s)'):format(what,
			tostring(ccField(0x774)), tostring(ccField(0x780)), tostring(chargen.extraSpells)) .. " panel " .. tostring(currentPanelID) .. " step " .. tostring(ccField(0x768))
	end
	-- only the menu of this step (Done may already have closed it: never pop CHARGEN itself)
	done()
	if S.curMenu and onStack(S.curMenu) then pcall(Infinity_PopMenu, S.curMenu) end
	return what .. ': done'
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
local function accept(d)
	S.accepted = true
	if SAF_Creation and SAF_Creation.accept then return SAF_Creation.accept(d) end
	return MOWL.acceptCharacter(d)
end
local function classRow()
	local ids = {}
	local hit
	for i, r in ipairs(chargen.class or {}) do
		ids[#ids + 1] = tostring(r.id) .. (r.moWarlock and ('w' .. tostring(r.partner)) or '')
		local ok = (CASE == 'FW' and r.moWarlock and r.partner == 2) or (CASE == 'W' and r.moWarlock and not r.partner and tonumber(r.id) == 2)
			or (CASE == 'FT' and not r.moWarlock and tonumber(r.id) == 9)
		if ok and not hit then hit = i end
	end
	out('class rows: ' .. table.concat(ids, ','))
	return hit
end
local CGSTEPS = {
	{ 'CHARGEN_DIFFICULTY', function() Infinity_PopMenu() accept(currentDifficulty or 3) return 'accept' end },
	{ 'SAF_FEATS', function()
		-- the feat chooser over the proficiency page: closed, the page's own Done chain follows
		pcall(Infinity_PopMenu, 'SAF_FEATS')
		return 'S&A feat chooser closed'
	end },
	{ 'CHARGEN_RACE', function()
		for i, r in ipairs(chargen.races or {}) do if tonumber(r.id) == 1 then currentChargenRace = i cc('OnRaceSelectButtonClick', r.id) end end
		return popDone('race human')
	end },
	{ 'CHARGEN_CLASS', function()
		local i = classRow()
		if not i then S.deadline = 0 return 'no class row for ' .. CASE end
		currentChargenClass = i
		local row = chargen.class[i]
		MOWL.selectClass(row, function() MOFS.selectClass(row) end)
		if not doneClickable() then return popDone('class') end
		MOWL.classDone() pcall(Infinity_PopMenu, 'CHARGEN_CLASS') pcall(MOFSG.finishClassSelection)
		return ('class %s (%s): done'):format(tostring(row.id), tostring(Infinity_FetchString(row.name)))
	end },
	{ 'CHARGEN_KIT', function()
		local names = {}
		for i, k in ipairs(chargen.kit or {}) do
			names[#names + 1] = tostring(Infinity_FetchString(MOWL.kitText(k, 'name')))
			if i == 1 then currentChargenKit = 1 MOWL.selectKit(k, function(id) return cc('OnKitSelectButtonClick', id) end) end
		end
		out('kit rows: ' .. table.concat(names, ', '))
		return popDone('kit')
	end },
	{ 'CHARGEN_ALIGNMENT', function()
		for i = #(chargen.alignment or {}), 1, -1 do
			currentChargenAlignment = i
			pcall(cc, 'OnAlignmentSelectButtonClick', chargen.alignment[i].id)
			if doneClickable() then break end
		end
		return popDone('alignment')
	end },
	{ 'CHARGEN_NAME', function() charNameEdit = 'Career Tester' return popDone('name') end },
	{ 'CHARGEN_HATEDRACE', function()
		local h = chargen.hatedRace and chargen.hatedRace[1]
		if h then cc('OnRacialEnemySelectButtonClick', h.id) end
		return popDone('hated race')
	end },
	{ 'CHARGEN_CUSTOMSOUNDS', function() return popDone('sounds') end },
	{ 'CHARACTER_COLOR', function() cc('OnDoneButtonClick') Infinity_PopMenu('CHARACTER_COLOR', 0, 0) return 'colors' end },
	{ 'CHARGEN_HIGH_LEVEL_ABILITIES', function()
		for _ = 1, 30 do
			if doneClickable() then break end
			for i, h in ipairs(chargen.HLAs or {}) do if not doneClickable() and h.canAdd then pcall(cc, 'OnHLAButtonClick', i, 1) end end
		end
		return popDone('HLA')
	end },
	{ 'CHARGEN_CHOOSE_SPELLS', function()
		if MOWL.choosing then
			local a = MOWL.choosing
			local page = a.page
			for i = 1, #(chargen.choose_spell or {}) do
				if (chargen.extraSpells or 0) <= 0 then break end
				local r = chargen.choose_spell[i]
				if r and not r.enabled and not r.known then MOWL.learn(i) end
			end
			MOWL.confirm()
			S.invocations = (S.invocations or 0) + 1
			return 'invocations page ' .. page
		end
		for i = 1, 30 do if doneClickable() then break end pcall(cc, 'OnLearnMageSpellButtonClick', i) end
		return popDone('spells')
	end },
	{ 'CHARGEN_PROFICIENCIES', function()
		if not S.creatorLevels then
			-- the creator: levels on the creation sprite before the character is accepted
			local c = IEX_Multiclass_Creation and IEX_Multiclass_Creation()
			local sp = c and c.sprite and EEex_GameObject_Get(c.sprite)
			if sp then
				S.creatorLevels = { sp.m_baseStats.m_level1, sp.m_baseStats.m_level2, sp.m_baseStats.m_xp }
				out(('creator (proficiency step): levels %d/%d, xp %d'):format(S.creatorLevels[1], S.creatorLevels[2], S.creatorLevels[3]))
			end
		end
		profs() skills() profs()
		local okH, hla = pcall(cc, 'IsHighLevelAbilitiesButtonClickable')
		if not doneClickable() and okH and hla and not S.hlaOpened then
			S.hlaOpened = true
			cc('OnHighLevelAbilitiesButtonClick')
			return 'HLA button'
		end
		if not doneClickable() then return popDone('proficiencies') end
		pcall(Infinity_PopMenu, 'CHARGEN_PROFICIENCIES')
		MOWL.proficiencies(function() MOFSPrayers.level(function() SAF_LevelUp.done() end) end)
		return 'proficiencies: done (MOWL.proficiencies chain)'
	end },
	{ 'CHARGEN_SKILLS', function() skills() return popDone('skills') end },
	{ 'CHARGEN_ABILITIES', function() pcall(cc, 'OnCheatyMcCheaterson') return popDone('abilities') end },
	{ 'CHARGEN_PORTRAIT', function() return popDone('portrait') end },
}
local function chargenRest()
	for _, m in ipairs(CGSTEPS) do
		if onStack(m[1]) then S.curMenu = m[1] return m[2]() end
	end
	if onStack('CHARGEN') then
		if cc('IsChargenComplete') then accept(-1) return 'accept' end
		if step() == 9 then
			MOWL.creationSkills(function() MOFSG.skills(function() cc('OnMenuButtonClick') end) end)
			return 'skills (MOWL.creationSkills chain)'
		end
		cc('OnMenuButtonClick')
		return 'menu (step ' .. tostring(step()) .. ')'
	end
	return nil
end

local function inWorld()
	local s = EEex_Sprite_GetInPortrait and EEex_Sprite_GetInPortrait(0)
	return s ~= nil and e:GetActiveEngine() == worldScreen
end

local function worldChecks()
	local s = EEex_Sprite_GetInPortrait(0)
	local b = s.m_baseStats
	local cls = s.m_typeAI.m_Class
	local kit = b.m_mageSpecialization
	local rules = {}
	for _, slot in ipairs({ 2, 4 }) do
		local g = IEX_Career_Get(s, slot)
		if g then rules[slot] = g end
	end
	local function txt(g) return g and ('xp ' .. tostring(g.xp) .. ' attacks ' .. tostring(g.attacks) .. ' aprLevel ' .. tostring(g.aprLevel)) or 'nil' end
	out(('world: case %s, class %d, kit 0x%x, levels %d/%d, xp %d, MOWL_PARTNER %d, slot 2 %s, slot 4 %s'):format(CASE, cls, kit,
		b.m_level1, b.m_level2, b.m_xp, EEex_Sprite_GetLocalInt(s, 'MOWL_PARTNER'), txt(rules[2]), txt(rules[4])))
	local wantRows, n
	if CASE == 'W' then
		check('class 2 with a Warlock kit', cls == 2 and MOWL.isWarlock(s), cls)
		check('rules: slot 2 MAGE XP, warrior attacks from the kit row (no attacks rule), first WSPATCK column (S&A 7.2)', rules[2] and rules[2].xp == 'MAGE' and rules[2].attacks == 'class' and rules[2].aprLevel == 1 and not rules[4], txt(rules[2]))
		wantRows, n = { 'MAGE' }, 1
	else
		check('class 9 (Fighter/Thief layout)', cls == 9, cls)
		if CASE == 'FW' then
			check('pair marked: MOWL_PARTNER 2', EEex_Sprite_GetLocalInt(s, 'MOWL_PARTNER') == 2)
			local row = FIEND and 'MO_WLFIEND' or 'MO_WARLOCK'
			check('rules: thief slot MAGE XP + ' .. row .. ' attacks + first WSPATCK column, none on the fighter slot', rules[4] and rules[4].xp == 'MAGE' and rules[4].attacks == row and rules[4].aprLevel == 1 and not rules[2], txt(rules[4]))
			check('pact: MOWL_FIEND ' .. (FIEND and 1 or 0) .. ', the class keeps its true kit', EEex_Sprite_GetLocalInt(s, 'MOWL_FIEND') == (FIEND and 1 or 0) and kit == 0x4000,
				('MOWL_FIEND %d, kit 0x%x'):format(EEex_Sprite_GetLocalInt(s, 'MOWL_FIEND'), kit))
			wantRows = { 'FIGHTER', 'MAGE' }
		else
			check('control: no rules', not rules[2] and not rules[4])
			wantRows = { 'FIGHTER', 'THIEF' }
		end
		n = 2
	end
	local share = math.floor(b.m_xp / n)
	local l = { b.m_level1, b.m_level2 }
	local want, got = {}, {}
	for i, row in ipairs(wantRows) do want[i] = levelFor(row, share) got[i] = l[i] end
	check(('starting levels for %d XP each: %s'):format(share, table.concat(want, '/')), table.concat(want, '/') == table.concat(got, '/'), table.concat(got, '/'))
	if not CONTROL then
		if CASE == 'W' then
			-- the same level on both rows at this XP: the next level's XP tells them apart (records check below)
			local lv = want[#want]
			local mine, other = tonumber(cell('XPLEVEL', lv + 1, 'MAGE')), tonumber(cell('XPLEVEL', lv + 1, 'FIGHTER'))
			check('the slot\'s own table would need other XP for the next level (the test tells them apart)', mine ~= other, ('MAGE %s, FIGHTER %s'):format(tostring(mine), tostring(other)))
		else
			local other = levelFor('THIEF', share)
			check('the slot\'s own table would give another level (the test tells them apart)', other ~= want[#want], 'slot table ' .. other)
		end
	end
	if S.creatorLevels then
		check('creator and world agree', S.creatorLevels[1] == b.m_level1 and S.creatorLevels[2] == b.m_level2,
			S.creatorLevels[1] .. '/' .. S.creatorLevels[2])
	end
	local text, t = IEX_Sprite_GetExperience(s)
	out('records: ' .. tostring(text):gsub('\n', ' | '):sub(1, 300))
	local part = n == 1 and (t and t.classlevel and t.classlevel.first) or (t and t.classlevel and t.classlevel.second)
	local wantNext = tonumber(cell('XPLEVEL', l[n] + 1, wantRows[n]))
	check('records: Warlock part next level XP from its row', part and part.nextLvlXp == wantNext,
		tostring(part and part.nextLvlXp) .. ' want ' .. tostring(wantNext))
	if not CONTROL then check('invocation pages at creation (the mod\'s chain ran)', (S.invocations or 0) > 0, S.invocations) end
end

local function finish()
	out(('summary (%s screen): %d pass, %d fail'):format(tostring(S.screen), S.passes, S.fails))
	S.phase = 'done'
	S.status('DONE ' .. S.passes .. ' pass ' .. S.fails .. ' fail')
end

local function act()
	local st, menus = step(), stack()
	S.n = (S.n or 0) + 1
	if menus ~= S.lastMenus or st ~= S.lastStep then out(('#%d step %s menus [%s]'):format(S.n, tostring(st), menus)) end
	S.lastMenus, S.lastStep = menus, st
	if S.stage == 'rest' then
		if S.accepted and inWorld() then S.stage = 'world' S.worldAt = Infinity_GetClockTicks() + 5000 return end
		local r = chargenRest()
		if r then out(r) end
		return
	end
	if S.stage == 'world' then
		if Infinity_GetClockTicks() >= S.worldAt then
			local ok, err = pcall(worldChecks)
			if not ok then check('world checks ran', false, err) end
			S.finishAt = Infinity_GetClockTicks() + 2000
			S.stage = 'end'
		end
		return
	end
	if S.stage == 'end' then return end
	if onStack('IEXRCU') or onStack('IEXRC') then
		if not S.applied then
			S.screen = 'iex'
			if CASE == 'FW' then check('Warlock choice (MOWL4) on the Race & Class screen', rowFor('MOWL4') ~= nil) end
			local ok, can = pcall(pickOnScreen, CASE == 'W' and 1 or 3, CASE == 'FW' and { 2, 'MOWL4' } or CASE == 'FT' and { 2, 4 } or { 2 })
			out('picked: ' .. tostring(ok) .. ' can apply ' .. tostring(can))
			S.applied = true
			return
		end
		if not S.applyDone then
			S.applyDone = true
			local ok, err = pcall(IEXRC_Apply)
			if not ok then out('apply error: ' .. tostring(err)) end
			S.stage = 'rest'
		end
		return
	end
	if onStack('CHARGEN_GENDER') then
		pcall(cc, 'OnGenderSelectButtonClick', 1) pcall(cc, 'OnDoneButtonClick') pcall(Infinity_PopMenu, 'CHARGEN_GENDER')
		return
	end
	if onStack('CHARGEN_PORTRAIT') then pcall(cc, 'OnDoneButtonClick') pcall(Infinity_PopMenu, 'CHARGEN_PORTRAIT') return end
	if onStack('CHARGEN_RACE') or onStack('CHARGEN_CLASS') then S.screen = 'vanilla' S.stage = 'rest' return end
	if onStack('CHARGEN') and type(st) == 'number' and st <= 3 then pcall(cc, 'OnMenuButtonClick') end
end

local function tick()
	if S.phase == 'done' then return end
	local now = Infinity_GetClockTicks()
	if S.phase == 'start' then
		if S.mainAt and now - S.mainAt > 6000 then
			register()
			S.phase = 'chargen'
			S.next = now + 3000
			S.deadline = now + 300000
			out(('create %s; IEX_Career_API %s, IEX_RaceClass_API %s'):format(CASE,
				tostring(IEX_Career_API), tostring(IEX_RaceClass_API)))
			S.status('new game')
			pcall(Infinity_PopMenu)
			pcall(function() startEngine:OnSoAButtonClick(true) end)
			local ok, err = pcall(function() startEngine:OnNewGameButtonClick() end)
			if not ok then out('OnNewGameButtonClick error: ' .. tostring(err)) end
		end
		return
	end
	if S.finishAt and now >= S.finishAt then finish() return end
	if now > (S.deadline or now + 1) then out('timeout, step ' .. tostring(step()) .. ' menus ' .. stack()) finish() return end
	if now < (S.next or 0) then return end
	S.next = now + 1000
	local ok, err = pcall(act)
	if not ok then out('act error: ' .. tostring(err)) end
end

function FS_Tick() pcall(tick) return false end
local function wrapGlobal(gname)
	local orig = _G[gname]
	if type(orig) ~= 'function' or S['g_' .. gname] then return end
	S['g_' .. gname] = true
	_G[gname] = function(...) pcall(tick) return orig(...) end
end
pcall(EEex_Menu_AddMainFileLoadedListener, function() pcall(function()
	pcall(EEex_Menu_LoadFile, 'FSPROBE')
	for _, g in ipairs({ 'rgString', 'getTitle', 'IEXRC_Title', 'raceOrGeneralHelp', 'getUiString', 'IEXRC_Help' }) do
		wrapGlobal(g)
	end
	S.mainAt = S.mainAt or Infinity_GetClockTicks()
	S.status('menus ready')
end) end)
pcall(EEex_GameState_AddInitializedListener, function()
	pcall(function() if not Infinity_IsMenuOnStack('FS_TICK') then Infinity_PushMenu('FS_TICK') end end)
end)
S.status('probe up')
