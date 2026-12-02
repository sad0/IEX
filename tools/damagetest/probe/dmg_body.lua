--[[
Damage listener / critical hit stats / item charges probe (tools/damagetest; docs/DAMAGE_LISTENER.md,
docs/CRITICAL_HITS.md, docs/ITEM_CHARGES.md). Our own code. Loads a save, then:
  damage  IEX_Sprite_AddDamageListener; opcode 12 effects applied with EEex_GameObject_ApplyEffect to a scriptless
          ORC01 (opcode 208: never dies; max HP raised): 10 crushing, 10 fire, fire resistance 50 then 100, no
          source, a poison (opcode 25) for 3 s, then Player1's weapon hits for 12 s.
  crit    Player1 (opcode 301 +20: every roll is a critical hit, 5 attacks per round, opcode 341 IXCRITS and opcode
          248 IXHITE: the probe counts landed critical hits and melee hits) attacks the orc for one phase per case:
          no stat / IEX_CRITICAL_HIT_IMMUNITY on the orc / + IEX_CRITICAL_HIT_BYPASS on Player1, then with a helmet
          (HELM01) on the orc: no stat / bypass.
  charge  IEX_Sprite_UseItemCharge on test wands (IXWAND 5 charges, IXCHG0-3 1 charge with "when drained" 0-3), a
          scroll stack (IXSCRL), bad input; IEX_Sprite_AddUseItemListener on UseItem actions, without and with cancel.
Output: IEX/damagetest_out.txt, status in IEX/damagetest_status.txt. Boot as tools/crittest (F11 from the runner).
Never saves.
--]]

DMG = DMG or {}
local S = DMG
S.SAVE = S.SAVE or 'DAMAGETEST'
S.lines = S.lines or {}
S.state = S.state or 'boot'
S.ticks = 0

local function writeFile(name, text)
	if IEX_WriteFile then return IEX_WriteFile(name, text) end
	return false
end
function S.status(s)
	if IEX_Log then pcall(IEX_Log, '[DMG] ' .. tostring(s)) end
	pcall(writeFile, 'damagetest_status.txt', tostring(s) .. '\n')
