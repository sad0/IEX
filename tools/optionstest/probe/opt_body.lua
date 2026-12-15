--[[
Options restart probe (tools/optionstest/run_linux.sh, issue IEX#2). Our own code. Once the main menu file is loaded,
waits a few frames, then writes for each option id: get() (live value) and _getWorkingValue() (what the options
screen shows). The working value and the raw accessor value are read BEFORE get(), since get() itself may read the
deferred value. Output IEX/optt_out.txt, status IEX/optt_status.txt. Never saves.
--]]
OPTT = OPTT or {}
local S = OPTT
local IDS = { 'IEX_Options_ShowFps', 'IEX_Options_PathfindingRedux', 'IEX_Options_Limit', 'IEX_Options_LimitOn',
	'B3AttackInfo_OpenWithAttackCursor', 'B3AttackInfo_FontPoint', 'IEX_Options_OpenKey', 'B3Timer_HugPortraits' }
local function writeFile(name, text) if IEX_WriteFile then return IEX_WriteFile(name, text) end return false end
local function status(s) pcall(IEX_Log, '[OPTT] ' .. tostring(s)) pcall(writeFile, 'optt_status.txt', tostring(s) .. '\n') end
local function fmt(v)
	if type(v) == 'table' then
		local t = {}
		for i = 1, #v do t[#t + 1] = tostring(v[i]) end
		return '{' .. table.concat(t, ',') .. '}'
	end
	return tostring(v)
end
local function measure(tag)
	local lines = { 'tag ' .. tag .. ' frame ' .. tostring(S.frames) .. ' iniReady ' .. tostring(Infinity_GetINIValue ~= nil) }
	for _, id in ipairs(IDS) do
		local o = EEex_Options_Get and EEex_Options_Get(id)
		if not o then
			lines[#lines + 1] = id .. ' MISSING'
		else
			local okW, w = pcall(function() return o:_getWorkingValue() end)
			local okA, a = pcall(function() return o.accessor:get(o) end)
			local okG, g = pcall(function() return o:get() end)
			lines[#lines + 1] = ('%s get=%s working=%s raw=%s'):format(id, okG and fmt(g) or ('ERR ' .. tostring(g)),
				okW and fmt(w) or ('ERR ' .. tostring(w)), okA and fmt(a) or ('ERR ' .. tostring(a)))
		end
	end
	S.out = (S.out or '') .. table.concat(lines, '\n') .. '\n'
	pcall(writeFile, 'optt_out.txt', S.out)
end
S.frames = 0
local function step(src)
	if not S.loaded or S.done then return end
	S.frames = S.frames + 1
	if S.frames == 30 then
		measure(src)
		S.done = true
		status('DONE')
	end
end
pcall(EEex_Key_AddPressedListener, function(key)
	if key == EEex_Key_GetFromName('ScrollLock') then S.frames = math.max(S.frames, 29) pcall(step, 'key') end
end)
-- per-frame tick on the start screen: the start menu's title function, wrapped (as the difftest probe does)
local function wrapGlobal(name)
	local orig = _G[name]
	if type(orig) ~= 'function' or S['wrapped_' .. name] then return type(orig) == 'function' end
	S['wrapped_' .. name] = true
	_G[name] = function(...) pcall(step, name) return orig(...) end
	return true
end
pcall(EEex_Menu_AddMainFileLoadedListener, function()
	S.loaded = true
	local w = wrapGlobal('getTitle') or wrapGlobal('rgGetTitleFrame')
	status('main file loaded, wrap ' .. tostring(w) .. ' - keys')
end)
status('probe loaded')
