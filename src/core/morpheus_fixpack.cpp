// Hook points of morpheus562's Engine-Level Fixpack (morpheus-tweaks #11), docs/MORPHEUS_FIXPACK.md. The mod
// patches each place in Windows machine code (EEex_Hook*WithLabels after checking the bytes around a label of its
// .db files); IEX gives the same behaviour from C++, at one engine call per point, on Windows and Linux:
//
//   moSummonPools        (switch) opcode 67, CGameEffectSummon::ApplyEffect, NORMAL summon limit: DEVAGOOD,
//                        DEVAEVIL, PLANGOOD, PLANEVIL (already counted by the CELESTIAL limit) and WISH01 / WISH02
//                        are not refused by it (M_MOSUM.lua, label MO-SummonNormalCount)
//   moScribeSchool       (switch) opcode 147, CGameEffectLearnSpell::ApplyEffect: a wizard (caster type 1) without
//                        a school (0) or a generalist (9) learns scrolls with the unmodified threshold, no +/-15
//                        (M_MOSCRB.lua, label MO-ScribeSchoolCheck)
//   moSeqRange           (listener, anyTrue) CGameAIBase::FireSpell range test of the three FireSpell calls of
//                        CContingencyList::TriggerSequencer, creature-targeted ability, both objects sprites: out of
//                        range, the ability range + 2 tiles is accepted (as a direct cast), then the listeners get
//                        (caster, target, max(dx^2, dy^2) in tiles); true = in range (M_MOSQRG.lua: MO_SeqInContact,
//                        labels MO-SeqFirstFireCall / MO-SeqRangeAccepted)
//   moSimulacrumBook     (switch, Windows only) the wizard spellbook's sprite for a portrait: its projected image
//                        only when the image is not a Simulacrum (opcode 237 type 3) or is the first selected
//                        creature (M_MOSIMB.lua, label MO-SimulacrumBookOwner). Linux inlines this lookup in 17
//                        CScreenWizSpell places: not done there.
//   moBoltPath           (listener, anyTrue) travelling CProjectileArea of a Lightning Bolt type: at arrival the
//                        segment that reached the target becomes its stored direction (m_initialVector), and its
//                        continuation ray uses that direction instead of the line to the target object. Listeners
//                        get (projectile type) once per type; true = a bolt (M_MOBOLT.lua, labels MO-BoltArrival /
//                        MO-BoltRayDirection; IEX's listener IEX_MoBoltPath_IsBolt reads LIGHTB, LIGHTBO, IDPRO40
//                        from PROJECTL.IDS)
//   moShieldDelivery     (listener) CProjectile::DeliverEffects to a sprite with a decrementing secondary-type ward
//                        (op 226), before its effects are queued: (sprite, projectile) (M_MOSSHD.lua:
//                        MO_ShieldDelivery, label MO-ShieldDelivery). win rva 0x22f17a `mov rsi,[rdi+0x80]`
//                        (sprite [rsp+0x60]); linux 0x277e00 `mov rbx,[r12+0x78]` (sprite [rsp]).
//   moShieldCheck        (listener, anyTrue) CGameEffect::CheckAdd, the effect's secondary type is on the ward
//                        list: (sprite, effect) -> true = not immune (M_MOSSHD.lua: MO_ShieldAlreadySpent, label
//                        MO-ShieldImmunity). win rva 0x1ccc49 call (sprite r14, effect rdi); linux 0x1eea6d call
//                        CImmunitiesSchoolAndSecondaryDecrementing::OnList (sprite [rbp-0x148], effect rbx).
//   moBackstabDex        (switch, Linux) CGameSprite::Hit 0x431ecb: an invisible backstabber's threshold gets the
//                        DEXMOD AC entry only when negative (Windows: M_MOBSDX.lua's own bytes)
//   moNpcItemSlot        (switch, Linux) CGameAIBase::CreateItem 0x54b9a0: the non-party slot search skips the
//                        magical-weapon slot (Windows: M_MONPIT.lua)
//   moTriggerScope       (switch, Linux) CAICondition::Hold 0x56c41d: a TriggerOverride whose actor is missing
//                        consumes only its own condition (Windows: M_MOTRIG.lua)
//   moSaveFeedback       (switch) CGameEffect::CheckSave: the save message names the category that won after all
//                        bonuses (5 category blocks + the report test; win rva 0x1cd6bd.. / 0x1cd8fb, linux
//                        0x1d2ee1.. / 0x1d30e9). M_MOSVFB.lua cannot run under IEX (it needs EEex_JITNear): IEX
//                        turns the point on when the mod's file is installed (lua/IEX_HookRequests.lua)
//   moCoastFog           (listener, value) CFog::Initialize: the global fog variable the engine found (a CVariable
//                        address, 0 if none); listeners get (area, address) and may return another address (or 0)
//                        (M_MOFOG.lua: MO_ResolveCoastFog, label MO-FogSelector)
//
// Engine evidence (Baldur.exe 2.7.3, BaldursGateII 2.7.3 Linux), from the binaries; the Windows sites are the
// mod's labels (+ its .db offsets), each pattern found once in the image:
//   moSummonPools       win rva 0x1c86ca: call CInfGame::GetNumSummoned (count in eax; limit in ebx, from
//                       CRuleTables::GetSummonLimit; cmp eax,ebx ; jl allowed). Effect in r14.
//                       linux 0x1ddc0b: call CRuleTables::GetSummonLimit (limit in eax; count in r15d;
//                       cmp r15d,eax ; jl allowed). Effect in r14.
//   moScribeSchool      win rva 0x1b7c2c / linux 0x1cf07a: call CSpell::GetSchool (scroll school in al); then the
//                       engine compares it with the caster's school (win bl, linux [rsp+0x1f]) and adds 15 to the
//                       threshold (win [rsp+0x60], linux [rsp+0x20]) when equal, else subtracts 15. Caster type
//                       (CSpell::GetCasterType): win ebp, linux word [rsp+8].
//                       Unmodified = the equal path with the threshold lowered by 15 first.
//   moSeqRange          win rva 0x16ae7c: `jle` after `cmp r8d, ecx` (r8d = dx^2 + dy^2 in tiles, ecx = range^2,
//                       r11d = dy^2; ability rdi, objects r14 / rsi; FireSpell's return address [rbp+0xb8]).
//                       linux 0x559ef8: `jge` after `cmp eax, edx` (edx = dx^2 + dy^2, eax = range^2, esi = dx^2;
//                       ability r14, objects r12 / r15; return address [rbp+8]). Ability: +0xc target type,
//                       +0xe range. TriggerSequencer's calls: symbols IEX_MoSeqFireRet0..2 (return addresses).
//   moSimulacrumBook    win rva 0x2e9412: call CGameObjectArray::GetShare(image id, &image) after the portrait's
//                       sprite was found ([rsp+0x30]); image at [rsp+0x38]; al = 0 found. Opcode 237's type:
//                       stat PUPPETMASTERTYPE (139) of the image's active stats (CDerivedStats::GetAtOffset).
//   moCoastFog          win rva 0x25c4bf / linux 0x2caafe: call CVariableHash::FindKey(game globals, name) in
//                       CFog::Initialize; area: win [rsp+0x58], linux [rbp-0xc0].
//   moBoltPath          win rva 0x228b87: `mov [rdi+0xc],r8d ; mov [rdi+0x10],edx` (new position = target) before
//                       the OnArrival virtual call, projectile rdi; linux 0x28cf30: `mov rax,[rbx] ; movq [rbx+0xc],
//                       xmm0` in CProjectileBAM::AIUpdate (xmm0 = the target point [rbx+0xf0]).
//                       Ray: win rva 0x233652 `lea rdx,[rbp+0x58] ; mov [rbp+0x58],r14 ; call GetShare`, +17 the
//                       stored-direction path; linux 0x287a6c / 0x287c35 `test al,al ; je` after GetShare in
//                       CProjectileArea::RayAreaEffect (taken: direction from the object). Fields: type win 0x60 /
//                       linux 0x5c, m_initialVector 0x49c / 0x494, m_posDelta 0xd4 / 0xcc (CProjectile::
//                       DecodeProjectile, CProjectileBAM::AIUpdate, RayAreaEffect).
// Sites: symbols IEX_Site_Mo* of the engine description, targets IEX_Target_Mo*.
// The fixpack's Simulacrum fix (M_MOSIML.lua) is IEX's engine fix 9 (engine_fixes.cpp, docs/ENGINE_FIXES.md): its
// request is routed there (lua/IEX_AsmSites.lua, status feature), no point here.
#include "native_hooks_internal.h"

#include "hook_points.h"
#include "iex_core.h"
#include "log.h"
#include "platform_memory.h"
#include "lua_api.h"
#include "lua_objects.h"
#include "reg_hook.h"

#include <cctype>
#include <cstdint>
#include <cstring>
#include <string>

