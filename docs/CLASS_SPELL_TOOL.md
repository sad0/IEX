# IEX classes in Olvyn's ClassSpellTool lists (IEX issue #12)

Reported by Cassius Jonus (Discord, 2026-12-25, EET, IEX 0.6.12): with OlvynSpells, a multiclass with a mage part
outside the game's multiclasses (mage/ranger, mage/monk...) or any class with a sorcerer part sees none of Olvyn's
spells on the spell screens, at creation and on level up.

## Cause

OlvynSpells (and every mod that copies its ClassSpellTool.tpa: Morpheus562's Kitpack, Skills and Abilities, Tactics
Remix...) adds spells through one shared table, `me_addSpellChoice` in `override/M_MEEXSP.LUA`. Each entry has
`class_include` (CLASS.IDS values; the installer expands `MAGE_ALL` to 1, 7, 10, 13, 14, 17, and so on), `kit_include`,
`kit_exclude`, `alignment_exclude`. The spells themselves are hidden from the engine (HIDESPL.2DA). Code the installer
writes into UI.MENU (read in OlvynSpells master, MESpells/ClassSpellTool.TPA):

- the spell screens (before `table.sort(chargen.choose_spell, sortBySpellName)` / `sortByPriestSpellName`): reads the
  creature's class (`EEex_GameObject_Get(currentID).m_typeAI.m_Class`, the EEex branch, which IEX's alias selects),
  adds an entry's spell only when that class is in `class_include` (or the kit in `kit_include`), and removes it
  otherwise;
- `me_canLearnSpell()` (the scroll's Write Magic button): same test.

An IEX class ID (22+) is in no list, so every Olvyn spell was removed. Before the test the code turns a vanilla dual
class in progress into its pair (wizard screen: fighter 7, cleric 14, thief 13; priest screen: mage 14, fighter 8 or
16, thief 15, ranger 18); IEX's free dual classes (ranger into mage, monk into mage, thief into druid...) were left out
the same way.

## Fix (lua/IEX_ClassSpellTool.lua)

At GameStateInitialized (the M_ files have run) each entry's `class_include` moves behind a metatable (`__index`):
reading it returns the mod's list, in its order, plus

- every IEX class with an ID in the current game (`IEX_Multiclass_Classes`) that has a part in the list;
- on the dual-class spell panel only (`CHARGEN_DUALCLASS` on the menu stack, `IEX_FreeDual_Choice()` > 0): the
  edited creature's class and the classes the tool turns it into, when the class picked (or a part of a two-class
  pick) is in the list.

The IEX part is cached; it is read again after `GameStateDestroyed` (a new game or a load has other IDs) and after
`IEX_Multiclass_Assign` (creation gives a class an ID). Setting `class_include` again goes to the mod's list. With
the multiclass module off the lists are the mods' own. Nothing is written to the mods' files.

## Not covered

- `kit_include` / `kit_exclude` read the CRE kit only. For an IEX class the wizard part's kit is the CRE kit
  (docs/MULTICLASS.md), so specialist schools work; a kit-only spell of a part whose kit is in LOCALS IEXMCKIT2/3
  (OlvynSpells has two, priest spells for kits 0x4009 / 0x4011) is not offered.

## Tests

- Host: `tools/classspelltool/test_classspelltool.lua` (ctest `class_spell_tool`; lua 5.1, LuaJIT, 5.4).
- The tool's own UI.MENU code (extracted from OlvynSpells master, not committed) run against the module with stub
  creatures: Mage/Ranger now gets MEWI152 and MEPR151, Fighter/Sorcerer MEWI152; vanilla mage / ranger unchanged (MEWI151 is a poor probe: its kit_exclude holds 0x4000 and every school, so no unkitted mage gets it).
- In game 2026-12-26 (the maintainer's Linux machine, private copies, Xvfb, muted; IEX core + Multiclasses, then OlvynSpells master
  e6b5f74 component 1001 "New spells"), branch e2cd61b against main 7e76165, Linux and Windows 2.7.3 under Wine
  (MinGW DLL): IEX Mage/Ranger and Fighter/Sorcerer 9 Olvyn spells on the creation spell screen (main: 0); free dual
  class ranger -> sorcerer 9 on the dual spell panel, one learned (main: 0); vanilla mage, sorcerer, fighter/mage 9
  either way. Log: "[ClassSpellTool] 128 spell entries of me_addSpellChoice take IEX classes".
