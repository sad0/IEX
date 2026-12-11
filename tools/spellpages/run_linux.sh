#!/bin/bash
# Spell book page arrows in-game test, native Linux, on its own Xvfb display (never John's screen), sound muted: private
# copy of the vanilla Linux BG2EE 2.7.3 test game with IEX files, IEXMULTI.2DA, the probe
# tools/spellpages/probe/sp_body.lua and the "Chapter 1 Start" save as "SPAG". See docs/SPELL_PAGES.md.
#   bash tools/spellpages/run_linux.sh <outdir> [option 1|0] [libiex build folder]
# Option 1: Baldur.lua [IEX] 'Spell Book Arrows' = 1, pages walked up to wizard 10 / priest 8. Option 0: no arrows.
# SP_MODE=hla (option 1): Player1 learns and memorizes 2 wizard + 2 priest HLA spells, quick save (SaveGame(9)), HLA
#   pages 10 / 8 shot; the save is copied to <outdir>/000000098-HLA PAGES.
# SP_MODE=hlaoff (option 0) SP_SEEDSAVE=<that folder>: loads it, HLAs back on pages 9 / 7, no arrows.
# Also used by tools/spelllevels/run_linux.sh: SP_PROBE=<probe body>, SP_OPTKEY=<Baldur.lua [IEX] key of the option>,
# SP_COPY=<game copy name>, SP_KEEPSAVE=<name>: the quick save copied to <outdir>/<name>.
# UI mods: SP_BASE=<installed copy with the UI mod> SP_UIMOD=1 [SP_WINSIZE="1920 1080"] (tools/spelllevels/run_ui.sh).
. "$(cd "$(dirname "$0")" && pwd)/../linux/env.sh"
set -u
SRC="$(cd "$(dirname "$0")/../.." && pwd)"
OUTD="$1"
OPT="${2:-1}"
BUILD="${3:-$IEX_BUILD_ROOT/spellpages}"
BASE="${SP_BASE:-$IEX_DATA/testgame/bg2ee-linux-2.7.3}"
SAVE="000000007-Chapter 1 Start"
COPY="$IEX_GAMES/${SP_COPY:-spellpages}"
PROBE="${SP_PROBE:-$SRC/tools/spellpages/probe/sp_body.lua}"
OPTKEY="${SP_OPTKEY:-Spell Book Arrows}"
NAME="Baldur's Gate II - Enhanced Edition (IEX ${SP_COPY:-spellpages} linux)"
DOCS="$HOME/.local/share/$NAME"
TIMEOUT="${SP_TIMEOUT:-600}"
XD="${SP_DISPLAY:-:97}"
export IEX_WIN_X=0 IEX_WIN_Y=0 DISPLAY="$XD"
# No sound on John's desktop: OpenAL Soft null backend, SDL dummy audio, and a muted PipeWire null sink of our own
# for anything that still opens a stream (checked with pactl during the run).
export ALSOFT_DRIVERS=null SDL_AUDIODRIVER=dummy
MUTE_SINK=iex_test_mute
if command -v pactl >/dev/null; then
    pactl list short sinks | awk '{print $2}' | grep -qx "$MUTE_SINK" || \
        pactl load-module module-null-sink sink_name=$MUTE_SINK sink_properties=device.description=IEX-test-mute >/dev/null
    pactl set-sink-mute $MUTE_SINK 1
    export PULSE_SINK=$MUTE_SINK
fi
unset WAYLAND_DISPLAY
pgrep -f "Xvfb $XD " >/dev/null || { setsid Xvfb "$XD" -screen 0 1920x1080x24 -nolisten tcp >/dev/null 2>&1 < /dev/null & sleep 2; }

for f in "$BUILD/libiex.so" "$BASE/chitin.key" "$SRC/weidu/IEX/multiclass/iexmulti.2da" "$IEX_DOCSRC/save/$SAVE/BALDUR.SAV"; do
    [ -e "$f" ] || { echo "missing: $f"; exit 1; }
done
mkdir -p "$OUTD"
[ -f "$COPY/chitin.key" ] || python3 -I "$SRC/tools/difftest/make_copy.py" "$BASE" "$COPY" || exit 1
cd "$COPY" || exit 1
[ -f steam_appid.txt ] && mv -f steam_appid.txt steam_appid.txt.disabled
mkdir -p override override_off IEX/engine
# SP_UIMOD=1 (a copy with a UI mod installed: LeUI, Infinity UI++): their own M_*.lua stay, only earlier test probes
# go; otherwise every M_*.lua but ours.
for f in override/M_*.lua; do
    case "$f" in
        override/M_SP.lua) ;;
        override/M_IEXTST.lua|override/M_LTEST.lua) [ -f "$f" ] && mv -f "$f" override_off/ ;;
        *) [ -z "${SP_UIMOD:-}" ] && [ -f "$f" ] && mv -f "$f" override_off/ ;;
    esac
