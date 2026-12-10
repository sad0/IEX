# Extra spell levels (engine storage)

Date: 2026-12-10. Branch `feature/spell-pages` (on top of the spell book arrows, docs/SPELL_PAGES.md). Engine study:
ee-decomp `docs/limits/spells.md` (sections 1, 4, 10, 11). Clean room: no EEex code read or used.

## What John decided (2026-12-10)
- Real engine levels, generic N levels set by mods (2DA + Lua API, the highest value wins).
- **IEX adds no spell.** The extra levels are a tool for modders: off and unused by default.
- Option off by default, with a warning: a save in which a creature uses the new levels needs IEX.
- HLA handling = a WeiDU install choice with 4 options:
  1. HLA spells on a level of their own: 10 (wizard) / 8 (priest). Slots, two sub-choices at install:
     a. a logical continuation of the existing progression (new column 10 / 8 in MXSPLWIZ, MXSPLPRS... written by the
        installer);
     b. one slot granted each time an HLA spell is picked.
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
  indexes past its arrays; that is the save warning), `CGameSprite::Copy`, multiplayer, character export / import.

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
- Not covered: the Lua method `sprite:GetQuickButtons()` (called directly, not through a call site: it lists the
  engine's copies only), `CGameSprite::SetMemorizedFlag` callers (party heal, `FireSpell` paths of some opcodes),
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

## Phase 2f: spell level protections (John's choice A, done)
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

## Spell numbers (John's choice A: no IEX numbering)
- Spell numbers (SPELL.IDS, `Spell(Myself, WIZARD_X)`) are `type * 1000 + level * 100 + last two digits`:
  `EncodeSpell` takes the level from the SPL header, `DecodeSpell` maps 1xxx SPPR, 2xxx SPWI, 3xxx SPIN, 4xxx SPCL,
  anything else MARW (ee-decomp `docs/limits/spells.md` 2.1). The level digit is a single digit: a level 10 wizard
  spell has no number of its own. `EncodeSpell` gives 2000 + 1000 + nn = 3nn, which decodes to an innate SPINxnn.
- So spells of SPL level 10+ (wizard) / 8+ (priest) are cast and tested **by resref**: `SpellRES`, `SpellNoDecRES`,
  `ForceSpellRES`, `ReallyForceSpellRES`, `ApplySpellRES`, `HaveSpellRES`. The engine
  reads the resref (string1) first in all of them, and IEX's casting from the stored levels uses it too.
- Scripts that match a trigger by number (`SpellCast(..., n)`) see the encoded value above for such spells.
- HLA spells moved to wizard 10 / priest 8 keep SPL level 9 / 7, so their numbers do not change.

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
