-- IEX classes in the spell lists of Olvyn's ClassSpellTool (issue IEX #12).
--
-- OlvynSpells and every mod that ships a copy of its ClassSpellTool (Morpheus562's Kitpack, Skills and Abilities,
-- Tactics Remix...) add their spells through one shared Lua table, me_addSpellChoice (override/M_MEEXSP.LUA). The
-- spells are hidden from the engine (HIDESPL.2DA), and the code the tool writes into UI.MENU puts them back on the
-- spell screens (learn at creation and level up, memorize priest spells) and allows "Write Magic" on their scrolls
-- only for a creature whose CLASS.IDS value is in the entry's class_include list. Those lists hold the game's
-- classes only (MAGE_ALL = 1, 7, 10, 13, 14, 17, plus 5 and 19 for wizard spells...), so they were hidden from:
--
--   - IEX multiclasses (mage/ranger, mage/monk, fighter/sorcerer, cleric/monk...): their class is an IEX class ID;
--   - IEX free dual classes, while the dual-class spell panel is up: the creature still has its old class there,
--     and the tool knows only the vanilla pairs (fighter / cleric / thief into mage, mage / fighter / thief /
--     ranger into cleric or druid).
--
-- IEX gives each entry a class_include list read through a metatable: the mod's own list, plus every IEX class of
-- this game that has a part in it, plus, on the dual-class spell panel, the creature's current class (and the
-- classes the tool turns it into) when the class picked on the panel has a part in it. Nothing is written to the
-- mods' files and the lists of the game's own classes are unchanged. Off with the multiclass module.

local function log(msg) if IEX_Log then IEX_Log('[ClassSpellTool] ' .. msg) end end

local base = setmetatable({}, { __mode = 'k' })   -- entry -> the mod's own class_include list
local cache = setmetatable({}, { __mode = 'k' })  -- entry -> { gen =, list = } for the IEX classes of this game

local dirty = true  -- the class IDs of this game are to be read again
local gen = 0
local classes = {}  -- { { id =, sub = { parts } } } of this game

local function on()
	return IEX_Features ~= nil and (IEX_Features.multiclass or 0) > 0 and IEX_Multiclass_Classes ~= nil
end

