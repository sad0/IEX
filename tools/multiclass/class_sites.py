"""Class tests of the Linux game binary that IEX answers for a part of an IEX class (docs/MULTICLASS_SITES.md).

Usage: python3 class_sites.py <BaldursGateII ELF> <linux64 .symbols.json>   (needs capstone)
Prints `const IEX.mc.site.<kind>.<i> <rva>` records for engine/linux64-bg2ee-2.7.3.iexd.

The engine reads a creature's class with CAIObjectType::GetClass() (a real call on Linux) and compares the result
with a CLASS.IDS value: GetClass() == CLASS_MONK. Each listed call is redirected to a hook of its kind:
  as<P>[_<Q>...]  the first of P, Q... that is a part of the creature's IEX class, else the class itself
  lead            the leading part of the IEX class (the one GetAnimationType uses)
so the comparison that follows sees the base class. Every entry names the function, the n-th GetClass call in it
(address order) and the CLASS.IDS values the code compares the result with right after; the script refuses an entry
whose call is not followed by one of those comparisons.
Other call sites (a level function called from one place) use `const IEX.mc.call.<kind>.<i> <rva>` records: SPEC_CALLS.
"""
import json
import struct
import sys

from capstone import CS_ARCH_X86, CS_MODE_64, Cs
from capstone.x86 import X86_OP_IMM

GET_CLASS = '_ZNK13CAIObjectType8GetClassEv'

