// Opcode 406, parameter 2 = 0: draw a creature as if it flew (flying_render.h). Engine knowledge (our own reverse
// engineering of BG2EE 2.7.3):
//   - CGameArea::Render draws its lists in this order: under, (map), back, front (m_lVertSort, sorted by y, head to
//     tail), flight. Each object is drawn by its virtual Render(area, vidMode).
//   - Flying animations draw without CInfinity::FXRenderClippingPolys, the call that paints the wall polygons back
//     over the parts of a creature standing behind a wall; every other animation type (and the creature's mirror
//     images, covers, blood) calls it while the creature is drawn.
// So, for a creature with an active 406 effect:
//   - the CGameSprite vtable slot of Render is hooked: on the front list the creature is kept and drawn right after
//     the last creature of the list (op406::DrawQueue), i.e. above every other creature;
//   - the direct calls of FXRenderClippingPolys (call sites, engine description) do nothing while it is drawn.
// The creature stays on the front list: picking, pathing and saves do not change. Hooks go in with the first 406
// effect, never before.
#include "flying_render.h"

#include "callsite_hook.h"
#include "engine_types.h"
#include "iex_core.h"
#include "log.h"
#include "op406_407_rules.h"
#include "platform_memory.h"

#include <cstring>
#include <unordered_set>

