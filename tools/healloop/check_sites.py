"""Checks the innateHealLoop sites (src/core/engine_fixes.cpp) against the 2.7.3 game binaries.

Usage: python -I check_sites.py <BaldursGateII (Linux)> <Baldur.exe (Windows)> [engine dir]
Reads IEX.fix.healLoop.<potential|partyHeal>.<n> from engine/{linux64,win64}-bg2ee-2.7.3.iexd and checks that
each site lies in its function and holds one of the byte sequences of kHealLoop (the byte-counter instructions
of the spell-list loops of CGameSprite::CalculateHealingPotential and CGameSprite::PartyHeal). Exit 1 on a miss.
"""
import os
import struct
import sys

# from -> to, the same table as kHealLoop in engine_fixes.cpp
REWRITES = {
    # Linux: counter in a stack byte, or in bl inside the known-spell loops
    '0f b6 74 24 10': '8b 74 24 10 90', '88 44 24 10': '89 44 24 10',
    '0f b6 74 24 14': '8b 74 24 14 90', '88 44 24 14': '89 44 24 14',
    '0f b6 74 24 18': '8b 74 24 18 90', '88 44 24 18': '89 44 24 18', '0f b6 5c 24 18': '8b 5c 24 18 90',
    '0f b6 74 24 20': '8b 74 24 20 90', '88 44 24 20': '89 44 24 20',
    '0f b6 74 24 2c': '8b 74 24 2c 90', '88 44 24 2c': '89 44 24 2c', '0f b6 5c 24 2c': '8b 5c 24 2c 90',
    '0f b6 f3': '89 de 90',
    # Windows: counter in r12b / r14b / r15b (r14b spilled to [rsp+0x20] in two loops)
    '45 32 e4': '45 31 e4', '45 32 f6': '45 31 f6', '45 32 ff': '45 31 ff',
    '41 0f b6 d4': '44 89 e2 90', '41 0f b6 d6': '44 89 f2 90', '41 0f b6 d7': '44 89 fa 90',
    '41 fe c4': '41 ff c4', '41 fe c6': '41 ff c6', '41 fe c7': '41 ff c7',
    '44 88 74 24 20': '44 89 74 24 20', '44 0f b6 74 24 20': '44 8b 74 24 20 90',
}

FUNCS = {  # function symbol, range checked by the fix
    'potential': ('_ZN11CGameSprite25CalculateHealingPotentialEi', 0xe40),
    'partyHeal': ('_ZN11CGameSprite9PartyHealEiii', 0x1600),
}


def read_desc(path):
    syms, consts = {}, {}
    for line in open(path, encoding='utf-8'):
        p = line.split()
        if len(p) == 3 and p[0] == 'symbol':
            syms[p[1]] = int(p[2], 16)
        elif len(p) == 3 and p[0] == 'const':
            consts[p[1]] = int(p[2], 16)
    return syms, consts


def elf_reader(data):
    shoff, = struct.unpack_from('<Q', data, 0x28)
    shentsize, shnum = struct.unpack_from('<HH', data, 0x3a)
    secs = []
    for i in range(shnum):
        o = shoff + i * shentsize
        _, typ, _, addr, off, size = struct.unpack_from('<IIQQQQ', data, o)
        if typ == 1 and addr:
            secs.append((addr, off, size))
    def at(rva, n):
        for addr, off, size in secs:
            if addr <= rva < addr + size:
                return data[off + rva - addr: off + rva - addr + n]
        return b''
    return at


def pe_reader(data):
    pe, = struct.unpack_from('<I', data, 0x3c)
    nsec, = struct.unpack_from('<H', data, pe + 6)
    optsize, = struct.unpack_from('<H', data, pe + 20)
    secs = []
    for i in range(nsec):
        o = pe + 24 + optsize + i * 40
        vs, va, rs, ra = struct.unpack_from('<IIII', data, o + 8)
        secs.append((va, ra, max(vs, rs)))
    def at(rva, n):
        for va, ra, size in secs:
            if va <= rva < va + size:
                return data[ra + rva - va: ra + rva - va + n]
        return b''
    return at


def check(binary, desc, reader):
    syms, consts = read_desc(desc)
    at = reader(open(binary, 'rb').read())
    froms = {bytes.fromhex(k): v for k, v in REWRITES.items()}
    ok = True
    for key, (sym, rng) in FUNCS.items():
        fn = syms.get(sym)
        n = 0
        while 'IEX.fix.healLoop.%s.%d' % (key, n) in consts:
            name = 'IEX.fix.healLoop.%s.%d' % (key, n)
            site = consts[name]
            match = [f for f in froms if at(site, len(f)) == f]
            inside = fn is not None and fn <= site < fn + rng
            if not match or not inside:
                ok = False
            print('%-34s 0x%06x %-20s %s' % (name, site, match[0].hex(' ') if match else at(site, 6).hex(' '),
                                             'ok' if match and inside else 'MISMATCH' if inside else 'OUTSIDE'))
            n += 1
        if not n:
            print('no sites for', key)
            ok = False
    return ok


def main():
    if len(sys.argv) < 3:
        print(__doc__)
        return 2
    eng = sys.argv[3] if len(sys.argv) > 3 else os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'engine')
    a = check(sys.argv[1], os.path.join(eng, 'linux64-bg2ee-2.7.3.iexd'), elf_reader)
    b = check(sys.argv[2], os.path.join(eng, 'win64-bg2ee-2.7.3.iexd'), pe_reader)
    print('all sites ok' if a and b else 'SITE CHECK FAILED')
    return 0 if a and b else 1


if __name__ == '__main__':
    sys.exit(main())
