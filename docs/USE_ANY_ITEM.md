# Use Any Item options (opcode 302)

Two run-time options and one WeiDU component, all off unless picked (they change game rules). Source:
`src/core/use_any_item.cpp`, `src/core/use_any_item_logic.h`, `weidu/IEX/lib/iex_npc_items.tpa`. Engine facts come from
the 2.7.3 binaries and our own decompilation (ee-decomp specs I2-game.md §6, I3-game.md, C1-party-rules.md §4,
E14-opcodes.md §302).

## The engine

- Opcode 302 copies its **parameter 2** into stat 191 (USE_ANY_ITEM) on every effect pass; parameter 1 is unused.
- `CInfGame::CheckItemUsable` (inventory tint, Use button) and the usability step of `CInfGame::SwapItemPersonal`
  (equipping) pass when stat 191 is set: alignment, race, opcode 319, kit and class rules are lifted; level and
  ability score minimums still apply in `SwapItemPersonal`.
- ITEM_USE.2DA is read later, by `SwapItemPersonal` (equipment slots) and `SwapItemPersonalInventory` (backpack), and
  never looks at stat 191. FLAG of the item already in the slot: 1 the USER cannot take it out, 3 nobody can, 4 it
  cannot leave an equipment slot empty. FLAG of the incoming item: 2 only the USER may equip it, 6 the USER may not
  (quick / backpack slots exempt), 5 only the USER may hold it, 7 the USER may not (backpack). USER is compared with
  the creature's script name, case ignored.
- A non-droppable item (ITM header flag bit 2 clear) cannot be moved out of a slot either (strref 0xf0002e). Boo
  (MISC84), Edwin's amulet (MISC89) and Nalia's ring (NPRING01) are not droppable in the game files.

## Use Any Item: NPC Gear (suggested by Endarire)

Baldur.lua: `SetPrivateProfileString('IEX','Use Any Item NPC Gear','1')`; environment `IEX_USE_ANY_ITEM_NPC_GEAR=1`;
Options screen, Engine Fixes tab. The `GetItemUseFlag` call made for the incoming item in `SwapItemPersonal` and in
`SwapItemPersonalInventory` is redirected: FLAG 2 / 6 / 5 / 7 becomes 0 when the creature has stat 191 (or a matching
Item Type Filter effect). Flags 1 / 3 / 4 (who may take an item out) are never touched: Boo stays with Minsc.

| Build  | Equip site (sprite, CItem**) | Backpack site (sprite, CItem**) |
|--------|------------------------------|---------------------------------|
| Linux  | 0x2e9e01 (rbx, r15)          | 0x30eca2 (r13, r12)             |
| win64  | 0x290c27 (r15, r12)          | 0x2919a5 (r15, rdi)             |

## Use Any Item: Item Type Filter (suggested by Sopa_Nova)

Baldur.lua: `SetPrivateProfileString('IEX','Use Any Item Type Filter','1')`; environment
`IEX_USE_ANY_ITEM_TYPE_FILTER=1`. For mods: opcode 302 with **parameter 1 = an ITM item type** (header offset 0x1c:
2 armor, 20 long sword, 35 wand...) lets the creature use items of that type only. Parameter 1 = 0 is the engine's
opcode (every item, stat 191 = parameter 2). Type 0 (books / misc) cannot be filtered. With the option off the engine
ignores parameter 1: such an effect allows every item, as without IEX.

How: the ApplyEffect slot of `CGameEffectUseAnyItem` is replaced (linux vtable 0xcc4f28 slot 3 = 0xcc4f50, win64
0x597c30): an effect with parameter 1 set no longer writes stat 191. Every direct call of `CheckItemUsable` and
`SwapItemPersonal` (engine description call sites; linux 3 + 8, win64 4 + 7) is wrapped: when the creature's effect
lists hold an active filtered opcode 302 (not done, not in a delay timing 3 / 4 / 5) for the item's type, stat 191 of
both stat copies is 1 for that call only, then put back (unless the call re-evaluated the effects, as a swap does).
`IEX_Eng_SwapItemPersonal` (SadoEE's respec) does the same. Stat 191 itself stays 0: `CheckStat(Myself,1,191)`,
SPLPROT and the character screen see no "use any item".

Lua: `IEX_Features.useAnyItemNpcGear` / `.useAnyItemTypeFilter`, `IEX_UseAnyItem()` -> `{npcGear, typeFilter,
flagSites, calls, why}`.

## WeiDU: Companions' bound items can be removed and moved (suggested by Endarire)

IEX.tp2 component 16 (`IEX-UnlockNpcItems`): ITEM_USE.2DA rows with FLAG 1 / 3 / 4 get FLAG 0 and their items get the
ITM droppable flag. Rows with FLAG 2 / 5 / 6 / 7 stay (NPC Gear is the option for those). Scripts, EET 2.7.3: no BCS
(override or BIFF) names MISC84; MISC89 only in AR0304.BCS, which creates it; override DLG files name neither (BIFF DLG
files not checked yet). Tested in game: Boo and Nalia's ring leave the backpack (tools/useanytest, weidu mode).

## Tests

- Host: `use_any_rules` (ctest).
- In game: `bash tools/useanytest/run_linux.sh off|gear|filter|both|weidu` and `run_wine.sh` (gamescope headless,
  muted). Expected results are written in the probe's header (tools/useanytest/probe/ua_body.lua).
