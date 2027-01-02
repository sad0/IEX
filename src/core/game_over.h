#pragma once

// Protagonist Death option (feature "protagonistDeath", IEX issue #7, suggested by Endarire): whether the game ends
// when the protagonist dies or is turned to stone. Three values, Default by default (it changes game rules):
//   0 Default: the install's rules (the engine, areas flagged "Player1 death does not end the game", mods).
//   1 Never:   the protagonist's death or petrification never ends the game, even in areas or mods that say so.
//   2 Always:  it always ends the game, even in areas flagged otherwise.
// A script's game over, and the whole party dying (Never: dead or turned to stone), still end the game in every mode;
// as without IEX, an area flagged so prevents the whole-party game over.
// Baldur.lua: SetPrivateProfileString('IEX','Protagonist Death','1'). Environment (takes precedence at start):
// IEX_PROTAGONIST_DEATH=0 / 1 / 2. Changed in game from the IEX options (no restart).
// Lua: IEX_Features.protagonistDeath = true when installed, IEX_ProtagonistDeath([mode]) -> {installed, mode, sites,
// why} (a number sets the mode).

struct lua_State;

namespace iex {

// Reads the setting and hooks the protagonist-death call sites on the first call, then IEX_ProtagonistDeath().
void OpenLuaGameOver(lua_State* L);

} // namespace iex
