// Host test of the IEX_HASTE_LEVEL rules (src/core/haste_rules.h).
//   cmake -S . -B build -DIEX_BUILD_TESTS=ON && cmake --build build --target haste_rules_test && ctest --test-dir build
#include "haste_rules.h"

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
    using namespace iex::haste;
    // Opcode 16 parameter 2: 0 haste, 1 improved, 2 movement only (engine flags as opcodes_e06.cpp Haste() sets them).
    Check("not hasted", EngineLevel(0, 0, 0), 0);
    Check("op16 p2=0", EngineLevel(kStateHasted, 0, 0), 1);
    Check("op16 p2=1", EngineLevel(kStateHasted, 1, 0), 2);
    Check("op16 p2=2 (movement only)", EngineLevel(kStateHasted, 0, 1), 0);
    Check("improved flag without state", EngineLevel(0, 1, 0), 0);
    Check("other states kept apart", EngineLevel(0x1000 | kStateHasted, 0, 0), 1);
    // IEXHASTE.2DA spells
    Check("listed haste", Combine(0, 1), 1);
    Check("listed improved", Combine(1, 2), 2);
    Check("engine wins", Combine(2, 1), 2);
    Check("clamped", Combine(0, 5), 2);
    Check("negative", Combine(-1, 0), 0);
    std::printf("%s\n", g_failed ? "haste rules: FAILED" : "haste rules: ok");
    return g_failed ? 1 : 0;
}
