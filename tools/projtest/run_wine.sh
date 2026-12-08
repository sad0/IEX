#!/bin/bash
# tools/projtest under Wine: the Windows build (IEX.dll + IEXLauncher.exe, installed with WeiDU in the game folder) on
# a virtual display: the game runs inside a headless gamescope (never on the desktop). Same probe as run_linux.sh.
#   bash tools/projtest/run_wine.sh [tag]
#   PJT_WIN_GAME  game folder (default $IEX_GAMES/projtest-win: Windows BG2EE 2.7.3 with IEX installed, plus
#                 OlvynSpells component 1100 for the Olvyn steps)
#   PJT_CASTER, PJT_NEWTYPE, PJT_TIMEOUT as in run_linux.sh
# Own Wine prefix ($IEX_DATA/wine/iex), no Wine audio driver, keys only go to gamescope's own X server, only the
# gamescope started here (and the game it started) is killed. Never saves.
. "$(cd "$(dirname "$0")" && pwd)/../linux/env.sh"
set -u
SRC="$(cd "$(dirname "$0")/../.." && pwd)"
GAME="${PJT_WIN_GAME:-$IEX_GAMES/projtest-win}"
SAVE="$IEX_DOCSRC/save/000000007-Chapter 1 Start"
OUT="$IEX_DATA/projtest"
TIMEOUT="${PJT_TIMEOUT:-400}"
TAG="${1:-wine-$(date +%m%d-%H%M)}"
export WINEPREFIX="${IEX_WINEPREFIX:-$IEX_DATA/wine/iex}" WINEDEBUG=-all
# no audio driver at all: the game stays silent whatever its volumes
export WINEDLLOVERRIDES="winepulse.drv,winealsa.drv,wineoss.drv=d;mscoree,mshtml="
# a new Documents folder per run (nothing of an earlier run is deleted)
NAME="Baldur's Gate II - Enhanced Edition (IEX projtest $TAG)"
DOCS="$WINEPREFIX/drive_c/users/$USER/Documents/$NAME"

for f in "$GAME/IEX.dll" "$GAME/IEXLauncher.exe" "$GAME/Baldur.exe" "$SAVE/BALDUR.SAV"; do
    [ -e "$f" ] || { echo "missing: $f"; exit 1; }
done
command -v gamescope >/dev/null || { echo "gamescope not found"; exit 1; }
[ -d "$WINEPREFIX/drive_c" ] || { echo "no Wine prefix $WINEPREFIX (tools/damagetest/run_wine.sh makes it)"; exit 1; }
[ -e "$DOCS" ] && { echo "Documents folder exists, pick another tag: $DOCS"; exit 1; }
mkdir -p "$OUT"
cd "$GAME" || exit 1
[ -f steam_appid.txt ] && mv -f steam_appid.txt steam_appid.txt.disabled
mkdir -p override override_off
for f in override/M_IEXTST.lua override/M_SQFPS.lua override/M_DMG.lua; do [ -f "$f" ] && mv -f "$f" override_off/; done
python3 -I - "$SRC/tools/projtest/probe/proj_body.lua" override/M_PJT.lua "${PJT_CASTER:-}" "${PJT_NEWTYPE:-}" <<'PY'
import sys
body = open(sys.argv[1]).read()
pre = "PJT = PJT or {}\n"
if sys.argv[3]: pre += "PJT.CASTER = %d\n" % int(sys.argv[3])
if sys.argv[4]: pre += "PJT.NEWTYPE = %d\n" % int(sys.argv[4])
open(sys.argv[2], 'w').write(pre + "local src = [==========[\n" + body + "\n]==========]\n"
    "local fn, err = (loadstring or load)(src, '=pjt')\nlocal ok = fn ~= nil\n"
    "if fn then ok, err = pcall(fn) end\n"
    "if not ok and IEX_Log then pcall(IEX_Log, '[PJT] load error ' .. tostring(err)) end\n")
PY
cp "$SRC/tools/projtest/probe/PJT.menu" override/
printf 'engine_name = "%s"\r\nengine_mode = 1 -- 0 = BGEE, 1 = BG2EE, 2 = IWDEE\r\n' "$NAME" > engine.lua
mkdir -p "$DOCS/save"
cp -r "$SAVE" "$DOCS/save/000000099-PROJTEST"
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
for f in IEX/projtest_status.txt IEX/projtest_out.txt IEX.log gamescope.display; do [ -f "$f" ] && mv -f "$f" "$f.old"; done

status() { [ -f IEX/projtest_status.txt ] && tr -d '\r' < IEX/projtest_status.txt | tail -1; }
setsid gamescope --backend headless -W 1280 -H 720 -- \
    sh -c 'echo "$DISPLAY" > gamescope.display; unset WAYLAND_DISPLAY; wine IEXLauncher.exe; wineserver -w' > game.out 2>&1 &
PID=$!
t0=$(date +%s); last=0; result=timeout
while [ $(( $(date +%s) - t0 )) -lt $TIMEOUT ]; do
    sleep 0.5
    kill -0 $PID 2>/dev/null || { result="exited ($(status))"; break; }
    st=$(status)
    now=$(date +%s)
    case "$st" in
        *"screen ready"*|loading*|"main file loaded"|"opening load screen")
            if [ $((now - last)) -ge 3 ] && [ -s gamescope.display ]; then
                d=$(cat gamescope.display)
                for w in $(DISPLAY="$d" xdotool search --name "Baldur" 2>/dev/null); do
                    DISPLAY="$d" xdotool key --window "$w" F11; done
                last=$now
            fi ;;
        DONE*) result=done; break ;;
        "save not found"*|*"load error"*) result="$st"; break ;;
    esac
done
# the game processes started from this folder (IEXLauncher.exe exits at once: gamescope waits on wineserver -w)
own() { pgrep -f "Baldur.exe" | while read -r p; do
    [ "$(readlink /proc/$p/cwd 2>/dev/null)" = "$PWD" ] && echo "$p"; done; }
for p in $(own); do kill "$p" 2>/dev/null; done
kill -- -$PID 2>/dev/null; sleep 2
for p in $(own); do kill -9 "$p" 2>/dev/null; done
kill -0 $PID 2>/dev/null && kill -9 -- -$PID 2>/dev/null
{ echo "run $TAG : $result, status '$(status)'"; [ -f IEX/projtest_out.txt ] && tr -d '\r' < IEX/projtest_out.txt; } > "$OUT/$TAG.txt"
[ -f IEX.log ] && tr -d '\r' < IEX.log > "$OUT/$TAG.IEX.log"
echo "$TAG : $result, status '$(status)', $(( $(date +%s) - t0 )) s -> $OUT/$TAG.txt"
