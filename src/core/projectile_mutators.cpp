// See projectile_mutators.h. Engine evidence: our own reverse engineering of the game binaries
// (CProjectile::DecodeProjectile(WORD type, CGameAIBase* source): the type is the PROJECTL.IDS index + 1 as the
// callers pass it, the source is the creature that fires, or null for the missiles a projectile makes itself) and the
// decode source of each of its callers, which tools/projectile/proj_sites.py turns into call sites.
// Behaviour: the public EEex documentation of the Projectile functions (mutator tables and their context) only.
#include "projectile_mutators.h"

#include "callsite_hook.h"
#include "damage_dice_rules.h"
#include "engine_types.h"
#include "iex_core.h"
#include "log.h"
#include "lua_api.h"
#include "lua_objects.h"

#include <array>
#include <cstring>
#include <string>
#include <utility>
#include <vector>

namespace iex {

namespace {

using Word = std::uintptr_t;

constexpr const char* kDecode = "_ZN11CProjectile16DecodeProjectileEtP11CGameAIBase";
constexpr const char* kAddEffect = "_ZN11CProjectile9AddEffectEP11CGameEffect";
constexpr const char* kGetShare = "_ZN16CGameObjectArray8GetShareEiPP11CGameObjectb";
constexpr std::uint8_t kTypeSprite = 0x31;
constexpr std::uint32_t kOpProjectileMutator = 408;
constexpr int kSources = 28;  // EEex_Projectile_DecodeSource 1..27

// EEex_Projectile_AddEffectSource of the effects added to a projectile right after a decode from each
// EEex_Projectile_DecodeSource (0: such adds are not reported). Same names on both lists.
constexpr int kAddOfDecode[kSources] = {0, 1, 2, 3, 4, 5, 6, 7, 8, 0, 0, 0, 0, 10, 11, 12, 0, 13, 14,
                                        0, 0, 0, 0, 0, 0, 0, 0, 0};

// Projectile classes told apart by their vtable (EEex_Projectile_GetType, lua/IEX_Projectile.lua maps the names).
const char* const kClasses[] = {
    "CProjectile", "CProjectileAmbiant", "CProjectileArea", "CProjectileBAM", "CProjectileCastingGlow",
    "CProjectileChain", "CProjectileColorSpray", "CProjectileConeOfCold", "CProjectileFall", "CProjectileFireHands",
    "CProjectileInstant", "CProjectileInvisibleTravelling", "CProjectileLightningBolt",
    "CProjectileLightningBoltGround", "CProjectileLightningBounce", "CProjectileLightningStorm",
    "CProjectileMagicMissileMulti", "CProjectileMulti", "CProjectileMushroom", "CProjectileNewScorcher",
    "CProjectileScorcher", "CProjectileSegment", "CProjectileSkyStrike", "CProjectileSkyStrikeBAM",
    "CProjectileSpellHit", "CProjectileTravelDoor",
};

lua_State* g_L = nullptr;
Word g_decode = 0;     // CProjectile::DecodeProjectile
Word g_addEffect = 0;  // CProjectile::AddEffect
Word g_getShare = 0;   // CGameObjectArray::GetShare
bool g_globals = false;  // a global mutator is registered (lua/IEX_Projectile.lua)
std::uint32_t g_objectType = 0, g_id = 0, g_effectId = 0, g_effectSource = 0, g_res = 0;
std::uint32_t g_lists[2] = {0, 0};  // CGameSprite::m_timedEffectList, m_equipedEffectList (CPtrList)
std::uint32_t g_head = 0, g_next = 0, g_data = 0;
std::vector<std::pair<Word, const char*>> g_vtables;
int g_decodeSites = 0, g_addSites = 0;
unsigned long long g_decodes = 0, g_dispatched = 0, g_adds = 0, g_addsDispatched = 0;

// Decodes in progress (a decode can decode others: the missiles of a multi projectile).
int g_depth = 0;
Word g_last = 0;          // the last projectile decoded at depth 0
int g_lastSource = 0;     // its EEex_Projectile_DecodeSource
std::int32_t g_lastSprite = -1;
int g_luaDepth = 0;       // a mutator is running
bool g_luaAdd = false;    // IEX_ProjectileAddEffect is adding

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

bool IsSprite(Word object) { return object && Read<std::uint8_t>(object + g_objectType) == kTypeSprite; }

Word SpriteById(std::int32_t id)
{
    if (id == -1 || !g_getShare)
        return 0;
    Word object = 0;
    using GetShareFn = std::uint8_t (*)(int, Word*, bool);
    if (reinterpret_cast<GetShareFn>(g_getShare)(id, &object, false) != 0)
        return 0;
    return IsSprite(object) ? object : 0;
}

// True when the sprite carries an opcode 408 effect (timed or equipped list).
bool HasMutatorEffect(Word sprite)
{
    if (!sprite)
        return false;
    for (std::uint32_t list : g_lists) {
        Word node = Read<Word>(sprite + list + g_head);
        for (int guard = 0; node && guard < 100000; ++guard) {
            const Word effect = Read<Word>(node + g_data);
            if (effect && Read<std::uint32_t>(effect + g_effectId) == kOpProjectileMutator)
                return true;
            node = Read<Word>(node + g_next);
        }
    }
    return false;
}

bool Wanted(Word sprite) { return g_L && g_luaDepth == 0 && (g_globals || HasMutatorEffect(sprite)); }

void LogLuaError(const char* fn)
{
    static int logged = 0;
    const char* err = lua.tolstring(g_L, -1, nullptr);
    if (logged++ < 10)
        Log("Lua error in %s: %s", fn, err ? err : "(unknown)");
}

// fn(source, sprite or nil, ...): pushes the leading arguments, the caller pushes the rest and calls Run.
bool Begin(const char* fn, int source, Word sprite)
{
    lua_State* L = g_L;
    lua.getglobal(L, fn);
    if (lua.type(L, -1) != LUA_TFUNCTION) {
        lua.settop(L, -2);
        return false;
    }
    lua.pushinteger(L, source);
    PushObject(L, sprite, engineTypes.Get("CGameSprite"));
    return true;
}

// Calls with nargs arguments (after the function); returns the integer result or `fallback`.
lua_Integer Run(const char* fn, int nargs, lua_Integer fallback)
{
    lua_State* L = g_L;
    ++g_luaDepth;
    lua_Integer result = fallback;
    if (lua.pcallk(L, nargs, 1, 0, 0, nullptr) != 0) {
        LogLuaError(fn);
    } else if (lua.type(L, -1) == LUA_TNUMBER) {
        result = lua.tointegerx(L, -1, nullptr);
    }
    lua.settop(L, -2);
    --g_luaDepth;
    return result;
}

Word Decode(int source, std::uint16_t type, Word owner)
{
    const auto original = reinterpret_cast<Word (*)(std::uint16_t, Word)>(g_decode);
    ++g_decodes;
    const Word sprite = IsSprite(owner) ? owner : 0;
    const bool wanted = Wanted(sprite);
    if (wanted) {
        ++g_dispatched;
        const int top = lua.gettop(g_L);
        if (Begin("IEX_Projectile_MutateType", source, sprite)) {
            lua.pushinteger(g_L, type);
            const lua_Integer t = Run("IEX_Projectile_MutateType", 3, type);
            if (t >= 0 && t <= 0xffff)
                type = static_cast<std::uint16_t>(t);
        }
        lua.settop(g_L, top);
    }
    ++g_depth;
    const Word projectile = original(type, owner);
    --g_depth;
    if (wanted && projectile) {
        const int top = lua.gettop(g_L);
        if (Begin("IEX_Projectile_Mutate", source, sprite)) {
            PushObject(g_L, projectile, engineTypes.Get("CProjectile"));
            Run("IEX_Projectile_Mutate", 3, 0);
        }
        lua.settop(g_L, top);
    }
    if (g_depth == 0) {
        g_last = projectile;
        g_lastSource = source;
        g_lastSprite = sprite ? Read<std::int32_t>(sprite + g_id) : -1;
    }
    return projectile;
}

void Add(int source, std::int32_t spriteId, Word projectile, Word effect)
{
    ++g_adds;
    if (!g_luaAdd && effect && source != 0) {
        const Word sprite = SpriteById(spriteId);
        if (Wanted(sprite)) {
            ++g_addsDispatched;
            const int top = lua.gettop(g_L);
            if (Begin("IEX_Projectile_MutateEffect", source, sprite)) {
                PushObject(g_L, projectile, engineTypes.Get("CProjectile"));
                PushObject(g_L, effect, engineTypes.Get("CGameEffect"));
                Run("IEX_Projectile_MutateEffect", 4, 0);
            }
            lua.settop(g_L, top);
        }
    }
    reinterpret_cast<void (*)(Word, Word)>(g_addEffect)(projectile, effect);
}

template <int S>
Word HookDecode(std::uint16_t type, Word owner)
{
    return Decode(S, type, owner);
}

// An add to the projectile decoded last: the add-effect source of that decode, for its creature.
void HookAdd(Word projectile, Word effect)
{
    const bool last = projectile && projectile == g_last && g_lastSource > 0 && g_lastSource < kSources;
    Add(last ? kAddOfDecode[g_lastSource] : 0, last ? g_lastSprite : -1, projectile, effect);
}

// A place that adds to a projectile it did not decode (CBounceList::Add, CGameSprite::LoadProjectile): its own
// add-effect source; the creature is the effect's source.
template <int S>
void HookAddOnce(Word projectile, Word effect)
{
    Add(S, effect ? Read<std::int32_t>(effect + g_effectSource) : -1, projectile, effect);
}

template <std::size_t... I>
constexpr auto DecodeHooks(std::index_sequence<I...>)
{
    return std::array<Word (*)(std::uint16_t, Word), sizeof...(I)>{&HookDecode<static_cast<int>(I)>...};
}

bool HookSite(Word site, Word target, const void* hook)
{
    const auto op = Read<std::uint8_t>(site);
    if (op == 0xE9)
        return HookJumpSite(site, target, hook);
    return HookCallSite(site, target, hook);
}

const char* ClassOf(Word projectile)
{
    if (!projectile)
        return nullptr;
    const Word vptr = Read<Word>(projectile);
    for (const auto& [vt, name] : g_vtables)
        if (vt == vptr)
            return name;
    return nullptr;
}

// IEX_SetGlobalProjectileMutators(on)
int LuaSetGlobals(lua_State* L)
{
    g_globals = lua.toboolean(L, 1) != 0;
    return 0;
}

// IEX_ProjectileAddEffect(projectile, effect): CProjectile::AddEffect, without the effect mutators.
int LuaAddEffect(lua_State* L)
{
    const Word projectile = ToObjectAddress(L, 1);
    const Word effect = ToObjectAddress(L, 2);
    if (!projectile || !effect || !g_addEffect)
        return 0;
    const bool saved = g_luaAdd;
    g_luaAdd = true;
    reinterpret_cast<void (*)(Word, Word)>(g_addEffect)(projectile, effect);
    g_luaAdd = saved;
    return 0;
}

// IEX_ProjectileClass(projectile) -> class name of its vtable, or nil.
int LuaClass(lua_State* L)
{
    const char* name = ClassOf(ToObjectAddress(L, 1));
    if (name)
        lua.pushstring(L, name);
    else
        lua.pushnil(L);
    return 1;
}

// CProjectileArea fields for Lingering Spell (engine description constants IEX.projarea.*).
struct AreaFields {
    std::uint32_t count = 0, frequency = 0, counter = 0, triggered = 0, delayed = 0;
    bool ok = false;
} g_area;

// IEX_Projectile_SetLingering(projectile [, rounds = 1]) -> true when changed (Lingering Spell). For an area
// projectile (CProjectileArea) that goes off at once (not a trap waiting for a creature): a one-shot area goes off
// once more `rounds` rounds later, a repeating area (cloud) lasts `rounds` rounds longer. Call it from an opcode 408
// projectileMutator, before the projectile arrives. Rules: damage_dice_rules.h LingeringOf.
int LuaSetLingering(lua_State* L)
{
    const Word p = ToObjectAddress(L, 1);
    const lua_Integer rounds = lua.type(L, 2) == LUA_TNUMBER ? lua.tointegerx(L, 2, nullptr) : 1;
    const char* cls = ClassOf(p);
    if (!p || !g_area.ok || !cls || std::strcmp(cls, "CProjectileArea") != 0 || rounds <= 0 || rounds > 100 ||
        Read<std::int32_t>(p + g_area.triggered) != 0) {
        lua.pushboolean(L, 0);
        return 1;
    }
    const auto l = damage_dice::LingeringOf(Read<std::int16_t>(p + g_area.count),
                                            Read<std::uint16_t>(p + g_area.frequency), static_cast<int>(rounds));
    Write<std::int16_t>(p + g_area.count, static_cast<std::int16_t>(l.count > 0x7fff ? 0x7fff : l.count));
    Write<std::uint16_t>(p + g_area.frequency, static_cast<std::uint16_t>(l.frequency > 0xffff ? 0xffff : l.frequency));
    if (l.delayed)
        Write<std::int32_t>(p + g_area.delayed, 1);
    lua.pushboolean(L, 1);
    return 1;
}

void SetInteger(lua_State* L, const char* field, lua_Integer value)
{
    lua.pushinteger(L, value);
    lua.setfield(L, -2, field);
}

// IEX_ProjectileMutatorInfo() -> { decodeSites, addSites, vtables, decodes, dispatched, adds, addsDispatched, globals }
int LuaInfo(lua_State* L)
{
    lua.createtable(L, 0, 8);
    SetInteger(L, "decodeSites", g_decodeSites);
    SetInteger(L, "addSites", g_addSites);
    SetInteger(L, "vtables", static_cast<lua_Integer>(g_vtables.size()));
    SetInteger(L, "decodes", static_cast<lua_Integer>(g_decodes));
    SetInteger(L, "dispatched", static_cast<lua_Integer>(g_dispatched));
    SetInteger(L, "adds", static_cast<lua_Integer>(g_adds));
    SetInteger(L, "addsDispatched", static_cast<lua_Integer>(g_addsDispatched));
    lua.pushboolean(L, g_globals);
    lua.setfield(L, -2, "globals");
    return 1;
}

} // namespace

void OpenLuaProjectileMutators(lua_State* L)
{
    g_L = L;
    lua.pushcclosure(L, LuaSetGlobals, 0);
    lua.setglobal(L, "IEX_SetGlobalProjectileMutators");
    lua.pushcclosure(L, LuaAddEffect, 0);
    lua.setglobal(L, "IEX_ProjectileAddEffect");
    lua.pushcclosure(L, LuaClass, 0);
    lua.setglobal(L, "IEX_ProjectileClass");
    lua.pushcclosure(L, LuaInfo, 0);
    lua.setglobal(L, "IEX_ProjectileMutatorInfo");
    lua.pushcclosure(L, LuaSetLingering, 0);
    lua.setglobal(L, "IEX_Projectile_SetLingering");
    lua.getglobal(L, "IEX_Features");
    if (lua.type(L, -1) != LUA_TTABLE) {
        lua.settop(L, -2);
        lua.createtable(L, 0, 4);
        lua.pushvalue(L, -1);
        lua.setglobal(L, "IEX_Features");
    }
    lua.pushboolean(L, g_decodeSites > 0);
    lua.setfield(L, -2, "projectileMutators");
    lua.pushboolean(L, g_decodeSites > 0 && g_area.ok);
    lua.setfield(L, -2, "lingering");
    lua.settop(L, -2);
}

void InstallProjectileMutators()
{
    g_decode = EngineSymbol(kDecode);
    g_addEffect = EngineSymbol(kAddEffect);
    g_getShare = EngineSymbol(kGetShare);
    g_objectType = FieldOffset("CGameObject", "m_objectType");
    g_id = FieldOffset("CGameObject", "m_id");
    g_effectId = FieldOffset("CGameEffect", "m_effectId");
    g_effectSource = FieldOffset("CGameEffect", "m_sourceId");
    g_lists[0] = FieldOffset("CGameSprite", "m_timedEffectList");
    g_lists[1] = FieldOffset("CGameSprite", "m_equipedEffectList");
    g_head = FieldOffset("CPtrList", "m_pNodeHead");
    g_next = FieldOffset("CPtrList::CNode", "pNext");
    g_data = FieldOffset("CPtrList::CNode", "data");
    {
        std::uint64_t v[5] = {};
        const char* names[5] = {"count", "frequency", "counter", "triggered", "delayed"};
        bool all = true;
        for (int i = 0; i < 5; ++i)
            all = engineTypes.Const(std::string("IEX.projarea.") + names[i], v[i]) && all;
        g_area = {static_cast<std::uint32_t>(v[0]), static_cast<std::uint32_t>(v[1]), static_cast<std::uint32_t>(v[2]),
                  static_cast<std::uint32_t>(v[3]), static_cast<std::uint32_t>(v[4]), all};
    }
    const bool ready = g_decode && g_addEffect && g_getShare && g_objectType && g_id && g_effectId && g_effectSource &&
                       g_lists[0] && g_lists[1] && g_head && g_data;  // (pNext is at 0)
    if (!ready) {
        Log("Projectile mutators: description incomplete, off");
        return;
    }
    const Word base = EngineImageBase();
    for (const char* name : kClasses) {
        std::uint64_t rva = 0;
        if (!engineTypes.Const(std::string("IEX.proj.vt.") + name, rva)) {
            // Linux: the vtable symbol; objects point 0x10 past it (offset-to-top, typeinfo).
            const std::uint32_t sym = engineTypes.Symbol("_ZTV" + std::to_string(std::strlen(name)) + name);
            rva = sym ? sym + 0x10 : 0;
        }
        // (Windows: identical code folding gave some classes their base's vtable; the first name, the base, stays.)
        bool known = false;
        for (const auto& v : g_vtables)
            known = known || v.first == base + rva;
        if (rva && !known)
            g_vtables.emplace_back(base + rva, name);
    }
    static constexpr auto hooks = DecodeHooks(std::make_index_sequence<kSources>());
    for (int source = 1; source < kSources; ++source) {
        for (int i = 0;; ++i) {
            std::uint64_t rva = 0;
            if (!engineTypes.Const("IEX.proj.decode." + std::to_string(source) + "." + std::to_string(i), rva))
                break;
            if (HookSite(base + rva, g_decode, reinterpret_cast<const void*>(hooks[source])))
                ++g_decodeSites;
        }
    }
    struct Once { int source; const void* hook; };
    for (const Once& o : {Once{1, reinterpret_cast<const void*>(&HookAddOnce<1>)},
                          Once{9, reinterpret_cast<const void*>(&HookAddOnce<9>)}}) {
        for (int i = 0;; ++i) {
            std::uint64_t rva = 0;
            if (!engineTypes.Const("IEX.proj.addonce." + std::to_string(o.source) + "." + std::to_string(i), rva))
                break;
            if (HookSite(base + rva, g_addEffect, o.hook))
                ++g_addSites;
        }
    }
    for (int i = 0;; ++i) {
        std::uint64_t rva = 0;
        if (!engineTypes.Const("IEX.proj.add." + std::to_string(i), rva))
            break;
        if (HookSite(base + rva, g_addEffect, reinterpret_cast<const void*>(&HookAdd)))
            ++g_addSites;
    }
    Log("Projectile mutators: %d DecodeProjectile and %d AddEffect call sites hooked, %d projectile vtables",
        g_decodeSites, g_addSites, static_cast<int>(g_vtables.size()));
}

} // namespace iex
