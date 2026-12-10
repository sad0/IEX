// Host test of the Remove XP Cap option's pure parts (src/core/xp_cap_rules.h) and of the multiclass XP cap with
// "no cap" tables (Tweaks Anthology's -1 values, or the option's engine answer).
#include "multiclass_logic.h"
#include "xp_cap_rules.h"

#include <cstdio>

static int g_fail = 0;
#define CHECK(x) do { if (!(x)) { std::printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #x); ++g_fail; } } while (0)

int main()
{
    using namespace iex;
    // Setting: environment first, then Baldur.lua.
    CHECK(!xpcap::Wanted(nullptr, 0));
    CHECK(xpcap::Wanted(nullptr, 1));
    CHECK(xpcap::Wanted("", 1));
    CHECK(xpcap::Wanted("1", 0));
    CHECK(!xpcap::Wanted("0", 1));
    CHECK(xpcap::Wanted("yes", 0));
    // -1 is the engine's "no cap" once read with "%d" into a DWORD.
    CHECK(static_cast<std::uint32_t>(-1) == xpcap::kNoCap);
    // IEX class, Tweaks Anthology "Remove XP cap": parts' rows -1, START_XP_CAP -1 (engine cap 0xFFFFFFFF).
    using iex::multiclass::XPCapOf;
    const char* const tweaks[] = {"-1", "-1", "-1"};
    CHECK(XPCapOf(nullptr, tweaks, 3, "2950000", xpcap::kNoCap) == xpcap::kNoCap);
    // Rows -1 but the campaign cap kept (8,000,000): the campaign cap.
    CHECK(XPCapOf(nullptr, tweaks, 3, "2950000", 8000000u) == 8000000u);
    // Game rows (8,000,000) with an engine cap of 0xFFFFFFFF: the rows still cap; with the option on,
    // multiclass_rules.cpp's HookGetXPCap returns the engine's answer instead (no cap).
    const char* const game[] = {"8000000", "8000000"};
    CHECK(XPCapOf(nullptr, game, 2, "2950000", xpcap::kNoCap) == 8000000u);
    std::printf(g_fail ? "xp_cap_rules: %d failure(s)\n" : "xp_cap_rules: all passed\n", g_fail);
    return g_fail ? 1 : 0;
}
