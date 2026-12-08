# Projectile mutators (opcode 408)

EEex lets mods change projectiles while the engine builds them: opcode 408 (Projectile Mutator) names a Lua table on
a creature, `EEex_Projectile_RegisterGlobalMutator(name)` registers one for every projectile. OlvynSpells' 3E
metamagic (component 1100: Widen, Maximize, Extend, Empower, Quicken, Persistent, Mass, Irresistible, Intensify,
Safe Spell) is built on it. Before this, IEX decoded opcode 408 as an inert effect and nothing ran.

Code: `src/core/projectile_mutators.cpp` (engine side), `lua/IEX_Projectile.lua` (Lua side),
`tools/projectile/` (call sites, host test). Behaviour follows the public EEex documentation of the Projectile
functions; engine knowledge comes from our own reverse engineering of the game binaries.

## Lua API

| Name | What it does |
|---|---|
| `EEex_Projectile_RegisterGlobalMutator(name)` | `name` is a global table run for every decode, with `originatingEffect = nil` |
| opcode 408, resource `NAME` | the global table `NAME` runs for every projectile the creature carrying the effect decodes, with that effect as `originatingEffect` |
| `typeMutator(context)` | before the decode: `decodeSource`, `originatingEffect`, `originatingSprite`, `projectileType` (the value the engine passes, PROJECTL.IDS + 1); a number returned replaces the type |
| `projectileMutator(context)` | after the decode: `decodeSource`, `originatingEffect`, `originatingSprite`, `projectile` |
| `effectMutator(context)` | before an effect is added to the projectile: `addEffectSource`, `effect`, `originatingEffect`, `originatingSprite`, `projectile` |
| `EEex_Projectile_GetType(p)` / `p:getType()` | `EEex_Projectile_Type` value of the projectile's class (its nearest listed ancestor for classes the list does not name, `Unknown` if the vtable is not known) |
| `EEex_Projectile_IsOfType(p, t)` / `p:isOfType(t)` | true if the class is `t` or derives from it |
| `IEX_ProjectileAddEffect(p, e)` | the engine's `CProjectile::AddEffect`, without running the effect mutators |
| `IEX_ProjectileMutatorInfo()` | counters: hooked sites, decodes, Lua dispatches |
| `IEX_Projectile_SetLingering(p [, rounds])` | Lingering Spell: an area projectile that goes off at once goes off again `rounds` rounds later (a cloud lasts that much longer); false for other classes and waiting traps (docs/METAMAGIC_HOOKS.md) |

Globals run first, then the opcode 408 effects of the creature (timed list, then equipped list). An error in a
mutator is written to IEX.log and the other mutators still run.

## Engine side

- Every call of `CProjectile::DecodeProjectile(WORD, CGameAIBase*)` listed in the engine description
  (`const IEX.proj.decode.<source>.<i> <rva>`) is redirected to `HookDecode<source>`: the source
  (`EEex_Projectile_DecodeSource`, 1-27) is the one our own reverse engineering of the game binaries gives for that caller.
- Every call of `CProjectile::AddEffect` is redirected too. The places that add to a projectile they did not decode
  (`CBounceList::Add`, `CGameSprite::LoadProjectile`: `const IEX.proj.addonce.<source>.<i>`) report their own
  `EEex_Projectile_AddEffectSource` and the effect's source creature; the other calls (`const IEX.proj.add.<i>`) report
  the add-effect source matching the decode that built the projectile (adds to the projectile decoded last, at depth
  0; a decode started inside another one, such as the missiles of a multi projectile, keeps its own source).
- Lua is only called when a global mutator is registered or the decoding creature carries an opcode 408 effect
  (checked in C++ on its two effect lists), so games without such mods only pay a list walk per decode.
- Projectile classes: `const IEX.proj.vt.<class> <rva>` (Windows, from the MSVC RTTI), else the Linux vtable symbol
  `_ZTV<n><class>` + 0x10.

## Call sites

- Linux: `python3 -I tools/projectile/proj_sites.py <BaldursGateII> <linux64 .symbols.json>` (symbols table
  from our own reverse engineering of the game binaries). 2026-12-07: 38 DecodeProjectile calls for the 27 sources, 6 add-once and 36 other AddEffect
  calls; no DecodeProjectile caller outside the list.
- Windows: `python3 -I tools/projectile/win_proj_sites.py <Baldur.exe> <win64 .symbols.json> [<rva>=<name> ...]`
  (IEX-data), then hand checks (2026-12-07): 29 DecodeProjectile calls (MSVC folds GCC's two-call ternaries into one
  call; sources 20-22 are the ctors inlined into DecodeProjectile itself, added by hand), 5 add-once and 20 other
  AddEffect calls. The exe has no RTTI: the 19 vtables come from the constructors. Identical code folding merged
  InvisibleTravelling into BAM, LightningStorm into Chain, MagicMissileMulti into Multi (the base name is reported);
  CastingGlow, LightningBolt, LightningBoltGround and LightningBounce are dead code removed from the exe.
- CProjectile fields differ between the builds (GCC reuses CGameObject's tail padding): m_sourceId Linux 0x64 /
  Windows 0x68, effect list 0x70 / 0x78. Mods reading projectiles at raw offsets (Olvyn's mutators) use the Windows
  layout of EEex, so they read the wrong fields on Linux; CGameObject fields (m_objectType, m_pos, m_id) match.

Not covered: decodes from places EEex lists but the engine reaches through other paths are reported with the
caller's source only; `EEex_Projectile_AddEffectSource` values 9 (LoadProjectile) come from the effect's source id.
