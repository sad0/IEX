"""Windows counterpart of proj_sites.py: call sites of CProjectile::DecodeProjectile / AddEffect in Baldur.exe 2.7.3.

Usage: python3 -I tools/projectile/win_proj_sites.py <Baldur.exe> <win64 .symbols.json> [<win rva>=<linux name> ...]
       (needs capstone; the symbols table is IEX-data/engine/win64-bg2ee-2.7.3.symbols.json, docs/MATCHING_METHOD.md)
Prints the same records as proj_sites.py for engine/win64-bg2ee-2.7.3.iexd.

Every call / jmp rel32 to the two functions inside the .pdata ranges is found, then attributed to its function: the
.pdata entry that holds it, followed through chained unwind info to the primary entry. The primary entry's RVA is
named with the symbols table, then with the "@0x<linux> (win 0x<windows>)" pairs found under $EE_DECOMP (our own
reverse engineering of the game binaries), then with the extra `<win rva>=<demangled prefix>` arguments (pairs
checked by hand). A DecodeProjectile call in a function that has no source, or a caller whose number of calls differs
from the Linux build, is listed on stderr (exit code 1).
"""
import bisect
import json
import os
import re
import struct
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, '..', '..')
DECOMP = os.environ.get('EE_DECOMP', '')
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, '..', 'multiclass'))
from proj_sites import ADD, ADD_ONCE, DECODE, DECODERS  # noqa: E402
from win_class_sites import Pe  # noqa: E402


def desc_symbol(name):
    for line in open(os.path.join(ROOT, 'engine/win64-bg2ee-2.7.3.iexd')):
        p = line.split()
        if len(p) == 3 and p[0] == 'symbol' and p[1] == name:
            return int(p[2], 16)
    raise SystemExit('%s: no Windows symbol in the description' % name)


def names(symbols_json, extra):
    out = {}
    for f in json.load(open(symbols_json)):
        out.setdefault(int(f['addr'], 16), f.get('demangled') or f['name'])
    linux = {int(f['addr'], 16): f['demangled']
             for f in json.load(open(os.path.join(DECOMP, 'cloud/data/linux64-bg2ee-2.7.3.symbols.json')))['functions']}
    text = subprocess.run(['grep', '-rhoE', r'@0x[0-9a-f]+ \(win 0x[0-9a-f]+\)', os.path.join(DECOMP, 'src')],
                          capture_output=True, text=True).stdout
    for a, b in re.findall(r'@0x([0-9a-f]+) \(win 0x([0-9a-f]+)\)', text):
        if int(a, 16) in linux:
            out.setdefault(int(b, 16), linux[int(a, 16)])
    for arg in extra:
        rva, name = arg.split('=', 1)
        out[int(rva, 16)] = name
    return out


def main():
    from capstone import CS_ARCH_X86, CS_MODE_64, Cs
    from capstone.x86 import X86_OP_IMM
    pe = Pe(sys.argv[1])
    named = names(sys.argv[2], sys.argv[3:])
    decode, add = desc_symbol(DECODE), desc_symbol(ADD)
    md = Cs(CS_ARCH_X86, CS_MODE_64)
    md.detail = True
    spans = sorted(pe.runtime)
    begins = [b for b, _, _ in spans]

    def primary(a):
        i = bisect.bisect_right(begins, a) - 1
        b, e, u = spans[i]
        seen = 0
        while seen < 8:
            p = pe.primary(u)
            if p is None or p not in pe.by_begin:
                return b
            b, e, u = pe.by_begin[p]
            seen += 1
        return b

    hits = {decode: [], add: []}
    for b, e, _ in spans:
        for x in md.disasm(pe.read(b, e - b), b):
            if x.mnemonic in ('call', 'jmp') and x.size == 5 and x.operands[0].type == X86_OP_IMM and \
                    x.operands[0].imm in hits:
                hits[x.operands[0].imm].append((x.address, primary(x.address)))

    def source_of(fn, table):
        name = named.get(fn, '')
        for entry in table:
            if name.startswith(entry[0]):
                return entry
        return None

    errors = 0
    per_source = {}
    for site, fn in sorted(hits[decode]):
        entry = source_of(fn, DECODERS)
        if entry is None:
            if fn != decode:
                print('# DecodeProjectile call at %#x in %#x (%s): no source' % (site, fn, named.get(fn, '?')),
                      file=sys.stderr)
                errors += 1
            continue
        per_source.setdefault(entry[1], []).append(site)
    for prefix, source, count in DECODERS:
        sites = per_source.get(source, [])
        if len(sites) != count:
            print('# %s: %d DecodeProjectile calls, Linux has %d' % (prefix, len(sites), count), file=sys.stderr)
            errors += 1
        for i, a in enumerate(sites):
            print('const IEX.proj.decode.%d.%d %#x' % (source, i, a))
    once = {}
    rest = []
    for site, fn in sorted(hits[add]):
        entry = source_of(fn, ADD_ONCE)
        if entry:
            once.setdefault(entry[1], []).append(site)
        else:
            rest.append(site)
    for prefix, source in ADD_ONCE:
        if not once.get(source):
            print('# %s: no AddEffect call found' % prefix, file=sys.stderr)
            errors += 1
        for i, a in enumerate(once.get(source, [])):
            print('const IEX.proj.addonce.%d.%d %#x' % (source, i, a))
    for i, a in enumerate(rest):
        print('const IEX.proj.add.%d %#x' % (i, a))
    errors += vtables(pe)
    sys.exit(1 if errors else 0)


