#!/bin/bash
# Extra Spell Levels in-game test, native Linux, own Xvfb display (:97), muted. Same runner as tools/spellpages
# (private game copy "spelllevels"), probe tools/spelllevels/probe/sl_body.lua. See docs/SPELL_LEVELS.md.
#   bash tools/spelllevels/run_linux.sh <outdir> <mode save|load|plain> <option 1|0> [libiex build folder] [seed save]
# The quick save is kept as <outdir>/save and its party CREs are dumped by gam_cre.py into <outdir>/cre.txt.
set -u
SRC="$(cd "$(dirname "$0")/../.." && pwd)"
OUTD="$1"; MODE="$2"; OPT="$3"
BUILD="${4:-${IEX_BUILD_ROOT:-/mnt/e/Dev/IEX-data/linux-build}/spelllevels}"
SEED="${5:-}"
export SP_PROBE="$SRC/tools/spelllevels/probe/sl_body.lua" SP_OPTKEY='Extra Spell Levels' SP_COPY="${SL_COPY:-spelllevels}" \
    SP_MODE="$MODE" SP_KEEPSAVE=save SP_EXTRA_INI="${SL_EXTRA_INI:-}"
if [ -n "$SEED" ]; then export SP_SEEDSAVE="$SEED" SP_SAVEKEY="$(basename "$SEED" | sed 's/^[0-9]*-//')"; fi
bash "$SRC/tools/spellpages/run_linux.sh" "$OUTD" "$OPT" "$BUILD"
G=$(ls "$OUTD/save/"* 2>/dev/null | grep -i "/baldur.gam$" | head -1)
[ -n "$G" ] && python3 -I "$SRC/tools/spelllevels/gam_cre.py" "$G" "$OUTD/cre" > "$OUTD/cre.txt"
cat "$OUTD/cre.txt" 2>/dev/null | head -20
