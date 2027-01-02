#pragma once

// Class lists of opcode 326 for IEX classes (docs/MULTICLASS.md, "Class lists of opcode 326"). Pure logic, tested on
// the host (tools/multiclass/unit_test.cpp).
//
// Mods give a spell to a set of classes with one opcode 326 effect per class in the same spell: parameter 2 = a
// SPLPROT.2DA row "class = value", parameter 1 = the class, resource = the spell given (Artisan's Kitpack C0PR#CL: who
// may use each weapon type). The engine compares the class ID, so an IEX class is on no list. Here each part of the
// IEX class is looked up in the whole list.
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

namespace iex::multiclass {

// SPLPROT.2DA STAT codes and RELATION values.
enum : std::int32_t { kSplprotOr = 0x103, kSplprotNor = 0x104, kSplprotClass = 0x10d };
enum : std::int32_t { kRelationEqual = 1, kRelationNotEqual = 5 };
constexpr std::int32_t kLastEngineClass = 21;

struct SplprotRow {
    std::int32_t stat = -1, value = 0, relation = 0;
};

// Rows of the 2DA text in file order (the row number parameter 2 names). Empty for an encrypted file.
inline std::vector<SplprotRow> ParseSplprot(const char* data, std::size_t size)
{
    std::vector<SplprotRow> rows;
    if (!data || (size >= 2 && static_cast<unsigned char>(data[0]) == 0xFF && static_cast<unsigned char>(data[1]) == 0xFF))
        return rows;
    int line = 0;
    std::size_t at = 0;
    while (at < size) {
        std::vector<std::string> words;
        while (at < size && data[at] != '\n') {
            const char c = data[at];
            if (c == ' ' || c == '\t' || c == '\r' || c == '\0') {
                ++at;
                continue;
            }
            std::string w;
            while (at < size && !std::strchr(" \t\r\n", data[at]))
                w += data[at++];
            words.push_back(w);
        }
        ++at;
        if (words.empty())
            continue;
        if (line++ < 3)  // signature, default value, column names
            continue;
        const auto number = [&](std::size_t i) {
            return i < words.size() ? static_cast<std::int32_t>(std::strtoll(words[i].c_str(), nullptr, 0)) : 0;
        };
        SplprotRow r;
        if (words.size() >= 4)
            r = {number(1), number(2), number(3)};
        rows.push_back(r);
    }
    return rows;
}

// Whether the row tests one of the game's own classes (1 to 21) by ID, through OR / NOR rows too.
inline bool TestsEngineClass(const std::vector<SplprotRow>& rows, int row, std::int32_t param1, int depth = 0)
{
    if (row < 0 || row >= static_cast<int>(rows.size()) || depth > 8)
        return false;
    const SplprotRow& r = rows[row];
    if (r.stat == kSplprotOr || r.stat == kSplprotNor)
        return TestsEngineClass(rows, r.relation, param1, depth + 1) || TestsEngineClass(rows, r.value, param1, depth + 1);
    const std::int32_t value = r.value == -1 ? param1 : r.value;
    return r.stat == kSplprotClass && (r.relation == kRelationEqual || r.relation == kRelationNotEqual) && value >= 1 &&
           value <= kLastEngineClass;
}

// The row's answer if the creature's class were `cls`. `engine(row)` is the engine's answer for the creature as it
// is, used for every test that is not about one class.
template <typename Engine>
bool MatchesAsClass(const std::vector<SplprotRow>& rows, int row, std::int32_t param1, std::uint8_t cls,
                    const Engine& engine, int depth = 0)
{
    if (row < 0 || row >= static_cast<int>(rows.size()) || depth > 8)
        return false;
    if (!TestsEngineClass(rows, row, param1))
        return engine(row);
    const SplprotRow& r = rows[row];
    if (r.stat == kSplprotOr || r.stat == kSplprotNor) {
        const bool either = MatchesAsClass(rows, r.relation, param1, cls, engine, depth + 1) ||
                            MatchesAsClass(rows, r.value, param1, cls, engine, depth + 1);
        return either == (r.stat == kSplprotOr);
    }
    const std::int32_t value = r.value == -1 ? param1 : r.value;
    return (value == cls) == (r.relation == kRelationEqual);
}

struct ClassListEntry {
    std::int32_t param1 = 0, param2 = 0;
};

// The opcode 326 effects that give `res` in the ability of the spell file holding the effect (param1, param2, res).
// Empty when the file has no such effect.
inline std::vector<ClassListEntry> ClassListOf(const std::uint8_t* spl, std::size_t size, std::int32_t param1,
                                               std::int32_t param2, const std::uint8_t res[8])
{
    constexpr std::size_t kHeader = 0x72, kAbility = 0x28, kEffect = 0x30;
    std::vector<ClassListEntry> list;
    if (!spl || size < kHeader || std::memcmp(spl, "SPL ", 4) != 0)
        return list;
    const auto u16 = [&](std::size_t at) { std::uint16_t v; std::memcpy(&v, spl + at, 2); return v; };
    const auto i32 = [&](std::size_t at) { std::int32_t v; std::memcpy(&v, spl + at, 4); return v; };
    const auto u32 = [&](std::size_t at) { return static_cast<std::size_t>(static_cast<std::uint32_t>(i32(at))); };
    const std::size_t abilities = u32(0x64), count = u16(0x68), effects = u32(0x6a);
    const auto scan = [&](std::size_t first, std::size_t n) {
        bool found = false;
        list.clear();
        for (std::size_t i = 0; i < n; ++i) {
            const std::size_t at = effects + (first + i) * kEffect;
            if (at + kEffect > size)
                break;
            // resrefs are case-insensitive, zero-filled
            bool same = u16(at) == 326;
            for (int k = 0; same && k < 8; ++k) {
                const auto upper = [](std::uint8_t c) { return c >= 'a' && c <= 'z' ? c - 32 : c; };
                same = upper(spl[at + 0x14 + k]) == upper(res[k]);
                if (!res[k])
                    break;
            }
            if (!same)
                continue;
            list.push_back({i32(at + 4), i32(at + 8)});
            found = found || (list.back().param1 == param1 && list.back().param2 == param2);
        }
        return found;
    };
    for (std::size_t a = 0; a < count; ++a) {
        const std::size_t at = abilities + a * kAbility;
        if (at + kAbility > size)
            break;
        if (scan(u16(at + 0x20), u16(at + 0x1e)))
            return list;
    }
    if (!scan(u16(0x6e), u16(0x70)))
        list.clear();
    return list;
}

// Whether this effect of the list gives its spell to an IEX class. Same rule as the items (MULTICLASS.md, item
// usability): every part must be on the list; with the additive option one part is enough, when the list also names
// one of the game's multiclasses. (A list of single classes only can be a restriction, such as the Kitpack's "paladins
// may not use wands", lifted by another effect: one part must not be enough there.)
// self[i] / any[i]: this effect / an effect of the list matches as part i. The list gives the spell once.
inline bool ClassListGives(int parts, const bool* self, const bool* any, bool additive, bool namesMulticlass)
{
    if (additive && namesMulticlass) {
        for (int i = 0; i < parts; ++i)
            if (any[i])
                return self[i];
        return false;
    }
    for (int i = 0; i < parts; ++i)
        if (!any[i])
            return false;
    return parts > 0 && self[0];
}

inline bool IsEngineMulticlass(std::int32_t cls) { return (cls >= 7 && cls <= 10) || (cls >= 13 && cls <= 18); }

} // namespace iex::multiclass
