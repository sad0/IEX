#!/bin/bash
# tools/safeats/probe/sk_body.lua under Wine, HEADLESS: the Windows build (IEX.dll + IEXLauncher.exe) on a private
# copy of the vanilla Windows BG2EE 2.7.3 test game that receives the game data of the already modded Linux copy
# (override, lang, EEex_scripts, IEX: the WeiDU output is the same on both platforms). Same modes as
# run_saskills_linux.sh.
#   SK_MODE=on|off|reload bash tools/safeats/run_saskills_wine.sh <modded Linux copy> <outdir>
#   IEX_WIN_BUILD  folder holding IEX.dll and IEXLauncher.exe
#   SK_DISPLAY     Xvfb display (default :85)
#   DCE_WIN_BASE   Windows source game (default $IEX_DATA/testgame/bg2ee-2.7.3)
# Own Wine prefix ($IEX_DATA/wine/saskills), Wine audio drivers off (winepulse / winealsa / wineoss), PULSE_SINK on a
# null sink, own Xvfb display, F11 sent with xdotool --window, timeout. Only the game started here is killed.
IEX_WIN_X=0 IEX_WIN_Y=0
. "$(cd "$(dirname "$0")" && pwd)/../linux/env.sh"
set -u
SK_DISPLAY="${SK_DISPLAY:-:85}"
pgrep -f "Xvfb $SK_DISPLAY " >/dev/null || { setsid Xvfb "$SK_DISPLAY" -screen 0 1920x1080x24 -nolisten tcp >/dev/null 2>&1 < /dev/null & sleep 2; }
export DISPLAY="$SK_DISPLAY"
unset WAYLAND_DISPLAY
SRC="$(cd "$(dirname "$0")/../.." && pwd)"
MODDED="$(realpath "${1:?modded Linux copy}")"
OUTD="${2:?outdir}"
MODE="${SK_MODE:-on}"
BASE="${DCE_WIN_BASE:-$IEX_DATA/testgame/bg2ee-2.7.3}"
BUILD="${IEX_WIN_BUILD:-$IEX_DATA/win-build/saskills}"
COPY="$IEX_GAMES/saskills-win"
SAVE="${SK_SAVE:-$IEX_DOCSRC/save/000000007-Chapter 1 Start}"
export WINEPREFIX="${SK_WINEPREFIX:-$IEX_DATA/wine/saskills}" WINEDEBUG=-all
export WINEDLLOVERRIDES="winepulse.drv,winealsa.drv,wineoss.drv=d;mscoree,mshtml="
NAME="Baldur's Gate II - Enhanced Edition (IEX saskills)"
TIMEOUT="${SK_TIMEOUT:-900}"
for f in "$BUILD/IEX.dll" "$BUILD/IEXLauncher.exe" "$BASE/chitin.key" "$MODDED/override" "$SAVE/BALDUR.SAV"; do
    [ -e "$f" ] || { echo "missing: $f"; exit 1; }
