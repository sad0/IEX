-- IEX multiclasses: per-game class IDs (docs/MULTICLASS.md).
--
-- IEXMULTI.2DA has more classes (157) than free class IDs (124). 124 classes have a default ID; the others get an
-- ID when a game first uses them, taken from a class that game does not use. The game keeps each assignment in a
-- GLOBAL variable IEXMC<id> whose string value is the class name; the engine reads them back with the save and
-- IEX applies them before the save's creatures are built (src/core/multiclass.cpp).
--
--   IEX_Multiclass_Assign(name) -> class ID for the class `name` (row label of IEXMULTI.2DA) in this game, giving
--       it one if needed; nil when the class does not exist or every free ID is in use in this game. Call it
--       before giving a creature that class (character creation, scripts).
--   IEX_Multiclass_IdOf(name) -> the class ID `name` has in this game, nil = none yet.
--   IEX_Multiclass_NameOf(id) -> the class name an ID 22+ means in this game, nil = not an IEX class.
--
-- A class used in a game is recorded even when it keeps its default ID, so that no later assignment takes that
-- ID. Mod content should name IEX classes (IEX_Multiclass_IdOf) rather than hard-code the IDs of classes without
-- a default ID.

local PREFIX = 'IEXMC'

local function varName(id) return PREFIX .. tostring(id) end

local function recorded(id)
	local ok, v = pcall(EEex_GameState_GetGlobalString, varName(id))
	return ok and v ~= nil and v ~= '' and v or nil
end

local function classes()
	return IEX_Multiclass_Classes and IEX_Multiclass_Classes() or {}
end

local function find(list, name)
	local key = tostring(name or ''):upper()
	for _, c in ipairs(list) do
		if c.name:upper() == key then return c end
	end
	return nil
end

function IEX_Multiclass_IdOf(name)
	local c = find(classes(), name)
	return c and c.id or nil
end

function IEX_Multiclass_NameOf(id)
	local s = IEX_Multiclass_SubClasses and IEX_Multiclass_SubClasses(id)
	return s and s.name or nil
end

function IEX_Multiclass_Assign(name)
	local list = classes()
	local c = find(list, name)
	if not c then return nil end
	if c.id then
		if not recorded(c.id) then EEex_GameState_SetGlobalString(varName(c.id), c.name) end
		return c.id
	end
	-- An ID no class of this game uses: never recorded, highest default first (the last classes of the table are
	-- the least likely to be in use).
	local free = {}
	for _, other in ipairs(list) do
		if other.id and not recorded(other.id) then free[#free + 1] = other.id end
	end
	table.sort(free, function(a, b) return a > b end)
	local id = free[1]
	if not id then
		IEX_Log('[Multiclass] no free class ID left in this game for ' .. c.name)
		return nil
	end
	if not IEX_Multiclass_SetMapping(id, c.name) then return nil end
	EEex_GameState_SetGlobalString(varName(id), c.name)
	IEX_Log(('[Multiclass] %s gets class ID %d in this game'):format(c.name, id))
	return id
end

-- A new game, a load or a quit to the menu: the next class question reads the new game's variables.
if IEX_Multiclass_ResetMapping then
	IEX_AddListener('GameStateDestroyed', function() IEX_Multiclass_ResetMapping() end)
end
