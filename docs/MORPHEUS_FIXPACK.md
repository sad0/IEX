# morpheus-tweaks #11 (Engine-Level Fixpack) and #12 (Time Stop Timers) under IEX

Skills and Abilities #600 (3.5 Edition feats): see docs/SA_FEATS.md.

Inventory of the engine patches of morpheus562's morpheus-tweaks components 11 and 12, and what IEX does or would need
for each. Sources: the mod's own files only (`engine-fixpack/*.lua`, `*.db`, `components/engine_fixpack.tpa`,
`components/time_stop.tpa`), the engine symbols of ee-decomp-private, docs/CLEAN_ROOM.md. Game: BG2EE 2.7.3.

## How the mod patches the engine

- The installer reads the `Pattern=` lines of each `.db` and checks that every pattern is found exactly once in
  `Baldur.exe` (or `BaldurII.exe`, `icewind.exe`, `SiegeOfDragonspear.exe`). No exe, no install: the components only
  install on **Windows** (`@3050` / `@3051`). One unfamiliar optional pattern only drops its own fix.
- It copies each `.db` to `EEex_scripts/extra_pattern_dbs/` (EEex resolves the labels at startup) and the matching
  `M_MO*.lua` to `override`. Each Lua file gets its address with `EEex_TryLabel` (nil: the fix stays off), checks the
  bytes around it again, then patches.
- Both components need `REQUIRE_COMPONENT ~EEex.tp2~ 1`. Under IEX the test copies use
  `REQUIRE_PREDICATE (MOD_IS_INSTALLED ~EEex.tp2~ (ID_OF_LABEL ~EEex.tp2~ ~B3-EEex-Main~))` instead (IEX's EEex alias,
  the line component 7 already uses). **Mod side:** the same one-line change in #9-#12 would let them install.

All 36 patterns of the 2.7.3 `.db` files are unique in `Baldur.exe` 2.7.3 (checked by
`IEX-data/morpheus-compat/inv.py`).

## Classes

- **A, byte patch.** The mod only reads and writes bytes (`EEex_ReadU8`, `EEex_WriteU8`, code protection). IEX gives
  the label (`IEX_LoaderLabels`, `patch = true`, pattern checked at startup) as a real address on **win64**; the mod's
  own code then patches the engine exactly as under EEex. **linux64:** no address (the bytes are Windows code); the mod
  skips the fix. A Linux port needs the same change written natively against the Linux function.
- **B, hook at a call or branch.** `EEex_Hook{Before,After}Call*`, `HookBeforeRestore*`, `HookConditionalJump*`,
  `HookBeforeConditionalJump`: a Lua callback at one instruction, often reading registers. Needs one native hook point
  per site (`docs/NATIVE_HOOK_POINTS.md`), on both platforms, with the Lua callback adapted to typed arguments.
  About 2-4 h each.
- **C, JIT or many sites.** `EEex_JITAt`, `EEex_JITNear`, `JITNearAsLuaFunction`, `EEex_WritePtr` over several
  functions: the mod's asm is the behaviour. Needs the behaviour rewritten in C++. 1-3 days each.

## Sites

Windows rva = label address - 0x140000000 (2.7.3). Engine function: the mod's `.db` comment where it gives one.

