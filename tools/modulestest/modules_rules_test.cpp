// Host test of src/core/modules_rules.h: override/EEex_Modules.lua switch lines (as Infinity UI++ patches them and
// as IEX writes them) and the Scale module's UI size.
#include "modules_rules.h"

#include <cstdio>
#include <string>

using namespace iex::modules;

static int failures = 0;
#define CHECK(cond)                                                     \
    do {                                                                \
        if (!(cond)) {                                                  \
            std::printf("FAIL %s:%d %s\n", __FILE__, __LINE__, #cond);  \
            ++failures;                                                 \
        }                                                               \
    } while (0)

static bool Line(const char* text, const char* name, bool value)
{
    std::string n;
    bool v = !value;
    return ParseModuleLine(text, n, v) && n == name && v == value;
}

static bool NotLine(const char* text)
{
    std::string n;
    bool v = false;
    return !ParseModuleLine(text, n, v);
}

int main()
{
    // IEX's own file and Infinity UI++'s REPLACE_TEXTUALLY result (tab, spaces around =, comma)
    CHECK(Line("\t[\"B3Scale\"] = false,", "B3Scale", false));
    CHECK(Line("\t[\"B3Scale\"] = true,", "B3Scale", true));
    CHECK(Line("  ['B3Invis']=true", "B3Invis", true));
    CHECK(Line("EEex_Modules.B3Invis = true", "B3Invis", true));
    CHECK(Line("EEex_Modules[\"B3Hotkey\"] = true -- on", "B3Hotkey", true));
    CHECK(Line("B3Timer = false;", "B3Timer", false));
    CHECK(NotLine("-- [\"B3Scale\"] = true,"));
    CHECK(NotLine("local switches = {"));
    CHECK(NotLine("EEex_Modules = EEex_Modules or {}"));
    CHECK(NotLine("\t[\"B3Scale\"] = maybe,"));
    CHECK(NotLine("for name, on in pairs(switches) do"));

    std::uint16_t w = 0, h = 0;
    // 1920 x 1080 window, engine 'Scale UI' on: 1365 x 768
    CHECK(!UiScaleTarget(ScaleMode::Engine, 0, 1920, 1080, 1365, 768, w, h));
    CHECK(UiScaleTarget(ScaleMode::Percent, 0, 1920, 1080, 1365, 768, w, h) && h == 768 && w == 1365);
    CHECK(UiScaleTarget(ScaleMode::Percent, 1, 1920, 1080, 1365, 768, w, h) && h == 1080 && w == 1920);
    CHECK(UiScaleTarget(ScaleMode::Percent, 0.5, 1920, 1080, 1365, 768, w, h) && h == 924 && w == 1643);  // 16:9 exactly (1365 / 768 gave 1642)
    CHECK(UiScaleTarget(ScaleMode::Percent, 7, 1920, 1080, 1365, 768, w, h) && h == 1080);  // clamped to 1
    // the same window with 'Scale UI' off (engine 1920 x 1080): same scale
    CHECK(UiScaleTarget(ScaleMode::Percent, 0, 1920, 1080, 1920, 1080, w, h) && h == 768 && w == 1365);
    // width mode: Infinity UI++'s 1365 + 82 x setting
    CHECK(UiScaleTarget(ScaleMode::Width, 1365 + 82 * 5, 1920, 1080, 1365, 768, w, h) && w == 1775 && h == 998);
    CHECK(UiScaleTarget(ScaleMode::Width, 4000, 1920, 1080, 1365, 768, w, h) && w == 1920 && h == 1080);
    CHECK(UiScaleTarget(ScaleMode::Width, 100, 1920, 1080, 1365, 768, w, h) && w == 1365 && h == 768);
    // 4:3 and a window smaller than the scaled UI (800 x 600): the UI stays between 600 and 768 high
    CHECK(UiScaleTarget(ScaleMode::Percent, 0, 1024, 768, 1024, 768, w, h) && h == 768 && w == 1024);
    CHECK(UiScaleTarget(ScaleMode::Percent, 1, 800, 600, 1024, 768, w, h) && h == 600 && w == 800);
    // 5:4 (engine 1024 x 819): scaled height 819
    CHECK(UiScaleTarget(ScaleMode::Percent, 0, 1280, 1024, 1024, 819, w, h) && h == 819);
    CHECK(UiScaleTarget(ScaleMode::Percent, 1, 1280, 1024, 1024, 819, w, h) && h == 1024 && w == 1280);
    // Wine window 1920 x 1058 (engine 1393 x 768, width truncated): 100 % is the drawable size, not 1919 wide
    CHECK(UiScaleTarget(ScaleMode::Percent, 1, 1920, 1058, 1393, 768, w, h) && h == 1058 && w == 1920);
    CHECK(UiScaleTarget(ScaleMode::Percent, 0, 1920, 1058, 1393, 768, w, h) && h == 768 && w == 1393);
    // 3840 x 2160 at 50 %
    CHECK(UiScaleTarget(ScaleMode::Percent, 0.5, 3840, 2160, 1365, 768, w, h) && h == 1464);

    if (failures == 0)
        std::printf("modules_rules: all checks passed\n");
    return failures == 0 ? 0 : 1;
}
