#!/bin/bash
# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com -- hotbit9 on GitHub
#
# Compile + run the check for the links a program marks in its output (OSC 8:
# Vt102Emulation::receiveLinkChar, Screen::setCurrentLink, LinkTable,
# TerminalDisplay::markedLinkAt).
#
# A program that breaks a long link over rows by itself gives the whole address
# with each row, so any row opens it, also when those above are gone. The text
# on the screen may be anything, and what a program prints is not to be trusted.
#
# Drives the real emulator and a real TerminalDisplay (offscreen) and checks what
# Command-hover underlines, and what a click and a copy give:
#   * a link over rows, from each of them, with the others erased or in history;
#   * the line under it in the picture, drawn by the GPU and by the painter;
#   * its cells alone: wide and combined characters, two parts on a row, erased,
#     inserted and overwritten cells, and after the pane changes its width;
#   * that it wins over the links and file paths the text itself shows;
#   * the ends of the sequence, BEL and ST, and reads that split it anywhere;
#   * one that is never ended, is too long, or whose address is refused: its
#     text shows as plain text, and other OSC sequences are read as before;
#   * text that reads as an address of another host than the link's;
#   * what ends a link its program left open;
#   * the numbers of links: never reused, none left after the last;
#   * that what is saved and sent to remote clients is the same as without links;
#   * the time a Command-hover takes over a screen of links.
#
# Links against the built plugin: build it first (make -C qmltermwidget).
# Usage: ./scripts/test-osc8-links.sh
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
DRIVER="$TMP/test_osc8_links.cpp"
BIN="$TMP/test_osc8_links"

cat > "$DRIVER" <<'CPP'
// Every Qt header TerminalDisplay.h pulls in comes first: the define below
// opens TerminalDisplay's private hover state to the checks, and must not
// reach Qt's own classes.
#include <QtWidgets>
#include <QtQuick>
#include <QtQml>
#include <QtNetwork>
#include <cstdio>
#include "History.h"
#include "Screen.h"
#include "ScreenWindow.h"
#include "Session.h"
#include "Vt102Emulation.h"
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
static void same(const char* name, const QString& got, const QString& want, const QString& where = QString()) {
    check(name, got == want, got == want ? where : where + QStringLiteral(" got \"%1\" want \"%2\"").arg(got, want));
}

static const QByteArray BEL = "\x07", ST = "\x1b\\";
static QByteArray mark(const QByteArray& url, const QByteArray& id = {}, const QByteArray& end = ST) {
    return "\x1b]8;" + (id.isEmpty() ? id : "id=" + id) + ";" + url + end;
}
static QByteArray linked(const QByteArray& url, const QByteArray& text, const QByteArray& id = {},
                         const QByteArray& end = ST) {
    return mark(url, id, end) + text + mark({}, {}, end);
}

// A terminal of the given pixel width, its emulator sized to the display.
struct Term {
    Vt102Emulation emu;
    TerminalDisplay td;
    ScreenWindow* win = nullptr;
    QString opened;
    explicit Term(int width = 1200, int height = 600) {
        td.setVTFont(QFontDatabase::systemFont(QFontDatabase::FixedFont));
        // The offscreen platform reports no font as fixed pitch; the app's are.
        td._fixedFont = true;
        td.setWidth(width);
        td.setHeight(height);
        win = emu.createWindow();
        td.setScreenWindow(win);
        td.updateImage();
        emu.setImageSize(td.lines(), td.columns());
        // Connected, so that no link opens outside the test (TerminalDisplay::openLink)
        QObject::connect(&td, &TerminalDisplay::webLinkActivated, &td,
                         [this](const QUrl& url) { opened = url.toString(QUrl::FullyEncoded); });
    }
    void feed(const QByteArray& bytes) {
        emu.receiveData(bytes.constData(), int(bytes.size()));
        win->notifyOutputChanged();
        td.updateImage();
    }
    void show(const QByteArray& bytes) { feed("\x1b[H\x1b[2J" + bytes); }
    // The middle of cell (line, col)
    QPoint at(int line, int col) const {
        return QPoint(td._leftMargin + col * td._fontWidth + td._fontWidth / 2,
                      td._topMargin + line * td._fontHeight + td._fontHeight / 2);
    }
    int type(QPoint p) { return td.hotSpotTypeAt(p.x(), p.y()); }
    int type(int line, int col) { return type(at(line, col)); }
    QString copied(int line, int col) {
        const QPoint p = at(line, col);
        return type(p) == int(Filter::HotSpot::Link) ? td.hotSpotTextAt(p.x(), p.y()) : QString();
    }
    // Only on a link: a file path would open in an editor
    QString click(int line, int col) {
        const QPoint p = at(line, col);
        opened.clear();
        if (type(p) == int(Filter::HotSpot::Link))
            td.activateHotSpotAt(p.x(), p.y(), QStringLiteral("click-action"));
        return opened;
    }
    // What Command-hover underlines, as both paint paths read it
    QString hover(int line, int col) {
        const QPoint p = at(line, col);
        td.updateHoverHotSpot(p.x(), p.y(), true, false);
        const QString drawn = underline();
        td.clearHoverHotSpot();
        return drawn;
    }
    QString underline() const {
        QStringList rows;
        if (td._modifierHighlight && !td._mouseOverHotspotArea.isEmpty()) {
            for (int line = td._hoverStartLine; line <= td._hoverEndLine; ++line) {
                QString row;
                for (const auto& run : td.hoverRunsOnLine(line)) {
                    if (run.second > run.first)
                        row += QStringLiteral("[%1,%2)").arg(run.first).arg(run.second);
                }
                if (!row.isEmpty())
                    rows << QStringLiteral("%1:").arg(line) + row;
            }
        }
        return rows.join(QLatin1Char(' '));
    }
    // The cells of a row that are part of any link
    QString cells(int line) const {
        QString runs;
        int from = -1;
        for (int col = 0; col <= td._usedColumns; ++col) {
            const bool in = col < td._usedColumns && td._image[line * td._columns + col].link != 0;
            if (in && from < 0)
                from = col;
            else if (!in && from >= 0) {
                runs += QStringLiteral("[%1,%2)").arg(from).arg(col);
                from = -1;
            }
        }
        return runs;
    }
    QString row(int line) const { int col; return td.rowText(line, col); }
};

