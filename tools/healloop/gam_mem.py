"""Gives a party member of a save more than 256 spells on one priest / wizard level (tools/healloop, mode priest).

Usage: python -I gam_mem.py <BALDUR.gam in> <BALDUR.gam out> <member> <type> <level> <known> <memorized>
  type 0 = priest, 1 = wizard; level 0-based; known / memorized: comma-separated items RES[*N][#FLAGS]
  e.g. known "IXHLPRI*299,SPPR103"  memorized "SPPR103*295#0,SPPR103*5#1"
The member's CRE (GAM V2.0 party record <member>) is rebuilt with the known spells added to that level and the
memorized copies added to that level's record (its base / current slot counts raised to its copies). The new CRE is
appended at the end of the GAM and the party record points to it (the old bytes stay, unused): no other offset moves.
"""
import struct
import sys


def items(spec):
    out = []
    for part in spec.split(','):
        if not part:
            continue
        flags = 1
        if '#' in part:
            part, f = part.split('#')
            flags = int(f)
        n = 1
        if '*' in part:
            part, c = part.split('*')
            n = int(c)
        out += [(part.upper().encode(), flags)] * n
    return out


def rebuild(cre, typ, level, known_add, mem_add):
    assert cre[:8] == b'CRE V1.0', cre[:8]
    k, kc, l, lc, m, mc, slots, it, ic, ef, ec = struct.unpack_from('<11I', cre, 0x2a0)
    effsize = 0x108 if cre[0x33] == 1 else 0x30
    known = [cre[k + 12 * i:k + 12 * i + 12] for i in range(kc)]
    levels = [list(struct.unpack_from('<HHHHII', cre, l + 16 * i)) for i in range(lc)]
    mem = [cre[m + 12 * i:m + 12 * i + 12] for i in range(mc)]
    # known: insert after the last of that type / level (or at the end)
    for res, _ in known_add:
        known.append(struct.pack('<8sHH', res, level, typ))
    # memorized: rebuild the table level record by level record
    newmem = []
    found = False
    for rec in levels:
        lv, base, count, t, start, n = rec
        copies = mem[start:start + n]
        if t == typ and lv == level:
            found = True
            copies += [struct.pack('<8sHH', res, flags, 0) for res, flags in mem_add]
            rec[1] = rec[2] = min(len(copies), 0xffff)
        rec[4], rec[5] = len(newmem), len(copies)
        newmem += copies
    assert found, 'no level record for type %d level %d' % (typ, level)
    sections = {
        'known': b''.join(known), 'levels': b''.join(struct.pack('<HHHHII', *r) for r in levels),
        'mem': b''.join(newmem), 'slots': cre[slots:slots + 0x50], 'items': cre[it:it + 0x14 * ic],
        'effects': cre[ef:ef + effsize * ec],
    }
    order = sorted([('known', k), ('levels', l), ('mem', m), ('slots', slots), ('items', it), ('effects', ef)],
                   key=lambda x: x[1])
    out = bytearray(cre[:0x2d4])
    offs = {}
    for name, _ in order:
        offs[name] = len(out)
        out += sections[name]
    struct.pack_into('<11I', out, 0x2a0, offs['known'], len(known), offs['levels'], len(levels), offs['mem'],
                     len(newmem), offs['slots'], offs['items'], ic, offs['effects'], ec)
    return bytes(out)


def main():
    src, dst, member, typ, level, kspec, mspec = sys.argv[1:8]
    gam = bytearray(open(src, 'rb').read())
    off, cnt = struct.unpack_from('<II', gam, 0x20)
    member = int(member)
    assert member < cnt
    rec = off + member * 0x160
    co, cs = struct.unpack_from('<II', gam, rec + 4)
    cre = rebuild(bytes(gam[co:co + cs]), int(typ), int(level), items(kspec), items(mspec))
    while len(gam) % 4:
        gam.append(0)
    struct.pack_into('<II', gam, rec + 4, len(gam), len(cre))
    gam += cre
    open(dst, 'wb').write(gam)
    print('member %d CRE %d -> %d bytes at 0x%x' % (member, cs, len(cre), len(gam) - len(cre)))


if __name__ == '__main__':
    main()
