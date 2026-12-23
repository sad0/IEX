#include "callsite_hook.h"
#include "log.h"
#include "lua_api.h"
#include "lua_objects.h"
#include "multiclass_internal.h"
#include "platform_memory.h"

#include <algorithm>
#include <cstdint>
#include <cstring>
#include <optional>
#include <vector>

// Creatures, items and scripts for the IEX multiclasses (multiclass.h). Engine behaviour reproduced from
// the BG2EE 2.7.3 binaries; each hook cites the function it stands in for. Every hook answers only
// for a class listed in IEXMULTI.2DA and otherwise calls the engine function with the same arguments.
//
// Not hooked here: CGameSprite::GetClassClosestToLeveling (@0x48ab80) has no direct call
// and no tail jump in the Linux binary (its address only appears in .symtab), so the call-site mechanism cannot
// reach it.

namespace iex::multiclass {

namespace {

// --- layouts -------------------------------------------------------------------------------------------------
// CGameObject::m_typeAI +0x30 (include/ee/gameobject.h:282; type CGameObject in both .iexd).
constexpr std::uint32_t kObjectTypeAI = 0x30;
// CGameSprite::m_derivedStats +0x1120 (include/ee/sprite.h:1702; type CGameSprite in both .iexd).
constexpr std::uint32_t kSpriteDerivedStats = 0x1120;
// CAIObjectType is 0x18 bytes (type CAIObjectType in both .iexd).
constexpr std::size_t kAITypeSize = 0x18;
#if defined(_WIN32)
// The Windows build differs (engine/win64-bg2ee-2.7.3.iexd): CGameSprite::m_liveTypeAI 0x4b50, m_startTypeAI
// 0x4b68, CBaldurChitin::m_pObjectGame 0x1090.
constexpr std::uint32_t kSpriteLiveTypeAI = 0x4b50;
constexpr std::uint32_t kSpriteStartTypeAI = 0x4b68;
constexpr std::uint32_t kChitinGame = 0x1090;
#else
// include/ee/sprite.h:1895-1896 and engine/linux64-bg2ee-2.7.3.iexd: m_liveTypeAI 0x4b38, m_startTypeAI 0x4b50;
// include/ee/chitin.h:143 and the .iexd: CBaldurChitin::m_pObjectGame 0x10e0.
constexpr std::uint32_t kSpriteLiveTypeAI = 0x4b38;
constexpr std::uint32_t kSpriteStartTypeAI = 0x4b50;
constexpr std::uint32_t kChitinGame = 0x10e0;
#endif

// STR_MULTICLASS_HEADER, fetched with CBaldurEngine::FetchString.
constexpr std::uint32_t kStrMulticlassHeader = 0xf0045b;

std::uint8_t ClassAt(Word sprite, std::uint32_t typeOffset)
{
    return Read<std::uint8_t>(sprite + typeOffset + kTypeClass);
}

template <typename F>
F Engine(Word fn)
{
    return reinterpret_cast<F>(fn);
}

template <typename F>
const void* Fn(F f)
{
    return reinterpret_cast<const void*>(f);
}

// --- engine helpers the hooks call (resolved in SpriteTargets, i.e. at install) ------------------------------

Word g_checkItemNotUsableByClass, g_getExperience, g_getExperienceEntry, g_addNewSpecialAbilities, g_removeNewSpecialAbilities,
    g_getSecretDoorDetection, g_ofType, g_getTurnUndeadLevel;

using AddClassAbilitiesFn = void (*)(void* sprite, std::uint8_t cls, std::int16_t levels, int feedback);
using RemoveClassAbilitiesFn = void (*)(void* sprite, std::uint8_t cls, std::int16_t levels);
AddClassAbilitiesFn g_addClassAbilities = nullptr;
RemoveClassAbilitiesFn g_removeClassAbilities = nullptr;

// GetExperience's text and Lua tables.
struct ExperienceApi {
    void (*ctor)(void* str, const char* text) = nullptr;           // CString::CString(const char*)
    void* (*append)(void* str, const char* text) = nullptr;        // CString::operator+=(const char*)
    void (*dtor)(void* str) = nullptr;                              // CString::~CString()
    void* (*fetch)(void* result, std::uint32_t strref) = nullptr;   // static CBaldurEngine::FetchString (both ABIs)
#if defined(_WIN32)
    void* (*entry)(void* sprite, void* result, int cls) = nullptr;  // CGameSprite::GetExperienceEntry(int)
#else
    void* (*entry)(void* result, void* sprite, int cls) = nullptr;
#endif
    int (*nextLevelXP)(const void* rules, std::uint8_t cls, std::uint8_t level) = nullptr;  // CRuleTables
    Word chitin = 0;  // &g_pBaldurChitin
    Word luaState = 0;  // &g_lua
    bool ready = false;
} g_exp;

void ResolveHelpers()
{
    g_addClassAbilities = Engine<AddClassAbilitiesFn>(Sym("_ZN11CGameSprite17AddClassAbilitiesEhsi"));
    g_removeClassAbilities = Engine<RemoveClassAbilitiesFn>(Sym("_ZN11CGameSprite20RemoveClassAbilitiesEhs"));
    g_exp.ctor = Engine<decltype(g_exp.ctor)>(Sym("_ZN7CStringC1EPKc"));
    g_exp.append = Engine<decltype(g_exp.append)>(Sym("_ZN7CStringpLEPKc"));
    g_exp.dtor = Engine<decltype(g_exp.dtor)>(Sym("_ZN7CStringD1Ev"));
    g_exp.fetch = Engine<decltype(g_exp.fetch)>(Sym("_ZN13CBaldurEngine11FetchStringEj"));
    g_exp.entry = Engine<decltype(g_exp.entry)>(Sym("_ZN11CGameSprite18GetExperienceEntryEi"));
    g_exp.nextLevelXP = Engine<decltype(g_exp.nextLevelXP)>(Sym("_ZNK11CRuleTables14GetNextLevelXPEhh"));
    g_exp.chitin = Sym("g_pBaldurChitin");
    g_exp.luaState = Sym("g_lua");
    g_exp.ready = g_exp.ctor && g_exp.append && g_exp.dtor && g_exp.fetch && g_exp.entry && g_exp.nextLevelXP &&
                  g_exp.chitin && g_exp.luaState && lua.createtable && lua.setfield && lua.getfield &&
                  lua.pushstring && lua.pushnumber && lua.pushboolean && lua.settop;
    if (!g_addClassAbilities || !g_removeClassAbilities)
        Log("Multiclass: Add/RemoveClassAbilities missing, IEX classes keep the engine's level-up abilities");
    if (!g_exp.ready)
        Log("Multiclass: GetExperience helpers missing, IEX classes keep the engine's record screen text");
}

// --- CInfGame::CheckItemNotUsableByClass (@0x2e8f70) -------------------------------
// The engine has no ITM bit for an IEX class (default: usable). AD&D multiclass rule: not usable if any sub-class
// may not use it. The engine function itself answers per sub-class, so its bit choice stays exact, including the
// fallen paladin (CRE flag 0x200) / fallen ranger (0x400) extra bit 0x800. Callers only test the result != 0.
// CheckItemUsableByClass inlines the class test only on its dual-class path, which an IEX
// class never takes (GetActiveInactiveClasses gives class, class).
std::uint32_t HookCheckItemNotUsableByClass(void* game, std::uint8_t cls, std::uint32_t notUsableBy,
                                            std::uint32_t creFlags)
{
    const auto engine = Engine<std::uint32_t (*)(void*, std::uint8_t, std::uint32_t, std::uint32_t)>(
        g_checkItemNotUsableByClass);
    if (const Row* r = Find(cls)) {
        // Restrictive (default): any part's bit forbids. Additive (option): forbidden only if every part's is set.
        const bool additive = Opt().items == ItemRule::Additive;
        std::uint32_t result = additive ? 1 : 0;
        for (int i = 0; i < r->count; ++i) {
            const std::uint32_t part = engine(game, r->sub[i], notUsableBy, creFlags);
            if (additive) {
                if (!part)
                    return 0;
            } else {
                result |= part;
            }
        }
        return result;
    }
    return engine(game, cls, notUsableBy, creFlags);
}

// --- CGameSprite::GetExperience (@0x489040) -----------------------------------
// The engine's own sub-class switch gives no class for an unknown ID. For an IEX class (never dual-classed) this is
// the engine's multi-class branch (1454-1572) with the table's sub-classes: the header, one GetExperienceEntry per
// class, the Lua "classlevel" table (first / second / third) and the "level" table. The engine's unused
// IsTypeOnList (1425) and its last GetNextLevelXP (1572, result never read) are left out.

class EngineString {
public:
    EngineString() = default;
    EngineString(const EngineString&) = delete;
    EngineString& operator=(const EngineString&) = delete;
    ~EngineString()
    {
        if (made_)
            g_exp.dtor(&data_);
    }
    void* Slot()
    {
        made_ = true;
        return &data_;
    }
    const char* Text() const
    {
        const char* s = reinterpret_cast<const char*>(data_);
        return s ? s : "";
    }

private:
    Word data_ = 0;
    bool made_ = false;
};

// One part's line (GetExperienceEntry), named after that part's kit when it has one (LOCALS IEXMCKIT2 / IEXMCKIT3 or
// the CRE kit): the engine names the CRE kit for every part whose class it is, and the class for the others.
void ExperienceEntry(EngineString& out, void* sprite, std::uint8_t cls)
{
    PartKitScope kit(sprite, cls);
#if defined(_WIN32)
    g_exp.entry(sprite, out.Slot(), cls);
#else
    g_exp.entry(out.Slot(), sprite, cls);
#endif
}

// p17::ClassLevelTable. lua_pushstring(key) + lua_settable(-3) on the table below is
// lua_setfield(-2, key), lua_pushstring(key) + lua_gettable(-2) is lua_getfield(-1, key).
void ClassLevelTable(lua_State* L, void* sprite, const char* name, std::uint8_t cls, std::uint32_t xp, int next,
                     int active)
{
    lua.createtable(L, 0, 0);
    lua.setfield(L, -2, name);
    lua.getfield(L, -1, name);
    EngineString entry;
    ExperienceEntry(entry, sprite, cls);
    lua.pushstring(L, entry.Text());
    lua.setfield(L, -2, "details");
    lua.pushnumber(L, static_cast<int>(xp));
    lua.setfield(L, -2, "xp");
    lua.pushnumber(L, next);
    lua.setfield(L, -2, "nextLvlXp");
    if (active >= 0) {
        lua.pushboolean(L, active);
        lua.setfield(L, -2, "active");
    }
    lua.settop(L, -2);
}

// Builds the record screen text into `result` (constructed here). False: helpers or game missing, nothing done.
bool ExperienceOf(void* result, void* sprite, const Row& r)
{
    if (!g_exp.ready)
        return false;
    lua_State* L = Read<lua_State*>(g_exp.luaState);
    const Word chitin = Read<Word>(g_exp.chitin);
    const Word rules = chitin ? Read<Word>(chitin + kChitinGame) : 0;  // CInfGame, CRuleTables at +0
    if (!L || !rules)
        return false;
    const auto self = reinterpret_cast<Word>(sprite);
    const Levels s = LevelsOf(self + kSpriteDerivedStats);
    std::uint8_t level[3] = {};
    std::uint32_t xp[3] = {};
    int next[3] = {};
    std::uint32_t remaining[3] = {};
    for (int i = 0; i < r.count; ++i) {
        level[i] = LevelOf(r, s, r.sub[i]);  // GetLevel(nClass, sub)
        xp[i] = XP(r, s);                    // GetXP(nClass, sub, nActive, nInactive)
        next[i] = g_exp.nextLevelXP(reinterpret_cast<const void*>(rules), r.sub[i],
                                    static_cast<std::uint8_t>(level[i] + 1));
        remaining[i] = static_cast<std::uint32_t>(next[i]) - xp[i];  // DWORD, as the engine
    }

    lua.createtable(L, 0, 0);  // 1431-1435
    lua.setfield(L, -2, "classlevel");
    lua.getfield(L, -1, "classlevel");

    g_exp.ctor(result, "");
    {
        EngineString header;  // 1521-1524
        g_exp.fetch(header.Slot(), kStrMulticlassHeader);
        g_exp.append(result, header.Text());
    }
    g_exp.append(result, "\n \n");
    for (int i = 0; i < r.count; ++i) {  // 1533-1548
        if (i != 0)
            g_exp.append(result, "\n");
        EngineString entry;
        ExperienceEntry(entry, sprite, r.sub[i]);
        g_exp.append(result, entry.Text());
        g_exp.append(result, "\n ");
    }
    const ExperiencePick pick = PickExperience(r.count, level, remaining);

    static const char* const kNames[] = {"first", "second", "third"};  // 1550-1567
    int lowest = next[0];
    for (int i = 0; i < r.count; ++i) {
        lowest = std::min(lowest, next[i]);
        ClassLevelTable(L, sprite, kNames[i], r.sub[i], xp[i], next[i], i == 0 ? -1 : 1);
    }

    lua.settop(L, -2);  // 1574-1589
    lua.createtable(L, 0, 0);
    lua.setfield(L, -2, "level");
    lua.getfield(L, -1, "level");
    lua.pushnumber(L, level[pick.highest]);
    lua.setfield(L, -2, "current");
    lua.pushnumber(L, static_cast<int>(xp[pick.nearest]));
    lua.setfield(L, -2, "xp");
    lua.pushnumber(L, lowest);
    lua.setfield(L, -2, "nextLvlXp");
    lua.settop(L, -2);
    return true;
}

// CGameSprite::GetExperienceEntry(int) (one part's record screen line, also called by the engine's own GetExperience
// for its multiclasses): the line names the CRE kit when its class is the part's. For a part of one of the engine's
// multiclasses whose kit sits in LOCALS IEXMCKIT2 / IEXMCKIT3 (KitPartsOf), the CRE kit is that part's kit for the
// call (PartKitScope; the creature's own CRE kit gives the engine's answer unchanged).
#if defined(_WIN32)
void* HookGetExperienceEntry(void* sprite, void* result, int cls)
{
    std::optional<PartKitScope> kit;
    if (!Find(ClassAt(reinterpret_cast<Word>(sprite), kSpriteLiveTypeAI)) &&
        KitPartsOf(ClassAt(reinterpret_cast<Word>(sprite), kSpriteLiveTypeAI)))
        kit.emplace(sprite, static_cast<std::uint8_t>(cls));
    return Engine<void* (*)(void*, void*, int)>(g_getExperienceEntry)(sprite, result, cls);
}
#else
void* HookGetExperienceEntry(void* result, void* sprite, int cls)
{
    std::optional<PartKitScope> kit;
    if (!Find(ClassAt(reinterpret_cast<Word>(sprite), kSpriteLiveTypeAI)) &&
        KitPartsOf(ClassAt(reinterpret_cast<Word>(sprite), kSpriteLiveTypeAI)))
        kit.emplace(sprite, static_cast<std::uint8_t>(cls));
    return Engine<void* (*)(void*, void*, int)>(g_getExperienceEntry)(result, sprite, cls);
}
#endif

// CString CGameSprite::GetExperience() returns through a hidden pointer: before `this` on the Itanium ABI, after
// it on the Microsoft one (as HookGetClassString in multiclass.cpp).
#if defined(_WIN32)
void* HookGetExperience(void* sprite, void* result)
{
    CareerScope career(nullptr, sprite, kCareerLevels);
    if (const Row* r = Find(ClassAt(reinterpret_cast<Word>(sprite), kSpriteLiveTypeAI)))
        if (ExperienceOf(result, sprite, *r))
            return result;
    return Engine<void* (*)(void*, void*)>(g_getExperience)(sprite, result);
}
#else
void* HookGetExperience(void* result, void* sprite)
{
    CareerScope career(nullptr, sprite, kCareerLevels);
    if (const Row* r = Find(ClassAt(reinterpret_cast<Word>(sprite), kSpriteLiveTypeAI)))
        if (ExperienceOf(result, sprite, *r))
            return result;
    return Engine<void* (*)(void*, void*)>(g_getExperience)(result, sprite);
}
#endif

// --- CGameSprite::AddNewSpecialAbilities (@0x49fb70) and RemoveNewSpecialAbilities
// (@0x48dec0) ------------------------------------------------------------------
// The engine switches on m_startTypeAI's class and, per sub-class, passes the change of its group level
// (warrior / wizard / rogue / priest) between m_derivedStats and the given stats to Add/RemoveClassAbilities
// (unknown IDs: fighter only). Group levels collide for IEX rows (paladin + ranger are both "warrior"), so each
// sub-class s uses its own level: GetLevel(class, s) in m_derivedStats minus in the given stats (BYTE - BYTE as a
// short, as p21::AddLevels / p18::*Delta), in level-slot order (the engine's order for its multiclasses is
// fixed per class and only changes the order of the feedback lines).
std::int16_t LevelDelta(const Row& r, Word sprite, const void* stats, std::uint8_t sub)
{
    const std::uint8_t now = LevelOf(r, LevelsOf(sprite + kSpriteDerivedStats), sub);
    const std::uint8_t before = LevelOf(r, LevelsOf(reinterpret_cast<Word>(stats)), sub);
    return static_cast<std::int16_t>(now - before);
}

void HookAddNewSpecialAbilities(void* sprite, void* oldStats, int feedback)
{
    const auto self = reinterpret_cast<Word>(sprite);
    if (const Row* r = Find(ClassAt(self, kSpriteStartTypeAI)); r && g_addClassAbilities) {
        AbilityScope scope(sprite);
        for (int i = 0; i < r->count; ++i)
            g_addClassAbilities(sprite, r->sub[i], LevelDelta(*r, self, oldStats, r->sub[i]), feedback);
        return;
    }
    Engine<void (*)(void*, void*, int)>(g_addNewSpecialAbilities)(sprite, oldStats, feedback);
}

void HookRemoveNewSpecialAbilities(void* sprite, void* stats)
{
    const auto self = reinterpret_cast<Word>(sprite);
    if (const Row* r = Find(ClassAt(self, kSpriteStartTypeAI)); r && g_removeClassAbilities) {
        AbilityScope scope(sprite);
        for (int i = 0; i < r->count; ++i)
            g_removeClassAbilities(sprite, r->sub[i], LevelDelta(*r, self, stats, r->sub[i]));
        return;
    }
    Engine<void (*)(void*, void*)>(g_removeNewSpecialAbilities)(sprite, stats);
}

// --- CGameSprite::GetSecretDoorDetection (@0x47e410) ------------------------------
// The engine gives every class > 21 (m_typeAI's class) the wizard row, then picks the race column and returns 100
// in detect-traps mode. Its answer is moved to the IEX class's row (SecretDoorRow) in the same column, so race,
// modal state and anything else the engine reads stay its own.
int HookGetSecretDoorDetection(void* sprite)
{
    const int chance = Engine<int (*)(void*)>(g_getSecretDoorDetection)(sprite);
    if (const Row* r = Find(ClassAt(reinterpret_cast<Word>(sprite), kObjectTypeAI)))
        return SecretDoorChance(SecretDoorRow(*r), chance);
    return chance;
}

// Set while CGameDialogEntry::Display shows a state none of whose replies holds (HookDialogDisplay below).
bool g_dialogByParts = false;

// --- CAIObjectType::OfType (@0x519cf0) -----------------------------------
// `this` is the creature's type, `type` the specifier. Only the class block (482-538) changes for a creature of an
// IEX class: a specifier class that is neither 0 nor the creature's ID matches by MatchesClassGroup. Every field
// test is a conjunction, so a class mismatch answers FALSE at once; on a match the engine function runs on a copy
// of the specifier whose class is the creature's own ID, which its class block accepts, so every other field
// (allegiance, general, race, specifics, gender, alignment, name, NOONE / non-sprite rules) is tested by the engine
// unchanged. The copy only changes SameType(*pType, ANYONE) when the class was the one difference, and that test
// only matters for NOT_SPRITE objects (class 255, never an IEX class). The copy shares the specifier's CString
// buffer, which OfType only reads (CString assignment from it, 579-597).
std::uint8_t HookOfType(const void* self, const void* type, int checkNonSprites, int noNonSprites, int deathMatch)
{
    const auto engine = Engine<std::uint8_t (*)(const void*, const void*, int, int, int)>(g_ofType);
    const std::uint8_t mine = Read<std::uint8_t>(reinterpret_cast<Word>(self) + kTypeClass);
    if (const Row* r = Find(mine)) {
        const std::uint8_t wanted = Read<std::uint8_t>(reinterpret_cast<Word>(type) + kTypeClass);
        if (wanted != 0 && wanted != mine) {
            if (!MatchesClassGroup(*r, wanted) && !(g_dialogByParts && MatchesClassByParts(*r, wanted)))
                return 0;
            alignas(8) std::uint8_t copy[kAITypeSize];
            std::memcpy(copy, type, kAITypeSize);
            copy[kTypeClass] = mine;
            return engine(self, copy, checkNonSprites, noNonSprites, deathMatch);
        }
    }
    return engine(self, type, checkNonSprites, noNonSprites, deathMatch);
}

// --- CGameSprite::GetTurnUndeadLevel (@0x475ff0) ------------------------------------
// A paladin turns at its level - 2, every other class at GetPriestLevel(class). An IEX class: the engine's answer
// (its priest part's level through the GetPriestLevel hook, 0 without one) or the paladin part's level - 2,
// whichever is higher.
int HookGetTurnUndeadLevel(void* sprite)
{
    const int engine = Engine<int (*)(void*)>(g_getTurnUndeadLevel)(sprite);
    const auto self = reinterpret_cast<Word>(sprite);
    const Row* r = Find(ClassAt(self, kObjectTypeAI));
    if (!r || !Has(*r, kPaladin))
        return engine;
    const int paladin = LevelOf(*r, LevelsOf(self + kSpriteDerivedStats), kPaladin) - 2;
    return std::max(engine, paladin);
}

// --- Dialogue fallback: CGameDialogEntry::Display (@0x562870, win 0x195fd0) --------------------------------------
// Display lists the replies of a state whose trigger holds (CGameDialogReply::Hold, @0x561b60, win 0x197580) and,
// when none does, shows "NO VALID REPLIES OR LINKS": the dialogue ends there. Game and mod dialogues test the
// protagonist's class against single classes and the engine's ten multiclasses, often with no reply for anything
// else (GAELAN.DLG 70 ends chapter 1 that way: issue IEX #10). For such a state only, Display runs with
// g_dialogByParts set, so a Class() test (CAIObjectType::OfType, HookOfType) of an IEX class also matches a class
// it has every part of (MatchesClassByParts). A state with at least one valid reply is shown as the engine does.
// Each reply is held once more beforehand: Display itself holds each one up to three times.
// CGameDialogEntry is a CPtrArray of CGameDialogReply*: the MFC
// fields come first after the vtable in both builds, m_pData +0x08, m_nSize +0x10.
constexpr std::uint32_t kEntryReplies = 0x08, kEntryCount = 0x10;
constexpr const char* kDialogDisplay = "_ZN16CGameDialogEntry7DisplayEP11CGameSpritejii7CResRef";
constexpr const char* kReplyHold = "_ZN16CGameDialogReply4HoldEP11CGameSprite";

Word g_dialogDisplay = 0, g_replyHold = 0;
int g_dialogFallbacks = 0;

bool AnyReplyHolds(void* entry, void* sprite)
{
    const auto hold = Engine<int (*)(void*, void*)>(g_replyHold);
    const int count = Read<int>(reinterpret_cast<Word>(entry) + kEntryCount);
    const Word replies = Read<Word>(reinterpret_cast<Word>(entry) + kEntryReplies);
    if (count <= 0 || !replies)
        return true;  // nothing to choose from: the engine's answer
    for (int i = 0; i < count; ++i) {
        const Word reply = Read<Word>(replies + static_cast<Word>(i) * sizeof(Word));
        if (reply && hold(reinterpret_cast<void*>(reply), sprite))
            return true;
    }
    return false;
}

// The last argument is the CResRef the engine passes by value (8 bytes): one register or stack slot in both ABIs,
// handed on unchanged.
void HookDialogDisplay(void* entry, void* sprite, std::uint32_t rgbNameColor, int unused, int noName,
                       std::uint64_t itemRes)
{
    const auto display = Engine<void (*)(void*, void*, std::uint32_t, int, int, std::uint64_t)>(g_dialogDisplay);
    if (g_dialogByParts || AnyReplyHolds(entry, sprite)) {
        display(entry, sprite, rgbNameColor, unused, noName, itemRes);
        return;
    }
    g_dialogByParts = true;
    display(entry, sprite, rgbNameColor, unused, noName, itemRes);
    g_dialogByParts = false;
    // numbered: Log writes a repeated line only once
    if (++g_dialogFallbacks <= 20)
        Log("Multiclass: a dialogue state with no valid reply was shown with class tests by parts (issue #10, %d)",
            g_dialogFallbacks);
}

std::int32_t Rel32(Word at)
{
    std::int32_t rel;
    std::memcpy(&rel, reinterpret_cast<const void*>(at), 4);
    return rel;
}

} // namespace

// Installed after the multiclass hooks; on its own (a failure only leaves dialogues as the engine shows them).
// Display's own calls of Reply::Hold confirm both addresses (the Windows one comes from the decompilation).
void InstallDialogFallback()
{
    g_dialogDisplay = Sym(kDialogDisplay);
    g_replyHold = Sym(kReplyHold);
    if (!g_dialogDisplay || !g_replyHold) {
        Log("Multiclass: dialogue fallback off (no Display / Reply::Hold in the engine description)");
        return;
    }
    int holds = 0;
    for (Word at = g_dialogDisplay; at < g_dialogDisplay + 0x1800; ++at)
        if (Read<std::uint8_t>(at) == 0xE8 && at + 5 + Rel32(at + 1) == g_replyHold)
            ++holds;
    if (holds < 3) {
        Log("Multiclass: dialogue fallback off (Display makes %d Reply::Hold calls, 3 expected)", holds);
        return;
    }
    std::vector<Word> sites;
    for (const auto& range : platform::ImageCodeRanges())
        for (Word at = range.first; at + 5 <= range.second; ++at)
            if (Read<std::uint8_t>(at) == 0xE8 && at + 5 + Rel32(at + 1) == g_dialogDisplay)
                sites.push_back(at);
    int hooked = 0;
    for (Word site : sites)
        hooked += HookCallSite(site, g_dialogDisplay, reinterpret_cast<const void*>(&HookDialogDisplay)) ? 1 : 0;
    Log("Multiclass: dialogue fallback: %d of %zu Display calls redirected", hooked, sites.size());
}

// IEX_Sprite_GetExperience(sprite) -> text, table: the record screen's experience text and the table it fills
// (classlevel.first / second / third = {details, xp, nextLvlXp[, active]}, level = {current, xp, nextLvlXp}), as
// CGameSprite::GetExperience gives them with IEX's hooks (IEX classes, career rules). nil when unavailable.
int LuaSpriteExperience(lua_State* L)
{
    const auto sprite = reinterpret_cast<void*>(ToObjectAddress(L, 1));
    if (!sprite || !g_getExperience || !g_exp.dtor) {
        lua.pushnil(L);
        return 1;
    }
    lua.createtable(L, 0, 2);  // GetExperience writes its tables into the table on top of the stack
    Word text = 0;             // the CString it returns
#if defined(_WIN32)
    HookGetExperience(sprite, &text);
#else
    HookGetExperience(&text, sprite);
#endif
    lua.pushstring(L, text ? reinterpret_cast<const char*>(text) : "");
    g_exp.dtor(&text);
    lua.pushvalue(L, -2);
    return 2;
}

// IEX_Multiclass_PartKits(sprite) -> { {class = <CLASS.IDS part>, kit = <kit>}, ... } in part order, or nil for a
// class whose kits IEX does not keep one per part (KitPartsOf: an IEX class or one of the engine's multiclasses). kit has the format of CDerivedStats.m_nKit ((CRE upper word << 16) | lower word:
// KIT_TRUECLASS 0x4000 for none). Lua uses it to show action bar listeners of mods each part's kit
// (lua/IEX_ActionbarParts.lua).
int LuaPartKits(lua_State* L)
{
    const Word sprite = ToObjectAddress(L, 1);
    const Row* r = sprite ? KitPartsOf(ClassOfSprite(sprite)) : nullptr;
    const void* rules = r ? GameRules() : nullptr;
    if (!rules) {
        lua.pushnil(L);
        return 1;
    }
    lua.createtable(L, r->count, 0);
    for (int i = 0; i < r->count; ++i) {
        const std::uint32_t kit = PartKit(sprite, rules, r->sub[i]);
        lua.createtable(L, 0, 2);
        lua.pushinteger(L, r->sub[i]);
        lua.setfield(L, -2, "class");
        lua.pushinteger(L, static_cast<lua_Integer>(kit));
        lua.setfield(L, -2, "kit");
        lua.rawseti(L, -2, i + 1);
    }
    return 1;
}

// IEX_Career_Relevel(sprite): the levels the creature's start class gives for its experience, from level 0, and its
// base THAC0, as CScreenCreateChar::CompleteCharacterClass sets them after the class choice (CScreenCreateCharU3a.cpp
// :473-495; THAC0 a few lines on). For the creation sprite, once a mod has set career rules after that point (Race &
// Class onConfirm). Returns the three levels.
int LuaCareerRelevel(lua_State* L)
{
    const Word sprite = ToObjectAddress(L, 1);
    const void* rules = GameRules();
    if (!sprite || !rules) {
        lua.pushnil(L);
        return 1;
    }
    constexpr std::uint32_t kLevel1 = 0x46, kLevel2 = 0x48, kLevel3 = 0x4a;  // CDerivedStats m_nLevel1..3 (u16)
    constexpr std::uint32_t kBase = 0x560;                                      // CGameSprite::m_baseStats
    constexpr std::uint32_t kBaseLevel1 = 0x22c, kBaseTHAC0 = 0x4a;           // CCreatureFileHeader
    const Word cds = sprite + kSpriteDerivedStats;
    const void* type = reinterpret_cast<const void*>(sprite + kSpriteStartTypeAI);
    CareerScope career(nullptr, reinterpret_cast<void*>(sprite), kCareerLevels | kCareerTHAC0);
    for (std::uint32_t off : {kLevel1, kLevel2, kLevel3})
        *reinterpret_cast<std::uint16_t*>(cds + off) = 0;
    RulesNextLevel(rules, type, reinterpret_cast<void*>(cds));
    for (int i = 0; i < 3; ++i) {
        const std::uint16_t level = *reinterpret_cast<std::uint16_t*>(cds + kLevel1 + 2 * i);
        *reinterpret_cast<std::uint8_t*>(sprite + kBase + kBaseLevel1 + i) = static_cast<std::uint8_t>(level);
    }
    const int thac0 = RulesTHAC0(rules, type, reinterpret_cast<void*>(cds));
    if (thac0 > 0 && thac0 < 256)
        *reinterpret_cast<std::uint8_t*>(sprite + kBase + kBaseTHAC0) = static_cast<std::uint8_t>(thac0);
    for (std::uint32_t off : {kLevel1, kLevel2, kLevel3})
        lua.pushinteger(L, *reinterpret_cast<std::uint16_t*>(cds + off));
    return 3;
}

void SpriteTargets(std::vector<HookTarget>& out)
{
    ResolveHelpers();
    out.push_back({"_ZN8CInfGame25CheckItemNotUsableByClassEhjj", Fn(&HookCheckItemNotUsableByClass),
                   &g_checkItemNotUsableByClass});
    out.push_back({"_ZN11CGameSprite13GetExperienceEv", Fn(&HookGetExperience), &g_getExperience});
    out.push_back({"_ZN11CGameSprite18GetExperienceEntryEi", Fn(&HookGetExperienceEntry), &g_getExperienceEntry});
    out.push_back({"_ZN11CGameSprite22AddNewSpecialAbilitiesER13CDerivedStatsi", Fn(&HookAddNewSpecialAbilities),
                   &g_addNewSpecialAbilities});
    out.push_back({"_ZN11CGameSprite25RemoveNewSpecialAbilitiesER13CDerivedStats",
                   Fn(&HookRemoveNewSpecialAbilities), &g_removeNewSpecialAbilities});
    out.push_back({"_ZN11CGameSprite22GetSecretDoorDetectionEv", Fn(&HookGetSecretDoorDetection),
                   &g_getSecretDoorDetection});
    out.push_back({"_ZNK13CAIObjectType6OfTypeEPKS_iii", Fn(&HookOfType), &g_ofType});
    out.push_back({"_ZN11CGameSprite18GetTurnUndeadLevelEv", Fn(&HookGetTurnUndeadLevel), &g_getTurnUndeadLevel});
}

} // namespace iex::multiclass
