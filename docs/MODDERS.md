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
- Opcodes 400-403 and 408, `EEex_LuaTrigger`, `EEex_LuaAction`, `EEex_LuaObject`, `EEex_Target`, op214 in Lua mode.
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
