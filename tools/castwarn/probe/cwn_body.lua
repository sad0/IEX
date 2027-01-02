--[[
Cast Warnings probe (tools/castwarn; docs/CAST_WARNINGS.md, lua/IEX_CastWarnings.lua). Our own code. Loads a save
(Baldur.lua [IEX] 'Cast Warnings' = 1 from the runner), then Player1 casts the test spells of make_res.py on itself
with SpellNoDecRES, one per round: each is queued when the cast counter of the one before has run out (the engine drops a
cast queued earlier). Only Player1's lines count, the party AI may cast too. IEX_DisplayText is wrapped to record the
"Casting ..." lines and a castStart listener counts the cast starts. Then the same with 'Cast Warnings All Innates' = 1, one cast with ForceSpellRES
(not covered: expected 0 cast start), and one with the option off. Each case prints PASS / FAIL.
Output: IEX/castwarn_out.txt, status in IEX/castwarn_status.txt. Boot as tools/dicetest (F11 from the runner).
Never saves.
--]]

CWN = CWN or {}
local S = CWN
S.SAVE = S.SAVE or 'CASTWARN'
S.lines = S.lines or {}
S.state = S.state or 'boot'
S.ticks = 0

local function writeFile(name, text)
	if IEX_WriteFile then return IEX_WriteFile(name, text) end
	return false
end
function S.status(s)
	if IEX_Log then pcall(IEX_Log, '[CWN] ' .. tostring(s)) end
	pcall(writeFile, 'castwarn_status.txt', tostring(s) .. '\n')
