#include "engine_types.h"
#include "log.h"
#include "lua_api.h"
#include "multiclass_internal.h"

#include <cstdint>
#include <cstring>

// Free Dual Class, step 2 (docs/FREE_DUAL_STEP2.md): with the option on, a human may dual-class into a class the
// engine cannot pair with the old one (paladin, monk...). The creature takes the IEX class made of both classes and
// keeps the old class in its LOCALS IEXDUAL (CLASS.IDS); GetActiveInactiveClasses then answers (new, old) for it, so
// the engine's own dual-class rules apply. Lua side: lua/IEX_FreeDual.lua.
//
// Engine pieces (the Linux 2.7.3 binary):
//   - UpdateChooseDualClassPanel lists the 6 DUAL_CLASS_SUBCLASSES: IEX appends its
//     targets to chargen.class afterwards.
//   - IsDualClassButtonClickable tries the same 6: true when an IEX target exists.
//   - OnDoneButtonClick, dual proficiency step: a switch on the new class with no case
//     for paladin, bard, sorcerer, shaman (nothing happens): paladin takes the fighter's path, the others the mage's
//     spell panel (HookDone).
//   - GetDualClass leaves the result unset for other pairs; it feeds CheckCompatibleEquipment.
//   - MakeDualClass (and the character screen's copy): for other
//     pairs it only sets XP to 0 and the old class's flag; IEX writes the IEX class, the levels, the old class's flag
//     (the engine's case for it is skipped once the class is the IEX ID) and IEXDUAL first.
//   - GetActiveInactiveClasses (80 call sites): (class, class) for IDs it does not list.

