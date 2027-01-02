// Host test of src/core/multiclass_logic.h (no game needed): cmake -DIEX_BUILD_TESTS=ON, ctest -R multiclass.
#include "multiclass_logic.h"
#include "splprot_class.h"

#include <cstdio>
#include <fstream>
#include <sstream>
#include <string>
#include <vector>

using namespace iex::multiclass;

static int g_failures = 0;

#define CHECK(cond)                                                                    \
    do {                                                                               \
        if (!(cond)) {                                                                 \
            std::printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #cond);                \
            ++g_failures;                                                              \
        }                                                                              \
    } while (0)

static Row MakeRow(std::initializer_list<std::uint8_t> subs, const char* name = "X")
{
    Row r;
    for (std::uint8_t s : subs)
        r.sub[r.count++] = s;
    std::snprintf(r.name, sizeof(r.name), "%s", name);
    return r;
}

struct FakeCells : Cells {
    std::vector<std::string> cols;
    std::vector<std::string> rows;
    std::vector<std::vector<std::string>> cells;
    const char* Cell(int c, int r) const override
    {
        return r < static_cast<int>(cells.size()) && c < static_cast<int>(cells[r].size()) ? cells[r][c].c_str() : "";
    }
    const char* ColumnName(int c) const override { return cols[c].c_str(); }
    const char* RowName(int r) const override { return rows[r].c_str(); }
    int Columns() const override { return static_cast<int>(cols.size()); }
    int Rows() const override { return static_cast<int>(rows.size()); }
};

static void TestIds()
{
    CHECK(!IsFreeId(21));
    CHECK(IsFreeId(22));
    CHECK(IsFreeId(100));
    CHECK(!IsFreeId(101));   // ANKHEG
    CHECK(!IsFreeId(202));   // MAGE_ALL
    CHECK(!IsFreeId(210));   // WIZARD_EYE / no toolbar
    CHECK(IsFreeId(213));    // TOWN_GUARD: used by nothing (scan_class_ids.py)
    CHECK(IsFreeId(113) && IsFreeId(150) && IsFreeId(176));
    CHECK(!IsFreeId(112) && !IsFreeId(151) && !IsFreeId(159) && !IsFreeId(132) && !IsFreeId(189));
    CHECK(IsFreeId(214));
    CHECK(IsFreeId(218));
    CHECK(!IsFreeId(219));
    CHECK(!IsFreeId(223));
    CHECK(IsFreeId(224));
    CHECK(IsFreeId(254));
    CHECK(!IsFreeId(255));
    int free = 0;
    for (unsigned id = 0; id < 256; ++id)
        free += IsFreeId(id) ? 1 : 0;
    CHECK(free == 124);
}

static void TestCheck()
{
    CHECK(Check(22, MakeRow({kFighter, kSorcerer})) == nullptr);
    CHECK(Check(22, MakeRow({kCleric, kBard, kMonk})) == nullptr);
    CHECK(Check(22, MakeRow({kMage, kBard})) == nullptr);          // both memorize: one book, like cleric/ranger
    CHECK(Check(22, MakeRow({kSorcerer, kBard})) != nullptr);
    CHECK(Check(22, MakeRow({kMage, kSorcerer})) != nullptr);
    CHECK(Check(22, MakeRow({kShaman, kRanger})) != nullptr);
    CHECK(Check(22, MakeRow({kShaman, kCleric})) != nullptr);
    CHECK(Check(22, MakeRow({kShaman, kFighter, kThief})) == nullptr);
    CHECK(Check(22, MakeRow({kFighter})) != nullptr);
    CHECK(Check(22, MakeRow({kFighter, kFighter})) != nullptr);
    CHECK(Check(22, MakeRow({kFighter, 7})) != nullptr);            // a multiclass is not a sub-class
    CHECK(Check(7, MakeRow({kFighter, kMage})) != nullptr);         // vanilla ID
    CHECK(Check(151, MakeRow({kFighter, kSorcerer})) != nullptr);   // creature ID
    CHECK(Check(0, MakeRow({kFighter, kPaladin})) == nullptr);      // no default ID; two warriors are fine
}

static void TestLevels()
{
    // Fighter / Sorcerer / Thief: levels 7, 6, 8; 90000 XP; +1 mage casting bonus.
    const Row r = MakeRow({kFighter, kSorcerer, kThief});
    Levels s;
    s.level[0] = 7;
    s.level[1] = 6;
    s.level[2] = 8;
    s.xp = 90000;
    s.bonusMage = 1;
    CHECK(Slot(r, kFighter) == 0 && Slot(r, kSorcerer) == 1 && Slot(r, kThief) == 2);
    CHECK(Slot(r, kMage) == 1);       // the wizard side asked as MAGE
    CHECK(Slot(r, kCleric) == 0);     // absent: LEVEL, as the engine
    CHECK(LevelOf(r, s, kThief) == 8);
    CHECK(AverageLevel(r, s) == 7);   // 21 / 3
    s.level[2] = 9;
    CHECK(AverageLevel(r, s) == 8);   // 22 / 3 rounded up
    CHECK(MaximumLevel(r, s) == 9);
    CHECK(XP(r, s) == 30000);
    CHECK(WarriorLevel(r, s) == 7);
    CHECK(WizardLevel(r, s) == 6);
    CHECK(RogueLevel(r, s) == 9);
    CHECK(PriestLevel(r, s) == 0);
    CHECK(ClassLevel(r, s, 1) == 6 && ClassLevel(r, s, 3) == 0 && ClassLevel(r, s, 4) == 9 && ClassLevel(r, s, 2) == 7);
    CHECK(WizardLevelCast(r, s) == 7);
    std::uint8_t cast = 0;
    CHECK(!PriestLevelCast(r, s, cast));
    CHECK(HalfCaster(r) == 0);

    // Paladin / Bard: no full priest, paladin rule left to the engine; bard casts at its level.
    const Row pb = MakeRow({kPaladin, kBard});
    Levels t;
    t.level[0] = 10;
    t.level[1] = 11;
    t.xp = 100001;
    CHECK(XP(pb, t) == 50000);
    CHECK(WarriorLevel(pb, t) == 10 && RogueLevel(pb, t) == 11 && WizardLevel(pb, t) == 0);
    CHECK(WizardLevelCast(pb, t) == 11);
    CHECK(!PriestLevelCast(pb, t, cast) && HalfCaster(pb) == kPaladin);
    CHECK(Slot(pb, kFighter) == 0);   // warrior side asked as FIGHTER
    CHECK(Slot(pb, kThief) == 1);     // rogue side asked as THIEF

    // Druid / Monk: priest cast level, monk counts as warrior and rogue.
    const Row dm = MakeRow({kDruid, kMonk});
    Levels u;
    u.level[0] = 5;
    u.level[1] = 4;
    u.bonusCleric = 2;
    CHECK(PriestLevelCast(dm, u, cast) && cast == 7);
    CHECK(WarriorLevel(dm, u) == 4 && RogueLevel(dm, u) == 4 && PriestLevel(dm, u) == 5);
    CHECK(Slot(dm, kCleric) == 0);
    CHECK(WizardLevelCast(dm, u) == 1);
}

