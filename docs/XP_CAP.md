# Remove XP Cap (feature `removeXPCap`)

Option, **off by default** (it changes a game rule). Requested by John after Crack Baby's question on uncapped
multiclasses (Discord, 2026-12-10).

## What it does

On: no class has an experience cap, single classes, the game's multiclasses and the IEX multiclasses alike. The
result is the same as Tweaks Anthology's "Remove XP cap" component (every XPCAP.2DA row and the campaign's
`START_XP_CAP` / `START_MP_XP_CAP` set to -1), done at run time: no table is written.

- `CRuleTables::GetXPCap` (Linux 0x2a0910, Windows 0x249e40) answers
  0xFFFFFFFF (the engine's value for -1) for every class. Its entry jumps to IEX (`HookFunctionEntry`, prologue
  checked on both builds). The multiclass hook (`multiclass_rules.cpp` `HookGetXPCap`) passes that answer on.
- `CGameSprite::EXPERIENCE_CAP` and `EXPERIENCE_CAP_BG2`, the campaign caps `CInfGame::SetStartArea2DA` reads from
  the start table, are set to 0xFFFFFFFF after every call of SetStartArea2DA (8 call sites
  on Linux, 9 on Windows) and once at install. A saved game's XP is then not cut back when it loads, and imported characters keep theirs.

Off: nothing is hooked; XPCAP.2DA and the campaign caps apply (8,000,000 with Throne of Bhaal, IEX multiclasses
included since 0.6.3).

Levels still come from XPLEVEL.2DA. The game's table stops at level 40 / 41: past it XP builds up with no new
level. For more levels (level 50), install a mod that extends XPLEVEL and the level tables (Tweaks Anthology
"Remove XP cap"). With Tweaks' component installed the option changes nothing more: both mean "no cap".

## Settings

- Baldur.lua: `SetPrivateProfileString('IEX','Remove XP Cap','1')`, read when the game starts. Options screen,
  Engine Fixes tab: "Remove XP Cap".
- Environment (takes precedence): `IEX_REMOVE_XP_CAP=1` / `0`.
- Lua: `IEX_Features.removeXPCap`, `IEX_XPCap()` -> `{installed, sites, why}`. Native hook registry: feature point
  `removeXPCap`. IEX.log: `Remove XP Cap: on / off / not installed: <why>`.

## Engine description

- Linux: symbols `CGameSprite::EXPERIENCE_CAP` (0xd0b48c) and `EXPERIENCE_CAP_BG2` (0xd0b488) were already there;
  `callsite` records of `CInfGame::SetStartArea2DA` added (`engine/hook_targets.txt`).
- Windows (no symbol): 0x65b554 (second `sscanf` target of SetStartArea2DA, 0x28d2cf) and 0x65b558 (second
  `cmovne` store, 0x28d36a); call sites from a byte scan of `.text`.

## Tests

- Host: `xp_cap_rules` (ctest): the setting, and the multiclass cap with -1 rows / a "no cap" engine answer.
- In game (Linux BG2EE 2.7.3, private copy, own Xvfb, no sound): `tools/multiclass/run_xpcap_linux.sh` with
  `XC_ONLY="I3 V3 S1" XC_XP=20000000`: off, Fighter/Sorcerer/Thief (IEX), Fighter/Mage/Thief and Fighter stop at
  8,000,000; with `IEX_REMOVE_XP_CAP=1 XC_CAP=20000000` all three keep 20,000,000, each class at its XPLEVEL level
  (F34/S27/T39, F34/M27/T39, F41).
- Not tested: the load of a save with more than 8,000,000 XP, Windows in game, EET.
