#!/usr/bin/env bash
# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com -- hotbit9 on GitHub
#
# Checks that a tab goes to another window, or to one of its own, with all that
# is in it: from the menu, dragged by hand, and for an AI tool (moveTab() in
# main.qml, TabPane.qml).
#
# Runs the app's real QML with the app's own objects and the real plugin, in a
# program of its own (move-tab/harness.mm): its home is a scratch folder, its
# windows are never seen and take no click of yours, and for a daemon it has a
# stand-in (move-tab/standin.py) on a socket of its own, or none. Nothing here
# reaches the CRT Plus you run, or its daemon. Each test says at its top what it
# checks; "names" (move-tab/names.py) reads the sources alone.
#
# Links against the built app and plugin: build them first (make -C
# qmltermwidget; cd app && qmake6 && make).
# Usage: ./scripts/test-move-tab.sh [test ...]      all of them by default
#   VERBOSE=1       every check, not only those that failed
#   HELPER=<path>   the crtplus helper "tool" asks, the tree's own by default;
#                   the test is skipped with one that has no move_tab
#   PROFILES=all    the pictures of all the app's profiles in "looks", or of
#                   those whose numbers are given, not of three
# What the tests wrote stays in a scratch folder, named at the end, when one fails.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO="$(dirname "$SCRIPT_DIR")"
HERE="$SCRIPT_DIR/move-tab"
PLUGIN="$REPO/qmltermwidget/QMLTermWidget"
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
agent 60 offscreen cocoa
tool 120 cocoa
windows 60 offscreen
remote 90 offscreen cocoa
reopen 90 offscreen cocoa
relaunch 120 offscreen cocoa"
for name in "$@"; do
    grep -q "^$name " <<< "$TESTS" || { echo "error: no test $name, only" $(cut -d' ' -f1 <<< "$TESTS") >&2; exit 2; }
done

for built in "$PLUGIN/libqmltermwidget.dylib" "$REPO/app/qrc_resources.o"; do
    [ -f "$built" ] || { echo "error: $built is missing: build the plugin and the app first" >&2; exit 1; }
done

WORK="$(mktemp -d)"
FAILED=0
# Stopped halfway, no stand-in stays behind.
trap 'kill $(jobs -p) 2>/dev/null || true' EXIT

build() {
    echo "==> Building the harness"
    mkdir -p "$WORK/imports"
    cp -R "$PLUGIN" "$WORK/imports/"
    # The plugin's client goes to the daemon of the app that runs; this copy's
    # where the test says, and nowhere when it does not.
    perl -0pe 's/(QString DaemonClient::_socketPath\(\)\n\{\n).*?(\n\})/$1    return qEnvironmentVariable("MOVETAB_SOCKET");$2/s' \
        "$REPO/qmltermwidget/lib/DaemonClient.cpp" > "$WORK/DaemonClient.cpp"
    { make -C "$REPO/qmltermwidget" -o Makefile -f ../scripts/move-tab/harness.mk plugin WORK="$WORK" &&
      make -C "$REPO/app" -o Makefile -f ../scripts/move-tab/harness.mk harness WORK="$WORK"
    } > "$WORK/build.log" 2>&1 || { tail -30 "$WORK/build.log" >&2; echo "error: the harness did not build" >&2; exit 1; }
    otool -L "$WORK/movetab-harness" | grep -q "$WORK/imports/QMLTermWidget/libqmltermwidget.dylib" ||
        { echo "error: the harness does not use its own copy of the plugin" >&2; exit 1; }
    local f
    for f in "$WORK/imports/QMLTermWidget/libqmltermwidget.dylib" "$WORK/movetab-harness"; do
        # As bytes, or as a QString holds it.
        perl -0777 -ne '$n = "sessiond.sock"; exit(index($_, $n) >= 0 || index($_, join("\0", split(//, $n))) >= 0)' "$f" ||
            { echo "error: $f knows the way to the daemon of the app that runs" >&2; exit 1; }
    done
}