static void TestLoad()
{
    FakeCells t;
    t.cols = {"CLASS", "SUB1", "SUB2", "SUB3"};
    t.rows = {"FIGHTER_SORCERER", "SORCERER_BARD", "CLERIC_BARD_MONK", "BAD_ID", "DUP", "SHORT", "FIGHTER_PALADIN",
              "SORCERER_FIGHTER"};
    t.cells = {
        {"22", "2", "19", "*"},
        {"23", "19", "5", "0"},
        {"24", "3", "5", "20"},
        {"151", "2", "19", "0"},
        {"22", "4", "19", "0"},
        {"25", "2", "", ""},
        {"*", "2", "6", "0"},
        {"26", "19", "2", "0"},
    };
    Table table;
    std::vector<std::string> refused;
    const LoadResult res = Load(t, table, [&](const char* row, const char*) { refused.push_back(row); });
    CHECK(res.added == 3);
    CHECK(res.refused == 5);
    CHECK(table.Size() == 3);
    const Row* fs = table.Find(22);
    CHECK(fs && fs->count == 2 && fs->sub[0] == kFighter && fs->sub[1] == kSorcerer &&
          std::string(fs->name) == "FIGHTER_SORCERER");
    const Row* cbm = table.Find(24);
    CHECK(cbm && cbm->count == 3 && cbm->sub[2] == kMonk);
    CHECK(!table.Find(23) && !table.Find(150) && !table.Find(25) && !table.Find(7));
    CHECK(refused.size() == 5 && refused[0] == "SORCERER_BARD" && refused[2] == "DUP" &&
          refused[4] == "SORCERER_FIGHTER");  // same sub-classes as FIGHTER_SORCERER
    // a row without a default ID has no ID until the game maps one
    const int fp = table.RowOf("fighter_paladin");
    CHECK(fp == 2 && table.IdOf(fp) == 0 && table.At(fp)->defaultId == 0);

    // per-game IDs: FIGHTER_PALADIN takes 22 in this game, FIGHTER_SORCERER loses it
    CHECK(table.Map(22, fp));
    CHECK(table.Find(22) == table.At(fp) && table.IdOf(0) == 0 && table.IdOf(fp) == 22);
    CHECK(!table.Map(151, fp) && !table.Map(22, 9));
    CHECK(table.Map(24, fp));   // a row has one ID: 22 is free again, CLERIC_BARD_MONK lost 24
    CHECK(!table.Find(22) && table.Find(24) == table.At(fp) && table.IdOf(1) == 0);
    CHECK(table.Map(22, 0) && table.Find(22) == table.At(0));
    table.ResetMap();
    CHECK(table.Find(22) == table.At(0) && table.Find(24) == table.At(1) && table.IdOf(fp) == 0);

    FakeCells noCols;
    noCols.cols = {"ID", "A", "B"};
    noCols.rows = {"X"};
    noCols.cells = {{"22", "2", "19"}};
    Table empty;
    CHECK(Load(noCols, empty, [](const char*, const char*) {}).added == 0 && empty.Size() == 0);
}

// The shipped table (weidu/IEX/multiclass/iexmulti.2da, tools/multiclass/gen_table.py): every row loads.
static void TestShippedTable(const char* path)
{
    std::ifstream in(path);
    CHECK(in.good());
    if (!in.good())
        return;
    std::string line;
    std::getline(in, line);  // 2DA V1.0
    std::getline(in, line);  // default
    FakeCells t;
    std::getline(in, line);
    {
        std::istringstream cols(line);
        std::string c;
        while (cols >> c)
            t.cols.push_back(c);
    }
    while (std::getline(in, line)) {
        std::istringstream words(line);
        std::string label, w;
        if (!(words >> label))
            continue;
        t.rows.push_back(label);
        t.cells.emplace_back();
        while (words >> w)
            t.cells.back().push_back(w);
    }
    Table table;
    int refused = 0;
    const LoadResult res = Load(t, table, [&](const char* row, const char* why) {
        std::printf("shipped row %s refused: %s\n", row, why);
        ++refused;
    });
    CHECK(refused == 0);
    CHECK(res.added == 157);
    int fixed = 0;
    for (int i = 0; i < table.Size(); ++i)
        fixed += table.At(i)->defaultId ? 1 : 0;
    CHECK(fixed == 124);
    const Row* fs = table.Find(23);
    CHECK(fs && std::string(fs->name) == "FIGHTER_SORCERER" && fs->sub[0] == kFighter && fs->sub[1] == kSorcerer);
}

