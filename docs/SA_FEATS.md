# Skills and Abilities #600 (3.5 Edition Feat System) under IEX

morpheus562's Skills and Abilities, component 600 (gitlab main `b50d88b`). The feat system is written for EEex: its
Lua modules (`EEex_scripts/MOF_*.lua`, started by `override/MOFBOOT.lua`) ask for engine patches with
`EEex_TryLabel` + `EEex_Hook*`. IEX answers those requests on native hook points, on Windows and Linux. Clean-room
work: decomp and engine binaries only, no EEex code (docs/CLEAN_ROOM.md).

## Install

1. IEX (component 0, and 6 for the EEex alias) first.
2. Apply `tools/morpheus/0006-sa-feats-iex.patch` to the S&A folder (`git apply` from the folder that holds
   `skills-and-abilities/`), then install component 600 as usual.

The patch changes two things, and nothing when EEex is installed:

- `skills-and-abilities.tp2`: the two EEex `REQUIRE_PREDICATE`s of #600 also accept IEX with its EEex alias.
- `runtime/SAF_EpicBridge.lua`: when `IEX_CreateChar_CompleteHLA` exists, the Epic creation step calls it instead of
  building a JIT stub.

## What IEX provides

| Mod request | Label | IEX | Windows site | Linux site |
|---|---|---|---|---|
| Point Blank Shot, defender (Hit) | `SAF-PointBlank-Hit` | point `pointBlankDefender` | 0x39e4d7 (GetAbility call) | 0x431b73 |
| Point Blank Shot, defender (Damage) | `SAF-PointBlank-Damage` | point `pointBlankDefender` | 0x3906d6 | 0x4337d3 |
| Point Blank Shot, archer (`EEex_Sprite_Hook_ShouldIgnoreMeleeingWithRangedPenalty`) | none (global) | point `rangedMeleePenalty` | 0x39ea10 (`movsx` of the -8) | 0x432c78 |
| Empower Spell (`SAF_EmpowerRoll`) | `SAF-EmpowerRoll` | point `effectDice` + bridge `Skills and Abilities Empower` | (existing effectDice sites) | same |
| Hamstring (`SAF_ApplyHamstring`) | `SAF-BackstabMultiplier` | point `backstabMultiplied` | 0x390e12 (max call) | 0x434841 |
| Lingering Song (`SAF_ExtendSongTicks`) | `SAF-SongEffectCheck` | point `tickEffectAdd` | 0x1a6e16, 0x387406 (CheckAdd callers) | 0x1efd95, 0x42abbd |
| Epic creation (`SAF_EpicBridge`) | `SAF-CScreenCreateChar::CompleteCharacterHighLevelAbilities` | `IEX_CreateChar_CompleteHLA(screen, sprite)` | 0x2b3330 | 0x338c60 |

- The labels are in `IEX_LoaderLabels` (lua/IEX_HookRequests.lua): on Windows the mod's pattern is checked at the
  address, on Linux the label is a key that the router knows. The bindings are in `IEX_AsmLabelSites`
  (lua/IEX_AsmSites.lua, from tools/compat/asm_sites.py).
- `pointBlankDefender`: when the attack's ability type is 2 (ranged) or 4 (launcher) and a listener says true for the
  defender, the engine sees a melee ability there (the attack-of-opportunity / melee checks in Hit and Damage).
- `rangedMeleePenalty`: lua/IEX_SAFeats.lua calls the global
  `EEex_Sprite_Hook_ShouldIgnoreMeleeingWithRangedPenalty(sprite, nil, nil)`; true sets the penalty to 0. Default:
  false (engine penalty kept). Item and ability are nil: the engine does not hold them at that place.
- Empower: the mod's callback runs once per opcode 12 roll whose source resource starts with `SAFP`; the roll stays
  and the mod changes the effect amount itself. `IEX_EffectDice_Effect()` gives the effect during an effectDice call.
- `EEex_DoFile(name)` (new, native): runs `EEex_scripts/<name>.lua` from the game folder (case-insensitive), else
  `Infinity_DoFile(name)`. The feat system loads its modules with it.
- Engine fields the feat pickers read (both .iexd): `CScreenCharacter.m_bIsLevelingUp` (+0x820, set by
  OnLevelUpButtonClick, cleared when the character screen comes back), and on `CScreenCreateChar`
  `m_nNumLevelUpAbilities` (+0x9dc), `m_nCurrentAbilityLevelChoice` (+0x9e0), `m_bFinishedAbilitySelection`
  (+0x9e4), `m_lstLevelUpAbilitiesList` (+0x9e8, `CGameAbilityList`, method `virtual_Destruct`), and
  `m_nSelectedAbilityInd` (+0xa08). Same offsets on Windows and Linux.

## Not native (the feat turns itself off)

- **Cleave / Great Cleave**: 5 labels (`SAF-Cleave*`) plus an `EEex_JITNearAsLuaFunction` strike. IEX gives no
  label, so `EEex_TryLabel` returns nil and the mod disables the feat. A native version needs a "target died, strike
  the next enemy" point.
- `EEex_RunWithStack` is missing (logged in IEX/missing_api.txt); MOF_Engine.lua falls back to its own path.
- `rangedMeleePenalty` passes nil item / ability, and the default hook has no class or item exemptions.

## Tests (2026-12-09)

`tools/safeats`: the probe `probe/sf_body.lua` runs in the game on our own Xvfb display, audio off
(tools/linux/env.sh: null sink `iex_mute`, Wine audio drivers disabled). `run_installed.sh` = native Linux on a modded
copy; `run_wine.sh` = the Windows build under Wine on a Windows copy that gets the same game data.

```bash
SF_MODE=combat bash tools/safeats/run_installed.sh "$IEX_GAMES/saf1" combat
SF_MODE=levelup bash tools/safeats/run_wine.sh "$IEX_GAMES/saf1" w-levelup
```

| Mode | What it checks | Linux | Wine |
|---|---|---|---|
| boot | "feat system loaded", all modules, labels, no Lua error | pass | pass |
| combat | Point Blank defender + archer, Hamstring (invisible orc backstab, x4), Lingering Song, Empower (SAFP call once, control not, roll = 2d6 total) | 8 / 8 | 8 / 8 |
| levelup | fighter +250k XP: chooser opens, pick, cancel (nothing saved), then pick, accept (feat saved) | 10 / 10 | 10 / 10 |
| epic | +3M XP: same, with an Epic ability through the native HLA picker (Whirlwind Attack) | 14 / 14 | 14 / 14 |

Not tested: Epic character *creation* (the `IEX_CreateChar_CompleteHLA` path), Cleave (off), a real Windows PC,
EET. Under Wine the probe waits for "feat system loaded" before loading the save: loading a save in the same frame
as the main menu (faster than a person can click) makes the game-initialized event come in the world, and the
feat system's start-up there reads the store screen with no store open (crash in `GetStoreName`).
