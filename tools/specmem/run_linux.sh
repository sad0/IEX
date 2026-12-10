#!/bin/bash
# Specialist memorize chargen test, native Linux, on its own Xvfb display (never John's screen), sound muted: private
# copy of the vanilla Linux BG2EE 2.7.3 test game with IEX files, IEXMULTI.2DA and the probe
# tools/specmem/probe/sm_body.lua. New Game (ToB by default), chargen up to the first wizard memorize panel.
#   bash tools/specmem/run_linux.sh <case> <outdir> [libiex build folder]
# Cases (gnome = race 6; classes mage 1, cleric 3, thief 4; KITLIST rows: Illusionist 26, Talos 19, Shadowdancer 33):
#   cmt          gnome Cleric/Mage/Thief, mage Illusionist (the only gnome mage kit), no other kit
#   cmt-shadow   the same with the thief's Shadowdancer kit (KITLIST UNUSABLE 0x4000)
#   cmt-talos    the same with the cleric's Talos kit
#   cmt-tempus   the same with the cleric of Tempus kit (OHTEMPUS, UNUSABLE 0x4000)
#   mage         control: gnome single-class mage (Illusionist)
#   cm-shadow    control-ish: gnome Mage/Thief (vanilla multiclass 13), Illusionist + Shadowdancer
#   cmt-wm       human Cleric/Mage/Thief (IEX races option 1: the vanilla rule allows gnomes only), Wild Mage +
#                cleric of Tempus + Shadowdancer: any spell (no school), Done clickable, wild mage caster level kept
#   wm           control: human single-class Wild Mage, same checks
# SM_COPY / SM_SINK / SM_DISPLAY: another game copy, null sink, Xvfb display (parallel runs).
. "$(cd "$(dirname "$0")" && pwd)/../linux/env.sh"
set -u
SRC="$(cd "$(dirname "$0")/../.." && pwd)"
CASE="$1"; OUTD="$2"
BUILD="${3:-$IEX_BUILD_ROOT/specmem}"
BASE="${SM_BASE:-$IEX_DATA/testgame/bg2ee-linux-2.7.3}"
COPY="${SM_COPY:-$IEX_GAMES/specmem}"
NAME="Baldur's Gate II - Enhanced Edition (IEX specmem linux)"
DOCS="$HOME/.local/share/$NAME"
TIMEOUT="${SM_TIMEOUT:-400}"
XD="${SM_DISPLAY:-:94}"
SOA="${SM_SOA:-false}"   # false = Throne of Bhaal new game (John's case), true = Shadows of Amn
RACE=6; WILD=false
case "$CASE" in
    cmt)        CLS="1, 3, 4"; KITS="[1] = 26" ;;
    cmt-shadow) CLS="1, 3, 4"; KITS="[1] = 26, [4] = 33" ;;
    cmt-talos)  CLS="1, 3, 4"; KITS="[1] = 26, [3] = 19" ;;
    cmt-tempus) CLS="1, 3, 4"; KITS="[1] = 26, [3] = 41" ;;
    mage)       CLS="1";       KITS="[1] = 26" ;;
    cm-shadow)  CLS="1, 4";    KITS="[1] = 26, [4] = 33" ;;
    cmt-wm)     CLS="1, 3, 4"; KITS="[1] = 30, [3] = 41, [4] = 33"; RACE=1; WILD=true ;;
    wm)         CLS="1";       KITS="[1] = 30"; RACE=1; WILD=true ;;
    *) echo "case: see the header"; exit 1 ;;
esac
export IEX_WIN_X=0 IEX_WIN_Y=0 DISPLAY="$XD"
export ALSOFT_DRIVERS=null SDL_AUDIODRIVER=dummy
MUTE_SINK="${SM_SINK:-iex_test_mute}"
if command -v pactl >/dev/null; then
    pactl list short sinks | awk '{print $2}' | grep -qx "$MUTE_SINK" || \
        pactl load-module module-null-sink sink_name=$MUTE_SINK sink_properties=device.description=IEX-test-mute >/dev/null
    pactl set-sink-mute $MUTE_SINK 1
    export PULSE_SINK=$MUTE_SINK
fi
unset WAYLAND_DISPLAY
pgrep -f "Xvfb $XD " >/dev/null || { setsid Xvfb "$XD" -screen 0 1920x1080x24 -nolisten tcp >/dev/null 2>&1 < /dev/null & sleep 2; }
for f in "$BUILD/libiex.so" "$BASE/chitin.key" "$SRC/weidu/IEX/multiclass/iexmulti.2da"; do
    [ -e "$f" ] || { echo "missing: $f"; exit 1; }
