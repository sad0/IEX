--[[
Scale / Hotkey / Invisibility modules in-game probe (tools/modulestest/run_ingame.sh, IEX issue #4). Our own code.
One session on the "MODT" save (Chapter 1 Start). Steps run on ScrollLock ticks sent by the runner; a step may ask
the runner for a screenshot (status "SHOT <name>"), keys ("KEY <xdotool keys>") or a mouse move ("MOUSE <x> <y>",
window pixels). Output IEX/modt_out.txt (PASS / FAIL / INFO lines), status IEX/modt_status.txt. Never saves.
--]]
MODT = MODT or {}
local S = MODT
S.lines = S.lines or {}
S.state = S.state or 'boot'
S.passes, S.fails = S.passes or 0, S.fails or 0

local function writeFile(name, text) if IEX_WriteFile then return IEX_WriteFile(name, text) end return false end
function S.status(s)
	S.lastStatus = s
	if IEX_Log then pcall(IEX_Log, '[MODT] ' .. tostring(s)) end
	pcall(writeFile, 'modt_status.txt', tostring(s) .. '\n')
end
local function out(s) S.lines[#S.lines + 1] = s pcall(IEX_Log, '[MODT] ' .. s) pcall(writeFile, 'modt_out.txt', table.concat(S.lines, '\n') .. '\n') end
local function check(label, ok, detail)
	if ok then S.passes = S.passes + 1 else S.fails = S.fails + 1 end
	out(('%s %s%s'):format(ok and 'PASS' or 'FAIL', label, detail and (' (' .. tostring(detail) .. ')') or ''))
end
local function info(s) out('INFO ' .. s) end
local function dump(t)
	if type(t) ~= 'table' then return tostring(t) end
	local keys = {}
	for k in pairs(t) do keys[#keys + 1] = tostring(k) end
	table.sort(keys)
	local r = {}
	for _, k in ipairs(keys) do r[#r + 1] = k .. '=' .. tostring(t[k]) end
	return '{' .. table.concat(r, ' ') .. '}'
end
local function P(i) return EEex_Sprite_GetInPortrait(i) end
local function apply(sp, t)
	if t.sourceID == nil then t.sourceID = sp.m_id end
	t.sourceTarget = t.sourceTarget or sp.m_id
	local ok, err = pcall(EEex_GameObject_ApplyEffect, sp, t)
	if not ok then out('apply error ' .. tostring(err)) end
end
local function queue(s, sprite) if sprite then pcall(EEex_Action_QueueResponseStringOnAIBase, s, sprite) end end
local function name(sp) local ok, n = pcall(IEX_SpriteName, sp) return ok and tostring(n) or '?' end
local function paused() local ok, r = pcall(function() return worldScreen:CheckIfPaused() end) return ok and r end
local function setPause(on) if (paused() and true or false) ~= on then pcall(function() worldScreen:TogglePauseGame(true) end) end end
local function selectedIds()
	local ids = {}
	pcall(EEex_Sprite_IterateSelected, function(sp) ids[#ids + 1] = sp.m_id end)
	return ids
end
local function gameState()
	local g = EEex_EngineGlobal_CBaldurChitin.m_pObjectGame
	local okG, st = pcall(function() return g.m_nState end)
	local okA, ab = pcall(function() return EEex_Actionbar_GetArray().m_nState end)
	return okG and st or '?', okA and ab or '?'
end
local function scaleInfo(tag)
	local gi = B3Scale_GetInfo and B3Scale_GetInfo() or {}
	local w, h = Infinity_GetScreenSize()
	info(('%s: B3Scale_GetInfo %s, Infinity_GetScreenSize %sx%s'):format(tag, dump(gi), tostring(w), tostring(h)))
	return gi, w, h
end
local function picked()
	local okA, area = pcall(EEex_Area_GetVisible)
	local id = okA and area and area.m_iPicked or nil
	local obj = EEex_GameObject_GetUnderCursor and EEex_GameObject_GetUnderCursor()
	return id, obj
end
-- window pixel position of a world point (via the module's new EEex_Menu_Unscale* helpers)
local function screenOf(x, y)
	local ux, uy = EEex_Menu_TranslateXYFromGame(x, y)
	if not ux then return nil end
	local px, py = EEex_Menu_UnscaleXY(ux, uy)
	return math.floor(px + 0.5), math.floor(py + 0.5), ux, uy
end
local function inParty(sp) for i = 0, 5 do local p = P(i) if p and p.m_id == sp.m_id then return true end end return false end
local function findOrc()
	local ok, list = pcall(EEex_Sprite_GetAllOfTypeStringInRange, P(0), '[ANYONE]', 1500)
	for _, sp in ipairs(ok and type(list) == 'table' and list or {}) do
		if not inParty(sp) and name(sp) == 'Orc' then return sp end
	end
end
-- window pixel offsets tried around the orc's position until it is picked (the sprite's shape decides)
local AIM = { {17,9}, {5,-20}, {0,0} }  -- the hits found by hand on Linux / Wine first, then a grid
for dy = -28, 16, 6 do for dx = -10, 30, 5 do AIM[#AIM + 1] = { dx, dy } end end
local function mouseAt(dx, dy)
	local o = S.orc
	local px, py, ux, uy = screenOf(o.m_pos.x + (dx or 0), o.m_pos.y + (dy or 0))
	info(('orc %d world %d,%d -> UI %s,%s -> window %s,%s'):format(o.m_id, o.m_pos.x, o.m_pos.y, tostring(ux), tostring(uy), tostring(px), tostring(py)))
	return 'mouse ' .. px .. ' ' .. py
end
local function aimAt(i)
	local o = S.orc
	local px, py = screenOf(o.m_pos.x, o.m_pos.y)
	return 'mouse ' .. (px + AIM[i][1]) .. ' ' .. (py + AIM[i][2])
end

local CAST = 'SPIN101'   -- innate ability of the save's Player1 (Fighter, no spells)
local STEPS = {
	-- 1. start state
	function()
		info('IEX ' .. tostring(IEX_Version and IEX_Version() or '?'))
		info('IEX_Settings.modulesLua ' .. dump(IEX_Settings and IEX_Settings.modulesLua) .. ' found ' .. tostring(IEX_Settings and IEX_Settings.modulesLuaFound))
		for _, m in ipairs({ 'B3Scale', 'B3Hotkey', 'B3Invis' }) do
			check('module ' .. m .. ' on (EEex_Modules)', EEex_Modules and EEex_Modules[m] == true, tostring(EEex_Modules and EEex_Modules[m]))
		end
		local inv = IEX_InvisTargetsInfo and IEX_InvisTargetsInfo() or {}
		info('IEX_InvisTargetsInfo ' .. dump(inv))
		check('invisibility hook available, 2 marker call sites', inv.available == true and inv.markerSites == 2, dump(inv))
		local gi = scaleInfo('start')
		check('scale hook available', gi.available == true, tostring(gi.why))
		setPause(true)
		S.status('SHOT 0-start - keys') return true
	end,
	-- 2. scale
	function()
		local r = B3Scale_SetPercentage(0)
		local gi, w, h = scaleInfo('SetPercentage(0) -> ' .. tostring(r))
		S.s0 = { w = w, h = h }
		check('SetPercentage(0): UI 768 high', r == true and h == 768, ('%sx%s'):format(w, h))
		S.status('SHOT 1-scale-0 - keys') return true
	end,
	function()
		local r = B3Scale_SetPercentage(0.5)
		local gi, w, h = scaleInfo('SetPercentage(0.5) -> ' .. tostring(r))
		check('SetPercentage(0.5): UI between 768 and 1080 high', r == true and h > 768 and h < 1080, ('%sx%s'):format(w, h))
		S.status('SHOT 2-scale-50 - keys') return true
	end,
	function()
		local r = B3Scale_SetPercentage(1)
		local gi, w, h = scaleInfo('SetPercentage(1) -> ' .. tostring(r))
		local okM, mw, mh = pcall(function() local m = EEex_EngineGlobal_CBaldurChitin.cVideo.pCurrentMode return m.nWidth, m.nHeight end)
		-- the render size: 1920x1080 in gamescope, the client area of Wine's window (1919x1058) under Wine
		check('SetPercentage(1): UI size = render size (one UI pixel per screen pixel)', r == true and okM and w == mw and h == mh,
			('%sx%s, render %sx%s'):format(w, h, tostring(mw), tostring(mh)))
		S.status('SHOT 3-scale-100 - keys') return true
	end,
	function()
		local r = B3Scale_Reset()
		local gi, w, h = scaleInfo('B3Scale_Reset -> ' .. tostring(r))
		check('B3Scale_Reset: back to the engine size', r == true and S.s0 and w == S.s0.w and h == S.s0.h, ('%sx%s'):format(w, h))
		return true
	end,
	-- 3. keybinds: cast
	function()
		pcall(Infinity_OnPortraitLClick, 0)
		return true
	end,
	function()
		local st, ab = gameState()
		S.castBefore = { st, ab }
		info(('before EEex_Keybinds_Cast: game state %s, action bar state %s, selected %s'):format(tostring(st), tostring(ab), table.concat(selectedIds(), ',')))
		local ok, r = pcall(EEex_Keybinds_Cast, CAST)
		S.castR = ok and r or ('ERR ' .. tostring(r))
		return true
	end,
	function()
		local st, ab = gameState()
		info(('after EEex_Keybinds_Cast(%s) -> %s: game state %s, action bar state %s'):format(CAST, tostring(S.castR), tostring(st), tostring(ab)))
		check('EEex_Keybinds_Cast readies the spell (returns true, cursor state changes)', S.castR == true and st ~= S.castBefore[1], ('%s -> %s'):format(tostring(S.castBefore[1]), tostring(st)))
		S.status('SHOT 4-cast-targeting - keys') return true
	end,
	function() return 'key Escape' end,
	function()
		local st = gameState()
		S.castBefore2 = st
		info('after Escape: game state ' .. tostring(st))
		return 'key Alt_L+e'   -- B3Hotkey.lua: B3Hotkey_Cast({ 'Left Alt', 'e' }, 'SPIN101')
	end,
	function()
		local st, ab = gameState()
		info(('after Alt+E (B3Hotkey.lua hotkey): game state %s, action bar state %s'):format(tostring(st), tostring(ab)))
		check('Alt+E hotkey from B3Hotkey.lua readies the spell', st ~= S.castBefore2, tostring(S.castBefore2) .. ' -> ' .. tostring(st))
		S.status('SHOT 5-hotkey-targeting - keys') return true
	end,
	function() return 'key Escape' end,
	-- 4. keybinds: portraits
	function()
		local p1 = P(1)
		info('portrait 1: ' .. (p1 and (name(p1) .. ' ' .. p1.m_id) or 'none') .. ', selected before ' .. table.concat(selectedIds(), ','))
		pcall(EEex_Keybinds_SelectPortrait, 1)
		return true
	end,
	function()
		local p1 = P(1)
		local ids = selectedIds()
		if p1 then
			check('EEex_Keybinds_SelectPortrait(1) selects portrait 1 only', #ids == 1 and ids[1] == p1.m_id, table.concat(ids, ','))
		else
			info('no portrait 1 in this save; selected ' .. table.concat(ids, ','))
		end
		pcall(EEex_Keybinds_SelectPortrait, 0)
		return true
	end,
	function()
		local ids = selectedIds()
		check('EEex_Keybinds_SelectPortrait(0) selects portrait 0', #ids == 1 and ids[1] == P(0).m_id, table.concat(ids, ','))
		pcall(EEex_Keybinds_SelectPortrait, 1, true)
		return true
	end,
	function()
		local ids = selectedIds()
		if P(1) then check('SelectPortrait(1, true) keeps portrait 0 selected', #ids == 2, table.concat(ids, ',')) end
		pcall(EEex_Keybinds_SelectPortrait, 0)
		return 'key Alt_L+j'   -- B3Hotkey.lua: B3Hotkey_SelectPortrait({ 'Left Alt', 'j' }, 1)
	end,
	function()
		local ids = selectedIds()
		if P(1) then check('Alt+J hotkey from B3Hotkey.lua selects portrait 1', #ids == 1 and ids[1] == P(1).m_id, table.concat(ids, ',')) end
		-- J is also the engine's journal key: close it, it covers the orc of the next steps
		info('journal opened by Alt+J too: ' .. tostring(Infinity_IsMenuOnStack('JOURNAL')))
		pcall(Infinity_PopMenu, 'JOURNAL')
		pcall(EEex_Keybinds_SelectPortrait, 0)
		return true
	end,
	-- 5. invisibility
	function()
		setPause(false)
		queue('CreateCreatureObject("ORC01",Myself,0,0,0)', P(0))
		S.orcTries = 0
		return true
	end,
	function()
		local orc = findOrc()
		if not orc then
			S.orcTries = S.orcTries + 1
			if S.orcTries < 20 then return 'again' end
			check('orc spawned', false) S.si = 999 return true
		end
		S.orc = orc
		for level = 0, 7 do pcall(IEX_SetScriptLevelResRef, orc, level, '') end
		apply(orc, { effectID = 208, effectAmount = 1, durationType = 0, duration = 3000 })   -- min HP 1
		queue('ClearActions(Myself)', orc)
		for i = 0, 5 do if P(i) then queue('ClearActions(Myself)', P(i)) end end
		return true
	end,
	function()
		setPause(true)
		local okE, ea = pcall(function() return S.orc.m_typeAI.m_EnemyAlly end)
		info(('orc %d EA %s at %d,%d'):format(S.orc.m_id, tostring(ea), S.orc.m_pos.x, S.orc.m_pos.y))
		S.aim = 1
		return aimAt(1)
	end,
	function()
		local id = picked()
		if id ~= S.orc.m_id and S.aim < #AIM then S.aim = S.aim + 1 return 'stay ' .. aimAt(S.aim) end
		check('control: visible orc under the cursor (m_iPicked)', id == S.orc.m_id, tostring(id) .. ', aim ' .. S.aim)
		S.status('SHOT 6-orc-visible - keys') return true
	end,
	function()
		apply(S.orc, { effectID = 20, effectAmount = 0, dwFlags = 0, durationType = 0, duration = 3000 })   -- invisible
		apply(P(0), { effectID = 193, effectAmount = 0, dwFlags = 1, durationType = 0, duration = 3000 })   -- see invisible (parameter 2 is the value stored)
		pcall(EEex_Keybinds_SelectPortrait, 0)
		setPause(false)
		return true
	end,
	function() setPause(true) return mouseAt(0, 200) end,
	function()
		local okI, inv = pcall(function() return S.orc.m_bInvisible end)
		local st = 0
		pcall(function() st = S.orc.m_derivedStats.m_generalState end)
		local ti = IEX_InvisTargetsInfo and IEX_InvisTargetsInfo() or {}
		local see = B3Invis_CanSelectedSeeInvis and B3Invis_CanSelectedSeeInvis()
		info(('orc m_bInvisible %s, state 0x%x; P0 m_bSeeInvisible %s; IEX_InvisTargetsInfo %s'):format(tostring(okI and inv), tonumber(st) or 0,
			tostring(P(0).m_derivedStats.m_bSeeInvisible), dump(ti)))
		check('op193 on the selected Player1: B3Invis_CanSelectedSeeInvis() true, module turns the hook on', see == true and ti.on == true, 'see ' .. tostring(see) .. ', on ' .. tostring(ti.on))
		return aimAt(S.aim)
	end,
	function()
		local id, obj = picked()
		check('hook on: invisible orc picked under the cursor', id == S.orc.m_id, tostring(id))
		check('EEex_GameObject_GetUnderCursor returns the invisible orc', obj ~= nil and obj.m_id == S.orc.m_id, obj and obj.m_id or 'nil')
		S.status('SHOT 7-orc-invisible-hook-on - keys') return true
	end,
	function()
		pcall(IEX_SetInvisTargets, false)   -- as without the module (the module only toggles this)
		return mouseAt(0, 200)
	end,
	function() return aimAt(S.aim) end,
	function()
		local id = picked()
		check('hook off: invisible orc NOT picked (vanilla)', id ~= S.orc.m_id, tostring(id))
		S.status('SHOT 8-orc-invisible-hook-off - keys') return true
	end,
	function() pcall(IEX_SetInvisTargets, true) return true end,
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
	if S.waitRunner then S.waitRunner = nil S.si = S.si + 1 S.status('step ' .. S.si .. ' - keys') return end
	S.lastStatus = nil
	local ok, r = pcall(step)
	if not ok then check('step ' .. S.si, false, r) S.si = S.si + 1 return end
	if r == 'again' then S.status('step ' .. S.si .. ' again - keys') return end
	if type(r) == 'string' and r:sub(1, 11) == 'stay mouse ' then S.status('MOUSE ' .. r:sub(12) .. ' - keys') return end
	if type(r) == 'string' and r:sub(1, 4) == 'key ' then
		S.waitRunner = true
		S.status('KEY ' .. r:sub(5) .. ' - keys')
		return
	end
	if type(r) == 'string' and r:sub(1, 6) == 'mouse ' then
		S.waitRunner = true
		S.status('MOUSE ' .. r:sub(7) .. ' - keys')
		return
	end
	S.si = S.si + 1
	if not tostring(S.lastStatus or ''):find('SHOT', 1, true) then S.status('step ' .. S.si .. ' - keys') end
end

local function inWorld()
	local ok, r = pcall(function() return P(0) ~= nil and e:GetActiveEngine() == worldScreen end)
	return ok and r
end

-- after DONE (runner MODT_HOLD): each ScrollLock runs a new IEX/modt_cmd.lua command, output in IEX/modt_cmd_out.txt
local function runCmd()
	-- IEX/modt_cmd.lua sets MODT_CMD = { seq = <n>, fn = function() ... end }
	pcall(IEX_RunFile, 'modt_cmd.lua')
	local c = MODT_CMD
	if type(c) ~= 'table' or c.seq == S.cmdSeq then return end
	S.cmdSeq = c.seq
	local ok, r = pcall(c.fn)
	pcall(writeFile, 'modt_cmd_out.txt', c.seq .. ' ' .. tostring(ok) .. ' ' .. tostring(r) .. '\n')
end
S.dump = dump
local function onKey()
	if S.state == 'done' then pcall(runCmd) return end
	if S.state == 'boot' then
		S.state = 'loadscreen'
		S.status('opening load screen - keys')
		startEngine:OnLoadGameButtonClick()
	elseif S.state == 'loadscreen' then
		for _, f in ipairs(gameSaves and gameSaves.files or {}) do
			if (tostring(f.slotName or '') .. '|' .. tostring(f.fileName or '')):find('MODT', 1, true) then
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

pcall(EEex_Key_AddPressedListener, function(key)
	if key ~= EEex_Key_GetFromName('ScrollLock') then return end
	local ok, err = pcall(onKey)
	if not ok then out('key step error: ' .. tostring(err)) end
end)
pcall(EEex_Menu_AddMainFileLoadedListener, function() S.status('main file loaded - keys') end)
S.status('probe loaded')
