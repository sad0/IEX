// Host test of src/core/bit_ops.h (IEX's LuaJIT `bit` library). Expected values were produced by LuaJIT 2.1
// (lupa's luajit21 runtime) with tools/bittest/gen_expected.py; regenerate with it if the cases change.
#include "bit_ops.h"

#include <cstdio>
#include <string>

using namespace iex::bitop;

static int g_fail = 0;
static void Check(bool ok, const char* what, double a, double b)
{
    if (!ok) {
        std::printf("FAIL %s (%.17g, %.17g)\n", what, a, b);
        ++g_fail;
    }
}

struct ToBitCase { double in; double out; };
static const ToBitCase kToBit[] = {
    { 0.0, 0 },
    { 1.0, 1 },
    { -1.0, -1 },
    { 1.5, 2 },
    { 2.5, 2 },
    { -1.5, -2 },
    { -2.5, -2 },
    { 0.49, 0 },
    { 2147483648.0, -2147483648 },
    { 2147483647.0, 2147483647 },
    { -2147483648.0, -2147483648 },
    { -2147483649.0, 2147483647 },
    { 4294967296.0, 0 },
    { 4294967299.0, 3 },
    { 1099511627781.0, 5 },
    { -1099511627781.0, -5 },
    { 1e+300, -2013235812 },
    { -1e+300, -2013235812 },
    { 2147483648.0, -2147483648 },
    { 4294967295.0, -1 },
    { 123456789.75, 123456790 },
    { -0.5, 0 },
    { 0.5, 0 },
    { 4503599627370496.0, 0 },
    { 9007199254740994.0, 1 },
};
struct ShiftCase { double v, n; double out[5]; };
static const ShiftCase kShift[] = {
    { 305419896.0, 4.0, { 591751040, 19088743, 19088743, 591751041, -2128394905 } },
    { -1.0, 31.0, { -2147483648, 1, -1, -1, -1 } },
    { -2147483648.0, 1.0, { 0, 1073741824, -1073741824, 1, 1073741824 } },
    { 1.0, 32.0, { 1, 1, 1, 1, 1 } },
    { 1.0, 33.0, { 2, 0, 0, 2, -2147483648 } },
    { 1.0, -1.0, { -2147483648, 0, 0, -2147483648, 2 } },
    { 4042322160.0, 12.0, { 252641280, 986895, -61681, 252645135, 252645135 } },
    { 7.0, 0.0, { 7, 7, 7, 7, 7 } },
};
struct FoldCase { double a, b; double out[3]; double bnot, bswap; };
static const FoldCase kFold[] = {
    { 4278255360.0, 267390960.0, { 251662080, -983056, -252645136 }, 16711935, 16711935 },
    { -1.0, 4294967299.0, { 3, -1, -4 }, 0, -1 },
    { 5.0, 3.0, { 1, 7, 6 }, -6, 83886080 },
    { 2147483648.0, 1.0, { 0, -2147483647, -2147483647 }, 2147483647, 128 },
};
struct HexCase { double v; int n; const char* out; };
static const HexCase kHex[] = {
    { -1.0, 8, "ffffffff" },
    { 255.0, 2, "ff" },
    { 255.0, -4, "00FF" },
    { 255.0, 0, "" },
    { 255.0, 9, "0000000ff" },
    { -1.0, 12, "0000ffffffff" },
    { 305419896.0, -8, "12345678" },
    { 1.5, 8, "00000002" },
    { 8589934593.0, 8, "00000001" },
    { 11259375.0, 3, "def" },
    { 11259375.0, -2, "EF" },
};

int main()
{
    for (const auto& c : kToBit)
        Check(Signed(ToBit(c.in)) == c.out, "tobit", c.in, c.out);
    const Shift ops[5] = { Shift::Left, Shift::Right, Shift::Arith, Shift::Rol, Shift::Ror };
    for (const auto& c : kShift)
        for (int i = 0; i < 5; ++i)
            Check(Signed(DoShift(ops[i], ToBit(c.v), ToBit(c.n))) == c.out[i], "shift", c.v, c.n);
    for (const auto& c : kFold) {
        const std::uint32_t a = ToBit(c.a), b = ToBit(c.b);
        Check(Signed(a & b) == c.out[0], "band", c.a, c.b);
        Check(Signed(a | b) == c.out[1], "bor", c.a, c.b);
        Check(Signed(a ^ b) == c.out[2], "bxor", c.a, c.b);
        Check(Signed(~a) == c.bnot, "bnot", c.a, 0);
        Check(Signed(Bswap(a)) == c.bswap, "bswap", c.a, 0);
    }
    for (const auto& c : kHex)
        Check(ToHex(ToBit(c.v), c.n) == c.out, "tohex", c.v, c.n);
    if (g_fail)
        return 1;
    std::printf("bit_ops: all cases match LuaJIT\n");
    return 0;
}
