#!/bin/bash
# Options restart test (issue IEX#2) under Wine: Windows build in a headless gamescope (never on the desktop), own
# Wine prefix, no Wine audio driver, OpenAL null backend, muted PipeWire null sink. Same probe as run_linux.sh.
#   bash tools/optionstest/run_wine.sh <outdir> <tag> [src repo] [windows build folder]
. "$(cd "$(dirname "$0")" && pwd)/../linux/env.sh"
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
OUTD="$1"; TAG="$2"
SRC="${3:-$(cd "$HERE/../.." && pwd)}"
BUILD="${4:-$IEX_BUILD_ROOT/win-opts}"
BASE="$IEX_DATA/testgame/bg2ee-2.7.3"
GAME="$IEX_GAMES/optstest-win-$TAG"
TIMEOUT="${OPTT_TIMEOUT:-300}"
NAME="Baldur's Gate II - Enhanced Edition (IEX optstest $TAG wine)"
export WINEPREFIX="${IEX_WINEPREFIX:-$IEX_DATA/wine/iex}" WINEDEBUG=-all
export WINEDLLOVERRIDES="winepulse.drv,winealsa.drv,wineoss.drv=d;mscoree,mshtml="
export ALSOFT_DRIVERS=null SDL_AUDIODRIVER=dummy
DOCS="$WINEPREFIX/drive_c/users/$USER/Documents/$NAME"
PROG="$OUTD/progress.txt"
prog() { echo "$(date '+%F %T') $*" >> "$PROG"; }
command -v gamescope >/dev/null || { echo "gamescope not found"; exit 1; }
mkdir -p "$OUTD"
SINK=iex_test_mute
pactl list short sinks | awk '{print $2}' | grep -qx $SINK || pactl load-module module-null-sink sink_name=$SINK sink_properties=device.description=IEX-test-mute >/dev/null
pactl set-sink-mute $SINK 1
export PULSE_SINK=$SINK
prog "start wine tag=$TAG src=$SRC ($(git -C "$SRC" log --oneline -1 | cut -c1-60)) build=$BUILD"

python3 -I "$SRC/tools/difftest/make_copy.py" "$BASE" "$GAME" > /dev/null || { prog "copy failed"; exit 1; }
cd "$GAME" || exit 1
[ -f steam_appid.txt ] && mv -f steam_appid.txt steam_appid.txt.disabled
mkdir -p override override_off IEX/engine
for f in override/M_*.lua; do case "$f" in override/M_OPTT.lua) ;; *) [ -f "$f" ] && mv -f "$f" override_off/ ;; esac; done
rm -f IEX/*.lua
cp "$BUILD/IEX.dll" "$BUILD/IEXLauncher.exe" . && cp "$SRC"/lua/*.lua IEX/ && cp "$SRC"/engine/*.iexd IEX/engine/ && cp "$SRC"/ui/*.menu override/
python3 -I - "$HERE/probe/opt_body.lua" override/M_OPTT.lua <<'PY'
import sys
body = open(sys.argv[1]).read()
open(sys.argv[2], 'w').write("local src = [==========[\n" + body + "\n]==========]\n"
    "local fn, err = (loadstring or load)(src, '=optt')\nlocal ok = fn ~= nil\n"
    "if fn then ok, err = pcall(fn) end\n"
    "if not ok and IEX_Log then pcall(IEX_Log, '[OPTT] load error ' .. tostring(err)) end\n")
PY
rm -f EEex.ini
printf '[Attack Info Module]\r\nEnable=1\r\n\r\n[Timer Module]\r\nEnable=1\r\n\r\n[Effect Menu Module]\r\nEnable=1\r\n' > EEex.ini
printf 'engine_name = "%s"\r\nengine_mode = 1 -- 0 = BGEE, 1 = BG2EE, 2 = IWDEE\r\n' "$NAME" > engine.lua
mkdir -p "$DOCS/save"
rm -rf "${DOCS:?}/save/"*
cat > "$DOCS/Baldur.lua" <<'LUA'
SetPrivateProfileString('Language','Text','en_US')
SetPrivateProfileString('Program Options','Disable Movies','1')
SetPrivateProfileString('Program Options','Volume Master','0')
SetPrivateProfileString('IEX','Skip Intro Movies','1')
SetPrivateProfileString('MOVIES','BLACKPIT','1')
SetPrivateProfileString('MOVIES','INTRO15F','1')
SetPrivateProfileString('MOVIES','LOGO','1')
SetPrivateProfileString('MOVIES','INTRO','1')
SetPrivateProfileString('IEX','Show FPS','1')
SetPrivateProfileString('IEX','Pathfinding Redux','1')
SetPrivateProfileString('EEex','Uncap FPS Limit','60')
SetPrivateProfileString('EEex','Uncap FPS Limit Enabled','1')
SetPrivateProfileString('EEex Modules','Attack Info Open With Attack Cursor','0')
SetPrivateProfileString('EEex Modules','Attack Info Font Point','20')
SetPrivateProfileString('IEX','Options Key','93')
SetPrivateProfileString('EEex Modules','Timer Hug Portraits','1')
LUA
iex_guard_docs "$DOCS"
rm -f IEX/optt_status.txt IEX/optt_out.txt IEX.log gamescope.display
status() { [ -f IEX/optt_status.txt ] && tr -d '\r' < IEX/optt_status.txt | tail -1; }
export IEX_SKIP_INTRO=1
setsid gamescope --backend headless -W 1280 -H 720 -- \
    sh -c 'echo "$DISPLAY" > gamescope.display; unset WAYLAND_DISPLAY; wine IEXLauncher.exe; wineserver -w' > game.out 2>&1 &
PID=$!
prog "launched gamescope pid $PID"
t0=$(date +%s); lastf=0; result=timeout; laststat=""
while [ $(( $(date +%s) - t0 )) -lt $TIMEOUT ]; do
    sleep 0.5
    kill -0 $PID 2>/dev/null || { result="exited ($(status))"; break; }
    st=$(status)
    [ "$st" != "$laststat" ] && { prog "status: $st"; laststat="$st"; }
    case "$st" in
        DONE*) result=done; break ;;
        *"load error"*) result="$st"; break ;;
        *"- keys")
            now=$(date +%s)
            if [ $((now - lastf)) -ge 2 ] && [ -s gamescope.display ]; then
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
{ echo "wine run $TAG (src $(git -C "$SRC" log --oneline -1 | cut -c1-60)): $result, status '$(status)'"; echo "game audio streams: ${streams:-none}"; [ -f IEX/optt_out.txt ] && tr -d '\r' < IEX/optt_out.txt; } > "$OUTD/result.txt"
[ -f IEX.log ] && tr -d '\r' < IEX.log > "$OUTD/IEX.log"
prog "end: $result ($(( $(date +%s) - t0 )) s)"
echo "optstest wine $TAG: $result -> $OUTD"
