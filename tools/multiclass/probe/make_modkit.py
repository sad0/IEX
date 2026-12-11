"""A mod's kits with level-up ability tables of their own, for the HLA probe (probe/hla_body.lua, HL_MODKIT=1): KITLIST
rows 42 XTHIEF (thief, KITIDS 0x402A) and 43 XFIGHTER (fighter, 0x402B) copied from SHADOWDANCER / KENSAI, LUABBR rows
XTHIEF Xt0 and XFIGHTER Xf0, new tables LUXT0.2DA (Tracking GA_SPCL922, not in LUTH0, Shadow Twin GA_SPCL936,
Evasion GA_SPCL913, Avoid Death GA_SPCL918) and LUXF0.2DA (GA_SPCL900, GA_SPCL935 Blackguard's, GA_SPCL922).
Usage: python3 -I make_modkit.py <game folder> <override folder>"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'hdtiles'))
import ie_res  # noqa: E402

game, override = sys.argv[1:3]
g = ie_res.Game(game)


def text(name):
    return g.read(name, '2DA').decode('latin-1').replace('\r', '')


kl = text('KITLIST').rstrip('\n').split('\n')
rows = {line.split()[1]: line.split() for line in kl[3:] if len(line.split()) > 2}
assert int(kl[-1].split()[0]) == 41, 'KITLIST is not the vanilla one'
for row, name, src, ids in ((42, 'XTHIEF', 'SHADOWDANCER', '0x0000402A'), (43, 'XFIGHTER', 'KENSAI', '0x0000402B')):
    p = list(rows[src])
    p[0], p[1], p[-1] = str(row), name, ids
    kl.append('  '.join(p))
open(os.path.join(override, 'KITLIST.2DA'), 'w').write('\r\n'.join(kl) + '\r\n')
lu = text('LUABBR').rstrip('\n').split('\n')
lu += ['XTHIEF                  Xt0', 'XFIGHTER                Xf0']
open(os.path.join(override, 'LUABBR.2DA'), 'w').write('\r\n'.join(lu) + '\r\n')
head = ('2DA V1.0\r\n*\r\n        ABILITY       ICON        STRREF    MIN_LEV   MAX_LEVEL  NUM_ALLOWED  PREREQUISITE '
        'EXCLUDED_BY   ALIGNMENT_RESTRICT\r\n')
for name, abilities in (('LUXT0', ('GA_SPCL922', 'GA_SPCL936', 'GA_SPCL913', 'GA_SPCL918')),
                        ('LUXF0', ('GA_SPCL900', 'GA_SPCL935', 'GA_SPCL922'))):
    body = ''.join('%-8d%-14s*           *         1         99         16           *            *             *\r\n'
                   % (i + 1, a) for i, a in enumerate(abilities))
    body += ''.join('%-8d*             *           *         *         *          *            *            *             *\r\n'
                    % i for i in range(len(abilities) + 1, 25))
    open(os.path.join(override, name + '.2DA'), 'w').write(head + body)
print('mod kits: KITLIST 42 XTHIEF, 43 XFIGHTER; LUABBR Xt0 / Xf0; LUXT0, LUXF0')
