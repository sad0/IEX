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
//   meleeWeaponDamage   (listener) CGameSprite::Swing, melee hit: CGameSprite::Damage returned the base weapon damage
//                       effect, which Swing then sends to the target: (effect, attacker, target). Mod: SAF_TagMelee,
//                       label SAF-CleaveMeleeDamage (Cleave marks the effect). The call site is the one IEX's sprite
//                       hooks already redirect (lua_sprite_hooks.cpp HookDamage), recognised by its return address.
//   (damageApplyBefore / damageApplyAfter: damage_listener.cpp; labels SAF-CleaveDamageStart / SAF-CleaveDamageEnd.)
// Lua functions for Cleave's extra strike (the mod builds them with EEex_JITNearAsLuaFunction under EEex):
//   IEX_Sprite_WeaponStrike(attacker, target, item, abilityIndex [, left]) -> effect address or 0: one hit roll
//     (CGameSprite::Hit) and, on a hit, the base weapon damage effect (CGameSprite::Damage), not sent; as Swing's
//     melee branch with no launcher; the main hand unless `left` is true. Objects or addresses; the attacker's action
//     is not changed.
//   IEX_Sprite_WeaponImmune(attacker, target, slot, item) -> true when the target's weapon immunities (opcode 120)
//     stop this weapon, as Swing checks before Damage (EEex.IsImmuneToWeapon, lua/IEX_SAFeats.lua).
//   IEX_MessageAddEffect(effect, sourceId, targetId [, commType [, delayFinished]]): sends the effect to the target
//     through the engine's message queue, as Swing does with the weapon damage (CMessageHandler::AddMessage of a
//     CMessageAddEffect; used by CMessageHandler:AddMessage in lua/EEex_TA.lua).
// Lua functions for the mod's enemy Power Attack / Rapid Shot choice (SAF_EnemyModes.lua; EEex.* aliases in
// lua/IEX_SAFeats.lua):
//   IEX_Sprite_CanAttackWithLeftHand(sprite) -> bool: the creature makes an off-hand attack in its attack rounds with
//     its current gear, as CGameSprite::Swing decides it: a weapon (not a shield) in slot 9 that DisableOffhand allows,
//     the selected weapon is not a "no off-hand" weapon in the magic slot, and the attacks per round give an off-hand
//     attack (2..5: the last one; 2.5..4.5: the last whole one, not at 2.5 with an item in the magic slot; 1 and 1.5:
//     none).
//   IEX_Sprite_WeaponHitChance(attacker, target, item, abilityIndex, left) -> 0..100: the share of the d20 faces with
//     which CGameSprite::Hit hits (faces x 100 / ATTACK_DICE: 5 per face), without a roll and without Hit's side
//     effects (feedback, to-hit text, critical-miss spells, berserk). Same terms as Hit: the roll plus luck clamped to
//     1..ATTACK_DICE, the target's AC modifier for the ability's damage type, HITBONUS, the attack of opportunity +4,
//     berserk +2, THAC0BONUSRIGHT / THAC0BONUSLEFT (where CheckCombatStatsWeapon put the weapon / launcher bonus,
//     proficiency, STR, DEX, melee / missile / fist bonuses, racial bonus and fighting style for the equipped
//     weapons), invisible attacker +4 (and a backstabber ignores the target's DEXMOD AC), invisible target -4, missile
//     range, hated race +4, selective to-hit bonuses and protections, against THAC0 - AC; critical hit range
//     (always hits), critical miss range (always misses); an auto-hit ability, a helpless target or a target held in
//     someone's time stop: 100. Deviations, documented: the hand bonuses are those of the equipped weapons (as in Hit:
//     another item gives the selected weapon's / off-hand weapon's bonus); IEX's own Hit points (hitRoll, toHitTotal,
//     critThreshold, pointBlankDefender, rangedMeleePenalty, the dice stats' attack die / advantage) and morpheus562's
//     fixpack switches that patch Hit (moBackstabDex, moWeaponHand) are not applied: the chance is the stock engine's.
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
//   Swing melee branch (win 0x3b8610, linux 0x44d800): Hit(target, item, ability, int& critical, offhandFlag) -> al
//     (win 0x3b91a9, linux 0x44e24b / 0x44e91e / 0x44ecfb); then GetDirection(CPoint const& target->m_pos) (win
//     0x354240, unnamed; linux symbol 0x467190) and Damage(weapon, launcher, ability, critical, target->m_typeAI,
//     target->m_nDirection, direction, target, m_leftAttack) (win 0x3b92ac, linux 0x44efcb); the returned effect
//     goes into a new CMessageAddEffect (0x20 bytes: vtable, target id +8, source id +0xc, effect +0x10, commType
//     word +0x18 = 1, delayFinished byte +0x1a = 0; vtable point win 0x58fa60, linux _ZTV+0x10 = 0xcc69c0) given
//     to CMessageHandler::AddMessage(message, 0) (win 0x204ec0, linux 0x259f90) of g_pBaldurChitin->
//     m_cMessageHandler. The other Damage calls (win 0x3b8ee4, linux 0x44f202 / 0x44ffe3) are the ranged branch.
//   Weapon immunity in Swing (win 0x3b88ee..0x3b8923, 0x3b91f7; linux WeaponEffectiveVs 0x409f80):
//     CItem::LoadWeaponIdentification(id) (win 0x1ff9e0, linux 0x233450), then the attacker's
//     m_derivedStats.m_cSelectiveWeaponTypeList (CDerivedStats +0xc18 win / +0xc10 linux)
//     .OverrideWeaponType(target->m_liveTypeAI, slot, item->GetItemType(), id) (win 0x1f9160, linux 0x231290), then
//     CImmunitiesWeapon::OnList(id) (win 0x1f9040, linux 0x230780) of the target's stats +0x3c0: m_derivedStats when
//     m_bAllowEffectListCall is set, m_tempStats otherwise.
//   Hit, to-hit terms (win 0x39e090, linux 0x431800; decomp CGameSprite06.cpp CGameSprite::Hit): THAC0 - target AC
//     (win 0x39e0cb..0x39e10a); roll CUtil::UtilRandInt(ATTACK_DICE) + 1 (win ATTACK_DICE 0x5acea8, linux 0xacfd44)
//     plus m_nLuck clamped by max(1, .) and ATTACK_DICE (win 0x39e145..0x39e18d); CItem::Demand / GetAbility (win
//     0x1fae60 / 0x1fb330), DEFAULT_ATTACK when none (win 0x5acf60, linux 0xacfcc0); thac0Bonus ==
//     CItem::THAC0_BONUS_AUTOHIT (win 0x59a05c, linux 0xac56c8) returns TRUE; damage type switch of the target's
//     m_nACCrushingMod (0x8) / MissileMod (0xa) / PiercingMod (0xc) / SlashingMod (0xe), types 6..8 the larger of two
//     (win 0x39e2b5..0x39e3c5); m_nHitbonus (CDerivedStats +0x1f4, win 0x39e404); opportunity: ((type - 2) & 0xfffd)
//     != 0, m_selectedWeapon != SLOT_FIST (win 0x5ace77, linux 0xacfbc0) or GetAIType() (vtable +0x20 win, +0x28
//     linux) .GetClass() (win 0x11dc40, linux 0x51cf60) == 20 (monk), same for the target, then the target's selected
//     weapon ability (win 0x39e42a..0x39e549); berserk (state 0x2) +2 (win 0x39e531); m_nThac0bonusleft (+0xe8) or
//     right (+0xe4) as a short (win 0x39e584 / 0x39e60f); invisible attacker (state 0x10, not type 2) -
//     INVISIBILITY_MOD (win 0x5aceac, linux 0xacfd42) and, with m_nBackstabdamagemultiplier (+0x8c) > 1, THAC0 - AC
//     plus the target's m_tDEXMOD (CRuleTables +0xee0) cell at DEXTERITY_COLUMN_AC (win 0x59e048, linux 0xac94d0),
//     row m_nDex (+0x56) (win 0x39e6cb..0x39e776); GetCanSeeInvisible (vtable +0x168 win, +0x170 linux) false and
//     the target in state 0x400010: + INVISIBILITY_MOD (win 0x39e7a3..0x39e7d6); helpless target (state 0x20) or a
//     time stop (CInfGame +0x9690) by someone else (+0x9694) on a target without m_nImmuneToTimeStop (+0x2d8):
//     TRUE (win 0x39e811..0x39e856); missile range for type 2: grid squares (CPathSearch::GRID_SQUARE_SIZEX /
//     SIZEY, win 0x59b000 / 0x59b001) minus both personal spaces (CGameAnimation: override byte +0x10 when flag 4 at
//     +0x8, else the animation's virtual GetPersonalSpace, vtable +0xc0 win / +0xc8 linux; sprite m_animation win
//     0x3c40, linux 0x3c28), MINIMUM_RANGE / LONG_RANGE / MEDIUM_RANGE and their _MOD (win 0x5acec4 / 0x5aceb4 /
//     0x5acebc, mods 0x5acec0 / 0x5aceb0 / 0x5aceb8) (win 0x39e942..0x39ea49); hated race: target m_typeAI.m_Race
//     == m_nHatedrace (+0x72) for a ranger / cleric-ranger (12 / 18) +4 (win 0x39ea6b..0x39eaac);
//     CSelectiveBonusList::GetBonus (win 0x1f8cd0, linux 0x230a50) of m_cToHitBonusList (+0x3f8) with the target's
//     GetAIType(), minus the target's m_cProtectionList (win +0xbe0, linux +0xbd8) with the attacker's (win
//     0x39ead1..0x39eb5d); hit = total >= THAC0 (win 0x39eb73); critical: roll >= ATTACK_DICE -
//     CDerivedStats::GetCriticalValue(left, CItem::GetItemType(), type, 0) (win 0x1527a0 / 0x1fbaf0, linux 0x15bd90 /
//     0x232ba0) hits (win 0x39ebc3..0x39ebd4), else roll <= GetCriticalValue(..., 1) + 1 misses (win 0x39ed3f..
//     0x39ed49). The rest (critical aversion by the target's gear, m_unk4b98 halving, feedback) does not change the
//     result.
//   Off hand (Swing, win 0x3b8610, linux 0x44d800): selected slot 34 with CItem::GetFlagsFile (win 0x1fb690, linux
//     0x232d90) & 0x2000 -> no off-hand attack (win 0x3b86fb..0x3b8712); slot 9 item of type 12 (shield) or
//     DisableOffhand(type) (win 0x352eb0, linux 0x473c40) -> none (win 0x3b8722..0x3b874c, linux 0x44dc38); numbered
//     attack frames: m_leftAttack = 1 at attack n == m_nNumberOfAttacks (<= 5), not when it is 1 (win 0x3b9bef,
//     linux 0x44f14e); 6..10 (half attacks): n == attacks - 6, not at 7 with an item in slot 34 (win 0x3b9ccf,
//     linux 0x44ebe7..0x44ec10).
#include "native_hooks_internal.h"

