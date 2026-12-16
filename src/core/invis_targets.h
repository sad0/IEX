#pragma once

// Invisibility module (EEex_Modules.B3Invis, lua/IEX_Modules.lua): while a selected party member can see invisible
// creatures (opcode 193, m_bSeeInvisible), invisible creatures can be picked with the cursor and show their
// selection circle and health bar.
//
// Engine evidence: CGameSprite::IsOver (Linux @0x460c40, Windows
// @0x35f800; slot 13 of CGameObject's vtable, after the destructor pair on Linux), CGameSprite::RenderMarkers
// (@0x465d20 / @0x36f170) and CGameSprite::RenderHealthBar (@0x4650d0 / @0x36e820), the last two called by
// CObjectMarker::Render (@0x4ccbc0 / @0x3c22e0), all skip a creature outside the party (m_EnemyAlly above 15)
// whose invisibility visual is shown (m_bInvisible, Linux +0x3f5b, Windows +0x3f73) while its active stats carry
// STATE_INVISIBLE (0x10). Improved invisibility (0x400000 alone) never hides it from them.
//
// IEX wraps those three calls (IsOver through its vtable slot, the two others through their call sites in
// CObjectMarker::Render): when the module is on and IEX_SetInvisTargets(true) was called (a selected party member
// sees invisible), STATE_INVISIBLE is lifted from the creature's active stats for the duration of the call and put
// back after it. Nothing else changes: the creature itself is still not drawn, AI and attacks keep their own rules.
struct lua_State;

namespace iex {

void OpenLuaInvisTargets(lua_State* L);
void InstallInvisTargetHooks();

} // namespace iex
