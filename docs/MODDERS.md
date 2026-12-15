# IEX for mod authors

IEX is an engine extender for BG2EE and EET 2.7.3 (Windows and Linux) that answers the EEex API mods already use.
This page says what a mod written for EEex can expect under IEX and how to make it work with both. Report problems
to IEX (https://github.com/sad0/IEX-releases/issues), not to EEex.

## Detecting IEX

| Where | Check |
|---|---|
| WeiDU | `MOD_IS_INSTALLED ~IEX/IEX.TP2~ ~0~` (IEX core) |
| WeiDU, multiclasses | `MOD_IS_INSTALLED ~IEX/IEX.TP2~ ~4~` |
| WeiDU, a real EEex | `FILE_EXISTS ~InfinityLoader.exe~ AND FILE_EXISTS ~EEex_scripts/EEex_Main.lua~` (IEX installs neither) |
| Lua | `IEX_Platform` is `'win64'` or `'linux64'` under IEX, `nil` under EEex |

## The EEex alias

IEX core installs `EEex/EEex.tp2`, an empty component labelled `B3-EEex-Main` and logged as
`~EEEX/EEEX.TP2~ #0 #0 // IEX compatibility alias`, plus comment-only probe files (`M___EEex.lua`, `EEex_*.lua`).
So these checks pass under IEX with no change to the mod:

- `MOD_IS_INSTALLED ~EEex.tp2~ (ID_OF_LABEL ~EEex.tp2~ ~B3-EEex-Main~)`: **recommended** way to require EEex.
- `MOD_IS_INSTALLED ~EEex.tp2~ ~0~`, `REQUIRE_COMPONENT ~EEex.tp2~ 0`, `FILE_EXISTS_IN_GAME ~EEex_Actionbar.lua~`...

`REQUIRE_COMPONENT ~EEex.tp2~ 1` fails under IEX (the alias is component 0; in EEex 1.3 the main component is 1).
Use the label check above if the component only needs the Lua API.

## What IEX supports

- The Lua API: EEex_* functions, listeners, engine objects and fields. `IEX/IEX_API.txt` lists every EEex name IEX
  defines; calling one it does not define logs it once in `IEX/missing_api.txt` and in `IEX.log`.
- Opcodes 400-409: 404 / 405 (action bar overrides, docs/OP404_405.md), 406 (render as flying), 407 (cast a spell
  on removal; both: docs/OP406_407.md), and EEex 1.3.1's changes to existing opcodes (docs/EEEX_OPCODE_PARITY.md), `EEex_LuaTrigger`, `EEex_LuaAction`, `EEex_LuaObject`, `EEex_Target`, op214 in Lua mode.
- STATS.IDS extensions through X-STATS.2DA (opcode 401).

## What IEX does not support

IEX has no assembler and no JIT. `EEex_Hook*`, `EEex_JITAt` requests are routed to native C++ hook points when IEX
knows the site (`docs/NATIVE_HOOK_POINTS.md`); unknown sites are logged and ignored. `EEex_JITNear*` stays
undefined. IEX does not read `InfinityLoader.db`: `EEex_Label` / `EEex_TryLabel` only answer labels IEX implements.
IEX core does not create `InfinityLoader.db`, so `FILE_EXISTS ~InfinityLoader.db~` still means "EEex's loader is
here". Component 6 of IEX.tp2 creates an empty one for installers that `APPEND_OUTER` their patterns to it (Skills and
Abilities); with it installed, that test is true under IEX too. To append patterns, prefer
`ACTION_IF FILE_EXISTS ~InfinityLoader.db~ BEGIN APPEND_OUTER ... END` and an `EEex_TryLabel` check at run time.

So a component built on asm hooks should either test `EEex_TryLabel(label)` and turn itself off when it returns
nil, or require a real EEex at install (table above). Tell us which sites you need: IEX can add native points for
them.

## Classes

- IEX multiclasses (component 4) use class IDs 22 to 254 (`IEXMULTI.2DA`, `docs/MULTICLASS.md`). A game can move
  a class to another ID; it keeps the choice in GLOBAL variables `IEXMC<id>`.
