#pragma once

#include <cstdint>

struct lua_State;

namespace iex {

// Registers the IEX_* Lua functions that read game resources (IEX_ResourceData, IEX_ResourceText).
// The EEex-compatible EEex_Resource_* names are built on them in lua/EEex_Resource.lua.
void OpenLuaResources(lua_State* L);

// The loaded bytes of resource <resref> of IE type <type> (SPL 0x3EE...), demanded and kept loaded (as above); false
// if missing.
bool ResourceBytes(const char* resref, int type, const std::uint8_t*& data, std::uint32_t& size);

} // namespace iex
