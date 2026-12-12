// See damage_listener.h. Source: the 2.7.3 binaries only (docs/CLEAN_ROOM.md): CGameEffectDamage::ApplyEffect, Linux 0x1ec050
// (CGameEffectDamage::ApplyEffect, Linux 2.7.3): the damage lowers m_baseStats.m_hitPoints of the sprite it is
// applied to, writes the final amount back to m_effectAmount and sets m_done = 1 once applied (a call that returns
// before that, e.g. while the source object is locked, applies nothing and is retried by the engine).
#include "damage_listener.h"

#include "engine_types.h"
#include "hook_points.h"
#include "iex_core.h"
#include "log.h"
#include "lua_api.h"
#include "lua_objects.h"
#include "metamagic.h"
#include "platform_memory.h"

#include <cstring>
#include <string>

namespace iex {

namespace {

using Word = std::uintptr_t;

constexpr std::uint16_t kOpDamage = 12;
constexpr const char* kDamageCopy = "_ZN17CGameEffectDamage4CopyEv";               // both builds
constexpr const char* kDamageApply = "_ZN17CGameEffectDamage11ApplyEffectEP11CGameSprite";  // Linux only

lua_State* g_L = nullptr;
bool g_listening = false;   // a Lua listener exists (set by lua/IEX_Damage.lua)
bool g_ready = false;       // description fields found, waiting for the first opcode 12 effect
bool g_tried = false;       // the vtable slot was looked at (hooked or refused)
Word g_original = 0;        // CGameEffectDamage::ApplyEffect
Word g_slot = 0;            // address of the hooked slot
std::uint64_t g_applySlot = 0, g_copySlot = 0;
std::uint32_t g_hpOffset = 0, g_doneOffset = 0, g_opcodeOffset = 0;
const char* g_refused = "no opcode 12 effect decoded yet";
unsigned long long g_calls = 0, g_dispatched = 0;

template <typename T>
T Read(Word address)
{
    T value;
    std::memcpy(&value, reinterpret_cast<const void*>(address), sizeof(T));
    return value;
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

Word ListenApply(Word effect, Word sprite);

// CGameEffectDamage::ApplyEffect(this, sprite) -> int (0: not applied yet).
Word HookApply(Word effect, Word sprite)
{
    const auto original = reinterpret_cast<Word (*)(Word, Word)>(g_original);
    MetaBeforeDamageApply(effect);  // elemental substitution of the caster (metamagic.h), listeners or not
    if (!effect || !sprite)
        return original(effect, sprite);
    // Hook points damageApplyBefore / damageApplyAfter (Skills and Abilities' Cleave): every call, as the mod's own
    // patches at the entry and at the return of the function.
    const auto push = [&](lua_State* L) {
        PushObject(L, effect, engineTypes.Get("CGameEffect"));
        PushObject(L, sprite, engineTypes.Get("CGameSprite"));
        return 2;
    };
    if (hp::Active(hp::kDamageApplyBefore))
        hp::FireVoid(hp::kDamageApplyBefore, push);
    const Word result = g_listening && g_L ? ListenApply(effect, sprite) : original(effect, sprite);
    if (hp::Active(hp::kDamageApplyAfter))
        hp::FireVoid(hp::kDamageApplyAfter, push);
    return result;
}

// The engine call with the "damage dealt" listener (IEX_DamageDealt) around it.
Word ListenApply(Word effect, Word sprite)
{
    const auto original = reinterpret_cast<Word (*)(Word, Word)>(g_original);
    ++g_calls;
    const std::int16_t hpBefore = Read<std::int16_t>(sprite + g_hpOffset);
    const std::int32_t doneBefore = Read<std::int32_t>(effect + g_doneOffset);
    const Word result = original(effect, sprite);
    if (doneBefore != 0 || Read<std::int32_t>(effect + g_doneOffset) == 0)
        return result;  // not applied by this call
    const std::int16_t hpAfter = Read<std::int16_t>(sprite + g_hpOffset);
    lua_State* L = g_L;
    const int top = lua.gettop(L);
    lua.getglobal(L, "IEX_DamageDealt");
    if (lua.type(L, -1) == LUA_TFUNCTION) {
        ++g_dispatched;
        PushObject(L, effect, engineTypes.Get("CGameEffect"));
        PushObject(L, sprite, engineTypes.Get("CGameSprite"));
        lua.pushinteger(L, hpBefore);
        lua.pushinteger(L, hpAfter);
        if (lua.pcallk(L, 4, 0, 0, 0, nullptr) != 0) {
            static int logged = 0;
            const char* err = lua.tolstring(L, -1, nullptr);
            if (logged++ < 5)
                Log("Lua error in IEX_DamageDealt: %s", err ? err : "(unknown)");
        }
    }
    lua.settop(L, top);
    return result;
}

// The first decoded opcode 12 effect: checks that its vtable is CGameEffectDamage's (Copy slot) and replaces the
// ApplyEffect slot.
void HookVtable(Word effect)
{
    g_tried = true;
    const Word base = EngineImageBase();
    const Word vptr = Read<Word>(effect);
    const Word copy = EngineSymbol(kDamageCopy);
    if (!vptr || vptr < base) {
        g_refused = "opcode 12 effect without an engine vtable";
    } else if (!copy || Read<Word>(vptr + g_copySlot) != copy) {
        g_refused = "opcode 12 vtable is not CGameEffectDamage (Copy slot differs)";
    } else {
        const Word slot = vptr + g_applySlot;
        const Word apply = Read<Word>(slot);
        const Word expected = EngineSymbol(kDamageApply);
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
        Log("Damage listener: not installed (%s)", g_refused);
    else
        Log("Damage listener: CGameEffectDamage::ApplyEffect slot at +0x%llx hooked (function +0x%llx)",
            static_cast<unsigned long long>(g_slot - base), static_cast<unsigned long long>(g_original - base));
}

// IEX_SetDamageListening(on) -> available (false: this build cannot run damage listeners).
int LuaSetListening(lua_State* L)
{
    g_listening = lua.toboolean(L, 1) != 0;
    lua.pushboolean(L, g_ready && (!g_tried || g_original != 0));
    return 1;
}

// IEX_DamageListenerInfo() -> { ready, hooked, listening, calls, dispatched, refused }
int LuaInfo(lua_State* L)
{
    lua.createtable(L, 0, 6);
    lua.pushboolean(L, g_ready);
    lua.setfield(L, -2, "ready");
    lua.pushboolean(L, g_original != 0);
    lua.setfield(L, -2, "hooked");
    lua.pushboolean(L, g_listening);
    lua.setfield(L, -2, "listening");
    lua.pushinteger(L, static_cast<lua_Integer>(g_calls));
    lua.setfield(L, -2, "calls");
    lua.pushinteger(L, static_cast<lua_Integer>(g_dispatched));
    lua.setfield(L, -2, "dispatched");
    if (g_refused) {
        lua.pushstring(L, g_refused);
        lua.setfield(L, -2, "refused");
    }
    return 1;
}

// damageApplyBefore / damageApplyAfter: the ApplyEffect slot is hooked by the first opcode 12 effect (HookVtable);
// the points only need that hook (installed already, or still to come).
bool InstDamageApply(std::string& why, Word, Word)
{
    if (!g_ready || (g_tried && !g_original)) {
        why = g_refused ? g_refused : "damage effect description incomplete";
        return false;
    }
    return true;
}

bool AvDamageApply() { return g_ready && (!g_tried || g_original != 0); }

} // namespace

void NoteNewEffect(std::uintptr_t effect)
{
    if (effect && g_ready && !g_tried && Read<std::uint32_t>(effect + g_opcodeOffset) == kOpDamage)
        HookVtable(effect);
}

void OpenLuaDamageListener(lua_State* L)
{
    g_L = L;
    lua.pushcclosure(L, LuaSetListening, 0);
    lua.setglobal(L, "IEX_SetDamageListening");
    lua.pushcclosure(L, LuaInfo, 0);
    lua.setglobal(L, "IEX_DamageListenerInfo");
    lua.getglobal(L, "IEX_Features");
    if (lua.type(L, -1) != LUA_TTABLE) {
        lua.settop(L, -2);
        lua.createtable(L, 0, 4);
        lua.pushvalue(L, -1);
        lua.setglobal(L, "IEX_Features");
    }
    lua.pushboolean(L, g_ready && (!g_tried || g_original != 0));
    lua.setfield(L, -2, "damageListener");
    lua.settop(L, -2);
}

void InstallDamageListener()
{
    const std::uint32_t baseStats = FieldOffset("CGameSprite", "m_baseStats");
    const std::uint32_t hp = FieldOffset("CCreatureFileHeader", "m_hitPoints");
    g_doneOffset = FieldOffset("CGameEffect", "m_done");
    g_opcodeOffset = FieldOffset("CGameEffect", "m_effectId");
    g_hpOffset = baseStats && hp ? baseStats + hp : 0;
    g_ready = g_hpOffset && g_doneOffset && g_opcodeOffset && engineTypes.Const("CGameEffect.vtable.apply", g_applySlot) &&
              engineTypes.Const("CGameEffect.vtable.copy", g_copySlot) && engineTypes.Symbol(kDamageCopy);
    Log("Damage listener: %s", g_ready ? "waiting for the first opcode 12 effect" : "description incomplete, off");
    hp::SetInstaller(hp::kDamageApplyBefore, &InstDamageApply, &AvDamageApply);
    hp::SetInstaller(hp::kDamageApplyAfter, &InstDamageApply, &AvDamageApply);
}

} // namespace iex
