// Hook points for morpheus562's Skills and Abilities 3.5 Edition feats (component #600), docs/SA_FEATS.md. The mod
// patches each place in Windows machine code (EEex_Hook*WithLabels at labels of patterns it appends to
// InfinityLoader.db); IEX gives the same moments from C++, on Windows and Linux, as generic points:
//
//   pointBlankDefender  (listener, anyTrue) CGameSprite::Hit and CGameSprite::Damage, attack of opportunity: the
//                       target holds a ranged (2) or launcher (4) ability, which gives the attacker +4; listeners
//                       get (target); true = the ability counts as melee (no +4). Mod: SAF_HasPointBlank, labels
//                       SAF-PointBlank-Hit / SAF-PointBlank-Damage.
//   rangedMeleePenalty  (listener, anyTrue) CGameSprite::Hit, ranged attack within MINIMUM_RANGE (the
//                       MINIMUM_RANGE_MOD -8 to hit): (attacker) -> true = no penalty. IEX's listener calls the
//                       global EEex_Sprite_Hook_ShouldIgnoreMeleeingWithRangedPenalty(sprite, item, ability)
//                       (lua/IEX_SAFeats.lua; item and ability are nil: the engine does not keep them at that place).
//   backstabMultiplied  (listener) CGameSprite::Damage, classic backstab: max(multiplier, 1) was read and is above 1:
//                       (attacker, target, multiplier). Mod: SAF_ApplyHamstring, label SAF-BackstabMultiplier.
//   tickEffectAdd       (listener) CGameEffect::CheckAdd entry (both engine calls), effect with timing mode 10 (duration
//                       in ticks): (effect, target); a listener may change the effect. Mod: SAF_ExtendSongTicks,
//                       label SAF-SongEffectCheck.
// Also IEX_CreateChar_CompleteHLA(screen, sprite): CScreenCreateChar::CompleteCharacterHighLevelAbilities, the
// engine's own "high-level abilities chosen" step of character creation (Epic feats; label
// SAF-CScreenCreateChar::CompleteCharacterHighLevelAbilities, which the mod calls through a JIT stub).
//
// Engine evidence (Baldur.exe 2.7.3 = win, BaldursGateII 2.7.3 Linux = linux), from the binaries and the decomp:
//   Hit / Damage opportunity: `pTargetWeapon->GetAbility(pTarget->m_selectedWeaponAbility)` then
//     ((type - 2) & ~2) == 0. win Hit 0x39e4d7 (target r14), Damage 0x3906d6 (target r15); linux Hit 0x431b73
//     (target rbx), Damage 0x4337d3 (target [rbp-0xc0]). The result is only tested for that type: IEX returns a
//     melee stand-in ability (type 1) instead of the real one when a listener says so.
//   Range penalty: win 0x39ea10 `movsx eax, word [rip+MINIMUM_RANGE_MOD]` (then jmp: add r15w, ax ; mov esi, eax),
//     attacker rbx; linux 0x432c78 `movswl MINIMUM_RANGE_MOD(%rip), %edx` (then add %dx, -0xa0(%rbp)), attacker r12.
//   Backstab: `max(m_nBackstabdamagemultiplier, 1)` call, win 0x390e12 (attacker rdi, target r15), linux 0x434841
//     (attacker r14, target [rbp-0xc0]); the damage is multiplied right after.
//   CheckAdd calls: win 0x1a6e16, 0x387406 (effect rcx, target rdx), linux 0x1efd95, 0x42abbd (rdi, rsi).
//   CompleteCharacterHighLevelAbilities(CGameSprite*): win 0x2b3330 (prologue checked), linux symbol 0x338c60.
#include "native_hooks_internal.h"

#include "engine_types.h"
#include "hook_points.h"
#include "iex_core.h"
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

template <typename T>
T Read(Word address)
{
    T v;
    std::memcpy(&v, reinterpret_cast<const void*>(address), sizeof(T));
    return v;
}

const TypeDesc* SpriteType() { return engineTypes.Get("CGameSprite"); }

