--[[
Extra Spell Levels: the sorcerer / shaman pick screen of a level past the engine's (wizard 10+, priest 8+).
src/core/spell_levels.cpp "Class spells" decides the level, the number of picks (capped to the spells that exist and
can still be learned) and the list, then calls IEXSL_OpenPicks and pushes the engine's own CHARGEN_CHOOSE_SPELLS menu.
This fills the Lua tables that menu reads, as CScreenCreateChar::ResetSpellTables / UpdateChooseMagePanel do for the
engine's levels (pushSpell entry shape). docs/SPELL_LEVELS.md.
--]]

-- level: spell level; shaman: priest book; n: picks; entries: { {resref, name, desc, icon, known}, ... }
function IEXSL_OpenPicks(level, shaman, n, entries)
	local bookName = shaman and 'priestSpells' or 'mageSpells'
	if type(_G[bookName]) ~= 'table' then _G[bookName] = {} end
	local book, list = {}, {}
	for _, e in ipairs(entries) do
		local icon = e.icon or ''
		local last = icon:sub(-1)
		local ground = (last == 'A' or last == 'C') and (icon:sub(1, -2) .. 'B') or icon
		book[e.resref] = { resref = e.resref, name = e.name, desc = e.desc, hidden = false, icon = icon,
			groundicon = ground, autopick = false, specialist = false, known = false }
		list[#list + 1] = { key = e.resref, enabled = false, known = e.known and true or false }
	end
	_G[bookName][level] = book
	spellBook = _G[bookName]
	if type(chargen) ~= 'table' then chargen = {} end
	chargen.currentSpellLevelChoice = level
	chargen.choose_spell = list
	chargen.extraSpells = n
	chargen.title = shaman and 'PRIEST_SCROLL_TITLE' or 'MAGE_BOOK_LABEL'
	chargen.helpText = Infinity_FetchString(0xf00533)
	pcall(Infinity_SetToken, 'NUMBER', tostring(n))
	return true
end
