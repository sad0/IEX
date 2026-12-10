--[[
Multiclass kit identity probe (tools/multiclass/run_kitid_linux.sh / run_kitid_wine.sh). Our own code.
Checks the kits a multiclass keeps for its other parts (LOCALS IEXMCKIT2 / IEXMCKIT3, multiclass_kits.cpp) where the
engine reads the kit: Player1 of the "KITID" save, reloaded for every case, all parts at level 12.
  wild     GetCasterLevel(SPWI102, wild 1) for every LVLMODWM column (m_unk4c6f written), KID_CASTS
           SpellNoDecRES casts (Armor effect m_casterLevel) and KID_SURGES ForceSpellRES casts with the surge roll
           written 0 in the casterLevel listener: wild mage bit 31 kept by GetKitMask (CombinedKitMask, item rule);
  items    two test rings (runner: KTWM.ITM kit flag Wild Mage 0x80000000, KTABJ.ITM kit flag Abjurer 0x40) given to
           Player1, then CInfGame::CheckItemUsable(sprite) (test method) and CInfGame::SwapItemPersonal into a ring
           slot (IEX_Eng_SwapItemPersonal): the "Multiclass Item Usability" rule at the two item call sites of GetKitMask;
  hide     a hostile gnoll without scripts created next to Player1 (thief skills set high), Hide(): stealth mode (m_nModalState 3)
           in sight only for a Shadowdancer kit (CRE kit, or another part's);
  backstab m_derivedStats.m_nBackstabDamageMultiplier after a stat rebuild (GetBackstabDamageMultiplier ->
           GetBackstabMultiplier); with KID_SNEAK (3E sneak attack option on) the record screen's sneak attack dice
           and crippling strike (CGameSprite::UpdateLuaStats -> GetSneakAttack / GetCripplingStrike: characters[id].proficiencies.class_skills), compared with
           BACKSTAB / SNEAKATT / CRIPPSTR.2DA at the thief level.
Output IEX/kitid_out.txt, status IEX/kitid_status.txt (the runner sends F11 while it ends with "- keys"). Never saves.
--]]

KID = KID or {}
local S = KID
S.lines = S.lines or {}
S.state = S.state or 'boot'
S.rows = S.rows or {}
local CASTS = KID_CASTS or 12
local SURGES = KID_SURGES or 4
local SPELL = 'SPWI102'
local LEVEL = 12
local CAST_WAIT = KID_CAST_WAIT or 6
local WAIT = KID_WAIT or 1  -- extra waits on the slower Wine build

local function writeFile(name, text) if IEX_WriteFile then return IEX_WriteFile(name, text) end return false end
function S.status(s)
	if IEX_Log then pcall(IEX_Log, '[KID] ' .. tostring(s)) end
	pcall(writeFile, 'kitid_status.txt', tostring(s) .. '\n')
end
function S.flush() pcall(writeFile, 'kitid_out.txt', table.concat(S.lines, '\n') .. '\n') end
local function out(s) S.lines[#S.lines + 1] = s pcall(IEX_Log, '[KID] ' .. s) S.flush() end

-- KITLIST rows (BG2EE 2.7.3 = EET 2.7.3): row, kit value (KITIDS)
local K = { WILDMAGE = { row = 30, kit = 0x80000000 }, OHTEMPUS = { row = 41, kit = 0x4029 },
	SHADOWDANCER = { row = 33, kit = 0x4021 }, ABJURER = { row = 22, kit = 0x40 }, ASSASIN = { row = 10, kit = 0x400A },
	KENSAI = { row = 3, kit = 0x4003 }, NONE = { row = 0, kit = 0x4000 } }
local VANILLA = { MAGE = { 1, { 1 } }, THIEF = { 4, { 4 } }, MAGE_THIEF = { 13, { 1, 4 } },
	FIGHTER_THIEF = { 9, { 2, 4 } } }
local CMT = 'CLERIC_MAGE_THIEF'

-- wild: wild mage expected (nil = not tested); items: usable expected per ring; hide: hiding in sight expected;
-- bs: BACKSTAB / SNEAKATT / CRIPPSTR row expected
local CASES = {
	{ id = 'A', what = 'single Wild Mage (control)', from = 'MAGE', cre = 'WILDMAGE', wild = true },
	{ id = 'B', what = 'vanilla M/T: WM (CRE) + SD (IEXMCKIT2), Restrictive', from = 'MAGE_THIEF', cre = 'WILDMAGE',
	  k2 = 'SHADOWDANCER', wild = true, items = { KTWM = false, KTABJ = true } },
	{ id = 'C', what = 'C/M/T: WM (CRE) + Tempus + SD, Restrictive', from = CMT, cre = 'WILDMAGE', k2 = 'OHTEMPUS',
	  k3 = 'SHADOWDANCER', wild = true, items = { KTWM = false, KTABJ = true } },
	{ id = 'Cadd', what = 'C/M/T: WM (CRE) + Tempus + SD, Additive', from = CMT, cre = 'WILDMAGE', k2 = 'OHTEMPUS',
	  k3 = 'SHADOWDANCER', rule = 1, wild = true, items = { KTWM = true, KTABJ = true } },
	{ id = 'D', what = 'C/M/T: Tempus (CRE) + WM (IEXMCKIT2) + SD, Restrictive', from = CMT, cre = 'OHTEMPUS',
	  k2 = 'WILDMAGE', k3 = 'SHADOWDANCER', wild = true, items = { KTWM = false, KTABJ = true } },
	{ id = 'Dadd', what = 'C/M/T: Tempus (CRE) + WM (IEXMCKIT2) + SD, Additive', from = CMT, cre = 'OHTEMPUS',
	  k2 = 'WILDMAGE', k3 = 'SHADOWDANCER', rule = 1, wild = true, items = { KTWM = true, KTABJ = true } },
	{ id = 'Badd', what = 'vanilla M/T: WM + SD, Additive (rule is for IEX classes only)', from = 'MAGE_THIEF',
	  cre = 'WILDMAGE', k2 = 'SHADOWDANCER', rule = 1, wild = true, items = { KTWM = false, KTABJ = true } },
	{ id = 'F', what = 'C/M/T: Abjurer (CRE) + Tempus + SD, Restrictive', from = CMT, cre = 'ABJURER', k2 = 'OHTEMPUS',
	  k3 = 'SHADOWDANCER', wild = false, items = { KTWM = true, KTABJ = false } },
	{ id = 'Fadd', what = 'C/M/T: Abjurer (CRE) + Tempus + SD, Additive', from = CMT, cre = 'ABJURER', k2 = 'OHTEMPUS',
	  k3 = 'SHADOWDANCER', rule = 1, wild = false, items = { KTWM = true, KTABJ = true } },
	{ id = 'G', what = 'C/M/T: no CRE kit + Tempus + SD', from = CMT, cre = 'NONE', k2 = 'OHTEMPUS', k3 = 'SHADOWDANCER',
	  wild = false },

	{ id = 'H0', what = 'single thief, Shadowdancer (engine control)', from = 'THIEF', cre = 'SHADOWDANCER', hide = true },
	{ id = 'H0n', what = 'single thief, no kit (enemy in sight control)', from = 'THIEF', cre = 'NONE', hide = false },
	{ id = 'H1', what = 'C/M/T: WM (CRE) + Tempus + SD (IEXMCKIT3)', from = CMT, cre = 'WILDMAGE', k2 = 'OHTEMPUS',
	  k3 = 'SHADOWDANCER', hide = true },
	{ id = 'H1b', what = 'C/M/T: WM (CRE) + SD (IEXMCKIT2) + Tempus', from = CMT, cre = 'WILDMAGE', k2 = 'SHADOWDANCER',
	  k3 = 'OHTEMPUS', hide = true },
	{ id = 'H2', what = 'C/M/T: WM (CRE) + Tempus, no SD (control)', from = CMT, cre = 'WILDMAGE', k2 = 'OHTEMPUS',
	  hide = false },
	{ id = 'H3', what = 'vanilla M/T: WM (CRE) + SD (IEXMCKIT2)', from = 'MAGE_THIEF', cre = 'WILDMAGE',
	  k2 = 'SHADOWDANCER', hide = true },

	{ id = 'S0', what = 'single thief, Shadowdancer (engine control)', from = 'THIEF', cre = 'SHADOWDANCER', bs = 'SHADOWDANCER' },
	{ id = 'S0a', what = 'single thief, Assassin (engine control)', from = 'THIEF', cre = 'ASSASIN', bs = 'ASSASIN' },
	{ id = 'S1', what = 'C/M/T: SD (IEXMCKIT3) only', from = CMT, cre = 'NONE', k3 = 'SHADOWDANCER', bs = 'SHADOWDANCER' },
	{ id = 'S2', what = 'C/M/T: Assassin (IEXMCKIT3) only', from = CMT, cre = 'NONE', k3 = 'ASSASIN', bs = 'ASSASIN' },
	{ id = 'S3', what = 'C/M/T: no kit', from = CMT, cre = 'NONE', bs = 'THIEF' },
	{ id = 'S4', what = 'vanilla F/T: Assassin (CRE)', from = 'FIGHTER_THIEF', cre = 'ASSASIN', bs = 'ASSASIN' },
	{ id = 'S5', what = 'vanilla F/T: Kensai (CRE) + Assassin (IEXMCKIT2)', from = 'FIGHTER_THIEF', cre = 'KENSAI',
	  k2 = 'ASSASIN', bs = 'ASSASIN' },
	{ id = 'S6', what = 'C/M/T: WM (CRE) + Tempus + SD (the report)', from = CMT, cre = 'WILDMAGE', k2 = 'OHTEMPUS',
	  k3 = 'SHADOWDANCER', bs = 'SHADOWDANCER' },
}
if KID_SNEAK then
	local keep = {}
	for _, c in ipairs(CASES) do if c.bs then keep[#keep + 1] = c end end
	CASES = keep
end
if KID_ONLY then
	local keep = {}
	for _, c in ipairs(CASES) do if KID_ONLY[c.id] then keep[#keep + 1] = c end end
	CASES = keep
end

local function P(i) return EEex_Sprite_GetInPortrait(i) end
local function try(f, ...) local ok, v = pcall(f, ...) if ok then return v end return 'error: ' .. tostring(v) end
local function addr(ud) return EEex_UDToPtr(ud) end
local OFF
local function offsets()
	if OFF then return OFF end
	local base = IEX_Platform == 'win64' and 0x4c86 or 0x4c6e  -- m_effectProbabilityRoll (engine descriptions)
	OFF = { col = base + 1, surge = base + 2 }
	return OFF
end
local function col(sp) return EEex_ReadU8(addr(sp) + offsets().col) end
local function setCol(sp, v) EEex_WriteU8(addr(sp) + offsets().col, v) end
local function surgeRoll(sp) return EEex_ReadU8(addr(sp) + offsets().surge) end
local function setSurge(sp, v) EEex_WriteU8(addr(sp) + offsets().surge, v) end
local function apply(sp, t)
	t.sourceID, t.sourceTarget = sp.m_id, sp.m_id
	EEex_GameObject_ApplyEffect(sp, t)
end
local function queue(text, sp) EEex_Action_QueueResponseStringOnAIBase(text, sp) end
local function game() return EEex_EngineGlobal_CBaldurChitin.m_pObjectGame end

local tables = {}
local function t2da(name)
	tables[name] = tables[name] or EEex_Resource_Load2DA(name)
	return tables[name]
end
local function mod(level, c) return tonumber(t2da('LVLMODWM'):getAtPoint(c, level - 1)) or 0 end
local function rowValue(name, row, level) return tonumber(t2da(name):getAtLabels(tostring(level), row) or '') end

local function classOf(name)
	if VANILLA[name] then return VANILLA[name][1], VANILLA[name][2] end
	for _, row in ipairs(IEX_Multiclass_Classes and IEX_Multiclass_Classes() or {}) do
		if row.name == name then
			local p = {}
			for i, c in ipairs(row.sub) do p[i] = c end
			return IEX_Multiclass_Assign(name), p
		end
	end
end
local function kitWord(sp)
	local b = sp.m_baseStats
	return b.m_mageSpecUpperWord * 65536 + b.m_mageSpecialization
end
-- the engine's own GetKitMask (direct call of test method IEX_TestKitMask: no IEX call site in between)
local function engineMask(sp)
	if not sp.IEX_TestKitMask then return nil end
	local ok, v = pcall(function() return sp:IEX_TestKitMask() end)
	return ok and bit32.band(v, 0xffffffff) or nil
end
local function wrapperLevel(sp, wild) return try(EEex_Sprite_GetCasterLevelForSpell, sp, SPELL, wild) end

S.calls = {}
local function register()
	if not IEX_NativeHook_AddListener then out('IEX_NativeHook_AddListener missing') return end
	local ok, why = IEX_NativeHook_AddListener('casterLevel', function(sp, res, ctype, school, level)
		if S.listening and sp and P(0) and sp.m_id == P(0).m_id and tostring(res):upper() == SPELL then
			S.calls[#S.calls + 1] = { level = level, col = col(sp), surge = surgeRoll(sp) }
			if S.forceSurge then setSurge(sp, 0) end
		end
	end)
	out(('casterLevel listener: %s %s'):format(tostring(ok), tostring(why or '')))
end
local function armorEffects(sp)
	local r = {}
	pcall(function()
		EEex_Utility_IterateCPtrList(sp.m_timedEffectList, function(eff)
			if eff.m_sourceRes:get():upper() == SPELL then r[#r + 1] = eff.m_casterLevel end
		end)
	end)
	return r
end
local function effectCount(sp)
	local n = 0
	pcall(function() EEex_Utility_IterateCPtrList(sp.m_timedEffectList, function() n = n + 1 end) end)
	return n
end

local function verdict(c, part, ok, detail)
	c.parts_ = c.parts_ or {}
	c.parts_[#c.parts_ + 1] = (ok and 'PASS ' or 'FAIL ') .. part
	if not ok then c.failed = true end
	out(('   %s %s %s%s'):format(c.id, ok and 'PASS' or 'FAIL', part, detail and (': ' .. detail) or ''))
end

-- Setup ---------------------------------------------------------------------------------------------------------
local function setup(c)
	local sp = P(0)
	local id, p = classOf(c.from)
	if not id then out(('%s: class %s unknown'):format(c.id, c.from)) return 'abort' end
	c.classId, c.parts = id, p
	IEX_Multiclass_SetOption('items', c.rule or 0)
	for _, f in ipairs({ 'm_typeAI', 'm_liveTypeAI', 'm_startTypeAI' }) do
		pcall(function() sp[f].m_Class = id sp[f].m_Race = 1 sp[f].m_Alignment = 0x23 end)
	end
	local b = sp.m_baseStats
	b.m_level1, b.m_level2, b.m_level3 = LEVEL, #p > 1 and LEVEL or 0, #p > 2 and LEVEL or 0
	local kit = K[c.cre].kit
	b.m_mageSpecUpperWord, b.m_mageSpecialization = bit32.rshift(kit, 16), bit32.band(kit, 0xffff)
	for _, f in ipairs({ 'm_INTBase', 'm_WISBase', 'm_DEXBase', 'm_CONBase', 'm_STRBase' }) do pcall(function() b[f] = 18 end) end
	EEex_Sprite_SetLocalInt(sp, 'IEXMCKIT2', c.k2 and K[c.k2].row or 0)
	EEex_Sprite_SetLocalInt(sp, 'IEXMCKIT3', c.k3 and K[c.k3].row or 0)
	for _, n in ipairs({ 'IEXDUAL', 'IEXDUAL2' }) do EEex_Sprite_SetLocalInt(sp, n, 0) end
	apply(sp, { effectID = 321, durationType = 1, res = SPELL })
	if c.hide ~= nil then
		-- thief skills high: hiding only fails for an enemy in sight (or a natural 100)
		apply(sp, { effectID = 275, durationType = 1, effectAmount = 200 })
		apply(sp, { effectID = 59, durationType = 1, effectAmount = 200 })
	end
	apply(sp, { effectID = 0, durationType = 0, duration = 1, effectAmount = 0 })
	queue('ClearActions(Myself)', sp)
	out(('== %s: %s; class %s (%d), parts %s, levels %d/%d/%d, items rule %d'):format(c.id, c.what, c.from, id,
		table.concat(p, ','), b.m_level1, b.m_level2, b.m_level3, c.rule or 0))
	return true
end

local function snapshot(c)
	local sp = P(0)
	c.engineMask = engineMask(sp)
	out(('   %s: CRE kit 0x%x, IEXMCKIT2 %d, IEXMCKIT3 %d, items option %s, class %d; engine GetKitMask (CRE only) %s; '
		.. 'IEX_Multiclass_KitMask %s; wizard casting level %s'):format(c.id, kitWord(sp),
		EEex_Sprite_GetLocalInt(sp, 'IEXMCKIT2'), EEex_Sprite_GetLocalInt(sp, 'IEXMCKIT3'),
		tostring(IEX_Multiclass_GetOption and IEX_Multiclass_GetOption('items')), sp.m_typeAI.m_Class,
		c.engineMask and ('0x%x'):format(c.engineMask) or 'n/a',
		IEX_Multiclass_KitMask and ('0x%x'):format(bit32.band(IEX_Multiclass_KitMask(sp) or 0, 0xffffffff)) or 'n/a',
		tostring(wrapperLevel(sp, false))))
	return true
end

-- Wild mage -----------------------------------------------------------------------------------------------------
local function table20(c)
	local sp = P(0)
	local saved = col(sp)
	local plain = wrapperLevel(sp, false)
	local got, changed, match, matchNone = {}, 0, 0, 0
	for k = 0, 19 do
		setCol(sp, k)
		local w = wrapperLevel(sp, true)
		got[#got + 1] = tostring(w)
		if w ~= plain then changed = changed + 1 end
		if w == math.max(plain + mod(plain, k), 1) then match = match + 1 end
		if w == plain then matchNone = matchNone + 1 end
	end
	setCol(sp, saved)
	c.tableWild = (match == 20 and changed > 0) and 'WILD' or (matchNone == 20 and 'none' or 'mixed')
	out(('   %s table: plain %s; wild by column 0..19: %s -> %s'):format(c.id, tostring(plain), table.concat(got, ' '),
		c.tableWild))
	return true
end
local function castStart(c)
	local sp = P(0)
	apply(sp, { effectID = 321, durationType = 1, res = SPELL })
	c.cast = { calls = #S.calls, n = effectCount(sp) }
	S.listening = true
	S.forceSurge = c.surging
	c.action = c.surging and 'ForceSpellRES' or 'SpellNoDecRES'
	queue(('%s("%s",Myself)'):format(c.action, SPELL), sp)
	return true
end
local function castEnd(c)
	local sp = P(0)
	local calls = {}
	for i = c.cast.calls + 1, #S.calls do calls[#calls + 1] = S.calls[i] end
	local eff = armorEffects(sp)
	local plain = wrapperLevel(sp, false)
	local first, lvl = calls[1], eff[1]
	if c.surging then
		if first then
			c.surgeN = (c.surgeN or 0) + 1
			if #eff == 0 then c.surged = (c.surged or 0) + 1 end
		end
		out(('   %s surge cast: roll %s, Armor effect %s -> %s'):format(c.id, first and tostring(first.surge) or '?',
			lvl and tostring(lvl) or '-', not first and 'no cast (not counted)' or (#eff == 0 and 'SURGE' or 'no surge')))
	else
		c.casts = (c.casts or 0) + 1
		local exp = first and math.max(plain + mod(plain, first.col), 1) or nil
		if lvl and lvl ~= plain then c.diff = (c.diff or 0) + 1 end
		if lvl and exp and lvl == exp then c.expOk = (c.expOk or 0) + 1 end
		if not lvl then c.noEffect = (c.noEffect or 0) + 1 end
		out(('   %s cast %d: effect level %s, plain %s, column %s -> expectation %s'):format(c.id, c.casts,
			lvl and tostring(lvl) or '-', tostring(plain), first and tostring(first.col) or '?', tostring(exp)))
	end
	S.listening, S.forceSurge = false, false
	return true
end
local function wildResult(c)
	local castsDiff = c.diff or 0
	local exact = (c.expOk or 0) >= (c.casts or 0) - (c.noEffect or 0) - 1  -- one cast may restart (job 1 artifacts)
	local detail = ('table %s, %d/%d casts changed (%d = plain + LVLMODWM, %d no effect), %d/%d forced surges'):format(
		c.tableWild, castsDiff, c.casts or 0, c.expOk or 0, c.noEffect or 0, c.surged or 0, c.surgeN or 0)
	local ok
	if c.wild then ok = c.tableWild == 'WILD' and castsDiff > 0 and exact and (c.surged or 0) > 0
	else ok = c.tableWild == 'none' and castsDiff == 0 and (c.surged or 0) == 0 end
	verdict(c, c.wild and 'wild mage roll + surges' or 'no wild mage effect', ok, detail)
	return true
end

-- Items ---------------------------------------------------------------------------------------------------------
local RINGS = { { res = 'KTWM', slot = 7 }, { res = 'KTABJ', slot = 8 } }
local function itemsGive(c)
	local sp = P(0)
	for _, r in ipairs(RINGS) do queue(('CreateItem("%s",0,0,0)'):format(r.res), sp) end
	return true
end
local function findItem(sp, res)
	for i = 0, 38 do
		local it = sp.m_equipment.m_items:get(i)
		if it and it.resref:get():upper() == res then return i, it end
	end
end
local function itemsCheck(c)
	local sp, g = P(0), game()
	S.err = S.err or EEex_Malloc(8)
	S.hand = S.hand or EEex_Malloc(8)
	local slots = addr(sp.m_equipment)  -- m_items at +0
	for _, r in ipairs(RINGS) do
		local want = c.items[r.res]
		local i, it = findItem(sp, r.res)
		if not i then verdict(c, r.res .. ' given', false, 'not in the inventory') else
			EEex_WriteU32(S.err, 0)
			local check = g:IEX_TestCheckItemUsable(sp, it, S.err, 1)
			local checkErr = EEex_ReadU32(S.err)
			-- SwapItemPersonal: the ring goes from the hand into its ring slot; what comes back goes into the
			-- backpack slot it came from
			local p = addr(it)
			EEex_WritePointer(slots + 8 * i, 0)
			EEex_WritePointer(S.hand, p)
			EEex_WriteU32(S.err, 0)
			local swap = IEX_Eng_SwapItemPersonal(addr(g), 0, r.slot, S.hand, S.err, 1, 0, addr(sp))
			local swapErr = EEex_ReadU32(S.err)
			EEex_WritePointer(slots + 8 * i, EEex_ReadPointer(S.hand))
			local equipped = sp.m_equipment.m_items:get(r.slot)
			local inSlot = equipped and equipped.resref:get():upper() == r.res
			local usable = check ~= 0
			local swapped = swap ~= 0 and inSlot
			verdict(c, ('%s usable %s (CheckItemUsable + equip)'):format(r.res, tostring(want)),
				usable == want and swapped == want,
				('CheckItemUsable %d (error 0x%x), SwapItemPersonal %d (error 0x%x), in ring slot %d: %s'):format(
					check, checkErr, swap, swapErr, r.slot, tostring(inSlot)))
		end
	end
	return true
end

-- Hide ----------------------------------------------------------------------------------------------------------
local function hideSpawn(c)
	local sp = P(0)
	-- no party AI: Player1's scripts would attack the gnoll in place of the queued Hide(), the others would fight it
	for i = 0, 5 do
		local m = P(i)
		if m then
			queue('ClearActions(Myself)', m)
			for _, level in ipairs({ 'OVERRIDE', 'AREA', 'SPECIFICS', 'CLASS', 'RACE', 'GENERAL', 'DEFAULT' }) do
				queue(('ChangeAIScript("",%s)'):format(level), m)
			end
		end
	end
	queue(('CreateCreature("KTGNOLL",[%d.%d],0)'):format(sp.m_pos.x + 60, sp.m_pos.y + 20), sp)
	return true
end
local function hideTry(c)
	local sp = P(0)
	c.hideTries = (c.hideTries or 0) + 1
	if (c.hideOk or 0) > 0 then return true end  -- hidden: later tries only wait
	queue('ClearActions(Myself)', sp)
	queue('Hide()', sp)
	return true
end
local function hideRead(c)
	local sp = P(0)
	local m = sp.m_nModalState
	local seen = try(function()
		return ('gnoll alive %s, Player1 sees it %s'):format(
			tostring(EEex_Trigger_EvalConditionalStringAsAIBase('!Dead("KTGNOLL")', sp)),
			tostring(EEex_Trigger_EvalConditionalStringAsAIBase('See("KTGNOLL")', sp)))
	end)
	seen = seen .. ('; STEALTH %s, HIDEINSHADOWS %s, LUCK %s, action %s'):format(
		tostring(try(EEex_Sprite_GetStat, sp, 27)), tostring(try(EEex_Sprite_GetStat, sp, 135)),
		tostring(try(EEex_Sprite_GetStat, sp, 32)), tostring(try(function() return sp.m_curAction.m_actionID end)))
	if c.hideTries == 1 then
		S.shot = c.id .. '-hide'
		pcall(function()
			local t = {}
			for _, o in ipairs(EEex_Sprite_GetAllOfTypeStringInRange(sp, '[ANYONE]', 600, false)) do
				t[#t + 1] = ('%s EA %s pos %d.%d'):format(tostring(o.m_scriptName and o.m_scriptName:get() or o.m_id),
					tostring(o.m_typeAI.m_EnemyAlly), o.m_pos.x, o.m_pos.y)
			end
			seen = seen .. '; around (600): ' .. table.concat(t, ', ') .. ('; Player1 at %d.%d EA %s, visual range %s'):format(
				sp.m_pos.x, sp.m_pos.y, tostring(sp.m_typeAI.m_EnemyAlly), tostring(try(EEex_Sprite_GetStat, sp, 141)))
		end)
	end
	if m == 3 then c.hideOk = (c.hideOk or 0) + 1 end
	pcall(function() if EEex_Trigger_EvalConditionalStringAsAIBase('See("KTGNOLL")', sp) then c.seen = true end end)
	out(('   %s hide try %d: modal state %s, %s'):format(c.id, c.hideTries, tostring(m), tostring(seen)))
	return true
end
local function hideResult(c)
	local got = (c.hideOk or 0) > 0
	verdict(c, ('hide in sight %s'):format(c.hide and 'allowed' or 'refused'), got == c.hide and c.seen == true,
		('stealth after %d tries: %s; gnoll seen by Player1: %s'):format(c.hideTries or 0, tostring(got),
			tostring(c.seen == true)))
	return true
end

-- Backstab / sneak attack ---------------------------------------------------------------------------------------
local function bsRead(c)
	local sp = P(0)
	if not KID_SNEAK then
		local got = sp.m_derivedStats.m_nBackstabDamageMultiplier
		local exp = rowValue('BACKSTAB', c.bs, LEVEL)
		local thief = rowValue('BACKSTAB', 'THIEF', LEVEL)
		verdict(c, ('backstab row %s'):format(c.bs), got == exp,
			('multiplier x%s, BACKSTAB.2DA %s at %d = %s (THIEF %s)'):format(tostring(got), c.bs, LEVEL, tostring(exp),
				tostring(thief)))
		return true
	end
	pcall(function() sp:IEX_TestUpdateLuaStats() end)
	local sneak, cripple
	local list = {}
	pcall(function()
		local ch = characters[sp.m_id]
		local cs = ch.class_skills or (ch.proficiencies and ch.proficiencies.class_skills) or {}
		for i = 1, #cs do
			local cur = tostring(cs[i].current)
			list[#list + 1] = cur
			local n = cur:match('^%s*(%d+)d%d+$')
			if n and not sneak then sneak = tonumber(n) cripple = tonumber(tostring(cs[i + 1] and cs[i + 1].current)) end
		end
	end)
	local es, ec = rowValue('SNEAKATT', c.bs, LEVEL), rowValue('CRIPPSTR', c.bs, LEVEL)
	verdict(c, ('sneak attack row %s'):format(c.bs), sneak == es and cripple == ec,
		('sneak attack %sd6 (SNEAKATT %s), crippling strike %s (CRIPPSTR %s); THIEF %s / %s; class_skills: %s'):format(
			tostring(sneak), tostring(es), tostring(cripple), tostring(ec), tostring(rowValue('SNEAKATT', 'THIEF', LEVEL)),
			tostring(rowValue('CRIPPSTR', 'THIEF', LEVEL)), table.concat(list, ' | ')))
	return true
end

-- Case flow -----------------------------------------------------------------------------------------------------
local function reload(c)
	if not c.loadAsked then
		c.loadAsked = true
		local ok, err = pcall(function() loadScreen:LoadGame(S.saveFile) end)
		if not ok then out(('   %s: reload error %s'):format(c.id, tostring(err))) end
		c.loadWait = 0
		return nil
	end
	c.loadWait = c.loadWait + 1
	local ok, r = pcall(function() return P(0) ~= nil and e:GetActiveEngine() == worldScreen end)
	if ok and r and c.loadWait >= 4 then
		pcall(function() if worldScreen:CheckIfPaused() then worldScreen:TogglePauseGame(true) end end)
		return true
	end
	if c.loadWait > 60 then out(c.id .. ': reload timeout') return 'abort' end
	return nil
end
local function waits(ph, n) for _ = 1, n * WAIT do ph[#ph + 1] = 'wait' end end
local function phasesOf(c)
	local ph = { reload, 'wait', setup }
	waits(ph, 2)
	ph[#ph + 1] = snapshot
	if c.wild ~= nil then
		ph[#ph + 1] = table20
		for _ = 1, CASTS do
			ph[#ph + 1] = castStart
			for _ = 1, CAST_WAIT do ph[#ph + 1] = 'wait' end
			ph[#ph + 1] = castEnd
			ph[#ph + 1] = 'wait'
		end
		ph[#ph + 1] = function(cc) cc.surging = true return true end
		for _ = 1, SURGES do
			ph[#ph + 1] = castStart
			for _ = 1, CAST_WAIT do ph[#ph + 1] = 'wait' end
			ph[#ph + 1] = castEnd
			ph[#ph + 1] = 'wait'
		end
		ph[#ph + 1] = function(cc) cc.surging = false return true end
		ph[#ph + 1] = wildResult
	end
	if c.items then
		-- after the casts: a surge may have changed Player1, so from the save again
		if c.wild ~= nil then
			ph[#ph + 1] = function(cc) cc.loadAsked = nil return true end
			ph[#ph + 1] = reload
			ph[#ph + 1] = setup
			waits(ph, 2)
		end
		ph[#ph + 1] = itemsGive
		waits(ph, 3)
		ph[#ph + 1] = itemsCheck
	end
	if c.hide ~= nil then
		ph[#ph + 1] = hideSpawn
		waits(ph, 3)
		for _ = 1, 3 do
			ph[#ph + 1] = hideTry
			waits(ph, 1)
			ph[#ph + 1] = hideRead
		end
		ph[#ph + 1] = hideResult
	end
	if c.bs then ph[#ph + 1] = bsRead end
	ph[#ph + 1] = function(cc)
		S.rows[#S.rows + 1] = ('| %s | %s | %s | %s |'):format(cc.id, cc.what, cc.failed and 'FAIL' or 'PASS',
			table.concat(cc.parts_ or { 'no check ran' }, '; '))
		if not cc.parts_ then cc.failed = true end
		return true
	end
	return ph
end

local function finishAll()
	IEX_Multiclass_SetOption('items', 0)
	out('')
	out('| case | setup | result | checks |')
	out('|---|---|---|---|')
	for _, r in ipairs(S.rows) do out(r) end
	local f = 0
	for _, c in ipairs(CASES) do if c.failed then f = f + 1 end end
	S.state = 'done'
	S.status('DONE ' .. (#CASES - f) .. ' pass ' .. f .. ' fail')
end
local function tickCase()
	if not S.ci then S.ci, S.pi = 1, 1 end
	local c = CASES[S.ci]
	if not c then finishAll() return end
	c.phases = c.phases or phasesOf(c)
	local ph = c.phases[S.pi]
	if not ph then S.ci, S.pi = S.ci + 1, 1 return end
	if ph == 'wait' then S.pi = S.pi + 1 return end
	local ok, r = pcall(ph, c)
	if not ok then out(('%s phase %d error: %s'):format(c.id, S.pi, tostring(r))) c.failed = true r = true end
	if r == 'abort' then c.failed = true S.ci, S.pi = S.ci + 1, 1 elseif r ~= nil then S.pi = S.pi + 1 end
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
	if S.worldTick == 3 then register() end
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
		out(('IEX_Multiclass: installed=%s sites=%s classes=%s; IEX %s; platform %s; 3E sneak attack run %s'):format(
			tostring(i.installed), tostring(i.sites), tostring(i.classes), tostring(IEX_Version and IEX_Version() or '?'),
			tostring(IEX_Platform), tostring(KID_SNEAK == true)))
		S.state = 'loadscreen'
		S.status('opening load screen - keys')
		startEngine:OnLoadGameButtonClick()
	elseif S.state == 'loadscreen' then
		for _, f in ipairs(gameSaves and gameSaves.files or {}) do
			local label = tostring(f.slotName or '') .. '|' .. tostring(f.fileName or '')
			if label:find('KITID', 1, true) then
				S.state = 'loading'
				S.saveFile = f.fileName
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
		if S.state ~= 'done' then
			S.status(('%scase %s phase %s - keys'):format(S.shot and ('SHOT ' .. S.shot .. ' ') or '', tostring(S.ci),
				tostring(S.pi)))
			S.shot = nil
		end
	end
end

pcall(EEex_Key_AddPressedListener, function(key)
	if key ~= EEex_Key_GetFromName('F11') then return end
	local ok, err = pcall(onKey)
	if not ok then out('key step error: ' .. tostring(err)) end
end)
S.ticks = 0
pcall(IEX_AddListener, 'EngineTickDone', function()
	S.ticks = S.ticks + 1
	if S.forceSurge then pcall(function() setSurge(P(0), 0) end) end
end)
pcall(EEex_Menu_AddMainFileLoadedListener, function() S.status('main file loaded - keys') end)
S.status('probe loaded')
