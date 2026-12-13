--[[
Warlock (Skills and Abilities #491) under IEX career rules: tools/morpheus/run_wl.sh. Our own code. One game session
on Player1 of the "CAREER" save on a copy with IEX 0.6.3 + S&A 490 491 300 600 (patches 0005-0007). Every case makes
Player1 a real Warlock the way the mod stores one: a lone Warlock is a Fighter with a pact kit (MO_WARLOCK,
MO_WLFIEND, MO_WLHEX, MO_WLFEY); a pair is a native two-class layout marked by MOWL.markPair (Fighter/Warlock: class
9, Warlock in the thief slot; Thief/Warlock: class 9, Warlock in the fighter slot). MOWL.careerSync (patch 0007) gives
the carrier slot { xp = 'MAGE' [, attacks = <pact kit>] }. Then XP, the engine's level-ups (the mod's invocation pages
and S&A feat chooser included), records, attacks per round, HLA lists, dual-class, save + reload.
WL_MODE 'world': the cases, then SaveGame(9) with a Fighter/Warlock (Fiend) at 5,000 XP. WL_MODE 'reload'.
Output IEX/wl_out.txt, status IEX/wl_status.txt (the runner sends F12 while it ends with "- keys").
--]]

WL = WL or {}
local S = WL
S.lines = S.lines or {}
S.state = S.state or 'boot'
S.passes = S.passes or 0
S.fails = S.fails or 0
S.rows = S.rows or {}
local MODE = WL_MODE or 'world'

local function writeFile(name, text) if IEX_WriteFile then return IEX_WriteFile(name, text) end return false end
function S.status(s)
	if IEX_Log then pcall(IEX_Log, '[WL] ' .. tostring(s)) end
	pcall(writeFile, 'wl_status.txt', tostring(s) .. '\n')
