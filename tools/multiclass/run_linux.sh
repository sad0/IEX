#!/bin/bash
# Multiclass phase 1 in-game test, native Linux (native Linux desktop): private copy of the vanilla Linux BG2EE 2.7.3 test game
# with IEX files copied in, IEXMULTI.2DA (weidu/IEX/multiclass/iexmulti.2da, as the installer will write it), the
# probe (tools/multiclass/probe) and the "Chapter 1 Start" save. See docs/MULTICLASS.md.
#   bash tools/multiclass/run_linux.sh [tag]
# Paths come from tools/linux/env.sh (IEX_DATA, IEX_GAMES, IEX_DOCSRC, IEX_BUILD_ROOT; all overridable).
#   IEX_LINUX_BUILD   folder holding libiex.so (default $IEX_BUILD_ROOT/mc)
#   MC_BASE           source game (default $IEX_DATA/testgame/bg2ee-linux-2.7.3)
# Guards as tools/damagetest/run_linux.sh: private copy, steam_appid.txt disabled, audio off, no movies, test
# screen, background key events only, timeout, the probe never saves, only the game started here is killed.
. "$(cd "$(dirname "$0")" && pwd)/../linux/env.sh"
set -u
SRC="$(cd "$(dirname "$0")/../.." && pwd)"
BASE="${MC_BASE:-$IEX_DATA/testgame/bg2ee-linux-2.7.3}"
SAVE="000000007-Chapter 1 Start"
BUILD="${IEX_LINUX_BUILD:-$IEX_BUILD_ROOT/mc}"
COPY="$IEX_GAMES/multiclass"
OUT="$IEX_DATA/multiclass"
NAME="Baldur's Gate II - Enhanced Edition (IEX multiclass linux)"
DOCS="$HOME/.local/share/$NAME"
TIMEOUT="${MC_TIMEOUT:-300}"
TAG="${1:-linux-$(date +%m%d-%H%M)}"

for f in "$BUILD/libiex.so" "$BASE/chitin.key" "$SRC/weidu/IEX/multiclass/iexmulti.2da" "$IEX_DOCSRC/save/$SAVE/BALDUR.SAV"; do
    [ -e "$f" ] || { echo "missing: $f"; exit 1; }
done
mkdir -p "$OUT"
[ -f "$COPY/chitin.key" ] || python3 -I "$SRC/tools/difftest/make_copy.py" "$BASE" "$COPY" || exit 1
cd "$COPY" || exit 1
[ -f steam_appid.txt ] && mv -f steam_appid.txt steam_appid.txt.disabled
mkdir -p override override_off
for f in override/M_*.lua; do
    case "$f" in override/M_MC*.lua) ;; *) [ -f "$f" ] && mv -f "$f" override_off/ ;; esac
done
# Under the name the installer gives it.
cp "$SRC/weidu/IEX/multiclass/iexmulti.2da" override/IEXMULTI.2DA
cp "$BUILD/libiex.so" .
mkdir -p IEX/engine
cp "$SRC"/lua/*.lua IEX/ && cp "$SRC"/engine/*.iexd IEX/engine/ && cp "$SRC"/ui/*.menu override/
cp "$SRC/tools/linux/iex-launch.sh" .
# probe (body run inside load() + pcall: a load error never stops the game)
python3 -I - "$SRC/tools/multiclass/probe/mc_body.lua" override/M_MC.lua <<'PY'
import sys
body = open(sys.argv[1]).read()
open(sys.argv[2], 'w').write("local src = [==========[\n" + body + "\n]==========]\n"
    "local fn, err = (loadstring or load)(src, '=mc')\nlocal ok = fn ~= nil\n"
    "if fn then ok, err = pcall(fn) end\n"
    "if not ok and IEX_Log then pcall(IEX_Log, '[MC] load error ' .. tostring(err)) end\n")
PY
cp "$SRC/tools/multiclass/probe/MC.menu" override/
printf 'engine_name = "%s"\nengine_mode = 1 -- 0 = BGEE, 1 = BG2EE, 2 = IWDEE\n' "$NAME" > engine.lua
mkdir -p "$DOCS/save"
rm -rf "$DOCS/save/"*
cp -r "$IEX_DOCSRC/save/$SAVE" "$DOCS/save/000000099-MULTICLASS"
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
rm -f IEX/multiclass_status.txt IEX/multiclass_out.txt IEX.log

status() { tail -1 IEX/multiclass_status.txt 2>/dev/null; }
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
{ echo "run $TAG : $result, status '$(status)'"; cat IEX/multiclass_out.txt 2>/dev/null; } > "$OUT/$TAG.txt"
cp IEX.log "$OUT/$TAG.IEX.log" 2>/dev/null
cloud=$(grep -l '\.cloud:' ./*.log "$DOCS"/*.log 2>/dev/null | wc -l)
echo "$TAG : $result, status '$(status)', $(( $(date +%s) - t0 )) s, .cloud: log files $cloud -> $OUT/$TAG.txt"
