#pragma once

// IEX_HASTE_LEVEL (requested by Endarire; docs/HASTE_LEVEL.md): 0 none, 1 haste, 2 improved haste. Pure rules:
// haste_level.cpp applies them after each effect pass, tools/hastetest checks them.
//
// Engine side (sad0/ee-decomp-private, opcodes 16 / 317, opcodes_e06.cpp Haste()): STATE_HASTED (0x8000) in the
// derived general state; parameter 2 = 1 sets m_nImprovedhaste, = 2 (movement only) sets m_nAnimationOnlyHaste and
// clears m_nImprovedhaste; a slowed creature only loses its slow (no STATE_HASTED). CheckCombatStatsHaste gives the
// extra attack only when hasted, not improved and not movement-only: the same three flags decide the level here.
namespace iex::haste {

constexpr unsigned kStateHasted = 0x8000;

// Level from the engine's own haste: improved haste 2, haste 1, movement-only haste (alone) 0.
inline int EngineLevel(unsigned generalState, unsigned improvedHaste, unsigned animationOnlyHaste)
{
    if ((generalState & kStateHasted) == 0)
        return 0;
    if (improvedHaste != 0)
        return 2;
    return animationOnlyHaste != 0 ? 0 : 1;
}

// The level is the highest of the engine's and of the IEXHASTE.2DA spells active on the creature (0..2).
inline int Combine(int engineLevel, int listedLevel)
{
    int v = engineLevel > listedLevel ? engineLevel : listedLevel;
    return v < 0 ? 0 : v > 2 ? 2 : v;
}

} // namespace iex::haste
