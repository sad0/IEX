--[[
Quick spells + mods' class bar listeners probe (AB_PROBE=tools/actionbar/probe/qs_body.lua bash
tools/actionbar/run_linux.sh <outdir>; docs/ACTIONBAR.md). Our own code. One game session on the "ABAR" save:
  1. CInfButtonArray.SetQuickSlot is still reachable once the engine registered its tolua classes;
  2. Bubb's Spell Menu's quick spell path (B3Spell_SetQuickSlotToResref, called as that mod does): Player1's
     innate ability list (GetQuickButtons 4) -> EEex_CInfButtonArray.SetQuickSlot(data, m_quickButtonToConfigure, 2)
     -> quick spell slot 0 holds the spell (read at CGameSprite +0x37d4, Linux layout);
  3. the engine's own quick spell choice on an IEX class bar (state 112): right click on the quick spell button,
     click the first spell of the list -> slot filled;
  4. a Shadow Magic-like listener (Stealth in slot 5 of the mage bar, state 1, for a sorcerer kit in m_nKit):
     IEX Fighter/Sorcerer with that kit on its sorcerer part (LOCALS IEXMCKIT2) gets Stealth; without the kit it
     does not; m_nKit is put back.
Output IEX/abar_out.txt, status IEX/abar_status.txt (same protocol as ab_body.lua). Never saves.
--]]
AB = AB or {}
local S = AB
S.lines = S.lines or {}
S.state = S.state or 'boot'
S.passes, S.fails = S.passes or 0, S.fails or 0

local function writeFile(name, text) if IEX_WriteFile then return IEX_WriteFile(name, text) end return false end
function S.status(s)
	S.lastStatus = s
	if IEX_Log then pcall(IEX_Log, '[QS] ' .. tostring(s)) end
	pcall(writeFile, 'abar_status.txt', tostring(s) .. '\n')
