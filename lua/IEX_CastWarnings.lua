-- Cast Warnings (docs/CAST_WARNINGS.md, IEX issue #13, requested by Endarire). Off by default.
--
-- When a creature starts to cast a spell, a line "Casting <spell name>..." of that creature goes into the combat log,
-- at the first tick of the cast (the castStart hook point, src/core/casting.cpp: CGameSprite::Spell / SpellPoint,
-- just before the casting graphics and the SPL casting features). It gives the player the time of the casting
-- animation to react, as Tweaks Anthology's "Explicit Cast Warnings" component does with a display-string effect
-- written into each spell file; IEX does it at run time, so it also covers the spells of every mod installed later.
--
--   Baldur.lua [IEX] 'Cast Warnings'              0 off (default), 1 on
--   Baldur.lua [IEX] 'Cast Warnings All Innates'  0 (default): innate abilities only when they carry the name of a
--                                                 wizard or priest spell (a dragon's or a mod's innate Fireball);
--                                                 1: every innate ability, kit and racial abilities included
--
-- Which casts: wizard (SPL type 1) and priest (type 2) spells; innate (type 4) spells as above. Spells of type 0 and
-- 3 (special, psionic: traps, cutscene and internal spells) never. The caster must be in the area on screen and not
-- invisible. Spells that already show such a line themselves (a display-string effect, opcode 139, among their
-- casting features: Tweaks Anthology's component, OlvynSpells) are skipped, so the line never shows twice.
-- Not covered: ForceSpell / ReallyForceSpell (scripts, cutscenes) and spells cast from items (UseItem).

IEXCastWarnings = IEXCastWarnings or {}
local W = IEXCastWarnings

local TYPE_WIZARD, TYPE_PRIEST, TYPE_INNATE = 1, 2, 4
local OP_DISPLAY_STRING = 139
local STATE_INVISIBLE = 0x10
local STATE_IMPROVED_INVISIBILITY = 0x400000
local NAME_COLOR, TEXT_COLOR = 0xBED7D7, 0xBED7D7
-- The game's Lua 5.2 has bit32; the host tests may run a 5.3+ interpreter without it.
local band = bit32 and bit32.band or load('return function(a, b) return a & b end')()

local function setting(key, default)
	if not Infinity_GetINIValue then return default end
	local ok, v = pcall(Infinity_GetINIValue, 'IEX', key, default)
	return ok and tonumber(v) or default
end

-- --- spell data (cached per game session: mods may differ between games) ---

W.spells = W.spells or {}   -- resref -> { type =, name =, own = true when it shows its own line } or false
W.names = nil               -- lower-case names of the wizard / priest spells, built at the first innate cast

local function fetchString(strref)
	if type(strref) ~= 'number' or strref <= 0 or strref >= 0xFFFFFFFF then return nil end
	local ok, s = pcall(Infinity_FetchString, strref)
	if ok and type(s) == 'string' and s ~= '' then return s end
	return nil
end

local function spellName(header)
	return fetchString(header.genericName) or fetchString(header.identifiedName)
end

-- True when one of the spell's casting features (SPL header 0x6e: first index, 0x70: count, in the effects table)
-- is a display-string effect: the spell already writes its own line at the start of the cast.
local function showsOwnLine(header)
	local base = IEX_Address(header)
	local first, count = EEex_ReadU16(base + 0x6e), EEex_ReadU16(base + 0x70)
	if count == 0 or count > 64 then return false end
	local fx = base + header.effectsOffset
	for i = first, first + count - 1 do
		if EEex_ReadU16(fx + i * 0x30) == OP_DISPLAY_STRING then return true end
	end
	return false
end

local function spellInfo(resref)
	local info = W.spells[resref]
	if info ~= nil then return info end
	info = false
	local header = EEex_Resource_Demand(resref, 'SPL')
	if header and type(header) ~= 'number' then
		local ok, own = pcall(showsOwnLine, header)
		info = { type = header.itemType, name = spellName(header), own = ok and own or false }
	end
	W.spells[resref] = info
	return info
end

-- Names of every wizard (SPWI101-SPWI999) and priest (SPPR101-SPPR799) spell, mods' spells in those slots included.
local function spellNames()
	if W.names then return W.names end
	local names = {}
	local function scan(prefix, levels)
		for level = 1, levels do
			for n = 1, 99 do
				local res = ('%s%d%02d'):format(prefix, level, n)
				local header = IEX_ResourceData and IEX_ResourceData(res, EEex_Resource_ExtToType('SPL')) and
					EEex_Resource_Demand(res, 'SPL')
				if header and type(header) ~= 'number' then
					local name = spellName(header)
					if name then names[name:lower()] = true end
				end
			end
		end
	end
	scan('SPWI', 9)
	scan('SPPR', 7)
	W.names = names
	return names
end

-- The rule: true when the cast of `info` gets a warning (pure, host-tested: tools/castwarn/test_castwarn.lua).
-- known(name) tells whether a wizard / priest spell has that name.
function IEXCastWarnings_Wanted(info, allInnates, known)
	if not info or not info.name or info.own then return false end
	if info.type == TYPE_WIZARD or info.type == TYPE_PRIEST then return true end
	if info.type ~= TYPE_INNATE then return false end
	if allInnates then return true end
	return known(info.name:lower()) == true
end

-- --- engine side ---

local function onScreen(sprite)
	local area = EEex_Area_GetVisible and EEex_Area_GetVisible()
	if not area or IEX_Address(sprite.m_pArea) ~= IEX_Address(area) then return false end
	local state = EEex_Sprite_GetState(sprite)
	if band(state, STATE_INVISIBLE + STATE_IMPROVED_INVISIBILITY) ~= 0 then return false end
	return sprite.m_bInvisible == 0
end

local function onCastStart(sprite, resref)
	if not W.on or not sprite or type(resref) ~= 'string' or resref == '' then return end
	local info = spellInfo(resref:upper())
	if not IEXCastWarnings_Wanted(info, W.allInnates, function(name) return spellNames()[name] end) then return end
	if not onScreen(sprite) then return end
	IEX_DisplayText(EEex_Sprite_GetName(sprite), 'Casting ' .. info.name .. '...', NAME_COLOR, TEXT_COLOR, -1)
end

W.listening = W.listening or false

-- Reads the options and adds the listener the first time the option is on (nothing runs per cast while it is off).
function IEXCastWarnings_Refresh()
	W.on = setting('Cast Warnings', 0) == 1
	W.allInnates = setting('Cast Warnings All Innates', 0) == 1
	if W.on and not W.listening and IEX_NativeHook_AddListener then
		local ok, why = IEX_NativeHook_AddListener('castStart', onCastStart)
		W.listening = ok and true or false
		if IEX_Log then
			IEX_Log('Cast Warnings: ' .. (ok and 'on' or ('not available: ' .. tostring(why))))
		end
	end
end

if EEex_GameState_AddInitializedListener then
	EEex_GameState_AddInitializedListener(function() pcall(IEXCastWarnings_Refresh) end)
end
-- Mods (re)write spells between games.
if IEX_AddListener then
	IEX_AddListener('GameStateDestroyed', function() W.spells = {} W.names = nil end)
end
