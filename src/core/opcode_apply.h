#pragma once

// Per-opcode wrappers around the engine's effect ApplyEffect, for the EEex 1.3.1 opcode extensions
// (docs/EEEX_OPCODE_PARITY.md). The vtable slot of an effect class is found at run time from the first effect that
// CGameEffect::DecodeEffect returns with a registered opcode and a field value the extension uses (no symbol needed,
// same on both builds): until a mod builds such an effect nothing is hooked.
#include <cstdint>

namespace iex {

using EffectApplyFn = std::uintptr_t (*)(std::uintptr_t effect, std::uintptr_t sprite);
// The wrapper of one opcode: runs instead of the engine function, `original` is the engine function.
using EffectApplyHandler = std::uintptr_t (*)(std::uintptr_t effect, std::uintptr_t sprite, EffectApplyFn original);
// True when this effect needs the wrapper (decides when the hook goes in).
using EffectWants = bool (*)(std::uintptr_t effect);

void RegisterOpcodeApply(std::uint32_t opcode, EffectApplyHandler handler, EffectWants wants, const char* name);

// Called with every effect DecodeEffect returns (effects.cpp).
void NoteOpcodeApplyEffect(std::uintptr_t effect);

// The engine ApplyEffect of `effect`'s class, unhooked (0 when unknown).
EffectApplyFn OriginalApplyOf(std::uintptr_t effect);

} // namespace iex
