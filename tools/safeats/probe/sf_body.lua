--[[
Skills and Abilities feats (#600) probe under IEX (tools/safeats/run_installed.sh). Our own code. Loads the
"SAFEATS" save (Chapter 1 Start) and reports what the feat bootstrap (override/MOFBOOT.lua, run by the
game-state-initialized listener) did: its print() lines, the modules it defined, the loader labels it asks
EEex_TryLabel for, IEX's missing-API list.
SF_MODE: 'boot' (default) bootstrap only; 'panel' also opens the feat panel (SAF_UI.open) and closes it; 'combat',
'cleave', 'hitchance' (EEex.GetWeaponHitChance / CanAttackWithLeftHand against the engine's Hit), 'levelup', ...
Output IEX/safeats_out.txt, status IEX/safeats_status.txt (the runner presses F12 while it ends with "- keys").
--]]
SFP = SFP or {}
local S = SFP
S.lines = S.lines or {}
S.state = S.state or 'boot'
S.passes, S.fails = S.passes or 0, S.fails or 0
local MODE = SF_MODE or 'boot'

local function W(name, text) if IEX_WriteFile then pcall(IEX_WriteFile, name, text) end end
function S.status(s) if IEX_Log then pcall(IEX_Log, '[SFP] ' .. tostring(s)) end W('safeats_status.txt', tostring(s) .. '\n') end
local function out(s) S.lines[#S.lines + 1] = s if IEX_Log then pcall(IEX_Log, '[SFP] ' .. s) end W('safeats_out.txt', table.concat(S.lines, '\n') .. '\n') end
local function check(label, ok, detail)
	if ok then S.passes = S.passes + 1 else S.fails = S.fails + 1 end
	out((ok and 'PASS ' or 'FAIL ') .. label .. (detail ~= nil and (' (' .. tostring(detail) .. ')') or ''))
end

-- print() of the mod: kept (S&A reports its startup with print)
S.prints = S.prints or {}
if not S.printWrapped then
	S.printWrapped = true
	local orig = print
	print = function(...)
		local t = {}
		for i = 1, select('#', ...) do t[#t + 1] = tostring((select(i, ...))) end
		local line = table.concat(t, ' ')
		S.prints[#S.prints + 1] = line
		if IEX_Log then pcall(IEX_Log, '[print] ' .. line) end
		if orig then pcall(orig, ...) end
	end
end

local LABELS = { 'SAF-PointBlank-Hit', 'SAF-PointBlank-Damage', 'SAF-EmpowerRoll', 'SAF-BackstabMultiplier',
	'SAF-SongEffectCheck', 'SAF-CleaveMeleeDamage', 'SAF-CleaveDamageStart', 'SAF-CleaveDamageEnd',
	'SAF-CleaveHitSetup', 'SAF-CleaveDirectionSetup', 'SAF-CScreenCreateChar::CompleteCharacterHighLevelAbilities' }
local MODULES = { 'SAF_Config', 'SAF_Rules', 'SAF_Catalog', 'SAF_Engine', 'SAF_UI', 'SAF_LevelUp', 'SAF_Creation',
	'SAF_Finesse', 'SAF_Modes', 'SAF_Armor', 'SAF_Archery', 'SAF_General', 'SAF_CombatFeats', 'SAF_Hover',
	'SAF_EpicBridge', 'SAF_EpicNative' }

local function P(i) return EEex_Sprite_GetInPortrait(i) end
local function inWorld()
	local ok, r = pcall(function() return P(0) ~= nil and e:GetActiveEngine() == worldScreen end)
	return ok and r
end

local function report()
	out(('mode %s; SAF_Loaded=%s'):format(MODE, tostring(SAF_Loaded)))
	for _, l in ipairs(S.prints) do out('print: ' .. l:sub(1, 600)) end
	local failed = false
	for _, l in ipairs(S.prints) do if l:find('startup failed', 1, true) then failed = true end end
	if MODE == 'hla' then return end
	check('feat bootstrap: no "startup failed"', SAF_Loaded == true and not failed)
	check('feat system loaded line', (function() for _, l in ipairs(S.prints) do if l:find('feat system loaded', 1, true) then return true end end end)() == true)
	local defined = {}
	for _, m in ipairs(MODULES) do defined[#defined + 1] = m .. '=' .. (rawget(_G, m) ~= nil and 'y' or 'n') end
	out('modules: ' .. table.concat(defined, ' '))
	for _, l in ipairs(LABELS) do
		local ok, v = pcall(function() return EEex_TryLabel and EEex_TryLabel(l) end)
		out(('label %s: %s'):format(l, ok and tostring(v) or ('error ' .. tostring(v))))
	end
	if SAF_Archery then out('SAF_Archery.installed=' .. tostring(SAF_Archery.installed)) end
end

local function panel()
	if not (SAF_UI and SAF_UI.open) then check('SAF_UI.open defined', false) return end
	local ok, err = xpcall(SAF_UI.open, debug.traceback)
	check('feat panel opens', ok, ok and nil or tostring(err):sub(1, 500))
	local menus = {}
	for _, m in ipairs({ 'MOFFEATS', 'SAF_FEATS', 'SAFFEATS' }) do
		local okM, on = pcall(Infinity_IsMenuOnStack, m)
		if okM and on then menus[#menus + 1] = m end
	end
	out('menus on stack after open: ' .. table.concat(menus, ' '))
end


-- Shared game helpers ------------------------------------------------------------------------------------------
local function queue(str, sp) if sp then pcall(EEex_Action_QueueResponseStringOnAIBase, str, sp) end end
local function apply(sp, t)
	if t.sourceID == nil then t.sourceID = sp.m_id end
	t.sourceTarget = t.sourceTarget or sp.m_id
	local ok, err = pcall(EEex_GameObject_ApplyEffect, sp, t)
	if not ok then out('apply error ' .. tostring(err)) end
end
local function sname(sp) local ok, n = pcall(IEX_SpriteName, sp) return ok and tostring(n) or '?' end
local function onStack(m) local ok, r = pcall(Infinity_IsMenuOnStack, m) return ok and r end
local function unpause() pcall(function() if worldScreen:CheckIfPaused() then worldScreen:TogglePauseGame(true) end end) end
local function toWorld() pcall(function() if e:GetActiveEngine() ~= worldScreen then e:SelectEngine(worldScreen) end end) end
local function dismissDialog()
	pcall(function()
		local choices = worldPlayerDialogChoices
		if choices and #choices > 0 and choices[1].marker then
			worldScreen:OnDialogReplyClick(choices[1].marker)
		elseif Infinity_IsMenuOnStack('WORLD_DIALOG') or Infinity_IsMenuOnStack('WORLD_DIALOG_CONFIRM') then
			worldScreen:StepDialog()
		end
	end)
end
local function inParty(sp) for i = 0, 5 do if P(i) and P(i).m_id == sp.m_id then return true end end return false end

-- Calls of the mod's callbacks (the router and bridges call the globals by name, so a wrapper sees every call).
S.calls = S.calls or {}
local function wrap(name)
	local f = rawget(_G, name)
	if type(f) ~= 'function' then out('wrap: ' .. name .. ' is not defined') return end
	S.calls[name] = { n = 0, yes = 0, args = '' }
	_G[name] = function(...)
		local c = S.calls[name]
		c.n = c.n + 1
		local r = f(...)
		if r then c.yes = c.yes + 1 end
		if c.n <= 3 then
			local a = {}
			for i = 1, select('#', ...) do
				local v = select(i, ...)
				a[#a + 1] = (type(v) == 'userdata' or type(v) == 'table') and (pcall(function() return v.m_id end) and ('id ' .. tostring(v.m_id)) or type(v)) or tostring(v)
			end
			c.args = c.args .. '[' .. table.concat(a, ', ') .. ' -> ' .. tostring(r) .. '] '
		end
		return r
	end
end
local function calls(name) local c = S.calls[name] or { n = 0, yes = 0, args = '' } return c end

-- combat: Point Blank Shot (both sides), Hamstring on a backstab, Lingering Song (timing 10), Empower Spell
local function combatSetup()
	for _, n in ipairs({ 'SAF_HasPointBlank', 'SAF_ApplyHamstring', 'SAF_ExtendSongTicks', 'SAF_EmpowerRoll',
		'EEex_Sprite_Hook_ShouldIgnoreMeleeingWithRangedPenalty' }) do wrap(n) end
	unpause()
	pcall(IEX_NativeHook_AddListener, 'effectDice', function(src, tgt, op, count, sides, roll)
		local eff = IEX_EffectDice_Effect and IEX_EffectDice_Effect()
		local okR, res = pcall(function() return eff.m_sourceRes:get() end)
		out(('effectDice: op %s %sd%s roll %s effect %s source %s'):format(tostring(op), tostring(count), tostring(sides), tostring(roll), tostring(eff ~= nil), okR and tostring(res) or tostring(res)))
	end)
	local p1 = P(0)
	for i = 0, 5 do if P(i) then apply(P(i), { effectID = 208, effectAmount = 1, durationType = 0, duration = 3000 }) end end
	-- Lingering Song: any effect with timing mode 10 reaches CheckAdd
	apply(p1, { effectID = 0, effectAmount = 1, durationType = 10, duration = 90 })
	-- the melee attacker: a party member holding a weapon
	for i = 0, 5 do
		local sp = P(i)
		if sp and not S.melee then
			local sel = sp.m_equipment.m_selectedWeapon
			local okR, res = pcall(function() return sp.m_equipment.m_items:get(sel).pRes.resref:get() end)
			if okR and res and res:upper() ~= 'FIST' then S.melee = sp out(('combat: melee attacker %s (%s)'):format(sname(sp), res)) end
		end
	end
	S.melee = S.melee or p1
	queue('CreateCreatureObject("ORC01",Myself,0,0,0)', p1)
	out(('combat: setup queued (Player1 %s, actions parsed: %s)'):format(sname(p1), tostring(EEex_Action_ParseResponseString ~= nil)))
end
local function findOrc()
	local ok, list = pcall(EEex_Sprite_GetAllOfTypeStringInRange, P(0), '[ANYONE]', 1500)
	for _, sp in ipairs(ok and type(list) == 'table' and list or {}) do
		if not inParty(sp) and sname(sp) == 'Orc' then return sp end
	end
end
local function combatOrc()
	local orc = findOrc()
	if not orc then return false end
	S.orc = orc
	apply(orc, { effectID = 208, effectAmount = 1, durationType = 0, duration = 3000 })
	apply(orc, { effectID = 18, effectAmount = 300, dwFlags = 0, durationType = 0, duration = 3000 })
	apply(orc, { effectID = 54, effectAmount = 15, dwFlags = 0, durationType = 0, duration = 3000 })  -- THAC0 +15
	apply(orc, { effectID = 263, effectAmount = 3, dwFlags = 0, durationType = 0, duration = 3000 })  -- backstab x
	apply(orc, { effectID = 20, effectAmount = 0, dwFlags = 0, durationType = 0, duration = 3000 })   -- invisible
	orc:setLocalInt('SAF_F_hamstring', 1)
	orc:setLocalInt('SAF_F_pointblank', 1)
	local function now(str, sp)
		local ok, err = pcall(EEex_Action_ExecuteResponseStringOnAIBaseInstantly, str, sp)
		if not ok then out('instant ' .. str .. ': ' .. tostring(err)) end
	end
	now('CreateItem("AROW01",80,0,0)', orc)
	now('CreateItem("BOW05",0,0,0)', orc)
	now('CreateItem("SW1H01",0,0,0)', S.melee)
	-- Empower Spell: opcode 12 with dice from a SAFP source; the control comes from another source
	S.orcHp0 = orc.m_baseStats.m_hitPoints
	apply(orc, { effectID = 12, effectAmount = 0, dwFlags = 0, durationType = 1, numDice = 2, diceSize = 6, m_sourceRes = 'SAFPTEST', sourceID = P(0).m_id })
	apply(orc, { effectID = 12, effectAmount = 0, dwFlags = 0, durationType = 1, numDice = 2, diceSize = 6, m_sourceRes = 'SPWI101', sourceID = P(0).m_id })
	out(('combat: orc %d ready (hp %s)'):format(orc.m_id, tostring(S.orcHp0)))
	return true
end
local function combatAttack(t)
	if not S.orc then return end
	if not S.phase2 then
		-- phase 1: the invisible orc attacks on its own script (backstab); phase 2: visible, Point Blank
		if calls('SAF_ApplyHamstring').n == 0 and t < S.fightStart + 5 then return end
		S.phase2 = t
		for level = 0, 7 do pcall(IEX_SetScriptLevelResRef, S.orc, level, '') end
		apply(S.orc, { effectID = 116, durationType = 1 })  -- remove invisibility
		S.equipPending = true
		out('combat: phase 2 (Point Blank) at tick ' .. t)
	end
	if S.equipPending then
		S.equipPending = false
		local function move(sp, res, to)
			local base = EEex_UDToPtr(sp.m_equipment.m_items)
			for slot = 18, 34 do
				local okI, r = pcall(function() return sp.m_equipment.m_items:get(slot).pRes.resref:get() end)
				if okI and r and r:upper() == res then
					local a, b = base + slot * 8, base + to * 8
					local pa, pb = EEex_ReadPtr(a), EEex_ReadPtr(b)
					EEex_WritePtr(a, pb) EEex_WritePtr(b, pa)
					return true
				end
			end
		end
		local okA = move(S.orc, 'AROW01', 11)
		local okB = move(S.orc, 'BOW05', 37)
		local okS = move(S.melee, 'SW1H01', 35)
		pcall(function() S.orc.m_equipment.m_selectedWeapon = 11 S.orc.m_equipment.m_selectedWeaponAbility = 0 end)  -- a launcher attack selects the ammo slot
		pcall(function() S.melee.m_equipment.m_selectedWeapon = 35 S.melee.m_equipment.m_selectedWeaponAbility = 0 end)
		out(('combat: items moved arrows %s bow %s sword %s'):format(tostring(okA), tostring(okB), tostring(okS)))
	end
	if not S.weaponLogged then
		local sel = S.orc.m_equipment.m_selectedWeapon
		local okR, res = pcall(function() return S.orc.m_equipment.m_items:get(sel).pRes.resref:get() end)
		out(('combat: orc weapon slot %s %s, hp %s'):format(tostring(sel), okR and tostring(res) or '?', tostring(S.orc.m_baseStats.m_hitPoints)))
		local sel2 = S.melee.m_equipment.m_selectedWeapon
		local okM, resM = pcall(function() return S.melee.m_equipment.m_items:get(sel2).pRes.resref:get() end)
		out(('combat: melee attacker %s slot %s %s'):format(sname(S.melee), tostring(sel2), okM and tostring(resM) or '?'))
		for _, who in ipairs({ S.orc, S.melee }) do
			local inv = {}
			for slot = 0, 38 do
				local okI, r = pcall(function() return who.m_equipment.m_items:get(slot).pRes.resref:get() end)
				if okI and r then inv[#inv + 1] = slot .. '=' .. r end
			end
			out(('  %s items: %s'):format(sname(who), table.concat(inv, ' ')))
		end
		S.weaponLogged = (S.weaponTries or 0) >= 2 or (okR and tostring(res):upper() == 'BOW05')
		S.weaponTries = (S.weaponTries or 0) + 1
	end
	out(('combat: actions orc %s melee %s, distance %s'):format(tostring(S.orc.m_curAction.m_actionID), tostring(S.melee.m_curAction.m_actionID),
		tostring(math.floor(math.sqrt((S.orc.m_pos.x - S.melee.m_pos.x) ^ 2 + (S.orc.m_pos.y - S.melee.m_pos.y) ^ 2)))))
	local slot = 'Player1'
	for i = 0, 5 do if P(i) and P(i).m_id == S.melee.m_id then slot = 'Player' .. (i + 1) end end
	if S.orc.m_curAction.m_actionID == 0 then queue('Attack(' .. slot .. ')', S.orc) end
	if S.melee.m_curAction.m_actionID == 0 then queue('Attack(NearestEnemyOf(Myself))', S.melee) end
end
local function combatReport()
	if S.melee then queue('ClearActions(Myself)', S.melee) end
	if S.orc then queue('ClearActions(Myself)', S.orc) end
	for _, n in ipairs({ 'SAF_HasPointBlank', 'EEex_Sprite_Hook_ShouldIgnoreMeleeingWithRangedPenalty', 'SAF_ApplyHamstring',
		'SAF_ExtendSongTicks', 'SAF_EmpowerRoll' }) do
		local c = calls(n)
		out(('calls %s: %d (true %d) %s'):format(n, c.n, c.yes, c.args))
	end
	check('Point Blank, defender: SAF_HasPointBlank called in Hit/Damage and true for the orc archer', calls('SAF_HasPointBlank').yes > 0)
	check('Point Blank, archer: close-range penalty hook called and true', calls('EEex_Sprite_Hook_ShouldIgnoreMeleeingWithRangedPenalty').yes > 0)
	check('Hamstring: backstab hook called (invisible orc, multiplier 4)', calls('SAF_ApplyHamstring').n > 0)
	check('Lingering Song: timing-10 effect reaches SAF_ExtendSongTicks', calls('SAF_ExtendSongTicks').n >= 1)
	check('Empower: SAFP opcode 12 reaches SAF_EmpowerRoll once (control from SPWI101 does not)', calls('SAF_EmpowerRoll').n == 1)
	local roll = tonumber((calls('SAF_EmpowerRoll').args or ''):match(', (%d+) %->') or '')
	check('Empower: roll argument is the 2d6 total', roll and roll >= 2 and roll <= 12, roll)
end

-- cleave: Cleave / Great Cleave (patched mod, tools/morpheus/0008-sa-cleave-iex.patch). A fighter that kills with each
-- hit (a sword: fist damage cannot kill) stands among eight orcs: a kill gives an extra main-hand strike (SAF_CleaveStrike = IEX_Sprite_WeaponStrike) on
-- another orc; with Great Cleave a strike that kills chains. A plain opcode 12 effect (no marker) must not reach the
-- mod's damage observers (the router's guard).
local function orcs()
	local ok, list = pcall(EEex_Sprite_GetAllOfTypeStringInRange, P(0), '[ANYONE]', 2000)
	local t = {}
	for _, sp in ipairs(ok and type(list) == 'table' and list or {}) do
		if not inParty(sp) and sname(sp) == 'Orc' then t[#t + 1] = sp end
	end
	return t
end
local function cleaveSetup()
	for _, n in ipairs({ 'SAF_TagMelee', 'SAF_BeforeMeleeDamage', 'SAF_AfterMeleeDamage' }) do wrap(n) end
	do  -- each marked damage: target, marker (normal SAF1 / strike SAF2), hp, the attacker's per-round gate, pending
		local after = SAF_AfterMeleeDamage
		SAF_AfterMeleeDamage = function(effect, target)
			local r = after(effect, target)
			pcall(function()
				local a = EEex_GameObject_Get(effect.m_sourceId)
				local okG, gt = pcall(function() return EngineGlobals.g_pBaldurChitin.m_pObjectGame.m_worldTime.m_gameTime end)
				local pend = a and EEex_GetUDAux(a).SAF_cleavePending
				if pend and pend.victim == target.m_id then  -- this kill gave a pending strike: from a strike (Great Cleave) or not
					S.pendingFromStrike = effect.m_effectAmount5 == 0x53414632
				end
				out(('  after-damage: target %d hp %d marker %x, time %s, attacker next cleave %s, pending %s'):format(target.m_id,
					target.m_baseStats.m_hitPoints, effect.m_effectAmount5, tostring(okG and gt),
					tostring(a and a:getLocalInt('SAF_CLEAVE_NEXT')), pend and ('victim ' .. tostring(pend.victim)) or 'none'))
			end)
			return r
		end
	end
	S.strikes = {}
	local strike = rawget(_G, 'SAF_CleaveStrike')
	out(('cleave: SAF_CleaveStrike is %s (IEX_Sprite_WeaponStrike %s), cleave disabled = %s, greatcleave disabled = %s'):format(
		tostring(strike), tostring(IEX_Sprite_WeaponStrike), tostring(SAF_Catalog and SAF_Catalog.cleave and SAF_Catalog.cleave.disabled),
		tostring(SAF_Catalog and SAF_Catalog.greatcleave and SAF_Catalog.greatcleave.disabled)))
	check('cleave: feat enabled (catalog: not disabled)', SAF_Catalog and SAF_Catalog.cleave and not SAF_Catalog.cleave.disabled)
	check('cleave: SAF_CleaveStrike is IEX_Sprite_WeaponStrike', strike ~= nil and strike == IEX_Sprite_WeaponStrike)
	for _, n in ipairs({ 'meleeWeaponDamage', 'damageApplyBefore', 'damageApplyAfter' }) do
		local okI, inst = pcall(IEX_NativeHook_Installed, n)
		check('cleave: hook point ' .. n .. ' installed', okI and inst)
	end
	if strike then
		SAF_CleaveStrike = function(a, t, i, ab)
			if S.pendingFromStrike then S.chained = true end  -- the kill that asked for this strike was a strike's
			local r = strike(a, t, i, ab)
			local okT, tg = pcall(EEex_PtrToUD, t, 'CGameSprite')
			local hp = okT and tg and tg.m_baseStats.m_hitPoints
			S.strikes[#S.strikes + 1] = { tick = S.worldTicks, target = okT and tg and tg.m_id, hp = hp, ptr = r }
			out(('cleave: strike %d on %s (hp %s) -> %s'):format(#S.strikes, okT and tg and tostring(tg.m_id) or '?', tostring(hp), tostring(r)))
			return r
		end
	end
	unpause()
	local p1 = P(0)
	for i = 0, 5 do
		local sp = P(i)
		if sp then
			apply(sp, { effectID = 208, effectAmount = 1, durationType = 0, duration = 6000 })  -- minimum HP 1
			if sp.m_id ~= p1.m_id then
				for level = 0, 7 do pcall(IEX_SetScriptLevelResRef, sp, level, '') end
				queue('ClearActions(Myself)', sp)
			end
		end
	end
	S.melee = p1
	for level = 0, 7 do pcall(IEX_SetScriptLevelResRef, p1, level, '') end
	p1:setLocalInt('SAF_F_cleave', 1)
	p1:setLocalInt('SAF_F_greatcleave', 1)
	apply(p1, { effectID = 54, effectAmount = 20, durationType = 0, duration = 6000 })   -- THAC0 +20: every swing hits
	apply(p1, { effectID = 73, effectAmount = 60, durationType = 0, duration = 6000 })   -- damage +60: every hit kills
	-- a real weapon: fist damage is non-lethal in the EE (the target falls unconscious at 1 hp), so it never kills
	local okC, errC = pcall(EEex_Action_ExecuteResponseStringOnAIBaseInstantly, 'CreateItem("SW1H01",0,0,0)', p1)
	if not okC then out('instant CreateItem: ' .. tostring(errC)) end
	S.equipPending = true
	out(('cleave: orcs before the spawn %d, attacker at %d.%d'):format(#orcs(), p1.m_pos.x, p1.m_pos.y))
	-- around the attacker, within a sword's reach: each kill can be followed by a strike on another orc
	-- (8: Cleave is once per round, and a strike only follows a kill when the attacker's effect lists are re-evaluated
	-- within 15 ticks; more orcs give Great Cleave its chain: a strike that kills while another orc is in reach)
	for _, spot in ipairs({ { 30, 0 }, { -30, 0 }, { 0, 24 }, { 0, -24 }, { 24, 20 }, { -24, 20 }, { 24, -20 }, { -24, -20 } }) do
		queue(('CreateCreature("ORC01",[%d.%d],0)'):format(p1.m_pos.x + spot[1], p1.m_pos.y + spot[2]), p1)
	end
end
local function cleaveFight(t)
	if S.equipPending then  -- the sword from the backpack to the first weapon slot, selected (as the combat mode does)
		S.equipPending = false
		local p1 = P(0)
		local base = EEex_UDToPtr(p1.m_equipment.m_items)
		local moved = false
		for slot = 18, 34 do
			local okI, r = pcall(function() return p1.m_equipment.m_items:get(slot).pRes.resref:get() end)
			if not moved and okI and r and r:upper() == 'SW1H01' then
				local a, b = base + slot * 8, base + 35 * 8
				local pa, pb = EEex_ReadPtr(a), EEex_ReadPtr(b)
				EEex_WritePtr(a, pb) EEex_WritePtr(b, pa)
				moved = true
			end
		end
		pcall(function() p1.m_equipment.m_selectedWeapon = 35 p1.m_equipment.m_selectedWeaponAbility = 0 end)
		local sel = p1.m_equipment.m_selectedWeapon
		local okR, res = pcall(function() return p1.m_equipment.m_items:get(sel).pRes.resref:get() end)
		out(('cleave: attacker %s, sword moved %s, weapon slot %s %s'):format(sname(p1), tostring(moved), tostring(sel), okR and tostring(res) or '?'))
	end
	local list = orcs()
	if not S.orcIds then
		if #list < 8 then return end
		S.orcIds = {}
		for _, o in ipairs(list) do
			S.orcIds[#S.orcIds + 1] = o.m_id
			for level = 0, 7 do pcall(IEX_SetScriptLevelResRef, o, level, '') end  -- they stand still
			queue('ClearActions(Myself)', o)
			apply(o, { effectID = 0, effectAmount = -20, durationType = 0, duration = 6000 })  -- AC: always hit
		end
		local pos = {}
		for _, o in ipairs(list) do pos[#pos + 1] = ('%d.%d'):format(o.m_pos.x, o.m_pos.y) end
		out(('cleave: orcs %s at %s, attacker at %d.%d'):format(table.concat(S.orcIds, ' '), table.concat(pos, ' '), P(0).m_pos.x, P(0).m_pos.y))
		-- guard check: a plain opcode 12 (no Cleave marker) on an orc from the attacker
		S.beforeAtPlain = calls('SAF_BeforeMeleeDamage').n
		apply(list[1], { effectID = 12, effectAmount = 1, dwFlags = 0, durationType = 1, sourceID = P(0).m_id })
		S.plainAt = t
		S.fightFrom = t + 1
		-- (diagnostic) game times at which the attacker's effect lists are re-evaluated
		S.reevals = {}
		IEX_AddListener('OpcodeListsResolved', function(sp)
			if sp.m_id == P(0).m_id and #S.reevals < 400 then
				local okG, gt = pcall(function() return EngineGlobals.g_pBaldurChitin.m_pObjectGame.m_worldTime.m_gameTime end)
				S.reevals[#S.reevals + 1] = okG and gt or -1
			end
		end)
		-- the attacker picks the next orc at once (as a party AI script would), not only at the probe's next tick
		IEX_AddListener('EngineTickDone', function()
			if not S.fightFrom or S.worldTicks < S.fightFrom or (S.alive or 1) == 0 then return end
			local p1 = P(0)
			if p1 and p1.m_curAction.m_actionID == 0 then queue('Attack(NearestEnemyOf(Myself))', p1) end
			-- The mod resolves a pending strike when the attacker's effect lists are next re-evaluated, and drops it
			-- after 15 ticks. The engine re-evaluates them on its own cadence (multiples of 16 ticks here, often too
			-- late: run cleave-l-cleave-fix11). To test the Great Cleave chain itself, a no-op effect on the attacker
			-- asks for that re-evaluation on the tick after each kill that leaves a strike pending.
			local aux = p1 and EEex_GetUDAux(p1)
			local pend = aux and aux.SAF_cleavePending
			if pend and pend ~= S.nudged then
				S.nudged = pend
				S.nudges = (S.nudges or 0) + 1
				apply(p1, { effectID = 0, effectAmount = 0, durationType = 0, duration = 1 })
			end
		end)
		return
	end
	if S.plainAt and t == S.plainAt + 1 then
		check('cleave: an unmarked damage effect does not reach SAF_BeforeMeleeDamage (guard)',
			calls('SAF_BeforeMeleeDamage').n == S.beforeAtPlain, calls('SAF_BeforeMeleeDamage').n - S.beforeAtPlain)
	end
	local alive = 0
	for _, id in ipairs(S.orcIds) do
		local o = EEex_GameObject_Get(id)
		if o and o.m_baseStats.m_hitPoints > 0 then alive = alive + 1 end
	end
	out(('cleave tick %d: orcs alive %d, tag %d before %d after %d strikes %d, attacker action %s'):format(t, alive,
		calls('SAF_TagMelee').n, calls('SAF_BeforeMeleeDamage').n, calls('SAF_AfterMeleeDamage').n, #S.strikes,
		tostring(P(0).m_curAction.m_actionID)))
	S.alive = alive
	if t % 5 == 1 then  -- detail: game time, target, each orc's hp / distance / allegiance
		local p1 = P(0)
		local okT, gt = pcall(function() return EngineGlobals.g_pBaldurChitin.m_pObjectGame.m_worldTime.m_gameTime end)
		local okA, actee = pcall(function() return p1.m_curAction.m_acteeID.m_Instance end)
		local det = {}
		for _, id in ipairs(S.orcIds) do
			local o = EEex_GameObject_Get(id)
			if o then
				det[#det + 1] = ('%d hp %s d %d ea %s'):format(id, tostring(o.m_baseStats.m_hitPoints),
					math.floor(math.sqrt((o.m_pos.x - p1.m_pos.x) ^ 2 + (o.m_pos.y - p1.m_pos.y) ^ 2)), tostring(o.m_typeAI.m_EnemyAlly))
			end
		end
		out(('  game time %s, attacker target %s, orcs: %s'):format(tostring(okT and gt), tostring(okA and actee), table.concat(det, '; ')))
		local o1 = okA and EEex_GameObject_Get(actee)
		if o1 and not S.fxDumped and o1.m_baseStats.m_hitPoints <= 1 then  -- what keeps the target alive
			S.fxDumped = true
			local ops = {}
			for _, list in ipairs({ 'm_timedEffectList', 'm_equipedEffectList' }) do
				pcall(EEex_Utility_IterateCPtrList, o1[list], function(fx)
					ops[#ops + 1] = ('%s:%d/%d/%d'):format(list:sub(3, 7), fx.m_effectId, fx.m_effectAmount, fx.m_dWFlags)
				end)
			end
			out('  target effects: ' .. table.concat(ops, ' '))
		end
	end
	if t == S.fightFrom - 1 then
		local p1 = P(0)
		local d = {}
		for _, id in ipairs(S.orcIds) do
			local o = EEex_GameObject_Get(id)
			if o then d[#d + 1] = math.floor(math.sqrt((o.m_pos.x - p1.m_pos.x) ^ 2 + (o.m_pos.y - p1.m_pos.y) ^ 2)) end
		end
		out('cleave: orc distances ' .. table.concat(d, ' '))
	end
	if t >= S.fightFrom and P(0).m_curAction.m_actionID == 0 and alive > 0 then queue('Attack(NearestEnemyOf(Myself))', P(0)) end
end
local function cleaveReport()
	for _, n in ipairs({ 'SAF_TagMelee', 'SAF_BeforeMeleeDamage', 'SAF_AfterMeleeDamage' }) do
		local c = calls(n)
		out(('calls %s: %d %s'):format(n, c.n, c.args))
	end
	local hits, kills, chained = 0, 0, S.chained == true
	for i, st in ipairs(S.strikes or {}) do
		if st.ptr and st.ptr ~= 0 then hits = hits + 1 end
		local o = st.target and EEex_GameObject_Get(st.target)
		if st.ptr and st.ptr ~= 0 and (not o or o.m_baseStats.m_hitPoints <= 0) then kills = kills + 1 end
	end
	out('attacker lists re-evaluated at: ' .. table.concat(S.reevals or {}, ' ') .. '; re-evaluations asked: ' .. tostring(S.nudges or 0))
	check('cleave: the mod tags melee damage (SAF_TagMelee via meleeWeaponDamage)', calls('SAF_TagMelee').n > 0)
	check('cleave: marked damage reaches SAF_BeforeMeleeDamage / SAF_AfterMeleeDamage', calls('SAF_BeforeMeleeDamage').n > 0 and calls('SAF_AfterMeleeDamage').n > 0)
	check('cleave: a kill gives an extra strike (SAF_CleaveStrike called)', #(S.strikes or {}) > 0, #(S.strikes or {}))
	check('cleave: an extra strike hits and its damage effect reaches the target', hits > 0 and kills > 0, hits .. ' hits, ' .. kills .. ' kills')
	check('great cleave: a killing strike chains to another orc', chained)
	check('cleave: all orcs dead at the end', (S.alive or 1) == 0, S.alive)
end

-- levelup: the feat chooser on the level-up proficiency step: open, pick, cancel; then open, pick, accept
-- hitchance: EEex.GetWeaponHitChance / EEex.CanAttackWithLeftHand (IEX_Sprite_WeaponHitChance /
-- IEX_Sprite_CanAttackWithLeftHand) against the engine's own CGameSprite::Hit. Player1 (5 attacks per round) attacks a
-- still orc; on each of its swings the hitRoll point forces the next untested d20 face of that hand, the chance is asked
-- at that moment (inside Hit) and attackResult gives the engine's verdict: the faces that hit must be the top
-- chance / 5 faces. Cases: base (one sword), two swords (both hands), a natural phase (no
-- forcing: hit == roll in the announced top faces), orc AC -8, Player1 THAC0 +5; off hand: false with one sword, a shield, a two-handed sword
-- (and a sword in slot 9), true with two swords. Then the mod's enemy Power Attack choice (SAF_EnemyModes.update, which
-- calls EEex.CanAttackWithLeftHand / EEex.GetWeaponHitChance) on the orc, without a Lua error.
local function itemAt(sp, slot)
	local ok, it = pcall(function() return sp.m_equipment.m_items:get(slot) end)
	return ok and it or nil
end
local function resAt(sp, slot)
	local ok, r = pcall(function() return sp.m_equipment.m_items:get(slot).pRes.resref:get() end)
	return ok and r and r:upper() or nil
end
-- swaps the item named res (backpack 18..34 or any slot) into slot `to`
local function moveItem(sp, res, to)
	local base = EEex_UDToPtr(sp.m_equipment.m_items)
	for _, slot in ipairs({ 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 9, 35, 36, 37, 38 }) do
		if slot ~= to and resAt(sp, slot) == res then
			local a, b = base + slot * 8, base + to * 8
			local pa, pb = EEex_ReadPtr(a), EEex_ReadPtr(b)
			EEex_WritePtr(a, pb) EEex_WritePtr(b, pa)
			return true
		end
	end
	return false
end
-- empties slot `from` into the first empty backpack slot
local function stowItem(sp, from)
	local base = EEex_UDToPtr(sp.m_equipment.m_items)
	if EEex_ReadPtr(base + from * 8) == 0 then return true end
	for slot = 18, 33 do
		if EEex_ReadPtr(base + slot * 8) == 0 then
			EEex_WritePtr(base + slot * 8, EEex_ReadPtr(base + from * 8))
			EEex_WritePtr(base + from * 8, 0)
			return true
		end
	end
	return false
end
local function refresh(sp) apply(sp, { effectID = 0, effectAmount = 0, durationType = 0, duration = 1 }) end  -- re-evaluate stats

local HC_CASES = {
	{ name = 'base', hands = { 'R' }, left = false, enter = function(p1, orc) end },
	{ name = 'two swords', hands = { 'R', 'L' }, left = true, enter = function(p1, orc)
		S.hcMoved = moveItem(p1, 'SW1H01', 9) end },
	{ name = 'natural', natural = 12, hands = { 'R', 'L' }, enter = function(p1, orc) end },
	{ name = 'orc AC -8', hands = { 'R' }, enter = function(p1, orc)
		apply(orc, { effectID = 0, effectAmount = 8, dwFlags = 0, durationType = 0, duration = 6000 }) end },
	{ name = 'THAC0 +5', hands = { 'R' }, enter = function(p1, orc)
		apply(p1, { effectID = 54, effectAmount = 5, dwFlags = 0, durationType = 0, duration = 6000 }) end },
	{ name = 'shield', hands = {}, left = false, enter = function(p1, orc)
		stowItem(p1, 9) S.hcMoved = moveItem(p1, 'SHLD01', 9) end },
	{ name = 'two-handed sword + sword in slot 9', hands = {}, left = false, enter = function(p1, orc)
		stowItem(p1, 9) moveItem(p1, 'SW1H01', 9)
		S.hcMoved = moveItem(p1, 'SW2H01', 35)
		pcall(function() p1.m_equipment.m_selectedWeapon = 35 p1.m_equipment.m_selectedWeaponAbility = 0 end) end },
}

local function hcHand(p1)
	if (p1.m_leftAttack or 0) == 0 then return 'R' end
	local off = itemAt(p1, 9)
	if not off then return 'R' end
	local okT, ty = pcall(function() return off:getItemType() end)
	if okT and ty == 12 then return 'R' end
	return 'L'
end
local function hcSetup()
	unpause()
	local p1 = P(0)
	for i = 0, 5 do
		local sp = P(i)
		if sp then
			apply(sp, { effectID = 208, effectAmount = 1, durationType = 0, duration = 9000 })  -- minimum HP 1
			for level = 0, 7 do pcall(IEX_SetScriptLevelResRef, sp, level, '') end
			if sp.m_id ~= p1.m_id then queue('ClearActions(Myself)', sp) end
		end
	end
	apply(p1, { effectID = 1, effectAmount = 5, dwFlags = 1, durationType = 0, duration = 9000 })  -- 5 attacks per round
	for _, res in ipairs({ 'SW1H01', 'SW1H01', 'SHLD01', 'SW2H01' }) do
		local ok, err = pcall(EEex_Action_ExecuteResponseStringOnAIBaseInstantly, ('CreateItem("%s",0,0,0)'):format(res), p1)
		if not ok then out('instant CreateItem ' .. res .. ': ' .. tostring(err)) end
	end
	queue(('CreateCreature("ORC01",[%d.%d],0)'):format(p1.m_pos.x + 30, p1.m_pos.y), p1)
	S.hc = { res = {}, case = 0, natural = {} }
	-- the face to force for each hand of the current case: the first face not seen yet
	pcall(IEX_NativeHook_AddListener, 'hitRoll', function(attacker, target, roll)
		local H = S.hc
		if not H.active or not S.orc or attacker.m_id ~= P(0).m_id or target.m_id ~= S.orc.m_id then return nil end
		local p = P(0)
		local hand = hcHand(p)
		local eq = p.m_equipment
		local item = hand == 'L' and itemAt(p, 9) or itemAt(p, eq.m_selectedWeapon)
		local index = hand == 'L' and 0 or eq.m_selectedWeaponAbility
		local okC, chance = pcall(EEex.GetWeaponHitChance, p, target, item, index, hand == 'L')
		local face = roll
		local c = H.res[H.case]
		if not H.natural[H.case] then
			local seen = c[hand]
			if seen then
				face = nil
				for f = 0, 19 do if seen[f] == nil then face = f break end end
				if face == nil then face = roll end
			end
		end
		H.pending = { hand = hand, face = face, chance = okC and chance or ('error ' .. tostring(chance)) }
		return face
	end)
	pcall(IEX_NativeHook_AddListener, 'attackResult', function(attacker, target, hit)
		local H = S.hc
		local pend = H.pending
		H.pending = nil
		if not pend or not H.active or attacker.m_id ~= P(0).m_id then return end
		local c = H.res[H.case]
		c[pend.hand] = c[pend.hand] or {}
		if H.natural[H.case] then
			c.list = c.list or {}
			c.list[#c.list + 1] = { hand = pend.hand, face = pend.face, hit = hit ~= 0, chance = pend.chance }
		elseif c[pend.hand][pend.face] == nil then
			c[pend.hand][pend.face] = { hit = hit ~= 0, chance = pend.chance }
		end
	end)
	out(('hitchance: setup (EEex.GetWeaponHitChance %s, EEex.CanAttackWithLeftHand %s)'):format(
		tostring(EEex.GetWeaponHitChance), tostring(EEex.CanAttackWithLeftHand)))
	check('hitchance: EEex.GetWeaponHitChance / CanAttackWithLeftHand defined', type(EEex.GetWeaponHitChance) == 'function'
		and type(EEex.CanAttackWithLeftHand) == 'function')
end
local function hcFaces(seen)
	local hits, top, n = {}, nil, 0
	for f = 0, 19 do if seen[f] then n = n + 1 if seen[f].hit then hits[#hits + 1] = f + 1 end end end
	return hits, n
end
local function hcVerify(case)
	local c = S.hc.res[S.hc.case]
	for _, hand in ipairs(case.hands) do
		local seen = c[hand] or {}
		local hits, n = hcFaces(seen)
		local chances, same, chance = {}, true, nil
		for f = 0, 19 do
			if seen[f] then
				chances[tostring(seen[f].chance)] = true
				if chance == nil then chance = seen[f].chance elseif chance ~= seen[f].chance then same = false end
			end
		end
		local ok = n == 20 and same and type(chance) == 'number' and #hits * 5 == chance
		-- the faces that hit are the top ones (a contiguous range ending at 20)
		if ok then for i, f in ipairs(hits) do if f ~= 20 - #hits + i then ok = false end end end
		local list = {}
		for k in pairs(chances) do list[#list + 1] = k end
		out(('hitchance %s %s: faces seen %d, hit faces {%s}, announced %s'):format(case.name, hand, n,
			table.concat(hits, ','), table.concat(list, '/')))
		S.hc.summary = S.hc.summary or {}
		S.hc.summary[#S.hc.summary + 1] = ('%s %s: %s%% announced, %d/20 faces hit'):format(case.name, hand, table.concat(list, '/'), #hits)
		check(('hitchance %s, %s hand: chance = hitting d20 faces x 5 (engine Hit)'):format(case.name, hand == 'L' and 'left' or 'right'),
			ok, ('%d faces x 5 = %d, announced %s'):format(#hits, #hits * 5, table.concat(list, '/')))
	end
end
local function hcVerifyNatural(case)
	local c = S.hc.res[S.hc.case]
	local n, agree, hands = 0, 0, {}
	for _, a in ipairs(c.list or {}) do
		n = n + 1
		hands[a.hand] = (hands[a.hand] or 0) + 1
		local predicted = type(a.chance) == 'number' and (a.face + 1) > 20 - a.chance / 5
		if predicted == a.hit then agree = agree + 1
		else out(('hitchance natural: %s hand roll %d hit %s, announced %s'):format(a.hand, a.face + 1, tostring(a.hit), tostring(a.chance))) end
	end
	out(('hitchance natural: %d swings (R %d, L %d), %d as announced'):format(n, hands.R or 0, hands.L or 0, agree))
	check('hitchance natural rolls: every hit / miss as the announced chance says', n >= (case.natural or 1) and agree == n, agree .. '/' .. n)
end
-- step 1: the orc gets the feat and attacks Player1 (the mod looks at an attack action and its target); step 2 (two
-- probe ticks later): SAF_EnemyModes.update(orc), counting the mod's calls of the two EEex functions.
local function hcEnemyStart()
	local orc = S.orc
	orc:setLocalInt('SAF_F_powerattack', 1)
	if orc:getLocalInt('SAF_NPC_DONE') ~= 1 then
		for k, v in pairs(rawget(_G, 'SAF_NPCProfiles') or {}) do
			if type(v) == 'table' and not v.joinable then
				orc:setLocalInt('SAF_NPC_DONE', 1) orc:setLocalInt('SAF_NPC_READY', k) S.hc.readyKey = k break
			end
		end
	end
	queue('Attack(Player1)', orc)
end
local function hcEnemyModes()
	local orc = S.orc
	local calls = { left = 0, chance = 0 }
	local cl, ch = EEex.CanAttackWithLeftHand, EEex.GetWeaponHitChance
	EEex.CanAttackWithLeftHand = function(...) calls.left = calls.left + 1 return cl(...) end
	EEex.GetWeaponHitChance = function(...) calls.chance = calls.chance + 1 return ch(...) end
	local okU, errU = true, 'SAF_EnemyModes.update missing'
	if SAF_EnemyModes and SAF_EnemyModes.update then
		pcall(function() EEex_GetUDAux(orc).SAF_enemyModes = nil end)
		okU, errU = xpcall(function() SAF_EnemyModes.update(orc) end, debug.traceback)
	else
		okU = false
	end
	EEex.CanAttackWithLeftHand, EEex.GetWeaponHitChance = cl, ch
	out(('hitchance: SAF_EnemyModes.update on the orc (action %s, target %s, NPC done %s, profile key set %s, power attack %s): %s; calls CanAttackWithLeftHand %d, GetWeaponHitChance %d'):format(
		tostring(orc.m_curAction.m_actionID), tostring(orc.m_targetId), tostring(orc:getLocalInt('SAF_NPC_DONE')),
		tostring(S.hc.readyKey), tostring(orc:getLocalInt('SAF_F_powerattack')), okU and 'ok' or tostring(errU), calls.left, calls.chance))
	check('S&A enemy Power Attack: SAF_EnemyModes.update runs without a Lua error', okU, not okU and errU or nil)
	check('S&A enemy Power Attack: the mod asked EEex.CanAttackWithLeftHand', calls.left > 0, calls.left)
end
local function hcTick(t)
	local H = S.hc
	local p1 = P(0)
	if not S.orc then
		if not H.equipped then
			H.equipped = true
			local okM = moveItem(p1, 'SW1H01', 35)
			pcall(function() p1.m_equipment.m_selectedWeapon = 35 p1.m_equipment.m_selectedWeaponAbility = 0 end)
			refresh(p1)
			out(('hitchance: sword in slot 35 %s, selected %s'):format(tostring(okM), tostring(resAt(p1, p1.m_equipment.m_selectedWeapon))))
		end
		for _, o in ipairs(orcs()) do S.orc = o end
		if not S.orc then
			if t > 15 then check('hitchance: orc spawned', false) H.finished = true end
			return
		end
		local orc = S.orc
		for level = 0, 7 do pcall(IEX_SetScriptLevelResRef, orc, level, '') end
		queue('ClearActions(Myself)', orc)
		apply(orc, { effectID = 208, effectAmount = 1, durationType = 0, duration = 9000 })
		apply(orc, { effectID = 18, effectAmount = 500, dwFlags = 0, durationType = 0, duration = 9000 })
		out(('hitchance: orc %d at %d.%d, attacker at %d.%d'):format(orc.m_id, orc.m_pos.x, orc.m_pos.y, p1.m_pos.x, p1.m_pos.y))
		return
	end
	local orc = S.orc
	if H.enemyAt then
		if t >= H.enemyAt + 2 then
			local ok, err = pcall(hcEnemyModes)
			if not ok then out('enemy modes error: ' .. tostring(err)) check('S&A enemy Power Attack check ran', false, err) end
			H.finished = true
		end
		return
	end
	-- next case: enter it, then (next tick) check the off hand and start collecting
	if H.case == 0 or H.caseDone then
		H.active = false
		H.caseDone = false
		H.case = H.case + 1
		local case = HC_CASES[H.case]
		if not case then
			queue('ClearActions(Myself)', p1)
			local ok, err = pcall(hcEnemyStart)
			if not ok then out('enemy modes setup error: ' .. tostring(err)) end
			H.enemyAt = t
			return
		end
		H.res[H.case] = {}
		H.natural[H.case] = case.natural ~= nil
		S.hcMoved = nil
		case.enter(p1, orc)
		refresh(p1)
		H.enteredAt = t
		out(('hitchance case %d "%s" entered (moved %s), slots 9=%s %d=%s'):format(H.case, case.name, tostring(S.hcMoved),
			tostring(resAt(p1, 9)), p1.m_equipment.m_selectedWeapon, tostring(resAt(p1, p1.m_equipment.m_selectedWeapon))))
		return
	end
	local case = HC_CASES[H.case]
	if t == H.enteredAt + 1 then
		local okL, left = pcall(EEex.CanAttackWithLeftHand, p1)
		out(('hitchance case "%s": attacks per round %s, CanAttackWithLeftHand %s, orc AC %s, attacker THAC0 %s'):format(case.name,
			tostring(p1:getStat(8)), tostring(okL and left or left), tostring(orc:getStat(2)), tostring(p1:getStat(7))))
		if case.left ~= nil then
			check(('off hand, %s: EEex.CanAttackWithLeftHand = %s'):format(case.name, tostring(case.left)), okL and left == case.left, left)
		end
		if #case.hands == 0 then H.caseDone = true return end
		H.active = true
		H.caseFrom = t
	end
	if not H.active then return end
	if p1.m_curAction.m_actionID == 0 then queue('Attack(NearestEnemyOf(Myself))', p1) end
	local c = H.res[H.case]
	local done = true
	if case.natural then
		done = #(c.list or {}) >= case.natural
	else
		for _, hand in ipairs(case.hands) do
			local _, n = hcFaces(c[hand] or {})
			if n < 20 then done = false end
		end
	end
	if done or t > H.caseFrom + 60 then
		if case.natural then hcVerifyNatural(case) else hcVerify(case) end
		H.caseDone = true
		queue('ClearActions(Myself)', p1)
	end
end

local function cc(m, ...) return createCharScreen[m](createCharScreen, ...) end
local function doneClickable() local ok, r = pcall(cc, 'IsDoneButtonClickable') return ok and r end
local function ownedCount(sp)
	local ok, st = pcall(function() return SAF_Engine.load(sp) end)
	if not ok then return -1 end
	local n = 0
	for _, v in pairs(st.owned or {}) do n = n + v end
	return n
end
local function ownedList(sp)
	local ok, st = pcall(function() return SAF_Engine.load(sp) end)
	if not ok then return '' end
	local t = {}
	for k, v in pairs(st.owned or {}) do t[#t + 1] = tostring(k) .. '=' .. tostring(v) end
	table.sort(t)
	return table.concat(t, ' ')
end
local function lvStart()
	local okA, active = pcall(function() return e:GetActiveEngine() end)
	if not (okA and active == characterScreen) then
		pcall(function() e:SelectEngine(characterScreen) end)
		return false
	end
	local okC, clickable = pcall(function() return characterScreen:IsLevelUpButtonClickable() end)
	if not (okC and clickable) then return false end
	pcall(function() characterScreen:OnLevelUpButtonClick() end)
	return true
end
local function engineName()
	local ok, a = pcall(function() return e:GetActiveEngine() end)
	if not ok then return '?' end
	if a == createCharScreen then return 'createChar' elseif a == characterScreen then return 'character' elseif a == worldScreen then return 'world' end
	return tostring(a)
end
-- other panels of a level-up (skills, HLA, spells): their Done
local function lvOtherPanel()
	if onStack('CHARGEN_HIGH_LEVEL_ABILITIES') then
		for _ = 1, 30 do
			if doneClickable() then break end
			for i, h in ipairs(chargen.HLAs or {}) do if not doneClickable() and h.canAdd then pcall(cc, 'OnHLAButtonClick', i, 1) end end
		end
		pcall(cc, 'OnDoneButtonClick')
		if onStack('CHARGEN_HIGH_LEVEL_ABILITIES') then pcall(Infinity_PopMenu, 'CHARGEN_HIGH_LEVEL_ABILITIES') end
		return 'HLA'
	end
	for _, m in ipairs({ 'CHARGEN_SKILLS', 'CHARGEN_CHOOSE_SPELLS', 'CHARGEN_MEMORIZE_MAGE', 'CHARGEN_MEMORIZE_PRIEST' }) do
		if onStack(m) then
			if m == 'CHARGEN_CHOOSE_SPELLS' then for i = 1, 30 do if doneClickable() then break end pcall(cc, 'OnLearnMageSpellButtonClick', i) end end
			if m == 'CHARGEN_SKILLS' and not doneClickable() then
				pcall(function() EEex_Write32(EEex_UDToPtr(EngineGlobals.g_pBaldurChitin.m_pEngineCreateChar) + 0x780, 0) end)
			end
			Infinity_PopMenu(m)
			pcall(cc, 'OnDoneButtonClick')
			return m
		end
	end
end
local function profPanel() return onStack('LEVELUP_PROFICIENCIES') or onStack('CHARGEN_PROFICIENCIES') end
local function pickFeat()
	SAF_LevelUp.open()
	local open = onStack('SAF_FEATS')
	local rows = SAF_UI.rows or {}
	local picked
	local function native(row) local f = row.id and SAF_Catalog and SAF_Catalog[row.id] return f and f.nativeAction end
	local nNative = 0
	for _, row in ipairs(rows) do if native(row) then nNative = nNative + 1 end end
	if MODE == 'epic' then
		local copy = {} for i, r in ipairs(rows) do copy[i] = r end rows = copy
		out(('epic: %d native-action rows'):format(nNative))
		table.sort(rows, function(a, b) return (native(a) and 1 or 0) > (native(b) and 1 or 0) end)
	end
	for _, row in ipairs(rows) do
		if not row.heading and not row.options and (MODE ~= 'epic' or nNative == 0 or native(row)) then
			S.pickedNative = native(row) and true or false
			SAF_UI.activate('rows', row)
			if SAF_UI.draft and #SAF_UI.draft.choices > 0 then picked = row.name or row.id break end
		end
	end
	return open, #rows, picked, SAF_UI.pool
end

local LV = {}
local function levelupTick()
	local L = S.lv
	L.t = L.t + 1
	if L.t > 60 then check('level-up flow finishes', false, 'stuck at ' .. tostring(L.step)) S.lvDone = true return end
	if L.step == 'start' then
		if lvStart() then L.step = 'panels' L.before = ownedCount(P(0)) out(('%s: level-up opened, %d feats owned'):format(L.name, L.before)) end
	elseif L.step == 'panels' then
		if MODE == 'hla' and onStack('CHARGEN_HIGH_LEVEL_ABILITIES') then
			local function list() local r = IEX_Sprite_GetSelectedHLAs(P(0)) local t = {} for _, h in ipairs(r) do t[#t + 1] = h.ability end return r, table.concat(t, ' ') end
			local b0, b0s = list()
			out(('hla: panel open, %d rows, list before picking: %d [%s]'):format(#(chargen.HLAs or {}), #b0, b0s))
			local picked = {}
			for _ = 1, 30 do
				if doneClickable() then break end
				for i, h in ipairs(chargen.HLAs or {}) do if not doneClickable() and h.canAdd then pcall(cc, 'OnHLAButtonClick', i, 1) picked[#picked + 1] = tostring(h.resref) end end
			end
			local b1, b1s = list()
			out(('hla: picked %d (%s); list before Done: %d [%s]'):format(#picked, table.concat(picked, ' '), #b1, b1s))
			check('hla: list empty before Done (picks are not in it yet)', #b1 == #b0, #b1)
			pcall(cc, 'OnDoneButtonClick')
			if onStack('CHARGEN_HIGH_LEVEL_ABILITIES') then pcall(Infinity_PopMenu, 'CHARGEN_HIGH_LEVEL_ABILITIES') end
			local a1, a1s = list()
			out(('hla: list after the HLA panel Done: %d [%s]'):format(#a1, a1s))
			S.hlaPicked = #picked
			S.hlaAfterPanel = #a1
			return
		end
		if MODE == 'hla' and profPanel() and not S.hlaPicked then
			local ok, err = pcall(cc, 'OnHighLevelAbilitiesButtonClick')
			out('hla: High Level Abilities button: ' .. tostring(ok) .. ' ' .. tostring(err) .. ', panel on stack ' .. tostring(onStack('CHARGEN_HIGH_LEVEL_ABILITIES')))
			if not onStack('CHARGEN_HIGH_LEVEL_ABILITIES') then pcall(Infinity_PushMenu, 'CHARGEN_HIGH_LEVEL_ABILITIES') end
			return
		end
		if MODE == 'hla' and profPanel() then
			local a, as = (function() local r = IEX_Sprite_GetSelectedHLAs(P(0)) local t = {} for _, h in ipairs(r) do t[#t + 1] = h.ability end return r, table.concat(t, ' ') end)()
			out(('hla: proficiency panel, list: %d [%s]'):format(#a, as))
			for _ = 1, 20 do if doneClickable() then break end for _, p in ipairs(chargen.proficiency or {}) do pcall(cc, 'OnProficiencyPlusMinusButtonClick', p.id, true) end end
			if onStack('LEVELUP_PROFICIENCIES') then Infinity_PopMenu('LEVELUP_PROFICIENCIES') end
			if onStack('CHARGEN_PROFICIENCIES') then Infinity_PopMenu('CHARGEN_PROFICIENCIES') end
			pcall(cc, 'OnDoneButtonClick')
			local b, bs = (function() local r = IEX_Sprite_GetSelectedHLAs(P(0)) local t = {} for _, h in ipairs(r) do t[#t + 1] = h.ability end return r, table.concat(t, ' ') end)()
			out(('hla: list after the proficiency Done (level-up confirmed): %d [%s]'):format(#b, bs))
			check('hla: picks are in IEX_Sprite_GetSelectedHLAs after the level-up Done', #b > 0 and #b == (S.hlaPicked or -1), #b)
			L.step = 'check'
			return
		end
		if profPanel() then
			local open, nrows, picked, pool = pickFeat()
			out(L.name .. ': engine at the proficiency panel: ' .. engineName())
			out(('%s: chooser on stack %s, pool %s, %d rows, picked %s; message %s'):format(L.name, tostring(open), tostring(pool), nrows, tostring(picked), tostring(SAF_UI.message)))
			check(L.name .. ': feat chooser opens on the level-up step', open and true or false)
			check(L.name .. ': a feat can be picked', picked ~= nil, SAF_UI.message)
			if L.accept then
				Infinity_PopMenu('SAF_FEATS')
				local ok, err = pcall(SAF_LevelUp.done)
				if not ok then out('done error ' .. tostring(err)) end
				L.step = 'finish'
			else
				local ok, err = pcall(SAF_LevelUp.cancelChooser)
				if not ok then out('cancel error ' .. tostring(err)) end
				L.step = 'check'
			end
			return
		end
		local r = lvOtherPanel()
		if r then out(L.name .. ': panel ' .. r .. ' done') end
	elseif L.step == 'finish' then
		local r = lvOtherPanel()
		if r then out(L.name .. ': panel ' .. r .. ' done') return end
		if profPanel() then
			if onStack('LEVELUP_PROFICIENCIES') then Infinity_PopMenu('LEVELUP_PROFICIENCIES') end
			pcall(SAF_LevelUp.done)
			return
		end
		L.step = 'check'
	elseif L.step == 'check' then
		local leveling = EngineGlobals.g_pBaldurChitin.m_pEngineCharacter.m_bIsLevelingUp ~= 0
		L.waits = (L.waits or 0) + 1
		local menus = {}
		for _, m in ipairs({ 'CHARACTER', 'LEVELUP_PROFICIENCIES', 'CHARGEN_PROFICIENCIES', 'CHARGEN_SKILLS', 'CHARGEN_HIGH_LEVEL_ABILITIES', 'CHARGEN_CHOOSE_SPELLS', 'SAF_FEATS', 'CHARGEN_MEMORIZE_MAGE' }) do if onStack(m) then menus[#menus + 1] = m end end
		out(('%s: wait %d leveling %s, chargen.levelingUp %s, menus %s, step %s, engine %s'):format(L.name, L.waits, tostring(leveling), tostring(chargen and chargen.levelingUp), table.concat(menus, ' '), tostring(pcall(cc, 'GetCurrentStep') and cc('GetCurrentStep')), engineName()))
		if leveling and L.waits < 4 then
			local r = lvOtherPanel()
			if r then out(L.name .. ': panel ' .. r .. ' done') end
			return
		end
		if MODE == 'hla' then toWorld() check('hla: level-up ended', not leveling) S.lvDone = true return end
		for i = (L.printFrom or 1), #S.prints do out('print: ' .. S.prints[i]) end
		toWorld()
		local after = ownedCount(P(0))
		out(('%s: leveling %s, feats owned %d -> %d, chooser on stack %s'):format(L.name, tostring(leveling), L.before, after, tostring(onStack('SAF_FEATS'))))
		check(L.name .. ': chooser closed, level-up ended', not leveling and not onStack('SAF_FEATS'))
		if L.accept then check(L.name .. ': accepted feat saved on the character', after == L.before + 1, after)
		else check(L.name .. ': cancelled feat not saved', after == L.before, after) end
		if MODE == 'epic' then
			check(L.name .. ': picked an Epic ability that uses the native HLA picker', S.pickedNative == true)
			local failed = false
			for i = (L.printFrom or 1), #S.prints do if S.prints[i]:find('EPIC selection error') or S.prints[i]:find('failed') then failed = true end end
			check(L.name .. ': no Epic selection error', not failed)
		end
		S.lvDone = true
	end
end
local function levelupBegin(name, accept, xp)
	S.lv = { name = name, accept = accept, step = 'start', t = 0, printFrom = #S.prints + 1 }
	S.lvDone = false
	if xp then
		apply(P(0), { effectID = 104, durationType = 1, effectAmount = xp })
		out(('%s: +%d XP to Player1 (%s)'):format(name, xp, sname(P(0))))
	end
end

local function finish()
	local f = io and io.open and io.open('IEX/missing_api.txt', 'r')
	if f then
		local t = f:read('*a') f:close()
		out('missing_api.txt:\n' .. t:sub(1, 3000))
	end
	if MODE == 'cleave' or MODE == 'combat' or MODE == 'hitchance' then  -- S&A's enemy feat modes ran without EEex API errors
		local bad
		for _, l in ipairs(S.prints) do if l:find('Enemy feat modes:', 1, true) then bad = l break end end
		check('S&A enemy feat modes: no Lua error (SAF_EnemyModes: EEex.CanAttackWithLeftHand / GetWeaponHitChance)', bad == nil, bad and bad:sub(1, 200))
	end
	out(('summary: %d pass, %d fail'):format(S.passes, S.fails))
	S.state = 'done'
	S.status('DONE ' .. S.passes .. ' pass ' .. S.fails .. ' fail')
end

local function onKey()
	if S.state == 'done' then return end
	if S.state == 'boot' then
		-- the feat system starts from the game's initialized listener: load the save only after it ran
		local ready = false
		for _, line in ipairs(S.prints) do if line:find('feat system loaded', 1, true) then ready = true end end
		if not ready and MODE ~= 'hla' then return end
		S.state = 'loadscreen'
		S.status('opening load screen - keys')
		startEngine:OnLoadGameButtonClick()
	elseif S.state == 'loadscreen' then
		for _, f in ipairs(gameSaves and gameSaves.files or {}) do
			local label = tostring(f.slotName or '') .. '|' .. tostring(f.fileName or '')
			local want = MODE == 'reload' and not label:find('SAFEATS', 1, true) or (MODE ~= 'reload' and label:find('SAFEATS', 1, true))
			if want then
				S.state = 'loading'
				S.status('loading - keys')
				loadScreen:LoadGame(f.fileName)
				return
			end
		end
		S.status('save not found')
	elseif S.state == 'loading' and inWorld() then
		S.state = 'world'
		S.worldTicks = 0
		S.status('world')  -- from here the per-frame menu SFP_TICK drives the phases (no more key presses)
		if not Infinity_IsMenuOnStack('SFP_TICK') then Infinity_PushMenu('SFP_TICK') end
	end
end

local function worldStep()
	if S.state == 'world' then
		S.worldTicks = S.worldTicks + 1
		local t = S.worldTicks
		if t == 3 then
			local ok, err = pcall(report)
			if not ok then out('report error: ' .. tostring(err)) end
			if MODE == 'boot' then finish() end
		elseif MODE == 'panel' then
			if t == 4 then local ok, err = pcall(panel) if not ok then out('panel error: ' .. tostring(err)) end
			elseif t >= 6 then finish() end
		elseif MODE == 'combat' then
			local dlg = onStack('WORLD_DIALOG')
			if dlg then out('dialog open: stepping') end
			local okT, gt = pcall(function() return EngineGlobals.g_pBaldurChitin.m_pObjectGame.m_worldTime.m_gameTime end)
			local top = {}
			for _, m in ipairs({ 'WORLD_ACTIONBAR', 'CHAPTER', 'WORLD_MESSAGES', 'SAF_FEATS', 'WORLD_DIALOG', 'START_MAIN', 'LOAD' }) do if onStack(m) then top[#top + 1] = m end end
			local okH, h2 = pcall(function() return P(1).m_baseStats.m_hitPoints end)
			local okI, inst = pcall(IEX_NativeHook_Installed, 'effectDice')
			out(('tick %d: game time %s, menus %s, engine world %s, P2 hp %s, effectDice installed %s, P1 action %s queue?'):format(t, tostring(gt), table.concat(top, ' '), tostring(e:GetActiveEngine() == worldScreen), tostring(h2), tostring(inst), tostring(P(0).m_curAction.m_actionID)))
			dismissDialog() unpause()
			if t == 4 then combatSetup()
			elseif t >= 5 and not S.orc then
				if not combatOrc() and t > 10 then
					local ok, list = pcall(EEex_Sprite_GetAllOfTypeStringInRange, P(0), '[ANYONE]', 1500)
					local names = {}
					for _, sp in ipairs(ok and type(list) == 'table' and list or {}) do names[#names + 1] = sname(sp) end
					local okP, paused = pcall(function() return worldScreen:CheckIfPaused() end)
					out(('near Player1: %s; paused %s; action %s'):format(table.concat(names, ', '), tostring(paused), tostring(P(0).m_curAction.m_actionID)))
					check('orc spawned', false) combatReport() finish()
				end
			elseif S.orc and not S.fightStart then S.fightStart = t combatAttack(t)
			elseif S.fightStart and (not S.phase2 or t < S.phase2 + 8) then combatAttack(t)
			elseif S.fightStart then combatReport() finish() end
		elseif MODE == 'cleave' then
			dismissDialog() unpause()
			if t == 4 then cleaveSetup()
			elseif t >= 5 and t < 40 and (S.alive == nil or S.alive > 0) then cleaveFight(t)
			elseif t >= 5 then cleaveReport() finish() end
		elseif MODE == 'hitchance' then
			dismissDialog() unpause()
			if t == 4 then hcSetup()
			elseif t >= 5 and t < 200 and not (S.hc and S.hc.finished) then hcTick(t)
			elseif t >= 5 then finish() end
		elseif MODE == 'hla' then
			if t == 4 then levelupBegin('hla', true, 3000000)
			elseif S.lv and not S.lvDone then
				local ok, err = pcall(levelupTick)
				if not ok then out('level-up error: ' .. tostring(err)) S.lvDone = true end
			elseif S.lvDone then
				local after = IEX_Sprite_GetSelectedHLAs(P(0))
				local t2 = {} for _, h in ipairs(after) do t2[#t2 + 1] = h.ability end
				out('after the level-up ended: ' .. #after .. ' [' .. table.concat(t2, ' ') .. ']')
				check('hla: list still holds the picks after the level-up', #after == (S.hlaPicked or -1), #after)
				finish()
			end
		elseif MODE == 'save' then
			if t == 4 then levelupBegin('save accept', true, 250000)
			elseif S.lv and not S.lvDone then
				local ok, err = pcall(levelupTick)
				if not ok then out('level-up error: ' .. tostring(err)) S.lvDone = true end
			elseif S.lvDone and not S.saveAt then
				S.saved = ownedList(P(0))
				out('owned before save: ' .. S.saved)
				queue('SaveGame(9)', P(0))
				S.saveAt = t
			elseif S.saveAt and t >= S.saveAt + 3 then finish() end
		elseif MODE == 'reload' then
			if t == 4 then
				local got = ownedList(P(0))
				out('owned after reload: ' .. got)
				check('reload: feats on the character after reload', got ~= '', got)
				check('reload: feat ledger version local kept (SAF_VERSION)', P(0):getLocalInt('SAF_VERSION') ~= 0, P(0):getLocalInt('SAF_VERSION'))
				finish()
			end
		elseif MODE == 'levelup' or MODE == 'epic' then
			if t == 4 then
				levelupBegin(MODE == 'epic' and 'epic cancel' or 'cancel', false, MODE == 'epic' and 3000000 or 250000)
			elseif S.lv and not S.lvDone then
				local ok, err = pcall(levelupTick)
				if not ok then out('level-up error: ' .. tostring(err)) S.lvDone = true end
			elseif S.lv and S.lvDone and not S.lv.accept then
				levelupBegin(MODE == 'epic' and 'epic accept' or 'accept', true)
			elseif S.lvDone then finish() end
		end
	end
end

function SFP_Tick()
	if S.state ~= 'world' then return false end
	local now = Infinity_GetClockTicks()
	if not S.lastStep or now - S.lastStep >= 3000 then
		S.lastStep = now
		local ok, err = pcall(worldStep)
		if not ok then out('world step error: ' .. tostring(err)) end
	end
	return false
end

pcall(EEex_Menu_AddMainFileLoadedListener, function() pcall(EEex_Menu_LoadFile, 'SFP') end)
pcall(EEex_Key_AddPressedListener, function(key)
	if key ~= EEex_Key_GetFromName('F12') then return end
	local ok, err = pcall(onKey)
	if not ok then out('key step error: ' .. tostring(err)) end
end)
pcall(EEex_Menu_AddMainFileLoadedListener, function() S.status('main file loaded - keys') end)
S.status('probe loaded')
