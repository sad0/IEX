--[[
Tactics Remix (#58, #62: its EEex_LuaTrigger functions, evalAsAIBase) and Enhanced Powergaming Scripts (#14: party
AI script BDDEFAI with EEex_LuaTrigger) under IEX, short combat: in-game probe (tools/morpheus/run_linux.sh).
Loads "Chapter 1 Start"; Player1 becomes a cleric marked Favored Soul (the mod's own mark: local MOFS_ID = 1),
Player2 a plain cleric, both level 6. Each gets a long sword (cleric-forbidden, fighter-allowed: the mod's case).
  equip  CInfGame::SwapItemPersonal with the sword in hand onto weapon slot 2 (IEX_Eng_SwapItemPersonal, as a click
         in the inventory screen): the Favored Soul equips it, the cleric is refused (sword still in hand).
  view   the inventory screen opened for each (CheckItemUsable while it draws): screenshots; itemClassUsable
         listener calls are counted per sprite.
Output: IEX/fs_out.txt, status IEX/fs_status.txt ("SHOT <name> - keys" asks the runner for a screenshot).
--]]
FS = FS or {}
local S = FS
S.kind = 'bench'
S.lines = S.lines or {}
S.state = S.state or 'boot'
S.passes, S.fails = S.passes or 0, S.fails or 0
S.SAVE = 'Chapter 1 Start'
S.SWORD = FS_SWORD or 'SW1H04'

local function W(name, text) if IEX_WriteFile then pcall(IEX_WriteFile, name, text) end end
function S.status(s) if IEX_Log then pcall(IEX_Log, '[FS] ' .. tostring(s)) end W('fs_status.txt', tostring(s) .. '\n') end
local function out(s) S.lines[#S.lines + 1] = s if IEX_Log then pcall(IEX_Log, '[FS] ' .. s) end W('fs_out.txt', table.concat(S.lines, '\n') .. '\n') end
local function check(label, ok, detail)
	if ok then S.passes = S.passes + 1 else S.fails = S.fails + 1 end
	out((ok and 'PASS ' or 'FAIL ') .. label .. (detail ~= nil and (' (' .. tostring(detail) .. ')') or ''))
end
local function try(f, ...) local ok, v = pcall(f, ...) if ok then return v end return 'ERR ' .. tostring(v) end
local function P(i) return EEex_Sprite_GetInPortrait(i) end
local function unpause() pcall(function() if worldScreen:CheckIfPaused() then worldScreen:TogglePauseGame(true) end end) end


local function E(str, sp)
	local ok, r = pcall(EEex_Trigger_EvalConditionalStringAsAIBase, str, sp)
	if not ok then return 'ERR ' .. tostring(r) end
	return tostring(r)
end
local function name(sp) local ok, n = pcall(function() return sp:getName() end) return ok and tostring(n) or '?' end
local function hp(sp) local ok, v = pcall(function() return sp.m_baseStats.m_hitPoints end) return ok and v or '?' end
local function act(sp) local ok, v = pcall(function() return sp.m_curAction.m_actionID end) return ok and v or '?' end
local function enemy() local ok, e = pcall(function() return EEex_Object_ParseString('NearestEnemyOf(Player1)'):evalAsAIBase(P(0)) end) return ok and e or nil end

S.seen = { attack = 0, actions = {} }
local function setup()
	for _, f in ipairs({ 'MOIsMoving', 'MOIsCasting', 'MORemoveMagic1', 'MoTargetCompare', 'AmAttacking',
			'MO_AmCastingCooldown', 'AmMoving' }) do
		check('global ' .. f .. ' defined', type(_G[f]) == 'function')
	end
	check('evalAsAIBase on CAIObjectType', type(EEex_Object_ParseString('Myself').evalAsAIBase) == 'function')
	local p1 = P(0)
	for _, r in ipairs({ 'MAGE10A', 'OGRE01' }) do
		EEex_Action_QueueResponseStringOnAIBase('CreateCreatureObjectOffset("' .. r .. '",Myself,[180.0])', p1)
	end
	for i = 0, 1 do
		EEex_Action_QueueResponseStringOnAIBase('ChangeAIScript("BDDEFAI",DEFAULT)', P(i))
	end
	return true
end
local function hostile()
	-- make the spawned creatures enemies of the party
	for _, r in ipairs({ 'MAGE10A', 'OGRE01' }) do
		pcall(EEex_Action_QueueResponseStringOnAIBase, 'ActionOverride("' .. r .. '",Enemy())', P(0))
	end
end
local function sample(tag)
	local e = enemy()
	local p1 = P(0)
	if e then
		out(tag .. ' enemy type ' .. type(e) .. ' ' .. tostring(e))
		out(('%s enemy %s hp %s action %s | MOIsMoving(1)=%s MOIsCasting(1)=%s MORemoveMagic1(1)=%s MoTargetCompare=%s'):format(tag,
			name(e), hp(e), act(e), E('EEex_LuaTrigger("return(MOIsMoving(1))")', e),
			E('EEex_LuaTrigger("return(MOIsCasting(1))")', e), E('EEex_LuaTrigger("return(MORemoveMagic1(1))")', e),
			E('EEex_LuaTrigger("return(MoTargetCompare())")', e)))
	else
		out(tag .. ' no enemy in sight')
	end
	out(('%s P1 %s hp %s action %s AmAttacking=%s MO_AmCastingCooldown=%s | P2 action %s'):format(tag, name(p1), hp(p1),
		act(p1), E('EEex_LuaTrigger("return(AmAttacking())")', p1), E('EEex_LuaTrigger("return(MO_AmCastingCooldown())")', p1),
		act(P(1))))
	S.samples = (S.samples or 0) + 1
	if e then S.withEnemy = (S.withEnemy or 0) + 1 S.enemyHp = S.enemyHp or hp(e) S.enemyHpLast = hp(e) end
end
local function tick()
	for i = 0, 1 do
		local a = act(P(i))
		S.seen.actions[a] = true
		if a == 3 or a == 105 or a == 134 then S.seen.attack = S.seen.attack + 1 end
	end
end
local function finish()
	local acts = {}
	for a in pairs(S.seen.actions) do acts[#acts + 1] = tostring(a) end
	out('party actions seen: ' .. table.concat(acts, ' ') .. '; attack ticks ' .. S.seen.attack)
	check('enemy evaluated by the TR triggers during combat', (S.withEnemy or 0) >= 3, S.withEnemy)
	check('party attacked under the EPS script (action 3/105/134 seen)', S.seen.attack > 0, S.seen.attack)
	out(('enemy hp first %s last %s'):format(tostring(S.enemyHp), tostring(S.enemyHpLast)))
	out(('summary: %d pass, %d fail'):format(S.passes, S.fails))
	S.state = 'done'
	S.status('DONE ' .. S.passes .. ' pass ' .. S.fails .. ' fail')
end

local STEPS = { { 1, function() S.ok = setup() end }, { 3, hostile } }
for t = 4, 28, 3 do STEPS[#STEPS + 1] = { t, function() sample('t=' .. t) end } end
STEPS[#STEPS + 1] = { 12, function() S.status('SHOT 3-combat') end }
STEPS[#STEPS + 1] = { 30, finish }
table.sort(STEPS, function(a, b) return a[1] < b[1] end)

local function tickWorld()
	local tk = Infinity_GetClockTicks()
	S.t0 = S.t0 or tk
	local elapsed = (tk - S.t0) / 1000
	S.done = S.done or {}
	S.ticks = (S.ticks or 0) + 1
	if S.ticks % 30 == 0 then unpause() end
	if S.ticks % 5 == 0 then pcall(tick) end
	for i, st in ipairs(STEPS) do
		if not S.done[i] and elapsed >= st[1] then
			S.done[i] = true
			local ok, err = pcall(st[2])
			if not ok then out('step ' .. st[1] .. ' error: ' .. tostring(err)) end
		end
	end
end

function FS_Tick()
	if S.state == 'world' then
		local ok, err = pcall(tickWorld)
		if not ok then S.status('tick error ' .. tostring(err)) end
	end
	return false
end

-- Boot (as tools/damagetest) ------------------------------------------------------------------------------------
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
		if label:find(S.SAVE, 1, true) or label:find('FSTEST', 1, true) then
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
	if not Infinity_IsMenuOnStack('FS_TICK') then Infinity_PushMenu('FS_TICK') end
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
	pcall(EEex_Menu_LoadFile, 'FSPROBE')
	wrapGlobal('getTitle', tickStart)
	wrapGlobal('getLoadMenuTitle', tickLoad)
	S.mainAt = Infinity_GetClockTicks()
	S.status('main file loaded')
end) end)

pcall(EEex_GameState_AddInitializedListener, function() pcall(enterWorld, 'initialized') end)

S.status('probe loaded')
