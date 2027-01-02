# Skills and Abilities: thief skills for classes without them

morpheus562's Skills and Abilities (S&A) gives thief skills to classes the engine keeps away from them. Two of
those changes are engine patches the mod makes through EEex (Windows machine code at labels of its pattern files).
IEX gives the same behaviour natively, on Windows and Linux. Reported by Endarire (Discord, 2026-12-14).

Source: `src/core/sa_skills.cpp` (points), `src/core/multiclass_sites.cpp` (the class-test sites they use),
`src/core/multiclass_tables.cpp` (GetThiefSkillsStart), `lua/IEX_SAFeats.lua`, `lua/IEX_HookRequests.lua`.

## Bard skill points: `saBardSkillPoints` (switch)

S&A #11 / #12 "Assign Skills to Bards" on a 2.7.3 game append `BARD 20 15` (and one row per bard kit) to
THIEFSKL.2DA, drop the fixed CLAB spells and install `M_MOTHI9.lua` +
`EEex_scripts/extra_pattern_dbs/MO_BardSkillPoints.db`, which patch `CScreenCreateChar::ResetLevelUpPanel`.

Engine (ee-decomp `src/ui/CScreenCreateChar4.cpp:819-829`): the level-up's thief skill points come from a switch on
the class. The bard branch

- resets Pick Pockets to SKILLBRD.2DA for the new level (the points the player put there are lost),
- sets Set Traps to 100,
- gives `GetThiefSkillsStart - old bard level x GetThiefSkillsLevelUp`. With `BARD 20 15` that is +5, -10, -25...:
  the pool goes negative from the second level-up.

A thief gets `(new level - old level) x GetThiefSkillsLevelUp` and keeps Pick Pockets.

IEX, when the point is on: the hook of ResetLevelUpPanel notes the creature and its Pick Pockets; the switch's class
test (`site.luSkills`) arms the fix when it takes the bard branch (the bard and its kits, or an IEX class whose first
part is the bard and has no thief / monk / ranger part); GetThiefSkillsStart (one call in ResetLevelUpPanel, in the
block the bard branch ends in, after the SKILLBRD write and before the race / kit percentages: linux 0x34b5fe, win
rva 0x2c0c6d) puts Pick Pockets back and answers `new bard level x GetThiefSkillsLevelUp`. The pool is then the
thief's. Set Traps stays as the engine sets it (as with the mod's EEex patch). The level-up text shows the points.

On: IEX turns it on when `M_MOTHI9.lua` is installed (`IEX_ModFilePoints`). The mod's own file prints that its fix
was not applied (it looks for EEex's assembler): that line is expected under IEX; IEX logs
`[hooks] M_MOTHI9.lua installed -> saBardSkillPoints` and, at level-ups, `[hooks] saBardSkillPoints: bard level N,
Pick Pockets P kept`.

## Thieving button of a bard: `fullThieving` (listener, anyTrue)

Engine (`src/ui/CInfButtonArray5.cpp:538-556`): the Thieving button gives a bard the pick pocket cursor, any other
class the thief's cursor (open locks, disarm traps, pick pockets). EEex asks the global
`EEex_Actionbar_Hook_HasFullThieving(sprite)` there, which mods redefine: S&A's `M_MOTHI1.lua` (every component that
gives a class thief skills) returns true; Aura too.

IEX: the class test of that button (`site.bardNoThief`) asks the point for a bard (no thief part); true gives the
thief's cursor. IEX defines no default for the global (the engine answer stays); once the game's Lua files have run,
IEX binds the point to the mod's function when one is defined (`lua/IEX_SAFeats.lua`).

## Limits

- Both points use multiclass call sites, written at startup when multiclass is on (default). With the environment variable
  `IEX_MULTICLASS=0` they are not installed (logged).
- Sorcerer combinations (#500) under IEX are IEX multiclasses: a Sorcerer/Thief takes the thief branch (its thief
  part's levels), nothing more is needed.
- Not needed by S&A under IEX: the other class skill components use no engine patch. Rangers (`RANGER 15 5`,
  `CLERIC_RANGER 15 5`) get START + LEVEL points per level-up from the engine's own ranger branch, monks use the
  monk branch, barbarians / wizard slayers / inquisitors get CLAB spells; all of them add `M_MOTHI1.lua` (the
  Thieving button above) and action bar listeners (EEex_Actionbar_*), which IEX already provides.

## Tests

`tools/safeats/probe/sk_body.lua`, run by `tools/safeats/run_saskills_linux.sh` (native, own Xvfb display) and
`tools/safeats/run_saskills_wine.sh` (Windows build under Wine) on a copy with IEX #0 #4 #6 and S&A #12 #500 installed
by their WeiDU installers. `SK_MODE=on` (as installed), `off` (M_MOTHI9.lua and M_MOTHI1.lua moved away: the engine's
own behaviour), `reload` (loads the quick save of the `on` run: run it right after `on`, `on` / `off` empty the save
folder). Cases: pure bard L1->L2, L2->L3, L3->L5 (one level-up panel), Blade L1->L2, L2->L3, single thief and IEX
Sorcerer/Thief (controls), the bard's Thieving button cursor.

2026-12-15 (S&A 65dc141, BG2EE 2.7.3), with the point on: 15 points per bard level (30 for L3->L5), Pick Pockets
kept, the level-up text shows the points, thief cursor 0x24; off: 5, -10, -25 and Pick Pockets reset to SKILLBRD (the
engine bug), bard cursor 0x28; thieves 25 per level either way. Linux on / off / reload and Wine on / reload pass; the
Wine off run was not obtained (a crash at world entry under Wine, also with the 0.6.8 release DLL).
