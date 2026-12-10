// Host test of the Unlimited Summons rule (src/core/summon_limit_logic.h).
//   cmake -S . -B build -DIEX_BUILD_TESTS=ON && cmake --build build --target summon_rules_test && ctest --test-dir build
#include "summon_limit_logic.h"

#include <climits>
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
    using namespace iex::summonlimit;
    // SUMMLIMT.2DA vanilla values: NORMAL 5, CELESTIAL 1. Options: normal = Unlimited Summons,
    // celestial = Unlimited Celestial Summons.
    Check("both off: NORMAL kept", Limit("NORMAL", 5, false, false), 5);
    Check("both off: CELESTIAL kept", Limit("CELESTIAL", 1, false, false), 1);
    Check("normal on: NORMAL lifted", Limit("NORMAL", 5, true, false), INT_MAX);
    Check("normal on: NORMAL lifted whatever the table says", Limit("NORMAL", 0, true, false), INT_MAX);
    Check("normal on: CELESTIAL kept", Limit("CELESTIAL", 1, true, false), 1);
    Check("celestial on: CELESTIAL lifted", Limit("CELESTIAL", 1, false, true), INT_MAX);
    Check("celestial on: NORMAL kept", Limit("NORMAL", 5, false, true), 5);
    Check("both on: NORMAL lifted", Limit("NORMAL", 5, true, true), INT_MAX);
    Check("both on: CELESTIAL lifted", Limit("CELESTIAL", 1, true, true), INT_MAX);
    Check("2DA row names are case-insensitive", Limit("normal", 5, true, false), INT_MAX);
    Check("celestial case-insensitive", Limit("Celestial", 1, false, true), INT_MAX);
    Check("other rows kept", Limit("NORMALX", 7, true, true), 7);
    Check("prefix is not the row", Limit("NORM", 7, true, true), 7);
    Check("empty row kept", Limit("", 3, true, true), 3);
    Check("null row kept", Limit(nullptr, 3, true, true), 3);
    // The engine refuses when count >= limit: a huge count still passes.
    Check("count below the lifted limit", 100000 < Limit("NORMAL", 5, true, false), 1);
    if (g_failed)
        return 1;
    std::printf("summon_rules: all checks passed\n");
    return 0;
}
