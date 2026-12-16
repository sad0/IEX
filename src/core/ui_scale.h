#pragma once

// UI scale (the Scale module, lua/IEX_Modules.lua): a custom UI size instead of the engine's two choices.
//
// Engine evidence: CChitin::OnResizeWindow (Linux @0x5906c0, Windows
// @0x41a830). The engine picks the UI size (CVidMode::SCREENWIDTH / SCREENHEIGHT, 16-bit statics, what
// Infinity_GetScreenSize returns) from the window size and Baldur.lua [Graphics] 'Scale UI': on, the UI is
// 768 pixels high (1024 wide under 4:3, 1024 x 819 / 2730 x 768 at the clamped aspect ratios); off, it is the
// window's own size. Then it calls DrawResetDevice(drawable width, height, fullscreen), lays the panels out
// (SetupPanels, the active engine's ResetControls) and rebuilds the fonts (fontResetAll), all from those statics.
//
// IEX redirects the DrawResetDevice call inside OnResizeWindow: when a custom scale is set, the statics are
// rewritten there (same aspect ratio as the engine's choice), so the layout and fonts that follow use the new size.
// Changing the scale calls OnResizeWindow again with the current window size, as the options screen does when
// 'Scale UI' is toggled.
//
// Statics addresses: Linux symbols; Windows (and a cross-check on Linux) the `mov word [rip+x], imm16` stores of
// OnResizeWindow with the engine's fixed sizes (1024 / 2730 wide, 819 / 768 high).
struct lua_State;

namespace iex {

void OpenLuaUiScale(lua_State* L);
void InstallUiScaleHook();

} // namespace iex
