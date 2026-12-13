--[[
EEex_Sprite_IterateSelectedIDs / EEex_GameObject_IterateSelectedIDs (Skills and Abilities Barbarian, M_MOBBR.lua):
tools/morpheus/run_sel.sh / run_sel_wine.sh. Our own code. Loads the "CAREER" save, compares the iterator with
EEex_Sprite_GetAllSelectedIDs and runs the Barbarian's `sole` test (copied from M_MOBBR.lua, S&A main 344dbb7). With
S&A #492 installed (SEL_KIT / SEL_RAGE from override/M_MOBBR.lua), Player1 becomes a Barbarian: at level 15, alone
selected, SPCL152 offers the rage choice (opcode 214) instead of raging; the choice MOBBRAGN rages; level 14 rages at
once. Output IEX/wl_out.txt, status IEX/wl_status.txt.
--]]
SEL = SEL or {}
local S = SEL
S.lines, S.passes, S.fails = S.lines or {}, S.passes or 0, S.fails or 0
S.state = S.state or 'boot'
local function writeFile(name, text) if IEX_WriteFile then return IEX_WriteFile(name, text) end return false end
function S.status(s)
	if IEX_Log then pcall(IEX_Log, '[SEL] ' .. tostring(s)) end
	pcall(writeFile, 'wl_status.txt', tostring(s) .. '\n')
