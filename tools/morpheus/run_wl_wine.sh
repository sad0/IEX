#!/bin/bash
# Warlock (S&A #491) under IEX career rules, Windows build under Wine: probe tools/morpheus/wl_body.lua on an ALREADY
# MODDED private Windows game copy (IEX with career aprLevel + S&A 7.2 490 491 300 600 with tools/morpheus/0005 + 0009; IEX-data morpheus-compat/make_wl72.sh), HEADLESS (own Xvfb
# display, Wine audio drivers off). Only the probe (override/M_WLP.lua) is added and the "Chapter 1 Start" save copied in.
#   bash tools/morpheus/run_wl_wine.sh <game folder> <world|reload> [tag]
#   WL_DISPLAY  Xvfb display number (default :88)   WL_ONLY  case ids to run ("FW W3M")
. "$(cd "$(dirname "$0")" && pwd)/../linux/env.sh"
set -u
# Headless: our own X server, whatever env.sh set.
WL_DISPLAY="${WL_DISPLAY:-:88}"
Xvfb "$WL_DISPLAY" -screen 0 1280x1024x24 -nolisten tcp >/dev/null 2>&1 &
XVFB=$!
trap 'kill $XVFB 2>/dev/null' EXIT
export DISPLAY="$WL_DISPLAY"
export WINEPREFIX="${IEX_WINEPREFIX:-$IEX_DATA/wine/iex}" WINEDEBUG=-all
export WINEDLLOVERRIDES="winepulse.drv,winealsa.drv,wineoss.drv=d;mscoree,mshtml="
sleep 1
SRC="$(cd "$(dirname "$0")/../.." && pwd)"
COPY="$(realpath "${1:?game folder}")"
SAVE="000000007-Chapter 1 Start"
OUT="$IEX_DATA/morpheus-compat/results"
MODE="${2:-world}"
NAME="$(tr -d '\r' < "$COPY/engine.lua" | sed -n 's/^engine_name = "\(.*\)"$/\1/p')"
DOCS="$WINEPREFIX/drive_c/users/$USER/Documents/$NAME"
TIMEOUT="${WL_TIMEOUT:-2400}"
TAG="${3:-wl-$MODE-$(date +%m%d-%H%M)}"
case "$COPY" in "$(realpath "$IEX_GAMES")"/*) ;; *) echo "not a private test copy under $IEX_GAMES: $COPY"; exit 1 ;; esac
[ -n "$NAME" ] || { echo "no engine_name in $COPY/engine.lua"; exit 1; }
for f in "$COPY/IEXLauncher.exe" "$IEX_DOCSRC/save/$SAVE/BALDUR.SAV"; do
    [ -e "$f" ] || { echo "missing: $f"; exit 1; }
done
mkdir -p "$OUT"
cd "$COPY" || exit 1
[ -f steam_appid.txt ] && mv -f steam_appid.txt steam_appid.txt.disabled
# probe (body run inside load() + pcall: a load error never stops the game); WL_KITS from the installed KITLIST
python3 -I - "$SRC/tools/morpheus/wl_body.lua" override/M_WLP.lua "$MODE" "${WL_ONLY:-}" override/KITLIST.2DA <<'PY'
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
open(sys.argv[2], 'w').write("WL_MODE = '%s'\n" % sys.argv[3] + sel +
    "WL_KITS = {%s}\n" % ", ".join("%s = %d" % kv for kv in sorted(kits.items())) +
    "local src = [==========[\n" + body + "\n]==========]\n"
    "local fn, err = (loadstring or load)(src, '=wlp')\nlocal ok = fn ~= nil\n"
    "if fn then ok, err = pcall(fn) end\n"
    "if not ok and IEX_Log then pcall(IEX_Log, '[WL] load error ' .. tostring(err)) end\n")
PY
grep -q "WL_KITS = {fey" override/M_WLP.lua || { echo "pact kits not found in override/KITLIST.2DA"; exit 1; }
mkdir -p "$DOCS/save"
if [ "$MODE" = world ]; then rm -rf "$DOCS/save/"*; cp -r "$IEX_DOCSRC/save/$SAVE" "$DOCS/save/000000099-CAREER"; fi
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

status() { [ -f IEX/wl_status.txt ] && tr -d '\r' < IEX/wl_status.txt | tail -1; }
own() { pgrep -f "Baldur.exe" | while read -r p; do
    [ "$(readlink /proc/$p/cwd 2>/dev/null)" = "$COPY" ] && echo "$p"; done; }
iex_guard_docs "$DOCS"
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
            if [ $((now - last)) -ge 1 ]; then
                for p in $pids; do for w in $(xdotool search --pid "$p" 2>/dev/null); do
                    xdotool windowfocus "$w" 2>/dev/null; xdotool key F12; done; done
                last=$now
            fi ;;
        DONE*) result=done; break ;;
        "save not found"*|*"load error"*) result="$st"; break ;;
    esac
done
for p in $(own); do kill "$p" 2>/dev/null; done; sleep 2; for p in $(own); do kill -9 "$p" 2>/dev/null; done
{ echo "run $TAG (Windows build under Wine): $result, status '$(status)'"; [ -f IEX/wl_out.txt ] && tr -d '\r' < IEX/wl_out.txt; } > "$OUT/$TAG.txt"
{ echo "--- IEX/missing_api.txt"; [ -f IEX/missing_api.txt ] && tr -d '\r' < IEX/missing_api.txt; } >> "$OUT/$TAG.txt"
[ -f IEX.log ] && tr -d '\r' < IEX.log > "$OUT/$TAG.IEX.log"
echo "$TAG : $result, status '$(status)', $(( $(date +%s) - t0 )) s -> $OUT/$TAG.txt"
