#include "summon_limit.h"
#include "summon_limit_logic.h"

#include "callsite_hook.h"
#include "engine_types.h"
#include "hook_points.h"
#include "iex_core.h"
#include "log.h"
#include "lua_api.h"
#include "reg_hook.h"

#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

// Source: the 2.7.3 binaries. The party summon limit is
// data: CRuleTables::GetSummonLimit(CString row) returns SUMMLIMT.2DA [row, LIMIT] (vanilla NORMAL 5, CELESTIAL 1).
// CGameEffectSummon::ApplyEffect (op67) and CGameEffectRandomSummon::ApplyEffect (op127 / op331) compare
// CInfGame::GetNumSummoned() with GetSummonLimit("NORMAL") (and the deva count with "CELESTIAL") when the summoner is
// a party member or a puppet (simulacrum, projected image), and refuse with FEEDBACK_TOOMANYSUMMONED. GetSummonLimit
// has 6 direct calls on each build, all in those two functions (Linux 0x1ddbb9 0x1ddc0b 0x1de8de 0x1de937 0x1dffc6
// 0x1e0035, Windows 0x1bdd91 0x1bde79 0x1be730 0x1be80a 0x1c85d7 0x1c86c0; engine description consts
// IEX.summon.site.N). Every one is redirected to LimitHook, which reads the row name, calls the engine function
// unchanged and lifts the NORMAL row (Unlimited Summons) and / or the CELESTIAL row (Unlimited Celestial Summons),
// two independent options. GetNumSummoned itself is left alone: SPLPROT.2DA stat 0x115 (party summon
// count) still sees the real number.
//
// ABI: the CString row is passed by address on both builds (Linux: rsi, Itanium non-trivial class, caller destroys;
// Windows: rdx, MSVC by-value object passed through a pointer, the callee destroys it). The hook reads the char* the
// CString holds before forwarding both registers untouched, so the engine function still owns the destruction.

