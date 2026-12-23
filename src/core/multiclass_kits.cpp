#include "engine_types.h"
#include "kit_limit.h"
#include "log.h"
#include "multiclass_internal.h"

#include <cctype>
#if defined(_MSC_VER) && !defined(__clang__)
#include <intrin.h>
#endif
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <vector>

// One kit per part of an IEX class (docs/MULTICLASS.md, "Kits"). The engine has one kit per creature (CRE +0x244,
// CCreatureFileHeader m_mageSpecUpperWord / m_mageSpecialization); an IEX creature keeps one kit there and up to two
// more in its LOCALS variables IEXMCKIT2 and IEXMCKIT3 (KITLIST.2DA row numbers, saved with the creature; a script
// sets them with SetGlobal("IEXMCKIT2","LOCALS",<row>)). A kit belongs to the part whose class is its KITLIST CLASS,
// so the order of the three does not matter. The engine's own kit rules (specialist school, kit powers tested by
// kit bits) keep reading the CRE kit only; IEX gives every part its kit for:
//   - class abilities (CLAB): CRuleTables::GetClassAbilityTable called by CGameSprite::AddClassAbilities /
//     RemoveClassAbilities (the 2.7.3 binaries)
// gets the kit of the part it asks for;
//   - item and spell usability: CGameSprite::GetKitMask ORs the KITLIST UNUSABLE
//     masks of every kit of the creature (an item a kit forbids stays forbidden, as the class bits);
//   - weapon proficiencies (multiclass_rules.cpp, GetClassProficiency).

