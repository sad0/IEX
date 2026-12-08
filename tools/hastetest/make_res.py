"""Test resources for tools/hastetest (damage dice, metamagic hooks, IEX_HASTE_LEVEL; our own data, written into a
test copy's override). Usage: python -I make_res.py <override dir> <game dir> <stats.ids source> <object.ids source>

  STATS.IDS / X-STATS.2DA  what weidu/IEX/IEX.tp2 writes (no Linux WeiDU here): the dicetest stats, then the
               damage dice / metamagic / haste stats, ids from 203 in IEX.tp2 order
  OBJECT.IDS   as tools/dicetest
  IEXHASTE.2DA the IEX installer's default rows (SPCL521 1, SPWI305 1, SPRA301 1, SPWI613 2)
  SPWI305.SPL / SPWI613.SPL  stand-ins for Spell Revisions' Haste / Improved Haste: no opcode 16, one harmless
               effect (opcode 0 AC +0, 6 s) on the caster, so only IEXHASTE.2DA can give the level
  IXMARK.SPL   one opcode 402 effect (-> Lua IXMARKF) on the target: the SPLPROT test fires it with opcode 326
  SPLPROT.2DA  the game's SPLPROT.2DA (read from its BIFFs) plus one row "IEX_HASTE_LEVEL >= value"
  IXCAST.SPL   wizard spell, not castable silenced, opcode 402 (-> IXCASTF) on the caster (Silent Spell test)
  IXRANGE.SPL  range 3, opcode 402 (-> IXRANGEF) on the target creature (Distant / Reach tests)
  IXLING.SPL   the game's fireball projectile (234, an area that goes off at once), opcode 402 (-> IXLINGF) on each
               creature in the area (Lingering test), opcode 402 (-> IXLINGC) on the caster (marks the cast)
  M_HSTIDS.lua HST_IDS = { <stat> = id }, HST_SPLPROT_ROW = the new row's index, HST_ONLY = $HST_ONLY (phases)
Structures: SPL / feature layouts as tools/dicetest/make_res.py.
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', 'dicetest'))
sys.path.insert(0, os.path.join(HERE, '..', 'hdtiles'))
import make_res as dice  # noqa: E402  (tools/dicetest/make_res.py)
import ie_res  # noqa: E402  (tools/hdtiles/ie_res.py: KEY / BIFF reader)

# weidu/IEX/IEX.tp2 order, after the dicetest stats
dice.STATS += [('IEX_WEAPON_DICE_ADVANTAGE', 0, 4), ('IEX_WEAPON_DICE_DISADVANTAGE', 0, 4),
               ('IEX_DICE_REROLL_BELOW', 0, 100), ('IEX_SPELL_DICE_ADVANTAGE', 0, 4),
               ('IEX_SPELL_DICE_DISADVANTAGE', 0, 4), ('IEX_SPELL_DICE_REROLL_BELOW', 0, 100),
               ('IEX_SPELL_PENETRATION', 0, 100), ('IEX_DAMAGE_TYPE_SUBST', 0, 4), ('IEX_IGNORE_SILENCE', 0, 1),
               ('IEX_IGNORE_SPELL_FAILURE', 0, 100), ('IEX_HASTE_LEVEL', 0, 2),
               ('IEX_SPELL_RANGE_PERCENT', 0, 1000), ('IEX_SPELL_MIN_RANGE', 0, 100)]

IEXHASTE = '2DA V1.0\r\n0\r\n        LEVEL\r\nSPCL521 1\r\nSPWI305 1\r\nSPRA301 1\r\nSPWI613 2\r\n'


def self_spell(features, caster_type=1, school=8):
    return dice.spl(features, caster_type, school, 1)


def spell_with(features, target, range_, projectile, caster_type=1):
    """dice.spl with another ability target type, range and projectile (SPL ability +0x0c, +0x0e, +0x26)."""
    b = bytearray(dice.spl(features, caster_type, 8, 0))
    b[0x72 + 0x0c] = target
    b[0x72 + 0x0e:0x72 + 0x10] = range_.to_bytes(2, 'little')
    b[0x72 + 0x26:0x72 + 0x28] = projectile.to_bytes(2, 'little')
    return bytes(b)


def main():
    out, game, ids_src, objects_src = sys.argv[1:5]
    os.makedirs(out, exist_ok=True)
    ids, xstats, idmap = dice.stats_files(ids_src)
    g = ie_res.Game(game)
    splprot = g.read('SPLPROT', '2DA', override=False).decode('latin-1').splitlines()
    while splprot and not splprot[-1].strip():
        splprot.pop()
    row = len(splprot) - 3  # rows after "2DA V1.0", the default and the column names
    splprot.append('%d_IEX_HASTE_LEVEL>=n %d -1 4' % (row, idmap['IEX_HASTE_LEVEL']))
    harmless = dice.feature(0, param1=0, param2=0, timing=0, duration=6, target=1)
    files = {
        'IEXHASTE.2DA': IEXHASTE.encode('latin-1'),
        'SPWI305.SPL': self_spell([harmless]),
        'SPWI613.SPL': self_spell([harmless]),
        'IXMARK.SPL': self_spell([dice.feature(402, res=b'IXMARKF', target=1)]),
        'IXCAST.SPL': spell_with([dice.feature(402, res=b'IXCASTF', target=1)], 1, 30, 1),
        'IXRANGE.SPL': spell_with([dice.feature(402, res=b'IXRANGEF', target=2)], 1, 3, 1),
        'IXLING.SPL': spell_with([dice.feature(402, res=b'IXLINGC', target=1),
                                  dice.feature(402, res=b'IXLINGF', target=2)], 1, 40, 234),
        'SPLPROT.2DA': ('\r\n'.join(splprot) + '\r\n').encode('latin-1'),
        'OBJECT.IDS': dice.object_ids(objects_src).encode('latin-1'),
        'STATS.IDS': ids.encode('latin-1'),
        'X-STATS.2DA': xstats.encode('latin-1'),
    }
    for name, data in files.items():
        with open(os.path.join(out, name), 'wb') as f:
            f.write(data)
    with open(os.path.join(out, 'M_HSTIDS.lua'), 'w') as f:
        f.write('HST_IDS = {\n' + ''.join('  %s = %d,\n' % (n, i) for n, i in idmap.items()) + '}\n')
        f.write('HST_SPLPROT_ROW = %d\n' % row)
        f.write('HST_ONLY = %s\n' % ('"%s"' % os.environ['HST_ONLY'] if os.environ.get('HST_ONLY') else 'nil'))
    print('hastetest resources -> %s (%s), SPLPROT row %d' % (out, ', '.join(sorted(files) + ['M_HSTIDS.lua']), row))


if __name__ == '__main__':
    main()
