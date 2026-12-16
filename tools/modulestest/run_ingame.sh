#!/bin/bash
# Scale / Hotkey / Invisibility modules in-game test (IEX issue #4): private copy of the vanilla BG2EE 2.7.3 test game
# with IEX from this repo, modules on (B3Scale via override/EEex_Modules.lua, Hotkey + Invisibility via EEex.ini),
# override/B3Hotkey.lua with two test hotkeys, probe tools/modulestest/probe/mod_body.lua on the "Chapter 1 Start" save.
# Runs inside a headless gamescope (never on the desktop; Xvfb crashes the game), 1920x1080, sound muted.
#   bash tools/modulestest/run_ingame.sh linux|wine <outdir> <build folder>
. "$(cd "$(dirname "$0")" && pwd)/../linux/env.sh"
set -u
SRC="$(cd "$(dirname "$0")/../.." && pwd)"
MODE="$1"; OUTD="$2"; BUILD="$3"
SAVE="000000007-Chapter 1 Start"
TIMEOUT="${MODT_TIMEOUT:-600}"
mkdir -p "$OUTD"; OUTD="$(realpath "$OUTD")"
PROG="$OUTD/progress.txt"
prog() { echo "$(date '+%F %T') $*" >> "$PROG"; }
export ALSOFT_DRIVERS=null SDL_AUDIODRIVER=dummy IEX_WIN_X=0 IEX_WIN_Y=0
SINK=iex_test_mute
pactl list short sinks | awk '{print $2}' | grep -qx $SINK || pactl load-module module-null-sink sink_name=$SINK sink_properties=device.description=IEX-test-mute >/dev/null
pactl set-sink-mute $SINK 1
export PULSE_SINK=$SINK PIPEWIRE_NODE=$SINK
unset WAYLAND_DISPLAY DISPLAY
if [ "$MODE" = wine ]; then
    BASE="$IEX_DATA/testgame/bg2ee-2.7.3"; COPY="$IEX_GAMES/modulestest-win"
    NAME="Baldur's Gate II - Enhanced Edition (IEX modulestest wine)"
    export WINEPREFIX="${IEX_WINEPREFIX:-$IEX_DATA/wine/iex}" WINEDEBUG=-all
    export WINEDLLOVERRIDES="winepulse.drv,winealsa.drv,wineoss.drv=d;mscoree,mshtml="
    DOCS="$WINEPREFIX/drive_c/users/$USER/Documents/$NAME"
    EOL=$'\r\n'
else
    BASE="$IEX_DATA/testgame/bg2ee-linux-2.7.3"; COPY="$IEX_GAMES/modulestest"
    NAME="Baldur's Gate II - Enhanced Edition (IEX modulestest linux)"
    DOCS="$HOME/.local/share/$NAME"
    EOL=$'\n'
