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
| Cleave tag (`SAF_TagMelee`) | `SAF-CleaveMeleeDamage` | point `meleeWeaponDamage` | 0x3b92ac (Swing melee Damage call) | 0x44efcb |
| Cleave kill check (`SAF_Before/AfterMeleeDamage`) | `SAF-CleaveDamageStart` / `SAF-CleaveDamageEnd` | points `damageApplyBefore` / `damageApplyAfter` (guard: effect marker) | ApplyEffect vtable slot | same |
| Cleave strike (`SAF_CleaveStrike`) | none (JIT under EEex) | `IEX_Sprite_WeaponStrike(attacker, target, item, ability)` | Hit 0x39e090, GetDirection 0x354240, Damage 0x390230 | 0x431800, 0x467190, 0x433290 |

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

Not tested: Epic character *creation* (the `IEX_CreateChar_CompleteHLA` path), a real Windows PC,
EET. Under Wine the probe waits for "feat system loaded" before loading the save: loading a save in the same frame
as the main menu (faster than a person can click) makes the game-initialized event come in the world, and the
feat system's start-up there reads the store screen with no store open (crash in `GetStoreName`).

## Cleave / Great Cleave (2026-12-12)

Needs `tools/morpheus/0008-sa-cleave-iex.patch` on S&A main (a10b92a): `SAF_Catalog.lua` asks only the three
observer labels when `IEX_Sprite_WeaponStrike` exists, `SAF_CombatFeats.lua` uses it as `SAF_CleaveStrike`. The
mod's asm guard on its effect marker (`m_effectAmount5` = 'SAF1' / 'SAF2') is the router binding's `when`. IEX also
gives `EEex.IsImmuneToWeapon` (Swing's weapon immunity check) and sends `CMessageAddEffect` built by Lua
(`IEX_MessageAddEffect`). Swing's melee Damage call is recognised by its return address (passed down by the stick
hooks, which chain on the same call sites).

`SF_MODE=cleave`: a fighter with a sword (THAC0 +20, damage +60) among 8 orcs: Linux 14 / 14, Wine 14 / 14
(2026-12-12, with boot 2/2, combat 8/8, levelup 10/10 on both). Known limit, mod side: the pending strike is dropped
after 15 ticks and the engine re-evaluates the attacker's effects about every 16 ticks, so a Great Cleave chain can
stop early in a real fight; the probe forces the re-evaluation to test the chain itself.

## Enemy Power Attack / Rapid Shot: `EEex.CanAttackWithLeftHand`, `EEex.GetWeaponHitChance` (2026-12-12)

S&A's enemy stance choice (`SAF_EnemyModes.lua`, run when an enemy's effect lists are resolved) asks two EEex
functions that IEX did not have (Lua error `MOF_EnemyModes.lua:161: attempt to call field 'CanAttackWithLeftHand'`
as soon as an S&A enemy with Power Attack fought). Both are now native (src/core/sa_feats.cpp, engine evidence in its
header; aliases in lua/IEX_SAFeats.lua):

- `IEX_Sprite_CanAttackWithLeftHand(sprite)` / `EEex.CanAttackWithLeftHand(sprite)`: true when the creature makes an
  off-hand attack with its current gear, as `CGameSprite::Swing` decides it: a weapon (not a shield) in slot 9 that
  `DisableOffhand` allows (no two-handed / bow-like / ranged selected weapon), the selected weapon is not a "no
  off-hand" weapon in the magic slot, and the attacks per round give an off-hand attack (2..5: the last one;
  2.5..4.5: the last whole one, not at 2.5 with an item in the magic slot; 1 and 1.5: none).
- `IEX_Sprite_WeaponHitChance(attacker, target, item, abilityIndex, left)` / `EEex.GetWeaponHitChance(...)`: the
  share of the d20 faces with which `CGameSprite::Hit` hits, x 5 (5..95; 100 for an auto-hit ability, a helpless
  target or a target in someone else's time stop), with no roll and none of Hit's side effects. Every term of Hit
  is reproduced in C++ (THAC0 - AC, luck clamp, AC modifier by damage type, HITBONUS, attack of opportunity, berserk,
  THAC0BONUSRIGHT / LEFT, invisibility both ways with the backstabber's DEXMOD rule, missile range, hated race,
  selective bonuses / protections, critical hit / miss ranges), calling the engine's own functions (GetAbility,
  GetCriticalValue, CSelectiveBonusList::GetBonus, GetAIType, GetCanSeeInvisible, GetPersonalSpace) and reading its
  constants. Deviations: the hand bonuses are those the engine computed for the equipped weapons (as Hit itself
  does); IEX's own Hit points (hitRoll, toHitTotal, critThreshold, pointBlankDefender, rangedMeleePenalty, the dice
  stats) and the fixpack's moBackstabDex / moWeaponHand are not applied: it is the stock engine's chance.

`IEX_Sprite_WeaponStrike` takes an optional 5th argument `left` (off-hand Hit and Damage).

`SF_MODE=hitchance` (tools/safeats/probe/sf_body.lua): Player1 with 5 attacks per round fights a still orc; on each
swing the `hitRoll` point forces the next untested face of that hand, the chance is asked inside that Hit and
`attackResult` gives the engine's verdict. Cases: one sword, two swords (right and left hand), natural rolls, orc
AC -8, THAC0 +5: the faces that hit are exactly the top chance / 5 faces. Off hand: false with one sword, a shield,
a two-handed sword (sword in slot 9), true with two swords. Then `SAF_EnemyModes.update` on an orc with Power Attack:
no Lua error, and the mod asked `EEex.CanAttackWithLeftHand`. The combat / cleave / hitchance modes also fail on any
"Enemy feat modes:" error print.