// Sprite helpers, checked against the engine's own lists for classes 1-21 (a vanilla class as a Row of its
// sub-classes): OfType's group lists, GetSecretDoorDetection's masks
//
static void TestSprite()
{
    const std::vector<std::vector<std::uint8_t>> vanilla = {
        {}, {kMage}, {kFighter}, {kCleric}, {kThief}, {kBard}, {kPaladin}, {kFighter, kMage}, {kFighter, kCleric},
        {kFighter, kThief}, {kFighter, kMage, kThief}, {kDruid}, {kRanger}, {kMage, kThief}, {kCleric, kMage},
        {kCleric, kThief}, {kFighter, kDruid}, {kFighter, kMage, kCleric}, {kCleric, kRanger}, {kSorcerer}, {kMonk},
        {kShaman},
    };
    struct Group {
        std::uint8_t id;
        std::vector<int> members;
    };
    const Group groups[] = {
        {kMageAll, {1, 7, 10, 13, 14, 17, 19}}, {kFighterAll, {2, 7, 8, 9, 10, 16, 17, 20}},
        {kClericAll, {3, 8, 14, 15, 17, 18}}, {kThiefAll, {4, 9, 10, 13, 15}}, {kBardAll, {5}},
        {kPaladinAll, {6}}, {kDruidAll, {11, 16, 21}}, {kRangerAll, {12, 18}},
    };
    for (int id = 1; id <= 21; ++id) {
        Row r;
        for (std::uint8_t c : vanilla[id])
            r.sub[r.count++] = c;
        for (const Group& g : groups) {
            bool member = false;
            for (int m : g.members)
                member = member || m == id;
            CHECK(MatchesClassGroup(r, g.id) == member);
        }
        const DoorRow expect = ((1u << id) & 0x2759ccu) ? DoorRow::WarriorPriest
                               : ((1u << id) & 0x10a630u) ? DoorRow::Rogue
                                                          : DoorRow::Wizard;
        CHECK(SecretDoorRow(r) == expect);
    }
    // Single classes and other multiclasses never match a multiclass.
    CHECK(!MatchesClassGroup(MakeRow({kFighter, kSorcerer}), kMage));
    CHECK(!MatchesClassGroup(MakeRow({kFighter, kSorcerer}), 7));
    CHECK(MatchesClassGroup(MakeRow({kFighter, kSorcerer}), kMageAll));
    CHECK(MatchesClassGroup(MakeRow({kMonk, kMage}), kFighterAll));
    CHECK(!MatchesClassGroup(MakeRow({kPaladin, kMage}), kFighterAll));
    CHECK(MatchesClassGroup(MakeRow({kShaman, kThief}), kDruidAll));
    // Dialogue fallback (issue IEX #10, GAELAN.DLG 70): a single class or an engine multiclass by the parts.
    CHECK(MatchesClassByParts(MakeRow({kFighter, kSorcerer}), kFighter));
    CHECK(MatchesClassByParts(MakeRow({kFighter, kSorcerer}), kMage));        // MAGE takes a sorcerer part
    CHECK(MatchesClassByParts(MakeRow({kFighter, kSorcerer}), kSorcerer));
    CHECK(MatchesClassByParts(MakeRow({kFighter, kSorcerer}), 7));            // FIGHTER_MAGE, the sorcerer as mage
    CHECK(!MatchesClassByParts(MakeRow({kFighter, kSorcerer}), kThief));
    CHECK(!MatchesClassByParts(MakeRow({kFighter, kSorcerer}), 9));
    CHECK(MatchesClassByParts(MakeRow({kMonk, kThief}), kFighter));          // FIGHTER takes a monk part
    CHECK(MatchesClassByParts(MakeRow({kMonk, kThief}), 9));                 // FIGHTER_THIEF, the monk as fighter
    CHECK(!MatchesClassByParts(MakeRow({kMonk, kMage}), 9));
    CHECK(MatchesClassByParts(MakeRow({kShaman, kRanger}), kDruid));
    CHECK(MatchesClassByParts(MakeRow({kCleric, kRanger, kThief}), 18));     // CLERIC_RANGER
    CHECK(MatchesClassByParts(MakeRow({kFighter, kMage, kCleric}), 17));
    CHECK(MatchesClassByParts(MakeRow({kPaladin, kMage}), kPaladin));
    CHECK(!MatchesClassByParts(MakeRow({kPaladin, kMage}), kFighter));       // as the engine: a paladin is no FIGHTER
    CHECK(!MatchesClassByParts(MakeRow({kFighter, kSorcerer}), kMageAll));   // groups stay MatchesClassGroup's
    CHECK(!MatchesClassByParts(MakeRow({kFighter, kSorcerer}), 30));         // another IEX class never
    CHECK(SecretDoorRow(MakeRow({kPaladin, kRanger})) == DoorRow::WarriorPriest);
    CHECK(SecretDoorRow(MakeRow({kMage, kSorcerer})) == DoorRow::Wizard);
    CHECK(SecretDoorRow(MakeRow({kRanger, kMonk})) == DoorRow::Rogue);
    CHECK(SecretDoorChance(DoorRow::Wizard, 15) == 15);
    CHECK(SecretDoorChance(DoorRow::WarriorPriest, 25) == 30 && SecretDoorChance(DoorRow::WarriorPriest, 5) == 10);
    CHECK(SecretDoorChance(DoorRow::Rogue, 15) == 25 && SecretDoorChance(DoorRow::Rogue, 10) == 20);
    CHECK(SecretDoorChance(DoorRow::Rogue, 100) == 100);

    const std::uint8_t level[] = {5, 7, 7};
    const std::uint32_t remaining[] = {300, 300, 900};
    ExperiencePick p = PickExperience(3, level, remaining);
    CHECK(p.highest == 1 && p.nearest == 1);  // first highest level, last of the least remaining
    const std::uint32_t negative[] = {100, 0xfffffff0u, 50};  // XP above the next level: huge as DWORD
    p = PickExperience(3, level, negative);
    CHECK(p.nearest == 2);
    const std::uint8_t zero[] = {0, 0};
    p = PickExperience(2, zero, remaining);
    CHECK(p.highest == 0 && p.nearest == 1);
}

