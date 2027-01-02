# Extra spell levels (engine storage)

Date: 2026-12-10. Branch `feature/spell-pages` (on top of the spell book arrows, docs/SPELL_PAGES.md). Engine study:
ee-decomp `docs/limits/spells.md` (sections 1, 4, 10, 11). Clean room: no EEex code read or used.

## What John decided (2026-12-10)
- Real engine levels, generic N levels set by mods (2DA + Lua API, the highest value wins).
- **IEX adds no spell.** The extra levels are a tool for modders: off and unused by default.
- Option off by default. Once a save uses the new levels, going back (option off, IEX removed) is to be avoided
  (John, 2026-12-10: no hard warning; nobody loads a save with a different mod set).
- HLA handling = a WeiDU install choice with 4 options:
  1. HLA spells on a level of their own: 10 (wizard) / 8 (priest). Slots, two sub-choices at install:
     a. a logical continuation of the existing progression (new column 10 / 8 in MXSPLWIZ, MXSPLPRS... written by the
        installer);
     b. one slot granted each time an HLA spell is picked.
     c. a repeatable HLA "Epic Spell Slot" (up to 5 picks), one slot each (idea: twicetested.444).
  2. HLA spells stay on 9 / 7, with one reserved extra slot per HLA spell picked.
  3. HLA spells become innate abilities, 1 use per day per pick.
  4. As the base game (**default**).
  Option 1 needs this storage; 2 and 3 do not (planned only, nothing built).

## Phase 1: storage (done, tested on Linux and Windows)
### Design
- The engine's sprite keeps its 7 priest, 9 wizard and 1 innate lists at their offsets (Lua mods read them). Nothing in
  the sprite moves or grows.
- IEX keeps every CRE spell record past those arrays (priest level 8+, wizard 10+, innate 2+) in a side block per
  creature (`spell_levels.cpp`, `std::unordered_map<sprite, Extras>`), allocated only when the option is on and the
  creature has such a record.
- CRE format unchanged: the records are ordinary known (0xc) / memorization (0x10) / memorized (0xc) records. The
  engine's 17 memorization records stay first, in its order (priest 1-7, wizard 1-9, innate); the extra ones come after.
  Records are kept byte for byte.
- Load (`spell_levels_logic.h` `Split`): before `CGameSprite::Unmarshal(BYTE* cre, int size, WORD facing)` the CRE is
  copied, the extra records are taken out of the copy (counts lowered, kept records compacted in place, memorized
  records left where they are: the engine reaches them through the kept records' start index) and stored. The engine
  never sees a level it has no array for.
  - This also guards today's unbounded indexing: stock MERLIN.CRE has an innate record at level 6 that the engine
    writes into `m_memorizedSpellsPriest[2]`. Option on: the record is kept in IEX storage, unused, with a log line
    (`Extra spell levels: creature 'MERLIN': 1 known ... (innate records past level 1: kept, unused)`). Option off:
    the engine's behaviour, unchanged.
- Save (`Append`): after `CGameSprite::Marshal(BYTE**, int*, WORD*, BYTE)` (marshal.cpp's existing hook; covers the
  save game's party / NPC records, area creature stores, character export, `CGameSprite::Copy` and multiplayer) the
  CRE is rebuilt with the extra records appended to each spell section; the equipment / items / effects sections move,
  their header offsets follow. A creature without extra records is not touched: same bytes as without IEX.
- Lifetime: the block of a sprite is erased at its Unmarshal (a reused address never inherits it) and in its destructor.
  `CGameSprite::Copy` (simulacrum, projected image) marshals and constructs: the clone gets a copy [inferred from the
  code path, not run].
- Derived stats (`m_memorizedSpellLevels`, `CDerivedStats::Reload`, the 0x100 snapshot of CGameSprite05) are not
  involved: slot counts of extra levels live in the side block's level records (base / count as in the file). Phase 2
  decides how effects change them.

### Call sites (engine description, `engine/*.iexd`)
| What | Linux 2.7.3 | Windows 2.7.3 |
|---|---|---|
| `CGameSprite::Unmarshal(BYTE*, int, WORD)` | 0x4a0ce0 (symbol already there) | 0x37a3e0 (symbol added) |
| its only direct call (CRE constructor) `IEX.spelllevels.unmarshal.site.0` | 0x4b4f49 | 0x343114 |
| `~CGameSprite` complete destructor | 0x4a7130 (`D1`) | 0x343cc0 (symbol `_ZN11CGameSpriteD1Ev` added) |
| its direct calls `IEX.spelllevels.dtor.site.N` | 8: 0x4a8818 (deleting dtor) 0x4a888d 0x4a8a63 0x4a9e90 0x4b48db 0x4b61cd 0x4b6772 0x4b6ad0 | 1: 0x1a463f (deleting dtor 0x1a4630, vtable slot 0) |
| `CGameSprite::Marshal(BYTE**, int*, WORD*, BYTE)` | marshal.cpp call sites (4) | marshal.cpp call sites (4) |
Found by scanning the executable sections for `E8` / `E9` rel32 to each target (only `call`s, no `jmp`). Each site is
checked at install (`CallTarget(site) == function`); a mismatch installs nothing and logs why.

### Option
Baldur.lua `SetPrivateProfileString('IEX','Extra Spell Levels','1')`, or env `IEX_EXTRA_SPELL_LEVELS=1` (env first).
Engine Fixes tab entry 'Extra Spell Levels' (with the save warning). Feature point `extraSpellLevels`
(`IEX_NativeHooks`), `IEX_Features.extraSpellLevels`. Read once when the engine's Lua is ready (before any creature
loads); a change needs a restart. Off: no hook installed at all.

### Lua API (phase 1)
Levels are 1-based spell levels and must be past the engine's (priest 8+, mage 10+, innate 2+). `book` = `'priest'`,
`'mage'` (or `'wizard'`), `'innate'`, or the CRE type 0 / 1 / 2. Errors when the option is off.
- `IEX_SpellLevels()` -> `{installed, wanted, why, creatures, loaded, saved, guarded, freed, appendRefused, sites}`.
- `IEX_SpellLevels_Get(sprite)` -> `{ priest = { [8] = { known = {resref...}, base, count, memorized = {{resref,
  flags}...} } }, mage = { [10] = ... } }` (`base` / `count` only with a memorization record), or nil.
- `IEX_SpellLevels_AddKnown(sprite, book, level, resref)` (false if already known), `IEX_SpellLevels_RemoveKnown`.
- `IEX_SpellLevels_SetSlots(sprite, book, level, base [, count = base])`.
- `IEX_SpellLevels_Memorize(sprite, book, level, resref [, flags = 1])` (bit 0 = not yet cast; no slot check yet),
  `IEX_SpellLevels_Unmemorize(sprite, book, level, resref)`.
- `IEX_SpellLevels_Clear(sprite)`.
The books show and memorize them (phase 2a), rest re-arms them (2b), the action bar casts them (2c).

### Tests
- Host: `spell_levels_test` (ctest, `tools/spelllevels/unit_test.cpp`): 27 checks (vanilla CRE untouched, split,
  engine view equal to vanilla, append after the 17, round trip byte-identical, empty sections, broken files never
  touched, odd layout refused). With a folder of CREs as argument: every CRE of the game (4735 extracted from the BIFFs
  of the 2.7.3 Linux test game) round-trips; only MERLIN.CRE has records past the arrays (1 innate at level 6).
- In game, `tools/spelllevels/run_linux.sh` (own Xvfb :97, muted) and `run_wine.sh` (Windows DLL, headless gamescope,
  muted null sink, no game stream seen). Results 2026-12-10 in `IEX-data/spelllevels-test-2026-12-10/`:
  | Run | Linux | Wine (Windows DLL) |
  |---|---|---|
  | `save`, option on: priest 8 SPPR701 known, 2/2 slots, 2 memorized (one cast) + wizard 10 SPWI901 known, 1/1, memorized; MERLIN created (guarded); quick save | 9/9 PASS | 9/9 PASS |
  | saved CRE of Player1 (`gam_cre.py`): 19 level records, 17 in engine order then priest 8 / wizard 10, records exact | yes | yes |
  | `load` of that save, option on: Player1's extras back exactly; save again | 3/3 PASS, spell sections byte-identical | 3/3 PASS, byte-identical |
  | `plain`, option off vs option on (no extra level): party CREs | same size; only differences = 1 byte per effect record (+0x64), the same bytes that differ between two option-off runs | same |
- Not run: a save with extra records loaded with the option off or without IEX (expected to corrupt: the engine
  indexes past its arrays; the option text says to avoid going back), `CGameSprite::Copy`, multiplayer, character
  export / import.

## Phase 2a: the books (done, tested on Linux and Windows)
`lua/IEX_SpellPages.lua`, when `IEX_Features.extraSpellLevels`:
- Pages: the book has as many pages as the highest of the engine's, `IEX_SpellPages_SetMax`, `IEXSPLVL.2DA` and the
  highest level the character has in IEX storage. `IEXSPLVL.2DA`: columns `MAX_PRIEST`, `MAX_MAGE` (spell levels), one
  row per mod (any label), the highest value wins; read once. Arrows (and hidden tabs) show as soon as a book has more
  pages than the engine's, even with the 'Spell Book Arrows' option off.
- `characters[id].priestSpells[n]` / `mageSpells[n]` (n past 7 / 9) are filled from `IEX_SpellLevels_Get` in the
  engine's entry shape (resref, name / description strrefs and icon from the SPL, level = n - 1, index,
  memorizedCount, castableCount = copies with flags bit 0); `<book>Details[n]` = { maxMemorized = slot count,
  slotsRemaining }. After the HLA entries moved to that page, if any.
