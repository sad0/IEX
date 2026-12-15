"""Writes the marker spell of the opcode 407 test: <out>/IEXT407M.SPL, one ability whose only effect is a portrait
icon (opcode 142) on the target for 600 seconds. The probe finds that effect (m_sourceRes IEXT407M) to tell that a
407 cast happened. Our own file, written from the IESDP SPL V1 / feature block layout.
Usage: python3 -I make_spl.py <override dir>
"""
import os
import struct
import sys

out = sys.argv[1]
header = bytearray(0x72)
header[0:8] = b'SPL V1  '
struct.pack_into('<ii', header, 0x08, -1, -1)
struct.pack_into('<H', header, 0x1c, 1)          # wizard spell
struct.pack_into('<I', header, 0x34, 1)          # level 1
struct.pack_into('<i', header, 0x50, -1)
struct.pack_into('<i', header, 0x54, -1)
struct.pack_into('<IHIHH', header, 0x64, 0x72, 1, 0x72 + 0x28, 0, 0)
ability = bytearray(0x28)
ability[0] = 1                                   # standard
ability[0x0c] = 5                                # target: caster
struct.pack_into('<H', ability, 0x10, 1)         # minimum level
struct.pack_into('<HH', ability, 0x1e, 1, 0)     # 1 effect, first one
struct.pack_into('<H', ability, 0x26, 1)         # projectile: none
effect = bytearray(0x30)
struct.pack_into('<HBBII', effect, 0, 142, 1, 0, 0, 17)  # portrait icon 17, on the target
effect[0x0c] = 0                                 # timing: duration
struct.pack_into('<I', effect, 0x0e, 600)
effect[0x12] = 100                               # probability 0..100
os.makedirs(out, exist_ok=True)
with open(os.path.join(out, 'IEXT407M.SPL'), 'wb') as f:
    f.write(bytes(header) + bytes(ability) + bytes(effect))

# Opcode 319 test items (EEex 1.3.1 powers 2 / 3, docs/EEEX_OPCODE_PARITY.md): amulets with one equipped opcode 319
# effect, parameter 2 = SPLPROT.2DA row (5 = GENERAL=HUMANOID, 6 = GENERAL!=HUMANOID), parameter 1 = -1 (the row's
# own value). IEXT319A: power 2, row 5 (a human may not use it); IEXT319B: power 3, row 5 (a human may);
# IEXT319C: power 3, row 6 (a human may not). A and B have a description line (strref 1). ITM V1 layout from the IESDP.
def write_item(name, power, row, line=0):
    item = bytearray(0x72)
    item[0:8] = b'ITM V1  '
    struct.pack_into('<ii', item, 0x08, -1, -1)
    struct.pack_into('<H', item, 0x1c, 1)            # amulet
    struct.pack_into('<H', item, 0x38, 1)            # stack 1
    struct.pack_into('<ii', item, 0x50, -1, -1)
    struct.pack_into('<IHIHH', item, 0x64, 0x72, 0, 0x72, 0, 1)  # no ability, 1 equipped effect
    effect = bytearray(0x30)
    struct.pack_into('<HBBiI', effect, 0, 319, 1, power, -1, row)
    struct.pack_into('<i', effect, 0x2c, line)       # special: description line strref (0 = none)
    effect[0x0c] = 2                                 # while equipped
    effect[0x12] = 100
    with open(os.path.join(out, name + '.ITM'), 'wb') as f:
        f.write(bytes(item) + bytes(effect))


write_item('IEXT319A', 2, 5, 1)
write_item('IEXT319B', 3, 5, 1)
write_item('IEXT319C', 3, 6)


# Opcode 248 / 249 test EFFs (EFF V2 from the IESDP): a portrait icon (opcode 142) for 30 seconds, parameter 2 tells
# them apart on the target: IEXT248 81, IEXT249 82, IEXT24X 83 (control, applied without special bit 0).
def write_eff(name, icon):
    eff = bytearray(0x110)
    eff[0:8] = b'EFF V2.0'
    eff[8:16] = b'EFF V2.0'
    struct.pack_into('<IIIiI', eff, 0x10, 142, 2, 0, 0, icon)
    struct.pack_into('<II', eff, 0x24, 0, 30)        # timing: duration, 30 s
    struct.pack_into('<HH', eff, 0x2c, 100, 0)        # probability 100..0
    struct.pack_into('<ii', eff, 0x80, -1, -1)       # source x, y
    struct.pack_into('<ii', eff, 0x88, -1, -1)       # target x, y
    with open(os.path.join(out, name + '.EFF'), 'wb') as f:
        f.write(bytes(eff))


write_eff('IEXT248', 81)
write_eff('IEXT249', 82)
write_eff('IEXT24X', 83)

# Opcode 342 mode 5 test bitmap: an 8-bit 102 x 11 BMP (RNDBASE size) whose every pixel is 15, the "end of round"
# frame type: a creature using it never reaches an attack frame.
w, h = 102, 11
row = (w + 3) & ~3
pixels = bytes([15] * w + [0] * (row - w)) * h
palette = b''.join(bytes([i, i, i, 0]) for i in range(256))
info = struct.pack('<IiiHHIIiiII', 40, w, h, 1, 8, 0, len(pixels), 0, 0, 256, 0)
offset = 14 + len(info) + len(palette)
with open(os.path.join(out, 'IEXT342.BMP'), 'wb') as f:
    f.write(b'BM' + struct.pack('<IHHI', offset + len(pixels), 0, 0, offset) + info + palette + pixels)