namespace iex::multiclass {

namespace {

constexpr std::uint32_t kKitTrueClass = 0x4000;  // CRuleTables::KIT_TRUECLASS
constexpr int kKitListUnusable = 6;              // include/ee/ruletables.h:504-506
constexpr int kKitListClass = 7;
constexpr int kKitListKitIds = 8;
constexpr const char* kKitLocals[] = {"IEXMCKIT2", "IEXMCKIT3"};

// CRuleTables::m_tKitList; the same on Windows (the
// CRuleTables constructor, Baldur.exe 0x2367ae; see multiclass_rules.cpp).
constexpr std::uint32_t kKitList = 0x2610;

struct KitLayout {
    std::uint32_t baseStats = 0, upper = 0, lower = 0, locals = 0, entries = 0, count = 0, varSize = 0, name = 0,
                  intValue = 0, game = 0;
    bool ok = false;
};

const KitLayout& Layout()
{
    static const KitLayout layout = [] {
        KitLayout l;
        const TypeDesc* sprite = engineTypes.Get("CGameSprite");
        const TypeDesc* cre = engineTypes.Get("CCreatureFileHeader");
        const TypeDesc* hash = engineTypes.Get("CVariableHash");
        const TypeDesc* var = engineTypes.Get("CVariable");
        const TypeDesc* chitin = engineTypes.Get("CBaldurChitin");
        l.ok = sprite && cre && hash && var && chitin && sprite->Find("m_baseStats", l.baseStats) &&
               cre->Find("m_mageSpecUpperWord", l.upper) && cre->Find("m_mageSpecialization", l.lower) &&
               sprite->Find("m_pLocalVariables", l.locals) && hash->Find("m_hashEntries", l.entries) &&
               hash->Find("m_nTableEntries", l.count) && var->Find("m_name", l.name) &&
               var->Find("m_intValue", l.intValue) && chitin->Find("m_pObjectGame", l.game);
        l.varSize = var ? var->size : 0;
        return l;
    }();
    return layout;
}

bool SameName(const char* a, const char* b)
{
    for (int i = 0; i < 32; ++i) {
        const int x = std::toupper(static_cast<unsigned char>(a[i]));
        const int y = std::toupper(static_cast<unsigned char>(b[i]));
        if (x != y)
            return false;
        if (!x)
            return true;
    }
    return true;
}

// LOCALS integer of a creature, 0 when it has none.
int LocalInt(Word sprite, const char* name)
{
    const KitLayout& l = Layout();
    const Word hash = Read<Word>(sprite + l.locals);
    if (!hash)
        return 0;
    const Word entries = Read<Word>(hash + l.entries);
    const std::int32_t count = Read<std::int32_t>(hash + l.count);
    for (std::int32_t i = 0; entries && i < count; ++i) {
        const Word entry = entries + static_cast<Word>(i) * l.varSize;
        const char* n = reinterpret_cast<const char*>(entry + l.name);
        if (n[0] && SameName(n, name))
            return Read<std::int32_t>(entry + l.intValue);
    }
    return 0;
}

// LOCALS string of a creature (CVariable::m_stringValue, 32 characters, saved with it) into `out`, "" for none.
void LocalString(Word sprite, const char* name, char* out, std::size_t size)
{
    out[0] = 0;
    const KitLayout& l = Layout();
    static const std::uint32_t stringValue = [] {
        std::uint32_t off = 0;
        const TypeDesc* var = engineTypes.Get("CVariable");
        return var && var->Find("m_stringValue", off) ? off : 0;
    }();
    if (!l.ok || !stringValue || !sprite || size == 0)
        return;
    const Word hash = Read<Word>(sprite + l.locals);
    if (!hash)
        return;
    const Word entries = Read<Word>(hash + l.entries);
    const std::int32_t count = Read<std::int32_t>(hash + l.count);
    for (std::int32_t i = 0; entries && i < count; ++i) {
        const Word entry = entries + static_cast<Word>(i) * l.varSize;
        const char* n = reinterpret_cast<const char*>(entry + l.name);
        if (n[0] && SameName(n, name)) {
            const char* text = reinterpret_cast<const char*>(entry + stringValue);
            std::size_t k = 0;
            for (; k + 1 < size && k < 32 && text[k]; ++k)
                out[k] = text[k];
            out[k] = 0;
            return;
        }
    }
}

int KitRows(const void* rules)
{
    return Read<std::int16_t>(reinterpret_cast<Word>(rules) + kKitList + 0x32);
}

// A creature's kit is the KITIDS value of its KITLIST row (BG2EE 2.7.3: 0x4001.. for most kits, the engine's old
// bits 0x40.. for the mage specialists, 0x40000000 barbarian, 0x80000000 wild mage), as OnKitSelectButtonClick
// writes it (the 2.7.3 binaries).
std::uint32_t RowKit(const void* rules, int row)
{
    unsigned kit = 0;
    if (row <= 0 || row >= KitRows(rules) ||
        std::sscanf(RuleCellAt(rules, kKitList, kKitListKitIds, row), "%x", &kit) != 1)
        return 0;
    return kit;
}

// KITLIST row of a kit value, -1 for none (KIT_TRUECLASS alone = no kit).
int KitRow(const void* rules, std::uint32_t kit)
{
    if (!kKitList || kit == kKitTrueClass || kit == 0)
        return -1;
    const int rows = KitRows(rules);
    for (int row = 1; row < rows; ++row)
        if (RowKit(rules, row) == kit)
            return row;
    return -1;
}

int KitClass(const void* rules, std::uint32_t kit)
{
    const int row = KitRow(rules, kit);
    int cls = -1;
    if (row < 0 || std::sscanf(RuleCellAt(rules, kKitList, kKitListClass, row), "%d", &cls) != 1)
        return -1;
    return cls;
}

std::uint32_t KitMask(const void* rules, std::uint32_t kit)
{
    const int row = KitRow(rules, kit);
    unsigned mask = 0;
    if (row < 0 || std::sscanf(RuleCellAt(rules, kKitList, kKitListUnusable, row), "%X", &mask) != 1)
        return 0;
    return mask;
}

} // namespace

// LOCALS integer of a creature, 0 when it has none.
int SpriteLocalInt(Word sprite, const char* name)
{
    return Layout().ok ? LocalInt(sprite, name) : 0;
}

void SpriteLocalString(Word sprite, const char* name, char* out, std::size_t size)
{
    LocalString(sprite, name, out, size);
}

// CLASS of the KITLIST row whose ROWNAME is `name` (case-insensitive), -1 when no kit has that name.
int KitClassOfRowName(const void* rules, const char* name)
{
    if (!kKitList || !rules || !name || !*name)
        return -1;
    const int rows = KitRows(rules);
    for (int row = 1; row < rows; ++row) {
        const char* n = RuleCellAt(rules, kKitList, 0, row);
        int i = 0;
        for (; n[i] && name[i]; ++i)
            if (std::toupper(static_cast<unsigned char>(n[i])) != std::toupper(static_cast<unsigned char>(name[i])))
                break;
        if (n[i] || name[i])
            continue;
        int cls = -1;
        return std::sscanf(RuleCellAt(rules, kKitList, kKitListClass, row), "%d", &cls) == 1 ? cls : -1;
    }
    return -1;
}

namespace {

std::uint32_t BaseKitOf(Word sprite)
{
    const KitLayout& l = Layout();
    const Word cre = sprite + l.baseStats;
    return (static_cast<std::uint32_t>(Read<std::uint16_t>(cre + l.upper)) << 16) | Read<std::uint16_t>(cre + l.lower);
}

// --- hooks ----------------------------------------------------------------------------------------------------

Word g_getClassAbilityTable, g_addClassAbilities, g_removeClassAbilities, g_getKitMask;

// The creature whose class abilities are being added or removed (game thread only).
thread_local Word t_abilitySprite = 0;

void HookAddClassAbilities(void* sprite, std::uint8_t cls, std::int16_t levels, int feedback)
{
    AbilityScope scope(sprite);
    reinterpret_cast<void (*)(void*, std::uint8_t, std::int16_t, int)>(g_addClassAbilities)(sprite, cls, levels,
                                                                                            feedback);
}

void HookRemoveClassAbilities(void* sprite, std::uint8_t cls, std::int16_t levels)
{
    AbilityScope scope(sprite);
    reinterpret_cast<void (*)(void*, std::uint8_t, std::int16_t)>(g_removeClassAbilities)(sprite, cls, levels);
}

// GetClassAbilityTable(class, kit) uses the kit only when its KITLIST CLASS is `class`: for a part of an IEX
// creature or of one of the engine's multiclasses (KitPartsOf), the kit of that part.
const void* HookGetClassAbilityTable(const void* rules, std::uint8_t cls, std::uint32_t kit)
{
    const auto engine = reinterpret_cast<const void* (*)(const void*, std::uint8_t, std::uint32_t)>(
        g_getClassAbilityTable);
    if (t_abilitySprite && KitPartsOf(ClassOfSprite(t_abilitySprite)))
        kit = PartKit(t_abilitySprite, rules, cls);
    // The kit-limit redirect before this hook saw the CRE kit only: a part kit on a KITLIST row past the engine's 256
    // CLAB slots would make the engine read past its array (kit_limit.h).
    if (const void* table = KitLimitClassAbilityTable(rules, cls, kit))
        return table;
    return engine(rules, cls, kit);
}

// The engine reads GetKitMask for two things: item usability (the ITM kit bits, CInfGame::CheckItemUsable and
// SwapItemPersonal and CInfGame2.cpp:1445) and the kit's identity (bit 31 =
// Wild Mage: random caster level wild surges CGameSprite07b.cpp:592 / 08b.cpp:525 /
// wild mage spells CGameSprite12.cpp:599; school bits 0x40..0x2000 = specialist:
// CGameSprite13.cpp:1129; Inquisitor, Stalker, no-backstab bits...). The additive item rule
// is for the first use only: at the two item calls (IEX_Site_KitMaskItemView / Equip of the engine description,
// recognised by the hook's return address, as every call reaches it straight from its `call`) it may give the AND of
// the kits; every other call gets the OR, so a Wild Mage part stays a Wild Mage (Crack Baby, 2026-12-10: Cleric of
// Tempus / Wild Mage / Shadowdancer with the additive rule had neither random levels nor surges).
bool ItemUsabilityCall(Word returnAddress)
{
    static const Word view = Sym("IEX_Site_KitMaskItemView"), equip = Sym("IEX_Site_KitMaskItemEquip");
    return returnAddress && ((view && returnAddress == view + 5) || (equip && returnAddress == equip + 5));
}

#if defined(_MSC_VER) && !defined(__clang__)
#define IEX_RETURN_ADDRESS() reinterpret_cast<Word>(_ReturnAddress())
#else
#define IEX_RETURN_ADDRESS() reinterpret_cast<Word>(__builtin_return_address(0))
#endif

// GetKitMask: the CRE kit's mask (engine) ORed with the UNUSABLE mask of the other kits. With no CRE kit (0x4000,
// "true class") the other kits' masks alone.
std::uint32_t HookGetKitMask(void* sprite)
{
    const Word caller = IEX_RETURN_ADDRESS();
    const std::uint32_t engine = reinterpret_cast<std::uint32_t (*)(void*)>(g_getKitMask)(sprite);
    const auto self = reinterpret_cast<Word>(sprite);
    const Row* r = KitPartsOf(ClassOfSprite(self));
    if (!r || !Layout().ok || !kKitList)
        return engine;
    const void* rules = GameRules();
    if (!rules)
        return engine;
    // Restrictive (default): OR of the kits' masks. Additive (option): only what every part forbids, a part
    // without kit forbidding nothing.
    // The option is for IEX classes only (the engine's multiclasses keep the engine's item rule), and for the item
    // calls only (above).
    const bool additive = Opt().items == ItemRule::Additive && Find(ClassOfSprite(self)) != nullptr &&
                          ItemUsabilityCall(caller);
    std::uint32_t mask = additive ? 0xffffffffu : 0;
    bool any = false;
    for (int i = 0; i < r->count; ++i) {
        const std::uint32_t kit = PartKit(self, rules, r->sub[i]);
        std::uint32_t part = 0;
        if (kit == BaseKitOf(self) && kit != kKitTrueClass)
            part = engine;  // the engine's answer for the CRE kit (old mage bits included)
        else if (kit != kKitTrueClass)
            part = KitMask(rules, kit);
        any = any || kit != kKitTrueClass;
        mask = additive ? (mask & part) : (mask | part);
    }
    return any ? CombinedKitMask(mask) : engine;
}

} // namespace

AbilityScope::AbilityScope(void* sprite) : saved_(t_abilitySprite)
{
    t_abilitySprite = reinterpret_cast<Word>(sprite);
}

Word ScopeSprite()
{
    return t_abilitySprite;
}

AbilityScope::~AbilityScope()
{
    t_abilitySprite = saved_;
}

const Row* KitPartsOf(std::uint8_t cls)
{
    if (const Row* r = Find(cls))
        return r;
    static const auto rows = [] {
        std::vector<Row> out(kVanillaMultis);
        for (int i = 0; i < kVanillaMultis; ++i) {
            Row& r = out[static_cast<std::size_t>(i)];
            r.defaultId = kVanillaMultiIds[i];
            for (std::uint8_t c : kVanillaMultiParts[i].sub)
                if (c)
                    r.sub[r.count++] = c;
            std::snprintf(r.name, sizeof(r.name), "%s", kVanillaMultiParts[i].name);
        }
        return out;
    }();
    for (int i = 0; i < kVanillaMultis; ++i)
        if (kVanillaMultiIds[i] == cls)
            return &rows[static_cast<std::size_t>(i)];
    return nullptr;
}

const void* GameRules()
{
    const KitLayout& l = Layout();
    static const Word chitinVar = Sym("g_pBaldurChitin");
    const Word chitin = chitinVar && l.ok ? Read<Word>(chitinVar) : 0;
    return chitin ? reinterpret_cast<const void*>(Read<Word>(chitin + l.game)) : nullptr;  // CInfGame : CRuleTables
}

std::uint32_t PartKit(Word sprite, const void* rules, std::uint8_t sub)
{
    if (!Layout().ok)
        return kKitTrueClass;
    const std::uint32_t base = BaseKitOf(sprite);
    if (!kKitList || !rules)
        return base;
    const int baseClass = KitClass(rules, base);
    if (baseClass == sub)
        return base;
    for (const char* name : kKitLocals) {
        const std::uint32_t kit = RowKit(rules, LocalInt(sprite, name));
        if (kit && KitClass(rules, kit) == sub)
            return kit;
    }
    // A CRE kit of no single part (a mod's kit of a whole multiclass, KITLIST CLASS 13 for Artisan's Arcane Trickster,
    // or no KITLIST row): every part gets the engine's own value.
    const Row* r = KitPartsOf(ClassOfSprite(sprite));
    if (base != kKitTrueClass && (!r || IndexOf(*r, static_cast<std::uint8_t>(baseClass)) < 0))
        return base;
    return kKitTrueClass;
}

PartKitScope::PartKitScope(void* sprite, std::uint8_t sub)
{
    const KitLayout& l = Layout();
    const void* rules = GameRules();
    if (!l.ok || !sprite || !rules || !kKitList)
        return;
    const auto self = reinterpret_cast<Word>(sprite);
    const Word cre = self + l.baseStats;
    upper_ = Read<std::uint16_t>(cre + l.upper);
    lower_ = Read<std::uint16_t>(cre + l.lower);
    const std::uint32_t kit = PartKit(self, rules, sub);
    if (kit == ((static_cast<std::uint32_t>(upper_) << 16) | lower_))
        return;
    sprite_ = self;
    Write<std::uint16_t>(cre + l.upper, static_cast<std::uint16_t>(kit >> 16));
    Write<std::uint16_t>(cre + l.lower, static_cast<std::uint16_t>(kit & 0xffff));
}

CreKitScope::CreKitScope(void* sprite, std::uint32_t kit)
{
    const KitLayout& l = Layout();
    if (!l.ok || !sprite)
        return;
    const auto self = reinterpret_cast<Word>(sprite);
    const Word cre = self + l.baseStats;
    upper_ = Read<std::uint16_t>(cre + l.upper);
    lower_ = Read<std::uint16_t>(cre + l.lower);
    if (kit == ((static_cast<std::uint32_t>(upper_) << 16) | lower_))
        return;
    sprite_ = self;
    Write<std::uint16_t>(cre + l.upper, static_cast<std::uint16_t>(kit >> 16));
    Write<std::uint16_t>(cre + l.lower, static_cast<std::uint16_t>(kit & 0xffff));
}

CreKitScope::~CreKitScope()
{
    if (!sprite_)
        return;
    const KitLayout& l = Layout();
    const Word cre = sprite_ + l.baseStats;
    Write<std::uint16_t>(cre + l.upper, upper_);
    Write<std::uint16_t>(cre + l.lower, lower_);
}

PartKitScope::~PartKitScope()
{
    if (!sprite_)
        return;
    const KitLayout& l = Layout();
    const Word cre = sprite_ + l.baseStats;
    Write<std::uint16_t>(cre + l.upper, upper_);
    Write<std::uint16_t>(cre + l.lower, lower_);
}

// True when a part of the creature (KitPartsOf) other than the one in its CRE header has the kit whose KITIDS value,
// without the 0x4000 bit, is `kitIds`: the engine tests some kits by the CRE kit alone (Shadowdancer's hiding in
// sight, (CRE kit & ~0x4000) == 0x21), which misses a kit kept in LOCALS
// IEXMCKIT2 / IEXMCKIT3.
bool OtherPartHasKit(Word sprite, std::uint32_t kitIds)
{
    const Row* r = sprite ? KitPartsOf(ClassOfSprite(sprite)) : nullptr;
    const void* rules = r && Layout().ok && kKitList ? GameRules() : nullptr;
    if (!rules)
        return false;
    const std::uint32_t base = BaseKitOf(sprite);
    for (int i = 0; i < r->count; ++i) {
        const std::uint32_t kit = PartKit(sprite, rules, r->sub[i]);
        if (kit != base && kit != kKitTrueClass && (kit & ~kKitTrueClass) == kitIds)
            return true;
    }
    return false;
}

Word SpriteById(int id)
{
    using GetShareFn = std::uint8_t (*)(int, Word*, bool);
    static const auto getShare = reinterpret_cast<GetShareFn>(Sym("_ZN16CGameObjectArray8GetShareEiPP11CGameObjectb"));
    Word object = 0;
    if (id == -1 || !getShare || getShare(id, &object, false) != 0)
        return 0;
    return object;
}

std::uint8_t ClassOfSprite(Word sprite)
{
    // CGameObject::m_typeAI +0x30 (both builds), class byte +0xb.
    return Read<std::uint8_t>(sprite + 0x30 + kTypeClass);
}

void KitTargets(std::vector<HookTarget>& out)
{
    if (!Layout().ok)
        Log("Multiclass: creature kit fields missing from the engine description, parts keep the CRE kit only");
    out.push_back({"_ZNK11CRuleTables20GetClassAbilityTableEhj", reinterpret_cast<const void*>(&HookGetClassAbilityTable),
                   &g_getClassAbilityTable});
    out.push_back({"_ZN11CGameSprite17AddClassAbilitiesEhsi", reinterpret_cast<const void*>(&HookAddClassAbilities),
                   &g_addClassAbilities});
    out.push_back({"_ZN11CGameSprite20RemoveClassAbilitiesEhs",
                   reinterpret_cast<const void*>(&HookRemoveClassAbilities), &g_removeClassAbilities});
    out.push_back({"_ZN11CGameSprite10GetKitMaskEv", reinterpret_cast<const void*>(&HookGetKitMask), &g_getKitMask});
}

} // namespace iex::multiclass
