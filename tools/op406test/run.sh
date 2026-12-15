#!/bin/bash
# Opcode 406 / 407 test (docs/OP406_407.md) on a virtual display: the game runs inside a headless gamescope (never
# on the desktop). Fresh private copy of a test game with IEX, this branch's build, Lua and engine description, the
# probe (tools/op406test/probe), OlvynSpells' own spell files (MESpells/New_Spells at e6b5f74) and a marker spell.
#   bash tools/op406test/run.sh linux|wine world [tag]
#   bash tools/op406test/run.sh linux|wine reload [tag] <world tag>   (loads the save the world run wrote)
# Paths come from tools/linux/env.sh (IEX_DATA, IEX_GAMES, IEX_DOCSRC; all overridable).
#   OPT_BASE / OPT_WIN_BASE    source game (defaults $IEX_DATA/testgame/bg2ee-linux-2.7.3 / bg2ee-2.7.3; only read)
#   OPT_BUILD / OPT_WIN_BUILD  folder with libiex.so / IEX.dll + IEXLauncher.exe ($IEX_BUILD_ROOT/op406, $IEX_DATA/win-build/op406)
#   OPT_OLVYN   OlvynSpells MESpells folder ($IEX_DATA/mods/olvynspells/src/OlvynChuru-OlvynSpells-e6b5f74/MESpells)
#   OPT_X, OPT_Y  where Player1 stands for the 406 screenshots (default: where it is)
#   OPT_P2DX, OPT_P2DY  Player2's offset from it (default 10, 25)
#   OPT_CASES   eeex: only the EEex 1.3.1 opcode cases (L to W) and H
#   OPT_TIMEOUT seconds (default 420)
# Progress: $IEX_DATA/op406test/<tag>.progress (one dated line per status change; a watchdog can test its age).
# Silence: OpenAL null backend, volumes 0, Wine without audio drivers, and a dedicated PipeWire null sink (PULSE_SINK);
# every stream of the game is checked to be on it (pactl list sink-inputs) and the sink is unloaded at the end.
# Guards: no startup movies, keys only go to gamescope's own X server, only the game started here is killed. The probe
# saves once (SaveGame(9), world mode) into this run's own Documents folder.
. "$(cd "$(dirname "$0")" && pwd)/../linux/env.sh"
set -u
SRC="$(cd "$(dirname "$0")/../.." && pwd)"
PLAT="${1:-linux}"
MODE="${2:-world}"
TAG="$PLAT-$MODE-${3:-$(date +%m%d-%H%M%S)}"
WORLDTAG="${4:-}"
case "$PLAT" in linux|wine) ;; *) echo "platform: linux or wine"; exit 1 ;; esac
case "$MODE" in world|reload) ;; *) echo "mode: world or reload"; exit 1 ;; esac
OUT="$IEX_DATA/op406test"
TIMEOUT="${OPT_TIMEOUT:-420}"
OLVYN="${OPT_OLVYN:-$IEX_DATA/mods/olvynspells/src/OlvynChuru-OlvynSpells-e6b5f74/MESpells}"
NAME="Baldur's Gate II - Enhanced Edition (IEX op406test $TAG)"
if [ "$PLAT" = linux ]; then
    BASE="${OPT_BASE:-$IEX_DATA/testgame/bg2ee-linux-2.7.3}"
    BUILD="${OPT_BUILD:-$IEX_BUILD_ROOT/op406}"
    GAME="$IEX_GAMES/op406test"
    DOCROOT="$HOME/.local/share"
    BIN="$BUILD/libiex.so"
else
    BASE="${OPT_WIN_BASE:-$IEX_DATA/testgame/bg2ee-2.7.3}"
    BUILD="${OPT_WIN_BUILD:-$IEX_DATA/win-build/op406}"
    GAME="$IEX_GAMES/op406test-win"
    export WINEPREFIX="${IEX_WINEPREFIX:-$IEX_DATA/wine/iex}" WINEDEBUG=-all
    export WINEDLLOVERRIDES="winepulse.drv,winealsa.drv,wineoss.drv=d;mscoree,mshtml="
    DOCROOT="$WINEPREFIX/drive_c/users/$USER/Documents"
    BIN="$BUILD/IEX.dll"
    [ -d "$WINEPREFIX/drive_c" ] || { echo "no Wine prefix $WINEPREFIX (tools/damagetest/run_wine.sh makes it)"; exit 1; }
