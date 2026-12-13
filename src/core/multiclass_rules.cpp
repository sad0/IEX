#include "engine_types.h"
#include "xp_cap.h"
#include "multiclass_internal.h"

#include <cctype>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

// CRuleTables for the IEX multiclasses: saves, THAC0, hit points and the CON bonus, level-ups, XP cap, extra
// attacks, level-up abilities, proficiency slots, animation. Engine behaviour reproduced: the 2.7.3 binaries
// (BG2EE 2.7.3) the pure parts are in
// multiclass_logic.h (`--- rules ---`). Each hook answers for an IEX class and calls the engine function unchanged
// for every other class.
//
// The per-part work stays the engine's: FindSavingThrow, FindTHAC0, RollHitPoints, GetNextLevelSubClass,
// GetSubClassProficiencySlots and GetHPCONBonus run with the IEX class and a base class (their GetLevel / GetXP /
// SetLevel / GetClassString calls are redirected by multiclass.cpp). Where the engine adds a common tail to the best
// part (race CON save bonus and the 0..20 clamp of GetSavingThrow, the CLASTHAC bonus of GetTHAC0, the family switch
// of GetAnimationType), the engine function itself runs on a single-class view of that part: a copy of the
// CAIObjectType whose class is the base class and a copy of the stats whose LEVEL is that part's level (singles
// read m_nLevel1). The tail is monotonic, so applying it to the best part equals
// applying it to the minimum.

