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
# aloud over a stand-in for the Mac's speech (speechservice.h); and "paneasks",
# an AI tool's ask for a pane or a device, in the app's dialog and as remote
# clients are shown it (HandoverDialog.qml).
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
WITH_STANDIN="work links talk visit headtips headnotes orchestrator rules paneasks newpill handback"
SECONDS_EACH="${SECONDS_EACH:-10}"
PICTURES="${PICTURES:-}"
[ -z "$PICTURES" ] || { mkdir -p "$PICTURES"; PICTURES="$(cd "$PICTURES" && pwd)"; }

# Test, the seconds it may take, the platform it runs on: the page is a native
# view, which only cocoa has.
TESTS="turns 30 offscreen
pace 30 offscreen
remotes 30 offscreen
views 120 cocoa
work 150 cocoa
links 120 cocoa
talk 120 cocoa
visit 120 cocoa
send 90 cocoa
command 90 cocoa
panellinks 60 cocoa
panelcopy 60 cocoa
paneltext 60 cocoa
gitlinks 60 cocoa
hover 60 cocoa
details 90 cocoa
gone 60 cocoa
look 120 cocoa
placed 150 cocoa
orchestrator 150 cocoa
rules 100 cocoa
panel 120 cocoa
panelpanes 240 cocoa
editmenu 90 cocoa
doubleclick 90 cocoa
cpu $((SECONDS_EACH * 4 + 60)) cocoa
open 90 cocoa
replies 90 cocoa
queued 90 cocoa
midturn 120 cocoa
slash 120 cocoa
caption 90 cocoa
voice 120 cocoa
handsfree 300 cocoa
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
menu 150 cocoa
zoom 150 cocoa
context 120 cocoa
headtips 150 cocoa
headnotes 90 cocoa
front 120 cocoa
clear 120 cocoa
draft 120 cocoa
codexserver 90 cocoa
motion 200 cocoa
copied 120 cocoa
code 150 cocoa
compact 150 cocoa
compactqueue 240 cocoa
editqueue 120 cocoa
history 150 cocoa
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
tabletools 120 cocoa
escape 150 cocoa
takeback 300 cocoa
question 150 cocoa
remotechat 200 cocoa
printing 150 cocoa
notes 150 cocoa
toolnotes 120 cocoa
chatstart 120 cocoa
ownlook 90 cocoa
notesession 90 cocoa
uses 90 cocoa
plans 90 cocoa
profilebar 120 cocoa
printsounds 200 cocoa
panemenu 150 cocoa
chateffects 300 cocoa
chatcurve 300 cocoa
chatcpu 300 cocoa
paneasks 150 cocoa
newpill 120 cocoa
newpane 90 cocoa
around 90 cocoa
corners 90 cocoa
handback 120 cocoa"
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
    keys=0; [[ " replies queued midturn slash caption voice handsfree times chat select youselect table typing elapsed zoom context copied code compact compactqueue history spans styles background chatlinks printing notes toolnotes printsounds chateffects chatcurve corners " != *" $name "* ]] || keys=1
    # These open menus, which the harness keeps from the screen.
    menus=0; [[ " menu panelcopy handsfree replies queued zoom context copied diagrams tabletools chatlinks profilemenus panemenu orchestrator rules chateffects chatcurve panel " != *" $name "* ]] || menus=1
    # chat opens the Settings tab Speech, which reads speech up to its end.
    ends=""; [ "$name" != chat ] || ends="SettingsSpeechTab"
    # The second launch has the layout the first one left.
    launches=1; [ "$name" != orchestrator ] || launches=2
    LAUNCHES="$launches" ENDS_CLEAN="$ends" harness_run "$name" "$limit" "$platform" PICTURES="$PICTURES" SECONDS_EACH="$SECONDS_EACH" STANDIN_CAPS2="$caps2" MOVETAB_MAC_KEYS="$keys" \
        MOVETAB_MENUS="$menus"
done <<< "$TESTS"
harness_end
