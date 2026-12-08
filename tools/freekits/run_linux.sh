#!/bin/bash
# Free Kits / Free Dual Class in-game test, native Linux (native Linux; docs/FREE_KITS.md). Private copy of the vanilla
# Linux BG2EE 2.7.3 test game with IEX files copied in, IEXMULTI.2DA (the multiclass module needs it), the probe
# (tools/freekits/probe/fk_body.lua) and, for the dual mode, the "Chapter 1 Start" save as "FREEKITS".
#   bash tools/freekits/run_linux.sh <gnome|fighter|dual|paladin|paladinkit|monk|bard|sorcerer|shaman|mageshaman|bardgen|paladinsrc|sorcsrc|magebard|bardmage|humanmulti|extmulti|redual|intomulti|matrix> <0|1> [tag]
# matrix: many multiclass / dual-class cases in one session (tools/freekits/probe/mx_body.lua; MX_ONLY="SP1 PS2"
# runs only those cases); options Extended Dual Class and Free Dual Class = the second argument.
# The second argument is the value of Baldur.lua [IEX] 'Free Kits' and 'Free Dual Class' (humanmulti: also 'Multiclass
# Races'; extmulti / redual: 'Extended Dual Class', with 'Free Dual Class' 0).
# Paths come from tools/linux/env.sh (IEX_DATA, IEX_GAMES, IEX_DOCSRC, IEX_BUILD_ROOT; all overridable).
#   IEX_LINUX_BUILD   folder holding libiex.so (default $IEX_BUILD_ROOT/freekits)
#   FK_BASE           source game (default $IEX_DATA/testgame/bg2ee-linux-2.7.3)
# Guards as tools/multiclass/run_linux.sh: private copy, steam_appid.txt disabled, audio off, no movies, test screen,
# background key events only, timeout, the probe never saves, only the game started here is killed.
. "$(cd "$(dirname "$0")" && pwd)/../linux/env.sh"
set -u
SRC="$(cd "$(dirname "$0")/../.." && pwd)"
MODE="${1:-gnome}"; OPT="${2:-1}"
TAG="${3:-$MODE-opt$OPT}"
BASE="${FK_BASE:-$IEX_DATA/testgame/bg2ee-linux-2.7.3}"
SAVE="000000007-Chapter 1 Start"
BUILD="${IEX_LINUX_BUILD:-$IEX_BUILD_ROOT/freekits}"
COPY="$IEX_GAMES/freekits"
OUT="$IEX_DATA/freekits"
NAME="Baldur's Gate II - Enhanced Edition (IEX freekits linux)"
DOCS="$HOME/.local/share/$NAME"
TIMEOUT="${FK_TIMEOUT:-300}"
[ "$MODE" = matrix ] && TIMEOUT="${FK_TIMEOUT:-3000}"
BODY="$SRC/tools/freekits/probe/fk_body.lua"
[ "$MODE" = matrix ] && BODY="$SRC/tools/freekits/probe/mx_body.lua"

case "$MODE" in gnome|fighter|dual|paladin|paladinkit|monk|bard|sorcerer|shaman|mageshaman|bardgen|paladinsrc|sorcsrc|magebard|bardmage|humanmulti|extmulti|redual|intomulti|matrix) ;; *) echo "mode: see tools/freekits/probe/fk_body.lua"; exit 1 ;; esac
case "$OPT" in 0|1) ;; *) echo "option: 0 or 1"; exit 1 ;; esac
for f in "$BUILD/libiex.so" "$BASE/chitin.key" "$SRC/weidu/IEX/multiclass/iexmulti.2da" "$IEX_DOCSRC/save/$SAVE/BALDUR.SAV"; do
    [ -e "$f" ] || { echo "missing: $f"; exit 1; }
done
mkdir -p "$OUT"
[ -f "$COPY/chitin.key" ] || python3 -I "$SRC/tools/difftest/make_copy.py" "$BASE" "$COPY" || exit 1
cd "$COPY" || exit 1
[ -f steam_appid.txt ] && mv -f steam_appid.txt steam_appid.txt.disabled
mkdir -p override override_off
for f in override/M_*.lua; do
    case "$f" in override/M_FK.lua) ;; *) [ -f "$f" ] && mv -f "$f" override_off/ ;; esac
done
cp "$SRC/weidu/IEX/multiclass/iexmulti.2da" override/IEXMULTI.2DA
cp "$BUILD/libiex.so" .
mkdir -p IEX/engine
cp "$SRC"/lua/*.lua IEX/ && cp "$SRC"/engine/*.iexd IEX/engine/ && cp "$SRC"/ui/*.menu override/
cp "$SRC/tools/linux/iex-launch.sh" .
# probe (body run inside load() + pcall: a load error never stops the game)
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
printf 'engine_name = "%s"\nengine_mode = 1 -- 0 = BGEE, 1 = BG2EE, 2 = IWDEE\n' "$NAME" > engine.lua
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
# free rules / extended dual-class modes: their own option, the others off
case "$MODE" in
    humanmulti) printf "SetPrivateProfileString('IEX','Multiclass Races','%s')\n" "$OPT" >> "$DOCS/Baldur.lua" ;;
    extmulti|redual|intomulti) printf "SetPrivateProfileString('IEX','Extended Dual Class','%s')\nSetPrivateProfileString('IEX','Free Dual Class','0')\n" "$OPT" >> "$DOCS/Baldur.lua" ;;
    matrix) printf "SetPrivateProfileString('IEX','Extended Dual Class','%s')\n" "$OPT" >> "$DOCS/Baldur.lua" ;;
esac
rm -f IEX/freekits_status.txt IEX/freekits_out.txt IEX.log

status() { tail -1 IEX/freekits_status.txt 2>/dev/null; }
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
{ echo "run $TAG ($MODE, option $OPT): $result, status '$(status)'"; cat IEX/freekits_out.txt 2>/dev/null; } > "$OUT/$TAG.txt"
cp IEX.log "$OUT/$TAG.IEX.log" 2>/dev/null
cp game.out "$OUT/$TAG.game.out" 2>/dev/null
echo "$TAG : $result, status '$(status)', $(( $(date +%s) - t0 )) s -> $OUT/$TAG.txt"
