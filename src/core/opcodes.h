#pragma once

// EEex-compatible effects and script extensions (see lua/EEex_Opcode.lua for the Lua side):
//   - "OpcodeListsResolved" event after a sprite's effect lists were re-evaluated
//     (EEex_Opcode_AddListsResolvedListener);
//   - opcode 401 (extended stats: STATS.IDS ids from 203, X-STATS.2DA bounds), 402 (invoke Lua), 403 (screen incoming effects);
//   - EEex_GameObject_ApplyEffect (IEX_ApplyEffect);
//   - script trigger EEex_LuaTrigger / EEex_IsImmuneToOpcode and action EEex_LuaAction.
#include <cstdint>

struct lua_State;

namespace iex {

// Installs the engine hooks. Call after InstallEffectHooks (needs the inert effect vtable).
void InstallOpcodeHooks();

// Registers the IEX_* functions and keeps the Lua state for the hooks. Call once on the engine Lua state.
void OpenLuaOpcodes(lua_State* L);

// Id of the extended stat (STATS.IDS id from 203) named `name` in STATS.IDS, 0 when no such stat is defined.
int ExtendedStatId(const char* name);

// Current value of extended stat `stat` on a sprite (its X-STATS.2DA default, else 0, when no opcode 401 effect sets it);
// false when `stat` is not a defined extended stat.
bool SpriteExtendedStat(std::uintptr_t sprite, int stat, std::int32_t& value);

// Number of effect-list re-evaluations seen so far (any sprite, CDerivedStats copy into m_tempStats): a caller that
// changes a stat for one engine call can tell whether the call recomputed the stats meanwhile.
std::uint64_t EffectPassCount();

} // namespace iex
