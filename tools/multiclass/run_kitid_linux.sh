#!/bin/bash
# Multiclass kit identity in-game test (tools/multiclass/probe/kitid_body.lua), native Linux, on its own Xvfb
# display (never John's screen), sound off (OpenAL null backend + a dedicated PipeWire null sink, unloaded at the end
# when this runner loaded it): private copy of the vanilla Linux BG2EE 2.7.3 test game with IEX files, IEXMULTI.2DA,
# two test rings (probe/make_kitid_items.py) and the "Chapter 1 Start" save as "KITID". The copy's .iexd gets test
# methods: engine GetKitMask, CInfGame::CheckItemUsable(sprite), CGameSprite::UpdateLuaStats.
#   bash tools/multiclass/run_kitid_linux.sh <outdir> [libiex build folder]
#   KID_ONLY="C Cadd"  only these cases; KID_SNEAK=1  3E sneak attack option on, backstab cases only (sneak attack
#   dice and crippling strike); KID_PRE  Lua lines put before the probe
. "$(cd "$(dirname "$0")" && pwd)/../linux/env.sh"
set -u
SRC="$(cd "$(dirname "$0")/../.." && pwd)"
OUTD="$1"
BUILD="${2:-$IEX_BUILD_ROOT/kitid}"
BASE="${XC_BASE:-$IEX_DATA/testgame/bg2ee-linux-2.7.3}"
SAVE="000000007-Chapter 1 Start"
COPY="$IEX_GAMES/kitid"
NAME="Baldur's Gate II - Enhanced Edition (IEX kitid linux)"
DOCS="$HOME/.local/share/$NAME"
TIMEOUT="${KID_TIMEOUT:-3600}"
XD="${KID_DISPLAY:-:91}"
export IEX_WIN_X=0 IEX_WIN_Y=0 DISPLAY="$XD"
# No sound on John's desktop: OpenAL Soft null backend (the game's audio) and SDL dummy audio.
export ALSOFT_DRIVERS=null SDL_AUDIODRIVER=dummy
unset WAYLAND_DISPLAY EGL_PLATFORM
pgrep -f "Xvfb $XD " >/dev/null || { setsid Xvfb "$XD" -screen 0 1920x1080x24 -nolisten tcp >/dev/null 2>&1 < /dev/null & sleep 2; }

for f in "$BUILD/libiex.so" "$BASE/chitin.key" "$SRC/weidu/IEX/multiclass/iexmulti.2da" "$IEX_DOCSRC/save/$SAVE/BALDUR.SAV"; do
    [ -e "$f" ] || { echo "missing: $f"; exit 1; }
done
mkdir -p "$OUTD"
[ -f "$COPY/chitin.key" ] || python3 -I "$SRC/tools/difftest/make_copy.py" "$BASE" "$COPY" || exit 1
cd "$COPY" || exit 1
[ -f steam_appid.txt ] && mv -f steam_appid.txt steam_appid.txt.disabled
mkdir -p override override_off IEX/engine
for f in override/M_*.lua; do
    case "$f" in override/M_KID.lua) ;; *) [ -f "$f" ] && mv -f "$f" override_off/ ;; esac
