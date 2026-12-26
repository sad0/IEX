-- Host test of lua/IEX_ClassSpellTool.lua (run from the repository root: lua tools/classspelltool/test_classspelltool.lua).
-- me_addSpellChoice entries are shaped like those of Olvyn's ClassSpellTool (M_MEEXSP.LUA); `sees` is the test the
-- tool's UI.MENU code makes (the creature's class in the entry's class_include, read with ipairs).
local fails = 0
local function check(cond, what) if not cond then fails = fails + 1 print('FAIL ' .. what) end end

local listeners = {}
function IEX_AddListener(name, fn) listeners[name] = listeners[name] or {} table.insert(listeners[name], fn) end
local function fire(name) for _, fn in ipairs(listeners[name] or {}) do fn() end end

IEX_Features = { multiclass = 12 }
-- IEX classes of the test game: Mage/Ranger 30, Fighter/Sorcerer 40, Cleric/Monk 50, Druid/Thief (no ID yet)
local rows = {
	{ name = 'MAGE_RANGER', id = 30, sub = { 1, 12 } },
	{ name = 'FIGHTER_SORCERER', id = 40, sub = { 2, 19 } },
	{ name = 'CLERIC_MONK', id = 50, sub = { 3, 20 } },
	{ name = 'DRUID_THIEF', sub = { 11, 4 } },
}
local classesCalls = 0
function IEX_Multiclass_Classes()
	classesCalls = classesCalls + 1
	local out = {}
	for i, r in ipairs(rows) do out[i] = { name = r.name, id = r.id, sub = r.sub } end
	return out
end
function IEX_Multiclass_SubClasses(id)
	for _, r in ipairs(rows) do if r.id == id then return { r.sub[1], r.sub[2], name = r.name } end end
	return nil
end
function IEX_Multiclass_Assign(name)
	for _, r in ipairs(rows) do if r.name == name then r.id = r.id or 60 return r.id end end
	return nil
end

-- dual-class panel stubs
local menuOnStack, dualChoice, editedClass = false, 0, 0
function Infinity_IsMenuOnStack(name) return menuOnStack and name == 'CHARGEN_DUALCLASS' end
function IEX_FreeDual_Choice() return dualChoice end
EngineGlobals = { g_pBaldurChitin = { m_pEngineCreateChar = { m_nGameSprite = 7 } } }
function EEex_GameObject_Get(id) if id == 7 then return { m_typeAI = { m_Class = editedClass } } end end

-- entries: wizard spell (MAGE_ALL + bard + sorcerer), mage-only wizard spell, druid / ranger spell, ranger spell,
-- cleric spell, shaman spell
local WIZ = { resref = 'MEWI151', type = 1, level = 1, class_include = { 1, 7, 10, 13, 14, 17, 5, 19 }, kit_include = {}, kit_exclude = {} }
local MAGE = { resref = 'MEWI901', type = 1, level = 9, class_include = { 1, 7, 10, 13, 14, 17 }, kit_include = {}, kit_exclude = {} }
local DRU = { resref = 'MEPR151', type = 2, level = 1, class_include = { 11, 16, 12, 18, 21 }, kit_include = {}, kit_exclude = {} }
local RAN = { resref = 'MEPR153', type = 2, level = 1, class_include = { 12, 18 }, kit_include = {}, kit_exclude = {} }
local CLE = { resref = 'MEPR155', type = 2, level = 1, class_include = { 3, 8, 14, 15, 17, 18, 6 }, kit_include = {}, kit_exclude = {} }
local SHA = { resref = 'MEPR152', type = 2, level = 1, class_include = { 21 }, kit_include = {}, kit_exclude = {} }
me_addSpellChoice = { WIZ, MAGE, DRU, RAN, CLE, SHA, 'not an entry' }

local function sees(entry, cls)
	for _, v in ipairs(entry.class_include) do if v == cls then return true end end
	return false
end

dofile('lua/IEX_ClassSpellTool.lua')
check(sees(WIZ, 30) == false, 'nothing changes before the M_ files have run (GameStateInitialized)')
fire('GameStateInitialized')
check(getmetatable(WIZ) ~= nil and rawget(WIZ, 'class_include') == nil, 'entries attached')
check(WIZ.resref == 'MEWI151' and WIZ.level == 1, 'other fields unchanged')