end
local function out(s) S.lines[#S.lines + 1] = s pcall(IEX_Log, '[QS] ' .. s) pcall(writeFile, 'abar_out.txt', table.concat(S.lines, '\n') .. '\n') end
local function check(label, ok, detail)
	if ok then S.passes = S.passes + 1 else S.fails = S.fails + 1 end
	out(('%s %s%s'):format(ok and 'PASS' or 'FAIL', label, detail and (' (' .. tostring(detail) .. ')') or ''))
end
local function P(i) return EEex_Sprite_GetInPortrait(i) end
local function bar()
	local a = EEex_Actionbar_GetArray()
	local t = {}
	for i = 0, 11 do t[#t + 1] = a.m_buttonTypes:get(i) end
	return table.concat(t, ' '), a.m_nState
end
local function hasKind(kind)
	local a = EEex_Actionbar_GetArray()
	for i = 0, 11 do if a.m_buttonTypes:get(i) == kind then return i end end
end
-- CGameSprite::m_quickSpells: Linux layout. The Windows layout is not in the .iexd:
-- there the offset is found once, by scanning near the Linux one for the resref the Bubb's path just stored.
local QUICK_SPELLS = IEX_Platform == 'linux64' and 0x37d4 or nil
local function quickSpell(n)
	if not QUICK_SPELLS then return '?' end
	local sp = P(0)
	local data = IEX_ToObject(IEX_Address(sp) + QUICK_SPELLS + n * CButtonData.sizeof, 'CButtonData')
	return data.m_abilityId.m_res:get()
end
local function findQuickSpells(res)
	local base = IEX_Address(P(0))
	local hits = {}
	for off = 0x3600, 0x3a00 do
		if EEex_ReadLString(base + off, 8) == res then hits[#hits + 1] = off end
	end
	return hits
end
local function clearQuick(n)
	EEex_RunWithStackManager({ { name = 'empty', struct = 'CButtonData' } }, function(m)
		EEex_CInfButtonArray.SetQuickSlot(m:getUD('empty'), n, 2)
	end)
end
local function becomes(id, level)
	local sp = P(0)
	for _, f in ipairs({ 'm_typeAI', 'm_liveTypeAI', 'm_startTypeAI' }) do
		pcall(function() sp[f].m_Class = id sp[f].m_Race = 1 end)
	end
	local b = sp.m_baseStats
	b.m_level1, b.m_level2, b.m_level3 = level or 9, level or 9, level or 9
	pcall(EEex_GameObject_ApplyEffect, sp, { effectID = 0, durationType = 0, duration = 1, effectAmount = 0,
		sourceID = sp.m_id, sourceTarget = sp.m_id })
end
local function select0() pcall(Infinity_OnPortraitLClick, 1) pcall(Infinity_OnPortraitLClick, 0) end
local function findKitRow(class)
	local t = EEex_Resource_Load2DA('KITLIST')
	local _, rows = t:getDimensions()
	local col, name = t:findColumnLabel('CLASS'), t:findColumnLabel('ROWNAME')
	for y = 0, rows - 1 do
		if col >= 0 and tonumber(t:getAtPoint(col, y)) == class then return tonumber(t:getRowLabel(y)), t:getAtPoint(name, y) end
	end
end
local function findSorcererKitRow()
	local t = EEex_Resource_Load2DA('KITLIST')
	local _, rows = t:getDimensions()
	local col, name = t:findColumnLabel('CLASS'), t:findColumnLabel('ROWNAME')
	for y = 0, rows - 1 do
		if col >= 0 and tonumber(t:getAtPoint(col, y)) == 19 then return tonumber(t:getRowLabel(y)), t:getAtPoint(name, y) end
	end
end

-- the mod-like listener (registered after IEX's own, as a mod's M_*.lua)
S.kitSeen = {}
S.sorcKit = nil
EEex_Actionbar_AddListener(function(config, state)
	local sp = EEex_GameObject_GetSelected()
	local kit = sp and sp:getActiveStats().m_nKit
	if state == 1 then S.kitSeen[#S.kitSeen + 1] = kit end
	-- AB_EXTRA_LUA = Shadow Magic's own m_c0sas1.lua (kit IDS as AB_SHADOW_ADEPT / AB_SHADOW_DISCIPLE): its listeners
	-- do the work instead
	if ArtisanShadowAdeptActionbarListener then return end
	if state == 1 and S.sorcKit and kit == S.sorcKit then EEex_Actionbar_SetButton(5, 11) end
end)

-- Every function IEX's Lua (or a mod) put in a global engine class table (CGameEffect.DecodeEffect, CGameSprite.getClass...)
-- at load time: the engine's tolua registration may replace those tables later (the CInfButtonArray.SetQuickSlot bug).
local function classFunctions()
	local t = {}
	for name, tbl in pairs(_G) do
		if type(name) == 'string' and name:match('^C[A-Z]') and type(tbl) == 'table' then
			for k, v in pairs(tbl) do
				if type(k) == 'string' and type(v) == 'function' then t[name .. '.' .. k] = true end
			end
		end
	end
	return t
end
S.loadFunctions = S.loadFunctions or classFunctions()

local SPELL = 'SPWI112'
local STEPS = {
	function()
		local fn = type(CInfButtonArray) == 'table' and rawget(CInfButtonArray, 'SetQuickSlot')
		check('CInfButtonArray.SetQuickSlot reachable in game', type(fn) == 'function', type(fn))
		check('IEX_RestoreMethodTables present', type(IEX_RestoreMethodTables) == 'function')
		local now, lost, n = classFunctions(), {}, 0
		for k in pairs(S.loadFunctions) do
			n = n + 1
			if not now[k] then lost[#lost + 1] = k end
		end
		table.sort(lost)
		-- an instance method (game:UnselectAll() in PartyStash / M_SQRECR) is still fine when the object reaches it
		local games = { EngineGlobals = function() return EngineGlobals.g_pBaldurChitin.m_pObjectGame end,
			EEex = function() return EEex_EngineGlobal_CBaldurChitin.m_pObjectGame end }
		local really = {}
		for _, k in ipairs(lost) do
			local cls, fn = k:match('^(.-)%.(.*)$')
			local reached = false
			if cls == 'CInfGame' then
				reached = true
				for gname, get in pairs(games) do
					local ok, f = pcall(function() return get()[fn] end)
					if not (ok and type(f) == 'function') then reached = false out(('%s from %s: %s'):format(k, gname, tostring(f))) end
				end
			end
			if not reached then really[#really + 1] = k end
		end
		out(('class functions replaced by the engine tables: %s'):format(table.concat(lost, ' ')))
		check(('engine class table functions from load time still callable in game (%d)'):format(n), #really == 0, table.concat(really, ' '))
		for gname, get in pairs(games) do
			local ok, e = pcall(function() local g = get() g:UnselectAll() g:SelectCharacter(P(0).m_id, false) end)
			check(gname .. ' game:UnselectAll() + game:SelectCharacter() (PartyStash)', ok and EEex_GameObject_GetSelected() ~= nil, e)
		end
		becomes(1)  -- mage
		-- instant: the probe keeps the game paused, so a queued action would never run
		pcall(EEex_Action_ExecuteResponseStringOnAIBaseInstantly, ('AddSpecialAbility("%s")'):format(SPELL), P(0))
		return true
	end,
	function() select0() return true end,
	function()
		clearQuick(0)
		local sp = P(0)
		local array = EEex_Actionbar_GetArray()
		array.m_quickButtonToConfigure = 0
		local found, err = false, nil
		for _, t in ipairs({ 1, 2, 3, 4, 5 }) do
			local names = {}
			pcall(function()
				local l = sp:GetQuickButtons(t, 0)
				EEex_Utility_IterateCPtrList(l, function(d) names[#names + 1] = d.m_abilityId.m_res:get() end)
				EEex_Utility_FreeCPtrList(l)
			end)
			out(('GetQuickButtons(%d, 0): %s'):format(t, table.concat(names, ' ')))
			if t == 4 then S.innates = table.concat(names, ' ') end
		end
		if not S.innates or not S.innates:find(SPELL, 1, true) then
			-- no SPWI112 innate: Bubb's path is the same with any innate ability of the list
			SPELL = S.innates and S.innates:match('^(%S+)') or SPELL
			out('innate used for the Bubb\'s path: ' .. SPELL)
		end
		local list = sp:GetQuickButtons(4, 0)
		local ok, e = pcall(function()
			EEex_Utility_IterateCPtrList(list, function(data)
				if data.m_abilityId.m_res:get() == SPELL then
					EEex_CInfButtonArray.SetQuickSlot(data, EEex_Actionbar_GetArray().m_quickButtonToConfigure, 2)
					found = true
					return true
				end
			end)
		end)
		EEex_Utility_FreeCPtrList(list)
		check('Bubb\'s Spell Menu path: spell found in the innate list and set without error', ok and found, tostring(e))
		if not QUICK_SPELLS then
			local hits = findQuickSpells(SPELL)
			local t = {}
			for _, o in ipairs(hits) do t[#t + 1] = ('0x%x'):format(o) end
			out(IEX_Platform .. ': ' .. SPELL .. ' found in the sprite at ' .. table.concat(t, ' '))
			-- the resref sits at m_abilityId.m_res inside slot 0 (offset 0 of CButtonData's CResRef field)
			if #hits == 1 then
				local probeOff = 0x1c + 0x6  -- CButtonData.m_abilityId + CAbilityId.m_res (same in both .iexd)
				QUICK_SPELLS = hits[1] - probeOff
				out(('quick spell slots at 0x%x (CResRef at +0x%x in CButtonData)'):format(QUICK_SPELLS, probeOff))
			end
		end
		check('quick spell slot 0 holds ' .. SPELL, quickSpell(0) == SPELL, quickSpell(0))
		-- the typed fields (engine/*.iexd CGameSprite.m_quickSpells / m_quickWeapons / m_quickItems) read the same slots
		local sp = P(0)
		local okF, viaField = pcall(function() return sp.m_quickSpells:get(0).m_abilityId.m_res:get() end)
		check('sprite.m_quickSpells:get(0) holds ' .. SPELL, okF and viaField == SPELL, tostring(viaField))
		local okW, nW = pcall(function() return sp.m_quickWeapons.size .. '/' .. sp.m_quickSpells.size .. '/' .. sp.m_quickItems.size end)
		check('quick slot arrays are 4/3/3', okW and nW == '4/3/3', tostring(nW))
		if QUICK_SPELLS then
			check('m_quickSpells offset matches the probe', IEX_Address(sp.m_quickSpells:get(0)) == IEX_Address(sp) + QUICK_SPELLS,
				('0x%x'):format(IEX_Address(sp.m_quickSpells:get(0)) - IEX_Address(sp)))
		end
		return true
	end,
	-- 5E Spellcasting case: opcode 172 takes the innate away, the mod gives it back and puts it in the quick slot it
	-- remembered (snapshot of sprite.m_quickSpells) with SetQuickSlot.
	-- Opcode 172 is an effect: the engine runs it from the sprite's effect list in its AI update, which does not run
	-- while the game is paused. So the probe applies it, unpauses, and checks at the next step (onKey pauses again).
	function()
		local sp = P(0)
		S.qsSnap = sp.m_quickSpells:get(0).m_abilityId.m_res:get()
		S.qsRemoved = nil
		EEex_Sprite_AddQuickListNotifyRemovedListener(function(s, res) if s.m_id == sp.m_id then S.qsRemoved = res end end)
		-- diagnostic: every CheckQuickLists call the engine makes for this sprite until the check step
		S.qsChecked = {}
		EEex_Sprite_AddQuickListsCheckedListener(function(s, res, change)
			if S.qsChecked and s.m_id == sp.m_id then S.qsChecked[#S.qsChecked + 1] = tostring(res) .. ':' .. tostring(change) end
		end)
		-- as 5E Spellcasting does on each cast: opcode 172 takes the innate away, AddSpecialAbility gives it back
		local okR, eR = pcall(EEex_GameObject_ApplyEffect, sp, { effectID = 172, res = SPELL, durationType = 1,
			sourceID = sp.m_id, sourceTarget = sp.m_id })
		S.qsApply = okR and 'ok' or tostring(eR)
		out(('opcode 172 applied (%s); paused: NotifyRemoved %s, slot 0 %q'):format(S.qsApply, tostring(S.qsRemoved),
			sp.m_quickSpells:get(0).m_abilityId.m_res:get()))
		pcall(function() if worldScreen:CheckIfPaused() then worldScreen:TogglePauseGame(true) end end)
		return true
	end,
	function()
		local sp = P(0)
		local names = {}
		pcall(function()
			local l = sp:GetQuickButtons(4, 0)
			EEex_Utility_IterateCPtrList(l, function(d) names[#names + 1] = d.m_abilityId.m_res:get() end)
			EEex_Utility_FreeCPtrList(l)
		end)
		out('innates after opcode 172 (unpaused): ' .. table.concat(names, ' '))
		out('CheckQuickLists calls for Player1 since opcode 172: ' .. (#S.qsChecked > 0 and table.concat(S.qsChecked, ' ') or 'none'))
		check('opcode 172 took ' .. SPELL .. ' out of the innate list', S.qsApply == 'ok' and not (' ' .. table.concat(names, ' ') .. ' '):find(' ' .. SPELL .. ' ', 1, true), table.concat(names, ' '))
		-- 2.7.3 CGameSprite::RemoveSpecialAbility calls CheckQuickLists(ability, -1, bRemove 0, bClearEmptySpells 0):
		-- the quick spell slot keeps the spell (count lowered), so it is not cleared and no removal is reported.
		local seen = (' ' .. table.concat(S.qsChecked, ' ') .. ' '):find(' ' .. SPELL .. ':-1 ', 1, true)
		check('QuickListsChecked listener saw ' .. SPELL .. ' -1 (RemoveSpecialAbility)', seen ~= nil, table.concat(S.qsChecked, ' '))
		check('engine keeps quick spell slot 0 (no bRemove on this path)', sp.m_quickSpells:get(0).m_abilityId.m_res:get() == SPELL, sp.m_quickSpells:get(0).m_abilityId.m_res:get())
		-- IEX reports NotifyRemoved only on bRemove, which no 2.7.3 spell path sets: informative, not a check
		out('NotifyRemoved for ' .. SPELL .. ' after opcode 172: ' .. tostring(S.qsRemoved))
		clearQuick(0)  -- so the restore below is what fills the slot
		pcall(EEex_Action_ExecuteResponseStringOnAIBaseInstantly, ('AddSpecialAbility("%s")'):format(SPELL), sp)
		local list = sp:GetQuickButtons(4, 0)
		EEex_Utility_IterateCPtrList(list, function(d)
			if d.m_abilityId.m_res:get() == S.qsSnap then EEex_CInfButtonArray.SetQuickSlot(d, 0, 2) return true end
		end)
		EEex_Utility_FreeCPtrList(list)
		S.qsChecked = nil
		check('slot restored from the snapshot', sp.m_quickSpells:get(0).m_abilityId.m_res:get() == SPELL, sp.m_quickSpells:get(0).m_abilityId.m_res:get())
		return true
	end,
	-- Full 5E Spellcasting cast cycle without its opcode 144 button lock and without SetQuickSlot: slot 0 holds the
	-- innate, opcode 172 takes it away, AddSpecialAbility twice gives it back (one copy per slot left), the AI update
	-- runs between steps (unpaused). Does the quick slot stay usable on its own?
	function()
		local sp = P(0)
		S.qs5e = {}
		local function slot(tag)
			local d = sp.m_quickSpells:get(0)
			local v = ('%s res=%s count=%d disabled=%d'):format(tag, d.m_abilityId.m_res:get(), d.m_count, d.m_bDisabled)
			S.qs5e[#S.qs5e + 1] = v
			out('5E cycle: ' .. v)
			return d
		end
		S.qs5eSlot = slot
		slot('start')
		local okR, eR = pcall(EEex_GameObject_ApplyEffect, sp, { effectID = 172, res = SPELL, durationType = 1,
			sourceID = sp.m_id, sourceTarget = sp.m_id })
		if not okR then out('5E cycle: opcode 172 error ' .. tostring(eR)) end
		pcall(function() if worldScreen:CheckIfPaused() then worldScreen:TogglePauseGame(true) end end)
		return true
	end,
	function()
		local sp = P(0)
		S.qs5eAfter172 = S.qs5eSlot('after opcode 172')
		local d = S.qs5eAfter172
		S.qs5eA = { res = d.m_abilityId.m_res:get(), count = d.m_count, disabled = d.m_bDisabled }
		for _ = 1, 2 do pcall(EEex_Action_ExecuteResponseStringOnAIBaseInstantly, ('AddSpecialAbility("%s")'):format(SPELL), sp) end
		S.qs5eSlot('right after AddSpecialAbility x2 (paused)')
		pcall(function() if worldScreen:CheckIfPaused() then worldScreen:TogglePauseGame(true) end end)
		return true
	end,
	function()
		local sp = P(0)
		local names = {}
		pcall(function()
			local l = sp:GetQuickButtons(4, 0)
			EEex_Utility_IterateCPtrList(l, function(b) names[#names + 1] = b.m_abilityId.m_res:get() .. 'x' .. b.m_count .. (b.m_bDisabled ~= 0 and 'D' or '') end)
			EEex_Utility_FreeCPtrList(l)
		end)
		out('5E cycle: innate list after AddSpecialAbility x2 + AI update: ' .. table.concat(names, ' '))
		local d = S.qs5eSlot('after AddSpecialAbility x2 + AI update')
		check('5E cycle: after opcode 172 slot 0 still names ' .. SPELL, S.qs5eA.res == SPELL, S.qs5eA.res)
		check('5E cycle: slot 0 holds ' .. SPELL .. ' at the end (no SetQuickSlot)', d.m_abilityId.m_res:get() == SPELL, d.m_abilityId.m_res:get())
		check('5E cycle: slot 0 count > 0 at the end', d.m_count > 0, d.m_count)
		check('5E cycle: slot 0 not disabled at the end', d.m_bDisabled == 0, d.m_bDisabled)
		return true
	end,
	-- the real Bubb's Spell Menu function, when the mod is installed (AB_KEEP_MODS=1 on a modded base)
	function()
		if type(B3Spell_SetQuickSlotToResref) ~= 'function' then out('SKIP real Bubb\'s Spell Menu (mod not installed)') return true end
		clearQuick(0)
		EEex_Actionbar_GetArray().m_quickButtonToConfigure = 0
		local ok, e = pcall(B3Spell_SetQuickSlotToResref, SPELL, 4)
		check('real B3Spell_SetQuickSlotToResref runs', ok, e)
		check('real Bubb\'s Spell Menu: quick spell slot 0 holds ' .. SPELL, quickSpell(0) == SPELL, quickSpell(0))
		return true
	end,
	-- the engine's own choice on an IEX class bar
	function()
		clearQuick(0)
		becomes(IEX_Multiclass_Assign('FIGHTER_SORCERER'))
		EEex_Sprite_SetLocalInt(P(0), 'IEXMCKIT2', 0)
		-- a known sorcerer spell for the engine's quick spell list (opcode 147, as sl_body.lua)
		pcall(function() local sp = P(0) sp.m_baseStats.m_INTBase = 18 sp.m_derivedStats.m_nINT = 18 sp.m_tempStats.m_nINT = 18 end)
		pcall(IEX_ApplyEffect, P(0), { effectID = 147, res = 'SPWI112', targetType = 1, durationType = 1, sourceID = P(0).m_id })
		return true
	end,
	function() select0() return true end,
	function()
		local b, st = bar()
		out(('F/Sorc bar %s state %d'):format(b, st))
		check('F/Sorc without kit: no Stealth from the mod listener', hasKind(11) == nil, b)
		local qs = hasKind(24)
		S.qsButton = qs
		local known = {}
		pcall(function() for _, _, res in EEex_Sprite_GetKnownMageSpellsIterator(P(0)) do known[#known + 1] = tostring(res) end end)
		out('known mage spells: ' .. table.concat(known, ' '))
		for _, a in ipairs({ 0, 1 }) do
			local names = {}
			pcall(function()
				local l = P(0):GetQuickButtons(2, a)
				EEex_Utility_IterateCPtrList(l, function(d) names[#names + 1] = d.m_abilityId.m_res:get() end)
				EEex_Utility_FreeCPtrList(l)
			end)
			out(('GetQuickButtons(2, %d): %s'):format(a, table.concat(names, ' ')))
		end
		local list = P(0):GetQuickButtons(2, 1)
		local n = list and list.m_nCount or 0
		EEex_Utility_FreeCPtrList(list)
		out(('quick spell button at %s, %d spells in the list'):format(tostring(qs), n))
		if qs and n > 0 then
			local array = EEex_Actionbar_GetArray()
			array:OnRButtonPressed(qs)
		end
		return true
	end,
	function()
		local b, st = bar()
		out(('after right click: %s state %d'):format(b, st))
		if st == 102 then
			EEex_Actionbar_GetArray():OnLButtonPressed(0)
			S.engineChoice = true
		end
		return true
	end,
	function()
		if S.engineChoice then
			local b, st = bar()
			check('engine quick spell choice on the IEX class bar fills slot 0', quickSpell(0) ~= '', quickSpell(0) .. ' / ' .. b .. ' ' .. st)
			check('bar back to state 112', st == 112, st)
		else
			out('SKIP engine quick spell choice (no spell list for this creature)')
		end
		local row, name = findSorcererKitRow()
		out(('sorcerer kit row %s (%s)'):format(tostring(row), tostring(name)))
		S.kitBefore = P(0).m_derivedStats.m_nKit
		if row then
			EEex_Sprite_SetLocalInt(P(0), 'IEXMCKIT2', row)
			local kits = IEX_Multiclass_PartKits and IEX_Multiclass_PartKits(P(0))
			for _, k in ipairs(kits or {}) do
				out(('part %d kit 0x%x'):format(k.class, k.kit))
				if k.class == 19 then S.sorcKit = k.kit AB_SHADOW_DISCIPLE = k.kit end
			end
		end
		return true
	end,
	function() select0() return true end,
	function()
		local b, st = bar()
		out(('F/Sorc + kit bar %s state %d'):format(b, st))
		local seen = {}
		for _, k in ipairs(S.kitSeen) do seen[#seen + 1] = ('0x%x'):format(k) end
		out('kits seen on state 1: ' .. table.concat(seen, ' '))
		check('F/Sorc with a sorcerer kit: the mod listener\'s Stealth is on the bar', S.sorcKit ~= nil and hasKind(11) ~= nil and st == 112, b)
		check('m_nKit put back', P(0).m_derivedStats.m_nKit == S.kitBefore, ('0x%x'):format(P(0).m_derivedStats.m_nKit))
		S.status('SHOT 1-fsorc-kit-stealth - keys')
		return true
	end,
	-- single-class kitted mage (Shadow Adept is a mage kit): the mod listener alone, IEX's bar untouched
	function()
		EEex_Sprite_SetLocalInt(P(0), 'IEXMCKIT2', 0)
		pcall(clearQuick, 0)
		local row, name = findKitRow(1)
		out(('mage kit row %s (%s)'):format(tostring(row), tostring(name)))
		becomes(1)
		if row then
			local b = P(0).m_baseStats
			b.m_mageSpecUpperWord, b.m_mageSpecialization = 0x4000, row
			S.sorcKit = 0x40000000 + row
			pcall(EEex_GameObject_ApplyEffect, P(0), { effectID = 0, durationType = 0, duration = 1, effectAmount = 0,
				sourceID = P(0).m_id, sourceTarget = P(0).m_id })
		end
		return true
	end,
	function() select0() return true end,
	function()
		local b, st = bar()
		local kit = P(0):getActiveStats().m_nKit
		out(('kitted mage bar %s state %d kit 0x%x'):format(b, st, kit))
		S.sorcKit = kit ~= 0x4000 and kit or S.sorcKit
		AB_SHADOW_ADEPT = S.sorcKit
		out('Shadow Magic\'s own listeners: ' .. tostring(ArtisanShadowAdeptActionbarListener ~= nil))
		return true
	end,
	function() select0() return true end,
	function()
		local b, st = bar()
		check('single-class kitted mage: the mod listener\'s Stealth is on the bar', hasKind(11) ~= nil, b .. ' state ' .. st)
		S.status('SHOT 2-mage-kit-stealth - keys')
		return true
	end,
	function()
		local b = P(0).m_baseStats
		b.m_mageSpecUpperWord, b.m_mageSpecialization = 0x4000, 0
		return true
	end,
}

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
		out(('IEX %s; parts module %s'):format(tostring(IEX_Version and IEX_Version() or '?'), tostring(IEX_ActionbarParts ~= nil)))
		S.state = 'loadscreen'
		S.status('opening load screen - keys')
		startEngine:OnLoadGameButtonClick()
	elseif S.state == 'loadscreen' then
		for _, f in ipairs(gameSaves and gameSaves.files or {}) do
			if (tostring(f.slotName or '') .. '|' .. tostring(f.fileName or '')):find('ABAR', 1, true) then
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
		pcall(function() if not worldScreen:CheckIfPaused() then worldScreen:TogglePauseGame(true) end end)
		pcall(function()
			local choices = worldPlayerDialogChoices
			if choices and #choices > 0 and choices[1].marker then worldScreen:OnDialogReplyClick(choices[1].marker)
			elseif Infinity_IsMenuOnStack('WORLD_DIALOG') then worldScreen:StepDialog() end
		end)
		S.worldTick = (S.worldTick or 0) + 1
		if S.worldTick < 4 then return end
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
