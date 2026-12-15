#!/bin/bash
# Options restart in-game test (issue IEX#2), native Linux, on its own Xvfb display (never John's screen), muted.
# Private copy of the vanilla Linux BG2EE 2.7.3 test game with IEX from <src repo> and <build>, EEex.ini modules on,
# non-default option values in Baldur.lua; the probe (probe/opt_body.lua) writes get() / working value per option
# once the main menu is up.
#   bash tools/optionstest/run_linux.sh <outdir> <tag> [src repo] [libiex build folder]
. "$(cd "$(dirname "$0")" && pwd)/../linux/env.sh"
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
OUTD="$1"; TAG="$2"
SRC="${3:-$(cd "$HERE/../.." && pwd)}"
BUILD="${4:-$IEX_BUILD_ROOT/opts}"
BASE="$IEX_DATA/testgame/bg2ee-linux-2.7.3"
COPY="$IEX_GAMES/optstest-$TAG"
NAME="Baldur's Gate II - Enhanced Edition (IEX optstest $TAG linux)"
DOCS="$HOME/.local/share/$NAME"
TIMEOUT="${OPTT_TIMEOUT:-300}"
XD="${OPTT_DISPLAY:-:97}"
PROG="$OUTD/progress.txt"
export IEX_WIN_X=0 IEX_WIN_Y=0 DISPLAY="$XD"
export ALSOFT_DRIVERS=null SDL_AUDIODRIVER=dummy
MUTE_SINK=iex_test_mute
if command -v pactl >/dev/null; then
    pactl list short sinks | awk '{print $2}' | grep -qx "$MUTE_SINK" || \
        pactl load-module module-null-sink sink_name=$MUTE_SINK sink_properties=device.description=IEX-test-mute >/dev/null
    pactl set-sink-mute $MUTE_SINK 1
    export PULSE_SINK=$MUTE_SINK
fi
unset WAYLAND_DISPLAY
mkdir -p "$OUTD"
prog() { echo "$(date '+%F %T') $*" >> "$PROG"; }
prog "start tag=$TAG src=$SRC ($(git -C "$SRC" log --oneline -1 | cut -c1-60)) build=$BUILD"
pgrep -f "Xvfb $XD " >/dev/null || { setsid Xvfb "$XD" -screen 0 1920x1080x24 -nolisten tcp >/dev/null 2>&1 < /dev/null & sleep 2; }

