#!/bin/bash
# Warlock (S&A #491) at character creation under IEX career rules: probe tools/morpheus/wlc_body.lua on an ALREADY
# MODDED private Linux game copy (IEX with career aprLevel + S&A 7.2 490 491 300 600 with tools/morpheus/0005 + 0009; IEX-data morpheus-compat/make_wl72.sh), native Linux,
# HEADLESS (own Xvfb display, audio off by tools/linux/env.sh). Only the probe (override/M_WLP.lua + FSPROBE.menu,
# which ticks it every frame) is added. New game, creation, then checks in the world.
#   bash tools/morpheus/run_wlc.sh <game folder> <FW|FWfiend|W|FT> [tag]
#   WL_DISPLAY  Xvfb display number (default :86)
IEX_WIN_X=0 IEX_WIN_Y=0  # inside our Xvfb screen
. "$(cd "$(dirname "$0")" && pwd)/../linux/env.sh"
set -u
# Headless: our own X server, whatever env.sh set.
WL_DISPLAY="${WL_DISPLAY:-:86}"
Xvfb "$WL_DISPLAY" -screen 0 1280x1024x24 -nolisten tcp >/dev/null 2>&1 &
XVFB=$!
trap 'kill $XVFB 2>/dev/null' EXIT
export DISPLAY="$WL_DISPLAY"
sleep 1
SRC="$(cd "$(dirname "$0")/../.." && pwd)"
COPY="$(realpath "${1:?game folder}")"
SAVE="000000007-Chapter 1 Start"
OUT="$IEX_DATA/morpheus-compat/results"
MODE="${2:-FW}"
NAME="$(sed -n 's/^engine_name = "\(.*\)"$/\1/p' "$COPY/engine.lua")"
DOCS="$HOME/.local/share/$NAME"
TIMEOUT="${WL_TIMEOUT:-2400}"
TAG="${3:-wlc-$MODE-$(date +%m%d-%H%M)}"
case "$COPY" in "$(realpath "$IEX_GAMES")"/*) ;; *) echo "not a private test copy under $IEX_GAMES: $COPY"; exit 1 ;; esac
[ -n "$NAME" ] || { echo "no engine_name in $COPY/engine.lua"; exit 1; }
for f in "$COPY/iex-launch.sh" "$IEX_DOCSRC/save/$SAVE/BALDUR.SAV"; do
    [ -e "$f" ] || { echo "missing: $f"; exit 1; }
done
mkdir -p "$OUT"
cd "$COPY" || exit 1
[ -f steam_appid.txt ] && mv -f steam_appid.txt steam_appid.txt.disabled
# probe (body run inside load() + pcall: a load error never stops the game); WL_KITS from the installed KITLIST
python3 -I - "$SRC/tools/morpheus/wlc_body.lua" override/M_WLP.lua "$MODE" "" override/KITLIST.2DA <<'PY'
import sys, re
body = open(sys.argv[1]).read()
only = sys.argv[4].split()
keys = {'MO_WARLOCK': 'name', 'MO_WLFIEND': 'fiend', 'MO_WLHEX': 'hex', 'MO_WLFEY': 'fey'}
kits = {}
for line in open(sys.argv[5], errors='replace'):
    f = line.split()
    if len(f) > 2 and f[1].upper() in keys:
        kits[keys[f[1].upper()]] = int(f[-1], 16) & 0xFFFF
sel = ("WL_ONLY = {%s}\n" % ", ".join("['%s'] = true" % c for c in only)) if only else ""
open(sys.argv[2], 'w').write("WLC_CASE = '%s'\n" % sys.argv[3] + sel +
    "WL_KITS = {%s}\n" % ", ".join("%s = %d" % kv for kv in sorted(kits.items())) +
    "local src = [==========[\n" + body + "\n]==========]\n"
    "local fn, err = (loadstring or load)(src, '=wlp')\nlocal ok = fn ~= nil\n"
    "if fn then ok, err = pcall(fn) end\n"
    "if not ok and IEX_Log then pcall(IEX_Log, '[WL] load error ' .. tostring(err)) end\n")
PY
grep -q "WL_KITS = {fey" override/M_WLP.lua || { echo "pact kits not found in override/KITLIST.2DA"; exit 1; }
cp "$SRC/tools/morpheus/FSPROBE.menu" override/
mkdir -p "$DOCS/save"
rm -rf "$DOCS/save/"*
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
rm -f IEX/wl_status.txt IEX/wl_out.txt IEX.log

status() { tail -1 IEX/wl_status.txt 2>/dev/null; }
export IEX_SKIP_INTRO=1
iex_guard_docs "$DOCS"; iex_exec_bit "$PWD"
./iex-launch.sh > game.out 2>&1 &
PID=$!
t0=$(date +%s); win=""; last=0; result=timeout
while [ $(( $(date +%s) - t0 )) -lt $TIMEOUT ]; do
    sleep 0.5
    kill -0 $PID 2>/dev/null || { result="exited ($(status))"; break; }
    if [ -z "$win" ]; then
        win=$(xdotool search --pid $PID 2>/dev/null | tail -1)
        [ -n "$win" ] && iex_window "$win"
    fi
    st=$(status)
    now=$(date +%s)
    case "$st" in
        *"- keys")
            # the window is looked up again each time: SDL may replace the first window it creates
            if [ -n "${WLC_KEYS:-}" ] && [ $((now - last)) -ge 1 ]; then
                win=$(xdotool search --pid $PID 2>/dev/null | tail -1)
                [ -n "$win" ] && { iex_window "$win"; xdotool key --window "$win" F12; }
                last=$now
            fi ;;
        DONE*) result=done; break ;;
        "save not found"*|*"load error"*) result="$st"; break ;;
    esac
done
kill $PID 2>/dev/null; sleep 1; kill -9 $PID 2>/dev/null
{ echo "run $TAG : $result, status '$(status)'"; cat IEX/wl_out.txt 2>/dev/null; } > "$OUT/$TAG.txt"
{ echo "--- IEX/missing_api.txt"; cat IEX/missing_api.txt 2>/dev/null; } >> "$OUT/$TAG.txt"
cp IEX.log "$OUT/$TAG.IEX.log" 2>/dev/null
cloud=$(grep -l '\.cloud:' ./*.log "$DOCS"/*.log 2>/dev/null | wc -l)
echo "$TAG : $result, status '$(status)', $(( $(date +%s) - t0 )) s, .cloud: log files $cloud -> $OUT/$TAG.txt"