# Projectile classes whose vtables EEex_Projectile_GetType tells apart (src/core/projectile_mutators.cpp kClasses).
CLASSES = ['CProjectile', 'CProjectileAmbiant', 'CProjectileArea', 'CProjectileBAM', 'CProjectileCastingGlow',
           'CProjectileChain', 'CProjectileColorSpray', 'CProjectileConeOfCold', 'CProjectileFall',
           'CProjectileFireHands', 'CProjectileInstant', 'CProjectileInvisibleTravelling', 'CProjectileLightningBolt',
           'CProjectileLightningBoltGround', 'CProjectileLightningBounce', 'CProjectileLightningStorm',
           'CProjectileMagicMissileMulti', 'CProjectileMulti', 'CProjectileMushroom', 'CProjectileNewScorcher',
           'CProjectileScorcher', 'CProjectileSegment', 'CProjectileSkyStrike', 'CProjectileSkyStrikeBAM',
           'CProjectileSpellHit', 'CProjectileTravelDoor']


def vtables(pe):
    """`const IEX.proj.vt.<class> <rva>` from the MSVC RTTI: TypeDescriptor ".?AV<class>@@" <- complete object
    locator (signature 1, its RVA at +0xc) <- the qword just before the vtable."""
    data = pe.data
    off, = struct.unpack_from('<I', data, 0x3c)
    base, = struct.unpack_from('<Q', data, off + 24 + 24)

    def rva_of(raw):
        for va, size, rawoff, rs in pe.secs:
            if rawoff <= raw < rawoff + rs:
                return va + raw - rawoff
        return None

    def raw_of(rva):
        for va, size, rawoff, rs in pe.secs:
            if va <= rva < va + rs:
                return rawoff + rva - va
        return None
    errors = 0
    for name in CLASSES:
        tag = ('.?AV%s@@' % name).encode() + b'\0'
        i = data.find(tag)
        if i < 0:
            print('# %s: no RTTI type descriptor' % name, file=sys.stderr)
            errors += 1
            continue
        td = rva_of(i - 16)
        cols = []
        k = data.find(struct.pack('<I', td))
        while k >= 0:
            m = k - 12
            if m >= 0 and data[m:m + 8] == b'\1\0\0\0\0\0\0\0':
                cols.append(rva_of(m))
            k = data.find(struct.pack('<I', td), k + 1)
        found = []
        for col in cols:
            needle = struct.pack('<Q', base + col)
            j = data.find(needle)
            while j >= 0:
                found.append(rva_of(j) + 8)
                j = data.find(needle, j + 1)
        if len(found) != 1:
            print('# %s: %d vtables (%s)' % (name, len(found), ' '.join('%#x' % v for v in found)), file=sys.stderr)
            errors += 1
            continue
        print('const IEX.proj.vt.%s %#x' % (name, found[0]))
    return errors


if __name__ == '__main__':
    main()
