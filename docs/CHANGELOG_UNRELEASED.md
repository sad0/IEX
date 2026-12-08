# Unreleased (for the next CHANGELOG entry)

Copy into IEX-data/public-docs/CHANGELOG.md at release time.

New:

- **Damage dice advantage / disadvantage / reroll** (Windows + Linux): extended stats set with opcode 401.
  `IEX_WEAPON_DICE_ADVANTAGE` / `_DISADVANTAGE` (0..4) roll a creature's weapon damage dice again and keep the best /
  worst full roll; `IEX_DICE_REROLL_BELOW` rerolls weapon dice showing N or less once (Great Weapon Fighting).
  `IEX_SPELL_DICE_ADVANTAGE` / `_DISADVANTAGE` / `IEX_SPELL_DICE_REROLL_BELOW` do the same for the opcode 12 (Damage)
  and 17 (Heal) dice of the creature's spells. Luck is kept as the engine applies it. New Lua value point
  `effectDice(source, target, opcode, numDice, diceSize, roll)`: return a number to replace a spell's dice total
  (Maximize / Empower). All 0 by default: no rule changes. Requested by Endarire. See docs/DAMAGE_DICE.md.
- **Metamagic hooks** (Windows + Linux): `IEX_SPELL_PENETRATION` (Penetrating Spell: targets' magic resistance N
  points lower against the caster's spells), `IEX_DAMAGE_TYPE_SUBST` (Elemental Substitution: fire / cold /
  electricity / acid damage of the caster's spells becomes the chosen element), `IEX_IGNORE_SILENCE` (Silent Spell:
  the creature's own casts skip the silence test; scripts and `STATE_CHECK` still see it silenced),
  `IEX_IGNORE_SPELL_FAILURE` (Still Spell, dead magic still fails), `IEX_SPELL_RANGE_PERCENT` (Distant Spell: casting
  range N %), `IEX_SPELL_MIN_RANGE` (Reach Spell: touch spells reach N). Lua helpers
  `IEX_Spell_CastOnSecondTarget(caster, target, resref)` (Twin Spell), `IEX_Spell_SetRangeMultiplier(sprite, percent)`,
  `IEX_Spell_SetReach(sprite, range)`, `IEX_Projectile_SetLingering(projectile, rounds)` (Lingering Spell, from an
  opcode 408 projectile mutator: the area goes off again one round later), `IEX_ExtendedStatId(name)`. Requested by
  Endarire. See docs/METAMAGIC_HOOKS.md.
- **IEX_HASTE_LEVEL**: computed extended stat, 0 not hasted (movement-only haste alone counts as 0), 1 haste,
  2 improved haste. Counts opcode 16 and the spells listed in the new `IEXHASTE.2DA` (Spell Revisions' Haste /
  Improved Haste, Offensive Spin), which haste without opcode 16. Lua `IEX_Sprite_GetHasteLevel(sprite)`. Requested by
  Endarire. See docs/HASTE_LEVEL.md.
- **SPLPROT.2DA reads extended stats**: SPLPROT rows (opcodes 318 / 324 / 326...) can test X-STATS.2DA stats such as
  `IEX_HASTE_LEVEL`; the engine alone always read 0 for them.
- Compatibility patch for morpheus562's Skills and Abilities (Swiftblade haste bonuses on `IEX_HASTE_LEVEL` when IEX is
  installed: Spell Revisions' Haste and Offensive Spin count, movement-only haste does not):
  IEX-data/morpheus-compat/0004-swiftblade-iex-haste-level.patch (against S&A b50d88b), to send to morpheus562.
  Tested on a full S&A + Spell Revisions install with IEX (tools/hastetest/run_installed.sh, `HST_ONLY=swiftblade`).