// The rows of a link as a program breaks it: indented by @p indent, @p first
// characters on the first and @p width on each other, the whole address with each.
static QList<QByteArray> broken(const QByteArray& url, int first, int width, int indent, const QByteArray& id) {
    QList<QByteArray> rows;
    for (int at = 0; at < url.size(); at += rows.size() == 1 ? first : width)
        rows << QByteArray(indent, ' ') + linked(url, url.mid(at, rows.isEmpty() ? first : width), id, BEL);
    return rows;
}

static const QByteArray URL = "https://example.com/docs/start?page=1";

static void testOneLink() {
    Term t;
    for (const QByteArray& end : {BEL, ST}) {
        const QString how = end == BEL ? QStringLiteral("BEL") : QStringLiteral("ST");
        t.show("see " + linked(URL, "the docs", {}, end) + " or not");
        same("text_that_is_no_address_is_copied_as_its_address", t.copied(0, 6), QString::fromLatin1(URL), how);
        same("text_that_is_no_address_opens_its_address", t.click(0, 6), QString::fromLatin1(URL), how);
        same("the_text_shows_as_it_is", t.row(0), QStringLiteral("see the docs or not"), how);
        same("only_its_cells_are_of_the_link", t.cells(0), QStringLiteral("[4,12)"), how);
        same("hover_underlines_its_cells", t.hover(0, 6), QStringLiteral("0:[4,12)"), how);
        check("text_beside_it_is_no_link", !t.type(0, 1) && !t.type(0, 14), how);
    }
    // To the pixel: the halves of the cells at its ends
    const int half = t.td._fontWidth / 2;
    check("the_link_is_under_all_of_its_first_and_last_cell",
          t.type(t.at(0, 4) - QPoint(half, 0)) && t.type(t.at(0, 11) + QPoint(half - 1, 0)));
    check("the_link_is_not_under_the_cells_beside_it",
          !t.type(t.at(0, 3) + QPoint(half - 1, 0)) && !t.type(t.at(0, 12) - QPoint(half, 0)));

    const QPoint p = t.at(0, 6);
    t.td.activateHotSpotAt(p.x(), p.y(), QStringLiteral("copy-action"));
    same("copy_puts_the_address_on_the_clipboard", QApplication::clipboard()->text(), QString::fromLatin1(URL));

    t.show(mark(URL) + "\x1b[1;31mred\x1b[0m plain\x1b[m" + mark({}) + "!");
    same("colours_and_their_reset_do_not_end_the_link", t.cells(0), QStringLiteral("[0,9)"));

    t.show(linked(URL, "one") + linked("https://example.com/2", "two"));
    check("two_links_side_by_side_are_two",
          t.copied(0, 2) == QLatin1String(URL) && t.copied(0, 3) == QLatin1String("https://example.com/2")
              && t.hover(0, 2) == QLatin1String("0:[0,3)") && t.hover(0, 3) == QLatin1String("0:[3,6)"));
}

