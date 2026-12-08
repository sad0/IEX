// See op214_lua.h. Engine evidence (our own reverse engineering of the game binaries):
// CGameEffectSecondaryCastList::ApplyEffect (Linux @0x1cf150, Windows @0x1c4260): parameter 2 (m_dWFlags) = 0 with a
// resource loads that 2DA (C2DArray::Load of a missing resource leaves 0 rows), builds a new CGameButtonList (one
// CButtonData per spell: icon = ability memorized icon, name = generic name, ability type = column 1, ability res,
// target type / count, tooltip = generic name, count 1, no count shown), deletes the creature's old list
// (CGameSprite +0x4f00 on Linux, m_pInternalButtonList), stores the new one there and calls
// CInfButtonArray::SetState(0x6f) on CInfGame::m_cButtonArray.
#include "op214_lua.h"

#include "actionbar.h"

#include "engine_types.h"
#include "iex_core.h"
#include "log.h"
#include "lua_api.h"
#include "lua_objects.h"
#include "platform_memory.h"

#include <cstring>
#include <new>
#include <string>
#include <vector>

namespace iex {

namespace {

using Word = std::uintptr_t;

constexpr std::uint32_t kOpSelectSpell = 214;
constexpr std::uint32_t kModeLua = 3;
constexpr std::uint32_t kModeFrom2DA = 0;
constexpr int kStateSelectSpell = 0x6f;
// A resource name no game ships: the engine's 2DA mode then builds an empty list.
constexpr char kNoTable[8] = {'I', 'E', 'X', '#', '2', '1', '4', 0};
// Window of CGameSprite searched for the list pointer the engine replaces (Linux 0x4f00; Windows lays the sprite
// out a little further, 0x18 bytes around there).
constexpr std::uint32_t kListSearchFrom = 0x4c00, kListSearchTo = 0x5400;

constexpr const char* kCopy = "_ZN28CGameEffectSecondaryCastList4CopyEv";               // both builds
constexpr const char* kApply = "_ZN28CGameEffectSecondaryCastList11ApplyEffectEP11CGameSprite";  // both builds
constexpr const char* kAddTail = "_ZN8CPtrList7AddTailEPv";
constexpr const char* kSetState = "_ZN15CInfButtonArray8SetStateEi";

struct Button {
    std::string icon, res;
    std::int32_t name = -1;
    std::int16_t type = 1;
    std::uint8_t targetType = 0, targetCount = 0;
    std::int16_t count = 1;
    bool displayCount = false;
    bool disabled = false;
};

struct Offsets {
    std::uint32_t effectId = 0, flags = 0, res = 0, done = 0;
    std::uint32_t btnSize = 0, icon = 0, name = 0, launcherIcon = 0, launcherName = 0, count = 0, ability = 0,
                  disabled = 0, displayCount = 0;
    std::uint32_t abType = 0, abNum = 0, abAbility = 0, abRes = 0, abTargetType = 0, abTargetCount = 0, abToolTip = 0;
    std::uint32_t chitinGame = 0, gameButtons = 0, lastState = 0;
};

lua_State* g_L = nullptr;
Offsets g_off;
bool g_ready = false, g_tried = false;
Word g_original = 0, g_slot = 0;
std::uint64_t g_applySlot = 0, g_copySlot = 0;
std::uint32_t g_listOffset = 0;  // CGameSprite offset of the offered list, found on the first call
const char* g_refused = "no opcode 214 effect decoded yet";
unsigned long long g_calls = 0, g_buttons = 0;
std::vector<Button> g_pending;
bool g_collecting = false;

template <typename T>
T Read(Word address)
{
    T value;
    std::memcpy(&value, reinterpret_cast<const void*>(address), sizeof(T));
    return value;
}

template <typename T>
void Write(Word address, T value)
{
    std::memcpy(reinterpret_cast<void*>(address), &value, sizeof(T));
}

void WriteResRef(Word address, const std::string& text)
{
    char buffer[8] = {};
    for (std::size_t i = 0; i < 8 && i < text.size(); ++i) {
        const char c = text[i];
        buffer[i] = (c >= 'a' && c <= 'z') ? static_cast<char>(c - 'a' + 'A') : c;  // CResRef keeps upper case
    }
    std::memcpy(reinterpret_cast<void*>(address), buffer, 8);
}

std::uint32_t FieldOffset(const char* type, const char* field)
{
    const TypeDesc* t = engineTypes.Get(type);
    std::uint32_t offset = 0;
    return t && t->Find(field, offset) ? offset : 0;
}

Word EngineSymbol(const char* name)
{
    const std::uint32_t rva = engineTypes.Symbol(name);
    return rva ? EngineImageBase() + rva : 0;
}

// Engine heap: Linux shares libstdc++'s operator new with this library; Windows has its own CRT
// (IEX_OperatorNew in the description).
void* EngineNew(std::size_t size)
{
#if defined(_WIN32)
    const Word fn = EngineSymbol("IEX_OperatorNew");
    return fn ? reinterpret_cast<void* (*)(std::size_t)>(fn)(size) : nullptr;
#else
    return ::operator new(size, std::nothrow);
#endif
}

Word ButtonArray()
{
    const Word chitinPtr = EngineSymbol("g_pBaldurChitin");
    const Word chitin = chitinPtr ? Read<Word>(chitinPtr) : 0;
    const Word game = chitin ? Read<Word>(chitin + g_off.chitinGame) : 0;
    return game ? game + g_off.gameButtons : 0;
}

void LogLimited(const char* what, const char* detail)
{
    static int logged = 0;
    if (logged++ < 8)
        Log("Opcode 214 (Lua): %s%s%s", what, detail ? ": " : "", detail ? detail : "");
}

// Runs IEX_Op214Collect(effect, sprite) (lua/IEX_Op214.lua), which calls IEX_Op214AddButton once per button.
bool CollectButtons(Word effect, Word sprite)
{
    g_pending.clear();
    if (!g_L)
        return false;
    lua_State* L = g_L;
    const int top = lua.gettop(L);
    lua.getglobal(L, "IEX_Op214Collect");
    bool ok = false;
    if (lua.type(L, -1) == LUA_TFUNCTION) {
        PushObject(L, effect, engineTypes.Get("CGameEffect"));
        PushObject(L, sprite, engineTypes.Get("CGameSprite"));
        g_collecting = true;
        if (lua.pcallk(L, 2, 0, 0, 0, nullptr) != 0) {
            const char* err = lua.tolstring(L, -1, nullptr);
            LogLimited("Lua error", err ? err : "(unknown)");
        } else {
            ok = true;
        }
        g_collecting = false;
    } else {
        LogLimited("IEX_Op214Collect missing", nullptr);
    }
    lua.settop(L, top);
    return ok;
}

// Finds the sprite word the engine call replaced (the offered list), the first time.
std::uint32_t FindListOffset(const std::vector<unsigned char>& before, Word sprite)
{
    std::uint32_t found = 0;
    int changed = 0;
    for (std::uint32_t off = kListSearchFrom; off + sizeof(Word) <= kListSearchTo; off += sizeof(Word)) {
        Word old;
        std::memcpy(&old, before.data() + (off - kListSearchFrom), sizeof(Word));
        const Word now = Read<Word>(sprite + off);
        if (now != old) {
            ++changed;
            if (now)
                found = off;
        }
    }
    return changed == 1 ? found : 0;
}

Word NewButton(const Button& b)
{
    void* p = EngineNew(g_off.btnSize);
    if (!p)
        return 0;
    const Word w = reinterpret_cast<Word>(p);
    std::memset(p, 0, g_off.btnSize);
    WriteResRef(w + g_off.icon, b.icon);
    Write<std::int32_t>(w + g_off.name, b.name);
    WriteResRef(w + g_off.launcherIcon, "");
    Write<std::int32_t>(w + g_off.launcherName, -1);
    Write<std::int16_t>(w + g_off.count, b.count);
    const Word ab = w + g_off.ability;
    Write<std::int16_t>(ab + g_off.abType, b.type);
    Write<std::int16_t>(ab + g_off.abNum, -1);
    Write<std::int16_t>(ab + g_off.abAbility, -1);  // as the engine's lists (Bubb's Spell Menu skips other values)
    WriteResRef(ab + g_off.abRes, b.res);
    Write<std::uint8_t>(ab + g_off.abTargetType, b.targetType);
    Write<std::uint8_t>(ab + g_off.abTargetCount, b.targetCount);
    Write<std::int32_t>(ab + g_off.abToolTip, b.name);
    Write<std::uint8_t>(w + g_off.disabled, b.disabled ? 1 : 0);
    Write<std::uint8_t>(w + g_off.displayCount, b.displayCount ? 1 : 0);
    return w;
}

// CGameEffectSecondaryCastList::ApplyEffect(this, sprite) -> BOOL.
Word HookApply(Word effect, Word sprite)
{
    const auto original = reinterpret_cast<Word (*)(Word, Word)>(g_original);
    if (!effect || !sprite || Read<std::uint32_t>(effect + g_off.flags) != kModeLua)
        return original(effect, sprite);
    ++g_calls;
    if (!CollectButtons(effect, sprite)) {
        Write<std::int32_t>(effect + g_off.done, 1);  // never fall back to the "every known wizard spell" list
        return 1;
    }

    // Engine 2DA mode with a missing table: empty list in place, bar in the spell list state.
    char savedRes[8];
    std::memcpy(savedRes, reinterpret_cast<const void*>(effect + g_off.res), 8);
    std::vector<unsigned char> before;
    if (!g_listOffset) {
        before.resize(kListSearchTo - kListSearchFrom);
        std::memcpy(before.data(), reinterpret_cast<const void*>(sprite + kListSearchFrom), before.size());
    }
    Write<std::uint32_t>(effect + g_off.flags, kModeFrom2DA);
    std::memcpy(reinterpret_cast<void*>(effect + g_off.res), kNoTable, 8);
    // The engine's SetState(0x6f) would run the action bar listeners on the empty list (Bubb's Spell Menu reads the
    // list then and keeps it): hold them until the buttons are in.
    HoldActionbarStateEvents(true);
    const Word result = original(effect, sprite);
    HoldActionbarStateEvents(false);
    Write<std::uint32_t>(effect + g_off.flags, kModeLua);
    std::memcpy(reinterpret_cast<void*>(effect + g_off.res), savedRes, 8);

    if (!g_listOffset) {
        g_listOffset = FindListOffset(before, sprite);
        if (g_listOffset)
            Log("Opcode 214 (Lua): offered list at CGameSprite +0x%x", g_listOffset);
        else
            LogLimited("offered list not found in CGameSprite, buttons dropped", nullptr);
    }
    const Word list = g_listOffset ? Read<Word>(sprite + g_listOffset) : 0;
    const auto addTail = reinterpret_cast<Word (*)(Word, Word)>(EngineSymbol(kAddTail));
    if (list && addTail) {
        for (const Button& b : g_pending) {
            const Word button = NewButton(b);
            if (!button)
                break;
            addTail(list, button);
            ++g_buttons;
        }
    }
    // The list is complete. SetState(0x6f) again (the engine builds the bar buttons from the list in SetState),
    // directly, without the listeners; it makes the spell list its own last state, so the last state the engine
    // call left is put back; then the state listeners run once, on the full list (ActionbarFireState).
    const Word array = ButtonArray();
    const Word setState = EngineSymbol(kSetState);
    if (array && setState) {
        const std::int32_t last = Read<std::int32_t>(array + g_off.lastState);
        reinterpret_cast<void (*)(Word, Word)>(setState)(array, static_cast<Word>(kStateSelectSpell));
        Write<std::int32_t>(array + g_off.lastState, last);
        ActionbarFireState(array);
    }
    g_pending.clear();
    return result;
}

void HookVtable(Word effect)
{
    g_tried = true;
    const Word base = EngineImageBase();
    const Word vptr = Read<Word>(effect);
    const Word copy = EngineSymbol(kCopy);
    if (!vptr || vptr < base) {
        g_refused = "opcode 214 effect without an engine vtable";
    } else if (!copy || Read<Word>(vptr + g_copySlot) != copy) {
        g_refused = "opcode 214 vtable is not CGameEffectSecondaryCastList (Copy slot differs)";
    } else {
        const Word slot = vptr + g_applySlot;
        const Word apply = Read<Word>(slot);
        const Word expected = EngineSymbol(kApply);
        const Word hook = reinterpret_cast<Word>(&HookApply);
        if (!apply || apply < base || (expected && apply != expected)) {
            g_refused = "ApplyEffect slot holds an unexpected function";
        } else if (apply == hook) {
            g_refused = nullptr;
        } else if (platform::PatchCode(reinterpret_cast<void*>(slot), &hook, sizeof(hook))) {
            g_original = apply;
            g_slot = slot;
            g_refused = nullptr;
        } else {
            g_refused = "vtable slot not writable";
        }
    }
    if (g_refused)
        Log("Opcode 214 (Lua): not installed (%s)", g_refused);
    else
        Log("Opcode 214 (Lua): CGameEffectSecondaryCastList::ApplyEffect slot at +0x%llx hooked (function +0x%llx)",
            static_cast<unsigned long long>(g_slot - base), static_cast<unsigned long long>(g_original - base));
}

std::string OptString(lua_State* L, int index)
{
    if (lua.type(L, index) != LUA_TSTRING)
        return std::string();
    const char* s = lua.tolstring(L, index, nullptr);
    return s ? s : "";
}

lua_Integer OptInteger(lua_State* L, int index, lua_Integer fallback)
{
    return lua.type(L, index) == LUA_TNUMBER ? lua.tointegerx(L, index, nullptr) : fallback;
}

// IEX_Op214AddButton(res, icon, name, type, targetType, targetCount, count, displayCount, disabled): one button of
// the list being built (only while IEX_Op214Collect runs).
int LuaAddButton(lua_State* L)
{
    if (!g_collecting)
        return 0;
    Button b;
    b.res = OptString(L, 1);
    if (b.res.empty())
        return 0;
    b.icon = OptString(L, 2);
    b.name = static_cast<std::int32_t>(OptInteger(L, 3, -1));
    b.type = static_cast<std::int16_t>(OptInteger(L, 4, 1));
    b.targetType = static_cast<std::uint8_t>(OptInteger(L, 5, 0));
    b.targetCount = static_cast<std::uint8_t>(OptInteger(L, 6, 0));
    b.count = static_cast<std::int16_t>(OptInteger(L, 7, 1));
    b.displayCount = lua.toboolean(L, 8) != 0;
    b.disabled = lua.toboolean(L, 9) != 0;
    g_pending.push_back(b);
    return 0;
}

bool Available() { return g_ready && (!g_tried || g_original != 0); }

// IEX_Op214Info() -> { ready, hooked, listOffset, calls, buttons, refused }
int LuaInfo(lua_State* L)
{
    lua.createtable(L, 0, 6);
    lua.pushboolean(L, g_ready);
    lua.setfield(L, -2, "ready");
    lua.pushboolean(L, g_original != 0);
    lua.setfield(L, -2, "hooked");
    lua.pushinteger(L, g_listOffset);
    lua.setfield(L, -2, "listOffset");
    lua.pushinteger(L, static_cast<lua_Integer>(g_calls));
    lua.setfield(L, -2, "calls");
    lua.pushinteger(L, static_cast<lua_Integer>(g_buttons));
    lua.setfield(L, -2, "buttons");
    if (g_refused) {
        lua.pushstring(L, g_refused);
        lua.setfield(L, -2, "refused");
    }
    return 1;
}

} // namespace

void NoteOp214Effect(std::uintptr_t effect)
{
    if (effect && g_ready && !g_tried && Read<std::uint32_t>(effect + g_off.effectId) == kOpSelectSpell)
        HookVtable(effect);
}

void OpenLuaOp214(lua_State* L)
{
    g_L = L;
    lua.pushcclosure(L, LuaAddButton, 0);
    lua.setglobal(L, "IEX_Op214AddButton");
    lua.pushcclosure(L, LuaInfo, 0);
    lua.setglobal(L, "IEX_Op214Info");
    lua.getglobal(L, "IEX_Features");
    if (lua.type(L, -1) != LUA_TTABLE) {
        lua.settop(L, -2);
        lua.createtable(L, 0, 4);
        lua.pushvalue(L, -1);
        lua.setglobal(L, "IEX_Features");
    }
    lua.pushboolean(L, Available());
    lua.setfield(L, -2, "op214Lua");
    lua.settop(L, -2);
}

void InstallOp214Lua()
{
    Offsets& o = g_off;
    o.effectId = FieldOffset("CGameEffect", "m_effectId");
    o.flags = FieldOffset("CGameEffect", "m_dWFlags");
    o.res = FieldOffset("CGameEffect", "m_res");
    o.done = FieldOffset("CGameEffect", "m_done");
    const TypeDesc* button = engineTypes.Get("CButtonData");
    o.btnSize = button ? button->size : 0;
    o.icon = FieldOffset("CButtonData", "m_icon");  // 0 is its real offset
    o.name = FieldOffset("CButtonData", "m_name");
    o.launcherIcon = FieldOffset("CButtonData", "m_launcherIcon");
    o.launcherName = FieldOffset("CButtonData", "m_launcherName");
    o.count = FieldOffset("CButtonData", "m_count");
    o.ability = FieldOffset("CButtonData", "m_abilityId");
    o.disabled = FieldOffset("CButtonData", "m_bDisabled");
    o.displayCount = FieldOffset("CButtonData", "m_bDisplayCount");
    o.abType = FieldOffset("CAbilityId", "m_itemType");  // 0 is its real offset
    o.abNum = FieldOffset("CAbilityId", "m_itemNum");
    o.abAbility = FieldOffset("CAbilityId", "m_abilityNum");
    o.abRes = FieldOffset("CAbilityId", "m_res");
    o.abTargetType = FieldOffset("CAbilityId", "m_targetType");
    o.abTargetCount = FieldOffset("CAbilityId", "m_targetCount");
    o.abToolTip = FieldOffset("CAbilityId", "m_toolTip");
    o.chitinGame = FieldOffset("CBaldurChitin", "m_pObjectGame");
    o.gameButtons = FieldOffset("CInfGame", "m_cButtonArray");
    o.lastState = FieldOffset("CInfButtonArray", "m_nLastState");
    g_ready = o.effectId && o.flags && o.res && o.done && o.btnSize >= 0x32 && o.name && o.launcherIcon &&
              o.launcherName && o.count && o.ability && o.disabled && o.displayCount && o.abNum && o.abAbility &&
              o.abRes && o.abTargetType && o.abTargetCount && o.abToolTip && o.chitinGame && o.gameButtons && o.lastState &&
              engineTypes.Const("CGameEffect.vtable.apply", g_applySlot) &&
              engineTypes.Const("CGameEffect.vtable.copy", g_copySlot) && engineTypes.Symbol(kCopy) &&
              engineTypes.Symbol(kAddTail) && engineTypes.Symbol(kSetState) && engineTypes.Symbol("g_pBaldurChitin");
#if defined(_WIN32)
    g_ready = g_ready && engineTypes.Symbol("IEX_OperatorNew");
#endif
    Log("Opcode 214 (Lua): %s", g_ready ? "waiting for the first opcode 214 effect" : "description incomplete, off");
}

} // namespace iex