namespace iex::multiclass {

namespace {

constexpr int kPanelDualProficiencies = 25, kPanelDualSpells = 26;
// The same CScreenCreateChar offsets on Windows (Baldur.exe 2.7.3 OnDoneButtonClick: mov [r14+0x768], 0x17;
// movzx r8d, byte [r14+0xa0c] before RemoveAbilities; mov [r14+0x77c], 2 on the mage path).
constexpr bool kScreenKnown = true;
constexpr std::uint32_t kScreenStep = 0x768;       // CScreenCreateChar::m_nCurrentStep
constexpr std::uint32_t kScreenDualClass = 0xa0c;  // CScreenCreateChar::m_nDualClass (int)
constexpr std::uint32_t kSpellsToPick = 0x77c;     // CScreenCreateChar::m_nSpellsToPick (include/ee/screencreatechar.h:300)

#if defined(_WIN32)
constexpr std::uint32_t kVSelectedCharacter = 0x1c0;  // vtable slot of CBaldurEngine::GetSelectedCharacter (MSVC)
#else
constexpr std::uint32_t kVSelectedCharacter = 0;      // Linux: the symbol
#endif

constexpr const char* kGetShare = "_ZN16CGameObjectArray8GetShareEiPP11CGameObjectb";

lua_State* g_L = nullptr;
Word g_activeInactive = 0, g_dualPanel = 0, g_dualButton = 0, g_done = 0, g_getDualClass = 0, g_makeDual = 0,
     g_makeDualChar = 0, g_selected = 0, g_chooseMage = 0;

// Calls a Lua global with integer arguments; returns its integer result (or `fallback`).
long long CallLua(const char* fn, const long long* args, int n, long long fallback)
{
    lua_State* L = g_L;
    if (!L)
        return fallback;
    const int top = lua.gettop(L);
    lua.getglobal(L, fn);
    if (lua.type(L, -1) != LUA_TFUNCTION) {
        lua.settop(L, top);
        return fallback;
    }
    for (int i = 0; i < n; ++i)
        lua.pushinteger(L, args[i]);
    long long result = fallback;
    if (lua.pcallk(L, n, 1, 0, 0, nullptr) == 0) {
        int isnum = 0;
        const auto v = lua.tointegerx(L, -1, &isnum);
        if (isnum)
            result = v;
        else if (lua.type(L, -1) == 1)  // LUA_TBOOLEAN
            result = lua.toboolean(L, -1) ? 1 : 0;
    } else {
        const char* err = lua.tolstring(L, -1, nullptr);
        Log("Free dual class: %s failed: %s", fn, err ? err : "(unknown)");
    }
    lua.settop(L, top);
    return result;
}

std::uint32_t SpriteField(const char* type, const char* field)
{
    std::uint32_t off = 0;
    const TypeDesc* d = engineTypes.Get(type);
    return d && d->Find(field, off) ? off : 0;
}

Word SpriteOfType(const void* type)
{
    using GetShareFn = std::uint8_t (*)(int, Word*, bool);
    static const auto getShare = reinterpret_cast<GetShareFn>(Sym(kGetShare));
    const auto instance = Read<std::int32_t>(reinterpret_cast<Word>(type) + kTypeInstance);
    Word object = 0;
    if (instance == -1 || !getShare || getShare(instance, &object, false) != 0)
        return 0;
    return object;
}

void HookActiveInactive(const void* type, std::uint8_t* active, std::uint8_t* inactive)
{
    ActiveInactive(type, active, inactive);
}

void HookDualPanel(void* screen, void* sprite)
{
    reinterpret_cast<void (*)(void*, void*)>(g_dualPanel)(screen, sprite);
    static const std::uint32_t objectId = SpriteField("CGameObject", "m_id");
    if (Opt().freeDual && sprite && objectId) {
        const long long a[] = {Read<std::int32_t>(reinterpret_cast<Word>(sprite) + objectId)};
        CallLua("IEX_FreeDual_Targets", a, 1, 0);
    }
}

int HookDualButton(void* screen)
{
    const int engine = reinterpret_cast<int (*)(void*)>(g_dualButton)(screen);
    if (engine || !Opt().freeDual || (!g_selected && !kVSelectedCharacter))
        return engine;
    // CBaldurEngine::GetSelectedCharacter is virtual (include/ee/baldurengine.h): Windows has no symbol for it, the
    // slot is read from the screen's vtable there (MSVC: +0x1c0, IsDualClassButtonClickable 0x2a83fa).
    using SelectedFn = int (*)(void*, int);
    const auto selected = reinterpret_cast<SelectedFn>(
        g_selected ? g_selected : (*reinterpret_cast<Word* const*>(screen))[kVSelectedCharacter / sizeof(Word)]);
    const int portrait = selected(screen, 0);
    const long long a[] = {portrait};
    return CallLua("IEX_FreeDual_HasTarget", a, 1, 0) ? 1 : 0;
}

// The creature's class in its three AI types set to `cls` while the object lives (restored after): the engine's
// spell panel reads GetAIType() / m_startTypeAI to pick the shaman's priest book (UpdateChooseMagePanel,
// AddChosenSpellsToKnown).
struct ClassSwap {
    Word at[3] = {};
    std::uint8_t was[3] = {};
    ClassSwap(Word sprite, std::uint8_t cls)
    {
        static const std::uint32_t fields[3] = {SpriteField("CGameSprite", "m_typeAI"),
                                                SpriteField("CGameSprite", "m_liveTypeAI"),
                                                SpriteField("CGameSprite", "m_startTypeAI")};
        for (int i = 0; sprite && i < 3; ++i) {
            if (!fields[i])
                continue;
            at[i] = sprite + fields[i] + kTypeClass;
            was[i] = Read<std::uint8_t>(at[i]);
            Write<std::uint8_t>(at[i], cls);
        }
    }
    ~ClassSwap()
    {
        for (int i = 0; i < 3; ++i)
            if (at[i])
                Write<std::uint8_t>(at[i], was[i]);
    }
};

// Dual proficiency step: a switch on the new class with no case for paladin, bard,
// sorcerer, shaman. Paladin takes the fighter's path (no extra step). Bard, sorcerer and shaman take the mage's
// path (one spell panel at level 1, CHARGEN_CHOOSE_SPELLS) with the number of spells their class learns at level 1
// (IEX_FreeDual_SpellCount, the engine's GetBard / GetSorc / GetShamanExtraSpells cells), the fighter's when none;
// a shaman's panel and its Done (PANEL_DUAL_SPELLS) run with the class seen as shaman (priest book).
void HookDone(void* screen)
{
    const auto engine = reinterpret_cast<void (*)(void*)>(g_done);
    const Word s = reinterpret_cast<Word>(screen);
    if (!kScreenKnown || !screen || !Opt().freeDual) {
        engine(screen);
        return;
    }
    const std::int32_t step = Read<std::int32_t>(s + kScreenStep);
    const std::int32_t cls = Read<std::int32_t>(s + kScreenDualClass);
    const Word sprite = EditedSprite();
    if (step == kPanelDualSpells && cls == kShaman && sprite) {
        ClassSwap as(sprite, kShaman);
        engine(screen);
        return;
    }
    const bool other = cls == 5 || cls == 6 || cls == 19 || cls == kShaman;  // bard, paladin, sorcerer, shaman
    if (step == kPanelDualProficiencies && cls == kMage) {
        // The engine's own mage path empties the wizard book too: a bard becoming a mage keeps its spells.
        const long long id[] = {EditedSpriteId()};
        const bool saved = CallLua("IEX_FreeDual_SaveBook", id, 1, 0) > 0;
        engine(screen);
        if (saved)
            CallLua("IEX_FreeDual_RestoreBook", id, 1, 0);
        return;
    }
    if (step != kPanelDualProficiencies || !other) {
        engine(screen);
        return;
    }
    long long count = 0;
    if (cls != 6 && sprite && g_chooseMage) {
        const long long a[] = {cls};
        count = CallLua("IEX_FreeDual_SpellCount", a, 1, 0);
    }
    Write<std::int32_t>(s + kScreenDualClass, count > 0 ? kMage : kFighter);
    if (count > 0) {
        // The mage path empties the wizard book (RemoveAllSpellsMage) before its panel: a mage's spells are kept
        // aside and given back (lua/IEX_FreeDual.lua), so they stay known and are shown as known on the panel.
        const long long id[] = {EditedSpriteId()};
        const bool saved = CallLua("IEX_FreeDual_SaveBook", id, 1, 0) > 0;
        ClassSwap as(cls == kShaman ? sprite : 0, kShaman);
        engine(screen);
        if (saved)
            CallLua("IEX_FreeDual_RestoreBook", id, 1, 0);
        if (Read<std::int32_t>(s + kScreenStep) == kPanelDualSpells) {
            Write<std::int32_t>(s + kSpellsToPick, static_cast<std::int32_t>(count));
            reinterpret_cast<void (*)(void*, Word)>(g_chooseMage)(screen, sprite);
        }
    } else {
        engine(screen);
    }
    Write<std::int32_t>(s + kScreenDualClass, cls);
}

int HookGetDualClass(const void* rules, std::uint8_t a, std::uint8_t b, std::uint8_t* out)
{
    const int engine = reinterpret_cast<int (*)(const void*, std::uint8_t, std::uint8_t, std::uint8_t*)>(
        g_getDualClass)(rules, a, b, out);
    if (engine)
        return engine;
    const long long args[] = {a, b};
    const long long id = CallLua("IEX_FreeDual_ClassFor", args, 2, 0);
    if (id > 0 && id < 256) {
        *out = static_cast<std::uint8_t>(id);
        return 1;
    }
    return engine;
}

// Before the engine's MakeDualClass: for a pair it cannot make, the creature already gets the IEX class, its levels
// (old class kept, new class 1) and IEXDUAL, so the engine's own recomputation (THAC0, saves, spell slots, special
// abilities, lore) runs for the IEX class. The engine's switch has no case for it: it only sets XP to 0 and the old
// class's flag (none for an IEX ID: IEX sets it), then copies the levels and the class to the base stats and the AI types.
template <Word* Original>
void HookMakeDual(void* screen, void* sprite, std::uint8_t newClass)
{
    static const std::uint32_t start = SpriteField("CGameSprite", "m_startTypeAI");
    static const std::uint32_t derived = SpriteField("CGameSprite", "m_derivedStats");
    static const std::uint32_t objectId = SpriteField("CGameObject", "m_id");
    static const std::uint32_t baseStats = SpriteField("CGameSprite", "m_baseStats");
    static const std::uint32_t creFlags = SpriteField("CCreatureFileHeader", "m_flags");
    const auto engine = reinterpret_cast<void (*)(void*, void*, std::uint8_t)>(*Original);
    const Word s = reinterpret_cast<Word>(sprite);
    if (!Opt().freeDual || !s || !start || !derived || !objectId) {
        engine(screen, sprite, newClass);
        return;
    }
    const std::uint8_t old = Read<std::uint8_t>(s + start + kTypeClass);
    const long long args[] = {Read<std::int32_t>(s + objectId), old, newClass};
    const long long id = CallLua("IEX_FreeDual_Prepare", args, 3, 0);
    const Row* r = id > 0 && id < 256 ? Find(static_cast<std::uint8_t>(id)) : nullptr;
    if (!r || r->count != 2 || !Has(*r, old) || !Has(*r, newClass)) {
        engine(screen, sprite, newClass);
        return;
    }
    const Word cds = s + derived;
    const std::uint16_t oldLevel = Read<std::uint16_t>(cds + kStatsLevel1);
    for (int i = 0; i < 3; ++i)
        Write<std::uint16_t>(cds + kStatsLevel1 + 2 * i, 0);
    Write<std::uint16_t>(cds + kStatsLevel1 + 2 * Slot(*r, old), oldLevel);
    Write<std::uint16_t>(cds + kStatsLevel1 + 2 * Slot(*r, newClass), 1);
    Write<std::uint8_t>(s + start + kTypeClass, static_cast<std::uint8_t>(id));
    // The engine's switch sets the old class's CRE flag only in the case of that class, which an IEX ID never takes
    // (fighter 0x8, mage 0x10, cleric 0x20, thief 0x40, druid 0x80, ranger 0x100).
    std::uint32_t flag = 0;
    switch (old) {
    case 1: flag = 0x10; break;
    case 2: flag = 0x8; break;
    case 3: flag = 0x20; break;
    case 4: flag = 0x40; break;
    case 11: flag = 0x80; break;
    case 12: flag = 0x100; break;
    default: break;
    }
    if (flag && baseStats && creFlags) {
        const Word at = s + baseStats + creFlags;
        Write<std::uint32_t>(at, Read<std::uint32_t>(at) | flag);
    }
    engine(screen, sprite, newClass);
    Log("Free dual class: %u -> %u, class %lld, levels %u/1", old, newClass, id, oldLevel);
}

// IEX_FreeDual_Choice() -> the class picked on the dual-class panel (CScreenCreateChar::m_nDualClass), 0 = none or
// unknown.
int LuaChoice(lua_State* L)
{
    const Word screen = kScreenKnown ? CreateCharScreen() : 0;
    lua.pushinteger(L, screen ? Read<std::int32_t>(screen + kScreenDualClass) : 0);
    return 1;
}

// IEX_FreeDual_AddKnownMage(spriteId, resref, level 0-8) -> true when CGameSprite::AddKnownSpellMage was called.
int LuaAddKnownMage(lua_State* L)
{
    using GetShareFn = std::uint8_t (*)(int, Word*, bool);
    using AddFn = int (*)(Word, const void*, int);
    static const auto getShare = reinterpret_cast<GetShareFn>(Sym(kGetShare));
    static const auto add = reinterpret_cast<AddFn>(Sym("_ZN11CGameSprite17AddKnownSpellMageERK7CResRefi"));
    int a = 0, b = 0;
    const auto id = lua.tointegerx(L, 1, &a);
    const char* res = lua.tolstring(L, 2, nullptr);
    const auto level = lua.tointegerx(L, 3, &b);
    Word sprite = 0;
    bool ok = false;
    if (a && b && res && getShare && add && level >= 0 && level < 9 &&
        getShare(static_cast<int>(id), &sprite, false) == 0 && sprite) {
        char ref[8] = {};  // CResRef: 8 characters, upper case, zero padded
        for (int i = 0; i < 8 && res[i]; ++i)
            ref[i] = static_cast<char>(res[i] >= 'a' && res[i] <= 'z' ? res[i] - 32 : res[i]);
        add(sprite, ref, static_cast<int>(level));
        ok = true;
    }
    lua.pushboolean(L, ok ? 1 : 0);
    return 1;
}

} // namespace

// LOCALS IEXDUAL of the creature of `type` (CLASS.IDS of the old class), 0 for none.
std::uint8_t DualOld(const void* type)
{
    const Row* r = FindType(type);
    if (!r || r->count != 2)
        return 0;
    const Word sprite = SpriteOfType(type);
    if (!sprite)
        return 0;
    const int old = SpriteLocalInt(sprite, "IEXDUAL");
    return old > 0 && old < 256 && Has(*r, static_cast<std::uint8_t>(old)) ? static_cast<std::uint8_t>(old) : 0;
}

bool DualRegained(const void* type)
{
    const std::uint8_t old = DualOld(type);
    const Row* r = FindType(type);
    const Word sprite = old ? SpriteOfType(type) : 0;
    static const std::uint32_t derived = SpriteField("CGameSprite", "m_derivedStats");
    if (!sprite || !r || !derived)
        return false;
    const std::uint8_t active = r->sub[0] == old ? r->sub[1] : r->sub[0];
    const Word cds = sprite + derived;
    const auto level = [&](std::uint8_t sub) { return Read<std::uint16_t>(cds + kStatsLevel1 + 2 * Slot(*r, sub)); };
    return level(old) < level(active);
}

void ActiveInactive(const void* type, std::uint8_t* active, std::uint8_t* inactive)
{
    reinterpret_cast<void (*)(const void*, std::uint8_t*, std::uint8_t*)>(g_activeInactive)(type, active, inactive);
    const std::uint8_t old = DualOld(type);
    if (!old)
        return;
    const Row* r = FindType(type);
    *inactive = old;
    *active = r->sub[0] == old ? r->sub[1] : r->sub[0];
}

void FreeDualTargets(std::vector<HookTarget>& out)
{
    g_selected = Sym("_ZN13CBaldurEngine20GetSelectedCharacterEi");
    g_chooseMage = Sym("_ZN17CScreenCreateChar21UpdateChooseMagePanelEP11CGameSprite");
    // The active / inactive answer is needed by every IEX dual-classed creature, option on or off.
    constexpr const char* kActive = "_ZNK13CAIObjectType24GetActiveInactiveClassesERhS0_";
    g_activeInactive = Sym(kActive);
    if (engineTypes.CallSitesOf(kActive).empty())
        return;
    out.push_back({kActive, reinterpret_cast<const void*>(&HookActiveInactive), &g_activeInactive});
    struct T {
        const char* symbol;
        const void* hook;
        Word* original;
    };
    const T creation[] = {
        {"_ZN17CScreenCreateChar26UpdateChooseDualClassPanelEP11CGameSprite",
         reinterpret_cast<const void*>(&HookDualPanel), &g_dualPanel},
        {"_ZN16CScreenCharacter26IsDualClassButtonClickableEv", reinterpret_cast<const void*>(&HookDualButton),
         &g_dualButton},
        {"_ZN17CScreenCreateChar17OnDoneButtonClickEv", reinterpret_cast<const void*>(&HookDone), &g_done},
        {"_ZNK11CRuleTables12GetDualClassEhhRh", reinterpret_cast<const void*>(&HookGetDualClass), &g_getDualClass},
        {"_ZN17CScreenCreateChar13MakeDualClassEP11CGameSpriteh",
         reinterpret_cast<const void*>(&HookMakeDual<&g_makeDual>), &g_makeDual},
        {"_ZN16CScreenCharacter13MakeDualClassEP11CGameSpriteh",
         reinterpret_cast<const void*>(&HookMakeDual<&g_makeDualChar>), &g_makeDualChar},
    };
    // Only where the engine description lists all their call sites (Linux and Windows 2.7.3).
    for (const T& t : creation)
        if (engineTypes.CallSitesOf(t.symbol).empty())
            return;
    for (const T& t : creation)
        out.push_back({t.symbol, t.hook, t.original});
}

void FreeDualSetLua(lua_State* L)
{
    g_L = L;
    lua.pushcclosure(L, LuaChoice, 0);
    lua.setglobal(L, "IEX_FreeDual_Choice");
    lua.pushcclosure(L, LuaAddKnownMage, 0);
    lua.setglobal(L, "IEX_FreeDual_AddKnownMage");
}

} // namespace iex::multiclass