static void testRows() {
    // 319 characters, another address within them, as the link this was made for
    QByteArray url = "https://accounts.example.com/v3/signin/continue?plt=" + QByteArray(150, 'a');
    url += "&continue=https://other.example.org/o/oauth2/auth%3Fclient&flow=" + QByteArray(53, 'b');
    const QString whole = QString::fromLatin1(url);
    const QList<QByteArray> rows = broken(url, 51, 130, 5, "x1");
    const QString all = QStringLiteral("0:[5,56) 1:[5,135) 2:[5,135) 3:[5,13)");
    Term t(1400);
    check("setup_four_rows_of_319_characters", url.size() == 319 && rows.size() == 4 && t.td.columns() >= 140
          && rows[2].lastIndexOf("https://other") > 0);
    t.show(rows.join("\r\n"));
    for (int row = 0; row < 4; ++row) {
        const QString where = QStringLiteral("row %1").arg(row);
        for (int col : {5, 10}) {
            same("each_row_copies_the_whole_address", t.copied(row, col), whole, where);
            same("each_row_opens_the_whole_address", t.click(row, col), whole, where);
            same("each_row_underlines_all_rows", t.hover(row, col), all, where);
        }
        check("the_indent_is_no_link", !t.type(row, 2), where);
    }
    same("the_row_with_another_address_in_it_opens_the_whole", t.click(2, 5 + int(url.indexOf("other.ex")) - 181), whole);

    // Only the last rows are left
    for (int gone = 1; gone <= 3; ++gone) {
        t.feed("\x1b[" + QByteArray::number(gone) + ";1H\x1b[2K");
        const QString where = QStringLiteral("%1 of 4 rows erased").arg(gone);
        for (int row = gone; row < 4; ++row)
            check("the_rows_left_give_the_whole_address", t.copied(row, 6) == whole && t.click(row, 6) == whole, where);
        same("the_rows_left_are_underlined", t.hover(3, 6), all.section(QLatin1Char(' '), gone), where);
    }

    // The first rows in history, then scrolled back to
    Term h(1400);
    h.emu.setHistory(HistoryTypeBuffer(1000));
    h.show(rows.join("\r\n") + "\r\n");
    h.feed(QByteArray("more\r\n").repeated(h.td.lines() - 2));
    same("the_last_row_alone_below_the_history", h.copied(0, 6), whole, h.row(1));
    same("the_last_row_alone_underlined", h.hover(0, 6), QStringLiteral("0:[5,13)"));
    h.feed("more\r\nmore\r\n");
    h.win->setTrackOutput(false);
    h.win->scrollTo(0);
    h.win->notifyOutputChanged();
    h.td.updateImage();
    same("rows_in_history_give_the_whole_address", h.click(1, 20), whole);
    same("rows_in_history_are_underlined", h.hover(1, 20), all);

    // What makes cells one link: the address with the id
    t.show(linked(URL, "here") + " and " + linked(URL, "there") + "\r\nno link\r\n  " + linked(URL, "again"));
    same("one_address_without_id_is_one_link", t.hover(0, 1), QStringLiteral("0:[0,4)[9,14) 2:[2,7)"));
    t.show(linked(URL, "one", "a") + "\r\n" + linked(URL, "two", "b") + "\r\n"
           + linked("https://example.com/2", "three", "a") + "\r\n" + linked(URL, "four", "a"));
    check("another_id_or_another_address_is_another_link",
          t.hover(0, 1) == QLatin1String("0:[0,3) 3:[0,4)") && t.hover(1, 1) == QLatin1String("1:[0,3)")
              && t.hover(2, 1) == QLatin1String("2:[0,5)") && t.copied(2, 1) == QLatin1String("https://example.com/2"));
    t.show("\x1b]8;foo=1:id=a:bar=;" + URL + ST + "one" + mark({}) + " " + linked(URL, "two", "a"));
    same("the_id_is_found_among_other_parameters", t.hover(0, 0), QStringLiteral("0:[0,3)[4,7)"));
}

// The cells a hover at (line, col) changes in the picture of a window
static QString painted(Term& t, QQuickWindow& window, int line, int col) {
    const auto picture = [&] {
        t.td.update();
        QEventLoop loop;
        QTimer::singleShot(50, &loop, &QEventLoop::quit);
        loop.exec();
        return window.grabWindow();
    };
    const QImage before = picture();
    const QPoint p = t.at(line, col);
    t.td.updateHoverHotSpot(p.x(), p.y(), true, false);
    const QImage after = picture();
    t.td.clearHoverHotSpot();
    QSet<QPoint> cells;
    for (int y = 0; y < qMin(before.height(), after.height()); ++y) {
        for (int x = 0; x < before.width(); ++x) {
            if (before.pixel(x, y) != after.pixel(x, y))
                cells.insert({(y - t.td._topMargin) / t.td._fontHeight, (x - t.td._leftMargin) / t.td._fontWidth});
        }
    }
    QStringList all;
    for (QPoint cell : std::as_const(cells))
        all << QStringLiteral("%1.%2").arg(cell.x()).arg(cell.y(), 2, 10, QLatin1Char('0'));
    all.sort();
    return all.join(QLatin1Char(' '));
}

static void testPainted() {
    Term t(900, 400);
    QQuickWindow window;
    window.resize(900, 400);
    t.td.setParentItem(window.contentItem());
    window.show();
    t.show("\x1b[?25l" + linked(URL, "here") + " and " + linked(URL, "there") + "\r\nno link\r\n  " + linked(URL, "again"));
    for (bool gpu : {true, false}) {
        t.td.setLowResolutionFont(!gpu);    // whose text the GPU does not draw
        const QString cells = painted(t, window, 0, 1);
        check(gpu ? "the_gpu_draws_the_line_under_its_cells_only" : "the_painter_draws_the_line_under_its_cells_only",
              t.td._gpuModeActive == gpu
                  && cells == QLatin1String("0.00 0.01 0.02 0.03 0.09 0.10 0.11 0.12 0.13 2.02 2.03 2.04 2.05 2.06"), cells);
    }
    t.td.setParentItem(nullptr);
}

