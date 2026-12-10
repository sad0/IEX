--[[
Summon limit probe (tools/summontest). Our own code. Loads a save, then:
  celestial  op67 DEVAGOOD 3 times on Player1: SUMMLIMT.2DA CELESTIAL (1) keeps the others out unless Unlimited
             Celestial Summons is on (3).
  party      op67 SKELSU01 (gender SUMMONED) 8 times on Player1, one per second: 5 skeletons, 8 with Unlimited Summons.
  op127      op127 (monster summoning, 12 levels, table 0) on Player1: off = refused (5 already), on = more summons.
  enemy      op67 SKELSU01 6 times on a scriptless immortal ORC01: enemies are never limited (6 either way).
Counts: EEex_Sprite_GetAllOfTypeStringInRange around Player1 with [EA.0.0.0.0.GENDER] specs.
Output: IEX/summontest_out.txt, status in IEX/summontest_status.txt. Boot: F11 from the runner (as tools/projtest).
Never saves.
--]]

SUM = SUM or {}
local S = SUM
S.SAVE = S.SAVE or 'SUMTEST'
S.lines = S.lines or {}
S.state = S.state or 'boot'
S.ticks = 0

local function writeFile(name, text)
	if IEX_WriteFile then return IEX_WriteFile(name, text) end
	return false
end
function S.status(s)
	if IEX_Log then pcall(IEX_Log, '[SUM] ' .. tostring(s)) end
	pcall(writeFile, 'summontest_status.txt', tostring(s) .. '\n')
end
function S.flush() pcall(writeFile, 'summontest_out.txt', table.concat(S.lines, '\n') .. '\n') end
local function out(s) S.lines[#S.lines + 1] = s pcall(IEX_Log, '[SUM] ' .. s) S.flush() end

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
local function count(spec)
	local ok, list = pcall(EEex_Sprite_GetAllOfTypeStringInRange, P(0), spec, 3000, false)
	if not ok or type(list) ~= 'table' then return 'err ' .. tostring(list) end
	local n = 0
	for _, sp in ipairs(list) do if not inParty(sp) then n = n + 1 end end
	return n
end
local function counts()
	return ('ally summoned=%s ally both(celestial)=%s enemy summoned=%s'):format(tostring(count('[ALLY.0.0.0.0.SUMMONED]')),
		tostring(count('[ALLY.0.0.0.0.BOTH]')), tostring(count('[ENEMY.0.0.0.0.SUMMONED]')))
end
local function summon(sp, res, opcode, amount)
	local x, y = 0, 0
	pcall(function() x, y = sp.m_pos.x, sp.m_pos.y end)
	apply(sp, { effectID = opcode or 67, res = res, effectAmount = amount or 0, dwFlags = 0, durationType = 0,
		duration = 600, targetX = x + 60, targetY = y + 60 })
end
local function features()
	local info = '?'
	pcall(function()
		local t = IEX_SummonLimit()
		info = ('installed=%s normal=%s celestial=%s sites=%s why=%s'):format(tostring(t.installed), tostring(t.normal),
			tostring(t.celestial), tostring(t.sites), tostring(t.why))
	end)
	return ('IEX_Features.unlimitedSummons=%s unlimitedCelestialSummons=%s; IEX_SummonLimit: %s'):format(
		tostring(IEX_Features and IEX_Features.unlimitedSummons),
		tostring(IEX_Features and IEX_Features.unlimitedCelestialSummons), info)
end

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
	instant('ClearActions(Myself)', orc)
	out(('orc %d ready after %d tries (enemy summoner)'):format(orc.m_id, S.orcTries or 0))
end

local function finish()
	out('end: ' .. counts())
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
		out(features())
		for i = 0, 5 do
			if P(i) then
				apply(P(i), { effectID = 208, effectAmount = 1, durationType = 0, duration = 3000 })  -- min HP 1
				for level = 0, 7 do pcall(IEX_SetScriptLevelResRef, P(i), level, '') end
				out(('party %d %s id=%d'):format(i, name(P(i)), P(i).m_id))
			end
		end
		out('start: ' .. counts())
	end)
	-- celestial row
	for k = 1, 3 do
		at(1, function() summon(P(0), 'DEVAGOOD') end)
		at(1, function() out(('celestial %d: %s'):format(k, counts())) end)
	end
	-- NORMAL row, op67
	for k = 1, 8 do
		at(1, function() summon(P(0), 'SKELSU01') end)
		at(0.5, function() out(('party op67 %d: %s'):format(k, counts())) end)
	end
	-- NORMAL row, op127 (loop rechecks the limit after every creature)
	at(1, function() out('op127 before: ' .. counts()) summon(P(0), '', 127, 12) end)
	at(2, function() out('op127 after: ' .. counts()) end)
	-- enemy summoner
	at(1, function() queue('CreateCreatureObject("ORC01",Myself,0,0,0)', P(0)) end)
	for _ = 1, 6 do at(1, prepareOrc) end
	for k = 1, 6 do
		at(1, function() if S.orc then summon(S.orc, 'SKELSU01') end end)
		at(0.5, function() out(('enemy op67 %d: %s'):format(k, counts())) end)
	end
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
	for i, st in ipairs(STEPS) do
		if not S.done[i] and elapsed >= st[1] then
			S.done[i] = true
			local ok, err = pcall(st[2])
			if not ok then out('step ' .. st[1] .. ' error: ' .. tostring(err)) end
		end
	end
end

function SUM_Tick()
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
	if not Infinity_IsMenuOnStack('SUM_TICK') then Infinity_PushMenu('SUM_TICK') end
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
	pcall(EEex_Menu_LoadFile, 'SUM')
	wrapGlobal('getTitle', tickStart)
	wrapGlobal('getLoadMenuTitle', tickLoad)
	S.mainAt = Infinity_GetClockTicks()
	S.status('main file loaded')
end) end)

pcall(EEex_GameState_AddInitializedListener, function() pcall(enterWorld, 'initialized') end)

S.status('probe loaded')
