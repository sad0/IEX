# Action bar: IEX class bars and the customizable bar

## IEX class bars (multiclass component)

The engine gives a class it does not know the bar of a controlled creature (`CInfGame::SelectToolbar`, state 112).
For an IEX class, `lua/IEX_MulticlassUI.lua` (`IEXMC_BarButtons`) fills class slots 3-6 from the parts' bars: bard
song / shaman dance, find traps, thieving, turn undead, stealth, then Cast Spell in slot 6 for a caster.

A caster has 3 class slots, a non-caster 4. 26 IEX classes have more class buttons than that (Cleric/Mage/Thief,
Thief/Bard, Paladin/Thief...; Cleric/Monk/Bard and Paladin/Monk/Bard have 5). For those, as on the vanilla
Cleric/Thief bar (find traps, turn undead, stealth, cast spell), Thieving gives way first, and the buttons left over
go to quick item slot 3, then quick item slot 2 (bar slots 10 and 9). The Use Item button still lists those items.

| Class | Bar (slots 0-11) |
|---|---|
| Cleric/Mage/Thief | talk, weapon 1, weapon 2, find traps, turn undead, stealth, cast, use item, item 1, item 2, **thieving**, abilities |
| Thief/Bard | talk, weapon 1, weapon 2, song, find traps, stealth, cast, use item, item 1, item 2, **thieving**, abilities |
| Cleric/Monk/Bard | talk, weapon 1, weapon 2, song, find traps, turn undead, cast, use item, item 1, **thieving**, **stealth**, abilities |

Reported by Crack Baby (Discord, 2026-12-10): Cleric/Mage/Thief had no Stealth button.

## Mods' class bar listeners (multiclass parts)

Mods add buttons per class bar and kit with `EEex_Actionbar_AddListener` (Shadow Magic: Stealth in slot 5 of the mage
bar, state 1, when `getActiveStats().m_nKit` is Shadow Adept / Shadow Disciple; Artisan's Kitpack, Tactics Remix...).
Those tests never matched an IEX class (state 112) nor a part's kit kept outside the CRE header (LOCALS
`IEXMCKIT2` / `IEXMCKIT3`). `lua/IEX_ActionbarParts.lua` runs the mods' listeners (not IEX's own) once per part, with
that part's single class bar (state and button kinds) and its kit (`m_nKit` of both stat blocks, CRE kit words), then
puts everything back; state changes a listener asks for meanwhile are ignored.

- IEX class: every part. Buttons a listener adds count as class buttons (placed and overflowed as above); a class
  button a listener takes away goes only when no other part's bar has it.
- Engine multiclass: only the parts whose kit is not the CRE kit (IEX Free Kits); added buttons go to an empty class
  slot, then quick item slots 3 and 2. The CRE-kit part already got the mods' listeners on the real bar.
- `IEX_Multiclass_PartKits(sprite)` -> `{ {class, kit}, ... }` gives the part kits (format of `m_nKit`).

Reported by twicetested.444 (Discord, 2026-12-12): no Hide button for a Shadow Adept (Shadow Magic) with IEX.

## Customizable action bar (option, off by default)

Options > Multiclasses > **Customizable Action Bar** (Baldur.lua `[IEX] 'Custom Action Bar'`, 0 / 1, read at each
click). Any class, multiclass or not. `lua/IEX_ActionbarCustom.lua`.

- **Shift + right click** on bar button 1-6 (the two quick weapons and the four class buttons) puts the next button
  of the character's own set there, **Ctrl + right click** the previous one; the set loops. Kinds already shown in
  another of these slots are skipped. No empty slot in the set: the engine hides an empty button and it gets no right
  click (an empty slot of a default bar, the fighter's slot 6, can still be filled with Shift + F7).
- **Shift or Ctrl + right click on Talk** (button 0) puts the character's bar back to its default.
- The set: the buttons of the character's default class bar (slots 1-6), the class buttons the bar has elsewhere
  (the Thieving of the vanilla Cleric/Thief special abilities list, the overflow buttons of an IEX class), the
  three quick spells for a caster, the two first quick weapons. A character never gets a button its
  class does not have: the game's rules do not change.
- A class button the bar had moved to a quick item slot goes back to that quick item once it is put in slots 1-6.
- Kept per character in its LOCALS (`IEXAB1`..`IEXAB6` = button kind + 1, 0 = default): saved with the game. With the
  option off the choices stay stored but are not used.
- Group bar, lists (spells, items, abilities) and creatures that are not a class (summons) are left alone.

Engine side: the state listener runs after IEX's class bar and rewrites `m_buttonTypes`; the right click goes
through the `actionButtonR` native point, which now returns "handled" so that the engine's own right click
(configure a quick weapon / quick spell, `CInfButtonArray::OnRButtonPressed`) is skipped for that click only.

Host test: `tools/actionbar/test_actionbar.lua` (ctest `actionbar_custom`); the IEX class bars in
`tools/multiclass/test_ui.lua`.