// multiclass_rules.cpp: the engine's 12 multiclasses must come out as the engine hardcodes them.
static void TestRules()
{
    // GetHPCONBonus WARRIOR column.
    CHECK(UsesWarriorConColumn(MakeRow({kFighter, kMage})));
    CHECK(UsesWarriorConColumn(MakeRow({kCleric, kRanger})));
    CHECK(!UsesWarriorConColumn(MakeRow({kCleric, kMage})));
    CHECK(!UsesWarriorConColumn(MakeRow({kMonk, kThief})));
    CHECK(UsesWarriorConColumn(MakeRow({kPaladin, kCleric})));
    // Hit-dice cap: 10 only for M/T among the engine's multis.
    CHECK(HitDiceCap(MakeRow({kMage, kThief})) == 10);
    CHECK(HitDiceCap(MakeRow({kFighter, kMage, kThief})) == 9);
    CHECK(HitDiceCap(MakeRow({kFighter, kThief})) == 9);
    CHECK(HitDiceCap(MakeRow({kCleric, kThief})) == 9);
    CHECK(HitDiceCap(MakeRow({kSorcerer, kThief})) == 10);
    CHECK(HitDiceCap(MakeRow({kBard, kMage})) == 10);
    CHECK(HitDiceCap(MakeRow({kMonk, kMage})) == 9);
    // Proficiency / animation part.
    CHECK(LeadingSub(MakeRow({kFighter, kMage})) == kFighter);
    CHECK(LeadingSub(MakeRow({kFighter, kMage, kCleric})) == kFighter);
    CHECK(LeadingSub(MakeRow({kCleric, kRanger})) == kRanger);
    CHECK(LeadingSub(MakeRow({kMage, kThief})) == kThief);
    CHECK(LeadingSub(MakeRow({kCleric, kMage})) == kCleric);
    CHECK(LeadingSub(MakeRow({kCleric, kThief})) == kCleric);
    CHECK(LeadingSub(MakeRow({kSorcerer, kDruid})) == kDruid);
    CHECK(LeadingSub(MakeRow({kMonk, kMage})) == kMonk);
    CHECK(LeadingSub(MakeRow({kMonk, kPaladin})) == kMonk);
    CHECK(LeadingSub(MakeRow({kBard, kSorcerer})) == kBard);
    // Level-up abilities: FIRST_LEVEL 1, RATE 0.5, no change level.
    {
        LevelUpPart p[2];
        p[0].firstLevel = 1; p[0].rate = 0.5f; p[0].changeLevel = 0xffffffffu; p[0].oldLevel = 0; p[0].newLevel = 3;
        p[1].firstLevel = 4; p[1].rate = 1.0f; p[1].changeLevel = 6; p[1].newRate = 2.0f; p[1].oldLevel = 5;
        p[1].newLevel = 7;
        // part 0: (3 + 1 - 1) * 0.5 = 1; part 1: (7 - 5) * 1 = 2, + (7 + 1 - 6) * (2 - 1) = 2.
        CHECK(LevelUpAbilities(p, 2) == 5);
        p[1].newRate = 30.0f;
        CHECK(LevelUpAbilities(p, 2) == kMaxLevelUpAbilities);
        LevelUpPart never;  // unreadable row
        never.firstLevel = never.changeLevel = 0xffffffffu;
        never.newLevel = 40;
        CHECK(LevelUpAbilities(&never, 1) == 0);
        const std::uint32_t lv[3] = {18, 14, 1};
        CHECK(LevelUpFlags(MakeRow({kMage, kCleric}), lv) == 0x31);
        CHECK(LevelUpFlags(MakeRow({kSorcerer, kShaman}), lv) == 0x31);
        CHECK(LevelUpFlags(MakeRow({kFighter, kDruid}), lv) == 0x11);
        const std::uint32_t low[3] = {17, 13, 30};
        CHECK(LevelUpFlags(MakeRow({kSorcerer, kShaman, kBard}), low) == 0x01);
    }
    // Missing LUNUMAB MULTI rows: BG2EE XPLEVEL.2DA rows; the engine's ten rows are reproduced.
    {
        const std::int64_t fighter[] = {0, 2000, 4000, 8000, 16000, 32000, 64000, 125000, 250000, 500000, 750000,
                                        1000000, 1250000, 1500000, 1750000, 2000000, 2250000, 2500000, 2750000,
                                        3000000, 3250000, 3500000, 3750000, 4000000, 4250000, 4500000, 4750000,
                                        5000000, 5250000, 5500000, 5750000, 6000000, 6250000, 6500000, 6750000,
                                        7000000, 7250000, 7500000, 7750000, 8000000};
        const std::int64_t thief[] = {0, 1250, 2500, 5000, 10000, 20000, 40000, 70000, 110000, 160000, 220000,
                                      440000, 660000, 880000, 1100000, 1320000, 1540000, 1760000, 1980000, 2200000,
                                      2420000, 2640000, 2860000, 3080000, 3300000, 3520000, 3740000, 3960000,
                                      4180000, 4400000, 4620000, 4840000, 5060000, 5280000, 5500000, 5720000,
                                      5940000, 6160000, 6380000, 8000000};
        CHECK(DerivedFirstLevel(fighter, 40, 20, 2) == 14);  // MULTI2FIGHTER
        CHECK(DerivedFirstLevel(fighter, 40, 20, 3) == 12);  // MULTI3FIGHTER
        CHECK(DerivedFirstLevel(thief, 40, 24, 2) == 17);    // MULTI2THIEF
        CHECK(DerivedFirstLevel(thief, 40, 24, 3) == 15);    // MULTI3THIEF (1,026,667 XP)
        CHECK(DerivedFirstLevel(thief, 40, 24, 1) == 24);
        CHECK(DerivedFirstLevel(thief, 40, 0, 2) == 0);
        CHECK(DerivedFirstLevel(thief, 40, 41, 2) == 0);
        CHECK(DerivedFirstLevel(thief, 0, 24, 2) == 0);
    }
    // Merged level-up ability lists: spell rows gated like LUFM0 / LUFC0.
    {
        CHECK(MultiAbilityMinLevel(kMage, "GA_SPWI920", 1) == 32);
        CHECK(MultiAbilityMinLevel(kSorcerer, "ga_spwi925", 1) == 32);
        CHECK(MultiAbilityMinLevel(kMage, "AP_SPCL928", 1) == 1);
        CHECK(MultiAbilityMinLevel(kCleric, "GA_SPPR721", 1) == 16);
        CHECK(MultiAbilityMinLevel(kShaman, "GA_SPPR751", 1) == 16);
        CHECK(MultiAbilityMinLevel(kShaman, "GA_SPCL940", 1) == 1);
        CHECK(MultiAbilityMinLevel(kDruid, "GA_SPPR731", 40) == 40);
        CHECK(MultiAbilityMinLevel(kFighter, "GA_SPWI920", 1) == 1);
        CHECK(MultiAbilityMinLevel(kBard, "GA_SPWI920", 1) == 1);
        CHECK(MultiAbilityMinLevel(kMage, "GA_SP", 1) == 1);
        CHECK(MultiAbilityMinLevel(kMage, nullptr, 3) == 3);
        CHECK(SameAbility("GA_SPCL900", "ga_spcl900"));
        CHECK(!SameAbility("GA_SPCL900", "GA_SPCL9001"));
        CHECK(!SameAbility("GA_SPCL900", nullptr));
    }
    // Hit points: new character at level 1 (averaged, divisor 1), new character above 1, level-up.
    {
        const Row r = MakeRow({kFighter, kMage, kThief});
        int marks = 0;
        auto roll = [](std::uint8_t sub, bool first, int divisor) { return (first ? 100 : sub * 12) / divisor; };
        // (24 + 12 + 48) / 3 = 28
        CHECK(MultiHitPoints(r, true, 1, roll, [&] { ++marks; }) == 28);
        CHECK(marks == 0);
        // first levels (300 / 3 = 100) + (8 + 4 + 16) = 128
        CHECK(MultiHitPoints(r, true, 3, roll, [&] { ++marks; }) == 128);
        CHECK(marks == 1);
        CHECK(MultiHitPoints(r, false, 3, roll, [&] { ++marks; }) == 28);
        CHECK(marks == 1);
    }
    // CON bonus total: levels 10 + 10 capped at 9 * 2 = 18, * 2 / 2.
    {
        Levels s;
        s.level[0] = 10;
        s.level[1] = 10;
        CHECK(ConBonusTotal(MakeRow({kFighter, kMage}), s, 2) == 18);
        CHECK(ConBonusTotal(MakeRow({kMage, kThief}), s, 2) == 20);
        s.level[1] = 3;
        CHECK(ConBonusTotal(MakeRow({kFighter, kMage}), s, 3) == 19);  // 13 * 3 / 2
    }
}

