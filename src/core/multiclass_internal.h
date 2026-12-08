#pragma once

// Shared by the multiclass modules (multiclass.cpp = table, core hooks, install; multiclass_rules.cpp = CRuleTables;
// multiclass_sprite.cpp = creatures, items, scripts). Not used outside them.

#include "multiclass_logic.h"

struct lua_State;

#include <cstdint>
#include <cstring>
#include <vector>

namespace iex::multiclass {

using Word = std::uintptr_t;

// Layouts, same on both 2.7.3 builds (engine description + decomp headers).
constexpr std::uint32_t kTypeClass = 0xb;      // CAIObjectType::m_Class (BYTE)
constexpr std::uint32_t kTypeRace = 0xa;       // CAIObjectType::m_Race
constexpr std::uint32_t kTypeInstance = 0xc;   // CAIObjectType::m_Instance (int)
constexpr std::uint32_t kStatsLevel1 = 0x46;   // CDerivedStats::m_nLevel1..3 (WORD)
constexpr std::uint32_t kStatsXP = 0x60;       // CDerivedStats::m_nLevel (DWORD, XP)
constexpr std::uint32_t kStatsBonusMage = 0xd4;
constexpr std::uint32_t kStatsBonusCleric = 0xd6;
constexpr std::uint32_t kStatsKit = 0x224;     // CDerivedStats::m_nKit

template <typename T>
T Read(Word a)
{
    T v;
    std::memcpy(&v, reinterpret_cast<const void*>(a), sizeof(T));
    return v;
}

template <typename T>
void Write(Word a, T v)
{
    std::memcpy(reinterpret_cast<void*>(a), &v, sizeof(T));
}

// Engine symbol address (0 = missing from the engine description).
Word Sym(const char* mangled);

// The row of an IEX class (loads IEXMULTI.2DA on first use), or nullptr: classes 0-21 and IDs the table does not
// list, which the engine keeps answering for.
const Row* Find(std::uint8_t cls);

// The row of an IEX class by its label (the class tables' row / column name), or nullptr.
const Row* FindName(const char* name);

inline const Row* FindType(const void* aiType)
{
    return Find(Read<std::uint8_t>(reinterpret_cast<Word>(aiType) + kTypeClass));
}

Levels LevelsOf(Word cds);

// sizeof(CDerivedStats) from the engine description (0 = unknown).
std::size_t StatsSize();

// One engine function redirected at every direct call (callsite records of the engine description) and tail jump
// (consts IEX.mc.jmp.<symbol>.<i>). `*original` receives the engine function's address before anything is written;
// the hook calls it for every class the table does not list.
struct HookTarget {
    const char* symbol;
    const void* hook;
    Word* original;
};

// Each module adds its targets; multiclass.cpp installs all of them or none.
void CoreTargets(std::vector<HookTarget>& out);
void RulesTargets(std::vector<HookTarget>& out);
void SpriteTargets(std::vector<HookTarget>& out);
void KitTargets(std::vector<HookTarget>& out);
void TableTargets(std::vector<HookTarget>& out);
void CreationTargets(std::vector<HookTarget>& out);
void FreeKitsTargets(std::vector<HookTarget>& out);  // free_kits.cpp
void FreeKitsSetLua(lua_State* L);
void FreeDualTargets(std::vector<HookTarget>& out);  // free_dual.cpp
void FreeDualSetLua(lua_State* L);

// LOCALS integer of a creature, 0 when it has none (multiclass_kits.cpp).
int SpriteLocalInt(Word sprite, const char* name);

// IEX dual-class (free_dual.cpp, docs/FREE_DUAL_EXT.md): old classes (LOCALS IEXDUAL, IEXDUAL2) and new classes of
// the creature's IEX class, read from the creature's own derived stats.
struct Dual {
    const Row* r = nullptr;
    Word cds = 0;
    std::uint8_t old[2] = {};
    int olds = 0;
    std::uint8_t nw[2] = {};
    int news = 0;
    std::uint16_t Level(std::uint8_t sub) const;
    bool IsOld(std::uint8_t sub) const;
    std::uint16_t NewLevel() const;        // the highest new class level
    bool Regained(std::uint8_t sub) const; // an old class usable again
    void Pair(std::uint8_t* active, std::uint8_t* inactive) const;
};
bool DualOf(const void* type, Dual& d);
// The dual state of the last creature whose (active, inactive) pair was this one for IEX class `r`, nullptr if none.
const Dual* LastDual(const Row* r, std::uint8_t active, std::uint8_t inactive);
// The first old class of the creature of `type` (LOCALS IEXDUAL), 0 when it is not an IEX dual-class;
// GetActiveInactiveClasses with that answer (new, old).
std::uint8_t DualOld(const void* type);
void ActiveInactive(const void* type, std::uint8_t* active, std::uint8_t* inactive);
// The old class of an IEX dual-class is usable again (its level below the new class's level).
bool DualRegained(const void* type);

// CLASS of the KITLIST row whose ROWNAME is `name`, -1 when no kit has that name (multiclass_kits.cpp).
int KitClassOfRowName(const void* rules, const char* name);

// Free kits / free dual-class answer for a cell, nullptr to keep the engine's (free_kits.cpp).
const char* FreeRulesCell(const void* table, const char* column, const char* row);

// A virtual function with no direct call: its slot in a class vtable (`vtable` = _ZTV symbol) is redirected.
struct VirtualTarget {
    const char* vtable;
    const char* symbol;
    const void* hook;
    Word* original;
};
void VirtualTargets(std::vector<VirtualTarget>& out);

// XPLEVEL.2DA experience of a base class at a level (-1 when the table is not known on this build).
int LevelXP(std::uint8_t cls, int level);

// CLSRCREQ for an IEX class (its row when a mod gave it one, else the race rule), whether or not it has an ID.
bool RaceAllowed(const Row& r, std::uint8_t race);

// Single call sites with a hook of their own (multiclass_sites.cpp): the engine description lists them as
// `const IEX.mc.<kind>.<i> <rva>`; each must hold a call to `symbol`. A site that is also a call site of a HookTarget
// gets this hook instead of the target's.
struct SiteKind {
    const char* kind;  // "site.as20", "call.monkLevel"...
    const char* symbol;
    const void* hook;
};
void SiteKinds(std::vector<SiteKind>& out);

// --- options (Baldur.lua [IEX], IEX options screen; IEX_Multiclass_SetOption at run time) ---

enum class WeaponRule : int {
    Vanilla = 0,  // best of the parts, capped as the engine's own multiclasses (WEAPPROF multiclass columns)
    Best = 1,     // best of the parts
};
enum class ItemRule : int {
    Restrictive = 0,  // not usable if any part (class bit, kit mask) forbids it: the engine's multiclass rule
    Additive = 1,     // usable if any part may use it
};
enum class RaceRule : int {
    Vanilla = 0,  // CLSRCREQ: every part and every engine multiclass made of its parts allow the race; humans only
                  // for a class no other race may take (paladin, monk combinations)
    Free = 1,     // any race
};
struct Options {
    WeaponRule weapons = WeaponRule::Vanilla;
    ItemRule items = ItemRule::Restrictive;
    RaceRule races = RaceRule::Vanilla;
    // Free kits (off by default): every kit of a class for every race (free_kits.cpp, docs/FREE_KITS.md).
    bool freeKits = false;
    // Free dual-class (off by default): DUALCLAS.2DA allows every class and kit to dual-class (free_kits.cpp).
    bool freeDual = false;
    // Free rules (off by default, free_kits.cpp FreeRulesCell, docs/FREE_KITS.md): no ability minimums (creation and
    // dual-class tables), no alignment limits (ALIGNMNT.2DA), no reputation fall
    // for paladins and rangers (FALLEN.2DA).
    bool noMinimums = false;
    bool noAlignment = false;
    bool noFall = false;
    // Fighter multiclass weapons (off by default, multiclass_rules.cpp HookGetClassProficiency): a multiclass with a
    // fighter part may raise each proficiency as high as a single-class fighter (WEAPPROF FIGHTER column; vanilla
    // multiclasses stop at 2 stars in weapons).
    bool fighterWeapons = false;
    // Extended dual-class (off by default, free_dual.cpp, docs/FREE_DUAL_EXT.md): a creature with two classes may
    // dual-class into a third.
    bool dualExt = false;
    bool AnyDual() const { return freeDual || dualExt; }
};
Options& Opt();

// --- shared engine helpers ---

// Cell (x column, y row) of a C2DArray member of CRuleTables (t1::At: m_default when out of range).
const char* RuleCellAt(const void* rules, std::uint32_t member, int x, int y);

// The game's CRuleTables (CInfGame derives from it), nullptr before a game object exists.
const void* GameRules();

// The engine's own CRuleTables::GetClassString(cls, kit) (unhooked) into `out`.
void EngineClassName(const void* rules, std::uint8_t cls, std::uint32_t kit, char* out, std::size_t size);

// The creature of the character creation / level-up screen, 0 when there is none; its object ID, -1 for none.
Word EditedSprite();
// CScreenCreateChar (also the dual-class / level-up screen), 0 when its layout is unknown (Windows).
Word CreateCharScreen();
int EditedSpriteId();

// Class byte of a creature's m_typeAI.
std::uint8_t ClassOfSprite(Word sprite);

// --- kits (multiclass_kits.cpp) ---

// The kit (KIT_TRUECLASS | KITLIST row, or the engine's old mage bits) of the part `sub` of an IEX creature:
// its CRE kit or LOCALS IEXMCKIT2 / IEXMCKIT3, whichever KITLIST CLASS is `sub`; KIT_TRUECLASS (0x4000) for none.
std::uint32_t PartKit(Word sprite, const void* rules, std::uint8_t sub);

// While alive, CRuleTables::GetClassAbilityTable answers with the part kits of `sprite` (set around every
// Add/RemoveClassAbilities, including the direct calls of multiclass_sprite.cpp).
// The creature of the innermost live AbilityScope, 0 when none.
Word ScopeSprite();

class AbilityScope {
public:
    explicit AbilityScope(void* sprite);
    ~AbilityScope();
    AbilityScope(const AbilityScope&) = delete;
    AbilityScope& operator=(const AbilityScope&) = delete;

private:
    Word saved_;
};

// While alive, the creature's CRE kit is the kit of its part `sub` (PartKit), so engine text built from the CRE kit
// (CGameSprite::GetExperienceEntry -> CRuleTables::GetClassStringMixed) names that part's kit. Restored on exit.
class PartKitScope {
public:
    PartKitScope(void* sprite, std::uint8_t sub);
    ~PartKitScope();
    PartKitScope(const PartKitScope&) = delete;
    PartKitScope& operator=(const PartKitScope&) = delete;

private:
    Word sprite_ = 0;
    std::uint16_t upper_ = 0, lower_ = 0;
};

} // namespace iex::multiclass
