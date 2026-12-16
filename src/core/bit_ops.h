#pragma once
// LuaJIT BitOp semantics (the `bit` library mods written for EEex's LuaJIT mode call): 32-bit operations whose
// results are signed 32-bit numbers. Pure functions, shared by the Lua binding (settings.cpp) and the host test
// (tools/bittest). Behaviour follows LuaJIT's documentation and was checked against LuaJIT 2.1 itself.
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <string>

namespace iex::bitop {

// bit.tobit: the low 32 bits of the number, rounded to the nearest integer (ties to even) the way LuaJIT does it,
// by adding 2^52 + 2^51 and reading the low word of the double.
inline std::uint32_t ToBit(double n)
{
    const double t = n + 6755399441055744.0;
    std::uint64_t bits = 0;
    std::memcpy(&bits, &t, sizeof(bits));
    return static_cast<std::uint32_t>(bits);
}

inline double Signed(std::uint32_t v) { return static_cast<double>(static_cast<std::int32_t>(v)); }

inline std::uint32_t Bswap(std::uint32_t v)
{
    return (v >> 24) | ((v >> 8) & 0xff00u) | ((v << 8) & 0xff0000u) | (v << 24);
}

enum class Shift { Left, Right, Arith, Rol, Ror };

// The shift count uses its low 5 bits, as in LuaJIT.
inline std::uint32_t DoShift(Shift op, std::uint32_t v, std::uint32_t count)
{
    const unsigned n = count & 31u;
    switch (op) {
    case Shift::Left: return v << n;
    case Shift::Right: return v >> n;
    case Shift::Arith: return static_cast<std::uint32_t>(static_cast<std::int32_t>(v) >> n);
    case Shift::Rol: return n ? (v << n) | (v >> (32 - n)) : v;
    default: return n ? (v >> n) | (v << (32 - n)) : v;
    }
}

// bit.tohex(x [, n]): x as n hex digits (default 8; LuaJIT 2.1 rounds n like tobit), upper case when n is negative.
// Fewer than 8 digits keep the low ones; more than 8 pad with zeros (LuaJIT 2.1); n == 0 gives "". Capped at 255.
inline std::string ToHex(std::uint32_t v, std::int32_t n)
{
    const bool upper = n < 0;
    std::int64_t digits = n;
    if (upper)
        digits = -digits;
    if (digits == 0)
        return std::string();
    if (digits > 255)
        digits = 255;
    if (digits < 8)
        v &= (1u << (4 * digits)) - 1;
    char buf[300];
    std::snprintf(buf, sizeof(buf), upper ? "%0*X" : "%0*x", static_cast<int>(digits), static_cast<unsigned>(v));
    return buf;
}

} // namespace iex::bitop
