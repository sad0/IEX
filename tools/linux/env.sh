# Shared settings for the Linux test scripts (tools/*/run_linux.sh). Source it, don't run it:
#   . "$SRC/tools/linux/env.sh"
# Native Linux (CachyOS, KDE Wayland + XWayland); the scripts were first written for WSL2.
# Every value can be overridden from the environment.

# Game-derived data and test copies (not in the repo).
IEX_DATA="${IEX_DATA:-/mnt/e/Dev/IEX-data}"
# Private game copies. Same file system as IEX_DATA so make_copy.py can hardlink the big read-only files.
IEX_GAMES="${IEX_GAMES:-$IEX_DATA/linux-games}"
# Seed Documents folder: save/<test saves> and an optional Baldur.lua. Replaces the WSL user's
# ~/.local/share/Baldur's Gate II - Enhanced Edition, which held the test saves.
IEX_DOCSRC="${IEX_DOCSRC:-$IEX_DATA/linux-docs}"
# Build folders (one per branch / test, as before: $IEX_BUILD_ROOT/<name>).
IEX_BUILD_ROOT="${IEX_BUILD_ROOT:-$IEX_DATA/linux-build}"
# WeiDU for Linux (needed by the tests that install mods or extract resources).
IEX_WEIDU="${IEX_WEIDU:-$(command -v weidu 2>/dev/null || echo "$IEX_DATA/tools/linux/weidu")}"
# Test window position: the maintainer's "screen 3" (HDMI-A-1, X11 coordinates of the window origin). Never full screen.
IEX_WIN_X="${IEX_WIN_X:-248}"
IEX_WIN_Y="${IEX_WIN_Y:-1951}"

export IEX_DATA IEX_GAMES IEX_DOCSRC IEX_BUILD_ROOT IEX_WEIDU
# The game is an X11 SDL program: run it through XWayland so xdotool can find and move its window.
export DISPLAY="${DISPLAY:-:0}"
unset WAYLAND_DISPLAY
# Silence: SDL_AUDIODRIVER=dummy does not mute the EE (it plays through OpenAL). OpenAL Soft's null backend does.
export SDL_AUDIODRIVER=dummy ALSOFT_DRIVERS=null
# Second guard (Wine's own audio, any backend that still opens PulseAudio): every stream goes to a null sink.
# The sink is created once per login; PULSE_SINK routes this shell's games there. Wine runners also disable
# winepulse / winealsa (WINEDLLOVERRIDES).
if command -v pactl >/dev/null 2>&1; then
    pactl list short sinks 2>/dev/null | grep -q $'\tiex_mute\t' ||
        pactl load-module module-null-sink sink_name=iex_mute sink_properties=device.description=IEX-test-mute >/dev/null 2>&1
    export PULSE_SINK=iex_mute
fi
case "${WINEDLLOVERRIDES:-}" in *winepulse*) ;; *) export WINEDLLOVERRIDES="winepulse.drv,winealsa.drv,wineoss.drv=d${WINEDLLOVERRIDES:+;$WINEDLLOVERRIDES}" ;; esac
mkdir -p "$IEX_GAMES" "$IEX_BUILD_ROOT"

# iex_window <window id>: puts a test window on the test screen (replaces the WSL-era "move off screen").
iex_window() { [ -n "${1:-}" ] && xdotool windowmove "$1" "$IEX_WIN_X" "$IEX_WIN_Y" 2>/dev/null; return 0; }

# iex_guard_docs <Documents folder>: appends to its Baldur.lua the settings every test launch needs:
# windowed at the test screen position, all volumes 0. Later lines win in Baldur.lua.
iex_guard_docs() {
    local lua="$1/Baldur.lua" v
    mkdir -p "$1"
    {
        echo "SetPrivateProfileString('Window','Full Screen','0')"
        echo "SetPrivateProfileString('Window','Maximized','0')"
        echo "SetPrivateProfileString('Window','x','$IEX_WIN_X')"
        echo "SetPrivateProfileString('Window','y','$IEX_WIN_Y')"
        for v in Music Voices Ambients SFX Movie; do
            echo "SetPrivateProfileString('Program Options','Volume $v','0')"
        done
    } >> "$lua"
}

# iex_exec_bit <game folder>: files copied from NTFS lost their exec bit.
iex_exec_bit() { [ -f "$1/BaldursGateII" ] && chmod +x "$1/BaldursGateII"; [ -f "$1/iex-launch.sh" ] && chmod +x "$1/iex-launch.sh"; return 0; }

# iex_docs_of <game folder>: the Documents folder the game uses (~/.local/share/<engine_name of its engine.lua>).
iex_docs_of() {
    local n d="Baldur's Gate II - Enhanced Edition"
    n=$(sed -n 's/^engine_name *= *"\(.*\)".*/\1/p' "$1/engine.lua" 2>/dev/null | head -1)
    echo "$HOME/.local/share/${n:-$d}"
}
