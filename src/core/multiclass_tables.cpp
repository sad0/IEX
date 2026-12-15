#include "multiclass_internal.h"

#include <cstdint>
#include <cstring>
#include <mutex>
#include <string>
#include <unordered_map>

// Class tables read by class name (docs/MULTICLASS_SITES.md, "Rows looked up by class name"). The engine names the
// row (or column) of a class with CRuleTables::GetClassString, which gives the IEX class label for an IEX class,
// and reads the cell with C2DArray::GetAt(column, row) (the 2.7.3 binaries), which returns the
// table default when the name is missing. Every GetAt call is redirected here: when the engine's answer is the
// default of a class table listed below and the missing name is an IEX class label, the cell is built from the
// cells of the class's parts with the table's rule (multiclass_logic.h, CellRule). A table that has a row for the
// IEX class (a mod added it) keeps it.
//
// The part's name carries its kit (GetClassString(part, kit), one kit per part, multiclass_kits.cpp) when the
// creature is known: inside an AbilityScope (thief skills, innate skills, snare limit, class abilities) and, for the
// tables only character creation reads, the creature being created.

namespace iex::multiclass {

namespace {

constexpr const char* kGetAt = "_ZNK8C2DArray5GetAtERK7CStringS2_";
constexpr const char* kStringCtor = "_ZN7CStringC1EPKc";
constexpr const char* kStringDtor = "_ZN7CStringD1Ev";

constexpr std::uint32_t kKitTrueClass = 0x4000;

// C2DArray (include/ee/container.h:608; same layout in multiclass_rules.cpp): CResHelper m_pRes +0, m_cResRef +8
// (8 chars, not terminated when 8 long), m_default +0x28.
constexpr std::uint32_t k2DResRef = 0x8;
constexpr std::uint32_t k2DDefault = 0x28;

struct TableRule {
    const char* res;
    const char* column;  // nullptr: every column
    CellRule rule;
    bool creation;       // read only by character creation: the created creature's kits count
};

// BG2EE 2.7.3 data, checked against the engine's 10 multiclass rows (2026-12-04):
//   THIEFSKL FIGHTER_THIEF 40 25 = THIEF; THIEFSCL / CLASISKL multiclass columns = best part (CLERIC_RANGER move
//   silently = RANGER); TRAPLIMT thief multis 6; NUMWSLOT every multiclass 2 (FIGHTER 4, MAGE 2); ALIGNMNT
//   FIGHTER_DRUID = DRUID, CLERIC_RANGER = RANGER; ABCLASRQ FIGHTER_DRUID 9 0 0 0 12 15 = max(FIGHTER, DRUID);
//   STRTGOLD MAGE_THIEF = THIEF, CLERIC_THIEF = CLERIC, FIGHTER_MAGE = FIGHTER (most gold); CLSWPBON multis
//   GETS_PROF_APR 1 with a warrior part, ZERO_SKILL_THAC0 the best part (MAGE_THIEF 5 is the one exception);
//   FALLEN default 1, BLACKGUARD 0; CLASTHAC all 0; PROFSMAX all rows equal; ABCLSMOD only BEAST_FRIEND (-2).
constexpr TableRule kRules[] = {
    {"THIEFSKL", nullptr, CellRule::Max, false},
    {"THIEFSCL", nullptr, CellRule::Max, false},
    {"TRAPLIMT", nullptr, CellRule::Max, false},
    {"CLASISKL", nullptr, CellRule::Max, false},
    {"CLASTHAC", nullptr, CellRule::Min, false},
    {"NUMWSLOT", nullptr, CellRule::Min, false},
    {"PROFSMAX", nullptr, CellRule::Max, false},
    {"FALLEN", nullptr, CellRule::Min, false},
    {"LUABBR", nullptr, CellRule::First, false},
    {"CLASCOLR", nullptr, CellRule::First, false},
    {"STRTGOLD", nullptr, CellRule::Richest, true},
    {"ABCLASRQ", nullptr, CellRule::Max, true},
    {"ABCLSMOD", nullptr, CellRule::Sum, true},
    {"ALIGNMNT", nullptr, CellRule::Min, true},
    {"CLSRCREQ", nullptr, CellRule::Races, true},
    {"CLSWPBON", "GETS_PROF_APR", CellRule::Max, false},
    {"CLSWPBON", "UNARMED_DIVISOR", CellRule::Max, false},
    {"CLSWPBON", "ZERO_SKILL_THAC0", CellRule::Min, false},
};

using GetAtFn = const void* (*)(const void*, const void*, const void*);
Word g_getAt = 0;

bool SameRes(const char* a, const char* res)
{
    for (int i = 0; i < 8; ++i) {
        const char x = a[i] >= 'a' && a[i] <= 'z' ? static_cast<char>(a[i] - 32) : a[i];
        if (x != res[i])
            return false;
        if (!x)
            return true;
    }
    return res[8] == 0;
}

bool SameUpper(const char* a, const char* b)
{
    for (;; ++a, ++b) {
        const char x = *a >= 'a' && *a <= 'z' ? static_cast<char>(*a - 32) : *a;
        const char y = *b >= 'a' && *b <= 'z' ? static_cast<char>(*b - 32) : *b;
        if (x != y)
            return false;
        if (!x)
            return true;
    }
}

const TableRule* RuleOf(const void* table, const char* column)
{
    const char* res = reinterpret_cast<const char*>(reinterpret_cast<Word>(table) + k2DResRef);
    for (const TableRule& r : kRules)
        if (SameRes(res, r.res) && (!r.column || SameUpper(column, r.column)))
            return &r;
    return nullptr;
}

const char* Text(const void* cstring)
{
    const char* t = *static_cast<const char* const*>(cstring);
    return t ? t : "";
}

// A CString built and freed by the engine.
class TempString {
public:
    explicit TempString(const char* text)
    {
        if (const Word ctor = Sym(kStringCtor))
            reinterpret_cast<void (*)(void*, const char*)>(ctor)(&data_, text);
    }
    ~TempString()
    {
        if (data_)
            if (const Word dtor = Sym(kStringDtor))
                reinterpret_cast<void (*)(void*)>(dtor)(&data_);
    }
    TempString(const TempString&) = delete;
    TempString& operator=(const TempString&) = delete;
    const void* Object() const { return &data_; }

private:
    Word data_ = 0;
};

// The engine's cell, nullptr when it is the default (name missing).
const char* EngineCell(const void* table, const char* column, const char* row)
{
    TempString c(column), r(row);
    const void* cell = reinterpret_cast<GetAtFn>(g_getAt)(table, c.Object(), r.Object());
    if (cell == reinterpret_cast<const void*>(reinterpret_cast<Word>(table) + k2DDefault))
        return nullptr;
    return Text(cell);
}

// Built cells, kept for the life of the process (engine CStrings never freed: GetAt returns a reference).
std::mutex g_cacheMutex;
std::unordered_map<std::string, Word> g_cache;

const void* Cached(const std::string& key, const char* text)
{
    std::lock_guard<std::mutex> lock(g_cacheMutex);
    auto it = g_cache.find(key);
    if (it == g_cache.end()) {
        Word s = 0;
        if (const Word ctor = Sym(kStringCtor))
            reinterpret_cast<void (*)(void*, const char*)>(ctor)(&s, text);
        it = g_cache.emplace(key, s).first;
    }
    return &it->second;
}

// The creature whose part kits name the parts, 0 for the true class rows.
Word KitSprite(const TableRule& rule, const Row& r)
{
    if (const Word s = ScopeSprite())
        return s;
    if (!rule.creation)
        return 0;
    const Word s = EditedSprite();
    return s && FindName(r.name) == Find(ClassOfSprite(s)) ? s : 0;
}

// CLSRCREQ (column = race, row = class), extended from the engine's rule (humans dual-class, CLSRCREQ HUMAN 0 for
// every engine multiclass): a non-human race needs every part and every engine multiclass made of parts of the
// class to allow it; humans none.
bool NonHumanAllowed(const void* table, const char* race, const Row& r, const void* rules)
{
    char name[64];
    long v = 0;
    for (int i = 0; i < r.count; ++i) {
        EngineClassName(rules, r.sub[i], kKitTrueClass, name, sizeof(name));
        const char* cell = EngineCell(table, race, name);
        if (!cell || !ParseInt(cell, v) || v == 0)
            return false;
    }
    for (const VanillaMulti& m : kVanillaMultiParts) {
        if (!MadeOfParts(m, r))
            continue;
        const char* cell = EngineCell(table, race, m.name);
        if (cell && ParseInt(cell, v) && v == 0)
            return false;
    }
    return true;
}

const char* RaceCell(const void* table, const char* race, const Row& r, const void* rules)
{
    if (Opt().races == RaceRule::Free)
        return "1";
    // Humans take no engine multiclass (CLSRCREQ HUMAN 0): no IEX class either (maintainer decision, 2026-12-04: classes
    // no other race may take, such as paladin or monk combinations, need the Free Races option).
    if (SameUpper(race, "HUMAN"))
        return "0";
    return NonHumanAllowed(table, race, r, rules) ? "1" : "0";
}

const void* HookGetAt(const void* table, const void* column, const void* row)
{
    const void* cell = reinterpret_cast<GetAtFn>(g_getAt)(table, column, row);
    // Free kits / free dual-class options (free_kits.cpp): kit race rules and DUALCLAS get another answer.
    if ((Opt().freeKits || Opt().freeDual || Opt().races == RaceRule::Free || Opt().noMinimums || Opt().noAlignment ||
         Opt().noFall) &&
        column && row) {
        if (const char* text = FreeRulesCell(table, Text(column), Text(row)))
            return Cached(std::string("free|") + text, text);
    }
    if (cell != reinterpret_cast<const void*>(reinterpret_cast<Word>(table) + k2DDefault))
        return cell;
    const char* col = Text(column);
    const TableRule* rule = RuleOf(table, col);
    if (!rule)
        return cell;
    const char* rowName = Text(row);
    bool byRow = true;
    const Row* r = FindName(rowName);
    if (!r) {
        r = FindName(col);
        byRow = false;
    }
    if (!r || r->count == 0)
        return cell;

    const void* rules = GameRules();
    const char* def = Text(cell);
    std::string key(reinterpret_cast<const char*>(reinterpret_cast<Word>(table) + k2DResRef), 8);
    key += '|';
    key += col;
    key += '|';
    key += rowName;

    if (rule->rule == CellRule::Races) {
        if (!byRow)
            return cell;
        const char* text = RaceCell(table, col, *r, rules);
        key += Opt().races == RaceRule::Free ? "|free" : "|vanilla";
        return Cached(key, text);
    }

    // The parts' names (with their kits when the creature is known).
    const Word sprite = rules ? KitSprite(*rule, *r) : 0;
    char names[3][64] = {};
    for (int i = 0; i < r->count; ++i) {
        const std::uint32_t kit = sprite ? PartKit(sprite, rules, r->sub[i]) : kKitTrueClass;
        EngineClassName(rules, r->sub[i], kit, names[i], sizeof(names[i]));
        key += '|';
        key += names[i];
    }
    {
        std::lock_guard<std::mutex> lock(g_cacheMutex);
        const auto it = g_cache.find(key);
        if (it != g_cache.end())
            return &it->second;
    }

    std::string cells[3];
    const char* parts[3] = {};
    for (int i = 0; i < r->count; ++i) {
        const char* c = byRow ? EngineCell(table, col, names[i]) : EngineCell(table, names[i], rowName);
        if (c) {
            cells[i] = c;
            parts[i] = cells[i].c_str();
        }
    }

    char out[64];
    if (rule->rule == CellRule::Richest) {
        // STRTGOLD: the part with the most expected gold gives the whole row.
        static const char* const kColumns[] = {"SIDES", "ROLLS", "MODIFIER", "MULTIPLIER"};
        int best = -1;
        long bestGold = 0;
        for (int i = 0; i < r->count; ++i) {
            if (!parts[i])
                continue;
            long v[4] = {};
            for (int k = 0; k < 4; ++k) {
                const char* c = EngineCell(table, kColumns[k], names[i]);
                if (!c || !ParseInt(c, v[k]))
                    v[k] = 0;
            }
            const long gold = StartingGold2(v[0], v[1], v[2], v[3]);
            if (best < 0 || gold > bestGold) {
                best = i;
                bestGold = gold;
            }
        }
        if (best < 0)
            return cell;
        return Cached(key, parts[best]);
    }
    if (!CombineCells(rule->rule, parts, r->count, def, out, sizeof(out)))
        return cell;
    return Cached(key, out);
}

template <typename F>
const void* Fn(F f)
{
    return reinterpret_cast<const void*>(f);
}

// Sprite scopes: the thief skill and innate skill functions name the creature, so its part kits count.
Word g_thiefStart, g_thiefLevelUp, g_thiefPercent, g_innateSkill, g_snareLimit;

int HookThiefSkillsStart(const void* rules, void* sprite)
{
    AbilityScope scope(sprite);
    const int start = reinterpret_cast<int (*)(const void*, void*)>(g_thiefStart)(rules, sprite);
    // saBardSkillPoints (multiclass_sites.cpp): the level-up's bard branch computes start - old level x LEVEL_POINTS;
    // start = new level x LEVEL_POINTS gives the thief's (new - old) x LEVEL_POINTS.
    int bardLevel = 0;
    if (BardLevelUpStart(sprite, bardLevel))
        return bardLevel * reinterpret_cast<int (*)(const void*, void*)>(g_thiefLevelUp)(rules, sprite);
    return start;
}

int HookThiefSkillsLevelUp(const void* rules, void* sprite)
{
    AbilityScope scope(sprite);
    return reinterpret_cast<int (*)(const void*, void*)>(g_thiefLevelUp)(rules, sprite);
}

int HookSetSnareLimit(const void* rules, void* sprite)
{
    AbilityScope scope(sprite);
    return reinterpret_cast<int (*)(const void*, void*)>(g_snareLimit)(rules, sprite);
}

// CString arguments by value: one pointer (CString = char*) passed by address on both ABIs (non-trivial class).
int HookThiefSkillPercentage(const void* rules, void* sprite, void* skill, std::uint8_t cls)
{
    AbilityScope scope(sprite);
    return reinterpret_cast<int (*)(const void*, void*, void*, std::uint8_t)>(g_thiefPercent)(rules, sprite, skill,
                                                                                              cls);
}

int HookInnateClassSkill(const void* rules, void* sprite, void* skill)
{
    AbilityScope scope(sprite);
    return reinterpret_cast<int (*)(const void*, void*, void*)>(g_innateSkill)(rules, sprite, skill);
}

} // namespace

bool RaceAllowed(const Row& r, std::uint8_t race)
{
    // CRuleTables::m_tCLSRCREQ (EE_CHECK_OFFSET line 1335; Windows the same: constructor
    // 0x2369a1, read at 0x249f46).
    constexpr std::uint32_t kClsRcReq = 0x3708;
    static const char* const kRaces[] = {"", "HUMAN", "ELF", "HALF_ELF", "DWARF", "HALFLING", "GNOME", "HALFORC"};
    const char* raceName = race == 0x99 ? "ELF" : race < 8 ? kRaces[race] : "";
    const void* rules = GameRules();
    if (!kClsRcReq || !rules || !*raceName || !g_getAt)
        return Opt().races == RaceRule::Free;
    const void* table = reinterpret_cast<const void*>(reinterpret_cast<Word>(rules) + kClsRcReq);
    long v = 0;
    if (const char* own = EngineCell(table, raceName, r.name))  // a mod's row
        return ParseInt(own, v) && v != 0;
    return std::strcmp(RaceCell(table, raceName, r, rules), "1") == 0;
}

void TableTargets(std::vector<HookTarget>& out)
{
    out.push_back({kGetAt, Fn(&HookGetAt), &g_getAt});
    out.push_back({"_ZNK11CRuleTables19GetThiefSkillsStartEP11CGameSprite", Fn(&HookThiefSkillsStart), &g_thiefStart});
    out.push_back({"_ZNK11CRuleTables21GetThiefSkillsLevelUpEP11CGameSprite", Fn(&HookThiefSkillsLevelUp),
                   &g_thiefLevelUp});
    out.push_back({"_ZNK11CRuleTables16GetSetSnareLimitEP11CGameSprite", Fn(&HookSetSnareLimit), &g_snareLimit});
    out.push_back({"_ZNK11CRuleTables23GetThiefSkillPercentageEP11CGameSprite7CStringh", Fn(&HookThiefSkillPercentage),
                   &g_thiefPercent});
    out.push_back({"_ZNK11CRuleTables19GetInnateClassSkillEP11CGameSprite7CString", Fn(&HookInnateClassSkill),
                   &g_innateSkill});
}

} // namespace iex::multiclass
