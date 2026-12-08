-- IEX race & class screen at character creation (docs/MULTICLASS.md, "Creation"; menus ui/IEXRC.menu for the
-- game's UI, ui/IEXRCU.menu for Infinity UI++).
--
-- With the multiclass module on (IEX_Features.multiclass > 0), the race step's screen (CHARGEN_RACE, opened by the
-- engine at step 3) is covered by IEX's own screen: race | 1 to 3 base classes | class kits | alignment |
-- description. Done then plays the engine's race, class, kit and alignment steps in a row (createCharScreen
-- On*SelectButtonClick + OnDoneButtonClick) and opens the
-- abilities screen. The class is:
--   - one class: the game's class and one of its kits (the kits the engine offers it for the race);
--   - the parts of one of the game's 10 multiclasses: that class (FIGHTER_MAGE...), and a kit only when the
--     engine offers one (KITTABLE row of the multiclass; none in 2.7.3);
--   - any other combination: an IEX class (IEXMULTI.2DA, IEX_Multiclass_Assign), one kit per part: the mage
--     part's kit goes in the creature (specialist schools read it), else the first part's; the others go in LOCALS
--     IEXMCKIT2 / IEXMCKIT3 (KITLIST rows, src/core/multiclass_kits.cpp).
-- Alignments: those ALIGNMNT.2DA allows for every class part (or its kit's row). When no alignment fits them all,
-- the character is still made, with the most virtuous alignment any part allows (LG NG CG LN N CN LE NE CE).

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

-- The game's multiclasses (CLASS.IDS), used when the classes picked are exactly their parts.
local VANILLA = {
	{ id = 7, row = 'FIGHTER_MAGE', sub = { 2, 1 } }, { id = 8, row = 'FIGHTER_CLERIC', sub = { 2, 3 } },
	{ id = 9, row = 'FIGHTER_THIEF', sub = { 2, 4 } }, { id = 10, row = 'FIGHTER_MAGE_THIEF', sub = { 2, 1, 4 } },
	{ id = 13, row = 'MAGE_THIEF', sub = { 1, 4 } }, { id = 14, row = 'CLERIC_MAGE', sub = { 3, 1 } },
	{ id = 15, row = 'CLERIC_THIEF', sub = { 3, 4 } }, { id = 16, row = 'FIGHTER_DRUID', sub = { 2, 11 } },
	{ id = 17, row = 'FIGHTER_MAGE_CLERIC', sub = { 2, 1, 3 } }, { id = 18, row = 'CLERIC_RANGER', sub = { 3, 12 } },
}

-- CRuleTables::GetRaceString.
local RACES = { [1] = 'HUMAN', [2] = 'ELF', [3] = 'HALF_ELF', [4] = 'DWARF', [5] = 'HALFLING', [6] = 'GNOME',
	[7] = 'HALFORC', [0x99] = 'ELF' }

-- Alignment IDs, ALIGNMNT.2DA columns and strrefs (CRuleTables::GetAlignmentStringRef / GetAlignmentDescStringRef), the most virtuous first.
local ALIGN = {
	{ id = 0x11, col = 'L_G', name = 0xf0043a, desc = 0xf001a2 }, { id = 0x21, col = 'N_G', name = 0xf0045f, desc = 0xf001b6 },
	{ id = 0x31, col = 'C_G', name = 0xf00387, desc = 0xf00126 }, { id = 0x12, col = 'L_N', name = 0xf0043b, desc = 0xf001a3 },
	{ id = 0x22, col = 'N_N', name = 0xf004c7, desc = 0xf001e2 }, { id = 0x32, col = 'C_N', name = 0xf00388, desc = 0xf00127 },
	{ id = 0x13, col = 'L_E', name = 0xf00439, desc = 0xf001a1 }, { id = 0x23, col = 'N_E', name = 0xf0045e, desc = 0xf001b5 },
	{ id = 0x33, col = 'C_E', name = 0xf00386, desc = 0xf00125 },
}

local TEXT = {
	race = 'Race',
	classes = 'Classes (1 to 3)',
	kit = 'Class Kit',
	alignment = 'Alignment',
	none = 'No kit',
	pickRace = 'Pick a race.',
	pickClass = 'Pick 1 to 3 classes. Every combination of 2 or 3 classes exists except two spellcasters that share '
		.. 'a spellbook (sorcerer with mage or bard, shaman with cleric, druid, paladin or ranger).',
	noCombo = 'This combination does not exist: sorcerer cannot join mage or bard, shaman cannot join cleric, '
		.. 'druid, paladin or ranger.',
	noRace = '%s cannot take this class.',
	noId = 'This game has no free class ID left for another IEX class.',
	pickAlign = 'Pick an alignment.',
	forced = 'No alignment fits all these classes: %s is given (the most virtuous one any of them allows).',
	ready = 'Class: %s',
}
function IEXRC_Text(key) return TEXT[key] or key end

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

local function onStack(name)
	local ok, r = pcall(Infinity_IsMenuOnStack, name)
	return ok and r
end

local function step()
	local ok, s = pcall(function() return createCharScreen:GetCurrentStep() end)
	return ok and s or -1
end

-- --- state ---

M.picked = M.picked or {}   -- base class IDs in pick order
M.kits = M.kits or {}       -- [kit key] = KITLIST row (0 = none): the part's class ID, or 'v' for a game multiclass
M.race = M.race             -- race ID, nil before one is picked
M.align = M.align           -- alignment ID
M.help = M.help or ''

local function isPicked(id)
	for i, p in ipairs(M.picked) do if p == id then return i end end
	return nil
end

-- Kits the engine offers class row `row` for the race (CScreenCreateChar::UpdateKitPanel): KITTABLE (column race, row class) names a K_ table whose first column lists
-- KITLIST rows (0 = no kit); CLSRCREQ (column race, row kit) must allow the race. Returns the kits and whether
-- "no kit" is allowed (a 0 row, or no table: the class has no kits).
-- With the Free Kits option (lua/IEX_FreeKits.lua): every kit any race's K_ file lists for the class.
local function kitsOf(row)
	local out, none = {}, false
	local race = RACES[M.race]
	local kitTable, kitList, req = load2DA('KITTABLE'), load2DA('KITLIST'), load2DA('CLSRCREQ')
	if not race or not kitTable or not kitList or not req then return out, true end
	local function add(r)
		out[#out + 1] = { row = r, name = strref(kitList:getAtPoint(1, r)), desc = strref(kitList:getAtPoint(3, r)) }
	end
	if IEX_FreeKits_On and IEX_FreeKits_On() then
		local rows = IEX_FreeKits_Rows(row, race)
		for _, r in ipairs(rows) do if r > 0 then add(r) else none = true end end
		return out, none or #rows == 0
	end
	local file = kitTable:getAtLabels(race, row)
	local k = file and file ~= '' and file ~= kitTable:getDefault() and load2DA(file)
	if not k then return out, true end
	local _, rows = k:getDimensions()
	for y = 0, rows - 1 do
		local r = tonumber(k:getAtPoint(0, y))
		if r == 0 then none = true
		elseif r then
			if tonumber(req:getAtLabels(race, kitList:getAtPoint(0, r))) ~= 0 then add(r) end
		end
	end
	return out, none or rows == 0
end

-- Every class the screen can make: the 11 base classes, the game's multiclasses, the IEX classes.
local function options()
	local out = {}
	for _, b in ipairs(BASE) do out[#out + 1] = { kind = 'single', id = b.id, row = b.row, sub = { b.id } } end
	for _, v in ipairs(VANILLA) do out[#out + 1] = { kind = 'vanilla', id = v.id, row = v.row, sub = v.sub } end
	for _, c in ipairs(IEX_Multiclass_Classes and IEX_Multiclass_Classes() or {}) do
		out[#out + 1] = { kind = 'iex', name = c.name, row = c.name, sub = c.sub, id = c.id }
	end
	return out
end

local function raceAllows(o)
	if not M.race then return false end
	if o.kind == 'iex' then return not IEX_Multiclass_RaceAllowed or IEX_Multiclass_RaceAllowed(o.name, M.race) end
	local t, race = load2DA('CLSRCREQ'), RACES[M.race]
	return t ~= nil and race ~= nil and tonumber(t:getAtLabels(race, o.row)) == 1
end

local function holds(o, set)
	local has = {}
	for _, s in ipairs(o.sub) do has[s] = true end
	for _, p in ipairs(set) do if not has[p] then return false end end
	return true
end

-- IE Subraces (morpheus-tweaks #7) present: its race list (the engine's races plus Planetouched, a human) and its
-- subrace popup (MOSR_SUBRACE, M_MOSR.lua mosrSelectRace) are used on this screen.
local function subraces()
	return type(mosrRaces) == 'table' and #mosrRaces > 0 and type(mosrSelectRace) == 'function'
		and type(mosrCommitRace) == 'function'
end

-- The race rows the screen lists (iexrcRaces: the menus' table).
local function raceRows()
	if subraces() then return mosrRaces end
	return type(chargen) == 'table' and chargen.races or {}
end

-- Subraces' popup commits the race itself (mosrCommitRace: race select + Done on the engine's race screen). While
-- this screen is up it only records the pick: Done here plays the engine's steps (IEXRC_Apply).
local function subraceCommitHook()
	if M.mosrCommit or type(mosrCommitRace) ~= 'function' then return end
	local orig = mosrCommitRace
	M.mosrCommit = orig
	mosrCommitRace = function(...)
		if onStack('IEXRC') or onStack('IEXRCU') then
			M.subrace = mosrChosen
			if M.refresh then M.refresh() end
			return
		end
		return orig(...)
	end
end

local function raceName()
	if M.subrace and type(mosrStr) == 'table' and mosrStr[M.subrace] and mosrStr[M.subrace].name then
		local s = strref(mosrStr[M.subrace].name)
		if s ~= '' then return (s:lower():gsub('^%l', string.upper)) end
	end
	for _, r in ipairs(type(chargen) == 'table' and chargen.races or {}) do
		if r.id == M.race then
			local s = strref(r.name)
			if s ~= '' then return (s:lower():gsub('^%l', string.upper)) end
		end
	end
	local n = RACES[M.race] or 'This race'
	return (n:lower():gsub('_', '-'):gsub('^%l', string.upper))
end

-- --- alignments ---

local function alignOf(id)
	for _, a in ipairs(ALIGN) do if a.id == id then return a end end
	return nil
end

-- ALIGNMNT.2DA rows of the picks: the kit's row when the table has one (CRuleTables::IsValidAlignment reads
-- GetClassString(class, kit)), else the class's.
local function alignRows(o)
	local t, kitList = load2DA('ALIGNMNT'), load2DA('KITLIST')
	local rows = {}
	local function rowFor(classRow, kit)
		if kit and kit > 0 and kitList and t then
			local name = kitList:getAtPoint(0, kit)
			for _, a in ipairs(ALIGN) do
				if t:getAtLabels(a.col, name) ~= t:getDefault() then return name end
			end
		end
		return classRow
	end
	if o.kind == 'iex' then
		for _, p in ipairs(M.picked) do rows[#rows + 1] = rowFor(baseOf(p).row, M.kits[p]) end
	else
		rows[1] = rowFor(o.row, M.kits[o.kind == 'vanilla' and 'v' or o.id])
	end
	return rows
end

local function refreshAlignments(o)
	iexrcAlign, M.forced = {}, nil
	if not o then M.align = nil return end
	local t = load2DA('ALIGNMNT')
	local rows = alignRows(o)
	local function ok(a, row) return t ~= nil and tonumber(t:getAtLabels(a.col, row)) == 1 end
	for _, a in ipairs(ALIGN) do
		local all = true
		for _, row in ipairs(rows) do if not ok(a, row) then all = false end end
		if all then iexrcAlign[#iexrcAlign + 1] = a end
	end
	if #iexrcAlign == 0 then
		local forced = ALIGN[1]
		for _, a in ipairs(ALIGN) do
			local any = false
			for _, row in ipairs(rows) do if ok(a, row) then any = true end end
			if any then forced = a break end
		end
		M.forced = forced
		iexrcAlign[1] = forced
	end
	local keep = false
	for _, a in ipairs(iexrcAlign) do if a.id == M.align then keep = true end end
	if not keep then M.align = (#iexrcAlign == 1) and iexrcAlign[1].id or nil end
end

-- --- refresh after every pick ---

local function rebuildKits(o)
	iexrcKits = {}
	local function group(key, headRow, rowsName, defaultDesc)
		local kits, none = kitsOf(rowsName)
		iexrcKits[#iexrcKits + 1] = { header = true, key = key, name = className(headRow), desc = defaultDesc }
		if none then iexrcKits[#iexrcKits + 1] = { key = key, row = 0, name = TEXT.none, desc = defaultDesc } end
		for _, k in ipairs(kits) do iexrcKits[#iexrcKits + 1] = { key = key, row = k.row, name = k.name, desc = k.desc } end
		local cur, valid = M.kits[key], false
		for _, k in ipairs(iexrcKits) do if not k.header and k.key == key and k.row == cur then valid = true end end
		if not valid then M.kits[key] = none and 0 or (kits[1] and kits[1].row or 0) end
	end
	if o and o.kind == 'vanilla' then
		group('v', o.row, o.row, classDesc(o.row))
	else
		for _, p in ipairs(M.picked) do
			local b = baseOf(p)
			group(p, b.row, b.row, classDesc(b.row))
		end
	end
	for key in pairs(M.kits) do
		local used = false
		for _, k in ipairs(iexrcKits) do if k.key == key then used = true end end
		if not used then M.kits[key] = nil end
	end
end

local function refresh()
	M.opts = M.opts or options()
	-- the option made of exactly the picks (the game's classes before IEX's)
	M.cur, M.why = nil, nil
	if not M.race then M.why = TEXT.pickRace
	elseif #M.picked == 0 then M.why = TEXT.pickClass
	else
		for _, o in ipairs(M.opts) do
			if #o.sub == #M.picked and holds(o, M.picked) then M.cur = o break end
		end
		if not M.cur then M.why = TEXT.noCombo
		elseif not raceAllows(M.cur) then M.cur, M.why = nil, TEXT.noRace:format(raceName()) end
	end
	-- classes that can still join: some class of the race holds the picks and this class
	M.allowed = {}
	for _, b in ipairs(BASE) do
		if isPicked(b.id) then M.allowed[b.id] = true
		elseif #M.picked < 3 then
			local set = { b.id }
			for _, p in ipairs(M.picked) do set[#set + 1] = p end
			for _, o in ipairs(M.opts) do
				if holds(o, set) and raceAllows(o) then M.allowed[b.id] = true break end
			end
		end
	end
	rebuildKits(M.cur)
	refreshAlignments(M.cur)
end
M.refresh = refresh

-- Drops the last picks until some class of the race can still hold them (after a race change).
local function prune()
	while #M.picked > 0 do
		local fits = false
		for _, o in ipairs(M.opts or options()) do
			if holds(o, M.picked) and raceAllows(o) then fits = true break end
		end
		if fits then return end
		local id = table.remove(M.picked)
		M.kits[id] = nil
	end
end

-- --- the screen: open / close ---

function IEXRC_UIPP()
	return type(rgChargenSteps) == 'function'
end

local function menuName() return IEXRC_UIPP() and 'IEXRCU' or 'IEXRC' end

function IEXRC_Active()
	return IEX_Features ~= nil and (IEX_Features.multiclass or 0) > 0 and M.loaded == true
end

function IEXRC_OnOpen()
	local c = IEX_Multiclass_Creation and IEX_Multiclass_Creation()
	M.race, M.raceRow, M.subrace = nil, nil, nil
	iexrcRaceRow = nil
	iexrcRaces = raceRows()
	if subraces() then subraceCommitHook() end
	for i, r in ipairs(iexrcRaces) do
		if c and r.id == c.race and not M.raceRow then M.race, M.raceRow, iexrcRaceRow = r.id, i, i end
	end
	M.picked, M.kits, M.align, M.help, M.opts = {}, {}, nil, '', nil
	iexrcBase = {}
	for i, b in ipairs(BASE) do iexrcBase[i] = b end
	iexrcBaseRow, iexrcKitRow, iexrcAlignRow = nil, nil, nil
	refresh()
end

local function closeScreen()
	for _, n in ipairs({ 'IEXRC', 'IEXRCU' }) do if onStack(n) then Infinity_PopMenu(n) end end
end

function IEXRC_Back()
	closeScreen()
	if onStack('POPUP_INFO') then Infinity_PopMenu('POPUP_INFO') end
	if onStack('CHARGEN_RACE') then Infinity_PopMenu('CHARGEN_RACE') end
	createCharScreen:OnCancelButtonClick()
end

-- --- the screen: lists ---

function IEXRC_Title()
	local ok, s = pcall(function() return getUiString('RACE_BUTTON') .. ' & ' .. getUiString('CLASS_BUTTON') end)
	return ok and s or 'Race & Class'
end

-- Infinity UI++ list highlight frame (its rgGetSelectedHighlight: skin * 2, + 1 when selected).
function IEXRC_Skin(on)
	local skin = (tonumber(RgUISkin) or 0) * 2
	return on and skin + 1 or skin
end

-- The pick marks of the game's UI screen (its lists have no per-row highlight).
function IEXRC_Mark(on) return on and '> ' or '   ' end

function IEXRC_RaceText(row)
	local r = (iexrcRaces or raceRows())[row]
	return r and strref(r.name) or ''
end

function IEXRC_RaceSel(row)
	return M.raceRow ~= nil and row == M.raceRow
end

function IEXRC_RaceClick()
	local r = (iexrcRaces or raceRows())[iexrcRaceRow]
	if not r then return end
	M.race, M.raceRow, M.subrace = r.id, iexrcRaceRow, nil
	M.help = strref(r.desc)
	M.opts = M.opts or options()
	prune()
	refresh()
	if subraces() then
		-- the subrace popup over this screen (races without subraces: mosrSelectRace sets mosrChosen and commits)
		subraceCommitHook()
		currentChargenRace = iexrcRaceRow
		mosrChosen = nil
		local ok, err = pcall(mosrSelectRace)
		if not ok then log('IE Subraces popup: ' .. tostring(err)) end
	end
end

function IEXRC_BaseText(row)
	local b = iexrcBase and iexrcBase[row]
	if not b then return '' end
	local n = isPicked(b.id)
	return (n and ('[' .. n .. '] ') or '') .. className(b.row)
end

function IEXRC_BaseAllowed(row)
	local b = iexrcBase and iexrcBase[row]
	return b ~= nil and M.allowed ~= nil and M.allowed[b.id] == true
end

function IEXRC_BaseSel(row)
	local b = iexrcBase and iexrcBase[row]
	return b ~= nil and isPicked(b.id) ~= nil
end

function IEXRC_BaseClick()
	local b = iexrcBase and iexrcBase[iexrcBaseRow]
	if not b then return end
	M.help = classDesc(b.row)
	if not IEXRC_BaseAllowed(iexrcBaseRow) then return end
	local n = isPicked(b.id)
	if n then table.remove(M.picked, n)
	elseif #M.picked < 3 then M.picked[#M.picked + 1] = b.id end
	refresh()
end

function IEXRC_KitText(row)
	local k = iexrcKits and iexrcKits[row]
	if not k then return '' end
	if k.header then return k.name end
	return (M.kits[k.key] == k.row and '> ' or '   ') .. k.name
end

function IEXRC_KitIsHeader(row)
	local k = iexrcKits and iexrcKits[row]
	return k ~= nil and k.header == true
end

function IEXRC_KitSel(row)
	local k = iexrcKits and iexrcKits[row]
	return k ~= nil and not k.header and M.kits[k.key] == k.row
end

function IEXRC_KitClick()
	local k = iexrcKits and iexrcKits[iexrcKitRow]
	if not k then return end
	M.help = k.desc
	if k.header then return end
	M.kits[k.key] = k.row
	refreshAlignments(M.cur)
end

function IEXRC_AlignText(row)
	local a = iexrcAlign and iexrcAlign[row]
	return a and strref(a.name) or ''
end

function IEXRC_AlignSel(row)
	local a = iexrcAlign and iexrcAlign[row]
	return a ~= nil and a.id == M.align
end

function IEXRC_AlignClick()
	local a = iexrcAlign and iexrcAlign[iexrcAlignRow]
	if not a then return end
	M.align = a.id
	M.help = strref(a.desc)
end

function IEXRC_Help()
	local head = M.cur and TEXT.ready:format(className(M.cur.row)) or ''
	local body = (M.help and M.help ~= '') and M.help or (M.why or '')
	if head == '' then return body end
	return body ~= '' and (head .. '\n\n' .. body) or head
end

-- Why Done cannot be clicked, or the forced alignment ('' when nothing is wrong).
function IEXRC_Problem()
	if M.why and M.why ~= TEXT.pickRace and M.why ~= TEXT.pickClass then return M.why end
	if M.cur and M.forced then return TEXT.forced:format(strref(M.forced.name)) end
	return ''
end

function IEXRC_CanApply()
	return M.cur ~= nil and M.align ~= nil
end

-- --- Done ---

-- A class row of chargen.class for the UI's later screens (Infinity UI++ reads chargen.class[currentChargenClass].id
-- on its abilities screen), right after the base classes so its lists show it without scrolling.
local function classRow(row, id)
	local t = load2DA('CLASTEXT')
	local n = t and tonumber(t:getAtLabels('MIXED', row))
	local d = t and tonumber(t:getAtLabels('DESCSTR', row))
	return { id = id, name = n or -1, desc = d or -1 }
end

local function setClassRow(o, id)
	if type(chargen) ~= 'table' then return end
	if type(chargen.class) ~= 'table' then chargen.class = {} end
	local row
	for i, e in ipairs(chargen.class) do if type(e) == 'table' and e.id == id then row = i end end
	if not row then
		row = 1
		for i, e in ipairs(chargen.class) do if type(e) == 'table' and baseOf(e.id) then row = i + 1 end end
		table.insert(chargen.class, row, classRow(o.row, id))
	end
	currentChargenClass = row
end

-- chargen.kit (the UI's kit column, its description and the spell screens: CHARGEN_CHOOSE_SPELLS reads
-- chargen.kit[currentChargenKit] .name/.desc/.id): one entry per part for an IEX class (its kit, or its class
-- name; a part without a kit describes the IEX class), the creature's kit current; else the engine's list.
local function setKitRows(o, creatureKit)
	if type(chargen) ~= 'table' then return end
	local kitList, t = load2DA('KITLIST'), load2DA('CLASTEXT')
	local function entry(classRowName, row, descRef)
		local name, desc
		if row > 0 and kitList then name, desc = tonumber(kitList:getAtPoint(2, row)), tonumber(kitList:getAtPoint(3, row)) end
		if not name then
			name = t and tonumber(t:getAtLabels('MIXED', classRowName))
			desc = descRef or (t and tonumber(t:getAtLabels('DESCSTR', classRowName)))
		end
		return { name = name or -1, desc = desc or -1, id = row, kit = row }
	end
	if o.kind == 'iex' then
		local descRef = t and tonumber(t:getAtLabels('DESCSTR', o.name))
		if descRef and descRef <= 0 then descRef = nil end
		local list, current = {}, 1
		for _, p in ipairs(M.picked) do
			local row = M.kits[p] or 0
			list[#list + 1] = entry(baseOf(p).row, row, descRef)
			if row > 0 and row == creatureKit then current = #list end
		end
		chargen.kit, currentChargenKit = list, current
		return
	end
	local kit = creatureKit or 0
	if type(chargen.kit) ~= 'table' then chargen.kit = {} end
	for i, e in ipairs(chargen.kit) do
		if type(e) == 'table' and e.id == kit then currentChargenKit = i return end
	end
	chargen.kit[#chargen.kit + 1] = entry(o.row, kit)
	currentChargenKit = #chargen.kit
end

local function setAlignmentRows()
	if type(chargen) ~= 'table' then return end
	chargen.alignment = {}
	currentChargenAlignment = nil
	for i, a in ipairs(iexrcAlign or {}) do
		chargen.alignment[i] = { id = a.id, name = a.name, desc = a.desc }
		if a.id == M.align then currentChargenAlignment = i end
	end
end

function IEXRC_Apply()
	local o = M.cur
	if not o or not M.align then return end
	local cs = createCharScreen
	local id = o.id
	if o.kind == 'iex' then
		id = IEX_Multiclass_Assign(o.name)
		if not id then M.help = TEXT.noId return end
	end
	-- the UI's own screens must not apply picks when the engine opens them (Infinity UI++ onopen code)
	rgChargenStepRace, rgChargenStepClass, rgChargenStepKit, rgKitSelected = 1, 1, 1, -1
	local raceRow = iexrcRaceRow
	for i, r in ipairs(chargen.races or {}) do if r.id == M.race then raceRow = i end end
	currentChargenRace = raceRow
	if step() == 3 then
		cs:OnRaceSelectButtonClick(M.race)
		cs:OnDoneButtonClick()                -- race step: pops CHARGEN_RACE, class step
	end
	cs:OnClassSelectButtonClick(id)
	local creatureKit = 0
	if o.kind == 'iex' then
		local creation = IEX_Multiclass_Creation and IEX_Multiclass_Creation()
		local kits = {}
		for _, p in ipairs(M.picked) do
			if (M.kits[p] or 0) > 0 then kits[#kits + 1] = { class = p, row = M.kits[p] } end
		end
		table.sort(kits, function(a, b) return a.class == MAGE and b.class ~= MAGE end)
		if kits[1] then cs:OnKitSelectButtonClick(kits[1].row) creatureKit = kits[1].row end
		local sprite = creation and EEex_GameObject_Get and EEex_GameObject_Get(creation.sprite)
		if sprite then
			EEex_Sprite_SetLocalInt(sprite, 'IEXMCKIT2', kits[2] and kits[2].row or 0)
			EEex_Sprite_SetLocalInt(sprite, 'IEXMCKIT3', kits[3] and kits[3].row or 0)
		elseif kits[2] then
			log('no character on the creation screen: the kits of the other classes were not kept')
		end
		log(('%s (class %d) picked at character creation'):format(o.name, id))
	else
		creatureKit = M.kits[o.kind == 'vanilla' and 'v' or o.id] or 0
	end
	cs:OnDoneButtonClick()                    -- class step: the kit step when the engine offers several kits
	if onStack('CHARGEN_KIT') then
		cs:OnKitSelectButtonClick(creatureKit)
		cs:OnDoneButtonClick()                -- kit step: pops CHARGEN_KIT, alignment step
	end
	if step() ~= 7 then log('race & class: not on the alignment step (' .. tostring(step()) .. ')') end
	-- Done on the alignment step needs currentChargenAlignment (CScreenCreateChar::IsDoneButtonClickable)
	setAlignmentRows()
	cs:OnAlignmentSelectButtonClick(M.align)
	cs:OnDoneButtonClick()                    -- alignment step: abilities step
	closeScreen()
	for _, n in ipairs({ 'POPUP_INFO', 'CHARGEN_RACE', 'CHARGEN_CLASS', 'CHARGEN_KIT', 'CHARGEN_ALIGNMENT' }) do
		if onStack(n) then Infinity_PopMenu(n) end
	end
	setClassRow(o, id)
	setKitRows(o, creatureKit)
	if step() == 8 then cs:OnMenuButtonClick() end  -- the abilities screen
end

-- --- the screen replaces CHARGEN_RACE ---

local function onRaceOpen()
	if not IEXRC_Active() or not onStack('CHARGEN_RACE') or step() ~= 3 then return end
	if not onStack(menuName()) then Infinity_PushMenu(menuName()) end
end

local function hookRaceMenu()
	local menu = EEex_Menu_Find('CHARGEN_RACE')
	if not menu then log('no CHARGEN_RACE menu: the race & class screen is not replaced') return end
	local prev = EEex_Menu_GetItemFunction(menu.reference_onOpen)
	EEex_Menu_SetItemFunction(menu.reference_onOpen, function(...)
		local r
		if prev then r = prev(...) end
		local ok, err = pcall(onRaceOpen)
		if not ok then log('race & class screen: ' .. tostring(err)) end
		return r
	end)
end

local function install()
	-- the game's UI has no grey text color ('X'; Infinity UI++ adds the same one)
	if type(fontcolors) == 'table' then
		fontcolors['X'] = fontcolors['X'] or 'FF7D7D7D'
	end
	M.loaded = IEX_MenuLoadFile and IEX_MenuLoadFile(menuName()) or false
	if not M.loaded then log(menuName() .. '.MENU not found: the race & class screen is not replaced') return end
	hookRaceMenu()
end

if not M.listenersAdded and EEex_Menu_AddMainFileLoadedListener then
	M.listenersAdded = true
	EEex_Menu_AddMainFileLoadedListener(install)
	if EEex_Menu_AddAfterMainFileReloadedListener then EEex_Menu_AddAfterMainFileReloadedListener(install) end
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
