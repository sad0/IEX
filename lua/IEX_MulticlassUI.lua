-- IEX multiclasses at character creation (docs/MULTICLASS.md, "Creation"; menus in ui/IEXMC.menu).
--
-- The class screen (CHARGEN_CLASS) lists the engine's classes, its 10 multiclasses included (CLASTEXT rows,
-- CScreenCreateChar::UpdateClassPanel). IEX adds a button next to Done that opens IEXMC: the player picks 2 or 3
-- base classes, then a kit for each part (the kits the engine would offer that class and race: KITTABLE ->
-- K_<class>_<race>.2DA, CLSRCREQ). Done then:
--   1. gives the combination its class ID in this game (IEX_Multiclass_Assign) and picks it as the engine does
--      (createCharScreen:OnClassSelectButtonClick);
--   2. puts one kit in the creature (createCharScreen:OnKitSelectButtonClick): the mage part's kit when it has one
--      (specialist schools read the creature's kit), else the first part's; the other kits go in the creature's
--      LOCALS IEXMCKIT2 / IEXMCKIT3 (KITLIST rows, src/core/multiclass_kits.cpp);
--   3. ends the class step as the class screen's Done button (OnDoneButtonClick, then the alignment screen).

local M = IEX_MulticlassUI or {}
IEX_MulticlassUI = M

local function log(msg) if IEX_Log then IEX_Log('[Multiclass UI] ' .. msg) end end

-- CLASS.IDS base classes, in the order shown, with their row names in the class tables.
local BASE = {
	{ id = 2, row = 'FIGHTER' }, { id = 6, row = 'PALADIN' }, { id = 12, row = 'RANGER' },
	{ id = 3, row = 'CLERIC' }, { id = 11, row = 'DRUID' }, { id = 21, row = 'SHAMAN' },
	{ id = 1, row = 'MAGE' }, { id = 19, row = 'SORCERER' }, { id = 20, row = 'MONK' },
	{ id = 4, row = 'THIEF' }, { id = 5, row = 'BARD' },
}
local MAGE = 1

-- CRuleTables::GetRaceString (the 2.7.3 binaries).
local RACES = { [1] = 'HUMAN', [2] = 'ELF', [3] = 'HALF_ELF', [4] = 'DWARF', [5] = 'HALFLING', [6] = 'GNOME',
	[7] = 'HALFORC', [0x99] = 'ELF' }

local TEXT = {
	title = 'IEX Multiclass',
	button = 'IEX Multiclass',
	kits = 'Kits (one per class)',
	none = 'No kit',
	pick = 'Pick 2 or 3 classes. Every combination of 2 or 3 classes exists except two spellcasters that share '
		.. 'a spellbook (sorcerer with mage or bard, shaman with cleric, druid, paladin or ranger).',
	noCombo = 'This combination does not exist: sorcerer cannot join mage or bard, shaman cannot join cleric, '
		.. 'druid, paladin or ranger.',
	noRace = 'Your race cannot take this class.',
	noId = 'This game has no free class ID left for another IEX class.',
	ready = 'Class: %s',
}
function IEXMC_Text(key) return TEXT[key] or key end

local function load2DA(name)
	local ok, t = pcall(EEex_Resource_Load2DA, name)
	return ok and t or nil
end

local function strref(n)
	n = tonumber(n)
	if not n or n < 0 then return '' end
	local ok, s = pcall(Infinity_FetchString, n)
	return ok and s or ''
end

-- Some CLASTEXT MIXED strings are lower case (FIGHTER, MAGE in 2.7.3): capitalized like the others.
local function className(row)
	local t = load2DA('CLASTEXT')
	local s = t and strref(t:getAtLabels('MIXED', row)) or ''
	if s == '' then s = row end
	return (s:gsub('^%l', string.upper))
end

local function classDesc(row)
	local t = load2DA('CLASTEXT')
	return t and strref(t:getAtLabels('DESCSTR', row)) or ''
end

local function baseOf(id)
	for _, b in ipairs(BASE) do if b.id == id then return b end end
	return nil
end

-- --- state ---

M.picked = M.picked or {}   -- base class IDs in pick order
M.kits = M.kits or {}       -- [base class ID] = KITLIST row (0 = none)
M.race = M.race or 0
M.help = M.help or ''

local function isPicked(id)
	for i, p in ipairs(M.picked) do if p == id then return i end end
	return nil
end

-- The IEXMULTI row whose parts are exactly the picked classes.
local function combination()
	if #M.picked < 2 then return nil end
	local want = {}
	for _, p in ipairs(M.picked) do want[p] = true end
	for _, c in ipairs(IEX_Multiclass_Classes and IEX_Multiclass_Classes() or {}) do
		if #c.sub == #M.picked then
			local same = true
			for _, s in ipairs(c.sub) do if not want[s] then same = false end end
			if same then return c end
		end
	end
	return nil
end

-- Kits the engine offers class `b` for the race (CScreenCreateChar::UpdateKitPanel, the 2.7.3 binaries)
-- KITTABLE (column race, row class) names a K_ table whose first column lists
-- KITLIST rows (0 = no kit); CLSRCREQ (column race, row kit) must allow the race.
-- With the Free Kits option (lua/IEX_FreeKits.lua): every kit any race's K_ file lists for the class.
local function kitsOf(b)
	local out = {}
	local race = RACES[M.race]
	local kitTable, kitList, req = load2DA('KITTABLE'), load2DA('KITLIST'), load2DA('CLSRCREQ')
	if not race or not kitTable or not kitList or not req then return out end
	if IEX_FreeKits_On and IEX_FreeKits_On() then
		for _, row in ipairs(IEX_FreeKits_Rows(b.row, race)) do
			if row > 0 then
				out[#out + 1] = { row = row, name = strref(kitList:getAtPoint(1, row)),
					desc = strref(kitList:getAtPoint(3, row)) }
			end
		end
		return out
	end
	local file = kitTable:getAtLabels(race, b.row)
	local k = file and file ~= '' and file ~= kitTable:getDefault() and load2DA(file)
	if not k then return out end
	local _, rows = k:getDimensions()
	for y = 0, rows - 1 do
		local row = tonumber(k:getAtPoint(0, y))
		if row and row > 0 then
			local name = kitList:getAtPoint(0, row)
			if tonumber(req:getAtLabels(race, name)) ~= 0 then
				out[#out + 1] = { row = row, name = strref(kitList:getAtPoint(1, row)),
					desc = strref(kitList:getAtPoint(3, row)) }
			end
		end
	end
	return out
end

local function rebuildKits()
	iexmcKits = {}
	for _, id in ipairs(M.picked) do
		local b = baseOf(id)
		iexmcKits[#iexmcKits + 1] = { class = id, row = 0, name = TEXT.none, desc = classDesc(b.row) }
		for _, kit in ipairs(kitsOf(b)) do
			iexmcKits[#iexmcKits + 1] = { class = id, row = kit.row, name = kit.name, desc = kit.desc }
		end
	end
	iexmcKitRow = nil
end

-- --- menu callbacks ---

function IEXMC_ButtonClickable()
	if not IEX_Features or not IEX_Features.multiclass or IEX_Features.multiclass == 0 then return false end
	local ok, step = pcall(function() return createCharScreen:GetCurrentStep() end)
	return not (ok and const and step == const.STEP_DUALCLASS_CLASS)
end

function IEXMC_Open()
	if not Infinity_IsMenuOnStack('IEXMC') then Infinity_PushMenu('IEXMC') end
end

function IEXMC_OnOpen()
	local c = IEX_Multiclass_Creation and IEX_Multiclass_Creation()
	M.race = c and c.race or 0
	M.picked, M.kits, M.help = {}, {}, ''
	iexmcBase = {}
	for i, b in ipairs(BASE) do iexmcBase[i] = b end
	iexmcBaseRow = nil
	rebuildKits()
end

function IEXMC_Close()
	if Infinity_IsMenuOnStack('IEXMC') then Infinity_PopMenu('IEXMC') end
end

function IEXMC_BaseText(row)
	local b = iexmcBase and iexmcBase[row]
	if not b then return '' end
	local n = isPicked(b.id)
	return (n and ('[' .. n .. '] ') or '') .. className(b.row)
end

function IEXMC_BaseClick()
	local b = iexmcBase and iexmcBase[iexmcBaseRow]
	if not b then return end
	local n = isPicked(b.id)
	if n then
		table.remove(M.picked, n)
		M.kits[b.id] = nil
	elseif #M.picked < 3 then
		M.picked[#M.picked + 1] = b.id
		M.kits[b.id] = 0
	end
	M.help = classDesc(b.row)
	rebuildKits()
end

function IEXMC_KitText(row)
	local k = iexmcKits and iexmcKits[row]
	if not k then return '' end
	local mark = (M.kits[k.class] or 0) == k.row and '> ' or '   '
	return mark .. className(baseOf(k.class).row) .. ': ' .. k.name
end

function IEXMC_KitClick()
	local k = iexmcKits and iexmcKits[iexmcKitRow]
	if not k then return end
	M.kits[k.class] = k.row
	M.help = k.desc
end

-- (class row or nil, why not)
local function status()
	if #M.picked < 2 then return nil, TEXT.pick end
	local c = combination()
	if not c then return nil, TEXT.noCombo end
	if IEX_Multiclass_RaceAllowed and not IEX_Multiclass_RaceAllowed(c.name, M.race) then return nil, TEXT.noRace end
	return c
end

function IEXMC_Help()
	local c, why = status()
	local head = c and TEXT.ready:format(c.name) or why
	if not M.help or M.help == '' or M.help == head then return head end
	return head .. '\n\n' .. M.help
end

function IEXMC_CanApply()
	return status() ~= nil
end

-- UI.MENU's spell screens (CHARGEN_CHOOSE_SPELLS onopen) read chargen.kit[currentChargenKit] (.name, .desc, .id),
-- filled when the kit screen opens; it never opens for an IEX class, and a nil entry stops the rest of their setup.
-- The engine rebuilds chargen.kit when the class is chosen, so the entry is written after the class step is done.
local function fillKitEntry(row)
	if type(chargen) ~= 'table' then return end
	if type(chargen.kit) ~= 'table' then chargen.kit = {} end
	local k = currentChargenKit or 0
	currentChargenKit = k
	local e = chargen.kit[k]
	if type(e) == 'table' and e.name and e.desc and e.id then return end
	local name, desc
	local kitList = row > 0 and load2DA('KITLIST')
	if kitList then
		name = tonumber(kitList:getAtPoint(2, row))
		desc = tonumber(kitList:getAtPoint(3, row))
	end
	if not name then
		local t = load2DA('CLASTEXT')
		local base = baseOf(M.picked[1])
		name = t and base and tonumber(t:getAtLabels('MIXED', base.row))
		desc = t and base and tonumber(t:getAtLabels('DESCSTR', base.row))
	end
	chargen.kit[k] = { name = name or -1, desc = desc or -1, id = row, kit = row }
end

function IEXMC_Apply()
	local c = status()
	if not c then return end
	local id = IEX_Multiclass_Assign(c.name)
	if not id then M.help = TEXT.noId return end
	local creation = IEX_Multiclass_Creation and IEX_Multiclass_Creation()
	createCharScreen:OnClassSelectButtonClick(id)
	-- the creature's own kit: the mage part's, else the first part with a kit
	local kits = {}
	for _, p in ipairs(M.picked) do
		if (M.kits[p] or 0) > 0 then kits[#kits + 1] = { class = p, row = M.kits[p] } end
	end
	table.sort(kits, function(a, b) return a.class == MAGE and b.class ~= MAGE end)
	if kits[1] then createCharScreen:OnKitSelectButtonClick(kits[1].row) end
	local sprite = creation and EEex_GameObject_Get and EEex_GameObject_Get(creation.sprite)
	if sprite then
		EEex_Sprite_SetLocalInt(sprite, 'IEXMCKIT2', kits[2] and kits[2].row or 0)
		EEex_Sprite_SetLocalInt(sprite, 'IEXMCKIT3', kits[3] and kits[3].row or 0)
		if kits[2] and EEex_Sprite_GetLocalInt(sprite, 'IEXMCKIT2') ~= kits[2].row then
			log('the new character has no LOCALS yet: the kits of its other classes were not kept')
		end
	elseif kits[2] then
		log('no character on the creation screen: the kits of the other classes were not kept')
	end
	log(('%s (class %d) picked at character creation'):format(c.name, id))
	IEXMC_Close()
	createCharScreen:OnDoneButtonClick()
	if Infinity_IsMenuOnStack('CHARGEN_CLASS') then Infinity_PopMenu('CHARGEN_CLASS') end
	fillKitEntry(kits[1] and kits[1].row or 0)
end

-- --- the button in CHARGEN_CLASS ---

local function inject()
	M.loaded = IEX_MenuLoadFile and IEX_MenuLoadFile('IEXMC') or false
	if not M.loaded then log('IEXMC.MENU not found: no multiclass button at character creation') return end
	if not EEex_Menu_Find('CHARGEN_CLASS') then log('no CHARGEN_CLASS menu: no multiclass button') return end
	local ok, err = pcall(EEex_Menu_InjectTemplateInstance, 'CHARGEN_CLASS', 'IEXMC_TEMPLATE_Button', 0,
		660, 718, 206, 44)
	if not ok then log('CHARGEN_CLASS button: ' .. tostring(err)) end
end

if not M.listenersAdded and EEex_Menu_AddMainFileLoadedListener then
	M.listenersAdded = true
	EEex_Menu_AddMainFileLoadedListener(inject)
	if EEex_Menu_AddAfterMainFileReloadedListener then EEex_Menu_AddAfterMainFileReloadedListener(inject) end
end

-- --- action bar ---
-- CInfGame::SelectToolbar gives a class without a bar of its own the "controlled creature" bar (state 112,
-- the 2.7.3 binaries), which has no class buttons. For an IEX class IEX fills slots 3-6 from
-- the parts' bars: bard song / shaman dance, find traps, thieving, turn
-- undead, stealth, then cast spell in slot 6 (as the engine's bars) for a caster, then quick spells for a caster,
-- quick weapons and guard otherwise. Slot 1 becomes a quick weapon again (the controlled bar has attack there).
local B = { SONG = 2, CAST = 3, FIND_TRAPS = 4, GUARD = 7, STEALTH = 11, THIEVING = 12, TURN_UNDEAD = 13,
	QUICK_SPELL1 = 24, QUICK_SPELL2 = 25, QUICK_WEAPON1 = 27, QUICK_WEAPON2 = 28, QUICK_WEAPON3 = 29,
	QUICK_WEAPON4 = 30, NONE = 100 }
local STATE_CONTROLLED = 112

-- The 12 button kinds of an IEX class bar (index 0-11), from its parts (CLASS.IDS values).
function IEXMC_BarButtons(parts)
	local has = {}
	for _, p in ipairs(parts) do has[p] = true end
	local special = {}
	local function add(kind)
		for _, k in ipairs(special) do if k == kind then return end end
		special[#special + 1] = kind
	end
	if has[5] or has[21] then add(B.SONG) end
	if has[4] or has[20] or has[21] then add(B.FIND_TRAPS) end
	if has[4] or has[5] then add(B.THIEVING) end
	if has[3] or has[6] then add(B.TURN_UNDEAD) end
	if has[4] or has[12] or has[20] then add(B.STEALTH) end
	local caster = has[1] or has[3] or has[5] or has[6] or has[11] or has[12] or has[19] or has[21]
	local fighter = has[2] or has[6] or has[12] or has[20]
	local slots = {}  -- class slots 3..6
	if caster then slots[6] = B.CAST end
	local fill = {}
	for _, k in ipairs(special) do fill[#fill + 1] = k end
	if caster then fill[#fill + 1] = B.QUICK_SPELL1 fill[#fill + 1] = B.QUICK_SPELL2 end
	if fighter then fill[#fill + 1] = B.QUICK_WEAPON3 fill[#fill + 1] = B.QUICK_WEAPON4 fill[#fill + 1] = B.GUARD end
	if not caster then fill[#fill + 1] = B.QUICK_WEAPON3 fill[#fill + 1] = B.QUICK_WEAPON4 end
	local used = {}
	for _, k in pairs(slots) do used[k] = true end
	local i = 1
	for slot = 3, 6 do
		if not slots[slot] then
			while fill[i] and used[fill[i]] do i = i + 1 end
			slots[slot] = fill[i] or B.NONE
			if fill[i] then used[fill[i]] = true end
			i = i + 1
		end
	end
	return { [0] = 5, B.QUICK_WEAPON1, B.QUICK_WEAPON2, slots[3], slots[4], slots[5], slots[6], 14, 21, 22, 23, 10 }
end

local function onBarState(_, state)
	if state ~= STATE_CONTROLLED or not IEX_Multiclass_SubClasses then return end
	local sprite = EEex_Sprite_GetSelected and EEex_Sprite_GetSelected()
	if not sprite then return end
	local ok, cls = pcall(function() return sprite.m_typeAI.m_Class end)
	local parts = ok and IEX_Multiclass_SubClasses(cls)
	if not parts then return end
	local bar = IEXMC_BarButtons(parts)
	for index = 0, 11 do EEex_Actionbar_SetButton(index, bar[index]) end
end

if not M.barListener and EEex_Actionbar_AddListener then
	M.barListener = true
	EEex_Actionbar_AddListener(onBarState)
end
