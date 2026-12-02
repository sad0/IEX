// Unit test of the cumulative caster level logic (src/core/caster_level_logic.h), no game needed:
//   bash tools/casterlevel/run_unit.sh
// The engine's op191 ApplyEffect is simulated as the 2.7.3 binaries do it (Linux 0x1a7ff0): parameter 2 = 0 sets
// the mage bonus, 1 the cleric bonus, to parameter 1 as a signed byte; anything else does nothing; returns 1.

#include "caster_level_logic.h"

#include <cstdint>
#include <cstdio>
#include <cstring>
#include <vector>

namespace cl = iex::casterlevel;

namespace {

int g_failures = 0;
int g_checks = 0;

void Check(bool ok, const char* what)
{
    ++g_checks;
    if (!ok) {
        ++g_failures;
        std::printf("FAIL: %s\n", what);
    }
}

constexpr std::size_t kSpriteSize = 0x5388;  // CGameSprite, Windows (the larger build)

struct Effect {
    std::uint8_t bytes[0x158] = {};
    Effect(std::int32_t param1, std::uint32_t param2)
    {
        std::memcpy(bytes + cl::kEffAmount, &param1, 4);
        std::memcpy(bytes + cl::kEffParam2, &param2, 4);
    }
    std::uintptr_t Address() { return reinterpret_cast<std::uintptr_t>(bytes); }
};

std::uintptr_t EngineApply(std::uintptr_t effect, std::uintptr_t sprite)
{
    std::int32_t amount;
    std::uint32_t param2;
    std::memcpy(&amount, reinterpret_cast<const void*>(effect + cl::kEffAmount), 4);
    std::memcpy(&param2, reinterpret_cast<const void*>(effect + cl::kEffParam2), 4);
    const auto value = static_cast<std::int16_t>(static_cast<std::int8_t>(amount & 0xff));
    if (param2 == 0)
        std::memcpy(reinterpret_cast<void*>(sprite + cl::kMageBonus), &value, 2);
    else if (param2 == 1)
        std::memcpy(reinterpret_cast<void*>(sprite + cl::kClericBonus), &value, 2);
    return 1;
}

struct Sprite {
    std::vector<std::uint8_t> bytes = std::vector<std::uint8_t>(kSpriteSize);
    std::uintptr_t Address() { return reinterpret_cast<std::uintptr_t>(bytes.data()); }
    std::int16_t Stat(std::uint32_t offset) const
    {
        std::int16_t v;
        std::memcpy(&v, bytes.data() + offset, 2);
        return v;
    }
    std::int16_t Mage() const { return Stat(cl::kMageBonus); }
    std::int16_t Cleric() const { return Stat(cl::kClericBonus); }
    // CDerivedStats::Reload at the start of each effect pass.
    void NewPass() { std::memset(bytes.data(), 0, bytes.size()); }
    bool OnlyStatsTouched() const
    {
        for (std::size_t i = 0; i < bytes.size(); ++i) {
            if (i >= cl::kMageBonus && i < cl::kClericBonus + 2)
                continue;
            if (bytes[i])
                return false;
        }
        return true;
    }
};

// One effect pass with the given effects, vanilla (engine only) or cumulative.
Sprite Pass(std::vector<Effect> effects, bool cumulative)
{
    Sprite s;
    s.NewPass();
    for (Effect& e : effects) {
        const std::uintptr_t r = cumulative ? cl::ApplyCumulative(e.Address(), s.Address(), EngineApply)
                                            : EngineApply(e.Address(), s.Address());
        Check(r == 1, "ApplyEffect result kept (1)");
    }
    return s;
}

void TestCombine()
{
    Check(cl::Combine(0, 3) == 3, "Combine 0 + 3");
    Check(cl::Combine(2, -1) == 1, "Combine 2 + -1");
    Check(cl::Combine(-5, -3) == -8, "Combine -5 + -3");
    Check(cl::Combine(32760, 100) == 32767, "Combine clamps high");
    Check(cl::Combine(-32760, -100) == -32768, "Combine clamps low");
}

void TestVanillaVsCumulative()
{
    // Vanilla: the last one wins.
    Sprite v = Pass({Effect(1, 0), Effect(1, 0)}, false);
    Check(v.Mage() == 1, "vanilla: two +1 mage give +1");
    v = Pass({Effect(3, 1), Effect(-1, 1)}, false);
    Check(v.Cleric() == -1, "vanilla: +3 then -1 cleric give -1");

    // Cumulative: they add up.
    Sprite c = Pass({Effect(1, 0), Effect(1, 0)}, true);
    Check(c.Mage() == 2, "cumulative: two +1 mage give +2");
    Check(c.Cleric() == 0, "cumulative: mage effects leave cleric alone");
    c = Pass({Effect(3, 1), Effect(-1, 1)}, true);
    Check(c.Cleric() == 2, "cumulative: +3 and -1 cleric give +2");
    Check(c.Mage() == 0, "cumulative: cleric effects leave mage alone");
    c = Pass({Effect(2, 0), Effect(4, 1), Effect(1, 0), Effect(-1, 1)}, true);
    Check(c.Mage() == 3 && c.Cleric() == 3, "cumulative: mixed mage / cleric");
    Check(c.OnlyStatsTouched(), "cumulative: no other sprite byte written");

    // Single effect: same as vanilla.
    Check(Pass({Effect(5, 0)}, true).Mage() == Pass({Effect(5, 0)}, false).Mage(), "one effect: same as vanilla");

    // Parameter 1 is a signed byte, as in the engine (200 = -56, 0x105 = 5).
    c = Pass({Effect(200, 0), Effect(0x105, 0)}, true);
    Check(c.Mage() == -51, "cumulative: signed byte values (-56 + 5)");

    // Other parameter 2 values: nothing.
    c = Pass({Effect(1, 0), Effect(7, 2), Effect(7, 0xFFFFFFFF)}, true);
    Check(c.Mage() == 1 && c.Cleric() == 0 && c.OnlyStatsTouched(), "cumulative: parameter 2 > 1 does nothing");

    // The sum does not build up over passes (Reload resets the stats).
    Sprite s;
    for (int pass = 0; pass < 5; ++pass) {
        s.NewPass();
        Effect a(1, 0), b(2, 0);
        cl::ApplyCumulative(a.Address(), s.Address(), EngineApply);
        cl::ApplyCumulative(b.Address(), s.Address(), EngineApply);
    }
    Check(s.Mage() == 3, "cumulative: same total on every pass");
}

void TestEngineShape()
{
    // Code shaped like the engine function: mov word [rsi + 0x11f4], ax ... mov word [rsi + 0x11f6], ax ... ret.
    const std::uint8_t good[] = {0x8b, 0x47, 0x20, 0x85, 0xc0, 0x75, 0x0c, 0x0f, 0xbe, 0x47, 0x1c, 0x66, 0x89,
                                 0x86, 0xf4, 0x11, 0x00, 0x00, 0xeb, 0x0e, 0x83, 0xf8, 0x01, 0x75, 0x09, 0x0f,
                                 0xbe, 0x47, 0x1c, 0x66, 0x89, 0x86, 0xf6, 0x11, 0x00, 0x00, 0xb8, 0x01, 0x00,
                                 0x00, 0x00, 0xc3};
    Check(cl::EngineShape(good, sizeof(good)), "shape: both displacements found");
    std::uint8_t onlyMage[sizeof(good)];
    std::memcpy(onlyMage, good, sizeof(good));
    onlyMage[32] = 0xf8;  // 0x11f6 -> 0x11f8
    Check(!cl::EngineShape(onlyMage, sizeof(onlyMage)), "shape: missing cleric displacement refused");
    const std::uint8_t other[16] = {0x48, 0x89, 0x5c, 0x24, 0x08, 0xe8, 0x00, 0x00, 0x00, 0x00, 0xc3};
    Check(!cl::EngineShape(other, sizeof(other)), "shape: unrelated code refused");
}

void TestProbeMatches()
{
    Check(cl::ProbeMatches(-3, 0, -3, 0, false), "probe: mage -3");
    Check(cl::ProbeMatches(200, 1, 0, -56, false), "probe: cleric signed byte");
    Check(cl::ProbeMatches(0x105, 0, 5, 0, false), "probe: low byte only");
    Check(cl::ProbeMatches(7, 2, 0, 0, false), "probe: parameter 2 = 2 does nothing");
    Check(!cl::ProbeMatches(-3, 0, -3, 0, true), "probe: other bytes changed refused");
    Check(!cl::ProbeMatches(-3, 0, 0, -3, false), "probe: wrong stat refused");
    Check(!cl::ProbeMatches(200, 1, 0, 200, false), "probe: unsigned byte refused");
    Check(!cl::ProbeMatches(7, 2, 7, 0, false), "probe: parameter 2 = 2 writing refused");
    // A function that already adds (another patch): its probe on a zeroed sprite looks the same, but the install
    // also checks the slot against the engine symbol (Linux) before probing.
}

} // namespace

int main()
{
    TestCombine();
    TestVanillaVsCumulative();
    TestEngineShape();
    TestProbeMatches();
    std::printf("%d checks, %d failures\n", g_checks, g_failures);
    return g_failures ? 1 : 0;
}