static void testCells() {
    Term t;
    t.show(mark(URL) + "\xe6\x97\xa5\xe6\x9c\xac" "e\xcc\x81" "\xf0\x9f\x87\xab\xf0\x9f\x87\xb7" "\xf0\x9f\x98\x80x" + mark({}) + "y");
    const int end = t.win->cursorPosition().x() - 1;
    same("wide_combined_and_flag_characters_are_whole", t.cells(0), QStringLiteral("[0,%1)").arg(end));

    t.show(linked(URL, "0123456789"));
    t.feed("\x1b[1;3H\x1b[2X");
    same("erased_cells_are_no_link", t.cells(0), QStringLiteral("[0,2)[4,10)"));
    t.feed("\x1b[1;7H\x1b[2@");
    same("inserted_cells_are_no_link", t.cells(0), QStringLiteral("[0,2)[4,6)[8,12)"));
    t.feed("\x1b[1;1HA");
    same("overwritten_cells_are_no_link", t.cells(0), QStringLiteral("[1,2)[4,6)[8,12)"));
    t.feed("\x1b[1;9H\x1b[K");
    same("the_end_of_a_row_erased_is_no_link", t.cells(0), QStringLiteral("[1,2)[4,6)"));
    t.show(mark(URL) + "ab\x1b[4C\x1b[3Xcd\x1b[3;1H\x1b[2K\x1b[L" + mark({}));
    check("cells_erased_or_skipped_while_it_is_open_are_no_link",
          t.cells(0) == QLatin1String("[0,2)[6,8)") && t.cells(2).isEmpty(), t.cells(0));
    t.show(linked(URL, "ab\x1b[3b") + "c");
    same("a_repeated_character_is_part_of_it", t.cells(0), QStringLiteral("[0,5)"));
    // The same text again, with another address: nothing to draw, all to click
    t.show(linked(URL, "same text"));
    t.feed("\x1b[H" + linked("https://example.com/new", "same text"));
    same("the_same_text_drawn_again_has_its_new_address", t.click(0, 3), QStringLiteral("https://example.com/new"));

    // Widths that break and join the rows again: the link stays with its text
    const QByteArray wide = "\xe6\x97\xa5";
    t.emu.setHistory(HistoryTypeBuffer(1000));
    t.show("ab" + linked(URL, "cdef" + wide.repeated(6) + "gh") + "ij");
    Screen* screen = t.win->screen();
    const auto text = [&] {
        QString s;
        QVector<Character> row(screen->getColumns());
        for (int line = 0; line < 8; ++line) {
            screen->getLineStart(row.data(), int(row.size()), line);
            for (const Character& c : std::as_const(row)) {
                if (c.character == ' ')
                    continue;
                const bool in = screen->linkUrl(c.link) == QLatin1String(URL);
                s += c.character == 0 ? QLatin1Char(in ? '+' : '-') : in ? QChar(char16_t(c.character)).toUpper()
                                                                           : QChar(char16_t(c.character));
            }
        }
        return s;
    };
    const QString want = QStringLiteral("abCDEF") + QStringLiteral("日+").repeated(6) + QStringLiteral("GHij");
    same("setup_row_before_the_width_changes", text(), want);
    const int columns = t.td.columns();
    for (int width : {20, 7, 13, columns}) {
        t.emu.setImageSize(t.td.lines(), width);
        same("the_link_keeps_its_text_at_another_width", text(), want, QStringLiteral("%1 columns").arg(width));
    }
}

static void testPriority(const QString& folder) {
    Term t;
    t.show(linked("https://example.com/the/whole/one?x=1", "https://example.com/short"));
    same("it_wins_over_the_address_in_its_text", t.click(0, 4), QStringLiteral("https://example.com/the/whole/one?x=1"));
    // Rows that read as one longer address
    const QByteArray one = "https://example.com/aaaa";
    t.show(linked(one, one) + "\r\n" + linked("https://example.com/b", "/bbbb") + "\r\n");
    check("it_wins_over_an_address_read_from_its_rows",
          t.click(0, 4) == QLatin1String(one) && t.click(1, 2) == QLatin1String("https://example.com/b"),
          t.click(0, 4) + QLatin1Char(' ') + t.click(1, 2));
    t.show(one + "\r\n" + "/bbbb\r\n");
    same("rows_without_links_are_still_read_as_one", t.click(1, 2), QString::fromLatin1(one + "/bbbb"));

    QFile file(folder + QStringLiteral("/notes.txt"));
    (void)file.open(QIODevice::WriteOnly);
    t.td.setFilePathWorkDir(folder);
    t.show("notes.txt " + linked(URL, "notes.txt"));
    const auto path = [&](int col) {
        const QPoint p = t.at(0, col);
        return t.td.resolveFilePathInfoAt(p.x(), p.y()).value(QStringLiteral("path")).toString();
    };
    check("it_wins_over_a_file_its_text_names",
          path(2) == file.fileName() && path(12).isEmpty() && t.click(0, 12) == QLatin1String(URL), path(12));
    same("a_file_beside_it_is_not_underlined", t.hover(0, 12), QStringLiteral("0:[10,19)"));

    // A program that takes the mouse is given each move after the hover
    t.show(linked(URL, "the docs"));
    t.td.setUsesMouse(false);
    const QPoint p = t.at(0, 2);
    t.td.updateHoverHotSpot(p.x(), p.y(), true, false);
    t.td.simulateMouseMove(p.x(), p.y(), Qt::NoButton, Qt::NoButton, Qt::MetaModifier);
    same("the_underline_stays_in_a_program_that_takes_the_mouse", t.underline(), QStringLiteral("0:[0,8)"));
}

// The characters and addresses of a screen, for comparing two
static QString screenOf(Vt102Emulation& emu) {
    Screen* s = emu.primaryScreen();
    QVector<Character> row(s->getColumns());
    QString all;
    for (int line = 0; line < s->getLines(); ++line) {
        s->getLineStart(row.data(), int(row.size()), line);
        for (const Character& c : std::as_const(row))
            all += QString::number(c.character, 16) + QLatin1Char(c.rendition ? '!' : '.') + s->linkUrl(c.link);
    }
    return all;
}

