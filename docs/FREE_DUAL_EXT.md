# Extended dual-class (design and state)

Option of the multiclass module, **off by default** (IEX does not change the game's rules unless asked): Baldur.lua
`[IEX]` `Extended Dual Class` = 1, Options screen, tab *Multiclasses*. Asked by John (2026-12-07), after Endarire's
request (G3) that every race may dual- and multiclass (option Free Races, `docs/FREE_KITS.md`).

## Rules (John's choices, 2026-12-07)

- Three classes at most: a creature has three level slots (CRE `m_level1..3`, `CCreatureFileHeader` +0x22c..0x22e), so
  the engine cannot hold a fourth class.
- **Multiclass -> single class**: a creature with two classes (vanilla multiclass, IEX multiclass) takes a third base
  class; its two classes become old classes.
- **Dual-class again**: a dual-class (vanilla, or IEX free dual-class) takes a third class; both its classes become old.
- **Into a multiclass**: a single class takes two new classes at once. The dual-class list adds, after the single
  classes, every two-class class (vanilla or IEX with an ID) whose IEX three-class class with the old class exists;
  both new classes pass ALIGNMNT and ABDCDSRQ. Both new classes start at level 1 and share the XP.
- Each old class comes back **on its own**, once the new class's level is above its own level (vanilla: the old class
  comes back when the new class passes it). With two new classes, **the highest one** counts.
- Same checks as a dual-class: race (CLSRCREQ `DUALCLASS`, humans unless Free Races), level 2+ and ABDCSCRQ minimums of
  each old class, ALIGNMNT and ABDCDSRQ of the new class (No Ability Minimums / No Alignment Limits lift them).
- The result is the IEX three-class class (IEXMULTI.2DA). The vanilla three-class multiclasses (FIGHTER_MAGE_THIEF,
  FIGHTER_MAGE_CLERIC) are not IEX classes, so fighter/mage -> thief or cleric and the like are not offered.

## What the engine does (Linux 2.7.3)

| Piece | Where | Limit |
|---|---|---|
| dual-class button | `IsDualClassButtonClickable` | `IsDualClassAllowed` reads DUALCLAS by the class name: no row for a multiclass, so never for a two-class creature |
| active / inactive | `CAIObjectType::GetActiveInactiveClasses` (~80 call sites) | one active and one inactive class (2 bytes) |
| levels | `GetNextLevel` | dual: the active class only |
| XP | `CDerivedStats::GetXP` | dual: all of it to the active class, the old class the XP its level needs |
| result | `MakeDualClass` | sets XP 0, switch on the old class |

## How IEX does it

- LOCALS `IEXDUAL` = the first old class, `IEXDUAL2` = the second (saved with the creature). The parts of the IEX class
  that are not old are the new classes (`Dual`, `src/core/free_dual.cpp`).
- `GetActiveInactiveClasses` answers (new class, old class): with two old classes, the highest-level one still unusable,
  else the highest-level one, so the engine's level tests (no hit points before the old level is passed, thief
  skills, proficiencies) hold until the last old class is back. With two new classes, the highest one.
- `IsUsableSubClass`: a new class always; an old class once the new class's level is above its own (each on its own).
- `GetXP`: the new classes share the XP; an old class has the XPLEVEL of its frozen level (the creature is found from
  the last `GetActiveInactiveClasses` answer, as the engine asks it first).
- `GetNextLevel`: only the new classes advance.
- `MakeDualClass` (before the engine's own): the IEX three-class ID, the old classes keep the levels of their slots (the
  vanilla slots of a vanilla multiclass), the new class level 1; the engine then sets XP 0 and the rest.
- The new class's kit (Kit button on the dual-class step) goes in the first free of `IEXMCKIT2` / `IEXMCKIT3`.
- Lua: `lua/IEX_FreeDual.lua` (sources, targets, `IEX_FreeDual_Prepare`), host test `tools/freekits/test_free_dual.lua`.
- In-game probe: `tools/freekits/run_linux.sh extmulti|redual <0|1>` (vanilla fighter/mage 7/6, or fighter 7 dual-classed
  into mage 8, -> druid: FIGHTER_DRUID_MAGE); `intomulti` (fighter 7 -> DRUID_MAGE: FIGHTER_DRUID_MAGE, F7 D1 M1). In game on Xvfb 2026-12-07 06:02-06:08 Paris
  (05652c4): intomulti 1 21/22 (the name check needs CLASTEXT rows the test copy lacks), extmulti, redual, paladin,
  dual, mageshaman, magebard, gnome all PASS.
- Matrix: `tools/freekits/run_linux.sh matrix 1` (tools/freekits/probe/mx_body.lua) runs 35 cases in one session: 8
  multiclasses levelling up, 6 single -> single, 11 single -> two-class class, 6 two-class multiclass -> single, 4
  re-duals, every base class 6 to 15 times; two XP rounds with level-ups per dual (levels checked against XPLEVEL,
  old levels kept, new classes past the highest old level). Xvfb 2026-12-07 20:04-20:21 Paris (17377ef): 35/35,
  329 checks, 0 FAIL.
- Into a multiclass: `IEX_FreeDual_Prepare` sets `IEXDUAL` = the old class, `IEXDUAL2` = 0; `HookMakeDual` sets both
  new classes to level 1. The engine's dual steps (proficiencies, spells) run as the pair's *path class*
  (`PathClass`, free_dual.cpp): mage, then bard, sorcerer, shaman, then ranger (hated race), else fighter; the choice
  is put back before the confirm step (GetDualClass, MakeDualClass).

## Known limits

- Engine code that reads the pair directly (not redirected by IEX) sees only one old class: for example the record
  screen and the thief skill step use the highest-level old class.
- Into a multiclass: the pair's name and description come from its CLASTEXT row, added by the WeiDU Multiclasses
  component (iexmc.tpa); without it the entry has no name. MakeDualClass runs with the pair's priest part (its level 1
  priest spells), else its wizard part: the other new part's level 1 special abilities come at its next level.
- RemoveAbilities (before MakeDualClass) runs with two base classes that keep what any old or new class uses
  (`RemoveAbilitiesPair`): a fighter/mage dual-classed into druid keeps its wizard book. Call sites: Linux 2 (one per
  screen), Windows 2 (MSVC folded both copies into CScreenCreateChar::RemoveAbilities 0x2ac8d0).
- Into a multiclass: one spell panel only (the path class's); a second spell class learns its spells at its next
  level. A ranger's hated race is asked only when the pair has no spell class. No Kit button for a pair target.
- Windows: the same hooks. Wine (MinGW DLL, Xvfb) 2026-12-07 22:07-22:45 Paris: matrix 35/35 (329 checks), intomulti and
  extmulti PASS. Under Wine the derived stats follow an XP gift 2-4 ticks later; the probe waits for them.
- Windows fix found by Wine (also in 0.5.0): GetNextLevelSubClass (0x242bf0) was missing from the Windows description,
  so IEX classes levelled only one part on Windows; GetSubClassProficiencySlots is inlined by MSVC, IEX applies its
  PROFS.2DA formula itself (8896053).
