#include "caster_level.h"
#include "caster_level_logic.h"

#include "engine_types.h"
#include "hook_points.h"
#include "iex_core.h"
#include "log.h"
#include "lua_api.h"
#include "platform_memory.h"

#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

// Source: the 2.7.3 binaries only (docs/CLEAN_ROOM.md). CGameEffectCastingLevelBonus::ApplyEffect, Linux 0x1a7ff0
// (58 bytes, no call): parameter 2 = 0 -> word [sprite + 0x11f4] = (signed char)parameter 1, = 1 -> word
// [sprite + 0x11f6], else nothing; returns 1. CDerivedStats::Reload sets both stats to 0 on each effect pass.
//
// The Windows build has no symbol for the class, so its vtable is found the same way on both builds: from the first
// opcode 191 effect the engine decodes (CGameEffect::DecodeEffect call sites, effects.cpp). It cannot be built
// earlier: when the engine Lua state is ready (dimmInit, inside CBaldurChitin::Init) there is no CInfGame yet, and
// DecodeEffect reads it (g_pBaldurChitin->m_pObjectGame) for every effect. The function in its ApplyEffect slot must
// write both displacements (bytes) and, run on a zeroed sprite, must do exactly what is described above (probe);
// otherwise nothing is patched and IEX.log says why. Effects of a loaded save are applied once by the engine's own
// function until the first opcode 191 is decoded; the stats are rebuilt on every effect pass, so the next pass sums.

