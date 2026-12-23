#pragma once

// Pure rules of the multiclass feature (multiclass.cpp, docs/MULTICLASS.md): the table of IEX multiclasses and the
// class-level arithmetic the engine hardcodes for its own 12 multiclasses, applied to any 2- or 3-class
// combination. No engine or OS code, so tools/multiclass/unit_test.cpp builds and runs it on its own.
//
// Source of the engine behaviour reproduced here: the BG2EE 2.7.3 binaries
// (LevelField, GetLevel .. GetWizardLevelCast) (GetSubClasses)
// (IsUsableSubClass). Classes 1-21 never reach this file: the engine keeps answering for them.

#include <cctype>
#include <cstddef>
#include <cstdint>
#include <cstdlib>
#include <cstring>

namespace iex::multiclass {

// CLASS.IDS base classes.
enum : std::uint8_t {
    kMage = 1, kFighter = 2, kCleric = 3, kThief = 4, kBard = 5, kPaladin = 6, kDruid = 11, kRanger = 12,
    kSorcerer = 19, kMonk = 20, kShaman = 21,
};

constexpr std::uint8_t kFirstId = 22;

inline bool IsBaseClass(std::uint8_t c)
{
    switch (c) {
    case kMage: case kFighter: case kCleric: case kThief: case kBard: case kPaladin:
    case kDruid: case kRanger: case kSorcerer: case kMonk: case kShaman:
        return true;
    }
    return false;
}

// IDs an IEX multiclass may take: 22..254 minus what BG(2)EE's CLASS.IDS already names (101-213 creatures and the
// class groups 202-209 that CAIObjectType::OfType expands, 210 = no action bar in CInfGame::SelectToolbar,
// 219-223 SoD creatures, 255 NO_CLASS; IESDP bgee/class.htm), plus the creature IDs that no creature, script,
// dialog or effect uses in BG2EE 2.7.3, EET and 58 modded installs (tools/multiclass/scan_class_ids.py,
// 2026-12-04): 113 DRIZZT, 114 ELMINSTER, 136 SKELETON_BANEGUARD, 142 VOLO, 150 OLIVE_SLIME, 176 DUERGAR,
// 211 CANDLEKEEP_WATCHER, 212 AMNISH_SOLDIER, 213 TOWN_GUARD. 124 IDs in all.
constexpr std::uint8_t kRecycledIds[] = {113, 114, 136, 142, 150, 176, 211, 212, 213};

inline bool IsFreeId(unsigned id)
{
    if (id < kFirstId || id > 254)
        return false;
    for (std::uint8_t r : kRecycledIds)
        if (id == r)
            return true;
    if (id >= 101 && id <= 213)
        return false;
    if (id >= 219 && id <= 223)
        return false;
    return true;
}

// One IEX multiclass: its sub-classes in level-slot order (sub[0] = LEVEL, sub[1] = LEVEL2, sub[2] = LEVEL3).
// defaultId: the class ID the row has in a game that did not move it (0 = none: the row gets an ID only when a game
// assigns one, see Table::Map).
struct Row {
    std::uint8_t count = 0;
    std::uint8_t defaultId = 0;
    std::uint8_t sub[3] = {};
    char name[48] = {};
};

inline int IndexOf(const Row& r, std::uint8_t c)
{
    for (int i = 0; i < r.count; ++i)
        if (r.sub[i] == c)
            return i;
    return -1;
}

inline bool Has(const Row& r, std::uint8_t c)
{
    return IndexOf(r, c) >= 0;
}

// First sub-class of the row found in `wanted` (in the order of `wanted`), or -1.
template <std::size_t N>
int FirstOf(const Row& r, const std::uint8_t (&wanted)[N])
{
    for (std::uint8_t c : wanted) {
        const int i = IndexOf(r, c);
        if (i >= 0)
            return i;
    }
    return -1;
}

constexpr std::uint8_t kWarriors[] = {kFighter, kPaladin, kRanger, kMonk};  // GetWarriorLevel counts monks
constexpr std::uint8_t kWizards[] = {kMage, kSorcerer};
constexpr std::uint8_t kRogues[] = {kThief, kBard, kMonk};                  // GetRogueLevel counts monks too
constexpr std::uint8_t kPriests[] = {kCleric, kDruid, kShaman};

// Level slot of `sub`. Callers that ask for a class the row lacks mostly mean its group (the engine asks
// GetLevel(class, FIGHTER) for the warrior side, GetLevel(CLERIC_RANGER, FIGHTER) gives the ranger slot,
// GetLevel(FIGHTER_DRUID, CLERIC) the druid slot): the same group's member, else LEVEL as the engine does.
inline int Slot(const Row& r, std::uint8_t sub)
{
    int i = IndexOf(r, sub);
    if (i >= 0)
        return i;
    switch (sub) {
    case kFighter: { constexpr std::uint8_t g[] = {kPaladin, kRanger}; i = FirstOf(r, g); break; }
    case kCleric: { constexpr std::uint8_t g[] = {kDruid, kShaman}; i = FirstOf(r, g); break; }
    case kDruid: { constexpr std::uint8_t g[] = {kShaman, kCleric}; i = FirstOf(r, g); break; }
    case kMage: { constexpr std::uint8_t g[] = {kSorcerer}; i = FirstOf(r, g); break; }
    case kThief: { constexpr std::uint8_t g[] = {kBard}; i = FirstOf(r, g); break; }
    default: break;
    }
    return i >= 0 ? i : 0;
}

// Why a row is refused (nullptr = valid).
// id 0 = a row without a default ID.
inline const char* Check(unsigned id, const Row& r)
{
    if (id != 0 && !IsFreeId(id))
        return "class ID not free (vanilla, creature or group ID)";
    if (r.count < 2 || r.count > 3)
        return "a multiclass needs 2 or 3 sub-classes";
    for (int i = 0; i < r.count; ++i) {
        if (!IsBaseClass(r.sub[i]))
            return "sub-class is not a base class";
        for (int j = 0; j < i; ++j)
            if (r.sub[i] == r.sub[j])
                return "sub-class listed twice";
    }
    // One wizard book and one priest book per creature (CGameSprite::UpdateLuaSpells): a spontaneous caster
    // cannot share its book with a class that memorizes.
    const bool arcane2 = (Has(r, kMage) ? 1 : 0) + (Has(r, kSorcerer) ? 1 : 0) + (Has(r, kBard) ? 1 : 0) > 1 &&
                         Has(r, kSorcerer);
    const bool divine2 = Has(r, kShaman) && (Has(r, kCleric) || Has(r, kDruid) || Has(r, kPaladin) || Has(r, kRanger));
    if (arcane2)
        return "sorcerer shares the wizard book with a memorizing class";
    if (divine2)
        return "shaman shares the priest book with a memorizing class";
    return nullptr;
}

inline bool SameSubs(const Row& a, const Row& b)
{
    if (a.count != b.count)
        return false;
    for (int i = 0; i < a.count; ++i)
        if (!Has(b, a.sub[i]))
            return false;
    return true;
}

inline bool SameName(const char* a, const char* b);

// The table: every row of IEXMULTI.2DA, and which class ID each row has in the current game. A row keeps its
// default ID unless the game moved it (Map): there are more rows (157) than free IDs (124), so a game gives a row
// without a default ID one of the free IDs, taken from a row this game does not use. Each ID names at most one
// row and each row has at most one ID.
class Table {
public:
    static constexpr int kMaxRows = 224;

