"""Windows class-test sites: the Windows counterpart of class_sites.py (docs/MULTICLASS.md "Engine side").

Usage: python3 tools/multiclass/win_class_sites.py <Baldur.exe 2.7.3> > win_sites.txt   (needs capstone)

Every SPEC / SPEC_CALLS entry of class_sites.py names a Linux function. Its Windows start comes from the decomp
comments ("@0x<linux> (win 0x<windows>)", $EE_DECOMP/src and include) or a `symbol` line of
engine/win64-bg2ee-2.7.3.iexd; its extent from the exception table (.pdata, chained parts included). MSVC orders and
folds code differently, so the n-th GetClass call is not matched by position: for each function and set of compared
values, the Linux entries and the Windows GetClass calls compared with those values are paired in address order, and
the counts must agree. GetClass is CAIObjectType::GetClass (`movzx eax, byte [rcx+0xb]; ret`), a real call on
Windows too at most sites; a site where MSVC inlined it is reported on stderr (no record).
"""
import json
import os
import re
import struct
import subprocess
import sys

from capstone import CS_ARCH_X86, CS_MODE_64, Cs
from capstone.x86 import X86_OP_IMM

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, '..', '..')
DECOMP = os.environ.get('EE_DECOMP', '')
sys.path.insert(0, HERE)
import class_sites  # noqa: E402

WIN_SYMBOLS = {  # Windows addresses found by hand (Baldur.exe 2.7.3, sha256 b51093a4...)
    '_ZNK13CAIObjectType8GetClassEv': 0x11dc40,
    '_ZNK13CAIObjectType16IsUsableSubClassEhi': 0x11e090,
}

