--[[
Free Kits / Free Dual Class in-game probe (tools/freekits, docs/FREE_KITS.md). Our own code. The runner prepends
FK_MODE and FK_OPT (the value of Baldur.lua [IEX] 'Free Kits' and 'Free Dual Class' for this run).

Every run: the multiclass module state (IEX_Multiclass(), IEX_Features.multiclass, IEX_Multiclass_GetOption).
FK_MODE 'gnome':   New Game, chargen driven through createCharScreen: gnome (race 6) mage (class 1). The kit panel
                   list is written; "no kit" (id 0) is picked when listed. Chargen is finished, the game starts, and
                   Player1's kit and class are written (0x4000 = true class, no school).
FK_MODE 'fighter': New Game, human fighter: the kit panel list is written (DWARVEN_DEFENDER is KITLIST row 34). Stops
                   at the kit panel.
FK_MODE 'dual':    loads the "FREEKITS" save; Player1 becomes a true neutral human fighter level 7 with the Barbarian kit (base
                   stats written directly, abilities 18); character screen: IsDualClassButtonClickable(); when it is,
                   the dual-class panel's class list is written and the dual-class to cleric is done; then class,
                   levels and kit are written.
FK_MODE 'bard' / 'sorcerer' / 'shaman' (milestone c): true neutral fighter 7, option 1: the list holds bard, sorcerer
                   and shaman; the dual-class spell panel (when the class learns spells at level 1) picks them; the
                   known spells (wizard book, priest book for the shaman) are written and checked.
FK_MODE 'paladinsrc' / 'sorcsrc' (milestone d): lawful good paladin 7 -> fighter; true neutral sorcerer 7 (3 known
                   wizard spells) -> cleric, book kept.
FK_MODE 'magebard' / 'bardmage': true neutral mage 7 -> bard, bard 7 -> mage (MAGE_BARD, one wizard book): the old
                   class's 3 known spells are kept and the new class's 2 picks are known.
FK_MODE 'bardgen':  New Game, human bard, no kit: the spell count of the chargen spell panel is compared with the free
                   dual-class bard's (IEX_FreeDual_SpellCount(5)). Every step2 mode also levels up after the 5000 XP:
                   only the new class may gain levels.
FK_MODE 'mageshaman': true neutral human mage 7 who knows SPWI112, SPWI105 (level 1) and SPWI211 (level 2) ->
                   shaman (SHAMAN_MAGE): the wizard book is kept through the spell panel.
FK_MODE 'paladinkit': as 'paladin' with option 1, and the Kit button (IEXFD) picks INQUISITOR: LOCALS IEXMCKIT2 =
                   its KITLIST row, CRE kit unchanged.
FK_MODE 'paladin' / 'monk' (step 2, docs/FREE_DUAL_STEP2.md): as 'dual' but lawful good, no kit; the dual-class
                   list must hold paladin (6) and monk (20) with the option only; with it, the dual-class into the
                   mode's class is done and class (IEX FIGHTER_PALADIN / FIGHTER_MONK), levels 7/1, XP 0, LOCALS
                   IEXDUAL = 2 are written; then 5000 XP are given (op104) and only the new class may gain levels.
FK_MODE 'humanmulti' (free rules, docs/FREE_KITS.md): New Game, human: the class panel lists FIGHTER_MAGE (7) only
                   with Free Races (FK_OPT = Baldur.lua [IEX] 'Multiclass Races'); stops there.
FK_MODE 'extmulti' / 'redual' (extended dual-class, docs/FREE_DUAL_EXT.md; FK_OPT = 'Extended Dual Class'): Player1
                   becomes a true neutral human vanilla FIGHTER_MAGE 7/6 (extmulti) or a vanilla dual-class fighter 7 ->
                   mage 8 (redual: class 7, CRE flag original fighter 0x8); the dual-class button and list (druid 11)
                   follow the option; with it, druid is taken: class FIGHTER_DRUID_MAGE, fighter and mage keep their
                   levels, druid 1, XP 0, LOCALS IEXDUAL 2 / IEXDUAL2 1; after 5000 XP and a level-up only druid
                   advances.
FK_MODE 'intomulti' (extended, dual-class into a multiclass; FK_OPT = 'Extended Dual Class'): a true neutral human
                   fighter 7; the dual-class list holds DRUID_MAGE (42) only with the option; with it, DRUID_MAGE is
                   taken (the mage's spell panel runs): class FIGHTER_DRUID_MAGE, fighter 7, druid 1, mage 1, XP 0,
                   LOCALS IEXDUAL 2 / IEXDUAL2 0; after 5000 XP and a level-up druid and mage advance, fighter stays 7.
Output: IEX/freekits_out.txt (values, PASS / FAIL lines), status IEX/freekits_status.txt. The runner sends F11
(background key events) while the status ends with "- keys"; every F11 runs one driver step. Never saves.
--]]

FK = FK or {}
local S = FK
S.lines = S.lines or {}
S.state = S.state or 'boot'
S.passes = S.passes or 0
S.fails = S.fails or 0

local function writeFile(name, text)
	if IEX_WriteFile then return IEX_WriteFile(name, text) end
	return false
end
function S.status(s)
	if IEX_Log then pcall(IEX_Log, '[FK] ' .. tostring(s)) end
	pcall(writeFile, 'freekits_status.txt', tostring(s) .. '\n')
end
function S.flush() pcall(writeFile, 'freekits_out.txt', table.concat(S.lines, '\n') .. '\n') end
local function out(s) S.lines[#S.lines + 1] = s pcall(IEX_Log, '[FK] ' .. s) S.flush() end
local function check(label, ok, detail)
	if ok then S.passes = S.passes + 1 else S.fails = S.fails + 1 end
	out((ok and 'PASS ' or 'FAIL ') .. label .. (detail and (' (' .. tostring(detail) .. ')') or ''))
end
local function finish()
	out(('summary: %d pass, %d fail'):format(S.passes, S.fails))
	S.state = 'done'
	S.status('DONE ' .. S.passes .. ' pass ' .. S.fails .. ' fail')
end

local function P(i) return EEex_Sprite_GetInPortrait(i) end
local function try(f, ...) local ok, v = pcall(f, ...) if ok then return v end return 'error: ' .. tostring(v) end
local function stat(sp, id) local ok, v = pcall(EEex_Sprite_GetStat, sp, id) return ok and v or nil end
local function kitOf(sp)
	local ok, k = pcall(function()
		return sp.m_baseStats.m_mageSpecUpperWord * 0x10000 + sp.m_baseStats.m_mageSpecialization
	end)
	return ok and k or nil
end
local function describe(tag)
	local sp = P(0)
	if not sp then out(tag .. ': no Player1') return end
	local kit = kitOf(sp)
	out(('%s: align=0x%X class=%s race=%s kit=0x%X level1=%s level2=%s level3=%s LEVEL=%s LEVEL2=%s xp=%s flags=0x%X'):format(tag,
		tonumber(try(function() return sp.m_typeAI.m_Alignment end)) or -1,
		try(function() return sp.m_typeAI.m_Class end), try(function() return sp.m_typeAI.m_Race end), kit or -1,
		try(function() return sp.m_baseStats.m_level1 end), try(function() return sp.m_baseStats.m_level2 end),
		try(function() return sp.m_baseStats.m_level3 end), tostring(stat(sp, 34)), tostring(stat(sp, 68)),
		try(function() return sp.m_baseStats.m_xp end), tonumber(try(function() return sp.m_baseStats.m_flags end)) or -1))
	return sp, kit
end

local function moduleInfo()
	local i = IEX_Multiclass and IEX_Multiclass() or {}
	out(('IEX_Multiclass: installed=%s sites=%s classes=%s refused=%s why=%s'):format(tostring(i.installed),
		tostring(i.sites), tostring(i.classes), tostring(i.refused), tostring(i.why)))
	local feat = IEX_Features and IEX_Features.multiclass
	local kits = IEX_Multiclass_GetOption and IEX_Multiclass_GetOption('kits')
	local dual = IEX_Multiclass_GetOption and IEX_Multiclass_GetOption('dual')
	out(('IEX_Features.multiclass=%s GetOption kits=%s dual=%s (FK_OPT=%s)'):format(tostring(feat), tostring(kits),
		tostring(dual), tostring(FK_OPT)))
	check('multiclass module installed (IEX_Features.multiclass > 0)', type(feat) == 'number' and feat > 0, feat)
	check('GetOption(kits) = ' .. FK_OPT, kits == FK_OPT, kits)
	if FK_MODE == 'extmulti' or FK_MODE == 'redual' or FK_MODE == 'intomulti' then
		local de = IEX_Multiclass_GetOption and IEX_Multiclass_GetOption('dualext')
		check('GetOption(dualext) = ' .. FK_OPT, de == FK_OPT, de)
	elseif FK_MODE == 'humanmulti' then
		local r = IEX_Multiclass_GetOption and IEX_Multiclass_GetOption('races')
		check('GetOption(races) = ' .. FK_OPT, r == FK_OPT, r)
	else
		check('GetOption(dual) = ' .. FK_OPT, dual == FK_OPT, dual)
	end
	check('IEX_FreeKits_Rebuild defined', type(IEX_FreeKits_Rebuild) == 'function')
end

-- Chargen driver (as tools/kitlimit/probe/klt_body.lua) ------------------------------------------------------

local RACE = FK_MODE == 'gnome' and 6 or 1
local CLASS = FK_MODE == 'gnome' and 1 or FK_MODE == 'bardgen' and 5 or 2
if FK_MODE == 'humanmulti' then CLASS = 2 end

local function onStack(name) local ok, r = pcall(Infinity_IsMenuOnStack, name) return ok and r end
local function cc(method, ...) local f = createCharScreen[method] return f(createCharScreen, ...) end
local function doneClickable() local ok, r = pcall(cc, 'IsDoneButtonClickable') return ok and r end
local function popDone(what)
	if not doneClickable() then return what .. ': done not clickable' end
	Infinity_PopMenu()
	cc('OnDoneButtonClick')
	return what .. ': done'
end
local function pick(list, test)
	for i, e in ipairs(list or {}) do
		local okName, name = pcall(Infinity_FetchString, e.name)
		if test(e, okName and name or '') then return i, e end
	end
end
local function listText(list)
	local parts = {}
	for _, e in ipairs(list or {}) do
		local okName, name = pcall(Infinity_FetchString, e.name)
		parts[#parts + 1] = tostring(e.id) .. '=' .. (okName and tostring(name) or '?')
	end
	return table.concat(parts, ', ')
end
local function hasId(list, id) for _, e in ipairs(list or {}) do if e.id == id then return true end end return false end

local function kitPanel()
	local list = chargen.kit or {}
	S.kitPanelSeen = true
	if FK_MODE == 'bardgen' then
		local _, e0 = pick(list, function(x) return x.id == 0 end)
		if e0 then cc('OnKitSelectButtonClick', 0) end
		return popDone('bard: no kit')
	end
	out(('kit panel: %d entries: %s'):format(#list, listText(list)))
	if FK_MODE == 'gnome' then
		if FK_OPT == 1 then
			check('gnome mage: kit panel has 10 entries', #list == 10, #list)
			check('gnome mage: no kit (0) listed', hasId(list, 0))
			check('gnome mage: ABJURER (22) listed', hasId(list, 22))
			local i0 = pick(list, function(e) return e.id == 0 end)
			local okN, n0 = pcall(Infinity_FetchString, i0 and list[i0].name)
			check('gnome mage: no-kit entry named Mage', okN and n0 == 'Mage', tostring(n0))
		else
			check('gnome mage, option off: Illusionist only', #list == 1 and hasId(list, 26), #list)
		end
		local i = pick(list, function(e) return e.id == 0 end)
		if not i then i = 1 end
		local e = list[i]
		currentChargenKit = i
		cc('OnKitSelectButtonClick', e.id)
		out('picked kit id ' .. tostring(e.id))
		return popDone('kit ' .. tostring(e.id))
	end
	-- fighter: the list is the result
	if FK_OPT == 1 then
		check('human fighter: DWARVEN_DEFENDER (34) listed', hasId(list, 34))
	else
		check('human fighter, option off: no DWARVEN_DEFENDER (34)', not hasId(list, 34))
	end
	finish()
	return 'kit list written'
end

local function profs()
	for _ = 1, 20 do
		if doneClickable() then break end
		for _, p in ipairs(chargen.proficiency or {}) do pcall(cc, 'OnProficiencyPlusMinusButtonClick', p.id, true) end
	end
end

local CG = {
	{ 'CHARGEN_DIFFICULTY', function()
		Infinity_PopMenu()
		cc('AcceptCharacter', currentDifficulty or 3)
		return 'difficulty: accept'
	end },
	{ 'CHARGEN_NAME', function()
		charNameEdit = 'Kit Tester'
		return popDone('name')
	end },
	{ 'CHARGEN_HATEDRACE', function()
		local e = chargen.hatedRace and chargen.hatedRace[1]
		if e then cc('OnRacialEnemySelectButtonClick', e.id) end
		return popDone('hated race')
	end },
	{ 'CHARGEN_CUSTOMSOUNDS', function() return popDone('sounds') end },
	{ 'CHARACTER_COLOR', function()
		cc('OnDoneButtonClick')
		Infinity_PopMenu('CHARACTER_COLOR', 0, 0)
		return 'colors: done'
	end },
	{ 'CHARGEN_PORTRAIT', function() return popDone('portrait') end },
	{ 'CHARGEN_CHOOSE_SPELLS', function()
		if FK_MODE == 'bardgen' then
			-- vanilla bard at level 1: the spells it must learn (chargen.extraSpells is what is still to pick, and
			-- autopickMageSpells may have picked already), compared with the free dual-class bard's count
			for i = 1, 24 do if doneClickable() then break end pcall(cc, 'OnLearnMageSpellButtonClick', i) end
			local picked = 0
			for _, x in ipairs(chargen.choose_spell or {}) do if x.enabled then picked = picked + 1 end end
			-- a New Game (SoA) bard does not start at level 1: the same formula (MXSPLBRD cell by position + 1,
			-- GetBardExtraSpells) at its own level is what the free dual-class bard uses at level 1
			local lvl, xp, how = nil, nil, 'unread'
			local okL, errL = pcall(function()
				local c = IEX_Multiclass_Creation()
				local sp = EEex_GameObject_Get(c.sprite)
				lvl, xp = sp.m_derivedStats.m_nLevel1, sp.m_baseStats.m_xp
				how = 'sprite ' .. tostring(c.sprite) .. ' base level ' .. tostring(sp.m_baseStats.m_level1)
			end)
			if not okL then how = tostring(errL) end
			out(('bard at the spell panel: level %s xp %s (%s)'):format(tostring(lvl), tostring(xp), how))
			lvl = lvl or 1
			local t = EEex_Resource_Load2DA('MXSPLBRD')
			local cell = t and tonumber(t:getAtPoint(0, lvl - 1)) or 0
			local want = cell + 1
			out(('bard level %s at creation, MXSPLBRD cell %d, free dual count at level 1 = %s'):format(tostring(lvl), cell,
				tostring(IEX_FreeDual_SpellCount and IEX_FreeDual_SpellCount(5))))
			out(('vanilla bard level 1: picked=%d left=%s entries=%d done=%s, free dual count=%s'):format(picked,
				tostring(chargen.extraSpells), #(chargen.choose_spell or {}), tostring(doneClickable()), tostring(want)))
			check('vanilla bard learns MXSPLBRD + 1 spells, the free dual bard\'s formula', doneClickable() and picked == want,
				picked .. ' vs ' .. tostring(want))
			finish()
			return 'bard spells compared'
		end
		for i = 1, 12 do
			if doneClickable() then break end
			pcall(cc, 'OnLearnMageSpellButtonClick', i)
		end
		return popDone('spells')
	end },
	{ 'CHARGEN_MEMORIZE_MAGE', function()
		for i = 1, 12 do
			if doneClickable() then break end
			pcall(cc, 'OnMemorizeMageSpellButtonClick', i, 1)
		end
		return popDone('memorize')
	end },
	{ 'CHARGEN_PROFICIENCIES', function() profs() return popDone('proficiencies') end },
	{ 'CHARGEN_ABILITIES', function()
		pcall(cc, 'OnCheatyMcCheaterson')
		return popDone('abilities')
	end },
	{ 'CHARGEN_ALIGNMENT', function()
		if not S.kitPanelSeen and not S.noPanelNoted and FK_MODE ~= 'bardgen' then
			S.noPanelNoted = true
			out('kit panel: not shown (alignment step reached)')
			if FK_MODE == 'gnome' then
				check('gnome mage: kit panel shown', FK_OPT == 0, 'no panel')
			else
				check('human fighter: kit panel shown', false, 'no panel')
			end
		end
		local tried = {}
		for i, a in ipairs(chargen.alignment or {}) do
			currentChargenAlignment = i
			pcall(cc, 'OnAlignmentSelectButtonClick', a.id)
			tried[#tried + 1] = tostring(a.id)
			if doneClickable() then break end
		end
		return popDone('alignment (' .. table.concat(tried, ' ') .. ')')
	end },
	{ 'CHARGEN_KIT', kitPanel },
	{ 'CHARGEN_CLASS', function()
		out('class list: ' .. listText(chargen.class))
		if FK_MODE == 'humanmulti' then
			check('human: FIGHTER_MAGE (7) listed ' .. (FK_OPT == 1 and 'with' or 'only with') .. ' Free Races',
				hasId(chargen.class, 7) == (FK_OPT == 1), listText(chargen.class))
			finish()
			return 'class list written'
		end
		local _, e = pick(chargen.class, function(x) return x.id == CLASS end)
		if e then cc('OnClassSelectButtonClick', e.id) end
		return popDone('class ' .. CLASS)
	end },
	{ 'CHARGEN_RACE', function()
		local _, e = pick(chargen.races, function(x) return x.id == RACE end)
		if e then cc('OnRaceSelectButtonClick', e.id) end
		return popDone('race ' .. RACE)
	end },
	{ 'CHARGEN_GENDER', function()
		cc('OnGenderSelectButtonClick', 1)
		return popDone('gender')
	end },
}

local function chargenStep()
	for _, m in ipairs(CG) do
		if onStack(m[1]) then return m[2]() end
	end
	if onStack('CHARGEN') then
		if cc('IsChargenComplete') then
			cc('AcceptCharacter', -1)
			return 'accept'
		end
		cc('OnMenuButtonClick')
		return 'menu (step ' .. tostring(cc('GetCurrentStep')) .. ')'
	end
	return nil
end

-- World ------------------------------------------------------------------------------------------------------

local function toWorld()
	pcall(function() if e:GetActiveEngine() ~= worldScreen then e:SelectEngine(worldScreen) end end)
end

local function gnomeWorld()
	local _, kit = describe('gnome mage after chargen')
	if FK_OPT == 1 then
		check('gnome mage no kit stays 0x4000', kit == 0x4000, kit and ('0x%X'):format(kit))
	else
		check('gnome mage, option off: Illusionist 0x400 (KITLIST row 26 KITIDS)', kit == 0x400, kit and ('0x%X'):format(kit))
	end
end

local STEP2 = { paladin = { id = 6, name = 'FIGHTER_PALADIN' }, monk = { id = 20, name = 'FIGHTER_MONK' },
	paladinkit = { id = 6, name = 'FIGHTER_PALADIN', kit = 'INQUISITOR' },
	bard = { id = 5, name = 'FIGHTER_BARD', tn = true, book = 'mage' },
	sorcerer = { id = 19, name = 'FIGHTER_SORCERER', tn = true, book = 'mage' },
	shaman = { id = 21, name = 'FIGHTER_SHAMAN', tn = true, book = 'priest' },
	mageshaman = { id = 21, name = 'SHAMAN_MAGE', tn = true, book = 'priest', from = 1 },
	paladinsrc = { id = 2, name = 'FIGHTER_PALADIN', from = 6 },
	sorcsrc = { id = 3, name = 'CLERIC_SORCERER', tn = true, from = 19 },
	magebard = { id = 5, name = 'MAGE_BARD', tn = true, book = 'mage', from = 1 },
	bardmage = { id = 1, name = 'MAGE_BARD', tn = true, book = 'mage', from = 5 } }
-- extended dual-class: a two-class source (vanilla FIGHTER_MAGE 7) into druid
local EXT = { extmulti = { id = 11, name = 'FIGHTER_DRUID_MAGE', tn = true, from = 7, ext = true, levels = { 7, 6 }, flag = 0 },
	redual = { id = 11, name = 'FIGHTER_DRUID_MAGE', tn = true, from = 7, ext = true, levels = { 7, 8 }, flag = 0x8 } }
-- extended dual-class into a multiclass: fighter 7 into DRUID_MAGE (42); the mage's spell panel runs
EXT.intomulti = { id = 42, name = 'FIGHTER_DRUID_MAGE', tn = true, into = true, book = 'mage', spellId = 1 }
for k, v in pairs(EXT) do STEP2[k] = v end
local BOOK_FROM = { [1] = true, [5] = true, [19] = true, [7] = true }  -- sources given MAGE_BOOK (7: extmulti, redual)
local step2 = STEP2[FK_MODE]
local ext = step2 and step2.ext
local into = step2 and step2.into
local FROM = step2 and step2.from or 2
local FLAG = { [1] = 0x10, [2] = 0x8 }
local MAGE_BOOK = { { 0, 'SPWI112' }, { 0, 'SPWI105' }, { 1, 'SPWI211' } }  -- kept by a mage -> shaman

local function dualSetup()
	local sp = P(0)
	if not sp then check('Player1 exists', false) return end
	describe('dual: Player1 as saved')
	pcall(function() Infinity_OnPortraitLClick(0) end)
	for _, f in ipairs({ 'm_typeAI', 'm_liveTypeAI', 'm_startTypeAI' }) do
		-- true neutral: the dual-class panel lists druid only for a neutral character (druid alignment rule)
		local align = (step2 and not step2.tn) and 0x11 or 0x22
		pcall(function() sp[f].m_Class = FROM sp[f].m_Race = 1 sp[f].m_Alignment = align end)
	end
	local b = sp.m_baseStats
	pcall(function() b.m_race = 1 end)
	b.m_level1, b.m_level2, b.m_level3 = 7, 0, 0
	if ext then
		b.m_level1, b.m_level2 = step2.levels[1], step2.levels[2]
		pcall(function() b.m_flags = (tonumber(b.m_flags) or 0) - (tonumber(b.m_flags) or 0) % 0x200 + step2.flag end)
	end
	b.m_xp = 70000
	if step2 then
		b.m_mageSpecUpperWord, b.m_mageSpecialization = 0, 0x4000  -- true class
	else
		b.m_mageSpecUpperWord, b.m_mageSpecialization = 0x4000, 0  -- BARBARIAN, KITLIST row 31 KITIDS 0x40000000
	end
	for _, f in ipairs({ 'm_STRBase', 'm_INTBase', 'm_WISBase', 'm_DEXBase', 'm_CONBase', 'm_CHRBase' }) do
		pcall(function() b[f] = 18 end)
	end
	pcall(function() b.m_STRExtraBase = 0 end)
	if BOOK_FROM[FROM] then
		for _, e in ipairs(MAGE_BOOK) do pcall(IEX_FreeDual_AddKnownMage, sp.m_id, e[2], e[1]) end
	end
	-- any effect makes the engine rebuild the derived stats from the base stats
	pcall(EEex_GameObject_ApplyEffect, sp, { effectID = 0, durationType = 0, duration = 1, effectAmount = 0,
		sourceID = sp.m_id, sourceTarget = sp.m_id })
end

local function dualOpen()
	local sp = describe('dual: Player1 set up')
	if not sp then return end
	out('selected: ' .. tostring(try(EEex_Sprite_GetSelectedID)) .. ' Player1 id ' .. tostring(sp.m_id))
	pcall(function() e:SelectEngine(characterScreen) end)
	S.openAt = S.worldTick
end

local function dualClick()
	local okC, clickable = pcall(function() return characterScreen:IsDualClassButtonClickable() end)
	out(('IsDualClassButtonClickable: %s %s'):format(tostring(okC), tostring(clickable)))
	if ext then
		check('two classes: dual-class button clickable ' .. (FK_OPT == 1 and 'with' or 'only with') .. ' the option',
			okC and clickable == (FK_OPT == 1), clickable)
	elseif step2 then
		check('fighter 7: dual-class button clickable', okC and clickable == true, clickable)
	elseif FK_OPT == 1 then
		check('Barbarian: dual-class button clickable with the option', okC and clickable == true, clickable)
	else
		check('Barbarian: dual-class button not clickable without the option', okC and clickable == false, clickable)
	end
	if okC and clickable then
		local ok, err = pcall(function() characterScreen:OnDualClassButtonClick() end)
		out('dual-class opened: ' .. (ok and 'ok' or tostring(err)))
		S.dual = ok
	end
end

local function dualStep()
	if onStack('CHARGEN_CLASS') then
		local list = chargen.class or {}
		out('dual-class panel class list: ' .. listText(list))
		local ids = {}
		for _, x in ipairs(list) do ids[#ids + 1] = x.id end
		table.sort(ids)
		local want = 3
		if step2 then
			-- no thief: a thief cannot be lawful good (ALIGNMNT)
			-- sorcerer has no alignment rule; bard and shaman need a neutral alignment
			local expect = FK_OPT == 1 and '1,3,6,19,20' or '1,3'
			if step2.tn then expect = FK_OPT == 1 and '1,3,4,5,11,19,21' or '1,3,4,11' end
			if FROM == 1 then expect = FK_OPT == 1 and '2,3,4,5,21' or '2,3,4' end
			if into then
				expect = nil
				check('fighter: dual-class list holds DRUID_MAGE (42) ' .. (FK_OPT == 1 and 'with' or 'only with') .. ' the option',
					hasId(list, 42) == (FK_OPT == 1), table.concat(ids, ','))
			elseif ext then
				expect = nil
				check('two-class source: dual-class list holds druid (11)', hasId(list, 11), table.concat(ids, ','))
			elseif FROM ~= 1 and FROM ~= 2 then
				-- milestone (d): the engine offers nothing; the list must hold the target (logged in full above)
				local has = false
				for _, x in ipairs(ids) do if x == step2.id then has = true end end
				expect = nil
				check(('class %d source: dual-class list holds %d'):format(FROM, step2.id), (FK_OPT == 1) == has, table.concat(ids, ','))
			end
			if expect then
				check('dual-class list = ' .. expect, table.concat(ids, ',') == expect, table.concat(ids, ','))
			end
			-- a two-class target is named by its CLASTEXT row, which only the WeiDU Multiclasses component adds
			-- (iexmc.tpa); the test copy may not have it (run_linux.sh copies IEXMULTI.2DA only)
			local ct = into and EEex_Resource_Load2DA('CLASTEXT')
			local noRow = into and ct and ct:findRowLabel(step2.name:gsub('^FIGHTER_', '')) == -1
			if noRow then out('CLASTEXT has no DRUID_MAGE row (Multiclasses component not installed): name not checked') end
			for _, x in ipairs(noRow and {} or list) do
				if x.id == step2.id then
					check('new entry has name and desc strrefs', (tonumber(x.name) or -1) > 0 and (tonumber(x.desc) or -1) > 0,
						tostring(x.name) .. '/' .. tostring(x.desc))
				end
			end
			if FK_OPT == 1 then want = step2.id end
		else
			-- cleric 3, mage 1, thief 4, druid 11; with Free Dual Class (step 2) also bard 5, sorcerer 19, shaman 21
			local expect = FK_OPT == 1 and '1,3,4,5,11,19,21' or '1,3,4,11'
			check('dual-class list = ' .. expect, table.concat(ids, ',') == expect, table.concat(ids, ','))
		end
		local _, en = pick(list, function(x) return x.id == want end)
		if en then cc('OnClassSelectButtonClick', en.id) end
		if step2 and step2.kit and FK_OPT == 1 then
			check('Kit button shown on the dual-class step', IEXFD_ButtonShown and IEXFD_ButtonShown() == true)
			check('Kit button clickable for ' .. FK_MODE, IEXFD_ButtonClickable and IEXFD_ButtonClickable() == true)
			pcall(IEXFD_OnOpen)
			local names, kitList = {}, EEex_Resource_Load2DA('KITLIST')
			for i, k in ipairs(iexfdKits or {}) do
				local rn = k.row > 0 and kitList:getAtPoint(0, k.row) or 'NONE'
				names[#names + 1] = rn .. '(' .. k.row .. ')'
				if rn == step2.kit then iexfdKitRow = i S.kitRow = k.row end
			end
			out('kit list: ' .. table.concat(names, ' '))
			check(step2.kit .. ' listed', S.kitRow ~= nil)
			pcall(IEXFD_KitClick)
			out('kit button text: ' .. tostring(try(IEXFD_ButtonText)))
		end
		return popDone('dual class cleric')
	end
	if onStack('CHARGEN_PROFICIENCIES') then profs() return popDone('dual proficiencies') end
	if onStack('CHARGEN_CHOOSE_SPELLS') then
		S.spellPanel = true
		S.extraSpells = chargen.extraSpells
		out(('dual spell panel: extraSpells=%s title=%s entries=%d'):format(tostring(chargen.extraSpells),
			tostring(chargen.title), #(chargen.choose_spell or {})))
		for i = 1, 24 do
			if doneClickable() then break end
			pcall(cc, 'OnLearnMageSpellButtonClick', i)
		end
		local picked = {}
		for _, x in ipairs(chargen.choose_spell or {}) do if x.enabled then picked[#picked + 1] = x.key end end
		S.picked = picked
		out('dual spells picked: ' .. table.concat(picked, ' '))
		return popDone('dual spells')
	end
	if onStack('CHARGEN_MEMORIZE_MAGE') then return popDone('dual memorize') end
	if onStack('CHARGEN_DUALCLASS') then
		local step = cc('GetCurrentStep')
		if step == const.STEP_DUALCLASS_DONE then
			Infinity_PopMenu()
			cc('OnDoneButtonClick')
			S.dualDone = true
			return 'dual done'
		end
		cc('OnMenuButtonClick')
		return 'dual menu (step ' .. tostring(step) .. ')'
	end
	return nil
end

local function parts(sp)
	local id = try(function() return sp.m_typeAI.m_Class end)
	local sub = IEX_Multiclass_SubClasses and IEX_Multiclass_SubClasses(id)
	local b = sp.m_baseStats
	local lv = { b.m_level1, b.m_level2, b.m_level3 }
	local out_ = {}
	for i, c in ipairs(sub or {}) do out_[c] = lv[i] end
	return out_
end

local function dualResult()
	S.dual = false
	toWorld()
	local sp, kit = describe('dual: after dual-class')
	if step2 then
		if FK_OPT ~= 1 then return end
		if not S.dualDone then check('dual-class fighter -> ' .. FK_MODE .. ' done', false, 'panel not finished') return end
		local id = IEX_Multiclass_IdOf and IEX_Multiclass_IdOf(step2.name)
		local b = sp.m_baseStats
		check('class = ' .. step2.name .. ' (' .. tostring(id) .. ')', id ~= nil and try(function() return sp.m_typeAI.m_Class end) == id,
			try(function() return sp.m_typeAI.m_Class end))
		check('start class too', id ~= nil and try(function() return sp.m_startTypeAI.m_Class end) == id)
		local lv = { b.m_level1, b.m_level2 }
		if into then
			local pl = parts(sp)
			check('levels: fighter 7, druid 1, mage 1', pl[2] == 7 and pl[11] == 1 and pl[1] == 1,
				tostring(pl[2]) .. '/' .. tostring(pl[11]) .. '/' .. tostring(pl[1]))
			-- the druid part learns its level 1 priest spells at once (MakeDualClass runs with the priest part)
			local np = 0
			pcall(function() for _ in EEex_Sprite_GetKnownPriestSpellsIterator(sp, 1, 1) do np = np + 1 end end)
			out('known priest spells level 1: ' .. np)
			check('druid part: level 1 priest spells known', np > 0, np)
			check('LOCALS IEXDUAL = 2, IEXDUAL2 = 0', EEex_Sprite_GetLocalInt(sp, 'IEXDUAL') == 2 and
				EEex_Sprite_GetLocalInt(sp, 'IEXDUAL2') == 0, EEex_Sprite_GetLocalInt(sp, 'IEXDUAL') .. '/' ..
				EEex_Sprite_GetLocalInt(sp, 'IEXDUAL2'))
		elseif ext then
			local pl = parts(sp)
			check(('levels: fighter %d, mage %d, druid 1'):format(step2.levels[1], step2.levels[2]),
				pl[2] == step2.levels[1] and pl[1] == step2.levels[2] and pl[11] == 1,
				tostring(pl[2]) .. '/' .. tostring(pl[1]) .. '/' .. tostring(pl[11]))
			check('LOCALS IEXDUAL = 2, IEXDUAL2 = 1', EEex_Sprite_GetLocalInt(sp, 'IEXDUAL') == 2 and
				EEex_Sprite_GetLocalInt(sp, 'IEXDUAL2') == 1, EEex_Sprite_GetLocalInt(sp, 'IEXDUAL') .. '/' ..
				EEex_Sprite_GetLocalInt(sp, 'IEXDUAL2'))
		else
			check('levels: old class 7, new class 1', (lv[1] == 7 and lv[2] == 1) or (lv[1] == 1 and lv[2] == 7), lv[1] .. '/' .. lv[2])
			check('LOCALS IEXDUAL = ' .. FROM, EEex_Sprite_GetLocalInt(sp, 'IEXDUAL') == FROM, EEex_Sprite_GetLocalInt(sp, 'IEXDUAL'))
		end
		check('XP 0', b.m_xp == 0, b.m_xp)
		if BOOK_FROM[FROM] then
			local known = {}
			pcall(function()
				for level, _, resref in EEex_Sprite_GetKnownMageSpellsIterator(sp, 1, 9) do known[level .. ':' .. tostring(resref):upper()] = true end
			end)
			local all, list = true, {}
			for _, e in ipairs(MAGE_BOOK) do
				local k = e[1] .. ':' .. e[2]
				list[#list + 1] = k .. (known[k] and '+' or '-')
				all = all and known[k] == true
			end
			check('the mage keeps its wizard book (' .. table.concat(list, ' ') .. ')', all)
		end
		if step2.book then
			-- a new mage takes the engine's own panel: 2 spells (MXSPLWIZ + 1 at level 1)
			local sid = step2.spellId or step2.id
			local want = sid == 1 and 2 or (IEX_FreeDual_SpellCount and IEX_FreeDual_SpellCount(sid) or -1)
			out(('spell count for %s: %s, panel shown: %s'):format(FK_MODE, tostring(want), tostring(S.spellPanel)))
			check('spell panel shown when the class learns spells', (want > 0) == (S.spellPanel == true), want)
			if want > 0 then
				check('panel asks for ' .. want .. ' spells', tonumber(S.extraSpells) == want, S.extraSpells)
				local it = step2.book == 'mage' and EEex_Sprite_GetKnownMageSpellsIterator or EEex_Sprite_GetKnownPriestSpellsIterator
				local n, names = 0, {}
				local ok, err = pcall(function()
					-- the iterator gives (level, index, resref)
					for _, _, resref in it(sp, 1, 1) do
						n = n + 1
						names[#names + 1] = tostring(resref)
					end
				end)
				out(('known %s spells level 1: %d %s %s'):format(step2.book, n, table.concat(names, ' '), ok and '' or tostring(err)))
				-- every picked spell is known (a shaman also knows its CLAB level 1 spell, Spirit Ward SPPR150, hidden
				-- from the panel by HIDESPL, as a vanilla shaman)
				local known = {}
				for _, r in ipairs(names) do known[r:upper()] = true end
				local all = ok and #(S.picked or {}) == want
				for _, r in ipairs(S.picked or {}) do all = all and known[r:upper()] == true end
				check(step2.book .. ' level 1: the picked spells are known', all, n)
			end
		end
		if step2.kit then
			local k2 = EEex_Sprite_GetLocalInt(sp, 'IEXMCKIT2')
			check('LOCALS IEXMCKIT2 = ' .. step2.kit .. ' row', S.kitRow ~= nil and k2 == S.kitRow, k2)
			check('CRE kit stays the fighter\'s (0x4000)', kit == 0x4000, kit and ('0x%X'):format(kit))
			local kitList = EEex_Resource_Load2DA('KITLIST')
			local clab = S.kitRow and kitList:getAtPoint(4, S.kitRow)
			local t = clab and EEex_Resource_Load2DA(clab)
			out('kit CLAB ' .. tostring(clab) .. ' level 1: ' .. tostring(t and t:getAtPoint(0, 0)))
		end
		if FLAG[FROM] then check(('original class flag 0x%X'):format(FLAG[FROM]), math.floor((tonumber(b.m_flags) or 0) / FLAG[FROM]) % 2 == 1, ('0x%X'):format(tonumber(b.m_flags) or 0)) end
		S.xpGiven = true
		pcall(EEex_GameObject_ApplyEffect, sp, { effectID = 104, durationType = 1, effectAmount = 5000, dicesize = 0,
			sourceID = sp.m_id, sourceTarget = sp.m_id })
		return
	end
	if FK_OPT ~= 1 then return end
	if not S.dualDone then check('dual-class Barbarian -> Cleric done', false, 'panel not finished') return end
	check('class 8 FIGHTER_CLERIC', try(function() return sp.m_typeAI.m_Class end) == 8)
	check('kit kept (0x40000000)', kit == 0x40000000, kit and ('0x%X'):format(kit))
end

local function xpResult()
	if not S.xpGiven then return end
	local sp = describe('dual: after 5000 XP')
	local b = sp.m_baseStats
	out('LEVEL=' .. tostring(stat(sp, 34)) .. ' LEVEL2=' .. tostring(stat(sp, 68)) .. ' xp=' .. tostring(b.m_xp))
	check('XP received (5000)', b.m_xp == 5000, b.m_xp)
	if into then
		local pl = parts(sp)
		check('fighter keeps level 7', pl[2] == 7, pl[2])
		return
	end
	if ext then
		local pl = parts(sp)
		check('old classes keep their levels', pl[2] == step2.levels[1] and pl[1] == step2.levels[2],
			tostring(pl[2]) .. '/' .. tostring(pl[1]))
		return
	end
	check('old class level stays 7', math.max(b.m_level1, b.m_level2) == 7, b.m_level1 .. '/' .. b.m_level2)
end

-- Level-up of the new class (the engine's dual rule: only the active class advances). The character screen's
-- level-up opens CHARGEN_PROFICIENCIES at PANEL_LEVEL_UP (28); its Done runs LevelUp, then the spell screens.

local function levelUpStart()
	if not S.xpGiven or not step2 then return end
	local sp = P(0)
	S.before = parts(sp)
	pcall(function() e:SelectEngine(characterScreen) end)
	local okC, clickable = pcall(function() return characterScreen:IsLevelUpButtonClickable() end)
	out(('level-up button: %s %s'):format(tostring(okC), tostring(clickable)))
	local ok, err = pcall(function() characterScreen:OnLevelUpButtonClick() end)
	out('level-up opened: ' .. (ok and 'ok' or tostring(err)))
	S.lvl = ok
end

local function levelStep()
	if onStack('CHARGEN_PROFICIENCIES') then profs() return popDone('level-up proficiencies') end
	if onStack('CHARGEN_CHOOSE_SPELLS') then
		for i = 1, 24 do if doneClickable() then break end pcall(cc, 'OnLearnMageSpellButtonClick', i) end
		return popDone('level-up spells')
	end
	if onStack('CHARGEN_MEMORIZE_MAGE') then return popDone('level-up memorize mage') end
	if onStack('CHARGEN_MEMORIZE_PRIEST') then return popDone('level-up memorize priest') end
	if onStack('CHARGEN_HLA') then return popDone('level-up HLA') end
	return nil
end

local function levelUpResult()
	if not S.lvl then return end
	S.lvl = false
	toWorld()
	local sp = describe('dual: after level-up')
	local now = parts(sp)
	local old, new = FROM, step2.id
	out(('level-up: old %s -> %s, new %s -> %s'):format(tostring(S.before[old]), tostring(now[old]),
		tostring(S.before[new]), tostring(now[new])))
	if into then
		check('level-up: fighter stays 7', now[2] == 7, now[2])
		check('level-up: druid gains levels', (now[11] or 0) > (S.before[11] or 0), now[11])
		check('level-up: mage gains levels', (now[1] or 0) > (S.before[1] or 0), now[1])
		return
	end
	if ext then
		check('level-up: fighter and mage keep their levels', now[2] == step2.levels[1] and now[1] == step2.levels[2],
			tostring(now[2]) .. '/' .. tostring(now[1]))
		check('level-up: druid gains levels (5000 XP)', (now[11] or 0) > (S.before[11] or 0), now[11])
		return
	end
	check('level-up: the old class stays 7', now[old] == 7, now[old])
	check('level-up: the new class gains levels (5000 XP)', (now[new] or 0) > (S.before[new] or 0), now[new])
end

local GNOME_STEPS = { { 2, gnomeWorld }, { 3, finish } }
local DUAL_STEPS = {
	{ 1, moduleInfo }, { 2, dualSetup }, { 4, dualOpen }, { 6, dualClick }, { 25, dualResult }, { 29, xpResult },
	{ 31, levelUpStart }, { 43, levelUpResult }, { 45, finish },
}

local function tickWorld()
	S.worldTick = (S.worldTick or 0) + 1
	S.done = S.done or {}
	if not S.dual and e:GetActiveEngine() == worldScreen then
		pcall(function() if worldScreen:CheckIfPaused() then worldScreen:TogglePauseGame(true) end end)
	end
	if S.dual then
		local r = dualStep()
		if r then out('dual: ' .. r) end
		if S.dualDone and not S.dualDoneAt then S.dualDoneAt = S.worldTick end
	end
	if S.lvl then
		local r = levelStep()
		if r then out('level-up: ' .. r) end
	end
	pcall(function()
		local choices = worldPlayerDialogChoices
		if choices and #choices > 0 and choices[1].marker then worldScreen:OnDialogReplyClick(choices[1].marker)
		elseif Infinity_IsMenuOnStack('WORLD_DIALOG') then worldScreen:StepDialog() end
	end)
	for i, st in ipairs((FK_MODE == 'dual' or step2) and DUAL_STEPS or GNOME_STEPS) do
		-- the dual-class result is read as soon as the panel is done
		local due = S.worldTick >= st[1] or (st[2] == dualResult and S.dualDoneAt and S.worldTick >= S.dualDoneAt + 2)
			or (st[2] == xpResult and S.dualDoneAt and S.worldTick >= S.dualDoneAt + 6)
			or (st[2] == levelUpStart and S.dualDoneAt and S.worldTick >= S.dualDoneAt + 8)
			or (st[2] == levelUpResult and S.dualDoneAt and S.worldTick >= S.dualDoneAt + 20)
			or (st[2] == finish and S.dualDoneAt and S.worldTick >= S.dualDoneAt + 22)
		if not S.done[i] and due and S.state ~= 'done' then
			S.done[i] = true
			local ok, err = pcall(st[2])
			if not ok then check('step ' .. st[1], false, err) end
		end
	end
end

-- Boot: every F11 runs one step ------------------------------------------------------------------------------

local function inWorld()
	local ok, r = pcall(function() return P(0) ~= nil and e:GetActiveEngine() == worldScreen end)
	return ok and r
end

local function onKey()
	if S.state == 'done' then return end
	if S.state == 'boot' then
		if FK_MODE == 'dual' or step2 then
			S.state = 'loadscreen'
			S.status('opening load screen - keys')
			startEngine:OnLoadGameButtonClick()
		else
			moduleInfo()
			S.state = 'chargen'
			pcall(function() startEngine:OnSoAButtonClick(true) end)
			startEngine:OnNewGameButtonClick()
			S.status('chargen - keys')
		end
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
	elseif (S.state == 'chargen' or S.state == 'loading') and inWorld() then
		S.state = 'world'
		S.status('world - keys')
	elseif S.state == 'chargen' then
		local r = chargenStep()
		S.cgSteps = (S.cgSteps or 0) + 1
		if r then out('chargen: ' .. r) end
		if S.cgSteps > 80 and S.state ~= 'done' then S.flush() S.status('chargen stuck') end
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
