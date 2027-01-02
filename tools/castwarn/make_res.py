"""Test spells for tools/castwarn (Cast Warnings, docs/CAST_WARNINGS.md; our own data, written into a test copy's
override). Usage: python -I make_res.py <override dir>

Level 1 spells, one ability (casting time 3, target living actor, range 30, no projectile, no effect), names taken
from dialog.tlk strrefs (any text: the probe compares with Infinity_FetchString):
  SPWI998.SPL  wizard (type 1), name A: also a wizard spell slot, so innates named A copy a wizard spell
  IXCWPRI.SPL  priest (type 2), name B
  IXCWINN.SPL  innate (type 4), name A          -> warned (copies SPWI998)
  IXCWKIT.SPL  innate (type 4), name C          -> warned only with All Innates
  IXCWSPC.SPL  special (type 0), name D         -> never warned
  IXCWTA.SPL   wizard, name E, casting feature opcode 139 (as Tweaks Anthology's Explicit Cast Warnings writes it)
               -> no IEX line (the spell shows its own)
Structures: SPL header / ability / feature as the engine reads them (sad0/:
abilities +0x64/+0x68, effects +0x6a, casting features first index +0x6e, count +0x70).
"""
import os
import struct
import sys

NAMES = {'A': 1000, 'B': 1001, 'C': 1002, 'D': 1003, 'E': 1004}


def feature(opcode, param1=0, param2=0, target=1, timing=1):
    b = bytearray(0x30)
    struct.pack_into('<HBBiiB', b, 0, opcode, target, 0, param1, param2, timing)
    b[0x12] = 100
    return bytes(b)


def spl(caster_type, strref, casting=()):
    hdr = bytearray(0x72)
    hdr[0:8] = b'SPL V1  '
    struct.pack_into('<ii', hdr, 0x08, strref, -1)
    struct.pack_into('<H', hdr, 0x1c, caster_type)
    struct.pack_into('<I', hdr, 0x34, 1)
    struct.pack_into('<ii', hdr, 0x50, -1, -1)
    ab = bytearray(0x28)
    ab[0] = 1
    struct.pack_into('<H', ab, 0x02, 4)
    ab[0x0c] = 1
    ab[0x0d] = 1
    struct.pack_into('<HHH', ab, 0x0e, 30, 1, 3)
    struct.pack_into('<HH', ab, 0x1e, 0, len(casting))  # no ability effect; starts after the casting features
    struct.pack_into('<H', ab, 0x26, 1)
    struct.pack_into('<IHIHH', hdr, 0x64, 0x72, 1, 0x72 + 0x28, 0, len(casting))
    return bytes(hdr + ab + b''.join(casting))


def main():
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    files = {
        'SPWI998.SPL': spl(1, NAMES['A']),
        'IXCWPRI.SPL': spl(2, NAMES['B']),
        'IXCWINN.SPL': spl(4, NAMES['A']),
        'IXCWKIT.SPL': spl(4, NAMES['C']),
        'IXCWSPC.SPL': spl(0, NAMES['D']),
        'IXCWTA.SPL': spl(1, NAMES['E'], [feature(139, NAMES['E'])]),
    }
    for name, data in files.items():
        with open(os.path.join(out, name), 'wb') as f:
            f.write(data)
    print('castwarn resources: ' + ' '.join(sorted(files)))


if __name__ == '__main__':
    main()
