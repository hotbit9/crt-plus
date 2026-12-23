#!/usr/bin/env bash
# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com -- hotbit9 on GitHub
#
# Compile + run the app's auto-answer as it runs in a tab: the real KSession
# (KSession::runAutoAnswerScan, from the plugin's objects) on a local PTY, with a
# stand-in for Claude Code in it. The stand-in is a program named "claude", the
# name KSession reads in the foreground; it draws Claude Code's permission boxes
# (the MacBook Pro's of 2026-12-15, as scripts/test-appaa-detector.sh lays them
# out), with the cursor on the pointed option as Claude Code parks it, and
# writes down when each Enter reached it. It pins:
#   * one box is answered once it has been up for kAutoAnswerFirstMs (300 ms);
#   * a box drawn in the place of another not answered yet waits its own
#     300 ms: the wait is that box's, not the one before it's.
# And what the Chat View reads to keep its keys out of a question
# (KSession::questionOnScreen): a box with the cursor on it, or under it past
# blank rows, is one; a numbered prompt sent earlier, shown over its reply
# with the input box and the cursor under them, is none. And the question as
# the Chat View's card shows it (KSession::questionAsked): its options, the
# one pointed at, what is set over them and the key hints under them, for
# Claude Code's, Antigravity's, Codex's and Copilot CLI's.
# And a tab never told that its session is the daemon's (persistentSession) is
# not, whatever the memory it was made in held before.
#
# No daemon can be reached: the test links a copy of the plugin of its own,
# built as the Dashboard's harness builds one (scripts/move-tab/harness.mk), with
# a DaemonClient.cpp whose socket is the one MOVETAB_SOCKET names, which is left
# unset; it does not run when that copy or the test holds the daemon's socket
# name; it runs in a sandbox that refuses every connection to a Unix socket;
# and a tab that tries to reach a daemon fails it. HOME is a temporary folder,
# which takes the audit log's lines.
#
# Builds from the plugin's objects: build it first (make -C qmltermwidget).
# Usage: ./scripts/test-appaa-ksession.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
LIB="$SCRIPT_DIR/../qmltermwidget"
[ -f "$LIB/ksession.o" ] || { echo "error: the plugin's objects are missing: build it first (make -C qmltermwidget)" >&2; exit 1; }

QT_LIBS="$(qmake6 -query QT_INSTALL_LIBS 2>/dev/null || true)"
[ -z "$QT_LIBS" ] && QT_LIBS="/opt/homebrew/lib"
QT_PREFIX="$(qmake6 -query QT_INSTALL_PREFIX 2>/dev/null || echo /opt/homebrew)"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
PLUGIN="$TMP/imports/QMLTermWidget/libqmltermwidget.dylib"
DRIVER="$TMP/test_appaa_ksession.cpp"
BIN="$TMP/test_appaa_ksession"
STANDIN_SRC="$TMP/claude.c"
STANDIN="$TMP/claude"

# The boxes, a row a line. The cursor waits on the row of "❯ 1. Yes": 5 in the
# first, 7 in the second (counting from 0).
cat > "$TMP/bash-box.txt" <<'BOX'
 Bash command · from the bob-ios-engineer agent

   cp notes/a.txt notes/b.txt

 Do you want to proceed?
 ❯ 1. Yes
   2. Yes, and don't ask again for: cp *
   3. Yes, and switch to auto mode
   4. No

 tab to amend · ctrl+x ctrl+k twice to stop background agents · esc to cancel
BOX
cat > "$TMP/variable-box.txt" <<'BOX'
 Bash command

   cp "$SRC" notes/b.txt

 A variable in this command can't be checked before it runs

 Do you want to proceed?
 ❯ 1. Yes
   2. Yes, and switch to auto mode
   3. No

 tab to amend · ctrl+x ctrl+k twice to stop background agents · esc to cancel
BOX

# A prompt sent earlier, a numbered list, over its reply and the input box, the
# cursor waiting in that box (row 8), as Claude Code shows them (read from a
# live tab, the prompt and the reply put in).
cat > "$TMP/prompt-sent.txt" <<'BOX'
❯ 1. Fix the tests
  2. Add one for the empty feed

⏺ Done: both are in.

✻ Baked for 1m 17s

────────────────────────────────────────────────────────────────
❯ 
────────────────────────────────────────────────────────────────
  ⏵⏵ auto mode on (shift+tab to cycle)
BOX

# Antigravity's question, from its choice UI, under the prompt that asked for
# it (rows 9-17 as read from a live tab, agy 1.6.1). It leaves the cursor where
# its last redraw ended: on the status row (17) as the list first shows, and on
# the second option's row (12) once the pointer has moved, there still with the
# pointer back on the first. The second screen is the first with the pointer on
# Green.
cat > "$TMP/agy-question.txt" <<'BOX'
────────────────────────────────────────────────────────────
> Ask me a multiple-choice question with 3 options (Red, Green, Blue),
  then wait for my pick.






Question 1/1: Which color do you pick?