end
function S.flush() pcall(writeFile, 'castwarn_out.txt', table.concat(S.lines, '\n') .. '\n') end
local function out(s) S.lines[#S.lines + 1] = s pcall(IEX_Log, '[CWN] ' .. s) S.flush() end

local function P(i) return EEex_Sprite_GetInPortrait(i) end
local function queue(s, sprite) if sprite then pcall(EEex_Action_QueueResponseStringOnAIBase, s, sprite) end end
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
local function str(n) local ok, s = pcall(Infinity_FetchString, n) return ok and s or '?' end
local function gameTime()
	local ok, t = pcall(function() return EngineGlobals.g_pBaldurChitin.m_pObjectGame.m_worldTime.m_gameTime end)
	return ok and tonumber(t) or -1
end
local function curAction()
	local ok, id = pcall(function() return P(0).m_curAction.m_actionID end)
	return ok and tonumber(id) or -1
end
local NAMES = { A = 1000, B = 1001, C = 1002, D = 1003, E = 1004 }

-- ===== recording =====

S.shown, S.starts, S.pass, S.fail = {}, 0, 0, 0
local function setup()
	local orig = IEX_DisplayText
	IEX_DisplayText = function(name, text, ...)
		if type(text) == 'string' and text:find('^Casting ') then S.shown[#S.shown + 1] = tostring(name) .. ': ' .. text end
		return orig(name, text, ...)
	end
	local ok, why = IEX_NativeHook_AddListener('castStart', function(sp, res, ctype)
		if sp and P(0) and sp.m_id == P(0).m_id then S.starts = S.starts + 1 S.startAt = S.startAt or Infinity_GetClockTicks() S.startGame = gameTime() S.lastStart = tostring(res) .. ' type ' .. tostring(ctype) end
	end)
	out(('castStart listener: %s %s'):format(tostring(ok), tostring(why or '')))
	local pts = IEX_NativeHook_Points and IEX_NativeHook_Points() or {}
	local p = pts.castStart or {}
	out(('point castStart: available=%s installed=%s sites=%s why=%s; platform=%s'):format(tostring(p.available),
		tostring(p.installed), tostring(p.sites), tostring(p.why), tostring((IEX_Features or {}).platform)))
	out(('options: Cast Warnings=%s All Innates=%s; listening=%s'):format(tostring(Infinity_GetINIValue('IEX', 'Cast Warnings', -1)),
		tostring(Infinity_GetINIValue('IEX', 'Cast Warnings All Innates', -1)), tostring(IEXCastWarnings and IEXCastWarnings.listening)))
	queue('ClearActions(Myself)', P(0))
end
local function setOption(key, v)
	pcall(Infinity_SetINIValue, 'IEX', key, v)
	pcall(IEXCastWarnings_Refresh)
	out(('option %s = %s (now on=%s allInnates=%s)'):format(key, tostring(v), tostring(IEXCastWarnings.on), tostring(IEXCastWarnings.allInnates)))
end

-- { action, resref, expected line name key or false, expected cast starts }
local CASTS = {
	{ 'SpellNoDecRES', 'SPWI998', 'A', 1, 'wizard' },
	{ 'SpellNoDecRES', 'IXCWPRI', 'B', 1, 'priest' },
	{ 'SpellNoDecRES', 'IXCWINN', 'A', 1, 'innate named as a wizard spell' },
	{ 'SpellNoDecRES', 'IXCWKIT', false, 1, 'other innate, All Innates off' },
	{ 'SpellNoDecRES', 'IXCWSPC', false, 1, 'special spell (type 0)' },
	{ 'SpellNoDecRES', 'IXCWTA', false, 1, 'wizard with its own opcode 139 line' },
	{ 'option', 'Cast Warnings All Innates', 1 },
	{ 'SpellNoDecRES', 'IXCWKIT', 'C', 1, 'other innate, All Innates on' },
	{ 'SpellNoDecRES', 'IXCWSPC', false, 1, 'special spell, All Innates on' },
	{ 'ForceSpellRES', 'SPWI998', false, 0, 'ForceSpellRES: not covered' },
	{ 'option', 'Cast Warnings', 0 },
	{ 'SpellNoDecRES', 'SPWI998', false, 1, 'option off' },
}
local function castStart(i)
	local c = CASTS[i]
	if c[1] == 'option' then setOption(c[2], c[3]) return end
	S.cast = { shown = #S.shown, starts = S.starts, game = gameTime(), actions = {} }
	S.startAt, S.startGame = nil, nil
	queue('ClearActions(Myself)', P(0))
	queue(c[1] .. '("' .. c[2] .. '",Myself)', P(0))
	out(('cast %d: %s %s (%s)'):format(i, c[1], c[2], c[5]))
end
local function castEnd(i)
	local c = CASTS[i]
	if c[1] == 'option' then return end
	local lines, others = {}, {}
	local me = tostring(EEex_Sprite_GetName(P(0))) .. ': '
	for k = S.cast.shown + 1, #S.shown do
		local t = S.shown[k]:sub(1, #me) == me and lines or others
		t[#t + 1] = S.shown[k]
	end
	local starts = S.starts - S.cast.starts
	local want = c[3] and ('Casting ' .. str(NAMES[c[3]]) .. '...') or nil
	local ok = starts == c[4] and (want and #lines == 1 and lines[1]:sub(-#want) == want or (not want and #lines == 0))
	if ok then S.pass = S.pass + 1 else S.fail = S.fail + 1 end
	out(('  %s: cast starts %d (want %d), lines [%s] (want %s)'):format(ok and 'PASS' or 'FAIL', starts, c[4],
		table.concat(lines, ' | '), want and ('"' .. want .. '"') or 'none'))
	out(('    game ticks: queued %s, cast start %s, now %s; trace tick:action/counter/inCasting/sequence(counter) {%s}; other creatures [%s]'):format(tostring(S.cast.game),
		tostring(S.startGame), tostring(gameTime()), table.concat(S.cast.actions, ' '), table.concat(others, ' | ')))
end
local function finish()
	out(('end: %d PASS, %d FAIL'):format(S.pass, S.fail))
	S.flush()
	S.status('DONE ' .. S.pass .. '/' .. (S.pass + S.fail))
end
-- ms: wait for a cast start (longer than a round), time kept after it (the line, a second start, the 2 s casting time),
-- and the whole wait of a case that expects no cast start
local CAST_WAIT, AFTER_START, NO_START_WAIT = 15000, 3000, 9000
local function runCases(now)
	if not S.index then
		if now - S.t0 < 3000 then return end
		setup()
		S.index, S.caseAt = 0, nil
	end
	if S.finished then return end
	if S.caseAt then
		local c = CASTS[S.index]
		if c[1] ~= 'option' then
			-- caster state, one entry per change (the cast counter only when it starts, ends or runs past a round)
			pcall(function()
				local sp, trace = P(0), S.cast.actions
				local n = sp.m_castCounter
				local phase = n < 0 and 'idle' or n < 100 and 'round' or 'over'
				local key = ('%s/%s/%s/%s'):format(tostring(curAction()), phase, tostring(sp.m_bInCasting), tostring(sp.m_nSequence))
				if key ~= S.cast.key then
					S.cast.key = key
					trace[#trace + 1] = ('%d:%s(%d)'):format(gameTime() - S.cast.game, key, n)
				end
			end)
			local wait = c[4] == 0 and NO_START_WAIT or CAST_WAIT
			if now - S.caseAt < wait and not (c[4] > 0 and S.startAt and now - S.startAt >= AFTER_START) then return end
			if not S.cast.ended then S.cast.ended = true castEnd(S.index) end
		end
	elseif now - S.t0 < 5000 then return end
	-- one spell per round: a cast queued while the cast counter runs is dropped by the engine (no cast start at all)
	local nextCase = CASTS[S.index + 1]
	if nextCase and nextCase[1] ~= 'option' and P(0).m_castCounter >= 0 then return end
	S.index = S.index + 1
	if S.index > #CASTS then S.finished = true finish() return end
	S.caseAt = now
	castStart(S.index)
end

local function tickWorld()
	S.ticks = S.ticks + 1
	local tk = Infinity_GetClockTicks()
	S.t0 = S.t0 or tk
	if S.ticks % 30 == 0 then dismissDialog() unpause() end
	local ok, err = pcall(runCases, tk)
	if not ok and S.lastError ~= tostring(err) then S.lastError = tostring(err) out('error: ' .. S.lastError) end
end

function CWN_Tick()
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
	if not Infinity_IsMenuOnStack('CWN_TICK') then Infinity_PushMenu('CWN_TICK') end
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
	pcall(EEex_Menu_LoadFile, 'CWN')
	wrapGlobal('getTitle', tickStart)
	wrapGlobal('getLoadMenuTitle', tickLoad)
	S.mainAt = Infinity_GetClockTicks()
	S.status('main file loaded')
end) end)

pcall(EEex_GameState_AddInitializedListener, function() pcall(enterWorld, 'initialized') end)

S.status('probe loaded')
