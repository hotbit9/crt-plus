# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com -- hotbit9 on GitHub
#
# What scripts/test-move-tab.sh and scripts/test-dashboard.sh have in common:
# the app's real QML with the app's own objects and the real plugin, in a
# program of its own (harness.mm): its home is a scratch folder, its windows are
# never seen and take no click of yours, and for a daemon it has a stand-in
# (standin.py) on a socket of its own, the daemon itself as built here on a
# socket and home of its own, or none. Nothing here reaches the CRT Plus you
# run, or its daemon.
#
# Sourced, with bash and set -euo pipefail, after setting
#   REPO          the repository, its app and plugin built
#   HERE          the folder of the tests, each a <name>.qml
#   WITH_STANDIN  the names of the tests that have the stand-in
#   WITH_DAEMON   the names of the tests that have the daemon (crt-sessiond,
#                 built), for all their launches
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
    # A shell the daemon starts has the environment the app sends, where a
    # login shell takes the HOME of the Mac's user when it has none: it is
    # sent the test's own.
    perl -0pe 's/(QString DaemonClient::_socketPath\(\)\n\{\n).*?(\n\})/$1    return qEnvironmentVariable("MOVETAB_SOCKET");$2/s;
               s/for \(const QString &e : env\) \{/for (const QString &e : env + QStringList{QStringLiteral("HOME=") + qEnvironmentVariable("HOME")}) {/g' \
        "$REPO/qmltermwidget/lib/DaemonClient.cpp" > "$WORK/DaemonClient.cpp"
    { make -C "$REPO/qmltermwidget" -o Makefile -f ../scripts/move-tab/harness.mk plugin WORK="$WORK" &&
      make -C "$REPO/app" -o Makefile -f ../scripts/move-tab/harness.mk harness WORK="$WORK"
    } > "$WORK/build.log" 2>&1 || { tail -30 "$WORK/build.log" >&2; echo "error: the harness did not build" >&2; exit 1; }
    [ "$(grep -c 'QStringLiteral("HOME=")' "$WORK/DaemonClient.cpp")" = 2 ] ||
        { echo "error: the harness's client does not send its HOME" >&2; exit 1; }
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
# test's environment. The test "relaunch" is launched twice, and any test run
# with LAUNCHES=<n> n times, each launch for <seconds>; the stand-in keeps the
# sessions in between. With ENDS_CLEAN=<pattern> it ends as the app does
# (MOVETAB_RETURN), and fails on any error the QML says as it ends in a file
# the pattern names.
harness_run() {
    local name=$1 limit=$2 platform=$3 launches=${LAUNCHES:-1} standin="" daemon="" wrong="" dir out n i
    shift 3
    dir="$(mktemp -d "$WORK/$name-XXXX")"
    out="$dir/out"
    mkdir -p "$dir/home/Library/Application Support"
    # None of this Mac's home, tools and sessions.
    local -a vars=(-u CRT_SESSION_ID -u CRT_NOTE HOME="$dir/home" CFFIXED_USER_HOME="$dir/home" SHELL=/bin/zsh
        ANDROID_HOME=/nonexistent ANDROID_SDK_ROOT=/nonexistent ANDROID_AVD_HOME=/nonexistent
        ANDROID_USER_HOME=/nonexistent QT_QPA_PLATFORM="$platform" QML_DISABLE_DISK_CACHE=1
        KB_LAYOUT_DIR="$WORK/imports/QMLTermWidget/kb-layouts" COLORSCHEMES_DIR="$WORK/imports/QMLTermWidget/color-schemes"
        MOVETAB_SOCKET="$dir/sessiond.sock" MOVETAB_DIR="$dir" MOVETAB_HERE="$HERE"
        MOVETAB_TIMEOUT_MS=$((limit * 1000 - 5000)) "$@")
    [ "$platform" != offscreen ] || vars+=(QT_QUICK_BACKEND=software)
    case $name in relaunch|fronttab|profileshift|clearhistory|clearmodes|clearrace|aipanes) launches=2 ;; esac
    [ "$launches" = 1 ] || vars+=(STANDIN_STAY=1 MOVETAB_RETURN=1)
    [ -z "${ENDS_CLEAN:-}" ] || vars+=(MOVETAB_RETURN=1)
    case " $WITH_STANDIN " in *" $name "*)
        env "${vars[@]}" python3 -I "$HARNESS/standin.py" "$dir" > "$dir/standin.out" 2>&1 &
        standin=$!
        for ((i = 0; i < 50; i++)); do ! grep -qs '^ready' "$dir/log" || break; sleep 0.1; done ;;
    esac
    case " ${WITH_DAEMON:-} " in *" $name "*)
        [ -x "$REPO/crt-sessiond" ] || { echo "error: $REPO/crt-sessiond is missing: build the daemon first" >&2; exit 1; }
        env "${vars[@]}" CRT_SESSIOND_SOCKET_DIR="$dir" "$REPO/crt-sessiond" --foreground > "$dir/daemon.out" 2>&1 &
        daemon=$!
        for ((i = 0; i < 50; i++)); do [ ! -S "$dir/sessiond.sock" ] || break; sleep 0.1; done
        [ -S "$dir/sessiond.sock" ] || wrong="the daemon did not start" ;;
    esac
    [ -z "$wrong" ] || launches=0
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
    if [ -n "$daemon" ]; then
        kill "$daemon" 2>/dev/null || wrong="${wrong:-the daemon had ended}"
        for ((i = 0; i < 50; i++)); do kill -0 "$daemon" 2>/dev/null || break; sleep 0.1; done
        ! kill -9 "$daemon" 2>/dev/null || wrong="${wrong:-the daemon did not end}"
    fi
    # Qt says so of a name it finds nowhere, and goes on.
    ! grep -q '^QT: .*Error: ' "$out" || wrong="${wrong:-an error in the QML}"
    [ -z "${ENDS_CLEAN:-}" ] || ! grep -Eq "^ENDING: .*($ENDS_CLEAN)\.qml:[0-9]+: .*Error: " "$out" \
        || wrong="${wrong:-an error in the QML as it ended}"
    # A launch before the last says so of its own checks, and the last PASSED of its.
    ! grep -q '^FAILED' "$out" || wrong="${wrong:-a check failed}"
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
