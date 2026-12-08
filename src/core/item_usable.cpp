// itemClassUsable hook point (hook_points.h): the class / kit test of an item, CInfGame::CheckItemUsableByClass,
// at its two calls that know the sprite:
//   view   CInfGame::CheckItemUsable(CGameSprite*, CItem*, unsigned&, int)   (inventory: red item, can't use)
//   equip  CInfGame::SwapItemPersonal(..., CGameSprite*)                     (putting the item in a slot)
// When the engine says no (0), the listeners get (sprite, item); one true makes the item usable: the call returns
// 1 and its feedback string (the unsigned& argument) becomes -1 (no message), as Skills and Abilities' Favored Soul
// does with its EEex asm (M_MOFSWP.lua: labels MOFS-WeaponClassCheck / MOFS-EquipClassCheck + 13).
//
// Engine evidence (Baldur.exe 2.7.3 sha256 b51093a4..., BaldursGateII 2.7.3 Linux), from the binaries:
//   win64  view  rva 0x271c76 in CheckItemUsable 0x2718b0, sprite r14; equip rva 0x29025f in SwapItemPersonal
//          0x28ff20, sprite r15. Both match the mod's InfinityLoader.db patterns (13 bytes, then the E8), each
//          pattern found once in the image. Item = rdx, feedback = 7th argument [rsp+0x30].
//   linux  view  0x2eb69f in CheckItemUsable 0x2eb250, sprite rbx; equip 0x2e9b72 in SwapItemPersonal 0x2e92d0,
//          sprite rbx. Item = rsi, feedback = 7th argument [rsp] (pushed last before the call).
// The other two calls of CheckItemUsableByClass (Linux 0x32bb89, 0x34d381) are not hooked, as with the mod.
// Sites and sprite locations are symbols of the engine description (IEX_Site_ItemClassView / Equip,
// IEX_ItemClassLoc_ViewSprite / EquipSprite).
#include "native_hooks_internal.h"

#include "hook_points.h"
#include "log.h"
#include "lua_api.h"
#include "lua_objects.h"
#include "reg_hook.h"

#include <cstdint>
#include <cstring>
#include <string>

namespace iex {

namespace {

using nh::Word;

constexpr const char* kCheckByClass = "_ZN8CInfGame22CheckItemUsableByClassEP5CItemhhhiRjj";
constexpr const char* kSites[2] = {"IEX_Site_ItemClassView", "IEX_Site_ItemClassEquip"};
constexpr const char* kSpriteLocs[2] = {"IEX_ItemClassLoc_ViewSprite", "IEX_ItemClassLoc_EquipSprite"};

#ifdef _WIN32
// The 13 bytes before each call (the mod's patterns without the E8).
constexpr std::uint8_t kBefore0[] = {0x48, 0x89, 0x74, 0x24, 0x30, 0x89, 0x5C, 0x24, 0x28, 0x88, 0x44, 0x24, 0x20};
constexpr std::uint8_t kBefore1[] = {0x4C, 0x89, 0x74, 0x24, 0x30, 0x89, 0x5C, 0x24, 0x28, 0x88, 0x44, 0x24, 0x20};
constexpr std::uint32_t kItemLoc = 0x10000 | kRdx;
constexpr std::uint32_t kFeedbackLoc = 0x30000 | 0x30;
#else
// push rax ; push r12   /   push qword ptr [rbp-0x108]
constexpr std::uint8_t kBefore0[] = {0x50, 0x41, 0x54};
constexpr std::uint8_t kBefore1[] = {0xFF, 0xB5, 0xF8, 0xFE, 0xFF, 0xFF};
constexpr std::uint32_t kItemLoc = 0x10000 | kRsi;
constexpr std::uint32_t kFeedbackLoc = 0x30000 | 0x00;
#endif
const std::uint8_t* const kBefore[2] = {kBefore0, kBefore1};
constexpr std::size_t kBeforeSize[2] = {sizeof(kBefore0), sizeof(kBefore1)};

std::uint32_t g_spriteLoc[2] = {};
int g_sites = 0;

// Final target of an IEX call-site thunk (jmp qword ptr [rip+0] ; imm64), else `target` itself.
Word Resolve(Word target)
{
    const auto* b = reinterpret_cast<const std::uint8_t*>(target);
    if (b[0] == 0xFF && b[1] == 0x25 && b[2] == 0 && b[3] == 0 && b[4] == 0 && b[5] == 0) {
        Word w;
        std::memcpy(&w, b + 6, sizeof(w));
        return w;
    }
    return target;
}

void HandleClassCheck(RegContext& ctx, const RegHookSite& site)
{
    ctx.rax = CallOriginal(ctx, site);
    if (static_cast<std::uint32_t>(ctx.rax) != 0 || !hp::Active(hp::kItemClassUsable))
        return;
    const int which = static_cast<int>(reinterpret_cast<std::intptr_t>(site.user));
    std::uint64_t* sprite = LocatePointer(ctx, g_spriteLoc[which]);
    std::uint64_t* item = LocatePointer(ctx, kItemLoc);
    std::uint64_t* feedback = LocatePointer(ctx, kFeedbackLoc);
    if (!sprite || !item || !feedback || !*sprite || !*item)
        return;
    if (!hp::FireBool(hp::kItemClassUsable, [&](lua_State* L) {
            PushObject(L, static_cast<Word>(*sprite), engineTypes.Get("CGameSprite"));
            PushObject(L, static_cast<Word>(*item), engineTypes.Get("CItem"));
            return 2;
        }))
        return;
    if (*feedback)
        *reinterpret_cast<std::uint32_t*>(static_cast<Word>(*feedback)) = 0xFFFFFFFFu;
    ctx.rax = 1;
}

bool Install(std::string& why, Word, Word)
{
    const Word fn = nh::Sym(kCheckByClass);
    if (!fn) {
        why = "CInfGame::CheckItemUsableByClass not in the engine description";
        return false;
    }
    g_sites = 0;
    for (int i = 0; i < 2; ++i) {
        const Word s = nh::Sym(kSites[i]);
        g_spriteLoc[i] = engineTypes.Symbol(kSpriteLocs[i]);
        if (!s || !g_spriteLoc[i]) {
            why = std::string(kSites[i]) + " not in the engine description";
            continue;
        }
        if (!nh::BytesAre(s - kBeforeSize[i], kBefore[i], kBeforeSize[i]) || Resolve(CallTarget(s)) != fn) {
            why = std::string(kSites[i]) + ": unexpected code (patched by something else?)";
            continue;
        }
        if (HookCallSiteRegs(s, &HandleClassCheck, reinterpret_cast<void*>(static_cast<std::intptr_t>(i))))
            ++g_sites;
    }
    hp::SetSites(hp::kItemClassUsable, g_sites);
    if (g_sites != 2)
        Log("[hooks] itemClassUsable: %d of 2 CheckItemUsableByClass sites hooked%s%s", g_sites,
            why.empty() ? "" : ": ", why.c_str());
    return g_sites > 0;
}

bool Available() { return nh::Sym(kSites[0]) && nh::Sym(kSites[1]) && nh::Sym(kCheckByClass); }

} // namespace

void RegisterItemUsablePoint()
{
    hp::SetInstaller(hp::kItemClassUsable, &Install, &Available);
}

} // namespace iex
