"""Direct call (E8) and tail-jump (E9) sites of the multiclass hook targets in the Linux game binary.

Usage: python -I callsites.py <BaldursGateII ELF> <linux .iexd>
Prints `callsite` records (E8, the format of tools/engine/build_desc.py) and `const IEX.mc.jmp.<target>.<i>`
records (E9 tail jumps) for every target in TARGETS whose symbol is in the .iexd, and how many sites each has.
The same targets are listed in engine/hook_targets.txt, so a full regeneration (tools/engine/gen_all.sh) emits the
callsite records of both builds; the E9 consts have to be added by hand (Windows: from Baldur.exe).
"""
import struct
import sys

from targets import TARGETS


def sections(data):
    shoff, = struct.unpack_from('<Q', data, 0x28)
    shentsize, shnum, shstrndx = struct.unpack_from('<HHH', data, 0x3A)
    hdrs = [struct.unpack_from('<IIQQQQIIQQ', data, shoff + i * shentsize) for i in range(shnum)]
    strtab = hdrs[shstrndx]
    out = []
    for h in hdrs:
        name_off, sh_type, flags, addr, off, size = h[0], h[1], h[2], h[3], h[4], h[5]
        end = data.index(b'\0', strtab[4] + name_off)
        name = data[strtab[4] + name_off:end].decode()
        if flags & 0x4 and size:  # SHF_EXECINSTR
            out.append((name, addr, off, size))
    return out


def main():
    elf, iexd = sys.argv[1:3]
    data = open(elf, 'rb').read()
    syms = {}
    for line in open(iexd, encoding='utf-8'):
        p = line.split()
        if len(p) == 3 and p[0] == 'symbol':
            syms[p[1]] = int(p[2], 16)
    targets = {}
    for t in TARGETS:
        if t not in syms:
            print(f'# missing symbol {t}', file=sys.stderr)
            continue
        targets[syms[t]] = t
    calls = {t: [] for t in targets.values()}
    jumps = {t: [] for t in targets.values()}
    for name, va, raw, size in sections(data):
        for op, bucket in ((0xE8, calls), (0xE9, jumps)):
            pos = data.find(bytes([op]), raw, raw + size - 4)
            while pos != -1:
                rva = va + (pos - raw)
                dest = (rva + 5 + struct.unpack_from('<i', data, pos + 1)[0]) & 0xFFFFFFFFFFFFFFFF
                if dest in targets:
                    bucket[targets[dest]].append(rva)
                pos = data.find(bytes([op]), pos + 1, raw + size - 4)
    for t in targets.values():
        for rva in calls[t]:
            print(f'callsite {rva:#x} {t}')
        for i, rva in enumerate(jumps[t]):
            print(f'const IEX.mc.jmp.{t}.{i} {rva:#x}')
        print(f'# {t}: {len(calls[t])} calls, {len(jumps[t])} jumps', file=sys.stderr)


if __name__ == '__main__':
    main()
