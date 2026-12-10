# Multiclasses: engine sites still giving the default answer

Inventory of the engine code (BG2EE 2.7.3, the 2.7.3 binaries, Linux addresses, Windows in brackets) where an
IEX class (CLASS.IDS 22+) still takes a default branch after the phase 1 hooks of `docs/MULTICLASS.md`. For an IEX
class `GetActiveInactiveClasses` gives active = inactive = the class, so every dual-class branch is skipped and is
not listed. Status: `todo`, `done` (with the IEX file), `data` (answered by a virtual 2DA row, see below), `n/a`.

## Rows looked up by class name (virtual rows)

`GetClassString(class)` gives the IEX row label, then the engine reads `C2DArray::GetAt(column, row name)`, which
returns the table default for a missing name. `src/core/multiclass_tables.cpp` redirects every GetAt call (491 on
Linux): when the answer is the default of a table below and the missing row (or column) is an IEX class label, the
cell is built from the parts' cells. A mod's explicit row wins. Each rule gives back the engine's own multiclass rows
from their parts' rows (BG2EE 2.7.3 data read from the game, 2026-12-04):

| Table | Rule | Check against the engine's multiclass rows |
|---|---|---|
| THIEFSKL | highest | FIGHTER_THIEF 40 25 = THIEF |
| THIEFSCL, CLASISKL | highest | CLERIC_RANGER move silently = RANGER |
| TRAPLIMT | highest | thief multis 6 |
| NUMWSLOT | lowest | every multiclass 2 (FIGHTER 4, MAGE 2, RANGER 3) |
| ALIGNMNT | lowest (all parts allow) | FIGHTER_DRUID = DRUID, CLERIC_RANGER = RANGER |
| ABCLASRQ | highest | FIGHTER_DRUID 9 0 0 0 12 15 |
| ABCLSMOD | sum | only BEAST_FRIEND has values |
| STRTGOLD | row of the part with most gold | FIGHTER_MAGE = FIGHTER, MAGE_THIEF = THIEF, CLERIC_THIEF = CLERIC |
| CLSWPBON | GETS_PROF_APR highest, UNARMED_DIVISOR highest, ZERO_SKILL_THAC0 lowest | FIGHTER_MAGE 1 0 2 (MAGE_THIEF 5 is the engine's one exception) |
| FALLEN | lowest | default 1, BLACKGUARD 0 |
| CLASTHAC, PROFSMAX | lowest / highest | every value equal |
| LUABBR, CLASCOLR | first part | (colours of the first part; the HLA list is built from every part's table, GetLevelUpAbilities) |
| CLSRCREQ | non-human race: every part and every engine multiclass made of parts of the class allow it; human: never (as the engine multiclasses). Option `Multiclass Races` = 1: any race | FIGHTER_CLERIC: parts allow elf, FIGHTER_CLERIC row does not |

A part's name carries its kit (one kit per part) inside the thief skill, snare limit and innate skill functions
(hooked to know the creature) and, for STRTGOLD / ABCLASRQ / ABCLSMOD / ALIGNMNT / CLSRCREQ, for the creature being
created. XPCAP: own row, else the lowest part (GetXPCap hook, true class names; every game's multiclass rows equal their parts', the default is lower). Not built: HPCLASS, PROFS, CLSWPBON GETS_PROF_APR in GetClassAPRBonus (their functions are hooked and
ask per part); DUALCLAS, ABDCDSRQ, ABDCSCRQ (an IEX class does not dual); STWEAPON (absent from 2.7.3); KITTABLE
(the class-by-class creation screen lists each part's kits). BACKSTAB / SNEAKATT / CRIPPSTR are read per part by the
engine (GetSubClasses), true class rows as for the engine's multiclasses.

## Gameplay

| Behaviour | Site | Function | Status |
|---|---|---|---|
| spontaneous casting | 360 | CheckSpellLoss @0x409ac0 | done (multiclass_sites.cpp) |
| | / 539 | MemorizeAllSpellsMage @0x41e800 [0x3a5a70] / Priest @0x41ea00 | done (multiclass_sites.cpp) |
| | | RemoveSpell action @0x421900 [0x3b0580] | done (multiclass_sites.cpp) |
| | / | DecrementMemorized in Spell @0x438080 / SpellPoint @0x43b0e0 | done (multiclass_sites.cpp) |
| | | Rest @0x456090 | done (multiclass_sites.cpp) |
| | | SetMemorizedFlag @0x481280 [0x374470] | done (multiclass_sites.cpp) |
| | / 572 | RemoveSpellsMage @0x4819c0 / Priest @0x481e40 | done (multiclass_sites.cpp) |
| | | op261 RememorizeSpell @0x1b4760 | done (multiclass_sites.cpp) |
| | | RemoveRandomSpell @0x1b3200 | done (multiclass_sites.cpp) |
| | | p15::Memorize (IsUsableSubClass sorcerer/shaman blocks both books) | done (multiclass_sites.cpp) |
| monk | | SetMonkAbilities @0x4821c0 [0x374b20] (level = average of the class) | done (multiclass_sites.cpp) |
| | | Remove/AddClassAbilities call SetMonkAbilities for class 20 | done (multiclass_sites.cpp) |
| | 209 | CGameSpriteEquipment::Unmarshal @0x482400 [0x37b7a0] fist item | done (multiclass_sites.cpp) |
| | 893 / 835 | Hit @0x431800 / Damage @0x433290: monk fists armed | done (multiclass_sites.cpp) |
| | | AttackReevaluate @0x450ea0 | done (multiclass_sites.cpp) |
| paladin / ranger fall | | CheckReputation @0x4304a0 [0x38f440] | done (multiclass_sites.cpp) |
| | | GetClassFallenNotice @0x29daa0 | done (multiclass_rules.cpp) |
| | | triggers FallenPaladin / FallenRanger | done (multiclass_sites.cpp) |
| turn undead, lay on hands | | GetTurnUndeadLevel @0x475ff0 | done (multiclass_sprite.cpp) |
| | | GetLayOnHandsAmount @0x29ff80 [0x2418a0] | done (multiclass_rules.cpp) |
| | | UpdateLuaStats @0x4be1d0 (record lines) | todo (paladin record lines read the class once) |
| ranger hated race | / | Hit / Damage +4 | done (multiclass_sites.cpp) |
| bard | | BattleSong @0x41bc80 | done (multiclass_sites.cpp) |
| | | GetBaseLore @0x2a4f80 (Blade halving) | done (multiclass_sites.cpp) |
| action bar | | SelectToolbar @0x2e1480 [0x28c7c0] | done (IEX_MulticlassUI.lua, action bar listener) |
| level drain / level | | LowerLevels (op96 @0x1c0750, op216 @0x1c25c0): XP 0 | done (multiclass_sites.cpp, vtable slots) |
| | | LevelDrain::ApplyEffect @0x1c4150: skills | todo (drain does not lower an IEX class's skills) |
| CLSSPLAB row = class | | op15 / op44 mode 3 | todo (CLSSPLAB by class ID: no row for an IEX class) |
| exact class match | | op319 usability | n/a (exact by design) |
| | | SPLPROT class | n/a (groups go through OfType) |
| warrior tie-break | | GetCharacterCriteria | n/a (vanilla multiclasses are not warriors here either) |
| kits | | GetClassAbilityTable | done (multiclass_kits.cpp) |
| | | GetProficiencyClassIndex / GetClassProficiency | done (multiclass_rules.cpp) |
| | | backstab / sneak attack / crippling strike kit rows | n/a (engine reads true class rows per part, as for its multiclasses) |
| cleric/ranger spells | | AddNewSpellsPriest option | done (multiclass_sites.cpp) |

## Level-up (CScreenCreateChar reused by the record screen)

| Behaviour | Site | Function | Status |
|---|---|---|---|
| thief skill points | C4:822-906 | ResetLevelUpPanel @0x3499d0 [0x2bf8e0] | done (multiclass_sites.cpp) |
| previous caster level | C4:621 | same | done (multiclass_sites.cpp) |
| proficiency cap | C4:643 | same (PROFSMAX row, GetLevel(c, c)) | data |
| new known spells | U3a:854-891 | ShowNextSpellScreen @0x351c60 [0x2c3720] | done (multiclass_sites.cpp) |
| spell book shown | U3a:722-817 | UpdateChooseMagePanel @0x3510e0 [0x2c4930] | done (multiclass_sites.cpp) |
| picked spells | C3:735 | AddChosenSpellsToKnown @0x343d90 [0x2b17a0] | done (multiclass_sites.cpp) |
| cancel | U3a:105-110 | CancelMemorizeSpells @0x34e0f0 | n/a (GetWizardLevel is hooked) |
| ranger free stars | C3:780-803 | OnProficiencyPlusMinusButtonClick @0x347f30 [0x2be0a0] | done (multiclass_sites.cpp) |
| paladin summary lines | C3:994 | UpdateProficienciesPanel @0x33dde0 | todo (paladin lines of the summary) |
| priest book memorizing | | UpdateMainPanel @0x37e310 | n/a (IsUsableSubClass is hooked) |

## Action bar and stores

| Behaviour | Site | Function | Status |
|---|---|---|---|
| song click | | OnLButtonPressed @0x2d4580 [0x2635e0] | done (multiclass_sites.cpp) |
| pick pocket cursor | | same | done (multiclass_sites.cpp) |
| two-book quick spells | | | done (multiclass_sites.cpp) |
| steal | | IsThiefSelected @0x383f50, IsStealItemButtonClickable @0x384b90 | done (multiclass_sites.cpp) |

## Character creation

| Behaviour | Site | Function | Status |
|---|---|---|---|
| Done on the multiclass panel | U3a:212-228 | IsDoneButtonClickable @0x34e630 [0x2b67f0] | n/a (IEX classes are picked in IEXMC) |
| exceptional strength | | ResetAbilities @0x33b610 | done (multiclass_sites.cpp) |
| mage kit minimum | | | done (multiclass_sites.cpp) |
| paper doll armour | U3a:439-510 | CompleteCharacterClass @0x34faf0 | done (multiclass_sites.cpp) |
| spells at creation | U3b:58-73 | ResetChooseMagePanel @0x354350 | done (multiclass_sites.cpp) |
| Done masks | U3d:641, 798-911, 997 | OnDoneButtonClick @0x3600d0 [0x2b9020] | done (multiclass_sites.cpp) |
| proficiencies panel | U3b:754, 777, 836-889 | ResetProficienciesPanel @0x354580 [0x2c1f30] | done (multiclass_sites.cpp) |
| auto spells | 247-296 | AutoPickMageSpells @0x362660 | n/a (school test of the mage part; shaman test never true) |
| summary | U3a:980-1148 | UpdateMainPanel @0x352290 | todo (creation summary lines) |
| wrap-up spells | | CompleteCharacterWrapup @0x343160 [0x2b3f90] | done (multiclass_sites.cpp) |
