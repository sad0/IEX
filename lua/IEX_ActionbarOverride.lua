-- Opcodes 404 (override button type) and 405 (override button index) on the action bar (docs/OP404_405.md).
--
-- While the selected creature has such an effect (timed or equipped list):
--   404: every button of kind parameter 1 becomes kind parameter 2.
--   405: button parameter 1 (0-11) becomes kind parameter 2, on the bar whose button configuration is `special`
--        (IEX_ActionbarConfig: state 1-18 -> config 0-17, monk 18, shaman 19, controlled 29...); special -1: any
--        class bar (states 1-18, 20, 21, and an IEX class's bar), never the bar of a charmed or summoned creature.
-- Applied after every state listener (IEX's class bars, the customizable bar, the mods' listeners), in effect list
-- order, on the class and controlled bars only (lists, group bar and sub-states keep their buttons). When the set of
-- effects changes while a bar is shown, the bar is set again (EngineTickDone, only once a 404 / 405 was applied).

local O = IEX_ActionbarOverride or {}
IEX_ActionbarOverride = O

local STATE_CONTROLLED = 112
local NONE = 100

local function isClassState(state, iexClass)
	if state == STATE_CONTROLLED then return iexClass and true or false end
	return (state >= 1 and state <= 18) or state == 20 or state == 21
end

-- special as stored (u32): 0xFFFFFFFF and every negative value mean "any class bar".
local function signed(v)
	v = tonumber(v) or 0
	if v >= 0x80000000 then v = v - 0x100000000 end
	return v
end

-- Pure rule (host test tools/actionbar/test_override.lua). bar[0..11] = kinds (changed in place), effects = list of
-- {op, p1, p2, special}. Returns true when a button changed.
function IEXABO_Apply(bar, state, iexClass, effects)
	local classBar = isClassState(state, iexClass)
	if not classBar and state ~= STATE_CONTROLLED then return false end
	local config = IEX_ActionbarConfig and IEX_ActionbarConfig(state) or -1
	local changed = false
	for _, e in ipairs(effects) do
		if e.op == 404 then
			for i = 0, 11 do
				if bar[i] == e.p1 and e.p1 ~= e.p2 then bar[i] = e.p2 changed = true end
			end
		elseif e.op == 405 and e.p1 >= 0 and e.p1 <= 11 then
			local special = signed(e.special)
			if (special < 0 and classBar) or (special >= 0 and special == config) then
				if bar[e.p1] ~= e.p2 then bar[e.p1] = e.p2 changed = true end
			end
		end
	end
	return changed
end

-- The 404 / 405 effects of a sprite, in list order (timed, then equipped).
function IEXABO_Effects(sprite)
	local found = {}
	if not (sprite and IEX_IterateList) then return found end
	for _, list in ipairs({ sprite.m_timedEffectList, sprite.m_equipedEffectList }) do
		IEX_IterateList(list, function(e)
			local op = e.m_effectId
			if op == 404 or op == 405 then
				found[#found + 1] = { op = op, p1 = e.m_effectAmount, p2 = e.m_dWFlags, special = e.m_special }
			end
		end)
	end
	return found
end

local function signature(effects)
	local t = {}
	for _, e in ipairs(effects) do t[#t + 1] = ('%d:%d:%d:%d'):format(e.op, e.p1, e.p2, signed(e.special)) end
	return table.concat(t, ',')
end

local function isIexClass(sprite)
	if not IEX_Multiclass_SubClasses then return false end
	local ok, cls = pcall(function() return sprite.m_typeAI.m_Class end)
	return ok and IEX_Multiclass_SubClasses(cls) ~= nil
end

local function selectedId()
	local ok, id = pcall(function() return EEex_Sprite_GetSelectedID and EEex_Sprite_GetSelectedID() end)
	return ok and id or nil
end

-- Called with the bar's kinds already final for this state (EEex_Actionbar.lua, after the state listeners; the
-- customizable bar's right click). Writes the overridden kinds into the array. Returns true when one changed.
function IEX_ActionbarApplyOverrides(array, state)
	local sprite = EEex_Sprite_GetSelected and EEex_Sprite_GetSelected()
	local effects = IEXABO_Effects(sprite)
	O.applied = { sig = signature(effects), id = selectedId(), state = state }
	if #effects == 0 then return false end
	local bar = {}
	for i = 0, 11 do bar[i] = array.m_buttonTypes:get(i) end
	if not IEXABO_Apply(bar, state, state == STATE_CONTROLLED and isIexClass(sprite), effects) then return false end
	for i = 0, 11 do array.m_buttonTypes:set(i, bar[i] or NONE) end
	return true
end

-- An effect began or ended while the bar shows: set the same state again (the listeners and the overrides run).
local function onTick()
	if not (IEX_ActionbarOverridesSeen and IEX_ActionbarOverridesSeen()) then return end
	local array = EEex_Actionbar_GetArray and EEex_Actionbar_GetArray()
	if not array then return end
	local state = array.m_nState
	local sprite = EEex_Sprite_GetSelected and EEex_Sprite_GetSelected()
	if not sprite or not (isClassState(state, true)) then return end
	local a = O.applied
	local sig = signature(IEXABO_Effects(sprite))
	if a and a.sig == sig and a.id == selectedId() and a.state == state then return end
	if not a and sig == '' then return end
	O.applied = { sig = sig, id = selectedId(), state = state }
	EEex_Actionbar_SetState(state)
end

if not O.tickAdded and IEX_AddListener then
	O.tickAdded = true
	IEX_AddListener('EngineTickDone', function()
		local ok, err = pcall(onTick)
		if not ok and IEX_Log then IEX_Log('[actionbar override] ' .. tostring(err)) end
	end)
end
