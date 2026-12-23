#!/usr/bin/env bash
# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com -- hotbit9 on GitHub
#
# Checks that a restore keeps the saved scrollback (.enc) of a session the
# daemon lost until its rows are safe elsewhere: a file whose rows are put back
# stays until they are saved under the pane's new session, and one that could
# not be read, or has no saved size to put its rows back at, stays as it is,
# with a warning that names it (PreprocessedTerminal.qml startSession,
# scrollbackSaved). The keychain side of an unreadable file is in
# test-scrollback-key.sh.
#
# Runs the app's real QML in a program of its own (move-tab/harness.sh), whose
# saved scrollback is plain files in its scratch home. Nothing here reaches the
# CRT Plus you run, or its daemon.
#
# Links against the built app and plugin: build them first (make -C
# qmltermwidget; cd app && qmake6 && make).
# Usage: ./scripts/test-kept-history.sh
#   VERBOSE=1       every check, not only those that failed
# What the test wrote stays in a scratch folder, named at the end, when it fails.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO="$(dirname "$SCRIPT_DIR")"
HERE="$SCRIPT_DIR/kept-history"
WITH_STANDIN="kept"

. "$SCRIPT_DIR/move-tab/harness.sh"

# The warnings of the two files kept, once each: those of the run harness_run
# made last.
warned() {
    local out id why id_why
    out="$(ls -t "$WORK"/kept-*/out | head -1)"
    for id_why in "4b1d0000-0000-4000-8000-000000000002:could not be read" "4b1d0000-0000-4000-8000-000000000003:no saved size"; do
        id="${id_why%%:*}" why="${id_why#*:}"
        if [ "$(grep -cF "Saved history not put back, its file kept: $id.enc ($why)" "$out")" != 1 ]; then
            FAILED=$((FAILED + 1))
            echo "[FAIL] kept ($1): no warning, or more than one, of $id.enc ($why)"
        fi
    done
}

harness_build
for platform in offscreen cocoa; do
    harness_run kept 60 "$platform"
    warned "$platform"
done
harness_end
