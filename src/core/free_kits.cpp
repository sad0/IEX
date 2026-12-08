#include "engine_types.h"
#include "log.h"
#include "lua_api.h"
#include "multiclass_internal.h"

#include <cstdint>
#include <cstdio>
#include <cstring>

// Free kits and free dual-class (docs/FREE_KITS.md). Two options of the multiclass module, off by default (IEX does
// not change the game's rules unless asked):
//
// Free Kits (Baldur.lua [IEX] "Free Kits" = 1): every race may take every kit of its class.
//   - CScreenCreateChar::UpdateKitPanel (the 2.7.3 binaries) lists the kits of the
//     KITTABLE.2DA file for (race, class) that CLSRCREQ.2DA allows for the race. It is redirected at its call sites:
//     after the engine's list, IEX_FreeKits_Rebuild (lua/IEX_FreeKits.lua) builds chargen.kit again from the K_
//     files of every race column of the class row (the union, the race's own file first), and the kit count the
//     engine keeps (m_unk8fc, +0x8fc: more than one opens the kit panel) is set to the new count.
//   - CLSRCREQ cells read for a kit row (KITLIST ROWNAME) answer "1" (every reader of a kit's race rule).
//   - MGSRCREQ.2DA: every school for every race (IsValidMageSchool cells; GetClassStringLower, see below).
//   OnKitSelectButtonClick writes the picked KITLIST row without any race test.
//   BG2EE 2.7.3 data (checked 2026-12-04): a gnome mage's K_M_G.2DA lists only ILLUSIONIST (row 26), CLSRCREQ and
//   MGSRCREQ allow gnomes only that school; most other race limits are CLSRCREQ cells (K_F_G = K_F_H: Dwarven
//   Defender is kept to dwarves by CLSRCREQ alone).
//
// Free Dual Class (Baldur.lua [IEX] "Free Dual Class" = 1): DUALCLAS.2DA cells answer "1" for every class or kit
// whose class may dual-class into the column's class in CScreenCreateChar::MakeDualClass (
// a switch on the old class: the pairs of the engine's multiclasses only). The race rule (CLSRCREQ DUALCLASS column:
// humans) and the ability minimums (ABDCSCRQ, ABDCDSRQ) stay the engine's.

