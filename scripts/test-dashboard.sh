#!/usr/bin/env bash
# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com -- hotbit9 on GitHub
#
# Checks the Dashboard: what it reads of an AI tool's last turn (LastTurn.js,
# AiSessionLookup::readTurn), its page (dashboard.html, dashboard.js,
# dashboardview.mm), its place over a window's tabs (Dashboard.qml,
# TerminalTabs.qml, TabSidebar.qml), and how it and a pane's header name a
# git remote (utils.js gitRemote); and a pane's Chat View, which
# follows an AI tool's turns as the Dashboard does (RepliesView.qml,
# TurnFollower.qml, AiSessionLookup::readTurns), with dictation and reading
# aloud over a stand-in for the Mac's speech (speechservice.h).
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
#   PICTURES=<folder>   keeps the pictures the tests draw, each named for
#                       its test: the Dashboard's pages, Chat Views, windows
#                       and their bars, the pane header's tooltips, the tab
#                       sidebar and the Settings tab Chat
#   SECONDS_EACH=<n>    how long "cpu" measures each of four things, 10 by default
# What the tests wrote stays in a scratch folder, named at the end, when one fails.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO="$(dirname "$SCRIPT_DIR")"
HERE="$SCRIPT_DIR/dashboard"
WITH_STANDIN="work links talk visit headtips"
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
open 90 cocoa
replies 90 cocoa
queued 90 cocoa
midturn 120 cocoa
slash 120 cocoa
caption 90 cocoa
voice 120 cocoa
widths 90 cocoa
times 150 cocoa
chat 120 cocoa
select 120 cocoa
youselect 120 cocoa
table 150 cocoa
typing 120 cocoa
elapsed 120 cocoa
tips 150 cocoa
box 90 cocoa
fields 300 cocoa
bar 90 cocoa
fullbar 60 offscreen
fullpress 120 cocoa
menu 90 cocoa
zoom 150 cocoa
context 120 cocoa
headtips 150 cocoa
front 120 cocoa
clear 120 cocoa
draft 120 cocoa
codexserver 90 cocoa
motion 200 cocoa
copied 120 cocoa
code 150 cocoa
compact 150 cocoa
compactqueue 150 cocoa
spans 150 cocoa
styles 300 cocoa
chatlinks 300 cocoa
chatpanes 240 cocoa
profilemenus 200 cocoa
optionclick 200 cocoa
dashcolors 200 cocoa
tones 150 cocoa
background 150 cocoa
diagrams 240 cocoa
escape 150 cocoa
takeback 300 cocoa
question 150 cocoa"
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
    # These press their keys as the Mac hands them over, Control and Command
    # mapped as the app maps them (harness.mm).
    keys=0; [[ " replies queued midturn slash caption voice times chat select youselect table typing elapsed zoom context copied code compact compactqueue spans styles background chatlinks " != *" $name "* ]] || keys=1
    # These open menus, which the harness keeps from the screen.
    menus=0; [[ " menu replies queued zoom context copied diagrams chatlinks profilemenus " != *" $name "* ]] || menus=1
    # chat opens the Settings tab Speech, which reads speech up to its end.
    ends=""; [ "$name" != chat ] || ends="SettingsSpeechTab"
    ENDS_CLEAN="$ends" harness_run "$name" "$limit" "$platform" PICTURES="$PICTURES" SECONDS_EACH="$SECONDS_EACH" STANDIN_CAPS2="$caps2" MOVETAB_MAC_KEYS="$keys" \
        MOVETAB_MENUS="$menus"
done <<< "$TESTS"
harness_end
