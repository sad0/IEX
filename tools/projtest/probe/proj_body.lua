--[[
Projectile mutator probe (tools/projtest; docs/PROJECTILE_MUTATORS.md). Our own code. Loads a save, then:
  global  EEex_Projectile_RegisterGlobalMutator('PROJTEST_G'): counts typeMutator / projectileMutator /
          effectMutator calls per decodeSource / addEffectSource, records the projectile class (IEX_ProjectileClass,
          EEex_Projectile_GetType, IsOfType).
  cast    the caster (PROJ_CASTER: a party slot, default the first one with memorized wizard spells of level 4+,
          else Player1) ReallyForceSpellRES SPWI112 (Magic Missile) at a scriptless immortal ORC01.
  op408   an opcode 408 effect (resource PJT408, 8 characters at most) on the caster: its typeMutator turns Magic Missile into
          another projectile (PROJ_NEWTYPE, PROJECTL.IDS + 1); the cast is checked to use the new projectile.
  ranged  the caster shoots the orc with a shortbow (optional: needs the bow equipped by the game).
  olvyn   OlvynSpells component 1100 (if installed): the caster casts Maximize (MEMM002), then Magic Missile; then
          Empower (MEMM006), then Magic Missile. Damage seen by IEX_Sprite_AddDamageListener; Olvyn's state tables.
Output: IEX/projtest_out.txt, status in IEX/projtest_status.txt. Boot: F11 from the runner (as tools/damagetest).
Never saves.
--]]

PJT = PJT or {}
local S = PJT
S.SAVE = S.SAVE or 'PROJTEST'
S.lines = S.lines or {}
S.state = S.state or 'boot'
S.ticks = 0

local function writeFile(name, text)
	if IEX_WriteFile then return IEX_WriteFile(name, text) end
	return false
end
function S.status(s)
	if IEX_Log then pcall(IEX_Log, '[PJT] ' .. tostring(s)) end
	pcall(writeFile, 'projtest_status.txt', tostring(s) .. '\n')
