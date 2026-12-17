#!/bin/bash
# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com -- hotbit9 on GitHub
#
# Compile + run the clickable-path check for paths a program broke over rows by
# itself (FilePathFilter::findPathAcrossRows, TerminalDisplay::findFilePathAt).
#
# A TUI such as Claude Code wraps its own text: it ends the row itself, often
# at a space it drops, and indents the rest on the next row. The terminal does
# not mark that row LINE_WRAPPED, so the path used to be cut at the row's end.
#
# Drives the real emulator and a real TerminalDisplay (offscreen, no window)
# with the bytes such a program writes, over files made in a temporary folder,
# and checks what a right-click finds and what the Cmd-hover underlines:
#   * a path broken at a space, clicked on its first row and on its second;
#   * the second row clicked on a file name that also exists by itself in the
#     session's folder: the whole path still wins;
#   * a path broken inside a word, with no space at the break;
#   * the indent before the second row left out, whatever its width;
#   * a path whose first row already names an existing folder is not extended,
#     though the joined one exists too;
#   * a path the terminal soft-wrapped is found as before, with the underline
#     as before;
#   * a path over three rows is found, one over four is not (three is the most);
#   * prose wrapped the same way finds nothing;
#   * over ssh (no search across words) nothing is joined;
#   * a link broken the same way is copied and underlined whole from any of its
#     rows, one that starts with "_" or holds another link included;
#   * the same link with its start above the screen or its end below it, and in a
#     pane too narrow for some of its rows;
#   * the time a Cmd-hover takes over a screen of such prose, with and without
#     what the search keeps between moves.
#
# Links against the built plugin: build it first (make -C qmltermwidget).
# Usage: ./scripts/test-path-wrap.sh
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
DRIVER="$TMP/test_path_wrap.cpp"
BIN="$TMP/test_path_wrap"

cat > "$DRIVER" <<'CPP'
// Every Qt header TerminalDisplay.h pulls in comes first: the define below
// opens TerminalDisplay's private hover state to the checks, and must not
// reach Qt's own classes.
#include <QtWidgets>
#include <QtQuick>
#include <QtQml>
#include <QtNetwork>
#include <QElapsedTimer>
#include <QTemporaryDir>
#include <cstdio>
#include "History.h"
#include "Vt102Emulation.h"
#include "ScreenWindow.h"
#define private public
#include "TerminalDisplay.h"
#undef private
using namespace Konsole;

static int g_fail = 0;
static void check(const char* name, bool ok, const QString& detail = QString()) {
    std::printf("[%s] %s%s%s\n", ok ? "PASS" : "FAIL", name, detail.isEmpty() ? "" : ": ",
                detail.toUtf8().constData());
    if (!ok) ++g_fail;
}

// A terminal of the given pixel width, its emulator sized to the display.
struct Term {
    Vt102Emulation emu;
    TerminalDisplay td;
    ScreenWindow* win = nullptr;
    explicit Term(int width, int height = 900) {
        td.setVTFont(QFontDatabase::systemFont(QFontDatabase::FixedFont));
        // The offscreen platform reports no font as fixed pitch, which sends
        // every pointer position through a per-column width sum; the app's
        // fonts are fixed pitch, so the cells are taken as equal here too.
        td._fixedFont = true;
        td.setWidth(width);
        td.setHeight(height);
        win = emu.createWindow();
        td.setScreenWindow(win);
        td.updateImage();
        emu.setImageSize(td.lines(), td.columns());
    }
    // Clears the screen and writes the rows as a program does: each ended by
    // a newline, so the terminal marks none of them wrapped.
    void show(const QStringList& rows) {
        QByteArray bytes = "\x1b[H\x1b[2J";
        for (const QString& r : rows)
            bytes += r.toUtf8() + "\r\n";
        showBytes(bytes);
    }
    void showBytes(const QByteArray& bytes) {
        emu.receiveData(bytes.constData(), bytes.size());
        win->notifyOutputChanged();
        td.updateImage();
    }
    // A point in the left half of cell (line, col), as the pointer gives it.
    QPointF at(int line, int col) {
        int y = -1, x = -1;
        for (int py = 0; py < int(td.height()) && y < 0; ++py) {
            int l, c;
            td.getCharacterPosition(QPointF(0, py), l, c);
            if (l == line)
                y = py + td.fontHeight() / 2;
        }
        for (int px = 0; px < int(td.width()); ++px) {
            int l, c;
            td.getCharacterPosition(QPointF(px, y), l, c);
            if (c == col)
                x = px;     // the last one: the left half of the cell
            else if (c > col)
                break;
        }
        return QPointF(x, y);
    }
    QVariantMap click(int line, int col) {
        const QPointF p = at(line, col);
        return td.resolveFilePathInfoAt(int(p.x()), int(p.y()));
    }
    int hover(int line, int col, bool remote = false) {
        const QPointF p = at(line, col);
        return td.updateHoverHotSpot(int(p.x()), int(p.y()), true, remote);
    }
    // The underline drawn on each line, as both paint paths read it
    QString underline() {
        QStringList parts;
        for (int line = td._hoverStartLine; line <= td._hoverEndLine; ++line) {
            int s, e;
            td.hoverColumnsOnLine(line, s, e);
            parts << QStringLiteral("%1:[%2,%3)").arg(line).arg(s).arg(e);
        }
        return parts.join(QLatin1Char(' '));
    }
};