    const Row* Find(unsigned id) const
    {
        const int i = id < 256 ? byId_[id] : -1;
        return i >= 0 ? &rows_[i] : nullptr;
    }
    const Row* At(int row) const { return row >= 0 && row < size_ ? &rows_[row] : nullptr; }
    int RowOf(const char* name) const
    {
        for (int i = 0; i < size_; ++i)
            if (SameName(rows_[i].name, name))
                return i;
        return -1;
    }
    // Current class ID of a row (0 = none in this game).
    std::uint8_t IdOf(int row) const { return row >= 0 && row < size_ ? idOf_[row] : 0; }
    // Why the row cannot be added (nullptr = it can).
    const char* Refuse(const Row& r) const
    {
        if (const char* why = Check(r.defaultId, r))
            return why;
        if (size_ >= kMaxRows)
            return "too many rows";
        if (r.defaultId && Find(r.defaultId))
            return "class ID listed twice";
        for (int i = 0; i < size_; ++i) {
            if (SameName(rows_[i].name, r.name))
                return "class name listed twice";
            if (SameSubs(rows_[i], r))
                return "same sub-classes as an earlier row";
        }
        return nullptr;
    }
    bool Add(const Row& r)
    {
        if (Refuse(r))
            return false;
        rows_[size_] = r;
        idOf_[size_] = r.defaultId;
        if (r.defaultId)
            byId_[r.defaultId] = static_cast<std::int16_t>(size_);
        ++size_;
        return true;
    }
    // Gives `row` the ID `id` in this game: the row that had `id` loses it, and `row` loses its previous ID.
    bool Map(unsigned id, int row)
    {
        if (!IsFreeId(id) || taken_[id] || row < 0 || row >= size_)
            return false;
        const int holder = byId_[id];
        if (holder == row)
            return true;
        if (holder >= 0)
            idOf_[holder] = 0;
        if (idOf_[row])
            byId_[idOf_[row]] = -1;
        byId_[id] = static_cast<std::int16_t>(row);
        idOf_[row] = static_cast<std::uint8_t>(id);
        return true;
    }
    // Back to the default IDs (a new game, or before reading a saved game's assignments).
    void ResetMap()
    {
        for (auto& b : byId_)
            b = -1;
        for (int i = 0; i < size_; ++i) {
            const std::uint8_t d = rows_[i].defaultId;
            idOf_[i] = d && !taken_[d] ? d : 0;
            if (idOf_[i])
                byId_[d] = static_cast<std::int16_t>(i);
        }
    }
    void Clear()
    {
        size_ = 0;
        for (auto& b : byId_)
            b = -1;
        for (auto& t : taken_)
            t = false;
    }
    // Another mod's class holds `id` (CLASS.IDS names it with a symbol that is no row of this table): no row keeps
    // it as its default and no game may give it to a row. The row that had it as its default then has no ID until
    // a game assigns one (as rows without a default ID). False when `id` is not one IEX could use anyway.
    bool Claim(unsigned id)
    {
        if (!IsFreeId(id))
            return false;
        taken_[id] = true;
        const int holder = byId_[id];
        if (holder >= 0)
            idOf_[holder] = 0;
        byId_[id] = -1;
        return true;
    }
    bool Taken(unsigned id) const { return id < 256 && taken_[id]; }
    int Size() const { return size_; }