-- the game's classes: as before
check(sees(WIZ, 1) and sees(WIZ, 13) and sees(WIZ, 19) and not sees(WIZ, 2), 'game classes, wizard spell')
check(sees(DRU, 11) and not sees(DRU, 3), 'game classes, druid spell')
check(#WIZ.class_include >= 8 and WIZ.class_include[1] == 1 and WIZ.class_include[8] == 19, "the mod's own list comes first, in order")

-- IEX multiclasses
check(sees(WIZ, 30) and sees(MAGE, 30), 'mage/ranger: wizard spells')
check(sees(RAN, 30) and sees(DRU, 30), 'mage/ranger: ranger spells')
check(not sees(CLE, 30) and not sees(SHA, 30), 'mage/ranger: no cleric / shaman spell')
check(sees(WIZ, 40), 'fighter/sorcerer: sorcerer spells')
check(not sees(MAGE, 40), 'fighter/sorcerer: no mage-only spell (the mod leaves sorcerers out of it)')
check(not sees(DRU, 40) and not sees(CLE, 40), 'fighter/sorcerer: no priest spell')
check(sees(CLE, 50) and not sees(WIZ, 50) and not sees(DRU, 50), 'cleric/monk: cleric spells only')
check(not sees(DRU, 60), 'a class with no ID in this game is not added')

-- cached until the class IDs change
local before = classesCalls
for _ = 1, 50 do local _ = WIZ.class_include DRU.class_include = DRU.class_include end
check(classesCalls == before, 'class table read once until something changes')

-- creation gives Druid/Thief an ID: the next read has it
IEX_Multiclass_Assign('DRUID_THIEF')
check(sees(DRU, 60) and not sees(WIZ, 60), 'class given an ID at creation is added')
-- another game: Mage/Ranger moved to ID 31
rows[1].id = 31
check(sees(WIZ, 30), 'IDs kept until the game changes')
fire('GameStateDestroyed')
check(sees(WIZ, 31) and not sees(WIZ, 30), 'IDs of the new game after GameStateDestroyed')
rows[1].id = 30
fire('GameStateDestroyed')

-- a mod that sets its list again at run time
RAN.class_include = { 12 }
check(sees(RAN, 12) and sees(RAN, 30) and not sees(RAN, 18), 'a list set again is used, IEX classes added')

-- an entry added later
local LATE = { resref = 'MEWI152', type = 1, level = 1, class_include = { 1, 5, 19 } }
table.insert(me_addSpellChoice, LATE)
IEX_Multiclass_Assign('MAGE_RANGER')
check(sees(LATE, 30), 'entry added later attached at the next change')

-- free dual class: the dual-class spell panel
editedClass, dualChoice = 12, 1   -- ranger into mage
check(not sees(WIZ, 12), 'dual class: nothing while the dual-class menu is not up')
menuOnStack = true
check(sees(WIZ, 12) and sees(WIZ, 18), 'ranger into mage: wizard spells on the panel (the tool may read 12 or 18)')
check(not sees(DRU, 12 + 100), 'sanity')
check(sees(DRU, 12), 'ranger still sees its own spells')
editedClass, dualChoice = 4, 11   -- thief into druid: the tool reads thief as cleric/thief (15)
check(sees(DRU, 15) and sees(DRU, 4), 'thief into druid: druid spells on the panel')
check(not sees(SHA, 15) and not sees(SHA, 4), 'thief into druid: no shaman spell')
editedClass, dualChoice = 20, 21  -- monk into shaman
check(sees(SHA, 20) and not sees(CLE, 20), 'monk into shaman: shaman spells only')
editedClass, dualChoice = 2, 40   -- fighter into fighter/sorcerer is not a dual; a two-class target uses its parts
check(sees(WIZ, 2) and not sees(MAGE, 2 + 1000), 'two-class target: its parts')
menuOnStack, dualChoice = false, 0
check(not sees(WIZ, 12) and not sees(DRU, 15), 'dual additions end with the panel')

-- multiclass module off: the lists as the mods wrote them
IEX_Features.multiclass = 0
check(not sees(WIZ, 30) and sees(WIZ, 1), 'module off: unchanged lists')
IEX_Features.multiclass = 12

if fails > 0 then
	print(('%d FAIL'):format(fails))
	os.exit(1)
end
print('classspelltool: all checks passed')
