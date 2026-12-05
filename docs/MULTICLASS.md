# Multiclasses

Requested by Endarire. Linux: complete, in-game tests in progress. Windows: not yet (see Engine side). Feature name
`multiclass`.

The engine knows twelve multiclasses (CLASS.IDS 7 to 18), and each one is spelled out in dozens of switches. IEX adds
new multiclasses with free class IDs, described by one table, `IEXMULTI.2DA`. Without that table, or with the feature
off, the game behaves exactly as without IEX.

## Which classes

Any 2 or 3 of the 11 base classes, including two of one AD&D 2e group (fighter / paladin, cleric / druid, thief /
bard). A creature has only three level slots and one wizard and one priest spell book, and a spontaneous caster cannot
share its book with a class that memorizes: no sorcerer with mage or bard, no shaman with cleric, druid, paladin or
ranger. That leaves 49 pairs and 118 triples; without the 10 vanilla multiclasses, 157 new classes.
`tools/multiclass/gen_table.py` writes the table; the order inside a name is fixed (fighter, paladin, ranger, cleric,
druid, shaman, mage, sorcerer, monk, thief, bard). Alignment and race limits are installer work (ALIGNMNT.2DA and the
race tables, later phase).

## Class IDs

The class is one byte in a creature (CRE +0x273). CLASS.IDS leaves 22 to 100, 214 to 218 and 224 to 254 free (101 to
213 are creature types and groups such as 202 MAGE_ALL, 219 to 223 SoD creatures, 255 NO_CLASS). Nine creature IDs are
used by no creature, script, dialog or effect in BG2EE 2.7.3, EET and 58 modded installs
(`tools/multiclass/scan_class_ids.py`): 113, 114, 136, 142, 150, 176, 211, 212 and 213. That makes 124 IDs for 157
classes.

- 124 classes have a default ID: the first 114 (IDs 22 to 253) and the next 10 (254 and the nine recycled IDs).
- The last 33 have none (`*` in the table). A game gives such a class an ID when it is first used
  (`IEX_Multiclass_Assign`), taking one that no class of that game uses, and keeps it in a GLOBAL variable
  `IEXMC<id>` whose string value is the class name. IEX reads these variables back when a save is loaded, before the
  save's creatures are built, so a game can use up to 124 different IEX classes and any of the 157.
- A class used in a game is recorded even when it keeps its default ID, so no later assignment takes that ID.
- Mod content should name IEX classes (`IEX_Multiclass_IdOf("FIGHTER_PALADIN_MONK")`) rather than hard-code IDs.

## IEXMULTI.2DA

```
2DA V1.0
0
                          CLASS  SUB1  SUB2  SUB3
FIGHTER_SHAMAN            22     2     21    0
FIGHTER_SORCERER          23     2     19    0
...
FIGHTER_PALADIN           254    2     6     0
FIGHTER_RANGER            113    2     12    0
...
FIGHTER_PALADIN_MONK      *      2     6     20
...
MONK_THIEF_BARD           *      20    4     5
```

The row label is the class name. Every class-keyed engine table finds its row by this name (see below), so a mod adds
rows named `FIGHTER_SORCERER` to those tables. `CLASS` is the default ID, or `*` for none. `SUB1` to `SUB3` are the
base classes (CLASS.IDS 1 to 6, 11, 12, 19, 20, 21) in level slot order: SUB1 uses LEVEL, SUB2 LEVEL2, SUB3 LEVEL3.
`SUB3` is 0 (or `*`) for a pair.

A row is refused, with a line in IEX.log, when its ID is not free, when it has fewer than two or more than three
sub-classes, when a sub-class is not a base class or appears twice, when its spell books clash as above, or when its
ID, name or set of sub-classes is already used by an earlier row.

## What phase 1 answers