#include "engine_types.h"
#include "hook_points.h"
#include "iex_core.h"
#include "log.h"
#include "lua_api.h"
#include "lua_objects.h"
#include "reg_hook.h"

#include <algorithm>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <new>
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

// --- meleeWeaponDamage ---

Word g_meleeDamageSite = 0;  // the E8 of Swing's melee Damage call

bool InstMeleeDamage(std::string& why, Word, Word)
{
    // IEX's sprite hooks redirect every Damage call at startup (HookDamage, lua_sprite_hooks.cpp): the point needs the
    // melee one redirected (its call no longer reaches the engine function directly).
    const Word s = nh::Sym("IEX_Site_SwingMeleeDamage");
    const Word damage = nh::Sym("_ZN11CGameSprite6DamageEP5CItemS1_iiRK13CAIObjectTypessPS_i");
    const Word cur = s ? CallTarget(s) : 0;
    if (!cur || !damage || cur == damage) {
        why = !cur ? "Swing melee Damage call missing" : "Swing melee Damage call not redirected by IEX's sprite hooks";
        Log("[hooks] meleeWeaponDamage: %s", why.c_str());
        return false;
    }
    g_meleeDamageSite = s;
    hp::SetSites(hp::kMeleeWeaponDamage, 1);
    return true;
}

