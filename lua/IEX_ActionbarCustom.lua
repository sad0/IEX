-- Customizable action bar (docs/ACTIONBAR.md). Option Baldur.lua [IEX] 'Custom Action Bar', off by default.
--
-- With the option on, Shift + right click on button 1-6 of a character's class bar (the two quick weapons and the
-- four class buttons) puts the next button of that character's own set there, Ctrl + right click the previous one
-- (the set loops); Shift or Ctrl + right click on Talk (button 0) puts the character's bar back to its default. The set is made of the buttons the character's class bar
-- already has (its default bar, IEX classes included, and the class buttons a full bar moved elsewhere: the
-- Thieving button of the vanilla Cleric/Thief, the overflow buttons of an IEX class) and the quick spells for a
-- caster (no empty slot: an empty button gets no right click, the player could not leave it): a character never gets a button its class does not have, so the game's rules do not change.
-- The choice is kept per character in its LOCALS (IEXAB1..IEXAB6, the button kind + 1; 0 = default), so it is
-- saved with the game.
--
-- The class bars come from CInfButtonArray::SetState (states 1-18, 20, 21)
-- and, for an IEX class, from lua/IEX_MulticlassUI.lua (state 112). The engine's own right click (configure a
-- quick weapon or quick spell, CInfButtonArray3.cpp) is skipped for a Shift + right click the option handles.

local A = IEX_ActionbarCustom or {}
IEX_ActionbarCustom = A

local T = { SONG = 2, CAST = 3, FIND_TRAPS = 4, TALK = 5, GUARD = 7, STEALTH = 11, THIEVING = 12, TURN_UNDEAD = 13,
	USE_ITEM = 14, QUICK_ITEM1 = 21, QUICK_ITEM2 = 22, QUICK_ITEM3 = 23, QUICK_SPELL1 = 24, QUICK_SPELL2 = 25,
	QUICK_SPELL3 = 26, QUICK_WEAPON1 = 27, QUICK_WEAPON2 = 28, NONE = 100 }
A.T = T
local SPECIAL = { [T.SONG] = true, [T.FIND_TRAPS] = true, [T.STEALTH] = true, [T.THIEVING] = true, [T.TURN_UNDEAD] = true }
-- the kinds slots 7-10 have on every class bar (use item, quick items)
local SLOT_KIND = { [7] = T.USE_ITEM, [8] = T.QUICK_ITEM1, [9] = T.QUICK_ITEM2, [10] = T.QUICK_ITEM3 }
local STATE_CLERICTHIEF, STATE_CONTROLLED = 15, 112
local FIRST, LAST = 1, 6

local function log(msg) if IEX_Log then IEX_Log('[actionbar] ' .. msg) end end

