#pragma once

// Remove XP Cap (feature "removeXPCap", docs/XP_CAP.md). Off by default (it changes a game rule).
//
// On: no class has an experience cap, as with every XPCAP.2DA row and the campaign's START_XP_CAP /
// START_MP_XP_CAP at -1 (Tweaks Anthology's "Remove XP cap" component), done at run time, no table written:
// - CRuleTables::GetXPCap answers "no cap" (0xFFFFFFFF) for every class, IEX
//   multiclasses included (its entry jumps to IEX; multiclass_rules.cpp's HookGetXPCap passes it on);
// - CGameSprite::EXPERIENCE_CAP and EXPERIENCE_CAP_BG2 (the campaign caps, read from STARTARE / STARTBP... by
//   CInfGame::SetStartArea2DA) are set to 0xFFFFFFFF after each call of SetStartArea2DA, so
//   a saved game's XP is not cut back when it loads and imported characters keep theirs.
// Levels still come from XPLEVEL.2DA: past its last level (40 in the game's table) XP builds up with no new level;
// a mod that extends XPLEVEL (Tweaks Anthology's level 50) gives the levels.
//
// Baldur.lua: SetPrivateProfileString('IEX','Remove XP Cap','1') (read at start; Engine Fixes tab of the options
// screen). Environment (takes precedence): IEX_REMOVE_XP_CAP=0 / 1.
// Lua: IEX_Features.removeXPCap = true / false, IEX_XPCap() -> {installed, sites, why}.

struct lua_State;

namespace iex {

// Reads the setting and installs on the first call, then IEX_Features.removeXPCap and IEX_XPCap().
void OpenLuaXPCap(lua_State* L);

// True when the option is installed: the multiclass GetXPCap hook then answers the engine's "no cap".
bool XPCapRemoved();

} // namespace iex
