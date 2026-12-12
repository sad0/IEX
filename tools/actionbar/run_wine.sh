#!/bin/bash
# Action bar probes under Wine: the Windows build (IEX.dll + IEXLauncher.exe) inside a headless gamescope (never on the
# desktop), own Wine prefix, no Wine audio driver, OpenAL null backend, dedicated muted PipeWire null sink. Same probe
# protocol as tools/actionbar/run_linux.sh (ScrollLock keys, IEX/abar_status.txt); SHOT steps take no screenshot here.
#   bash tools/actionbar/run_wine.sh <outdir> [build folder]
# AB_PROBE=<file> picks the probe body (default tools/actionbar/probe/ab_body.lua).
. "$(cd "$(dirname "$0")" && pwd)/../linux/env.sh"
set -u
SRC="$(cd "$(dirname "$0")/../.." && pwd)"
OUTD="$1"
BUILD="${2:-$IEX_BUILD_ROOT/win-actionbar}"
BASE="${AB_WIN_BASE:-$IEX_DATA/testgame/bg2ee-2.7.3}"
GAME="$IEX_GAMES/actionbar-win"
SAVE="000000007-Chapter 1 Start"
TIMEOUT="${AB_TIMEOUT:-600}"
NAME="Baldur's Gate II - Enhanced Edition (IEX actionbar wine)"
export WINEPREFIX="${IEX_WINEPREFIX:-$IEX_DATA/wine/iex}" WINEDEBUG=-all
export WINEDLLOVERRIDES="winepulse.drv,winealsa.drv,wineoss.drv=d;mscoree,mshtml="
export ALSOFT_DRIVERS=null SDL_AUDIODRIVER=dummy
DOCS="$WINEPREFIX/drive_c/users/$USER/Documents/$NAME"
command -v gamescope >/dev/null || { echo "gamescope not found"; exit 1; }
[ -f "$BUILD/IEX.dll" ] || { echo "missing: $BUILD/IEX.dll"; exit 1; }
mkdir -p "$OUTD"
SINK=iex_test_mute
pactl list short sinks | awk '{print $2}' | grep -qx $SINK || pactl load-module module-null-sink sink_name=$SINK sink_properties=device.description=IEX-test-mute >/dev/null
pactl set-sink-mute $SINK 1
export PULSE_SINK=$SINK

python3 -I "$SRC/tools/difftest/make_copy.py" "$BASE" "$GAME" > /dev/null || exit 1
cd "$GAME" || exit 1
[ -f steam_appid.txt ] && mv -f steam_appid.txt steam_appid.txt.disabled
mkdir -p override override_off IEX/engine
for f in override/M_*.lua; do case "$f" in override/M_AB.lua) ;; *) [ -f "$f" ] && mv -f "$f" override_off/ ;; esac; done
cp "$BUILD/IEX.dll" "$BUILD/IEXLauncher.exe" . && cp "$SRC"/lua/*.lua IEX/ && cp "$SRC"/engine/*.iexd IEX/engine/ && cp "$SRC"/ui/*.menu override/
cp "$SRC/weidu/IEX/multiclass/iexmulti.2da" override/IEXMULTI.2DA
python3 -I - "${AB_PROBE:-$SRC/tools/actionbar/probe/ab_body.lua}" override/M_AB.lua <<'PY'
import sys
body = open(sys.argv[1]).read()
open(sys.argv[2], 'w').write("local src = [==========[\n" + body + "\n]==========]\n"
    "local fn, err = (loadstring or load)(src, '=abar')\nlocal ok = fn ~= nil\n"
    "if fn then ok, err = pcall(fn) end\n"
    "if not ok and IEX_Log then pcall(IEX_Log, '[AB] load error ' .. tostring(err)) end\n")
PY
printf 'engine_name = "%s"\r\nengine_mode = 1 -- 0 = BGEE, 1 = BG2EE, 2 = IWDEE\r\n' "$NAME" > engine.lua
mkdir -p "$DOCS/save"
rm -rf "${DOCS:?}/save/"*
cp -r "$IEX_DOCSRC/save/$SAVE" "$DOCS/save/000000099-ABAR"
cat > "$DOCS/Baldur.lua" <<LUA
SetPrivateProfileString('Language','Text','en_US')
SetPrivateProfileString('Program Options','Disable Movies','1')
SetPrivateProfileString('Program Options','Volume Master','0')
SetPrivateProfileString('IEX','Skip Intro Movies','1')
SetPrivateProfileString('MOVIES','BLACKPIT','1')
SetPrivateProfileString('MOVIES','INTRO15F','1')
SetPrivateProfileString('MOVIES','LOGO','1')
SetPrivateProfileString('MOVIES','INTRO','1')
SetPrivateProfileString('Game Options','Auto Pause State','0')
LUA
iex_guard_docs "$DOCS"
rm -f IEX/abar_status.txt IEX/abar_out.txt IEX.log gamescope.display
status() { [ -f IEX/abar_status.txt ] && tr -d '\r' < IEX/abar_status.txt | tail -1; }
export IEX_SKIP_INTRO=1
setsid gamescope --backend headless -W 1280 -H 720 -- \
    sh -c 'echo "$DISPLAY" > gamescope.display; unset WAYLAND_DISPLAY; wine IEXLauncher.exe; wineserver -w' > game.out 2>&1 &
PID=$!
t0=$(date +%s); lastf=0; result=timeout
while [ $(( $(date +%s) - t0 )) -lt $TIMEOUT ]; do
    sleep 0.3
    kill -0 $PID 2>/dev/null || { result="exited ($(status))"; break; }
    st=$(status)
    case "$st" in
        DONE*) result=done; break ;;
        *"load error"*|"save not found"*) result="$st"; break ;;
        *"- keys"|SHOT*)
            now=$(date +%s%N); now=$((now / 1000000))
            if [ $((now - lastf)) -ge 1200 ] && [ -s gamescope.display ]; then
                d=$(cat gamescope.display)
                for w in $(DISPLAY="$d" xdotool search --name "Baldur" 2>/dev/null); do DISPLAY="$d" xdotool key --window "$w" Scroll_Lock; done
                lastf=$now
            fi ;;
    esac
done
streams=$(pactl list sink-inputs 2>/dev/null | awk '/^Sink Input/{id=$3} /Sink:/{sk=$2} /application.process.binary = "Baldur.exe"/{print id" sink "sk}')
own() { pgrep -f "Baldur.exe" | while read -r p; do [ "$(readlink /proc/$p/cwd 2>/dev/null)" = "$PWD" ] && echo "$p"; done; }
for p in $(own); do kill "$p" 2>/dev/null; done
kill -- -$PID 2>/dev/null; sleep 2
for p in $(own); do kill -9 "$p" 2>/dev/null; done
kill -0 $PID 2>/dev/null && kill -9 -- -$PID 2>/dev/null
{ echo "wine run (src $(git -C "$SRC" log --oneline -1 | cut -c1-60), lib $BUILD): $result, status '$(status)'"; echo "game audio streams: ${streams:-none}"; [ -f IEX/abar_out.txt ] && tr -d '\r' < IEX/abar_out.txt; } > "$OUTD/result.txt"
[ -f IEX.log ] && tr -d '\r' < IEX.log > "$OUTD/IEX.log"
echo "actionbar wine: $result, $(( $(date +%s) - t0 )) s -> $OUTD"
