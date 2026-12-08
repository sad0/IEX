#include "reg_hook.h"

#include "log.h"
#include "platform_memory.h"

#include <cstring>

// Common thunk, one per platform (src/platform/win64/dll/reg_thunk_win64.asm, src/platform/linux64/reg_thunk_linux64.S).
extern "C" void iex_reg_thunk();

extern "C" void iex_reg_dispatch(iex::RegContext* ctx, const iex::RegHookSite* site)
{
    if (site->savedR11)
        ctx->r11 = *site->savedR11;
    site->handler(*ctx, *site);
}

namespace iex {

std::uintptr_t CallTarget(std::uintptr_t site)
{
    const auto* code = reinterpret_cast<const std::uint8_t*>(site);
    if (code[0] != 0xE8)
        return 0;
    std::int32_t rel;
    std::memcpy(&rel, code + 1, 4);
    return site + 5 + rel;
}

const RegHookSite* HookCallSiteRegs(std::uintptr_t site, RegHandler handler, void* user)
{
    const std::uintptr_t target = CallTarget(site);
    if (!target) {
        Log("Register hook: 0x%llx is not a call, skipped", static_cast<unsigned long long>(site));
        return nullptr;
    }
    // Stub near the image: the site record (never freed), then
    //   49 BB <imm64>       mov r11, record
    //   FF 25 00 00 00 00   jmp qword ptr [rip+0]
    //   <imm64>             iex_reg_thunk
    auto* record = new RegHookSite{target, handler, site, user};
    auto* stub = static_cast<std::uint8_t*>(platform::AllocExecNear(site, 24));
    if (!stub)
        return nullptr;
    const auto rec = reinterpret_cast<std::uint64_t>(record);
    const auto thunk = reinterpret_cast<std::uint64_t>(&iex_reg_thunk);
    std::uint8_t code[24] = {0x49, 0xBB};
    std::memcpy(code + 2, &rec, 8);
    code[10] = 0xFF;
    code[11] = 0x25;
    std::memcpy(code + 16, &thunk, 8);
    std::memcpy(stub, code, sizeof(code));
    const std::int64_t rel = reinterpret_cast<std::int64_t>(stub) - static_cast<std::int64_t>(site + 5);
    if (rel < INT32_MIN || rel > INT32_MAX)
        return nullptr;
    const auto rel32 = static_cast<std::int32_t>(rel);
    if (!platform::PatchCode(reinterpret_cast<void*>(site + 1), &rel32, 4))
        return nullptr;
    return record;
}

const RegHookSite* HookCodeSiteRegs(std::uintptr_t site, std::size_t size, RegHandler handler, void* user,
                                    std::uintptr_t data)
{
    if (size < 5 || size > 16)
        return nullptr;
    // Stub near the image:
    //   4C 89 1D <rel32>    mov [rip+saved], r11      (the engine's r11: the stub needs r11 for the record)
    //   49 BB <imm64>       mov r11, record
    //   FF 25 00 00 00 00   jmp qword ptr [rip+0]
    //   <imm64>             iex_reg_thunk
    //   <8 bytes>           saved r11
    auto* stub = static_cast<std::uint8_t*>(platform::AllocExecNear(site, 40));
    if (!stub)
        return nullptr;
    auto* record = new RegHookSite{data, handler, site, user, reinterpret_cast<std::uint64_t*>(stub + 31)};
    const auto rec = reinterpret_cast<std::uint64_t>(record);
    const auto thunk = reinterpret_cast<std::uint64_t>(&iex_reg_thunk);
    std::uint8_t code[39] = {0x4C, 0x89, 0x1D};
    const std::int32_t savedRel = 31 - 7;
    std::memcpy(code + 3, &savedRel, 4);
    code[7] = 0x49;
    code[8] = 0xBB;
    std::memcpy(code + 9, &rec, 8);
    code[17] = 0xFF;
    code[18] = 0x25;
    std::memcpy(code + 23, &thunk, 8);
    std::memcpy(stub, code, sizeof(code));
    const std::int64_t rel = reinterpret_cast<std::int64_t>(stub) - static_cast<std::int64_t>(site + 5);
    if (rel < INT32_MIN || rel > INT32_MAX)
        return nullptr;
    std::uint8_t patch[16];
    std::memset(patch, 0x90, sizeof(patch));
    patch[0] = 0xE8;
    const auto rel32 = static_cast<std::int32_t>(rel);
    std::memcpy(patch + 1, &rel32, 4);
    if (!platform::PatchCode(reinterpret_cast<void*>(site), patch, size))
        return nullptr;
    return record;
}

std::uint64_t CallOriginal(RegContext& ctx, const RegHookSite& site)
{
    using U = std::uint64_t;
    using Fn = U (*)(U, U, U, U, U, U, U, U, U, U, U, U);
    const auto fn = reinterpret_cast<Fn>(site.original);
    const U* s = ctx.callerStack;
#if defined(_WIN32)
    // rcx, rdx, r8, r9; stack arguments follow the 32-byte home area.
    return fn(ctx.rcx, ctx.rdx, ctx.r8, ctx.r9, s[4], s[5], s[6], s[7], s[8], s[9], 0, 0);
#else
    return fn(ctx.rdi, ctx.rsi, ctx.rdx, ctx.rcx, ctx.r8, ctx.r9, s[0], s[1], s[2], s[3], s[4], s[5]);
#endif
}

std::uint64_t* LocatePointer(RegContext& ctx, std::uint32_t location)
{
    const std::uint32_t kind = location >> 16;
    const std::uint16_t offset = static_cast<std::uint16_t>(location & 0xFFFF);
    switch (kind) {
    case 1:
        return offset < 15 ? &ctx.Reg(offset) : nullptr;
    case 2:
        return reinterpret_cast<std::uint64_t*>(ctx.rbp + static_cast<std::int16_t>(offset));
    case 3:
        return reinterpret_cast<std::uint64_t*>(ctx.CallerRsp() + offset);
    default:
        return nullptr;
    }
}

} // namespace iex
