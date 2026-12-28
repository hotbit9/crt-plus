#!/usr/bin/env bash
# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com -- hotbit9 on GitHub
#
# Checks the app's help (Help > CRT Plus Help, app/qml/help.html): that it opens
# in a web pane of the tab in front, one for the tab, and that no web page can
# go to it, nor to the bookmarks manager, the app's other page of its own.
#
# Runs the app's real QML in a program of its own (move-tab/harness.sh). Nothing
# here reaches the CRT Plus you run, or its daemon; "opens" and "gate" have a web
# server of their own on this Mac. Each test says at its top what it checks.
#
# Links against the built app and plugin: build them first (make -C
# qmltermwidget; cd app && qmake6 && make).
# Usage: ./scripts/test-help.sh [test ...]          all of them by default
#   VERBOSE=1       every check, not only those that failed
# What the tests wrote stays in a scratch folder, named at the end, when one fails.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO="$(dirname "$SCRIPT_DIR")"
HERE="$SCRIPT_DIR/help"
WITH_STANDIN="relaunch"

# Test, the seconds it may take. All with cocoa, which has web views.
TESTS="opens 90
places 120
gate 180
relaunch 90"
for name in "$@"; do
    grep -q "^$name " <<< "$TESTS" || { echo "error: no test $name, only" $(cut -d' ' -f1 <<< "$TESTS") >&2; exit 2; }
done

. "$SCRIPT_DIR/move-tab/harness.sh"

harness_build
# Ends with the script (harness.sh's trap).
python3 -I "$HERE/server.py" > "$WORK/port" 2> "$WORK/server.log" &
for ((i = 0; i < 50; i++)); do [ ! -s "$WORK/port" ] || break; sleep 0.1; done
[ -s "$WORK/port" ] || { echo "error: the web server did not start" >&2; cat "$WORK/server.log" >&2; exit 1; }
while read -r name limit; do
    [ $# = 0 ] || [[ " $* " == *" $name "* ]] || continue
    harness_run "$name" "$limit" cocoa SERVER="http://127.0.0.1:$(head -1 "$WORK/port")"
done <<< "$TESTS"
harness_end
