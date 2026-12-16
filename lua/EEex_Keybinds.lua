-- EEex-compatible keybinds (public documentation of EEex_Keybinds_*): a keybind is a key sequence pressed in order
-- while modifier keys are held; its callback fires when the sequence is satisfied (fireType DOWN) or when a key is
-- released after that (fireType UP; another key press first cancels it). Built on the key pressed / released
-- listeners. Definitions are kept in EEex_Keybinds_Private_Definitions[id] (mods read and clear it).

EEex_Keybinds_FireType = EEex_Keybinds_FireType or { DOWN = false, UP = true }
EEex_Keybinds_Private_Definitions = EEex_Keybinds_Private_Definitions or {}

local held = {}
local state = {}  -- id -> { progress = n, satisfied = bool }

local function stateOf(id)
	local s = state[id]
	if not s then
		s = { progress = 0, satisfied = false }
		state[id] = s
	end
	return s
end

local function contains(list, key)
	for _, k in ipairs(list or {}) do if k == key then return true end end
	return false
end

local function modifiersHeld(def)
	for _, k in ipairs(def.modifierKeys or {}) do if not held[k] then return false end end
	return true
end

local function call(fn, id)
	if type(fn) ~= 'function' then return end
	local ok, err = pcall(fn, id)
	if not ok then IEX_Log('EEex_Keybinds: ' .. tostring(id) .. ': ' .. tostring(err)) end
end

local function unsatisfy(id, def, s)
	if s.satisfied then
		s.satisfied = false
		call(def.onUnsatisfied, id)
	end
end

local function onPressed(key)
	if held[key] then return end  -- key repeat
	held[key] = true
	for id, def in pairs(EEex_Keybinds_Private_Definitions) do
		local keys = def.keys
		if type(keys) == 'table' and #keys > 0 and not contains(def.modifierKeys, key) then
			local s = stateOf(id)
			if s.satisfied then
				-- a further key press cancels a satisfied keybind
				if not def.allowOtherKeys then
					unsatisfy(id, def, s)
					s.progress = 0
				end
			elseif keys[s.progress + 1] == key then
				s.progress = s.progress + 1
			elseif not def.allowOtherKeys then
				s.progress = keys[1] == key and 1 or 0
			end
			if not s.satisfied and s.progress == #keys and modifiersHeld(def) then
				s.satisfied = true
				call(def.onSatisfied, id)
				if def.fireType == EEex_Keybinds_FireType.DOWN then call(def.callback, id) end
			end
		end
	end
end

local function onReleased(key)
	held[key] = nil
	for id, def in pairs(EEex_Keybinds_Private_Definitions) do
		local s = state[id]
		if s and s.satisfied then
			if def.fireType ~= EEex_Keybinds_FireType.DOWN then call(def.callback, id) end
			unsatisfy(id, def, s)
			s.progress = 0
		elseif s and contains(def.keys, key) then
			s.progress = 0
		end
	end
end

local listening = false
local function listen()
	if listening then return end
	listening = true
	EEex_Key_AddPressedListener(onPressed)
	EEex_Key_AddReleasedListener(onReleased)
end

-- The keybind table of `id`, nil when there is none.
function EEex_Keybinds_Get(id)
	return EEex_Keybinds_Private_Definitions[id]
end

-- Creates or updates keybind `id` with the fields of `args` (keys, modifierKeys, fireType, callback,
-- allowOtherKeys, onSatisfied, onUnsatisfied).
function EEex_Keybinds_Update(id, args)
	local def = EEex_Keybinds_Private_Definitions[id]
	if not def then
		def = { keys = {}, modifierKeys = {}, fireType = EEex_Keybinds_FireType.UP, allowOtherKeys = false,
			onSatisfied = function() end, onUnsatisfied = function() end }
		EEex_Keybinds_Private_Definitions[id] = def
	end
	for k, v in pairs(args or {}) do def[k] = v end
	state[id] = nil
	listen()
end

-- Clears the progress of keybind `id` (it is no longer satisfied).
function EEex_Keybinds_Reset(id)
	local s, def = state[id], EEex_Keybinds_Private_Definitions[id]
	if s and def then unsatisfy(id, def, s) end
	state[id] = nil
end

-- True while keybind `id` is satisfied.
function EEex_Keybinds_IsSatisfied(id)
	local s = state[id]
	return s ~= nil and s.satisfied
end

IEX_AddListener('GameStateDestroyed', function() held = {} state = {} end)

-- --- Casting and portraits from a keybind (public documentation of EEex_Keybinds_Cast / CastTwoStep /
-- SelectPortrait) ---