[ -f "$COPY/chitin.key" ] || python3 -I "$SRC/tools/difftest/make_copy.py" "$BASE" "$COPY" || { prog "copy failed"; exit 1; }
cd "$COPY" || exit 1
[ -f steam_appid.txt ] && mv -f steam_appid.txt steam_appid.txt.disabled
mkdir -p override override_off IEX/engine
for f in override/M_*.lua; do case "$f" in override/M_OPTT.lua) ;; *) [ -f "$f" ] && mv -f "$f" override_off/ ;; esac; done
cp "$BUILD/libiex.so" .
rm -f IEX/*.lua
cp "$SRC"/lua/*.lua IEX/ && cp "$SRC"/engine/*.iexd IEX/engine/ && cp "$SRC"/ui/*.menu override/
cp "$SRC/tools/linux/iex-launch.sh" .
python3 -I - "$HERE/probe/opt_body.lua" override/M_OPTT.lua <<'PY'
import sys
body = open(sys.argv[1]).read()
open(sys.argv[2], 'w').write("local src = [==========[\n" + body + "\n]==========]\n"
    "local fn, err = (loadstring or load)(src, '=optt')\nlocal ok = fn ~= nil\n"
    "if fn then ok, err = pcall(fn) end\n"
    "if not ok and IEX_Log then pcall(IEX_Log, '[OPTT] load error ' .. tostring(err)) end\n")
PY
rm -f EEex.ini
cat > EEex.ini <<'INI'
[Attack Info Module]
Enable=1

[Timer Module]
Enable=1

[Effect Menu Module]
Enable=1
INI
printf 'engine_name = "%s"\nengine_mode = 1 -- 0 = BGEE, 1 = BG2EE, 2 = IWDEE\n' "$NAME" > engine.lua
mkdir -p "$DOCS/save"
rm -rf "$DOCS/save/"*
cat > "$DOCS/Baldur.lua" <<'LUA'
SetPrivateProfileString('Language','Text','en_US')
SetPrivateProfileString('Program Options','Disable Movies','1')
SetPrivateProfileString('Program Options','Volume Master','0')
SetPrivateProfileString('IEX','Skip Intro Movies','1')
SetPrivateProfileString('MOVIES','BLACKPIT','1')
SetPrivateProfileString('MOVIES','INTRO15F','1')
SetPrivateProfileString('MOVIES','LOGO','1')
SetPrivateProfileString('MOVIES','INTRO','1')
LUA
[ "${OPTT_NOVALUES:-0}" = 1 ] || cat >> "$DOCS/Baldur.lua" <<'LUA'
SetPrivateProfileString('IEX','Show FPS','1')
SetPrivateProfileString('IEX','Pathfinding Redux','1')
SetPrivateProfileString('EEex','Uncap FPS Limit','60')
SetPrivateProfileString('EEex','Uncap FPS Limit Enabled','1')
SetPrivateProfileString('EEex Modules','Attack Info Open With Attack Cursor','0')
SetPrivateProfileString('EEex Modules','Attack Info Font Point','20')
SetPrivateProfileString('IEX','Options Key','93')
SetPrivateProfileString('EEex Modules','Timer Hug Portraits','1')
LUA
iex_guard_docs "$DOCS"; iex_exec_bit "$PWD"
cp "$DOCS/Baldur.lua" "$OUTD/Baldur.before.lua"
rm -f IEX/optt_status.txt IEX/optt_out.txt IEX.log
status() { tail -1 IEX/optt_status.txt 2>/dev/null; }
mute_check() {
    command -v pactl >/dev/null || return
    local pids=" $PID "
    for p in $(pgrep -f "BaldursGateII" 2>/dev/null); do [ "$(readlink /proc/$p/cwd)" = "$COPY" ] && pids="$pids$p "; done
    pactl list sink-inputs 2>/dev/null | awk -v pids="$pids" '
        /^Sink Input #/ {id=substr($3,2)} /application.process.id = / {gsub(/"/,"",$3); if (index(pids, " " $3 " ")) print id}' |
    while read -r id; do pactl move-sink-input "$id" $MUTE_SINK; pactl set-sink-input-mute "$id" 1; echo "muted stream $id" >> "$OUTD/mute.txt"; done
}
export IEX_SKIP_INTRO=1
setsid ./iex-launch.sh > game.out 2>&1 < /dev/null &
PID=$!
prog "launched pid $PID on $XD"
t0=$(date +%s); win=""; lastf=0; result=timeout; laststat=""
while [ $(( $(date +%s) - t0 )) -lt $TIMEOUT ]; do
    sleep 0.5
    kill -0 $PID 2>/dev/null || { result="exited ($(status))"; break; }
    mute_check
    st=$(status)
    [ "$st" != "$laststat" ] && { prog "status: $st"; laststat="$st"; }
    w=$(xdotool search --pid $PID 2>/dev/null | tail -1)
    [ -n "$w" ] && [ "$w" != "$win" ] && { win=$w; xdotool windowmove "$win" 0 0 2>/dev/null; }
    case "$st" in
        DONE*)
            result=done
            # OPTT_HOLD=<s>: keep the game running that long after the measure (does it survive the start?)
            for _ in $(seq 1 $((${OPTT_HOLD:-0} * 2))); do sleep 0.5; kill -0 $PID 2>/dev/null || { result="done, then exited"; break; }; done
            break ;;
        *"load error"*) result="$st"; break ;;
        *"- keys")
            # fallback tick: ScrollLock (only if the tick menu does not run)
            now=$(date +%s)
            if [ -n "$win" ] && [ $((now - lastf)) -ge 5 ]; then xdotool key --window "$win" Scroll_Lock 2>/dev/null; lastf=$now; fi ;;
    esac
done
{ echo "sink-inputs during run (game streams moved to $MUTE_SINK, if any):"; cat "$OUTD/mute.txt" 2>/dev/null; pactl list short sink-inputs 2>/dev/null; } > "$OUTD/sinks.txt"
ffmpeg -loglevel error -y -f x11grab -video_size 1920x1080 -i "$XD" -frames:v 1 "$OUTD/last.png" 2>/dev/null
kill -- -$PID 2>/dev/null; kill $PID 2>/dev/null; sleep 1; kill -9 -- -$PID 2>/dev/null; kill -9 $PID 2>/dev/null
pgrep -f "BaldursGateII" -a | while read -r p c; do [ "$(readlink /proc/$p/cwd)" = "$COPY" ] && kill -9 "$p"; done
{ echo "run $TAG (src $(git -C "$SRC" log --oneline -1 | cut -c1-60)): $result, status '$(status)'"; cat IEX/optt_out.txt 2>/dev/null; } > "$OUTD/result.txt"
cp IEX.log game.out "$OUTD/" 2>/dev/null
cp "$DOCS/Baldur.lua" "$OUTD/Baldur.after.lua"
prog "end: $result ($(( $(date +%s) - t0 )) s)"
echo "optstest $TAG: $result -> $OUTD"
