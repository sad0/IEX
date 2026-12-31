#!/usr/bin/env python3
"""Writes I15LVL.SPL (IEX #15 probe): a wizard spell with four level headers (min level 1, 5, 10, 15), each setting
STR (op 44, param2 1 = set) to 6, 9, 12, 15 for 300 s on the target. Which STR lands tells the caster level the
engine used. Format: IESDP SPL V1 (header 0x72, extended headers 0x28, feature blocks 0x30).
    python3 -I gen_spl.py <out dir>"""
import os
import struct
import sys

LEVELS = [(1, 6), (5, 9), (10, 12), (15, 15)]


def feature(value):
    # opcode, target 2 (preset), power, param1, param2 1 (set), timing 0, resist 2 (bypass), duration 300, prob 100/0
    return struct.pack('<HBBIIBBIBB8sIIII', 44, 2, 0, value, 1, 0, 2, 300, 100, 0, b'', 0, 0, 0, 0).ljust(0x30, b'\0')


def ext_header(min_level, index):
    # form 1, flags 0, location 2 (spell), icon, target 1 (living actor), count 0, range 30, level, speed 0; 1 feature,
    # charges 1 / depletion 1 and projectile 1 (none), as the game's own spells
    h = struct.pack('<BBH8sBBHHH', 1, 0, 2, b'SPWI102B', 1, 0, 30, min_level, 0)
    h = h.ljust(0x1e, b'\0') + struct.pack('<HHHHH', 1, index, 1, 1, 1)
    return h.ljust(0x28, b'\0')


def main(out):
    n = len(LEVELS)
    ext_off = 0x72
    feat_off = ext_off + n * 0x28
    hdr = bytearray(0x72)
    hdr[0:8] = b'SPL V1  '  # the game's own spells: 'V1' and two spaces
    struct.pack_into('<I', hdr, 0x08, 0x2eff)            # name: the game's Armor
    struct.pack_into('<I', hdr, 0x0c, 0xffffffff)
    struct.pack_into('<H', hdr, 0x1c, 1)                 # type: wizard
    struct.pack_into('<I', hdr, 0x34, 1)                 # spell level
    struct.pack_into('<H', hdr, 0x38, 1)                 # stack amount
    hdr[0x3a:0x42] = b'SPWI102C'                         # icon
    struct.pack_into('<IHH', hdr, 0x64, ext_off, n, 0)   # ext headers offset, count
    struct.pack_into('<IHH', hdr, 0x6a, feat_off, 0, 0)  # feature table offset, casting features index, count
    body = bytes(hdr) + b''.join(ext_header(lv, i) for i, (lv, _) in enumerate(LEVELS))
    body += b''.join(feature(v) for _, v in LEVELS)
    with open(os.path.join(out, 'I15LVL.SPL'), 'wb') as f:
        f.write(body)


if __name__ == '__main__':
    main(sys.argv[1])
