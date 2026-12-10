--[[
Spell book page arrows probe (tools/spellpages/run_linux.sh; docs/SPELL_PAGES.md). Our own code. One game session on
the "SPAG" save (Chapter 1 Start), Player1 made a level 20 Cleric/Mage, then:
  SP_OPTION = 1: the wizard book opened, pages raised (IEX_SpellPages_SetMax mage 10, priest 8), IEXSP_Go +1 up to the
    last page and back to 1, a vanilla tab after the last page; the same in the priest book.
  SP_OPTION = 0: the wizard and priest books opened, no arrows (IEXSP_Shown false).
Output IEX/spag_out.txt (PASS / FAIL lines), status IEX/spag_status.txt; the runner presses ScrollLock while the status
ends with "- keys" and grabs the screen on "SHOT <name>". Never saves.
--]]
SP = SP or {}
local S = SP
S.lines = S.lines or {}
S.state = S.state or 'boot'
S.passes, S.fails = S.passes or 0, S.fails or 0

local function writeFile(name, text) if IEX_WriteFile then return IEX_WriteFile(name, text) end return false end
function S.status(s)
	S.lastStatus = s
	if IEX_Log then pcall(IEX_Log, '[SP] ' .. tostring(s)) end
	pcall(writeFile, 'spag_status.txt', tostring(s) .. '\n')
