"""Test resources for tools/healloop (engine fix innateHealLoop; our own data, written into a test copy's override).

Usage: python -I make_res.py <override dir> <mode> [count]
  IXHLINN.SPL  innate, 1 ability (level 1), 1 effect: opcode 0 (AC +0) on self for 1 round. Not a heal.
  IXHLHEA.SPL  innate, 1 ability (level 1), 1 effect: opcode 17 (+3 HP, instant) on the preset target. A rest heal.
  IXHLPRI.SPL  priest level 1, as IXHLINN (not a heal): filler known spells of mode priest (gam_mem.py)
  IXHP000..IXHP298.SPL  299 distinct copies of IXHLPRI: the known list of modes priestknown / priestkpot
  M_HLCFG.lua  HL_MODE = <mode>, HL_COUNT = <count> (memorized IXHLINN copies given to Player1)
"""
import os
import struct
import sys


def spl(effect, kind=4):
    """SPL V1: header 0x72, one extended header (0x28) at 0x72, one feature block (0x30) at 0x9a."""
    b = bytearray(0x72 + 0x28 + 0x30)
    b[0:8] = b'SPL V1  '
    struct.pack_into('<ii', b, 0x08, -1, -1)            # names
    struct.pack_into('<H', b, 0x1c, kind)               # type: 4 innate, 2 priest
    struct.pack_into('<I', b, 0x34, 1)                  # level
    struct.pack_into('<i', b, 0x50, -1)                 # description
    struct.pack_into('<IHIHH', b, 0x64, 0x72, 1, 0x9a, 0, 0)
    h = 0x72
    b[h] = 1                                            # spell form: standard
    struct.pack_into('<H', b, h + 0x02, 4 if kind == 4 else 2)  # location: innate / spell
    b[h + 0x0c] = 5                                     # target: caster
    b[h + 0x0d] = 0
    struct.pack_into('<HHH', b, h + 0x0e, 0, 1, 0)      # range, level required 1, casting time
    struct.pack_into('<HH', b, h + 0x1e, 1, 0)          # 1 feature block, from index 0
    struct.pack_into('<H', b, h + 0x26, 1)              # projectile: none
    opcode, target, param1, param2, timing, duration = effect
    f = 0x9a
    struct.pack_into('<HBBiiBBI', b, f, opcode, target, 0, param1, param2, timing, 0, duration)
    b[f + 0x12] = 100                                   # probability 100..0
    return bytes(b)


def main():
    od, mode = sys.argv[1], sys.argv[2]
    count = int(sys.argv[3]) if len(sys.argv) > 3 else {'loop': 300, 'potential': 300, 'heal': 200, 'potheal': 200}.get(mode, 0)
    files = {
        'IXHLINN.SPL': spl((0, 1, 0, 0, 0, 6)),          # AC +0, self, limited 6 s
        'IXHLHEA.SPL': spl((17, 2, 3, 0, 1, 0)),         # +3 HP, preset target, permanent (instant)
        'IXHLPRI.SPL': spl((0, 1, 0, 0, 0, 6), 2),
        **{'IXHP%03d.SPL' % i: spl((0, 1, 0, 0, 0, 6), 2) for i in range(299)},
        'M_HLCFG.lua': ('HL_MODE = %r\nHL_COUNT = %d\n' % (mode, count)).encode(),
    }
    for name, data in files.items():
        names = {name} if name.startswith('M_') else {name, name.lower()}
        for n in names:
            with open(os.path.join(od, n), 'wb') as fh:
                fh.write(data)
    print('wrote', len(files), 'files,', 'mode', mode, 'count', count)


if __name__ == '__main__':
    main()