static void testReads() {
    const QByteArray bytes = "a" + linked(URL, "caf\xc3\xa9 \xf0\x9f\x98\x80", "i1", ST) + "b\r\n\x1b[1m"
                             + linked("https://example.com/2", "two", {}, BEL) + "\x1b[0mc" + mark("file:///x") + "d\r\n";
    const auto after = [](const QList<QByteArray>& reads) {
        Vt102Emulation emu;
        emu.setImageSize(6, 40);
        for (const QByteArray& r : reads)
            emu.receiveData(r.constData(), int(r.size()));
        return screenOf(emu);
    };
    const QString want = after({bytes});
    int wrong = 0;
    for (int at = 1; at < bytes.size(); ++at)
        wrong += after({bytes.left(at), bytes.mid(at)}) != want;
    check("a_read_may_end_anywhere", wrong == 0 && want.contains(QLatin1String(URL)),
          QStringLiteral("%1 places").arg(bytes.size() - 1));
    QList<QByteArray> single;
    for (char c : bytes)
        single << QByteArray(1, c);
    same("a_read_may_hold_one_byte", after(single), want);
}

static void testUnended() {
    const QByteArray open = "\x1b]8;;https://example.com/never";
    Term t;
    t.show(linked(URL, "before") + mark(URL) + open + "\r\nnext row");
    check("one_never_ended_costs_no_row_after_it", t.row(1) == QLatin1String("next row") && t.cells(1).isEmpty(), t.row(1));
    t.show(open + "\nnext row");
    check("a_line_feed_alone_ends_it_too", t.row(1) == QLatin1String("next row") && t.cells(1).isEmpty(), t.row(1));
    t.show(mark(URL) + open + "\x1b[1mbold\x1b[0m");
    check("another_sequence_ends_it_and_counts", t.row(0) == QLatin1String("bold") && t.cells(0).isEmpty()
          && t.td._image[0].rendition == RE_BOLD, t.row(0) + t.cells(0));
    t.show(open + "\x18" "after");
    check("a_cancel_ends_it", t.row(0).endsWith(QLatin1String("after")) && t.cells(0).isEmpty(), t.row(0));
    t.show(open + linked(URL, "text") + " more");
    check("the_next_link_is_whole", t.row(0) == QLatin1String("text more") && t.copied(0, 1) == QLatin1String(URL)
          && t.cells(0) == QLatin1String("[0,4)"), t.row(0));
    t.show(mark(URL) + "\x1b]8\x07" "a\x1b]8" + ST + "b" + mark({}));
    check("without_a_semicolon_it_says_nothing", t.row(0) == QLatin1String("ab") && t.cells(0) == QLatin1String("[0,2)"), t.row(0));
    t.show(mark(URL) + "\x1b]8;no-address\x07" "a");
    check("with_one_semicolon_it_is_no_link", t.row(0) == QLatin1String("a") && t.cells(0).isEmpty(), t.row(0));
}

static void testLength() {
    const QByteArray head = "https://example.com/";
    Term t;
    for (int size : {2083, 2084, 2339, 2340, 2341, 5000, 300000}) {
        const QByteArray url = head + QByteArray(size - head.size(), 'x');
        t.show(mark(URL) + linked(url, "text", {}, BEL) + " more");
        const QString where = QStringLiteral("%1 characters").arg(size);
        same("an_address_is_whole_up_to_2083_characters_and_none_past", t.click(0, 1),
             size <= 2083 ? QString::fromLatin1(url) : QString(), where);
        same("its_text_shows_whatever_its_length", t.row(0), QStringLiteral("text more"), where);
    }
    // Long parameters must not cut the address
    for (int size : {100, 250, 260, 3000}) {
        const QByteArray url = head + QByteArray(2083 - head.size(), 'x');
        t.show(linked(url, "text", QByteArray(size, 'i')) + " more");
        const QString got = t.click(0, 1);
        check("with_a_long_id_the_address_is_whole_or_none", (size <= 250 ? got == QLatin1String(url) : got.isEmpty())
              && t.row(0) == QLatin1String("text more"), QStringLiteral("id of %1: %2").arg(size).arg(got.size()));
    }

    // Other sequences are read as before: a title is cut at 250 characters
    QHash<int, QString> titles;
    QObject::connect(&t.emu, &Emulation::titleChanged, &t.td, [&](int what, const QString& text) { titles[what] = text; });
    t.show("\x1b]0;" + QByteArray(400, 't') + "\x07\x1b]2;a\x01 b;c" + ST + "\x1b]88;https://example.com/" + ST
           + "\x1b]8;;" + head + QByteArray(400, 'x') + "\x07text");
    QEventLoop loop;
    QTimer::singleShot(200, &loop, &QEventLoop::quit);
    loop.exec();
    check("other_sequences_are_read_as_before", titles.value(0) == QString(250, QLatin1Char('t'))
          && titles.value(2) == QLatin1String("a b;c") && titles.value(88) == QLatin1String("https://example.com/")
          && !titles.contains(8) && t.row(0) == QLatin1String("text"),
          QStringLiteral("title of %1 characters, \"%2\"").arg(titles.value(0).size()).arg(titles.value(2)));
}

