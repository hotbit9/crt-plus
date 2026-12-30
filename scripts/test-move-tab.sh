#!/usr/bin/env bash
# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com -- hotbit9 on GitHub
#
# Checks that a tab goes to another window, or to one of its own, with all that
# is in it: from the menu, dragged by hand, and for an AI tool (moveTab() in
# main.qml, TabPane.qml).
#
# Runs the app's real QML in a program of its own (move-tab/harness.sh). Nothing
# here reaches the CRT Plus you run, or its daemon. Each test says at its top
# what it checks; "names" (move-tab/names.py) reads the sources alone.
#
# Links against the built app and plugin: build them first (make -C
# qmltermwidget; cd app && qmake6 && make); "arrows", "clearhistory",
# "clearmodes", "clearrace", "aipanes" and "compact" run the daemon built here (make -C
# core), on a socket and home of its own.
# Usage: ./scripts/test-move-tab.sh [test ...]      all of them by default
#   VERBOSE=1       every check, not only those that failed
#   HELPER=<path>   the crtplus helper "tool", "aipanes" and "compact" ask, the
#                   tree's own by default; "tool" is skipped with one that has
#                   no move_tab
#   PROFILES=all    the pictures of all the app's profiles in "looks", or of
#                   those whose numbers are given, not of three
# What the tests wrote stays in a scratch folder, named at the end, when one fails.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO="$(dirname "$SCRIPT_DIR")"
HERE="$SCRIPT_DIR/move-tab"
WITH_STANDIN="tool remote reopen relaunch closepane-daemon owndrag fronttab profileshift"
WITH_DAEMON="arrows clearhistory clearmodes clearrace aipanes compact"
HELPER="${HELPER:-$REPO/crtplus}"
PROFILES="${PROFILES:-1,3,9}"

# Test, the seconds it may take, the platforms it runs on: cocoa draws and has
# native views; offscreen is the app in front, and the one with menus.
TESTS="names 0 sources
split 60 offscreen cocoa
output 120 offscreen cocoa
panes 60 cocoa
kinds 120 cocoa
state 60 offscreen cocoa
looks $([ "$PROFILES" = all ] && echo 300 || echo 100) cocoa
behind 90 offscreen cocoa
menu 60 offscreen
strip 60 offscreen cocoa
sidebar 60 offscreen cocoa
contextmenu 60 offscreen
closing 60 offscreen
closekey 90 cocoa
closepane 90 cocoa
closepane-daemon 90 cocoa
agent 60 offscreen cocoa
tool 120 cocoa
windows 60 offscreen
remote 90 offscreen cocoa
reopen 90 offscreen cocoa
relaunch 120 offscreen cocoa
fronttab 150 offscreen
profileshift 120 offscreen
owndrag 300 cocoa
arrows 90 cocoa
optionkeys 60 cocoa
clearhistory 120 cocoa
clearmodes 120 cocoa
clearrace 120 cocoa
aipanes 240 cocoa
compact 120 cocoa
onlypane 60 offscreen cocoa"
for name in "$@"; do
    grep -q "^$name " <<< "$TESTS" || { echo "error: no test $name, only" $(cut -d' ' -f1 <<< "$TESTS") >&2; exit 2; }
done

. "$HERE/harness.sh"

BUILT=""
while read -r name limit platforms; do
    [ $# = 0 ] || [[ " $* " == *" $name "* ]] || continue
    if [ "$name" = names ]; then
        python3 -I "$HERE/names.py" "$REPO" || FAILED=$((FAILED + 1))
        continue
    fi
    if [ "$name" = tool ] && ! grep -qs move_tab "$HELPER"; then
        echo "[SKIP] tool: $HELPER is missing or has no move_tab"
        continue
    fi
    [ -n "$BUILT" ] || { harness_build; BUILT=1; }
    for platform in $platforms; do
        harness_run "$name" "$limit" "$platform" MOVETAB_HELPER="$HELPER" PROFILES="$PROFILES"
    done
done <<< "$TESTS"
harness_end