- Memorize / unmemorize: `CScreenWizSpell` / `CScreenPriestSpell` `MemorizeSpell(level, knownIndex)` and
  `UnmemorizeSpell(level, memorizedIndex)` index the sprite's arrays without a bound check: the tolua methods are wrapped in the screens' class metatable. A level past the engine's goes
  to `IEX_SpellLevels_Memorize` (refused when the memorized copies reach the slot count) / `_Unmemorize` (bottom row
  copies of stored pages get negative memorizedIndex values, never an engine index); the engine never gets such a
  level. If the methods cannot be wrapped, stored entries get level = nil: a stock memorize call fails in Lua, not in
  the engine.
- Test `run_linux.sh <out> book 1 "" <save of the 'save' run>` with `SL_EXTRA_INI="SetPrivateProfileString('IEX',
  'Spell Book Arrows','1')"` (and `run_wine.sh`, same arguments): wizard book 10 pages from the stored level, page 10
  lists SPWI901 / SPWI902 (name and icon from the SPL), 1 slot, memorized copy in the bottom row; memorize refused with
  no slot left; unmemorize; memorize SPWI902; priest page 8 lists SPPR701 (2 memorized, 1 castable), 2 slots; back to
  page 7 = engine page; quick save holds the change. Linux 19/19, Wine 19/19 (2026-12-10). Spell pages regression with
  this build (Extra Spell Levels off): label 20/20, hlaoff 8/8, pages 47/47. Screenshots:
  IEX-data/spelllevels-test-2026-12-10/book-overview.png.

## Phase 2b: rest (done, tested on Linux and Windows)
- `CGameSprite::Rest(int bRestoreSpells, int bAutoSave)` call sites (Linux 6, Windows 5; `callsite` lines of the
  descriptions): after the engine (or the IEX hook already there: multiclass hooks the same sites; IEX_SpellLevels
  installs after it and calls it, found through its call-site thunk), when spells are restored, the stored levels follow
  the engine's rule: the first <count> memorized copies get flag bit 0 (castable) back; a sorcerer's wizard levels / a
  shaman's priest levels are rebuilt, <count> copies per known spell, all castable.
- Test `run_linux.sh <out> rest 1 "" <save>` / `run_wine.sh`: SPPR701 #1 #0 with 2 slots -> RestParty() -> #1 #1,
  wizard 10 kept: Linux 4/4, Wine 4/4 (log: "Rest call sites already hooked by IEX (multiclass): chained").
