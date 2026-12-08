# Metamagic hooks

Requested by Endarire: the engine pieces that 3E / 5E metamagic feats need. IEX does not add metamagic feats or
spells. It gives stats and helpers that a mod's feats can set. All stats are 0 by default: no rule changes without
a mod.

Damage dice (Empower / Maximize style, advantage on spell dice): docs/DAMAGE_DICE.md. Haste level: docs/HASTE_LEVEL.md.

## Stats (opcode 401, STATS.IDS / X-STATS.2DA rows added by the IEX installer)

| Metamagic | STATS.IDS name | Set on | Value | Effect |
|---|---|---|---|---|
| Penetrating Spell | `IEX_SPELL_PENETRATION` | caster | 0..100 | the targets' magic resistance counts as N points lower against its spells |
| Elemental Substitution | `IEX_DAMAGE_TYPE_SUBST` | caster | 0..4 | its spells' opcode 12 fire / cold / electricity / acid damage becomes 1 fire, 2 cold, 3 electricity, 4 acid |
| Silent Spell | `IEX_IGNORE_SILENCE` | creature | 0..1 | not 0: its own casts skip the silence test (it stays silenced for everything else) |
| Still Spell | `IEX_IGNORE_SPELL_FAILURE` | creature | 0..100 | its wizard and priest spell failure are N points lower (100 = none) |
| Distant Spell | `IEX_SPELL_RANGE_PERCENT` | caster | 0..1000 | above 100: its spells' casting range is N % |
| Reach Spell | `IEX_SPELL_MIN_RANGE` | caster | 0..100 | its spells reach at least N range units (a touch spell becomes ranged) |

Details and limits:

- **Penetrating.** Read on the effect's source creature when the effect comes from a spell (`m_sourceType` 1). The
  engine rolls one magic resistance number per creature per round (`m_magicResistRoll`, 0..99) and an effect passes
  when `magic resistance <= roll`. IEX raises that roll by N (up to 127, so magic resistance 100 is passed with N large enough) while the engine adds the caster's effect
  (`CGameSprite::AddEffect` hook, `src/core/opcodes.cpp`), then restores it. Same effect as lowering the target's
  magic resistance by N for that spell only. It does not change saving throws.
- **Elemental Substitution.** Only opcode 12 effects whose type is fire, cold, electricity or acid change; other
  types (crushing, magic, poison...) are kept. Applied just before `CGameEffectDamage::ApplyEffect`
  (`src/core/damage_listener.cpp` slot hook), so resistances of the new type apply. Other opcodes of the spell
  (resistance checks, visuals) are not changed.
- **Silent Spell.** Only the silence test of the creature's own casts is skipped: around each engine call of
  `CGameSprite::Spell` / `SpellPoint` (the cast actions) and `HaveSpell` (the `HaveSpell` triggers, the inventory's
  identify button), IEX lifts the silenced bit for that call and puts it back after. Scripts, `STATE_CHECK`,
  dialogue (`CanSpeak`), sounds and the bard song still see the creature silenced. A mod that wants per-spell Silent
  Spell sets the stat for a short time (one round) before the cast.
- **Still Spell.** After each effect pass, the creature's spell failure (armor, opcode 60) is lowered by N, min 0.
  Dead magic (`m_nDeadMagic`) is kept: it still fails.
