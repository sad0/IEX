-- Opcode 214 (Select Spell) "from Lua" mode, parameter 2 = 3. See docs/OP214_LUA.md.
--
-- The effect's resource names a global Lua function fn(effect, sprite) that returns an iterator of button data
-- (usually EEex_Actionbar_GetOp214ButtonDataItr(...), the mod may edit the fields first). The engine side
-- (src/core/op214_lua.cpp) calls IEX_Op214Collect when such an effect is applied; each button goes back to it
-- through IEX_Op214AddButton, and the creature is offered exactly those spells. Example: Artisan's Kitpack "Modal
-- Abilities Menu (EEex)" (spell C0EEex_1 -> M_C0_MOD).

local function text(value)
	if value == nil then return nil end
	if type(value) == 'string' then return value end
	if type(value) ~= 'number' and value.get then return value:get() end
	return tostring(value)
end

local function number(value, fallback)
	value = tonumber(value)
	return value or fallback
end

local function addButton(data)
	local id = data.m_abilityId or {}
	local res = text(id.m_res) or text(data.m_spellResRef)
	if not res or res == '' then return end
	local ability = data.m_spellAbility
	local count = number(data.m_count, 0)
	if count <= 0 then count = 1 end  -- the engine's own lists give every button one use
	IEX_Op214AddButton(res,
		text(data.m_icon) or '',
		number(data.m_name, -1),
		number(id.m_itemType, 1),
		number(id.m_targetType, ability and ability.actionType or 0),
		number(id.m_targetCount, ability and ability.actionCount or 0),
		count,
		data.m_bDisplayCount and true or false,
		data.m_bDisabled and true or false)
end

-- Called by the engine side for every opcode 214 effect with parameter 2 = 3.
function IEX_Op214Collect(effect, sprite)
	local name = text(effect.m_res) or ''
	local fn = _G[name] or _G[name:upper()]
	if type(fn) ~= 'function' then
		IEX_Log('Opcode 214 (Lua): no global function named "' .. name .. '"')
		return
	end
	local itr = fn(effect, sprite)
	if type(itr) == 'table' then
		for _, data in ipairs(itr) do addButton(data) end
		return
	end
	if type(itr) ~= 'function' then return end
	for data in itr do
		if type(data) == 'table' then addButton(data) end
	end
end
