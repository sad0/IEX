#pragma once

// Extra dice (advantage / disadvantage, bonus dice; requested by Endarire). Pure rules, no engine access:
// native_stick.cpp (attack d20) and dice.cpp (the saving throws of the round) apply them, tools/dicetest checks them.
//
// Extended stats (opcode 401, STATS.IDS / X-STATS.2DA rows added by the IEX installer):
//   IEX_ATTACK_ADVANTAGE / IEX_ATTACK_DISADVANTAGE   attacker: extra d20s on its attack rolls
//   IEX_DEFENSE_DISADVANTAGE                         target: its attackers roll with disadvantage
//   IEX_SAVE_ADVANTAGE / IEX_SAVE_DISADVANTAGE       extra d20s on the round's saving throws
//   IEX_ATTACK_BONUS_DIE / IEX_SAVE_BONUS_DIE        +1dN (N = value) to the to-hit total / save roll; -N = -1dN
//
// D&D 5e rule: any advantage and any disadvantage cancel out (one die). A value above 1 rolls that many extra dice
// (Elven Accuracy = 2), at most kMaxExtraDice.
namespace iex::dice {

constexpr int kMaxExtraDice = 4;

struct Plan {
    int dice = 1;             // d20s rolled
    bool keepHighest = true;  // advantage (or a plain roll) keeps the best, disadvantage the worst
};

inline Plan Combine(int advantage, int disadvantage)
{
    Plan p;
    if (advantage > 0 && disadvantage > 0)
        return p;
    if (advantage > 0) {
        p.dice = 1 + (advantage < kMaxExtraDice ? advantage : kMaxExtraDice);
    } else if (disadvantage > 0) {
        p.dice = 1 + (disadvantage < kMaxExtraDice ? disadvantage : kMaxExtraDice);
        p.keepHighest = false;
    }
    return p;
}

struct Kept {
    int value = 0;     // the die kept
    int topCount = 0;  // dice that rolled the highest face (two or more: "double critical" on an attack)
};

// `first` is the engine's own die; `roll()` rolls each extra die. Faces are whatever the caller uses (0..19 for the
// attack roll, 1..20 for saves); `top` is the highest face.
template <typename R>
Kept Keep(const Plan& p, int first, int top, R&& roll)
{
    Kept k{first, first == top ? 1 : 0};
    for (int i = 1; i < p.dice; ++i) {
        const int d = roll();
        if (d == top)
            ++k.topCount;
        if (p.keepHighest ? d > k.value : d < k.value)
            k.value = d;
    }
    return k;
}

// Bonus die: size N > 0 adds 1dN, N < 0 subtracts 1d|N|, 0 adds nothing. `roll(n)` returns 0..n-1.
template <typename R>
int BonusDie(int size, R&& roll)
{
    if (size > 0)
        return roll(size) + 1;
    if (size < 0)
        return -(roll(-size) + 1);
    return 0;
}

// A saving throw roll after the bonus die: the engine keeps rolls in 7 bits (bit 7 = "used"), 1..127.
inline int ClampSaveRoll(int roll)
{
    return roll < 1 ? 1 : roll > 0x7f ? 0x7f : roll;
}

} // namespace iex::dice
