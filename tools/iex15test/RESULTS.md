# IEX #15: EEex 1.3.1 observed vs IEX (2026-12-31)

Issue: sad0/IEX#15 (Endarire: what EEex 1.3.1 does that IEX 0.6.13 does not). Branch `claude/project-thread-ercifl`,
worktree `~/dev/IEX-wt-iex15`, base origin/main 62f0d4a (IEX 0.6.13).

Clean room (docs/CLEAN_ROOM.md): no EEex source or Endarire addon opened. EEex was only run (black box): the probe
calls public API names and logs return values. Engine facts come from the game binaries and our own decomp.

## How it was run

- `probe.lua`: one probe for both sides, sections a..g + phase 2; `gen_spl.py` writes `I15LVL.SPL` (four level headers:
  level 1 / 5 / 10 / 15 set STR to 6 / 9 / 12 / 15, so the STR after a cast tells the level the engine used).
- `prep.sh eeex|linux|wine`: private copies under `IEX-data/linux-games/iex15-*` (sources never written):
  EEex = `testgame/difftest-release031-eeex` (EEex 1.3.1, Windows build), IEX = `bg2ee-linux-2.7.3` and `bg2ee-2.7.3`
  with IEX component 0 installed by WeiDU from this worktree's builds.
- `run.sh`: headless gamescope (never on the desktop), sound off (OpenAL null, Wine audio drivers off, muted null sink
  + guard on the run's own streams), detached with `systemd-run --user`, dated `progress.txt`, 3-minute watchdog.
  Save "Chapter 1 Start" (AR0602), 8 orcs spawned in a ring around Player1 (two land behind walls).
- Outputs kept in `out/` (raw probe lines): EEex `eeex2` (searches, STO, 2DA), `eeex11` (ApplyEffect fields, spell
  states, timers), `eeex12` (caster level), `eeex9` (cast timer pairs), `eeex10` (phase 2); IEX `linux2` (native) and
  `wine3` (Windows build under Wine), full probe.
- `check_timers.py out/*.txt`: timer formulas, EEex 163 checks / IEX 461 checks, 0 off.
- Host test `test_iex15.lua` (ctest `iex15_eeex_parity`).

## Results per point

| # | Point | EEex 1.3.1 answers | IEX after this branch |
|---|---|---|---|
| a | Sprite search, LOS arg | LOS checked for nil / true / false / 1; only `0` turns it off | same, except `false` = off (kept on purpose: EEex's docs say false = off) |
| a | Sprite search, self | the searching sprite is left out | same |
| a | Area search | LOS on by default (same values as above); the point's own sprite is in the result | same (default visible terrain table) |
| a | Terrain table as a Lua array of 16 codes | **game hangs** (first call, no crash dump) | honoured: all 5 = nothing blocks, all 0xFF = everything blocks, default bytes = same as no table |
| f | Area ForAll / CountAll order | (area, x, y, type, range, func, LOS, nonSprites, terrain); counts = GetAll | same; IEX Linux = Wine = EEex counts |
| c | `EEex_Resource_Demand("RIBALD","STO")` | m_nStoreType 0, m_strName 0x820c, m_nStoreFlags 0x607, m_nLore 100 (= file 0x08 / 0x0C / 0x10 / 0x3C); `m_nItemsCount` and the other IEX names are nil in EEex | same values; IEX also names the other fields (m_nItemsCount 139 = file 0x38 items for sale) |
| d | Get2DARowColumns(ByLabel)Iterator(arr, X, cols...) | every row from row 0; X = position of the row label among the returned values (nil none, 1 first, 2 after the 1st column), 0 = loop ends at once; true / false = Lua error | same; true = 1, false = none (no error) |
| d | Get2DARowValuesIterator(arr, X) / Get2DARowTableIterator(arr, X) | every row, all its values (table for RowTable); X truthy (0 too) = row label first | same |
| e | ApplyEffect m_res2 / m_res3 / m_scriptName / m_effectAmount3..5 / m_casterLevel / m_minLevel / m_maxLevel / m_sourceFlags | all land in the effect | same (identical line) |
| e | op326 + m_casterLevel 10 / 15 / 5 / none | header level 10 / 15 / 5 / 1 (STR 12 / 15 / 9 / 6) | same |
| e | op146 p2=1 + m_casterLevel 10, or effectAmount 10 | ignored: the caster's own level (STR 9) | same |
| e | op146 p2=2 + m_casterLevel 10 | level 1 header (STR 6) | same |
| b | GetCastTimerPercentage | (counter + 1) / 100, 0 when -1 (20 -> 0.21, 92 -> 0.93) | same (was counter / 100 in the patch) |
| b | GetModalTimer / Percentage | ~100-update cycle; % = (99 - timer) / 99 | added, same formula |
| b | GetContingencyTimer / Percentage | 100 .. 0 cycle on any creature, pending contingency or not; % = (100 - timer) / 100 | added: CGameSprite::m_contingencyCountdown (decomp: CContingencyList::Process resets it to 100) |
| g | Spell states >= 256 | only `EEex_Sprite_GetSpellState` exists (no Set / Has); op328 param2 10 / 255 / 256 / 300 / 511 / 1000 through ApplyEffect: every state read false, 10 too (so the op328 test itself is inconclusive) | same answers (report only, no code) |

Not matched on purpose: `false` as LOS argument (see a). Lenient where EEex raises an error: boolean label index.

## Phase 2 (report only)

Mods on this disk calling these names (grep of `/mnt/e/Enhanced Edition`, EET / modded test installs; EEex's own
files and IEX's name list excluded): **none** for CastUT, Menu_Eval, Menu_GetTextWidthHeight, Actionbar_GetSpellButtonData*,
AIBase_Get/SetStoredScriptingTarget, AddToLuaRegistry, Variable_*, Key pressed stack, the Utility_* helpers IEX lacks.
Battle Sense is not on this disk. EEex_RunWithStack, EEex_Key_Hook, EEex_Utility_GetMicroseconds and
EEex_Actionbar_GetOp214ButtonDataItr are used by mods but IEX already has them.

EEex 1.3.1 answers (out/eeex10.txt): all exist as functions except `EEex_Menu_GetTextWidth` and any `EEex_Store_*`
(no shop item getters in 1.3.1). `Key_GetPressedStack()` = {1073741895} (the probe's ScrollLock), `Key_GetPressedCount()`
= 1, `Key_GetName(97)` = "A", `Utility_Split("a,b,c", ",")` = {a,b,c}, `Menu_Eval("return 1+1")` = nothing,
`Menu_GetTextWidthHeight(font, text)` wants a 4th boolean / number argument, `Variable_GetInt(name)` wants another
first argument (a variable list), `AIBase_SetStoredScriptingTarget(sprite, key, object)` then `Get...(sprite, key)` =
the object (nil before), `AddToLuaRegistry({})` = an integer reference, `Actionbar_GetSpellButtonData(sprite)` errors
without a spell ability argument. Other Key globals: EnterCaptureMode, ExitCaptureMode, IsDownMap (table).

## Engine data

`CGameObject::DEFAULT_VISIBLE_TERRAIN_TABLE` (Linux BG2EE 2.7.3, rva 0xac4c00):
`ff 05 05 05 05 05 05 05 05 05 ff 05 05 ff 05 05`. The same 16 bytes are twice in the Windows 2.7.3 Baldur.exe
`.rdata` (rva 0x590a00 and 0x599730); IEX keeps the bytes for Windows (no symbol there).

## Tests

- Host: ctest 34/34 (Linux build, `-DIEX_BUILD_TESTS=ON`), new `iex15_eeex_parity` 39 checks.
- Builds: Linux `build-linux/libiex.so`, Windows clang-cl + xwin `build-win/IEX.dll` + `IEXLauncher.exe`.
- In game: IEX Linux native full probe DONE; IEX Windows build under Wine full probe DONE, output identical to Linux
  (ids / positions / timer values aside). One earlier Wine run (wine1) lost the game at the cast-timer steps without a
  dump; not reproduced in two more runs (wine2 timers only, wine3 full). Another session's games shared the same Wine
  prefix at the time.
- Not verified (first pass): a real Windows PC; EET; mods calling these functions in real play.

### Checks before the merge (2026-12-31, second pass)

- Wine stop: 6 more full Wine probes on a private Wine prefix (`IEX_WINEPREFIX=IEX-data/wine/iex15-private`, used by
  no other session): 6/6 DONE, 0 stop, output identical to wine3 (ids, game time and the deliberately wrong-order
  `ForAllStr(area,x,y,str,func,range)` call aside: that one errors or not depending on what sits at range 0, as it
  errors under EEex). A fresh prefix needs OpenAL32.dll (copied from the shared prefix), else Baldur.exe does not
  start. wine1's stop stays unexplained and never came back (0 / 8 runs since).
- EET 2.7.3 (dev) copy (EET + SadoEE 26 components + BGBot + EET273FIX + EET_end), EEex 1.3.1 replaced by IEX
  (`eet_swap.sh`: 31 components reinstalled, 0 refused; EET_end's own inner WeiDU call printed "Unable to find
  DIALOG.TLK" and went on, not IEX). Full probe on the BG2 save: Linux native DONE, Wine DONE. Search rules checked
  on both (20 searches each): self left out of Sprite searches and kept in Area searches, nil / true / 1 = line of
  sight, false / 0 = none, terrain tables as on BG2EE; STO and 2DA lines identical to BG2EE; ApplyEffect fields and
  op326 caster levels as on BG2EE. The world differs from BG2EE (a second Imoen object; the orc ring did not spawn on
  the Linux run), so those lines are not compared one by one.
- Real play with mods (`I15_PROBE=play.lua`: waves of orcs / gnolls / kobolds against the party for 170 ticks, about
  3 min, the changed functions wrapped and counted, errors recorded):
  - cdtweaks 37 components (Luke's NWN-style feats) + Tweaks Anthology Lua + Shadow Adept + Artisan's Kitpack
    (+ Bardic Wonders on the Windows copy), IEX reinstalled first: Linux 12,815 `ApplyEffect`, 5 `Sprite_GetAll`,
    46 `Resource_Demand`; Wine 28,982 / 5 / 61. 0 errors, no Lua error in IEX.log or the game output.
  - EET copy (SadoEE + BGBot): Linux 331 `Sprite_GetAll` (+331 String), 85 `Area_GetAll` (+85 String), 196
    `Resource_Demand`; Wine 336 / 85 / 226. 0 errors.
- Not verified: a real Windows PC; OlvynSpells and NWN in BG2 (not on this disk, nothing downloaded); Infinity UI++
  in play (its installed copies on disk run real EEex, not IEX); Skills & Abilities (only its source is on disk, no
  installed copy found); the timer functions and the Area
  ForAll / CountAll from a real mod (none of the mods on disk calls them in play; BGBot's caller needs the bot).
