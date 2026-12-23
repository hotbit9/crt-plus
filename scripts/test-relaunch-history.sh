#!/usr/bin/env bash
# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com -- hotbit9 on GitHub
#
# Checks that a relaunch keeps all of a pane's history when the daemon kept its
# session but its replay begins after what the pane's saved scrollback (.enc)
# holds, as it does once the daemon was started again: the .enc's rows went
# back into the pane alone, and the daemon has only what came after. The rows
# only the .enc has stay before the replay's, and those both have are there once
# (PreprocessedTerminal.qml startSession, Session::keepOlderScrollback,
# Screen::keepOlderHistory).
#
# Runs the app's real QML in a program of its own (move-tab/harness.sh). Nothing
# here reaches the CRT Plus you run, or its daemon.
#
# Links against the built app and plugin: build them first (make -C
# qmltermwidget; cd app && qmake6 && make).
# Usage: ./scripts/test-relaunch-history.sh
#   VERBOSE=1       every check, not only those that failed
# What the test wrote stays in a scratch folder, named at the end, when it fails.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO="$(dirname "$SCRIPT_DIR")"
HERE="$SCRIPT_DIR/relaunch-history"
WITH_STANDIN="history"

. "$SCRIPT_DIR/move-tab/harness.sh"

harness_build
for platform in offscreen cocoa; do
    LAUNCHES=4 harness_run history 90 "$platform"
done
harness_end
