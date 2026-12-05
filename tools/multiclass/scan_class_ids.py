"""Which creature class IDs (CLASS.IDS 101-213 by default) does a game install use? Our own code.

Usage: python3 -I scan_class_ids.py <game folder> [first last]
Reads chitin.key, the BIFFs it lists and override/ (installed mods included) and reports, per class ID:
  cre     creatures whose class (CRE +0x273) is that ID
  bcs     compiled scripts: object specifiers (4th number after "OB") and Class() triggers (0x400c, first number)
  dlg     dialog trigger / action text: Class(<object>,<ID or CLASS.IDS name>)
  eff     effects (ITM, SPL, EFF, CRE) whose param2 is 5 (CLASS.IDS target) and param1 the ID: opcodes 177, 283,
          318, 324 and others that take an IDS target
A class used by none of these can be reused for an IEX multiclass. It does not see: classes set by Lua or by scripts
that compute the number, effects whose IDS type is not param2 (SPLPROT.2DA rows), and other games or saves.
Prints one line per used ID (counts and a few resources), then the unused IDs.
"""
import os
import re
import struct
import sys
import zlib
from collections import defaultdict

T_CRE, T_BCS, T_DLG, T_ITM, T_SPL, T_EFF, T_IDS = 0x3f1, 0x3ef, 0x3f3, 0x3ed, 0x3ee, 0x3f8, 0x3f0
EXT = {'CRE': T_CRE, 'BCS': T_BCS, 'BS': T_BCS, 'DLG': T_DLG, 'ITM': T_ITM, 'SPL': T_SPL, 'EFF': T_EFF,
       'IDS': T_IDS}
CLASS_TRIGGER = 0x400c
IDS_CLASS = 5


class Finds:
    def __init__(self, first, last):
        self.first, self.last = first, last
        self.hits = defaultdict(lambda: defaultdict(set))

    def add(self, cls, kind, res):
        if self.first <= cls <= self.last:
            self.hits[cls][kind].add(res)


def read_key(game):
    data = open(os.path.join(game, 'chitin.key'), 'rb').read()
    if data[:8] != b'KEY V1  ':
        raise SystemExit('not a KEY V1 file')
    nbif, nres, obif, ores = struct.unpack_from('<IIII', data, 8)
    bifs = []
    for i in range(nbif):
        _, noff, nlen, _ = struct.unpack_from('<IIHH', data, obif + i * 12)
        bifs.append(data[noff:noff + nlen].rstrip(b'\0').decode('latin-1').replace('\\', '/'))
    res = []
    for i in range(nres):
        name, rtype, loc = struct.unpack_from('<8sHI', data, ores + i * 14)
        res.append((name.rstrip(b'\0').decode('latin-1').upper(), rtype, loc))
    return bifs, res


def find_file(game, rel):
    path = os.path.join(game, rel)
    if os.path.exists(path):
        return path
    # case-insensitive walk (Linux)
    cur = game
    for part in rel.split('/'):
        match = [e for e in os.listdir(cur) if e.lower() == part.lower()] if os.path.isdir(cur) else []
        if not match:
            return None
        cur = os.path.join(cur, match[0])
    return cur


def bif_entries(path):
    data = open(path, 'rb').read()
    if data[:8] == b'BIF V1.0':
        nlen, = struct.unpack_from('<I', data, 8)
        off = 12 + nlen
        _, clen = struct.unpack_from('<II', data, off)
        data = zlib.decompress(data[off + 8:off + 8 + clen])
    elif data[:4] == b'BIFC':
        out, pos = bytearray(), 12
        while pos < len(data):
            _, clen = struct.unpack_from('<II', data, pos)
            out += zlib.decompress(data[pos + 8:pos + 8 + clen])
            pos += 8 + clen
        data = bytes(out)
    if data[:8] != b'BIFFV1  ':
        print('skipped (unknown BIF format): %s' % path)
        return {}, b''
    nfiles, _, off = struct.unpack_from('<III', data, 8)
    files = {}
    for i in range(nfiles):
        loc, foff, size, _, _ = struct.unpack_from('<IIIHH', data, off + i * 16)
        files[loc & 0x3fff] = (foff, size)
    return files, data


def features(data, start, count, size, op_at, p1_at, p2_at):
    for i in range(count):
        o = start + i * size
        if o + max(op_at + 4, p2_at + 4) > len(data):
            return
        op = struct.unpack_from('<H' if size == 0x30 else '<I', data, o + op_at)[0]
        p1, p2 = struct.unpack_from('<i', data, o + p1_at)[0], struct.unpack_from('<I', data, o + p2_at)[0]
        yield op, p1, p2


def scan_effects(finds, name, effs):
    for op, p1, p2 in effs:
        if p2 == IDS_CLASS:
            finds.add(p1, 'eff', '%s(op%d)' % (name, op))