bool AvMeleeDamage() { return nh::Sym("IEX_Site_SwingMeleeDamage") != 0; }

// --- Cleave's strike ---

struct StrikeOffsets {
    bool ready = false;
    std::uint32_t pos = 0, typeAI = 0, id = 0, direction = 0, derived = 0, temp = 0, useDerived = 0, liveType = 0;
    std::uint64_t selective = 0, immunities = 0;
    Word hit = 0, damage = 0, getDirection = 0, loadId = 0, itemType = 0, override_ = 0, onList = 0, addMessage = 0,
         messageVtable = 0, chitin = 0;
    std::uint32_t handler = 0;
};

const StrikeOffsets& Offsets()
{
    static StrikeOffsets o;
    static bool done = false;
    if (done)
        return o;
    done = true;
    o.pos = nh::FieldOffset("CGameObject", "m_pos");
    o.typeAI = nh::FieldOffset("CGameObject", "m_typeAI");
    o.id = nh::FieldOffset("CGameObject", "m_id");
    o.direction = nh::FieldOffset("CGameSprite", "m_nDirection");
    o.derived = nh::FieldOffset("CGameSprite", "m_derivedStats");
    o.temp = nh::FieldOffset("CGameSprite", "m_tempStats");
    o.useDerived = nh::FieldOffset("CGameSprite", "m_bAllowEffectListCall");
    o.liveType = nh::FieldOffset("CGameSprite", "m_liveTypeAI");
    o.handler = nh::FieldOffset("CBaldurChitin", "m_cMessageHandler");
    engineTypes.Const("IEX.sa.selectiveWeaponTypes", o.selective);
    engineTypes.Const("IEX.sa.immunitiesWeapon", o.immunities);
    o.hit = nh::Sym("_ZN11CGameSprite3HitEPS_P5CItemiRii");
    o.damage = nh::Sym("_ZN11CGameSprite6DamageEP5CItemS1_iiRK13CAIObjectTypessPS_i");
    o.getDirection = nh::Sym("IEX_Fn_SpriteGetDirection");
    o.loadId = nh::Sym("IEX_Fn_ItemLoadWeaponId");
    o.itemType = nh::Sym("_ZNK5CItem11GetItemTypeEv");
    o.override_ = nh::Sym("IEX_Fn_OverrideWeaponType");
    o.onList = nh::Sym("IEX_Fn_ImmunitiesWeaponOnList");
    o.addMessage = nh::Sym("IEX_Fn_MessageHandlerAddMessage");
    o.messageVtable = nh::Sym("IEX_VT_CMessageAddEffect");
    o.chitin = nh::Sym("g_pBaldurChitin");
    o.ready = o.pos && o.typeAI && o.id && o.direction && o.hit && o.damage && o.getDirection;
    return o;
}

// Argument: an engine object or its address.
Word AddressArg(lua_State* L, int index)
{
    if (lua.type(L, index) == LUA_TNUMBER)
        return static_cast<Word>(lua.tointegerx(L, index, nullptr));
    return ToObjectAddress(L, index);
}

// IEX_Sprite_WeaponStrike(attacker, target, item, abilityIndex [, left]) -> effect address, 0 on a miss.
int LuaWeaponStrike(lua_State* L)
{
    const StrikeOffsets& o = Offsets();
    const Word attacker = AddressArg(L, 1), target = AddressArg(L, 2), item = AddressArg(L, 3);
    const int ability = static_cast<int>(lua.tointegerx(L, 4, nullptr));
    const Word left = lua.toboolean(L, 5) ? 1 : 0;
    if (!o.ready || !attacker || !target || !item) {
        lua.pushinteger(L, 0);
        return 1;
    }
    int critical = 0;
    using HitFn = std::uint8_t (*)(Word, Word, Word, int, int*, int);
    if (!reinterpret_cast<HitFn>(o.hit)(attacker, target, item, ability, &critical, static_cast<int>(left))) {
        lua.pushinteger(L, 0);
        return 1;
    }
    using DirFn = std::int16_t (*)(Word, Word);
    const std::int16_t direction = reinterpret_cast<DirFn>(o.getDirection)(attacker, target + o.pos);
    using DamageFn = Word (*)(Word, Word, Word, Word, Word, Word, Word, Word, Word, Word);
    const Word effect = reinterpret_cast<DamageFn>(o.damage)(
        attacker, item, 0, static_cast<Word>(static_cast<std::uint32_t>(ability)),
        static_cast<Word>(static_cast<std::uint32_t>(critical)), target + o.typeAI,
        static_cast<Word>(static_cast<std::uint16_t>(Read<std::int16_t>(target + o.direction))),
        static_cast<Word>(static_cast<std::uint16_t>(direction)), target, left);
    lua.pushinteger(L, static_cast<lua_Integer>(effect));
    return 1;
}