- Lua: `IEX_Multiclass_SubClasses(id)` returns `{sub1, sub2[, sub3], name = ...}` (base classes in level-slot
  order: sub1 uses LEVEL, sub2 LEVEL2, sub3 LEVEL3) or nil for a class that is not IEX's;
  `IEX_Multiclass_IdOf(name)`, `IEX_Multiclass_NameOf(id)`.
- **If your mod adds classes with IDs of their own, list them in CLASS.IDS** (before or after IEX). IEX leaves
  any ID in its range that CLASS.IDS gives to another symbol alone: none of its classes takes it, in any game.
- IEX symbols follow the order fighter, paladin, ranger, cleric, druid, shaman, mage, sorcerer, monk, thief, bard
  (`FIGHTER_CLERIC_SORCERER`: cleric in LEVEL2). Read the slot from `IEX_Multiclass_SubClasses` rather than from the
  symbol.

## Race & Class choices

With multiclasses on, IEX's Race & Class screen (game UI and Infinity UI++) replaces the engine's race, class, kit and
alignment screens, so a mod that adds rows to `chargen.class` (Skills and Abilities' Favored Soul) is not seen there.
Register the choice instead; it shows as a row under its base class and is that class for the engine, alone or as
a part of a multiclass (the game's or an IEX one):

```lua
if IEX_RaceClass_AddChoice then   -- IEX_RaceClass_API >= 1
  IEX_RaceClass_AddChoice{
    key = 'MOFS', base = 3,                    -- stable key, CLASS.IDS base class (one of the 11)
    name = 'Favored Soul', desc = 12345,       -- string or strref
    kits = false,                              -- default: the part takes no kit; true: the base class's kits
    allows = function(info) return true end,   -- optional: may this class hold the choice?
    title = function(info) return nil end,     -- optional: class name shown (string / strref)
    onConfirm = function(info) end,            -- Done, before the abilities screen
    onCancel = function(info) end,             -- Back, or Race & Class opened again for that character
  }
end
```

- `info` = `{kind = 'single' | 'vanilla' | 'iex', class, name, parts}`: `class` is the CLASS.IDS ID (nil in
  `allows` for an IEX class that has no ID in this game yet), `name` its class table row (`FIGHTER_CLERIC`,
  `CLERIC_SORCERER`...), `parts` the base classes in level-slot order. `onConfirm` / `onCancel` also get `key`,
  `base`, `race`, `sprite` (object ID of the character) and `classRow` (the `chargen.class` entry the UI's later
  screens read).
- Registering a key again replaces it (menu reloads); `IEX_RaceClass_RemoveChoice(key)`;
  `IEX_RaceClass_GetChoices()` gives `{[base] = key}` of the current picks.
- An ordinary pick of the base class never calls your callbacks. A confirmed choice of a character that was accepted
  is dropped silently when the next character opens Race & Class.
- The character being made: `IEX_Multiclass_Creation().sprite`, or the EEex field
  `EngineGlobals.g_pBaldurChitin.m_pEngineCreateChar.m_nGameSprite` (the same engine field, `CScreenCreateChar`
  +0x770, -1 when there is none). Both are set from the start of a creation (and on level-up / dual-class, the
  creature being changed) until it is accepted or cancelled.

### High-level abilities picked

`IEX_Sprite_GetSelectedHLAs(sprite)` returns the HLAs picked in this session, in order:
`{ {ability = 'GA_SPPR721', kind = 'GA', resref = 'SPPR721'}, ... }`. The EEex field works too:
`sprite.m_lstSelectedLevelUpAbilities` (`m_nSize`, `m_pData`; each entry read with
`EEex_PtrToUD(address, 'Pointer<CAbilityData>').reference`, then `entry.m_effect.m_pchData:get()`). The engine fills
it in `CScreenCreateChar::CompleteCharacterHighLevelAbilities`, when the player clicks Done on a character creation or
level-up with HLAs chosen. The list is not saved: after loading a game it is empty until the next HLA choice. The
abilities themselves stay on the creature as its effects.

## Career rules

A class that lives on an existing engine class slot (Skills and Abilities' Warlock on the thief slot of a
Fighter/Thief, say) can give that career of that character its own rows in the engine's class tables. Off unless a mod
sets rules; nothing changes for other characters or other parts.

```lua
if IEX_Career_API then   -- 1 when the engine side is installed (multiclass layer on, 2.7.3 Linux / Windows), 2 with aprLevel
  IEX_Career_Set(sprite, 4, {       -- sprite or object ID; slot = base class ID of the part (4 = thief)
    xp = 'MAGE',                    -- XPLEVEL.2DA row
    thac0 = 'CLERIC',               -- THAC0.2DA row
    attacks = 'none',               -- 'class' (default) | 'none' | a CLSWPBON.2DA row (GETS_PROF_APR)
    symbol = 'WARLOCK',             -- name in the HLA rows (LUABBR / LUNUMAB)
    aprLevel = 1,                   -- IEX_Career_API >= 2: level for the WSPATCK.2DA column (weapon attacks)
  })
end
IEX_Career_Get(sprite, 4)   -- {xp, thac0, attacks, symbol, aprLevel} or nil
IEX_Career_Clear(sprite, 4) -- back to the slot's rows (no slot: every slot)
```

- Per character and per slot: a Fighter/Warlock sets slot 4 only and its fighter part keeps its own XP, THAC0 and
  warrior attacks. A single-class character uses its class ID as the slot. A key left out keeps the slot's row.
- The rules are LOCALS of the creature (`IEXCAR` bit mask, `IEXCAR<X|T|A|S><slot>` strings, at most 31 characters),
  saved with it. At character creation set them in `IEX_RaceClass_AddChoice`'s `onConfirm` (its `info.sprite` is
  the character being made): once the class is chosen, `IEX_Career_Set` / `IEX_Career_Clear` on that character work
  out its starting levels (a game started above level 1) and base THAC0 again. `IEX_Career_Relevel(sprite)` does it
  by hand: levels from 0 for the creature's experience, as the engine does after the class choice.
- What uses them (the engine's own code reads the row named here instead of the slot's class name):
  - `xp`: level from experience (`CRuleTables::GetNextLevelSubClass`: creation at a higher starting level, every
    level-up), the next level's experience (`GetNextLevelXP`: record screen, the "XP the level needs" of the inactive
    class of a dual-class). The engine only raises a level from experience: rules set on a creature that already has
    levels apply from its next level-up.
  - `thac0`: `FindTHAC0` (the best part still wins, as for any multiclass).
  - `attacks`: the part's `GETS_PROF_APR` in `GetClassAPRBonus`. `'none'`: this part never gives warrior attacks.
  - `aprLevel` (`IEX_Career_API` 2 or more): the level the part counts with in `GetClassAPRBonus`, the column of
    `WSPATCK.2DA` (its real level when lower). `1`: weapon training gives its first-column attacks, warrior levels
    of that slot add nothing (Skills and Abilities 7.2 pacts). The `GETS_PROF_APR` test (`attacks`) still decides
    whether the part counts at all.
  - `symbol`: the HLA table (`LUABBR.2DA` row: single class `<symbol>`; multiclass the part names joined by `_`,
    `FIGHTER_WARLOCK`) and the number of HLAs (`LUNUMAB.2DA` row `<symbol>`, `MULTI2<symbol>` for a part of a
    two-class character). A row the table does not have keeps the engine's row, so add yours (`LUABBR` `WARLOCK`,
    `FIGHTER_WARLOCK`; `LUNUMAB` `WARLOCK`, `MULTI2WARLOCK`...).
