#include "xp_cap.h"
#include "xp_cap_rules.h"

#include "callsite_hook.h"
#include "engine_types.h"
#include "hook_points.h"
#include "iex_core.h"
#include "log.h"
#include "lua_api.h"

#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <string>

// Source: the two binaries (BG2EE 2.7.3):
// - GetXPCap: Linux 0x2a0910 (endbr64; push r12; ...), Windows 0x249e40 (mov [rsp+8], rbx; push rdi; sub rsp, 0x40).
//   Its entry is replaced (HookFunctionEntry): every caller, the multiclass call-site hook's own call included,
//   gets 0xFFFFFFFF.
// - SetStartArea2DA: Linux 0x2dc1c0 (8 call sites), Windows 0x28d250 (9 call sites; MSVC did not inline the same
//   callers). Its CString argument is passed on unchanged (Itanium: a pointer to the caller's object; MSVC: the
//   object, destroyed by the engine function).
// - EXPERIENCE_CAP / EXPERIENCE_CAP_BG2: Linux symbols 0xd0b48c / 0xd0b488; Windows 0x65b554 / 0x65b558, the
//   second sscanf target and the second cmovne store of SetStartArea2DA (0x28d2cf, 0x28d36a).

namespace iex {

namespace {

using Word = std::uintptr_t;

constexpr const char* kGetXPCap = "_ZNK11CRuleTables8GetXPCapERK13CAIObjectType";
constexpr const char* kSetStartArea = "_ZN8CInfGame15SetStartArea2DAE7CString";
constexpr const char* kCap = "_ZN11CGameSprite14EXPERIENCE_CAPE";
constexpr const char* kCapBG2 = "_ZN11CGameSprite18EXPERIENCE_CAP_BG2E";
constexpr const char* kGetProfileInt = "_Z22BGGetPrivateProfileIntPKcS0_i";
constexpr std::uint64_t kGetXPCapPrologues[] = {
    0x89495441fa1e0ff3ull,  // Linux: endbr64; push r12; mov ...
    0x83485708245c8948ull,  // Windows: mov [rsp + 8], rbx; push rdi; sub rsp, ...
};

bool g_installed = false;
int g_sites = 0;
std::string g_why;
Word g_setStartArea = 0;
Word g_cap = 0, g_capBG2 = 0;

Word Sym(const char* name)
{
    const std::uint32_t rva = engineTypes.Symbol(name);
    return rva ? EngineImageBase() + rva : 0;
}

std::uint32_t NoCap(Word /*rules*/, Word /*type*/)
{
    return xpcap::kNoCap;
}

void LiftCampaignCaps()
{
    for (Word at : {g_cap, g_capBG2})
        if (at)
            std::memcpy(reinterpret_cast<void*>(at), &xpcap::kNoCap, sizeof(xpcap::kNoCap));
}

void HookSetStartArea(Word game, Word table)
{
    reinterpret_cast<void (*)(Word, Word)>(g_setStartArea)(game, table);
    LiftCampaignCaps();
}

Word CallTarget(Word site)
{
    if (*reinterpret_cast<const std::uint8_t*>(site) != 0xE8)
        return 0;
    std::int32_t rel;
    std::memcpy(&rel, reinterpret_cast<const void*>(site + 1), sizeof(rel));
    return site + 5 + static_cast<Word>(static_cast<std::intptr_t>(rel));
}

bool Wanted(const char*& reason)
{
    const char* env = std::getenv("IEX_REMOVE_XP_CAP");
    reason = (env && *env) ? " (IEX_REMOVE_XP_CAP)" : " (Baldur.lua IEX / Remove XP Cap, default 0)";
    using GetIntFn = int (*)(const char*, const char*, int);
    const auto getInt = reinterpret_cast<GetIntFn>(Sym(kGetProfileInt));
    return xpcap::Wanted(env, getInt ? getInt("IEX", "Remove XP Cap", 0) : 0);
}

bool Install(std::string& why)
{
    const Word getXPCap = Sym(kGetXPCap);
    const Word setStartArea = Sym(kSetStartArea);
    g_cap = Sym(kCap);
    g_capBG2 = Sym(kCapBG2);
    if (!getXPCap || !setStartArea || !g_cap || !g_capBG2) {
        why = "GetXPCap, SetStartArea2DA or the EXPERIENCE_CAP globals missing in the engine description";
        return false;
    }
    std::uint64_t prologue = 0;
    for (std::uint64_t p : kGetXPCapPrologues)
        if (FunctionEntryIntact(getXPCap, p))
            prologue = p;
    if (!prologue) {
        why = "GetXPCap does not start as expected (other build, or patched by another mod)";
        return false;
    }
    // The campaign caps first: a game that is already loaded gets them now, later ones from each SetStartArea2DA.
    for (std::uint32_t s : engineTypes.CallSitesOf(kSetStartArea)) {
        const Word site = EngineImageBase() + s;
        const Word target = CallTarget(site);
        if (!target || (g_setStartArea && target != g_setStartArea))
            continue;
        if (HookCallSite(site, target, reinterpret_cast<const void*>(&HookSetStartArea))) {
            g_setStartArea = target;
            ++g_sites;
        }
    }
    if (!g_sites) {
        why = "no SetStartArea2DA call site could be hooked";
        return false;
    }
    if (!HookFunctionEntry(getXPCap, prologue, reinterpret_cast<const void*>(&NoCap))) {
        why = "GetXPCap entry write failed";
        return false;
    }
    LiftCampaignCaps();
    return true;
}

void StartNow()
{
    const char* reason = "";
    if (!Wanted(reason)) {
        g_why = std::string("off") + reason;
        Log("Remove XP Cap: off%s: XPCAP.2DA and the campaign's START_XP_CAP apply", reason);
        hp::MarkInstalled(hp::kRemoveXPCap, false, 0, g_why.c_str());
        return;
    }
    std::string why;
    g_installed = Install(why);
    g_why = g_installed ? std::string("on") + reason : why;
    if (g_installed)
        Log("Remove XP Cap: on%s: no XP cap for any class (%d SetStartArea2DA call sites)", reason, g_sites);
    else
        Log("Remove XP Cap: not installed: %s", why.c_str());
    hp::MarkInstalled(hp::kRemoveXPCap, g_installed, g_sites, g_installed ? nullptr : g_why.c_str());
}

// IEX_XPCap() -> {installed, sites, why}
int LuaXPCap(lua_State* L)
{
    lua.createtable(L, 0, 3);
    lua.pushboolean(L, g_installed ? 1 : 0);
    lua.setfield(L, -2, "installed");
    lua.pushinteger(L, g_sites);
    lua.setfield(L, -2, "sites");
    if (!g_why.empty()) {
        lua.pushstring(L, g_why.c_str());
        lua.setfield(L, -2, "why");
    }
    return 1;
}

} // namespace

bool XPCapRemoved()
{
    return g_installed;
}

// Baldur.lua is read once the engine's Lua state is ready, before any game starts or loads.
void OpenLuaXPCap(lua_State* L)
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
    lua.pushboolean(L, g_installed ? 1 : 0);
    lua.setfield(L, -2, "removeXPCap");
    lua.settop(L, -2);
    lua.pushcclosure(L, LuaXPCap, 0);
    lua.setglobal(L, "IEX_XPCap");
}

} // namespace iex
