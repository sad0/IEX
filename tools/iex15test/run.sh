#!/bin/bash
# Runs probe.lua on an IEX #15 copy made by prep.sh, in a headless gamescope (never on the desktop), sound off
# (OpenAL null backend, Wine audio drivers off, a muted null sink, and a guard that mutes only this run's streams).
#   bash run.sh eeex|linux|wine|eetl|eetw|modsl|modsw <outdir>   (I15_PROBE=play.lua: the real-mods play check)
# eeex = EEex 1.3.1 (InfinityLoader) under Wine, linux = native + libiex.so, wine = IEX Windows build under Wine.
# Output: <outdir>/progress.txt (dated), lines.txt (probe output), result.txt, IEX.log, last.png.
# Watchdog: no new probe status for 3 minutes, or the game gone, ends the run.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
MODE="$1"; OUTD="$2"
IEX_DATA="${IEX_DATA:-/mnt/e/Dev/IEX-data}"
COPY="$IEX_DATA/linux-games/iex15-$MODE"
SAVE="$IEX_DATA/linux-docs/save/000000007-Chapter 1 Start"
NAME="Baldur's Gate II - Enhanced Edition (IEX15 $MODE)"
TIMEOUT="${I15_TIMEOUT:-1200}"
KEYMS="${I15_KEYMS:-700}"
export WINEPREFIX="${IEX_WINEPREFIX:-$IEX_DATA/wine/iex}" WINEDEBUG=-all
export WINEDLLOVERRIDES="winepulse.drv,winealsa.drv,wineoss.drv=d;mscoree,mshtml="
export ALSOFT_DRIVERS=null SDL_AUDIODRIVER=dummy
# native Linux modes: linux, eetl, modsl; the others run the Windows build under Wine
case "$MODE" in linux|eetl|modsl) NATIVE=1 ;; *) NATIVE=0 ;; esac
PROBE="$HERE/${I15_PROBE:-probe.lua}"
if [ $NATIVE = 1 ]; then DOCS="$HOME/.local/share/$NAME"; EOL=$'\n'; else DOCS="$WINEPREFIX/drive_c/users/$USER/Documents/$NAME"; EOL=$'\r\n'; fi
SINK=iex_test_mute
mkdir -p "$OUTD"; OUTD="$(realpath "$OUTD")"
PROG="$OUTD/progress.txt"
prog() { echo "$(date '+%F %T') $*" >> "$PROG"; }
pactl list short sinks | awk '{print $2}' | grep -qx $SINK ||
    pactl load-module module-null-sink sink_name=$SINK sink_properties=device.description=IEX-test-mute >/dev/null
pactl set-sink-mute $SINK 1
export PULSE_SINK=$SINK PIPEWIRE_NODE=$SINK
unset WAYLAND_DISPLAY DISPLAY
prog "start $MODE copy=$COPY"
[ -f "$COPY/chitin.key" ] || { prog "no copy (run prep.sh $MODE)"; exit 1; }
cd "$COPY" || exit 1
# other probes out of the way (in the copy only), on the plain BG2EE copies; the EET and mods copies keep every mod's
# Lua (the point of those runs)
case "$MODE" in eeex|linux|wine)
    mkdir -p override_off
    for f in override/M_*.lua override/m_*.lua; do
        case "$(basename "$f")" in M_I15.lua|M___EEex.lua|M_B3Spel.lua|M_K#*) ;; *) [ -f "$f" ] && mv -f "$f" override_off/ ;; esac
    done ;;
esac
python3 -I - "$PROBE" override/M_I15.lua <<'PY'
import sys
body = open(sys.argv[1]).read()
skip = __import__('os').environ.get('I15_SKIP', '')
pre = ('I15_SKIP = {' + ''.join('[%r]=true,' % x for x in skip.split(',') if x) + '}\n') if skip else ''
ls = __import__('os').environ.get('I15_LVLSKIP', '')
if ls: pre += 'I15_LVLSKIP = {' + ''.join('[%d]=true,' % int(x) for x in ls.split(',') if x) + '}\n'
pt = __import__('os').environ.get('I15_PLAYTICKS', '')
if pt: pre += 'I15_PLAYTICKS = %d\n' % int(pt)
open(sys.argv[2], 'w').write(pre + "local src = [==========[\n" + body + "\n]==========]\n"
    "local fn, err = (loadstring or load)(src, '=i15')\nlocal ok = fn ~= nil\n"
    "if fn then ok, err = pcall(fn) end\n"
    "if not ok then print('I15|load error ' .. tostring(err)) pcall(Infinity_SetINIValue, 'I15', 'S', 'load error') end\n")
