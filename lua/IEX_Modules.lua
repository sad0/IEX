-- The player modules EEex.ini switches on ([X Module] Enable=1, read at start; the Modules tab of the options
-- screen writes them). Behaviour as EEex 1.3.1 shows it (difftest modules 2026-10-29, eeex-docs.readthedocs.io
-- "Components"); IEX's own code. Menus: IEXMOD.menu (override), same menu names as EEex.
--   Empty Container   gray highlight for empty containers (native hook: src/core/modules.cpp)
--   Time Step         a key (D) that advances a paused game by one tick; held half a second: time flows
--   Timer             bars left of the party portraits: modal action (red), contingency check (green),
--                     spell / item cooldown (cyan)
--   Effect Menu       a key (Left Shift) held over a creature lists the spells affecting it
--   Attack Info       to-hit chances of the selected party against the creature under an attack cursor
--                     (Left Alt: the creature against the party)
--   Scale             a custom UI scale (an option of the options screen, B3Scale_SetPercentage / SetWidth for UI
--                     mods such as Infinity UI++; native side: src/core/ui_scale.cpp)
--   Hotkey            spell / portrait hotkeys with key sequences and modifiers, written in override/B3Hotkey.lua
--   Invisibility      while a selected party member sees invisible (opcode 193), invisible creatures can be picked
--                     with the cursor and show their selection circle (native side: src/core/invis_targets.cpp)

IEXModules = IEXModules or {}
local MOD = IEXModules
IEX_ModulesAvailable = IEX_ModulesAvailable or {}
IEXOpt = IEXOpt or {}
IEXOpt.strings = IEXOpt.strings or {}
local S = IEXOpt.strings

local function log(msg)
	if IEX_Log then pcall(IEX_Log, '[Modules] ' .. tostring(msg)) end
end

-- EEex.ini [<section>] Enable=1 or `["<name>"] = true` in override/EEex_Modules.lua (lua/IEX_Settings.lua).
local function moduleEnabled(name, section)
	if IEX_ModuleEnabled then return IEX_ModuleEnabled(name, section) end
	local ini = IEX_Settings and IEX_Settings.eeexIni
	local s = type(ini) == 'table' and ini[section]
	return type(s) == 'table' and tonumber(s.enable) == 1
end

local function now() return Infinity_GetClockTicks() end
local function worldActive()
	local ok, r = pcall(function() return worldScreen ~= nil and e:GetActiveEngine() == worldScreen end)
	return ok and r
end
local function paused()
	local ok, r = pcall(function() return worldScreen:CheckIfPaused() end)
	return ok and r and true or false
end
local function togglePause() pcall(function() worldScreen:TogglePauseGame(true) end) end
local function gameTick()
	local ok, t = pcall(function() return EEex_EngineGlobal_CBaldurChitin.m_pObjectGame.m_worldTime.m_gameTime end)
	return ok and t or 0
end
local function keyCode(name) return EEex_Key_GetFromName and EEex_Key_GetFromName(name) or nil end
-- A key binding option value { modifier..., key } matches when its last key is `key` and the others are held.
local function keysMatch(keys, key)
	if type(keys) ~= 'table' or #keys == 0 or keys[#keys] ~= key then return false end
	for i = 1, #keys - 1 do
		if not (EEex_Key_IsDown and EEex_Key_IsDown(keys[i])) then return false end
	end
	return true
end
local function keysHeld(keys)
	if type(keys) ~= 'table' or #keys == 0 then return false end
	for i = 1, #keys do
		if not (EEex_Key_IsDown and EEex_Key_IsDown(keys[i])) then return false end
	end
	return true
end

-- Option helpers (EEex_Options classes); values persist in Baldur.lua [EEex Modules].
local function keyOption(id, keyName, storageKey)
	EEex_Options_Register(id, EEex_Options_Option.new({
		['default'] = { keyCode(keyName) },
		['type'] = EEex_Options_KeybindType.new(),
		['accessor'] = EEex_Options_KeybindAccessor.new(),
		['storage'] = EEex_Options_KeybindLuaStorage.new({ ['section'] = 'EEex Modules', ['key'] = storageKey }),
	}))
	return EEex_Options_Get(id)
end
local function numOption(id, default, min, max, storageKey, onChange)
	EEex_Options_Register(id, EEex_Options_Option.new({
		['default'] = default,
		['type'] = EEex_Options_EditType.new(),
		['accessor'] = EEex_Options_ClampedAccessor.new({ ['min'] = min, ['max'] = max }),
		['storage'] = EEex_Options_NumberLuaStorage.new({ ['section'] = 'EEex Modules', ['key'] = storageKey }),
		['onChange'] = onChange,
	}))
	return EEex_Options_Get(id)
