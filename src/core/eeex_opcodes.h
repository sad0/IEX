#pragma once

// EEex 1.3.1 changes to existing opcodes (docs/EEEX_OPCODE_PARITY.md): 146 / 148 special bit 0, 219 parameter 3,
// 248 / 249 special bit 0, 280 parameter 1 / special, 319 powers 2 / 3 (and their description lines), 326 special bit
// 0, 333 parameter 3 bit 0, 342 parameter 2 = 5, saving throw bit 23 vs opcode 101. Every behaviour needs the field
// value a mod sets; the ApplyEffect wrappers go in with the first effect of their opcode (opcode_apply.h: an EFF V2
// record gets its fields after decoding) and pass every other effect on.
#include <cstdint>

struct lua_State;

namespace iex {

// Before InstallEffectHooks (registers the ApplyEffect wrappers) and after it (call-site hooks).
void InstallEeexOpcodes();

// True while a wild surge from an opcode 280 effect with `special` != 0 runs (its visuals are not shown).
bool QuietWildSurge();

// Opcode 342 parameter 2 = 5 (native_stick.cpp, the swing's attack frame read): the CResBitmap that replaces the
// resource of `bitmap` (one of the creature's combat round bitmaps) for this read, 0 for none.
std::uintptr_t Op342RoundRes(std::uintptr_t sprite, std::uintptr_t bitmap);
// The frame type read from a replaced round bitmap (counters).
void Op342RoundRead(std::uint8_t frameType);

// End of a CGameSprite::Swing tick (native_stick.cpp): calls the Lua global EEex_Opcode_Hook_OnAfterSwingCheckedOp248
// (sourceSprite, targetSprite, bBlocked) for the melee blow of that tick, if one hit.
void AfterSwingTick();

// IEX_EeexOpcodeInfo() -> counters per extension (tests).
void OpenLuaEeexOpcodes(lua_State* L);

} // namespace iex