static void testRefused() {
    Term t;
    QList<QByteArray> urls = {
        "file:///etc/passwd", "ftp://example.com/", "javascript:alert(1)", "mailto:a@example.com", "vscode://file/x",
        "x-apple.systempreferences:com.apple.preference", "data:text/html,x", "example.com/x", "//example.com/x", "/x",
        "https://", "https:///x", "https:example.com", "http:/example.com", " https://example.com/", "https://exa mple.com/",
        "https://example.com/a b", "https://example.com/%zz", "https://example.com/100%", "https://example.com:99999/",
        "https://example.com:x/", "https://example.com\\@other.example/", "https://example.com/\"x\"", "https://example.com/<x>",
        "https://[::1", "https://ex%61mple.com/", "https://example..com/",
        "https://ex\xc3\xa4mple.com/", "https://example.com/caf\xc3\xa9", "https://example.com/?q=\xe2\x80\xae", "https://example.com/#\xc2\x85"};
    // Every control character that does not end the sequence, and DEL, in each part
    for (int c = 0; c < 128; ++c) {
        if ((c < 32 && c != 7 && c != 27 && !(c >= 10 && c <= 13) && c != 24 && c != 26) || c == 127) {
            for (QByteArray url : {"htt?ps://example.com/", "https://exam?ple.com/", "https://example.com/a?b",
                                   "https://example.com/&a?b", "https://example.com/#a?b"})
                urls << url.replace('?', char(c));
        }
    }
    int wrong = 0;
    for (const QByteArray& url : std::as_const(urls)) {
        t.show(mark(URL) + linked(url, "text") + " more");
        const bool ok = t.cells(0).isEmpty() && t.row(0) == QLatin1String("text more") && t.type(0, 1) == 0;
        wrong += !ok;
        if (!ok)
            check("refused_address", false, QString::fromLatin1(url.toPercentEncoding()) + QLatin1Char(' ') + t.cells(0) + t.row(0));
    }
    check("an_address_that_is_not_of_a_web_page_or_not_valid_is_no_link", wrong == 0, QStringLiteral("%1 of them").arg(urls.size()));
    for (const QByteArray& url : {QByteArray("http://example.com"), QByteArray("https://example.com:8443/a?b=c&d=%20#e"),
                                  QByteArray("https://user@example.com/~x/(a)'b'!*,;$[1]"), QByteArray("https://[::1]:8080/")}) {
        t.show(linked(url, "text"));
        same("a_valid_address_is_taken_as_it_is", t.copied(0, 1), QString::fromLatin1(url));
    }
    t.show(linked("HTTPS://Example.com/A", "text"));
    same("the_scheme_is_given_in_lower_case", t.copied(0, 1), QStringLiteral("https://Example.com/A"));
}

static void testMisleading() {
    const QByteArray bad = "https://evil.example/login?to=https://bank.example/login";
    const QString evil = QString::fromLatin1(bad), bank = QStringLiteral("https://bank.example/login");
    Term t;
    t.show(linked(bad, "Open https://bank.example/login now"));
    same("text_with_another_address_opens_the_one_it_shows", t.click(0, 12), bank);
    same("text_with_another_address_copies_the_one_it_shows", t.copied(0, 12), bank);
    same("text_with_another_address_underlines_the_one_it_shows", t.hover(0, 12), QStringLiteral("0:[5,31)"));
    check("the_words_around_that_address_are_no_link", !t.type(0, 1) && !t.type(0, 33));
    const QList<QPair<QByteArray, QPair<int, int>>> tricks = {  // what shows, and the cell clicked on
        {linked(bad, "WWW.bank.example"), {0, 5}},
        {linked(bad, "(http://bank.example)"), {0, 5}},
        {linked(bad, "Login:https://bank.example/"), {0, 8}},
        {linked("https://bank.example.evil.example/", "https://bank.example"), {0, 5}},
        {linked("https://bank.example@evil.example/", "https://bank.example"), {0, 5}},
        {linked(bad, "h", "a") + linked(bad, "ttps://bank.example/login", "b"), {0, 5}},
        {"h" + linked(bad, "ttps://bank.example/login"), {0, 5}},
        {linked(bad, "https://ban") + "k.example/login", {0, 5}},
        {linked(bad, "Sign in at") + "\r\n" + linked(bad, "https://bank.example/login"), {1, 5}},
        {linked(bad, "=") + "\r\n" + linked(bad, "https://bank.example/login"), {1, 5}},
        {linked(bad, "go= https://bank.example/login"), {0, 12}},
        {linked(bad, "go=") + " " + linked(bad, "https://bank.example/login"), {0, 12}},
        {linked(bad, "\xe6\x97\xa5https://bank.example/login"), {0, 12}},
    };
    for (int i = 0; i < tricks.size(); ++i) {
        t.show(tricks[i].first);
        const QString got = t.click(tricks[i].second.first, tricks[i].second.second);
        check("an_address_one_reads_is_never_another_hosts", !got.startsWith(QLatin1String("https://evil"))
              && !got.contains(QLatin1String("evil.example")), QStringLiteral("%1: %2").arg(i).arg(got));
    }
    for (const QByteArray& text : {QByteArray("https://evil.example/x"), QByteArray("docs"), QByteArray("notes.txt"),
                                   QByteArray("see (http://EVIL.example).")}) {
        t.show(linked(bad, text));
        same("text_of_the_same_host_or_of_none_opens_the_link", t.click(0, 5 < text.size() ? 5 : 1), evil, QString::fromLatin1(text));
    }
    // Broken right before an address that is part of it: told by its start, if that shows
    t.show(broken(bad, int(bad.indexOf("https://bank")), 60, 2, {}).join("\r\n"));
    check("a_row_that_begins_with_a_piece_of_the_address_is_of_the_link",
          t.click(0, 5) == evil && t.click(1, 5) == evil && t.hover(1, 5) == QLatin1String("0:[2,32) 1:[2,28)"),
          t.click(1, 5) + t.hover(1, 5));
    t.feed("\x1b[1;1H\x1b[2K");
    same("and_without_its_start_opens_what_it_shows", t.click(1, 5), bank);
}

