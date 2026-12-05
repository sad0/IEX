# Free Dual Class, step 2: new target classes and a kit for the new class (design)

Goal (maintainer decision, 2026-12-04): with the option `Free Dual Class` on (off by default), a human may dual-class into any
class (paladin, bard, monk, sorcerer, shaman too) and pick a kit for the new class. Builds on PR 7
(`docs/FREE_KITS.md`) and on the IEX class IDs of the multiclass module (`docs/MULTICLASS.md`).

## What the engine does (the Linux 2.7.3 binary)

| Piece | Where | Limit |
|---|---|---|
| target list | `UpdateChooseDualClassPanel` (1 call site), `IsDualClassButtonClickable` (2 sites) | loop over `DUAL_CLASS_SUBCLASSES`: FIGHTER CLERIC MAGE THIEF DRUID RANGER (`GetDualClassCount` = 6) |
| result | `MakeDualClass` (1 site) | switch on the old class: only the 16 vanilla multiclass pairs get a class ID; sets CRE flag "original class" (bits for the 6 classes only) |
| active / inactive class | `CAIObjectType::GetActiveInactiveClasses` (80 call sites, real calls, not inlined) | switch on the 8 vanilla two-class multiclasses + the 6 flags; any other ID = one active class |
| levels, XP | `GetNextLevel` (dual: `GetNextLevelSubClass` of the active class only), `CDerivedStats::GetXP(class, sub, active, levelClass)` | generic once active / inactive are known |
| new class kit | none: the new class is always `KIT_TRUECLASS`; the CRE has one kit (the old class's) | |

Most dual-class rules (XP to the active class only, the inactive class unusable until the new level passes it,
hit points, level-up) go through `GetActiveInactiveClasses`, so they become generic once it answers.

## Plan

An IEX dual-class creature = the IEX (or vanilla) class ID made of the two classes + LOCALS `IEXDUAL` = CLASS.IDS of
the old class (saved with the creature; works for paladin, bard, monk, sorcerer, shaman too, which have no CRE flag).

1. **Targets**: after `UpdateChooseDualClassPanel`, append to `chargen.class` the base classes `MakeDualClass` cannot
   pair (paladin, bard, monk, sorcerer, shaman, and the 6 when the pair has no vanilla ID) for which an IEX class of
   (old, new) exists (`IEX_Multiclass_Classes`; spellbook conflicts stay out: sorcerer + mage / bard, shaman +
   cleric / druid / paladin / ranger), with the engine's checks (alignment, race, ABDCDSRQ minimums).
   `IsDualClassButtonClickable` answers true when such a target exists.
2. **Result**: the `MakeDualClass` call site: for a pair the engine does not handle, IEX does it (class = IEX ID via
   `IEX_Multiclass_Assign`, `IEXDUAL` = old class, old part keeps its level, new part level 1, XP 0, spells reset as
   the engine does, animation armour digit of the new class).
3. **Active / inactive**: `GetActiveInactiveClasses` (80 sites) answers (new, old) for a creature with `IEXDUAL`.
   The multiclass hooks that answer for IEX IDs (GetXP, GetNextLevel, GetLevel...) follow the engine's dual rules
   when the creature is dual (active class gets all the XP, inactive part frozen).
4. **Kit of the new class**: a kit step after the class (reuse the IEX multiclass kit list, KITTABLE / CLSRCREQ,
   Free Kits aware), stored in LOCALS `IEXMCKIT2` (`multiclass_kits.cpp`: CLAB, usability, proficiencies per part).
5. **Spell steps** of the dual flow are keyed on `m_nDualClass` (thief skills, mage spells): sorcerer, bard, shaman
   need their own (known spells, bard song, shaman dance) - last milestone.

Milestones: (a) fighter / thief / cleric / mage / druid / ranger -> paladin or monk (no spell step); (b) kits for the
new class; (c) bard, sorcerer, shaman targets; (d) paladin / bard / monk / sorcerer / shaman as old class (needs
`IEXDUAL` everywhere the engine reads CRE flags: 30 sites and MakeDualClass only).

Windows (Baldur.exe 2.7.3): done, same hooks. GetDualClass 0x2401e0, CScreenCreateChar::MakeDualClass 0x2b7330,
CScreenCharacter::MakeDualClass 0x2a8da0, UpdateChooseDualClassPanel 0x2c4550, AddKnownSpellMage 0x348470 (how each was
found: comments in the Windows .iexd). GetSelectedCharacter is called through its vtable slot (+0x1c0). Wine runs on
Xvfb (2026-12-05): gnome, dual (option on and off), paladin, magebard, mageshaman, sorcerer all PASS, 1628 multiclass
call sites redirected, 0 refused.

## State (milestone a, Linux)

- `src/core/free_dual.cpp`: hooks of `UpdateChooseDualClassPanel`, `IsDualClassButtonClickable`,
  `OnDoneButtonClick` (dual proficiency step: paladin takes the fighter's path), `GetDualClass`, both
  `MakeDualClass` and `GetActiveInactiveClasses` (80 sites; the Simulacrum fix's site is shared, engine_fixes.cpp).
  `MakeDualClass` is prepared *before* the engine runs: class = IEX ID, levels (old kept, new 1), the old class's
  CRE flag (the engine sets it only in that class's case), `IEXDUAL`; the
  engine's default case then does the rest for the IEX class (XP 0, base levels, AI types, spells,
  special abilities, THAC0, saves, lore).
- `lua/IEX_FreeDual.lua`: targets (human, alignment ALIGNMNT, ABDCDSRQ / ABDCSCRQ minimums, IEX class of the pair),
  the button, `ClassFor`, `Prepare` (ID via `IEX_Multiclass_Assign`, `IEXDUAL`). Host test:
  `tools/freekits/test_free_dual.lua`.
- Not checked yet: the level-drain test of the button for free targets (the engine refuses drained creatures only
  when it has its own targets), the animation armour digit, in-game run.

## State (milestone b, Linux)

- Kit of the new class: on the dual-class step a button "Kit" (ui/IEXFD.menu, in place of the IEX Multiclass
  button, which the step does not use) opens the kits of the picked free target: the human K_ file of the class
  (every race's with Free Kits), CLSRCREQ HUMAN, ALIGNMNT, the kit's ABDCDSRQ minimums, KITLIST CLASS = the new class.
  `IEX_FreeDual_Prepare` writes the pick in LOCALS `IEXMCKIT2` before the engine's MakeDualClass, so the kit's
  level 1 abilities come with the engine's AddNewSpecialAbilities; the CRE kit stays the old class's.
- `IEX_FreeDual_Choice()` (C) reads `CScreenCreateChar::m_nDualClass` (+0xa0c, Linux).
- Probe mode `paladinkit` (tools/freekits/run_linux.sh): Fighter 7 -> Paladin with Inquisitor.

## State (milestone c, Linux)

- Bard, sorcerer and shaman targets. `HookDone` sends them down the engine's mage path of the dual proficiency step
  (one CHARGEN_CHOOSE_SPELLS panel at spell level 1) with `m_nSpellsToPick` (+0x77c) = the spells the class learns at
  level 1 (`IEX_FreeDual_SpellCount`: MXSPLBRD + 1 when the bard has a slot, SPLSRCKN, SPLSHMKN), then rebuilds the
  panel. For a shaman the panel and its Done run with the creature's class seen as shaman (priest book; both read
  the class). No spells to learn: the fighter's path.
- That path removes every known wizard spell first (`RemoveAllSpellsMage`): IEX keeps the book aside and gives it
  back (`IEX_FreeDual_SaveBook` / `RestoreBook`, `CGameSprite::AddKnownSpellMage`), so a mage may become a shaman.
- Probe mode `mageshaman`: mage 7 with 3 known spells -> shaman, book kept.
- Probe modes `bard`, `sorcerer`, `shaman` (true neutral fighter 7).

## State (milestone d, Linux)

- Paladin, monk, bard, sorcerer and shaman dual-class too (human, level 2+, ABDCSCRQ of their row): the engine offers
  them nothing (DUALCLAS rows all zero), IEX offers every base class that has an IEX class with theirs, with the
  usual checks. The new class's steps are the engine's own when it is one of the six, IEX's (HookDone) otherwise.
- No CRE original-class bit exists for these five: `IEXDUAL` alone marks the creature (GetActiveInactiveClasses,
  usability and level-up go through it).
- Bard <-> mage allowed both ways (maintainer decision, 2026-12-05): one wizard book, kept through the engine's mage panel (also
  on its own mage path, HookDone); the new class may memorize the inactive one's known spells in its slots.
- Probe modes `paladinsrc` (paladin 7 -> fighter) and `sorcsrc` (sorcerer 7 -> cleric, wizard book kept).
