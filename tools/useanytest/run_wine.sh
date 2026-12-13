#!/bin/bash
# tools/useanytest under Wine: the Windows build (IEX.dll + IEXLauncher.exe) on a virtual display: the game runs inside a
# headless gamescope (never on the desktop; Xvfb crashes the game). Fresh private copy of a Windows test game with IEX,
# this branch's build, Lua and engine description, the probe (tools/useanytest/probe) and the "Chapter 1 Start" save.
#   bash tools/useanytest/run_wine.sh off|gear|filter|both|weidu [tag]
# Paths come from tools/linux/env.sh (IEX_DATA, IEX_GAMES, IEX_DOCSRC; all overridable).
#   UA_WIN_BASE  source game (default $IEX_DATA/testgame/bg2ee-2.7.3; only read)
#   UA_WIN_BUILD folder holding IEX.dll + IEXLauncher.exe (default $IEX_DATA/win-build/useany)
#   UA_TIMEOUT   seconds (default 300)
# Own Wine prefix ($IEX_DATA/wine/iex), no Wine audio driver. Silence: OpenAL null backend, volumes 0, and a dedicated PipeWire null sink (iex_test_mute, PULSE_SINK); every
# stream of the game is checked to be on it (pactl list sink-inputs) and the sink is unloaded at the end.
# Guards: no startup movies, the probe never saves, keys only go to gamescope's own X server, only the gamescope
# started here (and its children) is killed.
. "$(cd "$(dirname "$0")" && pwd)/../linux/env.sh"
set -u
SRC="$(cd "$(dirname "$0")/../.." && pwd)"
MODE="${1:-off}"
TAG="wine-$MODE-${2:-$(date +%m%d-%H%M%S)}"
BASE="${UA_WIN_BASE:-$IEX_DATA/testgame/bg2ee-2.7.3}"
BUILD="${UA_WIN_BUILD:-$IEX_DATA/win-build/useany}"
GAME="$IEX_GAMES/useanytest-win"
SAVE="000000007-Chapter 1 Start"
OUT="$IEX_DATA/useanytest"
TIMEOUT="${UA_TIMEOUT:-300}"
NAME="Baldur's Gate II - Enhanced Edition (IEX useanytest $TAG)"
export WINEPREFIX="${IEX_WINEPREFIX:-$IEX_DATA/wine/iex}" WINEDEBUG=-all
export WINEDLLOVERRIDES="winepulse.drv,winealsa.drv,wineoss.drv=d;mscoree,mshtml="
DOCS="$WINEPREFIX/drive_c/users/$USER/Documents/$NAME"
command -v gamescope >/dev/null || { echo "gamescope not found"; exit 1; }
[ -f "$BUILD/IEX.dll" ] || { echo "missing: $BUILD/IEX.dll"; exit 1; }
[ -d "$WINEPREFIX/drive_c" ] || { echo "no Wine prefix $WINEPREFIX (tools/damagetest/run_wine.sh makes it)"; exit 1; }
mkdir -p "$OUT"

# dedicated null sink for this run
SINK=iex_test_mute
MOD=$(pactl load-module module-null-sink sink_name=$SINK sink_properties=device.description=IEX-test-mute 2>/dev/null)
export PULSE_SINK=$SINK
cleanup_sink() { [ -n "$MOD" ] && pactl unload-module "$MOD" 2>/dev/null; }
trap cleanup_sink EXIT

