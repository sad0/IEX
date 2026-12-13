#include "engine_types.h"
#include "log.h"
#include "multiclass_internal.h"

#include <cstdint>
#include <cstdio>
#include <cstring>
#include <string>

// Career rules (docs/MODDERS.md "Career rules"): one career of one creature reads other rows of the engine's class
// tables than its engine class slot. A mod that uses a slot for a class of its own (Skills and Abilities' Warlock on
// a thief slot, say) sets, per creature and per slot (lua/IEX_Career.lua, LOCALS saved with the creature):
//   IEXCAR          bit `slot` set = this creature has rules for that slot
//   IEXCARX<slot>   XPLEVEL.2DA row: level from experience, experience of the next level (level-up, records, the
//                   former class of a dual-class)
//   IEXCART<slot>   THAC0.2DA row
//   IEXCARA<slot>   CLSWPBON.2DA row read for GETS_PROF_APR ("*" = no weapon attack rate from this part)
//   IEXCARL<slot>   level this part counts with for WSPATCK.2DA in GetClassAPRBonus (decimal, its real level when
//                   lower): the column of the weapon attack bonus, without the warrior level of the slot
//   IEXCARS<slot>   name of the career in the HLA rows: LUABBR.2DA (which LU*.2DA table; multiclass: the part names
//                   joined by "_", this name in place of the slot's) and LUNUMAB.2DA (how many: <name>, or
//                   MULTI<parts><name>); a row the table does not have keeps the engine's row
// The engine picks those rows by name: GetClassString(part, KIT_TRUECLASS) in CRuleTables::GetNextLevelSubClass,
// GetNextLevelXP and FindTHAC0, GetClassString(part, 0) in GetClassAPRBonus, GetClassString(class, kit) in
// GetLevelUpAbilityTableString. Those call sites (consts IEX.mc.call.career*.<i>) answer with the career's row while a
// CareerScope names the creature: the hooks of GetNextLevel, GetTHAC0, GetClassAPRBonus and GetExperience
// and GetLevelUpAbilities(CGameSprite*, int) (multiclass_rules.cpp, multiclass_sprite.cpp).
// GetNumLevelUpAbilities (multiclass_rules.cpp) reads the career's LUNUMAB row. Everything else (CLAB, saving
// throws, hit points, proficiencies, thief skills, spells) keeps the slot's rows.

