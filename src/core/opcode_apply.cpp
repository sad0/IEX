// Per-opcode ApplyEffect wrappers (opcode_apply.h). One dispatcher replaces the ApplyEffect slot of each hooked
// effect class; it looks up the class's engine function by vtable and the handler by opcode (a class shared by
// several opcodes passes the others through unchanged).
#include "opcode_apply.h"

#include "engine_types.h"
#include "iex_core.h"
#include "log.h"
#include "platform_memory.h"

#include <cstring>
#include <unordered_map>

namespace iex {

namespace {

using Word = std::uintptr_t;
constexpr std::size_t kEffOpcode = 0x10;

struct Entry {
    EffectApplyHandler handler = nullptr;
    EffectWants wants = nullptr;
    const char* name = "";
    bool hooked = false, tried = false;
};

std::unordered_map<std::uint32_t, Entry> g_entries;
std::unordered_map<Word, Word> g_originals;  // vtable address point -> engine ApplyEffect
std::uint64_t g_applySlot = 0;
bool g_slotKnown = false, g_slotTried = false;

Word Read(Word address)
{
    Word v;
    std::memcpy(&v, reinterpret_cast<const void*>(address), sizeof(v));
    return v;
}

std::uint32_t Opcode(Word effect)
{
    std::uint32_t v;
    std::memcpy(&v, reinterpret_cast<const void*>(effect + kEffOpcode), 4);
    return v;
}

Word Dispatch(Word effect, Word sprite)
{
    const auto it = g_originals.find(Read(effect));
    if (it == g_originals.end())
        return 0;  // cannot happen: only hooked vtables point here
    const auto original = reinterpret_cast<EffectApplyFn>(it->second);
    const auto e = g_entries.find(Opcode(effect));
    if (e == g_entries.end() || !e->second.handler)
        return original(effect, sprite);
    return e->second.handler(effect, sprite, original);
}

bool HookVtable(Word vptr, Entry& entry)
{
    const Word base = EngineImageBase();
    const Word slot = vptr + static_cast<Word>(g_applySlot);
    const Word apply = Read(slot);
    const Word hook = reinterpret_cast<Word>(&Dispatch);
    if (apply == hook)
        return true;  // the class is already hooked for another opcode
    if (!vptr || vptr < base || !apply || apply < base) {
        Log("Opcode %s: effect without an engine vtable, not hooked", entry.name);
        return false;
    }
    if (!platform::PatchCode(reinterpret_cast<void*>(slot), &hook, sizeof(hook))) {
        Log("Opcode %s: ApplyEffect slot not writable, not hooked", entry.name);
        return false;
    }
    g_originals[vptr] = apply;
    Log("Opcode %s: ApplyEffect slot at +0x%llx hooked (function +0x%llx)", entry.name,
        static_cast<unsigned long long>(slot - base), static_cast<unsigned long long>(apply - base));
    return true;
}

} // namespace

void RegisterOpcodeApply(std::uint32_t opcode, EffectApplyHandler handler, EffectWants wants, const char* name)
{
    Entry& e = g_entries[opcode];
    e.handler = handler;
    e.wants = wants;
    e.name = name;
}

void NoteOpcodeApplyEffect(std::uintptr_t effect)
{
    if (!effect || g_entries.empty())
        return;
    const auto it = g_entries.find(Opcode(effect));
    if (it == g_entries.end() || it->second.tried || (it->second.wants && !it->second.wants(effect)))
        return;
    if (!g_slotTried) {
        g_slotTried = true;
        g_slotKnown = engineTypes.Const("CGameEffect.vtable.apply", g_applySlot);
    }
    if (!g_slotKnown)
        return;
    it->second.tried = true;  // one try: a refusal is logged once
    it->second.hooked = HookVtable(Read(effect), it->second);
}

EffectApplyFn OriginalApplyOf(std::uintptr_t effect)
{
    if (!effect)
        return nullptr;
    const auto it = g_originals.find(Read(effect));
    return it == g_originals.end() ? nullptr : reinterpret_cast<EffectApplyFn>(it->second);
}

} // namespace iex
