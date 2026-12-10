"""Test tables of the career probe (tools/careertest): LUABBR.2DA and LUNUMAB.2DA of a game folder with the rows a
"warlock-like" career needs (its HLA table name WARLOCK). Our own code; the game's rows are copied as they are.
Usage: python3 -I make_tables.py <game folder> <override folder>"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'hdtiles'))
import ie_res  # noqa: E402

ADD = {
    'LUABBR': ['WARLOCK                 Ma0', 'FIGHTER_WARLOCK         FM0'],
    'LUNUMAB': None,  # WARLOCK = the MAGE row's numbers
}


def main():
    game = ie_res.Game(sys.argv[1])
    for name, rows in ADD.items():
        text = game.read(name, '2DA').decode('latin-1').replace('\r\n', '\n').rstrip('\n')
        lines = text.split('\n')
        if rows is None:
            mage = next(l for l in lines if l.split() and l.split()[0].upper() == 'MAGE')
            rows = ['WARLOCK' + mage[len('MAGE'):]]
        if not any(l.split() and l.split()[0].upper() == rows[0].split()[0] for l in lines):
            lines += rows
        open(os.path.join(sys.argv[2], name + '.2DA'), 'w', newline='\r\n').write('\n'.join(lines) + '\n')


main()
