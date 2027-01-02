// Host test of the Protagonist Death option (src/core/game_over_logic.h).
//   cmake -S . -B build -DIEX_BUILD_TESTS=ON && cmake --build build --target game_over_rules_test && ctest --test-dir build
#include "game_over_logic.h"

#include <cstdio>

namespace {

int g_failed = 0;

void Check(const char* what, bool ok)
{
    if (!ok) {
        std::printf("FAIL %s\n", what);
        ++g_failed;
    }
}

} // namespace

int main()
{
    using namespace iex::gameover;
    Check("0 is the default", Clamp(0) == kDefault);
    Check("1 is never", Clamp(1) == kNever);
    Check("2 is always", Clamp(2) == kAlways);
    Check("3 reads as the default", Clamp(3) == kDefault);
    Check("-1 reads as the default", Clamp(-1) == kDefault);

    Check("default: the engine decides (normal area)", Decide(kDefault, 0) == Action::Call);
    Check("default: the engine decides (area flag set)", Decide(kDefault, kAreaNoGameOver) == Action::Call);
    Check("never: no game over", Decide(kNever, 0) == Action::Skip);
    Check("never: no game over in a flagged area", Decide(kNever, kAreaNoGameOver) == Action::Skip);
    Check("always: normal area calls the engine as is", Decide(kAlways, 0) == Action::Call);
    Check("always: other area flags do not matter", Decide(kAlways, 0xFFFFFFEFu) == Action::Call);
    Check("always: the area flag is ignored", Decide(kAlways, kAreaNoGameOver) == Action::CallIgnoringArea);
    Check("always: flag among others", Decide(kAlways, 0x13) == Action::CallIgnoringArea);

    Check("never: a stone member is lost", CountsAsLost(kNever, kStateStone));
    Check("never: stone among other states", CountsAsLost(kNever, 0x80000080u));
    Check("never: a healthy member remains", !CountsAsLost(kNever, 0));
    Check("never: other states are the engine's business", !CountsAsLost(kNever, 0xFFFFFF7Fu));
    Check("default: stone is the engine's business", !CountsAsLost(kDefault, kStateStone));
    Check("always: stone is the engine's business", !CountsAsLost(kAlways, kStateStone));

    if (g_failed)
        return 1;
    std::printf("game_over_rules: all passed\n");
    return 0;
}