// IEX_Sprite_WeaponImmune(attacker, target, slot, item) -> bool
int LuaWeaponImmune(lua_State* L)
{
    const StrikeOffsets& o = Offsets();
    const Word attacker = AddressArg(L, 1), target = AddressArg(L, 2), item = AddressArg(L, 4);
    const int slot = static_cast<int>(lua.tointegerx(L, 3, nullptr));
    if (!attacker || !target || !item || !o.loadId || !o.itemType || !o.override_ || !o.onList || !o.selective ||
        !o.immunities || !o.derived || !o.temp || !o.useDerived || !o.liveType) {
        lua.pushboolean(L, 0);
        return 1;
    }
    alignas(8) std::uint8_t id[64] = {};  // CWeaponIdentification (0x10 bytes), with room to spare
    reinterpret_cast<void (*)(Word, void*)>(o.loadId)(item, id);
    const int type = reinterpret_cast<std::uint16_t (*)(Word)>(o.itemType)(item);
    reinterpret_cast<void (*)(Word, Word, int, int, void*)>(o.override_)(
        attacker + o.derived + static_cast<Word>(o.selective), target + o.liveType, slot, type, id);
    const Word stats = target + (Read<std::int32_t>(target + o.useDerived) != 0 ? o.derived : o.temp);
    const int immune = reinterpret_cast<int (*)(Word, const void*)>(o.onList)(stats + static_cast<Word>(o.immunities), id);
    lua.pushboolean(L, immune != 0);
    return 1;
}

// --- EEex.CanAttackWithLeftHand / EEex.GetWeaponHitChance ---

struct HitOffsets {
    bool ready = false, leftReady = false;
    // CGameSprite / CGameObject
    std::uint32_t useDerived = 0, derived = 0, temp = 0, equipment = 0, selected = 0, selectedAbility = 0, animation = 0,
                  typeAI = 0, pos = 0, id = 0;
    // CDerivedStats (m_generalState is at 0)
    std::uint32_t ac = 0, acCrushing = 0, acMissile = 0, acPiercing = 0, acSlashing = 0, thac0 = 0, attacks = 0,
                  luck = 0, dex = 0, hatedRace = 0, backstab = 0, thac0Right = 0, thac0Left = 0, hitBonus = 0,
                  immuneTimeStop = 0, toHitList = 0, protectionList = 0;
    // CBaldurChitin / CInfGame / C2DArray
    std::uint32_t objectGame = 0, timeStopCaster = 0, tableArray = 0, tableDefault = 0, tableSizeX = 0, tableSizeY = 0;
    std::uint64_t timeStop = 0, dexTable = 0, vtAIType = 0, vtSeeInvisible = 0, vtPersonalSpace = 0, animFlags = 0,
                  animSpace = 0;
    Word demand = 0, getAbility = 0, itemType = 0, flagsFile = 0, critical = 0, bonus = 0, getClass = 0,
         disableOffhand = 0, chitin = 0;
    Word attackDice = 0, invisMod = 0, defaultAttack = 0, autohit = 0, slotFist = 0, dexColumnAC = 0, gridX = 0,
         gridY = 0, rangeMin = 0, rangeMinMod = 0, rangeMed = 0, rangeMedMod = 0, rangeLong = 0, rangeLongMod = 0;
};

constexpr int kSlotShield = 9, kSlotMagicWeapon = 34, kItemTypeShield = 12, kClassMonk = 20, kClassRanger = 12,
              kClassClericRanger = 18;
constexpr std::uint32_t kItemFlagNoOffhand = 0x2000;
constexpr std::uint32_t kStateBerserk = 0x2, kStateInvisible = 0x10, kStateHelpless = 0x20,
                        kStateImprovedInvisibility = 0x400000;
// Item_ability_st: type (byte 0), thac0Bonus +0x14, damageType +0x1c
constexpr std::uint32_t kAbilityThac0Bonus = 0x14, kAbilityDamageType = 0x1c;

