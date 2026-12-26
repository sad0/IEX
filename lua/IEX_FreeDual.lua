-- Free Dual Class, step 2 (docs/FREE_DUAL_STEP2.md): with the option on (Baldur.lua [IEX] 'Free Dual Class' = 1,
-- off by default), a human may dual-class into a class the engine cannot pair with the old one. The creature takes
-- the IEX class made of both classes (IEXMULTI.2DA) and keeps the old class in LOCALS IEXDUAL; the engine's own
-- dual-class rules then apply (src/core/free_dual.cpp answers GetActiveInactiveClasses with (new, old)).
--
-- Milestone (a): the six classes the engine dual-classes from may go to paladin or monk.
-- Milestone (c): bard, sorcerer and shaman targets, with their level 1 spell panel (src/core/free_dual.cpp HookDone).
-- Milestone (b): a kit for the new class (button "Kit" on the dual-class step, menu IEXFD in ui/IEXFD.menu), kept in
-- LOCALS IEXMCKIT2 (src/core/multiclass_kits.cpp gives each part of an IEX class the kit whose KITLIST CLASS it is);
-- the CRE kit stays the old class's.
--
-- Called by src/core/free_dual.cpp:
--   IEX_FreeDual_Targets(spriteId)          after UpdateChooseDualClassPanel: appends the free targets to chargen.class
--   IEX_FreeDual_HasTarget(portrait)        when IsDualClassButtonClickable says no: true if a free target exists
--   IEX_FreeDual_ClassFor(a, b)             GetDualClass for a pair the engine does not know: the IEX class ID, 0
--   IEX_FreeDual_Prepare(spriteId, old, new) before MakeDualClass: assigns the IEX class ID, writes IEXDUAL and the
--                                           new class's kit (IEXMCKIT2); returns the class ID, 0 to leave the
--                                           engine alone
-- IEX_FreeDual_Choice() (C) gives the class picked on the dual-class panel.

-- CLASS.IDS base classes and their class table rows (CLASTEXT, ALIGNMNT, ABDCDSRQ / ABDCSCRQ, KITTABLE).
local BASE = { { id = 2, row = 'FIGHTER' }, { id = 6, row = 'PALADIN' }, { id = 12, row = 'RANGER' },
	{ id = 3, row = 'CLERIC' }, { id = 11, row = 'DRUID' }, { id = 21, row = 'SHAMAN' }, { id = 1, row = 'MAGE' },
	{ id = 19, row = 'SORCERER' }, { id = 20, row = 'MONK' }, { id = 4, row = 'THIEF' }, { id = 5, row = 'BARD' } }
local ROW = {}
for _, b in ipairs(BASE) do ROW[b.id] = b.row end
-- Every base class may dual-class into any other base class that has an IEX class with it (IEXMULTI.2DA). The engine
-- lists the pairs of its own multiclasses itself (DUALCLAS.2DA, MakeDualClass): fighter -> cleric / mage / thief /
-- druid, ranger -> cleric... (no IEX class: pairRow is nil, the engine keeps them). IEX adds the rest: the five
-- classes the engine never offers (paladin, monk, bard, sorcerer, shaman; milestones a-c), those five as the old
-- class (milestone d, DUALCLAS has only zeros on their rows), and the pairs of the six engine classes that have no
-- game multiclass (ranger -> mage / thief / druid, druid -> mage / thief, mage -> druid / ranger...; IEX issue #12
-- follow-up: until 0.6.12 a ranger got only the five).
local SOURCES = ROW

