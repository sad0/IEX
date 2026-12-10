#!/bin/bash
# Career rules in-game test (tools/careertest/probe/ct_body.lua, docs/MODDERS.md "Career rules"), Windows build under Wine.
#   bash tools/careertest/run_wine.sh <world|reload|create|control> [tag]
# world: the cases on Player1 of the "Chapter 1 Start" save (as "CAREER"), then SaveGame(9); reload: loads that save
# (keep the docs folder between the two runs); create / control: a new character on IEX's Race & Class screen
# with the test Warlock choice (probe/cg_body.lua) / a plain Fighter/Thief. Private copy of the vanilla test game with IEX files, IEXMULTI.2DA
# and the test tables of make_tables.py. Guards as tools/freekits: private copy, no audio, no movies, test screen
# (Xvfb only), timeout, only the game started here is killed. CT_ONLY="FW W" runs those cases.
#   IEX_WIN_BUILD  folder with IEX.dll + IEXLauncher.exe (default $IEX_BUILD_ROOT/win-mingw)
. "$(cd "$(dirname "$0")" && pwd)/../linux/env.sh"
set -u
SRC="$(cd "$(dirname "$0")/../.." && pwd)"
MODE="${1:-world}"
TAG="${2:-win-$MODE}"
BASE="${CT_WIN_BASE:-$IEX_DATA/testgame/bg2ee-2.7.3}"
BUILD="${IEX_WIN_BUILD:-$IEX_BUILD_ROOT/win-mingw}"
SAVE="000000007-Chapter 1 Start"
COPY="$IEX_GAMES/career-win"
OUT="$IEX_DATA/careertest"
export WINEPREFIX="${IEX_WINEPREFIX:-$IEX_DATA/wine/iex}" WINEDEBUG=-all
export WINEDLLOVERRIDES="winepulse.drv,winealsa.drv,wineoss.drv=d;mscoree,mshtml="
NAME="Baldur's Gate II - Enhanced Edition (IEX career win)"
TIMEOUT="${CT_TIMEOUT:-2400}"
BODY="$SRC/tools/careertest/probe/ct_body.lua"

case "${DISPLAY:-}" in ""|:0|:0.0) echo "run it on a virtual display (Xvfb :99 + DISPLAY=:99), not on :0"; exit 1 ;; esac
case "$MODE" in world|reload|create|control) ;; *) echo "mode: world, reload, create or control"; exit 1 ;; esac
case "$MODE" in create|control) BODY="$SRC/tools/careertest/probe/cg_body.lua" ;; esac
for f in "$BUILD/IEX.dll" "$BUILD/IEXLauncher.exe" "$BASE/chitin.key" "$SRC/weidu/IEX/multiclass/iexmulti.2da" \
    "$IEX_DOCSRC/save/$SAVE/BALDUR.SAV"; do
    [ -e "$f" ] || { echo "missing: $f"; exit 1; }
done
mkdir -p "$OUT"
[ -d "$WINEPREFIX/drive_c" ] || { mkdir -p "$WINEPREFIX"; wineboot -i >/dev/null 2>&1; wineserver -w; }
DOCS="$WINEPREFIX/drive_c/users/$USER/Documents/$NAME"
[ -f "$COPY/chitin.key" ] || python3 -I "$SRC/tools/difftest/make_copy.py" "$BASE" "$COPY" || exit 1
cd "$COPY" || exit 1
[ -f steam_appid.txt ] && mv -f steam_appid.txt steam_appid.txt.disabled
[ -f "$WINEPREFIX/drive_c/windows/system32/OpenAL32.dll" ] || { wine oalinst.exe /s >/dev/null 2>&1; wineserver -w; }
mkdir -p override override_off
for f in override/M_*.lua; do
    case "$f" in override/M_CT.lua) ;; *) [ -f "$f" ] && mv -f "$f" override_off/ ;; esac
done
cp "$SRC/weidu/IEX/multiclass/iexmulti.2da" override/IEXMULTI.2DA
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
rm -f IEX.dll IEXLauncher.exe
cp "$BUILD/IEX.dll" "$BUILD/IEXLauncher.exe" .
mkdir -p IEX/engine
cp "$SRC"/lua/*.lua IEX/ && cp "$SRC"/engine/*.iexd IEX/engine/ && cp "$SRC"/ui/*.menu override/
printf 'engine_name = "%s"\r\nengine_mode = 1 -- 0 = BGEE, 1 = BG2EE, 2 = IWDEE\r\n' "$NAME" > engine.lua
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
iex_guard_docs "$DOCS"
rm -f IEX/career_status.txt IEX/career_out.txt IEX.log

status() { [ -f IEX/career_status.txt ] && tr -d '\r' < IEX/career_status.txt | tail -1; }
own() { pgrep -f "Baldur.exe" | while read -r p; do
    [ "$(readlink /proc/$p/cwd 2>/dev/null)" = "$COPY" ] && echo "$p"; done; }
wine IEXLauncher.exe > game.out 2>&1 &
t0=$(date +%s); last=0; since=0; result=timeout
while [ $(( $(date +%s) - t0 )) -lt $TIMEOUT ]; do
    sleep 0.3
    pids=$(own)
    if [ -z "$pids" ] && [ $(( $(date +%s) - t0 )) -gt 30 ]; then result="exited ($(status))"; break; fi
    now=$(date +%s)
    st=$(status)
    case "$st" in
        *"- keys")
            [ $since -eq 0 ] && since=$now
            if [ $((now - since)) -ge 5 ] && [ $((now - last)) -ge 1 ]; then
                for p in $pids; do for w in $(xdotool search --pid "$p" 2>/dev/null); do
                    xdotool windowfocus "$w" 2>/dev/null; xdotool key F11; done; done
                last=$now
            fi ;;
        DONE*) result=done; break ;;
        "save not found"*|*"load error"*|"chargen stuck"*) result="$st"; break ;;
        *) since=0 ;;
    esac
done
for p in $(own); do kill "$p" 2>/dev/null; done; sleep 2; for p in $(own); do kill -9 "$p" 2>/dev/null; done
{ echo "run $TAG ($MODE, Windows build under Wine): $result, status '$(status)'"; \
  [ -f IEX/career_out.txt ] && tr -d '\r' < IEX/career_out.txt; } > "$OUT/$TAG.txt"
[ -f IEX.log ] && tr -d '\r' < IEX.log > "$OUT/$TAG.IEX.log"
cp game.out "$OUT/$TAG.game.out" 2>/dev/null
echo "$TAG : $result, status '$(status)', $(( $(date +%s) - t0 )) s -> $OUT/$TAG.txt"