const HitOffsets& HitOff()
{
    static HitOffsets o;
    static bool done = false;
    if (done)
        return o;
    done = true;
    auto F = [](const char* t, const char* f) { return nh::FieldOffset(t, f); };
    o.useDerived = F("CGameSprite", "m_bAllowEffectListCall");
    o.derived = F("CGameSprite", "m_derivedStats");
    o.temp = F("CGameSprite", "m_tempStats");
    o.equipment = F("CGameSprite", "m_equipment");
    o.selected = F("CGameSpriteEquipment", "m_selectedWeapon");
    o.selectedAbility = F("CGameSpriteEquipment", "m_selectedWeaponAbility");
    o.animation = F("CGameSprite", "m_animation");
    o.typeAI = F("CGameObject", "m_typeAI");
    o.pos = F("CGameObject", "m_pos");
    o.id = F("CGameObject", "m_id");
    o.ac = F("CDerivedStats", "m_nArmorClass");
    o.acCrushing = F("CDerivedStats", "m_nACCrushingMod");
    o.acMissile = F("CDerivedStats", "m_nACMissileMod");
    o.acPiercing = F("CDerivedStats", "m_nACPiercingMod");
    o.acSlashing = F("CDerivedStats", "m_nACSlashingMod");
    o.thac0 = F("CDerivedStats", "m_nTHAC0");
    o.attacks = F("CDerivedStats", "m_nNumberOfAttacks");
    o.luck = F("CDerivedStats", "m_nLuck");
    o.dex = F("CDerivedStats", "m_nDEX");
    o.hatedRace = F("CDerivedStats", "m_nHatedRace");
    o.backstab = F("CDerivedStats", "m_nBackstabDamageMultiplier");
    o.thac0Right = F("CDerivedStats", "m_THAC0BonusRight");
    o.thac0Left = F("CDerivedStats", "m_THAC0BonusLeft");
    o.hitBonus = F("CDerivedStats", "m_nHitBonus");
    o.immuneTimeStop = F("CDerivedStats", "m_nImmuneToTimeStop");
    o.toHitList = F("CDerivedStats", "m_cToHitBonusList");
    o.protectionList = F("CDerivedStats", "m_cProtectionList");
    o.objectGame = F("CBaldurChitin", "m_pObjectGame");
    o.timeStopCaster = F("CInfGame", "m_nTimeStopCaster");
    o.tableArray = F("C2DArray", "m_pArray");
    o.tableDefault = F("C2DArray", "m_default");
    o.tableSizeX = F("C2DArray", "m_nSizeX");
    o.tableSizeY = F("C2DArray", "m_nSizeY");
    engineTypes.Const("IEX.sa.hit.timeStop", o.timeStop);
    engineTypes.Const("IEX.sa.hit.dexModTable", o.dexTable);
    engineTypes.Const("IEX.sa.hit.vtGetAIType", o.vtAIType);
    engineTypes.Const("IEX.sa.hit.vtCanSeeInvisible", o.vtSeeInvisible);
    engineTypes.Const("IEX.sa.hit.vtPersonalSpace", o.vtPersonalSpace);
    engineTypes.Const("IEX.sa.hit.animFlags", o.animFlags);
    engineTypes.Const("IEX.sa.hit.animPersonalSpace", o.animSpace);
    o.demand = nh::Sym("_ZN5CItem6DemandEv");
    o.getAbility = nh::Sym("_ZNK5CItem10GetAbilityEi");
    o.itemType = nh::Sym("_ZNK5CItem11GetItemTypeEv");
    o.flagsFile = nh::Sym("_ZN5CItem12GetFlagsFileEv");
    o.critical = nh::Sym("_ZN13CDerivedStats16GetCriticalValueEiiii");
    o.bonus = nh::Sym("_ZN19CSelectiveBonusList8GetBonusERK13CAIObjectType");
    o.getClass = nh::Sym("_ZNK13CAIObjectType8GetClassEv");
    o.disableOffhand = nh::Sym("_ZN11CGameSprite14DisableOffhandEs");
    o.chitin = nh::Sym("g_pBaldurChitin");
    o.attackDice = nh::Sym("_ZN11CGameSprite11ATTACK_DICEE");
    o.invisMod = nh::Sym("_ZN11CGameSprite16INVISIBILITY_MODE");
    o.defaultAttack = nh::Sym("_ZN11CGameSprite14DEFAULT_ATTACKE");
    o.autohit = nh::Sym("_ZN5CItem19THAC0_BONUS_AUTOHITE");
    o.slotFist = nh::Sym("_ZN20CGameSpriteEquipment9SLOT_FISTE");
    o.dexColumnAC = nh::Sym("_ZN11CRuleTables19DEXTERITY_COLUMN_ACE");
    o.gridX = nh::Sym("_ZN11CPathSearch17GRID_SQUARE_SIZEXE");
    o.gridY = nh::Sym("_ZN11CPathSearch17GRID_SQUARE_SIZEYE");
    o.rangeMin = nh::Sym("_ZN11CGameSprite13MINIMUM_RANGEE");
    o.rangeMinMod = nh::Sym("_ZN11CGameSprite17MINIMUM_RANGE_MODE");
    o.rangeMed = nh::Sym("_ZN11CGameSprite12MEDIUM_RANGEE");
    o.rangeMedMod = nh::Sym("_ZN11CGameSprite16MEDIUM_RANGE_MODE");
    o.rangeLong = nh::Sym("_ZN11CGameSprite10LONG_RANGEE");
    o.rangeLongMod = nh::Sym("_ZN11CGameSprite14LONG_RANGE_MODE");
    const bool sprite = o.useDerived && o.derived && o.temp && o.equipment && o.selected && o.selectedAbility;
    o.leftReady = sprite && o.attacks && o.itemType && o.flagsFile && o.disableOffhand;
    o.ready = sprite && o.animation && o.typeAI && o.pos && o.id && o.ac && o.acCrushing && o.acMissile &&
              o.acPiercing && o.acSlashing && o.thac0 && o.luck && o.dex && o.hatedRace && o.backstab &&
              o.thac0Right && o.thac0Left && o.hitBonus && o.immuneTimeStop && o.toHitList && o.protectionList &&
              o.objectGame && o.timeStopCaster && o.tableArray && o.tableDefault && o.tableSizeX && o.tableSizeY &&
              o.timeStop && o.dexTable && o.vtAIType && o.vtSeeInvisible && o.vtPersonalSpace && o.animFlags &&
              o.animSpace && o.demand && o.getAbility && o.itemType && o.critical && o.bonus && o.getClass &&
              o.chitin && o.attackDice && o.invisMod && o.defaultAttack && o.autohit && o.slotFist &&
              o.dexColumnAC && o.gridX && o.gridY && o.rangeMin && o.rangeMinMod && o.rangeMed && o.rangeMedMod &&
              o.rangeLong && o.rangeLongMod;
    if (!o.ready || !o.leftReady)
        Log("[sa] hit chance / off-hand functions: engine data missing (hit chance %s, off hand %s)",
            o.ready ? "ok" : "missing", o.leftReady ? "ok" : "missing");
    return o;
}

// CGameSprite::GetActiveStats (inlined by the engine)
Word ActiveStats(const HitOffsets& o, Word sprite)
{
    return sprite + (Read<std::int32_t>(sprite + o.useDerived) != 0 ? o.derived : o.temp);
}

Word EquipItem(const HitOffsets& o, Word sprite, int slot)
{
    return Read<Word>(sprite + o.equipment + static_cast<Word>(slot) * 8);  // m_items: CItem*[39] at 0
}

int ItemType(const HitOffsets& o, Word item) { return reinterpret_cast<std::uint16_t (*)(Word)>(o.itemType)(item); }

