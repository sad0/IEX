#!/bin/bash
# Skills and Abilities bard thief skills (#12) probe (tools/safeats/probe/sk_body.lua, docs/SA_SKILLS.md) on an ALREADY
# MODDED private Linux copy (IEX #0 #4 #6 + S&A #12 #500 by their WeiDU installers), native Linux, on its own Xvfb
# display (never John's screen), sound off (OpenAL null backend + a dedicated PipeWire null sink).
#   SK_MODE=on|off|reload bash tools/safeats/run_saskills_linux.sh <game copy> <outdir> [libiex.so]
#   on      as installed (M_MOTHI9.lua + M_MOTHI1.lua): saBardSkillPoints / fullThieving; writes quick save 9
#   off     both files moved to override_off/ for the run, put back after it (engine behaviour, control)
#   reload  loads the quick save of the 'on' run (SK_EXPECT: the probe's SAVED line) and checks the bard
# libiex.so given: copied into the copy first. Screenshots (ffmpeg x11grab) in <outdir>.
. "$(cd "$(dirname "$0")" && pwd)/../linux/env.sh"
set -u
SRC="$(cd "$(dirname "$0")/../.." && pwd)"
COPY="$(realpath "${1:?game copy}")"
OUTD="${2:?outdir}"
LIB="${3:-}"
MODE="${SK_MODE:-on}"
SAVE="000000007-Chapter 1 Start"
TIMEOUT="${SK_TIMEOUT:-900}"
XD="${SK_DISPLAY:-:86}"
export IEX_WIN_X=0 IEX_WIN_Y=0 DISPLAY="$XD"
export ALSOFT_DRIVERS=null SDL_AUDIODRIVER=dummy
unset WAYLAND_DISPLAY
case "$COPY" in "$(realpath "$IEX_GAMES")"/*) ;; *) echo "not a private test copy under $IEX_GAMES: $COPY"; exit 1 ;; esac
NAME="$(sed -n 's/^engine_name *= *"\(.*\)".*/\1/p' "$COPY/engine.lua")"
[ -n "$NAME" ] || { echo "no engine_name in $COPY/engine.lua"; exit 1; }
DOCS="$HOME/.local/share/$NAME"
pgrep -f "Xvfb $XD " >/dev/null || { setsid Xvfb "$XD" -screen 0 1920x1080x24 -nolisten tcp >/dev/null 2>&1 < /dev/null & sleep 2; }
mkdir -p "$OUTD"
cd "$COPY" || exit 1
[ -f steam_appid.txt ] && mv -f steam_appid.txt steam_appid.txt.disabled
[ -n "$LIB" ] && cp "$LIB" libiex.so
cp "$SRC"/lua/*.lua IEX/ && cp "$SRC"/engine/*.iexd IEX/engine/
# probe
python3 -I - "$SRC/tools/safeats/probe/sk_body.lua" override/M_SKP.lua "$MODE" "${SK_EXPECT:-}" "${SK_ONLY:-}" <<'PY'
import sys
body = open(sys.argv[1]).read()
import os
pre = "SK_MODE = '%s'\n" % sys.argv[3] + os.environ.get('SK_PRE', '') + "\n"
if sys.argv[4]:
    pre += "SK_EXPECT = [==[%s]==]\n" % sys.argv[4]
if sys.argv[5]:
    pre += "SK_ONLY = {" + ", ".join("['%s'] = true" % o for o in sys.argv[5].split()) + "}\n"
open(sys.argv[2], 'w').write(pre + "local src = [==========[\n" + body + "\n]==========]\n"
    "local fn, err = (loadstring or load)(src, '=skp')\nlocal ok = fn ~= nil\n"
    "if fn then ok, err = pcall(fn) end\n"
    "if not ok and IEX_Log then pcall(IEX_Log, '[SK] load error ' .. tostring(err)) end\n")
PY
# the S&A files of the mode
mkdir -p override_off
restore() { for f in override_off/*; do [ -e "$f" ] && mv -f "$f" override/; done; }
restore
if [ "$MODE" = off ]; then
    for f in override/*; do case "$(basename "$f" | tr a-z A-Z)" in M_MOTHI9.LUA|M_MOTHI1.LUA) mv -f "$f" override_off/ ;; esac; done
fi
ls override | grep -i mothi > "$OUTD/override_mothi_$MODE.txt"
mkdir -p "$DOCS/save"
if [ "$MODE" != reload ]; then
    rm -rf "$DOCS/save/"*
    cp -r "$IEX_DOCSRC/save/$SAVE" "$DOCS/save/000000099-SKTEST"
fi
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
rm -f IEX/sk_status.txt IEX/sk_out.txt IEX/missing_api.txt IEX.log
status() { tail -1 IEX/sk_status.txt 2>/dev/null; }
grab() { ffmpeg -loglevel error -y -f x11grab -video_size 1920x1080 -i "$XD" -frames:v 1 "$OUTD/$1.png"; }
SINK=${SK_SINK:-iex_mute}
pactl list short sinks | grep -q $'\t'$SINK$'\t' || pactl load-module module-null-sink sink_name=$SINK sink_properties=device.description=IEX-test-mute >/dev/null
export PULSE_SINK=$SINK
export IEX_SKIP_INTRO=1
iex_guard_docs "$DOCS"; iex_exec_bit "$PWD"
setsid ./iex-launch.sh > game.out 2>&1 < /dev/null &
PID=$!
t0=$(date +%s); win=""; lastf=0; result=timeout; lastshot=""; sinkchk=0
echo "$(date -Is) start $MODE pid $PID" > "$OUTD/progress_$MODE.txt"
while [ $(( $(date +%s) - t0 )) -lt $TIMEOUT ]; do
    sleep 0.3
    kill -0 $PID 2>/dev/null || { result="exited ($(status))"; break; }
    w=$(xdotool search --pid $PID 2>/dev/null | tail -1)
    if [ -n "$w" ] && [ "$w" != "$win" ]; then win=$w; xdotool windowmove "$win" 0 0 2>/dev/null; fi
    [ -z "$win" ] && continue
    st=$(status)
    [ "$st" != "${lastst:-}" ] && { echo "$(date -Is) $st" >> "$OUTD/progress_$MODE.txt"; lastst="$st"; }
    if [ $sinkchk -eq 0 ] && [ $(( $(date +%s) - t0 )) -gt 20 ]; then pactl list sink-inputs > "$OUTD/sink_inputs_$MODE.txt" 2>&1; sinkchk=1; fi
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
            if [ $((now - lastf)) -ge 1000 ]; then
                xdotool key --window "$win" F11; lastf=$now
            fi ;;
    esac
done
grab "last-$MODE"
# the quick save needs a moment to be written
[ "$MODE" = on ] && sleep 3
kill -- -$PID 2>/dev/null; kill $PID 2>/dev/null; sleep 1; kill -9 -- -$PID 2>/dev/null; kill -9 $PID 2>/dev/null
pgrep -f "BaldursGateII" | while read -r p; do [ "$(readlink /proc/$p/cwd)" = "$COPY" ] && kill -9 "$p"; done
restore
rm -f override/M_SKP.lua
{ echo "run $MODE (src $(git -C "$SRC" log --oneline -1 | cut -c1-60)): $result, status '$(status)'"; cat IEX/sk_out.txt 2>/dev/null
  echo "--- IEX/missing_api.txt"; cat IEX/missing_api.txt 2>/dev/null; } > "$OUTD/result_$MODE.txt"
cp IEX.log "$OUTD/IEX_$MODE.log" 2>/dev/null; cp game.out "$OUTD/game_$MODE.out" 2>/dev/null
ls "$DOCS/save" > "$OUTD/saves_$MODE.txt" 2>&1
echo "$(date -Is) end $result" >> "$OUTD/progress_$MODE.txt"
echo "saskills $MODE : $result, status '$(status)', $(( $(date +%s) - t0 )) s -> $OUTD"
