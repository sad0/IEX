--[[
Multikit high level ability probe (tools/multiclass/run_hla_linux.sh / run_hla_wine.sh). Our own code. One game
session, cases on Player1 of the "HLATEST" save: Player1 becomes the class at level 1 with 0 XP, its CRE kit and the
kits of its other parts (LOCALS IEXMCKIT2 / IEXMCKIT3, multiclass_kits.cpp) set, gets HL_XP XP (opcode 104), then
level-ups until none is left (every panel answered, every high level ability pick taken). Checks, on the engine's own
level-up HLA panel (chargen.HLAs, from CRuleTables::GetLevelUpAbilities):
  - on: abilities that must be listed (a Shadowdancer part: LUTH4's Shadow Twin... GA_SPCL936-938);
  - off: abilities that must not be listed (the plain thief's traps GA_SPCL910-912 when the thief part is a
    Shadowdancer);
  - no duplicate, the picks of LUNUMAB.
Output IEX/hla_out.txt (PASS / FAIL lines, the HLAs offered, a summary table), status IEX/hla_status.txt; the
runner sends F11 while the status ends with "- keys" and grabs the screen on "SHOT <name> - keys". Never saves.
--]]

HL = HL or {}
local S = HL
S.lines = S.lines or {}
S.state = S.state or 'boot'
S.passes = S.passes or 0
S.fails = S.fails or 0
S.rows = S.rows or {}
local XP_GIVEN = HL_XP or 9000000
-- HL_STEP: XP given in steps of this size, every level-up taken after each step (as in play: the engine caps one
-- level-up at 24 picks, MAX_LEVELUP_ABILITIES); the picks of every HLA panel are added up (hlaTotal)
local XP_STEP = HL_STEP
local CAP = HL_CAP or 8000000

local function writeFile(name, text) if IEX_WriteFile then return IEX_WriteFile(name, text) end return false end
function S.status(s)
	if IEX_Log then pcall(IEX_Log, '[HL] ' .. tostring(s)) end
	pcall(writeFile, 'hla_status.txt', tostring(s) .. '\n')
end
function S.flush() pcall(writeFile, 'hla_out.txt', table.concat(S.lines, '\n') .. '\n') end
local function out(s) S.lines[#S.lines + 1] = s pcall(IEX_Log, '[HL] ' .. s) S.flush() end

local NG, CN, TN = 0x21, 0x32, 0x22
-- picks: high level abilities at 8,000,000 XP (LUNUMAB.2DA MULTI rows; IEX parts without one: DerivedFirstLevel);
-- on: resrefs the panel must list, and whether each is enabled when it opens (canAdd: spells need the part's top
-- spell level, LEVELUP_MAGE_HIGH / LEVELUP_PRIEST_HIGH).
-- kits: KITLIST row (LOCALS IEXMCKIT2 / IEXMCKIT3) and KITIDS value (CRE header)
local K = { WILDMAGE = { row = 30, kit = 0x80000000 }, OHTEMPUS = { row = 41, kit = 0x4029 },
	SHADOWDANCER = { row = 33, kit = 0x4021 }, ASSASIN = { row = 10, kit = 0x400A },
	SWASHBUCKLER = { row = 12, kit = 0x400C }, KENSAI = { row = 3, kit = 0x4003 },
	DWARVEN_DEFENDER = { row = 34, kit = 0x4022 }, GRIZZLY_BEAR = { row = 39, kit = 0x4027 }, STALKER = { row = 8, kit = 0x4008 },
	TOTEMIC_DRUID = { row = 16, kit = 0x4010 }, XTHIEF = { row = 42, kit = 0x402A }, XFIGHTER = { row = 43, kit = 0x402B }, NONE = { row = 0, kit = 0x4000 } }
local CMT = 'CLERIC_MAGE_THIEF'
-- LUTH4 (Shadowdancer): GA_SPCL936-938 in place of LUTH0's traps GA_SPCL910-912; LUTH1 (Swashbuckler): GA_SPCL900 in
-- place of GA_SPCL916 (Use Any Item). Only names are checked (listed or not), not whether they can be picked.
local SD_ON = { SPCL936 = true, SPCL937 = true, SPCL938 = true }
local SD_OFF = { SPCL910 = true, SPCL911 = true, SPCL912 = true }
local TH_ON = { SPCL910 = true, SPCL911 = true, SPCL912 = true }
local TH_OFF = { SPCL936 = true, SPCL937 = true, SPCL938 = true }
local function merge(...)
	local r = {}
	for _, t in ipairs({ ... }) do for k, v in pairs(t) do r[k] = v end end
	return r
end
local CASES = {
	{ id = 'T0', from = 'THIEF', align = CN, cre = 'SHADOWDANCER', what = 'single thief, Shadowdancer (engine control)',
	  on = SD_ON, off = SD_OFF },
	{ id = 'T1', from = 'THIEF', align = CN, cre = 'NONE', what = 'single thief, no kit (engine control)',
	  on = TH_ON, off = TH_OFF },
	{ id = 'M1', from = CMT, align = CN, cre = 'WILDMAGE', k2 = 'OHTEMPUS', k3 = 'SHADOWDANCER',
	  what = 'C/M/T: WM (CRE) + Tempus + SD (IEXMCKIT3), the report', on = merge(SD_ON, { SPPR721 = true, SPCL928 = true }),
	  off = SD_OFF },
	{ id = 'M2', from = CMT, align = CN, cre = 'SHADOWDANCER', what = 'C/M/T: SD (CRE), no other kit',
	  on = SD_ON, off = SD_OFF },
	{ id = 'M3', from = CMT, align = CN, cre = 'WILDMAGE', k2 = 'SHADOWDANCER', what = 'C/M/T: WM (CRE) + SD (IEXMCKIT2)',
	  on = SD_ON, off = SD_OFF },
	{ id = 'M4', from = CMT, align = CN, cre = 'NONE', k3 = 'SWASHBUCKLER', what = 'C/M/T: Swashbuckler (IEXMCKIT3)',
	  on = { SPCL900 = true }, off = { SPCL916 = true } },
	{ id = 'M5', from = CMT, align = CN, cre = 'WILDMAGE', what = 'C/M/T: WM (CRE), plain thief',
	  on = TH_ON, off = TH_OFF },
	{ id = 'V1', from = 'MAGE_THIEF', align = CN, cre = 'WILDMAGE', k2 = 'SHADOWDANCER',
	  what = 'vanilla M/T: WM (CRE) + SD (IEXMCKIT2)', on = SD_ON, off = SD_OFF },
	{ id = 'V2', from = 'MAGE_THIEF', align = CN, cre = 'NONE', what = 'vanilla M/T, no kit (control: LUMT0)',
	  on = merge(TH_ON, { SPCL928 = true }), off = TH_OFF },
	{ id = 'V3', from = 'FIGHTER_THIEF', align = CN, cre = 'KENSAI', k2 = 'SHADOWDANCER',
	  what = 'vanilla F/T: Kensai (CRE) + SD (IEXMCKIT2)', on = merge(SD_ON, { SPCL900 = true }), off = SD_OFF },
	-- every kit whose LUABBR table differs from its class's (BG2EE / EET: SWASHBUCKLER Th1, SHADOWDANCER Th4,
	-- DWARVEN_DEFENDER Fi4 = Fi0's rows, GRIZZLY_BEAR "bea") in the game's multiclasses
	{ id = 'K1', from = 'FIGHTER_THIEF', align = CN, cre = 'SWASHBUCKLER', what = 'vanilla F/T: Swashbuckler (CRE)',
	  on = { SPCL900 = true, SPCL904 = true }, off = { SPCL916 = true } },
	{ id = 'K2', from = 'MAGE_THIEF', align = CN, cre = 'WILDMAGE', k2 = 'SWASHBUCKLER',
	  what = 'vanilla M/T: WM (CRE) + Swashbuckler (IEXMCKIT2)', on = { SPCL900 = true, SPCL910 = true, SPCL928 = true },
	  off = { SPCL916 = true } },
	{ id = 'K3', from = 'CLERIC_THIEF', align = CN, cre = 'SWASHBUCKLER', what = 'vanilla C/T: Swashbuckler (CRE)',
	  on = { SPCL900 = true, SPPR721 = true }, off = { SPCL916 = true } },
	{ id = 'K4', from = 'CLERIC_THIEF', align = CN, cre = 'OHTEMPUS', k2 = 'SHADOWDANCER',
	  what = 'vanilla C/T: Tempus (CRE) + SD (IEXMCKIT2)', on = merge(SD_ON, { SPPR721 = true }), off = SD_OFF },
	{ id = 'K5', from = 'FIGHTER_MAGE_THIEF', align = CN, cre = 'WILDMAGE', k2 = 'SHADOWDANCER', k3 = 'KENSAI',
	  what = 'vanilla F/M/T: WM (CRE) + SD + Kensai', on = merge(SD_ON, { SPCL900 = true, SPCL928 = true }), off = SD_OFF },
	{ id = 'K6', from = 'FIGHTER_THIEF', align = CN, cre = 'DWARVEN_DEFENDER', k2 = 'SHADOWDANCER',
	  what = 'vanilla F/T: Dwarven Defender (CRE) + SD (Fi4 = Fi0 rows)',
	  on = merge(SD_ON, { SPCL900 = true, SPCL904 = true, SPCL908 = true }), off = SD_OFF },
	{ id = 'K7', from = 'FIGHTER_MAGE', align = CN, cre = 'GRIZZLY_BEAR', what = 'vanilla F/M: Grizzly Bear (CRE, LUBEA)',
	  on = { SPCL922 = true, SPCL928 = true, SPCL904 = true, SPCL908 = true } },
	{ id = 'K8', from = 'FIGHTER_CLERIC', align = CN, cre = 'KENSAI', k2 = 'OHTEMPUS',
	  what = 'vanilla F/C: Kensai + Tempus (same tables: unchanged)', on = { SPCL900 = true, SPCL904 = true, SPPR721 = true } },
	{ id = 'K9', from = 'CLERIC_RANGER', align = 0x12, cre = 'OHTEMPUS', k2 = 'STALKER',
	  what = 'vanilla C/R: Tempus + Stalker (same tables: unchanged)', on = { SPCL900 = true, SPPR721 = true } },
	{ id = 'K10', from = 'FIGHTER_DRUID', align = 0x22, cre = 'TOTEMIC_DRUID', k2 = 'KENSAI',
	  what = 'vanilla F/D: Totemic + Kensai (same tables: unchanged)', on = { SPCL900 = true, SPPR721 = true } },
	-- HLA pick counts (HL_STEP runs): no list checks
	{ id = 'N1', from = 'FIGHTER', align = CN, cre = 'NONE', what = 'single fighter' },
	{ id = 'N2', from = 'FIGHTER_MAGE', align = CN, cre = 'NONE', what = 'vanilla F/M' },
	{ id = 'N3', from = 'FIGHTER_MAGE_THIEF', align = CN, cre = 'NONE', what = 'vanilla F/M/T' },
	{ id = 'N4', from = 'FIGHTER_SORCERER_THIEF', align = CN, cre = 'NONE', what = 'IEX F/Sorc/T' },
	{ id = 'N5', from = CMT, align = CN, cre = 'NONE', what = 'IEX C/M/T' },
	-- a mod's kits with tables of their own (HL_MODKIT copies: probe/make_modkit.py): XTHIEF (LUXT0) and XFIGHTER (LUXF0)
	{ id = 'X1', from = 'MAGE_THIEF', align = CN, cre = 'WILDMAGE', k2 = 'XTHIEF', what = 'vanilla M/T: WM + mod thief kit (LUXT0)',
	  on = { SPCL922 = true, SPCL936 = true, SPCL913 = true, SPCL928 = true }, off = { SPCL910 = true, SPCL911 = true, SPCL912 = true, SPCL916 = true } },
	{ id = 'X2', from = 'FIGHTER_MAGE_THIEF', align = CN, cre = 'NONE', k3 = 'XTHIEF', what = 'vanilla F/M/T: mod thief kit (IEXMCKIT3)',
	  on = { SPCL922 = true, SPCL936 = true, SPCL900 = true, SPCL928 = true }, off = { SPCL910 = true, SPCL911 = true, SPCL912 = true, SPCL916 = true } },
	{ id = 'X3', from = CMT, align = CN, cre = 'WILDMAGE', k2 = 'OHTEMPUS', k3 = 'XTHIEF', what = 'IEX C/M/T: WM + Tempus + mod thief kit (IEXMCKIT3)',
	  on = { SPCL922 = true, SPCL936 = true, SPPR721 = true, SPCL928 = true }, off = { SPCL910 = true, SPCL911 = true, SPCL912 = true, SPCL916 = true } },
	{ id = 'X4', from = 'FIGHTER_MAGE', align = CN, cre = 'XFIGHTER', what = 'vanilla F/M: mod fighter kit (LUXF0, CRE)',
	  on = { SPCL900 = true, SPCL935 = true, SPCL922 = true, SPCL928 = true }, off = { SPCL901 = true, SPCL904 = true, SPCL908 = true } },
	{ id = 'X5', from = 'FIGHTER_MAGE_THIEF', align = CN, cre = 'WILDMAGE', k2 = 'XFIGHTER', k3 = 'XTHIEF',
	  what = 'vanilla F/M/T: WM + both mod kits', on = { SPCL900 = true, SPCL935 = true, SPCL922 = true, SPCL936 = true },
	  off = { SPCL901 = true, SPCL904 = true, SPCL910 = true, SPCL916 = true } },
	{ id = 'I3', from = 'FIGHTER_SORCERER_THIEF', align = CN, cre = 'NONE', what = 'IEX F/Sorc/T no kit (non-regression)',
	  picks = 20, on = { SPCL900 = true, SPCL928 = true, SPCL910 = true } },
	{ id = 'I2', from = 'FIGHTER_SORCERER', align = CN, cre = 'NONE', what = 'IEX F/Sorc (non-regression)', picks = 18,
	  on = { SPCL900 = true, SPCL928 = true, SPWI920 = true } },
	{ id = 'I2s', from = 'SHAMAN_MONK', align = 0x12, cre = 'NONE', what = 'IEX Shaman/Monk (non-regression)', picks = 18,
	  on = { SPPR721 = true, SPPR751 = true, SPCL940 = true, SPCL900 = true } },
}
if HL_ONLY then
	local keep = {}
	for _, c in ipairs(CASES) do if HL_ONLY[c.id] then keep[#keep + 1] = c end end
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
	c.hlaTotal = (c.hlaTotal or 0) + (tonumber(chargen.numHLAs) or 0)
	c.hlaPanels = (c.hlaPanels or 0) + 1
	c.hlaEver = true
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
			local ok = got ~= nil
			check(c, 'HLA ' .. r .. ' listed', ok, 'got ' .. tostring(got) .. (had and ', already owned' or ''))
		end
		for r in pairs(c.off or {}) do
			local got = false
			for _, h in ipairs(chargen.HLAs or {}) do
				if tostring(h.resref):upper() == r then got = true end
			end
			check(c, 'HLA ' .. r .. ' not listed', not got)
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
	if not (ok and clickable) then
		-- the button stays greyed when the engine finds no pick to make (m_nHLACount, m_bNoHLAAvailable): open the panel
		-- once anyway, to see the list GetLevelUpAbilities gives
		if c.hlaForced then return nil end
		c.hlaForced = true
		out(('   %s HLA button not clickable (HLA count %s, none available %s): panel opened anyway'):format(c.id,
			tostring(try(function() return createCharScreen.m_nHLACount end)),
			tostring(try(function() return createCharScreen.m_bNoHLAAvailable end))))
	end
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
	local kit = K[c.cre or 'NONE'].kit
	b.m_mageSpecUpperWord, b.m_mageSpecialization = bit32.rshift(kit, 16), bit32.band(kit, 0xffff)
	for _, f in ipairs({ 'm_STRBase', 'm_INTBase', 'm_WISBase', 'm_DEXBase', 'm_CONBase', 'm_CHRBase' }) do
		pcall(function() b[f] = 18 end)
	end
	pcall(function() b.m_STRExtraBase = 0 end)
	for _, n in ipairs({ 'IEXDUAL', 'IEXDUAL2' }) do EEex_Sprite_SetLocalInt(sp, n, 0) end
	EEex_Sprite_SetLocalInt(sp, 'IEXMCKIT2', c.k2 and K[c.k2].row or 0)
	EEex_Sprite_SetLocalInt(sp, 'IEXMCKIT3', c.k3 and K[c.k3].row or 0)
	pcall(EEex_GameObject_ApplyEffect, sp, { effectID = 0, durationType = 0, duration = 1, effectAmount = 0,
		sourceID = sp.m_id, sourceTarget = sp.m_id })
	out(('== %s: %s; %s (%d), %d parts, CRE kit 0x%x, IEXMCKIT2 %d, IEXMCKIT3 %d, level 1, XP 0'):format(c.id, c.what or '', c.from, id, #p,
		kit, EEex_Sprite_GetLocalInt(sp, 'IEXMCKIT2'), EEex_Sprite_GetLocalInt(sp, 'IEXMCKIT3')))
	return true
end

local function giveXP(c)
	-- the derived XP stat only follows while the world runs (not on the record screen the level-up loop ends on)
	if XP_STEP and e:GetActiveEngine() ~= worldScreen then toWorld() return false end
	local sp = P(0)
	local amount = XP_GIVEN
	if XP_STEP then
		c.given = c.given or 0
		amount = math.min(XP_STEP, XP_GIVEN - c.given)
		c.given = c.given + amount
	end
	pcall(EEex_GameObject_ApplyEffect, sp, { effectID = 104, durationType = 1, effectAmount = amount, dicesize = 0,
		sourceID = sp.m_id, sourceTarget = sp.m_id })
	out(('   %s: +%d XP (opcode 104)'):format(c.id, amount))
	c.stable, c.lastX = 0, nil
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
	if XP_STEP then
		-- the stat of this step: min(XP given so far, cap)
		local want = math.min(c.given or 0, CAP)
		if x ~= want and c.settle < 40 then return false end
		if x ~= want then out(('   %s: XP stat %s after 40 ticks, want %d'):format(c.id, tostring(x), want)) end
		return true
	end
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
	if c.lvTries > (XP_STEP and 300 or 40) or (c.stuckOnce and c.lvTries > 2) then check(c, 'level-ups end', false, 'more than 40') return 'none' end
	c.hlaSeen, c.hlaForced = false, false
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
	check(c, 'high level abilities offered and taken', c.hlaEver == true and (c.hlaOffered or 0) > 0,
		('offered %s, picks %s, taken: %s'):format(tostring(c.hlaOffered), tostring(c.hlaPicks0), tostring(c.hlaTaken)))
	out(('   %s: HLA picks in all: %s over %s panel(s), %d level-up(s)'):format(c.id, tostring(c.hlaTotal), tostring(c.hlaPanels), c.lvTries or 0))
	c.recordShot = true
	return true
end

local function openRecord(c)
	pcall(function() e:SelectEngine(characterScreen) end)
	S.status('SHOT record-' .. c.id .. ' - keys')
	return true
end

local function phasesOf(c)
	if XP_STEP then
		local ph = { setup, 'wait', 'wait' }
		for _ = 1, math.ceil(XP_GIVEN / XP_STEP) do
			ph[#ph + 1] = giveXP
			ph[#ph + 1] = settled
			ph[#ph + 1] = 'levelups'
		end
		for _, f in ipairs({ capResult, levelResult }) do ph[#ph + 1] = f end
		return ph
	end
	return { setup, 'wait', 'wait', giveXP, settled, capResult, 'levelups', levelResult, openRecord, 'wait', 'wait', 'wait' }
end

local function row(c)
	S.rows[#S.rows + 1] = ('| %s | %s (%s) | %s | %s | %s | %s | %s |'):format(c.id, c.from, tostring(c.classId),
		tostring(c.xpStat), tostring(c.levels), tostring(c.hlaTotal), tostring(c.hlaTaken),
		(c.fails or 0) == 0 and ('PASS ' .. (c.checks or 0)) or ('FAIL ' .. c.fails .. '/' .. (c.checks or 0) .. ': ' .. c.failText))
end

local function finishAll()
	toWorld()
	out('')
	out('| case | class | XP stat | levels | HLA picks | HLAs taken | result |')
	out('|---|---|---|---|---|---|---|')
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
			if label:find('HLATEST', 1, true) then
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
