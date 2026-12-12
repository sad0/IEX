-- Action bar listeners of mods for the parts of a multiclass (docs/ACTIONBAR.md, "Mods' class bar listeners").
--
-- Mods give buttons per class bar and kit through EEex_Actionbar_AddListener: Shadow Magic puts Stealth in slot 5 of
-- the mage bar (state 1) when getActiveStats().m_nKit is Shadow Adept or Shadow Disciple, Artisan's Kitpack and
-- Tactics Remix do the same for their kits. Two kinds of creatures never matched those tests:
--   - an IEX class: the engine gives it the controlled creature bar (state 112, IEX builds its buttons in
--     lua/IEX_MulticlassUI.lua), so no listener sees the bar of its parts;
--   - a part's kit kept outside the CRE header (LOCALS IEXMCKIT2 / IEXMCKIT3, IEX Free Kits on any multiclass): the
--     engine's m_nKit is the CRE kit only.
-- For those, IEX runs the mods' listeners once per part, with that part's single class bar (state, button kinds)
-- and that part's kit in m_nKit (and in the CRE kit words), then puts everything back. The buttons a listener adds
-- go to the creature's real bar; a class button a listener takes away (Tactics Remix: Turn Undead of the paladin)
-- goes away only if no other part's bar has it. The game's rules and the bars of every other creature are unchanged.

local P = IEX_ActionbarParts or {}
IEX_ActionbarParts = P

local NONE = 100
-- The single class bars (CInfButtonArray::SetState), by state. A class's
-- state is its CLASS.IDS value, except the sorcerer (19), who has the mage bar (state 1).
local BARS = {
	[1] = { [0] = 5, 27, 28, 24, 25, 26, 3, 14, 21, 22, 23, 10 },     -- mage
	[2] = { [0] = 5, 27, 28, 29, 30, 7, 100, 14, 21, 22, 23, 10 },    -- fighter
	[3] = { [0] = 5, 27, 28, 13, 24, 25, 3, 14, 21, 22, 23, 10 },     -- cleric
	[4] = { [0] = 5, 27, 28, 4, 12, 11, 100, 14, 21, 22, 23, 10 },    -- thief
	[5] = { [0] = 5, 27, 28, 2, 12, 24, 3, 14, 21, 22, 23, 10 },      -- bard
	[6] = { [0] = 5, 27, 28, 29, 7, 13, 3, 14, 21, 22, 23, 10 },      -- paladin
	[11] = { [0] = 5, 27, 28, 24, 25, 26, 3, 14, 21, 22, 23, 10 },    -- druid
	[12] = { [0] = 5, 27, 28, 29, 7, 11, 3, 14, 21, 22, 23, 10 },     -- ranger
	[20] = { [0] = 5, 27, 28, 29, 7, 4, 11, 14, 21, 22, 23, 10 },     -- monk
	[21] = { [0] = 5, 27, 28, 2, 4, 24, 3, 14, 21, 22, 23, 10 },      -- shaman
}
local STATE_OF_CLASS = { [1] = 1, [2] = 2, [3] = 3, [4] = 4, [5] = 5, [6] = 6, [11] = 11, [12] = 12, [19] = 1,
	[20] = 20, [21] = 21 }
local KIT_TRUECLASS = 0x4000
-- The engine's multiclass bars: state = CLASS.IDS value (7-10, 13-18).
local GAME_MULTI = { [7] = true, [8] = true, [9] = true, [10] = true, [13] = true, [14] = true, [15] = true,
	[16] = true, [17] = true, [18] = true }

P.BARS = BARS
P.STATE_OF_CLASS = STATE_OF_CLASS
P.internal = P.internal or {}  -- IEX's own action bar listeners: never run again by a part pass

-- Listeners IEX registers itself (they build the bars this file feeds).
function IEXAP_MarkInternal(fn) if fn then P.internal[fn] = true end end

local function log(msg) if IEX_Log then IEX_Log('[actionbar parts] ' .. msg) end end

