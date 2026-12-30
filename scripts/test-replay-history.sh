#!/usr/bin/env bash
# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com -- hotbit9 on GitHub
#
# Compile + run the check that a pane keeps its history when the app relaunches:
# the daemon sends its output again, and that is left out of the history only if
# the pane has some already (Session's replayBegan, dropBlankPrimaryHistory()).
# Blank lines must not count as some; a split's pane gets none as it is laid out.
# Drives the real emulator (offscreen, no window).
#
# Links against the built plugin: build it first (make -C qmltermwidget).
# Usage: ./scripts/test-replay-history.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
LIB="$SCRIPT_DIR/../qmltermwidget"
DYLIB="$LIB/QMLTermWidget/libqmltermwidget.dylib"
[ -f "$DYLIB" ] || { echo "error: $DYLIB is missing: build it first (make -C qmltermwidget)" >&2; exit 1; }

QT_LIBS="$(qmake6 -query QT_INSTALL_LIBS 2>/dev/null || true)"
[ -z "$QT_LIBS" ] && QT_LIBS="/opt/homebrew/lib"
QT_PREFIX="$(qmake6 -query QT_INSTALL_PREFIX 2>/dev/null || echo /opt/homebrew)"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
DRIVER="$TMP/test_replay_history.cpp"
BIN="$TMP/test_replay_history"

cat > "$DRIVER" <<'CPP'
#include <QtCore>
#include <QtGui>
#include <QtWidgets>
#include <cstdio>
#include "Vt102Emulation.h"
#include "ScreenWindow.h"
#include "Screen.h"
#include "History.h"
using namespace Konsole;

static int g_fail = 0;
static void check(const char* name, bool ok, int got) {
    std::printf("[%s] %s: %d rows\n", ok ? "PASS" : "FAIL", name, got);
    g_fail += !ok;
}

int main(int argc, char** argv) {
    qputenv("QT_QPA_PLATFORM", "offscreen");
    QApplication app(argc, argv);
    QByteArray output;
    for (int i = 0; i < 500; ++i)
        output += "line " + QByteArray::number(i) + " of the output\r\n";

    // History rows after a replay into a pane that took `sizes` (columns, rows)
    // on its way to its own, holding `before` by then
    const auto replayed = [&](const QVector<QSize>& sizes, const QByteArray& before, int* atStart) {
        Vt102Emulation emu;
        emu.createWindow();
        emu.setHistory(HistoryTypeBuffer(10000));
        for (const QSize& s : sizes)
            emu.setImageSize(s.height(), s.width());
        emu.receiveData(before.constData(), int(before.size()));
        *atStart = emu.primaryHistoryLineCount();
        if (!emu.dropBlankPrimaryHistory())     // as Session does at replayBegan
            emu.setSuppressPrimaryHistoryGrowth(true);
        emu.receiveData(output.constData(), int(output.size()));
        emu.setSuppressPrimaryHistoryGrowth(false);
        return emu.primaryHistoryLineCount();
    };
    const QSize full(150, 40), half(150, 18);
    const int want = 500 - half.height();   // at least
    int start = 0;
    int rows = replayed({half}, {}, &start);
    check("a pane laid out at once keeps the replay", rows >= want, rows);
    rows = replayed({full, QSize(20, 40), half}, {}, &start);
    check("the pane of a split starts with no rows", start == 0, start);
    check("the pane of a split keeps the replay", rows >= want, rows);
    rows = replayed({half}, QByteArray("\r\n").repeated(half.height() + 5), &start);
    check("a pane with blank rows alone has some", start > 0, start);
    check("a pane with blank rows alone keeps the replay", rows >= want, rows);
    rows = replayed({half}, output, &start);
    check("a pane that holds the history does not take it twice", rows == start, rows);

    std::printf("\n%s (%d failure%s)\n", g_fail ? "FAILURES" : "ALL PASS", g_fail, g_fail == 1 ? "" : "s");
    return g_fail ? 1 : 0;
}
CPP

INCS=(-I"$LIB/lib" -I"$LIB/../shared" -F"$QT_LIBS" -I"$QT_PREFIX/include")
for f in QtCore QtGui QtWidgets QtQuick QtQml QtNetwork QtOpenGL QtQmlIntegration; do
    [ -d "$QT_LIBS/$f.framework/Headers" ] && INCS+=(-I"$QT_LIBS/$f.framework/Headers")
done
[ -d "$QT_PREFIX/include/QtQmlIntegration" ] && INCS+=(-I"$QT_PREFIX/include/QtQmlIntegration")

echo "==> Compiling replay-history test"
c++ -std=gnu++17 -stdlib=libc++ -Wno-error=implicit-function-declaration -Wno-deprecated-declarations \
    -O2 "${INCS[@]}" -o "$BIN" "$DRIVER" -L"$LIB/QMLTermWidget" -lqmltermwidget \
    -framework QtCore -framework QtGui -framework QtWidgets -framework QtQuick -framework QtQml

echo "==> Running tests"
DYLD_LIBRARY_PATH="$LIB/QMLTermWidget" DYLD_FRAMEWORK_PATH="$QT_LIBS" "$BIN" 2>&1 \
    | grep -v -e '^qt\.' -e 'variable-width font' -e 'propagateSizeHints'
exit "${PIPESTATUS[0]}"
