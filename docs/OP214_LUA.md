# Opcode 214 "from Lua" (parameter 2 = 3)

Mods written for EEex use opcode 214 (Select Spell) with **parameter 2 = 3**: the resource names a global Lua
function `fn(effect, sprite)` that returns an iterator of button data (`EEex_Actionbar_GetOp214ButtonDataItr(...)`).
The creature is offered exactly those spells.

Example: Artisan's Kitpack, component "Modal Abilities Menu (EEex)". Its button applies spell `C0EEex_1`, which
holds one effect: op214, parameter 2 = 3, resource `M_C0_MOD`. `M_C0_MOD` lists the rows of `C0EEex_M.2DA` (Power
Attack, Expertise, Rapid Shot...) that the creature knows.

## Before IEX 0.6.1

The engine only knows parameter 2 = 0, which reads a 2DA. **Any other value lists every known wizard spell**, with
one use per button and no count shown (`CGameEffectSecondaryCastList::ApplyEffect`, from our own reverse engineering
of the game binaries). Under IEX the modal menu therefore offered the creature's wizard
spells, castable without limit, and no modal ability (report from twicetested.444, 2026-12-08).

`EEex_Utility_MutateItr` was also an alias of `ApplyItr`. It returned what the mod's function returned, which is
nothing in `M_C0_MOD`, so the iterator stopped at once. It now runs the function and passes the original values on.

## How IEX does it

- `src/core/op214_lua.cpp` replaces the ApplyEffect slot of the `CGameEffectSecondaryCastList` vtable, found from
  the first opcode 214 effect `DecodeEffect` returns, the same way as the damage listener.
- Parameter 2 ≠ 3: the engine function runs unchanged.
- Parameter 2 = 3:
  1. `IEX_Op214Collect(effect, sprite)` (`lua/IEX_Op214.lua`) calls the function and sends each button back
     through `IEX_Op214AddButton`.
  2. The engine function runs in 2DA mode with a resource that does not exist. That gives an empty list in the
     creature's slot and puts the bar in the spell list state.
     The action bar listeners (`EEex_Actionbar_AddListener`) are held during that call: they would see the empty
     list.
  3. IEX adds one `CButtonData` per button to that list and calls `CInfButtonArray::SetState(0x6f)` again (the
     engine builds the bar buttons from the list there), puts back the last state the engine call left (so closing
     the list goes back to the class bar), then runs the action bar listeners once, on the full list.
- If the function is missing or raises an error, nothing is offered: never the "every known wizard spell" list.
- Each button gets the ability's icon, the generic name, the type `m_abilityId.m_itemType`, the resref, the target
  type and count, `m_count` (at least 1) and `m_bDisplayCount`, `m_itemNum` and `m_abilityNum` -1, like the engine's
  own 2DA lists.
- Bubb's Spell Menu Extended opens its own menu on that state (its "Opcode #214" mode, from the action bar listener)
  and lists the creature's internal list. It shows no count for these lists (its choice), and only lists buttons
  with `m_abilityNum` -1.
- The creature's list slot (`CGameSprite +0x4f00` on Linux, not in the Windows description) is found on the first
  call: it is the only sprite word the engine call changes. `IEX.log` logs it and `IEX_Op214Info()` reports it.

## Not IEX

Artisan's `C0_MODAL.MENU` places its button at a fixed spot made for the vanilla action bar, so with Infinity UI++
the button can sit off the bar.

## Tests

- Host test: `lua tools/op214/test_op214.lua` (ctest `op214_lua`). It runs Artisan's `M_C0_MOD` unchanged on a
  mock creature.
- In game: Artisan's modal spell on a creature that knows Power Attack plus wizard spells. Only the modal abilities
  must be offered. Tested 2026-12-08 on Linux and Wine, with the game's UI and with Infinity UI++ 1.4 + Bubb's Spell
  Menu Extended 5.2 (modal button, Bubb's opcode 214 mode, casting from it, Bubb's normal spell menu before and after).
