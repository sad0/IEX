#pragma once

// Caster level by school and the arcane / divine combo (requested by Endarire). Rules: casting_rules.h. Docs:
// docs/CASTER_LEVEL_SCHOOLS.md. Sites: the "casting" blocks of engine/linux64-bg2ee-2.7.3.iexd and
// engine/win64-bg2ee-2.7.3.iexd.
#include <cstdint>

struct lua_State;

namespace iex {

// Call-site hooks (GetCasterLevel, its Linux local copy, the cast start in Spell / SpellPoint, GetCastingTime).
void InstallCastingHooks();
// Before the engine's AddEffect of a sprite: the combo's save penalty on the effects of the boosted spell.
void CastingBeforeAddEffect(std::uintptr_t sprite, std::uintptr_t effect);
// IEX_Features.casting.
void OpenLuaCasting(lua_State* L);

} // namespace iex