static void testLeftOpen() {
    const QList<QPair<const char*, QByteArray>> ends = {
        {"a_reset_ends_a_link", "\x1b" "c"},
        {"a_soft_reset_ends_a_link", "\x1b[!p"},
        {"a_shell_prompt_ends_a_link", "\x1b[?2004h"},
        {"the_alternate_screen_ends_a_link", "\x1b[?1049h"},
        {"back_from_the_alternate_screen_it_has_ended", "\x1b[?1049h\x1b[?1049l"},
        {"a_link_of_the_alternate_screen_ends_with_it", "\x1b[?1049h" + mark(URL) + "\x1b[?1049l"},
        {"and_is_not_open_there_the_next_time", "\x1b[?1049h" + mark(URL) + "\x1b[?1049l\x1b[?1049h"},
    };
    for (const auto& [name, bytes] : ends) {
        Term t;
        t.show(mark(URL) + "open");
        const bool was = t.cells(0) == QLatin1String("[0,4)");
        t.feed(bytes + "\x1b[2;1Hafter");
        check(name, was && t.row(1) == QLatin1String("after") && t.cells(1).isEmpty(), t.row(1) + t.cells(1));
    }
    Term t;
    t.show(mark(URL) + "open");
    t.emu.reset();
    t.feed("after");
    check("a_reset_by_the_app_ends_a_link", t.cells(0).isEmpty() && t.row(0) == QLatin1String("after"));

    // A link may go on over lines, but not over all that follows
    t.emu.setHistory(HistoryTypeBuffer(1000));
    t.show(mark(URL) + QByteArray("row\r\n").repeated(200));
    Screen* s = t.win->screen();
    QVector<Character> row(s->getColumns());
    int rows = 0, last = -1;
    for (int line = 0; line < 200; ++line) {
        s->getLineStart(row.data(), int(row.size()), line);
        if (row[0].link) { ++rows; last = line; }
    }
    check("a_link_left_open_ends_after_64_line_feeds", rows == 64 && last == 63, QStringLiteral("%1 rows").arg(rows));
    t.show(linked(URL, "one\r\ntwo"));
    same("a_link_over_two_lines_is_one", t.hover(1, 1), QStringLiteral("0:[0,3) 1:[0,3)"));
}

static void testNumbers() {
    LinkTable links;
    const auto url = [](int i) { return QStringLiteral("https://example.com/%1").arg(i); };
    const quint16 first = links.number(url(0), QString());
    check("the_same_link_has_the_same_number", first == 1 && links.number(url(0), QString()) == 1
          && links.number(url(0), QStringLiteral("a")) == 2 && links.number(url(0), QStringLiteral("a")) == 2);
    check("number_0_is_no_link", links.url(0).isEmpty() && links.url(3).isEmpty());
    // A program that makes up an id each time it draws the same link
    for (int i = 0; i < 100000; ++i)
        links.number(url(1), QString::number(i));
    const quint16 fresh = links.number(url(2), QStringLiteral("x"));
    check("ids_made_up_each_time_use_up_half_of_the_numbers", fresh > 0x8000 && fresh < 0x8010, QString::number(fresh));
    int given = fresh;
    for (int i = 3; i < 70000; ++i) {
        const quint16 n = links.number(url(i), QString());
        if (n)
            ++given;
        if (n && n != given)
            check("numbers_are_given_in_order", false, QString::number(n));
    }
    check("each_number_is_given_once_and_then_none", given == 0xffff && !links.number(url(80000), QString()),
          QString::number(given));
    check("links_from_before_keep_their_address", links.url(1) == url(0) && links.url(fresh) == url(2)
          && links.url(0xffff) == url(0xffff - fresh + 2) && links.number(url(5), QString()) == fresh + 3);

    LinkTable large;
    int count = 0;
    for (int i = 0; i < 20000; ++i)
        count += large.number(QStringLiteral("https://example.com/") + QString::number(i).rightJustified(2063, QLatin1Char('x')), QString()) != 0;
    check("long_addresses_do_not_fill_the_memory", count == (16 << 20) / 2083, QStringLiteral("%1 kept").arg(count));

    // With no number left a link's text is plain text
    Term t;
    QByteArray many;
    for (int i = 0; i < 65600; ++i)
        many += mark("https://example.com/" + QByteArray::number(i));
    t.show(many + "late" + mark({}) + "\r\n" + linked("https://example.com/7", "early"));
    check("a_link_past_the_last_number_is_plain_text", !t.type(0, 1) && t.row(0) == QLatin1String("late")
          && t.copied(1, 1) == QLatin1String("https://example.com/7"));
}