fi
DOCS="$DOCROOT/$NAME"
command -v gamescope >/dev/null || { echo "gamescope not found"; exit 1; }
[ -f "$BIN" ] || { echo "missing: $BIN"; exit 1; }
[ -d "$OLVYN/New_Spells" ] || { echo "missing: $OLVYN/New_Spells"; exit 1; }
if [ "$MODE" = reload ]; then
    [ -n "$WORLDTAG" ] || { echo "reload needs the world run's tag"; exit 1; }
    WDOCS="$DOCROOT/Baldur's Gate II - Enhanced Edition (IEX op406test $WORLDTAG)"
    QSAVE=$(ls -d "$WDOCS"/save/*/ 2>/dev/null | grep -v "OPTEST" | head -1)
    [ -n "$QSAVE" ] || { echo "no save written by $WORLDTAG in $WDOCS/save"; exit 1; }
fi
mkdir -p "$OUT"
PROG="$OUT/$TAG.progress"
progress() { echo "$(date '+%F %T') $*" >> "$PROG"; }
progress "start $TAG"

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
if [ "$PLAT" = linux ]; then
    cp "$BUILD/libiex.so" . && cp "$SRC/tools/linux/iex-launch.sh" . && chmod +x iex-launch.sh
else
    cp "$BUILD/IEX.dll" "$BUILD/IEXLauncher.exe" .
fi
cp "$SRC"/lua/*.lua IEX/ && cp "$SRC"/engine/*.iexd IEX/engine/ && cp "$SRC"/ui/*.menu override/
# OlvynSpells' spell files as they are in the mod (no WeiDU patch), upper-case names
for f in MEETHREO MEUNSTUC MEPERMLS MEPERMLU MEGHOWLK MEGHOWST MEWI352D; do
    src=$(ls "$OLVYN/New_Spells/" | grep -ix "$f.spl" | head -1)
    [ -n "$src" ] && cp "$OLVYN/New_Spells/$src" "override/$f.SPL" || echo "missing Olvyn file $f.SPL"
done
python3 -I "$SRC/tools/op406test/make_spl.py" override
python3 -I - "$SRC/tools/op406test/probe/op_body.lua" override/M_OPT.lua "$MODE" "${OPT_X:-}" "${OPT_Y:-}" "${OPT_P2DX:-}" "${OPT_P2DY:-}" "${OPT_CASES:-}" <<'PY'
import sys
body = open(sys.argv[1]).read()
pre = "OPT = OPT or {}\nOPT.MODE = '%s'\n" % sys.argv[3]
if sys.argv[4]: pre += "OPT.X = %d\n" % int(sys.argv[4])
if sys.argv[5]: pre += "OPT.Y = %d\n" % int(sys.argv[5])
if sys.argv[6]: pre += "OPT.P2DX = %d\n" % int(sys.argv[6])
if sys.argv[7]: pre += "OPT.P2DY = %d\n" % int(sys.argv[7])
if sys.argv[8]: pre += "OPT.CASES = '%s'\n" % sys.argv[8].replace("'", "")
open(sys.argv[2], 'w').write(pre + "local src = [==========[\n" + body + "\n]==========]\n"
    "local fn, err = (loadstring or load)(src, '=opt')\nlocal ok = fn ~= nil\n"
    "if fn then ok, err = pcall(fn) end\n"
    "if not ok and IEX_Log then pcall(IEX_Log, '[OPT] load error ' .. tostring(err)) end\n")
PY
cp "$SRC/tools/op406test/probe/OPT.menu" override/
if [ "$PLAT" = linux ]; then
    printf 'engine_name = "%s"\nengine_mode = 1 -- 0 = BGEE, 1 = BG2EE, 2 = IWDEE\n' "$NAME" > engine.lua
else
    printf 'engine_name = "%s"\r\nengine_mode = 1 -- 0 = BGEE, 1 = BG2EE, 2 = IWDEE\r\n' "$NAME" > engine.lua
fi
rm -rf "$DOCS"; mkdir -p "$DOCS/save"
if [ "$MODE" = world ]; then
    cp -r "$IEX_DOCSRC/save/000000007-Chapter 1 Start" "$DOCS/save/000000099-OPTEST"
else
    cp -r "$QSAVE" "$DOCS/save/000000098-OPRELOAD"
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
iex_guard_docs "$DOCS"; [ "$PLAT" = linux ] && iex_exec_bit "$PWD"
rm -f IEX/op406test_status.txt IEX/op406test_out.txt IEX.log gamescope.display

status() { [ -f IEX/op406test_status.txt ] && tr -d '\r' < IEX/op406test_status.txt | tail -1; }
win() { DISPLAY="$1" xdotool search --name "Baldur" 2>/dev/null; }
key() {  # $1 key, to every game window of gamescope's own X server
    [ -s gamescope.display ] || return
    local d w; d=$(cat gamescope.display)
    for w in $(win "$d"); do DISPLAY="$d" xdotool key --window "$w" "$1"; done
}
export IEX_SKIP_INTRO=1
if [ "$PLAT" = linux ]; then
    setsid gamescope --backend headless -W 1280 -H 720 -- \
        sh -c 'echo "$DISPLAY" > gamescope.display; unset WAYLAND_DISPLAY; exec ./iex-launch.sh' > game.out 2>&1 &
else
    setsid gamescope --backend headless -W 1280 -H 720 -- \
        sh -c 'echo "$DISPLAY" > gamescope.display; unset WAYLAND_DISPLAY; wine IEXLauncher.exe; wineserver -w' > game.out 2>&1 &
fi
PID=$!
t0=$(date +%s); last=0; result=timeout; sinkcheck=""; shots=""; prev=""
while [ $(( $(date +%s) - t0 )) -lt $TIMEOUT ]; do
    sleep 0.5
    kill -0 $PID 2>/dev/null || { result="exited ($(status))"; break; }
    st=$(status)
    now=$(date +%s)
    [ "$st" != "$prev" ] && { progress "status: $st"; prev="$st"; }
    case "$st" in
        *"screen ready"*|loading*|"main file loaded"|"opening load screen"|reloading*)
            if [ $((now - last)) -ge 3 ]; then key F11; last=$now; fi ;;
        world*|SHOT*)
            if [ -z "$sinkcheck" ]; then
                sinkid=$(pactl list short sinks | awk -v s=$SINK '$2==s{printf "%s ", $1}')
                streams=$(pactl list sink-inputs 2>/dev/null | awk '/^Sink Input/{id=$3} /Sink:/{sk=$2} /application.process.binary = "(BaldursGateII|Baldur.exe)"|application.name = ".*(Baldur|IEX).*"/{print id" sink "sk}')
                sinkcheck="null sink $SINK id=$sinkid; game streams: ${streams:-none (OpenAL null backend)}"
                progress "audio: $sinkcheck"
            fi
            case "$st" in SHOT*)
                n=$(echo "$st" | awk '{print $2}')
                case " $shots " in *" $n "*) ;; *) sleep 0.7; key Print; shots="$shots $n"; progress "screenshot $n" ;; esac ;;
            esac ;;
        DONE*) result="$st"; break ;;
        *"not found"*|*"load error"*) result="$st"; break ;;
    esac
done
progress "end: $result"
own() { pgrep -f "BaldursGateII|Baldur.exe" | while read -r p; do
    [ "$(readlink /proc/$p/cwd 2>/dev/null)" = "$PWD" ] && echo "$p"; done; }
for p in $(own); do kill "$p" 2>/dev/null; done
kill -- -$PID 2>/dev/null; sleep 2
for p in $(own); do kill -9 "$p" 2>/dev/null; done
kill -0 $PID 2>/dev/null && kill -9 -- -$PID 2>/dev/null
{ echo "run $TAG : $result"; echo "audio: $sinkcheck"; [ -f IEX/op406test_out.txt ] && tr -d '\r' < IEX/op406test_out.txt; } > "$OUT/$TAG.txt"
[ -f IEX.log ] && tr -d '\r' < IEX.log > "$OUT/$TAG.IEX.log"
i=0
while IFS= read -r f; do
    [ -f "$f" ] && { i=$((i+1)); cp "$f" "$OUT/$TAG-shot$i.${f##*.}"; }
done < <(ls -tr "$DOCS"/ScrnShot/* "$DOCS"/screenshots/* "$DOCS"/*.bmp "$DOCS"/*.png 2>/dev/null)
progress "done: $OUT/$TAG.txt, $i screenshots"
echo "$TAG : $result, $(( $(date +%s) - t0 )) s -> $OUT/$TAG.txt"