end
local function out(s) S.lines[#S.lines + 1] = s pcall(IEX_Log, '[SP] ' .. s) pcall(writeFile, 'spag_out.txt', table.concat(S.lines, '\n') .. '\n') end
local function check(label, ok, detail)
	if ok then S.passes = S.passes + 1 else S.fails = S.fails + 1 end
	out(('%s %s%s'):format(ok and 'PASS' or 'FAIL', label, detail and (' (' .. tostring(detail) .. ')') or ''))
end
local function P(i) return EEex_Sprite_GetInPortrait(i) end
local function shot(name) S.status('SHOT ' .. name .. ' - keys') end
local function onStack(m) local ok, r = pcall(Infinity_IsMenuOnStack, m) return ok and r end
local function shown(book) local ok, r = pcall(IEXSP_Shown, book) return ok and r, r end
local function lvl() return currentSpellLevel end
local function label(book) local ok, r = pcall(IEXSP_Label, book) return ok and r or ('error ' .. tostring(r)) end
local function info(book)
	local s1, s2 = shown(book)
	return ('level %s, shown %s, label "%s", virtual %s, max %s, maxMagePage %s, maxPriestPage %s, bookSpells %s, bottom %s/%s')
		:format(tostring(lvl()), tostring(s2), label(book), tostring(IEX_SpellPages and IEX_SpellPages.virtual[book]),
		tostring(IEX_SpellPages_GetMax and IEX_SpellPages_GetMax(book)), tostring(maxMagePage), tostring(maxPriestPage),
		tostring(bookSpells and #bookSpells), tostring(bottomSpells and #bottomSpells),
		tostring(bottomSpellsPlaceHolder and #bottomSpellsPlaceHolder))
end

local function becomesClericMage()
	local sp = P(0)
	for _, f in ipairs({ 'm_typeAI', 'm_liveTypeAI', 'm_startTypeAI' }) do
		pcall(function() sp[f].m_Class = 14 end)
	end
	local b = sp.m_baseStats
	b.m_level1, b.m_level2 = 20, 20
	pcall(EEex_GameObject_ApplyEffect, sp, { effectID = 0, durationType = 0, duration = 1, effectAmount = 0,
		sourceID = sp.m_id, sourceTarget = sp.m_id })
end
local function select0() pcall(Infinity_OnPortraitLClick, 1) pcall(Infinity_OnPortraitLClick, 0) end
local function open(book)
	local scr = book == 'mage' and mageScreen or priestScreen
	local ok, err = pcall(function() e:SelectEngine(scr) end)
	if not ok then out('SelectEngine ' .. book .. ': ' .. tostring(err)) end
end
local function toWorld() pcall(function() e:SelectEngine(worldScreen) end) end

local STEPS = {}
local function add(f) STEPS[#STEPS + 1] = f end
local function walk(book, top, menu)
	-- up from 1 to top, one tick per page, shots on the two last pages; then back down to 1
	for n = 2, top do
		add(function()
			pcall(IEXSP_Go, book, 1)
			return true
		end)
		add(function()
			-- one tick later: the stock code ran (refresh, filters) since the page change
			check(('%s: > to page %d'):format(book, n), lvl() == n, info(book))
			if n >= top - 1 then shot(('%s-%02d'):format(book, n)) end
			return true
		end)
	end
	add(function()
		check(('%s: > disabled on the last page'):format(book), not IEXSP_CanGo(book, 1), 'CanGo ' .. tostring(IEXSP_CanGo(book, 1)))
		return true
	end)
	add(function() return true end) -- one more tick on the last page
	add(function()
		check(('%s: still on page %d after another tick'):format(book, top), lvl() == top, info(book))
		return true
	end)
	for n = top - 1, 1, -1 do
		add(function() pcall(IEXSP_Go, book, -1) return true end)
		add(function()
			check(('%s: < to page %d'):format(book, n), lvl() == n, info(book))
			return true
		end)
	end
	add(function()
		check(('%s: < disabled on page 1'):format(book), not IEXSP_CanGo(book, -1), 'CanGo ' .. tostring(IEXSP_CanGo(book, -1)))
		for _ = 2, top do pcall(IEXSP_Go, book, 1) end
		return true
	end)
	add(function()
		check(('%s: back on page %d (several steps in one frame)'):format(book, top), lvl() == top, info(book))
		-- the vanilla tab 3 action (UI.MENU: setMageBookLevel(3) / setPriestBookLevel(3))
		local ok, err = pcall(_G[book == 'mage' and 'setMageBookLevel' or 'setPriestBookLevel'], 3)
		if not ok then out('tab 3 error: ' .. tostring(err)) end
		return true
	end)
	add(function()
		check(('%s: vanilla tab 3 after page %d'):format(book, top), lvl() == 3 and not IEX_SpellPages.virtual[book]
			and onStack(menu), info(book))
		shot(book .. '-tab3-after-last')
		return true
	end)
end

local MODE = SP_MODE or (SP_OPTION == 1 and 'pages' or 'off')
local HLA = { mage = { 'SPWI922', 'SPWI925' }, priest = { 'SPPR725', 'SPPR728' } }
local function resrefs(list)
	local t = {}
	for _, v in pairs(list or {}) do if type(v) == 'table' then t[#t + 1] = tostring(v.resref) end end
	table.sort(t)
	return table.concat(t, ',')
end
local function has(list, res)
	for _, v in pairs(list or {}) do if type(v) == 'table' and tostring(v.resref):upper() == res then return true end end
	return false
end
local function pageList(book, n)
	local c = characters and id and characters[id]
	local key = book == 'mage' and 'mageSpells' or 'priestSpells'
	return c and c[key] and c[key][n] or nil
end
-- the list shown: the wizard book's table is bookSpells, the priest book's characters[id].priestSpells[level]
local function listOf(book) if book == 'mage' then return bookSpells end return pageList('priest', lvl()) end
local function hlaInfo(book)
	return ('page %s: book [%s] memorized [%s] slots %s; %s'):format(tostring(lvl()), resrefs(listOf(book)),
		resrefs(bottomSpells), tostring(bottomSpellsPlaceHolder and #bottomSpellsPlaceHolder), info(book))
end
local function allIn(list, book) for _, r in ipairs(HLA[book]) do if not has(list, r) then return false, r end end return true end
local function noneIn(list, book) for _, r in ipairs(HLA[book]) do if has(list, r) then return false, r end end return true end
local function setTab(book, n) return pcall(_G[book == 'mage' and 'setMageBookLevel' or 'setPriestBookLevel'], n) end
-- stock level tabs (y 110, 54x54) whose enabled function returns true now
local function tabsVisible(book)
	local menu = EEex_Menu_Find(book == 'mage' and 'MAGE' or 'PRIEST')
	local n, total = 0, 0
	IEX_MenuEachItem(menu, function(item)
		local a = item.area
		if a and a.y == 110 and a.w == 54 and a.h == 54 then
			total = total + 1
			local f = EEex_Menu_GetItemFunction(item.reference_enabled)
			local ok, r = pcall(f)
			if ok and r then n = n + 1 end
		end
	end)
	return n, total
end
local function tabsInfo(book) local n, t = tabsVisible(book) return ('%d of %d tabs visible'):format(n, t) end
local function dumpEntry(book, n)
	for _, v in pairs(pageList(book, n) or {}) do
		if type(v) == 'table' then
			local f = {}
			for k, x in pairs(v) do f[#f + 1] = tostring(k) .. '=' .. tostring(x) end
			table.sort(f)
			out(('%s entry on page %d: %s'):format(book, n, table.concat(f, ' ')))
			return
		end
	end
	out(('%s page %d: no entry'):format(book, n))
end
local function memorize(book, top)
	local scr = book == 'mage' and mageScreen or priestScreen
	local done = {}
	for _, n in ipairs({ top, top - 1 }) do
		for _, v in pairs(pageList(book, n) or {}) do
			local r = type(v) == 'table' and tostring(v.resref):upper()
			for _, want in ipairs(HLA[book]) do
				if r == want and not done[r] then
					local ok, err = pcall(function() scr:MemorizeSpell(v.level, v.index) end)
					done[r] = true
					out(('memorize %s (level %s index %s): %s'):format(r, tostring(v.level), tostring(v.index), ok and 'ok' or tostring(err)))
				end
			end
		end
	end
end

if MODE == 'hla' then
	add(function() becomesClericMage() select0() return true end)
	add(function()
		local sp = P(0)
		for _, r in ipairs({ HLA.mage[1], HLA.priest[1] }) do
			pcall(EEex_GameObject_ApplyEffect, sp, { effectID = 147, durationType = 1, res = r, sourceID = sp.m_id, sourceTarget = sp.m_id })
		end
		for _, r in ipairs({ HLA.mage[2], HLA.priest[2] }) do
			pcall(EEex_Action_QueueResponseStringOnAIBase, ('AddSpecialAbility("%s")'):format(r), sp)
		end
		-- spell slots: setting the levels does not recompute them (Memorized 0/0): 2 level 9 wizard and 2 level 7
		-- priest slots written into the sprite's memorization levels (CGameSprite m_memorizedSpellsLevelMage[8] /
		-- m_memorizedSpellsLevelPriest[6] -> CCreatureFileMemorizedSpellLevel m_baseCount / m_count)
		for _, t in ipairs({ { 'm_memorizedSpellsLevelMage', 8 }, { 'm_memorizedSpellsLevelPriest', 6 } }) do
			local ok, err = pcall(function()
				local lv = sp[t[1]]:get(t[2])
				lv.m_baseCount = 2 lv.m_count = 2
				return lv.m_spellLevel
			end)
			out(('slots %s[%d]: %s %s'):format(t[1], t[2], tostring(ok), tostring(err)))
			for _, d in ipairs({ 'm_derivedStats', 'm_tempStats' }) do
				local ok2, err2 = pcall(function()
					local lv = sp[d][t[1]]:get(t[2])
					lv.m_baseCount = 2 lv.m_count = 2
				end)
				out(('slots %s.%s[%d]: %s %s'):format(d, t[1], t[2], tostring(ok2), tostring(err2)))
			end
		end
		out('learned: op147 ' .. HLA.mage[1] .. ' ' .. HLA.priest[1] .. ', AddSpecialAbility ' .. HLA.mage[2] .. ' ' .. HLA.priest[2])
		return true
	end)
	add(function() return true end)
	add(function() open('mage') return true end)
	add(function()
		check('mage book open', onStack('MAGE'), info('mage'))
		dumpEntry('mage', 10) dumpEntry('mage', 9)
		check('mage HLAs on page 10 (characters[id].mageSpells[10])', allIn(pageList('mage', 10), 'mage'), resrefs(pageList('mage', 10)))
		check('mage HLAs no longer on page 9', noneIn(pageList('mage', 9), 'mage'), resrefs(pageList('mage', 9)))
		check('mage book has 10 pages without SetMax', IEX_SpellPages_GetMax('mage') == 10, IEX_SpellPages_Status())
		memorize('mage', 10)
		return true
	end)
	add(function() return true end)
	add(function() toWorld() return true end)
	add(function() open('priest') return true end)
	add(function()
		check('priest book open', onStack('PRIEST'), info('priest'))
		dumpEntry('priest', 8)
		check('priest HLAs on page 8', allIn(pageList('priest', 8), 'priest'), resrefs(pageList('priest', 8)))
		check('priest HLAs no longer on page 7', noneIn(pageList('priest', 7), 'priest'), resrefs(pageList('priest', 7)))
		check('priest book has 8 pages without SetMax', IEX_SpellPages_GetMax('priest') == 8, IEX_SpellPages_Status())
		memorize('priest', 8)
		return true
	end)
	add(function() return true end)
	add(function() toWorld() return true end)
	add(function() pcall(EEex_Action_QueueResponseStringOnAIBase, 'SaveGame(9)', P(0)) out('SaveGame(9) queued') return true end)
	for _ = 1, 6 do add(function() return true end) end
	-- the screenshots
	for _, bk in ipairs({ { 'mage', 9, 10, 'MAGE' }, { 'priest', 7, 8, 'PRIEST' } }) do
		local book, last, hp, menu = bk[1], bk[2], bk[3], bk[4]
		add(function() open(book) return true end)
		add(function() setTab(book, last) return true end)
		add(function()
			check(('%s page %d: HLAs gone from the list and the memorized row'):format(book, last),
				lvl() == last and noneIn(listOf(book), book) and noneIn(bottomSpells, book), hlaInfo(book))
			shot(('hla-%s-%02d'):format(book, last))
			return true
		end)
		add(function() pcall(IEXSP_Go, book, 1) return true end)
		add(function()
			local inBook = allIn(listOf(book), book)
			local mem = false
			for _, r in ipairs(HLA[book]) do if has(bottomSpells, r) then mem = true end end
			check(('%s page %d: HLAs listed'):format(book, hp), lvl() == hp and inBook, hlaInfo(book))
			check(('%s page %d: memorized HLA copies in the bottom row'):format(book, hp), mem, hlaInfo(book))
			shot(('hla-%s-%02d'):format(book, hp))
			return true
		end)
		add(function() return true end)
		add(function()
			check(('%s page %d: still there after another tick'):format(book, hp), lvl() == hp and allIn(listOf(book), book), hlaInfo(book))
			setTab(book, 2)
			return true
		end)
		add(function()
			check(('%s: vanilla tab 2 after page %d'):format(book, hp), lvl() == 2 and not IEX_SpellPages.virtual[book] and onStack(menu), hlaInfo(book))
			shot(('hla-%s-tab2'):format(book))
			return true
		end)
		add(function() toWorld() return true end)
	end
elseif MODE == 'label' then
	-- the HLA PAGES save, option on: no stock tab, "Spell level n" label between the arrows
	for _, bk in ipairs({ { 'mage', { 1, 9, 10 }, 'MAGE' }, { 'priest', { 1, 7, 8 }, 'PRIEST' } }) do
		local book, pages, menu = bk[1], bk[2], bk[3]
		add(function() open(book) return true end)
		add(function() setTab(book, 1) return true end)
		for i, n in ipairs(pages) do
			if i > 1 then
				add(function() for _ = (lvl() or 1), n - 1 do pcall(IEXSP_Go, book, 1) end return true end)
			end
			add(function()
				local nv, nt = tabsVisible(book)
				check(('%s page %d: label'):format(book, n), lvl() == n and label(book) == ('Spell level %d'):format(n), info(book))
				check(('%s page %d: stock tabs hidden'):format(book, n), nv == 0 and nt >= 7, tabsInfo(book))
				check(('%s page %d: arrows'):format(book, n), shown(book) and IEXSP_CanGo(book, -1) == (n > 1)
					and IEXSP_CanGo(book, 1) == (n < IEX_SpellPages_GetMax(book)), 'max ' .. tostring(IEX_SpellPages_GetMax(book)))
				if n > (book == 'mage' and 9 or 7) then
					check(('%s page %d: HLAs listed'):format(book, n), allIn(listOf(book), book), hlaInfo(book))
				end
				shot(('label-%s-%02d'):format(book, n))
				return true
			end)
		end
		add(function() toWorld() return true end)
	end
elseif MODE == 'hlaoff' then
	for _, bk in ipairs({ { 'mage', 9, 'MAGE' }, { 'priest', 7, 'PRIEST' } }) do
		local book, last, menu = bk[1], bk[2], bk[3]
		add(function() open(book) return true end)
		add(function() setTab(book, last) return true end)
		add(function()
			check(('option off: %s book open, no arrows'):format(book), onStack(menu) and not shown(book), hlaInfo(book))
			local mem = false
			for _, r in ipairs(HLA[book]) do if has(bottomSpells, r) then mem = true end end
			check(('option off: %s HLAs back on page %d, memorized copies there'):format(book, last),
				lvl() == last and allIn(listOf(book), book) and mem, hlaInfo(book))
			check(('option off: %s book has %d pages'):format(book, last), IEX_SpellPages_GetMax(book) == last, IEX_SpellPages_Status())
			local nv, nt = tabsVisible(book)
			check(('option off: %s stock tabs shown'):format(book), nt == last and nv == last, tabsInfo(book))
			shot(('hlaoff-%s-%02d'):format(book, last))
			return true
		end)
		add(function() toWorld() return true end)
	end
elseif MODE == 'pages' then

	add(function() becomesClericMage() select0() return true end)
	add(function() out('status before open: ' .. tostring(IEX_SpellPages_Status and IEX_SpellPages_Status())) open('mage') return true end)
	add(function()
		check('mage book open', onStack('MAGE'), info('mage'))
		local s = shown('mage')
		check('mage: arrows shown (option on)', s, info('mage'))
		shot('mage-01-open')
		return true
	end)
	add(function()
		IEX_SpellPages_SetMax('mage', 10) IEX_SpellPages_SetMax('priest', 8)
		out('status after SetMax: ' .. IEX_SpellPages_Status())
		check('GetMax mage 10 / priest 8', IEX_SpellPages_GetMax('mage') == 10 and IEX_SpellPages_GetMax('priest') == 8,
			IEX_SpellPages_Status())
		return true
	end)
	walk('mage', 10, 'MAGE')
	add(function() toWorld() return true end)
	add(function() open('priest') return true end)
	add(function()
		check('priest book open', onStack('PRIEST'), info('priest'))
		check('priest: arrows shown', shown('priest'), info('priest'))
		shot('priest-01-open')
		return true
	end)
	walk('priest', 8, 'PRIEST')
	add(function() toWorld() return true end)
elseif MODE == 'off' then
	add(function() becomesClericMage() select0() return true end)
	add(function() out('status: ' .. tostring(IEX_SpellPages_Status and IEX_SpellPages_Status())) open('mage') return true end)
	add(function()
		check('mage book open', onStack('MAGE'), info('mage'))
		check('option off: no arrows in the mage book', not shown('mage'), info('mage'))
		shot('off-mage')
		return true
	end)
	add(function() toWorld() return true end)
	add(function() open('priest') return true end)
	add(function()
		check('priest book open', onStack('PRIEST'), info('priest'))
		check('option off: no arrows in the priest book', not shown('priest'), info('priest'))
		shot('off-priest')
		return true
	end)
	add(function() toWorld() return true end)
end

local function tick()
	S.si = S.si or 1
	local step = STEPS[S.si]
	if not step then
		out(('summary: %d pass, %d fail'):format(S.passes, S.fails))
		S.state = 'done'
		S.status('DONE ' .. S.passes .. ' pass ' .. S.fails .. ' fail')
		return
	end
	S.lastStatus = nil
	local ok, r = pcall(step)
	if not ok then check('step ' .. S.si, false, r) end
	S.si = S.si + 1
	if not tostring(S.lastStatus or ''):find('SHOT', 1, true) then S.status('step ' .. S.si .. ' - keys') end
end

local function inWorld()
	local ok, r = pcall(function() return P(0) ~= nil and e:GetActiveEngine() == worldScreen end)
	return ok and r
end

local function onKey()
	if S.state == 'done' then return end
	if S.state == 'boot' then
		out(('IEX %s; spell pages module %s; option %s'):format(tostring(IEX_Version and IEX_Version() or '?'),
			tostring(IEX_SpellPages ~= nil), tostring(SP_OPTION)))
		S.state = 'loadscreen'
		S.status('opening load screen - keys')
		startEngine:OnLoadGameButtonClick()
	elseif S.state == 'loadscreen' then
		for _, f in ipairs(gameSaves and gameSaves.files or {}) do
			if (tostring(f.slotName or '') .. '|' .. tostring(f.fileName or '')):find(SP_SAVEKEY or 'SPAG', 1, true) then
				S.state = 'loading'
				S.status('loading - keys')
				loadScreen:LoadGame(f.fileName)
				return
			end
		end
		S.status('save not found')
	elseif S.state == 'loading' and inWorld() then
		S.state = 'world'
		S.status('world - keys')
	elseif S.state == 'world' then
		pcall(function() if worldScreen:CheckIfPaused() then worldScreen:TogglePauseGame(true) end end)
		pcall(function()
			local choices = worldPlayerDialogChoices
			if choices and #choices > 0 and choices[1].marker then worldScreen:OnDialogReplyClick(choices[1].marker)
			elseif Infinity_IsMenuOnStack('WORLD_DIALOG') then worldScreen:StepDialog() end
		end)
		S.worldTick = (S.worldTick or 0) + 1
		if S.worldTick < 4 then return end
		S.state = 'steps'
	end
	if S.state == 'steps' then
		local ok, err = pcall(tick)
		if not ok then out('tick error: ' .. tostring(err)) end
	end
end

pcall(EEex_Key_AddPressedListener, function(key)
	if key ~= EEex_Key_GetFromName('ScrollLock') then return end
	local ok, err = pcall(onKey)
	if not ok then out('key step error: ' .. tostring(err)) end
end)
pcall(EEex_Menu_AddMainFileLoadedListener, function() S.status('main file loaded - keys') end)
S.status('probe loaded')