// WEAPPROF.2DA of BG2EE 2.7.3 (read on the test install): the rule rebuilds the engine's own multiclass columns from
// their parts' columns. Columns: MAGE FIGHTER CLERIC THIEF BARD PALADIN DRUID RANGER, then the 10 multiclasses
// FM FC FT FMT MT CM CT FD FMC CR.
static void TestWeapons()
{
    struct R { int single[8]; int multi[10]; };
    const R rows[] = {
        {{0, 5, 0, 0, 1, 2, 0, 2}, {2, 0, 2, 2, 0, 0, 0, 0, 0, 0}},  // LARGE_SWORD
        {{1, 5, 0, 1, 1, 2, 0, 2}, {2, 0, 2, 2, 1, 0, 0, 0, 0, 0}},  // SMALL_SWORD
        {{1, 5, 1, 1, 1, 2, 1, 2}, {2, 2, 2, 2, 1, 1, 1, 2, 2, 2}},  // BLUNT
        {{0, 5, 0, 1, 1, 2, 0, 2}, {2, 0, 2, 2, 1, 0, 0, 0, 0, 0}},  // LONGSWORD
        {{1, 5, 0, 1, 1, 2, 1, 2}, {2, 0, 2, 2, 1, 0, 0, 2, 0, 0}},  // DAGGER
        {{0, 5, 1, 0, 1, 2, 0, 2}, {2, 2, 2, 2, 0, 1, 1, 0, 2, 2}},  // WARHAMMER
        {{0, 2, 1, 1, 1, 2, 1, 2}, {2, 2, 2, 2, 1, 1, 1, 2, 2, 2}},  // 2HANDED
        {{0, 3, 1, 1, 1, 3, 1, 3}, {3, 3, 3, 3, 1, 1, 1, 3, 3, 3}},  // 2WEAPON
    };
    auto col = [](std::uint8_t c) {
        switch (c) {
        case kMage: return 0; case kFighter: return 1; case kCleric: return 2; case kThief: return 3;
        case kBard: return 4; case kPaladin: return 5; case kDruid: return 6; default: return 7;
        }
    };
    const Row multis[] = {
        MakeRow({kFighter, kMage}), MakeRow({kFighter, kCleric}), MakeRow({kFighter, kThief}),
        MakeRow({kFighter, kMage, kThief}), MakeRow({kMage, kThief}), MakeRow({kCleric, kMage}),
        MakeRow({kCleric, kThief}), MakeRow({kFighter, kDruid}), MakeRow({kFighter, kMage, kCleric}),
        MakeRow({kCleric, kRanger})};
    for (const R& w : rows) {
        for (std::size_t m = 0; m < 10; ++m) {
            const Row& r = multis[m];
            int parts[3] = {};
            for (int i = 0; i < r.count; ++i)
                parts[i] = w.single[col(r.sub[i])];
            CHECK(WeaponProficiency(r, parts, w.multi, false) == w.multi[m]);
        }
        // best of the parts: fighter/cleric gets the fighter's 5 stars in large swords
        int fc[3] = {w.single[1], w.single[2]};
        CHECK(WeaponProficiency(MakeRow({kFighter, kCleric}), fc, w.multi, true) == (fc[0] > fc[1] ? fc[0] : fc[1]));
    }
}

