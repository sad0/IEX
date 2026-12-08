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
     g_makeDualChar = 0, g_selected = 0, g_chooseMage = 0, g_removeAbilities = 0, g_removeAbilitiesChar = 0;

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
    if (Opt().AnyDual() && sprite && objectId) {
        const long long a[] = {Read<std::int32_t>(reinterpret_cast<Word>(sprite) + objectId)};
        CallLua("IEX_FreeDual_Targets", a, 1, 0);
    }
}

int HookDualButton(void* screen)
{
    const int engine = reinterpret_cast<int (*)(void*)>(g_dualButton)(screen);
    if (engine || !Opt().AnyDual() || (!g_selected && !kVSelectedCharacter))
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

// The two classes of a two-class class (IEX row or vanilla multiclass) in level slot order; 0 for anything else.
int TwoParts(std::uint8_t cls, std::uint8_t out[2])
{
    if (const Row* r = Find(cls); r && r->count == 2) {
        out[0] = r->sub[0];
        out[1] = r->sub[1];
        return 2;
    }
    for (int i = 0; i < kVanillaMultis; ++i)
        if (kVanillaMultiIds[i] == cls && kVanillaMultiParts[i].sub[2] == 0) {
            out[0] = kVanillaMultiParts[i].sub[0];
            out[1] = kVanillaMultiParts[i].sub[1];
            return 2;
        }
    return 0;
}

// Extended dual-class into a multiclass (docs/FREE_DUAL_EXT.md): the class whose path the engine's dual steps take for
// a two-class choice. One spell panel only: mage first (the engine's own), then bard, sorcerer, shaman (IEX's); else a
// ranger's hated race; else the fighter's path (no extra step). A second spell class learns its spells at its next
// level, as an IEX multiclass made at creation.
std::int32_t PathClass(std::int32_t choice)
{
    std::uint8_t p[2] = {};
    if (choice <= 0 || choice > 255 || TwoParts(static_cast<std::uint8_t>(choice), p) != 2)
        return choice;
    const auto has = [&](std::uint8_t c) { return p[0] == c || p[1] == c; };
    for (std::uint8_t c : {kMage, kBard, kSorcerer, kShaman, kRanger})
        if (has(c))
            return c;
    return kFighter;
}

// Puts the dual-class choice back when a step ran with its path class.
struct ChoiceGuard {
    Word at;
    std::int32_t choice;
    ~ChoiceGuard() { Write<std::int32_t>(at, choice); }
};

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
    if (!kScreenKnown || !screen || !Opt().AnyDual()) {
        engine(screen);
        return;
    }
    const std::int32_t step = Read<std::int32_t>(s + kScreenStep);
    // A two-class choice (dual-class into a multiclass) runs the steps of its path class, then gets its choice back.
    const std::int32_t choice = Read<std::int32_t>(s + kScreenDualClass);
    // Only the proficiency and spell steps: the confirm step (GetDualClass, MakeDualClass) needs the choice itself.
    const bool pathStep = step == kPanelDualProficiencies || step == kPanelDualSpells;
    const std::int32_t cls = pathStep ? PathClass(choice) : choice;
    ChoiceGuard guard{s + kScreenDualClass, choice};
    Write<std::int32_t>(s + kScreenDualClass, cls);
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

// RemoveAbilities(sprite, m_nDualClass, 1), called just before MakeDualClass (the
// CScreenCharacter one in OnErrorButtonClick): it clears the wizard / priest books, thief skills and racial enemy
// that neither the current class (m_liveTypeAI) nor the new class uses. An extended dual-class (docs/FREE_DUAL_EXT.md)
// has two old classes (a two-class source) or two new ones (into a multiclass): the engine would test the IEX ID or
// the two-class class and clear a book its old or new classes use. It runs with the two base classes that keep what
// any of them uses (RemoveAbilitiesPair), m_liveTypeAI set to the first while it runs. RemoveNewSpecialAbilities
// reads m_startTypeAI, left as it is.
template <Word* Original>
void HookRemoveAbilities(void* screen, void* sprite, int newClass, int refresh)
{
    static const std::uint32_t live = SpriteField("CGameSprite", "m_liveTypeAI");
    const auto engine = reinterpret_cast<void (*)(void*, void*, int, int)>(*Original);
    const Word s = reinterpret_cast<Word>(sprite);
    if (!Opt().dualExt || !s || !live || newClass <= 0 || newClass > 255) {
        engine(screen, sprite, newClass, refresh);
        return;
    }
    const Word at = s + live + kTypeClass;
    const std::uint8_t cur = Read<std::uint8_t>(at);
    std::uint8_t classes[4] = {};
    int n = TwoParts(cur, classes);
    if (n == 0)
        classes[n++] = cur;
    std::uint8_t news[2] = {};
    const int nNew = TwoParts(static_cast<std::uint8_t>(newClass), news);
    if (n == 1 && nNew == 0) {  // single -> single: the engine's own case
        engine(screen, sprite, newClass, refresh);
        return;
    }
    if (nNew == 0)
        classes[n++] = static_cast<std::uint8_t>(newClass);
    for (int i = 0; i < nNew; ++i)
        classes[n++] = news[i];
    std::uint8_t first = 0, second = 0;
    RemoveAbilitiesPair(classes, n, first, second);
    Write<std::uint8_t>(at, first);
    engine(screen, sprite, second, refresh);
    Write<std::uint8_t>(at, cur);
    Log("Extended dual class: RemoveAbilities %u -> %d run as %u -> %u", cur, newClass, first, second);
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
    if (!Opt().AnyDual() || !s || !start || !derived || !objectId) {
        engine(screen, sprite, newClass);
        return;
    }
    const std::uint8_t old = Read<std::uint8_t>(s + start + kTypeClass);
    const long long args[] = {Read<std::int32_t>(s + objectId), old, newClass};
    const long long id = CallLua("IEX_FreeDual_Prepare", args, 3, 0);
    const Row* r = id > 0 && id < 256 ? Find(static_cast<std::uint8_t>(id)) : nullptr;
    // The old classes and their level slots: a single class (step 2), or the two classes of a vanilla or IEX
    // multiclass / dual-class (extended, docs/FREE_DUAL_EXT.md), whose levels are in the slots of its class.
    std::uint8_t olds[2] = {old, 0};
    int nOld = 1;
    if (const Row* from = Find(old); from && from->count == 2) {
        olds[0] = from->sub[0];
        olds[1] = from->sub[1];
        nOld = 2;
    } else {
        for (int i = 0; i < kVanillaMultis; ++i)
            if (kVanillaMultiIds[i] == old && kVanillaMultiParts[i].sub[2] == 0) {
                olds[0] = kVanillaMultiParts[i].sub[0];
                olds[1] = kVanillaMultiParts[i].sub[1];
                nOld = 2;
            }
    }
    std::uint8_t news[2] = {newClass, 0};
    int nNew = 1;
    if (nOld == 1 && TwoParts(newClass, news) == 2)
        nNew = 2;  // extended: a single class dual-classed into a two-class class
    else
        news[0] = newClass;
    bool ok = r && r->count == nOld + nNew;
    for (int i = 0; ok && i < nNew; ++i)
        ok = Has(*r, news[i]);
    for (int i = 0; ok && i < nOld; ++i)
        ok = Has(*r, olds[i]) && olds[i] != news[0] && olds[i] != news[1];
    if (!ok) {
        engine(screen, sprite, newClass);
        return;
    }
    const Word cds = s + derived;
    std::uint16_t oldLevels[2] = {};
    for (int i = 0; i < nOld; ++i)
        oldLevels[i] = Read<std::uint16_t>(cds + kStatsLevel1 + 2 * i);  // slot i of the old class
    for (int i = 0; i < 3; ++i)
        Write<std::uint16_t>(cds + kStatsLevel1 + 2 * i, 0);
    for (int i = 0; i < nOld; ++i)
        Write<std::uint16_t>(cds + kStatsLevel1 + 2 * Slot(*r, olds[i]), oldLevels[i]);
    for (int i = 0; i < nNew; ++i)
        Write<std::uint16_t>(cds + kStatsLevel1 + 2 * Slot(*r, news[i]), 1);
    const std::uint16_t oldLevel = oldLevels[0];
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
    // Into a multiclass: the engine's MakeDualClass reads the new class only for the priest / wizard spell slots, the
    // level 1 priest spells and the new class's special abilities (its switch on the old class never meets the IEX
    // ID): it runs with the pair's priest part (spells only given here), else its wizard part, else its first part.
    std::uint8_t engineNew = newClass;
    if (nNew == 2) {
        engineNew = news[0];
        for (int i = 1; i >= 0; --i) {
            const std::uint8_t c = news[i];
            if (c == kMage || c == kBard || c == kSorcerer)
                engineNew = c;
        }
        for (int i = 1; i >= 0; --i) {
            const std::uint8_t c = news[i];
            if (c == kCleric || c == kDruid || c == kPaladin || c == kRanger || c == kShaman)
                engineNew = c;
        }
    }
    engine(screen, sprite, engineNew);
    if (nNew == 2)
        Log("Extended dual class: %u %u -> %u (%u + %u), class %lld, engine part %u", old, oldLevel, newClass, news[0],
            news[1], id, engineNew);
    else if (nOld == 2)
        Log("Extended dual class: %u (%u %u / %u %u) -> %u, class %lld", old, olds[0], oldLevels[0], olds[1],
            oldLevels[1], newClass, id);
    else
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

// The IEX dual-class state of the creature of `type` (docs/FREE_DUAL_EXT.md): LOCALS IEXDUAL = the first old class,
// IEXDUAL2 = the second (a multiclass dual-classed, or a dual-class dual-classed again), both parts of its IEX class;
// the other parts are the new classes. Shapes: 2 parts = 1 old + 1 new (step 2); 3 parts = 2 old + 1 new, or 1 old +
// 2 new (dual-classed into a multiclass). False when the creature is not an IEX dual-class.
bool DualOf(const void* type, Dual& d)
{
    d = Dual{};
    const Row* r = FindType(type);
    if (!r || r->count < 2)
        return false;
    const Word sprite = SpriteOfType(type);
    static const std::uint32_t derived = SpriteField("CGameSprite", "m_derivedStats");
    if (!sprite || !derived)
        return false;
    const int o1 = SpriteLocalInt(sprite, "IEXDUAL"), o2 = SpriteLocalInt(sprite, "IEXDUAL2");
    const auto part = [&](int c) { return c > 0 && c < 256 && Has(*r, static_cast<std::uint8_t>(c)); };
    if (!part(o1))
        return false;
    d.r = r;
    d.cds = sprite + derived;
    d.old[d.olds++] = static_cast<std::uint8_t>(o1);
    if (r->count == 3 && part(o2) && o2 != o1)
        d.old[d.olds++] = static_cast<std::uint8_t>(o2);
    for (int i = 0; i < r->count; ++i)
        if (!d.IsOld(r->sub[i]))
            d.nw[d.news++] = r->sub[i];
    return d.news > 0;
}

std::uint16_t Dual::Level(std::uint8_t sub) const
{
    return Read<std::uint16_t>(cds + kStatsLevel1 + 2 * Slot(*r, sub));
}

bool Dual::IsOld(std::uint8_t sub) const
{
    for (int i = 0; i < olds; ++i)
        if (old[i] == sub)
            return true;
    return false;
}

std::uint16_t Dual::NewLevel() const
{
    // John (2026-12-07): with two new classes, the highest one counts.
    std::uint16_t m = 0;
    for (int i = 0; i < news; ++i)
        if (Level(nw[i]) > m)
            m = Level(nw[i]);
    return m;
}

// John (2026-12-07): each old class comes back on its own, once the new class's level is above its own.
bool Dual::Regained(std::uint8_t sub) const
{
    return IsOld(sub) && Level(sub) < NewLevel();
}

// The pair the engine's 80 sites get: (new class, old class). With two old classes, the highest-level one still
// unusable, else the highest-level one: the engine's level tests (hit points only past the old level, thief
// skills, proficiencies) then hold until the last old class is back. With two new classes, the highest-level one.
void Dual::Pair(std::uint8_t* active, std::uint8_t* inactive) const
{
    std::uint8_t best = nw[0];
    for (int i = 1; i < news; ++i)
        if (Level(nw[i]) > Level(best))
            best = nw[i];
    std::uint8_t pick = 0;
    for (int pass = 0; pass < 2 && !pick; ++pass)
        for (int i = 0; i < olds; ++i)
            if ((pass == 1 || !Regained(old[i])) && (!pick || Level(old[i]) > Level(pick)))
                pick = old[i];
    *active = best;
    *inactive = pick;
}

// LOCALS IEXDUAL of the creature of `type` (CLASS.IDS of the first old class), 0 for none.
std::uint8_t DualOld(const void* type)
{
    Dual d;
    return DualOf(type, d) ? d.old[0] : 0;
}

bool DualRegained(const void* type)
{
    Dual d;
    return DualOf(type, d) && d.Regained(d.old[0]);
}

namespace {
// The last IEX dual-class answered (engine functions ask GetActiveInactiveClasses, then GetXP with the pair, which
// carries no creature): GetXP finds the creature's old and new classes here.
thread_local Dual t_last;
thread_local std::uint8_t t_lastActive = 0, t_lastInactive = 0;
} // namespace

void ActiveInactive(const void* type, std::uint8_t* active, std::uint8_t* inactive)
{
    reinterpret_cast<void (*)(const void*, std::uint8_t*, std::uint8_t*)>(g_activeInactive)(type, active, inactive);
    Dual d;
    if (DualOf(type, d)) {
        d.Pair(active, inactive);
        t_last = d;
        t_lastActive = *active;
        t_lastInactive = *inactive;
    }
}

const Dual* LastDual(const Row* r, std::uint8_t active, std::uint8_t inactive)
{
    return t_last.r == r && t_lastActive == active && t_lastInactive == inactive ? &t_last : nullptr;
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
    // Extended dual-class only, each where its call site is known (Linux; not yet in the Windows description).
    const T optional[] = {
        {"_ZN17CScreenCreateChar15RemoveAbilitiesEP11CGameSpriteii",
         reinterpret_cast<const void*>(&HookRemoveAbilities<&g_removeAbilities>), &g_removeAbilities},
        {"_ZN16CScreenCharacter15RemoveAbilitiesEP11CGameSpriteii",
         reinterpret_cast<const void*>(&HookRemoveAbilities<&g_removeAbilitiesChar>), &g_removeAbilitiesChar},
    };
    for (const T& t : optional)
        if (!engineTypes.CallSitesOf(t.symbol).empty())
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
