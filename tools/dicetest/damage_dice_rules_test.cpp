// Host test of the damage dice / metamagic rules (src/core/damage_dice_rules.h).
//   cmake -S . -B build -DIEX_BUILD_TESTS=ON && cmake --build build --target damage_dice_rules_test && ctest --test-dir build
#include "damage_dice_rules.h"

#include <cstdio>
#include <random>
#include <vector>

namespace {

int g_failed = 0;

void Check(const char* what, long long got, long long want)
{
    if (got != want) {
        std::printf("FAIL %s: got %lld, want %lld\n", what, got, want);
        ++g_failed;
    }
}

// Engine-style dice (0..sides-1) from a fixed list.
struct Script {
    std::vector<int> values;
    std::size_t i = 0;
    int operator()() { return values[i++]; }
};

// What the engine's loop computes with the per-die form: sum of (returned value + 1).
int EngineLoop(const iex::damage_dice::Plan& p, int count, Script s)
{
    iex::damage_dice::Running run;
    int total = 0;
    for (int i = 0; i < count; ++i)
        total += iex::damage_dice::NextDie(run, p, s) + 1;
    return total;
}

} // namespace

int main()
{
    using namespace iex::damage_dice;
    // Plans
    Check("plain", Plain(Make(0, 0, 0)), 1);
    Check("advantage: 2 rolls", Make(1, 0, 0).rolls, 2);
    Check("disadvantage keeps lowest", Make(0, 2, 0).keepHighest, 0);
    Check("cancel", Make(1, 1, 0).rolls, 1);
    Check("reroll alone is not plain", Plain(Make(0, 0, 2)), 0);
    Check("negative reroll ignored", Make(0, 0, -3).rerollBelow, 0);

    // Whole roll: 2d6, advantage. Roll A = (2,3)+1 each = 3+4 = 7, roll B = (5,0) = 6+1 = 7 -> 7; with (5,4) -> 11.
    Check("2d6 plain", Total(Make(0, 0, 0), 2, Script{{2, 3}}), 7);
    Check("2d6 advantage keeps best", Total(Make(1, 0, 0), 2, Script{{2, 3, 5, 4}}), 11);
    Check("2d6 disadvantage keeps worst", Total(Make(0, 1, 0), 2, Script{{2, 3, 5, 4}}), 7);
    Check("3 rolls advantage", Total(Make(2, 0, 0), 1, Script{{0, 7, 3}}), 8);
    // Reroll below 2 (GWF): faces 1 and 2 are rolled again once, the new face is kept even if lower.
    Check("reroll 1 -> 6", Total(Make(0, 0, 2), 1, Script{{0, 5}}), 6);
    Check("reroll 2 -> 1 kept", Total(Make(0, 0, 2), 1, Script{{1, 0}}), 1);
    Check("no reroll on 3", Total(Make(0, 0, 2), 1, Script{{2}}), 3);
    Check("zero dice", Total(Make(1, 0, 0), 0, Script{{}}), 0);

    // Per-die form gives the same total as the whole roll, for the same dice in the same order (roll-major for the
    // whole roll, die-major for the per-die form: rebuild the script accordingly).
    {
        // 3 dice, 2 rolls: roll A = 1,6,2 (faces), roll B = 4,4,4.
        const int a[3] = {0, 5, 1}, b[3] = {3, 3, 3};
        Script perDie{{a[0], b[0], a[1], b[1], a[2], b[2]}};
        Check("per-die advantage = best total", EngineLoop(Make(1, 0, 0), 3, perDie), 12);
        Check("per-die disadvantage = worst total", EngineLoop(Make(0, 1, 0), 3, perDie), 9);
    }
    // Random agreement: per-die vs whole roll, many plans.
    {
        std::mt19937 rng(7);
        for (int t = 0; t < 2000; ++t) {
            const int count = 1 + static_cast<int>(rng() % 6), sides = 2 + static_cast<int>(rng() % 11);
            const Plan p = Make(static_cast<int>(rng() % 3), static_cast<int>(rng() % 3), static_cast<int>(rng() % 3));
            // draw enough values (rerolls included): worst case 2 per die per roll
            std::vector<std::vector<std::vector<int>>> v(p.rolls, std::vector<std::vector<int>>(count));
            for (auto& roll : v)
                for (auto& die : roll)
                    die = {static_cast<int>(rng() % sides), static_cast<int>(rng() % sides)};
            Script whole, perDie;
            for (int r = 0; r < p.rolls; ++r)
                for (int d = 0; d < count; ++d) {
                    whole.values.push_back(v[r][d][0]);
                    if (p.rerollBelow > 0 && v[r][d][0] + 1 <= p.rerollBelow)
                        whole.values.push_back(v[r][d][1]);
                }
            for (int d = 0; d < count; ++d)
                for (int r = 0; r < p.rolls; ++r) {
                    perDie.values.push_back(v[r][d][0]);
                    if (p.rerollBelow > 0 && v[r][d][0] + 1 <= p.rerollBelow)
                        perDie.values.push_back(v[r][d][1]);
                }
            const int want = Total(p, count, whole);
            const int got = EngineLoop(p, count, perDie);
            if (got != want) {
                Check("per-die == whole roll (random)", got, want);
                break;
            }
        }
    }
    // Advantage raises the mean of 2d6 (7 -> about 8.4).
    {
        std::mt19937 rng(1);
        auto die = [&] { return static_cast<int>(rng() % 6); };
        long long plain = 0, adv = 0;
        for (int i = 0; i < 20000; ++i) {
            plain += Total(Make(0, 0, 0), 2, die);
            adv += Total(Make(1, 0, 0), 2, die);
        }
        Check("advantage mean above plain", adv > plain + 20000, 1);
    }

    // Elemental substitution
    Check("fire -> cold", SubstituteType(0x80000 | 3, 2), 0x20000 | 3);
    Check("acid -> electricity", SubstituteType(0x10000, 3), 0x40000);
    Check("crushing unchanged", SubstituteType(0x0, 1), 0x0);
    Check("magic fire unchanged", SubstituteType(0x200000, 2), 0x200000);
    Check("stat 0 unchanged", SubstituteType(0x80000, 0), 0x80000);
    Check("stat 5 unchanged", SubstituteType(0x80000, 5), 0x80000);
    // Penetration
    Check("roll + 10", PenetratedRoll(40, 10), 50);
    Check("used bit kept", PenetratedRoll(0x80 | 40, 10), 0x80 | 50);
    Check("capped at 127", PenetratedRoll(99, 100), 127);
    Check("no penetration", PenetratedRoll(40, 0), 40);
    // Spell failure
    Check("failure 50 - 20", SpellFailure(50, 20, false), 30);
    Check("failure floor 0", SpellFailure(10, 100, false), 0);
    Check("dead magic kept", SpellFailure(100, 100, true), 100);
    // Casting range (Distant / Reach) and Lingering.
    {
        const Point c{1000, 1000};
        const Point t{1320, 1000};  // 20 squares east
        const Point d = DistantTarget(c, t, 200);
        Check("distant 200: half way", d.x, 1160);
        Check("distant 200: same y", d.y, 1000);
        Check("distant 100: unchanged", DistantTarget(c, t, 100).x, 1320);
        Check("distant 50: unchanged", DistantTarget(c, t, 50).x, 1320);
        Check("reach 18 + 2 covers 20 squares", WithinMinRange(c, t, 18) ? 1 : 0, 1);
        Check("reach 17 + 2 does not", WithinMinRange(c, t, 17) ? 1 : 0, 0);
        Check("reach 0: engine only", WithinMinRange(c, c, 0) ? 1 : 0, 0);
        const Lingering one = LingeringOf(1, 0, 1);
        Check("lingering burst: 2 triggers", one.count, 2);
        Check("lingering burst: 1 round apart", one.frequency, 90);
        Check("lingering burst: delayed", one.delayed ? 1 : 0, 1);
        const Lingering cloud = LingeringOf(10, 30, 1);
        Check("lingering cloud: +3 triggers", cloud.count, 13);
        Check("lingering cloud: frequency kept", cloud.frequency, 30);
        Check("lingering 0 rounds: unchanged", LingeringOf(1, 0, 0).count, 1);
    }

    std::printf("%s\n", g_failed ? "damage dice rules: FAILED" : "damage dice rules: ok");
    return g_failed ? 1 : 0;
}
