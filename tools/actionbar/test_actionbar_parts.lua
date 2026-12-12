-- Host test of lua/IEX_ActionbarParts.lua (+ its use by lua/IEX_MulticlassUI.lua's bar) with a stubbed action bar,
-- creature and mods' listeners modelled on Shadow Magic (m_c0sas1.lua: Stealth in slot 5 of the mage bar for the
-- Shadow Adept / Shadow Disciple kits) and Tactics Remix (Turn Undead of the paladin replaced by a quick spell).
-- Run from the repository root: lua tools/actionbar/test_actionbar_parts.lua
local fails = 0
local function check(cond, what) if not cond then fails = fails + 1 print('FAIL ' .. what) end end
local function str(bar) local t = {} for i = 0, 11 do t[#t + 1] = bar[i] end return table.concat(t, ' ') end

-- engine stubs
local types = {}
local array = { m_nState = 112, m_buttonTypes = {
	get = function(_, i) return types[i] end, set = function(_, i, v) types[i] = v end } }
function EEex_Actionbar_GetArray() return array end
local inListeners = false
function EEex_Actionbar_SetButton(i, v) types[i] = v end
local stateCalls = 0
function EEex_Actionbar_SetState() stateCalls = stateCalls + 1 end
function EEex_Actionbar_RestoreLastState() stateCalls = stateCalls + 1 end
local CONFIG = { [112] = 29 }
function IEX_ActionbarConfig(state) if state >= 1 and state <= 18 then return state - 1 end return CONFIG[state] or -1 end
IEX_Listeners = {}
function IEX_GetListeners(e) IEX_Listeners[e] = IEX_Listeners[e] or {} return IEX_Listeners[e] end
function EEex_Actionbar_AddListener(fn) local l = IEX_GetListeners('ActionbarState') l[#l + 1] = fn end
local function dispatch(state)
	array.m_nState = state
	local l = IEX_GetListeners('ActionbarState')
	for i = 1, #l do
		local ok, err = pcall(l[i], IEX_ActionbarConfig(state), state)
		if not ok then print('listener error: ' .. tostring(err)) end
	end
end
function IEX_Log(msg) print(msg) end

local SHADOW_ADEPT, SHADOW_DISCIPLE, SHADOWDANCER = 0x4131, 0x4132, 0x4021  -- KIT.IDS values (m_nKit format)
local sprite = { m_typeAI = { m_Class = 200 }, m_useDerivedStats = 1,
	m_derivedStats = { m_nKit = 0x4000 }, m_tempStats = { m_nKit = 0x4000 },
	m_baseStats = { m_mageSpecUpperWord = 0x4000, m_mageSpecialization = 0 } }
function EEex_Sprite_GetSelected() return sprite end
function EEex_GameObject_GetSelected() return sprite end
function sprite.getActiveStats(s) return s.m_derivedStats end
local partKits = {}
local subClasses = { [200] = { 2, 19, name = 'FIGHTER_SORCERER' }, [201] = { 6, 4, name = 'PALADIN_THIEF' } }
function IEX_Multiclass_SubClasses(cls) return subClasses[cls] end
function IEX_Multiclass_PartKits(s) return partKits[s.m_typeAI.m_Class] end
-- IEX_MulticlassUI.lua needs only these at load for its bar part
function EEex_Menu_AddMainFileLoadedListener() end

dofile('lua/IEX_ActionbarParts.lua')
dofile('lua/IEX_MulticlassUI.lua')

-- mods' listeners, registered after IEX's (M_*.lua files run later)
local seenKit = {}
local function shadowMagic(config, state)
	local kit = EEex_GameObject_GetSelected():getActiveStats().m_nKit
	seenKit[#seenKit + 1] = state .. ':' .. kit
	if state == 1 and (kit == SHADOW_ADEPT or kit == SHADOW_DISCIPLE) then
		EEex_Actionbar_SetButton(5, 11)
	end
end
local function tacticsPaladin(config, state)
	if state == 6 then EEex_Actionbar_SetButton(5, 24) end
end
local function restless(config, state)
	-- a listener that asks for a state change (Bubb's Spell Menu restores the last state): ignored in a part pass
	if state == 1 then EEex_Actionbar_RestoreLastState() end
end
EEex_Actionbar_AddListener(shadowMagic)
EEex_Actionbar_AddListener(tacticsPaladin)
EEex_Actionbar_AddListener(restless)

-- pure functions
local add, taken = IEXAP_Diff({ [0] = 5, 27, 28, 24, 25, 26, 3, 14, 21, 22, 23, 10 },
	{ [0] = 5, 27, 28, 24, 25, 11, 3, 14, 21, 22, 23, 10 })
check(#add == 1 and add[1] == 11 and taken[26], 'diff: stealth added, quick spell 3 taken')
local a, r = IEXAP_Merge({ { class = 6, added = { 24 }, taken = { [13] = true } }, { class = 4, added = {}, taken = {} } })
check(a[1] == 24 and r[13], 'merge: turn undead goes when no other part has it')
a, r = IEXAP_Merge({ { class = 6, added = {}, taken = { [13] = true } }, { class = 3, added = {}, taken = {} } })
check(not r[13], 'merge: turn undead kept, the cleric part has it')
check(str(IEXAP_AddToBar({ [0] = 5, 27, 28, 4, 12, 11, 100, 14, 21, 22, 23, 10 }, { 13, 4 })) ==
	'5 27 28 4 12 11 13 14 21 22 23 10', 'add to bar: empty slot first, a shown kind is skipped')
check(str(IEXAP_AddToBar({ [0] = 5, 27, 28, 4, 12, 11, 3, 14, 21, 22, 23, 10 }, { 13, 2 })) ==
	'5 27 28 4 12 11 3 14 21 2 13 10', 'add to bar: then quick items 3 and 2')

-- IEX fighter/sorcerer, Shadow Disciple kit on the sorcerer part (kept in IEXMCKIT2: not the CRE kit)
partKits[200] = { { class = 2, kit = 0x4000 }, { class = 19, kit = SHADOW_DISCIPLE } }
dispatch(112)
check(str(types) == '5 27 28 11 24 25 3 14 21 22 23 10', 'F/Sorc Shadow Disciple gets Stealth: ' .. str(types))
check(array.m_nState == 112, 'state back to 112')
check(sprite.m_derivedStats.m_nKit == 0x4000 and sprite.m_tempStats.m_nKit == 0x4000
	and sprite.m_baseStats.m_mageSpecUpperWord == 0x4000 and sprite.m_baseStats.m_mageSpecialization == 0,
	'kit put back')
check(stateCalls == 0, 'state changes asked in a part pass are ignored: ' .. stateCalls)
local sawPart = false
for _, s in ipairs(seenKit) do if s == '1:' .. SHADOW_DISCIPLE then sawPart = true end end
check(sawPart, 'Shadow Magic saw the mage bar with the part kit')
check(EEex_Actionbar_SetState ~= nil and EEex_Actionbar_RestoreLastState ~= nil, 'state functions put back')

-- same class, no kit: plain IEX bar
partKits[200] = { { class = 2, kit = 0x4000 }, { class = 19, kit = 0x4000 } }
dispatch(112)
check(str(types) == '5 27 28 24 25 29 3 14 21 22 23 10',
	'F/Sorc without kit: unchanged IEX bar: ' .. str(types))

-- IEX paladin/thief: Tactics Remix takes Turn Undead (only the paladin bar has it)
sprite.m_typeAI.m_Class = 201
partKits[201] = { { class = 6, kit = 0x4000 }, { class = 4, kit = 0x4000 } }
dispatch(112)
check(str(types) == '5 27 28 4 12 11 3 14 21 22 23 10',
	'paladin/thief: no turn undead: ' .. str(types))

-- engine fighter/thief (state 9), Shadowdancer on the thief part outside the CRE header: a listener for the thief
-- bar's kit adds its button to the real bar; the CRE-kit part runs no extra pass
local function sdListener(config, state)
	if state == 4 and EEex_GameObject_GetSelected():getActiveStats().m_nKit == SHADOWDANCER then
		EEex_Actionbar_SetButton(6, 13)
	end
end
EEex_Actionbar_AddListener(sdListener)
sprite.m_typeAI.m_Class = 9
partKits[9] = { { class = 2, kit = 0x4000 }, { class = 4, kit = SHADOWDANCER } }
for i, k in ipairs({ 5, 27, 28, 4, 12, 11, 100, 14, 21, 22, 23, 10 }) do types[i - 1] = k end
dispatch(9)
check(str(types) == '5 27 28 4 12 11 13 14 21 22 23 10', 'engine F/T with Shadowdancer part: button added: ' .. str(types))
-- the same creature with that kit in the CRE header: the engine's own pass covers it, nothing added
sprite.m_derivedStats.m_nKit = SHADOWDANCER
for i, k in ipairs({ 5, 27, 28, 4, 12, 11, 100, 14, 21, 22, 23, 10 }) do types[i - 1] = k end
dispatch(9)
check(str(types) == '5 27 28 4 12 11 100 14 21 22 23 10', 'CRE kit: no extra pass: ' .. str(types))
sprite.m_derivedStats.m_nKit = 0x4000

-- a single class creature: no part kits, nothing happens
sprite.m_typeAI.m_Class = 1
for i, k in ipairs({ 5, 27, 28, 24, 25, 26, 3, 14, 21, 22, 23, 10 }) do types[i - 1] = k end
dispatch(1)
check(str(types) == '5 27 28 24 25 26 3 14 21 22 23 10', 'single class mage untouched: ' .. str(types))

if fails > 0 then
	print(('actionbar parts: %d check(s) failed'):format(fails))
	os.exit(1)
end
print('actionbar parts: all checks passed')
