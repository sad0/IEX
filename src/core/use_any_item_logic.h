#pragma once

// Pure rules of the Use Any Item options (use_any_item.cpp), free of engine and OS code so that
// tools/useanytest/use_any_rules_test.cpp can build and run them on their own.

#include <cstdint>

namespace iex::useany {

// ITEM_USE.2DA FLAG values (CRuleTables::GetItemUseFlag), as the engine tests them.
//   CInfGame::SwapItemPersonal (equipment slots), item being put in:   2 only USER may equip it, 6 USER may not.
//   CInfGame::SwapItemPersonalInventory (backpack), item being put in: 5 only USER may hold it,  7 USER may not.
//   The item already in the slot (1 USER may not remove it, 3 nobody may, 4 may not empty an equipment slot) is not
//   about who may use an item: never lifted here.
enum class Site : std::uint8_t { Equip, Inventory };

// True when NPC Gear (op302 lifts the "named NPC" rules) turns the flag the engine read for the incoming item into 0.
inline bool LiftsFlag(Site site, std::uint32_t flag)
{
    const std::uint16_t f = static_cast<std::uint16_t>(flag);  // the engine compares the low 16 bits
    if (site == Site::Equip)
        return f == 2 || f == 6;
    return f == 5 || f == 7;
}

// Opcode 302 with parameter 1 = an ITM item type (Item Type Filter option): it lets the creature use items of that
// type only. Parameter 1 = 0 keeps the engine's opcode (every item, USE_ANY_ITEM = parameter 2).
constexpr std::uint32_t kOpUseAnyItem = 302;

inline bool IsTypeFilter(std::uint32_t opcode, std::int32_t param1) { return opcode == kOpUseAnyItem && param1 != 0; }

// Effect timings that wait for their delay (3 delayed duration, 4 delayed permanent, 5 delayed while equipped): the
// engine applies them only once the delay is over (it then changes the timing), so they grant nothing yet.
inline bool TimingActive(std::uint32_t timing) { return timing != 3 && timing != 4 && timing != 5; }

// One effect of the creature's lists: does it let the creature use an item of type `itemType`?
inline bool GrantsType(std::uint32_t opcode, std::int32_t param1, std::uint32_t timing, bool done, std::uint16_t itemType)
{
    return IsTypeFilter(opcode, param1) && !done && TimingActive(timing) &&
           static_cast<std::uint32_t>(param1) == itemType;
}

// The creature may use the item as with USE_ANY_ITEM: the engine's stat 191, or (Item Type Filter on) a filtered
// opcode 302 for the item's type.
inline bool UseAny(std::uint32_t stat191, bool filterOn, bool filterMatches)
{
    return stat191 != 0 || (filterOn && filterMatches);
}

} // namespace iex::useany
