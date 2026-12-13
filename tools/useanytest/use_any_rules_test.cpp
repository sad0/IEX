// Host test of the Use Any Item rules (src/core/use_any_item_logic.h).
//   cmake -S . -B build -DIEX_BUILD_TESTS=ON && cmake --build build --target use_any_rules_test && ctest --test-dir build
#include "use_any_item_logic.h"

#include <cstdio>

namespace {

int g_failed = 0;

void Check(const char* what, bool got, bool want)
{
    if (got != want) {
        std::printf("FAIL %s: got %d, want %d\n", what, got ? 1 : 0, want ? 1 : 0);
        ++g_failed;
    }
}

} // namespace

int main()
{
    using namespace iex::useany;
    // NPC Gear: only the flags about who may put the incoming item there.
    Check("equip: flag 2 (only USER may equip) lifted", LiftsFlag(Site::Equip, 2), true);
    Check("equip: flag 6 (USER may not equip) lifted", LiftsFlag(Site::Equip, 6), true);
    Check("equip: flag 1 (USER may not remove) kept", LiftsFlag(Site::Equip, 1), false);
    Check("equip: flag 3 (nobody may remove) kept", LiftsFlag(Site::Equip, 3), false);
    Check("equip: flag 4 (stays equipped) kept", LiftsFlag(Site::Equip, 4), false);
    Check("equip: flags 5 / 7 are backpack flags", LiftsFlag(Site::Equip, 5) || LiftsFlag(Site::Equip, 7), false);
    Check("equip: no row (0) kept", LiftsFlag(Site::Equip, 0), false);
    Check("inventory: flag 5 lifted", LiftsFlag(Site::Inventory, 5), true);
    Check("inventory: flag 7 lifted", LiftsFlag(Site::Inventory, 7), true);
    Check("inventory: flag 2 is an equipment flag", LiftsFlag(Site::Inventory, 2), false);
    Check("inventory: flag 3 kept", LiftsFlag(Site::Inventory, 3), false);
    Check("engine compares 16 bits: 0x10002 is 2", LiftsFlag(Site::Equip, 0x10002), true);

    // Item Type Filter.
    Check("param1 0 = engine opcode", IsTypeFilter(302, 0), false);
    Check("param1 2 = armor filter", IsTypeFilter(302, 2), true);
    Check("other opcode never a filter", IsTypeFilter(301, 2), false);
    Check("armor filter grants armor", GrantsType(302, 2, 2, false, 2), true);
    Check("armor filter does not grant swords", GrantsType(302, 2, 2, false, 20), false);
    Check("unfiltered 302 grants nothing by type (stat 191 does it)", GrantsType(302, 0, 2, false, 0), false);
    Check("finished effect grants nothing", GrantsType(302, 20, 0, true, 20), false);
    Check("delayed duration grants nothing yet", GrantsType(302, 20, 3, false, 20), false);
    Check("delayed permanent grants nothing yet", GrantsType(302, 20, 4, false, 20), false);
    Check("delayed equipped grants nothing yet", GrantsType(302, 20, 5, false, 20), false);
    Check("permanent filter grants", GrantsType(302, 20, 1, false, 20), true);
    Check("negative param1 never matches a type", GrantsType(302, -1, 1, false, 0xFFFF), false);

    Check("stat 191 alone", UseAny(1, false, false), true);
    Check("stat 191 with filter on", UseAny(1, true, false), true);
    Check("filter match, option on", UseAny(0, true, true), true);
    Check("filter match, option off", UseAny(0, false, true), false);
    Check("nothing", UseAny(0, true, false), false);

    if (g_failed) {
        std::printf("%d check(s) failed\n", g_failed);
        return 1;
    }
    std::printf("use_any_rules: all checks passed\n");
    return 0;
}
