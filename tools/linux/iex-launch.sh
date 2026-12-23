#!/bin/sh
# Starts the native Linux game with IEX preloaded (libiex.so).
#
#   ./iex-launch.sh [game arguments]       from the game folder (the installer puts it there), or from
#                                          IEX/bin/linux64/ in the mod folder: the game folder is found either way.
#   Steam launch option:  "/path/to/game/iex-launch.sh" %command%
#
# Paths with spaces work ("Baldur's Gate II Enhanced Edition"): the dynamic loader splits LD_PRELOAD on spaces and
# colons, so libiex.so is then preloaded through a link in a folder without them (IEX-releases #6).

script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P) || exit 1

is_game_dir() {
    [ -f "$1/BaldursGateII" ] || [ -f "$1/BaldursGate" ] || [ -f "$1/SiegeOfDragonspear" ]
}

game_binary() {
    for b in BaldursGateII BaldursGate SiegeOfDragonspear; do
        [ -f "$1/$b" ] && { printf '%s\n' "$1/$b"; return 0; }
    done
    return 1
}

# The game folder: this script's folder or one of its parents (IEX/bin/linux64 -> game folder).
game_dir=""
d="$script_dir"
while [ -n "$d" ]; do
    if is_game_dir "$d"; then game_dir="$d"; break; fi
    [ "$d" = "/" ] && break
    d=$(dirname -- "$d")
done

# libiex.so: next to this script, else in the game folder, else in the game folder's IEX/bin/linux64.
lib=""
for f in "$script_dir/libiex.so" ${game_dir:+"$game_dir/libiex.so"} ${game_dir:+"$game_dir/IEX/bin/linux64/libiex.so"}; do
    [ -f "$f" ] && { lib="$f"; break; }
done
if [ -z "$lib" ]; then
    echo "iex-launch.sh: libiex.so not found (next to this script or in the game folder). Install IEX core (component 0)." >&2
    exit 1
fi

# A path LD_PRELOAD can hold: no spaces, colons or tabs.
case "$lib" in
    *[[:space:]:]*)
        key=$(printf '%s' "$lib" | cksum | cut -d' ' -f1)
        link_dir=""
        for base in "${XDG_CACHE_HOME:-$HOME/.cache}/IEX" "/tmp/IEX-$(id -u)"; do
            case "$base" in *[[:space:]:]*) continue ;; esac
            if mkdir -p "$base/$key" 2>/dev/null && ln -sfn "$lib" "$base/$key/libiex.so" 2>/dev/null; then
                link_dir="$base/$key"
                break
            fi
        done
        if [ -z "$link_dir" ]; then
            echo "iex-launch.sh: the path of libiex.so has spaces and no folder without them could hold a link to it: $lib" >&2
            exit 1
        fi
        lib="$link_dir/libiex.so"
        ;;
esac
export LD_PRELOAD="$lib${LD_PRELOAD:+:$LD_PRELOAD}"

# Steam (%command%): the first argument is the command to run (the game, or Steam's runtime wrapper).
if [ $# -gt 0 ] && case "$1" in /*|./*|../*) [ -x "$1" ] ;; *) false ;; esac; then
    exec "$@"
fi

if [ -z "$game_dir" ]; then
    echo "iex-launch.sh: game not found (BaldursGateII next to this script or in a folder above it)." >&2
    exit 1
fi
cd "$game_dir" || exit 1
exec "$(game_binary "$game_dir")" "$@"
