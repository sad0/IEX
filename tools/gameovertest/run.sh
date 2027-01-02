#!/bin/bash
# Protagonist Death in-game test, one case, native Linux or the Windows build under Wine.
# The game runs inside a headless gamescope (never on the desktop), on a private copy of the test game and of the
# "Chapter 1 Start" save; the probe (probe/gov_body.lua) never saves.
#   bash tools/gameovertest/run.sh linux|wine <case> <mode 0|1|2|keep> [slot]
# keep: the slot's Baldur.lua of the previous run stays (restart test). One slot = one game copy and one documents
# folder: runs in different slots can go in parallel.
#   GOV_BUILD (libiex.so) / GOV_WIN_BUILD (IEX.dll, IEXLauncher.exe), GOV_TIMEOUT (seconds, default 100),
#   GOV_MOVIES=1 (play the game over movie), IEX_WINEPREFIX (default $IEX_DATA/wine/gameover-<slot>, a copy of wine/iex)
# Silence: OpenAL null backend, volumes 0, no Wine audio driver, and a null sink of this test (PULSE_SINK), checked with
# pactl. Only processes started here are killed.
export IEX_WIN_X=0 IEX_WIN_Y=0  # the virtual display only has this corner: outside it the mouse and the focus are lost
. "$(cd "$(dirname "$0")" && pwd)/../linux/env.sh"
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"; SRC="$(cd "$HERE/../.." && pwd)"
PLAT="$1"; CASE="$2"; MODE="$3"; SLOT="${4:-1}"
TAG="$PLAT-$CASE-m$MODE"
OUT="${GOV_OUT:-$IEX_DATA/gameovertest}"; mkdir -p "$OUT"
GAME="$IEX_GAMES/gameover-$PLAT-$SLOT"
NAME="Baldur's Gate II - Enhanced Edition (IEX gameover $PLAT $SLOT)"
export PULSE_SINK=iex_gameover ALSOFT_DRIVERS=null SDL_AUDIODRIVER=dummy IEX_SKIP_INTRO=1
if [ "$PLAT" = wine ]; then
    BASE="$IEX_DATA/testgame/bg2ee-2.7.3"; BUILD="${GOV_WIN_BUILD:-$IEX_BUILD_ROOT/gameover-win}"; BIN=Baldur.exe
    export WINEPREFIX="${IEX_WINEPREFIX:-$IEX_DATA/wine/gameover-$SLOT}" WINEDEBUG=-all
    export WINEDLLOVERRIDES="winepulse.drv,winealsa.drv,wineoss.drv=d;mscoree,mshtml="
    [ -d "$WINEPREFIX" ] || cp -a --reflink=auto "$IEX_DATA/wine/iex" "$WINEPREFIX"
    DOCS="$WINEPREFIX/drive_c/users/$USER/Documents/$NAME"
    FILES="IEX.dll IEXLauncher.exe"; RUN="wine IEXLauncher.exe; while pgrep -f 'gameover-wine-$SLOT.Baldur' >/dev/null; do sleep 1; done"
else
    BASE="$IEX_DATA/testgame/bg2ee-linux-2.7.3"; BUILD="${GOV_BUILD:-$IEX_BUILD_ROOT/gameover}"; BIN=BaldursGateII
    DOCS="$HOME/.local/share/$NAME"; FILES=libiex.so; RUN="exec ./iex-launch.sh"