static void testSavedAndSent() {
    // No shell is started: a session that only holds what it is fed
    const auto captured = [](const QByteArray& bytes, TerminalDisplay& td, Session& s) {
        td.setVTFont(QFontDatabase::systemFont(QFontDatabase::FixedFont));
        td.setWidth(900);
        td.setHeight(300);
        s.addView(&td);
        s.setHistoryType(HistoryTypeBuffer(1000));
        s.emulation()->setImageSize(td.lines(), td.columns());
        s.emulation()->receiveData(bytes.constData(), int(bytes.size()));
        return QList<QByteArray>{s.captureRenderedScrollbackForPersist(), s.captureRenderedScrollback(),
                                 s.captureAppendedRows(5)};
    };
    QByteArray with, without;
    for (int i = 0; i < 60; ++i) {
        const QByteArray text = "\x1b[3" + QByteArray::number(i % 8) + "mrow " + QByteArray::number(i) + " \xe6\x97\xa5";
        with += linked(URL + QByteArray::number(i), text) + "\r\n";
        without += text + "\r\n";
    }
    TerminalDisplay td1, td2;
    Session s1(false), s2(false);
    const QList<QByteArray> a = captured(with, td1, s1), b = captured(without, td2, s2);
    check("what_is_saved_and_sent_is_the_same_as_without_links", a == b && a[0].size() > 1000 && a[2].size() > 1000,
          QStringLiteral("%1, %2 and %3 bytes").arg(a[0].size()).arg(a[1].size()).arg(a[2].size()));
    const auto rowsOf = [](Session& s) {    // in history, with text and with a link
        Screen* screen = s.emulation()->primaryScreen();
        QVector<Character> row(screen->getColumns());
        QPair<int, int> rows;
        for (int line = 0; line < screen->getHistLines(); ++line) {
            screen->getLineStart(row.data(), int(row.size()), line);
            rows.first += row[0].character != ' ';
            rows.second += row[0].link != 0;
        }
        return rows;
    };
    const auto [text, links] = rowsOf(s1);
    check("history_itself_keeps_them", text > 20 && links == text, QStringLiteral("%1 of %2 rows").arg(links).arg(text));
    s2.feedRenderedScrollback(a[0].mid(a[0].size() - a[1].size()));
    const auto [restoredText, restoredLinks] = rowsOf(s2);
    check("rows_read_back_have_their_text_and_no_links", restoredText == 2 * text && restoredLinks == 0,
          QStringLiteral("%1 rows").arg(restoredText));
}

static void hoverTime() {
    Term t(1400, 1000);
    QByteArray rows;
    for (int i = 0; i < t.td.lines() - 1; ++i) {
        const QByteArray url = "https://example.com/" + QByteArray::number(i / 4) + "/" + QByteArray(300, 'x');
        rows += linked(url, QByteArray(130, 'x'), QByteArray::number(i / 4)) + "\r\n";
    }
    t.show(rows);
    int moves = 0;
    QElapsedTimer clock;
    clock.start();
    for (int line = 0; line < t.td.lines() - 1; ++line) {
        for (int col = 0; col < 130; col += 2, ++moves) {
            const QPoint p = t.at(line, col);
            t.td.updateHoverHotSpot(p.x(), p.y(), true, false);
        }
    }
    std::printf("[INFO] hover over %d cells of links on %d rows: %.1f us a move\n", moves, t.td.lines() - 1,
                double(clock.nsecsElapsed()) / moves / 1000.0);
}

int main(int argc, char** argv) {
    qputenv("QT_QPA_PLATFORM", "offscreen");
    QQuickWindow::setGraphicsApi(QSGRendererInterface::Software);
    QTemporaryDir folder;
    // The GPU draws the text when the home folder has this file (gpuTextEnabled)
    qputenv("HOME", folder.path().toUtf8());
    QFile gpu(folder.path() + QStringLiteral("/.crt-plus-gputext"));
    (void)gpu.open(QIODevice::WriteOnly);
    QApplication app(argc, argv);
    testOneLink();
    testRows();
    testPainted();
    testCells();
    testPriority(folder.path());
    testReads();
    testUnended();
    testLength();
    testRefused();
    testMisleading();
    testLeftOpen();
    testNumbers();
    testSavedAndSent();
    hoverTime();
    std::printf("\n%s (%d failure%s)\n", g_fail ? "FAILURES" : "ALL PASS", g_fail, g_fail == 1 ? "" : "s");
    return g_fail ? 1 : 0;
}
CPP

INCS=(-I"$LIB/lib" -I"$LIB/../shared" -F"$QT_LIBS" -I"$QT_PREFIX/include")
for f in QtCore QtGui QtWidgets QtQuick QtQml QtNetwork QtOpenGL QtQmlIntegration; do
    [ -d "$QT_LIBS/$f.framework/Headers" ] && INCS+=(-I"$QT_LIBS/$f.framework/Headers")
done
[ -d "$QT_PREFIX/include/QtQmlIntegration" ] && INCS+=(-I"$QT_PREFIX/include/QtQmlIntegration")

echo "==> Compiling OSC 8 link test"
c++ -std=gnu++17 -stdlib=libc++ -Wno-error=implicit-function-declaration -Wno-deprecated-declarations \
    -O2 "${INCS[@]}" -o "$BIN" "$DRIVER" -L"$LIB/QMLTermWidget" -lqmltermwidget \
    -framework QtCore -framework QtGui -framework QtWidgets -framework QtQuick -framework QtQml

echo "==> Running tests"
DYLD_LIBRARY_PATH="$LIB/QMLTermWidget" DYLD_FRAMEWORK_PATH="$QT_LIBS" "$BIN" 2>&1 \
    | grep -v -e '^qt\.' -e 'variable-width font' -e 'propagateSizeHints'
exit "${PIPESTATUS[0]}"