end
local function out(s) S.lines[#S.lines + 1] = s pcall(IEX_Log, '[SEL] ' .. s) pcall(writeFile, 'wl_out.txt', table.concat(S.lines, '\n') .. '\n') end
local function check(what, ok, detail)
	if ok then S.passes = S.passes + 1 else S.fails = S.fails + 1 end
	out((ok and 'PASS ' or 'FAIL ') .. what .. (detail and (' (' .. tostring(detail) .. ')') or ''))
end
local function P(i) return EEex_Sprite_GetInPortrait(i) end

-- M_MOBBR.lua `sole`, verbatim
local function sole(s)
    if s:getPortraitIndex()<0 then return false end
    local n,match=0,false
    EEex_Sprite_IterateSelectedIDs(function(id) n=n+1;match=id==s.m_id end)
    return n==1 and match
end

local function collect(iter, stopAfter)
	local ids = {}
	iter(function(id) ids[#ids + 1] = id return stopAfter and #ids >= stopAfter end)
	return ids
end
local function same(a, b)
	if #a ~= #b then return false end
	for i = 1, #a do if a[i] ~= b[i] then return false end end
	return true
end
local function list(t) local r = {} for i, v in ipairs(t) do r[i] = tostring(v) end return '{' .. table.concat(r, ',') .. '}' end

local function rageOn(sp)
	local found = false
	EEex_Utility_IterateCPtrList(sp.m_timedEffectList, function(e)
		if e.m_done ~= true and e.m_done ~= 1 and e.m_sourceRes:get():upper() == 'MOBBRGC' then found = true return true end
	end)
	return found
end
local function cast(sp, res)
	EEex_GameObject_ApplyEffect(sp, { effectID = 146, durationType = 1, res = res, dwFlags = 1, effectAmount = 15,
		sourceID = sp.m_id, sourceTarget = sp.m_id })
end
local function endRage(sp)
	for _, res in ipairs({ 'MOBBRGC', 'MOBBEND', 'MOBBRLR' }) do
		EEex_GameObject_ApplyEffect(sp, { effectID = 321, res = res, durationType = 1, sourceID = sp.m_id, sourceTarget = sp.m_id })
	end
end
local function barbarian(sp, level)
	for _, f in ipairs({ 'm_typeAI', 'm_liveTypeAI', 'm_startTypeAI' }) do pcall(function() sp[f].m_Class = 2 end) end
	local b = sp.m_baseStats
	b.m_level1, b.m_level2, b.m_level3 = level, 0, 0
	b.m_mageSpecUpperWord, b.m_mageSpecialization = math.floor(SEL_KIT / 65536), SEL_KIT % 65536
	b.m_CONBase = 18
end

-- Steps run one per F12 tick in the world; each returns true when done.
local STEPS
STEPS = {
	-- the whole party is selected after loading: check the iterator on it, then select Player1 alone (a portrait click)
	function()
		local all = EEex_Sprite_GetAllSelectedIDs()
		out('selected at load ' .. list(all))
		check('ids equal GetAllSelectedIDs (as loaded)', same(collect(EEex_Sprite_IterateSelectedIDs), all), list(collect(EEex_Sprite_IterateSelectedIDs)))
		if #all >= 2 then
			check('truthy return stops after one', #collect(EEex_Sprite_IterateSelectedIDs, 1) == 1)
			check('M_MOBBR.lua sole() false with several selected', not sole(P(0)))
		end
		if SEL_NOCLICK then out('SEL_NOCLICK: no portrait click') return 'end' end
		out('portrait click: Player1')
		local ok, err = pcall(Infinity_OnPortraitLClick, 0)
		if not ok then out('Infinity_OnPortraitLClick: ' .. tostring(err)) end
		return true
	end,
	function()
		check('EEex_Sprite_IterateSelectedIDs is a function', type(EEex_Sprite_IterateSelectedIDs) == 'function', type(EEex_Sprite_IterateSelectedIDs))
		check('EEex_GameObject_IterateSelectedIDs is a function', type(EEex_GameObject_IterateSelectedIDs) == 'function', type(EEex_GameObject_IterateSelectedIDs))
		local n = 0
		for i = 0, 5 do if P(i) then n = n + 1 end end
		local all = EEex_Sprite_GetAllSelectedIDs()
		out(('party size %d, selected %s, Player1 id %s'):format(n, list(all), tostring(P(0).m_id)))
		check('ids equal GetAllSelectedIDs', same(collect(EEex_Sprite_IterateSelectedIDs), all), list(collect(EEex_Sprite_IterateSelectedIDs)))
		check('GameObject alias gives the same ids', same(collect(EEex_GameObject_IterateSelectedIDs), all))
		check('Player1 alone selected (portrait click)', #all == 1 and all[1] == P(0).m_id, list(all))
		check('M_MOBBR.lua sole() true for Player1 alone', sole(P(0)) == true, tostring(sole(P(0))))
		if not (MOBBR and SEL_KIT) then out('Barbarian (S&A 492) not installed: no rage cases') return 'end' end
		out(('Barbarian kit %s, rage state %s'):format(tostring(SEL_KIT), tostring(SEL_RAGE)))
		return true
	end,
	-- level 15, alone selected: SPCL152 opens the rage choice (opcode 214, MOBBRSEL) instead of raging
	function() barbarian(P(0), 15) endRage(P(0)) S.bar = EEex_Actionbar_GetState() cast(P(0), 'SPCL152') S.t = 0 return true end,
	function()
		S.t = S.t + 1
		if S.t < 4 then return false end
		local st = EEex_Actionbar_GetState()
		out(('L15 alone: action bar state %s -> %s, rage %s, MOBBR level %s'):format(tostring(S.bar), tostring(st), tostring(rageOn(P(0))), tostring(MOBBR.level(P(0)))))
		check('L15 alone: no rage yet (the choice is offered)', not rageOn(P(0)))
		check('L15 alone: the action bar shows the choice (state changed)', st ~= S.bar, tostring(st))
		return true
	end,
	-- the choice "Rage" (MOBBRSEL row RAGE = MOBBRAGN): rage starts
	function() cast(P(0), 'MOBBRAGN') S.t = 0 return true end,
	function()
		S.t = S.t + 1
		if S.t < 4 then return false end
		check('choice RAGE (MOBBRAGN): rage starts', rageOn(P(0)))
		pcall(EEex_Actionbar_RestoreLastState)
		return true
	end,
	-- control: level 14 rages at once (no choice below 15)
	function() endRage(P(0)) barbarian(P(0), 14) S.t = 0 return true end,
	function() S.t = S.t + 1 if S.t < 3 then return false end S.bar = EEex_Actionbar_GetState() cast(P(0), 'SPCL152') S.t = 0 return true end,
	function()
		S.t = S.t + 1
		if S.t < 4 then return false end
		check('L14 control: SPCL152 rages at once', rageOn(P(0)))
		return true
	end,
}

local function runStep()
	S.si = S.si or 1
	local step = STEPS[S.si]
	local r = step and step()
	if r == 'end' or (r and S.si >= #STEPS) or not step then
		S.state = 'done'
		S.status('DONE ' .. S.passes .. ' pass ' .. S.fails .. ' fail')
	elseif r then
		S.si = S.si + 1
	end
end

local function inWorld()
	local ok, r = pcall(function() return P(0) ~= nil and e:GetActiveEngine() == worldScreen end)
	return ok and r
end

local function onKey()
	if S.state == 'done' then return end
	if S.state == 'boot' then
		-- let the start-up finish first (the mods' M_*.lua files and their hooks): under Wine the first F12 can come
		-- before them, and a save loaded that early crashed the engine (game+0x3edf65)
		S.boot = (S.boot or 0) + 1
		if S.boot < 6 then return end
		S.state = 'loadscreen'
		S.status('opening load screen - keys')
		startEngine:OnLoadGameButtonClick()
	elseif S.state == 'loadscreen' then
		for _, f in ipairs(gameSaves and gameSaves.files or {}) do
			local label = tostring(f.slotName or '') .. '|' .. tostring(f.fileName or '')
			if label:find('CAREER', 1, true) then
				S.state = 'loading'
				S.status('loading ' .. tostring(f.fileName) .. ' - keys')
				loadScreen:LoadGame(f.fileName)
				return
			end
		end
		S.status('save not found')
	elseif S.state == 'loading' and inWorld() then
		S.state, S.wait = 'world', 0
		S.status('world - keys')
	elseif S.state == 'world' then
		S.wait = S.wait + 1
		if S.wait < 8 then return end
		local ok, err = pcall(runStep)
		if not ok then check('step ' .. tostring(S.si) .. ' ran', false, err) S.state = 'done' S.status('DONE ' .. S.passes .. ' pass ' .. S.fails .. ' fail') end
	end
end

pcall(EEex_Key_AddPressedListener, function(key)
	if key ~= EEex_Key_GetFromName('F12') then return end
	local ok, err = pcall(onKey)
	if not ok then out('key step error: ' .. tostring(err)) end
end)
pcall(EEex_Menu_AddMainFileLoadedListener, function() if S.state == 'boot' then S.status('main file loaded - keys') end end)
S.status('probe loaded')
