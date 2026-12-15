--[[
Opcode 406 / 407 probe (tools/op406test; docs/OP406_407.md). Our own code. Loads a save, then (OPT.MODE):
 world
  A  MEETHREO (OlvynSpells) cast on Player1 by opcode 146: its 407 effect (timing 10, 3 ticks) ends, MEUNSTUC is cast.
  B  MEPERMLS: its 407 effect has probability 100-100 in the file (never applied, IEX or not); then a 407 effect
     with MEPERMLS's resource MEPERMLU applied directly: MEPERMLU is cast when it ends.
  C  dispel: a dispellable 407 effect (marker spell IEXT407M, 300 s) and opcode 58: the marker is cast.
  D  expiry: a 407 effect of 2 s: the marker is cast when it ends.
  E  removal by opcode 321 (by the effect's source resource): the marker is cast.
  F  MEGHOWLK: its 407 effect casts MEGHOWST, which casts itself again every second (its own opcode 146, timing 4):
     casts counted for 8 s (bounded, no crash), then both are removed (opcode 321).
  G  406: Player1 moved to OPT.X, OPT.Y (default: where it stands), Player2 just in front of it (OPT.P2DX, OPT.P2DY: offset, default 10, 25); MEWI352D (flight,
     406 p2=0 for 66 s) cast on Player1: screenshots before / during / after (the runner presses Print on "SHOT").
  H  a 407 effect (marker, 40 s) on Player1, then SaveGame(9) for the reload run.
 reload (the save written by H)
  I  after loading: the 407 effect is there and nothing was cast while loading.
  J  the same save is loaded again from the running game (options screen): still nothing cast while unloading.
  K  the effect then ends normally: the marker is cast once.
Output: IEX/op406test_out.txt (PASS / FAIL / NOTE lines), status in IEX/op406test_status.txt. Boot: F11 from the runner.
Only H saves (SaveGame(9), the test's own Documents folder).
--]]

OPT = OPT or {}
local S = OPT
S.MODE = S.MODE or 'world'
S.SAVE = S.SAVE or (S.MODE == 'reload' and 'OPRELOAD' or 'OPTEST')
S.lines = S.lines or {}
S.state = S.state or 'boot'
S.ticks = 0
S.pass, S.fail = S.pass or 0, S.fail or 0
local MARK = 'IEXT407M'

local function writeFile(name, text)
	if IEX_WriteFile then return IEX_WriteFile(name, text) end
	return false
end
function S.status(s)
	if IEX_Log then pcall(IEX_Log, '[OPT] ' .. tostring(s)) end
	pcall(writeFile, 'op406test_status.txt', tostring(s) .. '\n')
end
function S.flush() pcall(writeFile, 'op406test_out.txt', table.concat(S.lines, '\n') .. '\n') end
local function out(s) S.lines[#S.lines + 1] = s pcall(IEX_Log, '[OPT] ' .. s) S.flush() end
local function check(what, ok, detail)
	if ok then S.pass = S.pass + 1 else S.fail = S.fail + 1 end
	out(('%s %s%s'):format(ok and 'PASS' or 'FAIL', what, detail and (' (' .. detail .. ')') or ''))
end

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
local function cast(sp, spell, level)  -- opcode 146 mode 2: cast at once at `level`
	apply(sp, { effectID = 146, res = spell, effectAmount = level or 10, dwFlags = 2, durationType = 1 })
end
local function removeBySource(sp, res) apply(sp, { effectID = 321, res = res, durationType = 1 }) end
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
local function eachEffect(sp, fn)
	for _, list in ipairs({ sp.m_timedEffectList, sp.m_equipedEffectList }) do IEX_IterateList(list, fn) end
end
local function countEffects(sp, pred)
	local n = 0
	pcall(eachEffect, sp, function(e) if pred(e) then n = n + 1 end end)
	return n
end
local function fromSource(sp, res)
	return countEffects(sp, function(e) return e.m_sourceRes:get():upper() == res end)
end
local function op407s(sp, res)
	return countEffects(sp, function(e) return e.m_effectId == 407 and (not res or e.m_res:get():upper() == res) end)
end
local function info7() local ok, t = pcall(IEX_Op407Info) return ok and t or { cast = -1, queued = -1, dropped = -1, last = '?' } end
local function info6(sp) local ok, t = pcall(IEX_Op406Info, sp) return ok and t or {} end
local function fmt(t)
	local keys = {}
	for k in pairs(t) do keys[#keys + 1] = k end
	table.sort(keys)
	local parts = {}
	for _, k in ipairs(keys) do parts[#parts + 1] = k .. '=' .. tostring(t[k]) end
	return table.concat(parts, ' ')
end
local function pos(sp) local ok, x, y = pcall(function() return sp.m_pos.x, sp.m_pos.y end) return ok and x or -1, ok and y or -1 end
local function areaRes() local ok, r = pcall(function() return P(0).m_pArea.m_resref:get() end) return ok and r or '?' end
local function shot(label) S.shots = (S.shots or 0) + 1 S.status(('SHOT %d %s'):format(S.shots, label)) out('screenshot ' .. S.shots .. ': ' .. label) end

local function finish()
	out(('end: %d PASS, %d FAIL; op407 %s; op406 %s'):format(S.pass, S.fail, fmt(info7()), fmt(info6())))
	S.flush()
	S.status('DONE ' .. S.pass .. ' pass ' .. S.fail .. ' fail')
	S.state = 'done'
end

local STEPS
local function at(t, fn) STEPS[#STEPS + 1] = { t, fn } end

local function worldSteps()
	local t = 1
	local function after(dt, fn) t = t + dt at(t, fn) end
	local c = {}
	after(0, function()
		unpause()
		out(('area %s; party %s'):format(areaRes(), (function()
			local s = {}
			for i = 0, 5 do if P(i) then s[#s + 1] = ('%d %s id=%d at %d,%d'):format(i, name(P(i)), P(i).m_id, pos(P(i))) end end
			return table.concat(s, '; ')
		end)()))
		for i = 0, 5 do
			if P(i) then
				apply(P(i), { effectID = 208, effectAmount = 1, durationType = 0, duration = 3000 })  -- min HP 1
				for level = 0, 7 do pcall(IEX_SetScriptLevelResRef, P(i), level, '') end
			end
		end
		out('op407 at start: ' .. fmt(info7()))
	end)
	if S.CASES ~= 'eeex' then -- A to G (OPT_CASES=eeex runs only the EEex 1.3.1 cases L to W, then H)
	-- A: MEETHREO -> MEUNSTUC
	after(1, function() c.a = info7().cast cast(P(0), 'MEETHREO') end)
	after(2, function()
		local i = info7()
		check('A MEETHREO: its 407 effect ended and cast MEUNSTUC (MEUNSTUC itself leaves no lasting effect)', i.cast > c.a and i.last == 'MEUNSTUC' and op407s(P(0)) == 0,
			('casts %d -> %d, last %s, MEUNSTUC effects %d, 407 left %d'):format(c.a, i.cast, i.last, fromSource(P(0), 'MEUNSTUC'), op407s(P(0))))
	end)
	-- B: MEPERMLS / MEPERMLU
	after(1, function() c.b = info7().cast cast(P(0), 'MEPERMLS') end)
	after(1, function()
		out(('NOTE B MEPERMLS: 407 effects on Player1 right after the cast: %d (the file gives it probability 100-100: never applied)'):format(op407s(P(0), 'MEPERMLU')))
		c.b2 = info7().cast
		apply(P(0), { effectID = 407, res = 'MEPERMLU', effectAmount = 1, dwFlags = 2, durationType = 10, duration = 3 })
	end)
	after(2, function()
		local i = info7()
		check('B MEPERMLS resource: 407 MEPERMLU ended and cast MEPERMLU', i.cast > c.b2 and fromSource(P(0), 'MEPERMLU') > 0,
			('casts %d -> %d, last %s, MEPERMLU effects %d'):format(c.b2, i.cast, i.last, fromSource(P(0), 'MEPERMLU')))
		removeBySource(P(0), 'MEPERMLU')
	end)
	-- C: dispel
	after(1, function()
		removeBySource(P(0), MARK)
		apply(P(0), { effectID = 407, res = MARK, durationType = 0, duration = 300, m_flags = 1 })
	end)
	after(1, function()
		c.c = info7().cast
		out(('C before dispel: 407 effects %d, marker %d'):format(op407s(P(0), MARK), fromSource(P(0), MARK)))
		apply(P(0), { effectID = 58, dwFlags = 0, durationType = 1 })
	end)
	after(2, function()
		local i = info7()
		check('C dispel magic removes the 407 effect and the spell is cast', op407s(P(0), MARK) == 0 and fromSource(P(0), MARK) > 0 and i.cast == c.c + 1,
			('casts %d -> %d, marker %d'):format(c.c, i.cast, fromSource(P(0), MARK)))
		removeBySource(P(0), MARK)
	end)
	-- D: expiry
	after(1, function()
		c.d = info7().cast
		apply(P(0), { effectID = 407, res = MARK, durationType = 0, duration = 2 })
	end)
	after(1, function() c.d1 = fromSource(P(0), MARK) end)
	after(3, function()
		local i = info7()
		check('D duration ends: spell cast once, not before', c.d1 == 0 and fromSource(P(0), MARK) > 0 and i.cast == c.d + 1,
			('marker at 1 s %d, after %d; casts %d -> %d'):format(c.d1, fromSource(P(0), MARK), c.d, i.cast))
		removeBySource(P(0), MARK)
	end)
	-- E: removal by opcode 321
	after(1, function()
		c.e = info7().cast
		apply(P(0), { effectID = 407, res = MARK, durationType = 0, duration = 300, m_sourceRes = 'IEXT407S' })
	end)
	after(1, function() c.e1 = op407s(P(0), MARK) removeBySource(P(0), 'IEXT407S') end)
	after(2, function()
		local i = info7()
		check('E opcode 321 removes the 407 effect and the spell is cast', c.e1 == 1 and op407s(P(0), MARK) == 0 and fromSource(P(0), MARK) > 0 and i.cast == c.e + 1,
			('407 before %d after %d; marker %d; casts %d -> %d'):format(c.e1, op407s(P(0), MARK), fromSource(P(0), MARK), c.e, i.cast))
		removeBySource(P(0), MARK)
	end)
	-- F: MEGHOWLK / MEGHOWST loop
	after(1, function() c.f = info7() cast(P(0), 'MEGHOWLK') c.fs = {} end)
	for k = 1, 8 do after(1, function() c.fs[#c.fs + 1] = info7().cast end) end
	after(0, function()
		local i = info7()
		local per, maxPer, prev = {}, 0, c.f.cast
		for _, n in ipairs(c.fs) do per[#per + 1] = n - prev maxPer = math.max(maxPer, n - prev) prev = n end
		out('F casts per second: ' .. table.concat(per, ' ') .. '; dropped by the loop guard ' .. (i.dropped - c.f.dropped))
		check('F MEGHOWLK/MEGHOWST loop: running, bounded, no crash', i.cast > c.f.cast and maxPer <= 30,
			('casts %d in 8 s, at most %d per second, last %s'):format(i.cast - c.f.cast, maxPer, i.last))
		removeBySource(P(0), 'MEGHOWST')
		removeBySource(P(0), 'MEGHOWLK')
	end)
	after(3, function() c.f2 = info7().cast end)
	after(3, function() out(('F after removal: casts in 3 s %d'):format(info7().cast - c.f2)) end)
	-- G: 406
	after(1, function()
		local x, y = pos(P(0))
		c.gx, c.gy = S.X or x, S.Y or y
		instant(('JumpToPoint([%d.%d])'):format(c.gx, c.gy), P(0))
		if P(1) then instant(('JumpToPoint([%d.%d])'):format(c.gx + (OPT.P2DX or 10), c.gy + (OPT.P2DY or 25)), P(1)) end
		instant('MoveViewObject(Player1,INSTANT)', P(0))
	end)
	after(2, function()
		instant('MoveViewObject(Player1,INSTANT)', P(0))
		local x, y = pos(P(0))
		out(('G Player1 at %d,%d (asked %d,%d), Player2 at %d,%d'):format(x, y, c.gx, c.gy, pos(P(1))))
		pcall(function() worldScreen:TogglePauseGame(true) end)
		shot('406 before')
	end)
	after(2, function() unpause() cast(P(0), 'MEWI352D') end)
	after(2, function()
		local i = info6(P(0))
		check('G MEWI352D: Player1 drawn as flying', i.flying == true and i.hooked == true, fmt(i))
		pcall(function() worldScreen:TogglePauseGame(true) end)
		shot('406 during')
	end)
	after(2, function() unpause() c.g = info6(P(0)) end)
	after(4, function()
		local i = info6(P(0))
		check('G render override draws it late and unclipped', i.drawnLate > (c.g.drawnLate or 0) - 1 and i.drawnLate > 0,
			('drawnLate %s clipsSkipped %s'):format(tostring(i.drawnLate), tostring(i.clipsSkipped)))
	end)
	after(66, function()  -- MEWI352D: 66 s
		local i = info6(P(0))
		check('G after the duration: drawn normally again', i.flying == false and op407s(P(0)) >= 0 and countEffects(P(0), function(e) return e.m_effectId == 406 end) == 0, fmt(i))
		pcall(function() worldScreen:TogglePauseGame(true) end)
		shot('406 after')
	end)
	end -- A to G
	-- EEex 1.3.1 opcode changes (docs/EEEX_OPCODE_PARITY.md): one case per element added by IEX.
	local function ei() local ok, t = pcall(IEX_EeexOpcodeInfo) return ok and t or {} end
	local function bar()
		local a = EEex_Actionbar_GetArray()
		local t = {}
		for i = 0, 11 do t[i] = a and a.m_buttonTypes:get(i) or -1 end
		return t
	end
	local function barStr(b) local t = {} for i = 0, 11 do t[#t + 1] = tostring(b[i]) end return table.concat(t, ' ') end
	local function has(b, k) for i = 0, 11 do if b[i] == k then return true end end return false end
	local function trig(s, sp)
		local ok, r = pcall(EEex_Trigger_EvalConditionalStringAsAIBase, s, sp)
		return ok and r and true or false
	end
	local function cnt(sp, op, pred) return countEffects(sp, function(e) return e.m_effectId == op and (not pred or pred(e)) end) end
	-- L: 404 / 405 on Player1's own class bar
	after(1, function()
		unpause()
		pcall(Infinity_OnPortraitLClick, 1) pcall(Infinity_OnPortraitLClick, 0)
	end)
	after(1, function()
		c.bar0 = bar()
		c.state0 = EEex_Actionbar_GetState()
		out(('L bar of Player1 (state %d): %s'):format(c.state0, barStr(c.bar0)))
		apply(P(0), { effectID = 404, effectAmount = 7, dwFlags = 11, durationType = 0, duration = 60, m_sourceRes = 'IEXT404' })
	end)
	after(1, function()
		local b = bar()
		check('L 404: every Guard (7) becomes Stealth (11) while active', has(c.bar0, 7) and not has(b, 7) and has(b, 11),
			('state %d: %s'):format(EEex_Actionbar_GetState(), barStr(b)))
		apply(P(0), { effectID = 405, effectAmount = 3, dwFlags = 13, special = -1, durationType = 0, duration = 60, m_sourceRes = 'IEXT404' })
	end)
	after(1, function()
		local b = bar()
		check('L 405 (special -1): button 3 becomes Turn Undead (13) on the class bar', b[3] == 13, barStr(b))
		removeBySource(P(0), 'IEXT404')
	end)
	after(1, function()
		local b = bar()
		check('L 404/405 removed: the bar is back to its default', barStr(b) == barStr(c.bar0), barStr(b))
	end)
	-- M: 146 / 148, special bit 0 with parameter 2 = 0: SpellNoDec / SpellPointNoDec
	after(1, function()
		removeBySource(P(0), MARK)
		c.m0 = ei().noDec or 0
		apply(P(0), { effectID = 146, res = MARK, effectAmount = 1, dwFlags = 0, special = 1, durationType = 1 })
	end)
	after(4, function()
		local i = ei()
		check('M 146 special 1: the queued action is SpellNoDec and the spell is cast', (i.noDec or 0) == c.m0 + 1 and fromSource(P(0), MARK) > 0,
			('noDec %s -> %s, marker %d'):format(c.m0, tostring(i.noDec), fromSource(P(0), MARK)))
		removeBySource(P(0), MARK)
		local x, y = pos(P(0))
		apply(P(0), { effectID = 148, res = MARK, effectAmount = 1, dwFlags = 0, special = 1, durationType = 1, targetX = x, targetY = y })
	end)
	after(4, function()
		local i = ei()
		check('M 148 special 1: the queued action is SpellPointNoDec', (i.noDec or 0) == c.m0 + 2, ('noDec %s'):format(tostring(i.noDec)))
		c.m1 = i.noDec or 0
		removeBySource(P(0), MARK)
		apply(P(0), { effectID = 146, res = MARK, effectAmount = 1, dwFlags = 0, durationType = 1 })
	end)
	after(4, function()
		local i = ei()
		check('M 146 special 0: ForceSpell as before (not rewritten), spell cast', (i.noDec or 0) == c.m1 and fromSource(P(0), MARK) > 0,
			('noDec %s, marker %d'):format(tostring(i.noDec), fromSource(P(0), MARK)))
		removeBySource(P(0), MARK)
	end)
	-- N: 219 parameter 3
	after(1, function()
		c.n0 = ei().protection or 0
		apply(P(0), { effectID = 219, effectAmount = 255, dwFlags = 2, durationType = 0, duration = 20 })
	end)
	after(1, function()
		c.n1 = ei().protection or 0
		apply(P(0), { effectID = 219, effectAmount = 255, dwFlags = 2, effectAmount2 = 5, durationType = 0, duration = 20 })
	end)
	after(1, function()
		local n2 = ei().protection or 0
		check('N 219: parameter 3 = 5 replaces the bonus 2, parameter 3 = 0 keeps it', c.n1 == c.n0 and n2 >= c.n1 + 1,
			('rewritten entries %d -> %d -> %d'):format(c.n0, c.n1, n2))
	end)
	-- O: 280 parameter 1 = 100 (forced surge number: text only, spell cast normally), special 1 (no text, no visual)
	after(1, function()
		removeBySource(P(0), MARK)
		c.o0 = ei()
		apply(P(0), { effectID = 280, effectAmount = 100, dwFlags = 1, special = 1, durationType = 0, duration = 30, m_sourceRes = 'IEXT280' })
		queue('ForceSpellRES("IEXT407M",Myself)', P(0))
	end)
	after(5, function()
		local i = ei()
		check('O 280: surge number forced to parameter 1 and shown quietly; the spell is still cast',
			(i.surgeForced or 0) > (c.o0.surgeForced or 0) and (i.surgeQuiet or 0) > (c.o0.surgeQuiet or 0) and fromSource(P(0), MARK) > 0,
			('forced %s -> %s, quiet %s -> %s, marker %d, 215 effects %d'):format(tostring(c.o0.surgeForced), tostring(i.surgeForced),
				tostring(c.o0.surgeQuiet), tostring(i.surgeQuiet), fromSource(P(0), MARK), cnt(P(0), 215)))
		check('O 280 special: no surge visual effect (opcode 215) on the caster', cnt(P(0), 215) == 0, ('215 effects %d'):format(cnt(P(0), 215)))
		removeBySource(P(0), 'IEXT280')
		removeBySource(P(0), MARK)
	end)
	-- P: 319 powers 2 / 3 (SPLPROT): amulets IEXT319A (2, row 5 HUMANOID), B (3, row 5), C (3, row 6 !HUMANOID)
	after(1, function()
		for _, r in ipairs({ 'IEXT319A', 'IEXT319B', 'IEXT319C' }) do instant(('CreateItem("%s",0,0,0)'):format(r), P(0)) end
	end)
	after(1, function()
		local a, b, cc = IEX_TestItemUsable(P(0), 'IEXT319A'), IEX_TestItemUsable(P(0), 'IEXT319B'), IEX_TestItemUsable(P(0), 'IEXT319C')
		check('P 319 power 2 row HUMANOID: not usable by a human', a == false, tostring(a))
		check('P 319 power 3 row HUMANOID: usable by a human', b == true, tostring(b))
		check('P 319 power 3 row !HUMANOID: not usable by a human', cc == false, ('%s; usability checks %s'):format(tostring(cc), tostring(ei().usability)))
		for _, r in ipairs({ 'IEXT319A', 'IEXT319B', 'IEXT319C' }) do instant(('DestroyItem("%s")'):format(r), P(0)) end
	end)
	-- Q: 326 special 1 swaps source and target for SPLPROT (row 3: STAT(RESISTFIRE) >= 100; Player2 the source has it)
	after(1, function()
		removeBySource(P(0), MARK)
		apply(P(1), { effectID = 30, effectAmount = 100, dwFlags = 1, durationType = 0, duration = 30, m_sourceRes = 'IEXT326' })
	end)
	after(1, function()
		apply(P(0), { effectID = 326, res = MARK, effectAmount = 0, dwFlags = 3, durationType = 1, sourceID = P(1).m_id })
	end)
	after(2, function()
		c.q0 = fromSource(P(0), MARK)
		out(('Q fire resistance: Player1 %s, Player2 %s'):format(tostring(EEex_Sprite_GetStat(P(0), 14)), tostring(EEex_Sprite_GetStat(P(1), 14))))
		removeBySource(P(0), MARK)
		apply(P(0), { effectID = 326, res = MARK, effectAmount = 0, dwFlags = 3, special = 1, durationType = 1, sourceID = P(1).m_id })
	end)
	after(2, function()
		local q1 = fromSource(P(0), MARK)
		check('Q 326: special 0 tests the target (no fire resistance: nothing), special 1 tests the source (cast on the target)', c.q0 == 0 and q1 > 0 and fromSource(P(1), MARK) == 0,
			('special 0 marker %d, special 1 marker %d, swaps %s'):format(c.q0, q1, tostring(ei().splprotSwap)))
		removeBySource(P(0), MARK)
		removeBySource(P(1), 'IEXT326')
	end)
	-- R: 333 parameter 3 bit 0: the copies for the next hits carry no save
	after(1, function()
		apply(P(0), { effectID = 333, res = MARK, effectAmount = 3, special = 3, savingThrow = 1, saveMod = -40, durationType = 1, m_sourceRes = 'IEXT333A' })
		apply(P(0), { effectID = 333, res = MARK, effectAmount = 3, special = 3, savingThrow = 1, saveMod = -40, effectAmount2 = 1, durationType = 1, m_sourceRes = 'IEXT333B' })
	end)
	after(1, function()
		local plain = cnt(P(0), 333, function(e) return e.m_sourceRes:get():upper() == 'IEXT333A' and e.m_savingThrow % 32 ~= 0 end)
		local once = cnt(P(0), 333, function(e) return e.m_sourceRes:get():upper() == 'IEXT333B' end)
		local onceNoSave = cnt(P(0), 333, function(e) return e.m_sourceRes:get():upper() == 'IEXT333B' and e.m_savingThrow % 32 == 0 end)
		check('R 333: with parameter 3 bit 0 the next hit has no save, without it keeps its save', plain > 0 and once > 0 and onceNoSave == once,
			('plain copies with save %d; param3 copies %d, without save %d'):format(plain, once, onceNoSave))
		removeBySource(P(0), 'IEXT333A') removeBySource(P(0), 'IEXT333B')
	end)
	-- S: saving throw bit 23 passes opcode 101
	after(1, function()
		removeBySource(P(0), MARK)
		apply(P(0), { effectID = 101, dwFlags = 142, durationType = 0, duration = 30, m_sourceRes = 'IEXT101' })
	end)
	after(1, function()
		apply(P(0), { effectID = 142, dwFlags = 77, durationType = 0, duration = 20, m_sourceRes = 'IEXT101A' })
		apply(P(0), { effectID = 142, dwFlags = 78, savingThrow = 0x800000, durationType = 0, duration = 20, m_sourceRes = 'IEXT101B' })
	end)
	after(1, function()
		local blocked = cnt(P(0), 142, function(e) return e.m_dWFlags == 77 end)
		local passed = cnt(P(0), 142, function(e) return e.m_dWFlags == 78 end)
		check('S save bit 23: passes opcode 101, without it the effect is stopped', blocked == 0 and passed == 1,
			('without bit %d, with bit %d, bypasses %s'):format(blocked, passed, tostring(ei().bypass101)))
		removeBySource(P(0), 'IEXT101') removeBySource(P(0), 'IEXT101B')
	end)
	-- T: 319 power 3 description line under "Usable by" (IEXT319A power 2, IEXT319B power 3, both with a line)
	after(1, function()
		for _, r in ipairs({ 'IEXT319A', 'IEXT319B' }) do instant(('CreateItem("%s",0,0,0)'):format(r), P(0)) end
	end)
	after(1, function()
		local a, b = IEX_TestUsabilityText(P(0), 'IEXT319A'), IEX_TestUsabilityText(P(0), 'IEXT319B')
		local function one(t) return tostring(t):gsub('\n', ' | ') end
		out('T texts: A [' .. one(a) .. '] B [' .. one(b) .. ']')
		check('T 319 power 2: its line under "Not usable by"', type(a) == 'string' and a:find('^Not') ~= nil, one(a))
		check('T 319 power 3: its line under "Usable by"', type(b) == 'string' and b ~= '' and b:find('^Not') == nil, one(b))
		for _, r in ipairs({ 'IEXT319A', 'IEXT319B' }) do instant(('DestroyItem("%s")'):format(r), P(0)) end
	end)
	-- U / V / W: Player1 attacks a sleeping Player2 (opcode 39), +20 to hit (opcode 54)
	local function hp(sp) local ok, v = pcall(function() return sp.m_baseStats.m_hitPoints end) return ok and v or -1 end
	local function icons(sp, n) return cnt(sp, 142, function(e) return e.m_dWFlags == n end) end
	local function selected(sp) local ok, v = pcall(function() return sp.m_equipment.m_selectedWeapon end) return ok and v or -1 end
	local function attack() queue('Attack(Player2)', P(0)) end
	local function stop() instant('ClearActions(Myself)', P(0)) end
	after(1, function()
		removeBySource(P(0), MARK)
		apply(P(1), { effectID = 39, dwFlags = 1, durationType = 0, duration = 200, m_sourceRes = 'IEXTSLEEP' })
		apply(P(0), { effectID = 54, effectAmount = 20, durationType = 0, duration = 200, m_sourceRes = 'IEXTSLEEP' })
		apply(P(1), { effectID = 120, effectAmount = 10, dwFlags = 0, durationType = 0, duration = 200, m_sourceRes = 'IEXT120' })
		apply(P(0), { effectID = 248, res = 'IEXT248', special = 1, durationType = 0, duration = 200, m_sourceRes = 'IEXT248S' })
		apply(P(0), { effectID = 248, res = 'IEXT24X', durationType = 0, duration = 200, m_sourceRes = 'IEXT248S' })
		apply(P(0), { effectID = 249, res = 'IEXT249', special = 1, durationType = 0, duration = 200, m_sourceRes = 'IEXT248S' })
		c.u0 = ei()
		c.uhp = hp(P(1))
		out(('U Player1 weapon slot %d, Player2 HP %d'):format(selected(P(0)), c.uhp))
		attack()
	end)
	after(9, function()
		stop()
		local i = ei()
		check('U 248 special 1: opcode 120 stops the melee hit but its EFF reaches the target',
			icons(P(1), 81) > 0 and hp(P(1)) == c.uhp and (i.meleeBypass or 0) > (c.u0.meleeBypass or 0),
			('icon 81 %d, HP %d -> %d, melee bypasses %s, slot %d'):format(icons(P(1), 81), c.uhp, hp(P(1)), tostring(i.meleeBypass), selected(P(0))))
		check('U 248 special 0: still stopped by opcode 120', icons(P(1), 83) == 0, ('icon 83 %d'):format(icons(P(1), 83)))
		-- V: a sling and bullets in weapon slot 2 / quiver 1
		instant('CreateItem("SLNG01",0,0,0)', P(0))
		instant('CreateItem("BULL01",40,0,0)', P(0))
	end)
	after(1, function()
		instant('XEquipItem("SLNG01",Myself,36,1)', P(0))
		instant('XEquipItem("BULL01",Myself,11,1)', P(0))
	end)
	after(1, function()
		instant('SelectWeaponAbility(36,0)', P(0))
		c.v0 = ei()
	end)
	after(1, function()
		out(('V Player1 weapon slot %d'):format(selected(P(0))))
		attack()
	end)
	after(9, function()
		stop()
		local i = ei()
		check('V 249 special 1: opcode 120 stops the ranged hit but its EFF reaches the target',
			icons(P(1), 82) > 0 and hp(P(1)) == c.uhp and (i.rangedBypass or 0) > (c.v0.rangedBypass or 0),
			('icon 82 %d, HP %d, ranged bypasses %s, slot %d'):format(icons(P(1), 82), hp(P(1)), tostring(i.rangedBypass), selected(P(0))))
		instant('SelectWeaponAbility(35,0)', P(0))
		instant('DestroyItem("SLNG01")', P(0)) instant('DestroyItem("BULL01")', P(0))
		removeBySource(P(1), 'IEXT120')
		removeBySource(P(0), 'IEXT248S')
		-- W: 342 mode 5, every combat round bitmap -> IEXT342 (all "end of round")
		for idx = 0, 4 do
			apply(P(0), { effectID = 342, effectAmount = idx, dwFlags = 5, res = 'IEXT342', durationType = 0, duration = 200, m_sourceRes = 'IEXT342S' })
		end
	end)
	local function frame() local ok, f = pcall(function() return P(0).m_attackFrame end) return ok and f or -1 end
	local function sample(key)
		for _ = 1, 3 do
			after(2, function()
				c[key] = math.max(c[key] or -1, frame())
				out(('W %s: attack frame %d, HP %d, reads %s'):format(key, frame(), hp(P(1)), tostring(ei().roundReads)))
			end)
		end
	end
	after(1, function()
		c.w0 = ei()
		c.whp = hp(P(1))
		out(('W Player1 weapon slot %d, Player2 HP %d'):format(selected(P(0)), c.whp))
		attack()
	end)
	sample('active')
	after(1, function()
		stop()
		local i = ei()
		check('W 342 mode 5: the round bitmap is the resource (every frame "end of round": the round never advances, no hit)',
			(i.roundReads or 0) > (c.w0.roundReads or 0) and i.roundLast == 15 and c.active <= 1 and hp(P(1)) == c.whp,
			('reads %s -> %s, last frame type %s, highest attack frame %d, HP %d -> %d'):format(tostring(c.w0.roundReads),
				tostring(i.roundReads), tostring(i.roundLast), c.active, c.whp, hp(P(1))))
		removeBySource(P(0), 'IEXT342S')
	end)
	after(1, function()
		c.w2 = ei()
		attack()
	end)
	sample('removed')
	after(1, function()
		stop()
		local i = ei()
		check('W 342 removed: the animation\'s own round bitmap again (the round advances)',
			(i.roundReads or 0) == (c.w2.roundReads or 0) and c.removed > 10,
			('reads %s -> %s, highest attack frame %d'):format(tostring(c.w2.roundReads), tostring(i.roundReads), c.removed))
		removeBySource(P(0), 'IEXTSLEEP') removeBySource(P(1), 'IEXTSLEEP')
		out('EEex opcode counters: ' .. fmt(ei()))
	end)
	-- H: save with a 407 effect
	after(2, function()
		unpause()
		removeBySource(P(0), MARK)
		apply(P(0), { effectID = 407, res = MARK, durationType = 0, duration = 40 })
	end)
	after(1, function()
		out(('H before save: 407 %d, marker %d, op407 %s'):format(op407s(P(0), MARK), fromSource(P(0), MARK), fmt(info7())))
		queue('SaveGame(9)', P(0))
	end)
	after(4, function()
		out(('H after save: 407 %d, marker %d, op407 %s'):format(op407s(P(0), MARK), fromSource(P(0), MARK), fmt(info7())))
		check('H saving does not end the 407 effect', op407s(P(0), MARK) == 1 and fromSource(P(0), MARK) == 0)
		finish()
	end)
end

local function reloadSteps()
	local t = 1
	local function after(dt, fn) t = t + dt at(t, fn) end
	if not S.reloaded then
		after(0, function()
			unpause()
			local i = info7()
			S.firstCast = i.cast
			check('I after loading: 407 effect present, nothing cast while loading', op407s(P(0), MARK) == 1 and fromSource(P(0), MARK) == 0 and i.cast == 0,
				('407 %d, marker %d, op407 %s'):format(op407s(P(0), MARK), fromSource(P(0), MARK), fmt(i)))
		end)
		after(1, function()
			-- As a player does it: F11 (run.sh) opens the options screen, the next F11 its Load. Calling
			-- optionsScreen:LoadGame() with the world screen still active crashes the engine (the game is unloaded
			-- first, then leaving the world screen reads the visible area: CInfinity::GetViewPosition).
			S.reloaded = true
			S.state = 'reloadpending'
			S.status('reloading from the running game')
		end)
		return
	end
	after(0, function()
		unpause()
		local i = info7()
		check('J loading again from the running game: nothing cast while unloading', op407s(P(0), MARK) == 1 and fromSource(P(0), MARK) == 0 and i.cast == 0,
			('407 %d, marker %d, op407 %s'):format(op407s(P(0), MARK), fromSource(P(0), MARK), fmt(i)))
	end)
	for k = 1, 50 do
		after(1, function()
			if S.kDone then return end
			if fromSource(P(0), MARK) > 0 or k == 50 then
				S.kDone = true
				local i = info7()
				check('K the loaded 407 effect ends and casts its spell once', fromSource(P(0), MARK) > 0 and i.cast == 1 and op407s(P(0), MARK) == 0,
					('after %d s: marker %d, op407 %s'):format(k, fromSource(P(0), MARK), fmt(i)))
				finish()
			end
		end)
	end
end

local function tickWorld()
	S.ticks = S.ticks + 1
	local tk = Infinity_GetClockTicks()
	S.t0 = S.t0 or tk
	local elapsed = (tk - S.t0) / 1000
	S.done = S.done or {}
	if not STEPS then
		STEPS = {}
		if S.MODE == 'reload' then reloadSteps() else worldSteps() end
	end
	if S.ticks % 30 == 0 then dismissDialog() end
	for i, st in ipairs(STEPS) do
		if not S.done[i] and elapsed >= st[1] then
			S.done[i] = true
			local ok, err = pcall(st[2])
			if not ok then out('step ' .. st[1] .. ' error: ' .. tostring(err)) end
		end
	end
end

local function pickSave()
	for _, f in ipairs(gameSaves and gameSaves.files or {}) do
		local label = tostring(f.slotName or '') .. '|' .. tostring(f.fileName or '')
		if label:find(S.SAVE, 1, true) then return f.fileName end
	end
end

function OPT_Tick()
	if S.state == 'world' then
		local ok, err = pcall(tickWorld)
		if not ok then S.status('tick error ' .. tostring(err)) end
	elseif S.state == 'reloadscreen' and Infinity_GetClockTicks() - (S.reloadAt or 0) > 2000 then
		local file = pickSave()
		if not file then S.status('save not found (reload)') S.state = 'failed' return false end
		S.state = 'loading'
		STEPS, S.done, S.t0 = nil, nil, nil
		S.status('loading ' .. tostring(file) .. ' (from the game)')
		local ok, err = pcall(function() loadScreen:LoadGame(file) end)
		if not ok then S.status('load error ' .. tostring(err)) end
	end
	return false
end

-- Boot (as tools/summontest) --------------------------------------------------------------------------------

local function tickStart()
	if S.state ~= 'boot' then return end
	S.startFrames = (S.startFrames or 0) + 1
	if S.startFrames == 30 then S.status('start screen ready') end
end
local function tickLoad()
	if S.state == 'reloadscreen' then OPT_Tick() return end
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
	local file = pickSave()
	if not file then S.state = 'failed' S.status('save not found') return end
	S.state = 'loading'
	S.status('loading ' .. tostring(file))
	local ok, err = pcall(function() loadScreen:LoadGame(file) end)
	if not ok then S.status('load error ' .. tostring(err)) end
end
local function enterWorld(via)
	if S.state ~= 'loading' then return end
	S.state = 'world'
	S.status('world (' .. via .. ')')
	if not Infinity_IsMenuOnStack('OPT_TICK') then Infinity_PushMenu('OPT_TICK') end
end

pcall(EEex_Key_AddPressedListener, function(key)
	pcall(function()
		if key ~= EEex_Key_GetFromName('F11') then return end
		if S.state == 'boot' then keyStart()
		elseif S.state == 'loadscreen' then keyLoad()
		elseif S.state == 'reloadpending' then
			S.state = 'reloadoptions'
			local ok, err = pcall(function() e:SelectEngine(optionsScreen) end)
			if not ok then out('NOTE J SelectEngine(optionsScreen) error ' .. tostring(err)) end
		elseif S.state == 'reloadoptions' then
			S.state = 'reloadscreen'
			S.reloadAt = Infinity_GetClockTicks()
			local ok, err = pcall(function() optionsScreen:LoadGame() end)
			if not ok then out('NOTE J optionsScreen:LoadGame error ' .. tostring(err)) end
		elseif S.state == 'reloadscreen' then OPT_Tick()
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
	pcall(EEex_Menu_LoadFile, 'OPT')
	wrapGlobal('getTitle', tickStart)
	wrapGlobal('getLoadMenuTitle', tickLoad)
	S.mainAt = Infinity_GetClockTicks()
	S.status('main file loaded')
end) end)

pcall(EEex_GameState_AddInitializedListener, function() pcall(enterWorld, 'initialized') end)

S.status('probe loaded')
