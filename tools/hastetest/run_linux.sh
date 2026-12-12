#!/bin/bash
# Damage dice / metamagic hooks / IEX_HASTE_LEVEL test, native Linux (CachyOS), HEADLESS: the game runs on its own
# Xvfb display (never John's screen, keyboard or mouse). Private copy of the vanilla Linux BG2EE 2.7.3 test game with
# IEX files copied in, the probe (tools/hastetest/probe), its test resources (make_res.py: STATS.IDS / X-STATS.2DA as
# weidu/IEX/IEX.tp2 writes them, IEXHASTE.2DA, SPLPROT.2DA + one row, stand-in spells) and the "Chapter 1 Start" save.
#   bash tools/hastetest/run_linux.sh [tag]
# Paths come from tools/linux/env.sh (IEX_DATA, IEX_GAMES, IEX_DOCSRC, IEX_BUILD_ROOT; all overridable).
#   IEX_LINUX_BUILD   folder holding libiex.so (default $IEX_BUILD_ROOT/haste)
#   HST_DISPLAY       Xvfb display number (default :87)
#   DCE_BASE          source game (default $IEX_DATA/testgame/bg2ee-linux-2.7.3)
#   DCE_STATS_IDS     a STATS.IDS to start from (default: the one in $IEX_DATA/testgame/critcharge-bg2ee/override)
#   DCE_OBJECT_IDS    an OBJECT.IDS to start from (default: the same folder's object.ids)
#   HST_ONLY          meta = only the Silent Spell / Distant / Reach / Lingering phase, stats = only the extended
#                     stats in CheckStat... phase (default: every phase)
# Guards: private copy (make_copy.py: hardlinks for read-only data only), steam_appid.txt disabled, audio off
# (OpenAL null backend + volumes 0), no startup movies, own Xvfb display (key events with xdotool --window there),
# timeout, the probe never saves, only the game and the Xvfb started here are killed.
IEX_WIN_X=0 IEX_WIN_Y=0  # inside our Xvfb screen
. "$(cd "$(dirname "$0")" && pwd)/../linux/env.sh"
set -u
# Headless: our own X server, whatever env.sh set.
HST_DISPLAY="${HST_DISPLAY:-:87}"
Xvfb "$HST_DISPLAY" -screen 0 1280x1024x24 -nolisten tcp >/dev/null 2>&1 &
XVFB=$!
trap 'kill $XVFB 2>/dev/null' EXIT
export DISPLAY="$HST_DISPLAY"
sleep 1
SRC="$(cd "$(dirname "$0")/../.." && pwd)"
BASE="${DCE_BASE:-$IEX_DATA/testgame/bg2ee-linux-2.7.3}"
STATS_IDS="${DCE_STATS_IDS:-$IEX_DATA/testgame/critcharge-bg2ee/override/stats.ids}"
OBJECT_IDS="${DCE_OBJECT_IDS:-$IEX_DATA/testgame/critcharge-bg2ee/override/object.ids}"
SAVE="000000007-Chapter 1 Start"
BUILD="${IEX_LINUX_BUILD:-$IEX_BUILD_ROOT/haste}"
COPY="$IEX_GAMES/hastetest"
OUT="$IEX_DATA/hastetest"
NAME="Baldur's Gate II - Enhanced Edition (IEX hastetest linux)"
DOCS="$HOME/.local/share/$NAME"
TIMEOUT="${DCE_TIMEOUT:-900}"
TAG="${1:-linux-$(date +%m%d-%H%M)}"

for f in "$BUILD/libiex.so" "$BASE/chitin.key" "$STATS_IDS" "$OBJECT_IDS" "$IEX_DOCSRC/save/$SAVE/BALDUR.SAV"; do
    [ -e "$f" ] || { echo "missing: $f"; exit 1; }