-- Targets IEX may offer class `old`: { {id, row}, ... }.
local function targetsFor(old)
	local out = {}
	for _, b in ipairs(BASE) do if b.id ~= old then out[#out + 1] = b end end
	return out
end
local function isTarget(old, new)
	for _, t in ipairs(targetsFor(old)) do if t.id == new then return t end end
	return nil
end
-- Milestone (c): a new bard, sorcerer or shaman learns its spells on the engine's mage spell panel, which first
-- removes every known wizard spell (RemoveAllSpellsMage): IEX keeps them aside and
-- gives them back (IEX_FreeDual_SaveBook / RestoreBook). Mage <-> bard is allowed (maintainer decision, 2026-12-05) although both
-- share one wizard book: the new class may memorize the inactive one's known spells in its own slots. A mage cannot
-- become a sorcerer (no IEX class).
local NOT_FROM = {}  -- maintainer decision (2026-12-05): mage <-> bard allowed, one wizard book shared (book kept, HookDone)
local HUMAN = 1

-- CRuleTables::GetAlignmentString (the 2.7.3 binaries): ALIGNMNT.2DA column names.
local ALIGNMENTS = { [0x11] = 'L_G', [0x12] = 'L_N', [0x13] = 'L_E', [0x21] = 'N_G', [0x22] = 'N_N',
	[0x23] = 'N_E', [0x31] = 'C_G', [0x32] = 'C_N', [0x33] = 'C_E' }

local ABILITIES = { { 'MIN_STR', 'm_STRBase' }, { 'MIN_DEX', 'm_DEXBase' }, { 'MIN_CON', 'm_CONBase' },
	{ 'MIN_INT', 'm_INTBase' }, { 'MIN_WIS', 'm_WISBase' }, { 'MIN_CHR', 'm_CHRBase' } }

local FD = IEX_FreeDual or {}
IEX_FreeDual = FD
FD.kit = FD.kit or {}  -- [new class] = KITLIST row picked on the dual-class step (0 = none)

local KIT_TEXT = { button = 'Kit', title = 'Kit: %s', none = 'No kit' }

local function raceFree() return IEX_FreeRules_Races ~= nil and IEX_FreeRules_Races() end
-- The race's column in KITTABLE / CLSRCREQ (HUMAN when the race has none).
local function raceName(f)
	return (IEX_FreeKits_RaceName and IEX_FreeKits_RaceName(f.race)) or 'HUMAN'
end

local function log(msg) if IEX_Log then IEX_Log('[FreeDual] ' .. msg) end end

local function load2DA(name)
	local ok, t = pcall(EEex_Resource_Load2DA, name)
	return ok and t or nil
end

function IEX_FreeDual_On()
	return IEX_Multiclass_GetOption ~= nil and (IEX_Multiclass_GetOption('dual') == 1 or IEX_Multiclass_GetOption('dualext') == 1)
end
local function baseOn() return IEX_Multiclass_GetOption ~= nil and IEX_Multiclass_GetOption('dual') == 1 end
local function extOn() return IEX_Multiclass_GetOption ~= nil and IEX_Multiclass_GetOption('dualext') == 1 end

-- Extended dual-class (docs/FREE_DUAL_EXT.md, option 'Extended Dual Class', off by default): a creature with two
-- classes (vanilla or IEX multiclass, vanilla or IEX dual-class) dual-classes into a third base class. Its two classes
-- become old classes (LOCALS IEXDUAL, IEXDUAL2), each keeping its level and coming back once the new class passes it.
-- Three classes at most: a creature has three level slots (CRE m_level1..3).
-- Parts of the vanilla two-class multiclasses (CLASS.IDS 7-18) in level slot order (the order of the class name).
local VANILLA_PARTS = { [7] = { 2, 1 }, [8] = { 2, 3 }, [9] = { 2, 4 }, [13] = { 1, 4 }, [14] = { 3, 1 },
	[15] = { 3, 4 }, [16] = { 2, 11 }, [18] = { 3, 12 } }
-- The two classes of `cls` in level slot order, nil for anything else (single, three classes).
local function partsOf(cls)
	if VANILLA_PARTS[cls] then return VANILLA_PARTS[cls] end
	local s = IEX_Multiclass_SubClasses and IEX_Multiclass_SubClasses(cls)
	if s and #s == 2 then return { s[1], s[2] } end
	return nil
end
IEX_FreeDual_PartsOf = partsOf
local VANILLA_NAMES = { [7] = 'FIGHTER_MAGE', [8] = 'FIGHTER_CLERIC', [9] = 'FIGHTER_THIEF', [13] = 'MAGE_THIEF',
	[14] = 'CLERIC_MAGE', [15] = 'CLERIC_THIEF', [16] = 'FIGHTER_DRUID', [18] = 'CLERIC_RANGER' }
-- The two-class class made of a and b: {id, name} (vanilla multiclass or IEX class), nil when none.
local function twoClass(a, b)
	for id, p in pairs(VANILLA_PARTS) do
		if (p[1] == a and p[2] == b) or (p[1] == b and p[2] == a) then return { id = id, name = VANILLA_NAMES[id] } end
	end
	local c = IEX_Multiclass_Classes and (function()
		for _, row in ipairs(IEX_Multiclass_Classes()) do
			local s = row.sub
			if #s == 2 and ((s[1] == a and s[2] == b) or (s[1] == b and s[2] == a)) then return row end
		end
	end)()
	if c and c.id then return { id = c.id, name = c.name } end
	return nil
end

-- The IEXMULTI.2DA row made of exactly classes a and b: {name, id (nil = none in this game yet)}.
local function pairRow(a, b)
	if not IEX_Multiclass_Classes or a == b then return nil end
	for _, c in ipairs(IEX_Multiclass_Classes()) do
		local s = c.sub
		if #s == 2 and ((s[1] == a and s[2] == b) or (s[1] == b and s[2] == a)) then return c end
	end
	return nil
end

-- The IEX class made of exactly the classes of `set` (3 classes), nil when none (the vanilla three-class multiclasses,
-- FIGHTER_MAGE_THIEF and FIGHTER_MAGE_CLERIC, are not IEX classes and cannot hold a dual-class state).
local function tripleRow(a, b, c)
	if not IEX_Multiclass_Classes then return nil end
	for _, row in ipairs(IEX_Multiclass_Classes()) do
		local s = row.sub
		if #s == 3 then
			local has = {}
			for _, x in ipairs(s) do has[x] = true end
			if has[a] and has[b] and has[c] then return row end
		end
	end
	return nil
end

-- Fields of the creature the rules read; nil when they cannot be read.
local function facts(sprite)
	local ok, f = pcall(function()
		local t, b = sprite.m_startTypeAI, sprite.m_baseStats
		local r = { class = t.m_Class, race = t.m_Race, alignment = t.m_Alignment, level = b.m_level1,
			levels = { b.m_level1, b.m_level2, b.m_level3 } }
		for _, a in ipairs(ABILITIES) do r[a[2]] = b[a[2]] end
		return r
	end)
	return ok and f or nil
end

local function meets(tableName, row, f)
	local t = load2DA(tableName)
	if not t then return true end
	for _, a in ipairs(ABILITIES) do
		local min = tonumber(t:getAtLabels(a[1], row))
		if min and (f[a[2]] or 0) < min then return false end
	end
	return true
end

-- The free targets of the creature: { {id, row, name, desc}, ... } (classes the engine does not list itself).
function IEX_FreeDual_List(sprite)
	local out = {}
	if not IEX_FreeDual_On() or not sprite then return out end
	local f = facts(sprite)
	-- Humans only, as the engine (CLSRCREQ row DUALCLASS), unless Free Races (lua/IEX_FreeRules.lua) frees every race.
	if not f or (f.race ~= HUMAN and not raceFree()) then return out end
	local parts = extOn() and partsOf(f.class)
	if not parts and not ((baseOn() or extOn()) and SOURCES[f.class]) then return out end
	local align, clastext = ALIGNMENTS[f.alignment], load2DA('CLASTEXT')
	local alignTable = load2DA('ALIGNMNT')
	local targets = parts and BASE or targetsFor(f.class)
	-- extended, a single class: two new classes at once (dual-class into a multiclass), listed after the single ones
	local pairTargets = not parts and extOn() and SOURCES[f.class]
	if not parts and not baseOn() then targets = {} end
	for _, target in ipairs(targets) do
		local ok
		if parts then
			ok = target.id ~= parts[1] and target.id ~= parts[2] and tripleRow(parts[1], parts[2], target.id) ~= nil
		else
			ok = pairRow(f.class, target.id) ~= nil and not (NOT_FROM[target.id] or {})[f.class]
		end
		if ok and align and alignTable then
			ok = tonumber(alignTable:getAtLabels(align, target.row)) ~= 0
		end
		ok = ok and meets('ABDCDSRQ', target.row, f)
		if ok then
			out[#out + 1] = { id = target.id, row = target.row,
				name = clastext and tonumber(clastext:getAtLabels('MIXED', target.row)) or -1,
				desc = clastext and tonumber(clastext:getAtLabels('DESCSTR', target.row)) or -1 }
		end
	end
	if pairTargets then
		for i, a in ipairs(BASE) do
			for j = i + 1, #BASE do
				local b = BASE[j]
				local two = a.id ~= f.class and b.id ~= f.class and tripleRow(f.class, a.id, b.id) and twoClass(a.id, b.id)
				local ok = two ~= nil and two ~= false
				for _, t in ipairs(ok and { a, b } or {}) do
					if align and alignTable then ok = ok and tonumber(alignTable:getAtLabels(align, t.row)) ~= 0 end
					ok = ok and meets('ABDCDSRQ', t.row, f)
				end
				if ok then
					out[#out + 1] = { id = two.id, row = two.name, pair = { a.id, b.id },
						name = clastext and tonumber(clastext:getAtLabels('MIXED', two.name)) or -1,
						desc = clastext and tonumber(clastext:getAtLabels('DESCSTR', two.name)) or -1 }
				end
			end
		end
	end
	return out
end

function IEX_FreeDual_Targets(spriteId)
	FD.kit, FD.sprite = {}, spriteId  -- the dual-class panel opens: no kit picked yet
	if type(chargen) ~= 'table' or type(chargen.class) ~= 'table' then return 0 end
	local sprite = EEex_GameObject_Get and EEex_GameObject_Get(spriteId)
	local listed = {}
	for _, e in ipairs(chargen.class) do listed[e.id] = true end
	for _, t in ipairs(IEX_FreeDual_List(sprite)) do
		if not listed[t.id] then
			chargen.class[#chargen.class + 1] = { id = t.id, name = t.name, desc = t.desc }
			listed[t.id] = true
		end
	end
	return #chargen.class
end

-- The engine's own conditions on the source (CScreenCharacter::IsDualClassButtonClickable, the 2.7.3 binaries)
-- level 2+, the ABDCSCRQ.2DA minimums of the current class; then a free target.
function IEX_FreeDual_HasTarget(portrait)
	if not IEX_FreeDual_On() then return false end
	local sprite = EEex_Sprite_GetInPortrait and EEex_Sprite_GetInPortrait(portrait)
	local f = sprite and facts(sprite)
	if not f then return false end
	local parts = extOn() and partsOf(f.class)
	if parts then
		-- each old class: level 2+ and its ABDCSCRQ minimums, as the engine asks of a single class
		for i, c in ipairs(parts) do
			if (f.levels[i] or 0) < 2 or not meets('ABDCSCRQ', ROW[c], f) then return false end
		end
		return #IEX_FreeDual_List(sprite) > 0
	end
	if not (baseOn() or extOn()) or not SOURCES[f.class] or (f.level or 0) < 2 then return false end
	if not meets('ABDCSCRQ', SOURCES[f.class], f) then return false end
	return #IEX_FreeDual_List(sprite) > 0
end

-- Kits of the new class `cls` (a target IEX offers the creature) for the creature: the human K_ file of the class (with Free Kits, the
-- union of every race's, lua/IEX_FreeKits.lua), kept when CLSRCREQ allows a human, ALIGNMNT the creature's
-- alignment and the creature meets the kit's ABDCDSRQ minimums (CRuleTables::GetDualClassMinAbilitiesDst reads the
-- row of the kit's name, the 2.7.3 binaries). { {row, name, desc}, ... }, without "no kit".
function IEX_FreeDual_Kits(sprite, cls)
	local out = {}
	local target
	local f = sprite and facts(sprite)
	if f and ROW[cls] and isTarget(f.class, cls) then target = { id = cls, row = ROW[cls] } end
	local kitTable, kitList = load2DA('KITTABLE'), load2DA('KITLIST')
	if not target or not f or not kitTable or not kitList then return out end
	local rows = {}
	if IEX_FreeKits_On and IEX_FreeKits_On() and IEX_FreeKits_Rows then
		rows = IEX_FreeKits_Rows(target.row, raceName(f))
	else
		local file = kitTable:getAtLabels(raceName(f), target.row)
		local k = file and file ~= '' and file ~= kitTable:getDefault() and load2DA(file)
		if k then
			local _, n = k:getDimensions()
			for y = 0, n - 1 do rows[#rows + 1] = tonumber(k:getAtPoint(0, y)) end
		end
	end
	local req, alignTable = load2DA('CLSRCREQ'), load2DA('ALIGNMNT')
	local align = ALIGNMENTS[f.alignment]
	for _, row in ipairs(rows) do
		local name = row and row > 0 and kitList:getAtPoint(0, row)
		local ok = name and name ~= ''
		-- KITLIST column 7 CLASS (ruletables.h:504-509): the kit must be the new class's
		ok = ok and tonumber(kitList:getAtPoint(7, row)) == cls
		ok = ok and (not req or tonumber(req:getAtLabels(raceName(f), name)) ~= 0)
		ok = ok and (not align or not alignTable or tonumber(alignTable:getAtLabels(align, name)) ~= 0)
		ok = ok and meets('ABDCDSRQ', name, f)
		if ok then
			out[#out + 1] = { row = row, name = tonumber(kitList:getAtPoint(1, row)) or -1,
				desc = tonumber(kitList:getAtPoint(3, row)) or -1 }
		end
	end
	return out
end

-- Spells a new bard, sorcerer or shaman learns at level 1 on the dual-class spell panel, 0 = no panel: the cells of
-- CScreenCreateChar's GetBardExtraSpells (MXSPLBRD + 1, the 2.7.3 binaries a bard with no
-- level 1 slot learns none, as startChooseSpells skips it), GetSorcExtraSpells (SPLSRCKN) and GetShamanExtraSpells
-- (SPLSHMKN), spell level 1 at caster level 1.
function IEX_FreeDual_SpellCount(cls)
	local function cell(name)
		local t = load2DA(name)
		return t and tonumber(t:getAtPoint(0, 0)) or 0
	end
	if cls == 5 then
		local slots = cell('MXSPLBRD')
		return slots > 0 and slots + 1 or 0
	elseif cls == 19 then
		return cell('SPLSRCKN')
	elseif cls == 21 then
		return cell('SPLSHMKN')
	end
	return 0
end

-- Known wizard spells of the creature kept aside before the dual-class spell panel empties the book; 1 when some
-- were kept.
function IEX_FreeDual_SaveBook(spriteId)
	FD.book = nil
	local sprite = EEex_GameObject_Get and EEex_GameObject_Get(spriteId)
	if not sprite or not EEex_Sprite_GetKnownMageSpellsIterator then return 0 end
	local book = {}
	local ok = pcall(function()
		for level, _, resref in EEex_Sprite_GetKnownMageSpellsIterator(sprite, 1, 9) do
			book[#book + 1] = { level = level, resref = resref }
		end
	end)
	if not ok or #book == 0 then return 0 end
	FD.book = { sprite = spriteId, spells = book }
	return 1
end

-- Gives the kept spells back (those the panel did not leave known); returns how many were added.
function IEX_FreeDual_RestoreBook(spriteId)
	local book = FD.book
	FD.book = nil
	if not book or book.sprite ~= spriteId or not IEX_FreeDual_AddKnownMage then return 0 end
	local sprite = EEex_GameObject_Get and EEex_GameObject_Get(spriteId)
	local known = {}
	pcall(function()
		for level, _, resref in EEex_Sprite_GetKnownMageSpellsIterator(sprite, 1, 9) do
			known[level .. ':' .. tostring(resref):upper()] = true
		end
	end)
	local n = 0
	for _, sp in ipairs(book.spells) do
		if not known[sp.level .. ':' .. tostring(sp.resref):upper()] and IEX_FreeDual_AddKnownMage(spriteId, sp.resref, sp.level) then
			n = n + 1
		end
	end
	log(('wizard book given back: %d of %d spells'):format(n, #book.spells))
	return n
end

function IEX_FreeDual_ClassFor(a, b)
	local parts = extOn() and partsOf(a)
	local into = extOn() and not parts and SOURCES[a] and partsOf(b)  -- a single class into a two-class class
	local c = parts and tripleRow(parts[1], parts[2], b) or into and tripleRow(a, into[1], into[2]) or pairRow(a, b)
	return c and c.id or 0
end

-- Extended: `old` is a two-class creature's class; returns the three-class IEX class ID, 0 to leave the engine alone.
local function prepareExt(spriteId, old, new, parts)
	if new == parts[1] or new == parts[2] then return 0 end
	local c = tripleRow(parts[1], parts[2], new)
	local sprite = c and EEex_GameObject_Get and EEex_GameObject_Get(spriteId)
	if not sprite then return 0 end
	EEex_Sprite_SetLocalInt(sprite, 'IEXDUAL', parts[1])
	if EEex_Sprite_GetLocalInt(sprite, 'IEXDUAL') ~= parts[1] then
		log('the creature has no LOCALS: dual class to ' .. tostring(new) .. ' not made')
		return 0
	end
	local id = IEX_Multiclass_Assign(c.name)
	if not id then
		EEex_Sprite_SetLocalInt(sprite, 'IEXDUAL', 0)
		return 0
	end
	EEex_Sprite_SetLocalInt(sprite, 'IEXDUAL2', parts[2])
	-- the new class's kit goes in the first free kit slot (the CRE kit and IEXMCKIT2 may hold the old classes' kits)
	local kit = 0
	for _, k in ipairs(IEX_FreeDual_Kits(sprite, new)) do
		if k.row == (FD.kit[new] or 0) then kit = k.row end
	end
	local slot = EEex_Sprite_GetLocalInt(sprite, 'IEXMCKIT2') == 0 and 'IEXMCKIT2' or 'IEXMCKIT3'
	EEex_Sprite_SetLocalInt(sprite, slot, kit)
	FD.kit = {}
	log(('%d (%d + %d) -> %d: class %s (%d), kit row %d in %s'):format(old, parts[1], parts[2], new, c.name, id, kit, slot))
	return id
end

-- Extended: a single class `old` into the two-class class `new`.
local function prepareInto(spriteId, old, new, into)
	if into[1] == old or into[2] == old then return 0 end
	local c = tripleRow(old, into[1], into[2])
	local sprite = c and EEex_GameObject_Get and EEex_GameObject_Get(spriteId)
	if not sprite then return 0 end
	EEex_Sprite_SetLocalInt(sprite, 'IEXDUAL', old)
	if EEex_Sprite_GetLocalInt(sprite, 'IEXDUAL') ~= old then
		log('the creature has no LOCALS: dual class to ' .. tostring(new) .. ' not made')
		return 0
	end
	local id = IEX_Multiclass_Assign(c.name)
	if not id then
		EEex_Sprite_SetLocalInt(sprite, 'IEXDUAL', 0)
		return 0
	end
	-- no kit for the new classes (the Kit button lists the kits of one class); the old class keeps the CRE kit
	EEex_Sprite_SetLocalInt(sprite, 'IEXDUAL2', 0)
	EEex_Sprite_SetLocalInt(sprite, 'IEXMCKIT2', 0)
	EEex_Sprite_SetLocalInt(sprite, 'IEXMCKIT3', 0)
	FD.kit = {}
	log(('%d -> %d (%d + %d): class %s (%d)'):format(old, new, into[1], into[2], c.name, id))
	return id
end

function IEX_FreeDual_Prepare(spriteId, old, new)
	local parts = IEX_FreeDual_On() and extOn() and partsOf(old)
	if parts then return prepareExt(spriteId, old, new, parts) end
	local into = IEX_FreeDual_On() and extOn() and SOURCES[old] and partsOf(new)
	if into then return prepareInto(spriteId, old, new, into) end
	if not IEX_FreeDual_On() or not baseOn() or not SOURCES[old] then return 0 end
	local free = isTarget(old, new) ~= nil
	local c = free and not (NOT_FROM[new] or {})[old] and pairRow(old, new)
	local sprite = c and EEex_GameObject_Get and EEex_GameObject_Get(spriteId)
	if not sprite then return 0 end
	EEex_Sprite_SetLocalInt(sprite, 'IEXDUAL', old)
	if EEex_Sprite_GetLocalInt(sprite, 'IEXDUAL') ~= old then
		log('the creature has no LOCALS: dual class to ' .. tostring(new) .. ' not made')
		return 0
	end
	local id = IEX_Multiclass_Assign(c.name)
	if not id then
		EEex_Sprite_SetLocalInt(sprite, 'IEXDUAL', 0)
		return 0
	end
	EEex_Sprite_SetLocalInt(sprite, 'IEXDUAL2', 0)
	-- the kit picked for the new class, when it is still one of its kits for this creature
	local kit = 0
	for _, k in ipairs(IEX_FreeDual_Kits(sprite, new)) do
		if k.row == (FD.kit[new] or 0) then kit = k.row end
	end
	EEex_Sprite_SetLocalInt(sprite, 'IEXMCKIT2', kit)
	FD.kit = {}
	log(('%d -> %d: class %s (%d), kit row %d'):format(old, new, c.name, id, kit))
	return id
end

-- --- the "Kit" button of the dual-class step and its menu (ui/IEXFD.menu) ---

local function strref(n)
	n = tonumber(n)
	if not n or n < 0 then return '' end
	local ok, v = pcall(Infinity_FetchString, n)
	return ok and v or ''
end

local function dualStep()
	local ok, step = pcall(function() return createCharScreen:GetCurrentStep() end)
	return ok and const ~= nil and step == const.STEP_DUALCLASS_CLASS
end

local function editedSprite()
	return EEex_GameObject_Get and EEex_GameObject_Get(FD.sprite)
end

local function choice()
	local c = IEX_FreeDual_Choice and IEX_FreeDual_Choice() or 0
	local f = editedSprite and editedSprite() and facts(editedSprite())
	if ROW[c] and f and isTarget(f.class, c) then return { id = c, row = ROW[c] } end
	return nil
end


function IEXFD_ButtonShown() return IEX_FreeDual_On() and dualStep() end

function IEXFD_ButtonText()
	local t = choice()
	local row = t and FD.kit[t.id] or 0
	if row > 0 then
		local kitList = load2DA('KITLIST')
		local name = kitList and strref(kitList:getAtPoint(1, row)) or ''
		if name ~= '' then return name end
	end
	return KIT_TEXT.button
end

function IEXFD_ButtonClickable()
	local t = choice()
	return t ~= nil and #IEX_FreeDual_Kits(editedSprite(), t.id) > 0
end

function IEXFD_Open()
	if not Infinity_IsMenuOnStack('IEXFD') then Infinity_PushMenu('IEXFD') end
end

function IEXFD_Close()
	if Infinity_IsMenuOnStack('IEXFD') then Infinity_PopMenu('IEXFD') end
end

function IEXFD_OnOpen()
	local t = choice()
	local clastext = load2DA('CLASTEXT')
	iexfdKits = {}
	if t then
		iexfdKits[1] = { row = 0, name = KIT_TEXT.none,
			desc = clastext and tonumber(clastext:getAtLabels('DESCSTR', t.row)) or -1 }
		for _, k in ipairs(IEX_FreeDual_Kits(editedSprite(), t.id)) do iexfdKits[#iexfdKits + 1] = k end
	end
	FD.help = ''
	iexfdKitRow = nil
end

function IEXFD_Title()
	local t = choice()
	local clastext = load2DA('CLASTEXT')
	local name = t and clastext and strref(clastext:getAtLabels('MIXED', t.row)) or ''
	return KIT_TEXT.title:format(name)
end

function IEXFD_KitText(row)
	local k = iexfdKits and iexfdKits[row]
	local t = choice()
	if not k or not t then return '' end
	local mark = (FD.kit[t.id] or 0) == k.row and '> ' or '   '
	return mark .. (type(k.name) == 'string' and k.name or strref(k.name))
end

function IEXFD_KitClick()
	local k = iexfdKits and iexfdKits[iexfdKitRow]
	local t = choice()
	if not k or not t then return end
	FD.kit[t.id] = k.row
	FD.help = strref(k.desc)
end

function IEXFD_Help() return FD.help or '' end

local function inject()
	if not (IEX_MenuLoadFile and IEX_MenuLoadFile('IEXFD')) then log('IEXFD.MENU not found: no kit for the new class') return end
	if not EEex_Menu_Find('CHARGEN_CLASS') then return end
	local ok, err = pcall(EEex_Menu_InjectTemplateInstance, 'CHARGEN_CLASS', 'IEXFD_TEMPLATE_Button', 0,
		660, 718, 206, 44)
	if not ok then log('CHARGEN_CLASS kit button: ' .. tostring(err)) end
end

if not FD.listenersAdded and EEex_Menu_AddMainFileLoadedListener then
	FD.listenersAdded = true
	EEex_Menu_AddMainFileLoadedListener(inject)
	if EEex_Menu_AddAfterMainFileReloadedListener then EEex_Menu_AddAfterMainFileReloadedListener(inject) end
end
