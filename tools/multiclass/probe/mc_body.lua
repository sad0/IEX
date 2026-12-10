--[[
Multiclass phase 1 probe (tools/multiclass; docs/MULTICLASS.md). Our own code. Loads a save, then:
  table   IEX_Multiclass() (installed, patched sites, classes loaded, refused rows),
          IEX_Multiclass_SubClasses for an IEX class (23 FIGHTER_SORCERER), a vanilla multiclass (7) and a single
          class, and IEX_Multiclass_Assign for a class without a default ID (FIGHTER_PALADIN_MONK).
  levels  Player1 becomes FIGHTER_SORCERER (23), Player2 the vanilla FIGHTER_MAGE (7), both with levels 6 / 3 and
          20000 XP. A 1 s AC +0 effect makes the engine rebuild their derived stats. Then the same triggers are
          evaluated on both (EEex_Trigger_EvalConditionalStringAsAIBase): Level / LevelGT (average level, 5),
          ClassLevel per category (1 wizard 3, 2 warrior 6, 3 priest 0, 4 rogue 0), XP, Class(FIGHTER). The IEX class
          must answer as the vanilla one; Class(Myself,23) must hold for Player1 only.
Output: IEX/multiclass_out.txt (one line per value, then PASS / FAIL lines and a summary), status in
IEX/multiclass_status.txt. Boot as tools/damagetest (F11 from the runner). Never saves.
--]]

MC = MC or {}
local S = MC
S.SAVE = S.SAVE or 'MULTICLASS'
S.lines = S.lines or {}
S.state = S.state or 'boot'
S.ticks = 0
S.fails = S.fails or 0
S.passes = S.passes or 0

local function writeFile(name, text)
	if IEX_WriteFile then return IEX_WriteFile(name, text) end
	return false
end
function S.status(s)
	if IEX_Log then pcall(IEX_Log, '[MC] ' .. tostring(s)) end
	pcall(writeFile, 'multiclass_status.txt', tostring(s) .. '\n')
