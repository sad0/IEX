"""Test resources for tools/damagetest (damage listener, critical hit stats, item charges; our own data, written into
a test copy's override). Usage: python -I make_res.py <override dir> <stats.ids source> <object.ids source>

  IXCRITS.SPL  one ability, no projectile: opcode 402 -> Lua IXCRITF (the probe counts it). Cast by opcode 341 on
               every critical hit the attacker lands
  IXHITE.EFF   opcode 402 -> Lua IXHITF (opcode 248 on the attacker: every melee hit)
  IXWAND.ITM   wand (type 35), one magical ability without effects, 5 charges, "when drained" (+0x24) 0
  IXCHG0-3.ITM wand, 1 charge, "when drained" 0 / 1 / 2 / 3; used-up item (header +0x10) MISC01
  IXSCRL.ITM   scroll (type 11), stackable (20), one ability, 1 charge, drained = 1 (vanishes)
  STATS.IDS / X-STATS.2DA  what weidu/IEX/IEX.tp2 writes (no Linux WeiDU here): the source STATS.IDS without any
               id >= 203, then IEX_CRITICAL_HIT_IMMUNITY / IEX_CRITICAL_HIT_BYPASS at the first free id from 203,
               and their X-STATS.2DA rows (min 0, max 1, default 0)
  OBJECT.IDS   the source OBJECT.IDS plus IEX's object functions (115 EEex_LuaObject, 116 EEex_MatchObject,
               117 EEex_Target, 118 EEex_LuaDecode) unless present, as IEX.tp2 appends them. Without them the engine
               reads EEex_LuaObject in a script as a script name and the action finds no object
"""
import os
import re
import struct
import sys

CRIT_STATS = ('IEX_CRITICAL_HIT_IMMUNITY', 'IEX_CRITICAL_HIT_BYPASS')
OBJECT_FUNCTIONS = ((115, 'EEex_LuaObject'), (116, 'EEex_MatchObject'), (117, 'EEex_Target'), (118, 'EEex_LuaDecode'))


def eff(opcode, param1=0, param2=0, timing=0, duration=0, res=b'', target=2):
    b = bytearray(0x110)
    b[0:8] = b'EFF V2.0'
    b[8:16] = b'EFF V2.0'
    struct.pack_into('<IIIiII', b, 0x10, opcode, target, 0, param1, param2, timing)
    struct.pack_into('<I', b, 0x28, duration)
    struct.pack_into('<HH', b, 0x2c, 100, 0)
    b[0x30:0x30 + len(res)] = res
    for off in (0x88, 0x8c, 0x90, 0x94):
        struct.pack_into('<i', b, off, -1)
    return bytes(b)


def feature(opcode, param1=0, param2=0, timing=1, duration=0, res=b'', target=2):
    b = bytearray(0x30)
    struct.pack_into('<HBBiiBBI', b, 0, opcode, target, 0, param1, param2, timing, 0, duration)
    b[0x12] = 100  # probability 1
    b[0x14:0x14 + len(res)] = res
    return bytes(b)


def spl(features):
    hdr = bytearray(0x72)
    hdr[0:8] = b'SPL V1  '
    struct.pack_into('<ii', hdr, 0x08, -1, -1)
    struct.pack_into('<H', hdr, 0x1c, 4)          # innate
    struct.pack_into('<I', hdr, 0x34, 1)          # level 1
    struct.pack_into('<ii', hdr, 0x50, -1, -1)
    ab = bytearray(0x28)
    ab[0] = 1                                     # standard
    struct.pack_into('<H', ab, 0x02, 4)           # location: innate
    ab[0x0c] = 1                                  # target: living actor
    ab[0x0d] = 1
    struct.pack_into('<HH', ab, 0x0e, 30, 1)      # range, level
    struct.pack_into('<HH', ab, 0x1e, len(features), 0)
    struct.pack_into('<H', ab, 0x26, 1)           # projectile: none
    struct.pack_into('<IHIHH', hdr, 0x64, 0x72, 1, 0x72 + 0x28, 0, 0)
    return bytes(hdr + ab + b''.join(features))


