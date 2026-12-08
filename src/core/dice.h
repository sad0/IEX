#pragma once

// Extra dice: advantage / disadvantage and bonus dice on attack rolls and saving throws (requested by Endarire).
// Rules: dice_rules.h. Docs: docs/DICE_ROLLS.md.
//   - attack d20: native_stick.cpp (hitRoll call site, Hit call-site context), point doubleCritical;
//   - the round's saving throws: the CGameSprite vtable AddEffect hook (opcodes.cpp) calls DiceBeforeAddEffect,
//     point saveRoll.
#include <cstdint>

struct lua_State;

namespace iex {

enum class DiceStat {
    AttackAdvantage, AttackDisadvantage, DefenseDisadvantage, SaveAdvantage, SaveDisadvantage, AttackBonusDie,
    SaveBonusDie, Count
};

// Value of the extended stat on the sprite; 0 when the stat is not defined (no STATS.IDS / X-STATS.2DA row).
std::int32_t DiceStatValue(std::uintptr_t sprite, DiceStat stat);
// True when at least one of the dice stats is defined.
bool DiceStatsDefined();
// 0..n-1 (n > 0).
int DiceRandom(int n);

// Before the engine's AddEffect of a sprite: the first time in a round, applies the save advantage / disadvantage /
// bonus die and the saveRoll listeners to the round's five saving throw rolls.
void DiceBeforeAddEffect(std::uintptr_t sprite);
// The AddEffect hook is in place (saves can be handled).
void DiceSetSavesInstalled(bool on);

// IEX_RollDice(count, sides [, keep]) and IEX_Features.diceRolls.
void OpenLuaDice(lua_State* L, bool attackReady);

} // namespace iex
