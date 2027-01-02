# Caster level by school, arcane / divine combo

Requested by Endarire: check and change caster levels by class and by school (Evocation, Illusion...), and a
Cleric/Mage style combo: after an arcane spell, the next divine spell cast within 3 rounds (or the reverse) gets a
save penalty for its targets, a higher caster level and a faster casting time.

Linux and Windows 2.7.3: the engine call sites are in the "casting" block of each `engine/*.iexd`.

## For WeiDU mods: extended stats (opcode 401), on the caster

| STATS.IDS name | Value | Effect |
|---|---|---|
| `IEX_CASTER_LEVEL_ABJURATION` ... `IEX_CASTER_LEVEL_WILD_MAGIC` | -100..100 | + caster level for spells of that school |
| `IEX_COMBO_ROUNDS` | 0..100 | combo window in rounds (0 = no combo); Endarire's example: 3 |
| `IEX_COMBO_CASTER_LEVEL` | -100..100 | + caster level of the boosted spell |
| `IEX_COMBO_SAVE_PENALTY` | -100..100 | its targets' saves against it are this much harder |
| `IEX_COMBO_CASTING_SPEED` | 0..100 | its casting time is this much shorter (casting time units, not below 0) |

Schools (SPL primary type): `ABJURATION` 1, `CONJURATION` 2, `DIVINATION` 3, `ENCHANTMENT` 4, `ILLUSION` 5,
`EVOCATION` 6, `NECROMANCY` 7, `TRANSMUTATION` 8, `GENERALIST` 9, `WILD_MAGIC` 10.

"By class": the engine already uses the class that casts the spell (wizard level for wizard spells, priest level
for priest spells, the average level for innate ones). Opcode 191 (casting level bonus) adds to the wizard / priest
level as before; these stats add on top. A Lua listener sees the caster and can read its class levels.

Combo rules:

- Arcane = wizard spell (SPL type 1), divine = priest spell (type 2); innate spells neither start nor use a combo.
- The combo is decided when a cast starts (first casting tick). Every wizard / priest cast becomes the caster's last
  one, boosted or not, so alternating arcane, divine, arcane... boosts each spell after the first.
- The bonuses are read on the caster when the boosted cast starts.
- The caster level bonus also picks the spell's ability tier (the engine chooses it from the caster level).

## Engine side (our own reverse engineering of the game binaries, Linux 2.7.3)

- `CGameSprite::GetCasterLevel(spell, wildSurge)` (0x41ee90) and GCC's local copy (0x408240, no symbol) compute the
  level from the spell's caster type. `CGameSprite::Spell` / `SpellPoint` call the copy with wildSurge = 1 on the first
  tick of a cast and store it in `m_casterLevel`, which goes into every effect at release. IEX hooks every call site
  (engine/linux64-bg2ee-2.7.3.iexd, "casting" block) and adds the school stat, the combo bonus and the listeners.
- The two start-of-cast sites (0x438767, 0x43bd14) decide the combo.
- `CDerivedStats::GetCastingTime` in Spell (0x438801) and SpellPoint (0x43b40d): the speed bonus.
- Windows (Baldur.exe 2.7.3, sha256 b51093a4...): `GetCasterLevel` 0x39cc30 has no local copy and 37 call sites;
  Spell / SpellPoint call it directly on the first tick (0x3b4de1, `r8d = esi = 1`, guarded by `m_unk497c == 0`,
  result stored in `m_casterLevel`; 0x3b6a8f, `mov r8d, 1`); `GetCastingTime` 0x152540 at 0x3b4f25 / 0x3b6bc5.
- Save penalty: the boosted spell's effects reach each target through the sprite `AddEffect` vtable hook with
  `m_sourceId` = the caster and `m_sourceRes` = the spell, before the save is rolled; IEX lowers `m_saveMod`
  (effects arriving up to 20 rounds after the start of the cast).

## For Lua mods

- `casterLevel(sprite, spellResRef, casterType, school, level) -> level` (value point): after the school and combo
  bonuses. casterType 1 wizard / 2 priest. Called for every engine caster level query (casting, AI, quick spells).
- `spellCombo(sprite, spellResRef, casterType)` (plain listener): a cast just got the combo (visuals, feedback...).
- `castStart(sprite, spellResRef, casterType)` (plain listener): the first tick of every Spell / SpellPoint cast, just
  before the casting graphics and the SPL casting features (lua/IEX_CastWarnings.lua uses it).
- `IEX_Features.casting = { casterLevel = bool, combo = bool }`.

## Tests

- Host: `tools/castingtest/casting_rules_test.cpp` (`cmake -DIEX_BUILD_TESTS=ON`, `ctest`).
- Every site checked against both binaries (E8 to the expected function; the Windows list equals a full E8/E9 scan
  of Baldur.exe). In game: `tools/dicetest` (casting phases).