local function refresh()
	dirty = false
	gen = gen + 1
	classes = {}
	local ok, list = pcall(IEX_Multiclass_Classes)
	if not ok or type(list) ~= 'table' then return end
	for _, c in ipairs(list) do
		if c.id and type(c.sub) == 'table' then classes[#classes + 1] = { id = c.id, sub = c.sub } end
	end
end

local function setOf(list)
	local s = {}
	for _, v in ipairs(list) do s[v] = true end
	return s
end

-- Parts of a class: an IEX class's (IEX_Multiclass_SubClasses), a game multiclass's, else the class itself.
local VANILLA = {
	[7] = { 2, 1 }, [8] = { 2, 3 }, [9] = { 2, 4 }, [10] = { 2, 1, 4 }, [13] = { 1, 4 }, [14] = { 3, 1 },
	[15] = { 3, 4 }, [16] = { 2, 11 }, [17] = { 2, 1, 3 }, [18] = { 3, 12 },
}
local function partsOf(cls)
	if VANILLA[cls] then return VANILLA[cls] end
	local ok, s = pcall(function() return IEX_Multiclass_SubClasses and IEX_Multiclass_SubClasses(cls) end)
	if ok and type(s) == 'table' and #s > 0 then return s end
	return { cls }
end

-- The classes the tool's UI.MENU code turns a creature's class into before it reads class_include, for a vanilla
-- dual class in progress (wizard screen: fighter 7, cleric 14, thief 13; priest screen: mage 14, fighter 8 or 16,
-- thief 15, ranger 18).
local TOOL_MAPS = { [1] = { 14 }, [2] = { 7, 8, 16 }, [3] = { 14 }, [4] = { 13, 15 }, [12] = { 18 } }

-- On the dual-class spell panel: the creature's class and the class picked on the panel, else nil.
local function dualInProgress()
	if not (IEX_FreeDual_Choice and Infinity_IsMenuOnStack) then return nil end
	local okStack, onStack = pcall(Infinity_IsMenuOnStack, 'CHARGEN_DUALCLASS')
	if not okStack or not onStack then return nil end
	local okChoice, choice = pcall(IEX_FreeDual_Choice)
	if not okChoice or type(choice) ~= 'number' or choice <= 0 then return nil end
	local ok, cls = pcall(function()
		local sprite = EEex_GameObject_Get(EngineGlobals.g_pBaldurChitin.m_pEngineCreateChar.m_nGameSprite)
		return sprite and sprite.m_typeAI.m_Class
	end)
	if not ok or type(cls) ~= 'number' or cls <= 0 then return nil end
	return cls, choice
end

local function hasPart(parts, set)
	for _, p in ipairs(parts) do if set[p] then return true end end
	return false
end

-- The list the tool reads for `entry`.
local function listFor(entry)
	local own = base[entry]
	if type(own) ~= 'table' or not on() then return own end
	if dirty then refresh() end
	local c = cache[entry]
	if not c or c.gen ~= gen then
		local set = setOf(own)
		local list = {}
		for i, v in ipairs(own) do list[i] = v end
		for _, k in ipairs(classes) do
			if not set[k.id] and hasPart(k.sub, set) then
				list[#list + 1] = k.id
				set[k.id] = true
			end
		end
		c = { gen = gen, list = list, set = set }
		cache[entry] = c
	end
	local cls, choice = dualInProgress()
	if not cls or not hasPart(partsOf(choice), setOf(own)) then return c.list end
	-- a copy: the panel's additions last as long as the panel
	local list, set = {}, {}
	for i, v in ipairs(c.list) do list[i] = v set[v] = true end
	local function add(v) if not set[v] then list[#list + 1] = v set[v] = true end end
	add(cls)
	for _, v in ipairs(TOOL_MAPS[cls] or {}) do add(v) end
	return list
end

local entryMeta = {
	__index = function(t, k)
		if k == 'class_include' then return listFor(t) end
		return nil
	end,
	__newindex = function(t, k, v)
		if k == 'class_include' then
			base[t] = v
			cache[t] = nil
		else
			rawset(t, k, v)
		end
	end,
}

-- Gives every entry of me_addSpellChoice the list above (entries added later get it at the next call).
function IEX_ClassSpellTool_Attach()
	local entries = rawget(_G, 'me_addSpellChoice')
	if type(entries) ~= 'table' then return 0 end
	local n = 0
	for _, entry in ipairs(entries) do
		if type(entry) == 'table' and getmetatable(entry) == nil and type(rawget(entry, 'class_include')) == 'table' then
			base[entry] = rawget(entry, 'class_include')
			rawset(entry, 'class_include', nil)
			setmetatable(entry, entryMeta)
			n = n + 1
		end
	end
	if n > 0 then log(('%d spell entries of me_addSpellChoice take IEX classes'):format(n)) end
	return n
end

-- The class IDs of a game change with the game (IEXMC<id> variables) and when creation gives a class an ID.
function IEX_ClassSpellTool_Changed()
	dirty = true
	IEX_ClassSpellTool_Attach()
end

if IEX_AddListener then
	-- M_*.lua files (M_MEEXSP.LUA) have run by then
	IEX_AddListener('GameStateInitialized', IEX_ClassSpellTool_Attach)
	IEX_AddListener('GameStateDestroyed', IEX_ClassSpellTool_Changed)
end

if IEX_Multiclass_Assign then
	local assign = IEX_Multiclass_Assign
	IEX_Multiclass_Assign = function(...)
		local id = assign(...)
		IEX_ClassSpellTool_Changed()
		return id
	end
end
