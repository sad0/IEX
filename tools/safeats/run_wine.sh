#!/bin/bash
# tools/safeats under Wine, HEADLESS: the Windows build (IEX.dll + IEXLauncher.exe) on a private copy of the vanilla
# Windows BG2EE 2.7.3 test game that receives the game data of an already modded Linux copy (override, lang,
# EEex_scripts, IEX settings: the WeiDU output is the same on both platforms). Same probe as run_installed.sh.
#   SF_MODE=boot bash tools/safeats/run_wine.sh <modded Linux copy> [tag]
#   IEX_WIN_BUILD  folder holding IEX.dll and IEXLauncher.exe (tools/windows/build_mingw.sh output)
#   SF_DISPLAY     Xvfb display number (default :88)
#   DCE_WIN_BASE   Windows source game (default $IEX_DATA/testgame/bg2ee-2.7.3)
# Own Wine prefix ($IEX_DATA/wine/safeats), no Wine audio driver (env.sh + WINEDLLOVERRIDES), own Xvfb display,
# F12 sent with xdotool --window, timeout. Only the game started here is killed. Never saves.
IEX_WIN_X=0 IEX_WIN_Y=0
. "$(cd "$(dirname "$0")" && pwd)/../linux/env.sh"
set -u
SF_DISPLAY="${SF_DISPLAY:-:88}"
Xvfb "$SF_DISPLAY" -screen 0 1280x1024x24 -nolisten tcp >/dev/null 2>&1 &
XVFB=$!
trap 'wineserver -k 2>/dev/null; kill $XVFB 2>/dev/null' EXIT
export DISPLAY="$SF_DISPLAY"
sleep 1
SRC="$(cd "$(dirname "$0")/../.." && pwd)"
MODDED="$(realpath "${1:?modded Linux copy}")"
TAG="${2:-wine-$(date +%m%d-%H%M)}"
BASE="${DCE_WIN_BASE:-$IEX_DATA/testgame/bg2ee-2.7.3}"
BUILD="${IEX_WIN_BUILD:-$IEX_DATA/win-build/feats}"
COPY="$IEX_GAMES/safeats-win"
OUT="$IEX_DATA/safeats"
SAVE="$IEX_DOCSRC/save/000000007-Chapter 1 Start"
export WINEPREFIX="${SF_WINEPREFIX:-$IEX_DATA/wine/safeats}" WINEDEBUG=-all
export WINEDLLOVERRIDES="winepulse.drv,winealsa.drv,wineoss.drv=d;mscoree,mshtml="
NAME="Baldur's Gate II - Enhanced Edition (IEX safeats)"
TIMEOUT="${DCE_TIMEOUT:-900}"
for f in "$BUILD/IEX.dll" "$BUILD/IEXLauncher.exe" "$BASE/chitin.key" "$MODDED/override" "$SAVE/BALDUR.SAV"; do
    [ -e "$f" ] || { echo "missing: $f"; exit 1; }
done
mkdir -p "$OUT"
[ -d "$WINEPREFIX/drive_c" ] || { mkdir -p "$WINEPREFIX"; wineboot -i >/dev/null 2>&1; wineserver -w; }
DOCS="$WINEPREFIX/drive_c/users/$USER/Documents/$NAME"
[ -f "$COPY/chitin.key" ] || python3 -I "$SRC/tools/difftest/make_copy.py" "$BASE" "$COPY" || exit 1
cd "$COPY" || exit 1
[ -f steam_appid.txt ] && mv -f steam_appid.txt steam_appid.txt.disabled
[ -f "$WINEPREFIX/drive_c/windows/system32/OpenAL32.dll" ] || { wine oalinst.exe /s >/dev/null 2>&1; wineserver -w; }
# game data from the modded Linux copy (rsync replaces the copy's own override / lang / scripts)
rm -rf override EEex_scripts IEX
rsync -a "$MODDED/override/" override/
[ -d "$MODDED/EEex_scripts" ] && rsync -a "$MODDED/EEex_scripts/" EEex_scripts/
rsync -a --delete "$MODDED/lang/" lang/
rsync -a --exclude bin "$MODDED/IEX/" IEX/
rm -f override/M_SFP.lua
python3 -I - "$SRC/tools/safeats/probe/sf_body.lua" override/M_SFP.lua "${SF_MODE:-boot}" <<'PY'
import sys
body = open(sys.argv[1]).read()
open(sys.argv[2], 'w').write("SF_MODE = '%s'\n" % sys.argv[3] + "local src = [==========[\n" + body + "\n]==========]\n"
    "local fn, err = (loadstring or load)(src, '=sfp')\nlocal ok = fn ~= nil\n"
    "if fn then ok, err = pcall(fn) end\n"
    "if not ok and IEX_Log then pcall(IEX_Log, '[SFP] load error ' .. tostring(err)) end\n")
PY
cp "$SRC/tools/safeats/probe/SFP.menu" override/
rm -f IEX.dll IEXLauncher.exe
cp "$BUILD/IEX.dll" "$BUILD/IEXLauncher.exe" .
mkdir -p IEX/engine
cp "$SRC"/lua/*.lua IEX/ && cp "$SRC"/engine/*.iexd IEX/engine/
printf 'engine_name = "%s"\r\nengine_mode = 1 -- 0 = BGEE, 1 = BG2EE, 2 = IWDEE\r\n' "$NAME" > engine.lua
mkdir -p "$DOCS/save"
[ -n "${SF_KEEP_SAVES:-}" ] || rm -rf "$DOCS/save/"*
[ -d "$DOCS/save/000000099-SAFEATS" ] || cp -r "$SAVE" "$DOCS/save/000000099-SAFEATS"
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
iex_guard_docs "$DOCS"
rm -f IEX/safeats_status.txt IEX/safeats_out.txt IEX/missing_api.txt IEX.log

status() { [ -f IEX/safeats_status.txt ] && tr -d '\r' < IEX/safeats_status.txt | tail -1; }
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
        *"- keys")
            if [ $((now - last)) -ge 3 ]; then
                for p in $pids; do for w in $(xdotool search --pid "$p" 2>/dev/null); do
                    iex_window "$w"; xdotool key --window "$w" F12; done; done
                last=$now
            fi ;;
        DONE*) result=done; break ;;
        "save not found"*|*"load error"*) result="$st"; break ;;
    esac
done
for p in $(own); do kill "$p" 2>/dev/null; done; sleep 2; for p in $(own); do kill -9 "$p" 2>/dev/null; done
{ echo "run $TAG : $result, status '$(status)'"; [ -f IEX/safeats_out.txt ] && tr -d '\r' < IEX/safeats_out.txt
  echo "--- IEX/missing_api.txt"; [ -f IEX/missing_api.txt ] && tr -d '\r' < IEX/missing_api.txt; } > "$OUT/$TAG.txt"
[ -f IEX.log ] && tr -d '\r' < IEX.log > "$OUT/$TAG.IEX.log"
echo "$TAG : $result, status '$(status)', $(( $(date +%s) - t0 )) s -> $OUT/$TAG.txt"
