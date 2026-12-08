# Extra dice: advantage, disadvantage, bonus dice

Requested by Endarire: more dice in the engine's rolls, D&D 5e style (advantage / disadvantage, rerolling a failed
save or a missed attack, a reward for a double critical, effects that add dice to rolls).

## For WeiDU mods: extended stats (opcode 401)

Set like any X-STATS.2DA stat (see docs/CRITICAL_HITS.md): opcode 401, special = `IDS_OF_SYMBOL (~stats~ ~NAME~)`,
param2 = 0 add / 1 set, param1 = the value. The IEX installer adds the STATS.IDS / X-STATS.2DA rows.

| STATS.IDS name | Set on | Value | Effect |
|---|---|---|---|
| `IEX_ATTACK_ADVANTAGE` | attacker | 0..4 | extra d20s on its attack rolls, the best one is kept |
| `IEX_ATTACK_DISADVANTAGE` | attacker | 0..4 | extra d20s on its attack rolls, the worst one is kept |
| `IEX_DEFENSE_DISADVANTAGE` | target | 0..4 | creatures attacking it roll with disadvantage (Blur style) |
| `IEX_SAVE_ADVANTAGE` | creature | 0..4 | extra d20s on its saving throws, the best one is kept |
| `IEX_SAVE_DISADVANTAGE` | creature | 0..4 | extra d20s on its saving throws, the worst one is kept |
| `IEX_ATTACK_BONUS_DIE` | attacker | -100..100 | +1dN to the to-hit total (N = value; -N = -1dN, Bane style) |
| `IEX_SAVE_BONUS_DIE` | creature | -100..100 | +1dN to the save roll (N = value; -N = -1dN) |

Rules:

- 5e: any advantage and any disadvantage cancel out (one die), whatever the values. A value of 2 rolls two extra
  dice (Elven Accuracy). Disadvantage on an attack = the larger of the attacker's own stat and the target's
  `IEX_DEFENSE_DISADVANTAGE`.
- "Reroll a missed attack / a failed save once" gives the same hit/save outcome as advantage (it hits or saves when
  either die does), so these stats cover it. A limited number of rerolls (3 per day...) is a Lua listener's job:
  count the uses in the listener.
- The attack bonus die is part of the to-hit total (it shows in the to-hit debug text as part of `+Right:` /
  `+Left:`); it does not change the natural roll, so it never turns a roll into a critical.

## Engine side (what the engine does, from our own reverse engineering of the game binaries)

- **Attack.** `CGameSprite::Hit` rolls one d20 (`CUtil::UtilRandInt(20)`) and uses it for the critical hit /
  critical miss checks and the to-hit total. IEX's `hitRoll` call site (`src/core/native_stick.cpp`, `HookHitRoll`)
  rolls the extra dice there and returns the kept die, before the `hitRoll` Lua listeners. The bonus die is added to
  the attacker's `m_THAC0BonusRight` / `m_THAC0BonusLeft` (both stat blocks, as Hit reads the active one) for the
  length of the Hit call only (`HookHit`). Calling Hit twice is not an option: it shows its feedback and fires
  critical-miss spells.
- **Saving throws.** The engine rolls the five saves once per AI round (`m_saveVSDeathRoll`..`m_saveVSSpellRoll`,
  1..20) and every effect the creature receives that round is checked against them
  (`AddEffect` -> `CGameEffect::CheckAdd` -> `CheckSave`; bit 7 marks the roll used). IEX keeps that rule: from the
  `CGameSprite` vtable `AddEffect` hook (`src/core/opcodes.cpp`), `DiceBeforeAddEffect` (`src/core/dice.cpp`)
  changes the round's rolls the first time the creature receives an effect that round, so all effects of a spell
  still share one roll. A new round is recognised by the rolls no longer being the ones IEX wrote. An effect added
  without the vtable call (a direct engine call) sees the rolls as they are.
- Rolls above 20 are kept (a +1dN bonus can exceed 20), up to 127 (the engine keeps 7 bits).

## For Lua mods

- `saveRoll(sprite, save, roll) -> roll` (value point): the round's save roll after IEX's dice; save 0 death,
  1 wands, 2 polymorph, 3 breath, 4 spell. Fires once per save per round, the first time the creature receives an
  effect that round.
- `doubleCritical(attacker, target, critical)` (plain listener): `Hit` returned a hit and two or more advantage dice
  rolled a natural 20; `critical` = the critical flag after helmets / immunity (1 = critical, 0 = stopped, 2 = stopped
  with the `critBlocked` switch). The reward is up to the mod.
- `hitRoll(attacker, target, roll 0..19)` already existed; it now receives the kept die.
- `IEX_RollDice(count, sides [, keep])` -> total; keep > 0 sums the highest `keep` dice, keep < 0 the lowest.
- `IEX_Features.diceRolls = { attack = bool, saves = bool }`: the hooks are in place on this build.
- Extra damage dice: already possible with the `damageRoll` listener (`IEX_RollDice` for the dice).

```lua
IEX_NativeHook_AddListener("doubleCritical", function(attacker, target, critical)
    -- e.g. a spell on the target, a heal for the attacker...
end)
```

## Tests

- Host: `tools/dicetest/dice_rules_test.cpp` (`cmake -DIEX_BUILD_TESTS=ON`, `ctest`).
- In game: `tools/dicetest` (`run_linux.sh`, `run_wine.sh`): attack, save and casting phases with Player1 and a scriptless orc.
