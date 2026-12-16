-- EEex's module switches (EEex_Modules) and the EEex.ini file mods write (src/core/settings.cpp reads it into
-- IEX_Settings.eeexIni, lowercase section / key names).
--
-- Under EEex 1.3.1, EEex_Modules lists its 8 modules with true / false (difftest 2026-10-29: all false in a game
-- whose EEex.ini says [Empty Container Module] Enable=1: EEex.ini is read by EEex's installer, the modules are
-- chosen at install, into override/EEex_Modules.lua, which mods patch: Infinity UI++ turns B3Scale on, High Power
-- B3Invis). IEX reads both at every start (src/core/settings.cpp; the .lua file is parsed, never run): a module is
-- on when EEex.ini enables it or override/EEex_Modules.lua sets it to true. IEX installs its own
-- override/EEex_Modules.lua (all false) when none exists, so those mods find the line they patch.

EEex_Modules = EEex_Modules or {}
local MODULES = {
	{ 'B3AttackInfo', 'attack info module' },
	{ 'B3EffMen', 'effect menu module' },
	{ 'B3EmptyContainer', 'empty container module' },
	{ 'B3Hotkey', 'hotkey module' },
	{ 'B3Invis', 'invisibility module' },
	{ 'B3Scale', 'scale module' },
	{ 'B3TimeStep', 'time step module' },
	{ 'B3Timer', 'timer module' },
}
-- Modules IEX implements (lua/IEX_Modules.lua): name -> true.
IEX_ModulesAvailableNames = { B3EmptyContainer = true, B3TimeStep = true, B3Timer = true, B3EffMen = true,
	B3AttackInfo = true, B3Scale = true, B3Hotkey = true, B3Invis = true }
IEX_ModulesAvailable = IEX_ModulesAvailable or {}

-- A module is switched on by EEex.ini [<section>] Enable=1 or by `["<name>"] = true` in override/EEex_Modules.lua.
function IEX_ModuleEnabled(name, section)
	local ini = IEX_Settings and IEX_Settings.eeexIni
	local s = type(ini) == 'table' and section and ini[section]
	if type(s) == 'table' and tonumber(s.enable) == 1 then return true end
	local lua = IEX_Settings and IEX_Settings.modulesLua
	return type(lua) == 'table' and lua[name] == true
end

for _, m in ipairs(MODULES) do
	local name, section = m[1], m[2]
	if EEex_Modules[name] == nil then EEex_Modules[name] = false end
	-- the modules IEX has set their own entry when they start (IEX_Modules.lua)
	if IEX_ModuleEnabled(name, section) and not IEX_ModulesAvailableNames[name] and IEX_Log then
		IEX_Log('EEex.ini / EEex_Modules.lua enables the ' .. section .. ' (' .. name .. '): not available in IEX, ignored')
	end
end