// CItem::Demand then CItem::GetAbility (nullptr when the item has no such ability)
Word ItemAbility(const HitOffsets& o, Word item, int index)
{
    reinterpret_cast<void (*)(Word)>(o.demand)(item);
    return reinterpret_cast<Word (*)(Word, int)>(o.getAbility)(item, index);
}

template <typename R>
R VirtualCall(Word object, std::uint64_t slot)
{
    const Word vt = Read<Word>(object);
    return reinterpret_cast<R (*)(Word)>(Read<Word>(vt + static_cast<Word>(slot)))(object);
}

int ClassOf(const HitOffsets& o, Word aiType) { return reinterpret_cast<std::uint8_t (*)(Word)>(o.getClass)(aiType); }

// GetAIType() as Hit calls it (virtual)
Word AIType(const HitOffsets& o, Word sprite) { return VirtualCall<Word>(sprite, o.vtAIType); }

// CGameAnimation::GetPersonalSpace, inlined in Hit: the override byte when flag 4 is set, else the animation's own.
int PersonalSpace(const HitOffsets& o, Word sprite)
{
    const Word anim = sprite + o.animation;
    if (Read<std::uint8_t>(anim + static_cast<Word>(o.animFlags)) & 4)
        return Read<std::uint8_t>(anim + static_cast<Word>(o.animSpace));
    const Word type = Read<Word>(anim);  // CGameAnimationType*
    return type ? VirtualCall<std::uint8_t>(type, o.vtPersonalSpace) : 0;
}

bool IsRangedType(int type)  // ((type - 2) & 0xfffd) == 0 on a 16-bit value: types 2 (ranged) and 4 (launcher)
{
    return (static_cast<std::uint16_t>(type - 2) & 0xfffd) == 0;
}

// The target's DEXMOD.2DA AC column at its DEX (C2DArray::GetAt inlined, then sscanf "%d").
int DexAC(const HitOffsets& o, Word targetStats)
{
    const Word chitin = Read<Word>(o.chitin);
    const Word game = chitin ? Read<Word>(chitin + o.objectGame) : 0;
    if (!game)
        return 0;
    const Word table = game + static_cast<Word>(o.dexTable);
    const int x = Read<std::int16_t>(o.dexColumnAC), y = Read<std::int16_t>(targetStats + o.dex);
    const int sizeX = Read<std::int16_t>(table + o.tableSizeX), sizeY = Read<std::int16_t>(table + o.tableSizeY);
    Word cell = table + o.tableDefault;
    if (x < sizeX && (x | y) >= 0 && y < sizeY)
        cell = Read<Word>(table + o.tableArray) + static_cast<Word>(y * sizeX + x) * 8;
    const char* text = Read<const char*>(cell);  // CString: its character pointer
    return text ? static_cast<int>(std::strtol(text, nullptr, 10)) : 0;  // as the engine's sscanf("%d")
}

// CGameSprite::Swing's off-hand decision with the current gear (see the header).
bool CanAttackWithLeftHand(const HitOffsets& o, Word sprite)
{
    const int selected = Read<std::uint8_t>(sprite + o.equipment + o.selected);
    const Word magic = EquipItem(o, sprite, kSlotMagicWeapon);
    if (selected == kSlotMagicWeapon && magic &&
        (reinterpret_cast<std::uint32_t (*)(Word)>(o.flagsFile)(magic) & kItemFlagNoOffhand))
        return false;
    const Word offhand = EquipItem(o, sprite, kSlotShield);
    if (!offhand)
        return false;
    const int type = ItemType(o, offhand);
    if (type == kItemTypeShield)
        return false;
    if (reinterpret_cast<int (*)(Word, Word)>(o.disableOffhand)(sprite, static_cast<Word>(static_cast<std::uint16_t>(type))))
        return false;
    const int attacks = Read<std::int16_t>(ActiveStats(o, sprite) + o.attacks);
    if (attacks <= 5)
        return attacks >= 2;
    return attacks >= 7 && !(attacks == 7 && magic);
}

