#!/bin/bash
# Builds and runs the cumulative caster level unit test (no game needed). Linux / WSL / any g++ or clang++.
#   bash tools/casterlevel/run_unit.sh
set -eu
SRC="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
"${CXX:-g++}" -std=c++17 -Wall -Wextra -Werror -I"$SRC/src/core" "$SRC/tools/casterlevel/unit_test.cpp" -o "$OUT/unit_test"
"$OUT/unit_test"
