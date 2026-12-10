# Spell book page arrows (prototype)

Date: 2026-12-10. Branch `feature/spell-pages`. Groundwork for extra spell levels (priest 8+, wizard 10+, idea from
twicetested.444 on Discord; plan in the project notes, `plan-rangs-sorts-2026-12-10.md`). John's choice: arrows to go
from page to page rather than one more tab per level; a proper UI comes later.

## What it does
- Option Baldur.lua `[IEX] 'Spell Book Arrows'` (0 by default; not in the options screen yet). On: the wizard and
  priest books lose their level tabs; a centered `Spell level n` label takes their place, with `<` and `>` right
  beside it (John, 2026-12-10: no tab per level, so any number of levels fits). The arrows step one level.
- The stock tabs are hidden by wrapping their `enabled` function (`maxMagePage > n`, found by area: y 110, 54x54,
  x 168-752) with `IEXSP_Shown(book) and false or <stock>`; the engine's `maxMagePage` / `maxPriestPage` are not
  touched. A menu reload compiles new functions: they are wrapped again. Option off: tabs untouched.
- Label text: uiStrings `IEXSP_SPELL_LEVEL` (a format with `%d`) if a translation defines it, else `Spell level %d`.
- Off, nothing changes, unless a mod raises a book past the engine's pages with `IEX_SpellPages_SetMax`.
- Pages past the engine's last level (8+ priest, 10+ wizard) are placeholders today: empty book, no slot, no call to
  `mageScreen:SetSpellLevel` (the engine knows levels 0-8 there). The real levels come with the storage work.
- Hidden on the sequencer / contingency page (`bookMode ~= 0`).
- HLA pages (option on): the HLA spells move to page 10 (wizard) / 8 (priest), after the engine's last level. The list
  is built at load from every `LU<abbr>.2DA` named in `LUABBR.2DA`: the `GA_` rows whose SPL is a wizard (type 1) or
  priest (type 2) spell, so a mod's HLA spells are in (vanilla: 17 spells, 29 tables; fallback list if the tables
  cannot be read). The page appears only when the character knows one of them. Display only: the engine still stores
  them at level 9 / 7, they keep their entry (`level`, `index`, `memorizedIndex`) and use level 9 / 7 slots; the slots
  holding them are shown on the HLA page (`maxMemorized` moved from 9 / 7 to 10 / 8). Option off: back on 9 / 7.
- Arrows: a 52x52 stone frame (`GUIBTBUT`, as the level tabs) with a large `<` / `>` (style `iexsp_arrow`, REALMS 32),
  at x 278 and 590 around the label (x 336-584, row y 111); an arrow hides when it cannot go further.

## How
- `lua/IEX_SpellPages.lua` + `ui/IEXSP.menu` (templates injected into the stock `MAGE` and `PRIEST` menus, as
  `IEXFD` does for `CHARGEN_CLASS`). It wraps the stock `setMageBookLevel` / `setPriestBookLevel` (a tab = an
  engine page) and `refreshMageBook` / `refreshPriestBook` (placeholder entries first).
- The engine rebuilds `characters[id]` on each update (ee-decomp `CGameSprite::UpdateLuaSpells`; `characters[id] = {}` in CGameSprite25.cpp), so the placeholder entries
  `characters[id].<book>Spells[n] = {}` / `<book>Details[n] = { maxMemorized = 0, slotsRemaining = 0 }` are put back
  every frame by the arrows' `enabled` check.
- It also wraps `filterMemorizedMageSpells` / `filterMemorizedPriestSpells`: the stock ones clamp `currentSpellLevel`
  to 9 / 7, which put the book back on page 9 / 7 one frame after the arrow (seen in the first in-game run).
- A page is a placeholder past the engine's levels (9 / 7), not past the character's `maxMagePage`.
- UI mods that rename the stock functions (Infinity UI++, LeUI: not checked) get no arrows; a log line says so.

## API
- `IEX_SpellPages_SetMax(book, n)`: `book` = `'mage'` or `'priest'`; at least `n` pages (highest value wins).
- `IEX_SpellPages_GetMax(book)`, `IEX_SpellPages_Status()`.
- `IEX_SpellPages.setEngineLevel(book, n)`: the hook the real extra levels will fill in. On a wizard page past 9 it
  sets the wizard screen's level to 9 (`mageScreen:SetSpellLevel(8)`), the level the relocated spells live on.
- `IEX_SpellPages_SetLevel(resref, n)` / `IEX_SpellPages_ClearLevel(resref)`: show a known spell on page `n` of its
  book (display only, as the HLA pages); `ClearLevel` also takes an HLA off its page.

## Test
`bash tools/spellpages/run_linux.sh <outdir> 1` (option on: Player1 a level 20 Cleric/Mage, wizard book walked 1 -> 10
-> 1, priest 1 -> 8 -> 1, vanilla tab 3 after the last page) and `... <outdir> 0` (no arrows). Own Xvfb display :97,
muted. 2026-12-10, libiex.so of main 7330107, stock UI: 47/47 and 4/4 PASS, no Lua error. Screenshots in
IEX-data/spellpages-test-2026-12-10/.
HLA: `SP_MODE=hla ... <outdir> 1` (Player1 Cleric/Mage 20 with 2 level 9 / 7 slots written into
`m_memorizedSpellsLevelMage[8]` / `Priest[6]`, learns SPWI922 + SPPR725 by op147 and SPWI925 + SPPR728 by
`AddSpecialAbility`, memorizes them, quick save copied as `000000098-HLA PAGES`), then
`SP_MODE=hlaoff SP_SAVEKEY='HLA PAGES' SP_SEEDSAVE=<that folder> ... <outdir> 0`. 18/18 and 6/6 PASS
(IEX-data/spellpages-test-2026-12-10/hla/).

Label (tabs hidden): `SP_MODE=label SP_SAVEKEY='HLA PAGES' SP_SEEDSAVE=<HLA PAGES save> ... <outdir> 1` (mage 1 / 9 /
10, priest 1 / 7 / 8: label text, 0 stock tab visible, arrows, HLAs on 10 / 8) and `SP_MODE=hlaoff ... 0` (the 9 / 7
stock tabs visible). 2026-12-10: 20/20 and 8/8 PASS, screenshots in IEX-data/spellpages-test-2026-12-10/label/.

## Not done / not checked
- Option off: the vanilla tab last clicked stays highlighted when the page is changed from Lua (stock behaviour). The menu file's comments must be `--` (a `//` line broke IEXSP.MENU).
- HLA pages: casting from the action bar / innate list is unchanged (engine level 9 / 7). Not checked: sorcerer /
  shaman books, a level 9 page with both normal and HLA spells memorized and a rest in between.
- Infinity UI++, LeUI, Dragonspear UI++ books. Keyboard shortcuts. Options screen entry. Art for the arrows (text
  `<` `>` for now). Sorcerer / shaman views use the same menus: not tested separately.