// CGameSprite::Hit's to-hit test for every face of the die: returns the number of faces that hit and the die size.
int HitFaces(const HitOffsets& o, Word attacker, Word target, Word weapon, int abilityIndex, bool left, int& dice)
{
    const Word sa = ActiveStats(o, attacker), st = ActiveStats(o, target);
    dice = Read<std::int16_t>(o.attackDice);
    const std::int16_t thac0Base =
        static_cast<std::int16_t>(Read<std::int16_t>(sa + o.thac0) - Read<std::int16_t>(st + o.ac));
    std::int16_t thac0 = thac0Base;
    const int luck = Read<std::int16_t>(sa + o.luck);

    Word ability = ItemAbility(o, weapon, abilityIndex);
    if (!ability)
        ability = o.defaultAttack;
    if (Read<std::int16_t>(ability + kAbilityThac0Bonus) == Read<std::int16_t>(o.autohit))
        return dice;

    // everything Hit adds to the roll after the luck clamp
    std::int16_t mods = 0;
    auto add = [&](int v) { mods = static_cast<std::int16_t>(mods + v); };
    int ac = 0;
    const auto acOf = [&](std::uint32_t f) { return static_cast<int>(Read<std::int16_t>(st + f)); };
    switch (Read<std::uint16_t>(ability + kAbilityDamageType)) {
    case 1: ac = acOf(o.acPiercing); break;
    case 2:
    case 5: ac = acOf(o.acCrushing); break;
    case 3: ac = acOf(o.acSlashing); break;
    case 4: ac = acOf(o.acMissile); break;
    case 6: ac = acOf(o.acCrushing) < acOf(o.acPiercing) ? acOf(o.acPiercing) : acOf(o.acCrushing); break;
    case 7: ac = acOf(o.acSlashing) < acOf(o.acPiercing) ? acOf(o.acPiercing) : acOf(o.acSlashing); break;
    case 8: ac = acOf(o.acCrushing) < acOf(o.acSlashing) ? acOf(o.acSlashing) : acOf(o.acCrushing); break;
    default: break;
    }
    add(static_cast<std::int16_t>(ac));
    add(Read<std::int16_t>(sa + o.hitBonus));

    // attack of opportunity
    const int type = Read<std::uint8_t>(ability);
    const int fist = Read<std::uint8_t>(o.slotFist);
    const bool armed = Read<std::uint8_t>(attacker + o.equipment + o.selected) != fist ||
                       ClassOf(o, AIType(o, attacker)) == kClassMonk;
    bool opportunity = false, checkWeapon = false;
    if (!IsRangedType(type) && armed) {
        if (Read<std::uint8_t>(target + o.equipment + o.selected) == fist && ClassOf(o, AIType(o, target)) != kClassMonk)
            opportunity = true;
        else
            checkWeapon = true;
    }
    if (!opportunity) {
        const Word targetWeapon = EquipItem(o, target, Read<std::uint8_t>(target + o.equipment + o.selected));
        if (targetWeapon) {
            const Word ta = ItemAbility(o, targetWeapon, Read<std::uint16_t>(target + o.equipment + o.selectedAbility));
            if (checkWeapon && (!ta || IsRangedType(Read<std::uint8_t>(ta))))
                opportunity = true;
        } else if (checkWeapon) {
            opportunity = true;
        }
    }
    if (opportunity)
        add(4);

    const std::uint32_t stateA = Read<std::uint32_t>(sa), stateT = Read<std::uint32_t>(st);
    if (stateA & kStateBerserk)
        add(2);
    add(static_cast<std::int16_t>(Read<std::int32_t>(sa + (left ? o.thac0Left : o.thac0Right))));

    const int invisMod = Read<std::int16_t>(o.invisMod);
    if (type != 2 && (stateA & kStateInvisible)) {
        add(-invisMod);
        if (Read<std::int16_t>(sa + o.backstab) > 1)
            thac0 = static_cast<std::int16_t>(thac0Base + DexAC(o, st));
    }
    if (!VirtualCall<int>(attacker, o.vtSeeInvisible) && (stateT & (kStateInvisible | kStateImprovedInvisibility)))
        add(invisMod);

    if (stateT & kStateHelpless)
        return dice;
    {
        const Word chitin = Read<Word>(o.chitin);
        const Word game = chitin ? Read<Word>(chitin + o.objectGame) : 0;
        if (game && Read<std::int32_t>(game + static_cast<Word>(o.timeStop)) != 0 &&
            Read<std::int32_t>(target + o.id) != Read<std::int32_t>(game + o.timeStopCaster) &&
            Read<std::int32_t>(st + o.immuneTimeStop) == 0)
            return dice;
    }

    if (type == 2) {
        const int gx = Read<std::uint8_t>(o.gridX), gy = Read<std::uint8_t>(o.gridY);
        const int ax = Read<std::int32_t>(attacker + o.pos), ay = Read<std::int32_t>(attacker + o.pos + 4);
        const int tx = Read<std::int32_t>(target + o.pos), ty = Read<std::int32_t>(target + o.pos + 4);
        const int dx = ax / gx - tx / gx, dy = ay / gy - ty / gy;
        int distance = dx * dx + dy * dy;
        const int space = (PersonalSpace(o, attacker) - 1) >> 1;
        const int targetSpace = (PersonalSpace(o, target) - 1) >> 1;
        distance -= static_cast<std::uint8_t>(static_cast<std::uint8_t>(space) + targetSpace - 1);
        const auto R16 = [](Word a) { return static_cast<int>(Read<std::int16_t>(a)); };
        int range = 0;
        if (R16(o.rangeMin) * R16(o.rangeMin) > distance)
            range = R16(o.rangeMinMod);
        else if (R16(o.rangeLong) * R16(o.rangeLong) < distance)
            range = R16(o.rangeLongMod);
        else if (R16(o.rangeMed) * R16(o.rangeMed) < distance)
            range = R16(o.rangeMedMod);
        add(range);
    }

    const Word typeA = attacker + o.typeAI, typeT = target + o.typeAI;
    const int classA = ClassOf(o, typeA);
    if (Read<std::uint8_t>(typeT + 0xa) == Read<std::int16_t>(sa + o.hatedRace) &&  // CAIObjectType::m_Race
        (classA == kClassRanger || classA == kClassClericRanger))
        add(4);

    using BonusFn = std::int16_t (*)(Word, Word);
    add(reinterpret_cast<BonusFn>(o.bonus)(sa + o.toHitList, AIType(o, target)));
    add(-reinterpret_cast<BonusFn>(o.bonus)(st + o.protectionList, AIType(o, attacker)));

    using CriticalFn = int (*)(Word, int, int, int, int);
    const int itemType = ItemType(o, weapon);
    const int critHit = reinterpret_cast<CriticalFn>(o.critical)(sa, left ? 1 : 0, itemType, type, 0);
    const int critMiss = reinterpret_cast<CriticalFn>(o.critical)(sa, left ? 1 : 0, itemType, type, 1);

    int faces = 0;
    for (int roll = 1; roll <= dice; ++roll) {
        std::int16_t total = static_cast<std::int16_t>(std::max(1, static_cast<int>(static_cast<std::int16_t>(roll + luck))));
        if (dice <= total)
            total = static_cast<std::int16_t>(dice);
        total = static_cast<std::int16_t>(total + mods);
        bool hit;
        if (roll >= dice - critHit)
            hit = true;
        else if (roll <= critMiss + 1)
            hit = false;
        else
            hit = total >= thac0;
        if (hit)
            ++faces;
    }
    return faces;
}