# Windows GetClass call (index in address order inside the function, .pdata parts included) -> hook kind, paired by
# hand with the Linux entries of class_sites.SPEC from the compared values and the calls that follow each site
# (tools/multiclass/win_class_sites.py --compare prints both sides). MSVC merged some duplicated Linux blocks
# (CheckReputation, OnProficiencyPlusMinusButtonClick) and compiles some tests as jump tables or register compares.
WIN_PICKS = {
    '_ZN11CGameSprite13ExecuteActionEv': [(0, 'as5')],              # cmp al, sil (5): battle song modal state
    '_ZN15CInfButtonArray16OnLButtonPressedEi': [(7, 'as5'), (2, 'twoBooks'), (6, 'bardNoThief')],
    '_ZNK11CRuleTables11GetBaseLoreERK13CAIObjectTypeR13CDerivedStats': [(2, 'as5')],
    '_ZN11CGameSprite16SetMonkAbilitiesEv': [(0, 'as20')],
    '_ZN11CGameSprite17AddClassAbilitiesEhsi': [(1, 'as20')],
    '_ZN11CGameSprite20RemoveClassAbilitiesEhs': [(1, 'as20')],
    '_ZN20CGameSpriteEquipment9UnmarshalEP22CCreatureFileEquipmentP17CCreatureFileItemjP11CGameSpritei':
        [(0, 'as20'), (1, 'as20')],
    '_ZN11CGameSprite3HitEPS_P5CItemiRii': [(0, 'as20'), (1, 'as20'), (2, 'as12'), (3, 'as12')],
    '_ZN11CGameSprite6DamageEP5CItemS1_iiRK13CAIObjectTypessPS_i': [(0, 'as20'), (1, 'as20'), (3, 'as12'), (4, 'as12')],
    '_ZN17CScreenCreateChar23CompleteCharacterWrapupEP11CGameSprite': [(0, 'wrapPriest'), (1, 'wrapMage')],  # jump tables
    '_ZN15CInfButtonArray16OnRButtonPressedEi': [(0, 'twoBooks')],
    '_ZN11CGameSprite18AddNewSpellsPriestEv': [(0, 'as18'), (1, 'as18')],
    '_ZN11CGameSprite15CheckReputationEi': [(0, 'as6_12'), (1, 'as6_12'), (2, 'as6_12')],
    # FallenRanger (tests CRE flag 0x400, class global 12) / FallenPaladin (0x200, 6)
    '_ZN11CGameAIBase21EvaluateStatusTriggerERK10CAITrigger': [(14, 'as6'), (13, 'as12')],
    '_ZN12CScreenStore26IsStealItemButtonClickableEv': [(0, 'as4_5')],
    '_ZN11CGameSprite21MemorizeAllSpellsMageEv': [(0, 'as19')],
    '_ZN11CGameSprite11RemoveSpellERK7CString': [(1, 'as19'), (0, 'as21')],
    '_ZN11CGameSprite5SpellEP11CGameAIBase': [(1, 'as19'), (0, 'as21')],
    '_ZN11CGameSprite4RestEii': [(0, 'as19_21')],
    '_ZN11CGameSprite16SetMemorizedFlagEP6CSpelli': [(1, 'as19'), (4, 'as19'), (0, 'as21'), (3, 'as21')],
    '_ZN17CScreenCreateChar22CompleteCharacterClassEP11CGameSprite': [(1, 'lead')],
    '_ZN17CScreenCreateChar17OnDoneButtonClickEv': [(0, 'cgLearnt'), (2, 'cgPriestMem'), (1, 'cgMageMem'),
                                                    (4, 'cgProfs'), (8, 'as12'), (5, 'book')],
    '_ZN17CScreenCreateChar22AddChosenSpellsToKnownEP11CGameSprite': [(0, 'book')],
    '_ZN17CScreenCreateChar33OnProficiencyPlusMinusButtonClickEib': [(3, 'as12'), (4, 'as12'), (5, 'as12'),
                                                                     (6, 'as12')],
    # m_nPreviousLevel (+0x9d8, same offset as Linux): sorcerer and shaman tests; thief skill points: jump table
    '_ZN17CScreenCreateChar17ResetLevelUpPanelEP11CGameSprite': [(0, 'as19_21'), (1, 'as19_21'), (10, 'luSkills'),
                                                                 (8, 'as21'), (9, 'as19')],
    '_ZN17CScreenCreateChar19ShowNextSpellScreenEP11CGameSprite': [(0, 'as19_21'), (2, 'as19_21')],
    '_ZN12CScreenStore15IsThiefSelectedEv': [(0, 'as4_5')],
    '_ZN11CGameSprite14CheckSpellLossEv': [(0, 'as19'), (1, 'as21')],
    '_ZN11CGameSprite23MemorizeAllSpellsPriestEv': [(0, 'as21')],
    '_ZN11CGameSprite10SpellPointEv': [(1, 'as19'), (0, 'as21')],
    '_ZN26CGameEffectRememorizeSpell11ApplyEffectEP11CGameSprite': [(0, 'as19'), (1, 'as21')],
    '_ZN28CGameEffectRemoveRandomSpell11ApplyEffectEP11CGameSprite': [(0, 'as19')],
    '_ZN17CScreenCreateChar20ResetChooseMagePanelEP11CGameSprite': [(0, 'book'), (2, 'book'), (4, 'book')],
    '_ZN11CGameSprite16AttackReevaluateEi': [(0, 'as20')],
    # exceptional strength mask (add -2; cmp 0x10). The ability roll GCC inlines 6 times is a function of its own
    # on Windows: WIN_EXTRA.
    '_ZN17CScreenCreateChar14ResetAbilitiesEP11CGameSpritei': [(0, 'as2_6_12')],
    # inlined into its callers on Windows (ExecuteAction, OnLButtonPressed sites above)
    '_ZN11CGameSprite10BattleSongEv': [],
    # no caller in the game (Linux has no call to them either)
    '_ZN11CGameSprite16RemoveSpellsMageEht': [],
    '_ZN11CGameSprite18RemoveSpellsPriestEht': [],
}

# Windows functions with no Linux counterpart: (address, GetClass call index, kind).
WIN_EXTRA = [
    # CScreenCreateChar::ResetAbility (inlined 6 times into ResetAbilities on Linux): class string, then the 6 tests
    # against C_MAGE, C_CLERIC_MAGE, C_MAGE_THIEF, C_FIGHTER_MAGE, C_FIGHTER_MAGE_CLERIC, C_FIGHTER_MAGE_THIEF
    (0x2bf000, 1, 'as1'), (0x2bf000, 2, 'as1'), (0x2bf000, 3, 'as1'), (0x2bf000, 4, 'as1'), (0x2bf000, 5, 'as1'),
    (0x2bf000, 6, 'as1'),
]


