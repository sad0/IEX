--[[
IEX #15 play check with real mods: load save "I15", spawn waves of hostile creatures around the party and let the
game fight for about two minutes, the party's own AI and the mods' Lua (cdtweaks feats, Tweaks Anthology, BGBot,
SadoEE...) running as in a normal game. The EEex functions changed for IEX #15 are wrapped: each call is counted,
and an error inside one is recorded (then raised again, so the mod sees the same error).
Same driver as probe.lua: one ScrollLock press from run.sh = one tick. Output: Baldur.lua keys I15 / L0001...
--]]
I15 = I15 or {}
local S = I15
S.n = S.n or 0
local function emit(s)
	s = tostring(s):gsub("[\r\n]", ' '):gsub("'", '`')
	S.n = S.n + 1
	pcall(Infinity_SetINIValue, 'I15', ('L%04d'):format(S.n), s)
	print('I15|' .. s)
end
local function p(s) s = tostring(s) for i = 1, #s, 400 do emit(s:sub(i, i + 399)) end end
function S.status(s)
	pcall(Infinity_SetINIValue, 'I15', 'S', (tostring(s):gsub("'", '`')))
	print('I15|STATUS ' .. tostring(s))
end

local TICKS = tonumber(I15_PLAYTICKS) or 170
local WATCH = {
	'EEex_Sprite_GetAllOfTypeInRange', 'EEex_Sprite_GetAllOfTypeStringInRange', 'EEex_Sprite_ForAllOfTypeInRange',
	'EEex_Sprite_ForAllOfTypeStringInRange', 'EEex_Sprite_CountAllOfTypeInRange', 'EEex_Sprite_CountAllOfTypeStringInRange',
	'EEex_Area_GetAllOfTypeInRange', 'EEex_Area_GetAllOfTypeStringInRange', 'EEex_Area_ForAllOfTypeInRange',
	'EEex_Area_ForAllOfTypeStringInRange', 'EEex_Area_CountAllOfTypeInRange', 'EEex_Area_CountAllOfTypeStringInRange',
	'EEex_GameObject_ApplyEffect', 'EEex_Sprite_GetCastTimerPercentage', 'EEex_Sprite_GetModalTimerPercentage',
	'EEex_Sprite_GetContingencyTimer', 'EEex_Sprite_GetContingencyTimerPercentage', 'EEex_Resource_Demand',
	'EEex_Resource_Get2DARowColumnsIterator', 'EEex_Resource_Get2DARowColumnsByLabelIterator',
	'EEex_Resource_Get2DARowValuesIterator', 'EEex_Resource_Get2DARowTableIterator',
}
S.calls, S.errs = {}, {}
local function wrap(name)
	local f = rawget(_G, name)
	if type(f) ~= 'function' or S.calls[name] then return end
	S.calls[name] = 0
	_G[name] = function(...)
		S.calls[name] = S.calls[name] + 1
		local r = table.pack(pcall(f, ...))
		if not r[1] then
			S.errs[#S.errs + 1] = name .. ': ' .. tostring(r[2])
			error(r[2], 0)
		end
		return table.unpack(r, 2, r.n)
	end
end
-- Methods (sprite:getAllOfTypeInRange...) point at the same functions: rebind them to the wrappers.
local METHODS = {
	CGameSprite = { getAllOfTypeInRange = 'EEex_Sprite_GetAllOfTypeInRange', getAllOfTypeStringInRange = 'EEex_Sprite_GetAllOfTypeStringInRange',
		forAllOfTypeInRange = 'EEex_Sprite_ForAllOfTypeInRange', forAllOfTypeStringInRange = 'EEex_Sprite_ForAllOfTypeStringInRange',
		countAllOfTypeInRange = 'EEex_Sprite_CountAllOfTypeInRange', countAllOfTypeStringInRange = 'EEex_Sprite_CountAllOfTypeStringInRange',
		getCastTimerPercentage = 'EEex_Sprite_GetCastTimerPercentage', getModalTimerPercentage = 'EEex_Sprite_GetModalTimerPercentage',
		getContingencyTimer = 'EEex_Sprite_GetContingencyTimer', getContingencyTimerPercentage = 'EEex_Sprite_GetContingencyTimerPercentage',
		applyEffect = 'EEex_GameObject_ApplyEffect' },
	CGameObject = { applyEffect = 'EEex_GameObject_ApplyEffect' },
	CGameArea = { getAllOfTypeInRange = 'EEex_Area_GetAllOfTypeInRange', getAllOfTypeStringInRange = 'EEex_Area_GetAllOfTypeStringInRange',
		forAllOfTypeInRange = 'EEex_Area_ForAllOfTypeInRange', forAllOfTypeStringInRange = 'EEex_Area_ForAllOfTypeStringInRange',
		countAllOfTypeInRange = 'EEex_Area_CountAllOfTypeInRange', countAllOfTypeStringInRange = 'EEex_Area_CountAllOfTypeStringInRange' },
}
local function wrapAll()
	for _, name in ipairs(WATCH) do wrap(name) end
	for cls, m in pairs(METHODS) do
		local t = rawget(_G, cls)
		if type(t) == 'table' then
			for k, name in pairs(m) do
				if rawget(t, k) ~= nil and type(rawget(_G, name)) == 'function' then pcall(function() t[k] = _G[name] end) end
			end
		end
	end
end
-- Wrapped at once (mods' listeners registered later capture the wrappers) and again in the world (late definitions).
wrapAll()

local function P(i) return EEex_Sprite_GetInPortrait(i) end
local function queue(s, sp) local ok, e = pcall(EEex_Action_QueueResponseStringOnAIBase, s, sp) if not ok then p('queue error ' .. tostring(e)) end end
local function paused() local ok, r = pcall(function() return worldScreen:CheckIfPaused() end) return ok and r end
local function setPause(on) if (paused() and true or false) ~= on then pcall(function() worldScreen:TogglePauseGame(true) end) end end
local function report(tag)
	local parts = {}
	for _, name in ipairs(WATCH) do
		local c = S.calls[name]
		if c and c > 0 then parts[#parts + 1] = name:gsub('^EEex_', '') .. '=' .. c end
	end
	p(tag .. ' calls ' .. (#parts > 0 and table.concat(parts, ' ') or 'none') .. ' | errors ' .. #S.errs)
end
local WAVE = { 'ORC01', 'ORC01', 'GNOLL', 'GNOLL', 'KOBOLD', 'ORC01' }
local RING = { { 260, 0 }, { -260, 0 }, { 0, 240 }, { 0, -240 }, { 200, 200 }, { -200, -200 } }
local function wave()
	local me = P(0)
	if not me then return end
	for i, cre in ipairs(WAVE) do
		local o = RING[i]
		queue(('CreateCreature("%s",[%d.%d],0)'):format(cre, me.m_pos.x + o[1], me.m_pos.y + o[2]), me)
	end
	for i = 0, 5 do
		local m = P(i)
		if m then queue('AttackReevaluate(NearestEnemyOf(Myself),30)', m) end
	end
end
local function partyHP()
	local out = {}
	for i = 0, 5 do
		local m = P(i)
		if m then
			local ok, hp = pcall(function() return m.m_baseStats.m_hitPoints end)
			out[#out + 1] = ok and tostring(hp) or '?'
		end
	end
	return table.concat(out, '/')
end

local function inWorld()
	local ok, r = pcall(function() return P(0) ~= nil and e:GetActiveEngine() == worldScreen end)
	return ok and r
end
local function onKey()
	if S.state == 'done' then return end
	if not S.state then
		S.state = 'loadscreen'
		S.status('opening load screen - keys')
		startEngine:OnLoadGameButtonClick()
	elseif S.state == 'loadscreen' then
		for _, f in ipairs(gameSaves and gameSaves.files or {}) do
			if (tostring(f.slotName or '') .. '|' .. tostring(f.fileName or '')):find('I15', 1, true) then
				S.state = 'loading'
				S.status('loading - keys')
				loadScreen:LoadGame(f.fileName)
				return
			end
		end
		S.status('save not found')
	elseif S.state == 'loading' and inWorld() then
		wrapAll()
		S.state, S.tick = 'play', 0
		local m = P(0)
		local area = '?'
		pcall(function() area = m.m_pArea.m_resref:get() end)
		p('PLAY|world area ' .. area .. ' party HP ' .. partyHP())
		report('PLAY|start')
		for i = 0, 5 do
			local mm = P(i)
			-- keep the party alive (minimum 1 HP) so the fight goes on; no other change
			if mm then pcall(EEex_GameObject_ApplyEffect, mm, { effectID = 208, effectAmount = 1, durationType = 0, duration = 3000,
				sourceID = mm.m_id, sourceTarget = mm.m_id }) end
		end
		setPause(false)
		wave()
		S.status('play 0/' .. TICKS)
	elseif S.state == 'play' then
		S.tick = S.tick + 1
		setPause(false)
		if S.tick % 40 == 0 then wave() end
		if S.tick % 20 == 0 then report(('PLAY|tick %d HP %s'):format(S.tick, partyHP())) end
		if S.tick >= TICKS then
			report('PLAY|end')
			for i, err in ipairs(S.errs) do if i <= 20 then p('PLAY|error ' .. err) end end
			S.state = 'done'
			S.status('DONE')
			return
		end
		S.status('play ' .. S.tick .. '/' .. TICKS)
	end
end
pcall(EEex_Key_AddPressedListener, function(key)
	if key == EEex_Key_GetFromName('ScrollLock') then
		local ok, err = pcall(onKey)
		if not ok then p('key error ' .. tostring(err)) end
	end
end)
S.status('play loaded')
