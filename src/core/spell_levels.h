#pragma once

// Extra Spell Levels (docs/SPELL_LEVELS.md): side storage for priest spell levels 8+ and wizard levels 10+ (and any
// other CRE spell record past the engine's arrays), kept per creature outside the engine's sprite, loaded from and
// saved to the CRE's own spell sections. Option Baldur.lua [IEX] 'Extra Spell Levels' / IEX_EXTRA_SPELL_LEVELS, off by
// default: off, no hook is installed.
#include <cstdint>

struct lua_State;

namespace iex {

void OpenLuaSpellLevels(lua_State* L);

// Called by marshal.cpp after CGameSprite::Marshal(uchar** out, int* size, ...) wrote the creature's CRE.
void SpellLevelsAfterMarshal(std::uintptr_t sprite, std::uintptr_t out, std::uintptr_t size);

} // namespace iex
