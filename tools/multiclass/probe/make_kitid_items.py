"""Test rings of the kit identity probe (probe/kitid_body.lua): copies of a vanilla ring with only one kit usability
flag set. KTWM.ITM: not usable by the Wild Mage kit (ITM byte 0x29 = 0x80, GetNotUsableBy2 0x80000000); KTABJ.ITM: not
usable by the Abjurer kit (byte 0x2f = 0x40). And KTGNOLL.CRE, a hostile gnoll without scripts and with 30000 hit points
(it stands still and stays alive: an enemy in sight for the whole Hide test). Usage: python3 -I make_kitid_items.py <game folder> <override folder>"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'hdtiles'))
import ie_res  # noqa: E402

ie_res.TYPES['ITM'] = 0x3ed
ie_res.TYPES['CRE'] = 0x3f1
game, override = sys.argv[1:3]
base = bytearray(ie_res.Game(game).read('RING01', 'ITM'))
assert base[:8] == b'ITM V1  ' and base[0x1c] == 10
base[0x1e:0x22] = b'\0\0\0\0'          # class / alignment / race usability: usable by all
for o in (0x24, 0x26, 0x28, 0x2a, 0x2c, 0x2e, 0x30):
    base[o] = 0                         # no minimum level / scores
for name, offset, flag in (('KTWM', 0x29, 0x80), ('KTABJ', 0x2f, 0x40)):
    d = bytearray(base)
    for o in (0x29, 0x2b, 0x2d, 0x2f):
        d[o] = 0
    d[offset] = flag
    open(os.path.join(override, name + '.ITM'), 'wb').write(d)
cre = bytearray(ie_res.Game(game).read('GNOLL01', 'CRE'))
assert cre[:8] == b'CRE V1.0' and cre[0x270] == 255
for o in range(0x248, 0x270):
    cre[o] = 0                          # override / class / race / general / default scripts
cre[0x280:0x2a0] = b'KTGNOLL'.ljust(32, b'\0')  # script name, for the probe's triggers
cre[0x24:0x28] = (30000).to_bytes(2, 'little') * 2  # current / maximum hit points: the party cannot kill it
open(os.path.join(override, 'KTGNOLL.CRE'), 'wb').write(cre)