// Virtual class rows: each rule gives back the engine's multiclass rows of BG2EE 2.7.3 from their parts' rows.
static std::string Combine(CellRule rule, std::initializer_list<const char*> cells, const char* def = "0")
{
    const char* c[3] = {};
    int n = 0;
    for (const char* x : cells)
        c[n++] = x;
    char out[32];
    return CombineCells(rule, c, n, def, out, sizeof(out)) ? std::string(out) : std::string("<default>");
}

static void TestTables()
{
    CHECK(Combine(CellRule::Max, {nullptr, "40"}) == "40");          // THIEFSKL FIGHTER_THIEF START_POINTS
    CHECK(Combine(CellRule::Max, {nullptr, nullptr}) == "<default>");
    CHECK(Combine(CellRule::Min, {"4", "2"}) == "2");                // NUMWSLOT FIGHTER_MAGE
    CHECK(Combine(CellRule::Min, {"2", "3"}) == "2");                // NUMWSLOT CLERIC_RANGER
    CHECK(Combine(CellRule::Min, {"1", "0"}) == "0");                // ALIGNMNT FIGHTER_DRUID C_G
    CHECK(Combine(CellRule::Max, {"9", "12"}) == "12");              // ABCLASRQ FIGHTER_DRUID MIN_WIS
    CHECK(Combine(CellRule::Min, {"2", "5"}) == "2");                // CLSWPBON FIGHTER_MAGE ZERO_SKILL_THAC0
    CHECK(Combine(CellRule::Min, {"3", "5"}) == "3");                // CLSWPBON CLERIC_MAGE
    CHECK(Combine(CellRule::Min, {"1", "0", nullptr}, "1") == "0");  // FALLEN: a BLACKGUARD part never falls
    CHECK(Combine(CellRule::Sum, {"-2", "0"}) == "-2");              // ABCLSMOD BEAST_FRIEND part
    CHECK(Combine(CellRule::Min, {"*", "*"}, "*") == "0");           // CLASTHAC: "*" reads as 0
    CHECK(Combine(CellRule::First, {nullptr, "*", "Th0"}) == "Th0"); // LUABBR
    CHECK(Combine(CellRule::Max, {"15", "100"}) == "100");
    // STRTGOLD (SIDES ROLLS MODIFIER MULTIPLIER): FIGHTER > CLERIC > THIEF > MAGE, as FIGHTER_MAGE = FIGHTER,
    // MAGE_THIEF = THIEF, CLERIC_THIEF = CLERIC, CLERIC_RANGER = RANGER.
    const long fighter = StartingGold2(4, 5, 0, 10), mage = StartingGold2(4, 1, 1, 10);
    const long cleric = StartingGold2(6, 3, 0, 10), thief = StartingGold2(6, 2, 0, 10);
    CHECK(fighter > cleric && cleric > thief && thief > mage);
    CHECK(MadeOfParts(kVanillaMultiParts[2], MakeRow({kFighter, kThief, kDruid})));   // FIGHTER_THIEF
    CHECK(!MadeOfParts(kVanillaMultiParts[3], MakeRow({kFighter, kThief, kDruid})));  // FIGHTER_MAGE_THIEF
}

static void TestXPCap()
{
    const char* const p3[] = {"8000000", "8000000", "8000000"};
    const char* const none[] = {nullptr, nullptr, nullptr};
    const char* const low[] = {"8000000", "3000000"};
    const char* const bad[] = {"8000000", "x"};
    // BG2EE / EET (default 2950000, every class row 8000000, EXPERIENCE_CAP 8000000): an IEX class read the
    // default (2950000 = 983333 per class for three parts); now its parts' rows, as the engine's FIGHTER_MAGE_THIEF.
    CHECK(XPCapOf(nullptr, p3, 3, "2950000", 8000000u) == 8000000u);
    CHECK(XPCapOf(nullptr, p3, 2, "2950000", 8000000u) == 8000000u);
    CHECK(XPCapOf(nullptr, p3, 3, "2950000", 8000000u) / 3 == 2666666u);
    // BGEE + SoD (default 89000, rows 500000) with the BG1 campaign cap (161000) and the SoD one (500000).
    const char* const sod[] = {"500000", "500000"};
    CHECK(XPCapOf(nullptr, sod, 2, "89000", 161000u) == 161000u);
    CHECK(XPCapOf(nullptr, sod, 2, "89000", 500000u) == 500000u);
    // Parts without a row read the default, as the engine's single classes do.
    CHECK(XPCapOf(nullptr, none, 3, "2950000", 8000000u) == 2950000u);
    // A mod's row for the IEX class wins; a mod lowering one class lowers the class (lowest part).
    CHECK(XPCapOf("4000000", p3, 3, "2950000", 8000000u) == 4000000u);
    CHECK(XPCapOf(nullptr, low, 2, "2950000", 8000000u) == 3000000u);
    // Never above the engine's cap; "-1" (no cap of its own) and cells that are not numbers give the engine's cap.
    CHECK(XPCapOf("9000000", p3, 3, "2950000", 8000000u) == 8000000u);
    CHECK(XPCapOf("-1", p3, 3, "2950000", 8000000u) == 8000000u);
    CHECK(XPCapOf(nullptr, bad, 2, "2950000", 8000000u) == 8000000u);
    CHECK(XPCapOf("*", p3, 3, "2950000", 8000000u) == 8000000u);
}

