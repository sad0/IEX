#pragma once

// "Damage dealt" listener (requested by Endarire): Lua listeners run after an opcode 12 (Damage) effect has been
// applied to a creature, with the creature's hit points before and after. Lua side: lua/IEX_Damage.lua,
// docs/DAMAGE_LISTENER.md.
//
// Hook: the ApplyEffect slot of the CGameEffectDamage vtable. The class has no vtable symbol in the Windows
// description, so the slot is found at run time: the first opcode 12 effect that CGameEffect::DecodeEffect returns
// (effects.cpp already hooks every DecodeEffect call site), or the weapon damage effect CGameSprite::Damage returns,
// gives the vtable, and its ApplyEffect slot (CGameEffect.vtable.apply) is replaced once. Every opcode 12 effect shares that vtable, copies included.
// The same hook applies the caster's IEX_DAMAGE_TYPE_SUBST before the effect runs (metamagic.h).
#include <cstdint>

struct lua_State;

namespace iex {

// IEX_SetDamageListening(on) -> available, IEX_DamageListenerInfo() -> table, IEX_Features.damageListener.
void OpenLuaDamageListener(lua_State* L);
// Reads the engine description (hit points and effect fields, vtable slot offset). Call before effects decode.
void InstallDamageListener();
// Called with effects the engine just built (effects.cpp: every DecodeEffect result; lua_sprite_hooks.cpp: the base
// weapon damage effect of CGameSprite::Damage, built without DecodeEffect). The first opcode 12 one installs the hook.
void NoteNewEffect(std::uintptr_t effect);

} // namespace iex
