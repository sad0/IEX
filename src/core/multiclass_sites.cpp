#include "engine_types.h"
#include "hook_points.h"
#include "log.h"
#include "multiclass_internal.h"

#include <algorithm>
#include <cstdint>
#include <new>
#include <vector>

// Class tests inside engine functions (docs/MULTICLASS_SITES.md). The engine reads the class with
// CAIObjectType::GetClass() and compares it with one CLASS.IDS value: GetClass() == CLASS_MONK gives the monk's
// fist item, GetClass() == CLASS_SORCERER spends a sorcerer's cast from its known spells. Those calls are redirected
// one by one (`const IEX.mc.site.<kind>.<i>` records of the engine description, written by
// tools/multiclass/class_sites.py) to a hook that answers the base class the code is about when the creature's IEX
// class has that part, so the engine's own code runs for the part. A few other single call sites get a hook of
// their own (`const IEX.mc.call.<kind>.<i>`).

namespace iex::multiclass {

namespace {

constexpr const char* kGetClass = "_ZNK13CAIObjectType8GetClassEv";
constexpr const char* kGetAverageLevel = "_ZN13CDerivedStats15GetAverageLevelEh";
constexpr const char* kGetActiveInactive = "_ZNK13CAIObjectType24GetActiveInactiveClassesERhS0_";

Word g_getClass = 0;
Word g_getAverageLevel = 0;
Word g_getActiveInactive = 0;
constexpr const char* kIsUsableSubClass = "_ZNK13CAIObjectType16IsUsableSubClassEhi";
Word g_isUsable = 0;

std::uint8_t EngineClass(const void* type)
{
    return reinterpret_cast<std::uint8_t (*)(const void*)>(g_getClass)(type);
}

// GetClass() at a site that compares the result with P (then Q...): P when it is a part of the IEX class.
template <std::uint8_t... P>
std::uint8_t ClassAs(const void* type)
{
    const std::uint8_t cls = EngineClass(type);
    if (const Row* r = Find(cls)) {
        std::uint8_t found = 0;
        ((found == 0 && Has(*r, P) ? (found = P) : 0), ...);
        if (found)
            return found;
    }
    return cls;
}

// GetClass() compared with a vanilla multi-class V: V when the IEX class has all of V's parts P...
template <std::uint8_t V, std::uint8_t... P>
std::uint8_t ClassAsMulti(const void* type)
{
    const std::uint8_t cls = EngineClass(type);
    if (const Row* r = Find(cls); r && (Has(*r, P) && ...))
        return V;
    return cls;
}

// GetClass() before a class mask test: Yes when the IEX class has one of the parts P, else No.
template <std::uint8_t Yes, std::uint8_t No, std::uint8_t... P>
std::uint8_t ClassAnyOf(const void* type)
{
    const std::uint8_t cls = EngineClass(type);
    if (const Row* r = Find(cls))
        return (Has(*r, P) || ...) ? Yes : No;
    return cls;
}

// Cast Spell button: CLERIC_MAGE / FIGHTER_MAGE_CLERIC get the quick spell list of
// both books. CLERIC_MAGE for an IEX class with a wizard book part (mage, bard, sorcerer) and a priest one (cleric,
// druid, shaman, paladin, ranger).
std::uint8_t ClassTwoBooks(const void* type)
{
    const std::uint8_t cls = EngineClass(type);
    if (const Row* r = Find(cls)) {
        const bool wizard = Has(*r, kMage) || Has(*r, kBard) || Has(*r, kSorcerer);
        const bool priest = Has(*r, kCleric) || Has(*r, kDruid) || Has(*r, kShaman) || Has(*r, kPaladin) ||
                            Has(*r, kRanger);
        if (wizard && priest)
            return 14;
    }
    return cls;
}

// --- character creation flow (CScreenCreateChar::OnDoneButtonClick, the 2.7.3 binaries) ---
// The steps after the proficiencies are chosen by class: spells to learn (wizard book, or a shaman's priest book),
// spells to memorize, the ranger's hated race. Each test gets the engine class whose path an IEX class follows:
//   proficiencies done: wizard book part -> learn wizard spells (MAGE), else shaman -> learn priest spells (SHAMAN),
//     else cleric / druid -> memorize priest spells (CLERIC), else ranger -> hated race (RANGER), else done;
//   wizard spells learnt: sorcerer -> no memorizing (SORCERER), priest spells memorized at the end;
//   wizard spells memorized: priest or ranger part -> memorize priest spells (CLERIC_MAGE), else done;
//   priest spells memorized: ranger part -> hated race (CLERIC_RANGER), else done.
// A shaman with a wizard book part learns wizard spells only at creation (its priest spells at the next level).
struct Book {
    bool mage = false, sorcerer = false, bard = false, shaman = false, priest = false, ranger = false;
    bool Wizard() const { return mage || sorcerer || bard; }
};

Book BookOf(const Row& r)
{
    Book b;
    b.mage = Has(r, kMage);
    b.sorcerer = Has(r, kSorcerer);
    b.bard = Has(r, kBard);
    b.shaman = Has(r, kShaman);
    b.priest = Has(r, kCleric) || Has(r, kDruid);
    b.ranger = Has(r, kRanger);
    return b;
}

// The spell book of the creation spell screens: MAGE, SORCERER or BARD (wizard extra spells of that class), SHAMAN
// (priest book), else the class (ResetChooseMagePanel, AddChosenSpellsToKnown, the shaman test of the learn step).
std::uint8_t BookClass(const Row& r, std::uint8_t cls)
{
    const Book b = BookOf(r);
    if (b.mage)
        return kMage;
    if (b.sorcerer)
        return kSorcerer;
    if (b.bard)
        return kBard;
    if (b.shaman)
        return kShaman;
    return cls;
}

std::uint8_t ClassBook(const void* type)
{
    const std::uint8_t cls = EngineClass(type);
    const Row* r = Find(cls);
    return r ? BookClass(*r, cls) : cls;
}

std::uint8_t ClassAfterProficiencies(const void* type)
{
    const std::uint8_t cls = EngineClass(type);
    const Row* r = Find(cls);
    if (!r)
        return cls;
    const Book b = BookOf(*r);
    if (b.Wizard())
        return kMage;
    if (b.shaman)
        return kShaman;
    if (b.priest)
        return kCleric;
    if (b.ranger)
        return kRanger;
    return kFighter;
}

std::uint8_t ClassAfterLearning(const void* type)
{
    const std::uint8_t cls = EngineClass(type);
    const Row* r = Find(cls);
    if (!r)
        return cls;
    const std::uint8_t book = BookClass(*r, cls);
    // A sorcerer part never memorizes: SORCERER ends the steps there (no path learns wizard spells and then memorizes
    // priest spells only). A priest part's spells are memorized at the end of creation (CompleteCharacterWrapup,
    // site.wrapPriest); a ranger part gets no hated race step.
    return book;
}

std::uint8_t ClassAfterWizardMemorize(const void* type)
{
    const std::uint8_t cls = EngineClass(type);
    const Row* r = Find(cls);
    if (!r)
        return cls;
    const Book b = BookOf(*r);
    return b.priest || b.ranger ? 14 /* CLERIC_MAGE */ : kMage;
}

std::uint8_t ClassAfterPriestMemorize(const void* type)
{
    const std::uint8_t cls = EngineClass(type);
    const Row* r = Find(cls);
    if (!r)
        return cls;
    return BookOf(*r).ranger ? 18 /* CLERIC_RANGER */ : kCleric;
}

// Thief skill points of a level-up (ResetLevelUpPanel switch): the branch of the
// part that gets them: thief (its level-up points), monk, ranger (move silently / hide by level), bard (SKILLBRD
// pick pockets by LEVEL: only when the bard is the first part), shaman (detect illusion).
std::uint8_t LevelUpSkillsBranch(std::uint8_t cls, const Row* r)
{
    if (!r)
        return cls;
    if (Has(*r, kThief))
        return kThief;
    if (Has(*r, kMonk))
        return kMonk;
    if (Has(*r, kRanger))
        return kRanger;
    if (r->sub[0] == kBard)
        return kBard;
    if (Has(*r, kShaman))
        return kShaman;
    return cls;
}

// saBardSkillPoints (Skills and Abilities #12, M_MOTHI9.lua; docs/SA_SKILLS.md). The bard branch of the switch gives
// SKILLBRD.2DA's Pick Pockets for the new level (overwriting the points the player put there), Set Traps 100, then
// m_nExtraSkillPoints = GetThiefSkillsStart - old bard level x GetThiefSkillsLevelUp (C4:823-829): with a THIEFSKL
// row for the bard (the mod's BARD 20 15) that is +5, -10, -25... ResetLevelUpPanel's hook notes the creature and its
// Pick Pockets; the switch's class test arms the fix when it takes the bard branch; GetThiefSkillsStart (one call in
// ResetLevelUpPanel, in the block the bard branch ends in, after the SKILLBRD write and before the race / kit
// percentages) then puts Pick Pockets back and answers new level x LEVEL_POINTS, so the pool is (new - old) x
// LEVEL_POINTS, as a thief's. Set Traps stays as the engine sets it. Game thread only.
constexpr std::uint32_t kPickPockets = 0x62;  // CCreatureFileHeader (CRE 0x6a), both builds (C4:44)

struct BardLevelUp {
    Word sprite = 0;
    const Row* row = nullptr;  // IEX class with the bard as its first part, nullptr for the bard (5) itself
    std::uint8_t pickPockets = 0;
    bool armed = false;
};
thread_local BardLevelUp t_bardLevelUp;

std::uint32_t SpriteField(const char* name)
{
    std::uint32_t off = 0;
    const TypeDesc* d = engineTypes.Get("CGameSprite");
    return d && d->Find(name, off) ? off : 0;
}

std::uint8_t ClassLevelUpSkills(const void* type)
{
    const std::uint8_t cls = EngineClass(type);
    const Row* r = Find(cls);
    const std::uint8_t branch = LevelUpSkillsBranch(cls, r);
    if (branch == kBard && t_bardLevelUp.sprite) {
        t_bardLevelUp.row = r;
        t_bardLevelUp.armed = true;
    }
    return branch;
}

// The bard's pick pocket cursor (CInfButtonArray5.cpp:551) for a bard part without a thief part; a thief part gets
// the full thieving cursor. fullThieving (a mod's EEex_Actionbar_Hook_HasFullThieving: Skills and Abilities' M_MOTHI1,
// Aura) can give the thief's cursor to a bard.
std::uint8_t ClassBardNoThief(const void* type)
{
    const std::uint8_t cls = EngineClass(type);
    const Row* r = Find(cls);
    const std::uint8_t answer = r ? (Has(*r, kBard) && !Has(*r, kThief) ? kBard : cls) : cls;
    if (answer == kBard && hp::Active(hp::kFullThieving)) {
        // the button's creature: GetAIType() of the selected sprite (m_typeAI)
        static const std::uint32_t typeAI = SpriteField("m_typeAI");
        if (typeAI && FullThievingFor(reinterpret_cast<Word>(type) - typeAI))
            return kThief;
    }
    return answer;
}

// GetClass() at a site that picks the paper doll family: the leading part (as GetAnimationType).
std::uint8_t ClassLead(const void* type)
{
    const std::uint8_t cls = EngineClass(type);
    if (const Row* r = Find(cls))
        return LeadingSub(*r);
    return cls;
}

// GetAverageLevel(class) in SetMonkAbilities (627): the monk part's level. The class test
// before it (as20) lets an IEX class with a monk part in.
std::uint8_t MonkLevel(void* stats, std::uint8_t cls)
{
    if (const Row* r = Find(cls))
        return LevelOf(*r, LevelsOf(reinterpret_cast<Word>(stats)), kMonk);
    return reinterpret_cast<std::uint8_t (*)(void*, std::uint8_t)>(g_getAverageLevel)(stats, cls);
}

template <typename F>
const void* Fn(F f)
{
    return reinterpret_cast<const void*>(f);
}

// GetActiveInactiveClasses at a site that tests the active class for RANGER: RANGER for an IEX class with a ranger
// part (the engine gives active = inactive = the class).
void RangerActive(const void* type, std::uint8_t* active, std::uint8_t* inactive)
{
    ActiveInactive(type, active, inactive);  // free_dual.cpp: an IEX dual-class answers (new, old)
    if (*active != *inactive)
        return;
    const Row* r = Find(EngineClass(type));
    if (r && Has(*r, kRanger))
        *active = *inactive = kRanger;
}

// Memorize (inlined in MemorizeSpellPriest / MemorizeSpellMage) refuses a spell above level
// 0 when the creature is a shaman or a sorcerer, whatever the book. For an IEX class only the part that casts from
// this book counts: a Sorcerer+Cleric memorizes priest spells, a Shaman+Mage wizard spells.
template <std::uint8_t Book>
int UsableInBook(const void* type, std::uint8_t cls, int flag)
{
    if (const Row* r = FindType(type))
        return cls == Book && Has(*r, Book) ? 1 : 0;
    return reinterpret_cast<int (*)(const void*, std::uint8_t, int)>(g_isUsable)(type, cls, flag);
}

// Windows: MemorizeSpellPriest / MemorizeSpellMage are small wrappers around one shared Memorize body (Baldur.exe
// 0x362ae0, also used for innate spells), so its two IsUsableSubClass calls serve both books. The wrappers note the
// book in a thread-local; the body's call sites (`call.usableBook`) read it. 0 (innate, or any other caller) keeps
// the engine's test.
thread_local std::uint8_t t_memorizeBook = 0;
Word g_memorizePriest = 0, g_memorizeMage = 0;

int UsableInCurrentBook(const void* type, std::uint8_t cls, int flag)
{
    if (t_memorizeBook == kShaman)
        return UsableInBook<kShaman>(type, cls, flag);
    if (t_memorizeBook == kSorcerer)
        return UsableInBook<kSorcerer>(type, cls, flag);
    return reinterpret_cast<int (*)(const void*, std::uint8_t, int)>(g_isUsable)(type, cls, flag);
}

template <std::uint8_t Book>
int HookMemorizeSpell(void* sprite, int level, int index, int* slot)
{
    const Word engine = Book == kShaman ? g_memorizePriest : g_memorizeMage;
    const std::uint8_t saved = t_memorizeBook;
    t_memorizeBook = Book;
    const int result = reinterpret_cast<int (*)(void*, int, int, int*)>(engine)(sprite, level, index, slot);
    t_memorizeBook = saved;
    return result;
}

// ResetLevelUpPanel keeps the sorcerer's / shaman's level before the level-up in m_nPreviousLevel (+0x9d8,
// include/ee/screencreatechar.h:378) from LEVEL; ShowNextSpellScreen subtracts the
// known spells of that level. For an IEX class: the level the sorcerer (else shaman) part had.
constexpr std::uint32_t kPreviousLevel = 0x9d8;  // Windows too: ResetLevelUpPanel 0x2bfb72 mov [r15 + 0x9d8], eax
Word g_resetLevelUp = 0;

void ResetLevelUpPanel(void* screen, void* sprite);

void HookResetLevelUpPanel(void* screen, void* sprite)
{
    static const std::uint32_t baseStats = SpriteField("m_baseStats");
    const BardLevelUp saved = t_bardLevelUp;
    t_bardLevelUp = BardLevelUp{};
    if (sprite && baseStats && hp::Active(hp::kSaBardSkillPoints)) {
        t_bardLevelUp.sprite = reinterpret_cast<Word>(sprite);
        t_bardLevelUp.pickPockets = Read<std::uint8_t>(t_bardLevelUp.sprite + baseStats + kPickPockets);
    }
    ResetLevelUpPanel(screen, sprite);
    t_bardLevelUp = saved;
}

void ResetLevelUpPanel(void* screen, void* sprite)
{
    const auto engine = reinterpret_cast<void (*)(void*, void*)>(g_resetLevelUp);
    const Word s = reinterpret_cast<Word>(sprite);
    const Row* r = sprite ? Find(Read<std::uint8_t>(s + 0x30 + kTypeClass)) : nullptr;
    const std::uint8_t part = r ? (Has(*r, kSorcerer) ? kSorcerer : Has(*r, kShaman) ? kShaman : 0) : 0;
    static const std::uint32_t stats = [] {
        std::uint32_t off = 0;
        const TypeDesc* d = engineTypes.Get("CGameSprite");
        return d && d->Find("m_derivedStats", off) ? off : 0;
    }();
    if (!part || !kPreviousLevel || !stats) {
        engine(screen, sprite);
        return;
    }
    const std::uint16_t before = LevelOf(*r, LevelsOf(s + stats), part);
    engine(screen, sprite);
    Write<std::int32_t>(reinterpret_cast<Word>(screen) + kPreviousLevel, before);
}

// UpdateChooseMagePanel reads the creature's class byte itself (GetAIType().m_Class,
// devirtualized: m_typeAI +0x30) to pick the priest book for a shaman. For an IEX class whose spells at creation are
// the shaman's, the byte reads SHAMAN for the duration of the call (game thread, one call).
Word g_updateChooseMage = 0;

void HookUpdateChooseMagePanel(void* screen, void* sprite)
{
    const auto engine = reinterpret_cast<void (*)(void*, void*)>(g_updateChooseMage);
    const Word a = reinterpret_cast<Word>(sprite) + 0x30 + kTypeClass;
    const std::uint8_t cls = sprite ? Read<std::uint8_t>(a) : 0;
    const Row* r = Find(cls);
    if (!r || BookClass(*r, cls) != kShaman) {
        engine(screen, sprite);
        return;
    }
    Write<std::uint8_t>(a, kShaman);
    engine(screen, sprite);
    Write<std::uint8_t>(a, cls);
}

// Opcodes 96 (CGameEffectLevel::ApplyEffect) and 216 (CGameEffectLevelDrain::OnAddSpecific,
// 723-737) compute the experience matching the lowered levels in e07::LowerLevels (311-372): a switch on the class
// that gives 0 for any ID it does not list. For an IEX class the engine runs as usual (levels, hit points through the
// hooked GetLevel / GetHitPoints), then the experience is the sum over the parts of XPLEVEL at (temp-stats level of
// the part - levels lost), as for a vanilla multi-class, written where the engine wrote its 0.
struct LevelFields {
    std::uint32_t amount = 0, flags = 0, duration = 0, amount3 = 0;   // CGameEffect
    std::uint32_t base = 0, derived = 0, temp = 0;                    // CGameSprite
    std::uint32_t xp = 0, level1 = 0;                                 // CCreatureFileHeader
    bool ok = false;
};

const LevelFields& LevelOffsets()
{
    static const LevelFields f = [] {
        LevelFields l;
        const TypeDesc* e = engineTypes.Get("CGameEffect");
        const TypeDesc* s = engineTypes.Get("CGameSprite");
        const TypeDesc* h = engineTypes.Get("CCreatureFileHeader");
        l.ok = e && s && h && e->Find("m_effectAmount", l.amount) && e->Find("m_dWFlags", l.flags) &&
               e->Find("m_durationType", l.duration) && e->Find("m_effectAmount3", l.amount3) &&
               s->Find("m_baseStats", l.base) && s->Find("m_derivedStats", l.derived) &&
               s->Find("m_tempStats", l.temp) && h->Find("m_xp", l.xp) && h->Find("m_level1", l.level1);
        return l;
    }();
    return f;
}

// CDerivedStats::m_nLevel, the XP stat (+0x60; not in the .iexd types).
constexpr std::uint32_t kDerivedXP = 0x60;
constexpr std::uint32_t kTimingPermanent = 1;  // include/ee/container.h:1560

const Row* LevelRow(Word sprite)
{
    return sprite ? Find(Read<std::uint8_t>(sprite + 0x30 + kTypeClass)) : nullptr;
}

// The experience of LowerLevels for an IEX class, false if a table is unknown.
bool LoweredXP(const Row& r, Word sprite, int levels, int& xp)
{
    const Levels temp = LevelsOf(sprite + LevelOffsets().temp);
    xp = 0;
    for (int i = 0; i < r.count; ++i) {
        const int v = LevelXP(r.sub[i], LevelOf(r, temp, r.sub[i]) - levels);
        if (v < 0)
            return false;
        xp += v;
    }
    return true;
}

Word g_levelApply = 0;
Word g_drainAdd = 0;

int HookLevelApply(void* effect, void* sprite)
{
    const auto engine = reinterpret_cast<int (*)(void*, void*)>(g_levelApply);
    const Word s = reinterpret_cast<Word>(sprite);
    const Word e = reinterpret_cast<Word>(effect);
    const LevelFields& f = LevelOffsets();
    const Row* r = LevelRow(s);
    if (!r || !f.ok)
        return engine(effect, sprite);
    // nLevels (387-410): the switch on parameter 2, then cast to WORD when passed to LowerLevels.
    const std::uint32_t flags = Read<std::uint32_t>(e + f.flags);
    const std::int32_t amount = Read<std::int32_t>(e + f.amount);
    const int baseLevel = Read<std::uint8_t>(s + f.base + f.level1);
    std::uint32_t levels = static_cast<std::uint32_t>(amount);
    if (flags == 1)
        levels = static_cast<std::uint16_t>(baseLevel - static_cast<std::uint16_t>(amount));
    else if (flags == 2)
        levels = static_cast<std::uint32_t>(baseLevel * amount / 100);
    int xp = 0;
    const bool known = LoweredXP(*r, s, static_cast<std::uint16_t>(levels), xp);
    const bool permanent = Read<std::uint32_t>(e + f.duration) == kTimingPermanent;
    const int result = engine(effect, sprite);
    if (!known || flags > 2)
        return result;  // parameter 2 > 2: the engine writes nothing (455)
    if (xp < 0)
        xp = 0;
    if (permanent)
        Write<std::uint32_t>(s + f.base + f.xp, static_cast<std::uint32_t>(xp));
    else
        Write<std::uint32_t>(s + f.derived + kDerivedXP, static_cast<std::uint32_t>(xp));
    return result;
}

void HookDrainAdd(void* effect, void* sprite)
{
    const auto engine = reinterpret_cast<void (*)(void*, void*)>(g_drainAdd);
    const Word s = reinterpret_cast<Word>(sprite);
    const Word e = reinterpret_cast<Word>(effect);
    const LevelFields& f = LevelOffsets();
    const Row* r = LevelRow(s);
    int xp = 0;
    const bool known = r && f.ok && LoweredXP(*r, s, Read<std::int32_t>(e + f.amount), xp);
    engine(effect, sprite);
    if (known)
        Write<std::int32_t>(e + f.amount3, xp);
}

} // namespace

bool BardLevelUpStart(void* sprite, int& level)
{
    BardLevelUp& b = t_bardLevelUp;
    if (!b.armed || b.sprite != reinterpret_cast<Word>(sprite))
        return false;
    b.armed = false;
    static const std::uint32_t baseStats = SpriteField("m_baseStats");
    static const std::uint32_t stats = SpriteField("m_derivedStats");
    if (!baseStats || !stats)
        return false;
    const Levels now = LevelsOf(b.sprite + stats);  // GetNextLevel already wrote the new levels
    level = b.row ? LevelOf(*b.row, now, kBard) : now.level[0];
    Write<std::uint8_t>(b.sprite + baseStats + kPickPockets, b.pickPockets);
    static int logged = 0;
    if (logged < 5 && ++logged)
        Log("[hooks] saBardSkillPoints: bard level %d, Pick Pockets %d kept", level, b.pickPockets);
    return true;
}

// Rest (CGameSprite::Rest) restores spells by class with one
// GetClass test: a sorcerer rebuilds its memorized wizard spells from its known spells, a shaman its priest spells,
// any other class re-arms the first <slots> memorized spells of both books. The test is a site.as19_21 site, so an
// IEX class with a sorcerer part takes the sorcerer path (shaman otherwise) and its other book is left as it was.
// After the engine's Rest, that book gets what the other path would have given it: rebuilt from the known spells for
// a shaman part, re-armed otherwise. Layouts: include/ee/sprite.h (Linux); Windows from Baldur.exe 2.7.3, the
// MemorizeSpellPriest / Mage wrappers (0x362ca0: lea r9,[rcx+0x7c8], memorized list (level+0x37)*0x38, spell level
// record 0x1bd0 = m_derivedStats 0x1120 + 0xab0 for priest; 0x362c20: 0x950, (level+0x3e)*0x38, 0x1b40) and Rest
// (0x3b1b90: priest record +0xab2 for the slots).
constexpr std::uint32_t kKnownPriest = 0x7c8, kKnownMage = 0x950;   // CGameSprite, 7 / 9 CPtrList of 0x38
constexpr std::uint32_t kMemPriest = 0xc08, kMemMage = 0xd90;
#if defined(_WIN32)
constexpr std::uint32_t kSpellLevels = 0xa20;                        // CDerivedStats: 9 wizard then 7 priest, 0x10 each
#else
constexpr std::uint32_t kSpellLevels = 0xa18;
#endif
constexpr std::uint32_t kListSize = 0x38;
constexpr std::uint32_t kDerivedStats = 0x1120;
Word g_rest = 0;
Word g_checkQuickLists = 0;
Word g_addTail = 0;
Word g_removeAll = 0;
Word g_engineNew = 0, g_engineDelete = 0;

// A memorized spell (CCreatureFileMemorizedSpell, 0xc) belongs to the engine's heap: Linux shares libstdc++'s
// operator new / delete with this library; Windows has its own MSVC CRT (IEX_OperatorNew / IEX_OperatorDelete, the
// sized delete, in the description).
void* NewSpell()
{
#if defined(_WIN32)
    return reinterpret_cast<void* (*)(std::size_t)>(g_engineNew)(0xc);
#else
    return ::operator new(0xc);
#endif
}

void DeleteSpell(Word spell)
{
#if defined(_WIN32)
    reinterpret_cast<void (*)(Word, std::size_t)>(g_engineDelete)(spell, 0xc);
#else
    ::operator delete(reinterpret_cast<void*>(spell));
#endif
}

struct AbilityId {
    std::int16_t itemType = 1, itemNum = -1, abilityNum = -1;
    char res[8] = {};
    std::uint8_t targetType = 0, targetCount = 0;
    std::int32_t toolTip = -1;
};
static_assert(sizeof(AbilityId) == 0x14, "CAbilityId");

void QuickList(Word sprite, Word spell, int change)
{
    AbilityId a;
    for (int i = 0; i < 8; ++i)
        a.res[i] = Read<char>(spell + i);
    reinterpret_cast<int (*)(Word, AbilityId*, short, int, int)>(g_checkQuickLists)(sprite, &a, change, 0, 0);
}

std::uint16_t Slots(Word sprite, int record)
{
    return Read<std::uint16_t>(sprite + kDerivedStats + kSpellLevels + record * 0x10 + 2);
}

// The engine's re-arm loop for one book: first <slots> memorized spells of each level ready.
void RearmBook(Word sprite, std::uint32_t mem, int levels, int firstRecord)
{
    for (int level = 0; level < levels; ++level) {
        const int slots = Slots(sprite, firstRecord + level);
        int armed = 0;
        for (Word node = Read<Word>(sprite + mem + level * kListSize + 8); node; node = Read<Word>(node)) {
            const Word spell = Read<Word>(node + 0x10);
            if (armed < slots) {
                Write<std::uint16_t>(spell + 8, Read<std::uint16_t>(spell + 8) | 1);
                ++armed;
                QuickList(sprite, spell, 1);
            } else {
                QuickList(sprite, spell, 0);
            }
        }
    }
}

// The engine's sorcerer / shaman loop for one book: memorized spells rebuilt, <slots> ready copies of each known
// spell, allocated on the engine's heap (NewSpell).
void RebuildBook(Word sprite, std::uint32_t known, std::uint32_t mem, int levels, int firstRecord)
{
    for (int level = 0; level < levels; ++level) {
        const Word list = sprite + mem + level * kListSize;
        for (Word node = Read<Word>(list + 8); node; node = Read<Word>(node)) {
            const Word spell = Read<Word>(node + 0x10);
            QuickList(sprite, spell, -1);
            DeleteSpell(spell);
        }
        reinterpret_cast<void (*)(Word)>(g_removeAll)(list);
        const int slots = Slots(sprite, firstRecord + level);
        for (Word node = Read<Word>(sprite + known + level * kListSize + 8); node; node = Read<Word>(node)) {
            const Word id = Read<Word>(node + 0x10);
            for (int i = 0; i < slots; ++i) {
                auto* spell = static_cast<std::uint8_t*>(NewSpell());
                for (int b = 0; b < 8; ++b)
                    spell[b] = Read<std::uint8_t>(id + b);
                spell[8] = 1;
                spell[9] = 0;
                spell[10] = spell[11] = 0;
                reinterpret_cast<void* (*)(Word, void*)>(g_addTail)(list, spell);
                QuickList(sprite, reinterpret_cast<Word>(spell), 1);
            }
        }
    }
}

short HookRest(void* sprite, int restoreSpells, int autoSave)
{
    const auto engine = reinterpret_cast<short (*)(void*, int, int)>(g_rest);
    const short result = engine(sprite, restoreSpells, autoSave);
    const Word s = reinterpret_cast<Word>(sprite);
    const Row* r = sprite && restoreSpells ? Find(Read<std::uint8_t>(s + 0x30 + kTypeClass)) : nullptr;
    if (!r || !g_checkQuickLists || !g_addTail || !g_removeAll)
        return result;
    if (Has(*r, kSorcerer)) {
        if (Has(*r, kShaman))
            RebuildBook(s, kKnownPriest, kMemPriest, 7, 9);
        else
            RearmBook(s, kMemPriest, 7, 9);
    } else if (Has(*r, kShaman)) {
        RearmBook(s, kMemMage, 9, 0);
    }
    return result;
}

void VirtualTargets(std::vector<VirtualTarget>& out)
{
    out.push_back({"_ZTV16CGameEffectLevel", "_ZN16CGameEffectLevel11ApplyEffectEP11CGameSprite",
                   Fn(&HookLevelApply), &g_levelApply});
    out.push_back({"_ZTV21CGameEffectLevelDrain", "_ZN21CGameEffectLevelDrain13OnAddSpecificEP11CGameSprite",
                   Fn(&HookDrainAdd), &g_drainAdd});
}

void CreationTargets(std::vector<HookTarget>& out)
{
    out.push_back({"_ZN17CScreenCreateChar21UpdateChooseMagePanelEP11CGameSprite", Fn(&HookUpdateChooseMagePanel),
                   &g_updateChooseMage});
    out.push_back({"_ZN17CScreenCreateChar17ResetLevelUpPanelEP11CGameSprite", Fn(&HookResetLevelUpPanel),
                   &g_resetLevelUp});
    g_checkQuickLists = Sym("_ZN11CGameSprite15CheckQuickListsER10CAbilityIdsii");
    g_addTail = Sym("_ZN8CPtrList7AddTailEPv");
    g_removeAll = Sym("_ZN8CPtrList9RemoveAllEv");
#if defined(_WIN32)
    g_engineNew = Sym("IEX_OperatorNew");
    g_engineDelete = Sym("IEX_OperatorDelete");
    if (!g_engineNew || !g_engineDelete)
        g_addTail = 0;  // no rebuild without the engine's heap
#endif
    out.push_back({"_ZN11CGameSprite4RestEii", Fn(&HookRest), &g_rest});
#if defined(_WIN32)
    out.push_back({"_ZN11CGameSprite19MemorizeSpellPriestEiiRi", Fn(&HookMemorizeSpell<kShaman>), &g_memorizePriest});
    out.push_back({"_ZN11CGameSprite17MemorizeSpellMageEiiRi", Fn(&HookMemorizeSpell<kSorcerer>), &g_memorizeMage});
#endif
}

void SiteKinds(std::vector<SiteKind>& out)
{
    g_getClass = Sym(kGetClass);
    g_getAverageLevel = Sym(kGetAverageLevel);
    g_getActiveInactive = Sym(kGetActiveInactive);
    g_isUsable = Sym(kIsUsableSubClass);
    out.push_back({"site.as1", kGetClass, Fn(&ClassAs<kMage>)});
    out.push_back({"site.as2_6_12", kGetClass, Fn(&ClassAs<kFighter, kPaladin, kRanger>)});
    out.push_back({"site.as5", kGetClass, Fn(&ClassAs<kBard>)});
    out.push_back({"site.as6", kGetClass, Fn(&ClassAs<kPaladin>)});
    out.push_back({"site.as12", kGetClass, Fn(&ClassAs<kRanger>)});
    out.push_back({"site.as19", kGetClass, Fn(&ClassAs<kSorcerer>)});
    out.push_back({"site.as20", kGetClass, Fn(&ClassAs<kMonk>)});
    out.push_back({"site.as21", kGetClass, Fn(&ClassAs<kShaman>)});
    out.push_back({"site.as4_5", kGetClass, Fn(&ClassAs<kThief, kBard>)});
    out.push_back({"site.as6_12", kGetClass, Fn(&ClassAs<kPaladin, kRanger>)});
    out.push_back({"site.as19_21", kGetClass, Fn(&ClassAs<kSorcerer, kShaman>)});
    out.push_back({"site.as18", kGetClass, Fn(&ClassAsMulti<18, kCleric, kRanger>)});
    // CompleteCharacterWrapup: priest mask (cleric, paladin, druid, ranger,
    // shaman parts) -> memorize all priest spells, else remove them; wizard mask (mage, bard, sorcerer) the same.
    out.push_back({"site.wrapPriest", kGetClass, Fn(&ClassAnyOf<kCleric, kFighter, kCleric, kPaladin, kDruid, kRanger, kShaman>)});
    out.push_back({"site.wrapMage", kGetClass, Fn(&ClassAnyOf<kMage, kFighter, kMage, kBard, kSorcerer>)});
    out.push_back({"site.twoBooks", kGetClass, Fn(&ClassTwoBooks)});
    out.push_back({"site.lead", kGetClass, Fn(&ClassLead)});
    out.push_back({"site.book", kGetClass, Fn(&ClassBook)});
    out.push_back({"site.bardNoThief", kGetClass, Fn(&ClassBardNoThief)});
    out.push_back({"site.luSkills", kGetClass, Fn(&ClassLevelUpSkills)});
    out.push_back({"site.cgProfs", kGetClass, Fn(&ClassAfterProficiencies)});
    out.push_back({"site.cgLearnt", kGetClass, Fn(&ClassAfterLearning)});
    out.push_back({"site.cgMageMem", kGetClass, Fn(&ClassAfterWizardMemorize)});
    out.push_back({"site.cgPriestMem", kGetClass, Fn(&ClassAfterPriestMemorize)});
    out.push_back({"call.monkLevel", kGetAverageLevel, Fn(&MonkLevel)});
    out.push_back({"call.rangerActive", kGetActiveInactive, Fn(&RangerActive)});
    out.push_back({"call.usablePriest", kIsUsableSubClass, Fn(&UsableInBook<kShaman>)});
    out.push_back({"call.usableMage", kIsUsableSubClass, Fn(&UsableInBook<kSorcerer>)});
    out.push_back({"call.usableBook", kIsUsableSubClass, Fn(&UsableInCurrentBook)});
}

} // namespace iex::multiclass
