"""Writes weidu/IEX/multiclass/iexmulti.2da: every IEX multiclass and its default class ID.

Rules (maintainer decision, 2026-12-04, docs/MULTICLASS.md):
- 2 or 3 of the 11 base classes, any mix (two classes of one AD&D 2e group are fine: fighter / paladin,
  cleric / druid, thief / bard...).
- One wizard book and one priest book per creature: a spontaneous caster cannot share its book with a class that
  memorizes. No sorcerer with mage or bard, no shaman with cleric, druid, paladin or ranger.
- The 10 vanilla multiclasses (IDs 7-10, 13-18) keep their own IDs and are not listed.
- Alignment compatibility is checked at install time against the game's ALIGNMNT.2DA (WeiDU).

157 rows for 124 free IDs. Default IDs, in this order (a released table is never renumbered):
1. the 114 rows of the first table (one class per group, 2026-12-03): IDs 22-100, 214-218, 224-253 as before;
2. the next 10 rows (canonical order): 254 and the creature IDs nothing uses (113, 114, 136, 142, 150, 176,
   211, 212, 213; tools/multiclass/scan_class_ids.py);
3. the last 33 rows: * (no default ID). A game gives such a row a free ID when it is used, taken from a row the
   game does not use, and keeps the assignment in its GLOBAL variables (lua/IEX_Multiclass.lua).

Usage: python -I gen_table.py <out.2da>
"""
import itertools
import sys

# Canonical order: the order of the sub-classes in a row (= level slots) and in the class name.
CLASSES = [
    ('FIGHTER', 2, 'warrior'), ('PALADIN', 6, 'warrior'), ('RANGER', 12, 'warrior'),
    ('CLERIC', 3, 'priest'), ('DRUID', 11, 'priest'), ('SHAMAN', 21, 'priest'),
    ('MAGE', 1, 'wizard'), ('SORCERER', 19, 'wizard'),
    ('MONK', 20, 'monk'),
    ('THIEF', 4, 'rogue'), ('BARD', 5, 'rogue'),
]
VANILLA = {frozenset(s) for s in [
    ('FIGHTER', 'MAGE'), ('FIGHTER', 'CLERIC'), ('FIGHTER', 'THIEF'), ('FIGHTER', 'MAGE', 'THIEF'),
    ('MAGE', 'THIEF'), ('CLERIC', 'MAGE'), ('CLERIC', 'THIEF'), ('FIGHTER', 'DRUID'),
    ('FIGHTER', 'MAGE', 'CLERIC'), ('CLERIC', 'RANGER')]}
BOOK_CLASH = [{'SORCERER', 'MAGE'}, {'SORCERER', 'BARD'}, {'SHAMAN', 'CLERIC'}, {'SHAMAN', 'DRUID'},
              {'SHAMAN', 'PALADIN'}, {'SHAMAN', 'RANGER'}]
RECYCLED = [113, 114, 136, 142, 150, 176, 211, 212, 213]


def first_ids():
    for i in range(22, 255):
        if 101 <= i <= 213 or 219 <= i <= 223:
            continue
        yield i


def combos(one_per_group):
    for n in (2, 3):
        for c in itertools.combinations(CLASSES, n):
            names = {x[0] for x in c}
            if one_per_group and len({x[2] for x in c}) < n:
                continue
            if any(b <= names for b in BOOK_CLASH):
                continue
            if frozenset(names) in VANILLA:
                continue
            yield c


def main():
    out = sys.argv[1]
    first = list(combos(True))
    rest = [c for c in combos(False) if c not in first]
    ids = list(first_ids())
    assert len(first) == 114 and len(ids) == 115, (len(first), len(ids))
    pool = ids[:len(first)]
    more = ids[len(first):] + RECYCLED
    rows = list(zip(pool, first)) + list(zip(more, rest)) + [('*', c) for c in rest[len(more):]]
    width = max(len('_'.join(x[0] for x in c)) for _, c in rows) + 2
    lines = ['2DA V1.0', '0', ' ' * width + 'CLASS  SUB1  SUB2  SUB3']
    for cid, c in rows:
        name = '_'.join(x[0] for x in c)
        subs = [str(x[1]) for x in c] + ['0'] * (3 - len(c))
        lines.append(name.ljust(width) + f'{cid!s:<7}' + ''.join(f'{s:<6}' for s in subs).rstrip())
    with open(out, 'w', newline='\r\n') as fh:
        fh.write('\n'.join(lines) + '\n')
    fixed = sum(1 for cid, _ in rows if cid != '*')
    print(f'{len(rows)} classes, {fixed} with a default ID, {len(rows) - fixed} assigned per game')


if __name__ == '__main__':
    main()
