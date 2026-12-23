#!/usr/bin/env bash
# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com -- hotbit9 on GitHub
#
# Compile + run the checks of how a pane's saved history (.enc) and a daemon's
# replay are laid together after an attach (Screen::keepOlderHistory): the
# lines only the copy has go before the replay, those both have are there once,
# and a copy the replay holds all of adds nothing. Drives the real emulator
# (offscreen, no window). scripts/test-relaunch-history.sh checks the same
# through the app.
#
# Links against the built plugin: build it first (make -C qmltermwidget).
# Usage: ./scripts/test-keep-older-history.sh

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
DRIVER="$TMP/test_keep_older_history.cpp"
BIN="$TMP/test_keep_older_history"

cat > "$DRIVER" <<'CPP'
#include <QtCore>
#include <QtGui>
#include <QtWidgets>
#include <climits>
#include <cstdio>
#include "Vt102Emulation.h"
#include "Screen.h"
#include "History.h"
using namespace Konsole;

using Rows = QVector<QPair<QVector<Character>, bool>>;

static int g_fail = 0;
static void check(const char* name, bool ok, const QString& detail) {
    std::printf("[%s] %s: %s\n", ok ? "PASS" : "FAIL", name, qPrintable(detail));
    g_fail += !ok;
}

// "line <n> of the output", with `pad` '=' after it when it is to wrap.
static QByteArray lines(int from, int to, int pad = 0, const QByteArray& prompt = {}) {
    QByteArray out;
    for (int n = from; n <= to; ++n) {
        out += prompt;
        out += "line " + QByteArray::number(n) + " of the output";
        if (pad > 0)
            out += " " + QByteArray(pad, '=');
        out += "\r\n";
    }
    return out;
}

struct Pane {
    Vt102Emulation emu;
    Pane(int cols, int rows, int history = 10000) {
        emu.createWindow();
        emu.setHistory(HistoryTypeBuffer(history));
        emu.setImageSize(rows, cols);
    }
    void feed(const QByteArray& bytes) { emu.receiveData(bytes.constData(), int(bytes.size())); }
    Screen* screen() const { return emu.primaryScreen(); }
    // What a .enc holds: history alone (Session::captureRenderedScrollback()).
    Rows saved() const { return screen()->getHistoryRows(INT_MAX); }
    // Each logical line of history and the screen, wrapped rows joined.
    QStringList text() const {
        Screen* s = screen();
        const int cols = s->getColumns(), total = s->getHistLines() + s->getLines();
        QVector<Character> row(cols);
        QStringList out;
        QString line;
        for (int y = 0; y < total; ++y) {
            s->getImage(row.data(), cols, y, y);
            QString part;
            for (const Character& c : row)
                part += QChar(c.character ? c.character : ' ');
            const bool wrapped = s->getLineProperties(y, y).value(0) & LINE_WRAPPED;
            line += wrapped ? part : part.trimmed();
            if (!wrapped) {
                out << line;
                line.clear();
            }
        }
        return out;
    }
    // The numbers of the whole "line <n>" lines, in order.
    QVector<int> numbers() const {
        static const QRegularExpression whole(QStringLiteral("^line (\\d+) of the output( =+)?$"));
        QVector<int> out;
        for (const QString& l : text()) {
            const auto m = whole.match(l);
            if (m.hasMatch())
                out << m.captured(1).toInt();
        }
        return out;
    }
};

static QVector<int> range(int from, int to) { QVector<int> v; for (int n = from; n <= to; ++n) v << n; return v; }
static QString shown(const QVector<int>& v) {
    QStringList parts;
    int k = 0;
    while (k < v.size()) {
        int e = k;
        while (e + 1 < v.size() && v[e + 1] == v[e] + 1)
            ++e;
        parts << (e == k ? QString::number(v[k]) : QStringLiteral("%1-%2").arg(v[k]).arg(v[e]));
        k = e + 1;
    }
    return parts.join(QLatin1Char(','));
}
static void same(const char* name, const QVector<int>& got, const QVector<int>& want, int kept) {
    check(name, got == want, QStringLiteral("%1 rows put in; %2").arg(kept)
          .arg(got == want ? shown(got) : QStringLiteral("got %1, want %2").arg(shown(got), shown(want))));
}

