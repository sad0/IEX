# Item charges and the item use event

Requested by Endarire. `lua/IEX_Items.lua`; host test `tools/itemtest/test_items.lua` (`lua tools/itemtest/test_items.lua`
from the repository root, or `ctest` with `-DIEX_BUILD_TESTS=ON` when a Lua interpreter is installed).

## IEX_Sprite_UseItemCharge(sprite, slot [, ability]) -> remaining, outcome

Uses one charge of the item in equipment slot `slot` (0-38, `sprite.m_equipment.m_items`), or one unit of its stack
when the item is stackable (ITM `maxStackable` > 1: the stack count is the first counter). `ability` 0-2 picks the
counter of that ability (`m_useCount1..3`).

When the count reaches 0 the item follows its ITM ability's charge depletion behaviour (+0x24):

| Value | Rule | Outcome |
|---|---|---|
| 0 | item remains | `kept` |
| 1 | item vanishes | `removed` (`DestroyItem`) |
| 2 | replaced by the used-up item (ITM header +0x10) | `replaced` (`TakeItemReplace`); `removed` when the item names none |
| 3 | item recharges | `kept` |

`remaining` is the count left; `outcome` is `used` while it is above 0. Nothing is used (nil, reason) for an empty
slot (`no item`), an item without charges (`no charges`) or a counter already at 0 (`empty`).

The removal and replacement run as script actions, instantly, on the creature (`EEex_Action_ExecuteResponseString
OnAIBaseInstantly`), so they act like the engine's own actions on both platforms. `DestroyItem` / `TakeItemReplace`
pick the creature's first item with that resref: with two copies of the same item, the other copy can be the one
taken. To check in game.

## IEX_Sprite_AddUseItemListener(fn)

`fn(sprite, info, action)` runs when a creature starts an item use action: every ACTION.IDS action whose name starts
with `UseItem` (read when first needed, and again for each game). `info`:

| Field | |
|---|---|
| `resref` | the item (the action's string, or the item in the action's slot) |
| `slot`, `ability` | from the action's `Slot` / `Ability` parameters; `slot` is otherwise the first slot holding the item |
| `actionId`, `actionName` | the ACTION.IDS entry |

Returning true cancels the use: the action becomes NoAction (id 0) before the creature runs it, nothing is used up.
Built on the `SpriteStartedAction` event (`CGameSprite::SetCurrAction`), the same way IEX's SadoEE bridge cancels
actions. Event name for `IEX_AddListener`: `SpriteUseItem`.

In game, to check: quick item and inventory uses by the player go through one of these actions, with the fields the
action parameters say (the parameter order mapping is the engine's: S: to `m_string1/2`, I: to `m_specificID/2/3`).

## Tests

- Host: `tools/itemtest/test_items.lua`.
- In game: `tools/damagetest` (charge steps; Linux 2.7.3, 2026-12-01). 5-charge wand -> 4 `used`; scroll stack 3 -> 2
  `used`; 1-charge wands with "when drained" 0 / 1 / 2 / 3 -> `kept` (item stays at 0) / `removed` (slot empty at
  once) / `replaced` (MISC01 in the same slot; the swap shows a moment after the call returns) / `kept`; a counter at
  0 -> nil `empty`; nil sprite, slot 99, empty slot, string slot -> nil `no item`; a weapon -> nil `no charges`.
  Use listener: `UseItem("IXWAND", target)` gives resref IXWAND, slot 18, ability nil, action UseItem (34); returning
  false lets the engine use a charge (4 -> 3), returning true cancels it (3 -> 3).
  Windows build (MinGW) under Wine, 2026-12-02: same results.