// The site calls `target`, directly or through IEX call-site thunks (jmp [rip+0] abs64: another IEX hook of the same
// site, e.g. Extra Spell Levels on CheckAdd), which the register hook then calls as the original.
bool CallSiteOk(const char* site, const char* target, Word& s)
{
    s = nh::Sym(site);
    const Word t = nh::Sym(target);
    if (!s || !t)
        return false;
    Word cur = CallTarget(s);
    static const std::uint8_t kJmp[6] = {0xFF, 0x25, 0, 0, 0, 0};
    for (int hops = 0; cur && cur != t && hops < 8; ++hops) {
        if (std::memcmp(reinterpret_cast<const void*>(cur), kJmp, 6) != 0)
            return false;
        std::memcpy(&cur, reinterpret_cast<const void*>(cur + 6), sizeof(cur));
    }
    return cur == t;
}

int g_logged[4] = {};
bool LogMore(int i) { return g_logged[i] < 3 && ++g_logged[i]; }

// --- pointBlankDefender ---

// Item_ability_st as the opportunity test reads it: type (byte 0) = 1, melee. Larger than the engine's record so a
// read past the type stays inside it.
alignas(8) const std::uint8_t kMeleeAbility[64] = {1};

void HandlePointBlank(RegContext& ctx, const RegHookSite& site)
{
    ctx.rax = CallOriginal(ctx, site);
    const Word ability = static_cast<Word>(ctx.rax);
    if (!ability || !hp::Active(hp::kPointBlankDefender))
        return;
    const std::uint8_t type = Read<std::uint8_t>(ability);
    if (type != 2 && type != 4)
        return;
    Word target = 0;
#ifdef _WIN32
    target = static_cast<Word>(reinterpret_cast<std::uintptr_t>(site.user) == 0 ? ctx.r14 : ctx.r15);
#else
    target = reinterpret_cast<std::uintptr_t>(site.user) == 0 ? static_cast<Word>(ctx.rbx)
                                                              : Read<Word>(static_cast<Word>(ctx.rbp - 0xc0));
#endif
    if (!target)
        return;
    const bool melee = hp::FireBool(hp::kPointBlankDefender, [&](lua_State* L) {
        PushObject(L, target, SpriteType());
        return 1;
    });
    if (melee) {
        ctx.rax = reinterpret_cast<std::uint64_t>(kMeleeAbility);
        if (LogMore(0))
            Log("[hooks] pointBlankDefender: target's ranged weapon counted as melee (no attack of opportunity)");
    }
}

bool InstPointBlank(std::string& why, Word, Word)
{
    Word hit = 0, dmg = 0;
    if (!CallSiteOk("IEX_Site_SafPbHit", "IEX_Target_SafPb", hit) ||
        !CallSiteOk("IEX_Site_SafPbDamage", "IEX_Target_SafPb", dmg)) {
        why = "Hit / Damage opportunity sites missing or not the expected calls";
        Log("[hooks] pointBlankDefender: %s", why.c_str());
        return false;
    }
    if (!HookCallSiteRegs(hit, &HandlePointBlank, reinterpret_cast<void*>(std::uintptr_t{0})) ||
        !HookCallSiteRegs(dmg, &HandlePointBlank, reinterpret_cast<void*>(std::uintptr_t{1}))) {
        why = "hook failed";
        return false;
    }
    hp::SetSites(hp::kPointBlankDefender, 2);
    return true;
}

bool AvPointBlank() { return nh::Sym("IEX_Site_SafPbHit") && nh::Sym("IEX_Site_SafPbDamage") && nh::Sym("IEX_Target_SafPb"); }

// --- rangedMeleePenalty ---

#ifdef _WIN32
const std::uint8_t kRangeCode[] = {0x0F, 0xBF, 0x05};  // movsx eax, word ptr [rip+rel32]
#else
const std::uint8_t kRangeCode[] = {0x0F, 0xBF, 0x15};  // movswl rel32(%rip), %edx
#endif
Word g_rangeModAddr = 0;

