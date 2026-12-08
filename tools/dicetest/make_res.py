"""Test resources for tools/dicetest (extra dice, caster level by school, arcane / divine combo; our own data, written
into a test copy's override). Usage: python -I make_res.py <override dir> <stats.ids source> <object.ids source>

  IXARC.SPL / IXDIV.SPL  wizard (SPL type 1, school 6 evocation) / priest (type 2, school 1 abjuration) level 1
               spell, one ability (casting time 5, minimum level 1, no projectile), one effect: opcode 402 -> Lua
               IXSPLF, no save. The probe reads the effect's caster level and save bonus and when it arrives
  M_DCEIDS.lua DCE_IDS = { <stat name> = id } for the probe
  STATS.IDS / X-STATS.2DA  what weidu/IEX/IEX.tp2 writes (no Linux WeiDU here): the source STATS.IDS without any
               id >= 203, then the IEX stats in IEX.tp2 order from 203 (STATS below; the probe uses the same
               order), with their X-STATS.2DA rows
  OBJECT.IDS   the source OBJECT.IDS plus IEX's object functions (115-118) unless present, as IEX.tp2 appends them
Structures: SPL header / ability / feature as the engine reads them (our own reverse engineering of the game
binaries; Spell_Header_st: caster type +0x1c, school +0x25, level +0x34; sprite.h Spell_ability_st: minimum level +0x10,
casting time +0x12; Item_effect_st: saving throw +0x24, save bonus +0x28).
"""
import os
import re
import struct
import sys

# name, min, max (default 0), in weidu/IEX/IEX.tp2 order
STATS = [('IEX_CRITICAL_HIT_IMMUNITY', 0, 1), ('IEX_CRITICAL_HIT_BYPASS', 0, 1),
         ('IEX_ATTACK_ADVANTAGE', 0, 4), ('IEX_ATTACK_DISADVANTAGE', 0, 4), ('IEX_DEFENSE_DISADVANTAGE', 0, 4),
         ('IEX_SAVE_ADVANTAGE', 0, 4), ('IEX_SAVE_DISADVANTAGE', 0, 4),
         ('IEX_ATTACK_BONUS_DIE', -100, 100), ('IEX_SAVE_BONUS_DIE', -100, 100)]
STATS += [('IEX_CASTER_LEVEL_' + s, -100, 100) for s in (
    'ABJURATION', 'CONJURATION', 'DIVINATION', 'ENCHANTMENT', 'ILLUSION', 'EVOCATION', 'NECROMANCY', 'TRANSMUTATION',
    'GENERALIST', 'WILD_MAGIC')]
STATS += [('IEX_COMBO_ROUNDS', 0, 100), ('IEX_COMBO_CASTER_LEVEL', -100, 100), ('IEX_COMBO_SAVE_PENALTY', -100, 100),
          ('IEX_COMBO_CASTING_SPEED', 0, 100)]
OBJECT_FUNCTIONS = ((115, 'EEex_LuaObject'), (116, 'EEex_MatchObject'), (117, 'EEex_Target'), (118, 'EEex_LuaDecode'))


def feature(opcode, param1=0, param2=0, timing=1, duration=0, res=b'', target=2, save=0, save_mod=0):
    b = bytearray(0x30)
    struct.pack_into('<HBBiiBBI', b, 0, opcode, target, 0, param1, param2, timing, 0, duration)
    b[0x12] = 100  # probability 1
    b[0x14:0x14 + len(res)] = res
    struct.pack_into('<Ii', b, 0x24, save, save_mod)
    return bytes(b)


def spl(features, caster_type, school, casting_time):
    hdr = bytearray(0x72)
    hdr[0:8] = b'SPL V1  '
    struct.pack_into('<ii', hdr, 0x08, -1, -1)
    struct.pack_into('<H', hdr, 0x1c, caster_type)
    hdr[0x25] = school
    struct.pack_into('<I', hdr, 0x34, 1)          # level 1
    struct.pack_into('<ii', hdr, 0x50, -1, -1)
    ab = bytearray(0x28)
    ab[0] = 1                                     # standard
    struct.pack_into('<H', ab, 0x02, 4)           # location: innate (button only)
    ab[0x0c] = 1                                  # target: living actor
    ab[0x0d] = 1
    struct.pack_into('<HHH', ab, 0x0e, 30, 1, casting_time)  # range, minimum level, casting time
    struct.pack_into('<HH', ab, 0x1e, len(features), 0)
    struct.pack_into('<H', ab, 0x26, 1)           # projectile: none
    struct.pack_into('<IHIHH', hdr, 0x64, 0x72, 1, 0x72 + 0x28, 0, 0)
    return bytes(hdr + ab + b''.join(features))


def object_ids(src):
    lines = open(src, encoding='latin-1').read().splitlines()
    text = '\n'.join(lines)
    for value, name in OBJECT_FUNCTIONS:
        if not re.search(r'\b%s\b' % name, text):
            lines.append('%d %s' % (value, name))
    return '\r\n'.join(lines) + '\r\n'


def stats_files(ids_src):
    lines, used = [], set()
    for line in open(ids_src, encoding='latin-1').read().splitlines():
        m = re.match(r'\s*(0x[0-9a-fA-F]+|\d+)\s+(\S+)', line)
        if m and int(m.group(1), 0) >= 203:
            continue
        if m:
            used.add(int(m.group(1), 0))
        lines.append(line)
    rows, ids = [], {}
    nxt = 203
    for name, lo, hi in STATS:
        while nxt in used:
            nxt += 1
        lines.append('%d %s' % (nxt, name))
        used.add(nxt)
        ids[name] = nxt
        rows.append('%s %d %d 0' % (name, lo, hi))
    head = ['2DA V1.0', '0', '        MIN     MAX     DEFAULT']
    return '\r\n'.join(lines) + '\r\n', '\r\n'.join(head + rows) + '\r\n', ids


def main():
    out, ids_src, objects_src = sys.argv[1:4]
    os.makedirs(out, exist_ok=True)
    ids, xstats, idmap = stats_files(ids_src)
    files = {
        'IXARC.SPL': spl([feature(402, res=b'IXSPLF')], 1, 6, 5),
        'IXDIV.SPL': spl([feature(402, res=b'IXSPLF')], 2, 1, 5),
        'OBJECT.IDS': object_ids(objects_src).encode('latin-1'),
        'STATS.IDS': ids.encode('latin-1'),
        'X-STATS.2DA': xstats.encode('latin-1'),
    }
    for name, data in files.items():
        with open(os.path.join(out, name), 'wb') as f:
            f.write(data)
    # the probe reads the ids from here (same order as STATS)
    with open(os.path.join(out, 'M_DCEIDS.lua'), 'w') as f:
        f.write('DCE_IDS = {\n' + ''.join('  %s = %d,\n' % (n, i) for n, i in idmap.items()) + '}\n')
    print('dicetest resources -> %s (%s)' % (out, ', '.join(sorted(files) + ['M_DCEIDS.lua'])))


if __name__ == '__main__':
    main()