namespace iex {

namespace {

using Word = std::uintptr_t;
using GetLimitFn = int (*)(Word rules, Word row);

namespace sl = summonlimit;

constexpr const char* kGetSummonLimit = "_ZNK11CRuleTables14GetSummonLimitE7CString";
constexpr const char* kGetProfileInt = "_Z22BGGetPrivateProfileIntPKcS0_i";
constexpr int kMaxSites = 16;

GetLimitFn g_getLimit = nullptr;
bool g_installed = false;
bool g_normal = false;     // Unlimited Summons wanted
bool g_celestial = false;  // Unlimited Celestial Summons wanted
int g_sites = 0;
std::string g_why;

Word Sym(const char* name)
{
    const std::uint32_t rva = engineTypes.Symbol(name);
    return rva ? EngineImageBase() + rva : 0;
}

int LimitHook(Word rules, Word row)
{
    const char* name = row ? *reinterpret_cast<const char* const*>(row) : nullptr;
    // the row is read before the engine function runs: on Windows it destroys the CString
    const int lifted = sl::Limit(name, 0, g_normal, g_celestial);
    const int engine = g_getLimit(rules, row);
    return lifted == sl::kUnlimited ? lifted : engine;
}

// One option: environment variable `env` (0 / 1) first, else Baldur.lua [IEX] `key` (default 0).
bool Wanted(const char* env, const char* key, std::string& reason)
{
    if (const char* v = std::getenv(env); v && *v) {
        reason = std::string(env) + "=" + v;
        return std::strcmp(v, "0") != 0;
    }
    using GetIntFn = int (*)(const char*, const char*, int);
    const auto getInt = reinterpret_cast<GetIntFn>(Sym(kGetProfileInt));
    const bool on = getInt ? getInt("IEX", key, 0) != 0 : false;
    reason = std::string("Baldur.lua '") + key + "' = " + (on ? "1" : "0 (default)");
    return on;
}

bool Install(std::string& why)
{
    const Word fn = Sym(kGetSummonLimit);
    if (!fn) {
        why = "CRuleTables::GetSummonLimit missing in the engine description";
        return false;
    }
    std::vector<Word> sites;
    for (int i = 0; i < kMaxSites; ++i) {
        std::uint64_t rva = 0;
        if (!engineTypes.Const(("IEX.summon.site." + std::to_string(i)).c_str(), rva) || !rva)
            break;
        const Word site = EngineImageBase() + static_cast<Word>(rva);
        if (CallTarget(site) != fn) {
            why = "call site " + std::to_string(i) + " does not call GetSummonLimit (other build or another patch)";
            return false;
        }
        sites.push_back(site);
    }
    if (sites.empty()) {
        why = "no GetSummonLimit call site in the engine description (IEX.summon.site.N)";
        return false;
    }
    g_getLimit = reinterpret_cast<GetLimitFn>(fn);
    for (Word site : sites) {
        if (!HookCallSite(site, fn, reinterpret_cast<const void*>(&LimitHook))) {
            why = "code write failed at a GetSummonLimit call site";
            return g_sites > 0;  // the sites already hooked stay hooked (they only call the engine function)
        }
        ++g_sites;
    }
    return true;
}

void StartNow()
{
    std::string normalWhy, celestialWhy;
    g_normal = Wanted("IEX_UNLIMITED_SUMMONS", "Unlimited Summons", normalWhy);
    g_celestial = Wanted("IEX_UNLIMITED_CELESTIAL_SUMMONS", "Unlimited Celestial Summons", celestialWhy);
    const std::string settings = normalWhy + ", " + celestialWhy;
    if (!g_normal && !g_celestial) {
        g_why = "off (" + settings + ")";
        Log("Unlimited summons: off (%s): SUMMLIMT.2DA limits party summons", settings.c_str());
        hp::MarkInstalled(hp::kUnlimitedSummons, false, 0, g_why.c_str());
        hp::MarkInstalled(hp::kUnlimitedCelestialSummons, false, 0, g_why.c_str());
        return;
    }
    std::string why;
    g_installed = Install(why);
    g_why = why;
    if (g_installed)
        Log("Unlimited summons: on (%s): SUMMLIMT.2DA NORMAL row %s, CELESTIAL row %s (%d call sites)%s%s",
            settings.c_str(), g_normal ? "lifted" : "kept", g_celestial ? "lifted" : "kept", g_sites,
            why.empty() ? "" : "; ", why.c_str());
    else
        Log("Unlimited summons: not installed: %s", why.c_str());
    const char* off = g_installed ? "option off" : g_why.c_str();
    hp::MarkInstalled(hp::kUnlimitedSummons, g_installed && g_normal, g_normal ? g_sites : 0,
                      g_installed && g_normal ? nullptr : off);
    hp::MarkInstalled(hp::kUnlimitedCelestialSummons, g_installed && g_celestial, g_celestial ? g_sites : 0,
                      g_installed && g_celestial ? nullptr : off);
}

// IEX_SummonLimit() -> {installed, normal, celestial, sites, why}
int LuaSummonLimit(lua_State* L)
{
    lua.createtable(L, 0, 5);
    lua.pushboolean(L, g_installed ? 1 : 0);
    lua.setfield(L, -2, "installed");
    lua.pushboolean(L, g_installed && g_normal ? 1 : 0);
    lua.setfield(L, -2, "normal");
    lua.pushboolean(L, g_installed && g_celestial ? 1 : 0);
    lua.setfield(L, -2, "celestial");
    lua.pushinteger(L, g_sites);
    lua.setfield(L, -2, "sites");
    if (!g_why.empty()) {
        lua.pushstring(L, g_why.c_str());
        lua.setfield(L, -2, "why");
    }
    return 1;
}

} // namespace

// Baldur.lua is read once the engine's Lua state is ready, before any game code summons anything.
void OpenLuaSummonLimit(lua_State* L)
{
    static bool done = false;
    if (!done) {
        done = true;
        StartNow();
    }
    lua.getglobal(L, "IEX_Features");
    if (lua.type(L, -1) != LUA_TTABLE) {
        lua.settop(L, -2);
        lua.createtable(L, 0, 4);
        lua.pushvalue(L, -1);
        lua.setglobal(L, "IEX_Features");
    }
    lua.pushboolean(L, g_installed && g_normal ? 1 : 0);
    lua.setfield(L, -2, "unlimitedSummons");
    lua.pushboolean(L, g_installed && g_celestial ? 1 : 0);
    lua.setfield(L, -2, "unlimitedCelestialSummons");
    lua.settop(L, -2);
    lua.pushcclosure(L, LuaSummonLimit, 0);
    lua.setglobal(L, "IEX_SummonLimit");
}

} // namespace iex
