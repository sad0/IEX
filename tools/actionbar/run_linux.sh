#!/bin/bash
# Action bar in-game test, native Linux, on its own Xvfb display (never John's screen), sound muted: private copy of
# the vanilla Linux BG2EE 2.7.3 test game with IEX files, IEXMULTI.2DA, the probe tools/actionbar/probe/ab_body.lua
# and the "Chapter 1 Start" save as "ABAR". See docs/ACTIONBAR.md.
#   bash tools/actionbar/run_linux.sh <outdir> [libiex build folder]
# AB_PROBE=<file> runs another probe body (tools/actionbar/probe/qs_body.lua: quick spells + mods' listeners for parts).
# AB_BASE / AB_COPY / AB_KEEP_MODS=1: a modded install instead (op214-uipp: Bubb's Spell Menu Extended + Infinity UI++).
. "$(cd "$(dirname "$0")" && pwd)/../linux/env.sh"
set -u
SRC="$(cd "$(dirname "$0")/../.." && pwd)"
OUTD="$1"
BUILD="${2:-$IEX_BUILD_ROOT/actionbar}"
BASE="${AB_BASE:-$IEX_DATA/testgame/bg2ee-linux-2.7.3}"
SAVE="000000007-Chapter 1 Start"
COPY="${AB_COPY:-$IEX_GAMES/actionbar}"
NAME="Baldur's Gate II - Enhanced Edition (IEX actionbar linux)"
DOCS="$HOME/.local/share/$NAME"
TIMEOUT="${AB_TIMEOUT:-600}"
XD="${AB_DISPLAY:-:96}"
export IEX_WIN_X=0 IEX_WIN_Y=0 DISPLAY="$XD"
# No sound on John's desktop: OpenAL Soft null backend, SDL dummy audio, and a muted PipeWire null sink of our own
# for anything that still opens a stream (checked with pactl during the run).
export ALSOFT_DRIVERS=null SDL_AUDIODRIVER=dummy
MUTE_SINK=iex_test_mute
if command -v pactl >/dev/null; then
    pactl list short sinks | awk '{print $2}' | grep -qx "$MUTE_SINK" || \
        pactl load-module module-null-sink sink_name=$MUTE_SINK sink_properties=device.description=IEX-test-mute >/dev/null
    pactl set-sink-mute $MUTE_SINK 1
    export PULSE_SINK=$MUTE_SINK
fi
unset WAYLAND_DISPLAY
pgrep -f "Xvfb $XD " >/dev/null || { setsid Xvfb "$XD" -screen 0 1920x1080x24 -nolisten tcp >/dev/null 2>&1 < /dev/null & sleep 2; }

for f in "$BUILD/libiex.so" "$BASE/chitin.key" "$SRC/weidu/IEX/multiclass/iexmulti.2da" "$IEX_DOCSRC/save/$SAVE/BALDUR.SAV"; do
    [ -e "$f" ] || { echo "missing: $f"; exit 1; }
done
mkdir -p "$OUTD"
[ -f "$COPY/chitin.key" ] || python3 -I "$SRC/tools/difftest/make_copy.py" "$BASE" "$COPY" || exit 1
cd "$COPY" || exit 1
[ -f steam_appid.txt ] && mv -f steam_appid.txt steam_appid.txt.disabled
mkdir -p override override_off IEX/engine
# AB_KEEP_MODS=1 keeps the base game's mods' M_*.lua (AB_BASE = a modded install, AB_COPY = its own copy folder).
[ "${AB_KEEP_MODS:-0}" = 1 ] || for f in override/M_*.lua; do
    case "$f" in override/M_AB.lua|override/M_ABX.lua) ;; *) [ -f "$f" ] && mv -f "$f" override_off/ ;; esac
