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

**IDs of other mods' classes.** At start-up IEX reads CLASS.IDS: an ID in its range whose symbol is not an IEX class
belongs to another mod (Skills and Abilities' sorcerer multiclasses use 22-26 if they are registered there). That ID is
left alone: the IEX class whose default it was has no ID until a game uses it (as the rows marked `*`), and no game
gives it to an IEX class (IEX.log: `class ID 23 is ... in CLASS.IDS (another mod's class)`). The recycled creature IDs
keep their game names (DRIZZT...) and stay IEX's. IEX.tp2 does not write a CLASS.IDS line over an ID another mod
already lists; the recycled IDs get their IEX line next to the game's, as before (vanilla install: no ID left out).
Mods adding classes in 22-254 should list them in CLASS.IDS, before or after IEX.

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
| XP cap | the XPCAP row named after the class (a mod's), else the lowest of the parts' rows (8,000,000 in BG2EE / EET, as the game's multiclasses; the table default, 2,950,000, stopped a triple class at 983,333 per class), capped by the engine's answer (the campaign's `START_XP_CAP`) |
| attacks per round bonus | CLSWPBON / WSPATCK per part (a shaman part uses its own row) |
| abilities on level up | LUNUMAB rows `MULTI<n><part>`; a part without one: its single-class row, FIRST_LEVEL = the first level whose XPLEVEL XP reaches 1/n of the XP at the single FIRST_LEVEL (the rule of the engine's ten MULTI rows). HLA list (GetLevelUpAbilities): every part's own LU table (its kit's LUABBR row), in part order, duplicates dropped, SPWI rows of mage / sorcerer parts at MIN_LEV 32 and SPPR rows of cleric / druid / shaman parts at MIN_LEV 16 (as LUFM0 / LUFC0); flags 0x20 / 0x10 at mage / sorcerer above 17, cleric / druid / shaman above 13 |
| proficiency slots, animation family | one leading part: warrior (monk included), else priest, else rogue, else wizard |
| item usability | unusable if any part cannot use it (the engine's answer per class, ORed); option: usable if one part can use it (that option only changes the two item checks, CheckItemUsable and SwapItemPersonal: every other reader of the kit mask, such as the Wild Mage and specialist tests, always sees every part's kit) |
| kit tested by the engine (one kit per part) | Wild Mage (random caster level, wild surges, wild mage spells), mage schools, Inquisitor, Stalker...: the kit mask holds every part's kit. Shadowdancer hiding in sight: allowed when any part is a Shadowdancer. Backstab multiplier, sneak attack dice, crippling strike (BACKSTAB / SNEAKATT / CRIPPSTR): the best of the parts, each on its own kit's row (an Assassin part its better backstab, a Shadowdancer part its slower one) |
| class abilities (CLAB) on level change | the engine's add / remove for each part, by the level gained in that part |
| record screen XP text and Lua level tables | the engine's multiclass layout, one entry per part |
| secret door detection | the rogue row if any part is a rogue, else warrior / priest, else wizard |
| object filters (`MAGE_ALL`, `FIGHTER_ALL`... 202 to 209) | match when a part belongs to the group (MAGE_ALL includes sorcerer, FIGHTER_ALL monk, DRUID_ALL shaman) |

### Class tests in dialogues

Game and mod dialogues test the protagonist's class against single classes and the engine's ten multiclasses, often
with no reply for any other class. GAELAN.DLG state 70 (end of chapter 1: "Very well, I'll be back with the money")
lists FIGHTER, FIGHTER_MAGE... THIEF, MAGE, CLERIC, PALADIN, RANGER, BARD, DRUID and nothing else, so an IEX
Fighter/Sorcerer got "NO VALID REPLIES OR LINKS" and stayed in chapter 1 (issue IEX #10, twicetested).

When a dialogue state has replies and none of them holds, IEX shows that state once more with class tests by parts
(`CGameDialogEntry::Display` hook, `MatchesClassByParts`): there a single class or an engine multiclass (CLASS.IDS 1
to 21) matches an IEX class that has each of its classes as a part, with the engine's own stand-ins (MAGE takes a
sorcerer, FIGHTER a monk, DRUID a shaman). The engine then chooses as it always does: replies with text are all
listed, and of several text-less replies (GAELAN.DLG 70) it keeps the last one that holds as the Continue button. So
the Fighter/Sorcerer matches Gaelan's FIGHTER and MAGE replies, gets the MAGE line (the later one) and chapter 2
starts. A state with at least one valid reply is shown as the engine shows it, and creatures of the game's own classes
never see a difference. Scripts (BCS) and the choice of a dialogue's first state are not changed: a script block that
does not match just does not run, it blocks nothing.

The hook is installed with the multiclass module, on its own: if the engine build differs, the log says
"dialogue fallback off" and dialogues stay as the engine shows them. Reply::Hold on Windows (0x197580) comes from the
decompilation; IEX checks it against Display's own calls before writing anything.

### Class lists of opcode 326

Mods give a spell to a set of classes with one opcode 326 effect per class in the same spell (SPLPROT.2DA row "class =
value", parameter 1 = the class). The engine compares class IDs, so an IEX class is on no list: with The Artisan's
Kitpack (component Eldritch Knight, `C0PR#CL.SPL`: who may use each weapon type) an IEX class could only equip weapons
it had a proficiency star in. IEX looks each part up in the whole list, with the rule of the items: the spell is given
when every part is on the list; with Additive Item Usability one part is enough, if the list also names one of the
game's multiclasses. It is given once. Other SPLPROT uses (opcodes 318, 319, 324) still compare the class ID.
Code: `src/core/splprot_class.h`, `src/core/multiclass_splprot.cpp`.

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
  then quick spells or quick weapons; Cast Spell stays in its slot for any caster part. Buttons that do not fit
  (Cleric/Mage/Thief...) go to quick item slots 3 and 2, Thieving first as on the vanilla Cleric/Thief bar; option
  Customizable Action Bar lets the player choose (docs/ACTIONBAR.md).

### Character creation

With the module on, IEX's race & class screen covers the race screen (`CHARGEN_RACE`, opened by the engine on the race
step): `ui/IEXRCU.menu` with Infinity UI++ (its art and the layout of its RACE & CLASS screen, detected by UI++'s global
`rgChargenSteps`), `ui/IEXRCL.menu` with lefreut's Enhanced UI (LeUI 4.9.1, BG2EE / BG1EE / SoD skins: the art of
its creation popups, GUICUSTB 864x710 with GUICHLNG list rows, its "Reverse button positions" option; detected by
LeUI's global `LeUI_uiStrings`; the two bottom buttons take the y of LeUI's race screen buttons, 653 or 640 in the SoD
skin), `ui/IEXRC.menu` with the game's own UI (the race screen's art and 1024x768 frame); the code is
`lua/IEX_MulticlassUI.lua`. `[IEX] Multiclass = 0` brings back the game's screens. Columns:
- Race: any; a change re-checks the classes, kits and alignments and drops the last picks no class of the race can
  hold.
- Classes: the 11 base classes, 1 to 3 picks. Classes no class of the race can join to the picks are grey.
- Class Kit: a title per class, then the kits the engine offers it for the race (KITTABLE, K_ tables, CLSRCREQ; Free
  Kits option: every kit of the class).
- Alignment, then the description of the last thing clicked.

The class made:
- 1 class: the game's class and one of its kits.
- The parts of one of the 10 game multiclasses (fighter + mage...): that class (FIGHTER_MAGE = 7...), so scripts and
  NPCs that test it still see it, with one kit per part as below (the engine gives these classes no kit: KITTABLE
  names K_FM_* tables that do not exist in 2.7.3).
- Any other combination: the IEX class (`IEX_Multiclass_Assign`), one kit per part.

Kits per part (IEX classes and the game's multiclasses, `KitPartsOf`, src/core/multiclass_kits.cpp): the mage or
sorcerer part's kit goes in the creature (specialist schools read it). The engine also gives one more wizard spell per
level for any creature kit other than none (`CRuleTables::GetMaxMemorizedSpellsMage`), so with a wizard part that has
no kit the creature keeps no kit; without a wizard part, the first part's kit goes there. The other kits go in LOCALS
`IEXMCKIT2` / `IEXMCKIT3` (KITLIST rows). Class abilities (CLAB), item and kit usability (`GetKitMask`) and the record
screen lines read each part's kit. So do high level abilities: a game multiclass reads its own LU table (LUMT0...)
whatever its kits, and a part whose kit has a table of its own (LUABBR: SHADOWDANCER Th4, SWASHBUCKLER Th1) swaps the
rows of its class's table for the kit's (`KitPartsAbilities`, src/core/multiclass_rules.cpp). A game multiclass without those LOCALS (the game's NPCs) gets the engine's answers
unchanged. Weapon proficiencies of a game multiclass stay the engine's (its WEAPPROF multiclass column).

Kits of a whole game multiclass (none in the game; mods add them to the multiclass's KITTABLE row, such as Artisan's
Arcane Trickster, KITLIST CLASS 13 MAGE_THIEF): offered as their own group whenever the picks hold that multiclass's
parts, for those parts together; Druid/Mage/Thief can take Arcane Trickster for mage + thief and a druid kit apart.
A whole kit and the kits of the parts it covers exclude each other. It goes in the creature, the other part's kit in
LOCALS; every part without a kit of its own then gets the engine's answer for that kit (`PartKit`).

Alignments: those ALIGNMNT.2DA allows for every part (the kit's row when the table has one, else the class's), as the
engine's alignment screen. When none fits them all, the character is still made: the most virtuous alignment any part
allows is given (LG, NG, CG, LN, N, CN, LE, NE, CE), with a red line saying so (paladin + druid: lawful good). WeiDU
component 5 "Free alignments" sets every ALIGNMNT cell to 1.

Done plays the engine's steps in a row with the picks (`createCharScreen` race, class, kit and alignment
`On*SelectButtonClick` + `OnDoneButtonClick`; the alignment step needs `currentChargenAlignment`), closes the race,
class, kit and alignment screens, sets the UI's variables (`currentChargenRace`, `chargen.class` with a row for an IEX
or game multiclass right after the base classes, `chargen.kit` with one entry per part for an IEX class,
`chargen.alignment`, Infinity UI++'s `rgChargenStep*`) and opens the abilities screen. The creation then goes on with
the steps of the parts: spells to learn and memorize for each book, the ranger's hated race, the ranger's two-weapon
stars, a kitted mage's ability minimum, exceptional strength with a warrior part.

With IE Subraces (morpheus-tweaks #7) the screen lists that mod's races (`mosrRaces`: the game's races and
Planetouched, a human) and a race click opens its subrace popup (`MOSR_SUBRACE`, `mosrSelectRace`) over the screen.
While the screen is up, the popup's commit (`mosrCommitRace`) only records the subrace (`mosrChosen`, shown in the
race name); Done plays the engine's steps as above. Tested 2026-12-08 with UI++ (Linux and Wine): elf, Moon Elf,
fighter, abilities step reached with `mosrChosen = MEL` (tools/morpheus/sr_body.lua).

Tested in game on Linux (BG2EE 2.7.3, :99, private copies with UI++ v1.41 and with the game's UI), each to the game:
human fighter Kensai; elf fighter + mage (class 7); half-elf fighter/sorcerer/thief Kensai / - / Assassin; human
paladin + druid with Free Races (lawful good given; with Free alignments: chaotic evil); live race change (elf
fighter/sorcerer, human drops the sorcerer, half-elf fighter + thief = class 9).
With the free rules options (docs/FREE_KITS.md, 2026-12-08, both copies): Free Races, human fighter + mage = class 7;
No Alignment Limits, paladin with all 9 alignments, chaotic evil to the game; No Ability Minimums, paladin strength
down to 3 on the abilities screen.

Record screen: each part's line (`CGameSprite::GetExperienceEntry`, also `characters[id].classlevel.*.details` read by
Infinity UI++) names that part's kit: IEX sets the CRE kit to the part's kit (CRE kit or LOCALS IEXMCKIT2 /
IEXMCKIT3, `PartKitScope`) for the call. Tested in game (Linux, UI++): fighter/sorcerer/thief Kensai / - / Assassin
shows Kensai, Sorcerer, Assassin (was Thief). The header stays the class name, as for the engine's multiclasses.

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

On by default. `Baldur.lua`: `SetPrivateProfileString('IEX','Multiclass','0')` (read at start) brings back the
game's own class screens: no new character gets an IEX class. The rules stay in, so characters that already have one keep
working (until 0.6.13 they were removed too, and the game crashed on such a character's Level Up).
Environment variable `IEX_MULTICLASS=0` installs nothing, `1` turns everything on; it takes precedence. The IEX options screen has a **Multiclasses** tab with
the same switch and the rules, all off by default (vanilla rules), applied at once:

| Baldur.lua [IEX] key | 0 (default) | 1 |
|---|---|---|
| `Multiclass Weapon Proficiencies` | vanilla multiclass rule | best of the parts |
| `Multiclass Item Usability` | unusable if one part cannot use it | usable if one part can |
| `Multiclass Races` | vanilla rule extended (above) | every race |

- `IEX_Multiclass_SetOption(name, value)`: `'weapons'`, `'items'` or `'races'`, 0 or 1.
- `IEX_Multiclass_RaceAllowed(class, race)`: class name or ID, race ID.
- `IEX_Multiclass_Creation()`: `{sprite, race, class}` of the character being made.

- `IEX_Features.multiclass`: number of patched call sites, 0 when not installed. `IEX_Features.multiclassCreation`:
  true when the IEX classes are offered at character creation.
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

WeiDU component 5, "Free alignments" (not installed unless picked): every ALIGNMNT.2DA cell 1, single classes and
kits included. IEX_FreeRules' Baldur.lua `[IEX] 'No Alignment Limits'` option gives the same answers at run time
without changing the file; the two work together.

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

`bash tools/multiclass/run_xpcap_linux.sh <outdir> [build]` (XP cap, own Xvfb display `:95`, `XC_ONLY="I2 V2"` for
some cases): Player1 of "Chapter 1 Start" becomes FIGHTER_SORCERER_THIEF, FIGHTER_SORCERER, CLERIC_MAGE_MONK,
SHAMAN_MONK, PALADIN_CLERIC_SORCERER and the vanilla FIGHTER_MAGE_THIEF / FIGHTER_MAGE in turn, at level 1, gets 9,000,000 XP (opcode 104) and levels up (high
level abilities taken from the level-up panel's button). Each must stop at the vanilla cap (XP stat 8,000,000 in
BG2EE / EET), reach the XPLEVEL level of XP / parts in every part, and be offered high level abilities when a part
is past its LUNUMAB row: the vanilla number of picks (20 / 18 / 19 / 18 / 17 / 20 / 18), every part's abilities
listed once, spell abilities enabled only with the part's top spell level. Screenshots of the HLA panels and record screens in `<outdir>`.
