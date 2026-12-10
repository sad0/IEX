# Dumps the spell records of the party CREs embedded in a BALDUR.GAM (GAM V2.0) and writes each CRE to <outdir>/P<n>.cre.
#   python3 -I gam_cre.py <BALDUR.GAM> <outdir>
import os, struct, sys

gam = open(sys.argv[1], 'rb').read()
out = sys.argv[2]
os.makedirs(out, exist_ok=True)
assert gam[:8] in (b'GAME V2.0', b'GAMEV2.0') or gam[:4] == b'GAME', gam[:8]
off, cnt = struct.unpack_from('<II', gam, 0x20)
for i in range(cnt):
    rec = off + i * 0x160
    creOff, creSize = struct.unpack_from('<II', gam, rec + 4)
    cre = gam[creOff:creOff + creSize]
    open(os.path.join(out, 'P%d.cre' % i), 'wb').write(cre)
    k, kc, l, lc, m, mc = struct.unpack_from('<6I', cre, 0x2a0)
    known = []
    for j in range(kc):
        r, lv, t = struct.unpack_from('<8sHH', cre, k + 12 * j)
        known.append((t, lv, r.rstrip(b'\0').decode()))
    levels = []
    for j in range(lc):
        lv, base, count, t, start, n = struct.unpack_from('<HHHHII', cre, l + 16 * j)
        mem = []
        for q in range(n):
            r, fl = struct.unpack_from('<8sH', cre, m + 12 * (start + q))
            mem.append('%s#%d' % (r.rstrip(b'\0').decode(), fl))
        levels.append((t, lv, base, count, mem))
    extra_k = [x for x in known if (x[0] == 0 and x[1] >= 7) or (x[0] == 1 and x[1] >= 9) or (x[0] == 2 and x[1] >= 1)]
    extra_l = [x for x in levels if (x[0] == 0 and x[1] >= 7) or (x[0] == 1 and x[1] >= 9) or (x[0] == 2 and x[1] >= 1)]
    print('P%d: CRE %d bytes, %d known, %d level records, %d memorized; past the engine arrays: known %s, levels %s; '
          'level records 0-16 in engine order: %s' % (i, creSize, kc, lc, mc, extra_k, extra_l,
          [(x[0], x[1]) for x in levels[:17]] == [(0, n) for n in range(7)] + [(1, n) for n in range(9)] + [(2, 0)]))
