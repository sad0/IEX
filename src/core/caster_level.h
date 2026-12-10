#pragma once

// Cumulative caster level (feature "cumulativeCasterLevel", docs/CASTER_LEVEL.md).
//
// Opcode 191 (casting level bonus) SETS CASTINGLEVELBONUSMAGE (parameter 2 = 0) or CASTINGLEVELBONUSCLERIC
// (parameter 2 = 1) to parameter 1 as a signed byte: two +1 effects give +1, and the last effect applied wins.
// With the feature, each op191 effect ADDS its value to the stat instead (two +1 give +2; +2 and -1 give +1). The
// stats are reset to 0 on every effect pass (CDerivedStats::Reload), so the sum never builds up over passes.
//
// The op191 vtable's ApplyEffect slot gets a wrapper: it keeps the stat's value, runs the engine function (which sets
// it), then writes the old value plus the new one. Other parameter 2 values are left to the engine (nothing).
//
// Off by default (it changes a game rule). Baldur.lua: SetPrivateProfileString('IEX','Cumulative Caster Level','1') turns it on (read at
// start; also on the Engine Fixes tab of the options screen). Environment (takes precedence):
// IEX_CUMULATIVE_CASTER_LEVEL=0 / 1.
// Lua: IEX_Features.cumulativeCasterLevel = true / false, IEX_CasterLevel() -> {installed, why}.

#include <cstdint>

struct lua_State;

namespace iex {

// Reads the setting on the first call, then IEX_Features.cumulativeCasterLevel and IEX_CasterLevel().
void OpenLuaCasterLevel(lua_State* L);

// Called with every effect CGameEffect::DecodeEffect returns: the first opcode 191 effect installs the feature.
void NoteCasterLevelEffect(std::uintptr_t effect);

} // namespace iex
