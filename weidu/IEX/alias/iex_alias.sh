#!/bin/sh
# IEX EEex alias on Linux / macOS (IEX.tp2, IEX_INSTALL_EEEX_ALIAS). WeiDU lowercases AT_NOW / AT_EXIT command lines
# there, so the case-sensitive paths (IEX/alias, EEex, the WeiDU binary) live in this script, copied to a lowercase
# name with %WEIDU_EXECUTABLE% filled in.
case "$1" in
    copy) mkdir -p EEex && cp IEX/alias/EEex.tp2 EEex/EEex.tp2 ;;
    install) "%WEIDU_EXECUTABLE%" --no-exit-pause --noautoupdate --language 0 --skip-at-view --force-install 0 \
        EEex/EEex.tp2 --log EEex/alias.debug ;;
esac
