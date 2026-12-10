# Cumulative caster level (feature `cumulativeCasterLevel`)

BG2EE / EET 2.7.3, Windows x64 and Linux x64. Source: `src/core/caster_level.cpp` (logic in
`src/core/caster_level_logic.h`). Only the game binaries were read (docs/CLEAN_ROOM.md).

## The engine behaviour

Opcode 191 (casting level bonus) is `CGameEffectCastingLevelBonus::ApplyEffect` (Linux 0x1a7ff0, 58 bytes, no call):

| parameter 2 | effect |
|---|---|
| 0 | `CASTINGLEVELBONUSMAGE` (sprite +0x11f4, `m_derivedStats` +0xd4) **=** parameter 1 as a signed byte |
| 1 | `CASTINGLEVELBONUSCLERIC` (sprite +0x11f6, `m_derivedStats` +0xd6) **=** parameter 1 as a signed byte |
| other | nothing |

It sets the stat, so effects do not stack: two +1 items give +1, and whichever op191 the effect pass applies last
decides the bonus (a -1 curse can wipe out a +3 item). `CDerivedStats::Reload` resets both stats to 0 at the start of
every effect pass. The casting level is then `level + bonus` (8-bit, as before).

## What IEX does

The op191 vtable's ApplyEffect slot gets a wrapper: it keeps the stat's current value, runs the engine function
unchanged (which sets the stat), then stores `old + new` (clamped to the 16-bit stat). So every op191 effect adds its
value: two +1 give +2, +3 and -1 give +2. Because of the reset on each pass the total never builds up over passes. A
single op191 effect behaves exactly as before. Parameter 2 other than 0 / 1 is still ignored.

Install: the switch is read with the first Lua state (Baldur.lua is read by then); the patch waits for the first
opcode 191 effect the engine decodes:

1. That effect (any `CGameEffect::DecodeEffect` call site; the Windows build has no symbol for the class) gives the
   vtable and its ApplyEffect slot (`CGameEffect.vtable.apply`). It cannot be built at Lua start: there is no
   `CInfGame` yet and `DecodeEffect` reads it for every effect (0.4.3 before this fix crashed at startup).
2. On Linux the slot must hold `CGameEffectCastingLevelBonus::ApplyEffect` (symbol); on both builds the function's
   first 0x60 bytes must contain both displacements 0x11f4 and 0x11f6.
3. Probe: the engine function is run on a zeroed sprite-sized buffer for (param1, param2) = (-3, 0), (200, 1),
   (0x105, 0), (7, 2). It must set exactly the stat named, to the signed low byte, and touch nothing else.

If any step fails nothing is patched and IEX.log says why (`Cumulative caster level: not installed: ...`).
Lines otherwise: `Cumulative caster level: waiting for the first opcode 191 effect` at start, then
`Cumulative caster level: on (op191 effects add up)`. Until then the effects of a loaded save are applied once by the
engine's own function; the stats are rebuilt on every effect pass, so the next pass adds up.

## Switch and Lua

- **Off by default** since 0.5.1: stacking op191 changes a game rule, and IEX keeps the game rules unless an option
  is turned on (0.4.3 to 0.5.0 had it on). Baldur.lua `SetPrivateProfileString('IEX','Cumulative Caster Level','1')`
  turns it on (read at start; also on the Engine Fixes tab of the options screen, restart needed). Environment
  `IEX_CUMULATIVE_CASTER_LEVEL=0 / 1` takes precedence.
- `IEX_Features.cumulativeCasterLevel`: `true` when installed or waiting for the first opcode 191 effect.
- `IEX_CasterLevel()` -> `{installed, why}` (`why`: reason when off or not installed).
- Native hook registry: feature point `cumulativeCasterLevel` (`IEX_NativeHook_Points()`).

## Tests

- Unit test (no game): `bash tools/casterlevel/run_unit.sh`. Simulates the engine function as described above and
  checks vanilla vs cumulative (stacking, mage / cleric kept apart, signed bytes, other parameter 2, no build-up over
  passes, nothing else written), the byte-shape check and the probe rules.
- In game (to do on both builds): give a mage two items or spells with op191 +1 (parameter 2 = 0), check the
  wizard casting level (e.g. duration / damage of a level-scaled spell, or the stat in the record screen with a stat
  viewer) is +2 with `IEX_CUMULATIVE_CASTER_LEVEL=1` and +1 with the default (off); IEX.log shows the startup line.
