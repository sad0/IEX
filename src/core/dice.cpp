// See dice.h. Engine evidence (our own reverse engineering of the game binaries): the five saving throw rolls are
// rolled once per AI round (m_saveVSDeathRoll..m_saveVSSpellRoll, 1..20) and every effect the sprite receives that round
// checks against them (CGameSprite::AddEffect -> CGameEffect::CheckAdd -> CheckSave; bit 7 marks the roll used).
// IEX keeps that rule: advantage applies to the round's roll, so all effects of one spell still share it.
#include "dice.h"

#include "dice_rules.h"
#include "engine_types.h"
#include "hook_points.h"
#include "log.h"
#include "lua_api.h"
#include "lua_objects.h"
#include "opcodes.h"

#include <algorithm>
#include <array>
#include <cstring>
#include <functional>
#include <random>
#include <unordered_map>
#include <vector>

namespace iex {

namespace {

using Word = std::uintptr_t;

constexpr const char* kStatNames[static_cast<int>(DiceStat::Count)] = {
    "IEX_ATTACK_ADVANTAGE", "IEX_ATTACK_DISADVANTAGE", "IEX_DEFENSE_DISADVANTAGE", "IEX_SAVE_ADVANTAGE",
    "IEX_SAVE_DISADVANTAGE", "IEX_ATTACK_BONUS_DIE", "IEX_SAVE_BONUS_DIE"};
int g_statIds[static_cast<int>(DiceStat::Count)] = {};
bool g_statsLooked = false;
bool g_anyStat = false;

void LookStats()
{
    if (g_statsLooked)
        return;
    g_statsLooked = true;
    g_anyStat = false;
    for (int i = 0; i < static_cast<int>(DiceStat::Count); ++i) {
        g_statIds[i] = ExtendedStatId(kStatNames[i]);
        g_anyStat = g_anyStat || g_statIds[i] > 0;
    }
}

std::mt19937& Rng()
{
    static std::mt19937 rng{std::random_device{}()};
    return rng;
}

// The five save roll bytes, in the engine's order (death, wands, polymorph, breath, spell).
std::uint32_t g_saveRollOffset = 0;
std::uint32_t g_idOffset = 0;
bool g_savesInstalled = false;
const TypeDesc* g_spriteType = nullptr;

// Sprite id -> the five rolls (7 bits) IEX wrote this round. Rolls that differ = the engine rolled a new round.
std::unordered_map<std::int32_t, std::array<std::uint8_t, 5>> g_written;

bool LoadOffsets()
{
    if (g_saveRollOffset)
        return true;
    std::uint32_t off = 0;
    if (const TypeDesc* t = engineTypes.Get("CGameSprite"); t && t->Find("m_saveVSDeathRoll", off))
        g_saveRollOffset = off;
    if (const TypeDesc* t = engineTypes.Get("CGameObject"); t && t->Find("m_id", off))
        g_idOffset = off;
    g_spriteType = engineTypes.Get("CGameSprite");
    return g_saveRollOffset != 0 && g_idOffset != 0;
}

} // namespace

std::int32_t DiceStatValue(Word sprite, DiceStat stat)
{
    LookStats();
    const int id = g_statIds[static_cast<int>(stat)];
    std::int32_t v = 0;
    return id > 0 && sprite && SpriteExtendedStat(sprite, id, v) ? v : 0;
}

bool DiceStatsDefined()
{
    LookStats();
    return g_anyStat;
}

int DiceRandom(int n)
{
    if (n <= 1)
        return 0;
    return std::uniform_int_distribution<int>(0, n - 1)(Rng());
}

void DiceSetSavesInstalled(bool on)
{
    g_savesInstalled = on && LoadOffsets();
    hp::MarkInstalled(hp::kSaveRoll, g_savesInstalled, g_savesInstalled ? 1 : 0,
                      g_savesInstalled ? nullptr : "sprite AddEffect hook or save roll fields missing");
}

void DiceBeforeAddEffect(Word sprite)
{
    if (!g_savesInstalled || !sprite)
        return;
    const bool listening = hp::Active(hp::kSaveRoll);
    if (!listening && !DiceStatsDefined())
        return;
    const dice::Plan plan = dice::Combine(DiceStatValue(sprite, DiceStat::SaveAdvantage),
                                          DiceStatValue(sprite, DiceStat::SaveDisadvantage));
    const std::int32_t bonusDie = DiceStatValue(sprite, DiceStat::SaveBonusDie);
    if (!listening && plan.dice == 1 && bonusDie == 0)
        return;

    auto* rolls = reinterpret_cast<std::uint8_t*>(sprite + g_saveRollOffset);
    std::int32_t id = 0;
    std::memcpy(&id, reinterpret_cast<const void*>(sprite + g_idOffset), 4);
    std::array<std::uint8_t, 5> now{};
    for (int i = 0; i < 5; ++i)
        now[i] = rolls[i] & 0x7f;
    auto it = g_written.find(id);
    if (it != g_written.end() && it->second == now)
        return;  // already done this round

    std::array<std::uint8_t, 5> out{};
    for (int i = 0; i < 5; ++i) {
        const dice::Kept k = dice::Keep(plan, now[i], 20, [] { return DiceRandom(20) + 1; });
        int roll = dice::ClampSaveRoll(k.value + dice::BonusDie(bonusDie, DiceRandom));
        if (listening) {
            std::int64_t v = 0;
            if (hp::FireValue(hp::kSaveRoll, [&](lua_State* L) {
                    PushObject(L, sprite, g_spriteType);
                    lua.pushinteger(L, i);
                    lua.pushinteger(L, roll);
                    return 3;
                }, v))
                roll = dice::ClampSaveRoll(static_cast<int>(v));
        }
        out[i] = static_cast<std::uint8_t>(roll);
        rolls[i] = static_cast<std::uint8_t>((rolls[i] & 0x80) | out[i]);
    }
    g_written[id] = out;
}

namespace {

// IEX_RollDice(count, sides [, keep]) -> total. keep > 0 sums the highest `keep` dice, keep < 0 the lowest.
int LuaRollDice(lua_State* L)
{
    const auto count = static_cast<int>(lua.tointegerx(L, 1, nullptr));
    const auto sides = static_cast<int>(lua.tointegerx(L, 2, nullptr));
    const auto keep = lua.type(L, 3) == LUA_TNUMBER ? static_cast<int>(lua.tointegerx(L, 3, nullptr)) : 0;
    if (count <= 0 || count > 1000 || sides <= 0) {
        lua.pushinteger(L, 0);
        return 1;
    }
    std::vector<int> d(static_cast<std::size_t>(count));
    for (int& x : d)
        x = DiceRandom(sides) + 1;
    std::size_t n = d.size();
    if (keep > 0) {
        std::sort(d.begin(), d.end(), std::greater<int>());
        n = std::min<std::size_t>(n, static_cast<std::size_t>(keep));
    } else if (keep < 0) {
        std::sort(d.begin(), d.end());
        n = std::min<std::size_t>(n, static_cast<std::size_t>(-keep));
    }
    long long total = 0;
    for (std::size_t i = 0; i < n; ++i)
        total += d[i];
    lua.pushinteger(L, static_cast<lua_Integer>(total));
    return 1;
}

} // namespace

void OpenLuaDice(lua_State* L, bool attackReady)
{
    lua.pushcclosure(L, &LuaRollDice, 0);
    lua.setglobal(L, "IEX_RollDice");
    // IEX_Features.diceRolls = { attack = bool, saves = bool }: the dice stats work on this build (they still need
    // their STATS.IDS / X-STATS.2DA rows, which the IEX installer adds).
    lua.getglobal(L, "IEX_Features");
    if (lua.type(L, -1) != LUA_TTABLE) {
        lua.settop(L, -2);
        lua.createtable(L, 0, 4);
        lua.pushvalue(L, -1);
        lua.setglobal(L, "IEX_Features");
    }
    lua.createtable(L, 0, 2);
    lua.pushboolean(L, attackReady ? 1 : 0);
    lua.setfield(L, -2, "attack");
    lua.pushboolean(L, g_savesInstalled ? 1 : 0);
    lua.setfield(L, -2, "saves");
    lua.setfield(L, -2, "diceRolls");
    lua.settop(L, -2);
    Log("Dice rolls: attack %s, saves %s", attackReady ? "on" : "off", g_savesInstalled ? "on" : "off");
}

} // namespace iex
