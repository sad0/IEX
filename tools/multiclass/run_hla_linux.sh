#!/bin/bash
# Multikit high level ability in-game test, native Linux, on its own Xvfb display (never John's screen), sound off
# (OpenAL null backend + a dedicated PipeWire null sink, unloaded at the end only if this run loaded it): private copy
# of the vanilla Linux BG2EE 2.7.3 test game with IEX files, IEXMULTI.2DA, the probe tools/multiclass/probe/hla_body.lua
# and the "Chapter 1 Start" save as "HLATEST". See docs/MULTICLASS.md.
#   bash tools/multiclass/run_hla_linux.sh <outdir> [libiex build folder]
# Screenshots (ffmpeg x11grab of the virtual display) of each high level ability panel and record screen in <outdir>.
. "$(cd "$(dirname "$0")" && pwd)/../linux/env.sh"
set -u
SRC="$(cd "$(dirname "$0")/../.." && pwd)"
OUTD="$1"
BUILD="${2:-$IEX_BUILD_ROOT/mkhla}"
BASE="${HL_BASE:-$IEX_DATA/testgame/bg2ee-linux-2.7.3}"
SAVE="000000007-Chapter 1 Start"
COPY="$IEX_GAMES/${HL_COPY:-mkhla}"
NAME="Baldur's Gate II - Enhanced Edition (IEX mkhla linux)"
DOCS="$HOME/.local/share/$NAME"
TIMEOUT="${HL_TIMEOUT:-1800}"
XD="${HL_DISPLAY:-:87}"
export IEX_WIN_X=0 IEX_WIN_Y=0 DISPLAY="$XD"
# No sound on John's desktop: OpenAL Soft null backend (the game's audio) and SDL dummy audio.
export ALSOFT_DRIVERS=null SDL_AUDIODRIVER=dummy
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
for f in override/M_*.lua; do
    case "$f" in override/M_HL.lua) ;; *) [ -f "$f" ] && mv -f "$f" override_off/ ;; esac
done
cp "$SRC/weidu/IEX/multiclass/iexmulti.2da" override/IEXMULTI.2DA
cp "$BUILD/libiex.so" .
cp "$SRC"/lua/*.lua IEX/ && cp "$SRC"/engine/*.iexd IEX/engine/ && cp "$SRC"/ui/*.menu override/
cp "$SRC/tools/linux/iex-launch.sh" .
# HL_ONLY="M1 T0": only these cases.
# HL_MODKIT=1: a mod's kits with tables of their own (probe/make_modkit.py; use its own copy, HL_COPY=mkhla-modkit).
# HL_XP / HL_CAP: XP given and the cap expected (default 9000000 / 8000000); HL_STEP: XP given in steps.
rm -f override/KITLIST.2DA override/LUABBR.2DA override/LUXT0.2DA override/LUXF0.2DA
[ -n "${HL_MODKIT:-}" ] && { python3 -I "$SRC/tools/multiclass/probe/make_modkit.py" "$BASE" override || exit 1; }
python3 -I - "$SRC/tools/multiclass/probe/hla_body.lua" override/M_HL.lua "${HL_ONLY:-}" "${HL_XP:-}" "${HL_CAP:-}" "${HL_STEP:-}" <<'PY'
import sys
body = open(sys.argv[1]).read()
only = sys.argv[3].split()
pre = ("HL_ONLY = {" + ", ".join("['%s'] = true" % o for o in only) + "}\n") if only else ""
for name, value in (("HL_XP", sys.argv[4]), ("HL_CAP", sys.argv[5]), ("HL_STEP", sys.argv[6])):
    if value:
        pre += "%s = %d\n" % (name, int(value))
open(sys.argv[2], 'w').write(pre + "local src = [==========[\n" + body + "\n]==========]\n"
    "local fn, err = (loadstring or load)(src, '=hla')\nlocal ok = fn ~= nil\n"
    "if fn then ok, err = pcall(fn) end\n"
    "if not ok and IEX_Log then pcall(IEX_Log, '[HL] load error ' .. tostring(err)) end\n")
PY
printf 'engine_name = "%s"\nengine_mode = 1 -- 0 = BGEE, 1 = BG2EE, 2 = IWDEE\n' "$NAME" > engine.lua
mkdir -p "$DOCS/save"
rm -rf "$DOCS/save/"*
cp -r "$IEX_DOCSRC/save/$SAVE" "$DOCS/save/000000099-HLATEST"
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
rm -f IEX/hla_status.txt IEX/hla_out.txt IEX.log
status() { tail -1 IEX/hla_status.txt 2>/dev/null; }
grab() { ffmpeg -loglevel error -y -f x11grab -video_size 1920x1080 -i "$XD" -frames:v 1 "$OUTD/$1.png"; }
SINK=${HL_SINK:-iex_mkhla_mute}
: > "$OUTD/sink_module.txt"
pactl list short sinks | grep -q $'\t'$SINK$'\t' || pactl load-module module-null-sink sink_name=$SINK sink_properties=device.description=IEX-mkhla-mute > "$OUTD/sink_module.txt"
export PULSE_SINK=$SINK
export IEX_SKIP_INTRO=1
iex_guard_docs "$DOCS"; iex_exec_bit "$PWD"
setsid ./iex-launch.sh > game.out 2>&1 < /dev/null &
PID=$!
t0=$(date +%s); win=""; lastf=0; result=timeout; lastshot=""
while [ $(( $(date +%s) - t0 )) -lt $TIMEOUT ]; do
    sleep 0.3
    kill -0 $PID 2>/dev/null || { result="exited ($(status))"; break; }
    w=$(xdotool search --pid $PID 2>/dev/null | tail -1)
    if [ -n "$w" ] && [ "$w" != "$win" ]; then win=$w; xdotool windowmove "$win" 0 0 2>/dev/null; fi
    [ -z "$win" ] && continue
    st=$(status)
    case "$st" in
        DONE*) result=done; break ;;
        *"load error"*|"save not found"*) result="$st"; break ;;
        SHOT*)
            name=$(echo "$st" | awk '{print $2}')
            if [ "$name" != "$lastshot" ]; then sleep 1.5; grab "$name"; lastshot="$name"; fi ;;
    esac
    case "$st" in
        *"- keys")
            now=$(date +%s%N); now=$((now / 1000000))
            if [ $((now - lastf)) -ge 1200 ]; then
                xdotool windowfocus "$win" 2>/dev/null; xdotool key --window "$win" F11; lastf=$now
            fi ;;
    esac
done
grab last
pactl list sink-inputs > "$OUTD/sink_inputs_end.txt" 2>&1
kill -- -$PID 2>/dev/null; kill $PID 2>/dev/null; sleep 1; kill -9 -- -$PID 2>/dev/null; kill -9 $PID 2>/dev/null
pgrep -f "^./BaldursGateII" -a | while read -r p c; do [ "$(readlink /proc/$p/cwd)" = "$COPY" ] && kill -9 "$p"; done
{ echo "run (src $(git -C "$SRC" log --oneline -1 | cut -c1-60), lib $BUILD): $result, status '$(status)'"; cat IEX/hla_out.txt 2>/dev/null; } > "$OUTD/result.txt"
cp IEX.log game.out "$OUTD/" 2>/dev/null
echo "hla : $result, status '$(status)', $(( $(date +%s) - t0 )) s -> $OUTD"
[ -s "$OUTD/sink_module.txt" ] && pactl unload-module "$(cat "$OUTD/sink_module.txt")"
