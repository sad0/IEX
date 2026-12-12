--[[
Damage dice / metamagic hooks / IEX_HASTE_LEVEL probe (tools/hastetest; docs/DAMAGE_DICE.md, docs/METAMAGIC_HOOKS.md,
docs/HASTE_LEVEL.md). Our own code. Loads a save, then:
  haste   Player1 gets opcode 16 (parameter 2 = 0 / 2 / 1), the stand-ins for Spell Revisions' Haste / Improved Haste
          (SPWI305 / SPWI613 without opcode 16, listed in IEXHASTE.2DA) and the game's own SPCL521 (Offensive Spin,
          no opcode 16) through IEX_Spell_CastOnSecondTarget; IEX_Sprite_GetHasteLevel and the extended stat are read
          1.5 s later. SPLPROT: opcode 326 with the "IEX_HASTE_LEVEL >= 1" row fires IXMARK only while hasted.
  dice    opcode 12 (10d6 fire, spell source from Player1) applied 60 times to a scriptless orc (opcode 208: never
          dies) per case; the effectDice listener records the totals, the damage listener the damage types:
          no stat / IEX_SPELL_DICE_ADVANTAGE 1 / _DISADVANTAGE 1 / _REROLL_BELOW 2 / IEX_DAMAGE_TYPE_SUBST 2 /
          an item source with advantage 4 (not a spell: no change); opcode 17 (10d8) on Player1 with and without
          advantage; magic resistance 100 on the orc with and without IEX_SPELL_PENETRATION 100.
  weapon  Player1 (5 attacks per round) attacks the orc: damageRoll listener values, no stat /
          IEX_WEAPON_DICE_ADVANTAGE 4 / _DISADVANTAGE 4 / IEX_DICE_REROLL_BELOW 3.
  pass    silence (opcode 38) and +50 wizard spell failure (opcode 60) on Player1, then IEX_IGNORE_SPELL_FAILURE 30:
          stat 51 is read.
  meta    Silent Spell: Player1 silenced casts IXCAST (SpellNoDecRES) without / with IEX_IGNORE_SILENCE 1; the
          IXCASTF count and the silenced bit read while the stat is on (scripts must still see it silenced).
          Distant / Reach: the orc jumps ~10 squares away, Player1 casts IXRANGE (range 3) at it; the distance in
          search squares when IXRANGEF fires: no stat (walks to 5), IEX_SPELL_RANGE_PERCENT 300, IEX_SPELL_MIN_RANGE
          12, IEX_Spell_SetRangeMultiplier. Lingering: IXLING (fireball area) at the orc without / with an opcode 408
          HSTLING whose projectileMutator calls IEX_Projectile_SetLingering: IXLINGF hits on the orc at +6 s / +13 s (a lost cast is queued once more, see lingRetry).
  stats   extended stats in the engine's own stat reads (CDerivedStats::GetAtOffset range jump): CheckStat /
          CheckStatGT / CheckStatLT conditions (engine trigger evaluator, IEX_ConditionHolds) on IEX_SPELL_MIN_RANGE
          by number and by STATS.IDS name, before / while / after an opcode 401 effect sets it to 7; Player2 without
          it; IEX_GetStat on m_derivedStats; a vanilla stat (LEVEL) and undefined / negative ids as controls.
  HST_ONLY = "meta" (M_HSTIDS.lua, from the runner's environment) runs only the meta phase; "stats" only the stats
          phase.
  swiftblade  HST_ONLY = "swiftblade", on a game with IEX + Spell Revisions + Skills and Abilities (proficiency
          overhaul, with IEX-data/morpheus-compat/0004-swiftblade-iex-haste-level.patch) and IXMOVE.SPL (opcode 16
          parameter 2 = 2) installed before S&A (tools/hastetest/run_installed.sh): Player1's SWIFTBLADE proficiency
          (stat 93) is set to 1, 2, 3 pips; for each, SR Haste (SPWI305), Offensive Spin (SPCL521) and IXMOVE are cast
          on Player1 in turn and the MOHAS11..55 bonus effects seen on it over 12 s are listed: the pips' own bonus
          for the first two, none for movement-only haste.
Output: IEX/hastetest_out.txt, status in IEX/hastetest_status.txt. Boot as tools/dicetest (F11 from the runner).
Never saves.
--]]

HST = HST or {}
local S = HST
S.SAVE = S.SAVE or 'HASTETEST'
S.lines = S.lines or {}
S.state = S.state or 'boot'
S.ticks = 0

local function writeFile(name, text)
	if IEX_WriteFile then return IEX_WriteFile(name, text) end
	return false
end
function S.status(s)
	if IEX_Log then pcall(IEX_Log, '[HST] ' .. tostring(s)) end
	pcall(writeFile, 'hastetest_status.txt', tostring(s) .. '\n')