- Not covered: class abilities (CLAB), saving throws, hit dice, proficiency slots, thief skills, spell tables, the
  class name shown (use a kit or the Race & Class `title`), level drain / level-change effects (opcode 46 / 216 read
  XPLEVEL by class), scripts' `Class()` and `LevelInClass()`.
- `IEX_Sprite_GetExperience(sprite)` returns the record screen's experience text and the table it fills
  (`classlevel.first.nextLvlXp`...), to check what the player sees.

## Extra spell levels (wizard 10+, priest 8+)
Option `Extra Spell Levels` (Baldur.lua [IEX], off by default), or the WeiDU group "HLA spells: level and slots".
IEX adds no spells: it gives mods spell levels past wizard 9 / priest 7. Details: docs/SPELL_LEVELS.md.
- A spell of level 10 is a CRE known / memorization record with level 9 (0-based), as for the engine's levels. Once a
  save uses them, avoid going back (option off, IEX removed).
- Learning works as for the engine's levels: opcode 147 (scrolls, items, spells), the `AddSpecialAbility` action and
  WeiDU `ADD_KNOWN_SPELL` put a priest / wizard SPL of level 8+ / 10+ (SPL header level, 0x34) on that level. A level
  past the maximum (IEXSPLVL.2DA) is refused. Scroll XP: XPBONUS.2DA row `LEARN_SPELL`, column 10+ (0 in the base game).
