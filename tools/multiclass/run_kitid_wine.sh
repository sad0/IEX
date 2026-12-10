#!/bin/bash
# Multiclass kit identity under Wine, HEADLESS: the Windows build (IEX.dll + IEXLauncher.exe) on a private copy of
# the vanilla Windows BG2EE 2.7.3 test game, same probe as run_kitid_linux.sh (probe/kitid_body.lua), own Xvfb display,
# own Wine prefix, no Wine audio driver (+ a dedicated PipeWire null sink as second guard, unloaded at the end when
# this runner loaded it).
#   bash tools/multiclass/run_kitid_wine.sh <outdir> [win build folder]
#   KID_ONLY="C Cadd"  only these cases; KID_SNEAK=1  3E sneak attack run; KID_PRE  Lua lines put before the probe
IEX_WIN_X=0 IEX_WIN_Y=0
. "$(cd "$(dirname "$0")" && pwd)/../linux/env.sh"
set -u
XD="${KID_DISPLAY:-:93}"
unset WAYLAND_DISPLAY EGL_PLATFORM
Xvfb "$XD" -screen 0 1280x1024x24 -nolisten tcp >/dev/null 2>&1 &
XVFB=$!
export DISPLAY="$XD"
sleep 1
SRC="$(cd "$(dirname "$0")/../.." && pwd)"
OUTD="$1"
BUILD="${2:-$IEX_BUILD_ROOT/win-kitid}"
BASE="${KID_WIN_BASE:-$IEX_DATA/testgame/bg2ee-2.7.3}"
COPY="$IEX_GAMES/kitid-win"
SAVE="$IEX_DOCSRC/save/000000007-Chapter 1 Start"
export WINEPREFIX="${KID_WINEPREFIX:-$IEX_DATA/wine/kitid}" WINEDEBUG=-all
export WINEDLLOVERRIDES="winepulse.drv,winealsa.drv,wineoss.drv=d;mscoree,mshtml="
trap 'wineserver -k 2>/dev/null; kill $XVFB 2>/dev/null' EXIT
NAME="Baldur's Gate II - Enhanced Edition (IEX kitid win)"
TIMEOUT="${KID_TIMEOUT:-7200}"

for f in "$BUILD/IEX.dll" "$BUILD/IEXLauncher.exe" "$BASE/chitin.key" "$SRC/weidu/IEX/multiclass/iexmulti.2da" "$SAVE/BALDUR.SAV"; do
    [ -e "$f" ] || { echo "missing: $f"; exit 1; }
done
mkdir -p "$OUTD"
SINK=iex_kitid_wine_mute
pactl list short sinks | grep -q $'\t'$SINK$'\t' || pactl load-module module-null-sink sink_name=$SINK sink_properties=device.description=IEX-kitid-wine-mute > "$OUTD/sink_module.txt"
export PULSE_SINK=$SINK
[ -d "$WINEPREFIX/drive_c" ] || { mkdir -p "$WINEPREFIX"; wineboot -i >/dev/null 2>&1; wineserver -w; }
DOCS="$WINEPREFIX/drive_c/users/$USER/Documents/$NAME"
[ -f "$COPY/chitin.key" ] || python3 -I "$SRC/tools/difftest/make_copy.py" "$BASE" "$COPY" || exit 1
cd "$COPY" || exit 1
[ -f steam_appid.txt ] && mv -f steam_appid.txt steam_appid.txt.disabled
[ -f "$WINEPREFIX/drive_c/windows/system32/OpenAL32.dll" ] || { wine oalinst.exe /s >/dev/null 2>&1; wineserver -w; }
mkdir -p override override_off
for f in override/M_*.lua; do
    case "$f" in override/M_KID.lua) ;; *) [ -f "$f" ] && mv -f "$f" override_off/ ;; esac
done
cp "$SRC/weidu/IEX/multiclass/iexmulti.2da" override/IEXMULTI.2DA
python3 -I "$SRC/tools/multiclass/probe/make_kitid_items.py" "$BASE" override || exit 1
python3 -I - "$SRC/tools/multiclass/probe/kitid_body.lua" override/M_KID.lua "${KID_ONLY:-}" "${KID_SNEAK:-}" <<'PY'
import sys, os
body = open(sys.argv[1]).read()
only = sys.argv[3].split()
pre = ("KID_ONLY = {" + ", ".join("['%s'] = true" % o for o in only) + "}\n") if only else ""
pre += "KID_SNEAK = true\n" if sys.argv[4] else ""
pre += "KID_CAST_WAIT = 18\nKID_WAIT = 3\n" + os.environ.get('KID_PRE', '') + "\n"
open(sys.argv[2], 'w').write(pre + "local src = [==========[\n" + body + "\n]==========]\n"
    "local fn, err = (loadstring or load)(src, '=kitid')\nlocal ok = fn ~= nil\n"
    "if fn then ok, err = pcall(fn) end\n"
    "if not ok and IEX_Log then pcall(IEX_Log, '[KID] load error ' .. tostring(err)) end\n")