fi
prog "start $MODE src=$(git -C "$SRC" log --oneline -1 | cut -c1-60) build=$BUILD copy=$COPY"
[ -f "$COPY/chitin.key" ] || python3 -I "$SRC/tools/difftest/make_copy.py" "$BASE" "$COPY" > /dev/null || { prog "copy failed"; exit 1; }
cd "$COPY" || exit 1
[ -f steam_appid.txt ] && mv -f steam_appid.txt steam_appid.txt.disabled
mkdir -p override override_off IEX/engine
for f in override/M_*.lua; do case "$f" in override/M_MODT.lua) ;; *) [ -f "$f" ] && mv -f "$f" override_off/ ;; esac; done
if [ "$MODE" = wine ]; then cp "$BUILD/IEX.dll" "$BUILD/IEXLauncher.exe" .; else cp "$BUILD/libiex.so" . && cp "$SRC/tools/linux/iex-launch.sh" .; fi
rm -f IEX/*.lua
cp "$SRC"/lua/*.lua IEX/ && cp "$SRC"/engine/*.iexd IEX/engine/ && cp "$SRC"/ui/*.menu override/
# MODT_IEXD_EXTRA=<file>: lines appended to the copy's win64 / linux64 .iexd (try a symbol without touching the repo)
[ -n "${MODT_IEXD_EXTRA:-}" ] && for f in IEX/engine/*-bg2ee-2.7.3.iexd; do case "$f" in *"$( [ "$MODE" = wine ] && echo win64 || echo linux64 )"*) cat "$MODT_IEXD_EXTRA" >> "$f" ;; esac; done
# the two files the WeiDU install writes (IEX.tp2 IEX_INSTALL_MODULE_FILES), from the tp2 itself
python3 -I - "$SRC/weidu/IEX/IEX.tp2" override <<'PY'
import sys, re
t = open(sys.argv[1]).read()
for m in re.finditer(r'<<<<<<<< \.\.\./iex-inlined/(\S+)\n(.*?)>>>>>>>>', t, re.S):
    if m.group(1) in ('EEex_Modules.lua', 'B3Hotkey.lua'):
        open(sys.argv[2] + '/' + m.group(1), 'w').write(m.group(2))
PY
sed -i 's/\["B3Scale"\] = false/["B3Scale"] = true/' override/EEex_Modules.lua
cat >> override/B3Hotkey.lua <<'LUA'
B3Hotkey_Cast({ 'Left Alt', 'e' }, 'SPIN101')
B3Hotkey_SelectPortrait({ 'Left Alt', 'j' }, 1)
LUA
python3 -I - "$SRC/tools/modulestest/probe/mod_body.lua" override/M_MODT.lua <<'PY'
import sys
body = open(sys.argv[1]).read()
open(sys.argv[2], 'w').write("local src = [==========[\n" + body + "\n]==========]\n"
    "local fn, err = (loadstring or load)(src, '=modt')\nlocal ok = fn ~= nil\n"
    "if fn then ok, err = pcall(fn) end\n"
    "if not ok and IEX_Log then pcall(IEX_Log, '[MODT] load error ' .. tostring(err)) end\n")
PY
printf "[Hotkey Module]${EOL}Enable=1${EOL}${EOL}[Invisibility Module]${EOL}Enable=1${EOL}" > EEex.ini
printf "engine_name = \"%s\"${EOL}engine_mode = 1 -- 0 = BGEE, 1 = BG2EE, 2 = IWDEE${EOL}" "$NAME" > engine.lua
mkdir -p "$DOCS/save"
rm -rf "${DOCS:?}/save/"*
cp -r "$IEX_DOCSRC/save/$SAVE" "$DOCS/save/000000099-MODT"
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
iex_guard_docs "$DOCS"
cat >> "$DOCS/Baldur.lua" <<'LUA'
SetPrivateProfileString('Window','w','1920')
SetPrivateProfileString('Window','h','1080')
SetPrivateProfileString('Graphics','Scale UI','1')
LUA
[ "$MODE" = linux ] && iex_exec_bit "$PWD"
rm -f IEX/modt_status.txt IEX/modt_out.txt IEX.log gamescope.display
status() { [ -f IEX/modt_status.txt ] && tr -d '\r' < IEX/modt_status.txt | tail -1; }
export IEX_SKIP_INTRO=1
if [ "$MODE" = wine ]; then
    setsid gamescope --backend headless -W 1920 -H 1080 -w 1920 -h 1080 -- \
        sh -c 'echo "$DISPLAY" > gamescope.display; unset WAYLAND_DISPLAY; wine IEXLauncher.exe; wineserver -w' > game.out 2>&1 < /dev/null &
else
    setsid gamescope --backend headless -W 1920 -H 1080 -w 1920 -h 1080 -- \
        sh -c 'echo "$DISPLAY" > gamescope.display; unset WAYLAND_DISPLAY; exec ./iex-launch.sh' > game.out 2>&1 < /dev/null &
fi
PID=$!
prog "gamescope pid $PID"
D=""; win=""
findwin() {
    [ -z "$D" ] && [ -s gamescope.display ] && D=$(cat gamescope.display)
    [ -z "$D" ] && return
    local w; w=$(DISPLAY="$D" xdotool search --name "Baldur" 2>/dev/null | tail -1)
    [ -n "$w" ] && [ "$w" != "$win" ] && { win=$w; DISPLAY="$D" setxkbmap us 2>/dev/null; }   # US keymap: xdotool's '1' is SDL '1'
}
grab() {
    [ -n "$D" ] || return
    [ -n "$win" ] || return
    # the window's own pixmap: a grab of the root of gamescope's Xwayland is black
    DISPLAY="$D" ffmpeg -loglevel error -y -f x11grab -window_id "$win" -i "$D" -frames:v 1 "$OUTD/$1.png" 2>> "$OUTD/grab.err"
    prog "shot $1"
}
mute_check() {
    pactl list sink-inputs 2>/dev/null | awk '
        /^Sink Input #/ {id=substr($3,2)} /application.name = / && /Baldur/ {print id}' |
    while read -r id; do pactl move-sink-input "$id" $SINK; pactl set-sink-input-mute "$id" 1; echo "muted stream $id" >> "$OUTD/mute.txt"; done
}
x() { DISPLAY="$D" xdotool "$@" 2>/dev/null; }
t0=$(date +%s); lastf=0; result=timeout; lastshot=""; lastcmd=""; laststat=""; lastchange=$t0
while [ $(( $(date +%s) - t0 )) -lt $TIMEOUT ]; do
    sleep 0.3
    kill -0 $PID 2>/dev/null || { result="exited ($(status))"; break; }
    mute_check
    findwin
    [ -z "$win" ] && continue
    st=$(status)
    [ "$st" != "$laststat" ] && { prog "status: $st"; laststat="$st"; lastchange=$(date +%s); }
    # watchdog: no status change for 3 min
    [ $(( $(date +%s) - lastchange )) -gt 180 ] && { result="stalled at '$st'"; break; }
    case "$st" in KEY*|MOUSE*) ;; *) lastcmd="" ;; esac
    case "$st" in
        DONE*) result=done; break ;;
        *"load error"*|"save not found"*) result="$st"; break ;;
        SHOT*)
            name=$(echo "$st" | awk '{print $2}')
            if [ "$name" != "$lastshot" ]; then sleep 1.5; grab "$name"; lastshot="$name"; fi ;;
        MOUSE*)
            if [ "$st" != "$lastcmd" ]; then
                mx=$(echo "$st" | awk '{print $2}'); my=$(echo "$st" | awk '{print $3}')
                x mousemove --window "$win" $((mx + 3)) $((my + 3)); sleep 0.3
                x mousemove --window "$win" "$mx" "$my"; sleep 1.0
                lastcmd="$st"
            fi ;;
        KEY*)
            k=$(echo "$st" | awk '{print $2}')
            if [ "$st" != "$lastcmd" ]; then
                x windowfocus "$win"; sleep 0.3
                case "$k" in
                    *+*) mod=${k%+*}; x keydown --window "$win" "$mod"; sleep 0.3
                         x key --window "$win" "${k##*+}"; sleep 0.3; x keyup --window "$win" "$mod" ;;
                    *) x key --window "$win" "$k" ;;
                esac
                sleep 0.8
                lastcmd="$st"
            fi ;;
    esac
    case "$st" in
        *"- keys")
            now=$(date +%s%N); now=$((now / 1000000))
            if [ $((now - lastf)) -ge 1200 ]; then x windowfocus "$win"; x key --window "$win" Scroll_Lock; lastf=$now; fi ;;
    esac
done
grab last
if [ -n "${MODT_HOLD:-}" ]; then prog "hold (D=$D win=$win pid=$PID)"; echo "$D $win" > "$OUTD/hold.txt"; h0=$(date +%s); while [ ! -f "$OUTD/release" ] && [ $(( $(date +%s) - h0 )) -lt 900 ] && kill -0 $PID 2>/dev/null; do sleep 1; done; fi
{ echo "sink-inputs at the end:"; pactl list short sink-inputs 2>/dev/null; } >> "$OUTD/mute.txt"
kill -- -$PID 2>/dev/null; sleep 2; kill -0 $PID 2>/dev/null && kill -9 -- -$PID 2>/dev/null
{ echo "run $MODE (src $(git -C "$SRC" log --oneline -1 | cut -c1-60), build $BUILD): $result, status '$(status)'"; tr -d '\r' < IEX/modt_out.txt 2>/dev/null; } > "$OUTD/result.txt"
cp IEX.log game.out "$OUTD/" 2>/dev/null
prog "end: $result ($(( $(date +%s) - t0 )) s)"
echo "modulestest $MODE: $result -> $OUTD"