- Class lists of the extra levels: name the files `SPWI<level><nn>` / `SPPR<level><nn>` (`SPWI1001`, `SPPR801`), or
  add rows to IEXSPLST.2DA (`<resref> WIZARD 10`, any resref). Priests with slots there learn them like their 1-7
  spells; sorcerers / shamans pick them at level up from a column `10` (`8`) in SPLSRCKN (SPLSHMKN); no usable spell,
  no pick. HIDESPL.2DA and the SPL's class / alignment flags apply as for the engine's levels.
- Extending a class table past its last spell level from WeiDU: `LAF IEX_EXTEND_SPELL_TABLE INT_VAR upto = 12 STR_VAR
  table = ~MXSPLWIZ~ RET max_level END` (in weidu/IEX/IEX.tp2; copy it into your mod). Each new column is the last
  one moved down by the table's own gap; `upto = 0` goes as far as the table allows. Add a row to IEXSPLVL.2DA with
  the levels you reach.
- Bards, paladins, rangers: extend MXSPLBRD / MXSPLPAL / MXSPLRAN the same way (the IEX component leaves them alone);
  tested: slots, automatic paladin / ranger spells, book, memorize, cast.
- Spell numbers for levels 10+: SPWI<level><nn> = 20000 + level * 100 + nn, SPPR<level><nn> = 10000 + level * 100 +
  nn (SPWI1001 = 21001). Add them to SPELL.IDS and use them in scripts like any number; Lua
  `IEX_SpellLevels_SpellNumber(resref, level)` / `IEX_SpellLevels_SpellResref(number)`. Resref forms (`SpellRES`) still
  work and also run without IEX.
- Protections for levels 10+: the engine's opcodes with the level past 9 (op102 / op199 parameter 1, op200 / op201 /
  op259 parameter 2). A level 10+ spell is stopped only by a protection of its own level.
- HLA choice 1c ("Epic Spell Slot"): `IEXHLA.2DA` rows `EPIC_MAGE` / `EPIC_PRIEST` name the HLA resrefs that add one
  slot of wizard 10 / priest 8 per pick (`GA_IEXEPSW` / `GA_IEXEPSP` in LU*.2DA). A mod adding a full caster's HLA
  table after IEX can add the same `GA_` row (NUM_ALLOWED 5).
- Slots: the MXSPL* column named after the level (`10` in MXSPLWIZ, `8` in MXSPLPRS...). Highest level shown:
  IEXSPLVL.2DA, columns `MAX_PRIEST` / `MAX_MAGE`, one row per mod.
- op42 / op62 work on these levels: bit 9 of parameter 2 = level 10; `0x80000200` = wizard level 10 alone (a plain
  `0x200` already means "double one level").
- Spell level protections (op102, op199, op200, op201, op259) treat a spell of SPL level 10+ as level 9.
- Spell numbers: SPELL.IDS numbers cannot hold level 10 (`type*1000 + level*100 + nn`). Cast and test these spells by
  resref: `SpellRES`, `ForceSpellRES`, `ReallyForceSpellRES`, `ApplySpellRES`, `HaveSpellRES`.
