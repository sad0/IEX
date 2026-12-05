"""Windows call sites of the multiclass targets (first step of the Windows port, docs/MULTICLASS.md "Engine side").

Usage: python3 tools/multiclass/win_callsites.py <Baldur.exe 2.7.3> > win_callsites.txt

Each target of tools/multiclass/targets.py gets its Windows RVA from the decomp comments
("@0x<linux> (win 0x<windows>)", the 2.7.3 binaries) or from a `symbol` line of engine/win64-bg2ee-2.7.3.iexd. Every
E8 (call) / E9 (jmp) rel32 in the executable sections that lands on it is printed as a `callsite` / `const
IEX.mc.jmp.<symbol>.<i>` line, the same records as the Linux description. Targets without a Windows address (inlined by
MSVC, or not found yet) are listed on stderr. A byte scan can hit data that looks like a call: the counts are printed
next to the Linux ones to compare, and every site still has to pass multiclass.cpp's check at install.
"""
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
import targets  # noqa: E402


def pe_sections(data):
    pe, = struct.unpack_from('<I', data, 0x3c)
    nsec, = struct.unpack_from('<H', data, pe + 6)
    optsize, = struct.unpack_from('<H', data, pe + 20)
    sec = pe + 24 + optsize
    out = []
    for i in range(nsec):
        name, vsize, va, rawsize, raw = struct.unpack_from('<8sIIII', data, sec + i * 40)
        chars, = struct.unpack_from('<I', data, sec + i * 40 + 36)
        out.append((name.rstrip(b'\0').decode(), va, vsize, raw, rawsize, chars))
    return out


def windows_rvas():
    linux = {f['name']: int(f['addr'], 16)
             for f in json.load(open(os.path.join(DECOMP, 'cloud/data/linux64-bg2ee-2.7.3.symbols.json')))['functions']}
    text = subprocess.run(['grep', '-rhoE', r'@0x[0-9a-f]+ \(win 0x[0-9a-f]+\)', os.path.join(DECOMP, 'src')],
                          capture_output=True, text=True).stdout
    lin2win = {}
    for m in re.finditer(r'@0x([0-9a-f]+) \(win 0x([0-9a-f]+)\)', text):
        lin2win[int(m.group(1), 16)] = int(m.group(2), 16)
    desc = {}
    for line in open(os.path.join(ROOT, 'engine/win64-bg2ee-2.7.3.iexd')):
        p = line.split()
        if len(p) == 3 and p[0] == 'symbol':
            desc[p[1]] = int(p[2], 16)
    out = {}
    for t in WIN_ONLY + targets.TARGETS:
        rva = desc.get(t) or lin2win.get(linux.get(t, -1))
        if rva:
            out[t] = rva
    return out


# Hooked on Windows only: MSVC made MemorizeSpellPriest / MemorizeSpellMage wrappers around one shared body
# (multiclass_sites.cpp HookMemorizeSpell).
WIN_ONLY = [
    '_ZN11CGameSprite19MemorizeSpellPriestEiiRi',
    '_ZN11CGameSprite17MemorizeSpellMageEiiRi',
]


def disassembled(path, dests):
    from capstone import CS_ARCH_X86, CS_MODE_64, Cs
    from capstone.x86 import X86_OP_IMM
    from win_class_sites import Pe
    pe = Pe(path)
    md = Cs(CS_ARCH_X86, CS_MODE_64)
    md.detail = True
    sites = set()
    spans = sorted((b, e) for b, e, _ in pe.runtime)
    for b, e in spans:
        for x in md.disasm(pe.read(b, e - b), b):
            if x.mnemonic in ('call', 'jmp') and x.size == 5 and x.operands[0].type == X86_OP_IMM \
                    and x.operands[0].imm in dests:
                sites.add(x.address)
    import bisect
    begins = [b for b, _ in spans]

    def covered(a):
        i = bisect.bisect_right(begins, a) - 1
        return i >= 0 and spans[i][0] <= a < spans[i][1]
    return {'sites': sites, 'covered': covered}


def linux_counts():
    calls, jumps = {}, {}
    for line in open(os.path.join(ROOT, 'engine/linux64-bg2ee-2.7.3.iexd')):
        p = line.split()
        if len(p) == 3 and p[0] == 'callsite':
            calls[p[2]] = calls.get(p[2], 0) + 1
        elif len(p) == 3 and p[1].startswith('IEX.mc.jmp.'):
            s = p[1][len('IEX.mc.jmp.'):].rsplit('.', 1)[0]
            jumps[s] = jumps.get(s, 0) + 1
    return calls, jumps


def main():
    data = open(sys.argv[1], 'rb').read()
    rvas = windows_rvas()
    by_rva = {v: k for k, v in rvas.items()}
    found = {t: ([], []) for t in rvas}
    for name, va, vsize, raw, rawsize, chars in pe_sections(data):
        if not chars & 0x20000000:  # IMAGE_SCN_MEM_EXECUTE
            continue
        blob = data[raw:raw + min(vsize, rawsize)]
        for i in range(len(blob) - 5):
            op = blob[i]
            if op not in (0xE8, 0xE9):
                continue
            rel, = struct.unpack_from('<i', blob, i + 1)
            dest = va + i + 5 + rel
            t = by_rva.get(dest)
            if t:
                found[t][0 if op == 0xE8 else 1].append(va + i)
    # A byte scan can hit data, or the middle of an instruction, that looks like a call. Keep only the hits that are
    # real instructions: every function that calls has an exception table entry (.pdata), disassembled linearly.
    # A tail jump from a leaf function (no .pdata) is kept when it is the first instruction of nothing known.
    real = disassembled(sys.argv[1], set(by_rva))
    covered = real['covered']
    for t, (calls, jumps) in found.items():
        for kind, hits in ((0, calls), (1, jumps)):
            keep = [a for a in hits if a in real['sites'] or (kind == 1 and not covered(a))]
            for a in sorted(set(hits) - set(keep)):
                print('# %s: dropped byte-scan hit %#x (not an instruction)' % (t, a), file=sys.stderr)
            hits[:] = keep
    # Call sites another feature already lists (the kit limit's GetClassAbilityTable) are not repeated: a repeated
    # line makes that feature patch the site twice.
    listed = set()
    for line in open(os.path.join(ROOT, 'engine/win64-bg2ee-2.7.3.iexd')):
        if line.startswith('# multiclass (tools/multiclass/win_callsites'):
            break
        p = line.split()
        if len(p) == 3 and p[0] == 'callsite':
            listed.add((int(p[1], 16), p[2]))
    for t, (calls, jumps) in found.items():
        calls[:] = [a for a in calls if (a, t) not in listed]
    lc, lj = linux_counts()
    for t in WIN_ONLY + targets.TARGETS:
        if t not in rvas:
            print('# no Windows address: %s' % t, file=sys.stderr)
            continue
        calls, jumps = found[t]
        print('symbol %s %#x' % (t, rvas[t]))
        for a in calls:
            print('callsite %#x %s' % (a, t))
        for i, a in enumerate(jumps):
            print('const IEX.mc.jmp.%s.%d %#x' % (t, i, a))
        print('# %s: %d calls, %d jumps (Linux %d, %d)' % (t, len(calls), len(jumps), lc.get(t, 0), lj.get(t, 0)),
              file=sys.stderr)


if __name__ == '__main__':
    main()
