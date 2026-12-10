#pragma once

// Unlimited Summons and Unlimited Celestial Summons (features "unlimitedSummons" / "unlimitedCelestialSummons"):
// two independent options, off by default (they change game rules). Party summons
// (opcodes 67, 127, 331 cast by a party member or its simulacrum / projected image) are limited by SUMMLIMT.2DA:
// Unlimited Summons lifts its NORMAL row (5 in the vanilla game), Unlimited Celestial Summons its CELESTIAL row
// (one deva / planetar).
// Baldur.lua (read when the game starts): SetPrivateProfileString('IEX','Unlimited Summons','1'),
// SetPrivateProfileString('IEX','Unlimited Celestial Summons','1'). Environment (takes precedence):
// IEX_UNLIMITED_SUMMONS=0 / 1, IEX_UNLIMITED_CELESTIAL_SUMMONS=0 / 1.
// Lua: IEX_Features.unlimitedSummons / .unlimitedCelestialSummons = true / false,
// IEX_SummonLimit() -> {installed, normal, celestial, sites, why}.

struct lua_State;

namespace iex {

// Reads the setting and hooks the GetSummonLimit call sites on the first call, then IEX_Features.unlimitedSummons
// and IEX_SummonLimit().
void OpenLuaSummonLimit(lua_State* L);

} // namespace iex
