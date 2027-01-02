#!/bin/bash
# tools/castwarn under Wine: the Windows build (IEX.dll + IEXLauncher.exe) on a private copy of the vanilla Windows
# BG2EE 2.7.3 test game, same probe and test spells as run_linux.sh.
#   bash tools/castwarn/run_wine.sh [tag]
#   IEX_WIN_BUILD     folder holding IEX.dll and IEXLauncher.exe (default $IEX_BUILD_ROOT/win-mingw, from
#                     tools/windows/build_mingw.sh; the clang-cl build works the same)
#   CWN_WIN_BASE      source game (default $IEX_DATA/testgame/bg2ee-2.7.3)
# Own Wine prefix ($IEX_DATA/wine/iex), no Wine audio driver, window on the test screen (env.sh), F11 sent with
# xdotool --window, timeout. Only the game started here is killed. Never saves.
. "$(cd "$(dirname "$0")" && pwd)/../linux/env.sh"
set -u
SRC="$(cd "$(dirname "$0")/../.." && pwd)"
TAG="${1:-wine-$(date +%m%d-%H%M)}"
BASE="${CWN_WIN_BASE:-$IEX_DATA/testgame/bg2ee-2.7.3}"
BUILD="${IEX_WIN_BUILD:-$IEX_BUILD_ROOT/win-mingw}"
COPY="$IEX_GAMES/castwarn-win"
OUT="$IEX_DATA/castwarn"
SAVE="$IEX_DOCSRC/save/000000007-Chapter 1 Start"
export WINEPREFIX="${IEX_WINEPREFIX:-$IEX_DATA/wine/iex}" WINEDEBUG=-all
# no audio driver at all: the game stays silent whatever its volumes
export WINEDLLOVERRIDES="winepulse.drv,winealsa.drv,wineoss.drv=d;mscoree,mshtml="
NAME="Baldur's Gate II - Enhanced Edition (IEX castwarn)"
TIMEOUT="${CWN_TIMEOUT:-400}"

for f in "$BUILD/IEX.dll" "$BUILD/IEXLauncher.exe" "$BASE/chitin.key" "$SAVE/BALDUR.SAV"; do
    [ -e "$f" ] || { echo "missing: $f"; exit 1; }
done
mkdir -p "$OUT"
[ -d "$WINEPREFIX/drive_c" ] || { mkdir -p "$WINEPREFIX"; wineboot -i >/dev/null 2>&1; wineserver -w; }
DOCS="$WINEPREFIX/drive_c/users/$USER/Documents/$NAME"
[ -f "$COPY/chitin.key" ] || python3 -I "$SRC/tools/difftest/make_copy.py" "$BASE" "$COPY" || exit 1
cd "$COPY" || exit 1
[ -f steam_appid.txt ] && mv -f steam_appid.txt steam_appid.txt.disabled
# Baldur.exe imports OpenAL32.dll: install the redistributable the game ships (silent)
[ -f "$WINEPREFIX/drive_c/windows/system32/OpenAL32.dll" ] || { wine oalinst.exe /s >/dev/null 2>&1; wineserver -w; }
mkdir -p override override_off
for f in override/M_*.lua; do
    case "$f" in override/M_CWN*.lua) ;; *) [ -f "$f" ] && mv -f "$f" override_off/ ;; esac
done
python3 -I "$SRC/tools/castwarn/make_res.py" override || exit 1
python3 -I - "$SRC/tools/castwarn/probe/cwn_body.lua" override/M_CWN.lua <<'PY'
import sys
body = open(sys.argv[1]).read()
open(sys.argv[2], 'w').write("local src = [==========[\n" + body + "\n]==========]\n"
    "local fn, err = (loadstring or load)(src, '=cwn')\nlocal ok = fn ~= nil\n"
    "if fn then ok, err = pcall(fn) end\n"
    "if not ok and IEX_Log then pcall(IEX_Log, '[CWN] load error ' .. tostring(err)) end\n")
PY
cp "$SRC/tools/castwarn/probe/CWN.menu" override/
rm -f IEX.dll IEXLauncher.exe
cp "$BUILD/IEX.dll" "$BUILD/IEXLauncher.exe" .
mkdir -p IEX/engine
cp "$SRC"/lua/*.lua IEX/ && cp "$SRC"/engine/*.iexd IEX/engine/ && cp "$SRC"/ui/*.menu override/
printf 'engine_name = "%s"\r\nengine_mode = 1 -- 0 = BGEE, 1 = BG2EE, 2 = IWDEE\r\n' "$NAME" > engine.lua
mkdir -p "$DOCS/save"
rm -rf "$DOCS/save/"*
cp -r "$SAVE" "$DOCS/save/000000099-CASTWARN"
cat > "$DOCS/Baldur.lua" <<'LUA'
SetPrivateProfileString('Language','Text','en_US')
SetPrivateProfileString('Program Options','Disable Movies','1')
SetPrivateProfileString('IEX','Skip Intro Movies','1')
SetPrivateProfileString('MOVIES','BLACKPIT','1')
SetPrivateProfileString('MOVIES','INTRO15F','1')
SetPrivateProfileString('MOVIES','LOGO','1')
SetPrivateProfileString('MOVIES','INTRO','1')
SetPrivateProfileString('Game Options','Auto Pause State','0')
SetPrivateProfileString('IEX','Cast Warnings','1')
SetPrivateProfileString('IEX','Cast Warnings All Innates','0')
LUA
iex_guard_docs "$DOCS"
rm -f IEX/castwarn_status.txt IEX/castwarn_out.txt IEX.log

status() { [ -f IEX/castwarn_status.txt ] && tr -d '\r' < IEX/castwarn_status.txt | tail -1; }
# the game processes started from this copy (their working folder is the copy)
own() { pgrep -f "Baldur.exe" | while read -r p; do
    [ "$(readlink /proc/$p/cwd 2>/dev/null)" = "$COPY" ] && echo "$p"; done; }
wine IEXLauncher.exe > game.out 2>&1 &
t0=$(date +%s); last=0; result=timeout
while [ $(( $(date +%s) - t0 )) -lt $TIMEOUT ]; do
    sleep 0.5
    pids=$(own)
    if [ -z "$pids" ] && [ $(( $(date +%s) - t0 )) -gt 30 ]; then result="exited ($(status))"; break; fi
    st=$(status)
    now=$(date +%s)
    case "$st" in
        *"screen ready"*|loading*|"main file loaded"|"opening load screen")
            if [ $((now - last)) -ge 3 ]; then
                for p in $pids; do for w in $(xdotool search --pid "$p" 2>/dev/null); do
                    iex_window "$w"; xdotool key --window "$w" F11; done; done
                last=$now
            fi ;;
        DONE*) result=done; break ;;
        "save not found"*|*"load error"*) result="$st"; break ;;
    esac
done
for p in $(own); do kill "$p" 2>/dev/null; done; sleep 2; for p in $(own); do kill -9 "$p" 2>/dev/null; done
{ echo "run $TAG : $result, status '$(status)'"; [ -f IEX/castwarn_out.txt ] && tr -d '\r' < IEX/castwarn_out.txt; } > "$OUT/$TAG.txt"
[ -f IEX.log ] && tr -d '\r' < IEX.log > "$OUT/$TAG.IEX.log"
echo "$TAG : $result, status '$(status)', $(( $(date +%s) - t0 )) s -> $OUT/$TAG.txt"
