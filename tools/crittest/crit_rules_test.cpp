// Host test of the critical hit immunity / bypass rule (src/core/crit_rules.h).
//   cmake -S . -B build -DIEX_BUILD_TESTS=ON && cmake --build build --target crit_rules_test && ctest --test-dir build
#include "crit_rules.h"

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
    using iex::crit::Resolve;
    // Resolve(critical, critRoll, hit, targetImmune, bypass)
    Check("plain critical", Resolve(1, true, true, false, false), 1);
    Check("no critical roll stays none", Resolve(0, false, true, true, true), 0);
    Check("helmet stop stays stopped", Resolve(0, true, true, false, false), 0);
    Check("immune target stops the critical", Resolve(1, true, true, true, false), 0);
    Check("bypass ignores the helmet", Resolve(0, true, true, false, true), 1);
    Check("bypass ignores the immunity", Resolve(1, true, true, true, true), 1);
    Check("bypass ignores helmet and immunity", Resolve(0, true, true, true, true), 1);
    Check("a miss never becomes a critical", Resolve(0, true, false, false, true), 0);
    Check("flag of a non-critical roll untouched", Resolve(1, false, true, true, false), 1);
    if (g_failed == 0)
        std::printf("crit_rules_test: all checks passed\n");
    return g_failed == 0 ? 0 : 1;
}
