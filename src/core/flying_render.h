#pragma once

// Opcode 406 (EEex "render override", parameter 2 = 0): while the effect is active the creature is drawn like a
// flying creature: after every other creature of the area's front list (above them) and without the wall polygons
// that normally hide the parts of a creature standing behind a wall. Pathing, selection and the creature's list are
// unchanged. Nothing is hooked until the first 406 effect is applied. Docs: docs/OP406_407.md.
#include <cstdint>

namespace iex {

// An opcode 406 effect was applied to `sprite` (inert ApplyEffect, every effect pass while it is active).
void FlyingRenderApply(std::uintptr_t effect, std::uintptr_t sprite);
// The effect lists of `sprite` are being re-evaluated: it flies again only if a 406 effect is applied in this pass.
void FlyingRenderBeginPass(std::uintptr_t sprite);
// For IEX_Op406Info: creatures marked flying now, whether the hooks are in, creatures drawn late / unclipped so far.
struct FlyingRenderInfo {
    int flyers = 0;
    bool hooked = false;
    int clipSites = 0;
    std::uint64_t drawnLate = 0, clipsSkipped = 0;
};
FlyingRenderInfo GetFlyingRenderInfo();
// True if the creature with this object id is drawn as flying now.
bool SpriteRendersFlying(std::int32_t id);

} // namespace iex