end
local function toggleOption(id, default, storageKey, onChange)
	EEex_Options_Register(id, EEex_Options_Option.new({
		['default'] = default,
		['type'] = EEex_Options_ToggleType.new(),
		['accessor'] = EEex_Options_ClampedAccessor.new({ ['min'] = 0, ['max'] = 1 }),
		['storage'] = EEex_Options_NumberLuaStorage.new({ ['section'] = 'EEex Modules', ['key'] = storageKey }),
		['onChange'] = onChange,
	}))
	return EEex_Options_Get(id)
end
local function entry(id, label, desc, widget)
	S[id .. '_LABEL'] = label
	S[id .. '_DESC'] = desc
	return EEex_Options_DisplayEntry.new({ ['optionID'] = id, ['label'] = id .. '_LABEL',
		['description'] = id .. '_DESC', ['widget'] = widget })
end
local function optValue(o, default)
	if not o then return default end
	local ok, v = pcall(function() return o:get() end)
	if ok and v ~= nil then return v end
	return default
end

-- Menus of IEXMOD.menu, loaded once the game's UI is up.
MOD.menusLoaded = MOD.menusLoaded or false
local function loadMenus()
	MOD.menusLoaded = IEX_MenuLoadFile and IEX_MenuLoadFile('IEXMOD') or false
	if not MOD.menusLoaded then log('IEXMOD.MENU not found: the modules have no menus') end
end
local function push(menu)
	if MOD.menusLoaded and not Infinity_IsMenuOnStack(menu) then Infinity_PushMenu(menu) end
end
local function pop(menu)
	if MOD.menusLoaded and Infinity_IsMenuOnStack(menu) then Infinity_PopMenu(menu) end
end
local function setArea(name, x, y, w, h)
	pcall(Infinity_SetArea, name, math.floor(x + 0.5), math.floor(y + 0.5), math.floor(w + 0.5), math.floor(h + 0.5))
