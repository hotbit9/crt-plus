#!/usr/bin/env bash
# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com -- hotbit9 on GitHub
#
# Checks dictation and reading aloud: the `speech` service (speechservice.cpp)
# over a stand-in for the Mac's backend (service), over the Mac's own backend
# made silent (apple: applespeech.mm, its voices and dictation languages this
# Mac's, what it says rendered into buffers nobody plays, nothing heard and
# nothing asked), and Settings > Speech (settings: SettingsSpeechTab.qml,
# ApplicationSettings.qml's speech* settings, over two launches). No test
# opens the microphone or plays a sound.
#
# Runs the app's real QML in a program of its own (move-tab/harness.sh). Nothing
# here reaches the CRT Plus you run, or its daemon. Each test says at its top
# what it checks.
#
# Links against the built app and plugin: build them first (make -C
# qmltermwidget; cd app && qmake6 && make).
# Usage: ./scripts/test-speech.sh [test ...]      all of them by default
#   VERBOSE=1       every check, not only those that failed
# What the tests wrote stays in a scratch folder, named at the end, when one fails.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO="$(dirname "$SCRIPT_DIR")"
HERE="$SCRIPT_DIR/speech"
WITH_STANDIN=""

# Test, the seconds it may take, the platform it runs on, the launches: the
# Mac's synthesizer tells its delegate on the main queue, which only cocoa's
# event loop runs.
TESTS="service 60 offscreen 1
apple 90 cocoa 1
settings 60 offscreen 2"
for name in "$@"; do
    grep -q "^$name " <<< "$TESTS" || { echo "error: no test $name, only" $(cut -d' ' -f1 <<< "$TESTS") >&2; exit 2; }
done

. "$SCRIPT_DIR/move-tab/harness.sh"

# Made silent, the Mac's backend renders the System voice into files of its
# own in the temporary folder, each removed as it ends.
TEMP="${TMPDIR:-$(getconf DARWIN_USER_TEMP_DIR)}"
speech_files() { find "$TEMP" -maxdepth 1 -name 'crt-plus-speech-*.aiff' 2>/dev/null | sort; }
FILES_BEFORE="$(speech_files)"

harness_build
while read -r name limit platform launches; do
    [ $# = 0 ] || [[ " $* " == *" $name "* ]] || continue
    backend=standin; [ "$name" != apple ] || backend=silent
    LAUNCHES=$launches harness_run "$name" "$limit" "$platform" MOVETAB_SPEECH="$backend"
done <<< "$TESTS"
left="$(comm -13 <(echo "$FILES_BEFORE") <(speech_files) | grep . || true)"
if [ -n "$left" ]; then
    FAILED=$((FAILED + 1))
    echo "[FAIL] the System voice's files left behind:"
    sed 's/^/         /' <<< "$left"
fi
harness_end