namespace iex {

namespace {

using nh::Word;

struct SiteDesc {
    const char* site;
    const char* target;
    std::uint8_t before[8];
    std::size_t beforeSize;
    std::uint8_t after[8];
    std::size_t afterSize;
};

// Code sites (HookCodeSiteRegs): the replaced instruction and the bytes before it.
struct CodeDesc {
    const char* site;
    std::uint8_t before[4];
    std::size_t beforeSize;
    std::uint8_t code[6];
    std::size_t size;
};

#ifdef _WIN32
const CodeDesc kSeqRange = {"IEX_Site_MoSeqRange", {0x44, 0x3B, 0xC1}, 3, {0x0F, 0x8E, 0xAF, 0x00, 0x00, 0x00}, 6};
const SiteDesc kSimBook = {"IEX_Site_MoSimBook", "IEX_Target_MoSimBook", {0x48, 0x8D, 0x54, 0x24, 0x38}, 5,
                           {0x84, 0xC0, 0x48, 0x8B, 0x44, 0x24, 0x38, 0x74}, 8};
#else
const CodeDesc kSeqRange = {"IEX_Site_MoSeqRange", {0x39, 0xD0}, 2, {0x0F, 0x8D, 0x55, 0xFE, 0xFF, 0xFF}, 6};
#endif

#ifdef _WIN32
const SiteDesc kSummon = {"IEX_Site_MoSummon", "IEX_Target_MoSummon", {0x48, 0x8B, 0xCF, 0x8B, 0xD8}, 5,
                          {0x3B, 0xC3, 0x7C}, 3};
const SiteDesc kScribe = {"IEX_Site_MoScribe", "IEX_Target_MoScribe", {0x48, 0x8B, 0xCF, 0x0F, 0xB6, 0xD8}, 6,
                          {0x3A, 0xD8, 0x8B, 0x44, 0x24, 0x60, 0x75}, 7};
const SiteDesc kFog = {"IEX_Site_MoFog", "IEX_Target_MoFog", {0x48, 0x8D, 0x8B, 0x48, 0x92, 0x00, 0x00}, 7,
                       {0x48, 0x85, 0xC0, 0x74}, 4};
constexpr std::uint32_t kFogArea = 0x30000 | 0x58;
#else
const SiteDesc kSummon = {"IEX_Site_MoSummon", "IEX_Target_MoSummon", {0x48, 0x89, 0xDE, 0x4C, 0x89, 0xE7}, 6,
                          {0x48, 0x89, 0xDF, 0x41, 0x39, 0xC7, 0x0F, 0x8C}, 8};
const SiteDesc kScribe = {"IEX_Site_MoScribe", "IEX_Target_MoScribe", {0x48, 0x89, 0xDF, 0x88, 0x44, 0x24, 0x1F}, 7,
                          {0x89, 0xC2, 0x8B, 0x44, 0x24, 0x20, 0x38, 0x54}, 8};
const SiteDesc kFog = {"IEX_Site_MoFog", "IEX_Target_MoFog", {0x48, 0x89, 0xDE, 0x4C, 0x89, 0xE7}, 6,
                       {0x49, 0x89, 0xC5}, 3};
constexpr std::uint32_t kFogArea = 0x20000 | (0x10000 - 0xc0);
#endif

std::uint32_t g_effectRes = 0;   // CGameEffect.m_res

// The first few changes of each point go to IEX.log (field reports, tests).
int g_logged[11] = {};
bool LogMore(int i) { return g_logged[i] < 5 && ++g_logged[i]; }

// The summons that keep only the CELESTIAL limit (or none): the mod's list. A resref matches case-insensitively,
// a NUL counting as a space; for a 6-letter name its 8th byte is not compared (old files may leave padding there).
bool SeparateSummon(const char* res)
{
    static const char* const kNames[] = {"DEVAGOOD", "DEVAEVIL", "PLANGOOD", "PLANEVIL", "WISH01", "WISH02"};
    for (const char* name : kNames) {
        const std::size_t len = std::strlen(name);
        const std::size_t compare = len == 6 ? 7 : 8;
        bool same = true;
        for (std::size_t i = 0; i < compare && same; ++i) {
            const char want = i < len ? name[i] : ' ';
            char c = res[i] == 0 ? ' ' : static_cast<char>(std::toupper(static_cast<unsigned char>(res[i])));
            same = c == want;
        }
        if (same)
            return true;
    }
    return false;
}

void HandleSummon(RegContext& ctx, const RegHookSite& site)
{
    ctx.rax = CallOriginal(ctx, site);
    if (!hp::Active(hp::kMoSummonPools) || !ctx.r14 || !g_effectRes)
        return;
#ifdef _WIN32
    const auto count = static_cast<std::int32_t>(ctx.rax), limit = static_cast<std::int32_t>(ctx.rbx);
#else
    const auto count = static_cast<std::int32_t>(ctx.r15), limit = static_cast<std::int32_t>(ctx.rax);
#endif
    if (count < limit || !SeparateSummon(reinterpret_cast<const char*>(static_cast<Word>(ctx.r14) + g_effectRes)))
        return;
    if (LogMore(0))
        Log("[hooks] moSummonPools: %.8s allowed past the NORMAL limit (%d of %d)",
            reinterpret_cast<const char*>(static_cast<Word>(ctx.r14) + g_effectRes), count, limit);
#ifdef _WIN32
    ctx.rax = 0x80000000u;  // count < any limit
#else
    ctx.rax = 0x7FFFFFFFu;  // limit > any count
#endif
}

void HandleScribe(RegContext& ctx, const RegHookSite& site)
{
    ctx.rax = CallOriginal(ctx, site);
    if (!hp::Active(hp::kMoScribeSchool))
        return;
#ifdef _WIN32
    const auto casterType = static_cast<std::int32_t>(ctx.rbp);
    const auto school = static_cast<std::uint8_t>(ctx.rbx);
    auto* threshold = reinterpret_cast<std::int32_t*>(ctx.CallerRsp() + 0x60);
#else
    const auto casterType = *reinterpret_cast<const std::int16_t*>(ctx.CallerRsp() + 0x8);
    const auto school = *reinterpret_cast<const std::uint8_t*>(ctx.CallerRsp() + 0x1f);
    auto* threshold = reinterpret_cast<std::int32_t*>(ctx.CallerRsp() + 0x20);
#endif
    if (casterType != 1 || (school != 0 && school != 9))
        return;
    // The engine's "same school" path adds 15: give it the caster's school and take the 15 off first.
    if (LogMore(1))
        Log("[hooks] moScribeSchool: caster school %u, scroll school %u: threshold %d kept", school,
            static_cast<unsigned>(ctx.rax & 0xFF), *threshold);
    *threshold -= 15;
    ctx.rax = (ctx.rax & ~std::uint64_t{0xFF}) | school;
}

void HandleFog(RegContext& ctx, const RegHookSite& site)
{
    ctx.rax = CallOriginal(ctx, site);
    if (!hp::Active(hp::kMoCoastFog))
        return;
    std::uint64_t* area = LocatePointer(ctx, kFogArea);
    if (!area || !*area)
        return;
    std::int64_t v = 0;
    if (hp::FireValue(hp::kMoCoastFog, [&](lua_State* L) {
            PushObject(L, static_cast<Word>(*area), engineTypes.Get("CGameArea"));
            lua.pushinteger(L, static_cast<lua_Integer>(ctx.rax));
            return 2;
        }, v)) {
        if (LogMore(2) && static_cast<std::uint64_t>(v) != ctx.rax)
            Log("[hooks] moCoastFog: fog variable 0x%llx -> 0x%llx", static_cast<unsigned long long>(ctx.rax),
                static_cast<unsigned long long>(v));
        ctx.rax = static_cast<std::uint64_t>(v);
    }
}

bool InstallSite(hp::Point p, const SiteDesc& d, RegHandler handler, std::string& why);

// --- moSeqRange ---
constexpr std::uint8_t kTypeSprite = 0x31;  // CGameObject::TYPE_SPRITE (both builds)
std::uint32_t g_objectType = 0;              // CGameObject.m_objectType
Word g_seqReturns[3] = {};

bool IsSprite(Word object) { return object && *reinterpret_cast<const std::uint8_t*>(object + g_objectType) == kTypeSprite; }

void HandleSeqRange(RegContext& ctx, const RegHookSite& site)
{
#ifdef _WIN32
    const auto dist = static_cast<std::int32_t>(ctx.r8), range2 = static_cast<std::int32_t>(ctx.rcx);
    const auto dy2 = static_cast<std::int32_t>(ctx.r11);
    const auto dx2 = dist - dy2;
    const Word ability = static_cast<Word>(ctx.rdi), caster = static_cast<Word>(ctx.r14),
               target = static_cast<Word>(ctx.rsi);
    const Word ret = *reinterpret_cast<const Word*>(ctx.rbp + 0xb8);
#else
    const auto dist = static_cast<std::int32_t>(ctx.rdx), range2 = static_cast<std::int32_t>(ctx.rax);
    const auto dx2 = static_cast<std::int32_t>(ctx.rsi);
    const auto dy2 = dist - dx2;
    const Word ability = static_cast<Word>(ctx.r14), caster = static_cast<Word>(ctx.r12),
               target = static_cast<Word>(ctx.r15);
    const Word ret = *reinterpret_cast<const Word*>(ctx.rbp + 8);
#endif
    bool inRange = dist <= range2;  // the engine's test
    if (!inRange && hp::Active(hp::kMoSeqRange) && ability && (ret == g_seqReturns[0] || ret == g_seqReturns[1] ||
                                                               ret == g_seqReturns[2]) &&
        *reinterpret_cast<const std::uint8_t*>(ability + 0xc) == 1 && IsSprite(caster) && IsSprite(target)) {
        const std::int64_t reach = *reinterpret_cast<const std::uint16_t*>(ability + 0xe) + 2;
        if (static_cast<std::uint32_t>(dist) <= reach * reach) {
            inRange = true;
        } else {
            const auto tiles = static_cast<std::uint32_t>(dx2) > static_cast<std::uint32_t>(dy2) ? dx2 : dy2;
            inRange = hp::FireBool(hp::kMoSeqRange, [&](lua_State* L) {
                PushObject(L, caster, engineTypes.Get("CGameSprite"));
                PushObject(L, target, engineTypes.Get("CGameSprite"));
                lua.pushinteger(L, static_cast<std::uint32_t>(tiles));
                return 3;
            });
        }
        if (inRange && LogMore(3))
            Log("[hooks] moSeqRange: sequencer spell accepted at %d (range^2 %d)", dist, range2);
    }
    if (inRange)
        ctx.returnAddress = site.original;  // the jump's target
}

bool InstSeqRange(std::string& why, Word, Word)
{
    g_objectType = nh::FieldOffset("CGameObject", "m_objectType");
    const Word s = nh::Sym(kSeqRange.site);
    for (int i = 0; i < 3; ++i) {
        const std::string name = "IEX_MoSeqFireRet" + std::to_string(i);
        g_seqReturns[i] = nh::Sym(name.c_str());
    }
    if (!s || !g_objectType || !g_seqReturns[0] || !g_seqReturns[1] || !g_seqReturns[2]) {
        why = "moSeqRange sites not in the engine description";
        return false;
    }
    // TriggerSequencer's three calls must reach FireSpell (the one holding the range test)
    const Word fire = CallTarget(g_seqReturns[0] - 5);
    if (!nh::BytesAre(s - kSeqRange.beforeSize, kSeqRange.before, kSeqRange.beforeSize) ||
        !nh::BytesAre(s, kSeqRange.code, kSeqRange.size) || !fire || CallTarget(g_seqReturns[1] - 5) != fire ||
        CallTarget(g_seqReturns[2] - 5) != fire || s < fire || s > fire + 0x1000) {
        why = "IEX_Site_MoSeqRange: unexpected code (patched by something else?)";
        Log("[hooks] moSeqRange: %s", why.c_str());
        return false;
    }
    std::int32_t rel;
    std::memcpy(&rel, reinterpret_cast<const void*>(s + 2), 4);
    if (!HookCodeSiteRegs(s, kSeqRange.size, &HandleSeqRange, nullptr, s + 6 + rel)) {
        why = "IEX_Site_MoSeqRange: hook failed";
        return false;
    }
    hp::SetSites(hp::kMoSeqRange, 1);
    return true;
}

bool AvSeqRange() { return nh::Sym(kSeqRange.site) && nh::Sym("IEX_MoSeqFireRet2"); }

// --- moSimulacrumBook (Windows) ---
#ifdef _WIN32
using GetAtOffsetFn = int (*)(Word stats, short id);
GetAtOffsetFn g_getAtOffset = nullptr;
std::uint32_t g_useDerived = 0, g_derived = 0, g_temp = 0, g_id = 0, g_gameField = 0, g_groupHead = 0;
Word g_chitin = 0;

void HandleSimBook(RegContext& ctx, const RegHookSite& site)
{
    ctx.rax = CallOriginal(ctx, site);
    if (static_cast<std::uint8_t>(ctx.rax) != 0 || !hp::Active(hp::kMoSimulacrumBook))
        return;
    const Word image = *reinterpret_cast<const Word*>(ctx.CallerRsp() + 0x38);
    if (!image)
        return;
    const Word stats = image + (*reinterpret_cast<const std::int32_t*>(image + g_useDerived) ? g_derived : g_temp);
    if (g_getAtOffset(stats, 139) != 3)  // PUPPETMASTERTYPE: 3 = Simulacrum
        return;
    const Word chitin = *reinterpret_cast<const Word*>(g_chitin);
    const Word game = chitin ? *reinterpret_cast<const Word*>(chitin + g_gameField) : 0;
    if (!game)
        return;
    const Word head = *reinterpret_cast<const Word*>(game + g_groupHead);
    const bool selected = head && *reinterpret_cast<const std::int32_t*>(head + 0x10) ==
                                      *reinterpret_cast<const std::int32_t*>(image + g_id);
    if (selected)
        return;
    if (LogMore(4))
        Log("[hooks] moSimulacrumBook: Simulacrum not selected, spellbook shows its caster");
    ctx.rax = (ctx.rax & ~std::uint64_t{0xFF}) | 1;  // "no image": the portrait's own sprite
}

bool InstSimBook(std::string& why, Word, Word)
{
    g_getAtOffset = reinterpret_cast<GetAtOffsetFn>(nh::Sym("_ZN13CDerivedStats11GetAtOffsetEs"));
    g_chitin = nh::Sym("g_pBaldurChitin");
    g_useDerived = nh::FieldOffset("CGameSprite", "m_useDerivedStats");
    g_derived = nh::FieldOffset("CGameSprite", "m_derivedStats");
    g_temp = nh::FieldOffset("CGameSprite", "m_tempStats");
    g_id = nh::FieldOffset("CGameObject", "m_id");
    g_gameField = nh::FieldOffset("CBaldurChitin", "m_pObjectGame");
    const std::uint32_t group = nh::FieldOffset("CInfGame", "m_group");
    const std::uint32_t members = nh::FieldOffset("CAIGroup", "m_memberList");
    const std::uint32_t headField = nh::FieldOffset("CPtrList", "m_pNodeHead");
    if (!g_getAtOffset || !g_chitin || !g_useDerived || !g_derived || !g_temp || !g_id || !g_gameField || !group ||
        !members || !headField) {
        why = "moSimulacrumBook fields not in the engine description";
        return false;
    }
    g_groupHead = group + members + headField;
    return InstallSite(hp::kMoSimulacrumBook, kSimBook, &HandleSimBook, why);
}

bool AvSimBook() { return nh::Sym(kSimBook.site) != 0; }
#else
bool InstSimBook(std::string& why, Word, Word)
{
    why = "Linux: the spellbook image lookup is inlined in 17 places (not done)";
    return false;
}
bool AvSimBook() { return false; }
#endif

// --- moBoltPath ---
// Fields: CProjectile.m_projectileType (PROJECTL.IDS id, u16), CGameObject.m_pos, CProjectileArea.m_initialVector,
// CProjectile.m_posDelta (both CPoint), the travelling target (CProjectile.m_target, Linux only: the arrival reads
// it back from there instead of xmm0).
struct BoltLayout {
    std::uint32_t type, pos, vector, delta, target;
};
#ifdef _WIN32
constexpr BoltLayout kBolt = {0x60, 0xc, 0x49c, 0xd4, 0xf8};
const std::uint8_t kBoltArrivalCode[] = {0x44, 0x89, 0x47, 0x0C, 0x89, 0x57, 0x10};  // mov [rdi+0xc],r8d; mov [rdi+0x10],edx
const std::uint8_t kBoltArrivalAfter[] = {0x48, 0x8B, 0x07, 0x48, 0x8B, 0xCF, 0xFF, 0x90, 0xD8, 0x00, 0x00, 0x00};
const std::uint8_t kBoltRayCode[] = {0x48, 0x8D, 0x55, 0x58, 0x4C, 0x89, 0x75, 0x58};  // lea rdx,[rbp+0x58]; mov [rbp+0x58],r14
const std::uint8_t kBoltRayVector[] = {0x48, 0x8B, 0x87, 0x9C, 0x04, 0x00, 0x00, 0xEB, 0x57};  // at +17
#else
constexpr BoltLayout kBolt = {0x5c, 0xc, 0x494, 0xcc, 0xf0};
const std::uint8_t kBoltArrivalCode[] = {0x48, 0x8B, 0x03, 0x66, 0x0F, 0xD6, 0x43, 0x0C};  // mov rax,[rbx]; movq [rbx+0xc],xmm0
const std::uint8_t kBoltArrivalAfter[] = {0x48, 0x89, 0xDF, 0xFF, 0x90, 0xE0, 0x00, 0x00, 0x00};
const std::uint8_t kBoltRayCode[] = {0x84, 0xC0, 0x0F, 0x84};  // test al,al; je rel32 (after CGameObjectArray::GetShare)
const std::uint8_t kBoltRayVector[] = {0x66, 0x0F, 0xD6};      // unused on Linux
#endif
Word g_areaVt = 0;
std::uint8_t g_boltType[65536];  // 0 not asked yet, 1 no, 2 a bolt

bool IsBolt(Word proj)
{
    if (!proj || !hp::Active(hp::kMoBoltPath) || *reinterpret_cast<const Word*>(proj) != g_areaVt)
        return false;
    const std::uint16_t t = *reinterpret_cast<const std::uint16_t*>(proj + kBolt.type);
    std::uint8_t& known = g_boltType[t];
    if (!known) {
        known = hp::FireBool(hp::kMoBoltPath, [&](lua_State* L) {
                    lua.pushinteger(L, t);
                    return 1;
                })
                    ? 2
                    : 1;
        if (known == 2)
            Log("[hooks] moBoltPath: projectile type %u keeps its incoming direction", static_cast<unsigned>(t));
    }
    return known == 2;
}

void HandleBoltArrival(RegContext& ctx, const RegHookSite&)
{
#ifdef _WIN32
    const Word proj = static_cast<Word>(ctx.rdi);
    const auto nx = static_cast<std::int32_t>(ctx.r8), ny = static_cast<std::int32_t>(ctx.rdx);
#else
    const Word proj = static_cast<Word>(ctx.rbx);
    ctx.rax = *reinterpret_cast<const std::uint64_t*>(proj);
    const auto* target = reinterpret_cast<const std::int32_t*>(proj + kBolt.target);  // = xmm0 (loaded from it)
    const std::int32_t nx = target[0], ny = target[1];
#endif
    auto* pos = reinterpret_cast<std::int32_t*>(proj + kBolt.pos);
    if (IsBolt(proj)) {
        std::int32_t dx = nx - pos[0], dy = ny - pos[1];
        if (!dx && !dy) {
            // landed on the target pixel at the previous update: the velocity (4:3 vertical scale) gives the way
            const auto* delta = reinterpret_cast<const std::int32_t*>(proj + kBolt.delta);
            dx = delta[0] * 4;
            dy = delta[1] * 3;
        }
        if (dx || dy) {
            auto* vector = reinterpret_cast<std::int32_t*>(proj + kBolt.vector);
            vector[0] = dx;
            vector[1] = dy;
            if (LogMore(5))
                Log("[hooks] moBoltPath: bolt arrives along (%d, %d)", dx, dy);
        }
    }
    pos[0] = nx;
    pos[1] = ny;
}

void HandleBoltRay(RegContext& ctx, const RegHookSite& site)
{
#ifdef _WIN32
    if (IsBolt(static_cast<Word>(ctx.rdi))) {
        ctx.returnAddress = site.original;  // the stored-direction path (mov rax,[rdi+m_initialVector])
        return;
    }
    ctx.rdx = ctx.rbp + 0x58;
    *reinterpret_cast<std::uint64_t*>(ctx.rbp + 0x58) = ctx.r14;
#else
    // je taken (al = 0, the target object found): the direction from the object; a bolt keeps the stored one
    if (static_cast<std::uint8_t>(ctx.rax) == 0 && !IsBolt(static_cast<Word>(ctx.rbx)))
        ctx.returnAddress = site.original;
#endif
}

bool InstBoltPath(std::string& why, Word, Word)
{
    std::uint64_t vt = 0;
    if (!engineTypes.Const("IEX.proj.vt.CProjectileArea", vt))
        vt = engineTypes.Symbol("CProjectileArea::VFTable");
    const Word arrival = nh::Sym("IEX_Site_MoBoltArrival");
    Word rays[2] = {nh::Sym("IEX_Site_MoBoltRay"), 0};
#ifndef _WIN32
    rays[1] = nh::Sym("IEX_Site_MoBoltRay2");
#endif
    if (!vt || !arrival || !rays[0]) {
        why = "moBoltPath sites not in the engine description";
        return false;
    }
    g_areaVt = EngineImageBase() + vt;
    bool ok = nh::BytesAre(arrival, kBoltArrivalCode, sizeof kBoltArrivalCode) &&
              nh::BytesAre(arrival + sizeof kBoltArrivalCode, kBoltArrivalAfter, sizeof kBoltArrivalAfter);
    Word rayData[2] = {};
    for (int i = 0; i < 2 && ok; ++i) {
        const Word r = rays[i];
        if (!r)
            continue;
#ifdef _WIN32
        ok = nh::BytesAre(r, kBoltRayCode, sizeof kBoltRayCode) && *reinterpret_cast<const std::uint8_t*>(r + 8) == 0xE8 &&
             nh::BytesAre(r + 17, kBoltRayVector, sizeof kBoltRayVector);
        rayData[i] = r + 17;
#else
        ok = nh::BytesAre(r, kBoltRayCode, sizeof kBoltRayCode);
        std::int32_t rel;
        std::memcpy(&rel, reinterpret_cast<const void*>(r + 4), 4);
        rayData[i] = r + 8 + rel;
#endif
    }
    if (!ok) {
        why = "IEX_Site_MoBolt*: unexpected code (patched by something else?)";
        Log("[hooks] moBoltPath: %s", why.c_str());
        return false;
    }
    constexpr std::size_t kRaySize = 8;  // win: lea + mov; linux: test al,al + je rel32
    if (!HookCodeSiteRegs(arrival, sizeof kBoltArrivalCode, &HandleBoltArrival, nullptr, 0)) {
        why = "IEX_Site_MoBoltArrival: hook failed";
        return false;
    }
    int sites = 1;
    for (int i = 0; i < 2; ++i) {
        if (rays[i] && HookCodeSiteRegs(rays[i], kRaySize, &HandleBoltRay, nullptr, rayData[i]))
            ++sites;
    }
    hp::SetSites(hp::kMoBoltPath, sites);
    return true;
}

bool AvBoltPath() { return nh::Sym("IEX_Site_MoBoltArrival") && nh::Sym("IEX_Site_MoBoltRay"); }

// --- moShieldDelivery / moShieldCheck ---
#ifdef _WIN32
const std::uint8_t kShieldDeliverCode[] = {0x48, 0x8B, 0xB7, 0x80, 0x00, 0x00, 0x00};  // mov rsi,[rdi+0x80]
const SiteDesc kShieldCheck = {"IEX_Site_MoShieldCheck", "IEX_Target_MoShieldCheck",
                               {0x49, 0x03, 0xCE}, 3, {0x85, 0xC0}, 2};  // add rcx,r14 | test eax,eax
#else
const std::uint8_t kShieldDeliverCode[] = {0x49, 0x8B, 0x5C, 0x24, 0x78};  // mov rbx,[r12+0x78]
const SiteDesc kShieldCheck = {"IEX_Site_MoShieldCheck", "IEX_Target_MoShieldCheck",
                               {0x48, 0x81, 0xC7, 0x08, 0x08, 0x00, 0x00}, 7, {0x85, 0xC0}, 2};  // add rdi,0x808
#endif
std::uint32_t g_shUseDerived = 0, g_shDerived = 0, g_shTemp = 0, g_shList = 0;

bool HasSecondaryWard(Word sprite)
{
    if (!sprite || !IsSprite(sprite))
        return false;
    const Word stats = sprite + (*reinterpret_cast<const std::int32_t*>(sprite + g_shUseDerived) ? g_shDerived : g_shTemp);
    return *reinterpret_cast<const Word*>(stats + g_shList + 8) != 0;  // CPtrList::m_pNodeHead
}

void HandleShieldDelivery(RegContext& ctx, const RegHookSite&)
{
#ifdef _WIN32
    const Word proj = static_cast<Word>(ctx.rdi);
    const Word sprite = *reinterpret_cast<const Word*>(ctx.CallerRsp() + 0x60);
    ctx.rsi = *reinterpret_cast<const std::uint64_t*>(proj + 0x80);
#else
    const Word proj = static_cast<Word>(ctx.r12);
    const Word sprite = *reinterpret_cast<const Word*>(ctx.CallerRsp());
    ctx.rbx = *reinterpret_cast<const std::uint64_t*>(proj + 0x78);
#endif
    if (!hp::Active(hp::kMoShieldDelivery) || !HasSecondaryWard(sprite))
        return;
    hp::FireVoid(hp::kMoShieldDelivery, [&](lua_State* L) {
        PushObject(L, sprite, engineTypes.Get("CGameSprite"));
        PushObject(L, proj, engineTypes.Get("CProjectile"));
        return 2;
    });
}

void HandleShieldCheck(RegContext& ctx, const RegHookSite& site)
{
    ctx.rax = CallOriginal(ctx, site);
    if (static_cast<std::uint32_t>(ctx.rax) == 0 || !hp::Active(hp::kMoShieldCheck))
        return;
#ifdef _WIN32
    const Word sprite = static_cast<Word>(ctx.r14), effect = static_cast<Word>(ctx.rdi);
#else
    const Word sprite = *reinterpret_cast<const Word*>(ctx.rbp - 0x148), effect = static_cast<Word>(ctx.rbx);
#endif
    const bool spent = hp::FireBool(hp::kMoShieldCheck, [&](lua_State* L) {
        PushObject(L, sprite, engineTypes.Get("CGameSprite"));
        PushObject(L, effect, engineTypes.Get("CGameEffect"));
        return 2;
    });
    if (spent) {
        ctx.rax &= ~std::uint64_t{0xFFFFFFFF};  // not on the list: the effect goes through
        if (LogMore(6))
            Log("[hooks] moShieldCheck: the ward's charge was already spent by this projectile, effect passes");
    }
}

bool ShieldFields(std::string& why)
{
    g_objectType = nh::FieldOffset("CGameObject", "m_objectType");
    g_shUseDerived = nh::FieldOffset("CGameSprite", "m_useDerivedStats");
    g_shDerived = nh::FieldOffset("CGameSprite", "m_derivedStats");
    g_shTemp = nh::FieldOffset("CGameSprite", "m_tempStats");
    g_shList = nh::FieldOffset("CDerivedStats", "m_cImmunitiesSecondaryTypeLevelDec");
    if (!g_objectType || !g_shUseDerived || !g_shDerived || !g_shTemp || !g_shList) {
        why = "Spell Shield fields not in the engine description";
        return false;
    }
    return true;
}

bool InstShieldDelivery(std::string& why, Word, Word)
{
    const Word s = nh::Sym("IEX_Site_MoShieldDeliver");
    if (!s) {
        why = "IEX_Site_MoShieldDeliver not in the engine description";
        return false;
    }
    if (!ShieldFields(why))
        return false;
    if (!nh::BytesAre(s, kShieldDeliverCode, sizeof kShieldDeliverCode)) {
        why = "IEX_Site_MoShieldDeliver: unexpected code (patched by something else?)";
        Log("[hooks] moShieldDelivery: %s", why.c_str());
        return false;
    }
    if (!HookCodeSiteRegs(s, sizeof kShieldDeliverCode, &HandleShieldDelivery, nullptr, 0)) {
        why = "IEX_Site_MoShieldDeliver: hook failed";
        return false;
    }
    hp::SetSites(hp::kMoShieldDelivery, 1);
    return true;
}

bool InstShieldCheck(std::string& why, Word, Word)
{
    if (!ShieldFields(why))
        return false;
    return InstallSite(hp::kMoShieldCheck, kShieldCheck, &HandleShieldCheck, why);
}

bool AvShieldDelivery() { return nh::Sym("IEX_Site_MoShieldDeliver") != 0; }
bool AvShieldCheck() { return nh::Sym(kShieldCheck.site) && nh::Sym(kShieldCheck.target); }

// --- moBackstabDex / moNpcItemSlot / moTriggerScope (Linux ports of the mod's Windows byte patches) ---
// On Windows the mod writes its own bytes (labels MO-BackstabDexThreshold / MO-NonPartyItemSearch /
// MO-TriggerOverrideScope of lua/IEX_HookRequests.lua): these points are Linux only.
#ifndef _WIN32
// CGameSprite::Hit, backstab of an invisible melee attacker: threshold copy [rbp-0x94] = threshold [rbp-0x96] +
// DEXMOD AC entry [rbp-0x40] becomes "+= entry only if negative" (the mod's replacement).
const std::uint8_t kBsdxOld[] = {0x0F, 0xB7, 0x85, 0x6A, 0xFF, 0xFF, 0xFF, 0x66, 0x03, 0x45, 0xC0,
                                 0x66, 0x89, 0x85, 0x6C, 0xFF, 0xFF, 0xFF, 0x0F, 0x1F, 0x00};
const std::uint8_t kBsdxNew[] = {0x0F, 0xBF, 0x45, 0xC0,                          // movsx eax, word [rbp-0x40]
                                 0x85, 0xC0, 0x79, 0x07,                          // test eax,eax ; jns +7
                                 0x66, 0x01, 0x85, 0x6C, 0xFF, 0xFF, 0xFF,        // add word [rbp-0x94], ax
                                 0x90, 0x90, 0x90};
// CGameAIBase::CreateItem, non-party slot search: start one slot lower (index 0x11, not the magical-weapon slot).
const std::uint8_t kNpitOld[] = {0xB8, 0x12, 0x00, 0x00, 0x00, 0xEB, 0x17};
// CAICondition::Hold: `cmp qword [rsp+0x10],0 ; je` (pending TriggerOverride, actor missing): the handler also
// clears the pending flag (ebp) on that path.
const std::uint8_t kTrigOld[] = {0x48, 0x83, 0x7C, 0x24, 0x10, 0x00, 0x0F, 0x84, 0x3F, 0x01, 0x00, 0x00};

bool PatchSwitch(hp::Point p, const char* sym, const std::uint8_t* old, std::size_t oldSize,
                 const std::uint8_t* repl, std::size_t replSize, std::string& why)
{
    const Word s = nh::Sym(sym);
    if (!s) {
        why = std::string(sym) + " not in the engine description";
        return false;
    }
    if (!nh::BytesAre(s, old, oldSize)) {
        why = std::string(sym) + ": unexpected code (patched by something else?)";
        Log("[hooks] %s: %s", hp::InfoOf(p).name, why.c_str());
        return false;
    }
    if (!platform::PatchCode(reinterpret_cast<void*>(s), repl, replSize)) {
        why = std::string(sym) + ": write failed";
        return false;
    }
    hp::SetSites(p, 1);
    return true;
}

bool InstBackstabDex(std::string& why, Word, Word)
{
    return PatchSwitch(hp::kMoBackstabDex, "IEX_Site_MoBackstabDex", kBsdxOld, sizeof kBsdxOld, kBsdxNew,
                       sizeof kBsdxNew, why);
}

bool InstNpcItemSlot(std::string& why, Word, Word)
{
    const std::uint8_t repl[] = {0xB8, 0x11};
    return PatchSwitch(hp::kMoNpcItemSlot, "IEX_Site_MoNpcItemSlot", kNpitOld, sizeof kNpitOld, repl, sizeof repl,
                       why);
}

void HandleTriggerScope(RegContext& ctx, const RegHookSite& site)
{
    if (*reinterpret_cast<const std::uint64_t*>(ctx.CallerRsp() + 0x10) == 0) {
        ctx.rbp = 0;                        // the override was pending: it owned this condition only
        ctx.returnAddress = site.original;  // the jump's target
        if (LogMore(6))
            Log("[hooks] moTriggerScope: TriggerOverride actor missing, the override ends with its condition");
    }
}

bool InstTriggerScope(std::string& why, Word, Word)
{
    const Word s = nh::Sym("IEX_Site_MoTriggerScope");
    if (!s || !nh::BytesAre(s, kTrigOld, sizeof kTrigOld)) {
        why = s ? "IEX_Site_MoTriggerScope: unexpected code (patched by something else?)"
                : "IEX_Site_MoTriggerScope not in the engine description";
        return false;
    }
    if (!HookCodeSiteRegs(s, sizeof kTrigOld, &HandleTriggerScope, nullptr, s + sizeof kTrigOld + 0x13F)) {
        why = "IEX_Site_MoTriggerScope: hook failed";
        return false;
    }
    hp::SetSites(hp::kMoTriggerScope, 1);
    return true;
}

bool AvBackstabDex() { return nh::Sym("IEX_Site_MoBackstabDex") != 0; }
bool AvNpcItemSlot() { return nh::Sym("IEX_Site_MoNpcItemSlot") != 0; }
bool AvTriggerScope() { return nh::Sym("IEX_Site_MoTriggerScope") != 0; }
#else
bool WinByMod(std::string& why)
{
    why = "Windows: the mod writes these bytes itself (label of lua/IEX_HookRequests.lua)";
    return false;
}
bool InstBackstabDex(std::string& why, Word, Word) { return WinByMod(why); }
bool InstNpcItemSlot(std::string& why, Word, Word) { return WinByMod(why); }
bool InstTriggerScope(std::string& why, Word, Word) { return WinByMod(why); }
bool AvBackstabDex() { return false; }
bool AvNpcItemSlot() { return false; }
bool AvTriggerScope() { return false; }
#endif

// --- moSaveFeedback ---
// CGameEffect::CheckSave picks the best save category (lowest save); for each candidate the engine also marks the
// shared die and sets the feedback flag when the raw die passes, before the bonuses. The point (as M_MOSVFB.lua):
// each chosen category only records its die and sets the flag; after the final adjusted success the message is
// shown if the winning die is not marked yet (then marked: one message for a packet's associated effects).
struct SaveSite {
    std::uint32_t rva;
    std::uint8_t code[10];
    std::uint8_t size;
    int dieReg;  // RegIndex of the category's die pointer
};
#ifdef _WIN32
const SaveSite kSaveSites[5] = {
    {0x1cd6bd, {0x7C, 0x2C, 0x98, 0x3B, 0xF8, 0x7C, 0x27}, 7, kR13},  // death
    {0x1cd719, {0x7C, 0x26, 0x98, 0x3B, 0xF8, 0x7C, 0x21}, 7, kR12},  // wands
    {0x1cd76e, {0x7C, 0x26, 0x98, 0x3B, 0xF8, 0x7C, 0x21}, 7, kR11},  // polymorph
    {0x1cd7c3, {0x7C, 0x26, 0x98, 0x3B, 0xF8, 0x7C, 0x21}, 7, kR10},  // breath
    {0x1cd812, {0x7C, 0x23, 0x98, 0x3B, 0xF8, 0x7C, 0x1E}, 7, kR9},   // spell
};
const std::uint8_t kSaveReport[] = {0x45, 0x85, 0xE4, 0x0F, 0x84};  // test r12d,r12d ; je rel32 (flag in r12d)
constexpr std::uint32_t kSaveReportRva = 0x1cd8fb, kSaveFlag = 0x28;
#else
const SaveSite kSaveSites[5] = {
    {0x1d2ee1, {0x78, 0x3D, 0x41, 0x0F, 0xBF, 0xFE, 0x39, 0xF7, 0x7F, 0x35}, 10, kRax},
    {0x1d2f48, {0x78, 0x26, 0x41, 0x0F, 0xBF, 0xFE, 0x39, 0xF7, 0x7F, 0x1E}, 10, kRdx},
    {0x1d2f94, {0x78, 0x2A, 0x41, 0x0F, 0xBF, 0xFE, 0x39, 0xF7, 0x7F, 0x22}, 10, kR8},
    {0x1d2fe4, {0x78, 0x2A, 0x41, 0x0F, 0xBF, 0xFE, 0x39, 0xF7, 0x7F, 0x22}, 10, kR9},
    {0x1d3037, {0x78, 0x2B, 0x44, 0x39, 0xF6, 0x7C, 0x26}, 7, kR10},
};
const std::uint8_t kSaveReport[] = {0x8B, 0x4C, 0x24, 0x1C, 0x85, 0xC9, 0x0F, 0x84};  // mov ecx,[rsp+0x1c] ; test ; je
constexpr std::uint32_t kSaveReportRva = 0x1d30e9, kSaveFlag = 0x1c;
#endif
std::uint8_t* g_saveDie = nullptr;  // the chosen category's die (CheckSave runs on the game thread only)

void HandleSaveChoice(RegContext& ctx, const RegHookSite& site)
{
    const auto* d = static_cast<const SaveSite*>(site.user);
    g_saveDie = reinterpret_cast<std::uint8_t*>(ctx.Reg(d->dieReg));
    *reinterpret_cast<std::uint32_t*>(ctx.CallerRsp() + kSaveFlag) = 1;
    // the block's end: the first byte is a short jcc to it (rel8)
    ctx.returnAddress = site.site + 2 + *reinterpret_cast<const std::int8_t*>(d->code + 1);
}

void HandleSaveReport(RegContext& ctx, const RegHookSite& site)
{
#ifdef _WIN32
    const bool flag = static_cast<std::uint32_t>(ctx.r12) != 0;
#else
    const std::uint32_t f = *reinterpret_cast<const std::uint32_t*>(ctx.CallerRsp() + kSaveFlag);
    ctx.rcx = f;  // mov ecx,[rsp+0x1c]
    const bool flag = f != 0;
#endif
    const bool show = flag && g_saveDie && !(*g_saveDie & 0x80);
    if (LogMore(7))
        Log("[hooks] moSaveFeedback: successful save, flag %d, die %d: %s", flag ? 1 : 0,
            g_saveDie ? static_cast<int>(*g_saveDie) : -1, show ? "feedback" : "no feedback (already shown)");
    if (show)
        *g_saveDie |= 0x80;
    else
        ctx.returnAddress = site.original;  // no message
    g_saveDie = nullptr;
}

bool InstSaveFeedback(std::string& why, Word, Word)
{
    if (!nh::Sym("IEX_Site_MoSaveFeedback")) {
        why = "moSaveFeedback: not this engine (IEX_Site_MoSaveFeedback missing)";
        return false;
    }
    const Word base = EngineImageBase();
    const Word report = base + kSaveReportRva;
    bool ok = nh::BytesAre(report, kSaveReport, sizeof kSaveReport);
    for (const auto& d : kSaveSites)
        ok = ok && nh::BytesAre(base + d.rva, d.code, d.size);
    if (!ok) {
        why = "CGameEffect::CheckSave: unexpected code (patched by something else?)";
        Log("[hooks] moSaveFeedback: %s", why.c_str());
        return false;
    }
    std::int32_t rel;
    std::memcpy(&rel, reinterpret_cast<const void*>(report + sizeof kSaveReport), 4);
    const Word silent = report + sizeof kSaveReport + 4 + rel;
    for (const auto& d : kSaveSites)
        if (!HookCodeSiteRegs(base + d.rva, d.size, &HandleSaveChoice, const_cast<SaveSite*>(&d), 0)) {
            why = "moSaveFeedback: hook failed";
            return false;
        }
    if (!HookCodeSiteRegs(report, sizeof kSaveReport + 4, &HandleSaveReport, nullptr, silent)) {
        why = "moSaveFeedback: hook failed";
        return false;
    }
    hp::SetSites(hp::kMoSaveFeedback, 6);
    return true;
}

bool AvSaveFeedback() { return nh::Sym("IEX_Site_MoSaveFeedback") != 0; }

// --- moNpcLevel (M_MOCPIN.lua, Windows): CInfGame::LoadArea, level-table companion swap ---
// After the level table picked a CRE for a global NPC, `cmp byte [rax],'*' ; je keep` keeps the live creature only
// for the table's wildcard. The point asks the listener ("keep", sprite, selected resref, frame) -> true keeps the
// live companion too. Two call sites of the same construction tell the listener about the CRE data the engine
// builds the new creature from: ("prepare", frame, pair) after CRes::GetData (pair: data pointer at +0, byte count
// at +8; the listener may point it at its own copy) and ("release", frame) after the CGameSprite constructor.
// frame = the LoadArea frame (rbp), which keys one construction.
constexpr std::uint8_t kNpcBranchBefore[] = {0x80, 0x38, 0x2A};                      // cmp byte [rax], '*'
constexpr std::uint8_t kNpcBranch[] = {0x0F, 0x84, 0x7D, 0x02, 0x00, 0x00};           // je +0x27D
constexpr std::uint8_t kNpcAfterGetData[] = {0x48, 0x8B, 0x4D, 0xB8};                 // mov rcx,[rbp-0x48]
constexpr std::uint8_t kNpcAfterConstruct[] = {0x48, 0x8B, 0xD8, 0x48};               // mov rbx,rax ; test
constexpr Word kNpcGetDataOffset = 0xD4, kNpcConstructOffset = 0x114;

void HandleNpcLevelBranch(RegContext& ctx, const RegHookSite& site)
{
    const char* selected = reinterpret_cast<const char*>(ctx.rax);
    if (*selected == '*') {
        ctx.returnAddress = site.original;  // the engine's wildcard: keep the live creature
        return;
    }
    if (!hp::Active(hp::kMoNpcLevel))
        return;
    const Word sprite = static_cast<Word>(ctx.rsi);
    const bool keep = hp::FireBool(hp::kMoNpcLevel, [&](lua_State* L) {
        lua.pushstring(L, "keep");
        PushObject(L, sprite, engineTypes.Get("CGameSprite"));
        lua.pushstring(L, selected);
        lua.pushinteger(L, static_cast<lua_Integer>(ctx.rbp));
        return 4;
    });
    if (LogMore(8))
        Log("[hooks] moNpcLevel: level table selects %.8s: %s", selected,
            keep ? "the live companion is kept" : "the engine builds the new creature");
    if (keep)
        ctx.returnAddress = site.original;
}

void HandleNpcLevelGetData(RegContext& ctx, const RegHookSite& site)
{
    ctx.rax = CallOriginal(ctx, site);
    if (!hp::Active(hp::kMoNpcLevel))
        return;
    struct {
        std::uint64_t data;
        std::uint32_t size, pad;
    } pair{ctx.rax, static_cast<std::uint32_t>(ctx.rbx), 0};
    hp::FireVoid(hp::kMoNpcLevel, [&](lua_State* L) {
        lua.pushstring(L, "prepare");
        lua.pushinteger(L, static_cast<lua_Integer>(ctx.rbp));
        lua.pushinteger(L, static_cast<lua_Integer>(reinterpret_cast<std::uintptr_t>(&pair)));
        return 3;
    });
    if (pair.data != ctx.rax && LogMore(8))
        Log("[hooks] moNpcLevel: the new creature is built from the listener's CRE copy (%u bytes)", pair.size);
    ctx.rax = pair.data;
    ctx.rbx = pair.size;  // the engine keeps the byte count in ebx (zero-extended, as a mov ebx would)
}

void HandleNpcLevelConstruct(RegContext& ctx, const RegHookSite& site)
{
    ctx.rax = CallOriginal(ctx, site);
    if (!hp::Active(hp::kMoNpcLevel))
        return;
    hp::FireVoid(hp::kMoNpcLevel, [&](lua_State* L) {
        lua.pushstring(L, "release");
        lua.pushinteger(L, static_cast<lua_Integer>(ctx.rbp));
        return 2;
    });
}

bool InstNpcLevel(std::string& why, Word, Word)
{
    const Word s = nh::Sym("IEX_Site_MoNpcLevel");
    if (!s) {
        why = "IEX_Site_MoNpcLevel not in the engine description";
        return false;
    }
    const Word getData = s + kNpcGetDataOffset, construct = s + kNpcConstructOffset;
    if (!nh::BytesAre(s - sizeof kNpcBranchBefore, kNpcBranchBefore, sizeof kNpcBranchBefore) ||
        !nh::BytesAre(s, kNpcBranch, sizeof kNpcBranch) || *reinterpret_cast<const std::uint8_t*>(getData) != 0xE8 ||
        !nh::BytesAre(getData + 5, kNpcAfterGetData, sizeof kNpcAfterGetData) ||
        *reinterpret_cast<const std::uint8_t*>(construct) != 0xE8 ||
        !nh::BytesAre(construct + 5, kNpcAfterConstruct, sizeof kNpcAfterConstruct)) {
        why = "CInfGame::LoadArea: unexpected code (patched by something else?)";
        Log("[hooks] moNpcLevel: %s", why.c_str());
        return false;
    }
    std::int32_t rel;
    std::memcpy(&rel, reinterpret_cast<const void*>(s + 2), 4);
    const Word keepTarget = s + sizeof kNpcBranch + rel;
    if (!HookCodeSiteRegs(s, sizeof kNpcBranch, &HandleNpcLevelBranch, nullptr, keepTarget) ||
        !HookCallSiteRegs(getData, &HandleNpcLevelGetData) || !HookCallSiteRegs(construct, &HandleNpcLevelConstruct)) {
        why = "moNpcLevel: hook failed";
        return false;
    }
    hp::SetSites(hp::kMoNpcLevel, 3);
    return true;
}

bool AvNpcLevel() { return nh::Sym("IEX_Site_MoNpcLevel") != 0; }

// --- moWeaponHand (M_MOWHND.lua, Windows): target-specific weapon bonuses (op 178 / 179) stay on their hand ---
// The selective bonus lists (CGameSprite +0x1518 to-hit, +0x1550 damage; entries of 0x20 bytes: AI object type,
// bonus at +0x18, spare dword at +0x1c) do not say which weapon gave a bonus. As the mod does:
// - op 177 (external EFF) of an equipped item: the child op 177-179 keeps the item's slot and source type;
// - op 178 / 179 of an equipped item: the new entry is tagged main hand (weapon slots 10-14, 35-38) or off hand
//   (shield slot 9 holding something else than a shield, i.e. an off-hand weapon);
// - the derived-stats copy of an entry keeps the tag;
// - CGameSprite::Hit / damage: the first matching entry is used as before, but an entry of the other hand is skipped.
// Same tag values as the mod. Switch: turned on when M_MOWHND.lua is installed (the mod needs EEex_JITNear).
constexpr Word kWhExternal = 0x1A6E32, kWhHitEntry = 0x1C4F02, kWhDamageEntry = 0x1C4BE2, kWhCopy = 0x1F87CE,
               kWhHit = 0x39EAF5, kWhDamage = 0x391256, kWhLookup = 0x1F8CD0, kWhOfTypeCall = 0x1F8D17,
               kWhItemTypeCall = 0x3902AF;
constexpr std::uint8_t kWhExternalCode[] = {0x48, 0x8B, 0xD6, 0x48, 0x8B, 0x07, 0x48, 0x8B, 0xCF};
constexpr std::uint8_t kWhHitEntryCode[] = {0x48, 0x8D, 0x8E, 0x18, 0x15, 0x00, 0x00, 0x48, 0x8B, 0xD7, 0x89, 0x47, 0x18};
constexpr std::uint8_t kWhDamageEntryCode[] = {0x48, 0x8D, 0x8E, 0x50, 0x15, 0x00, 0x00, 0x48, 0x8B, 0xD7, 0x89, 0x47,
                                               0x18};
constexpr std::uint8_t kWhCopyCode[] = {0x8B, 0x45, 0x18, 0x89, 0x43, 0x18};
constexpr std::uint32_t kWhMain = 0x4D4F0001, kWhOff = 0x4D4F0002;
Word g_whEffectId, g_whDuration, g_whSource, g_whSlot, g_whShieldItem;
bool (*g_whOfType)(Word target, Word entry, int, int, int);
std::uint16_t (*g_whItemType)(Word item);

template <typename T>
T& At(Word base, Word offset)
{
    return *reinterpret_cast<T*>(base + offset);
}

bool FromEquippedItem(Word effect)
{
    return At<std::uint32_t>(effect, g_whSource) == 2 && At<std::uint16_t>(effect, g_whDuration) == 2;
}

void HandleWeaponExternal(RegContext& ctx, const RegHookSite&)
{
    const Word parent = static_cast<Word>(ctx.rbx), child = static_cast<Word>(ctx.rdi);
    if (FromEquippedItem(parent) && At<std::uint32_t>(child, g_whEffectId) - 177u <= 2u) {
        At<std::int32_t>(child, g_whSlot) = At<std::int32_t>(parent, g_whSlot);
        At<std::uint32_t>(child, g_whSource) = 2;
    }
    ctx.rdx = ctx.rsi;  // the replaced mov rdx,rsi ; mov rax,[rdi] ; mov rcx,rdi
    ctx.rax = *reinterpret_cast<const std::uint64_t*>(ctx.rdi);
    ctx.rcx = ctx.rdi;
}

void HandleWeaponEntry(RegContext& ctx, const RegHookSite& site)
{
    const Word effect = static_cast<Word>(ctx.rbx), sprite = static_cast<Word>(ctx.rsi),
               entry = static_cast<Word>(ctx.rdi);
    At<std::uint32_t>(entry, 0x18) = static_cast<std::uint32_t>(ctx.rax);
    std::uint32_t tag = 0;
    if (FromEquippedItem(effect)) {
        const std::int32_t slot = At<std::int32_t>(effect, g_whSlot);
        if (slot == 9) {
            const Word item = At<Word>(sprite, g_whShieldItem);
            if (item && g_whItemType(item) != 12)
                tag = kWhOff;
        } else if ((slot >= 10 && slot <= 14) || (slot >= 35 && slot <= 38)) {
            tag = kWhMain;
        }
    }
    At<std::uint32_t>(entry, 0x1C) = tag;
    ctx.rcx = sprite + reinterpret_cast<Word>(site.user);  // lea rcx,[rsi+list] ; mov rdx,rdi
    ctx.rdx = entry;
}

void HandleWeaponCopy(RegContext& ctx, const RegHookSite&)
{
    const std::uint64_t v = At<std::uint64_t>(static_cast<Word>(ctx.rbp), 0x18);  // bonus and hand tag
    At<std::uint64_t>(static_cast<Word>(ctx.rbx), 0x18) = v;
    ctx.rax = static_cast<std::uint32_t>(v);
}

void HandleWeaponLookup(RegContext& ctx, const RegHookSite& site)
{
    const bool offHand = At<std::uint32_t>(static_cast<Word>(ctx.rbp), reinterpret_cast<Word>(site.user)) != 0;
    const std::uint32_t skip = offHand ? kWhMain : kWhOff;
    const Word target = static_cast<Word>(ctx.rdx);
    std::uint64_t result = 0;
    bool skipped = false;
    for (Word node = At<Word>(static_cast<Word>(ctx.rcx), 8); node;) {
        const Word entry = At<Word>(node, 0x10);
        node = At<Word>(node, 0);
        if (At<std::uint32_t>(entry, 0x1C) == skip) {
            skipped = true;
            continue;
        }
        if (g_whOfType(target, entry, 0, 0, 0)) {
            result = At<std::uint32_t>(entry, 0x18);
            break;
        }
    }
    if (skipped && LogMore(9))
        Log("[hooks] moWeaponHand: %s-hand attack skips a bonus of the other hand (bonus used %d)",
            offHand ? "off" : "main", static_cast<int>(static_cast<std::int32_t>(result)));
    ctx.rax = result;
}

bool InstWeaponHand(std::string& why, Word, Word)
{
    if (!nh::Sym("IEX_Site_MoWeaponHand")) {
        why = "moWeaponHand: not this engine (IEX_Site_MoWeaponHand missing)";
        return false;
    }
    g_whEffectId = nh::FieldOffset("CGameEffect", "m_effectId");
    g_whDuration = nh::FieldOffset("CGameEffect", "m_durationType");
    g_whSource = nh::FieldOffset("CGameEffect", "m_sourceType");
    g_whSlot = nh::FieldOffset("CGameEffect", "m_slotNum");
    const Word equipment = nh::FieldOffset("CGameSprite", "m_equipment");
    g_whShieldItem = equipment + nh::FieldOffset("CGameSpriteEquipment", "m_items") + 9 * 8;
    const Word base = EngineImageBase();
    const Word lookup = base + kWhLookup;
    if (!g_whEffectId || !g_whDuration || !g_whSource || !g_whSlot || !equipment ||
        !nh::BytesAre(base + kWhExternal, kWhExternalCode, sizeof kWhExternalCode) ||
        !nh::BytesAre(base + kWhHitEntry, kWhHitEntryCode, sizeof kWhHitEntryCode) ||
        !nh::BytesAre(base + kWhDamageEntry, kWhDamageEntryCode, sizeof kWhDamageEntryCode) ||
        !nh::BytesAre(base + kWhCopy, kWhCopyCode, sizeof kWhCopyCode) || CallTarget(base + kWhHit) != lookup ||
        CallTarget(base + kWhDamage) != lookup || !CallTarget(base + kWhOfTypeCall) ||
        !CallTarget(base + kWhItemTypeCall)) {
        why = "selective bonus code: unexpected bytes (patched by something else?)";
        Log("[hooks] moWeaponHand: %s", why.c_str());
        return false;
    }
    g_whOfType = reinterpret_cast<decltype(g_whOfType)>(CallTarget(base + kWhOfTypeCall));
    g_whItemType = reinterpret_cast<decltype(g_whItemType)>(CallTarget(base + kWhItemTypeCall));
    const bool ok =
        HookCodeSiteRegs(base + kWhExternal, sizeof kWhExternalCode, &HandleWeaponExternal, nullptr, 0) &&
        HookCodeSiteRegs(base + kWhHitEntry, sizeof kWhHitEntryCode, &HandleWeaponEntry,
                         reinterpret_cast<void*>(Word{0x1518}), 0) &&
        HookCodeSiteRegs(base + kWhDamageEntry, sizeof kWhDamageEntryCode, &HandleWeaponEntry,
                         reinterpret_cast<void*>(Word{0x1550}), 0) &&
        HookCodeSiteRegs(base + kWhCopy, sizeof kWhCopyCode, &HandleWeaponCopy, nullptr, 0) &&
        HookCallSiteRegs(base + kWhHit, &HandleWeaponLookup, reinterpret_cast<void*>(Word{0x68})) &&
        HookCallSiteRegs(base + kWhDamage, &HandleWeaponLookup, reinterpret_cast<void*>(Word{0x97}));
    if (!ok) {
        why = "moWeaponHand: hook failed";
        return false;
    }
    hp::SetSites(hp::kMoWeaponHand, 6);
    return true;
}

bool AvWeaponHand() { return nh::Sym("IEX_Site_MoWeaponHand") != 0; }

// --- moBlindDeath (M_MOBLND.lua, second part): blind-death softlock guards ---
// Two calls are skipped for a sprite that is already dead (STATE_DEAD 0x800 in its base stats), as the mod's
// EEex_HookBeforeCall guards: CGameSprite::CheckStatsChange -> SetVisualRange, and CGameEffectDeath::ApplyEffect ->
// CGameSprite::OnDeath. A living creature (a companion coming back to life included) still gets both calls.
#ifdef _WIN32
const SiteDesc kBlindSight = {"IEX_Site_MoSightStat", "IEX_Target_MoSetVisualRange", {0x48, 0x8B, 0xCB}, 3,
                              {0x66, 0x83, 0xBB}, 3};  // mov rcx,rbx | cmp word [rbx+..]
const SiteDesc kBlindDeath = {"IEX_Site_MoDeathNotify", "IEX_Target_MoOnDeath", {0x48, 0x8B, 0xCB}, 3,
                              {0xF7, 0x83, 0x78, 0x05}, 4};  // mov rcx,rbx | test dword [rbx+0x578]
#else
const SiteDesc kBlindSight = {"IEX_Site_MoSightStat", "IEX_Target_MoSetVisualRange", {0x48, 0x89, 0xDF}, 3,
                              {0x66, 0x83, 0xBB}, 3};  // mov rdi,rbx | cmp word [rbx+..]
const SiteDesc kBlindDeath = {"IEX_Site_MoDeathNotify", "IEX_Target_MoOnDeath", {0x41, 0x89, 0xC7}, 3,
                              {0xF6, 0x83, 0x79, 0x05}, 4};  // mov r15d,eax | test byte [rbx+0x579]
#endif
Word g_bdState = 0;  // CGameSprite.m_baseStats.m_generalState

void HandleBlindDeath(RegContext& ctx, const RegHookSite& site)
{
#ifdef _WIN32
    const Word sprite = static_cast<Word>(ctx.rcx);
#else
    const Word sprite = static_cast<Word>(ctx.rdi);
#endif
    if (sprite && (At<std::uint32_t>(sprite, g_bdState) & 0x800) && hp::Active(hp::kMoBlindDeath)) {
        if (LogMore(9))
            Log("[hooks] moBlindDeath: %s skipped for a dead creature",
                site.site == nh::Sym(kBlindSight.site) ? "SetVisualRange" : "OnDeath");
        return;
    }
    ctx.rax = CallOriginal(ctx, site);
}

bool InstBlindDeath(std::string& why, Word, Word)
{
    const Word base = nh::FieldOffset("CGameSprite", "m_baseStats"),
               state = nh::FieldOffset("CCreatureFileHeader", "m_generalState");
    if (!base || !state) {
        why = "CGameSprite.m_baseStats.m_generalState not in the engine description";
        return false;
    }
    g_bdState = base + state;
    if (!InstallSite(hp::kMoBlindDeath, kBlindSight, &HandleBlindDeath, why) ||
        !InstallSite(hp::kMoBlindDeath, kBlindDeath, &HandleBlindDeath, why))
        return false;
    hp::SetSites(hp::kMoBlindDeath, 2);
    return true;
}

bool AvBlindDeath() { return nh::Sym(kBlindSight.site) && nh::Sym(kBlindDeath.site); }

// --- moTimeStop (morpheus-tweaks #12, M_MOTIME.lua, Windows): Time Stop pauses creature timers in its area ---
// The world clock keeps running during Time Stop (casting, movement and the stop itself need it); for the creatures
// in the caster's area, as the mod does:
// - CGameEffectTimeStop::ApplyEffect records the area (the target's) and the Time Stop resource;
// - the engine's polling / recurring-effect updates are skipped for them: CPersistantEffectListRegenerated::AIUpdate
//   (2 calls), CGameSprite::ContingencyCheck and CContingencyList::Process (call-site hooks, the mod hooks their
//   entries); event-triggered contingencies still react;
// - each world tick (CTimerWorld::UpdateTime) moves their absolute effect deadlines (timing 4096 / 6 / 7 / 8) one
//   tick later and the application stamp of ops 25 / 78 / 98 / 272, except the Time Stop's own op 174 and op 144
//   (type 7) effects, which end with the stop.
constexpr Word kTsCapture = 0x1C923A, kTsTick = 0x251DEB, kTsState = 0x2157C5;
constexpr Word kTsCalls[] = {0x15561A, 0x39D5DD, 0x3ADFF7, 0x3AAC59};
constexpr std::uint8_t kTsCaptureCode[] = {0x48, 0x8B, 0xD9, 0x48, 0x8B, 0xFA};  // mov rbx,rcx ; mov rdi,rdx
constexpr std::uint8_t kTsTickCode[] = {0xFF, 0x01, 0xB8, 0x71, 0x6E, 0xB0, 0x36};  // inc [rcx] ; mov eax,..
constexpr std::uint8_t kTsStateCode[] = {0x89, 0x82};                                 // mov [rdx+stop],eax
Word g_tsArea = 0;
bool g_tsCapturedNow = false;  // ApplyEffect recorded the area since the last tick (the counter is set after)
char g_tsSources[8][9] = {};
std::uint32_t g_tsStop = 0, g_tsCaster = 0, g_tsWorld = 0, g_tsGameAreas = 0, g_tsGame = 0, g_tsAreaOfs = 0,
              g_tsVertSort = 0, g_tsTimed = 0, g_tsEquiped = 0, g_tsOp = 0, g_tsFlags = 0, g_tsTiming = 0,
              g_tsDuration = 0, g_tsAmount5 = 0, g_tsSource = 0;
Word g_tsChitin = 0;
std::uint8_t (*g_tsGetShare)(int, Word*, bool) = nullptr;

Word TsGame()
{
    const Word chitin = At<Word>(g_tsChitin, 0);
    return chitin ? At<Word>(chitin, g_tsGame) : 0;
}

bool TsStopped(Word game) { return game && At<std::int32_t>(game, g_tsStop) > 0; }

void TsSourceName(Word effect, char out[9])
{
    for (int i = 0; i < 8; ++i)
        out[i] = static_cast<char>(std::toupper(static_cast<unsigned char>(At<char>(effect, g_tsSource + i))));
    out[8] = 0;
}

void HandleTsCapture(RegContext& ctx, const RegHookSite&)
{
    const Word effect = static_cast<Word>(ctx.rcx), target = static_cast<Word>(ctx.rdx);
    ctx.rbx = ctx.rcx;
    ctx.rdi = ctx.rdx;
    if (!hp::Active(hp::kMoTimeStop))
        return;
    g_tsArea = target ? At<Word>(target, g_tsAreaOfs) : 0;
    g_tsCapturedNow = true;
    char name[9];
    TsSourceName(effect, name);
    if (!name[0])
        return;
    for (auto& known : g_tsSources) {
        if (!std::strcmp(known, name))
            return;
        if (!known[0]) {
            std::memcpy(known, name, sizeof name);
            return;
        }
    }
}

void HandleTsCall(RegContext& ctx, const RegHookSite& site)
{
    const Word sprite = static_cast<Word>(reinterpret_cast<Word>(site.user) ? ctx.rcx : ctx.rdx);
    if (g_tsArea && hp::Active(hp::kMoTimeStop) && sprite && At<Word>(sprite, g_tsAreaOfs) == g_tsArea &&
        TsStopped(TsGame()))
        return;  // the creature's clocks wait for the stop to end
    ctx.rax = CallOriginal(ctx, site);
}

void TsHold(Word effect)
{
    const std::uint32_t op = At<std::uint32_t>(effect, g_tsOp);
    if (op == 174 || (op == 144 && At<std::uint32_t>(effect, g_tsFlags) == 7)) {
        char name[9];
        TsSourceName(effect, name);
        for (const auto& known : g_tsSources)
            if (known[0] && !std::strcmp(known, name))
                return;
    }
    const std::uint32_t timing = At<std::uint32_t>(effect, g_tsTiming);
    if ((timing == 4096 || timing == 6 || timing == 7 || timing == 8) && At<std::uint32_t>(effect, g_tsDuration) != 0xFFFFFFFF)
        ++At<std::uint32_t>(effect, g_tsDuration);
    if (op == 25 || op == 78 || op == 98 || op == 272)
        ++At<std::int32_t>(effect, g_tsAmount5);
}

void TsHoldList(Word sprite, std::uint32_t list)
{
    for (Word node = At<Word>(sprite + list, 8); node; node = At<Word>(node, 0))
        if (const Word effect = At<Word>(node, 0x10))
            TsHold(effect);
}

void TsHoldAreaTimers(Word game)
{
    Word casterObj = 0;
    const std::int32_t casterId = At<std::int32_t>(game, g_tsCaster);
    if (casterId != -1 && g_tsGetShare(casterId, &casterObj, false) != 0)
        casterObj = 0;
    const Word casterArea = IsSprite(casterObj) ? At<Word>(casterObj, g_tsAreaOfs) : 0;
    if (!g_tsArea)
        g_tsArea = casterArea;
    if (!g_tsArea)
        return;
    if (casterArea != g_tsArea) {  // a departing or killed caster can leave Time Stop running in the loaded area
        bool loaded = false;
        for (int i = 0; i < 12 && !loaded; ++i)
            loaded = At<Word>(game, g_tsGameAreas + i * 8) == g_tsArea;
        if (!loaded)
            return;
    }
    int held = 0;
    std::int32_t seen[256];
    int nseen = 0;
    for (int l = 0; l < 8; ++l) {
        for (Word node = At<Word>(g_tsArea + g_tsVertSort + l * 0x38, 8); node; node = At<Word>(node, 0)) {
            const auto id = static_cast<std::int32_t>(At<Word>(node, 0x10));
            bool dup = false;
            for (int i = 0; i < nseen && !dup; ++i)
                dup = seen[i] == id;
            if (dup)
                continue;
            if (nseen < 256)
                seen[nseen++] = id;
            Word obj = 0;
            if (g_tsGetShare(id, &obj, false) != 0 || !IsSprite(obj) || At<Word>(obj, g_tsAreaOfs) != g_tsArea)
                continue;
            TsHoldList(obj, g_tsTimed);
            TsHoldList(obj, g_tsEquiped);
            ++held;
        }
    }
    if (LogMore(10))
        Log("[hooks] moTimeStop: world tick during Time Stop, timers of %d creatures held", held);
}

void HandleTsTick(RegContext& ctx, const RegHookSite&)
{
    const Word timer = static_cast<Word>(ctx.rcx);
    if (hp::Active(hp::kMoTimeStop)) {
        if (At<std::int32_t>(timer, g_tsStop - g_tsWorld) > 0)
            TsHoldAreaTimers(timer - g_tsWorld);
        else if (g_tsArea && !g_tsCapturedNow)
            g_tsArea = 0;  // the stop is over: the next Time Stop records its area again
        g_tsCapturedNow = false;
    }
    ++At<std::uint32_t>(timer, 0);  // inc dword [rcx] ; mov eax,0x36B06E71
    ctx.rax = 0x36B06E71;
}

void TsReset()
{
    g_tsArea = 0;
    std::memset(g_tsSources, 0, sizeof g_tsSources);
}

bool InstTimeStop(std::string& why, Word, Word)
{
    if (!nh::Sym("IEX_Site_MoTimeStop")) {
        why = "moTimeStop: not this engine (IEX_Site_MoTimeStop missing)";
        return false;
    }
    const Word base = EngineImageBase();
    g_tsChitin = nh::Sym("g_pBaldurChitin");
    g_tsGetShare = reinterpret_cast<decltype(g_tsGetShare)>(nh::Sym("_ZN16CGameObjectArray8GetShareEiPP11CGameObjectb"));
    g_tsGame = nh::FieldOffset("CBaldurChitin", "m_pObjectGame");
    g_tsCaster = nh::FieldOffset("CInfGame", "m_nTimeStopCaster");
    g_tsWorld = nh::FieldOffset("CInfGame", "m_worldTime");
    g_tsGameAreas = nh::FieldOffset("CInfGame", "m_gameAreas");
    g_tsAreaOfs = nh::FieldOffset("CGameObject", "m_pArea");
    g_tsVertSort = nh::FieldOffset("CGameArea", "m_lVertSort");
    g_tsTimed = nh::FieldOffset("CGameSprite", "m_timedEffectList");
    g_tsEquiped = nh::FieldOffset("CGameSprite", "m_equipedEffectList");
    g_tsOp = nh::FieldOffset("CGameEffect", "m_effectId");
    g_tsFlags = nh::FieldOffset("CGameEffect", "m_dWFlags");
    g_tsTiming = nh::FieldOffset("CGameEffect", "m_durationType");
    g_tsDuration = nh::FieldOffset("CGameEffect", "m_duration");
    g_tsAmount5 = nh::FieldOffset("CGameEffect", "m_effectAmount5");
    g_tsSource = nh::FieldOffset("CGameEffect", "m_sourceRes");
    g_objectType = nh::FieldOffset("CGameObject", "m_objectType");
    if (!g_tsChitin || !g_tsGetShare || !g_tsGame || !g_tsCaster || !g_tsWorld || !g_tsGameAreas || !g_tsAreaOfs ||
        !g_tsVertSort || !g_tsTimed || !g_tsEquiped || !g_tsOp || !g_tsFlags || !g_tsTiming || !g_tsDuration ||
        !g_tsAmount5 || !g_tsSource || !g_objectType) {
        why = "moTimeStop: fields not in the engine description";
        return false;
    }
    bool ok = nh::BytesAre(base + kTsCapture, kTsCaptureCode, sizeof kTsCaptureCode) &&
              nh::BytesAre(base + kTsTick, kTsTickCode, sizeof kTsTickCode) &&
              nh::BytesAre(base + kTsState, kTsStateCode, sizeof kTsStateCode);
    for (Word c : kTsCalls)
        ok = ok && CallTarget(base + c) != 0;
    if (!ok) {
        why = "Time Stop timing code: unexpected bytes (patched by something else?)";
        Log("[hooks] moTimeStop: %s", why.c_str());
        return false;
    }
    std::memcpy(&g_tsStop, reinterpret_cast<const void*>(base + kTsState + 2), 4);  // CInfGame Time Stop counter
    if (g_tsStop != g_tsCaster - 4) {
        why = "moTimeStop: unexpected Time Stop counter offset";
        return false;
    }
    TsReset();
    ok = HookCodeSiteRegs(base + kTsCapture, sizeof kTsCaptureCode, &HandleTsCapture, nullptr, 0) &&
         HookCodeSiteRegs(base + kTsTick, sizeof kTsTickCode, &HandleTsTick, nullptr, 0);
    for (std::size_t i = 0; i < 4 && ok; ++i)  // ContingencyCheck (the last one) takes the sprite in rcx
        ok = HookCallSiteRegs(base + kTsCalls[i], &HandleTsCall, reinterpret_cast<void*>(Word{i == 3}));
    if (!ok) {
        why = "moTimeStop: hook failed";
        return false;
    }
    hp::SetSites(hp::kMoTimeStop, 6);
    return true;
}

bool AvTimeStop() { return nh::Sym("IEX_Site_MoTimeStop") != 0; }

bool InstallSite(hp::Point p, const SiteDesc& d, RegHandler handler, std::string& why)
{
    const Word s = nh::Sym(d.site), target = nh::Sym(d.target);
    if (!s || !target) {
        why = std::string(d.site) + " not in the engine description";
        return false;
    }
    if (!nh::BytesAre(s - d.beforeSize, d.before, d.beforeSize) || !nh::BytesAre(s + 5, d.after, d.afterSize) ||
        CallTarget(s) != target) {
        why = std::string(d.site) + ": unexpected code (patched by something else?)";
        Log("[hooks] %s: %s", hp::InfoOf(p).name, why.c_str());
        return false;
    }
    if (!HookCallSiteRegs(s, handler)) {
        why = std::string(d.site) + ": not a call";
        return false;
    }
    hp::SetSites(p, 1);
    return true;
}

bool InstSummon(std::string& why, Word, Word)
{
    g_effectRes = nh::FieldOffset("CGameEffect", "m_res");
    if (!g_effectRes) {
        why = "CGameEffect.m_res not in the engine description";
        return false;
    }
    return InstallSite(hp::kMoSummonPools, kSummon, &HandleSummon, why);
}

bool InstScribe(std::string& why, Word, Word) { return InstallSite(hp::kMoScribeSchool, kScribe, &HandleScribe, why); }
bool InstFog(std::string& why, Word, Word) { return InstallSite(hp::kMoCoastFog, kFog, &HandleFog, why); }

bool AvSummon() { return nh::Sym(kSummon.site) && nh::Sym(kSummon.target); }
bool AvScribe() { return nh::Sym(kScribe.site) && nh::Sym(kScribe.target); }
bool AvFog() { return nh::Sym(kFog.site) && nh::Sym(kFog.target); }

} // namespace

void RegisterMorpheusFixpackPoints()
{
    hp::SetInstaller(hp::kMoSummonPools, &InstSummon, &AvSummon);
    hp::SetInstaller(hp::kMoScribeSchool, &InstScribe, &AvScribe);
    hp::SetInstaller(hp::kMoCoastFog, &InstFog, &AvFog);
    hp::SetInstaller(hp::kMoSeqRange, &InstSeqRange, &AvSeqRange);
    hp::SetInstaller(hp::kMoSimulacrumBook, &InstSimBook, &AvSimBook);
    hp::SetInstaller(hp::kMoBoltPath, &InstBoltPath, &AvBoltPath);
    hp::SetInstaller(hp::kMoShieldDelivery, &InstShieldDelivery, &AvShieldDelivery);
    hp::SetInstaller(hp::kMoShieldCheck, &InstShieldCheck, &AvShieldCheck);
    hp::SetInstaller(hp::kMoBackstabDex, &InstBackstabDex, &AvBackstabDex);
    hp::SetInstaller(hp::kMoNpcItemSlot, &InstNpcItemSlot, &AvNpcItemSlot);
    hp::SetInstaller(hp::kMoTriggerScope, &InstTriggerScope, &AvTriggerScope);
    hp::SetInstaller(hp::kMoSaveFeedback, &InstSaveFeedback, &AvSaveFeedback);
    hp::SetInstaller(hp::kMoNpcLevel, &InstNpcLevel, &AvNpcLevel);
    hp::SetInstaller(hp::kMoWeaponHand, &InstWeaponHand, &AvWeaponHand);
    hp::SetInstaller(hp::kMoBlindDeath, &InstBlindDeath, &AvBlindDeath);
    hp::SetInstaller(hp::kMoTimeStop, &InstTimeStop, &AvTimeStop);
}

} // namespace iex
