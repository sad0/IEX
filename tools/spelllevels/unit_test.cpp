// Host test of the Extra Spell Levels CRE helpers (src/core/spell_levels_logic.h).
//   cmake -S . -B build -DIEX_BUILD_TESTS=ON && cmake --build build --target spell_levels_test && ctest --test-dir build
// Optional argument: a folder of real .CRE files (each one: Split; when it has extra records, Append gives the
// records back; a CRE without extras must not be touched).
#include "spell_levels_logic.h"

#include <cstdio>
#include <cstring>
#include <dirent.h>
#include <string>
#include <vector>

using namespace iex::spelllevels;
namespace sl = iex::spelllevels;

namespace {

int g_failed = 0, g_checks = 0;

void Check(const char* what, bool ok)
{
    ++g_checks;
    if (!ok) {
        std::printf("FAIL %s\n", what);
        ++g_failed;
    }
}

struct Rec {
    std::string res;
    int type, level;
};

// A CRE as the engine's Marshal lays it out: header, known, memorization, memorized, equipment, items, effects.
std::vector<std::uint8_t> MakeCre(const std::vector<Rec>& known, const std::vector<Level>& levels, int items, int effects)
{
    std::vector<std::uint8_t> f(kHeaderSize, 0);
    std::memcpy(f.data(), "CRE V1.0", 8);
    for (std::size_t i = 8; i < 0x268; ++i)
        f[i] = static_cast<std::uint8_t>(i * 7);  // header bytes to keep
    auto put = [&](const void* p, std::size_t n) {
        const auto* b = static_cast<const std::uint8_t*>(p);
        f.insert(f.end(), b, b + n);
    };
    if (!known.empty()) {
        Wr32(f.data(), kKnownOffset, static_cast<std::uint32_t>(f.size()));
        Wr32(f.data(), kKnownCount, static_cast<std::uint32_t>(known.size()));
        for (const Rec& r : known) {
            Known k = MakeKnown(r.res.c_str(), static_cast<std::uint16_t>(r.type), static_cast<std::uint16_t>(r.level));
            put(k.raw, kKnownSize);
        }
    }
    std::size_t nMem = 0;
    for (const Level& l : levels)
        nMem += l.spells.size();
    if (!levels.empty()) {
        Wr32(f.data(), kLevelOffset, static_cast<std::uint32_t>(f.size()));
        Wr32(f.data(), kLevelCount, static_cast<std::uint32_t>(levels.size()));
        std::uint32_t start = 0;
        for (const Level& l : levels) {
            Level c = l;
            Wr32(c.raw, 8, start);
            Wr32(c.raw, 12, static_cast<std::uint32_t>(l.spells.size()));
            start += static_cast<std::uint32_t>(l.spells.size());
            put(c.raw, kLevelSize);
        }
        if (nMem) {
            Wr32(f.data(), kMemOffset, static_cast<std::uint32_t>(f.size()));
            Wr32(f.data(), kMemCount, static_cast<std::uint32_t>(nMem));
            for (const Level& l : levels)
                for (const Memorized& m : l.spells)
                    put(m.raw, kMemorizedSize);
        }
    }
    Wr32(f.data(), kSlotsOffset, static_cast<std::uint32_t>(f.size()));
    for (std::size_t i = 0; i < kSlotsSize; ++i)
        f.push_back(static_cast<std::uint8_t>(0xa0 + i));
    if (items) {
        Wr32(f.data(), kItemsOffset, static_cast<std::uint32_t>(f.size()));
        Wr32(f.data(), kItemsCount, static_cast<std::uint32_t>(items));
        for (int i = 0; i < items * 0x14; ++i)
            f.push_back(static_cast<std::uint8_t>(0x30 + i));
    }
    if (effects) {
        Wr32(f.data(), kEffectsOffset, static_cast<std::uint32_t>(f.size()));
        Wr32(f.data(), kEffectsCount, static_cast<std::uint32_t>(effects));
        for (int i = 0; i < effects * 0x108; ++i)
            f.push_back(static_cast<std::uint8_t>(0x51 + i * 3));
    }
    return f;
}

Level Lv(int type, int level, int base, int count, std::vector<std::string> spells)
{
    Level l = MakeLevel(static_cast<std::uint16_t>(type), static_cast<std::uint16_t>(level), static_cast<std::uint16_t>(base),
                        static_cast<std::uint16_t>(count));
    for (const std::string& s : spells)
        l.spells.push_back(MakeMemorized(s.c_str(), 1));
    return l;
}

std::vector<Level> Vanilla17()
{
    std::vector<Level> v;
    for (int i = 0; i < 7; ++i)
        v.push_back(Lv(kPriest, i, i == 0 ? 2 : 0, i == 0 ? 2 : 0, i == 0 ? std::vector<std::string>{"SPPR101", "SPPR103"} : std::vector<std::string>{}));
    for (int i = 0; i < 9; ++i)
        v.push_back(Lv(kWizard, i, i == 0 ? 1 : 0, i == 0 ? 1 : 0, i == 0 ? std::vector<std::string>{"SPWI112"} : std::vector<std::string>{}));
    v.push_back(Lv(kInnate, 0, 1, 1, {"SPIN101"}));
    return v;
}

std::string Res(const std::uint8_t* p) { return std::string(reinterpret_cast<const char*>(p), strnlen(reinterpret_cast<const char*>(p), 8)); }

// Engine-side view of a CRE: what Unmarshal would put in its arrays (type, level, resref; memorized per level).
struct View {
    std::vector<std::string> known, levels, memorized;
    bool operator==(const View& o) const { return known == o.known && levels == o.levels && memorized == o.memorized; }
};
View Read(const std::vector<std::uint8_t>& f)
{
    View v;
    const std::uint8_t* p = f.data();
    for (std::uint32_t i = 0; i < Rd32(p, kKnownCount); ++i) {
        const std::uint8_t* r = p + Rd32(p, kKnownOffset) + i * kKnownSize;
        v.known.push_back(Res(r) + "/" + std::to_string(Rd16(r, 10)) + "/" + std::to_string(Rd16(r, 8)));
    }
    for (std::uint32_t i = 0; i < Rd32(p, kLevelCount); ++i) {
        const std::uint8_t* r = p + Rd32(p, kLevelOffset) + i * kLevelSize;
        std::string tag = std::to_string(Rd16(r, 6)) + "/" + std::to_string(Rd16(r, 0));
        v.levels.push_back(tag + " " + std::to_string(Rd16(r, 2)) + "," + std::to_string(Rd16(r, 4)));
        for (std::uint32_t j = 0; j < Rd32(r, 12); ++j) {
            const std::uint8_t* m = p + Rd32(p, kMemOffset) + (Rd32(r, 8) + j) * kMemorizedSize;
            v.memorized.push_back(tag + ":" + Res(m) + "#" + std::to_string(Rd16(m, 8)));
        }
    }
    return v;
}
bool SameTail(const std::vector<std::uint8_t>& a, const std::vector<std::uint8_t>& b)
{
    // equipment, items and effects bytes identical (through their offsets)
    const auto blk = [](const std::vector<std::uint8_t>& f, std::size_t off, std::size_t n) {
        return std::vector<std::uint8_t>(f.begin() + Rd32(f.data(), off), f.begin() + Rd32(f.data(), off) + n);
    };
    if (blk(a, kSlotsOffset, kSlotsSize) != blk(b, kSlotsOffset, kSlotsSize))
        return false;
    if (Rd32(a.data(), kItemsCount) != Rd32(b.data(), kItemsCount) || Rd32(a.data(), kEffectsCount) != Rd32(b.data(), kEffectsCount))
        return false;
    if (Rd32(a.data(), kItemsCount) && blk(a, kItemsOffset, Rd32(a.data(), kItemsCount) * 0x14) != blk(b, kItemsOffset, Rd32(b.data(), kItemsCount) * 0x14))
        return false;
    if (Rd32(a.data(), kEffectsCount) && blk(a, kEffectsOffset, Rd32(a.data(), kEffectsCount) * 0x108) != blk(b, kEffectsOffset, Rd32(b.data(), kEffectsCount) * 0x108))
        return false;
    return std::memcmp(a.data() + 8, b.data() + 8, 0x268 - 8) == 0;
}

void Synthetic()
{
    // 1. vanilla CRE: no extra record, Split leaves it alone
    std::vector<Rec> known = {{"SPPR101", kPriest, 0}, {"SPWI112", kWizard, 0}, {"SPIN101", kInnate, 0}};
    auto vanilla = MakeCre(known, Vanilla17(), 3, 2);
    std::vector<std::uint8_t> t;
    Extras ex;
    Check("vanilla: Split false", !Split(vanilla.data(), vanilla.size(), t, ex) && ex.Empty() && t.empty());
    std::vector<std::uint8_t> o;
    Check("vanilla: Append with no extras false", !Append(vanilla.data(), vanilla.size(), ex, o) && o.empty());

    // 2. CRE with a level 8 priest and a level 10 wizard spell known and memorized (+ MERLIN-like innate level 6)
    auto knownX = known;
    knownX.insert(knownX.begin() + 1, {"SPPR801", kPriest, 7});
    knownX.push_back({"SPWI001", kWizard, 9});
    knownX.push_back({"SPCL922", kInnate, 6});
    auto levelsX = Vanilla17();
    levelsX.insert(levelsX.begin() + 7, Lv(kPriest, 7, 2, 3, {"SPPR801", "SPPR801"}));
    levelsX.insert(levelsX.begin() + 17, Lv(kWizard, 9, 1, 1, {"SPWI001"}));
    auto full = MakeCre(knownX, levelsX, 3, 2);
    SplitStats st;
    Check("extras: Split true", Split(full.data(), full.size(), t, ex, &st));
    Check("extras: trimmed same size", t.size() == full.size());
    Check("extras: 3 known, 2 levels, 3 memorized", st.known == 3 && st.levels == 2 && st.memorized == 3 && ex.known.size() == 3 && ex.levels.size() == 2);
    Check("extras: engine sees the vanilla records", Read(t) == Read(vanilla));
    Check("extras: kept memorized indexes still right", Read(t).memorized == Read(vanilla).memorized);
    const Level* p8 = FindLevel(ex, kPriest, 7);
    Check("extras: priest level 8 base 2 count 3, 2 spells", p8 && p8->BaseCount() == 2 && p8->Count() == 3 && p8->spells.size() == 2);
    Check("extras: wizard level 10 SPWI001", FindLevel(ex, kWizard, 9) && Res(FindLevel(ex, kWizard, 9)->spells[0].raw) == "SPWI001");
    // 3. save: Append to what the engine marshals (the vanilla records), then load again: same extras back
    Check("save: Append true", Append(vanilla.data(), vanilla.size(), ex, o));
    Check("save: 17 engine records first, extras after", Read(o).levels.size() == 19 && Read(o).levels[16] == Read(vanilla).levels[16]
          && Read(o).levels[17] == "0/7 2,3" && Read(o).levels[18] == "1/9 1,1");
    Check("save: equipment / items / effects / header kept", SameTail(o, vanilla));
    Check("save: size", o.size() == vanilla.size() + 3 * kKnownSize + 2 * kLevelSize + 3 * kMemorizedSize);
    std::vector<std::uint8_t> t2;
    Extras ex2;
    Check("reload: Split true", Split(o.data(), o.size(), t2, ex2));
    Check("reload: engine view = vanilla", Read(t2) == Read(vanilla));
    bool same = ex2.known.size() == ex.known.size() && ex2.levels.size() == ex.levels.size();
    for (std::size_t i = 0; same && i < ex.known.size(); ++i)
        same = std::memcmp(ex.known[i].raw, ex2.known[i].raw, kKnownSize) == 0;
    for (std::size_t i = 0; same && i < ex.levels.size(); ++i) {
        same = std::memcmp(ex.levels[i].raw, ex2.levels[i].raw, 8) == 0 && ex.levels[i].spells.size() == ex2.levels[i].spells.size();
        for (std::size_t j = 0; same && j < ex.levels[i].spells.size(); ++j)
            same = std::memcmp(ex.levels[i].spells[j].raw, ex2.levels[i].spells[j].raw, kMemorizedSize) == 0;
    }
    Check("reload: extras byte-identical", same);
    std::vector<std::uint8_t> o2;
    Check("second save identical", Append(t2.data(), t2.size(), ex2, o2) && Read(o2) == Read(o) && SameTail(o2, o));

    // 4. empty spell sections (no known / memorization record at all) + extras only
    auto bare = MakeCre({}, {}, 0, 1);
    Extras only;
    only.known.push_back(MakeKnown("spwi001", kWizard, 9));
    Level l = MakeLevel(kWizard, 9, 1, 1);
    l.spells.push_back(MakeMemorized("SPWI001", 0));
    only.levels.push_back(l);
    Check("bare: Append true", Append(bare.data(), bare.size(), only, o));
    Check("bare: lowercase resref stored upper", Read(o).known.size() == 1 && Read(o).known[0] == "SPWI001/1/9");
    Check("bare: tail kept", SameTail(o, bare));
    Check("bare: round trip", Split(o.data(), o.size(), t, ex2 = Extras{}) && Read(t).known.empty() && Read(t).levels.empty() && ex2.levels.size() == 1);

    // 5. broken files: never touched
    auto broken = full;
    Wr32(broken.data(), kKnownCount, 100000);
    Check("broken known count: Split false", !Split(broken.data(), broken.size(), t, ex2 = Extras{}));
    Check("short file: Split false", !Split(full.data(), 100, t, ex2 = Extras{}));
    auto other = full;
    std::memcpy(other.data(), "CRE V9.0", 8);
    Check("other version: Split false", !Split(other.data(), other.size(), t, ex2 = Extras{}));
    // memorized index past the file: that spell is dropped, the rest kept
    auto badmem = full;
    const std::uint32_t lOff = Rd32(badmem.data(), kLevelOffset);
    Wr32(badmem.data(), lOff + 7 * kLevelSize + 12, 50);
    st = SplitStats{};
    Check("bad memorized count: loaded, extra spells dropped", Split(badmem.data(), badmem.size(), t, ex2 = Extras{}, &st) && st.badLevelSpells > 0);
    // a layout not like Marshal's (effects before the memorized records): Append refuses
    auto odd = vanilla;
    Wr32(odd.data(), kEffectsOffset, kHeaderSize);
    Check("odd layout: Append false", !Append(odd.data(), odd.size(), ex, o));
}

int RealFiles(const char* dir)
{
    DIR* d = opendir(dir);
    if (!d)
        return 0;
    int n = 0, withExtras = 0;
    while (dirent* e = readdir(d)) {
        std::string name = e->d_name;
        if (name.size() < 5)
            continue;
        std::string ext = name.substr(name.size() - 4);
        for (char& c : ext)
            c = static_cast<char>(c >= 'a' && c <= 'z' ? c - 32 : c);
        if (ext != ".CRE")
            continue;
        FILE* f = std::fopen((std::string(dir) + "/" + name).c_str(), "rb");
        if (!f)
            continue;
        std::vector<std::uint8_t> b;
        std::uint8_t buf[65536];
        std::size_t r;
        while ((r = std::fread(buf, 1, sizeof buf, f)) > 0)
            b.insert(b.end(), buf, buf + r);
        std::fclose(f);
        ++n;
        std::vector<std::uint8_t> t, o;
        Extras ex;
        SplitStats st;
        if (!Split(b.data(), b.size(), t, ex, &st))
            continue;
        ++withExtras;
        std::printf("  %s: %d known, %d levels, %d memorized past the engine's arrays\n", name.c_str(), st.known, st.levels, st.memorized);
        std::vector<std::uint8_t> t2;
        Extras ex2;
        const bool ok = Append(t.data(), t.size(), ex, o) && Split(o.data(), o.size(), t2, ex2) && ex2.known.size() == ex.known.size()
                        && ex2.levels.size() == ex.levels.size();
        Check((name + ": round trip").c_str(), ok);
    }
    closedir(d);
    std::printf("real files: %d CRE read, %d with extra records\n", n, withExtras);
    return n;
}

sl::CastCopy Copy(const char* res, std::uint16_t type, std::uint16_t level, std::uint16_t before, std::uint16_t after, bool shown)
{
    sl::CastCopy c;
    c.res = res;
    c.type = type;
    c.level = level;
    c.before = before;
    c.after = after;
    c.shown = shown;
    return c;
}

void Casting()
{
    Check("decode 2901", sl::DecodeSpellId(2901) == "SPWI901");
    Check("decode 1701", sl::DecodeSpellId(1701) == "SPPR701");
    Check("decode 4005", sl::DecodeSpellId(4005) == "SPCL005");
    Check("decode 7", sl::DecodeSpellId(7) == "MARW007");
    const std::uint8_t raw[10] = {'s', 'p', 'w', 'i', '9', '0', '1', 0, 'x', 'x'};
    Check("res upper", sl::ResUpper(raw) == "SPWI901");
    const std::uint8_t full[8] = {'a', 'b', 'c', 'd', 'e', 'f', 'g', 'h'};
    Check("res 8 chars", sl::ResUpper(full) == "ABCDEFGH");

    const bool none[3] = {false, false, false};
    const bool sorc[3] = {false, true, false};
    // prepared wizard: the shown copy lost its bit -> kept
    {
        std::vector<sl::CastCopy> c = {Copy("SPWI902", 1, 9, 1, 0, true), Copy("SPWI902", 1, 9, 1, 1, true),
                                       Copy("SPWI901", 1, 0, 1, 1, false)};
        const auto k = sl::ResolveCast("SPWI902", none, c);
        Check("prepared: shown copy used", k[0]);
    }
    // sorcerer casting a stored level-10 spell: real copies restored, level 10 copies pay, level 11 untouched
    {
        std::vector<sl::CastCopy> c = {Copy("SPWI902", 1, 9, 1, 0, true),  Copy("SPWI903", 1, 9, 1, 0, true),
                                       Copy("SPWIA01", 1, 10, 1, 0, true), Copy("SPWI901", 1, 0, 1, 0, false),
                                       Copy("SPWI909", 1, 0, 1, 0, false)};
        const auto k = sl::ResolveCast("SPWI902", sorc, c);
        Check("sorcerer stored: level 10 pays", k[0] && k[1]);
        Check("sorcerer stored: level 11 untouched", !k[2]);
        Check("sorcerer stored: engine copies restored", !k[3] && !k[4]);
    }
    // sorcerer casting an engine level-9 spell: shown copies untouched
    {
        std::vector<sl::CastCopy> c = {Copy("SPWI902", 1, 9, 1, 0, true), Copy("SPWI901", 1, 0, 1, 0, false)};
        const auto k = sl::ResolveCast("SPWI901", sorc, c);
        Check("sorcerer engine: shown untouched", !k[0]);
        Check("sorcerer engine: engine copy pays", k[1]);
    }
    // sorcerer: the same spell in both lists counts as the engine's
    {
        std::vector<sl::CastCopy> c = {Copy("SPWI902", 1, 9, 1, 0, true), Copy("SPWI902", 1, 0, 1, 0, false)};
        const auto k = sl::ResolveCast("SPWI902", sorc, c);
        Check("sorcerer both: engine pays", !k[0] && k[1]);
    }
    // a sorcerer's priest book (multiclass none) is prepared
    {
        std::vector<sl::CastCopy> c = {Copy("SPPR801", 0, 7, 1, 0, true)};
        const auto k = sl::ResolveCast("SPPR801", sorc, c);
        Check("sorcerer priest book prepared", k[0]);
    }
}

void SlotsAndHla()
{
    const sl::Table2da t = sl::Parse2da("2DA V1.0\r\n0\r\n        VALUE\r\nMODE    1\r\nslots   0\r\n");
    Check("2da mode", sl::CellInt(t.At("MODE", "VALUE")) == 1);
    Check("2da slots (row name case)", sl::CellInt(t.At("SLOTS", "VALUE"), 7) == 0);
    Check("2da missing cell", t.At("NOPE", "VALUE") == nullptr && sl::CellInt(nullptr, 3) == 3);
    const sl::Table2da lv = sl::Parse2da("2DA V1.0\n*\n MAX_PRIEST MAX_MAGE\nmodA 8 12\nmodB 9 *\n");
    Check("2da default", lv.def == "*");
    Check("2da star cell = fallback", sl::CellInt(lv.At("MODB", "MAX_MAGE"), -1) == -1);
    Check("2da not a 2da", sl::Parse2da("hello\nworld\n").cols.empty());

    std::uint8_t spl[0x40] = {'S', 'P', 'L', ' ', 'V', '1', ' ', ' '};
    std::uint16_t type = 99, idx = 99;
    sl::Wr16(spl, 0x1c, 1);
    sl::Wr32(spl, 0x34, 9);
    Check("HLA wizard 9 -> wizard 10", sl::HlaTarget(spl, sizeof(spl), type, idx) && type == sl::kWizard && idx == 9);
    sl::Wr16(spl, 0x1c, 2);
    sl::Wr32(spl, 0x34, 7);
    Check("HLA priest 7 -> priest 8", sl::HlaTarget(spl, sizeof(spl), type, idx) && type == sl::kPriest && idx == 7);
    sl::Wr32(spl, 0x34, 6);
    Check("priest 6 stays", !sl::HlaTarget(spl, sizeof(spl), type, idx));
    sl::Wr16(spl, 0x1c, 4);
    sl::Wr32(spl, 0x34, 9);
    Check("innate stays", !sl::HlaTarget(spl, sizeof(spl), type, idx));
    Check("short file", !sl::HlaTarget(spl, 0x20, type, idx));

    // MXSPLWIZ levels 17..23 (rows), columns 8 and 9: column 9 starts 2 rows after 8 -> column 10 = column 9 two rows down
    const std::vector<int> c8 = {1, 1, 2, 2, 3, 3, 3}, c9 = {0, 0, 1, 1, 2, 2, 3};
    const std::vector<int> c10 = sl::ContinueColumn(c8, c9);
    Check("continue column", c10 == std::vector<int>({0, 0, 0, 0, 1, 1, 2}));
    Check("continue column, no slot anywhere", sl::ContinueColumn({0, 0}, {0, 0}) == std::vector<int>({0, 0}));
}

void SlotBonuses()
{
    Check("protections: 9 kept, 10 and 99 clamped, 0 / 100 / 255 kept", !sl::ProtectionLevelClamped(9) &&
        sl::ProtectionLevelClamped(10) && sl::ProtectionLevelClamped(99) && !sl::ProtectionLevelClamped(0) &&
        !sl::ProtectionLevelClamped(100) && !sl::ProtectionLevelClamped(255));
    using E = sl::SlotEffect;
    auto run = [](std::uint16_t type, int idx, std::vector<E> fx, int base, int count) {
        sl::ApplySlotEffects(type, idx, fx, base, count);
        return std::make_pair(base, count);
    };
    const auto W = sl::kWizard, P = sl::kPriest;
    Check("op42 flags 0, amount 12 doubles wizard 10", run(W, 9, {{W, 12, 0}}, 2, 2) == std::make_pair(4, 4));
    Check("op42 flags 0, amount 9 leaves wizard 10", run(W, 9, {{W, 9, 0}}, 2, 2) == std::make_pair(2, 2));
    Check("op42 0x200 amount 10 doubles wizard 10", run(W, 9, {{W, 10, 0x200}}, 3, 3) == std::make_pair(6, 6));
    Check("op42 0x200 amount 11 leaves wizard 10", run(W, 9, {{W, 11, 0x200}}, 3, 3) == std::make_pair(3, 3));
    Check("op42 mask 0x80000200 +2 on wizard 10", run(W, 9, {{W, 2, 0x80000200u}}, 1, 1) == std::make_pair(3, 3));
    Check("op42 mask 0x300 +1 on wizard 10", run(W, 9, {{W, 1, 0x300}}, 1, 1) == std::make_pair(2, 2));
    Check("op42 mask, no slot = no bonus", run(W, 9, {{W, 2, 0x80000200u}}, 0, 0) == std::make_pair(0, 0));
    Check("op42 mask -1", run(W, 9, {{W, -1, 0x80000200u}}, 2, 2) == std::make_pair(1, 1));
    Check("op62 mask 0x80 +1 on priest 8", run(P, 7, {{P, 1, 0x80}}, 2, 2) == std::make_pair(3, 3));
    Check("op42 does not touch priest 8", run(P, 7, {{W, 1, 0x80}}, 2, 2) == std::make_pair(2, 2));
    Check("order: +1 then double", run(W, 9, {{W, 1, 0x80000200u}, {W, 10, 0x200}}, 1, 1) == std::make_pair(4, 4));
    Check("order: double then +1", run(W, 9, {{W, 10, 0x200}, {W, 1, 0x80000200u}}, 1, 1) == std::make_pair(3, 3));
}

} // namespace

int main(int argc, char** argv)
{
    Synthetic();
    Casting();
    SlotsAndHla();
    SlotBonuses();
    if (argc > 1)
        RealFiles(argv[1]);
    std::printf("%d checks, %d failed\n", g_checks, g_failed);
    return g_failed ? 1 : 0;
}
