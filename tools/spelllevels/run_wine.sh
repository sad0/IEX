#!/bin/bash
# tools/spelllevels under Wine: the Windows build (IEX.dll + IEXLauncher.exe) inside a headless gamescope (never on the
# desktop), own Wine prefix, no Wine audio driver, OpenAL null backend, dedicated muted PipeWire null sink. Same probe
# as the Linux runner (tools/spelllevels/probe/sl_body.lua, ScrollLock key protocol).
#   bash tools/spelllevels/run_wine.sh <outdir> <mode save|load|plain> <option 1|0> [build folder] [seed save]
. "$(cd "$(dirname "$0")" && pwd)/../linux/env.sh"
set -u
SRC="$(cd "$(dirname "$0")/../.." && pwd)"
OUTD="$1"; MODE="$2"; OPT="$3"
BUILD="${4:-$IEX_BUILD_ROOT/win-spelllevels}"
SEED="${5:-}"
BASE="${SL_WIN_BASE:-$IEX_DATA/testgame/bg2ee-2.7.3}"
GAME="$IEX_GAMES/spelllevels-win"
SAVE="000000007-Chapter 1 Start"
TIMEOUT="${SL_TIMEOUT:-400}"
NAME="Baldur's Gate II - Enhanced Edition (IEX spelllevels wine)"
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
for f in override/M_*.lua; do case "$f" in override/M_SP.lua) ;; *) [ -f "$f" ] && mv -f "$f" override_off/ ;; esac; done
cp "$BUILD/IEX.dll" "$BUILD/IEXLauncher.exe" . && cp "$SRC"/lua/*.lua IEX/ && cp "$SRC"/engine/*.iexd IEX/engine/ && cp "$SRC"/ui/*.menu override/
cp "$SRC/weidu/IEX/multiclass/iexmulti.2da" override/IEXMULTI.2DA
# SP_OVERRIDE=<folder>: its files go to override/ for this run only (the previous run's extra files are removed first,
# listed in override/.sp_extra).
[ -f override/.sp_extra ] && while read -r f; do rm -f "override/$f"; done < override/.sp_extra && rm -f override/.sp_extra
if [ -n "${SP_OVERRIDE:-}" ]; then
    for f in "$SP_OVERRIDE"/*; do cp "$f" override/ && basename "$f" >> override/.sp_extra; done
fi
SAVEKEY=SPAG; [ -n "$SEED" ] && SAVEKEY="$(basename "$SEED" | sed 's/^[0-9]*-//')"
python3 -I - "$SRC/tools/spelllevels/probe/sl_body.lua" override/M_SP.lua "$OPT" "$MODE" "$SAVEKEY" <<'PY'
import sys
body = "SP_OPTION = %d\nSP_MODE = %r\nSP_SAVEKEY = %r\n" % (int(sys.argv[3]), sys.argv[4], sys.argv[5]) + open(sys.argv[1]).read()
open(sys.argv[2], 'w').write("local src = [==========[\n" + body + "\n]==========]\n"
    "local fn, err = (loadstring or load)(src, '=spag')\nlocal ok = fn ~= nil\n"
    "if fn then ok, err = pcall(fn) end\n"
    "if not ok and IEX_Log then pcall(IEX_Log, '[SP] load error ' .. tostring(err)) end\n")
PY
printf 'engine_name = "%s"\r\nengine_mode = 1 -- 0 = BGEE, 1 = BG2EE, 2 = IWDEE\r\n' "$NAME" > engine.lua
rm -rf "$DOCS"; mkdir -p "$DOCS/save"
if [ -n "$SEED" ]; then cp -r "$SEED" "$DOCS/save/"; else cp -r "$IEX_DOCSRC/save/$SAVE" "$DOCS/save/000000099-SPAG"; fi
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
SetPrivateProfileString('IEX','Extra Spell Levels','$OPT')
LUA
[ -n "${SL_EXTRA_INI:-}" ] && echo "$SL_EXTRA_INI" >> "$DOCS/Baldur.lua"
iex_guard_docs "$DOCS"
rm -f IEX/spag_status.txt IEX/spag_out.txt IEX.log gamescope.display
status() { [ -f IEX/spag_status.txt ] && tr -d '\r' < IEX/spag_status.txt | tail -1; }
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
{ echo "wine run $MODE option $OPT: $result, status '$(status)'"; echo "game audio streams: ${streams:-none}"; [ -f IEX/spag_out.txt ] && tr -d '\r' < IEX/spag_out.txt; } > "$OUTD/result.txt"
[ -f IEX.log ] && tr -d '\r' < IEX.log > "$OUTD/IEX.log"
q=$(ls -d "$DOCS/save/"*Quick* 2>/dev/null | head -1)
if [ -n "$q" ]; then rm -rf "${OUTD:?}/save"; cp -r "$q" "$OUTD/save"
    G=$(ls "$OUTD/save/"* | grep -i "/baldur.gam$" | head -1)
    [ -n "$G" ] && python3 -I "$SRC/tools/spelllevels/gam_cre.py" "$G" "$OUTD/cre" > "$OUTD/cre.txt"; fi
echo "spelllevels wine ($MODE, option $OPT): $result, $(( $(date +%s) - t0 )) s -> $OUTD"
