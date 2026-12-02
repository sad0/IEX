#pragma once

// Pure helpers of the cumulative caster level feature (caster_level.cpp), kept free of engine and OS code so that
// tools/casterlevel/unit_test.cpp can build and run them on their own.

#include <cstddef>
#include <cstdint>
#include <cstring>

namespace iex::casterlevel {

// CGameSprite offsets of the two stats op191 writes (m_derivedStats at +0x1120, then +0xd4 / +0xd6 inside
// CDerivedStats). Same on both 2.7.3 builds; checked in the engine function's bytes at install.
constexpr std::uint32_t kMageBonus = 0x11f4;    // CASTINGLEVELBONUSMAGE  (op191 parameter 2 = 0)
constexpr std::uint32_t kClericBonus = 0x11f6;  // CASTINGLEVELBONUSCLERIC (op191 parameter 2 = 1)
// CGameEffect offsets (same on both builds, engine description fields m_effectAmount / m_dWFlags).
constexpr std::uint32_t kEffAmount = 0x1c;
constexpr std::uint32_t kEffParam2 = 0x20;
// Bytes of the engine's ApplyEffect searched for the two displacements (the Linux function is 58 bytes).
constexpr std::size_t kScanBytes = 0x60;

// The stat after a cumulative op191: the value it had before the effect plus the one the engine just set
// (parameter 1 as a signed byte), kept in the stat's 16-bit range.
inline std::int16_t Combine(std::int16_t before, std::int16_t setByEngine)
{
    const int sum = static_cast<int>(before) + static_cast<int>(setByEngine);
    if (sum > 32767)
        return 32767;
    if (sum < -32768)
        return -32768;
    return static_cast<std::int16_t>(sum);
}

// The cumulative op191: keeps the stat, runs the engine function `engineApply(effect, sprite)` (which sets it), then
// stores the old value plus the new one in the stat parameter 2 names. Returns what the engine function returned.
template <typename Fn>
std::uintptr_t ApplyCumulative(std::uintptr_t effect, std::uintptr_t sprite, Fn&& engineApply)
{
    auto read16 = [](std::uintptr_t a) {
        std::int16_t v;
        std::memcpy(&v, reinterpret_cast<const void*>(a), sizeof(v));
        return v;
    };
    auto write16 = [](std::uintptr_t a, std::int16_t v) { std::memcpy(reinterpret_cast<void*>(a), &v, sizeof(v)); };
    const std::int16_t mage = read16(sprite + kMageBonus);
    const std::int16_t cleric = read16(sprite + kClericBonus);
    const std::uintptr_t result = engineApply(effect, sprite);
    std::uint32_t param2;
    std::memcpy(&param2, reinterpret_cast<const void*>(effect + kEffParam2), sizeof(param2));
    if (param2 == 0)
        write16(sprite + kMageBonus, Combine(mage, read16(sprite + kMageBonus)));
    else if (param2 == 1)
        write16(sprite + kClericBonus, Combine(cleric, read16(sprite + kClericBonus)));
    return result;
}

// True when `code` holds `disp` as a little-endian 32-bit displacement somewhere in its first `size` bytes.
inline bool HasDisp32(const std::uint8_t* code, std::size_t size, std::uint32_t disp)
{
    std::uint8_t pattern[4];
    for (int i = 0; i < 4; ++i)
        pattern[i] = static_cast<std::uint8_t>(disp >> (8 * i));
    for (std::size_t i = 0; i + 4 <= size; ++i) {
        if (std::memcmp(code + i, pattern, 4) == 0)
            return true;
    }
    return false;
}

// The engine's op191 ApplyEffect shape: it writes both stats at the offsets above.
inline bool EngineShape(const std::uint8_t* code, std::size_t size)
{
    return HasDisp32(code, size, kMageBonus) && HasDisp32(code, size, kClericBonus);
}

// Probe result of the engine function on a zeroed sprite: what it must have done for one (parameter 1,
// parameter 2) pair. `mage` / `cleric` are the two stats afterwards, `othersTouched` whether any other byte of the
// sprite changed. The engine sets the stat named by parameter 2 to parameter 1 as a signed byte and leaves the
// rest alone (other parameter 2 values: nothing).
inline bool ProbeMatches(std::int32_t param1, std::uint32_t param2, std::int16_t mage, std::int16_t cleric,
                         bool othersTouched)
{
    if (othersTouched)
        return false;
    const auto expected = static_cast<std::int16_t>(static_cast<std::int8_t>(param1 & 0xff));
    switch (param2) {
    case 0:
        return mage == expected && cleric == 0;
    case 1:
        return mage == 0 && cleric == expected;
    default:
        return mage == 0 && cleric == 0;
    }
}

} // namespace iex::casterlevel
