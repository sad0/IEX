#!/bin/bash
# Free Kits / Free Dual Class in-game test under Wine: the Windows build (IEX.dll + IEXLauncher.exe) on a private copy
# of the vanilla Windows BG2EE 2.7.3 test game, same probe, modes and save as run_linux.sh.
#   bash tools/freekits/run_wine.sh <mode> <0|1> [tag]        (modes: see run_linux.sh)
#   IEX_WIN_BUILD   folder holding IEX.dll and IEXLauncher.exe (default $IEX_BUILD_ROOT/win-mingw)
#   FK_WIN_BASE     source game (default $IEX_DATA/testgame/bg2ee-2.7.3)
# Meant for a virtual display (Xvfb): there it focuses the game window and sends F11 with XTEST, which Wine takes
# without the title-bar clicks it needs on a desktop. On :0 (the user's screen) it refuses to start.
# Guards as tools/multiclass/run_wine.sh: own Wine prefix, no audio driver, private copy, steam_appid.txt disabled,
# no movies, test screen, timeout, the probe never saves, only the game started here is killed.
. "$(cd "$(dirname "$0")" && pwd)/../linux/env.sh"
set -u
SRC="$(cd "$(dirname "$0")/../.." && pwd)"
MODE="${1:-gnome}"; OPT="${2:-1}"
TAG="${3:-win-$MODE-opt$OPT}"
BASE="${FK_WIN_BASE:-$IEX_DATA/testgame/bg2ee-2.7.3}"
BUILD="${IEX_WIN_BUILD:-$IEX_BUILD_ROOT/win-mingw}"
SAVE="000000007-Chapter 1 Start"
COPY="$IEX_GAMES/freekits-win"
OUT="$IEX_DATA/freekits"
export WINEPREFIX="${IEX_WINEPREFIX:-$IEX_DATA/wine/iex}" WINEDEBUG=-all
export WINEDLLOVERRIDES="winepulse.drv,winealsa.drv,wineoss.drv=d;mscoree,mshtml="
NAME="Baldur's Gate II - Enhanced Edition (IEX freekits win)"
TIMEOUT="${FK_TIMEOUT:-400}"
[ "$MODE" = matrix ] && TIMEOUT="${FK_TIMEOUT:-3600}"
BODY="$SRC/tools/freekits/probe/fk_body.lua"
[ "$MODE" = matrix ] && BODY="$SRC/tools/freekits/probe/mx_body.lua"

case "${DISPLAY:-}" in ""|:0|:0.0) echo "run it on a virtual display (Xvfb :99 + DISPLAY=:99), not on :0"; exit 1 ;; esac
case "$MODE" in gnome|fighter|dual|paladin|paladinkit|monk|bard|sorcerer|shaman|mageshaman|bardgen|paladinsrc|sorcsrc|magebard|bardmage|humanmulti|extmulti|redual|intomulti|matrix) ;; *) echo "mode: see tools/freekits/probe/fk_body.lua"; exit 1 ;; esac
case "$OPT" in 0|1) ;; *) echo "option: 0 or 1"; exit 1 ;; esac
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
    case "$f" in override/M_FK.lua) ;; *) [ -f "$f" ] && mv -f "$f" override_off/ ;; esac
done
cp "$SRC/weidu/IEX/multiclass/iexmulti.2da" override/IEXMULTI.2DA
python3 -I - "$BODY" override/M_FK.lua "$MODE" "$OPT" "${MX_ONLY:-}" <<'PY'
import sys
body = open(sys.argv[1]).read()
only = sys.argv[5].split()
mx = ("MX_ONLY = {%s}\n" % ", ".join("['%s'] = true" % c for c in only)) if only else ""
open(sys.argv[2], 'w').write("FK_MODE = '%s'\nFK_OPT = %d\n" % (sys.argv[3], int(sys.argv[4])) + mx +
    "local src = [==========[\n" + body + "\n]==========]\n"
    "local fn, err = (loadstring or load)(src, '=fk')\nlocal ok = fn ~= nil\n"
    "if fn then ok, err = pcall(fn) end\n"
    "if not ok and IEX_Log then pcall(IEX_Log, '[FK] load error ' .. tostring(err)) end\n")
PY
rm -f IEX.dll IEXLauncher.exe
cp "$BUILD/IEX.dll" "$BUILD/IEXLauncher.exe" .
mkdir -p IEX/engine
cp "$SRC"/lua/*.lua IEX/ && cp "$SRC"/engine/*.iexd IEX/engine/ && cp "$SRC"/ui/*.menu override/
printf 'engine_name = "%s"\r\nengine_mode = 1 -- 0 = BGEE, 1 = BG2EE, 2 = IWDEE\r\n' "$NAME" > engine.lua
mkdir -p "$DOCS/save"
rm -rf "$DOCS/save/"*
cp -r "$IEX_DOCSRC/save/$SAVE" "$DOCS/save/000000099-FREEKITS"
cat > "$DOCS/Baldur.lua" <<LUA
SetPrivateProfileString('Language','Text','en_US')
SetPrivateProfileString('Program Options','Disable Movies','1')
SetPrivateProfileString('IEX','Skip Intro Movies','1')
SetPrivateProfileString('MOVIES','BLACKPIT','1')
SetPrivateProfileString('MOVIES','INTRO15F','1')
SetPrivateProfileString('MOVIES','LOGO','1')
SetPrivateProfileString('MOVIES','INTRO','1')
SetPrivateProfileString('Game Options','Auto Pause State','0')
SetPrivateProfileString('IEX','Free Kits','$OPT')
SetPrivateProfileString('IEX','Free Dual Class','$OPT')
LUA
# free rules / extended dual-class modes: their own option (as run_linux.sh)
case "$MODE" in
    humanmulti) printf "SetPrivateProfileString('IEX','Multiclass Races','%s')\n" "$OPT" >> "$DOCS/Baldur.lua" ;;
    extmulti|redual|intomulti) printf "SetPrivateProfileString('IEX','Extended Dual Class','%s')\nSetPrivateProfileString('IEX','Free Dual Class','0')\n" "$OPT" >> "$DOCS/Baldur.lua" ;;
    matrix) printf "SetPrivateProfileString('IEX','Extended Dual Class','%s')\n" "$OPT" >> "$DOCS/Baldur.lua" ;;
esac
iex_guard_docs "$DOCS"
rm -f IEX/freekits_status.txt IEX/freekits_out.txt IEX.log

status() { [ -f IEX/freekits_status.txt ] && tr -d '\r' < IEX/freekits_status.txt | tail -1; }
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
{ echo "run $TAG ($MODE, option $OPT, Windows build under Wine): $result, status '$(status)'"; \
  [ -f IEX/freekits_out.txt ] && tr -d '\r' < IEX/freekits_out.txt; } > "$OUT/$TAG.txt"
[ -f IEX.log ] && tr -d '\r' < IEX.log > "$OUT/$TAG.IEX.log"
cp game.out "$OUT/$TAG.game.out" 2>/dev/null
echo "$TAG : $result, status '$(status)', $(( $(date +%s) - t0 )) s -> $OUT/$TAG.txt"
