--[[
Favored Soul (Skills and Abilities #490) under IEX: in-game probe (tools/morpheus/run_linux.sh). Not shipped.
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

local function setCleric(sp)
	for _, f in ipairs({ 'm_typeAI', 'm_liveTypeAI', 'm_startTypeAI' }) do pcall(function() sp[f].m_Class = 3 end) end
	sp.m_baseStats.m_level1 = 6
	sp.m_baseStats.m_level2 = 0
	sp.m_baseStats.m_level3 = 0
	pcall(EEex_GameObject_ApplyEffect, sp, { effectID = 0, durationType = 0, duration = 1, effectAmount = 0,
		sourceID = sp.m_id, sourceTarget = sp.m_id })
end

local function resAt(sp, slot)
	local it = sp.m_equipment.m_items:get(slot)
	return it and it.pRes.resref:get():upper() or nil, it
end
local function findSword(sp)
	for i = 18, 33 do
		local r = resAt(sp, i)
		if r == S.SWORD then return i end
	end
end

S.calls = {}
local function listener(sprite, item)
	local id = sprite and sprite.m_id or -1
	S.calls[id] = (S.calls[id] or 0) + 1
	return nil
end

local function setup()
	local p1, p2 = P(0), P(1)
	if not p1 or not p2 then check('two party members', false) return false end
	out('IEX_Features.nativeHooks.itemClassUsable=' .. tostring(IEX_Features and IEX_Features.nativeHooks and
		IEX_Features.nativeHooks.itemClassUsable))
	out('EEex_TryLabel: view=' .. tostring(EEex_TryLabel('MOFS-WeaponClassCheck')) .. ' equip=' ..
		tostring(EEex_TryLabel('MOFS-EquipClassCheck')) .. ' SAF-EmpowerRoll=' .. tostring(EEex_TryLabel('SAF-EmpowerRoll')))
	local pts = IEX_NativeHook_Points and IEX_NativeHook_Points() or {}
	local p = pts.itemClassUsable or {}
	out(('itemClassUsable: available=%s installed=%s active=%s sites=%s why=%s'):format(tostring(p.available),
		tostring(p.installed), tostring(p.active), tostring(p.sites), tostring(p.why)))
	check('itemClassUsable installed on both sites (the mod\'s requests were routed)', p.installed == true and p.sites == 2,
		tostring(p.sites))
	check('MOFS_CanEquipWeapon defined (M_MOFSWP.lua ran)', type(MOFS_CanEquipWeapon) == 'function')
	IEX_NativeHook_AddListener('itemClassUsable', listener)
	out('before: P1 ' .. try(function() return p1:getName() end) .. ' class ' .. try(function() return p1.m_typeAI.m_Class end)
		.. ', P2 ' .. try(function() return p2:getName() end) .. ' class ' .. try(function() return p2.m_typeAI.m_Class end))
	setCleric(p1)
	setCleric(p2)
	p1:setLocalInt('MOFS_ID', 1)
	p2:setLocalInt('MOFS_ID', 0)
	-- P1 gets two: one to equip, one left in the backpack for the inventory screenshot
	for _, sp in ipairs({ p1, p1, p2 }) do
		EEex_Action_QueueResponseStringOnAIBase('GiveItemCreate("' .. S.SWORD .. '",Myself,1,0,0)', sp)
	end
	return true
end

local function report()
	local p1, p2 = P(0), P(1)
	out(('P1 class=%s level=%s MOFS.isSoul=%s MOFS.level=%s'):format(try(function() return p1.m_typeAI.m_Class end),
		try(function() return p1.m_baseStats.m_level1 end), try(MOFS.isSoul, p1), try(MOFS.level, p1)))
	out(('P2 class=%s level=%s MOFS.isSoul=%s'):format(try(function() return p2.m_typeAI.m_Class end),
		try(function() return p2.m_baseStats.m_level1 end), try(MOFS.isSoul, p2)))
	for i, sp in ipairs({ p1, p2 }) do
		local slot = findSword(sp)
		out(('P%d sword in backpack slot %s'):format(i, tostring(slot)))
		if slot then
			local _, it = resAt(sp, slot)
			out(('P%d MOFS_CanEquipWeapon(sprite, sword) = %s'):format(i, try(MOFS_CanEquipWeapon, sp, it)))
		end
	end
end

-- The engine's own slot swap, as clicks in the inventory screen: sword from the backpack into the hand, then the
-- hand onto weapon slot 2 (36). Refused: the sword goes back to its backpack slot.
S.buf = S.buf or EEex_Malloc(16)
local function swap(portrait, slot, sprite)
	EEex_Write32(S.buf + 8, 0)
	local r = IEX_Eng_SwapItemPersonal(EEex_UDToPtr(EEex_EngineGlobal_CBaldurChitin.m_pObjectGame), portrait, slot, S.buf,
		S.buf + 8, 0xFFFF, 0, EEex_UDToPtr(sprite))
	return r, EEex_ReadU64(S.buf), EEex_ReadU32(S.buf + 8)
end
local function equipTest(i, expectOk)
	local sp = P(i - 1)
	local from = findSword(sp)
	if not from then check(('P%d has the sword'):format(i), false) return end
	local before = S.calls[sp.m_id] or 0
	EEex_Write64(S.buf, 0)
	local _, sword = resAt(sp, from)
	local r1, hand1 = swap(i - 1, from, sp)
	out(('P%d pick up from %d: r=%s hand=%s slot now %s'):format(i, from, tostring(r1), tostring(hand1 ~= 0),
		tostring(resAt(sp, from))))
	local r2, hand2, err = swap(i - 1, 36, sp)
	local now = resAt(sp, 36)
	local calls = (S.calls[sp.m_id] or 0) - before
	out(('P%d put on weapon slot 2: r=%s hand=0x%X err=0x%X slot36=%s listener calls=%d'):format(i, tostring(r2),
		hand2, err, tostring(now), calls))
	if expectOk then
		check(('P%d Favored Soul equips the long sword'):format(i), now == S.SWORD, tostring(now))
	else
		check(('P%d plain cleric is refused the long sword'):format(i), now ~= S.SWORD and hand2 ~= 0, tostring(now))
		-- back into its backpack slot (the swap checks the class for backpack slots too: set it directly)
		if hand2 ~= 0 and sword then sp.m_equipment.m_items:set(from, sword) end
		out(('P%d sword back in backpack slot %d: %s'):format(i, from, tostring(resAt(sp, from))))
	end
	check(('P%d the class check reached itemClassUsable'):format(i), calls >= 1, calls)
end

-- The inventory screen through the real UI (keys / clicks sent by the runner to the game window on :99 only).
local function viewStart() S.viewTotal = 0 for _, n in pairs(S.calls) do S.viewTotal = S.viewTotal + n end end
local function viewRead(i)
	local now = 0
	for _, n in pairs(S.calls) do now = now + n end
	local calls = now - (S.viewTotal or 0)
	local p = P(i - 1)
	out(('P%d inventory screen drawn: itemClassUsable listener calls %d (P1 %d, P2 %d in total)'):format(i, calls,
		S.calls[P(0).m_id] or 0, S.calls[P(1).m_id] or 0))
	check(('P%d inventory screen reaches itemClassUsable (CheckItemUsable)'):format(i), calls >= 1, calls)
end

local function finish()
	out(('summary: %d pass, %d fail'):format(S.passes, S.fails))
	local miss = io and io.open and io.open('IEX/missing_api.txt') -- may be nil under IEX's Lua
	S.state = 'done'
	S.status('DONE ' .. S.passes .. ' pass ' .. S.fails .. ' fail')
end

local STEPS = {
	{ 1, function() S.ok = setup() end },
	{ 4, report },
	{ 5, function() equipTest(1, true) end },
	{ 6, function() equipTest(2, false) end },
	{ 7, function() viewStart() S.status('KEY i') end },
	{ 10, function() viewRead(1) S.status('SHOT 1-inventory-favored-soul') end },
	{ 12, function() viewStart() S.status('CLICK 1866 210') end },
	{ 15, function() viewRead(2) S.status('SHOT 2-inventory-cleric') end },
	{ 17, function() S.status('KEY Escape') end },
	{ 19, finish },
}

local function tickWorld()
	local tk = Infinity_GetClockTicks()
	S.t0 = S.t0 or tk
	local elapsed = (tk - S.t0) / 1000
	S.done = S.done or {}
	S.ticks = (S.ticks or 0) + 1
	if S.ticks % 30 == 0 then unpause() end
	for i, st in ipairs(STEPS) do
		if not S.done[i] and elapsed >= st[1] then
			S.done[i] = true
			if S.ok == false and i > 1 then finish() return end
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
