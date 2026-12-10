#!/bin/bash
# Damage listener / critical hit stats / item charges test, native Linux (CachyOS): private copy of the vanilla Linux
# BG2EE 2.7.3 test game with IEX files copied in, the probe (tools/damagetest/probe), its test resources (make_res.py:
# test items and spells, STATS.IDS / X-STATS.2DA as weidu/IEX/IEX.tp2 writes them, since Linux WeiDU is not
# installed) and the "Chapter 1 Start" save.
#   bash tools/damagetest/run_linux.sh [tag]
# Paths come from tools/linux/env.sh (IEX_DATA, IEX_GAMES, IEX_DOCSRC, IEX_BUILD_ROOT; all overridable).
#   IEX_LINUX_BUILD   folder holding libiex.so (default $IEX_BUILD_ROOT/dmg)
#   DMG_BASE          source game (default $IEX_DATA/testgame/bg2ee-linux-2.7.3)
#   DMG_STATS_IDS     a STATS.IDS to start from (default: the one in $IEX_DATA/testgame/critcharge-bg2ee/override)
#   DMG_OBJECT_IDS    an OBJECT.IDS to start from (default: the same folder's object.ids)
# Guards: private copy (make_copy.py: hardlinks for read-only data only), steam_appid.txt disabled, audio off
# (OpenAL null backend + volumes 0), no startup movies, the window goes to the test screen (env.sh) and only gets
# background key events (xdotool --window), timeout, the probe never saves, only the game started here is killed.
. "$(cd "$(dirname "$0")" && pwd)/../linux/env.sh"
set -u
SRC="$(cd "$(dirname "$0")/../.." && pwd)"
BASE="${DMG_BASE:-$IEX_DATA/testgame/bg2ee-linux-2.7.3}"
STATS_IDS="${DMG_STATS_IDS:-$IEX_DATA/testgame/critcharge-bg2ee/override/stats.ids}"
OBJECT_IDS="${DMG_OBJECT_IDS:-$IEX_DATA/testgame/critcharge-bg2ee/override/object.ids}"
SAVE="000000007-Chapter 1 Start"
BUILD="${IEX_LINUX_BUILD:-$IEX_BUILD_ROOT/dmg}"
COPY="$IEX_GAMES/damagetest"
OUT="$IEX_DATA/damagetest"
NAME="Baldur's Gate II - Enhanced Edition (IEX damagetest linux)"
DOCS="$HOME/.local/share/$NAME"
TIMEOUT="${DMG_TIMEOUT:-600}"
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
    case "$f" in override/M_DMG*.lua) ;; *) [ -f "$f" ] && mv -f "$f" override_off/ ;; esac
done
python3 -I "$SRC/tools/damagetest/make_res.py" override "$STATS_IDS" "$OBJECT_IDS" || exit 1
cp "$BUILD/libiex.so" .
mkdir -p IEX/engine
cp "$SRC"/lua/*.lua IEX/ && cp "$SRC"/engine/*.iexd IEX/engine/ && cp "$SRC"/ui/*.menu override/
cp "$SRC/tools/linux/iex-launch.sh" .
# probe (body run inside load() + pcall: a load error never stops the game)
python3 -I - "$SRC/tools/damagetest/probe/dmg_body.lua" override/M_DMG.lua <<'PY'
import sys
body = open(sys.argv[1]).read()
open(sys.argv[2], 'w').write("local src = [==========[\n" + body + "\n]==========]\n"
    "local fn, err = (loadstring or load)(src, '=dmg')\nlocal ok = fn ~= nil\n"
    "if fn then ok, err = pcall(fn) end\n"
    "if not ok and IEX_Log then pcall(IEX_Log, '[DMG] load error ' .. tostring(err)) end\n")
PY
cp "$SRC/tools/damagetest/probe/DMG.menu" override/
printf 'engine_name = "%s"\nengine_mode = 1 -- 0 = BGEE, 1 = BG2EE, 2 = IWDEE\n' "$NAME" > engine.lua
mkdir -p "$DOCS/save"
rm -rf "$DOCS/save/"*
cp -r "$IEX_DOCSRC/save/$SAVE" "$DOCS/save/000000099-DAMAGETEST"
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
rm -f IEX/damagetest_status.txt IEX/damagetest_out.txt IEX.log

status() { tail -1 IEX/damagetest_status.txt 2>/dev/null; }
export IEX_SKIP_INTRO=1
export IEX_CUMULATIVE_CASTER_LEVEL=1 # off by default; the probe checks the stacking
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
{ echo "run $TAG : $result, status '$(status)'"; cat IEX/damagetest_out.txt 2>/dev/null; } > "$OUT/$TAG.txt"
cp IEX.log "$OUT/$TAG.IEX.log" 2>/dev/null
cloud=$(grep -l '\.cloud:' ./*.log "$DOCS"/*.log 2>/dev/null | wc -l)
echo "$TAG : $result, status '$(status)', $(( $(date +%s) - t0 )) s, .cloud: log files $cloud -> $OUT/$TAG.txt"
