#pragma once

// Pure helper of the Protagonist Death option (game_over.cpp), free of engine and OS code so that
// tools/gameovertest/game_over_rules_test.cpp can check it on the host.

#include <cstdint>

namespace iex::gameover {

// Baldur.lua [IEX] 'Protagonist Death' / IEX_PROTAGONIST_DEATH: 0 = the install's rules (default), 1 = the game never
// ends when the protagonist dies or is turned to stone, 2 = it always ends.
enum Mode : int { kDefault = 0, kNever = 1, kAlways = 2 };

// ARE header flag "Player1 death does not end the game" (CAreaFileHeader::m_areaFlags bit 4).
constexpr std::uint32_t kAreaNoGameOver = 0x10;

// Creature state "turned to stone" (CDerivedStats::m_generalState).
constexpr std::uint32_t kStateStone = 0x80;

// Out-of-range values read as the default: a hand-edited Baldur.lua never changes the rules by mistake.
inline Mode Clamp(int value) { return value == kNever || value == kAlways ? static_cast<Mode>(value) : kDefault; }

// What a hooked protagonist-death call of CInfGame::ReadyCharacterTerminationSequence does.
enum class Action { Call, Skip, CallIgnoringArea };

inline Action Decide(Mode mode, std::uint32_t areaFlags)
{
    switch (mode) {
    case kNever:
        return Action::Skip;
    case kAlways:
        return (areaFlags & kAreaNoGameOver) ? Action::CallIgnoringArea : Action::Call;
    default:
        return Action::Call;
    }
}

// Whole-party check (CScreenWorld::CheckPartyValidity: does a member remain who is not dead, frozen or imprisoned?).
// The engine counts a member turned to stone as remaining, because its own rules ended the game when the protagonist
// was petrified. In Never Ends that would leave a party of statues with no way on, so there a stone member does not
// count. `state` is the member's active general state.
inline bool CountsAsLost(Mode mode, std::uint32_t state) { return mode == kNever && (state & kStateStone) != 0; }

} // namespace iex::gameover