# (function, GetClass call index, values compared, hook kind)
SPEC = [
    # bard song (the battle song action in ExecuteAction; the button)
    ('_ZN11CGameSprite10BattleSongEv', 0, (5), 'as5'),
    ('_ZN11CGameSprite13ExecuteActionEv', 2, (5), 'as5'),
    ('_ZN15CInfButtonArray16OnLButtonPressedEi', None, (5), 'as5'),
    # Blade lore
    ('_ZNK11CRuleTables11GetBaseLoreERK13CAIObjectTypeR13CDerivedStats', 1, (5), 'as5'),
    # monk: fist item and abilities,
    # armed fists in Hit / Damage, punching sleepers
    ('_ZN11CGameSprite16SetMonkAbilitiesEv', 0, (20), 'as20'),
    ('_ZN11CGameSprite17AddClassAbilitiesEhsi', None, (20), 'as20'),
    ('_ZN11CGameSprite20RemoveClassAbilitiesEhs', None, (20), 'as20'),
    ('_ZN20CGameSpriteEquipment9UnmarshalEP22CCreatureFileEquipmentP17CCreatureFileItemjP11CGameSpritei', 0, (20),
     'as20'),
    ('_ZN20CGameSpriteEquipment9UnmarshalEP22CCreatureFileEquipmentP17CCreatureFileItemjP11CGameSpritei', 1, (20),
     'as20'),
    ('_ZN11CGameSprite3HitEPS_P5CItemiRii', 0, (20), 'as20'),
    ('_ZN11CGameSprite3HitEPS_P5CItemiRii', 1, (20), 'as20'),
    ('_ZN11CGameSprite6DamageEP5CItemS1_iiRK13CAIObjectTypessPS_i', 0, (20), 'as20'),
    ('_ZN11CGameSprite6DamageEP5CItemS1_iiRK13CAIObjectTypessPS_i', 2, (20), 'as20'),
    ('_ZN11CGameSprite16AttackReevaluateEi', 0, (20), 'as20'),
    # ranger hated race +4 to hit and damage: RANGER or CLERIC_RANGER
    # end of creation: memorize or remove all priest / wizard spells by class mask
    ('_ZN17CScreenCreateChar23CompleteCharacterWrapupEP11CGameSprite', 0, (21), 'wrapPriest'),
    ('_ZN17CScreenCreateChar23CompleteCharacterWrapupEP11CGameSprite', 1, (21), 'wrapMage'),
    # Cast Spell button: quick spell list of both books for CLERIC_MAGE
    ('_ZN15CInfButtonArray16OnLButtonPressedEi', None, (14), 'twoBooks'),
    ('_ZN15CInfButtonArray16OnRButtonPressedEi', None, (14), 'twoBooks'),
    # cleric/ranger spell option: CLERIC_RANGER for an IEX class with both parts
    ('_ZN11CGameSprite18AddNewSpellsPriestEv', None, (18), 'as18'),
    ('_ZN11CGameSprite3HitEPS_P5CItemiRii', 2, (12), 'as12'),
    ('_ZN11CGameSprite3HitEPS_P5CItemiRii', 3, (18), 'as12'),
    ('_ZN11CGameSprite6DamageEP5CItemS1_iiRK13CAIObjectTypessPS_i', 1, (12), 'as12'),
    ('_ZN11CGameSprite6DamageEP5CItemS1_iiRK13CAIObjectTypessPS_i', 3, (18), 'as12'),
    # paladin / ranger fall: the class test and the fallen notice
    ('_ZN11CGameSprite15CheckReputationEi', 0, (6, 12), 'as6_12'),
    ('_ZN11CGameSprite15CheckReputationEi', 1, (), 'as6_12'),
    ('_ZN11CGameSprite15CheckReputationEi', 2, (6), 'as6_12'),
    ('_ZN11CGameSprite15CheckReputationEi', 3, (), 'as6_12'),
    # Not here: the record screen paladin lines test a class read once at the top of
    # UpdateLuaStats and used for everything else in it.
    # FallenPaladin / FallenRanger triggers: the target's class against C_PALADIN /
    # C_RANGER (a register compare)
    ('_ZN11CGameAIBase21EvaluateStatusTriggerERK10CAITrigger', 12, (), 'as6'),
    ('_ZN11CGameAIBase21EvaluateStatusTriggerERK10CAITrigger', 13, (), 'as12'),
    # stores: steal: classes 16+ never, then the thief / bard mask
    ('_ZN12CScreenStore15IsThiefSelectedEv', 0, (15), 'as4_5'),
    ('_ZN12CScreenStore26IsStealItemButtonClickableEv', 0, (15), 'as4_5'),
    # sorcerer / shaman spontaneous casting: each test is about one book (19 wizard, 21 priest)
    ('_ZN11CGameSprite14CheckSpellLossEv', 0, (19), 'as19'),
    ('_ZN11CGameSprite14CheckSpellLossEv', 1, (21), 'as21'),
    ('_ZN11CGameSprite14CheckSpellLossEv', 2, (19), 'as19'),
    ('_ZN11CGameSprite14CheckSpellLossEv', 3, (21), 'as21'),
    ('_ZN11CGameSprite21MemorizeAllSpellsMageEv', 0, (19), 'as19'),
    ('_ZN11CGameSprite23MemorizeAllSpellsPriestEv', 0, (21), 'as21'),
    ('_ZN11CGameSprite11RemoveSpellERK7CString', 1, (19), 'as19'),
    ('_ZN11CGameSprite11RemoveSpellERK7CString', 2, (21), 'as21'),
    ('_ZN11CGameSprite5SpellEP11CGameAIBase', 1, (21), 'as21'),
    ('_ZN11CGameSprite5SpellEP11CGameAIBase', 2, (19), 'as19'),
    ('_ZN11CGameSprite10SpellPointEv', 1, (21), 'as21'),
    ('_ZN11CGameSprite10SpellPointEv', 2, (19), 'as19'),
    ('_ZN11CGameSprite4RestEii', 0, (19, 21), 'as19_21'),
    ('_ZN11CGameSprite16SetMemorizedFlagEP6CSpelli', 1, (19), 'as19'),
    ('_ZN11CGameSprite16SetMemorizedFlagEP6CSpelli', 2, (19), 'as19'),
    ('_ZN11CGameSprite16SetMemorizedFlagEP6CSpelli', 3, (21), 'as21'),
    ('_ZN11CGameSprite16SetMemorizedFlagEP6CSpelli', 4, (21), 'as21'),
    ('_ZN11CGameSprite16RemoveSpellsMageEht', 0, (19), 'as19'),
    ('_ZN11CGameSprite18RemoveSpellsPriestEht', 0, (21), 'as21'),
    ('_ZN26CGameEffectRememorizeSpell11ApplyEffectEP11CGameSprite', 0, (19), 'as19'),
    ('_ZN26CGameEffectRememorizeSpell11ApplyEffectEP11CGameSprite', 1, (21), 'as21'),
    ('_ZN28CGameEffectRemoveRandomSpell11ApplyEffectEP11CGameSprite', 0, (19), 'as19'),
    # character creation paper doll (CharacterAnimationClass switch: sub 1, cmp 0x13,
    # jump table): the leading part, as GetAnimationType
    ('_ZN17CScreenCreateChar22CompleteCharacterClassEP11CGameSprite', 0, (), 'lead'),
    # creation steps after the proficiencies (multiclass_sites.cpp)
    ('_ZN17CScreenCreateChar17OnDoneButtonClickEv', 0, (19, 21), 'cgLearnt'),
    ('_ZN17CScreenCreateChar17OnDoneButtonClickEv', 1, (18), 'cgPriestMem'),
    ('_ZN17CScreenCreateChar17OnDoneButtonClickEv', 5, (21), 'cgMageMem'),
    ('_ZN17CScreenCreateChar17OnDoneButtonClickEv', 6, (12), 'cgProfs'),
    ('_ZN17CScreenCreateChar17OnDoneButtonClickEv', 8, (12), 'as12'),
    ('_ZN17CScreenCreateChar17OnDoneButtonClickEv', 9, (21), 'book'),
    # the creation spell screens: which book and how many spells (C3:723)
    ('_ZN17CScreenCreateChar20ResetChooseMagePanelEP11CGameSprite', 0, (5), 'book'),
    ('_ZN17CScreenCreateChar20ResetChooseMagePanelEP11CGameSprite', 1, (19), 'book'),
    ('_ZN17CScreenCreateChar20ResetChooseMagePanelEP11CGameSprite', 2, (21), 'book'),
    ('_ZN17CScreenCreateChar22AddChosenSpellsToKnownEP11CGameSprite', 0, (), 'book'),
    # ranger's two free stars in two-weapon style on the proficiency screen
    ('_ZN17CScreenCreateChar33OnProficiencyPlusMinusButtonClickEib', None, (12, 18), 'as12'),
    # ability rolls (RollAbility inlined 6 times in ResetAbilities): the mage kit's
    # minimum for a kitted wizard, each GetClass compared with CAIObjectType::C_MAGE, C_CLERIC_MAGE... (globals)
] + [('_ZN17CScreenCreateChar14ResetAbilitiesEP11CGameSpritei', 7 * g + k, (), 'as1')
     for g in range(6) for k in range(1, 7)] + [
    # exceptional strength: class bit mask 0x717c4 = fighter, paladin, ranger and the
    # multiclasses with a fighter part
    ('_ZN17CScreenCreateChar14ResetAbilitiesEP11CGameSpritei', 42, (), 'as2_6_12'),
    # level-up: sorcerer / shaman previous level (621, compared with the globals
    # C_SORCERER / C_SHAMAN; multiclass_sites.cpp then writes the part's level), the thief skill point switch
    # (822-906), the spell lines of the summary (760, 788)
    ('_ZN17CScreenCreateChar17ResetLevelUpPanelEP11CGameSprite', 0, (), 'as19_21'),
    ('_ZN17CScreenCreateChar17ResetLevelUpPanelEP11CGameSprite', 9, (), 'as19_21'),
    ('_ZN17CScreenCreateChar17ResetLevelUpPanelEP11CGameSprite', 7, (18), 'luSkills'),
    ('_ZN17CScreenCreateChar17ResetLevelUpPanelEP11CGameSprite', 12, (21), 'as21'),
    ('_ZN17CScreenCreateChar17ResetLevelUpPanelEP11CGameSprite', 13, (19), 'as19'),
    # thieving button cursor (global C_BARD): bard pick pockets only without a thief part
    ('_ZN15CInfButtonArray16OnLButtonPressedEi', 0, (), 'bardNoThief'),
    # new known spells at level-up (870; globals C_SORCERER / C_SHAMAN)
    ('_ZN17CScreenCreateChar19ShowNextSpellScreenEP11CGameSprite', 0, (), 'as19_21'),
    ('_ZN17CScreenCreateChar19ShowNextSpellScreenEP11CGameSprite', 2, (), 'as19_21'),
]

