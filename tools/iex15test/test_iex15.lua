-- Host test (no game) of the IEX #15 Lua changes, against EEex 1.3.1's answers observed in game
-- (tools/iex15test/RESULTS.md): 2DA row iterators, cast / modal / contingency timer percentages, object search
-- line of sight and self, Area ForAll / CountAll argument order.
--   lua tools/iex15test/test_iex15.lua        (from the repository root, Lua 5.2+)
local failed, passed = 0, 0
local function check(what, got, want)
	if got == want then
		passed = passed + 1
	else
		failed = failed + 1
		print(('FAIL %s: got %s, want %s'):format(what, tostring(got), tostring(want)))
	end
end
local function pack(...) return { n = select('#', ...), ... } end
local function joined(t) local s = {} for i = 1, t.n do s[i] = tostring(t[i]) end return table.concat(s, ',') end
local function first(it, n)
	local out = {}
	for _ = 1, n do
		local r = pack(it())
		if r.n == 0 or r[1] == nil then out[#out + 1] = 'end' break end
		if type(r[1]) == 'table' then r = { n = #r[1], table.unpack(r[1]) } end
		out[#out + 1] = '(' .. joined(r) .. ')'
	end
	return table.concat(out, ' ')
end

-- --- 2DA ---
function IEX_Log() end
function IEX_ResourceText(name)
	if name == 'HAPPY' then
		return '2DA V1.0\n0\n      GOOD NEUTRAL EVIL\n1  0  0  85\n2  0  0  84\n3  0  0  83\n'
	end
end
dofile('lua/EEex_Resource.lua')
local arr = EEex_Resource_Load2DA('HAPPY')
-- EEex 1.3.1: Get2DARowColumnsIterator(arr, labelIndex, 0, 2)
check('rowColumns nil', first(EEex_Resource_Get2DARowColumnsIterator(arr, nil, 0, 2), 2), '(0,85) (0,84)')
check('rowColumns 1', first(EEex_Resource_Get2DARowColumnsIterator(arr, 1, 0, 2), 2), '(1,0,85) (2,0,84)')
check('rowColumns 2', first(EEex_Resource_Get2DARowColumnsIterator(arr, 2, 0, 2), 2), '(0,1,85) (0,2,84)')
check('rowColumns 0', first(EEex_Resource_Get2DARowColumnsIterator(arr, 0, 0, 2), 2), 'end')
check('rowColumns all rows', first(EEex_Resource_Get2DARowColumnsIterator(arr, nil, 0, 2), 5), '(0,85) (0,84) (0,83) end')
check('byLabel 1', first(EEex_Resource_Get2DARowColumnsByLabelIterator(arr, 1, 'GOOD', 'EVIL'), 2), '(1,0,85) (2,0,84)')
check('byLabel 2', first(arr:getRowColumnsByLabelIterator(2, 'GOOD', 'EVIL'), 1), '(0,1,85)')
-- Get2DARowValuesIterator(arr, includeLabel): every row, all its values
check('rowValues nil', first(EEex_Resource_Get2DARowValuesIterator(arr, nil), 2), '(0,0,85) (0,0,84)')
check('rowValues false', first(EEex_Resource_Get2DARowValuesIterator(arr, false), 1), '(0,0,85)')
check('rowValues true', first(EEex_Resource_Get2DARowValuesIterator(arr, true), 2), '(1,0,0,85) (2,0,0,84)')
check('rowValues 0', first(EEex_Resource_Get2DARowValuesIterator(arr, 0), 1), '(1,0,0,85)')
check('rowValues 2', first(arr:getRowValuesIterator(2), 1), '(1,0,0,85)')
-- Get2DARowTableIterator(arr, includeLabel)
check('rowTable nil', first(EEex_Resource_Get2DARowTableIterator(arr, nil), 2), '(0,0,85) (0,0,84)')
check('rowTable true', first(EEex_Resource_Get2DARowTableIterator(arr, true), 1), '(1,0,0,85)')
check('rowTable 1', first(arr:getRowTableIterator(1), 4), '(1,0,0,85) (2,0,0,84) (3,0,0,83) end')
check('dimensions', joined(pack(EEex_Resource_Get2DADimensions(arr))), '4,3')

-- --- timers and searches (lua/EEex_TA.lua, lua/EEex_Extras.lua) with stand-ins ---
CGameSprite, CItem, CGameArea = {}, {}, {}
local lastSearch
function IEX_GetAllOfTypeInRange(area, x, y, objectType, range, los, nonSprites, terrain, searcher)
	lastSearch = { los = los, searcher = searcher }
	return { 1, 7, 9 }
end
function EEex_GameObject_Get(id) return { m_id = id } end
-- The two files touch many engine globals at load time: any global they read that is not set here is a stand-in
-- (a table that accepts fields and calls), only while they load.
local function standIn()
	local t = {}
	return setmetatable(t, { __index = function(self, k) local v = standIn() rawset(self, k, v) return v end,
		__call = function() return nil end })
end
local defined = {}
setmetatable(_G, { __index = function(g, k)
	if defined[k] == nil and type(k) == 'string' and k:match('^[CI]') then
		local v = standIn() rawset(g, k, v) defined[k] = true return v
	end
end })
for _, f in ipairs({ 'lua/EEex_TA.lua', 'lua/EEex_Extras.lua' }) do
	local chunk = assert(loadfile(f))
	local ok, err = pcall(chunk)
	if not ok then print('load ' .. f .. ': ' .. tostring(err)) end
end
setmetatable(_G, nil)
local sprite = { m_id = 7, m_pArea = {}, m_pos = { x = 10, y = 20 }, m_castCounter = 87, m_nAIUpdateCounter = 0,
	m_contingencyCountdown = 64 }
check('cast pct', EEex_Sprite_GetCastTimerPercentage(sprite), 0.88)
sprite.m_castCounter = 3
check('cast pct 3', EEex_Sprite_GetCastTimerPercentage(sprite), 0.04)
sprite.m_castCounter = 99
check('cast pct 99', EEex_Sprite_GetCastTimerPercentage(sprite), 1)
sprite.m_castCounter = -1
check('cast pct idle', EEex_Sprite_GetCastTimerPercentage(sprite), 0)
check('contingency', EEex_Sprite_GetContingencyTimer(sprite), 64)
check('contingency pct', EEex_Sprite_GetContingencyTimerPercentage(sprite), 0.36)
-- modal timer 51 -> 0.485 (EEex), here id 7 / counter 56 -> 51
sprite.m_nAIUpdateCounter = 56
check('modal timer', EEex_Sprite_GetModalTimer(sprite), 51)
check('modal pct', math.floor(EEex_Sprite_GetModalTimerPercentage(sprite) * 1000 + 0.5), 485)
-- searches: the sprite leaves itself out; line of sight off only for 0 (and false, as EEex's docs say)
local ids = {}
for _, o in ipairs(EEex_Sprite_GetAllOfTypeInRange(sprite, {}, 100)) do ids[#ids + 1] = o.m_id end
check('sprite search leaves self out', table.concat(ids, ','), '1,9')
for _, c in ipairs({ { nil, true }, { true, true }, { 1, true }, { 0, false }, { false, false } }) do
	EEex_Sprite_GetAllOfTypeInRange(sprite, {}, 100, c[1])
	check('sprite LOS ' .. tostring(c[1]), lastSearch.los, c[2])
	EEex_Area_GetAllOfTypeInRange(sprite.m_pArea, 1, 2, {}, 100, c[1])
	check('area LOS ' .. tostring(c[1]), lastSearch.los, c[2])
end
check('area search keeps every object', #EEex_Area_GetAllOfTypeInRange(sprite.m_pArea, 1, 2, {}, 100), 3)
-- Area ForAll / CountAll: (area, x, y, type, range, func, LOS...) / (area, x, y, type, range, LOS...)
local seen = 0
EEex_Area_ForAllOfTypeInRange(sprite.m_pArea, 1, 2, {}, 100, function() seen = seen + 1 end, 0)
check('area forAll', seen, 3)
check('area forAll LOS arg', lastSearch.los, false)
check('area countAll', EEex_Area_CountAllOfTypeInRange(sprite.m_pArea, 1, 2, {}, 100, 0), 3)

print(('%d passed, %d failed'):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