int main(int argc, char** argv) {
    qputenv("QT_QPA_PLATFORM", "offscreen");
    QApplication app(argc, argv);

    {   // The daemon was started again: none of the copy is in the replay.
        Pane before(80, 24), now(80, 24);
        before.feed(lines(1, 400));
        now.feed(lines(1001, 1400));
        int rebuilt = 0;
        QObject::connect(&now.emu, &Emulation::historyRebuilt, [&] { ++rebuilt; });
        const Rows saved = before.saved();
        const int kept = now.emu.keepOlderHistory(saved, 80);
        same("a session started again: the copy goes before the replay", now.numbers(),
             range(1, 377) + range(1001, 1400), kept);
        check("all of the copy put in, and history's observers told", kept == saved.size() && rebuilt == 1,
              QStringLiteral("%1 of %2 rows, %3 rebuilt").arg(kept).arg(saved.size()).arg(rebuilt));
        now.feed(lines(1401, 1500));
        same("output after it goes on into history", now.numbers(),
             range(1, 377) + range(1001, 1500), kept);
    }
    {   // The daemon's ring went round: its replay begins in the middle of a line.
        Pane before(80, 24), now(80, 24);
        before.feed(lines(1, 1000));
        const QByteArray all = lines(1, 1100);
        now.feed(all.mid(all.indexOf("line 400 of") + 2));
        const int kept = now.emu.keepOlderHistory(before.saved(), before.screen()->getColumns());
        same("a ring gone round: the lines only the copy has before, those both have once",
             now.numbers(), range(1, 1100), kept);
    }
    {   // The common relaunch: the replay holds all the copy does.
        Pane before(80, 24), now(80, 24);
        before.feed(lines(1, 500));
        now.feed(lines(1, 500));
        int kept = now.emu.keepOlderHistory(before.saved(), before.screen()->getColumns());
        same("a replay with all of the copy: nothing put in", now.numbers(), range(1, 500), kept);
        check("nothing put in", kept == 0, QString::number(kept));
        Pane later(80, 24);
        later.feed(lines(1, 700));
        kept = later.emu.keepOlderHistory(before.saved(), 80);
        same("a copy older than the replay's end: nothing put in", later.numbers(), range(1, 700), kept);
        check("nothing put in", kept == 0, QString::number(kept));
    }
    {   // The copy kept fewer lines than the replay has.
        Pane before(80, 24, 200), now(80, 24);
        before.feed(lines(1, 500));
        now.feed(lines(1, 500));
        const int kept = now.emu.keepOlderHistory(before.saved(), before.screen()->getColumns());
        same("a copy that begins later than the replay: nothing put in", now.numbers(), range(1, 500), kept);
        check("nothing put in", kept == 0, QString::number(kept));
    }
    {   // Lines that wrap over two rows at one width and otherwise at another.
        Pane before(80, 24), now(120, 30);
        before.feed(lines(1, 300, 100));
        now.feed(lines(200, 500, 100));
        const int kept = now.emu.keepOlderHistory(before.saved(), before.screen()->getColumns());
        same("a width changed in between: lines that wrap otherwise found, laid out at this one",
             now.numbers(), range(1, 500), kept);
        now.emu.setImageSize(30, 100);
        same("and again at the next width", now.numbers(), range(1, 500), kept);
    }
    {   // Every other line is the same prompt, every third is blank.
        const QByteArray prompt = "$ ls\r\n";
        Pane before(80, 24), now(80, 24);
        before.feed(lines(1, 200, 0, prompt) + "\r\n");
        now.feed(lines(1001, 1100, 0, prompt) + "\r\n");
        const Rows saved = before.saved();
        Pane copy(80, 24);      // the copy's own lines
        for (const auto& row : saved)
            copy.screen()->appendHistoricalCells(row.first, row.second);
        const int kept = now.emu.keepOlderHistory(saved, 80);
        same("repeated prompts do not tie the copy to the replay", now.numbers(),
             copy.numbers() + range(1001, 1100), kept);
        check("all of the copy put in", kept == saved.size(), QStringLiteral("%1 of %2").arg(kept).arg(saved.size()));
    }
    {   // A line the replay reads otherwise, in the part both have.
        Pane before(80, 24), now(80, 24);
        before.feed(lines(1, 600));
        now.feed(lines(300, 549) + "line 550 of the output, drawn again\r\n" + lines(551, 900));
        const int kept = now.emu.keepOlderHistory(before.saved(), before.screen()->getColumns());
        same("a line read otherwise moves nothing", now.numbers(), range(1, 549) + range(551, 900), kept);
    }
    {   // An empty replay keeps all of the copy; an empty copy changes nothing.
        Pane before(80, 24), now(80, 24), other(80, 24);
        before.feed(lines(1, 100));
        int kept = now.emu.keepOlderHistory(before.saved(), before.screen()->getColumns());
        same("an empty replay: all of the copy", now.numbers(), range(1, 77), kept);
        other.feed(lines(1, 100));
        kept = other.emu.keepOlderHistory({}, 80);
        same("an empty copy: nothing", other.numbers(), range(1, 100), kept);
    }

    std::printf("\n%s (%d failure%s)\n", g_fail ? "FAILURES" : "ALL PASS", g_fail, g_fail == 1 ? "" : "s");
    return g_fail ? 1 : 0;
}
CPP

INCS=(-I"$LIB/lib" -I"$LIB/../shared" -F"$QT_LIBS" -I"$QT_PREFIX/include")
for f in QtCore QtGui QtWidgets QtQuick QtQml QtNetwork QtOpenGL QtQmlIntegration; do
    [ -d "$QT_LIBS/$f.framework/Headers" ] && INCS+=(-I"$QT_LIBS/$f.framework/Headers")
done
[ -d "$QT_PREFIX/include/QtQmlIntegration" ] && INCS+=(-I"$QT_PREFIX/include/QtQmlIntegration")

echo "==> Compiling keep-older-history test"
c++ -std=gnu++17 -stdlib=libc++ -Wno-error=implicit-function-declaration -Wno-deprecated-declarations \
    -O2 "${INCS[@]}" -o "$BIN" "$DRIVER" -L"$LIB/QMLTermWidget" -lqmltermwidget \
    -framework QtCore -framework QtGui -framework QtWidgets -framework QtQuick -framework QtQml

echo "==> Running tests"
DYLD_LIBRARY_PATH="$LIB/QMLTermWidget" DYLD_FRAMEWORK_PATH="$QT_LIBS" "$BIN" 2>&1 \
    | grep -v -e '^qt\.' -e 'variable-width font' -e 'propagateSizeHints'
exit "${PIPESTATUS[0]}"
