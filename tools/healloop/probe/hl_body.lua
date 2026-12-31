--[[
Rest heal loop probe (tools/healloop; engine fix innateHealLoop, docs/ENGINE_FIXES.md fix 19). Our own code. Loads a
save, then (HL_MODE, HL_COUNT from M_HLCFG.lua, written by make_res.py):
  loop  Player1 gets HL_COUNT (300) memorized copies of IXHLINN (an innate that does not heal) through opcode 171, is
        set to 1 HP, then RestParty() with "Heal Party on Rest" on: CGameSprite::PartyHeal walks Player1's innates
        with a byte index. Engine: past 255 the index wraps to 0 and the rest never ends (the game hangs: the
        runner sees no new status). Fixed: the rest ends.
  heal  Player1 gets HL_COUNT (200) copies of IXHLINN and 2 of IXHLHEA (innate, +3 HP on the preset target), is set
        to 1 HP, then one rest round ("Heal Party on Rest" off): the same HP with the fix on and off (< 256 innates).
  rest  as heal without the 2 heal innates (control: the HP the rest alone gives).
  priest     the runner gave Player1 (gam_mem.py, in the save) 299 known IXHLPRI then SPPR103 (Cure Light Wounds)
             on priest level 1, and 300 memorized SPPR103 there: 295 already cast, then 5 ready. The known loop of
             PartyHeal must pass 256 entries to find the heal, its memorized loop must pass 256 cast copies to reach
             the 5 ready ones. "Heal Party on Rest" off. Engine: hang; fixed: the 5 copies heal.
  priestctl  control: SPPR103 known alone, 5 ready copies: the HP mode priest must give.
  potential  as loop, then IEX_EngineFix_HealingPotential(Player1, 97) (CGameSprite::CalculateHealingPotential, only
             run at a multiplayer host's rest; IEX_FIX_DEBUG=1): engine = never returns; fixed = returns.
  potheal    as heal, then the same call: the value must be the same with the fix on and off (2 heals of 3 = 6).
  priestpot  as priest, then the same call (its memorized loop has to pass 256 entries).
  priestknown  299 distinct non-heal priest level 1 spells known (IXHP000..298), then SPPR103, 5 ready copies:
             the known loop must pass 256 entries to find the heal spell. Rest; the HP must match priestctl.
  priestkpot as priestknown, then the CalculateHealingPotential call.
Output: IEX/healloop_out.txt, status in IEX/healloop_status.txt. Boot: F11 from the runner (as tools/summontest).
Never saves.
--]]

HL = HL or {}
local S = HL
S.SAVE = S.SAVE or 'HLTEST'
S.lines = S.lines or {}
S.state = S.state or 'boot'
S.ticks = 0

local function writeFile(name, text)
	if IEX_WriteFile then return IEX_WriteFile(name, text) end
	return false
end
function S.status(s)
	if IEX_Log then pcall(IEX_Log, '[HL] ' .. tostring(s)) end
	pcall(writeFile, 'healloop_status.txt', tostring(s) .. '\n')
end
function S.flush() pcall(writeFile, 'healloop_out.txt', table.concat(S.lines, '\n') .. '\n') end
local function out(s) S.lines[#S.lines + 1] = s pcall(IEX_Log, '[HL] ' .. s) S.flush() end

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

-- CGameSprite m_memorizedSpellsInnate[0] (+0xf88 on both builds), a CPtrList: count at +0x18
local function innates(sp)
	local ok, n = pcall(function() return EEex_ReadU32(EEex_UDToPtr(sp) + 0xf88 + 0x18) end)
	return ok and n or -1
end
local function priest1(sp)
	local ok, t = pcall(function()
		local a = EEex_UDToPtr(sp)
		return ('priest 1 known %d memorized %d'):format(EEex_ReadU32(a + 0x7c8 + 0x18), EEex_ReadU32(a + 0xc08 + 0x18))
	end)
	return ok and t or '?'
end
local function hp(sp)
	local ok, v = pcall(function() return sp.m_baseStats.m_hitPoints end)
	return ok and v or -1
end
local function maxhp(sp)
	local ok, v = pcall(EEex_Sprite_GetStat, sp, 1)
	return ok and v or -1
end
local function party(tag)
	for i = 0, 5 do
		local sp = P(i)
		if sp then
			out(('%s: party %d %s hp %d/%d innates %d, %s'):format(tag, i, name(sp), hp(sp), maxhp(sp), innates(sp), priest1(sp)))
		end
	end
end
local function features()
	local parts = {}
	if IEX_EngineFixes then
		for k, v in pairs(IEX_EngineFixes()) do
			if k == 'innateHealLoop' or k == 'partyHealNullEffect' then parts[#parts + 1] = k .. '=' .. tostring(v) end
		end
		table.sort(parts)
	end
	return 'mode ' .. tostring(HL_MODE) .. ' count ' .. tostring(HL_COUNT) .. '; fixes ' .. table.concat(parts, ' ')
end

local function give(res, n)
	for _ = 1, n do
		apply(P(0), { effectID = 171, durationType = 1, res = res })
	end
end
local function wound()
	for i = 0, 5 do
		local sp = P(i)
		if sp then
			for level = 0, 7 do pcall(IEX_SetScriptLevelResRef, sp, level, '') end
		end
	end
	apply(P(0), { effectID = 17, effectAmount = 1, dwFlags = 1, durationType = 1 })  -- current HP = 1
end

local function finish()
	party('end')
	S.flush()
	S.status('DONE ' .. #S.lines)
end

local STEPS
local function makeSteps()
	local t = 1
	STEPS = {}
	local function at(dt, fn) t = t + dt STEPS[#STEPS + 1] = { t, fn } end
	local count = tonumber(HL_COUNT) or 300
	at(0, function() unpause() out(features()) party('start') end)
	-- the copies, 50 per step
	local left = count
	while left > 0 do
		local n = math.min(50, left)
		left = left - n
		at(0.5, function() give('IXHLINN', n) end)
	end
	local mode = tostring(HL_MODE)
	if mode == 'heal' or mode == 'potheal' then at(0.5, function() give('IXHLHEA', 2) end) end
	at(1, function() wound() end)
	at(1, function() party('before rest') end)
	if mode == 'potential' or mode == 'potheal' or mode == 'priestpot' or mode == 'priestkpot' then
		at(0.5, function()
			if not IEX_EngineFix_HealingPotential then out('potential: no IEX_EngineFix_HealingPotential') return end
			S.status('calling')
			out('potential: CalculateHealingPotential(Player1, 97)')
			local ok, v = pcall(IEX_EngineFix_HealingPotential, P(0), 97)
			out('potential: returned ' .. tostring(ok and v or ('error ' .. tostring(v))))
			S.status('called')
		end)
		at(0.5, finish)
		return
	end
	at(0.5, function()
		S.status('resting')
		out('rest: RestParty()')
		queue('RestParty()', P(0))
		S.restAt = Infinity_GetClockTicks()
	end)
	at(6, function() S.status('rest over?') party('after rest') end)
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

function HL_Tick()
	if S.state == 'world' then
		local ok, err = pcall(tickWorld)
		if not ok then S.status('tick error ' .. tostring(err)) end
	end
	return false
end

-- Boot (as tools/summontest) -------------------------------------------------------------------------------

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
	if not Infinity_IsMenuOnStack('HL_TICK') then Infinity_PushMenu('HL_TICK') end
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
	pcall(EEex_Menu_LoadFile, 'HL')
	wrapGlobal('getTitle', tickStart)
	wrapGlobal('getLoadMenuTitle', tickLoad)
	S.mainAt = Infinity_GetClockTicks()
	S.status('main file loaded')
end) end)

pcall(EEex_GameState_AddInitializedListener, function() pcall(enterWorld, 'initialized') end)

S.status('probe loaded')
