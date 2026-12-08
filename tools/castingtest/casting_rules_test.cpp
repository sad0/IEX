// Host test of the caster level / arcane-divine combo rules (src/core/casting_rules.h).
//   cmake -S . -B build -DIEX_BUILD_TESTS=ON && cmake --build build --target casting_rules_test && ctest --test-dir build
#include "casting_rules.h"

#include <cstdio>

namespace {

int g_failed = 0;

void Check(const char* what, int got, int want)
{
    if (got != want) {
        std::printf("FAIL %s: got %d, want %d\n", what, got, want);
        ++g_failed;
    }
}

} // namespace

int main()
{
    using namespace iex::casting;
    const int R = kTicksPerRound;
    {
        ComboState s;
        Check("first arcane: no combo", OnCastStart(s, kArcane, 1000, 3), 0);
        Check("divine 2 rounds later: combo", OnCastStart(s, kDivine, 1000 + 2 * R, 3), 1);
        Check("arcane right after: combo again (weave)", OnCastStart(s, kArcane, 1000 + 3 * R, 3), 1);
        Check("arcane after arcane: no combo", OnCastStart(s, kArcane, 1000 + 4 * R, 3), 0);
    }
    {
        ComboState s;
        OnCastStart(s, kArcane, 0, 3);
        Check("exactly 3 rounds: combo", OnCastStart(s, kDivine, 3 * R, 3), 1);
    }
    {
        ComboState s;
        OnCastStart(s, kArcane, 0, 3);
        Check("past 3 rounds: no combo", OnCastStart(s, kDivine, 3 * R + 1, 3), 0);
    }
    {
        ComboState s;
        OnCastStart(s, kArcane, 0, 0);
        Check("window 0: off", OnCastStart(s, kDivine, 10, 0), 0);
    }
    {
        ComboState s;
        OnCastStart(s, kArcane, 0, 3);
        Check("innate: never a combo", OnCastStart(s, 0, 10, 3), 0);
        Check("innate does not reset the last cast", OnCastStart(s, kDivine, 20, 3), 1);
    }
    {
        ComboState s;
        OnCastStart(s, kArcane, 5000, 3);
        Check("time going back (new game): no combo", OnCastStart(s, kDivine, 100, 3), 0);
    }
    Check("level + school + combo", CasterLevel(9, 2, 3), 14);
    Check("level never below 1", CasterLevel(2, -5, 0), 1);
    Check("casting time - speed", CastingTime(6, 2), 4);
    Check("casting time not below 0", CastingTime(1, 5), 0);
    Check("no speed: unchanged", CastingTime(6, 0), 6);
    if (g_failed == 0)
        std::printf("casting_rules_test: all checks passed\n");
    return g_failed == 0 ? 0 : 1;
}