def scan(finds, name, rtype, data, class_names):
    try:
        if rtype == T_CRE and data[:4] == b'CRE ' and len(data) >= 0x2d0:
            finds.add(data[0x273], 'cre', name)
            off, cnt = struct.unpack_from('<II', data, 0x2c4)
            if data[0x33] == 1:
                scan_effects(finds, name, features(data, off, cnt, 0x108, 0x08, 0x14, 0x18))
            else:
                scan_effects(finds, name, features(data, off, cnt, 0x30, 0x00, 0x04, 0x08))
        elif rtype in (T_ITM, T_SPL) and len(data) > 0x72:
            aoff, acnt, foff = struct.unpack_from('<IHI', data, 0x64)
            asize = 0x38 if rtype == T_ITM else 0x28
            total = 0
            eidx, ecnt = struct.unpack_from('<HH', data, 0x6e)
            total = max(total, eidx + ecnt)
            for i in range(acnt):
                fc, fi = struct.unpack_from('<HH', data, aoff + i * asize + 0x1e)
                total = max(total, fi + fc)
            scan_effects(finds, name, features(data, foff, total, 0x30, 0x00, 0x04, 0x08))
        elif rtype == T_EFF and data[:4] == b'EFF ':
            scan_effects(finds, name, features(data, 0x08, 1, 0x108, 0x08, 0x14, 0x18))
        elif rtype == T_BCS:
            text = data.decode('latin-1')
            for m in re.finditer(r'OB\s*\n?\s*(-?\d+)\s+(-?\d+)\s+(-?\d+)\s+(-?\d+)', text):
                finds.add(int(m.group(4)), 'bcs', name)
            for m in re.finditer(r'TR\s*\n?\s*(\d+)\s+(-?\d+)', text):
                if int(m.group(1)) == CLASS_TRIGGER:
                    finds.add(int(m.group(2)), 'bcs', name)
        elif rtype == T_DLG:
            text = data.decode('latin-1')
            for m in re.finditer(r'Class\s*\([^,()]*(?:\([^()]*\))?[^,()]*,\s*([A-Za-z0-9_]+)\s*\)', text):
                v = m.group(1)
                cls = int(v) if v.isdigit() else class_names.get(v.upper())
                if cls is not None:
                    finds.add(cls, 'dlg', name)
    except (struct.error, IndexError, ValueError):
        pass


def class_ids(text):
    names = {}
    for line in text.splitlines():
        m = re.match(r'\s*(0x[0-9a-fA-F]+|\d+)\s+(\S+)', line)
        if m:
            names[m.group(2).upper()] = int(m.group(1), 0)
    return names


def main():
    game = sys.argv[1]
    first, last = (int(sys.argv[2]), int(sys.argv[3])) if len(sys.argv) > 3 else (101, 213)
    finds = Finds(first, last)
    bifs, res = read_key(game)
    override = find_file(game, 'override')
    over = {}
    if override:
        for f in os.listdir(override):
            base, _, ext = f.rpartition('.')
            if ext.upper() in EXT:
                over[(base.upper(), EXT[ext.upper()])] = os.path.join(override, f)
    class_names = {}
    if ('CLASS', T_IDS) in over:
        class_names = class_ids(open(over[('CLASS', T_IDS)], 'rb').read().decode('latin-1'))
    wanted = {t for t in EXT.values() if t != T_IDS}
    by_bif = defaultdict(list)
    for name, rtype, loc in res:
        if rtype == T_IDS and name == 'CLASS' and not class_names:
            by_bif[loc >> 20].append((name, rtype, loc))
        elif rtype in wanted and (name, rtype) not in over:
            by_bif[loc >> 20].append((name, rtype, loc))
    count = 0
    for bi, items in sorted(by_bif.items()):
        path = find_file(game, bifs[bi]) if bi < len(bifs) else None
        if not path:
            print('missing BIF: %s' % (bifs[bi] if bi < len(bifs) else bi))
            continue
        files, data = bif_entries(path)
        for name, rtype, loc in items:
            entry = files.get(loc & 0x3fff)
            if not entry:
                continue
            body = data[entry[0]:entry[0] + entry[1]]
            if rtype == T_IDS:
                class_names = class_ids(body.decode('latin-1'))
                continue
            scan(finds, name, rtype, body, class_names)
            count += 1
    for (name, rtype), path in over.items():
        if rtype != T_IDS:
            scan(finds, name, rtype, open(path, 'rb').read(), class_names)
            count += 1
    by_id = {v: k for k, v in class_names.items()}
    print('scanned %d resources (%d in override), class IDs %d-%d' % (count, len(over), first, last))
    for cls in sorted(finds.hits):
        kinds = finds.hits[cls]
        parts = ['%s %d (%s)' % (k, len(v), ', '.join(sorted(v)[:4])) for k, v in sorted(kinds.items())]
        print('USED %3d %-20s %s' % (cls, by_id.get(cls, '?'), '; '.join(parts)))
    unused = [c for c in range(first, last + 1) if c not in finds.hits]
    print('UNUSED %d: %s' % (len(unused), ' '.join('%d(%s)' % (c, by_id.get(c, '-')) for c in unused)))


if __name__ == '__main__':
    main()
