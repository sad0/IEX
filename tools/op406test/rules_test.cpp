// Host test of the opcode 406 / 407 decisions (src/core/op406_407_rules.h).
//   cmake -S . -B build -DIEX_BUILD_TESTS=ON && cmake --build build --target op406_rules_test && ctest --test-dir build
#include "op406_407_rules.h"

#include <cstdio>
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

} // namespace

int main()
{
    using namespace iex;
    // 407: which removals queue a cast.
    Check("407 on a creature in an area", op407::QueuesSpell(407, "MEUNSTUC", true, true), 1);
    Check("other opcode", op407::QueuesSpell(406, "MEUNSTUC", true, true), 0);
    Check("no resource", op407::QueuesSpell(407, "", true, true), 0);
    Check("not a creature", op407::QueuesSpell(407, "MEUNSTUC", false, true), 0);
    Check("not in an area (character import)", op407::QueuesSpell(407, "MEUNSTUC", true, false), 0);
    Check("caster level kept", op407::CastLevel(12), 12);
    Check("caster level 0 -> 1", op407::CastLevel(0), 1);
    Check("caster level -3 -> 1", op407::CastLevel(-3), 1);

    // 407 loop guard: 2 casts per (creature, spell, tick) here.
    op407::Limiter limit(2);
    Check("1st cast", limit.Allow(1, "MEGHOWST", 100), 1);
    Check("2nd cast same tick", limit.Allow(1, "MEGHOWST", 100), 1);
    Check("3rd cast same tick dropped", limit.Allow(1, "MEGHOWST", 100), 0);
    Check("other spell same tick", limit.Allow(1, "MEGHOWLK", 100), 1);
    Check("other creature same tick", limit.Allow(2, "MEGHOWST", 100), 1);
    Check("next tick allowed again", limit.Allow(1, "MEGHOWST", 101), 1);
    // A loop of two spells over 1000 ticks: never more than 2 casts per tick each.
    op407::Limiter loop(4);
    int casts = 0;
    for (int tick = 0; tick < 1000; ++tick)
        for (int i = 0; i < 50; ++i)
            casts += loop.Allow(7, i % 2 ? "MEGHOWLK" : "MEGHOWST", tick) ? 1 : 0;
    Check("runaway loop bounded (4 per spell per tick)", casts, 1000 * 8);

    // 406 modes.
    Check("406 p2=0 flies", op406::Flies(0), 1);
    Check("406 p2=1 nothing", op406::Flies(1), 0);
    Check("406 p2=2 nothing", op406::Flies(2), 0);

    // 406 draw order: front list 1,2(flyer),3,4 -> 1,3,4,2.
    using A = op406::DrawQueue::Action;
    op406::DrawQueue q;
    Check("1 drawn", static_cast<int>(q.OnRender(1, false, 4)), static_cast<int>(A::Draw));
    Check("2 kept", static_cast<int>(q.OnRender(2, true, 4)), static_cast<int>(A::Skip));
    Check("3 drawn", static_cast<int>(q.OnRender(3, false, 4)), static_cast<int>(A::Draw));
    Check("4 drawn then kept ones", static_cast<int>(q.OnRender(4, false, 4)), static_cast<int>(A::DrawThenFlush));
    std::vector<std::int32_t> kept = q.Take();
    Check("one kept", static_cast<long long>(kept.size()), 1);
    Check("kept is 2", kept.empty() ? -1 : kept[0], 2);
    Check("queue empty after flush", q.Empty(), 1);
    // The flyer is the last creature: flush at once.
    Check("last flyer flushes", static_cast<int>(q.OnRender(9, true, 9)), static_cast<int>(A::FlushNow));
    Check("flush holds it", static_cast<long long>(q.Take().size()), 1);
    // Two flyers, the second last.
    q.OnRender(5, true, 6);
    Check("2nd flyer last", static_cast<int>(q.OnRender(6, true, 6)), static_cast<int>(A::FlushNow));
    Check("both kept", static_cast<long long>(q.Take().size()), 2);
    // A pass that never reached its last creature: the next pass drops the stale entry, no double draw.
    q.OnRender(2, true, 4);                  // pass 1: kept, then the pass ends early
    q.OnRender(2, true, 4);                  // pass 2: same id again
    Check("stale entry dropped", static_cast<long long>(q.Take().size()), 1);
    // Ground creatures only: nothing kept, never a flush.
    Check("no flyer: plain draw", static_cast<int>(q.OnRender(4, false, 4)), static_cast<int>(A::Draw));

    if (g_failed)
        std::printf("%d check(s) failed\n", g_failed);
    else
        std::printf("op406/407 rules: all checks passed\n");
    return g_failed ? 1 : 0;
}
