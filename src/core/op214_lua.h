#pragma once

// Opcode 214 (Select Spell) "from Lua" mode, parameter 2 = 3: the resource names a Lua function
// fn(effect, sprite) that returns an iterator of button data (EEex_Actionbar_GetOp214ButtonDataItr); the spell list
// the creature is offered is made of those buttons. Used by mods written for EEex, e.g. Artisan's Kitpack "Modal
// Abilities Menu (EEex)" (spell C0EEex_1: op214 p2=3 res M_C0_MOD). Without it the engine treats 3 like 1 and offers
// every known wizard spell, castable without limit (our own reverse engineering of the game binaries,
// CGameEffectSecondaryCastList::ApplyEffect: parameter 2 = 0 reads a 2DA, any other value lists the known wizard
// spells). Lua side: lua/IEX_Op214.lua, docs/OP214_LUA.md.
//
// Hook: the ApplyEffect slot of the CGameEffectSecondaryCastList vtable, found like the damage listener's from the
// first opcode 214 effect CGameEffect::DecodeEffect returns. For parameter 2 = 3 the engine function runs in its 2DA
// mode with a resource that does not exist (an empty list, the button bar switches to the spell list state), then
// IEX adds one CButtonData per Lua button to that list and sets the state again so the bar shows them.
#include <cstdint>

struct lua_State;

namespace iex {

// IEX_Op214AddButton(...), IEX_Op214Info() -> table, IEX_Features.op214Lua.
void OpenLuaOp214(lua_State* L);
// Reads the engine description. Call before effects decode.
void InstallOp214Lua();
// Called with every effect DecodeEffect returns; the first opcode 214 one installs the hook.
void NoteOp214Effect(std::uintptr_t effect);

} // namespace iex