- One Linux `save` run exited at the main menu after 2 s (no error in IEX.log or game.out, before any save was
  loaded); two reruns at once: 9/9. Not explained, not reproduced.

## Phase 2c: casting from the action bar (done, tested on Linux and Windows)
John's choice (2026-12-10, card "A. Barre d'action"): stored spells are cast from the action bar's spell list, like the
others. `spell_levels.cpp` "Casting":
- The engine casts from its own lists only: `CGameSprite::GetQuickButtons` builds the action bar's spell list (and the
  quick spell choices, and the "has a spell" test of the Cast Spell button) from the 7 priest + 9 wizard memorized lists; the cast actions `CGameSprite::Spell` / `SpellPoint` spend the copy in `DecrementMemorized`, which looks it up in the list of the SPL's level clamped to 7 / 9; `HaveSpell` (triggers)
  reads the same lists.
- For the length of one call of these four functions, the creature's castable stored copies (flag bit 0) are appended
  to its top priest list (level 7) / wizard list (level 9): IEX's own list nodes and records, linked into the
  engine's `CPtrList` (head / tail / count) and unlinked after the call. Nothing in these calls frees a node of these
  lists. Nested calls for the same creature (a cast refreshing the toolbar) see them once. After `Spell` /
  `SpellPoint` the flags of the shown copies go back to the storage.
