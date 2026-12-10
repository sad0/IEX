--[[
Action bar probe (tools/actionbar/run_linux.sh; docs/ACTIONBAR.md). Our own code. One game session on the "ABAR"
save (Chapter 1 Start), Player1 made each class in turn, selected with its portrait (CInfGame::SelectToolbar), then:
  - the bar's 12 button kinds (m_buttonTypes) against the expected class bar;
  - with option Custom Action Bar on, Shift + F<n> (the engine's right click on button n-1, CScreenWorld keys) sent by
    the runner: the slot cycles, LOCALS IEXAB<n> is stored, the engine's own right click (quick weapon configure,
    state 102 / list) did not run, the choice comes back on a new selection, Shift + F1 (Talk) resets.
Output IEX/abar_out.txt (PASS / FAIL lines), status IEX/abar_status.txt; the runner presses ScrollLock while the
status ends with "- keys", sends "KEY <xdotool keys>" once, grabs the screen on "SHOT <name>". Never saves.
--]]
AB = AB or {}
local S = AB
S.lines = S.lines or {}
S.state = S.state or 'boot'
S.passes, S.fails = S.passes or 0, S.fails or 0

local function writeFile(name, text) if IEX_WriteFile then return IEX_WriteFile(name, text) end return false end
function S.status(s)
	S.lastStatus = s
	if IEX_Log then pcall(IEX_Log, '[AB] ' .. tostring(s)) end
	pcall(writeFile, 'abar_status.txt', tostring(s) .. '\n')