static void touch(const QString& path) {
    QDir().mkpath(QFileInfo(path).path());
    QFile f(path);
    (void)f.open(QIODevice::WriteOnly);
}

static void expectPath(const char* name, const QVariantMap& r, const QString& path, const QString& text) {
    const bool ok = r.value(QStringLiteral("path")).toString() == path
                    && r.value(QStringLiteral("text")).toString() == text;
    check(name, ok, QStringLiteral("path=\"%1\" text=\"%2\"").arg(r.value(QStringLiteral("path")).toString(),
                                                                  r.value(QStringLiteral("text")).toString()));
}

int main(int argc, char** argv) {
    qputenv("QT_QPA_PLATFORM", "offscreen");
    QApplication app(argc, argv);
    QTemporaryDir tmp;
    const QString T = tmp.path();
    const QString elsewhere = T + QStringLiteral("/elsewhere");
    QDir().mkpath(elsewhere);

    // --- A path broken at a space (the reported case, its space between "My" and "Apps")
    const QString dirA = T + QStringLiteral("/Docs Root/My Apps/GIT/cool-retro-term");
    const QString fileA = dirA + QStringLiteral("/CRT-Plus-v1.0.2-37-g66cab85-AppleSilicon.dmg");
    touch(fileA);
    const QString headA = T + QStringLiteral("/Docs Root/My");
    const QString tailA = QStringLiteral("Apps/GIT/cool-retro-term/CRT-Plus-v1.0.2-37-g66cab85-AppleSilicon.dmg");
    const QString lead = QStringLiteral("● The notarized DMG is ready: ");
    {
        Term t(2400);
        t.td.setFilePathWorkDir(elsewhere);
        t.show({lead + headA, QStringLiteral("  ") + tailA});
        const bool fits = lead.length() + headA.length() < t.td.columns();
        check("setup_rows_fit_without_soft_wrap", fits,
              QStringLiteral("columns=%1 row=%2").arg(t.td.columns()).arg(lead.length() + headA.length()));
        check("setup_program_wrapped_row_not_marked", !(t.td._lineProperties.value(0) & LINE_WRAPPED));

        const int headCol = lead.length();
        expectPath("hard_wrap_at_space_first_row_clicked", t.click(0, headCol + 5), fileA, fileA);
        expectPath("hard_wrap_at_space_first_row_last_char", t.click(0, headCol + headA.length() - 1), fileA, fileA);
        expectPath("hard_wrap_at_space_second_row_clicked", t.click(1, 3), fileA, fileA);
        expectPath("hard_wrap_at_space_second_row_end_clicked", t.click(1, 2 + tailA.length() - 2), fileA, fileA);
        check("hard_wrap_not_found_on_the_text_before_it",
              t.click(0, 4).value(QStringLiteral("path")).toString().isEmpty());
        check("hard_wrap_not_found_on_the_indent",
              t.click(1, 0).value(QStringLiteral("path")).toString().isEmpty());

        // Cmd-hover: only the path's own cells are underlined on each row
        const int type = t.hover(1, 10);
        const QString want = QStringLiteral("0:[%1,%2) 1:[2,%3)").arg(headCol).arg(headCol + headA.length())
                                 .arg(2 + tailA.length());
        check("hover_underlines_only_the_path_on_each_row",
              type == int(Filter::HotSpot::FilePath) && t.underline() == want,
              QStringLiteral("type=%1 got \"%2\" want \"%3\"").arg(type).arg(t.underline(), want));
        // Over ssh the search does not cross words, so nothing is joined
        t.hover(1, 10, true);
        check("remote_hover_does_not_join", t.td._hoverLineSpans.isEmpty(), t.underline());
        t.td.clearHoverHotSpot();

        // The file name on the second row exists by itself in the session's
        // folder: the whole path is longer, and wins
        t.td.setFilePathWorkDir(dirA);
        expectPath("second_row_file_name_also_relative_whole_path_wins",
                   t.click(1, 2 + tailA.indexOf(QStringLiteral("AppleSilicon")) + 2), fileA, fileA);
        t.td.setFilePathWorkDir(elsewhere);
    }

    // --- Indents of other widths, and none
    {
        Term t(2400);
        t.td.setFilePathWorkDir(elsewhere);
        t.show({lead + headA, QStringLiteral("      ") + tailA});
        expectPath("indent_of_six_stripped", t.click(1, 8), fileA, fileA);
        t.show({lead + headA, tailA});
        expectPath("no_indent", t.click(1, 2), fileA, fileA);
    }

    // --- A path broken inside a word: no space at the break
    {
        const QString fileB = T + QStringLiteral("/proj/LongName-AppleSilicon.dmg");
        touch(fileB);
        Term t(2400);
        t.td.setFilePathWorkDir(elsewhere);
        t.show({QStringLiteral("  wrote ") + T + QStringLiteral("/proj/LongName-Apple"),
                QStringLiteral("  Silicon.dmg")});
        expectPath("hard_wrap_mid_token_first_row", t.click(0, 12), fileB, fileB);
        expectPath("hard_wrap_mid_token_second_row", t.click(1, 4), fileB, fileB);
    }

    // --- A first row that already names an existing folder is not extended
    {
        const QString dirD = T + QStringLiteral("/ext/a");
        QDir().mkpath(dirD);
        touch(T + QStringLiteral("/ext/a b.txt"));
        touch(T + QStringLiteral("/ext2/a b.txt"));
        Term t(2400);
        t.td.setFilePathWorkDir(elsewhere);
        t.show({QStringLiteral("  saved ") + T + QStringLiteral("/ext/a"), QStringLiteral("  b.txt was written")});
        const QVariantMap r = t.click(0, 12);
        expectPath("existing_first_row_folder_not_extended", r, dirD, T + QStringLiteral("/ext/a"));
        check("existing_first_row_folder_is_a_folder", r.value(QStringLiteral("isDir")).toBool());
        check("existing_first_row_folder_second_row_not_joined",
              t.click(1, 3).value(QStringLiteral("path")).toString().isEmpty(),
              t.click(1, 3).value(QStringLiteral("path")).toString());
        // The control: with no folder "a", the same rows join
        t.show({QStringLiteral("  saved ") + T + QStringLiteral("/ext2/a"), QStringLiteral("  b.txt was written")});
        expectPath("control_without_the_folder_rows_join", t.click(1, 3),
                   T + QStringLiteral("/ext2/a b.txt"), T + QStringLiteral("/ext2/a b.txt"));
    }

    // --- A path the terminal soft-wrapped: found and underlined as before
    {
        const QString fileE = T + QStringLiteral("/soft/") + QString(70, QLatin1Char('s')) + QStringLiteral(".txt");
        touch(fileE);
        touch(T + QStringLiteral("/soft/") + QString(70, QLatin1Char('s')) + QStringLiteral(".txt next.txt"));
        Term t(700);
        t.td.setFilePathWorkDir(elsewhere);
        const int cols = t.td.columns();
        // One line longer than the terminal, then an indented row after it
        t.showBytes("\x1b[H\x1b[2J" + fileE.toUtf8() + "\r\n  next.txt\r\n");
        check("setup_soft_wrap_row_marked", fileE.length() > cols && (t.td._lineProperties.value(0) & LINE_WRAPPED),
              QStringLiteral("columns=%1 path=%2").arg(cols).arg(fileE.length()));
        const int lastRow = (fileE.length() - 1) / cols;
        expectPath("soft_wrap_first_row", t.click(0, 3), fileE, fileE);
        expectPath("soft_wrap_last_row", t.click(lastRow, 2), fileE, fileE);
        t.hover(lastRow, 2);
        const QString want = QStringLiteral("%1:[0,%2)").arg(lastRow).arg(fileE.length() % cols);
        check("soft_wrap_underline_as_before", t.td._hoverLineSpans.isEmpty()
              && t.underline().startsWith(QStringLiteral("0:[0,%1)").arg(cols)) && t.underline().endsWith(want),
              t.underline());
        t.td.clearHoverHotSpot();
        // Its end exists by itself, so the indented row after it is not joined
        check("soft_wrap_existing_path_not_extended",
              t.click(lastRow + 1, 4).value(QStringLiteral("path")).toString().isEmpty());
    }

    // --- Three rows at most
    {
        const QString fileF = T + QStringLiteral("/three/My Apps/GIT/cool-retro-term/file-name.dmg");
        touch(fileF);
        Term t(2400);
        t.td.setFilePathWorkDir(elsewhere);
        t.show({QStringLiteral("  ") + T + QStringLiteral("/three/My"), QStringLiteral("  Apps/GIT/cool-retro-"),
                QStringLiteral("  term/file-name.dmg")});
        expectPath("three_rows_first", t.click(0, 4), fileF, fileF);
        expectPath("three_rows_middle", t.click(1, 4), fileF, fileF);
        expectPath("three_rows_last", t.click(2, 4), fileF, fileF);
        t.hover(2, 4);
        check("three_rows_underline", t.td._hoverLineSpans.size() == 3, t.underline());
        t.td.clearHoverHotSpot();

        // Four rows are not followed, from any of them...
        const QString fileG = T + QStringLiteral("/four/a b/c d/e f/g.txt");
        touch(fileG);
        t.show({QStringLiteral("  ") + T + QStringLiteral("/four/a"), QStringLiteral("  b/c"), QStringLiteral("  d/e"),
                QStringLiteral("  f/g.txt")});
        QString seen;
        for (int line = 0; line < 4; ++line)
            seen += t.click(line, 3).value(QStringLiteral("path")).toString();
        check("four_rows_not_followed", seen.isEmpty(), seen);
        // ...while the same path over three rows is found
        t.show({QStringLiteral("  ") + T + QStringLiteral("/four/a"), QStringLiteral("  b/c d/e"),
                QStringLiteral("  f/g.txt")});
        expectPath("control_same_path_over_three_rows", t.click(2, 3), fileG, fileG);
    }

    // --- Prose wrapped the same way finds nothing
    {
        Term t(2400);
        t.td.setFilePathWorkDir(elsewhere);
        t.show({QStringLiteral("● This is some text about the build and the way it went, e.g. the notes"),
                QStringLiteral("  then it goes on with more words. And a path that is not there:"),
                QStringLiteral("  ") + T + QStringLiteral("/nothing/here"),
                QStringLiteral("  and/or more text.")});
        bool none = true;
        for (int line = 0; line < 4; ++line)
            for (int col = 0; col < 80; col += 3)
                if (!t.click(line, col).value(QStringLiteral("path")).toString().isEmpty())
                    none = false;
        check("prose_finds_nothing", none);
    }

    // --- A link a program broke over rows, as a sign-in page's: a row that
    // starts with "_", and one that holds another link
    {
        const QStringList link = {
            QStringLiteral("https://accounts.example.com/v3/signin/continue?plt="),
            QStringLiteral("AKgnsbtMXWcp6qPpwb-k9-oTK2jgyWl11sXn_CRLkkF-q5vzJhRvjNs4XL780LI"),
            QStringLiteral("_6jAFa4sgx&continue=https://developers.example.com/auth/success&sarp=1&"),
            QStringLiteral("authuser")};
        const QString whole = link.join(QString());
        Term t(2400);
        t.td.setFilePathWorkDir(elsewhere);
        t.show({QStringLiteral("  Please verify your account:"), QStringLiteral("  ") + link[0], QStringLiteral("  ") + link[1],
                QStringLiteral("  ") + link[2], QStringLiteral("  ") + link[3], QString(), QStringLiteral("  Done.")});
        QStringList cells;
        for (int i = 0; i < link.size(); ++i)
            cells << QStringLiteral("%1:[2,%2)").arg(i + 1).arg(2 + link[i].length());
        const QString want = cells.join(QLatin1Char(' '));
        const int inner = 2 + link[2].indexOf(QStringLiteral("https://")) + 12;
        const QList<QPair<int, int>> spots = {{1, 10}, {2, 10}, {3, 4}, {3, inner}, {4, 4}};
        for (const auto& spot : spots) {
            const QPointF p = t.at(spot.first, spot.second);
            const QString got = t.td.hotSpotTextAt(int(p.x()), int(p.y()));
            check("link_over_rows_whole_link_copied", got == whole, QStringLiteral("row %1 got %2").arg(spot.first).arg(got));
            check("link_over_rows_is_a_link_to_a_click",
                  t.td.hotSpotTypeAt(int(p.x()), int(p.y())) == int(Filter::HotSpot::Link));
            const int type = t.hover(spot.first, spot.second);
            check("link_over_rows_whole_link_underlined",
                  type == int(Filter::HotSpot::Link) && t.underline() == want,
                  QStringLiteral("row %1 col %2: %3").arg(spot.first).arg(spot.second).arg(t.underline()));
            t.td.clearHoverHotSpot();
        }
        // Links of their own, one a row, stay apart
        const QString one = QStringLiteral("https://one.example.com/a"), two = QStringLiteral("https://two.example.com/b");
        t.show({QStringLiteral("  ") + one, QStringLiteral("  ") + two});
        for (int line = 0; line < 2; ++line) {
            const QPointF p = t.at(line, 8);
            const QString got = t.td.hotSpotTextAt(int(p.x()), int(p.y()));
            check("links_one_a_row_stay_apart", got == (line ? two : one), got);
        }
        // A link with another inside it, on one row, is the whole of it
        const QString both = QStringLiteral("https://web.example.org/x?u=https://one.example.com/a");
        t.show({QStringLiteral("  ") + both});
        const QPointF p = t.at(0, 40);
        check("link_holding_a_link_on_one_row", t.td.hotSpotTextAt(int(p.x()), int(p.y())) == both);
    }

    // --- The same link with a part of it scrolled off the screen
    {
        const QStringList link = {
            QStringLiteral("https://accounts.example.com/v3/signin/continue?plt="),
            QStringLiteral("AKgnsbton3hSei0bc0V6eaRevUOokAaB7siLBHXNtOU--WZK6rko9hTqj7-YhKXGA_Ksma-yB2B94-AGS7zG5"),
            QStringLiteral("u1XXGDEa_g&continue=https://developers.example.com/code-assist/auth/auth_success&sarp=1&"),
            QStringLiteral("authuser")};
        const QString whole = link.join(QString()), indent(5, QLatin1Char(' '));
        Term t(1400, 300);
        t.emu.setHistory(HistoryTypeBuffer(1000));
        t.td.setFilePathWorkDir(elsewhere);
        const int lines = t.td.lines();
        QStringList rows(lines, QString());
        rows << QStringLiteral("  Please verify your account:");
        for (const QString& r : link)
            rows << indent + r;
        while (rows.size() < 4 * lines)
            rows << QString();
        t.show(rows);
        const int head = t.win->lineCount() - rows.size() + lines;  // the link's first row, counted from the history's
        t.win->setTrackOutput(false);
        const auto look = [&](const char* name, int top) {
            t.win->scrollTo(top);
            t.win->notifyOutputChanged();
            t.td.updateImage();
            QStringList cells;
            for (int i = 0; i < link.size(); ++i)
                if (head + i >= top && head + i < top + lines)
                    cells << QStringLiteral("%1:[5,%2)").arg(head + i - top).arg(5 + link[i].length());
            const QString want = cells.join(QLatin1Char(' '));
            check(name, t.win->currentLine() == top && !cells.isEmpty(), QStringLiteral("the scroll"));
            for (int i = 0; i < link.size(); ++i) {
                const int row = head + i - top;
                if (row < 0 || row >= lines)
                    continue;
                for (int col : {6, 5 + int(link[i].length()) - 2}) {
                    const QPointF p = t.at(row, col);
                    const QString got = t.td.hotSpotTextAt(int(p.x()), int(p.y()));
                    check(name, got == whole, QStringLiteral("row %1 col %2 got %3").arg(i).arg(col).arg(got));
                    check(name, t.td.hotSpotTypeAt(int(p.x()), int(p.y())) == int(Filter::HotSpot::Link), QStringLiteral("type"));
                    const int type = t.hover(row, col);
                    check(name, type == int(Filter::HotSpot::Link) && t.underline() == want,
                          QStringLiteral("row %1 col %2 underlined %3 not %4").arg(i).arg(col).arg(t.underline(), want));
                    QUrl opened;
                    const auto c = QObject::connect(&t.td, &TerminalDisplay::webLinkActivated, [&](const QUrl& u) { opened = u; });
                    t.td.activateHotSpotAt(int(p.x()), int(p.y()), QStringLiteral("click-action"));
                    QObject::disconnect(c);
                    check(name, opened == QUrl(whole), QStringLiteral("row %1 col %2 opened %3").arg(i).arg(col).arg(opened.toString()));
                    t.td.clearHoverHotSpot();
                }
            }
        };
        look("link_whole_on_the_screen", head - 1);
        look("link_with_its_start_above_the_screen", head + 1);
        look("link_with_only_its_last_rows_on_the_screen", head + 2);
        look("link_with_only_its_last_row_on_the_screen", head + 3);
        look("link_with_its_end_below_the_screen", head + 2 - lines);
        // Words alone on their rows, with no link above them, are none
        t.show(QStringList(2 * lines, QStringLiteral("     authuser")));
        t.win->scrollTo(t.win->lineCount() - lines);
        t.win->notifyOutputChanged();
        t.td.updateImage();
        const QPointF p = t.at(0, 7);
        check("words_under_no_link_are_no_link", t.td.hotSpotTypeAt(int(p.x()), int(p.y())) == 0);
    }

    // --- The same link in a pane too narrow for some of its rows: the terminal
    // wraps the end of those to the left edge, as "n&" here
    for (int narrow : {0, 1, 2}) {
        const QString indent(5, QLatin1Char(' '));
        Term t(1400, 300);
        t.emu.setHistory(HistoryTypeBuffer(1000));
        t.td.setFilePathWorkDir(elsewhere);
        const int columns = t.td.columns(), lines = t.td.lines();
        const auto fill = [&](QString text, int over) {  // to the pane's width and `over` more
            while (text.length() < columns - 5 + over)
                text.append(QStringLiteral("aZ3_x-9Q").at(text.length() % 8));
            return text;
        };
        // 0: a row in the middle; 1: the first row; 2: every row but the last
        const QStringList link = {
            narrow == 0 ? QStringLiteral("https://accounts.example.com/v3/signin/continue?plt=")
                        : fill(QStringLiteral("https://accounts.example.com/v3/signin/continue?plt="), 2),
            narrow == 2 ? fill(QStringLiteral("AKgnsbton3"), 2) : QStringLiteral("AKgnsbton3hSei0bc0V6eaRevUOokAaB7siLBHX"),
            narrow == 1 ? QStringLiteral("u1XXGDEa_g&continue=https://developers.example.com/auth")
                        : fill(QStringLiteral("u1XXGDEa_g&continue=https://developers.example.com/auth/"), 2),
            QStringLiteral("authuser")};
        const QString whole = link.join(QString());
        QByteArray bytes;
        for (int i = 0; i < lines; ++i)
            bytes += "\r\n";
        bytes += "  Please verify your account:\r\n";
        for (const QString& r : link)
            bytes += (indent + r).toUtf8() + "\r\n";
        for (int i = 0; i < 2 * lines; ++i)
            bytes += "\r\n";
        t.showBytes(bytes);
        QVector<QPair<int, int>> rows;  // the link's rows as the terminal holds them
        for (const QString& r : link) {
            const int over = 5 + int(r.length()) - columns;
            rows.append({5, over > 0 ? columns : 5 + int(r.length())});
            if (over > 0)
                rows.append({0, over});
        }
        const int head = t.win->lineCount() - 1 - 2 * lines - int(rows.size());
        t.win->setTrackOutput(false);
        for (int off = -1; off < rows.size(); ++off) {  // rows of it above the screen
            t.win->scrollTo(head + off);
            t.win->notifyOutputChanged();
            t.td.updateImage();
            QStringList cells;
            for (int i = qMax(0, off); i < rows.size(); ++i)
                cells << QStringLiteral("%1:[%2,%3)").arg(i - off).arg(rows[i].first).arg(rows[i].second);
            const QString want = cells.join(QLatin1Char(' '));
            for (int i = qMax(0, off); i < rows.size(); ++i) {
                for (int col : {rows[i].first, rows[i].second - 1}) {
                    const QPointF p = t.at(i - off, col);
                    const QString got = t.td.hotSpotTextAt(int(p.x()), int(p.y()));
                    const QString where = QStringLiteral("case %1, %2 rows above, row %3 col %4: ").arg(narrow).arg(off).arg(i).arg(col);
                    check("link_wrapped_by_a_narrow_pane_copied_whole", got == whole, where + got);
                    const int type = t.hover(i - off, col);
                    check("link_wrapped_by_a_narrow_pane_underlined_whole",
                          type == int(Filter::HotSpot::Link) && t.underline() == want,
                          where + t.underline() + QStringLiteral(" not ") + want);
                    t.td.clearHoverHotSpot();
                }
            }
        }
    }

    // --- Time of a Cmd-hover sweep over a screen of wrapped prose (MEASURED)
    {
        Term t(1400, 1000);
        t.td.setFilePathWorkDir(elsewhere);
        QStringList rows;
        for (int i = 0; rows.size() < t.td.lines() - 1; ++i)
            rows << QStringLiteral("  the build of part %1 is done. See notes/build.%1 and the log, e.g. the tail of it.").arg(i);
        t.show(rows);
        QVector<QPointF> points;
        for (int line = 0; line < rows.size(); ++line)
            for (int col = 0; col < 80; col += 2)
                points << t.at(line, col);
        QElapsedTimer clock;
        clock.start();
        for (const QPointF& p : std::as_const(points))
            t.td.updateHoverHotSpot(int(p.x()), int(p.y()), true, false);
        const double kept = double(clock.nsecsElapsed()) / points.size() / 1000.0;
        clock.restart();
        for (const QPointF& p : std::as_const(points)) {
            t.td._rowEndCache.clear();
            t.td.updateHoverHotSpot(int(p.x()), int(p.y()), true, false);
        }
        const double fresh = double(clock.nsecsElapsed()) / points.size() / 1000.0;
        std::printf("[INFO] hover over %d cells of wrapped prose: %.1f us a move with the rows kept, %.1f us without\n",
                    int(points.size()), kept, fresh);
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

echo "==> Compiling path-wrap test"
c++ -std=gnu++17 -stdlib=libc++ -Wno-error=implicit-function-declaration -Wno-deprecated-declarations \
    -O2 "${INCS[@]}" -o "$BIN" "$DRIVER" -L"$LIB/QMLTermWidget" -lqmltermwidget \
    -framework QtCore -framework QtGui -framework QtWidgets -framework QtQuick -framework QtQml

echo "==> Running tests"
DYLD_LIBRARY_PATH="$LIB/QMLTermWidget" DYLD_FRAMEWORK_PATH="$QT_LIBS" "$BIN" 2>&1 \
    | grep -v -e '^qt\.' -e 'variable-width font' -e 'propagateSizeHints'
exit "${PIPESTATUS[0]}"
