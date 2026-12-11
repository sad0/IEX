#!/bin/bash
# Extra Spell Levels in-game test with a UI mod (docs/SPELL_LEVELS.md "UI mods"): same probe and runner as
# run_linux.sh, on a private copy of an installed game that has the UI mod (LeUI, Infinity UI++).
#   bash tools/spelllevels/run_ui.sh <leui|uipp> <outdir> <mode> [libiex build folder] [seed save]
# Base copies: $IEX_GAMES/leui (LeUI 4.9.1) and $IEX_GAMES/uipp (Infinity UI++ 1.4), override M_*.lua of the UI
# mod kept (SP_UIMOD=1), window 1920x1080, options Extra Spell Levels + Spell Book Arrows on.
set -u
SRC="$(cd "$(dirname "$0")/../.." && pwd)"
. "$SRC/tools/linux/env.sh"
UI="$1"; OUTD="$2"; MODE="$3"; BUILD="${4:-}"; SEED="${5:-}"
case "$UI" in leui|uipp) ;; *) echo "UI: leui or uipp"; exit 1 ;; esac
export SP_BASE="$IEX_GAMES/$UI" SP_UIMOD=1 SP_WINSIZE="${SP_WINSIZE:-1920 1080}" SP_DISPLAY="${SP_DISPLAY:-:93}"
export SL_EXTRA_INI="${SL_EXTRA_INI:-SetPrivateProfileString('IEX','Spell Book Arrows','1')}"
export SL_COPY="spelllevels-$UI"
bash "$SRC/tools/spelllevels/run_linux.sh" "$OUTD" "$MODE" 1 "${BUILD:-$IEX_BUILD_ROOT/spelllevels}" "$SEED"
