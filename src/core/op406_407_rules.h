#pragma once

// Opcode 406 (render as flying) and 407 (cast a spell when the effect is removed): the decisions that need no
// engine, shared by opcodes.cpp / flying_render.cpp and the host test (tools/op406test/rules_test.cpp).
// Docs: docs/OP406_407.md.
#include <climits>
#include <cstdint>
#include <map>
#include <string>
#include <utility>
#include <vector>

namespace iex {

// --- Opcode 407 ---

namespace op407 {

// A spell to cast once the engine is out of its effect-list walk.
struct Pending {
    std::int32_t sprite = -1;  // object id of the creature that lost the effect
    std::string spell;         // SPL resref (upper case)
    std::int32_t level = 1;    // caster level of the cast
};

// Whether a removed effect queues its spell: an opcode 407 effect with a resource, on a creature that is in an
// area. The engine only calls OnRemove when an effect really ends (expiry, dispel, removal by opcode or script,
// death, unequip); unloading (save, load, area change, the creature's destruction) deletes effects without it.
// The area test skips the one other caller, the character import, where the creature is not in an area yet.
inline bool QueuesSpell(std::uint32_t opcode, const std::string& spell, bool isSprite, bool inArea)
{
    return opcode == 407 && !spell.empty() && isSprite && inArea;
}

// Caster level of the cast: the 407 effect's own caster level, at least 1.
inline std::int32_t CastLevel(std::int32_t effectCasterLevel) { return effectCasterLevel > 0 ? effectCasterLevel : 1; }

// Recursion guard: two spells whose 407 effects cast each other (OlvynSpells MEGHOWLK / MEGHOWST) or a 407 effect
// that ends at once would cast without end in one game tick. At most `perTick` casts of one spell by one creature
// per game tick; the rest of that tick is dropped.
class Limiter {
public:
    explicit Limiter(int perTick = 4) : perTick_(perTick) {}

    bool Allow(std::int32_t sprite, const std::string& spell, std::int32_t tick)
    {
        if (tick != tick_) {
            tick_ = tick;
            counts_.clear();
        }
        int& n = counts_[{sprite, spell}];
        if (n >= perTick_)
            return false;
        ++n;
        return true;
    }

private:
    int perTick_;
    std::int32_t tick_ = INT_MIN;
    std::map<std::pair<std::int32_t, std::string>, int> counts_;
};

} // namespace op407

// --- Opcode 406 ---

namespace op406 {

// Parameter 2 = 0: drawn as a flying creature. Other modes: nothing (no mod uses them).
inline bool Flies(std::uint32_t param2) { return param2 == 0; }

// Draw order of one pass over the area's front list (CGameArea::Render draws it head to tail, then the flight
// list). A flying creature is not drawn at its place: it is kept, and every kept creature is drawn right after the
// last creature of the front list, so it ends above every creature of the list.
class DrawQueue {
public:
    enum class Action {
        Draw,           // draw this creature now
        Skip,           // kept for later: draw nothing now
        DrawThenFlush,  // draw this creature, then the kept ones
        FlushNow,       // this creature was kept and is the last one: draw the kept ones now
    };

    // `id` is about to be drawn; `flyer`: it has an active 406 effect (and is on the front list); `lastSprite`: id of
    // the last creature of the front list.
    Action OnRender(std::int32_t id, bool flyer, std::int32_t lastSprite)
    {
        for (std::int32_t kept : kept_) {
            if (kept == id) {  // seen twice: an earlier pass ended without the flush (its last creature not drawn)
                kept_.clear();
                break;
            }
        }
        if (flyer) {
            kept_.push_back(id);
            return id == lastSprite ? Action::FlushNow : Action::Skip;
        }
        return !kept_.empty() && id == lastSprite ? Action::DrawThenFlush : Action::Draw;
    }

    bool Empty() const { return kept_.empty(); }

    std::vector<std::int32_t> Take()
    {
        std::vector<std::int32_t> out;
        out.swap(kept_);
        return out;
    }

private:
    std::vector<std::int32_t> kept_;
};

} // namespace op406

} // namespace iex