class Pe:
    def __init__(self, path):
        self.data = data = open(path, 'rb').read()
        pe, = struct.unpack_from('<I', data, 0x3c)
        nsec, = struct.unpack_from('<H', data, pe + 6)
        opt, = struct.unpack_from('<H', data, pe + 20)
        self.secs = []
        for i in range(nsec):
            _, vs, va, rs, raw = struct.unpack_from('<8sIIII', data, pe + 24 + opt + i * 40)
            self.secs.append((va, max(vs, rs), raw, rs))
        exc_rva, exc_size = struct.unpack_from('<II', data, pe + 24 + 112 + 3 * 8)
        self.runtime = []
        blob = self.read(exc_rva, exc_size)
        for i in range(0, exc_size, 12):
            self.runtime.append(struct.unpack_from('<III', blob, i))
        self.by_begin = {b: (b, e, u) for b, e, u in self.runtime}

    def read(self, rva, n):
        for va, size, raw, rs in self.secs:
            if va <= rva < va + size:
                return self.data[raw + rva - va:raw + rva - va + n]
        raise SystemExit('rva %x not mapped' % rva)

    def primary(self, unwind):
        # chained unwind info: flags 4, the parent RUNTIME_FUNCTION follows the unwind codes
        hdr = self.read(unwind, 4)
        flags, count = hdr[0] >> 3, hdr[2]
        if not flags & 4:
            return None
        off = unwind + 4 + ((count + 1) & ~1) * 2
        b, e, u = struct.unpack('<III', self.read(off, 12))
        return b

    def ranges(self, start):
        if start not in self.by_begin:
            return []
        out = [self.by_begin[start][:2]]
        for b, e, u in self.runtime:
            p = self.primary(u)
            seen = 0
            while p is not None and p != start and seen < 8:
                q = self.by_begin.get(p)
                p = self.primary(q[2]) if q else None
                seen += 1
            if p == start and b != start:
                out.append((b, e))
        return sorted(out)


def linux_to_windows():
    linux = {f['name']: int(f['addr'], 16) for f in
             json.load(open(os.path.join(DECOMP, 'cloud/data/linux64-bg2ee-2.7.3.symbols.json')))['functions']}
    text = subprocess.run(['grep', '-rhoE', r'@0x[0-9a-f]+ \(win 0x[0-9a-f]+\)', os.path.join(DECOMP, 'src'),
                           os.path.join(DECOMP, 'include')], capture_output=True, text=True).stdout
    lin2win = {int(a, 16): int(b, 16) for a, b in re.findall(r'@0x([0-9a-f]+) \(win 0x([0-9a-f]+)\)', text)}
    desc = {}
    for line in open(os.path.join(ROOT, 'engine/win64-bg2ee-2.7.3.iexd')):
        p = line.split()
        if len(p) == 3 and p[0] == 'symbol':
            desc[p[1]] = int(p[2], 16)

    def win(name):
        return WIN_SYMBOLS.get(name) or desc.get(name) or lin2win.get(linux.get(name, -1))
    return win


