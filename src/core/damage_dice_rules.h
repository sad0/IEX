#pragma once

// Damage dice (weapon dice, opcode 12 Damage and opcode 17 Heal dice; requested by Endarire). Pure rules, no engine
// access: effect_dice.cpp (the effects' dice) and native_stick.cpp (the weapon dice) apply them, tools/dicetest
// checks them. Docs: docs/DAMAGE_DICE.md.
//
// A die is rolled the engine's way, `die()` returns CUtil::UtilRandInt(sides, luck) (0..sides-1, luck included)
// and the face is that + 1. Rules, in this order:
//   - reroll below N: a face <= N is rolled again once and the new face is kept (Great Weapon Fighting style);
//   - advantage / disadvantage (0..4, the 5e cancel rule of dice_rules.h): that many extra full rolls of all the
//     dice, the roll with the highest total (advantage) or the lowest (disadvantage) is kept.
#include "dice_rules.h"

namespace iex::damage_dice {

struct Plan {
    int rolls = 1;            // full rolls made (1 + extra rolls)
    bool keepHighest = true;  // advantage (or one roll) keeps the highest total, disadvantage the lowest
    int rerollBelow = 0;      // a face <= this is rolled again once (0: never)
};

inline Plan Make(int advantage, int disadvantage, int rerollBelow)
{
    const dice::Plan d = dice::Combine(advantage, disadvantage);
    Plan p;
    p.rolls = d.dice;
    p.keepHighest = d.keepHighest;
    p.rerollBelow = rerollBelow > 0 ? rerollBelow : 0;
    return p;
}

// True when the plan changes nothing (one roll, no reroll): the engine's own roll can be kept as it is.
inline bool Plain(const Plan& p)
{
    return p.rolls <= 1 && p.rerollBelow <= 0;
}

// One face (1..sides), with the reroll rule.
template <typename R>
int Face(const Plan& p, R&& die)
{
    int face = die() + 1;
    if (p.rerollBelow > 0 && face <= p.rerollBelow)
        face = die() + 1;
    return face;
}

// Whole roll of `count` dice: the total kept by the plan.
template <typename R>
int Total(const Plan& p, int count, R&& die)
{
    int kept = 0;
    for (int r = 0; r < (p.rolls > 0 ? p.rolls : 1); ++r) {
        int total = 0;
        for (int i = 0; i < count; ++i)
            total += Face(p, die);
        if (r == 0 || (p.keepHighest ? total > kept : total < kept))
            kept = total;
    }
    return kept;
}

// Per-die form, for an engine loop that adds `value + 1` for each die and whose dice count is not known in advance
// (CGameSprite::Damage's weapon and launcher loops). Every call rolls one die for each of the plan's rolls and
// returns what the engine must add (minus its own + 1) so that the engine's running total always equals the best
// (or worst) running total: after the last die it is the total of the kept roll. A value can be negative or past
// the die size; the engine only adds it.
struct Running {
    int sums[dice::kMaxExtraDice + 1] = {};
    int given = 0;  // what the engine has added so far (values + 1 each)
};

template <typename R>
int NextDie(Running& s, const Plan& p, R&& die)
{
    const int rolls = p.rolls < 1 ? 1 : p.rolls > dice::kMaxExtraDice + 1 ? dice::kMaxExtraDice + 1 : p.rolls;
    int best = 0;
    for (int r = 0; r < rolls; ++r) {
        s.sums[r] += Face(p, die);
        if (r == 0 || (p.keepHighest ? s.sums[r] > best : s.sums[r] < best))
            best = s.sums[r];
    }
    const int value = best - s.given - 1;
    s.given = best;
    return value;
}

// Elemental substitution (IEX_DAMAGE_TYPE_SUBST on the caster): opcode 12 damage types (parameter 2 high word) fire,
// cold, electricity and acid become the stat's type; any other type, or a stat outside 1..4, changes nothing.
//   1 fire (0x80000), 2 cold (0x20000), 3 electricity (0x40000), 4 acid (0x10000)
constexpr unsigned kTypeAcid = 0x10000, kTypeCold = 0x20000, kTypeElectricity = 0x40000, kTypeFire = 0x80000;

inline unsigned SubstituteType(unsigned flags, int stat)
{
    static constexpr unsigned kTypes[5] = {0, kTypeFire, kTypeCold, kTypeElectricity, kTypeAcid};
    if (stat < 1 || stat > 4)
        return flags;
    const unsigned type = flags & 0xFFFF0000u;
    if (type != kTypeFire && type != kTypeCold && type != kTypeElectricity && type != kTypeAcid)
        return flags;
    return (flags & 0xFFFFu) | kTypes[stat];
}

// Spell penetration (IEX_SPELL_PENETRATION on the caster): the target's magic resistance roll of the round (7 bits,
// bit 7 = "used") is raised by N for the caster's spell effects, which is the same test as "resistance - N > roll".
inline unsigned char PenetratedRoll(unsigned char roll, int penetration)
{
    if (penetration <= 0)
        return roll;
    int v = (roll & 0x7f) + penetration;
    if (v > 0x7f)
        v = 0x7f;
    return static_cast<unsigned char>((roll & 0x80) | v);
}

// Spell failure after IEX_IGNORE_SPELL_FAILURE (points ignored, 100 = all): never below 0; a creature under dead
// magic keeps its failure.
inline int SpellFailure(int failure, int ignored, bool deadMagic)
{
    if (ignored <= 0 || deadMagic)
        return failure;
    const int v = failure - ignored;
    return v < 0 ? 0 : v;
}

// Casting range (CGameSprite::CheckCastingRange): the engine compares grid cells (16 x 12 pixels per search square),
// "(range + 2)^2 >= dx^2 + dy^2" with dx / dy the differences of the cell coordinates of the caster and the target.
constexpr int kGridX = 16, kGridY = 12;

struct Point {
    int x = 0, y = 0;
};

// Distant Spell (IEX_SPELL_RANGE_PERCENT on the caster, > 100): the target point the engine's own test is asked
// about, moved towards the caster so that a spell of range R reaches R * percent / 100 (100 or less: unchanged).
inline Point DistantTarget(Point caster, Point target, int percent)
{
    if (percent <= 100)
        return target;
    const long long dx = static_cast<long long>(target.x) - caster.x, dy = static_cast<long long>(target.y) - caster.y;
    return {caster.x + static_cast<int>(dx * 100 / percent), caster.y + static_cast<int>(dy * 100 / percent)};
}

// Reach Spell (IEX_SPELL_MIN_RANGE on the caster): every spell reaches at least `minRange` range units, with the
// engine's formula (+ 2 squares); a spell of longer range keeps the engine's answer.
inline bool WithinMinRange(Point caster, Point target, int minRange)
{
    if (minRange <= 0)
        return false;
    const long long dx = caster.x / kGridX - target.x / kGridX, dy = caster.y / kGridY - target.y / kGridY;
    const long long r = static_cast<long long>(minRange) + 2;
    return r * r >= dx * dx + dy * dy;
}

// Lingering Spell (IEX_Projectile_SetLingering): new trigger count and frequency of an area projectile. A one-shot
// area (count <= 1) goes off once more after `rounds` rounds; a repeating area (a cloud) gets enough extra triggers
// at its own frequency to last `rounds` rounds longer.
struct Lingering {
    int count = 0;
    int frequency = 0;
    bool delayed = false;  // no hits on newcomers between the two bursts
};

inline Lingering LingeringOf(int count, int frequency, int rounds, int ticksPerRound = 90)
{
    Lingering l{count, frequency, false};
    if (rounds <= 0)
        return l;
    if (count <= 1) {
        l.count = 2;
        l.frequency = rounds * ticksPerRound;
        l.delayed = true;
        return l;
    }
    const int f = frequency > 0 ? frequency : 1;
    l.count = count + (rounds * ticksPerRound + f - 1) / f;
    return l;
}

} // namespace iex::damage_dice