static void TestRemoveAbilities()
{
    std::uint8_t live = 0, next = 0;
    const std::uint8_t a[] = {kFighter, kDruid, kMage};  // fighter -> DRUID_MAGE: keep both books
    RemoveAbilitiesPair(a, 3, live, next);
    CHECK(live == kMage && next == kCleric);
    const std::uint8_t b[] = {kFighter, kMage, kDruid};  // FIGHTER_MAGE -> druid
    RemoveAbilitiesPair(b, 3, live, next);
    CHECK(live == kMage && next == kCleric);
    const std::uint8_t c[] = {kFighter, kCleric, kRanger};  // racial enemy kept
    RemoveAbilitiesPair(c, 3, live, next);
    CHECK(live == kRanger && next == kRanger);
    const std::uint8_t d[] = {kThief, kMage, kCleric};  // three needs, no ranger
    RemoveAbilitiesPair(d, 3, live, next);
    CHECK(live == kRanger && next == kMage);
    const std::uint8_t e[] = {kFighter, kPaladin, kMonk};
    RemoveAbilitiesPair(e, 3, live, next);
    CHECK(live == kCleric && next == kThief);
    const std::uint8_t f[] = {kFighter};
    RemoveAbilitiesPair(f, 1, live, next);
    CHECK(live == kFighter && next == kFighter);
}

// Class IDs held by another mod's classes in CLASS.IDS (Skills and Abilities' sorcerer multiclasses use 22-26).
static void TestClaims()
{
    Table t;
    Row a = MakeRow({kFighter, kShaman}, "FIGHTER_SHAMAN");
    a.defaultId = 22;
    Row b = MakeRow({kFighter, kSorcerer}, "FIGHTER_SORCERER");
    b.defaultId = 23;
    Row c = MakeRow({kFighter, kMonk}, "FIGHTER_MONK");
    c.defaultId = 24;
    CHECK(t.Add(a) && t.Add(b) && t.Add(c));
    const char ids[] =
        "IDS V1.0\r\n0 NO_CLASS\n2 FIGHTER\n22 FIGHTER_SHAMAN\n0x17 OTHER_FIGHTER_SORCERER\n"
        "  113   DRIZZT\n150 OTHERMOD_SLIME\n24\nbad line\n";
    std::vector<unsigned> seen;
    const int n = ClaimForeignIds(ids, sizeof(ids) - 1, t, [&](unsigned id, const char*) { seen.push_back(id); });
    CHECK(n == 2);
    CHECK(seen.size() == 2 && seen[0] == 23 && seen[1] == 150);
    CHECK(t.Taken(23) && t.Taken(150) && !t.Taken(22) && !t.Taken(113) && !t.Taken(2));
    CHECK(t.Find(22) && t.Find(24) && !t.Find(23));
    CHECK(t.IdOf(t.RowOf("FIGHTER_SORCERER")) == 0);
    CHECK(!t.Map(23, t.RowOf("FIGHTER_SORCERER")));
    CHECK(t.Map(150, t.RowOf("FIGHTER_SORCERER")) == false);
    CHECK(t.Map(30, t.RowOf("FIGHTER_SORCERER")) && t.Find(30));
    t.ResetMap();
    CHECK(!t.Find(23) && t.Find(22) && t.IdOf(t.RowOf("FIGHTER_SORCERER")) == 0);
    t.Clear();
    CHECK(!t.Taken(23));
}

// A spell of one ability with the given opcode 326 effects {param1, param2, resource}.
static std::vector<std::uint8_t> MakeSpell(const std::vector<std::pair<ClassListEntry, std::string>>& effects)
{
    std::vector<std::uint8_t> d(0x72 + 0x28 + effects.size() * 0x30);
    const auto put = [&](std::size_t at, std::uint32_t v, int n) { std::memcpy(&d[at], &v, n); };
    std::memcpy(d.data(), "SPL V1  ", 8);
    put(0x64, 0x72, 4), put(0x68, 1, 2), put(0x6a, 0x72 + 0x28, 4);
    put(0x72 + 0x1e, static_cast<std::uint32_t>(effects.size()), 2);
    for (std::size_t i = 0; i < effects.size(); ++i) {
        const std::size_t at = 0x72 + 0x28 + i * 0x30;
        put(at, 326, 2), put(at + 4, effects[i].first.param1, 4), put(at + 8, effects[i].first.param2, 4);
        std::memcpy(&d[at + 0x14], effects[i].second.data(), effects[i].second.size());
    }
    return d;
}

// How many times the list gives `res` to a class made of `parts` (every effect of the spell is applied in turn).
static int Gives(const std::vector<SplprotRow>& rows, const std::vector<std::uint8_t>& spell, const char* name,
                 std::initializer_list<std::uint8_t> parts, bool additive)
{
    std::uint8_t res[8] = {};
    std::memcpy(res, name, std::strlen(name));
    const auto engine = [](int) { return false; };
    int given = 0;
    const auto count = (spell.size() - 0x9a) / 0x30;
    for (std::size_t n = 0; n < count; ++n) {
        const std::uint8_t* e = &spell[0x9a + n * 0x30];
        if (std::memcmp(e + 0x14, res, 8) != 0)
            continue;
        std::int32_t p1, p2;
        std::memcpy(&p1, e + 4, 4), std::memcpy(&p2, e + 8, 4);
        const auto list = ClassListOf(spell.data(), spell.size(), p1, p2, res);
        bool self[3] = {}, any[3] = {}, multi = false;
        int i = 0;
        for (const auto& l : list)
            multi = multi || IsEngineMulticlass(l.param1);
        for (std::uint8_t c : parts) {
            self[i] = MatchesAsClass(rows, p2, p1, c, engine);
            for (const auto& l : list)
                any[i] = any[i] || MatchesAsClass(rows, l.param2, l.param1, c, engine);
            ++i;
        }
        given += ClassListGives(i, self, any, additive, multi);
    }
    return given;
}