// IEX_Sprite_CanAttackWithLeftHand(sprite) -> bool
int LuaCanAttackWithLeftHand(lua_State* L)
{
    const HitOffsets& o = HitOff();
    const Word sprite = AddressArg(L, 1);
    lua.pushboolean(L, o.leftReady && sprite && CanAttackWithLeftHand(o, sprite) ? 1 : 0);
    return 1;
}

// IEX_Sprite_WeaponHitChance(attacker, target, item, abilityIndex, left) -> 0..100 (nil when the engine data is
// missing or an argument is not an object)
int LuaWeaponHitChance(lua_State* L)
{
    const HitOffsets& o = HitOff();
    const Word attacker = AddressArg(L, 1), target = AddressArg(L, 2), item = AddressArg(L, 3);
    const int ability = static_cast<int>(lua.tointegerx(L, 4, nullptr));
    const bool left = lua.toboolean(L, 5) != 0;
    if (!o.ready || !attacker || !target || !item) {
        lua.pushnil(L);
        return 1;
    }
    int dice = 0;
    const int faces = HitFaces(o, attacker, target, item, ability, left, dice);
    lua.pushinteger(L, dice > 0 ? faces * 100 / dice : 0);
    return 1;
}

void* EngineNewMessage(std::size_t size)
{
#if defined(_WIN32)
    const Word fn = nh::Sym("IEX_OperatorNew");
    return fn ? reinterpret_cast<void* (*)(std::size_t)>(fn)(size) : nullptr;
#else
    return ::operator new(size, std::nothrow);
#endif
}

// IEX_MessageAddEffect(effect, sourceId, targetId [, commType [, delayFinished]]) -> true when sent
int LuaMessageAddEffect(lua_State* L)
{
    const StrikeOffsets& o = Offsets();
    const Word effect = AddressArg(L, 1);
    const auto source = static_cast<std::int32_t>(lua.tointegerx(L, 2, nullptr));
    const auto target = static_cast<std::int32_t>(lua.tointegerx(L, 3, nullptr));
    const auto comm = static_cast<std::uint16_t>(lua.type(L, 4) == LUA_TNUMBER ? lua.tointegerx(L, 4, nullptr) : 1);
    const std::uint8_t delay = lua.toboolean(L, 5) ? 1 : 0;
    const Word chitin = o.chitin ? Read<Word>(o.chitin) : 0;
    if (!effect || !o.addMessage || !o.messageVtable || !o.handler || !chitin) {
        lua.pushboolean(L, 0);
        return 1;
    }
    auto* m = static_cast<std::uint8_t*>(EngineNewMessage(0x20));
    if (!m) {
        lua.pushboolean(L, 0);
        return 1;
    }
    std::memset(m, 0, 0x20);
    std::memcpy(m, &o.messageVtable, 8);
    std::memcpy(m + 0x8, &target, 4);
    std::memcpy(m + 0xc, &source, 4);
    std::memcpy(m + 0x10, &effect, 8);
    std::memcpy(m + 0x18, &comm, 2);
    m[0x1a] = delay;
    reinterpret_cast<void (*)(Word, Word, int)>(o.addMessage)(chitin + o.handler, reinterpret_cast<Word>(m), 0);
    lua.pushboolean(L, 1);
    return 1;
}

} // namespace

// Called by the sprite hooks' Damage replacement (lua_sprite_hooks.cpp) after the engine's Damage call.
void SaWeaponDamageDone(std::uintptr_t returnAddress, std::uintptr_t effect, std::uintptr_t attacker,
                        std::uintptr_t target)
{
    if (!effect || !attacker || !target || !g_meleeDamageSite || returnAddress != g_meleeDamageSite + 5 ||
        !hp::Active(hp::kMeleeWeaponDamage))
        return;
    hp::FireVoid(hp::kMeleeWeaponDamage, [&](lua_State* L) {
        PushObject(L, effect, engineTypes.Get("CGameEffect"));
        PushObject(L, attacker, SpriteType());
        PushObject(L, target, SpriteType());
        return 3;
    });
}

void RegisterSaFeatsPoints()
{
    hp::SetInstaller(hp::kPointBlankDefender, &InstPointBlank, &AvPointBlank);
    hp::SetInstaller(hp::kRangedMeleePenalty, &InstRangePenalty, &AvRangePenalty);
    hp::SetInstaller(hp::kBackstabMultiplied, &InstBackstab, &AvBackstab);
    hp::SetInstaller(hp::kTickEffectAdd, &InstCheckAdd, &AvCheckAdd);
    hp::SetInstaller(hp::kMeleeWeaponDamage, &InstMeleeDamage, &AvMeleeDamage);
}

void OpenLuaSaFeats(lua_State* L)
{
    if (Offsets().ready) {
        lua.pushcclosure(L, LuaWeaponStrike, 0);
        lua.setglobal(L, "IEX_Sprite_WeaponStrike");
    }
    lua.pushcclosure(L, LuaWeaponImmune, 0);
    lua.setglobal(L, "IEX_Sprite_WeaponImmune");
    lua.pushcclosure(L, LuaMessageAddEffect, 0);
    lua.setglobal(L, "IEX_MessageAddEffect");
    lua.pushcclosure(L, LuaCanAttackWithLeftHand, 0);
    lua.setglobal(L, "IEX_Sprite_CanAttackWithLeftHand");
    lua.pushcclosure(L, LuaWeaponHitChance, 0);
    lua.setglobal(L, "IEX_Sprite_WeaponHitChance");
    if (CompleteHlaFn()) {
        lua.pushcclosure(L, LuaCompleteHla, 0);
        lua.setglobal(L, "IEX_CreateChar_CompleteHLA");
    }
}

} // namespace iex
