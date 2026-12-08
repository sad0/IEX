#pragma once

// IEX_HASTE_LEVEL (requested by Endarire; docs/HASTE_LEVEL.md): a computed extended stat, 0 none, 1 haste,
// 2 improved haste. Rules: haste_rules.h.
//   - recomputed after every effect pass that re-evaluated a creature's stats (opcodes.cpp, ProcessEffectList hook),
//     from the engine's haste (STATE_HASTED, m_nImprovedhaste, m_nAnimationOnlyHaste) and the IEXHASTE.2DA spells
//     (rows = spell resref, column LEVEL) with an effect on the creature;
//   - read like any extended stat (IEX_GetExtendedStat, EEex_Sprite_GetStat, opcode 401's own value is kept when
//     higher), and by SPLPROT.2DA rows through the extended stat SPLPROT site (opcodes.cpp);
//   - Lua: IEX_Sprite_GetHasteLevel(sprite) -> 0..2 (works without the STATS.IDS row).
#include <cstdint>

struct lua_State;

namespace iex {

// After an effect pass re-evaluated the sprite (opcodes.cpp).
void HasteAfterEffectPass(std::uintptr_t sprite);
// Computed value of `stat` for the sprite when `stat` is IEX_HASTE_LEVEL: value = max(value, level); true if it is.
bool HasteStatOverride(std::int32_t spriteId, int stat, std::int32_t& value);
// Reads the engine description.
void InstallHasteLevel();
// Reads IEXHASTE.2DA (override) and the stat id (after OpenLuaOpcodes), IEX_Sprite_GetHasteLevel,
// IEX_Features.hasteLevel.
void OpenLuaHasteLevel(lua_State* L);

} // namespace iex