namespace iex::multiclass {

namespace {

constexpr std::uint32_t kKitTrueClass = 0x4000;

// CScreenCreateChar (include/ee/screencreatechar.h:295-353, Linux 2.7.3): m_nCurrentStep +0x768, m_unk8ea +0x8ea
// (class the kit list is for when not 0), m_unk8fc +0x8fc (kits listed).
// Windows: the same offsets (Baldur.exe 2.7.3 UpdateKitPanel 0x2c5c50: movzx r8d, byte [rcx+0x8ea]; cmp [rsi+0x768], 9;
// mov [rsi+0x8fc], eax).
constexpr bool kScreenKnown = true;
constexpr std::uint32_t kScreenStep = 0x768;
constexpr std::uint32_t kScreenListClass = 0x8ea;
constexpr std::uint32_t kScreenKitCount = 0x8fc;
constexpr int kPanelAlignment = 9;  // the step on which UpdateKitPanel checks ALIGNMNT

constexpr std::uint32_t kTypeAlignment = 0x17;  // CAIObjectType::m_Alignment (engine description)

// C2DArray (multiclass_tables.cpp): m_cResRef +8.
constexpr std::uint32_t k2DResRef = 0x8;

constexpr std::uint8_t kMage = 1, kFighter = 2, kCleric = 3, kThief = 4, kDruid = 11, kRanger = 12;

// MakeDualClass pairs (old class -> new classes).
bool EnginePair(std::uint8_t from, std::uint8_t to)
{
    switch (from) {
    case kMage: return to == kCleric || to == kThief || to == kFighter;
    case kFighter: return to == kThief || to == kDruid || to == kMage || to == kCleric;
    case kCleric: return to == kThief || to == kRanger || to == kMage || to == kFighter;
    case kThief: return to == kMage || to == kCleric || to == kFighter;
    case kDruid: return to == kFighter;
    case kRanger: return to == kCleric;
    default: return false;
    }
}

bool SameRes(const void* table, const char* res)
{
    const char* a = reinterpret_cast<const char*>(reinterpret_cast<Word>(table) + k2DResRef);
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

// Class of a DUALCLAS row or column name: a base class name, else a KITLIST kit's CLASS. 0 = unknown.
std::uint8_t ClassOfName(const void* rules, const char* name)
{
    static constexpr std::uint8_t kClasses[] = {kMage, kFighter, kCleric, kThief, kDruid, kRanger, 5, 6, 19, 20, 21};
    char buf[64];
    for (std::uint8_t c : kClasses) {
        EngineClassName(rules, c, kKitTrueClass, buf, sizeof(buf));
        if (SameUpper(buf, name))
            return c;
    }
    const int k = KitClassOfRowName(rules, name);
    return k > 0 && k < 256 ? static_cast<std::uint8_t>(k) : 0;
}

// The creature's kit value (CCreatureFileHeader m_mageSpecUpperWord << 16 | m_mageSpecialization), 0 when unknown.
std::uint32_t BaseKit(Word sprite)
{
    struct Offsets {
        std::uint32_t base = 0, upper = 0, lower = 0;
        bool ok = false;
    };
    static const Offsets o = [] {
        Offsets r;
        const TypeDesc* s = engineTypes.Get("CGameSprite");
        const TypeDesc* c = engineTypes.Get("CCreatureFileHeader");
        r.ok = s && c && s->Find("m_baseStats", r.base) && c->Find("m_mageSpecUpperWord", r.upper) &&
               c->Find("m_mageSpecialization", r.lower);
        return r;
    }();
    if (!o.ok)
        return 0;
    return (static_cast<std::uint32_t>(Read<std::uint16_t>(sprite + o.base + o.upper)) << 16) |
           Read<std::uint16_t>(sprite + o.base + o.lower);
}

lua_State* g_L = nullptr;
Word g_updateKitPanel = 0;

// After the engine's list: the union list from Lua (alignment checked on the alignment step, as the engine does).
void HookUpdateKitPanel(void* screen, void* sprite)
{
    reinterpret_cast<void (*)(void*, void*)>(g_updateKitPanel)(screen, sprite);
    if (!Opt().freeKits || !kScreenKnown || !screen || !sprite || !g_L)
        return;
    static const std::uint32_t start = [] {
        std::uint32_t off = 0;
        const TypeDesc* d = engineTypes.Get("CGameSprite");
        return d && d->Find("m_startTypeAI", off) ? off : 0;
    }();
    if (!start)
        return;
    const Word s = reinterpret_cast<Word>(sprite);
    const Word scr = reinterpret_cast<Word>(screen);
    std::uint8_t cls = Read<std::uint8_t>(scr + kScreenListClass);
    if (!cls)
        cls = Read<std::uint8_t>(s + start + kTypeClass);
    const std::uint8_t race = Read<std::uint8_t>(s + start + kTypeRace);
    const bool alignStep = Read<std::int32_t>(scr + kScreenStep) == kPanelAlignment;
    const std::uint8_t alignment = Read<std::uint8_t>(s + start + kTypeAlignment);

    lua_State* L = g_L;
    const int top = lua.gettop(L);
    lua.getglobal(L, "IEX_FreeKits_Rebuild");
    if (lua.type(L, -1) != LUA_TFUNCTION) {
        lua.settop(L, top);
        return;
    }
    lua.pushinteger(L, cls);
    lua.pushinteger(L, race);
    if (alignStep)
        lua.pushinteger(L, alignment);
    else
        lua.pushnil(L);
    lua.pushinteger(L, static_cast<std::int64_t>(BaseKit(s)));
    if (lua.pcallk(L, 4, 1, 0, 0, nullptr) == 0) {
        int isnum = 0;
        const auto n = lua.tointegerx(L, -1, &isnum);
        if (isnum && n >= 0)
            Write<std::int32_t>(scr + kScreenKitCount, static_cast<std::int32_t>(n));
    } else {
        const char* err = lua.tolstring(L, -1, nullptr);
        Log("Free kits: IEX_FreeKits_Rebuild failed: %s", err ? err : "(unknown)");
    }
    lua.settop(L, top);
}

// GetClassStringLower reads MGSRCREQ by index (inlined C2DArray::GetAt(int, int), not
// redirectable): for a race whose generalist cell (row 0) is not "1" it names a no-kit mage after the race's first
// allowed school and returns that school's kit, which CompleteCharacterClass writes
// into the creature (BG2EE 2.7.3: a gnome mage always becomes an Illusionist). With free kits, a no-kit call reads
// the HUMAN column (generalist allowed) for the duration of the call (game thread).
Word g_classStringLower = 0;

std::uint32_t HookClassStringLower(const void* rules, std::uint8_t cls, std::uint32_t kit, std::uint32_t flags,
                                   void* out, void* sprite)
{
    const auto engine = reinterpret_cast<std::uint32_t (*)(const void*, std::uint8_t, std::uint32_t, std::uint32_t,
                                                           void*, void*)>(g_classStringLower);
    static const std::uint32_t start = [] {
        std::uint32_t off = 0;
        const TypeDesc* d = engineTypes.Get("CGameSprite");
        return d && d->Find("m_startTypeAI", off) ? off : 0;
    }();
    if (!Opt().freeKits || kit != kKitTrueClass || !sprite || !start)
        return engine(rules, cls, kit, flags, out, sprite);
    const Word race = reinterpret_cast<Word>(sprite) + start + kTypeRace;
    const std::uint8_t was = Read<std::uint8_t>(race);
    if (was == 1)
        return engine(rules, cls, kit, flags, out, sprite);
    Write<std::uint8_t>(race, 1);  // HUMAN
    const std::uint32_t result = engine(rules, cls, kit, flags, out, sprite);
    Write<std::uint8_t>(race, was);
    return result;
}

// GetClassStringMixed, the mixed-case twin, reads MGSRCREQ the same way to fill the
// <MAGESCHOOL> token of CLASTEXT MIXED "<MAGESCHOOL>" (strref 1081 for MAGE): a gnome generalist would read
// "Illusionist" in the kit list (its no-kit entry) and on the character sheet. Same race swap.
Word g_classStringMixed = 0;

void HookClassStringMixed(const void* rules, std::uint8_t cls, std::uint32_t kit, std::uint32_t flags, void* out,
                          void* sprite)
{
    const auto engine = reinterpret_cast<void (*)(const void*, std::uint8_t, std::uint32_t, std::uint32_t, void*,
                                                  void*)>(g_classStringMixed);
    static const std::uint32_t start = [] {
        std::uint32_t off = 0;
        const TypeDesc* d = engineTypes.Get("CGameSprite");
        return d && d->Find("m_startTypeAI", off) ? off : 0;
    }();
    if (!Opt().freeKits || kit != kKitTrueClass || !sprite || !start) {
        engine(rules, cls, kit, flags, out, sprite);
        return;
    }
    const Word race = reinterpret_cast<Word>(sprite) + start + kTypeRace;
    const std::uint8_t was = Read<std::uint8_t>(race);
    Write<std::uint8_t>(race, 1);  // HUMAN
    engine(rules, cls, kit, flags, out, sprite);
    Write<std::uint8_t>(race, was);
}

} // namespace

// The free kits / free dual-class answer for a cell, nullptr to keep the engine's.
const char* FreeRulesCell(const void* table, const char* column, const char* row)
{
    // Free Races (Baldur.lua [IEX] 'Multiclass Races' = 1): every cell of CLSRCREQ.2DA allows the race, so every race
    // takes every class, vanilla multiclass (humans too: CScreenCreateChar::UpdateClassPanel),
    // kit, and may dual-class (row DUALCLASS, CScreenCharacter::IsDualClassButtonClickable).
    if (Opt().races == RaceRule::Free && SameRes(table, "CLSRCREQ"))
        return "1";
    if (Opt().noMinimums) {
        // Creation (RollAbility): the race and class minimums become 3, the lowest 3d6 roll
        // (0 would let the panel's minus button go below 3 and wrap the BYTE minimum with a negative race modifier);
        // the race maximums (MAX_ columns) stay. Dual-class: none.
        const bool min = std::strncmp(column, "MIN_", 4) == 0;
        if (min && (SameRes(table, "ABRACERQ") || SameRes(table, "ABCLASRQ")))
            return "3";
        if (min && (SameRes(table, "ABDCSCRQ") || SameRes(table, "ABDCDSRQ")))
            return "0";
    }
    if (Opt().noAlignment && SameRes(table, "ALIGNMNT"))
        return "1";  // CRuleTables::IsValidAlignment: every class and kit, every alignment
    // No reputation fall: CGameSprite::CheckReputation makes a paladin or ranger fall under the
    // reputation cutoff only when CRuleTables::CanFall (its only caller) reads 1 in FALLEN.2DA.
    // Story falls (actions RemovePaladinHood / RemoveRangerHood in scripts and dialogs) do not read it.
    if (Opt().noFall && SameRes(table, "FALLEN"))
        return "0";
    if (Opt().freeKits && SameRes(table, "CLSRCREQ")) {
        // A kit row (KITLIST ROWNAME); class rows keep the engine's (or the multiclass Races rule).
        const void* rules = GameRules();
        return rules && KitClassOfRowName(rules, row) > 0 ? "1" : nullptr;
    }
    if (Opt().freeKits && SameRes(table, "MGSRCREQ"))
        return "1";  // IsValidMageSchool: every school for every race
    if (Opt().freeDual && SameRes(table, "DUALCLAS")) {
        // Also rows the table lacks (BG2EE 2.7.3: BARBARIAN, WILDMAGE...), which the engine reads as its default 0.
        const void* rules = GameRules();
        if (!rules)
            return nullptr;
        const std::uint8_t from = ClassOfName(rules, row), to = ClassOfName(rules, column);
        return EnginePair(from, to) ? "1" : nullptr;
    }
    return nullptr;
}

void FreeKitsTargets(std::vector<HookTarget>& out)
{
    // Only where the engine description lists its call sites (Linux and Windows 2.7.3): the multiclass module installs
    // all its targets or none, so a build without them keeps the rest working (free kits then only change CLSRCREQ).
    constexpr const char* kKitPanel = "_ZN17CScreenCreateChar14UpdateKitPanelEP11CGameSprite";
    constexpr const char* kLower = "_ZNK11CRuleTables19GetClassStringLowerEhjjR7CStringP11CGameSprite";
    constexpr const char* kMixed = "_ZNK11CRuleTables19GetClassStringMixedEhjjR7CStringP11CGameSprite";
    if (engineTypes.CallSitesOf(kKitPanel).empty() || engineTypes.CallSitesOf(kLower).empty() ||
        engineTypes.CallSitesOf(kMixed).empty())
        return;
    out.push_back({kMixed, reinterpret_cast<const void*>(&HookClassStringMixed), &g_classStringMixed});
    out.push_back({kKitPanel, reinterpret_cast<const void*>(&HookUpdateKitPanel), &g_updateKitPanel});
    out.push_back({kLower, reinterpret_cast<const void*>(&HookClassStringLower), &g_classStringLower});
}

void FreeKitsSetLua(lua_State* L)
{
    g_L = L;
}

} // namespace iex::multiclass