end
function S.flush() pcall(writeFile, 'multiclass_out.txt', table.concat(S.lines, '\n') .. '\n') end
local function out(s) S.lines[#S.lines + 1] = s pcall(IEX_Log, '[MC] ' .. s) S.flush() end
local function check(label, ok, detail)
	if ok then S.passes = S.passes + 1 else S.fails = S.fails + 1 end
	out((ok and 'PASS ' or 'FAIL ') .. label .. (detail and (' (' .. detail .. ')') or ''))
end

local function P(i) return EEex_Sprite_GetInPortrait(i) end
local function try(f, ...) local ok, v = pcall(f, ...) if ok then return v end return 'error: ' .. tostring(v) end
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
local function list(t)
	if type(t) ~= 'table' then return tostring(t) end
	local parts = {}
	for i, v in ipairs(t) do parts[i] = tostring(v) end
	return '{' .. table.concat(parts, ',') .. '}'
end

-- Steps -----------------------------------------------------------------------------------------------------

local function tableInfo()
	if not IEX_Multiclass then
		check('IEX_Multiclass exists', false)
		return
	end
	local i = IEX_Multiclass()
	out(('IEX_Multiclass: installed=%s sites=%s classes=%s refused=%s why=%s'):format(tostring(i.installed),
		tostring(i.sites), tostring(i.classes), tostring(i.refused), tostring(i.why)))
	out('IEX_Features.multiclass=' .. tostring(IEX_Features and IEX_Features.multiclass))
	check('installed', i.installed == true or i.installed == 1, tostring(i.why))
	check('157 classes loaded, none refused', i.classes == 157 and i.refused == 0,
		tostring(i.classes) .. ' / ' .. tostring(i.refused))
	local s23 = IEX_Multiclass_SubClasses and IEX_Multiclass_SubClasses(23)
	out('SubClasses(23)=' .. list(s23) .. ' SubClasses(7)=' .. list(IEX_Multiclass_SubClasses and IEX_Multiclass_SubClasses(7))
		.. ' SubClasses(2)=' .. list(IEX_Multiclass_SubClasses and IEX_Multiclass_SubClasses(2)))
	check('SubClasses(23) = {2,19}', type(s23) == 'table' and s23[1] == 2 and s23[2] == 19 and s23[3] == nil, list(s23))
	-- per-game IDs: a class without a default ID gets the highest unused ID (254, FIGHTER_PALADIN's default)
	check('FIGHTER_PALADIN_MONK has no ID yet', IEX_Multiclass_IdOf('FIGHTER_PALADIN_MONK') == nil)
	local id = IEX_Multiclass_Assign and IEX_Multiclass_Assign('FIGHTER_PALADIN_MONK')
	local sub = id and IEX_Multiclass_SubClasses(id)
	out('Assign(FIGHTER_PALADIN_MONK)=' .. tostring(id) .. ' sub=' .. list(sub) .. ' global=' ..
		tostring(EEex_GameState_GetGlobalString('IEXMC' .. tostring(id))))
	check('Assign gives 254 = {2,6,20}', id == 254 and sub and sub[1] == 2 and sub[2] == 6 and sub[3] == 20)
	check('FIGHTER_PALADIN lost 254', IEX_Multiclass_IdOf('FIGHTER_PALADIN') == nil)
	check('Assign again gives the same ID', IEX_Multiclass_Assign('FIGHTER_PALADIN_MONK') == id)
end

local function setClass(sp, class)
	for _, f in ipairs({ 'm_typeAI', 'm_liveTypeAI', 'm_startTypeAI' }) do
		pcall(function() sp[f].m_Class = class end)
	end
	sp.m_baseStats.m_level1 = 6
	sp.m_baseStats.m_level2 = 3
	sp.m_baseStats.m_level3 = 0
	sp.m_baseStats.m_xp = 20000
	-- any effect makes the engine rebuild the derived stats from the base stats
	pcall(EEex_GameObject_ApplyEffect, sp, { effectID = 0, durationType = 0, duration = 1, effectAmount = 0,
		sourceID = sp.m_id, sourceTarget = sp.m_id })
end

local function setup()
	local p1, p2 = P(0), P(1)
	if not p1 or not p2 then
		check('two party members', false)
		return
	end
	out('before: P1 class=' .. try(function() return p1.m_typeAI.m_Class end) .. ' P2 class='
		.. try(function() return p2.m_typeAI.m_Class end))
	setClass(p1, 23)
	setClass(p2, 7)
end

local TRIGGERS = {
	{ 'Level(Myself,5)', true },
	{ 'LevelGT(Myself,4)', true },
	{ 'LevelGT(Myself,5)', false },
	{ 'ClassLevel(Myself,1,3)', true },   -- wizard
	{ 'ClassLevel(Myself,2,6)', true },   -- warrior
	{ 'ClassLevel(Myself,3,0)', true },   -- priest
	{ 'ClassLevel(Myself,4,0)', true },   -- rogue
	{ 'XP(Myself,20000)', true },
	{ 'Class(Myself,2)', false },         -- FIGHTER (a vanilla multiclass is not FIGHTER either)
	{ 'Class(Myself,3)', false },         -- CLERIC
	-- class groups (CLASS.IDS 201-204): a FIGHTER_SORCERER is a mage and a fighter, as a FIGHTER_MAGE
	{ 'Class(Myself,MAGE_ALL)', true },
	{ 'Class(Myself,FIGHTER_ALL)', true },
	{ 'Class(Myself,CLERIC_ALL)', false },
	{ 'Class(Myself,THIEF_ALL)', false },
	{ 'LevelInClass(Myself,6,FIGHTER)', true },
}
-- Player1 (23 FIGHTER_SORCERER) only: its own spell class, then the vanilla Player2's (7 FIGHTER_MAGE)
local OWN = {
	{ 'LevelInClass(Myself,3,SORCERER)', true, 0 },
	{ 'LevelInClass(Myself,3,MAGE)', true, 1 },
	{ 'Class(Myself,SORCERER)', false, 0 },
	{ 'Class(Myself,MAGE)', false, 1 },
}

local function stats(sp)
	return ('class=%s LEVEL=%s LEVEL2=%s LEVEL3=%s XP=%s'):format(try(function() return sp.m_typeAI.m_Class end),
		try(EEex_Sprite_GetStat, sp, 34), try(EEex_Sprite_GetStat, sp, 68), try(EEex_Sprite_GetStat, sp, 69),
		try(function() return sp.m_baseStats.m_xp end))
end

local function evaluate()
	local p1, p2 = P(0), P(1)
	out('P1 ' .. stats(p1))
	out('P2 ' .. stats(p2))
	for _, t in ipairs(TRIGGERS) do
		local a = try(EEex_Trigger_EvalConditionalStringAsAIBase, t[1], p1)
		local b = try(EEex_Trigger_EvalConditionalStringAsAIBase, t[1], p2)
		out(('%-26s P1 (23)=%s P2 (7)=%s expected=%s'):format(t[1], tostring(a), tostring(b), tostring(t[2])))
		check(t[1] .. ' same as vanilla', a == b and a == t[2], tostring(a) .. ' / ' .. tostring(b))
	end
	local own1 = try(EEex_Trigger_EvalConditionalStringAsAIBase, 'Class(Myself,23)', p1)
	local own2 = try(EEex_Trigger_EvalConditionalStringAsAIBase, 'Class(Myself,23)', p2)
	check('Class(Myself,23) on P1 only', own1 == true and own2 == false, tostring(own1) .. ' / ' .. tostring(own2))
	for _, t in ipairs(OWN) do
		local sp = t[3] == 0 and p1 or p2
		local v = try(EEex_Trigger_EvalConditionalStringAsAIBase, t[1], sp)
		out(('%-30s P%d=%s expected=%s'):format(t[1], t[3] + 1, tostring(v), tostring(t[2])))
		check(t[1] .. ' on P' .. (t[3] + 1), v == t[2], tostring(v))
	end
end

-- Phase 2 checks: creation screen files, options, installer rows, level loss experience ------------------------

local function ui()
	local menu = type(rgChargenSteps) == 'function' and 'IEXRCU' or (type(LeUI_uiStrings) == 'table' and 'IEXRCL' or 'IEXRC')
	check(menu .. ' menu loaded', EEex_Menu_Find and EEex_Menu_Find(menu) ~= nil)
	check('IEXRC_Apply defined', type(IEXRC_Apply) == 'function')
	check('IEX_Multiclass_SetOption defined', type(IEX_Multiclass_SetOption) == 'function')
	check('weapons option accepted', IEX_Multiclass_SetOption and IEX_Multiclass_SetOption('weapons', 0) == true)
	check('races option accepted', IEX_Multiclass_SetOption and IEX_Multiclass_SetOption('races', 0) == true)
	local c = IEX_Multiclass_Classes and IEX_Multiclass_Classes()
	out('IEX_Multiclass_Classes: ' .. tostring(c and #c))
	if IEX_Multiclass_RaceAllowed then
		-- printed for the report (the answer depends on the game's CLSRCREQ.2DA): races 1-7
		local r = {}
		for race = 1, 7 do r[#r + 1] = tostring(IEX_Multiclass_RaceAllowed('FIGHTER_SORCERER', race)) end
		out('RaceAllowed FIGHTER_SORCERER races 1-7: ' .. table.concat(r, ' '))
		check('RaceAllowed answers', type(IEX_Multiclass_RaceAllowed('FIGHTER_SORCERER', 1)) == 'boolean')
	end
	local t = EEex_Resource_Load2DA and EEex_Resource_Load2DA('CLASTEXT')
	local found
	if t then
		local _, rows = t:getDimensions()
		for y = 0, rows - 1 do
			if t:getRowLabel(y) == 'FIGHTER_SORCERER' then found = y end
		end
	end
	if found then
		local mixed = tonumber(t:getAtPoint(4, found))
		local text = mixed and Infinity_FetchString(mixed)
		out('CLASTEXT FIGHTER_SORCERER mixed=' .. tostring(mixed) .. ' "' .. tostring(text) .. '"')
		check('CLASTEXT row has the name', text == 'Fighter/Sorcerer', tostring(text))
	else
		out('CLASTEXT has no FIGHTER_SORCERER row (WeiDU component not installed in this copy)')
	end
end

local function drain()
	local p1, p2, p3 = P(0), P(1), P(2)
	S.xpBefore = { try(EEex_Sprite_GetStat, p1, 44), try(EEex_Sprite_GetStat, p2, 44) }
	for _, sp in ipairs({ p1, p2 }) do
		pcall(EEex_GameObject_ApplyEffect, sp, { effectID = 216, effectAmount = 1, durationType = 0, duration = 30,
			sourceID = sp.m_id, sourceTarget = sp.m_id })
	end
	if p3 then
		setClass(p3, 23)
		S.p3 = true
	end
end

local function drainCheck()
	local p1, p2, p3 = P(0), P(1), P(2)
	local a, b = try(EEex_Sprite_GetStat, p1, 44), try(EEex_Sprite_GetStat, p2, 44)
	out(('level drain: XP stat P1 (23) %s -> %s, P2 (7) %s -> %s; P1 %s'):format(tostring(S.xpBefore[1]), tostring(a),
		tostring(S.xpBefore[2]), tostring(b), stats(p1)))
	check('drained IEX class keeps experience', type(a) == 'number' and a > 0, tostring(a))
	check('drained vanilla multiclass keeps experience', type(b) == 'number' and b > 0, tostring(b))
	if S.p3 then
		pcall(EEex_GameObject_ApplyEffect, p3, { effectID = 96, effectAmount = 1, dwFlags = 0, durationType = 1,
			sourceID = p3.m_id, sourceTarget = p3.m_id })
	end
end

local function levelCheck()
	if not S.p3 then return end
	local p3 = P(2)
	local xp = try(function() return p3.m_baseStats.m_xp end)
	out('op96 permanent -1 level on P3 (23): ' .. stats(p3))
	check('permanent level change keeps experience', type(xp) == 'number' and xp > 0, tostring(xp))
end

local function finish()
	out(('summary: %d pass, %d fail'):format(S.passes, S.fails))
	S.state = 'done'
	S.status('DONE ' .. S.passes .. ' pass ' .. S.fails .. ' fail')
end

local STEPS = {
	{ 1, tableInfo },
	{ 2, setup },
	{ 5, evaluate },
	{ 6, ui },
	{ 7, drain },
	{ 10, drainCheck },
	{ 12, levelCheck },
	{ 13, finish },
}

local function tickWorld()
	S.ticks = S.ticks + 1
	local tk = Infinity_GetClockTicks()
	S.t0 = S.t0 or tk
	local elapsed = (tk - S.t0) / 1000
	S.done = S.done or {}
	if S.ticks % 30 == 0 then dismissDialog() unpause() end
	for i, st in ipairs(STEPS) do
		if not S.done[i] and elapsed >= st[1] then
			S.done[i] = true
			local ok, err = pcall(st[2])
			if not ok then check('step ' .. st[1], false, tostring(err)) end
		end
	end
end

function MC_Tick()
	if S.state == 'world' then
		local ok, err = pcall(tickWorld)
		if not ok then S.status('tick error ' .. tostring(err)) end
	end
	return false
end

-- Boot (as tools/damagetest) --------------------------------------------------------------------------------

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
	if not Infinity_IsMenuOnStack('MC_TICK') then Infinity_PushMenu('MC_TICK') end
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
	pcall(EEex_Menu_LoadFile, 'MC')
	wrapGlobal('getTitle', tickStart)
	wrapGlobal('getLoadMenuTitle', tickLoad)
	S.mainAt = Infinity_GetClockTicks()
	S.status('main file loaded')
end) end)

pcall(EEex_GameState_AddInitializedListener, function() pcall(enterWorld, 'initialized') end)

S.status('probe loaded')
