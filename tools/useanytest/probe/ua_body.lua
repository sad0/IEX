--[[
Use Any Item probe (tools/useanytest; docs/USE_ANY_ITEM.md). Our own code. Loads "Chapter 1 Start"; Player1 becomes a
level 10 mage with every ability at 18 (18/00 STR: SwapItemPersonal checks the ITM minimums even with
opcode 302; NPPLAT needs CHA, strref 0xF00033) and gets, in the backpack: NPPLAT (Keldorn's armor, ITEM_USE.2DA flag 2), PLAT01
(plate mail), SW1H04 (long sword), MISC84 (Boo, flag 3) and NPRING01 (Nalia's ring, flag 1).
Every move is the engine's own slot swap (CInfGame::SwapItemPersonal through IEX_Eng_SwapItemPersonal, as clicks in
the inventory screen); usability is CInfGame::CheckItemUsable(portrait, item) (IEX_Eng_CheckItemUsable: the check of
the inventory's red tint, through its engine call of the creature variant).
  UA_MODE (set by the runner): off | gear (Use Any Item NPC Gear) | filter (Use Any Item Type Filter) | both |
  weidu (component "Companions' bound items can be removed and moved" applied, options off).
  1 no opcode 302      plate / sword unusable; Keldorn's armor refused.
  2 opcode 302 (p1 0)  plate usable; Keldorn's armor: gear / both equip it, the others are refused (ITEM_USE string).
  3 opcode 302 p1 2    (armor only) filter / both: stat 191 stays 0, plate usable and equipped, sword unusable and
                       refused; the other modes: the engine's opcode (everything usable). Keldorn's armor: gear / both.
  4 bound items        Boo (flag 3) and Nalia's ring with Player1 named NALIA (flag 1) leave the backpack only in weidu.
Output: IEX/useanytest_out.txt (PASS / FAIL lines), status in IEX/useanytest_status.txt. Never saves.
--]]

UA = UA or {}
local S = UA
S.SAVE = S.SAVE or 'UATEST'
S.lines = S.lines or {}
S.state = S.state or 'boot'
S.passes, S.fails = S.passes or 0, S.fails or 0
local MODE = UA_MODE or 'off'
local GEAR = MODE == 'gear' or MODE == 'both'
local FILTER = MODE == 'filter' or MODE == 'both'
local WEIDU = MODE == 'weidu'

local function W(name, text) if IEX_WriteFile then pcall(IEX_WriteFile, name, text) end end
function S.status(s) if IEX_Log then pcall(IEX_Log, '[UA] ' .. tostring(s)) end W('useanytest_status.txt', tostring(s) .. '\n') end
local function out(s) S.lines[#S.lines + 1] = s if IEX_Log then pcall(IEX_Log, '[UA] ' .. s) end W('useanytest_out.txt', table.concat(S.lines, '\n') .. '\n') end
local function check(label, ok, detail)
	if ok then S.passes = S.passes + 1 else S.fails = S.fails + 1 end
	out((ok and 'PASS ' or 'FAIL ') .. label .. (detail ~= nil and (' (' .. tostring(detail) .. ')') or ''))
end
local function P(i) return EEex_Sprite_GetInPortrait(i) end
local function unpause() pcall(function() if worldScreen:CheckIfPaused() then worldScreen:TogglePauseGame(true) end end) end
local function game() return EEex_UDToPtr(EEex_EngineGlobal_CBaldurChitin.m_pObjectGame) end

local function apply(sp, t)
	t.sourceID = t.sourceID or sp.m_id
	t.sourceTarget = t.sourceTarget or sp.m_id
	local ok, err = pcall(EEex_GameObject_ApplyEffect, sp, t)
	if not ok then out('apply error ' .. tostring(err)) end
end
local function stat191(sp)
	local ok, v = pcall(EEex_Sprite_GetStat, sp, 191)
	return ok and v or ('ERR ' .. tostring(v))
end

local function resAt(sp, slot)
	local it = sp.m_equipment.m_items:get(slot)
	if not it then return nil end
	return it.pRes.resref:get():upper(), it
end
local function find(sp, res)
	for i = 18, 33 do if resAt(sp, i) == res then return i end end
end

S.buf = S.buf or EEex_Malloc(16)
local function swap(slot, sp)
	EEex_Write32(S.buf + 8, -1)
	local r = IEX_Eng_SwapItemPersonal(game(), 0, slot, S.buf, S.buf + 8, 0xFFFF, 0, EEex_UDToPtr(sp))
	return r, EEex_ReadU64(S.buf), EEex_ReadU32(S.buf + 8)
end
local function usable(res)
	local sp = P(0)
	local slot = find(sp, res)
	if not slot then return 'missing' end
	local _, it = resAt(sp, slot)
	local r, err = IEX_Eng_CheckItemUsable(game(), 0, EEex_UDToPtr(it))
	return r
end
-- The item in the hand goes back to backpack slot `slot` directly (the engine's swap would check usability again for
-- a backpack slot and refuse an item the creature cannot use: tools/morpheus/fs_body.lua).
local function putBack(sp, slot, item)
	if EEex_ReadU64(S.buf) ~= 0 and item then sp.m_equipment.m_items:set(slot, item) end
	EEex_Write64(S.buf, 0)
end
-- Moves `res` from the backpack onto equipment slot `to`; returns true when it got there. A refused item goes back
-- to its backpack slot.
local function equip(res, to)
	local sp = P(0)
	local from = find(sp, res)
	if not from then out(res .. ' not in the backpack') return nil end
	local _, item = resAt(sp, from)
	EEex_Write64(S.buf, 0)
	local r1, hand1 = swap(from, sp)
	local r2, hand2, err = swap(to, sp)
	local now = resAt(sp, to)
	out(('%s backpack %d -> slot %d: pick r=%s, put r=%s err=0x%X, slot now %s'):format(res, from, to, tostring(r1),
		tostring(r2), err, tostring(now)))
	if hand2 ~= 0 then putBack(sp, from, item) end
	return now == res, err
end
-- Takes equipment slot `slot`'s item back into a free backpack slot.
local function unequip(slot)
	local sp = P(0)
	local back
	for i = 18, 33 do if not resAt(sp, i) then back = i break end end
	if not back then out('no free backpack slot') return end
	local _, item = resAt(sp, slot)
	EEex_Write64(S.buf, 0)
	swap(slot, sp)
	swap(back, sp)
	putBack(sp, back, item)
end
-- Picks `res` up from its backpack slot with an empty hand; true when the engine let it go (then put back).
local function pickUp(res)
	local sp = P(0)
	local from = find(sp, res)
	if not from then out(res .. ' not in the backpack') return nil end
	local _, item = resAt(sp, from)
	EEex_Write64(S.buf, 0)
	local r, hand, err = swap(from, sp)
	out(('%s pick up from backpack %d: r=%s hand=%s err=0x%X'):format(res, from, tostring(r), tostring(hand ~= 0), err))
	putBack(sp, from, item)
	return hand ~= 0
end

local function scriptName(sp)
	local a = EEex_UDToPtr(sp) + 0x488
	local t = {}
	for i = 0, 31 do local b = EEex_ReadU8(a + i) if b == 0 then break end t[#t + 1] = string.char(b) end
	return table.concat(t)
end
local function setScriptName(sp, name)
	local a = EEex_UDToPtr(sp) + 0x488
	for i = 0, 31 do EEex_WriteU8(a + i, i < #name and name:byte(i + 1) or 0) end
end

local ITEMS = { 'NPPLAT', 'PLAT01', 'SW1H04', 'MISC84', 'NPRING01' }

local function setup()
	local p1 = P(0)
	if not p1 then check('Player1 exists', false) return false end
	local info = '?'
	pcall(function()
		local t = IEX_UseAnyItem()
		info = ('npcGear=%s typeFilter=%s flagSites=%s calls=%s why=%s'):format(tostring(t.npcGear), tostring(t.typeFilter),
			tostring(t.flagSites), tostring(t.calls), tostring(t.why))
	end)
	out('mode ' .. MODE .. '; IEX_UseAnyItem: ' .. info)
	local t = IEX_UseAnyItem()
	check('NPC Gear installed as asked', t.npcGear == GEAR and (not GEAR or t.flagSites == 2), t.flagSites)
	check('Item Type Filter installed as asked', t.typeFilter == FILTER and (not FILTER or t.calls >= 7), t.calls)
	for _, f in ipairs({ 'm_typeAI', 'm_liveTypeAI', 'm_startTypeAI' }) do pcall(function() p1[f].m_Class = 1 end) end
	pcall(function()
		local b = p1.m_baseStats
		b.m_level1, b.m_level2, b.m_level3 = 10, 0, 0
		b.m_STRBase, b.m_DEXBase, b.m_CONBase = 18, 18, 18
		b.m_INTBase, b.m_WISBase, b.m_CHRBase = 18, 18, 18
		b.m_STRExtraBase = 100
	end)
	for level = 0, 7 do pcall(IEX_SetScriptLevelResRef, p1, level, '') end
	apply(p1, { effectID = 0, durationType = 0, duration = 1, effectAmount = 0 })
	S.name = scriptName(p1)
	out(('Player1 %s, script name "%s", stat 191 = %s'):format(tostring(p1:getName()), S.name, tostring(stat191(p1))))
	for _, r in ipairs(ITEMS) do EEex_Action_QueueResponseStringOnAIBase('GiveItemCreate("' .. r .. '",Myself,1,0,0)', p1) end
	return true
end

local function stage1()
	local sp = P(0)
	for _, r in ipairs(ITEMS) do check('Player1 got ' .. r, find(sp, r) ~= nil, find(sp, r)) end
	check('1 no op302: stat 191 = 0', stat191(sp) == 0, stat191(sp))
	check('1 no op302: plate mail unusable for a mage', usable('PLAT01') == 0, usable('PLAT01'))
	check('1 no op302: long sword unusable for a mage', usable('SW1H04') == 0, usable('SW1H04'))
	check('1 no op302: Keldorn\'s armor refused', equip('NPPLAT', 1) == false)
	apply(sp, { effectID = 302, effectAmount = 0, dwFlags = 1, durationType = 0, duration = 600, m_sourceRes = 'UAFULL' })
end

local function stage2()
	local sp = P(0)
	check('2 op302: stat 191 = 1', stat191(sp) == 1, stat191(sp))
	check('2 op302: plate mail usable', usable('PLAT01') == 1, usable('PLAT01'))
	local ok, err = equip('NPPLAT', 1)
	if GEAR then
		check('2 op302 + NPC Gear: Keldorn\'s armor equipped', ok == true, ('err 0x%X'):format(err or 0))
		if ok then unequip(1) end
	else
		check('2 op302 without NPC Gear: Keldorn\'s armor refused (ITEM_USE flag 2)', ok == false, ('err %s'):format(tostring(err)))
	end
	apply(sp, { effectID = 321, res = 'UAFULL', durationType = 1, duration = 0 })
end

local function stage3a()
	local sp = P(0)
	check('3 op302 removed: stat 191 = 0', stat191(sp) == 0, stat191(sp))
	apply(sp, { effectID = 302, effectAmount = 2, dwFlags = 1, durationType = 0, duration = 600, m_sourceRes = 'UAFILT' })
end

local function stage3b()
	local sp = P(0)
	local st = stat191(sp)
	if FILTER then
		check('3 op302 p1=2 + filter: stat 191 stays 0', st == 0, st)
		check('3 filter: plate mail (armor) usable', usable('PLAT01') == 1, usable('PLAT01'))
		check('3 filter: long sword unusable', usable('SW1H04') == 0, usable('SW1H04'))
	else
		check('3 op302 p1=2 without filter: the engine\'s opcode (stat 191 = 1)', st == 1, st)
		check('3 no filter: plate mail usable', usable('PLAT01') == 1, usable('PLAT01'))
		check('3 no filter: long sword usable', usable('SW1H04') == 1, usable('SW1H04'))
	end
	local ok = equip('NPPLAT', 1)
	if GEAR then
		check('3 NPC Gear: Keldorn\'s armor equipped (armor filter or full op302)', ok == true)
		if ok then unequip(1) end
	else
		check('3 no NPC Gear: Keldorn\'s armor refused', ok == false)
	end
	local okPlate = equip('PLAT01', 1)
	check('3 plate mail equipped (filter: armor type; otherwise op302)', okPlate == true)
	st = stat191(sp)
	if FILTER then check('3 filter: stat 191 back to 0 after the swap', st == 0, st) end
	if okPlate then unequip(1) end
	local okSword = equip('SW1H04', 35)
	if FILTER then
		check('3 filter: long sword refused', okSword == false)
	else
		check('3 no filter: long sword equipped', okSword == true)
	end
	if okSword then unequip(35) end
	apply(sp, { effectID = 321, res = 'UAFILT', durationType = 1, duration = 0 })
end

local function stage4()
	local sp = P(0)
	check('4 filter removed: stat 191 = 0', stat191(sp) == 0, stat191(sp))
	local boo = pickUp('MISC84')
	if WEIDU then check('4 component: Boo leaves the backpack', boo == true)
	else check('4 Boo stays (ITEM_USE flag 3 / not droppable)', boo == false) end
	setScriptName(sp, 'NALIA')
	out('Player1 script name now "' .. scriptName(sp) .. '"')
	local ring = pickUp('NPRING01')
	if WEIDU then check('4 component: Nalia keeps her ring no more', ring == true)
	else check('4 Nalia cannot take her ring out (flag 1)', ring == false) end
	setScriptName(sp, S.name or '')
	local other = pickUp('NPRING01')
	if WEIDU then check('4 component: the ring leaves anyone\'s backpack', other == true)
	else check('4 the ring is not droppable in the game files: nobody moves it', other == false) end
end

local function finish()
	out(('summary: %d pass, %d fail'):format(S.passes, S.fails))
	S.state = 'done'
	S.status('DONE ' .. S.passes .. ' pass ' .. S.fails .. ' fail')
end

local STEPS = {
	{ 1, function() S.ok = setup() end },
	{ 3, stage1 },
	{ 5, stage2 },
	{ 7, stage3a },
	{ 9, stage3b },
	{ 11, stage4 },
	{ 12, finish },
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
			if not ok then check('step ' .. st[1] .. ' ran', false, err) end
		end
	end
end

function UA_Tick()
	if S.state == 'world' then
		local ok, err = pcall(tickWorld)
		if not ok then S.status('tick error ' .. tostring(err)) end
	end
	return false
end

-- Boot (as tools/summontest) -------------------------------------------------------------------------------------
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
	if not Infinity_IsMenuOnStack('UA_TICK') then Infinity_PushMenu('UA_TICK') end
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
	pcall(EEex_Menu_LoadFile, 'UA')
	wrapGlobal('getTitle', tickStart)
	wrapGlobal('getLoadMenuTitle', tickLoad)
	S.mainAt = Infinity_GetClockTicks()
	S.status('main file loaded')
end) end)

pcall(EEex_GameState_AddInitializedListener, function() pcall(enterWorld, 'initialized') end)

S.status('probe loaded')
