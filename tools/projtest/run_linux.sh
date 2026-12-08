#!/bin/bash
# Projectile mutator test (opcode 408, docs/PROJECTILE_MUTATORS.md), native Linux, on a virtual display: the game runs
# inside a headless gamescope (never on the desktop; Xvfb crashes the game). The game folder must already hold IEX
# installed with WeiDU (and OlvynSpells component 1100 for the Olvyn steps); this script only adds the probe
# (tools/projtest/probe), a private Documents folder and the "Chapter 1 Start" save.
#   bash tools/projtest/run_linux.sh [tag]
# Paths come from tools/linux/env.sh (IEX_DATA, IEX_GAMES, IEX_DOCSRC; all overridable).
#   PJT_GAME      game folder (default $IEX_GAMES/projtest)
#   PJT_CASTER    party slot of the caster (default: first with memorized wizard spells of level 4+, else 0)
#   PJT_NEWTYPE   projectile type the opcode 408 test switches Magic Missile to (PROJECTL.IDS + 1, default 3)
#   PJT_TIMEOUT   seconds (default 400)
# Guards: audio off (OpenAL null backend + volumes 0), no startup movies, the probe never saves, keys only go to
# gamescope's own X server, only the gamescope started here (and its children) is killed.
. "$(cd "$(dirname "$0")" && pwd)/../linux/env.sh"
set -u
SRC="$(cd "$(dirname "$0")/../.." && pwd)"
GAME="${PJT_GAME:-$IEX_GAMES/projtest}"
SAVE="000000007-Chapter 1 Start"
OUT="$IEX_DATA/projtest"
TIMEOUT="${PJT_TIMEOUT:-400}"
TAG="${1:-linux-$(date +%m%d-%H%M)}"
# a new Documents folder per run (nothing of an earlier run is deleted)
NAME="Baldur's Gate II - Enhanced Edition (IEX projtest $TAG)"
DOCS="$HOME/.local/share/$NAME"

for f in "$GAME/libiex.so" "$GAME/iex-launch.sh" "$IEX_DOCSRC/save/$SAVE/BALDUR.SAV"; do
    [ -e "$f" ] || { echo "missing: $f"; exit 1; }
done
command -v gamescope >/dev/null || { echo "gamescope not found"; exit 1; }
mkdir -p "$OUT"
cd "$GAME" || exit 1
[ -f steam_appid.txt ] && mv -f steam_appid.txt steam_appid.txt.disabled
mkdir -p override override_off
# other test probes left in the source game
for f in override/M_IEXTST.lua override/M_SQFPS.lua override/M_DMG.lua; do [ -f "$f" ] && mv -f "$f" override_off/; done
# probe (body run inside load() + pcall: a load error never stops the game)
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
printf 'engine_name = "%s"\nengine_mode = 1 -- 0 = BGEE, 1 = BG2EE, 2 = IWDEE\n' "$NAME" > engine.lua
[ -e "$DOCS" ] && { echo "Documents folder exists, pick another tag: $DOCS"; exit 1; }
mkdir -p "$DOCS/save"
cp -r "$IEX_DOCSRC/save/$SAVE" "$DOCS/save/000000099-PROJTEST"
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
iex_guard_docs "$DOCS"; iex_exec_bit "$PWD"
for f in IEX/projtest_status.txt IEX/projtest_out.txt IEX.log gamescope.display; do [ -f "$f" ] && mv -f "$f" "$f.old"; done

status() { tail -1 IEX/projtest_status.txt 2>/dev/null; }
export IEX_SKIP_INTRO=1
# the game's X server is gamescope's Xwayland: its DISPLAY is written down for xdotool
setsid gamescope --backend headless -W 1280 -H 720 -- \
    sh -c 'echo "$DISPLAY" > gamescope.display; unset WAYLAND_DISPLAY; exec ./iex-launch.sh' > game.out 2>&1 &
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
                win=$(DISPLAY="$d" xdotool search --name "Baldur" 2>/dev/null | tail -1)
                [ -n "$win" ] && DISPLAY="$d" xdotool key --window "$win" F11
                last=$now
            fi ;;
        DONE*) result=done; break ;;
        "save not found"*|*"load error"*) result="$st"; break ;;
    esac
done
# gamescope runs in its own session (setsid): end it and the game it started
kill -- -$PID 2>/dev/null; sleep 2; kill -0 $PID 2>/dev/null && kill -9 -- -$PID 2>/dev/null
{ echo "run $TAG : $result, status '$(status)'"; cat IEX/projtest_out.txt 2>/dev/null; } > "$OUT/$TAG.txt"
cp IEX.log "$OUT/$TAG.IEX.log" 2>/dev/null
echo "$TAG : $result, status '$(status)', $(( $(date +%s) - t0 )) s -> $OUT/$TAG.txt"