> 1. Red
  2. Green
  3. Blue
  4. Write-in...

  ↑/↓ Navigate · enter Select · esc Skip
esc to cancel   …auto · Gemini Helium · high · ⚑ 1 needs you · alt+[ agents
BOX
sed -e 's/^> 1\. Red$/  1. Red/' -e 's/^  2\. Green$/> 2. Green/' "$TMP/agy-question.txt" > "$TMP/agy-question-moved.txt"
# Antigravity at rest after a numbered prompt sent earlier, the cursor in its
# input box (row 6), as a live tab shows it.
cat > "$TMP/agy-prompt-sent.txt" <<'BOX'
> 1. Fix the tests
  2. Add one for the empty feed

  Done: both are in.

──────────────────────────────────────────────────────────────
> 
──────────────────────────────────────────────────────────────
? for shortcuts                                    auto · Gemini Helium · high
BOX

# Codex's leave to run an MCP tool, its options with a second column, one
# wrapping onto a second row (read from a live tab, codex-cli 0.156). The
# cursor's row in it was not read: here on the pointed option (row 9).
cat > "$TMP/codex-mcp.txt" <<'BOX'
⚠ Heads up, you have less than 10% of your 5h limit left. Run /status for a
  breakdown.


  Field 1/1
  Allow the crt-plus MCP server to run tool "report"?

  text: inbox test: 34 qml files

  › 1. Allow                   Run the tool and continue.
    2. Allow for this session  Run the tool and remember this choice for this
                               session.
    3. Always allow            Run the tool and remember this choice for
                               future tool calls.
    4. Cancel                  Cancel this tool call
  enter to submit | esc to cancel
BOX
# Copilot CLI's leave to run a command, in its box with a box around the
# command and a rule under its title, as read from a live tab (Copilot CLI
# 1.0.85), made narrower to fit the test's 80 columns. Its cursor's row was
# not read either: on the box's last row (14), or on the pointed option (9).
cat > "$TMP/copilot-command.txt" <<'BOX'
╭──────────────────────────────────────────────────────────────────────╮
│ Inspect current folder                                               │
│ ──────────────────────────────────────────────────────────────────── │
│ ╭──────────────────────────────────────────────────────────────────╮ │
│ │ pwd && ls -la                                                    │ │
│ ╰──────────────────────────────────────────────────────────────────╯ │
│                                                                      │
│ Do you want to run this command?                                     │
│                                                                      │
│ ❯ 1. Yes                                                             │
│   2. Yes, and don't ask again for `ls` in this directory             │
│   3. No, and tell Copilot what to do differently (Esc to stop)       │
│                                                                      │
│ ↑/↓ to navigate · enter to select · esc to cancel                    │
╰──────────────────────────────────────────────────────────────────────╯
BOX
# Antigravity's leave to call an MCP tool (read from a live tab, agy 1.2.5).
# The cursor as on its question as that was measured: on its status row (13).
cat > "$TMP/agy-mcp.txt" <<'BOX'
● crt-plus/report({"text":"antigravity mcp check: report wo...) (ctrl+o to
expand)

MCP
────────────────────────────────────────────────────────────────────────────────

crt-plus/report

Allow calling this tool?
> 1. Yes, allow tool call
  2. Yes, and always allow tool 'crt-plus/report' in this conversation
  3. No, deny tool call

  ↑/↓ Navigate · tab Amend
esc to cancel                                            Gemini 3.8 Flash · high
BOX

cat > "$STANDIN_SRC" <<'C'
// The stand-in for Claude Code. Arguments: the file to write to, then for each
// screen the milliseconds after the first one it is drawn at, the file of its
// rows and the row the cursor waits on. It writes "screen <i> <ms>" as each one
// is drawn and "enter <ms>" for each Enter, the milliseconds counted from the
// first screen. After the first Enter it draws the box gone, as Claude Code
// does once it has the answer, and takes keys for 400 ms more; with none in
// 3 s (or the milliseconds of a first argument "--wait=<ms>") it ends.
#include <fcntl.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>

static long long nowMs(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1000LL + t.tv_nsec / 1000000;
}

static void put(const char *s) {
    size_t n = strlen(s);
    while (n > 0) {
        ssize_t w = write(1, s, n);
        if (w <= 0) return;
        s += w; n -= (size_t)w;
    }
}

static void draw(const char *path, int cursorRow) {
    char rows[8192];
    FILE *f = fopen(path, "r");
    if (!f) exit(3);
    size_t n = fread(rows, 1, sizeof rows - 1, f);
    fclose(f);
    while (n > 0 && rows[n - 1] == '\n') --n;
    rows[n] = 0;
    // One write for the whole screen, so no scan can see half of it.
    static char out[16384];
    int len = snprintf(out, sizeof out, "\033[H\033[2J%s\033[%d;2H", rows, cursorRow + 1);
    if (len > 0) put(out);
}

int main(int argc, char **argv) {
    long long wait = 3000;
    if (argc > 1 && strncmp(argv[1], "--wait=", 7) == 0) {
        wait = atoll(argv[1] + 7);
        --argc;
        ++argv;
    }
    if (argc < 5 || (argc - 2) % 3 != 0) return 2;
    FILE *log = fopen(argv[1], "w");
    if (!log) return 2;
    setvbuf(log, NULL, _IONBF, 0);

    // Keys as they come: Enter is read as the "\r" it was sent as.
    struct termios t;
    if (tcgetattr(0, &t) == 0) {
        t.c_lflag &= ~(ICANON | ECHO | ISIG | IEXTEN);
        t.c_iflag &= ~(ICRNL | IXON);
        t.c_cc[VMIN] = 0;
        t.c_cc[VTIME] = 0;
        tcsetattr(0, TCSANOW, &t);
    }

    const int screens = (argc - 2) / 3;
    const long long start = nowMs();
    int next = 0, enters = 0;
    long long until = -1;
    for (;;) {
        const long long now = nowMs() - start;
        while (next < screens && enters == 0 && atoi(argv[2 + next * 3]) <= now) {
            draw(argv[3 + next * 3], atoi(argv[4 + next * 3]));
            fprintf(log, "screen %d %lld\n", next, nowMs() - start);
            ++next;
        }
        if (enters == 0 && now > wait) break;
        if (until >= 0 && now > until) break;
        struct pollfd p = { 0, POLLIN, 0 };
        if (poll(&p, 1, 5) > 0) {
            char buf[64];
            ssize_t got = read(0, buf, sizeof buf);
            for (ssize_t i = 0; i < got; ++i) {
                if (buf[i] != '\r') continue;
                fprintf(log, "enter %lld\n", nowMs() - start);
                if (++enters == 1) {
                    put("\033[H\033[2J \xe2\x8f\xba Bash(cp notes/a.txt notes/b.txt)\r\n"
                        "   \xe2\x8e\xbf  (No output)\r\n\r\n > ");
                    until = nowMs() - start + 400;
                }
            }
        }
    }
    fclose(log);
    return 0;
}
C

cat > "$DRIVER" <<'CPP'
#include <QtCore>
#include <functional>
#include <QtGui>
#include <QtWidgets>
#include <cstdio>
#include <cstring>
#include <new>
#include "ksession.h"
#include "AutoAnswerDetector.h"

static int g_fail = 0;
static void check(const char *name, bool ok, const QString &detail) {
    std::printf("[%s] %s: %s\n", ok ? "PASS" : "FAIL", name, qPrintable(detail));
    g_fail += !ok;
}

// What the daemon's client and a daemon session's PTY said: a tab tried to
// reach a daemon. Every case fails on any of it.
static QStringList g_daemonWords;
static QtMessageHandler g_handler = nullptr;
static void onMessage(QtMsgType type, const QMessageLogContext &context, const QString &text) {
    if (text.contains(QLatin1String("DaemonClient")) || text.contains(QLatin1String("PersistentPty"))
            || text.contains(QLatin1String("daemon"), Qt::CaseInsensitive))
        g_daemonWords << text;
    if (g_handler) g_handler(type, context, text);
}

// `tab`, with auto-answer on unless `answers` is false, runs `program` with
// `args` until it ends.
static void runIn(KSession &tab, const QString &program, const QStringList &args, bool answers = true) {
    QEventLoop loop;
    QObject::connect(&tab, &KSession::finished, &loop, &QEventLoop::quit);
    QTimer::singleShot(8000, &loop, &QEventLoop::quit);
    tab.setShellProgram(program);
    tab.setArgs(args);
    tab.setAutoAnswerEnabled(answers);
    tab.startShellProgram();
    loop.exec();
}

// Whether a tab with auto-answer off reads a question (questionOnScreen) 700 ms
// after the stand-in drew `screen` with the cursor on row `cursorRow`; "tried a
// daemon" fails the case whatever it read.
static QString askedOn(const QString &standin, const QString &dir, const QString &screen, int cursorRow) {
    g_daemonWords.clear();
    bool asked = false;
    {
        KSession tab;
        QTimer::singleShot(700, &tab, [&]() { asked = tab.questionOnScreen(); });
        runIn(tab, standin, {dir + QStringLiteral("/standin.log"), QStringLiteral("0"), screen,
                             QString::number(cursorRow)}, false);
    }
    if (!g_daemonWords.isEmpty())
        return QStringLiteral("tried a daemon: ") + g_daemonWords.join(QStringLiteral(" | "));
    return asked ? QStringLiteral("a question") : QStringLiteral("none");
}

// The question a tab with auto-answer off reads (questionAsked) 700 ms after
// the stand-in drew `screen` with the cursor on row `cursorRow`, in a line:
// "none", or the option pointed at, the options, what is over them and the
// key hints, a row break in them shown as "/".
static QString questionOn(const QString &standin, const QString &dir, const QString &screen, int cursorRow) {
    g_daemonWords.clear();
    QVariantMap q;
    {
        KSession tab;
        QTimer::singleShot(700, &tab, [&]() { q = tab.questionAsked(); });
        runIn(tab, standin, {dir + QStringLiteral("/standin.log"), QStringLiteral("0"), screen,
                             QString::number(cursorRow)}, false);
    }
    if (!g_daemonWords.isEmpty())
        return QStringLiteral("tried a daemon: ") + g_daemonWords.join(QStringLiteral(" | "));
    if (q.isEmpty())
        return QStringLiteral("none");
    QStringList labels;
    for (const QVariant &option : q.value(QStringLiteral("options")).toList())
        labels << option.toMap().value(QStringLiteral("label")).toString();
    const auto rows = [](const QString &s) { return QString(s).replace(QLatin1Char('\n'), QLatin1Char('/')); };
    return QStringLiteral("pointed %1; options %2; over: %3; hints: %4")
        .arg(q.value(QStringLiteral("pointed")).toInt())
        .arg(labels.join(QStringLiteral(" | ")), rows(q.value(QStringLiteral("text")).toString()),
             rows(q.value(QStringLiteral("hints")).toString()));
}

// A real screen of scripts/question-screens: its rows, and the cursor's row
// counted from 0 (the file's last line gives it from 1).
static bool screenFile(const QString &path, QStringList &rows, int &cursorRow) {
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text))
        return false;
    rows = QString::fromUtf8(f.readAll()).split(QLatin1Char('\n'));
    while (!rows.isEmpty() && rows.last().isEmpty())
        rows.removeLast();
    static const QRegularExpression kCursor(QStringLiteral("^Cursor: row (\\d+), column (\\d+)$"));
    const QRegularExpressionMatch m = kCursor.match(rows.isEmpty() ? QString() : rows.last());
    if (!m.hasMatch())
        return false;
    rows.removeLast();
    cursorRow = m.captured(1).toInt() - 1;
    // The screen's blank rows at its end, as the terminal has them.
    while (rows.size() <= cursorRow)
        rows << QString();
    return true;
}