namespace iex::multiclass {

namespace {

// --- layouts ----------------------------------------------------------------------------------------------

// sizeof(CAIObjectType): type CAIObjectType 0x18 in both engine descriptions.
constexpr std::size_t kTypeSize = 0x18;

// CDerivedStats::m_nLevel1..3 (u16 +0x46/+0x48/+0x4a, both .iexd), read raw by GetHitPoints
// (1250-1264).
constexpr std::uint32_t kStatsLevel2 = kStatsLevel1 + 2;
constexpr std::uint32_t kStatsLevel3 = kStatsLevel1 + 4;

// C2DArray (include/ee/container.h; same in multiclass.cpp): m_pArray +0x20, m_default +0x28, m_nSizeX +0x30,
// m_nSizeY +0x32 (short). CString = one char* (m_pchData).
constexpr std::uint32_t k2DArray = 0x20;
constexpr std::uint32_t k2DDefault = 0x28;
constexpr std::uint32_t k2DSizeX = 0x30;
constexpr std::uint32_t k2DSizeY = 0x32;

// CRuleTables members (include/ee/ruletables.h "Tables (Linux offsets)", EE_CHECK_OFFSET lines 1217, 1219, 1303,
// 1337). Windows has the same layout: Baldur.exe 2.7.3's CRuleTables constructor (0x235fa0) builds each C2DArray at
// these offsets (lea rcx, [rbx + 0x14c8] / 0x1538 / 0x1998 / 0x2610 / 0x3708 ...; call 0x235e80), and GetXPCap
// (0x249eac), LUNUMAB (0x242f5b), CLSWPBON (0x23a57b), XPLEVEL (0x1b7fa2), CLASTEXT (0x23e889) read them there.
constexpr std::uint32_t kXPCap = 0x14c8;    // m_txpcap, XPCAP.2DA
constexpr std::uint32_t kProfs = 0x118;     // m_tProfs, PROFS.2DA (ruletables.h:1129; CRuleTables offsets = Linux on Windows)
constexpr std::uint32_t kWSPATCK = 0x1538;  // m_tWSPATCK, WSPATCK.2DA
constexpr std::uint32_t kLUNumAb = 0x3008;  // m_tLUNumAb, LUNUMAB.2DA
constexpr std::uint32_t kCLSWPBON = 0x3778; // m_tCLSWPBON, CLSWPBON.2DA
constexpr std::uint32_t kXPLevel = 0x9a0;   // m_tXPLevel, XPLEVEL.2DA (EE_CHECK_OFFSET line 1168)
constexpr std::uint32_t kClasText = 0x35f0; // m_tCLASTEXT, CLASTEXT.2DA

constexpr std::uint32_t kKitTrueClass = 0x4000;  // CRuleTables::KIT_TRUECLASS

// CRuleTables::m_tWeapProf, WEAPPROF.2DA; column 0 = ID.
constexpr std::uint32_t kWeapProf = 0x1998;  // same on Windows (constructor, see above)

// CBaldurChitin::m_pEngineCreateChar (both .iexd) and CScreenCreateChar::m_nGameSprite (+0x770,
// include/ee/screencreatechar.h:297; the same on Windows: OnDoneButtonClick 0x2b904f mov ebx, [rcx + 0x770]):
// the character being created or levelled.
#if defined(_WIN32)
constexpr std::uint32_t kChitinCreateChar = 0x10b8;
#else
constexpr std::uint32_t kChitinCreateChar = 0x1108;
#endif
constexpr std::uint32_t kCreateCharSprite = 0x770;

// Engine helpers (entry addresses: never patched, only their call sites are).
constexpr const char* kFindSavingThrow = "_ZNK11CRuleTables15FindSavingThrowEhhR13CDerivedStatsRK7CString";
constexpr const char* kFindTHAC0 = "_ZNK11CRuleTables9FindTHAC0EhhR13CDerivedStats";
constexpr const char* kRollHitPoints = "_ZNK11CRuleTables13RollHitPointsEhhR13CDerivedStatsS1_iii";
constexpr const char* kGetNextLevelSubClass = "_ZNK11CRuleTables20GetNextLevelSubClassEhhhhR13CDerivedStats";
constexpr const char* kGetSubClassProfSlots = "_ZNK11CRuleTables27GetSubClassProficiencySlotsEiii";
constexpr const char* kGetClassString = "_ZNK11CRuleTables14GetClassStringEhj";
constexpr const char* kGetAt = "_ZNK8C2DArray5GetAtERK7CStringS2_";
constexpr const char* kStringCtor = "_ZN7CStringC1EPKc";
constexpr const char* kStringDtor = "_ZN7CStringD1Ev";
constexpr const char* kGetShare = "_ZN16CGameObjectArray8GetShareEiPP11CGameObjectb";

template <typename F>
F Engine(Word fn)
{
    return reinterpret_cast<F>(fn);
}

template <typename F>
F Helper(const char* symbol)
{
    return reinterpret_cast<F>(Sym(symbol));
}

template <typename F>
const void* Fn(F f)
{
    return reinterpret_cast<const void*>(f);
}

std::uint8_t ClassOf(const void* type)
{
    return Read<std::uint8_t>(reinterpret_cast<Word>(type) + kTypeClass);
}

std::uint8_t PartLevel(const Row& r, const void* cds, std::uint8_t sub)
{
    return LevelOf(r, LevelsOf(reinterpret_cast<Word>(cds)), sub);
}

// --- engine strings and tables ----------------------------------------------------------------------------

// A CString built and freed by the engine.
class EngineString {
public:
    explicit EngineString(const char* text)
    {
        using Ctor = void (*)(void*, const char*);
        if (const auto ctor = Helper<Ctor>(kStringCtor))
            ctor(&data_, text);
    }
    EngineString() = default;
    EngineString(const EngineString&) = delete;
    EngineString& operator=(const EngineString&) = delete;
    ~EngineString()
    {
        using Dtor = void (*)(void*);
        if (data_)
            if (const auto dtor = Helper<Dtor>(kStringDtor))
                dtor(&data_);
    }
    void* Object() { return &data_; }
    const char* Text() const { return data_ ? reinterpret_cast<const char*>(data_) : ""; }

private:
    Word data_ = 0;
};

} // namespace

// The engine's GetClassString (unhooked entry) into `out`: CString returned through a hidden pointer, before `this`
// on the Itanium ABI and after it on the Microsoft one (as HookGetClassString in multiclass.cpp).
void EngineClassName(const void* rules, std::uint8_t cls, std::uint32_t kit, char* out, std::size_t size)
{
    out[0] = 0;
    const Word fn = Sym(kGetClassString);
    if (!fn)
        return;
    EngineString s;
#if defined(_WIN32)
    Engine<void* (*)(const void*, void*, std::uint8_t, std::uint32_t)>(fn)(rules, s.Object(), cls, kit);
#else
    Engine<void* (*)(void*, const void*, std::uint8_t, std::uint32_t)>(fn)(s.Object(), rules, cls, kit);
#endif
    std::snprintf(out, size, "%s", s.Text());
}

namespace {

bool TablesKnown()
{
    return kXPCap != 0 && Sym(kGetAt) && Sym(kStringCtor) && Sym(kStringDtor);
}

// C2DArray::GetAt(const CString& column, const CString& row) (upper-cased names, the
// default when either is missing) on a CRuleTables member. The text lives in the table.
const char* Cell(const void* rules, std::uint32_t member, const char* column, const char* row)
{
    using GetAtFn = const void* (*)(const void*, const void*, const void*);
    const auto getAt = Helper<GetAtFn>(kGetAt);
    if (!getAt)
        return "";
    EngineString c(column), r(row);
    const void* cell = getAt(reinterpret_cast<const std::uint8_t*>(rules) + member, c.Object(), r.Object());
    const char* text = cell ? Read<const char*>(reinterpret_cast<Word>(cell)) : nullptr;
    return text ? text : "";
}

} // namespace

const char* RulesCell(const void* rules, std::uint32_t member, const char* column, const char* row)
{
    return TablesKnown() ? Cell(rules, member, column, row) : "";
}

bool RulesHasRow(const void* rules, std::uint32_t member, const char* row)
{
    constexpr std::uint32_t namesY = 0x18;  // C2DArray::m_pNamesY
    if (!rules || !row || !*row)
        return false;
    const Word t = reinterpret_cast<Word>(rules) + member;
    const int sizeY = Read<std::int16_t>(t + k2DSizeY);
    const Word names = Read<Word>(t + namesY);
    for (int y = 0; names && y < sizeY; ++y) {
        const char* name = Read<const char*>(names + static_cast<Word>(y) * sizeof(Word));
        if (!name)
            continue;
        int i = 0;
        while (name[i] && row[i] && std::toupper(static_cast<unsigned char>(name[i])) ==
                                        std::toupper(static_cast<unsigned char>(row[i])))
            ++i;
        if (!name[i] && !row[i])
            return true;
    }
    return false;
}

// e07::ReadLevelXP: XPLEVEL.2DA, column = level, row = GetClassString(class, KIT_NONE),
// read with "%d" (0 when the cell does not parse). -1 when the table is not known on this build.
int LevelXP(std::uint8_t cls, int level)
{
    const void* rules = GameRules();
    if (!kXPLevel || !rules || !TablesKnown())
        return -1;
    char name[64];
    EngineClassName(rules, cls, 0x4000, name, sizeof(name));
    char col[16];
    std::snprintf(col, sizeof(col), "%d", level);
    int value = 0;
    std::sscanf(Cell(rules, kXPLevel, col, name), "%d", &value);
    return value;
}

namespace {

// t1::At: cell (x column, y row), m_default when out of range.
const char* CellAt(const void* rules, std::uint32_t member, int x, int y)
{
    const Word t = reinterpret_cast<Word>(rules) + member;
    const int sizeX = Read<std::int16_t>(t + k2DSizeX);
    const int sizeY = Read<std::int16_t>(t + k2DSizeY);
    Word cstring = t + k2DDefault;
    if (x < sizeX && y < sizeY && x >= 0 && y >= 0)
        cstring = Read<Word>(t + k2DArray) + static_cast<Word>(x + y * sizeX) * sizeof(Word);
    const char* text = Read<const char*>(cstring);
    return text ? text : "";
}

// --- single-class view of one part ------------------------------------------------------------------------

struct PartView {
    std::uint8_t type[kTypeSize];
    std::vector<std::uint8_t> stats;
};

// False when sizeof(CDerivedStats) is unknown (the hook then gives the engine's answer).
bool MakeView(const void* type, const void* cds, std::uint8_t sub, std::uint16_t level, PartView& v)
{
    const std::size_t size = StatsSize();
    if (!size)
        return false;
    std::memcpy(v.type, type, kTypeSize);
    v.type[kTypeClass] = sub;
    v.stats.resize(size);
    std::memcpy(v.stats.data(), cds, size);
    std::memcpy(v.stats.data() + kStatsLevel1, &level, sizeof(level));
    return true;
}

// --- hooks ------------------------------------------------------------------------------------------------

Word g_getSavingThrow, g_getTHAC0, g_getHitPoints, g_getHPCONBonus, g_getHPCONBonusTotal, g_getNextLevel,
    g_getXPCap, g_getClassAPRBonus, g_getNumLevelUpAbilities, g_getProficiencySlots, g_getAnimationType;

// GetSavingThrow. An IEX class is never dual (its active and inactive classes are the
// class itself), so the multiclass branch applies: the best FindSavingThrow of the parts (paladin -2 inside), then
// the dwarf / halfling / gnome CON bonus and the 0..20 clamp, by the engine on the single-class view of the best
// part.
using SaveFn = int (*)(const void*, const void*, void*, std::uint8_t, const void*);

int HookGetSavingThrow(const void* rules, const void* type, void* cds, std::uint8_t con, const void* save)
{
    const auto engine = Engine<SaveFn>(g_getSavingThrow);
    const std::uint8_t cls = ClassOf(type);
    const Row* r = Find(cls);
    if (!r)
        return engine(rules, type, cds, con, save);
    using FindFn = int (*)(const void*, std::uint8_t, std::uint8_t, void*, const void*);
    const auto find = Helper<FindFn>(kFindSavingThrow);
    if (!find)
        return engine(rules, type, cds, con, save);
    int best = 0;
    int bestValue = find(rules, cls, r->sub[0], cds, save);
    for (int i = 1; i < r->count; ++i) {
        const int value = find(rules, cls, r->sub[i], cds, save);
        if (value < bestValue) {
            bestValue = value;
            best = i;
        }
    }
    PartView v;
    if (!MakeView(type, cds, r->sub[best], LevelsOf(reinterpret_cast<Word>(cds)).level[best], v))
        return engine(rules, type, cds, con, save);
    return engine(rules, v.type, v.stats.data(), con, save);
}

// GetTHAC0: the best FindTHAC0 of the parts, then + CLASTHAC.2DA BONUS of the creature
// (column = its class name, the same for every part), at least 0, by the engine on the single-class view.
using THAC0Fn = int (*)(const void*, const void*, void*);

int HookGetTHAC0(const void* rules, const void* type, void* cds)
{
    CareerScope career(type, nullptr, kCareerTHAC0);
    const auto engine = Engine<THAC0Fn>(g_getTHAC0);
    const std::uint8_t cls = ClassOf(type);
    const Row* r = Find(cls);
    if (!r)
        return engine(rules, type, cds);
    using FindFn = int (*)(const void*, std::uint8_t, std::uint8_t, void*);
    const auto find = Helper<FindFn>(kFindTHAC0);
    if (!find)
        return engine(rules, type, cds);
    int best = 0;
    int bestValue = find(rules, cls, r->sub[0], cds);
    for (int i = 1; i < r->count; ++i) {
        const int value = find(rules, cls, r->sub[i], cds);
        if (value < bestValue) {
            bestValue = value;
            best = i;
        }
    }
    PartView v;
    if (!MakeView(type, cds, r->sub[best], LevelsOf(reinterpret_cast<Word>(cds)).level[best], v))
        return engine(rules, type, cds);
    return engine(rules, v.type, v.stats.data());
}

// GetHPCONBonus: HPCONBON.2DA WARRIOR column when a part is fighter, paladin or ranger,
// else OTHER; MIN_ROLL does not depend on the class. The engine reads them for FIGHTER (WARRIOR) or MAGE (OTHER).
using ConBonusFn = void (*)(const void*, std::uint8_t, std::uint8_t, int*, int*);

void ConBonus(const void* rules, const Row& r, std::uint8_t con, int* bonus, int* minRoll)
{
    Engine<ConBonusFn>(g_getHPCONBonus)(rules, UsesWarriorConColumn(r) ? kFighter : kMage, con, bonus, minRoll);
}

void HookGetHPCONBonus(const void* rules, std::uint8_t cls, std::uint8_t con, int* bonus, int* minRoll)
{
    if (const Row* r = Find(cls)) {
        ConBonus(rules, *r, con, bonus, minRoll);
        return;
    }
    Engine<ConBonusFn>(g_getHPCONBonus)(rules, cls, con, bonus, minRoll);
}

// GetHPCONBonusTotal, multiclass branch: levels summed up to the hit-dice cap times the
// class count (cap: HitDiceCap), times the class's CON bonus, divided by the class count.
using ConTotalFn = int (*)(const void*, const void*, void*, std::uint8_t);

int HookGetHPCONBonusTotal(const void* rules, const void* type, void* cds, std::uint8_t con)
{
    const Row* r = FindType(type);
    if (!r)
        return Engine<ConTotalFn>(g_getHPCONBonusTotal)(rules, type, cds, con);
    int bonus = 0, minRoll = 0;
    ConBonus(rules, *r, con, &bonus, &minRoll);
    return ConBonusTotal(*r, LevelsOf(reinterpret_cast<Word>(cds)), bonus);
}

// GetHitPoints, multiclass branch: every part rolls its levels with the engine's
// RollHitPoints(class, part, cdsOld, cdsNew, MIN_ROLL, divisor, no kit) divided by the class count; a new character
// (cdsOld levels all 0) above level 1 first rolls level 1 of every part at full value into the average and the
// engine sets cdsOld's levels to 1 (kept: the caller sees the same cdsOld). cdsFirstLevel (a default CDerivedStats
// in the engine, of which RollHitPoints only reads the levels) is a copy of cdsNew with the levels 1, 1 and
// (LEVEL3 != 0).
using HitPointsFn = int (*)(const void*, const void*, void*, void*, std::uint8_t);

int HookGetHitPoints(const void* rules, const void* type, void* cdsOld, void* cdsNew, std::uint8_t con)
{
    const auto engine = Engine<HitPointsFn>(g_getHitPoints);
    const std::uint8_t cls = ClassOf(type);
    const Row* r = Find(cls);
    using RollFn = int (*)(const void*, std::uint8_t, std::uint8_t, void*, void*, int, int, int);
    const auto roll = r ? Helper<RollFn>(kRollHitPoints) : nullptr;
    if (!r || !roll || !StatsSize())
        return engine(rules, type, cdsOld, cdsNew, con);
    const Word oldStats = reinterpret_cast<Word>(cdsOld);
    const Word newStats = reinterpret_cast<Word>(cdsNew);
    const bool newCharacter = Read<std::uint16_t>(oldStats + kStatsLevel1) == 0 &&
                              Read<std::uint16_t>(oldStats + kStatsLevel2) == 0 &&
                              Read<std::uint16_t>(oldStats + kStatsLevel3) == 0;
    int bonus = 0, minRoll = 0;
    ConBonus(rules, *r, con, &bonus, &minRoll);
    std::vector<std::uint8_t> firstLevel;
    const std::uint16_t newLevel3 = Read<std::uint16_t>(newStats + kStatsLevel3);
    return MultiHitPoints(
        *r, newCharacter, Read<std::uint16_t>(newStats + kStatsLevel1),
        [&](std::uint8_t sub, bool toFirstLevel, int divisor) {
            if (!toFirstLevel)
                return roll(rules, cls, sub, cdsOld, cdsNew, minRoll, divisor, 0);
            if (firstLevel.empty()) {
                firstLevel.resize(StatsSize());
                std::memcpy(firstLevel.data(), cdsNew, firstLevel.size());
                const Word f = reinterpret_cast<Word>(firstLevel.data());
                Write<std::uint16_t>(f + kStatsLevel1, 1);
                Write<std::uint16_t>(f + kStatsLevel2, 1);
                Write<std::uint16_t>(f + kStatsLevel3, newLevel3 != 0 ? 1 : 0);
            }
            return roll(rules, cls, sub, cdsOld, firstLevel.data(), minRoll, divisor, 0);
        },
        [&] {
            Write<std::uint16_t>(oldStats + kStatsLevel1, 1);
            Write<std::uint16_t>(oldStats + kStatsLevel2, 1);
            if (newLevel3 != 0)
                Write<std::uint16_t>(oldStats + kStatsLevel3, 1);
        });
}

// GetNextLevel: GetNextLevelSubClass(class, part, active, inactive) for every part;
// active = inactive = the class itself for an IEX class. Each part only reads its own level and XP share, so the
// order does not matter.
using NextLevelFn = void (*)(const void*, const void*, void*);

void HookGetNextLevel(const void* rules, const void* type, void* cds)
{
    CareerScope career(type, nullptr, kCareerLevels);
    const std::uint8_t cls = ClassOf(type);
    const Row* r = Find(cls);
    using SubFn = void (*)(const void*, std::uint8_t, std::uint8_t, std::uint8_t, std::uint8_t, void*);
    const auto sub = r ? Helper<SubFn>(kGetNextLevelSubClass) : nullptr;
    if (!r || !sub) {
        Engine<NextLevelFn>(g_getNextLevel)(rules, type, cds);
        return;
    }
    // IEX dual-class (free_dual.cpp): the new classes only, as the engine for its own; two new
    // classes when the creature dual-classed into a multiclass (each with its XP share, HookGetXP).
    std::uint8_t active = cls, inactive = cls;
    ActiveInactive(type, &active, &inactive);
    if (active != inactive) {
        Dual d;
        if (DualOf(type, d) && d.news > 1) {
            for (int i = 0; i < d.news; ++i)
                sub(rules, cls, d.nw[i], active, inactive, cds);
            return;
        }
        sub(rules, cls, active, active, inactive, cds);
        return;
    }
    for (int i = 0; i < r->count; ++i)
        sub(rules, cls, r->sub[i], cls, cls, cds);
}

// GetXPCap only reads XPCAP.2DA for classes 1..21 and gives CGameSprite::EXPERIENCE_CAP
// to every other ID. An IEX class reads the VALUE of its own row (GetClassString(class, KIT_TRUECLASS) = the IEX
// class name) when a mod wrote one, else the lowest of its parts' rows (true class names, never a kit: kit names
// have no XPCAP row), at most EXPERIENCE_CAP (the engine's answer for the class). XPCAP has no row for an IEX class
// in any game, and its default (2950000 in BG2EE / EET, 89000 in BGEE) is below the class rows (8000000 / 500000):
// an IEX triple class stopped at 983333 XP per class in a ToB game (Discord report, 2026-12). multiclass_logic.h
// XPCapOf.
using XPCapFn = std::uint32_t (*)(const void*, const void*);

// The engine's cell, nullptr when GetAt answers the table default (row or column missing).
const char* OwnCell(const void* rules, std::uint32_t member, const char* column, const char* row)
{
    using GetAtFn = const void* (*)(const void*, const void*, const void*);
    const auto getAt = Helper<GetAtFn>(kGetAt);
    if (!getAt)
        return nullptr;
    EngineString c(column), r(row);
    const Word table = reinterpret_cast<Word>(rules) + member;
    const void* cell = getAt(reinterpret_cast<const void*>(table), c.Object(), r.Object());
    if (!cell || cell == reinterpret_cast<const void*>(table + k2DDefault))
        return nullptr;
    const char* text = Read<const char*>(reinterpret_cast<Word>(cell));
    return text ? text : "";
}

std::uint32_t HookGetXPCap(const void* rules, const void* type)
{
    const std::uint32_t engine = Engine<XPCapFn>(g_getXPCap)(rules, type);
    const Row* r = FindType(type);
    if (!r || !TablesKnown() || XPCapRemoved())  // Remove XP Cap (xp_cap.cpp): the engine's answer is "no cap"
        return engine;
    const Word table = reinterpret_cast<Word>(rules) + kXPCap;
    const char* def = Read<const char*>(table + k2DDefault);
    std::string cells[3];
    const char* parts[3] = {};
    for (int i = 0; i < r->count && i < 3; ++i) {
        char name[64];
        EngineClassName(rules, r->sub[i], kKitTrueClass, name, sizeof(name));
        if (const char* c = OwnCell(rules, kXPCap, "VALUE", name)) {
            cells[i] = c;
            parts[i] = cells[i].c_str();
        }
    }
    std::string own;
    const char* ownCell = OwnCell(rules, kXPCap, "VALUE", r->name);
    if (ownCell)
        own = ownCell;
    return XPCapOf(ownCell ? own.c_str() : nullptr, parts, r->count, def ? def : "", engine);
}

// GetClassAPRBonus, multiclass branch: the highest level among the parts whose
// CLSWPBON.2DA GETS_PROF_APR (row = GetClassString(part, 0)) is not "0", then WSPATCK.2DA (column = level - 1,
// row = proficiency). A shaman part uses its own row (the engine's single shaman falls to the fighter default).
using APRFn = int (*)(const void*, const void*, void*, short);

int HookGetClassAPRBonus(const void* rules, const void* type, void* cds, short proficiency)
{
    CareerScope career(type, nullptr, kCareerAPR | kCareerAPRLevel);
    const Row* r = FindType(type);
    if (!r || !TablesKnown())
        return Engine<APRFn>(g_getClassAPRBonus)(rules, type, cds, proficiency);
    const Levels s = LevelsOf(reinterpret_cast<Word>(cds));
    int level = 0;
    for (int i = 0; i < r->count; ++i) {
        char name[64];
        CareerClassName(rules, r->sub[i], 0, kCareerAPR, name, sizeof(name));
        const char* gets = Cell(rules, kCLSWPBON, "GETS_PROF_APR", name);
        const int partLevel = CareerAPRLevel(r->sub[i], s.level[i]);
        if (!(gets[0] == '0' && gets[1] == 0) && partLevel > level)
            level = partLevel;
    }
    int apr = 0;
    std::sscanf(CellAt(rules, kWSPATCK, level - 1, proficiency), "%d", &apr);
    return apr;
}

// GetNumLevelUpAbilities, multiclass branch: every part reads the LUNUMAB.2DA row
// "MULTI<class count><part name>" (the engine's rows MULTI2FIGHTER ... MULTI3CLERIC, or a mod's). A part with no such
// row (paladin, bard, sorcerer, monk, shaman, ...) reads its single-class row with FIRST_LEVEL moved down by the rule
// the engine's rows follow (DerivedFirstLevel, XPLEVEL.2DA). A cell that is not a number leaves that value at "never"
// (FIRST_LEVEL and CHANGE_LEVEL above any level, rates 0) where the engine would read an unset variable.
using LevelUpFn = int (*)(const void*, const void*, void*, void*, std::uint8_t*);

// The FIRST_LEVEL of part `name` in an IEX class of `count` parts that LUNUMAB.2DA has no MULTI row for: -1 when the
// single-class row or the XP table cannot be read.
int DerivedLevelUpFirst(const void* rules, const char* name, int count)
{
    int single = -1;
    if (std::sscanf(Cell(rules, kLUNumAb, "FIRST_LEVEL", name), "%d", &single) != 1)
        return -1;
    constexpr int kLevels = 50;
    std::int64_t xp[kLevels] = {};
    int levels = 0;
    for (; levels < kLevels; ++levels) {
        char col[16];
        std::snprintf(col, sizeof(col), "%d", levels + 1);
        const char* cell = OwnCell(rules, kXPLevel, col, name);
        long long value = 0;
        if (!cell || std::sscanf(cell, "%lld", &value) != 1)
            break;
        xp[levels] = value;
    }
    const std::uint32_t first = DerivedFirstLevel(xp, levels, single, count);
    return first ? static_cast<int>(first) : -1;
}

// The LUNUMAB.2DA cells of `row` into `p` (a cell that is not a number: "never").
void ReadLevelUpRow(const void* rules, const char* row, LevelUpPart& p)
{
    int first = -1, change = -1;
    if (std::sscanf(Cell(rules, kLUNumAb, "FIRST_LEVEL", row), "%d", &first) != 1)
        first = -1;
    std::sscanf(Cell(rules, kLUNumAb, "RATE", row), "%f", &p.rate);
    if (std::sscanf(Cell(rules, kLUNumAb, "CHANGE_LEVEL", row), "%d", &change) != 1)
        change = -1;
    std::sscanf(Cell(rules, kLUNumAb, "NEW_RATE", row), "%f", &p.newRate);
    p.firstLevel = static_cast<std::uint32_t>(first);
    p.changeLevel = static_cast<std::uint32_t>(change);
}

// An engine class with career rules (career.cpp): the engine's branches with the LUNUMAB
// row of a part that has a career name (and a row of that name); -1 when no part has one. The engine's flags stay.
int CareerLevelUps(const void* rules, const void* type, void* cdsOld, void* cdsNew)
{
    const std::uint8_t cls = ClassOf(type);
    std::uint8_t active = cls, inactive = cls;
    ActiveInactive(type, &active, &inactive);
    std::uint8_t parts[3] = {};
    int count = 1;
    if (active != cls) {
        parts[0] = active;
    } else {
        count = SubClassesOf(rules, cls, parts);
        if (count <= 0 || count > 3) {
            parts[0] = cls;
            count = 1;
        }
    }
    using GetLevelFn = std::uint8_t (*)(void*, std::uint8_t, std::uint8_t);
    const auto getLevel = Helper<GetLevelFn>("_ZN13CDerivedStats8GetLevelEhh");
    if (!getLevel)
        return -1;
    LevelUpPart p[3];
    bool any = false;
    for (int i = 0; i < count; ++i) {
        char row[80];
        if (CareerLevelUpRow(rules, parts[i], count, row, sizeof(row))) {
            any = true;
        } else {
            char name[64];
            EngineClassName(rules, parts[i], kKitTrueClass, name, sizeof(name));
            if (count == 1)
                std::snprintf(row, sizeof(row), "%s", name);
            else
                std::snprintf(row, sizeof(row), "MULTI%d%s", count, name);
        }
        ReadLevelUpRow(rules, row, p[i]);
        p[i].oldLevel = getLevel(cdsOld, cls, parts[i]);
        p[i].newLevel = getLevel(cdsNew, cls, parts[i]);
    }
    return any ? LevelUpAbilities(p, count) : -1;
}

int HookGetNumLevelUpAbilities(const void* rules, const void* type, void* cdsOld, void* cdsNew, std::uint8_t* flags)
{
    CareerScope career(type, nullptr, kCareerHLA);
    const Row* r = FindType(type);
    if (!r || !TablesKnown()) {
        const int n = Engine<LevelUpFn>(g_getNumLevelUpAbilities)(rules, type, cdsOld, cdsNew, flags);
        if (r || !TablesKnown())
            return n;
        const int c = CareerLevelUps(rules, type, cdsOld, cdsNew);
        return c >= 0 ? c : n;
    }
    const Levels oldLevels = LevelsOf(reinterpret_cast<Word>(cdsOld));
    const Levels newLevels = LevelsOf(reinterpret_cast<Word>(cdsNew));
    LevelUpPart parts[3];
    std::uint32_t newLevel[3] = {};
    for (int i = 0; i < r->count; ++i) {
        char name[64], multi[80], row[80];
        LevelUpPart& p = parts[i];
        if (CareerLevelUpRow(rules, r->sub[i], r->count, row, sizeof(row))) {
            ReadLevelUpRow(rules, row, p);
        } else {
            EngineClassName(rules, r->sub[i], kKitTrueClass, name, sizeof(name));
            std::snprintf(multi, sizeof(multi), "MULTI%d%s", r->count, name);
            int first = -1, change = -1;
            const char* use = multi;
            if (OwnCell(rules, kLUNumAb, "FIRST_LEVEL", multi)) {
                if (std::sscanf(Cell(rules, kLUNumAb, "FIRST_LEVEL", use), "%d", &first) != 1)
                    first = -1;
            } else {
                use = name;
                first = DerivedLevelUpFirst(rules, name, r->count);
            }
            std::sscanf(Cell(rules, kLUNumAb, "RATE", use), "%f", &p.rate);
            if (std::sscanf(Cell(rules, kLUNumAb, "CHANGE_LEVEL", use), "%d", &change) != 1)
                change = -1;
            std::sscanf(Cell(rules, kLUNumAb, "NEW_RATE", use), "%f", &p.newRate);
            p.firstLevel = static_cast<std::uint32_t>(first);
            p.changeLevel = static_cast<std::uint32_t>(change);
        }
        // GetLevel returns a BYTE.
        p.oldLevel = static_cast<std::uint8_t>(oldLevels.level[i]);
        p.newLevel = newLevel[i] = static_cast<std::uint8_t>(newLevels.level[i]);
    }
    *flags = LevelUpFlags(*r, newLevel);
    return LevelUpAbilities(parts, r->count);
}

// GetLevelUpAbilities(CGameSprite*, int): the LU<abbrev>.2DA rows of the LUABBR.2DA row
// GetClassString(class, CRE kit) of m_liveTypeAI. An engine multiclass has a table of its own, made of its parts'
// rows (MultiAbilityMinLevel); an IEX class gets the same list built at run time: the engine's list of every part
// (m_liveTypeAI's class = the part, CRE kit = the part's kit, PartKitScope), in part order, the rows of later parts
// that an earlier part already has dropped, spell rows gated as in the engine's tables. Every part's own table is
// read as it is, so a mod that adds rows to LUFI0, LUSO0, a kit's table... changes the IEX classes too.
// CGameAbilityList: CPtrArray, m_pData +0x08, m_nSize +0x10; CGameAbility: m_sAbility +0x10
// (char*), m_nMinLevel +0x18 (the same on Windows: t3::LoadLevelUpAbilities inlined at 0x2418f0 stores MIN_LEV at
// +0x18 and calls CPtrArray::SetAtGrow with [list + 0x10]). The engine never frees a list's entries (its
// ~CGameAbilityList is empty); a dropped duplicate is left the same way.
using AbilitiesFn = void* (*)(const void*, void*, int);
constexpr std::uint32_t kListData = 0x08, kListSize = 0x10, kAbilityName = 0x10, kAbilityMinLevel = 0x18;
constexpr const char* kSetAtGrow = "_ZN9CPtrArray9SetAtGrowEiPv";
Word g_getLevelUpAbilities = 0;

Word ListAt(Word list, int i)
{
    return Read<Word>(Read<Word>(list + kListData) + static_cast<Word>(i) * sizeof(Word));
}

// `delete list` (the entries stay): the virtual deleting destructor, slot 1 of the Itanium vtable (D1, D0;
// _ZTV16CGameAbilityList 0xcbcb60 + 0x10 = 0x1f36f0, 0x1f3710), slot 0 of the MSVC one (scalar deleting destructor,
// flags 1 = free; vtable 0x5911b0 -> 0x195930).
void DeleteList(Word list)
{
    const Word vtable = Read<Word>(list);
#if defined(_WIN32)
    reinterpret_cast<void (*)(Word, unsigned)>(Read<Word>(vtable))(list, 1);
#else
    reinterpret_cast<void (*)(Word)>(Read<Word>(vtable + sizeof(Word)))(list);
#endif
}

std::vector<Word> ListEntries(Word list)
{
    std::vector<Word> out;
    const int size = list ? Read<std::int32_t>(list + kListSize) : 0;
    for (int i = 0; i < size; ++i)
        out.push_back(ListAt(list, i));
    return out;
}

bool HasAbility(const std::vector<Word>& entries, const char* name)
{
    for (const Word e : entries)
        if (SameAbility(Read<const char*>(e + kAbilityName), name))
            return true;
    return false;
}

// The engine's list of part `sub` alone (m_liveTypeAI's class = the part) with CRE kit `kit`; 0 for no table.
Word PartAbilities(const void* rules, void* sprite, int level, Word classAt, std::uint8_t cls, std::uint8_t sub,
                   std::uint32_t kit)
{
    CreKitScope scope(sprite, kit);
    Write<std::uint8_t>(classAt, sub);
    const Word list = reinterpret_cast<Word>(Engine<AbilitiesFn>(g_getLevelUpAbilities)(rules, sprite, level));
    Write<std::uint8_t>(classAt, cls);
    return list;
}

// One of the engine's multiclasses (FIGHTER_MAGE, MAGE_THIEF...; KitPartsOf) reads one table of its own (LUABBR row
// of the class name: LUFM0, LUMT0...) whatever its kits: GetClassString(class, CRE kit) only names a kit whose KITLIST
// CLASS is the whole class. With a kit per part (CRE kit, LOCALS IEXMCKIT2 / IEXMCKIT3), a part whose kit has a table
// of its own (LUABBR: SHADOWDANCER Th4, SWASHBUCKLER Th1, a mod's kit) changes that list: the rows of the part's class
// table that the kit's table lacks go (unless another part's table has them), the kit's own rows come in their place
// (MultiAbilityMinLevel, as an IEX class's list). Parts without a kit, and kits whose table has the class table's rows
// (Assassin: Th0), leave the engine's list as it is; so do dual-classes (the engine reads the active class's table
// with the CRE kit) and creatures without per-part kits (the game's NPCs: PartKit names the CRE kit for its own class
// only, where the engine's table already had it the same).
void KitPartsAbilities(const void* rules, void* sprite, int level, Word list, Word classAt, std::uint8_t cls)
{
    using SetAtGrowFn = void (*)(Word, int, Word);
    const auto setAtGrow = Helper<SetAtGrowFn>(kSetAtGrow);
    const Row* kp = KitPartsOf(cls);
    const void* game = GameRules();
    if (!kp || !list || !setAtGrow || !game)
        return;
    std::uint8_t active = cls, inactive = cls;
    ActiveInactive(reinterpret_cast<const void*>(classAt - kTypeClass), &active, &inactive);
    if (active != cls || inactive != cls)
        return;
    const Word s = reinterpret_cast<Word>(sprite);
    std::uint32_t kits[3] = {};
    bool any = false;
    for (int i = 0; i < kp->count; ++i) {
        kits[i] = PartKit(s, game, kp->sub[i]);
        any = any || kits[i] != kKitTrueClass;
    }
    if (!any)
        return;
    // own[i]: part i's list with its kit; base[i]: without (only for a part with a kit)
    std::vector<Word> own[3], base[3];
    Word lists[6] = {};
    int nLists = 0;
    for (int i = 0; i < kp->count; ++i) {
        const Word o = PartAbilities(rules, sprite, level, classAt, cls, kp->sub[i], kits[i]);
        lists[nLists++] = o;
        own[i] = ListEntries(o);
        if (kits[i] != kKitTrueClass) {
            const Word b = PartAbilities(rules, sprite, level, classAt, cls, kp->sub[i], kKitTrueClass);
            lists[nLists++] = b;
            base[i] = ListEntries(b);
        }
    }
    std::vector<const char*> removed;
    std::vector<Word> added;
    for (int i = 0; i < kp->count; ++i) {
        if (kits[i] == kKitTrueClass)
            continue;
        for (const Word b : base[i]) {
            const char* name = Read<const char*>(b + kAbilityName);
            bool kept = false;
            for (int j = 0; j < kp->count && !kept; ++j)
                kept = HasAbility(own[j], name);
            if (!kept)
                removed.push_back(name);
        }
        for (const Word o : own[i]) {
            const char* name = Read<const char*>(o + kAbilityName);
            if (HasAbility(base[i], name) || HasAbility(added, name))
                continue;
            Write<std::int32_t>(o + kAbilityMinLevel,
                                MultiAbilityMinLevel(kp->sub[i], name, Read<std::int32_t>(o + kAbilityMinLevel)));
            added.push_back(o);
        }
    }
    const std::vector<Word> before = ListEntries(list);
    std::vector<Word> after;
    bool placed = false;
    for (const Word e : before) {
        const char* name = Read<const char*>(e + kAbilityName);
        bool drop = false;
        for (const char* r : removed)
            drop = drop || SameAbility(r, name);
        if (drop) {
            if (!placed) {
                for (const Word a : added)
                    if (!HasAbility(before, Read<const char*>(a + kAbilityName)))
                        after.push_back(a);
                placed = true;
            }
            continue;
        }
        after.push_back(e);
    }
    if (!placed)
        for (const Word a : added)
            if (!HasAbility(before, Read<const char*>(a + kAbilityName)))
                after.push_back(a);
    // the entries are left to the engine's way (never freed); the part lists themselves are deleted
    for (int i = 0; i < nLists; ++i)
        if (lists[i])
            DeleteList(lists[i]);
    const Word data = Read<Word>(list + kListData);
    const int had = static_cast<int>(before.size());
    for (int i = 0; i < static_cast<int>(after.size()); ++i) {
        if (i < had)
            Write<Word>(data + static_cast<Word>(i) * sizeof(Word), after[static_cast<std::size_t>(i)]);
        else
            setAtGrow(list, i, after[static_cast<std::size_t>(i)]);
    }
    if (static_cast<int>(after.size()) < had)
        Write<std::int32_t>(list + kListSize, static_cast<std::int32_t>(after.size()));
}

void* HookGetLevelUpAbilities(const void* rules, void* sprite, int level)
{
    CareerScope career(nullptr, sprite, kCareerHLA);  // the HLA table row of a career (career.cpp)
    const auto engine = Engine<AbilitiesFn>(g_getLevelUpAbilities);
    static const std::uint32_t live = [] {
        std::uint32_t off = 0;
        const TypeDesc* d = engineTypes.Get("CGameSprite");
        return d && d->Find("m_liveTypeAI", off) ? off : 0;
    }();
    using SetAtGrowFn = void (*)(Word, int, Word);
    const auto setAtGrow = Helper<SetAtGrowFn>(kSetAtGrow);
    const Word s = reinterpret_cast<Word>(sprite);
    const Word classAt = s && live ? s + live + kTypeClass : 0;
    const Row* r = classAt ? Find(Read<std::uint8_t>(classAt)) : nullptr;
    if (!r || !setAtGrow) {
        void* list = engine(rules, sprite, level);
        if (classAt && KitPartsOf(Read<std::uint8_t>(classAt)))
            KitPartsAbilities(rules, sprite, level, reinterpret_cast<Word>(list), classAt, Read<std::uint8_t>(classAt));
        return list;
    }
    const std::uint8_t cls = Read<std::uint8_t>(classAt);
    Word merged = 0;
    for (int i = 0; i < r->count; ++i) {
        const std::uint8_t sub = r->sub[i];
        Word list = 0;
        {
            PartKitScope kit(sprite, sub);
            Write<std::uint8_t>(classAt, sub);
            list = reinterpret_cast<Word>(engine(rules, sprite, level));
            Write<std::uint8_t>(classAt, cls);
        }
        if (!list)
            continue;
        const int size = Read<std::int32_t>(list + kListSize);
        for (int j = 0; j < size; ++j) {
            const Word ability = ListAt(list, j);
            const char* name = Read<const char*>(ability + kAbilityName);
            Write<std::int32_t>(ability + kAbilityMinLevel,
                                MultiAbilityMinLevel(sub, name, Read<std::int32_t>(ability + kAbilityMinLevel)));
            if (!merged)
                continue;
            bool known = false;
            const int have = Read<std::int32_t>(merged + kListSize);
            for (int k = 0; k < have && !known; ++k)
                known = SameAbility(Read<const char*>(ListAt(merged, k) + kAbilityName), name);
            if (!known)
                setAtGrow(merged, have, ability);
        }
        if (!merged)
            merged = list;
        else
            DeleteList(list);
    }
    return reinterpret_cast<void*>(merged);
}

// GetProficiencySlots, multiclass branch: the levels of one part (LeadingSub: the
// engine's fighter / thief / cleric choices for its 12 multiclasses) with the PROFS.2DA row of the class name (vanilla). The
// engine's GetSubClassProficiencySlots is the same formula for (class, levels),
// here with the leading part's row. bInactiveClass only matters for dual classes.
using ProfSlotsFn = int (*)(const void*, const void*, void*, void*, std::uint8_t);

int HookGetProficiencySlots(const void* rules, const void* type, void* cdsOld, void* cdsNew, std::uint8_t inactive)
{
    const std::uint8_t cls = ClassOf(type);
    const Row* r = Find(cls);
    using SubFn = int (*)(const void*, int, int, int);
    const auto sub = r ? Helper<SubFn>(kGetSubClassProfSlots) : nullptr;
    if (!r || (!sub && !TablesKnown()))
        return Engine<ProfSlotsFn>(g_getProficiencySlots)(rules, type, cdsOld, cdsNew, inactive);
    // The PROFS.2DA row of the leading part: an IEX class has no row of its own, and RATE 0 divides by zero
    //
    const std::uint8_t part = LeadingSub(*r);
    const int oldLevel = PartLevel(*r, cdsOld, part), newLevel = PartLevel(*r, cdsNew, part);
    if (sub)
        return sub(rules, part, oldLevel, newLevel);
    // Windows: MSVC inlined GetSubClassProficiencySlots (no function to call); its formula on PROFS.2DA.
    char name[64];
    EngineClassName(rules, part, kKitTrueClass, name, sizeof(name));
    int first = 0;
    unsigned rate = 0;
    std::sscanf(Cell(rules, kProfs, "FIRST_LEVEL", name), "%d", &first);
    std::sscanf(Cell(rules, kProfs, "RATE", name), "%u", &rate);
    return ProfSlotsFormula(first, rate, oldLevel, newLevel);
}

// GetAnimationType: the engine's switch on the leading part (LeadingSub; gender and
// race bits unchanged).
using AnimationFn = std::uint16_t (*)(const void*, const void*);

std::uint16_t HookGetAnimationType(const void* rules, const void* type)
{
    const auto engine = Engine<AnimationFn>(g_getAnimationType);
    const Row* r = FindType(type);
    if (!r)
        return engine(rules, type);
    std::uint8_t view[kTypeSize];
    std::memcpy(view, type, kTypeSize);
    view[kTypeClass] = LeadingSub(*r);
    return engine(rules, view);
}

// --- weapon proficiencies ---------------------------------------------------------------------------------

Word g_getClassProficiency, g_getProficiencyClassIndex;

using ProfIndexFn = int (*)(const void*, std::uint8_t, std::uint32_t);

} // namespace

// Exported for IEX_Career_Relevel (multiclass_sprite.cpp): the hooked GetNextLevel / GetTHAC0.
void RulesNextLevel(const void* rules, const void* type, void* cds) { HookGetNextLevel(rules, type, cds); }
int RulesTHAC0(const void* rules, const void* type, void* cds) { return HookGetTHAC0(rules, type, cds); }

// The creature being created or levelled up (the only callers of GetClassProficiency are those screens,
// the 2.7.3 binaries),
// 0 when unknown.
Word CreateCharScreen()
{
    static const Word chitinVar = Sym("g_pBaldurChitin");
    if (!kCreateCharSprite || !chitinVar)
        return 0;
    const Word chitin = Read<Word>(chitinVar);
    return chitin ? Read<Word>(chitin + kChitinCreateChar) : 0;
}

int EditedSpriteId()
{
    static const Word chitinVar = Sym("g_pBaldurChitin");
    if (!kCreateCharSprite || !chitinVar)
        return -1;
    const Word chitin = Read<Word>(chitinVar);
    const Word screen = chitin ? Read<Word>(chitin + kChitinCreateChar) : 0;
    return screen ? Read<std::int32_t>(screen + kCreateCharSprite) : -1;
}

Word EditedSprite()
{
    using GetShareFn = std::uint8_t (*)(int, Word*, bool);
    static const auto getShare = Helper<GetShareFn>(kGetShare);
    const int id = EditedSpriteId();
    Word object = 0;
    if (id == -1 || !getShare || getShare(id, &object, false) != 0)
        return 0;
    return object;
}

namespace {

// WEAPPROF.2DA row of a proficiency (ID column), -1 when none.
int WeapProfRow(const void* rules, std::uint32_t proficiency)
{
    const int rows = Read<std::int16_t>(reinterpret_cast<Word>(rules) + kWeapProf + k2DSizeY);
    for (int row = 0; row < rows; ++row) {
        int id = -1;
        if (std::sscanf(CellAt(rules, kWeapProf, 0, row), "%d", &id) == 1 && static_cast<std::uint32_t>(id) == proficiency)
            return row;
    }
    return -1;
}

int WeapProfCell(const void* rules, int column, int row)
{
    int value = 0;
    std::sscanf(CellAt(rules, kWeapProf, column, row), "%d", &value);
    return value;
}

// The maximum stars of one part: the engine's column for (part, kit of that part).
int PartProficiency(const void* rules, Word sprite, std::uint8_t sub, std::uint32_t kit, int row)
{
    const std::uint32_t partKit = sprite ? PartKit(sprite, rules, sub) : kit;
    const int column = Engine<ProfIndexFn>(g_getProficiencyClassIndex)(rules, sub, partKit);
    return WeapProfCell(rules, column, row);
}

// GetClassProficiency: for an IEX class (never dual: nActive == nInactive), the best
// of its parts, each with its own kit, capped by WeaponProfCap in the vanilla rule.
using ClassProfFn = std::uint16_t (*)(const void*, std::uint8_t, std::uint8_t, std::uint8_t, int, std::uint32_t,
                                      std::uint32_t);

std::uint16_t ClassProficiency(const void* rules, std::uint8_t cls, std::uint8_t active, std::uint8_t inactive,
                               int dualMax, std::uint32_t proficiency, std::uint32_t kit)
{
    const auto engine = Engine<ClassProfFn>(g_getClassProficiency);
    const Row* r = Find(cls);
    if (!r || !kWeapProf)
        return engine(rules, cls, active, inactive, dualMax, proficiency, kit);
    const int row = WeapProfRow(rules, proficiency);
    if (row < 0)
        return 0;
    Word sprite = EditedSprite();
    if (sprite && ClassOfSprite(sprite) != cls)
        sprite = 0;
    int values[3] = {};
    for (int i = 0; i < r->count; ++i)
        values[i] = PartProficiency(rules, sprite, r->sub[i], kit, row);
    int vanilla[kVanillaMultis] = {};
    for (int i = 0; i < kVanillaMultis; ++i)
        vanilla[i] = WeapProfCell(rules, Engine<ProfIndexFn>(g_getProficiencyClassIndex)(rules, kVanillaMultiIds[i],
                                                                                          kKitTrueClass), row);
    return static_cast<std::uint16_t>(WeaponProficiency(*r, values, vanilla, Opt().weapons == WeaponRule::Best));
}

// The multiclass `cls` (vanilla or IEX) has a fighter part.
bool HasFighterPart(std::uint8_t cls)
{
    if (const Row* r = Find(cls))
        return Has(*r, kFighter);
    for (int i = 0; i < kVanillaMultis; ++i)
        if (kVanillaMultiIds[i] == cls)
            for (std::uint8_t p : kVanillaMultiParts[i].sub)
                if (p == kFighter)
                    return true;
    return false;
}

// GetClassProficiency: the IEX answer above; with Fighter Multiclass Weapons, a multiclass (not dual-classed: active
// = inactive) with a fighter part gets at least the single-class fighter's maximum, read in WEAPPROF's FIGHTER column
// (the fighter part's kit column for an IEX class). Nothing is invented: vanilla values only (BG2EE 2.7.3, read in
// the game files 2026-12-07: FIGHTER 5 in weapons, FIGHTER_MAGE and the other fighter multiclasses 2).
std::uint16_t HookGetClassProficiency(const void* rules, std::uint8_t cls, std::uint8_t active, std::uint8_t inactive,
                                      int dualMax, std::uint32_t proficiency, std::uint32_t kit)
{
    const std::uint16_t v = ClassProficiency(rules, cls, active, inactive, dualMax, proficiency, kit);
    if (!Opt().fighterWeapons || active != inactive || !kWeapProf || !HasFighterPart(cls))
        return v;
    const int row = WeapProfRow(rules, proficiency);
    if (row < 0)
        return v;
    int fighter = 0;
    if (Find(cls)) {
        Word sprite = EditedSprite();
        if (sprite && ClassOfSprite(sprite) != cls)
            sprite = 0;
        fighter = PartProficiency(rules, sprite, kFighter, kKitTrueClass, row);
    } else {
        fighter = WeapProfCell(rules, Engine<ProfIndexFn>(g_getProficiencyClassIndex)(rules, kFighter, kKitTrueClass), row);
    }
    return static_cast<std::uint16_t>(fighter > v ? fighter : v);
}

// GetProficiencyClassIndex for an IEX class (its only other use is Add25StartEquipment, the
// 25STWEAP.2DA column of the ToB start equipment): the leading part (LeadingSub) with its kit.
int HookGetProficiencyClassIndex(const void* rules, std::uint8_t cls, std::uint32_t kit)
{
    const auto engine = Engine<ProfIndexFn>(g_getProficiencyClassIndex);
    const Row* r = Find(cls);
    if (!r)
        return engine(rules, cls, kit);
    const std::uint8_t part = LeadingSub(*r);
    return engine(rules, part, (kit & kKitTrueClass) ? kit : kKitTrueClass);
}

// --- thief tables: backstab, sneak attack, crippling strike ----------------------------------------------

Word g_getBackstab, g_getSneakAttack, g_getCripplingStrike;

// GetBackstabMultiplier / GetSneakAttack / GetCripplingStrike(type, cds, kit) (
// :1069-1088, shared body ClassLevelValue just above them): column = class level, row = class name; a single class
// reads the row of its kit (ASSASIN, SHADOWDANCER...), a multiclass the best of its parts with no kit. With one kit
// per part (KitPartsOf: IEX classes and the game's multiclasses), each part reads the row of its own kit, as that
// kit does for a single class (an Assassin part its better backstab, a Shadowdancer part its slower one): the best
// of the parts, each asked of the engine on the single-class view of that part. The creature comes from the type's
// m_Instance; without it (or for a dual-class view) the engine answers.
using ClassLevelFn = int (*)(const void*, const void*, void*, std::uint32_t);

template <Word* Original>
int HookPartKitTable(const void* rules, const void* type, void* cds, std::uint32_t kit)
{
    const auto engine = Engine<ClassLevelFn>(*Original);
    const Row* r = KitPartsOf(ClassOf(type));
    Dual d;
    if (!r || !cds || (Find(ClassOf(type)) && DualOf(type, d)))
        return engine(rules, type, cds, kit);
    using GetShareFn = std::uint8_t (*)(int, Word*, bool);
    static const auto getShare = Helper<GetShareFn>(kGetShare);
    const auto instance = Read<std::int32_t>(reinterpret_cast<Word>(type) + kTypeInstance);
    Word sprite = 0;
    if (instance == -1 || !getShare || getShare(instance, &sprite, false) != 0 || !sprite)
        return engine(rules, type, cds, kit);
    int best = 0;
    for (int i = 0; i < r->count; ++i) {
        const std::uint8_t sub = r->sub[i];
        PartView v;
        if (!MakeView(type, cds, sub, PartLevel(*r, cds, sub), v))
            return engine(rules, type, cds, kit);
        const int value = engine(rules, v.type, v.stats.data(), PartKit(sprite, rules, sub));
        if (value > best)
            best = value;
    }
    return best;
}

// --- paladin ---------------------------------------------------------------------------------------------

Word g_getLayOnHandsAmount, g_getClassFallenNotice;

// GetLayOnHandsAmount: 0 unless the class is PALADIN, else the warrior level x 2. An
// IEX class with a paladin part: the engine on the single-class view of that part.
using LayOnHandsFn = int (*)(const void*, const void*, void*);

int HookGetLayOnHandsAmount(const void* rules, const void* type, void* cds)
{
    const auto engine = Engine<LayOnHandsFn>(g_getLayOnHandsAmount);
    const Row* r = FindType(type);
    if (!r || !Has(*r, kPaladin))
        return engine(rules, type, cds);
    PartView v;
    if (!MakeView(type, cds, kPaladin, PartLevel(*r, cds, kPaladin), v))
        return engine(rules, type, cds);
    return engine(rules, v.type, v.stats.data());
}

// GetClassFallenNotice(class, kit, CRE flags): the CLASTEXT row or the fixed strref of
// PALADIN / RANGER. An IEX class: its paladin part when the fallen paladin flag (0x200) is set, else its ranger part.
using FallenNoticeFn = int (*)(const void*, int, int, std::uint32_t);

int HookGetClassFallenNotice(const void* rules, int cls, int kit, std::uint32_t flags)
{
    const auto engine = Engine<FallenNoticeFn>(g_getClassFallenNotice);
    if (cls >= 0 && cls < 256)
        if (const Row* r = Find(static_cast<std::uint8_t>(cls))) {
            if (Has(*r, kPaladin) && ((flags & 0x200) || !Has(*r, kRanger)))
                cls = kPaladin;
            else if (Has(*r, kRanger))
                cls = kRanger;
        }
    return engine(rules, cls, kit, flags);
}

// GetClassText{Lower,Description,Mixed,Biography} and GetClassBriefDescription find the
// CLASTEXT row by CLASSID / KITID / FALLEN columns: an IEX class may have no fixed ID, so its row is the one named
// after the class (the installer adds FIGHTER_SORCERER ...; kits are per part, the row has none). The cell of the
// engine's column (brief description 7); no row: the engine's answer (-1).
using ClassTextFn = int (*)(const void*, int, int, std::uint32_t);
constexpr std::uint32_t k2DNamesY = 0x18;  // C2DArray::m_pNamesY

int ClassTextCell(const void* rules, const Row& r, int column)
{
    if (!kClasText || !rules)
        return -2;
    const Word t = reinterpret_cast<Word>(rules) + kClasText;
    const int sizeY = Read<std::int16_t>(t + k2DSizeY);
    const Word names = Read<Word>(t + k2DNamesY);
    for (int y = 0; names && y < sizeY; ++y) {
        const char* name = Read<const char*>(names + static_cast<Word>(y) * sizeof(Word));
        if (name && SameName(name, r.name))
            return static_cast<int>(std::strtol(CellAt(rules, kClasText, column, y), nullptr, 10));
    }
    return -2;
}

Word g_classTextLower = 0, g_classTextDesc = 0, g_classTextMixed = 0, g_classTextBio = 0, g_classBrief = 0;

template <int Column, Word* Original>
int HookClassText(const void* rules, int cls, int kit, std::uint32_t flags)
{
    if (cls >= 0 && cls < 256)
        if (const Row* r = Find(static_cast<std::uint8_t>(cls))) {
            const int v = ClassTextCell(rules, *r, Column);
            if (v != -2)
                return v;
        }
    return Engine<ClassTextFn>(*Original)(rules, cls, kit, flags);
}

} // namespace

const char* RuleCellAt(const void* rules, std::uint32_t member, int x, int y)
{
    return CellAt(rules, member, x, y);
}

void RulesTargets(std::vector<HookTarget>& out)
{
    out.push_back({"_ZNK11CRuleTables14GetSavingThrowERK13CAIObjectTypeR13CDerivedStatshRK7CString",
                   Fn(&HookGetSavingThrow), &g_getSavingThrow});
    out.push_back({"_ZNK11CRuleTables8GetTHAC0ERK13CAIObjectTypeR13CDerivedStats", Fn(&HookGetTHAC0), &g_getTHAC0});
    out.push_back({"_ZNK11CRuleTables12GetHitPointsERK13CAIObjectTypeR13CDerivedStatsS4_h", Fn(&HookGetHitPoints),
                   &g_getHitPoints});
    out.push_back({"_ZNK11CRuleTables13GetHPCONBonusEhhRiS0_", Fn(&HookGetHPCONBonus), &g_getHPCONBonus});
    out.push_back({"_ZNK11CRuleTables18GetHPCONBonusTotalERK13CAIObjectTypeR13CDerivedStatsh",
                   Fn(&HookGetHPCONBonusTotal), &g_getHPCONBonusTotal});
    out.push_back({"_ZNK11CRuleTables12GetNextLevelERK13CAIObjectTypeR13CDerivedStats", Fn(&HookGetNextLevel),
                   &g_getNextLevel});
    out.push_back({"_ZNK11CRuleTables8GetXPCapERK13CAIObjectType", Fn(&HookGetXPCap), &g_getXPCap});
    out.push_back({"_ZNK11CRuleTables16GetClassAPRBonusERK13CAIObjectTypeR13CDerivedStatss",
                   Fn(&HookGetClassAPRBonus), &g_getClassAPRBonus});
    out.push_back({"_ZNK11CRuleTables22GetNumLevelUpAbilitiesERK13CAIObjectTypeR13CDerivedStatsS4_Rh",
                   Fn(&HookGetNumLevelUpAbilities), &g_getNumLevelUpAbilities});
    out.push_back({"_ZNK11CRuleTables19GetLevelUpAbilitiesEP11CGameSpritei", Fn(&HookGetLevelUpAbilities),
                   &g_getLevelUpAbilities});
    out.push_back({"_ZNK11CRuleTables19GetProficiencySlotsERK13CAIObjectTypeR13CDerivedStatsS4_h",
                   Fn(&HookGetProficiencySlots), &g_getProficiencySlots});
    out.push_back({"_ZNK11CRuleTables16GetAnimationTypeERK13CAIObjectType", Fn(&HookGetAnimationType),
                   &g_getAnimationType});
    out.push_back({"_ZNK11CRuleTables21GetBackstabMultiplierERK13CAIObjectTypeR13CDerivedStatsj",
                   Fn(&HookPartKitTable<&g_getBackstab>), &g_getBackstab});
    out.push_back({"_ZNK11CRuleTables14GetSneakAttackERK13CAIObjectTypeR13CDerivedStatsj",
                   Fn(&HookPartKitTable<&g_getSneakAttack>), &g_getSneakAttack});
    out.push_back({"_ZNK11CRuleTables18GetCripplingStrikeERK13CAIObjectTypeR13CDerivedStatsj",
                   Fn(&HookPartKitTable<&g_getCripplingStrike>), &g_getCripplingStrike});
    out.push_back({"_ZNK11CRuleTables19GetLayOnHandsAmountERK13CAIObjectTypeR13CDerivedStats",
                   Fn(&HookGetLayOnHandsAmount), &g_getLayOnHandsAmount});
    out.push_back({"_ZNK11CRuleTables20GetClassFallenNoticeEiij", Fn(&HookGetClassFallenNotice),
                   &g_getClassFallenNotice});
    out.push_back({"_ZNK11CRuleTables17GetClassTextLowerEiij", Fn(&HookClassText<2, &g_classTextLower>),
                   &g_classTextLower});
    out.push_back({"_ZNK11CRuleTables23GetClassTextDescriptionEiij", Fn(&HookClassText<3, &g_classTextDesc>),
                   &g_classTextDesc});
    out.push_back({"_ZNK11CRuleTables17GetClassTextMixedEiij", Fn(&HookClassText<4, &g_classTextMixed>),
                   &g_classTextMixed});
    out.push_back({"_ZNK11CRuleTables21GetClassTextBiographyEiij", Fn(&HookClassText<5, &g_classTextBio>),
                   &g_classTextBio});
    out.push_back({"_ZNK11CRuleTables24GetClassBriefDescriptionEiij", Fn(&HookClassText<7, &g_classBrief>),
                   &g_classBrief});
    out.push_back({"_ZNK11CRuleTables19GetClassProficiencyEhhhijj", Fn(&HookGetClassProficiency),
                   &g_getClassProficiency});
    out.push_back({"_ZNK11CRuleTables24GetProficiencyClassIndexEhj", Fn(&HookGetProficiencyClassIndex),
                   &g_getProficiencyClassIndex});
}

} // namespace iex::multiclass
