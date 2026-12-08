#pragma once

// Caster level by school and the arcane / divine combo (requested by Endarire). Pure rules, no engine access:
// casting.cpp applies them, tools/castingtest checks them.
//
// Engine facts (our own reverse engineering of the game binaries): CGameSprite::GetCasterLevel(spell, wildSurge) computes a spell's caster
// level from its caster type (CSpell::GetCasterType: 1 wizard, 2 priest, else innate); CGameSprite::Spell /
// SpellPoint call it once with wildSurge = 1 on the first tick of a cast (m_casterLevel, copied into every effect of
// the spell at release), then read CDerivedStats::GetCastingTime every tick. Schools (SPL primary type, the save
// bonus index): 1 abjuration, 2 conjuration, 3 divination, 4 enchantment, 5 illusion, 6 evocation, 7 necromancy,
// 8 transmutation, 9 generalist, 10 wild magic. Time: 15 game ticks per second, 6 seconds per round.
#include <cstdint>

namespace iex::casting {

constexpr std::int32_t kTicksPerRound = 90;
constexpr int kSchoolCount = 10;
constexpr int kArcane = 1, kDivine = 2;  // CSpell::GetCasterType

// The caster's last wizard / priest cast (start of the cast).
struct ComboState {
    int lastType = 0;  // 0: none yet
    std::int32_t lastTime = 0;
};

// A wizard or priest cast starts at `now`. Returns true when it gets the combo: the caster's combo window (rounds)
// is set and its last cast was of the other type, at most `windowRounds` rounds ago. Every wizard / priest cast,
// boosted or not, becomes the caster's last cast (arcane, divine, arcane... each one boosts the next); innate
// spells change nothing.
inline bool OnCastStart(ComboState& s, int type, std::int32_t now, std::int32_t windowRounds)
{
    if (type != kArcane && type != kDivine)
        return false;
    const std::int32_t elapsed = now - s.lastTime;
    const bool combo = windowRounds > 0 && s.lastType != 0 && s.lastType != type && elapsed >= 0 &&
                       elapsed <= windowRounds * kTicksPerRound;
    s.lastType = type;
    s.lastTime = now;
    return combo;
}

// Caster level after IEX's bonuses (school stat, combo): at least 1, as the engine's own.
inline int CasterLevel(int engineLevel, int schoolBonus, int comboBonus)
{
    const int v = engineLevel + schoolBonus + comboBonus;
    return v < 1 ? 1 : v;
}

// Casting time (CDerivedStats::GetCastingTime units) after the combo's speed bonus: not below 0.
inline int CastingTime(int engineTime, int speed)
{
    if (speed <= 0)
        return engineTime;
    const int v = engineTime - speed;
    return v < 0 ? 0 : v;
}

} // namespace iex::casting