namespace iex {

namespace {

using Word = std::uintptr_t;
using ApplyFn = Word (*)(Word effect, Word sprite);

namespace cl = casterlevel;

constexpr const char* kApplySymbol = "_ZN28CGameEffectCastingLevelBonus11ApplyEffectEP11CGameSprite";
constexpr const char* kGetProfileInt = "_Z22BGGetPrivateProfileIntPKcS0_i";
constexpr std::uint16_t kOpcode = 191;

ApplyFn g_original = nullptr;
bool g_installed = false;
bool g_pending = false;      // wanted, waiting for the first decoded opcode 191 effect
std::uint32_t g_opcodeOffset = 0;
std::string g_why;

template <typename T>
T Read(Word address)
{
    T v;
    std::memcpy(&v, reinterpret_cast<const void*>(address), sizeof(T));
    return v;
}

template <typename T>
void Write(Word address, T v)
{
    std::memcpy(reinterpret_cast<void*>(address), &v, sizeof(T));
}

Word Sym(const char* name)
{
    const std::uint32_t rva = engineTypes.Symbol(name);
    return rva ? EngineImageBase() + rva : 0;
}

// The vtable slot: keep the stat, let the engine set it, then store the sum.
Word CumulativeApply(Word effect, Word sprite)
{
    return cl::ApplyCumulative(effect, sprite, g_original);
}

// Runs the engine function on a zeroed sprite-sized buffer for a few parameter pairs.
bool Probe(ApplyFn fn, Word effect, std::uint32_t spriteSize, std::string& why)
{
    struct Case {
        std::int32_t param1;
        std::uint32_t param2;
    };
    // -3 (negative), 200 (a signed byte: -56), 0x105 (only the low byte: 5), parameter 2 = 2 (nothing).
    const Case cases[] = {{-3, 0}, {200, 1}, {0x105, 0}, {7, 2}};
    std::vector<std::uint8_t> sprite(spriteSize);
    const std::int32_t savedAmount = Read<std::int32_t>(effect + cl::kEffAmount);
    const std::uint32_t savedParam2 = Read<std::uint32_t>(effect + cl::kEffParam2);
    bool ok = true;
    for (const Case& c : cases) {
        std::memset(sprite.data(), 0, sprite.size());
        Write(effect + cl::kEffAmount, c.param1);
        Write(effect + cl::kEffParam2, c.param2);
        const Word base = reinterpret_cast<Word>(sprite.data());
        fn(effect, base);
        const auto mage = Read<std::int16_t>(base + cl::kMageBonus);
        const auto cleric = Read<std::int16_t>(base + cl::kClericBonus);
        bool others = false;
        for (std::size_t i = 0; i < sprite.size() && !others; ++i) {
            if (i >= cl::kMageBonus && i < cl::kClericBonus + 2)
                continue;
            others = sprite[i] != 0;
        }
        if (!cl::ProbeMatches(c.param1, c.param2, mage, cleric, others)) {
            why = "the engine's op191 does not set the casting level bonus as expected (param1 " +
                  std::to_string(c.param1) + ", param2 " + std::to_string(c.param2) + ": mage " +
                  std::to_string(mage) + ", cleric " + std::to_string(cleric) + (others ? ", other bytes changed)" : ")");
            ok = false;
            break;
        }
    }
    Write(effect + cl::kEffAmount, savedAmount);
    Write(effect + cl::kEffParam2, savedParam2);
    return ok;
}

bool Install(Word effect, std::string& why)
{
    std::uint64_t applySlot = 0;
    const TypeDesc* spriteType = engineTypes.Get("CGameSprite");
    if (!engineTypes.Const("CGameEffect.vtable.apply", applySlot) || !spriteType ||
        spriteType->size < cl::kClericBonus + 2) {
        why = "CGameEffect vtable or CGameSprite missing in the engine description";
        return false;
    }
    const Word vtable = Read<Word>(effect);
    const Word slot = vtable + static_cast<Word>(applySlot);
    const Word fn = Read<Word>(slot);

    if (const Word expected = Sym(kApplySymbol); expected && fn != expected) {
        why = "op191 ApplyEffect slot already patched (holds another function)";
        return false;
    }
    if (!fn || !cl::EngineShape(reinterpret_cast<const std::uint8_t*>(fn), cl::kScanBytes)) {
        why = "op191 ApplyEffect does not write the expected CGameSprite offsets (other build?)";
        return false;
    }
    if (!Probe(reinterpret_cast<ApplyFn>(fn), effect, spriteType->size, why))
        return false;

    g_original = reinterpret_cast<ApplyFn>(fn);
    const Word value = reinterpret_cast<Word>(&CumulativeApply);
    if (!platform::PatchCode(reinterpret_cast<void*>(slot), &value, sizeof(value))) {
        why = "code write failed";
        g_original = nullptr;
        return false;
    }
    return true;
}

bool Wanted(const char*& reason)
{
    if (const char* env = std::getenv("IEX_CUMULATIVE_CASTER_LEVEL"); env && *env) {
        reason = " (IEX_CUMULATIVE_CASTER_LEVEL)";
        return std::strcmp(env, "0") != 0;
    }
    reason = " (Baldur.lua IEX / Cumulative Caster Level, default 0)";
    using GetIntFn = int (*)(const char*, const char*, int);
    const auto getInt = reinterpret_cast<GetIntFn>(Sym(kGetProfileInt));
    return getInt ? getInt("IEX", "Cumulative Caster Level", 0) != 0 : false;
}

// Reads the setting; the patch itself waits for the first opcode 191 effect (NoteCasterLevelEffect).
void StartNow()
{
    const char* reason = "";
    if (!Wanted(reason)) {
        g_why = std::string("off") + reason;
        Log("Cumulative caster level: off%s: op191 sets the casting level bonus (the last effect wins)", reason);
        hp::MarkInstalled(hp::kCumulativeCasterLevel, false, 0, g_why.c_str());
        return;
    }
    if (!engineTypes.Get("CGameEffect") ||
        !engineTypes.Get("CGameEffect")->Find("m_effectId", g_opcodeOffset) || !g_opcodeOffset) {
        g_why = "CGameEffect.m_effectId missing in the engine description";
        Log("Cumulative caster level: not installed: %s", g_why.c_str());
        hp::MarkInstalled(hp::kCumulativeCasterLevel, false, 0, g_why.c_str());
        return;
    }
    g_pending = true;
    g_why = "waiting for the first opcode 191 effect";
    Log("Cumulative caster level: waiting for the first opcode 191 effect");
}

void InstallFrom(Word effect)
{
    g_pending = false;
    std::string why;
    g_installed = Install(effect, why);
    g_why = why;
    if (g_installed)
        Log("Cumulative caster level: on (op191 effects add up)");
    else
        Log("Cumulative caster level: not installed: %s", why.c_str());
    hp::MarkInstalled(hp::kCumulativeCasterLevel, g_installed, g_installed ? 1 : 0,
                      g_installed ? nullptr : g_why.c_str());
}

// IEX_CasterLevel() -> {installed, why}
int LuaCasterLevel(lua_State* L)
{
    lua.createtable(L, 0, 2);
    lua.pushboolean(L, g_installed ? 1 : 0);
    lua.setfield(L, -2, "installed");
    if (!g_why.empty()) {
        lua.pushstring(L, g_why.c_str());
        lua.setfield(L, -2, "why");
    }
    return 1;
}

} // namespace

void NoteCasterLevelEffect(std::uintptr_t effect)
{
    if (g_pending && effect && Read<std::uint32_t>(effect + g_opcodeOffset) == kOpcode)
        InstallFrom(effect);
}

// Baldur.lua is read once the engine's Lua state is ready, before any effect pass of a game.
void OpenLuaCasterLevel(lua_State* L)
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
    lua.pushboolean(L, g_installed || g_pending ? 1 : 0);  // pending: installs with the first op191 effect
    lua.setfield(L, -2, "cumulativeCasterLevel");
    lua.settop(L, -2);
    lua.pushcclosure(L, LuaCasterLevel, 0);
    lua.setglobal(L, "IEX_CasterLevel");
}

} // namespace iex
