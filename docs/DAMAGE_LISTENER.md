# Damage dealt listener

Requested by Endarire ("IEX lacks a code hook from EEex to fire after damage is dealt"). IEX 0.4.3+.

```lua
IEX_Sprite_AddDamageListener(function(context)
	if context.hpLost > 0 and context.source then
		-- context.source hurt context.target for context.hpLost hit points
	end
end)
```

The listener runs after an opcode 12 (Damage) effect has been applied to a creature, whatever brought it: weapon
hits (the base weapon damage is an opcode 12 effect), spells, items, scripts, periodic damage. It runs once per
effect, when the engine marks the effect as applied.

| Field | Value |
|---|---|
| `target`, `targetID` | the creature the effect was applied to (`CGameSprite`) and its object id |
| `source`, `sourceID` | the effect's source object (`nil` / -1 when there is none or it no longer exists) |
| `effect` | the `CGameEffect`; in mode 0 `m_effectAmount` now holds the final amount the engine computed (after resistances) |
| `damage` | `effect.m_effectAmount` (modes 2 and 3: still the percentage, use `hpLost`) |
| `damageType` | `m_dWFlags & 0xFFFF0000` (DMGTYPE.IDS: 0 crushing, 0x10000 acid, 0x20000 cold, 0x40000 electricity, 0x80000 fire...) |
| `mode` | `m_dWFlags & 0xFFFF` (0 normal, 1 set to value, 2 set to %, 3 lose %) |
| `hpBefore`, `hpAfter` | the target's current hit points before and after the effect |
| `hpLost` | `hpBefore - hpAfter`: 0 when the damage was resisted or the target is immune, negative if they went up |

Return values are ignored (the damage is already done). The listener runs inside the engine's effect processing:
apply follow-up effects through a queued action or on the next tick rather than editing the target's effect lists
directly. `IEX_Features.damageListener` tells whether this build supports it; `IEX_DamageListenerInfo()` gives the
hook state (`hooked`, `calls`, `dispatched`, `refused`) for debugging.

To change damage before it lands, use `EEex_Sprite_AddAlterBaseWeaponDamageListener` (weapon hits) or opcode 403.

## Engine side

`src/core/damage_listener.cpp`. The `ApplyEffect` slot of the `CGameEffectDamage` vtable is replaced. That class has
no vtable symbol in the Windows description, so the slot is found at run time from the first opcode 12 effect the
engine builds: every `CGameEffect::DecodeEffect` result (`effects.cpp` already hooks its call sites) and the weapon
damage effect `CGameSprite::Damage` returns (`lua_sprite_hooks.cpp`). Before patching, the vtable's `Copy` slot must
hold `CGameEffectDamage::Copy` (symbol on both builds), and on Linux the `ApplyEffect` slot must hold
`CGameEffectDamage::ApplyEffect`.

The wrapper reads the target's `m_baseStats.m_hitPoints` and the effect's `m_done` before calling the engine, and
calls the Lua side (`IEX_DamageDealt`) only when `m_done` went from 0 to 1 during the call (the
2.7.3 Linux function at 0x1ec050: a call that returns before that applied nothing and is retried). No Lua runs while no
listener is registered.

## Tests

- Host: `tools/damagetest/test_damage.lua` (`cmake -DIEX_BUILD_TESTS=ON`, `ctest`), the Lua context building.
- In game: `bash tools/damagetest/run_linux.sh` (native Linux; `run_wine.sh` for the Windows build under Wine), probe
  `tools/damagetest/probe/dmg_body.lua`, results in `$IEX_DATA/damagetest/<tag>.txt`. Linux 2.7.3, 2026-12-01: the
  slot is hooked at the first damage ("Damage listener: CGameEffectDamage::ApplyEffect slot at +0xcbd4c8 hooked
  (function +0x1ec050)"), `refused` nil; opcode 12 by script: 10 crushing -> hpLost 10, 10 fire -> 10, fire
  resistance 50 -> damage 5 / hpLost 5, resistance 100 -> damage 0 / hpLost 0, no source -> `source` nil,
  `sourceID` -1, mode 3 (10 %) -> damage 10, hpLost 33 (max HP 335); weapon hits (source = the attacker, damage =
  hpLost); opcode 25 poison ticks also arrive (1 per second, type 0x200000). `calls` = `dispatched` at the end.
  Windows build (MinGW) under Wine, 2026-12-02: same results (slot +0x58f5c8, function +0x1ad150).
