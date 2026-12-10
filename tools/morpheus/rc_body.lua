--[[
Race & Class choices (PR 22) + Skills and Abilities Favored Soul (#490, patches 0001 + 0003 + 0005): character
creation probe (tools/morpheus/run_linux.sh / run_wine.sh). Not shipped. RC_CASE (set by the runner, first line):
  a  human Favored Soul: class 3, MOFS.draft, favored weapon picker, prayers, enters the world as a Favored Soul
  b  half-elf Fighter + Favored Soul: class 8 with the draft
  c  half-elf Favored Soul + Sorcerer: IEX CLERIC_SORCERER with the draft
  d  human plain Cleric: no draft
  e  human Favored Soul, Done, then back to Race & Class and plain Cleric: draft cleared (onCancel)
Every case also checks m_pEngineCreateChar.m_nGameSprite == IEX_Multiclass_Creation().sprite on Abilities.
Output: IEX/fs_out.txt, status IEX/fs_status.txt ("SHOT <name>" asks the runner for a screenshot).
--]]
FS = FS or {}
local S = FS
local CASE = RC_CASE or 'a'
S.lines = S.lines or {}
S.passes, S.fails = S.passes or 0, S.fails or 0
S.phase = S.phase or 'start'

local function W(name, text) if IEX_WriteFile then pcall(IEX_WriteFile, name, text) end end
function S.status(s) if IEX_Log then pcall(IEX_Log, '[RC] ' .. tostring(s)) end W('fs_status.txt', tostring(s) .. '\n') end
local function out(s) S.lines[#S.lines + 1] = s if IEX_Log then pcall(IEX_Log, '[RC] ' .. s) end W('fs_out.txt', table.concat(S.lines, '\n') .. '\n') end
local function check(label, ok, detail)
	if ok then S.passes = S.passes + 1 else S.fails = S.fails + 1 end
	out((ok and 'PASS ' or 'FAIL ') .. '(' .. CASE .. ') ' .. label .. (detail ~= nil and (' (' .. tostring(detail) .. ')') or ''))
end
local function try(f, ...) local ok, v = pcall(f, ...) if ok then return v end return 'ERR ' .. tostring(v) end
local function onStack(n) local ok, r = pcall(Infinity_IsMenuOnStack, n) return ok and r end
local function cc(m, ...) return createCharScreen[m](createCharScreen, ...) end
local function step() return try(function() return cc('GetCurrentStep') end) end
local function doneClickable() local ok, r = pcall(cc, 'IsDoneButtonClickable') return ok and r end
local MENUS = { 'CHARGEN', 'CHARGEN_GENDER', 'CHARGEN_PORTRAIT', 'CHARGEN_RACE', 'IEXRC', 'IEXRCU', 'IEXRCL', 'CHARGEN_CLASS',
	'CHARGEN_KIT', 'CHARGEN_ALIGNMENT', 'CHARGEN_ABILITIES', 'CHARGEN_PROFICIENCIES', 'MOFS_GIFTS',
	'CHARGEN_CHOOSE_SPELLS', 'CHARGEN_MEMORIZE_PRIEST', 'CHARGEN_HATEDRACE', 'CHARGEN_NAME', 'CHARGEN_CUSTOMSOUNDS',
	'CHARACTER_COLOR', 'CHARGEN_DIFFICULTY' }
local function stack()
	local t = {}
	for _, n in ipairs(MENUS) do if onStack(n) then t[#t + 1] = n end end
	return table.concat(t, ' ')
end

local PLAN = {
	a = { race = 1, rows = { 'MOFS' }, class = 3, draft = true, world = true },
	b = { race = 3, rows = { 2, 'MOFS' }, class = 8, draft = true },
	c = { race = 3, rows = { 'MOFS', 19 }, name = 'CLERIC_SORCERER', draft = true },
	d = { race = 1, rows = { 3 }, class = 3, draft = false },
	e = { race = 1, rows = { 'MOFS' }, class = 3, draft = true, redo = { 3 } },
}
local P = PLAN[CASE]

local function creationSprite()
	local c = IEX_Multiclass_Creation and IEX_Multiclass_Creation()
	return c and c.sprite
end
local function engineSprite()
	return try(function() return EngineGlobals.g_pBaldurChitin.m_pEngineCreateChar.m_nGameSprite end)
end
local function draftText()
	local d = MOFS and MOFS.draft
	if not d then return 'nil' end
	return ('{id=%s cls=%s weapon=%s}'):format(tostring(d.id), tostring(d.cls), tostring(d.weapon))
end
local function className(id)
	for _, r in ipairs(chargen and chargen.class or {}) do
		if tonumber(r.id) == id then return tostring(try(Infinity_FetchString, r.name)) end
	end
	return '?'
end

local function rowFor(want)
	for i, b in ipairs(iexrcBase or {}) do
		if want == 'MOFS' and b.choice and b.choice.key == 'MOFS' then return i end
		if want ~= 'MOFS' and not b.choice and b.id == want then return i end
	end
end

-- Race & Class screen: race, classes, first alignment that fits, Done
local function pickOnScreen(rows)
	for i, r in ipairs(iexrcRaces or {}) do if r.id == P.race then iexrcRaceRow = i break end end
	IEXRC_RaceClick()
	for _, want in ipairs(rows) do
		local i = rowFor(want)
		if not i then out('no row for ' .. tostring(want)) return false end
		iexrcBaseRow = i
		local allowed = IEXRC_BaseAllowed(i)
		IEXRC_BaseClick()
		out(('picked row %d (%s): allowed %s, text "%s"'):format(i, tostring(want), tostring(allowed), IEXRC_BaseText(i)))
	end
	for i = 1, #(iexrcKits or {}) do
		local k = iexrcKits[i]
		if not k.header then iexrcKitRow = i pcall(IEXRC_KitClick) break end
	end
	for i = 1, #(iexrcAlign or {}) do
		iexrcAlignRow = i IEXRC_AlignClick()
		if IEXRC_CanApply() then break end
	end
	out('help: ' .. tostring(IEXRC_Help()):gsub('\n', ' | '):sub(1, 160))
	out('can apply ' .. tostring(IEXRC_CanApply()))
	return IEXRC_CanApply()
end

local function afterApply(label, wantDraft, wantClass, wantName)
	local sid = creationSprite()
	local s = sid and EEex_GameObject_Get(sid)
	local cls = s and s:getClass()
	out(('%s: step %s, menus [%s], class %s (%s), draft %s, engine sprite %s, IEX sprite %s'):format(label,
		tostring(step()), stack(), tostring(cls), className(cls), draftText(), tostring(engineSprite()), tostring(sid)))
	if wantClass then check(label .. ': class ID ' .. wantClass, cls == wantClass, cls) end
	if wantName then
		local row = IEX_Multiclass_Classes and nil
		local ids = try(function() return IDS_Lookup and nil end)
		local name = try(function()
			local t = EEex_Resource_LoadIDS and EEex_Resource_LoadIDS('CLASS')
			return t and t:getLine(cls) or nil
		end)
		check(label .. ': class ' .. wantName, tostring(name):upper() == wantName, tostring(cls) .. ' ' .. tostring(name))
	end
	local d = MOFS and MOFS.draft
	if wantDraft then
		check(label .. ': MOFS.draft set for this sprite and class', d ~= nil and d.id == sid and d.cls == cls, draftText())
	else
		check(label .. ': no MOFS.draft', d == nil, draftText())
	end
	check(label .. ': m_nGameSprite == IEX_Multiclass_Creation().sprite', engineSprite() == sid and sid ~= nil,
		tostring(engineSprite()) .. ' / ' .. tostring(sid))
end

local function finish()
	out(('summary: %d pass, %d fail'):format(S.passes, S.fails))
	S.phase = 'done'
	S.status('DONE ' .. S.passes .. ' pass ' .. S.fails .. ' fail')
end

-- Rest of creation (case a): abilities, Skills -> favored weapon, proficiencies, prayers, name... accept
local function profs()
	for _ = 1, 20 do
		if doneClickable() then break end
		for _, p in ipairs(chargen.proficiency or {}) do pcall(cc, 'OnProficiencyPlusMinusButtonClick', p.id, true) end
	end
end
local function popDone(what)
	if not doneClickable() then return what .. ': done not clickable' end
	Infinity_PopMenu()
	cc('OnDoneButtonClick')
	return what .. ': done'
end
local CG = {
	{ 'MOFS_GIFTS', function()
		if not S.shotGifts then S.shotGifts = true S.status('SHOT a3-favored-weapon') return 'gifts shot' end
		local rows = {}
		for i, r in ipairs(MOFSGifts or {}) do rows[#rows + 1] = i .. ':' .. tostring(r.label) end
		out('favored weapon rows: ' .. table.concat(rows, ', '))
		for i, r in ipairs(MOFSGifts or {}) do if r.key then MOFSGift = i break end end
		local ok = MOFSG.choose()
		out('MOFSG.choose ' .. tostring(ok) .. ', draft ' .. draftText())
		check('favored weapon picker opened and a weapon was chosen', ok and MOFS.draft and MOFS.draft.weapon ~= nil, draftText())
		return 'weapon chosen'
	end },
	{ 'CHARGEN_DIFFICULTY', function()
		Infinity_PopMenu()
		S.accepted = true
		MOFS.finishCreation()
		cc('AcceptCharacter', currentDifficulty or 3)
		return 'difficulty: accept'
	end },
	{ 'CHARGEN_NAME', function() charNameEdit = 'Soul Tester' return popDone('name') end },
	{ 'CHARGEN_HATEDRACE', function()
		local e = chargen.hatedRace and chargen.hatedRace[1]
		if e then cc('OnRacialEnemySelectButtonClick', e.id) end
		return popDone('hated race')
	end },
	{ 'CHARGEN_CUSTOMSOUNDS', function() return popDone('sounds') end },
	{ 'CHARACTER_COLOR', function() cc('OnDoneButtonClick') Infinity_PopMenu('CHARACTER_COLOR', 0, 0) return 'colors' end },
	{ 'CHARGEN_CHOOSE_SPELLS', function()
		if MOFSPrayers.active then
			if not S.shotPrayers then S.shotPrayers = true S.status('SHOT a4-prayers') return 'prayers shot' end
			for i = 1, 30 do
				if MOFSPrayers.ready() then break end
				pcall(cc, 'OnLearnMageSpellButtonClick', i)
			end
			local picks = {}
			for _, r in ipairs(chargen.choose_spell or {}) do if r.enabled and not r.known then picks[#picks + 1] = r.key end end
			out('prayers picked (tier ' .. tostring(chargen.currentSpellLevelChoice) .. '): ' .. table.concat(picks, ' '))
			S.prayers = (S.prayers or 0) + #picks
			local a = MOFSPrayers.active
			local c = EngineGlobals.g_pBaldurChitin.m_pEngineCreateChar
			out(('before done: page %s/%s count %s, extra %s, step %s, ready %s'):format(tostring(a.index), tostring(#a.pages),
				tostring(a.pages[a.index].count), tostring(c.m_nExtraSpells), tostring(c.m_nCurrentStep), tostring(MOFSPrayers.ready())))
			local ok, err = pcall(MOFSPrayers.done, function() cc('OnDoneButtonClick') end)
			a = MOFSPrayers.active
			out(('after done: ok %s %s, active %s, step %s, finishing %s, menus [%s]'):format(tostring(ok), tostring(err),
				tostring(a and a.index), tostring(c.m_nCurrentStep), tostring(MOFSPrayers.finishing), stack()))
			return 'prayers page done'
		end
		for i = 1, 12 do if doneClickable() then break end pcall(cc, 'OnLearnMageSpellButtonClick', i) end
		return popDone('spells')
	end },
	{ 'CHARGEN_MEMORIZE_PRIEST', function()
		if not S.memoLogged then
			S.memoLogged = true
			local sp = EEex_GameObject_Get(creationSprite())
			out(('memorize priest: draft %s, active %s, finishing %s, WIS %s, FS level %s'):format(draftText(),
				tostring(MOFSPrayers.active), tostring(MOFSPrayers.finishing), tostring(sp and sp:getStat(42)),
				tostring(sp and try(MOFS.level, sp))))
			if MOFS.draft and not MOFSPrayers.active then
				local ok, err = pcall(MOFSPrayers.creation)
				out('MOFSPrayers.creation(): ' .. tostring(ok) .. ' ' .. tostring(err) .. ', active ' .. tostring(MOFSPrayers.active))
				if MOFSPrayers.active then return 'prayers opened' end
			end
		end
		for i = 1, 12 do if doneClickable() then break end pcall(cc, 'OnMemorizePriestSpellButtonClick', i, 1) end
		return popDone('memorize priest')
	end },
	{ 'CHARGEN_PROFICIENCIES', function() profs() return popDone('proficiencies') end },
	{ 'CHARGEN_ABILITIES', function() pcall(cc, 'OnCheatyMcCheaterson') return popDone('abilities') end },
	{ 'CHARGEN_PORTRAIT', function() return popDone('portrait') end },
}
local function chargenRest()
	for _, m in ipairs(CG) do
		if onStack(m[1]) then return m[2]() end
	end
	if onStack('CHARGEN') then
		if cc('IsChargenComplete') then MOFS.finishCreation() S.accepted = true cc('AcceptCharacter', -1) return 'accept' end
		local st = step()
		-- Skills button: S&A opens the favored weapon picker first (MOFSG.skills wraps the menu action)
		if MOFS.draft and not MOFS.draft.weapon and not onStack('MOFS_GIFTS') and S.abilitiesDone and not S.skillsTried then
			S.skillsTried = true
			MOFSG.skills(function() cc('OnMenuButtonClick') end)
			return 'skills (MOFSG.skills), step ' .. tostring(st)
		end
		cc('OnMenuButtonClick')
		return 'menu (step ' .. tostring(st) .. ')'
	end
	return nil
end

local function inWorld()
	local s = EEex_Sprite_GetInPortrait and EEex_Sprite_GetInPortrait(0)
	if not s then return false end
	return e:GetActiveEngine() == worldScreen
end

local function worldChecks()
	local s = EEex_Sprite_GetInPortrait(0)
	local cls = s:getClass()
	out(('world: %s class %s, MOFS_ID %s, MOFS_WEAPON %s, isSoul %s, title %s'):format(tostring(s.m_sName.m_pchData:get()),
		tostring(cls), tostring(s:getLocalInt('MOFS_ID')), tostring(s:getLocalInt('MOFS_WEAPON')),
		tostring(MOFS.isSoul(s)), tostring(try(MOFS.classTitle, cls))))
	check('entered the world as class 3', cls == 3, cls)
	check('entered the world as a Favored Soul (MOFS_ID 1, isSoul)', s:getLocalInt('MOFS_ID') == 1 and MOFS.isSoul(s) == true)
	check('favored weapon stored (MOFS_WEAPON)', s:getLocalInt('MOFS_WEAPON') ~= 0, s:getLocalInt('MOFS_WEAPON'))
	local known = {}
	for tier = 1, 2 do
		local ok = pcall(function()
			EEex_Utility_IterateCPtrList(s.m_knownSpellsPriest:getReference(tier - 1), function(k)
				known[#known + 1] = k.m_knownSpellId:get()
			end)
		end)
	end
	out('known priest spells: ' .. table.concat(known, ' '))
	local learned = 0
	for _, res in ipairs(known) do if s:getLocalInt('MOFS_K_' .. res:upper()) ~= 0 then learned = learned + 1 end end
	check('prayers learned at creation (MOFS_K_*)' .. (S.shotPrayers and '' or ', no prayer page shown (WIS < 11?)'), learned > 0 or not S.shotPrayers, learned .. ' of ' .. #known .. ', picked ' .. tostring(S.prayers))
	local hlas = IEX_Sprite_GetSelectedHLAs and IEX_Sprite_GetSelectedHLAs(s)
	check('IEX_Sprite_GetSelectedHLAs works (level 1: no HLA)', type(hlas) == 'table', hlas and #hlas)
	local list = s.m_lstSelectedLevelUpAbilities
	check('m_lstSelectedLevelUpAbilities.m_nSize readable', list ~= nil and type(list.m_nSize) == 'number', list and list.m_nSize)
end

local function act()
	local st, menus = step(), stack()
	S.n = (S.n or 0) + 1
	if menus ~= S.lastMenus or st ~= S.lastStep then out(('#%d step %s menus [%s]'):format(S.n, tostring(st), menus)) end
	S.lastMenus, S.lastStep = menus, st
	if S.stage == 'rest' then
		if S.accepted and inWorld() then
			S.stage = 'world'
			S.worldAt = Infinity_GetClockTicks() + 5000
			return
		end
		if onStack('CHARGEN_ABILITIES') then S.abilitiesDone = true end
		local r = chargenRest()
		if r then out(r) end
		return
	end
	if S.stage == 'world' then
		if Infinity_GetClockTicks() >= S.worldAt then
			S.status('SHOT a5-world')
			local ok, err = pcall(worldChecks)
			if not ok then out('world checks error: ' .. tostring(err)) check('world checks ran', false, err) end
			S.finishAt = Infinity_GetClockTicks() + 3000
			S.stage = 'end'
		end
		return
	end
	if S.stage == 'end' then return end
	if (onStack('IEXRCU') or onStack('IEXRC') or onStack('IEXRCL')) then
		if not S.shotIex then
			S.shotIex = true
			local rows = {}
			for i, b in ipairs(iexrcBase or {}) do rows[#rows + 1] = i .. ':' .. (b.choice and ('[' .. b.choice.key .. ']') or tostring(b.id)) end
			out('class rows: ' .. table.concat(rows, ' '))
			check('Favored Soul row on the Race & Class screen (' .. (onStack('IEXRCU') and 'IEXRCU' or (onStack('IEXRCL') and 'IEXRCL' or 'IEXRC')) .. ')', rowFor('MOFS') ~= nil)
			S.status('SHOT ' .. CASE .. '1-race-class')
			return
		end
		if not S.applied then
			local ok, can = pcall(pickOnScreen, P.rows)
			if not ok then out('pick error: ' .. tostring(can)) end
			S.status('SHOT ' .. CASE .. '2-picked')
			S.applied = true
			S.applyAt = Infinity_GetClockTicks() + 2000
			return
		end
		if S.applied and not S.applyDone and Infinity_GetClockTicks() >= S.applyAt then
			S.applyDone = true
			local ok, err = pcall(IEXRC_Apply)
			if not ok then out('apply error: ' .. tostring(err)) end
			return
		end
		if S.redoPicked and not S.redoApplied then
			S.redoApplied = true
			local ok, err = pcall(IEXRC_Apply)
			if not ok then out('apply error: ' .. tostring(err)) end
			return
		end
		if S.reopening and not S.redoPicked then
			out('Race & Class opened again: draft ' .. draftText())
			check('reopening Race & Class for the same character cancels the draft (onCancel)', MOFS.draft == nil, draftText())
			local ok, can = pcall(pickOnScreen, P.redo)
			if not ok then out('pick error: ' .. tostring(can)) end
			S.redoPicked = true
			return
		end
		return
	end
	if S.applyDone and not S.checked and onStack('CHARGEN') and st == 8 then
		S.checked = true
		afterApply('after Done', P.draft, P.class, P.name)
		S.status('SHOT ' .. CASE .. '3-abilities')
		if P.redo then
			S.reopening = true
			-- the race step again: Back on the main creation screen until Race & Class opens
			S.backs = 0
		elseif P.world then
			S.stage = 'rest'
		else
			S.finishAt = Infinity_GetClockTicks() + 3000
		end
		return
	end
	if S.reopening and not S.redoPicked and onStack('CHARGEN') then
		S.backs = S.backs + 1
		if S.backs > 8 then out('could not reopen Race & Class') finish() return end
		if onStack('CHARGEN_ABILITIES') then Infinity_PopMenu('CHARGEN_ABILITIES') end
		if cc('IsMainBackButtonClickable') then pcall(cc, 'OnMainBackButtonClick') end
		out('back: step ' .. tostring(step()) .. ' menus [' .. stack() .. ']')
		if not onStack('IEXRC') and not onStack('IEXRCU') and not onStack('IEXRCL') and step() <= 3 then pcall(cc, 'OnMenuButtonClick') end
		return
	end
	if S.redoApplied and not S.redoChecked and onStack('CHARGEN') and st == 8 then
		S.redoChecked = true
		afterApply('after Back + plain Cleric', false, 3)
		S.status('SHOT e4-plain-cleric')
		S.finishAt = Infinity_GetClockTicks() + 3000
		return
	end
	if S.applyDone then
		if onStack('CHARGEN_ABILITIES') and not S.checked then Infinity_PopMenu('CHARGEN_ABILITIES') end
		return
	end
	if onStack('CHARGEN_GENDER') then
		pcall(cc, 'OnGenderSelectButtonClick', 1)
		pcall(cc, 'OnDoneButtonClick')
		pcall(Infinity_PopMenu, 'CHARGEN_GENDER')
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
			S.phase = 'chargen'
			S.next = now + 3000
			S.deadline = now + (P.world and 240000 or 120000)
			out(('case %s; IEX_RaceClass_API %s, multiclass %s, IEXRC_UIPP %s, MOFS %s, choices %s'):format(CASE,
				tostring(IEX_RaceClass_API), tostring(IEX_Features and IEX_Features.multiclass),
				tostring(IEXRC_UIPP and IEXRC_UIPP()), type(MOFS),
				tostring(IEX_MulticlassUI and IEX_MulticlassUI.choices and #IEX_MulticlassUI.choices)))
			S.status('new game')
			pcall(Infinity_PopMenu)
			local ok, err = pcall(function() startEngine:OnNewGameButtonClick() end)
			if not ok then out('OnNewGameButtonClick error: ' .. tostring(err)) end
		end
		return
	end
	if S.finishAt and now >= S.finishAt then finish() return end
	if now > (S.deadline or now + 1) then out('timeout, step ' .. tostring(step()) .. ' menus ' .. stack()) finish() return end
	if now < (S.next or 0) then return end
	S.next = now + 1200
	local ok, err = pcall(act)
	if not ok then out('act error: ' .. tostring(err)) end
end

local function wrapGlobal(gname)
	local orig = _G[gname]
	if type(orig) ~= 'function' or S['g_' .. gname] then return end
	S['g_' .. gname] = true
	_G[gname] = function(...) pcall(tick) return orig(...) end
end

function FS_Tick() pcall(tick) return false end
pcall(EEex_Menu_AddMainFileLoadedListener, function() pcall(function()
	pcall(EEex_Menu_LoadFile, 'FSPROBE')
	for _, g in ipairs({ 'rgString', 'getTitle', 'IEXRC_Title', 'raceOrGeneralHelp', 'getUiString', 'IEXRC_Help' }) do
		wrapGlobal(g)
	end
	S.mainAt = S.mainAt or Infinity_GetClockTicks()
	S.status('menus ready')
end) end)
-- in the world, FS_TICK's enabled check drives the probe every frame (FSPROBE.menu)
pcall(EEex_GameState_AddInitializedListener, function()
	pcall(function() if not Infinity_IsMenuOnStack('FS_TICK') then Infinity_PushMenu('FS_TICK') end end)
end)

S.status('probe up')
