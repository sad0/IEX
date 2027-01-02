#include "game_over.h"
#include "game_over_logic.h"

#include "callsite_hook.h"
#include "engine_types.h"
#include "hook_points.h"
#include "iex_core.h"
#include "log.h"
#include "lua_api.h"
#include "reg_hook.h"

#include <atomic>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

// Every game over starts in
// CInfGame::ReadyCharacterTerminationSequence(), which returns at once in the multiplayer "other party" mode and when
// the visible area's ARE header has flag 0x10 ("Player1 death does not end the game"), and otherwise locks input and
// readies the DEATHAND movie. Its callers:
//   protagonist sites (hooked here): op13 death, op134 petrification (not in Black Pits), op211 imprisonment, each
//     when the creature is the protagonist, and CScreenWorld::EngineActivated when the protagonist is dead;
//   not hooked: the world screen update (the world map's jumps to it) when CScreenWorld::CheckPartyValidity() finds nobody left
//     (the whole party dead), and the script action that clears the area flags first (a scripted game over).
// The protagonist sites are engine description consts IEX.gameover.site.N (address of the E8). Each is redirected to
// ReadyHook, which reads the mode live (the options screen changes it without a restart) and calls the engine
// function as is (Default), skips it (Never) or calls it with the area flag cleared for the call (Always).
//
// Whole party: CheckPartyValidity looks for a member who is not dead (0x800), frozen (0x2000) or imprisoned; one
// turned to stone counts as remaining. In Never Ends stone members must not (a petrified protagonist with everybody else
// dead would never end). The function is inlined in the Windows build, so the hook is on its one call per member,
// CGameObjectArray::GetShare (const IEX.gameover.partySite): a non-zero result makes the engine pass that member over.