done
cp "$SRC/weidu/IEX/multiclass/iexmulti.2da" override/IEXMULTI.2DA
# SP_OVERRIDE=<folder>: its files go to override/ for this run only (the previous run's extra files are removed first,
# listed in override/.sp_extra).
[ -f override/.sp_extra ] && while read -r f; do rm -f "override/$f"; done < override/.sp_extra && rm -f override/.sp_extra
if [ -n "${SP_OVERRIDE:-}" ]; then
    for f in "$SP_OVERRIDE"/*; do cp "$f" override/ && basename "$f" >> override/.sp_extra; done
fi
cp "$BUILD/libiex.so" .
cp "$SRC"/lua/*.lua IEX/ && cp "$SRC"/engine/*.iexd IEX/engine/ && cp "$SRC"/ui/*.menu override/
cp "$SRC/tools/linux/iex-launch.sh" .
python3 -I - "$PROBE" override/M_SP.lua "$OPT" "${SP_MODE:-}" "${SP_SAVEKEY:-SPAG}" <<'PY'
import sys
body = "SP_OPTION = %d\nSP_MODE = %s\nSP_SAVEKEY = '%s'\n" % (int(sys.argv[3]), repr(sys.argv[4]) if sys.argv[4] else 'nil', sys.argv[5]) + open(sys.argv[1]).read()
open(sys.argv[2], 'w').write("local src = [==========[\n" + body + "\n]==========]\n"
    "local fn, err = (loadstring or load)(src, '=spag')\nlocal ok = fn ~= nil\n"
    "if fn then ok, err = pcall(fn) end\n"
    "if not ok and IEX_Log then pcall(IEX_Log, '[SP] load error ' .. tostring(err)) end\n")
PY
printf 'engine_name = "%s"\nengine_mode = 1 -- 0 = BGEE, 1 = BG2EE, 2 = IWDEE\n' "$NAME" > engine.lua
mkdir -p "$DOCS/save"
rm -rf "$DOCS/save/"*
if [ -n "${SP_SEEDSAVE:-}" ]; then cp -r "$SP_SEEDSAVE" "$DOCS/save/"; else cp -r "$IEX_DOCSRC/save/$SAVE" "$DOCS/save/000000099-SPAG"; fi
cat > "$DOCS/Baldur.lua" <<'LUA'
SetPrivateProfileString('Language','Text','en_US')
SetPrivateProfileString('Program Options','Disable Movies','1')
SetPrivateProfileString('Program Options','Volume Master','0')
SetPrivateProfileString('IEX','Skip Intro Movies','1')
SetPrivateProfileString('MOVIES','BLACKPIT','1')
SetPrivateProfileString('MOVIES','INTRO15F','1')
SetPrivateProfileString('MOVIES','LOGO','1')
SetPrivateProfileString('MOVIES','INTRO','1')
SetPrivateProfileString('Game Options','Auto Pause State','0')
LUA
echo "SetPrivateProfileString('IEX','$OPTKEY','$OPT')" >> "$DOCS/Baldur.lua"
[ -n "${SP_EXTRA_INI:-}" ] && echo "$SP_EXTRA_INI" >> "$DOCS/Baldur.lua"
rm -f IEX/spag_status.txt IEX/spag_out.txt IEX.log
status() { tail -1 IEX/spag_status.txt 2>/dev/null; }
grab() { ffmpeg -loglevel error -y -f x11grab -video_size 1920x1080 -i "$XD" -frames:v 1 "$OUTD/$1.png"; }
# Our game's own streams, if any, go to the muted sink (never touches other apps' streams).
mute_check() {
    command -v pactl >/dev/null || return
    local pids=" $PID "
    for p in $(pgrep -f "BaldursGateII" 2>/dev/null); do [ "$(readlink /proc/$p/cwd)" = "$COPY" ] && pids="$pids$p "; done
    pactl list sink-inputs 2>/dev/null | awk -v pids="$pids" '
        /^Sink Input #/ {id=substr($3,2)} /application.process.id = / {gsub(/"/,"",$3); if (index(pids, " " $3 " ")) print id}' |
    while read -r id; do pactl move-sink-input "$id" $MUTE_SINK; pactl set-sink-input-mute "$id" 1; echo "muted stream $id" >> "$OUTD/mute.txt"; done
}
export IEX_SKIP_INTRO=1
iex_guard_docs "$DOCS"; iex_exec_bit "$PWD"
setsid ./iex-launch.sh > game.out 2>&1 < /dev/null &
PID=$!
t0=$(date +%s); win=""; lastf=0; result=timeout; lastshot=""; lastkey=""
while [ $(( $(date +%s) - t0 )) -lt $TIMEOUT ]; do
    sleep 0.3
    kill -0 $PID 2>/dev/null || { result="exited ($(status))"; break; }
    mute_check
    w=$(xdotool search --pid $PID 2>/dev/null | tail -1)
    if [ -n "$w" ] && [ "$w" != "$win" ]; then
        win=$w; xdotool windowmove "$win" 0 0 2>/dev/null
        # SP_WINSIZE="1920 1080": larger window (Infinity UI++ books need 1280 px wide)
        [ -n "${SP_WINSIZE:-}" ] && xdotool windowsize "$win" $SP_WINSIZE 2>/dev/null
    fi
    [ -z "$win" ] && continue
    st=$(status)
    # A status other than KEY re-arms the key sender, so the same KEY status twice in a row (two steps) is sent twice.
    case "$st" in KEY*) ;; *) lastkey="" ;; esac
    case "$st" in
        DONE*) result=done; break ;;
        *"load error"*|"save not found"*) result="$st"; break ;;
        SHOT*)
            name=$(echo "$st" | awk '{print $2}')
            if [ "$name" != "$lastshot" ]; then sleep 1.5; grab "$name"; lastshot="$name"; fi ;;
        KEY*)
            k=$(echo "$st" | awk '{print $2}')
            if [ "$st" != "$lastkey" ]; then
                xdotool windowfocus "$win" 2>/dev/null; sleep 0.3
                # A modifier is held for a few frames before the key: sent in one burst, the game reads the F key
                # before it has Shift down (EEex_Key_IsDown false in the right click listener).
                case "$k" in
                    *+*) mod=${k%+*}; xdotool keydown --window "$win" "$mod"; sleep 0.3
                         xdotool key --window "$win" "${k##*+}"; sleep 0.3; xdotool keyup --window "$win" "$mod" ;;
                    *) xdotool key --window "$win" "$k" ;;
                esac
                sleep 0.8
                lastkey="$st"
            fi ;;
    esac
    case "$st" in
        *"- keys")
            now=$(date +%s%N); now=$((now / 1000000))
            if [ $((now - lastf)) -ge 1200 ]; then
                xdotool windowfocus "$win" 2>/dev/null; xdotool key --window "$win" Scroll_Lock; lastf=$now
            fi ;;
    esac
done
grab last
{ echo "sink-inputs at the end:"; pactl list short sink-inputs 2>/dev/null; } >> "$OUTD/mute.txt"
kill -- -$PID 2>/dev/null; kill $PID 2>/dev/null; sleep 1; kill -9 -- -$PID 2>/dev/null; kill -9 $PID 2>/dev/null
pgrep -f "^./BaldursGateII" -a | while read -r p c; do [ "$(readlink /proc/$p/cwd)" = "$COPY" ] && kill -9 "$p"; done
{ echo "run option $OPT (src $(git -C "$SRC" log --oneline -1 | cut -c1-60), lib $BUILD): $result, status '$(status)'"; cat IEX/spag_out.txt 2>/dev/null; } > "$OUTD/result.txt"
cp IEX.log game.out "$OUTD/" 2>/dev/null
KEEP="${SP_KEEPSAVE:-}"; [ "${SP_MODE:-}" = hla ] && KEEP="000000098-HLA PAGES"
if [ -n "$KEEP" ]; then
    q=$(ls -d "$DOCS/save/"*Quick* 2>/dev/null | head -1)
    if [ -n "$q" ]; then rm -rf "${OUTD:?}/$KEEP"; cp -r "$q" "$OUTD/$KEEP"; echo "save: $q -> $OUTD/$KEEP" >> "$OUTD/result.txt"
    else echo "save: no quick save found in $DOCS/save" >> "$OUTD/result.txt"; fi
fi
echo "spellpages (option $OPT) : $result, status '$(status)', $(( $(date +%s) - t0 )) s -> $OUTD"
