#!/bin/bash
# Cross-builds IEX.dll and IEXLauncher.exe from Linux with MinGW-w64 (no Windows PC, no MSVC).
#   bash tools/windows/build_mingw.sh [out dir, default build-win]
# Needs: x86_64-w64-mingw32-g++ (Ubuntu: g++-mingw-w64-x86-64-posix, Arch/CachyOS: mingw-w64-gcc) and llvm-ml
# (LLVM) for the MASM thunk. The C++ runtime is linked statically: the DLL imports KERNEL32, WS2_32 and the C runtime
# (UCRT api-ms-win-crt-* with current MinGW-w64, msvcrt with older toolchains).
# Not the MSVC build of earlier releases: test it in game before shipping.
set -eu
SRC="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="$(realpath -m "${1:-$SRC/build-win}")"
CXX="${CXX:-x86_64-w64-mingw32-g++}"
ML="${ML:-$(command -v llvm-ml || ls /usr/lib/llvm-*/bin/llvm-ml 2>/dev/null | tail -1)}"
mkdir -p "$OUT/obj"
cd "$SRC"
"$ML" -m64 -c -Fo "$OUT/obj/reg_thunk.obj" src/platform/win64/dll/reg_thunk_win64.asm >/dev/null
SOURCES="$(sed -n '/set(IEX_CORE_SOURCES/,/^)/p' CMakeLists.txt | grep -o 'src/[^ )]*\.cpp')
src/platform/win64/dll/dllmain.cpp src/platform/win64/dll/memory_win64.cpp src/platform/win64/dll/net_win64.cpp"
printf '%s\n' $SOURCES | xargs -P"$(nproc)" -I{} sh -c \
    '"$0" -std=c++17 -O2 -Isrc/core -DNOMINMAX -c "{}" -o "$1/obj/$(echo "{}" | tr / _).o"' "$CXX" "$OUT"
"$CXX" -shared -o "$OUT/IEX.dll" "$OUT"/obj/*.o "$OUT/obj/reg_thunk.obj" -static -static-libgcc -static-libstdc++ \
    -lws2_32
"$CXX" -std=c++17 -O2 -municode -mwindows -static -o "$OUT/IEXLauncher.exe" src/platform/win64/launcher/main.cpp
echo "$OUT/IEX.dll"
echo "$OUT/IEXLauncher.exe"
