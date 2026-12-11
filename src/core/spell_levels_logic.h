#pragma once

// Pure CRE V1.0 helpers of the Extra Spell Levels storage (spell_levels.cpp, docs/SPELL_LEVELS.md), free of engine and
// OS code so that tools/spelllevels/unit_test.cpp can build and run them on their own.
//
// The engine keeps 7 priest, 9 wizard and 1 innate spell lists per creature (sprite arrays indexed by the 0-based
// record level, without a bound check: CGameSprite::Unmarshal). Extra levels never reach those arrays:
//   - load: Split() takes the known / memorization records whose level is past the engine's arrays out of a private
//     copy of the CRE (counts lowered, kept records compacted in place, memorized records left where they are: the
//     engine finds them through the kept records' start index), and returns them as Extras;
//   - save: Append() rebuilds the marshalled CRE with the extra records after the engine's (known, memorization,
//     memorized sections each grow at their end; the sections after them move, their header offsets follow).
// Records are kept byte for byte, so a load / save round trip gives them back unchanged.

#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <utility>
#include <vector>

namespace iex::spelllevels {

constexpr std::size_t kHeaderSize = 0x2d4;
constexpr std::size_t kKnownSize = 0xc, kLevelSize = 0x10, kMemorizedSize = 0xc;
// CRE V1.0 header fields
constexpr std::size_t kKnownOffset = 0x2a0, kKnownCount = 0x2a4, kLevelOffset = 0x2a8, kLevelCount = 0x2ac,
                      kMemOffset = 0x2b0, kMemCount = 0x2b4, kSlotsOffset = 0x2b8, kItemsOffset = 0x2bc,
                      kItemsCount = 0x2c0, kEffectsOffset = 0x2c4, kEffectsCount = 0x2c8;
constexpr std::size_t kSlotsSize = 0x50;  // CCreatureFileEquipment: 39 WORD slots + selected weapon / ability

enum Type : std::uint16_t { kPriest = 0, kWizard = 1, kInnate = 2 };

// Number of lists the engine has for a CRE magic type (0 for a type it ignores).
inline int EngineLevels(std::uint16_t type) { return type == kPriest ? 7 : type == kWizard ? 9 : type == kInnate ? 1 : 0; }

// A record the engine cannot hold: level past its arrays for a type it loads.
inline bool IsExtra(std::uint16_t type, std::uint16_t level)
{
    const int n = EngineLevels(type);
    return n > 0 && level >= n;
}

struct Known {
    std::uint8_t raw[kKnownSize];
    std::uint16_t Level() const { std::uint16_t v; std::memcpy(&v, raw + 8, 2); return v; }
    std::uint16_t Type() const { std::uint16_t v; std::memcpy(&v, raw + 10, 2); return v; }
};
struct Memorized {
    std::uint8_t raw[kMemorizedSize];
    std::uint16_t Flags() const { std::uint16_t v; std::memcpy(&v, raw + 8, 2); return v; }
};
struct Level {
    std::uint8_t raw[kLevelSize];  // start index / count rewritten on save
    std::vector<Memorized> spells;
    std::uint16_t LevelIndex() const { std::uint16_t v; std::memcpy(&v, raw, 2); return v; }
    std::uint16_t BaseCount() const { std::uint16_t v; std::memcpy(&v, raw + 2, 2); return v; }
    std::uint16_t Count() const { std::uint16_t v; std::memcpy(&v, raw + 4, 2); return v; }
    std::uint16_t Type() const { std::uint16_t v; std::memcpy(&v, raw + 6, 2); return v; }
};
struct Extras {
    std::vector<Known> known;
    std::vector<Level> levels;
    bool Empty() const { return known.empty() && levels.empty(); }
};

inline std::uint32_t Rd32(const std::uint8_t* p, std::size_t at) { std::uint32_t v; std::memcpy(&v, p + at, 4); return v; }
inline std::uint16_t Rd16(const std::uint8_t* p, std::size_t at) { std::uint16_t v; std::memcpy(&v, p + at, 2); return v; }
inline void Wr32(std::uint8_t* p, std::size_t at, std::uint32_t v) { std::memcpy(p + at, &v, 4); }
inline void Wr16(std::uint8_t* p, std::size_t at, std::uint16_t v) { std::memcpy(p + at, &v, 2); }

// A section [offset, offset + count * size) inside the file (an empty section is always fine).
inline bool InFile(std::size_t fileSize, std::uint32_t offset, std::uint32_t count, std::size_t size)
{
    if (count == 0)
        return true;
    const std::uint64_t end = static_cast<std::uint64_t>(offset) + static_cast<std::uint64_t>(count) * size;
    return offset >= kHeaderSize && end <= fileSize;
}

inline bool IsCreV1(const std::uint8_t* cre, std::size_t size)
{
    return cre && size >= kHeaderSize && std::memcmp(cre, "CRE V1.0", 8) == 0;
}

struct SplitStats {
    int known = 0, levels = 0, memorized = 0;
    int badLevelSpells = 0;  // memorized records of an extra level outside the file (dropped)
};

// Load. Returns true (with `trimmed` = the CRE without the extra records, same size, and `out` filled) when the CRE
// has extra records; false (nothing written) when it has none or is not a readable CRE V1.0.
inline bool Split(const std::uint8_t* cre, std::size_t size, std::vector<std::uint8_t>& trimmed, Extras& out,
                  SplitStats* stats = nullptr)
{
    if (!IsCreV1(cre, size))
        return false;
    const std::uint32_t kOff = Rd32(cre, kKnownOffset), kCnt = Rd32(cre, kKnownCount);
    const std::uint32_t lOff = Rd32(cre, kLevelOffset), lCnt = Rd32(cre, kLevelCount);
    const std::uint32_t mOff = Rd32(cre, kMemOffset), mCnt = Rd32(cre, kMemCount);
    if (!InFile(size, kOff, kCnt, kKnownSize) || !InFile(size, lOff, lCnt, kLevelSize))
        return false;
    bool any = false;
    for (std::uint32_t i = 0; i < kCnt && !any; ++i) {
        const std::uint8_t* r = cre + kOff + i * kKnownSize;
        any = IsExtra(Rd16(r, 10), Rd16(r, 8));
    }
    for (std::uint32_t i = 0; i < lCnt && !any; ++i) {
        const std::uint8_t* r = cre + lOff + i * kLevelSize;
        any = IsExtra(Rd16(r, 6), Rd16(r, 0));
    }
    if (!any)
        return false;

    trimmed.assign(cre, cre + size);
    std::uint8_t* t = trimmed.data();
    std::uint32_t keep = 0;
    for (std::uint32_t i = 0; i < kCnt; ++i) {
        const std::uint8_t* r = cre + kOff + i * kKnownSize;
        if (IsExtra(Rd16(r, 10), Rd16(r, 8))) {
            Known k;
            std::memcpy(k.raw, r, kKnownSize);
            out.known.push_back(k);
            if (stats)
                ++stats->known;
        } else {
            std::memmove(t + kOff + keep * kKnownSize, r, kKnownSize);
            ++keep;
        }
    }
    if (kCnt)
        Wr32(t, kKnownCount, keep);
    keep = 0;
    // memorized records: read straight from the file (each record's own start / count; the engine does the same)
    const bool memOk = mCnt == 0 || InFile(size, mOff, mCnt, kMemorizedSize);
    for (std::uint32_t i = 0; i < lCnt; ++i) {
        const std::uint8_t* r = cre + lOff + i * kLevelSize;
        if (IsExtra(Rd16(r, 6), Rd16(r, 0))) {
            Level lv;
            std::memcpy(lv.raw, r, kLevelSize);
            const std::uint32_t start = Rd32(r, 8), count = Rd32(r, 12);
            for (std::uint32_t j = 0; j < count; ++j) {
                const std::uint64_t idx = static_cast<std::uint64_t>(start) + j;
                if (!memOk || idx >= mCnt) {
                    if (stats)
                        ++stats->badLevelSpells;
                    continue;
                }
                Memorized m;
                std::memcpy(m.raw, cre + mOff + idx * kMemorizedSize, kMemorizedSize);
                lv.spells.push_back(m);
                if (stats)
                    ++stats->memorized;
            }
            out.levels.push_back(std::move(lv));
            if (stats)
                ++stats->levels;
        } else {
            std::memmove(t + lOff + keep * kLevelSize, r, kLevelSize);
            ++keep;
        }
    }
    if (lCnt)
        Wr32(t, kLevelCount, keep);
    return true;
}

// Save. Returns true with `out` = the CRE with `extras` appended to its sections; false (nothing written) when there
// is nothing to append or the CRE is not laid out as the engine's Marshal writes it (spell sections before the
// equipment / items / effects).
inline bool Append(const std::uint8_t* cre, std::size_t size, const Extras& extras, std::vector<std::uint8_t>& out)
{
    if (extras.Empty() || !IsCreV1(cre, size))
        return false;
    const std::uint32_t kOff = Rd32(cre, kKnownOffset), kCnt = Rd32(cre, kKnownCount);
    const std::uint32_t lOff = Rd32(cre, kLevelOffset), lCnt = Rd32(cre, kLevelCount);
    const std::uint32_t mOff = Rd32(cre, kMemOffset), mCnt = Rd32(cre, kMemCount);
    const std::uint32_t sOff = Rd32(cre, kSlotsOffset);
    const std::uint32_t iOff = Rd32(cre, kItemsOffset), iCnt = Rd32(cre, kItemsCount);
    const std::uint32_t eOff = Rd32(cre, kEffectsOffset), eCnt = Rd32(cre, kEffectsCount);
    if (!InFile(size, kOff, kCnt, kKnownSize) || !InFile(size, lOff, lCnt, kLevelSize) ||
        !InFile(size, mOff, mCnt, kMemorizedSize))
        return false;
    // the rest of the file starts at the first of equipment / items / effects
    std::uint64_t rest = size;
    if (sOff >= kHeaderSize && sOff < rest)
        rest = sOff;
    if (iCnt && iOff < rest)
        rest = iOff;
    if (eCnt && eOff < rest)
        rest = eOff;
    std::uint64_t spellEnd = kHeaderSize;
    const auto end = [](std::uint32_t o, std::uint32_t c, std::size_t s) { return c ? o + std::uint64_t(c) * s : 0; };
    for (std::uint64_t e : {end(kOff, kCnt, kKnownSize), end(lOff, lCnt, kLevelSize), end(mOff, mCnt, kMemorizedSize)})
        if (e > spellEnd)
            spellEnd = e;
    if (spellEnd > rest || (sOff && sOff < kHeaderSize) || (iCnt && iOff < rest) || (eCnt && eOff < rest))
        return false;

    std::size_t extraMem = 0;
    for (const Level& lv : extras.levels)
        extraMem += lv.spells.size();
    const std::size_t nK = kCnt + extras.known.size(), nL = lCnt + extras.levels.size(), nM = mCnt + extraMem;
    const std::size_t restSize = size - static_cast<std::size_t>(rest);
    out.assign(kHeaderSize + nK * kKnownSize + nL * kLevelSize + nM * kMemorizedSize + restSize, 0);
    std::uint8_t* o = out.data();
    std::memcpy(o, cre, kHeaderSize);
    std::size_t at = kHeaderSize;

    if (nK) {
        Wr32(o, kKnownOffset, static_cast<std::uint32_t>(at));
        Wr32(o, kKnownCount, static_cast<std::uint32_t>(nK));
        if (kCnt)
            std::memcpy(o + at, cre + kOff, kCnt * kKnownSize);
        at += kCnt * kKnownSize;
        for (const Known& k : extras.known) {
            std::memcpy(o + at, k.raw, kKnownSize);
            at += kKnownSize;
        }
    }
    if (nL) {
        Wr32(o, kLevelOffset, static_cast<std::uint32_t>(at));
        Wr32(o, kLevelCount, static_cast<std::uint32_t>(nL));
        if (lCnt)
            std::memcpy(o + at, cre + lOff, lCnt * kLevelSize);
        at += lCnt * kLevelSize;
        std::uint32_t start = mCnt;
        for (const Level& lv : extras.levels) {
            std::memcpy(o + at, lv.raw, kLevelSize);
            Wr32(o, at + 8, start);
            Wr32(o, at + 12, static_cast<std::uint32_t>(lv.spells.size()));
            start += static_cast<std::uint32_t>(lv.spells.size());
            at += kLevelSize;
        }
    }
    if (nM) {
        Wr32(o, kMemOffset, static_cast<std::uint32_t>(at));
        Wr32(o, kMemCount, static_cast<std::uint32_t>(nM));
        if (mCnt)
            std::memcpy(o + at, cre + mOff, mCnt * kMemorizedSize);
        at += mCnt * kMemorizedSize;
        for (const Level& lv : extras.levels)
            for (const Memorized& m : lv.spells) {
                std::memcpy(o + at, m.raw, kMemorizedSize);
                at += kMemorizedSize;
            }
    }
    const std::int64_t delta = static_cast<std::int64_t>(at) - static_cast<std::int64_t>(rest);
    std::memcpy(o + at, cre + rest, restSize);
    const auto shift = [&](std::size_t field, bool used) {
        if (used)
            Wr32(o, field, static_cast<std::uint32_t>(static_cast<std::int64_t>(Rd32(o, field)) + delta));
    };
    shift(kSlotsOffset, sOff >= kHeaderSize);
    shift(kItemsOffset, iCnt != 0);
    shift(kEffectsOffset, eCnt != 0);
    return true;
}

// Builders (Lua API, tests).
inline Known MakeKnown(const char* resref, std::uint16_t type, std::uint16_t level)
{
    Known k{};
    for (int i = 0; i < 8 && resref && resref[i]; ++i) {
        char c = resref[i];
        k.raw[i] = static_cast<std::uint8_t>(c >= 'a' && c <= 'z' ? c - 'a' + 'A' : c);
    }
    Wr16(k.raw, 8, level);
    Wr16(k.raw, 10, type);
    return k;
}
inline Memorized MakeMemorized(const char* resref, std::uint16_t flags)
{
    Memorized m{};
    for (int i = 0; i < 8 && resref && resref[i]; ++i) {
        char c = resref[i];
        m.raw[i] = static_cast<std::uint8_t>(c >= 'a' && c <= 'z' ? c - 'a' + 'A' : c);
    }
    Wr16(m.raw, 8, flags);
    return m;
}
inline Level MakeLevel(std::uint16_t type, std::uint16_t level, std::uint16_t baseCount, std::uint16_t count)
{
    Level lv{};
    Wr16(lv.raw, 0, level);
    Wr16(lv.raw, 2, baseCount);
    Wr16(lv.raw, 4, count);
    Wr16(lv.raw, 6, type);
    return lv;
}
// The level record of (type, level), or nullptr.
inline Level* FindLevel(Extras& ex, std::uint16_t type, std::uint16_t level)
{
    for (Level& lv : ex.levels)
        if (lv.Type() == type && lv.LevelIndex() == level)
            return &lv;
    return nullptr;
}

// ---- Casting (spell_levels.cpp "Casting") ----------------------------------------------------------------------

// Upper-cased resref of up to 8 characters (CRE / engine records are not always NUL-terminated).
inline std::string ResUpper(const std::uint8_t* raw, std::size_t max = 8)
{
    std::string r;
    for (std::size_t i = 0; i < max && raw[i]; ++i) {
        const char c = static_cast<char>(raw[i]);
        r += c >= 'a' && c <= 'z' ? static_cast<char>(c - 'a' + 'A') : c;
    }
    return r;
}

// SPELL.IDS number -> resref, the engine's rule (CGameAIBase::DecodeSpell): 1xxx SPPR, 2xxx SPWI, 3xxx SPIN, 4xxx SPCL
// + the last three digits, anything else MARW + digits.
inline std::string DecodeSpellId(std::int32_t id)
{
    const char* kind = id >= 1000 && id < 2000 ? "SPPR" : id >= 2000 && id < 3000 ? "SPWI"
                     : id >= 3000 && id < 4000 ? "SPIN" : id >= 4000 && id < 5000 ? "SPCL" : "MARW";
    char digits[16];
    std::snprintf(digits, sizeof(digits), "%03d", static_cast<int>(id % 1000));
    return std::string(kind) + digits;
}

// One memorized copy around an engine call: a stored copy shown in the engine's top list ("shown") or one of the
// engine's own copies of that list ("real"); before / after = its flags around the call.
struct CastCopy {
    std::string res;  // upper case
    std::uint16_t type = 0, level = 0;  // level: stored level index (shown copies)
    std::uint16_t before = 0, after = 0;
    bool shown = false;
    bool Changed() const { return before != after; }
};

// After an engine call that may have used up memorized copies (CGameSprite::Spell / SpellPoint), decides for each
// copy whether its new flags stay: keep[i] true = a shown copy's new flags go to the IEX storage / a real copy keeps
// them; false = the copy gets `before` back (real) or the storage is left alone (shown).
// Prepared casters: the engine cleared the bit of the one copy it found: kept as is.
// Spontaneous casters (sorcerer: wizard book, shaman: priest book; spontaneous[type]): the engine used up one copy of
// every distinct spell of its top list, shown copies included. When the cast spell is a stored one (shown, and not
// in the engine's own list), the engine's copies get their flags back and only the stored level of the cast spell
// pays (one copy of each of its spells); otherwise only the engine's own copies pay.
inline std::vector<bool> ResolveCast(const std::string& castRes, const bool spontaneous[3], const std::vector<CastCopy>& copies)
{
    std::vector<bool> keep(copies.size(), true);
    for (std::uint16_t t = 0; t < 2; ++t) {
        if (!spontaneous[t])
            continue;
        bool inReal = false;
        int castLevel = -1;
        for (const CastCopy& c : copies) {
            if (c.type != t || c.res != castRes)
                continue;
            if (!c.shown)
                inReal = true;
            else if (castLevel < 0)
                castLevel = c.level;
        }
        const bool stored = castLevel >= 0 && !inReal;
        for (std::size_t i = 0; i < copies.size(); ++i) {
            const CastCopy& c = copies[i];
            if (c.type != t || !c.Changed())
                continue;
            if (c.shown)
                keep[i] = stored && c.level == castLevel;
            else
                keep[i] = !stored;
        }
    }
    return keep;
}

// ---- Slots and HLA spells (spell_levels.cpp "Slots", "HLA spells") ---------------------------------------------

// A 2DA's text: column names and rows (row name, cells), names upper-cased. Line 1 "2DA V1.0", line 2 the default.
struct Table2da {
    std::string def;
    std::vector<std::string> cols;
    std::vector<std::pair<std::string, std::vector<std::string>>> rows;
    // cell (row name, column name), or nullptr
    const std::string* At(const std::string& row, const std::string& col) const
    {
        for (std::size_t c = 0; c < cols.size(); ++c)
            if (cols[c] == col)
                for (const auto& r : rows)
                    if (r.first == row)
                        return c < r.second.size() ? &r.second[c] : nullptr;
        return nullptr;
    }
};
inline Table2da Parse2da(const std::string& text)
{
    Table2da t;
    std::vector<std::vector<std::string>> lines;
    std::vector<std::string> cur;
    std::string tok;
    auto flush = [&] {
        if (!tok.empty())
            cur.push_back(tok), tok.clear();
    };
    for (char c : text) {
        if (c == '\n' || c == '\r') {
            flush();
            if (!cur.empty())
                lines.push_back(cur), cur.clear();
        } else if (c == ' ' || c == '\t') {
            flush();
        } else {
            tok += c >= 'a' && c <= 'z' ? static_cast<char>(c - 'a' + 'A') : c;
        }
    }
    flush();
    if (!cur.empty())
        lines.push_back(cur);
    if (lines.size() < 3 || lines[0].empty() || lines[0][0] != "2DA")
        return t;
    t.def = lines[1].empty() ? std::string() : lines[1][0];
    t.cols = lines[2];
    for (std::size_t i = 3; i < lines.size(); ++i) {
        std::vector<std::string> cells(lines[i].begin() + 1, lines[i].end());
        t.rows.emplace_back(lines[i][0], cells);
    }
    return t;
}
inline int CellInt(const std::string* cell, int fallback = 0)
{
    if (!cell || cell->empty())
        return fallback;
    char* end = nullptr;
    const long v = std::strtol(cell->c_str(), &end, 0);
    return end && end != cell->c_str() ? static_cast<int>(v) : fallback;
}

// A spell learned through the engine (CGameSprite::AddKnownSpell / AddKnownSpellPriest / AddKnownSpellMage: opcode
// 147, AddSpecialAbility, cheats) at a 0-based level the engine has no list for goes to the IEX storage, up to the
// configured maximum (1-based, IEXSPLVL.2DA / HLA install). Engine magic types: 0 priest, 1 wizard. A negative level
// or one past the maximum is refused (no engine call either: the engine would index past its arrays).
enum class Learn { Engine, Store, Refuse };
inline Learn LearnTarget(std::uint16_t type, int levelIndex, int maxLevel)
{
    if (type != kPriest && type != kWizard)
        return Learn::Engine;
    if (levelIndex < 0)
        return Learn::Refuse;
    if (!IsExtra(type, static_cast<std::uint16_t>(levelIndex > 0xffff ? 0xffff : levelIndex)))
        return Learn::Engine;
    return levelIndex < maxLevel ? Learn::Store : Learn::Refuse;
}

// ---- Class spells past the engine's levels (item 2: priests' automatic spells, sorcerer / shaman picks) ----------
// SPL V1 header fields the class lists need.
struct SplInfo {
    std::uint16_t type = 0;        // 0x1c: 1 wizard, 2 priest
    std::uint32_t level = 0;       // 0x34
    std::uint32_t notUsable = 0;   // 0x1e: exclusion flags (alignment bits 0x01-0x20, 0x4000 generalist / true class,
                                   //       0x40000000 cleric, 0x80000000 druid)
    std::uint32_t name = 0, desc = 0;  // 0x08, 0x50 strrefs
    std::string icon;              // 0x3a spellbook icon
};
inline bool ParseSpl(const std::uint8_t* spl, std::size_t size, SplInfo& out)
{
    if (!spl || size < 0x72 || std::memcmp(spl, "SPL ", 4) != 0)
        return false;
    out.type = Rd16(spl, 0x1c);
    out.level = Rd32(spl, 0x34);
    out.notUsable = Rd32(spl, 0x1e);
    out.name = Rd32(spl, 0x08);
    out.desc = Rd32(spl, 0x50);
    out.icon = ResUpper(spl + 0x3a);
    return true;
}
// Storage type (0 priest, 1 wizard) <-> SPL header type (2 priest, 1 wizard).
inline std::uint16_t SplTypeOf(std::uint16_t type) { return type == kPriest ? 2 : 1; }

// CRuleTables::IsUsableByAlignment: alignment byte 0x11 LG .. 0x33 CE.
inline bool UsableByAlignment(std::uint32_t flags, std::uint8_t al)
{
    const int lc = al >> 4, ge = al & 0xf;  // 1 lawful / good, 2 neutral, 3 chaotic / evil
    if ((flags & 0x04) && ge == 1) return false;
    if ((flags & 0x08) && ge == 2) return false;
    if ((flags & 0x02) && ge == 3) return false;
    if ((flags & 0x10) && lc == 1) return false;
    if ((flags & 0x20) && lc == 2) return false;
    if ((flags & 0x01) && lc == 3) return false;
    return true;
}

// Who gets which list. CGameSprite::AddNewSpellsPriest: cleric spells for clerics (and
// paladins), druid spells for druids and rangers, by the SPL's cleric / druid exclusion bits and alignment.
// UpdateChooseMagePanel: a sorcerer is only barred by the 0x4000 bit; a shaman by bit
// 31 and alignment. Class ids: CLASS.IDS.
enum class Caster { None, PriestAuto, Sorcerer, Shaman };
inline bool ClericClass(std::uint8_t c) { return c == 3 || c == 6 || c == 8 || c == 14 || c == 15 || c == 17 || c == 18; }
inline bool DruidClass(std::uint8_t c) { return c == 11 || c == 12 || c == 16 || c == 18; }
inline bool PriestAutoUsable(const SplInfo& s, std::uint8_t cls, std::uint8_t al)
{
    if (!UsableByAlignment(s.notUsable, al))
        return false;
    return (ClericClass(cls) && !(s.notUsable & 0x40000000u)) || (DruidClass(cls) && !(s.notUsable & 0x80000000u));
}
inline bool PickUsable(const SplInfo& s, bool shaman, std::uint8_t al)
{
    if (shaman)
        return !(s.notUsable & 0x80000000u) && UsableByAlignment(s.notUsable, al);
    return !(s.notUsable & 0x4000u);
}

// Candidate names of the class list of a type and level: <prefix><level><nn>, nn 01-99 (SPWI1001... still fit the
// 8 characters of a resref up to level 99), as the engine's SPWI<level><nn> for its own levels.
inline std::vector<std::string> NumberedNames(std::uint16_t type, int level)
{
    std::vector<std::string> out;
    if (level < 1 || level > 99)
        return out;
    char buf[16];
    for (int n = 1; n <= 99; ++n) {
        std::snprintf(buf, sizeof(buf), "%s%d%02d", type == kPriest ? "SPPR" : "SPWI", level, n);
        out.emplace_back(buf);
    }
    return out;
}

// New picks of a sorcerer / shaman at a spell level: the known-spells table (SPLSRCKN / SPLSHMKN: rows = caster
// level, columns = spell level) at the new level minus at the previous one (CScreenCreateChar::ShowNextSpellScreen,
// the engine's rule). A missing column or row counts 0.
inline int NewPicks(const Table2da& known, int spellLevel, int casterNow, int casterBefore)
{
    const std::string col = std::to_string(spellLevel);
    const int now = CellInt(known.At(std::to_string(casterNow), col));
    const int before = casterBefore > 0 ? CellInt(known.At(std::to_string(casterBefore), col)) : 0;
    return now - before;
}

// Where an HLA spell goes with install option 1 (IEXHLA.2DA MODE 1): a wizard SPL of level 9 or 10 (the install moves
// the HLA spells' header to 10) -> wizard level 10, a priest SPL of level 7 or 8 -> priest level 8 (level indexes 9 /
// 7); anything else stays with the engine. SPL header: type
// WORD at 0x1c (1 wizard, 2 priest), level DWORD at 0x34.
inline bool HlaTarget(const std::uint8_t* spl, std::size_t size, std::uint16_t& type, std::uint16_t& levelIndex)
{
    if (!spl || size < 0x38 || std::memcmp(spl, "SPL ", 4) != 0)
        return false;
    const std::uint16_t splType = Rd16(spl, 0x1c);
    const std::uint32_t level = Rd32(spl, 0x34);
    if (splType == 1 && (level == 9 || level == 10)) {
        type = kWizard;
        levelIndex = 9;
        return true;
    }
    if (splType == 2 && (level == 7 || level == 8)) {
        type = kPriest;
        levelIndex = 7;
        return true;
    }
    return false;
}

// Spell level protections: the engine checks levels 0..9 only. A spell of level 10..kMaxSpellLevel is checked by IEX
// against the protections of its own level (item 3). Larger values are not spell levels (left alone).
constexpr std::uint32_t kProtectionMaxLevel = 9;
constexpr std::uint32_t kMaxSpellLevel = 99;
inline bool ProtectionLevelClamped(std::uint32_t level) { return level > kProtectionMaxLevel && level <= kMaxSpellLevel; }

// Spell numbers past the engine's levels (item 4): the engine's number is type + SPL level * 100 + the last two
// characters (EncodeSpell), so a wizard 10+ spell lands in the innate range and a priest 10+ one in the wizard range.
// IEX numbers: SPPR spells of level 10..99 = 10000 + level * 100 + nn (11000..19999), SPWI spells of level 10..99 =
// 20000 + level * 100 + nn (21000..29999); DecodeSpell gives back SPPR<level><nn> / SPWI<level><nn>. Priest levels 8
// and 9 keep the engine's numbers (18nn / 19nn: SPPR8nn / SPPR9nn decode right). Anything else: the engine's rules.
constexpr int kPriestNumberBase = 10000;
constexpr int kWizardNumberBase = 20000;
inline int ExtraSpellNumber(const char* res, int level)
{
    if (!res || level < 10 || level > 99)
        return 0;
    char up[9] = {};
    std::size_t n = 0;
    for (; n < 8 && res[n]; ++n)
        up[n] = static_cast<char>(res[n] >= 'a' && res[n] <= 'z' ? res[n] - 'a' + 'A' : res[n]);
    if (n < 4 || up[0] != 'S' || up[1] != 'P')
        return 0;
    int base = 0;
    if (up[2] == 'P' && up[3] == 'R')
        base = kPriestNumberBase;
    else if (up[2] == 'W' && up[3] == 'I')
        base = kWizardNumberBase;
    else
        return 0;
    // the engine's sscanf("%d") of the last two characters
    int nn = 0;
    const char* last = n >= 2 ? up + n - 2 : up;
    if (last[0] >= '0' && last[0] <= '9')
        nn = last[1] >= '0' && last[1] <= '9' ? (last[0] - '0') * 10 + (last[1] - '0') : last[0] - '0';
    else if ((last[0] == '-' || last[0] == '+') && last[1] >= '0' && last[1] <= '9')
        nn = last[0] == '-' ? -(last[1] - '0') : last[1] - '0';
    return base + level * 100 + nn;
}
// IEX number -> resref ("" = not an IEX number)
inline std::string ExtraSpellResref(int id)
{
    const char* prefix = nullptr;
    int rest = 0;
    if (id >= kPriestNumberBase + 1000 && id < kPriestNumberBase + 10000)
        prefix = "SPPR", rest = id - kPriestNumberBase;
    else if (id >= kWizardNumberBase + 1000 && id < kWizardNumberBase + 10000)
        prefix = "SPWI", rest = id - kWizardNumberBase;
    if (!prefix)
        return std::string();
    return std::string(prefix) + std::to_string(rest);
}

// The level protections a creature has against one level 10+, from its active effects (the engine's own opcodes,
// carried on past level 9): op102 parameter 1 = level (immunity), op199 parameter 1 = level (reflection), op200
// (turning) / op201 (deflection) / op259 (trap): parameter 2 = level, parameter 1 = levels left (active from 1; the
// last effect gives the count, as the engine's ApplyEffect order). Delayed effects (timing 3..8) are not active yet.
struct ProtEffect {
    std::uint32_t id = 0;
    std::int32_t amount = 0;
    std::uint32_t flags = 0;
    std::uint32_t timing = 0;
};
struct LevelProtections {
    bool immune = false, reflect = false;
    bool turn = false, deflect = false, trap = false;
    std::int32_t turnCount = 0, deflectCount = 0, trapCount = 0;
    bool Any() const { return immune || reflect || turn || deflect || trap; }
};
inline LevelProtections ProtectionsAt(const std::vector<ProtEffect>& effects, std::uint32_t level)
{
    LevelProtections p;
    for (const ProtEffect& e : effects) {
        if (e.timing >= 3 && e.timing <= 8)
            continue;
        switch (e.id) {
        case 102:
            if (e.amount >= 0 && static_cast<std::uint32_t>(e.amount) == level)
                p.immune = true;
            break;
        case 199:
            if (e.amount >= 0 && static_cast<std::uint32_t>(e.amount) == level)
                p.reflect = true;
            break;
        case 200:
            if (e.flags == level && e.amount >= 1)
                p.turn = true, p.turnCount = e.amount;
            break;
        case 201:
            if (e.flags == level && e.amount >= 1)
                p.deflect = true, p.deflectCount = e.amount;
            break;
        case 259:
            if (e.flags == level && e.amount >= 1)
                p.trap = true, p.trapCount = e.amount;
            break;
        default:
            break;
        }
    }
    return p;
}

// Opcodes 42 (wizard) / 62 (priest) on the extra levels, the engine's rules carried on past 9 / 7
// (CGameEffectSpellMemorizationMage / Cleric::ApplyEffect, parameter 1 = amount, parameter 2 = flags):
// - flags 0: levels 1..amount get their slots doubled (amount 12 doubles wizard 10..12 too);
// - flags 0x200: level <amount> doubled;
// - else a bit mask of levels (bit 0 = level 1, bit 9 = level 10): +amount slots on each level that has slots.
//   Bit 31 is ignored by the engine (its loops stop at bit 8 / 6) and by IEX: 0x80000200 = level 10 alone, since a
//   plain 0x200 means "double one level".
struct SlotEffect {
    std::uint16_t type = 0;  // kPriest (op62) / kWizard (op42)
    std::int32_t amount = 0;
    std::uint32_t flags = 0;
};
constexpr std::uint32_t kSlotOneLevel = 0x200;
constexpr std::uint32_t kSlotMaskIex = 0x80000000u;

// levelIndex: 0-based (wizard level 10 = 9). base / count: the record's slot counts, changed in place (WORDs).
inline void ApplySlotEffects(std::uint16_t type, int levelIndex, const std::vector<SlotEffect>& effects, int& base, int& count)
{
    auto word = [](int v) { return static_cast<int>(static_cast<std::uint16_t>(v)); };
    for (const SlotEffect& e : effects) {
        if (e.type != type)
            continue;
        if (e.flags == 0) {
            if (levelIndex < e.amount) {
                base = word(base << 1);
                count = word(count << 1);
            }
        } else if (e.flags == kSlotOneLevel) {
            if (e.amount - 1 == levelIndex) {
                base = word(base << 1);
                count = word(count << 1);
            }
        } else {
            const std::uint32_t mask = e.flags & ~kSlotMaskIex;
            if (levelIndex >= 0 && levelIndex < 31 && (mask & (1u << levelIndex)) && base != 0) {
                const int add = static_cast<std::int16_t>(e.amount);
                count = word(count + add);
                base = word(base + add);
            }
        }
    }
}

// Install option 1a (done by the WeiDU installer, mirrored here for the host test): the new column of a slot table
// continues its last one: the last column's values moved down by the gap between the first rows (in table order)
// where the last two columns have a slot. `column` = the table's columns in order, rows top to bottom.
inline std::vector<int> ContinueColumn(const std::vector<int>& before, const std::vector<int>& last)
{
    auto first = [](const std::vector<int>& c) {
        for (std::size_t i = 0; i < c.size(); ++i)
            if (c[i] > 0)
                return static_cast<int>(i);
        return -1;
    };
    const int a = first(before), b = first(last);
    const int gap = a >= 0 && b > a ? b - a : 1;
    std::vector<int> out(last.size(), 0);
    for (std::size_t i = 0; i < last.size(); ++i)
        if (static_cast<int>(i) >= gap)
            out[i] = last[i - gap];
    return out;
}

} // namespace iex::spelllevels
