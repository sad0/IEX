// See ui_scale.h.
#include "ui_scale.h"

#include "callsite_hook.h"
#include "engine_types.h"
#include "events.h"
#include "iex_core.h"
#include "log.h"
#include "lua_api.h"
#include "modules_rules.h"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <string>

namespace iex {

namespace {

using Word = std::uintptr_t;

constexpr const char* kOnResizeWindow = "_ZN7CChitin14OnResizeWindowEii";
constexpr const char* kDrawResetDevice = "_Z15DrawResetDeviceiib";
constexpr const char* kDrawResetDeviceGL = "_Z18DrawResetDevice_GLiib";
constexpr const char* kScreenWidth = "_ZN8CVidMode11SCREENWIDTHE";
constexpr const char* kScreenHeight = "_ZN8CVidMode12SCREENHEIGHTE";
// OnResizeWindow is 677 bytes on Linux; Windows is similar. Its stores and calls are looked for in this range.
constexpr std::size_t kResizeScan = 0x500;

using Mode = modules::ScaleMode;

Mode g_mode = Mode::Engine;
double g_value = 0.0;
Word g_width = 0, g_height = 0;   // CVidMode::SCREENWIDTH / SCREENHEIGHT (std::uint16_t)
Word g_drawReset = 0;             // the function OnResizeWindow calls (DrawResetDevice or its GL body)
Word g_onResize = 0;              // CChitin::OnResizeWindow
std::uint16_t g_engineW = 0, g_engineH = 0;  // the engine's own choice at the last resize
std::string g_why = "not installed";

std::int32_t Rel32(Word at)
{
    std::int32_t v;
    std::memcpy(&v, reinterpret_cast<const void*>(at), sizeof(v));
    return v;
}

std::uint16_t Read16(Word at)
{
    std::uint16_t v;
    std::memcpy(&v, reinterpret_cast<const void*>(at), sizeof(v));
    return v;
}

void Write16(Word at, std::uint16_t v)
{
    std::memcpy(reinterpret_cast<void*>(at), &v, sizeof(v));
}

Word Sym(const char* name)
{
    const std::uint32_t rva = engineTypes.Symbol(name);
    return rva ? EngineImageBase() + rva : 0;
}

// `66 C7 05 disp32 imm16`: mov word ptr [rip+disp32], imm16. The engine's fixed UI sizes tell width from height.
void ScanStores(Word fn, Word& width, Word& height)
{
    for (Word p = fn; p + 9 <= fn + kResizeScan; ++p) {
        const auto* b = reinterpret_cast<const std::uint8_t*>(p);
        if (b[0] != 0x66 || b[1] != 0xC7 || b[2] != 0x05)
            continue;
        const Word target = p + 9 + static_cast<std::intptr_t>(Rel32(p + 3));
        const std::uint16_t imm = Read16(p + 7);
        if ((imm == 1024 || imm == 2730) && !width)
            width = target;
        else if ((imm == 819 || imm == 768) && !height)
            height = target;
    }
}

Word HookDrawReset(Word w, Word h, Word fullscreen)
{
    if (g_width && g_height) {
        g_engineW = Read16(g_width);
        g_engineH = Read16(g_height);
        std::uint16_t nw = 0, nh = 0;
        if (modules::UiScaleTarget(g_mode, g_value, static_cast<int>(w), static_cast<int>(h), g_engineW, g_engineH,
                                   nw, nh)) {
            Write16(g_width, nw);
            Write16(g_height, nh);
        }
    }
    return reinterpret_cast<Word (*)(Word, Word, Word)>(g_drawReset)(w, h, fullscreen);
}

// CChitin::OnResizeWindow(current mode width, height): the engine recomputes the UI size (our hook applies the
// scale), lays the panels out and rebuilds the fonts.
bool Relayout()
{
    if (!g_onResize)
        return false;
    const Word chitinVar = Sym("g_pBaldurChitin");
    const TypeDesc* chitinType = engineTypes.Get("CBaldurChitin");
    const TypeDesc* videoType = engineTypes.Get("CVideo");
    const TypeDesc* modeType = engineTypes.Get("CVidMode");
    std::uint32_t video = 0, current = 0, width = 0, height = 0;
    if (!chitinVar || !chitinType || !videoType || !modeType || !chitinType->Find("cVideo", video) ||
        !videoType->Find("pCurrentMode", current) || !modeType->Find("nWidth", width) ||
        !modeType->Find("nHeight", height))
        return false;
    Word chitin = 0;
    std::memcpy(&chitin, reinterpret_cast<const void*>(chitinVar), sizeof(chitin));
    if (!chitin)
        return false;
    Word mode = 0;
    std::memcpy(&mode, reinterpret_cast<const void*>(chitin + video + current), sizeof(mode));
    if (!mode)
        return false;
    std::int32_t w = 0, h = 0;
    std::memcpy(&w, reinterpret_cast<const void*>(mode + width), sizeof(w));
    std::memcpy(&h, reinterpret_cast<const void*>(mode + height), sizeof(h));
    if (w <= 0 || h <= 0)
        return false;
    reinterpret_cast<void (*)(Word, Word, Word)>(g_onResize)(chitin, static_cast<Word>(w), static_cast<Word>(h));
    DispatchEvent("WindowResized");  // as the hooked callers of OnResizeWindow do (event_hooks.cpp)
    return true;
}

// IEX_UIScale_Set(mode, value [, relayout]) -> bool: mode 'percent' (value 0..1: 0 = the engine's 'Scale UI' size,
// 1 = one UI pixel per screen pixel), 'width' (UI width in UI pixels, height from the aspect ratio), 'engine'
// (the engine's own choice). The size is kept between those two engine sizes. Returns false when the hook is not
// installed. relayout (default true): apply now.
int LuaSet(lua_State* L)
{
    std::size_t len = 0;
    const char* m = lua.tolstring(L, 1, &len);
    const std::string mode = m ? std::string(m, len) : std::string();
    if (mode == "percent") g_mode = Mode::Percent;
    else if (mode == "width") g_mode = Mode::Width;
    else g_mode = Mode::Engine;
    g_value = lua.tonumberx(L, 2, nullptr);
    const bool relayout = lua.gettop(L) < 3 || lua.toboolean(L, 3) != 0;
    const bool ok = g_drawReset && g_width && g_height;
    if (ok && relayout)
        Relayout();
    lua.pushboolean(L, ok);
    return 1;
}

// IEX_UIScale_Get() -> { available, why, mode, value, width, height, engineWidth, engineHeight }
int LuaGet(lua_State* L)
{
    lua.createtable(L, 0, 8);
    lua.pushboolean(L, g_drawReset && g_width && g_height);
    lua.setfield(L, -2, "available");
    lua.pushstring(L, g_why.c_str());
    lua.setfield(L, -2, "why");
    lua.pushstring(L, g_mode == Mode::Percent ? "percent" : g_mode == Mode::Width ? "width" : "engine");
    lua.setfield(L, -2, "mode");
    lua.pushnumber(L, g_value);
    lua.setfield(L, -2, "value");
    if (g_width && g_height) {
        lua.pushinteger(L, Read16(g_width));
        lua.setfield(L, -2, "width");
        lua.pushinteger(L, Read16(g_height));
        lua.setfield(L, -2, "height");
    }
    lua.pushinteger(L, g_engineW);
    lua.setfield(L, -2, "engineWidth");
    lua.pushinteger(L, g_engineH);
    lua.setfield(L, -2, "engineHeight");
    return 1;
}

} // namespace

void OpenLuaUiScale(lua_State* L)
{
    lua.pushcclosure(L, LuaSet, 0);
    lua.setglobal(L, "IEX_UIScale_Set");
    lua.pushcclosure(L, LuaGet, 0);
    lua.setglobal(L, "IEX_UIScale_Get");
}

void InstallUiScaleHook()
{
    const Word resize = Sym(kOnResizeWindow);
    if (!resize) {
        g_why = "no CChitin::OnResizeWindow in the engine description";
        Log("UI scale: %s", g_why.c_str());
        return;
    }
    Word width = 0, height = 0;
    ScanStores(resize, width, height);
    const Word symW = Sym(kScreenWidth), symH = Sym(kScreenHeight);
    if (symW && symH) {
        if ((width && width != symW) || (height && height != symH))
            Log("UI scale: OnResizeWindow stores differ from the SCREENWIDTH / SCREENHEIGHT symbols, symbols used");
        width = symW;
        height = symH;
    }
    if (!width || !height) {
        g_why = "SCREENWIDTH / SCREENHEIGHT not found in OnResizeWindow";
        Log("UI scale: %s", g_why.c_str());
        return;
    }
    // The DrawResetDevice call of OnResizeWindow (or of its GL body, where the wrapper is inlined).
    const Word targets[2] = { Sym(kDrawResetDevice), Sym(kDrawResetDeviceGL) };
    int sites = 0;
    Word callee = 0;
    for (Word p = resize; p + 5 <= resize + kResizeScan; ++p) {
        if (*reinterpret_cast<const std::uint8_t*>(p) != 0xE8)
            continue;
        const Word target = p + 5 + static_cast<std::intptr_t>(Rel32(p + 1));
        if (!target || (target != targets[0] && target != targets[1]))
            continue;
        if (callee && target != callee)
            continue;
        if (HookCallSite(p, target, reinterpret_cast<const void*>(&HookDrawReset))) {
            callee = target;
            ++sites;
        }
    }
    if (!sites) {
        g_why = "no DrawResetDevice call found in OnResizeWindow";
        Log("UI scale: %s", g_why.c_str());
        return;
    }
    g_drawReset = callee;
    g_width = width;
    g_height = height;
    g_onResize = resize;
    g_why.clear();
    Log("UI scale: hook on (%d call site, statics %s)", sites, symW ? "from symbols" : "from OnResizeWindow");
}

} // namespace iex
