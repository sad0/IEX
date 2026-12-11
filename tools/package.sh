#!/bin/sh
# Builds the installable IEX WeiDU mod folder: dist/IEX/ (tp2, Lua runtime, engine descriptions, binaries), plus the
# companion mod dist/SpellSlots/ (spell slots 51-99, install right after IEX).
# Usage: tools/package.sh <out dir>   (copy <out dir>/IEX, <out dir>/SpellSlots and the platform's setup-*.exe next
# to the game; the release zips already hold it)
# Binaries are taken from build/ (Windows, MSVC) and from the WSL build ~/iex-build (Linux) when present.
# The release zips also carry WeiDU renamed setup-IEX.exe (Windows) / setup-IEX (Linux) with its GPL v2 license
# (weidu/COPYING-WeiDU, weidu/README-WeiDU.txt). WeiDU binaries: IEX_WEIDU_WIN (Windows x64 weidu.exe) and
# IEX_WEIDU_LINUX (Linux weidu), default to the copies in IEX-data. Both must be WeiDU 251.
set -e
cd "$(dirname "$0")/.."
out="${1:-dist}"
rm -rf "$out/IEX" "$out/SpellSlots"
mkdir -p "$out/IEX/engine" "$out/IEX/bin/win64" "$out/IEX/bin/linux64"
cp weidu/IEX/IEX.tp2 VERSION "$out/IEX/"
cp -r weidu/IEX/lib weidu/IEX/alias weidu/IEX/multiclass weidu/IEX/lang "$out/IEX/"
cp lua/*.lua "$out/IEX/"
mkdir -p "$out/IEX/ui"
cp ui/*.menu "$out/IEX/ui/"
# EEex names IEX defines, for install-time function checks (tools/compat/patch_mod.py rule 7)
python -I tools/compat/api_list.py "$out/IEX/IEX_API.txt"
# What IEX provides, for mod managers (docs/MOD_SCAN_RULES.md); in the 0.3.0-0.4.3 zips (added by hand at release time), missing from 0.5.0
python -I tools/compat/scan_mods.py --api-json "$out/IEX/iex_api.json"
cp engine/*.iexd "$out/IEX/engine/"
[ -f build/IEX.dll ] && cp build/IEX.dll build/IEXLauncher.exe "$out/IEX/bin/win64/"
if [ -n "$IEX_LINUX_SO" ] && [ -f "$IEX_LINUX_SO" ]; then cp "$IEX_LINUX_SO" "$out/IEX/bin/linux64/libiex.so"; fi
cp tools/linux/iex-launch.sh "$out/IEX/bin/linux64/"
cp -r weidu/SpellSlots "$out/SpellSlots"
# Release archives, one per platform (same IEX/ layout; binaries of the other platform left out), each with WeiDU
# renamed setup-IEX(.exe): WeiDU finds IEX/IEX.tp2 from that name (tools/package_zip.py).
data="${IEX_DATA:-/mnt/e/Dev/IEX-data}"
weidu_win="${IEX_WEIDU_WIN:-$data/tools/weidu-win/weidu.exe}"
weidu_linux="${IEX_WEIDU_LINUX:-$data/mods/weidu/src/WeiDU-Linux/weidu}"
for f in "$weidu_win" "$weidu_linux"; do
    [ -f "$f" ] || { echo "WeiDU not found: $f (set IEX_WEIDU_WIN / IEX_WEIDU_LINUX)" >&2; exit 1; }
done
python -I tools/package_zip.py "$out" "$(cat VERSION)" "$weidu_win" "$weidu_linux"
echo "packaged $out/IEX and $out/SpellSlots"
