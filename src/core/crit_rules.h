#pragma once

// Critical hit immunity / bypass (extended stats IEX_CRITICAL_HIT_IMMUNITY on the target and IEX_CRITICAL_HIT_BYPASS
// on the attacker, set with opcode 401; requested by Endarire). Pure rule, no engine access: native_stick.cpp applies
// it to the critical flag CGameSprite::Hit leaves, and tools/crittest checks it on the host.
//
// critical      the flag Hit left: 0 = no critical (none rolled, or one stopped by the target's helmet), 1 = critical
// critRoll      the d20 roll reached the critical threshold (before the helmet check)
// hit           Hit's result (a critical roll always hits; a miss never becomes a critical)
// targetImmune  the target's IEX_CRITICAL_HIT_IMMUNITY is not 0: its criticals are stopped, as a helmet does
// bypass        the attacker's IEX_CRITICAL_HIT_BYPASS is not 0: its critical rolls are criticals, helmet and
//               immunity ignored
// Returns the critical flag (0 / 1). A critical stopped here is still a hit (normal damage), as with a helmet.
namespace iex::crit {

inline int Resolve(int critical, bool critRoll, bool hit, bool targetImmune, bool bypass)
{
    if (!critRoll || !hit)
        return critical;
    if (bypass)
        return 1;
    if (targetImmune)
        return 0;
    return critical;
}

} // namespace iex::crit
