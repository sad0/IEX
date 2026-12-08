#pragma once

// Projectile mutators (EEex opcode 408 and EEex_Projectile_RegisterGlobalMutator), docs/PROJECTILE_MUTATORS.md.
// Lua side: lua/IEX_Projectile.lua.
//
// Every call of CProjectile::DecodeProjectile listed in the engine description (`const IEX.proj.decode.<source>.<i>`,
// tools/projectile/) is redirected to a hook that knows its EEex_Projectile_DecodeSource: before the decode the Lua
// type mutators may change the projectile type, after it the projectile mutators see the new projectile. Every call
// of CProjectile::AddEffect (`IEX.proj.add.<i>`, `IEX.proj.addonce.<source>.<i>`) runs the effect mutators first, with
// the EEex_Projectile_AddEffectSource of the place (the add-once places) or of the decode that made the projectile.
// Lua is only called when a global mutator is registered or the creature behind the decode has an opcode 408 effect.
#include <cstdint>

struct lua_State;

namespace iex {

// IEX_SetGlobalProjectileMutators(on), IEX_ProjectileAddEffect(projectile, effect), IEX_ProjectileClass(projectile),
// IEX_ProjectileMutatorInfo(), IEX_Features.projectileMutators.
void OpenLuaProjectileMutators(lua_State* L);
// Reads the engine description and hooks the call sites.
void InstallProjectileMutators();

} // namespace iex
