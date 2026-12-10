// See metamagic.h. Engine evidence (sad0/ee-decomp-private, Linux 2.7.3 binary and Baldur.exe 2.7.3):
//   - CGameEffectDamage::ApplyEffect (Linux 0x1ec050 / Windows 0x1ad150): after the early returns
//     (invulnerable, dead...) the dice loop `for (n < m_numDice) roll += UtilRandInt(m_diceSize, -target luck) + 1`,
//     one call site (Linux 0x1ec273: effect in rbp, creature in rbx; Windows 0x1ad49d: effect r14, creature rbx);
//     the damage type (m_dWFlags high word) is read after it.
//   - CGameEffectHeal::ApplyEffect (Linux 0x1db730 / Windows 0x1b50e0): the same loop with + luck
//     at the start (Linux 0x1db77f: effect rbp, creature r12; Windows 0x1b513a: effect rbp, creature rsi).
//   - CGameEffect::CheckSave: magic resistance "m_nResistMagic > roll" with the sprite's round roll
//     m_magicResistRoll (0..99, bit 7 = used), passed by CGameSprite::AddEffect -> CheckAdd.
//   - Spell / SpellPoint / HaveSpell: silence test on the active general state
//     (STATE_SILENCED 0x1000) unless the spell is castable silenced. GetActiveStats is inlined (m_derivedStats or
//     m_tempStats, Linux `testb $0x10, 0x1dc1(%rbx)` / `0x1121(%rbx)`). Their only engine calls: Spell / SpellPoint
//     from CGameSprite::ExecuteAction (Linux 0x45cbc1 / 0x45cb5e, Windows 0x396b5d / 0x39723b), HaveSpell from the
//     HaveSpell triggers and the inventory's identify button (Linux 0x1641c9 0x4559fa 0x36b51f; Windows 0x158d47
//     0x39558c 0x3955aa 0x2cd6ca, HaveSpell = 0x39d860 found by its silence / dead magic tests). The other silence
//     tests (CanSpeak, sounds, battle song) are not about casting and keep the bit.
//   - CheckCastingRange (Linux 0x41b8a0 / Windows 0x38b840, inlined nowhere): the ability the
//     caster level picks, in range when its range is 0xffff or (range + 2)^2 >= dx^2 + dy^2 in grid cells; called by
//     Spell, SpellPoint, ForceSpell, ForceSpellPoint (Linux 0x438992 0x43b7dd 0x55613b 0x557f36; Windows 0x3b4675
//     0x3b62d1 0x16c909 0x16d94d).
//   - spell failure "failure > rand 0..99" with m_nSpellfailuremage / priest (CDerivedStats +0x82 /
//     +0x84, checked against Baldur.exe's opcode 60 writes); dead magic m_nDeadMagic +0x2d4.
#include "metamagic.h"

#include "callsite_hook.h"
#include "damage_dice_rules.h"
#include "dice.h"
#include "engine_types.h"
#include "hook_points.h"
#include "iex_core.h"
#include "log.h"
#include "lua_api.h"
#include "lua_objects.h"
#include "opcodes.h"
#include "reg_hook.h"

#include <cstring>
#include <utility>

