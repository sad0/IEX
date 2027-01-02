# Critical hit immunity and bypass

Requested by Endarire. Two extended stats, set with opcode 401 like any X-STATS.2DA stat:

| STATS.IDS name | Set on | Not 0 means |
|---|---|---|
| `IEX_CRITICAL_HIT_IMMUNITY` | the target | its criticals are stopped, as by a helmet: the hit lands with normal damage |
| `IEX_CRITICAL_HIT_BYPASS` | the attacker | its critical rolls stay criticals, whatever the target's helmet or immunity |

The IEX installer (`weidu/IEX/IEX.tp2`, `IEX_INSTALL_EEEX_DATA`) gives each name a free STATS.IDS id from 1100
(203 to 255 are left to mods that cannot use higher ids) and adds its X-STATS.2DA row (min 0, max 1, default 0). A mod sets them with opcode 401:
special = `IDS_OF_SYMBOL (~stats~ ~IEX_CRITICAL_HIT_IMMUNITY~)`, param2 = 1 (set), param1 = 1. Timing and duration as
usual (equipped item, timed spell...).

## Engine side

`src/core/native_stick.cpp`, in the `CGameSprite::Hit` call-site hook that already carries the per-attack context
(`HitCtx`): after the engine's own Hit returns, the critical flag (`int& critical`) is corrected by the rule in
`src/core/crit_rules.h`:

- only a roll that reached the critical threshold (`critBranch`, the same test as the `critBlocked` point) and hit
  is concerned;
- the attacker's bypass wins: the flag becomes 1 (a helmet-stopped critical is restored);
- otherwise the target's immunity makes it 0 (a normal hit);
- then the `critBlocked` switch, when on, marks a stopped critical with 2 as before.

Needs the `hitRoll` and `critThreshold` sites (`IEX_Features.critStats`); stats are read only when at least one of the
two names is defined. No Lua runs per attack.

## Tests

- Host: `tools/crittest/crit_rules_test.cpp` (`cmake -DIEX_BUILD_TESTS=ON`, `ctest`).
- In game: `tools/damagetest` (crit phases; Linux 2.7.3, 2026-12-01). Player1 with +20 critical (every roll a
  critical), 15 melee hits per phase, landed criticals counted with opcode 341: no stat 15/15; IMMUNITY on the target
  0/15; IMMUNITY + BYPASS 15/15; helmet 0/15; helmet + BYPASS 15/15. Still to check: whether the engine's own
  "critical hit" feedback line shows for a critical the immunity stopped. Windows build (MinGW) under Wine,
  2026-12-02: same counts (15 / 0 / 15 / 0 / 15).