done
mkdir -p "$OUTD"
[ -d "$WINEPREFIX/drive_c" ] || { mkdir -p "$WINEPREFIX"; wineboot -i >/dev/null 2>&1; wineserver -w; }
DOCS="$WINEPREFIX/drive_c/users/$USER/Documents/$NAME"
[ -f "$COPY/chitin.key" ] || python3 -I "$SRC/tools/difftest/make_copy.py" "$BASE" "$COPY" || exit 1
cd "$COPY" || exit 1
[ -f steam_appid.txt ] && mv -f steam_appid.txt steam_appid.txt.disabled
[ -f "$WINEPREFIX/drive_c/windows/system32/OpenAL32.dll" ] || { wine oalinst.exe /s >/dev/null 2>&1; wineserver -w; }
rm -rf override override_off EEex_scripts IEX
rsync -a "$MODDED/override/" override/
rm -f override/M_SKP.lua
[ -d "$MODDED/EEex_scripts" ] && rsync -a "$MODDED/EEex_scripts/" EEex_scripts/
rsync -a --delete "$MODDED/lang/" lang/
rsync -a --exclude bin "$MODDED/IEX/" IEX/
cp "$MODDED/WeiDU.log" . 2>/dev/null
mkdir -p override_off
if [ "$MODE" = off ]; then
    for f in override/*; do case "$(basename "$f" | tr a-z A-Z)" in M_MOTHI9.LUA|M_MOTHI1.LUA) mv -f "$f" override_off/ ;; esac; done
fi
ls override | grep -i mothi > "$OUTD/override_mothi_$MODE.txt"
python3 -I - "$SRC/tools/safeats/probe/sk_body.lua" override/M_SKP.lua "$MODE" "${SK_EXPECT:-}" "${SK_ONLY:-}" <<'PY'
import sys
body = open(sys.argv[1]).read()
import os
pre = "SK_MODE = '%s'\n" % sys.argv[3] + os.environ.get('SK_PRE', '') + "\n"
if sys.argv[4]:
    pre += "SK_EXPECT = [==[%s]==]\n" % sys.argv[4]
if sys.argv[5]:
    pre += "SK_ONLY = {" + ", ".join("['%s'] = true" % o for o in sys.argv[5].split()) + "}\n"
open(sys.argv[2], 'w').write(pre + "local src = [==========[\n" + body + "\n]==========]\n"
    "local fn, err = (loadstring or load)(src, '=skp')\nlocal ok = fn ~= nil\n"
    "if fn then ok, err = pcall(fn) end\n"
    "if not ok and IEX_Log then pcall(IEX_Log, '[SK] load error ' .. tostring(err)) end\n")
PY
rm -f IEX.dll IEXLauncher.exe
cp "$BUILD/IEX.dll" "$BUILD/IEXLauncher.exe" .
mkdir -p IEX/engine
cp "$SRC"/lua/*.lua IEX/ && cp "$SRC"/engine/*.iexd IEX/engine/
printf 'engine_name = "%s"\r\nengine_mode = 1 -- 0 = BGEE, 1 = BG2EE, 2 = IWDEE\r\n' "$NAME" > engine.lua
mkdir -p "$DOCS/save"
if [ "$MODE" != reload ]; then
    rm -rf "$DOCS/save/"*
    cp -r "$SAVE" "$DOCS/save/000000099-SKTEST"
fi
cat > "$DOCS/Baldur.lua" <<'LUA'
SetPrivateProfileString('Language','Text','en_US')
SetPrivateProfileString('Program Options','Disable Movies','1')
SetPrivateProfileString('IEX','Skip Intro Movies','SKIPINTRO')
SetPrivateProfileString('MOVIES','BLACKPIT','1')
SetPrivateProfileString('MOVIES','INTRO15F','1')
SetPrivateProfileString('MOVIES','LOGO','1')
SetPrivateProfileString('MOVIES','INTRO','1')
SetPrivateProfileString('Game Options','Auto Pause State','0')
LUA
sed -i "s/'SKIPINTRO'/'${SK_SKIP_INTRO:-1}'/" "$DOCS/Baldur.lua"
iex_guard_docs "$DOCS"
rm -f IEX/sk_status.txt IEX/sk_out.txt IEX/missing_api.txt IEX.log
status() { [ -f IEX/sk_status.txt ] && tr -d '\r' < IEX/sk_status.txt | tail -1; }
grab() { ffmpeg -loglevel error -y -f x11grab -video_size 1920x1080 -i "$SK_DISPLAY" -frames:v 1 "$OUTD/$1.png"; }
own() { pgrep -f "Baldur.exe" | while read -r p; do
    [ "$(readlink /proc/$p/cwd 2>/dev/null)" = "$COPY" ] && echo "$p"; done; }
# pointer on the game world, away from the side bars (Xvfb starts it at the screen centre, over the empty portrait
# slots of a 2-character party in a 1024x768 window: SK_MOUSE="x y")
xdotool mousemove ${SK_MOUSE:-500 300} 2>/dev/null
wine IEXLauncher.exe > game.out 2>&1 &
t0=$(date +%s); last=0; result=timeout; lastshot=""; sinkchk=0
echo "$(date -Is) start wine $MODE" > "$OUTD/progress_$MODE.txt"
while [ $(( $(date +%s) - t0 )) -lt $TIMEOUT ]; do
    sleep 0.5
    pids=$(own)
    if [ -z "$pids" ] && [ $(( $(date +%s) - t0 )) -gt 40 ]; then result="exited ($(status))"; break; fi
    st=$(status)
    [ "$st" != "${lastst:-}" ] && { echo "$(date -Is) $st" >> "$OUTD/progress_$MODE.txt"; lastst="$st"; }
    if [ $sinkchk -eq 0 ] && [ $(( $(date +%s) - t0 )) -gt 25 ]; then pactl list sink-inputs > "$OUTD/sink_inputs_$MODE.txt" 2>&1; sinkchk=1; fi
    now=$(date +%s)
    case "$st" in
        DONE*) result=done; break ;;
        "save not found"*|*"load error"*) result="$st"; break ;;
        SHOT*)
            name=$(echo "$st" | awk '{print $2}')
            if [ "$name" != "$lastshot" ]; then sleep 1.5; grab "$name"; lastshot="$name"; fi ;;
    esac
    case "$st" in
        *"- keys")
            if [ $((now - last)) -ge 1 ]; then
                for p in $pids; do for w in $(xdotool search --pid "$p" 2>/dev/null); do
                    xdotool windowmove "$w" 0 0 2>/dev/null; xdotool key --window "$w" F11; done; done
                last=$now
            fi ;;
    esac
done
grab "last-$MODE"
[ "$MODE" = on ] && sleep 3
for p in $(own); do kill "$p" 2>/dev/null; done; sleep 2; for p in $(own); do kill -9 "$p" 2>/dev/null; done
{ echo "run wine $MODE (src $(git -C "$SRC" log --oneline -1 | cut -c1-60)): $result, status '$(status)'"
  [ -f IEX/sk_out.txt ] && tr -d '\r' < IEX/sk_out.txt
  echo "--- IEX/missing_api.txt"; [ -f IEX/missing_api.txt ] && tr -d '\r' < IEX/missing_api.txt; } > "$OUTD/result_$MODE.txt"
[ -f IEX.log ] && tr -d '\r' < IEX.log > "$OUTD/IEX_$MODE.log"
ls "$DOCS/save" > "$OUTD/saves_$MODE.txt" 2>&1
echo "$(date -Is) end $result" >> "$OUTD/progress_$MODE.txt"
echo "saskills wine $MODE : $result, status '$(status)', $(( $(date +%s) - t0 )) s -> $OUTD"
