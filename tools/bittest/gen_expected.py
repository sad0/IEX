#!/usr/bin/env python3
# Writes tools/bittest/bit_ops_test.cpp with expected values computed by real LuaJIT 2.1 (pip install lupa).
import os
from lupa import luajit21

L = luajit21.LuaRuntime()
ev = L.eval

nums = ['0', '1', '-1', '1.5', '2.5', '-1.5', '-2.5', '0.49', '2^31', '2^31-1', '-2^31', '-2^31-1', '2^32', '2^32+3',
        '2^40+5', '-2^40-5', '1e300', '-1e300', '0x80000000', '0xFFFFFFFF', '123456789.75', '-0.5', '0.5', '2^52',
        '2^53+2']
tobit = "\n".join(f'    {{ {float(ev(x))!r}, {int(ev("bit.tobit(" + x + ")"))} }},' for x in nums)
sh = []
for a, b in [('0x12345678', '4'), ('-1', '31'), ('-2^31', '1'), ('1', '32'), ('1', '33'), ('1', '-1'),
             ('0xF0F0F0F0', '12'), ('7', '0')]:
    r = [int(ev(f'bit.{f}({a},{b})')) for f in ['lshift', 'rshift', 'arshift', 'rol', 'ror']]
    sh.append(f'    {{ {float(ev(a))!r}, {float(ev(b))!r}, {{ {", ".join(map(str, r))} }} }},')
fo = []
for a, b in [('0xFF00FF00', '0x0FF00FF0'), ('-1', '2^32+3'), ('5', '3'), ('0x80000000', '1')]:
    r = [int(ev(f'bit.{f}({a},{b})')) for f in ['band', 'bor', 'bxor']]
    fo.append(f'    {{ {float(ev(a))!r}, {float(ev(b))!r}, {{ {", ".join(map(str, r))} }}, '
              f'{int(ev(f"bit.bnot({a})"))}, {int(ev(f"bit.bswap({a})"))} }},')
hx = []
for a, n in [('-1', None), ('255', '2'), ('255', '-4'), ('255', '0'), ('255', '9'), ('-1', '12'), ('0x12345678', '-8'),
             ('1.5', None), ('2^33+1', None), ('0xABCDEF', '2.7'), ('0xABCDEF', '-1.5')]:
    e = f'bit.tohex({a})' if n is None else f'bit.tohex({a},{n})'
    nn = 8 if n is None else int(ev(f'bit.tobit({n})'))
    hx.append(f'    {{ {float(ev(a))!r}, {nn}, "{ev(e)}" }},')
nl = "\n"
src = f'''// Host test of src/core/bit_ops.h (IEX's LuaJIT `bit` library). Expected values were produced by LuaJIT 2.1
// (lupa's luajit21 runtime) with tools/bittest/gen_expected.py; regenerate with it if the cases change.
#include "bit_ops.h"

#include <cstdio>
#include <string>

using namespace iex::bitop;

static int g_fail = 0;
static void Check(bool ok, const char* what, double a, double b)
{{
    if (!ok) {{
        std::printf("FAIL %s (%.17g, %.17g)\\n", what, a, b);
        ++g_fail;
    }}
}}

struct ToBitCase {{ double in; double out; }};
static const ToBitCase kToBit[] = {{
{tobit}
}};
struct ShiftCase {{ double v, n; double out[5]; }};
static const ShiftCase kShift[] = {{
{nl.join(sh)}
}};
struct FoldCase {{ double a, b; double out[3]; double bnot, bswap; }};
static const FoldCase kFold[] = {{
{nl.join(fo)}
}};
struct HexCase {{ double v; int n; const char* out; }};
static const HexCase kHex[] = {{
{nl.join(hx)}
}};

int main()
{{
    for (const auto& c : kToBit)
        Check(Signed(ToBit(c.in)) == c.out, "tobit", c.in, c.out);
    const Shift ops[5] = {{ Shift::Left, Shift::Right, Shift::Arith, Shift::Rol, Shift::Ror }};
    for (const auto& c : kShift)
        for (int i = 0; i < 5; ++i)
            Check(Signed(DoShift(ops[i], ToBit(c.v), ToBit(c.n))) == c.out[i], "shift", c.v, c.n);
    for (const auto& c : kFold) {{
        const std::uint32_t a = ToBit(c.a), b = ToBit(c.b);
        Check(Signed(a & b) == c.out[0], "band", c.a, c.b);
        Check(Signed(a | b) == c.out[1], "bor", c.a, c.b);
        Check(Signed(a ^ b) == c.out[2], "bxor", c.a, c.b);
        Check(Signed(~a) == c.bnot, "bnot", c.a, 0);
        Check(Signed(Bswap(a)) == c.bswap, "bswap", c.a, 0);
    }}
    for (const auto& c : kHex)
        Check(ToHex(ToBit(c.v), c.n) == c.out, "tohex", c.v, c.n);
    if (g_fail)
        return 1;
    std::printf("bit_ops: all cases match LuaJIT\\n");
    return 0;
}}
'''
with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'bit_ops_test.cpp'), 'w') as f:
    f.write(src)