| Component | Lua | Label | Win rva | Engine function | Kind | What it does | Class | IEX |
|---|---|---|---|---|---|---|---|---|
| MO_BackstabDex | M_MOBSDX | MO-BackstabDexThreshold | 0x39E76E | CGameSprite::Hit (Linux 0x431800) | 12 bytes | invisible backstabbers no longer ignore a negative DEX AC entry | A | **win64 done**; linux64 switch `moBackstabDex` (0x431ecb) |
| MO_NpcItem | M_MONPIT | MO-NonPartyItemSearch | 0x168916 | CGameAIBase::CreateItem (non-party slot search) | 2 bytes | scripted item creation on NPCs skips the magical-weapon slot | A | **win64 done**; linux64 switch `moNpcItemSlot` (0x54b9a0) |
| MO_TriggerScope | M_MOTRIG | MO-TriggerOverrideScope | 0x116619 | CAICondition::Hold (Linux 0x56c390) | 8 bytes | a TriggerOverride with a missing actor consumes only its own condition | A | **win64 done**; linux64 switch `moTriggerScope` (code-site hook 0x56c41d) |
| (always) | M_MOREFL | none | | CBounceList add-effect source | global projectile mutator | reflected spells keep the returning projectile's target | - | works (mutator registered, IEX projectile mutators) |
| MO_SightRange (always) | M_MOBLND | MO-SightOnStatChange, MO-NotifyOnDeath | 0x34EF41, 0x1AEA03 | CheckStatsChange, CGameEffectDeath::ApplyEffect | JITNearAsLuaFunction + EEex label SetVisualRange | blind melee creatures see foes at their footprint edge; blind-death softlock | C | death guards **done** `moBlindDeath` (Linux: CheckStatsChange 0x479656, ApplyEffect 0x1f00b0); footprint sight skipped by the mod (`EEex_Architecture` is nil under IEX) |
| MO_Fog | M_MOFOG | MO-FogSelector | 0x25C4BF | CFog::Initialize (Linux 0x2caafe) | HookAfterCallWithLabels + GenLuaCall | fog row of the bridge cutscene area from an area variable (installed only with SoD's bd1000) | B | **done** `moCoastFog` |
| MO_Summon | M_MOSUM | MO-SummonNormalCount | 0x1C86CA | CGameEffectSummon::ApplyEffect, NORMAL limit (Linux 0x1ddc0b) | HookAfterCallWithLabels | devas, planetars and the Wish genies are not refused by the NORMAL limit | B | **done** `moSummonPools` |
| MO_SimDrain | M_MOSIML | MO-SimulacrumAverage | 0x1AA9F5 | CGameEffectCopySelf::ApplyEffect, GetAverageLevel call | HookBeforeCallWithLabels | dual-classed casters: Simulacrum level from both classes | B | **covered** by IEX engine fix 9 `simulacrumLevelDrain` |
| MO_Scribe | M_MOSCRB | MO-ScribeSchoolCheck | 0x1B7C31 | CGameEffectLearnSpell::ApplyEffect, school compare (Linux 0x1cf07a) | HookBeforeRestoreWithLabels | no scroll school modifier for a wizard without a school or a generalist | B | **done** `moScribeSchool` |
| MO_SimBook | M_MOSIMB | MO-SimulacrumBookOwner | 0x2E9402 | wizard spellbook portrait lookup | HookBeforeConditionalJump | the spellbook follows a Simulacrum only when it is selected | B | **win64 done** `moSimulacrumBook` (Linux: the lookup is inlined in 17 places, not done) |
| MO_SeqRange | M_MOSQRG | MO-SeqFirstFireCall, MO-SeqRangeAccepted | 0x14E81A, 0x16AE7C | creature sequencer FireSpell, range compare | HookConditionalJumpOnFailWithLabels | sequencers reach a creature from the same range as a direct cast | B | **done** `moSeqRange` (code-site hook, Linux 0x559ef8) |
| MO_SShield | M_MOSSHD | MO-ShieldDelivery, MO-ShieldImmunity | 0x22F17A, 0x1CCC49 | projectile delivery, secondary-type immunity (op 226) | hooks + GenLuaCall | Spell Shield's charge is spent once per projectile | B | **done** `moShieldDelivery` + `moShieldCheck` (Linux: DeliverEffects 0x277e00, CheckAdd 0x1eea6d) |
| MO_BoltPath | M_MOBOLT | MO-BoltArrival, MO-BoltRayDirection | 0x228B87, 0x233652 | travelling projectile before OnArrival, continuation ray | HookBeforeRestore(WithLabels) | Lightning Bolt continues along the segment that hit | B | **done** `moBoltPath` (Linux: CProjectileBAM::AIUpdate 0x28cf30, RayAreaEffect 0x287a6c / 0x287c35) |
| MO_SaveFeedback | M_MOSVFB | MO-SaveFeedback-Death..Report (6) | 0x1CD6BD-0x1CD8FB | CGameEffect::CheckSave | JITAt, JITNear, WriteU8 | feedback shows the winning save after all modifiers | C | **done** `moSaveFeedback` (turned on when M_MOSVFB.lua exists; Linux CheckSave 0x1d2ee1-0x1d30e9) |
| MO_WeaponHand | M_MOWHND | MO-WeaponHand-* (8) | 0x1C4BE2-0x39EAF5 | Hit, Damage, selective bonus list | JITNear x2, writes | weapon bonuses vs specific targets stay on the attacking hand | C | **win64 done** `moWeaponHand` (turned on when M_MOWHND.lua exists; Linux not done) |
| MO_NpcLevel | M_MOCPIN | MO-NpcLevelReplacement | 0x27F6DF | CInfGame::LoadArea | HookAfterCall, conditional jump, JITNear, writes | a level-table swap keeps the live companion | C | **win64 done** `moNpcLevel` (the mod's own Lua decides; Linux: the mod stops at its label check) |
| MO_TimeStop (#12) | M_MOTIME | MO-TimeStop-Tick, Area, State, Persistent, Poll, Conditions | 0x251DEB, 0x1C9230, 0x2157C5, 0x226500, 0x3BE347, 0x14DF80 | CTimerWorld::UpdateTime, CGameEffectTimeStop::ApplyEffect, CMessageSetTimeStop::Run, CPersistantEffectListRegenerated::AIUpdate, CGameSprite::ContingencyCheck, CContingencyList::Process | 3 HookBeforeRestore + 6 WritePtr | creature timers in the caster's area pause during Time Stop | C | **win64 done** `moTimeStop` (Linux not done) |

## Linux

The mod's installer refuses to install without `Baldur.exe`, and its Lua checks Windows bytes before every request,
so on Linux IEX gives no label and the fixes stay off even though the points exist there (tested by turning them on
from a probe). Mod side, a Linux path would be: under IEX (`IEX_Version`), skip the byte checks and the asm and call
`IEX_NativeHook_Enable('<point>')` (or `IEX_NativeHook_AddListener('moCoastFog', fn)`), and let the installer skip
the exe pattern check when IEX is installed.

## Tests (2026-12-08, branch claude/morpheus-native-fixpack)

Probe `tools/morpheus/fp_body.lua` (main menu: label, mod flag, bytes now at the label, M_MOREFL mutator).
- **Wine** (`morpheus-fp-win`: IEX 0.6.2 + UI++ + S&A #490 + morpheus-tweaks #7, #11 installed with the label line):
  10/10. Each of the 3 labels is given, the mod sets `MO_BackstabDexFixed`, `MO_NpcItemSlotFixed`,
  `MO_TriggerScopeFixed`, and the bytes at the label are the mod's replacement. The Favored Soul probe on the same copy
  (save loaded, inventory) still passes 8/8 with the patched engine.
- **Linux** (`morpheus-fp`, the 5 Lua files copied by hand: the installer refuses without `Baldur.exe`): 4/4. No
  address for the 3 labels, the mod leaves its fixes off, no Lua error. M_MOBLND returns at its `EEex_Architecture`
  test (IEX must not define it: the mod would then JIT).
- **Batch 1** (probe `tools/morpheus/fx_body.lua`, Chapter 1 Start save): Linux 5/5, Wine 4/4.
  - `moSummonPools`: 5 summons (OGRE01 copies made SUMMONED) fill the NORMAL limit. Linux: DEVAGOOD refused with the
    point off, summoned once it is on; Wine: the mod's own request turned the point on at startup
    (`M_MOSUM.lua 0x1401C86CA -> moSummonPools`), DEVAGOOD summoned. Both: a 6th ogre is still refused. IEX.log:
    `moSummonPools: DEVAGOOD allowed past the NORMAL limit (5 of 5)`.
  - `moScribeSchool`: P1 a mage with specialization 0 learns SPWI112 (opcode 147). IEX.log (both):
    `moScribeSchool: caster school 0, scroll school 6: threshold 40 kept` (the engine would subtract 15).
  - `moCoastFog`: a probe listener gets the CFog::Initialize call after `Weather(3)` (area AR0602, no fog variable).
    M_MOFOG itself is not installed on BG2EE (the mod needs SoD's bd1000.are); not tested with it.
  - Simulacrum: Wine, IEX's engine fix 9 is on; the mod's M_MOSIML skips (its byte check sees IEX's level-call
    redirection) and fix 9 does the same job.
  - The point changes are logged (first 5 of each) in IEX.log.
- **Batch 2** (same probe): Linux 7/7, Wine 6/6, fp_body Wine 10/10.
  - `moSeqRange` replaces the range `jcc` in CGameAIBase::FireSpell (`HookCodeSiteRegs`, new: replaces 5-16 bytes
    with a call to a stub, the handler emulates them; flags are not kept). The mod's request is routed
    (`M_MOSQRG.lua 0x14016AE7C -> moSeqRange (Lua MO_SeqInContact)`); its Lua listener gets (caster, target, max
    axis distance²) only for a sequencer cast (return address = one of the 3 sequencer FireSpell calls) between two
    sprites that fail the plain range test. Tested: a direct Magic Missile at P2 still lands (57 -> 52) with the hook
    in. Not tested: a sequencer fired from just past the range.
  - `moSimulacrumBook` (Windows only): after CGameObjectArray::GetShare in the spellbook portrait lookup, a
    Simulacrum image (PUPPETMASTERTYPE 3) that is not the first selected member keeps its own book. The mod's
    request is routed (`M_MOSIMB.lua 0x1402E941E -> moSimulacrumBook`), the hook installs. Not tested in the
    spellbook screen.
  - New `EEex_OffsetOf(path)` (M_MOSQRG / M_MOSIMB / M_MOSSHD read field offsets with it): sums IEX field offsets
    through structs and pointers; aliases for the CDerivedStats puppet fields and `m_bAllowEffectListCall`.
- **Batch 2, BoltPath** (same probe): Linux 9/9, Wine 8/8.
  - `moBoltPath`: 3 code-site hooks on Linux, 2 on Windows. The mod's install passes its field checks under IEX
    (aliases `CProjectile.m_projectileType` / `m_posDelta`, `CProjectileArea.m_initialVector`, symbol
    `CProjectileArea::VFTable`) and sets `MO_BoltPathLoaded`; its request is routed
    (`M_MOBOLT.lua 0x140228B87 -> moBoltPath (Lua IEX_MoBoltPath_IsBolt)`). Lightning Bolt (SPWI308) at an ogre:
    IEX asks once for type 39 (true), IEX.log `moBoltPath: bolt arrives along (38, 1)`, the ogre dies.
    Linux: the probe adds the listener (the mod cannot install there). Not checked: the continuation ray's path on
    screen.
- **Batch 2, Spell Shield** (same probe): Linux 13/13, Wine 12/12 (3 runs out of 4; one earlier fail came from a
  random Jaheira dialogue pausing the world, the probe now gives her none).
  - `moShieldDelivery` (code site, before the effects are queued, sprite with a decrementing secondary-type ward)
    and `moShieldCheck` (after CImmunitiesSchoolAndSecondaryDecrementing::OnList in CGameEffect::CheckAdd; true =
    not immune). Engine description: CProjectile.m_effectList, CGameSprite.m_lBounceList / m_nBounceCounter,
    CDerivedStats.m_cImmunitiesSecondaryTypeLevelDec, type CBounceEntry (types must stay in name order: the
    loader searches them).
  - P1 with Stoneskin + Spell Shield (op 226 vs secondary type 4), two Breaches (op 146, same tick). Linux, engine
    behaviour (probe listeners answer false): the ward stops both, Stoneskin kept. Wine with M_MOSSHD (installed,
    requests routed): the first Breach is stopped, the second goes through, Stoneskin removed (IEX.log:
    `moShieldCheck: the ward's charge was already spent by this projectile, effect passes`).
- **Batch 3, Linux ports of the byte patches** (switches, turned on by the probe; the mod cannot install on Linux):
  Linux 17/17. The three install (bytes checked first). `moNpcItemSlot` in game: `CreateItem("MISC01")` on a
  non-party ogre puts the item in slot 33; control run with the switch off: slot 34 (the magical-weapon slot).
  `moBackstabDex` and `moTriggerScope`: installed, behaviour not tested in game.
  - moBackstabDex: Linux keeps the threshold in two words ([rbp-0x96] original, [rbp-0x94] working copy = original
    + entry); the patch is `movsx eax,[rbp-0x40] ; test ; jns ; add [rbp-0x94],ax` (the mod's replacement).
  - moTriggerScope: GCC keeps the pending override in ebp and the actor at [rsp+0x10]; the missing-actor branch
    (`cmp [rsp+0x10],0 ; je`) now also clears ebp, as the mod's moved `xor r12d,r12d` does on Windows.
- **Batch 4, SaveFeedback** (same probe): Linux 19/19, Wine 14/14, fp_body Wine 10/10.
  - `moSaveFeedback`: 6 code-site hooks in CGameEffect::CheckSave. The 5 save choices (death, wand, polymorph,
    breath, spell) record the die roll of the save that passed (the engine keeps the first one); the report site
    shows the "successful save" feedback for that die once per effect packet (bit 0x80 marks it shown), as the mod
    does. M_MOSVFB asks for `EEex_JITNear`, which IEX leaves undefined on purpose: the mod stops at its label check
    ("Unrecognized saving throw selection"), and IEX turns the point on because the file is installed
    (`IEX_ModFilePoints` in IEX_HookRequests.lua; IEX.log `[hooks] M_MOSVFB.lua installed -> moSaveFeedback`).
  - Test: P1 gets +20 to every save, then two panics (op 24, save vs spell, 3 s): save modifier +40 (saved), -40
    (failed). IEX.log: `moSaveFeedback: successful save, flag 1, die 13: feedback` then `die 141: no feedback
    (already shown)` for the rest of the packet. Not checked: the feedback line on screen.
  - The NpcItem check now picks a living enemy (the bolt ogre is dead by then).
- **Batch 4, NpcLevel** (same probe): Linux 20/20, Wine 17/17.
  - `moNpcLevel` (Windows): CInfGame::LoadArea, 3 sites. The `je` after `cmp byte [rax],'*'` (code-site hook: the
    wildcard still keeps the live creature, else the listener is asked), and after-call hooks on CRes::GetData
    (+0xD4) and the CGameSprite constructor (+0x114). M_MOCPIN.lua defines `MO_KeepNpcTemplate`,
    `MO_NpcPrepareInventory` and `MO_NpcReleaseInventory`, then asks for `EEex_JITNear` (left undefined) and its 3
    hook requests: the router turns the point on (`0x14027F6DF -> moNpcLevel (switch)`), and IEX_ModFilePoints adds
    the listener `IEX_MoNpcLevel`, which calls those 3 functions (keep: sprite, selected resref, frame; prepare:
    frame, pair = data pointer +0 / size +8 that the mod may point at its own CRE copy; release: frame).
  - The mod reads CRE files through `EEex_Resource_Fetch(name, "CRE")`, `res:Demand()` and `res.nSize`. IEX's Fetch
    now returns that object for every type (it gave the bare data address for CRE); `EEex_UDToPtr` of a number
    gives the number. S&A's retrain rules (MORTRULE.lua) and chriz's scroll casting read files the same way.
  - Tested: the point installs (3 sites), the listener reaches `MO_KeepNpcTemplate` (P1 and its own CRE: keep),
    Fetch of OGRE01.CRE gives `CRE V1.0` and 1096 bytes. Not tested: a real level-table swap in game (a global NPC
    met at another level).
- **Batch 4, WeaponHand** (same probe): Wine 19/19 (Linux unchanged, 20/20).
  - `moWeaponHand` (Windows): 6 sites, the mod's 7 diversions natively. Op 177 of an equipped item passes its slot
    and source type to a child op 177-179 (code site 0x1A6E32); op 178 / 179 entries get a hand tag in their spare
    dword (+0x1C), main for slots 10-14 / 35-38, off for slot 9 holding a non-shield (code sites 0x1C4F02 /
    0x1C4BE2, CItem::GetItemType as the mod); the derived-stats copy keeps it (0x1F87CE, 8 bytes instead of 4);
    the Hit / damage lookups (call sites 0x39EAF5 / 0x391256) keep the first-match rule but skip an entry tagged for
    the other hand ([rbp+0x68] / [rbp+0x97] = off-hand attack). M_MOWHND gets no label (it would JIT): it returns
    at its label check, and IEX_ModFilePoints turns the point on.
  - New `applyEffect` key `m_slotNum` (EFF +0xA4) for the probe.
  - Test: op 178 on P1 with source type 2, duration type 2, slot 10: both bonus lists hold an entry tagged
    `4D4F0001` (main). The probe then retags it off hand and P1 attacks an ogre: IEX.log `moWeaponHand: main-hand
    attack skips a bonus of the other hand`. Not tested: a real dual-wield fight with two enchanted weapons.
- **Batch 4, M_MOBLND** (same probe): Linux 21/21, Wine 20/20.
  - Death guards, `moBlindDeath` (both platforms): the two calls the mod guards (CheckStatsChange ->
    SetVisualRange, CGameEffectDeath::ApplyEffect -> OnDeath; call-site hooks) are skipped for a sprite whose base
    state has STATE_DEAD (0x800). Windows: labels MO-SightOnStatChange / MO-NotifyOnDeath are given, the mod's two
    `EEex_HookBeforeCall` requests turn the point on (`0x14034EF41 -> moBlindDeath (switch)`) and it sets
    `MO_BlindDeathFixLoaded`. Linux: turned on by the probe. Not tested: the skip itself (a second death effect on a
    dead ogre never reaches OnDeath in the probe).
  - Footprint sight (first part of the file): the mod stops at `EEex_Architecture ~= "x86-64"` and IEX must not
    define it (other mods would then JIT). Not done. Mod-side path: under IEX, call CGameSprite::SetVisualRange
    through a native IEX function from the mod's own listener (IEX has the symbol on both builds:
    `IEX_Target_MoSetVisualRange`).
  - Probe: the shield test kills the ogres left alive first (P2 kept fighting and cast its Breaches late), the
    engine-behaviour Stoneskin check is an info line when the two Breaches land in different ticks, CreateItem runs
    at once on the ogre.
- **Batch 5, Time Stop (#12)** (same probe, M_MOTIME.lua copied by hand into the Wine copy): Wine 22/22, Linux
  21/21 (Linux: not done, probe steps skipped).
  - `moTimeStop` (Windows): 6 sites. CGameEffectTimeStop::ApplyEffect (code site +0xA) records the target's area and
    the Time Stop resource; the calls of CPersistantEffectListRegenerated::AIUpdate (2), CGameSprite::ContingencyCheck
    and CContingencyList::Process are skipped for a creature in that area while the Time Stop counter (CInfGame,
    read from the mod's MO-TimeStop-State bytes, +0x9690) is positive; CTimerWorld::UpdateTime (code site on
    `inc [rcx]`) then moves the absolute deadlines (timing 4096 / 6 / 7 / 8) of every creature in the area one tick
    later, and the stamp (`m_effectAmount5`) of ops 25 / 78 / 98 / 272, except the stop's own op 174 / op 144 type 7.
    The creatures come from the area's 8 vertical-sort lists (CGameArea +0xC30, 0x38 apart, both builds).
  - The mod's `MO_HoldAreaTimers` is not called: it reads a slot only its own asm fills. IEX does the same work in
    C++ (port of that function). The mod's 5 `EEex_HookBeforeRestore` requests turn the point on (labels
    MO-TimeStop-*), and it sets `MO_TimeStopTimersLoaded`.
  - Test: an AC effect (300 s) on P1, then P1 casts Time Stop (SPWI909, op 146 at once). 5 s later the world clock
    moved 75 ticks and the effect's deadline 75 ticks (38198 -> 38273); IEX.log `moTimeStop: world tick during Time
    Stop, timers of 43 creatures held`. Not tested: contingencies and regeneration during the stop, a caster who
    leaves the area.
- Not tested: the fixes' behaviour in a fight (backstab vs DEX AC, CreateItem on a full NPC inventory,
  TriggerOverride with a missing actor); a real Windows PC.

## Proposed order for the rest

1. ~~Class B with one site: MO_Summon, MO_SimDrain, MO_Scribe, MO_Fog~~ done (batch 1).
2. Class B, 2 sites or packet state: ~~MO_SimBook, MO_SeqRange, MO_BoltPath, MO_SShield~~ done (batch 2).
3. ~~Linux ports of the 3 class A patches~~ done (batch 3: switches; a mod-side IEX path must turn them on).
4. Class C: ~~MO_SaveFeedback, MO_NpcLevel, MO_WeaponHand, M_MOBLND death guards~~ (batch 4; footprint sight not done); ~~Time Stop (#12)~~ (batch 5, Windows).

For every B/C point the mod's Lua callback reads registers or writes code itself: under IEX it needs either a
mod-side branch on `IEX_Version` using the native point, or an IEX router that maps the mod's hook request to the
point (as `MOFS-*` / `itemClassUsable` for Skills and Abilities).
