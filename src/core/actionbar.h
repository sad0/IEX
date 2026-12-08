#pragma once

// Action bar (CInfButtonArray) hooks and Lua helpers behind lua/EEex_Actionbar.lua.
#include <cstdint>

struct lua_State;

namespace iex {

// Hooks the call sites of CInfButtonArray::SetState / UpdateButtons. Events:
//   ActionbarStateChanged   SetState rebuilt the button kinds; listeners may rewrite m_buttonTypes before
//                           UpdateButtons turns them into buttons.
//   ActionbarButtonsUpdated UpdateButtons finished (outermost call only).
void InstallActionbarHooks();

// While held, the engine's SetState calls rebuild the bar without firing ActionbarStateChanged (the EEex state
// listeners). Opcode 214 Lua mode holds them while the engine builds its empty list, then fires them once with
// ActionbarFireState when the list is complete.
void HoldActionbarStateEvents(bool held);

// Runs the state listeners for the current state, then CInfButtonArray::UpdateButtons (and the buttons-updated
// listeners), as the end of a SetState does, without a new SetState (m_nLastState stays the state before).
void ActionbarFireState(std::uintptr_t array);

// Registers IEX_ActionbarSetState(array, state) and IEX_ActionbarUpdate(array).
void OpenLuaActionbar(lua_State* L);

} // namespace iex
