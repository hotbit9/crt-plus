#!/bin/bash
# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com -- hotbit9 on GitHub
#
# How a simulator pane draws a screen other than the device's primary one as
# its content turns (app/simulatorturn.h), checked without a simulator.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
clang++ -std=c++17 -Wall -Wextra -Werror -o "$OUT/test" "$HERE/simulator-turn/test.cpp"
"$OUT/test"