end
function S.flush() pcall(writeFile, 'damagetest_out.txt', table.concat(S.lines, '\n') .. '\n') end
local function out(s) S.lines[#S.lines + 1] = s pcall(IEX_Log, '[DMG] ' .. s) S.flush() end

local function P(i) return EEex_Sprite_GetInPortrait(i) end
local function queue(s, sprite) if sprite then pcall(EEex_Action_QueueResponseStringOnAIBase, s, sprite) end end
local function apply(sp, t)
	if t.sourceID == nil then t.sourceID = sp.m_id end
	t.sourceTarget = t.sourceTarget or sp.m_id
	local ok, err = pcall(EEex_GameObject_ApplyEffect, sp, t)
	if not ok then out('apply error ' .. tostring(err)) end
end
local function name(sp) local ok, n = pcall(IEX_SpriteName, sp) return ok and tostring(n) or '?' end
local function hp(sp) local ok, v = pcall(function() return sp.m_baseStats.m_hitPoints end) return ok and v or '?' end
local function unpause()
	pcall(function() if worldScreen:CheckIfPaused() then worldScreen:TogglePauseGame(true) end end)
end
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
local function inParty(sp)
	for i = 0, 5 do if P(i) and P(i).m_id == sp.m_id then return true end end
	return false
end
local function itemRes(item)
	if not item then return '-' end
	local ok, r = pcall(function() return item.pRes.resref:get():upper() end)
	if ok and r then return r end
	ok, r = pcall(function() return item.resref:get():upper() end)
	return ok and r or '?'
end
local function listenerInfo()
	if not IEX_DamageListenerInfo then return 'IEX_DamageListenerInfo missing' end
	local i = IEX_DamageListenerInfo()
	return ('ready=%s hooked=%s listening=%s calls=%s dispatched=%s refused=%s'):format(tostring(i.ready),
		tostring(i.hooked), tostring(i.listening), tostring(i.calls), tostring(i.dispatched), tostring(i.refused))
end

-- Lua targets of the test resources (opcode 402)
DMG_HITS, DMG_CRITS = DMG_HITS or 0, DMG_CRITS or 0
function IXHITF(effect, sprite) DMG_HITS = DMG_HITS + 1 end
function IXCRITF(effect, sprite) DMG_CRITS = DMG_CRITS + 1 end

-- ===== damage listener =====

S.calls = S.calls or {}      -- every listener call: { text, sourceID, targetID, hpLost, damage, type }
S.verbose = true             -- write each call while the explicit cases run
local function onDamage(c)
	local rec = {
		text = ('target=%s(%s) source=%s(%s) damage=%s damageType=0x%x mode=%s hpBefore=%s hpAfter=%s hpLost=%s effectSource=%s'):format(
			c.target and name(c.target) or 'nil', tostring(c.targetID), c.source and name(c.source) or 'nil',
			tostring(c.sourceID), tostring(c.damage), tonumber(c.damageType) or -1, tostring(c.mode), tostring(c.hpBefore),
			tostring(c.hpAfter), tostring(c.hpLost), tostring(c.effect and c.effect.m_sourceRes and c.effect.m_sourceRes:get() or '?')),
		sourceID = c.sourceID, targetID = c.targetID, hpLost = c.hpLost, damage = c.damage, type = c.damageType,
	}
	S.calls[#S.calls + 1] = rec
	if S.verbose then out('  listener: ' .. rec.text) end
end

local function info()
	local feats = {}
	for k, v in pairs(IEX_Features or {}) do
		if k == 'critStats' or k == 'damageListener' then feats[#feats + 1] = k .. '=' .. tostring(v) end
	end
	table.sort(feats)
	out('features: ' .. table.concat(feats, ' '))
	out('damage listener before registering: ' .. listenerInfo())
	for i = 0, 5 do
		local sp = P(i)
		if sp then
			local sel = sp.m_equipment.m_selectedWeapon
			out(('party %d %s id=%d hp=%s weapon slot %s = %s'):format(i, name(sp), sp.m_id, tostring(hp(sp)),
				tostring(sel), itemRes(sp.m_equipment.m_items:get(sel))))
		end
	end
end

local function register()
	if not IEX_Sprite_AddDamageListener then out('IEX_Sprite_AddDamageListener missing') return end
	IEX_Sprite_AddDamageListener(onDamage)
	out('listener registered; available=' .. tostring(IEX_DamageListenerAvailable and IEX_DamageListenerAvailable())
		.. '; ' .. listenerInfo())
end

local function findOrc()
	local ok, list = pcall(EEex_Sprite_GetAllOfTypeStringInRange, P(0), '[ANYONE]', 1500)
	for _, sp in ipairs(ok and type(list) == 'table' and list or {}) do
		if not inParty(sp) and name(sp) == 'Orc' then return sp end
	end
end
local function setup()
	unpause()
	for i = 0, 5 do
		if P(i) then apply(P(i), { effectID = 208, effectAmount = 1, durationType = 0, duration = 3000 }) end
	end
	apply(P(0), { effectID = 248, dwFlags = 0, durationType = 0, duration = 3000, res = 'IXHITE' })
	queue('CreateCreatureObject("ORC01",Myself,0,0,0)', P(0))
end
local function prepareOrc()
	if S.orc then return end
	local orc = findOrc()
	if not orc then S.orcTries = (S.orcTries or 0) + 1 return end
	S.orc = orc
	for level = 0, 7 do
		if level ~= 3 then pcall(IEX_SetScriptLevelResRef, orc, level, '') end
	end
	apply(orc, { effectID = 208, effectAmount = 1, durationType = 0, duration = 3000 })
	apply(orc, { effectID = 72, effectAmount = 128, dwFlags = 0, durationType = 0, duration = 3000 })  -- EA NEUTRAL
	apply(orc, { effectID = 18, effectAmount = 300, dwFlags = 0, durationType = 0, duration = 3000 })  -- max HP +300
	queue('ClearActions(Myself)', orc)  -- it was hostile: stop its attack
	queue('ClearActions(Myself)', P(0))
	out(('orc %d ready after %d tries, hp %s'):format(orc.m_id, S.orcTries or 0, tostring(hp(orc))))
end
local function heal()
	if S.orc then apply(S.orc, { effectID = 17, effectAmount = 300, dwFlags = 0, durationType = 1 }) end
end

-- one explicit case: effects applied now, the listener calls read 1 s later (caseEnd)
local function caseStart(label, fn)
	S.case = { label = label, first = #S.calls + 1, hp = hp(S.orc) }
	out(('case %s (orc hp %s)'):format(label, tostring(S.case.hp)))
	local ok, err = pcall(fn)
	if not ok then out('  error ' .. tostring(err)) end
end
local function caseEnd()
	local c = S.case
	if not c then return end
	out(('  -> %d listener call(s); orc hp %s -> %s; %s'):format(#S.calls - c.first + 1, tostring(c.hp),
		tostring(hp(S.orc)), listenerInfo()))
	S.case = nil
end
local function damage(amount, dtype, src)
	apply(S.orc, { effectID = 12, effectAmount = amount, dwFlags = dtype, durationType = 1,
		sourceID = src or P(0).m_id, sourceTarget = S.orc.m_id })
end
local FIRE = 0x80000
local CASES = {
	{ '1: opcode 12, 10 crushing, source Player1', function() damage(10, 0) end },
	{ '2: opcode 12, 10 fire, no resistance', function() damage(10, FIRE) end },
	{ '3: fire resistance set to 50 (opcode 30)', function()
		apply(S.orc, { effectID = 30, effectAmount = 50, dwFlags = 1, durationType = 0, duration = 300 }) end },
	{ '4: opcode 12, 10 fire, resistance 50', function() damage(10, FIRE) end },
	{ '5: fire resistance +50 (100)', function()
		apply(S.orc, { effectID = 30, effectAmount = 50, dwFlags = 0, durationType = 0, duration = 300 }) end },
	{ '6: opcode 12, 10 fire, resistance 100', function() damage(10, FIRE) end },
	{ '7: opcode 12, 10 crushing, no source (-1)', function() damage(10, 0, -1) end },
	{ '8: opcode 12 mode 3 (lose 10 %)', function()
		apply(S.orc, { effectID = 12, effectAmount = 10, dwFlags = 3, durationType = 1, sourceID = P(0).m_id }) end },
	{ '9: opcode 25 poison 1 hp/s for 3 s (not opcode 12: informational)', function()
		apply(S.orc, { effectID = 25, effectAmount = 1, dwFlags = 2, durationType = 0, duration = 3 }) end },
}

-- weapon / crit fight phases
local function keepAttacking()
	if not S.fight or not S.orc then return end
	local p1 = P(0)
	S.attackQueued = (S.attackQueued or 0) + ((p1 and p1.m_curAction.m_actionID ~= 3) and 1 or 0)
	if p1 and p1.m_curAction.m_actionID ~= 3 then
		EEex_LuaObject = S.orc
		queue('Attack(EEex_LuaObject)', p1)
	end
end
local function stopFight()
	S.fight = false
	queue('ClearActions(Myself)', P(0))
end
local function callsSince(first, filter)
	local n, lost, dmg, types, sample = 0, 0, 0, {}, nil
	for i = first, #S.calls do
		local r = S.calls[i]
		if not filter or filter(r) then
			n = n + 1
			lost = lost + (tonumber(r.hpLost) or 0)
			dmg = dmg + (tonumber(r.damage) or 0)
			types[('0x%x'):format(tonumber(r.type) or -1)] = true
			sample = sample or r.text
		end
	end
	local t = {}
	for k in pairs(types) do t[#t + 1] = k end
	table.sort(t)
	return n, lost, dmg, table.concat(t, ','), sample
end
local function weaponStart()
	S.verbose = false
	heal()
	S.weapon = { first = #S.calls + 1, hits = DMG_HITS }
	S.fight = true
	out('weapon phase: Player1 attacks the orc for 12 s')
end
local function weaponEnd()
	stopFight()
	local p1 = P(0).m_id
	local n, lost, dmg, types, sample = callsSince(S.weapon.first, function(r) return r.sourceID == p1 and r.targetID == S.orc.m_id end)
	out(('weapon phase: melee hits (op248) %d; listener calls from Player1 on the orc %d, damage sum %d, hpLost sum %d, types %s'):format(
		DMG_HITS - S.weapon.hits, n, dmg, lost, types))
	out('  sample: ' .. tostring(sample))
	local p1s = P(0)
	out(('  Player1 action %s, Attack re-queued %d times, positions p1 %s,%s orc %s,%s'):format(
		tostring(p1s.m_curAction.m_actionID), S.attackQueued or 0, tostring(p1s.m_pos.x), tostring(p1s.m_pos.y),
		tostring(S.orc.m_pos.x), tostring(S.orc.m_pos.y)))
	out('  ' .. listenerInfo())
end

-- crit
local PHASE_LEN = 20
S.IMMUNE, S.BYPASS = 203, 204   -- written by make_res.py (the first free ids from 203)
local function stat(sp, id, v)
	apply(sp, { effectID = 401, effectAmount = v, dwFlags = 1, special = id, durationType = 0, duration = PHASE_LEN + 2 })  -- set 1 s before the phase, gone 1 s after it
end
local function ensureHelmet()
	if not S.orc then return end
	local items = S.orc.m_equipment.m_items
	if itemRes(items:get(6)) == 'HELM01' then return end
	local has = false
	for slot = 0, 38 do if itemRes(items:get(slot)) == 'HELM01' then has = true end end
	S.helmetTries = (S.helmetTries or 0) + 1
	queue('ClearActions(Myself)', S.orc)
	if not has then queue('CreateItem("HELM01",0,0,0)', S.orc) end
	queue('XEquipItem("HELM01",Myself,6,' .. (S.helmetTries % 2 == 1 and 1 or 0) .. ')', S.orc)
end
local function helmetLine()
	out(('orc helmet slot: %s (%d equip tries)'):format(itemRes(S.orc.m_equipment.m_items:get(6)), S.helmetTries or 0))
end
local function setupCrit()
	local p1 = P(0)
	apply(p1, { effectID = 301, effectAmount = 20, dwFlags = 0, durationType = 0, duration = 3000 })  -- +20 critical
	apply(p1, { effectID = 1, effectAmount = 5, dwFlags = 1, durationType = 0, duration = 3000 })      -- 5 attacks / round
	apply(p1, { effectID = 341, dwFlags = 0, durationType = 0, duration = 3000, res = 'IXCRITS' })
	out(('crit setup: stat ids immunity %d bypass %d (STATS.IDS from make_res.py)'):format(S.IMMUNE, S.BYPASS))
end
local PHASES = {
	{ 'no helmet, no stat', function() end, expect = 'crits > 0' },
	{ 'no helmet, IMMUNITY on target', function() stat(S.orc, S.IMMUNE, 1) end, expect = 'crits 0' },
	{ 'no helmet, IMMUNITY on target + BYPASS on attacker', function() stat(S.orc, S.IMMUNE, 1) stat(P(0), S.BYPASS, 1) end,
		expect = 'crits > 0' },
	{ 'helmet, no stat', function() end, helmet = true, expect = 'crits 0 (vanilla helmet)' },
	{ 'helmet, BYPASS on attacker', function() stat(P(0), S.BYPASS, 1) end, helmet = true, expect = 'crits > 0' },
}
local function phasePrep(i)
	heal()
	pcall(PHASES[i][2])
end
local function phaseStart(i)
	S.phase = { i = i, hits = DMG_HITS, crits = DMG_CRITS, first = #S.calls + 1 }
	S.fight = true
	out(('phase %d start: %s (expect %s)'):format(i, PHASES[i][1], PHASES[i].expect))
	if PHASES[i].helmet and itemRes(S.orc.m_equipment.m_items:get(6)) ~= 'HELM01' then
		out(('phase %d INVALID: the orc wears no helmet (equip failed), its result says nothing'):format(i))
	end
end
local function phaseEnd(i)
	stopFight()
	local a = S.phase
	local p1 = P(0).m_id
	local n, lost = callsSince(a.first, function(r) return r.sourceID == p1 and r.targetID == S.orc.m_id end)
	out(('phase %d [%s]: melee hits %d, critical hits landed (op341) %d; listener calls %d, hpLost sum %d'):format(
		i, PHASES[i][1], DMG_HITS - a.hits, DMG_CRITS - a.crits, n, lost))
	S.phase = nil
end

-- ===== cumulative caster level (opcode 191, docs/CASTER_LEVEL.md) =====

local function casterInfo()
	if not IEX_CasterLevel then return 'IEX_CasterLevel missing' end
	local c = IEX_CasterLevel()
	return ('installed=%s why=%s feature=%s'):format(tostring(c.installed), tostring(c.why),
		tostring(IEX_Features and IEX_Features.cumulativeCasterLevel))
end
local function casterApply()
	out('caster level before: ' .. casterInfo() .. '; Player1 CASTINGLEVELBONUSMAGE (79) = '
		.. tostring(EEex_Sprite_GetStat(P(0), 79)))
	for _ = 1, 2 do
		apply(P(0), { effectID = 191, effectAmount = 1, dwFlags = 0, durationType = 0, duration = 30 })
	end
	out('caster level: two opcode 191 +1 (parameter 2 = 0) applied to Player1')
end
local function casterRead()
	out('caster level after: ' .. casterInfo() .. '; Player1 CASTINGLEVELBONUSMAGE (79) = '
		.. tostring(EEex_Sprite_GetStat(P(0), 79)) .. ' (2 = cumulative, 1 = vanilla)')
end

-- ===== charges =====

local function findSlot(sp, res)
	for slot = 0, 38 do
		local item = sp.m_equipment.m_items:get(slot)
		if item and itemRes(item) == res then return slot, item end
	end
end
local function counts(item)
	if not item then return 'none' end
	return ('%d/%d/%d'):format(item.m_useCount1, item.m_useCount2, item.m_useCount3)
end
local ITEMS = { 'IXWAND', 'IXCHG0', 'IXCHG1', 'IXCHG2', 'IXCHG3', 'IXSCRL', 'MISC01' }
local function giveItems()
	local p1 = P(0)
	queue('CreateItem("IXWAND",5,0,0)', p1)
	for r = 0, 3 do queue('CreateItem("IXCHG' .. r .. '",1,0,0)', p1) end
	queue('CreateItem("IXSCRL",3,0,0)', p1)
	S.useCalls = {}
	if not IEX_Sprite_AddUseItemListener then out('IEX_Sprite_AddUseItemListener missing') return end
	IEX_Sprite_AddUseItemListener(function(sprite, info, action)
		S.useCalls[#S.useCalls + 1] = ('%s resref=%s slot=%s ability=%s action=%s(%s) cancel=%s'):format(name(sprite),
			tostring(info.resref), tostring(info.slot), tostring(info.ability), tostring(info.actionName),
			tostring(info.actionId), tostring(S.cancel == true))
		return S.cancel == true
	end)
end
local function inventoryLine(tag)
	local p1, parts = P(0), {}
	for _, r in ipairs(ITEMS) do
		local slot, item = findSlot(p1, r)
		parts[#parts + 1] = ('%s slot %s counts %s'):format(r, tostring(slot), counts(item))
	end
	out(tag .. ': ' .. table.concat(parts, '; '))
end
local function useCharge(res, ability)
	local slot = findSlot(P(0), res)
	local before = slot and counts(P(0).m_equipment.m_items:get(slot)) or 'none'
	local ok, r, why = pcall(IEX_Sprite_UseItemCharge, P(0), slot or -1, ability or 0)
	local now = slot and P(0).m_equipment.m_items:get(slot)
	out(('UseItemCharge %s (slot %s): ok=%s -> %s, %s; counts %s -> %s; slot now holds %s'):format(res, tostring(slot),
		tostring(ok), tostring(r), tostring(why), before, slot and counts(now) or 'none', itemRes(now)))
end
local function badInput()
	local weaponSlot = P(0).m_equipment.m_selectedWeapon
	local cases = {
		{ 'nil sprite', function() return IEX_Sprite_UseItemCharge(nil, 18, 0) end },
		{ 'slot 99', function() return IEX_Sprite_UseItemCharge(P(0), 99, 0) end },
		{ 'empty slot 38', function() return IEX_Sprite_UseItemCharge(P(0), 38, 0) end },
		{ 'weapon (no charges) slot ' .. tostring(weaponSlot), function() return IEX_Sprite_UseItemCharge(P(0), weaponSlot, 0) end },
		{ 'string slot', function() return IEX_Sprite_UseItemCharge(P(0), 'x', 0) end },
	}
	for _, c in ipairs(cases) do
		local ok, r, why = pcall(c[2])
		out(('bad input %s: ok=%s result=%s reason=%s'):format(c[1], tostring(ok), tostring(r), tostring(why)))
	end
end
local function useWand(tag)
	EEex_LuaObject = S.orc
	S.useBefore = counts(select(2, findSlot(P(0), 'IXWAND')))
	S.nUse = #S.useCalls
	queue('UseItem("IXWAND",EEex_LuaObject)', P(0))
	out(tag .. ': UseItem("IXWAND", orc) queued, wand counts ' .. S.useBefore)
end
local function useRead(tag)
	local calls = {}
	for i = S.nUse + 1, #S.useCalls do calls[#calls + 1] = S.useCalls[i] end
	out(('%s: wand counts %s -> %s; Player1 action now %s; listener calls: %s'):format(tag, S.useBefore,
		counts(select(2, findSlot(P(0), 'IXWAND'))), tostring(P(0).m_curAction.m_actionID),
		#calls > 0 and table.concat(calls, ' | ') or 'none'))
end

-- ===== steps =====

local function finish()
	local n = #S.calls
	out(('end: %d damage listener calls in all; %s'):format(n, listenerInfo()))
	S.flush()
	S.status('DONE ' .. #S.lines)
end
local STEPS
local function makeSteps()
	STEPS = { { 1, function() info() register() setup() casterApply() end }, { 3, casterRead } }
	for k = 2, 14 do STEPS[#STEPS + 1] = { k, prepareOrc } end
	STEPS[#STEPS + 1] = { 15, heal }
	local t = 17
	for _, c in ipairs(CASES) do
		local label, fn = c[1], c[2]
		STEPS[#STEPS + 1] = { t, function() caseStart(label, fn) end }
		STEPS[#STEPS + 1] = { t + (label:find('poison') and 4.5 or 1.5), caseEnd }
		t = t + (label:find('poison') and 5 or 2)
	end
	STEPS[#STEPS + 1] = { t, weaponStart }
	STEPS[#STEPS + 1] = { t + 12, weaponEnd }
	t = t + 14
	STEPS[#STEPS + 1] = { t, setupCrit }
	t = t + 1
	for i, ph in ipairs(PHASES) do
		if ph.helmet and not S.helmetPlanned then
			S.helmetPlanned = true
			for k = 0, 20, 2 do STEPS[#STEPS + 1] = { t + k, ensureHelmet } end
			STEPS[#STEPS + 1] = { t + 22, helmetLine }
			t = t + 24
		end
		local idx = i
		STEPS[#STEPS + 1] = { t, function() phasePrep(idx) end }
		STEPS[#STEPS + 1] = { t + 1, function() phaseStart(idx) end }
		STEPS[#STEPS + 1] = { t + 1 + PHASE_LEN, function() phaseEnd(idx) end }
		t = t + PHASE_LEN + 3
	end
	-- charges
	STEPS[#STEPS + 1] = { t, giveItems }
	STEPS[#STEPS + 1] = { t + 3, function() inventoryLine('items given') end }
	STEPS[#STEPS + 1] = { t + 4, function()
		useCharge('IXWAND') useCharge('IXSCRL')
		for r = 0, 3 do useCharge('IXCHG' .. r) end
		useCharge('IXCHG0')  -- now empty
	end }
	STEPS[#STEPS + 1] = { t + 5, function() inventoryLine('after UseItemCharge') badInput() end }
	STEPS[#STEPS + 1] = { t + 6, function() heal() S.cancel = false useWand('use 1 (listener returns false)') end }
	STEPS[#STEPS + 1] = { t + 14, function() useRead('use 1 after 8 s') end }
	STEPS[#STEPS + 1] = { t + 15, function() S.cancel = true useWand('use 2 (listener returns true: cancel)') end }
	STEPS[#STEPS + 1] = { t + 23, function() useRead('use 2 after 8 s') S.cancel = false inventoryLine('final') end }
	STEPS[#STEPS + 1] = { t + 24, finish }
end

local function tickWorld()
	S.ticks = S.ticks + 1
	local tk = Infinity_GetClockTicks()
	S.t0 = S.t0 or tk
	local elapsed = (tk - S.t0) / 1000
	S.done = S.done or {}
	if not STEPS then makeSteps() end
	if S.ticks % 30 == 0 then dismissDialog() unpause() end
	if S.ticks % 20 == 0 then pcall(keepAttacking) end
	for i, st in ipairs(STEPS) do
		if not S.done[i] and elapsed >= st[1] then
			S.done[i] = true
			local ok, err = pcall(st[2])
			if not ok then out('step ' .. st[1] .. ' error: ' .. tostring(err)) end
		end
	end
end

function DMG_Tick()
	if S.state == 'world' then
		local ok, err = pcall(tickWorld)
		if not ok then S.status('tick error ' .. tostring(err)) end
	end
	return false
end

-- Boot (as tools/crittest) ---------------------------------------------------------------------------------

local function tickStart()
	if S.state ~= 'boot' then return end
	S.startFrames = (S.startFrames or 0) + 1
	if S.startFrames == 30 then S.status('start screen ready') end
end
local function tickLoad()
	if S.state ~= 'loadscreen' then return end
	S.loadFrames = (S.loadFrames or 0) + 1
	if S.loadFrames == 10 then S.status('load screen ready') end
end
local function keyStart()
	local late = S.mainAt and Infinity_GetClockTicks() - S.mainAt > 5000
	if S.state ~= 'boot' or ((S.startFrames or 0) < 30 and not late) then return end
	S.state = 'loadscreen'
	S.loadAt = Infinity_GetClockTicks()
	S.status('opening load screen')
	pcall(function() startEngine:OnLoadGameButtonClick() end)
end
local function keyLoad()
	local late = S.loadAt and Infinity_GetClockTicks() - S.loadAt > 3000
	if S.state ~= 'loadscreen' or ((S.loadFrames or 0) < 10 and not late) then return end
	for _, f in ipairs(gameSaves and gameSaves.files or {}) do
		local label = tostring(f.slotName or '') .. '|' .. tostring(f.fileName or '')
		if label:find(S.SAVE, 1, true) then
			S.state = 'loading'
			S.status('loading ' .. tostring(f.fileName))
			local ok, err = pcall(function() loadScreen:LoadGame(f.fileName) end)
			if not ok then S.status('load error ' .. tostring(err)) end
			return
		end
	end
	S.state = 'failed'
	S.status('save not found')
end
local function enterWorld(via)
	if S.state ~= 'loading' then return end
	S.state = 'world'
	S.status('world (' .. via .. ')')
	if not Infinity_IsMenuOnStack('DMG_TICK') then Infinity_PushMenu('DMG_TICK') end
end

pcall(EEex_Key_AddPressedListener, function(key)
	pcall(function()
		if key ~= EEex_Key_GetFromName('F11') then return end
		if S.state == 'boot' then keyStart()
		elseif S.state == 'loadscreen' then keyLoad()
		elseif S.state == 'loading' and EEex_Area_GetVisible() ~= nil then enterWorld('key') end
	end)
end)

local function wrapGlobal(gname, tick)
	local orig = _G[gname]
	if type(orig) ~= 'function' or S['g_' .. gname] then return end
	S['g_' .. gname] = true
	_G[gname] = function(...) pcall(tick) return orig(...) end
end

pcall(EEex_Menu_AddMainFileLoadedListener, function() pcall(function()
	pcall(EEex_Menu_LoadFile, 'DMG')
	wrapGlobal('getTitle', tickStart)
	wrapGlobal('getLoadMenuTitle', tickLoad)
	S.mainAt = Infinity_GetClockTicks()
	S.status('main file loaded')
end) end)

pcall(EEex_GameState_AddInitializedListener, function() pcall(enterWorld, 'initialized') end)

S.status('probe loaded')