fi
[ -f "$GAME/chitin.key" ] || python3 -I "$SRC/tools/difftest/make_copy.py" "$BASE" "$GAME" >/dev/null || exit 1
cd "$GAME" || exit 1
[ -f steam_appid.txt ] && mv -f steam_appid.txt steam_appid.txt.disabled
mkdir -p override override_off IEX/engine
for f in override/M_*.lua; do [ -f "$f" ] && mv -f "$f" override_off/; done
for f in $FILES; do cp "$BUILD/$f" . || exit 1; done
cp "$SRC"/lua/*.lua IEX/ && cp "$SRC"/engine/*.iexd IEX/engine/ && cp "$SRC"/ui/*.menu "$HERE/probe/GOV.menu" override/
cp "$SRC/tools/linux/iex-launch.sh" . && chmod +x iex-launch.sh; iex_exec_bit "$PWD"
{ echo "GOV_CASE = '$CASE'"; echo "local src = [==========["; cat "$HERE/probe/gov_body.lua"; echo "]==========]"
  echo "local fn, err = (loadstring or load)(src, '=gov')"
  echo "local ok = fn ~= nil if fn then ok, err = pcall(fn) end"
  echo "if not ok and IEX_Log then pcall(IEX_Log, '[GOV] load error ' .. tostring(err)) end"; } > override/M_GOV.lua
printf 'engine_name = "%s"\nengine_mode = 1\n' "$NAME" > engine.lua
if [ "$MODE" != keep ]; then
    rm -rf "${DOCS:?}"; mkdir -p "$DOCS/save"
    cp -r "$IEX_DOCSRC/save/000000007-Chapter 1 Start" "$DOCS/save/000000099-GOVTEST"
    { echo "SetPrivateProfileString('Language','Text','en_US')"
      [ "${GOV_MOVIES:-0}" = 1 ] || echo "SetPrivateProfileString('Program Options','Disable Movies','1')"
      echo "SetPrivateProfileString('IEX','Skip Intro Movies','1')"
      for m in BLACKPIT INTRO15F LOGO INTRO; do echo "SetPrivateProfileString('MOVIES','$m','1')"; done
      echo "SetPrivateProfileString('Game Options','Auto Pause State','0')"
      [ "$MODE" = 0 ] || echo "SetPrivateProfileString('IEX','Protagonist Death','$MODE')"; } > "$DOCS/Baldur.lua"
    iex_guard_docs "$DOCS"
fi
rm -rf IEX/gov_status.txt IEX/gov_out.txt IEX.log gamescope.display "$DOCS"/ScrnShot
status() { [ -f IEX/gov_status.txt ] && tr -d '\r' < IEX/gov_status.txt | tail -1; }
# Keys and mouse go to gamescope's own X server only. Wine sometimes misses a key sent to an unfocused window: every
# second F11 goes through XTEST, after giving the window the focus.
n=0
key() { local d w; [ -s gamescope.display ] || return; d=$(cat gamescope.display); n=$((n + 1))
    for w in $(DISPLAY="$d" xdotool search --name "Baldur" 2>/dev/null); do
        if [ "$1" = F11 ] && [ $((n % 2)) = 0 ]; then
            DISPLAY="$d" xdotool windowfocus "$w" key "$1"
        else DISPLAY="$d" xdotool key --window "$w" "$1"; fi
    done 2>/dev/null; }
# mouse <x> <y> <button>: screen position in 1/1000 of the game window
mouse() { local d w WIDTH HEIGHT; d=$(cat gamescope.display)
    w=$(DISPLAY="$d" xdotool search --name "Baldur" 2>/dev/null | tail -1)
    eval "$(DISPLAY="$d" xdotool getwindowgeometry --shell "$w" | grep -E '^(WIDTH|HEIGHT)=[0-9]+$')"
    DISPLAY="$d" xdotool mousemove --window "$w" $(( $1 * WIDTH / 1000 )) $(( $2 * HEIGHT / 1000 )) sleep 0.2 click \
        --repeat "$([ "$3" = 5 ] && echo 30 || echo 1)" --delay 60 "$3"; }
own() { local p; for p in $(pgrep -f "$BIN"); do [ "$(readlink /proc/$p/cwd 2>/dev/null)" = "$PWD" ] && echo "$p"; done; }
setsid gamescope --backend headless -W 1280 -H 720 -- \
    sh -c "echo \"\$DISPLAY\" > gamescope.display; unset WAYLAND_DISPLAY; $RUN" > game.out 2>&1 &
PID=$!
t0=$(date +%s); last=0; result=timeout; sink=""; prev=""
while [ $(( $(date +%s) - t0 )) -lt "${GOV_TIMEOUT:-100}" ]; do
    sleep 0.3
    kill -0 $PID 2>/dev/null || { result="exited ($(status))"; break; }
    st=$(status); now=$(date +%s)
    # sometimes (parallel Wine starts) the game never gets a key at the main menu: batch.sh starts it again
    [ "$st" = "main file loaded" ] && [ $((now - t0)) -ge 35 ] && { result="boot stuck"; break; }
    case "$st" in
        *"screen ready"*|loading*|"main file loaded"|"opening load screen")
            [ $((now - last)) -ge 1 ] && { key F11; last=$now; } ;;
        MOUSE*) [ "$st" != "$prev" ] && { set -- $st; echo "mouse $3 $4 $5" >> "$OUT/$TAG.mouse"; mouse "$3" "$4" "$5"; } ;;
        SHOT*) [ "$st" != "$prev" ] && { sleep 0.3; key Print; } ;;
        world*)
            [ -n "$sink" ] || sink="game streams: $(LC_ALL=C pactl list sink-inputs 2>/dev/null |
                awk -v b="$BIN" '/^Sink Input/{id=$3} /Sink:/{s=$2} index($0,"application.process.binary = \"" b "\""){printf "%s on sink %s; ", id, s; n=1} END{if(!n) printf "none"}')" ;;
        DONE*) result=done; break ;;
        "save not found"*|*error*) result="$st"; break ;;
    esac
    [ "$st" != "$prev" ] && echo "$(date '+%F %T') $TAG: $st" >> "$OUT/progress.txt"
    prev="$st"
done
for p in $(own); do kill "$p" 2>/dev/null; done; kill -- -$PID 2>/dev/null; sleep 1
for p in $(own); do kill -9 "$p" 2>/dev/null; done; kill -9 -- -$PID 2>/dev/null
{ echo "run $TAG: $result in $(( $(date +%s) - t0 )) s; $sink"
  [ -f IEX/gov_out.txt ] && tr -d '\r' < IEX/gov_out.txt
  grep -hE "Protagonist Death|DEATHAND" "$DOCS/Baldur.lua" 2>/dev/null | tr -d '\r' | sed 's/^/Baldur.lua: /'; } > "$OUT/$TAG.txt"
[ -f IEX.log ] && tr -d '\r' < IEX.log > "$OUT/$TAG.IEX.log"
i=0; for f in "$DOCS"/ScrnShot/*; do [ -f "$f" ] && { cp "$f" "$OUT/$TAG-shot$i.${f##*.}"; i=$((i+1)); }; done
echo "$(date '+%F %T') $TAG: end $result" >> "$OUT/progress.txt"
echo "$TAG: $result; $(grep -h RESULT "$OUT/$TAG.txt")"