- **Distant / Reach Spell.** The engine's range test (`CGameSprite::CheckCastingRange`, used by the cast actions and
  `ForceSpell` / `ForceSpellPoint` before walking closer) is asked again when it says "out of range": with
  `IEX_SPELL_RANGE_PERCENT` P > 100, about a target point moved towards the caster (distance x 100 / P), so a spell of
  range R reaches R x P / 100; with `IEX_SPELL_MIN_RANGE` N, IEX answers "in range" within N + 2 search squares
  (16 x 12 pixels, the engine's own formula). A spell already longer than N keeps the engine's answer; unlimited
  range (0xffff) and caster-only spells are not changed. The caster casts from further away instead of walking in.
  Line of sight is still required. Range units are the SPL ability's (search squares).

## Helpers (Lua)

| Metamagic | How |
|---|---|
| Twin Spell | `IEX_Spell_CastOnSecondTarget(caster, target, resref [, casterLevel])` (`lua/IEX_Metamagic.lua`): the caster casts the spell at a second target at once, without casting time, slot or animation (opcode 146 applied to the target with the caster as source; with `casterLevel`, parameter 2 = 2 and that level) |
| Distant Spell | `IEX_Spell_SetRangeMultiplier(sprite, percent [, seconds])`: an opcode 401 effect setting `IEX_SPELL_RANGE_PERCENT` (default 6 s, one round); or the stat from the feat's own spell |
| Reach Spell | `IEX_Spell_SetReach(sprite, range [, seconds])`: the same for `IEX_SPELL_MIN_RANGE` |
| Lingering Spell | `IEX_Projectile_SetLingering(projectile [, rounds])` from an opcode 408 `projectileMutator` (docs/PROJECTILE_MUTATORS.md): see below |
| any stat by name | `IEX_ExtendedStatId(name)`: STATS.IDS id of an extended stat (0 if not defined) |
| Widen, Extend, Quicken, Persistent... | already done by OlvynSpells' metamagic on opcode 408, which IEX supports (docs/PROJECTILE_MUTATORS.md) |

**Lingering.** `IEX_Projectile_SetLingering(projectile, rounds)` changes an area projectile (`CProjectileArea`) that
goes off at once: a one-shot area (a fireball) goes off once more `rounds` rounds later at the same place (creatures
still inside are hit again; nothing happens in between), a repeating area (a cloud) gets enough extra triggers at its
own frequency to last `rounds` rounds longer. It returns false and changes nothing for other projectile classes and
for traps that wait for a creature (`AREAFLAG_TRIGGERED`): an extra trigger there would wait forever. Call it from a
`projectileMutator`, before the projectile arrives:

```lua
MYLINGER = {                              -- opcode 408, resource MYLINGER, on the caster for one round
    projectileMutator = function(context)
        IEX_Projectile_SetLingering(context.projectile, 1)
    end,
}
```

Fields used (`CProjectileArea`, from `CProjectileArea::AIUpdate` / `AreaEffect`): trigger count `m_nDuration`,
`m_explosionFrequency`, `m_bDelayedTrigger`, `m_bTriggered` (Linux +0x3be / 0x3c4 / 0x3f4 / 0x3c8, Windows 8 bytes
further: engine description constants `IEX.projarea.*`).

Example, Twin Spell from a spell's opcode 402 Lua function:

```lua
function MYTWIN(effect, sprite)          -- opcode 402 on the first target, source = the caster
    local caster = EEex_GameObject_Get(effect.m_sourceId)
    local other = MyMod_NearestOtherEnemy(caster, sprite)
    if caster and other then IEX_Spell_CastOnSecondTarget(caster, other, effect.m_sourceRes:get()) end
end
```

`IEX_Features.metamagic = { penetration, substitution, silence, spellFailure, range }` and `IEX_Features.lingering`
tell which hooks are in place on this build.

## Engine side (sad0/ee-decomp-private, BG2EE 2.7.3)

- Magic resistance: `CGameEffect::CheckSave` compares `m_nResistMagic` with the roll `CGameSprite::AddEffect` passes
  to `CheckAdd` (the sprite's `m_magicResistRoll`, bit 7 = used this round). IEX keeps bit 7 as the engine leaves it.
- Silence: `CGameSprite::Spell` / `SpellPoint` / `HaveSpell` test `STATE_SILENCED` (0x1000) on the active general
  state (inlined GetActiveStats: `m_derivedStats` or `m_tempStats`, both lifted) unless the spell is castable
  silenced. Their engine calls: Spell / SpellPoint from `ExecuteAction` only, HaveSpell from the triggers and
  `CScreenInventory::GetSpellIdentifyEnabled` (engine description `callsite` records, Linux 3 / Windows 4). The
  bit is not put back when an effect pass rebuilt the stats during the call.
- Casting range: `CheckCastingRange` (Linux 0x41b8a0, Windows 0x38b840), 4 calls each (Spell, SpellPoint,
  ForceSpell, ForceSpellPoint); not inlined anywhere.
- Spell failure: `CGameSprite::Spell` / `SpellPoint` roll `failure > rand 0..99` with `m_nSpellfailuremage` / `m_nSpellfailurepriest` (CDerivedStats +0x82 /
  +0x84, checked against Baldur.exe's opcode 60 writes); dead magic `m_nDeadMagic` (+0x2d4).
- Code: `src/core/metamagic.cpp`, `src/core/projectile_mutators.cpp` (Lingering), rules
  `src/core/damage_dice_rules.h` (`SubstituteType`, `PenetratedRoll`, `SpellFailure`, `DistantTarget`,
  `WithinMinRange`, `LingeringOf`).

## Tests

`tools/hastetest/run_linux.sh` / `run_wine.sh` (headless): magic resistance 100 blocks 20 of 20 opcode 12 effects
without the stat and lets 20 of 20 pass with `IEX_SPELL_PENETRATION` 100; `IEX_DAMAGE_TYPE_SUBST` 2 turns 60 fire
effects into cold; 50% spell failure with `IEX_IGNORE_SPELL_FAILURE` 30 gives 20. Phase `meta` (`HST_ONLY=meta` runs
it alone): silenced, a SpellNoDecRES cast fails without `IEX_IGNORE_SILENCE` and succeeds with it while the creature
still reads silenced; a range-3 spell at a creature 10 squares away fires after walking to ~3 squares without a stat
and at once from 10 squares with `IEX_SPELL_RANGE_PERCENT` 300, `IEX_SPELL_MIN_RANGE` 12 or
`IEX_Spell_SetRangeMultiplier`; a fireball-projectile spell hits its target once, and twice (the second burst one
round later) with an opcode 408 mutator calling `IEX_Projectile_SetLingering`.

Credits: requested by Endarire.