// questionAsked's map in a line: "none", "closed <n>", "a menu", "a
// question, no list", or the option pointed at, the options' titles (a note in brackets, a box
// ticked [x] or not [ ]), what is over them and the key hints, a row break
// shown as "/".
static QString askedLine(const QVariantMap &q) {
    if (q.isEmpty())
        return QStringLiteral("none");
    if (q.contains(QStringLiteral("closed")))
        return QStringLiteral("closed %1").arg(q.value(QStringLiteral("closed")).toInt());
    if (q.value(QStringLiteral("menu")).toBool())
        return QStringLiteral("a menu");
    if (!q.contains(QStringLiteral("options")))
        return QStringLiteral("a question, no list");
    QStringList options;
    for (const QVariant &v : q.value(QStringLiteral("options")).toList()) {
        const QVariantMap o = v.toMap();
        QString line = o.value(QStringLiteral("title")).toString();
        if (o.contains(QStringLiteral("checked")))
            line.prepend(o.value(QStringLiteral("checked")).toBool() ? QStringLiteral("[x] ") : QStringLiteral("[ ] "));
        if (!o.value(QStringLiteral("note")).toString().isEmpty())
            line += QStringLiteral(" (") + o.value(QStringLiteral("note")).toString() + QStringLiteral(")");
        options << line;
    }
    const auto rows = [](const QString &s) { return QString(s).replace(QLatin1Char('\n'), QLatin1Char('/')); };
    return QStringLiteral("pointed %1; options %2; over: %3; hints: %4")
        .arg(q.value(QStringLiteral("pointed")).toInt())
        .arg(options.join(QStringLiteral(" | ")), rows(q.value(QStringLiteral("text")).toString()),
             rows(q.value(QStringLiteral("hints")).toString()));
}

