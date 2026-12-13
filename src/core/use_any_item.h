#pragma once

// Use Any Item options (features "useAnyItemNpcGear" / "useAnyItemTypeFilter", docs/USE_ANY_ITEM.md), off by default
// (they change game rules):
//   NPC Gear (suggested by Endarire): a creature with opcode 302 (USE_ANY_ITEM) may also equip the items ITEM_USE.2DA
//   reserves to one NPC (flags 2 / 6 in equipment slots, 5 / 7 in the backpack: Keldorn's armor, Valygar's katana...).
//   Item Type Filter (suggested by Sopa_Nova): opcode 302 with parameter 1 = an ITM item type lets the creature use
//   items of that type only; parameter 1 = 0 keeps the engine's opcode (every item).
// Baldur.lua (read when the game starts): SetPrivateProfileString('IEX','Use Any Item NPC Gear','1'),
// SetPrivateProfileString('IEX','Use Any Item Type Filter','1'). Environment (takes precedence):
// IEX_USE_ANY_ITEM_NPC_GEAR=0 / 1, IEX_USE_ANY_ITEM_TYPE_FILTER=0 / 1.
// Lua: IEX_Features.useAnyItemNpcGear / .useAnyItemTypeFilter, IEX_UseAnyItem() -> {npcGear, typeFilter, flagSites,
// calls, why}.

#include <cstdint>

struct lua_State;

namespace iex {

// Item Type Filter for one engine call made by IEX itself (IEX_Eng_SwapItemPersonal...): while the object lives, the
// creature's stat 191 is 1 when a filtered opcode 302 matches the item's type (nothing happens otherwise, or when
// the option is off). `sprite` 0: the creature in portrait `portrait` of `game`.
class UseAnyItemCall {
public:
    UseAnyItemCall(std::uintptr_t game, int portrait, std::uintptr_t sprite, std::uintptr_t item);
    ~UseAnyItemCall();
    UseAnyItemCall(const UseAnyItemCall&) = delete;
    UseAnyItemCall& operator=(const UseAnyItemCall&) = delete;

private:
    std::uintptr_t sprite_ = 0;
    std::uint32_t derived_ = 0, temp_ = 0;
    std::uint64_t pass_ = 0;
    bool set_ = false;
};

// Reads the settings and installs the hooks on the first call, then IEX_Features entries and IEX_UseAnyItem().
void OpenLuaUseAnyItem(lua_State* L);

} // namespace iex
