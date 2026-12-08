#!/bin/bash
# Windows build under Wine: in-game probe on a private Windows game copy, virtual display :99 only:
#   run_wine.sh <game copy name under $IEX_GAMES> <probe body .lua> <out dir> [save folder name]
# The probe drives itself (F11 keys sent to the game window on :99 for the boot steps, "SHOT <name> - keys" in
# IEX/fs_status.txt asks for a screenshot). Writes <out dir>/result.txt, IEX.log, missing_api.txt, screenshots.
set -u
SRC="$(cd "$(dirname "$0")/../.." && pwd)"
export IEX_WIN_X=0 IEX_WIN_Y=0
. "$SRC/tools/linux/env.sh"
export DISPLAY=:99
unset WAYLAND_DISPLAY
COPY="$IEX_GAMES/$1"; BODY="$(realpath "$2")"; OUT="$3"; SAVE="${4:-000000007-Chapter 1 Start}"
TIMEOUT="${FS_TIMEOUT:-300}"
mkdir -p "$OUT"
cd "$COPY" || exit 1
grep -q "IEX morpheus" engine.lua || { echo "not a private morpheus copy"; exit 1; }
export WINEPREFIX="${IEX_WINEPREFIX:-$IEX_DATA/wine/iex}" WINEDEBUG=-all
export WINEDLLOVERRIDES="winepulse.drv,winealsa.drv,wineoss.drv=d;mscoree,mshtml="
NAME=$(tr -d '\r' < engine.lua | sed -n 's/^engine_name *= *"\(.*\)".*/\1/p')
DOCS="$WINEPREFIX/drive_c/users/$USER/Documents/$NAME"
[ -f "$WINEPREFIX/drive_c/windows/system32/OpenAL32.dll" ] || { wine oalinst.exe /s >/dev/null 2>&1; wineserver -w; }
python3 -I - "$BODY" override/M_FSPRB.lua <<'PY'
import sys
body = open(sys.argv[1]).read()
open(sys.argv[2], 'w').write("local src = [==========[\n" + body + "\n]==========]\n"
    "local fn, err = (loadstring or load)(src, '=fsprobe')\nlocal ok = fn ~= nil\n"
    "if fn then ok, err = pcall(fn) end\n"
    "if not ok and IEX_Log then pcall(IEX_Log, '[FS] load error ' .. tostring(err)) end\n")
PY
cp "$SRC/tools/morpheus/FSPROBE.menu" override/
mkdir -p "$DOCS/save"
find "$DOCS/save" -mindepth 1 -maxdepth 1 -name '0000000*' -exec rm -rf {} +
cp -r "$IEX_DOCSRC/save/000000007-Chapter 1 Start" "$DOCS/save/"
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
rm -f IEX/fs_status.txt IEX/fs_out.txt IEX.log IEX/missing_api.txt
status() { tail -1 IEX/fs_status.txt 2>/dev/null | tr -d '\r'; }
own() { pgrep -f "Baldur.exe" | while read -r p; do [ "$(readlink /proc/$p/cwd 2>/dev/null)" = "$COPY" ] && echo "$p"; done; }
export IEX_SKIP_INTRO=1
iex_guard_docs "$DOCS"
[ -f steam_appid.txt ] && mv -f steam_appid.txt steam_appid.txt.disabled
wine IEXLauncher.exe > game.out 2>&1 < /dev/null &
t0=$(date +%s); win=""; last=0; result=timeout; lastshot=""
while [ $(( $(date +%s) - t0 )) -lt $TIMEOUT ]; do
    sleep 0.5
    PID=$(own | head -1)
    if [ -z "$PID" ] && [ $(( $(date +%s) - t0 )) -gt 40 ]; then result="exited ($(status))"; break; fi
    now=$(date +%s)
    w=""; [ -n "$PID" ] && w=$(xdotool search --pid $PID 2>/dev/null | tail -1)
    if [ -n "$w" ] && [ "$w" != "$win" ]; then win=$w; iex_window "$win"; xdotool windowsize "$win" 1920 1080 2>/dev/null; fi
    st=$(status)
    case "$st" in
        SHOT*)
            if [ "$st" != "$lastshot" ]; then
                sleep 1
                n=$(echo "$st" | awk '{print $2}')
                ffmpeg -loglevel error -y -f x11grab -video_size 1920x1080 -i :99 -frames:v 1 "$OUT/$n.png"
                lastshot="$st"
            fi ;;
        KEY*|CLICK*)
            if [ "$st" != "$lastshot" ] && [ -n "$win" ]; then
                xdotool windowfocus "$win" 2>/dev/null
                set -- $st
                if [ "$1" = KEY ]; then xdotool key --window "$win" "$2"; else set -- CLICK ${FS_CLICK_P2:-985 150}; xdotool mousemove --window "$win" "$2" "$3" click 1; fi
                lastshot="$st"
            fi ;;
        *"screen ready"*|loading*|"main file loaded"|"opening load screen")
            if [ $((now - last)) -ge 3 ] && [ -n "$win" ]; then
                xdotool windowfocus "$win" 2>/dev/null; xdotool key --window "$win" F11; last=$now
            fi ;;
        DONE*) result=done; break ;;
        "save not found"*|*"load error"*) result="$st"; break ;;
    esac
done
ffmpeg -loglevel error -y -f x11grab -video_size 1920x1080 -i :99 -frames:v 1 "$OUT/9-last.png"
for p in $(own); do kill "$p" 2>/dev/null; done; sleep 2; for p in $(own); do kill -9 "$p" 2>/dev/null; done
{ echo "run: $result, status '$(status)'"; tr -d '\r' < IEX/fs_out.txt 2>/dev/null; } > "$OUT/result.txt"
[ -f IEX.log ] && tr -d '\r' < IEX.log > "$OUT/IEX.log"; cp game.out "$OUT/game.out" 2>/dev/null
cp IEX/missing_api.txt "$OUT/missing_api.txt" 2>/dev/null
rm -f override/M_FSPRB.lua override/FSPROBE.menu
echo "$result, status '$(status)', $(( $(date +%s) - t0 )) s -> $OUT"
