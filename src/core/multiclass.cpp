#include "multiclass.h"

#include "callsite_hook.h"
#include "engine_types.h"
#include "hook_points.h"
#include "iex_core.h"
#include "log.h"
#include "lua_api.h"
#include "multiclass_internal.h"
#include "platform_memory.h"

#include <algorithm>
#include <atomic>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <string>
#include <vector>

// Table, core hooks (sub-classes, usable sub-classes, class names, class levels) and install of every multiclass
// module. Engine behaviour reproduced for the IEX classes: the BG2EE 2.7.3 binaries, see
// multiclass_logic.h. C2DArray layout: m_pNamesX +0x10, m_pNamesY +0x18, m_pArray +0x20,
// m_default +0x28 (CString = char*), m_nSizeX +0x30, m_nSizeY +0x32 (short); object 0x38 bytes.

namespace iex::multiclass {

namespace {

constexpr std::size_t kC2DArraySize = 0x38;
constexpr const char* kLoad = "_ZN8C2DArray4LoadERK7CResRef";
constexpr const char* kPchNil = "_afxPchNil";
constexpr const char* kGetProfileInt = "_Z22BGGetPrivateProfileIntPKcS0_i";
constexpr const char* kStringAssign = "_ZN7CStringaSEPKc";
constexpr const char* kTableRes = "IEXMULTI";

// --- the table ---------------------------------------------------------------------------------------------

std::mutex g_tableMutex;
bool g_loaded = false;
Table g_table;
int g_refused = 0;
std::size_t g_statsSize = 0;
bool g_installed = false;

// --- per-game class IDs ---------------------------------------------------------------------------------------
// A game that moved a row to another ID keeps it in a GLOBAL variable IEXMC<id> whose string value is the row
// label (lua/IEX_Multiclass.lua writes them). The engine loads GLOBAL variables before any creature of the save
// (CInfGame::Unmarshal, the 2.7.3 binaries), so the first class question after a load can read
// them. g_mapStale: the game changed (start, IEX_Multiclass_ResetMapping on GameStateDestroyed) and the variables
// were not read yet; while the game has no variable at all (main menu, before a save's are loaded) the answer
// stays the default IDs and the read is tried again.
constexpr const char* kMapPrefix = "IEXMC";
std::atomic<bool> g_mapStale{true};

struct GameLayout {
    std::uint32_t game = 0, variables = 0, entries = 0, count = 0, size = 0, name = 0, text = 0;
    bool ok = false;
};

const GameLayout& Layout()
{
    static const GameLayout layout = [] {
        GameLayout l;
        const TypeDesc* chitin = engineTypes.Get("CBaldurChitin");
        const TypeDesc* game = engineTypes.Get("CInfGame");
        const TypeDesc* hash = engineTypes.Get("CVariableHash");
        const TypeDesc* var = engineTypes.Get("CVariable");
        l.ok = chitin && game && hash && var && chitin->Find("m_pObjectGame", l.game) &&
               game->Find("m_variables", l.variables) && hash->Find("m_hashEntries", l.entries) &&
               hash->Find("m_nTableEntries", l.count) && var->Find("m_name", l.name) &&
               var->Find("m_stringValue", l.text);
        l.size = var ? var->size : 0;
        return l;
    }();
    return layout;
}

// Reads the game's IEXMC* variables into g_table (called with g_tableMutex held). False while the game has no
// GLOBAL variable yet.
bool ReadGameMap()
{
    const GameLayout& l = Layout();
    const Word chitinVar = Sym("g_pBaldurChitin");
    const Word chitin = chitinVar && l.ok ? Read<Word>(chitinVar) : 0;
    const Word game = chitin ? Read<Word>(chitin + l.game) : 0;
    if (!game)
        return false;
    const Word hash = game + l.variables;
    const Word entries = Read<Word>(hash + l.entries);
    const std::int32_t count = Read<std::int32_t>(hash + l.count);
    g_table.ResetMap();
    bool any = false;
    const std::size_t prefix = std::strlen(kMapPrefix);
    for (std::int32_t i = 0; entries && i < count; ++i) {
        const Word entry = entries + static_cast<Word>(i) * l.size;
        const char* name = reinterpret_cast<const char*>(entry + l.name);
        if (!name[0])
            continue;
        any = true;
        if (std::strncmp(name, kMapPrefix, prefix) != 0)
            continue;
        const int id = std::atoi(name + prefix);
        char label[33] = {};
        std::memcpy(label, reinterpret_cast<const char*>(entry + l.text), 32);
        const int row = g_table.RowOf(label);
        if (row < 0 || !g_table.Map(static_cast<unsigned>(id), row))
            Log("Multiclass: saved game variable %.32s = %s ignored (no such class or ID not free)", name, label);
    }
    return any;
}

using LoadFn = void (*)(void* table, const void* resref);

class EngineCells : public Cells {
public:
    explicit EngineCells(Word t) : t_(t) {}
    const char* Cell(int column, int row) const override
    {
        if (column < 0 || column >= Columns() || row < 0 || row >= Rows())
            return "";
        return Str(Read<Word>(t_ + 0x20) + static_cast<Word>(Columns() * row + column) * sizeof(Word));
    }
    const char* ColumnName(int column) const override
    {
        const Word names = Read<Word>(t_ + 0x10);
        return names && column >= 0 && column < Columns() ? Str(names + column * sizeof(Word)) : "";
    }
    const char* RowName(int row) const override
    {
        const Word names = Read<Word>(t_ + 0x18);
        return names && row >= 0 && row < Rows() ? Str(names + row * sizeof(Word)) : "";
    }
    int Columns() const override { return Read<std::int16_t>(t_ + 0x30); }
    int Rows() const override { return Read<std::int16_t>(t_ + 0x32); }

private:
    static const char* Str(Word cstring)
    {
        const char* s = Read<const char*>(cstring);
        return s ? s : "";
    }
    Word t_;
};

// Class IDs other mods' classes hold: CLASS.IDS lines in IEX's range whose symbol is no IEX class (a mod that
// registers its own classes there, e.g. a sorcerer multiclass pack). Those IDs are left to that mod: the IEX class
// with that default ID gets an ID only when a game uses it (lua/IEX_Multiclass.lua). IEX.tp2 does not write a
// CLASS.IDS line over an ID already listed.
void ClaimOtherModsIds()
{
    const auto makeResRef = reinterpret_cast<void (*)(void*, const char*)>(Sym("_ZN7CResRefC1EPKc"));
    const auto getResObject = reinterpret_cast<void* (*)(const void*, int, bool)>(Sym("_Z16dimmGetResObjectRK7CResRefib"));
    const auto demand = reinterpret_cast<void* (*)(void*)>(Sym("_ZN4CRes6DemandEv"));
    if (!makeResRef || !getResObject || !demand)
        return;
    alignas(8) char resRef[8];
    makeResRef(resRef, "CLASS");
    void* res = getResObject(resRef, 0x3F0, false);  // IDS
    if (!res)
        return;
    demand(res);
    const auto base = reinterpret_cast<Word>(res);
    const char* data = Read<const char*>(base + 0x40);  // CRes data / size (same offsets on both builds)
    const std::uint32_t size = Read<std::uint32_t>(base + 0x48);
    if (!data || size < 2 || (static_cast<unsigned char>(data[0]) == 0xFF && static_cast<unsigned char>(data[1]) == 0xFF))
        return;
    const int n = ClaimForeignIds(data, size, g_table, [](unsigned id, const char* symbol) {
        Log("Multiclass: class ID %u is %s in CLASS.IDS (another mod's class): no IEX class takes it", id, symbol);
    });
    if (n)
        Log("Multiclass: %d class IDs left to other mods", n);
}

void LoadTable()
{
    g_loaded = true;
    const auto load = reinterpret_cast<LoadFn>(Sym(kLoad));
    const Word pchNil = Sym(kPchNil);
    if (!load || !pchNil) {
        Log("Multiclass: C2DArray::Load or _afxPchNil missing, no IEX classes");
        return;
    }
    // An empty C2DArray as the engine's inline constructor makes it, filled by the engine's own loader. Kept for
    // the session (the engine never frees its rule tables either).
    auto* table = static_cast<std::uint8_t*>(std::calloc(1, kC2DArraySize));
    if (!table)
        return;
    const Word nil = Read<Word>(pchNil);
    std::memcpy(table + 0x28, &nil, sizeof(nil));
    char res[8] = {};
    std::memcpy(res, kTableRes, std::strlen(kTableRes));
    load(table, res);
    EngineCells cells(reinterpret_cast<Word>(table));
    if (cells.Rows() <= 0) {
        Log("Multiclass: no %s.2DA, no IEX classes", kTableRes);
        return;
    }
    const auto result = Load(cells, g_table, [](const char* row, const char* why) {
        Log("Multiclass: %s.2DA row %s refused: %s", kTableRes, row, why);
    });
    g_refused = result.refused;
    Log("Multiclass: %d IEX classes from %s.2DA (%d rows refused)", result.added, kTableRes, result.refused);
    ClaimOtherModsIds();
}

// --- core hooks (same C++ signatures on both ABIs: `this` first, BYTE arguments, scalar results) -----------

Word g_getSubClasses, g_isUsableSubClass, g_getClassString, g_getLevel, g_setLevel, g_getLevelField,
    g_getAverageLevel, g_getMaximumLevel, g_getXP, g_getWarriorLevel, g_getWizardLevel, g_getRogueLevel,
    g_getPriestLevel, g_getClassLevel, g_getPriestLevelCast, g_getWizardLevelCast;

template <typename F>
F Engine(Word fn)
{
    return reinterpret_cast<F>(fn);
}

std::uint16_t* LevelField(Word cds, const Row& r, std::uint8_t sub)
{
    return reinterpret_cast<std::uint16_t*>(cds + kStatsLevel1 + 2 * Slot(r, sub));
}

int HookGetSubClasses(const void* rules, std::uint8_t cls, std::uint8_t* out)
{
    if (const Row* r = Find(cls)) {
        for (int i = 0; i < r->count; ++i)
            out[i] = r->sub[i];
        return r->count;
    }
    return Engine<int (*)(const void*, std::uint8_t, std::uint8_t*)>(g_getSubClasses)(rules, cls, out);
}

// The engine's GetActiveInactiveClasses gives (class, class) for IDs it does not list, so an IEX class is never
// dual-classed and only the multi-class branch of IsUsableSubClass applies.
int HookIsUsableSubClass(const void* type, std::uint8_t cls, int unused)
{
    if (const Row* r = FindType(type)) {
        // IEX dual-class (free_dual.cpp): as the engine's dual branch: the active class, or
        // the old class once the active class's level is above it.
        // IEX dual-class (free_dual.cpp): as the engine's dual branch: a new class, or an old
        // class once the new class's level is above it (each old class on its own).
        Dual d;
        if (DualOf(type, d)) {
            if (!Has(*r, cls))
                return 0;
            return d.IsOld(cls) ? (d.Regained(cls) ? 1 : 0) : 1;
        }
        return Has(*r, cls) ? 1 : 0;
    }
    return Engine<int (*)(const void*, std::uint8_t, int)>(g_isUsableSubClass)(type, cls, unused);
}

std::uint8_t HookGetLevel(void* cds, std::uint8_t cls, std::uint8_t sub)
{
    if (const Row* r = Find(cls))
        return static_cast<std::uint8_t>(*LevelField(reinterpret_cast<Word>(cds), *r, sub));
    return Engine<std::uint8_t (*)(void*, std::uint8_t, std::uint8_t)>(g_getLevel)(cds, cls, sub);
}

void HookSetLevel(void* cds, std::uint8_t cls, std::uint8_t sub, std::uint8_t level)
{
    if (const Row* r = Find(cls)) {
        *LevelField(reinterpret_cast<Word>(cds), *r, sub) = level;
        return;
    }
    Engine<void (*)(void*, std::uint8_t, std::uint8_t, std::uint8_t)>(g_setLevel)(cds, cls, sub, level);
}

void HookGetLevelField(void* cds, std::uint8_t cls, std::uint8_t sub, std::uint16_t** out)
{
    if (const Row* r = Find(cls)) {
        *out = LevelField(reinterpret_cast<Word>(cds), *r, sub);
        return;
    }
    Engine<void (*)(void*, std::uint8_t, std::uint8_t, std::uint16_t**)>(g_getLevelField)(cds, cls, sub, out);
}

using LevelFn = std::uint8_t (*)(void*, std::uint8_t);

template <Word* Original, std::uint8_t (*Rule)(const Row&, const Levels&)>
std::uint8_t HookLevel(void* cds, std::uint8_t cls)
{
    if (const Row* r = Find(cls))
        return Rule(*r, LevelsOf(reinterpret_cast<Word>(cds)));
    return Engine<LevelFn>(*Original)(cds, cls);
}

std::uint32_t HookGetXP(void* cds, std::uint8_t cls, std::uint8_t sub, std::uint8_t active, std::uint8_t levelClass)
{
    if (const Row* r = Find(cls)) {
        // IEX dual-class (free_dual.cpp: active = new class, levelClass = old class, both parts of the class): as the
        // engine for its own dual-classes: the active class has all the XP, the old class the
        // XPLEVEL of its frozen level.
        // Extended (docs/FREE_DUAL_EXT.md): the new classes share the XP, each old class has the XPLEVEL of its level.
        if (active != cls && active != levelClass && Has(*r, active) && Has(*r, levelClass)) {
            const Word c = reinterpret_cast<Word>(cds);
            const Dual* d = LastDual(r, active, levelClass);
            const bool old = d ? d->IsOld(sub) : sub != active;  // no state: the shapes with one new class
            if (!old)
                return LevelsOf(c).xp / static_cast<std::uint32_t>(d && d->news > 1 ? d->news : 1);
            const int xp = LevelXP(sub, *LevelField(c, *r, sub));
            return xp > 0 ? static_cast<std::uint32_t>(xp) : 0;
        }
        return XP(*r, LevelsOf(reinterpret_cast<Word>(cds)));
    }
    return Engine<std::uint32_t (*)(void*, std::uint8_t, std::uint8_t, std::uint8_t, std::uint8_t)>(g_getXP)(
        cds, cls, sub, active, levelClass);
}

std::uint8_t HookGetClassLevel(void* cds, std::uint8_t cls, std::uint8_t category)
{
    if (const Row* r = Find(cls))
        return ClassLevel(*r, LevelsOf(reinterpret_cast<Word>(cds)), category);
    return Engine<std::uint8_t (*)(void*, std::uint8_t, std::uint8_t)>(g_getClassLevel)(cds, cls, category);
}

// Paladin / ranger casting (level - 8 / - 7, full level in IWD mode) stays the engine's: its single-class rule
// runs on a copy of the stats whose LEVEL is the paladin / ranger level.
std::uint8_t HookGetPriestLevelCast(void* cds, std::uint8_t cls)
{
    const auto engine = Engine<LevelFn>(g_getPriestLevelCast);
    const Row* r = Find(cls);
    if (!r)
        return engine(cds, cls);
    const Levels s = LevelsOf(reinterpret_cast<Word>(cds));
    std::uint8_t level;
    if (PriestLevelCast(*r, s, level))
        return level;
    const std::uint8_t half = HalfCaster(*r);
    if (!half || !g_statsSize)
        return 1;
    std::vector<std::uint8_t> copy(g_statsSize);
    std::memcpy(copy.data(), cds, g_statsSize);
    const std::uint16_t halfLevel = LevelOf(*r, s, half);
    std::memcpy(copy.data() + kStatsLevel1, &halfLevel, sizeof(halfLevel));
    return engine(copy.data(), half);
}

// CString CRuleTables::GetClassString(BYTE nClass, DWORD nKit) const returns through a hidden pointer, which
// comes before `this` on the Itanium ABI and after it on the Microsoft one. The engine answers first (a KITLIST kit
// whose CLASS column is the IEX class keeps its kit row name); an empty answer (unknown class) becomes the IEX
// class name, assigned with the engine's own CString::operator=(const char*). Every class-keyed 2DA lookup
// (HPCLASS, XPCAP, THIEFSKL, CLSRCREQ...) then finds the IEX class's own row or column.
using AssignFn = void* (*)(void* str, const char* text);
AssignFn g_assign = nullptr;

void NameIfEmpty(void* result, std::uint8_t cls)
{
    const Row* r = Find(cls);
    if (!r || !g_assign)
        return;
    const char* text = *static_cast<const char* const*>(result);
    if (!text || !*text)
        g_assign(result, r->name);
}

#if defined(_WIN32)
void* HookGetClassString(const void* rules, void* result, std::uint8_t cls, std::uint32_t kit)
{
    Engine<void* (*)(const void*, void*, std::uint8_t, std::uint32_t)>(g_getClassString)(rules, result, cls, kit);
    NameIfEmpty(result, cls);
    return result;
}
#else
void* HookGetClassString(void* result, const void* rules, std::uint8_t cls, std::uint32_t kit)
{
    Engine<void* (*)(void*, const void*, std::uint8_t, std::uint32_t)>(g_getClassString)(result, rules, cls, kit);
    NameIfEmpty(result, cls);
    return result;
}
#endif

template <typename F>
const void* Fn(F f)
{
    return reinterpret_cast<const void*>(f);
}

// --- install -----------------------------------------------------------------------------------------------

int g_sites = 0;
std::string g_why;
bool g_creation = true;  // IEX classes offered at character creation (Baldur.lua [IEX] Multiclass)

struct Site {
    Word address;
    std::size_t target;
    bool jump;
};

// Every direct call (and tail jump) of every target, checked before anything is written: all or nothing.
// Sites another module redirected first (MulticlassShareSite): absolute address -> the pointer its hook calls.
std::vector<std::pair<Word, Word*>>& SharedSites()
{
    static std::vector<std::pair<Word, Word*>> sites;
    return sites;
}

// The pointer still calls the engine, or (several sites sharing one pointer) already calls `hook`.
Word* SharedNext(Word site, Word engine, const void* hook = nullptr)
{
    for (const auto& s : SharedSites())
        if (s.first == site && s.second &&
            (*s.second == engine || (hook && *s.second == reinterpret_cast<Word>(hook))))
            return s.second;
    return nullptr;
}

// Everything Install writes, undone if a later write fails (so a failed install leaves the engine as it was).
struct Journal {
    struct Code {
        Word address;
        std::uint8_t bytes[8];
        std::size_t size;
    };
    struct Pointer {
        Word* at;
        Word value;
    };
    std::vector<Code> code;
    std::vector<Pointer> pointers;
    void Save(Word address, std::size_t size)
    {
        Code c{address, {}, size};
        std::memcpy(c.bytes, reinterpret_cast<const void*>(address), size);
        code.push_back(c);
    }
    void Set(Word* at, Word value)
    {
        pointers.push_back({at, *at});
        *at = value;
    }
    void Undo()
    {
        for (auto it = code.rbegin(); it != code.rend(); ++it)
            platform::PatchCode(reinterpret_cast<void*>(it->address), it->bytes, it->size);
        for (auto it = pointers.rbegin(); it != pointers.rend(); ++it)
            *it->at = it->value;
        code.clear();
        pointers.clear();
    }
};

bool Install(std::string& why)
{
    std::vector<HookTarget> targets;
    CoreTargets(targets);
    RulesTargets(targets);
    SpriteTargets(targets);
    KitTargets(targets);
    TableTargets(targets);
    CreationTargets(targets);
    FreeKitsTargets(targets);
    FreeDualTargets(targets);
    const Word base = EngineImageBase();
    // Single sites with their own hook (multiclass_sites.cpp), by address.
    std::vector<SiteKind> kinds;
    SiteKinds(kinds);
    CareerSiteKinds(kinds);
    struct Single {
        Word address;
        Word fn;
        const void* hook;
    };
    std::vector<Single> singles;
    for (const SiteKind& k : kinds) {
        const Word fn = Sym(k.symbol);
        for (int i = 0; i < 64; ++i) {
            std::uint64_t rva = 0;
            if (!engineTypes.Const(std::string("IEX.mc.") + k.kind + "." + std::to_string(i), rva))
                break;
            if (!fn) {
                why = std::string("symbol missing: ") + k.symbol;
                return false;
            }
            singles.push_back({base + static_cast<Word>(rva), fn, k.hook});
        }
    }
    std::vector<Word> fns(targets.size());
    std::vector<Site> sites;
    for (std::size_t t = 0; t < targets.size(); ++t) {
        const char* symbol = targets[t].symbol;
        fns[t] = Sym(symbol);
        if (!fns[t]) {
            why = std::string("symbol missing: ") + symbol;
            return false;
        }
        const auto calls = engineTypes.CallSitesOf(symbol);
        if (calls.empty()) {
            why = std::string("no call sites in the engine description for ") + symbol;
            return false;
        }
        for (std::uint32_t s : calls)
            sites.push_back({base + s, t, false});
        for (int i = 0; i < 16; ++i) {
            std::uint64_t rva = 0;
            if (!engineTypes.Const(std::string("IEX.mc.jmp.") + symbol + "." + std::to_string(i), rva))
                break;
            sites.push_back({base + static_cast<Word>(rva), t, true});
        }
    }
    for (const Site& s : sites) {
        const auto* code = reinterpret_cast<const std::uint8_t*>(s.address);
        std::int32_t rel;
        std::memcpy(&rel, code + 1, 4);
        if (!s.jump && SharedNext(s.address, fns[s.target]))
            continue;  // another IEX hook there, chained below
        if (code[0] != (s.jump ? 0xE9 : 0xE8) || s.address + 5 + rel != fns[s.target]) {
            why = "a call site is already patched or the build differs";
            Log("Multiclass: site 0x%llx of %s does not hold the engine's call",
                static_cast<unsigned long long>(s.address - base), targets[s.target].symbol);
            return false;
        }
    }
    for (const Single& one : singles) {
        const auto* code = reinterpret_cast<const std::uint8_t*>(one.address);
        std::int32_t rel;
        std::memcpy(&rel, code + 1, 4);
        if (SharedNext(one.address, one.fn))
            continue;
        if (code[0] != 0xE8 || one.address + 5 + rel != one.fn) {
            why = "a class test site is already patched or the build differs";
            Log("Multiclass: single site 0x%llx does not hold the engine's call",
                static_cast<unsigned long long>(one.address - base));
            return false;
        }
    }
    // Virtual functions without direct calls: their vtable slot (CGameEffect.vtable.* gives the layout).
    std::vector<VirtualTarget> virtuals;
    VirtualTargets(virtuals);
    std::vector<Word> slots;
    std::uint64_t header = 0, count = 0;
    if (!engineTypes.Const("CGameEffect.vtable.header", header) || !engineTypes.Const("CGameEffect.vtable.slots", count)) {
        why = "vtable layout missing";
        return false;
    }
    for (const VirtualTarget& v : virtuals) {
        const std::uint32_t table = engineTypes.Symbol(v.vtable);
        const Word fn = Sym(v.symbol);
        if (!table || !fn) {  // not described for this build (Windows .iexd): the engine's behaviour stays
            Log("Multiclass: %s not hooked (no vtable or symbol in the engine description)", v.symbol);
            slots.push_back(0);
            continue;
        }
        Word slot = 0;
        for (std::uint64_t i = 0; !slot && i < count; ++i) {
            const Word at = base + table + (header + i) * sizeof(Word);
            if (Read<Word>(at) == fn)
                slot = at;
        }
        if (!slot) {
            why = std::string("vtable slot not found: ") + v.symbol;
            return false;
        }
        slots.push_back(slot);
    }
    g_assign = reinterpret_cast<AssignFn>(Sym(kStringAssign));
    if (!g_assign) {
        why = "CString::operator=(const char*) missing";
        return false;
    }
    if (const TypeDesc* stats = engineTypes.Get("CDerivedStats"))
        g_statsSize = stats->size;
    for (std::size_t t = 0; t < targets.size(); ++t)
        *targets[t].original = fns[t];
    Journal journal;
    const auto fail = [&](const char* reason, Word at) {
        why = reason;
        Log("Multiclass: %s at 0x%llx; the %d sites already written are restored", reason,
            static_cast<unsigned long long>(at - base), g_sites);
        journal.Undo();
        g_sites = 0;
        return false;
    };
    for (std::size_t v = 0; v < virtuals.size(); ++v) {
        if (!slots[v])
            continue;
        *virtuals[v].original = Read<Word>(slots[v]);
        const Word hook = reinterpret_cast<Word>(virtuals[v].hook);
        journal.Save(slots[v], sizeof(hook));
        if (!platform::PatchCode(reinterpret_cast<void*>(slots[v]), &hook, sizeof(hook)))
            return fail("vtable write failed", slots[v]);
    }
    for (const Single& one : singles) {
        if (Word* next = SharedNext(one.address, one.fn, one.hook)) {
            journal.Set(next, reinterpret_cast<Word>(one.hook));
            ++g_sites;
            continue;
        }
        journal.Save(one.address, 5);
        if (!HookCallSite(one.address, one.fn, one.hook))
            return fail("code write failed", one.address);
        ++g_sites;
    }
    for (const Site& s : sites) {
        const HookTarget& info = targets[s.target];
        const Word fn = fns[s.target];
        if (std::any_of(singles.begin(), singles.end(), [&](const Single& one) { return one.address == s.address; }))
            continue;  // its own hook, written above
        if (Word* next = s.jump ? nullptr : SharedNext(s.address, fn, info.hook)) {
            journal.Set(next, reinterpret_cast<Word>(info.hook));
            ++g_sites;
            continue;
        }
        journal.Save(s.address, 5);
        const bool ok = s.jump ? HookJumpSite(s.address, fn, info.hook) : HookCallSite(s.address, fn, info.hook);
        if (!ok)
            return fail("code write failed", s.address);
        ++g_sites;
    }
    return true;
}

bool Wanted(const char*& reason)
{
    if (const char* env = std::getenv("IEX_MULTICLASS"); env && *env) {
        reason = " (IEX_MULTICLASS)";
        return std::strcmp(env, "0") != 0;
    }
    // Baldur.lua: the classes are no longer offered at creation, the rules stay in for the characters that have one
    // (the engine crashes on the level-up of a class it does not know).
    using GetIntFn = int (*)(const char*, const char*, int);
    const auto getInt = reinterpret_cast<GetIntFn>(Sym(kGetProfileInt));
    g_creation = getInt ? getInt("IEX", "Multiclass", 1) != 0 : true;
    return true;
}

void ReadOptions()
{
    using GetIntFn = int (*)(const char*, const char*, int);
    const auto getInt = reinterpret_cast<GetIntFn>(Sym(kGetProfileInt));
    if (!getInt)
        return;
    Opt().weapons = getInt("IEX", "Multiclass Weapon Proficiencies", 0) == 1 ? WeaponRule::Best : WeaponRule::Vanilla;
    Opt().items = getInt("IEX", "Multiclass Item Usability", 0) == 1 ? ItemRule::Additive : ItemRule::Restrictive;
    Opt().races = getInt("IEX", "Multiclass Races", 0) == 1 ? RaceRule::Free : RaceRule::Vanilla;
    Opt().freeKits = getInt("IEX", "Free Kits", 0) == 1;
    Opt().freeDual = getInt("IEX", "Free Dual Class", 0) == 1;
    Opt().noMinimums = getInt("IEX", "No Ability Minimums", 0) == 1;
    Opt().noAlignment = getInt("IEX", "No Alignment Limits", 0) == 1;
    Opt().noFall = getInt("IEX", "No Reputation Fall", 0) == 1;
    Opt().fighterWeapons = getInt("IEX", "Fighter Multiclass Weapons", 0) == 1;
    Opt().dualExt = getInt("IEX", "Extended Dual Class", 0) == 1;
}

void InstallNow()
{
    ReadOptions();
    const char* reason = "";
    if (!Wanted(reason)) {
        g_why = std::string("off") + reason;
        Log("Multiclass: off%s: classes 22+ keep the engine's behaviour", reason);
        hp::MarkInstalled(hp::kMulticlass, false, 0, g_why.c_str());
        return;
    }
    std::string why;
    g_installed = Install(why);
    g_why = why;
    if (g_installed) {
        Log("Multiclass: %d call sites redirected (classes listed in %s.2DA get IEX's answers)", g_sites, kTableRes);
        if (!g_creation)
            Log("Multiclass: IEX classes not offered at character creation (Baldur.lua IEX / Multiclass = 0); characters "
                "that have one keep working");
        InstallDialogFallback();
    }
    else
        Log("Multiclass: not installed: %s", why.c_str());
    hp::MarkInstalled(hp::kMulticlass, g_installed, g_sites, g_installed ? nullptr : g_why.c_str());
}

// IEX_Multiclass() -> {installed, sites, classes, refused, why}
int LuaMulticlass(lua_State* L)
{
    if (g_installed)
        Find(kFirstId);  // loads the table
    lua.createtable(L, 0, 5);
    lua.pushboolean(L, g_installed ? 1 : 0);
    lua.setfield(L, -2, "installed");
    lua.pushinteger(L, g_sites);
    lua.setfield(L, -2, "sites");
    lua.pushinteger(L, g_table.Size());
    lua.setfield(L, -2, "classes");
    lua.pushinteger(L, g_refused);
    lua.setfield(L, -2, "refused");
    if (!g_why.empty()) {
        lua.pushstring(L, g_why.c_str());
        lua.setfield(L, -2, "why");
    }
    return 1;
}

// IEX_Multiclass_SubClasses(id) -> {sub1, sub2[, sub3], name = <class name>} or nil
int LuaSubClasses(lua_State* L)
{
    int isnum = 0;
    const auto id = lua.tointegerx(L, 1, &isnum);
    const Row* r = isnum && id >= 0 && id < 256 && g_installed ? Find(static_cast<std::uint8_t>(id)) : nullptr;
    if (!r) {
        lua.pushnil(L);
        return 1;
    }
    lua.createtable(L, r->count, 1);
    for (int i = 0; i < r->count; ++i) {
        lua.pushinteger(L, r->sub[i]);
        lua.rawseti(L, -2, i + 1);
    }
    lua.pushstring(L, r->name);
    lua.setfield(L, -2, "name");
    return 1;
}

// IEX_Multiclass_Classes() -> { {name, id (in this game, nil = none), default (nil = none), sub = {...}}, ... }
// in table order.
int LuaClasses(lua_State* L)
{
    if (g_installed)
        Find(kFirstId);
    std::lock_guard<std::mutex> lock(g_tableMutex);
    lua.createtable(L, g_table.Size(), 0);
    for (int i = 0; i < g_table.Size(); ++i) {
        const Row* r = g_table.At(i);
        lua.createtable(L, 0, 4);
        lua.pushstring(L, r->name);
        lua.setfield(L, -2, "name");
        if (g_table.IdOf(i)) {
            lua.pushinteger(L, g_table.IdOf(i));
            lua.setfield(L, -2, "id");
        }
        if (r->defaultId) {
            lua.pushinteger(L, r->defaultId);
            lua.setfield(L, -2, "default");
        }
        lua.createtable(L, r->count, 0);
        for (int k = 0; k < r->count; ++k) {
            lua.pushinteger(L, r->sub[k]);
            lua.rawseti(L, -2, k + 1);
        }
        lua.setfield(L, -2, "sub");
        lua.rawseti(L, -2, i + 1);
    }
    return 1;
}

// IEX_Multiclass_SetMapping(id, name) -> true when the row `name` now has class ID `id` in this game (memory only:
// lua/IEX_Multiclass.lua also writes the GLOBAL variable that keeps it in the save).
int LuaSetMapping(lua_State* L)
{
    int isnum = 0;
    const auto id = lua.tointegerx(L, 1, &isnum);
    const char* name = lua.tolstring(L, 2, nullptr);
    bool ok = false;
    if (g_installed && isnum && name) {
        Find(kFirstId);
        std::lock_guard<std::mutex> lock(g_tableMutex);
        const int row = g_table.RowOf(name);
        ok = id > 0 && id < 256 && row >= 0 && g_table.Map(static_cast<unsigned>(id), row);
    }
    lua.pushboolean(L, ok ? 1 : 0);
    return 1;
}

// IEX_Multiclass_Creation() -> {sprite = object ID, race = RACE.IDS, class = CLASS.IDS} of the character on the
// creation / level-up screen, nil when there is none (lua/IEX_MulticlassUI.lua).
int LuaCreation(lua_State* L)
{
    const int id = EditedSpriteId();
    const Word sprite = EditedSprite();
    const TypeDesc* desc = engineTypes.Get("CGameSprite");
    std::uint32_t start = 0;
    if (id == -1 || !sprite || !desc || !desc->Find("m_startTypeAI", start)) {
        lua.pushnil(L);
        return 1;
    }
    lua.createtable(L, 0, 3);
    lua.pushinteger(L, id);
    lua.setfield(L, -2, "sprite");
    lua.pushinteger(L, Read<std::uint8_t>(sprite + start + kTypeRace));
    lua.setfield(L, -2, "race");
    lua.pushinteger(L, Read<std::uint8_t>(sprite + start + kTypeClass));
    lua.setfield(L, -2, "class");
    return 1;
}

// IEX_Multiclass_RaceAllowed(class, race) -> whether the IEX class (name or ID) allows the race (CLSRCREQ: its own row
// when a mod gave it one, else the rule of multiclass_tables.cpp), also for a class without an ID in this game.
int LuaRaceAllowed(lua_State* L)
{
    int isnum = 0;
    const Row* r = nullptr;
    if (g_installed) {
        const auto id = lua.tointegerx(L, 1, &isnum);
        r = isnum ? Find(static_cast<std::uint8_t>(id)) : FindName(lua.tolstring(L, 1, nullptr));
    }
    const auto race = lua.tointegerx(L, 2, &isnum);
    lua.pushboolean(L, r && isnum && RaceAllowed(*r, static_cast<std::uint8_t>(race)) ? 1 : 0);
    return 1;
}

// IEX_Multiclass_SetOption(name, value): 'weapons' (0 vanilla, 1 best of the parts), 'items' (0 restrictive,
// 1 additive), 'races' (0 vanilla extended, 1 free), 'kits' (free kits), 'dual' (free dual-class), 'minimums' (no
// ability minimums), 'alignment' (no alignment limits) or 'fall' (no reputation fall), 'fighter' (fighter multiclass weapons), 'dualext'
// (extended dual-class). Returns true
// when the option exists.
int LuaSetOption(lua_State* L)
{
    const char* name = lua.tolstring(L, 1, nullptr);
    const auto value = static_cast<int>(lua.tointegerx(L, 2, nullptr));
    bool ok = true;
    if (name && std::strcmp(name, "weapons") == 0)
        Opt().weapons = value == 1 ? WeaponRule::Best : WeaponRule::Vanilla;
    else if (name && std::strcmp(name, "items") == 0)
        Opt().items = value == 1 ? ItemRule::Additive : ItemRule::Restrictive;
    else if (name && std::strcmp(name, "races") == 0)
        Opt().races = value == 1 ? RaceRule::Free : RaceRule::Vanilla;
    else if (name && std::strcmp(name, "kits") == 0)
        Opt().freeKits = value == 1;
    else if (name && std::strcmp(name, "dual") == 0)
        Opt().freeDual = value == 1;
    else if (name && std::strcmp(name, "minimums") == 0)
        Opt().noMinimums = value == 1;
    else if (name && std::strcmp(name, "alignment") == 0)
        Opt().noAlignment = value == 1;
    else if (name && std::strcmp(name, "fall") == 0)
        Opt().noFall = value == 1;
    else if (name && std::strcmp(name, "fighter") == 0)
        Opt().fighterWeapons = value == 1;
    else if (name && std::strcmp(name, "dualext") == 0)
        Opt().dualExt = value == 1;
    else
        ok = false;
    lua.pushboolean(L, ok ? 1 : 0);
    return 1;
}

// IEX_Multiclass_GetOption(name) -> the option's value (same names and values as IEX_Multiclass_SetOption), nil when
// it does not exist.
int LuaGetOption(lua_State* L)
{
    const char* name = lua.tolstring(L, 1, nullptr);
    int v = -1;
    if (name && std::strcmp(name, "weapons") == 0)
        v = static_cast<int>(Opt().weapons);
    else if (name && std::strcmp(name, "items") == 0)
        v = static_cast<int>(Opt().items);
    else if (name && std::strcmp(name, "races") == 0)
        v = static_cast<int>(Opt().races);
    else if (name && std::strcmp(name, "kits") == 0)
        v = Opt().freeKits ? 1 : 0;
    else if (name && std::strcmp(name, "dual") == 0)
        v = Opt().freeDual ? 1 : 0;
    else if (name && std::strcmp(name, "minimums") == 0)
        v = Opt().noMinimums ? 1 : 0;
    else if (name && std::strcmp(name, "alignment") == 0)
        v = Opt().noAlignment ? 1 : 0;
    else if (name && std::strcmp(name, "fall") == 0)
        v = Opt().noFall ? 1 : 0;
    else if (name && std::strcmp(name, "fighter") == 0)
        v = Opt().fighterWeapons ? 1 : 0;
    else if (name && std::strcmp(name, "dualext") == 0)
        v = Opt().dualExt ? 1 : 0;
    if (v < 0)
        lua.pushnil(L);
    else
        lua.pushinteger(L, v);
    return 1;
}

// IEX_Multiclass_ResetMapping(): the game changed; the next class question reads the new game's variables.
int LuaResetMapping(lua_State*)
{
    g_mapStale.store(true, std::memory_order_release);
    return 0;
}

} // namespace

// --- shared with the other multiclass modules (multiclass_internal.h) ---------------------------------------

void AssignEngineString(void* cstring, const char* text)
{
    if (g_assign)
        g_assign(cstring, text);
}

int SubClassesOf(const void* rules, std::uint8_t cls, std::uint8_t* out)
{
    return HookGetSubClasses(rules, cls, out);
}

#if defined(_WIN32)
void* ClassStringAtSite(const void* rules, void* result, std::uint8_t cls, std::uint32_t kit)
{
    return HookGetClassString(rules, result, cls, kit);
}
#else
void* ClassStringAtSite(void* result, const void* rules, std::uint8_t cls, std::uint32_t kit)
{
    return HookGetClassString(result, rules, cls, kit);
}
#endif

Options& Opt()
{
    static Options options;
    return options;
}

Word Sym(const char* mangled)
{
    const std::uint32_t rva = engineTypes.Symbol(mangled);
    return rva ? EngineImageBase() + rva : 0;
}

const Row* Find(std::uint8_t cls)
{
    if (cls < kFirstId)
        return nullptr;
    if (!g_loaded || g_mapStale.load(std::memory_order_acquire)) {
        std::lock_guard<std::mutex> lock(g_tableMutex);
        if (!g_loaded)
            LoadTable();
        if (g_mapStale.load(std::memory_order_relaxed) && ReadGameMap())
            g_mapStale.store(false, std::memory_order_release);
    }
    return g_table.Find(cls);
}

const Row* FindName(const char* name)
{
    Find(kFirstId);  // loads the table
    if (!g_loaded || !name || !*name)
        return nullptr;
    return g_table.At(g_table.RowOf(name));
}

Levels LevelsOf(Word cds)
{
    Levels s;
    for (int i = 0; i < 3; ++i)
        s.level[i] = Read<std::uint16_t>(cds + kStatsLevel1 + 2 * i);
    s.xp = Read<std::uint32_t>(cds + kStatsXP);
    s.bonusMage = Read<std::int16_t>(cds + kStatsBonusMage);
    s.bonusCleric = Read<std::int16_t>(cds + kStatsBonusCleric);
    return s;
}

std::size_t StatsSize()
{
    return g_statsSize;
}

void CoreTargets(std::vector<HookTarget>& out)
{
    out.push_back({"_ZNK11CRuleTables13GetSubClassesEhPh", Fn(&HookGetSubClasses), &g_getSubClasses});
    out.push_back({"_ZNK13CAIObjectType16IsUsableSubClassEhi", Fn(&HookIsUsableSubClass), &g_isUsableSubClass});
    out.push_back({"_ZNK11CRuleTables14GetClassStringEhj", Fn(&HookGetClassString), &g_getClassString});
    out.push_back({"_ZN13CDerivedStats8GetLevelEhh", Fn(&HookGetLevel), &g_getLevel});
    out.push_back({"_ZN13CDerivedStats8SetLevelEhhh", Fn(&HookSetLevel), &g_setLevel});
    out.push_back({"_ZN13CDerivedStats13GetLevelFieldEhhRPt", Fn(&HookGetLevelField), &g_getLevelField});
    out.push_back({"_ZN13CDerivedStats15GetAverageLevelEh", Fn(&HookLevel<&g_getAverageLevel, AverageLevel>),
                   &g_getAverageLevel});
    out.push_back({"_ZN13CDerivedStats15GetMaximumLevelEh", Fn(&HookLevel<&g_getMaximumLevel, MaximumLevel>),
                   &g_getMaximumLevel});
    out.push_back({"_ZN13CDerivedStats5GetXPEhhhh", Fn(&HookGetXP), &g_getXP});
    out.push_back({"_ZN13CDerivedStats15GetWarriorLevelEh", Fn(&HookLevel<&g_getWarriorLevel, WarriorLevel>),
                   &g_getWarriorLevel});
    out.push_back({"_ZN13CDerivedStats14GetWizardLevelEh", Fn(&HookLevel<&g_getWizardLevel, WizardLevel>),
                   &g_getWizardLevel});
    out.push_back({"_ZN13CDerivedStats13GetRogueLevelEh", Fn(&HookLevel<&g_getRogueLevel, RogueLevel>),
                   &g_getRogueLevel});
    out.push_back({"_ZN13CDerivedStats14GetPriestLevelEh", Fn(&HookLevel<&g_getPriestLevel, PriestLevel>),
                   &g_getPriestLevel});
    out.push_back({"_ZN13CDerivedStats13GetClassLevelEhh", Fn(&HookGetClassLevel), &g_getClassLevel});
    out.push_back({"_ZN13CDerivedStats18GetPriestLevelCastEh", Fn(&HookGetPriestLevelCast), &g_getPriestLevelCast});
    out.push_back({"_ZN13CDerivedStats18GetWizardLevelCastEh",
                   Fn(&HookLevel<&g_getWizardLevelCast, WizardLevelCast>), &g_getWizardLevelCast});
}

} // namespace iex::multiclass

