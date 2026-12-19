# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com -- hotbit9 on GitHub
#
# What scripts/test-move-tab.sh and scripts/test-dashboard.sh have in common:
# the app's real QML with the app's own objects and the real plugin, in a
# program of its own (harness.mm): its home is a scratch folder, its windows are
# never seen and take no click of yours, and for a daemon it has a stand-in
# (standin.py) on a socket of its own, or none. Nothing here reaches the CRT
# Plus you run, or its daemon.
#
# Sourced, with bash and set -euo pipefail, after setting
#   REPO          the repository, its app and plugin built
#   HERE          the folder of the tests, each a <name>.qml
#   WITH_STANDIN  the names of the tests that have the stand-in
# harness_build builds it in WORK, a scratch folder; harness_run runs a test;
# harness_end takes the folder away, or names it when a test failed, and ends.
#   VERBOSE=1     every check, not only those that failed

HARNESS="$REPO/scripts/move-tab"
PLUGIN="$REPO/qmltermwidget/QMLTermWidget"
for built in "$PLUGIN/libqmltermwidget.dylib" "$REPO/app/qrc_resources.o"; do
    [ -f "$built" ] || { echo "error: $built is missing: build the plugin and the app first" >&2; exit 1; }
done

WORK="$(mktemp -d)"
FAILED=0
# Stopped halfway, no stand-in stays behind.
trap 'kill $(jobs -p) 2>/dev/null || true' EXIT

harness_build() {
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
    echo "==> Running the tests"
}

# harness_run <test> <seconds> <platform> [NAME=value ...]: the values go to the
# test's environment. The test "relaunch" is launched twice.
harness_run() {
    local name=$1 limit=$2 platform=$3 launches=1 standin="" wrong="" dir out n i
    shift 3
    dir="$(mktemp -d "$WORK/$name-XXXX")"
    out="$dir/out"
    mkdir -p "$dir/home/Library/Application Support"
    # None of this Mac's home, tools and sessions.
    local -a vars=(-u CRT_SESSION_ID -u CRT_NOTE HOME="$dir/home" CFFIXED_USER_HOME="$dir/home" SHELL=/bin/zsh
        ANDROID_HOME=/nonexistent ANDROID_SDK_ROOT=/nonexistent QT_QPA_PLATFORM="$platform" QML_DISABLE_DISK_CACHE=1
        KB_LAYOUT_DIR="$WORK/imports/QMLTermWidget/kb-layouts" COLORSCHEMES_DIR="$WORK/imports/QMLTermWidget/color-schemes"
        MOVETAB_SOCKET="$dir/sessiond.sock" MOVETAB_DIR="$dir" MOVETAB_HERE="$HERE"
        MOVETAB_TIMEOUT_MS=$((limit * 1000 - 5000)) "$@")
    [ "$platform" != offscreen ] || vars+=(QT_QUICK_BACKEND=software)
    [ "$name" != relaunch ] || { launches=2; vars+=(STANDIN_STAY=1 MOVETAB_RETURN=1); }
    case " $WITH_STANDIN " in *" $name "*)
        env "${vars[@]}" python3 -I "$HARNESS/standin.py" "$dir" > "$dir/standin.out" 2>&1 &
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

harness_end() {
    echo
    if [ $FAILED = 0 ]; then
        # A test's shells save their history as they end, after the harness
        # has: give them a few seconds before the folder can go.
        local i
        for ((i = 0; i < 50; i++)); do rm -rf "$WORK" 2>/dev/null && break; sleep 0.1; done
        rm -rf "$WORK"
        echo "ALL PASS"
    else
        echo "FAILURES: $FAILED"
        echo "left behind: $WORK"
        exit 1
    fi
}
