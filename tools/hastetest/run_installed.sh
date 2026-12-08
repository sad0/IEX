#!/bin/bash
# tools/hastetest probe on an ALREADY MODDED private Linux game copy (IEX installed by its WeiDU installer, other mods
# after it), native Linux, HEADLESS (own Xvfb display, never John's screen, keyboard or mouse). Nothing of the game's
# install is replaced: only the probe (override/M_HST.lua, HST.menu, M_HSTIDS.lua with the ids of the game's own
# STATS.IDS) is added, and the "Chapter 1 Start" save copied in. Used for the Skills and Abilities Swiftblade test:
#   HST_ONLY=swiftblade bash tools/hastetest/run_installed.sh <game folder> [tag]
# (game made by IEX-data/morpheus-compat/make_sa_full.sh). Paths from tools/linux/env.sh.
#   HST_DISPLAY       Xvfb display number (default :89)
#   HST_ONLY          probe phase (swiftblade, meta; empty = every phase, which needs the run_linux.sh resources)
IEX_WIN_X=0 IEX_WIN_Y=0  # inside our Xvfb screen
. "$(cd "$(dirname "$0")" && pwd)/../linux/env.sh"
set -u
# Headless: our own X server, whatever env.sh set.
HST_DISPLAY="${HST_DISPLAY:-:89}"
Xvfb "$HST_DISPLAY" -screen 0 1280x1024x24 -nolisten tcp >/dev/null 2>&1 &
XVFB=$!
trap 'kill $XVFB 2>/dev/null' EXIT
export DISPLAY="$HST_DISPLAY"
sleep 1
SRC="$(cd "$(dirname "$0")/../.." && pwd)"
COPY="$(realpath "${1:?game folder}")"
SAVE="000000007-Chapter 1 Start"
OUT="$IEX_DATA/hastetest"
NAME="$(sed -n 's/^engine_name = "\(.*\)"$/\1/p' "$COPY/engine.lua")"
DOCS="$HOME/.local/share/$NAME"
TIMEOUT="${DCE_TIMEOUT:-900}"
TAG="${2:-installed-$(date +%m%d-%H%M)}"
case "$COPY" in "$(realpath "$IEX_GAMES")"/*) ;; *) echo "not a private test copy under $IEX_GAMES: $COPY"; exit 1 ;; esac
[ -n "$NAME" ] || { echo "no engine_name in $COPY/engine.lua"; exit 1; }
for f in "$COPY/iex-launch.sh" "$IEX_DOCSRC/save/$SAVE/BALDUR.SAV"; do
    [ -e "$f" ] || { echo "missing: $f"; exit 1; }
done
mkdir -p "$OUT"
cd "$COPY" || exit 1
[ -f steam_appid.txt ] && mv -f steam_appid.txt steam_appid.txt.disabled
python3 -I - override "${HST_ONLY:-}" <<'PY' || exit 1
import os, re, sys
out, only = sys.argv[1], sys.argv[2]
ids = next(os.path.join(out, n) for n in os.listdir(out) if n.lower() == 'stats.ids')
names = {}
for line in open(ids, encoding='latin-1'):
    m = re.match(r'\s*(0x[0-9a-fA-F]+|\d+)\s+(\w+)', line)
    if m and m.group(2).startswith('IEX_'):
        names[m.group(2)] = int(m.group(1), 0)
with open(os.path.join(out, 'M_HSTIDS.lua'), 'w') as f:
    f.write('HST_IDS = {\n' + ''.join('  %s = %d,\n' % kv for kv in sorted(names.items())) + '}\n')
    f.write('HST_ONLY = %s\n' % ('"%s"' % only if only else 'nil'))
print('M_HSTIDS.lua: %d IEX stats, HST_ONLY=%s' % (len(names), only or '-'))
PY
# probe (body run inside load() + pcall: a load error never stops the game)
python3 -I - "$SRC/tools/hastetest/probe/hst_body.lua" override/M_HST.lua <<'PY'
import sys
body = open(sys.argv[1]).read()
open(sys.argv[2], 'w').write("local src = [==========[\n" + body + "\n]==========]\n"
    "local fn, err = (loadstring or load)(src, '=hst')\nlocal ok = fn ~= nil\n"
    "if fn then ok, err = pcall(fn) end\n"
    "if not ok and IEX_Log then pcall(IEX_Log, '[HST] load error ' .. tostring(err)) end\n")
PY
cp "$SRC/tools/hastetest/probe/HST.menu" override/
mkdir -p "$DOCS/save"
rm -rf "$DOCS/save/"*
cp -r "$IEX_DOCSRC/save/$SAVE" "$DOCS/save/000000099-HASTETEST"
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
rm -f IEX/hastetest_status.txt IEX/hastetest_out.txt IEX.log

status() { tail -1 IEX/hastetest_status.txt 2>/dev/null; }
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
        *"screen ready"*|loading*|"main file loaded"|"opening load screen")
            # the window is looked up again each time: SDL may replace the first window it creates
            if [ $((now - last)) -ge 3 ]; then
                win=$(xdotool search --pid $PID 2>/dev/null | tail -1)
                [ -n "$win" ] && { iex_window "$win"; xdotool key --window "$win" F11; }
                last=$now
            fi ;;
        DONE*) result=done; break ;;
        "save not found"*|*"load error"*) result="$st"; break ;;
    esac
done
kill $PID 2>/dev/null; sleep 1; kill -9 $PID 2>/dev/null
{ echo "run $TAG : $result, status '$(status)'"; cat IEX/hastetest_out.txt 2>/dev/null; } > "$OUT/$TAG.txt"
cp IEX.log "$OUT/$TAG.IEX.log" 2>/dev/null
cloud=$(grep -l '\.cloud:' ./*.log "$DOCS"/*.log 2>/dev/null | wc -l)
echo "$TAG : $result, status '$(status)', $(( $(date +%s) - t0 )) s, .cloud: log files $cloud -> $OUT/$TAG.txt"
