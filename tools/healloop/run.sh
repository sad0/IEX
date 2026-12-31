#!/bin/bash
# Rest heal loop test (engine fix innateHealLoop, docs/ENGINE_FIXES.md fix 19), on a virtual display: the game runs
# inside a headless gamescope (never on the desktop). Fresh private copy of a test game with IEX, this branch's build,
# Lua and engine description, the probe (tools/healloop/probe), its resources (make_res.py) and "Chapter 1 Start".
#   bash tools/healloop/run.sh linux|wine|eet on|off loop|heal|rest|priest|priestctl|potential|potheal|priestpot [tag]
#   on  = engine fixes as shipped; off = IEX_ENGINE_FIXES_OFF=innateHealLoop (that fix only)
# loop: 300 memorized innates on a wounded Player1, RestParty(): engine = hang, fixed = the rest ends.
# heal: 200 innates + 2 heal innates, "Heal Party on Rest" off: the rest heal must be the same on and off.
# rest: as heal without the heal innates (control). priest / priestctl: 300 memorized priest level 1 spells and 300
# known ones (gam_mem.py edits the save copy), and its control. priestknown / priestkpot: 299 distinct known ones first. potential / potheal / priestpot: the probe calls
# CGameSprite::CalculateHealingPotential itself (IEX_FIX_DEBUG=1). Modes and expectations: probe/hl_body.lua.
# A run whose status stays "resting" for HL_HANG seconds (default 60) with the game still alive is a hang: the runner
# records the game's CPU time over 5 s (a spinning loop uses a full core) and kills it.
# eet: as wine on a private copy of the EET 2.7.3 test install (HL_EET_BASE) and an EET SoA start save (HL_EET_SAVE).
# Paths come from tools/linux/env.sh. HL_LINUX_BUILD (libiex.so) / HL_WIN_BUILD (IEX.dll + IEXLauncher.exe).
# Silence: OpenAL null backend, volumes 0, a dedicated PipeWire null sink (PULSE_SINK); every stream of the game is
# checked to be on it (pactl list sink-inputs) and the sink is unloaded at the end. Wine: own prefix, no Wine audio
# driver. Guards: no startup movies, the probe never saves, keys only go to gamescope's own X server, only the
# processes started here are killed.
. "$(cd "$(dirname "$0")" && pwd)/../linux/env.sh"
set -u
SRC="$(cd "$(dirname "$0")/../.." && pwd)"
PLAT="${1:-linux}"
FIX="${2:-on}"
MODE="${3:-loop}"
TAG="$PLAT-$MODE-$FIX-${4:-$(date +%m%d-%H%M%S)}"
SAVE="000000007-Chapter 1 Start"
OUT="$IEX_DATA/healloop"
TIMEOUT="${HL_TIMEOUT:-300}"
HANG="${HL_HANG:-60}"
NAME="Baldur's Gate II - Enhanced Edition (IEX healloop $TAG)"
SAVESRC="$IEX_DOCSRC/save/$SAVE"
if [ "$PLAT" = eet ]; then
    NAME="Baldur's Gate - Enhanced Edition Trilogy (IEX healloop $TAG)"
    SAVESRC="${HL_EET_SAVE:-$IEX_DATA/parity-eet-soa1/start-start}"
fi
command -v gamescope >/dev/null || { echo "gamescope not found"; exit 1; }
mkdir -p "$OUT"
if [ "$PLAT" = wine ] || [ "$PLAT" = eet ]; then
    BASE="$IEX_DATA/testgame/bg2ee-2.7.3"
    BUILD="${HL_WIN_BUILD:-$IEX_DATA/win-build/innateheal}"
    GAME="$IEX_GAMES/healloop-win"
    if [ "$PLAT" = eet ]; then
        BASE="${HL_EET_BASE:-/mnt/e/Enhanced Edition/Environnement de test/EET 2.7.3 (dev)}"
        GAME="$IEX_GAMES/healloop-eet"
    fi
    export WINEPREFIX="${IEX_WINEPREFIX:-$IEX_DATA/wine/iex}" WINEDEBUG=-all
    export WINEDLLOVERRIDES="winepulse.drv,winealsa.drv,wineoss.drv=d;mscoree,mshtml="
    DOCS="$WINEPREFIX/drive_c/users/$USER/Documents/$NAME"
    BIN=Baldur.exe
    [ -f "$BUILD/IEX.dll" ] || { echo "missing: $BUILD/IEX.dll"; exit 1; }
    [ -d "$WINEPREFIX/drive_c" ] || { echo "no Wine prefix $WINEPREFIX"; exit 1; }
else
    BASE="$IEX_DATA/testgame/bg2ee-linux-2.7.3"
    BUILD="${HL_LINUX_BUILD:-$IEX_BUILD_ROOT/innateheal}"
    GAME="$IEX_GAMES/healloop"
    DOCS="$HOME/.local/share/$NAME"
    BIN=BaldursGateII
    [ -f "$BUILD/libiex.so" ] || { echo "missing: $BUILD/libiex.so"; exit 1; }
fi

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
if [ "$PLAT" != linux ]; then
    cp "$BUILD/IEX.dll" "$BUILD/IEXLauncher.exe" .
else
    cp "$BUILD/libiex.so" . && cp "$SRC/tools/linux/iex-launch.sh" . && chmod +x iex-launch.sh
