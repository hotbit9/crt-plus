#!/bin/bash
# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com -- hotbit9 on GitHub
#
# What the app decides for the panes of AI tools, checked without the app:
# where one goes that names no place (app/qml/PaneSpot.js), and what a tab's
# Orchestrator may close and open, and who marks it.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
RUNNER="${QMLTESTRUNNER:-/opt/homebrew/opt/qt/bin/qmltestrunner}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
for file in PaneSpot PaneTabs TabActions BrowserTools FileTools SimulatorTools SimulatorSharing AiCatalog utils; do
    cp "$HERE/../app/qml/$file.js" "$WORK/"
done
cp "$HERE"/ai-panes/tst_*.qml "$WORK/"
# perl's alarm stands in for timeout(1), which macOS does not ship.
QT_QPA_PLATFORM=offscreen perl -e 'alarm shift; exec @ARGV' 60 "$RUNNER" -input "$WORK"