namespace iex {

namespace {

using Word = std::uintptr_t;
namespace dd = damage_dice;

template <typename T>
T Read(Word address)
{
    T v;
    std::memcpy(&v, reinterpret_cast<const void*>(address), sizeof(T));
    return v;
}

template <typename T>
void Write(Word address, T v)
{
    std::memcpy(reinterpret_cast<void*>(address), &v, sizeof(T));
}

std::uint32_t FieldOffset(const char* type, const char* field)
{
    const TypeDesc* t = engineTypes.Get(type);
    std::uint32_t offset = 0;
    return t && t->Find(field, offset) ? offset : 0;
}

Word Abs(std::uint32_t rva) { return rva ? EngineImageBase() + rva : 0; }

// --- Stats ---

constexpr const char* kStatNames[static_cast<int>(MetaStat::Count)] = {
    "IEX_WEAPON_DICE_ADVANTAGE", "IEX_WEAPON_DICE_DISADVANTAGE", "IEX_DICE_REROLL_BELOW",
    "IEX_SPELL_DICE_ADVANTAGE", "IEX_SPELL_DICE_DISADVANTAGE", "IEX_SPELL_DICE_REROLL_BELOW",
    "IEX_SPELL_PENETRATION", "IEX_DAMAGE_TYPE_SUBST", "IEX_IGNORE_SILENCE", "IEX_IGNORE_SPELL_FAILURE",
    "IEX_SPELL_RANGE_PERCENT", "IEX_SPELL_MIN_RANGE"};
int g_statIds[static_cast<int>(MetaStat::Count)] = {};
bool g_statsLooked = false, g_anyStat = false, g_weaponStats = false, g_spellDiceStats = false, g_passStats = false,
     g_silenceStat = false, g_rangeStats = false;

void LookStats()
{
    if (g_statsLooked)
        return;
    g_statsLooked = true;
    for (int i = 0; i < static_cast<int>(MetaStat::Count); ++i) {
        g_statIds[i] = ExtendedStatId(kStatNames[i]);
        g_anyStat = g_anyStat || g_statIds[i] > 0;
    }
    auto has = [](MetaStat s) { return g_statIds[static_cast<int>(s)] > 0; };
    g_weaponStats = has(MetaStat::WeaponAdvantage) || has(MetaStat::WeaponDisadvantage) ||
                    has(MetaStat::WeaponRerollBelow);
    g_spellDiceStats = has(MetaStat::SpellAdvantage) || has(MetaStat::SpellDisadvantage) ||
                       has(MetaStat::SpellRerollBelow);
    g_passStats = has(MetaStat::IgnoreSpellFailure);
    g_silenceStat = has(MetaStat::IgnoreSilence);
    g_rangeStats = has(MetaStat::SpellRangePercent) || has(MetaStat::SpellMinRange);
}

// --- Engine data ---

constexpr std::uint8_t kTypeSprite = 0x31;
constexpr std::uint32_t kSourceTypeSpell = 1;
constexpr std::uint32_t kStateSilenced = 0x1000;
constexpr const char* kGetShare = "_ZN16CGameObjectArray8GetShareEiPP11CGameObjectb";

struct Offsets {
    std::uint32_t objectType = 0, id = 0;
    std::uint32_t effOpcode = 0, effFlags = 0, effNumDice = 0, effDiceSize = 0, effSourceType = 0, effSourceId = 0;
    std::uint32_t mrRoll = 0, derived = 0, temp = 0, pos = 0;
    std::uint32_t generalState = 0, failureMage = 0, failurePriest = 0, deadMagic = 0;
    Word getShare = 0;
    bool effects = false, pass = false;
} g_off;
const TypeDesc* g_spriteType = nullptr;

void LoadOffsets()
{
    g_off.objectType = FieldOffset("CGameObject", "m_objectType");
    g_off.id = FieldOffset("CGameObject", "m_id");
    g_off.effOpcode = FieldOffset("CGameEffect", "m_effectId");
    g_off.effFlags = FieldOffset("CGameEffect", "m_dWFlags");
    g_off.effNumDice = FieldOffset("CGameEffect", "m_numDice");
    g_off.effDiceSize = FieldOffset("CGameEffect", "m_diceSize");
    g_off.effSourceType = FieldOffset("CGameEffect", "m_sourceType");
    g_off.effSourceId = FieldOffset("CGameEffect", "m_sourceId");
    g_off.mrRoll = FieldOffset("CGameSprite", "m_magicResistRoll");
    g_off.derived = FieldOffset("CGameSprite", "m_derivedStats");
    g_off.temp = FieldOffset("CGameSprite", "m_tempStats");
    g_off.pos = FieldOffset("CGameObject", "m_pos");
    g_off.generalState = FieldOffset("CDerivedStats", "m_generalState");  // 0 is a valid offset
    g_off.failureMage = FieldOffset("CDerivedStats", "m_nSpellfailuremage");
    g_off.failurePriest = FieldOffset("CDerivedStats", "m_nSpellfailurepriest");
    g_off.deadMagic = FieldOffset("CDerivedStats", "m_nDeadMagic");
    g_off.getShare = Abs(engineTypes.Symbol(kGetShare));
    g_off.effects = g_off.objectType && g_off.id && g_off.effOpcode && g_off.effFlags && g_off.effNumDice &&
                    g_off.effDiceSize && g_off.effSourceType && g_off.effSourceId && g_off.getShare;
    g_off.pass = g_off.derived && g_off.failureMage && g_off.failurePriest && g_off.deadMagic;
    g_spriteType = engineTypes.Get("CGameSprite");
}

// --- Effect dice (opcode 12 / 17) ---

constexpr int kOpDamage = 12, kOpHeal = 17;

struct EffectSite {
    int opcode;
    std::uint32_t effectLoc, spriteLoc;
};
EffectSite g_sites[2] = {{kOpDamage, 0, 0}, {kOpHeal, 0, 0}};

// The roll in progress: the first die of a loop rolls the whole plan, the following dice of the same loop add 1.
struct LoopState {
    Word effect = 0;
    int remaining = 0;   // dice of this loop still to come
    bool pass = true;    // plain roll: the engine's own dice
} g_loop;
int g_effectSites = 0;
unsigned long long g_rolled = 0;  // loops whose total IEX gave
Word g_firingEffect = 0;          // the effect whose effectDice listeners are running (IEX_EffectDice_Effect)

void RegEffectDie(RegContext& ctx, const RegHookSite& site)
{
    const auto* es = static_cast<const EffectSite*>(site.user);
    std::uint64_t* pe = LocatePointer(ctx, es->effectLoc);
    std::uint64_t* ps = LocatePointer(ctx, es->spriteLoc);
    const Word effect = pe ? static_cast<Word>(*pe) : 0;
    const Word sprite = ps ? static_cast<Word>(*ps) : 0;
    if (!effect || !g_off.effects) {
        ctx.rax = CallOriginal(ctx, site);
        return;
    }
    if (g_loop.effect == effect && g_loop.remaining > 0) {
        --g_loop.remaining;
        ctx.rax = g_loop.pass ? CallOriginal(ctx, site) : 0;
        return;
    }
    // First die of a loop.
    const int count = static_cast<int>(Read<std::uint32_t>(effect + g_off.effNumDice));
    const int sides = static_cast<int>(Read<std::uint32_t>(effect + g_off.effDiceSize));
    g_loop.effect = effect;
    g_loop.remaining = count > 0 ? count - 1 : 0;
    g_loop.pass = true;
    const bool listening = hp::Active(hp::kEffectDice);
    LookStats();
    if (!listening && !g_spellDiceStats) {
        ctx.rax = CallOriginal(ctx, site);
        return;
    }
    const Word caster = SpellCasterOf(effect);
    const dd::Plan plan = caster ? dd::Make(MetaStatValue(caster, MetaStat::SpellAdvantage),
                                            MetaStatValue(caster, MetaStat::SpellDisadvantage),
                                            MetaStatValue(caster, MetaStat::SpellRerollBelow))
                                 : dd::Plan{};
    if (!listening && dd::Plain(plan)) {
        ctx.rax = CallOriginal(ctx, site);
        return;
    }
    int total = dd::Total(plan, count, [&] { return static_cast<int>(static_cast<std::int32_t>(CallOriginal(ctx, site))); });
    if (listening) {
        const Word source = MetaSpriteById(Read<std::int32_t>(effect + g_off.effSourceId));
        std::int64_t v = 0;
        const Word outer = g_firingEffect;
        g_firingEffect = effect;
        const bool given = hp::FireValue(hp::kEffectDice, [&](lua_State* L) {
                if (source)
                    PushObject(L, source, g_spriteType);
                else
                    lua.pushnil(L);
                if (sprite)
                    PushObject(L, sprite, g_spriteType);
                else
                    lua.pushnil(L);
                lua.pushinteger(L, es->opcode);
                lua.pushinteger(L, count);
                lua.pushinteger(L, sides);
                lua.pushinteger(L, total);
                return 6;
            }, v);
        g_firingEffect = outer;
        if (given)
            total = static_cast<int>(v);
    }
    // The engine adds value + 1 per die: the first die carries the whole total, the next ones add 1 each.
    g_loop.pass = false;
    ++g_rolled;
    ctx.rax = static_cast<std::uint64_t>(static_cast<std::int64_t>(total - count));
}

bool g_weaponReady = false;

// --- Silent Spell: the silence test of the creature's own casts ---
//
// Around each engine call of Spell / SpellPoint / HaveSpell, a creature with IEX_IGNORE_SILENCE has the silenced bit
// lifted from both of its stat blocks (GetActiveStats picks one of them) and put back after the call, unless an
// effect pass rebuilt its stats meanwhile (MetaAfterEffectPass). Everything else (scripts, STATE_CHECK, CanSpeak,
// sounds) keeps seeing the creature silenced.
struct Lift {
    Word sprite = 0;
    bool derived = false, temp = false, passed = false;
} g_lift;
Word g_spellFn = 0, g_spellPointFn = 0, g_haveSpellFn = 0;
int g_silenceSites = 0;

bool IsSpriteObject(Word object)
{
    return object && g_off.objectType && Read<std::uint8_t>(object + g_off.objectType) == kTypeSprite;
}

Lift LiftSilence(Word sprite)
{
    Lift l;
    if (!IsSpriteObject(sprite) || !g_off.derived || !g_off.temp || !MetaStatsDefined() || !g_silenceStat ||
        MetaStatValue(sprite, MetaStat::IgnoreSilence) == 0)
        return l;
    l.sprite = sprite;
    for (const auto& [offset, flag] : {std::pair{g_off.derived, &l.derived}, std::pair{g_off.temp, &l.temp}}) {
        const Word state = sprite + offset + g_off.generalState;
        const std::uint32_t v = Read<std::uint32_t>(state);
        if (v & kStateSilenced) {
            Write<std::uint32_t>(state, v & ~kStateSilenced);
            *flag = true;
        }
    }
    return l;
}

template <Word* Original, typename... A>
Word CallLifted(Word sprite, A... args)
{
    Lift l = LiftSilence(sprite);
    if (!l.derived && !l.temp)
        return reinterpret_cast<Word (*)(Word, A...)>(*Original)(sprite, args...);
    const Lift outer = g_lift;
    g_lift = l;
    const Word r = reinterpret_cast<Word (*)(Word, A...)>(*Original)(sprite, args...);
    l.passed = g_lift.passed;
    g_lift = outer;
    if (!l.passed) {
        for (const auto& [offset, flag] : {std::pair{g_off.derived, l.derived}, std::pair{g_off.temp, l.temp}})
            if (flag) {
                const Word state = sprite + offset + g_off.generalState;
                Write<std::uint32_t>(state, Read<std::uint32_t>(state) | kStateSilenced);
            }
    }
    return r;
}

// CGameSprite::Spell(this, CGameAIBase* target) -> short
Word HookSpell(Word sprite, Word target) { return CallLifted<&g_spellFn>(sprite, target); }
// CGameSprite::SpellPoint(this) -> short
Word HookSpellPoint(Word sprite) { return CallLifted<&g_spellPointFn>(sprite); }
// CGameSprite::HaveSpell(this, const CString&) -> BOOL
Word HookHaveSpell(Word sprite, Word name) { return CallLifted<&g_haveSpellFn>(sprite, name); }

// --- Distant / Reach Spell: CGameSprite::CheckCastingRange(this, CSpell*, const CPoint&) -> BOOL ---
Word g_rangeFn = 0;
int g_rangeSites = 0;
unsigned long long g_rangeExtended = 0;  // range tests IEX answered "in range"

Word HookCastingRange(Word sprite, Word spell, Word point)
{
    using RangeFn = Word (*)(Word, Word, Word);
    const Word r = reinterpret_cast<RangeFn>(g_rangeFn)(sprite, spell, point);
    if ((r & 0xFFFFFFFFu) != 0 || !point || !g_off.pos || !IsSpriteObject(sprite) || !MetaStatsDefined() ||
        !g_rangeStats)
        return r;
    const dd::Point caster{Read<std::int32_t>(sprite + g_off.pos), Read<std::int32_t>(sprite + g_off.pos + 4)};
    const dd::Point target{Read<std::int32_t>(point), Read<std::int32_t>(point + 4)};
    const std::int32_t percent = MetaStatValue(sprite, MetaStat::SpellRangePercent);
    if (percent > 100) {
        const dd::Point nearer = dd::DistantTarget(caster, target, percent);
        std::int32_t pt[2] = {nearer.x, nearer.y};
        if ((reinterpret_cast<RangeFn>(g_rangeFn)(sprite, spell, reinterpret_cast<Word>(pt)) & 0xFFFFFFFFu) != 0) {
            ++g_rangeExtended;
            return 1;
        }
    }
    if (dd::WithinMinRange(caster, target, MetaStatValue(sprite, MetaStat::SpellMinRange))) {
        ++g_rangeExtended;
        return 1;
    }
    return r;
}

// Every engine call of `fn` (engine description call sites) to `replacement`; `original` = the function they called
// (directly or through an earlier IEX thunk).
int HookCallsOf(const char* fn, Word& original, const void* replacement)
{
    int n = 0;
    for (std::uint32_t s : engineTypes.CallSitesOf(fn)) {
        const Word site = EngineImageBase() + s;
        const Word target = CallTarget(site);
        if (!target || (original && target != original))
            continue;
        if (HookCallSite(site, target, replacement)) {
            original = target;
            ++n;
        }
    }
    return n;
}

int LuaExtendedStatId(lua_State* L)
{
    const char* name = lua.tolstring(L, 1, nullptr);
    lua.pushinteger(L, name ? ExtendedStatId(name) : 0);
    return 1;
}

} // namespace

std::int32_t MetaStatValue(Word sprite, MetaStat stat)
{
    LookStats();
    const int id = g_statIds[static_cast<int>(stat)];
    std::int32_t v = 0;
    return id > 0 && sprite && SpriteExtendedStat(sprite, id, v) ? v : 0;
}

bool MetaStatsDefined()
{
    LookStats();
    return g_anyStat;
}

bool WeaponDiceStatsDefined()
{
    LookStats();
    return g_weaponStats;
}

Word MetaSpriteById(std::int32_t id)
{
    if (id == -1 || !g_off.getShare)
        return 0;
    Word object = 0;
    using GetShareFn = std::uint8_t (*)(int, Word*, bool);
    if (reinterpret_cast<GetShareFn>(g_off.getShare)(id, &object, false) != 0 || !object)
        return 0;
    return Read<std::uint8_t>(object + g_off.objectType) == kTypeSprite ? object : 0;
}

Word SpellCasterOf(Word effect)
{
    if (!effect || !g_off.effects || Read<std::uint32_t>(effect + g_off.effSourceType) != kSourceTypeSpell)
        return 0;
    return MetaSpriteById(Read<std::int32_t>(effect + g_off.effSourceId));
}

void MetaBeforeDamageApply(Word effect)
{
    if (!effect || !g_off.effects || !MetaStatsDefined() || g_statIds[static_cast<int>(MetaStat::DamageTypeSubst)] <= 0)
        return;
    const Word caster = SpellCasterOf(effect);
    if (!caster)
        return;
    const std::int32_t subst = MetaStatValue(caster, MetaStat::DamageTypeSubst);
    if (subst == 0)
        return;
    const std::uint32_t flags = Read<std::uint32_t>(effect + g_off.effFlags);
    const std::uint32_t changed = dd::SubstituteType(flags, subst);
    if (changed != flags)
        Write<std::uint32_t>(effect + g_off.effFlags, changed);
}

MetaAddEffectState MetaBeforeAddEffect(Word sprite, Word effect)
{
    MetaAddEffectState s;
    if (!sprite || !effect || !g_off.effects || !g_off.mrRoll || !MetaStatsDefined() ||
        g_statIds[static_cast<int>(MetaStat::SpellPenetration)] <= 0)
        return s;
    const Word caster = SpellCasterOf(effect);
    const std::int32_t pen = caster ? MetaStatValue(caster, MetaStat::SpellPenetration) : 0;
    if (pen <= 0)
        return s;
    s.roll = sprite + g_off.mrRoll;
    s.saved = Read<std::uint8_t>(s.roll);
    Write<std::uint8_t>(s.roll, dd::PenetratedRoll(s.saved, pen));
    return s;
}

void MetaAfterAddEffect(const MetaAddEffectState& s)
{
    if (!s.roll)
        return;
    // Keep the "used" bit the engine may have set, put the round's roll back.
    const std::uint8_t now = Read<std::uint8_t>(s.roll);
    Write<std::uint8_t>(s.roll, static_cast<std::uint8_t>((now & 0x80) | (s.saved & 0x7f)));
}

void MetaAfterEffectPass(Word sprite)
{
    if (sprite && sprite == g_lift.sprite)
        g_lift.passed = true;  // the stats were rebuilt during the lifted call: nothing to put back
    if (!sprite || !g_off.pass || !MetaStatsDefined() || !g_passStats)
        return;
    const Word stats = sprite + g_off.derived;
    const std::int32_t ignored = MetaStatValue(sprite, MetaStat::IgnoreSpellFailure);
    if (ignored > 0) {
        const bool dead = Read<std::uint32_t>(stats + g_off.deadMagic) != 0;
        for (std::uint32_t field : {g_off.failureMage, g_off.failurePriest}) {
            const std::int16_t f = Read<std::int16_t>(stats + field);
            Write<std::int16_t>(stats + field, static_cast<std::int16_t>(dd::SpellFailure(f, ignored, dead)));
        }
    }
}

void InstallMetamagicHooks()
{
    LoadOffsets();
    g_effectSites = 0;
    struct SiteNames {
        const char* site;
        const char* effectLoc;
        const char* spriteLoc;
    };
    const SiteNames names[2] = {{"IEX_Site_EffectDieDamage", "IEX_DiceLoc_DamageEffect", "IEX_DiceLoc_DamageSprite"},
                                {"IEX_Site_EffectDieHeal", "IEX_DiceLoc_HealEffect", "IEX_DiceLoc_HealSprite"}};
    if (g_off.effects) {
        for (int i = 0; i < 2; ++i) {
            const Word site = Abs(engineTypes.Symbol(names[i].site));
            g_sites[i].effectLoc = engineTypes.Symbol(names[i].effectLoc);
            g_sites[i].spriteLoc = engineTypes.Symbol(names[i].spriteLoc);
            if (!site || !g_sites[i].effectLoc || !g_sites[i].spriteLoc)
                continue;
            if (HookCallSiteRegs(site, &RegEffectDie, &g_sites[i]))
                ++g_effectSites;
        }
    }
    hp::MarkInstalled(hp::kEffectDice, g_effectSites > 0, g_effectSites,
                      g_effectSites > 0 ? nullptr : "opcode 12 / 17 dice sites not in this build's engine description");
    // Silent Spell: all calls of the three cast checks, or none of them.
    g_silenceSites = 0;
    if (g_off.objectType && g_off.derived && g_off.temp) {
        const int spell = HookCallsOf("_ZN11CGameSprite5SpellEP11CGameAIBase", g_spellFn,
                                      reinterpret_cast<const void*>(&HookSpell));
        const int point = HookCallsOf("_ZN11CGameSprite10SpellPointEv", g_spellPointFn,
                                      reinterpret_cast<const void*>(&HookSpellPoint));
        const int have = HookCallsOf("_ZN11CGameSprite9HaveSpellERK7CString", g_haveSpellFn,
                                     reinterpret_cast<const void*>(&HookHaveSpell));
        g_silenceSites = spell > 0 && point > 0 ? spell + point + have : 0;
    }
    g_rangeSites = g_off.objectType && g_off.pos
                       ? HookCallsOf("_ZN11CGameSprite17CheckCastingRangeEP6CSpellRK6CPoint", g_rangeFn,
                                     reinterpret_cast<const void*>(&HookCastingRange))
                       : 0;
    Log("Metamagic: silence sites %d, casting range sites %d", g_silenceSites, g_rangeSites);
    Log("Damage dice: effect dice sites %d/2, effects data %s, stat pass data %s", g_effectSites,
        g_off.effects ? "ok" : "missing", g_off.pass ? "ok" : "missing");
}

// IEX_EffectDice_Effect() -> the CGameEffect whose dice the running effectDice listeners see, nil outside them
// (the point's arguments carry no effect; Skills and Abilities' Empower Spell bridge reads it, lua/IEX_SAFeats.lua).
int LuaEffectDiceEffect(lua_State* L)
{
    if (g_firingEffect)
        PushObject(L, g_firingEffect, engineTypes.Get("CGameEffect"));
    else
        lua.pushnil(L);
    return 1;
}

void OpenLuaMetamagic(lua_State* L, bool weaponReady)
{
    lua.pushcclosure(L, LuaEffectDiceEffect, 0);
    lua.setglobal(L, "IEX_EffectDice_Effect");
    g_weaponReady = weaponReady;
    // IEX_Features.damageDice = { weapon = bool, effects = bool }, IEX_Features.metamagic = { penetration,
    // substitution, silence, spellFailure }: the hooks are in place on this build (the stats still need their
    // STATS.IDS / X-STATS.2DA rows, which the IEX installer adds).
    lua.getglobal(L, "IEX_Features");
    if (lua.type(L, -1) != LUA_TTABLE) {
        lua.settop(L, -2);
        lua.createtable(L, 0, 4);
        lua.pushvalue(L, -1);
        lua.setglobal(L, "IEX_Features");
    }
    lua.createtable(L, 0, 2);
    lua.pushboolean(L, weaponReady ? 1 : 0);
    lua.setfield(L, -2, "weapon");
    lua.pushboolean(L, g_effectSites > 0 ? 1 : 0);
    lua.setfield(L, -2, "effects");
    lua.setfield(L, -2, "damageDice");
    lua.createtable(L, 0, 6);
    lua.pushboolean(L, g_off.effects && g_off.mrRoll ? 1 : 0);
    lua.setfield(L, -2, "penetration");
    lua.pushboolean(L, g_off.effects ? 1 : 0);
    lua.setfield(L, -2, "substitution");
    lua.pushboolean(L, g_silenceSites > 0 ? 1 : 0);
    lua.setfield(L, -2, "silence");
    lua.pushboolean(L, g_rangeSites > 0 ? 1 : 0);
    lua.setfield(L, -2, "range");
    lua.pushboolean(L, g_off.pass ? 1 : 0);
    lua.setfield(L, -2, "spellFailure");
    lua.setfield(L, -2, "metamagic");
    lua.settop(L, -2);
    // IEX_ExtendedStatId(name) -> STATS.IDS id of an extended stat (0 when not defined)
    lua.pushcclosure(L, LuaExtendedStatId, 0);
    lua.setglobal(L, "IEX_ExtendedStatId");
    Log("Damage dice: weapon %s, effects %s", weaponReady ? "on" : "off", g_effectSites > 0 ? "on" : "off");
}

} // namespace iex