The engine functions that map a class to its sub-classes and levels are redirected at their call sites (`HookCallSite`,
the engine's own function stays callable). For an ID in the table IEX answers from the table, for every other ID the
engine's function runs unchanged.

| Engine question | IEX class answer |
|---|---|
| sub-classes, usable sub-class | the table row |
| class name (`GetClassString`) | the row label, when the engine has none, so class-keyed 2DA lookups find their row |
| level of a class, set a class level | the slot of that class; FIGHTER also finds paladin or ranger, CLERIC druid or shaman, DRUID shaman or cleric, MAGE sorcerer, THIEF bard |
| average and highest level | over the 2 or 3 slots, average rounded up as the engine does |
| XP per class | total XP divided by the number of classes |
| warrior / wizard / rogue / priest level | the level of the class of that group, the higher one when there are two (monk counts as warrior and rogue) |
| class level by category (trigger `ClassLevel`) | 1 wizard, 3 priest, 4 rogue, otherwise warrior |
| wizard casting level | the highest mage, sorcerer or bard level plus the bonus, otherwise 1 |
| priest casting level | the highest cleric, druid or shaman level plus the bonus; with only a paladin or ranger, the engine's own rule for that class at its level |

An IEX class is never dual-classed: the engine treats an unknown ID as one active class.

### Rules and creature hooks

| Engine question | IEX class answer |
|---|---|
| saving throws, THAC0 | the best of the parts, each computed by the engine as that single class at its level |
| hit points on level up, CON bonus | the engine's multiclass rule per part; CON bonus as a warrior if any part is a warrior, cap 10 only when every part is mage, thief, bard or sorcerer |
| next level XP | the engine's per-class answer for each part |
| XP cap | the XPCAP row named after the class, capped by the engine's answer |
| attacks per round bonus | CLSWPBON / WSPATCK per part (a shaman part uses its own row) |
| abilities on level up | LUNUMAB rows `MULTI<n><part>`, missing rows count 0 |
| proficiency slots, animation family | one leading part: warrior (monk included), else priest, else rogue, else wizard |
| item usability | unusable if any part cannot use it (the engine's answer per class, ORed); option: usable if one part can use it |
| class abilities (CLAB) on level change | the engine's add / remove for each part, by the level gained in that part |
| record screen XP text and Lua level tables | the engine's multiclass layout, one entry per part |
| secret door detection | the rogue row if any part is a rogue, else warrior / priest, else wizard |
| object filters (`MAGE_ALL`, `FIGHTER_ALL`... 202 to 209) | match when a part belongs to the group (MAGE_ALL includes sorcerer, FIGHTER_ALL monk, DRUID_ALL shaman) |

### Class tables (virtual rows)

Engine tables keyed by class name (THIEFSKL, CLASTHAC, NUMWSLOT, PROFSMAX, STRTGOLD, CLSRCREQ, ALIGNMNT, CLSWPBON...)
have no row for an IEX class. When a lookup misses, IEX builds the cell from the parts' rows by the table's rule (best,
lowest, sum, first part...), and a mod's own row always wins. Details: `docs/MULTICLASS_SITES.md`.

### Class powers and spells

Each engine test that compares the class with one base class (`GetClass() == BARD`...) is redirected for that site
only (`IEX.mc.site.*` records, `tools/multiclass/class_sites.py`): the IEX class answers as that base class when it
has it as a part. So a class with a bard part sings, a monk part gets fists and monk abilities, a paladin or ranger part
can fall, a ranger part gets the hated race bonus.

- Spontaneous casting is per book: a sorcerer part casts the wizard book without memorizing, a shaman part the priest
  book; the other book of the same class memorizes as usual (Sorcerer + Cleric memorizes priest spells).
- Weapon proficiencies: the multiclass rule of the vanilla game by default (fewest slots of the parts, highest star limit).
  Option "Best Weapon Proficiencies": the best value of the parts.
- Level loss (opcodes 96 and 216) keeps the experience of the lowered levels of each part.
- Class names and descriptions: the CLASTEXT row named after the class (written by the installer).
- Action bar: the four class slots get the parts' buttons (bard song, find traps, thieving, turn undead, stealth),
  then quick spells or quick weapons; Cast Spell stays in its slot for any caster part.

### Character creation

The class screen (`CHARGEN_CLASS`) gets a **Multiclass** button next to Done. BG2EE 2.7.3 has no separate multiclass
screen: the vanilla multiclasses are in the class list itself, so the button sits there. It opens `IEXMC`
(`ui/IEXMC.menu`, `lua/IEX_MulticlassUI.lua`): pick 2 or 3 base classes, then one kit per class. The kits offered
are those the race may take (KITTABLE, CLSRCREQ). Done sets the class and the first kit like the vanilla buttons and
the creation goes on with the steps of the parts: spells to learn and memorize for each book, the ranger's hated race,
the ranger's two-weapon stars, a kitted mage's ability minimum, exceptional strength with a warrior part. The kit of the
second and third part is kept in LOCALS `IEXMCKIT2` / `IEXMCKIT3` (KITLIST rows).

Creation limits (tested in game, Linux):
- The spell screens pre-pick the spells to learn (UTIL.LUA `autopickMageSpells()`), so the counter reads 0 and LEARN
  is greyed until a spell is unlearned. A vanilla sorcerer does the same in 2.7.3.
- A sorcerer part ends the spell steps after learning: a Cleric/Sorcerer memorizes its priest spells in game (the
  engine has no path from learning wizard spells to memorizing priest spells).
- A shaman part next to a wizard book part learns only the wizard spells at creation; its priest spells come at the
  next level up.
- After a rest, a class with a sorcerer (else shaman) part gets its other book back too: rebuilt from the known spells
  for a shaman part, re-armed otherwise (Rest hook, Linux only for now).

Races (CLSRCREQ): a race may take an IEX class when it may take each part and every vanilla multiclass made of its
parts. Humans take no vanilla multiclass and no IEX class. Classes no other race may take (paladin or monk
combinations, 87 of 157) need the option.
Option "Free Races": every race takes every class.

## Options and Lua

On by default. `Baldur.lua`: `SetPrivateProfileString('IEX','Multiclass','0')` turns it off (read at start).
Environment variable `IEX_MULTICLASS=0` or `1` takes precedence. The IEX options screen has a **Multiclasses** tab with
the same switch and the rules, all off by default (vanilla rules), applied at once:

| Baldur.lua [IEX] key | 0 (default) | 1 |
|---|---|---|
| `Multiclass Weapon Proficiencies` | vanilla multiclass rule | best of the parts |
| `Multiclass Item Usability` | unusable if one part cannot use it | usable if one part can |
| `Multiclass Races` | vanilla rule extended (above) | every race |

- `IEX_Multiclass_SetOption(name, value)`: `'weapons'`, `'items'` or `'races'`, 0 or 1.
- `IEX_Multiclass_RaceAllowed(class, race)`: class name or ID, race ID.
- `IEX_Multiclass_Creation()`: `{sprite, race, class}` of the character being made.

- `IEX_Features.multiclass`: number of patched call sites, 0 when off or not installed.
- `IEX_Multiclass()` returns `{installed, sites, classes, refused, why}`. `why` says why it is off or not installed.
- `IEX_Multiclass_SubClasses(id)` returns `{sub1, sub2[, sub3], name = <class>}` for an IEX class in this game,
  `nil` otherwise.
- `IEX_Multiclass_Classes()` lists every class: `{name, id (this game, nil = none), default, sub}`.
- `IEX_Multiclass_Assign(name)`, `IEX_Multiclass_IdOf(name)`, `IEX_Multiclass_NameOf(id)`: per-game IDs
  (`lua/IEX_Multiclass.lua`).

The table is read the first time the engine asks about a class ID 22 or more (or `IEX_Multiclass()` is called), so
mods can still write it during installation without any IEX step.

## Install

WeiDU component 4 of `IEX/IEX.tp2`, "Multiclasses": copies `IEXMULTI.2DA`, adds the default IDs to CLASS.IDS (scripts
can name the class) and a CLASTEXT row per class with its names, description and biography (English;
`weidu/IEX/multiclass/iexmc.tpa`, generated by `tools/multiclass/gen_install.py`). CLASSID is -1 in these rows: the
class may have no fixed ID, and IEX finds the row by name.

## Engine side

- `src/core/multiclass_logic.h`: the table, the checks and every level rule, pure C++ with no engine dependency,
  tested on the host (`tools/multiclass/unit_test.cpp`, `ctest -R multiclass`, also loads the shipped table).
- `src/core/multiclass.cpp`: table loading through the engine's own `C2DArray::Load`, the core hooks, options, Lua.
- `src/core/multiclass_rules.cpp`: the CRuleTables hooks (saves, THAC0, HP, XP, APR, level-up abilities, proficiency
  slots, animation).
- `src/core/multiclass_sprite.cpp`: item usability, class abilities, record screen XP, secret doors, object filters.
- Install is all or nothing: every call site must still call the expected engine function, otherwise nothing is
  patched and `why` says so.
- Call sites: `tools/multiclass/callsites.py` reads the Linux binary and lists every `call` / `jmp` to the target
  functions (`tools/multiclass/targets.py`); the result is in `engine/linux64-bg2ee-2.7.3.iexd` (`callsite` lines,
  `IEX.mc.jmp.*` constants for tail calls).
- Single sites (`tools/multiclass/class_sites.py`): a class test at one address gets its own hook; it replaces the
  generic hook at that address. Two virtual functions without direct calls (opcodes 96 and 216) are hooked in their
  vtable slot.
- Windows: the target functions and the call sites are not in the Windows description yet, and GCC's `GetClass` call
  is inlined there. The feature stays off on Windows until they are read from Baldur.exe.

## Test

`bash tools/multiclass/run_linux.sh` starts a private copy of the Linux game with the shipped table, loads "Chapter 1
Start", turns Player1 into FIGHTER_SORCERER (23) and Player2 into the vanilla FIGHTER_MAGE (7), both 6 / 3, and checks
that `Level`, `LevelGT`, `ClassLevel`, `XP` and `Class` triggers answer the same for both. It then checks the creation
files and options, the CLASTEXT row (when the component is installed in the copy) and the experience after level drain
and a permanent level loss. Output in
`$IEX_DATA/multiclass/<tag>.txt`.
