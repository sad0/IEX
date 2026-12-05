-- Free kits (docs/FREE_KITS.md): with the option on (Baldur.lua [IEX] 'Free Kits' = 1, off by default), every race
-- may take every kit of its class.
--
-- The engine lists a class's kits from the K_ file KITTABLE.2DA names for (race, class), then keeps those CLSRCREQ.2DA
-- allows for the race (CScreenCreateChar::UpdateKitPanel, the 2.7.3 binaries). The race's
-- file may list fewer kits than another race's (BG2EE 2.7.3: K_M_G.2DA, gnome mage, lists only the Illusionist), so
-- the free list is the union of the K_ files of every race column, the race's own file first. src/core/free_kits.cpp
-- calls IEX_FreeKits_Rebuild after the engine's UpdateKitPanel and gives the engine the new count.

local function load2DA(name)
	if not name or name == '' then return nil end
	local ok, t = pcall(EEex_Resource_Load2DA, name)
	return ok and t or nil
end

-- CRuleTables::GetRaceString (the 2.7.3 binaries).
local RACES = { [1] = 'HUMAN', [2] = 'ELF', [3] = 'HALF_ELF', [4] = 'DWARF', [5] = 'HALFLING', [6] = 'GNOME',
	[7] = 'HALFORC', [0x99] = 'ELF' }

-- CRuleTables::GetAlignmentString: ALIGNMNT.2DA column names.
local ALIGNMENTS = { [0x11] = 'L_G', [0x12] = 'L_N', [0x13] = 'L_E', [0x21] = 'N_G', [0x22] = 'N_N',
	[0x23] = 'N_E', [0x31] = 'C_G', [0x32] = 'C_N', [0x33] = 'C_E' }

-- CLASS.IDS base classes and multiclasses: KITTABLE / CLASTEXT row names.
local CLASS_ROWS = { [1] = 'MAGE', [2] = 'FIGHTER', [3] = 'CLERIC', [4] = 'THIEF', [5] = 'BARD', [6] = 'PALADIN',
	[7] = 'FIGHTER_MAGE', [8] = 'FIGHTER_CLERIC', [9] = 'FIGHTER_THIEF', [10] = 'FIGHTER_MAGE_THIEF', [11] = 'DRUID',
	[12] = 'RANGER', [13] = 'MAGE_THIEF', [14] = 'CLERIC_MAGE', [15] = 'CLERIC_THIEF', [16] = 'FIGHTER_DRUID',
	[17] = 'FIGHTER_MAGE_CLERIC', [18] = 'CLERIC_RANGER', [19] = 'SORCERER', [20] = 'MONK', [21] = 'SHAMAN' }

function IEX_FreeKits_On()
	return IEX_Multiclass_GetOption ~= nil and IEX_Multiclass_GetOption('kits') == 1
end

function IEX_FreeKits_RaceName(race) return RACES[race] end
function IEX_FreeKits_ClassRow(cls) return CLASS_ROWS[cls] end

-- KITLIST rows of the class (row name `classRow`), the file of `raceName` first then every other KITTABLE column.
-- 0 (no kit) comes first when any file lists it. Rows only, in order, without duplicates.
function IEX_FreeKits_Rows(classRow, raceName)
	local kitTable = load2DA('KITTABLE')
	local out, seen = {}, {}
	if not kitTable or not classRow then return out end
	local files = {}
	local function addFile(file)
		if file and file ~= '' and file ~= kitTable:getDefault() then files[#files + 1] = file end
	end
	if raceName then addFile(kitTable:getAtLabels(raceName, classRow)) end
	local cols = kitTable:getDimensions()
	for x = 0, cols - 1 do
		local label = kitTable:getColumnLabel(x)
		if label ~= raceName then addFile(kitTable:getAtLabels(label, classRow)) end
	end
	local rows = {}
	for _, file in ipairs(files) do
		local k = load2DA(file)
		if k then
			local _, n = k:getDimensions()
			for y = 0, n - 1 do
				local row = tonumber(k:getAtPoint(0, y))
				if row and row >= 0 and not seen[row] then
					seen[row] = true
					rows[#rows + 1] = row
				end
			end
		end
	end
	if seen[0] then out[1] = 0 end
	for _, row in ipairs(rows) do if row ~= 0 then out[#out + 1] = row end end
	return out
end

-- Rebuilds chargen.kit for class `cls` (CLASS.IDS) and race `race` (RACE.IDS), as the engine builds it: entries
-- {id = KITLIST row, name = strref, desc = strref}; on the alignment step (`alignment` given) a kit is kept only when
-- ALIGNMNT.2DA allows it. Sets currentChargenKit to the creature's kit (`kit`, its kit value) when it is listed.
-- Returns the number of entries, or nil to keep the engine's list.
function IEX_FreeKits_Rebuild(cls, race, alignment, kit)
	if not IEX_FreeKits_On() or type(chargen) ~= 'table' then return nil end
	local classRow = CLASS_ROWS[cls]
	local kitList, clastext = load2DA('KITLIST'), load2DA('CLASTEXT')
	if not classRow or not kitList or not clastext then return nil end
	local rows = IEX_FreeKits_Rows(classRow, RACES[race])
	if #rows == 0 then return nil end
	local align = alignment and ALIGNMENTS[alignment]
	local alignTable = align and load2DA('ALIGNMNT')
	local list, current = {}, nil
	for _, row in ipairs(rows) do
		local keep = true
		if row > 0 and alignTable then
			keep = tonumber(alignTable:getAtLabels(align, kitList:getAtPoint(0, row))) ~= 0
		end
		if keep then
			local entry
			if row == 0 then
				entry = { id = 0, name = tonumber(clastext:getAtLabels('MIXED', classRow)) or -1,
					desc = tonumber(clastext:getAtLabels('DESCSTR', classRow)) or -1 }
				if kit == 0x4000 then current = #list + 1 end
			else
				-- KITLIST columns (ruletables.h:504-509): 0 ROWNAME, 1 LOWER, 3 HELP, 8 KITIDS (hex).
				entry = { id = row, name = tonumber(kitList:getAtPoint(1, row)) or -1,
					desc = tonumber(kitList:getAtPoint(3, row)) or -1 }
				local cell = kitList:getAtPoint(8, row)
				local ids = tonumber(cell) or tonumber(cell, 16)
				if kit and ids == kit then current = #list + 1 end
			end
			list[#list + 1] = entry
		end
	end
	chargen.kit = list
	if current then currentChargenKit = current end
	return #list
end