def main():
    pe = Pe(sys.argv[1])
    win = linux_to_windows()
    md = Cs(CS_ARCH_X86, CS_MODE_64)
    md.detail = True

    def disasm(fn):
        start = win(fn)
        if not start:
            return None
        ins = []
        for b, e in pe.ranges(start):
            ins += list(md.disasm(pe.read(b, e - b), b))
        return ins

    def calls(ins, dest):
        return [(x.address, ins[i + 1:i + 9]) for i, x in enumerate(ins)
                if x.mnemonic == 'call' and x.operands[0].type == X86_OP_IMM and x.operands[0].imm == dest]

    def compared(after, values):
        # cmp al, V / a jump table or range test: add eax, -K; cmp eax, N with K <= V <= K + N / a bit test
        # (mov r, MASK; bt r, eax) with bit V set
        shift = 0
        for y in after:
            if y.mnemonic == 'call':
                return False
            last = y.operands[-1] if y.operands else None
            imm = last.imm if last is not None and last.type == X86_OP_IMM else None
            if y.mnemonic in ('add', 'sub') and imm is not None:
                shift += -imm if y.mnemonic == 'add' else imm
                shift = (shift + 0x80000000) % 0x100000000 - 0x80000000
                continue
            if y.mnemonic == 'cmp' and imm is not None:
                if not shift:
                    if imm in values:
                        return True
                elif any(shift <= v <= shift + imm for v in values):
                    return True
            if y.mnemonic == 'mov' and imm is not None and imm > 0xff:
                if any(imm >> (v - shift) & 1 for v in values if v >= shift):
                    return True
        return False

    get_class = WIN_SYMBOLS[class_sites.GET_CLASS]
    counts, errors = {}, 0
    for fn in dict.fromkeys(f for f, _, _, _ in class_sites.SPEC):
        if fn not in WIN_PICKS:
            print('# not paired on Windows yet: %s' % fn, file=sys.stderr)
            errors += 1
            continue
        ins = disasm(fn)
        found = calls(ins, get_class) if ins else []
        for i, kind in WIN_PICKS[fn]:
            if i >= len(found):
                print('# %s: %d GetClass calls on Windows, no call %d' % (fn, len(found), i), file=sys.stderr)
                errors += 1
                continue
            n = counts.get(kind, 0)
            counts[kind] = n + 1
            print('const IEX.mc.site.%s.%d %#x' % (kind, n, found[i][0]))
    for start, i, kind in WIN_EXTRA:
        ins = []
        for b, e in pe.ranges(start):
            ins += list(md.disasm(pe.read(b, e - b), b))
        found = calls(ins, get_class)
        n = counts.get(kind, 0)
        counts[kind] = n + 1
        print('const IEX.mc.site.%s.%d %#x' % (kind, n, found[i][0]))
    # MemorizeSpellPriest / MemorizeSpellMage are wrappers around one shared Memorize body on Windows (0x362ae0, also
    # called for innate spells): its IsUsableSubClass calls become `call.usableBook` sites, the book is noted by
    # Windows-only hooks on the wrappers (multiclass_sites.cpp HookMemorizeSpell).
    shared = {'usablePriest', 'usableMage'}
    wrapper = disasm('_ZN11CGameSprite19MemorizeSpellPriestEiiRi')
    bodies = {x.operands[0].imm for x in wrapper or [] if x.mnemonic == 'call' and x.operands[0].type == X86_OP_IMM}
    if len(bodies) != 1:
        print('# MemorizeSpellPriest: %d callees on Windows, expected the shared body' % len(bodies), file=sys.stderr)
        errors += 1
    else:
        body = []
        for b, e in pe.ranges(bodies.pop()):
            body += list(md.disasm(pe.read(b, e - b), b))
        found = calls(body, win('_ZNK13CAIObjectType16IsUsableSubClassEhi'))
        if len(found) != 2:
            print('# shared Memorize body: %d IsUsableSubClass calls, expected 2' % len(found), file=sys.stderr)
            errors += 1
        for n, (address, _) in enumerate(found):
            counts['usableBook'] = n + 1
            print('const IEX.mc.call.usableBook.%d %#x' % (n, address))
    for fn, target, index, kind in class_sites.SPEC_CALLS:
        if kind in shared:
            continue
        ins, dest = disasm(fn), win(target)
        found = calls(ins, dest) if ins and dest else []
        if index >= len(found):
            print('# %s: %d calls to %s on Windows' % (fn, len(found), target), file=sys.stderr)
            errors += 1
            continue
        n = counts.get(kind, 0)
        counts[kind] = n + 1
        print('const IEX.mc.call.%s.%d %#x' % (kind, n, found[index][0]))
    for kind, n in sorted(counts.items()):
        print('# %s: %d sites' % (kind, n), file=sys.stderr)
    print('# %d problems' % errors, file=sys.stderr)


if __name__ == '__main__':
    main()