done
mkdir -p "$OUTD"
[ -f "$COPY/chitin.key" ] || python3 -I "$SRC/tools/difftest/make_copy.py" "$BASE" "$COPY" || exit 1
cd "$COPY" || exit 1
[ -f steam_appid.txt ] && mv -f steam_appid.txt steam_appid.txt.disabled
mkdir -p override override_off IEX/engine
for f in override/M_*.lua; do
    case "$f" in override/M_SM.lua) ;; *) [ -f "$f" ] && mv -f "$f" override_off/ ;; esac
done
cp "$SRC/weidu/IEX/multiclass/iexmulti.2da" override/IEXMULTI.2DA
cp "$BUILD/libiex.so" .
cp "$SRC"/lua/*.lua IEX/ && cp "$SRC"/engine/*.iexd IEX/engine/ && cp "$SRC"/ui/*.menu override/
cp "$SRC/tools/linux/iex-launch.sh" .
python3 -I - "$SRC/tools/specmem/probe/sm_body.lua" override/M_SM.lua "$CASE" "$CLS" "$KITS" "$SOA" "$RACE" "$WILD" <<'PY'
import sys
body = open(sys.argv[1]).read()
head = "SM_LABEL = '%s'\nSM_CLASSES = { %s }\nSM_KITS = { %s }\nSM_SOA = %s\nSM_RACE = %s\nSM_WILD = %s\n" % tuple(sys.argv[3:9])
open(sys.argv[2], 'w').write(head + "local src = [==========[\n" + body + "\n]==========]\n"
    "local fn, err = (loadstring or load)(src, '=sm')\nlocal ok = fn ~= nil\n"
    "if fn then ok, err = pcall(fn) end\n"
    "if not ok and IEX_Log then pcall(IEX_Log, '[SM] load error ' .. tostring(err)) end\n")
PY
printf 'engine_name = "%s"\nengine_mode = 1 -- 0 = BGEE, 1 = BG2EE, 2 = IWDEE\n' "$NAME" > engine.lua
mkdir -p "$DOCS"
cat > "$DOCS/Baldur.lua" <<'LUA'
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
rm -f IEX/sm_status.txt IEX/sm_out.txt IEX.log
status() { tail -1 IEX/sm_status.txt 2>/dev/null; }
grab() { ffmpeg -loglevel error -y -f x11grab -video_size 1920x1080 -i "$XD" -frames:v 1 "$OUTD/$CASE-$1.png"; }
mute_check() {
    command -v pactl >/dev/null || return
    pactl list sink-inputs 2>/dev/null | awk -v pid="$PID" '
        /^Sink Input #/ {id=substr($3,2)} /application.process.id = / {gsub(/"/,"",$3); if ($3 == pid) print id}' |
    while read -r id; do pactl move-sink-input "$id" $MUTE_SINK; pactl set-sink-input-mute "$id" 1; echo "muted stream $id" >> "$OUTD/mute.txt"; done
}
export IEX_SKIP_INTRO=1
iex_guard_docs "$DOCS"; iex_exec_bit "$PWD"
setsid ./iex-launch.sh > game.out 2>&1 < /dev/null &
PID=$!
t0=$(date +%s); win=""; lastf=0; result=timeout
while [ $(( $(date +%s) - t0 )) -lt $TIMEOUT ]; do
    sleep 0.3
    kill -0 $PID 2>/dev/null || { result="exited ($(status))"; break; }
    mute_check
    w=$(xdotool search --pid $PID 2>/dev/null | tail -1)
    if [ -n "$w" ] && [ "$w" != "$win" ]; then win=$w; xdotool windowmove "$win" 0 0 2>/dev/null; fi
    [ -z "$win" ] && continue
    st=$(status)
    case "$st" in
        DONE*) result=done; break ;;
        *"load error"*) result="$st"; break ;;
        *"- keys")
            now=$(date +%s%N); now=$((now / 1000000))
            if [ $((now - lastf)) -ge 1000 ]; then xdotool key --window "$win" Scroll_Lock; lastf=$now; fi ;;
    esac
done
grab last
{ echo "sink-inputs at the end:"; pactl list short sink-inputs 2>/dev/null; } >> "$OUTD/mute.txt"
kill -- -$PID 2>/dev/null; kill $PID 2>/dev/null; sleep 1; kill -9 -- -$PID 2>/dev/null; kill -9 $PID 2>/dev/null
pgrep -f "^./BaldursGateII" -a | while read -r p c; do [ "$(readlink /proc/$p/cwd)" = "$COPY" ] && kill -9 "$p"; done
{ echo "run $CASE (src $(git -C "$SRC" log --oneline -1 | cut -c1-60), lib $BUILD): $result, status '$(status)'"; cat IEX/sm_out.txt 2>/dev/null; } > "$OUTD/$CASE.txt"
cp IEX.log "$OUTD/$CASE.IEX.log" 2>/dev/null
echo "specmem $CASE : $result, status '$(status)', $(( $(date +%s) - t0 )) s -> $OUTD/$CASE.txt"
