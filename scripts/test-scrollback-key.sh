#!/usr/bin/env bash
# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com -- hotbit9 on GitHub
#
# Checks that the key of the saved scrollback (the .enc files) is made only
# when the Keychain has none: one there that could not be read is never
# written over, saves are skipped rather than replacing the files, and loads
# fail, for the rest of the run (app/scrollbackcrypto.cpp, getOrCreateKey).
#
# Builds app/scrollbackcrypto.cpp with a stand-in for the Keychain
# (scrollback-key/keychain-standin.cpp) into a program of its own, linked
# without the Security framework: checked before anything runs, so the real
# Keychain, and the key in it, cannot be reached. Its scrollback folder is in a
# scratch HOME, never ~/Library/Application Support/CRT Plus.
#
# Usage: ./scripts/test-scrollback-key.sh
#   SRC=path   another scrollbackcrypto.cpp to check (e.g. an older one)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO="$(dirname "$SCRIPT_DIR")"
HERE="$SCRIPT_DIR/scrollback-key"
SRC="${SRC:-$REPO/app/scrollbackcrypto.cpp}"
QT_LIBS="$(qmake6 -query QT_INSTALL_LIBS)"

dir="$(mktemp -d "${TMPDIR:-/tmp}/scrollback-key.XXXXXX")"
trap 'rm -rf "$dir"' EXIT
bin="$dir/scrollback-key"

# As the app builds it (app/Makefile), with no module linking a framework in
# by itself.
clang++ -std=gnu++17 -mmacosx-version-min=14.0 -Wall -Wno-implicit-function-declaration -fno-autolink \
    -F"$QT_LIBS" -I"$QT_LIBS/QtCore.framework/Headers" -I"$REPO/app" \
    "$SRC" "$HERE/keychain-standin.cpp" -o "$bin" \
    -F"$QT_LIBS" -framework QtCore -framework CoreFoundation -Wl,-rpath,"$QT_LIBS"

# Nothing of the Keychain's own: no Security framework, and every one of its
# calls and names the stand-in's.
if otool -L "$bin" | grep -q 'Security.framework'; then
    echo "FAIL: the test program links the Security framework"; exit 1
fi
if nm -u "$bin" | grep -E '^_(SecItem|kSec)'; then
    echo "FAIL: the test program would take the above from the Keychain"; exit 1
fi

failed=0
for name in found refused locked canceled empty notfound race wrongkey; do
    home="$dir/$name"
    mkdir -p "$home"
    echo "-- $name"
    if ! HOME="$home" CFFIXED_USER_HOME="$home" SCROLLBACK_KEY_DIR="$dir" "$bin" "$name" 2> "$dir/$name.err"; then
        failed=$((failed + 1))
        sed 's/^/      /' "$dir/$name.err"
    fi
done

if [ "$failed" -gt 0 ]; then
    echo "FAILED: $failed case(s)"
    exit 1
fi
echo "PASSED"