done
cp "$SRC/weidu/IEX/multiclass/iexmulti.2da" override/IEXMULTI.2DA
# AB_EXTRA_LUA=<file>: a mod's Lua for this run (override/M_ABX.lua; Shadow Magic's m_c0sas1.lua with its kit IDS
# made globals the probe sets).
rm -f override/M_ABX.lua
[ -n "${AB_EXTRA_LUA:-}" ] && cp "$AB_EXTRA_LUA" override/M_ABX.lua
cp "$BUILD/libiex.so" .
cp "$SRC"/lua/*.lua IEX/ && cp "$SRC"/engine/*.iexd IEX/engine/ && cp "$SRC"/ui/*.menu override/
cp "$SRC/tools/linux/iex-launch.sh" .
python3 -I - "${AB_PROBE:-$SRC/tools/actionbar/probe/ab_body.lua}" override/M_AB.lua <<'PY'
import sys
body = open(sys.argv[1]).read()
open(sys.argv[2], 'w').write("local src = [==========[\n" + body + "\n]==========]\n"
    "local fn, err = (loadstring or load)(src, '=abar')\nlocal ok = fn ~= nil\n"
    "if fn then ok, err = pcall(fn) end\n"
    "if not ok and IEX_Log then pcall(IEX_Log, '[AB] load error ' .. tostring(err)) end\n")
PY
printf 'engine_name = "%s"\nengine_mode = 1 -- 0 = BGEE, 1 = BG2EE, 2 = IWDEE\n' "$NAME" > engine.lua
mkdir -p "$DOCS/save"
rm -rf "$DOCS/save/"*
cp -r "$IEX_DOCSRC/save/$SAVE" "$DOCS/save/000000099-ABAR"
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
rm -f IEX/abar_status.txt IEX/abar_out.txt IEX.log
status() { tail -1 IEX/abar_status.txt 2>/dev/null; }
grab() { ffmpeg -loglevel error -y -f x11grab -video_size 1920x1080 -i "$XD" -frames:v 1 "$OUTD/$1.png"; }
# Our game's own streams, if any, go to the muted sink (never touches other apps' streams).
mute_check() {
    command -v pactl >/dev/null || return
    local pids=" $PID "
    for p in $(pgrep -f "BaldursGateII" 2>/dev/null); do [ "$(readlink /proc/$p/cwd)" = "$COPY" ] && pids="$pids$p "; done
    pactl list sink-inputs 2>/dev/null | awk -v pids="$pids" '
        /^Sink Input #/ {id=substr($3,2)} /application.process.id = / {gsub(/"/,"",$3); if (index(pids, " " $3 " ")) print id}' |
    while read -r id; do pactl move-sink-input "$id" $MUTE_SINK; pactl set-sink-input-mute "$id" 1; echo "muted stream $id" >> "$OUTD/mute.txt"; done
}
export IEX_SKIP_INTRO=1
iex_guard_docs "$DOCS"; iex_exec_bit "$PWD"
setsid ./iex-launch.sh > game.out 2>&1 < /dev/null &
PID=$!
t0=$(date +%s); win=""; lastf=0; result=timeout; lastshot=""; lastkey=""
while [ $(( $(date +%s) - t0 )) -lt $TIMEOUT ]; do
    sleep 0.3
    kill -0 $PID 2>/dev/null || { result="exited ($(status))"; break; }
    mute_check
    w=$(xdotool search --pid $PID 2>/dev/null | tail -1)
    if [ -n "$w" ] && [ "$w" != "$win" ]; then win=$w; xdotool windowmove "$win" 0 0 2>/dev/null; fi
    [ -z "$win" ] && continue
    st=$(status)
    # A status other than KEY re-arms the key sender, so the same KEY status twice in a row (two steps) is sent twice.
    case "$st" in KEY*) ;; *) lastkey="" ;; esac
    case "$st" in
        DONE*) result=done; break ;;
        *"load error"*|"save not found"*) result="$st"; break ;;
        SHOT*)
            name=$(echo "$st" | awk '{print $2}')
            if [ "$name" != "$lastshot" ]; then sleep 1.5; grab "$name"; lastshot="$name"; fi ;;
        KEY*)
            k=$(echo "$st" | awk '{print $2}')
            if [ "$st" != "$lastkey" ]; then
                xdotool windowfocus "$win" 2>/dev/null; sleep 0.3
                # A modifier is held for a few frames before the key: sent in one burst, the game reads the F key
                # before it has Shift down (EEex_Key_IsDown false in the right click listener).
                case "$k" in
                    *+*) mod=${k%+*}; xdotool keydown --window "$win" "$mod"; sleep 0.3
                         xdotool key --window "$win" "${k##*+}"; sleep 0.3; xdotool keyup --window "$win" "$mod" ;;
                    *) xdotool key --window "$win" "$k" ;;
                esac
                sleep 0.8
                lastkey="$st"
            fi ;;
    esac
    case "$st" in
        *"- keys")
            now=$(date +%s%N); now=$((now / 1000000))
            if [ $((now - lastf)) -ge 1200 ]; then
                xdotool windowfocus "$win" 2>/dev/null; xdotool key --window "$win" Scroll_Lock; lastf=$now
            fi ;;
    esac
done
grab last
{ echo "sink-inputs at the end:"; pactl list short sink-inputs 2>/dev/null; } >> "$OUTD/mute.txt"
kill -- -$PID 2>/dev/null; kill $PID 2>/dev/null; sleep 1; kill -9 -- -$PID 2>/dev/null; kill -9 $PID 2>/dev/null
pgrep -f "^./BaldursGateII" -a | while read -r p c; do [ "$(readlink /proc/$p/cwd)" = "$COPY" ] && kill -9 "$p"; done
{ echo "run (src $(git -C "$SRC" log --oneline -1 | cut -c1-60), lib $BUILD): $result, status '$(status)'"; cat IEX/abar_out.txt 2>/dev/null; } > "$OUTD/result.txt"
cp IEX.log game.out "$OUTD/" 2>/dev/null
echo "actionbar : $result, status '$(status)', $(( $(date +%s) - t0 )) s -> $OUTD"