PY
rm -f IEX.dll IEXLauncher.exe
cp "$BUILD/IEX.dll" "$BUILD/IEXLauncher.exe" .
mkdir -p IEX/engine
cp "$SRC"/lua/*.lua IEX/ && cp "$SRC"/engine/*.iexd IEX/engine/ && cp "$SRC"/ui/*.menu override/
cat >> IEX/engine/win64-bg2ee-2.7.3.iexd <<'EOF'
method CGameSprite IEX_TestKitMask fn:0x39cf10 u32
method CInfGame IEX_TestCheckItemUsable fn:0x2718b0 i32 ptr ptr ptr i32
method CGameSprite IEX_TestUpdateLuaStats fn:0x37f2e0 void
EOF
printf 'engine_name = "%s"\r\nengine_mode = 1 -- 0 = BGEE, 1 = BG2EE, 2 = IWDEE\r\n' "$NAME" > engine.lua
mkdir -p "$DOCS/save"
rm -rf "$DOCS/save/"*
cp -r "$SAVE" "$DOCS/save/000000099-KITID"
cat > "$DOCS/Baldur.lua" <<'LUA'
SetPrivateProfileString('Language','Text','en_US')
SetPrivateProfileString('Program Options','Disable Movies','1')
SetPrivateProfileString('IEX','Skip Intro Movies','1')
SetPrivateProfileString('MOVIES','BLACKPIT','1')
SetPrivateProfileString('MOVIES','INTRO15F','1')
SetPrivateProfileString('MOVIES','LOGO','1')
SetPrivateProfileString('MOVIES','INTRO','1')
SetPrivateProfileString('Game Options','Auto Pause State','0')
LUA
[ -n "${KID_SNEAK:-}" ] && echo "SetPrivateProfileString('Game Options','3E Thief Sneak Attack','1')" >> "$DOCS/Baldur.lua"
iex_guard_docs "$DOCS"
rm -f IEX/kitid_status.txt IEX/kitid_out.txt IEX.log

status() { [ -f IEX/kitid_status.txt ] && tr -d '\r' < IEX/kitid_status.txt | tail -1; }
own() { pgrep -f "Baldur.exe" | while read -r p; do
    [ "$(readlink /proc/$p/cwd 2>/dev/null)" = "$COPY" ] && echo "$p"; done; }
wine IEXLauncher.exe > game.out 2>&1 &
t0=$(date +%s); lastf=0; result=timeout; sunk=""
while [ $(( $(date +%s) - t0 )) -lt $TIMEOUT ]; do
    sleep 0.3
    pids=$(own)
    if [ -z "$pids" ] && [ $(( $(date +%s) - t0 )) -gt 40 ]; then result="exited ($(status))"; break; fi
    [ -z "$sunk" ] && [ $(( $(date +%s) - t0 )) -gt 40 ] && { pactl list sink-inputs > "$OUTD/sink_inputs.txt" 2>&1; sunk=1; }
    st=$(status)
    # the game's crash dialog (Access violation logged by IEX) never closes by itself
    [ -f IEX.log ] && grep -q "Access violation" IEX.log && { result="crashed ($(status))"; break; }
    case "$st" in
        DONE*) result=done; break ;;
        *"load error"*|"save not found"*) result="$st"; break ;;
        *"- keys")
            now=$(date +%s%N); now=$((now / 1000000))
            if [ $((now - lastf)) -ge 1200 ]; then
                for p in $pids; do for w in $(xdotool search --pid "$p" 2>/dev/null); do
                    iex_window "$w"; xdotool windowfocus "$w" 2>/dev/null; xdotool key --window "$w" F11; done; done
                lastf=$now
            fi ;;
    esac
done
ffmpeg -loglevel error -y -f x11grab -video_size 1280x1024 -i "$XD" -frames:v 1 "$OUTD/last.png" 2>/dev/null
for p in $(own); do kill "$p" 2>/dev/null; done; sleep 2; for p in $(own); do kill -9 "$p" 2>/dev/null; done
{ echo "run wine (src $(git -C "$SRC" log --oneline -1 | cut -c1-60), dll $BUILD): $result, status '$(status)'"; [ -f IEX/kitid_out.txt ] && tr -d '\r' < IEX/kitid_out.txt; } > "$OUTD/result.txt"
[ -f IEX.log ] && tr -d '\r' < IEX.log > "$OUTD/IEX.log"
cp game.out "$OUTD/" 2>/dev/null
[ -s "$OUTD/sink_module.txt" ] && pactl unload-module "$(cat "$OUTD/sink_module.txt")"
echo "kitid wine : $result, status '$(status)', $(( $(date +%s) - t0 )) s -> $OUTD"
