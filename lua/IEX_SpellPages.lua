-- Spell book page arrows (PROTOTYPE, docs/SPELL_PAGES.md). Option Baldur.lua [IEX] 'Spell Book Arrows', off by default.
--
-- Groundwork for extra spell levels (priest 8+, wizard 10+): instead of one more page tab per level, the priest and
-- wizard books lose their level tabs; a "Spell level n" label takes their place, with two arrows < > beside it that
-- step one level at a time, up to the book's last page (any number of levels).
--
-- The engine knows 7 priest and 9 wizard levels (characters[id].priestSpells / mageSpells, ee-decomp
-- CGameSprite::UpdateLuaSpells; UI.MENU fixed page buttons). Until IEX stores more levels, a page
-- past the engine's last level is a placeholder: empty book, no slot, no call to the engine (mageScreen:SetSpellLevel
-- only knows 0-8). When IEX (or a mod) fills characters[id].mageSpells[n] / mageDetails[n] for such a level, the page
-- shows that data: IEX_SpellPages.setEngineLevel is the hook that will tell the engine about it.
--
-- API (modders):
--   IEX_SpellPages_SetMax(book, n)  book 'mage' or 'priest': the book has at least n pages (the highest value wins).
--                                   A value above the engine's turns the arrows on, option or not.
--   IEX_SpellPages_GetMax(book)     number of pages shown.
--   IEX_SpellPages_Status()         one line for the log / console.
--   IEX_SpellPages_SetLevel(resref, n)  shows a known spell on page n of its book (SPL type: 1 wizard, 2 priest)
--                                   instead of its engine level. Display only: it still uses its engine level's
--                                   slots. IEX_SpellPages_ClearLevel(resref) undoes it.
--
-- HLA pages (option on): the GA_ spells of every LU<abbr>.2DA of LUABBR.2DA that are wizard or priest spells (the
-- game's HLA spells: Dragon's Breath, Comet, Summon Deva... and a mod's) are shown on page 10 / 8, after the
-- engine's last level, instead of 9 / 7. The page appears when the character knows one of them.

local S = IEX_SpellPages or {}
IEX_SpellPages = S
S.max = S.max or { mage = 0, priest = 0 }
S.virtual = S.virtual or { mage = false, priest = false }
S.page = S.page or {}       -- RESREF -> { book = 'mage' | 'priest', n = page }, from IEX_SpellPages_SetLevel
S.hla = S.hla or nil        -- RESREF -> { book, n }, the HLA spells (built once)
S.done = setmetatable({}, { __mode = 'k' }) -- characters[id].<book>Spells tables already sorted

local ENGINE = { mage = 9, priest = 7 }
local BOOK = {
	mage = { menu = 'MAGE', set = 'setMageBookLevel', refresh = 'refreshMageBook', filter = 'filterMemorizedMageSpells',
		spells = 'mageSpells', details = 'mageDetails', page = 'maxMagePage' },
	priest = { menu = 'PRIEST', set = 'setPriestBookLevel', refresh = 'refreshPriestBook',
		filter = 'filterMemorizedPriestSpells', spells = 'priestSpells', details = 'priestDetails', page = 'maxPriestPage' },
}
-- Positions in the 864x710 book of the stock UI.MENU. The stock level tabs (x 168-752, y 110, 54x54, in both books)
-- are hidden while the arrows are shown; in their place a centered "Spell level n" label with the arrows (52x52,
-- the tabs' frame) right beside it.
local TAB = { y = 110, w = 54, h = 54, x0 = 168, x1 = 752 }
local AREA = { prev = { 278, 111, 52, 52 }, next = { 590, 111, 52, 52 }, label = { 336, 111, 248, 52 } }

local movedMax -- below
local function log(msg) if IEX_Log then IEX_Log('[spell pages] ' .. msg) end end

local function optionOn()
	local ok, v = pcall(Infinity_GetINIValue, 'IEX', 'Spell Book Arrows', 0)
	return ok and tonumber(v) == 1
end

local function engineMax(book)
	return tonumber(_G[BOOK[book].page]) or ENGINE[book]
end

-- Extra Spell Levels (engine storage, docs/SPELL_LEVELS.md): on when the option is installed.
local function extraOn() return type(IEX_Features) == 'table' and IEX_Features.extraSpellLevels == true and IEX_SpellLevels_Get ~= nil end
local TYPE = { mage = 'mage', priest = 'priest' }

-- IEXSPLVL.2DA: columns MAX_PRIEST / MAX_MAGE (spell levels), one row per mod, the highest value wins. Read once.
local function tableMax(book)
	if not S.splvl then
		S.splvl = { mage = 0, priest = 0 }
		pcall(function()
			local t = EEex_Resource_Load2DA('IEXSPLVL')
			local _, rows = t:getDimensions()
			for y = 0, rows - 1 do
				for b, col in pairs({ mage = 'MAX_MAGE', priest = 'MAX_PRIEST' }) do
					local x = t:findColumnLabel(col)
					local v = x >= 0 and tonumber(t:getAtPoint(x, y)) or nil
					if v and v > S.splvl[b] then S.splvl[b] = math.floor(v) end
				end
			end
		end)
		if S.splvl.mage > 0 or S.splvl.priest > 0 then
			log(('IEXSPLVL.2DA: wizard %d, priest %d levels'):format(S.splvl.mage, S.splvl.priest))
		end
	end
	-- the core's view (IEXSPLVL.2DA + the HLA install choice: wizard 10 / priest 8)
	local core = 0
	pcall(function() local t = IEX_SpellLevels() core = (book == 'mage' and t.maxMage or t.maxPriest) or 0 end)
	return math.max(S.splvl[book] or 0, core > ENGINE[book] and core or 0)
end

local function currentSprite()
	if not id then return nil end
	local ok, sp = pcall(EEex_GameObject_Get, id)
	return ok and sp or nil
end

-- Highest extra level the current character has in IEX storage (0 if none).
local function storedMax(book)
	if not extraOn() then return 0 end
	local sp = currentSprite()
	local ok, g = pcall(IEX_SpellLevels_Get, sp)
	local top = 0
	if ok and type(g) == 'table' and type(g[TYPE[book]]) == 'table' then
		for n in pairs(g[TYPE[book]]) do if n > top then top = n end end
	end
	return top
end

function IEX_SpellPages_GetMax(book)
	if not BOOK[book] then return 0 end
	local m = math.max(engineMax(book), S.max[book] or 0, movedMax(book))
	if extraOn() then m = math.max(m, tableMax(book), storedMax(book)) end
	return m
end

function IEX_SpellPages_SetMax(book, n)
	n = tonumber(n)
	if not BOOK[book] or not n then return false end
	S.max[book] = math.max(S.max[book] or 0, math.floor(n))
	return true
end

function IEX_SpellPages_Status()
	return ('option %s, wizard %d pages (engine %d), priest %d pages (engine %d)'):format(optionOn() and 'on' or 'off',
		IEX_SpellPages_GetMax('mage'), engineMax('mage'), IEX_SpellPages_GetMax('priest'), engineMax('priest'))
end

local function character()
	return characters and id and characters[id] or nil
end

-- The vanilla HLA spells (LUMA0 / LUCL0... GA_ rows), if the LU tables cannot be read.
local VANILLA_HLA = { 'SPWI920', 'SPWI921', 'SPWI922', 'SPWI923', 'SPWI924', 'SPWI925',
	'SPPR721', 'SPPR722', 'SPPR723', 'SPPR725', 'SPPR726', 'SPPR727', 'SPPR728', 'SPPR729', 'SPPR730' }

local function splBook(res)
	local ok, h = pcall(EEex_Resource_Demand, res, 'SPL')
	if not ok or not h then return nil end
	local t = tonumber(h.itemType)
	return t == 1 and 'mage' or t == 2 and 'priest' or nil
end

local function buildHLA()
	if S.hla then return S.hla end
	local hla, seen, tables = {}, {}, 0
	local ok, err = pcall(function()
		local abbr = EEex_Resource_Load2DA('LUABBR')
		local _, rows = abbr:getDimensions()
		for y = 0, rows - 1 do
			local a = string.upper(tostring(abbr:getAtPoint(0, y) or ''))
			if a ~= '' and a ~= '*' and not seen[a] then
				seen[a] = true
				local lu = EEex_Resource_Load2DA('LU' .. a)
				local _, n = lu:getDimensions()
				if n > 0 then tables = tables + 1 end
				for r = 0, n - 1 do
					local cell = string.upper(tostring(lu:getAtPoint(0, r) or ''))
					local res = cell:match('^GA_(.+)$')
					local book = res and splBook(res)
					if book then hla[res] = { book = book, n = ENGINE[book] + 1 } end
				end
			end
		end
	end)
	if not ok or tables == 0 then
		log('LU tables not read (' .. tostring(err) .. '): vanilla HLA list')
		for _, res in ipairs(VANILLA_HLA) do
			local book = res:sub(1, 4) == 'SPWI' and 'mage' or 'priest'
			hla[res] = { book = book, n = ENGINE[book] + 1 }
		end
	end
	local count = 0
	for _ in pairs(hla) do count = count + 1 end
	log(('HLA pages: %d spells from %d LU tables'):format(count, tables))
	S.hla = hla
	return hla
end

local function pageOf(res, book)
	res = string.upper(tostring(res or ''))
	local p = S.page[res] or (optionOn() and buildHLA()[res]) or nil
	if p and p.book == book and p.n > 0 then return p.n end
	return nil
end

function IEX_SpellPages_SetLevel(resref, n)
	resref, n = string.upper(tostring(resref or '')), tonumber(n)
	local book = splBook(resref)
	if not book or not n then return false end
	S.page[resref] = { book = book, n = math.floor(n) }
	return true
end

function IEX_SpellPages_ClearLevel(resref)
	S.page[string.upper(tostring(resref or ''))] = { book = 'none', n = 0 }
	return true
end

-- Moves the entries of relocated spells to their page, in place (the stock code holds bookSpells = the level's
-- table). Each entry keeps its engine level / index / memorizedIndex: memorize, unmemorize and cast still use the
-- engine level. The memorized slots go with them (maxMemorized moved from the engine level to the page).
local function relocate(book)
	local c = character()
	if not c then return end
	local b = BOOK[book]
	local spells, details = c[b.spells], c[b.details]
	if type(spells) ~= 'table' or S.done[spells] then return end
	S.done[spells] = true
	if type(details) ~= 'table' then details = {} c[b.details] = details end
	for lvl = 1, ENGINE[book] do
		local list = spells[lvl]
		if type(list) == 'table' then
			local keep, moved = {}, false
			local keys = {}
			for k in pairs(list) do keys[#keys + 1] = k end
			table.sort(keys, function(x, y) return tostring(x) < tostring(y) end)
			if #list == #keys then keys = {} for i = 1, #list do keys[i] = i end end
			for _, k in ipairs(keys) do
				local v = list[k]
				local n = type(v) == 'table' and pageOf(v.resref, book)
				if n and n ~= lvl then
					spells[n] = spells[n] or {}
					table.insert(spells[n], v)
					details[n] = details[n] or { maxMemorized = 0, slotsRemaining = 0 }
					local mem = tonumber(v.memorizedCount) or 0
					details[n].maxMemorized = (details[n].maxMemorized or 0) + mem
					if details[lvl] then
						details[lvl].maxMemorized = math.max(0, (details[lvl].maxMemorized or 0) - mem)
					end
					moved = true
				else
					keep[#keep + 1] = v
				end
			end
			if moved then
				for k in pairs(list) do list[k] = nil end
				for i, v in ipairs(keep) do list[i] = v end
			end
		end
	end
end

-- Highest page holding relocated spells for the current character (0 if none).
function movedMax(book)
	local c = character()
	if not c then return 0 end
	relocate(book)
	local spells, top = c[BOOK[book].spells], 0
	if type(spells) ~= 'table' then return 0 end
	for n, list in pairs(spells) do
		if type(n) == 'number' and n > ENGINE[book] and type(list) == 'table' and next(list) ~= nil and n > top then top = n end
	end
	return top
end

-- The levels IEX stores (Extra Spell Levels) as book entries, in the shape of the engine's (CGameSprite::UpdateLuaSpells):
-- level = the 0-based level (past the engine's: the memorize / unmemorize wrappers below handle them), index = place in
-- the known list. Memorized copies: memorizedCount / castableCount (flags bit 0 = not yet cast).
S.extraMem = S.extraMem or {}  -- memorizedIndex given to the bottom row copies -> { book, level, resref }
local function splInfo(res)
	local ok, h = pcall(EEex_Resource_Demand, res, 'SPL')
	if not ok or not h then return 0, 0, '' end
	local icon = ''
	pcall(function() icon = h.spellIcon:get() end)
	if type(icon) ~= 'string' or icon == '' then pcall(function() icon = tostring(h.spellIcon) end) end
	return tonumber(h.genericName) or 0, tonumber(h.genericDescription) or 0, icon
end
S.filled = S.filled or setmetatable({}, { __mode = 'k' }) -- characters[id].<book>Spells tables already filled
local function fillStored(book, c)
	if not extraOn() or not c then return end
	local b0 = BOOK[book]
	if type(c[b0.spells]) ~= 'table' then c[b0.spells] = {} end
	if type(c[b0.details]) ~= 'table' then c[b0.details] = {} end
	if S.filled[c[b0.spells]] then return end
	S.filled[c[b0.spells]] = true
	local sp = currentSprite()
	if sp and IEX_SpellLevels_RefreshSlots then pcall(IEX_SpellLevels_RefreshSlots, sp) end -- class table columns past 9 / 7
	local ok, g = pcall(IEX_SpellLevels_Get, sp)
	if not ok or type(g) ~= 'table' or type(g[TYPE[book]]) ~= 'table' then return end
	local b = BOOK[book]
	for n, page in pairs(g[TYPE[book]]) do
		if n > ENGINE[book] then
			local list, mem, cast = {}, {}, {}
			for _, m in ipairs(page.memorized or {}) do
				mem[m.resref] = (mem[m.resref] or 0) + 1
				if m.flags % 2 == 1 then cast[m.resref] = (cast[m.resref] or 0) + 1 end
			end
			local level = S.screenWrapped[book] and n - 1 or nil -- nil: a stock memorize call fails in Lua, never in the engine
			for i, res in ipairs(page.known or {}) do
				local name, desc, icon = splInfo(res)
				list[#list + 1] = { resref = res, name = name, description = desc, icon = icon, level = level, index = i - 1,
					memorizedCount = mem[res] or 0, castableCount = cast[res] or 0, memorizedIndex = -1, masterResref = '',
					iexStored = true }
			end
			-- after the entries already there (an HLA page moved there by relocate)
			local into = c[b.spells][n] or {}
			for _, v in ipairs(list) do into[#into + 1] = v end
			c[b.spells][n] = into
			c[b.details][n] = { maxMemorized = page.count or 0, slotsRemaining = math.max(0, (page.count or 0) - #(page.memorized or {})),
				iexStored = true }
		end
	end
end

-- A placeholder page: the stock book code reads characters[id].<book>Spells[level] and <book>Details[level] every
-- frame. The engine rebuilds characters[id] on each update, so the empty entries are put back when missing.
local wrapScreen -- below
local function ensure(book)
	relocate(book)
	if not S.screenWrapped[book] and extraOn() then pcall(wrapScreen, book) end
	fillStored(book, character())
	local lvl = currentSpellLevel
	if not S.virtual[book] or type(lvl) ~= 'number' then return end
	local c = character()
	if not c then return end
	local b = BOOK[book]
	if type(c[b.spells]) ~= 'table' then c[b.spells] = {} end
	if type(c[b.details]) ~= 'table' then c[b.details] = {} end
	if c[b.spells][lvl] == nil then c[b.spells][lvl] = {} end
	if c[b.details][lvl] == nil then c[b.details][lvl] = { maxMemorized = 0, slotsRemaining = 0 } end
end
S.ensure = ensure

-- Hook for the real extra levels: tells the engine the page shown. Engine levels only, for now.
function S.setEngineLevel(book, n)
	if n <= ENGINE[book] then return false end
	-- a page past the engine's levels holds relocated spells of the engine's last level (HLA): the wizard screen
	-- works on that level (the priest screen has no level of its own)
	if book == 'mage' and mageScreen then pcall(function() mageScreen:SetSpellLevel(ENGINE.mage - 1) end) end
	return true
end

-- Memorize / unmemorize on a stored level: the screens' tolua methods (CScreenWizSpell / CScreenPriestSpell
-- MemorizeSpell(level, knownIndex), UnmemorizeSpell(level, memorizedIndex)) index the sprite's arrays without a bound
-- check: a level past the engine's never reaches them. Wrapped in the class metatable once.
S.screenWrapped = S.screenWrapped or {}
local function storedPage(book, n)
	local ok, g = pcall(IEX_SpellLevels_Get, currentSprite())
	return ok and type(g) == 'table' and g[TYPE[book]] and g[TYPE[book]][n] or nil
end
local function storageChanged(book)
	local c = character()
	if c and type(c[BOOK[book].spells]) == 'table' then
		S.filled[c[BOOK[book].spells]] = nil
		for n in pairs(c[BOOK[book].spells]) do
			if type(n) == 'number' and n > ENGINE[book] then c[BOOK[book].spells][n] = nil end
		end
	end
	S.done = setmetatable({}, { __mode = 'k' })
	ensure(book)
	if _G[BOOK[book].refresh] then pcall(_G[BOOK[book].refresh]) end
end
-- Sorcerers (mage book) / shamans (priest book) do not prepare: their stored levels get one copy per known spell at
-- rest, like the engine's levels (spell_levels.cpp RestHook). The book refuses memorize / unmemorize there.
local function spontaneous(book)
	local sp = currentSprite()
	local ok, cls = pcall(function() return sp.m_typeAI.m_Class end)
	if not ok then return false end
	return (book == 'mage' and cls == 19) or (book == 'priest' and cls == 21)
end
function S.memorizeStored(book, n, index)
	if spontaneous(book) then return false end
	local page = storedPage(book, n)
	local res = page and page.known and page.known[(index or -1) + 1]
	if not res then return false end
	if #(page.memorized or {}) >= (page.count or 0) then return false end
	local ok, r = pcall(IEX_SpellLevels_Memorize, currentSprite(), TYPE[book], n, res, 1)
	if ok and r then storageChanged(book) end
	return ok and r == true
end
function S.unmemorizeStored(book, memorizedIndex)
	if spontaneous(book) then return false end
	local e = S.extraMem[-(memorizedIndex or 0)]
	if not e or e.book ~= book then return false end
	local ok, r = pcall(IEX_SpellLevels_Unmemorize, currentSprite(), TYPE[book], e.level, e.resref)
	if ok and r then storageChanged(book) end
	return ok and r == true
end
function wrapScreen(book)
	local scr = book == 'mage' and mageScreen or priestScreen
	if S.screenWrapped[book] or not scr or not extraOn() then return end
	local ok, mt = pcall(getmetatable, scr)
	local mem = ok and type(mt) == 'table' and rawget(mt, 'MemorizeSpell')
	local unmem = ok and type(mt) == 'table' and rawget(mt, 'UnmemorizeSpell')
	if type(mem) ~= 'function' or type(unmem) ~= 'function' then
		log(book .. ' screen: MemorizeSpell / UnmemorizeSpell not found in its metatable: stored levels are read only')
		return
	end
	rawset(mt, 'MemorizeSpell', function(self, level, index, ...)
		if type(level) == 'number' and level >= ENGINE[book] then return S.memorizeStored(book, level + 1, index) end
		return mem(self, level, index, ...)
	end)
	rawset(mt, 'UnmemorizeSpell', function(self, level, memorizedIndex, ...)
		if type(memorizedIndex) == 'number' and memorizedIndex < 0 then return S.unmemorizeStored(book, memorizedIndex) end
		if type(level) == 'number' and level >= ENGINE[book] then return false end
		return unmem(self, level, memorizedIndex, ...)
	end)
	S.screenWrapped[book] = true
	log(book .. ' screen: memorize / unmemorize of stored levels by IEX')
end

function IEXSP_Shown(book)
	if not BOOK[book] or not _G[BOOK[book].set] then return false end
	if bookMode ~= nil and bookMode ~= 0 then return false end -- not on the sequencer / contingency page
	ensure(book) -- every frame: the engine rebuilds characters[id]
	if not optionOn() and IEX_SpellPages_GetMax(book) <= engineMax(book) then return false end
	return true
end


function IEXSP_CanGo(book, delta)
	local n = (currentSpellLevel or 1) + delta
	return n >= 1 and n <= IEX_SpellPages_GetMax(book)
end

function IEXSP_Go(book, delta)
	if not IEXSP_CanGo(book, delta) then return end
	IEXSP_SetLevel(book, (currentSpellLevel or 1) + delta)
end

-- A page is virtual past the engine's levels (9 / 7), not past the character's last page (maxMagePage): pages
-- 6-9 of a level 9 mage are real engine levels, only empty.
function IEXSP_SetLevel(book, n)
	local b = BOOK[book]
	if n <= ENGINE[book] then
		S.virtual[book] = false
		_G[b.set](n)
		return
	end
	S.virtual[book] = true
	lastCurrentBookSpell = 0
	currentBookSpell = 0
	currentSpellLevel = n
	if book == 'mage' then mgpage = nil else prpage = nil end
	S.setEngineLevel(book, n)
	ensure(book)
	if _G[b.refresh] then _G[b.refresh]() end
end

-- "Spell level n". Translations / UI mods: uiStrings IEXSP_SPELL_LEVEL (with %d), else English.
function IEXSP_Label(book)
	local fmt = 'Spell level %d'
	if getUiString then
		local ok, s = pcall(getUiString, 'IEXSP_SPELL_LEVEL')
		if ok and type(s) == 'string' and s ~= '' and s ~= 'IEXSP_SPELL_LEVEL' and s:find('%%d') then fmt = s end
	end
	local ok, text = pcall(string.format, fmt, currentSpellLevel or 1)
	return ok and text or ('Spell level %d'):format(currentSpellLevel or 1)
end

-- The stock level tabs: their `enabled` function (`maxMagePage > n`) is wrapped so that they are hidden while the
-- arrows are shown (option on, or a mod raising the book past the engine's pages). The engine's maxMagePage /
-- maxPriestPage globals are left alone. A menu reload compiles new functions: they are wrapped again.
S.wrappedTabs = S.wrappedTabs or setmetatable({}, { __mode = 'k' })
local function hideTabs(book)
	local menu = EEex_Menu_Find(BOOK[book].menu)
	if not menu or not IEX_MenuEachItem or not EEex_Menu_GetItemFunction then return 0 end
	local n = 0
	IEX_MenuEachItem(menu, function(item)
		local a = item.area
		if a and a.y == TAB.y and a.w == TAB.w and a.h == TAB.h and a.x >= TAB.x0 and a.x <= TAB.x1 then
			local ref = item.reference_enabled
			local orig = EEex_Menu_GetItemFunction(ref)
			if type(orig) == 'function' and not S.wrappedTabs[orig] then
				local wrapped = function(...)
					if IEXSP_Shown(book) then return false end
					return orig(...)
				end
				S.wrappedTabs[wrapped] = true
				EEex_Menu_SetItemFunction(ref, wrapped)
				n = n + 1
			elseif S.wrappedTabs[orig] then
				n = n + 1
			end
		end
	end)
	return n
end

-- The stock functions are wrapped once per load of UI.MENU (its Lua defines them again on a reload).
local function wrap(book)
	local b = BOOK[book]
	local set, refresh = _G[b.set], _G[b.refresh]
	if type(set) ~= 'function' or type(refresh) ~= 'function' then
		log(book .. ' book: ' .. b.set .. ' / ' .. b.refresh .. ' not found (UI mod?), no arrows')
		return false
	end
	if not S['wrappedSet_' .. book] or S['wrappedSet_' .. book] ~= set then
		local origSet = set
		local newSet = function(num, ...)
			-- a UI mod's own page buttons (LeUI's book sides, Infinity UI++'s < >, its memorized pane) call this with
			-- any page: past the engine's levels it is ours (the screen's SetSpellLevel only knows the engine's)
			if type(num) == 'number' and num > ENGINE[book] and num <= IEX_SpellPages_GetMax(book)
				and (bookMode == nil or bookMode == 0) then
				return IEXSP_SetLevel(book, num)
			end
			S.virtual[book] = false -- a vanilla tab: an engine level
			return origSet(num, ...)
		end
		_G[b.set] = newSet
		S['wrappedSet_' .. book] = newSet
	end
	if not S['wrappedRefresh_' .. book] or S['wrappedRefresh_' .. book] ~= refresh then
		local origRefresh = refresh
		local newRefresh = function(...)
			ensure(book)
			local page = currentSpellLevel
			S.inRefresh = true
			S.extraMem = {}
			local r = table.pack(pcall(origRefresh, ...))
			S.inRefresh = false
			if S.ui == 'uipp' then
				local ok, err = pcall(S.uippAfterRefresh, book, page)
				if not ok then log('Infinity UI++ book: ' .. tostring(err)) end
			end
			if not r[1] then error(r[2], 0) end
			return table.unpack(r, 2, r.n)
		end
		_G[b.refresh] = newRefresh
		S['wrappedRefresh_' .. book] = newRefresh
	end
	-- The stock filterMemorized*Spells clamp currentSpellLevel to 9 / 7: on a placeholder page it would put the
	-- book back on the engine's last level. Same loop, without the clamp, on such a page.
	local filter = _G[b.filter]
	if type(filter) == 'function' and S['wrappedFilter_' .. book] ~= filter then
		local origFilter = filter
		local newFilter = function(...)
			if not S.virtual[book] then return origFilter(...) end
			ensure(book)
			if not S.inRefresh then S.extraMem = {} end -- the indexes of the bottom row being built
			return S.memorizedList(book, currentSpellLevel)
		end
		_G[b.filter] = newFilter
		S['wrappedFilter_' .. book] = newFilter
	end
	return true
end

-- The memorized copies of page n (stock bottom row shape: one entry per copy, castable 0 / 1). Stored copies get a
-- negative memorizedIndex (S.extraMem), never an engine index.
function S.memorizedList(book, n)
	local out, c = {}, character()
	local list = c and c[BOOK[book].spells] and c[BOOK[book].spells][n] or {}
	for _, v in pairs(list) do
		for i = (v.memorizedCount or 0), 1, -1 do
			local spell = deepcopy and deepcopy(v) or {}
			if not deepcopy then for k, x in pairs(v) do spell[k] = x end end
			spell.castable = i <= (v.castableCount or 0) and 1 or 0
			if v.iexStored then
				S.extraMem[#S.extraMem + 1] = { book = book, level = n, resref = v.resref, castable = spell.castable }
				spell.memorizedIndex = -#S.extraMem
			end
			out[#out + 1] = spell
		end
	end
	return out
end

-----------------------------------------------------------------------------------------------------------------------
-- UI mods. LeUI keeps the stock books (functions, 864x710 book, level tabs at the stock places): the arrows work as
-- is; its big page buttons on the book's sides (52x132) stop at maxMagePage / maxPriestPage, so past the engine's
-- last page the right one is hidden and an IEX one with the same art takes its place.
-- Infinity UI++ has its own books: "Known: Level n" with its own < > (rgIncrement* / rgDecrement*), a known spells
-- grid (rgBookSpells, 3 per row) and a memorized pane listing every level (rgBottomSpells rows = { copies, slots,
-- level, first slot }). No IEX arrows there (they would cover its portraits): its < > go past the engine's levels,
-- the extra levels get rows in the memorized pane, and its unmemorize functions handle them.
-----------------------------------------------------------------------------------------------------------------------
local function detectUI()
	if type(rgIncrementMageBookLevel) == 'function' or type(rgIncrementPriestBookLevel) == 'function' then return 'uipp' end
	if type(LeUI_uiStrings) == 'table' then return 'leui' end -- as IEXRC_LeUI (IEX_MulticlassUI.lua)
	return nil
end

local UIPP = {
	mage = { inc = 'rgIncrementMageBookLevel', dec = 'rgDecrementMageBookLevel', unmem = 'unmemorizeMageSpell',
		screen = function() return mageScreen end, known = 'bookSpells' },
	priest = { inc = 'rgIncrementPriestBookLevel', dec = 'rgDecrementPriestBookLevel', unmem = 'unmemorizePriestSpell',
		screen = function() return priestScreen end, known = 'rgBookPriestSpells' },
}
S.uippRows = S.uippRows or { mage = {}, priest = {} }

-- After the UI's refresh: the page it clamped (priest: 7) is put back, the known grid and the bottom row rebuilt for a
-- page past the engine's, and the memorized pane gets one row (two past 13 slots) per extra level with slots.
function S.uippAfterRefresh(book, page)
	if bookMode ~= nil and bookMode ~= 0 then return end
	local c = character()
	if not c then return end
	local b = BOOK[book]
	S.uippRows[book] = {}
	if S.virtual[book] and type(page) == 'number' and page > ENGINE[book] then
		currentSpellLevel = page
		local known = c[b.spells] and c[b.spells][page] or {}
		_G[UIPP[book].known] = known
		bookSpells = known
		local rows = {}
		for i = 1, #known, 3 do rows[#rows + 1] = { known[i], known[i + 1], known[i + 2] } end
		rgBookSpells = rows
		bottomSpells = S.memorizedList(book, page)
		local d = c[b.details] and c[b.details][page]
		bottomSpellsPlaceHolder = makeBlankTable and makeBlankTable(d and d.maxMemorized or 0) or {}
	end
	if type(rgBottomSpells) ~= 'table' then return end
	for n = ENGINE[book] + 1, IEX_SpellPages_GetMax(book) do
		local d = c[b.details] and c[b.details][n]
		local slots = d and d.maxMemorized or 0
		local copies = S.memorizedList(book, n)
		if slots > 0 or #copies > 0 then
			slots = math.max(slots, #copies)
			S.uippRows[book][n] = copies
			table.insert(rgBottomSpells, { copies, slots, n, 1 })
			if slots > 13 then table.insert(rgBottomSpells, { copies, slots, n, 14 }) end
		end
	end
end

local function wrapUIPP(book)
	local u = UIPP[book]
	local inc, dec, unmem = _G[u.inc], _G[u.dec], _G[u.unmem]
	if type(inc) == 'function' and S['uippInc_' .. book] ~= inc then
		local f = function(level, ...)
			if type(level) == 'number' and level >= ENGINE[book] and bookMode == 0 then
				if level + 1 <= IEX_SpellPages_GetMax(book) then IEXSP_SetLevel(book, level + 1) end
				return
			end
			return inc(level, ...)
		end
		_G[u.inc] = f
		S['uippInc_' .. book] = f
	end
	if type(dec) == 'function' and S['uippDec_' .. book] ~= dec then
		local f = function(level, ...)
			if type(level) == 'number' and level > ENGINE[book] then return IEXSP_SetLevel(book, level - 1) end
			return dec(level, ...)
		end
		_G[u.dec] = f
		S['uippDec_' .. book] = f
	end
	if type(unmem) == 'function' and S['uippUnmem_' .. book] ~= unmem then
		local f = function(level, slot, ...)
			if type(level) == 'number' and level > ENGINE[book] then
				local copy = S.uippRows[book][level] and S.uippRows[book][level][slot]
				local scr = u.screen()
				if copy and scr then
					scr:UnmemorizeSpell(copy.level, copy.memorizedIndex)
					pcall(Infinity_PlaySound, 'GAM_44')
				end
				return
			end
			return unmem(level, slot, ...)
		end
		_G[u.unmem] = f
		S['uippUnmem_' .. book] = f
	end
end

-- LeUI: the right page button of the book's side (52x132, x past the middle) is hidden past the engine's last page;
-- IEXSP_TEMPLATE_<Book>Side (same art) is shown there instead and goes on through the IEX pages.
S.wrappedSide = S.wrappedSide or setmetatable({}, { __mode = 'k' })
function IEXSP_SideShown(book)
	return IEXSP_Shown(book) and (currentSpellLevel or 1) >= engineMax(book) and IEXSP_CanGo(book, 1)
end
local function leuiSide(book)
	local menu = EEex_Menu_Find(BOOK[book].menu)
	if not menu then return false end
	local found
	IEX_MenuEachItem(menu, function(item)
		local a = item.area
		if a and a.w == 52 and a.h == 132 and a.x > 432 and item.type == uiItemType.ITEM_BUTTON then found = item return true end
	end)
	if not found then return false end
	local ref = found.reference_enabled
	local orig = EEex_Menu_GetItemFunction(ref)
	if not S.wrappedSide[orig or false] then
		local wrapped = function(...)
			if IEXSP_SideShown(book) then return false end
			if orig then return orig(...) end
			return true
		end
		S.wrappedSide[wrapped] = true
		EEex_Menu_SetItemFunction(ref, wrapped)
	end
	local a = found.area
	local cap = book == 'mage' and 'Mage' or 'Priest'
	EEex_Menu_InjectTemplateInstance(BOOK[book].menu, 'IEXSP_TEMPLATE_' .. cap .. 'Side', 0, a.x, a.y, a.w, a.h)
	return true
end

local function inject()
	-- the arrows' glyph: the title font, twice its size
	if type(styles) == 'table' and not styles.iexsp_arrow then
		styles.iexsp_arrow = { color = '1', font = 'REALMS', point = 32, valign = 'center', halign = 'center', useFontZoom = 0 }
	end
	if not (IEX_MenuLoadFile and IEX_MenuLoadFile('IEXSP')) then log('IEXSP.MENU not found: no arrows') return end
	S.ui = detectUI()
	if S.ui then log('UI mod: ' .. (S.ui == 'uipp' and 'Infinity UI++' or 'LeUI')) end
	for book, b in pairs(BOOK) do
		if S.ui == 'uipp' and wrap(book) then
			-- its own page buttons and label; no IEX arrows
			wrapUIPP(book)
			pcall(wrapScreen, book)
		elseif wrap(book) and EEex_Menu_Find(b.menu) then
			local cap = book == 'mage' and 'Mage' or 'Priest'
			for _, part in ipairs({ 'prev', 'next', 'label' }) do
				local a = AREA[part]
				local tpl = 'IEXSP_TEMPLATE_' .. cap .. (part == 'prev' and 'Prev' or part == 'next' and 'Next' or 'Label')
				local ok, err = pcall(EEex_Menu_InjectTemplateInstance, b.menu, tpl, 0, a[1], a[2], a[3], a[4])
				if not ok then log(b.menu .. ' ' .. part .. ': ' .. tostring(err)) end
			end
			pcall(wrapScreen, book)
			if S.ui == 'leui' then
				local ok, r = pcall(leuiSide, book)
				if not ok or not r then log(b.menu .. ': LeUI side page button not found (' .. tostring(r) .. ')') end
			end
			local ok, n = pcall(hideTabs, book)
			if not ok then log(b.menu .. ' tabs: ' .. tostring(n))
			elseif n ~= ENGINE[book] then log(('%s: %d level tabs found (stock UI: %d)'):format(b.menu, n, ENGINE[book])) end
		end
	end
	log(IEX_SpellPages_Status())
end

if not S.listenersAdded and EEex_Menu_AddMainFileLoadedListener then
	S.listenersAdded = true
	EEex_Menu_AddMainFileLoadedListener(inject)
	if EEex_Menu_AddAfterMainFileReloadedListener then EEex_Menu_AddAfterMainFileReloadedListener(inject) end
end