end
function S.flush() pcall(writeFile, 'projtest_out.txt', table.concat(S.lines, '\n') .. '\n') end
local function out(s) S.lines[#S.lines + 1] = s pcall(IEX_Log, '[PJT] ' .. s) S.flush() end

local function P(i) return EEex_Sprite_GetInPortrait(i) end
local function queue(s, sprite) if sprite then pcall(EEex_Action_QueueResponseStringOnAIBase, s, sprite) end end
local function instant(s, sprite)
	if sprite then pcall(EEex_Action_ExecuteResponseStringOnAIBaseInstantly, s, sprite) end
end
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
local function fmt(t)
	local keys = {}
	for k in pairs(t) do keys[#keys + 1] = k end
	table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
	local parts = {}
	for _, k in ipairs(keys) do parts[#parts + 1] = tostring(k) .. '=' .. tostring(t[k]) end
	return table.concat(parts, ' ')
end
local function info()
	if not IEX_ProjectileMutatorInfo then return 'IEX_ProjectileMutatorInfo missing' end
	local ok, i = pcall(IEX_ProjectileMutatorInfo)
	if not ok or type(i) ~= 'table' then return 'IEX_ProjectileMutatorInfo error ' .. tostring(i) end
	local flat = {}
	for k, v in pairs(i) do if type(v) ~= 'table' then flat[k] = v end end
	return fmt(flat)
end
local function typeName(t)
	for k, v in pairs(EEex_Projectile_Type or {}) do if v == t then return k end end
	return tostring(t)
end

-- ===== mutators =====

S.rec = S.rec or {}   -- current recording: list of { kind, source, ... }
local function record(r) if S.recording then S.rec[#S.rec + 1] = r end end
local function projInfo(p)
	local cls = IEX_ProjectileClass and IEX_ProjectileClass(p) or '?'
	local ok, t = pcall(EEex_Projectile_GetType, p)
	local okb, isBAM = pcall(EEex_Projectile_IsOfType, p, EEex_Projectile_Type and EEex_Projectile_Type.CProjectileBAM)
	local okm, method = pcall(function() return p:getType() end)
	local ptype = '?'
	pcall(function() ptype = p.m_projectileType end)
	return ('class=%s getType=%s isBAM=%s method=%s m_projectileType=%s'):format(tostring(cls),
		ok and typeName(t) or ('err ' .. tostring(t)), okb and tostring(isBAM) or ('err ' .. tostring(isBAM)),
		okm and typeName(method) or 'err', tostring(ptype))
end

PROJTEST_G = {
	typeMutator = function(c)
		record({ 'type', c.decodeSource, ('type src=%s projectileType=%s sprite=%s effect=%s'):format(
			tostring(c.decodeSource), tostring(c.projectileType), c.originatingSprite and name(c.originatingSprite) or 'nil',
			tostring(c.originatingEffect)), c.projectileType })
	end,
	projectileMutator = function(c)
		record({ 'proj', c.decodeSource, ('proj src=%s sprite=%s %s'):format(tostring(c.decodeSource),
			c.originatingSprite and name(c.originatingSprite) or 'nil', projInfo(c.projectile)) })
	end,
	effectMutator = function(c)
		local op, res = '?', '?'
		pcall(function() op = c.effect.m_effectId res = c.effect.m_sourceRes:get() end)
		record({ 'eff', c.addEffectSource, ('eff addSrc=%s opcode=%s parent=%s sprite=%s %s'):format(
			tostring(c.addEffectSource), tostring(op), tostring(res),
			c.originatingSprite and name(c.originatingSprite) or 'nil', projInfo(c.projectile)) })
	end,
}

S.newType = tonumber(S.NEWTYPE) or 3   -- PROJECTL.IDS 2 (Arrow) + 1
PJT408 = {
	typeMutator = function(c)
		S.t408 = S.t408 or {}
		S.t408[#S.t408 + 1] = ('408 type src=%s projectileType=%s effect=%s'):format(tostring(c.decodeSource),
			tostring(c.projectileType), c.originatingEffect and tostring(c.originatingEffect.m_effectId) or 'nil')
		if S.replaceFrom and c.projectileType == S.replaceFrom then return S.newType end
	end,
	projectileMutator = function(c)
		S.t408 = S.t408 or {}
		S.t408[#S.t408 + 1] = ('408 proj src=%s %s'):format(tostring(c.decodeSource), projInfo(c.projectile))
	end,
}

-- ===== damage =====

S.dmg = S.dmg or {}
local function onDamage(c)
	if S.recording then
		S.dmg[#S.dmg + 1] = ('%s->%s %s (type 0x%x, parent %s)'):format(tostring(c.sourceID), tostring(c.targetID),
			tostring(c.damage), tonumber(c.damageType) or -1,
			tostring(c.effect and c.effect.m_sourceRes and c.effect.m_sourceRes:get() or '?'))
	end
end

-- ===== orc target =====

local function findOrc()
	local ok, list = pcall(EEex_Sprite_GetAllOfTypeStringInRange, P(0), '[ANYONE]', 1500)
	for _, sp in ipairs(ok and type(list) == 'table' and list or {}) do
		if not inParty(sp) and name(sp) == 'Orc' then return sp end
	end
end
local function prepareOrc()
	if S.orc then return end
	local orc = findOrc()
	if not orc then S.orcTries = (S.orcTries or 0) + 1 return end
	S.orc = orc
	for level = 0, 7 do pcall(IEX_SetScriptLevelResRef, orc, level, '') end
	apply(orc, { effectID = 208, effectAmount = 1, durationType = 0, duration = 3000 })
	apply(orc, { effectID = 18, effectAmount = 300, dwFlags = 0, durationType = 0, duration = 3000 })
	apply(orc, { effectID = 166, effectAmount = -100, dwFlags = 0, durationType = 0, duration = 3000 })  -- MR -100
	apply(orc, { effectID = 72, effectAmount = 128, dwFlags = 0, durationType = 0, duration = 3000 })  -- EA NEUTRAL
	instant('ClearActions(Myself)', orc)
	for i = 0, 5 do if P(i) then instant('ClearActions(Myself)', P(i)) end end
	out(('orc %d ready after %d tries, hp %s'):format(orc.m_id, S.orcTries or 0, tostring(hp(orc))))
end
local function heal()
	if S.orc then apply(S.orc, { effectID = 17, effectAmount = 300, dwFlags = 0, durationType = 1 }) end
end

-- ===== caster =====

local function maxMageLevel(sp)
	local best = 0
	pcall(function()
		for lvl = 1, 9 do
			local n = 0
			pcall(function()
				local list = sp.m_memorizedSpellsMage:get(lvl - 1)
				IEX_IterateList(list, function() n = n + 1 end)
			end)
			if n > 0 then best = lvl end
		end
	end)
	return best
end
local function party()
	for i = 0, 5 do
		local sp = P(i)
		if sp then
			local cls, lvl = '?', '?'
			pcall(function() cls = sp.m_derivedStats.m_nClass or sp.m_baseStats.m_class end)
			pcall(function() lvl = sp.m_derivedStats.m_nLevel1 or sp.m_baseStats.m_level1 end)
			out(('party %d %s id=%d class=%s level=%s hp=%s memorized mage levels up to %d'):format(i, name(sp), sp.m_id,
				tostring(cls), tostring(lvl), tostring(hp(sp)), maxMageLevel(sp)))
		end
	end
end
local function pickCaster()
	if S.CASTER then return P(tonumber(S.CASTER)) end
	for i = 0, 5 do if P(i) and maxMageLevel(P(i)) >= 4 then return P(i) end end
	return P(0)
end

-- ===== recordings =====

local function startRec(label)
	S.rec, S.dmg, S.t408 = {}, {}, {}
	S.recording = label
	S.recInfo = info()
	out('--- ' .. label)
	out('  counters before: ' .. S.recInfo)
end
local function endRec()
	local label = S.recording
	S.recording = nil
	local bySrc = {}
	for _, r in ipairs(S.rec) do
		local k = r[1] .. ':' .. tostring(r[2])
		bySrc[k] = (bySrc[k] or 0) + 1
	end
	out('  global mutator calls by kind:source: ' .. fmt(bySrc))
	local shown = {}
	for _, r in ipairs(S.rec) do
		if not shown[r[3]] then shown[r[3]] = true out('    ' .. r[3]) end
	end
	for _, l in ipairs(S.t408 or {}) do out('    ' .. l) end
	out('  damage: ' .. (#S.dmg > 0 and table.concat(S.dmg, ' | ') or 'none'))
	out('  counters after: ' .. info())
	return bySrc
end
local function cast(res, target)
	local c = S.caster
	local function act() local ok, v = pcall(function() return c.m_curAction.m_actionID end) return ok and tostring(v) or '?' end
	local before = act()
	if target then
		EEex_LuaObject = target
		queue(('ReallyForceSpellRES("%s",EEex_LuaObject)'):format(res), c)
	else
		queue(('ReallyForceSpellRES("%s",Myself)'):format(res), c)
	end
	local function queued() local ok, v = pcall(function() return c.m_queuedActions.m_nCount end) return ok and tostring(v) or '?' end
	local function paused() local ok, v = pcall(function() return worldScreen:CheckIfPaused() end) return ok and tostring(v) or '?' end
	out(('  queued %s on %s (action before %s, after queue %s, queue %s, paused %s)'):format(res, name(c), before, act(),
		queued(), paused()))
	S.later = function()
		out(('  1 s later: action %s, queue %s, paused %s'):format(act(), queued(), paused()))
	end
end
local function mmType()
	for _, r in ipairs(S.rec) do
		if r[1] == 'type' and (r[2] == 6 or r[2] == 13) and r[4] then return r[4] end
	end
end

local function olvynState(tag)
	local id = S.caster.m_id
	local function v(t) local ok, x = pcall(function() return _G[t] and _G[t][id] end) return ok and tostring(x ~= nil and (type(x) == 'table' and 'table' or x) or 'nil') or 'err' end
	out(('  olvyn %s: loaded=%s ex_can_use_metamagic=%s ex_maximize_spell=%s ex_empower_spell=%s'):format(tag,
		tostring(type(EXMAXSPL) == 'table'), v('ex_can_use_metamagic'), v('ex_maximize_spell'), v('ex_empower_spell')))
	local effs = {}
	pcall(function()
		for _, list in ipairs({ S.caster.m_timedEffectList, S.caster.m_equipedEffectList }) do
			IEX_IterateList(list, function(e)
				if e.m_effectId == 408 or e.m_effectId == 409 then
					effs[#effs + 1] = ('%d:%s special=%s p2=%s'):format(e.m_effectId, e.m_res:get(), tostring(e.m_special),
						tostring(e.m_dWFlags))
				end
			end)
		end
	end)
	out('  caster 408/409 effects: ' .. (#effs > 0 and table.concat(effs, ', ') or 'none'))
end
-- ===== steps =====

local function finish()
	out('end: ' .. info())
	S.flush()
	S.status('DONE ' .. #S.lines)
end
local STEPS
local function makeSteps()
	local t = 1
	STEPS = {}
	local function at(dt, fn) t = t + dt STEPS[#STEPS + 1] = { t, fn } end
	at(0, function()
		unpause()
		out('IEX_ProjectileMutatorInfo at start: ' .. info())
		out('EEex_Projectile_Type: ' .. tostring(type(EEex_Projectile_Type)) .. ', OlvynSpells metamagic loaded: '
			.. tostring(type(EXMAXSPL) == 'table'))
		party()
		S.caster = pickCaster()
		out(('caster %s id=%d'):format(name(S.caster), S.caster.m_id))
		for i = 0, 5 do
			if P(i) then
				apply(P(i), { effectID = 208, effectAmount = 1, durationType = 0, duration = 3000 })
				for level = 0, 7 do pcall(IEX_SetScriptLevelResRef, P(i), level, '') end  -- no party AI
			end
		end
		IEX_Sprite_AddDamageListener(onDamage)
		local ok, err = pcall(EEex_Projectile_RegisterGlobalMutator, 'PROJTEST_G')
		out('global mutator registered: ' .. tostring(ok) .. ' ' .. tostring(err or '') .. '; ' .. info())
		queue('CreateCreatureObject("ORC01",Myself,0,0,0)', S.caster)
	end)
	for _ = 1, 8 do at(1, prepareOrc) end
	at(1, heal)
	-- 1: plain cast
	at(1, function() startRec('1: ReallyForceSpellRES SPWI112 at the orc (no 408)') cast('SPWI112', S.orc) end)
	at(8, function()
		endRec()
		S.replaceFrom = mmType()
		out('  Magic Missile type seen by typeMutator: ' .. tostring(S.replaceFrom))
		heal()
	end)
	-- 2: opcode 408 type change
	at(1, function()
		S.replaceFrom = S.replaceFrom or 71
		apply(S.caster, { effectID = 408, res = 'PJT408', durationType = 0, duration = 10 })
		startRec(('2: opcode 408 PJT408 (10 s) on the caster, type %s -> %s, cast SPWI112'):format(tostring(S.replaceFrom), S.newType))
		cast('SPWI112', S.orc)
	end)
	at(8, function() endRec() heal() end)
	at(4, function() olvynState('408 expired?') end)
	-- 3: after removing the 408 effect
	at(1, function() startRec('3: 408 removed, cast SPWI112 again') cast('SPWI112', S.orc) end)
	at(8, function() endRec() heal() end)
	-- 4: ranged weapon (whatever the caster wields)
	at(1, function()
		startRec('4: Attack the orc for 6 s (weapon: whatever is equipped)')
		instant('ClearActions(Myself)', S.caster)
		EEex_LuaObject = S.orc
		queue('Attack(EEex_LuaObject)', S.caster)
	end)
	at(6, function() instant('ClearActions(Myself)', S.caster) endRec() heal() end)
	-- 5/6: OlvynSpells metamagic
	local function olvyn(label, mm)
		at(1, function()
			startRec(label)
			olvynState('before')
			cast(mm, nil)
		end)
		at(4, function()
			olvynState('after ' .. mm)
			cast('SPWI112', S.orc)
		end)
		at(8, function() olvynState('after Magic Missile') endRec() heal() end)
	end
	olvyn('5: Olvyn Maximize (MEMM002) then SPWI112', 'MEMM002')
	olvyn('6: Olvyn Empower (MEMM006) then SPWI112', 'MEMM006')
	at(1, finish)
end

local function tickWorld()
	S.ticks = S.ticks + 1
	local tk = Infinity_GetClockTicks()
	S.t0 = S.t0 or tk
	local elapsed = (tk - S.t0) / 1000
	S.done = S.done or {}
	if not STEPS then makeSteps() end
	if S.ticks % 30 == 0 then dismissDialog() unpause() end
	if S.later then
		S.laterAt = S.laterAt or elapsed + 1
		if elapsed >= S.laterAt then
			local fn = S.later
			S.later, S.laterAt = nil, nil
			pcall(fn)
		end
	end
	for i, st in ipairs(STEPS) do
		if not S.done[i] and elapsed >= st[1] then
			S.done[i] = true
			local ok, err = pcall(st[2])
			if not ok then out('step ' .. st[1] .. ' error: ' .. tostring(err)) end
		end
	end
end

function PJT_Tick()
	if S.state == 'world' then
		local ok, err = pcall(tickWorld)
		if not ok then S.status('tick error ' .. tostring(err)) end
	end
	return false
end

-- Boot (as tools/damagetest) -------------------------------------------------------------------------------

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
	if not Infinity_IsMenuOnStack('PJT_TICK') then Infinity_PushMenu('PJT_TICK') end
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
	pcall(EEex_Menu_LoadFile, 'PJT')
	wrapGlobal('getTitle', tickStart)
	wrapGlobal('getLoadMenuTitle', tickLoad)
	S.mainAt = Infinity_GetClockTicks()
	S.status('main file loaded')
end) end)

pcall(EEex_GameState_AddInitializedListener, function() pcall(enterWorld, 'initialized') end)

S.status('probe loaded')