local BUTTON_SPELL, BUTTON_INNATE = 2, 4  -- CGameSprite::GetQuickButtons kinds (priest + wizard + innate; innate)
local SELECT_SPELL_STATE = 111            -- action bar state of an opcode 214 list
local TWO_STEP_TIMEOUT = 3000             -- ms the second spell of CastTwoStep waits for the list

local function upper(resref)
	if type(resref) ~= 'string' and type(resref) == 'userdata' and resref.get then resref = resref:get() end
	return type(resref) == 'string' and resref:upper() or nil
end

-- Calls ready(sprite, data) with the first usable button of `list` that casts `resref` (frees the list after).
local function readyFromList(sprite, list, resref, ready)
	if not list then return false end
	local done = false
	local ok, err = pcall(IEX_IterateList, list, function(data)
		if done then return end
		local id = data.m_abilityId
		if upper(id.m_res) == resref and data.m_bDisabled == 0 and data.m_count > 0 then
			ready(sprite, data)
			done = true
		end
	end)
	if EEex_Utility_FreeCPtrList then pcall(EEex_Utility_FreeCPtrList, list) end
	if not ok then IEX_Log('EEex_Keybinds: ' .. tostring(err)) end
	return done
end

local function leader()
	local sprite = EEex_Sprite_GetSelected and EEex_Sprite_GetSelected()
	if sprite and EEex_GameObject_IsSprite(sprite) then return sprite end
	return nil
end

-- The leader of the selected creatures readies its memorized spell / innate ability `resref` (the cursor then
-- picks the target, or it is cast at once when it needs none), as its spell button would. False when it has no
-- castable copy.
function EEex_Keybinds_Cast(resref)
	resref = upper(resref)
	local sprite = leader()
	if not resref or not sprite then return false end
	for _, kind in ipairs({ BUTTON_SPELL, BUTTON_INNATE }) do
		local okList, list = pcall(function() return sprite:GetQuickButtons(kind, 0) end)
		if okList and readyFromList(sprite, list, resref, function(s, data) s:ReadySpell(data, 0) end) then
			return true
		end
	end
	return false
end

-- Pending second spell of EEex_Keybinds_CastTwoStep: { id, resref, deadline }.
local twoStep = nil

-- Casts `firstResref` (a spell that opens an opcode 214 list), then picks `secondResref` from that list as soon as
-- it opens. False when the first spell could not be readied.
function EEex_Keybinds_CastTwoStep(firstResref, secondResref)
	local sprite = leader()
	local second = upper(secondResref)
	if not sprite or not second then return false end
	twoStep = { id = sprite.m_id, resref = second, deadline = Infinity_GetClockTicks() + TWO_STEP_TIMEOUT }
	if not EEex_Keybinds_Cast(firstResref) then
		twoStep = nil
		return false
	end
	return true
end

IEX_AddListener('ActionbarState', function(config, barState)
	local pending = twoStep
	if not pending or barState ~= SELECT_SPELL_STATE then return end
	twoStep = nil
	if Infinity_GetClockTicks() > pending.deadline then return end
	local sprite = EEex_GameObject_Get(pending.id)
	if not sprite or not EEex_GameObject_IsSprite(sprite) then return end
	local okList, list = pcall(function() return sprite:GetInternalButtonList() end)
	if not okList or not list then return end
	-- a new copy of the shown list (the caller frees it); ReadyOffInternalList takes the record by value
	local done = false
	pcall(IEX_IterateList, list, function(data)
		if not done and upper(data.m_abilityId.m_res) == pending.resref then
			done = true
			sprite:ReadyOffInternalList(data, 0)
		end
	end)
	if EEex_Utility_FreeCPtrList then pcall(EEex_Utility_FreeCPtrList, list) end
end)

-- Selects the creature in portrait slot `portraitIndex` (0-based), as a click on its portrait would; the other
-- selected creatures stay selected when dontUnselect is true (Shift held on the portrait).
function EEex_Keybinds_SelectPortrait(portraitIndex, dontUnselect)
	local id = EEex_Sprite_GetInPortraitID and EEex_Sprite_GetInPortraitID(portraitIndex) or -1
	if id == nil or id == -1 then return end
	local game = EEex_EngineGlobal_CBaldurChitin.m_pObjectGame
	if not game then return end
	if not dontUnselect then game:UnselectAll() end
	game:SelectCharacter(id, true)
	if game.SelectToolbar then pcall(function() game:SelectToolbar() end) end
end
