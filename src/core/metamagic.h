#pragma once

// Damage dice and metamagic hooks (requested by Endarire). IEX gives the hooks and stats, the spells / feats are the
// mods' (docs/DAMAGE_DICE.md, docs/METAMAGIC_HOOKS.md). Rules: damage_dice_rules.h.
//
// Extended stats (opcode 401, STATS.IDS / X-STATS.2DA rows added by the IEX installer), all 0 by default (no rule
// changes without them):
//   IEX_WEAPON_DICE_ADVANTAGE / _DISADVANTAGE   attacker: extra full rolls of its weapon (and launcher) dice
//   IEX_DICE_REROLL_BELOW                       attacker: weapon dice <= N are rolled again once
//   IEX_SPELL_DICE_ADVANTAGE / _DISADVANTAGE    caster: extra full rolls of the dice of its opcode 12 / 17 spell effects
//   IEX_SPELL_DICE_REROLL_BELOW                 caster: those dice <= N are rolled again once
//   IEX_SPELL_PENETRATION                       caster: the targets' magic resistance is N points lower for its spells
//   IEX_DAMAGE_TYPE_SUBST                       caster: opcode 12 fire / cold / electricity / acid of its spells becomes
//                                               1 fire, 2 cold, 3 electricity, 4 acid
//   IEX_IGNORE_SILENCE                          creature: not 0 = its own spell casts skip the silence test
//                                               (Silent Spell); scripts still see it silenced
//   IEX_IGNORE_SPELL_FAILURE                    creature: its spell failure (wizard / priest) is N points lower
//                                               (100 = none); dead magic still fails (Still Spell)
//   IEX_SPELL_RANGE_PERCENT                     caster: its spells' casting range is N % (> 100 only; Distant Spell)
//   IEX_SPELL_MIN_RANGE                         caster: its spells reach at least N range units (Reach Spell)
//
// Engine sites:
//   - weapon dice: the CUtil::UtilRandInt calls of the weapon and launcher dice loops of CGameSprite::Damage
//     (native_stick.cpp: IEX_Site_WeaponDie / IEX_Site_LauncherDie, per-die form of the rules);
//   - effect dice: the UtilRandInt call of the dice loop of CGameEffectDamage::ApplyEffect (op12) and
//     CGameEffectHeal::ApplyEffect (op17), register-context hooks (the effect and the creature are read from the
//     caller's registers); Lua value point effectDice;
//   - elemental substitution: the CGameEffectDamage::ApplyEffect vtable slot (damage_listener.cpp);
//   - penetration: the CGameSprite AddEffect vtable hook (opcodes.cpp), around CheckAdd's magic resistance test;
//   - silence: the calls of CGameSprite::Spell / SpellPoint / HaveSpell (silence test of the cast), the silenced
//     bit is lifted for that call only;
//   - spell failure: after each effect pass (opcodes.cpp, ProcessEffectList hook);
//   - casting range: the calls of CGameSprite::CheckCastingRange (Spell, SpellPoint, ForceSpell, ForceSpellPoint).
#include <cstdint>

struct lua_State;

namespace iex {

enum class MetaStat {
    WeaponAdvantage, WeaponDisadvantage, WeaponRerollBelow, SpellAdvantage, SpellDisadvantage, SpellRerollBelow,
    SpellPenetration, DamageTypeSubst, IgnoreSilence, IgnoreSpellFailure, SpellRangePercent, SpellMinRange, Count
};

// Value of the extended stat on the sprite; 0 when the stat is not defined.
std::int32_t MetaStatValue(std::uintptr_t sprite, MetaStat stat);
// True when at least one of these stats is defined.
bool MetaStatsDefined();
// True when the weapon dice stats are defined (fast path of the weapon die hooks).
bool WeaponDiceStatsDefined();

// The caster of an effect when the effect comes from a spell (m_sourceType 1), else 0.
std::uintptr_t SpellCasterOf(std::uintptr_t effect);
// Sprite of an object id, 0 if none.
std::uintptr_t MetaSpriteById(std::int32_t id);

// Damage effect (op12) about to be applied: elemental substitution. Called by damage_listener.cpp's slot hook.
void MetaBeforeDamageApply(std::uintptr_t effect);

// Around CGameSprite::AddEffect (opcodes.cpp): spell penetration on the round's magic resistance roll.
struct MetaAddEffectState {
    std::uintptr_t roll = 0;   // address of the sprite's magic resistance roll (0: nothing changed)
    std::uint8_t saved = 0;
};
MetaAddEffectState MetaBeforeAddEffect(std::uintptr_t sprite, std::uintptr_t effect);
void MetaAfterAddEffect(const MetaAddEffectState& state);

// After an effect pass re-evaluated the sprite's stats (opcodes.cpp): spell failure stat (and the end of a silence
// lift, see metamagic.cpp).
void MetaAfterEffectPass(std::uintptr_t sprite);

// Engine hooks (effect dice, silence, casting range sites). Call once the engine description is loaded.
void InstallMetamagicHooks();
// IEX_Features.damageDice / metamagic, IEX_Spell_CastOnSecondTarget's C side (none: Lua only).
void OpenLuaMetamagic(lua_State* L, bool weaponReady);

} // namespace iex