void HandleRangePenalty(RegContext& ctx, const RegHookSite&)
{
    std::int64_t mod = Read<std::int16_t>(g_rangeModAddr);
#ifdef _WIN32
    const Word attacker = static_cast<Word>(ctx.rbx);
#else
    const Word attacker = static_cast<Word>(ctx.r12);
#endif
    if (mod != 0 && attacker && hp::Active(hp::kRangedMeleePenalty)) {
        const bool ignore = hp::FireBool(hp::kRangedMeleePenalty, [&](lua_State* L) {
            PushObject(L, attacker, SpriteType());
            return 1;
        });
        if (ignore) {
            mod = 0;
            if (LogMore(1))
                Log("[hooks] rangedMeleePenalty: close-range penalty ignored");
        }
    }
    const std::uint64_t v = static_cast<std::uint64_t>(static_cast<std::uint32_t>(static_cast<std::int32_t>(mod)));
#ifdef _WIN32
    ctx.rax = v;
#else
    ctx.rdx = v;
#endif
}

bool InstRangePenalty(std::string& why, Word, Word)
{
    const Word s = nh::Sym("IEX_Site_SafRangePenalty");
    if (!s || !nh::BytesAre(s, kRangeCode, sizeof kRangeCode)) {
        why = "IEX_Site_SafRangePenalty: missing or unexpected code";
        Log("[hooks] rangedMeleePenalty: %s", why.c_str());
        return false;
    }
    g_rangeModAddr = s + 7 + static_cast<Word>(static_cast<std::intptr_t>(Read<std::int32_t>(s + 3)));
    if (Read<std::int16_t>(g_rangeModAddr) != -8) {
        why = "MINIMUM_RANGE_MOD is not -8 (unexpected engine data)";
        Log("[hooks] rangedMeleePenalty: %s", why.c_str());
        return false;
    }
    if (!HookCodeSiteRegs(s, 7, &HandleRangePenalty, nullptr, 0)) {
        why = "hook failed";
        return false;
    }
    hp::SetSites(hp::kRangedMeleePenalty, 1);
    return true;
}

bool AvRangePenalty() { return nh::Sym("IEX_Site_SafRangePenalty") != 0; }

// --- backstabMultiplied ---

void HandleBackstab(RegContext& ctx, const RegHookSite& site)
{
    ctx.rax = CallOriginal(ctx, site);
    const int mult = static_cast<std::int32_t>(ctx.rax);
    if (mult <= 1 || !hp::Active(hp::kBackstabMultiplied))
        return;
#ifdef _WIN32
    const Word attacker = static_cast<Word>(ctx.rdi), target = static_cast<Word>(ctx.r15);
#else
    const Word attacker = static_cast<Word>(ctx.r14), target = Read<Word>(static_cast<Word>(ctx.rbp - 0xc0));
#endif
    if (!attacker || !target)
        return;
    hp::FireVoid(hp::kBackstabMultiplied, [&](lua_State* L) {
        PushObject(L, attacker, SpriteType());
        PushObject(L, target, SpriteType());
        lua.pushinteger(L, mult);
        return 3;
    });
}

bool InstBackstab(std::string& why, Word, Word)
{
    Word s = 0;
    if (!CallSiteOk("IEX_Site_SafBackstab", "IEX_Target_SafBackstab", s)) {
        why = "Damage backstab multiplier site missing or not the expected call";
        Log("[hooks] backstabMultiplied: %s", why.c_str());
        return false;
    }
    if (!HookCallSiteRegs(s, &HandleBackstab)) {
        why = "hook failed";
        return false;
    }
    hp::SetSites(hp::kBackstabMultiplied, 1);
    return true;
}

bool AvBackstab() { return nh::Sym("IEX_Site_SafBackstab") && nh::Sym("IEX_Target_SafBackstab"); }

// --- tickEffectAdd ---

std::uint32_t g_durationType = 0;
constexpr std::uint16_t kTimingTicks = 10;