def itm(item_type, charges, drained, stack=1, used_up=b''):
    hdr = bytearray(0x72)
    hdr[0:8] = b'ITM V1  '
    struct.pack_into('<ii', hdr, 0x08, -1, -1)
    hdr[0x10:0x10 + len(used_up)] = used_up
    struct.pack_into('<I', hdr, 0x18, 0x4)        # droppable
    struct.pack_into('<H', hdr, 0x1c, item_type)
    struct.pack_into('<I', hdr, 0x34, 1)          # price
    struct.pack_into('<H', hdr, 0x38, stack)
    struct.pack_into('<ii', hdr, 0x50, -1, -1)
    ab = bytearray(0x38)
    ab[0] = 3                                     # magical
    ab[2] = 3                                     # location: item slot (quick item)
    ab[0x0c] = 1                                  # target: living actor
    ab[0x0d] = 1
    struct.pack_into('<H', ab, 0x0e, 30)          # range
    struct.pack_into('<HH', ab, 0x1e, 0, 0)       # no effect
    struct.pack_into('<HH', ab, 0x22, charges, drained)
    struct.pack_into('<H', ab, 0x2a, 1)           # projectile: none
    struct.pack_into('<IHIHH', hdr, 0x64, 0x72, 1, 0x72 + 0x38, 0, 0)
    return bytes(hdr + ab)


def object_ids(src):
    lines = open(src, encoding='latin-1').read().splitlines()
    text = '\n'.join(lines)
    for value, name in OBJECT_FUNCTIONS:
        if not re.search(r'\b%s\b' % name, text):
            lines.append('%d %s' % (value, name))
    return '\r\n'.join(lines) + '\r\n'


def stats_files(ids_src, xstats_src):
    """STATS.IDS and X-STATS.2DA text as the IEX installer leaves them (fresh install: no extended stat yet)."""
    lines, used = [], set()
    for line in open(ids_src, encoding='latin-1').read().splitlines():
        m = re.match(r'\s*(0x[0-9a-fA-F]+|\d+)\s+(\S+)', line)
        if m and int(m.group(1), 0) >= 203:
            continue
        if m:
            used.add(int(m.group(1), 0))
        lines.append(line)
    rows = []
    nxt = 203
    for name in CRIT_STATS:
        while nxt in used:
            nxt += 1
        lines.append('%d %s' % (nxt, name))
        used.add(nxt)
        rows.append('%s 0 1 0' % name)
    head = ['2DA V1.0', '0', '        MIN     MAX     DEFAULT']
    if xstats_src:
        keep = open(xstats_src, encoding='latin-1').read().splitlines()[:3]
        head = keep if len(keep) == 3 else head
    return '\r\n'.join(lines) + '\r\n', '\r\n'.join(head + rows) + '\r\n'


def main():
    out, ids_src = sys.argv[1], sys.argv[2]
    objects_src = sys.argv[3]
    os.makedirs(out, exist_ok=True)
    files = {
        'IXCRITS.SPL': spl([feature(402, res=b'IXCRITF')]),
        'IXHITE.EFF': eff(402, timing=1, res=b'IXHITF'),
        'IXWAND.ITM': itm(35, 5, 0),
        'IXSCRL.ITM': itm(11, 1, 1, stack=20),
    }
    for rule in range(4):
        files['IXCHG%d.ITM' % rule] = itm(35, 1, rule, used_up=b'MISC01')
    ids, xstats = stats_files(ids_src, '')
    files['OBJECT.IDS'] = object_ids(objects_src).encode('latin-1')
    files['STATS.IDS'] = ids.encode('latin-1')
    files['X-STATS.2DA'] = xstats.encode('latin-1')
    for name, data in files.items():
        with open(os.path.join(out, name), 'wb') as f:
            f.write(data)
    print('damagetest resources -> %s (%s)' % (out, ', '.join(sorted(files))))


if __name__ == '__main__':
    main()
