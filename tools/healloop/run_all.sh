#!/bin/bash
# Batch of tools/healloop runs, meant to run detached (systemd-run --user). Appends dated lines to
# $IEX_DATA/healloop/progress.txt: one when each run starts and one with its result.
#   bash tools/healloop/run_all.sh "linux on loop" "linux off loop" ...
HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="${IEX_DATA:-/mnt/e/Dev/IEX-data}/healloop"
mkdir -p "$OUT"
P="$OUT/progress.txt"
echo "$(date '+%F %T') batch start ($#): $*" >> "$P"
for spec in "$@"; do
    echo "$(date '+%F %T') start $spec" >> "$P"
    # shellcheck disable=SC2086
    r=$(bash "$HERE/run.sh" $spec 2>&1 | tail -1)
    echo "$(date '+%F %T') result $r" >> "$P"
done
echo "$(date '+%F %T') batch done" >> "$P"