fi
cp "$SRC"/lua/*.lua IEX/ && cp "$SRC"/engine/*.iexd IEX/engine/ && cp "$SRC"/ui/*.menu override/
python3 -I "$SRC/tools/healloop/make_res.py" override "$MODE" > /dev/null || exit 1
python3 -I - "$SRC/tools/healloop/probe/hl_body.lua" override/M_HL.lua <<'PY'
import sys
body = open(sys.argv[1]).read()
open(sys.argv[2], 'w').write("local src = [==========[\n" + body + "\n]==========]\n"
    "local fn, err = (loadstring or load)(src, '=hl')\nlocal ok = fn ~= nil\n"
    "if fn then ok, err = pcall(fn) end\n"
    "if not ok and IEX_Log then pcall(IEX_Log, '[HL] load error ' .. tostring(err)) end\n")
PY
cp "$SRC/tools/healloop/probe/HL.menu" override/
printf 'engine_name = "%s"\r\nengine_mode = 1 -- 0 = BGEE, 1 = BG2EE, 2 = IWDEE\r\n' "$NAME" > engine.lua
rm -rf "$DOCS"; mkdir -p "$DOCS/save"
mkdir -p "$DOCS/save/000000099-HLTEST" && cp -r "$SAVESRC"/. "$DOCS/save/000000099-HLTEST/"
rm -f "$DOCS/save/000000099-HLTEST/engine.lua" "$DOCS/save/000000099-HLTEST/SETUP-IEX.DEBUG"
case "$MODE" in
    priest|priestpot) MEMK="IXHLPRI*299,SPPR103"; MEMM="SPPR103*295#0,SPPR103*5#1" ;;
    priestctl) MEMK="SPPR103"; MEMM="SPPR103*5#1" ;;
    priestknown|priestkpot) MEMK="$(seq -f 'IXHP%03g' -s , 0 298),SPPR103"; MEMM="SPPR103*5#1" ;;
    *) MEMK="" ;;
esac
if [ -n "$MEMK" ]; then
    G="$DOCS/save/000000099-HLTEST/BALDUR.gam"
    python3 -I "$SRC/tools/healloop/gam_mem.py" "$G" "$G.new" 0 0 0 "$MEMK" "$MEMM" > /dev/null && mv -f "$G.new" "$G" || exit 1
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
# loop: "Heal Party on Rest" on (the reported case); heal: off, so one rest round shows the innate heals in the HP
[ "$MODE" = loop ] && hpr=1 || hpr=0
echo "SetPrivateProfileString('Game Options','Heal Party on Rest','$hpr')" >> "$DOCS/Baldur.lua"
unset IEX_ENGINE_FIXES IEX_ENGINE_FIXES_OFF
[ "$FIX" = off ] && export IEX_ENGINE_FIXES_OFF=innateHealLoop
iex_guard_docs "$DOCS"
[ "$PLAT" = linux ] && iex_exec_bit "$PWD"
rm -f IEX/healloop_status.txt IEX/healloop_out.txt IEX.log gamescope.display

status() { [ -f IEX/healloop_status.txt ] && tr -d '\r' < IEX/healloop_status.txt | tail -1; }
# the game process started from this folder
own() { pgrep -f "$BIN" | while read -r p; do
    [ "$(readlink /proc/$p/cwd 2>/dev/null)" = "$PWD" ] && echo "$p"; done; }
cputicks() { local p t=0; for p in $(own); do t=$((t + $(awk '{print $14 + $15}' /proc/$p/stat 2>/dev/null || echo 0))); done; echo $t; }
export IEX_SKIP_INTRO=1 IEX_FIX_DEBUG=1
if [ "$PLAT" != linux ]; then
    setsid gamescope --backend headless -W 1280 -H 720 -- \
        sh -c 'echo "$DISPLAY" > gamescope.display; unset WAYLAND_DISPLAY; wine IEXLauncher.exe; wineserver -w' > game.out 2>&1 &
else
    setsid gamescope --backend headless -W 1280 -H 720 -- \
        sh -c 'echo "$DISPLAY" > gamescope.display; unset WAYLAND_DISPLAY; exec ./iex-launch.sh' > game.out 2>&1 &
fi
PID=$!
t0=$(date +%s); last=0; result=timeout; sinkcheck=""; restAt=""; spin=""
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
                sinkid=$(pactl list short sinks | awk -v s=$SINK '$2==s{printf "%s ", $1}')
                streams=$(pactl list sink-inputs 2>/dev/null | awk -v b="$BIN" '/^Sink Input/{id=$3} /Sink:/{sk=$2} index($0, "application.process.binary = \"" b "\"") || index($0, "application.name = \"" b "\""){print id" sink "sk}')
                sinkcheck="null sink $SINK id=$sinkid; game streams: ${streams:-none (OpenAL null backend)}"
            fi ;;
        resting|calling)
            [ -z "$restAt" ] && restAt=$now
            if [ $((now - restAt)) -ge "$HANG" ]; then
                c0=$(cputicks); sleep 5; c1=$(cputicks)
                spin="game CPU over 5 s: $(( (c1 - c0) * 100 / $(getconf CLK_TCK) / 5 ))% of one core"
                result="hang (still $st after $HANG s; $spin)"
                break
            fi ;;
        DONE*) sleep 1; result=done; break ;;
        "save not found"*|*"load error"*) result="$st"; break ;;
    esac
done
for p in $(own); do kill "$p" 2>/dev/null; done
kill -- -$PID 2>/dev/null; sleep 2
for p in $(own); do kill -9 "$p" 2>/dev/null; done
kill -0 $PID 2>/dev/null && kill -9 -- -$PID 2>/dev/null
{ echo "run $TAG : $result, status '$(status)'"; echo "audio: $sinkcheck"; [ -f IEX/healloop_out.txt ] && tr -d '\r' < IEX/healloop_out.txt; } > "$OUT/$TAG.txt"
[ -f IEX.log ] && tr -d '\r' < IEX.log > "$OUT/$TAG.IEX.log"
echo "$TAG : $result, $(( $(date +%s) - t0 )) s -> $OUT/$TAG.txt"