namespace iex {

namespace {

using Word = std::uintptr_t;
using ReadyFn = void (*)(Word game);
using GetShareFn = std::uint8_t (*)(std::int32_t id, Word* object, std::uint8_t flag);

namespace go = gameover;

constexpr const char* kReady = "_ZN8CInfGame33ReadyCharacterTerminationSequenceEv";
constexpr const char* kGetShare = "_ZN16CGameObjectArray8GetShareEiPP11CGameObjectb";
constexpr const char* kGetProfileInt = "_Z22BGGetPrivateProfileIntPKcS0_i";
constexpr int kMaxSites = 16;

ReadyFn g_ready = nullptr;
GetShareFn g_getShare = nullptr;
std::atomic<int> g_mode{go::kDefault};
bool g_installed = false;
int g_sites = 0;
std::uint32_t g_offAreas = 0, g_offVisible = 0, g_offFlags = 0;
std::uint32_t g_offDerived = 0, g_offTemp = 0, g_offAllowList = 0, g_offState = 0;
std::string g_why;

Word Sym(const char* name)
{
    const std::uint32_t rva = engineTypes.Symbol(name);
    return rva ? EngineImageBase() + rva : 0;
}

bool Field(const char* type, const char* field, std::uint32_t& offset)
{
    const TypeDesc* t = engineTypes.Get(type);
    return t && t->Find(field, offset);
}

// The visible area's ARE flags word, or nullptr.
std::uint32_t* AreaFlags(Word game)
{
    if (!game)
        return nullptr;
    std::uint8_t visible = 0;
    std::memcpy(&visible, reinterpret_cast<const void*>(game + g_offVisible), 1);
    if (visible >= 12)
        return nullptr;
    Word area = 0;
    std::memcpy(&area, reinterpret_cast<const void*>(game + g_offAreas + visible * sizeof(Word)), sizeof(Word));
    return area ? reinterpret_cast<std::uint32_t*>(area + g_offFlags) : nullptr;
}

void ReadyHook(Word game)
{
    std::uint32_t* flags = AreaFlags(game);
    switch (go::Decide(static_cast<go::Mode>(g_mode.load()), flags ? *flags : 0)) {
    case go::Action::Skip:
        return;
    case go::Action::CallIgnoringArea: {
        const std::uint32_t saved = *flags;
        *flags = saved & ~go::kAreaNoGameOver;
        g_ready(game);
        *flags = saved;
        return;
    }
    default:
        g_ready(game);
    }
}

// Windows calls it with two arguments (no flag): the extra register is passed on and ignored there.
std::uint8_t PartyMemberHook(std::int32_t id, Word* object, std::uint8_t flag)
{
    const std::uint8_t result = g_getShare(id, object, flag);
    if (result != 0 || !*object)
        return result;
    std::int32_t allowList = 0;
    std::uint32_t state = 0;
    std::memcpy(&allowList, reinterpret_cast<const void*>(*object + g_offAllowList), sizeof(allowList));
    const Word stats = *object + (allowList ? g_offDerived : g_offTemp);  // the block the engine's own test reads
    std::memcpy(&state, reinterpret_cast<const void*>(stats + g_offState), sizeof(state));
    return go::CountsAsLost(static_cast<go::Mode>(g_mode.load()), state) ? 3 : result;  // 3 = no such object
}

int Setting(std::string& reason)
{
    if (const char* v = std::getenv("IEX_PROTAGONIST_DEATH"); v && *v) {
        reason = std::string("IEX_PROTAGONIST_DEATH=") + v;
        return go::Clamp(std::atoi(v));
    }
    using GetIntFn = int (*)(const char*, const char*, int);
    const auto getInt = reinterpret_cast<GetIntFn>(Sym(kGetProfileInt));
    const int mode = getInt ? go::Clamp(getInt("IEX", "Protagonist Death", 0)) : go::kDefault;
    reason = "Baldur.lua 'Protagonist Death' = " + std::to_string(mode) + (mode == go::kDefault ? " (default)" : "");
    return mode;
}

bool Install(std::string& why)
{
    const Word fn = Sym(kReady);
    if (!fn) {
        why = "CInfGame::ReadyCharacterTerminationSequence missing in the engine description";
        return false;
    }
    if (!Field("CInfGame", "m_gameAreas", g_offAreas) || !Field("CInfGame", "m_visibleArea", g_offVisible) ||
        !Field("CAreaFileHeader", "m_areaFlags", g_offFlags)) {
        why = "CInfGame::m_gameAreas / m_visibleArea or CAreaFileHeader::m_areaFlags missing in the engine description";
        return false;
    }
    const Word getShare = Sym(kGetShare);
    if (!getShare || !Field("CGameSprite", "m_derivedStats", g_offDerived) ||
        !Field("CGameSprite", "m_tempStats", g_offTemp) ||
        !Field("CGameSprite", "m_bAllowEffectListCall", g_offAllowList) ||
        !Field("CDerivedStats", "m_generalState", g_offState)) {
        why = "CGameObjectArray::GetShare or a CGameSprite state field missing in the engine description";
        return false;
    }
    std::uint64_t partyRva = 0;
    if (!engineTypes.Const("IEX.gameover.partySite", partyRva) || !partyRva) {
        why = "no party check call site in the engine description (IEX.gameover.partySite)";
        return false;
    }
    const Word partySite = EngineImageBase() + static_cast<Word>(partyRva);
    if (CallTarget(partySite) != getShare) {
        why = "the party check call site does not call GetShare (other build or another patch)";
        return false;
    }
    std::vector<Word> sites;
    for (int i = 0; i < kMaxSites; ++i) {
        std::uint64_t rva = 0;
        if (!engineTypes.Const(("IEX.gameover.site." + std::to_string(i)).c_str(), rva) || !rva)
            break;
        const Word site = EngineImageBase() + static_cast<Word>(rva);
        if (CallTarget(site) != fn) {
            why = "call site " + std::to_string(i) +
                  " does not call ReadyCharacterTerminationSequence (other build or another patch)";
            return false;
        }
        sites.push_back(site);
    }
    if (sites.empty()) {
        why = "no protagonist-death call site in the engine description (IEX.gameover.site.N)";
        return false;
    }
    g_ready = reinterpret_cast<ReadyFn>(fn);
    g_getShare = reinterpret_cast<GetShareFn>(getShare);
    // first: Never Ends without it could leave the player stuck
    if (!HookCallSite(partySite, getShare, reinterpret_cast<const void*>(&PartyMemberHook))) {
        why = "code write failed at the party check call site";
        return false;
    }
    for (Word site : sites) {
        if (!HookCallSite(site, fn, reinterpret_cast<const void*>(&ReadyHook))) {
            why = "code write failed at a ReadyCharacterTerminationSequence call site";
            return g_sites > 0;  // the sites already hooked stay hooked (Default calls the engine function)
        }
        ++g_sites;
    }
    return true;
}

const char* ModeName(int mode)
{
    return mode == go::kNever ? "never ends the game" : mode == go::kAlways ? "always ends the game" : "default";
}

// The hooks are installed whatever the mode, so that the options screen can change it in game.
void StartNow()
{
    std::string reason;
    g_mode = Setting(reason);
    std::string why;
    g_installed = Install(why);
    g_why = why;
    if (g_installed)
        Log("Protagonist death: %s (%s), %d call sites", ModeName(g_mode), reason.c_str(), g_sites);
    else
        Log("Protagonist death: not installed: %s", why.c_str());
    hp::MarkInstalled(hp::kProtagonistDeath, g_installed, g_sites, g_installed ? nullptr : g_why.c_str());
}

// IEX_ProtagonistDeath([mode]) -> {installed, mode, sites, why}
int LuaGameOver(lua_State* L)
{
    if (lua.type(L, 1) == LUA_TNUMBER) {
        const int mode = go::Clamp(static_cast<int>(lua.tointegerx(L, 1, nullptr)));
        if (mode != g_mode)
            Log("Protagonist death: %s (options)", ModeName(mode));
        g_mode = mode;
    }
    lua.createtable(L, 0, 4);
    lua.pushboolean(L, g_installed ? 1 : 0);
    lua.setfield(L, -2, "installed");
    lua.pushinteger(L, g_mode);
    lua.setfield(L, -2, "mode");
    lua.pushinteger(L, g_sites);
    lua.setfield(L, -2, "sites");
    if (!g_why.empty()) {
        lua.pushstring(L, g_why.c_str());
        lua.setfield(L, -2, "why");
    }
    return 1;
}

} // namespace

void OpenLuaGameOver(lua_State* L)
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
    lua.setfield(L, -2, "protagonistDeath");
    lua.settop(L, -2);
    lua.pushcclosure(L, LuaGameOver, 0);
    lua.setglobal(L, "IEX_ProtagonistDeath");
}

} // namespace iex