namespace iex::multiclass {

namespace {

constexpr const char* kGetShare = "_ZN16CGameObjectArray8GetShareEiPP11CGameObjectb";
constexpr const char* kGetClassString = "_ZNK11CRuleTables14GetClassStringEhj";
constexpr const char* kGetLevel = "_ZN13CDerivedStats8GetLevelEhh";
constexpr std::uint32_t kKitTrueClass = 0x4000;
// CRuleTables::m_tCLSWPBON, the same on Windows
// (GetClassAPRBonus, Baldur.exe 0x23cade lea rdi, [r14 + 0x3778]).
constexpr std::uint32_t kCLSWPBON = 0x3778;
constexpr const char* kMaskLocal = "IEXCAR";

thread_local CareerScope* t_scope = nullptr;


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

// The innermost scope that allows `use`, its creature looked up once.
CareerScope* ScopeFor(unsigned use)
{
    CareerScope* s = t_scope;
    if (!s || !(s->uses & use))
        return nullptr;
    if (!s->resolved) {
        s->resolved = true;
        if (!s->sprite && s->type)
            s->sprite = SpriteOfType(s->type);
        // a type without its creature (a copy, a sprite not in the object array yet): the creature of the scope around
        if (!s->sprite && s->outer)
            s->sprite = s->outer->sprite;
        s->mask = s->sprite ? static_cast<std::uint32_t>(SpriteLocalInt(s->sprite, kMaskLocal)) : 0;
    }
    return s->mask ? s : nullptr;
}

char Letter(unsigned use)
{
    switch (use) {
    case kCareerLevels: return 'X';
    case kCareerTHAC0: return 'T';
    case kCareerAPR: return 'A';
    case kCareerAPRLevel: return 'L';
    default: return 'S';
    }
}

// The career's value for (slot, use), false when the creature has none.
bool Rule(const CareerScope& s, std::uint8_t slot, unsigned use, char* out, std::size_t size)
{
    out[0] = 0;
    if (slot == 0 || slot > 30 || !(s.mask & (1u << slot)))
        return false;
    char name[16];
    std::snprintf(name, sizeof(name), "%s%c%u", kMaskLocal, Letter(use), static_cast<unsigned>(slot));
    SpriteLocalString(s.sprite, name, out, size);
    return out[0] != 0;
}

bool IsZero(const char* cell)
{
    return cell[0] == '0' && cell[1] == 0;
}

// A CLSWPBON row whose GETS_PROF_APR is "0" (attacks = none): a row no table has (the table's default, "0" in the
// game's file), else the first base class without it.
const char* NoAttackRow(const void* rules)
{
    static const char* const candidates[] = {"IEX_NO_APR", "MAGE", "CLERIC", "THIEF", "DRUID", "SORCERER", "BARD"};
    for (const char* c : candidates)
        if (IsZero(RulesCell(rules, kCLSWPBON, "GETS_PROF_APR", c)))
            return c;
    return "IEX_NO_APR";
}

// The row for `use` of part / class `cls`: false keeps the engine's name.
bool CareerRow(const void* rules, std::uint8_t cls, std::uint32_t kit, unsigned use, char* out, std::size_t size)
{
    const CareerScope* s = ScopeFor(use);
    if (!s)
        return false;
    if (use != kCareerHLA) {
        if (!Rule(*s, cls, use, out, size))
            return false;
        if (use == kCareerAPR && std::strcmp(out, "*") == 0)
            std::snprintf(out, size, "%s", NoAttackRow(rules));
        return true;
    }
    // HLA table: the class (or the active class of a dual-class) with every part that has a career name renamed.
    std::uint8_t parts[3] = {};
    int count = SubClassesOf(rules, cls, parts);
    if (count <= 0 || count > 3) {
        parts[0] = cls;
        count = 1;
    }
    bool any = false;
    char names[3][32];
    for (int i = 0; i < count; ++i)
        if (Rule(*s, parts[i], kCareerHLA, names[i], sizeof(names[i])))
            any = true;
        else
            EngineClassName(rules, parts[i], count == 1 ? kit : kKitTrueClass, names[i], sizeof(names[i]));
    if (!any)
        return false;
    constexpr std::uint32_t kLUAbbr = 0x2fd0;  // CRuleTables::m_tLUAbbr (ruletables.h:819; Windows 0x241a19)
    std::size_t n = 0;
    out[0] = 0;
    for (int i = 0; i < count && n + 1 < size; ++i) {
        const int w = std::snprintf(out + n, size - n, "%s%s", i ? "_" : "", names[i]);
        if (w < 0)
            break;
        n += static_cast<std::size_t>(w);
    }
    return RulesHasRow(rules, kLUAbbr, out);  // no such row: the engine's table
}

template <unsigned Use>
#if defined(_WIN32)
void* CareerClassString(const void* rules, void* result, std::uint8_t cls, std::uint32_t kit)
{
    ClassStringAtSite(rules, result, cls, kit);
#else
void* CareerClassString(void* result, const void* rules, std::uint8_t cls, std::uint32_t kit)
{
    ClassStringAtSite(result, rules, cls, kit);
#endif
    char row[128];
    if (CareerRow(rules, cls, kit, Use, row, sizeof(row)))
        AssignEngineString(result, row);
    return result;
}

// CDerivedStats::GetLevel(class, part) in GetClassAPRBonus (1526; consts
// IEX.mc.call.careerAPRLevel.<i>): the part's level, lowered to the career's aprLevel.
std::uint8_t CareerGetLevel(void* cds, std::uint8_t cls, std::uint8_t sub)
{
    using GetLevelFn = std::uint8_t (*)(void*, std::uint8_t, std::uint8_t);
    static const auto getLevel = reinterpret_cast<GetLevelFn>(Sym(kGetLevel));
    return static_cast<std::uint8_t>(CareerAPRLevel(sub, getLevel(cds, cls, sub)));
}

template <typename F>
const void* Fn(F f)
{
    return reinterpret_cast<const void*>(f);
}

} // namespace

CareerScope::CareerScope(const void* t, const void* s, unsigned u)
    : type(t), sprite(reinterpret_cast<Word>(s)), uses(u), outer(t_scope)
{
    t_scope = this;
}

CareerScope::~CareerScope()
{
    t_scope = outer;
}

void CareerClassName(const void* rules, std::uint8_t cls, std::uint32_t kit, unsigned use, char* out, std::size_t size)
{
    if (!CareerRow(rules, cls, kit, use, out, size))
        EngineClassName(rules, cls, kit, out, size);
}

void CareerSiteKinds(std::vector<SiteKind>& out)
{
    out.push_back({"call.careerXP", kGetClassString, Fn(&CareerClassString<kCareerLevels>)});
    out.push_back({"call.careerTHAC0", kGetClassString, Fn(&CareerClassString<kCareerTHAC0>)});
    out.push_back({"call.careerAPR", kGetClassString, Fn(&CareerClassString<kCareerAPR>)});
    out.push_back({"call.careerHLA", kGetClassString, Fn(&CareerClassString<kCareerHLA>)});
    out.push_back({"call.careerAPRLevel", kGetLevel, Fn(&CareerGetLevel)});
}

int CareerAPRLevel(std::uint8_t slot, int level)
{
    const CareerScope* s = ScopeFor(kCareerAPRLevel);
    char value[32];
    if (!s || level <= 0 || !Rule(*s, slot, kCareerAPRLevel, value, sizeof(value)))
        return level;
    int fixed = 0;
    if (std::sscanf(value, "%d", &fixed) != 1 || fixed < 1)
        return level;
    return fixed < level ? fixed : level;
}

bool CareerLevelUpRow(const void* rules, std::uint8_t sub, int classes, char* out, std::size_t size)
{
    constexpr std::uint32_t kLUNumAb = 0x3008;  // CRuleTables::m_tLUNumAb (multiclass_rules.cpp)
    const CareerScope* s = ScopeFor(kCareerHLA);
    char name[32];
    if (!s || !Rule(*s, sub, kCareerHLA, name, sizeof(name)))
        return false;
    if (classes > 1)
        std::snprintf(out, size, "MULTI%d%s", classes, name);
    else
        std::snprintf(out, size, "%s", name);
    return RulesHasRow(rules, kLUNumAb, out);
}

bool CareerAPRLevelAvailable()
{
    static const bool all = [] {
        std::uint64_t rva = 0;
        return CareerAvailable() && engineTypes.Const("IEX.mc.call.careerAPRLevel.0", rva);
    }();
    return all;
}

bool CareerAvailable()
{
    static const bool all = [] {
        for (const char* k : {"careerXP", "careerTHAC0", "careerAPR", "careerHLA"}) {
            std::uint64_t rva = 0;
            if (!engineTypes.Const(std::string("IEX.mc.call.") + k + ".0", rva))
                return false;
        }
        return true;
    }();
    return all;
}

} // namespace iex::multiclass