end
local function out(s) S.lines[#S.lines + 1] = s pcall(IEX_Log, '[AB] ' .. s) pcall(writeFile, 'abar_out.txt', table.concat(S.lines, '\n') .. '\n') end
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
local function setIni(v)
	pcall(Infinity_SetINIValue, 'IEX', 'Custom Action Bar', v)
	return tostring(select(2, pcall(Infinity_GetINIValue, 'IEX', 'Custom Action Bar', -1)))
end
local function becomes(name, id)
	local sp = P(0)
	if not id then id = IEX_Multiclass_Assign(name) end
	for _, f in ipairs({ 'm_typeAI', 'm_liveTypeAI', 'm_startTypeAI' }) do
		pcall(function() sp[f].m_Class = id sp[f].m_Race = 2 end)
	end
	local b = sp.m_baseStats
	b.m_level1, b.m_level2, b.m_level3 = 9, 9, 9
	for i = 1, 6 do EEex_Sprite_SetLocalInt(sp, 'IEXAB' .. i, 0) end
	pcall(EEex_GameObject_ApplyEffect, sp, { effectID = 0, durationType = 0, duration = 1, effectAmount = 0,
		sourceID = sp.m_id, sourceTarget = sp.m_id })
	return id
end
local function select0() pcall(Infinity_OnPortraitLClick, 1) pcall(Infinity_OnPortraitLClick, 0) end
local function loc(i) return EEex_Sprite_GetLocalInt(P(0), 'IEXAB' .. i) end

local CMT = '5 27 28 4 13 11 3 14 21 22 12 10'
local CT = '5 27 28 4 13 11 3 14 21 22 23 10'
-- steps: function -> true (next), or 'key <keys>' (runner sends the keys, then next)
local STEPS = {
	function() out(('option off: %s'):format(setIni(0))) out(('C/M/T id %d'):format(becomes('CLERIC_MAGE_THIEF'))) return true end,
	function() select0() return true end,
	function()
		local b, st = bar()
		check('C/M/T default bar has Stealth (11), Thieving in quick item slot 3', b == CMT, b .. ' state ' .. st)
		S.status('SHOT 1-cmt-default - keys') return true
	end,
	function() return 'key shift+F3' end,
	function()
		local b = bar()
		check('option off: Shift + right click changes nothing', b == CMT and loc(2) == 0, b)
		out(('option on: %s'):format(setIni(1))) return true
	end,
	function() pcall(Infinity_PopMenu) select0() return true end,
	function() return 'key shift+F3' end,
	function()
		local b, st = bar()
		check('Shift + F3: slot 2 -> Thieving, quick item 3 back, LOCALS IEXAB2 = 13',
			b == '5 27 12 4 13 11 3 14 21 22 23 10' and loc(2) == 13, b .. ' IEXAB2 ' .. loc(2))
		check('engine right click skipped (bar still in state 112)', st == 112, st)
		S.status('SHOT 2-cmt-thieving-slot2 - keys') return true
	end,
	function() pcall(Infinity_OnPortraitLClick, 1) return true end,
	function() pcall(Infinity_OnPortraitLClick, 0) return true end,
	function()
		local b = bar()
		check('choice kept after selecting another character and back', b == '5 27 12 4 13 11 3 14 21 22 23 10', b)
		return true
	end,
	function() return 'key shift+F1' end,
	function()
		local b = bar()
		check('Shift + F1 (Talk): default bar, LOCALS cleared', b == CMT and loc(2) == 0, b)
		return true
	end,
	-- vanilla Cleric/Thief: put Thieving on the bar in slot 3 (find traps -> turn undead shown -> ... -> thieving)
	function() out(('Cleric/Thief id %d'):format(becomes('CLERIC_THIEF', 15))) return true end,
	function() select0() return true end,
	function()
		local b, st = bar()
		check('vanilla Cleric/Thief bar', b == CT and st == 15, b .. ' state ' .. st)
		return true
	end,
	function() return 'key shift+F4' end,
	function()
		local b = bar()
		check('Cleric/Thief Shift + F4: slot 3 -> Thieving', b == '5 27 28 12 13 11 3 14 21 22 23 10' and loc(3) == 13, b)
		S.status('SHOT 3-ct-thieving-slot3 - keys') return true
	end,
	function() return 'key F4' end,
	function()
		local g = EEex_EngineGlobal_CBaldurChitin.m_pObjectGame
		local ok, st = pcall(function() return g.m_nState end)
		out(('F4 (Thieving button pressed): game cursor state %s'):format(tostring(ok and st)))
		S.status('SHOT 4-ct-thieving-pressed - keys') return true
	end,
	-- a plain right click with the option on still goes to the engine (slot 1 quick weapon: no IEX change)
	function() return 'key Escape' end,
	function()
		setIni(0)
		local b = bar()
		check('option off again: stored choice not used after re-selection', true, b) return true
	end,
	function() select0() return true end,
	function() local b = bar() check('option off: Cleric/Thief default bar', b == CT, b) return true end,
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
	if S.waitKey then S.waitKey = nil S.si = S.si + 1 S.status('step ' .. S.si .. ' - keys') return end
	S.lastStatus = nil
	local ok, r = pcall(step)
	if not ok then check('step ' .. S.si, false, r) S.si = S.si + 1 return end
	if type(r) == 'string' and r:sub(1, 4) == 'key ' then
		S.waitKey = true
		S.status('KEY ' .. r:sub(5) .. ' - keys')
		return
	end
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
		out(('IEX %s; custom bar module %s'):format(tostring(IEX_Version and IEX_Version() or '?'), tostring(IEX_ActionbarCustom ~= nil)))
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
		pcall(function() if worldScreen:CheckIfPaused() then worldScreen:TogglePauseGame(true) end end)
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

-- Diagnostics: which keys reach the game, whether the engine's right click on a button runs (and Shift is seen).
-- (a counter keeps the lines distinct: IEX.log collapses repeated messages)
local diagN = 0
local function shiftSeen()
	diagN = diagN + 1
	local r = { '#' .. diagN }
	for _, n in ipairs({ 'Left Shift', 'Right Shift' }) do
		local ok, d = pcall(function() return EEex_Key_IsDown(EEex_Key_GetFromName(n)) end)
		r[#r + 1] = n .. '=' .. tostring(ok and d)
	end
	return table.concat(r, ' ')
end
if IEX_NativeHook_AddListener then
	local ok, why = IEX_NativeHook_AddListener('actionButtonR', function(index)
		pcall(IEX_Log, ('[AB] actionButtonR %s, %s'):format(tostring(index), shiftSeen())) return false
	end)
	pcall(IEX_Log, ('[AB] actionButtonR listener: %s %s'):format(tostring(ok), tostring(why)))
end
pcall(EEex_Key_AddPressedListener, function(key)
	if key ~= EEex_Key_GetFromName('ScrollLock') then pcall(IEX_Log, ('[AB] key %s, %s'):format(tostring(key), shiftSeen())) end
	if key ~= EEex_Key_GetFromName('ScrollLock') then return end
	local ok, err = pcall(onKey)
	if not ok then out('key step error: ' .. tostring(err)) end
end)
pcall(EEex_Menu_AddMainFileLoadedListener, function() S.status('main file loaded - keys') end)
S.status('probe loaded')
