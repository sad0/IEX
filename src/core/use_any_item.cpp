// Use Any Item options (features "useAnyItemNpcGear" / "useAnyItemTypeFilter", docs/USE_ANY_ITEM.md). Both are off by
// default: they change game rules.
//
// NPC Gear (suggested by Endarire): opcode 302 (stat USE_ANY_ITEM, 191) also lifts the ITEM_USE.2DA rules that tie an
// item to one NPC's script name (Keldorn's armor and sword, Valygar's katana...). In the engine the stat only makes
// CheckItemUsable / the usability checks of SwapItemPersonal pass; the ITEM_USE.2DA test comes later in
// SwapItemPersonal (flags 2 / 6, equipment slots) and SwapItemPersonalInventory (flags 5 / 7, backpack) and never
// reads the stat. Each of these two functions reads the flag of the incoming item with one call of
// CRuleTables::GetItemUseFlag (; specs I2-game.md §6,
// C1-party-rules.md §4). That call is redirected (HookCallSiteRegs): the flag becomes 0 when the creature may use any
// item (stat 191, or a filtered opcode 302 for that item's type, below). The flag of the item already in the slot
// (1 / 3 / 4: who may take it out) is not touched.
//
// Item Type Filter (suggested by Sopa_Nova): opcode 302 with parameter 1 = an ITM item type lets the creature use items
// of that type only (parameter 1 = 0: the engine's opcode, every item). CGameEffectUseAnyItem::ApplyEffect copies
// parameter 2 into stat 191 (the creature may use everything): its vtable slot is replaced so that an effect with
// parameter 1 set no longer touches the stat. The calls of CheckItemUsable and SwapItemPersonal (every direct call,
// engine description call sites) are wrapped: when the creature has such an effect for the item's type, stat 191 of
// its active stats is 1 for the duration of the call (the engine function then behaves exactly as with opcode 302),
// and put back afterwards unless the call re-evaluated the creature's effects (SwapItemPersonal does after a swap).
//
// Engine evidence (Baldur.exe 2.7.3 sha256 b51093a4..., BaldursGateII 2.7.3 Linux buildid 4247821a...):
//   GetItemUseFlag calls for the incoming item: linux SwapItemPersonal 0x2e9e01 (sprite rbx, CItem** r15),
//   SwapItemPersonalInventory 0x30eca2 (sprite r13, CItem** r12); win64 0x290c27 (sprite r15, CItem** r12),
//   0x2919a5 (sprite r15, CItem** rdi). GetItemUseFlag linux 0x29bcb0, win64 0x2416c0.
//   CGameEffectUseAnyItem::ApplyEffect slot: linux vtable 0xcc4f28 + 0x28 (0x1a8870), win64 0x597c30 (0x1c9ea0,
//   mov eax,[rcx+20h] ; mov [rdx+13E0h],eax ; mov eax,1 ; ret).
//   Stat 191 = CDerivedStats +0x2c0 on both builds (m_derivedStats +0x1120, m_tempStats linux +0x1dc0, win64 +0x1dc8;
//   the active one is m_derivedStats when m_bAllowEffectListCall is set, as CheckItemUsable reads it).
#include "use_any_item.h"
#include "use_any_item_logic.h"

#include "callsite_hook.h"
#include "engine_types.h"
#include "hook_points.h"
#include "iex_core.h"
#include "log.h"
#include "lua_api.h"
#include "opcodes.h"
#include "platform_memory.h"
#include "reg_hook.h"

#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <string>