python3 -I "$SRC/tools/difftest/make_copy.py" "$BASE" "$GAME" > /dev/null || exit 1
cd "$GAME" || exit 1
[ -f steam_appid.txt ] && mv -f steam_appid.txt steam_appid.txt.disabled
mkdir -p override override_off IEX/engine
for f in override/M_*.lua; do [ -f "$f" ] && mv -f "$f" override_off/; done
cp "$BUILD/IEX.dll" "$BUILD/IEXLauncher.exe" . && cp "$SRC"/lua/*.lua IEX/ && cp "$SRC"/engine/*.iexd IEX/engine/ && cp "$SRC"/ui/*.menu override/
python3 -I - "$SRC/tools/useanytest/probe/ua_body.lua" override/M_UA.lua "$MODE" <<'PY'
import sys
body = open(sys.argv[1]).read()
open(sys.argv[2], 'w').write("UA_MODE = '" + sys.argv[3] + "'\nlocal src = [==========[\n" + body + "\n]==========]\n"
    "local fn, err = (loadstring or load)(src, '=ua')\nlocal ok = fn ~= nil\n"
    "if fn then ok, err = pcall(fn) end\n"
    "if not ok and IEX_Log then pcall(IEX_Log, '[UA] load error ' .. tostring(err)) end\n")
PY
cp "$SRC/tools/useanytest/probe/UA.menu" override/
if [ "$MODE" = weidu ]; then
    [ -x "$IEX_WEIDU" ] || { echo "WeiDU not found ($IEX_WEIDU)"; exit 1; }
    mkdir -p UATEST/lib && cp "$SRC/weidu/IEX/lib/iex_npc_items.tpa" UATEST/lib/
    printf 'BACKUP ~UATEST/backup~\nAUTHOR ~test~\nBEGIN ~npc items~\nINCLUDE ~UATEST/lib/iex_npc_items.tpa~\nLAM ~IEX_UNLOCK_NPC_ITEMS~\n' > UATEST/UATEST.tp2
    mkdir -p UATEST/backup
    "$IEX_WEIDU" --game . --use-lang en_us --noautoupdate --no-exit-pause --force-install 0 --log UATEST/weidu.log UATEST/UATEST.tp2 > UATEST/install.out 2>&1
    grep -q "SUCCESSFULLY INSTALLED" UATEST/install.out || { echo "component install failed: UATEST/install.out"; exit 1; }
fi
printf 'engine_name = "%s"\r\nengine_mode = 1 -- 0 = BGEE, 1 = BG2EE, 2 = IWDEE\r\n' "$NAME" > engine.lua
rm -rf "$DOCS"; mkdir -p "$DOCS/save"
cp -r "$IEX_DOCSRC/save/$SAVE" "$DOCS/save/000000099-UATEST"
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
# the options under test (Baldur.lua keys)
unset IEX_USE_ANY_ITEM_NPC_GEAR IEX_USE_ANY_ITEM_TYPE_FILTER
case "$MODE" in gear|both) echo "SetPrivateProfileString('IEX','Use Any Item NPC Gear','1')" >> "$DOCS/Baldur.lua" ;; esac
case "$MODE" in filter|both) echo "SetPrivateProfileString('IEX','Use Any Item Type Filter','1')" >> "$DOCS/Baldur.lua" ;; esac
iex_guard_docs "$DOCS"
rm -f IEX/useanytest_status.txt IEX/useanytest_out.txt IEX.log gamescope.display

status() { [ -f IEX/useanytest_status.txt ] && tr -d '\r' < IEX/useanytest_status.txt | tail -1; }
shot() {  # the engine's own screenshot key (gamescope's X root stays black for the GL window)
    [ -s gamescope.display ] || return
    local d w; d=$(cat gamescope.display)
    w=$(DISPLAY="$d" xdotool search --name "Baldur" 2>/dev/null | tail -1)
    [ -n "$w" ] && DISPLAY="$d" xdotool key --window "$w" Print
}
export IEX_SKIP_INTRO=1
setsid gamescope --backend headless -W 1280 -H 720 -- \
    sh -c 'echo "$DISPLAY" > gamescope.display; unset WAYLAND_DISPLAY; wine IEXLauncher.exe; wineserver -w' > game.out 2>&1 &
PID=$!
t0=$(date +%s); last=0; result=timeout; sinkcheck=""; shot1=""
while [ $(( $(date +%s) - t0 )) -lt $TIMEOUT ]; do
    sleep 0.5
    kill -0 $PID 2>/dev/null || { result="exited ($(status))"; break; }
    st=$(status)
    now=$(date +%s)
    case "$st" in
        *"screen ready"*|loading*|"main file loaded"|"opening load screen")
            if [ $((now - last)) -ge 3 ] && [ -s gamescope.display ]; then
                d=$(cat gamescope.display)
                for w in $(DISPLAY="$d" xdotool search --name "Baldur" 2>/dev/null); do
                    DISPLAY="$d" xdotool key --window "$w" F11; done
                last=$now
            fi ;;
        world*)
            if [ -z "$sinkcheck" ]; then
                # every PulseAudio stream of this game must be on the null sink
                sinkid=$(pactl list short sinks | awk -v s=$SINK '$2==s{printf "%s ", $1}')
                streams=$(pactl list sink-inputs 2>/dev/null | awk '/^Sink Input/{id=$3} /Sink:/{sk=$2} /application.process.binary = "Baldur.exe"|application.name = "Baldur.exe"/{print id" sink "sk}')
                sinkcheck="null sink $SINK id=$sinkid; game streams: ${streams:-none (OpenAL null backend)}"
            fi
            ;;
        DONE*) shot end; sleep 2; result=done; break ;;
        "save not found"*|*"load error"*) result="$st"; break ;;
    esac
done
# the game processes started from this folder (IEXLauncher.exe exits at once: gamescope waits on wineserver -w)
own() { pgrep -f "Baldur.exe" | while read -r p; do
    [ "$(readlink /proc/$p/cwd 2>/dev/null)" = "$PWD" ] && echo "$p"; done; }
for p in $(own); do kill "$p" 2>/dev/null; done
kill -- -$PID 2>/dev/null; sleep 2
for p in $(own); do kill -9 "$p" 2>/dev/null; done
kill -0 $PID 2>/dev/null && kill -9 -- -$PID 2>/dev/null
{ echo "run $TAG : $result, status '$(status)'"; echo "audio: $sinkcheck"; [ -f IEX/useanytest_out.txt ] && tr -d '\r' < IEX/useanytest_out.txt; } > "$OUT/$TAG.txt"
[ -f IEX.log ] && tr -d '\r' < IEX.log > "$OUT/$TAG.IEX.log"
i=0; for f in "$DOCS"/screenshots/* "$DOCS"/*.bmp "$DOCS"/*.png; do [ -f "$f" ] && { cp "$f" "$OUT/$TAG-shot$i.${f##*.}"; i=$((i+1)); }; done
echo "$TAG : $result, $(( $(date +%s) - t0 )) s -> $OUT/$TAG.txt"