run() {     # test, seconds, platform
    local name=$1 limit=$2 platform=$3 launches=1 standin="" wrong="" dir out n i
    dir="$(mktemp -d "$WORK/$name-XXXX")"
    out="$dir/out"
    mkdir -p "$dir/home/Library/Application Support"
    # None of this Mac's home, tools and sessions.
    local -a vars=(-u CRT_SESSION_ID -u CRT_NOTE HOME="$dir/home" CFFIXED_USER_HOME="$dir/home" SHELL=/bin/zsh
        ANDROID_HOME=/nonexistent ANDROID_SDK_ROOT=/nonexistent QT_QPA_PLATFORM="$platform" QML_DISABLE_DISK_CACHE=1
        KB_LAYOUT_DIR="$WORK/imports/QMLTermWidget/kb-layouts" COLORSCHEMES_DIR="$WORK/imports/QMLTermWidget/color-schemes"
        MOVETAB_SOCKET="$dir/sessiond.sock" MOVETAB_DIR="$dir" MOVETAB_HERE="$HERE" MOVETAB_HELPER="$HELPER"
        MOVETAB_TIMEOUT_MS=$((limit * 1000 - 5000)) PROFILES="$PROFILES")
    [ "$platform" != offscreen ] || vars+=(QT_QUICK_BACKEND=software)
    [ "$name" != relaunch ] || { launches=2; vars+=(STANDIN_STAY=1 MOVETAB_RETURN=1); }
    case "$name" in tool|remote|reopen|relaunch)
        env "${vars[@]}" python3 -I "$HERE/standin.py" "$dir" > "$dir/standin.out" 2>&1 &
        standin=$!
        for ((i = 0; i < 50; i++)); do ! grep -qs '^ready' "$dir/log" || break; sleep 0.1; done ;;
    esac
    for ((n = 1; n <= launches; n++)); do
        env "${vars[@]}" MOVETAB_LAUNCH=$n perl -e 'alarm shift; exec @ARGV' "$limit" \
            "$WORK/movetab-harness" "$WORK/imports" "$REPO/app/qml/main.qml" "$HERE/$name.qml" >> "$out" 2>&1 || wrong="exit $?"
    done
    if [ -n "$standin" ]; then
        touch "$dir/stop"
        for ((i = 0; i < 50; i++)); do kill -0 "$standin" 2>/dev/null || break; sleep 0.1; done
        ! kill "$standin" 2>/dev/null || wrong="${wrong:-the stand-in did not end}"
        [ ! -s "$dir/standin.out" ] || { wrong="${wrong:-the stand-in failed}"; tail -15 "$dir/standin.out" >> "$out"; }
    fi
    # Qt says so of a name it finds nowhere, and goes on.
    ! grep -q '^QT: .*Error: ' "$out" || wrong="${wrong:-an error in the QML}"
    [ -n "$wrong" ] || grep -q '^PASSED' "$out" || wrong="not done"
    if [ -z "$wrong" ]; then
        echo "[PASS] $name ($platform): $(grep -c '^ok ' "$out") checks"
    else
        FAILED=$((FAILED + 1))
        echo "[FAIL] $name ($platform): $wrong"
    fi
    if [ -n "${VERBOSE:-}" ]; then sed 's/^/         /' "$out"
    elif [ -n "$wrong" ]; then grep -v '^ok ' "$out" | tail -30 | sed 's/^/         /'
    fi
}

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
    [ -n "$BUILT" ] || { build; BUILT=1; echo "==> Running the tests"; }
    for platform in $platforms; do run "$name" "$limit" "$platform"; done
done <<< "$TESTS"

echo
if [ $FAILED = 0 ]; then
    rm -rf "$WORK"
    echo "ALL PASS"
else
    echo "FAILURES: $FAILED"
    echo "left behind: $WORK"
    exit 1
fi