# Other call sites with a site-specific hook: (function, target symbol, call index, kind).
SPEC_CALLS = [
    # SetMonkAbilities reads GetAverageLevel(class) twice (fist item, missile AC): the monk part's level.
    ('_ZN11CGameSprite16SetMonkAbilitiesEv', '_ZN13CDerivedStats15GetAverageLevelEh', 0, 'monkLevel'),
    ('_ZN11CGameSprite16SetMonkAbilitiesEv', '_ZN13CDerivedStats15GetAverageLevelEh', 1, 'monkLevel'),
    # ResetProficienciesPanel gives a ranger its two free two-weapon stars when the active class is RANGER or
    # CLERIC_RANGER: active = inactive = RANGER for an IEX class with a ranger part.
    ('_ZN17CScreenCreateChar23ResetProficienciesPanelEP11CGameSprite',
     '_ZNK13CAIObjectType24GetActiveInactiveClassesERhS0_', 0, 'rangerActive'),
    # Memorize refuses levels above 0 to a shaman or sorcerer in both books: only the part
    # casting from that book counts for an IEX class.
    ('_ZN11CGameSprite19MemorizeSpellPriestEiiRi', '_ZNK13CAIObjectType16IsUsableSubClassEhi', 0, 'usablePriest'),
    ('_ZN11CGameSprite19MemorizeSpellPriestEiiRi', '_ZNK13CAIObjectType16IsUsableSubClassEhi', 1, 'usablePriest'),
    ('_ZN11CGameSprite17MemorizeSpellMageEiiRi', '_ZNK13CAIObjectType16IsUsableSubClassEhi', 0, 'usableMage'),
    ('_ZN11CGameSprite17MemorizeSpellMageEiiRi', '_ZNK13CAIObjectType16IsUsableSubClassEhi', 1, 'usableMage'),
]


