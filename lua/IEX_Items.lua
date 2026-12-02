-- Item charges and item use (requested by Endarire; docs/ITEM_CHARGES.md).
--
--   IEX_Sprite_UseItemCharge(sprite, slot [, ability]) -> remaining, outcome
--       Uses one charge of the item in equipment slot `slot` (0-38, sprite.m_equipment.m_items index), or one unit of
--       its stack for a stackable item. When nothing is left, the item follows its own rule (ITM ability "charge
--       depletion behaviour", +0x24): 0 item remains, 1 item vanishes, 2 replaced by its used-up item (ITM +0x10),
--       3 item recharges (remains). `ability` (0-2, default 0) picks the charge counter of that ability; stacks
--       always use the first one.
--       remaining: the count left; outcome: 'used' (count > 0 left), 'kept', 'removed' or 'replaced' (count 0).
--       nil, reason when nothing was used: 'no item', 'no charges' (an item without charges), 'empty'.
--   IEX_Sprite_AddUseItemListener(fn)
--       fn(sprite, info, action) runs when a creature starts an item use action (every ACTION.IDS action named
--       UseItem*: UseItem, UseItemPoint, UseItemSlot, UseItemSlotAbility...). info = { resref =, slot =, ability =,
--       actionId =, actionName = }: what the action names (slot / ability nil when the action does not say and the
--       item could not be found). Returning true cancels the use: the action becomes NoAction, nothing is used up.
--       Event name: 'SpriteUseItem' (IEX_AddListener).
--   IEX_Items_Rule(count, depletion) -> newCount, outcome    the pure rule (tools/itemtest checks it)

local DEPLETION = { [0] = 'kept', [1] = 'removed', [2] = 'replaced', [3] = 'kept' }

-- (count, depletion) -> new count, outcome; nil, reason when there is nothing to use.
function IEX_Items_Rule(count, depletion)
	count = tonumber(count) or 0
	if count <= 0 then return nil, 'empty' end
	count = count - 1
	if count > 0 then return count, 'used' end
	return 0, DEPLETION[tonumber(depletion) or 0] or 'kept'
end

local function upper(s) return type(s) == 'string' and string.upper(s) or s end

local function itemResRef(item)
	local ok, res = pcall(function() return item.pRes.resref:get() end)
	return ok and res and res ~= '' and upper(res) or nil
end

local function itemAt(sprite, slot)
	local ok, item = pcall(function() return sprite.m_equipment.m_items:get(slot) end)
	return ok and item or nil
end

local COUNTERS = { [0] = 'm_useCount1', [1] = 'm_useCount2', [2] = 'm_useCount3' }

function IEX_Sprite_UseItemCharge(sprite, slot, ability)
	slot = tonumber(slot)
	ability = tonumber(ability) or 0
	if not sprite or not slot or slot < 0 or slot > 38 then return nil, 'no item' end
	local item = itemAt(sprite, slot)
	local res = item and itemResRef(item)
	if not res then return nil, 'no item' end
	local header = EEex_Resource_Demand(res, 'ITM')
	if not header then return nil, 'no item' end
	local maxStack = tonumber(header.maxStackable) or 0
	if ability < 0 or ability > 2 then ability = 0 end
	local abilityHeader = header:getAbility(ability) or header:getAbility(0)
	local stacked = maxStack > 1
	if stacked then ability = 0 end
	-- an item whose ability has no charges (and is not a stack) has nothing to use up
	if not stacked and (not abilityHeader or (tonumber(abilityHeader.maxUsageCount) or 0) == 0) then
		return nil, 'no charges'
	end
	local field = COUNTERS[ability]
	local remaining, outcome = IEX_Items_Rule(item[field], abilityHeader and abilityHeader.usageFlags or 0)
	if not remaining then return nil, outcome end
	item[field] = remaining
	if outcome == 'removed' then
		EEex_Action_ExecuteResponseStringOnAIBaseInstantly('DestroyItem("' .. res .. '")', sprite)
	elseif outcome == 'replaced' then
		local usedUp = upper(EEex_ReadLString(IEX_Address(header) + 0x10, 8))
		if usedUp and usedUp ~= '' then
			EEex_Action_ExecuteResponseStringOnAIBaseInstantly(
				'TakeItemReplace("' .. usedUp .. '","' .. res .. '",Myself)', sprite)
		else
			EEex_Action_ExecuteResponseStringOnAIBaseInstantly('DestroyItem("' .. res .. '")', sprite)
			outcome = 'removed'
		end
	end
	return remaining, outcome
end

-- --- Item use event ---

-- ACTION.IDS actions named UseItem*: id -> { name =, strings = {fields}, ints = {fields} } (parameters in order:
-- S: -> m_string1, m_string2; I: -> m_specificID, m_specificID2, m_specificID3, as the engine stores them).
local STRING_FIELDS = { 'm_string1', 'm_string2' }
local INT_FIELDS = { 'm_specificID', 'm_specificID2', 'm_specificID3' }

function IEX_Items_ParseUseAction(line)
	local name, params = string.match(line or '', '^%s*(UseItem[%w_]*)%s*%((.*)%)')
	if not name then return nil end
	local spec = { name = name, string = {}, int = {} }
	local s, i = 0, 0
	for param in string.gmatch(params, '[^,]+') do
		local kind, pname = string.match(param, '^%s*(%a):([%w_]+)')
		if kind == 'S' then
			s = s + 1
			if s <= 2 then spec.string[#spec.string + 1] = { field = STRING_FIELDS[s], name = upper(pname) } end
		elseif kind == 'I' then
			i = i + 1
			if i <= 3 then spec.int[#spec.int + 1] = { field = INT_FIELDS[i], name = upper(pname) } end
		end
	end
	return spec
end

local useActions

local function loadUseActions()
	useActions = {}
	local ok, ids = pcall(EEex_Resource_LoadIDS, 'ACTION')
	if ok and ids and ids.entries then
		for _, entry in ipairs(ids.entries) do
			local spec = IEX_Items_ParseUseAction(entry.line)
			if spec and useActions[entry.id] == nil then useActions[entry.id] = spec end
		end
	end
	if next(useActions) == nil then  -- no ACTION.IDS: the vanilla UseItem / UseItemPoint
		useActions[34] = IEX_Items_ParseUseAction('UseItem(S:Object*,O:Target*)')
		useActions[97] = IEX_Items_ParseUseAction('UseItemPoint(S:Object*,P:Target*)')
	end
	return useActions
end

-- What an item use action names: { resref, slot, ability, actionId, actionName }.
function IEX_Items_UseInfo(sprite, action, spec)
	local info = { actionId = action.m_actionID, actionName = spec.name }
	for _, p in ipairs(spec.string) do
		if p.name == 'OBJECT' or p.name == 'ITEM' or not info.resref then
			local ok, v = pcall(function() return action[p.field]:get() end)
			if ok and v and v ~= '' then info.resref = upper(v) end
		end
	end
	for _, p in ipairs(spec.int) do
		local v = tonumber(action[p.field])
		if p.name == 'SLOT' then info.slot = v elseif p.name == 'ABILITY' then info.ability = v end
	end
	if info.slot and not info.resref then
		local item = itemAt(sprite, info.slot)
		info.resref = item and itemResRef(item)
	elseif info.resref and not info.slot then
		for slot = 0, 38 do
			local item = itemAt(sprite, slot)
			if item and itemResRef(item) == info.resref then info.slot = slot break end
		end
	end
	return info
end

function IEX_Sprite_AddUseItemListener(fn)
	if type(fn) ~= 'function' then error('IEX_Sprite_AddUseItemListener: function expected', 2) end
	IEX_AddListener('SpriteUseItem', fn)
end

IEX_AddListener('SpriteStartedAction', function(sprite, action)
	local list = IEX_Listeners and IEX_Listeners.SpriteUseItem
	if not list or #list == 0 then return end
	local spec = (useActions or loadUseActions())[action.m_actionID]
	if not spec then return end
	if IEX_Dispatch('SpriteUseItem', sprite, IEX_Items_UseInfo(sprite, action, spec), action) then
		action.m_actionID = 0  -- NoAction: the use is cancelled
	end
end)

-- Mods (re)define ACTION.IDS between games: read it again for each game session.
IEX_AddListener('GameStateDestroyed', function() useActions = nil end)