namespace iex {

// Installed once the engine's Lua state is ready (Baldur.lua readable), before any creature is loaded.
void OpenLuaMulticlass(lua_State* L)
{
    using namespace multiclass;
    static bool done = false;
    if (!done) {
        done = true;
        InstallNow();
    }
    FreeKitsSetLua(L);
    FreeDualSetLua(L);
    lua.getglobal(L, "IEX_Features");
    if (lua.type(L, -1) != LUA_TTABLE) {
        lua.settop(L, -2);
        lua.createtable(L, 0, 4);
        lua.pushvalue(L, -1);
        lua.setglobal(L, "IEX_Features");
    }
    lua.pushinteger(L, g_installed ? g_sites : 0);
    lua.setfield(L, -2, "multiclass");
    lua.pushboolean(L, g_installed && g_creation ? 1 : 0);
    lua.setfield(L, -2, "multiclassCreation");
    const bool careers = g_installed && CareerAvailable();
    lua.pushboolean(L, careers ? 1 : 0);
    lua.setfield(L, -2, "career");
    lua.settop(L, -2);
    // Career rules (career.cpp, lua/IEX_Career.lua): defined only when the engine sites are in.
    if (careers) {
        // 2: rules key aprLevel (the weapon attack level sites, IEX.mc.call.careerAPRLevel.<i>)
        lua.pushinteger(L, CareerAPRLevelAvailable() ? 2 : 1);
        lua.setglobal(L, "IEX_Career_API");
        lua.pushcclosure(L, LuaCareerRelevel, 0);
        lua.setglobal(L, "IEX_Career_Relevel");
    }
    lua.pushcclosure(L, LuaMulticlass, 0);
    lua.setglobal(L, "IEX_Multiclass");
    lua.pushcclosure(L, LuaSpriteExperience, 0);
    lua.setglobal(L, "IEX_Sprite_GetExperience");
    lua.pushcclosure(L, LuaSubClasses, 0);
    lua.setglobal(L, "IEX_Multiclass_SubClasses");
    lua.pushcclosure(L, LuaPartKits, 0);
    lua.setglobal(L, "IEX_Multiclass_PartKits");
    lua.pushcclosure(L, LuaClasses, 0);
    lua.setglobal(L, "IEX_Multiclass_Classes");
    lua.pushcclosure(L, LuaSetMapping, 0);
    lua.setglobal(L, "IEX_Multiclass_SetMapping");
    lua.pushcclosure(L, LuaResetMapping, 0);
    lua.setglobal(L, "IEX_Multiclass_ResetMapping");
    lua.pushcclosure(L, LuaSetOption, 0);
    lua.setglobal(L, "IEX_Multiclass_SetOption");
    lua.pushcclosure(L, LuaGetOption, 0);
    lua.setglobal(L, "IEX_Multiclass_GetOption");
    lua.pushcclosure(L, LuaCreation, 0);
    lua.setglobal(L, "IEX_Multiclass_Creation");
    lua.pushcclosure(L, LuaRaceAllowed, 0);
    lua.setglobal(L, "IEX_Multiclass_RaceAllowed");
}

bool MulticlassInstalled() { return multiclass::g_installed; }

bool MulticlassHidesInSight(int spriteId)
{
    return multiclass::g_installed && multiclass::OtherPartHasKit(multiclass::SpriteById(spriteId), 0x21);
}

void MulticlassShareSite(unsigned long long site, unsigned long long* next)
{
    multiclass::SharedSites().push_back({static_cast<multiclass::Word>(site), reinterpret_cast<multiclass::Word*>(next)});
}

} // namespace iex
