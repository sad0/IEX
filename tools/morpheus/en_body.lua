--[[
Radiant and Negative Energy (morpheus-tweaks #10, test copy installed against IEX's EEex alias) under IEX: in-game
probe (tools/morpheus/run_linux.sh). A skeleton (undead: False Dawn's op324 lets only undead through) is spawned; False Dawn (SPPR609, converted by the mod to opcode 402 ->
MOENHIT) is applied on it (opcode 326). Checks: MOENHIT runs, the ogre loses HP, MOEnergyRecord answers for the record screen.
Not shipped.
--]]
FS = FS or {}
local S = FS
S.kind = 'energy'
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



local function hp(sp) local ok, v = pcall(function() return sp.m_baseStats.m_hitPoints end) return ok and v or nil end
local function ogre() local ok, e = pcall(function() return EEex_Object_ParseString('NearestEnemyOf(Player1)'):evalAsAIBase(P(0)) end) return ok and e or nil end
S.calls = S.calls or {}
local function setup()
	check('MOENHIT defined (M_MOEN.lua loaded)', type(MOENHIT) == 'function')
	check('MOEnergyRecord defined (M_MOENRC.lua loaded)', type(MOEnergyRecord) == 'function')
	for _, f in ipairs({ 'MOENHIT', 'MOENWND', 'MOENDRN', 'MOENTURN', 'MOENPAL', 'MOENCEL' }) do
		local orig = _G[f]
		if type(orig) == 'function' then
			_G[f] = function(effect, target, ...)
				S.calls[f] = (S.calls[f] or 0) + 1
				local ok, r = pcall(orig, effect, target, ...)
				if not ok then out(f .. ' error: ' .. tostring(r)) S.errors = (S.errors or 0) + 1 return end
				return r
			end
		end
	end
	EEex_Action_QueueResponseStringOnAIBase('CreateCreatureObjectOffset("SKELET01",Myself,[220.0])', P(0))
end
local function cast()
	local e = ogre()
	S.hp0 = e and hp(e)
	out('ogre before: ' .. tostring(e and e:getName()) .. ' hp ' .. tostring(S.hp0) .. ' radiant resist stat ok '
		.. tostring(e and pcall(function() return e:getStat(1) end)))
	for i = 0, 1 do pcall(EEex_Action_QueueResponseStringOnAIBase, 'ChangeAIScript("",DEFAULT)', P(i)) end
	-- the converted spell applied on the ogre itself (instant: no casting, range or line of sight involved)
	if e then
		-- opcode 326 (apply effects list): the spell's own effects on the ogre, no projectile
		local ok, err = pcall(function() e:applyEffect{ effectID = 326, res = 'SPPR609', durationType = 1,
			sourceID = P(0).m_id, m_flags = 2 } end)
		out('False Dawn applied: ' .. (ok and 'ok' or ('error ' .. tostring(err))) .. ', MOENHIT calls ' ..
			tostring(S.calls.MOENHIT) .. ', ogre hp ' .. tostring(S.hp0) .. ' -> ' .. tostring(hp(e)))
	end
end
local function direct()
	S.callsBefore = S.calls.MOENHIT or 0
	local e = ogre()
	S.hpDirect = e and hp(e)
	-- opcode 402 straight on the ogre, packet 1 (radiant 3d6 as the mod's False Dawn rows)
	local ok, err = pcall(function() e:applyEffect{ effectID = 402, res = 'MOENHIT', dwFlags = 1, durationType = 1,
		sourceID = P(0).m_id, m_flags = 2 } end)
	S.hpDirectAfter = e and hp(e)
	out('direct opcode 402: ' .. (ok and 'applied' or ('error ' .. tostring(err))) .. ', MOENHIT calls now '
		.. tostring(S.calls.MOENHIT) .. ', ogre hp ' .. tostring(S.hpDirect) .. ' -> ' .. tostring(e and hp(e)))
	S.directCalls = (S.calls.MOENHIT or 0) - S.callsBefore
end
local function sample(tag)
	local e = ogre()
	local calls = {}
	for k, v in pairs(S.calls) do calls[#calls + 1] = k .. '=' .. v end
	out(('%s ogre hp %s; calls %s'):format(tag, tostring(e and hp(e)), table.concat(calls, ' ')))
	if e then S.hpLast = hp(e) end
end
local function finish()
	local rows = nil
	local ok, err = pcall(function()
		local p1 = P(0)
		rows = MOEnergyRecord(p1.m_id, 'heading', 'end')
	end)
	out('MOEnergyRecord: ' .. (ok and (type(rows) .. ' ' .. tostring(rows)):sub(1, 200) or ('error ' .. tostring(err))))
	check('MOEnergyRecord runs', ok)
	check('False Dawn (opcode 326) reached MOENHIT', (S.spellCalls or 0) > 0, S.spellCalls)
	check('opcode 402 applied from Lua reached MOENHIT', (S.directCalls or 0) > 0, S.directCalls)
	check('direct opcode 402 took HP at once', S.hpDirect and S.hpDirectAfter and S.hpDirectAfter < S.hpDirect,
		tostring(S.hpDirect) .. ' -> ' .. tostring(S.hpDirectAfter))
	check('the skeleton lost HP to False Dawn (or died)', S.hp0 and (S.spellHp == nil or S.spellHp < S.hp0), tostring(S.hp0) .. ' -> ' .. tostring(S.spellHp))
	check('no error in the energy functions', (S.errors or 0) == 0, S.errors)
	out(('summary: %d pass, %d fail'):format(S.passes, S.fails))
	S.state = 'done'
	S.status('DONE ' .. S.passes .. ' pass ' .. S.fails .. ' fail')
end
local function afterSpell()
	sample('t=5.5')
	S.spellCalls = S.calls.MOENHIT or 0
	S.spellHp = S.hpLast
	-- an ogre for the direct opcode 402 test (the skeleton is dead or nearly)
	EEex_Action_QueueResponseStringOnAIBase('CreateCreatureObjectOffset("OGRE01",Myself,[220.0])', P(0))
end
local STEPS = { { 1, setup }, { 4, cast }, { 5.5, afterSpell }, { 6, function() sample('t=6') end }, { 7, function() S.status('SHOT 5-energy') end },
	{ 8, direct }, { 9, function() sample('t=9') end }, { 12, function() sample('t=12') end }, { 14, finish } }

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
