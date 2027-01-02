--[[
Extra Spell Levels probe (tools/spelllevels/run_linux.sh; docs/SPELL_LEVELS.md). Our own code. One game session:
  SP_MODE = 'save' (option on, "SPAG" save): Player1 gets priest level 8 (SPPR701 known, 2/2 slots, 2 memorized, one
    of them cast) and wizard level 10 (SPWI901 known, 1/1 slot, memorized) through the IEX_SpellLevels_* API; MERLIN is
    created (stock CRE with an innate record at level 6: guarded); quick save (SaveGame(9)).
  SP_MODE = 'load' (option on, that quick save): Player1's extra levels are back, exactly; quick save again.
  SP_MODE = 'uibook' (run_ui.sh, the 'book' run's quick save): the same through LeUI / Infinity UI++ page buttons.
  SP_MODE = 'learn' / 'learnload' (option on, SP_OVERRIDE = test SPLs XLPR05 / XLPR08 / XLPR10 / XLWI10 / XLWI11 /
    XLWI12 + IEXSPLVL.2DA priest 10 / wizard 11): opcode 147 and AddSpecialAbility with SPLs above the engine's levels
    land in the IEX storage, XLWI12 (past the maximum) is refused, XLPR05 stays with the engine; then the quick save is
    loaded back ('learnload').
  SP_MODE = 'classlv' (option on, SP_OVERRIDE = class/ovr: priest 8 SPLs SPPR801-805 + XLPRLS8 (IEXSPLST), wizard 10
    XW10A-D / XW10X, SPLSRCKN column 10, SPLSHMKN / MXSPLPRS / MXSPLDRU column 8, HIDESPL SPPR804): real level-ups
    through the record screen: cleric 16->17 and druid 16->17 learn their priest 8 spells; sorcerer 19->20 (no wizard
    10 spell: no screen), 20->21 (1 spell for 2 picks: one pick), 21->22 (3 new spells for 2 picks); shaman 17->18,
    18->19 (priest 8 picks).
  SP_MODE = 'epic' / 'epicsorc' / 'epiccler' / 'epicshm' (option 0, SP_OVERRIDE = the HLA choice 1c install files): Player2 made a
    level 17 mage / sorcerer / cleric / shaman levels up and picks the "Epic Spell Slot" HLA (2-5 times): one stored slot each
    on wizard 10 / priest 8; 'epicload' (seed = the 'epic' quick save): the slots are back.
  SP_MODE = 'plain' (option 0 or 1, "SPAG" save): nothing changed, quick save (the runner compares the party CREs).
Output IEX/spag_out.txt (PASS / FAIL lines), status IEX/spag_status.txt (same protocol as tools/spellpages).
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
local function st()
	local ok, t = pcall(IEX_SpellLevels)
	if not ok or type(t) ~= 'table' then return {} end
	return t
end
local function stText()
	local t = st()
	return ('installed %s, why %s, creatures %s, loaded %s, saved %s, guarded %s, freed %s, refused %s, sites %s'):format(
		tostring(t.installed), tostring(t.why), tostring(t.creatures), tostring(t.loaded), tostring(t.saved),
		tostring(t.guarded), tostring(t.freed), tostring(t.appendRefused), tostring(t.sites))
end
-- canonical text of IEX_SpellLevels_Get
local function dump(sprite)
	local ok, g = pcall(IEX_SpellLevels_Get, sprite)
	if not ok then return 'error ' .. tostring(g) end
	if g == nil then return 'nil' end
	local parts = {}
	for _, book in ipairs({ 'priest', 'mage', 'innate' }) do
		local b = g[book]
		if b then
			local lv = {}
			for n in pairs(b) do lv[#lv + 1] = n end
			table.sort(lv)
			for _, n in ipairs(lv) do
				local e = b[n]
				local mem = {}
				for _, m in ipairs(e.memorized or {}) do mem[#mem + 1] = m.resref .. '#' .. m.flags end
				parts[#parts + 1] = ('%s%d k[%s] s%s/%s m[%s]'):format(book, n, table.concat(e.known or {}, ','),
					tostring(e.base), tostring(e.count), table.concat(mem, ','))
			end
		end
	end
	return table.concat(parts, '; ')
end
local EXPECTED = 'priest8 k[SPPR701] s2/2 m[SPPR701#1,SPPR701#0]; mage10 k[SPWI901] s1/1 m[SPWI901#1]'

local STEPS = {}
local function add(f) STEPS[#STEPS + 1] = f end
local function wait(n) for _ = 1, n do add(function() return true end) end end
local function save()
	add(function() pcall(EEex_Action_QueueResponseStringOnAIBase, 'SaveGame(9)', P(0)) out('SaveGame(9) queued') return true end)
	wait(8)
end
local MODE = SP_MODE or 'plain'

if MODE == 'save' then
	add(function()
		out('status: ' .. stText())
		check('option on: installed', st().installed == true, stText())
		check('Player1 has no extra level yet', dump(P(0)) == 'nil', dump(P(0)))
		local sp = P(0)
		local r = {
			IEX_SpellLevels_AddKnown(sp, 'priest', 8, 'sppr701'),
			IEX_SpellLevels_SetSlots(sp, 'priest', 8, 2),
			IEX_SpellLevels_Memorize(sp, 'priest', 8, 'SPPR701'),
			IEX_SpellLevels_Memorize(sp, 'priest', 8, 'SPPR701', 0),
			IEX_SpellLevels_AddKnown(sp, 'mage', 10, 'SPWI901'),
			IEX_SpellLevels_SetSlots(sp, 'mage', 10, 1, 1),
			IEX_SpellLevels_Memorize(sp, 'mage', 10, 'SPWI901'),
		}
		local allTrue = true
		for i = 1, 7 do if r[i] ~= true then allTrue = false end end
		check('API calls', allTrue)
		check('AddKnown twice refused', IEX_SpellLevels_AddKnown(sp, 'priest', 8, 'SPPR701') == false)
		local okLow = pcall(IEX_SpellLevels_AddKnown, sp, 'priest', 7, 'SPPR701')
		check('level 7 priest refused (engine level)', not okLow)
		check('Get after the calls', dump(sp) == EXPECTED, dump(sp))
		pcall(EEex_Action_QueueResponseStringOnAIBase, 'CreateCreatureObject("MERLIN",Myself,0,0,0)', sp)
		return true
	end)
	wait(6)
	add(function()
		local t = st()
		check('MERLIN loaded: its innate level 6 record taken out (guarded)', (t.guarded or 0) >= 1 and (t.loaded or 0) >= 1, stText())
		return true
	end)
	save()
	add(function()
		check('quick save wrote the extra records', (st().saved or 0) >= 1, stText())
		check('Player1 unchanged after the save', dump(P(0)) == EXPECTED, dump(P(0)))
		return true
	end)
elseif MODE == 'load' then
	add(function()
		out('status: ' .. stText())
		check('loaded save: extras of Player1 back', dump(P(0)) == EXPECTED, dump(P(0)))
		check('loaded counter', (st().loaded or 0) >= 1, stText())
		local okb, entry = pcall(function() return characters and characters[P(0).m_id] end)
		out('engine Lua book entry present: ' .. tostring(okb and entry ~= nil))
		return true
	end)
	save()
	add(function() check('second save wrote the extra records', (st().saved or 0) >= 1, stText()) return true end)
elseif MODE == 'book' then
	-- options Extra Spell Levels + Spell Book Arrows on, the 'save' run's quick save: the stored levels in the books
	local function open(bk) pcall(function() e:SelectEngine(bk == 'mage' and mageScreen or priestScreen) end) end
	local function toWorld() pcall(function() e:SelectEngine(worldScreen) end) end
	local function lvl() return currentSpellLevel end
	local function page(bk, n) local c = characters and id and characters[id] return c and c[bk .. 'Spells'] and c[bk .. 'Spells'][n] end
	local function details(bk, n) local c = characters and id and characters[id] return c and c[bk .. 'Details'] and c[bk .. 'Details'][n] end
	local function entries(list)
		local t = {}
		for _, v in pairs(list or {}) do
			if type(v) == 'table' then t[#t + 1] = ('%s lvl %s idx %s mem %s cast %s name %s icon %s'):format(tostring(v.resref),
				tostring(v.level), tostring(v.index), tostring(v.memorizedCount), tostring(v.castableCount), tostring(v.name), tostring(v.icon)) end
		end
		return table.concat(t, ' | ')
	end
	local function bottom()
		local t = {}
		for _, v in ipairs(bottomSpells or {}) do t[#t + 1] = tostring(v.resref) .. '/' .. tostring(v.memorizedIndex) .. '/c' .. tostring(v.castable) end
		return table.concat(t, ',')
	end
	local function shot(name) S.status('SHOT ' .. name .. ' - keys') end
	add(function()
		local sp = P(0)
		for _, f in ipairs({ 'm_typeAI', 'm_liveTypeAI', 'm_startTypeAI' }) do pcall(function() sp[f].m_Class = 14 end) end
		sp.m_baseStats.m_level1, sp.m_baseStats.m_level2 = 20, 20
		pcall(Infinity_OnPortraitLClick, 0)
		check('stored levels in the save', dump(sp) == EXPECTED, dump(sp))
		check('add a real wizard level 9 SPL at level 10 (SPWI902)', IEX_SpellLevels_AddKnown(sp, 'mage', 10, 'SPWI902') == true)
		return true
	end)
	add(function() open('mage') return true end)
	add(function()
		check('mage book: 10 pages from the stored level', IEX_SpellPages_GetMax('mage') == 10, IEX_SpellPages_Status())
		for _ = 1, 9 do pcall(IEXSP_Go, 'mage', 1) end
		return true
	end)
	add(function()
		local d = details('mage', 10) or {}
		check('mage screen wrapped', IEX_SpellPages.screenWrapped.mage == true)
		check('mage page 10: SPWI901 listed from IEX storage', lvl() == 10 and entries(page('mage', 10)):find('SPWI901 lvl 9 idx 0 mem 1 cast 1', 1, true) ~= nil,
			entries(page('mage', 10)))
		check('mage page 10: SPWI902 with its name / icon', entries(page('mage', 10)):find('SPWI902 lvl 9 idx 1 mem 0 cast 0 name %d+ icon SPWI902C') ~= nil,
			entries(page('mage', 10)))
		check('mage page 10: 1 slot, 0 left', d.maxMemorized == 1 and d.slotsRemaining == 0, tostring(d.maxMemorized) .. '/' .. tostring(d.slotsRemaining))
		check('mage page 10: memorized copy in the bottom row', bottom():find('SPWI901/%-%d+/c1') ~= nil, bottom())
		shot('book-mage-10')
		return true
	end)
	add(function()
		if not IEX_SpellPages.screenWrapped.mage then check('memorize tests skipped: screen not wrapped', false) return true end
		check('memorize with no slot left refused', mageScreen:MemorizeSpell(9, 1) == false)
		local idx = bottomSpells and bottomSpells[1] and bottomSpells[1].memorizedIndex
		check('unmemorize the stored copy', idx and idx < 0 and mageScreen:UnmemorizeSpell(9, idx) == true, 'index ' .. tostring(idx))
		return true
	end)
	add(function()
		check('after unmemorize: storage has no memorized copy', dump(P(0)):find('mage10 k[SPWI901,SPWI902] s1/1 m[]', 1, true) ~= nil, dump(P(0)))
		check('after unmemorize: bottom row empty, 1 slot left', bottom() == '' and (details('mage', 10) or {}).slotsRemaining == 1, bottom())
		shot('book-mage-10-unmemorized')
		return true
	end)
	add(function() check('memorize again (SPWI902)', mageScreen:MemorizeSpell(9, 1) == true) return true end)
	add(function()
		check('memorized again: storage', dump(P(0)):find('mage10 k[SPWI901,SPWI902] s1/1 m[SPWI902#1]', 1, true) ~= nil, dump(P(0)))
		check('memorized again: bottom row', bottom():find('SPWI902/%-%d+/c1') ~= nil, bottom())
		shot('book-mage-10-spwi902')
		return true
	end)
	add(function() toWorld() return true end)
	add(function() open('priest') return true end)
	add(function() for _ = 1, 7 do pcall(IEXSP_Go, 'priest', 1) end return true end)
	add(function()
		local d = details('priest', 8) or {}
		check('priest page 8: SPPR701 listed (2 memorized, 1 castable)', lvl() == 8 and entries(page('priest', 8)):find('SPPR701 lvl 7 idx 0 mem 2 cast 1', 1, true) ~= nil,
			entries(page('priest', 8)))
		check('priest page 8: 2 slots', d.maxMemorized == 2, tostring(d.maxMemorized))
		shot('book-priest-08')
		return true
	end)
	add(function() pcall(IEXSP_Go, 'priest', -1) return true end)
	add(function()
		check('priest page 7: an engine page again', lvl() == 7 and not IEX_SpellPages.virtual.priest, tostring(lvl()))
		toWorld()
		return true
	end)
	save()
	add(function() check('save with the book changes', (st().saved or 0) >= 1, stText()) return true end)
elseif MODE == 'uibook' then
	-- like 'book', through a UI mod's own page buttons (run_ui.sh): Infinity UI++ (its < >, known grid, memorized pane
	-- rows, its unmemorize functions) or LeUI (IEX arrows + the side page button taken over past the engine's pages)
	local function open(bk) pcall(function() e:SelectEngine(bk == 'mage' and mageScreen or priestScreen) end) end
	local function toWorld() pcall(function() e:SelectEngine(worldScreen) end) end
	local function lvl() return currentSpellLevel end
	local function shot(name) S.status('SHOT ' .. name .. ' - keys') end
	local UI = function() return IEX_SpellPages.ui end
	local function grid()
		local t = {}
		for _, row in ipairs(rgBookSpells or {}) do for i = 1, 3 do if row[i] then t[#t + 1] = tostring(row[i].resref) end end end
		return table.concat(t, ',')
	end
	local function row(n)
		for _, r in ipairs(rgBottomSpells or {}) do
			if r[3] == n and r[4] == 1 then
				local t = {}
				for _, v in ipairs(r[1] or {}) do t[#t + 1] = tostring(v.resref) .. '/c' .. tostring(v.castable) end
				return table.concat(t, ',') .. ' slots ' .. tostring(r[2])
			end
		end
		return nil
	end
	local function nextPage(bk)
		if UI() == 'uipp' then
			if bk == 'mage' then rgIncrementMageBookLevel(currentSpellLevel) else rgIncrementPriestBookLevel(currentSpellLevel) end
		elseif (currentSpellLevel or 1) >= 9 and bk == 'mage' or (currentSpellLevel or 1) >= 7 and bk == 'priest' then
			check(bk .. ': LeUI side button taken over on page ' .. tostring(currentSpellLevel), IEXSP_SideShown(bk) == true)
			IEXSP_Go(bk, 1) -- the action of IEXSP_TEMPLATE_<Book>Side
		else
			_G[bk == 'mage' and 'setMageBookLevel' or 'setPriestBookLevel'](currentSpellLevel + 1) -- LeUI's side button
		end
	end
	add(function()
		local sp = P(0)
		for _, f in ipairs({ 'm_typeAI', 'm_liveTypeAI', 'm_startTypeAI' }) do pcall(function() sp[f].m_Class = 14 end) end
		sp.m_baseStats.m_level1, sp.m_baseStats.m_level2 = 20, 20
		pcall(Infinity_OnPortraitLClick, 0)
		out('UI mod: ' .. tostring(UI()))
		check('UI mod detected', UI() == 'uipp' or UI() == 'leui', tostring(UI()))
		check('stored levels in the save', dump(sp) == EXPECTED, dump(sp))
		check('add SPWI902 at level 10', IEX_SpellLevels_AddKnown(sp, 'mage', 10, 'SPWI902') == true)
		return true
	end)
	add(function() open('mage') return true end)
	add(function() for _ = 1, 9 do pcall(nextPage, 'mage') end return true end)
	add(function()
		check('mage: page 10 through the UI', lvl() == 10, tostring(lvl()))
		if UI() == 'uipp' then
			check('mage page 10: known grid SPWI901, SPWI902', grid() == 'SPWI901,SPWI902', grid())
			check('mage page 10: memorized pane row', (row(10) or ''):find('SPWI901/c1 slots 1', 1, true) ~= nil, tostring(row(10)))
			check('mage page 10: level 9 row still there', row(9) ~= nil, tostring(row(9)))
		else
			check('mage page 10: LeUI side button hidden at the last page', IEXSP_SideShown('mage') == false)
		end
		shot('ui-mage-10')
		return true
	end)
	add(function()
		if UI() == 'uipp' then unmemorizeMageSpell(10, 1)
		else mageScreen:UnmemorizeSpell(9, bottomSpells[1] and bottomSpells[1].memorizedIndex) end
		return true
	end)
	add(function()
		check('mage: unmemorized through the UI', dump(P(0)):find('mage10 k[SPWI901,SPWI902] s1/1 m[]', 1, true) ~= nil, dump(P(0)))
		if UI() == 'uipp' then check('mage row 10 empty', (row(10) or ''):find('^ slots 1') ~= nil, tostring(row(10))) end
		local list = UI() == 'uipp' and rgBookSpells[1] or bookSpells
		local v = list and list[2]
		check('memorize SPWI902 from the known list', v and v.resref == 'SPWI902' and mageScreen:MemorizeSpell(v.level, v.index) == true,
			v and v.resref)
		return true
	end)
	add(function()
		check('mage: SPWI902 memorized', dump(P(0)):find('m[SPWI902#1]', 1, true) ~= nil, dump(P(0)))
		if UI() == 'uipp' then check('mage row 10: SPWI902', (row(10) or ''):find('SPWI902/c1', 1, true) ~= nil, tostring(row(10))) end
		shot('ui-mage-10-spwi902')
		return true
	end)
	add(function() if UI() == 'uipp' then rgDecrementMageBookLevel(currentSpellLevel) else IEXSP_Go('mage', -1) end return true end)
	add(function()
		check('mage: back on page 9, an engine page', lvl() == 9 and not IEX_SpellPages.virtual.mage, tostring(lvl()))
		toWorld()
		return true
	end)
	add(function() open('priest') return true end)
	add(function() for _ = 1, 7 do pcall(nextPage, 'priest') end return true end)
	add(function()
		check('priest: page 8 through the UI', lvl() == 8, tostring(lvl()))
		if UI() == 'uipp' then
			check('priest page 8: known grid SPPR701', grid() == 'SPPR701', grid())
			local r8 = row(8) or ''
			check('priest page 8: memorized row (2 copies, 1 castable)', r8 == 'SPPR701/c1,SPPR701/c0 slots 2' or r8 == 'SPPR701/c0,SPPR701/c1 slots 2', r8)
		end
		shot('ui-priest-08')
		return true
	end)
	add(function()
		if UI() == 'uipp' then unmemorizePriestSpell(8, 2) end
		return true
	end)
	add(function()
		if UI() == 'uipp' then
			check('priest: one copy unmemorized through the UI', dump(P(0)):find('priest8 k[SPPR701] s2/2 m[SPPR701#', 1, true) ~= nil
				and select(2, dump(P(0)):gsub('SPPR701#', '')) == 1, dump(P(0)))
			check('priest row 8: 1 copy', (row(8) or ''):find('^SPPR701/c%d slots 2') ~= nil, tostring(row(8)))
			shot('ui-priest-08-unmemorized')
		end
		return true
	end)
	add(function() if UI() == 'uipp' then rgDecrementPriestBookLevel(currentSpellLevel) else IEXSP_Go('priest', -1) end return true end)
	add(function()
		check('priest: back on page 7, an engine page', lvl() == 7 and not IEX_SpellPages.virtual.priest, tostring(lvl()))
		toWorld()
		return true
	end)
	save()
	add(function() check('save', (st().saved or 0) >= 1, stText()) return true end)
elseif MODE == 'rest' then
	-- the 'save' run's quick save: priest 8 has SPPR701 #1 and #0 (2 slots): a party rest re-arms the cast copy
	add(function()
		check('before rest', dump(P(0)) == EXPECTED, dump(P(0)))
		check('rest hooked', (st().restSites or 0) > 0, stText())
		pcall(EEex_Action_QueueResponseStringOnAIBase, 'RestParty()', P(0))
		return true
	end)
	wait(12)
	add(function()
		check('after rest: both priest 8 copies castable, wizard 10 kept',
			dump(P(0)) == 'priest8 k[SPPR701] s2/2 m[SPPR701#1,SPPR701#1]; mage10 k[SPWI901] s1/1 m[SPWI901#1]', dump(P(0)))
		check('rest counter', (st().rested or 0) >= 1, stText())
		return true
	end)
elseif MODE == 'cast' then
	-- options Extra Spell Levels on, seed "SLC SAVE" (the 'book' run's quick save): priest 8 SPPR701 #1 #0, wizard 10
	-- SPWI902 #1. Player1 (no engine priest / wizard spell memorized) casts them from the action bar's spell list
	-- (state 103: priest entries first, then wizard), then as a sorcerer (one copy of each level 10 spell used up).
	local E0 = 'priest8 k[SPPR701] s2/2 m[SPPR701#1,SPPR701#0]; mage10 k[SPWI901,SPWI902] s1/1 m[SPWI902#1]'
	local function setClass(c)
		local sp = P(0)
		for _, f in ipairs({ 'm_typeAI', 'm_liveTypeAI', 'm_startTypeAI' }) do pcall(function() sp[f].m_Class = c end) end
		pcall(function() sp.m_baseStats.m_level1, sp.m_baseStats.m_level2 = 20, 20 end)
	end
	local function shot(name) S.status('SHOT ' .. name .. ' - keys') end
	local function openList() pcall(Infinity_OnPortraitLClick, 0) EEex_Actionbar_SetState(103) end
	function S.tips()
		local parts, n = {}, 0
		for i = 0, 11 do
			local tip = actionBarTooltip and actionBarTooltip[i]
			local en = buttonArray:GetButtonEnabled(i)
			if en and tip and tip ~= '' then n = n + 1 end
			parts[#parts + 1] = ('%d:%s:%s'):format(i, tostring(en), tostring(tip))
		end
		return { n = n, text = table.concat(parts, ' | ') }
	end
	local function press(i) local ok, err = pcall(function() buttonArray:OnLButtonPressed(i) end) return ok, err end
	local function ready(book, n, res)
		local g = IEX_SpellLevels_Get(P(0))
		local e = g and g[book] and g[book][n]
		local c = 0
		for _, m in ipairs(e and e.memorized or {}) do if m.resref == res and m.flags % 2 == 1 then c = c + 1 end end
		return c
	end
	-- waits up to `n` steps for cond(), then checks it
	local function waitFor(label, n, cond, detail)
		local left = n
		local function step()
			if cond() or left <= 0 then
				check(label, cond(), detail and detail() or nil)
				return true
			end
			left = left - 1
			table.insert(STEPS, S.si + 1, step)
			return true
		end
		add(step)
	end
	add(function()
		setClass(14)
		pcall(Infinity_OnPortraitLClick, 0)
		out('status: ' .. stText())
		check('stored levels in the save', dump(P(0)) == E0, dump(P(0)))
		check('casting hooked (GetQuickButtons, Spell, SpellPoint, HaveSpell)', (st().castSites or 0) >= 4, tostring(st().castSites))
		return true
	end)
	add(function() S.shown0 = st().shownCalls or 0 openList() return true end)
	add(function()
		check('spell list open (state 103)', EEex_Actionbar_GetState() == 103, tostring(EEex_Actionbar_GetState()))
		check('the list saw the stored copies', (st().shownCalls or 0) > S.shown0, tostring(st().shownCalls) .. ' > ' .. tostring(S.shown0))
		local t = S.tips()
		check('spell list: 2 entries (SPPR701, SPWI902)', t.n == 2, t.text)
		shot('cast-list')
		return true
	end)
	add(function()
		local ok, err = press(1)
		check('press entry 2 (SPWI902, wizard 10)', ok, err)
		return true
	end)
	waitFor('SPWI902 cast: its stored copy used up', 40, function() return ready('mage', 10, 'SPWI902') == 0 end, function() return dump(P(0)) end)
	add(function()
		check('priest 8 untouched by the wizard cast', ready('priest', 8, 'SPPR701') == 1, dump(P(0)))
		check('castUsed counter', (st().castUsed or 0) >= 1, tostring(st().castUsed))
		openList()
		return true
	end)
	add(function()
		local t = S.tips()
		check('spell list after the wizard cast: 1 entry (SPPR701)', t.n == 1, t.text)
		shot('cast-list-after-spwi902')
		return true
	end)
	add(function()
		local ok, err = press(0)
		check('press entry 1 (SPPR701, priest 8)', ok, err)
		return true
	end)
	waitFor('SPPR701 cast: its castable stored copy used up', 40, function() return ready('priest', 8, 'SPPR701') == 0 end, function() return dump(P(0)) end)
	add(function()
		check('after both casts', dump(P(0)) == 'priest8 k[SPPR701] s2/2 m[SPPR701#0,SPPR701#0]; mage10 k[SPWI901,SPWI902] s1/1 m[SPWI902#0]', dump(P(0)))
		return true
	end)
	-- sorcerer: wizard 10 with 2 slots, SPWI902 and SPWI908 known, 2 copies each
	add(function()
		setClass(19)
		local sp = P(0)
		IEX_SpellLevels_Unmemorize(sp, 'mage', 10, 'SPWI902')
		IEX_SpellLevels_AddKnown(sp, 'mage', 10, 'SPWI908')
		IEX_SpellLevels_SetSlots(sp, 'mage', 10, 2, 2)
		for _, r in ipairs({ 'SPWI902', 'SPWI902', 'SPWI908', 'SPWI908' }) do IEX_SpellLevels_Memorize(sp, 'mage', 10, r) end
		check('sorcerer setup', ready('mage', 10, 'SPWI902') == 2 and ready('mage', 10, 'SPWI908') == 2, dump(sp))
		openList()
		return true
	end)
	add(function()
		local t = S.tips()
		check('sorcerer list: 2 entries (SPWI902, SPWI908)', t.n == 2, t.text)
		shot('cast-list-sorcerer')
		return true
	end)
	add(function()
		local ok, err = press(0)
		check('sorcerer: press entry 1 (SPWI902)', ok, err)
		return true
	end)
	waitFor('sorcerer cast: one copy of each level 10 spell used up', 40,
		function() return ready('mage', 10, 'SPWI902') == 1 and ready('mage', 10, 'SPWI908') == 1 end, function() return dump(P(0)) end)
	add(function()
		check('sorcerer: priest 8 untouched', dump(P(0)):find('priest8 k[SPPR701] s2/2 m[SPPR701#0,SPPR701#0]', 1, true) ~= nil, dump(P(0)))
		setClass(14)
		return true
	end)
	save()
	add(function() check('save after the casts', (st().saved or 0) >= 1, stText()) out('status: ' .. stText()) return true end)
elseif MODE == 'luacast' then
	-- IEX issue #5 (twicetested, 2026-12-16): Bubb's Spell Menu lists and casts through the Lua methods
	-- sprite:GetQuickButtons(2, 0) + sprite:ReadySpell(data, 0) (B3SpelEx.lua B3Spell_FillFromMemorized /
	-- B3Spell_UseCGameButtonList). Same seed as 'cast' ("SLC SAVE"). The Lua method has no call site: before the fix
	-- the list held the engine's copies only. Both spells are self-target: ReadySpell queues the Spell action at once.
	local E0 = 'priest8 k[SPPR701] s2/2 m[SPPR701#1,SPPR701#0]; mage10 k[SPWI901,SPWI902] s1/1 m[SPWI902#1]'
	local function setClass(c)
		local sp = P(0)
		for _, f in ipairs({ 'm_typeAI', 'm_liveTypeAI', 'm_startTypeAI' }) do pcall(function() sp[f].m_Class = c end) end
		pcall(function() sp.m_baseStats.m_level1, sp.m_baseStats.m_level2 = 20, 20 end)
	end
	local function ready(book, n, res)
		local g = IEX_SpellLevels_Get(P(0))
		local e = g and g[book] and g[book][n]
		local c = 0
		for _, m in ipairs(e and e.memorized or {}) do if m.resref == res and m.flags % 2 == 1 then c = c + 1 end end
		return c
	end
	-- the list as Bubb's Spell Menu reads it: resref xcount, in order
	local function luaList()
		local sp = P(0)
		local ok, list = pcall(function() return sp:GetQuickButtons(2, 0) end)
		if not ok or not list then return '', nil end
		local t = {}
		EEex_Utility_IterateCPtrList(list, function(d) t[#t + 1] = d.m_abilityId.m_res:get() .. 'x' .. tostring(d.m_count) end)
		return table.concat(t, ','), list
	end
	local function luaCast(res)
		local sp = P(0)
		local found = false
		local _, list = luaList()
		if not list then return false end
		EEex_Utility_IterateCPtrList(list, function(d)
			if d.m_abilityId.m_res:get() == res then sp:ReadySpell(d, 0) found = true return true end
		end)
		EEex_Utility_FreeCPtrList(list)
		return found
	end
	local function waitFor(label, n, cond, detail)
		local left = n
		local function step()
			if cond() or left <= 0 then
				check(label, cond(), detail and detail() or nil)
				return true
			end
			left = left - 1
			table.insert(STEPS, S.si + 1, step)
			return true
		end
		add(step)
	end
	add(function()
		setClass(14)
		pcall(Infinity_OnPortraitLClick, 0)
		check('stored levels in the save', dump(P(0)) == E0, dump(P(0)))
		S.lq0 = st().luaQuickCalls or 0
		local text, list = luaList()
		if list then EEex_Utility_FreeCPtrList(list) end
		check('Lua GetQuickButtons(2, 0) lists SPPR701 and SPWI902', text:find('SPPR701', 1, true) ~= nil and text:find('SPWI902', 1, true) ~= nil, text)
		check('luaQuickCalls counter', (st().luaQuickCalls or 0) > S.lq0, tostring(st().luaQuickCalls))
		check('Lua list again: stored copies not left in the engine lists', luaList() == text, luaList())
		return true
	end)
	add(function() check('ReadySpell(SPWI902) from the Lua list', luaCast('SPWI902')) return true end)
	waitFor('SPWI902 cast (Lua path): its stored copy used up', 40, function() return ready('mage', 10, 'SPWI902') == 0 end, function() return dump(P(0)) end)
	add(function()
		check('priest 8 untouched by the wizard cast', ready('priest', 8, 'SPPR701') == 1, dump(P(0)))
		local text = luaList()
		check('Lua list after the wizard cast: no SPWI902', text:find('SPWI902', 1, true) == nil and text:find('SPPR701', 1, true) ~= nil, text)
		return true
	end)
	add(function() check('ReadySpell(SPPR701) from the Lua list', luaCast('SPPR701')) return true end)
	waitFor('SPPR701 cast (Lua path): its castable stored copy used up', 40, function() return ready('priest', 8, 'SPPR701') == 0 end, function() return dump(P(0)) end)
	add(function()
		check('after both casts', dump(P(0)) == 'priest8 k[SPPR701] s2/2 m[SPPR701#0,SPPR701#0]; mage10 k[SPWI901,SPWI902] s1/1 m[SPWI902#0]', dump(P(0)))
		return true
	end)
	add(function()
		setClass(19)
		local sp = P(0)
		IEX_SpellLevels_Unmemorize(sp, 'mage', 10, 'SPWI902')
		IEX_SpellLevels_AddKnown(sp, 'mage', 10, 'SPWI908')
		IEX_SpellLevels_SetSlots(sp, 'mage', 10, 2, 2)
		for _, r in ipairs({ 'SPWI902', 'SPWI902', 'SPWI908', 'SPWI908' }) do IEX_SpellLevels_Memorize(sp, 'mage', 10, r) end
		check('sorcerer setup', ready('mage', 10, 'SPWI902') == 2 and ready('mage', 10, 'SPWI908') == 2, dump(sp))
		local text = luaList()
		check('sorcerer Lua list: SPWI902 and SPWI908', text:find('SPWI902', 1, true) ~= nil and text:find('SPWI908', 1, true) ~= nil, text)
		return true
	end)
	add(function() check('sorcerer: ReadySpell(SPWI902) from the Lua list', luaCast('SPWI902')) return true end)
	waitFor('sorcerer cast (Lua path): one copy of each level 10 spell used up', 40,
		function() return ready('mage', 10, 'SPWI902') == 1 and ready('mage', 10, 'SPWI908') == 1 end, function() return dump(P(0)) end)
	add(function() setClass(14) out('status: ' .. stText()) return true end)
elseif MODE == 'bsm' then
	-- IEX issue #5 with the real mods (run_ui-like copy of op214-uipp: Bubb's Spell Menu Extended + Infinity UI++,
	-- their M_*.lua kept). Seed "SLC SAVE" as 'luacast'. Bubb's Spell Menu Normal mode fills its list from
	-- sprite:GetQuickButtons(2, 0) (B3Spell_FillFromMemorized): spells above level 9 go to its "AboveSpells" group.
	-- Then B3Spell_CastResref(res, 2) (GetQuickButtons + ReadySpell), as a click in the menu does.
	local E0 = 'priest8 k[SPPR701] s2/2 m[SPPR701#1,SPPR701#0]; mage10 k[SPWI901,SPWI902] s1/1 m[SPWI902#1]'
	local function shot(name) S.status('SHOT ' .. name .. ' - keys') end
	local function ready(book, n, res)
		local g = IEX_SpellLevels_Get(P(0))
		local e = g and g[book] and g[book][n]
		local c = 0
		for _, m in ipairs(e and e.memorized or {}) do if m.resref == res and m.flags % 2 == 1 then c = c + 1 end end
		return c
	end
	-- B3Spell_SpellListInfo as text: group(infoMode/level): resref@spellLevel xcount
	local function bsmList()
		local parts, where = {}, {}
		for _, grp in ipairs(B3Spell_SpellListInfo or {}) do
			local names = {}
			for _, sp in ipairs(grp) do
				if sp.spellResref then
					names[#names + 1] = ('%s@%s x%s'):format(sp.spellResref, tostring(sp.spellLevel), tostring(sp.spellCastableCount))
					where[sp.spellResref] = { mode = grp.infoMode, level = sp.spellLevel, count = sp.spellCastableCount }
				end
			end
			parts[#parts + 1] = ('[%s/%s] %s'):format(tostring(grp.infoMode), tostring(grp.spellLevel), table.concat(names, ' '))
		end
		return table.concat(parts, '; '), where
	end
	local function waitFor(label, n, cond, detail)
		local left = n
		local function step()
			if cond() or left <= 0 then
				check(label, cond(), detail and detail() or nil)
				return true
			end
			left = left - 1
			table.insert(STEPS, S.si + 1, step)
			return true
		end
		add(step)
	end
	add(function()
		local sp = P(0)
		for _, f in ipairs({ 'm_typeAI', 'm_liveTypeAI', 'm_startTypeAI' }) do pcall(function() sp[f].m_Class = 14 end) end
		pcall(function() sp.m_baseStats.m_level1, sp.m_baseStats.m_level2 = 20, 20 end)
		pcall(Infinity_OnPortraitLClick, 0)
		check('Bubb\'s Spell Menu installed', type(B3Spell_FillSpellListInfo) == 'function' and type(B3Spell_CastResref) == 'function'
			and B3Spell_Modes ~= nil)
		check('stored levels in the save', dump(sp) == E0, dump(sp))
		local ok, err = pcall(B3Spell_LaunchSpellMenu, B3Spell_Modes.Normal, sp.m_id)
		check('B3Spell_LaunchSpellMenu(Normal)', ok, err)
		return true
	end)
	wait(3)
	add(function()
		local ok, err = pcall(B3Spell_FillSpellListInfo)
		check('B3Spell_FillSpellListInfo() runs', ok, err)
		local text, where = bsmList()
		out('BSM list: ' .. text)
		local w = where.SPWI902
		-- SPWI902 is a stock level 9 SPL stored at level 10: Bubb's Spell Menu groups by the SPL header's level (9)
		check('BSM list has SPWI902 (stored wizard 10, shown under its SPL level 9)', w ~= nil and w.level == 9 and (w.count or 0) >= 1, text)
		check('BSM list has SPPR701 (priest 8)', where.SPPR701 ~= nil, text)
		check('BSM menu on the stack', Infinity_IsMenuOnStack('B3Spell_Menu'))
		shot('bsm-menu-normal')
		return true
	end)
	add(function()
		pcall(Infinity_PopMenu, 'B3Spell_Menu')
		local ok, err = pcall(B3Spell_CastResref, 'SPWI902', 2)
		check('B3Spell_CastResref(SPWI902, 2) runs', ok, err)
		return true
	end)
	waitFor('SPWI902 cast through Bubb\'s Spell Menu: its stored copy used up', 40, function() return ready('mage', 10, 'SPWI902') == 0 end, function() return dump(P(0)) end)
	add(function()
		check('priest 8 untouched by the wizard cast', ready('priest', 8, 'SPPR701') == 1, dump(P(0)))
		pcall(B3Spell_FillSpellListInfo)
		local text, where = bsmList()
		check('BSM list after the cast: no castable SPWI902', where.SPWI902 == nil or (where.SPWI902.count or 0) == 0, text)
		local ok, err = pcall(B3Spell_CastResref, 'SPPR701', 2)
		check('B3Spell_CastResref(SPPR701, 2) runs', ok, err)
		return true
	end)
	waitFor('SPPR701 cast through Bubb\'s Spell Menu: its castable copy used up', 40, function() return ready('priest', 8, 'SPPR701') == 0 end, function() return dump(P(0)) end)
	add(function()
		check('after both casts', dump(P(0)) == 'priest8 k[SPPR701] s2/2 m[SPPR701#0,SPPR701#0]; mage10 k[SPWI901,SPWI902] s1/1 m[SPWI902#0]', dump(P(0)))
		out('status: ' .. stText())
		-- a real level 10 SPL (SP_OVERRIDE: XW10A.SPL, header level 10) memorized on the stored wizard level 10
		if not EEex_Resource_Demand('XW10A', 'SPL') then out('SKIP level 10 SPL (no XW10A.SPL in SP_OVERRIDE)') return true end
		local sp = P(0)
		IEX_SpellLevels_AddKnown(sp, 'mage', 10, 'XW10A')
		IEX_SpellLevels_SetSlots(sp, 'mage', 10, 2, 2)
		check('memorize XW10A (level 10 SPL) on wizard 10', IEX_SpellLevels_Memorize(sp, 'mage', 10, 'XW10A') == true, dump(sp))
		local ok, err = pcall(B3Spell_LaunchSpellMenu, B3Spell_Modes.Normal, sp.m_id)
		check('B3Spell_LaunchSpellMenu(Normal) again', ok, err)
		return true
	end)
	wait(3)
	add(function()
		if not EEex_Resource_Demand('XW10A', 'SPL') then return true end
		pcall(B3Spell_FillSpellListInfo)
		pcall(B3Spell_RefreshMenu)
		local text, where = bsmList()
		out('BSM list with XW10A: ' .. text)
		local w = where.XW10A
		check('BSM list has XW10A at level 10 (AboveSpells group)', w ~= nil and w.level == 10 and w.mode == B3Spell_InfoModes.AboveSpells, text)
		shot('bsm-menu-level10')
		return true
	end)
	add(function()
		pcall(Infinity_PopMenu, 'B3Spell_Menu')
		local ok, err = pcall(B3Spell_CastResref, 'XW10A', 2)
		check('B3Spell_CastResref(XW10A, 2) runs', ok, err)
		return true
	end)
	waitFor('XW10A cast through Bubb\'s Spell Menu: its stored copy used up', 60, function() return ready('mage', 10, 'XW10A') == 0 end, function() return dump(P(0)) end)
elseif MODE == 'prot' then
	-- Level protections (item 3: real levels 10+). Player2 gets protections, Player1 sends STR +1 effects (op44) of a
	-- given spell level. Option on: a level 10+ effect is stopped only by a protection of its own level (op102 / 199
	-- parameter 1, op200 / 201 / 259 parameter 2), and a turning / deflection / trap uses up that many levels.
	-- Option off: the engine as before (level 10 goes through everything).
	local on = SP_OPTION == 1
	local function str(i) return EEex_Sprite_GetStat(P(i or 1), 36) end
	local function hit(level)
		IEX_ApplyEffect(P(1), { effectID = 44, effectAmount = 1, dwFlags = 0, durationType = 0, duration = 600,
			targetType = 2, spellLevel = level, sourceID = P(0).m_id, noSave = 1 })
	end
	local function protect(id, amount, flags)
		IEX_ApplyEffect(P(1), { effectID = id, effectAmount = amount, dwFlags = flags or 0, durationType = 0, duration = 600,
			targetType = 1, sourceID = P(1).m_id })
	end
	-- hit at <level>, then check after <ticks> whether Player2's STR went up (true) or not
	local function case(name, level, through, ticks)
		add(function() S.before = str() hit(level) return true end)
		wait(ticks or 1)
		add(function()
			local now = str()
			check(name, (now == S.before + 1) == through, ('%s -> %s'):format(S.before, now))
			return true
		end)
	end
	add(function()
		out('status: ' .. stText() .. '; protectionSites ' .. tostring(st().protectionSites))
		if on then check('CheckAdd call sites hooked', (st().protectionSites or 0) == 2, tostring(st().protectionSites)) end
		protect(102, 9)
		return true
	end)
	wait(1)
	case('level 8 goes through op102 level 9', 8, true)
	case('level 9 stopped by op102 level 9', 9, false)
	case('level 10 goes through op102 level 9 (' .. (on and 'real levels' or 'engine') .. ')', 10, true)
	add(function() protect(102, 10) return true end)
	wait(1)
	case('level 10 vs op102 level 10: ' .. (on and 'stopped' or 'goes through (engine)'), 10, not on)
	if on then
		case('level 11 goes through op102 level 10', 11, true)
		add(function() protect(199, 11) S.p1 = str(0) return true end)
		wait(1)
		case('level 11 reflected by op199 level 11', 11, false)
		wait(60)
		add(function() check('reflected copy hit Player1', str(0) == S.p1 + 1, ('%s -> %s'):format(S.p1, str(0))) return true end)
		-- decrementing protections: exactly 12 / 13 / 14 levels, so one spell of that level uses them up (as level 9 it
		-- would leave 3 / 4 / 5 and stop the second one too)
		add(function() protect(200, 12, 12) return true end)
		wait(1)
		case('level 12 turned by op200 level 12 (12 levels)', 12, false, 60)
		case('second level 12 goes through: turning used up 12 levels', 12, true)
		add(function() protect(201, 13, 13) return true end)
		wait(1)
		case('level 13 deflected by op201 level 13 (13 levels)', 13, false, 60)
		case('second level 13 goes through: deflection used up 13 levels', 13, true)
		add(function() protect(259, 14, 14) return true end)
		wait(1)
		case('level 14 trapped by op259 level 14 (14 levels)', 14, false, 60)
		case('second level 14 goes through: trap used up 14 levels', 14, true)
		add(function()
			local t = st()
			check('counters', (t.protectionClamped or 0) >= 10 and (t.protectionStopped or 0) >= 5,
				('checked %s, stopped %s'):format(tostring(t.protectionClamped), tostring(t.protectionStopped)))
			return true
		end)
	end
elseif MODE == 'ids' then
	-- Spell numbers past the engine's levels (item 4). Override ids/ovr: SPWI1001 = SPWI902 with SPL level 10. Player1
	-- gets it memorized on wizard level 10 and casts it by number: Spell(Player2, 21001) (DecodeSpell -> SPWI1001); the
	-- SpellCast trigger of the cast numbers it 21001 (EncodeSpell).
	local function ready(res)
		local g = IEX_SpellLevels_Get(P(0))
		local e = g and g.mage and g.mage[10]
		local c = 0
		for _, m in ipairs(e and e.memorized or {}) do if m.resref == res and m.flags % 2 == 1 then c = c + 1 end end
		return c
	end
	add(function()
		local t = st()
		out('status: ' .. stText())
		check('EncodeSpell / DecodeSpell call sites hooked', (t.numberSites or 0) >= 24, tostring(t.numberSites))
		check('Lua: SPWI1001 level 10 = 21001, SPPR1203 level 12 = 11203, SPWI901 level 9 = 2901',
			IEX_SpellLevels_SpellNumber('SPWI1001', 10) == 21001 and IEX_SpellLevels_SpellNumber('sppr1203', 12) == 11203
			and IEX_SpellLevels_SpellNumber('SPWI901', 9) == 2901,
			('%s %s %s'):format(IEX_SpellLevels_SpellNumber('SPWI1001', 10), IEX_SpellLevels_SpellNumber('sppr1203', 12), IEX_SpellLevels_SpellNumber('SPWI901', 9)))
		check('Lua: 21001 = SPWI1001, 2901 = nil', IEX_SpellLevels_SpellResref(21001) == 'SPWI1001' and IEX_SpellLevels_SpellResref(2901) == nil)
		local sp = P(0)
		pcall(IEX_SpellLevels_Clear, sp)
		local ok = IEX_SpellLevels_AddKnown(sp, 'mage', 10, 'SPWI1001') and IEX_SpellLevels_SetSlots(sp, 'mage', 10, 1, 1)
			and IEX_SpellLevels_Memorize(sp, 'mage', 10, 'SPWI1001')
		check('SPWI1001 memorized on wizard 10', ok and ready('SPWI1001') == 1, dump(sp))
		S.dec0, S.enc0 = t.numbersDecoded or 0, t.numbersEncoded or 0
		pcall(EEex_Action_QueueResponseStringOnAIBase, 'Spell(Player2,21001)', sp)
		S.left = 300
		return true
	end)
	local function waitCast()
		if (ready('SPWI1001') == 0 and (st().numbersEncoded or 0) > S.enc0) or S.left <= 0 then
			local t = st()
			check('Spell(Player2, 21001) cast SPWI1001 (its stored copy used up)', ready('SPWI1001') == 0, dump(P(0)))
			check('21001 decoded to SPWI1001', (t.numbersDecoded or 0) > S.dec0, tostring(t.numbersDecoded))
			check('the cast numbered 21001 (SpellCast trigger)', (t.numbersEncoded or 0) > S.enc0 and t.lastNumber == 21001,
				('%s / %s'):format(tostring(t.numbersEncoded), tostring(t.lastNumber)))
			return true
		end
		S.left = S.left - 1
		table.insert(STEPS, S.si + 1, waitCast)
		return true
	end
	add(waitCast)
elseif MODE == 'hla' or MODE == 'epic' or MODE == 'epicsorc' or MODE == 'epiccler' or MODE == 'epicshm' then
	-- IEXHLA.2DA MODE 1 in override (SP_OVERRIDE; option 'Extra Spell Levels' left at 0: the file turns it on).
	-- Player2 (Imoen, thief -> mage dual) gets 6M XP and levels up through the real level up screens: the wizard HLA
	-- spells picked go to wizard level 10 in IEX storage; slots per pick (SLOTS 1) or from MXSPLWIZ column 10 (SLOTS 0).
	local function shot(name) S.status('SHOT ' .. name .. ' - keys') end
	local function onStack(m) local ok, r = pcall(Infinity_IsMenuOnStack, m) return ok and r end
	local function g(f, ...) local ok, r = pcall(f, ...) if ok then return r end return nil end
	-- epic modes (HLA choice 1c, idea: twicetested.444): Player2 made a mage / sorcerer / cleric; two "Epic Spell Slot"
	-- picks first, then HLA spells: wizard 10 / priest 8 gets 2 stored slots
	local EPIC = MODE ~= 'hla'
	local CLS = MODE == 'epicsorc' and 19 or MODE == 'epiccler' and 3 or MODE == 'epicshm' and 21 or 1
	local BOOK = (MODE == 'epiccler' or MODE == 'epicshm') and 'priest' or 'mage'
	local LV = BOOK == 'priest' and 8 or 10
	local EPICRES = BOOK == 'priest' and 'IEXEPSP' or 'IEXEPSW'
	S.epicPicked = 0
	local slotsMode
	add(function()
		local t = st()
		slotsMode = t.hlaSlots
		out(('status: %s; hlaMode %s hlaSlots %s hlaSites %s maxMage %s maxPriest %s'):format(stText(), tostring(t.hlaMode),
			tostring(t.hlaSlots), tostring(t.hlaSites), tostring(t.maxMage), tostring(t.maxPriest)))
		check('IEXHLA.2DA MODE 1 turned the storage on', t.installed == true and t.hlaMode == 1, t.why)
		check('HLA call site hooked', (t.hlaSites or 0) == 1, tostring(t.hlaSites))
		check('levels: wizard 10+, priest 8+', t.maxMage >= 10 and t.maxPriest >= 8, tostring(t.maxMage) .. '/' .. tostring(t.maxPriest))
		check('Player2 has no extra level yet', dump(P(1)) == 'nil', dump(P(1)))
		-- Imoen is a single-class thief in this save: made a level 17 mage (wizard HLA table LUMA0) for the test
		local sp = P(1)
		for _, f in ipairs({ 'm_typeAI', 'm_liveTypeAI', 'm_startTypeAI' }) do pcall(function() sp[f].m_Class = CLS end) end
		-- sorcerer / shaman start higher: past the levels where SPLSRCKN / SPLSHMKN still give new known spells, the
		-- test's thief-made caster has no spell to pick (the base game alike) and the level up would stop there
		local startLv = (CLS == 19 or CLS == 21) and 24 or 17
		pcall(function() sp.m_baseStats.m_level1 = startLv sp.m_baseStats.m_xp = startLv == 24 and 5000000 or 3000000 end)
		pcall(EEex_Action_QueueResponseStringOnAIBase, 'AddXPObject(Player2,3000000)', P(0))
		return true
	end)
	wait(6)
	add(function()
		pcall(Infinity_OnPortraitLClick, 1)
		pcall(function() e:SelectEngine(characterScreen) end)
		return true
	end)
	wait(2)
	add(function() pcall(Infinity_OnPortraitLClick, 1) return true end)
	wait(2)
	add(function()
		check('level up available', g(function() return characterScreen:IsLevelUpButtonClickable() end) == true)
		pcall(function() characterScreen:OnLevelUpButtonClick() end)
		return true
	end)
	wait(2)
	add(function() shot('hla-levelup') return true end)
	-- the level up screens, one action per step
	S.lvSteps, S.picked = 0, {}
	local function drive()
		S.lvSteps = S.lvSteps + 1
		if S.lvSteps > ((CLS == 19 or CLS == 21) and 150 or 40) then check('level up finished in its steps', false, 'menus still open') return true end
		do
			local open = {}
			for _, m in ipairs({ 'CHARGEN_PROFICIENCIES', 'CHARGEN_HIGH_LEVEL_ABILITIES', 'CHARGEN_CHOOSE_SPELLS',
				'CHARGEN_MEMORIZE_MAGE', 'CHARGEN_MEMORIZE_PRIEST' }) do if onStack(m) then open[#open + 1] = m end end
			out(('drive %d: menus [%s] done %s hla %s step %s'):format(S.lvSteps, table.concat(open, ','),
				tostring(g(function() return createCharScreen:IsDoneButtonClickable() end)),
				tostring(g(function() return createCharScreen:IsHighLevelAbilitiesButtonClickable() end)),
				tostring(g(function() return createCharScreen:GetCurrentStep() end))))
		end
		local inWorldNow = g(function() return e:GetActiveEngine() == worldScreen end)
		local inChar = g(function() return e:GetActiveEngine() == characterScreen end)
		if onStack('CHARGEN_HIGH_LEVEL_ABILITIES') then
			if not S.hlaListed then
				S.hlaListed = true
				local parts = {}
				for i, h in ipairs(chargen.HLAs or {}) do
					local keys = {}
					for k, v in pairs(h) do keys[#keys + 1] = k .. '=' .. tostring(v) end
					table.sort(keys)
					parts[#parts + 1] = i .. ':' .. table.concat(keys, ',') .. ':' .. tostring(Infinity_FetchString(h.name))
				end
				out('HLA list (' .. tostring(chargen.numHLAs) .. ' picks): ' .. table.concat(parts, ' | '))
				if EPIC then
					local found
					for _, h in ipairs(chargen.HLAs or {}) do
						if tostring(h.resref or ''):upper() == EPICRES then found = h end
					end
					local nm = found and tostring(Infinity_FetchString(found.name)) or 'not listed'
					check('HLA screen lists "Epic Spell Slot" (name from the install\'s TLK)', nm == 'Epic Spell Slot', nm)
				end
				shot('hla-list')
			elseif not S.hlaPicked then
				S.hlaPicked = true
				-- spells first (each pick refreshes chargen.HLAs / numHLAs), then anything left, until no pick remains
				for _ = 1, 30 do
					if (tonumber(chargen.numHLAs) or 0) <= 0 then break end
					local pick, spell
					if EPIC and S.epicPicked < 2 then
						for i, h in ipairs(chargen.HLAs or {}) do
							if h.canAdd and tostring(h.resref or ''):upper() == EPICRES then pick = i break end
						end
						if pick then
							pcall(function() createCharScreen:OnHLAButtonClick(pick, 1) end)
							S.epicPicked = S.epicPicked + 1
							goto continue
						end
					end
					for i, h in ipairs(chargen.HLAs or {}) do
						local r = tostring(h.resref or ''):upper()
						if h.canAdd and (r:find('^SPWI9') or r:find('^SPPR7')) then pick, spell = i, r break end
					end
					if not pick then for i, h in ipairs(chargen.HLAs or {}) do if h.canAdd and not (EPIC and tostring(h.resref or ''):upper() == EPICRES) then pick = i break end end end
					if not pick and EPIC then
						-- only the Epic Spell Slot left (up to its 5)
						for i, h in ipairs(chargen.HLAs or {}) do
							if h.canAdd and tostring(h.resref or ''):upper() == EPICRES then pick = i S.epicPicked = S.epicPicked + 1 break end
						end
					end
					if not pick then break end
					pcall(function() createCharScreen:OnHLAButtonClick(pick, 1) end)
					if spell then S.picked[#S.picked + 1] = spell end
					::continue::
				end
				if EPIC then
					out('Epic Spell Slot picks: ' .. S.epicPicked)
					-- the list's end, where the Epic Spell Slot row is, for the shot (next step)
					pcall(Infinity_ScrollLists, -30)
					out('picked HLA spells: ' .. table.concat(S.picked, ',') .. ', picks left ' .. tostring(chargen.numHLAs))
					table.insert(STEPS, S.si + 1, drive)
					table.insert(STEPS, S.si + 1, function() shot('hla-list-epic-picked') return true end)
					return true
				end
				out('picked HLA spells: ' .. table.concat(S.picked, ',') .. ', picks left ' .. tostring(chargen.numHLAs))
			else
				pcall(function() createCharScreen:OnDoneButtonClick() end)
			end
		elseif onStack('CHARGEN_CHOOSE_SPELLS') then
			if not g(function() return createCharScreen:IsDoneButtonClickable() end) then
				local clicked, n, en = false, 0, 0
				for i, v in ipairs(chargen.choose_spell or {}) do
					n = n + 1
					if v.enabled then en = en + 1 end
					if not clicked and v.enabled and not v.known then pcall(function() createCharScreen:OnLearnMageSpellButtonClick(i) end) clicked = true end
				end
				out(('spell screen: level %s, %d spells, %d enabled, picks left %s, clicked %s'):format(
					tostring(g(function() return createCharScreen.m_nSpellLevel end) or chargen.currentSpellLevelChoice), n, en,
					tostring(chargen.extraSpells or g(function() return createCharScreen:GetNumSpellsToLearn() end)), tostring(clicked)))
				if not clicked and en == 0 then
					-- the test's thief made a sorcerer: the level 3 pick has no enabled spell, the base game alike (run
					-- with IEX off, same screen); the HLA steps are done by then, the run carries on from the record screen
					S.noSpell = (S.noSpell or 0) + 1
					if S.noSpell >= 3 then
						out('spell screen: no enabled spell to pick (base game alike), menus closed')
						for _ = 1, 8 do
							local any = false
							for _, m in ipairs({ 'CHARGEN_CHOOSE_SPELLS', 'CHARGEN_HIGH_LEVEL_ABILITIES', 'CHARGEN_PROFICIENCIES',
								'CHARGEN_MEMORIZE_MAGE', 'CHARGEN_MEMORIZE_PRIEST' }) do
								if onStack(m) then any = true pcall(Infinity_PopMenu, m) end
							end
							if not any then break end
						end
						pcall(function() e:SelectEngine(worldScreen) end)
						return true
					end
				end
			else
				pcall(function() createCharScreen:OnDoneButtonClick() end)
			end
		elseif onStack('CHARGEN_PROFICIENCIES') then
			if not S.profSpent then
				S.profSpent = true
				for _, v in ipairs(chargen.proficiency or {}) do
					for _ = 1, 3 do pcall(function() createCharScreen:OnProficiencyPlusMinusButtonClick(v.id, true) end) end
				end
			elseif not S.hlaListed and g(function() return createCharScreen:IsHighLevelAbilitiesButtonClickable() end) then
				pcall(function() createCharScreen:OnHighLevelAbilitiesButtonClick() end)
			else
				pcall(function() createCharScreen:OnDoneButtonClick() end)
			end
		elseif onStack('CHARGEN_MEMORIZE_MAGE') or onStack('CHARGEN_MEMORIZE_PRIEST') or onStack('CHARGEN_THIEF_SKILLS') then
			pcall(function() createCharScreen:OnDoneButtonClick() end)
		elseif inChar or inWorldNow then
			if S.hlaListed then return true end -- back on the record screen: done
			if S.lvSteps > 6 then check('level up screens reached', false, 'no chargen menu') return true end
		else
			if g(function() return createCharScreen:IsDoneButtonClickable() end) then pcall(function() createCharScreen:OnDoneButtonClick() end) end
		end
		table.insert(STEPS, S.si + 1, drive)
		return true
	end
	add(drive)
	add(function()
		local t = st()
		check('HLA spells went to IEX storage', (t.hlaPicked or 0) >= 1, tostring(t.hlaPicked))
		local d = dump(P(1))
		out('Player2 extras: ' .. d)
		local wiz = 0
		for _, ic in ipairs(S.picked) do if ic:find('^SPWI9') then wiz = wiz + 1 end end
		local allIn = #S.picked > 0
		for _, ic in ipairs(S.picked) do if not d:find(ic:sub(1, 7), 1, true) then allIn = false end end
		check('picked HLA spells known at wizard 10 / priest 8', allIn, d)
		if slotsMode == 2 then
			local g = IEX_SpellLevels_Get(P(1))
			local e = g and g[BOOK] and g[BOOK][LV]
			local n = S.epicPicked
			check('SLOTS 2: the Epic Spell Slot was offered and picked (2-5 times)', n >= 2 and n <= 5 and (st().hlaEpic or 0) == n,
				('picked %d, hlaEpic %s'):format(n, tostring(st().hlaEpic)))
			-- SL_TABLE10 = the slot table's own value at that level (spell slot progression component), 0 without it
			pcall(IEX_SpellLevels_RefreshSlots, P(1))
			g = IEX_SpellLevels_Get(P(1))
			e = g and g[BOOK] and g[BOOK][LV]
			d = dump(P(1))
			out(('epic: %s %d stored %s, level %s'):format(BOOK, LV, tostring(e and e.storedBase), tostring(P(1).m_baseStats.m_level1)))
			-- the class table's own slots at that level (spell slot progression component; none in the stock tables)
			local tname = ({ [1] = 'MXSPLWIZ', [19] = 'MXSPLSRC', [3] = 'MXSPLPRS', [21] = 'MXSPLSHM' })[CLS]
			local tbl = 0
			pcall(function()
				local t = EEex_Resource_Load2DA(tname)
				local lvl = P(1).m_baseStats.m_level1
				pcall(function() lvl = math.max(lvl, P(1).m_derivedStats.m_nLevel1) end)
				out(('epic: caster level base %s, derived %s'):format(tostring(P(1).m_baseStats.m_level1),
					tostring(select(2, pcall(function() return P(1).m_derivedStats.m_nLevel1 end)))))
				tbl = tonumber(EEex_Resource_GetAt2DAPoint(t, LV - 1, lvl - 1)) or 0
			end)
			local stored = e and e.storedBase or -1
			-- priests: the table's slots get the wisdom bonus when there are some
			-- wizards: the engine's +1 for a specialist kit applies on every level (level 11 shows it: stored - table)
			local bonus = 0
			if BOOK == 'mage' then
				pcall(function()
					local e11 = g[BOOK][LV + 1]
					local t11 = tonumber(EEex_Resource_GetAt2DAPoint(EEex_Resource_Load2DA(tname), LV, P(1).m_baseStats.m_level1 - 1)) or 0
					if e11 and t11 > 0 then bonus = e11.storedBase - t11 end
				end)
			end
			local okSlots = stored == tbl + bonus + n or (BOOK == 'priest' and tbl > 0 and stored > tbl + n)
			out(('epic: table %d, kit bonus %d, epic picks %d, stored %d'):format(tbl, bonus, n, stored))
			check(('SLOTS 2: %s %d = %s %d + one per epic pick (%d)'):format(BOOK, LV, tname, tbl, n), okSlots, d)
			S.epicSlots = e and e.storedBase
			if CLS == 19 or CLS == 21 then
				-- sorcerer / shaman: casts per day = slots, for each known spell (rebuilt at rest); Rest() on Player2 alone:
				-- no party rest banter dialog in the way of the action bar
				pcall(EEex_Action_QueueResponseStringOnAIBase, 'Rest()', P(1))
			end
		elseif slotsMode == 1 then
			check('SLOTS 1: one wizard 10 slot per wizard HLA spell', d:find(('mage10 k%%[[^%%]]*%%] s%d/%d'):format(wiz, wiz)) ~= nil, d)
		else
			pcall(IEX_SpellLevels_RefreshSlots, P(1))
			d = dump(P(1))
			check('SLOTS 0: wizard 10 slots from MXSPLWIZ column 10', d:find('mage10 k%[[^%]]*%] s[1-9]') ~= nil, d)
		end
		pcall(function() e:SelectEngine(worldScreen) end)
		return true
	end)
	if CLS == 19 or CLS == 21 then
		wait(12)
		add(function()
			local g = IEX_SpellLevels_Get(P(1))
			local e = g and g[BOOK] and g[BOOK][LV]
			local known, copies = #(e and e.known or {}), 0
			for _, m in ipairs(e and e.memorized or {}) do if m.flags % 2 == 1 then copies = copies + 1 end end
			check(('%s after rest: one castable copy per epic slot for each known %s %d spell'):format(CLS == 19 and 'sorcerer' or 'shaman', BOOK, LV), known > 0 and copies == known * (S.epicSlots or -1),
				('known %d, castable copies %d'):format(known, copies))
			return true
		end)
	end
	-- cast an HLA spell of the epic level from Player2's action bar (spell list, state 103): a self-target one. Shaman:
	-- and sorcerer: after the reload only ('epicload'): the test's thief-made caster leaves a level up open (old bar)
	if EPIC and CLS ~= 21 and CLS ~= 19 then
		local CASTRES = BOOK == 'priest' and 'SPPR721' or 'SPWI920'
		local function ready()
			local g = IEX_SpellLevels_Get(P(1))
			local e = g and g[BOOK] and g[BOOK][LV]
			local c = 0
			for _, m in ipairs(e and e.memorized or {}) do if m.resref == CASTRES and m.flags % 2 == 1 then c = c + 1 end end
			return c
		end
		local function spellName()
			local ok, h = pcall(EEex_Resource_Demand, CASTRES, 'SPL')
			return ok and h and Infinity_FetchString(h.genericName) or CASTRES
		end
		add(function()
			pcall(function() e:SelectEngine(worldScreen) end)
			if CLS ~= 19 and CLS ~= 21 then
				pcall(IEX_SpellLevels_AddKnown, P(1), BOOK, LV, CASTRES)
				pcall(IEX_SpellLevels_Memorize, P(1), BOOK, LV, CASTRES)
			end
			S.ready0 = ready()
			out(('cast: %s (%s) castable copies before %d'):format(CASTRES, spellName(), S.ready0))
			return true
		end)
		wait(1)
		add(function() pcall(Infinity_OnPortraitLClick, 1) pcall(EEex_Actionbar_SetState, 103) return true end)
		wait(1)
		add(function()
			-- the list again if the bar went back to the class buttons (a closed level up refreshes it)
			if select(2, pcall(EEex_Actionbar_GetState)) ~= 103 then pcall(Infinity_OnPortraitLClick, 1) pcall(EEex_Actionbar_SetState, 103) end
			return true
		end)
		wait(1)
		add(function()
			local name, idx, parts = spellName(), nil, {}
			local state = select(2, pcall(EEex_Actionbar_GetState))
			parts[#parts + 1] = 'state ' .. tostring(state)
			for i = 0, 11 do
				local tip = actionBarTooltip and actionBarTooltip[i]
				parts[#parts + 1] = i .. ':' .. tostring(tip)
				if not idx and tip and tostring(tip):find(name, 1, true) then idx = i end
			end
			out('action bar: ' .. table.concat(parts, ' | '))
			shot('epic-actionbar-' .. BOOK .. LV)
			if state ~= 103 then idx = nil end
			if idx then
				check(('action bar lists %s (%s)'):format(CASTRES, name), S.ready0 > 0, table.concat(parts, ' | '))
				pcall(function() buttonArray:OnLButtonPressed(idx) end)
				S.castHow = 'the action bar'
			else
				S.castHow = 'SpellRES'
				-- not on the list's first page (a sorcerer's many low level spells come first): the script action, which
				-- goes through the same CGameSprite::Spell hook
				out(('%s not on the first page of the action bar list: SpellRES instead'):format(CASTRES))
				check(('%s castable before the cast'):format(CASTRES), S.ready0 > 0, tostring(S.ready0))
				pcall(EEex_Action_QueueResponseStringOnAIBase, ('SpellRES("%s",Myself)'):format(CASTRES), P(1))
			end
			return true
		end)
		do
			local left = 40
			local function step()
				if ready() < S.ready0 or left <= 0 then
					check(('%s cast from %s: one castable copy used'):format(CASTRES, S.castHow or '?'), ready() == S.ready0 - 1,
						('%d -> %d; %s'):format(S.ready0, ready(), dump(P(1))))
					return true
				end
				left = left - 1
				table.insert(STEPS, S.si + 1, step)
				return true
			end
			add(step)
		end
	end
	if BOOK == 'priest' then
		add(function() pcall(function() e:SelectEngine(priestScreen) end) return true end)
		wait(1)
		add(function() pcall(Infinity_OnPortraitLClick, 1) return true end)
		wait(1)
		add(function() for _ = 1, 7 do pcall(IEXSP_Go, 'priest', 1) end return true end)
		wait(1)
		add(function()
			check('priest book: page 8', currentSpellLevel == 8, tostring(currentSpellLevel))
			shot('epic-book-priest-8')
			return true
		end)
		add(function() pcall(function() e:SelectEngine(worldScreen) end) return true end)
		save()
		add(function() check('save with the epic slots', (st().saved or 0) >= 1, stText()) return true end)
		goto hla_done
	end
	do
	-- opcode 42 on wizard level 10: +2 (mask 0x80000200: level 10 alone), then 0x200 / 10 (double level 10)
	local function slots10()
		local g = IEX_SpellLevels_Get(P(1))
		local p = g and g.mage and g.mage[10]
		return p and p.count or -1, p and p.storedCount or -1
	end
	add(function()
		S.s10 = select(2, slots10())
		IEX_ApplyEffect(P(1), { effectID = 42, effectAmount = 2, dwFlags = 0x80000200, durationType = 0, duration = 600,
			targetType = 1, sourceID = P(1).m_id })
		return true
	end)
	wait(2)
	add(function()
		local c, st0 = slots10()
		check('op42 +2 on wizard 10 (mask 0x80000200)', c == S.s10 + 2 and st0 == S.s10, ('%d (stored %d)'):format(c, st0))
		IEX_ApplyEffect(P(1), { effectID = 42, effectAmount = 10, dwFlags = 0x200, durationType = 0, duration = 600,
			targetType = 1, sourceID = P(1).m_id })
		return true
	end)
	wait(2)
	add(function()
		local c = slots10()
		check('op42 0x200 / 10 doubles wizard 10 after the +2', c == (S.s10 + 2) * 2, tostring(c))
		out('status: slotEffects ' .. tostring(st().slotEffects) .. ', effectLists ' .. tostring(st().effectLists))
		return true
	end)
	add(function() pcall(function() e:SelectEngine(mageScreen) end) return true end)
	wait(1)
	add(function() pcall(Infinity_OnPortraitLClick, 1) return true end)
	wait(1)
	add(function() for _ = 1, 9 do pcall(IEXSP_Go, 'mage', 1) end return true end)
	wait(1)
	add(function()
		check('mage book: page 10', currentSpellLevel == 10, tostring(currentSpellLevel))
		shot('hla-book-mage-10')
		return true
	end)
	add(function() pcall(function() e:SelectEngine(worldScreen) end) return true end)
	save()
	add(function() check('save with the HLA level', (st().saved or 0) >= 1, stText()) return true end)
	end
	::hla_done::
elseif MODE == 'epicload' then
	-- an 'epic*' run's quick save (seed): Player2 keeps its epic slots; then casts an HLA spell of that level from the
	-- action bar (clean state after the load; the epic runs leave a level up behind)
	local function shot(name) S.status('SHOT ' .. name .. ' - keys') end
	local book, lv, res
	local function entry() local g = IEX_SpellLevels_Get(P(1)) return g and g[book] and g[book][lv] end
	local function ready()
		local c = 0
		for _, m in ipairs((entry() or {}).memorized or {}) do if m.resref == res and m.flags % 2 == 1 then c = c + 1 end end
		return c
	end
	local function spellName()
		local ok, h = pcall(EEex_Resource_Demand, res, 'SPL')
		return ok and h and Infinity_FetchString(h.genericName) or res
	end
	add(function()
		local g = IEX_SpellLevels_Get(P(1))
		book = g and g.mage and g.mage[10] and 'mage' or 'priest'
		lv = book == 'mage' and 10 or 8
		res = book == 'mage' and 'SPWI920' or 'SPPR721'
		local e = entry()
		local cls = P(1).m_typeAI.m_Class
		out(('status: %s; Player2 class %s: %s'):format(stText(), tostring(cls), dump(P(1))))
		check(('reload: %s %d slots kept (stored %s)'):format(book, lv, tostring(e and e.storedBase)), e ~= nil and e.storedBase >= 2,
			dump(P(1)))
		if cls ~= 19 and cls ~= 21 then
			pcall(IEX_SpellLevels_AddKnown, P(1), book, lv, res)
			pcall(IEX_SpellLevels_Memorize, P(1), book, lv, res)
		else
			pcall(EEex_Action_QueueResponseStringOnAIBase, 'Rest()', P(1))
		end
		return true
	end)
	wait(12)
	add(function()
		S.ready0 = ready()
		out(('cast: %s (%s) castable copies before %d'):format(res, spellName(), S.ready0))
		pcall(Infinity_OnPortraitLClick, 1)
		pcall(EEex_Actionbar_SetState, 103)
		return true
	end)
	wait(2)
	add(function()
		local name, idx, parts = spellName(), nil, {}
		local state = select(2, pcall(EEex_Actionbar_GetState))
		parts[#parts + 1] = 'state ' .. tostring(state)
		for i = 0, 11 do
			local tip = actionBarTooltip and actionBarTooltip[i]
			parts[#parts + 1] = i .. ':' .. tostring(tip)
			if not idx and tip and tostring(tip):find(name, 1, true) then idx = i end
		end
		out('action bar: ' .. table.concat(parts, ' | '))
		shot('epicload-actionbar-' .. book .. lv)
		if state == 103 and idx then
			check(('action bar lists %s (%s)'):format(res, name), S.ready0 > 0, table.concat(parts, ' | '))
			pcall(function() buttonArray:OnLButtonPressed(idx) end)
			S.castHow = 'the action bar'
		else
			S.castHow = 'SpellRES'
			out(('%s not on the first page of the action bar list: SpellRES instead'):format(res))
			check(('%s castable before the cast'):format(res), S.ready0 > 0, tostring(S.ready0))
			pcall(EEex_Action_QueueResponseStringOnAIBase, ('SpellRES("%s",Myself)'):format(res), P(1))
		end
		return true
	end)
	do
		local left = 40
		local function step()
			if ready() < S.ready0 or left <= 0 then
				check(('%s cast from %s after the reload: one castable copy used'):format(res, S.castHow or '?'), ready() == S.ready0 - 1,
					('%d -> %d; %s'):format(S.ready0, ready(), dump(P(1))))
				shot('epicload-after-cast-' .. book .. lv)
				return true
			end
			left = left - 1
			table.insert(STEPS, S.si + 1, step)
			return true
		end
		add(step)
	end
elseif MODE == 'learn' or MODE == 'learnload' then
	local LEARNED = 'priest8 k[XLPR08]; priest10 k[XLPR10]; mage10 k[XLWI10]; mage11 k[XLWI11]'
	local function known() return (dump(P(0)):gsub(' s%S+ m%[[^%]]*%]', '')) end
	if MODE == 'learn' then
		local function learn(res)
			for _ = 1, 6 do pcall(IEX_ApplyEffect, P(0), { effectID = 147, res = res, targetType = 1, timing = 1, durationType = 1,
				sourceID = P(0).m_id }) end
		end
		add(function()
			local sp = P(0)
			out('status: ' .. stText())
			check('learning call sites hooked', (st().learnSites or 0) > 0, tostring(st().learnSites))
			check('max priest 10 / wizard 11', st().maxPriest == 10 and st().maxMage == 11, tostring(st().maxPriest) .. '/' .. tostring(st().maxMage))
			pcall(function() sp.m_baseStats.m_INTBase = 25 sp.m_derivedStats.m_nINT = 25 sp.m_tempStats.m_nINT = 25 end)
			for _, r in ipairs({ 'XLPR05', 'XLPR08', 'XLPR10', 'XLWI10', 'XLWI12' }) do learn(r) end
			return true
		end)
		wait(4)
		add(function()
			pcall(EEex_Action_QueueResponseStringOnAIBase, 'AddSpecialAbility("XLWI11")', P(0))
			return true
		end)
		wait(6)
		add(function()
			out('after learning: ' .. dump(P(0)) .. ' / ' .. stText() .. ' learned ' .. tostring(st().learned) .. ' refused ' .. tostring(st().learnRefused))
			check('opcode 147 + AddSpecialAbility: priest 8 / 10, wizard 10 / 11 in the IEX storage', known() == LEARNED, known())
			check('XLWI12 (wizard 12, past max 11) refused', (st().learnRefused or 0) >= 1 and not dump(P(0)):find('XLWI12', 1, true), tostring(st().learnRefused))
			check('XLPR05 not in the IEX storage (engine level)', not dump(P(0)):find('XLPR05', 1, true))
			return true
		end)
		save()
		add(function() check('save with the learned levels', (st().saved or 0) >= 1, stText()) return true end)
	else
		add(function()
			out('status: ' .. stText())
			check('loaded save: learned levels back', known() == LEARNED, known())
			return true
		end)
	end
elseif MODE == 'classlv' or MODE == 'prog' or MODE == 'hybrid' then
	local function onStack(name) local ok, r = pcall(Infinity_IsMenuOnStack, name) return ok and r end
	local function cc(method, ...) local f = createCharScreen[method] return f(createCharScreen, ...) end
	local function doneClickable() local ok, r = pcall(cc, 'IsDoneButtonClickable') return ok and r end
	local function ccField(off)
		local ok, v = pcall(function() return EEex_Read32(EEex_UDToPtr(EngineGlobals.g_pBaldurChitin.m_pEngineCreateChar) + off) end)
		return ok and v or nil
	end
	local function toWorld() pcall(function() if e:GetActiveEngine() ~= worldScreen then e:SelectEngine(worldScreen) end end) end
	local tables = {}
	local function xpFor(row, level)
		tables.XPLEVEL = tables.XPLEVEL or EEex_Resource_Load2DA('XPLEVEL')
		return tonumber(tables.XPLEVEL:getAtLabels(tostring(level), row)) or 0
	end
	local function giveXP(sp, amount)
		pcall(EEex_GameObject_ApplyEffect, sp, { effectID = 104, durationType = 1, effectAmount = amount, sourceID = sp.m_id, sourceTarget = sp.m_id })
	end
	local function refresh(sp)
		pcall(EEex_GameObject_ApplyEffect, sp, { effectID = 0, durationType = 0, duration = 1, effectAmount = 0, sourceID = sp.m_id, sourceTarget = sp.m_id })
	end
	local function popDone(what)
		if not doneClickable() then
			return what .. ': DONE NOT CLICKABLE (prof ' .. tostring(ccField(0x774)) .. ', skills ' .. tostring(ccField(0x780)) ..
				', spells ' .. tostring(chargen and chargen.extraSpells) .. ')'
		end
		Infinity_PopMenu()
		cc('OnDoneButtonClick')
		return what .. ': done'
	end
	local function profs()
		for _ = 1, 40 do
			local left = ccField(0x774)
			if not left or left <= 0 then break end
			local before = left
			for _, pr in ipairs(chargen.proficiency or {}) do pcall(cc, 'OnProficiencyPlusMinusButtonClick', pr.id, true) end
			if ccField(0x774) == before then break end
		end
	end
	local C = { cur = nil, shots = {} }
	local function panelStep()
		if onStack('CHARGEN_HIGH_LEVEL_ABILITIES') then
			for _ = 1, 30 do
				if doneClickable() then break end
				for i, h in ipairs(chargen.HLAs or {}) do if doneClickable() then break end if h.canAdd then pcall(cc, 'OnHLAButtonClick', i, 1) end end
			end
			local r = popDone('HLA')
			if onStack('CHARGEN_HIGH_LEVEL_ABILITIES') then pcall(Infinity_PopMenu, 'CHARGEN_HIGH_LEVEL_ABILITIES') end
			return r
		end
		if onStack('CHARGEN_PROFICIENCIES') or onStack('LEVELUP_PROFICIENCIES') then
			profs()
			local okH, hla = pcall(cc, 'IsHighLevelAbilitiesButtonClickable')
			if not doneClickable() and okH and hla and not C.hlaOpened then C.hlaOpened = true cc('OnHighLevelAbilitiesButtonClick') return 'HLA button' end
			return popDone('proficiencies')
		end
		if onStack('CHARGEN_CHOOSE_SPELLS') and C.inScreen then
			if (C.hold or 0) > 0 then C.hold = C.hold - 1 return 'hold for the screenshot' end
			C.inScreen = false
			local x = C.screens[#C.screens]
			return popDone(('spells level %s (%s picks of %s)'):format(tostring(x.level), tostring(x.picks), x.list))
		end
		if onStack('CHARGEN_CHOOSE_SPELLS') then
			local lv, n = chargen.currentSpellLevelChoice, chargen.extraSpells
			local keys = {}
			for _, x in ipairs(chargen.choose_spell or {}) do keys[#keys + 1] = x.key .. (x.known and '*' or '') end
			table.sort(keys)
			local screen = { level = lv, picks = n, list = table.concat(keys, ','), doneBefore = doneClickable() }
			C.screens[#C.screens + 1] = screen
			-- as the menu: known rows cannot be clicked (the engine reads 'known' from the wrong stack slot)
			for i, x in ipairs(chargen.choose_spell or {}) do
				if (chargen.extraSpells or 0) <= 0 then break end
				if not x.known then pcall(cc, 'OnLearnMageSpellButtonClick', i) end
			end
			screen.left = chargen.extraSpells
			screen.done = doneClickable()
			C.inScreen = true
			if lv and lv > (C.cur.cls == 21 and 7 or 9) and not C.shots[C.cur.id] then C.shots[C.cur.id] = true C.hold = 2 S.status('SHOT classlv-picks-' .. C.cur.id .. '-' .. lv .. ' - keys') end
			return ('spells level %s: %s picks, list %s, picked'):format(tostring(lv), tostring(n), screen.list)
		end
		if onStack('CHARGEN_MEMORIZE_MAGE') then return popDone('memorize mage') end
		if onStack('CHARGEN_MEMORIZE_PRIEST') then return popDone('memorize priest') end
		return nil
	end
	local function known(book, lvl)
		local g = IEX_SpellLevels_Get(P(0))
		local e = g and g[book] and g[book][lvl]
		local t = {}
		for _, r in ipairs(e and e.known or {}) do t[#t + 1] = r end
		table.sort(t)
		return table.concat(t, ',')
	end
	local CASES = {
		{ id = 'CLERIC', cls = 3, al = 0x11, row = 'CLERIC', from = 16, rounds = {
			{ check = function() return known('priest', 8) == 'SPPR801,XLPRLS8', 'priest 8 ' .. known('priest', 8) end } } },
		{ id = 'DRUID', cls = 11, al = 0x22, row = 'DRUID', from = 16, rounds = {
			{ check = function() return known('priest', 8) == 'SPPR801,SPPR802,SPPR803,XLPRLS8', 'priest 8 ' .. known('priest', 8) end } } },
		{ id = 'SORC', cls = 19, al = 0x22, row = 'SORCERER', from = 19, rounds = {
			{ check = function(scr) local any10 = false for _, x in ipairs(scr) do if x.level == 10 then any10 = true end end
				return not any10 and known('mage', 10) == '', 'no level 10 screen, mage 10 [' .. known('mage', 10) .. ']' end },
			{ before = function() IEX_SpellList_Add(2, 10, 'XW10A') IEX_SpellList_Add(2, 10, 'XW10X') end,
			  check = function(scr) local s10 for _, x in ipairs(scr) do if x.level == 10 then s10 = x end end
				return s10 and s10.picks == 1 and s10.list == 'XW10A' and s10.left == 0 and s10.done and known('mage', 10) == 'XW10A',
					s10 and ('picks %s list %s left %s done %s; mage 10 [%s]'):format(tostring(s10.picks), s10.list, tostring(s10.left), tostring(s10.done), known('mage', 10)) or 'no level 10 screen' end },
			{ before = function() for _, n in ipairs({ 'B', 'C', 'D' }) do IEX_SpellList_Add(2, 10, 'XW10' .. n) end end,
			  check = function(scr) local s10 for _, x in ipairs(scr) do if x.level == 10 then s10 = x end end
				local k = known('mage', 10)
				local _, cnt = k:gsub(',', '')
				return s10 and s10.picks == 2 and s10.list == 'XW10A*,XW10B,XW10C,XW10D' and s10.done and cnt == 2,
					s10 and ('picks %s list %s done %s; mage 10 [%s]'):format(tostring(s10.picks), s10.list, tostring(s10.done), k) or 'no level 10 screen' end } } },
		{ id = 'SHAMAN', cls = 21, al = 0x22, row = 'SHAMAN', from = 17, rounds = {
			{ check = function(scr) local s8 for _, x in ipairs(scr) do if x.level == 8 then s8 = x end end
				return s8 and s8.picks == 2 and s8.list == 'SPPR801,SPPR802,SPPR803,XLPRLS8' and s8.done,
					s8 and ('picks %s list %s; priest 8 [%s]'):format(tostring(s8.picks), s8.list, known('priest', 8)) or 'no level 8 screen' end },
			{ check = function(scr) local s8 for _, x in ipairs(scr) do if x.level == 8 then s8 = x end end
				local k = known('priest', 8)
				local _, cnt = k:gsub(',', '')
				return s8 and s8.picks == 1 and cnt == 2, s8 and ('picks %s list %s; priest 8 [%s]'):format(tostring(s8.picks), s8.list, k) or 'no level 8 screen' end } } },
	}
	if MODE == 'prog' then
		-- install component "Spell slot progression" (tables written by WeiDU, prog/ovr in IEX-data), option left at 0
		local function slots(book, lvl)
			local g = IEX_SpellLevels_Get(P(0))
			local e = g and g[book] and g[book][lvl]
			return e and math.max(e.base or 0, e.count or 0) or 0
		end
		local function screensAt(scr, lvl) local r for _, x in ipairs(scr) do if x.level == lvl then r = x end end return r end
		add(function()
			local t = st()
			out(('status: %s; maxMage %s maxPriest %s'):format(stText(), tostring(t.maxMage), tostring(t.maxPriest)))
			check('IEX_PROGRESSION row turned the storage on', t.installed == true and tostring(t.why):find('IEX_PROGRESSION') ~= nil, t.why)
			check('levels: wizard 20, priest 20', t.maxMage == 20 and t.maxPriest == 20, tostring(t.maxMage) .. '/' .. tostring(t.maxPriest))
			return true
		end)
		CASES = {
			{ id = 'MAGE', cls = 1, al = 0x22, row = 'MAGE', from = 19, rounds = {
				{ check = function(scr)
					local extra = false for _, x in ipairs(scr) do if (x.level or 0) > 9 then extra = true end end
					return not extra and known('mage', 10) == '' and slots('mage', 10) > 0,
						('no pick past 9: %s, mage 10 [%s] slots %d'):format(tostring(not extra), known('mage', 10), slots('mage', 10)) end } } },
			{ id = 'CLERIC', cls = 3, al = 0x11, row = 'CLERIC', from = 19, rounds = {
				{ before = function() IEX_SpellList_Add(1, 9, 'XLPR9A') end,
				  check = function()
					return known('priest', 9) == 'XLPR9A' and known('priest', 8) == 'SPPR801,XLPRLS8' and slots('priest', 9) > 0,
						('priest 8 [%s], priest 9 [%s] slots %d'):format(known('priest', 8), known('priest', 9), slots('priest', 9)) end } } },
			{ id = 'SORC', cls = 19, al = 0x22, row = 'SORCERER', from = 21, rounds = {
				{ before = function()
					for _, n in ipairs({ 'A', 'B', 'C', 'D', 'X' }) do IEX_SpellList_Add(2, 10, 'XW10' .. n) end
					IEX_SpellList_Add(2, 11, 'XW11A')
				  end,
				  check = function(scr)
					local s10, s11 = screensAt(scr, 10), screensAt(scr, 11)
					local ok = s10 and s11 and s10.picks == 1 and s10.list == 'XW10A,XW10B,XW10C,XW10D' and s11.picks == 1 and s11.list == 'XW11A'
						and known('mage', 11) == 'XW11A' and slots('mage', 11) > 0
					return ok, ('level 10: %s; level 11: %s; mage 11 [%s] slots %d'):format(s10 and (s10.picks .. ' of ' .. s10.list) or 'none',
						s11 and (s11.picks .. ' of ' .. s11.list) or 'none', known('mage', 11), slots('mage', 11)) end } } },
		}
	end
	if MODE == 'hybrid' then
		-- bards / paladins / rangers past their tables (hyb/ovr: MXSPLBRD / PAL / RAN extended by IEX_EXTEND_SPELL_TABLE
		-- on the vanilla tables, IEXSPLVL IEX_PROGRESSION priest 17 / wizard 14): real level-ups to the first level of
		-- wizard 10 (bard) / priest 8 (paladin, ranger); new engine levels (bard 7, paladin / ranger 5) get engine slots;
		-- then book page, memorize, cast on the extra level.
		local function slots(book, lvl)
			local g = IEX_SpellLevels_Get(P(0))
			local e = g and g[book] and g[book][lvl]
			return e and math.max(e.base or 0, e.count or 0) or 0
		end
		local function engineSlots(book, idx)
			local ok, v = pcall(function()
				local f = book == 'mage' and 'm_memorizedSpellsLevelMage' or 'm_memorizedSpellsLevelPriest'
				return P(0).m_derivedStats[f]:get(idx).m_count
			end)
			return ok and v or ('n/a ' .. tostring(v))
		end
		local function ready(book, n, res)
			local g = IEX_SpellLevels_Get(P(0))
			local e = g and g[book] and g[book][n]
			local k = 0
			for _, m in ipairs(e and e.memorized or {}) do if m.resref == res and m.flags % 2 == 1 then k = k + 1 end end
			return k
		end
		local function after(book, lvl, res, screenName)
			return function()
				add(function()
					toWorld()
					local sp = P(0)
					if book == 'mage' then IEX_SpellLevels_AddKnown(sp, 'mage', lvl, res) end
					local ok = IEX_SpellLevels_Memorize(sp, book, lvl, res)
					check(C.cur.id .. ': memorize ' .. res .. ' on ' .. book .. ' ' .. lvl, ok and ready(book, lvl, res) == 1, dump(sp))
					pcall(function() e:SelectEngine(screenName == 'mage' and mageScreen or priestScreen) end)
					return true
				end)
				wait(1)
				add(function() pcall(Infinity_OnPortraitLClick, 0) return true end)
				wait(1)
				add(function() for _ = 1, lvl - 1 do pcall(IEXSP_Go, book, 1) end return true end)
				wait(1)
				add(function()
					check(C.cur.id .. ': ' .. book .. ' book page ' .. lvl, currentSpellLevel == lvl, tostring(currentSpellLevel))
					S.status('SHOT hybrid-book-' .. C.cur.id .. ' - keys')
					return true
				end)
				wait(4)
				add(function()
					toWorld()
					pcall(EEex_Action_QueueResponseStringOnAIBase, ('SpellRES("%s",Player2)'):format(res), P(0))
					S.left = 300
					return true
				end)
				local function waitCast()
					if ready(book, lvl, res) == 0 or S.left <= 0 then
						check(C.cur.id .. ': cast ' .. res .. ' from ' .. book .. ' ' .. lvl .. ' (copy used up)', ready(book, lvl, res) == 0, dump(P(0)))
						return true
					end
					S.left = S.left - 1
					table.insert(STEPS, S.si + 1, waitCast)
					return true
				end
				add(waitCast)
				wait(20)
			end
		end
		local function noExtraPick(scr) for _, x in ipairs(scr) do if (x.level or 0) > 9 then return false end end return true end
		CASES = {
			{ id = 'BARD', cls = 5, al = 0x22, row = 'BARD', from = 27, rounds = {
				{ check = function(scr)
					local e7 = engineSlots('mage', 6)
					return noExtraPick(scr) and slots('mage', 10) > 0 and type(e7) == 'number' and e7 > 0,
						('wizard 7 engine slots %s, wizard 10 slots %d, no pick past 9 %s'):format(tostring(e7), slots('mage', 10), tostring(noExtraPick(scr))) end } },
			  after = after('mage', 10, 'SPWI1001', 'mage') },
			{ id = 'PALADIN', cls = 6, al = 0x11, row = 'PALADIN', from = 22, rounds = {
				{ check = function()
					local e5 = engineSlots('priest', 4)
					return known('priest', 8) == 'SPPR801' and slots('priest', 8) > 0 and type(e5) == 'number' and e5 > 0,
						('priest 5 engine slots %s, priest 8 [%s] slots %d'):format(tostring(e5), known('priest', 8), slots('priest', 8)) end } },
			  after = after('priest', 8, 'SPPR801', 'priest') },
			{ id = 'RANGER', cls = 12, al = 0x12, row = 'RANGER', from = 21, rounds = {
				{ check = function()
					local e5 = engineSlots('priest', 4)
					return known('priest', 8) == 'SPPR801' and slots('priest', 8) > 0 and type(e5) == 'number' and e5 > 0,
						('priest 5 engine slots %s, priest 8 [%s] slots %d'):format(tostring(e5), known('priest', 8), slots('priest', 8)) end } },
			  after = after('priest', 8, 'SPPR801', 'priest') },
		}
		add(function()
			local t = st()
			check('IEX_PROGRESSION: storage on, wizard 14 / priest 17', t.installed == true and t.maxMage == 14 and t.maxPriest == 17,
				('%s %s/%s'):format(tostring(t.installed), tostring(t.maxMage), tostring(t.maxPriest)))
			return true
		end)
	end
	for _, c in ipairs(CASES) do
		add(function()
			C.cur = c
			toWorld()
			local sp = P(0)
			for _, f in ipairs({ 'm_typeAI', 'm_liveTypeAI', 'm_startTypeAI' }) do pcall(function() sp[f].m_Class = c.cls sp[f].m_Alignment = c.al end) end
			local b = sp.m_baseStats
			b.m_level1, b.m_level2, b.m_level3 = c.from, 0, 0
			b.m_mageSpecUpperWord, b.m_mageSpecialization = 0, 0x4000
			for _, f in ipairs({ 'm_STRBase', 'm_INTBase', 'm_WISBase', 'm_DEXBase', 'm_CONBase', 'm_CHRBase' }) do pcall(function() b[f] = 18 end) end
			b.m_xp = xpFor(c.row, c.from)
			pcall(IEX_SpellLevels_Clear, sp)
			refresh(sp)
			c.round = 0
			out(('%s: class %d level %d, xp %d'):format(c.id, c.cls, c.from, b.m_xp))
			return true
		end)
		wait(4)
		for ri, r in ipairs(c.rounds) do
			add(function()
				if r.before then r.before() end
				local sp = P(0)
				giveXP(sp, xpFor(c.row, c.from + ri) - sp.m_baseStats.m_xp)
				C.screens, C.hlaOpened, C.ticks, C.idle, C.opened, C.inScreen = {}, false, 0, 0, false, false
				return true
			end)
			wait(4)
			local function drive()
				if not C.opened then
					if not C.selected then toWorld() pcall(function() e:SelectEngine(characterScreen) end) C.selected = true table.insert(STEPS, S.si + 1, drive) return true end
					C.selected = false
					local okC, clk = pcall(function() return characterScreen:IsLevelUpButtonClickable() end)
					if not (okC and clk) then check(c.id .. ' round ' .. ri .. ': level-up button', false, tostring(clk)) toWorld() return true end
					local ok, err = pcall(function() characterScreen:OnLevelUpButtonClick() end)
					if not ok then check(c.id .. ' round ' .. ri .. ': level-up opens', false, err) toWorld() return true end
					C.opened = true
					table.insert(STEPS, S.si + 1, drive)
					return true
				end
				C.ticks = C.ticks + 1
				local st2 = panelStep()
				if st2 then out('   ' .. c.id .. ': ' .. st2) C.idle = 0 else C.idle = C.idle + 1 end
				if C.idle >= 3 or C.ticks > 40 then
					check(c.id .. ' round ' .. ri .. ': level-up panels finish', C.ticks <= 40, 'ticks ' .. C.ticks)
					toWorld()
					return true
				end
				table.insert(STEPS, S.si + 1, drive)
				return true
			end
			add(drive)
			wait(2)
			add(function()
				local lv = P(0).m_baseStats.m_level1
				local levels = {}
				for _, x in ipairs(C.screens) do levels[#levels + 1] = tostring(x.level) .. ':' .. tostring(x.picks) end
				out(('   %s round %d: level %d, pick screens [%s], %s'):format(c.id, ri, lv, table.concat(levels, ' '), stText()))
				check(c.id .. ' round ' .. ri .. ': level ' .. (c.from + ri), lv == c.from + ri, lv)
				local ok, detail = r.check(C.screens)
				check(c.id .. ' round ' .. ri, ok, detail)
				return true
			end)
		end
		if c.after then c.after() end
	end
	add(function()
		local t = st()
		out(('status: classSites %s autoLearned %s picksOpened %s'):format(tostring(t.classSites), tostring(t.autoLearned), tostring(t.picksOpened)))
		check('class call sites hooked', (t.classSites or 0) >= 9, tostring(t.classSites))
		return true
	end)
else
	add(function() out('status: ' .. stText()) check('Player1 has no extra level', dump(P(0)) == 'nil', dump(P(0))) return true end)
	save()
	add(function() out('status after save: ' .. stText()) return true end)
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
