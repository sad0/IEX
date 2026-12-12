# IEX_HASTE_LEVEL: one stat for "is this creature hasted?"

Requested by Endarire. Mods that react to haste (morpheus562's Skills and Abilities Swiftblade bonuses, for example)
cannot tell from one stat whether a creature is hasted: the vanilla spells use opcode 16, but Spell Revisions'
Haste / Improved Haste and kit abilities such as Offensive Spin (SPCL521) haste without opcode 16. Today such mods
clone their effect onto every opcode 16 found, and miss the others.

`IEX_HASTE_LEVEL` is a computed extended stat:

| Value | Meaning |
|---|---|
| 0 | not hasted, or movement-only haste (opcode 16 parameter 2 = 2) alone |
| 1 | haste (opcode 16 parameter 2 = 0, or a level 1 spell of IEXHASTE.2DA) |
| 2 | improved haste (opcode 16 parameter 2 = 1, or a level 2 spell of IEXHASTE.2DA) |

It changes no rule: the engine's haste works as before. It is only a value to read.

## Reading it

- WeiDU / SPLPROT.2DA: the IEX installer adds the STATS.IDS / X-STATS.2DA row. A SPLPROT row on the extended stat
  works (opcode 324 / 326 / 318...), e.g. `my_hasted <IDS_OF_SYMBOL(~stats~ ~IEX_HASTE_LEVEL~)> 1 4` = level >= 1
  (relation 4 = greater or equal). The engine's SPLPROT only knows its own stats; IEX makes it read extended stats
  (see below).
- Lua: `IEX_Sprite_GetHasteLevel(sprite)` -> 0..2, computed now (works even without the STATS.IDS row);
  `IEX_GetExtendedStat(sprite, id)` / `EEex_Sprite_GetStat(sprite, id)` give the value of the last effect pass.
- `IEX_Features.hasteLevel`: true when the engine description had everything needed.

An opcode 401 on `IEX_HASTE_LEVEL` still works: the stat is the higher of the 401 value and the computed one.

## IEXHASTE.2DA

Spells that haste without opcode 16. The IEX installer writes `override/IEXHASTE.2DA`:

```
2DA V1.0
0
        LEVEL
SPCL521 1
SPWI305 1
SPRA301 1
SPWI613 2
```

A creature with an effect from a listed spell (any opcode, timed or equipped, matched on the effect's source
resource) gets that level. Mods add rows with WeiDU (`APPEND ~IEXHASTE.2DA~ ~MYHASTE 1~`). Without the file, IEX
uses the four rows above. Vanilla SPWI305 / SPRA301 / SPWI613 also use opcode 16, so listing them changes nothing in
an unmodded game.

## Engine side (sad0/ee-decomp-private, BG2EE 2.7.3)

- Opcodes 16 and 317 (`Haste()`) set `STATE_HASTED` (0x8000) in the derived general state; parameter 2 = 1 sets
  `m_nImprovedhaste` (CDerivedStats +0x230), = 2 sets `m_nAnimationOnlyHaste` (+0x2ac). `CheckCombatStatsHaste`
  gives the extra attack with the same three flags. Same offsets in Baldur.exe 2.7.3 (the opcode 16 writes).
- IEX computes the level after every effect pass that re-evaluated the creature's stats (`CGameSprite::
  ProcessEffectList` hook, `src/core/opcodes.cpp`), from those flags and the effect lists, and keeps it per creature.
- SPLPROT: `CGameSprite::IsProtectedFromSpell` reads the stat with `CDerivedStats::GetAtOffset`, which returns 0 for
  ids it does not know. IEX sends GetAtOffset's out-of-range jump (`IEX_Site_StatRangeJump`) to its own handler,
  so every engine stat read (SPLPROT, CheckStat triggers...) sees extended stats; `IEX_Site_SplprotStat` (that one
  call only) is the fallback when the jump site is missing.
- Code: `src/core/haste_level.cpp`, rules `src/core/haste_rules.h`, host test `tools/hastetest/haste_rules_test.cpp`.

## Tests

`tools/hastetest/run_linux.sh` / `run_wine.sh` (headless): no haste 0; opcode 16 p2=0 -> 1; p2=2 -> 0; p2=1 -> 2;
Spell Revisions style SPWI305 / SPWI613 without opcode 16 -> 1 / 2; the game's SPCL521 -> 1; a SPLPROT row
`IEX_HASTE_LEVEL >= 1` fires while hasted and not after.

Credits: requested by Endarire.