-- --- pure logic (host tested: tools/actionbar/test_actionbar_parts.lua) ---

-- What one part's pass changed: `before` and `after` are the 12 kinds (0-11) of that part's bar before and after the
-- listeners. Returns added kinds (in slot order) and taken kinds (kind -> true).
function IEXAP_Diff(before, after)
	local added, taken = {}, {}
	for i = 0, 11 do
		local old, new = before[i], after[i]
		if new ~= old then
			if new ~= nil and new ~= NONE then added[#added + 1] = new end
			if old ~= nil and old ~= NONE then taken[old] = true end
		end
	end
	return added, taken
end

-- Merges the passes of all parts: `passes` = { {class, added, taken}, ... }. A kind taken by a part stays when an
-- other part's own bar has it, or a listener added it for any part. Returns add (list, no duplicates) and
-- remove (kind -> true).
function IEXAP_Merge(passes)
	local add, seen, remove = {}, {}, {}
	for _, p in ipairs(passes) do
		for _, k in ipairs(p.added) do
			if not seen[k] then seen[k] = true add[#add + 1] = k end
		end
	end
	for _, p in ipairs(passes) do
		for k in pairs(p.taken) do
			local kept = seen[k]
			for _, q in ipairs(passes) do
				if q ~= p and not kept then
					local bar = BARS[STATE_OF_CLASS[q.class] or q.class]
					for i = 0, 11 do if bar and bar[i] == k then kept = true break end end
				end
			end
			if not kept then remove[k] = true end
		end
	end
	return add, remove
end

-- Puts kinds `add` that a bar (0-11) does not show yet in its empty slots, then in quick item slots 3 and 2 (10, 9),
-- the place IEX gives class buttons that do not fit (lua/IEX_MulticlassUI.lua). Returns the new bar.
function IEXAP_AddToBar(bar, add)
	local out, shown = {}, {}
	for i = 0, 11 do out[i] = bar[i] shown[bar[i]] = true end
	local free = {}
	for i = 1, 6 do if out[i] == NONE then free[#free + 1] = i end end
	free[#free + 1] = 10
	free[#free + 1] = 9
	local f = 1
	for _, k in ipairs(add) do
		if not shown[k] and free[f] then
			out[free[f]] = k
			shown[k] = true
			f = f + 1
		end
	end
	return out
end

-- --- engine side ---

local function trySet(obj, field, value)
	return pcall(function() obj[field] = value end)
end
local function tryGet(obj, field)
	local ok, v = pcall(function() return obj[field] end)
	if ok then return v end
end

-- While fn runs, the creature's kit is `kit` (m_nKit of both stat blocks and the CRE kit words); put back after,
-- also when fn fails.
local function withKit(sprite, kit, fn)
	local d, t, base = tryGet(sprite, 'm_derivedStats'), tryGet(sprite, 'm_tempStats'), tryGet(sprite, 'm_baseStats')
	local saved = {
		d = d and tryGet(d, 'm_nKit'), t = t and tryGet(t, 'm_nKit'),
		hi = base and tryGet(base, 'm_mageSpecUpperWord'), lo = base and tryGet(base, 'm_mageSpecialization'),
	}
	if kit and kit ~= saved.d then
		if d then trySet(d, 'm_nKit', kit) end
		if t then trySet(t, 'm_nKit', kit) end
		if base then
			trySet(base, 'm_mageSpecUpperWord', math.floor(kit / 0x10000) % 0x10000)
			trySet(base, 'm_mageSpecialization', kit % 0x10000)
		end
	end
	local ok, err = pcall(fn)
	if d and saved.d then trySet(d, 'm_nKit', saved.d) end
	if t and saved.t then trySet(t, 'm_nKit', saved.t) end
	if base and saved.hi then trySet(base, 'm_mageSpecUpperWord', saved.hi) end
	if base and saved.lo then trySet(base, 'm_mageSpecialization', saved.lo) end
	if not ok then error(err, 0) end
end

-- Runs the mods' action bar listeners (not IEX's own) with the bar of state `state`, kinds `bar`: returns the
-- kinds after them. The real state and kinds are put back; bar state changes asked meanwhile are ignored.
local running = false
local function runListeners(array, state, bar)
	local savedState, savedTypes = array.m_nState, {}
	for i = 0, 11 do savedTypes[i] = array.m_buttonTypes:get(i) end
	local setState, restore = EEex_Actionbar_SetState, EEex_Actionbar_RestoreLastState
	EEex_Actionbar_SetState = function() end
	EEex_Actionbar_RestoreLastState = function() end
	running = true
	local after = {}
	local ok, err = pcall(function()
		array.m_nState = state
		for i = 0, 11 do array.m_buttonTypes:set(i, bar[i]) end
		local config = IEX_ActionbarConfig and IEX_ActionbarConfig(state) or (state - 1)
		local list = IEX_GetListeners('ActionbarState')
		for i = 1, #list do
			local fn = list[i]
			if not P.internal[fn] then
				local okL, errL = pcall(fn, config, state)
				if not okL then log(('listener %d, state %d: %s'):format(i, state, tostring(errL))) end
			end
		end
		for i = 0, 11 do after[i] = array.m_buttonTypes:get(i) end
	end)
	running = false
	EEex_Actionbar_SetState, EEex_Actionbar_RestoreLastState = setState, restore
	array.m_nState = savedState
	for i = 0, 11 do array.m_buttonTypes:set(i, savedTypes[i]) end
	if not ok then error(err, 0) end
	return after
end

-- The passes of the parts of `sprite` for which the mods' listeners must run: every part of an IEX class
-- (iexClass), only the parts whose kit is outside the CRE header otherwise. nil when there is none.
function IEXAP_Passes(sprite, iexClass)
	if running or not IEX_Multiclass_PartKits then return nil end
	local array = EEex_Actionbar_GetArray and EEex_Actionbar_GetArray()
	local kits = array and IEX_Multiclass_PartKits(sprite)
	if not kits then return nil end
	local creKit = tryGet(tryGet(sprite, 'm_derivedStats') or {}, 'm_nKit')
	local passes = {}
	for _, part in ipairs(kits) do
		local state = STATE_OF_CLASS[part.class]
		local own = part.kit ~= KIT_TRUECLASS and part.kit ~= creKit
		if state and BARS[state] and (iexClass or own) then
			local bar = BARS[state]
			local ok, result = pcall(function()
				local out
				withKit(sprite, part.kit, function() out = runListeners(array, state, bar) end)
				return out
			end)
			if ok and result then
				local added, taken = IEXAP_Diff(bar, result)
				passes[#passes + 1] = { class = part.class, added = added, taken = taken }
			elseif not ok then
				log('part ' .. tostring(part.class) .. ': ' .. tostring(result))
			end
		end
	end
	return #passes > 0 and passes or nil
end

-- A game multiclass whose part kits are not all in the CRE header (IEX Free Kits): the kinds the mods' listeners give
-- those parts' kits on their single class bars are added to its bar. IEX classes are handled by
-- lua/IEX_MulticlassUI.lua (IEXMC_BarButtons gets the merge).
local function onBarState(_, state)
	if running or not GAME_MULTI[state] then return end
	local sprite = EEex_Sprite_GetSelected and EEex_Sprite_GetSelected()
	if not sprite then return end
	local passes = IEXAP_Passes(sprite, false)
	if not passes then return end
	local add = IEXAP_Merge(passes)
	if #add == 0 then return end
	local array = EEex_Actionbar_GetArray()
	local bar = {}
	for i = 0, 11 do bar[i] = array.m_buttonTypes:get(i) end
	local out = IEXAP_AddToBar(bar, add)
	for i = 0, 11 do
		if out[i] ~= bar[i] then EEex_Actionbar_SetButton(i, out[i]) end
	end
end

if not P.listenerAdded and EEex_Actionbar_AddListener then
	P.listenerAdded = true
	EEex_Actionbar_AddListener(onBarState)
	IEXAP_MarkInternal(onBarState)
end
