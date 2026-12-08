"""Call sites of CProjectile::DecodeProjectile / CProjectile::AddEffect for the projectile mutators (opcode 408,
docs/PROJECTILE_MUTATORS.md), Linux build.

Usage: python3 -I tools/projectile/proj_sites.py <BaldursGateII ELF> <linux64 .symbols.json>   (needs capstone)
Prints records for engine/linux64-bg2ee-2.7.3.iexd:
  const IEX.proj.decode.<source>.<i> <rva>   a call of DecodeProjectile; <source> = EEex_Projectile_DecodeSource
  const IEX.proj.addonce.<source>.<i> <rva>  a call of AddEffect that adds to a projectile the caller did not decode
                                             (<source> = EEex_Projectile_AddEffectSource)
  const IEX.proj.add.<i> <rva>               every other call of AddEffect (its source follows from the last decode)
The callers, their sources and their call counts come from our own reverse engineering of the game binaries; the
script refuses a caller whose number of DecodeProjectile calls differs from the expected one.
"""
import json
import struct
import sys

from capstone import CS_ARCH_X86, CS_MODE_64, Cs
from capstone.x86 import X86_OP_IMM

DECODE = '_ZN11CProjectile16DecodeProjectileEtP11CGameAIBase'
ADD = '_ZN11CProjectile9AddEffectEP11CGameEffect'

# (demangled caller prefix, decode source, number of DecodeProjectile calls expected)
DECODERS = [
    ('CBounceList::Add(', 1, 1),
    ('CGameAIBase::FireItem(', 2, 2),
    ('CGameAIBase::FireItemPoint(', 3, 2),
    ('CGameAIBase::FireSpell(', 4, 2),
    ('CGameAIBase::FireSpellPoint(', 5, 2),
    ('CGameAIBase::ForceSpell(', 6, 2),
    ('CGameAIBase::ForceSpellPoint(', 7, 1),
    ('CGameEffect::FireSpell(', 8, 1),
    ('CGameEffectCastingGlow::ApplyEffect(', 9, 1),
    ('CGameEffectChangeStatic::ApplyEffect(', 10, 1),
    ('CGameEffectSummon::ApplyVisualEffect(', 11, 1),
    ('CGameEffectVisualSpellHitIWD::ApplyEffect(', 12, 1),
    ('CGameSprite::Spell(', 13, 2),
    ('CGameSprite::SpellPoint(', 14, 1),
    ('CGameSprite::Swing(', 15, 3),
    ('CGameSprite::UpdateAOE(', 16, 1),
    ('CGameSprite::UseItem(', 17, 2),
    ('CGameSprite::UseItemPoint(', 18, 1),
    ('CMessageFireProjectile::Run(', 19, 2),
    ('CProjectileMulti::CProjectileMulti(unsigned short, CResRef', 20, 2),  # loop rotated by GCC
    ('CProjectileChain::CProjectileChain(', 21, 1),
    ('CProjectileMulti::CProjectileMulti(unsigned short, CProjectileBAMFileFormat', 22, 1),
    ('CProjectileArea::CreateSecondary(', 23, 1),
    ('CProjectileArea::Explode(', 24, 1),
    ('CProjectileChain::AIUpdate(', 25, 1),
    ('CProjectileChain::Fire(', 26, 1),
    ('CProjectileFall::AIUpdate(', 27, 1),
]
# (demangled caller prefix, add-effect source): AddEffect to a projectile that this caller did not decode.
ADD_ONCE = [
    ('CBounceList::Add(', 1),
    ('CGameSprite::LoadProjectile(', 9),
]


def load(elf):
    data = open(elf, 'rb').read()
    phoff, = struct.unpack_from('<Q', data, 0x20)
    phentsize, phnum = struct.unpack_from('<HH', data, 0x36)
    segs = []
    for i in range(phnum):
        t, flags, off, va, _, fs, _, _ = struct.unpack_from('<IIQQQQQQ', data, phoff + i * phentsize)
        if t == 1:
            segs.append((va, off, fs, flags))

    def read(va, n):
        for s, o, fs, _ in segs:
            if s <= va < s + fs:
                return data[o + va - s:o + va - s + n]
        raise SystemExit('address %x not mapped' % va)
    return read


def main():
    read = load(sys.argv[1])
    funcs = [f for f in json.load(open(sys.argv[2]))['functions'] if f['size']]
    by_name = {f['name']: f for f in funcs}
    md = Cs(CS_ARCH_X86, CS_MODE_64)
    md.detail = True
    decode = int(by_name[DECODE]['addr'], 16)
    add = int(by_name[ADD]['addr'], 16)

    def branches(f, dest):
        start, size = int(f['addr'], 16), f['size']
        return [x.address for x in md.disasm(read(start, size), start)
                if x.mnemonic in ('call', 'jmp') and x.operands and x.operands[0].type == X86_OP_IMM and
                x.operands[0].imm == dest]

    def one(prefix):
        found = [f for f in funcs if f['demangled'].startswith(prefix)]
        if len({f['addr'] for f in found}) != 1:
            raise SystemExit('# %r: %d functions' % (prefix, len(found)))
        return found[0]

    errors = 0
    decode_sites = set()
    for prefix, source, count in DECODERS:
        sites = branches(one(prefix), decode)
        if len(sites) != count:
            print('# %s: %d DecodeProjectile calls, expected %d' % (prefix, len(sites), count), file=sys.stderr)
            errors += 1
        for i, a in enumerate(sites):
            print('const IEX.proj.decode.%d.%d %#x' % (source, i, a))
            decode_sites.add(a)
    once = set()
    for prefix, source in ADD_ONCE:
        sites = branches(one(prefix), add)
        if not sites:
            print('# %s: no AddEffect call' % prefix, file=sys.stderr)
            errors += 1
        for i, a in enumerate(sites):
            print('const IEX.proj.addonce.%d.%d %#x' % (source, i, a))
            once.add(a)
    # every other AddEffect call (all functions; DecodeProjectile calls outside the list above are reported)
    n = 0
    seen = set()
    for f in sorted(funcs, key=lambda f: int(f['addr'], 16)):
        if f['addr'] in seen:
            continue
        seen.add(f['addr'])
        for a in branches(f, add):
            if a not in once:
                print('const IEX.proj.add.%d %#x' % (n, a))
                n += 1
        if f['name'] != DECODE:
            for a in branches(f, decode):
                if a not in decode_sites:
                    print('# DecodeProjectile called from %s at %#x, not in the list' % (f['demangled'], a),
                          file=sys.stderr)
    sys.exit(1 if errors else 0)


if __name__ == '__main__':
    main()
