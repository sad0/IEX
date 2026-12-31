#!/usr/bin/env python3
"""Checks the timer formulas against every B| line of the given probe outputs (lines.txt):
modal % = (99 - timer) / 99, contingency % = (100 - timer) / 100, cast % = (counter + 1) / 100 (0 when -1).
    python3 -I check_timers.py <lines.txt>..."""
import re
import sys

bad = total = 0
for path in sys.argv[1:]:
    for line in open(path, errors='replace'):
        if line.startswith('B|cast2'):
            for c, v in re.findall(r':(-?\d+)/([\d.]+)', line):
                c, v = int(c), float(v)
                want = 0 if c < 0 else (min(c, 99) + 1) / 100
                total += 1
                if abs(v - want) > 0.0015:
                    bad += 1
                    print('cast', path, c, v, want)
            continue
        if not line.startswith('B|'):
            continue
        f = dict(re.findall(r'(\w+)=(-?[\d.]+)', line))
        for t, pct, formula in (('GetModalTimer', 'GetModalTimerPercentage', lambda t: (99 - t) / 99),
                                ('GetContingencyTimer', 'GetContingencyTimerPercentage', lambda t: (100 - t) / 100),
                                ('GetCastTimer', 'GetCastTimerPercentage', lambda c: 0 if c < 0 else (min(c, 99) + 1) / 100)):
            if t in f and pct in f:
                total += 1
                if abs(float(f[pct]) - formula(int(f[t]))) > 0.0015:
                    bad += 1
                    print(t, path, f[t], f[pct])
print(f'{total} checks, {bad} off')
sys.exit(1 if bad else 0)