struct Run { QVector<qint64> screens, enters; QStringList daemonWords; };

// One tab, the stand-in run in it with `args` after the log file's name;
// `during`, given, called with the tab and the log's path once it runs.
static Run runTab(const QString &standin, const QString &dir, const QStringList &args,
                  const std::function<void(KSession &, const QString &)> &during = {},
                  const QStringList &first = {}) {
    const QString log = dir + QStringLiteral("/standin.log");
    QFile::remove(log);
    g_daemonWords.clear();
    {
        KSession tab;
        if (during)
            QTimer::singleShot(0, &tab, [&]() { during(tab, log); });
        runIn(tab, standin, first + QStringList(log) + args);
    }
    Run run;
    run.daemonWords = g_daemonWords;
    QFile f(log);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text))
        return run;
    for (const QByteArray &line : f.readAll().split('\n')) {
        const QList<QByteArray> w = line.split(' ');
        if (w.size() == 3 && w[0] == "screen") run.screens.append(w[2].toLongLong());
        if (w.size() == 2 && w[0] == "enter") run.enters.append(w[1].toLongLong());
    }
    return run;
}

static QString said(const Run &r) {
    QStringList s, e;
    for (qint64 v : r.screens) s << QString::number(v);
    for (qint64 v : r.enters) e << QString::number(v);
    QString out = QStringLiteral("screens at [%1] ms, Enter at [%2] ms").arg(s.join(','), e.join(','));
    if (!r.daemonWords.isEmpty())
        out += QStringLiteral("; tried a daemon: ") + r.daemonWords.join(QStringLiteral(" | "));
    return out;
}

