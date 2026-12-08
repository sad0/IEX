-- Free rules (docs/FREE_KITS.md, "Free rules"): options of the multiclass module, all off by default (IEX does not
-- change the game's rules unless asked). Baldur.lua [IEX]:
--   'Multiclass Races' = 1     (Free Races)  every CLSRCREQ.2DA cell allows the race: every race takes every class,
--                                            vanilla multiclass and kit, and may dual-class (row DUALCLASS)
--   'No Ability Minimums' = 1               creation minimums (ABRACERQ / ABCLASRQ MIN_ columns) become 3, dual-class
--                                            minimums (ABDCSCRQ / ABDCDSRQ) 0
--   'No Alignment Limits' = 1               every ALIGNMNT.2DA cell allows the alignment
--   'No Reputation Fall' = 1                paladins and rangers no longer fall when the reputation drops: every
--                                            FALLEN.2DA cell answers 0 (CGameSprite::CheckReputation asks
--                                            CRuleTables::CanFall; story falls, RemovePaladinHood / RemoveRangerHood
--                                            in scripts and dialogs, are unchanged)
-- The engine's tables get these answers in src/core/free_kits.cpp (FreeRulesCell, hook of C2DArray::GetAt); 2DA files
-- read from Lua (EEex_Resource_Load2DA, which IEX parses itself) get the same answers (Array2DA:getAtLabels, lua/EEex_Resource.lua), so
-- IEX's own screens (multiclass, dual-class) follow the same rules.

local function opt(name)
	return IEX_Multiclass_GetOption ~= nil and IEX_Multiclass_GetOption(name) == 1
end

function IEX_FreeRules_Races() return opt('races') end
function IEX_FreeRules_Minimums() return opt('minimums') end
function IEX_FreeRules_Alignment() return opt('alignment') end
function IEX_FreeRules_Fall() return opt('fall') end

-- The answer of the free rules for cell (column, row) of table `res` (upper case), nil to keep the file's.
function IEX_FreeRules_Cell(res, column, row)
	res = string.upper(tostring(res))
	if res == 'CLSRCREQ' then
		return IEX_FreeRules_Races() and '1' or nil
	elseif res == 'FALLEN' then
		return IEX_FreeRules_Fall() and '0' or nil
	elseif res == 'ALIGNMNT' then
		return IEX_FreeRules_Alignment() and '1' or nil
	elseif res == 'ABRACERQ' or res == 'ABCLASRQ' or res == 'ABDCSCRQ' or res == 'ABDCDSRQ' then
		if not IEX_FreeRules_Minimums() or string.sub(string.upper(tostring(column)), 1, 4) ~= 'MIN_' then return nil end
		return (res == 'ABRACERQ' or res == 'ABCLASRQ') and '3' or '0'
	end
	return nil
end
