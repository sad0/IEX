#pragma once

// Pure helper of the Unlimited Summons option (summon_limit.cpp), free of engine and OS code so that
// tools/summontest/summon_rules_test.cpp can build and run it on its own.

#include <cctype>
#include <climits>

namespace iex::summonlimit {

// The SUMMLIMT.2DA row the engine counts every party summon against (CInfGame::GetNumSummoned), and the row of the
// devas / planetars (CInfGame::GetNumSummonedDiva). Each has its own option.
constexpr const char* kNormalRow = "NORMAL";
constexpr const char* kCelestialRow = "CELESTIAL";
// Returned for a lifted row: the engine's counts (ints) are always below it.
constexpr int kUnlimited = INT_MAX;

inline bool SameRow(const char* a, const char* b)
{
    if (!a || !b)
        return false;
    for (; *a && *b; ++a, ++b)
        if (std::toupper(static_cast<unsigned char>(*a)) != std::toupper(static_cast<unsigned char>(*b)))
            return false;
    return *a == *b;
}

// The limit CRuleTables::GetSummonLimit returns: kUnlimited for NORMAL when `normal` (Unlimited Summons) is on, for
// CELESTIAL when `celestial` (Unlimited Celestial Summons) is on, else `engineValue` (what SUMMLIMT.2DA says).
inline int Limit(const char* row, int engineValue, bool normal, bool celestial)
{
    if (normal && SameRow(row, kNormalRow))
        return kUnlimited;
    if (celestial && SameRow(row, kCelestialRow))
        return kUnlimited;
    return engineValue;
}

} // namespace iex::summonlimit