int main(int argc, char **argv) {
    qputenv("QT_QPA_PLATFORM", "offscreen");
    g_handler = qInstallMessageHandler(onMessage);
    QApplication app(argc, argv);
    if (argc < 4) return 2;
    const QString standin = QString::fromLocal8Bit(argv[1]);
    const QString dir = QString::fromLocal8Bit(argv[2]);
    const QString screens = QString::fromLocal8Bit(argv[3]);
    const QString bashBox = dir + QStringLiteral("/bash-box.txt");
    const QString variableBox = dir + QStringLiteral("/variable-box.txt");
    const qint64 first = Konsole::kAutoAnswerFirstMs;

    {   // A tab never told whether its session is the daemon's is not, made in
        // memory that held something else, as the QML engine's may have.
        alignas(KSession) static unsigned char memory[sizeof(KSession)];
        std::memset(memory, 0xA5, sizeof memory);
        g_daemonWords.clear();
        KSession *tab = new (memory) KSession;
        runIn(*tab, QStringLiteral("/usr/bin/true"), {});
        tab->~KSession();
        check("tab_never_told_is_not_the_daemons", g_daemonWords.isEmpty(),
              g_daemonWords.isEmpty() ? QStringLiteral("no daemon tried")
                                      : QStringLiteral("tried a daemon: ") + g_daemonWords.join(QStringLiteral(" | ")));
    }
    {   // One box: Enter once it has been up for kAutoAnswerFirstMs.
        const Run r = runTab(standin, dir, {QStringLiteral("0"), bashBox, QStringLiteral("5")});
        check("one_box_answered_once_up_300_ms",
              r.daemonWords.isEmpty() && r.screens.size() == 1 && r.enters.size() == 1
                  && r.enters[0] - r.screens[0] >= first && r.enters[0] - r.screens[0] < 1000,
              said(r));
    }
    {   // Keys answering it from elsewhere (Chat View's question card) 100 ms
        // after the tab starts, before the box has been up for
        // kAutoAnswerFirstMs: the auto-answer waits kQuestionKeysHoldMs from
        // them, then answers the box still waiting. An Enter of its own in
        // the while could take the option the card's keys are moving to.
        bool sent = false;
        const Run r = runTab(standin, dir, {QStringLiteral("0"), bashBox, QStringLiteral("5")},
                             [&sent](KSession &tab, const QString &) {
                                 QTimer::singleShot(100, &tab, [&]() { sent = tab.sendQuestionKeys(QStringLiteral("x")); });
                             },
                             {QStringLiteral("--wait=6000")});
        check("card_keys_hold_the_auto_answer",
              sent && r.daemonWords.isEmpty() && r.screens.size() == 1 && r.enters.size() == 1
                  && r.enters[0] - r.screens[0] >= KSession::kQuestionKeysHoldMs
                  && r.enters[0] - r.screens[0] < KSession::kQuestionKeysHoldMs + 1500,
              said(r) + (sent ? QString() : QStringLiteral("; the card's keys refused")));
    }
    {   // The card's keys as soon as the auto-answer's Enter has gone: refused,
        // the question it read may be the one just answered, not redrawn yet.
        bool tried = false, sent = true;
        const Run r = runTab(standin, dir, {QStringLiteral("0"), bashBox, QStringLiteral("5")},
                             [&](KSession &tab, const QString &log) {
                                 auto *poll = new QTimer(&tab);
                                 QObject::connect(poll, &QTimer::timeout, &tab, [&tab, &tried, &sent, log, poll]() {
                                     QFile f(log);
                                     if (!f.open(QIODevice::ReadOnly) || !f.readAll().contains("enter "))
                                         return;
                                     poll->stop();
                                     tried = true;
                                     sent = tab.sendQuestionKeys(QStringLiteral("\r"));
                                 });
                                 poll->start(5);
                             });
        check("card_keys_refused_right_after_the_auto_answer",
              tried && !sent && r.daemonWords.isEmpty() && r.screens.size() == 1 && r.enters.size() == 1,
              said(r) + (tried ? (sent ? QStringLiteral("; the card's Enter went") : QStringLiteral("; the card's Enter refused"))
                               : QStringLiteral("; no auto-answer seen")));
    }
    {   // Another box drawn in its place 150 ms on, the first not answered yet:
        // the second waits its own 300 ms. An Enter sooner could reach Claude
        // Code before that box takes keys.
        const Run r = runTab(standin, dir, {QStringLiteral("0"), bashBox, QStringLiteral("5"),
                                            QStringLiteral("150"), variableBox, QStringLiteral("7")});
        check("box_in_place_of_another_waits_its_own_300_ms",
              r.daemonWords.isEmpty() && r.screens.size() == 2 && r.enters.size() == 1
                  && r.enters[0] - r.screens[1] >= first && r.enters[0] - r.screens[1] < 1000,
              said(r));
    }

    {   // A question with the cursor on its pointed option, as Claude Code parks
        // it, or under it past blank rows only.
        const QString on = askedOn(standin, dir, bashBox, 5);
        check("question_at_the_cursor", on == QLatin1String("a question"), on);
        const QString under = askedOn(standin, dir, bashBox, 9);
        check("question_over_the_cursor_past_blank_rows", under == QLatin1String("a question"), under);
    }
    {   // A numbered prompt sent earlier is no question: the cursor waits in
        // the input box under it.
        const QString sent = askedOn(standin, dir, dir + QStringLiteral("/prompt-sent.txt"), 8);
        check("numbered_prompt_sent_earlier_is_no_question", sent == QLatin1String("none"), sent);
    }
    {   // Antigravity's question, the cursor on its status row under the key
        // hints, or on an option row whichever the pointer is on; and a
        // numbered prompt it was sent earlier, no question.
        const QString question = dir + QStringLiteral("/agy-question.txt");
        const QString onHints = askedOn(standin, dir, question, 17);
        check("antigravity_question_cursor_on_its_key_hints", onHints == QLatin1String("a question"), onHints);
        const QString moved = askedOn(standin, dir, dir + QStringLiteral("/agy-question-moved.txt"), 12);
        check("antigravity_question_cursor_on_the_pointed_option", moved == QLatin1String("a question"), moved);
        const QString back = askedOn(standin, dir, question, 12);
        check("antigravity_question_cursor_on_another_option", back == QLatin1String("a question"), back);
        const QString sent = askedOn(standin, dir, dir + QStringLiteral("/agy-prompt-sent.txt"), 6);
        check("antigravity_numbered_prompt_sent_earlier_is_no_question", sent == QLatin1String("none"), sent);
    }

    {   // The question as the Chat View's card shows it, read where
        // questionOnScreen reads it, its list by find_prompt.
        const QString claude = questionOn(standin, dir, bashBox, 5);
        check("asked_claude_code_box", claude == QStringLiteral(
                  "pointed 0; options Yes | Yes, and don't ask again for: cp * | Yes, and switch to auto mode | No; "
                  "over: Bash command · from the bob-ios-engineer agent//  cp notes/a.txt notes/b.txt//Do you want to proceed?; "
                  "hints: tab to amend · ctrl+x ctrl+k twice to stop background agents · esc to cancel"), claude);
        const QString agy = QStringLiteral("options Red | Green | Blue | Write-in...; "
                                           "over: Question 1/1: Which color do you pick?; "
                                           "hints: ↑/↓ Navigate · enter Select · esc Skip/esc to cancel   "
                                           "…auto · Gemini Helium · high · ⚑ 1 needs you · alt+[ agents");
        const QString agyFirst = questionOn(standin, dir, dir + QStringLiteral("/agy-question.txt"), 17);
        check("asked_antigravity_cursor_on_its_status_row", agyFirst == QStringLiteral("pointed 0; ") + agy, agyFirst);
        const QString agyMoved = questionOn(standin, dir, dir + QStringLiteral("/agy-question-moved.txt"), 12);
        check("asked_antigravity_pointer_moved", agyMoved == QStringLiteral("pointed 1; ") + agy, agyMoved);
        const QString agyMcp = questionOn(standin, dir, dir + QStringLiteral("/agy-mcp.txt"), 13);
        check("asked_antigravity_mcp_tool", agyMcp == QStringLiteral(
                  "pointed 0; options Yes, allow tool call | Yes, and always allow tool 'crt-plus/report' in this conversation"
                  " | No, deny tool call; over: crt-plus/report//Allow calling this tool?; "
                  "hints: ↑/↓ Navigate · tab Amend/esc to cancel                                            Gemini 3.8 Flash · high"),
              agyMcp);
        const QString codex = questionOn(standin, dir, dir + QStringLiteral("/codex-mcp.txt"), 9);
        check("asked_codex_mcp_tool", codex == QStringLiteral(
                  "pointed 0; options Allow                   Run the tool and continue."
                  " | Allow for this session  Run the tool and remember this choice for this session."
                  " | Always allow            Run the tool and remember this choice for future tool calls."
                  " | Cancel                  Cancel this tool call; "
                  "over: Field 1/1/Allow the crt-plus MCP server to run tool \"report\"?//text: inbox test: 34 qml files; "
                  "hints: enter to submit | esc to cancel"), codex);
        const QString copilot = QStringLiteral(
            "pointed 0; options Yes | Yes, and don't ask again for `ls` in this directory"
            " | No, and tell Copilot what to do differently (Esc to stop); "
            "over: Inspect current folder/  pwd && ls -la//Do you want to run this command?; "
            "hints: ↑/↓ to navigate · enter to select · esc to cancel");
        const QString copilotEdge = questionOn(standin, dir, dir + QStringLiteral("/copilot-command.txt"), 14);
        check("asked_copilot_cursor_on_its_box_edge", copilotEdge == copilot, copilotEdge);
        const QString copilotOn = questionOn(standin, dir, dir + QStringLiteral("/copilot-command.txt"), 9);
        check("asked_copilot_cursor_on_the_pointed_option", copilotOn == copilot, copilotOn);
        const QString sent = questionOn(standin, dir, dir + QStringLiteral("/prompt-sent.txt"), 8);
        check("asked_none_for_a_numbered_prompt_sent_earlier", sent == QLatin1String("none"), sent);
    }

    {   // The real screens (Claude Code 2.1.354, Codex 0.179.0, Copilot CLI
        // 1.0.129, Antigravity CLI 1.6.1, 190 columns), each where its program
        // left the cursor: what the question reads as, up to what is over its
        // list, and that a question keeps a prompt out (questionOnScreen) as
        // far as it is shown. "-numbered-" screens are made from a real one, a
        // numbered list put in a prompt sent, a reply or a draft. "-model-menu"
        // ones: /model's menu open, then closed with Esc, then closed again
        // after a second /model (Codex's recap list back under it each time).
        const QList<QPair<QString, QString>> expected = {
            {"agy-model-menu", "a menu"},
            {"agy-model-menu-closed", "none"},
            {"agy-model-menu-closed-again", "none"},
            {"agy-question-2-of-2", "pointed 0; options Small | Large | Write-in..."},
            {"agy-two-questions", "pointed 0; options Red | Green | Blue | Write-in..."},
            {"agy-write-in-open", "pointed 3; options Red | Green | Blue | Write-in..."},
            {"agy-write-in-typed", "pointed 3; options Red | Green | Blue | Write-in..."},
            {"claude-answered", "none"},
            {"claude-choice", "pointed 0; options Red (Use red) | Green (Use green) | Blue (Use blue) | Type something else"},
            {"claude-choice-on-write-in", "pointed 3; options Red (Use red) | Green (Use green) | Blue (Use blue) | Type something else"},
            {"claude-choice-write-in-typed", "pointed 3; options Red (Use red) | Green (Use green) | Blue (Use blue) | abc"},
            {"claude-model-menu", "pointed 0; options Default (recommended) \u2714  Opus 5.6 \u00b7 For complex work and everyday tasks | Opus 5.6 (For complex work and everyday tasks) | Fable 5.2 (For your toughest challenges) | Sonnet 5.6 (Most efficient for simpler tasks) | Haiku 5.5 (Fastest for quick answers)"},
            {"claude-model-menu-closed", "none"},
            {"claude-model-menu-closed-again", "none"},
            {"claude-multi-select", "pointed 0; options [ ] Cheese (Add cheese) | [ ] Ham (Add ham) | [ ] Olives (Add olives) | [ ] Type something else"},
            {"claude-multi-select-ticked", "pointed 1; options [x] Cheese (Add cheese) | [x] Ham (Add ham) | [ ] Olives (Add olives) | [ ] Type something else"},
            {"claude-numbered-draft", "none"},
            {"claude-numbered-prompt-sent", "none"},
            {"claude-plan-approval", "pointed 0; options Yes, and use auto mode | Yes, manually approve edits | Tell Claude what to change (shift+tab to approve with this feedback)"},
            {"claude-submit-page", "pointed 0; options Submit answers | Cancel"},
            {"claude-two-questions", "pointed 0; options Small (Small size) | Large (Large size) | Type something else"},
            {"codex-command-approval", "pointed 0; options Yes, proceed (y) | Yes, and don't ask again for commands that start with `touch made-by-codex.txt` (p) | No, and tell Codex what to do differently (esc)"},
            {"codex-model-menu", "pointed 0; options GPT-6.3-Astra (current)  Our most capable and intuitive model. | GPT-6.2-Astra (Previous generation model for complex coding and professional work.) | GPT-6.2-Sol (Fast, go-to model for coding and everyday work.) | GPT-6.1 Terra (Efficient model that excels at visual understanding and computer use.) | GPT-6.1-Sol (Previous generation model for coding and everyday work.) | GPT-6-Astra (Previous generation model for complex coding and professional work.) | GPT-6-Sol (Legacy model for coding and everyday work.) | GPT-6-Luna (Fast and affordable model for easier tasks.)"},
            {"codex-model-menu-closed", "none"},
            {"codex-model-menu-closed-again", "none"},
            {"codex-numbered-prompt-sent", "none"},
            {"codex-question-answered", "none"},
            {"codex-question-on-other", "pointed 3; options Red | Green | Blue | Other"},
            {"codex-question-open", "pointed 0; options Red | Green | Blue | Other"},
            {"codex-question-other-typed", "pointed 3; options Red | Green | Blue | abc"},
            {"codex-question-queued", "closed 1"},
            {"codex-recap", "none"},
            {"copilot-answered", "none"},
            {"copilot-choice", "pointed 0; options Red | Green | Blue | Other (type your answer)"},
            {"copilot-choice-on-other", "pointed 3; options Red | Green | Blue | Other (type your answer below)"},
            {"copilot-choice-other-typed", "pointed 3; options Red | Green | Blue | Other (type your answer below)"},
            {"copilot-model-menu", "a menu"},
            {"copilot-model-menu-closed", "none"},
            {"copilot-model-menu-closed-again", "none"},
            {"copilot-numbered-prompt-sent", "none"},
            {"copilot-numbered-reply", "none"},
            {"copilot-url-approval", "pointed 0; options Yes | Yes, and approve all URLs from \"https://example.com\" for this session (including after resume) | Yes, and approve all URLs from \"https://example.com\" permanently | Yes, and approve \"https://*.example.com\" and its subdomains for this session (including after resume) | No, and tell Copilot what to do differently (Esc to stop)"},
        };
        // What is over a list, where it is no single paragraph; for Claude
        // Code's /model, that its pick lasts.
        const QList<QPair<QString, QString>> over = {
            {"claude-model-menu", "Select model/Your pick is the default for new sessions. For other models, use --model."},
            {"codex-command-approval", "Would you like to run the following command?//Environment: local//Reason: Allow `touch made-by-codex.txt` in this folder outside the read-only sandbox?//$ touch made-by-codex.txt"},
            {"copilot-choice", "Copilot needs information./Which color should the test use?//Color:"},
            {"claude-submit-page", "Ask  Size \u2714   Toppings \u2714   Submit//Size:      Small/Toppings:  Cheese, Ham"},
        };
        const QStringList files = QDir(screens).entryList({QStringLiteral("*.txt")}, QDir::Files, QDir::Name);
        check("screens_all_listed", files.size() == expected.size(),
              QStringLiteral("%1 screens, %2 expected").arg(files.size()).arg(expected.size()));
        for (const auto &[name, want] : expected) {
            QStringList rows;
            int cursorRow = -1;
            const QByteArray test = ("screen_" + name).toUtf8();
            if (!screenFile(screens + QLatin1Char('/') + name + QStringLiteral(".txt"), rows, cursorRow)) {
                check(test.constData(), false, QStringLiteral("unreadable"));
                continue;
            }
            const QVariantMap q = KSession::questionAskedIn(rows, cursorRow);
            const QString line = askedLine(q);
            const bool asked = q.value(QStringLiteral("asked")).toBool();
            const bool shown = (line == want || line.startsWith(want + QStringLiteral("; over: ")))
                               && KSession::questionOnScreenIn(rows, cursorRow) == asked;
            check(test.constData(), shown, line);
            for (const auto &[overName, overWant] : over)
                if (overName == name)
                    check((test + "_over").constData(), line.contains(QStringLiteral("; over: ") + overWant + QStringLiteral("; hints: ")), line);
        }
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

echo "==> Building the plugin's copy, the stand-in and the KSession auto-answer test"
# The plugin's client goes to the daemon of the app that runs; this copy's goes
# where MOVETAB_SOCKET says, and nowhere without it.
mkdir -p "$(dirname "$PLUGIN")"
perl -0pe 's/(QString DaemonClient::_socketPath\(\)\n\{\n).*?(\n\})/$1    return qEnvironmentVariable("MOVETAB_SOCKET");$2/s' \
    "$LIB/lib/DaemonClient.cpp" > "$TMP/DaemonClient.cpp"
make -C "$LIB" -o Makefile -f ../scripts/move-tab/harness.mk plugin WORK="$TMP" > "$TMP/build.log" 2>&1 ||
    { tail -30 "$TMP/build.log" >&2; echo "error: the plugin's copy did not build" >&2; exit 1; }
cc -O2 -Wall -o "$STANDIN" "$STANDIN_SRC"
c++ -std=gnu++17 -stdlib=libc++ -Wno-error=implicit-function-declaration -Wno-deprecated-declarations \
    -O2 "${INCS[@]}" -o "$BIN" "$DRIVER" "$PLUGIN" \
    -framework QtCore -framework QtGui -framework QtWidgets -framework QtQuick -framework QtQml
otool -L "$BIN" | grep -q "$PLUGIN" ||
    { echo "error: the test does not use the plugin's copy" >&2; exit 1; }
for f in "$PLUGIN" "$BIN"; do
    # As bytes, or as a QString holds it.
    perl -0777 -ne '$n = "sessiond.sock"; exit(index($_, $n) >= 0 || index($_, join("\0", split(//, $n))) >= 0)' "$f" ||
        { echo "error: $f knows the way to the daemon of the app that runs" >&2; exit 1; }
done

echo "==> Running tests"
mkdir -p "$TMP/home"
sandbox-exec -p '(version 1)(allow default)(deny network-outbound (remote unix-socket))' \
    /usr/bin/env -u MOVETAB_SOCKET -u CRT_SESSION_ID HOME="$TMP/home" \
    "$BIN" "$STANDIN" "$TMP" "$SCRIPT_DIR/question-screens" 2>&1 | grep -v -e '^qt\.' -e 'propagateSizeHints'
exit "${PIPESTATUS[0]}"