void HandleCheckAdd(RegContext& ctx, const RegHookSite& site)
{
#ifdef _WIN32
    const Word effect = static_cast<Word>(ctx.rcx), target = static_cast<Word>(ctx.rdx);
#else
    const Word effect = static_cast<Word>(ctx.rdi), target = static_cast<Word>(ctx.rsi);
#endif
    if (effect && hp::Active(hp::kTickEffectAdd) && Read<std::uint16_t>(effect + g_durationType) == kTimingTicks) {
        hp::FireVoid(hp::kTickEffectAdd, [&](lua_State* L) {
            PushObject(L, effect, engineTypes.Get("CGameEffect"));
            if (target)
                PushObject(L, target, SpriteType());
            else
                lua.pushnil(L);
            return 2;
        });
    }
    ctx.rax = CallOriginal(ctx, site);
}

bool InstCheckAdd(std::string& why, Word, Word)
{
    g_durationType = nh::FieldOffset("CGameEffect", "m_durationType");
    Word a = 0, b = 0;
    if (!g_durationType || !CallSiteOk("IEX_Site_SafCheckAdd0", "IEX_Target_SafCheckAdd", a) ||
        !CallSiteOk("IEX_Site_SafCheckAdd1", "IEX_Target_SafCheckAdd", b)) {
        why = "CGameEffect::CheckAdd calls (or m_durationType) missing or not the expected calls";
        Log("[hooks] tickEffectAdd: %s", why.c_str());
        return false;
    }
    if (!HookCallSiteRegs(a, &HandleCheckAdd) || !HookCallSiteRegs(b, &HandleCheckAdd)) {
        why = "hook failed";
        return false;
    }
    hp::SetSites(hp::kTickEffectAdd, 2);
    return true;
}

bool AvCheckAdd()
{
    return nh::Sym("IEX_Site_SafCheckAdd0") && nh::Sym("IEX_Site_SafCheckAdd1") && nh::Sym("IEX_Target_SafCheckAdd");
}

// --- IEX_CreateChar_CompleteHLA ---

#ifdef _WIN32
const std::uint8_t kHlaPrologue[] = {0x4C, 0x8B, 0xDC, 0x55, 0x56, 0x41, 0x55, 0x48, 0x81, 0xEC, 0xA0, 0x00, 0x00, 0x00};
#endif

Word CompleteHlaFn()
{
    Word f = nh::Sym("IEX_Fn_CompleteCharacterHLA");
#ifdef _WIN32
    if (f && !nh::BytesAre(f, kHlaPrologue, sizeof kHlaPrologue))
        f = 0;
#endif
    return f;
}

// IEX_CreateChar_CompleteHLA(screen, sprite) -> true: runs the engine's CompleteCharacterHighLevelAbilities on the
// character creation screen (CScreenCreateChar) for the sprite being created; false if this build has no such site.
int LuaCompleteHla(lua_State* L)
{
    const Word screen = ToObjectAddress(L, 1), sprite = ToObjectAddress(L, 2);
    const Word f = CompleteHlaFn();
    if (!f || !screen || !sprite) {
        lua.pushboolean(L, 0);
        return 1;
    }
    using Fn = void (*)(Word, Word);  // member function: this, CGameSprite*
    reinterpret_cast<Fn>(f)(screen, sprite);
    lua.pushboolean(L, 1);
    return 1;
}

} // namespace

void RegisterSaFeatsPoints()
{
    hp::SetInstaller(hp::kPointBlankDefender, &InstPointBlank, &AvPointBlank);
    hp::SetInstaller(hp::kRangedMeleePenalty, &InstRangePenalty, &AvRangePenalty);
    hp::SetInstaller(hp::kBackstabMultiplied, &InstBackstab, &AvBackstab);
    hp::SetInstaller(hp::kTickEffectAdd, &InstCheckAdd, &AvCheckAdd);
}

void OpenLuaSaFeats(lua_State* L)
{
    if (CompleteHlaFn()) {
        lua.pushcclosure(L, LuaCompleteHla, 0);
        lua.setglobal(L, "IEX_CreateChar_CompleteHLA");
    }
}

} // namespace iex
