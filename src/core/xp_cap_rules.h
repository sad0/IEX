#pragma once

// Remove XP Cap option (xp_cap.cpp, docs/XP_CAP.md): the pure parts, tested on the host
// (tools/xpcaptest/xp_cap_rules_test.cpp).

#include <cstdint>
#include <cstring>

namespace iex::xpcap {

// "No cap": the value the engine stores for -1 in XPCAP.2DA / START_XP_CAP (sscanf "%d" into a DWORD,
// CRuleTables::GetXPCap, CInfGame::SetStartArea2DA), the values Tweaks Anthology's "Remove XP cap" writes.
constexpr std::uint32_t kNoCap = 0xFFFFFFFFu;

// The setting: environment IEX_REMOVE_XP_CAP (any value but "0" = on) takes precedence over Baldur.lua
// [IEX] 'Remove XP Cap' (`ini`, default 0).
inline bool Wanted(const char* env, int ini)
{
    if (env && *env)
        return std::strcmp(env, "0") != 0;
    return ini != 0;
}

} // namespace iex::xpcap
