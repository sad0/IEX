#!/bin/bash
# Makes the IEX #15 test copies (private copies, the sources are never written):
#   eeex  : testgame/difftest-release031-eeex (EEex 1.3.1, Windows build, run under Wine) -> linux-games/iex15-eeex
#   linux : testgame/bg2ee-linux-2.7.3 + IEX component 0 from this worktree's build-linux -> linux-games/iex15-iex-l
#   wine  : testgame/bg2ee-2.7.3 + IEX component 0 from build-win -> linux-games/iex15-iex-w
#   eetl / eetw: EET 2.7.3 (dev) + IEX component 0, Linux native / Windows build under Wine. EEex 1.3.1 is installed
#   there, so the IEX install is refused: run eet_swap.sh on the eetw copy, then copy it to eetl (see eet_swap.sh).
# Each copy gets I15LVL.SPL (gen_spl.py) in override.
#   bash prep.sh eeex|linux|wine|eetl|eetw
set -eu
MODE=$1
HERE="$(cd "$(dirname "$0")" && pwd)"; SRC="$(cd "$HERE/../.." && pwd)"
D=${IEX_DATA:-/mnt/e/Dev/IEX-data}
WEIDU=$D/tools/linux/weidu-bin
case "$MODE" in
    eeex) BASE=$D/testgame/difftest-release031-eeex ;;
    linux) BASE=$D/testgame/bg2ee-linux-2.7.3 ;;
    wine) BASE=$D/testgame/bg2ee-2.7.3 ;;
    # EET 2.7.3 (dev): EET + EEex 1.3.1 + SadoEE + BGBot, John's test install (copied, never written)
    eetl|eetw) BASE="/mnt/e/Enhanced Edition/Environnement de test/EET 2.7.3 (dev)" ;;
    *) echo "mode?"; exit 1 ;;
esac
COPY=$D/linux-games/iex15-$MODE
python3 -I "$SRC/tools/difftest/make_copy.py" "$BASE" "$COPY" > /dev/null
python3 -I "$HERE/gen_spl.py" "$COPY/override"
cd "$COPY"
[ -f steam_appid.txt ] && mv -f steam_appid.txt steam_appid.txt.disabled || true
# Linux native run of the EET copy: the Linux 2.7.3 binary next to the Windows install's data
[ "$MODE" = eetl ] && cp "$D/testgame/bg2ee-linux-2.7.3/BaldursGateII" . && chmod +x BaldursGateII
if [ "$MODE" != eeex ]; then
    M=$COPY/IEX
    rm -rf "$M"; mkdir -p "$M/engine" "$M/bin/win64" "$M/bin/linux64" "$M/ui"
    cp "$SRC/weidu/IEX/IEX.tp2" "$SRC/VERSION" "$M/"
    cp -r "$SRC/weidu/IEX/lib" "$SRC/weidu/IEX/alias" "$SRC/weidu/IEX/multiclass" "$SRC/weidu/IEX/lang" "$M/"
    cp "$SRC"/lua/*.lua "$M/"; cp "$SRC"/ui/*.menu "$M/ui/"; cp "$SRC"/engine/*.iexd "$M/engine/"
    cp "$SRC/build-win/IEX.dll" "$SRC/build-win/IEXLauncher.exe" "$M/bin/win64/"
    cp "$SRC/build-linux/libiex.so" "$M/bin/linux64/"; cp "$SRC/tools/linux/iex-launch.sh" "$M/bin/linux64/"
    "$WEIDU" --game . --force-install 0 --no-exit-pause --language 0 --use-lang en_us --log setup-iex-test.debug IEX/IEX.tp2 < /dev/null > weidu_iex.out 2>&1
    tail -2 weidu_iex.out
fi
ls -la override/I15LVL.SPL | cut -c1-100