namespace iex {

namespace {

using Word = std::uintptr_t;
namespace ua = useany;

constexpr const char* kCheckUsable = "_ZN8CInfGame15CheckItemUsableEP11CGameSpriteP5CItemRji";
constexpr const char* kSwapPersonal = "_ZN8CInfGame16SwapItemPersonalEssRP5CItemRjthP11CGameSprite";
constexpr const char* kGetItemUseFlag = "_ZNK11CRuleTables14GetItemUseFlagE7CString";
constexpr const char* kGetItemType = "_ZNK5CItem11GetItemTypeEv";
constexpr const char* kGetShare = "_ZN16CGameObjectArray8GetShareEiPP11CGameObjectb";
constexpr const char* kGetProfileInt = "_Z22BGGetPrivateProfileIntPKcS0_i";
constexpr const char* kApplySlot = "IEX_VtSlot_UseAnyItemApply";

constexpr std::uint32_t kStatUseAnyItem = 0x2c0;  // CDerivedStats: stat 191 (both builds)
// CGameEffect: the EFF V2 record starts at +0 of the object on both builds (opcodes.cpp).
constexpr std::size_t kEffOpcode = 0x10, kEffParam1 = 0x1c, kEffTiming = 0x24, kEffDone = 0x114;
constexpr std::uint8_t kObjectTypeSprite = 0x31;

template <typename T>
T Read(Word address)
{
    T value;
    std::memcpy(&value, reinterpret_cast<const void*>(address), sizeof(T));
    return value;
}

void Put32(Word address, std::uint32_t v) { std::memcpy(reinterpret_cast<void*>(address), &v, 4); }

Word Sym(const char* name)
{
    const std::uint32_t rva = engineTypes.Symbol(name);
    return rva ? EngineImageBase() + rva : 0;
}

std::uint32_t Field(const char* type, const char* field)
{
    const TypeDesc* t = engineTypes.Get(type);
    std::uint32_t offset = 0;
    return t && t->Find(field, offset) ? offset : 0;
}

struct Offsets {
    std::uint32_t derived = 0, temp = 0, allowEffectList = 0, objectType = 0, timedList = 0, equipedList = 0;
    std::uint32_t listHead = 0, nodeData = 0x10, portraits = 0;
    bool ok = false;
} g_off;

bool LoadOffsets()
{
    g_off.derived = Field("CGameSprite", "m_derivedStats");
    g_off.temp = Field("CGameSprite", "m_tempStats");
    g_off.allowEffectList = Field("CGameSprite", "m_bAllowEffectListCall");
    g_off.objectType = Field("CGameObject", "m_objectType");
    g_off.timedList = Field("CGameSprite", "m_timedEffectList");
    g_off.equipedList = Field("CGameSprite", "m_equipedEffectList");
    g_off.listHead = Field("CPtrList", "m_pNodeHead");
    g_off.portraits = Field("CInfGame", "m_characterPortraits");
    if (const TypeDesc* node = engineTypes.Get("CPtrList::CNode")) {
        std::uint32_t o = 0;
        if (node->Find("data", o))
            g_off.nodeData = o;
    }
    g_off.ok = g_off.derived && g_off.temp && g_off.allowEffectList && g_off.timedList && g_off.equipedList &&
               g_off.listHead;
    return g_off.ok;
}

bool g_npcGear = false;  // option NPC Gear wanted
bool g_filter = false;   // option Item Type Filter wanted
bool g_npcGearOn = false, g_filterOn = false;  // installed and active
int g_flagSites = 0, g_wrapSites = 0;
std::string g_why;
Word g_itemType = 0;
Word g_getShare = 0;
Word g_applyOriginal = 0;

bool IsSprite(Word object)
{
    return object && (!g_off.objectType || Read<std::uint8_t>(object + g_off.objectType) == kObjectTypeSprite);
}

Word ActiveStats(Word sprite)
{
    return sprite + (Read<std::int32_t>(sprite + g_off.allowEffectList) ? g_off.derived : g_off.temp);
}

std::uint16_t ItemType(Word item)
{
    return item && g_itemType ? reinterpret_cast<std::uint16_t (*)(Word)>(g_itemType)(item) : 0xFFFF;
}

// A filtered opcode 302 (Item Type Filter) for this item's type in the creature's effect lists.
bool FilterMatches(Word sprite, Word item)
{
    if (!g_filterOn || !item)
        return false;
    const std::uint16_t type = ItemType(item);
    if (type == 0xFFFF)
        return false;
    for (std::uint32_t listOffset : {g_off.timedList, g_off.equipedList}) {
        for (Word node = Read<Word>(sprite + listOffset + g_off.listHead); node; node = Read<Word>(node)) {
            const Word e = Read<Word>(node + g_off.nodeData);
            if (e && ua::GrantsType(Read<std::uint32_t>(e + kEffOpcode), Read<std::int32_t>(e + kEffParam1),
                                    Read<std::uint32_t>(e + kEffTiming), Read<std::int32_t>(e + kEffDone) != 0, type))
                return true;
        }
    }
    return false;
}

bool UseAnyFor(Word sprite, Word item)
{
    if (!IsSprite(sprite))
        return false;
    const std::uint32_t stat = Read<std::uint32_t>(ActiveStats(sprite) + kStatUseAnyItem);
    if (stat)
        return true;
    return ua::UseAny(stat, g_filterOn, FilterMatches(sprite, item));
}

// --- NPC Gear: the incoming item's GetItemUseFlag call ---

// Final target of an IEX call-site thunk (jmp qword ptr [rip+0] ; imm64), else `target` itself.
Word ResolveThunk(Word target)
{
    if (!target)
        return 0;
    const auto* b = reinterpret_cast<const std::uint8_t*>(target);
    if (b[0] == 0xFF && b[1] == 0x25 && b[2] == 0 && b[3] == 0 && b[4] == 0 && b[5] == 0)
        return Read<Word>(target + 6);
    return target;
}

struct FlagSite {
    const char* site;       // description symbol: the E8 of the call
    const char* spriteLoc;  // description const: where the creature is (LocatePointer location)
    const char* handLoc;    // description const: where the CItem** of the incoming item is
    ua::Site kind;
    std::uint64_t sprite = 0, hand = 0;
};
FlagSite g_flagSite[2] = {
    {"IEX_Site_ItemUseFlagEquip", "IEX.useany.equip.sprite", "IEX.useany.equip.hand", ua::Site::Equip},
    {"IEX_Site_ItemUseFlagInventory", "IEX.useany.inventory.sprite", "IEX.useany.inventory.hand", ua::Site::Inventory},
};

void HandleItemUseFlag(RegContext& ctx, const RegHookSite& site)
{
    ctx.rax = CallOriginal(ctx, site);
    if (!g_npcGearOn)
        return;
    const FlagSite& f = *static_cast<const FlagSite*>(site.user);
    if (!ua::LiftsFlag(f.kind, static_cast<std::uint32_t>(ctx.rax)))
        return;
    std::uint64_t* sprite = LocatePointer(ctx, static_cast<std::uint32_t>(f.sprite));
    std::uint64_t* hand = LocatePointer(ctx, static_cast<std::uint32_t>(f.hand));
    if (!sprite || !hand || !*sprite || !*hand)
        return;
    const Word item = Read<Word>(static_cast<Word>(*hand));
    if (item && UseAnyFor(static_cast<Word>(*sprite), item))
        ctx.rax = 0;
}

int InstallFlagSites(std::string& why)
{
    const Word fn = Sym(kGetItemUseFlag);
    if (!fn) {
        why = "CRuleTables::GetItemUseFlag not in the engine description";
        return 0;
    }
    int n = 0;
    for (FlagSite& f : g_flagSite) {
        const Word s = Sym(f.site);
        if (!s || !engineTypes.Const(f.spriteLoc, f.sprite) || !engineTypes.Const(f.handLoc, f.hand)) {
            why = std::string(f.site) + " not in the engine description";
            continue;
        }
        if (ResolveThunk(CallTarget(s)) != fn) {
            why = std::string(f.site) + ": does not call GetItemUseFlag (patched by something else?)";
            continue;
        }
        if (HookCallSiteRegs(s, &HandleItemUseFlag, &f))
            ++n;
    }
    return n;
}

// --- Item Type Filter: opcode 302 ApplyEffect, CheckItemUsable / SwapItemPersonal calls ---

Word HookApplyUseAnyItem(Word effect, Word sprite)
{
    if (g_filterOn && ua::IsTypeFilter(ua::kOpUseAnyItem, Read<std::int32_t>(effect + kEffParam1)))
        return 1;  // a filtered opcode 302 leaves stat 191 alone (FilterMatches reads it from the effect lists)
    return reinterpret_cast<Word (*)(Word, Word)>(g_applyOriginal)(effect, sprite);
}

Word SpriteOfPortrait(Word game, int portrait)
{
    if (!g_off.portraits || !g_getShare || portrait < 0 || portrait >= 6)
        return 0;
    const std::int32_t id = Read<std::int32_t>(game + g_off.portraits + 4 * static_cast<Word>(portrait));
    Word object = 0;
    using GetShareFn = std::uint8_t (*)(int, Word*, bool);
    if (id == -1 || reinterpret_cast<GetShareFn>(g_getShare)(id, &object, false) != 0)
        return 0;
    return IsSprite(object) ? object : 0;
}

void HandleCheckUsable(RegContext& ctx, const RegHookSite& site)
{
    if (!g_filterOn) {
        ctx.rax = CallOriginal(ctx, site);
        return;
    }
#ifdef _WIN32
    UseAnyItemCall call(0, -1, static_cast<Word>(ctx.rdx), static_cast<Word>(ctx.r8));
#else
    UseAnyItemCall call(0, -1, static_cast<Word>(ctx.rsi), static_cast<Word>(ctx.rdx));
#endif
    ctx.rax = CallOriginal(ctx, site);
}

void HandleSwapPersonal(RegContext& ctx, const RegHookSite& site)
{
    if (!g_filterOn) {
        ctx.rax = CallOriginal(ctx, site);
        return;
    }
#ifdef _WIN32
    // (this rcx, portrait dx, slot r8w, CItem** r9, err, count, fromNetwork, sprite = 8th argument)
    const Word game = static_cast<Word>(ctx.rcx), hand = static_cast<Word>(ctx.r9);
    const int portrait = static_cast<std::int16_t>(ctx.rdx);
    const Word sprite = Read<Word>(ctx.CallerRsp() + 0x38);
#else
    // (this rdi, portrait si, slot dx, CItem** rcx, err r8, count r9, fromNetwork [rsp], sprite [rsp+8])
    const Word game = static_cast<Word>(ctx.rdi), hand = static_cast<Word>(ctx.rcx);
    const int portrait = static_cast<std::int16_t>(ctx.rsi);
    const Word sprite = Read<Word>(ctx.CallerRsp() + 0x8);
#endif
    UseAnyItemCall call(game, portrait, sprite, hand ? Read<Word>(hand) : 0);
    ctx.rax = CallOriginal(ctx, site);
}

int WrapCalls(const char* fn, RegHandler handler, std::string& why)
{
    const auto calls = engineTypes.CallSitesOf(fn);
    if (!Sym(fn) || calls.empty()) {
        why = std::string("no call sites of ") + fn + " in the engine description";
        return 0;
    }
    int n = 0;
    for (std::uint32_t rva : calls)
        n += HookCallSiteRegs(EngineImageBase() + rva, handler, nullptr) ? 1 : 0;
    if (n != static_cast<int>(calls.size()))
        Log("Use Any Item: only %d of %d calls of %s wrapped", n, static_cast<int>(calls.size()), fn);
    return n;
}

bool InstallFilter(std::string& why)
{
    g_itemType = Sym(kGetItemType);
    g_getShare = Sym(kGetShare);
    const std::uint32_t slotRva = engineTypes.Symbol(kApplySlot);
    if (!g_itemType || !slotRva) {
        why = !g_itemType ? "CItem::GetItemType not in the engine description"
                          : std::string(kApplySlot) + " not in the engine description";
        return false;
    }
    const Word slot = EngineImageBase() + slotRva;
    g_applyOriginal = Read<Word>(slot);
    if (!g_applyOriginal) {
        why = "opcode 302 ApplyEffect slot is empty";
        return false;
    }
    // Wrap the usability calls first: if that fails, the opcode keeps its engine behaviour.
    const int a = WrapCalls(kCheckUsable, &HandleCheckUsable, why);
    const int b = WrapCalls(kSwapPersonal, &HandleSwapPersonal, why);
    g_wrapSites = a + b;
    if (!a || !b)
        return false;
    const Word value = reinterpret_cast<Word>(&HookApplyUseAnyItem);
    if (!platform::PatchCode(reinterpret_cast<void*>(slot), &value, sizeof(value))) {
        why = "code write failed at the opcode 302 ApplyEffect slot";
        return false;
    }
    return true;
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

void StartNow()
{
    std::string gearWhy, filterWhy;
    g_npcGear = Wanted("IEX_USE_ANY_ITEM_NPC_GEAR", "Use Any Item NPC Gear", gearWhy);
    g_filter = Wanted("IEX_USE_ANY_ITEM_TYPE_FILTER", "Use Any Item Type Filter", filterWhy);
    const std::string settings = gearWhy + ", " + filterWhy;
    if (!g_npcGear && !g_filter) {
        g_why = "off (" + settings + ")";
        Log("Use Any Item options: off (%s)", settings.c_str());
        hp::MarkInstalled(hp::kUseAnyItemNpcGear, false, 0, g_why.c_str());
        hp::MarkInstalled(hp::kUseAnyItemTypeFilter, false, 0, g_why.c_str());
        return;
    }
    if (!LoadOffsets()) {
        g_why = "CGameSprite fields missing in the engine description";
        Log("Use Any Item options: not installed: %s", g_why.c_str());
        hp::MarkInstalled(hp::kUseAnyItemNpcGear, false, 0, g_why.c_str());
        hp::MarkInstalled(hp::kUseAnyItemTypeFilter, false, 0, g_why.c_str());
        return;
    }
    std::string why;
    if (g_filter) {
        g_filterOn = InstallFilter(why);
        if (!g_filterOn)
            Log("Use Any Item Type Filter: not installed: %s", why.c_str());
    }
    std::string gearProblem;
    if (g_npcGear) {
        g_itemType = g_itemType ? g_itemType : Sym(kGetItemType);
        g_flagSites = InstallFlagSites(gearProblem);
        g_npcGearOn = g_flagSites > 0;
        if (g_flagSites != 2)
            Log("Use Any Item NPC Gear: %d of 2 GetItemUseFlag sites hooked: %s", g_flagSites, gearProblem.c_str());
    }
    g_why = why.empty() ? gearProblem : why;
    Log("Use Any Item options (%s): NPC Gear %s (%d sites), Item Type Filter %s (%d calls)", settings.c_str(),
        g_npcGearOn ? "on" : "off", g_flagSites, g_filterOn ? "on" : "off", g_wrapSites);
    hp::MarkInstalled(hp::kUseAnyItemNpcGear, g_npcGearOn, g_flagSites,
                      g_npcGearOn ? nullptr : (g_npcGear ? gearProblem.c_str() : "option off"));
    hp::MarkInstalled(hp::kUseAnyItemTypeFilter, g_filterOn, g_wrapSites,
                      g_filterOn ? nullptr : (g_filter ? why.c_str() : "option off"));
}

// IEX_UseAnyItem() -> {npcGear, typeFilter, flagSites, calls, why}
int LuaUseAnyItem(lua_State* L)
{
    lua.createtable(L, 0, 5);
    lua.pushboolean(L, g_npcGearOn ? 1 : 0);
    lua.setfield(L, -2, "npcGear");
    lua.pushboolean(L, g_filterOn ? 1 : 0);
    lua.setfield(L, -2, "typeFilter");
    lua.pushinteger(L, g_flagSites);
    lua.setfield(L, -2, "flagSites");
    lua.pushinteger(L, g_wrapSites);
    lua.setfield(L, -2, "calls");
    if (!g_why.empty()) {
        lua.pushstring(L, g_why.c_str());
        lua.setfield(L, -2, "why");
    }
    return 1;
}

} // namespace

// Stat 191 of both stat copies set to 1 for one engine call, then put back unless the call re-evaluated the effects.
UseAnyItemCall::UseAnyItemCall(std::uintptr_t game, int portrait, std::uintptr_t sprite, std::uintptr_t item)
{
    if (!g_filterOn || !item)
        return;
    if (!sprite && game)
        sprite = SpriteOfPortrait(game, portrait);
    if (!IsSprite(sprite) || Read<std::uint32_t>(ActiveStats(sprite) + kStatUseAnyItem) || !FilterMatches(sprite, item))
        return;
    sprite_ = sprite;
    derived_ = Read<std::uint32_t>(sprite + g_off.derived + kStatUseAnyItem);
    temp_ = Read<std::uint32_t>(sprite + g_off.temp + kStatUseAnyItem);
    pass_ = EffectPassCount();
    Put32(sprite + g_off.derived + kStatUseAnyItem, 1);
    Put32(sprite + g_off.temp + kStatUseAnyItem, 1);
    set_ = true;
}

UseAnyItemCall::~UseAnyItemCall()
{
    if (!set_ || EffectPassCount() != pass_)  // effects re-evaluated during the call: the stats are fresh
        return;
    Put32(sprite_ + g_off.derived + kStatUseAnyItem, derived_);
    Put32(sprite_ + g_off.temp + kStatUseAnyItem, temp_);
}

void OpenLuaUseAnyItem(lua_State* L)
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
    lua.pushboolean(L, g_npcGearOn ? 1 : 0);
    lua.setfield(L, -2, "useAnyItemNpcGear");
    lua.pushboolean(L, g_filterOn ? 1 : 0);
    lua.setfield(L, -2, "useAnyItemTypeFilter");
    lua.settop(L, -2);
    lua.pushcclosure(L, LuaUseAnyItem, 0);
    lua.setglobal(L, "IEX_UseAnyItem");
}

} // namespace iex