def load(elf):
    data = open(elf, 'rb').read()
    phoff, = struct.unpack_from('<Q', data, 0x20)
    phentsize, phnum = struct.unpack_from('<HH', data, 0x36)
    segs = []
    for i in range(phnum):
        t, _, off, va, _, fs, _, _ = struct.unpack_from('<IIQQQQQQ', data, phoff + i * phentsize)
        if t == 1:
            segs.append((va, off, fs))

    def read(va, n):
        for s, o, fs in segs:
            if s <= va < s + fs:
                return data[o + va - s:o + va - s + n]
        raise SystemExit('address %x not mapped' % va)
    return read


def main():
    read = load(sys.argv[1])
    funcs = json.load(open(sys.argv[2]))['functions']
    by_name = {f['name']: f for f in funcs}
    md = Cs(CS_ARCH_X86, CS_MODE_64)
    md.detail = True

    def calls(fn, target):
        f = by_name[fn]
        start, size = int(f['addr'], 16), f['size']
        dest = int(by_name[target]['addr'], 16)
        ins = list(md.disasm(read(start, size), start))
        out = []
        for i, x in enumerate(ins):
            if x.mnemonic == 'call' and x.operands[0].type == X86_OP_IMM and x.operands[0].imm == dest:
                out.append((x.address, ins[i + 1:i + 9]))
        return out

    def compared(after, values):
        for y in after:
            if y.mnemonic == 'call':
                return False
            if y.mnemonic == 'cmp' and y.operands[-1].type == X86_OP_IMM and y.operands[-1].imm in values:
                return True
        return False

    counts = {}
    errors = 0
    for fn, index, values, kind in SPEC:
        found = calls(fn, GET_CLASS)
        if index is None:  # every call followed by one of `values`
            picked = [(a, after) for a, after in found if compared(after, values)]
            if not picked:
                print('# no GetClass call compared with %s in %s' % (values, fn), file=sys.stderr)
                errors += 1
        else:
            if index >= len(found):
                print('# %s has %d GetClass calls, not %d' % (fn, len(found), index + 1), file=sys.stderr)
                errors += 1
                continue
            picked = [found[index]]
            if values and not compared(picked[0][1], values):
                print('# GetClass call %d of %s is not compared with %s' % (index, fn, values), file=sys.stderr)
                errors += 1
                continue
        for address, _ in picked:
            n = counts.get(kind, 0)
            counts[kind] = n + 1
            print('const IEX.mc.site.%s.%d %#x' % (kind, n, address))
    for fn, target, index, kind in SPEC_CALLS:
        found = calls(fn, target)
        if index >= len(found):
            print('# %s has %d calls to %s' % (fn, len(found), target), file=sys.stderr)
            errors += 1
            continue
        n = counts.get(kind, 0)
        counts[kind] = n + 1
        print('const IEX.mc.call.%s.%d %#x' % (kind, n, found[index][0]))
    for kind, n in sorted(counts.items()):
        print('# %s: %d sites' % (kind, n), file=sys.stderr)
    if errors:
        raise SystemExit(1)


if __name__ == '__main__':
    main()