    Table() { Clear(); }

private:
    Row rows_[kMaxRows];
    std::uint8_t idOf_[kMaxRows] = {};
    std::int16_t byId_[256];
    bool taken_[256] = {};
    int size_ = 0;
};

// The game's own CLASS.IDS names of the recycled creature IDs (kRecycledIds): not another mod's class.
inline bool IsRecycledVanillaName(unsigned id, const char* symbol)
{
    static const struct { unsigned id; const char* name; } kNames[] = {
        {113, "DRIZZT"}, {114, "ELMINSTER"}, {136, "SKELETON_BANEGUARD"}, {142, "VOLO"}, {150, "OLIVE_SLIME"},
        {176, "DUERGAR"}, {211, "CANDLEKEEP_WATCHER"}, {212, "AMNISH_SOLDIER"}, {213, "TOWN_GUARD"},
    };
    for (const auto& n : kNames)
        if (n.id == id && SameName(n.name, symbol))
            return true;
    return false;
}

// Walks the lines of an IDS file ("23 SYMBOL", decimal or 0x hex; header and malformed lines skipped) and claims
// (Table::Claim) every ID IEX could use whose symbol is no row of the table: the class of another mod. Lines naming
// an IEX row are IEX's own (IEX.tp2 writes them), whatever their ID. `onClaim(id, symbol)` per claimed ID.
template <typename OnClaim>
int ClaimForeignIds(const char* text, std::size_t len, Table& table, OnClaim&& onClaim)
{
    int claimed = 0;
    std::size_t i = 0;
    while (i < len) {
        std::size_t end = i;
        while (end < len && text[end] != '\n' && text[end] != '\r')
            ++end;
        char line[96] = {};
        const std::size_t n = end - i < sizeof(line) - 1 ? end - i : sizeof(line) - 1;
        std::memcpy(line, text + i, n);
        i = end + 1;
        char* p = line;
        while (*p == ' ' || *p == '\t')
            ++p;
        char* after = nullptr;
        const long id = std::strtol(p, &after, 0);
        if (after == p || (*after != ' ' && *after != '\t'))
            continue;
        p = after;
        while (*p == ' ' || *p == '\t')
            ++p;
        char* sym = p;
        while (*p && *p != ' ' && *p != '\t')
            ++p;
        *p = 0;
        if (!*sym || id < 0 || id > 255 || table.RowOf(sym) >= 0 || table.Taken(static_cast<unsigned>(id)) ||
            IsRecycledVanillaName(static_cast<unsigned>(id), sym))
            continue;
        if (table.Claim(static_cast<unsigned>(id))) {
            ++claimed;
            onClaim(static_cast<unsigned>(id), sym);
        }
    }
    return claimed;
}

// The level / XP stats of CDerivedStats the arithmetic reads (m_nLevel1..3 +0x46, XP m_nLevel +0x60, casting
// level bonuses +0xd4 / +0xd6; same offsets on both 2.7.3 builds).
struct Levels {
    std::uint16_t level[3] = {};
    std::uint32_t xp = 0;
    std::int16_t bonusMage = 0;
    std::int16_t bonusCleric = 0;
};

inline std::uint8_t LevelOf(const Row& r, const Levels& s, std::uint8_t sub)
{
    return static_cast<std::uint8_t>(s.level[Slot(r, sub)]);
}

// CDerivedStats::GetAverageLevel: sum of the class levels / class count, rounded up.
inline std::uint8_t AverageLevel(const Row& r, const Levels& s)
{
    int sum = 0;
    for (int i = 0; i < r.count; ++i)
        sum += s.level[i];
    return static_cast<std::uint8_t>(sum / r.count + (sum % r.count != 0 ? 1 : 0));
}

inline std::uint8_t MaximumLevel(const Row& r, const Levels& s)
{
    std::uint16_t m = 0;
    for (int i = 0; i < r.count; ++i)
        if (s.level[i] > m)
            m = s.level[i];
    return static_cast<std::uint8_t>(m);
}

// CDerivedStats::GetXP for a multiclass (never dual-classed: the engine's GetActiveInactiveClasses gives the class
// itself for IDs it does not list): the XP split evenly between the classes.
inline std::uint32_t XP(const Row& r, const Levels& s)
{
    return s.xp / r.count;
}

// Slot of the highest-level part among `group` (-1 = none). Two parts of one group (fighter / paladin, cleric /
// druid, mage / bard) answer with the higher one.
template <std::size_t N>
int BestOf(const Row& r, const Levels& s, const std::uint8_t (&group)[N])
{
    int best = -1;
    for (std::uint8_t c : group) {
        const int i = IndexOf(r, c);
        if (i >= 0 && (best < 0 || s.level[i] > s.level[best]))
            best = i;
    }
    return best;
}

template <std::size_t N>
std::uint8_t GroupLevel(const Row& r, const Levels& s, const std::uint8_t (&group)[N])
{
    const int i = BestOf(r, s, group);
    return i >= 0 ? static_cast<std::uint8_t>(s.level[i]) : 0;
}

inline std::uint8_t WarriorLevel(const Row& r, const Levels& s) { return GroupLevel(r, s, kWarriors); }
inline std::uint8_t WizardLevel(const Row& r, const Levels& s) { return GroupLevel(r, s, kWizards); }
inline std::uint8_t RogueLevel(const Row& r, const Levels& s) { return GroupLevel(r, s, kRogues); }
inline std::uint8_t PriestLevel(const Row& r, const Levels& s) { return GroupLevel(r, s, kPriests); }

// CDerivedStats::GetClassLevel: CLASSCAT 1 wizard, 3 priest, 4 rogue, anything else warrior.
inline std::uint8_t ClassLevel(const Row& r, const Levels& s, std::uint8_t category)
{
    if (category == 3)
        return PriestLevel(r, s);
    if (category == 4)
        return RogueLevel(r, s);
    if (category == 1)
        return WizardLevel(r, s);
    return WarriorLevel(r, s);
}

// CDerivedStats::GetWizardLevelCast: mage / sorcerer level + CASTINGLEVELBONUSMAGE (8-bit sum, as the engine);
// a bard part casts at the bard level (single bards: level 1 + bonus); no wizard spells: 1.
inline std::uint8_t WizardLevelCast(const Row& r, const Levels& s)
{
    constexpr std::uint8_t casters[] = {kMage, kSorcerer, kBard};
    const int i = BestOf(r, s, casters);  // mage / bard share the book: the higher level casts
    if (i < 0)
        return 1;
    return static_cast<std::uint8_t>(s.level[i] + s.bonusMage);
}

// CDerivedStats::GetPriestLevelCast for a full priest part (cleric, druid, shaman): its level +
// CASTINGLEVELBONUSCLERIC. Returns false when the row has none: paladin / ranger parts then use the engine's own
// single-class rule (level - 8 / - 7, IWD mode) and rows without priest spells give 1.
inline bool PriestLevelCast(const Row& r, const Levels& s, std::uint8_t& out)
{
    const int i = BestOf(r, s, kPriests);  // cleric / druid share the book: the higher level casts
    if (i < 0)
        return false;
    out = static_cast<std::uint8_t>(s.level[i] + s.bonusCleric);
    return true;
}

// The paladin or ranger part a priest cast level falls back to (0 = none).
inline std::uint8_t HalfCaster(const Row& r)
{
    if (Has(r, kPaladin))
        return kPaladin;
    if (Has(r, kRanger))
        return kRanger;
    return 0;
}

// --- IEXMULTI.2DA ------------------------------------------------------------------------------------------
// Columns (by name, any order): CLASS (the default ID, * = none: the game assigns one), SUB1, SUB2, SUB3 (base class IDs; 0 or * = none). Row label =
// the class name (CLASS.IDS name, and the row / column the class tables use for it, as GetClassString returns it).

struct Cells {
    // cell(column, row) as text ("" when missing); the 2DA's column and row names.
    virtual const char* Cell(int column, int row) const = 0;
    virtual const char* ColumnName(int column) const = 0;
    virtual const char* RowName(int row) const = 0;
    virtual int Columns() const = 0;
    virtual int Rows() const = 0;
    virtual ~Cells() = default;
};

inline bool SameName(const char* a, const char* b)
{
    for (; *a && *b; ++a, ++b) {
        char x = *a, y = *b;
        if (x >= 'a' && x <= 'z') x = static_cast<char>(x - 32);
        if (y >= 'a' && y <= 'z') y = static_cast<char>(y - 32);
        if (x != y)
            return false;
    }
    return *a == *b;
}

inline long ToNumber(const char* t, bool& ok)
{
    ok = false;
    if (!t)
        return 0;
    while (*t == ' ' || *t == '\t')
        ++t;
    long v = 0;
    bool any = false;
    for (; *t >= '0' && *t <= '9'; ++t) {
        v = v * 10 + (*t - '0');
        any = true;
        if (v > 100000)
            return 0;
    }
    ok = any;
    return v;
}

struct LoadResult {
    int added = 0;
    int refused = 0;
};

// Fills `table` from the 2DA; `onRefused(rowName, why)` is called for each refused row.
template <typename OnRefused>
LoadResult Load(const Cells& t, Table& table, OnRefused&& onRefused)
{
    LoadResult res;
    int colClass = -1, colSub[3] = {-1, -1, -1};
    for (int c = 0; c < t.Columns(); ++c) {
        const char* n = t.ColumnName(c);
        if (!n)
            continue;
        if (SameName(n, "CLASS"))
            colClass = c;
        else if (SameName(n, "SUB1"))
            colSub[0] = c;
        else if (SameName(n, "SUB2"))
            colSub[1] = c;
        else if (SameName(n, "SUB3"))
            colSub[2] = c;
    }
    if (colClass < 0 || colSub[0] < 0 || colSub[1] < 0)
        return res;
    for (int row = 0; row < t.Rows(); ++row) {
        const char* label = t.RowName(row);
        bool ok;
        const char* idText = t.Cell(colClass, row);
        while (idText && (*idText == ' ' || *idText == '\t'))
            ++idText;
        const bool noId = idText && idText[0] == '*';
        const long id = noId ? 0 : ToNumber(idText, ok);
        if (noId)
            ok = true;
        Row r;
        if (label)
            std::strncpy(r.name, label, sizeof(r.name) - 1);
        bool bad = !ok || !label || !*label || (!noId && id == 0) || id > 255;
        r.defaultId = bad ? 0 : static_cast<std::uint8_t>(id);
        for (int k = 0; k < 3 && !bad; ++k) {
            if (colSub[k] < 0)
                break;
            bool okSub;
            const long sub = ToNumber(t.Cell(colSub[k], row), okSub);
            if (!okSub || sub == 0)
                continue;
            if (sub > 255) {
                bad = true;
                break;
            }
            if (r.count < 3)
                r.sub[r.count++] = static_cast<std::uint8_t>(sub);
        }
        const char* why = bad ? "unreadable row" : table.Refuse(r);
        if (why || !table.Add(r)) {
            ++res.refused;
            onRefused(label ? label : "?", why ? why : "refused");
            continue;
        }
        ++res.added;
    }
    return res;
}

// --- rules ------------------------------------------------------------------------------------------------
// Pure parts of multiclass_rules.cpp (CRuleTables). Engine source:.

// GetHPCONBonus: the WARRIOR column of HPCONBON.2DA for fighter, paladin, ranger and
// every engine multiclass with a fighter or ranger part; OTHER for the rest (monk included). By sub-class: any
// fighter, paladin or ranger part.
inline bool UsesWarriorConColumn(const Row& r)
{
    return Has(r, kFighter) || Has(r, kPaladin) || Has(r, kRanger);
}

// Hit-dice level cap of GetHPCONBonusTotal: 10 for MAGE, THIEF, BARD, SORCERER and
// MAGE_THIEF, 9 for everything else (F/M/T, F/T, C/T, C/M included). The engine gives 10 only to the classes whose
// every part is in the 10 list of t1::SetHitDiceLevelCap (mage, thief, bard, sorcerer);
// the same rule reproduces its 12 multiclasses and covers any mix.
inline int HitDiceCap(const Row& r)
{
    for (int i = 0; i < r.count; ++i) {
        const std::uint8_t c = r.sub[i];
        if (c != kMage && c != kThief && c != kBard && c != kSorcerer)
            return 9;
    }
    return 10;
}

// The part that stands for the whole class where the engine picks one: the level that drives proficiency slots
// (GetProficiencySlots) and the animation family (GetAnimationType).
// The engine's 12 multiclasses follow one priority, warrior > priest > rogue > wizard:
// every class with a fighter part and CLERIC_RANGER use the warrior (GetLevel(C/R, FIGHTER) = the ranger level;
// animation 0x100), MAGE_THIEF the thief (0x300), CLERIC_MAGE and CLERIC_THIEF the cleric (0x000). Within a group
// the first part in level-slot order wins. Monk counts as a warrior (as GetWarriorLevel), so a monk part keeps its
// own animation family (0x500) unless a fighter / paladin / ranger part comes first.
inline std::uint8_t LeadingSub(const Row& r)
{
    static constexpr std::uint8_t kGroups[4][4] = {
        {kFighter, kPaladin, kRanger, kMonk},
        {kCleric, kDruid, kShaman, 0},
        {kThief, kBard, 0, 0},
        {kMage, kSorcerer, 0, 0},
    };
    for (const auto& group : kGroups)
        for (int i = 0; i < r.count; ++i)
            for (std::uint8_t c : group)
                if (c && r.sub[i] == c)
                    return c;
    return r.sub[0];
}

// One part of GetNumLevelUpAbilities: its LUNUMAB.2DA row (FIRST_LEVEL, RATE,
// CHANGE_LEVEL, NEW_RATE) and its old / new level.
struct LevelUpPart {
    std::uint32_t firstLevel = 0;
    float rate = 0;
    std::uint32_t changeLevel = 0;
    float newRate = 0;
    std::uint32_t oldLevel = 0;
    std::uint32_t newLevel = 0;
};

constexpr int kMaxLevelUpAbilities = 24;  // t1::MAX_LEVELUP_ABILITIES

// The engine's sum over the parts (same DWORD / float arithmetic), at most 24.
inline int LevelUpAbilities(const LevelUpPart* parts, int count)
{
    int n = 0;
    for (int i = 0; i < count; ++i) {
        const LevelUpPart& p = parts[i];
        if (p.newLevel >= p.firstLevel) {
            if (p.oldLevel >= p.firstLevel)
                n += static_cast<int>(static_cast<float>(p.newLevel - p.oldLevel) * p.rate);
            else
                n += static_cast<int>(static_cast<float>(p.newLevel + 1 - p.firstLevel) * p.rate);
        }
        if (p.newLevel >= p.changeLevel) {
            const float extra = p.newRate - p.rate;
            if (p.oldLevel >= p.changeLevel)
                n += static_cast<int>(static_cast<float>(p.newLevel - p.oldLevel) * extra);
            else
                n += static_cast<int>(static_cast<float>(p.newLevel + 1 - p.changeLevel) * extra);
        }
    }
    return n < kMaxLevelUpAbilities ? n : kMaxLevelUpAbilities;
}

// LUNUMAB.2DA has MULTI2 / MULTI3 rows for the engine's multiclass parts only (MULTI2FIGHTER ... MULTI3CLERIC). Each
// of these ten rows is the first level whose XPLEVEL.2DA XP reaches 1/n of the XP at the class's single-class
// FIRST_LEVEL (FIGHTER 20 = 3,000,000 XP: MULTI2FIGHTER 14 = the first fighter level at 1,500,000, MULTI3FIGHTER 12
// at 1,000,000; THIEF 24 = 3,080,000: MULTI3THIEF 15 = the first at 1,026,667). A part with no row of its own
// (paladin, bard, sorcerer, monk, shaman; ranger and druid in three parts) gets its FIRST_LEVEL by the same rule.
// xp[i] = XP of level i + 1 (levels entries); 0 when the single FIRST_LEVEL is outside the table or no level reaches it.
inline std::uint32_t DerivedFirstLevel(const std::int64_t* xp, int levels, int singleFirst, int parts)
{
    if (singleFirst < 1 || singleFirst > levels || parts < 1)
        return 0;
    const std::int64_t target = xp[singleFirst - 1];
    for (int i = 0; i < levels; ++i)
        if (xp[i] * parts >= target)
            return static_cast<std::uint32_t>(i + 1);
    return 0;
}

// GetNumLevelUpAbilities flags (t1::LEVELUP_*): always 0x01; 0x20 when a mage part
// goes above 17, 0x10 when a cleric or druid part goes above 13: the levels where the part first casts its top spell
// level (9th, MXSPLWIZ; 7th, MXSPLPRS / MXSPLDRU). The engine compares the part's class name with MAGE / CLERIC /
// DRUID because its tables have no sorcerer or shaman part; an IEX class's merged list gates the sorcerer's and the
// shaman's spell abilities the same way (MultiAbilityMinLevel), so their flags are set at the same levels, where they
// also cast their top spell level (MXSPLSRC 9th at 18, MXSPLSHM 7th at 14). Every engine multiclass but FIGHTER_THIEF
// checks; FIGHTER_THIEF has no such part, so checking always gives the same flags.
inline std::uint8_t LevelUpFlags(const Row& r, const std::uint32_t* newLevel)
{
    std::uint8_t flags = 0x01;
    for (int i = 0; i < r.count; ++i) {
        for (const std::uint8_t c : kWizards)
            if (r.sub[i] == c && newLevel[i] > 17)
                flags |= 0x20;
        for (const std::uint8_t c : kPriests)
            if (r.sub[i] == c && newLevel[i] > 13)
                flags |= 0x10;
    }
    return flags;
}

// The engine's multiclass level-up ability tables (LUFM0, LUFC0, LUMT0, LUCM0, LUCT0, LUFD0, LUCR0, LUFMT, LUFMC) are
// the rows of their parts' tables (LUFI0, LUMA0, LUCL0, LUTH0, LUDR0, LURA0) with one change: the wizard spell
// abilities of a mage part (ABILITY ..._SPWI...) have MIN_LEV 32 and the priest spell abilities of a cleric or druid
// part (..._SPPR...) MIN_LEV 16, so CScreenCreateChar::CheckAbilityEnabled (flags >= MIN_LEV) offers them only with
// LEVELUP_MAGE_HIGH (0x20) / LEVELUP_PRIEST_HIGH (0x10). The MIN_LEV of a row of part `sub` in an IEX class's list.
inline int MultiAbilityMinLevel(std::uint8_t sub, const char* ability, int minLevel)
{
    if (!ability)
        return minLevel;
    const char* underscore = std::strchr(ability, '_');
    const char* res = underscore ? underscore + 1 : ability;
    auto starts = [res](const char* prefix) {
        for (int i = 0; prefix[i]; ++i)
            if (std::toupper(static_cast<unsigned char>(res[i])) != prefix[i])
                return false;
        return true;
    };
    int gate = 0;
    for (const std::uint8_t c : kWizards)
        if (sub == c && starts("SPWI"))
            gate = 32;
    for (const std::uint8_t c : kPriests)
        if (sub == c && starts("SPPR"))
            gate = 16;
    return minLevel > gate ? minLevel : gate;
}

// Two level-up ability rows are the same ability when their ABILITY text is (case ignored, as resrefs are): the
// merged list keeps the first (fighter, paladin, ranger and monk share GA_SPCL900...; cleric, druid and shaman
// GA_SPPR721...).
inline bool SameAbility(const char* a, const char* b)
{
    if (!a || !b)
        return false;
    for (; *a && *b; ++a, ++b)
        if (std::toupper(static_cast<unsigned char>(*a)) != std::toupper(static_cast<unsigned char>(*b)))
            return false;
    return *a == *b;
}

// GetHitPoints, multiclass branch. `roll(sub, toFirstLevel, divisor)` rolls one part
// with the engine's RollHitPoints (from cdsOld to the level-1 stats or to cdsNew); `markOldFirstLevel()` sets
// cdsOld's levels to 1 (the engine writes the caller's cdsOld). newCharacter = cdsOld levels all 0.
template <typename Roll, typename MarkOld>
int MultiHitPoints(const Row& r, bool newCharacter, std::uint16_t newLevel1, Roll&& roll, MarkOld&& markOldFirstLevel)
{
    int hp = 0;
    int divisor = r.count;
    bool average = false;
    if (newCharacter) {
        if (newLevel1 == 1) {
            divisor = 1;
            average = true;
        } else {
            for (int i = 0; i < r.count; ++i)
                hp += roll(r.sub[i], true, 1);
            markOldFirstLevel();
            hp /= r.count;
        }
    }
    for (int i = 0; i < r.count; ++i)
        hp += roll(r.sub[i], false, divisor);
    if (average)
        hp /= r.count;
    return hp;
}

// GetHPCONBonusTotal, multiclass branch: levels summed, capped at cap * classes,
// times the bonus, divided by the class count.
inline int ConBonusTotal(const Row& r, const Levels& s, int bonus)
{
    int levels = 0;
    for (int i = 0; i < r.count; ++i)
        levels += s.level[i];
    const int cap = HitDiceCap(r) * r.count;
    return (levels < cap ? levels : cap) * bonus / r.count;
}

// --- sprite -----------------------------------------------------------------------------------------------
// Pure parts of multiclass_sprite.cpp (creatures, items, scripts).

// CLASS.IDS class groups that CAIObjectType::OfType expands.
enum : std::uint8_t {
    kMageAll = 202, kFighterAll = 203, kClericAll = 204, kThiefAll = 205, kBardAll = 206, kPaladinAll = 207,
    kDruidAll = 208, kRangerAll = 209,
};

// The class test of CAIObjectType::OfType for a creature of an IEX class and a
// specifier class that is neither 0 nor the creature's own ID: a group XXX_ALL matches when the creature has that
// sub-class. As the engine's lists for its own classes: MAGE_ALL also takes sorcerers, FIGHTER_ALL monks (not
// paladins or rangers), DRUID_ALL shamans. A single class (MAGE also matching SORCERER...) or another multiclass
// never matches a multiclass, as in the engine.
inline bool MatchesClassGroup(const Row& r, std::uint8_t specifier)
{
    switch (specifier) {
    case kMageAll: return Has(r, kMage) || Has(r, kSorcerer);
    case kFighterAll: return Has(r, kFighter) || Has(r, kMonk);
    case kClericAll: return Has(r, kCleric);
    case kThiefAll: return Has(r, kThief);
    case kBardAll: return Has(r, kBard);
    case kPaladinAll: return Has(r, kPaladin);
    case kDruidAll: return Has(r, kDruid) || Has(r, kShaman);
    case kRangerAll: return Has(r, kRanger);
    default: return false;
    }
}

// Dialogue fallback (docs/MULTICLASS.md, "Class tests in dialogues"). Used only while the engine shows a dialogue
// state none of whose replies holds: then a single class or one of the engine's multiclasses (CLASS.IDS 1 to 21)
// matches an IEX class that has every one of its classes as a part, with the engine's own stand-ins (OfType lets
// MAGE take a sorcerer, FIGHTER a monk, DRUID a shaman): FIGHTER_MAGE matches a Fighter/Sorcerer. So a state such as GAELAN.DLG 70, which lists FIGHTER,
// FIGHTER_MAGE... and no fallback, holds its FIGHTER and MAGE replies for a Fighter/Sorcerer; the engine keeps the last
// text-less reply that holds (Display's Continue button), the MAGE one.
inline bool MatchesClassByParts(const Row& r, std::uint8_t specifier)
{
    std::uint8_t need[3] = {};
    int n = 0;
    auto set = [&](std::uint8_t a, std::uint8_t b = 0, std::uint8_t c = 0) {
        need[0] = a, need[1] = b, need[2] = c;
        n = c ? 3 : b ? 2 : 1;
    };
    switch (specifier) {
    case kMage: case kFighter: case kCleric: case kThief: case kBard: case kPaladin:
    case kDruid: case kRanger: case kSorcerer: case kMonk: case kShaman: set(specifier); break;
    case 7: set(kFighter, kMage); break;              // FIGHTER_MAGE
    case 8: set(kFighter, kCleric); break;            // FIGHTER_CLERIC
    case 9: set(kFighter, kThief); break;             // FIGHTER_THIEF
    case 10: set(kFighter, kMage, kThief); break;     // FIGHTER_MAGE_THIEF
    case 13: set(kMage, kThief); break;               // MAGE_THIEF
    case 14: set(kCleric, kMage); break;              // CLERIC_MAGE
    case 15: set(kCleric, kThief); break;             // CLERIC_THIEF
    case 16: set(kFighter, kDruid); break;            // FIGHTER_DRUID
    case 17: set(kFighter, kMage, kCleric); break;    // FIGHTER_MAGE_CLERIC
    case 18: set(kCleric, kRanger); break;            // CLERIC_RANGER
    default: return false;
    }
    for (int i = 0; i < n; ++i) {
        const std::uint8_t p = need[i];
        const bool covered = Has(r, p) || (p == kMage && Has(r, kSorcerer)) || (p == kFighter && Has(r, kMonk)) ||
                              (p == kDruid && Has(r, kShaman));
        if (!covered)
            return false;
    }
    return true;
}

// CGameSprite::GetSecretDoorDetection classifies classes 0..21 with two
// 32-bit masks (warrior / priest 0x2759cc tested first, rogue 0x10a630) and gives every ID > 21 the wizard row.
// The masks put every engine class with a thief, bard or monk part in the rogue row (F/T, F/M/T, M/T, C/T), then
// any class with a fighter, cleric, paladin, druid, ranger or shaman part in the warrior / priest row; mage and
// sorcerer are left in the wizard row. The same rule by sub-class:
enum class DoorRow : std::uint8_t { Wizard, WarriorPriest, Rogue };

inline DoorRow SecretDoorRow(const Row& r)
{
    if (Has(r, kThief) || Has(r, kBard) || Has(r, kMonk))
        return DoorRow::Rogue;
    constexpr std::uint8_t kWarriorPriest[] = {kFighter, kCleric, kPaladin, kDruid, kRanger, kShaman};
    return FirstOf(r, kWarriorPriest) >= 0 ? DoorRow::WarriorPriest : DoorRow::Wizard;
}

// The engine's answer for an ID > 21 (wizard row: elf 25, dwarf 15, halfling 10, other 5; detect traps 100)
// moved to the row's column for the same race.
inline int SecretDoorChance(DoorRow row, int wizardChance)
{
    int column;
    switch (wizardChance) {
    case 25: column = 0; break;
    case 15: column = 1; break;
    case 10: column = 2; break;
    case 5: column = 3; break;
    default: return wizardChance;  // 100 (detect traps)
    }
    static constexpr int kWarriorPriest[] = {30, 20, 15, 10};
    static constexpr int kRogue[] = {35, 25, 20, 15};
    if (row == DoorRow::WarriorPriest)
        return kWarriorPriest[column];
    if (row == DoorRow::Rogue)
        return kRogue[column];
    return wizardChance;
}

// CGameSprite::GetExperience: of the classes in order, `highest` = the first
// with the highest level (strictly greater than 0 and than the earlier ones), `nearest` = the last whose XP still
// missing (DWORD, as float) is <= the least so far (starting from class 0).
struct ExperiencePick {
    int nearest = 0;
    int highest = 0;
};

inline ExperiencePick PickExperience(int count, const std::uint8_t* level, const std::uint32_t* remaining)
{
    ExperiencePick p;
    int highestLevel = 0;
    float least = static_cast<float>(remaining[0]);
    for (int i = 0; i < count; ++i) {
        if (level[i] > highestLevel) {
            highestLevel = level[i];
            p.highest = i;
        }
        if (static_cast<float>(remaining[i]) <= least) {
            p.nearest = i;
            least = static_cast<float>(remaining[i]);
        }
    }
    return p;
}

// --- weapon proficiencies ------------------------------------------------------------------------------------

// The engine's multiclasses with a WEAPPROF.2DA column (CLASS.IDS 7-10, 13-18).
constexpr int kVanillaMultis = 10;
constexpr std::uint8_t kVanillaMultiIds[kVanillaMultis] = {7, 8, 9, 10, 13, 14, 15, 16, 17, 18};

// Maximum stars of an IEX class in one weapon: `parts` = each part's value (its own WEAPPROF column with its kit),
// `vanilla` = the row's value in the engine's 10 multiclass columns. Best (option): the best part. Vanilla
// (default), as the engine's own multiclass columns of BG2EE 2.7.3 WEAPPROF.2DA are built: a priest part (cleric,
// druid, shaman) that may not use the weapon at all makes it 0 for the whole class (FIGHTER_CLERIC large sword 0,
// CLERIC_MAGE small sword 0, FIGHTER_DRUID long sword 0), a mage, thief or other part does not (FIGHTER_MAGE and
// FIGHTER_THIEF large sword 2); otherwise the best part, at most the highest value of the row among the engine's
// multiclass columns (2 for weapons, 3 for two-weapon style: the engine caps its multiclasses at specialisation).
inline int WeaponProficiency(const Row& r, const int* parts, const int* vanilla, bool best)
{
    int value = 0;
    for (int i = 0; i < r.count; ++i)
        value = parts[i] > value ? parts[i] : value;
    if (best)
        return value;
    for (int i = 0; i < r.count; ++i)
        if (parts[i] == 0 && (r.sub[i] == kCleric || r.sub[i] == kDruid || r.sub[i] == kShaman))
            return 0;
    int cap = 0;
    for (int i = 0; i < kVanillaMultis; ++i)
        cap = vanilla[i] > cap ? vanilla[i] : cap;
    return value < cap ? value : cap;
}

// --- class rows of the class tables (virtual rows, multiclass_tables.cpp) ------------------------------------

// How the cell of an IEX class is built from its parts' cells when a class table has no row (or column) for it.
// Each rule was chosen so that it gives back the engine's own multiclass rows of BG2EE 2.7.3 from their parts' rows
// (data read from the game, 2026-12-04; docs/MULTICLASS_SITES.md, "Rows looked up by class name").
enum class CellRule : std::uint8_t {
    None,     // keep the table default
    Max,      // the highest number (THIEFSKL, THIEFSCL, TRAPLIMT, CLASISKL, ABCLASRQ, PROFSMAX)
    Min,      // the lowest number (NUMWSLOT, ALIGNMNT, FALLEN, CLASTHAC)
    Sum,      // the sum (ABCLSMOD)
    First,    // the first part that has a cell other than "*" (LUABBR, CLASCOLR)
    Richest,  // the whole row of the part with the most starting gold (STRTGOLD)
    Races,    // CLSRCREQ: every part and every engine multiclass made of its parts allow the race; humans only for a
              // class no other race may take
};

inline bool ParseInt(const char* s, long& out)
{
    if (!s)
        return false;
    while (*s == ' ' || *s == '\t')
        ++s;
    const char* p = s;
    if (*p == '-' || *p == '+')
        ++p;
    if (*p < '0' || *p > '9')
        return false;
    long v = 0;
    for (; *p >= '0' && *p <= '9'; ++p)
        v = v * 10 + (*p - '0');
    out = *s == '-' ? -v : v;
    return true;
}

// Numeric and First rules. `cells[i]` = part i's cell, nullptr when the part has none (it reads the default).
// Writes the result into `out` and returns true, or returns false to keep the table default (no part has a cell).
// A part without a cell counts with the table default `def` (THIEFSKL: a fighter part has 0 points).
inline bool CombineCells(CellRule rule, const char* const* cells, int count, const char* def, char* out,
                         std::size_t size)
{
    bool any = false;
    for (int i = 0; i < count; ++i)
        any = any || cells[i];
    if (!any || rule == CellRule::None || size == 0)
        return false;
    if (rule == CellRule::First) {
        for (int i = 0; i < count; ++i)
            if (cells[i] && std::strcmp(cells[i], "*") != 0) {
                std::strncpy(out, cells[i], size - 1);
                out[size - 1] = 0;
                return true;
            }
        return false;
    }
    long result = 0;
    bool have = false;
    for (int i = 0; i < count; ++i) {
        long v;
        if (!ParseInt(cells[i] ? cells[i] : def, v))
            v = 0;  // the engine reads "*" with atoi / sscanf as 0
        if (!have)
            result = v;
        else if (rule == CellRule::Max)
            result = v > result ? v : result;
        else if (rule == CellRule::Min)
            result = v < result ? v : result;
        else if (rule == CellRule::Sum)
            result += v;
        have = true;
    }
    if (rule != CellRule::Max && rule != CellRule::Min && rule != CellRule::Sum)
        return false;
    char buf[24];
    int n = 0;
    unsigned long u = result < 0 ? static_cast<unsigned long>(-result) : static_cast<unsigned long>(result);
    do {
        buf[n++] = static_cast<char>('0' + u % 10);
        u /= 10;
    } while (u && n < 20);
    if (result < 0)
        buf[n++] = '-';
    std::size_t k = 0;
    while (n > 0 && k + 1 < size)
        out[k++] = buf[--n];
    out[k] = 0;
    return true;
}

// XPCAP.2DA cap of an IEX class (total XP, split evenly between the parts as for the engine's multiclasses). `own` =
// the class's own row (a mod's), nullptr when the table has none; `parts[i]` = part i's row (its true class name),
// nullptr when missing (the engine's single class then reads the table default `def` too). Own row, else the
// lowest part (Min rule): every game's multiclass rows equal their parts' rows (BG2EE / EET 8000000 for all 21
// classes, BGEE + SoD 500000), while the table default is lower (BG2EE / EET 2950000, BGEE 89000), so an IEX class
// read the default before. Never above `engineCap` (CGameSprite::EXPERIENCE_CAP, the engine's answer for an ID
// outside 1..21); a cell that is not a number gives `engineCap`.
inline std::uint32_t XPCapOf(const char* own, const char* const* parts, int count, const char* def,
                             std::uint32_t engineCap)
{
    long v = 0;
    if (own) {
        if (!ParseInt(own, v))
            return engineCap;
    } else {
        bool have = false;
        for (int i = 0; i < count; ++i) {
            long p = 0;
            if (!ParseInt(parts[i] ? parts[i] : def, p))
                return engineCap;
            v = have && v < p ? v : p;
            have = true;
        }
        if (!have && !ParseInt(def, v))
            return engineCap;
    }
    const auto cap = static_cast<std::uint32_t>(v);  // "-1" = no cap of its own, as the engine's %d into a DWORD
    return cap <= engineCap ? cap : engineCap;
}

// STRTGOLD.2DA: expected gold of a row (ROLLS d SIDES + MODIFIER) * MULTIPLIER, doubled to stay whole.
inline long StartingGold2(long sides, long rolls, long modifier, long multiplier)
{
    return (rolls * (sides + 1) + 2 * modifier) * multiplier;
}

// The engine's multiclasses (CLSRCREQ rows) as parts, for the Races rule.
struct VanillaMulti {
    const char* name;
    std::uint8_t sub[3];
};
constexpr VanillaMulti kVanillaMultiParts[kVanillaMultis] = {
    {"FIGHTER_MAGE", {kFighter, kMage, 0}},          {"FIGHTER_CLERIC", {kFighter, kCleric, 0}},
    {"FIGHTER_THIEF", {kFighter, kThief, 0}},        {"FIGHTER_MAGE_THIEF", {kFighter, kMage, kThief}},
    {"MAGE_THIEF", {kMage, kThief, 0}},              {"CLERIC_MAGE", {kCleric, kMage, 0}},
    {"CLERIC_THIEF", {kCleric, kThief, 0}},          {"FIGHTER_DRUID", {kFighter, kDruid, 0}},
    {"FIGHTER_MAGE_CLERIC", {kFighter, kMage, kCleric}}, {"CLERIC_RANGER", {kCleric, kRanger, 0}},
};

// True when every part of the engine multiclass `m` is a part of `r`.
inline bool MadeOfParts(const VanillaMulti& m, const Row& r)
{
    for (std::uint8_t c : m.sub)
        if (c && IndexOf(r, c) < 0)
            return false;
    return true;
}

// CScreenCreateChar / CScreenCharacter::RemoveAbilities(sprite, newClass, refresh)
// keeps what the current class (m_liveTypeAI) or the new class uses: the wizard book (mage, bard, sorcerer), the
// priest book (cleric, druid, paladin, ranger, shaman), the thief skills (thief, ranger, monk), the racial enemy
// (ranger), and clears the rest. An extended dual-class has up to three classes there (old classes + new ones): the
// two classes (live, new) to call it with so that it keeps what any of them uses. Three needs (wizard, priest,
// thief skills, no ranger) cannot be told with two classes: ranger + mage then also keeps the racial enemy, which a
// creature with no ranger class has none of.
inline void RemoveAbilitiesPair(const std::uint8_t* classes, int n, std::uint8_t& live, std::uint8_t& next)
{
    bool wizard = false, priest = false, skills = false, enemy = false;
    for (int i = 0; i < n; ++i) {
        const std::uint8_t c = classes[i];
        wizard = wizard || c == kMage || c == kBard || c == kSorcerer;
        priest = priest || c == kCleric || c == kDruid || c == kPaladin || c == kRanger || c == kShaman;
        skills = skills || c == kThief || c == kRanger || c == kMonk;
        enemy = enemy || c == kRanger;
    }
    std::uint8_t pick[3] = {};
    int k = 0;
    if (enemy || (wizard && priest && skills)) {
        live = kRanger;
        next = wizard ? kMage : kRanger;
        return;
    }
    if (wizard)
        pick[k++] = kMage;
    if (priest)
        pick[k++] = kCleric;
    if (skills)
        pick[k++] = kThief;
    live = k > 0 ? pick[0] : kFighter;
    next = k > 1 ? pick[1] : live;
}

// CRuleTables::GetSubClassProficiencySlots: FIRST_LEVEL slots at level 1, then one
// per RATE levels (unsigned division; RATE 0, which the engine would divide by, gives 0 here).
inline int ProfSlotsFormula(int first, unsigned rate, int oldLevel, int newLevel)
{
    if (oldLevel == 0 && newLevel == 1)
        return first;
    if (rate == 0)
        return 0;
    return static_cast<int>(static_cast<unsigned>(newLevel) / rate - static_cast<unsigned>(oldLevel) / rate);
}

// The kit mask of a creature whose parts have their own kits (CGameSprite::GetKitMask hook, multiclass_kits.cpp) is
// the OR of the parts' KITLIST UNUSABLE masks. 0x4000 (CRuleTables::KIT_TRUECLASS) in a mask means "true class": the
// engine's spell rules read it as "no specialist school" (CScreenCreateChar IsSchoolSpell and the learn panel)
// while IsSpecialist() reads the school bits. Several
// non-wizard kits have UNUSABLE 0x4000 (Shadowdancer, Dwarven Defender, Dragon Disciple, Dark Moon, Sun Soul, cleric of
// Tyr, cleric of Tempus): ORed with a specialist mage part's school bit it made a specialist that is also a true class,
// so no spell got the school flag and the memorize panel could never be done. With a school bit (0x40..0x2000) or the
// wild mage bit (0x80000000) in the mask, the true class bit goes.
inline std::uint32_t CombinedKitMask(std::uint32_t mask)
{
    constexpr std::uint32_t kTrueClass = 0x4000, kSchools = 0x3FC0, kWild = 0x80000000u;
    if (mask & (kSchools | kWild))
        mask &= ~kTrueClass;
    return mask;
}

} // namespace iex::multiclass