-- Class bar states (CInfButtonArray::STATE_*): 1-18, monk 20, shaman 21. 112 only for an IEX class (IEX's bar).
function IEXAB_IsClassState(state, iexClass)
	if state == STATE_CONTROLLED then return iexClass and true or false end
	return (state >= 1 and state <= 18) or state == 20 or state == 21
end

-- The kinds a character may put in slots 1-6, in cycling order: its default bar's slots 1-6, the class buttons its
-- bar has elsewhere (slots 7-10, the Thieving of the cleric/thief list), the quick spells of a caster. No empty slot
-- (NONE): the engine hides an empty button and sends it no right click.
function IEXAB_Pool(default, state)
	local pool, seen = {}, {}
	local function add(k) if k and not seen[k] then seen[k] = true pool[#pool + 1] = k end end
	for i = FIRST, LAST do if default[i] ~= T.NONE then add(default[i]) end end
	for i = 7, 10 do if SPECIAL[default[i]] then add(default[i]) end end
	if state == STATE_CLERICTHIEF then add(T.THIEVING) end
	add(T.QUICK_WEAPON1) add(T.QUICK_WEAPON2)
	if seen[T.CAST] or seen[T.QUICK_SPELL1] or seen[T.QUICK_SPELL2] or seen[T.QUICK_SPELL3] then
		add(T.QUICK_SPELL1) add(T.QUICK_SPELL2) add(T.QUICK_SPELL3)
	end
	return pool
end

-- The bar shown: the default with the stored choices of slots 1-6 (choice[i] = kind, or nil = default). A choice
-- that is not in the pool is ignored. A class button that a full bar put in slots 7-10 goes back to its use item /
-- quick item there once a choice shows it in slots 1-6.
function IEXAB_Apply(default, state, choice)
	local pool = IEXAB_Pool(default, state)
	local inPool = {}
	for _, k in ipairs(pool) do inPool[k] = true end
	local bar = {}
	for i = 0, 11 do bar[i] = default[i] end
	for i = FIRST, LAST do
		local k = choice[i]
		if k and inPool[k] then bar[i] = k end
	end
	local shown = {}
	for i = FIRST, LAST do shown[bar[i]] = true end
	for i = 7, 10 do
		if SPECIAL[default[i]] and shown[default[i]] then bar[i] = SLOT_KIND[i] end
	end
	return bar
end

-- The next kind for slot `slot` after `current` (dir 1) or before it (dir -1), looping, skipping kinds shown in the
-- other slots 1-6. A current kind outside the pool (an empty slot of the default bar) starts at either end.
function IEXAB_Next(pool, bar, slot, current, dir)
	dir = dir == -1 and -1 or 1
	local n = #pool
	local at = dir == 1 and 0 or n + 1
	for i, k in ipairs(pool) do if k == current then at = i break end end
	for step = 1, n do
		local k = pool[((at - 1 + dir * step) % n + n) % n + 1]
		local used = false
		for i = FIRST, LAST do if i ~= slot and bar[i] == k then used = true break end end
		if not used then return k end
	end
	return current
end

-- --- engine side ---

A.default = A.default or nil  -- { bar = {[0..11]}, state, sprite id } of the last class bar built
A.applying = false

function IEXAB_Enabled()
	if not Infinity_GetINIValue then return false end
	local ok, v = pcall(Infinity_GetINIValue, 'IEX', 'Custom Action Bar', 0)
	return ok and tonumber(v) == 1
end

local function selected()
	local sprite = EEex_Sprite_GetSelected and EEex_Sprite_GetSelected()
	return sprite
end

local function readChoice(sprite)
	local choice = {}
	for i = FIRST, LAST do
		local v = EEex_Sprite_GetLocalInt(sprite, 'IEXAB' .. i)
		if v and v > 0 then choice[i] = v - 1 end
	end
	return choice
end

local function currentBar(array)
	local bar = {}
	for i = 0, 11 do bar[i] = array.m_buttonTypes:get(i) end
	return bar
end

local function isIexClass(sprite)
	if not IEX_Multiclass_SubClasses then return false end
	local ok, cls = pcall(function() return sprite.m_typeAI.m_Class end)
	return ok and IEX_Multiclass_SubClasses(cls) ~= nil
end

-- State listener, after IEX's own class bar (IEX_MulticlassUI.lua registers first): remember the default bar of a
-- class state, then put the character's choices in.
local function onBarState(_, state)
	A.default = nil
	local sprite = selected()
	if not sprite then return end
	if not IEXAB_IsClassState(state, state == STATE_CONTROLLED and isIexClass(sprite)) then return end
	local array = EEex_Actionbar_GetArray()
	if not array then return end
	local default = currentBar(array)
	A.default = { bar = default, state = state }
	if not IEXAB_Enabled() then return end
	local bar = IEXAB_Apply(default, state, readChoice(sprite))
	for i = 0, 11 do
		if bar[i] ~= default[i] then EEex_Actionbar_SetButton(i, bar[i]) end
	end
end

local function keyDown(a, b)
	if not (EEex_Key_IsDown and EEex_Key_GetFromName) then return false end
	for _, name in ipairs({ a, b }) do
		local ok, down = pcall(function() return EEex_Key_IsDown(EEex_Key_GetFromName(name)) end)
		if ok and down then return true end
	end
	return false
end

-- Shift (dir 1, next) or Ctrl (dir -1, previous) + right click on button `index`: true = handled (the engine's own
-- right click is skipped). dir nil = no modifier: the engine's right click.
function IEXAB_RightClick(index, dir)
	if dir == true then dir = 1 end
	if not dir or not IEXAB_Enabled() then return false end
	local d = A.default
	local array = EEex_Actionbar_GetArray()
	local sprite = selected()
	if not d or not array or not sprite or array.m_nState ~= d.state then return false end
	if index == 0 then
		for i = FIRST, LAST do EEex_Sprite_SetLocalInt(sprite, 'IEXAB' .. i, 0) end
	elseif index >= FIRST and index <= LAST then
		local bar = currentBar(array)
		local pool = IEXAB_Pool(d.bar, d.state)
		local k = IEXAB_Next(pool, bar, index, bar[index], dir)
		EEex_Sprite_SetLocalInt(sprite, 'IEXAB' .. index, k == d.bar[index] and 0 or k + 1)
	else
		return false
	end
	local bar = IEXAB_Apply(d.bar, d.state, readChoice(sprite))
	for i = 0, 11 do array.m_buttonTypes:set(i, bar[i]) end
	if IEX_ActionbarApplyOverrides then pcall(IEX_ActionbarApplyOverrides, array, d.state) end
	if IEX_ActionbarUpdate then IEX_ActionbarUpdate(array) end
	return true
end

local function onRightClick(index)
	local dir = keyDown('Left Shift', 'Right Shift') and 1 or keyDown('Left Ctrl', 'Right Ctrl') and -1 or nil
	local ok, handled = pcall(IEXAB_RightClick, index, dir)
	if not ok then log('right click: ' .. tostring(handled)) return false end
	return handled
end

if not A.listenersAdded and EEex_Actionbar_AddListener then
	A.listenersAdded = true
	EEex_Actionbar_AddListener(onBarState)
	A.barListenerFn = onBarState
	if IEX_NativeHook_AddListener then
		local ok, why = IEX_NativeHook_AddListener('actionButtonR', onRightClick)
		if not ok then log('Shift + right click not available: ' .. tostring(why)) end
	end
end
if IEXAP_MarkInternal and A.barListenerFn then IEXAP_MarkInternal(A.barListenerFn) end
