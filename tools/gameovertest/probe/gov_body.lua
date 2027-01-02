--[[
Protagonist Death probe (tools/gameovertest, IEX issue #7). Our own code. The runner sets
GOV_CASE (see CASES below) in front of this file. Loads a save, runs one case, writes IEX/gov_out.txt (status in
IEX/gov_status.txt). Boot: F11 from the runner (as tools/summontest). Never saves.
How a game over is seen (CInfGame offsets, the same in the Linux and the Windows 2.7.3 binary): +0x7cc8 = 0x2D, set by
ReadyCharacterTerminationSequence; its countdown (+0x95b8, 0x5A ticks, the UI is not drawn meanwhile); then, after the
DEATHAND movie, CScreenWorld::StartDeath: input mode (+0x7978) 0x1000.
--]]

GOV = GOV or {}
local S = GOV
S.SAVE = S.SAVE or 'GOVTEST'
S.lines = S.lines or {}
S.state = S.state or 'boot'
S.ticks = 0

local function writeFile(name, text) if IEX_WriteFile then return IEX_WriteFile(name, text) end end
function S.status(s)
	pcall(IEX_Log, '[GOV] ' .. tostring(s))
	pcall(writeFile, 'gov_status.txt', tostring(s) .. '\n')
end
local function out(s)
	S.lines[#S.lines + 1] = s
	pcall(IEX_Log, '[GOV] ' .. s)
	pcall(writeFile, 'gov_out.txt', table.concat(S.lines, '\n') .. '\n')
end

local function P(i) return EEex_Sprite_GetInPortrait(i) end
local function game() return EEex_EngineGlobal_CBaldurChitin.m_pObjectGame end
local function mem(off) return EEex_ReadU32(EEex_UDToPtr(game()) + off) end
local function countdown() return mem(0x95b8) end
local function inputMode() return mem(0x7978) end
local function area() return EEex_Area_GetVisible() end
local function setFlag(on)
	local h = area().m_header
	local f = h.m_areaFlags
	local has = math.floor(f / 16) % 2 == 1
	if on and not has then h.m_areaFlags = f + 16 elseif not on and has then h.m_areaFlags = f - 16 end
	out(('area flags 0x%x -> 0x%x'):format(f, area().m_header.m_areaFlags))
end
local function apply(sp, t)
	t.sourceID, t.sourceTarget = sp.m_id, sp.m_id
	local ok, err = pcall(EEex_GameObject_ApplyEffect, sp, t)
	if not ok then S.failed = true out('apply error ' .. tostring(err)) end
end
local function kill(i) apply(P(i), { effectID = 13, dwFlags = 4, effectAmount = 0, durationType = 1 }) end
-- Imoen wears a plot item against op13 in this save: the script action gets through
-- most of the time: sent again every half second until she is dead (tickWorld), and the case fails if she never is
-- (by id: the party order changes when the protagonist leaves it)
local function member() return EEex_GameObject_Get(S.memberId) end
local function memberDead() return member().m_baseStats.m_generalState == 0x800 end
local function killMember() S.killing = 0 end
local function tickKill(now)
	if not S.killing or memberDead() or now - (S.killAt or 0) < 0.5 then return end
	S.killAt, S.killing = now, S.killing + 1
	local ok, err = pcall(EEex_Action_ExecuteResponseStringOnAIBaseInstantly, 'Kill(Myself)', member())
	out(('Kill(Myself) on member 1, try %d: %s, paused %s'):format(S.killing, ok and 'sent' or tostring(err),
		tostring(worldScreen:CheckIfPaused())))
end
local function petrify(i) apply(P(i), { effectID = 134, durationType = 1 }) end
local function imprison(i) apply(P(i), { effectID = 211, durationType = 1 }) end
local function cure(i) apply(P(i), { effectID = 43, durationType = 1 }) end  -- Stone to Flesh (op135 is Polymorph)
local function hero(what)
	local sp = EEex_GameObject_Get(S.heroId)
	out(('%s: protagonist %s'):format(what, sp and ('activeImprisonment=%s state=0x%x in party=%s at %d,%d'):format(
		tostring(sp.m_activeImprisonment), sp.m_baseStats.m_generalState, tostring(P(0) ~= nil and P(0).m_id == S.heroId),
		sp.m_pos.x, sp.m_pos.y) or 'gone'))
end
local function raise(i) apply(P(i), { effectID = 32, durationType = 1 }) end
local function desc(i)
	local sp = P(i)
	if not sp then return i .. ':none' end
	local b = sp.m_baseStats
	return ('%d:%s state=0x%x hp=%s'):format(i, tostring(select(2, pcall(IEX_SpriteName, sp))), b.m_generalState,
		tostring(b.m_hitPoints))
end
local function report(what)
	local t = IEX_ProtagonistDeath()
	out(('%s: mode=%s input=0x%x StartDeath=%s | %s | %s'):format(what, tostring(t.mode), inputMode(),
		tostring(inputMode() == 0x1000), desc(0), desc(1)))
end
local function toInventory() out('leave the world screen (inventory)') Infinity_ActivateInventory() end
local function toWorld() out('back to the world screen') e:SelectEngine(worldScreen) end
local function option() return EEex_Options_Get('IEX_Options_ProtagonistDeath') end

-- Options screen: Engine Fixes tab, the Protagonist Death row.
local function findRow()
	for c = 1, 3 do
		for r, row in ipairs(IEXOpt.cols[c]) do
			if row.entry.optionID == 'IEX_Options_ProtagonistDeath' then return c, r end
		end
	end
end
local function rowText()
	local c, r = findRow()
	if not c then return 'row missing' end
	return IEXOpt_RowText(c, r) .. ' ' .. IEXOpt_RowValue(c, r) .. ' (live mode ' .. IEX_ProtagonistDeath().mode .. ')'
end
local function openTab()
	EEex_Options_Open()
	for i, tab in ipairs(iexOptTabs) do
		if tab.label == 'IEX_OPTIONS_TAB_FIXES' then iexOptTab = i IEXOpt_TabClick() end
	end
	out('options row: ' .. rowText())
	for _, tab in ipairs(iexOptTabs) do
		local l = {}
		if tab.label == 'IEX_OPTIONS_TAB_FIXES' then for r = 1, #IEXOpt.cols[1] do l[r] = IEXOpt_RowText(1, r) end end
		out('tab ' .. tostring(tab.text) .. (l[1] and ': ' .. table.concat(l, ' | ') or ''))
	end
end
local function clickRow()
	local c, r = findRow()
	_G['iexOptRow' .. c] = r
	local cell = cellNumber
	cellNumber = 2
	IEXOpt_RowClick(c)
	cellNumber = cell
	out('click: ' .. rowText())
end
-- real mouse input by the runner, position in 1/1000 of the game window
local nMouse = 0
local function mouse(x, y, button) nMouse = nMouse + 1 S.status(('MOUSE %d %d %d %d'):format(nMouse, x, y, button)) end
local function shot(name) S.status('SHOT ' .. name) end

-- Cases: lists of { seconds after the previous step, function }.
local function basic(flag, act)
	return { { 0, function() setFlag(flag) end }, { 1, function() report('before') act(0) end }, { 0.3, function() report('just after') end },
		{ 1, function() shot('after') end }, { 4, function() report('5 s after') end } }
end
local function reenter(after)
	return { { 2, toInventory }, { 1.5, toWorld }, { 0.5, function() report('world screen again') end },
		{ 4, function() report(after) end } }
end
local function join(...)
	local r = {}
	for _, l in ipairs({ ... }) do for _, s in ipairs(l) do r[#r + 1] = s end end
	return r
end
local function walk()
	local function go(dx, dy)
		return function()
			EEex_Action_QueueResponseStringOnAIBase(('MoveToPoint([%d.%d])'):format(S.x + dx, S.y + dy), P(0))
		end
	end
	return { { 2, function()
		report('before the walk') hero('before the walk')
		S.x, S.y = P(0).m_pos.x, P(0).m_pos.y
		EEex_Action_ExecuteResponseStringOnAIBaseInstantly('ClearActions(Myself)', P(0))
	end }, { 0, go(-120, 60) }, { 3, function() hero('walk 1') end }, { 0, go(120, -60) }, { 4, function() hero('walk 2') end },
		{ 0, go(0, 100) }, { 4, function() hero('walk 3') shot('walk') end }, { 2, function() end } }
end
local function others(before)
	return join(before, { { 1, killMember }, { 3, function() report('everybody else dead') end }, { 5, function() report('end') end } })
end
local CASES = {
	kill = function() return basic(false, kill) end,
	killflag = function() return basic(true, kill) end,
	petrify = function() return basic(false, petrify) end,
	petrifyflag = function() return basic(true, petrify) end,
	imprison = function() return basic(false, imprison) end,
	imprisonflag = function() return basic(true, imprison) end,
	-- the protagonist dies in a flagged area (modes 0 and 1: no game over), the flag goes, the world screen reopens
	reenter = function()
		return join(basic(true, kill), { { 0, function() setFlag(false) end } }, reenter('after re-entry'))
	end,
	-- mode 1, dead protagonist; the option is then set to Always Ends in game: the next world screen entry ends the
	-- game although the area has the flag
	live = function()
		return join(basic(true, kill), { { 0, function() option():set(2) report('option set to 2') end } }, reenter('after re-entry'))
	end,
	-- mode 1: dead, world screen left and entered, raised; dead again; then everybody dead
	party = function()
		return join(basic(false, kill), reenter('after re-entry'), { { 1, function() raise(0) end },
			{ 2, function() report('raised') end }, { 1, function() kill(0) end }, { 3, function() report('dead again') end },
			{ 1, function() killMember() end }, { 3, function() report('everybody out') end }, { 5, function() report('end') end } })
	end,
	-- protagonist out first, then everybody else dead (modes 0 and 2 get there with the area flag / the option)
	stoneparty = function() return others(basic(false, petrify)) end,
	prisonparty = function() return others(join(basic(false, imprison), { { 0, function() hero('imprisoned') end } })) end,
	deadparty = function() return others(basic(false, kill)) end,
	deadpartyflag = function() return others(basic(true, kill)) end,
	deadpartyunflag = function() return others(join(basic(true, kill), { { 0, function() setFlag(false) end } })) end,
	stonepartyunflag = function() return others(join(basic(true, petrify), { { 0, function() setFlag(false) end } })) end,
	deadpartylive = function() return others(join(basic(false, kill), { { 0, function() option():set(2) end } })) end,
	stonepartylive = function() return others(join(basic(false, petrify), { { 0, function() option():set(2) end } })) end,
	-- everybody else dead first, then the protagonist
	partystone = function() return join(others({}), { { 1, function() petrify(0) end }, { 5, function() report('5 s after') end } }) end,
	partyprison = function() return join(others({}), { { 1, function() imprison(0) end }, { 5, function() report('5 s after') end } }) end,
	-- mode 1: petrified, cured, then told to walk
	-- (walk: the same order without any petrification, the control; raisewalk: dead and raised instead)
	stonecure = function() return join(basic(false, petrify), { { 1, function() cure(0) end } }, walk()) end,
	raisewalk = function() return join(basic(false, kill), { { 1, function() raise(0) end } }, walk()) end,
	walk = function() return walk() end,
	-- options screen with the real mouse: wheel down to the row, click its value three times (Never, Always, Default),
	-- a screenshot of each, then left at Never Ends
	options = function()
		local l = { { 0, openTab } }
		local function add(dt, f) l[#l + 1] = { dt, f } end
		add(1, function() mouse(400, 600, 5) end)  -- 30 wheel steps
		add(4, function() shot('default') end)
		for i = 1, 4 do
			add(1.5, function() mouse(566, 718, 1) end)
			add(1.5, function() out('mouse click ' .. i .. ': ' .. rowText()) shot('click' .. i) end)
		end
		add(1.5, function()
			for i, tab in ipairs(iexOptTabs) do if tab.text == 'Feedback' then iexOptTab = i IEXOpt_TabClick() end end
			for r = 1, #IEXOpt.cols[1] do out('Feedback row: ' .. IEXOpt_RowText(1, r)) end
			shot('feedback')
		end)
		add(1.5, function() EEex_Options_Close() end)
		add(1, function() report('before') kill(0) end)
		add(5, function() report('5 s after') end)
		return l
	end,
	-- after the restart: what the option reads, then Always Ends by the option, in a flagged area
	options2 = function()
		return { { 0, openTab }, { 1, function() shot('restart') end }, { 2, clickRow }, { 0.5, function() EEex_Options_Close() setFlag(true) end },
			{ 1, function() report('before') kill(0) end }, { 5, function() report('5 s after') end } }
	end,
}

local function unpause() pcall(function() if worldScreen:CheckIfPaused() then worldScreen:TogglePauseGame(true) end end) end
local function dismissDialog()
	pcall(function()
		local choices = worldPlayerDialogChoices
		if choices and #choices > 0 and choices[1].marker then worldScreen:OnDialogReplyClick(choices[1].marker)
		elseif Infinity_IsMenuOnStack('WORLD_DIALOG') or Infinity_IsMenuOnStack('WORLD_DIALOG_CONFIRM') then
			worldScreen:StepDialog()
		end
	end)
end
local function finish()
	if S.state == 'finished' then return end
	S.state = 'finished'
	if S.killing and not memberDead() then S.failed = true out('member 1 is still alive') end
	if S.failed then out('RESULT ' .. GOV_CASE .. ' FAILED (step error)') S.status('DONE') return end
	local r = S.started and S.death and 'YES' or not S.started and not S.death and 'no' or 'UNCLEAR'
	out(('RESULT %s game over %s'):format(GOV_CASE, r))
	S.status('DONE')
end
local function begin()
	S.at = 2
	if not CASES[GOV_CASE] then S.failed, S.steps, S.next = true, {}, 1 return end
	S.memberId, S.heroId = P(1).m_id, P(0).m_id
	S.steps = { { 0, function()
		unpause()
		for i = 0, 1 do for level = 0, 7 do pcall(IEX_SetScriptLevelResRef, P(i), level, '') end end
		local t = IEX_ProtagonistDeath()
		out(('IEX_ProtagonistDeath installed=%s mode=%s sites=%s why=%s'):format(tostring(t.installed), tostring(t.mode),
			tostring(t.sites), tostring(t.why)))
	end } }
	for _, s in ipairs(CASES[GOV_CASE]()) do S.steps[#S.steps + 1] = s end
	S.next = 1
end

local function tickWorld()
	S.ticks = S.ticks + 1
	local now = Infinity_GetClockTicks() / 1000
	S.t0 = S.t0 or now
	if not S.steps then begin() end
	if S.ticks % 30 == 0 and not S.noUnpause then dismissDialog() if not Infinity_IsMenuOnStack(IEXOpt.MENU) then unpause() end end
	local started, death = mem(0x7cc8) == 0x2d, inputMode() == 0x1000
	local tr = ('sequence %s, countdown %d, input 0x%x, StartDeath %s'):format(started and 'readied' or 'no', countdown(),
		inputMode(), tostring(death))
	if tr ~= S.trace then S.trace = tr out(('  %.2fs %s'):format(now - S.t0, tr)) end
	S.started, S.death = started, death
	tickKill(now)
	S.at = S.at or 2
	while S.steps[S.next] and now - S.t0 >= S.at + S.steps[S.next][1] do
		local st = S.steps[S.next]
		S.at = S.at + st[1]
		S.next = S.next + 1
		local ok, err = pcall(st[2])
		if not ok then S.failed = true out('step error: ' .. tostring(err)) end
	end
	if not S.steps[S.next] then
		finish()
	end
end
function GOV_Tick()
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
	if (S.startFrames or 0) < 30 and not late then return end
	S.state = 'loadscreen'
	S.loadAt = Infinity_GetClockTicks()
	S.status('opening load screen')
	pcall(function() startEngine:OnLoadGameButtonClick() end)
end
local function keyLoad()
	local late = S.loadAt and Infinity_GetClockTicks() - S.loadAt > 3000
	if (S.loadFrames or 0) < 10 and not late then return end
	for _, f in ipairs(gameSaves and gameSaves.files or {}) do
		if (tostring(f.slotName or '') .. '|' .. tostring(f.fileName or '')):find(S.SAVE, 1, true) then
			S.state = 'loading'
			S.status('loading ' .. tostring(f.fileName))
			pcall(function() loadScreen:LoadGame(f.fileName) end)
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
	if not Infinity_IsMenuOnStack('GOV_TICK') then Infinity_PushMenu('GOV_TICK') end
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
	pcall(EEex_Menu_LoadFile, 'GOV')
	wrapGlobal('getTitle', tickStart)
	wrapGlobal('getLoadMenuTitle', tickLoad)
	S.mainAt = Infinity_GetClockTicks()
	S.status('main file loaded')
end) end)
pcall(EEex_GameState_AddInitializedListener, function() pcall(enterWorld, 'initialized') end)
S.status(CASES[GOV_CASE] and 'probe loaded' or 'error: unknown case ' .. tostring(GOV_CASE))
