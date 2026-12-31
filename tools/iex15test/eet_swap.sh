#!/bin/bash
# In an EET 2.7.3 (dev) COPY made by prep.sh eetw (EEex 1.3.1 installed there, so the IEX install was refused): uninstall
# the stack down to EEex, set the EEex folder aside, install IEX (component 0, with its EEex alias), then reinstall the
# same SadoEE / BGBot / EET273FIX / EET_end components. About 30 min (EET_end). Never run it on an original install.
#   bash eet_swap.sh <copy>      then: cp -a --reflink=always <copy> <copy-l> + BaldursGateII, libiex.so, iex-launch.sh
set -u
cd "$1" || exit 1
case "$PWD" in */linux-games/iex15-*) ;; *) echo "not an iex15 test copy"; exit 1 ;; esac
W=${IEX_DATA:-/mnt/e/Dev/IEX-data}/tools/linux/weidu-bin
P=$PWD.swap.progress
step() { echo "$(date -Is) $*" >> "$P"; }
run() { "$W" --game . --no-exit-pause --noautoupdate --language 0 --skip-at-view "$@" < /dev/null >> swap.out 2>&1; echo "rc=$?" >> swap.out; tail -1 swap.out; }
: > "$P"; : > swap.out
cp -n WeiDU.log WeiDU.log.before-swap
for t in EET273FIX/EET273FIX.tp2 SadoEE/SadoEE.tp2 BGBot/BGBot.tp2 EET_end/EET_end.tp2 EEex/EEex.tp2; do
  step "uninstall $t"; run --uninstall "$t" --log "unin-$(basename $t).debug"
done
mv EEex EEex.removed-by-iex15
step "install IEX 0"; run --force-install 0 --use-lang en_us --log setup-iex-test.debug IEX/IEX.tp2
step "install SadoEE"; run --force-install-list 1 2 5 6 10 11 12 13 14 15 16 17 53 20 21 22 23 24 25 27 28 29 30 31 32 40 --log re-sadoee.debug SadoEE/SadoEE.tp2
step "install BGBot"; run --force-install 0 --log re-bgbot.debug BGBot/BGBot.tp2
step "install EET273FIX"; run --force-install 0 --log re-fix.debug EET273FIX/EET273FIX.tp2
step "install EET_end"; run --force-install 0 --log re-end.debug EET_end/EET_end.tp2
step "DONE"