end
function S.flush() pcall(writeFile, 'wl_out.txt', table.concat(S.lines, '\n') .. '\n') end
local function out(s) S.lines[#S.lines + 1] = s pcall(IEX_Log, '[WL] ' .. s) S.flush() end

local MAGE, FIGHTER, CLERIC, THIEF = 1, 2, 3, 4
local ROW = { [1] = 'MAGE', [2] = 'FIGHTER', [3] = 'CLERIC', [4] = 'THIEF' }
local WAR = { xp = 'MAGE', aprLevel = 1 } -- the carrier slot of a lone Warlock (S&A 7.2: first WSPATCK column)
local KITS = WL_KITS or {}                 -- pact kit -> KITLIST KITIDS low word (the runner reads KITLIST)
local KITROW = { name = 'MO_WARLOCK', fiend = 'MO_WLFIEND', hex = 'MO_WLHEX', fey = 'MO_WLFEY' }
local function pairRule(patron) return { xp = 'MAGE', attacks = KITROW[patron or 'name'], aprLevel = 1 } end
-- wl = { solo = <patron> } or { pair = <partner class>, patron = <patron> } (MOWLPAIR.lua layouts: 2 = Fighter/Warlock,
-- Warlock in the thief slot; 4 = Thief/Warlock, Warlock in the fighter slot). careers = the rules expected on the
-- carrier (used for the expected levels and records).
local CASES = {
	{ id = 'RT', what = 'CInfGame.m_ruleTables: the seven tables the mod reads equal their files; a lent cell is read back', rt = true },
	{ id = 'FT', what = 'Fighter/Thief control', cls = 9, parts = { FIGHTER, THIEF },
		rounds = { { xp = 4000, want = { [FIGHTER] = 2, [THIEF] = 2 } }, { xp = 1000, want = { [FIGHTER] = 2, [THIEF] = 3 } } } },
	{ id = 'FW', what = 'Fighter/Warlock', cls = 9, parts = { FIGHTER, THIEF }, wl = { pair = 2 }, careers = { [THIEF] = pairRule() },
		rounds = { { xp = 4000, want = { [FIGHTER] = 2, [THIEF] = 1 } }, { xp = 1000, want = { [FIGHTER] = 2, [THIEF] = 2 } } } },
	{ id = 'FWfiend', what = 'Fighter/Warlock (Fiend)', cls = 9, parts = { FIGHTER, THIEF }, wl = { pair = 2, patron = 'fiend' }, careers = { [THIEF] = pairRule('fiend') },
		rounds = { { xp = 4000, want = { [FIGHTER] = 2, [THIEF] = 1 } }, { xp = 1000, want = { [FIGHTER] = 2, [THIEF] = 2 } } } },
	{ id = 'FWhex', what = 'Fighter/Warlock (Hexblade)', cls = 9, parts = { FIGHTER, THIEF }, wl = { pair = 2, patron = 'hex' }, careers = { [THIEF] = pairRule('hex') },
		rounds = { { xp = 4000, want = { [FIGHTER] = 2, [THIEF] = 1 } }, { xp = 1000, want = { [FIGHTER] = 2, [THIEF] = 2 } } } },
	{ id = 'FWfey', what = 'Fighter/Warlock (Archfey)', cls = 9, parts = { FIGHTER, THIEF }, wl = { pair = 2, patron = 'fey' }, careers = { [THIEF] = pairRule('fey') },
		rounds = { { xp = 4000, want = { [FIGHTER] = 2, [THIEF] = 1 } }, { xp = 1000, want = { [FIGHTER] = 2, [THIEF] = 2 } } } },
	{ id = 'TW', what = 'Thief/Warlock (Warlock in the fighter slot)', cls = 9, parts = { FIGHTER, THIEF }, wl = { pair = 4 }, careers = { [FIGHTER] = pairRule() },
		rounds = { { xp = 5000, want = { [FIGHTER] = 2, [THIEF] = 3 } } } },
	{ id = 'W', what = 'lone Warlock', cls = FIGHTER, parts = { FIGHTER }, wl = { solo = 'name' }, careers = { [FIGHTER] = WAR },
		rounds = { { xp = 5000, want = { [FIGHTER] = 3 } } } },
	{ id = 'Wfiend', what = 'lone Warlock (Fiend)', cls = FIGHTER, parts = { FIGHTER }, wl = { solo = 'fiend' }, careers = { [FIGHTER] = WAR },
		rounds = { { xp = 5000, want = { [FIGHTER] = 3 } } } },
	{ id = 'Whex', what = 'lone Warlock (Hexblade)', cls = FIGHTER, parts = { FIGHTER }, wl = { solo = 'hex' }, careers = { [FIGHTER] = WAR },
		rounds = { { xp = 5000, want = { [FIGHTER] = 3 } } } },
	{ id = 'Wfey', what = 'lone Warlock (Archfey)', cls = FIGHTER, parts = { FIGHTER }, wl = { solo = 'fey' }, careers = { [FIGHTER] = WAR },
		rounds = { { xp = 5000, want = { [FIGHTER] = 3 } } } },
	{ id = 'W3M', what = 'lone Warlock to 3,000,000 XP (HLA)', cls = FIGHTER, parts = { FIGHTER }, wl = { solo = 'name' }, careers = { [FIGHTER] = WAR },
		rounds = { { xp = 3000000, hla = { hasNot = 'Whirlwind', record = 'W' } } } },
	{ id = 'FW3M', what = 'Fighter/Warlock to 3,000,000 XP (HLA)', cls = 9, parts = { FIGHTER, THIEF }, wl = { pair = 2 }, careers = { [THIEF] = pairRule() },
		rounds = { { xp = 3000000, hla = { has = 'Whirlwind', hasOf = 'W', hasNot = 'Use Any Item' } } } },
	{ id = 'FT3M', what = 'Fighter/Thief control to 3,000,000 XP (HLA)', cls = 9, parts = { FIGHTER, THIEF },
		rounds = { { xp = 3000000, hla = { has = 'Whirlwind', hasNotOf = 'W' } } } },
	-- S&A 7.2 (MOWLXP.lua pactWeaponLevel): weapon training gives a pact the FIRST WSPATCK column, whatever its level;
	-- the fighter part of a Fighter/Warlock keeps its own. Under IEX: career aprLevel = 1 on the carrier slot
	-- (patch 0009). '...n' cases: the same character with the pre-7.2 rules (no aprLevel), so only the WSPATCK column
	-- differs between the two (S&A's WSPATCK row 2: -1 in columns 1-6, 1 in 7-12, -2 from 13).
	{ id = 'A1', what = 'Fighter 13, attacks control', cls = FIGHTER, parts = { FIGHTER }, levels = { 13 }, apr = true },
	{ id = 'A2n', what = 'lone Warlock 13 without aprLevel (pre-7.2 rules: as Fighter 13)', cls = FIGHTER, parts = { FIGHTER }, levels = { 13 },
		wl = { solo = 'name' }, careers = { [FIGHTER] = { xp = 'MAGE' } }, noAprLevel = true, apr = true, aprOf = 'A1', aprSame = true },
	{ id = 'A2', what = 'lone Warlock 13 (7.2: first WSPATCK column)', cls = FIGHTER, parts = { FIGHTER }, levels = { 13 }, wl = { solo = 'name' }, careers = { [FIGHTER] = WAR },
		apr = true, aprOf = 'A2n', aprDiffers = true },
	{ id = 'A2hex', what = 'lone Warlock (Hexblade) 13 (7.2: first column)', cls = FIGHTER, parts = { FIGHTER }, levels = { 13 }, wl = { solo = 'hex' }, careers = { [FIGHTER] = WAR },
		apr = true, aprOf = 'A2', aprSame = true },
	{ id = 'A3', what = 'Fighter/Thief 13/13, attacks control', cls = 9, parts = { FIGHTER, THIEF }, levels = { 13, 13 }, apr = true },
	{ id = 'A4', what = 'Fighter/Warlock 13/13 (the Fighter keeps its attacks)', cls = 9, parts = { FIGHTER, THIEF }, levels = { 13, 13 },
		wl = { pair = 2 }, careers = { [THIEF] = pairRule() }, apr = true, aprOf = 'A3', aprSame = true },
	{ id = 'A6', what = 'Fighter/Warlock (Hexblade) 13/13', cls = 9, parts = { FIGHTER, THIEF }, levels = { 13, 13 },
		wl = { pair = 2, patron = 'hex' }, careers = { [THIEF] = pairRule('hex') }, apr = true, aprOf = 'A3', aprSame = true },
	{ id = 'A5n', what = 'Thief/Warlock 13/13 without aprLevel (pre-7.2: as Fighter/Thief 13/13)', cls = 9, parts = { FIGHTER, THIEF }, levels = { 13, 13 },
		wl = { pair = 4 }, careers = { [FIGHTER] = { xp = 'MAGE', attacks = 'MO_WARLOCK' } }, noAprLevel = true, apr = true, aprOf = 'A3', aprSame = true },
	{ id = 'A5', what = 'Thief/Warlock 13/13 (7.2: pact on the fighter slot, first column)', cls = 9, parts = { FIGHTER, THIEF }, levels = { 13, 13 },
		wl = { pair = 4 }, careers = { [FIGHTER] = pairRule() }, apr = true, aprOf = 'A5n', aprDiffers = true, aprAlso = 'A2' },
	{ id = 'D1', what = 'lone Warlock 7 dual-classed to Thief (inactive former Warlock)', cls = FIGHTER, parts = { FIGHTER }, levels = { 7 },
		wl = { solo = 'name' }, careers = { [FIGHTER] = WAR }, dualTo = THIEF, dualClass = 9, dualPartner = 4,
		after = { [FIGHTER] = 7, [THIEF] = 1 }, afterRule = { [FIGHTER] = 'MAGE' },
		rounds = { { xp = 3000, want = { [FIGHTER] = 7, [THIEF] = 3 } }, { xp = 130000, want = { [FIGHTER] = 7, [THIEF] = 9 } } } },
	{ id = 'D2', what = 'Fighter 4 dual-classed to Warlock', cls = FIGHTER, parts = { FIGHTER }, levels = { 4 },
		careers = { [THIEF] = pairRule() }, dualTo = THIEF, dualClass = 9, dualPartner = 2, dualWarlock = true,
		after = { [FIGHTER] = 4, [THIEF] = 1 }, afterRule = { [THIEF] = 'MAGE' },
		rounds = { { xp = 40000, want = { [FIGHTER] = 4, [THIEF] = 6 } } } },
}
if WL_ONLY then
	local keep = {}
	for _, c in ipairs(CASES) do if WL_ONLY[c.id] then keep[#keep + 1] = c end end
	CASES = keep
end

-- Tables -------------------------------------------------------------------------------------------------------
local tables = {}
local function cell(res, col, row)
	tables[res] = tables[res] or EEex_Resource_Load2DA(res)
	return tables[res]:getAtLabels(tostring(col), row)
end
local function xpRow(c, part) return (c.careers and c.careers[part] and c.careers[part].xp) or ROW[part] end
local function thac0Row(c, part) return (c.careers and c.careers[part] and c.careers[part].thac0) or ROW[part] end
local function levelFor(row, xp)
	local level = 1
	for l = 2, 50 do
		local need = tonumber(cell('XPLEVEL', l, row))
		if not need or need < 0 or need > xp then break end
		level = l
	end
	return level
end
local function xpFor(row, level) return tonumber(cell('XPLEVEL', level, row)) or 0 end

-- Game helpers -------------------------------------------------------------------------------------------------
local function P(i) return EEex_Sprite_GetInPortrait(i) end
local function try(f, ...) local ok, v = pcall(f, ...) if ok then return v end return 'error: ' .. tostring(v) end
local function onStack(name) local ok, r = pcall(Infinity_IsMenuOnStack, name) return ok and r end
local function cc(method, ...) local f = createCharScreen[method] return f(createCharScreen, ...) end
local function doneClickable() local ok, r = pcall(cc, 'IsDoneButtonClickable') return ok and r end
local function stat(sp, id) local ok, v = pcall(EEex_Sprite_GetStat, sp, id) return ok and v or nil end
local function baseTHAC0(sp) return try(function() return EEex_ReadU8(EEex_UDToPtr(sp.m_baseStats) + 0x4a) end) end
local ccField
local function popDone(what)
	if not doneClickable() then
		return ('%s: done not clickable (proficiency slots %s, skill points %s, spells %s)'):format(what,
			tostring(ccField(0x774)), tostring(ccField(0x780)), tostring(chargen.extraSpells)) .. " panel " .. tostring(currentPanelID) .. " step " .. tostring(ccField(0x768))
	end
	Infinity_PopMenu()
	cc('OnDoneButtonClick')
	return what .. ': done'
end
local function toWorld()
	pcall(function() if e:GetActiveEngine() ~= worldScreen then e:SelectEngine(worldScreen) end end)
end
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
local function levelsOf(sp, c)
	local b = sp.m_baseStats
	local lv = { b.m_level1, b.m_level2, b.m_level3 }
	local r = {}
	for i, part in ipairs(c.slots or c.parts) do r[part] = lv[i] end
	return r
end
local function levelsText(c, l)
	local t = {}
	for _, part in ipairs(c.slots or c.parts) do
		local name = (c.careers and c.careers[part] and c.careers[part].xp == 'MAGE') and 'WAR' or ROW[part]:sub(1, 3)
		t[#t + 1] = name .. tostring(l[part])
	end
	return table.concat(t, ' ')
end

local function check(c, label, ok, detail)
	if ok then S.passes = S.passes + 1 else S.fails = S.fails + 1 c.fails = (c.fails or 0) + 1 c.failText = c.failText or label end
	c.checks = (c.checks or 0) + 1
	out(('%s %s: %s%s'):format(ok and 'PASS' or 'FAIL', c.id, label, detail and (' (' .. tostring(detail) .. ')') or ''))
end

-- Records (CGameSprite::GetExperience): {text, [part] = {xp, next}} read from the text the record screen shows
-- ("Fighter: Level 2\nExperience: 2000\nNext Level: 4000"; a single class has no class name line). The table the
-- engine fills lists the active class first, so the text is the reference.
local NAMES = { [1] = 'Mage', [2] = 'Fighter', [3] = 'Cleric', [4] = 'Thief' }
local function records(sp, c)
	local text = IEX_Sprite_GetExperience(sp)
	local r = { text = text }
	text = tostring(text)
	local parts = c.slots or c.parts
	for _, part in ipairs(parts) do
		local at = text:find(NAMES[part] .. ': Level', 1, true)
		if not at and #parts == 1 then at = 1 end
		if at then
			local block = text:sub(at, at + 120)
			r[part] = { xp = tonumber(block:match('Experience: (%d+)')), next = tonumber(block:match('Next Level: (%d+)')) }
		end
	end
	return r
end

-- The panels of a level-up or dual-class, one per tick; nil when none is up.
local function panelStep(c)
	if onStack('CHARGEN_CLASS') then
		local found
		local ids = {}
		for _, x in ipairs(chargen.class or {}) do
			ids[#ids + 1] = tostring(x.id) .. (x.moWarlock and ('w' .. tostring(x.partner)) or '') .. (x.wlToFighter and 'f' or '')
			local hit = tonumber(x.id) == c.dualTo and (c.dualWarlock and x.moWarlock and x.partner == c.dualPartner
				or not c.dualWarlock and not x.moWarlock and not x.wlToFighter)
			if hit and not found then found = x end
		end
		out('   ' .. c.id .. ' dual rows: ' .. table.concat(ids, ','))
		if not found then Infinity_PopMenu() toWorld() return 'target not listed: ' .. table.concat(ids, ',') end
		currentChargenClass = nil
		for i, x in ipairs(chargen.class) do if x == found then currentChargenClass = i end end
		local done = false
		MOWL.selectClass(found, function() cc('OnClassSelectButtonClick', found.id) done = true end)
		if not done then return 'class ' .. c.dualTo .. ': MOWL.selectClass kept it' end
		if not doneClickable() then return popDone('class ' .. c.dualTo) end
		Infinity_PopMenu()
		MOWL.classDone()
		return 'class ' .. c.dualTo .. ': done'
	end
	if onStack('CHARGEN_HIGH_LEVEL_ABILITIES') then
		if not c.hlaNames then
			local names = {}
			for _, h in ipairs(chargen.HLAs or {}) do names[#names + 1] = tostring(try(Infinity_FetchString, h.name)) end
			c.hlaNames = names
			c.hlaCount = chargen.numHLAs
			out(('   %s HLA panel: %s to pick from %d: %s'):format(c.id, tostring(chargen.numHLAs), #names, table.concat(names, '; ')))
		end
		for _ = 1, 30 do
			if doneClickable() then break end
			for i, h in ipairs(chargen.HLAs or {}) do
				if doneClickable() then break end
				if h.canAdd then pcall(MOWL.selectHLA, i, 1) end
			end
		end
		if not doneClickable() then return popDone('HLA') end
		cc('OnDoneButtonClick')
		if onStack('CHARGEN_HIGH_LEVEL_ABILITIES') then pcall(Infinity_PopMenu, 'CHARGEN_HIGH_LEVEL_ABILITIES') end
		return 'HLA: done (' .. #c.hlaNames .. ' offered)'
	end
	if onStack('SAF_FEATS') then
		-- With the 3.5 feat system (#600) the feat ledger owns the HLA budget: the native HLA page is not offered,
		-- HLAs are Epic feats picked here (SAF_UI purchase: SAF_EpicNative.change opens the native picker through
		-- MOWL.openHLA / MOWL.selectHLA, then SAF_Advancement.choose). The list is the Epic feats the character
		-- may take; one is bought the way the panel buys it (the native picker under IEX, with the mod's lent rules).
		local d = SAF_LevelUp and SAF_LevelUp.draft
		if d and not c.hlaNames and SAF_Rules and SAF_Catalog and SAF_CatalogOrder then
			local names, firstWhy, pick = {}, nil, nil
			for _, f in ipairs(SAF_CatalogOrder) do
				if f.epic and f.nativeAction then
					local ok, why = SAF_Rules.eligible(d.state, d.snapshot, f, 'epic', SAF_Advancement.selectionContext(d))
					if ok then names[#names + 1] = f.name pick = pick or f elseif not firstWhy then firstWhy = why end
				end
			end
			if #names > 0 then
				c.hlaNames = names
				c.hlaCount = #names
				out(('   %s Epic (HLA) feats offered: %d: %s'):format(c.id, #names, table.concat(names, '; ')))
				local ok, why = SAF_EpicNative.change(d, pick, 1)
				if ok then ok, why = SAF_Advancement.choose(d, pick.id, 'epic') end
				c.hlaBought = ok and pick.name or false
				out(('   %s bought %s through the native picker: %s %s'):format(c.id, pick.name, tostring(ok), tostring(why or '')))
			else
				out(('   %s no Epic feat offered (%s)'):format(c.id, tostring(firstWhy)))
			end
		end
		-- no other pick here (the level-up's Done is the page's chain below);
		-- once the level-up is over, a second native Done would level up a finished character
		pcall(Infinity_PopMenu, 'SAF_FEATS')
		return 'S&A feat chooser closed'
	end
	if onStack('CHARGEN_PROFICIENCIES') then
		profs() skills() profs()
		if (ccField(0x780) or 0) > 0 and not doneClickable() then
			out(('   %s: %d skill points left that the skills cannot take; dropped'):format(c.id, ccField(0x780)))
			pcall(function() EEex_Write32(EEex_UDToPtr(EngineGlobals.g_pBaldurChitin.m_pEngineCreateChar) + 0x780, 0) end)
		end
		-- the feat chooser first (it is what the level-up offers at this page; a class without later pages
		-- finishes the level-up at Done)
		if SAF_LevelUp and SAF_LevelUp.active() and not c.featsSeen then
			c.featsSeen = true
			local ok, err = pcall(SAF_LevelUp.open)
			if ok and onStack('SAF_FEATS') then return 'S&A feat chooser opened (SAF_LevelUp.open)' end
			out('   ' .. c.id .. ' S&A feat chooser did not open: ' .. tostring(err))
		end
		-- the menu's own buttons (S&A UI.MENU): HLA = MOWL.canOpenHLA / MOWL.openHLA, Done = the MOWL.proficiencies chain
		local okH, hla = pcall(MOWL.canOpenHLA)
		if okH and hla and not c.hlaOpened then
			c.hlaOpened = true
			MOWL.openHLA()
			return 'HLA button (MOWL.openHLA)'
		end
		if not okH then out('   MOWL.canOpenHLA error: ' .. tostring(hla)) end
		if not doneClickable() then return popDone('proficiencies') end
		Infinity_PopMenu('CHARGEN_PROFICIENCIES')
		MOWL.proficiencies(function() MOFSPrayers.level(function() SAF_LevelUp.done() end) end)
		return 'proficiencies: done (MOWL.proficiencies chain)'
	end
	if onStack('LEVELUP_PROFICIENCIES') then profs() skills() profs() return popDone('level-up proficiencies') end
	if onStack('CHARGEN_SKILLS') then skills() return popDone('skills') end
	if onStack('CHARGEN_HATEDRACE') then
		local h = chargen.hatedRace and chargen.hatedRace[1]
		if h then cc('OnRacialEnemySelectButtonClick', h.id) end
		return popDone('hated race')
	end
	if MOWL.choosing then
		local a = MOWL.choosing
		local page = a.page
		for i = 1, #(chargen.choose_spell or {}) do
			if (chargen.extraSpells or 0) <= 0 then break end
			local r = chargen.choose_spell[i]
			if r and not r.enabled and not r.known then MOWL.learn(i) end
		end
		local picked = {}
		for _, r in ipairs(chargen.choose_spell or {}) do if r.enabled then picked[#picked + 1] = r.key end end
		MOWL.confirm()
		c.invocations = (c.invocations or 0) + 1
		return ('invocations page %d: %s'):format(page, table.concat(picked, ' '))
	end
	if onStack('CHARGEN_CHOOSE_SPELLS') then
		for i = 1, 30 do if doneClickable() then break end pcall(cc, 'OnLearnMageSpellButtonClick', i) end
		return popDone('spells')
	end
	if onStack('CHARGEN_MEMORIZE_MAGE') then return popDone('memorize mage') end
	if onStack('CHARGEN_MEMORIZE_PRIEST') then return popDone('memorize priest') end
	if onStack('CHARGEN_DUALCLASS') then
		local step = cc('GetCurrentStep')
		if step == const.STEP_DUALCLASS_DONE then
			Infinity_PopMenu()
			MOFSPrayers.dual(function() SAF_LevelUp.done() end)   -- the menu's Done (S&A UI.MENU)
			c.dualDone = true
			return 'dual done'
		end
		-- the menu's step buttons (S&A UI.MENU)
		local s = EEex_GameObject_Get(EngineGlobals.g_pBaldurChitin.m_pEngineCreateChar.m_nGameSprite)
		if step == const.STEP_DUALCLASS_CLASS then
			MOWL.dualQuery(s, function() return MOFS.openDualClasses() end)
		elseif step == const.STEP_DUALCLASS_PROFICIENCIES then
			MOFSG.skills(function() cc('OnMenuButtonClick') end)
		else
			cc('OnMenuButtonClick')
		end
		return 'dual menu (step ' .. tostring(step) .. ')'
	end
	return nil
end

local function giveXP(sp, amount)
	pcall(EEex_GameObject_ApplyEffect, sp, { effectID = 104, durationType = 1, effectAmount = amount, dicesize = 0,
		sourceID = sp.m_id, sourceTarget = sp.m_id })
end
local function refresh(sp)
	pcall(EEex_GameObject_ApplyEffect, sp, { effectID = 0, durationType = 0, duration = 1, effectAmount = 0,
		sourceID = sp.m_id, sourceTarget = sp.m_id })
end

local function setup(c)
	local sp = P(0)
	for _, f in ipairs({ 'm_typeAI', 'm_liveTypeAI', 'm_startTypeAI' }) do
		pcall(function() sp[f].m_Class = c.cls sp[f].m_Race = 1 sp[f].m_Alignment = 0x33 end)
	end
	local b = sp.m_baseStats
	pcall(function() b.m_race = 1 end)
	local lv = c.levels or { 1, 1, 1 }
	b.m_level1 = lv[1] or 1
	b.m_level2 = #c.parts > 1 and (lv[2] or 1) or 0
	b.m_level3 = #c.parts > 2 and (lv[3] or 1) or 0
	-- a lone Warlock: the pact kit (MOWLPAIR.lua solo(): Fighter with KITIDS low word)
	local kit = c.wl and c.wl.solo and KITS[c.wl.solo]
	if c.wl and c.wl.solo and not kit then check(c, 'kit id of ' .. tostring(c.wl.solo) .. ' (WL_KITS)', false) return 'abort' end
	b.m_mageSpecUpperWord, b.m_mageSpecialization = 0, kit or 0x4000
	-- no pair left from an earlier case (MOWLPAIR.lua markPair / recordPair)
	for _, n in ipairs({ 'MOWL_PARTNER', 'MOWL_FIEND', 'MOWL_HEX', 'MOWL_FEY', 'MOWL_THAC0' }) do EEex_Sprite_SetLocalInt(sp, n, 0) end
	for _, res in ipairs({ 'MOWLNAME', 'MOWLID', 'MOWLTHAC' }) do
		pcall(EEex_GameObject_ApplyEffect, sp, { effectID = 321, res = res, durationType = 1, sourceID = sp.m_id, sourceTarget = sp.m_id })
	end
	local flags = tonumber(b.m_flags) or 0
	pcall(function() b.m_flags = flags - flags % 0x200 + flags % 0x8 end)
	for _, f in ipairs({ 'm_STRBase', 'm_INTBase', 'm_WISBase', 'm_DEXBase', 'm_CONBase', 'm_CHRBase' }) do
		pcall(function() b[f] = 18 end)
	end
	pcall(function() b.m_STRExtraBase = 0 end)
	-- base THAC0 20: a level-up keeps the better of it and the table's
	pcall(EEex_WriteU8, EEex_UDToPtr(b) + 0x4a, 20)
	for _, n in ipairs({ 'IEXDUAL', 'IEXDUAL2', 'IEXMCKIT2', 'IEXMCKIT3' }) do EEex_Sprite_SetLocalInt(sp, n, 0) end
	IEX_Career_Clear(sp)
	-- a fresh S&A feat ledger (LOCALS SAF_*): the cases share Player1, and a ledger that already earned its
	-- Epic choices offers none at the next level-up
	if SAF_Engine and SAF_Rules then pcall(SAF_Engine.save, sp, SAF_Rules.newState()) end
	if c.wl and c.wl.pair then
		local pt = c.wl.patron
		local ok = MOWL.markPair(sp, c.wl.pair, pt == 'fiend', false, pt == 'hex', pt == 'fey')
		check(c, 'MOWL.markPair ' .. c.wl.pair .. ' ' .. tostring(pt or 'warlock'), ok == true, tostring(ok))
	end
	-- patch 0007: what the mod's listeners do on load, at once
	MOWL.careerSync(sp)
	if S.savedSync then MOWL.careerSync = S.savedSync S.savedSync = nil end
	if c.noAprLevel then
		-- the mod's deferred-lists listener would put aprLevel back: hold careerSync until aprCheck
		S.savedSync = MOWL.careerSync
		MOWL.careerSync = function() end
		local slot = next(c.careers)
		IEX_Career_Clear(sp)
		IEX_Career_Set(sp, slot, c.careers[slot])
	end
	if c.apr or c.aprOf then
		-- GETS_PROF_APR is the weapon-proficiency attack rate (WSPATCK): a long sword in the first weapon slot
		-- (SLOTS.IDS 35) and specialization in it (2 stars, STATS.IDS 90), so the row read shows in the attacks
		pcall(EEex_GameObject_ApplyEffect, sp, { effectID = 143, durationType = 1, effectAmount = 35, res = 'SW1H01',
			sourceID = sp.m_id, sourceTarget = sp.m_id })
		pcall(EEex_GameObject_ApplyEffect, sp, { effectID = 233, durationType = 1, effectAmount = 2, dwFlags = 90,
			sourceID = sp.m_id, sourceTarget = sp.m_id })
	end
	if c.lendApr then
		-- CRuleTables CLSWPBON (+0x3778, src/core/career.cpp kCLSWPBON)
		local t = EEex_PtrToUD(EEex_UDToPtr(EngineGlobals.g_pBaldurChitin.m_pObjectGame.m_ruleTables) + 0x3778, 'C2DArray')
		c.lent = t:GetAtLabels('GETS_PROF_APR', c.lendApr)
		c.lentOld = c.lent.m_pchData:get()
		c.lent:SetFromChars('0')
		out(('   %s: CLSWPBON %s GETS_PROF_APR %s -> %s'):format(c.id, c.lendApr, c.lentOld, t:getAtLabels('GETS_PROF_APR', c.lendApr)))
	end
	-- experience matching the start levels (a dual-class source needs its old class's XP)
	local xp = 0
	if c.levels then
		for i, part in ipairs(c.parts) do xp = math.max(xp, xpFor(xpRow(c, part), lv[i]) * #c.parts) end
	end
	b.m_xp = xp
	refresh(sp)
	local cr = {}
	for _, slot in ipairs({ 2, 4 }) do
		local g = IEX_Career_Get(sp, slot)
		if g then cr[#cr + 1] = slot .. '=' .. (g and ('xp ' .. tostring(g.xp) .. ' thac0 ' .. tostring(g.thac0) .. ' attacks ' .. tostring(g.attacks) .. ' aprLevel ' .. tostring(g.aprLevel) .. ' symbol ' .. tostring(g.symbol)) or 'nil') end
	end
	out(('== %s: %s; class %d, levels %s, xp %d%s'):format(c.id, c.what, c.cls, table.concat(lv, '/'), xp,
		#cr > 0 and (', careers ' .. table.concat(cr, ', ')) or ''))
	if c.careers and c.wl then
		local slot = next(c.careers)
		local g = IEX_Career_Get(sp, slot)
		check(c, 'IEX_Career_Get gives the rules back', g ~= nil and (c.careers[slot].xp == nil or g.xp == c.careers[slot].xp) and g.attacks == (c.careers[slot].attacks or 'class')
			and g.aprLevel == c.careers[slot].aprLevel, g and ('aprLevel ' .. tostring(g.aprLevel)) or 'nil')
	end
	c.round = 0
	return true
end

local function settled(c)
	local sp = P(0)
	local b = sp.m_baseStats
	c.settle = (c.settle or 0) + 1
	local ok = stat(sp, 44) == b.m_xp and stat(sp, 34) == b.m_level1 and stat(sp, 68) == b.m_level2
	if ok or c.settle >= 20 then c.settle = 0 return true end
	return false
end

local function aprCheck(c)
	local sp = P(0)
	-- the record screen's Number of Attacks (UI.MENU: characters[id].proficiencies.numAttacks.current): the
	-- weapon's attack rate (CGameSprite::CheckCombatStatsWeapon, which asks GetClassAPRBonus per class);
	-- NUMBEROFATTACKS (stat 8) is the level rate only
	local rec
	pcall(function() rec = characters[sp.m_id].proficiencies.numAttacks.current end)
	c.aprValue = rec ~= nil and tostring(rec) or ('stat ' .. tostring(stat(sp, 8)))
	toWorld()
	if c.lent then c.lent:SetFromChars(c.lentOld) c.lent = nil refresh(sp) end
	S.apr = S.apr or {}
	S.apr[c.id] = c.aprValue
	if S.savedSync then MOWL.careerSync = S.savedSync S.savedSync = nil end
	local weapon = '?'
	pcall(function() local it = sp.m_equipment.m_items:get(35) weapon = it and it.pRes.resref:get() or 'none' end)
	out(('   %s: NUMBEROFATTACKS %s (long sword proficiency %s, weapon slot %s)'):format(c.id, tostring(c.aprValue), tostring(stat(sp, 90)), weapon))
	if c.aprOf then
		local ref = S.apr[c.aprOf]
		-- codes: 1..5 = attacks, 6..10 = 1/2 .. 9/2
		local function value(v)
			local a, b = tostring(v):match('(%d+)/(%d+)')
			if a then return tonumber(a) / tonumber(b) end
			return tonumber(tostring(v):match('[%d.]+')) or 0
		end
		if c.aprLess then check(c, 'fewer attacks than ' .. c.aprOf, value(c.aprValue) < value(ref), tostring(c.aprValue) .. ' vs ' .. tostring(ref)) end
		if c.aprSame then check(c, 'same attacks as ' .. c.aprOf, c.aprValue == ref, tostring(c.aprValue) .. ' vs ' .. tostring(ref)) end
		if c.aprDiffers then check(c, 'other attacks than ' .. c.aprOf .. ' (WSPATCK column 1)', c.aprValue ~= ref, tostring(c.aprValue) .. ' vs ' .. tostring(ref)) end
		if c.aprAlso then
			local o = S.apr[c.aprAlso]
			check(c, 'same attacks as ' .. c.aprAlso, c.aprValue == o, tostring(c.aprValue) .. ' vs ' .. tostring(o))
		end
	else
		check(c, 'attacks read', c.aprValue ~= nil, c.aprValue)
	end
	return true
end

local function openCharacter(c)
	pcall(function() Infinity_OnPortraitLClick(0) end)
	pcall(function() e:SelectEngine(characterScreen) end)
	return true
end

local function clickDual(c)
	-- the character screen's Dual Class button (S&A UI.MENU)
	currentID = P(0).m_id
	local okC, clickable = pcall(function() return MOWL.dualQuery(EEex_GameObject_Get(currentID), function() return MOFS.canDual() end) end)
	check(c, 'dual-class button clickable', okC and clickable == true, tostring(clickable))
	if not (okC and clickable) then toWorld() return 'abort' end
	local ok, err = pcall(function() MOWL.dualQuery(EEex_GameObject_Get(currentID), function() return MOFS.beginDual() end) end)
	if not ok then check(c, 'dual-class panel opens', false, err) toWorld() return 'abort' end
	c.panelTicks = 0
	return true
end

local function runDual(c)
	c.panelTicks = c.panelTicks + 1
	local r = panelStep(c)
	if r then out('   ' .. c.id .. ' dual: ' .. r) c.lastStep = r end
	if r and r:find('not listed', 1, true) then check(c, 'dual-class target listed', false, r) return 'abort' end
	if c.dualDone then return true end
	if c.panelTicks > 30 then check(c, 'dual-class panel finishes', false, 'stuck: ' .. tostring(c.lastStep)) bail() return 'abort' end
	return false
end

local function dualResult(c)
	toWorld()
	local sp = P(0)
	local cls = try(function() return sp.m_typeAI.m_Class end)
	check(c, 'class after dual-class ' .. c.dualClass, cls == c.dualClass, cls)
	-- engine multiclass slots: Fighter/Thief = fighter LEVEL, thief LEVEL2
	c.slots = { FIGHTER, THIEF }
	c.parts = { FIGHTER, THIEF }
	c.careers = {}
	for slot, row in pairs(c.afterRule) do c.careers[slot] = { xp = row } end
	local l = levelsOf(sp, c)
	out(('   %s after dual: %s, xp %d, MOWL_PARTNER %d, flags 0x%x'):format(c.id, levelsText(c, l), sp.m_baseStats.m_xp,
		EEex_Sprite_GetLocalInt(sp, 'MOWL_PARTNER'), sp.m_baseStats.m_flags))
	check(c, 'levels after dual-class', l[FIGHTER] == c.after[FIGHTER] and l[THIEF] == c.after[THIEF], levelsText(c, l))
	check(c, 'MOWL_PARTNER ' .. c.dualPartner, EEex_Sprite_GetLocalInt(sp, 'MOWL_PARTNER') == c.dualPartner, EEex_Sprite_GetLocalInt(sp, 'MOWL_PARTNER'))
	local carrier = next(c.afterRule)
	local g = IEX_Career_Get(sp, carrier)
	check(c, ('career rules on the Warlock slot %d after dual-class'):format(carrier), g ~= nil and g.xp == 'MAGE' and g.attacks == 'MO_WARLOCK',
		g and (tostring(g.xp) .. ' ' .. tostring(g.attacks)) or 'nil')
	local other = carrier == FIGHTER and THIEF or FIGHTER
	-- S&A 7.2 pactWeaponLevel: a non-Fighter pair's title gives every part the first WSPATCK column (only the
	-- real Fighter of a Fighter/Warlock keeps its level): the other slot holds aprLevel 1 alone, or nothing
	local og = IEX_Career_Get(sp, other)
	local wantOther = c.dualPartner ~= FIGHTER
	check(c, wantOther and 'other slot: aprLevel 1 only (7.2 pair rule)' or 'no rules on the other slot',
		(wantOther and og ~= nil and og.xp == nil and og.aprLevel == 1) or (not wantOther and og == nil),
		og and ('xp ' .. tostring(og.xp) .. ' aprLevel ' .. tostring(og.aprLevel)) or 'nil')
	-- the inactive old class: the record screen shows the XP of its level from its row
	local old = c.dualWarlock and FIGHTER or carrier
	local rec = records(sp, c)
	out('   records text: ' .. tostring(rec.text):gsub('\n', ' | '):sub(1, 400))
	local want = xpFor(xpRow(c, old), c.after[old])
	check(c, ('records: old class XP = %s XPLEVEL %d (%d)'):format(xpRow(c, old), c.after[old], want),
		tostring(rec.text):find('Experience: ' .. want .. '\n', 1, true) ~= nil or (rec[old] and rec[old].xp == want),
		'text / table xp ' .. tostring(rec[old] and rec[old].xp))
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
		if c.lvRetry < 3 then pcall(function() e:SelectEngine(characterScreen) end) return 'wait' end
		c.lvTries, c.lvRetry, c.lvSelected = 0, 0, false
		return 'none'
	end
	c.lvRetry, c.lvSelected = 0, false
	c.lvTries = (c.lvTries or 0) + 1
	if c.lvTries > 30 then check(c, 'level-ups end', false, 'more than 30') return 'none' end
	currentID = P(0).m_id
	local ok, err = pcall(MOWL.openLevel)   -- the character screen's Level Up button (S&A UI.MENU)
	if not ok then check(c, 'level-up opens', false, err) return 'none' end
	c.panelTicks, c.idle, c.hlaOpened, c.featsSeen = 0, 0, false, false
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

local function xpRound(c)
	c.round = c.round + 1
	local r = c.rounds[c.round]
	giveXP(P(0), r.xp)
	out(('   %s: +%d XP'):format(c.id, r.xp))
	return true
end

-- Expected level of a part from the XP it gets (multiclass: XP / parts; dual-class: the new class's XP).
local function expected(c, sp, part)
	local xp = sp.m_baseStats.m_xp
	local n = #c.parts
	if c.dualTo then return levelFor(xpRow(c, part), xp) end
	return levelFor(xpRow(c, part), math.floor(xp / n))
end

local function roundResult(c)
	toWorld()
	local sp = P(0)
	local r = c.rounds[c.round]
	local l = levelsOf(sp, c)
	local xp = sp.m_baseStats.m_xp
	local ok, want = true, {}
	for _, part in ipairs(c.slots or c.parts) do
		local w = r.want and r.want[part] or expected(c, sp, part)
		want[part] = w
		ok = ok and l[part] == w
	end
	check(c, ('round %d: levels after level-up'):format(c.round), ok, ('xp %d: %s, want %s'):format(xp, levelsText(c, l), levelsText(c, want)))
	-- record screen: the next level's XP of every active part, from the career's row
	local rec = records(sp, c)
	local recOk, recText = true, {}
	for _, part in ipairs(c.slots or c.parts) do
		local active = not c.dualTo or part == c.dualTo
		if active then
			local w = xpFor(xpRow(c, part), l[part] + 1)
			local got = rec[part] and rec[part].next
			recText[#recText + 1] = ('%s next %s (want %d)'):format(ROW[part], tostring(got), w)
			recOk = recOk and got == w
		end
	end
	check(c, ('round %d: records next-level XP'):format(c.round), recOk, table.concat(recText, ', '))
	if c.round == 1 then out('   records text: ' .. tostring(rec.text):gsub('\n', ' | '):sub(1, 400)) end
	-- base THAC0: the best THAC0.2DA value of the usable parts (career rows), as the level-up set it
	local best
	for _, part in ipairs(c.slots or c.parts) do
		local usable = not c.dualTo or part == c.dualTo or (l[c.dualTo] or 0) > (l[part] or 0)
		if usable then
			local v = tonumber(cell('THAC0', l[part], thac0Row(c, part)))
			if v and (not best or v < best) then best = v end
		end
	end
	local base = baseTHAC0(sp)
	check(c, ('round %d: base THAC0 from the THAC0 rows (%s)'):format(c.round,
		table.concat((function() local t = {} for _, p in ipairs(c.slots or c.parts) do t[#t + 1] = thac0Row(c, p) end return t end)(), '/')),
		base == best, tostring(base) .. ' want ' .. tostring(best))
	if r.hla then
		local names = table.concat(c.hlaNames or {}, '; ')
		check(c, 'Epic (HLA) feats offered', c.hlaNames ~= nil and #c.hlaNames > 0, c.hlaCount)
		check(c, 'an Epic feat bought through the native HLA picker (MOWL.openHLA / selectHLA under IEX)', c.hlaBought ~= nil and c.hlaBought ~= false, c.hlaBought)
		if r.hla.has then check(c, 'HLA list has "' .. r.hla.has .. '"', names:find(r.hla.has, 1, true) ~= nil) end
		if r.hla.record then S.hlaOf = S.hlaOf or {} S.hlaOf[r.hla.record] = c.hlaNames or {} end
		local ref = r.hla.hasOf and S.hlaOf and S.hlaOf[r.hla.hasOf] or r.hla.hasNotOf and S.hlaOf and S.hlaOf[r.hla.hasNotOf]
		if r.hla.hasOf then
			local hit = false
			for _, n in ipairs(ref or {}) do if names:find(n, 1, true) then hit = true end end
			check(c, 'HLA list has the lone Warlock\'s abilities', hit, ref and table.concat(ref, '; ') or 'no W3M list')
		end
		if r.hla.hasNotOf then
			local hit = false
			for _, n in ipairs(ref or {}) do if names:find(n, 1, true) then hit = n end end
			check(c, 'control: no Warlock ability in the list', ref ~= nil and not hit, hit or (ref and '' or 'no W3M list'))
		end
		if r.hla.has2 then check(c, 'HLA list has "' .. r.hla.has2 .. '"', names:find(r.hla.has2, 1, true) ~= nil) end
		if r.hla.hasNot then check(c, 'HLA list has no "' .. r.hla.hasNot .. '"', c.hlaNames ~= nil and names:find(r.hla.hasNot, 1, true) == nil) end
	elseif c.id == 'T' then
		check(c, 'control: no HLA panel (thief level ' .. tostring(l[THIEF]) .. ' < 24)', c.hlaNames == nil)
	end
	return true
end

-- m_ruleTables (IEX: lua/EEex_Resource.lua C2DArray methods, engine description CRuleTables / C2DArray)
local RT_TABLES = { m_tProficiencySlots = 'PROFS', m_tAbilityDualClassSrcReq = 'ABDCSCRQ', m_tAbilityDualClassDstReq = 'ABDCDSRQ',
	m_tClassHitPointsTables = 'HPCLASS', m_tDualClassAllowed = 'DUALCLAS', m_tClassAbbreviations = 'LUABBR', m_tNumLevelUpAbilities = 'LUNUMAB' }
local function rtCheck(c)
	local rules = EngineGlobals.g_pBaldurChitin.m_pObjectGame.m_ruleTables
	check(c, 'm_ruleTables is an object', rules ~= nil, tostring(rules))
	for field, res in pairs(RT_TABLES) do
		local t = rules[field]
		local file = EEex_Resource_Load2DA(res)
		local sx, sy = t:getDimensions()
		local bad, cells = {}, 0
		for y = 0, sy - 1 do
			local row = t:getRowLabel(y)
			for x = 0, sx - 1 do
				local col = t:getColumnLabel(x)
				local got = t:getAtLabels(col, row)
				local want = file:getAtPoint(file:findColumnLabel(col), file:findRowLabel(row))
				cells = cells + 1
				if got ~= want and #bad < 3 then bad[#bad + 1] = ('%s/%s %s ~= file %s'):format(col, row, got, want) end
			end
		end
		check(c, ('%s (%s.2DA, %dx%d): every cell equals the file'):format(field, res, sx, sy), sx > 0 and sy > 0 and #bad == 0,
			#bad > 0 and table.concat(bad, '; ') or (cells .. ' cells'))
	end
	local hp = rules.m_tClassHitPointsTables
	local cell = hp:GetAtLabels('TABLE', 'FIGHTER_THIEF')
	local old = cell.m_pchData:get()
	cell:SetFromChars('HPTHIEF')
	local lent = hp:getAtLabels('TABLE', 'FIGHTER_THIEF')
	cell:SetFromChars(old)
	check(c, 'GetAtLabels + SetFromChars lends a cell and gives it back', lent == 'HPTHIEF' and hp:getAtLabels('TABLE', 'FIGHTER_THIEF') == old,
		('%s -> %s -> %s'):format(old, lent, hp:getAtLabels('TABLE', 'FIGHTER_THIEF')))
	check(c, 'missing labels: -1 and the default value', hp:findRowLabel('NO_SUCH_ROW') == -1 and hp:getAtLabels('TABLE', 'NO_SUCH_ROW') == hp.m_default.m_pchData:get(),
		hp.m_default.m_pchData:get())
	return true
end

local function phasesOf(c)
	if c.rt then return { rtCheck } end
	local p = { setup, 'wait', settled }
	if c.apr then p[#p + 1] = 'wait' p[#p + 1] = openCharacter p[#p + 1] = 'wait' p[#p + 1] = 'wait' p[#p + 1] = aprCheck return p end
	if c.dualTo then
		for _, f in ipairs({ openCharacter, clickDual, runDual, 'wait', dualResult }) do p[#p + 1] = f end
	end
	for _ in ipairs(c.rounds) do
		for _, f in ipairs({ xpRound, 'wait', settled, 'levelups', roundResult }) do p[#p + 1] = f end
	end
	return p
end

-- The save for the reload run: a Fighter/Warlock at 5,000 XP (F2/W2), then SaveGame(9).
local SAVECASE = { id = 'SAVE', what = 'Fighter/Warlock (Fiend) at 5,000 XP, saved', cls = 9, parts = { FIGHTER, THIEF },
	wl = { pair = 2, patron = 'fiend' }, careers = { [THIEF] = pairRule('fiend') }, rounds = { { xp = 5000, want = { [FIGHTER] = 2, [THIEF] = 2 } } } }
local function queue(s, sprite) if sprite then pcall(EEex_Action_QueueResponseStringOnAIBase, s, sprite) end end
local function saveGame(c)
	queue('SaveGame(9)', P(0))
	out('   SAVE: SaveGame(9) queued')
	return true
end
local function waitSaved(c)
	c.saveWait = (c.saveWait or 0) + 1
	return c.saveWait > 6
end

-- Reload: the saved Fighter/Warlock keeps its rules, levels and records, and levels up with them.
local RELOAD = { id = 'RELOAD', what = 'Fighter/Warlock (Fiend) after reload', cls = 9, parts = { FIGHTER, THIEF },
	careers = { [THIEF] = pairRule('fiend') }, rounds = { { xp = 5000, want = { [FIGHTER] = 3, [THIEF] = 3 } } } }
local function reloadChecks(c)
	local sp = P(0)
	local g = IEX_Career_Get(sp, THIEF)
	out(('== RELOAD: class %s, levels %d/%d, xp %d, career %s'):format(tostring(sp.m_typeAI.m_Class), sp.m_baseStats.m_level1,
		sp.m_baseStats.m_level2, sp.m_baseStats.m_xp, g and ('xp ' .. tostring(g.xp) .. ' thac0 ' .. tostring(g.thac0) .. ' attacks ' .. tostring(g.attacks) .. ' aprLevel ' .. tostring(g.aprLevel) .. ' symbol ' .. tostring(g.symbol)) or 'nil'))
	check(c, 'rules saved with the creature', g ~= nil and g.xp == 'MAGE' and g.attacks == 'MO_WLFIEND' and g.thac0 == nil)
	check(c, 'pair saved (MOWL_PARTNER 2, MOWL_FIEND 1)', EEex_Sprite_GetLocalInt(sp, 'MOWL_PARTNER') == 2 and EEex_Sprite_GetLocalInt(sp, 'MOWL_FIEND') == 1)
	check(c, 'no rules on the fighter slot', IEX_Career_Get(sp, FIGHTER) == nil)
	check(c, 'class and levels saved (F2/W2 at 5000)', sp.m_typeAI.m_Class == 9 and sp.m_baseStats.m_level1 == 2 and sp.m_baseStats.m_level2 == 2 and sp.m_baseStats.m_xp == 5000)
	local rec = records(sp, c)
	check(c, 'records after reload: Warlock next level at MAGE XPLEVEL 3 (5000)', rec[THIEF] and rec[THIEF].next == 5000, rec[THIEF] and rec[THIEF].next)
	c.round = 0
	return true
end

-- Driver -------------------------------------------------------------------------------------------------------
local function row(c)
	S.rows[#S.rows + 1] = ('| %s | %s | %s |'):format(c.id, c.what,
		(c.fails or 0) == 0 and ('PASS ' .. (c.checks or 0)) or ('FAIL ' .. c.fails .. '/' .. (c.checks or 0) .. ': ' .. c.failText))
end

local function finishAll()
	out('')
	out('| case | what | result |')
	out('|---|---|---|')
	for _, r in ipairs(S.rows) do out(r) end
	out(('summary: %d pass, %d fail'):format(S.passes, S.fails))
	S.state = 'done'
	S.status('DONE ' .. S.passes .. ' pass ' .. S.fails .. ' fail')
end

local function tickCase()
	if not S.cases then
		if MODE == 'reload' then
			RELOAD.phases = { reloadChecks }
			for _, f in ipairs({ xpRound, 'wait', settled, 'levelups', roundResult }) do RELOAD.phases[#RELOAD.phases + 1] = f end
			S.cases = { RELOAD }
		else
			S.cases = {}
			for _, c in ipairs(CASES) do S.cases[#S.cases + 1] = c end
			SAVECASE.phases = phasesOf(SAVECASE)
			SAVECASE.phases[#SAVECASE.phases + 1] = saveGame
			SAVECASE.phases[#SAVECASE.phases + 1] = waitSaved
			S.cases[#S.cases + 1] = SAVECASE
		end
		S.ci, S.pi, S.wait = 1, 1, 0
	end
	local c = S.cases[S.ci]
	if not c then finishAll() return end
	c.phases = c.phases or phasesOf(c)
	local ph = c.phases[S.pi]
	if not ph then row(c) S.ci, S.pi = S.ci + 1, 1 return end
	if ph == 'wait' then
		S.wait = S.wait + 1
		if S.wait >= 2 then S.wait = 0 S.pi = S.pi + 1 end
		return
	end
	if ph == 'levelups' then
		if c.inLevel then
			if runLevelUp(c) then c.inLevel = false toWorld() end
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
		-- let the start-up finish first (the mods' M_*.lua files and their hooks): under Wine the first F12 can come
		-- before them, and a save loaded that early crashed the engine (game+0x3edf65)
		S.boot = (S.boot or 0) + 1
		if S.boot < 6 then return end
		local i = IEX_Multiclass and IEX_Multiclass() or {}
		out(('mode %s; IEX_Multiclass installed=%s sites=%s; IEX_Career_API=%s; IEX_Features.career=%s'):format(MODE,
			tostring(i.installed), tostring(i.sites), tostring(IEX_Career_API), tostring(IEX_Features and IEX_Features.career)))
		if not IEX_Career_API then out('FAIL: IEX_Career_API missing') S.fails = S.fails + 1 end
		S.state = 'loadscreen'
		S.status('opening load screen - keys')
		startEngine:OnLoadGameButtonClick()
	elseif S.state == 'loadscreen' then
		local want = MODE == 'reload' and 'a quick save' or 'CAREER'
		for _, f in ipairs(gameSaves and gameSaves.files or {}) do
			local label = tostring(f.slotName or '') .. '|' .. tostring(f.fileName or '')
			out('save listed: ' .. label)
			-- SaveGame(9) writes a quick save ("Quick-Save-N")
			local hit = MODE == 'reload' and not label:find('CAREER', 1, true)
				or (MODE ~= 'reload' and label:find('CAREER', 1, true) and not label:find('000000009', 1, true))
			if hit then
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
	if key ~= EEex_Key_GetFromName('F12') then return end
	local ok, err = pcall(onKey)
	if not ok then out('key step error: ' .. tostring(err)) end
end)
pcall(EEex_Menu_AddMainFileLoadedListener, function() S.status('main file loaded - keys') end)
S.status('probe loaded')
