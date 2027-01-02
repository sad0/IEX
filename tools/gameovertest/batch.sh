#!/bin/bash
# Runs several cases in parallel, one game copy per slot (GOV_JOBS, default 4; first slot GOV_SLOT0 + 1). A start that
# never reached the save ("boot stuck") is tried again, 3 times at most.
#   bash tools/gameovertest/batch.sh linux|wine "<case> <mode>" ["<case> <mode>" ...]
HERE="$(cd "$(dirname "$0")" && pwd)"; PLAT="$1"; shift
printf '%s\n' "$@" | xargs -P "${GOV_JOBS:-4}" --process-slot-var=SLOT -L1 \
    sh -c 'for k in 1 2 3; do r=$(bash "$0/run.sh" "$1" "$2" "$3" "$((SLOT + ${GOV_SLOT0:-0} + 1))" 2>/dev/null); echo "$r"
           case "$r" in *"boot stuck"*) ;; *) break ;; esac; done' "$HERE" "$PLAT"
