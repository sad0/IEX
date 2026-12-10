--[[
IE Subraces (morpheus-tweaks #7) + Infinity UI++ + IEX Multiclasses (#4): character creation probe
(tools/morpheus/run_linux.sh). Not shipped. New game -> gender -> portrait -> race step, then:
  - which race screen is shown (IEX race & class screen IEXRCU, the Subraces popup MOSR_SUBRACE, UI++ CHARGEN_RACE);
  - the race lists (engine chargen.races, Subraces' mosrRaces with Planetouched);
  - an elf fighter made through the IEX screen: does the Subraces popup open, is a subrace chosen (mosrChosen)?
Output: IEX/fs_out.txt, status IEX/fs_status.txt ("SHOT <name>" asks the runner for a screenshot).
--]]
FS = FS or {}
local S = FS
S.lines = S.lines or {}
S.passes, S.fails = S.passes or 0, S.fails or 0
S.phase = S.phase or 'start'

local function W(name, text) if IEX_WriteFile then pcall(IEX_WriteFile, name, text) end end
function S.status(s) if IEX_Log then pcall(IEX_Log, '[SR] ' .. tostring(s)) end W('fs_status.txt', tostring(s) .. '\n') end
local function out(s) S.lines[#S.lines + 1] = s if IEX_Log then pcall(IEX_Log, '[SR] ' .. s) end W('fs_out.txt', table.concat(S.lines, '\n') .. '\n') end
local function check(label, ok, detail)
	if ok then S.passes = S.passes + 1 else S.fails = S.fails + 1 end
	out((ok and 'PASS ' or 'FAIL ') .. label .. (detail ~= nil and (' (' .. tostring(detail) .. ')') or ''))
end
local function try(f, ...) local ok, v = pcall(f, ...) if ok then return v end return 'ERR ' .. tostring(v) end
local function onStack(n) local ok, r = pcall(Infinity_IsMenuOnStack, n) return ok and r end
local function step() return try(function() return createCharScreen:GetCurrentStep() end) end
local MENUS = { 'START', 'CHARGEN', 'CHARGEN_GENDER', 'CHARGEN_PORTRAIT', 'CHARGEN_RACE', 'IEXRC', 'IEXRCU', 'IEXRCL',
	'MOSR_SUBRACE', 'CHARGEN_CLASS', 'CHARGEN_KIT', 'CHARGEN_ALIGNMENT', 'CHARGEN_ABILITIES' }
local function stack()
	local t = {}
	for _, n in ipairs(MENUS) do if onStack(n) then t[#t + 1] = n end end
	return table.concat(t, ' ')
end
local function races(list)
	local t = {}
	for _, r in ipairs(type(list) == 'table' and list or {}) do
		t[#t + 1] = tostring(r.id) .. ':' .. tostring(try(Infinity_FetchString, r.name))
	end
	return table.concat(t, ', ')
end

local function finish()
	check('Subraces popup (MOSR_SUBRACE) opened during creation', S.sawPopup == true)
	check('the subrace picked in the popup is kept (mosrChosen MEL)', mosrChosen == 'MEL', tostring(mosrChosen))
	check('creation reached the abilities step', step() == 8, tostring(step()))
	out(('summary: %d pass, %d fail'):format(S.passes, S.fails))
	S.phase = 'done'
	S.status('DONE ' .. S.passes .. ' pass ' .. S.fails .. ' fail')
end

local function pickElf()
	for i, r in ipairs(iexrcRaces or chargen.races or {}) do if r.id == 2 then iexrcRaceRow = i break end end
	IEXRC_RaceClick()
	out('elf clicked: menus ' .. stack())
end
local function pickSubrace()
	local names = {}
	for i, e in ipairs(mosrList or {}) do names[#names + 1] = i .. ':' .. tostring(e.code) end
	out('subrace popup rows: ' .. table.concat(names, ' '))
	for i, e in ipairs(mosrList or {}) do if e.code == 'MEL' then mosrListSel = i end end
	mosrConfirmSubrace()
	out('after mosrConfirmSubrace: mosrChosen ' .. tostring(mosrChosen) .. ', menus ' .. stack() .. ', step ' .. tostring(step()))
end
local function applyFighter()
	iexrcBaseRow = 1 -- FIGHTER
	IEXRC_BaseClick()
	for i = 1, #(iexrcAlign or {}) do iexrcAlignRow = i IEXRC_AlignClick() break end
	out('IEX screen: can apply ' .. tostring(IEXRC_CanApply()) .. ', help "' .. tostring(IEXRC_Help()):sub(1, 80) .. '"')
	IEXRC_Apply()
	out('after IEXRC_Apply: step ' .. tostring(step()) .. ', menus ' .. stack() .. ', mosrChosen ' .. tostring(mosrChosen))
end

local function act()
	local st, menus = step(), stack()
	S.n = (S.n or 0) + 1
	if menus ~= S.lastMenus or st ~= S.lastStep then out(('#%d step %s menus [%s]'):format(S.n, tostring(st), menus)) end
	S.lastMenus, S.lastStep = menus, st
	if onStack('MOSR_SUBRACE') then
		if not S.sawPopup then S.sawPopup = true S.status('SHOT 3-subrace-popup') return end
	end
	if onStack('MOSR_SUBRACE') and not S.picked then
		S.picked = true
		local ok, err = pcall(pickSubrace)
		if not ok then out('pickSubrace error: ' .. tostring(err)) end
		return
	end
	if (onStack('IEXRCU') or onStack('IEXRC') or onStack('IEXRCL')) and not S.applied then
		if not S.shotIex then
			S.shotIex = true
			out('engine races: ' .. races(chargen and chargen.races))
			out('Subraces races (mosrRaces): ' .. races(mosrRaces))
			out('IEX screen races (iexrcRaces): ' .. races(iexrcRaces))
			check('IEX race & class screen covers the race step', true, onStack('IEXRCU') and 'IEXRCU' or (onStack('IEXRCL') and 'IEXRCL' or 'IEXRC'))
			S.status('SHOT 2-race-step')
			return
		end
		if not S.elf then
			S.elf = true
			local ok, err = pcall(pickElf)
			if not ok then out('pickElf error: ' .. tostring(err)) end
			return
		end
		if S.picked or (S.elfTries or 0) > 2 then
			S.applied = true
			local ok, err = pcall(applyFighter)
			if not ok then out('applyFighter error: ' .. tostring(err)) end
			S.status('SHOT 4-after-race-class')
			S.finishAt = Infinity_GetClockTicks() + 4000
		else
			S.elfTries = (S.elfTries or 0) + 1
		end
		return
	end
	if S.applied then return end
	if onStack('CHARGEN_GENDER') then
		toggleMale, toggleFemale = 1, 0
		pcall(function() createCharScreen:OnGenderSelectButtonClick(1) end)
		pcall(function() createCharScreen:OnDoneButtonClick() end)
		return
	end
	if onStack('CHARGEN_PORTRAIT') then pcall(function() createCharScreen:OnDoneButtonClick() end) return end
	if onStack('CHARGEN_RACE') and not S.shotUipp then
		-- the race screen without the IEX one on top
		S.shotUipp = true
		out('race step without the IEX screen; mosrRaces: ' .. races(mosrRaces))
		S.status('SHOT 2-race-step')
		return
	end
	if onStack("CHARGEN") and type(st) == "number" and st <= 3 and not onStack("CHARGEN_RACE") then
		pcall(function() createCharScreen:OnMenuButtonClick() end)
	end
end

local function tick()
	if S.phase == 'done' then return end
	local now = Infinity_GetClockTicks()
	if S.phase == 'start' then
		if S.mainAt and now - S.mainAt > 6000 then
			S.phase = 'chargen'
			S.next = now + 3000
			S.deadline = now + 90000
			out('features: multiclass ' .. tostring(IEX_Features and IEX_Features.multiclass) .. ', IEXRC_Active '
				.. tostring(IEXRC_Active and IEXRC_Active()) .. ', UI++ ' .. tostring(IEXRC_UIPP and IEXRC_UIPP())
				.. ', mosrSelectRace ' .. type(mosrSelectRace))
			S.status('new game')
			pcall(Infinity_PopMenu)
			local ok, err = pcall(function() startEngine:OnNewGameButtonClick() end)
			if not ok then out('OnNewGameButtonClick error: ' .. tostring(err)) end
		end
		return
	end
	if S.finishAt and now >= S.finishAt then finish() return end
	if now > (S.deadline or now + 1) then out('timeout, step ' .. tostring(step()) .. ' menus ' .. stack()) finish() return end
	if now < (S.next or 0) then return end
	S.next = now + 1500
	local ok, err = pcall(act)
	if not ok then out('act error: ' .. tostring(err)) end
end

local function wrapGlobal(gname)
	local orig = _G[gname]
	if type(orig) ~= 'function' or S['g_' .. gname] then return end
	S['g_' .. gname] = true
	_G[gname] = function(...) pcall(tick) return orig(...) end
end

pcall(EEex_Menu_AddMainFileLoadedListener, function() pcall(function()
	for _, g in ipairs({ 'rgString', 'getTitle', 'IEXRC_Title', 'mosrTitle', 'raceOrGeneralHelp', 'getUiString' }) do
		wrapGlobal(g)
	end
	S.mainAt = S.mainAt or Infinity_GetClockTicks()
	S.status('menus ready')
end) end)

S.status('probe up')
