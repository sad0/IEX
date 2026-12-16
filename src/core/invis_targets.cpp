// See invis_targets.h.
#include "invis_targets.h"

#include "callsite_hook.h"
#include "engine_types.h"
#include "iex_core.h"
#include "log.h"
#include "lua_api.h"
#include "platform_memory.h"

#include <cstdint>
#include <cstring>
#include <string>

namespace iex {

namespace {

using Word = std::uintptr_t;

constexpr const char* kIsOver = "_ZN11CGameSprite6IsOverERK6CPoint";
constexpr const char* kIsOverSlot = "IEX_VtSlot_SpriteIsOver";
constexpr const char* kMarkerRender = "_ZN13CObjectMarker6RenderEP9CGameAreaP8CVidMode";
constexpr const char* kRenderMarkers = "_ZN11CGameSprite13RenderMarkersEP8CVidMode";
constexpr const char* kRenderHealthBar = "_ZN11CGameSprite15RenderHealthBarEP8CVidMode";
// CObjectMarker::Render is 277 bytes on Linux; its calls are looked for in this range.
constexpr std::size_t kMarkerScan = 0x200;
constexpr std::uint32_t kStateInvisible = 0x10;
constexpr std::uint8_t kEaControlCutoff = 15;
constexpr std::uint8_t kObjectTypeSprite = 0x31;

struct Offsets {
    std::uint32_t derived = 0, temp = 0, allowEffectList = 0, invisible = 0, typeAI = 0, enemyAlly = 0,
                  objectType = 0;
    bool ok = false;
} g_off;

bool g_on = false;          // IEX_SetInvisTargets
Word g_isOver = 0;          // original CGameSprite::IsOver
Word g_renderMarkers = 0, g_renderHealthBar = 0;
int g_slotHooked = 0, g_markerSites = 0;
std::string g_why = "not installed";

std::uint32_t Field(const char* type, const char* field)
{
    const TypeDesc* t = engineTypes.Get(type);
    std::uint32_t offset = 0;
    return t && t->Find(field, offset) ? offset : 0;
}

bool LoadOffsets()
{
    g_off.derived = Field("CGameSprite", "m_derivedStats");
    g_off.temp = Field("CGameSprite", "m_tempStats");
    g_off.allowEffectList = Field("CGameSprite", "m_bAllowEffectListCall");
    g_off.invisible = Field("CGameSprite", "m_bInvisible");
    g_off.typeAI = Field("CGameObject", "m_typeAI");
    g_off.enemyAlly = Field("CAIObjectType", "m_EnemyAlly");
    g_off.objectType = Field("CGameObject", "m_objectType");
    g_off.ok = g_off.derived && g_off.temp && g_off.allowEffectList && g_off.invisible && g_off.typeAI &&
               g_off.enemyAlly && g_off.objectType;
    return g_off.ok;
}

template <typename T>
T Read(Word at)
{
    T v;
    std::memcpy(&v, reinterpret_cast<const void*>(at), sizeof(v));
    return v;
}

std::int32_t Rel32(Word at) { return Read<std::int32_t>(at); }

// Lifts STATE_INVISIBLE from the creature's active stats while it lives, when the engine would hide the creature
// from the cursor / its markers and a selected party member sees invisible.
class Reveal {
public:
    explicit Reveal(Word sprite)
    {
        if (!g_on || !sprite || !g_off.ok)
            return;
        if (Read<std::uint8_t>(sprite + g_off.objectType) != kObjectTypeSprite)
            return;
        if (Read<std::uint8_t>(sprite + g_off.typeAI + g_off.enemyAlly) <= kEaControlCutoff)
            return;
        if (!Read<std::uint8_t>(sprite + g_off.invisible))
            return;
        const Word stats =
            sprite + (Read<std::int32_t>(sprite + g_off.allowEffectList) ? g_off.derived : g_off.temp);
        const std::uint32_t state = Read<std::uint32_t>(stats);
        if (!(state & kStateInvisible))
            return;
        const std::uint32_t lifted = state & ~kStateInvisible;
        std::memcpy(reinterpret_cast<void*>(stats), &lifted, sizeof(lifted));
        stats_ = stats;
    }
    ~Reveal()
    {
        if (!stats_)
            return;
        // the call may have changed other bits: only ours is put back
        const std::uint32_t state = Read<std::uint32_t>(stats_) | kStateInvisible;
        std::memcpy(reinterpret_cast<void*>(stats_), &state, sizeof(state));
    }
    Reveal(const Reveal&) = delete;
    Reveal& operator=(const Reveal&) = delete;

private:
    Word stats_ = 0;
};

Word HookIsOver(Word sprite, Word point)
{
    Reveal reveal(sprite);
    return reinterpret_cast<Word (*)(Word, Word)>(g_isOver)(sprite, point);
}

Word HookRenderMarkers(Word sprite, Word vid)
{
    Reveal reveal(sprite);
    return reinterpret_cast<Word (*)(Word, Word)>(g_renderMarkers)(sprite, vid);
}

Word HookRenderHealthBar(Word sprite, Word vid)
{
    Reveal reveal(sprite);
    return reinterpret_cast<Word (*)(Word, Word)>(g_renderHealthBar)(sprite, vid);
}

// IEX_SetInvisTargets(on) -> bool: the module tells whether a selected party member sees invisible. Returns true
// when at least the cursor hook is installed.
int LuaSet(lua_State* L)
{
    g_on = lua.toboolean(L, 1) != 0;
    lua.pushboolean(L, g_isOver != 0);
    return 1;
}

// IEX_InvisTargetsInfo() -> { available, why, isOver, markerSites, on }
int LuaInfo(lua_State* L)
{
    lua.createtable(L, 0, 5);
    lua.pushboolean(L, g_isOver != 0);
    lua.setfield(L, -2, "available");
    lua.pushstring(L, g_why.c_str());
    lua.setfield(L, -2, "why");
    lua.pushboolean(L, g_slotHooked != 0);
    lua.setfield(L, -2, "isOver");
    lua.pushinteger(L, g_markerSites);
    lua.setfield(L, -2, "markerSites");
    lua.pushboolean(L, g_on);
    lua.setfield(L, -2, "on");
    return 1;
}

} // namespace

void OpenLuaInvisTargets(lua_State* L)
{
    lua.pushcclosure(L, LuaSet, 0);
    lua.setglobal(L, "IEX_SetInvisTargets");
    lua.pushcclosure(L, LuaInfo, 0);
    lua.setglobal(L, "IEX_InvisTargetsInfo");
}

void InstallInvisTargetHooks()
{
    if (!LoadOffsets()) {
        g_why = "engine description lacks a CGameSprite field (m_bInvisible...)";
        Log("Invisible targets: %s", g_why.c_str());
        return;
    }
    const Word base = EngineImageBase();
    const std::uint32_t isOverRva = engineTypes.Symbol(kIsOver), slotRva = engineTypes.Symbol(kIsOverSlot);
    if (isOverRva && slotRva) {
        const Word slot = base + slotRva;
        const Word current = Read<Word>(slot);
        const Word replacement = reinterpret_cast<Word>(&HookIsOver);
        if (current != base + isOverRva) {
            Log("Invisible targets: IsOver slot holds %p, expected %p: cursor hook skipped",
                reinterpret_cast<void*>(current), reinterpret_cast<void*>(base + isOverRva));
        } else if (platform::PatchCode(reinterpret_cast<void*>(slot), &replacement, sizeof(replacement))) {
            g_isOver = current;
            g_slotHooked = 1;
        }
    }
    if (!g_isOver) {
        g_why = "CGameSprite::IsOver slot not found";
        Log("Invisible targets: %s", g_why.c_str());
        return;
    }
    const std::uint32_t markerRva = engineTypes.Symbol(kMarkerRender);
    const std::uint32_t markersRva = engineTypes.Symbol(kRenderMarkers);
    const std::uint32_t healthRva = engineTypes.Symbol(kRenderHealthBar);
    if (markerRva && markersRva && healthRva) {
        const Word fn = base + markerRva, markers = base + markersRva, health = base + healthRva;
        for (Word p = fn; p + 5 <= fn + kMarkerScan; ++p) {
            if (*reinterpret_cast<const std::uint8_t*>(p) != 0xE8)
                continue;
            const Word target = p + 5 + static_cast<std::intptr_t>(Rel32(p + 1));
            if (target == markers &&
                HookCallSite(p, markers, reinterpret_cast<const void*>(&HookRenderMarkers))) {
                g_renderMarkers = markers;
                ++g_markerSites;
            } else if (target == health &&
                       HookCallSite(p, health, reinterpret_cast<const void*>(&HookRenderHealthBar))) {
                g_renderHealthBar = health;
                ++g_markerSites;
            }
        }
    }
    g_why.clear();
    Log("Invisible targets: cursor hook on, %d marker call sites", g_markerSites);
}

} // namespace iex