- Prepared casters: the engine clears the bit of the copy it found (first match, the engine's own copies come first).
- Sorcerer (wizard book) / shaman (priest book): the engine uses up one copy of every distinct spell of the list
  (`ShareSpellSlots`), shown copies included. `ResolveCast` (spell_levels_logic.h): when the cast spell (the action's
  string 1, else its SPELL.IDS number decoded as `CGameAIBase::DecodeSpell` does) is a stored one and not in the
  engine's own list, the engine's copies get their flags back and only the cast spell's stored level pays; otherwise
  the shown copies are left alone.
- The SPL's own level must be at least the engine's top level (wizard 9, priest 7), as for HLA spells: an SPL of level 5
  stored at level 10 would be looked up in the level 5 list and the cast fails (no crash, the engine's "no copy" path).
- Call sites (`callsite` lines): `GetQuickButtons` Linux 14 (0x2cf6d6 ... 0x39fa62), Windows 11 (0x263512 ...
  0x2f4bee), new; `Spell`, `SpellPoint`, `HaveSpell` already listed (metamagic). All four or nothing; metamagic's
  silence hooks on the same sites are chained (`HookAllSites`, through the call-site thunk).
- The Lua method `sprite:GetQuickButtons()` (Bubb's Spell Menu `B3SpelEx.lua`, IEX's EEex keybinds / spell helpers)
  has no call site: `lua_methods.cpp` sends calls of that engine function to `LuaQuickButtons`
  (`SetNativeMethodOverride`), which shows the stored copies around the engine call (IEX issue #5, 2026-12-16;
  counter `luaQuickCalls`). Casting from that list goes through `sprite:ReadySpell(data, 0)`, which reads no spell
  list, then the hooked `Spell` / `SpellPoint`. Test mode `luacast` (same seed as `cast`).
- The books refuse memorize / unmemorize on stored levels for sorcerers (mage book) and shamans (priest book): those
  levels are rebuilt at rest (2b).
- Not covered: `CGameSprite::SetMemorizedFlag` callers (party heal, `FireSpell` paths of some opcodes),
  quick spell slots holding a stored spell after a reload (not tested).
- `IEX_SpellLevels()` adds `castSites`, `shownCalls`, `castUsed`.
- Test `run_linux.sh <out> cast 1 "" "<SLC SAVE>"` / `run_wine.sh`, seed = the `book` run's quick save
  (`IEX-data/spelllevels-test-2026-12-10/000000095-SLC SAVE`: priest 8 SPPR701 #1 #0, wizard 10 SPWI902 #1; Player1
  has no engine priest / wizard copy). Player1 as cleric/mage 20/20: the action bar list (state 103) has 2 entries
  (tooltips "Shield of the Archons", "Spell Trap"); entry 2 casts SPWI902 -> storage `SPWI902#0`, priest untouched,
  list down to 1 entry; entry 1 casts SPPR701 -> `SPPR701#0,SPPR701#0`. As a sorcerer, wizard 10 with 2 slots,
  SPWI902 x2 + SPWI908 x2: list of 2 entries, casting SPWI902 leaves one castable copy of each; quick save.
  Results 2026-12-10: Linux 19/19, Wine (Windows DLL) 19/19; the dialog log shows "Casts Spell Trap" / "Casts Shield of
  the Archons". Casting call sites hooked: Linux 19, Windows 17. Screenshots: `IEX-data/spelllevels-test-2026-12-10/cast/`
  (`overview.png`). Regression with this build (Linux): save 9/9, load 3/3, book 19/19, rest 4/4, plain option 0 1/1,
  option 1 1/1. Host test: 40 checks (adds DecodeSpellId, ResUpper, ResolveCast for prepared / sorcerer cases).
- The earlier unexplained Linux exits at the main menu: one more seen (`plain 1`), core dump = SIGSEGV in
  `DrawInit_GL` (`CVidMode::SetDisplayMode`, GL init on Xvfb, a Wine run going at the same time), before any IEX
  feature code runs; rerun 1/1.

## Phase 2d: slots from the class tables (done)
- The engine's slot rules are generic in the spell level: `CRuleTables::GetMaxMemorizedSpellsMage(type, stats, kit,
  level)` / `GetMaxMemorizedSpellsPriest(type, stats, level, &wisBonus)` read the column
  named after the level in MXSPLWIZ / MXSPLSRC / MXSPLDD / MXSPLBRD and MXSPLPRS / MXSPLDRU / MXSPLSHM / MXSPLPAL /
  MXSPLRAN (+ MXSPLWIS); a missing column gives the table default, 0 in all stock tables. Only their callers stop at
  9 / 7 (chargen, level up, dual class).
- `RefreshSlots` (spell_levels.cpp "Slots"): for every extra level up to the configured maximum, the creature's stored
  slot count (base = count) follows the tables when they give it a slot or it already has a record of that level.
  Run at rest (before the copies are re-armed), when an HLA spell is picked, and when a book opens
  (`IEX_SpellLevels_RefreshSlots(sprite)`, called by IEX_SpellPages). Excluded: the HLA level with install option 1b.
- Maximum levels: IEXSPLVL.2DA (`MAX_PRIEST` / `MAX_MAGE`, read by the core too now) and the HLA install choice
  (wizard 10 / priest 8). `IEX_SpellLevels()` gives `maxPriest`, `maxMage`, `slotRefreshes`.
- Windows: `GetMaxMemorizedSpellsPriest` symbol added (0x2421a0, decompilation address, prologue checked).

## Phase 2e: opcodes 42 / 62 on the extra levels (done)
- The engine rebuilds its slot counts on each effect pass (`CDerivedStats::Reload` copies the sprite's level records,
  then op42 / op62 `ApplyEffect` change the copies). The extra levels follow the same rules
  without a hook: each time IEX uses a stored level's slots (rest, `IEX_SpellLevels_Get`, so the books and memorize),
  it reads the creature's opcode 42 / 62 effects from the equipped then timed effect lists (the engine's order) and
  applies them to the stored counts (`sl::ApplySlotEffects`).
- Rules, carried on past 9 / 7: flags 0 doubles levels 1..amount (amount 12 doubles wizard 10..12); flags 0x200 doubles
  level `amount`; else bit mask (bit 9 = level 10) + amount on levels that have slots. Bit 31 is ignored by the
  engine and by IEX, so **0x80000200 = wizard level 10 alone** (a plain 0x200 means "double one level"). Priest 8 =
  bit 7, no clash.
- `IEX_SpellLevels_Get`: `base` / `count` with the effects, `storedBase` / `storedCount` = the record.
  `IEX_SpellLevels()`: `slotEffects` (times an effect changed an extra level), `effectLists` (1 = offsets found).
- Tests: host 12 checks (order of +N and doubling included); in game (mode `hla`, after the HLA picks, 5 slots):
  op42 amount 2 flags 0x80000200 -> 7 (stored 5), then op42 amount 10 flags 0x200 -> 14; the book shows Memorized 0/14.

## Real spell level protections for levels 10+ (item 3, 2026-12-10; replaces choice A below)
- A spell of level 10..99 is stopped only by a protection of its own level, as levels 1-9 are with the engine. The
  protections use the engine's own opcodes with the level past 9: op102 (immunity) and op199 (reflection) parameter 1
  = level; op200 (Spell Turning), op201 (Spell Deflection), op259 (Spell Trap) parameter 2 = level, parameter 1 = levels
  left. The engine ignores those levels; IEX reads them from the target's effects (equipped then timed lists, delayed
  timings 3-8 not yet active; `sl::ProtectionsAt`).
- How: the two `CheckAdd` call sites (as before). For an effect of level 10+, IEX shows the protections of its level
  in the level 9 entries of the target's active stat block (CDerivedStats m_spellLevelImmunity +0x398,
  m_bounceLevel +0x548, m_bounceLevelDecrement +0x570, m_immunityLevelDecrement +0x5c0, m_trapLevel +0x920 Linux /
  +0x928 Windows; m_bAllowEffectListCall picks m_derivedStats or m_tempStats), runs CheckAdd with level 9, then puts
  everything back. New bounce list records (sprite m_bounceList +0x4eb0 / +0x4ec8) and the copies in their projectiles
  get the real level: a turning / deflection / trap uses up that many levels (`CBounceList::Process` subtracts the
  record's level from every effect of that opcode), a reflected spell keeps its level for the caster's protections.
  So the engine's own code does the rest (feedback, projectile back to the caster, op261 restore: clamped to 9 by the
  engine).
- Vanilla protections (globes, Spell Immunity, Spell Turning...) cover 1-9 only: a level 10+ spell goes through them.
- Not done: the portrait icons of op200 / 201 / 259 past level 9 (the engine's ApplyEffect skips them); an op261
  restore of a trapped level 10+ spell restores a level 9 one (engine clamp).
- `IEX_SpellLevels()`: `protectionClamped` (effects of level 10+ checked), `protectionStopped` (of those, stopped).
- Tests: host 4 checks (`ProtectionsAt`). Mode `prot`, option on: op102 level 9 stops 9, not 10; op102 level 10 stops
  10, not 11; op199 level 11 reflects 11 (the copy raises Player1's STR); op200 / 201 / 259 at level 12 / 13 / 14 with
  exactly 12 / 13 / 14 levels stop one spell of that level and let the second through (used up by the real level).
  Linux 15/15, Wine 15/15; option off 4/4 (engine as before). Regression: save 9/9, plain 1/1, classlv 22/22, cast 19/19.

## Phase 2f: spell level protections (John's choice A, replaced by item 3)
- `CGameEffect::CheckAdd` (the gate of `CGameSprite::AddEffect`) compares the effect's spell level with the level
  protections only for levels 0..9: level reflection (op199), Spell Turning (op200), Spell Deflection (op201),
  Spell Trap (op259) and level immunity (op102). A spell whose SPL level is 10+
  went through all of them.
- With the option on, IEX hooks the two `CheckAdd` call sites (Linux 0x1efd95 / 0x42abbd, Windows 0x1a6e16 /
  0x387406, `callsite` lines): an effect of level 10..99 is checked as level 9 and gets its level back when CheckAdd
  returns. A turned or trapped copy is made inside CheckAdd, so it keeps level 9 and uses up 9 levels of the
  protection. Levels 100+ are not spell levels: left alone. The tickEffectAdd hook point (sa_feats.cpp) hooks the
  same sites; its check now follows IEX call-site thunks, so both chain in any order.
- HLA spells moved to wizard 10 / priest 8 are not concerned: their SPL files stay level 9 / 7.
- `IEX_SpellLevels()`: `protectionSites` (2), `protectionClamped` (effects checked as level 9).

## IEX spell numbers for levels 10+ (item 4, 2026-12-10; replaces choice A below)
- With Extra Spell Levels on, SPPR / SPWI spells of SPL level 10..99 get IEX numbers: priest `10000 + level * 100 +
  nn` (11000-19999), wizard `20000 + level * 100 + nn` (21000-29999); nn = the last two characters, read as the
  engine does. SPWI1001 = 21001, SPPR1203 = 11203. Those numbers decode back to SPWI<level><nn> / SPPR<level><nn>.
  Priest levels 8 / 9 keep the engine's numbers (18nn / 19nn already decode right). Other names (no SPPR / SPWI) keep
  the engine's formula.
- How: every call of `CGameAIBase::EncodeSpell` / `DecodeSpell` is hooked (Linux 10 + 15, Windows 10 + 14 sites,
  `callsite` lines; Windows `EncodeSpell` symbol 0x1565b0 added); the result string goes through the engine's
  `CString::operator=`. So SPELL.IDS lines (`21001 WIZARD_MY_SPELL`), `Spell()` / `SpellNoDec()` / `HaveSpell()` by
  number, `SpellCast()` / `SpellCastOn()` trigger numbers and wild surge 65 (a random spell of the same hundred) work.
- Lua: `IEX_SpellLevels_SpellNumber(resref, level)`, `IEX_SpellLevels_SpellResref(number)`. Status: `numberSites`,
  `numbersEncoded`, `numbersDecoded`, `lastNumber`.
- Without the option (or without IEX) a script number of 21001 decodes to the engine's "MARW001": use the resref
  forms in mods that must also run without it.
- Tests: host 7 checks. Mode `ids` (`ids/ovr`: SPWI1001 = SPWI902 with level 10): Lua numbers, SPWI1001 memorized on
  wizard 10, `Spell(Player2, 21001)` casts it (copy used up), the cast's SpellCast trigger numbered 21001. Linux 7/7,
  Wine 7/7. Regression: cast 19/19, save 9/9, prot 15/15.

## Spell numbers (John's choice A: no IEX numbering; replaced by item 4)
- Spell numbers (SPELL.IDS, `Spell(Myself, WIZARD_X)`) are `type * 1000 + level * 100 + last two digits`:
  `EncodeSpell` takes the level from the SPL header, `DecodeSpell` maps 1xxx SPPR, 2xxx SPWI, 3xxx SPIN, 4xxx SPCL,
  anything else MARW (ee-decomp `docs/limits/spells.md` 2.1). The level digit is a single digit: a level 10 wizard
  spell has no number of its own. `EncodeSpell` gives 2000 + 1000 + nn = 3nn, which decodes to an innate SPINxnn.
- So spells of SPL level 10+ (wizard) / 8+ (priest) are cast and tested **by resref**: `SpellRES`, `SpellNoDecRES`,
  `ForceSpellRES`, `ReallyForceSpellRES`, `ApplySpellRES`, `HaveSpellRES`. The engine
  reads the resref (string1) first in all of them, and IEX's casting from the stored levels uses it too.
- Scripts that match a trigger by number (`SpellCast(..., n)`) see the encoded value above for such spells.
- HLA spells moved to wizard 10 / priest 8 keep SPL level 9 / 7, so their numbers do not change.

## Native learning (item 1 of "real spell levels", 2026-12-10)
- Every known spell the engine adds goes through `CGameSprite::AddKnownSpell(res, level, list, type)`, directly or
  through `AddKnownSpellPriest` / `AddKnownSpellMage` (list = `&m_knownSpells*[level]`, no bound check). Opcode 147
  and `AddSpecialAbility` pass SPL level - 1, so a level 10 SPL wrote past the engine's arrays before.
- Hook (`spell_levels.cpp` "Learning", pure rule `LearnTarget` in `spell_levels_logic.h`): priest / wizard level past
  the engine's lists and below the configured maximum -> IEX storage (known record, then the slots are refreshed);
  past the maximum or negative -> refused (engine BOOL 0, no engine call); else the engine.
- Call sites: `IEX.spelllevels.learn.site.N` (AddKnownSpell callers: AddNewSpellsPriest, AddSpecialAbility and its
  constprop clone on Linux; on Windows also the two book wrappers, which call it), plus on Linux
  `.learnpriest.site.N` / `.learnmage.site.N` (the wrappers tail-jump, so their callers: opcode 147, both
  MakeDualClass, AddChosenSpellsToKnown, AutoPickMageSpells, Cheat_GiveAllSpells, ProcessAI). Unmarshal is excluded
  (the load path already keeps extra records out). Linux 24 sites, Windows 6.
- WeiDU `ADD_KNOWN_SPELL` writes CRE records; extra-level ones were already kept by the storage at load.
- Opcode 147 XP: XPBONUS.2DA `LEARN_SPELL` column = level (40 columns, 0 past 9 in the base game).
- Tests (`sl_body.lua` modes `learn` / `learnload`, test SPLs in `SP_OVERRIDE`): op147 x6 on priest 5 / 8 / 10, wizard
  10 / 12 (max 11), `AddSpecialAbility("XLWI11")`; priest 5 lands in the engine list, 8 / 10 / wizard 10 / 11 in the
  storage, wizard 12 refused; save then load: same. Linux 6/6 + 1/1, Wine 6/6 + 1/1.

## Class spells: priests' automatic spells, sorcerer / shaman picks (item 2, 2026-12-10)
- John's rules: IEX adds no spells; extra levels behave like the base game (priests know their class list, sorcerers /
  shamans pick at level up, wizards scribe); never ask for a pick that cannot be made.
- Class list of an extra level (`ClassSpells`, Lua `IEX_SpellLevels_ClassSpells(book, level)`): `SPWI<level><nn>` /
  `SPPR<level><nn>` files (nn 01-99; `SPWI1001` still fits 8 characters) then the IEX list of that type and level
  (IEXSPLST.2DA rows with LEVEL 8+ / 10+, `IEX_SpellList_Add`; spell_lists.cpp now keeps levels 1-99, and only levels
  the engine has turn its call-site switch on). Kept: file present, header type and level match, not hidden in
  HIDESPL.2DA.
- Priests: after `CGameSprite::AddNewSpellsPriest` (6 call sites each build: level up, dual-class, chargen), a
  cleric / druid / ranger / paladin (and multiclass parts) with slots at an extra priest level learns that level's
  spells it can use: cleric bit 0x40000000 / druid bit 0x80000000, alignment bits (`PriestAutoUsable`).
- Sorcerers / shamans: `CScreenCreateChar::ShowNextSpellScreen` (2 sites): when the engine has nothing left on its own
  levels, the first extra level whose SPLSRCKN / SPLSHMKN column grew opens the engine's `CHARGEN_CHOOSE_SPELLS` menu
  (Lua tables filled by `lua/IEX_SpellLevelPicks.lua`), picks = growth capped to the spells the character can still
  learn there (sorcerer: not 0x4000; shaman: not bit 31, alignment). No spell: no screen. Done goes through
  `AddChosenSpellsToKnown` -> the learning hook (item 1). Known rows are listed but cannot be picked (as the engine).
- Guards: `CancelMemorizeSpells` (1 site) runs on an extra level as on level 9 with nothing pending (it indexes a
  10-byte sprite array with the level); the spell list getters answer an empty resref for a level past the engine's
  (spell_lists.cpp `Original`: "SPWI10nn" overflows their 8-byte buffer), and the spellLists switch is turned on
  before an extra pick screen opens, for the Done button's specialist check (inlined on Windows).
- Not done (rare): high-level chargen straight to wizard 10 / priest 8 (ToB start XP stops below), wizard level-up
  picks (the base game has none: wizards scribe, item 1).
- Tests (`sl_body.lua` mode `classlv`, overrides `class/ovr` in IEX-data): real level-ups through the record screen.
  Cleric 16->17: priest 8 = SPPR801 + XLPRLS8 (SPPR802 no clerics, SPPR803 no good, SPPR804 hidden, SPPR805 level
  7: left out). Druid: SPPR801 / 802 / 803 / XLPRLS8. Sorcerer 19->20 (no wizard 10 spell: no screen), 20->21 (1
  usable spell for 2 picks: one pick; XW10X 0x4000 left out), 21->22 (2 picks among 3 new). Shaman 17->18 (2 picks),
  18->19 (1). Linux, Wine, LeUI, Infinity UI++: 22/22 each.

## Spell slot progression install component and WeiDU helper (item 6, 2026-12-10)
- John's choice: an IEX component, not installed by default, one choice in the group "Spell slot progression (full
  casters)": as far as the class tables go (component 9), up to wizard 10 / 12 / 15 / 20 (priest 8 / 10 / 13 / 18;
  components 10-13), or a typed wizard level (component 14, ACTION_READLN; priest = level - 2; empty or not 10-99 =
  as far as the tables go; WeiDU keeps the answer for reinstalls).
- Formula (John): level N+1 takes level N's column, moved down by the gap the table uses between its last two columns
  (MXSPLWIZ: 9 starts 2 character levels after 8, so 10 starts 2 after 9). It stops before a column that would have no
  slot on any row of the table.
- Tables: MXSPLWIZ (mages, specialists, multiclass mages), MXSPLSRC + SPLSRCKN (sorcerers), MXSPLDD (dragon
  disciples); MXSPLPRS (clerics, multiclass clerics), MXSPLDRU (druids), MXSPLSHM + SPLSHMKN (shamans). Bards
  (MXSPLBRD), paladins (MXSPLPAL) and rangers (MXSPLRAN) are not touched.
- IEXSPLVL.2DA gets a row `IEX_PROGRESSION <priest> <wizard>` (highest levels reached); the core turns Extra Spell
  Levels on when that row is there (as IEXHLA.2DA MODE 1), unless `IEX_EXTRA_SPELL_LEVELS` says otherwise.
- Helper for mods: `IEX_EXTEND_SPELL_TABLE` (INT_VAR `upto`, STR_VAR `table`, RET `max_level`), docs/MODDERS.md.
- With vanilla BG2EE tables, "as far as they go" = wizard 20 (MXSPLWIZ, MXSPLSRC, SPLSRCKN), priest 16 (MXSPLPRS) /
  20 (MXSPLSHM, SPLSHMKN). No spell on a level: slots stay empty, no pick screen, priests learn nothing.
- Tests: WeiDU (Linux build) on the vanilla tables, all 6 choices (typed 11 / empty / "abc" / 5). In game (mode
  `prog`, option left at 0, tables from the WeiDU run, `prog/ovr` in IEX-data): mage 19->20 (no spell at 10: no
  screen, 1 slot), cleric 19->20 (priest 9 XLPR9A learned, 1 slot), sorcerer 21->22 (one pick at 10 among 4, one at
  11 = XW11A, 3 slots at 11). Linux 12/12, Wine 12/12.

## Bards, paladins, rangers past their tables (2026-12-10)
- Not touched by the progression component (John), but a mod can extend MXSPLBRD / MXSPLPAL / MXSPLRAN itself, with
  `IEX_EXTEND_SPELL_TABLE` or by hand: new engine levels (bard 7-9, paladin / ranger up to 7) use the engine's slots,
  levels past 9 / 7 the IEX storage, as any class. With the vanilla tables and `upto = 0`: bard up to wizard 14 (7 from
  level 19, 10 from 28), paladin priest 16 (5 from 17, 8 from 23), ranger priest 17 (5 from 16, 8 from 22). Paladins
  learn the cleric list, rangers the druid list (priests' automatic spells); bards scribe like mages.
- Test mode `hybrid` (`hyb/ovr`: the three tables from WeiDU, IEXSPLVL `IEX_PROGRESSION 17 14`, SPWI1001, SPPR801;
  option left at 0): real level-ups bard 27->28, paladin 22->23, ranger 21->22: engine slots on bard 7 / priest 5 (3
  each), 1 slot on wizard 10 / priest 8, paladin and ranger know SPPR801 on priest 8, no pick screen; then memorize,
  book page 10 / 8 (screenshots), `SpellRES` cast from the extra level. Linux 20/20, Wine 20/20.

## HLA spells: SPL header on the new level (item 5, 2026-12-10)
- Both HLA install choices (components 7 / 8) now also run `IEX_HLA_SPELL_LEVELS`: every "GA_" spell of the HLA
  tables (LU*.2DA) that is a wizard SPL of level 9 gets level 10 in its header, a priest SPL of level 7 level 8
  (vanilla BG2EE: 17 files, SPWI920-925, SPPR721-730, SPPR751). Scrolls, op147 and the IEX book then see them as
  spells of their real level. `HlaTarget` takes both the old and the new header level (mods installed after IEX keep
  their own HLA spells on 9 / 7 headers).
- HLA spells picked before the install stay on the engine's level 9 / 7 with a level 10 / 8 header: they still cast;
  level protections see them as level 9 until item 3.
- Tests: WeiDU (Linux) on vanilla tables: 17 files; mode `hla` with the install's output (`hla5-0` / `hla5-1` in
  IEX-data): Linux 12/12 and Wine 12/12 for each choice.

## Still to do
- Level drain, dual-class and chargen recomputing the extra levels at once (today: at the next rest / book opening).
- Lua `sprite:GetQuickButtons()` (direct call: sees the engine's lists only), `SetMemorizedFlag` callers.
- Resref builders (2-byte level buffer, `GetPriestSpell` / `GetMageSpell`): spells.md 1.5; not used by IEX paths.

## Phase 3: HLA spells on their own level (install option 1, done)
- WeiDU (`weidu/IEX/IEX.tp2`), one group "HLA spells: level and slots" with two choices; not installing = as the base
  game (option 4, the default):
  - DESIGNATED 7 (1a): `IEXHLA.2DA` MODE 1 SLOTS 0, and the class tables get their next column: MXSPLWIZ / MXSPLSRC /
    MXSPLDD column 10, MXSPLPRS / MXSPLDRU / MXSPLSHM column 8 (`IEX_CONTINUE_SLOTS`: the last column moved down by the
    gap between the first rows where the last two columns have a slot). Stock result: wizard 10 from character level
    20 (9 starts at 18), sorcerer 10 from 20, cleric / druid 8 from 17 (7 at 14), shaman 8 from 16. Tested with WeiDU
    249 (Windows build under Wine) on a copy of the 2.7.3 test game.
  - DESIGNATED 8 (1b): `IEXHLA.2DA` MODE 1 SLOTS 1: one slot of that level per HLA spell picked.
  - Options 2 (HLA spells stay on 9 / 7 with one reserved slot per pick) and 3 (HLA spells as innate abilities, 1 use
    per day per pick): planned only, nothing built.
- Core: `IEXHLA.2DA` MODE 1 turns Extra Spell Levels on (whatever Baldur.lua says) and hooks the only
  `CGameSprite::AddSpecialAbility(res, 0)` call of `CScreenCreateChar::CompleteCharacterHighLevelAbilities`
  (used by level up and high-level chargen; Linux 0x338d1e, Windows 0x2b350e, consts
  `IEX.spelllevels.hla.site.N`; Windows `AddSpecialAbility` symbol 0x3499d0 added). A picked "GA_" spell whose SPL is a
  wizard spell of level 9 becomes a known spell of wizard level 10 in IEX storage, a priest spell of level 7 one of
  priest level 8 (`HlaTarget`); anything else goes to the engine as before. SLOTS 1: that level's slot count + 1 per
  pick; SLOTS 0: `RefreshSlots`. HLA spells picked before the install stay on 9 / 7. "AP_" abilities, CLAB "GA_"
  entries and op171 / op172 are not touched.
- `IEX_SpellLevels()` gives `hlaMode`, `hlaSlots`, `hlaSites`, `hlaPicked`.
- Tests (2026-12-10, `tools/spelllevels/probe/sl_body.lua` mode `hla`, `SP_OVERRIDE=<folder>` puts the install's
  files in override for the run): Imoen made a level 17 mage, +3M XP, real level up screens driven from Lua
  (proficiencies, HLA screen, Done). Picked SPWI920 / 921 / 922 / 923 / 925 (+1 non-spell pick): all 5 known at wizard
  level 10 in IEX storage, none on 9; 1b: 5/5 slots, 1a: 4/4 slots (MXSPLWIZ column 10 written by the WeiDU code);
  mage book page 10 lists them with Memorized 0/5; the save keeps them. Linux 10/10 and Wine 10/10 for each choice.
  Results in /mnt/e/Dev/IEX-data/spelllevels-test-2026-12-10/{hla-a,hla-b,wine-hla-a,wine-hla-b}, shots in hla/.
  Host tests: `Parse2da`, `HlaTarget`, `ContinueColumn` (53 checks).

## HLA choice 1c: the "Epic Spell Slot" HLA (2026-12-10, idea: twicetested.444)
- WeiDU DESIGNATED 15, third choice of the group "HLA spells: level and slots" (label `IEX-HLA-OwnLevel-EpicSlots`):
  `IEXHLA.2DA` MODE 1 SLOTS 2 plus rows `EPIC_MAGE IEXEPSW` / `EPIC_PRIEST IEXEPSP`; HLA spells on wizard 10 / priest 8
  (`IEX_HLA_SPELL_LEVELS`, as 1a / 1b); no column written in the slot tables.
- `IEX_HLA_EPIC_SLOTS` creates two SPLs (name / description from `weidu/IEX/lang/english/hla.tra`, icons of SPWI922 /
  SPPR726, one innate self ability, no effect) and adds `GA_IEXEPSW` / `GA_IEXEPSP` (MIN 1, MAX 99, NUM_ALLOWED 5) in
  the first free row of every LU*.2DA that holds wizard 9/10 / priest 7/8 "GA_" spells. Stock game: 30 tables (mages,
  specialists, sorcerer, dragon disciple, cleric kits, druid kits, shaman and their multiclasses); bard, paladin,
  ranger tables untouched. Mods' tables with such spells get it too.
- Core: wizard 10 / priest 8 slots = the class table's own slots (none in the stock tables; some with the spell slot
  progression component, plus the engine's +1 for specialist kits and the wisdom bonus for priests) + one per pick.
  The picks are counted from the engine's own HLA markers (opcode 313, resource IEXEPSW / IEXEPSP, one per pick, added
  by `CompleteCharacterHighLevelAbilities` and saved with the creature; the HLA screen counts NUM_ALLOWED from them),
  in `RefreshSlots` (`HlaMarkerCount`). A pick in `HookHlaAdd` (same `AddSpecialAbility` call site) grants nothing
  and adds its slot at once. Picked HLA spells give no slot. Counter `hlaEpic` in `IEX_SpellLevels()`.
  First version (69545f7) kept the picks in the stored count only and skipped that level in `RefreshSlots`: with the
  progression component the table's slots of wizard 10 / priest 8 were lost (found by the end-to-end test).
- Why not opcode 42 / 62 in the SPL (first plan): their "+N on level X" mask form only adds to a level that already
  has a slot (engine rule kept for 10+ / 8+); with no slot from the tables the first pick would do nothing. Stored
  slots also survive saves without any effect on the creature. Opcode 42 / 62 effects still apply on top.
- Sorcerers / shamans: casts per day of each known spell = slots (copies rebuilt at rest), as for their other levels.
- Tests (sl_body.lua modes `epic` mage, `epicsorc`, `epiccler`, `epicload`; install files in
  IEX-data/spelllevels-native-2026-12-10/hla5-c): the HLA list shows "Epic Spell Slot" (canAdd, count 0); mage picks 2:
  wizard 10 2/2 stored, 5 HLA spells known there, op42 checks as mode `hla`, book page 10, save; reload: 2 stored
  slots back; sorcerer picks 2: after rest 10 castable copies for 5 known spells; cleric picks 5 (all its HLA picks
  but the spells): priest 8 5/5, book page 8. Linux 13/13, 14/14, 11/11, 1/1; Wine the same. The test's
  thief-made-sorcerer stops on a level 3 spell screen with no enabled spell: the same with IEX off.
- End-to-end test (2026-12-11): private copies of the 2.7.3 test game (Linux and Windows), IEX installed from the
  branch package with WeiDU 251: core + spell slot progression (table max: wizard 20 / priest 20) + choice 1c. Modes
  `epic` / `epiccler` / `epicsorc` / `epicshm` (Imoen made a mage / cleric / sorcerer / shaman, real level up, HLA
  screen shows "Epic Spell Slot" by name, picks), a self-target HLA spell cast (SPWI920 / SPPR721) from the action bar
  (sorcerer: SpellRES, the spell is past the list's first page), save; `epicload` on each save: slots kept, cast.
  Results in IEX-data/spelllevels-native-2026-12-10/e2e, shots in sad0/bg-docs assets/iex-spell-levels/e2e.

## UI mods: LeUI and Infinity UI++ (study, 2026-12-10)
Branch `feature/spell-levels-ui`. Test: `tools/spelllevels/run_ui.sh <leui|uipp> <out> <book|cast> <build> <seed>`
(private copies of `$IEX_GAMES/leui` = LeUI 4.9.1, `$IEX_GAMES/uipp` = Infinity UI++ 1.4; their own M_*.lua kept,
window 1920x1080). Code of main e1108d4, no change; screenshots in IEX-data/spelllevels-ui-2026-12-10/.
- Action bar casting (`cast`): native, same result with both UIs (19/19 each): the list shows priest 8 / wizard 10.
- LeUI (`book` 19/19): keeps the stock function names, the 864x710 book and the level tabs at the stock places, so the
  arrows, the label, the stored pages, memorize / unmemorize all work as in the stock UI. Only gap: its own big
  page-turn buttons on the book's sides stop at `maxMagePage` / `maxPriestPage` (9 / 7).
- Infinity UI++ (`book` 17/19): its own layout (1280 px wide, "Known: Level n" with its own < > buttons, a memorized
  pane listing every level). Gaps: (1) IEX's arrows and label are injected at stock positions, on top of its
  portraits; (2) its < > stop at 9 (`rgIncrementMageBookLevel`) / 7; (3) `refreshPriestBook` clamps
  `currentSpellLevel` to 7, so priest page 8 shows level 7; (4) the memorized pane (`rgBottomSpells`, rows built for
  levels 1-9 / 1-7) has no row for the extra levels; (5) `unmemorizeMageSpell(level, slot)` / priest only know
  levels 1-9 / 1-7. Wizard page 10 known list and memorize already work (screen methods wrapped by IEX).
- Done on this branch (lua/IEX_SpellPages.lua, ui/IEXSP.menu): the UI mod is detected at menu load (Infinity UI++:
  `rgIncrementMageBookLevel`; LeUI: `LeUI_uiStrings`, as IEXRC_LeUI). Any UI: the wrapped `setMageBookLevel` /
  `setPriestBookLevel` send a page past the engine's (up to the book's last, book mode 0) to `IEXSP_SetLevel`.
  LeUI: past the engine's last page its right side button is hidden (its `enabled` wrapped) and
  `IEXSP_TEMPLATE_<Book>Side` (same GUIPRC art) steps through the IEX pages. Infinity UI++: no IEX arrows / label;
  its < > go past 9 / 7; after its refresh the clamped page is put back, the known grid (`rgBookSpells`) and bottom
  row rebuilt, one memorized pane row per extra level with slots (two past 13); `unmemorizeMageSpell` /
  `unmemorizePriestSpell` handle those rows. Memorized lists of extra pages: `IEX_SpellPages.memorizedList`.
- Test `run_ui.sh <ui> <out> uibook <build> <save of the 'save' run>`: LeUI 14/14 (side button taken over on 9 / 7,
  page 10 / 8, unmemorize, memorize SPWI902), Infinity UI++ 20/20 (its < > to 10 / 8, grid, row 10 / row 8 contents,
  unmemorize through its functions, memorize from its grid, back to 9 / 7). Stock regression: book 19/19, pages 47/47.
- Not done: Infinity UI++'s other spell views (memorized spells popup lists `rgPriestMemorizedSpellsMenuList*`,
  sorting by time), contingency / sequencer pages, Dragonspear UI++; mouse clicks are not simulated (the probe calls
  the buttons' functions).
