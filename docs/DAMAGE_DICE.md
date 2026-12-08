# Damage dice: advantage, disadvantage, reroll (weapons and spells)

Requested by Endarire: D&D 5e style damage dice. Roll the damage dice twice and keep the better (or worse) roll,
reroll low dice once (Great Weapon Fighting), and a Lua point to change a spell's dice total. IEX only gives the
stats and the hook: the feats, kits and spells that set them belong to the mods. All stats are 0 by default, so the
game rules do not change unless a mod sets them.

See also: docs/DICE_ROLLS.md (attack and save dice), docs/METAMAGIC_HOOKS.md (penetration, element substitution,
silent / still spell), docs/HASTE_LEVEL.md.

## For WeiDU mods: extended stats (opcode 401)

Set them like any X-STATS.2DA stat: opcode 401, special = `IDS_OF_SYMBOL (~stats~ ~NAME~)`, param2 = 0 add / 1 set,
param1 = the value. The IEX installer adds the STATS.IDS / X-STATS.2DA rows.

| STATS.IDS name | Set on | Value | Effect |
|---|---|---|---|
| `IEX_WEAPON_DICE_ADVANTAGE` | attacker | 0..4 | weapon (and launcher) damage dice: N extra full rolls, the best one is kept |
| `IEX_WEAPON_DICE_DISADVANTAGE` | attacker | 0..4 | the same, the worst one is kept |
| `IEX_DICE_REROLL_BELOW` | attacker | 0..100 | each weapon die showing N or less is rolled again once; the new face is kept (GWF: 2) |
| `IEX_SPELL_DICE_ADVANTAGE` | caster | 0..4 | dice of its opcode 12 (Damage) and 17 (Heal) spell effects: N extra full rolls, the best is kept |
| `IEX_SPELL_DICE_DISADVANTAGE` | caster | 0..4 | the same, the worst is kept |
| `IEX_SPELL_DICE_REROLL_BELOW` | caster | 0..100 | each of those dice showing N or less is rolled again once |

Rules:

- A "full roll" is all the dice of the weapon or effect (2d6 + 2d6, not die by die). The kept roll is the one with
  the best (or worst) total.
- As in 5e, any advantage and any disadvantage cancel out (one roll), whatever their values (same rule as the attack
  dice, `dice::Combine`).
- The reroll applies to each die of each roll, before the best / worst roll is picked.
- The spell stats are read on the **caster**: the effect's source (`m_sourceId`) when the effect comes from a spell
  (`m_sourceType` 1). Effects from items, scripts or with no source creature are never changed.
- Luck is kept as the engine applies it: each die rolled by IEX is rolled by the engine's own random call with the
  engine's luck modifier (attacker luck + damage luck for weapons, minus target luck for opcode 12, plus target luck
  for opcode 17), so extra rolls follow the same luck rules.
- Bonuses (strength, enchantment, damage bonus, opcode 73...) are added by the engine after the dice, unchanged.

## Lua: `effectDice` value point

```lua
IEX_NativeHook_AddListener('effectDice', function(source, target, opcode, numDice, diceSize, roll)
    -- source: the effect's source creature (nil when none), target: the creature hit / healed
    -- opcode: 12 or 17; roll: the dice total (after the stats above); return a number to replace it
    if opcode == 12 and source and EEex_Sprite_GetStat(source, IDS_MAXIMIZE) ~= 0 then
        return numDice * diceSize   -- Maximize Spell
    end
end)
```

- Called once per opcode 12 / 17 effect with dice (`numDice` > 0), before the engine adds the effect's fixed amount
  and computes saves / resistances.
- The returned value is the dice total the engine uses. Return nothing to keep `roll`.
- `IEX_Features.damageDice = { weapon = bool, effects = bool }`: the hooks are in place on this build.

Weapon damage already has the `damageRoll` point (docs/NATIVE_HOOK_POINTS.md): its `damage` value is the weapon
dice total after the weapon dice stats above (they are applied in C++ before it).

## Engine side (sad0/ee-decomp-private, BG2EE 2.7.3 Linux and Windows)

- **Weapon.** `CGameSprite::Damage` rolls the weapon's dice in a loop, one `CUtil::UtilRandInt(diceSize, luck)` per
  die (the result 0..diceSize-1, +1), then a second loop for the launcher's dice. Both calls are redirected
  (`IEX_Site_WeaponDie`, `IEX_Site_LauncherDie`, `src/core/native_stick.cpp`, `HookWeaponDie`). For each die IEX
  rolls the die of every planned roll and keeps a running total per roll; the die value returned to the engine is
  the change of the best (or worst) running total, so the loop's sum is the kept roll's total. Sneak attack dice are
  not changed.
- **Spells.** `CGameEffectDamage::ApplyEffect` (opcode 12) and `CGameEffectHeal::ApplyEffect` (opcode 17) roll
  `m_numDice` dice with `UtilRandInt(m_diceSize, luck) + 1`, one call site each (`IEX_Site_EffectDieDamage`,
  `IEX_Site_EffectDieHeal`). These are register-context hooks: the effect and the creature are read from the caller's
  registers (`IEX_DiceLoc_*` in the engine description). On the first die IEX rolls the whole plan, calls
  `effectDice`, and returns `total - numDice`; the other dice of the loop return 0, so the engine's sum is the total.
- Rules (pure, host-tested): `src/core/damage_dice_rules.h`, `tools/dicetest/damage_dice_rules_test.cpp`.
- Code: `src/core/metamagic.cpp` (effect dice), `src/core/native_stick.cpp` (weapon dice).

## Tests

- Host: `ctest` (`damage_dice_rules_test`: plans, reroll, running best / worst, substitution, penetration).
- In game, headless: `tools/hastetest/run_linux.sh` (native Linux) and `tools/hastetest/run_wine.sh` (Windows build
  under Wine). Each run applies 60 opcode 12 10d6 effects per case and compares the means (no stat ~35,
  advantage 1 ~38, disadvantage 1 ~32, reroll below 2 ~41.7, item source unchanged), 60 opcode 17 10d8 (~45,
  advantage ~49.7), and lets Player1 (fists, 1d2) hit an orc for 25 seconds per weapon case: advantage 4 -> almost
  always 2, disadvantage 4 -> almost always 1. Player1's luck (6 in the test save) is cancelled for the heal and
  weapon cases, as luck pushes every die to its maximum.

Credits: requested by Endarire.
