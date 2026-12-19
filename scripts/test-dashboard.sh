#!/usr/bin/env bash
# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com -- hotbit9 on GitHub
#
# Checks the Dashboard: what it reads of an AI tool's last turn (LastTurn.js,
# AiSessionLookup::readTurn), its page (dashboard.html, dashboard.js,
# dashboardview.mm), its place over a window's tabs (Dashboard.qml,
# TerminalTabs.qml, TabSidebar.qml), and how it and a pane's header name a
# git remote (utils.js gitRemote).
#
# Runs the app's real QML in a program of its own (move-tab/harness.sh). Nothing
# here reaches the CRT Plus you run, or its daemon. Each test says at its top
# what it checks.
#
# Links against the built app and plugin: build them first (make -C
# qmltermwidget; cd app && qmake6 && make).
# Usage: ./scripts/test-dashboard.sh [test ...]      all of them by default
#   VERBOSE=1           every check, not only those that failed, and what "cpu"
#                       measured
#   PICTURES=<folder>   keeps the pages "look" has drawn
#   SECONDS_EACH=<n>    how long "cpu" measures each of four things, 10 by default
# What the tests wrote stays in a scratch folder, named at the end, when one fails.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO="$(dirname "$SCRIPT_DIR")"
HERE="$SCRIPT_DIR/dashboard"
WITH_STANDIN="work links talk visit"
SECONDS_EACH="${SECONDS_EACH:-10}"
PICTURES="${PICTURES:-}"
[ -z "$PICTURES" ] || { mkdir -p "$PICTURES"; PICTURES="$(cd "$PICTURES" && pwd)"; }

# Test, the seconds it may take, the platform it runs on: the page is a native
# view, which only cocoa has.
TESTS="turns 30 offscreen
remotes 30 offscreen
views 120 cocoa
work 150 cocoa
links 120 cocoa
talk 120 cocoa
visit 120 cocoa
send 90 cocoa
details 90 cocoa
gone 60 cocoa
look 120 cocoa
cpu $((SECONDS_EACH * 4 + 60)) cocoa
open 90 cocoa"
for name in "$@"; do
    grep -q "^$name " <<< "$TESTS" || { echo "error: no test $name, only" $(cut -d' ' -f1 <<< "$TESTS") >&2; exit 2; }
done

. "$SCRIPT_DIR/move-tab/harness.sh"

harness_build
while read -r name limit platform; do
    [ $# = 0 ] || [[ " $* " == *" $name "* ]] || continue
    # links has a daemon from before MSG_TAB_LINK, which grants no CAP2_TAB_LINK
    # (bit 27); the others one that grants every capability.
    caps2=$((0xFFFFFFFF)); [ "$name" != links ] || caps2=$((0xFFFFFFFF & ~(1 << 27)))
    harness_run "$name" "$limit" "$platform" PICTURES="$PICTURES" SECONDS_EACH="$SECONDS_EACH" STANDIN_CAPS2="$caps2"
done <<< "$TESTS"
harness_end