end
function S.flush() pcall(writeFile, 'hastetest_out.txt', table.concat(S.lines, '\n') .. '\n') end
local function out(s) S.lines[#S.lines + 1] = s pcall(IEX_Log, '[HST] ' .. s) S.flush() end

local function P(i) return EEex_Sprite_GetInPortrait(i) end
local function queue(s, sprite) if sprite then pcall(EEex_Action_QueueResponseStringOnAIBase, s, sprite) end end
local function apply(sp, t)
	if t.sourceID == nil then t.sourceID = sp.m_id end
	t.sourceTarget = t.sourceTarget or sp.m_id
	local ok, err = pcall(EEex_GameObject_ApplyEffect, sp, t)
	if not ok then out('apply error ' .. tostring(err)) end
end
local function name(sp) local ok, n = pcall(IEX_SpriteName, sp) return ok and tostring(n) or '?' end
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
local function id(n) return HST_IDS and HST_IDS[n] or 0 end
local function stat(sp, n, v, secs)
	apply(sp, { effectID = 401, effectAmount = v, dwFlags = 1, special = id(n), durationType = 0, duration = secs })
end
local function mean(t)
	if #t == 0 then return 0 end
	local s = 0
	for _, v in ipairs(t) do s = s + v end
	return s / #t
end
local function getStat(sp, n)
	local ok, v = pcall(EEex_Sprite_GetStat, sp, n)
	return ok and v or ('err ' .. tostring(v))
end

-- ===== listeners =====

S.dice, S.types, S.weapon, S.hits = {}, {}, {}, {}
S.marks = 0
function IXMARKF(effect, sprite) S.marks = S.marks + 1 end
S.casts, S.lingHits = 0, 0
function IXCASTF(effect, sprite)
	S.casts = S.casts + 1
	local ok, st = pcall(function() return sprite.m_derivedStats.m_generalState end)
	S.castSilenced = ok and type(st) == 'number' and math.floor(st / 0x1000) % 2 == 1
end
local function squares(a, b)
	local ok, d = pcall(function()
		local dx = math.floor(a.m_pos.x / 16) - math.floor(b.m_pos.x / 16)
		local dy = math.floor(a.m_pos.y / 12) - math.floor(b.m_pos.y / 12)
		return math.sqrt(dx * dx + dy * dy)
	end)
	return ok and d or -1
end
function IXRANGEF(effect, sprite) S.rangeFired = squares(P(0), sprite) end
function IXLINGC(effect, sprite) S.lingCast = true end
function IXLINGF(effect, sprite)
	S.lingAll = (S.lingAll or 0) + 1
	if S.orc and sprite.m_id == S.orc.m_id then S.lingHits = S.lingHits + 1 end
end
HSTLING = {
	projectileMutator = function(context)
		local p = context.projectile
		local cls = IEX_ProjectileClass and IEX_ProjectileClass(p)
		local ok, r = pcall(IEX_Projectile_SetLingering, p, 1)
		S.lingSet = ('%s %s'):format(tostring(cls), ok and tostring(r) or ('error ' .. tostring(r)))
	end,
}
local function register()
	local add = IEX_NativeHook_AddListener
	if not add then out('IEX_NativeHook_AddListener missing') return end
	local function reg(point, fn) local ok, why = add(point, fn) out(('listener %s: %s %s'):format(point, tostring(ok), tostring(why or ''))) end
	reg('effectDice', function(source, target, opcode, count, sides, roll)
		if S.diceOn then
			S.dice[#S.dice + 1] = roll
			S.diceInfo = ('opcode %s %sd%s source %s target %s'):format(tostring(opcode), tostring(count), tostring(sides),
				source and tostring(source.m_id) or 'nil', target and tostring(target.m_id) or 'nil')
		end
	end)
	reg('damageRoll', function(a, t, damage)
		if S.orc and S.fight and a and t and a.m_id == P(0).m_id and t.m_id == S.orc.m_id then S.weapon[#S.weapon + 1] = damage end
	end)
	if IEX_Sprite_AddDamageListener then
		IEX_Sprite_AddDamageListener(function(c)
			if S.diceOn and S.orc and c.targetID == S.orc.m_id then S.types[c.damageType] = (S.types[c.damageType] or 0) + 1 end
			if S.fight and S.orc and c.targetID == S.orc.m_id and c.sourceID == P(0).m_id then S.hits[#S.hits + 1] = c.damage end
		end)
	end
end
local function info()
	local f = IEX_Features or {}
	local d, m = f.damageDice or {}, f.metamagic or {}
	out(('features: damageDice weapon=%s effects=%s; metamagic penetration=%s substitution=%s silence=%s spellFailure=%s range=%s; lingering=%s; hasteLevel=%s; platform=%s'):format(
		tostring(d.weapon), tostring(d.effects), tostring(m.penetration), tostring(m.substitution), tostring(m.silence),
		tostring(m.spellFailure), tostring(m.range), tostring(f.lingering), tostring(f.hasteLevel), tostring(f.platform)))
	local ok, pts = pcall(IEX_NativeHook_Points)
	if ok and type(pts) == 'table' then
		for _, n in ipairs({ 'effectDice', 'damageRoll' }) do
			local p = pts[n] or {}
			out(('point %s: available=%s installed=%s sites=%s why=%s'):format(n, tostring(p.available),
				tostring(p.installed), tostring(p.sites), tostring(p.why)))
		end
	end
	out(('stat ids: IEX_HASTE_LEVEL=%d IEX_SPELL_DICE_ADVANTAGE=%d, SPLPROT row %s'):format(id('IEX_HASTE_LEVEL'),
		id('IEX_SPELL_DICE_ADVANTAGE'), tostring(HST_SPLPROT_ROW)))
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
	apply(P(0), { effectID = 1, effectAmount = 5, dwFlags = 1, durationType = 0, duration = 3000 })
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
	apply(orc, { effectID = 18, effectAmount = 1000, dwFlags = 0, durationType = 0, duration = 3000 })  -- max HP +1000
	queue('ClearActions(Myself)', orc)
	queue('ClearActions(Myself)', P(0))
	out(('orc %d ready after %d tries'):format(orc.m_id, S.orcTries or 0))
end
local function heal(sp) if sp then apply(sp, { effectID = 17, effectAmount = 2000, dwFlags = 0, durationType = 1 }) end end

-- ===== haste =====

local function hasteRead(label, expect)
	local p1 = P(0)
	local lvl = IEX_Sprite_GetHasteLevel and IEX_Sprite_GetHasteLevel(p1)
	local ext = IEX_GetExtendedStat and IEX_GetExtendedStat(p1, id('IEX_HASTE_LEVEL'))
	out(('haste [%s]: IEX_Sprite_GetHasteLevel %s, extended stat %s, EEex_Sprite_GetStat %s, expect %s -> %s'):format(
		label, tostring(lvl), tostring(ext), tostring(getStat(p1, id('IEX_HASTE_LEVEL'))), tostring(expect),
		(lvl == expect and ext == expect) and 'OK' or 'MISMATCH'))
end
local function op16(p2) apply(P(0), { effectID = 16, dwFlags = p2, durationType = 0, duration = 5 }) end
local function cast(res) out(('cast %s: %s'):format(res, tostring(IEX_Spell_CastOnSecondTarget(P(0), P(0), res)))) end
local function splprot(label, expect)
	S.marks0 = S.marks
	apply(P(0), { effectID = 326, dwFlags = HST_SPLPROT_ROW or 0, effectAmount = 1, res = 'IXMARK', durationType = 1 })
	S.splLabel, S.splExpect = label, expect
end
local function splprotEnd()
	local got = S.marks - S.marks0
	out(('splprot [%s]: IXMARK fired %d time(s), expect %d -> %s'):format(S.splLabel, got, S.splExpect,
		got == S.splExpect and 'OK' or 'MISMATCH'))
end

-- ===== effect dice =====

local function damageBurst(n, extra)
	for _ = 1, n do
		local t = { effectID = 12, numDice = 10, diceSize = 6, dwFlags = 0x80000, durationType = 1, sourceID = P(0).m_id,
			sourceTarget = S.orc.m_id, m_sourceType = 1, m_sourceRes = 'IXTEST' }
		for k, v in pairs(extra or {}) do t[k] = v end
		apply(S.orc, t)
	end
end
local DICE = {
	{ 'no stat', function() end, 'mean ~35.0' },
	{ 'IEX_SPELL_DICE_ADVANTAGE 1', function() stat(P(0), 'IEX_SPELL_DICE_ADVANTAGE', 1, 4) end, 'mean ~38.0' },
	{ 'IEX_SPELL_DICE_DISADVANTAGE 1', function() stat(P(0), 'IEX_SPELL_DICE_DISADVANTAGE', 1, 4) end, 'mean ~32.0' },
	{ 'IEX_SPELL_DICE_REROLL_BELOW 2', function() stat(P(0), 'IEX_SPELL_DICE_REROLL_BELOW', 2, 4) end, 'mean ~41.7' },
	{ 'IEX_DAMAGE_TYPE_SUBST 2 (cold)', function() stat(P(0), 'IEX_DAMAGE_TYPE_SUBST', 2, 4) end, 'mean ~35, types cold 0x20000' },
	{ 'item source, IEX_SPELL_DICE_ADVANTAGE 4', function() stat(P(0), 'IEX_SPELL_DICE_ADVANTAGE', 4, 4) end,
		'mean ~35 (not a spell)', { m_sourceType = 2 } },
}
local function diceRun(i)
	S.dice, S.types, S.diceOn = {}, {}, true
	heal(S.orc)
	damageBurst(60, DICE[i][4])
	S.diceOn = false
	local types = {}
	for k, v in pairs(S.types) do types[#types + 1] = ('0x%x:%d'):format(k, v) end
	table.sort(types)
	local lo, hi = 999, -1
	for _, v in ipairs(S.dice) do lo = math.min(lo, v) hi = math.max(hi, v) end
	out(('dice %d [%s]: %d rolls (%s), mean %.2f min %d max %d, damage types %s (expect %s)'):format(i, DICE[i][1],
		#S.dice, tostring(S.diceInfo), mean(S.dice), lo, hi, table.concat(types, ' '), DICE[i][3]))
end
local function healRun(label, expect)
	S.dice, S.diceOn = {}, true
	for _ = 1, 60 do
		apply(P(0), { effectID = 17, numDice = 10, diceSize = 8, dwFlags = 0, durationType = 1, sourceID = P(0).m_id,
			m_sourceType = 1, m_sourceRes = 'IXTEST' })
	end
	S.diceOn = false
	out(('heal [%s]: %d rolls (%s), mean %.2f (expect %s), P1 luck %s'):format(label, #S.dice, tostring(S.diceInfo),
		mean(S.dice), expect, tostring(getStat(P(0), 32))))
end
local function penRun(label, expect)
	S.dice, S.diceOn = {}, true
	damageBurst(20, { m_flags = 1 })
	S.diceOn = false
	out(('penetration [%s]: %d of 20 effects passed the magic resistance (expect %s) -> %s'):format(label, #S.dice,
		tostring(expect), #S.dice == expect and 'OK' or 'MISMATCH'))
end

-- ===== weapon =====

local function keepAttacking()
	if not S.fight or not S.orc then return end
	local p1 = P(0)
	if p1 and p1.m_curAction.m_actionID ~= 3 then
		EEex_LuaObject = S.orc
		queue('Attack(EEex_LuaObject)', p1)
	end
end
local WEAPON_LEN = 25
local WEAPON = {
	{ 'no stat', function() end },
	{ 'IEX_WEAPON_DICE_ADVANTAGE 4', function() stat(P(0), 'IEX_WEAPON_DICE_ADVANTAGE', 4, WEAPON_LEN + 2) end },
	{ 'IEX_WEAPON_DICE_DISADVANTAGE 4', function() stat(P(0), 'IEX_WEAPON_DICE_DISADVANTAGE', 4, WEAPON_LEN + 2) end },
	{ 'IEX_DICE_REROLL_BELOW 1', function() stat(P(0), 'IEX_DICE_REROLL_BELOW', 1, WEAPON_LEN + 2) end },
}
local function weaponStart(i)
	heal(S.orc)
	pcall(WEAPON[i][2])
	S.weapon, S.hits, S.fight = {}, {}, true
	if i == 1 then
		local ok, w = pcall(function() return EEex_Sprite_GetSelectedWeapon and EEex_Sprite_GetSelectedWeapon(P(0)) end)
		out(('weapon: P1 selected weapon %s'):format(ok and w and tostring(w.pRes and w.pRes.resref:get() or w) or 'unknown'))
	end
end
local function weaponEnd(i)
	S.fight = false
	queue('ClearActions(Myself)', P(0))
	local lo, hi = 999, -999
	for _, v in ipairs(S.weapon) do lo = math.min(lo, v) hi = math.max(hi, v) end
	local hlo, hhi = 999, -999
	for _, v in ipairs(S.hits) do hlo = math.min(hlo, v) hhi = math.max(hhi, v) end
	out(('weapon %d [%s]: %d hits, damageRoll mean %.2f min %d max %d; damage dealt mean %.2f min %d max %d (P1 luck %s)'):format(
		i, WEAPON[i][1], #S.weapon, mean(S.weapon), lo, hi, mean(S.hits), hlo, hhi, tostring(getStat(P(0), 32))))
end

-- ===== silence / spell failure =====

local function passRead(label)
	local p1 = P(0)
	local ok, st = pcall(function() return p1.m_derivedStats.m_generalState end)
	local silenced = ok and type(st) == "number" and math.floor(st / 0x1000) % 2 == 1
	out(('pass [%s]: silenced %s, SPELLFAILUREMAGE %s'):format(label, tostring(silenced), tostring(getStat(p1, 51))))
end

-- ===== Silent Spell / Distant / Reach / Lingering =====

local function castSelf()
	S.casts0, S.castSilenced = S.casts, nil
	queue('ClearActions(Myself)', P(0))
	queue('SpellNoDecRES("IXCAST",Myself)', P(0))
end
local function castRead(label, expect)
	local got = S.casts - S.casts0
	local ok, st = pcall(function() return P(0).m_derivedStats.m_generalState end)
	local now = ok and type(st) == 'number' and math.floor(st / 0x1000) % 2 == 1
	out(('silence [%s]: IXCAST fired %d (expect %d), silenced when cast %s, silenced now %s -> %s'):format(label, got,
		expect, tostring(S.castSilenced), tostring(now), (got == expect and now) and 'OK' or 'MISMATCH'))
	queue('ClearActions(Myself)', P(0))
end
-- The queued cast is sometimes dropped (seen on Linux, about 1 run in 8: IXCASTF never fires, no spell feedback).
-- Two seconds after a cast that should pass, a missing IXCASTF is logged with Player1's state and the cast is queued
-- once more, like lingRetry.
local function castRetry()
	if S.casts ~= S.casts0 then return end
	local p = P(0)
	local okA, a = pcall(function() return p.m_curAction.m_actionID end)
	local okS, st = pcall(function() return p.m_derivedStats.m_generalState end)
	out(('silence: cast lost (IXCASTF never fired; IEX_IGNORE_SILENCE %s, P1 action %s, silenced %s), queued again'):format(
		tostring(getStat(p, id('IEX_IGNORE_SILENCE'))), tostring(okA and a),
		tostring(okS and type(st) == 'number' and math.floor(st / 0x1000) % 2 == 1)))
	castSelf()
end
local function orcAway()
	local p = P(0)
	queue('ClearActions(Myself)', p)
	local ok, x, y = pcall(function() return p.m_pos.x, p.m_pos.y end)
	if ok then queue(('JumpToPoint([%d.%d])'):format(x + 160, y), S.orc) end
end
local function castRange()
	S.rangeFired = nil
	S.rangeStart = squares(P(0), S.orc)
	EEex_LuaObject = S.orc
	queue('SpellNoDecRES("IXRANGE",EEex_LuaObject)', P(0))
end
local function rangeRead(label, expect)
	local d = S.rangeFired
	local okv = d ~= nil and ((expect == 'walk' and d <= 5.5) or (expect == 'far' and d > 5.5))
	out(('range [%s]: start %.1f squares, IXRANGEF at %s squares (expect %s) -> %s'):format(label, S.rangeStart or -1,
		d and ('%.1f'):format(d) or 'never', expect == 'walk' and '<= 5, walked' or '> 5, no walk', okv and 'OK' or 'MISMATCH'))
	queue('ClearActions(Myself)', P(0))
end
local function castLing()
	S.lingHits, S.lingSet, S.lingAll, S.lingCast = 0, nil, 0, false
	EEex_LuaObject = S.orc
	queue('ClearActions(Myself)', P(0))
	queue('SpellNoDecRES("IXLING",EEex_LuaObject)', P(0))
end
-- A queued cast is sometimes dropped by the engine (seen once under Wine: no cast, no projectile). IXLINGC marks the
-- cast; without it two seconds later, the cast is queued once more and the log says so.
local function lingRetry()
	if S.lingCast then return end
	out('lingering: cast lost (IXLINGC never fired), queued again')
	castLing()
end
local function lingRead(label, expect)
	local ok, a = pcall(function() return P(0).m_curAction.m_actionID end)
	out(('lingering [%s]: IXLINGF hits on the orc %d (expect %d; all creatures %d), mutator %s, P1 action %s, orc at %.1f squares -> %s'):format(
		label, S.lingHits, expect, S.lingAll or 0, tostring(S.lingSet), tostring(ok and a), squares(P(0), S.orc),
		S.lingHits == expect and 'OK' or 'MISMATCH'))
end

local function metaSteps(at, advance)
	-- SadoEE's stealth reveals point hooks the same Spell call as Silent Spell: installed first, the silence test
	-- below then runs through both hooks (chained).
	at(0, function()
		local ok, r, why = pcall(IEX_NativeHook_Install, 'stealthReveals')
		out(('stealthReveals native hook (chained with Silent Spell): installed %s %s'):format(tostring(ok and r),
			tostring(ok and (why or '') or r)))
	end)
	advance(0.5)
	-- Silent Spell
	at(0, function()
		queue('ClearActions(Myself)', P(0))
		stat(P(0), 'IEX_IGNORE_SPELL_FAILURE', 100, 120)  -- whole phase: Player1's armor gives wizard spell failure
		apply(P(0), { effectID = 38, durationType = 0, duration = 14 })
	end)
	at(1, castSelf) at(4, function() castRead('silenced, no stat', 0) end)
	at(5, function() stat(P(0), 'IEX_IGNORE_SILENCE', 1, 8) end)
	at(6, castSelf) at(8, castRetry) at(11, function() castRead('silenced, IEX_IGNORE_SILENCE 1', 1) end)
	advance(16)
	-- Distant / Reach
	local RANGE = {
		{ 'no stat', function() end, 'walk' },
		{ 'IEX_SPELL_RANGE_PERCENT 300', function() stat(P(0), 'IEX_SPELL_RANGE_PERCENT', 300, 8) end, 'far' },
		{ 'IEX_SPELL_MIN_RANGE 12', function() stat(P(0), 'IEX_SPELL_MIN_RANGE', 12, 8) end, 'far' },
		{ 'IEX_Spell_SetRangeMultiplier 300', function()
			out('IEX_Spell_SetRangeMultiplier: ' .. tostring(IEX_Spell_SetRangeMultiplier(P(0), 300, 8))) end, 'far' },
	}
	for _, r in ipairs(RANGE) do
		at(0, orcAway) at(1.5, function() pcall(r[2]) end) at(2, castRange)
		at(7, function() rangeRead(r[1], r[3]) end)
		advance(9)
	end
	-- Lingering
	at(0, function() queue('ClearActions(Myself)', P(0)) heal(S.orc) end)
	at(1, castLing) at(3, lingRetry) at(7, function() lingRead('no opcode 408, +6 s', 1) end)
	at(13, function() lingRead('no opcode 408, +12 s', 1) end)
	at(14, function() apply(P(0), { effectID = 408, res = 'HSTLING', durationType = 0, duration = 16 }) end)
	at(15, castLing) at(17, lingRetry) at(21, function() lingRead('opcode 408 HSTLING, +6 s', 1) end)
	at(28, function() lingRead('opcode 408 HSTLING, +13 s (second burst one round later)', 2) end)
	advance(30)
end

-- ===== Swiftblade (Skills and Abilities) =====

local SWIFT_RES = { 'SPWI305', 'SPCL521', 'IXMOVE', 'MOHAS01', 'MOHAS02', 'MOHAS03', 'MOHAS04', 'MOHAS05', 'MOHASG1',
	'MOHASG2', 'MOHASG3', 'MOHASG4', 'MOHASG5', 'MOHAS11', 'MOHAS22', 'MOHAS33', 'MOHAS44', 'MOHAS55' }
local function swiftClear()
	for _, r in ipairs(SWIFT_RES) do apply(P(0), { effectID = 321, res = r, durationType = 1 }) end
end
local function swiftBonuses()
	local found = {}
	pcall(function()
		EEex_Utility_IterateCPtrList(P(0).m_timedEffectList, function(effect)
			local r = effect.m_sourceRes:get():upper()
			if r:match('^MOHAS%d%d$') and r:sub(6, 6) == r:sub(7, 7) then found[r] = (found[r] or 0) + 1 end
		end)
	end)
	local list = {}
	for r, n in pairs(found) do list[#list + 1] = ('%s x%d'):format(r, n) end
	table.sort(list)
	return found, table.concat(list, ', ')
end
-- The bonus comes from S&A's opcode 177 MOHAS0x.EFF: an opcode 232 contingency (condition 20, own HP below
-- "special" %) cast MOHAS0x when the contingency list is checked, so it is sampled over 12 s.
local function swiftSample()
	local found = swiftBonuses()
	S.swiftSeen = S.swiftSeen or {}
	for r in pairs(found) do S.swiftSeen[r] = true end
	S.swiftLevel = math.max(S.swiftLevel or 0, (IEX_Sprite_GetHasteLevel and IEX_Sprite_GetHasteLevel(P(0))) or 0)
end
local function swiftRead(pips, label, expect)
	swiftSample()
	local seen = S.swiftSeen or {}
	local ok, list = true, {}
	for p = 1, 5 do
		local r = ('MOHAS%d%d'):format(p, p)
		if seen[r] then list[#list + 1] = r end
		if (expect == p) ~= (seen[r] == true) then ok = false end
	end
	out(('swiftblade [%d pip(s), %s]: max haste level %s, bonuses seen in 12 s {%s} (expect %s) -> %s'):format(pips,
		label, tostring(S.swiftLevel), table.concat(list, ', '), expect and ('MOHAS%d%d'):format(expect, expect) or 'none',
		ok and 'OK' or 'MISMATCH'))
	S.swiftSeen, S.swiftLevel = nil, nil
end
local function swiftSteps(at, advance)
	at(0, function()
		local ok, n = pcall(function() return EEex_Sprite_GetStat(P(0), 93) end)
		out(('swiftblade: SWIFTBLADE stat now %s, IEX_HASTE_LEVEL id %d'):format(tostring(ok and n), id('IEX_HASTE_LEVEL')))
	end)
	advance(1)
	for pips = 1, 3 do
		local CASES = {
			{ 'SR Haste SPWI305', function() cast('SPWI305') end, pips },
			{ 'Offensive Spin SPCL521', function() cast('SPCL521') end, pips },
			{ 'IXMOVE opcode 16 p2=2 only', function() cast('IXMOVE') end, nil },
		}
		at(0, function()
			swiftClear()
			apply(P(0), { effectID = 233, effectAmount = pips, dwFlags = 93, durationType = 1 })
		end)
		at(1.5, function()
			local ok, n = pcall(function() return EEex_Sprite_GetStat(P(0), 93) end)
			out(('swiftblade: SWIFTBLADE = %s'):format(tostring(ok and n)))
		end)
		advance(2)
		for _, c in ipairs(CASES) do
			at(0, function() swiftClear() S.swiftSeen, S.swiftLevel = nil, nil end)
			at(1, c[2])
			for k = 2, 12 do at(1 + k, swiftSample) end
			at(14, function() swiftRead(pips, c[1], c[3]) end)
			advance(15)
		end
	end
end

-- ===== extended stats in engine stat reads =====

local function cond(sp, text)
	local ok, r = pcall(EEex_Trigger_EvalConditionalStringAsAIBase, text, sp)
	if not ok then return 'error ' .. tostring(r) end
	return r and true or false
end
local function condCheck(label, sp, text, expect)
	local r = cond(sp, text)
	out(('stats [%s] %s -> %s, expect %s -> %s'):format(label, text, tostring(r), tostring(expect),
		r == expect and 'OK' or 'MISMATCH'))
end
local function rawStat(label, sp, sid, expect)
	local ok, v = pcall(IEX_GetStat, sp.m_derivedStats, sid)
	v = ok and v or ('error ' .. tostring(v))
	out(('stats [%s] IEX_GetStat(m_derivedStats, %d) -> %s, expect %s -> %s'):format(label, sid, tostring(v),
		tostring(expect), v == expect and 'OK' or 'MISMATCH'))
end
local STAT_NAME = 'IEX_SPELL_MIN_RANGE'
local function statsRead(label, v)
	local p1, sid = P(0), id(STAT_NAME)
	condCheck(label, p1, ('CheckStat(Myself,%d,%d)'):format(v, sid), true)
	condCheck(label, p1, ('CheckStat(Myself,%d,%d)'):format(v + 1, sid), false)
	condCheck(label, p1, ('CheckStatGT(Myself,%d,%d)'):format(v - 1, sid), true)
	condCheck(label, p1, ('CheckStatGT(Myself,%d,%d)'):format(v, sid), false)
	condCheck(label, p1, ('CheckStatLT(Myself,%d,%d)'):format(v + 1, sid), true)
	condCheck(label, p1, ('CheckStatLT(Myself,%d,%d)'):format(v, sid), false)
	condCheck(label, p1, ('CheckStat(Myself,%d,%s)'):format(v, STAT_NAME), true)
	if P(1) then condCheck(label, P(1), ('CheckStat(Player1,%d,%d)'):format(v, sid), true) end
	rawStat(label, p1, sid, v)
end
local function statsControls()
	local p1, p2 = P(0), P(1)
	local level = tonumber(getStat(p1, 34)) or -1
	condCheck('vanilla', p1, ('CheckStat(Myself,%d,34)'):format(level), true)
	condCheck('vanilla', p1, ('CheckStatGT(Myself,%d,34)'):format(level), false)
	rawStat('vanilla', p1, 34, level)
	for _, sid in ipairs({ 5000, 32000, -5 }) do
		condCheck('undefined id', p1, ('CheckStat(Myself,0,%d)'):format(sid), true)
		condCheck('undefined id', p1, ('CheckStatGT(Myself,0,%d)'):format(sid), false)
	end
	if p2 then condCheck('Player2, no effect', p2, ('CheckStat(Myself,0,%d)'):format(id(STAT_NAME)), true) end
end
local function statsSteps(at, advance)
	at(0, function() out(('stats: %s = %d'):format(STAT_NAME, id(STAT_NAME))) statsControls() statsRead('no effect', 0) end)
	at(1, function() stat(P(0), STAT_NAME, 7, 4) end)
	at(2, function() statsRead('opcode 401 = 7', 7) if P(1) then condCheck('Player2, no effect', P(1),
		('CheckStat(Myself,0,%d)'):format(id(STAT_NAME)), true) end end)
	at(7, function() statsRead('after the effect', 0) end)
	advance(9)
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
	local t = 15
	local function at(dt, fn) STEPS[#STEPS + 1] = { t + dt, fn } end
	if HST_ONLY == 'meta' then
		metaSteps(at, function(n) t = t + n end)
		at(0, finish)
		return
	end
	if HST_ONLY == 'swiftblade' then
		swiftSteps(at, function(n) t = t + n end)
		at(0, finish)
		return
	end
	statsSteps(at, function(n) t = t + n end)
	if HST_ONLY == 'stats' then
		at(0, finish)
		return
	end
	-- haste
	at(0, function() hasteRead('nothing', 0) end)
	at(1, function() op16(0) end) at(2.5, function() hasteRead('op16 p2=0', 1) end)
	at(3, function() splprot('hasted', 1) end) at(4, splprotEnd)
	at(9, function() hasteRead('after op16 p2=0', 0) splprot('not hasted', 0) end) at(10, splprotEnd)
	at(11, function() op16(2) end) at(12.5, function() hasteRead('op16 p2=2 (movement only)', 0) end)
	at(19, function() op16(1) end) at(20.5, function() hasteRead('op16 p2=1', 2) end)
	at(27, function() cast('SPWI305') end) at(28.5, function() hasteRead('SR-style SPWI305 (no op16)', 1) end)
	at(35, function() cast('SPWI613') end) at(36.5, function() hasteRead('SR-style SPWI613 (no op16)', 2) end)
	at(43, function() hasteRead('after SPWI613', 0) end)
	at(44, function() cast('SPCL521') end) at(45.5, function() hasteRead('SPCL521 Offensive Spin (game file, no op16)', 1) end)
	t = t + 47
	-- effect dice
	for i = 1, #DICE do
		local idx = i
		at(0, function() pcall(DICE[idx][2]) end)
		at(1, function() diceRun(idx) end)
		t = t + 6
	end
	-- Player1's luck (6 in this save) moves every die toward its max: cancel it for the heal and weapon phases
	-- (opcode 22 mode 0, timed: a bonus of minus the current luck), so the means match plain dice.
	at(0, function()
		local luck = tonumber(getStat(P(0), 32)) or 0
		if luck ~= 0 then apply(P(0), { effectID = 22, effectAmount = -luck, dwFlags = 0, durationType = 0, duration = 300 }) end
	end)
	t = t + 1
	at(0, function() healRun('no stat', '~45.0') end)
	at(1, function() stat(P(0), 'IEX_SPELL_DICE_ADVANTAGE', 1, 4) end)
	at(2, function() healRun('IEX_SPELL_DICE_ADVANTAGE 1', '~49.7') end)
	t = t + 7
	at(0, function() apply(S.orc, { effectID = 166, effectAmount = 100, dwFlags = 1, durationType = 0, duration = 20 }) end)
	at(1, function() penRun('magic resistance 100, no penetration', 0) end)
	at(2, function() stat(P(0), 'IEX_SPELL_PENETRATION', 100, 4) end)
	at(3, function() penRun('IEX_SPELL_PENETRATION 100', 20) end)
	t = t + 8
	-- weapon
	for i = 1, #WEAPON do
		local idx = i
		at(0, function() weaponStart(idx) end)
		at(WEAPON_LEN, function() weaponEnd(idx) end)
		t = t + WEAPON_LEN + 3
	end
	-- silence / spell failure
	at(0, function()
		apply(P(0), { effectID = 38, durationType = 0, duration = 12 })
		apply(P(0), { effectID = 60, effectAmount = 50, dwFlags = 0, durationType = 0, duration = 12 })
	end)
	at(1.5, function() passRead('silence + 50 failure') end)
	at(2, function() stat(P(0), 'IEX_IGNORE_SILENCE', 1, 8) stat(P(0), 'IEX_IGNORE_SPELL_FAILURE', 30, 8) end)
	at(3.5, function() passRead('IEX_IGNORE_SILENCE 1, IEX_IGNORE_SPELL_FAILURE 30 (expect still silenced, 20)') end)
	t = t + 14
	metaSteps(at, function(n) t = t + n end)
	at(0, finish)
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

function HST_Tick()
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
	if not Infinity_IsMenuOnStack('HST_TICK') then Infinity_PushMenu('HST_TICK') end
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
	pcall(EEex_Menu_LoadFile, 'HST')
	wrapGlobal('getTitle', tickStart)
	wrapGlobal('getLoadMenuTitle', tickLoad)
	S.mainAt = Infinity_GetClockTicks()
	S.status('main file loaded')
end) end)

pcall(EEex_GameState_AddInitializedListener, function() pcall(enterWorld, 'initialized') end)

S.status('probe loaded')