end
-- The cursor in screen coordinates, the space of Infinity_SetArea on our menus (their origin is the screen's top
-- left). NOT Infinity_GetMousePosition: the engine returns the pointer relative to the menu on top of the stack,
-- as if that menu were centred (x - (screenWidth - menuWidth) / 2). Our menus
-- have no size (0 x 0), so it gave the cursor minus half the screen: popups in the top left corner (IEX issue #3).
local function mousePos()
	local ok, x, y = pcall(EEex_Menu_GetMousePos)
	if ok and type(x) == 'number' and type(y) == 'number' then return x, y end
	return 0, 0
end
-- Top left corner of a w x h popup beside the cursor: below right of it, on the other side of the cursor when it
-- would leave the screen, always inside the screen.
local function popupAt(w, h, gap)
	local mx, my = mousePos()
	local sw, sh = 1024, 768
	pcall(function() sw, sh = Infinity_GetScreenSize() end)
	local x, y = mx + gap, my + gap
	if x + w > sw then x = mx - gap - w end
	if y + h > sh then y = my - gap - h end
	x = math.max(0, math.min(x, sw - w))
	y = math.max(0, math.min(y, sh - h))
	return x, y
end

-- Per-frame work of the enabled modules (B3TimeStep_Menu's tick label, pushed on the world screen).
MOD.ticks = MOD.ticks or {}
function IEXModules_Tick()
	for _, fn in ipairs(MOD.ticks) do
		local ok, err = pcall(fn)
		if not ok then
			MOD.tickErrors = (MOD.tickErrors or 0) + 1
			if MOD.tickErrors <= 10 then log('tick: ' .. tostring(err)) end
		end
	end
	return false
end
local function keepTickMenu()
	if #MOD.ticks > 0 and worldActive() then push('B3TimeStep_Menu') end
end

-----------------------------------------------------------------------
-- Empty Container
-----------------------------------------------------------------------

local GRAY, CYAN = 0x808080, 0xFFFF00
local function setupEmptyContainer()
	-- a mod may replace the callback (SadoEE's valuable containers): it is looked up at every call
	if B3EmptyContainer_Hook_OnBeforeContainerOutlineRender == nil then
		function B3EmptyContainer_Hook_OnBeforeContainerOutlineRender(container, color)
			if color.value == CYAN and container.m_lstItems.m_nCount == 0 then color.value = GRAY end
		end
	end
	if not (IEX_SetEmptyContainerHook and IEX_SetEmptyContainerHook(true)) then
		log('Empty Container: the engine hook is not available')
	end
end

-----------------------------------------------------------------------
-- Time Step
-----------------------------------------------------------------------

local TS = { active = false }
MOD.timeStep = TS
local function setupTimeStep()
	TS.key = keyOption('B3TimeStep_Keybind', 'D', 'Time Step Keybind')
	EEex_Key_AddPressedListener(function(key)
		if not keysMatch(optValue(TS.key), key) then return end
		if TS.active or not worldActive() or not paused() then return end
		if Infinity_IsMenuOnStack('EEex_Options') then return end
		TS.active, TS.flowing, TS.start, TS.tick = true, false, now(), gameTick()
		togglePause()
	end)
	MOD.ticks[#MOD.ticks + 1] = function()
		if not TS.active then return end
		local held = keysHeld(optValue(TS.key))
		if not TS.flowing and held and now() - TS.start >= 500 then TS.flowing = true end
		if TS.flowing then
			if not held then
				TS.active = false
				if not paused() then togglePause() end
			end
		elseif gameTick() ~= TS.tick then
			TS.active = false
			if not paused() then togglePause() end
		end
	end
	EEex_Options_AddTab('EEex_Options_TRANSLATION_TimeStep_TabTitle', function() return { {
		entry('B3TimeStep_Keybind', 'Advance Time Keybind',
			'While the game is paused, this key lets time run for the shortest possible moment (one game tick), then pauses again.\n\nHeld for half a second, it lets time run until it is released.',
			EEex_Options_KeybindWidget.new()),
	} } end)
	S.EEex_Options_TRANSLATION_TimeStep_TabTitle = 'Module: Time Step'
end

-----------------------------------------------------------------------
-- Timer
-----------------------------------------------------------------------

local TM = { portraits = {}, at = 0 }
MOD.timer = TM
-- EEex 1.3.1 draws the bars about 15 UI pixels left of the portrait (difftest modules 2026-10-29 screenshots)
local BAR_W, BAR_GAP = 2, 12
-- The portrait buttons of the sidebars (button.portrait = party slot 0-5), as the screen shows them.
local function findPortraits()
	TM.portraits = {}
	for _, menuName in ipairs({ 'RIGHT_SIDEBAR', 'LEFT_SIDEBAR' }) do
		local menu = EEex_Menu_Find(menuName)
		local item = menu and menu.items
		while item ~= nil do
			local ok, slot = pcall(function()
				local v = item.button.portrait
				if v == nil then return nil end
				return EEex_Menu_GetItemVariant(v)
			end)
			if ok and type(slot) == 'number' and slot >= 0 and slot <= 5 and not TM.portraits[slot + 1] then
				TM.portraits[slot + 1] = item
			end
			item = item.next
		end
	end
end
local function hasContingency(sprite)
	local found = false
	pcall(function()
		EEex_Utility_IterateCPtrList(sprite.m_timedEffectList, function(effect)
			if effect.m_effectId == 232 then found = true return true end
		end)
	end)
	return found
end
-- Fraction (0-1) of the bar `kind` (1 modal, 2 contingency, 3 cast) for party slot `slot`, or nil.
local function barFraction(kind, sprite)
	if kind == 1 then
		if not TM.showModal or sprite.m_nModalState == 0 then return nil end
		return 1 - EEex_Sprite_GetModalTimer(sprite) / 100
	elseif kind == 2 then
		if not TM.showContingency then return nil end
		local id = sprite.m_id
		local now = gameTick()
		if TM.contAt ~= now then TM.contAt, TM.cont = now, {} end
		local has = TM.cont[id]
		if has == nil then has = hasContingency(sprite) TM.cont[id] = has end
		if not has then return nil end
		return 1 - math.max(0, math.min(100, sprite.m_contingencyCountdown)) / 100
	else
		if not TM.showCast then return nil end
		local c = sprite.m_castCounter
		if c < 0 then return nil end
		return 1 - math.min(c, 100) / 100
	end
end
function IEXTimer_Bar(kind, slot)
	local ok, shown = pcall(function()
		if Infinity_GetClockTicks() - TM.at > 1000 then TM.at = Infinity_GetClockTicks() findPortraits() end
		local item = TM.portraits[slot]
		local sprite = EEex_Sprite_GetInPortrait(slot - 1)
		if not item or not sprite then return false end
		local f = barFraction(kind, sprite)
		if not f or f <= 0 then return false end
		local x, y, w, h = EEex_Menu_GetUIItemArea(item)
		local gap = TM.hug and 0 or BAR_GAP
		local bx = x - gap - kind * (BAR_W + 1)
		local bh = h * math.min(f, 1)
		setArea('B3TIMER_' .. ({ 'M', 'C', 'S' })[kind] .. slot, bx, y + h - bh, BAR_W, bh)
		return true
	end)
	return ok and shown or false
end
local function setupTimer()
	local modal = toggleOption('B3Timer_ShowModalTimer', 1, 'Timer Show Modal')
	local cont = toggleOption('B3Timer_ShowContingencyTimer', 1, 'Timer Show Contingency')
	local cast = toggleOption('B3Timer_ShowCastTimer', 1, 'Timer Show Cast')
	local hug = toggleOption('B3Timer_HugPortraits', 0, 'Timer Hug Portraits')
	MOD.ticks[#MOD.ticks + 1] = function()
		TM.showModal = optValue(modal, 1) ~= 0
		TM.showContingency = optValue(cont, 1) ~= 0
		TM.showCast = optValue(cast, 1) ~= 0
		TM.hug = optValue(hug, 0) ~= 0
		push('B3Timer_Menu')
	end
	EEex_Options_AddTab('EEex_Options_TRANSLATION_Timer_TabTitle', function() return { {
		entry('B3Timer_HugPortraits', 'Hug Portraits', 'The bars touch their portrait (no gap).', EEex_Options_ToggleWidget.new()),
		entry('B3Timer_ShowCastTimer', 'Show Cast Timer',
			'A cyan bar beside the portrait: time left before the character can use a spell or an item again.',
			EEex_Options_ToggleWidget.new()),
		entry('B3Timer_ShowContingencyTimer', 'Show Contingency Timer',
			'A green bar beside the portrait of a character with a contingency: time until its conditions are checked again.\n\nSome mods use hidden contingencies: the bar can then show up on its own.',
			EEex_Options_ToggleWidget.new()),
		entry('B3Timer_ShowModalTimer', 'Show Modal Timer',
			'A red bar beside the portrait: time until the current modal action (find traps, turn undead, battle song...) applies again.',
			EEex_Options_ToggleWidget.new()),
	} } end)
	S.EEex_Options_TRANSLATION_Timer_TabTitle = 'Module: Timer'
end

-----------------------------------------------------------------------
-- Effect Menu
-----------------------------------------------------------------------

local EM = { open = false }
MOD.effectMenu = EM
iexEffMenuRows = iexEffMenuRows or {}
iexEffMenuRow = 0
function IEXEffMenu_Icon(r) local x = iexEffMenuRows[r] return x and x.icon or '' end
function IEXEffMenu_Name(r) local x = iexEffMenuRows[r] return x and x.name or '' end
function B3EffectMenu_IsOpen() return EM.open end

local function spellRows(sprite)
	local rows, seen = {}, {}
	pcall(function()
		EEex_Utility_IterateCPtrList(sprite.m_timedEffectList, function(effect)
			local res = effect.m_sourceRes:get()
			if res and res ~= '' and not seen[res:upper()] then
				seen[res:upper()] = true
				local name, icon = nil, ''
				local ok, header = pcall(EEex_Resource_Demand, res, 'SPL')
				if not ok or not header then ok, header = pcall(EEex_Resource_Demand, res, 'ITM') end
				if ok and header then
					pcall(function()
						local strref = header.genericName
						if strref and strref ~= -1 and strref ~= 0xFFFFFFFF then name = Infinity_FetchString(strref) end
					end)
					pcall(function() icon = header.spellbookIcon:get() end)
					if icon == '' then pcall(function() icon = header.itemIcon:get() end) end
				end
				if name == nil or name == '' then name = S.B3EffectMenu_TRANSLATION_No_Name end
				rows[#rows + 1] = { res = res, name = name, icon = icon or '' }
			end
		end)
	end)
	table.sort(rows, function(a, b) return tostring(a.name) < tostring(b.name) end)
	return rows
end
local function layoutEffectMenu(rowCount)
	local w, rowH = 260, 44
	local h = rowCount * rowH + 12
	local x, y = popupAt(w, h, 16)
	setArea('B3EffectMenu_Menu_Border', x - 2, y - 2, w + 4, h + 4)
	setArea('B3EffectMenu_Menu_Background', x, y, w, h)
	setArea('B3EffectMenu_Menu_List', x + 6, y + 6, w - 12, h - 12)
end
local function setupEffectMenu()
	S.B3EffectMenu_TRANSLATION_No_Name = '(No Name)'
	EM.key = keyOption('B3EffectMenu_LaunchKeybind', 'Left Shift', 'Effect Menu Launch Keybind')
	EM.rows = numOption('B3EffectMenu_RowCount', 4, 1, 20, 'Effect Menu Row Count')
	B3EffectMenu_Key = (optValue(EM.key) or {})[1]
	MOD.ticks[#MOD.ticks + 1] = function()
		local keys = optValue(EM.key)
		B3EffectMenu_Key = type(keys) == 'table' and keys[#keys] or B3EffectMenu_Key
		local held = keysHeld(keys)
		if EM.open then
			if held or EEex_Menu_IsCursorWithin('B3EffectMenu_Menu', 'B3EffectMenu_Menu_Background') then return end
			EM.open, EM.target = false, nil
			pop('B3EffectMenu_Menu')
			return
		end
		if not held then return end
		local target = EEex_GameObject_GetUnderCursor()
		if not (target and EEex_GameObject_IsSprite(target)) then return end
		iexEffMenuRows = spellRows(target)
		if #iexEffMenuRows == 0 then return end
		EM.open, EM.target = true, target.m_id
		local n = math.min(#iexEffMenuRows, optValue(EM.rows, 4))
		layoutEffectMenu(n)
		push('B3EffectMenu_Menu')
	end
	EEex_Options_AddTab('EEex_Options_TRANSLATION_EffectMenu_TabTitle', function() return { {
		entry('B3EffectMenu_LaunchKeybind', 'Launch Keybind',
			'Hold this key with the mouse over a creature to list the spells affecting it.', EEex_Options_KeybindWidget.new()),
		entry('B3EffectMenu_RowCount', 'Row Count', 'How many rows the list shows at once.', EEex_Options_EditWidget.new()),
	} } end)
	S.EEex_Options_TRANSLATION_EffectMenu_TabTitle = 'Module: Effect Menu'
end

-----------------------------------------------------------------------
-- Attack Info
-----------------------------------------------------------------------

local AI = { open = false }
MOD.attackInfo = AI
iexAtkRows = iexAtkRows or {}
iexAtkRow = 0
function IEXAtk_Title() return AI.title or '' end
function IEXAtk_Point() return optValue(AI.font, 11) end
function IEXAtk_Cell(r, c) local x = iexAtkRows[r] return x and x[c] or '' end

-- The chance is CGameSprite::Hit's own: IEX_Sprite_WeaponHitChance (src/core/sa_feats.cpp) counts the d20 faces that
-- hit with every term of Hit (THAC0 - AC, luck, AC modifier by damage type, HITBONUS, THAC0BONUSRIGHT / LEFT where the
-- engine put the weapon and launcher bonus, proficiency, STR / DEX, melee / missile bonus, fighting style, racial
-- bonus and two-weapon penalties, attack of opportunity, berserk, invisibility, range, hated race, selective bonuses
-- and protections, critical hit / miss ranges). The off hand only when the creature really attacks with it
-- (IEX_Sprite_CanAttackWithLeftHand, as Swing decides). A weapon the target is immune to (opcode 120) shows "Immune".
-- IEX issue #11: the old Lua formula took only base THAC0 + the item's own bonus, so an archer with THAC0 4 on the
-- record screen showed 60% against AC 5 instead of 95%.
local function stat(sprite, id)
	local ok, v = pcall(EEex_Sprite_GetStat, sprite, id)
	return ok and tonumber(v) or 0
end
local function itemIn(sprite, slot)
	local ok, item = pcall(function() return sprite.m_equipment.m_items:get(slot) end)
	return ok and item or nil
end
-- Without the native helper (engine data missing): the record screen's THAC0 (STATS.IDS THAC0 7 - THAC0BONUSRIGHT 84
-- / THAC0BONUSLEFT 85 - HITBONUS 151) and luck 32 against AC 2 + the AC modifier of the damage type (3..6).
local function fallbackChance(attacker, target, item, ability, left)
	local thac0 = stat(attacker, 7) - stat(attacker, left and 85 or 84) - stat(attacker, 151)
	local mod = 0
	pcall(function()
		local res = item.pRes.resref:get()
		local header = EEex_Resource_Demand(res, 'ITM')
		local ab = header and header:getAbility(ability)
		local dt = ab and ab.damageType
		if dt == 1 then mod = stat(target, 5) elseif dt == 2 or dt == 5 then mod = stat(target, 3)
		elseif dt == 3 then mod = stat(target, 6) elseif dt == 4 then mod = stat(target, 4) end
	end)
	local need = thac0 - (stat(target, 2) + mod) - stat(attacker, 32)
	need = math.max(2, math.min(20, need))
	return (21 - need) * 5
end
-- Text of one hand's cell: "75%", "Immune", or nil when that hand does not attack.
local function handCell(attacker, target, left)
	local slot, ability = 9, 0
	if not left then
		local ok, sel, ab = pcall(function()
			return attacker.m_equipment.m_selectedWeapon, attacker.m_equipment.m_selectedWeaponAbility
		end)
		slot, ability = ok and tonumber(sel) or 10, ok and tonumber(ab) or 0
	elseif IEX_Sprite_CanAttackWithLeftHand then
		if not IEX_Sprite_CanAttackWithLeftHand(attacker) then return nil end
	end
	local item = itemIn(attacker, slot)
	if not item then return nil end
	if IEX_Sprite_WeaponImmune and IEX_Sprite_WeaponImmune(attacker, target, slot, item) == true then return 'Immune' end
	local chance = IEX_Sprite_WeaponHitChance and IEX_Sprite_WeaponHitChance(attacker, target, item, ability, left)
	if chance == nil then chance = fallbackChance(attacker, target, item, ability, left) end
	return math.floor(chance) .. '%'
end
local function isEnemy(sprite)
	local ok, ea = pcall(function() return sprite.m_typeAI.m_EnemyAlly end)
	return ok and ea and ea >= 200
end
local function setupAttackInfo()
	AI.font = numOption('B3AttackInfo_FontPoint', 11, 6, 40, 'Attack Info Font Point')
	AI.openKey = keyOption('B3AttackInfo_OpenKeybind', 'Left Ctrl', 'Attack Info Open Keybind')
	AI.reverseKey = keyOption('B3AttackInfo_ReverseKeybind', 'Left Alt', 'Attack Info Reverse Keybind')
	AI.withCursor = toggleOption('B3AttackInfo_OpenWithAttackCursor', 1, 'Attack Info Open With Attack Cursor')
	AI.headers = toggleOption('B3AttackInfo_ShowColumnHeaders', 1, 'Attack Info Show Column Headers')
	AI.enabled = toggleOption('B3AttackInfo_Enable', 1, 'Attack Info Enabled')
	function B3AttackInfo_SetEnabled(on) pcall(function() AI.enabled:set(on and 1 or 0) end) end
	MOD.ticks[#MOD.ticks + 1] = function()
		local target = optValue(AI.enabled, 1) ~= 0 and EEex_GameObject_GetUnderCursor() or nil
		if target and not EEex_GameObject_IsSprite(target) then target = nil end
		local party = {}
		if target then
			EEex_Sprite_IterateSelected(function(s) if s.m_id ~= target.m_id then party[#party + 1] = s end end)
		end
		local want = target and #party > 0 and (keysHeld(optValue(AI.openKey)) or keysHeld(optValue(AI.reverseKey))
			or (optValue(AI.withCursor, 1) ~= 0 and isEnemy(target)))
		if not want then
			if AI.open then AI.open = false pop('B3AttackInfo_Menu') end
			return
		end
		local reverse = keysHeld(optValue(AI.reverseKey))
		local rows, anyOff = {}, false
		for _, s in ipairs(party) do
			local attacker, defender = s, target
			if reverse then attacker, defender = target, s end
			local main = handCell(attacker, defender, false) or ''
			local off = handCell(attacker, defender, true)
			if off then anyOff = true end
			rows[#rows + 1] = { EEex_Sprite_GetName(s) or '?', main, off or '' }
		end
		if optValue(AI.headers, 1) ~= 0 then table.insert(rows, 1, { '', 'Main', anyOff and 'Offhand' or '' }) end
		iexAtkRows = rows
		AI.title = reverse and 'Target attacks party' or 'Party attacks target'
		local w, h = 230, 26 + #rows * 18
		local x, y = popupAt(w + 4, h + 4, 18)
		setArea('B3AttackInfo_Menu_Border', x, y, w + 4, h + 4)
		setArea('B3AttackInfo_Menu_Background', x + 2, y + 2, w, h)
		setArea('B3AttackInfo_Menu_Title', x + 8, y + 4, w - 12, 20)
		setArea('B3AttackInfo_Menu_List', x + 6, y + 26, w - 8, h - 26)
		AI.open = true
		push('B3AttackInfo_Menu')
	end
	EEex_Options_AddTab('EEex_Options_TRANSLATION_AttackInfo_TabTitle', function() return { {
		entry('B3AttackInfo_Enable', 'Enabled', 'Shows the attack information popup.', EEex_Options_ToggleWidget.new()),
		entry('B3AttackInfo_FontPoint', 'Font Point', 'Size of the popup text.', EEex_Options_EditWidget.new()),
		entry('B3AttackInfo_OpenKeybind', 'Open Keybind', 'Held over a creature, this key opens the popup.',
			EEex_Options_KeybindWidget.new()),
		entry('B3AttackInfo_OpenWithAttackCursor', 'Open With Attack Cursor',
			'The popup opens by itself over a hostile creature.', EEex_Options_ToggleWidget.new()),
		entry('B3AttackInfo_ReverseKeybind', 'Reverse Keybind',
			'Held, the popup shows the chances of the creature under the cursor against the selected party members.',
			EEex_Options_KeybindWidget.new()),
		entry('B3AttackInfo_ShowColumnHeaders', 'Show Column Headers', 'The first row names the columns.',
			EEex_Options_ToggleWidget.new()),
	} } end)
	S.EEex_Options_TRANSLATION_AttackInfo_TabTitle = 'Module: Attack Info'
end


-----------------------------------------------------------------------
-- Scale
-----------------------------------------------------------------------

-- The UI size between the engine's two: 0 = its 'Scale UI' size (768 high), 1 = one UI pixel per screen pixel
-- (as with 'Scale UI' off). B3Scale_SetWidth gives the UI width instead. Kept until the next call or the end of
-- the session; the option of the Scale tab is applied at start and when it changes.
local SC = {}
MOD.scale = SC
local function scaleSet(mode, value)
	if not IEX_UIScale_Set then return false end
	local ok, r = pcall(IEX_UIScale_Set, mode, value)
	if not ok then log('Scale: ' .. tostring(r)) return false end
	if not r and not SC.warned then
		SC.warned = true
		local info = IEX_UIScale_Get and IEX_UIScale_Get() or {}
		log('Scale: the engine hook is not available (' .. tostring(info.why) .. ')')
	end
	return r
end
local function applyScaleOption()
	if optValue(SC.custom, 0) ~= 0 then
		scaleSet('percent', optValue(SC.percent, 0) / 100)
	else
		scaleSet('engine', 0)
	end
end
local function setupScale()
	function B3Scale_SetPercentage(p)
		p = tonumber(p) or 0
		return scaleSet('percent', math.max(0, math.min(1, p)))
	end
	function B3Scale_SetWidth(w)
		w = tonumber(w)
		if not w or w <= 0 then return false end
		return scaleSet('width', w)
	end
	function B3Scale_Reset() return scaleSet('engine', 0) end
	-- { mode, value, width, height, engineWidth, engineHeight, available }
	function B3Scale_GetInfo() return IEX_UIScale_Get and IEX_UIScale_Get() or { available = false } end
	SC.custom = toggleOption('B3Scale_Custom', 0, 'Scale Custom',
		function(o, old) if old ~= nil then applyScaleOption() end end)
	SC.percent = numOption('B3Scale_Percentage', 0, 0, 100, 'Scale Percentage',
		function(o, old) if old ~= nil then applyScaleOption() end end)
	EEex_Options_AddTab('EEex_Options_TRANSLATION_Scale_TabTitle', function() return { {
		entry('B3Scale_Custom', 'Custom UI Scale',
			'Uses the size below instead of the game\'s own UI size ("Scale UI" in the graphics options).',
			EEex_Options_ToggleWidget.new()),
		entry('B3Scale_Percentage', 'UI Size (%)',
			'0: the game\'s scaled UI (768 pixels high, the largest buttons and text). 100: one UI pixel per screen ' ..
			'pixel (the smallest). Values between make the UI smaller step by step.',
			EEex_Options_EditWidget.new()),
	} } end)
	S.EEex_Options_TRANSLATION_Scale_TabTitle = 'Module: Scale'
	IEX_AddListener('GameStateInitialized', function()
		if optValue(SC.custom, 0) ~= 0 then applyScaleOption() end
	end)
end

-----------------------------------------------------------------------
-- Hotkey
-----------------------------------------------------------------------

-- override/B3Hotkey.lua (IEX installs a commented example when there is none) calls these. keys: key names
-- (EEex_Key_GetFromName names: 'a', '1', 'F5', 'Left Shift'...); the Ctrl / Shift / Alt keys among them must be
-- held, the others are pressed in order and kept down (EEex keybinds). The hotkeys work on the game screen only.
local HK = { count = 0 }
MOD.hotkey = HK
local MODIFIERS = { ['Left Shift'] = true, ['Right Shift'] = true, ['Left Ctrl'] = true, ['Right Ctrl'] = true,
	['Left Alt'] = true, ['Right Alt'] = true }
local function addHotkey(keys, fn, what)
	if type(keys) == 'string' then keys = { keys } end
	if type(keys) ~= 'table' or #keys == 0 then
		log('Hotkey: ' .. what .. ': a list of key names is expected')
		return false
	end
	local main, mods = {}, {}
	for _, name in ipairs(keys) do
		local code = keyCode(name)
		if not code or code == 0 then
			log('Hotkey: ' .. what .. ': unknown key "' .. tostring(name) .. '"')
			return false
		end
		if MODIFIERS[name] then mods[#mods + 1] = code else main[#main + 1] = code end
	end
	if #main == 0 then
		log('Hotkey: ' .. what .. ': no key besides Ctrl / Shift / Alt')
		return false
	end
	HK.count = HK.count + 1
	EEex_Keybinds_Update('B3Hotkey_' .. HK.count, {
		keys = main, modifierKeys = mods, fireType = EEex_Keybinds_FireType.DOWN,
		callback = function()
			if not worldActive() or Infinity_IsMenuOnStack('EEex_Options') then return end
			fn()
		end,
	})
	return true
end
local function setupHotkey()
	-- B3Hotkey_Cast(keys, resref [, secondResref]): the leader of the selection casts its memorized spell /
	-- innate ability resref; with secondResref, resref opens a spell list (opcode 214) and secondResref is
	-- picked from it.
	function B3Hotkey_Cast(keys, resref, secondResref)
		return addHotkey(keys, function()
			if secondResref then EEex_Keybinds_CastTwoStep(resref, secondResref) else EEex_Keybinds_Cast(resref) end
		end, tostring(resref))
	end
	-- B3Hotkey_SelectPortrait(keys, portraitIndex [, dontUnselect]): portraitIndex 0-5 (0 = first portrait).
	function B3Hotkey_SelectPortrait(keys, portraitIndex, dontUnselect)
		return addHotkey(keys, function() EEex_Keybinds_SelectPortrait(portraitIndex, dontUnselect) end,
			'portrait ' .. tostring(portraitIndex))
	end
	-- B3Hotkey_Run(keys, fn): any Lua function.
	function B3Hotkey_Run(keys, fn)
		if type(fn) ~= 'function' then return false end
		return addHotkey(keys, fn, 'function')
	end
	local loaded = false
	IEX_AddListener('GameStateInitialized', function()
		if loaded then return end
		loaded = true
		local ok, err = pcall(EEex_DoFile, 'B3Hotkey')
		if ok then log('Hotkey: B3Hotkey.lua loaded, ' .. HK.count .. ' hotkeys')
		else log('Hotkey: B3Hotkey.lua: ' .. tostring(err)) end
	end)
end

-----------------------------------------------------------------------
-- Invisibility
-----------------------------------------------------------------------

-- True when a selected creature sees invisible creatures (opcode 193 sets m_bSeeInvisible).
function B3Invis_CanSelectedSeeInvis()
	local found = false
	if not EEex_Sprite_IterateSelected then return false end
	EEex_Sprite_IterateSelected(function(sprite)
		if found then return end
		local ok, v = pcall(function() return sprite:getActiveStats().m_bSeeInvisible end)
		if ok and v and v ~= 0 then found = true end
	end)
	return found
end
local function setupInvisibility()
	if not IEX_SetInvisTargets then error('IEX_SetInvisTargets is missing') end
	local info = IEX_InvisTargetsInfo and IEX_InvisTargetsInfo() or {}
	if not info.available then log('Invisibility: the engine hook is not available (' .. tostring(info.why) .. ')') end
	local last = nil
	MOD.ticks[#MOD.ticks + 1] = function()
		local on = B3Invis_CanSelectedSeeInvis()
		if on ~= last then
			last = on
			IEX_SetInvisTargets(on)
		end
	end
	IEX_AddListener('GameStateDestroyed', function() last = nil IEX_SetInvisTargets(false) end)
end

-----------------------------------------------------------------------
-- Start
-----------------------------------------------------------------------

local SETUP = {
	{ 'B3EmptyContainer', 'empty container module', setupEmptyContainer },
	{ 'B3TimeStep', 'time step module', setupTimeStep },
	{ 'B3Timer', 'timer module', setupTimer },
	{ 'B3EffMen', 'effect menu module', setupEffectMenu },
	{ 'B3AttackInfo', 'attack info module', setupAttackInfo },
	{ 'B3Scale', 'scale module', setupScale },
	{ 'B3Hotkey', 'hotkey module', setupHotkey },
	{ 'B3Invis', 'invisibility module', setupInvisibility },
}
for _, m in ipairs(SETUP) do IEX_ModulesAvailable[m[1]] = true end

if not MOD.started then
	MOD.started = true
	for _, m in ipairs(SETUP) do
		if moduleEnabled(m[1], m[2]) then
			local ok, err = pcall(m[3])
			if ok then
				EEex_Modules[m[1]] = true
				log(m[2] .. ' on')
			else
				log(m[2] .. ': ' .. tostring(err))
			end
		end
	end
	if #MOD.ticks > 0 then
		EEex_Menu_AddMainFileLoadedListener(loadMenus)
		if EEex_Menu_AddAfterMainFileReloadedListener then EEex_Menu_AddAfterMainFileReloadedListener(loadMenus) end
		IEX_AddListener('EngineTickDone', function() pcall(keepTickMenu) end)
	end
end
