--[[
Extra Spell Levels probe (tools/spelllevels/run_linux.sh; docs/SPELL_LEVELS.md). Our own code. One game session:
  SP_MODE = 'save' (option on, "SPAG" save): Player1 gets priest level 8 (SPPR701 known, 2/2 slots, 2 memorized, one
    of them cast) and wizard level 10 (SPWI901 known, 1/1 slot, memorized) through the IEX_SpellLevels_* API; MERLIN is
    created (stock CRE with an innate record at level 6: guarded); quick save (SaveGame(9)).
  SP_MODE = 'load' (option on, that quick save): Player1's extra levels are back, exactly; quick save again.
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
elseif MODE == 'prot' then
	-- Level protections (John's choice A): Player2 gets op102 "immunity to spell level 9"; STR +1 effects of spell
	-- level 10 / 9 / 8 come from Player1. Option on: level 10 is checked as 9 (blocked); off: it goes through.
	local on = SP_OPTION == 1
	local function str() return EEex_Sprite_GetStat(P(1), 36) end
	local function hit(level)
		IEX_ApplyEffect(P(1), { effectID = 44, effectAmount = 1, dwFlags = 0, durationType = 0, duration = 600,
			targetType = 2, spellLevel = level, sourceID = P(0).m_id, noSave = 1 })
	end
	add(function()
		out('status: ' .. stText() .. '; protectionSites ' .. tostring(st().protectionSites))
		if on then check('CheckAdd call sites hooked', (st().protectionSites or 0) == 2, tostring(st().protectionSites)) end
		S.str0 = str()
		IEX_ApplyEffect(P(1), { effectID = 102, effectAmount = 9, dwFlags = 0, durationType = 0, duration = 600,
			targetType = 1, sourceID = P(1).m_id })
		return true
	end)
	wait(1)
	add(function() hit(8) return true end)
	wait(1)
	add(function()
		S.str1 = str()
		check('level 8 goes through op102 level 9', S.str1 == S.str0 + 1, ('%s -> %s'):format(S.str0, S.str1))
		hit(9)
		return true
	end)
	wait(1)
	add(function()
		S.str2 = str()
		check('level 9 blocked by op102 level 9', S.str2 == S.str1, ('%s -> %s'):format(S.str1, S.str2))
		hit(10)
		return true
	end)
	wait(1)
	add(function()
		local s3 = str()
		if on then
			check('option on: level 10 checked as 9 (blocked)', s3 == S.str2, ('%s -> %s'):format(S.str2, s3))
			check('clamp counted', (st().protectionClamped or 0) >= 1, tostring(st().protectionClamped))
		else
			check('option off: level 10 goes through (engine as before)', s3 == S.str2 + 1, ('%s -> %s'):format(S.str2, s3))
		end
		return true
	end)
elseif MODE == 'hla' then
	-- IEXHLA.2DA MODE 1 in override (SP_OVERRIDE; option 'Extra Spell Levels' left at 0: the file turns it on).
	-- Player2 (Imoen, thief -> mage dual) gets 6M XP and levels up through the real level up screens: the wizard HLA
	-- spells picked go to wizard level 10 in IEX storage; slots per pick (SLOTS 1) or from MXSPLWIZ column 10 (SLOTS 0).
	local function shot(name) S.status('SHOT ' .. name .. ' - keys') end
	local function onStack(m) local ok, r = pcall(Infinity_IsMenuOnStack, m) return ok and r end
	local function g(f, ...) local ok, r = pcall(f, ...) if ok then return r end return nil end
	local slotsMode
	add(function()
		local t = st()
		slotsMode = t.hlaSlots
		out(('status: %s; hlaMode %s hlaSlots %s hlaSites %s maxMage %s maxPriest %s'):format(stText(), tostring(t.hlaMode),
			tostring(t.hlaSlots), tostring(t.hlaSites), tostring(t.maxMage), tostring(t.maxPriest)))
		check('IEXHLA.2DA MODE 1 turned the storage on', t.installed == true and t.hlaMode == 1, t.why)
		check('HLA call site hooked', (t.hlaSites or 0) == 1, tostring(t.hlaSites))
		check('levels: wizard 10, priest 8', t.maxMage == 10 and t.maxPriest == 8, tostring(t.maxMage) .. '/' .. tostring(t.maxPriest))
		check('Player2 has no extra level yet', dump(P(1)) == 'nil', dump(P(1)))
		-- Imoen is a single-class thief in this save: made a level 17 mage (wizard HLA table LUMA0) for the test
		local sp = P(1)
		for _, f in ipairs({ 'm_typeAI', 'm_liveTypeAI', 'm_startTypeAI' }) do pcall(function() sp[f].m_Class = 1 end) end
		pcall(function() sp.m_baseStats.m_level1 = 17 sp.m_baseStats.m_xp = 3000000 end)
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
		if S.lvSteps > 40 then check('level up finished in 40 steps', false, 'menus still open') return true end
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
				shot('hla-list')
			elseif not S.hlaPicked then
				S.hlaPicked = true
				-- spells first (each pick refreshes chargen.HLAs / numHLAs), then anything left, until no pick remains
				for _ = 1, 30 do
					if (tonumber(chargen.numHLAs) or 0) <= 0 then break end
					local pick, spell
					for i, h in ipairs(chargen.HLAs or {}) do
						local r = tostring(h.resref or ''):upper()
						if h.canAdd and (r:find('^SPWI9') or r:find('^SPPR7')) then pick, spell = i, r break end
					end
					if not pick then for i, h in ipairs(chargen.HLAs or {}) do if h.canAdd then pick = i break end end end
					if not pick then break end
					pcall(function() createCharScreen:OnHLAButtonClick(pick, 1) end)
					if spell then S.picked[#S.picked + 1] = spell end
				end
				out('picked HLA spells: ' .. table.concat(S.picked, ',') .. ', picks left ' .. tostring(chargen.numHLAs))
			else
				pcall(function() createCharScreen:OnDoneButtonClick() end)
			end
		elseif onStack('CHARGEN_CHOOSE_SPELLS') then
			if not g(function() return createCharScreen:IsDoneButtonClickable() end) then
				for i, v in ipairs(chargen.choose_spell or {}) do
					if v.enabled and not v.known then pcall(function() createCharScreen:OnLearnMageSpellButtonClick(i) end) break end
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
		if slotsMode == 1 then
			check('SLOTS 1: one wizard 10 slot per wizard HLA spell', d:find(('mage10 k%%[[^%%]]*%%] s%d/%d'):format(wiz, wiz)) ~= nil, d)
		else
			pcall(IEX_SpellLevels_RefreshSlots, P(1))
			d = dump(P(1))
			check('SLOTS 0: wizard 10 slots from MXSPLWIZ column 10', d:find('mage10 k%[[^%]]*%] s[1-9]') ~= nil, d)
		end
		pcall(function() e:SelectEngine(worldScreen) end)
		return true
	end)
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
