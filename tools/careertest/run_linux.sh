#!/bin/bash
# Career rules in-game test (tools/careertest/probe/ct_body.lua, docs/MODDERS.md "Career rules"), native Linux.
#   bash tools/careertest/run_linux.sh <world|reload|create|control> [tag]
# world: the cases on Player1 of the "Chapter 1 Start" save (as "CAREER"), then SaveGame(9); reload: loads that save
# (keep the docs folder between the two runs); create / control: a new character on IEX's Race & Class screen
# with the test Warlock choice (probe/cg_body.lua) / a plain Fighter/Thief. Private copy of the vanilla test game with IEX files, IEXMULTI.2DA
# and the test tables of make_tables.py. Guards as tools/freekits: private copy, no audio, no movies, test screen
# (virtual display :99), timeout, only the game started here is killed. CT_ONLY="FW W" runs those cases.
#   IEX_LINUX_BUILD  folder with libiex.so (default $IEX_BUILD_ROOT/career)
. "$(cd "$(dirname "$0")" && pwd)/../linux/env.sh"
set -u
SRC="$(cd "$(dirname "$0")/../.." && pwd)"
MODE="${1:-world}"
TAG="${2:-$MODE}"
BASE="${CT_BASE:-$IEX_DATA/testgame/bg2ee-linux-2.7.3}"
SAVE="000000007-Chapter 1 Start"
BUILD="${IEX_LINUX_BUILD:-$IEX_BUILD_ROOT/career}"
COPY="$IEX_GAMES/career"
OUT="$IEX_DATA/careertest"
NAME="Baldur's Gate II - Enhanced Edition (IEX career linux)"
DOCS="$HOME/.local/share/$NAME"
TIMEOUT="${CT_TIMEOUT:-2400}"
BODY="$SRC/tools/careertest/probe/ct_body.lua"

case "${DISPLAY:-}" in ""|:0|:0.0) echo "run it on a virtual display (Xvfb :99 + DISPLAY=:99), not on :0"; exit 1 ;; esac
case "$MODE" in world|reload|create|control) ;; *) echo "mode: world, reload, create or control"; exit 1 ;; esac
case "$MODE" in create|control) BODY="$SRC/tools/careertest/probe/cg_body.lua" ;; esac
for f in "$BUILD/libiex.so" "$BASE/chitin.key" "$SRC/weidu/IEX/multiclass/iexmulti.2da" "$IEX_DOCSRC/save/$SAVE/BALDUR.SAV"; do
    [ -e "$f" ] || { echo "missing: $f"; exit 1; }
done
mkdir -p "$OUT"
[ -f "$COPY/chitin.key" ] || python3 -I "$SRC/tools/difftest/make_copy.py" "$BASE" "$COPY" || exit 1
cd "$COPY" || exit 1
[ -f steam_appid.txt ] && mv -f steam_appid.txt steam_appid.txt.disabled
mkdir -p override override_off
for f in override/M_*.lua; do
    case "$f" in override/M_CT.lua) ;; *) [ -f "$f" ] && mv -f "$f" override_off/ ;; esac
done
cp "$SRC/weidu/IEX/multiclass/iexmulti.2da" override/IEXMULTI.2DA
cp "$BUILD/libiex.so" .
mkdir -p IEX/engine
cp "$SRC"/lua/*.lua IEX/ && cp "$SRC"/engine/*.iexd IEX/engine/ && cp "$SRC"/ui/*.menu override/
cp "$SRC/tools/linux/iex-launch.sh" .
# probe (body run inside load() + pcall: a load error never stops the game)
python3 -I "$SRC/tools/careertest/make_tables.py" "$BASE" override || exit 1
cp "$SRC/tools/morpheus/FSPROBE.menu" override/
python3 -I - "$BODY" override/M_CT.lua "$MODE" "${CT_ONLY:-}" <<'PY'
import sys
body = open(sys.argv[1]).read()
only = sys.argv[4].split()
sel = ("CT_ONLY = {%s}\n" % ", ".join("['%s'] = true" % c for c in only)) if only else ""
open(sys.argv[2], 'w').write("CT_MODE = '%s'\n" % sys.argv[3] + ("CG_CONTROL = true\n" if sys.argv[3] == "control" else "") + sel +
    "local src = [==========[\n" + body + "\n]==========]\n"
    "local fn, err = (loadstring or load)(src, '=ct')\nlocal ok = fn ~= nil\n"
    "if fn then ok, err = pcall(fn) end\n"
    "if not ok and IEX_Log then pcall(IEX_Log, '[CT] load error ' .. tostring(err)) end\n")
PY
printf 'engine_name = "%s"\nengine_mode = 1 -- 0 = BGEE, 1 = BG2EE, 2 = IWDEE\n' "$NAME" > engine.lua
mkdir -p "$DOCS/save"
if [ "$MODE" = world ]; then rm -rf "$DOCS/save/"*; cp -r "$IEX_DOCSRC/save/$SAVE" "$DOCS/save/000000099-CAREER"; fi
cat > "$DOCS/Baldur.lua" <<LUA
SetPrivateProfileString('Language','Text','en_US')
SetPrivateProfileString('Program Options','Disable Movies','1')
SetPrivateProfileString('IEX','Skip Intro Movies','1')
SetPrivateProfileString('MOVIES','BLACKPIT','1')
SetPrivateProfileString('MOVIES','INTRO15F','1')
SetPrivateProfileString('MOVIES','LOGO','1')
SetPrivateProfileString('MOVIES','INTRO','1')
SetPrivateProfileString('Game Options','Auto Pause State','0')
LUA
rm -f IEX/career_status.txt IEX/career_out.txt IEX.log

status() { tail -1 IEX/career_status.txt 2>/dev/null; }
export IEX_SKIP_INTRO=1
iex_guard_docs "$DOCS"; iex_exec_bit "$PWD"
./iex-launch.sh > game.out 2>&1 &
PID=$!
t0=$(date +%s); win=""; last=0; since=0; result=timeout
while [ $(( $(date +%s) - t0 )) -lt $TIMEOUT ]; do
    sleep 0.3
    kill -0 $PID 2>/dev/null || { result="exited ($(status))"; break; }
    now=$(date +%s)
    # the window is looked up again: SDL may replace the first window it creates
    if [ -z "$win" ] || [ $((now % 5)) -eq 0 ]; then
        w=$(xdotool search --pid $PID 2>/dev/null | tail -1)
        if [ -n "$w" ] && [ "$w" != "$win" ]; then win=$w; iex_window "$win"; fi
    fi
    st=$(status)
    case "$st" in
        *"- keys")
            [ $since -eq 0 ] && since=$now
            if [ $((now - since)) -ge 5 ] && [ $((now - last)) -ge 1 ] && [ -n "$win" ]; then
                xdotool key --window "$win" F11; last=$now
            fi ;;
        DONE*) result=done; break ;;
        "save not found"*|*"load error"*|"chargen stuck"*) result="$st"; break ;;
        *) since=0 ;;
    esac
done
kill $PID 2>/dev/null; sleep 1; kill -9 $PID 2>/dev/null
{ echo "run $TAG ($MODE): $result, status '$(status)'"; cat IEX/career_out.txt 2>/dev/null; } > "$OUT/$TAG.txt"
cp IEX.log "$OUT/$TAG.IEX.log" 2>/dev/null
cp game.out "$OUT/$TAG.game.out" 2>/dev/null
echo "$TAG : $result, status '$(status)', $(( $(date +%s) - t0 )) s -> $OUT/$TAG.txt"
