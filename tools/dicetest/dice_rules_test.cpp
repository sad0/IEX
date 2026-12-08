// Host test of the extra dice rules (src/core/dice_rules.h).
//   cmake -S . -B build -DIEX_BUILD_TESTS=ON && cmake --build build --target dice_rules_test && ctest --test-dir build
#include "dice_rules.h"

#include <cstdio>
#include <vector>

namespace {

int g_failed = 0;

void Check(const char* what, int got, int want)
{
    if (got != want) {
        std::printf("FAIL %s: got %d, want %d\n", what, got, want);
        ++g_failed;
    }
}

// Extra dice from a fixed list.
struct Script {
    std::vector<int> faces;
    std::size_t i = 0;
    int operator()() { return faces[i++]; }
};

} // namespace

int main()
{
    using namespace iex::dice;
    // Combine(advantage, disadvantage)
    Check("plain: one die", Combine(0, 0).dice, 1);
    Check("advantage: two dice", Combine(1, 0).dice, 2);
    Check("advantage keeps highest", Combine(1, 0).keepHighest, 1);
    Check("disadvantage: two dice", Combine(0, 1).dice, 2);
    Check("disadvantage keeps lowest", Combine(0, 1).keepHighest, 0);
    Check("both cancel (5e)", Combine(2, 1).dice, 1);
    Check("both cancel keeps highest of one", Combine(1, 3).keepHighest, 1);
    Check("elven accuracy: three dice", Combine(2, 0).dice, 3);
    Check("extra dice capped", Combine(50, 0).dice, 1 + kMaxExtraDice);
    Check("negative values ignored", Combine(-1, 0).dice, 1);

    // Keep(plan, first, top, roll)
    {
        Script s{{17}};
        const Kept k = Keep(Combine(1, 0), 4, 19, s);
        Check("advantage keeps the better die", k.value, 17);
        Check("no top face", k.topCount, 0);
    }
    {
        Script s{{17}};
        Check("disadvantage keeps the worse die", Keep(Combine(0, 1), 4, 19, s).value, 4);
    }
    {
        Script s{{19}};
        const Kept k = Keep(Combine(1, 0), 19, 19, s);
        Check("double natural 20", k.topCount, 2);
        Check("double natural 20 value", k.value, 19);
    }
    {
        Script s{{19}};
        Check("one natural 20 only", Keep(Combine(1, 0), 3, 19, s).topCount, 1);
    }
    {
        Script s{};
        const Kept k = Keep(Combine(0, 0), 12, 19, s);
        Check("plain roll untouched", k.value, 12);
        Check("plain roll rolls no extra die", static_cast<int>(s.i), 0);
    }
    {
        Script s{{2, 15}};
        Check("three dice keep the best", Keep(Combine(2, 0), 9, 20, s).value, 15);
    }

    // BonusDie(size, roll(n) -> 0..n-1)
    auto maxRoll = [](int n) { return n - 1; };
    auto minRoll = [](int) { return 0; };
    Check("+1d4 max", BonusDie(4, maxRoll), 4);
    Check("+1d4 min", BonusDie(4, minRoll), 1);
    Check("-1d4 (bane) max", BonusDie(-4, maxRoll), -4);
    Check("no die", BonusDie(0, maxRoll), 0);

    // ClampSaveRoll
    Check("save roll floor", ClampSaveRoll(-2), 1);
    Check("save roll 7-bit ceiling", ClampSaveRoll(200), 127);
    Check("save roll above 20 kept", ClampSaveRoll(23), 23);

    if (g_failed == 0)
        std::printf("dice_rules_test: all checks passed\n");
    return g_failed == 0 ? 0 : 1;
}
