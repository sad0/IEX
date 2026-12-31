--[[
IEX #15 black-box probe. Same file under EEex 1.3.1 (reference) and IEX: only public API names are called, and every
call is wrapped (a missing function is reported, not fatal). Our own code; no EEex source read.
Save "I15" (Chapter 1 Start). Steps advance on ScrollLock presses sent by run.sh. Output: Baldur.lua keys I15 / L0001...
(Infinity_SetINIValue writes at once) and print('I15|...').

Sections: a/f object searches (line of sight, self, terrain tables, Area ForAll / CountAll argument order),
c STO header, d 2DA iterators, e ApplyEffect fields and caster level (I15LVL.SPL from gen_spl.py), g spell states,
b cast / modal / contingency timers.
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

-- ---------- helpers ----------
local function P(i) return EEex_Sprite_GetInPortrait(i) end
local function fmt(v)
	if type(v) == 'table' then
		local parts = {}
		for i = 1, math.min(#v, 24) do parts[#parts + 1] = fmt(v[i]) end
		return '{' .. table.concat(parts, ',') .. (#v > 24 and ',...' or '') .. '}'
	elseif type(v) == 'number' and v ~= math.floor(v) then
		return ('%.3f'):format(v)
	end
	return tostring(v)
end
local function try(label, f, ...)
	local r = table.pack(pcall(f, ...))
	if not r[1] then p(label .. ' ERR ' .. tostring(r[2])) return nil, false end
	local out = {}
	for i = 2, r.n do out[#out + 1] = fmt(r[i]) end
	return r, true, table.concat(out, ' ')
end
local function exists(name) return type(rawget(_G, name)) end
local function queue(s, sp) local ok, e = pcall(EEex_Action_QueueResponseStringOnAIBase, s, sp) if not ok then p('queue error ' .. tostring(e)) end end
local function now(s, sp)
	local ok, e = pcall(EEex_Action_ExecuteResponseStringOnAIBaseInstantly, s, sp)
	if not ok then p('now error ' .. tostring(e)) queue(s, sp) end
end
local function apply(sp, t)
	t.sourceID = t.sourceID or sp.m_id
	t.sourceTarget = t.sourceTarget or sp.m_id
	local ok, e = pcall(EEex_GameObject_ApplyEffect, sp, t)
	if not ok then p('apply error ' .. tostring(e)) end
end
local function paused() local ok, r = pcall(function() return worldScreen:CheckIfPaused() end) return ok and r end
local function setPause(on) if (paused() and true or false) ~= on then pcall(function() worldScreen:TogglePauseGame(true) end) end end
local function nameOf(sp) local ok, n = pcall(EEex_Sprite_GetName, sp) return ok and tostring(n) or '?' end
local function dist(a, b)
	local dx, dy = a.m_pos.x - b.m_pos.x, a.m_pos.y - b.m_pos.y
	return math.floor(math.sqrt(dx * dx + dy * dy) + 0.5)
end
local function field(o, k) local ok, v = pcall(function() return o[k] end) if ok then return v end return '<no>' end
local function resref(v)
	if type(v) == 'string' then return v end
	local ok, s = pcall(function() return v:get() end)
	if ok then return tostring(s) end
	return fmt(v)
end
-- ids of a search result, sorted; 'S' marks the searcher, 'T<n>' a ring orc, else the id
local function label(o)
	local id = field(o, 'm_id')
	if S.me and id == S.me.m_id then return 'S' end
	if S.ring and S.ring[id] then return 'T' .. S.ring[id] end
	return nameOf(o) .. '#' .. tostring(id)
end
local function idsOf(list)
	if type(list) ~= 'table' then return 'not a table: ' .. type(list) end
	local r = {}
	for _, o in ipairs(list) do r[#r + 1] = label(o) end
	table.sort(r)
	return #r .. ' [' .. table.concat(r, ' ') .. ']'
end
local function stat(sp, n)
	local ok, v = pcall(EEex_Sprite_GetStat, sp, n)
	if ok then return v end
	return '?'
end
local function effects(sp)
	local list = {}
	pcall(EEex_Utility_IterateCPtrList, sp.m_timedEffectList, function(e) list[#list + 1] = e end)
	return list
end

-- ---------- setup: party safe, 8 orcs in a ring around Player1 (some behind walls) ----------
local RING = { { 220, 0 }, { -220, 0 }, { 0, 200 }, { 0, -200 }, { 380, 260 }, { -380, 260 }, { 380, -260 }, { -380, -260 } }
local SETUP = {
	function()
		S.me = P(0)
		for i = 0, 5 do
			local m = P(i)
			if m then
				apply(m, { effectID = 208, effectAmount = 40, durationType = 0, duration = 3000 })
				apply(m, { effectID = 17, effectAmount = 500, dwFlags = 0, durationType = 1 })
			end
		end
		S.base = { x = S.me.m_pos.x, y = S.me.m_pos.y }
		for _, o in ipairs(RING) do
			queue(('CreateCreature("ORC01",[%d.%d],0)'):format(S.base.x + o[1], S.base.y + o[2]), S.me)
		end
		setPause(false)
		return true
	end,
	function()
		local ok, list = pcall(EEex_Sprite_GetAllOfTypeStringInRange, S.me, '[ANYONE]', 3000, 0)
		local orcs = {}
		for _, o in ipairs(ok and type(list) == 'table' and list or {}) do
			if nameOf(o) == 'Orc' then orcs[#orcs + 1] = o end
		end
		S.neutral = S.neutral or {}
		for _, o in ipairs(orcs) do
			if not S.neutral[o.m_id] then
				now('ChangeEnemyAlly(Myself,NEUTRAL) ClearActions(Myself) ChangeAIScript("",OVERRIDE) ChangeAIScript("",CLASS) ' ..
					'ChangeAIScript("",RACE) ChangeAIScript("",GENERAL) ChangeAIScript("",DEFAULT)', o)
				S.neutral[o.m_id] = true
			end
		end
		S.tries = (S.tries or 0) + 1
		if #orcs < #RING and S.tries < 20 then return 'again' end
		setPause(true)
		table.sort(orcs, function(a, b) return a.m_id < b.m_id end)
		S.ring, S.orcs = {}, orcs
		for i, o in ipairs(orcs) do
			S.ring[o.m_id] = i
			p(('ring T%d id %d dist %d pos %d,%d'):format(i, o.m_id, dist(o, S.me), o.m_pos.x, o.m_pos.y))
		end
		p(('searcher S id %d pos %d,%d area %s'):format(S.me.m_id, S.me.m_pos.x, S.me.m_pos.y, resref(field(S.me.m_pArea, 'm_resref'))))
		for i = 0, 5 do local m = P(i) if m then now('ClearActions(Myself)', m) end end
		return true
	end,
}

-- ---------- steps: each a function run on one key press; 'wait' = run again on the next press ----------
local ALL5 = { 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5 }
local ALLFF = { 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255 }
local DEFT = { 255, 5, 5, 5, 5, 5, 5, 5, 5, 5, 255, 5, 5, 255, 5, 5 }
local LOSV = { { 'nil', nil }, { 'true', true }, { 'false', false }, { '0', 0 }, { '1', 1 } }
local R = 1000

local STEPS = {}
SECTION = 'search'
local function step(f) STEPS[#STEPS + 1] = { f = f, section = SECTION } end

-- a) searches
step(function()
	p('A|exists Sprite_GetAll=' .. exists('EEex_Sprite_GetAllOfTypeInRange') .. ' Area_GetAll=' .. exists('EEex_Area_GetAllOfTypeInRange') ..
		' ParseString=' .. exists('EEex_Object_ParseString') .. ' Area_ForAll=' .. exists('EEex_Area_ForAllOfTypeInRange') ..
		' Area_CountAll=' .. exists('EEex_Area_CountAllOfTypeInRange') .. ' Area_ForAllStr=' .. exists('EEex_Area_ForAllOfTypeStringInRange') ..
		' Area_CountAllStr=' .. exists('EEex_Area_CountAllOfTypeStringInRange'))
	local ok, t = pcall(EEex_Object_ParseString, '[ANYONE]')
	S.anyone = ok and t or nil
	p('A|ParseString ok=' .. tostring(ok) .. ' type=' .. type(t))
end)
step(function()
	for _, v in ipairs(LOSV) do
		local r, ok = try('A|SpriteStr LOS=' .. v[1], EEex_Sprite_GetAllOfTypeStringInRange, S.me, '[ANYONE]', R, v[2])
		if ok then p('A|SpriteStr LOS=' .. v[1] .. ' -> ' .. idsOf(r[2])) end
		if S.anyone then
			r, ok = try('A|Sprite LOS=' .. v[1], EEex_Sprite_GetAllOfTypeInRange, S.me, S.anyone, R, v[2])
			if ok then p('A|Sprite LOS=' .. v[1] .. ' -> ' .. idsOf(r[2])) end
		end
	end
end)
step(function()
	local a, x, y = S.me.m_pArea, S.me.m_pos.x, S.me.m_pos.y
	for _, v in ipairs(LOSV) do
		local r, ok = try('A|AreaStr LOS=' .. v[1], EEex_Area_GetAllOfTypeStringInRange, a, x, y, '[ANYONE]', R, v[2])
		if ok then p('A|AreaStr LOS=' .. v[1] .. ' -> ' .. idsOf(r[2])) end
		if S.anyone then
			r, ok = try('A|Area LOS=' .. v[1], EEex_Area_GetAllOfTypeInRange, a, x, y, S.anyone, R, v[2])
			if ok then p('A|Area LOS=' .. v[1] .. ' -> ' .. idsOf(r[2])) end
		end
	end
end)
-- f) Area ForAll / CountAll: argument order (area, x, y, type, range, func, LOS...) assumed; other orders tried
step(function()
	local a, x, y = S.me.m_pArea, S.me.m_pos.x, S.me.m_pos.y
	for _, v in ipairs({ { 'nil', nil }, { 'false', false }, { '0', 0 } }) do
		local _, _, s = try('F|CountStr', EEex_Area_CountAllOfTypeStringInRange, a, x, y, '[ANYONE]', R, v[2])
		p('F|CountAllStr(area,x,y,str,range,LOS=' .. v[1] .. ') -> ' .. tostring(s))
		if S.anyone then
			_, _, s = try('F|Count', EEex_Area_CountAllOfTypeInRange, a, x, y, S.anyone, R, v[2])
			p('F|CountAll(area,x,y,type,range,LOS=' .. v[1] .. ') -> ' .. tostring(s))
		end
		local seen = {}
		local _, ok = try('F|ForAllStr', EEex_Area_ForAllOfTypeStringInRange, a, x, y, '[ANYONE]', R, function(o) seen[#seen + 1] = o end, v[2])
		p('F|ForAllStr(area,x,y,str,range,func,LOS=' .. v[1] .. ') ok=' .. tostring(ok) .. ' -> ' .. idsOf(seen))
		if S.anyone then
			seen = {}
			_, ok = try('F|ForAll', EEex_Area_ForAllOfTypeInRange, a, x, y, S.anyone, R, function(o) seen[#seen + 1] = o end, v[2])
			p('F|ForAll(area,x,y,type,range,func,LOS=' .. v[1] .. ') ok=' .. tostring(ok) .. ' -> ' .. idsOf(seen))
		end
	end
	-- func before range (the other plausible order)
	local seen = {}
	local _, ok = try('F|ForAllStr alt', EEex_Area_ForAllOfTypeStringInRange, a, x, y, '[ANYONE]', function(o) seen[#seen + 1] = o end, R)
	p('F|ForAllStr(area,x,y,str,func,range) ok=' .. tostring(ok) .. ' -> ' .. idsOf(seen))
	-- the sprite versions, for the same order check
	seen = {}
	_, ok = try('F|SpriteForAllStr', EEex_Sprite_ForAllOfTypeStringInRange, S.me, '[ANYONE]', R, function(o) seen[#seen + 1] = o end)
	p('F|SpriteForAllStr(sprite,str,range,func) ok=' .. tostring(ok) .. ' -> ' .. idsOf(seen))
	local _, _, s = try('F|SpriteCountStr', EEex_Sprite_CountAllOfTypeStringInRange, S.me, '[ANYONE]', R)
	p('F|SpriteCountAllStr(sprite,str,range) -> ' .. tostring(s))
end)
SECTION = 'sto'
-- c) STO
step(function()
	local r, ok = try('C|Demand', EEex_Resource_Demand, 'RIBALD', 'STO')
	if not ok then return end
	local h = r[2]
	p('C|Demand(RIBALD,STO) type=' .. type(h))
	if h == nil then return end
	local out = {}
	for _, k in ipairs({ 'm_nStoreType', 'm_strName', 'm_nStoreFlags', 'm_nSellMarkUp', 'm_nBuyMarkDown', 'm_nDepreciationRate',
		'm_nStealFailure', 'm_nCapacity', 'm_nBuyTypesOffset', 'm_nBuyTypesCount', 'm_nItemsOffset', 'm_nItemsCount', 'm_nLore',
		'm_nIDPrice', 'm_nDrinksOffset', 'm_nDrinksCount', 'm_nCuresOffset', 'm_nCuresCount' }) do
		local v = field(h, k)
		out[#out + 1] = k .. '=' .. (type(v) == 'number' and ('0x%x'):format(v) or fmt(v))
	end
	p('C|' .. table.concat(out, ' '))
end)
SECTION = '2da'
-- d) 2DA iterators on HAPPY.2DA (rows 1..20, columns GOOD NEUTRAL EVIL)
local function collect(it, max)
	local rows = {}
	if type(it) ~= 'function' then return 'not an iterator: ' .. type(it) end
	for _ = 1, max or 4 do
		local r = table.pack(pcall(it))
		if not r[1] then rows[#rows + 1] = 'ERR ' .. tostring(r[2]) break end
		if r.n < 2 or r[2] == nil then rows[#rows + 1] = 'end' break end
		local vals = {}
		for i = 2, r.n do vals[#vals + 1] = fmt(r[i]) end
		rows[#rows + 1] = '(' .. table.concat(vals, ',') .. ')'
	end
	return table.concat(rows, ' ')
end
local ARGS = { { 'nil', nil }, { 'true', true }, { 'false', false }, { '0', 0 }, { '1', 1 }, { '2', 2 } }
step(function()
	local ok, arr = pcall(EEex_Resource_Load2DA, 'HAPPY')
	S.arr = ok and arr or nil
	p('D|Load2DA ok=' .. tostring(ok) .. ' type=' .. type(arr))
	if not S.arr then return end
	for _, a in ipairs(ARGS) do
		local r, k = try('D|RowColumns', EEex_Resource_Get2DARowColumnsIterator, S.arr, a[2], 0, 2)
		p('D|Get2DARowColumnsIterator(arr,' .. a[1] .. ',0,2) -> ' .. (k and collect(r[2]) or '-'))
	end
	for _, a in ipairs(ARGS) do
		local r, k = try('D|RowColumnsByLabel', EEex_Resource_Get2DARowColumnsByLabelIterator, S.arr, a[2], 'GOOD', 'EVIL')
		p('D|Get2DARowColumnsByLabelIterator(arr,' .. a[1] .. ',GOOD,EVIL) -> ' .. (k and collect(r[2]) or '-'))
	end
end)
step(function()
	if not S.arr then return end
	for _, a in ipairs(ARGS) do
		local r, k = try('D|RowValues', EEex_Resource_Get2DARowValuesIterator, S.arr, 1, a[2])
		p('D|Get2DARowValuesIterator(arr,1,' .. a[1] .. ') -> ' .. (k and collect(r[2], 5) or '-'))
	end
	for _, a in ipairs(ARGS) do
		local r, k = try('D|RowValues first', EEex_Resource_Get2DARowValuesIterator, S.arr, a[2])
		p('D|Get2DARowValuesIterator(arr,' .. a[1] .. ') -> ' .. (k and collect(r[2], 5) or '-'))
	end
	for _, a in ipairs(ARGS) do
		local r, k = try('D|RowTable', EEex_Resource_Get2DARowTableIterator, S.arr, a[2])
		p('D|Get2DARowTableIterator(arr,' .. a[1] .. ') -> ' .. (k and collect(r[2], 3) or '-'))
	end
end)
step(function()
	if not S.arr then return end
	local m = {}
	for _, n in ipairs({ 'getRowColumnsIterator', 'getRowColumnsByLabelIterator', 'getRowValuesIterator', 'getRowTableIterator',
		'getRowColumnsItr', 'getRowTableItr' }) do
		m[#m + 1] = n .. '=' .. type(field(S.arr, n))
	end
	p('D|methods ' .. table.concat(m, ' '))
	for _, a in ipairs({ { 'true', true }, { 'false', false }, { '1', 1 } }) do
		local r, k = try('D|m RowColumns', function() return S.arr:getRowColumnsIterator(a[2], 0, 2) end)
		p('D|arr:getRowColumnsIterator(' .. a[1] .. ',0,2) -> ' .. (k and collect(r[2]) or '-'))
		r, k = try('D|m RowTable', function() return S.arr:getRowTableIterator(a[2]) end)
		p('D|arr:getRowTableIterator(' .. a[1] .. ') -> ' .. (k and collect(r[2], 3) or '-'))
		r, k = try('D|m RowValues', function() return S.arr:getRowValuesIterator(1, a[2]) end)
		p('D|arr:getRowValuesIterator(1,' .. a[1] .. ') -> ' .. (k and collect(r[2], 5) or '-'))
	end
	-- dimensions, for reading the answers
	local _, _, s = try('D|dims', EEex_Resource_Get2DADimensions, S.arr)
	p('D|dimensions ' .. tostring(s))
end)
SECTION = 'fields'
-- e) ApplyEffect: fields land in the effect
step(function()
	apply(S.me, { effectID = 0, effectAmount = 0, dwFlags = 0, durationType = 0, duration = 600, m_sourceRes = 'I15FLD',
		m_res2 = 'I15R2', m_res3 = 'I15R3', m_scriptName = 'I15SCRIPT', m_effectAmount3 = 33, m_effectAmount4 = 44,
		m_effectAmount5 = 55, m_casterLevel = 7, m_minLevel = 2, m_maxLevel = 9, m_sourceFlags = 0x40 })
end)
step(function()
	local found = 0
	for _, e in ipairs(effects(S.me)) do
		if resref(field(e, 'm_sourceRes')):upper() == 'I15FLD' then
			found = found + 1
			local out = {}
			for _, k in ipairs({ 'm_effectId', 'm_res2', 'm_res3', 'm_scriptName', 'm_effectAmount3', 'm_effectAmount4', 'm_effectAmount5',
				'm_casterLevel', 'm_minLevel', 'm_maxLevel', 'm_sourceFlags', 'm_duration', 'm_durationType' }) do
				local v = field(e, k)
				out[#out + 1] = k .. '=' .. ((k:find('res') or k:find('script')) and resref(v) or fmt(v))
			end
			p('E|fields ' .. table.concat(out, ' '))
		end
	end
	p('E|effects with source I15FLD: ' .. found .. ' (timed list ' .. #effects(S.me) .. ')')
	local all = {}
	for _, e in ipairs(effects(S.me)) do all[#all + 1] = fmt(field(e, 'm_effectId')) .. '/' .. resref(field(e, 'm_sourceRes')) end
	p('E|timed list: ' .. table.concat(all, ' '))
end)
SECTION = 'splstate'
-- g) spell states >= 256 (report only)
step(function()
	local names = {}
	for _, n in ipairs({ 'EEex_Sprite_GetSpellState', 'EEex_Sprite_SetSpellState', 'EEex_Sprite_HasSpellState', 'EEex_Sprite_GetSpellStates',
		'EEex_Sprite_GetLocalVariable' }) do
		names[#names + 1] = n .. '=' .. exists(n)
	end
	p('G|' .. table.concat(names, ' '))
	for _, s in ipairs({ 10, 255, 256, 300, 511, 1000 }) do
		apply(S.me, { effectID = 328, dwFlags = s, durationType = 0, duration = 600 })
	end
	setPause(false)
end)
step(function() setPause(true) end)
step(function()
	local out = {}
	for _, s in ipairs({ 10, 11, 255, 256, 300, 301, 511, 1000 }) do
		local _, ok, r = try('G|get', EEex_Sprite_GetSpellState, S.me, s)
		out[#out + 1] = s .. '=' .. tostring(ok and r or 'ERR')
	end
	p('G|after op328 param2 10/255/256/300/511/1000: ' .. table.concat(out, ' '))
	local ok, st = pcall(function() return S.me:getActiveStats() end)
	if ok and st then
		local _, k, r = try('G|stats', function() return st:GetSpellState(300) end)
		p('G|activeStats:GetSpellState(300) -> ' .. tostring(k and r or 'ERR'))
	end
end)
SECTION = 'timers'
-- b) timers. Contingency first (op232 on Player1), then casting, then modal
local function timers(tag, sp)
	local out = {}
	for _, n in ipairs({ 'GetCastTimer', 'GetCastTimerPercentage', 'GetModalState', 'GetModalTimer', 'GetModalTimerPercentage',
		'GetContingencyTimer', 'GetContingencyTimerPercentage' }) do
		local f = rawget(_G, 'EEex_Sprite_' .. n)
		if type(f) == 'function' then
			local ok, v = pcall(f, sp)
			out[#out + 1] = n .. '=' .. (ok and fmt(v) or 'ERR')
		else
			out[#out + 1] = n .. '=<none>'
		end
	end
	out[#out + 1] = 'castCounter=' .. fmt(field(sp, 'm_castCounter'))
	out[#out + 1] = 'contCountdown=' .. fmt(field(sp, 'm_contingencyCountdown'))
	out[#out + 1] = 'modal=' .. fmt(field(sp, 'm_nModalState'))
	p('B|' .. tag .. ' ' .. table.concat(out, ' '))
end
step(function() timers('idle', S.me) setPause(false) end)
for i = 1, 4 do step(function() timers('idle run ' .. i, S.me) end) end
step(function()
	-- op232: cast SPWI102 (armor) on myself when hit (param2 condition 0), 300 s
	apply(S.me, { effectID = 232, effectAmount = 0, dwFlags = 0, res = 'SPWI102', durationType = 0, duration = 300 })
	timers('contingency applied', S.me)
end)
for i = 1, 6 do step(function() timers('contingency run ' .. i, S.me) end) end
step(function()
	S.caster = P(1) or S.me
	now('ClearActions(Myself)', S.caster)
	queue('ForceSpellRES("SPWI502",Myself)', S.caster)
	timers('cast queued by ' .. nameOf(S.caster), S.caster)
end)
for i = 1, 14 do step(function() timers('cast ' .. i, S.caster) end) end
step(function()
	now('ClearActions(Myself)', S.me)
	S.modalWho = nil
	for i = 0, 5 do
		local m = P(i)
		if m then queue('FindTraps()', m) end
	end
	timers('modal queued', S.me)
end)
for i = 1, 3 do step(function()
	for k = 0, 5 do
		local m = P(k)
		if m and field(m, 'm_nModalState') ~= 0 and not S.modalWho then S.modalWho = m p('B|modal on ' .. nameOf(m)) end
	end
	timers('modal wait ' .. i, S.modalWho or S.me)
end) end
for i = 1, 14 do step(function() timers('modal ' .. i, S.modalWho or S.me) end) end

SECTION = 'phase2'
-- phase 2 study (report only): which of these names exist, and what plain calls answer
local P2 = { 'EEex_GameObject_CastUT', 'EEex_Menu_Eval', 'EEex_Menu_GetTextWidthHeight', 'EEex_Menu_GetTextWidth',
	'EEex_Actionbar_GetSpellButtonData', 'EEex_Actionbar_GetSpellButtonDataIterator', 'EEex_Actionbar_GetSpellButtonDataItr',
	'EEex_Actionbar_GetOp214ButtonDataItr', 'EEex_AIBase_GetStoredScriptingTarget', 'EEex_AIBase_SetStoredScriptingTarget',
	'EEex_AddToLuaRegistry', 'EEex_RunWithStack', 'EEex_Variable_Find', 'EEex_Variable_GetInt', 'EEex_Variable_SetInt',
	'EEex_Variable_GetString', 'EEex_Variable_SetString', 'EEex_Variable_GetOrCreate', 'EEex_Key_GetPressedStack',
	'EEex_Key_GetPressedCount', 'EEex_Key_IsDown', 'EEex_Key_IsDownMap', 'EEex_Key_GetName', 'EEex_Utility_GetMicroseconds',
	'EEex_Utility_Split', 'EEex_Utility_DeepCopy', 'EEex_Utility_Ternary', 'EEex_Utility_TryCatch', 'EEex_Utility_RangeItr',
	'EEex_Store_GetItems', 'EEex_Store_GetItem', 'EEex_Store_GetNumItems' }
step(function()
	local out = {}
	for _, n in ipairs(P2) do out[#out + 1] = n:gsub('^EEex_', '') .. '=' .. exists(n) end
	p('P2|exists ' .. table.concat(out, ' '))
	local names = {}
	for k, v in pairs(_G) do
		if type(k) == 'string' and type(v) == 'function' and (k:find('^EEex_Store') or k:find('^EEex_Key_') or k:find('^EEex_Variable_')
			or k:find('^EEex_Menu_') or k:find('StoredScripting') or k:find('SpellButton')) then names[#names + 1] = k end
	end
	table.sort(names)
	p('P2|globals ' .. table.concat(names, ' '))
end)
step(function()
	local function show(label, f, ...)
		if type(f) ~= 'function' then p('P2|' .. label .. ' <none>') return end
		local _, ok, r = try('P2|' .. label, f, ...)
		if ok then p('P2|' .. label .. ' -> ' .. tostring(r)) end
	end
	show('Key_GetPressedStack()', rawget(_G, 'EEex_Key_GetPressedStack'))
	show('Key_GetPressedCount()', rawget(_G, 'EEex_Key_GetPressedCount'))
	show('Key_GetName(97)', rawget(_G, 'EEex_Key_GetName'), 97)
	show('Utility_GetMicroseconds()', rawget(_G, 'EEex_Utility_GetMicroseconds'))
	show('Utility_Split(a,b,c / ,)', rawget(_G, 'EEex_Utility_Split'), 'a,b,c', ',')
	show('Menu_Eval(return 1+1)', rawget(_G, 'EEex_Menu_Eval'), 'return 1+1')
	show('Menu_GetTextWidthHeight(NORMAL,Hello)', rawget(_G, 'EEex_Menu_GetTextWidthHeight'), 'NORMAL', 'Hello')
	show('Variable_GetInt(global I15_V)', rawget(_G, 'EEex_Variable_GetInt'), 'I15_V')
	show('AIBase_GetStoredScriptingTarget(S,I15)', rawget(_G, 'EEex_AIBase_GetStoredScriptingTarget'), S.me, 'I15')
	show('AIBase_SetStoredScriptingTarget(S,I15,S)', rawget(_G, 'EEex_AIBase_SetStoredScriptingTarget'), S.me, 'I15', S.me)
	show('AIBase_GetStoredScriptingTarget(S,I15) again', rawget(_G, 'EEex_AIBase_GetStoredScriptingTarget'), S.me, 'I15')
	show('AddToLuaRegistry({})', rawget(_G, 'EEex_AddToLuaRegistry'), {})
	show('Actionbar_GetSpellButtonData(S)', rawget(_G, 'EEex_Actionbar_GetSpellButtonData'), S.me)
end)
SECTION = 'cast2'
-- b) cast timer: (counter, percentage) pairs of every party member after each queues a spell on itself
step(function()
	for i = 0, 5 do
		local m = P(i)
		if m then now('ClearActions(Myself)', m) queue('ForceSpellRES("SPWI102",Myself)', m) end
	end
	setPause(false)
end)
for k = 1, 14 do step(function()
	local out = {}
	for i = 0, 5 do
		local m = P(i)
		if m then
			local ok1, c = pcall(EEex_Sprite_GetCastTimer, m)
			local ok2, v = pcall(EEex_Sprite_GetCastTimerPercentage, m)
			out[#out + 1] = ('%s:%s/%s'):format(nameOf(m), ok1 and fmt(c) or 'ERR', ok2 and fmt(v) or 'ERR')
		end
	end
	p('B|cast2 ' .. k .. ' ' .. table.concat(out, ' '))
end) end
SECTION = 'lvl'
step(function() p('E|lvl section start') end)
-- e) caster level: each case applies, the next press reads STR (I15LVL: level 1/5/10/15 -> STR 6/9/12/15)
local LVL = {
	{ 'control op146 p2=1 SPWI102', { effectID = 146, dwFlags = 1, res = 'SPWI102' } },
	{ 'op146 p2=1 none', { effectID = 146, dwFlags = 1, res = 'I15LVL' } },
	{ 'op326 none', { effectID = 326, res = 'I15LVL' } },
	{ 'op146 p2=1 m_casterLevel=10', { effectID = 146, dwFlags = 1, res = 'I15LVL', m_casterLevel = 10 } },
	{ 'op146 p2=1 effectAmount=10', { effectID = 146, dwFlags = 1, res = 'I15LVL', effectAmount = 10 } },
	{ 'op146 p2=1 none', { effectID = 146, dwFlags = 1, res = 'I15LVL' } },
	{ 'op146 p2=2 m_casterLevel=10', { effectID = 146, dwFlags = 2, res = 'I15LVL', m_casterLevel = 10 } },
	{ 'op326 m_casterLevel=10', { effectID = 326, res = 'I15LVL', m_casterLevel = 10 } },
	{ 'op326 m_casterLevel=15', { effectID = 326, res = 'I15LVL', m_casterLevel = 15 } },
	{ 'op326 m_casterLevel=5', { effectID = 326, res = 'I15LVL', m_casterLevel = 5 } },
	{ 'op326 none', { effectID = 326, res = 'I15LVL' } },
}
local tgt = function() return P(1) or S.orcs[1] end
for ci, c in ipairs(LVL) do
  if not (I15_LVLSKIP and I15_LVLSKIP[ci]) then
	step(function() p('E|next case ' .. c[1]) end)
	step(function()
		local t = tgt()
		S.str0 = stat(t, 36)
		local e = {}
		for k, v in pairs(c[2]) do e[k] = v end
		e.durationType = 1
		apply(t, e)
		setPause(false)
	end)
	step(function() setPause(true) end)
	step(function()
		local t = tgt()
		local lvl = {}
		for _, e in ipairs(effects(t)) do
			if resref(field(e, 'm_sourceRes')):upper() == 'I15LVL' then
				lvl[#lvl + 1] = ('op%s p1=%s cl=%s'):format(fmt(field(e, 'm_effectId')), fmt(field(e, 'm_effectAmount')), fmt(field(e, 'm_casterLevel')))
			end
		end
		p(('E|%s on %s: STR before %s after %s; effects %s'):format(c[1], nameOf(t), tostring(S.str0), tostring(stat(t, 36)), table.concat(lvl, '; ')))
	end)
  end
end
SECTION = 'terrain'
-- a) terrain tables passed as Lua arrays: one call per step, status first (a call that hangs the game is named)
for _, t in ipairs({ { 'all5', ALL5 }, { 'default', DEFT }, { 'allFF', ALLFF } }) do
	for _, c in ipairs({ { 'SpriteStr', true }, { 'AreaStr', true }, { 'AreaStr', nil } }) do
		step(function()
			local what = ('A|%s LOS=%s terrain=%s'):format(c[1], tostring(c[2]), t[1])
			S.status('calling ' .. what)
			local r, ok
			if c[1] == 'SpriteStr' then
				r, ok = try(what, EEex_Sprite_GetAllOfTypeStringInRange, S.me, '[ANYONE]', R, c[2], false, t[2])
			else
				r, ok = try(what, EEex_Area_GetAllOfTypeStringInRange, S.me.m_pArea, S.me.m_pos.x, S.me.m_pos.y, '[ANYONE]', R, c[2], false, t[2])
			end
			if ok then p(what .. ' -> ' .. idsOf(r[2])) end
		end)
	end
end

local function stepTick()
	S.si = S.si or 1
	while STEPS[S.si] and I15_SKIP and I15_SKIP[STEPS[S.si].section] do S.si = S.si + 1 end
	local st = STEPS[S.si]
	if not st then S.status('DONE') S.state = 'done' return end
	local ok, r = pcall(st.f)
	if not ok then p('step ' .. S.si .. ' error ' .. tostring(r)) end
	if r ~= 'wait' then S.si = S.si + 1 end
	S.status('step ' .. S.si .. '/' .. #STEPS .. ' - keys')
end

-- ---------- driver ----------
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
		S.state = 'setup'
		S.status('world - keys')
	elseif S.state == 'setup' then
		S.ssi = S.ssi or 1
		local f = SETUP[S.ssi]
		if not f then S.state = 'steps' S.status('setup done - keys') return end
		local ok, r = pcall(f)
		if not ok then p('setup error ' .. tostring(r)) S.status('DONE setup error') S.state = 'done' return end
		if r ~= 'again' then S.ssi = S.ssi + 1 end
		S.status('setup ' .. S.ssi .. ' - keys')
	elseif S.state == 'steps' then
		stepTick()
	end
end
pcall(EEex_Key_AddPressedListener, function(key)
	if key == EEex_Key_GetFromName('ScrollLock') then
		local ok, err = pcall(onKey)
		if not ok then p('key error ' .. tostring(err)) end
	end
end)
S.status('probe loaded')