done
mkdir -p "$OUT"
[ -f "$COPY/chitin.key" ] || python3 -I "$SRC/tools/difftest/make_copy.py" "$BASE" "$COPY" || exit 1
cd "$COPY" || exit 1
[ -f steam_appid.txt ] && mv -f steam_appid.txt steam_appid.txt.disabled
mkdir -p override override_off
for f in override/M_*.lua; do
    case "$f" in override/M_HST*.lua) ;; *) [ -f "$f" ] && mv -f "$f" override_off/ ;; esac
done
python3 -I "$SRC/tools/hastetest/make_res.py" override "$BASE" "$STATS_IDS" "$OBJECT_IDS" || exit 1
cp "$BUILD/libiex.so" .
mkdir -p IEX/engine
cp "$SRC"/lua/*.lua IEX/ && cp "$SRC"/engine/*.iexd IEX/engine/ && cp "$SRC"/ui/*.menu override/
cp "$SRC/tools/linux/iex-launch.sh" .
# probe (body run inside load() + pcall: a load error never stops the game)
python3 -I - "$SRC/tools/hastetest/probe/hst_body.lua" override/M_HST.lua <<'PY'
import sys
body = open(sys.argv[1]).read()
open(sys.argv[2], 'w').write("local src = [==========[\n" + body + "\n]==========]\n"
    "local fn, err = (loadstring or load)(src, '=hst')\nlocal ok = fn ~= nil\n"
    "if fn then ok, err = pcall(fn) end\n"
    "if not ok and IEX_Log then pcall(IEX_Log, '[HST] load error ' .. tostring(err)) end\n")
PY
cp "$SRC/tools/hastetest/probe/HST.menu" override/
printf 'engine_name = "%s"\nengine_mode = 1 -- 0 = BGEE, 1 = BG2EE, 2 = IWDEE\n' "$NAME" > engine.lua
mkdir -p "$DOCS/save"
rm -rf "$DOCS/save/"*
cp -r "$IEX_DOCSRC/save/$SAVE" "$DOCS/save/000000099-HASTETEST"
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
rm -f IEX/hastetest_status.txt IEX/hastetest_out.txt IEX.log

status() { tail -1 IEX/hastetest_status.txt 2>/dev/null; }
export IEX_SKIP_INTRO=1
iex_guard_docs "$DOCS"; iex_exec_bit "$PWD"
./iex-launch.sh > game.out 2>&1 &
PID=$!
t0=$(date +%s); win=""; last=0; result=timeout
while [ $(( $(date +%s) - t0 )) -lt $TIMEOUT ]; do
    sleep 0.5
    kill -0 $PID 2>/dev/null || { result="exited ($(status))"; break; }
    if [ -z "$win" ]; then
        win=$(xdotool search --pid $PID 2>/dev/null | tail -1)
        [ -n "$win" ] && iex_window "$win"
    fi
    st=$(status)
    now=$(date +%s)
    case "$st" in
        *"screen ready"*|loading*|"main file loaded"|"opening load screen")
            # the window is looked up again each time: SDL may replace the first window it creates
            if [ $((now - last)) -ge 3 ]; then
                win=$(xdotool search --pid $PID 2>/dev/null | tail -1)
                [ -n "$win" ] && { iex_window "$win"; xdotool key --window "$win" F11; }
                last=$now
            fi ;;
        DONE*) result=done; break ;;
        "save not found"*|*"load error"*) result="$st"; break ;;
    esac
done
kill $PID 2>/dev/null; sleep 1; kill -9 $PID 2>/dev/null
{ echo "run $TAG : $result, status '$(status)'"; cat IEX/hastetest_out.txt 2>/dev/null; } > "$OUT/$TAG.txt"
cp IEX.log "$OUT/$TAG.IEX.log" 2>/dev/null
cloud=$(grep -l '\.cloud:' ./*.log "$DOCS"/*.log 2>/dev/null | wc -l)
echo "$TAG : $result, status '$(status)', $(( $(date +%s) - t0 )) s, .cloud: log files $cloud -> $OUT/$TAG.txt"
