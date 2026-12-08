--[[
Extra dice / caster level by school / arcane-divine combo probe (tools/dicetest; docs/DICE_ROLLS.md,
docs/CASTER_LEVEL_SCHOOLS.md). Our own code. Loads a save, then:
  attack  Player1 (5 attacks per round) attacks a scriptless ORC01 (opcode 208: never dies; max HP raised), one
          phase per case; the hitRoll / toHitTotal listeners record Player1's rolls (0..19) and right-hand totals:
          no stat / IEX_ATTACK_ADVANTAGE 1 / IEX_ATTACK_DISADVANTAGE 1 / IEX_DEFENSE_DISADVANTAGE 1 on the orc /
          advantage + disadvantage (cancel) / IEX_ATTACK_BONUS_DIE 100. doubleCritical calls are counted.
  save    one opcode 402 effect (-> IXSAVF, save vs spell) applied to the orc every 1.2 s; the saveRoll listener
          records the orc's round rolls and IXSAVF counts the effects that got through: no stat /
          IEX_SAVE_ADVANTAGE 1 / IEX_SAVE_DISADVANTAGE 1 / IEX_SAVE_BONUS_DIE 100 (every save made).
  cast    Player1 casts IXDIV (priest), IXARC (wizard, evocation), IXARC, IXDIV with SpellNoDecRES on itself, with
          IEX_COMBO_ROUNDS 3, IEX_COMBO_CASTER_LEVEL 4, IEX_COMBO_SAVE_PENALTY 3, IEX_COMBO_CASTING_SPEED 5 and
          IEX_CASTER_LEVEL_EVOCATION 2; casterLevel / spellCombo listeners and IXSPLF (the spell's opcode 402 effect)
          record level, save bonus and the time from the cast order to the effect.
Output: IEX/dicetest_out.txt, status in IEX/dicetest_status.txt. Boot as tools/damagetest (F11 from the runner).
Never saves.
--]]

DCE = DCE or {}
local S = DCE
S.SAVE = S.SAVE or 'DICETEST'
S.lines = S.lines or {}
S.state = S.state or 'boot'
S.ticks = 0

local function writeFile(name, text)
	if IEX_WriteFile then return IEX_WriteFile(name, text) end
	return false
end
function S.status(s)
	if IEX_Log then pcall(IEX_Log, '[DCE] ' .. tostring(s)) end
	pcall(writeFile, 'dicetest_status.txt', tostring(s) .. '\n')
end
function S.flush() pcall(writeFile, 'dicetest_out.txt', table.concat(S.lines, '\n') .. '\n') end
local function out(s) S.lines[#S.lines + 1] = s pcall(IEX_Log, '[DCE] ' .. s) S.flush() end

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
local function now() return Infinity_GetClockTicks() end
local function id(n) return DCE_IDS and DCE_IDS[n] or 0 end
local function stat(sp, n, v, secs)
	apply(sp, { effectID = 401, effectAmount = v, dwFlags = 1, special = id(n), durationType = 0, duration = secs })
end
local function mean(t)
	if #t == 0 then return 0 end
	local s = 0
	for _, v in ipairs(t) do s = s + v end
	return s / #t
end

-- ===== listeners =====

S.rolls, S.totals, S.saves, S.levels, S.combos, S.spl = {}, {}, {}, {}, {}, {}
S.doubleCrits = 0
DCE_SAVED_THROUGH = DCE_SAVED_THROUGH or 0
function IXSAVF(effect, sprite) DCE_SAVED_THROUGH = DCE_SAVED_THROUGH + 1 end
function IXSPLF(effect, sprite)
	local ok, err = pcall(function()
		S.spl[#S.spl + 1] = { res = effect.m_sourceRes:get(), level = effect.m_casterLevel, saveMod = effect.m_saveMod,
			t = now() }
	end)
	if not ok then out('IXSPLF error ' .. tostring(err)) end
end
local function register()
	local add = IEX_NativeHook_AddListener
	if not add then out('IEX_NativeHook_AddListener missing') return end
	local function reg(point, fn) local ok, why = add(point, fn) out(('listener %s: %s %s'):format(point, tostring(ok), tostring(why or ''))) end
	reg('hitRoll', function(a, t, roll)
		if S.orc and a and t and a.m_id == P(0).m_id and t.m_id == S.orc.m_id then S.rolls[#S.rolls + 1] = roll S.lastRoll = roll end
	end)
	reg('toHitTotal', function(a, t, total)
		if S.orc and a and t and a.m_id == P(0).m_id and t.m_id == S.orc.m_id and S.lastRoll then
			S.totals[#S.totals + 1] = total - S.lastRoll
		end
	end)
	reg('doubleCritical', function(a, t, crit) S.doubleCrits = S.doubleCrits + 1 end)
	reg('saveRoll', function(sp, save, roll)
		if S.orc and sp and sp.m_id == S.orc.m_id then S.saves[#S.saves + 1] = roll end
	end)
	reg('casterLevel', function(sp, res, ctype, school, level)
		if sp and sp.m_id == P(0).m_id and tostring(res):sub(1, 2) == 'IX' then
			S.levels[#S.levels + 1] = ('%s type %s school %s level %s'):format(tostring(res), tostring(ctype), tostring(school), tostring(level))
		end
	end)
	reg('spellCombo', function(sp, res, ctype) S.combos[#S.combos + 1] = ('%s type %s'):format(tostring(res), tostring(ctype)) end)
end
local function info()
	local f = IEX_Features or {}
	local d, c = f.diceRolls or {}, f.casting or {}
	out(('features: diceRolls attack=%s saves=%s; casting casterLevel=%s combo=%s; platform=%s'):format(tostring(d.attack),
		tostring(d.saves), tostring(c.casterLevel), tostring(c.combo), tostring(f.platform)))
	local ok, pts = pcall(IEX_NativeHook_Points)
	if ok and type(pts) == 'table' then
		for _, n in ipairs({ 'hitRoll', 'toHitTotal', 'saveRoll', 'doubleCritical', 'casterLevel', 'spellCombo' }) do
			local p = pts[n] or {}
			out(('point %s: available=%s installed=%s sites=%s why=%s'):format(n, tostring(p.available),
				tostring(p.installed), tostring(p.sites), tostring(p.why)))
		end
	end
	local ids = {}
	for n, v in pairs(DCE_IDS or {}) do ids[#ids + 1] = n .. '=' .. v end
	table.sort(ids)
	out('stat ids: ' .. (#ids > 0 and table.concat(ids, ' ') or 'DCE_IDS missing'))
	out(('IEX_RollDice(3, 6) = %s, (4, 6, 3) = %s, (2, 20, -1) = %s'):format(tostring(IEX_RollDice and IEX_RollDice(3, 6)),
		tostring(IEX_RollDice and IEX_RollDice(4, 6, 3)), tostring(IEX_RollDice and IEX_RollDice(2, 20, -1))))
end

-- ===== orc =====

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
	apply(P(0), { effectID = 1, effectAmount = 5, dwFlags = 1, durationType = 0, duration = 3000 })  -- 5 attacks / round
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
	queue('ClearActions(Myself)', orc)
	queue('ClearActions(Myself)', P(0))
	out(('orc %d ready after %d tries, hp %s, save vs spell %s'):format(orc.m_id, S.orcTries or 0, tostring(hp(orc)),
		tostring(EEex_Sprite_GetStat and EEex_Sprite_GetStat(orc, 13))))
end
local function heal()
	if S.orc then apply(S.orc, { effectID = 17, effectAmount = 300, dwFlags = 0, durationType = 1 }) end
end

-- ===== attack phases =====

local function keepAttacking()
	if not S.fight or not S.orc then return end
	local p1 = P(0)
	if p1 and p1.m_curAction.m_actionID ~= 3 then
		EEex_LuaObject = S.orc
		queue('Attack(EEex_LuaObject)', p1)
	end
end
local function stopFight()
	S.fight = false
	queue('ClearActions(Myself)', P(0))
end
local ATTACK_LEN = 30
local ATTACKS = {
	{ 'no stat', function() end, expect = 'mean roll ~9.5' },
	{ 'IEX_ATTACK_ADVANTAGE 1', function() stat(P(0), 'IEX_ATTACK_ADVANTAGE', 1, ATTACK_LEN + 2) end, expect = 'mean roll ~13.8' },
	{ 'IEX_ATTACK_DISADVANTAGE 1', function() stat(P(0), 'IEX_ATTACK_DISADVANTAGE', 1, ATTACK_LEN + 2) end, expect = 'mean roll ~5.2' },
	{ 'IEX_DEFENSE_DISADVANTAGE 1 on the orc', function() stat(S.orc, 'IEX_DEFENSE_DISADVANTAGE', 1, ATTACK_LEN + 2) end,
		expect = 'mean roll ~5.2' },
	{ 'advantage 2 + disadvantage 1 (cancel)', function()
		stat(P(0), 'IEX_ATTACK_ADVANTAGE', 2, ATTACK_LEN + 2) stat(P(0), 'IEX_ATTACK_DISADVANTAGE', 1, ATTACK_LEN + 2) end,
		expect = 'mean roll ~9.5' },
	{ 'IEX_ATTACK_BONUS_DIE 100', function() stat(P(0), 'IEX_ATTACK_BONUS_DIE', 100, ATTACK_LEN + 2) end,
		expect = 'mean roll ~9.5, total - roll ~50 above the no-stat phase' },
}
local function attackPrep(i) heal() pcall(ATTACKS[i][2]) end
local function attackStart(i)
	S.rolls, S.totals, S.lastRoll = {}, {}, nil
	S.dc0 = S.doubleCrits
	S.fight = true
	out(('attack %d start: %s (expect %s)'):format(i, ATTACKS[i][1], ATTACKS[i].expect))
end
local function attackEnd(i)
	stopFight()
	local lo, hi, n20 = 99, -1, 0
	for _, r in ipairs(S.rolls) do lo = math.min(lo, r) hi = math.max(hi, r) if r == 19 then n20 = n20 + 1 end end
	out(('attack %d [%s]: %d rolls, mean %.2f, min %d max %d, natural 20s %d; %d totals, mean total - roll %.2f; doubleCritical %d'):format(
		i, ATTACKS[i][1], #S.rolls, mean(S.rolls), lo, hi, n20, #S.totals, mean(S.totals), S.doubleCrits - S.dc0))
end

-- ===== save phases =====

local SAVE_LEN = 18
local SAVES = {
	{ 'no stat', function() end, expect = 'mean roll ~10.5' },
	{ 'IEX_SAVE_ADVANTAGE 1', function() stat(S.orc, 'IEX_SAVE_ADVANTAGE', 1, SAVE_LEN + 2) end, expect = 'mean ~13.8, fewer through' },
	{ 'IEX_SAVE_DISADVANTAGE 1', function() stat(S.orc, 'IEX_SAVE_DISADVANTAGE', 1, SAVE_LEN + 2) end, expect = 'mean ~7.2, more through' },
	{ 'IEX_SAVE_BONUS_DIE 100', function() stat(S.orc, 'IEX_SAVE_BONUS_DIE', 100, SAVE_LEN + 2) end, expect = 'mean ~61, 0 through' },
}
local function saveStart(i)
	S.saves = {}
	S.through0, S.tries = DCE_SAVED_THROUGH, 0
	S.saving = true
	out(('save %d start: %s (expect %s)'):format(i, SAVES[i][1], SAVES[i].expect))
end
local function saveTry()
	if not S.saving or not S.orc then return end
	S.tries = S.tries + 1
	apply(S.orc, { effectID = 402, res = 'IXSAVF', durationType = 1, savingThrow = 1, saveMod = 0, sourceID = P(0).m_id,
		sourceTarget = S.orc.m_id })
end
local function saveEnd(i)
	S.saving = false
	out(('save %d [%s]: %d round rolls recorded, mean %.2f; %d effects tried, %d got through (save failed)'):format(
		i, SAVES[i][1], #S.saves, mean(S.saves), S.tries, DCE_SAVED_THROUGH - S.through0))
end

-- ===== casting =====

local function castSetup()
	local p1 = P(0)
	for _, s in ipairs({ { 'IEX_COMBO_ROUNDS', 3 }, { 'IEX_COMBO_CASTER_LEVEL', 4 }, { 'IEX_COMBO_SAVE_PENALTY', 3 },
		{ 'IEX_COMBO_CASTING_SPEED', 5 }, { 'IEX_CASTER_LEVEL_EVOCATION', 2 } }) do
		stat(p1, s[1], s[2], 120)
	end
	queue('ClearActions(Myself)', p1)
	out('cast setup: combo rounds 3, combo level +4, combo save penalty 3, combo speed 5, evocation level +2 on Player1')
end
local CASTS = {
	{ 'IXDIV', 'priest, first cast: no combo' },
	{ 'IXARC', 'wizard after priest: combo (level +2 school +4 combo, saveMod -3, fast)' },
	{ 'IXARC', 'wizard after wizard: no combo (level +2 school, saveMod 0, normal time)' },
	{ 'IXDIV', 'priest after wizard: combo (level +4, saveMod -3, fast)' },
}
local function castStart(i)
	S.cast = { i = i, spl = #S.spl, levels = #S.levels, combos = #S.combos, t = now() }
	queue('SpellNoDecRES("' .. CASTS[i][1] .. '",Myself)', P(0))
	out(('cast %d: %s (expect %s)'):format(i, CASTS[i][1], CASTS[i][2]))
end
local function castEnd(i)
	local c = S.cast
	local parts = {}
	for k = c.spl + 1, #S.spl do
		local e = S.spl[k]
		parts[#parts + 1] = ('%s level %s saveMod %s after %d ms'):format(tostring(e.res), tostring(e.level),
			tostring(e.saveMod), e.t - c.t)
	end
	local lv = {}
	for k = c.levels + 1, #S.levels do lv[#lv + 1] = S.levels[k] end
	local cb = {}
	for k = c.combos + 1, #S.combos do cb[#cb + 1] = S.combos[k] end
	out(('cast %d [%s]: effect: %s; spellCombo: %s; casterLevel calls %d, last: %s'):format(i, CASTS[i][1],
		#parts > 0 and table.concat(parts, ' | ') or 'none', #cb > 0 and table.concat(cb, ' | ') or 'none', #lv,
		tostring(lv[#lv])))
end

-- ===== steps =====

local function finish()
	out('end')
	S.flush()
	S.status('DONE ' .. #S.lines)
end
local STEPS
local function makeSteps()
	STEPS = { { 1, function() info() register() setup() end } }
	for k = 2, 14 do STEPS[#STEPS + 1] = { k, prepareOrc } end
	local t = 16
	for i = 1, #ATTACKS do
		local idx = i
		STEPS[#STEPS + 1] = { t, function() attackPrep(idx) end }
		STEPS[#STEPS + 1] = { t + 1, function() attackStart(idx) end }
		STEPS[#STEPS + 1] = { t + 1 + ATTACK_LEN, function() attackEnd(idx) end }
		t = t + ATTACK_LEN + 4
	end
	for i = 1, #SAVES do
		local idx = i
		STEPS[#STEPS + 1] = { t, function() heal() pcall(SAVES[idx][2]) end }
		STEPS[#STEPS + 1] = { t + 1, function() saveStart(idx) end }
		for k = 1.6, SAVE_LEN, 1.2 do STEPS[#STEPS + 1] = { t + k, saveTry } end
		STEPS[#STEPS + 1] = { t + 1 + SAVE_LEN + 0.5, function() saveEnd(idx) end }
		t = t + SAVE_LEN + 4
	end
	STEPS[#STEPS + 1] = { t, castSetup }
	t = t + 2
	for i = 1, #CASTS do
		local idx = i
		STEPS[#STEPS + 1] = { t, function() castStart(idx) end }
		STEPS[#STEPS + 1] = { t + 6, function() castEnd(idx) end }
		t = t + 7
	end
	STEPS[#STEPS + 1] = { t, finish }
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

function DCE_Tick()
	if S.state == 'world' then
		local ok, err = pcall(tickWorld)
		if not ok then S.status('tick error ' .. tostring(err)) end
	end
	return false
end

-- Boot (as tools/damagetest) ---------------------------------------------------------------------------------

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
	if not Infinity_IsMenuOnStack('DCE_TICK') then Infinity_PushMenu('DCE_TICK') end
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
	pcall(EEex_Menu_LoadFile, 'DCE')
	wrapGlobal('getTitle', tickStart)
	wrapGlobal('getLoadMenuTitle', tickLoad)
	S.mainAt = Infinity_GetClockTicks()
	S.status('main file loaded')
end) end)

pcall(EEex_GameState_AddInitializedListener, function() pcall(enterWorld, 'initialized') end)

S.status('probe loaded')
