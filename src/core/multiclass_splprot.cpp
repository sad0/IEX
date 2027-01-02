// Opcode 326 class lists for IEX classes (splprot_class.h, docs/MULTICLASS.md "Class lists of opcode 326"). Called by
// the opcode 326 wrapper (eeex_opcodes.cpp) when the engine's own test, which compares class IDs, says no.
#include "iex_core.h"
#include "log.h"
#include "multiclass.h"
#include "multiclass_internal.h"
#include "splprot_class.h"

#include <map>
#include <string>
#include <tuple>

namespace iex {

namespace multiclass {

namespace {

constexpr std::uint32_t kObjectTypeAI = 0x30;  // CGameObject::m_typeAI, same on both builds
constexpr std::uint32_t kEffParam1 = 0x1c, kEffParam2 = 0x20, kEffRes = 0x30, kEffSourceRes = 0x94;
constexpr int kTypeSpl = 0x3EE, kType2da = 0x3F4;

// Data of a game resource (CRes data +0x40 and size +0x48 on both builds), nullptr when there is none. The demand is
// kept, as in lua_resources.cpp.
const std::uint8_t* ResourceData(const char* name, int type, std::size_t& size)
{
    static const auto makeResRef = reinterpret_cast<void (*)(void*, const char*)>(Sym("_ZN7CResRefC1EPKc"));
    static const auto getResObject =
        reinterpret_cast<void* (*)(const void*, int, bool)>(Sym("_Z16dimmGetResObjectRK7CResRefib"));
    static const auto demand = reinterpret_cast<void* (*)(void*)>(Sym("_ZN4CRes6DemandEv"));
    size = 0;
    if (!makeResRef || !getResObject || !demand || !*name)
        return nullptr;
    alignas(8) char resRef[8];
    makeResRef(resRef, name);
    void* res = getResObject(resRef, type, false);
    if (!res)
        return nullptr;
    demand(res);
    const auto base = reinterpret_cast<Word>(res);
    const auto* data = Read<const std::uint8_t*>(base + 0x40);
    size = data ? Read<std::uint32_t>(base + 0x48) : 0;
    return data;
}

const std::vector<SplprotRow>& Rows()
{
    static const std::vector<SplprotRow> rows = [] {
        std::size_t size = 0;
        const auto* data = ResourceData("SPLPROT", kType2da, size);
        return ParseSplprot(reinterpret_cast<const char*>(data), size);
    }();
    return rows;
}

struct ListKey {
    std::string source, res;
    std::int32_t param1 = 0, param2 = 0;
    bool operator<(const ListKey& o) const
    {
        return std::tie(source, res, param1, param2) < std::tie(o.source, o.res, o.param1, o.param2);
    }
};

const std::vector<ClassListEntry>& ListOf(const ListKey& key, const std::uint8_t res[8])
{
    static std::map<ListKey, std::vector<ClassListEntry>> cache;
    const auto it = cache.find(key);
    if (it != cache.end())
        return it->second;
    std::size_t size = 0;
    const auto* data = ResourceData(key.source.c_str(), kTypeSpl, size);
    std::vector<ClassListEntry> list = ClassListOf(data, size, key.param1, key.param2, res);
    if (list.empty())
        list.push_back({key.param1, key.param2});  // not from a spell (creature file, item): the effect alone
    return cache.emplace(key, std::move(list)).first->second;
}

std::string ResRefAt(Word address)
{
    char name[9] = {};
    std::memcpy(name, reinterpret_cast<const void*>(address), 8);
    return name;
}

} // namespace

} // namespace multiclass

bool MulticlassClassListGives(std::uintptr_t effect, std::uintptr_t creature, bool (*engine)(int, std::uintptr_t, std::uintptr_t, int),
                              std::uintptr_t other)
{
    using namespace multiclass;
    const Row* r = MulticlassInstalled() && creature ? Find(Read<std::uint8_t>(creature + kObjectTypeAI + kTypeClass)) : nullptr;
    if (!r)
        return false;
    const auto param1 = Read<std::int32_t>(effect + kEffParam1);
    const auto param2 = Read<std::int32_t>(effect + kEffParam2);
    if (!TestsEngineClass(Rows(), param2, param1))
        return false;
    std::uint8_t res[8];
    std::memcpy(res, reinterpret_cast<const void*>(effect + kEffRes), 8);
    const auto& list = ListOf({ResRefAt(effect + kEffSourceRes), ResRefAt(effect + kEffRes), param1, param2}, res);
    const auto as = [&](std::int32_t p1, std::int32_t p2, std::uint8_t cls) {
        return MatchesAsClass(Rows(), p2, p1, cls, [&](int row) { return engine(row, creature, other, p1); });
    };
    bool self[3] = {}, any[3] = {}, namesMulticlass = false;
    for (const ClassListEntry& e : list)
        namesMulticlass = namesMulticlass || (TestsEngineClass(Rows(), e.param2, e.param1) && IsEngineMulticlass(e.param1));
    for (int i = 0; i < r->count; ++i) {
        self[i] = any[i] = as(param1, param2, r->sub[i]);
        for (const ClassListEntry& e : list)
            any[i] = any[i] || as(e.param1, e.param2, r->sub[i]);
    }
    const bool gives = ClassListGives(r->count, self, any, Opt().items == ItemRule::Additive, namesMulticlass);
    static bool logged = false;
    if (gives && !logged) {
        logged = true;
        Log("Multiclass: opcode 326 class lists are read by the parts of an IEX class (first: %s, spell %s)", r->name,
            ResRefAt(effect + kEffRes).c_str());
    }
    return gives;
}

} // namespace iex