namespace iex {

namespace {

using Word = std::uintptr_t;

constexpr const char* kSpriteRender = "_ZN11CGameSprite6RenderEP9CGameAreaP8CVidMode";
constexpr const char* kClipPolys = "_ZN9CInfinity21FXRenderClippingPolysEiiiRK6CPointRK5CRecthj";
constexpr const char* kGetShare = "_ZN16CGameObjectArray8GetShareEiPP11CGameObjectb";
constexpr std::uint8_t kObjectTypeSprite = 0x31;
constexpr std::uint8_t kListFront = 0;
constexpr std::size_t kEffOpcode = 0x10, kEffParam2 = 0x20;
constexpr int kMaxVtableSlots = 256;

template <typename T>
T Read(Word address)
{
    T value;
    std::memcpy(&value, reinterpret_cast<const void*>(address), sizeof(T));
    return value;
}

std::uint32_t FieldOffset(const char* type, const char* field)
{
    const TypeDesc* t = engineTypes.Get(type);
    std::uint32_t offset = 0;
    return t && t->Find(field, offset) ? offset : 0;
}

struct Offsets {
    std::uint32_t objectType = 0, id = 0, area = 0, listType = 0, vertSort = 0, listHead = 0, listTail = 0;
    std::uint32_t nodeNext = 0, nodePrev = 8, nodeData = 0x10, timedList = 0, equipedList = 0;
    bool ok = false;
} g_off;

bool g_tried = false, g_hooked = false;
Word g_render = 0;    // CGameSprite::Render
Word g_clipPolys = 0; // CInfinity::FXRenderClippingPolys
int g_clipSites = 0;
int g_noClip = 0;     // > 0 while a flying creature is drawn
bool g_flushing = false;
std::unordered_set<std::int32_t> g_flyers;  // object ids with a 406 effect applied in their last effect pass
op406::DrawQueue g_queue;
std::uint64_t g_drawnLate = 0, g_clipsSkipped = 0;

bool LoadOffsets()
{
    g_off.objectType = FieldOffset("CGameObject", "m_objectType");
    g_off.id = FieldOffset("CGameObject", "m_id");
    g_off.area = FieldOffset("CGameObject", "m_pArea");
    g_off.listType = FieldOffset("CGameObject", "m_listType");
    g_off.vertSort = FieldOffset("CGameArea", "m_lVertSort");
    g_off.listHead = FieldOffset("CPtrList", "m_pNodeHead");
    g_off.listTail = FieldOffset("CPtrList", "m_pNodeTail");
    g_off.timedList = FieldOffset("CGameSprite", "m_timedEffectList");
    g_off.equipedList = FieldOffset("CGameSprite", "m_equipedEffectList");
    if (const TypeDesc* node = engineTypes.Get("CPtrList::CNode")) {
        std::uint32_t o = 0;
        if (node->Find("pPrev", o))
            g_off.nodePrev = o;
        if (node->Find("data", o))
            g_off.nodeData = o;
    }
    g_off.ok = g_off.objectType && g_off.id && g_off.area && g_off.listType && g_off.vertSort && g_off.listHead &&
               g_off.listTail && g_off.timedList && g_off.equipedList;
    return g_off.ok;
}

bool IsSprite(Word object) { return object && Read<std::uint8_t>(object + g_off.objectType) == kObjectTypeSprite; }
std::int32_t Id(Word object) { return Read<std::int32_t>(object + g_off.id); }

Word ObjectById(std::int32_t id)
{
    static const auto getShare = [] {
        const std::uint32_t rva = engineTypes.Symbol(kGetShare);
        return rva ? reinterpret_cast<std::uint8_t (*)(int, Word*, bool)>(EngineImageBase() + rva) : nullptr;
    }();
    Word object = 0;
    if (id == -1 || !getShare || getShare(id, &object, false) != 0)
        return 0;
    return object;
}

// The creature still carries an active 406 effect with parameter 2 = 0 (guards against ids left from a game that
// was closed or reloaded: the next effect pass of the new creature would clear them, this does it at once).
bool HasFlyingEffect(Word sprite)
{
    for (std::uint32_t list : {g_off.timedList, g_off.equipedList}) {
        for (Word node = Read<Word>(sprite + list + g_off.listHead); node; node = Read<Word>(node + g_off.nodeNext)) {
            const Word effect = Read<Word>(node + g_off.nodeData);
            if (effect && Read<std::uint32_t>(effect + kEffOpcode) == 406 &&
                op406::Flies(Read<std::uint32_t>(effect + kEffParam2)))
                return true;
        }
    }
    return false;
}

bool IsFlyer(Word sprite, std::int32_t id)
{
    if (!g_flyers.count(id))
        return false;
    if (HasFlyingEffect(sprite))
        return true;
    g_flyers.erase(id);
    return false;
}

// Id of the last creature of the area's front list (the list is drawn head to tail), -1 for none.
std::int32_t LastFrontSprite(Word area)
{
    const Word list = area + g_off.vertSort;
    for (Word node = Read<Word>(list + g_off.listTail); node; node = Read<Word>(node + g_off.nodePrev)) {
        const auto id = static_cast<std::int32_t>(Read<Word>(node + g_off.nodeData));
        if (IsSprite(ObjectById(id)))
            return id;
    }
    return -1;
}

void CallRender(Word sprite, Word area, Word vidMode)
{
    reinterpret_cast<void (*)(Word, Word, Word)>(g_render)(sprite, area, vidMode);
}

void Draw(Word sprite, Word area, Word vidMode, bool flyer)
{
    if (flyer)
        ++g_noClip;
    CallRender(sprite, area, vidMode);
    if (flyer)
        --g_noClip;
}

void Flush(Word area, Word vidMode)
{
    g_flushing = true;
    for (std::int32_t id : g_queue.Take()) {
        const Word sprite = ObjectById(id);
        if (IsSprite(sprite) && Read<Word>(sprite + g_off.area) == area) {
            Draw(sprite, area, vidMode, true);
            ++g_drawnLate;
        }
    }
    g_flushing = false;
}

// CGameSprite vtable Render(this, CGameArea*, CVidMode*).
void HookSpriteRender(Word sprite, Word area, Word vidMode)
{
    if (g_flyers.empty() && g_queue.Empty()) {
        CallRender(sprite, area, vidMode);
        return;
    }
    const std::int32_t id = Id(sprite);
    const bool flyer = IsFlyer(sprite, id);
    const bool frontList = Read<std::uint8_t>(sprite + g_off.listType) == kListFront &&
                           Read<Word>(sprite + g_off.area) == area;
    if (g_flushing || !frontList || (!flyer && g_queue.Empty())) {
        Draw(sprite, area, vidMode, flyer);
        return;
    }
    switch (g_queue.OnRender(id, flyer, LastFrontSprite(area))) {
    case op406::DrawQueue::Action::Draw:
        Draw(sprite, area, vidMode, flyer);
        break;
    case op406::DrawQueue::Action::Skip:
        break;
    case op406::DrawQueue::Action::DrawThenFlush:
        Draw(sprite, area, vidMode, flyer);
        Flush(area, vidMode);
        break;
    case op406::DrawQueue::Action::FlushNow:
        Flush(area, vidMode);
        break;
    }
}

// CInfinity::FXRenderClippingPolys(this, x, y, z, const CPoint&, const CRect&, BYTE, DWORD) -> BYTE, at each
// direct call: nothing while a flying creature is drawn (as for a flying animation, which never calls it).
Word HookClipPolys(Word self, Word x, Word y, Word z, Word offset, Word rect, Word flag, Word flags)
{
    if (g_noClip > 0) {
        ++g_clipsSkipped;
        return 0;
    }
    return reinterpret_cast<Word (*)(Word, Word, Word, Word, Word, Word, Word, Word)>(g_clipPolys)(
        self, x, y, z, offset, rect, flag, flags);
}

// The sprite vtable slot holding CGameSprite::Render (searched from a live creature: same vtable for all).
bool HookRenderSlot(Word sprite)
{
    const Word vtable = Read<Word>(sprite);
    for (int i = 0; i < kMaxVtableSlots; ++i) {
        const Word slot = vtable + static_cast<Word>(i) * sizeof(Word);
        if (Read<Word>(slot) != g_render)
            continue;
        const Word replacement = reinterpret_cast<Word>(&HookSpriteRender);
        return platform::PatchCode(reinterpret_cast<void*>(slot), &replacement, sizeof(replacement));
    }
    return false;
}

void Install(Word sprite)
{
    g_tried = true;
    const Word base = EngineImageBase();
    const std::uint32_t render = engineTypes.Symbol(kSpriteRender), clip = engineTypes.Symbol(kClipPolys);
    if (!LoadOffsets() || !render || !clip) {
        Log("Opcode 406: engine description lacks %s, render override off",
            !g_off.ok ? "object / area / list fields" : "CGameSprite::Render or FXRenderClippingPolys");
        return;
    }
    g_render = base + render;
    g_clipPolys = base + clip;
    if (!HookRenderSlot(sprite)) {
        Log("Opcode 406: CGameSprite::Render not found in the creature vtable, render override off");
        return;
    }
    for (std::uint32_t site : engineTypes.CallSitesOf(kClipPolys))
        g_clipSites += HookCallSite(base + site, g_clipPolys, reinterpret_cast<const void*>(&HookClipPolys)) ? 1 : 0;
    g_hooked = true;
    Log("Opcode 406: render override on (sprite Render slot, %d wall clipping call sites)", g_clipSites);
}

} // namespace

void FlyingRenderApply(std::uintptr_t effect, std::uintptr_t sprite)
{
    if (!effect || !sprite || !op406::Flies(Read<std::uint32_t>(effect + kEffParam2)))
        return;
    if (!g_tried) {
        if (Read<std::uint8_t>(sprite + FieldOffset("CGameObject", "m_objectType")) != kObjectTypeSprite)
            return;
        Install(sprite);
    }
    if (g_hooked && IsSprite(sprite))
        g_flyers.insert(Id(sprite));
}

void FlyingRenderBeginPass(std::uintptr_t sprite)
{
    if (g_hooked && !g_flyers.empty())
        g_flyers.erase(Id(sprite));
}

FlyingRenderInfo GetFlyingRenderInfo()
{
    FlyingRenderInfo info;
    info.flyers = static_cast<int>(g_flyers.size());
    info.hooked = g_hooked;
    info.clipSites = g_clipSites;
    info.drawnLate = g_drawnLate;
    info.clipsSkipped = g_clipsSkipped;
    return info;
}

bool SpriteRendersFlying(std::int32_t id) { return g_hooked && g_flyers.count(id) != 0; }

} // namespace iex