static void TestClassLists()
{
    const char text[] = "2DA V1.0\r\n*\r\n  STAT VALUE RELATION\r\n0_ANY 0 0 4\r\n\r\n1_CLASS 0x10d -1 1\r\n"
                        "2_NOT 0x10D -1 5\n3_KIT 152 -1 1\n4_NOR 0x104 2 3\n5_ALL 0x10d 203 1\n6_MAGE 269 1 1";
    const auto rows = ParseSplprot(text, sizeof(text) - 1);
    CHECK(rows.size() == 7 && rows[1].stat == kSplprotClass && rows[1].value == -1 && rows[6].value == 1);
    CHECK(TestsEngineClass(rows, 1, 6) && TestsEngineClass(rows, 4, 6) && TestsEngineClass(rows, 6, 0));
    CHECK(!TestsEngineClass(rows, 0, 6) && !TestsEngineClass(rows, 3, 6) && !TestsEngineClass(rows, 5, 6));
    CHECK(!TestsEngineClass(rows, 1, 254) && !TestsEngineClass(rows, 99, 6) && !TestsEngineClass(rows, -1, 6));
    // row 4 = class is param1 and not row 3
    CHECK(MatchesAsClass(rows, 4, 6, 6, [](int) { return false; }));
    CHECK(!MatchesAsClass(rows, 4, 6, 6, [](int) { return true; }));
    CHECK(!MatchesAsClass(rows, 4, 6, 2, [](int) { return false; }));
    const unsigned char encrypted[] = {0xFF, 0xFF, 1, 2};
    CHECK(ParseSplprot(reinterpret_cast<const char*>(encrypted), 4).empty());

    // as the Kitpack's C0PR#CL: long sword for fighters, paladins and F/M, mace for clerics too
    const auto spell = MakeSpell({{{2, 1}, "C0PR#90"}, {{6, 1}, "C0PR#90"}, {{7, 1}, "C0PR#90"}, {{2, 1}, "C0PR#101"},
                                  {{3, 1}, "C0PR#101"}, {{8, 1}, "C0PR#101"}, {{6, 1}, "C0PR#MF1"}});
    CHECK(Gives(rows, spell, "C0PR#90", {kFighter, kPaladin}, false) == 1);
    CHECK(Gives(rows, spell, "C0PR#90", {kFighter, kCleric, kSorcerer}, false) == 0);
    CHECK(Gives(rows, spell, "C0PR#101", {kFighter, kCleric}, false) == 1);
    CHECK(Gives(rows, spell, "C0PR#90", {kFighter, kSorcerer}, false) == 0);
    CHECK(Gives(rows, spell, "C0PR#90", {kFighter, kSorcerer}, true) == 1);
    CHECK(Gives(rows, spell, "C0PR#90", {kSorcerer, kPaladin}, true) == 1);
    CHECK(Gives(rows, spell, "C0PR#90", {kFighter, kPaladin}, true) == 1);
    CHECK(Gives(rows, spell, "C0PR#90", {kDruid, kSorcerer}, true) == 0);
    // a list of single classes (here a restriction) is not widened
    CHECK(Gives(rows, spell, "C0PR#MF1", {kFighter, kPaladin}, true) == 0);
    CHECK(Gives(rows, spell, "C0PR#MF1", {kFighter, kPaladin}, false) == 0);
    std::uint8_t lower[8] = {'c', '0', 'p', 'r', '#', '9', '0', 0};
    CHECK(ClassListOf(spell.data(), spell.size(), 2, 1, lower).size() == 3);
    CHECK(ClassListOf(spell.data(), spell.size(), 5, 1, lower).empty());
    CHECK(ClassListOf(spell.data(), 0x60, 2, 1, lower).empty());
}

int main(int argc, char** argv)
{
    if (argc > 1)
        TestShippedTable(argv[1]);
    TestIds();
    TestCheck();
    TestLevels();
    TestLoad();
    TestSprite();
    TestRules();
    TestWeapons();
    TestTables();
    TestXPCap();
    TestRemoveAbilities();
    TestClaims();
    TestClassLists();
    // kit mask of a creature with kits per part: a specialist school drops the true class bit of another part's kit
    CHECK(CombinedKitMask(0x400 | 0x4000) == 0x400);      // Illusionist + Shadowdancer
    CHECK(CombinedKitMask(0x80000000u | 0x4000) == 0x80000000u);  // Wild Mage + cleric of Tempus
    CHECK(CombinedKitMask(0x4000) == 0x4000);             // no wizard school: unchanged
    CHECK(CombinedKitMask(0x01000000 | 0x4000) == 0x01004000);  // Talos + Shadowdancer: unchanged
    CHECK(CombinedKitMask(0x400 | 0x01000000) == 0x01000400);
    CHECK(ProfSlotsFormula(1, 3, 0, 1) == 1);
    CHECK(ProfSlotsFormula(1, 3, 2, 3) == 1);
    CHECK(ProfSlotsFormula(1, 3, 3, 5) == 0);
    CHECK(ProfSlotsFormula(4, 4, 0, 1) == 4);
    CHECK(ProfSlotsFormula(4, 0, 2, 3) == 0);
    if (g_failures) {
        std::printf("%d failure(s)\n", g_failures);
        return 1;
    }
    std::printf("multiclass logic: all tests passed\n");
    return 0;
}