done
cp "$SRC/weidu/IEX/multiclass/iexmulti.2da" override/IEXMULTI.2DA
cp "$BUILD/libiex.so" .
cp "$SRC"/lua/*.lua IEX/ && cp "$SRC"/engine/*.iexd IEX/engine/ && cp "$SRC"/ui/*.menu override/
cp "$SRC/tools/linux/iex-launch.sh" .
cp "$SRC/tools/morpheus/FSPROBE.menu" override/
cat >> IEX/engine/linux64-bg2ee-2.7.3.iexd <<'EOF'
method CGameSprite IEX_TestKitMask fn:0x408150 u32
method CInfGame IEX_TestCheckItemUsable fn:0x2eb250 i32 ptr ptr ptr i32
method CGameSprite IEX_TestUpdateLuaStats fn:0x4be1d0 void
EOF
python3 -I "$SRC/tools/multiclass/probe/make_kitid_items.py" "$BASE" override || exit 1
python3 -I - "$SRC/tools/multiclass/probe/kitid_body.lua" override/M_KID.lua "${KID_ONLY:-}" "${KID_SNEAK:-}" <<'PY'
import os, sys
body = open(sys.argv[1]).read()
only = sys.argv[3].split()
pre = ("KID_ONLY = {" + ", ".join("['%s'] = true" % o for o in only) + "}\n") if only else ""
pre += "KID_SNEAK = true\n" if sys.argv[4] else ""
pre += os.environ.get('KID_PRE', '') + "\n"
open(sys.argv[2], 'w').write(pre + "local src = [==========[\n" + body + "\n]==========]\n"
    "local fn, err = (loadstring or load)(src, '=kitid')\nlocal ok = fn ~= nil\n"
    "if fn then ok, err = pcall(fn) end\n"
    "if not ok and IEX_Log then pcall(IEX_Log, '[KID] load error ' .. tostring(err)) end\n")
PY
printf 'engine_name = "%s"\nengine_mode = 1 -- 0 = BGEE, 1 = BG2EE, 2 = IWDEE\n' "$NAME" > engine.lua
mkdir -p "$DOCS/save"
rm -rf "$DOCS/save/"*
cp -r "$IEX_DOCSRC/save/$SAVE" "$DOCS/save/000000099-KITID"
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
[ -n "${KID_SNEAK:-}" ] && echo "SetPrivateProfileString('Game Options','3E Thief Sneak Attack','1')" >> "$DOCS/Baldur.lua"
rm -f IEX/kitid_status.txt IEX/kitid_out.txt IEX.log
status() { tail -1 IEX/kitid_status.txt 2>/dev/null; }
grab() { ffmpeg -loglevel error -y -f x11grab -video_size 1920x1080 -i "$XD" -frames:v 1 "$OUTD/$1.png"; }
export IEX_SKIP_INTRO=1
SINK=iex_kitid_mute
pactl list short sinks | grep -q $'\t'$SINK$'\t' || pactl load-module module-null-sink sink_name=$SINK sink_properties=device.description=IEX-kitid-mute > "$OUTD/sink_module.txt"
export PULSE_SINK=$SINK
iex_guard_docs "$DOCS"; iex_exec_bit "$PWD"
setsid ./iex-launch.sh > game.out 2>&1 < /dev/null &
PID=$!
t0=$(date +%s); win=""; lastf=0; result=timeout; lastshot=""
while [ $(( $(date +%s) - t0 )) -lt $TIMEOUT ]; do
    sleep 0.3
    kill -0 $PID 2>/dev/null || { result="exited ($(status))"; break; }
    w=$(xdotool search --pid $PID 2>/dev/null | tail -1)
    if [ -n "$w" ] && [ "$w" != "$win" ]; then win=$w; xdotool windowmove "$win" 0 0 2>/dev/null; fi
    [ -z "$win" ] && continue
    st=$(status)
    [ -z "${sunk:-}" ] && [ $(( $(date +%s) - t0 )) -gt 20 ] && { pactl list sink-inputs > "$OUTD/sink_inputs.txt" 2>&1; sunk=1; }
    case "$st" in
        DONE*) result=done; break ;;
        *"load error"*|"save not found"*) result="$st"; break ;;
        SHOT*)
            name=$(echo "$st" | awk '{print $2}')
            if [ "$name" != "$lastshot" ]; then sleep 1.5; grab "$name"; lastshot="$name"; fi ;;
    esac
    case "$st" in
        *"- keys")
            now=$(date +%s%N); now=$((now / 1000000))
            if [ $((now - lastf)) -ge 1200 ]; then
                xdotool windowfocus "$win" 2>/dev/null; xdotool key --window "$win" F11; lastf=$now
            fi ;;
    esac
done
grab last
pactl list sink-inputs > "$OUTD/sink_inputs_end.txt" 2>&1
kill -- -$PID 2>/dev/null; kill $PID 2>/dev/null; sleep 1; kill -9 -- -$PID 2>/dev/null; kill -9 $PID 2>/dev/null
pgrep -f "^./BaldursGateII" -a | while read -r p c; do [ "$(readlink /proc/$p/cwd)" = "$COPY" ] && kill -9 "$p"; done
{ echo "run (src $(git -C "$SRC" log --oneline -1 | cut -c1-60), lib $BUILD): $result, status '$(status)'"; cat IEX/kitid_out.txt 2>/dev/null; } > "$OUTD/result.txt"
cp IEX.log game.out "$OUTD/" 2>/dev/null
echo "kitid : $result, status '$(status)', $(( $(date +%s) - t0 )) s -> $OUTD"
[ -s "$OUTD/sink_module.txt" ] && pactl unload-module "$(cat "$OUTD/sink_module.txt")"
