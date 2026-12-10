--[[
Career rules at character creation (tools/careertest/run_linux.sh create, run_wine.sh create). Our own code. A choice
"Warlock (test)" on the thief row of IEX's Race & Class screen (IEX_RaceClass_AddChoice) sets the career of the thief
slot in its onConfirm: { xp = 'MAGE', thac0 = 'CLERIC', attacks = 'none', symbol = 'WARLOCK' }. New game, half-elf
Fighter + Warlock (class 9), the rest of creation with the engine's screens, then in the world: the levels the
creation gave for the starting XP follow MAGE XP for the warlock part (a Fighter/Thief would get THIEF's), the
record screen agrees, the rules are on the creature. CG_CONTROL = true: the plain Thief row (control).
Output IEX/career_out.txt, status IEX/career_status.txt. Driven every frame by FSPROBE.menu (FS_Tick).
--]]
CG = CG or {}
local S = CG
S.lines = S.lines or {}
S.passes, S.fails = S.passes or 0, S.fails or 0
S.phase = S.phase or 'start'
local CONTROL = CG_CONTROL == true
local WARLOCK = { xp = 'MAGE', thac0 = 'CLERIC', attacks = 'none', symbol = 'WARLOCK' }

local function W(name, text) if IEX_WriteFile then pcall(IEX_WriteFile, name, text) end end
function S.status(s) if IEX_Log then pcall(IEX_Log, '[CG] ' .. tostring(s)) end W('career_status.txt', tostring(s) .. '\n') end
local function out(s) S.lines[#S.lines + 1] = s if IEX_Log then pcall(IEX_Log, '[CG] ' .. s) end W('career_out.txt', table.concat(S.lines, '\n') .. '\n') end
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
	'CHARGEN_CUSTOMSOUNDS', 'CHARACTER_COLOR', 'CHARGEN_DIFFICULTY', 'CHARGEN_HIGH_LEVEL_ABILITIES' }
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

-- The choice (registered once the UI is loaded)
local function register()
	if S.registered or not IEX_RaceClass_AddChoice then return end
	S.registered = true
	IEX_RaceClass_AddChoice{
		key = 'CTWL', base = 4, name = 'Warlock (test)', desc = 'Career rules test class.',
		onConfirm = function(info)
			S.confirmed = info
			local ok, err = pcall(IEX_Career_Set, info.sprite, 4, WARLOCK)
			out(('onConfirm: sprite %s class %s (%s), IEX_Career_Set %s %s'):format(tostring(info.sprite), tostring(info.class),
				tostring(info.name), tostring(ok), tostring(err or '')))
		end,
		onCancel = function(info) pcall(IEX_Career_Clear, info.sprite, 4) end,
	}
end

local function rowFor(want)
	for i, b in ipairs(iexrcBase or {}) do
		if want == 'CTWL' and b.choice and b.choice.key == 'CTWL' then return i end
		if want ~= 'CTWL' and not b.choice and b.id == want then return i end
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
	for i = 1, #(iexrcKits or {}) do
		local k = iexrcKits[i]
		if not k.header then iexrcKitRow = i pcall(IEXRC_KitClick) break end
	end
	for i = 1, #(iexrcAlign or {}) do
		iexrcAlignRow = i IEXRC_AlignClick()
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
	cc('OnDoneButtonClick')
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
local CGSTEPS = {
	{ 'CHARGEN_DIFFICULTY', function() Infinity_PopMenu() S.accepted = true cc('AcceptCharacter', currentDifficulty or 3) return 'accept' end },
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
		return popDone('proficiencies')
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
		if cc('IsChargenComplete') then S.accepted = true cc('AcceptCharacter', -1) return 'accept' end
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
	local half = math.floor(b.m_xp / 2)
	local g = IEX_Career_Get(s, 4)
	out(('world: class %d, levels %d/%d, xp %d, career %s'):format(cls, b.m_level1, b.m_level2, b.m_xp,
		g and ('xp ' .. tostring(g.xp) .. ' attacks ' .. tostring(g.attacks)) or 'nil'))
	check('class 9 (Fighter/Thief slot)', cls == 9, cls)
	local wantF = levelFor('FIGHTER', half)
	local wantW = levelFor(CONTROL and 'THIEF' or 'MAGE', half)
	check(('starting levels: fighter %d, %s %d for %d XP each'):format(wantF, CONTROL and 'thief' or 'warlock (MAGE XP)', wantW, half),
		b.m_level1 == wantF and b.m_level2 == wantW, b.m_level1 .. '/' .. b.m_level2)
	if not CONTROL then
		check('the THIEF table would give another level (the test tells them apart)', levelFor('THIEF', half) ~= wantW,
			'thief ' .. levelFor('THIEF', half))
		check('rules on the creature after creation', g ~= nil and g.xp == 'MAGE' and g.attacks == 'none')
	else
		check('control: no rules', g == nil)
	end
	if S.creatorLevels then
		check('creator and world agree', S.creatorLevels[1] == b.m_level1 and S.creatorLevels[2] == b.m_level2,
			S.creatorLevels[1] .. '/' .. S.creatorLevels[2])
	end
	local _, t = IEX_Sprite_GetExperience(s)
	local second = t and t.classlevel and t.classlevel.second
	local want = tonumber(cell('XPLEVEL', b.m_level2 + 1, CONTROL and 'THIEF' or 'MAGE'))
	check('records: second part next level XP from its row', second and second.nextLvlXp == want,
		tostring(second and second.nextLvlXp) .. ' want ' .. tostring(want))
end

local function finish()
	out(('summary: %d pass, %d fail'):format(S.passes, S.fails))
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
			check('Warlock (test) row on the Race & Class screen', rowFor('CTWL') ~= nil)
			local ok, can = pcall(pickOnScreen, 3, { 2, CONTROL and 4 or 'CTWL' })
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
			out(('create%s; IEX_Career_API %s, IEX_RaceClass_API %s'):format(CONTROL and ' (control)' or '',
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