PY
[ -f InfinityLoader.ini ] && sed -i 's/^LogFile=.*/LogFile=/' InfinityLoader.ini
rm -f i15_loader.log gamescope.display IEX.log
printf "engine_name = \"%s\"${EOL}engine_mode = 1 -- 0 = BGEE, 1 = BG2EE, 2 = IWDEE${EOL}" "$NAME" > engine.lua
[ $NATIVE = 1 ] && chmod +x BaldursGateII iex-launch.sh libiex.so 2>/dev/null
export IEX_SKIP_INTRO=1
mkdir -p "$DOCS/save"
rm -rf "${DOCS:?}/save/"*
cp -r "$SAVE" "$DOCS/save/000000099-I15"
cat > "$DOCS/Baldur.lua" <<'LUA'
SetPrivateProfileString('Language','Text','en_US')
SetPrivateProfileString('Program Options','Disable Movies','1')
SetPrivateProfileString('Program Options','Volume Master','0')
SetPrivateProfileString('Program Options','Volume Music','0')
SetPrivateProfileString('Program Options','Volume Voices','0')
SetPrivateProfileString('Program Options','Volume Ambients','0')
SetPrivateProfileString('Program Options','Volume SFX','0')
SetPrivateProfileString('Program Options','Volume Movie','0')
SetPrivateProfileString('MOVIES','BLACKPIT','1')
SetPrivateProfileString('MOVIES','INTRO15F','1')
SetPrivateProfileString('MOVIES','LOGO','1')
SetPrivateProfileString('MOVIES','INTRO','1')
SetPrivateProfileString('Game Options','Auto Pause State','0')
SetPrivateProfileString('Window','Full Screen','0')
SetPrivateProfileString('Window','w','1280')
SetPrivateProfileString('Window','h','720')
SetPrivateProfileString('IEX','Skip Intro Movies','1')
LUA
BL="$DOCS/Baldur.lua"
status() { tr -d '\r' < "$BL" 2>/dev/null | grep -a "'I15','S'" | tail -1 | sed "s/.*'I15','S','\(.*\)')\s*$/\1/"; }
lines() { tr -d '\r' < "$BL" 2>/dev/null | grep -a "'I15','L[0-9]*'" | sort | sed "s/.*'I15','L[0-9]*','\(.*\)')\s*$/\1/"; }
case "$MODE" in
    eeex) LAUNCH="wine InfinityLoader.exe > i15_loader.log 2>&1; sleep 3; while pgrep -f iex15-eeex.[B]aldur.exe >/dev/null; do sleep 1; done; wineserver -w" ;;
    wine|eetw|modsw) LAUNCH="wine IEXLauncher.exe > i15_loader.log 2>&1; sleep 3; while pgrep -f iex15-$MODE.[B]aldur.exe >/dev/null; do sleep 1; done; wineserver -w" ;;
    linux|eetl|modsl) LAUNCH="exec ./iex-launch.sh > i15_loader.log 2>&1" ;;
esac
setsid gamescope --backend headless -W 1280 -H 720 -w 1280 -h 720 -- \
    sh -c "echo \"\$DISPLAY\" > gamescope.display; unset WAYLAND_DISPLAY; $LAUNCH" > "$OUTD/game.out" 2>&1 < /dev/null &
PID=$!
prog "gamescope pid $PID"
D=""; win=""; t0=$(date +%s); lastf=0; result=timeout; laststat=""; lastchange=$t0
mute_check() {
    local pids; pids=" $(ps -o pid= -s "$PID" 2>/dev/null | tr -s ' \n' ' ') "
    pactl list sink-inputs 2>/dev/null | awk -v pids="$pids" '
        /^Sink Input #/ {id=substr($3,2)} /application.process.id = / {gsub(/"/,"",$3); if (index(pids, " " $3 " ")) print id}' |
    while read -r id; do pactl move-sink-input "$id" $SINK; pactl set-sink-input-mute "$id" 1; echo "$(date '+%T') muted $id" >> "$OUTD/mute.txt"; done
}
while [ $(( $(date +%s) - t0 )) -lt "$TIMEOUT" ]; do
    sleep 0.3
    kill -0 $PID 2>/dev/null || { result="exited ($(status))"; break; }
    mute_check
    [ -z "$D" ] && [ -s gamescope.display ] && D=$(cat gamescope.display)
    [ -z "$D" ] && continue
    w=$(DISPLAY="$D" xdotool search --name "Baldur" 2>/dev/null | tail -1)
    [ -n "$w" ] && [ "$w" != "$win" ] && { win=$w; DISPLAY="$D" setxkbmap us 2>/dev/null; }
    [ -z "$win" ] && continue
    st=$(status)
    [ "$st" != "$laststat" ] && { prog "status: $st"; laststat="$st"; lastchange=$(date +%s); }
    [ $(( $(date +%s) - lastchange )) -gt 180 ] && { result="stalled at '$st'"; break; }
    case "$st" in
        DONE*) result="$st"; break ;;
        *"load error"*|"save not found"*) result="$st"; break ;;
    esac
    now=$(date +%s%N); now=$((now / 1000000))
    if [ $((now - lastf)) -ge "$KEYMS" ]; then
        DISPLAY="$D" xdotool windowfocus "$win" 2>/dev/null; DISPLAY="$D" xdotool key --window "$win" Scroll_Lock 2>/dev/null
        lastf=$now
    fi
done
[ -n "$win" ] && DISPLAY="$D" ffmpeg -loglevel error -y -f x11grab -window_id "$win" -i "$D" -frames:v 1 "$OUTD/last.png" 2>/dev/null
kill -- -$PID 2>/dev/null; sleep 2; kill -0 $PID 2>/dev/null && kill -9 -- -$PID 2>/dev/null
pgrep -af "iex15-$MODE.*Baldur" | awk '{print $1}' | while read -r p; do kill -9 "$p" 2>/dev/null; done
tr -d '\r' < i15_loader.log > "$OUTD/loader.log" 2>/dev/null
cp "$BL" "$OUTD/Baldur.lua" 2>/dev/null; cp IEX.log "$OUTD/IEX.log" 2>/dev/null
lines > "$OUTD/lines.txt"
{ echo "$MODE: $result"; cat "$OUTD/lines.txt"; } > "$OUTD/result.txt"
prog "end: $result ($(( $(date +%s) - t0 )) s)"
echo "iex15 $MODE: $result -> $OUTD"
